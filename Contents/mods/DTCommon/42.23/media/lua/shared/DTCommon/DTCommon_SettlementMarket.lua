-- Owner: DTCommon.SettlementMarket
-- Responsibility: Server-authoritative bounded settlement market CRUD, revision persistence, maturity classification, and pruning hub.
-- Public API: ResolveSettlementID, Get, GetOrCreate, Commit, ApplyDelta, ResolveMaturity, List, Remove, PruneDestroyed, Diagnostics (+ _GrowthAndFlow: ApplyCommunityGrowth, Recover, ApplyTradeFlow).

local function _sortAsc(a, b) return a < b end
DTCommon = DTCommon or {}
local function sortWithCore(list, comp)
    if type(DTCommon.Sort) == "function" then return DTCommon.Sort(list, comp) end
    local util = PsychopatzCore and PsychopatzCore.Util
    if not (util and type(util.sort) == "function") then
        local ok, loaded = pcall(require, "PsychopatzCore/Collections/PC_Util")
        util = ok and loaded or nil
    end
    if util and type(util.sort) == "function" then util.sort(list, comp) end
end

local GrowthAndFlow = require "DTCommon/DTCommon_SettlementMarket_GrowthAndFlow"

local Registry = DTCommon.SettlementMarket or {}
DTCommon.SettlementMarket = Registry

local Schema = DTCommon.MarketSchema
local Storage = DTCommon.Storage
local Profiles = DTCommon.MarketProfiles
local MAX_REVISION = Schema and Schema.MAX_REVISION or 2147483647
local MAX_SETTLEMENTS = Schema and Schema.MAX_SETTLEMENTS or 256
local MAX_TIMESTAMP = Schema and Schema.MAX_TIMESTAMP or 2147483647

Registry.VERSION = 1

local function authority()
    return Storage and type(Storage.IsAuthority) == "function"
        and Storage.IsAuthority() == true
end

local function boundedID(value)
    value = tostring(value or "")
    if #value > 192 then return string.sub(value, 1, 192) end
    return value
end

local function resolveCanonicalID(settlementID)
    local id = boundedID(settlementID)
    local directory = DTCommon and DTCommon.SettlementDirectory or nil
    if id == "" then return nil, "settlement_id_required" end
    if not directory or type(directory.Get) ~= "function" then
        return id, "settlement_identity_unverified"
    end
    local settlement = directory.Get(id)
    if not settlement or settlement.enabled == false then
        return nil, "settlement_not_found"
    end
    return tostring(settlement.settlementID or id)
end

local function marketData()
    if not Storage or type(Storage.GetMarketData) ~= "function" then
        return nil, "market_storage_unavailable"
    end
    return Storage.GetMarketData()
end

local function copyMarket(value, fallbackID)
    if not Schema or type(Schema.NormalizeMarket) ~= "function" then
        return nil, "market_schema_unavailable"
    end
    return Schema.NormalizeMarket(value, fallbackID)
end

local function nextRevision(value)
    value = math.max(0, math.floor(tonumber(value) or 0))
    return math.min(MAX_REVISION, value + 1)
end

local function clamp(value, low, high, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then
        value = fallback
    end
    return math.max(low, math.min(high, value))
end

local function sortedKeys(value)
    local keys = {}
    for key, _ in pairs(value or {}) do
        if type(key) == "string" and key ~= "" then keys[#keys + 1] = key end
    end
    sortWithCore(keys, _sortAsc)
    return keys
end

function Registry.ResolveSettlementID(settlementID)
    return resolveCanonicalID(settlementID)
end

function Registry.Get(settlementID)
    local id = boundedID(settlementID)
    if id == "" then return nil, "settlement_id_required" end
    local data, reason = marketData()
    if not data then return nil, reason end
    local record = data.markets and data.markets[id] or nil
    if not record then return nil, "market_not_found" end
    return copyMarket(record, id)
end

function Registry.GetOrCreate(settlementID, definition)
    if type(definition) == "string" then definition = { profileID = definition } end
    definition = type(definition) == "table" and definition or {}
    local id, reason = resolveCanonicalID(settlementID)
    if not id then return nil, reason end
    local data
    data, reason = marketData()
    if not data then return nil, reason end
    local existing = data.markets and data.markets[id] or nil
    if existing then return copyMarket(existing, id), false end
    if not authority() then return nil, "server_authority_required" end
    if not Schema or type(Schema.NewSettlementMarket) ~= "function" then
        return nil, "market_schema_unavailable"
    end
    local marketDefinition
    if Profiles and type(Profiles.BuildMarketDefinition) == "function" then
        marketDefinition = Profiles.BuildMarketDefinition(definition.profileID, definition)
    else
        marketDefinition = definition
    end
    local count = 0
    for _ in pairs(data.markets) do count = count + 1 end
    if count >= MAX_SETTLEMENTS then
        local directory = DTCommon and DTCommon.SettlementDirectory or nil
        if directory and type(directory.Get) == "function" then
            for sid, _ in pairs(data.markets) do
                local s = directory.Get(sid)
                if not s or s.enabled == false then
                    data.markets[sid] = nil
                    count = count - 1
                end
            end
        end
        if count >= MAX_SETTLEMENTS then return nil, "market_limit" end
    end
    local market
    market, reason = Schema.NewSettlementMarket(id, marketDefinition)
    if not market then return nil, reason end
    local cfg = rawget(DTCommon, "Config")
    if cfg and type(cfg.GetSettlementWealthShift) == "function" then
        local shift = tonumber(cfg.GetSettlementWealthShift()) or 0
        if shift ~= 0 and definition.wealth == nil then
            market.wealth = clamp((tonumber(market.wealth) or 0.5) + shift, 0.15, 0.95, 0.5)
        end
    end
    if cfg and type(cfg.GetSettlementTreasuryMultiplier) == "function" then
        local mult = tonumber(cfg.GetSettlementTreasuryMultiplier()) or 1.0
        if mult ~= 1.0 and definition.treasury == nil and tonumber(market.treasury) then
            market.treasury = math.max(100, math.floor(tonumber(market.treasury) * mult + 0.5))
        end
    end
    local oldRevision = data.revision
    data.markets[id] = market
    local saved
    saved, reason = Storage.SaveMarketData()
    if not saved then
        data.markets[id] = nil
        data.revision = oldRevision
        return nil, reason or "market_save_failed"
    end
    return copyMarket(market, id), true
end

function Registry.Commit(settlementID, value, expectedRevision)
    if not authority() then return nil, "server_authority_required" end
    local id, reason = resolveCanonicalID(settlementID)
    if not id then return nil, reason end
    local data
    data, reason = marketData()
    if not data then return nil, reason end
    local existing = data.markets and data.markets[id] or nil
    if not existing then return nil, "market_not_found" end
    if expectedRevision ~= nil then
        local incomingRevision = tonumber(expectedRevision)
        if not incomingRevision or math.floor(incomingRevision) ~= tonumber(existing.revision or 0) then
            return nil, "market_revision_conflict"
        end
    end
    local normalized
    normalized, reason = copyMarket(value, id)
    if not normalized then return nil, reason end
    normalized.settlementID = id
    normalized.revision = nextRevision(existing.revision)
    local oldMarket = existing
    local oldRevision = data.revision
    data.markets[id] = normalized
    local saved
    saved, reason = Storage.SaveMarketData()
    if not saved then
        data.markets[id] = oldMarket
        data.revision = oldRevision
        return nil, reason or "market_save_failed"
    end
    return copyMarket(normalized, id)
end

function Registry.ApplyDelta(settlementID, delta, options)
    if not authority() then return nil, "server_authority_required" end
    local id = boundedID(settlementID)
    options = type(options) == "table" and options or {}
    local current = Registry.Get(id)
    if not current then return nil, "market_not_found" end
    delta = type(delta) == "table" and delta or {}
    local categories = type(delta.categories) == "table" and delta.categories or delta
    local candidate = {
        profileID = current.profileID,
        wealth = current.wealth,
        lastUpdateAt = current.lastUpdateAt,
        categories = {},
    }
    for key, value in pairs(current.categories or {}) do
        candidate.categories[key] = { supply = value.supply, demand = value.demand }
    end
    local changed = false
    local keys = sortedKeys(categories)
    for index = 1, math.min(#keys, Schema.MAX_CATEGORIES) do
        local key = keys[index]
        local value = categories[key]
        if type(value) == "table" then
            local baseline = candidate.categories[key]
                or (Profiles and Profiles.Baseline and Profiles.Baseline(current.profileID, key))
                or { supply = 0.5, demand = 0.5 }
            local supply = clamp(baseline.supply + clamp(value.supplyDelta, -1, 1, 0), 0, 1, 0.5)
            local demand = clamp(baseline.demand + clamp(value.demandDelta, -1, 1, 0), 0, 1, 0.5)
            if supply ~= baseline.supply or demand ~= baseline.demand then changed = true end
            candidate.categories[key] = { supply = supply, demand = demand }
        end
    end
    local wDelta = clamp(delta.wealthDelta, -1, 1, 0)
    candidate.wealth = clamp(candidate.wealth + wDelta, 0, 1, 0.5)
    if candidate.wealth ~= current.wealth then changed = true end
    local now = tonumber(options.now)
    if now then
        now = clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt)
        if now ~= current.lastUpdateAt then changed = true end
        candidate.lastUpdateAt = now
    end
    if not changed then return current, false end
    local expectedRevision = options.expectedRevision
    if expectedRevision == nil then expectedRevision = current.revision end
    local committed, err = Registry.Commit(id, candidate, expectedRevision)
    if not committed then return nil, err end
    return committed, true
end

function Registry.ResolveMaturity(market, community)
    local wealth = tonumber(type(market) == "table" and market.wealth or market) or 0.5
    local mode = type(community) == "table" and string.lower(tostring(community.mode or "")) or ""
    if mode == "camped" or mode == "staging" or wealth < 0.35 then
        return { id = "camp", label = "Camp", maxGrade = 2, budgetScale = 0.35, canRecruitCrew = false }
    end
    if wealth >= 0.65 then
        return { id = "hub", label = "Trading Hub", maxGrade = 4, budgetScale = 1.50, canRecruitCrew = true }
    end
    return { id = "post", label = "Trading Post", maxGrade = 3, budgetScale = 1.00, canRecruitCrew = false }
end

function Registry.List(limit)
    local data, reason = marketData()
    local keys, output = {}, {}
    limit = math.max(1, math.min(MAX_SETTLEMENTS, math.floor(tonumber(limit) or MAX_SETTLEMENTS)))
    if not data then return output, reason end
    for key, _ in pairs(data.markets or {}) do
        if type(key) == "string" then keys[#keys + 1] = key end
    end
    sortWithCore(keys, _sortAsc)
    for index = 1, math.min(#keys, limit) do
        local market = copyMarket(data.markets[keys[index]], keys[index])
        if market then output[#output + 1] = market end
    end
    return output
end

function Registry.Remove(settlementID)
    if not authority() then return false, "server_authority_required" end
    local id = boundedID(settlementID)
    if id == "" then return false, "settlement_id_required" end
    local data, reason = marketData()
    if not data then return false, reason end
    if not data.markets[id] then return false, "market_not_found" end
    data.markets[id] = nil
    Storage.SaveMarketData()
    return true
end

function Registry.PruneDestroyed(validSettlementSet)
    if not authority() then return 0, "server_authority_required" end
    local data, reason = marketData()
    if not data then return 0, reason end
    local removed = 0
    local directory = DTCommon and DTCommon.SettlementDirectory or nil
    for sid, _ in pairs(data.markets) do
        local alive = false
        if type(validSettlementSet) == "table" then
            alive = validSettlementSet[sid] == true
        elseif directory and type(directory.Get) == "function" then
            local s = directory.Get(sid)
            alive = s ~= nil and s.enabled ~= false
        else
            alive = true
        end
        if not alive then
            data.markets[sid] = nil
            removed = removed + 1
        end
    end
    if removed > 0 then Storage.SaveMarketData() end
    return removed
end

function Registry.Diagnostics()
    local data, reason = marketData()
    if not data then return nil, reason end
    local count, categoryCount, categories = 0, 0, {}
    for _, market in pairs(data.markets or {}) do
        count = count + 1
        for category, _ in pairs(market.categories or {}) do
            categories[category] = true
        end
    end
    for _, _ in pairs(categories) do categoryCount = categoryCount + 1 end
    return {
        version = Registry.VERSION,
        schemaVersion = data.schemaVersion,
        revision = data.revision,
        marketCount = count,
        categoryCount = categoryCount,
    }
end

GrowthAndFlow.Attach(Registry, {
    authority = authority,
    boundedID = boundedID,
    marketData = marketData,
    clamp = clamp,
    sortedKeys = sortedKeys,
    MAX_TIMESTAMP = MAX_TIMESTAMP,
    getSchema = function() return Schema end,
    getProfiles = function() return Profiles end,
})

return Registry
