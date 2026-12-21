DTCommon = DTCommon or {}
DTCommon.TraderStock = DTCommon.TraderStock or {}

local Stock = DTCommon.TraderStock
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local Storage = DTCommon.Storage
local Support = DTCommon.TraderSupport
local MarketGateway = DTCommon.MarketSenseGateway
    or require "DTCommon/DTCommon_MarketSenseGateway"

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

local NO_ARBITRAGE_RATIO = 0.92
local MIN_CATEGORY_MOD = -0.35
local MAX_CATEGORY_MOD = 0.55

local function hasBit(flags, bit)
    if type(flags) ~= "number" or flags <= 0 then return false end
    return (math.floor(flags / bit) % 2) == 1
end

-- Compute concrete value scaling for a trader-held PsychopatzInventory record
-- carrying FLAG_CONDITION (1), FLAG_USED_DELTA (2), FLAG_FOOD (32), or FLAG_FLUID (1024).
function Stock.ComputeRecordFactor(itemRecord)
    if type(itemRecord) ~= "table" then return 1.0 end
    local flags = tonumber(itemRecord[3]) or 0
    local state = type(itemRecord[5]) == "table" and itemRecord[5] or nil
    if flags <= 0 or not state then return 1.0 end
    local factor = 1.0
    if hasBit(flags, 1) then
        local cond = tonumber(state.condition)
        local condMax = tonumber(state.conditionMax)
        if condMax and condMax > 0 and cond ~= nil and cond < condMax then
            factor = factor * math.max(0.05, math.min(1.0, cond / condMax))
        end
    end
    if hasBit(flags, 2) then
        local delta = tonumber(state.usedDelta)
        if delta ~= nil and delta >= 0 and delta < 0.999 then
            factor = factor * math.max(0.05, math.min(1.0, delta))
        end
    end
    if hasBit(flags, 1024) then
        local amount = tonumber(state.fluidAmount)
        local cap = tonumber(state.fluidCapacity)
        if cap and cap > 0 and amount ~= nil and amount < cap then
            factor = factor * math.max(0.10, math.min(1.0, amount / cap))
        end
        if state.tainted == true or state.fluidTainted == true or state.poison == true then
            factor = factor * 0.15
        end
    end
    if hasBit(flags, 32) then
        if state.rotten == true or state.poison == true then
            factor = factor * 0.15
        end
    end
    return math.max(0.05, math.min(1.5, factor))
end

local function resolveSpecialtyMargin(operation, category, pricingContext)
    local rawSpec = type(pricingContext) == "table" and pricingContext.specialty or nil
    if not rawSpec then
        return (operation == DTCommon.OP_SELL) and 0.50 or 1.00, 1.00
    end
    local spec = type(rawSpec) == "table" and rawSpec or nil
    if not spec and type(rawSpec) == "string" then
        local reg = rawget(DTCommon, "TraderArchetypes")
        if reg and type(reg.Get) == "function" then
            spec = reg.Get(rawSpec)
        end
    end
    if not spec then
        return (operation == DTCommon.OP_SELL) and 0.50 or 1.00, 1.00
    end
    local isAffinity = false
    if category and type(spec.categories) == "table" then
        for i = 1, #spec.categories do
            if spec.categories[i] == category then
                isAffinity = true
                break
            end
        end
    end
    local buyMargin = isAffinity and math.max(1.00, math.min(1.18, tonumber(spec.buySpread) or 1.00)) or 1.15
    local sellMargin = isAffinity and math.max(0.40, math.min(0.85, tonumber(spec.affinityBuyback) or 0.68)) or 0.40
    if operation == DTCommon.OP_SELL then
        return sellMargin, buyMargin
    end
    return buyMargin, buyMargin
end

function Stock.Quote(fullType, operation, inventoryItem, pricingContext)
    local price = Stock.Price(fullType, inventoryItem)
    local audit = tradeAudit()
    local auditEnabled = auditIsEnabled(audit)
    local pricing = rawget(DTCommon, "MarketPricing")
    local flowMod = rawget(DTCommon, "ItemFlow")
    local itemContext
    local commercialBase
    local commercialMargin
    local pairedBuyMargin
    local relationshipFactor
    local marketModifier
    local eventPriceMultiplier
    local itemFlowMultiplier
    local priceBeforeRounding
    local unitPrice
    operation = string.upper(tostring(operation or DTCommon.OP_BUY))
    if not price.ok then
        if auditEnabled and type(audit.RecordQuote) == "function" then
            audit.RecordQuote(fullType, operation, price)
        end
        return price
    end
    if operation ~= DTCommon.OP_SELL and operation ~= DTCommon.OP_BUY then
        local result = unavailable(price.fullType, "operation_not_supported")
        if auditEnabled and type(audit.RecordQuote) == "function" then
            audit.RecordQuote(fullType, operation, result)
        end
        return result
    end
    local modifier = pricingContext
        and tonumber(pricingContext.relationshipModifier) or 0
    if not modifier or modifier ~= modifier then modifier = 0 end
    modifier = math.max(-0.25, math.min(0.25, modifier))
    relationshipFactor = operation == DTCommon.OP_BUY
        and (1 - modifier) or (1 + modifier)
    itemContext = {
        marketModifier = 0,
        eventPriceMultiplier = 1,
        eventCount = 0,
        itemFlow = 0,
        itemFlowNorm = 4,
        itemFlowMultiplier = 1,
    }
    if pricing and type(pricing.GetItemContext) == "function" then
        local ok
        local resolved
        ok, resolved = pcall(pricing.GetItemContext, fullType,
            pricingContext)
        if ok and type(resolved) == "table" then itemContext = resolved end
    end
    commercialMargin, pairedBuyMargin = resolveSpecialtyMargin(operation, itemContext.category, pricingContext)
    if operation == DTCommon.OP_SELL then
        local marginOverride = type(pricingContext) == "table" and tonumber(pricingContext._buybackMarginOverride) or nil
        if marginOverride and marginOverride == marginOverride and marginOverride > 0 then
            commercialMargin = marginOverride
        end
        if itemContext.wantedMatch == true then
            commercialMargin = math.max(commercialMargin, 0.90)
        end
    end
    if operation == DTCommon.OP_SELL then
        commercialBase = math.max(1, math.floor(price.intrinsicPrice * commercialMargin))
    else
        commercialBase = price.intrinsicPrice * commercialMargin
    end
    marketModifier = tonumber(itemContext.marketModifier) or 0
    marketModifier = math.max(MIN_CATEGORY_MOD, math.min(MAX_CATEGORY_MOD, marketModifier))
    eventPriceMultiplier = tonumber(itemContext.eventPriceMultiplier) or 1
    if eventPriceMultiplier ~= eventPriceMultiplier then
        eventPriceMultiplier = 1
    end
    eventPriceMultiplier = math.max(0, math.min(4, eventPriceMultiplier))
    local flowOffset = (type(pricingContext) == "table" and tonumber(pricingContext._flowOffset)) or 0
    local effectiveFlow = (tonumber(itemContext.itemFlow) or 0) + flowOffset
    if flowOffset ~= 0 and flowMod and type(flowMod.Multiplier) == "function" then
        itemFlowMultiplier = flowMod.Multiplier(effectiveFlow)
    else
        itemFlowMultiplier = tonumber(itemContext.itemFlowMultiplier) or 1
    end
    if itemFlowMultiplier ~= itemFlowMultiplier or itemFlowMultiplier <= 0 then
        itemFlowMultiplier = 1
    end
    local traitMultiplier = 1
    if pricing and type(pricing.ComputeTraitPriceMultiplier) == "function"
        and type(pricingContext) == "table"
        and (pricingContext.traderTraits ~= nil or pricingContext.playerTraits ~= nil)
    then
        local side = (operation == DTCommon.OP_SELL) and "sell" or "buy"
        traitMultiplier = tonumber(pricing.ComputeTraitPriceMultiplier(
            pricingContext.traderTraits,
            pricingContext.playerTraits,
            side,
            itemContext.isRare == true,
            itemContext.isUtility == true
        )) or 1
    end
    local baseFactorWithoutFlow = (1 + marketModifier) * eventPriceMultiplier * traitMultiplier
    local baseWithoutFlow = commercialBase * baseFactorWithoutFlow * relationshipFactor
    local buyBaseWithoutFlow = price.intrinsicPrice * pairedBuyMargin * baseFactorWithoutFlow * (1 - modifier)
    local combinedFactor = baseFactorWithoutFlow * itemFlowMultiplier
    priceBeforeRounding = commercialBase * combinedFactor * relationshipFactor
    unitPrice = math.max(1, math.floor(priceBeforeRounding + 0.5))
    -- Hard same-trader no-arbitrage invariant: sell <= floor(buy * 0.92)
    local allowArbitrage = type(pricingContext) == "table" and pricingContext.allowArbitrage == true
    if operation == DTCommon.OP_SELL and not allowArbitrage then
        local pairedBuy = math.max(1, math.floor((buyBaseWithoutFlow * itemFlowMultiplier) + 0.5))
        local cap = math.max(1, math.floor(pairedBuy * NO_ARBITRAGE_RATIO))
        if unitPrice > cap then unitPrice = cap end
    end
    price.operation = operation
    price.unitPrice = math.max(1, unitPrice)
    price.baseWithoutFlow = baseWithoutFlow
    price.buyBaseWithoutFlow = buyBaseWithoutFlow
    price.relationshipModifier = modifier
    price.commercialMargin = commercialMargin
    price.pairedBuyMargin = pairedBuyMargin
    price.marketModifier = marketModifier
    price.marketCategory = itemContext.category
    price.marketSupply = itemContext.marketSupply
    price.marketDemand = itemContext.marketDemand
    price.effectiveSupply = itemContext.effectiveSupply
    price.effectiveDemand = itemContext.effectiveDemand
    price.marketPressure = itemContext.marketPressure or 0
    price.marketApplied = itemContext.marketApplied == true
    price.marketRevision = itemContext.marketRevision
    price.eventRevision = itemContext.eventRevision
    price.availabilityMultiplier = itemContext.availabilityMultiplier or 1
    price.eventPriceMultiplier = eventPriceMultiplier
    price.itemFlow = effectiveFlow
    price.itemFlowNorm = itemContext.itemFlowNorm or 4
    price.itemFlowMultiplier = itemFlowMultiplier
    price.wantedMatch = itemContext.wantedMatch == true
    price.eventCount = itemContext.eventCount or 0
    price.activeEventCount = itemContext.activeEventCount or 0
    price.settlementID = itemContext.settlementID
    price.explanation = {
        fullType = price.fullType,
        operation = operation,
        settlementID = itemContext.settlementID,
        marketRevision = itemContext.marketRevision,
        eventRevision = itemContext.eventRevision,
        marketCategory = itemContext.category,
        intrinsicPrice = price.intrinsicPrice,
        commercialMargin = commercialMargin,
        commercialBase = commercialBase,
        relationshipModifier = modifier,
        relationshipFactor = relationshipFactor,
        marketSupply = itemContext.marketSupply,
        marketDemand = itemContext.marketDemand,
        effectiveSupply = itemContext.effectiveSupply,
        effectiveDemand = itemContext.effectiveDemand,
        marketPressure = itemContext.marketPressure or 0,
        marketModifier = marketModifier,
        marketFactor = 1 + marketModifier,
        itemFlow = effectiveFlow,
        itemFlowMultiplier = itemFlowMultiplier,
        wantedMatch = itemContext.wantedMatch == true,
        availabilityMultiplier = itemContext.availabilityMultiplier or 1,
        eventPriceMultiplier = eventPriceMultiplier,
        eventCount = itemContext.eventCount or 0,
        activeEventCount = itemContext.activeEventCount or 0,
        priceBeforeRounding = priceBeforeRounding,
        unitPrice = price.unitPrice,
        reason = itemContext.reason,
    }
    if auditEnabled and type(audit.RecordQuote) == "function" then
        audit.RecordQuote(fullType, operation, price)
    end
    return price
end

-- Exact marginal batch quote: selling/buying 1xQ matches Q sequential single-unit quotes.
function Stock.QuoteBatch(fullType, operation, quantity, inventoryItem, pricingContext)
    local qty = math.max(1, math.floor(tonumber(quantity) or 1))
    local op = string.upper(tostring(operation or DTCommon.OP_BUY))
    local first = Stock.Quote(fullType, op, inventoryItem, pricingContext)
    if not first.ok then return first end
    if qty == 1 then
        first.quantity = 1
        first.totalPrice = first.unitPrice
        return first
    end
    local flowMod = rawget(DTCommon, "ItemFlow")
    if not flowMod or type(flowMod.Multiplier) ~= "function" then
        first.quantity = qty
        first.totalPrice = first.unitPrice * qty
        return first
    end
    local baseFlow = tonumber(first.itemFlow) or 0
    local norm = flowMod.ComputeNorm(first.itemFlowNorm)
    local step = ((op == DTCommon.OP_SELL) and 1 or -1) / norm
    local baseWithoutFlow = tonumber(first.baseWithoutFlow)
        or ((first.intrinsicPrice * first.commercialMargin)
            * (1 + first.marketModifier) * first.eventPriceMultiplier
            * (op == DTCommon.OP_BUY and (1 - first.relationshipModifier) or (1 + first.relationshipModifier)))
    local buyBaseWithoutFlow = tonumber(first.buyBaseWithoutFlow)
        or ((first.intrinsicPrice * (first.pairedBuyMargin or 1.0))
            * (1 + first.marketModifier) * first.eventPriceMultiplier
            * (1 - first.relationshipModifier))
    local allowArbitrage = type(pricingContext) == "table" and pricingContext.allowArbitrage == true
    local total = 0
    local f = baseFlow
    for _ = 1, qty do
        local fm = flowMod.Multiplier(f)
        local u = math.max(1, math.floor((baseWithoutFlow * fm) + 0.5))
        if op == DTCommon.OP_SELL and not allowArbitrage then
            local pb = math.max(1, math.floor((buyBaseWithoutFlow * fm) + 0.5))
            local cap = math.max(1, math.floor(pb * NO_ARBITRAGE_RATIO))
            if u > cap then u = cap end
        end
        total = total + u
        f = f + step
    end
    first.quantity = qty
    first.totalPrice = total
    first.unitPrice = math.max(1, math.floor((total / qty) + 0.5))
    first.endItemFlow = f
    return first
end

-- Client-safe marginal batch total estimator over compact snapshot row fields.
-- Matches server ExecuteTradeBasket / QuoteBatch to the exact dollar in SP & MP
-- without transmitting server-only pricingContext over the wire.
function Stock.EstimateBatchTotalFromSnapshotRow(metaRow, side, quantity)
    local qty = math.max(0, math.floor(tonumber(quantity) or 0))
    if qty <= 0 or type(metaRow) ~= "table" then return 0 end
    local unit = math.max(0, math.floor(tonumber(metaRow.unitPrice) or 0))
    if qty == 1 then return unit end
    local flowMod = rawget(DTCommon, "ItemFlow")
    local baseWithoutFlow = tonumber(metaRow.quoteBaseUnit)
    if not flowMod or type(flowMod.Multiplier) ~= "function" or not baseWithoutFlow or baseWithoutFlow <= 0 then
        return qty * unit
    end
    local isSell = string.lower(tostring(side or "buy")) == "sell"
    local baseFlow = tonumber(metaRow.itemFlow) or 0
    local norm = flowMod.ComputeNorm(metaRow.itemFlowNorm)
    local step = (isSell and 1 or -1) / norm
    local buyBase = tonumber(metaRow.pairedBuyBaseUnit)
    local total = 0
    local f = baseFlow
    for _ = 1, qty do
        local fm = flowMod.Multiplier(f)
        local u = math.max(1, math.floor((baseWithoutFlow * fm) + 0.5))
        if isSell and buyBase and buyBase > 0 then
            local pb = math.max(1, math.floor((buyBase * fm) + 0.5))
            local cap = math.max(1, math.floor(pb * NO_ARBITRAGE_RATIO))
            if u > cap then u = cap end
        end
        total = total + u
        f = f + step
    end
    local rf = tonumber(metaRow.recordFactor)
    if not isSell and rf and rf ~= 1.0 then
        total = math.max(qty, math.floor((total * rf) + 0.5))
    end
    return total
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
    return store
end

function Stock.SaveAndTransmit()
    Storage.Touch()
    Storage.Transmit()
end

local function computeSellUnitPriceFromBuyQuote(buyQuote, recordFactor)
    local rf = tonumber(recordFactor) or 1.0
    local scaledIntrinsic = math.max(1, math.floor((buyQuote.intrinsicPrice * rf) + 0.5))
    local sellMargin = 0.50
    if buyQuote.pairedBuyMargin then
        sellMargin = (buyQuote.wantedMatch == true) and 0.90 or ((buyQuote.pairedBuyMargin > 1.09) and 0.40 or 0.68)
    end
    local commercialBase = math.max(1, math.floor(scaledIntrinsic * sellMargin))
    local modifier = tonumber(buyQuote.relationshipModifier) or 0
    if modifier ~= modifier then modifier = 0 end
    modifier = math.max(-0.25, math.min(0.25, modifier))
    local relationshipFactor = 1 + modifier
    local marketModifier = tonumber(buyQuote.marketModifier) or 0
    marketModifier = math.max(MIN_CATEGORY_MOD, math.min(MAX_CATEGORY_MOD, marketModifier))
    local eventPriceMultiplier = tonumber(buyQuote.eventPriceMultiplier) or 1
    if eventPriceMultiplier ~= eventPriceMultiplier then eventPriceMultiplier = 1 end
    eventPriceMultiplier = math.max(0, math.min(4, eventPriceMultiplier))
    local itemFlowMultiplier = tonumber(buyQuote.itemFlowMultiplier) or 1
    if itemFlowMultiplier ~= itemFlowMultiplier or itemFlowMultiplier <= 0 then itemFlowMultiplier = 1 end
    local raw = commercialBase * (1 + marketModifier)
        * eventPriceMultiplier * itemFlowMultiplier * relationshipFactor
    local sellPrice = math.max(1, math.floor(raw + 0.5))
    local pairedBuy = math.max(1, math.floor((buyQuote.unitPrice * rf) + 0.5))
    local cap = math.max(1, math.floor(pairedBuy * NO_ARBITRAGE_RATIO))
    if sellPrice > cap then sellPrice = cap end
    return sellPrice
end

function Stock.SnapshotItems(record, existingStore, pricingContext)
    local store = existingStore
    local reason
    local audit = tradeAudit()
    local auditEnabled = auditIsEnabled(audit)
    if not store then store, reason = Storage.LoadInventory(record) end
    if not store then return {}, reason end
    local items = {}
    local scanned = 0
    local accepted = 0
    local iterator = store:iterate()
    local itemRecord = iterator()
    while itemRecord do
        local fullType = Inventory.getItemFullType(itemRecord[1])
        if fullType then
            scanned = scanned + 1
            local recordFactor = Stock.ComputeRecordFactor(itemRecord)
            local buyQuote = Stock.Quote(fullType, DTCommon.OP_BUY, nil,
                pricingContext)
            if buyQuote.ok then
                local unitBuy = math.max(1, math.floor((buyQuote.unitPrice * recordFactor) + 0.5))
                if auditEnabled then
                    local sellQuote = Stock.Quote(fullType, DTCommon.OP_SELL, nil,
                        pricingContext)
                    if sellQuote.ok then
                        local unitSell = math.max(1, math.floor((sellQuote.unitPrice * recordFactor) + 0.5))
                        local cap = math.max(1, math.floor(unitBuy * NO_ARBITRAGE_RATIO))
                        if unitSell > cap then unitSell = cap end
                        accepted = accepted + 1
                        items[#items + 1] = {
                            fullType = tostring(fullType),
                            quantity = math.max(1, math.floor(tonumber(itemRecord[2]) or 1)),
                            unitPrice = unitBuy,
                            sellPrice = unitSell,
                            availabilityMultiplier = buyQuote.availabilityMultiplier,
                            marketModifier = buyQuote.marketModifier,
                            eventPriceMultiplier = buyQuote.eventPriceMultiplier,
                            itemFlow = buyQuote.itemFlow,
                            itemFlowNorm = buyQuote.itemFlowNorm,
                            itemFlowMultiplier = buyQuote.itemFlowMultiplier,
                            quoteBaseUnit = buyQuote.baseWithoutFlow,
                            wantedMatch = buyQuote.wantedMatch == true,
                            recordFactor = recordFactor ~= 1.0 and recordFactor or nil,
                            buyExplanation = buyQuote.explanation,
                            sellExplanation = sellQuote.explanation,
                        }
                    end
                else
                    accepted = accepted + 1
                    items[#items + 1] = {
                        fullType = tostring(fullType),
                        quantity = math.max(1, math.floor(tonumber(itemRecord[2]) or 1)),
                        unitPrice = unitBuy,
                        sellPrice = computeSellUnitPriceFromBuyQuote(buyQuote, recordFactor),
                        availabilityMultiplier = buyQuote.availabilityMultiplier,
                        marketModifier = buyQuote.marketModifier,
                        eventPriceMultiplier = buyQuote.eventPriceMultiplier,
                        itemFlow = buyQuote.itemFlow,
                        itemFlowNorm = buyQuote.itemFlowNorm,
                        itemFlowMultiplier = buyQuote.itemFlowMultiplier,
                        quoteBaseUnit = buyQuote.baseWithoutFlow,
                        wantedMatch = buyQuote.wantedMatch == true,
                        recordFactor = recordFactor ~= 1.0 and recordFactor or nil,
                    }
                end
            end
        end
        itemRecord = iterator()
    end
    if auditEnabled and type(audit.RecordScan) == "function" then
        audit.RecordScan("trader_stock", scanned, accepted, #items)
    end
    return items
end

-- Build player-side sell rows independently from trader stock membership.  The
-- wire projection contains only primitive identity and quote data; concrete
-- InventoryItem objects never cross the client boundary.
function Stock.SnapshotSellRows(physical, pricingContext, itemFilter)
    local rows = {}
    local byKey = {}
    local audit = tradeAudit()
    local auditEnabled = auditIsEnabled(audit)
    local hasFilter = type(itemFilter) == "function"
    local appetite = rawget(DTCommon, "TraderAppetite")
    local traderRecord = type(pricingContext) == "table" and pricingContext.traderRecord or nil
    local traderStore = type(pricingContext) == "table" and pricingContext.traderStore or nil
    local useAppetite = appetite ~= nil and type(appetite.Evaluate) == "function"
        and (traderRecord ~= nil or (type(pricingContext) == "table" and pricingContext.enforceAppetite == true))
    local scanned = 0
    local eligible = 0
    local accepted = 0
    local slowItem = ""
    local slowMs = 0
    local iterator
    local item
    if not physical or type(physical.iterate) ~= "function" then
        return rows, "inventory_unavailable"
    end
    local function clockMs()
        if type(getTimestampMs) == "function" then
            local ok, v = pcall(getTimestampMs)
            if ok and tonumber(v) then return tonumber(v) end
        end
        return 0
    end
    iterator = physical:iterate()
    item = iterator()
    while item do
        scanned = scanned + 1
        local fullType = tostring(itemValue(item, "getFullType", "") or "")
        local itemID = tostring(itemValue(item, "getID", "") or "")
        if fullType ~= "" and itemID ~= "" and not isCurrency(fullType)
            and (not hasFilter or itemFilter(item, fullType) == true)
        then
            eligible = eligible + 1
            local tItem0 = clockMs()
            local quote = Stock.Quote(fullType, DTCommon.OP_SELL, item,
                pricingContext)
            local verdict = nil
            if useAppetite then
                verdict = appetite.Evaluate(traderRecord, traderStore, fullType, item, pricingContext, {
                    wantedMatch = quote.wantedMatch == true,
                    itemFlow = quote.itemFlow,
                    eventPriceMultiplier = quote.eventPriceMultiplier,
                })
            end
            local dtItem = math.max(0, clockMs() - tItem0)
            if dtItem > slowMs then
                slowMs = dtItem
                slowItem = fullType
            end
            local quantity = math.max(1, math.floor(
                tonumber(itemValue(item, "getCount", 1)) or 1))
            if verdict and verdict.refused == true then
                local rKey = fullType .. "\031REFUSED\031" .. tostring(verdict.reason or "Refused")
                local row = byKey[rKey]
                if not row then
                    row = {
                        fullType = fullType,
                        itemIDs = {},
                        itemIDQuantities = {},
                        quantity = 0,
                        unitPrice = 0,
                        refused = true,
                        refusedReason = tostring(verdict.reason or "Refused"),
                        refusedCode = verdict.reasonCode,
                        appetiteTier = "REFUSED",
                        maxAcceptQty = 0,
                    }
                    byKey[rKey] = row
                    rows[#rows + 1] = row
                end
                row.itemIDs[#row.itemIDs + 1] = itemID
                row.itemIDQuantities[#row.itemIDQuantities + 1] = quantity
                row.quantity = row.quantity + quantity
            elseif quote.ok then
                if verdict and verdict.buybackMult and tonumber(verdict.buybackMult)
                    and math.abs(tonumber(verdict.buybackMult) - (tonumber(quote.commercialMargin) or 0)) > 0.0001
                    and type(pricingContext) == "table"
                then
                    local prevOverride = pricingContext._buybackMarginOverride
                    pricingContext._buybackMarginOverride = tonumber(verdict.buybackMult)
                    local requoted = Stock.Quote(fullType, DTCommon.OP_SELL, item, pricingContext)
                    pricingContext._buybackMarginOverride = prevOverride
                    if requoted and requoted.ok then
                        quote = requoted
                    end
                end
                local unitPrice = quote.unitPrice
                accepted = accepted + 1
                local key = fullType .. "\031" .. tostring(unitPrice)
                local row = byKey[key]
                if not row then
                    row = {
                        fullType = fullType,
                        itemIDs = {},
                        itemIDQuantities = {},
                        quantity = 0,
                        unitPrice = unitPrice,
                        availabilityMultiplier = quote.availabilityMultiplier,
                        marketModifier = quote.marketModifier,
                        eventPriceMultiplier = quote.eventPriceMultiplier,
                        itemFlow = quote.itemFlow,
                        itemFlowNorm = quote.itemFlowNorm,
                        itemFlowMultiplier = quote.itemFlowMultiplier,
                        quoteBaseUnit = quote.baseWithoutFlow,
                        pairedBuyBaseUnit = quote.buyBaseWithoutFlow,
                        wantedMatch = quote.wantedMatch == true or (verdict ~= nil and verdict.tier == "WANTED"),
                        appetiteTier = verdict and verdict.tier or nil,
                        maxAcceptQty = verdict and verdict.maxAcceptQty or nil,
                    }
                    if auditEnabled then
                        row.explanation = quote.explanation
                    end
                    byKey[key] = row
                    rows[#rows + 1] = row
                end
                row.itemIDs[#row.itemIDs + 1] = itemID
                row.itemIDQuantities[#row.itemIDQuantities + 1] = quantity
                row.quantity = row.quantity + quantity
            end
        end
        item = iterator()
    end
    Stock.LastSellScanStats = {
        scanned = scanned,
        eligible = eligible,
        accepted = accepted,
        rows = #rows,
        slowItem = slowItem,
        slowMs = slowMs,
    }
    if auditEnabled and type(audit.RecordScan) == "function" then
        audit.RecordScan("player_sell_rows", scanned, accepted, #rows)
    end
    return rows
end

return Stock
