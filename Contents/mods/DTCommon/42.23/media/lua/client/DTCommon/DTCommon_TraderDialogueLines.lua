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
            isFirstMeet = extra.isFirstMeet,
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
        isFirstMeet = extra.isFirstMeet,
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
pcall(require, "DTCommon/Dialogue/Social/trader_trade_exchange")
pcall(require, "DTCommon/Dialogue/Social/trader_social_demeanor")

local function selectFromDialogueDirect(poolID, role, mode, relationship, seed, signalInfo, extra)
    if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool(poolID) then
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
        local text = Dialogue.Select(poolID, dCtx, tokens, seed)
        if type(text) == "string" and text ~= "" then return text end
    end
    return nil
end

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

local function cleanDisplayText(raw)
    if type(raw) ~= "string" or raw == "" then return nil end
    local text = raw
    if string.find(text, "_", 1, true) then
        text = string.gsub(text, "^Bag_", "")
        text = string.gsub(text, "_", " ")
        text = string.gsub(text, "(%l)(%u)", "%1 %2")
        text = string.gsub(text, "%s+", " ")
        text = string.gsub(text, "^%s+", "")
        text = string.gsub(text, "%s+$", "")
    end
    return text ~= "" and text or nil
end

local function friendlyItemLabel(row)
    if type(row) ~= "table" then return "goods" end
    local ft = tostring(row.fullType or "")
    local gw = rawget(DTCommon, "MarketSenseGateway")
    if ft ~= "" and gw then
        if type(gw.GetItemMeta) == "function" then
            local okM, meta = pcall(gw.GetItemMeta, ft)
            if okM and type(meta) == "table" and type(meta.displayName) == "string"
                and meta.displayName ~= "" and meta.displayName ~= ft
            then
                return cleanDisplayText(meta.displayName) or meta.displayName
            end
        end
        if type(gw.GetDisplayName) == "function" then
            local ok, dn = pcall(gw.GetDisplayName, ft)
            if ok and type(dn) == "string" and dn ~= "" and dn ~= ft then
                return cleanDisplayText(dn) or dn
            end
        end
    end
    if type(row.displayName) == "string" and row.displayName ~= "" and row.displayName ~= ft then
        return cleanDisplayText(row.displayName) or row.displayName
    end
    local short = string.match(ft, "%.([^%.]+)$") or ft
    return cleanDisplayText(short) or short or "goods"
end

local function summarizeBasketRows(rows)
    if type(rows) ~= "table" or #rows == 0 then return nil end
    local parts = {}
    local cap = math.min(#rows, 2)
    for i = 1, cap do
        local r = rows[i]
        local qty = math.max(1, math.floor(tonumber(r.quantity) or 1))
        local name = friendlyItemLabel(r)
        parts[#parts + 1] = qty > 1 and (tostring(qty) .. "x " .. name) or name
    end
    local text = table.concat(parts, " and ")
    if #rows > 2 then
        text = text .. " and " .. tostring(#rows - 2) .. " more"
    end
    return text
end

local function suggestBuyerSpecialist(fullType, excludeArchID)
    local ft = tostring(fullType or "")
    if ft == "" then return nil end
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local app = rawget(DTCommon, "TraderAppetite")
    if not archReg or type(archReg.List) ~= "function"
        or not app or type(app.Evaluate) ~= "function"
    then
        return nil
    end
    local emptyStore = { count = function() return 0 end }
    local list = archReg.List() or {}
    local fallbackLabel = nil
    for i = 1, #list do
        local a = list[i]
        if a and a.excludeFromMerchantPool ~= true and a.id ~= excludeArchID then
            local rec = { id = "suggest:" .. tostring(a.id), sp = a.id, ca = { quirk = "none" } }
            local ok, v = pcall(app.Evaluate, rec, emptyStore, ft, nil, {}, { strictness = "realistic" })
            if ok and type(v) == "table" and v.accepted == true then
                if v.tier == "PREFERRED" and a.id ~= "general" and a.id ~= "scavenger" then
                    return tostring(a.label or a.id)
                elseif not fallbackLabel and v.tier == "ACCEPTED" and a.id ~= "general" then
                    fallbackLabel = tostring(a.label or a.id)
                end
            end
        end
    end
    return fallbackLabel
end

-- Build a two-sided spoken trade exchange (playerLine + npcLine + optional
-- contextual follow-up options) for ANY trade attempt (accepted or refused).
-- Shared by live in-game TradePresentation and tools/trading_sandbox.
function Lines.FormatTradeBeat(request, result, relationship, context)
    request = type(request) == "table" and request or {}
    result = type(result) == "table" and result or {}
    context = type(context) == "table" and context or {}
    local seed = tostring(result.requestID or request.requestID or context.traderID or "trade")
    local buyRows = type(request.buyRows) == "table" and request.buyRows or {}
    local sellRows = type(request.sellRows) == "table" and request.sellRows or {}
    local buySummary = summarizeBasketRows(buyRows) or "those supplies"
    local sellSummary = summarizeBasketRows(sellRows) or "these supplies"
    local buyTotal = math.max(0, math.floor(tonumber(request.buyTotal) or 0))
    local sellTotal = math.max(0, math.floor(tonumber(request.sellTotal) or 0))
    local net = tonumber(result.totalValue)
    if net == nil then net = buyTotal - sellTotal end
    net = math.floor(net)
    local netAbs = math.abs(net)
    local giftAmt = math.max(0, math.floor(tonumber(result.giftedShortfall or request.giftedShortfall) or 0))
    local playerMoney = math.max(0, math.floor(tonumber(context.playerMoney or request.playerMoney) or 0))
    local traderCash = math.max(0, math.floor(tonumber(context.traderCash or request.traderCash) or 0))
    local shortfall = math.max(1, net - playerMoney)

    local tokens = {
        ["trade.buy_summary"] = buySummary,
        ["trade.sell_summary"] = sellSummary,
        ["trade.net_abs"] = tostring(netAbs),
        ["trade.gift_amount"] = tostring(giftAmt),
        ["trade.shortfall"] = tostring(shortfall),
        ["trade.trader_cash"] = tostring(traderCash),
    }

    -- 1. Walk-away beat (0 buy and 0 sell)
    if #buyRows == 0 and #sellRows == 0 and result.walkAway == true then
        local pLine = selectFromDialogueDirect("dt.trader.trade_exchange", "trader", "in_person", relationship, seed .. ":pw", nil, {
            topic = "player_walk_away", tokens = tokens,
        }) or "Nothing I need right now."
        local nLine = selectFromDialogueDirect("dt.trader.trade_exchange", "trader", "in_person", relationship, seed .. ":nw", nil, {
            topic = "trader_walk_away", tokens = tokens,
        }) or "Fair enough - catch me on the next run if that changes."
        return { playerLine = pLine, npcLine = nLine, topic = "walk_away", pool = "dt.trader.trade_exchange" }
    end

    -- 2. Player spoken pitch
    local pTopic = "player_buy"
    if giftAmt > 0 and #sellRows > 0 then
        pTopic = "player_gift_shortfall"
    elseif #buyRows > 0 and #sellRows > 0 then
        if net == 0 then
            pTopic = "player_barter_even"
        elseif net > 0 then
            pTopic = "player_barter_pay"
        else
            pTopic = "player_barter_receive"
        end
    elseif #sellRows > 0 then
        pTopic = "player_sell"
    end
    local playerLine = selectFromDialogueDirect("dt.trader.trade_exchange", "trader", "in_person", relationship, seed .. ":p", nil, {
        topic = pTopic, tokens = tokens,
    })
    if not playerLine then
        if #buyRows > 0 and #sellRows > 0 then
            playerLine = "How about " .. sellSummary .. " for " .. buySummary .. "?"
        elseif #sellRows > 0 then
            playerLine = "Got " .. sellSummary .. " if you're buying."
        else
            playerLine = "I'll take " .. buySummary .. " - here's $" .. tostring(netAbs) .. "."
        end
    end

    -- 3. Accepted deal -> trader spoken response (prioritizing physical upgrades & gifts!)
    if result.accepted == true then
        local nTopic = "trader_buy_ok"
        local prog = type(result.progression) == "table" and result.progression or {}
        if giftAmt > 0 then
            nTopic = "trader_gift_shortfall"
        elseif type(prog.crewRecruited) == "table" and prog.crewRecruited.recruited == true then
            nTopic = "trader_crew_recruited"
        elseif type(prog.equippedBags) == "table" and #prog.equippedBags > 0 then
            nTopic = "trader_bag_equipped"
        else
            local hasCooler, hasSupply = false, false
            for _, u in ipairs(type(prog.unlockedUpgrades) == "table" and prog.unlockedUpgrades or {}) do
                if u == "coldStorage" then hasCooler = true end
                if u == "supplyLine" then hasSupply = true end
            end
            if hasCooler then
                nTopic = "trader_cooler"
            elseif hasSupply then
                nTopic = "trader_supply_line"
            elseif #buyRows > 0 and #sellRows > 0 then
                nTopic = (net == 0) and "trader_barter_even" or "trader_barter_mixed"
            elseif #sellRows > 0 then
                nTopic = (request.hadPreferredSell == true) and "trader_sell_preferred" or "trader_sell_ok"
            end
        end
        local npcLine = (giftAmt > 0 and type(result.giftThankYouLine) == "string" and result.giftThankYouLine ~= "" and result.giftThankYouLine)
            or selectFromDialogueDirect("dt.trader.trade_exchange", "trader", "in_person", relationship, seed .. ":n", nil, {
                topic = nTopic, tokens = tokens,
            })
            or "Deal's done. Anything else while my pack's open?"
        return {
            playerLine = playerLine,
            npcLine = npcLine,
            topic = nTopic,
            pool = "dt.trader.trade_exchange",
        }
    end

    -- 4. Refused deal -> natural spoken refusal + contextual follow-up hints
    local reason = tostring(result.reason or "")
    local refTopic = reason
    local followUps = {}
    if reason == "insufficient_money" or reason == "insufficient_currency"
        or reason == "player_insufficient_funds" or reason == "insufficient_funds"
    then
        refTopic = "insufficient_funds"
    elseif reason == "inventory_full" or reason == "over_capacity"
        or reason == "player_capacity_exceeded"
    then
        refTopic = "player_capacity_exceeded"
    elseif reason == "insufficient_stock" or reason == "stock_version_mismatch"
        or reason == "quote_revision_mismatch" or reason == "market_revision_mismatch"
    then
        refTopic = "stock_shifted"
    elseif reason == "trader_hostile_cutoff" then
        refTopic = "trader_hostile_cutoff"
        followUps[#followUps + 1] = {
            id = "apologize_to_trader",
            label = "Look, I'm sorry - let's start fresh.",
        }
    elseif reason == "trader_budget_exhausted" or reason == "trader_insufficient_funds" then
        refTopic = "trader_insufficient_funds"
        if tonumber(result.availableBudget) ~= nil then
            tokens["trade.trader_cash"] = tostring(math.max(0, math.floor(tonumber(result.availableBudget))))
        end
        local sf = math.max(1, math.floor(tonumber(result.shortfall) or math.max(0, netAbs - traderCash)))
        followUps[#followUps + 1] = {
            id = "gift_shortfall_deal",
            label = "Keep the $" .. tostring(sf) .. " difference - call it a favor",
        }
    elseif reason == "appetite_refused" or reason == "appetite_novelty_refused" then
        local firstSell = sellRows[1] and sellRows[1].fullType or nil
        local suggested = suggestBuyerSpecialist(firstSell, context.archetypeID)
        if suggested then
            tokens["trade.suggested_specialist"] = suggested
            refTopic = "appetite_refused_suggest"
        end
    end

    local npcLine = selectFromDialogueDirect("dt.trader.trade_refusal", "trader", "in_person", relationship, seed .. ":r", nil, {
        topic = refTopic, tokens = tokens,
    }) or "Can't close that deal as it stands - let's adjust the offer and try again."

    return {
        playerLine = playerLine,
        npcLine = npcLine,
        topic = refTopic,
        pool = "dt.trader.trade_refusal",
        reason = reason,
        followUps = followUps,
    }
end

local function attachFeelingOverrides(overrides, result)
    overrides = type(overrides) == "table" and overrides or {}
    if type(result) ~= "table" then return overrides end
    local src = result.feeling and result or (type(result.demeanor) == "table" and result.demeanor or nil)
    if type(src) == "table" then
        if src.feeling then overrides.feeling = src.feeling end
        if src.feelingFamily then overrides.feelingFamily = src.feelingFamily end
        if src.feelingIntensity then overrides.feelingIntensity = src.feelingIntensity end
        if src.secondaryFeeling then overrides.secondaryFeeling = src.secondaryFeeling end
        if src.voiceRegister then overrides.voiceRegister = src.voiceRegister end
        if src.socialStyle then overrides.socialStyle = src.socialStyle end
    end
    if result.fedUp == true then overrides.fed_up = true end
    return overrides
end

function Lines.FormatSocialReaction(actResult, relationship, seed)
    actResult = type(actResult) == "table" and actResult or {}
    if type(actResult.responseText) == "string" and actResult.responseText ~= "" then
        return actResult.responseText
    end
    local topic = tostring(actResult.outcome or actResult.actType or "default")
    local poolID = (type(actResult.poolID) == "string" and actResult.poolID ~= "")
        and actResult.poolID or "dt.trader.demeanor_social"
    local overrides = attachFeelingOverrides({ topic = topic }, actResult)
    local line = selectFromDialogueDirect(poolID, "trader", "in_person", relationship, tostring(seed or topic), nil, overrides)
    if (not line or line == "") and poolID ~= "dt.trader.demeanor_social" then
        line = selectFromDialogueDirect("dt.trader.demeanor_social", "trader", "in_person", relationship, tostring(seed or topic), nil, overrides)
    end
    return line or "Watch how you talk out here."
end

function Lines.FormatGiftReaction(giftResult, relationship, seed)
    giftResult = type(giftResult) == "table" and giftResult or {}
    local topic = tostring(giftResult.outcome or "gift_useful")
    local overrides = attachFeelingOverrides({ topic = topic }, giftResult)
    local line = selectFromDialogueDirect("dt.trader.gift_reaction", "trader", "in_person", relationship, tostring(seed or topic), nil, overrides)
    return line or "Appreciate the gesture - rare to see that out here."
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

local function formatEtaText(etaHours)
    local eta = tonumber(etaHours) or 0
    if eta < 0.25 then return "a few minutes" end
    return string.format("~%.1fh", eta)
end

function Lines.RendezvousQuote(quote, relationship, seed)
    quote = type(quote) == "table" and quote or {}
    local dist = math.max(0, math.floor((tonumber(quote.distance) or 0) + 0.5))
    local etaStr = formatEtaText(quote.etaHours)
    local quota = math.max(0, math.floor(tonumber(quote.minQuota) or 0))
    local waived = quote.isFriend == true or quota <= 0
    local strikes = tonumber(quote.timeWasterCount) or 0
    local personality = tostring(quote.personality or "pragmatic")
    local topic = "rv_quote_default"
    if waived then
        topic = "rv_quote_waived"
    elseif strikes > 0 then
        topic = "rv_quote_strike"
    elseif personality == "cautious" and quote.isNight == true then
        topic = "rv_quote_cautious_night"
    elseif personality == "cautious" and quote.isStorm == true then
        topic = "rv_quote_cautious_storm"
    elseif personality == "route_bound" then
        topic = "rv_quote_route_bound"
    elseif personality == "friendly" then
        topic = "rv_quote_friendly"
    end
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_quote", "trader", "radio", relationship, seed or "rv_quote", nil, {
        topic = topic,
        tokens = {
            dist = tostring(dist),
            eta = etaStr,
            quota = tostring(quota),
        },
    })
    if fromDlg then return fromDlg end
    if waived then
        return string.format("Since we know each other, I can swing by (~%dm, ETA %s) - no minimum trade needed. Want me to head over?", dist, etaStr)
    end
    return string.format("I can swing your way - about %dm out, ETA %s. Just make it at least $%d in trade or barter so it's worth the detour. Want me to head over?", dist, etaStr, quota)
end

local RV_REFUSE_TOPICS = {
    hostile = "rv_refuse_hostile",
    negative_approval = "rv_refuse_negative",
    time_waster_cooldown = "rv_refuse_cooldown",
    time_waster_distrust = "rv_refuse_distrust",
    too_far = "rv_refuse_too_far",
    busy_other_player = "rv_refuse_busy",
    already_en_route = "rv_refuse_already",
    low_trust = "rv_refuse_low_trust",
}

local RV_SIGNAL_REFUSE_REASONS = {
    trader_position_unavailable = true,
    actor_group_not_found = true,
    faction_not_found = true,
    core_actor_missing = true,
    survivor_world_unavailable = true,
    provider_movement_unavailable = true,
    destination_position_not_found = true,
    movement_start_failed = true,
    route_failed = true,
}

local RV_DEAD_CHANNEL_REASONS = {
    actor_retired = true,
    trader_not_found = true,
}

function Lines.RendezvousRefuse(reason, relationship, seed, intel)
    local r = tostring(reason or "route_failed")
    if RV_DEAD_CHANNEL_REASONS[r] == true then
        return "*static* ...no signal on this frequency."
    end
    if RV_SIGNAL_REFUSE_REASONS[r] == true then
        return "Static's too thick to lock a route right now - hail me again once we're back in range."
    end
    local topic = RV_REFUSE_TOPICS[r] or "rv_refuse_default"
    local base = selectFromDialogue("dt.trader.rendezvous_refuse", "trader", "radio", relationship, seed or ("rv_refuse:" .. r), nil, {
        topic = topic,
    }) or "Can't swing your way right now - catch us on the road."
    if type(intel) ~= "table" then return base end
    local extra = {}
    local loc = type(intel.currentLocation) == "string" and intel.currentLocation ~= "" and intel.currentLocation or nil
    local dest = type(intel.destinationName) == "string" and intel.destinationName ~= "" and intel.destinationName or nil
    if loc and dest then
        extra[#extra + 1] = string.format("I'm %s headed toward %s - you can catch us on the road.", loc, dest)
    elseif dest then
        extra[#extra + 1] = string.format("Headed toward %s right now if you want to catch us on the road.", dest)
    elseif loc then
        extra[#extra + 1] = string.format("I'm %s right now if you want to catch up.", loc)
    end
    if intel.canBid == true and (tonumber(intel.startingBid) or 0) > 0 then
        local bid = math.floor(tonumber(intel.startingBid))
        if intel.isOutbid == true then
            extra[#extra + 1] = string.format("Or put up at least $%d cash on arrival to outbid my current buyer.", bid)
        elseif type(intel.wantedItemLabel) == "string" and intel.wantedItemLabel ~= "" then
            extra[#extra + 1] = string.format("Or promise $%d cash on arrival (or %s waiting for me) and I'll swing over.",
                bid, intel.wantedItemLabel)
        else
            extra[#extra + 1] = string.format("Or promise $%d cash in hand when I pull up to make the detour worth my while.", bid)
        end
    end
    if #extra > 0 then
        return base .. " " .. table.concat(extra, " ")
    end
    return base
end

function Lines.RendezvousBidAccepted(fee, dist, relationship, seed)
    local f = math.max(0, math.floor(tonumber(fee) or 0))
    local line = selectFromDialogue("dt.trader.rendezvous_bid_accepted", "trader", "radio", relationship, seed or "rv_bid_acc", nil, {
        tokens = { fee = tostring(f) },
    })
    return line or string.format("Money talks. Have $%d cash ready when I pull up - heading your way now.", f)
end

function Lines.RendezvousBidHaggle(outcome, fee, relationship, seed)
    local f = math.max(0, math.floor(tonumber(fee) or 0))
    local line = selectFromDialogue("dt.trader.rendezvous_bid_haggle", "trader", "radio", relationship, seed or "rv_bid_hag", nil, {
        tokens = { fee = tostring(f) },
    })
    return line or string.format("Alright, I can come down to $%d cash when I pull up. Deal or not?", f)
end

function Lines.RendezvousAccept(info, relationship, seed)
    info = type(info) == "table" and info or {}
    local dist = math.max(0, math.floor((tonumber(info.distance) or 0) + 0.5))
    local etaStr = formatEtaText(info.etaHours)
    local quota = math.max(0, math.floor(tonumber(info.minQuota) or 0))
    local waived = quota <= 0
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_accept", "trader", "radio", relationship, seed or "rv_accept", nil, {
        topic = waived and "rv_accept_waived" or "rv_accept_quota",
        tokens = {
            dist = tostring(dist),
            eta = etaStr,
            quota = tostring(quota),
        },
    })
    if fromDlg then return fromDlg end
    if waived then
        return string.format("Copy that - heading your way now (~%dm, ETA %s).", dist, etaStr)
    end
    return string.format("Deal - heading your way (~%dm, ETA %s). Have at least $%d in trade or barter ready when I get there.", dist, etaStr, quota)
end

function Lines.RendezvousDecline(relationship, seed)
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_decline", "trader", "radio", relationship, seed or "rv_decline")
    if fromDlg then return fromDlg end
    return "Fair enough - I'll stay on my route. Hail me if you change your mind."
end

function Lines.RendezvousCallApproaching(meta, relationship, seed)
    meta = type(meta) == "table" and meta or {}
    local dist = math.max(10, math.floor((tonumber(meta.distance) or 140) + 0.5))
    local fromDlg = selectFromDialogue("dt.trader.rv_call_approaching", "trader", "radio", relationship,
        seed or "rv_call_app", nil, {
            tokens = { dist = tostring(dist) },
        })
    if fromDlg then return fromDlg end
    return string.format("Coming up the road toward your spot - about %dm out. Area clear for us to pull in?", dist)
end

function Lines.RendezvousCallArrived(meta, relationship, seed)
    meta = type(meta) == "table" and meta or {}
    local fee = math.max(0, math.floor(tonumber(meta.promisedFee) or 0))
    local quota = math.max(0, math.floor(tonumber(meta.minQuota) or 0))
    local topic = (fee > 0) and "rv_call_arr_fee"
        or ((quota > 0) and "rv_call_arr_quota" or "rv_call_arr_waived")
    local fromDlg = selectFromDialogue("dt.trader.rv_call_arrived", "trader", "radio", relationship,
        seed or "rv_call_arr", nil, {
            topic = topic,
            tokens = {
                fee = tostring(fee),
                quota = tostring(quota),
            },
        })
    if fromDlg then return fromDlg end
    if fee > 0 then
        return string.format("Right outside your coordinates - bring the $%d cash we shook on and come meet us.", fee)
    elseif quota > 0 then
        return string.format("We're right outside your coordinates - come meet us for that $%d in business before we roll out.", quota)
    end
    return "We're right outside your coordinates with the packs ready. Come meet us before we roll out."
end

function Lines.RendezvousArrival(minQuota, relationship, seed)
    local quota = math.max(0, math.floor(tonumber(minQuota) or 0))
    local waived = quota <= 0
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_arrival", "trader", "in_person", relationship, seed or "rv_arrival", nil, {
        topic = waived and "rv_arrival_waived" or "rv_arrival_quota",
        tokens = {
            quota = tostring(quota),
        },
    })
    if fromDlg then return fromDlg end
    if waived then
        return "Made it to your spot right on time. Let's open the packs and see what you need."
    end
    return string.format("Made it to your spot. Let's move at least $%d in trade or barter like we agreed so the walk pays off.", quota)
end

function Lines.RendezvousIntercept(route, relationship, seed)
    route = type(route) == "table" and route or {}
    local quota = math.max(0, math.floor(tonumber(route.minQuota) or 0))
    local origQuota = math.max(0, math.floor(tonumber(route.originalMinQuota) or quota))
    local savedDist = math.max(1, math.floor((tonumber(route.distanceSaved) or 0) + 0.5))
    local waived = quota <= 0
    local reduced = (not waived) and (route.quotaReduced == true or quota < origQuota)
    local topic = waived and "rv_intercept_waived"
        or (reduced and "rv_intercept_reduced" or "rv_intercept_quota")
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_intercept", "trader", "in_person", relationship, seed or "rv_intercept", nil, {
        topic = topic,
        tokens = {
            quota = tostring(quota),
            saved_dist = tostring(savedDist),
        },
    })
    if fromDlg then return fromDlg end
    if waived then
        return string.format("Good call meeting me out here - saved me about %dm of hauling. Let's trade right here.", savedDist)
    elseif reduced then
        return string.format("Didn't expect you to come meet me halfway - saved me about %dm. Let's call it $%d minimum instead and open the packs right here.", savedDist, quota)
    end
    return string.format("Saved me the last %dm of the haul. Let's move at least $%d in trade or barter right here.", savedDist, quota)
end

local RV_PROG_TOPICS = {
    generous = "rv_prog_generous",
    fulfilled = "rv_prog_fulfilled",
    partial = "rv_prog_partial",
    shortfall = "rv_prog_shortfall",
    wasted = "rv_prog_wasted",
}

function Lines.RendezvousProgress(summary, relationship, seed)
    summary = type(summary) == "table" and summary or {}
    local status = tostring(summary.status or "fulfilled")
    local fulfilled = math.max(0, math.floor(tonumber(summary.fulfilled) or 0))
    local required = math.max(0, math.floor(tonumber(summary.required) or 0))
    local remaining = math.max(0, math.floor(tonumber(summary.remaining) or math.max(0, required - fulfilled)))
    local fromDlg = selectFromDialogue("dt.trader.rendezvous_progress", "trader", "in_person", relationship, seed or ("rv_prog:" .. status), nil, {
        topic = RV_PROG_TOPICS[status] or "rv_prog_default",
        tokens = {
            fulfilled = tostring(fulfilled),
            quota = tostring(required),
            remaining = tostring(remaining),
        },
    })
    if fromDlg then return fromDlg end
    return "Appreciate the business - safe travels out here."
end

local HAGGLE_OUTCOME_POOLS = {
    empty_counter = "dt.trader.haggle_empty_counter",
    radio_blocked = "dt.trader.haggle_radio_blocked",
    accepted = "dt.trader.haggle_accepted",
    counter = "dt.trader.haggle_counter",
    counter_accepted = "dt.trader.haggle_counter_accepted",
    rejected = "dt.trader.haggle_rejected",
    walked_away = "dt.trader.haggle_walkaway",
    locked = "dt.trader.haggle_locked",
}

function Lines.FormatHaggleReply(result, relationship, seed)
    pcall(require, "DTCommon/Dialogue/Social/trader_haggle")
    result = type(result) == "table" and result or {}
    local outcome = tostring(result.outcome or "rejected")
    local poolID = HAGGLE_OUTCOME_POOLS[outcome] or "dt.trader.haggle_rejected"
    local pct = math.floor(((tonumber(result.appliedDiscount or result.discount) or 0) * 100) + 0.5)
    local cpct = math.floor(((tonumber(result.counterDiscount) or 0) * 100) + 0.5)
    local tokens = {
        pct = tostring(math.max(1, pct)),
        counter_pct = tostring(math.max(1, cpct)),
    }
    if type(result.wantedItemName) == "string" and result.wantedItemName ~= "" then
        tokens.wanted_item = result.wantedItemName
    end
    local reasonTag = tostring(result.reasonTag or "default")
    local topic = reasonTag
    if outcome == "rejected" and result.lastWarning == true then
        topic = (reasonTag == "greedy") and "greedy_warning" or "last_warning"
    end
    local extra = {
        topic = topic,
        tokens = tokens,
    }
    local line = selectFromDialogue(poolID, "trader", "in_person", relationship,
        tostring(seed or ("haggle:" .. outcome)), nil, extra)
    if line and line ~= "" then return line end
    if type(result.replyText) == "string" and result.replyText ~= "" then
        return result.replyText
    end
    if outcome == "empty_counter" then
        return "Put something on the table first, then we'll talk numbers."
    elseif outcome == "radio_blocked" then
        return "Wait till we're face to face before trying to talk me down."
    elseif outcome == "accepted" or outcome == "counter_accepted" then
        return string.format("Alright, %d percent better on this deal.", math.max(1, pct))
    elseif outcome == "counter" then
        return string.format("Too steep. Meet me at %d percent and we've got a deal.", math.max(1, cpct))
    elseif outcome == "walked_away" or outcome == "locked" then
        return "Prices are final for today - take it or leave it."
    end
    return "Can't budge on that. Try a fairer ask or throw in something I'm looking for."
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
