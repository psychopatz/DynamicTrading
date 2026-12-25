-- Canonical, build-agnostic settlement market profile registry (common/).
-- Keys are MarketSense category values; supports third-party registration
-- via DTCommon.RegisterMarketProfile(id, definition).
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.MarketProfiles = DTCommon.MarketProfiles or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Profiles = DTCommon.MarketProfiles

Profiles.VERSION = 2
Profiles.DEFAULT_ID = "default"
Profiles.RECOVERY_RATE_PER_HOUR = 0.1
Profiles.MAX_CATEGORIES = 32

local REG = PC_Registry.GetOrCreate("DynamicTrading.MarketProfiles", {
    onDuplicate = "replace",
    orderBy = "id_asc",
})
Profiles.Registry = REG

local function sortList(list)
    PC_Util.sort(list, PC_Util.compareStringAsc)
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

function Profiles.Register(profileID, definition, opts)
    local key = tostring(profileID or "")
    if key == "" or type(definition) ~= "table" then
        return false, "market_profile_invalid"
    end
    local ok, res = REG:Register(key, normalize(definition, key), opts)
    if not ok then return false, res end
    return true, key
end

function Profiles.Extend(profileID, patch, opts)
    local key = tostring(profileID or "")
    if key == "" or type(patch) ~= "table" then
        return false, "market_profile_invalid"
    end
    return REG:Extend(key, patch, opts)
end

local function getDefinition(profileID)
    local requested = text(profileID, Profiles.DEFAULT_ID)
    local source, usedFallback = REG:GetOrFallback(requested, Profiles.DEFAULT_ID)
    if usedFallback then requested = Profiles.DEFAULT_ID end
    if not source then
        return { version = Profiles.VERSION, profileID = Profiles.DEFAULT_ID, wealth = 0.5, categories = {} }, true
    end
    return normalize(source, requested), usedFallback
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
    local ids = REG:Ids()
    local output = {}
    for i = 1, #ids do output[i] = ids[i] end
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
