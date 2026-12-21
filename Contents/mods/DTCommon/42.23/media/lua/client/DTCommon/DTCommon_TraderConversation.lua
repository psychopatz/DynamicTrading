-- Shared Dynamic Trading trader conversation content/open path.
-- Provider modules authorize access and supply transport; this module owns the
-- trader-facing content and uses the Core conversation session shell.

DTCommon = DTCommon or {}
DTCommon.TraderConversation = DTCommon.TraderConversation or {}

local Conversation = DTCommon.TraderConversation
local CoreClient = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local SemanticFoundation = require
    "PsychopatzCore/ConvoEngine/Foundation"
local ActorNames = require
    "PsychopatzCore/Actors/PsychopatzActorNames"
local Landing = require
    "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"
local TextCatalog = require
    "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"
local Text = require "PsychopatzCore/UI/Conversation/PsychopatzConversationText"
local SemanticPack = require "DTCommon/DTCommon_SemanticPack"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"

if SemanticPack and type(SemanticPack.Init) == "function" then
    SemanticPack.Init()
end

local TRADE_TEXT_SOURCE = TextCatalog.Source({
    modID = "DTCommon",
    target = "dynamic_trading/trade/opening",
    domain = "dtcommon.conversation.dynamic_trading.trade.opening",
})
local REFERRAL_TEXT_SOURCE = TextCatalog.Source({
    modID = "DTCommon",
    target = "dynamic_trading/caravan/referral/guard",
    domain = "dthoomans.conversation.dynamic_trading.caravan.referral.guard",
})
local GOODBYE_TEXT_SOURCE = TextCatalog.Source({
    modID = "PsychopatzCore",
    target = "social/goodbye/closing",
    domain = "pnc.social.goodbye.closing",
})

local function localizedText(source, key, fallback)
    if not source then return fallback end
    TextCatalog.EnsureSource(source, { key })
    return Text.Resolve(TextCatalog.Payload(source, key), fallback)
end

local function foundationResponse(poolID, seed, fallback)
    if SemanticFoundation
        and type(SemanticFoundation.GetResponse) == "function"
    then
        local variant = SemanticFoundation.GetResponse(poolID, { seed = seed })
        if type(variant) == "table" then
            local text = (DTCommon and type(DTCommon.TConvo) == "function" and variant.templateID)
                and DTCommon.TConvo(variant.templateID, variant.fallback)
                or variant.fallback
            if text and tostring(text) ~= "" and tostring(text) ~= tostring(variant.templateID) then
                return tostring(text)
            end
        end
    end
    return fallback
end

local function foundationPhrase(templateID, style, seed, fallback)
    if SemanticFoundation
        and type(SemanticFoundation.GetPhrase) == "function"
    then
        local phrase = SemanticFoundation.GetPhrase(
            templateID,
            style,
            { seed = seed }
        )
        if type(phrase) == "table" then
            local text = (DTCommon and type(DTCommon.TConvo) == "function" and phrase.templateID)
                and DTCommon.TConvo(phrase.templateID, phrase.fallback)
                or phrase.fallback
            text = text and tostring(text) or ""
            if text ~= "" and text ~= tostring(phrase.templateID) and not string.find(text, "%%s", 1, true) then
                return text
            end
        end
    end
    return fallback
end

Conversation.EXTERNAL_OPENER_ID = DTCommon.TRADER_NAMESPACE
    or "DT.trader"
Conversation.ProviderTransports =
    Conversation.ProviderTransports or {}
Conversation.PendingOpens = Conversation.PendingOpens or {}

local PENDING_OPEN_MAX_ATTEMPTS = 120
local PENDING_OPEN_TICK_HOOK = false

local function copyOptions(options)
    local copy = {}
    for key, value in pairs(type(options) == "table" and options or {}) do
        copy[key] = value
    end
    return copy
end

local function processPendingOpens()
    for key, pending in pairs(Conversation.PendingOpens) do
        pending.attempts = (tonumber(pending.attempts) or 0) + 1
        if pending.attempts > PENDING_OPEN_MAX_ATTEMPTS then
            Conversation.PendingOpens[key] = nil
        else
            local options = copyOptions(pending.options)
            options._pendingRetry = true
            local opened, reason = Conversation.Open(
                pending.traderID,
                pending.actorID,
                options
            )
            if opened ~= nil or reason ~= "core_actor_projection_pending" then
                Conversation.PendingOpens[key] = nil
            end
        end
    end
end

local function queuePendingOpen(traderID, actorID, options)
    local key = tostring(traderID) .. "|" .. tostring(actorID)
    Conversation.PendingOpens[key] = {
        traderID = tostring(traderID),
        actorID = tostring(actorID),
        options = copyOptions(options),
        attempts = 0,
    }
    if not PENDING_OPEN_TICK_HOOK
        and Events and Events.OnTick
        and type(Events.OnTick.Add) == "function"
    then
        Events.OnTick.Add(processPendingOpens)
        PENDING_OPEN_TICK_HOOK = true
    end
end

function Conversation.RegisterProviderTransport(providerID, transport)
    providerID = tostring(providerID or "")
    if providerID == "" or type(transport) ~= "function" then
        return false, "conversation_transport_invalid"
    end
    Conversation.ProviderTransports[providerID] = transport
    return true, providerID
end

local function recordFor(traderID)
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.GetRecord) ~= "function" then
        return nil
    end
    return service.GetRecord(tostring(traderID or ""))
end

local function resolveActorReference(reference)
    if CoreClient and type(CoreClient.Resolve) == "function" then
        return CoreClient.Resolve(reference)
    end
    local actor = CoreClient and type(CoreClient.GetActor) == "function"
        and CoreClient.GetActor(reference) or nil
    if actor then
        return actor, {
            canonicalActorID = actor.actorID,
            aliasKind = "canonical",
            sourceReference = tostring(reference or ""),
        }
    end
    return nil, "actor_not_found"
end

local function sameActorReference(left, right, canonical)
    if tostring(left or "") == tostring(right or "") then return true end
    if not canonical then return false end
    local resolved = resolveActorReference(left)
    return resolved ~= nil
        and tostring(resolved.actorID or "") == tostring(canonical)
end

local function traderForNPC(npcID)
    npcID = tostring(npcID or "")
    if npcID == "" then return nil, nil end
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then
        return nil, nil
    end
    local foundID
    local foundRecord
    local selected = resolveActorReference(npcID)
    local canonical = selected and selected.actorID or nil
    service.ForEach(function(traderID, record)
        if foundID or type(record) ~= "table" then return end
        local ca = type(record.ca) == "table" and record.ca or {}
        local matched = sameActorReference(ca.actorID, npcID, canonical)
            or sameActorReference(record.p or record.l, npcID, canonical)
        if not matched then
            for _, memberID in ipairs(record.m or {}) do
                if sameActorReference(memberID, npcID, canonical) then
                    matched = true
                    break
                end
            end
        end
        if matched then
            foundID = tostring(traderID)
            foundRecord = record
        end
    end)
    return foundID, foundRecord
end

local function placeName(id)
    if id == nil then return nil end
    local places = DTCommon and DTCommon.PlacePresentation or nil
    if places and type(places.Resolve) == "function" then
        local resolved = places.Resolve(id)
        if resolved then return resolved end
    end
    return nil
end

local function displayName(projection, record, fallback)
    local isFemale = projection and projection.isFemale
    if isFemale == nil and record then
        if type(record.isFemale) == "boolean" then
            isFemale = record.isFemale
        elseif record.g == "Female" then
            isFemale = true
        elseif record.g == "Male" then
            isFemale = false
        end
    end
    local source = {
        identity = projection and projection.identity
            or record and record.identity,
        displayName = projection and (
            projection.displayName or projection.label or projection.name
        ) or record and record.n,
        identitySeed = projection and projection.identitySeed
            or record and record.identitySeed,
        isFemale = isFemale,
    }
    local parts = ActorNames.ResolveParts(source, {
        resolveNickname = true,
    })
    return tostring(
        fallback
            or parts.displayName
            or projection and (
                projection.displayName
                    or projection.label
                    or projection.name
            )
            or record and record.n
            or "Trader"
    )
end

local function identityParts(projection, record, fallback)
    local isFemale = projection and projection.isFemale
    if isFemale == nil and record then
        if type(record.isFemale) == "boolean" then
            isFemale = record.isFemale
        elseif record.g == "Female" then
            isFemale = true
        elseif record.g == "Male" then
            isFemale = false
        end
    end
    local source = {
        identity = projection and projection.identity
            or record and record.identity,
        displayName = projection and (
            projection.displayName or projection.label or projection.name
        ) or record and record.n or fallback,
        identitySeed = projection and projection.identitySeed
            or record and record.identitySeed,
        isFemale = isFemale,
    }
    return ActorNames.ResolveParts(source, {
        resolveNickname = true,
    })
end

local function knowledgeKey(value)
    value = type(value) == "table" and value or {}
    return table.concat({
        tostring(value.state or ""),
        tostring(value.nameKnown == true),
        tostring(value.knownName or ""),
        tostring(value.knownNickname or ""),
        tostring(value.knownSurname or ""),
        tostring(value.factionKnown == true),
        tostring(value.factionID or ""),
        tostring(value.factionName or ""),
        tostring(value.roleKnown == true),
        tostring(value.knownRoleID or ""),
        tostring(value.knownRoleLabel or ""),
        tostring(value.revision or 0),
    }, "|")
end

local function actorKnowledge(actorID, projection, options, record)
    local provider = options.provider
        or projection and projection.provider
        or record and record.ca and record.ca.provider
        or "Core"
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if options.skipKnowledgeRequest ~= true then
        if akClient and type(akClient.Request) == "function" then
            pcall(akClient.Request, actorID)
        elseif CoreClient.RequestActorKnowledge then
            pcall(CoreClient.RequestActorKnowledge, actorID, {
                provider = provider,
            })
        end
    end
    local knowledge
    if akClient and type(akClient.Get) == "function" then
        local ok, value = pcall(akClient.Get, actorID)
        if ok and type(value) == "table" then knowledge = value end
    end
    -- DTAbstract strictly uses authoritative knowledge (ActorKnowledgeClient
    -- / registered provider adapters). NEVER accept SurvivorWorldClient's
    -- discoveryPhase shortcut or uncontacted rawFallback (which leaks full
    -- canonical names like "Janine Major" before introductions).
    if not knowledge and CoreClient.GetActorKnowledge then
        local ok, value = pcall(
            CoreClient.GetActorKnowledge,
            actorID,
            { provider = provider }
        )
        if ok and type(value) == "table"
            and value.rawFallback ~= true
            and not (provider == "DTAbstract" and value.discoveryPhase ~= nil)
        then
            knowledge = value
        end
    end
    if knowledge then
        local parts = knowledge.identity
        if not parts and knowledge.state == "known"
            and knowledge.nameKnown == true
        then
            parts = identityParts(projection, record, knowledge.knownName)
        end
        if parts then
            knowledge.identity = parts
            knowledge.knownIdentity = parts
            knowledge.nicknameKnown = knowledge.nicknameKnown == true
                or knowledge.knownNickname ~= nil
            knowledge.surnameKnown = knowledge.surnameKnown == true
                or knowledge.knownSurname ~= nil
        end
        return knowledge
    end
    return {
        actorID = actorID,
        provider = provider,
        state = "unknown",
        identity = nil,
        knownIdentity = nil,
        nameKnown = false,
        knownName = nil,
        nicknameKnown = false,
        knownNickname = nil,
        surnameKnown = false,
        knownSurname = nil,
        factionKnown = false,
        factionID = nil,
        factionName = nil,
        revision = projection and projection.revision or 0,
    }
end

local function destinationResponse(record)
    local ca = record and record.ca or {}
    local name = placeName(ca.destinationSettlementID)
    if name then return "I'm heading toward " .. name .. "." end
    return "I can't confirm where I'm heading next yet."
end

local function originResponse(record)
    local ca = record and record.ca or {}
    local name = placeName(
        ca.originSettlementID
            or ca.currentSettlementID
            or ca.homeSettlementID
    )
    if name then return "I came from " .. name .. "." end
    return "I can't confirm where I came from."
end

local function isBroadcastTopic(top)
    if type(top) ~= "table" then return false end
    local meta = type(top.meta) == "table" and top.meta or nil
    if meta and (
        (type(meta.channelName) == "string" and meta.channelName ~= "")
        or (type(meta.showName) == "string" and meta.showName ~= "")
    ) then
        return true
    end
    local topic = tostring(top.topic or "")
    return string.sub(topic, 1, 5) == "news_"
        or string.sub(topic, 1, 6) == "radio_"
        or string.sub(topic, 1, 5) == "aebs_"
        or string.sub(topic, 1, 10) == "open_band_"
        or topic == "survivor_radio"
        or topic == "military_comms"
        or topic == "numbers_station"
        or topic == "cannibal_radio"
        or topic == "pastor_radio"
end

local function resolveConvoDSLText(poolID, ctx, tokens, fallback)
    local dsl = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ConvoDSL or nil
    if dsl and type(dsl.EnsurePoolLoaded) == "function" then
        pcall(dsl.EnsurePoolLoaded, poolID)
    end
    local catalog = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.ResponseCatalog or nil
    if catalog and type(catalog.Select) == "function" then
        local ok, variant = pcall(catalog.Select, poolID, ctx or {})
        if ok and type(variant) == "table" and type(variant.fallback) == "string"
            and variant.fallback ~= ""
        then
            local text = variant.fallback
            if type(tokens) == "table" then
                text = string.gsub(text, "{([%w_%.]+)}", function(key)
                    local val = tokens[key]
                    return val ~= nil and tostring(val) or ""
                end)
            end
            return text
        end
    end
    return fallback
end

local function formatRoadNewsTopic(top)
    if top.topic == "threat_pattern_7d" then
        return resolveConvoDSLText(
            "dt.trader.road_news",
            { topic = "threat_pattern_7d" },
            nil,
            "We've been hearing about raids non-stop this past week - stay sharp on the road."
        )
    end
    local timeLabel = tostring(top.timeLabel or "earlier")
    local locLabel = tostring(top.locationLabel or "")
    local headline = type(top.headline) == "string"
        and (top.headline:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    local subjectLabel = type(top.subjectLabel) == "string"
        and (top.subjectLabel:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    local summary = headline ~= "" and headline or subjectLabel
    if string.find(summary, "^[%w_]+%.[%w_.]+$") or string.find(summary, "^[%l%d]+_[%l%d_]+$") then
        summary = string.gsub(summary, "[%._]+", " ")
    end
    summary = string.gsub(summary, "%.+$", "")

    if isBroadcastTopic(top) then
        local meta = type(top.meta) == "table" and top.meta or {}
        local channel = tostring(meta.channelName or meta.showName or "")
        if channel == "" and (
            string.find(summary, "News", 1, true)
            or string.find(summary, "Radio", 1, true)
            or string.find(summary, "TV", 1, true)
            or string.find(summary, "Channel", 1, true)
        ) then
            channel = summary
        end
        local tokens = {
            ["slot.broadcast.channel"] = channel,
            ["slot.gossip_time"] = timeLabel,
            ["slot.gossip_summary"] = summary,
        }
        if channel ~= "" and summary ~= "" and string.lower(summary) ~= string.lower(channel) then
            return resolveConvoDSLText(
                "dt.trader.road_news",
                { topic = "broadcast_channel_headline" },
                tokens,
                "Caught " .. channel .. " on the air " .. timeLabel .. " - " .. summary .. "."
            )
        end
        if channel ~= "" then
            return resolveConvoDSLText(
                "dt.trader.road_news",
                { topic = "broadcast_channel_only" },
                tokens,
                "Caught " .. channel .. " on the air " .. timeLabel .. ", though the signal was rough."
            )
        end
        if summary ~= "" then
            return resolveConvoDSLText(
                "dt.trader.road_news",
                { topic = "broadcast_generic" },
                tokens,
                "Heard " .. summary .. " " .. timeLabel .. "."
            )
        end
        return "Caught some static on the airwaves " .. timeLabel .. ", nothing clear."
    end

    local tokens = {
        ["slot.gossip_time"] = timeLabel,
        ["slot.gossip_summary"] = summary,
        ["scene.location"] = locLabel,
    }
    if locLabel ~= "" and locLabel ~= "nearby" and locLabel ~= "around here" then
        return resolveConvoDSLText(
            "dt.trader.road_news",
            { topic = "road_location" },
            tokens,
            "Word on the road " .. timeLabel .. " is there was "
                .. summary .. " over near " .. locLabel .. "."
        )
    end
    return resolveConvoDSLText(
        "dt.trader.road_news",
        { topic = "road_nearby" },
        tokens,
        "Word on the road " .. timeLabel .. " is there was "
            .. summary .. " nearby."
    )
end

local function detectWeatherTag()
    local envSvc = PsychopatzCore and PsychopatzCore.Environment or nil
    if not envSvc then
        local ok, loaded = pcall(require, "PsychopatzCore/World/PsychopatzEnvironment")
        if ok and type(loaded) == "table" then envSvc = loaded end
    end
    if envSvc and type(envSvc.Get) == "function" then
        local snap = envSvc.Get(false)
        if type(snap) == "table" and snap.weatherTag then
            if snap.weatherTag == "blizzard" then return "snow" end
            if snap.weatherTag == "storm" then return "rain" end
            return snap.weatherTag
        end
    end
    local cm = getClimateManager and getClimateManager() or nil
    if not cm then return "clear" end
    local raining = (type(cm.isRaining) == "function" and cm:isRaining() == true)
        or (type(cm.getRainIntensity) == "function" and (tonumber(cm:getRainIntensity()) or 0) > 0.05)
    if raining then return "rain" end
    local snowing = (type(cm.isSnowing) == "function" and cm:isSnowing() == true)
        or (type(cm.getSnowIntensity) == "function" and (tonumber(cm:getSnowIntensity()) or 0) > 0.05)
    if snowing then return "snow" end
    local fog = type(cm.getFogIntensity) == "function"
        and (tonumber(cm:getFogIntensity()) or 0) or 0
    if fog > 0.25 then return "fog" end
    local wind = type(cm.getWindIntensity) == "function"
        and (tonumber(cm:getWindIntensity()) or 0) or 0
    if wind > 0.6 then return "wind" end
    local temp = type(cm.getTemperature) == "function"
        and tonumber(cm:getTemperature()) or nil
    if temp and temp <= 4 then return "cold" end
    if temp and temp >= 28 then return "hot" end
    return "clear"
end

local WEATHER_FALLBACKS = {
    rain = "At least the rain covers our footsteps.",
    snow = "Snow makes every track easy to follow out there.",
    fog = "Hard to see far in this fog. Keep your eyes open.",
    wind = "Wind's howling today. Makes it harder to hear them coming.",
    cold = "Bitter cold out here. Hard on a long haul.",
    hot = "Heat like this wears you down fast on the road.",
    clear = "Clear skies for once. Makes the road a bit easier to read.",
}

local function weatherResponse()
    local tag = detectWeatherTag()
    return resolveConvoDSLText(
        "dt.trader.weather",
        { topic = tag },
        nil,
        WEATHER_FALLBACKS[tag] or WEATHER_FALLBACKS.clear
    )
end

local function formatSelectorLabel(sel)
    local text = tostring(sel or "")
    text = string.gsub(text, "^[a-z]+:", "")
    text = string.gsub(text, "Quality%.", "")
    text = string.gsub(text, "Beverage", "")
    text = string.gsub(text, "Liquid", "")
    text = string.gsub(text, "FoodNonPerishable", "canned ")
    text = string.gsub(text, "Gardening", "")
    text = string.gsub(text, "Resource", "")
    text = string.gsub(text, "Electronics", "")
    text = string.gsub(text, "Container", "")
    text = string.gsub(text, "Literature", "")
    text = string.gsub(text, "Clothing", "")
    text = string.gsub(text, "(%l)(%u)", "%1 %2")
    text = string.gsub(text, "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return string.lower(text)
end

local function summarizeSelectors(list, limit)
    if type(list) ~= "table" or #list == 0 then return nil end
    local out, seen = {}, {}
    local cap = math.min(#list, limit or 3)
    for i = 1, #list do
        if #out >= cap then break end
        local label = formatSelectorLabel(list[i])
        if label ~= "" and not seen[label] then
            seen[label] = true
            out[#out + 1] = label
        end
    end
    if #out == 0 then return nil end
    return table.concat(out, ", ")
end

local function buyingPolicyResponse(traderID, context)
    local rec = recordFor(traderID)
    local specID = rec and (rec.sp or (rec.ca and rec.ca.specialtyID)) or nil
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local arch = specID and archReg and type(archReg.Get) == "function"
        and archReg.Get(specID) or nil
    local archLabel = (arch and arch.label) or "Trader"
    local buyPolicy = arch and arch.buyPolicy or nil
    local buying = summarizeSelectors(buyPolicy and buyPolicy.prefers, 3) or "useful supplies"
    local settlementID = (type(context) == "table" and context.settlementID)
        or (rec and type(rec.ca) == "table" and (rec.ca.currentSettlementID or rec.ca.homeSettlementID or rec.ca.lastSettlementID))
        or nil
    if settlementID and settlementID ~= "" then
        local wanted = rawget(DTCommon, "WantedOrders")
        local orders = wanted and type(wanted.GenerateForSettlement) == "function"
            and wanted.GenerateForSettlement(settlementID) or nil
        local wText = wanted and wanted.FormatSummary and wanted.FormatSummary(orders) or nil
        if wText and wText ~= "" then
            buying = buying .. " (especially " .. tostring(wText) .. ")"
        end
    end
    local refusing = summarizeSelectors(buyPolicy and buyPolicy.refuses, 3) or "rotten junk"
    local app = rawget(DTCommon, "TraderAppetite")
    local quirk = (app and type(app.ResolveQuirk) == "function") and app.ResolveQuirk(rec) or "none"
    local quirkHint = ""
    if quirk == "smoker" then
        quirkHint = " I'll make an exception for smokes, though."
    elseif quirk == "teetotaler" then
        quirkHint = " Keep the booze to yourself."
    elseif quirk == "bookworm" then
        quirkHint = " Always got time for a good book, too."
    end
    local tokens = {
        ["market.archetype_label"] = tostring(archLabel),
        ["market.buying_summary"] = tostring(buying),
        ["market.refusing_summary"] = tostring(refusing),
        ["market.quirk_hint"] = quirkHint,
    }
    local fallback = "As a " .. tostring(archLabel) .. ", I'm mostly buying " .. tostring(buying)
        .. ". Don't bother bringing me " .. tostring(refusing) .. "." .. quirkHint
    return resolveConvoDSLText(
        "dt.trader.market_rumors",
        { topic = "buying_policy" },
        tokens,
        fallback
    )
end

local function marketRumorResponse(traderID, context)
    local rec = recordFor(traderID)
    local settlementID = (type(context) == "table" and context.settlementID)
        or (rec and type(rec.ca) == "table" and (rec.ca.currentSettlementID or rec.ca.homeSettlementID or rec.ca.lastSettlementID))
        or nil
    local topic = "default"
    local tokens = {}
    if settlementID and settlementID ~= "" then
        tokens["market.settlement"] = tostring(settlementID)
        local pres = rawget(DTCommon, "MarketEventPresentation")
        local summary = pres and type(pres.Summary) == "function" and pres.Summary(settlementID, rec) or nil
        local top = summary and summary.events and summary.events[1] or nil
        if top then
            topic = tostring(top.convoTopic or top.eventType or "default")
            tokens["market.event_type"] = tostring(top.eventType or "")
            tokens["market.target_label"] = tostring(top.targetLabel or top.targetKey or "")
            tokens["market.cause"] = tostring(top.cause or "")
            if top.actorHint then tokens["market.actor"] = tostring(top.actorHint) end
        else
            local wanted = rawget(DTCommon, "WantedOrders")
            local orders = wanted and type(wanted.GenerateForSettlement) == "function"
                and wanted.GenerateForSettlement(settlementID) or nil
            local wText = wanted and wanted.FormatSummary and wanted.FormatSummary(orders) or nil
            if wText then
                topic = "wanted"
                tokens["market.wanted_label"] = wText
            end
        end
    end
    return resolveConvoDSLText(
        "dt.trader.market_rumors",
        { topic = topic },
        tokens,
        "Prices are steady enough for now. Just depends on what rolls in off the road."
    )
end

local function newsResponse(traderID)
    local knowledge = DTCommon and DTCommon.WorldKnowledge or nil
    if knowledge and type(knowledge.BuildConversationContext) == "function" then
        local ok, context = pcall(
            knowledge.BuildConversationContext,
            traderID,
            {}
        )
        local statements = ok and context
            and context.npcGossip
            and context.npcGossip.statements or nil
        if type(statements) == "table" and statements[1] then
            return tostring(statements[1])
        end
    end
    local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if WKG and type(WKG.QueryConversationTopics) == "function" then
        local worldHour = getGameTime and getGameTime() and getGameTime().getWorldAgeHours
            and tonumber(getGameTime():getWorldAgeHours()) or 0
        local topics = WKG.QueryConversationTopics(traderID, {
            actorID = traderID,
            worldHour = worldHour,
            worldDay = math.floor(worldHour / 24),
        }, { limit = 1, includeBanter = false })
        local top = type(topics) == "table" and topics[1] or nil
        if top and type(top.subjectLabel) == "string" and top.subjectLabel ~= "" then
            return formatRoadNewsTopic(top)
        end
    end
    return foundationPhrase(
        "gossip.unknown",
        "neutral",
        traderID,
        "I haven't heard any news lately."
    )
end

local function identityResponse(knowledge, fallbackName)
    knowledge = type(knowledge) == "table" and knowledge or {}
    if knowledge.nameKnown == false then
        return "I haven't told you my name yet."
    end
    return "I'm " .. tostring(
        knowledge.knownName or fallbackName or "the caravan trader"
    ) .. "."
end

local function traderFamiliarity(context)
    local rel = type(context) == "table" and type(context.relationship) == "table"
        and context.relationship or nil
    return math.max(0, rel and (tonumber(rel.familiarity) or tonumber(rel.trust) or tonumber(rel.affinity)) or 0)
end

local function repeatAskReply(context, facetKey, value)
    context.knownFacetAskCounts = type(context.knownFacetAskCounts) == "table"
        and context.knownFacetAskCounts or {}
    local count = (tonumber(context.knownFacetAskCounts[facetKey]) or 0) + 1
    context.knownFacetAskCounts[facetKey] = count
    if count == 1 then
        if facetKey == "identity" then
            return "I already told you - it's " .. value .. ". Everything alright?"
        elseif facetKey == "faction" then
            return "I told you before, I'm with " .. value .. "."
        elseif facetKey == "surname" then
            return "Already told you - my surname is " .. value .. "."
        end
        return "I already said most people call me " .. value .. "."
    elseif count == 2 then
        if facetKey == "identity" then
            return "Seriously? It's " .. value .. ". You already asked me that."
        elseif facetKey == "faction" then
            return "You've asked me twice now - " .. value .. ". Are you even listening?"
        elseif facetKey == "surname" then
            return "Again? It's " .. value .. ". Try to keep up."
        end
        return "Still " .. value .. ". You just asked me that."
    end
    if facetKey == "identity" then
        return "You don't even remember my name, do you? It's " .. value .. ". Stop asking."
    elseif facetKey == "faction" then
        return "How many times are you going to ask? " .. value .. ". Drop it already."
    elseif facetKey == "surname" then
        return "Do you remember anything I tell you? It's " .. value .. ". I'm not saying it again."
    end
    return "Forget it - if you can't remember " .. value .. " by now, stop asking."
end

local FACET_TO_DISCLOSURE_TOPIC = {
    IDENTITY_NICKNAME = "identity_nickname",
    IDENTITY_SURNAME = "identity_full_name",
    IDENTITY_FACTION = "faction",
    IDENTITY_OCCUPATION = "occupation",
}

local function firstNameFrom(canonicalParts, canonicalName)
    local fore = type(canonicalParts) == "table"
        and (canonicalParts.forename or canonicalParts.firstName) or nil
    if type(fore) == "string" and fore ~= "" then return fore end
    local text = tostring(canonicalName or "")
    local first = string.match(text, "^(%S+)")
    return first and first ~= "" and first or text
end

local function resolveLocalPlayerName(context)
    local player = (type(context) == "table" and context.player)
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if player then
        if type(player.getDescriptor) == "function" then
            local ok, desc = pcall(player.getDescriptor, player)
            if ok and desc then
                local okF, fore = pcall(desc.getForename, desc)
                local okS, sur = pcall(desc.getSurname, desc)
                local f = okF and tostring(fore or "") or ""
                local s = okS and tostring(sur or "") or ""
                f = (f:gsub("^%s+", ""):gsub("%s+$", ""))
                s = (s:gsub("^%s+", ""):gsub("%s+$", ""))
                if f ~= "" and s ~= "" then return f .. " " .. s end
                if f ~= "" then return f end
            end
        end
        if type(player.getDisplayName) == "function" then
            local ok, display = pcall(player.getDisplayName, player)
            if ok and type(display) == "string" and display ~= "" then
                return display
            end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then
                return uname
            end
        end
    end
    local fallback = type(context) == "table"
        and (context.playerName or context.playerFullName) or ""
    return tostring(fallback or "")
end

local function publishKnowledgeSnapshot(context, knowledge)
    local actorID = tostring(context and context.actorID or "")
    if actorID == "" or type(knowledge) ~= "table" then return end
    knowledge.actorID = actorID
    knowledge.revision = (tonumber(knowledge.revision) or 0) + 1
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.ApplySnapshot) == "function" then
        local copy = {}
        for k, v in pairs(knowledge) do copy[k] = v end
        pcall(akClient.ApplySnapshot, {
            actorID = actorID,
            sourceActorID = context and context.sourceActorID,
            knowledge = copy,
        })
    end
end

local function submitIdentityExchange(
    context,
    knowledge,
    canonicalName,
    canonicalParts,
    options
)
    options = type(options) == "table" and options or {}
    local actorID = tostring(context and context.actorID or "")
    if CoreClient and type(CoreClient.SubmitActorIdentityClaim) == "function"
        and actorID ~= ""
    then
        local accepted, res = CoreClient.SubmitActorIdentityClaim(actorID, {
            provider = context and context.provider,
            sourceActorID = context and context.sourceActorID,
            kind = options.kind,
            claimMode = options.claimMode,
            claimedName = options.claimedName,
            responseStyle = options.responseStyle,
            origin = options.origin or "trader_conversation",
        })
        if accepted == true or type(res) == "table" then
            return nil, true
        end
    end
    -- Standalone fallback (e.g. DTAbstract without Project Hoomans):
    -- only truthful introductions reveal the trader's first name.
    if options.kind == "identity_evasion" then
        return "Fair enough. Then I'll keep mine to myself too.", false
    end
    if options.claimMode == "generated" then
        local alias = tostring(options.claimedName or "stranger")
        return "Alright, " .. alias .. "... if you say so.", false
    end
    local disclosed = firstNameFrom(canonicalParts, canonicalName)
    if disclosed and disclosed ~= "" then
        knowledge.state = "known"
        knowledge.nameKnown = true
        knowledge.knownName = disclosed
        knowledge.identity = knowledge.identity or {
            forename = disclosed,
            firstName = disclosed,
            displayName = disclosed,
        }
        knowledge.knownIdentity = knowledge.knownIdentity or knowledge.identity
        if type(context) == "table" then
            context.npcName = disclosed
            context.knownName = disclosed
            context.identityState = "known"
            context.identityNameKnown = true
            context.identity = knowledge.identity
        end
        publishKnowledgeSnapshot(context, knowledge)
        local claimed = tostring(options.claimedName or "")
        if claimed ~= "" then
            return "Good to meet you, " .. claimed .. ". I'm " .. disclosed .. ".", false
        end
        return "I'm " .. disclosed .. ".", false
    end
    return "I'm the caravan trader.", false
end

local function discloseIdentityFacet(
    context,
    knowledge,
    subject,
    canonicalName,
    canonicalParts,
    canonicalFaction
)
    knowledge = type(knowledge) == "table" and knowledge or {}
    canonicalParts = type(canonicalParts) == "table" and canonicalParts or {}
    canonicalFaction = type(canonicalFaction) == "table" and canonicalFaction or {}
    local familiarity = traderFamiliarity(context)
    local topicID = FACET_TO_DISCLOSURE_TOPIC[subject]
    if topicID and CoreClient
        and type(CoreClient.RequestActorKnowledgeTopic) == "function"
    then
        local actorID = tostring(context and context.actorID or "")
        if actorID ~= "" then
            local accepted, res = CoreClient.RequestActorKnowledgeTopic(
                actorID,
                topicID,
                {
                    provider = context and context.provider,
                    sourceActorID = context and context.sourceActorID,
                    origin = "trader_conversation",
                }
            )
            if accepted == true or type(res) == "table" then
                return nil
            end
        end
    end
    if subject == "IDENTITY" then
        if knowledge.nameKnown == true and knowledge.knownName then
            return repeatAskReply(context, "identity", knowledge.knownName)
        end
        local disclosed = knowledge.knownName or firstNameFrom(canonicalParts, canonicalName)
        if disclosed and tostring(disclosed) ~= "" then
            knowledge.state = "known"
            knowledge.nameKnown = true
            knowledge.knownName = tostring(disclosed)
            knowledge.identity = knowledge.identity or {
                forename = disclosed,
                firstName = disclosed,
                displayName = disclosed,
            }
            knowledge.knownIdentity = knowledge.knownIdentity or knowledge.identity
            if type(context) == "table" then
                context.npcName = knowledge.knownName
                context.knownName = knowledge.knownName
                context.identityState = "known"
                context.identityNameKnown = true
                context.identity = knowledge.identity
            end
            publishKnowledgeSnapshot(context, knowledge)
            return "I'm " .. knowledge.knownName .. "."
        end
        return "I'm the caravan trader."
    elseif subject == "IDENTITY_NICKNAME" then
        if knowledge.nicknameKnown == true and knowledge.knownNickname then
            return repeatAskReply(context, "nickname", knowledge.knownNickname)
        end
        local nick = knowledge.knownNickname or canonicalParts.nickname
        if nick and tostring(nick) ~= "" then
            knowledge.nicknameKnown = true
            knowledge.knownNickname = tostring(nick)
            if type(context) == "table" then
                context.nicknameKnown = true
                context.knownNickname = knowledge.knownNickname
            end
            publishKnowledgeSnapshot(context, knowledge)
            return "Most people call me " .. knowledge.knownNickname .. "."
        end
        return "I don't really use a nickname."
    elseif subject == "IDENTITY_SURNAME" then
        if knowledge.surnameKnown == true and knowledge.knownSurname then
            return repeatAskReply(context, "surname", knowledge.knownSurname)
        end
        if familiarity < 20 then
            return "Let's stick to first names until we know each other a bit better."
        end
        local surname = knowledge.knownSurname or canonicalParts.surname
        if surname and tostring(surname) ~= "" then
            knowledge.surnameKnown = true
            knowledge.knownSurname = tostring(surname)
            if type(context) == "table" then
                context.surnameKnown = true
                context.knownSurname = knowledge.knownSurname
            end
            publishKnowledgeSnapshot(context, knowledge)
            return "My surname is " .. knowledge.knownSurname .. "."
        end
        return identityResponse(knowledge, canonicalName)
    elseif subject == "IDENTITY_FACTION" then
        if knowledge.factionKnown == true and knowledge.factionName then
            return repeatAskReply(context, "faction", knowledge.factionName)
        end
        local minFactionFam = PsychopatzCore
            and PsychopatzCore.ActorIdentityExchange
            and PsychopatzCore.ActorIdentityExchange.FAMILIARITY_THRESHOLDS
            and tonumber(PsychopatzCore.ActorIdentityExchange.FAMILIARITY_THRESHOLDS.faction)
            or 0
        if familiarity < minFactionFam then
            return "We haven't known each other long enough for me to get into who I'm with."
        end
        local fname = knowledge.factionName or canonicalFaction.factionName
        local fid = knowledge.factionID or canonicalFaction.factionID
        if fname and tostring(fname) ~= "" then
            knowledge.factionKnown = true
            knowledge.factionID = fid
            knowledge.factionName = tostring(fname)
            if type(context) == "table" then
                context.factionKnown = true
                context.factionID = fid
                context.factionName = knowledge.factionName
                context.factionArchetypeID = canonicalFaction.factionArchetypeID
                context.factionPresentation = canonicalFaction.factionPresentation
                context.communityID = canonicalFaction.communityID
            end
            publishKnowledgeSnapshot(context, knowledge)
            return "I'm with " .. knowledge.factionName .. "."
        end
        return "I don't belong to any group I can name."
    elseif subject == "IDENTITY_OCCUPATION" then
        local roleID = context and context.traderRole or "merchant"
        if knowledge.roleKnown == true and knowledge.knownRoleLabel then
            return DialogueLines.OccupationReply(roleID, context and context.relationship, context and context.actorID)
        end
        TraderReferral.DiscloseOwnRole(context, knowledge, roleID)
        publishKnowledgeSnapshot(context, knowledge)
        return DialogueLines.OccupationReply(roleID, context and context.relationship, context and context.actorID)
    end
    return identityResponse(knowledge, canonicalName)
end

local ABOUT_YOU_SUBMENU_ORDER = {
    IDENTITY_NICKNAME = 10,
    IDENTITY_FACTION = 15,
    IDENTITY_SURNAME = 20,
    IDENTITY_OCCUPATION = 25,
}

local function aboutYouPrompt(context)
    local familiarity = traderFamiliarity(context)
    if familiarity >= 45 then
        return "Sure thing - what do you want to know about me?"
    elseif familiarity < 15 then
        return "Depends on what you're asking. What about me?"
    end
    return "What do you want to know about me?"
end

local function buildAboutYouSubmenuChoices(
    context,
    knowledge,
    canonicalName,
    canonicalParts,
    canonicalFaction,
    options
)
    options = type(options) == "table" and options or {}
    local choices = {}
    local definitions = SemanticFoundation.GetStaticSuggestions(context)
    for _, definition in ipairs(definitions or {}) do
        local subject = tostring(definition.subject or "")
        local order = ABOUT_YOU_SUBMENU_ORDER[subject]
        if order then
            choices[#choices + 1] = {
                id = "core." .. tostring(definition.id),
                text = definition.labelFallback or definition.id,
                next = "about_you",
                suppressNextPrompt = true,
                response = function()
                    return discloseIdentityFacet(
                        context,
                        knowledge,
                        subject,
                        canonicalName,
                        canonicalParts,
                        canonicalFaction
                    )
                end,
                order = order,
            }
        end
    end
    choices[#choices + 1] = {
        id = "core.question.identity_occupation",
        text = "What do you do?",
        next = "about_you",
        suppressNextPrompt = true,
        response = function()
            return discloseIdentityFacet(
                context,
                knowledge,
                "IDENTITY_OCCUPATION",
                canonicalName,
                canonicalParts,
                canonicalFaction
            )
        end,
        order = ABOUT_YOU_SUBMENU_ORDER.IDENTITY_OCCUPATION,
    }
    if options.hideBackout ~= true and options.allowBackout ~= false then
        choices[#choices + 1] = {
            id = "about_you_back",
            text = "Let's talk about something else.",
            isBackout = true,
            next = "landing",
            suppressNextPrompt = true,
            order = 99,
        }
    end
    return choices
end

local function identityExchangePrompt(context)
    local familiarity = traderFamiliarity(context)
    if familiarity >= 25 then
        return "Tell me your name first, and I'll give you mine."
    end
    return "Who's asking? Tell me your name first."
end

local function buildIdentityExchangeChoices(
    context,
    knowledge,
    canonicalName,
    canonicalParts,
    options
)
    options = type(options) == "table" and options or {}
    local playerName = resolveLocalPlayerName(context)
    local realLabel = playerName ~= ""
        and ("Say your real name (" .. playerName .. ")")
        or "Say your real name"
    local realUtterance = playerName ~= "" and ("I'm " .. playerName) or nil
    -- Lie button intentionally omitted per design: players who want to lie can
    -- type a false name in the input box, which still triggers the lie guard.
    local choices = {
        {
            id = "identity.choice.real_name",
            text = realLabel,
            utterance = realUtterance,
            response = function()
                local reply = submitIdentityExchange(
                    context, knowledge, canonicalName, canonicalParts, {
                        kind = "identity_claim",
                        claimMode = "canonical",
                        claimedName = playerName ~= "" and playerName or nil,
                    }
                )
                return reply
            end,
            next = "landing",
            suppressNextPrompt = true,
            order = 10,
        },
        {
            id = "identity.choice.refuse_name",
            text = "Don't tell your name",
            utterance = "I'd rather not say.",
            response = function()
                local reply = submitIdentityExchange(
                    context, knowledge, canonicalName, canonicalParts, {
                        kind = "identity_evasion",
                        responseStyle = "rude",
                    }
                )
                return reply
            end,
            next = "landing",
            suppressNextPrompt = true,
            order = 20,
        },
    }
    if options.hideBackout ~= true and options.allowBackout ~= false then
        choices[#choices + 1] = {
            id = "identity_exchange_back",
            text = "Let's talk about something else.",
            isBackout = true,
            next = "landing",
            suppressNextPrompt = true,
            order = 99,
        }
    end
    return choices
end

local function foundationIdentityChoices(
    context,
    knowledge,
    canonicalName,
    canonicalParts,
    canonicalFaction,
    hasAboutYouFacets
)
    local choices = {}
    if knowledge.nameKnown ~= true then
        choices[#choices + 1] = {
            id = "core.question.identity",
            text = "What's your name?",
            next = "identity_exchange",
            order = 15,
        }
    elseif hasAboutYouFacets then
        choices[#choices + 1] = {
            id = "about_you",
            text = "Tell me about yourself.",
            next = "about_you",
            order = 15,
        }
    end
    return choices
end

local function factionContext(projection, record)
    local ca = record and record.ca or {}
    return {
        factionID = projection and projection.factionID or ca.factionID,
        factionName = projection and projection.factionName
            or ca.factionName,
        factionArchetypeID = projection
            and projection.factionArchetypeID
            or ca.factionArchetypeID,
        factionPresentation = projection
            and projection.factionPresentation
            or ca.factionPresentation,
        communityID = projection and projection.communityID
            or ca.communityID,
    }
end

local function visibleFaction(projection, record, knowledge)
    if type(knowledge) ~= "table" or knowledge.factionKnown ~= true then
        return {}
    end
    local faction = factionContext(projection, record)
    faction.factionID = knowledge.factionID or faction.factionID
    faction.factionName = knowledge.factionName or faction.factionName
    return faction
end

local function appendRosterID(roster, seen, value)
    value = tostring(value or "")
    if value == "" or seen[value] then return end
    seen[value] = true
    roster[#roster + 1] = value
end

local function rosterFor(record, activeActorID, supplied)
    local roster = {}
    local seen = {}
    local source = type(supplied) == "table" and supplied
        or record and record.m
    for _, memberID in ipairs(type(source) == "table" and source or {}) do
        appendRosterID(roster, seen, memberID)
    end
    local ca = record and record.ca or {}
    appendRosterID(roster, seen, record and record.l)
    appendRosterID(roster, seen, ca.actorID)
    if #roster == 0 then appendRosterID(roster, seen, activeActorID) end

    local index = 1
    for i, memberID in ipairs(roster) do
        if tostring(memberID) == tostring(activeActorID) then
            index = i
            break
        end
    end
    if not seen[tostring(activeActorID or "")] then
        table.insert(roster, 1, tostring(activeActorID))
        index = 1
    end
    return roster, index
end

local function roleFor(projection, options)
    local role = options and options.role
        or projection and projection.role
        or "trader"
    role = string.lower(tostring(role))
    return role ~= "" and role or "trader"
end

local function canTradeRole(role)
    return role == "trader"
        or role == "merchant"
        or role == "merchant_trader"
end

local function canTrade(projection, role)
    local capabilities = projection and projection.capabilities
    return type(capabilities) == "table"
        and capabilities[DTCommon.TRADE_CAPABILITY or "DT.trade"] == true
        or canTradeRole(role)
end

local function actorService()
    local loaded, service = pcall(
        require,
        "PsychopatzCore/Conversation/PsychopatzActorConversationService"
    )
    if not loaded or type(service) ~= "table"
        or type(service.New) ~= "function"
    then
        return nil
    end
    return service
end

local function patternID(ir)
    return tostring(ir and ir.provenance
        and ir.provenance.pattern or "")
end

local function hasPattern(ir, value)
    return string.find(patternID(ir), value, 1, true) ~= nil
end

local function resolveRelationshipFrom(projection, record, options)
    local rel = projection and (projection.relationship
        or (projection.social and projection.social.relationship))
    if type(rel) == "table" and rel.approval ~= nil then
        return rel
    end
    local policy = DTCommon and DTCommon.CoreActorPolicy
    local player = (options and options.player)
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if policy and type(policy.QuerySocialProjection) == "function"
        and record and player
    then
        local queried = policy.QuerySocialProjection(record, player)
        if queried and queried.exists then
            return queried
        end
    end
    if type(rel) == "table" then
        local copyRel = {}
        for k, v in pairs(rel) do copyRel[k] = v end
        copyRel.approval = tonumber(copyRel.approval) or 0
        return copyRel
    end
    return { approval = 0, respect = 0, familiarity = 0, state = "unknown" }
end

local NON_INTRO_WORDS = {
    looking = true, here = true, ["not"] = true, hungry = true, thirsty = true,
    tired = true, hurt = true, injured = true, bleeding = true, sick = true,
    bitten = true, fine = true, good = true, ok = true, okay = true,
    ready = true, sorry = true, trying = true, going = true, leaving = true,
    done = true, back = true, new = true, lost = true, busy = true,
    friendly = true, armed = true, alone = true, trading = true, buying = true,
    selling = true, asking = true, just = true, only = true, very = true,
    really = true, pretty = true, kind = true, sort = true, out = true,
    ["in"] = true, on = true, at = true, from = true, with = true, a = true,
    an = true, the = true,
}

local function extractPlayerSelfIntro(ir)
    local raw = tostring(ir and (ir.rawText or ir.normalizedText) or "")
    local trimmed = (raw:gsub("^%s+", ""):gsub("[%s%.%!%?]+$", ""))
    if trimmed == "" then return nil end
    local lower = string.lower(trimmed)
    local patterns = {
        "^my%s+name%s+is%s+(.+)$",
        "^my%s+name'?s%s+(.+)$",
        "^name'?s%s+(.+)$",
        "^they%s+call%s+me%s+(.+)$",
        "^call%s+me%s+(.+)$",
        "^i%s+am%s+(.+)$",
        "^i'?m%s+(.+)$",
    }
    local captured = nil
    for index = 1, #patterns do
        local match = string.match(lower, patterns[index])
        if match then
            captured = match
            break
        end
    end
    if not captured then return nil end
    local words = {}
    for word in string.gmatch(captured, "%S+") do
        words[#words + 1] = word
    end
    if #words == 0 or #words > 2 then return nil end
    if NON_INTRO_WORDS[words[1]] then return nil end
    local formatted = {}
    for index = 1, #words do
        local word = words[index]
        if not string.find(word, "^[%a][%a'%-]*$") or #word < 2 or #word > 18 then
            return nil
        end
        formatted[#formatted + 1] = string.upper(string.sub(word, 1, 1))
            .. string.sub(word, 2)
    end
    return table.concat(formatted, " ")
end

local function responseFor(traderID, ir, context)
    local intent = tostring(ir and ir.intent or "")
    local pattern = patternID(ir)
    local record = recordFor(traderID)
    local rel = type(context and context.relationship) == "table"
        and context.relationship or {}
    local pers = type(context and context.personality) == "table"
        and context.personality or {}
    local approval = tonumber(rel.approval) or 0
    local state = tostring(rel.state or "unknown")
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    local greed = tonumber(pers.greed) or 0.5
    local sociability = tonumber(pers.sociability) or 0.5
    local trusted = approval >= 25 or totalTrades >= 3
    local guarded = state == "enemy" or approval <= -15

    if intent == "TRADE" then
        local role = string.lower(tostring(context and context.traderRole or "merchant"))
        local mode = tostring(context and context.conversationMode or "radio")
        if role == "guard" or role == "caravan_guard" then
            local ref = TraderReferral.PerformGuardToMerchantReferral(
                context,
                record,
                context and context.actorID,
                {
                    provider = context and context.provider,
                    relationship = rel,
                    resolveActor = resolveActorReference,
                }
            )
            return {
                text = ref.text,
                branch = "GUARD_REFERRAL",
            }
        end
        if mode == "radio" then
            return {
                text = DialogueLines.TradeReply(role, mode, rel, pers, context and context.actorID),
                branch = "TRADE_RADIO_REDIRECT",
            }
        end
        return {
            text = DialogueLines.TradeReply(role, mode, rel, pers, context and context.actorID),
            branch = "TRADE_REQUESTED",
            action = DTCommon.TRADE_ACTION_ID or "DT.trade",
        }
    end
    if intent == "GOSSIP" then
        if string.find(pattern, "story", 1, true) then
            local storyText = "The road has been long, but the caravan keeps moving."
            if guarded then
                storyText = "Not in the mood for stories right now."
            elseif trusted and sociability >= 0.6 then
                storyText = "Between reliable runs like ours, the road feels a little less bleak."
            end
            return {
                text = storyText,
                branch = "STORY_RECEIVED",
            }
        end
        return {
            text = newsResponse(traderID),
            branch = "RUMORS_RECEIVED",
        }
    end
    if intent == "QUESTION" then
        if hasPattern(ir, "destination") then
            return {
                text = destinationResponse(record),
                branch = "DESTINATION_RECEIVED",
            }
        end
        if hasPattern(ir, "origin") then
            return {
                text = originResponse(record),
                branch = "ORIGIN_RECEIVED",
            }
        end
        if hasPattern(ir, "whereabouts")
            or hasPattern(ir, "settlement")
        then
            return {
                text = destinationResponse(record),
                branch = "WHEREABOUTS_RECEIVED",
            }
        end
        local subject = tostring(ir and ir.subject or "")
        if subject == "" and type(ir and ir.rawText) == "string" then
            local lowerRaw = string.lower(ir.rawText)
            if string.find(lowerRaw, "faction", 1, true) then
                subject = "IDENTITY_FACTION"
            elseif string.find(lowerRaw, "your job", 1, true)
                or string.find(lowerRaw, "what do you do", 1, true)
                or string.find(lowerRaw, "your role", 1, true)
                or string.find(lowerRaw, "occupation", 1, true)
            then
                subject = "IDENTITY_OCCUPATION"
            end
        end
        if subject == "IDENTITY_OCCUPATION" then
            local actorID = tostring(context and context.actorID or traderID or "")
            local projection = CoreClient and type(CoreClient.GetActor) == "function"
                and actorID ~= "" and CoreClient.GetActor(actorID) or nil
            local canonicalName = displayName(projection, record, context and context.npcName)
            local canonicalParts = identityParts(projection, record, canonicalName)
            local canonicalFaction = factionContext(projection, record)
            local reply = discloseIdentityFacet(
                context,
                context and context.knowledge,
                subject,
                canonicalName,
                canonicalParts,
                canonicalFaction
            )
            return {
                text = reply,
                branch = "IDENTITY_OCCUPATION_RECEIVED",
            }
        end
        if subject == "IDENTITY_FACTION"
            or subject == "IDENTITY_NICKNAME"
            or subject == "IDENTITY_SURNAME"
        then
            local actorID = tostring(context and context.actorID or traderID or "")
            local projection = CoreClient and type(CoreClient.GetActor) == "function"
                and actorID ~= "" and CoreClient.GetActor(actorID) or nil
            local canonicalName = displayName(projection, record, context and context.npcName)
            local canonicalParts = identityParts(projection, record, canonicalName)
            local canonicalFaction = factionContext(projection, record)
            local reply = discloseIdentityFacet(
                context,
                context and context.knowledge,
                subject,
                canonicalName,
                canonicalParts,
                canonicalFaction
            )
            return {
                text = reply,
                branch = "IDENTITY_FACET_RECEIVED",
            }
        end
        if hasPattern(ir, "summon")
            or tostring(ir and ir.topic or "") == "rendezvous"
            or tostring(ir and ir.speechAct or "") == "act.trade.summon"
        then
            local tid = context and context.traderID or nil
            local player = getSpecificPlayer and getSpecificPlayer(0)
                or (getPlayer and getPlayer() or nil)
            if tid and player and type(sendClientCommand) == "function" then
                sendClientCommand(player, "DTAbstract", "RouteToPlayer", {
                    traderID = tostring(tid),
                })
                return {
                    text = "Copy that - plotting a course to your coordinates now. Keep your radio on.",
                    branch = "SUMMON_DISPATCHED",
                }
            end
            return {
                text = "I can't get a lock on your position right now.",
                branch = "SUMMON_UNAVAILABLE",
            }
        end
        if subject == "IDENTITY"
            or hasPattern(ir, "who")
            or hasPattern(ir, "trader_location")
            or tostring(ir and ir.topic or "") == "identity"
        then
            local role = string.lower(tostring(context and context.traderRole or "merchant"))
            local lowerRaw = string.lower(tostring(ir and ir.rawText or ""))
            if (role == "guard" or role == "caravan_guard")
                and (hasPattern(ir, "trader_location")
                    or string.find(lowerRaw, "merchant", 1, true)
                    or string.find(lowerRaw, "trader", 1, true)
                    or string.find(lowerRaw, "handles trading", 1, true)
                    or string.find(lowerRaw, "sell", 1, true))
            then
                local ref = TraderReferral.PerformGuardToMerchantReferral(
                    context,
                    record,
                    context and context.actorID,
                    {
                        provider = context and context.provider,
                        relationship = rel,
                        resolveActor = resolveActorReference,
                    }
                )
                return {
                    text = ref.text,
                    branch = "GUARD_REFERRAL",
                }
            end
            local knowledge = context and context.knowledge or nil
            if type(knowledge) == "table" and knowledge.nameKnown == false then
                return {
                    text = identityExchangePrompt(context),
                    branch = "IDENTITY_EXCHANGE_PROMPTED",
                }
            end
            return {
                text = identityResponse(
                    knowledge,
                    context and context.npcName
                ),
                branch = "IDENTITY_RECEIVED",
            }
        end
    end
    if intent == "GREETING" then
        local fallback = "Good to see you. What can I trade for you today."
        if guarded then
            fallback = "State your business quickly."
        elseif trusted then
            fallback = "Good to see a trusted partner again. What can I trade for you?"
        elseif sociability >= 0.7 then
            fallback = "Welcome! Always glad for company on the road."
        end
        return {
            text = foundationResponse(
                "greeting",
                traderID,
                fallback
            ),
            branch = "GREETING_RECEIVED",
        }
    end
    if intent == "FAREWELL" then
        local byeText = "Safe travels."
        if guarded then
            byeText = "Move along."
        elseif trusted then
            byeText = "Safe travels, friend. Come back when you need supplies."
        end
        return {
            text = byeText,
            branch = "FAREWELL_RECEIVED",
        }
    end
    local introducedName = extractPlayerSelfIntro(ir)
    if introducedName then
        local knowledge = type(context and context.knowledge) == "table"
            and context.knowledge or nil
        if knowledge and knowledge.nameKnown ~= true
            and CoreClient
            and type(CoreClient.SubmitActorIdentityClaim) == "function"
        then
            local actorID = tostring(context and context.actorID or "")
            if actorID ~= "" then
                local accepted = CoreClient.SubmitActorIdentityClaim(actorID, {
                    provider = context and context.provider,
                    sourceActorID = context and context.sourceActorID,
                    kind = "identity_claim",
                    claimedName = introducedName,
                    origin = "trader_conversation",
                })
                if accepted == true then
                    return {
                        text = nil,
                        branch = "PLAYER_INTRODUCED",
                    }
                end
            end
        end
        local introText = "Good to meet you, " .. introducedName .. ". What are you looking for?"
        if guarded then
            introText = "Noted, " .. introducedName .. ". Keep it business."
        elseif trusted then
            introText = "Good to put a name to a reliable face, " .. introducedName .. ". What can I trade for you?"
        elseif sociability >= 0.7 then
            introText = "Good to meet you, " .. introducedName .. "! Always nice putting a name to a friendly face on the road."
        end
        return {
            text = introText,
            branch = "PLAYER_INTRODUCED",
        }
    end
    return {
        text = "Tell me what you need from the road.",
        branch = "TRADER_UNHANDLED",
    }
end

local function policyFor(traderID, defaultContext)
    return {
        Decide = function(ir, state, context)
            local effectiveContext = type(context) == "table" and context or defaultContext
            if type(defaultContext) == "table" and type(effectiveContext) == "table" and effectiveContext ~= defaultContext then
                if effectiveContext.relationship == nil then
                    effectiveContext.relationship = defaultContext.relationship
                end
                if effectiveContext.personality == nil then
                    effectiveContext.personality = defaultContext.personality
                        or (effectiveContext.actor and effectiveContext.actor.personality)
                end
                if effectiveContext.knowledge == nil then
                    effectiveContext.knowledge = defaultContext.knowledge
                end
                if effectiveContext.npcName == nil then
                    effectiveContext.npcName = defaultContext.npcName
                end
            end
            local response = responseFor(traderID, ir, effectiveContext)
            return {
                schemaVersion = 1,
                kind = "dynamictrading_trader_decision",
                route = DTCommon.TRADER_NAMESPACE or "DT.trader",
                branch = response.branch,
                confidence = tonumber(ir and ir.confidence) or 0,
                intent = ir and ir.intent,
                speechAct = ir and ir.speechAct,
                action = response.action,
                response = { text = response.text },
                diagnostics = {
                    pattern = patternID(ir),
                    stateSequence = state and state.sequence,
                },
            }
        end,
    }
end

local function actorFor(projection, actorID, name)
    local social = projection and projection.social or {}
    local identity = projection and projection.identity
        or identityParts(projection, nil, name)
    return {
        actorId = actorID,
        id = actorID,
        identity = identity,
        persona = projection and projection.persona,
        social = {
            personality = projection and projection.personality
                or social.personality,
            relationships = projection and projection.relationships
                or social.relationships,
        },
        knowledge = projection and projection.knowledge,
    }
end

local function contextFor(
    traderID,
    actorID,
    name,
    projection,
    record,
    options,
    knowledge
)
    local faction = visibleFaction(projection, record, knowledge)
    local identity = knowledge and knowledge.identity
    if not identity and (not knowledge or knowledge.nameKnown ~= false) then
        identity = identityParts(projection, record, name)
    end
    local ca = record and record.ca or {}
    local role = roleFor(projection, options)
    local capabilities = {}
    if canTrade(projection, role) then
        capabilities[DTCommon.TRADE_CAPABILITY or "DT.trade"] = true
    end
    local relationship = resolveRelationshipFrom(projection, record, options)
    local personality = (projection and (projection.personality
        or (projection.social and projection.social.personality)))
        or (relationship and relationship.personality)
    return {
        actorID = actorID,
        traderID = traderID,
        npcID = actorID,
        npcName = name,
        provider = options.provider
            or projection and projection.provider
            or ca.provider
            or "DynamicTrading",
        providerState = options.providerState
            or projection and projection.providerState
            or ca.providerState,
        traderRole = role,
        capabilities = capabilities,
        factionID = faction.factionID,
        factionName = faction.factionName,
        factionArchetypeID = faction.factionArchetypeID,
        factionPresentation = faction.factionPresentation,
        communityID = faction.communityID,
        conversationMode = options.mode or "radio",
        relationship = relationship,
        personality = personality,
        identity = identity,
        knownNickname = knowledge and knowledge.knownNickname,
        knownSurname = knowledge and knowledge.knownSurname,
        roleKnown = knowledge and knowledge.roleKnown == true,
        knownRoleID = knowledge and knowledge.knownRoleID,
        knownRoleLabel = knowledge and knowledge.knownRoleLabel,
        knowledge = knowledge,
    }
end

local function createService(
    view,
    traderID,
    actorID,
    name,
    projection,
    record,
    options,
    knowledge
)
    local Service = actorService()
    if not Service then return nil, "core_actor_service_unavailable" end
    local context = contextFor(
        traderID,
        actorID,
        name,
        projection,
        record,
        options,
        knowledge
    )
    local session = view and view.session
    local service, reason = Service.New({
        actor = actorFor(projection, actorID, name),
        policy = policyFor(traderID, context),
        context = context,
        authority = "client",
        conversationID = session and session.conversationID,
        responsePlanner = function(_, result)
            return result and result.decision
                and result.decision.response or nil
        end,
    })
    if not service then
        return nil, reason or "core_actor_service_create_failed"
    end
    return service
end

local function semanticResult(
    view,
    traderID,
    actorID,
    name,
    projection,
    record,
    value,
    result
)
    for _, part in ipairs(result and result.parts or {}) do
        local decision = part and part.decision or nil
        if decision and decision.action
            == (DTCommon.TRADE_ACTION_ID or "DT.trade")
        then
            local client = DTCommon and DTCommon.Client or nil
            if client and type(client.OpenTrader) == "function" then
                local opened, reason = client.OpenTrader(traderID, {
                    mode = "trade",
                    accessMode = "nearby",
                    actorID = actorID,
                    npcID = actorID,
                    provider = projection and projection.provider
                        or record and record.ca
                        and record.ca.provider,
                })
                if opened ~= true then
                    return false, reason or "trade_unavailable"
                end
            else
                return false, "trade_unavailable"
            end
        end
    end
    return true
end

local function semanticInputFactory(bounds, partOptions)
    local loaded, input = pcall(
        require,
        "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput"
    )
    if not loaded or type(input) ~= "table"
        or type(input.CreatePart) ~= "function"
    then
        return nil
    end
    partOptions = type(partOptions) == "table" and partOptions or {}
    return input.CreatePart(bounds, {
        owner = partOptions.owner,
        definition = partOptions.definition,
        spec = partOptions.spec,
    })
end

function Conversation.OpenForNPC(entry, player)
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = traderForNPC(npcID)
    if not traderID then return false, "trader_not_found" end

    local ca = record and record.ca or {}
    local provider = tostring(ca.provider or "")
    local transport = Conversation.ProviderTransports[provider]
    if type(transport) ~= "function" then
        return false, "physical_trader_transport_unavailable"
    end
    return transport(
        traderID,
        entry,
        player,
        {
            mode = "physical",
            npcID = npcID,
            actorID = npcID,
            displayName = entry and entry.name,
        }
    )
end

local NON_TRADER_ROLES = {
    colonist = true,
    companion = true,
    survivor = true,
    looter = true,
    bandit = true,
    raider = true,
    hostile = true,
    family = true,
}

local function isNonTraderEntry(entry)
    if type(entry) ~= "table" then return false end
    if entry.isCompanion == true or entry.isPlayerCompanion == true or entry.colonist == true then
        return true
    end
    if (entry.ownerKey ~= nil and tostring(entry.ownerKey) ~= "")
        or (entry.playerOwner ~= nil and tostring(entry.playerOwner) ~= "")
    then
        return true
    end
    local snap = type(entry.snapshot) == "table" and entry.snapshot or nil
    if snap and (snap.isCompanion == true or snap.colonist == true or snap.isPlayerCompanion == true) then
        return true
    end
    local role = string.lower(tostring(
        entry.npcType or entry.role or (snap and (snap.npcType or snap.role)) or ""
    ))
    if role ~= "" and NON_TRADER_ROLES[role] == true then
        return true
    end
    if entry.isPlayerFaction == true or (snap and snap.isPlayerFaction == true) then
        return true
    end
    return false
end

function Conversation.CanOpenNPC(entry)
    if isNonTraderEntry(entry) then return false end
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = traderForNPC(npcID)
    if not traderID then return false end
    local ca = record and record.ca or {}
    local provider = tostring(ca.provider or "")
    return type(Conversation.ProviderTransports[provider]) == "function"
end

function Conversation.RegisterExternalOpener(openers)
    if not openers or type(openers.Register) ~= "function" then
        return false, "conversation_opener_registry_unavailable"
    end
    return openers.Register({
        id = Conversation.EXTERNAL_OPENER_ID,
        priority = 100,
        canOpen = Conversation.CanOpenNPC,
        open = function(entry, player)
            return Conversation.OpenForNPC(entry, player)
        end,
    })
end

local function marketSenseGateway()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw then return gw end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
    if ok and type(loaded) == "table" then return loaded end
    return nil
end

local function itemMatchesQuery(lowerQuery, rawType, displayName, fact)
    if lowerQuery == "" then return false end
    local shortName = string.gsub(rawType, "^[^%.]+%.", "")
    local haystack = { shortName, displayName }
    if type(fact) == "table" then
        if fact.category then haystack[#haystack + 1] = fact.category end
        if fact.primary then haystack[#haystack + 1] = fact.primary end
        if type(fact.tags) == "table" then
            for i = 1, #fact.tags do
                haystack[#haystack + 1] = tostring(fact.tags[i] or "")
            end
        end
    end
    for i = 1, #haystack do
        local token = string.lower(tostring(haystack[i] or ""))
        if token ~= "" and string.find(lowerQuery, token, 1, true) then
            return true
        end
    end
    -- Also allow matching a single query word against MarketSense category/tags
    for word in string.gmatch(lowerQuery, "%w+") do
        if #word >= 3 then
            for i = 1, #haystack do
                local token = string.lower(tostring(haystack[i] or ""))
                if token ~= "" and string.find(token, word, 1, true) then
                    return true
                end
            end
        end
    end
    return false
end

local function summarizeTraderStock(traderID, queryText)
    local rec = recordFor(traderID)
    local storage = DTCommon and DTCommon.Storage or nil
    if not rec or not storage or type(storage.LoadInventory) ~= "function" then
        return "I've got a few supplies packed, come meet me if you want to look."
    end
    local ok, store = pcall(storage.LoadInventory, rec)
    if not ok or type(store) ~= "table" then
        return "My packs are closed up right now, catch me when we meet."
    end
    local rows = {}
    if type(store.getItems) == "function" then
        local okItems, list = pcall(store.getItems, store)
        if okItems and type(list) == "table" then rows = list end
    elseif type(store.items) == "table" then
        rows = store.items
    end
    local gateway = marketSenseGateway()
    local lowerQuery = string.lower(tostring(queryText or ""))
    local matches = {}
    local allNames = {}
    local seen = {}
    for _, item in ipairs(rows) do
        local rawType = type(item) == "table"
            and tostring(item.fullType or item.type or item.id or "") or ""
        local shortName = string.gsub(rawType, "^[^%.]+%.", "")
        if shortName ~= "" and not seen[shortName] then
            seen[shortName] = true
            local fact = (gateway and type(gateway.Get) == "function")
                and gateway.Get(rawType) or nil
            local displayName = (gateway and type(gateway.GetDisplayName) == "function")
                and gateway.GetDisplayName(rawType) or shortName
            local qty = type(item) == "table"
                and math.max(1, math.floor(tonumber(item.qty or item.count) or 1)) or 1
            local label = string.format("%s (x%d)", displayName, qty)
            allNames[#allNames + 1] = label
            if itemMatchesQuery(lowerQuery, rawType, displayName, fact) then
                matches[#matches + 1] = label
            end
        end
    end
    if #allNames == 0 then
        return "I'm running light right now - mostly just looking to buy."
    end
    if #matches > 0 then
        local shown = {}
        for i = 1, math.min(4, #matches) do shown[i] = matches[i] end
        return "Yeah, I've got " .. table.concat(shown, ", ") .. " on hand."
    end
    local shown = {}
    for i = 1, math.min(4, #allNames) do shown[i] = allNames[i] end
    local suffix = #allNames > 4 and ", plus a few more things." or "."
    return "Right now I'm carrying " .. table.concat(shown, ", ") .. suffix
end

local MAX_SQUAD_STAGE_MEMBERS = 12

local function presentationModule()
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    if pres then return pres end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_TraderPresentation")
    if ok and type(loaded) == "table" then return loaded end
    return nil
end

local function resolveSquadMemberName(traderID, memberID, record, isLeader, provider)
    local pres = presentationModule()
    if pres and type(pres.FormatPublicLabel) == "function" then
        return pres.FormatPublicLabel(traderID, memberID, record, {
            fallback = "Stranger",
            provider = provider,
        })
    end
    local knowledge = TraderReferral.GetKnowledge(memberID)
    return TraderReferral.FormatPublicLabel(nil, false, knowledge, {
        fallback = "Stranger",
    }), false
end

local GUARD_WEAPON_POOL = {
    { fullType = "Base.HuntingRifle", pose = "firearm" },
    { fullType = "Base.Shotgun", pose = "firearm" },
    { fullType = "Base.Pistol", pose = "handgun" },
    { fullType = "Base.AssaultRifle", pose = "firearm" },
    { fullType = "Base.BaseballBat", pose = "2handed" },
}
local GUARD_WEAPON_CACHE = {}
local GUARD_WEAPON_WARNED = {}
local DescriptorSupport

local function createItemViaCore(fullType)
    if DescriptorSupport == nil then
        local ok, mod = pcall(require, "PsychopatzCore/UI/Components/PsychopatzPortraitPanel_DescriptorSupport")
        DescriptorSupport = (ok and type(mod) == "table") and mod or false
    end
    if DescriptorSupport and type(DescriptorSupport.CreateItem) == "function" then
        local ok, item = pcall(DescriptorSupport.CreateItem, fullType)
        if ok and item then return item end
    end
    if type(instanceItem) == "function" then
        local ok, item = pcall(instanceItem, fullType)
        if ok and item then return item end
    end
    if InventoryItemFactory and type(InventoryItemFactory.CreateItem) == "function" then
        local ok, item = pcall(InventoryItemFactory.CreateItem, fullType)
        if ok and item then return item end
    end
    return nil
end

local function deterministicHash(value)
    local text = tostring(value or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return hash
end

local function createGuardPreviewWeapon(actorKey)
    local idx = (deterministicHash(actorKey) % #GUARD_WEAPON_POOL) + 1
    local entry = GUARD_WEAPON_POOL[idx]
    local item = GUARD_WEAPON_CACHE[entry.fullType]
    if item == nil then
        local created = createItemViaCore(entry.fullType)
        item = created or false
        GUARD_WEAPON_CACHE[entry.fullType] = item
        if item == false and not GUARD_WEAPON_WARNED[entry.fullType] then
            GUARD_WEAPON_WARNED[entry.fullType] = true
            print("[DT][WARN] guard_preview_weapon_unavailable type=" .. tostring(entry.fullType))
        end
    end
    if item == false then return nil, nil end
    return item, entry.pose
end

local function buildSquadMembers(traderID, record, roster, activeActorID, options)
    local ca = record and record.ca or {}
    local leaderID = tostring(ca.actorID or record and record.l or activeActorID or "")
    local provider = options and options.provider or ca.provider or "Core"
    local ordered = {}
    local seen = {}
    local function push(id)
        local key = tostring(id or "")
        if key == "" or seen[key] or #ordered >= MAX_SQUAD_STAGE_MEMBERS then
            return
        end
        local proj = resolveActorReference(key)
        local portraitSpec = proj and CoreClient and CoreClient.GetPortraitSpec
            and CoreClient.GetPortraitSpec(proj) or nil
        if not portraitSpec then return end
        seen[key] = true
        local isLeader = (leaderID ~= "" and key == leaderID)
        local internalRole = isLeader and "merchant"
            or tostring(proj and proj.role or "guard")
        local memberKnowledge = TraderReferral.GetKnowledge(key)
        local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if not memberKnowledge and (not options or options.skipKnowledgeRequest ~= true)
            and akClient and type(akClient.Request) == "function"
        then
            pcall(akClient.Request, key)
        end
        local name = resolveSquadMemberName(traderID, key, record, isLeader, provider)
        -- Strictly gate SquadStage role subtitle on actual role knowledge so
        -- unintroduced merchants/guards show only "Stranger" (no MERCHANT/MEMBER leak).
        local plateRole = (memberKnowledge and memberKnowledge.roleKnown == true
            and memberKnowledge.knownRoleLabel) or ""
        local baseName = (memberKnowledge and memberKnowledge.nameKnown == true
            and memberKnowledge.knownName) or "Stranger"
        if not (memberKnowledge and memberKnowledge.nameKnown == true)
            and memberKnowledge and memberKnowledge.nicknameKnown == true
            and memberKnowledge.knownNickname
        then
            baseName = memberKnowledge.knownNickname
        end
        local rel = resolveRelationshipFrom(proj, record, options)
        local memberPortrait = {}
        for k, v in pairs(portraitSpec) do
            memberPortrait[k] = v
        end
        if not isLeader and not memberPortrait.previewHandItems then
            local weaponItem, weaponPose = createGuardPreviewWeapon(key)
            if weaponItem and weaponPose then
                memberPortrait.previewHandItems = { primary = weaponItem }
                memberPortrait.previewWeaponPose = weaponPose
                local approval = tonumber(rel and rel.approval) or 0
                local trust = tonumber(rel and rel.trust) or 0
                memberPortrait.previewWeaponStance = (approval <= -15 or trust <= -10 or (rel and rel.hostile == true))
                    and "aim" or "idle"
            end
        end
        ordered[#ordered + 1] = {
            actorID = key,
            role = plateRole,
            internalRole = internalRole,
            isLeader = isLeader,
            displayName = baseName,
            publicLabel = name,
            relationship = rel,
            portraitSpec = memberPortrait,
        }
    end
    -- Keep leader/merchant first, active speaker guaranteed inside the slot cap.
    if leaderID ~= "" then push(leaderID) end
    if activeActorID and tostring(activeActorID) ~= leaderID then
        push(activeActorID)
    end
    for i = 1, #(roster or {}) do
        push(roster[i])
    end
    return ordered
end

local function requestRouteToPlayer(traderID)
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
    if not player or type(sendClientCommand) ~= "function" then
        return "I can't get a fix on your coordinates right now."
    end
    sendClientCommand(player, "DTAbstract", "RouteToPlayer", {
        traderID = tostring(traderID or ""),
    })
    return "Checking my map for your coordinates..."
end

function Conversation.BuildSpec(traderID, actorID, options)
    traderID = tostring(traderID or "")
    actorID = tostring(actorID or "")
    options = type(options) == "table" and options or {}
    if traderID == "" then return nil, "trader_required" end
    if actorID == "" then return nil, "core_actor_required" end

    local record = recordFor(traderID)
    if not record then return nil, "trader_not_found" end
    local sourceActorID = actorID
    local projection, resolution = resolveActorReference(actorID)
    if not projection then
        if CoreClient
            and type(CoreClient.RequestActorsIfDue) == "function"
        then
            CoreClient.RequestActorsIfDue(1000)
            return nil, "core_actor_projection_pending"
        elseif CoreClient
            and type(CoreClient.RequestActors) == "function"
        then
            CoreClient.RequestActors()
            return nil, "core_actor_projection_pending"
        end
        return nil, "actor_identity_unresolved"
    end
    actorID = tostring(
        resolution and resolution.canonicalActorID
            or projection.actorID
            or actorID
    )
    local portrait = CoreClient.GetPortraitSpec(projection)
    if not portrait then
        return nil, "core_actor_portrait_unavailable"
    end
    local ca = record.ca or {}
    local knowledge = actorKnowledge(actorID, projection, options, record)
    local canonicalName = displayName(projection, record, options.displayName)
    local identity = knowledge.identity
    if not identity and knowledge.nameKnown ~= false then
        identity = identityParts(projection, record, canonicalName)
    end
    local leaderIDForLabel = tostring(ca.actorID or record and record.l or "")
    local role = roleFor(projection, options)
    -- On caravan squads, any non-leader member without an explicit role
    -- override is a guard, never a merchant/trader.
    if leaderIDForLabel ~= "" and actorID ~= leaderIDForLabel
        and (role == "trader" or role == "member" or role == "")
    then
        role = "guard"
    end
    local name = TraderReferral.FormatPublicLabel(
        knowledge.knownName or canonicalName,
        knowledge.nameKnown == true,
        knowledge,
        { fallback = "Stranger" }
    )
    local canonicalParts = identityParts(projection, record, canonicalName)
    local canonicalFaction = factionContext(projection, record)
    local faction = visibleFaction(projection, record, knowledge)
    local roster, rosterIndex = rosterFor(
        record, actorID, options.roster)
    local effectiveMode = tostring(options.mode or "radio")
    -- Grounded parity: trading requires being nearby/face-to-face (SquadStage
    -- or physical NPC). Remote radio calls can scout stock and summon instead.
    local tradeAvailable = canTrade(projection, role) and effectiveMode ~= "radio"

    local semanticOptions = {
        provider = options.provider
            or projection.provider
            or ca.provider
            or "DynamicTrading",
        providerState = options.providerState
            or projection.providerState
            or ca.providerState,
        mode = options.mode or "radio",
        role = role,
        player = options.player,
    }

    local relationship = resolveRelationshipFrom(projection, record, options)

    local conversationContext = {
        actorID = actorID,
        sourceActorID = sourceActorID,
        traderID = traderID,
        npcID = actorID,
        resolveSpeakerName = function(speakerID)
            local key = tostring(speakerID or "")
            local leaderKey = tostring(ca.actorID or record and record.l or "")
            local isLead = (leaderKey ~= "" and key == leaderKey)
            local resolved = resolveSquadMemberName(
                traderID, key, record, isLead, semanticOptions.provider
            )
            return resolved
        end,
        npcName = name,
        provider = semanticOptions.provider,
        providerState = semanticOptions.providerState,
        factionID = faction.factionID,
        factionName = faction.factionName,
        factionArchetypeID = faction.factionArchetypeID,
        factionPresentation = faction.factionPresentation,
        communityID = faction.communityID,
        conversationMode = semanticOptions.mode,
        mode = semanticOptions.mode,
        traderRole = role,
        capabilities = tradeAvailable
            and { [DTCommon.TRADE_CAPABILITY or "DT.trade"] = true }
            or {},
        strictCapabilities = true,
        relationship = relationship,
        identityState = knowledge.state,
        identityNameKnown = knowledge.nameKnown == true,
        knownName = knowledge.knownName,
        identity = identity,
        knownNickname = knowledge.knownNickname,
        knownSurname = knowledge.knownSurname,
        nicknameKnown = knowledge.nicknameKnown == true,
        surnameKnown = knowledge.surnameKnown == true,
        factionKnown = knowledge.factionKnown == true,
        roleKnown = knowledge.roleKnown == true,
        knownRoleID = knowledge.knownRoleID,
        knownRoleLabel = knowledge.knownRoleLabel,
        knowledgeRevision = knowledge.revision,
        knowledge = knowledge,
    }
    local switchToMemberFn = nil

    local aboutYouChoices = buildAboutYouSubmenuChoices(
        conversationContext,
        knowledge,
        canonicalName,
        canonicalParts,
        canonicalFaction,
        options
    )
    local hasAboutYouFacets = #aboutYouChoices > 1

    local landing = Landing.Build({
        context = conversationContext,
        landingID = "landing",
        greetingCategory = "greeting",
        greetingFallback = localizedText(
            TRADE_TEXT_SOURCE,
            "opening.trade",
            "What do you need?"
        ),
        seed = actorID,
        actionFilter = function(action)
            return action.sourceKind == "dynamic_trading"
                or string.find(
                    tostring(action.id or ""),
                    "^DT%."
                ) ~= nil
        end,
        actionChoice = function(action)
            if action.id == (DTCommon.TRADE_ACTION_ID or "DT.trade") then
                return {
                    id = action.id,
                    text = DialogueLines.TradeChoice(
                        role,
                        semanticOptions.mode,
                        relationship,
                        actorID
                    ),
                    log = false,
                    suppressNextPrompt = true,
                    response = nil,
                    action = function()
                        local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                        if core and type(core.CloseInline) == "function" then
                            core.CloseInline("trade_opened")
                        end
                        -- Hide SquadStage and choices while trading so the dual-pane
                        -- trade window is foreground and the conversation log stays visible.
                        if core and type(core.Suspend) == "function"
                            and core.instance and core.instance.squadStage
                        then
                            core.Suspend({ keepHistory = true })
                        end
                        local client = DTCommon and DTCommon.Client
                        if client
                            and type(client.OpenTrader) == "function"
                        then
                            return client.OpenTrader(traderID, {
                                mode = "trade",
                                accessMode = semanticOptions.mode,
                                actorID = actorID,
                                npcID = actorID,
                                provider = semanticOptions.provider,
                            })
                        end
                        return false, "trade_unavailable"
                    end,
                }
            end
            if action.id == (DTCommon.REFERRAL_ACTION_ID or "DT.referral") then
                return {
                    id = action.id,
                    text = DialogueLines.TradeChoice(
                        "guard",
                        semanticOptions.mode,
                        relationship,
                        actorID
                    ),
                    next = "landing",
                    suppressNextPrompt = true,
                    response = function()
                        local ref = TraderReferral.PerformGuardToMerchantReferral(
                            conversationContext,
                            recordFor(traderID) or record,
                            actorID,
                            {
                                leaderID = leaderIDForLabel,
                                provider = semanticOptions.provider,
                                relationship = relationship,
                                resolveActor = resolveActorReference,
                            }
                        )
                        return ref.text
                    end,
                }
            end
            if action.id == (DTCommon.RUMORS_ACTION_ID or "DT.rumors") then
                return {
                    id = action.id,
                    text = "Any road news?",
                    response = function()
                        return newsResponse(traderID)
                    end,
                }
            end
            return {
                id = action.id,
                text = action.fallbackText or action.label or action.id,
                response = "I can help with that part of the caravan's work.",
            }
        end,
        choices = function()
            local choices = foundationIdentityChoices(
                conversationContext,
                knowledge,
                canonicalName,
                canonicalParts,
                canonicalFaction,
                hasAboutYouFacets
            )
            if knowledge.nameKnown ~= true and knowledge.roleKnown ~= true
                and conversationContext.roleKnown ~= true
            then
                choices[#choices + 1] = {
                    id = "core.question.identity_occupation",
                    text = "What do you do?",
                    next = "landing",
                    suppressNextPrompt = true,
                    response = function()
                        return discloseIdentityFacet(
                            conversationContext,
                            knowledge,
                            "IDENTITY_OCCUPATION",
                            canonicalName,
                            canonicalParts,
                            canonicalFaction
                        )
                    end,
                    order = 18,
                }
            end
            local isGuardSpeaker = (role == "guard" or role == "caravan_guard")
            if isGuardSpeaker and leaderIDForLabel ~= "" and leaderIDForLabel ~= actorID
                and type(switchToMemberFn) == "function"
            then
                local leaderKnowledge = TraderReferral.GetKnowledge(leaderIDForLabel)
                if leaderKnowledge and leaderKnowledge.roleKnown == true then
                    choices[#choices + 1] = {
                        id = "referral_handoff_merchant",
                        text = DialogueLines.HandoffChoiceLabel(
                            leaderKnowledge.knownName,
                            leaderKnowledge.nameKnown == true,
                            true,
                            "merchant"
                        ),
                        log = false,
                        suppressNextPrompt = true,
                        action = function()
                            if type(switchToMemberFn) == "function" then
                                return switchToMemberFn({ actorID = leaderIDForLabel })
                            end
                            return false
                        end,
                        order = 28,
                    }
                end
            elseif not isGuardSpeaker and #roster > 1 then
                local guardIDForChoice = nil
                for i = 1, #roster do
                    local key = tostring(roster[i] or "")
                    if key ~= "" and key ~= actorID then
                        guardIDForChoice = key
                        break
                    end
                end
                local guardKnowledge = guardIDForChoice and TraderReferral.GetKnowledge(guardIDForChoice) or nil
                if guardIDForChoice and not (guardKnowledge and guardKnowledge.roleKnown == true) then
                    choices[#choices + 1] = {
                        id = "ask_companion_guard",
                        text = "Who else is with you?",
                        next = "landing",
                        suppressNextPrompt = true,
                        response = function()
                            local ref = TraderReferral.PerformMerchantToGuardReferral(
                                conversationContext,
                                recordFor(traderID) or record,
                                actorID,
                                {
                                    guardID = guardIDForChoice,
                                    roster = roster,
                                    provider = semanticOptions.provider,
                                    relationship = relationship,
                                    resolveActor = resolveActorReference,
                                }
                            )
                            return ref and ref.text or "It's just me out here."
                        end,
                        order = 32,
                    }
                end
            end
            if isGuardSpeaker then
                choices[#choices + 1] = {
                    id = "guard_watch_status",
                    text = "How's the road looking?",
                    response = function()
                        return DialogueLines.OccupationReply("guard", relationship, actorID)
                    end,
                    order = 50,
                }
            else
                choices[#choices + 1] = {
                    id = "stock_query",
                    text = "What do you got?",
                    response = function(input)
                        return summarizeTraderStock(traderID, input)
                    end,
                    order = 50,
                }
                if tostring(options and options.mode or "") == "radio" then
                    choices[#choices + 1] = {
                        id = "summon_trader",
                        text = "Can you head my way?",
                        response = function()
                            return requestRouteToPlayer(traderID)
                        end,
                        order = 55,
                    }
                end
                choices[#choices + 1] = {
                    id = "core.small_talk.market_rumors",
                    text = "How's the market looking?",
                    response = function()
                        return marketRumorResponse(traderID)
                    end,
                    order = 65,
                }
                choices[#choices + 1] = {
                    id = "dt.trader.buying_policy",
                    text = "What are you buying?",
                    response = function()
                        return buyingPolicyResponse(traderID)
                    end,
                    order = 66,
                }
            end
            choices[#choices + 1] = {
                id = "core.small_talk.weather",
                text = "Some weather we're having.",
                response = function()
                    return weatherResponse()
                end,
                order = 60,
            }
            choices[#choices + 1] = {
                    id = "destination",
                    text = "Where are you heading?",
                    response = function()
                        return destinationResponse(recordFor(traderID))
                    end,
                    order = 80,
                }
            choices[#choices + 1] = {
                    id = "origin",
                    text = "Where did you come from?",
                    response = function()
                        return originResponse(recordFor(traderID))
                    end,
                    order = 90,
                }
            choices[#choices + 1] = {
                    id = "goodbye",
                semanticRole = "farewell",
                isFarewell = true,
                text = localizedText(
                    GOODBYE_TEXT_SOURCE,
                    "choice.goodbye",
                    "That's all. Stay safe."
                ),
                response = localizedText(
                    GOODBYE_TEXT_SOURCE,
                    "response.goodbye",
                    "You too."
                ),
                    close = true,
                    order = 100,
                }
            return choices
        end,
    })

    landing.nodes.about_you = {
        npc = aboutYouPrompt(conversationContext),
        choices = aboutYouChoices,
    }
    landing.nodes.identity_exchange = {
        npc = identityExchangePrompt(conversationContext),
        choices = buildIdentityExchangeChoices(
            conversationContext,
            knowledge,
            canonicalName,
            canonicalParts,
            options
        ),
    }

    local activeRadioWin = (PsychopatzCore and PsychopatzCore.RadioOS
        and type(PsychopatzCore.RadioOS.GetOpenWindow) == "function")
        and PsychopatzCore.RadioOS.GetOpenWindow(0) or nil
    local activeRadioCtx = activeRadioWin and activeRadioWin.context or nil
    local signalInfo = (semanticOptions.mode == "radio"
        and DTCommon.RadioOS and type(DTCommon.RadioOS.GetSignalInfo) == "function")
        and DTCommon.RadioOS.GetSignalInfo(activeRadioCtx, traderID) or nil
    conversationContext.signalInfo = signalInfo

    if semanticOptions.mode == "radio" and options.radioGuardPickup == true
        and leaderIDForLabel ~= "" and leaderIDForLabel ~= actorID
    then
        local pickup = TraderReferral.PerformRadioGuardPickup(
            conversationContext,
            record,
            actorID,
            leaderIDForLabel,
            {
                provider = semanticOptions.provider,
                relationship = relationship,
                resolveActor = resolveActorReference,
            }
        )
        local pickupLine = DialogueLines.ApplySignalFlavor(pickup.text, signalInfo, actorID)
        if landing.nodes and landing.nodes.landing then
            landing.nodes.landing.npc = pickupLine
            local prevChoices = landing.nodes.landing.choices
            landing.nodes.landing.choices = function()
                local list = type(prevChoices) == "function" and prevChoices() or (prevChoices or {})
                local out = {
                    {
                        id = "radio_guard_handoff",
                        text = DialogueLines.HandoffChoiceLabel(
                            pickup.referredName,
                            pickup.referredNameKnown == true,
                            true,
                            "merchant"
                        ),
                        log = false,
                        suppressNextPrompt = true,
                        action = function()
                            local handoffOpts = copyOptions(options)
                            handoffOpts.radioGuardPickup = false
                            handoffOpts.allowRadioPickup = false
                            handoffOpts.role = "merchant"
                            return Conversation.Open(traderID, leaderIDForLabel, handoffOpts)
                        end,
                        order = 5,
                    },
                }
                for i = 1, #list do out[#out + 1] = list[i] end
                return out
            end
        end
    elseif semanticOptions.mode == "radio" and signalInfo
        and landing.nodes and landing.nodes.landing
        and type(landing.nodes.landing.npc) == "string"
    then
        landing.nodes.landing.npc = DialogueLines.ApplySignalFlavor(
            landing.nodes.landing.npc, signalInfo, actorID
        )
    end

    local resolvedFreqKhz = tonumber(options.channelFreqKhz)
        or (signalInfo and signalInfo.freqKhz)
        or (DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
            and DTCommon.RadioOS.GetFrequencyKhz(traderID))
        or nil

    local publicSpeakerLabel = nil
    local presMod = presentationModule()
    if presMod and type(presMod.ResolvePublicName) == "function" then
        publicSpeakerLabel = presMod.ResolvePublicName(
            traderID, actorID, record, {
                fallback = "Stranger",
                includeRole = true,
                provider = semanticOptions.provider,
            }
        )
    end
    local spec = {
        namespace = DTCommon.TRADER_NAMESPACE or "DT.trader",
        npcID = actorID,
        sourceActorID = sourceActorID,
        npcName = name,
        publicName = publicSpeakerLabel,
        mode = semanticOptions.mode,
        channelFreqKhz = resolvedFreqKhz,
        radioCallsign = DialogueLines.FormatRadioCallsign(resolvedFreqKhz),
        signalInfo = signalInfo,
        onTransmit = semanticOptions.mode == "radio" and function()
            local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
            local signals = radioOS and radioOS.Signals or nil
            local win = radioOS and type(radioOS.GetOpenWindow) == "function"
                and radioOS.GetOpenWindow(0) or nil
            local ctx = win and win.context or nil
            if ctx and signals then
                if type(signals.EmitRadioNoise) == "function" then
                    signals.EmitRadioNoise(ctx, "transmit")
                end
                if type(signals.DrainBattery) == "function" then
                    signals.DrainBattery(ctx, 0.004)
                end
            end
        end or nil,
        onExpandFullView = (semanticOptions.mode ~= "radio") and function()
            local expandOpts = copyOptions(options)
            expandOpts.fullView = true
            return Conversation.Open(traderID, actorID, expandOpts)
        end or nil,
        persistHistory = true,
        animateOpening = true,
        portrait = portrait,
        context = conversationContext,
        roster = roster,
        rosterIndex = rosterIndex,
        role = role,
        knowledge = knowledge,
        knowledgeKey = knowledgeKey(knowledge),
        actorConversation = {
            id = DTCommon.TRADER_NAMESPACE or "DT.trader",
            createService = function(view)
                return createService(
                    view,
                    traderID,
                    actorID,
                    name,
                    projection,
                    recordFor(traderID) or record,
                    semanticOptions,
                    knowledge
                )
            end,
            buildContext = function()
                return contextFor(
                    traderID,
                    actorID,
                    name,
                    projection,
                    recordFor(traderID) or record,
                    semanticOptions,
                    knowledge
                )
            end,
            onResult = function(view, value, result)
                return semanticResult(
                    view,
                    traderID,
                    actorID,
                    name,
                    projection,
                    recordFor(traderID) or record,
                    value,
                    result
                )
            end,
        },
        extensionParts = {
            {
                partID = "msgInput",
                title = {
                    key = "UI_PsychopatzConversation_Panel_MsgInput",
                    fallback = "TYPE TO TALK",
                },
                factory = semanticInputFactory,
            },
        },
        start = landing.start,
        nodes = landing.nodes,
        semanticActions = landing.actions,
        greetingBlock = landing.greetingBlock,
    }
    local wantsSquad = options.sceneMode == "squad"
        or (semanticOptions.mode == "nearby" and options.fullView == true)
    if wantsSquad then
        local squadMembers = buildSquadMembers(traderID, record, roster, actorID, semanticOptions)
        if #squadMembers > 0 then
            local leaderID = tostring(ca.actorID or record and record.l or actorID or "")
            local leaderName, leaderKnown = nil, false
            local pres = presentationModule()
            if pres and type(pres.ResolvePublicName) == "function" then
                leaderName, leaderKnown = pres.ResolvePublicName(
                    traderID, leaderID, record, {
                        fallback = "Stranger",
                        includeRole = false,
                        provider = semanticOptions.provider,
                    }
                )
            end
            local sceneTitle = "ENCOUNTER"
            if knowledge.factionKnown == true
                and type(faction.factionName) == "string"
                and faction.factionName ~= ""
            then
                sceneTitle = string.upper(faction.factionName)
            elseif leaderKnown and leaderName and leaderName ~= "" then
                sceneTitle = string.upper(leaderName) .. " - CARAVAN"
            end
            spec.sceneMode = "squad"
            spec.squadMembers = squadMembers
            spec.backgroundID = options.backgroundID or "auto"
            spec.sceneTitle = sceneTitle
            spec.onSelectSquadMember = function(member)
                local targetID = type(member) == "table" and tostring(member.actorID or "") or ""
                local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                local activeView = core and core.instance or nil
                local currentID = (activeView and activeView.session and tostring(activeView.session.npcID or ""))
                    or tostring(actorID)
                if targetID == "" or targetID == currentID then
                    return false
                end
                local switchOpts = copyOptions(options)
                switchOpts.sceneMode = "squad"
                switchOpts.fullView = true
                switchOpts.backgroundID = spec.backgroundID
                switchOpts.roster = roster
                switchOpts.displayName = nil
                switchOpts.mode = semanticOptions.mode
                switchOpts.role = (leaderID ~= "" and targetID == leaderID) and "merchant" or "guard"
                if activeView and activeView.squadStage
                    and type(activeView.refreshConversationSpec) == "function"
                then
                    local nextSpec = Conversation.BuildSpec(traderID, targetID, switchOpts)
                    if nextSpec then
                        return activeView:refreshConversationSpec(nextSpec)
                    end
                end
                return Conversation.Open(traderID, targetID, switchOpts)
            end
            switchToMemberFn = spec.onSelectSquadMember
        end
    end
    spec.refreshPresentation = function(view)
        if view and view.suspended == true then return nil end
        local currentID = (view and view.session and tostring(view.session.npcID or ""))
            or actorID
        if currentID == "" then currentID = actorID end
        local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if not (akClient and type(akClient.Get) == "function") then return nil end
        local okK, cached = pcall(akClient.Get, currentID)
        if not okK or type(cached) ~= "table" then return nil end
        local cachedKey = knowledgeKey(cached)
        local activeKey = view and view.spec and view.spec.knowledgeKey or spec.knowledgeKey
        if cachedKey == activeKey then return nil end
        local refreshOptions = {}
        for key, value in pairs(options) do refreshOptions[key] = value end
        refreshOptions.roster = roster
        refreshOptions.rosterIndex = rosterIndex
        refreshOptions.skipKnowledgeRequest = true
        refreshOptions.role = (leaderIDForLabel ~= "" and currentID == leaderIDForLabel)
            and "merchant" or "guard"
        local refreshed = Conversation.BuildSpec(
            traderID,
            currentID,
            refreshOptions
        )
        if refreshed and refreshed.knowledgeKey ~= activeKey then
            return refreshed
        end
        return nil
    end
    return spec
end

function Conversation.Open(traderID, actorID, options)
    options = type(options) == "table" and options or {}
    if tostring(options.mode or "") == "radio"
        and options.allowRadioPickup ~= false
        and options.radioGuardPickup ~= true
    then
        local rec = recordFor(traderID)
        local ca = rec and rec.ca or nil
        local leaderID = tostring((ca and ca.actorID) or (rec and rec.l) or "")
        local rosterList = type(options.roster) == "table" and options.roster
            or (rec and rec.m) or {}
        if leaderID ~= "" and tostring(actorID or "") == leaderID and #rosterList > 1 then
            local guardID = TraderReferral.PickRadioGuardPickup(
                traderID, leaderID, rosterList, options
            )
            if guardID and guardID ~= "" then
                local pickupOpts = copyOptions(options)
                pickupOpts.radioGuardPickup = true
                pickupOpts.allowRadioPickup = false
                pickupOpts.role = "guard"
                pickupOpts.roster = rosterList
                actorID = guardID
                options = pickupOpts
            end
        end
    end
    local spec, reason = Conversation.BuildSpec(
        traderID,
        actorID,
        options
    )
    if not spec then
        if reason == "core_actor_projection_pending"
            and options._pendingRetry ~= true
        then
            queuePendingOpen(traderID, actorID, options)
        end
        return nil, reason
    end

    local core = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not core or type(core.Open) ~= "function" then
        local ok, loaded = pcall(
            require,
            "PsychopatzCore/UI/Conversation/PsychopatzConversation"
        )
        core = ok and loaded
            or PsychopatzCore and PsychopatzCore.Conversation
            or nil
    end
    if not core or (type(core.Open) ~= "function" and type(core.OpenInline) ~= "function") then
        return nil, "core_conversation_unavailable"
    end
    local useInline = (tostring(options.mode or "") == "radio" or options.inline == true)
        and options.fullView ~= true
        and type(core.OpenInline) == "function"
    if useInline then
        return core.OpenInline(spec)
    end
    if type(core.Open) ~= "function" then
        return nil, "core_conversation_unavailable"
    end
    return core.Open(spec)
end

return Conversation
