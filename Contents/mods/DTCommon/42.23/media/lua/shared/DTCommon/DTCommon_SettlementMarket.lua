-- Server-authoritative bounded settlement market registry. It persists only
-- category pressure and profile identity; exact item inventory remains owned by
-- DTCommon.TraderService and MarketSense remains the catalog authority.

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
    if not value or value ~= value or value == math.huge
        or value == -math.huge
    then value = fallback end
    return math.max(low, math.min(high, value))
end

local function sortedKeys(value)
    local keys = {}
    for key, _ in pairs(value or {}) do
        if type(key) == "string" and key ~= "" then
            keys[#keys + 1] = key
        end
    end
    sortWithCore(keys, _sortAsc)
    return keys
end

function Registry.ResolveSettlementID(settlementID)
    return resolveCanonicalID(settlementID)
end

function Registry.Get(settlementID)
    local id = boundedID(settlementID)
    local data, reason
    local record
    if id == "" then return nil, "settlement_id_required" end
    data, reason = marketData()
    if not data then return nil, reason end
    record = data.markets and data.markets[id] or nil
    if not record then return nil, "market_not_found" end
    return copyMarket(record, id)
end

function Registry.GetOrCreate(settlementID, definition)
    local id
    local reason
    local data
    local existing
    local market
    local oldRevision
    local saved
    local profile
    local marketDefinition
    if type(definition) == "string" then
        definition = { profileID = definition }
    end
    definition = type(definition) == "table" and definition or {}
    id, reason = resolveCanonicalID(settlementID)
    if not id then return nil, reason end
    data, reason = marketData()
    if not data then return nil, reason end
    existing = data.markets and data.markets[id] or nil
    if existing then return copyMarket(existing, id), false end
    if not authority() then return nil, "server_authority_required" end
    if not Schema or type(Schema.NewSettlementMarket) ~= "function" then
        return nil, "market_schema_unavailable"
    end
    if Profiles and type(Profiles.BuildMarketDefinition) == "function" then
        marketDefinition, profile = Profiles.BuildMarketDefinition(
            definition.profileID, definition)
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
    oldRevision = data.revision
    data.markets[id] = market
    saved, reason = Storage.SaveMarketData()
    if not saved then
        data.markets[id] = nil
        data.revision = oldRevision
        return nil, reason or "market_save_failed"
    end
    return copyMarket(market, id), true
end

function Registry.Commit(settlementID, value, expectedRevision)
    local id
    local reason
    local data
    local existing
    local normalized
    local oldRevision
    local oldMarket
    local saved
    local incomingRevision
    if not authority() then return nil, "server_authority_required" end
    id, reason = resolveCanonicalID(settlementID)
    if not id then return nil, reason end
    data, reason = marketData()
    if not data then return nil, reason end
    existing = data.markets and data.markets[id] or nil
    if not existing then return nil, "market_not_found" end
    if expectedRevision ~= nil then
        incomingRevision = tonumber(expectedRevision)
        if not incomingRevision
            or math.floor(incomingRevision) ~= tonumber(existing.revision or 0)
        then
            return nil, "market_revision_conflict"
        end
    end
    normalized, reason = copyMarket(value, id)
    if not normalized then return nil, reason end
    normalized.settlementID = id
    normalized.revision = nextRevision(existing.revision)
    oldMarket = existing
    oldRevision = data.revision
    data.markets[id] = normalized
    saved, reason = Storage.SaveMarketData()
    if not saved then
        data.markets[id] = oldMarket
        data.revision = oldRevision
        return nil, reason or "market_save_failed"
    end
    return copyMarket(normalized, id)
end

function Registry.ApplyDelta(settlementID, delta, options)
    local id = boundedID(settlementID)
    local current
    local candidate
    local categories
    local keys
    local expectedRevision
    local changed = false
    local now
    local value
    local baseline
    local supply
    local demand
    local index
    local key
    local committed
    if not authority() then return nil, "server_authority_required" end
    options = type(options) == "table" and options or {}
    current = Registry.Get(id)
    if not current then return nil, "market_not_found" end
    delta = type(delta) == "table" and delta or {}
    categories = type(delta.categories) == "table"
        and delta.categories or delta
    candidate = {
        profileID = current.profileID,
        wealth = current.wealth,
        lastUpdateAt = current.lastUpdateAt,
        categories = {},
    }
    for key, value in pairs(current.categories or {}) do
        candidate.categories[key] = {
            supply = value.supply,
            demand = value.demand,
        }
    end
    keys = sortedKeys(categories)
    for index = 1, math.min(#keys, Schema.MAX_CATEGORIES) do
        key = keys[index]
        value = categories[key]
        if type(value) == "table" then
            baseline = candidate.categories[key]
                or (Profiles and Profiles.Baseline
                    and Profiles.Baseline(current.profileID, key))
                or { supply = 0.5, demand = 0.5 }
            supply = clamp(baseline.supply
                + clamp(value.supplyDelta, -1, 1, 0), 0, 1, 0.5)
            demand = clamp(baseline.demand
                + clamp(value.demandDelta, -1, 1, 0), 0, 1, 0.5)
            if supply ~= baseline.supply or demand ~= baseline.demand
            then changed = true end
            candidate.categories[key] = {
                supply = supply,
                demand = demand,
            }
        end
    end
    value = clamp(delta.wealthDelta, -1, 1, 0)
    candidate.wealth = clamp(candidate.wealth + value, 0, 1, 0.5)
    if candidate.wealth ~= current.wealth then changed = true end
    now = tonumber(options.now)
    if now then
        now = clamp(now, current.lastUpdateAt, MAX_TIMESTAMP,
            current.lastUpdateAt)
        if now ~= current.lastUpdateAt then changed = true end
        candidate.lastUpdateAt = now
    end
    if not changed then return current, false end
    expectedRevision = options.expectedRevision
    if expectedRevision == nil then expectedRevision = current.revision end
    committed, value = Registry.Commit(id, candidate, expectedRevision)
    if not committed then return nil, value end
    return committed, true
end

-- Pure read-only maturity classification derived from existing market.wealth
-- and optional Project Hoomans community metadata (zero parallel save fields).
function Registry.ResolveMaturity(market, community)
    local wealth = tonumber(type(market) == "table" and market.wealth or market) or 0.5
    local mode = type(community) == "table" and string.lower(tostring(community.mode or "")) or ""
    if mode == "camped" or mode == "staging" or wealth < 0.35 then
        return {
            id = "camp",
            label = "Camp",
            maxGrade = 2,
            budgetScale = 0.35,
            canRecruitCrew = false,
        }
    end
    if wealth >= 0.65 then
        return {
            id = "hub",
            label = "Trading Hub",
            maxGrade = 4,
            budgetScale = 1.50,
            canRecruitCrew = true,
        }
    end
    return {
        id = "post",
        label = "Trading Post",
        maxGrade = 3,
        budgetScale = 1.00,
        canRecruitCrew = false,
    }
end

local GROWTH_RESOURCE_TO_CATEGORY = {
    food = "Food",
    water = "Liquid",
    medical = "Medical",
    medicine = "Medical",
    materials = "Building",
    supplies = "Resource",
    tools = "Tool",
    ammunition = "Weapon",
}

-- Single server-authoritative seam for organic settlement growth and shocks
-- driven by PH scavenging, resident trading excursions, player trades, or raids.
function Registry.ApplyCommunityGrowth(settlementID, spec, options)
    if not authority() then return nil, "server_authority_required" end
    local id = boundedID(settlementID)
    if id == "" then return nil, "settlement_id_required" end
    local current = Registry.Get(id)
    if not current then return nil, "market_not_found" end
    spec = type(spec) == "table" and spec or {}
    options = type(options) == "table" and options or {}

    local wealthDelta = clamp(spec.wealthDelta, -0.25, 0.25, 0)
    local treasuryDelta = math.floor(tonumber(spec.treasuryDelta) or 0)
    local nextCats = {}
    for k, v in pairs(current.categories or {}) do
        nextCats[k] = { supply = v.supply, demand = v.demand }
    end

    local changed = false
    if type(spec.yields) == "table" then
        for resKey, rawAmt in pairs(spec.yields) do
            local amt = tonumber(rawAmt) or 0
            local cat = GROWTH_RESOURCE_TO_CATEGORY[string.lower(tostring(resKey or ""))]
                or (nextCats[tostring(resKey)] and tostring(resKey))
            if cat and amt ~= 0 then
                local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                local shift = clamp(amt * 0.012, -0.18, 0.18, 0)
                local ns = clamp(curCat.supply + shift, 0.05, 0.98, 0.5)
                local nd = clamp(curCat.demand - shift * 0.85, 0.05, 0.98, 0.5)
                if ns ~= curCat.supply or nd ~= curCat.demand then changed = true end
                nextCats[cat] = { supply = ns, demand = nd }
            end
        end
    end

    if type(spec.categories) == "table" then
        for cat, delta in pairs(spec.categories) do
            if type(delta) == "table" then
                local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                local ns = clamp(curCat.supply + clamp(delta.supplyDelta, -0.35, 0.35, 0), 0.05, 0.98, 0.5)
                local nd = clamp(curCat.demand + clamp(delta.demandDelta, -0.35, 0.35, 0), 0.05, 0.98, 0.5)
                if ns ~= curCat.supply or nd ~= curCat.demand then changed = true end
                nextCats[cat] = { supply = ns, demand = nd }
            end
        end
    end

    local nextWealth = clamp((tonumber(current.wealth) or 0.5) + wealthDelta, 0.15, 0.95, 0.5)
    if nextWealth ~= current.wealth then changed = true end

    local curTreasury = math.max(0, math.floor(tonumber(current.treasury) or 0))
    local nextTreasury = math.max(0, math.min(50000, curTreasury + treasuryDelta))
    if nextTreasury ~= curTreasury then changed = true end

    local now = tonumber(options.now or spec.now)
    local nextUpdated = now and clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt)
        or current.lastUpdateAt
    if not changed and nextUpdated == current.lastUpdateAt then
        return current, false
    end

    local candidate = {
        profileID = current.profileID,
        wealth = nextWealth,
        treasury = nextTreasury,
        lastUpdateAt = nextUpdated,
        categories = nextCats,
        itemFlows = current.itemFlows,
        wantedTags = current.wantedTags,
    }
    local committed, reason = Registry.Commit(id, candidate, options.expectedRevision or current.revision)
    if not committed then return nil, reason end
    return committed, true
end

function Registry.Recover(settlementID, elapsedHours, options)
    local id = boundedID(settlementID)
    local current
    local candidate
    local profile
    local categories = {}
    local keys
    local hours
    local now
    local rate
    local factor
    local source
    local target
    local value
    local changed = false
    local key
    local committed
    local reason
    options = type(options) == "table" and options or {}
    current = Registry.Get(id)
    if not current then return nil, "market_not_found" end
    if Profiles and type(Profiles.Get) == "function" then
        profile = Profiles.Get(current.profileID)
    end
    profile = profile or {
        wealth = 0.5,
        categories = {},
    }
    hours = tonumber(elapsedHours or options.elapsedHours)
    now = tonumber(options.now)
    if hours == nil and now ~= nil then
        hours = math.max(0, now - current.lastUpdateAt)
    end
    hours = clamp(hours, 0, MAX_TIMESTAMP, 0)
    local halfLifeCat = clamp(options.halfLifeHours, 1, 720, 48)
    local halfLifeItem = clamp(options.itemHalfLifeHours, 1, 720, 36)
    if options.recoveryRate ~= nil then
        rate = clamp(options.recoveryRate, 0, 1, 0.1)
        factor = 1.0 - math.exp(-hours * rate)
    else
        factor = 1.0 - math.exp((-0.6931471805599453 * hours) / halfLifeCat)
    end
    if factor > 1 then factor = 1 elseif factor < 0 then factor = 0 end
    if now == nil then now = current.lastUpdateAt + hours end
    now = clamp(now, current.lastUpdateAt, MAX_TIMESTAMP,
        current.lastUpdateAt)
    for key, value in pairs(current.categories or {}) do
        categories[key] = value
    end
    for key, value in pairs(profile.categories or {}) do
        categories[key] = categories[key] or value
    end
    local flowMod = rawget(DTCommon, "ItemFlow")
    local nextFlows = current.itemFlows
    local flowsChanged = false
    if flowMod and type(flowMod.DecayMap) == "function" and type(current.itemFlows) == "table" then
        nextFlows, flowsChanged = flowMod.DecayMap(current.itemFlows, hours, halfLifeItem)
    end
    local nextTreasury = current.treasury
    if tonumber(current.treasury) and tonumber(current.targetTreasury or current.treasury) then
        local gateway = rawget(DTCommon, "MarketSenseGateway")
        local priceScale = (gateway and type(gateway.GetPriceScaleFactor) == "function")
            and (tonumber(gateway.GetPriceScaleFactor()) or 1.0) or 1.0
        local targetTreasury = tonumber(current.targetTreasury)
            or math.max(500, math.floor((current.wealth or 0.5) * 8000 * priceScale + 0.5))
        local recoveredTreasury = math.floor(
            current.treasury + (targetTreasury - current.treasury) * factor + 0.5
        )
        if recoveredTreasury ~= current.treasury then
            nextTreasury = math.max(0, recoveredTreasury)
            changed = true
        end
    end
    candidate = {
        profileID = current.profileID,
        wealth = current.wealth + (profile.wealth - current.wealth) * factor,
        treasury = nextTreasury,
        itemFlows = nextFlows,
        wantedTags = current.wantedTags,
        lastUpdateAt = now,
        categories = {},
    }
    if flowsChanged then changed = true end
    if candidate.wealth ~= current.wealth then changed = true end
    keys = sortedKeys(categories)
    for index = 1, math.min(#keys, Schema.MAX_CATEGORIES) do
        key = keys[index]
        source = current.categories[key] or { supply = 0.5, demand = 0.5 }
        target = Profiles and Profiles.Baseline
            and Profiles.Baseline(current.profileID, key)
            or { supply = 0.5, demand = 0.5 }
        value = {
            supply = clamp(source.supply
                + (target.supply - source.supply) * factor, 0, 1, 0.5),
            demand = clamp(source.demand
                + (target.demand - source.demand) * factor, 0, 1, 0.5),
        }
        if value.supply ~= source.supply or value.demand ~= source.demand
        then changed = true end
        candidate.categories[key] = value
    end
    if now ~= current.lastUpdateAt then changed = true end
    if not changed then return current, false end
    committed, reason = Registry.Commit(id, candidate, current.revision)
    if not committed then return nil, reason end
    return committed, true
end

function Registry.ApplyTradeFlow(settlementID, buyRows, sellRows, options)
    if not authority() then return nil, "server_authority_required" end
    local id = boundedID(settlementID)
    if id == "" then return nil, "settlement_id_required" end
    local current = Registry.Get(id)
    if not current then return nil, "market_not_found" end
    options = type(options) == "table" and options or {}

    local flowMod = rawget(DTCommon, "ItemFlow")
    if not flowMod or type(flowMod.RecordDelta) ~= "function" then
        return current, false
    end
    local gateway = rawget(DTCommon, "MarketSenseGateway")
    local spillover = flowMod.CATEGORY_SPILLOVER or 0.20

    local nextFlows = flowMod.CopyMap(current.itemFlows)
    local nextCats = {}
    for k, v in pairs(current.categories or {}) do
        nextCats[k] = { supply = v.supply, demand = v.demand }
    end

    local changed = false
    local touchedItems = {}

    local function applyRows(rows, op)
        if type(rows) ~= "table" then return end
        for i = 1, #rows do
            local r = rows[i]
            local ft = type(r) == "table" and tostring(r.fullType or "") or ""
            local qty = type(r) == "table" and math.max(0, math.floor(tonumber(r.quantity) or 0)) or 0
            if ft ~= "" and qty > 0 then
                local meta = gateway and type(gateway.GetItemMeta) == "function"
                    and gateway.GetItemMeta(ft)
                    or (gateway and type(gateway.Get) == "function" and gateway.Get(ft) or nil)
                local stockMax = meta and type(meta.stock) == "table" and meta.stock.max or 4
                local updatedFlow, delta = flowMod.RecordDelta(nextFlows, ft, qty, op, stockMax)
                if delta ~= 0 then
                    changed = true
                    touchedItems[ft] = updatedFlow
                    local cat = meta and meta.category or (r.category or nil)
                    if cat and cat ~= "" then
                        local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                        local catShift = delta * spillover * 0.08
                        curCat.supply = clamp(curCat.supply + catShift, 0, 1, 0.5)
                        curCat.demand = clamp(curCat.demand - catShift, 0, 1, 0.5)
                        nextCats[cat] = curCat
                    end
                end
            end
        end
    end

    applyRows(sellRows, "SELL")
    applyRows(buyRows, "BUY")

    if not changed then return current, false, touchedItems end

    local now = tonumber(options.now)
    local candidate = {
        profileID = current.profileID,
        wealth = current.wealth,
        treasury = current.treasury,
        lastUpdateAt = now and clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt) or current.lastUpdateAt,
        categories = nextCats,
        itemFlows = nextFlows,
        wantedTags = current.wantedTags,
    }
    local data = marketData()
    if data and data.markets and data.markets[id] then
        local committed, reason = Registry.Commit(id, candidate, current.revision)
        if not committed then return nil, reason end
        return committed, true, touchedItems
    end
    return nil, "market_not_found"
end

function Registry.List(limit)
    local data, reason = marketData()
    local keys = {}
    local output = {}
    limit = math.floor(tonumber(limit) or MAX_SETTLEMENTS)
    limit = math.max(1, math.min(MAX_SETTLEMENTS, limit))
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
    local count = 0
    local categoryCount = 0
    local categories = {}
    if not data then return nil, reason end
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

return Registry
