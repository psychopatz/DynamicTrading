-- DynamicTrading trader conversation topic replies: destination, origin,
-- road news, weather, buying policy, market rumors, stock summary, and summon.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoTopics = DTCommon.TraderConvoTopics or {}

local Topics = DTCommon.TraderConvoTopics
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local SemanticFoundation = require "PsychopatzCore/ConvoEngine/Foundation"

local function foundationPhrase(templateID, style, seed, fallback)
    if SemanticFoundation and type(SemanticFoundation.GetPhrase) == "function" then
        local phrase = SemanticFoundation.GetPhrase(templateID, style, { seed = seed })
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

function Topics.DestinationResponse(record)
    local ca = record and record.ca or {}
    local name = Context.PlaceName(ca.destinationSettlementID)
    if name then return "I'm heading toward " .. name .. "." end
    return "I can't confirm where I'm heading next yet."
end

function Topics.OriginResponse(record)
    local ca = record and record.ca or {}
    local name = Context.PlaceName(
        ca.originSettlementID or ca.currentSettlementID or ca.homeSettlementID
    )
    if name then return "I came from " .. name .. "." end
    return "I can't confirm where I came from."
end

local function isBroadcastTopic(top)
    if type(top) ~= "table" then return false end
    local meta = type(top.meta) == "table" and top.meta or nil
    if meta and ((type(meta.channelName) == "string" and meta.channelName ~= "")
        or (type(meta.showName) == "string" and meta.showName ~= ""))
    then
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
    local engine = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local dsl = engine and engine.ConvoDSL or nil
    if dsl then
        if type(dsl.EnsureActiveLanguage) == "function" then
            pcall(dsl.EnsureActiveLanguage)
        end
        if type(dsl.EnsurePoolLoaded) == "function" then
            pcall(dsl.EnsurePoolLoaded, poolID)
        end
    end
    local catalog = engine and engine.ResponseCatalog or nil
    if catalog and type(catalog.Select) == "function" then
        local ok, variant = pcall(catalog.Select, poolID, ctx or {})
        if ok and type(variant) == "table" and type(variant.fallback) == "string" and variant.fallback ~= "" then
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

function Topics.FormatRoadNewsTopic(top)
    if top.topic == "threat_pattern_7d" then
        return resolveConvoDSLText("dt.trader.road_news", { topic = "threat_pattern_7d" }, nil,
            "We've been hearing about raids non-stop this past week - stay sharp on the road.")
    end
    local timeLabel = tostring(top.timeLabel or "earlier")
    local locLabel = tostring(top.locationLabel or "")
    local headline = type(top.headline) == "string" and (top.headline:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    local subjectLabel = type(top.subjectLabel) == "string" and (top.subjectLabel:gsub("^%s+", ""):gsub("%s+$", "")) or ""
    local summary = headline ~= "" and headline or subjectLabel
    if string.find(summary, "^[%w_]+%.[%w_.]+$") or string.find(summary, "^[%l%d]+_[%l%d_]+$") then
        summary = string.gsub(summary, "[%._]+", " ")
    end
    summary = string.gsub(summary, "%.+$", "")

    if isBroadcastTopic(top) then
        local meta = type(top.meta) == "table" and top.meta or {}
        local channel = tostring(meta.channelName or meta.showName or "")
        if channel == "" and (string.find(summary, "News", 1, true)
            or string.find(summary, "Radio", 1, true)
            or string.find(summary, "TV", 1, true)
            or string.find(summary, "Channel", 1, true))
        then
            channel = summary
        end
        local tokens = {
            ["slot.broadcast.channel"] = channel,
            ["slot.gossip_time"] = timeLabel,
            ["slot.gossip_summary"] = summary,
        }
        if channel ~= "" and summary ~= "" and string.lower(summary) ~= string.lower(channel) then
            return resolveConvoDSLText("dt.trader.road_news", { topic = "broadcast_channel_headline" }, tokens,
                "Caught " .. channel .. " on the air " .. timeLabel .. " - " .. summary .. ".")
        end
        if channel ~= "" then
            return resolveConvoDSLText("dt.trader.road_news", { topic = "broadcast_channel_only" }, tokens,
                "Caught " .. channel .. " on the air " .. timeLabel .. ", though the signal was rough.")
        end
        if summary ~= "" then
            return resolveConvoDSLText("dt.trader.road_news", { topic = "broadcast_generic" }, tokens,
                "Heard " .. summary .. " " .. timeLabel .. ".")
        end
        return "Caught some static on the airwaves " .. timeLabel .. ", nothing clear."
    end

    local tokens = {
        ["slot.gossip_time"] = timeLabel,
        ["slot.gossip_summary"] = summary,
        ["scene.location"] = locLabel,
    }
    if locLabel ~= "" and locLabel ~= "nearby" and locLabel ~= "around here" then
        return resolveConvoDSLText("dt.trader.road_news", { topic = "road_location" }, tokens,
            "Word on the road " .. timeLabel .. " is there was " .. summary .. " over near " .. locLabel .. ".")
    end
    return resolveConvoDSLText("dt.trader.road_news", { topic = "road_nearby" }, tokens,
        "Word on the road " .. timeLabel .. " is there was " .. summary .. " nearby.")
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
    if (type(cm.isRaining) == "function" and cm:isRaining() == true)
        or (type(cm.getRainIntensity) == "function" and (tonumber(cm:getRainIntensity()) or 0) > 0.05) then return "rain" end
    if (type(cm.isSnowing) == "function" and cm:isSnowing() == true)
        or (type(cm.getSnowIntensity) == "function" and (tonumber(cm:getSnowIntensity()) or 0) > 0.05) then return "snow" end
    if type(cm.getFogIntensity) == "function" and (tonumber(cm:getFogIntensity()) or 0) > 0.25 then return "fog" end
    if type(cm.getWindIntensity) == "function" and (tonumber(cm:getWindIntensity()) or 0) > 0.6 then return "wind" end
    local temp = type(cm.getTemperature) == "function" and tonumber(cm:getTemperature()) or nil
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

function Topics.WeatherResponse()
    local tag = detectWeatherTag()
    return resolveConvoDSLText("dt.trader.weather", { topic = tag }, nil,
        WEATHER_FALLBACKS[tag] or WEATHER_FALLBACKS.clear)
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
    return #out > 0 and table.concat(out, ", ") or nil
end

function Topics.BuyingPolicyResponse(traderID, context)
    local rec = Context.RecordFor(traderID)
    local specID = rec and (rec.sp or (rec.ca and rec.ca.specialtyID)) or nil
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local arch = specID and archReg and type(archReg.Get) == "function" and archReg.Get(specID) or nil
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
    if quirk == "smoker" then quirkHint = " I'll make an exception for smokes, though."
    elseif quirk == "teetotaler" then quirkHint = " Keep the booze to yourself."
    elseif quirk == "bookworm" then quirkHint = " Always got time for a good book, too." end
    local tokens = {
        ["market.archetype_label"] = tostring(archLabel),
        ["market.buying_summary"] = tostring(buying),
        ["market.refusing_summary"] = tostring(refusing),
        ["market.quirk_hint"] = quirkHint,
    }
    return resolveConvoDSLText("dt.trader.market_rumors", { topic = "buying_policy" }, tokens,
        "As a " .. tostring(archLabel) .. ", I'm mostly buying " .. tostring(buying)
            .. ". Don't bother bringing me " .. tostring(refusing) .. "." .. quirkHint)
end

function Topics.MarketRumorResponse(traderID, context)
    local rec = Context.RecordFor(traderID)
    local settlementID = (type(context) == "table" and context.settlementID)
        or (rec and type(rec.ca) == "table" and (rec.ca.currentSettlementID or rec.ca.homeSettlementID or rec.ca.lastSettlementID))
        or nil
    local topic, tokens = "default", {}
    if settlementID and settlementID ~= "" then
        local resolvedPlace = Context.PlaceName(settlementID)
        if resolvedPlace and resolvedPlace ~= "" then
            tokens["market.settlement"] = tostring(resolvedPlace)
        end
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
    return resolveConvoDSLText("dt.trader.market_rumors", { topic = topic }, tokens,
        "Prices are steady enough for now. Just depends on what rolls in off the road.")
end

function Topics.NewsResponse(traderID)
    local knowledge = DTCommon and DTCommon.WorldKnowledge or nil
    if knowledge and type(knowledge.BuildConversationContext) == "function" then
        local ok, context = pcall(knowledge.BuildConversationContext, traderID, {})
        local statements = ok and context and context.npcGossip and context.npcGossip.statements or nil
        if type(statements) == "table" and statements[1] then
            return tostring(statements[1])
        end
    end
    local WKG = PsychopatzCore and PsychopatzCore.WorldKnowledge or nil
    if WKG and type(WKG.QueryConversationTopics) == "function" then
        local worldHour = getGameTime and getGameTime() and getGameTime().getWorldAgeHours
            and tonumber(getGameTime():getWorldAgeHours()) or 0
        local topics = WKG.QueryConversationTopics(traderID, {
            actorID = traderID, worldHour = worldHour, worldDay = math.floor(worldHour / 24),
        }, { limit = 1, includeBanter = false })
        local top = type(topics) == "table" and topics[1] or nil
        if top and type(top.subjectLabel) == "string" and top.subjectLabel ~= "" then
            return Topics.FormatRoadNewsTopic(top)
        end
    end
    return foundationPhrase("gossip.unknown", "neutral", traderID, "I haven't heard any news lately.")
end

local function marketSenseGateway()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw then return gw end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function itemMatchesQuery(lowerQuery, rawType, displayName, fact)
    if lowerQuery == "" then return false end
    local shortName = string.gsub(rawType, "^[^%.]+%.", "")
    local haystack = { shortName, displayName }
    if type(fact) == "table" then
        if fact.category then haystack[#haystack + 1] = fact.category end
        if fact.primary then haystack[#haystack + 1] = fact.primary end
        if type(fact.tags) == "table" then
            for i = 1, #fact.tags do haystack[#haystack + 1] = tostring(fact.tags[i] or "") end
        end
    end
    for i = 1, #haystack do
        local token = string.lower(tostring(haystack[i] or ""))
        if token ~= "" and string.find(lowerQuery, token, 1, true) then return true end
    end
    for word in string.gmatch(lowerQuery, "%w+") do
        if #word >= 3 then
            for i = 1, #haystack do
                local token = string.lower(tostring(haystack[i] or ""))
                if token ~= "" and string.find(token, word, 1, true) then return true end
            end
        end
    end
    return false
end

function Topics.SummarizeTraderStock(traderID, queryText)
    local rec = Context.RecordFor(traderID)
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
    local matches, allNames, seen = {}, {}, {}
    for _, item in ipairs(rows) do
        local rawType = type(item) == "table" and tostring(item.fullType or item.type or item.id or "") or ""
        local shortName = string.gsub(rawType, "^[^%.]+%.", "")
        if shortName ~= "" and not seen[shortName] then
            seen[shortName] = true
            local fact = (gateway and type(gateway.Get) == "function") and gateway.Get(rawType) or nil
            local displayName = (gateway and type(gateway.GetDisplayName) == "function")
                and gateway.GetDisplayName(rawType) or shortName
            local qty = type(item) == "table" and math.max(1, math.floor(tonumber(item.qty or item.count) or 1)) or 1
            local label = string.format("%s (x%d)", displayName, qty)
            allNames[#allNames + 1] = label
            if itemMatchesQuery(lowerQuery, rawType, displayName, fact) then
                matches[#matches + 1] = label
            end
        end
    end
    if #allNames == 0 then return "I'm running light right now - mostly just looking to buy." end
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

function Topics.RequestRouteToPlayer(traderID)
    local client = DTCommon and DTCommon.Client or nil
    if client and type(client.RequestRouteToPlayer) == "function" then
        if client.RequestRouteToPlayer(traderID) then
            return "Checking my map for your coordinates..."
        end
        return "I can't get a fix on your coordinates right now."
    end
    local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
    if not player or type(sendClientCommand) ~= "function" then
        return "I can't get a fix on your coordinates right now."
    end
    sendClientCommand(player, DTCommon.MOD_ID or "DTCommon", "RouteToPlayer", {
        traderID = tostring(traderID or ""),
    })
    return "Checking my map for your coordinates..."
end

return Topics
