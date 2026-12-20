-- Data-driven trader specialty registry.
-- Specialties reference only MarketSense categories (never hardcoded item lists),
-- and external mods can register additional specialties dynamically.

DTCommon = DTCommon or {}
DTCommon.TraderSpecialties = DTCommon.TraderSpecialties or {}

local Specialties = DTCommon.TraderSpecialties
local Config = DTCommon.Config or require "DTCommon/DTCommon_Config"

local registry = {}
local orderedIDs = {}

local function hashSeed(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

function Specialties.Register(definition)
    if type(definition) ~= "table" then return false, "specialty_invalid" end
    local id = tostring(definition.id or "")
    if id == "" then return false, "specialty_id_required" end
    local categories = {}
    for i = 1, #(definition.categories or {}) do
        local cat = tostring(definition.categories[i] or "")
        if cat ~= "" then categories[#categories + 1] = cat end
    end
    if #categories == 0 then categories[1] = "Food" end
    local isNew = registry[id] == nil
    registry[id] = {
        id = id,
        label = tostring(definition.label or id),
        categories = categories,
        budgetMultiplier = tonumber(definition.budgetMultiplier) or 1.0,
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
        local sorter = (PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort)
        if type(sorter) == "function" then
            sorter(orderedIDs, function(a, b) return tostring(a) < tostring(b) end)
        else
            table.sort(orderedIDs, function(a, b) return tostring(a) < tostring(b) end)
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
    local lo, hi = Config.GetBudgetRange()
    local span = math.max(0, hi - lo)
    local h = hashSeed(tostring(seed or "") .. "|budget")
    local base = lo + (span > 0 and (h % (span + 1)) or 0)
    local wealth = 0.5
    local profiles = DTCommon and DTCommon.MarketProfiles or nil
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

-- Default category-driven specialties (purely MarketSense category names)
Specialties.Register({
    id = "provisioner",
    label = "Provisioner",
    categories = { "Food", "Resource", "Medical" },
    budgetMultiplier = 0.95,
    quantityRange = { 2, 6 },
    profileBias = { farm = 5, default = 2 },
})

Specialties.Register({
    id = "medic",
    label = "Field Medic",
    categories = { "Medical", "Food" },
    budgetMultiplier = 1.10,
    quantityRange = { 2, 5 },
    profileBias = { military = 3, default = 2 },
})

Specialties.Register({
    id = "arms",
    label = "Arms Dealer",
    categories = { "Weapon", "Tool", "Medical" },
    budgetMultiplier = 1.30,
    quantityRange = { 1, 3 },
    profileBias = { military = 5, default = 2 },
})

Specialties.Register({
    id = "quartermaster",
    label = "Quartermaster",
    categories = { "Tool", "Resource", "Weapon" },
    budgetMultiplier = 1.15,
    quantityRange = { 1, 4 },
    profileBias = { military = 3, farm = 3, default = 2 },
})

Specialties.Register({
    id = "scavenger",
    label = "Scavenger",
    categories = { "Resource", "Tool", "Food", "Medical" },
    budgetMultiplier = 0.85,
    quantityRange = { 1, 5 },
    profileBias = { default = 3, farm = 2 },
})

Specialties.Register({
    id = "general",
    label = "General Merchant",
    categories = { "Food", "Medical", "Tool", "Weapon", "Resource" },
    budgetMultiplier = 1.00,
    quantityRange = { 1, 4 },
    profileBias = { default = 3 },
})

-- Low-tier barter profile for non-trader SurvivorWorld groups (junk/scrap only).
-- Excluded from proper merchant random selection so caravans stay well-stocked.
Specialties.Register({
    id = "survivor_junk",
    label = "Scavenger",
    categories = { "Junk", "Resource", "Literature", "Clothing" },
    budgetMultiplier = 0.25,
    quantityRange = { 1, 2 },
    itemCount = 4,
    maxBasePrice = 60,
    tier = "scrap",
    excludeFromMerchantPool = true,
})

DTCommon.RegisterTraderSpecialty = Specialties.Register

return Specialties
