-- Canonical, build-agnostic trader specialty registry (common/).
-- Specialties reference MarketSense categories/subcategories/tags only.
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.TraderSpecialties = DTCommon.TraderSpecialties or {}

local Specialties = DTCommon.TraderSpecialties

Specialties.ALL_CATEGORIES = {
    "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
    "Clothing", "Container", "Electronics", "Literature", "Building",
    "Resource", "Misc",
}

local registry = {}
local orderedIDs = {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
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

function Specialties.Register(definition)
    if type(definition) ~= "table" then return false, "specialty_invalid" end
    local id = tostring(definition.id or "")
    if id == "" then return false, "specialty_id_required" end
    local categories = copyStrings(definition.categories)
    if #categories == 0 then categories[1] = "Food" end
    local isNew = registry[id] == nil
    registry[id] = {
        id = id,
        label = tostring(definition.label or id),
        categories = categories,
        subcategories = copyStrings(definition.subcategories),
        tags = copyStrings(definition.tags),
        budgetMultiplier = tonumber(definition.budgetMultiplier) or 1.0,
        buySpread = tonumber(definition.buySpread) or 1.00,
        affinityBuyback = tonumber(definition.affinityBuyback) or 0.68,
        quantityScale = tonumber(definition.quantityScale) or 1.0,
        itemCount = tonumber(definition.itemCount) or nil,
        maxBasePrice = tonumber(definition.maxBasePrice) or nil,
        tier = definition.tier and tostring(definition.tier) or nil,
        excludeFromMerchantPool = definition.excludeFromMerchantPool == true,
        quantityRange = type(definition.quantityRange) == "table"
            and {
                math.max(1, math.floor(tonumber(definition.quantityRange[1]) or 1)),
                math.max(1, math.floor(tonumber(definition.quantityRange[2]) or 4)),
            }
            or { 1, 4 },
        profileBias = type(definition.profileBias) == "table"
            and definition.profileBias or nil,
    }
    if isNew then
        orderedIDs[#orderedIDs + 1] = id
        local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
        if type(sorter) == "function" then
            sorter(orderedIDs, _sortAsc)
        else
            table.sort(orderedIDs, _sortAsc)
        end
    end
    return true, id
end

function Specialties.Get(id)
    local key = tostring(id or "")
    return key ~= "" and registry[key] or nil
end

function Specialties.List()
    local out = {}
    for i = 1, #orderedIDs do
        out[#out + 1] = registry[orderedIDs[i]]
    end
    return out
end

function Specialties.PickForSeed(seed, settlementProfileID)
    local list = Specialties.List()
    if #list == 0 then return nil end
    local profile = tostring(settlementProfileID or "")
    local weighted = {}
    for i = 1, #list do
        local spec = list[i]
        if spec.excludeFromMerchantPool ~= true then
            local weight = 2
            if profile ~= "" and spec.profileBias and spec.profileBias[profile] then
                weight = math.max(1, math.floor(tonumber(spec.profileBias[profile]) or 2))
            end
            for _ = 1, weight do
                weighted[#weighted + 1] = spec
            end
        end
    end
    if #weighted == 0 then return list[1] end
    local idx = (hashSeed(seed) % #weighted) + 1
    return weighted[idx]
end

function Specialties.DeriveBudget(seed, specialty, settlementProfileID)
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
    local specMult = type(specialty) == "table"
        and tonumber(specialty.budgetMultiplier) or 1.0
    local wealthMult = 0.75 + (wealth * 0.5)
    local scaled = math.floor((base * specMult * wealthMult) / 10 + 0.5) * 10
    local floor = specMult < 0.5 and 40 or 100
    return math.max(floor, scaled)
end

DTCommon.RegisterTraderSpecialty = Specialties.Register

return Specialties
