-- Thin commerce-domain view over PsychopatzCore.Actors.Archetypes filtered
-- by the "dt.trade" extension namespace. Base actor identity, appearance,
-- skills, and loadout live in PsychopatzCore; commerce policies live in
-- self-registering Definitions/TraderArchetypes/*.lua files calling
-- Actors.Archetypes:Extend(id, { extensions = { ["dt.trade"] = { ... } } }).
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderArchetypes = DTCommon.TraderArchetypes or {}

local Archetypes = DTCommon.TraderArchetypes
local EXT_KEY = "dt.trade"

Archetypes.ALL_CATEGORIES = {
    "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
    "Clothing", "Container", "Electronics", "Literature", "Building",
    "Resource", "Misc",
}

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

local function coreRegistry()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_Actors")
        if loaded then actors = loaded end
    end
    return actors and actors.Archetypes or nil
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
    local subcategories = copyStrings(raw.subcategories or definition.subcategories)
    local tags = copyStrings(raw.tags)
    if #categories == 0 and #subcategories == 0 and #tags == 0 then
        categories[1] = "Food"
    end
    local qRange = type(raw.quantityRange) == "table" and raw.quantityRange
        or (type(definition.quantityRange) == "table" and definition.quantityRange or nil)
    local qMin = qRange and math.max(1, math.floor(tonumber(qRange[1]) or 1)) or 1
    local qMax = qRange and math.max(qMin, math.floor(tonumber(qRange[2]) or 4)) or 4
    return {
        categories = categories,
        subcategories = subcategories,
        tags = tags,
        secondaryCategories = copyStrings(raw.secondaryCategories),
        secondarySubcategories = copyStrings(raw.secondarySubcategories),
        secondaryTags = copyStrings(raw.secondaryTags),
        allowTags = copyStrings(raw.allowTags),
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

local function normalizeExtension(ext)
    local stockPolicy = normalizeStockPolicy(ext.stockPolicy, ext)
    local buyPolicy = normalizeBuyPolicy(ext.buyPolicy, ext)
    return {
        tier = tostring(ext.tier or "merchant"),
        excludeFromMerchantPool = ext.excludeFromMerchantPool == true,
        profileBias = type(ext.profileBias) == "table" and copyMap(ext.profileBias) or nil,
        guaranteedStock = normalizeGuaranteedStock(ext.guaranteedStock),
        stockPolicy = stockPolicy,
        buyPolicy = buyPolicy,
        budgetMultiplier = tonumber(ext.budgetMultiplier) or 1.0,
        capacityMultiplier = tonumber(ext.capacityMultiplier) or 1.0,
        fluidReserves = type(ext.fluidReserves) == "table" and copyMap(ext.fluidReserves) or nil,
    }
end

local function projectCoreDefinition(coreDef)
    if type(coreDef) ~= "table" then return nil end
    local ext = type(coreDef.extensions) == "table" and coreDef.extensions[EXT_KEY] or nil
    if type(ext) ~= "table" then return nil end
    local norm = normalizeExtension(ext)
    return {
        id = coreDef.id,
        label = tostring(coreDef.label or coreDef.id),
        tier = norm.tier,
        excludeFromMerchantPool = norm.excludeFromMerchantPool,
        profileBias = norm.profileBias,
        guaranteedStock = norm.guaranteedStock,
        stockPolicy = norm.stockPolicy,
        buyPolicy = norm.buyPolicy,
        -- Convenience mirrors so callers can read either policy or top-level fields.
        categories = norm.stockPolicy.categories,
        subcategories = norm.stockPolicy.subcategories,
        buySpread = norm.buyPolicy.buySpread,
        affinityBuyback = norm.buyPolicy.affinityBuyback,
        quantityScale = norm.stockPolicy.quantityScale,
        quantityRange = norm.stockPolicy.quantityRange,
        itemCount = norm.stockPolicy.itemCount,
        maxBasePrice = norm.stockPolicy.maxBasePrice,
        budgetMultiplier = norm.budgetMultiplier,
        capacityMultiplier = norm.capacityMultiplier,
        fluidReserves = norm.fluidReserves,
        visualProfile = coreDef.visualProfile,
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
    id = string.lower(tostring(id or ""))
    if id == "" then return false, "archetype_id_required" end

    local reg = coreRegistry()
    if not reg or type(reg.Extend) ~= "function" then
        return false, "core_archetype_registry_unavailable"
    end
    local ext = normalizeExtension(definition)
    if not reg:Get(id) then
        local okReg, regErr = reg:Register({
            id = id,
            label = tostring(definition.label or id),
            sourceMod = tostring(definition.sourceMod or "DynamicTrading"),
            tags = copyStrings(definition.tags),
            extensions = { [EXT_KEY] = ext },
        })
        if not okReg then return false, regErr end
        return true, id
    end
    local okExt, extErr = reg:Extend(id, {
        extensions = { [EXT_KEY] = ext },
    })
    if not okExt then return false, extErr end
    return true, id
end

function Archetypes.Get(id)
    local key = string.lower(tostring(id or ""))
    if key == "" then return nil end
    local reg = coreRegistry()
    if not reg or type(reg.Get) ~= "function" then return nil end
    return projectCoreDefinition(reg:Get(key))
end

function Archetypes.List()
    local reg = coreRegistry()
    if not reg or type(reg.ListByExtension) ~= "function" then return {} end
    local defs = reg:ListByExtension(EXT_KEY)
    local out = {}
    for i = 1, #defs do
        local projected = projectCoreDefinition(defs[i])
        if projected then
            out[#out + 1] = projected
        end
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
