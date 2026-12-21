-- Canonical, build-agnostic market event archetype registry (common/).
-- Supports declarative trigger specs (item_flow, category_pressure, opportunity,
-- custom), localized headline interpolation, and ConvoDSL addon registration.
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.MarketEventRegistry = DTCommon.MarketEventRegistry or {}

local Registry = DTCommon.MarketEventRegistry

Registry.VERSION = 3

local ARCHETYPES = {}
local ORDERED_IDS = {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortList(list)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, _sortAsc)
    else
        table.sort(list, _sortAsc)
    end
end

local function interpolate(template, params, settlementID)
    local out = tostring(template or "")
    local target = (type(params) == "table" and (params.targetLabel or params.targetKey)) or ""
    local actor = (type(params) == "table" and params.actorHint) or ""
    local town = tostring(settlementID or "town")
    out = string.gsub(out, "{target}", tostring(target))
    out = string.gsub(out, "{settlement}", town)
    out = string.gsub(out, "{actor}", tostring(actor))
    out = string.gsub(out, "%%1", tostring(target))
    out = string.gsub(out, "%%2", town)
    return out
end

function Registry.Register(id, definition)
    local key = tostring(id or "")
    if key == "" or type(definition) ~= "table" then
        return false, "archetype_invalid"
    end
    local isNew = ARCHETYPES[key] == nil
    local copy = {}
    for k, v in pairs(definition) do copy[k] = v end
    copy.id = key
    copy.type = tostring(copy.type or key)
    copy.convoTopic = tostring(copy.convoTopic or copy.type)
    copy.importance = math.max(0, math.min(5, math.floor(tonumber(copy.importance) or 1)))
    copy.defaultCause = tostring(copy.defaultCause or key)
    ARCHETYPES[key] = copy
    if isNew then
        ORDERED_IDS[#ORDERED_IDS + 1] = key
        sortList(ORDERED_IDS)
    end
    return true, key
end

function Registry.Get(id)
    local key = tostring(id or "")
    return key ~= "" and ARCHETYPES[key] or nil
end

function Registry.List()
    local out = {}
    for i = 1, #ORDERED_IDS do
        out[#out + 1] = ARCHETYPES[ORDERED_IDS[i]]
    end
    return out
end

function Registry.ListIDs()
    local out = {}
    for i = 1, #ORDERED_IDS do
        out[#out + 1] = ORDERED_IDS[i]
    end
    return out
end

function Registry.ResolveHeadline(eventType, params, settlementID)
    local arch = ARCHETYPES[tostring(eventType or "")]
    local fallback = (arch and arch.headlineFallback)
        or (tostring(eventType or "Market update"))
    local template = fallback
    if arch and arch.headlineKey and type(DTCommon.T) == "function" then
        local localized = DTCommon.T(arch.headlineKey, fallback)
        if type(localized) == "string" and localized ~= "" and localized ~= arch.headlineKey then
            template = localized
        end
    end
    return interpolate(template, params, settlementID)
end

function Registry.BuildEvent(archetypeID, targetKey, eventID, scope, startsAt, endsAt, extra)
    local arch = ARCHETYPES[tostring(archetypeID or "")]
    if not arch then return nil, "market_event_archetype_unknown" end
    extra = type(extra) == "table" and extra or {}
    local keyStr = tostring(targetKey or "")
    local label = tostring(extra.targetLabel or keyStr)
    if string.find(label, ".", 1, true) and not extra.targetLabel then
        label = string.gsub(label, "^[^%.]+%.", "")
        label = string.gsub(label, "_", " ")
    end
    local modifiers = {}
    if type(arch.buildModifiers) == "function" then
        local built = arch.buildModifiers(keyStr, extra)
        if type(built) == "table" then modifiers = built end
    end
    return {
        schemaVersion = 2,
        eventID = eventID,
        type = arch.type,
        startsAt = startsAt,
        endsAt = endsAt,
        scope = scope,
        modifiers = modifiers,
        presentation = {
            headlineKey = arch.headlineKey,
            descriptionKey = arch.descriptionKey,
            importance = arch.importance,
        },
        params = {
            targetKey = keyStr ~= "" and keyStr or nil,
            targetLabel = label ~= "" and label or nil,
            cause = tostring(extra.cause or arch.defaultCause),
            actorHint = extra.actorHint and tostring(extra.actorHint) or nil,
        },
    }
end

function Registry.RegisterAddon(modID)
    local id = tostring(modID or "")
    if id == "" then return false, "addon_mod_id_required" end
    local dsl = rawget(DTCommon, "ConvoDSL")
    local coreDSL = dsl and dsl.CoreDSL or nil
    if coreDSL and type(coreDSL.RegisterModSource) == "function" then
        coreDSL.RegisterModSource(id)
        return true, id
    end
    local core = rawget(_G, "PsychopatzCore")
    local engine = core and core.ConvoEngine and core.ConvoEngine.ConvoDSL or nil
    if engine and type(engine.RegisterModSource) == "function" then
        engine.RegisterModSource(id)
        return true, id
    end
    return false, "convo_dsl_unavailable"
end

DTCommon.RegisterMarketEvent = Registry.Register
DTCommon.RegisterMarketEventArchetype = Registry.Register
DTCommon.RegisterEventAddon = Registry.RegisterAddon

return Registry
