-- Stratified 4-shelf stock generator for DynamicTrading.
-- Samples across MarketSense's full obtainable catalog (vanilla + modded)
-- with wealth-gated rare finds, modded mix quotas, and GetStockRange scaling.

DTCommon = DTCommon or {}
DTCommon.StockGenerator = DTCommon.StockGenerator or {}

local Generator = DTCommon.StockGenerator
local Config = DTCommon.Config or require "DTCommon/DTCommon_Config"
local MarketGateway = DTCommon.MarketSenseGateway
    or require "DTCommon/DTCommon_MarketSenseGateway"
local Specialties = DTCommon.TraderSpecialties
    or require "DTCommon/DTCommon_TraderSpecialties"

local ALL_CATEGORIES = Specialties.ALL_CATEGORIES or {
    "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
    "Clothing", "Container", "Electronics", "Literature", "Building",
    "Resource", "Misc",
}

local DEFAULT_STOCK_LIMIT = 10
local MAX_STOCK_LIMIT = 24
local MAX_STACK_QUANTITY = 100

local function hashToken(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

local function isCurrency(fullType)
    return tostring(fullType or "") == tostring(DTCommon.MONEY_FULL_TYPE or "Base.Money")
        or tostring(fullType or "") == "Base.MoneyBundle"
end

local function clampInt(val, lo, hi)
    val = math.floor(tonumber(val) or lo)
    if val < lo then return lo end
    if val > hi then return hi end
    return val
end

local function resolveSpecialty(spec)
    local specialty = type(spec) == "table" and spec.specialty or nil
    if type(specialty) == "string" and Specialties and type(Specialties.Get) == "function" then
        specialty = Specialties.Get(specialty)
    end
    return type(specialty) == "table" and specialty or nil
end

local function targetItemLimit(spec, specialty)
    local requested = type(spec) == "table" and tonumber(spec.itemCount) or nil
    if requested and requested >= 1 then
        return clampInt(requested, 1, MAX_STOCK_LIMIT)
    end
    if specialty and tonumber(specialty.itemCount) and tonumber(specialty.itemCount) >= 1 then
        return clampInt(specialty.itemCount, 1, MAX_STOCK_LIMIT)
    end
    if Config and type(Config.GetStockItemsPerTrader) == "function" then
        return clampInt(Config.GetStockItemsPerTrader(), 1, MAX_STOCK_LIMIT)
    end
    return DEFAULT_STOCK_LIMIT
end

local function resolveWealth(spec)
    if type(spec) == "table" and tonumber(spec.wealth) then
        return math.max(0, math.min(1, tonumber(spec.wealth)))
    end
    local market = type(spec) == "table" and spec.market or nil
    if type(market) == "table" and tonumber(market.wealth) then
        return math.max(0, math.min(1, tonumber(market.wealth)))
    end
    local profileID = type(spec) == "table" and spec.settlementProfileID or nil
    if profileID and DTCommon.MarketProfiles and type(DTCommon.MarketProfiles.Get) == "function" then
        local prof = DTCommon.MarketProfiles.Get(profileID)
        if type(prof) == "table" and tonumber(prof.wealth) then
            return math.max(0, math.min(1, tonumber(prof.wealth)))
        end
    end
    return 0.5
end

local function categorySupply(spec, category)
    local market = type(spec) == "table" and spec.market or nil
    local cats = type(market) == "table" and market.categories or nil
    local state = type(cats) == "table" and category and cats[category] or nil
    if type(state) == "table" and tonumber(state.supply) then
        return math.max(0, math.min(1, tonumber(state.supply)))
    end
    return 0.5
end

function Generator.ComputeQuantity(fullType, specialty, spec, seed, rowStock)
    local range = type(rowStock) == "table" and rowStock or nil
    if (not range or (tonumber(range.max) or 0) <= 0)
        and MarketGateway and type(MarketGateway.GetStockRange) == "function"
    then
        range = MarketGateway.GetStockRange(fullType)
    end
    local lo, hi
    if type(range) == "table" and (tonumber(range.max) or 0) > 0 then
        lo = math.max(1, math.floor(tonumber(range.min) or 1))
        hi = math.max(lo, math.floor(tonumber(range.max) or lo))
    elseif specialty and type(specialty.quantityRange) == "table" then
        lo = math.max(1, math.floor(tonumber(specialty.quantityRange[1]) or 1))
        hi = math.max(lo, math.floor(tonumber(specialty.quantityRange[2]) or lo))
    else
        lo, hi = 1, 4
    end
    local span = math.max(1, hi - lo + 1)
    local base = lo + (hashToken(tostring(seed or "") .. "|qty|" .. tostring(fullType)) % span)
    local specScale = specialty and tonumber(specialty.quantityScale) or 1.0
    local category = type(spec) == "table" and spec._activeCategory or nil
    local supply = categorySupply(spec, category)
    local supplyMult = 0.65 + (supply * 0.70)
    local availMult = type(spec) == "table" and tonumber(spec.availabilityMultiplier) or 1.0
    if not availMult or availMult <= 0 then availMult = 1.0 end
    local scaled = math.floor((base * specScale * supplyMult * availMult) + 0.5)
    return clampInt(scaled, 1, MAX_STACK_QUANTITY)
end

local function isModdedRow(row)
    if type(row) ~= "table" then return false end
    if row.workshop == true then return true end
    local src = tostring(row.sourceModId or "")
    return src ~= "" and src ~= "Vanilla"
end

function Generator.GenerateCandidates(spec, priceCheckFn)
    spec = type(spec) == "table" and spec or {}
    local specialty = resolveSpecialty(spec)
    local limit = targetItemLimit(spec, specialty)
    local seedStr = tostring(spec.seed or "default")
    local wealth = resolveWealth(spec)
    local maxBasePrice = specialty and tonumber(specialty.maxBasePrice) or nil
    local isScrap = specialty ~= nil and specialty.tier == "scrap"

    local mixPct = 30
    if type(spec.moddedMixPercent) == "number" then
        mixPct = clampInt(spec.moddedMixPercent, 0, 80)
    elseif Config and type(Config.GetModdedItemMixPercent) == "function" then
        mixPct = Config.GetModdedItemMixPercent()
    end
    local moddedTarget = isScrap and 0 or math.floor((limit * mixPct / 100) + 0.5)
    if moddedTarget > limit then moddedTarget = limit end

    local candidates = {}
    local seen = {}
    local moddedCount = 0
    local shelfCounts = { staples = 0, specialty = 0, rare = 0, wildcard = 0 }

    local function canPrice(fullType, row)
        if type(priceCheckFn) == "function" then
            local q = priceCheckFn(fullType)
            if type(q) ~= "table" or not q.ok then return false, nil end
            local intrinsic = tonumber(q.intrinsicPrice)
            if maxBasePrice and intrinsic and intrinsic > maxBasePrice then
                return false, nil
            end
            return true, intrinsic
        end
        local price = type(row) == "table" and tonumber(row.price) or nil
        if maxBasePrice and price and price > maxBasePrice then
            return false, nil
        end
        return true, price
    end

    local function tryAdd(row, shelf, explicitQty)
        if #candidates >= limit or type(row) ~= "table" then return false end
        local fullType = tostring(row.fullType or "")
        if fullType == "" or seen[fullType] or isCurrency(fullType) then return false end
        local ok = canPrice(fullType, row)
        if not ok then return false end
        seen[fullType] = true
        local modded = isModdedRow(row)
        if modded then moddedCount = moddedCount + 1 end
        spec._activeCategory = row.category
        local qty = explicitQty or Generator.ComputeQuantity(fullType, specialty, spec, seedStr, row.stock)
        spec._activeCategory = nil
        candidates[#candidates + 1] = {
            fullType = fullType,
            quantity = clampInt(qty, 1, MAX_STACK_QUANTITY),
            workshop = modded,
            fixture = row.fixture == true,
            category = row.category,
            shelf = shelf,
        }
        shelfCounts[shelf] = (shelfCounts[shelf] or 0) + 1
        return true
    end

    local function sampleRows(filter)
        if MarketGateway and type(MarketGateway.Sample) == "function" then
            local rows = MarketGateway.Sample(filter)
            if type(rows) == "table" then return rows end
        end
        if MarketGateway and type(MarketGateway.GetCandidates) == "function" and filter.category then
            local fts = MarketGateway.GetCandidates(filter.category, { limit = filter.limit or 16 })
            local out = {}
            for i = 1, #(fts or {}) do
                out[#out + 1] = { fullType = fts[i], category = filter.category }
            end
            return out
        end
        return {}
    end

    local function addFromShelf(shelf, quota, filterBase, preferModded)
        if quota <= 0 or #candidates >= limit then return end
        local added = 0
        if preferModded and moddedCount < moddedTarget then
            local mf = {}
            for k, v in pairs(filterBase) do mf[k] = v end
            mf.moddedOnly = true
            mf.limit = math.max(quota * 2, 4)
            local mrows = sampleRows(mf)
            for i = 1, #mrows do
                if added >= quota or moddedCount >= moddedTarget or #candidates >= limit then break end
                if tryAdd(mrows[i], shelf) then added = added + 1 end
            end
        end
        if added < quota and #candidates < limit then
            local f = {}
            for k, v in pairs(filterBase) do f[k] = v end
            f.limit = math.max((quota - added) * 3, 6)
            local rows = sampleRows(f)
            for i = 1, #rows do
                if added >= quota or #candidates >= limit then break end
                if tryAdd(rows[i], shelf) then added = added + 1 end
            end
        end
    end

    -- Unseeded fixture-only mode (no seed and no specialty): keep query count
    -- strictly <= 3 while still sampling modded items from the full catalog.
    if not spec.seed and not specialty then
        local defaults = type(spec.defaults) == "table" and spec.defaults or (DTCommon.DEFAULT_STOCK or {})
        for i = 1, #defaults do
            if #candidates >= limit then break end
            local def = defaults[i]
            if type(def) == "table" and def.fullType then
                tryAdd({ fullType = def.fullType, fixture = true }, "staples", def.quantity or 1)
            end
        end
        if #candidates < limit and moddedTarget > 0 then
            local mrows = sampleRows({
                moddedOnly = true,
                seed = "unseeded-modded",
                limit = math.max(1, moddedTarget),
            })
            for i = 1, #mrows do
                if #candidates >= limit or moddedCount >= moddedTarget then break end
                tryAdd(mrows[i], "specialty", 1)
            end
        end
        if #candidates < limit then
            local rows = sampleRows({
                seed = "unseeded-fill",
                limit = limit,
            })
            for i = 1, #rows do
                if #candidates >= limit then break end
                tryAdd(rows[i], "wildcard", 1)
            end
        end
        return candidates, {
            limit = limit,
            moddedCount = moddedCount,
            moddedTarget = moddedTarget,
            wealth = wealth,
            shelves = shelfCounts,
        }
    end

    local specCats = (specialty and specialty.categories and #specialty.categories > 0)
        and specialty.categories or ALL_CATEGORIES
    local specSubs = (specialty and specialty.subcategories) or {}

    -- Shelf budgets (40% staples, 35% specialty, 10-15% wealth-gated rare, 10-15% wildcard)
    local rareQuota = (not isScrap and wealth >= 0.45) and clampInt(math.floor(limit * 0.15), 0, 2) or 0
    local wildcardQuota = isScrap and 0 or clampInt(math.floor(limit * 0.15 + 0.5), 1, math.max(1, limit - rareQuota - 2))
    local remaining = math.max(0, limit - rareQuota - wildcardQuota)
    local stapleQuota = math.max(1, math.floor(remaining * 0.53 + 0.5))
    local specialtyQuota = math.max(0, remaining - stapleQuota)

    -- 1. Core Staples: draw from primary specialty categories (common/uncommon focus)
    local stapleCatCount = math.min(#specCats, 2)
    for i = 1, stapleCatCount do
        if shelfCounts.staples >= stapleQuota then break end
        local cat = specCats[((hashToken(seedStr .. "|sc|" .. i) % #specCats) + 1)]
        local need = stapleQuota - shelfCounts.staples
        addFromShelf("staples", math.max(1, math.ceil(need / (stapleCatCount - i + 1))), {
            category = cat,
            maxPrice = maxBasePrice,
            seed = seedStr .. "|staple|" .. cat .. "|" .. i,
        }, true)
    end

    -- 2. Specialty Goods: subcategories first, then remaining specialty categories
    for i = 1, #specSubs do
        if shelfCounts.specialty >= specialtyQuota then break end
        addFromShelf("specialty", 1, {
            subcategory = specSubs[i],
            maxPrice = maxBasePrice,
            seed = seedStr .. "|sub|" .. specSubs[i],
        }, true)
    end
    for i = 1, #specCats do
        if shelfCounts.specialty >= specialtyQuota then break end
        local cat = specCats[i]
        addFromShelf("specialty", specialtyQuota - shelfCounts.specialty, {
            category = cat,
            maxPrice = maxBasePrice,
            seed = seedStr .. "|spec|" .. cat,
        }, true)
    end

    -- 3. Wealth-gated Rare / Featured Finds
    if rareQuota > 0 then
        local rarity = wealth >= 0.70 and "UltraRare" or "Rare"
        local rareCat = specCats[(hashToken(seedStr .. "|rarecat") % #specCats) + 1]
        addFromShelf("rare", rareQuota, {
            category = rareCat,
            rarity = rarity,
            seed = seedStr .. "|rare|" .. rareCat,
        }, true)
        if shelfCounts.rare < rareQuota and rarity == "UltraRare" then
            addFromShelf("rare", rareQuota - shelfCounts.rare, {
                category = rareCat,
                rarity = "Rare",
                seed = seedStr .. "|rarefb|" .. rareCat,
            }, true)
        end
    end

    -- 4. Local Flavor / Wildcard across all 13 root categories
    if wildcardQuota > 0 then
        local attempts = math.min(#ALL_CATEGORIES, wildcardQuota + 3)
        local startIdx = (hashToken(seedStr .. "|wild") % #ALL_CATEGORIES) + 1
        for i = 0, attempts - 1 do
            if shelfCounts.wildcard >= wildcardQuota or #candidates >= limit then break end
            local cat = ALL_CATEGORIES[((startIdx + i - 1) % #ALL_CATEGORIES) + 1]
            addFromShelf("wildcard", 1, {
                category = cat,
                maxPrice = maxBasePrice,
                seed = seedStr .. "|wild|" .. cat,
            }, true)
        end
    end

    -- Fill remaining modded quota if still short and allowed
    if not isScrap and moddedCount < moddedTarget and #candidates < limit then
        local extraMod = sampleRows({
            moddedOnly = true,
            maxPrice = maxBasePrice,
            seed = seedStr .. "|modquota",
            limit = (moddedTarget - moddedCount) * 3,
        })
        for i = 1, #extraMod do
            if moddedCount >= moddedTarget or #candidates >= limit then break end
            tryAdd(extraMod[i], "wildcard")
        end
    end

    -- Final fill across obtainable catalog (skip for scrap once >= 2 cheap items found)
    local skipGeneral = isScrap and #candidates >= 2
    if #candidates < limit and not skipGeneral then
        local fill = sampleRows({
            maxPrice = maxBasePrice,
            seed = seedStr .. "|fill",
            limit = (limit - #candidates) * 3,
        })
        for i = 1, #fill do
            if #candidates >= limit then break end
            tryAdd(fill[i], "wildcard")
        end
    end

    -- Optional fixture defaults only when catalog yielded zero items
    if #candidates == 0 and DTCommon.DEFAULT_STOCK then
        for _, def in ipairs(DTCommon.DEFAULT_STOCK) do
            if #candidates >= limit then break end
            if type(def) == "table" and def.fullType then
                tryAdd({ fullType = def.fullType, fixture = true }, "staples", def.quantity)
            end
        end
    end

    return candidates, {
        limit = limit,
        moddedCount = moddedCount,
        moddedTarget = moddedTarget,
        wealth = wealth,
        shelves = shelfCounts,
    }
end

return Generator
