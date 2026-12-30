-- Shared, sandbox-driven configuration for DynamicTrading.
-- Derives caravan count, starting wealth, crew size, stock variety, and
-- settlement market richness cleanly from a single DTCommon.TraderWealth dial.

DTCommon = DTCommon or {}
DTCommon.Config = DTCommon.Config or {}

local Config = DTCommon.Config

Config.DEFAULTS = {
    TraderWealth = 3, -- 1=Destitute, 2=Modest, 3=Standard, 4=Prosperous, 5=Opulent
    InitialSettlementCount = 6,
    SeparateTraderPool = true,
    ModdedItemMixPercent = 30,
    TraderBuyStrictness = 1, -- 1=Realistic, 2=Lenient, 3=Open
    EnforceRendezvousWillingness = true,
}

Config.TRADER_WEALTH_PROFILES = {
    [1] = {
        id = "destitute",
        label = "Destitute",
        startingWPMin = 350,
        startingWPMax = 650,
        crewMin = 1,
        crewMax = 2,
        worldCaravans = 4,
        maxPerSector = 1,
        stockVariety = 10,
        settlementWealthShift = -0.15,
        settlementTreasuryMult = 0.50,
    },
    [2] = {
        id = "modest",
        label = "Modest",
        startingWPMin = 700,
        startingWPMax = 1200,
        crewMin = 1,
        crewMax = 3,
        worldCaravans = 6,
        maxPerSector = 1,
        stockVariety = 14,
        settlementWealthShift = -0.08,
        settlementTreasuryMult = 0.75,
    },
    [3] = {
        id = "standard",
        label = "Standard",
        startingWPMin = 1200,
        startingWPMax = 2200,
        crewMin = 2,
        crewMax = 4,
        worldCaravans = 9,
        maxPerSector = 1,
        stockVariety = 18,
        settlementWealthShift = 0.0,
        settlementTreasuryMult = 1.00,
    },
    [4] = {
        id = "prosperous",
        label = "Prosperous",
        startingWPMin = 2400,
        startingWPMax = 4200,
        crewMin = 3,
        crewMax = 5,
        worldCaravans = 13,
        maxPerSector = 1,
        stockVariety = 24,
        settlementWealthShift = 0.08,
        settlementTreasuryMult = 1.50,
    },
    [5] = {
        id = "opulent",
        label = "Opulent",
        startingWPMin = 4500,
        startingWPMax = 7500,
        crewMin = 4,
        crewMax = 7,
        worldCaravans = 18,
        maxPerSector = 2,
        stockVariety = 30,
        settlementWealthShift = 0.15,
        settlementTreasuryMult = 2.25,
    },
}

Config.STRICTNESS_LABELS = {
    [1] = "realistic",
    [2] = "lenient",
    [3] = "open",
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

local function hashSeed(seed)
    local text = tostring(seed or "crew")
    local h = 5381
    for i = 1, #text do
        h = (h * 33 + string.byte(text, i)) % 2147483647
    end
    h = ((h % 2147483646) + 1)
    h = (h * 48271) % 2147483647
    return (h * 48271) % 2147483647
end

function Config.GetTraderWealthLevel()
    return readInt("TraderWealth", 1, 5, Config.DEFAULTS.TraderWealth)
end

function Config.GetTraderWealthProfile(levelOverride)
    local lvl = levelOverride ~= nil
        and math.max(1, math.min(5, math.floor(tonumber(levelOverride) or Config.DEFAULTS.TraderWealth)))
        or Config.GetTraderWealthLevel()
    return Config.TRADER_WEALTH_PROFILES[lvl] or Config.TRADER_WEALTH_PROFILES[3]
end

function Config.GetWorldCaravanTarget()
    return Config.GetTraderWealthProfile().worldCaravans
end

function Config.GetMaxCaravansPerSector()
    return Config.GetTraderWealthProfile().maxPerSector
end

function Config.GetStartingCrewRange()
    local p = Config.GetTraderWealthProfile()
    return p.crewMin, p.crewMax
end

function Config.RollStartingCrew(seed)
    local lo, hi = Config.GetStartingCrewRange()
    if hi <= lo then return lo end
    return lo + (hashSeed(seed) % (hi - lo + 1))
end

function Config.GetStartingWPRange()
    local p = Config.GetTraderWealthProfile()
    return p.startingWPMin, p.startingWPMax
end

function Config.GetSettlementWealthShift()
    return Config.GetTraderWealthProfile().settlementWealthShift
end

function Config.GetSettlementTreasuryMultiplier()
    return Config.GetTraderWealthProfile().settlementTreasuryMult
end

-- Derived accessors kept for seamless downstream compatibility (no legacy sandbox reads).
function Config.GetMaxRoamingTraders()
    return Config.GetWorldCaravanTarget()
end

function Config.GetStockItemsPerTrader()
    return Config.GetTraderWealthProfile().stockVariety
end

function Config.GetBudgetRange()
    local p = Config.GetTraderWealthProfile()
    local gw = rawget(DTCommon, "MarketSenseGateway")
    local scale = (gw and type(gw.GetPriceScaleFactor) == "function")
        and (tonumber(gw.GetPriceScaleFactor()) or 1.0) or 1.0
    if scale <= 0 then scale = 1.0 end
    local lo = math.max(100, math.floor(p.startingWPMin * 0.45 * scale + 0.5))
    local hi = math.max(lo, math.floor(p.startingWPMax * 0.45 * scale + 0.5))
    return lo, hi
end

function Config.GetInitialSettlementCount()
    return readInt("InitialSettlementCount", 2, 24, Config.DEFAULTS.InitialSettlementCount)
end

function Config.IsSeparateTraderPool()
    return readBool("SeparateTraderPool", Config.DEFAULTS.SeparateTraderPool)
end

function Config.GetTraderBuyStrictnessLevel()
    return readInt("TraderBuyStrictness", 1, 3, Config.DEFAULTS.TraderBuyStrictness)
end

function Config.GetTraderBuyStrictness()
    local level = Config.GetTraderBuyStrictnessLevel()
    return Config.STRICTNESS_LABELS[level] or "realistic"
end

function Config.GetModdedItemMixPercent()
    return readInt("ModdedItemMixPercent", 0, 80, Config.DEFAULTS.ModdedItemMixPercent)
end

function Config.ShouldEnforceRendezvousWillingness()
    return readBool("EnforceRendezvousWillingness", Config.DEFAULTS.EnforceRendezvousWillingness)
end

function Config.ShouldBroadcastPlayerNamesInMarketNews()
    return true
end

return Config
