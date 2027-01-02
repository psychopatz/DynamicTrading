local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

DTCommon.VERSION = 1
DTCommon.MOD_ID = "DTCommon"
-- Short, reserved Dynamic Trading namespace for cross-module identifiers.
-- Keep the namespace in the shared contract so adopters never need to repeat
-- the former `dynamictrading.*` strings or guess the canonical profile ID.
DTCommon.NAMESPACE = "DT"
DTCommon.TRADER_PROFILE_ID = "DT.trader"
DTCommon.TRADER_PROFILE_SOURCE = "DynamicTrading"
DTCommon.TRADER_NAMESPACE = "DT.trader"
DTCommon.TRADE_CAPABILITY = "DT.trade"
DTCommon.TRADE_ACTION_ID = "DT.trade"
DTCommon.REFERRAL_ACTION_ID = "DT.referral"
DTCommon.RUMORS_ACTION_ID = "DT.rumors"
DTCommon.PRESET_EXTENSION = "DT.preset"
DTCommon.TRADER_PRESET_EXTENSION = "DT.traderPreset"
DTCommon.MODDATA_KEY = "DTCommon.Traders"
DTCommon.MARKET_MODDATA_KEY = "DTCommon.SettlementMarkets"
DTCommon.EVENT_MODDATA_KEY = "DTCommon.MarketEvents"
DTCommon.MONEY_FULL_TYPE = "Base.Money"
-- Degraded fallback labels only. Optional representation adapters may
-- provide a more specific canonical display name and role presentation.
DTCommon.DEFAULT_TRADER_NAME = "Caravan Trader"
DTCommon.DEFAULT_TRADER_ROLE = "trader"
DTCommon.DEFAULT_CARAVAN_ID = "debug_caravan"
DTCommon.OP_BUY = "BUY"
DTCommon.OP_SELL = "SELL"
DTCommon.STATUS_READY = "READY"
DTCommon.STATUS_AWAY = "AWAY"
DTCommon.STATUS_RETIRED = "RETIRED"
-- Single source of truth for DTAbstract nearby encounter radii (1 tile = 1 m).
DTCommon.NEARBY_DETECTION_RADIUS = 40
DTCommon.NEARBY_WARN_RADIUS = 40
DTCommon.NEARBY_EXIT_RADIUS = 50
DTCommon.NEARBY_REENTRY_COOLDOWN_SECONDS = 15

-- Shared bounded-text & positive-integer helpers (folded from DTCommon_TraderSupport.lua).
DTCommon.TraderSupport = DTCommon.TraderSupport or {}
local Support = DTCommon.TraderSupport

function Support.Bounded(value, maximum)
    value = tostring(value or "")
    maximum = tonumber(maximum) or 128
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

function Support.PositiveInteger(value, fallback, maximum)
    value = math.floor(tonumber(value) or fallback or 1)
    if value < 1 then value = 1 end
    if maximum and value > maximum then value = maximum end
    return value
end

-- Canonical structured logger for DynamicTrading (delegates to PsychopatzCore.Log).
function DTCommon.LogRaw(message)
    local coreLog = PsychopatzCore and PsychopatzCore.Log or nil
    if not coreLog then
        local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Log")
        if type(mod) == "table" then coreLog = mod end
    end
    if coreLog and type(coreLog.Raw) == "function" then
        coreLog.Raw(message)
    end
end

function DTCommon.Log(level, message)
    local coreLog = PsychopatzCore and PsychopatzCore.Log or nil
    if not coreLog then
        local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Log")
        if type(mod) == "table" then coreLog = mod end
    end
    if coreLog and type(coreLog.Emit) == "function" then
        coreLog.Emit("DT", tostring(level or "INFO"), tostring(message or ""))
    end
end

return DTCommon
