-- Stratified 5-shelf, weight-budgeted stock generator for DynamicTrading.
-- Shelf 0: guaranteedStock | 1: Specialty Core | 2: Secondary | 3: Survival Staples | 4: Wealth-Gated Rares.
-- Kahlua2-safe Lua 5.1.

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
local Capacity = DTCommon.TraderCapacity
    or require "DTCommon/DTCommon_TraderCapacity"
local CommerceGrade = DTCommon.CommerceGrade
    or require "DTCommon/DTCommon_CommerceGrade"
local CaravanWealth = DTCommon.CaravanWealth
    or require "DTCommon/DTCommon_CaravanWealth"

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
    -- Clamp MarketSense weight-bucket range into realistic role-aware stack caps.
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

function Generator.GenerateCandidates(spec, priceCheckFn)
    spec = type(spec) == "table" and spec or {}
    local specialty = resolveSpecialty(spec)
    local limit = targetItemLimit(spec, specialty)
    local seedStr = tostring(spec.seed or "default")
    local wealth = resolveWealth(spec)
    local maxBasePrice = specialty and tonumber(specialty.maxBasePrice) or nil
    local isScrap = specialty ~= nil and specialty.tier == "scrap"
    local maxWeight = tonumber(spec.maxWeight) or nil
    local usedWeight = math.max(0, tonumber(spec.usedWeight) or 0)
    local fillTarget = maxWeight and Capacity.ResolveFillTarget(nil, seedStr, specialty, spec) or nil
    local weightBudget = (maxWeight and maxWeight > 0) and (maxWeight * fillTarget) or nil
    local caravanPool = type(spec.caravanPool) == "table" and spec.caravanPool or nil
    local prosperityBand = spec.prosperityBand
    if not prosperityBand then
        if wealth >= 0.85 then prosperityBand = "opulent"
        elseif wealth >= 0.70 then prosperityBand = "prosperous"
        elseif wealth >= 0.45 then prosperityBand = "established"
        elseif wealth >= 0.25 then prosperityBand = "modest"
        else prosperityBand = "destitute" end
    end
    local primaryRank = math.max(1, math.min(3, math.floor(tonumber(spec.archetypeRank)
        or (caravanPool and caravanPool.maxRank) or 1)))
    local coldStorage = spec.coldStorage == true
    local curOpts = coldStorage and { coldStorage = true } or nil
    local lastRouteProfile = spec.lastRouteProfile
    local secondaryBias = spec.secondaryBias
    local axisFilters = CommerceGrade.BuildAxisFiltersForRank(primaryRank, prosperityBand, {
        allowNoveltyJunk = (caravanPool and caravanPool.stockPolicy and caravanPool.stockPolicy.allowNoveltyJunk)
            or (specialty and specialty.stockPolicy and specialty.stockPolicy.allowNoveltyJunk),
        allowFreshPerishables = coldStorage
            or (caravanPool and caravanPool.stockPolicy and caravanPool.stockPolicy.allowFreshPerishables)
            or (specialty and specialty.stockPolicy and specialty.stockPolicy.allowFreshPerishables),
    })

    local mixPct = 30
    if type(spec.moddedMixPercent) == "number" then
        mixPct = clampInt(spec.moddedMixPercent, 0, 80)
    elseif Config and type(Config.GetModdedItemMixPercent) == "function" then
        mixPct = Config.GetModdedItemMixPercent()
    end
    local moddedTarget = isScrap and 0 or math.floor((limit * mixPct / 100) + 0.5)
    if moddedTarget > limit then moddedTarget = limit end

    local candidates, seen = {}, {}
    local moddedCount = 0
    local plannedWeight = usedWeight
    local shelfCounts = { guaranteed = 0, staples = 0, specialty = 0, rare = 0, wildcard = 0 }

    local function tryAdd(row, shelf, explicitQty, skipCuration, ignoreGradeGate, entryRank)
        if #candidates >= limit or type(row) ~= "table" then return false end
        local fullType = tostring(row.fullType or "")
        if fullType == "" or seen[fullType] or isCurrency(fullType) then return false end
        if not skipCuration and not Curation.IsAllowedForStock(row, specialty, curOpts) then return false end
        if not ignoreGradeGate and shelf ~= "guaranteed" then
            local checkRank = entryRank or primaryRank
            local gradeOk = CommerceGrade.IsAllowedForArchetypeRank(row, checkRank, prosperityBand, shelf)
            if not gradeOk then return false end
        end
        if not checkPrice(priceCheckFn, fullType, row, maxBasePrice) then return false end
        spec._activeCategory = row.category
        local qty = explicitQty or Generator.ComputeQuantity(fullType, specialty, spec, seedStr, row.stock, row)
        spec._activeCategory = nil
        qty = clampInt(qty, 1, MAX_STACK_QUANTITY)
        if weightBudget then
            local unitW = Capacity.EstimateUnitWeight(fullType, row)
            local remainW = weightBudget - plannedWeight
            if shelf ~= "guaranteed" and remainW < unitW * 0.5 then
                return false
            end
            if unitW > 0 and remainW > 0 then
                local maxFit = math.floor(remainW / unitW)
                if maxFit < 1 then
                    if shelf == "guaranteed" and (maxWeight - plannedWeight) >= unitW then
                        maxFit = 1
                    else
                        return false
                    end
                end
                if qty > maxFit then qty = maxFit end
            end
            plannedWeight = plannedWeight + (unitW * qty)
        end
        seen[fullType] = true
        local modded = isModdedRow(row)
        if modded then moddedCount = moddedCount + 1 end
        candidates[#candidates + 1] = {
            fullType = fullType,
            quantity = qty,
            workshop = modded,
            fixture = row.fixture == true,
            category = row.category,
            shelf = shelf,
        }
        shelfCounts[shelf] = (shelfCounts[shelf] or 0) + 1
        return true
    end

    local function addFromShelf(shelf, quota, filterBase, preferModded, entryRank, entryAxes)
        if quota <= 0 or #candidates >= limit then return end
        local added = 0
        local axes = entryAxes or axisFilters
        local function applyAxes(dst)
            if type(axes) == "table" and shelf ~= "guaranteed" and shelf ~= "rare" then
                if dst.maxTier == nil and axes.maxTier ~= nil then dst.maxTier = axes.maxTier end
                if dst.craft == nil and axes.craft ~= nil then dst.craft = axes.craft end
                if dst.rarity == nil and axes.rarity ~= nil then dst.rarity = axes.rarity end
                if dst.excludeTags == nil and axes.excludeTags ~= nil then dst.excludeTags = axes.excludeTags end
            end
        end
        if preferModded and moddedCount < moddedTarget then
            local mf = {}
            for k, v in pairs(filterBase) do mf[k] = v end
            applyAxes(mf)
            mf.moddedOnly = true
            mf.includeTags = true
            mf.limit = math.max(quota * 2, 4)
            local mrows = sampleRows(mf)
            for i = 1, #mrows do
                if added >= quota or moddedCount >= moddedTarget or #candidates >= limit then break end
                if tryAdd(mrows[i], shelf, nil, nil, nil, entryRank) then added = added + 1 end
            end
        end
        if added < quota and #candidates < limit then
            local f = {}
            for k, v in pairs(filterBase) do f[k] = v end
            applyAxes(f)
            f.includeTags = true
            f.limit = math.max((quota - added) * 3, 6)
            local rows = sampleRows(f)
            for i = 1, #rows do
                if added >= quota or #candidates >= limit then break end
                if tryAdd(rows[i], shelf, nil, nil, nil, entryRank) then added = added + 1 end
            end
            -- Graceful fallback without craft/rarity narrowing if filtered query was sparse
            if added == 0 and type(axes) == "table" and (axes.craft ~= nil or axes.rarity ~= nil) then
                local fb = {}
                for k, v in pairs(filterBase) do fb[k] = v end
                fb.includeTags = true
                fb.limit = math.max(quota * 3, 6)
                local fbRows = sampleRows(fb)
                for i = 1, #fbRows do
                    if added >= quota or #candidates >= limit then break end
                    if tryAdd(fbRows[i], shelf, nil, nil, nil, entryRank) then added = added + 1 end
                end
            end
        end
    end

    -- Unseeded mode (keep query count strictly <= 3)
    if not spec.seed and not specialty then
        local defaults = type(spec.defaults) == "table" and spec.defaults or {}
        for i = 1, #defaults do
            if #candidates >= limit then break end
            local def = defaults[i]
            if type(def) == "table" and def.fullType then
                tryAdd({ fullType = def.fullType, fixture = true }, "staples", def.quantity or 1, true)
            end
        end
        if #candidates < limit and moddedTarget > 0 then
            local mrows = sampleRows({ moddedOnly = true, seed = "unseeded-modded", limit = math.max(1, moddedTarget), includeTags = true })
            for i = 1, #mrows do
                if #candidates >= limit or moddedCount >= moddedTarget then break end
                tryAdd(mrows[i], "specialty", 1, false, true)
            end
        end
        if #candidates < limit then
            local rows = sampleRows({ seed = "unseeded-fill", limit = limit, includeTags = true })
            for i = 1, #rows do
                if #candidates >= limit then break end
                tryAdd(rows[i], "wildcard", 1, false, true)
            end
        end
        return candidates, {
            limit = limit, moddedCount = moddedCount, moddedTarget = moddedTarget,
            wealth = wealth, shelves = shelfCounts, plannedWeight = plannedWeight, weightBudget = weightBudget,
        }
    end

    -- Shelf 0: Guaranteed Archetype Staples
    local guaranteed = Generator.ResolveGuaranteedStock(spec, priceCheckFn)
    for i = 1, #guaranteed do
        if #candidates >= limit then break end
        local g = guaranteed[i]
        tryAdd(g.row or { fullType = g.fullType, category = g.category, fixture = g.fixture }, "guaranteed", g.quantity, true)
    end

    local stockPolicy = specialty and specialty.stockPolicy or nil
    local specCats = (specialty and specialty.categories) or {}
    local specSubs = (specialty and specialty.subcategories) or {}
    local specTags = (stockPolicy and stockPolicy.tags) or {}
    if #specCats == 0 and #specSubs == 0 and #specTags == 0 then
        specCats = ALL_CATEGORIES
    end
    local secondaryCats = (stockPolicy and stockPolicy.secondaryCategories) or {}
    local secondarySubs = (stockPolicy and stockPolicy.secondarySubcategories) or {}
    local secondaryTags = (stockPolicy and stockPolicy.secondaryTags) or {}
    local hasSecondary = (#secondaryCats > 0 or #secondarySubs > 0 or #secondaryTags > 0)
    local includeSurvival = (not isScrap) and (not stockPolicy or stockPolicy.includeSurvivalStaples ~= false)

    local remainingSlots = math.max(0, limit - #candidates)
    local rareQuota = (not isScrap and wealth >= 0.45) and clampInt(math.floor(remainingSlots * 0.15), 0, 2) or 0
    local survivalQuota = includeSurvival and clampInt(math.floor(remainingSlots * 0.18 + 0.5), 1, math.max(1, remainingSlots - rareQuota - 1)) or 0
    local secondaryQuota = hasSecondary and clampInt(math.floor(remainingSlots * 0.20 + 0.5), 0, math.max(0, remainingSlots - rareQuota - survivalQuota)) or 0
    local coreQuota = math.max(0, remainingSlots - rareQuota - survivalQuota - secondaryQuota)

    -- Shelf 1: Composite multi-archetype Specialty Core (weighted by CaravanPool shares)
    if caravanPool and type(caravanPool.ordered) == "table" and #caravanPool.ordered > 1 and coreQuota > 0 then
        for oi = 1, #caravanPool.ordered do
            if shelfCounts.specialty >= coreQuota or #candidates >= limit then break end
            local member = caravanPool.ordered[oi]
            local mDef = member.def
            if type(mDef) == "table" then
                local mQuota = math.max(1, math.floor(coreQuota * (tonumber(member.share) or 0.25) + 0.5))
                local mAxes = CommerceGrade.BuildAxisFiltersForRank(member.rank, prosperityBand, {
                    allowNoveltyJunk = mDef.stockPolicy and mDef.stockPolicy.allowNoveltyJunk,
                    allowFreshPerishables = coldStorage or (mDef.stockPolicy and mDef.stockPolicy.allowFreshPerishables),
                })
                local mSubs = mDef.subcategories or {}
                local mCats = mDef.categories or {}
                local mTags = (mDef.stockPolicy and mDef.stockPolicy.tags) or {}
                local beforeSpec = shelfCounts.specialty
                for si = 1, #mSubs do
                    if (shelfCounts.specialty - beforeSpec) >= mQuota or #candidates >= limit then break end
                    addFromShelf("specialty", 1, { subcategory = mSubs[si], maxPrice = maxBasePrice, seed = seedStr .. "|psub|" .. member.id .. "|" .. mSubs[si] }, true, member.rank, mAxes)
                end
                for ti = 1, #mTags do
                    if (shelfCounts.specialty - beforeSpec) >= mQuota or #candidates >= limit then break end
                    addFromShelf("specialty", 1, { tag = mTags[ti], maxPrice = maxBasePrice, seed = seedStr .. "|ptag|" .. member.id .. "|" .. mTags[ti] }, true, member.rank, mAxes)
                end
                for ci = 1, math.min(#mCats, 2) do
                    if (shelfCounts.specialty - beforeSpec) >= mQuota or #candidates >= limit then break end
                    local cat = mCats[ci]
                    addFromShelf("specialty", math.max(1, mQuota - (shelfCounts.specialty - beforeSpec)), {
                        category = cat, maxPrice = maxBasePrice, seed = seedStr .. "|pcat|" .. member.id .. "|" .. cat,
                    }, true, member.rank, mAxes)
                end
            end
        end
    end

    local coreSubQuota = (#specCats == 0) and math.max(1, math.ceil(coreQuota / math.max(1, #specSubs + #specTags))) or 1
    for i = 1, #specSubs do
        if shelfCounts.specialty >= coreQuota or #candidates >= limit then break end
        addFromShelf("specialty", coreSubQuota, { subcategory = specSubs[i], maxPrice = maxBasePrice, seed = seedStr .. "|sub|" .. specSubs[i] }, true)
    end
    for i = 1, #specTags do
        if shelfCounts.specialty >= coreQuota or #candidates >= limit then break end
        addFromShelf("specialty", coreSubQuota, { tag = specTags[i], maxPrice = maxBasePrice, seed = seedStr .. "|tag|" .. specTags[i] }, true)
    end
    local catCount = math.min(#specCats, 2)
    for i = 1, catCount do
        if shelfCounts.specialty >= coreQuota or #candidates >= limit then break end
        local cat = specCats[((hashToken(seedStr .. "|sc|" .. i) % #specCats) + 1)]
        local need = coreQuota - shelfCounts.specialty
        addFromShelf("specialty", math.max(1, math.ceil(need / (catCount - i + 1))), {
            category = cat, maxPrice = maxBasePrice, seed = seedStr .. "|spec|" .. cat .. "|" .. i,
        }, true)
    end

    -- Shelf 2: Specialty Secondary (~20%)
    local secTotal = math.max(1, #secondarySubs + #secondaryTags + #secondaryCats)
    local secStep = math.max(1, math.ceil(secondaryQuota / secTotal))
    for i = 1, #secondarySubs do
        if shelfCounts.specialty >= (coreQuota + secondaryQuota) or #candidates >= limit then break end
        addFromShelf("specialty", secStep, {
            subcategory = secondarySubs[i], maxPrice = maxBasePrice, seed = seedStr .. "|secsub|" .. secondarySubs[i],
        }, true)
    end
    for i = 1, #secondaryTags do
        if shelfCounts.specialty >= (coreQuota + secondaryQuota) or #candidates >= limit then break end
        addFromShelf("specialty", secStep, {
            tag = secondaryTags[i], maxPrice = maxBasePrice, seed = seedStr .. "|sectag|" .. secondaryTags[i],
        }, true)
    end
    for i = 1, #secondaryCats do
        if shelfCounts.specialty >= (coreQuota + secondaryQuota) or #candidates >= limit then break end
        local cat = secondaryCats[i]
        addFromShelf("specialty", secStep, {
            category = cat, maxPrice = maxBasePrice, seed = seedStr .. "|sec|" .. cat,
        }, true)
    end

    -- Shelf 2b: Regional route drift & learned secondary corner (1-2 slots when active)
    if not isScrap and #candidates < limit then
        if secondaryBias and tostring(secondaryBias) ~= "" then
            addFromShelf("specialty", 1, {
                category = tostring(secondaryBias), maxPrice = maxBasePrice, seed = seedStr .. "|bias|" .. tostring(secondaryBias),
            }, false)
        end
        if lastRouteProfile and tostring(lastRouteProfile) ~= "" then
            local regCats = CaravanWealth.PROFILE_REGIONAL_CATEGORIES[tostring(lastRouteProfile)]
            if type(regCats) == "table" and #regCats > 0 then
                local rCat = regCats[(hashToken(seedStr .. "|route") % #regCats) + 1]
                addFromShelf("specialty", 1, {
                    category = rCat, maxPrice = maxBasePrice, seed = seedStr .. "|route|" .. rCat,
                }, false)
            end
        end
    end

    -- Shelf 3: Universal Survival Staples (never novelty clutter)
    if survivalQuota > 0 and #candidates < limit then
        local tags = Curation.UNIVERSAL_SURVIVAL_TAGS
        local startIdx = (hashToken(seedStr .. "|surv") % #tags) + 1
        for i = 0, #tags - 1 do
            if shelfCounts.staples >= survivalQuota or #candidates >= limit then break end
            local tag = tags[((startIdx + i - 1) % #tags) + 1]
            addFromShelf("staples", 1, { tag = tag, maxPrice = maxBasePrice, seed = seedStr .. "|surv|" .. tag }, true)
        end
    end

    -- Shelf 4: Organic Rank-gated & Prosperity-gated Rare / UltraRare Finds
    local effectiveRareQuota = rareQuota
    if not isScrap then
        if primaryRank >= 3 then
            effectiveRareQuota = math.max(effectiveRareQuota, 2)
        elseif primaryRank == 2 and (prosperityBand == "prosperous" or prosperityBand == "opulent") then
            effectiveRareQuota = math.max(effectiveRareQuota, 2)
        elseif primaryRank == 2 then
            effectiveRareQuota = math.max(effectiveRareQuota, 1)
        elseif prosperityBand == "destitute" or prosperityBand == "modest" then
            effectiveRareQuota = 0
        end
    end
    if effectiveRareQuota > 0 and #candidates < limit then
        local wantUltra = (primaryRank >= 3)
            or (primaryRank == 2 and prosperityBand == "opulent")
            or (wealth >= 0.85)
        local rarity = wantUltra and "UltraRare" or "Rare"
        local rareFilter = { rarity = rarity, seed = seedStr .. "|rare" }
        if #specCats > 0 then
            local rareCat = specCats[(hashToken(seedStr .. "|rarecat") % #specCats) + 1]
            rareFilter.category = rareCat
            rareFilter.seed = seedStr .. "|rare|" .. rareCat
        elseif #specSubs > 0 then
            local rareSub = specSubs[(hashToken(seedStr .. "|raresub") % #specSubs) + 1]
            rareFilter.subcategory = rareSub
            rareFilter.seed = seedStr .. "|rare|" .. rareSub
        elseif #specTags > 0 then
            local rareTag = specTags[(hashToken(seedStr .. "|raretag") % #specTags) + 1]
            rareFilter.tag = rareTag
            rareFilter.seed = seedStr .. "|rare|" .. rareTag
        end
        addFromShelf("rare", effectiveRareQuota, rareFilter, true)
        if shelfCounts.rare < effectiveRareQuota and rarity == "UltraRare" then
            local fbFilter = {
                category = rareFilter.category, subcategory = rareFilter.subcategory, tag = rareFilter.tag,
                rarity = "Rare", seed = rareFilter.seed .. "|fb",
            }
            addFromShelf("rare", effectiveRareQuota - shelfCounts.rare, fbFilter, true)
        end
    end

    -- Modded quota fill (within curation filters)
    if not isScrap and moddedCount < moddedTarget and #candidates < limit then
        local extraMod = sampleRows({
            moddedOnly = true, maxPrice = maxBasePrice,
            seed = seedStr .. "|modquota", limit = (moddedTarget - moddedCount) * 3, includeTags = true,
        })
        for i = 1, #extraMod do
            if moddedCount >= moddedTarget or #candidates >= limit then break end
            tryAdd(extraMod[i], "wildcard")
        end
    end

    -- Final curated fill across archetype categories first, then general obtainable catalog
    local skipGeneral = isScrap and #candidates >= 2
    if #candidates < limit and not skipGeneral then
        local fill = sampleRows({
            maxPrice = maxBasePrice, seed = seedStr .. "|fill",
            limit = (limit - #candidates) * 3, includeTags = true,
        })
        for i = 1, #fill do
            if #candidates >= limit then break end
            tryAdd(fill[i], "wildcard")
        end
    end

    return candidates, {
        limit = limit, moddedCount = moddedCount, moddedTarget = moddedTarget,
        wealth = wealth, shelves = shelfCounts, plannedWeight = plannedWeight, weightBudget = weightBudget,
    }
end

return Generator
