DTCommon = DTCommon or {}
DTCommon.TraderStock = DTCommon.TraderStock or {}

local Stock = DTCommon.TraderStock
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local Storage = DTCommon.Storage
local Support = DTCommon.TraderSupport

local function tradeAudit()
    local audit = rawget(DTCommon, "TradeAudit")
    return type(audit) == "table" and audit or nil
end

local function auditIsEnabled(audit)
    return audit and type(audit.IsEnabled) == "function"
        and audit.IsEnabled() == true
end

local function recordPrice(audit, enabled, fullType, inventoryItem,
    result, details)
    if enabled and audit and type(audit.RecordPrice) == "function" then
        audit.RecordPrice(fullType, inventoryItem, result, details)
    end
    return result
end

local function unavailable(fullType, reason)
    return {
        ok = false,
        status = "UNAVAILABLE",
        reason = reason,
        fullType = fullType,
    }
end

local function finitePositive(value)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge
        or value == -math.huge or value <= 0
    then
        return nil
    end
    return math.floor(value)
end

local function isCurrency(fullType)
    return tostring(fullType or "") == tostring(DTCommon.MONEY_FULL_TYPE)
        or tostring(fullType or "") == "Base.MoneyBundle"
end

local function itemValue(item, method, fallback)
    local fn = item and item[method]
    local ok
    local value
    if type(fn) ~= "function" then return fallback end
    ok, value = pcall(fn, item)
    if not ok or value == nil then return fallback end
    return value
end

local Internal = Stock.Internal or {}
Stock.Internal = Internal
Internal.NO_ARBITRAGE_RATIO = 0.92
Internal.MIN_CATEGORY_MOD = -0.35
Internal.MAX_CATEGORY_MOD = 0.55
Internal.tradeAudit = tradeAudit
Internal.auditIsEnabled = auditIsEnabled
Internal.recordPrice = recordPrice
Internal.unavailable = unavailable
Internal.finitePositive = finitePositive
Internal.isCurrency = isCurrency
Internal.itemValue = itemValue

-- The only price boundary used by DynamicTrading.  MarketSense owns both the
-- definition classification and concrete-instance valuation; DTCommon only
-- validates the returned primitive and applies its trade margin below.
function Stock.Price(fullType, inventoryItem)
    local api = rawget(_G, "MarketSense")
    local audit = tradeAudit()
    local auditEnabled = auditIsEnabled(audit)
    local details
    local ok
    local price
    local timer
    fullType = tostring(fullType or "")
    if fullType == "" then
        return recordPrice(audit, auditEnabled, fullType, inventoryItem,
            unavailable(fullType, "item_required"), nil)
    end
    if isCurrency(fullType) then
        return recordPrice(audit, auditEnabled, fullType, inventoryItem,
            unavailable(fullType, "currency_not_tradeable"), nil)
    end
    if type(api) ~= "table" then
        return recordPrice(audit, auditEnabled, fullType, inventoryItem,
            unavailable(fullType, "marketsense_unavailable"), nil)
    end
    if audit and type(audit.BeginTimer) == "function" then
        timer = audit.BeginTimer(audit.METRIC_MARKETSENSE_PRICE)
    end
    if inventoryItem ~= nil then
        if type(api.GetPriceDetailsForInstance) ~= "function" then
            if timer and type(audit.FinishTimer) == "function" then
                audit.FinishTimer(audit.METRIC_MARKETSENSE_PRICE, timer)
            end
            return recordPrice(audit, auditEnabled, fullType, inventoryItem,
                unavailable(fullType, "instance_price_api_unavailable"), nil)
        end
        ok, details = pcall(
            api.GetPriceDetailsForInstance,
            fullType,
            inventoryItem,
            auditEnabled
        )
    else
        if type(api.GetPriceDetails) ~= "function" then
            if timer and type(audit.FinishTimer) == "function" then
                audit.FinishTimer(audit.METRIC_MARKETSENSE_PRICE, timer)
            end
            return recordPrice(audit, auditEnabled, fullType, inventoryItem,
                unavailable(fullType, "definition_price_api_unavailable"), nil)
        end
        ok, details = pcall(api.GetPriceDetails, fullType, auditEnabled)
    end
    if timer and type(audit.FinishTimer) == "function" then
        audit.FinishTimer(audit.METRIC_MARKETSENSE_PRICE, timer)
    end
    if not ok or type(details) ~= "table" then
        return recordPrice(audit, auditEnabled, fullType, inventoryItem,
            unavailable(fullType, "price_details_unavailable"), details)
    end
    price = finitePositive(details.price)
    if not price or price < 1 then
        return recordPrice(audit, auditEnabled, fullType, inventoryItem,
            unavailable(fullType, "price_unavailable"), details)
    end
    return recordPrice(audit, auditEnabled, fullType, inventoryItem, {
        ok = true,
        status = "OK",
        fullType = fullType,
        intrinsicPrice = price,
        source = inventoryItem ~= nil and "instance" or "definition",
    }, details)
end

function Stock.EncodeItem(fullType, quantity)
    local item
    if InventoryItemFactory
        and type(InventoryItemFactory.CreateItem) == "function"
    then
        item = InventoryItemFactory.CreateItem(fullType)
    end
    if not item and type(instanceItem) == "function" then
        item = instanceItem(fullType)
    end
    if not item then return nil, "item_type_unavailable" end
    return Inventory.encodeItem(item, quantity)
end

local function seedQuantity(value)
    if Support and type(Support.PositiveInteger) == "function" then
        return Support.PositiveInteger(value, 1, 1000)
    end
    value = tonumber(value)
    if not value or value < 1 then return 1 end
    return math.min(1000, math.floor(value))
end

local function seedCandidates(spec)
    local generator = rawget(DTCommon, "StockGenerator")
    if generator and type(generator.GenerateCandidates) == "function" then
        return generator.GenerateCandidates(spec, Stock.Price)
    end
    return {}
end

function Stock.New(spec)
    local cap = rawget(DTCommon, "TraderCapacity")
    local maxWeight = (type(spec) == "table" and tonumber(spec.maxWeight))
        or (cap and type(cap.ResolveMaxWeight) == "function"
            and cap.ResolveMaxWeight(spec and spec.record or nil, nil, spec))
        or 100
    local store = Inventory.createVirtualInventory({
        authority = "server",
        maxWeight = maxWeight,
    })
    local candidates = seedCandidates(spec)
    for _, candidate in ipairs(candidates) do
        local record = Stock.EncodeItem(
            candidate.fullType,
            seedQuantity(candidate.quantity)
        )
        if record then store:add(record) end
    end
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    if type(spec) == "table" and type(spec.record) == "table"
        and wealthMod and type(wealthMod.UpdateStockWP) == "function"
    then
        wealthMod.UpdateStockWP(spec.record, store)
    end
    return store
end

function Stock.SaveAndTransmit()
    Storage.Touch()
    Storage.Transmit()
end

require "DTCommon/DTCommon_TraderStock_Quote"
require "DTCommon/DTCommon_TraderStock_Snapshot"

return Stock
