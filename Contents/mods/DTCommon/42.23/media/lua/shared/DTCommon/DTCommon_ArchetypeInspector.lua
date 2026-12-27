-- Shared headless-testable inspector for DynamicTrading trader archetypes.
-- Reuses the exact production pipeline (TraderArchetypes, TraderCapacity,
-- StockGenerator, StockCuration, TraderStock.Price, MarketSenseGateway).
-- Kahlua2-safe Lua 5.1: zero bare table.sort, zero inline sort closures.

DTCommon = DTCommon or {}
DTCommon.ArchetypeInspector = DTCommon.ArchetypeInspector or {}

local Inspector = DTCommon.ArchetypeInspector

local SHELF_ORDER = {
    guaranteed = 1,
    core = 2,
    secondary = 3,
    survival = 4,
    excluded = 5,
}

local function _sortSellables(a, b)
    local oa = SHELF_ORDER[a.pool or ""] or 9
    local ob = SHELF_ORDER[b.pool or ""] or 9
    if oa ~= ob then return oa < ob end
    local na = string.lower(tostring(a.displayName or a.fullType or ""))
    local nb = string.lower(tostring(b.displayName or b.fullType or ""))
    if na ~= nb then return na < nb end
    return tostring(a.fullType or "") < tostring(b.fullType or "")
end

local function safeSort(list, cmp)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, cmp)
        return
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and cmp(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
end

local function gatewayMod()
    return rawget(DTCommon, "MarketSenseGateway")
        or require "DTCommon/DTCommon_MarketSenseGateway"
end

local function archetypesMod()
    return rawget(DTCommon, "TraderArchetypes")
        or require "DTCommon/Registries/TraderArchetypeRegistry"
end

local function capacityMod()
    return rawget(DTCommon, "TraderCapacity")
        or require "DTCommon/DTCommon_TraderCapacity"
end

local function curationMod()
    return rawget(DTCommon, "StockCuration")
        or require "DTCommon/DTCommon_StockCuration"
end

local function generatorMod()
    return rawget(DTCommon, "StockGenerator")
        or require "DTCommon/DTCommon_StockGenerator"
end

local function priceFor(fullType, row)
    local stock = rawget(DTCommon, "TraderStock")
    if stock and type(stock.Price) == "function" then
        local q = stock.Price(fullType)
        if type(q) == "table" and q.ok then
            return true, tonumber(q.intrinsicPrice) or 0, nil
        end
        local reason = type(q) == "table" and q.reason or "price_unavailable"
        return false, nil, reason
    end
    local p = type(row) == "table" and tonumber(row.price) or nil
    if p and p > 0 then return true, p, nil end
    return true, 0, nil
end

local function displayNameFor(fullType, row)
    if type(row) == "table" and row.displayName and row.displayName ~= "" then
        return tostring(row.displayName)
    end
    local gw = gatewayMod()
    if gw and type(gw.GetDisplayName) == "function" then
        local dn = gw.GetDisplayName(fullType)
        if dn and dn ~= "" then return dn end
    end
    return tostring(fullType or "")
end

local function isModded(row)
    if type(row) ~= "table" then return false end
    if row.workshop == true then return true end
    local src = tostring(row.sourceModId or "")
    return src ~= "" and src ~= "Vanilla"
end

function Inspector.ListArchetypes()
    local arch = archetypesMod()
    if not arch or type(arch.List) ~= "function" then return {} end
    return arch.List()
end

local function resolveEffectiveRole(archetype, requestedRole)
    if type(archetype) == "table" and archetype.tier == "scrap" then
        return "scrap"
    end
    local role = string.lower(tostring(requestedRole or "roaming"))
    if role == "resident" or role == "scrap" then return role end
    return "roaming"
end

function Inspector.Roll(archetypeID, options)
    options = type(options) == "table" and options or {}
    local archReg = archetypesMod()
    local archetype = archReg and archReg.Get(archetypeID) or nil
    if not archetype then return nil, "archetype_not_found" end

    local gw = gatewayMod()
    local cap = capacityMod()
    local gen = generatorMod()
    local stockMod = rawget(DTCommon, "TraderStock")
    local worldRole = resolveEffectiveRole(archetype, options.worldRole)
    local wealth = math.max(0, math.min(1, tonumber(options.wealth) or 0.5))
    local seed = tostring(options.seed or ("debug:" .. tostring(archetype.id) .. ":1"))
    local profileID = tostring(options.settlementProfileID or "default")
    local priceScale = (gw and type(gw.GetPriceScaleFactor) == "function")
        and gw.GetPriceScaleFactor() or 1.0
    local maxWeight = cap.ResolveMaxWeight(nil, nil, {
        archetype = archetype,
        worldRole = worldRole,
        wealth = wealth,
        settlementProfileID = profileID,
        seed = seed,
    })
    local slotLimit = cap.ResolveSlotLimit(nil, archetype, {
        worldRole = worldRole,
        wealth = wealth,
        seed = seed,
    })
    local fillTarget = cap.ResolveFillTarget(nil, seed, archetype, {
        worldRole = worldRole,
    })
    local budget = archReg.DeriveBudget(seed, archetype, profileID, {
        worldRole = worldRole,
        priceScale = priceScale,
    })

    local priceFn = (stockMod and type(stockMod.Price) == "function") and stockMod.Price or nil
    local candidates, meta = gen.GenerateCandidates({
        seed = seed,
        archetype = archetype,
        specialty = archetype.id,
        worldRole = worldRole,
        wealth = wealth,
        settlementProfileID = profileID,
        itemCount = slotLimit,
        maxWeight = maxWeight,
        moddedMixPercent = options.moddedMixPercent,
    }, priceFn)

    local items = {}
    local usedWeight = 0
    for i = 1, #(candidates or {}) do
        local c = candidates[i]
        local row = (gw and type(gw.Get) == "function") and gw.Get(c.fullType) or nil
        local unitW = cap.EstimateUnitWeight(c.fullType, row)
        local qty = math.max(1, math.floor(tonumber(c.quantity) or 1))
        local totalW = unitW * qty
        usedWeight = usedWeight + totalW
        local _, unitPrice = priceFor(c.fullType, row)
        items[#items + 1] = {
            fullType = c.fullType,
            displayName = displayNameFor(c.fullType, row),
            category = c.category or (row and row.category) or "",
            shelf = c.shelf or "wildcard",
            quantity = qty,
            unitWeight = unitW,
            totalWeight = totalW,
            unitPrice = unitPrice or 0,
            workshop = c.workshop == true,
            fixture = c.fixture == true,
        }
    end

    return {
        archetypeID = archetype.id,
        label = archetype.label,
        tier = archetype.tier,
        worldRole = worldRole,
        seed = seed,
        wealth = wealth,
        settlementProfileID = profileID,
        priceScale = priceScale,
        budget = budget,
        maxWeight = maxWeight,
        slotLimit = slotLimit,
        fillTarget = fillTarget,
        usedWeight = usedWeight,
        fillPct = maxWeight > 0 and math.floor((usedWeight / maxWeight) * 100 + 0.5) or 0,
        moddedCount = meta and meta.moddedCount or 0,
        moddedTarget = meta and meta.moddedTarget or 0,
        shelves = meta and meta.shelves or {},
        items = items,
        archetype = archetype,
    }
end

function Inspector.ListPossibleSellables(archetypeID, options)
    options = type(options) == "table" and options or {}
    local archReg = archetypesMod()
    local archetype = archReg and archReg.Get(archetypeID) or nil
    if not archetype then return nil, "archetype_not_found" end

    local gw = gatewayMod()
    local cap = capacityMod()
    local cur = curationMod()
    local maxBasePrice = archetype.maxBasePrice and tonumber(archetype.maxBasePrice) or nil
    local sampleLimit = (gw and tonumber(gw.MAX_QUERY_RESULTS)) or 64
    local seed = tostring(options.seed or ("pool:" .. tostring(archetype.id)))

    local results = {}
    local seen = {}

    local function pushCandidate(row, pool, extra)
        if type(row) ~= "table" then return end
        local ft = tostring(row.fullType or "")
        if ft == "" or seen[ft] then return end
        seen[ft] = true
        local okPrice, unitPrice, priceReason = priceFor(ft, row)
        local allowed, curReason = true, nil
        if pool ~= "guaranteed" or (extra and not extra.fullType) then
            allowed, curReason = cur.IsAllowedForStock(row, archetype)
        end
        local excludedReason = nil
        if not okPrice then
            excludedReason = tostring(priceReason or "blacklisted")
        elseif maxBasePrice and unitPrice and unitPrice > maxBasePrice then
            excludedReason = "price_cap"
        elseif not allowed then
            excludedReason = tostring(curReason or "filtered")
        end
        local capLo, capHi = cur.RoleStackCap(row, ft)
        local effectivePool = (excludedReason ~= nil) and "excluded" or pool
        results[#results + 1] = {
            fullType = ft,
            displayName = displayNameFor(ft, row),
            category = row.category or "",
            subcategory = row.subcategory or "",
            pool = effectivePool,
            originPool = pool,
            excludedReason = excludedReason,
            unitPrice = unitPrice or 0,
            unitWeight = cap.EstimateUnitWeight(ft, row),
            capLo = capLo,
            capHi = capHi,
            workshop = isModded(row),
            rarity = row.rarity,
            minQty = extra and extra.minQty or nil,
            maxQty = extra and extra.maxQty or nil,
            chance = extra and extra.chance or nil,
            restock = extra and extra.restock or nil,
        }
    end

    local function sampleAll(filter)
        if not gw or type(gw.Sample) ~= "function" then return {} end
        local req = {}
        for k, v in pairs(filter) do req[k] = v end
        req.limit = req.limit or sampleLimit
        req.includeTags = true
        req.obtainableOnly = true
        local rows = gw.Sample(req)
        return type(rows) == "table" and rows or {}
    end

    -- 1. Guaranteed Stock entries (exact fullType + selector matches; report missing/blacklisted too)
    local guaranteed = archetype.guaranteedStock or {}
    local missingGuaranteed = {}
    for i = 1, #guaranteed do
        local entry = guaranteed[i]
        if entry.fullType then
            local fact = (gw and type(gw.Get) == "function") and gw.Get(entry.fullType) or nil
            if fact then
                pushCandidate(fact, "guaranteed", entry)
            else
                missingGuaranteed[#missingGuaranteed + 1] = {
                    fullType = entry.fullType,
                    displayName = entry.fullType,
                    category = "",
                    pool = "excluded",
                    originPool = "guaranteed",
                    excludedReason = "missing_or_blacklisted",
                    unitPrice = 0,
                    unitWeight = 0,
                    capLo = entry.minQty or 1,
                    capHi = entry.maxQty or 1,
                    minQty = entry.minQty,
                    maxQty = entry.maxQty,
                    chance = entry.chance,
                    restock = entry.restock,
                }
            end
        else
            local rows = sampleAll({
                tag = entry.tag,
                subcategory = entry.subcategory,
                category = entry.category,
                seed = seed .. "|g|" .. i,
                limit = math.min(sampleLimit, 12),
            })
            for j = 1, #rows do
                pushCandidate(rows[j], "guaranteed", entry)
            end
        end
    end

    -- 2. Specialty Core subcategories + tags + categories
    local stockPolicy = archetype.stockPolicy or {}
    local subs = stockPolicy.subcategories or {}
    for i = 1, #subs do
        local rows = sampleAll({ subcategory = subs[i], seed = seed .. "|sub|" .. subs[i] })
        for j = 1, #rows do pushCandidate(rows[j], "core") end
    end
    local coreTags = stockPolicy.tags or {}
    for i = 1, #coreTags do
        local rows = sampleAll({ tag = coreTags[i], seed = seed .. "|tag|" .. coreTags[i] })
        for j = 1, #rows do pushCandidate(rows[j], "core") end
    end
    local cats = stockPolicy.categories or {}
    for i = 1, #cats do
        local rows = sampleAll({ category = cats[i], seed = seed .. "|cat|" .. cats[i] })
        for j = 1, #rows do pushCandidate(rows[j], "core") end
    end

    -- 3. Secondary subcategories + tags + categories
    local secSubs = stockPolicy.secondarySubcategories or {}
    for i = 1, #secSubs do
        local rows = sampleAll({ subcategory = secSubs[i], seed = seed .. "|secsub|" .. secSubs[i] })
        for j = 1, #rows do pushCandidate(rows[j], "secondary") end
    end
    local secTags = stockPolicy.secondaryTags or {}
    for i = 1, #secTags do
        local rows = sampleAll({ tag = secTags[i], seed = seed .. "|sectag|" .. secTags[i] })
        for j = 1, #rows do pushCandidate(rows[j], "secondary") end
    end
    local secCats = stockPolicy.secondaryCategories or {}
    for i = 1, #secCats do
        local rows = sampleAll({ category = secCats[i], seed = seed .. "|sec|" .. secCats[i] })
        for j = 1, #rows do pushCandidate(rows[j], "secondary") end
    end

    -- 4. Universal survival staples
    if archetype.tier ~= "scrap" and stockPolicy.includeSurvivalStaples ~= false then
        local tags = cur.UNIVERSAL_SURVIVAL_TAGS or {}
        for i = 1, #tags do
            local rows = sampleAll({ tag = tags[i], seed = seed .. "|surv|" .. tags[i], limit = 16 })
            for j = 1, #rows do pushCandidate(rows[j], "survival") end
        end
    end

    for i = 1, #missingGuaranteed do
        results[#results + 1] = missingGuaranteed[i]
    end

    safeSort(results, _sortSellables)

    local counts = { guaranteed = 0, core = 0, secondary = 0, survival = 0, excluded = 0 }
    for i = 1, #results do
        local p = results[i].pool
        counts[p] = (counts[p] or 0) + 1
    end

    return {
        archetypeID = archetype.id,
        label = archetype.label,
        counts = counts,
        items = results,
        totalEligible = counts.guaranteed + counts.core + counts.secondary + counts.survival,
    }
end

return Inspector
