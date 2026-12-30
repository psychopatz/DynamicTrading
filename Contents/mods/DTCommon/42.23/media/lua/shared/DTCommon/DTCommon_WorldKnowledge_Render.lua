-- World-knowledge and broadcast fact prose renderer for DTCommon_WorldKnowledge (E7A).
-- Cohesive <= 120 LOC Boy-Scout slice; supports DT_STANDALONE (PNC == nil) broadcast facts.
-- Kahlua2-safe Lua 5.1; pure ASCII ('-').

local Render = {}

local MAX_TEXT = 240

local function text(value, fallback, maximum)
    if value == nil then return fallback end
    value = tostring(value)
    if value == "" then return fallback end
    maximum = tonumber(maximum) or MAX_TEXT
    return #value > maximum and string.sub(value, 1, maximum) or value
end

function Render.WorldKind(fact, provenance)
    local payload = type(fact) == "table" and fact.payload or {}
    local loc = type(fact) == "table" and fact.location or {}
    local locLabel = text(loc.label or payload.place or payload.locationLabel or loc.region or loc.name, nil, 96)
    local placeText = locLabel and (" around " .. locLabel) or " nearby"
    local sem = text(payload.semanticType or fact.kind, "world event", 96)
    local label = text(payload.claim or payload.storyLabel or payload.headline or sem, sem, 96)

    if fact.kind == "media.broadcast" or string.sub(tostring(fact.kind or ""), 1, 6) == "radio." then
        local ch = text(payload.channel or payload.channelName, "the radio", 64)
        local excerpt = text(payload.excerpt or payload.claim, label, 96)
        if provenance == "told" then
            return "Someone told me " .. ch .. " reported: " .. excerpt
        end
        return "Heard on " .. ch .. " - " .. excerpt
    elseif fact.kind == "utility.electricity_cutoff" or sem == "utility.electricity_cutoff" then
        if provenance == "told" or provenance == "radio" then
            return "Word is the power grid finally went dark."
        end
        return "Notice the lights and freezer are dead - grid's out."
    elseif fact.kind == "utility.water_cutoff" or sem == "utility.water_cutoff" then
        if provenance == "told" or provenance == "radio" then
            return "Word is the water mains ran dry."
        end
        return "Tap lines are dry - folks will need bottled water."
    elseif fact.kind == "world.helicopter_overflight" or sem == "world.helicopter_overflight" then
        if provenance == "environmental" then
            return "Heard a chopper rattling the roof" .. placeText .. ", though I didn't see its path."
        elseif provenance == "told" or provenance == "radio" then
            return "Heard chatter about a helicopter sweep" .. placeText .. "."
        end
        return "Spotted that helicopter sweeping overhead" .. placeText .. "."
    elseif string.sub(tostring(sem), 1, 10) == "discovery." or string.sub(tostring(fact.kind), 1, 10) == "discovery." then
        if provenance == "told" or provenance == "radio" then
            return "Folks mentioned a " .. tostring(label) .. placeText .. "."
        end
        return "Came across a " .. tostring(label) .. placeText .. "."
    elseif string.sub(tostring(fact.kind), 1, 6) == "world."
        or string.sub(tostring(fact.kind), 1, 8) == "ambient."
        or string.sub(tostring(fact.kind), 1, 8) == "weather."
        or string.sub(tostring(fact.kind), 1, 8) == "utility."
    then
        if provenance == "told" or provenance == "radio" then
            return "Heard report of " .. tostring(label) .. placeText .. "."
        end
        return "Saw signs of " .. tostring(label) .. placeText .. "."
    end
    return nil
end

function Render.Default(fact, reference)
    local provenance = reference and reference.provenance or "unknown"
    local payload = type(fact) == "table" and fact.payload or nil
    local route = type(payload) == "table" and text(payload.routeID or payload.routeId, nil, 96) or nil
    local market = type(payload) == "table" and text(payload.marketID or payload.marketId, nil, 96) or nil
    local subject = type(fact) == "table" and fact.subject or nil
    local subjectID = type(subject) == "table" and text(subject.id, nil, 96) or text(subject, nil, 96)
    local eventType = type(payload) == "table" and text(payload.eventType, nil, 96) or nil
    local headlineKey = type(payload) == "table" and text(payload.headlineKey, nil, 192) or nil
    local headline = headlineKey and DTCommon and DTCommon.T and DTCommon.T(headlineKey, headlineKey) or nil
    local label = route or market or subjectID or "the trade route"
    if type(fact) ~= "table" then return nil end

    local worldRendered = Render.WorldKind(fact, provenance)
    if worldRendered ~= nil then return worldRendered end

    if fact.kind ~= "market.route" and fact.kind ~= "market.availability"
        and fact.kind ~= "trader.route" and fact.kind ~= "market.event"
    then
        return nil
    end
    if fact.kind == "market.event" then
        local placeLabel = label
        local dir = DTCommon and rawget(DTCommon, "SettlementDirectory") or nil
        if dir and type(dir.Get) == "function" and label then
            local okD, entry = pcall(dir.Get, label)
            if okD and type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
                placeLabel = entry.name
            end
        end
        local localizedHeadline = (headline and headlineKey and headline ~= headlineKey) and headline or nil
        local display = localizedHeadline
            or (type(payload) == "table" and text(payload.displayHeadline, nil, 192)) or nil
        if not display then
            local reg = DTCommon and rawget(DTCommon, "MarketEventRegistry") or nil
            if reg and type(reg.ResolveHeadline) == "function" and eventType then
                display = reg.ResolveHeadline(eventType, payload, placeLabel)
            end
        end
        local dispStr = tostring(display or eventType or "a market event")
        if placeLabel and placeLabel ~= ""
            and string.find(string.lower(dispStr), string.lower(placeLabel), 1, true) ~= nil
        then
            return "I heard about " .. dispStr .. "."
        end
        return "I heard about " .. dispStr .. " at " .. tostring(placeLabel) .. "."
    end
    if provenance == "told" or provenance == "radio" then
        return "I heard that " .. label .. " is active."
    end
    return "I can confirm that " .. label .. " is active."
end

return Render
