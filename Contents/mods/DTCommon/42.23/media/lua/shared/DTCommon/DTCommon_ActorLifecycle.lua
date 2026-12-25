-- Thin DynamicTrading bridge to PsychopatzCore's canonical actor lifecycle
-- and mark-and-sweep GC. DynamicTrading owns only commercial trader state and
-- active obligations; Core remains authoritative for actor identity, tombstones,
-- and GC orchestration.
DTCommon = DTCommon or {}

local Adapter = DTCommon.ActorLifecycle or {}
DTCommon.ActorLifecycle = Adapter

local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"

Adapter.PROVIDER_ID = "DynamicTrading.CommercialRoots"

local OBLIGATION_BUCKETS = { "obligations", "contracts", "debts" }
local OBLIGATION_REF_FIELDS = {
    "actorID",
    "actorId",
    "counterpartyID",
    "counterpartyRef",
    "targetRef",
    "targetKey",
    "obligorID",
    "creditorID",
    "debtorID",
    "counterparty",
}

local function safeRef(value)
    if type(value) ~= "string" and type(value) ~= "number" then return nil end
    local text = tostring(value)
    if text == "" or #text > 128 or string.find(text, "[%c]") then
        return nil
    end
    return text
end

local function isAuthority()
    if DTCommon and DTCommon.Storage
        and type(DTCommon.Storage.IsAuthority) == "function"
    then
        return DTCommon.Storage.IsAuthority() == true
    end
    local runtime = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if runtime and type(runtime.HasServerAuthority) == "function" then
        return runtime.HasServerAuthority() == true
    end
    if runtime and type(runtime.AllowsServerCode) == "function" then
        return runtime.AllowsServerCode() == true
    end
    return true
end

local function worldAgeHours(options)
    if type(options) == "table" then
        if tonumber(options.retiredAt) ~= nil then
            return math.max(0, tonumber(options.retiredAt))
        end
        if tonumber(options.now) ~= nil then
            return math.max(0, tonumber(options.now))
        end
    end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return sig.GetWorldAgeHours()
    end
    if type(getGameTime) == "function" then
        local gt = getGameTime()
        if gt and type(gt.getWorldAgeHours) == "function" then
            local hours = tonumber(gt:getWorldAgeHours())
            if hours and hours == hours then return math.max(0, hours) end
        end
    end
    return 0
end

local function compareStringKey(a, b)
    return tostring(a) < tostring(b)
end

local function sortList(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

local function sortedKeys(tbl)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sortedKeys) == "function" then
        return util.sortedKeys(tbl, {}, compareStringKey)
    end
    local keys = {}
    for key in pairs(type(tbl) == "table" and tbl or {}) do
        keys[#keys + 1] = key
    end
    return sortList(keys, compareStringKey)
end

local function resolveCoreRegistry(options)
    if type(options) == "table" and options.registry then
        return options.registry
    end
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    return actors and actors.DefaultRegistry or nil
end

local function resolveActorsModule()
    return PsychopatzCore and PsychopatzCore.Actors or nil
end

local function resolveService()
    return DTCommon and DTCommon.TraderService or nil
end

local function resolvePolicy()
    return DTCommon and DTCommon.CoreActorPolicy or nil
end

local function resolveStorage()
    return DTCommon and DTCommon.Storage or nil
end

local function resolveWorldKnowledge(options)
    if type(options) == "table" and type(options.worldKnowledge) == "table" then
        return options.worldKnowledge
    end
    if PsychopatzCore and type(PsychopatzCore.WorldKnowledge) == "table" then
        return PsychopatzCore.WorldKnowledge
    end
    local ok, mod = pcall(
        require, "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
    )
    if ok and type(mod) == "table" then return mod end
    return nil
end

local function touchAndTransmit()
    local storage = resolveStorage()
    if not storage then return end
    if type(storage.Touch) == "function" then storage.Touch() end
    if type(storage.Transmit) == "function" then storage.Transmit() end
end

local function buildMatchSet(ref, tombstone, extraAliases)
    local set = {}
    local function add(value)
        local text = safeRef(value)
        if not text then return end
        set[text] = true
        if string.sub(text, 1, 4) == "npc:" then
            set[string.sub(text, 5)] = true
        elseif string.sub(text, 1, 6) == "actor:" then
            set[string.sub(text, 7)] = true
            set["npc:" .. text] = true
        else
            set["npc:" .. text] = true
            set["actor:" .. text] = true
        end
    end
    add(ref)
    if type(tombstone) == "table" then
        add(tombstone.ref)
        for _, alias in ipairs(tombstone.aliases or {}) do
            add(alias)
        end
    end
    if type(extraAliases) == "table" then
        for _, alias in ipairs(extraAliases) do
            add(alias)
        end
    end
    return set
end

local function iterTradersSorted()
    local byID = {}
    local service = resolveService()
    local storage = resolveStorage()
    if service and type(service.ForEach) == "function" then
        service.ForEach(function(traderID, record)
            local key = safeRef(traderID)
            if key and type(record) == "table" then
                byID[key] = record
            end
        end)
    elseif storage and type(storage.GetData) == "function" then
        local data = storage.GetData()
        for traderID, record in pairs((type(data) == "table" and data.t) or {}) do
            local key = safeRef(traderID)
            if key and type(record) == "table" then
                byID[key] = record
            end
        end
    end
    local ordered = {}
    for _, key in ipairs(sortedKeys(byID)) do
        ordered[#ordered + 1] = { traderID = key, record = byID[key] }
    end
    return ordered
end

local function isEntryActive(entry)
    if type(entry) ~= "table" then return false end
    if entry.active == true then return true end
    local status = type(entry.status) == "string" and string.lower(entry.status) or nil
    return status == "active" or status == "open"
end

local function collectEntryRefs(entry, seen, out)
    for index = 1, #OBLIGATION_REF_FIELDS do
        local candidate = safeRef(entry[OBLIGATION_REF_FIELDS[index]])
        if candidate and not seen[candidate] then
            seen[candidate] = true
            out[#out + 1] = candidate
        end
    end
end

local Internal = Adapter.Internal or {}
Adapter.Internal = Internal
Internal.OBLIGATION_BUCKETS = OBLIGATION_BUCKETS
Internal.safeRef = safeRef
Internal.isAuthority = isAuthority
Internal.worldAgeHours = worldAgeHours
Internal.compareStringKey = compareStringKey
Internal.sortList = sortList
Internal.sortedKeys = sortedKeys
Internal.resolveCoreRegistry = resolveCoreRegistry
Internal.resolveActorsModule = resolveActorsModule
Internal.resolveService = resolveService
Internal.resolvePolicy = resolvePolicy
Internal.resolveStorage = resolveStorage
Internal.resolveWorldKnowledge = resolveWorldKnowledge
Internal.touchAndTransmit = touchAndTransmit
Internal.buildMatchSet = buildMatchSet
Internal.iterTradersSorted = iterTradersSorted
Internal.isEntryActive = isEntryActive
Internal.collectEntryRefs = collectEntryRefs

function Adapter.HasActiveObligations(record, traderID)
    local seen = {}
    local refs = {}
    local foundActive = false
    local primaryActorID = type(record) == "table"
        and type(record.ca) == "table"
        and safeRef(record.ca.actorID)
        or nil

    local function scanContainer(container, filterTraderID, defaultActorID)
        if type(container) ~= "table" then return end
        for _, key in ipairs(sortedKeys(container)) do
            local entry = container[key]
            if isEntryActive(entry) then
                local entryTrader = safeRef(entry.traderID or entry.traderId)
                local matchesTrader = filterTraderID == nil
                    or entryTrader == nil
                    or entryTrader == safeRef(filterTraderID)
                if matchesTrader then
                    foundActive = true
                    collectEntryRefs(entry, seen, refs)
                    if defaultActorID and not seen[defaultActorID] then
                        seen[defaultActorID] = true
                        refs[#refs + 1] = defaultActorID
                    end
                end
            end
        end
    end

    if type(record) == "table" then
        for index = 1, #OBLIGATION_BUCKETS do
            scanContainer(record[OBLIGATION_BUCKETS[index]], nil, primaryActorID)
        end
    end

    local storage = resolveStorage()
    local data = storage and type(storage.GetData) == "function"
        and storage.GetData() or nil
    if type(data) == "table" then
        for index = 1, #OBLIGATION_BUCKETS do
            scanContainer(
                data[OBLIGATION_BUCKETS[index]],
                traderID,
                traderID ~= nil and primaryActorID or nil
            )
        end
    end

    sortList(refs, compareStringKey)
    return foundActive, refs
end

function Adapter.ClearDeadWorldKnowledge(actorID, aliases, options)
    local wkg = resolveWorldKnowledge(options)
    if type(wkg) ~= "table" or type(wkg.KnowledgeState) ~= "table" then
        return 0
    end
    local byActor = wkg.KnowledgeState.byActor
    if type(byActor) ~= "table" then return 0 end

    local matchSet = buildMatchSet(actorID, options and options.tombstone, aliases)
    local cleared = 0
    for _, key in ipairs(sortedKeys(byActor)) do
        if matchSet[tostring(key)] then
            byActor[key] = nil
            cleared = cleared + 1
        end
    end

    local runtime = wkg.KnowledgeState.runtime
    if type(runtime) == "table" and type(runtime.cooldowns) == "table" then
        for _, key in ipairs(sortedKeys(runtime.cooldowns)) do
            if matchSet[tostring(key)] then
                runtime.cooldowns[key] = nil
            end
        end
    end
    return cleared
end

require "DTCommon/DTCommon_ActorLifecycle_Retire"
require "DTCommon/DTCommon_ActorLifecycle_GC"

Adapter.RegisterGCProvider()

local function registerHook()
    if isAuthority() then Adapter.RegisterGCProvider() end
end

if Events and Events.OnInitGlobalModData
    and type(Events.OnInitGlobalModData.Add) == "function"
    and not Adapter._gcInitHookRegistered
then
    Adapter._gcInitHookRegistered = true
    Events.OnInitGlobalModData.Add(registerHook)
end

if Events and Events.OnServerStarted
    and type(Events.OnServerStarted.Add) == "function"
    and not Adapter._gcServerHookRegistered
then
    Adapter._gcServerHookRegistered = true
    Events.OnServerStarted.Add(registerHook)
end

return Adapter
