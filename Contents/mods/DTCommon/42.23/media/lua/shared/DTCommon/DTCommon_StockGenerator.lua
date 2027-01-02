-- Owner: DTCommon.StockGenerator
-- Responsibility: Quantity scaling, guaranteed stock resolution, catalog sampling primitives, and generator hub.
-- Public API: ComputeQuantity, ResolveGuaranteedStock, GenerateCandidates (via _Shelves).

DTCommon = DTCommon or {}
DTCommon.StockGenerator = DTCommon.StockGenerator or {}

local Generator = DTCommon.StockGenerator
local Config = DTCommon.Config or require "DTCommon/DTCommon_Config"
local MarketGateway = DTCommon.MarketSenseGateway
    or require "DTCommon/DTCommon_MarketSenseGateway"
local Archetypes = DTCommon.TraderArchetypes
    or require "DTCommon/Registries/TraderArchetypeRegistry"
local Curation = DTCommon.StockCuration
    or require "DTCommon/DTCommon_StockCuration"
local Shelves = require "DTCommon/DTCommon_StockGenerator_Shelves"

local ALL_CATEGORIES = Archetypes.ALL_CATEGORIES or {
    "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
    "Clothing", "Container", "Electronics", "Literature", "Building",
    "Resource", "Misc",
}

local DEFAULT_STOCK_LIMIT = 18
local MAX_STOCK_LIMIT = 48
local MAX_STACK_QUANTITY = 15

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
    local specialty = type(spec) == "table" and (spec.archetype or spec.specialty) or nil
    if type(specialty) == "string" and Archetypes and type(Archetypes.Get) == "function" then
        specialty = Archetypes.Get(specialty)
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

local function isModdedRow(row)
    if type(row) ~= "table" then return false end
    if row.workshop == true then return true end
    local src = tostring(row.sourceModId or "")
    return src ~= "" and src ~= "Vanilla"
end

function Generator.ComputeQuantity(fullType, specialty, spec, seed, rowStock, row)
    local range = type(rowStock) == "table" and rowStock or nil
    if (not range or (tonumber(range.max) or 0) <= 0)
        and MarketGateway and type(MarketGateway.GetStockRange) == "function"
    then
        range = MarketGateway.GetStockRange(fullType)
    end
    local capLo, capHi = Curation.RoleStackCap(row, fullType)
    local lo, hi
    if type(range) == "table" and (tonumber(range.max) or 0) > 0 then
        lo = math.max(1, math.floor(tonumber(range.min) or 1))
        hi = math.max(lo, math.floor(tonumber(range.max) or lo))
    elseif specialty and type(specialty.quantityRange) == "table" then
        lo = math.max(1, math.floor(tonumber(specialty.quantityRange[1]) or 1))
        hi = math.max(lo, math.floor(tonumber(specialty.quantityRange[2]) or lo))
    else
        lo, hi = capLo, capHi
    end
    if hi > capHi then hi = capHi end
    if lo > hi then lo = math.min(capLo, hi) end
    local span = math.max(1, hi - lo + 1)
    local base = lo + (hashToken(tostring(seed or "") .. "|qty|" .. tostring(fullType)) % span)
    local specScale = specialty and tonumber(specialty.quantityScale) or 1.0
    local category = type(spec) == "table" and spec._activeCategory or nil
    local supply = categorySupply(spec, category)
    local supplyMult = 0.65 + (supply * 0.70)
    local availMult = type(spec) == "table" and tonumber(spec.availabilityMultiplier) or 1.0
    if not availMult or availMult <= 0 then availMult = 1.0 end
    local scaled = math.floor((base * specScale * supplyMult * availMult) + 0.5)
    return clampInt(scaled, 1, capHi)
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

local function checkPrice(priceCheckFn, fullType, row, maxBasePrice)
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

function Generator.ResolveGuaranteedStock(spec, priceCheckFn)
    spec = type(spec) == "table" and spec or {}
    local specialty = resolveSpecialty(spec)
    local entries = specialty and specialty.guaranteedStock or nil
    if type(entries) ~= "table" or #entries == 0 then return {} end
    local seedStr = tostring(spec.seed or "default")
    local maxBasePrice = specialty and tonumber(specialty.maxBasePrice) or nil
    local restockOnly = spec.restockOnly == true
    local out, seen = {}, {}

    local function pushEntry(row, entry, idx, isExactFullType)
        if type(row) ~= "table" then return false end
        local ft = tostring(row.fullType or "")
        if ft == "" or seen[ft] or isCurrency(ft) then return false end
        if isExactFullType then
            local ts = Curation.CollectTagSet(row)
            if ts["Trade.Unsellable"] == true or ts["Hazard.Broken"] == true then
                return false
            end
        else
            if not Curation.IsAllowedForStock(row, specialty) then return false end
        end
        if not checkPrice(priceCheckFn, ft, row, maxBasePrice) then return false end
        local minQty = math.max(1, math.floor(tonumber(entry.minQty) or 1))
        local maxQty = math.max(minQty, math.floor(tonumber(entry.maxQty) or minQty))
        local span = math.max(1, maxQty - minQty + 1)
        local qty = minQty + (hashToken(seedStr .. "|gqty|" .. ft .. "|" .. idx) % span)
        seen[ft] = true
        out[#out + 1] = {
            fullType = ft,
            quantity = clampInt(qty, 1, MAX_STACK_QUANTITY),
            minQty = minQty,
            maxQty = maxQty,
            workshop = isModdedRow(row),
            fixture = entry.fullType ~= nil,
            category = row.category,
            row = row,
            shelf = "guaranteed",
        }
        return true
    end

    for i = 1, #entries do
        local entry = entries[i]
        if (not restockOnly or entry.restock ~= false) then
            local roll = (hashToken(seedStr .. "|gchance|" .. i) % 1000) / 1000
            if roll <= (tonumber(entry.chance) or 1.0) then
                if entry.fullType then
                    local fact = MarketGateway and type(MarketGateway.Get) == "function"
                        and MarketGateway.Get(entry.fullType) or nil
                    if fact and fact.tradeable ~= false then
                        pushEntry(fact, entry, i, true)
                    end
                else
                    local wantCount = math.max(1, math.floor(tonumber(entry.count) or 1))
                    local added = 0
                    local filter = {
                        tag = entry.tag,
                        subcategory = entry.subcategory,
                        category = entry.category,
                        maxPrice = maxBasePrice,
                        seed = seedStr .. "|gsel|" .. i,
                        includeTags = true,
                    }
                    if entry.preferModded then
                        filter.moddedOnly = true
                        filter.limit = math.max(4, wantCount * 2)
                        local mrows = sampleRows(filter)
                        for j = 1, #mrows do
                            if added >= wantCount then break end
                            if pushEntry(mrows[j], entry, i * 100 + j, false) then added = added + 1 end
                        end
                        filter.moddedOnly = nil
                    end
                    if added < wantCount then
                        filter.limit = math.max(6, (wantCount - added) * 3)
                        local rows = sampleRows(filter)
                        for j = 1, #rows do
                            if added >= wantCount then break end
                            if pushEntry(rows[j], entry, i * 1000 + j, false) then added = added + 1 end
                        end
                    end
                end
            end
        end
    end
    return out
end

Shelves.Attach(Generator, {
    ALL_CATEGORIES = ALL_CATEGORIES,
    MAX_STACK_QUANTITY = MAX_STACK_QUANTITY,
    hashToken = hashToken,
    isCurrency = isCurrency,
    clampInt = clampInt,
    resolveSpecialty = resolveSpecialty,
    targetItemLimit = targetItemLimit,
    resolveWealth = resolveWealth,
    isModdedRow = isModdedRow,
    sampleRows = sampleRows,
    checkPrice = checkPrice,
})

return Generator
