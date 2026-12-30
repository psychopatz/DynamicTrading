-- Canonical, build-agnostic market event archetype registry (common/).
-- Supports declarative trigger specs (item_flow, category_pressure, opportunity,
-- custom), and localized headline interpolation.
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.MarketEventRegistry = DTCommon.MarketEventRegistry or {}

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Registry = DTCommon.MarketEventRegistry

Registry.VERSION = 3

local REG = PC_Registry.GetOrCreate("DynamicTrading.MarketEvents", {
    onDuplicate = "replace",
    orderBy = "id_asc",
})
Registry.Registry = REG

local function resolveTownLabel(settlementID)
    if not settlementID or tostring(settlementID) == "" then return "town" end
    local sid = tostring(settlementID)
    local dir = DTCommon and rawget(DTCommon, "SettlementDirectory") or nil
    if dir and type(dir.Get) == "function" then
        local ok, entry = pcall(dir.Get, sid)
        if ok and type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
            return entry.name
        end
    end
    return sid ~= "" and sid or "town"
end

local function interpolate(template, params, settlementID)
    local out = tostring(template or "")
    local target = (type(params) == "table" and (params.targetLabel or params.targetKey)) or ""
    local actor = (type(params) == "table" and params.actorHint) or ""
    local town = resolveTownLabel(settlementID)
    out = string.gsub(out, "{target}", tostring(target))
    out = string.gsub(out, "{settlement}", town)
    out = string.gsub(out, "{actor}", tostring(actor))
    out = string.gsub(out, "%%1", tostring(target))
    out = string.gsub(out, "%%2", town)
    return out
end

function Registry.Register(id, definition, opts)
    local key = tostring(id or "")
    if key == "" or type(definition) ~= "table" then
        return false, "archetype_invalid"
    end
    local copy = {}
    for k, v in pairs(definition) do copy[k] = v end
    copy.id = key
    copy.type = tostring(copy.type or key)
    copy.convoTopic = tostring(copy.convoTopic or copy.type)
    copy.importance = math.max(0, math.min(5, math.floor(tonumber(copy.importance) or 1)))
    copy.defaultCause = tostring(copy.defaultCause or key)
    local ok, res = REG:Register(key, copy, opts)
    if not ok then return false, res end
    return true, key
end

function Registry.Extend(id, patch, opts)
    local key = tostring(id or "")
    if key == "" or type(patch) ~= "table" then return false, "archetype_invalid" end
    return REG:Extend(key, patch, opts)
end

function Registry.Get(id)
    local key = tostring(id or "")
    return key ~= "" and REG:Get(key) or nil
end

function Registry.List()
    return REG:List()
end

function Registry.ListIDs()
    local ids = REG:Ids()
    local out = {}
    for i = 1, #ids do out[i] = ids[i] end
    return out
end

function Registry.ResolveHeadline(eventType, params, settlementID)
    local arch = REG:Get(tostring(eventType or ""))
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
    local arch = REG:Get(tostring(archetypeID or ""))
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
    -- Self-registering Lua Dialogue packs load automatically via PZ's shared loader.
    return true, id
end

DTCommon.RegisterMarketEvent = Registry.Register
DTCommon.RegisterEventAddon = Registry.RegisterAddon

return Registry
