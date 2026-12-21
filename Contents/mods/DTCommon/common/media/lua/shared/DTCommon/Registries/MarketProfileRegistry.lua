-- Canonical, build-agnostic settlement market profile registry (common/).
-- Keys are MarketSense category values; supports third-party registration
-- via DTCommon.RegisterMarketProfile(id, definition).
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.MarketProfiles = DTCommon.MarketProfiles or {}

local Profiles = DTCommon.MarketProfiles

Profiles.VERSION = 2
Profiles.DEFAULT_ID = "default"
Profiles.RECOVERY_RATE_PER_HOUR = 0.1
Profiles.MAX_CATEGORIES = 32

local DEFINITIONS = {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function sortList(list)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, _sortAsc)
    else
        table.sort(list, _sortAsc)
    end
end

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then
        return fallback
    end
    return value
end

local function clamp(value, low, high, fallback)
    return math.max(low, math.min(high, number(value, fallback)))
end

local function text(value, fallback)
    if value == nil then return fallback end
    value = tostring(value)
    return value ~= "" and value or fallback
end

local function sortedKeys(value)
    local keys = {}
    for key in pairs(value or {}) do
        if type(key) == "string" and key ~= "" then
            keys[#keys + 1] = key
        end
    end
    sortList(keys)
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

function Profiles.Register(profileID, definition)
    local key = tostring(profileID or "")
    if key == "" or type(definition) ~= "table" then
        return false, "market_profile_invalid"
    end
    DEFINITIONS[key] = normalize(definition, key)
    return true, key
end

local function getDefinition(profileID)
    local requested = text(profileID, Profiles.DEFAULT_ID)
    local source = DEFINITIONS[requested]
    local fallback = false
    if not source then
        source = DEFINITIONS[Profiles.DEFAULT_ID]
        requested = Profiles.DEFAULT_ID
        fallback = true
    end
    if not source then
        return { version = Profiles.VERSION, profileID = Profiles.DEFAULT_ID, wealth = 0.5, categories = {} }, true
    end
    return normalize(source, requested), fallback
end

local function copyCategories(value)
    local categories = {}
    for key, category in pairs(value or {}) do
        if type(category) == "table" then
            categories[key] = { supply = category.supply, demand = category.demand }
        end
    end
    return categories
end

function Profiles.Get(profileID)
    return getDefinition(profileID)
end

function Profiles.Baseline(profileID, category)
    local profile = getDefinition(profileID)
    local value = profile and profile.categories[tostring(category or "")]
    if value then return { supply = value.supply, demand = value.demand } end
    return { supply = 0.5, demand = 0.5 }
end

function Profiles.BuildMarketDefinition(profileID, overrides)
    local profile = getDefinition(profileID)
    local source = type(overrides) == "table" and overrides or {}
    local output = {}
    for key, value in pairs(source) do output[key] = value end
    output.profileID = profile.profileID
    if source.wealth == nil then output.wealth = profile.wealth end
    output.categories = copyCategories(profile.categories)
    for key, category in pairs(source.categories or {}) do
        if type(category) == "table" then
            local baseline = output.categories[key] or { supply = 0.5, demand = 0.5 }
            output.categories[key] = {
                supply = category.supply == nil and baseline.supply or category.supply,
                demand = category.demand == nil and baseline.demand or category.demand,
            }
        end
    end
    return output, profile
end

function Profiles.List()
    local output = {}
    for key in pairs(DEFINITIONS) do output[#output + 1] = key end
    sortList(output)
    return output
end

function Profiles.Diagnostics()
    local list = Profiles.List()
    local categories = {}
    for _, profileID in ipairs(list) do
        local profile = getDefinition(profileID)
        for category in pairs(profile.categories) do
            categories[category] = true
        end
    end
    local categoryCount = 0
    for _ in pairs(categories) do categoryCount = categoryCount + 1 end
    return {
        version = Profiles.VERSION,
        profileCount = #list,
        categoryCount = categoryCount,
        recoveryRatePerHour = Profiles.RECOVERY_RATE_PER_HOUR,
    }
end

DTCommon.RegisterMarketProfile = Profiles.Register

return Profiles
