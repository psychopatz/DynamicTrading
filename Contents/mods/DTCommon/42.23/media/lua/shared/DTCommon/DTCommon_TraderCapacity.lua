-- Unified, build-agnostic carrying-weight & slot-limit logistics for DynamicTrading.
-- Single source of truth for tier-based trader capacities and usedWeight = store:getWeight().
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderCapacity = DTCommon.TraderCapacity or {}

local Capacity = DTCommon.TraderCapacity

Capacity.VERSION = 1

Capacity.TIERS = {
    scrap = {
        minWeight = 20,
        maxWeight = 35,
        clampMax = 45,
        minSlots = 5,
        maxSlots = 8,
        fillMin = 0.40,
        fillMax = 0.65,
    },
    roaming = {
        minWeight = 65,
        maxWeight = 120,
        clampMax = 160,
        minSlots = 14,
        maxSlots = 22,
        fillMin = 0.50,
        fillMax = 0.75,
    },
    resident = {
        minWeight = 140,
        maxWeight = 850,
        clampMax = 1000,
        minSlots = 16,
        maxSlots = 40,
        fillMin = 0.45,
        fillMax = 0.75,
    },
}

local function hashSeed(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

local function clamp(value, lo, hi)
    value = tonumber(value) or lo
    if value < lo then return lo end
    if value > hi then return hi end
    return value
end

local function resolveArchetype(record, archetypeOverride)
    if type(archetypeOverride) == "table" then return archetypeOverride end
    local reg = rawget(DTCommon, "TraderArchetypes")
    local id = type(archetypeOverride) == "string" and archetypeOverride
        or (type(record) == "table" and (record.sp or (record.ca and record.ca.specialtyID)))
        or nil
    if id and reg and type(reg.Get) == "function" then
        return reg.Get(id)
    end
    return nil
end

local function resolveSeed(record, options)
    if type(options) == "table" and options.seed then
        return tostring(options.seed)
    end
    if type(record) == "table" then
        return tostring(record.id or (record.ca and record.ca.actorID) or record.n or "trader")
    end
    return "trader"
end

function Capacity.ResolveTier(record, archetype, options)
    archetype = resolveArchetype(record, archetype)
    local optRole = type(options) == "table" and options.worldRole or nil
    local recRole = type(record) == "table" and record.ca and record.ca.worldRole or nil
    local role = string.lower(tostring(optRole or recRole or ""))
    if role == "scrap" or (type(archetype) == "table" and archetype.tier == "scrap") then
        return "scrap"
    end
    if role == "resident" or role == "settlement" or role == "depot" then
        return "resident"
    end
    if type(options) == "table" and options.isResident == true then
        return "resident"
    end
    return "roaming"
end

function Capacity.ResolveUsedWeight(store)
    if store and type(store.getWeight) == "function" then
        local ok, weight = pcall(store.getWeight, store)
        if ok and tonumber(weight) ~= nil then
            return math.max(0, tonumber(weight))
        end
    end
    return 0
end

local function resolveWealth(record, options)
    if type(options) == "table" and tonumber(options.wealth) ~= nil then
        return clamp(options.wealth, 0, 1)
    end
    local market = type(options) == "table" and options.market or nil
    if type(market) == "table" and tonumber(market.wealth) ~= nil then
        return clamp(market.wealth, 0, 1)
    end
    local settlementID = (type(options) == "table" and options.settlementID)
        or (type(record) == "table" and record.ca
            and (record.ca.homeSettlementID or record.ca.currentSettlementID))
        or nil
    local mSvc = rawget(DTCommon, "SettlementMarket")
    if settlementID and mSvc and type(mSvc.Get) == "function" then
        local m = mSvc.Get(settlementID)
        if type(m) == "table" and tonumber(m.wealth) ~= nil then
            return clamp(m.wealth, 0, 1)
        end
    end
    local profileID = (type(options) == "table" and options.settlementProfileID)
        or (type(record) == "table" and record.ca and record.ca.settlementProfileID)
        or nil
    local profiles = rawget(DTCommon, "MarketProfiles")
    if profileID and profiles and type(profiles.Get) == "function" then
        local prof = profiles.Get(profileID)
        if type(prof) == "table" and tonumber(prof.wealth) ~= nil then
            return clamp(prof.wealth, 0, 1)
        end
    end
    return 0.5
end

function Capacity.ResolveMaxWeight(record, store, options)
    options = type(options) == "table" and options or {}
    local archetype = resolveArchetype(record, options.archetype or options.specialty)
    local tierName = Capacity.ResolveTier(record, archetype, options)
    local tier = Capacity.TIERS[tierName] or Capacity.TIERS.roaming
    local seed = resolveSeed(record, options)
    local base
    if tierName == "resident" then
        local wealth = resolveWealth(record, options)
        if wealth < 0.35 then
            -- Scrappy/poor camp: compact barter stall (140..280 wt) that grows with the camp
            base = 140 + (wealth / 0.35) * 140
        else
            -- Established post (400..600 wt) -> commercial hub (610..850 wt)
            base = 400 + ((wealth - 0.35) / 0.65) * 450
        end
    else
        local span = math.max(0, tier.maxWeight - tier.minWeight)
        local h = hashSeed(seed .. "|cap|" .. tierName)
        base = tier.minWeight + (span > 0 and (h % (span + 1)) or 0)
    end
    local poolMod = rawget(DTCommon, "CaravanPool")
    local pool = (poolMod and type(poolMod.Resolve) == "function" and type(record) == "table")
        and poolMod.Resolve(record, options) or nil
    local mult = (pool and tonumber(pool.capacityMultiplier))
        or (type(archetype) == "table" and tonumber(archetype.capacityMultiplier)) or 1.0
    if not mult or mult <= 0 then mult = 1.0 end
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    local computed = math.floor(base * mult + 0.5)
    local capCeiling = math.floor(tier.clampMax * math.max(1.0, mult) + 0.5)
    -- For roaming caravans with physically worn bags or multi-member crews,
    -- use the grounded (crewCount * 20 + sum(wornBags)) carry floor in parity
    -- with DTLive_CaravanService_Spec.
    if tierName == "roaming" and wealthMod and type(wealthMod.CarryBreakdown) == "function" then
        local carry = wealthMod.CarryBreakdown(record)
        if type(carry) == "table" and (carry.wornBagWeight > 0 or carry.crewCount > 1) then
            local physicalCarry = math.floor(carry.totalPhysicalWeight * mult + 0.5)
            local grownBase = math.floor((base + carry.wornBagWeight + ((carry.crewCount - 1) * 20)) * mult + 0.5)
            computed = math.max(computed, physicalCarry, grownBase)
            capCeiling = math.max(capCeiling, math.floor((160 + carry.crewCount * 45) * mult + 0.5))
        end
    end
    return clamp(computed, tier.minWeight, capCeiling)
end

function Capacity.ResolveSlotLimit(record, archetype, options)
    options = type(options) == "table" and options or {}
    archetype = resolveArchetype(record, archetype)
    local tierName = Capacity.ResolveTier(record, archetype, options)
    local tier = Capacity.TIERS[tierName] or Capacity.TIERS.roaming
    if tierName == "scrap" then
        local explicit = type(archetype) == "table" and tonumber(archetype.itemCount) or nil
        if explicit then
            return math.floor(clamp(explicit, tier.minSlots, tier.maxSlots))
        end
    end
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    local extra = (wealthMod and type(wealthMod.ExtraSlots) == "function")
        and wealthMod.ExtraSlots(record) or 0
    local cfg = rawget(DTCommon, "Config")
    if tierName == "roaming" and cfg and type(cfg.GetStockItemsPerTrader) == "function" then
        local configured = tonumber(cfg.GetStockItemsPerTrader())
        if configured and configured >= 1 then
            return math.floor(clamp(configured + extra, 6, 48))
        end
    end
    local seed = resolveSeed(record, options)
    local span = math.max(1, tier.maxSlots - tier.minSlots + 1)
    local h = hashSeed(seed .. "|slots|" .. tierName)
    return math.min(48, tier.minSlots + (h % span) + extra)
end

function Capacity.ResolveFillTarget(record, seed, archetype, options)
    archetype = resolveArchetype(record, archetype)
    local tierName = Capacity.ResolveTier(record, archetype, options)
    local tier = Capacity.TIERS[tierName] or Capacity.TIERS.roaming
    local h = hashSeed(tostring(seed or resolveSeed(record, options)) .. "|fill|" .. tierName)
    local frac = (h % 101) / 100
    return tier.fillMin + (tier.fillMax - tier.fillMin) * frac
end

function Capacity.EstimateUnitWeight(fullType, row)
    if type(row) == "table" then
        local rw = tonumber(row.unitWeight or row.weight or row.actualWeight)
        if rw and rw > 0 then return rw end
    end
    local key = tostring(fullType or "")
    if key ~= "" and type(getScriptManager) == "function" then
        local okMgr, mgr = pcall(getScriptManager)
        if okMgr and mgr and type(mgr.FindItem) == "function" then
            local okItem, scriptItem = pcall(mgr.FindItem, mgr, key)
            if okItem and scriptItem and type(scriptItem.getActualWeight) == "function" then
                local okW, w = pcall(scriptItem.getActualWeight, scriptItem)
                if okW and tonumber(w) and tonumber(w) > 0 then
                    return tonumber(w)
                end
            end
        end
    end
    return 0.5
end

return Capacity
