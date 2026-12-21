-- Shared, sandbox-driven configuration for DynamicTrading.
-- Eliminates hardcoded population, stock, budget, and pool-isolation constants.

DTCommon = DTCommon or {}
DTCommon.Config = DTCommon.Config or {}

local Config = DTCommon.Config

Config.DEFAULTS = {
    MaxRoamingTraders = 8,
    InitialSettlementCount = 6,
    SeparateTraderPool = true,
    StockItemsPerTrader = 10,
    ModdedItemMixPercent = 30,
    BroadcastPlayerNamesInMarketNews = false,
    BaseBudgetMin = 600,
    BaseBudgetMax = 2400,
}

local function sandboxTable()
    local sv = rawget(_G, "SandboxVars")
    if type(sv) == "table" and type(sv.DTCommon) == "table" then
        return sv.DTCommon
    end
    return nil
end

local function readInt(key, minVal, maxVal, fallback)
    local sv = sandboxTable()
    local raw = sv and sv[key] or nil
    local num = tonumber(raw)
    if num == nil or num ~= num then
        num = tonumber(fallback) or minVal
    end
    num = math.floor(num)
    if minVal ~= nil and num < minVal then num = minVal end
    if maxVal ~= nil and num > maxVal then num = maxVal end
    return num
end

local function readBool(key, fallback)
    local sv = sandboxTable()
    if sv and type(sv[key]) == "boolean" then
        return sv[key]
    end
    return fallback == true
end

function Config.GetMaxRoamingTraders()
    return readInt("MaxRoamingTraders", 1, 32, Config.DEFAULTS.MaxRoamingTraders)
end

function Config.GetInitialSettlementCount()
    return readInt("InitialSettlementCount", 2, 24, Config.DEFAULTS.InitialSettlementCount)
end

function Config.IsSeparateTraderPool()
    return readBool("SeparateTraderPool", Config.DEFAULTS.SeparateTraderPool)
end

function Config.GetStockItemsPerTrader()
    return readInt("StockItemsPerTrader", 3, 24, Config.DEFAULTS.StockItemsPerTrader)
end

function Config.GetModdedItemMixPercent()
    return readInt("ModdedItemMixPercent", 0, 80, Config.DEFAULTS.ModdedItemMixPercent)
end

function Config.ShouldBroadcastPlayerNamesInMarketNews()
    return readBool("BroadcastPlayerNamesInMarketNews", Config.DEFAULTS.BroadcastPlayerNamesInMarketNews)
end

function Config.GetBudgetRange()
    local lo = readInt("BaseBudgetMin", 100, 10000, Config.DEFAULTS.BaseBudgetMin)
    local hi = readInt("BaseBudgetMax", 200, 25000, Config.DEFAULTS.BaseBudgetMax)
    if hi < lo then hi = lo end
    return lo, hi
end

return Config
