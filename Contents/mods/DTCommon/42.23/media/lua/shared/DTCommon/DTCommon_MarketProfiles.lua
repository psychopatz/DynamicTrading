-- Data-driven settlement baselines. Keys are MarketSense category values, not
-- a DynamicTrading item taxonomy; profiles contain no item definitions.

local function _sortAsc(a, b) return a < b end
DTCommon = DTCommon or {}

local Profiles = DTCommon.MarketProfiles or {}
DTCommon.MarketProfiles = Profiles

Profiles.VERSION = 1
Profiles.DEFAULT_ID = "default"
Profiles.RECOVERY_RATE_PER_HOUR = 0.1
Profiles.MAX_CATEGORIES = 32

local DEFINITIONS = {
    default = {
        wealth = 0.5,
        categories = {
            Food = { supply = 0.5, demand = 0.5 },
            Beverage = { supply = 0.5, demand = 0.5 },
            Liquid = { supply = 0.5, demand = 0.5 },
            Medical = { supply = 0.5, demand = 0.5 },
            Tool = { supply = 0.5, demand = 0.5 },
            Weapon = { supply = 0.5, demand = 0.5 },
            Clothing = { supply = 0.5, demand = 0.5 },
            Container = { supply = 0.5, demand = 0.5 },
            Electronics = { supply = 0.5, demand = 0.5 },
            Literature = { supply = 0.5, demand = 0.5 },
            Building = { supply = 0.5, demand = 0.5 },
            Resource = { supply = 0.5, demand = 0.5 },
            Misc = { supply = 0.5, demand = 0.5 },
        },
    },
    farm = {
        wealth = 0.6,
        categories = {
            Food = { supply = 0.85, demand = 0.25 },
            Beverage = { supply = 0.70, demand = 0.35 },
            Liquid = { supply = 0.45, demand = 0.65 },
            Medical = { supply = 0.35, demand = 0.70 },
            Tool = { supply = 0.60, demand = 0.45 },
            Weapon = { supply = 0.40, demand = 0.60 },
            Clothing = { supply = 0.50, demand = 0.55 },
            Container = { supply = 0.55, demand = 0.50 },
            Electronics = { supply = 0.30, demand = 0.65 },
            Literature = { supply = 0.45, demand = 0.50 },
            Building = { supply = 0.65, demand = 0.45 },
            Resource = { supply = 0.70, demand = 0.40 },
            Misc = { supply = 0.55, demand = 0.45 },
        },
    },
    military = {
        wealth = 0.65,
        categories = {
            Food = { supply = 0.35, demand = 0.75 },
            Beverage = { supply = 0.45, demand = 0.70 },
            Liquid = { supply = 0.70, demand = 0.65 },
            Medical = { supply = 0.65, demand = 0.80 },
            Tool = { supply = 0.65, demand = 0.60 },
            Weapon = { supply = 0.80, demand = 0.70 },
            Clothing = { supply = 0.70, demand = 0.50 },
            Container = { supply = 0.65, demand = 0.55 },
            Electronics = { supply = 0.70, demand = 0.65 },
            Literature = { supply = 0.35, demand = 0.55 },
            Building = { supply = 0.55, demand = 0.60 },
            Resource = { supply = 0.50, demand = 0.65 },
            Misc = { supply = 0.45, demand = 0.50 },
        },
    },
    industrial = {
        wealth = 0.62,
        categories = {
            Food = { supply = 0.40, demand = 0.70 },
            Beverage = { supply = 0.45, demand = 0.60 },
            Liquid = { supply = 0.80, demand = 0.45 },
            Medical = { supply = 0.40, demand = 0.65 },
            Tool = { supply = 0.82, demand = 0.35 },
            Weapon = { supply = 0.45, demand = 0.55 },
            Clothing = { supply = 0.55, demand = 0.50 },
            Container = { supply = 0.68, demand = 0.42 },
            Electronics = { supply = 0.72, demand = 0.50 },
            Literature = { supply = 0.40, demand = 0.45 },
            Building = { supply = 0.85, demand = 0.35 },
            Resource = { supply = 0.82, demand = 0.35 },
            Misc = { supply = 0.55, demand = 0.45 },
        },
    },
    commercial = {
        wealth = 0.70,
        categories = {
            Food = { supply = 0.55, demand = 0.60 },
            Beverage = { supply = 0.70, demand = 0.45 },
            Liquid = { supply = 0.50, demand = 0.60 },
            Medical = { supply = 0.68, demand = 0.55 },
            Tool = { supply = 0.50, demand = 0.55 },
            Weapon = { supply = 0.42, demand = 0.62 },
            Clothing = { supply = 0.78, demand = 0.40 },
            Container = { supply = 0.75, demand = 0.42 },
            Electronics = { supply = 0.72, demand = 0.48 },
            Literature = { supply = 0.78, demand = 0.38 },
            Building = { supply = 0.42, demand = 0.58 },
            Resource = { supply = 0.40, demand = 0.62 },
            Misc = { supply = 0.72, demand = 0.40 },
        },
    },
}

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge
        or value == -math.huge
    then return fallback end
    return value
end

local function clamp(value, low, high, fallback)
    value = number(value, fallback)
    return math.max(low, math.min(high, value))
end

local function text(value, fallback)
    if value == nil then return fallback end
    value = tostring(value)
    return value ~= "" and value or fallback
end

local function sortedKeys(value)
    local keys = {}
    for key, _ in pairs(value or {}) do
        if type(key) == "string" and key ~= "" then
            keys[#keys + 1] = key
        end
    end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then sorter(keys, _sortAsc) else table.sort(keys, _sortAsc) end
    return keys
end

local function normalize(value, profileID)
    local source = type(value) == "table" and value or {}
    local categories = {}
    local keys = sortedKeys(source.categories)
    for index = 1, math.min(#keys, Profiles.MAX_CATEGORIES) do
        local key = keys[index]
        local category = source.categories[key]
        if type(category) == "table" then
            categories[key] = {
                supply = clamp(category.supply, 0, 1, 0.5),
                demand = clamp(category.demand, 0, 1, 0.5),
            }
        end
    end
    return {
        version = Profiles.VERSION,
        profileID = text(profileID, Profiles.DEFAULT_ID),
        wealth = clamp(source.wealth, 0, 1, 0.5),
        categories = categories,
    }
end

local function definition(profileID)
    local requested = text(profileID, Profiles.DEFAULT_ID)
    local source = DEFINITIONS[requested]
    local fallback = false
    if not source then
        source = DEFINITIONS[Profiles.DEFAULT_ID]
        requested = Profiles.DEFAULT_ID
        fallback = true
    end
    return normalize(source, requested), fallback
end

local function copyCategories(value)
    local categories = {}
    for key, category in pairs(value or {}) do
        if type(category) == "table" then
            categories[key] = {
                supply = category.supply,
                demand = category.demand,
            }
        end
    end
    return categories
end

function Profiles.Get(profileID)
    return definition(profileID)
end

function Profiles.Baseline(profileID, category)
    local profile = definition(profileID)
    local value = profile and profile.categories[tostring(category or "")]
    if value then
        return { supply = value.supply, demand = value.demand }
    end
    return { supply = 0.5, demand = 0.5 }
end

function Profiles.BuildMarketDefinition(profileID, overrides)
    local profile = definition(profileID)
    local source = type(overrides) == "table" and overrides or {}
    local output = {}
    for key, value in pairs(source) do output[key] = value end
    output.profileID = profile.profileID
    if source.wealth == nil then output.wealth = profile.wealth end
    output.categories = copyCategories(profile.categories)
    for key, category in pairs(source.categories or {}) do
        if type(category) == "table" then
            local baseline = output.categories[key]
                or { supply = 0.5, demand = 0.5 }
            output.categories[key] = {
                supply = category.supply == nil
                    and baseline.supply or category.supply,
                demand = category.demand == nil
                    and baseline.demand or category.demand,
            }
        end
    end
    return output, profile
end

function Profiles.List()
    local output = {}
    for key, _ in pairs(DEFINITIONS) do output[#output + 1] = key end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then sorter(output, _sortAsc) else table.sort(output, _sortAsc) end
    return output
end

function Profiles.Diagnostics()
    local categories = {}
    for _, profileID in ipairs(Profiles.List()) do
        local profile = definition(profileID)
        for category, _ in pairs(profile.categories) do
            categories[category] = true
        end
    end
    local categoryCount = 0
    for _, _ in pairs(categories) do categoryCount = categoryCount + 1 end
    return {
        version = Profiles.VERSION,
        profileCount = #Profiles.List(),
        categoryCount = categoryCount,
        recoveryRatePerHour = Profiles.RECOVERY_RATE_PER_HOUR,
    }
end

return Profiles
