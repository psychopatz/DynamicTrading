-- Canonical, build-agnostic self-registering trader archetype registry (common/).
-- Single source of truth for trader identity, guaranteedStock, stockPolicy,
-- buyPolicy, occupationHints, fluidReserves, and visual appearance.
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.TraderArchetypes = DTCommon.TraderArchetypes or {}

local Archetypes = DTCommon.TraderArchetypes

Archetypes.ALL_CATEGORIES = {
    "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
    "Clothing", "Container", "Electronics", "Literature", "Building",
    "Resource", "Misc",
}

local registry = {}
local orderedIDs = {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function safeSortStrings(list)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, _sortAsc)
        return
    end
    for i = 2, #list do
        local key = list[i]
        local j = i - 1
        while j >= 1 and _sortAsc(key, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = key
    end
end

local function hashSeed(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

local function copyStrings(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do
        local v = tostring(list[i] or "")
        if v ~= "" then out[#out + 1] = v end
    end
    return out
end

local function copyMap(tbl)
    local out = {}
    if type(tbl) ~= "table" then return out end
    for k, v in pairs(tbl) do
        out[k] = v
    end
    return out
end

local function normalizeGuaranteedStock(list)
    local out = {}
    if type(list) ~= "table" then return out end
    for i = 1, #list do
        local entry = list[i]
        if type(entry) == "table" then
            local minQty = math.max(1, math.floor(tonumber(entry.minQty) or 1))
            local maxQty = math.max(minQty, math.floor(tonumber(entry.maxQty) or minQty))
            local chance = tonumber(entry.chance)
            if chance == nil then chance = 1.0 end
            if chance < 0 then chance = 0 elseif chance > 1 then chance = 1 end
            local fullType = entry.fullType and tostring(entry.fullType) or nil
            local tag = entry.tag and tostring(entry.tag) or nil
            local subcategory = entry.subcategory and tostring(entry.subcategory) or nil
            local category = entry.category and tostring(entry.category) or nil
            if (fullType and fullType ~= "") or (tag and tag ~= "")
                or (subcategory and subcategory ~= "") or (category and category ~= "")
            then
                out[#out + 1] = {
                    fullType = fullType,
                    tag = tag,
                    subcategory = subcategory,
                    category = category,
                    count = math.max(1, math.floor(tonumber(entry.count) or 1)),
                    minQty = minQty,
                    maxQty = maxQty,
                    chance = chance,
                    preferModded = entry.preferModded == true,
                    restock = entry.restock ~= false,
                }
            end
        end
    end
    return out
end

local function normalizeStockPolicy(raw, definition)
    raw = type(raw) == "table" and raw or {}
    local categories = copyStrings(raw.categories or definition.categories)
    if #categories == 0 then categories[1] = "Food" end
    local qRange = type(raw.quantityRange) == "table" and raw.quantityRange
        or (type(definition.quantityRange) == "table" and definition.quantityRange or nil)
    local qMin = qRange and math.max(1, math.floor(tonumber(qRange[1]) or 1)) or 1
    local qMax = qRange and math.max(qMin, math.floor(tonumber(qRange[2]) or 4)) or 4
    return {
        categories = categories,
        subcategories = copyStrings(raw.subcategories or definition.subcategories),
        secondaryCategories = copyStrings(raw.secondaryCategories),
        includeSurvivalStaples = raw.includeSurvivalStaples ~= false,
        allowFreshPerishables = raw.allowFreshPerishables == true,
        allowNoveltyJunk = raw.allowNoveltyJunk == true,
        quantityScale = tonumber(raw.quantityScale or definition.quantityScale) or 1.0,
        quantityRange = { qMin, qMax },
        itemCount = tonumber(raw.itemCount or definition.itemCount) or nil,
        maxBasePrice = tonumber(raw.maxBasePrice or definition.maxBasePrice) or nil,
    }
end

local function normalizeBuyPolicy(raw, definition)
    raw = type(raw) == "table" and raw or {}
    return {
        prefers = copyStrings(raw.prefers),
        accepts = copyStrings(raw.accepts),
        refuses = copyStrings(raw.refuses),
        acceptOffTrade = raw.acceptOffTrade == true,
        salvageBroken = raw.salvageBroken == true,
        maxHoldMultiplier = math.max(0.25, tonumber(raw.maxHoldMultiplier) or 1.0),
        buySpread = tonumber(raw.buySpread or definition.buySpread) or 1.04,
        affinityBuyback = tonumber(raw.affinityBuyback or definition.affinityBuyback) or 0.68,
    }
end

local function normalizeVisual(raw)
    if type(raw) ~= "table" then return nil end
    local clothing = {}
    if type(raw.clothing) == "table" then
        for i = 1, #raw.clothing do
            local piece = raw.clothing[i]
            if type(piece) == "table" and piece.type and tostring(piece.type) ~= "" then
                clothing[#clothing + 1] = {
                    type = tostring(piece.type),
                    wornSlot = piece.wornSlot and tostring(piece.wornSlot) or nil,
                }
            end
        end
    end
    return {
        visualProfile = raw.visualProfile and tostring(raw.visualProfile) or nil,
        clothing = #clothing > 0 and clothing or nil,
    }
end

function Archetypes.Register(idOrDef, maybeDef)
    local id, definition
    if type(idOrDef) == "string" then
        id = idOrDef
        definition = maybeDef
    elseif type(idOrDef) == "table" then
        definition = idOrDef
        id = definition.id
    end
    if type(definition) ~= "table" then return false, "archetype_invalid" end
    id = tostring(id or "")
    if id == "" then return false, "archetype_id_required" end

    local stockPolicy = normalizeStockPolicy(definition.stockPolicy, definition)
    local buyPolicy = normalizeBuyPolicy(definition.buyPolicy, definition)
    local occupationHints = copyStrings(definition.occupationHints)
    local occupationLookup = {}
    for i = 1, #occupationHints do
        occupationLookup[string.lower(occupationHints[i])] = true
    end
    local tier = tostring(definition.tier or "merchant")
    local isNew = registry[id] == nil

    registry[id] = {
        id = id,
        label = tostring(definition.label or id),
        tier = tier,
        excludeFromMerchantPool = definition.excludeFromMerchantPool == true,
        profileBias = type(definition.profileBias) == "table"
            and copyMap(definition.profileBias) or nil,
        occupationHints = occupationHints,
        occupationLookup = occupationLookup,
        guaranteedStock = normalizeGuaranteedStock(definition.guaranteedStock),
        stockPolicy = stockPolicy,
        buyPolicy = buyPolicy,
        -- Convenience mirrors so callers can read either policy or top-level fields.
        categories = stockPolicy.categories,
        subcategories = stockPolicy.subcategories,
        buySpread = buyPolicy.buySpread,
        affinityBuyback = buyPolicy.affinityBuyback,
        quantityScale = stockPolicy.quantityScale,
        quantityRange = stockPolicy.quantityRange,
        itemCount = stockPolicy.itemCount,
        maxBasePrice = stockPolicy.maxBasePrice,
        budgetMultiplier = tonumber(definition.budgetMultiplier) or 1.0,
        capacityMultiplier = tonumber(definition.capacityMultiplier) or 1.0,
        fluidReserves = type(definition.fluidReserves) == "table"
            and copyMap(definition.fluidReserves) or nil,
        visual = normalizeVisual(definition.visual),
    }

    if isNew then
        orderedIDs[#orderedIDs + 1] = id
        safeSortStrings(orderedIDs)
    end
    return true, id
end

function Archetypes.Get(id)
    local key = tostring(id or "")
    return key ~= "" and registry[key] or nil
end

function Archetypes.List()
    local out = {}
    for i = 1, #orderedIDs do
        out[#out + 1] = registry[orderedIDs[i]]
    end
    return out
end

function Archetypes.PickForSeed(seed, settlementProfileID)
    local list = Archetypes.List()
    if #list == 0 then return nil end
    local profile = tostring(settlementProfileID or "")
    local weighted = {}
    for i = 1, #list do
        local arch = list[i]
        if arch.excludeFromMerchantPool ~= true then
            local bias = arch.profileBias
            local weight = 2
            if bias then
                if profile ~= "" and bias[profile] then
                    weight = tonumber(bias[profile]) or 2
                elseif bias.default then
                    weight = tonumber(bias.default) or 2
                end
            end
            weight = math.max(1, math.floor(weight))
            for _ = 1, weight do
                weighted[#weighted + 1] = arch
            end
        end
    end
    if #weighted == 0 then return list[1] end
    local idx = (hashSeed(seed) % #weighted) + 1
    return weighted[idx]
end

function Archetypes.PickForOccupation(occupation, seed, settlementProfileID)
    local needle = string.lower(tostring(occupation or ""))
    if needle ~= "" then
        local matches = {}
        for i = 1, #orderedIDs do
            local arch = registry[orderedIDs[i]]
            if arch and arch.excludeFromMerchantPool ~= true then
                local matched = arch.occupationLookup and arch.occupationLookup[needle] == true
                if not matched and type(arch.occupationHints) == "table" then
                    for j = 1, #arch.occupationHints do
                        local hint = string.lower(arch.occupationHints[j])
                        if hint ~= "" and (string.find(needle, hint, 1, true)
                            or string.find(hint, needle, 1, true))
                        then
                            matched = true
                            break
                        end
                    end
                end
                if matched then matches[#matches + 1] = arch end
            end
        end
        if #matches == 1 then return matches[1] end
        if #matches > 1 then
            local idx = (hashSeed(tostring(seed or "") .. "|occ|" .. needle) % #matches) + 1
            return matches[idx]
        end
    end
    return Archetypes.PickForSeed(seed, settlementProfileID)
end

function Archetypes.ResolvePriceScale(options)
    if type(options) == "table" and tonumber(options.priceScale) and tonumber(options.priceScale) > 0 then
        local s = tonumber(options.priceScale)
        if s < 0.25 then return 0.25 end
        if s > 25.0 then return 25.0 end
        return s
    end
    local gateway = rawget(DTCommon, "MarketSenseGateway")
    if gateway and type(gateway.GetPriceScaleFactor) == "function" then
        local s = tonumber(gateway.GetPriceScaleFactor())
        if s and s > 0 then return s end
    end
    return 1.0
end

function Archetypes.DeriveBudget(seed, archetype, settlementProfileID, options)
    local cfg = rawget(DTCommon, "Config")
    local lo, hi = 600, 2400
    if cfg and type(cfg.GetBudgetRange) == "function" then
        lo, hi = cfg.GetBudgetRange()
    end
    local span = math.max(0, hi - lo)
    local h = hashSeed(tostring(seed or "") .. "|budget")
    local base = lo + (span > 0 and (h % (span + 1)) or 0)
    local wealth = 0.5
    local profiles = rawget(DTCommon, "MarketProfiles")
    if profiles and type(profiles.Get) == "function" then
        local prof = profiles.Get(settlementProfileID)
        if type(prof) == "table" and tonumber(prof.wealth) then
            wealth = tonumber(prof.wealth)
        end
    end
    local specMult = type(archetype) == "table"
        and tonumber(archetype.budgetMultiplier) or 1.0
    local wealthMult = 0.75 + (wealth * 0.5)
    local priceScale = Archetypes.ResolvePriceScale(options)
    local tierMult = (type(options) == "table" and options.worldRole == "resident") and 1.35 or 1.0
    local scaled = math.floor((base * priceScale * specMult * wealthMult * tierMult) / 10 + 0.5) * 10
    local baseFloor = specMult < 0.5 and 40 or 100
    local floor = math.max(10, math.floor(baseFloor * priceScale + 0.5))
    return math.max(floor, scaled)
end

DTCommon.RegisterTraderArchetype = Archetypes.Register

return Archetypes
