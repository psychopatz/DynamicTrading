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

local function selectFromDialogue(poolID, role, mode, relationship, seed, signalInfo)
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dlg = ce and ce.Dialogue or nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local dCtx, tokens = buildTraderDialogueContext(role, mode, relationship, seed, signalInfo)
        local text = dlg.Select(poolID, dCtx, tokens, seed)
        if type(text) == "string" and text ~= "" then return text end
    end
    return nil
end

local TRADE_CHOICES_MERCHANT = {
    friendly = { "Mind showing me what you've got today?", "Got anything good for trade?" },
    neutral = { "I'd like to see what you're selling.", "Got anything to trade?" },
    cautious = { "Let me see what you have to trade." },
    hostile = { "Show me what you're selling." },
}
local TRADE_CHOICES_GUARD = { "I'm looking to buy something.", "You selling anything?" }

local TRADE_FALLBACK_RADIO = {
    friendly = "Wish I could hand it over the airwaves! Want me to swing by your way?",
    neutral = "Can't trade over the radio. Want me to swing your way?",
    cautious = "Not handing anything over the airwaves. Tell me where you are if you want to meet.",
    hostile = "Can't do business over static. Meet in person or stop clogging the channel.",
}
local TRADE_FALLBACK_NEARBY = {
    friendly = "Always good doing business. Take a look at what I'm carrying.",
    neutral = "Sure, take a look at what I've got.",
    cautious = "Alright, make it quick. Here's what I've got.",
    hostile = "Keep it brief. I'm watching every coin and item.",
}

local OCCUPATION_FALLBACK_LIVE = {
    guard = "I'm just a guard. I keep watch so nobody tries anything.",
    trader = "I'm the merchant. I handle the buying and selling.",
    survivor = "Just scraping by with the group. Not a real trader, just got a bit of junk to spare.",
}
local OCCUPATION_FALLBACK_RADIO = {
    guard = "Guard on watch. Handling the radio while we're moving.",
    trader = "Merchant speaking. I handle the trades when we meet up.",
    survivor = "Not a real trader, just monitoring the band with my group. Got a bit of junk to swap.",
}

local POST_TRADE_DEAL = {
    friendly = "Pleasure doing business with you. Anything else while I've got the pack open?",
    neutral = "Good deal. Anything else while we're here?",
    cautious = "Done. Anything else?",
    hostile = "There. Take your stuff. We done?",
}
local POST_TRADE_NO_DEAL = {
    friendly = "No worries - let me know if you change your mind.",
    neutral = "Changed your mind? Just let me know if you need something.",
    cautious = "Nothing you want? Alright.",
    hostile = "Don't waste my time if you aren't buying.",
}

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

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
    if normalizeActorRole(role) == "guard" then
        return hashPick(TRADE_CHOICES_GUARD, seed) or "I'm looking to buy something."
    end
    local tone = Lines.ClassifyTone(relationship)
    return hashPick(TRADE_CHOICES_MERCHANT[tone] or TRADE_CHOICES_MERCHANT.neutral, seed)
        or "I'd like to see what you're selling."
end

function Lines.TradeReply(role, mode, relationship, personality, seed, signalInfo)
    local p = Lines._provider
    if p and type(p.TradeReply) == "function" then
        local ok, text = pcall(p.TradeReply, role, mode, relationship, personality, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local fromDSL = selectFromDialogue("dt.trader.trade_reply", role, mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    local tone = Lines.ClassifyTone(relationship)
    if tostring(mode or "") == "radio" then
        return TRADE_FALLBACK_RADIO[tone] or TRADE_FALLBACK_RADIO.neutral
    end
    return TRADE_FALLBACK_NEARBY[tone] or TRADE_FALLBACK_NEARBY.neutral
end

function Lines.OccupationReply(role, relationship, seed, mode, signalInfo)
    local p = Lines._provider
    if p and type(p.OccupationReply) == "function" then
        local ok, text = pcall(p.OccupationReply, role, relationship, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local fromDSL = selectFromDialogue("dt.trader.occupation", role, mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    local norm = normalizeActorRole(role)
    local isRadio = tostring(mode or "") == "radio"
    local map = isRadio and OCCUPATION_FALLBACK_RADIO or OCCUPATION_FALLBACK_LIVE
    return map[norm] or (isRadio
        and "Just pulling watch on the channel, same as everyone else."
        or "Just pulling my weight out here, same as everyone else.")
end

function Lines.GuardWatchReply(relationship, seed, mode, signalInfo)
    local fromDSL = selectFromDialogue("dt.trader.guard_watch", "guard", mode, relationship, seed, signalInfo)
    if fromDSL then return fromDSL end
    local tone = Lines.ClassifyTone(relationship)
    if tostring(mode or "") == "radio" then
        if tone == "hostile" then return "None of your concern. Keep the channel clear." end
        if tone == "cautious" then return "Holding the channel, nothing to report to strangers. Stay sharp." end
        if tone == "friendly" then return "Copy - our perimeter's clear for now. Watch the highways if you're moving." end
        return "Quiet stretch on this end. Staying on watch in case anything rolls in."
    end
    if tone == "hostile" then return "Clear enough if you keep moving." end
    if tone == "cautious" then return "Wouldn't drop my guard around here. Move carefully." end
    if tone == "friendly" then return "Road's been mostly quiet on our side. Watch the corners near town." end
    return "Nothing I can't handle so far. Stay sharp out there."
end

function Lines.GuardToMerchantReferral(relationship, merchantName, revealName, seed, mode)
    local p = Lines._provider
    if p and type(p.GuardToMerchantReferral) == "function" then
        local ok, text = pcall(p.GuardToMerchantReferral, relationship, merchantName, revealName, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    local isRadio = tostring(mode or "") == "radio"
    if revealName and type(merchantName) == "string" and merchantName ~= "" then
        if isRadio then
            return (tone == "friendly")
                and ("Copy - I'm just on watch. " .. merchantName .. " is our merchant - I can pass the radio over.")
                or ("Guard on watch here. " .. merchantName .. " is our merchant - let me pass the mic.")
        end
        return (tone == "friendly")
            and ("Oh, I'm just keeping watch. " .. merchantName .. " is the merchant - go talk to them if you want to buy something.")
            or ("I'm just a guard. " .. merchantName .. " is the merchant selling stuff - you should talk to " .. merchantName .. ".")
    end
    if isRadio then
        return (tone == "hostile")
            and "Wrong person on the mic. Wait if you want the merchant."
            or "I just monitor the channel. Hold on, I'll see if our merchant wants to talk."
    end
    return (tone == "hostile")
        and "Do I look like a shopkeeper? Go bother the merchant over there."
        or "I just watch the perimeter. Talk to the merchant over there if you want to deal."
end

function Lines.MerchantToGuardReferral(relationship, guardName, revealName, seed, mode)
    local p = Lines._provider
    if p and type(p.MerchantToGuardReferral) == "function" then
        local ok, text = pcall(p.MerchantToGuardReferral, relationship, guardName, revealName, seed, mode)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    local isRadio = tostring(mode or "") == "radio"
    if revealName and type(guardName) == "string" and guardName ~= "" then
        if isRadio then
            return (tone == "friendly")
                and ("That's " .. guardName .. " - keeping watch and monitoring the band for me.")
                or (guardName .. " handles security and takes the radio when I'm busy.")
        end
        return (tone == "friendly")
            and ("That's " .. guardName .. " - keeps watch and watches my back out on the road.")
            or (guardName .. " is guarding the caravan for me.")
    end
    if isRadio then
        return (tone == "hostile")
            and "My guard covers the channel when I'm busy. Stick to business."
            or "One of my guards watches the perimeter and covers the radio."
    end
    return (tone == "hostile")
        and "My guard doesn't need to know you. Stick to trading."
        or "One of my guards handles security."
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
    local tone = Lines.ClassifyTone(relationship)
    local trades = type(stats) == "table" and (tonumber(stats.trades) or 0) or 0
    local buys = type(stats) == "table" and (tonumber(stats.buys) or 0) or 0
    local sells = type(stats) == "table" and (tonumber(stats.sells) or 0) or 0
    if trades > 0 or buys > 0 or sells > 0 then
        return POST_TRADE_DEAL[tone] or POST_TRADE_DEAL.neutral
    end
    return POST_TRADE_NO_DEAL[tone] or POST_TRADE_NO_DEAL.neutral
end

function Lines.RadioGuardPickup(relationship, merchantName, revealName, seed)
    local p = Lines._provider
    if p and type(p.RadioGuardPickup) == "function" then
        local ok, text = pcall(p.RadioGuardPickup, relationship, merchantName, revealName, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    if revealName and type(merchantName) == "string" and merchantName ~= "" then
        return (tone == "friendly")
            and ("Hold on, I'm on watch right now - I'll pass the radio to " .. merchantName .. ", our merchant.")
            or ("This is the guard on watch. Hang on, " .. merchantName .. " is the merchant - let me pass the mic.")
    end
    return (tone == "hostile")
        and "What do you want? I'm not the merchant - wait a second."
        or "I'm watching the perimeter right now. Hold on, I'll get the merchant."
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
