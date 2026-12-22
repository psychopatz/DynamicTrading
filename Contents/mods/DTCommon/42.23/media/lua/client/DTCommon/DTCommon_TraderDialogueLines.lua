-- Medium-, role-, and tone-aware trader dialogue resolver backed by Dialogue.
-- Queries PsychopatzCore's shared ResponseCatalog using channel.* predicates
-- (in_person / radio / weak signal) with safe fallback literals for offline
-- tests and unindexed pools. Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderDialogueLines = DTCommon.TraderDialogueLines or {}

local Lines = DTCommon.TraderDialogueLines
Lines._provider = Lines._provider or nil

local Channel = nil
local function getChannel()
    if Channel == false then return nil end
    if Channel then return Channel end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.Channel) == "table" then
        Channel = conv.Channel
        return Channel
    end
    local ok, loaded = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationChannel")
    Channel = (ok and type(loaded) == "table") and loaded or false
    return Channel or nil
end

local function hashPick(list, seed)
    if type(list) ~= "table" or #list == 0 then return nil end
    local text = tostring(seed or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return list[(hash % #list) + 1]
end

function Lines.RegisterProvider(provider)
    if type(provider) == "table" then
        Lines._provider = provider
        return true
    end
    Lines._provider = nil
    return false
end

function Lines.ClassifyTone(relationship)
    local rel = type(relationship) == "table" and relationship or {}
    local approval = tonumber(rel.approval) or 0
    local trust = tonumber(rel.trust) or 0
    local state = tostring(rel.state or "")
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    if rel.hostile == true or state == "enemy" or approval <= -15 or trust <= -10 then
        return "hostile"
    end
    if approval >= 25 or trust >= 25 or totalTrades >= 3 then
        return "friendly"
    end
    if approval < 0 or trust < 0 then
        return "cautious"
    end
    return "neutral"
end

function Lines.CanRevealReferredName(relationship)
    local tone = Lines.ClassifyTone(relationship)
    return tone == "friendly" or tone == "neutral"
end

local function toneToRelTier(tone)
    if tone == "cautious" then return "wary" end
    if tone == "hostile" then return "hostile" end
    if tone == "friendly" then return "friendly" end
    return "stranger"
end

local function normalizeActorRole(role)
    local r = string.lower(tostring(role or ""))
    if r == "guard" or r == "caravan_guard" then return "guard" end
    if r == "merchant" or r == "trader" or r == "merchant_trader" then return "trader" end
    if r == "survivor" then return "survivor" end
    return r
end

local function buildTraderDialogueContext(role, mode, relationship, seed, signalInfo, traits, extra)
    local rel = type(relationship) == "table" and relationship or {}
    local tone = Lines.ClassifyTone(rel)
    local stance = (tone == "friendly" and "positive")
        or ((tone == "hostile" or tone == "cautious") and "negative")
        or "neutral"
    local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
    local snap = (envSvc and type(envSvc.Get) == "function") and envSvc.Get(false) or nil
    local temp = snap and tonumber(snap.temperatureC) or nil
    local timeBand = snap and tostring(snap.timeBand or "") or ""
    local SocialBonds = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialBonds
    if not SocialBonds then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialBonds")
        if ok and type(loaded) == "table" then SocialBonds = loaded end
    end
    local envSpec = {
        timeBand = timeBand ~= "" and timeBand or nil,
        foggy = snap and snap.isFoggy == true or false,
        raining = snap and (snap.isRaining == true or snap.isStorm == true) or false,
        snowing = snap and snap.isSnowing == true or false,
        cold = temp ~= nil and temp <= 4,
        isNightOrDusk = snap and (snap.isNight == true or timeBand == "dusk" or timeBand == "night") or false,
    }
    extra = type(extra) == "table" and extra or {}
    if SocialBonds and type(SocialBonds.BuildDialogueContext) == "function" then
        local ctx, tokens = SocialBonds.BuildDialogueContext({
            actorID = seed,
            role = normalizeActorRole(role),
            traits = traits,
            relationship = rel,
            bond = extra.bond or rel.bond,
            listener = extra.listener,
            stance = (rel.bond and SocialBonds.IsActive(rel.bond)) and nil or stance,
            channel = (tostring(mode or "") == "radio") and "radio" or "in_person",
            signalQuality = signalInfo and signalInfo.quality or nil,
            env = envSpec,
            factionName = extra.factionName,
        })
        return ctx, tokens
    end
    return {
        actorID = seed,
        roleID = normalizeActorRole(role),
        traits = traits,
        channelMedium = (tostring(mode or "") == "radio") and "radio" or "in_person",
        signalQuality = signalInfo and signalInfo.quality or nil,
        stance = stance,
        trust = tonumber(rel.trust) or 0,
        approval = tonumber(rel.approval) or 0,
        respect = tonumber(rel.respect) or 0,
        familiarity = tonumber(rel.familiarity) or 0,
        foggy = envSpec.foggy,
        raining = envSpec.raining,
        snowing = envSpec.snowing,
        cold = envSpec.cold,
        isNightOrDusk = envSpec.isNightOrDusk,
    }, nil
end

local function selectFromDialogue(poolID, role, mode, relationship, seed, signalInfo, extra)
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dlg = ce and ce.Dialogue or nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local dCtx, tokens = buildTraderDialogueContext(role, mode, relationship, seed, signalInfo, nil, extra)
        if type(extra) == "table" then
            for k, v in pairs(extra) do
                if k ~= "tokens" and k ~= "bond" and k ~= "listener" and k ~= "factionName" then
                    dCtx[k] = v
                end
            end
            if type(extra.tokens) == "table" then
                tokens = tokens or {}
                for tk, tv in pairs(extra.tokens) do tokens[tk] = tv end
            end
        end
        local text = dlg.Select(poolID, dCtx, tokens, seed)
        if type(text) == "string" and text ~= "" then return text end
    end
    return nil
end

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
pcall(require, "DTCommon/Dialogue/Social/trader_trade_ops")

function Lines.OpeningReply(role, mode, relationship, seed, signalInfo, traits, extra)
    local dCtx = buildTraderDialogueContext(role, mode, relationship, seed, signalInfo, traits, extra)
    local composed = Dialogue.Compose("actor.opening", dCtx)
    if composed and type(composed.reply) == "string" and composed.reply ~= "" then
        return composed.reply
    end
    if tostring(mode or "") == "radio" then
        return "Copy, you're coming through. Looking to trade?"
    end
    return "Looking to trade, or just passing through?"
end

function Lines.TradeChoice(role, mode, relationship, seed)
    local p = Lines._provider
    if p and type(p.TradeChoice) == "function" then
        local ok, text = pcall(p.TradeChoice, role, mode, relationship, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local fromDlg = selectFromDialogue("dt.trader.trade_choice", role, mode, relationship, seed)
    if fromDlg then return fromDlg end
    return "I'd like to see what you're selling."
end

function Lines.TradeReply(role, mode, relationship, personality, seed, signalInfo)
    local p = Lines._provider
    if p and type(p.TradeReply) == "function" then
        local ok, text = pcall(p.TradeReply, role, mode, relationship, personality, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local fromDSL = selectFromDialogue("dt.trader.trade_reply", role, mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    return tostring(mode or "") == "radio"
        and "Can't trade over the radio. Want me to swing your way?"
        or "Sure, take a look at what I've got."
end

function Lines.OccupationReply(role, relationship, seed, mode, signalInfo)
    local p = Lines._provider
    if p and type(p.OccupationReply) == "function" then
        local ok, text = pcall(p.OccupationReply, role, relationship, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local fromDSL = selectFromDialogue("dt.trader.occupation", role, mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    return "Just pulling my weight out here, same as everyone else."
end

function Lines.GuardWatchReply(relationship, seed, mode, signalInfo)
    local fromDSL = selectFromDialogue("dt.trader.guard_watch", "guard", mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    return "Nothing I can't handle so far. Stay sharp out there."
end

function Lines.GuardToMerchantReferral(relationship, merchantName, revealName, seed, mode)
    local p = Lines._provider
    if p and type(p.GuardToMerchantReferral) == "function" then
        local ok, text = pcall(p.GuardToMerchantReferral, relationship, merchantName, revealName, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local hasName = revealName == true and type(merchantName) == "string" and merchantName ~= ""
    local fromDlg = selectFromDialogue("dt.trader.guard_referral", "guard", mode, relationship, seed, nil, {
        revealName = hasName,
        tokens = hasName and { ["target.name"] = merchantName } or nil,
    })
    if fromDlg then return fromDlg end
    return "I just watch the perimeter. Talk to the merchant over there if you want to deal."
end

function Lines.MerchantToGuardReferral(relationship, guardName, revealName, seed, mode)
    local p = Lines._provider
    if p and type(p.MerchantToGuardReferral) == "function" then
        local ok, text = pcall(p.MerchantToGuardReferral, relationship, guardName, revealName, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local hasName = revealName == true and type(guardName) == "string" and guardName ~= ""
    local fromDlg = selectFromDialogue("dt.trader.merchant_referral", "trader", mode, relationship, seed, nil, {
        revealName = hasName,
        tokens = hasName and { ["target.name"] = guardName } or nil,
    })
    if fromDlg then return fromDlg end
    return "One of my guards handles security."
end

function Lines.HandoffChoiceLabel(targetName, nameKnown, roleKnown, roleID)
    if nameKnown and type(targetName) == "string" and targetName ~= "" then
        return "Talk to " .. targetName
    end
    local norm = normalizeActorRole(roleID)
    if roleKnown and norm == "trader" then
        return "Talk to the merchant"
    elseif roleKnown and norm == "guard" then
        return "Talk to the guard"
    end
    return "Talk to them"
end

function Lines.PostTradeReaction(relationship, stats, seed)
    local p = Lines._provider
    if p and type(p.PostTradeReaction) == "function" then
        local ok, text = pcall(p.PostTradeReaction, relationship, stats, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local trades = type(stats) == "table" and (tonumber(stats.trades) or 0) or 0
    local buys = type(stats) == "table" and (tonumber(stats.buys) or 0) or 0
    local sells = type(stats) == "table" and (tonumber(stats.sells) or 0) or 0
    local didTrade = (trades > 0 or buys > 0 or sells > 0)
    local fromDlg = selectFromDialogue("dt.trader.post_trade", "trader", "in_person", relationship, seed, nil, {
        didTrade = didTrade,
    })
    if fromDlg then return fromDlg end
    return didTrade and "Good deal. Anything else while we're here?" or "Changed your mind? Just let me know if you need something."
end

function Lines.RadioGuardPickup(relationship, merchantName, revealName, seed)
    local p = Lines._provider
    if p and type(p.RadioGuardPickup) == "function" then
        local ok, text = pcall(p.RadioGuardPickup, relationship, merchantName, revealName, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local hasName = revealName == true and type(merchantName) == "string" and merchantName ~= ""
    local fromDlg = selectFromDialogue("dt.trader.radio_guard_pickup", "guard", "radio", relationship, seed, nil, {
        revealName = hasName,
        tokens = hasName and { ["target.name"] = merchantName } or nil,
    })
    if fromDlg then return fromDlg end
    return "I'm watching the perimeter right now. Hold on, I'll get the merchant."
end

function Lines.FormatRadioCallsign(freqKhz)
    local khz = tonumber(freqKhz)
    if khz and khz > 0 then
        return string.format("%.1f MHz", khz / 1000.0)
    end
    return nil
end

function Lines.SignalStrength(signalInfo)
    if type(signalInfo) ~= "table" then return 1.0 end
    local q = tonumber(signalInfo.quality) or tonumber(signalInfo.strength)
    if q ~= nil then
        if q > 1 then q = q / 100.0 end
        return math.max(0, math.min(1, q))
    end
    local state = string.lower(tostring(signalInfo.state or signalInfo.quality or signalInfo.label or ""))
    if state == "weak" or state == "poor" or state == "static" then return 0.25 end
    if state == "fair" or state == "degraded" then return 0.55 end
    return 1.0
end

function Lines.ApplySignalFlavor(text, signalInfo, seed)
    if type(text) ~= "string" or text == "" then return text end
    local quality = Lines.SignalStrength(signalInfo)
    if quality >= 0.45 then return text end
    local suffixes = {
        " ...*kssht*... copy?",
        " *static* ...signal's breaking up.",
    }
    return text .. (hashPick(suffixes, seed) or " ...*kssht*")
end

return Lines
