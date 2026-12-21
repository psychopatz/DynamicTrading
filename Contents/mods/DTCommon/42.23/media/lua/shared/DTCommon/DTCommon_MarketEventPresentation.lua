-- Read-only presentation projections for authoritative market events.
-- Event definitions remain in DTCommon.MarketEvents; WorldKnowledge owns
-- published facts and Radio OS receives bounded summaries from this adapter.

DTCommon = DTCommon or {}

local Presentation = DTCommon.MarketEventPresentation or {}
DTCommon.MarketEventPresentation = Presentation

local Events = DTCommon.MarketEvents
local MAX_EVENTS = 4
local MAX_TEXT = 192
local MAX_FACT_ID = 96
local MAX_TIMESTAMP = 2147483647

Presentation.VERSION = 1
Presentation.MAX_EVENTS = MAX_EVENTS

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge
        or value == -math.huge
    then return fallback end
    return value
end

local function bounded(value, maximum)
    value = tostring(value or "")
    maximum = tonumber(maximum) or MAX_TEXT
    return #value > maximum and string.sub(value, 1, maximum) or value
end

local function _sortEventSummaryDesc(a, b)
    local impA = tonumber(a.importance) or 0
    local impB = tonumber(b.importance) or 0
    if impA ~= impB then return impA > impB end
    local itemA = (a.eventType == "item_glut" or a.eventType == "item_shortage") and 1 or 0
    local itemB = (b.eventType == "item_glut" or b.eventType == "item_shortage") and 1 or 0
    if itemA ~= itemB then return itemA > itemB end
    return tostring(a.eventID) < tostring(b.eventID)
end

local function hash(value)
    local result = 17
    for index = 1, #value do
        result = (result * 31 + string.byte(value, index)) % MAX_TIMESTAMP
    end
    return tostring(result)
end

function Presentation.FactID(eventID, settlementID)
    return "dt-market-event:" .. hash(
        bounded(eventID, MAX_FACT_ID) .. "|" .. bounded(settlementID, MAX_FACT_ID)
    )
end

local function buildDisplayHeadline(eventType, params, settlementID)
    local target = params and params.targetLabel or params and params.targetKey or nil
    if eventType == "item_glut" and target then
        return target .. " glut in " .. tostring(settlementID or "town")
    elseif eventType == "item_shortage" and target then
        return target .. " shortage in " .. tostring(settlementID or "town")
    elseif eventType == "category_shortage" and target then
        return target .. " running scarce"
    elseif eventType == "category_surplus" and target then
        return target .. " surplus"
    elseif eventType == "trade_windfall" then
        return "Rare trade windfall"
    elseif eventType == "food_shortage" then
        return "Food shortage"
    elseif eventType == "agricultural_surplus" then
        return "Agricultural surplus"
    end
    return tostring(eventType or "Market update")
end

local function eventSummary(event, context)
    local presentation = type(event.presentation) == "table"
        and event.presentation or {}
    local scope = type(event.scope) == "table" and event.scope or {}
    local params = type(event.params) == "table" and event.params or nil
    local settlementID = context and context.settlementID or "world"
    local eType = bounded(event.type, 64)
    return {
        factID = Presentation.FactID(event.eventID, settlementID),
        eventID = bounded(event.eventID, MAX_TEXT),
        eventType = eType,
        scope = {
            kind = bounded(scope.kind, 32),
            id = scope.id and bounded(scope.id, MAX_TEXT) or nil,
        },
        settlementID = settlementID,
        regionID = context and context.regionID or nil,
        factionID = context and context.factionID or nil,
        startsAt = number(event.startsAt, 0),
        endsAt = event.endsAt ~= nil
            and number(event.endsAt, nil) or nil,
        headlineKey = bounded(presentation.headlineKey, MAX_TEXT),
        descriptionKey = bounded(presentation.descriptionKey, MAX_TEXT),
        displayHeadline = buildDisplayHeadline(eType, params, settlementID),
        targetKey = params and params.targetKey and bounded(params.targetKey, MAX_TEXT) or nil,
        targetLabel = params and params.targetLabel and bounded(params.targetLabel, 96) or nil,
        cause = params and params.cause and bounded(params.cause, 64) or nil,
        actorHint = params and params.actorHint and bounded(params.actorHint, 64) or nil,
        importance = math.max(0, math.floor(number(
            presentation.importance, 0))),
        active = true,
    }
end

function Presentation.Summary(settlementID, record, options)
    local active
    local context
    local reason
    local output = {
        version = Presentation.VERSION,
        settlementID = bounded(settlementID, MAX_TEXT),
        events = {},
        activeEventCount = 0,
        available = false,
    }
    if not Events or type(Events.ListActive) ~= "function" then
        return output, "market_event_registry_unavailable"
    end
    active, context = Events.ListActive(settlementID, record, options)
    if type(context) ~= "table" then
        return output, context or "market_event_context_unavailable"
    end
    output.settlementID = context.settlementID
    output.regionID = context.regionID
    output.factionID = context.factionID
    output.revision = context.revision
    output.storeRevision = context.storeRevision
    output.now = context.now
    output.available = true
    for index = 1, #(active or {}) do
        output.events[#output.events + 1] = eventSummary(
            active[index], context)
    end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(output.events, _sortEventSummaryDesc)
    else
        table.sort(output.events, _sortEventSummaryDesc)
    end
    while #output.events > MAX_EVENTS do
        output.events[#output.events] = nil
    end
    output.activeEventCount = #output.events
    output.noNews = output.activeEventCount == 0
    return output
end

function Presentation.FactSpecification(summary)
    summary = type(summary) == "table" and summary or {}
    local settlementID = bounded(summary.settlementID, MAX_TEXT)
    settlementID = settlementID ~= "" and settlementID or "world"
    if bounded(summary.eventID, MAX_TEXT) == "" then
        return nil, "market_event_identity_required"
    end
    return {
        factID = summary.factID or Presentation.FactID(
            summary.eventID, settlementID),
        kind = "market.event",
        producer = "dynamictrading:market-events",
        eventID = summary.eventID,
        subject = { id = settlementID, kind = "settlement" },
        location = { id = settlementID, kind = "settlement" },
        occurredAt = number(summary.startsAt, 0),
        observedAt = number(summary.now, summary.startsAt or 0),
        expiresAt = summary.endsAt,
        retention = "derived_current",
        provenance = "public",
        confidence = 1,
        shareable = true,
        payload = {
            eventID = summary.eventID,
            eventType = summary.eventType,
            scopeKind = summary.scope and summary.scope.kind or nil,
            scopeID = summary.scope and summary.scope.id or nil,
            settlementID = settlementID,
            startsAt = summary.startsAt,
            endsAt = summary.endsAt,
            headlineKey = summary.headlineKey,
            descriptionKey = summary.descriptionKey,
            displayHeadline = summary.displayHeadline,
            targetKey = summary.targetKey,
            targetLabel = summary.targetLabel,
            cause = summary.cause,
            actorHint = summary.actorHint,
            importance = summary.importance,
        },
    }
end

return Presentation
