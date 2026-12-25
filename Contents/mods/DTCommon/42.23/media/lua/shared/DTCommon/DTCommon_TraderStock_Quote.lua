-- Quote calculation, record condition scaling, and marginal batch quoting
-- for DTCommon.TraderStock. Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
DTCommon.TraderStock = DTCommon.TraderStock or {}
local Stock = DTCommon.TraderStock
local I = Stock.Internal or {}

local NO_ARBITRAGE_RATIO = I.NO_ARBITRAGE_RATIO or 0.92
local MIN_CATEGORY_MOD = I.MIN_CATEGORY_MOD or -0.35
local MAX_CATEGORY_MOD = I.MAX_CATEGORY_MOD or 0.55

local function hasBit(flags, bit)
    if type(flags) ~= "number" or flags <= 0 then return false end
    return (math.floor(flags / bit) % 2) == 1
end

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
    local audit = I.tradeAudit()
    local auditEnabled = I.auditIsEnabled(audit)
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
        local result = I.unavailable(price.fullType, "operation_not_supported")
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

return Stock
