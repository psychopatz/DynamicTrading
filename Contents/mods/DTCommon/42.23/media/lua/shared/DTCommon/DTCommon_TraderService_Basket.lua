-- Trade basket preparation, capacity validation, currency handling, and
-- reversible transfer/rollback helpers for DTCommon.TraderService.
-- Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
local Service = DTCommon.TraderService or {}
DTCommon.TraderService = Service
local I = Service.Internal or {}

local MAX_ROWS = 32
local MAX_ITEMS_PER_ROW = 100

local function itemID(item)
    return tostring(I.safeCall(item, "getID", "") or "")
end

local function fullType(item)
    return tostring(I.safeCall(item, "getFullType", "") or "")
end

local function itemQuantity(item)
    return math.max(1, I.integer(I.safeCall(item, "getCount", 1), 1))
end

local function normalizedRows(rows)
    local output = {}
    if type(rows) ~= "table" then return output, nil end
    if #rows > MAX_ROWS then return nil, "too_many_rows" end
    for index = 1, #rows do
        local source = type(rows[index]) == "table" and rows[index] or nil
        local rowFullType = source and I.bounded(source.fullType, 160) or ""
        local rowQuantity = source and I.positive(source.quantity, 100) or nil
        if not source or rowFullType == "" then
            return nil, "item_required"
        end
        if not rowQuantity then return nil, "quantity_invalid" end
        output[#output + 1] = {
            fullType = rowFullType,
            quantity = rowQuantity,
            itemIDs = type(source.itemIDs) == "table" and source.itemIDs or {},
            itemIDQuantities = type(source.itemIDQuantities) == "table"
                and source.itemIDQuantities or {},
        }
    end
    return output, nil
end

local function selectedItem(physical, wantedID, wantedFullType)
    if not physical or type(physical.query) ~= "function" then return nil end
    local matches = physical:query({ predicate = function(item)
        return itemID(item) == wantedID and fullType(item) == wantedFullType
    end })
    if #matches ~= 1 then return nil end
    return matches[1]
end

local function prepareSellRows(physical, player, rows, pricingContext)
    local stockMod = I.getStock()
    local selections = {}
    local seenIDs = {}
    local flowOffsets = {}
    local acceptedCounts = {}
    local appetite = rawget(DTCommon, "TraderAppetite")
    local traderRecord = type(pricingContext) == "table" and pricingContext.traderRecord or nil
    local traderStore = type(pricingContext) == "table" and pricingContext.traderStore or nil
    local useAppetite = appetite ~= nil and type(appetite.Evaluate) == "function"
        and (traderRecord ~= nil or (type(pricingContext) == "table" and pricingContext.enforceAppetite == true))
    local total = 0
    local prevOffset = type(pricingContext) == "table" and pricingContext._flowOffset or nil
    local function restoreOffset()
        if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
    end
    for rowIndex = 1, #rows do
        local row = rows[rowIndex]
        local ids = row.itemIDs
        local quantities = row.itemIDQuantities
        if #ids < 1 or #ids > MAX_ITEMS_PER_ROW then
            restoreOffset()
            return nil, nil, "item_identity_required"
        end
        if row.quantity ~= #ids then
            restoreOffset()
            return nil, nil, "quantity_identity_mismatch"
        end
        for idIndex = 1, #ids do
            local wantedID = I.bounded(ids[idIndex], 128)
            local requested = quantities[idIndex] ~= nil
                and I.positive(quantities[idIndex], 1) or 1
            if wantedID == "" then restoreOffset(); return nil, nil, "item_identity_required" end
            if requested ~= 1 then restoreOffset(); return nil, nil, "partial_stack_unsupported" end
            if seenIDs[wantedID] then restoreOffset(); return nil, nil, "duplicate_item_identity" end
            seenIDs[wantedID] = true
            local item = selectedItem(physical, wantedID, row.fullType)
            if not item then restoreOffset(); return nil, nil, "item_unavailable" end
            if itemQuantity(item) ~= 1 then restoreOffset(); return nil, nil, "partial_stack_unsupported" end
            local protected = I.itemProtectionReason(player, item)
            if protected then restoreOffset(); return nil, nil, protected end
            if type(pricingContext) == "table" then
                pricingContext._flowOffset = flowOffsets[row.fullType] or 0
            end
            local quote = stockMod.Quote(row.fullType, DTCommon.OP_SELL, item, pricingContext)
            if not quote.ok then restoreOffset(); return nil, nil, quote.reason end
            local unitPrice = quote.unitPrice
            if useAppetite then
                local verdict = appetite.Evaluate(traderRecord, traderStore, row.fullType, item, pricingContext, {
                    wantedMatch = quote.wantedMatch == true,
                    itemFlow = quote.itemFlow,
                    eventPriceMultiplier = quote.eventPriceMultiplier,
                })
                if verdict and verdict.refused == true then
                    restoreOffset()
                    return nil, nil, verdict.reasonCode or "appetite_refused"
                end
                local already = acceptedCounts[row.fullType] or 0
                if verdict and verdict.maxAcceptQty ~= nil and (already + 1) > verdict.maxAcceptQty then
                    restoreOffset()
                    return nil, nil, "appetite_overstocked"
                end
                acceptedCounts[row.fullType] = already + 1
                if verdict and verdict.buybackMult and tonumber(verdict.buybackMult)
                    and math.abs(tonumber(verdict.buybackMult) - (tonumber(quote.commercialMargin) or 0)) > 0.0001
                    and type(pricingContext) == "table"
                then
                    local prevOverride = pricingContext._buybackMarginOverride
                    pricingContext._buybackMarginOverride = tonumber(verdict.buybackMult)
                    local requoted = stockMod.Quote(row.fullType, DTCommon.OP_SELL, item, pricingContext)
                    pricingContext._buybackMarginOverride = prevOverride
                    if requoted and requoted.ok then
                        quote = requoted
                        unitPrice = quote.unitPrice
                    end
                end
            end
            local norm = math.max(1, tonumber(quote.itemFlowNorm) or 4)
            flowOffsets[row.fullType] = (flowOffsets[row.fullType] or 0) + (1 / norm)
            selections[#selections + 1] = {
                item = item,
                itemID = wantedID,
                fullType = row.fullType,
                unitPrice = unitPrice,
                rowIndex = rowIndex,
            }
            total = total + unitPrice
        end
    end
    restoreOffset()
    return selections, total, nil
end

local function prepareBuyRows(stock, rows, pricingContext)
    local stockMod = I.getStock()
    local selections = {}
    local seenTypes = {}
    local total = 0
    for rowIndex = 1, #rows do
        local row = rows[rowIndex]
        if seenTypes[row.fullType] then return nil, nil, "duplicate_stock_identity" end
        seenTypes[row.fullType] = true
        if stock:count(row.fullType) < row.quantity then return nil, nil, "insufficient_stock" end
        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        local tRec = type(pricingContext) == "table" and pricingContext.traderRecord or nil
        local rvActorID = (tRec and ((tRec.ca and tRec.ca.actorID) or tRec.id)) or nil
        local buyerKey = type(pricingContext) == "table" and (pricingContext.socialPlayerKey or pricingContext.playerKey) or nil
        local otherReserved = (rvActorID and rv and type(rv.GetReservedQty) == "function")
            and rv.GetReservedQty(rvActorID, row.fullType, buyerKey) or 0
        if tRec and type(tRec.ca) == "table" and type(tRec.ca.pendingReservedItems) == "table" then
            local pend = tRec.ca.pendingReservedItems
            local ownerKey = tostring(pend.playerKey or "")
            local bKey = tostring(buyerKey or "")
            if ownerKey ~= "" and ownerKey ~= bKey and ownerKey ~= string.gsub(bKey, "^player:", "") and ("player:" .. ownerKey) ~= bKey then
                for _, h in ipairs(pend.items or {}) do
                    if type(h) == "table" and h.fullType == row.fullType then
                        otherReserved = otherReserved + math.max(1, math.floor(tonumber(h.qty) or 1))
                    end
                end
            end
        end
        if otherReserved > 0 and (stock:count(row.fullType) - otherReserved) < row.quantity then
            return nil, nil, "item_reserved_for_other_buyer"
        end
        local quote
        if type(stockMod.QuoteBatch) == "function" then
            quote = stockMod.QuoteBatch(row.fullType, DTCommon.OP_BUY, row.quantity, nil, pricingContext)
        else
            quote = stockMod.Quote(row.fullType, DTCommon.OP_BUY, nil, pricingContext)
        end
        if not quote.ok then return nil, nil, quote.reason end
        local recordFactor = 1.0
        if type(stockMod.ComputeRecordFactor) == "function" and type(stock.query) == "function" then
            local matching = stock:query(row.fullType)
            if type(matching) == "table" and #matching > 0 then
                recordFactor = stockMod.ComputeRecordFactor(matching[1])
            end
        end
        local rowTotal = (tonumber(quote.totalPrice) or (quote.unitPrice * row.quantity))
        if recordFactor ~= 1.0 then
            rowTotal = math.max(row.quantity, math.floor((rowTotal * recordFactor) + 0.5))
        end
        local effectiveUnit = math.max(1, math.floor((rowTotal / row.quantity) + 0.5))
        selections[#selections + 1] = {
            fullType = row.fullType,
            quantity = row.quantity,
            unitPrice = effectiveUnit,
        }
        total = total + rowTotal
    end
    return selections, total, nil
end

local function selectionQuery(selection)
    local ids = {}
    for index = 1, #selection do ids[selection[index].itemID] = true end
    return { predicate = function(item) return ids[itemID(item)] == true end }
end

local function transferSell(physical, stock, selection)
    return I.Inventory.transfer(physical, stock, selectionQuery(selection), #selection, { reversible = true })
end

local function transferBuy(stock, physical, selection)
    return I.Inventory.transfer(stock, physical, selection.fullType, selection.quantity, { reversible = true })
end

local function validateBuyCapacity(physical, stock, player, buySelections, sellSelections)
    local releasedWeight = 0
    local plannedWeight = 0
    if #buySelections < 1 then return true end
    if type(physical.canAdd) ~= "function"
        or type(physical.weightOf) ~= "function"
        or type(stock.query) ~= "function"
    then
        return false, "destination_capacity_unavailable"
    end
    for index = 1, #sellSelections do
        releasedWeight = releasedWeight + math.max(0, I.number(physical:weightOf(sellSelections[index].item), 0))
    end
    for index = 1, #buySelections do
        local selection = buySelections[index]
        local records = stock:query(selection.fullType)
        local remaining = selection.quantity
        if #records < 1 then return false, "insufficient_stock" end
        for recordIndex = #records, 1, -1 do
            if remaining <= 0 then break end
            local record = records[recordIndex]
            local available = I.integer(record[I.C.QUANTITY], 1)
            local take = math.min(remaining, math.max(1, available))
            local adjustment = releasedWeight - plannedWeight
            local ok, reason = physical:canAdd(record, take, player, adjustment)
            if not ok then return false, reason or "destination_capacity" end
            plannedWeight = plannedWeight + math.max(0, I.number(physical:weightOf(record), 0)) * take
            remaining = remaining - take
        end
        if remaining > 0 then return false, "insufficient_stock" end
    end
    return true
end

local function validateTraderSellCapacity(stock, physical, sellSelections, buySelections)
    if not sellSelections or #sellSelections < 1 then return true end
    local maxWeight = stock and tonumber(stock.maxWeight) or 0
    if maxWeight <= 0 then return true end
    local cap = rawget(DTCommon, "TraderCapacity")
    local usedWeight = (cap and type(cap.ResolveUsedWeight) == "function")
        and cap.ResolveUsedWeight(stock)
        or (stock and type(stock.getWeight) == "function" and I.number(stock:getWeight(), 0) or 0)
    local releasedWeight = 0
    for index = 1, #(buySelections or {}) do
        local selection = buySelections[index]
        local records = stock and type(stock.query) == "function" and stock:query(selection.fullType) or {}
        local remaining = I.integer(selection.quantity, 0)
        for recordIndex = #records, 1, -1 do
            if remaining <= 0 then break end
            local rec = records[recordIndex]
            local available = math.max(1, I.integer(rec[I.C.QUANTITY], 1))
            local take = math.min(remaining, available)
            local unitW = 0
            if stock and type(stock.weightOf) == "function" then
                unitW = math.max(0, I.number(stock:weightOf(rec), 0))
            elseif cap and type(cap.EstimateUnitWeight) == "function" then
                unitW = cap.EstimateUnitWeight(selection.fullType)
            end
            releasedWeight = releasedWeight + (unitW * take)
            remaining = remaining - take
        end
    end
    local incomingWeight = 0
    for index = 1, #sellSelections do
        local sel = sellSelections[index]
        local w = 0
        if physical and type(physical.weightOf) == "function" and sel.item then
            w = math.max(0, I.number(physical:weightOf(sel.item), 0))
        elseif sel.item and type(sel.item.getActualWeight) == "function" then
            w = math.max(0, I.number(sel.item:getActualWeight(), 0))
        elseif cap and type(cap.EstimateUnitWeight) == "function" then
            w = cap.EstimateUnitWeight(sel.fullType)
        end
        incomingWeight = incomingWeight + w
    end
    local projected = math.max(0, usedWeight - releasedWeight) + incomingWeight
    if projected > maxWeight + 0.001 then
        return false, "trader_capacity_exceeded"
    end
    return true
end

local function currencyCount(physical)
    if physical and type(physical.countCurrency) == "function" then
        return math.max(0, I.integer(physical:countCurrency(), 0))
    end
    if physical and type(physical.count) == "function" then
        return math.max(0, I.integer(physical:count(DTCommon.MONEY_FULL_TYPE), 0))
    end
    return 0
end

local function removeCurrency(physical, amount)
    if physical and type(physical.removeCurrency) == "function" then
        local ok, reason, details = physical:removeCurrency(amount)
        if not ok then return false, reason end
        details = details or (type(reason) == "table" and reason or nil)
        if type(details) ~= "table" then return false, "currency_rollback_unavailable" end
        return true, details
    end
    if not physical or type(physical.remove) ~= "function" then
        return false, "currency_service_unavailable"
    end
    local ok, details = physical:remove(DTCommon.MONEY_FULL_TYPE, amount)
    if not ok then return false, details end
    return true, details
end

local function restoreCurrency(physical, details)
    if not details then return true end
    if not physical or type(physical.restoreRemoved) ~= "function" then return false end
    local ok, restored = pcall(physical.restoreRemoved, physical, details)
    return ok and restored == true
end

local function removeAdded(physical, added)
    if not added then return true end
    if type(physical.removeAdded) ~= "function" then return false end
    local ok, removed = pcall(physical.removeAdded, physical, added)
    return ok and removed == true
end

local function rollbackHandles(handles)
    local complete = true
    for index = #(handles or {}), 1, -1 do
        local handle = handles[index]
        if not handle or type(handle.rollback) ~= "function" then
            complete = false
        else
            local ok, rolledBack = pcall(handle.rollback, handle)
            if not ok or rolledBack ~= true then complete = false end
        end
    end
    return complete
end

local function restoreAll(physical, currencyDetails, addedCurrency, buyTransfers, sellTransfers)
    local complete = true
    if not removeAdded(physical, addedCurrency) then complete = false end
    if not rollbackHandles(buyTransfers) then complete = false end
    if not restoreCurrency(physical, currencyDetails) then complete = false end
    if not rollbackHandles(sellTransfers) then complete = false end
    return complete
end

local function requestVersion(request, record, pricingContext)
    local observed = tonumber(request.observedStockVersion)
    local observedQuote = tonumber(request.observedQuoteRevision)
    local observedMarket = tonumber(request.observedMarketRevision)
    if not observed or observed ~= math.floor(observed) then
        return false, "stock_version_required"
    end
    if observed ~= I.integer(record.v, 0) then return false, "stale_stock" end
    if observedQuote ~= nil and observedQuote ~= math.floor(observedQuote) then
        return false, "quote_revision_invalid"
    end
    if observedQuote ~= nil and observedQuote ~= I.integer(record.v, 0) then
        return false, "stale_quote"
    end
    if observedMarket ~= nil and observedMarket ~= math.floor(observedMarket) then
        return false, "market_revision_invalid"
    end
    if observedMarket ~= nil then
        local currentMarket = pricingContext and tonumber(pricingContext.marketRevision) or nil
        if currentMarket == nil or observedMarket ~= math.floor(currentMarket) then
            return false, "stale_market"
        end
    end
    return true
end

I.itemQuantity = itemQuantity
I.normalizedRows = normalizedRows
I.prepareSellRows = prepareSellRows
I.prepareBuyRows = prepareBuyRows
I.transferSell = transferSell
I.transferBuy = transferBuy
I.validateBuyCapacity = validateBuyCapacity
I.validateTraderSellCapacity = validateTraderSellCapacity
I.currencyCount = currencyCount
I.removeCurrency = removeCurrency
I.rollbackHandles = rollbackHandles
I.restoreAll = restoreAll
I.requestVersion = requestVersion
return Service
