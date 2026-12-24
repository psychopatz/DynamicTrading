DTCommon = DTCommon or {}

local Service = DTCommon.TraderService or {}
DTCommon.TraderService = Service

local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
require "PsychopatzCore/Economy/PsychopatzCurrency"
local Storage = setmetatable({}, {
    __index = function(_, k)
        local s = DTCommon and DTCommon.Storage
        return s and s[k]
    end,
    __newindex = function(_, k, v)
        if DTCommon and DTCommon.Storage then
            DTCommon.Storage[k] = v
        end
    end,
})
local Stock = DTCommon.TraderStock
local Support = DTCommon.TraderSupport
local Policy = require "DTCommon/DTCommon_CoreActorPolicy"
local Integrations = DTCommon.Integrations or {
    ApplyCapacity = function() return nil, nil, "unhandled" end,
    ResolveDisplayName = function() return nil, "unhandled" end,
    ValidateTraderAccess = function() return false, false, "unhandled" end,
}

local MAX_ROWS = 32
local MAX_ITEMS_PER_ROW = 100
local MAX_REQUESTS = 128

Service.RequestCache = Service.RequestCache or {}
Service.RequestOrder = Service.RequestOrder or {}

local function number(value, fallback)
    value = tonumber(value)
    return value ~= nil and value or fallback
end

local function integer(value, fallback)
    value = tonumber(value)
    if not value then return fallback end
    return math.floor(value)
end

local function bounded(value, maximum)
    if Support and type(Support.Bounded) == "function" then
        return Support.Bounded(value, maximum)
    end
    value = tostring(value or "")
    return #value > maximum and string.sub(value, 1, maximum) or value
end

local function positive(value, maximum)
    value = tonumber(value)
    if not value or value ~= value or value < 1 then return nil end
    value = math.floor(value)
    return value <= maximum and value or nil
end

local function failure(traderID, operation, reason, extra)
    local result = {
        accepted = false,
        traderID = traderID,
        operation = operation,
        reason = reason or "trade_rejected",
    }
    for key, value in pairs(type(extra) == "table" and extra or {}) do
        result[key] = value
    end
    return result
end

local function authority()
    return Storage and type(Storage.IsAuthority) == "function"
        and Storage.IsAuthority() == true
end

local function buildPricingContext(record, player, options)
    local pricing = rawget(DTCommon, "MarketPricing")
    local context
    local ok
    if pricing and type(pricing.BuildContext) == "function" then
        ok, context = pcall(pricing.BuildContext, record, player, options)
        if ok and type(context) == "table" then return context end
    end
    if Policy and type(Policy.PriceContext) == "function" then
        context = Policy.PriceContext(record, player)
        return type(context) == "table" and context or {}
    end
    return {}
end

local function validatePricingContext(context)
    local pricing = rawget(DTCommon, "MarketPricing")
    local ok
    local reason
    if pricing and type(pricing.IsCurrent) == "function" then
        ok, reason = pricing.IsCurrent(context)
        if ok == false then return false, reason or "stale_market" end
    end
    return true
end

local function playerKey(player)
    local value
    if player and type(player.getOnlineID) == "function" then
        value = player:getOnlineID()
        if value ~= nil then return "online:" .. tostring(value) end
    end
    if player and type(player.getUsername) == "function" then
        value = player:getUsername()
        if value ~= nil and tostring(value) ~= "" then
            return "user:" .. tostring(value)
        end
    end
    return "object:" .. tostring(player)
end

local function claimRequest(player, traderID, requestID)
    local key = playerKey(player) .. "\031" .. tostring(traderID)
        .. "\031" .. tostring(requestID)
    if Service.RequestCache[key] then return nil, "duplicate_request" end
    Service.RequestCache[key] = true
    Service.RequestOrder[#Service.RequestOrder + 1] = key
    while #Service.RequestOrder > MAX_REQUESTS do
        local oldest = table.remove(Service.RequestOrder, 1)
        Service.RequestCache[oldest] = nil
    end
    return key
end

local function currencyCount(physical)
    if physical and type(physical.countCurrency) == "function" then
        return math.max(0, integer(physical:countCurrency(), 0))
    end
    if physical and type(physical.count) == "function" then
        return math.max(0, integer(
            physical:count(DTCommon.MONEY_FULL_TYPE),
            0
        ))
    end
    return 0
end

local function removeCurrency(physical, amount)
    local ok
    local reason
    local details
    if physical and type(physical.removeCurrency) == "function" then
        ok, reason, details = physical:removeCurrency(amount)
        if not ok then return false, reason end
        details = details or (type(reason) == "table" and reason or nil)
        if type(details) ~= "table" then
            return false, "currency_rollback_unavailable"
        end
        return true, details
    end
    if not physical or type(physical.remove) ~= "function" then
        return false, "currency_service_unavailable"
    end
    ok, details = physical:remove(DTCommon.MONEY_FULL_TYPE, amount)
    if not ok then return false, details end
    return true, details
end

local function restoreCurrency(physical, details)
    if not details then return true end
    if not physical or type(physical.restoreRemoved) ~= "function" then
        return false
    end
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

local function applyCaravanCapacity(record, store)
    local usedWeight, maxWeight =
        Integrations.ApplyCapacity(record, store)
    if tonumber(maxWeight) and tonumber(maxWeight) > 0 then
        store.maxWeight = tonumber(maxWeight)
    end
    return number(usedWeight, store.getWeight and store:getWeight() or 0),
        number(maxWeight, number(store.maxWeight, 0))
end

local function applyCanonicalDisplayName(record, snapshot)
    if not snapshot then return end
    local name = Integrations.ResolveDisplayName(record)
    if type(name) == "string" and name ~= "" then
        snapshot.displayName = name
    end
end

local function safeCall(object, method, fallback, ...)
    local fn = object and object[method]
    local ok
    local value
    if type(fn) ~= "function" then return fallback end
    ok, value = pcall(fn, object, ...)
    return ok and value ~= nil and value or fallback
end

local function listContains(list, wanted)
    local size
    if not list then return false end
    if type(list) == "table" and type(list.size) ~= "function" then
        for index = 1, #list do
            if list[index] == wanted then return true end
        end
        return false
    end
    if type(list.size) ~= "function" or type(list.get) ~= "function" then
        return false
    end
    size = tonumber(safeCall(list, "size", 0)) or 0
    for index = 0, size - 1 do
        if safeCall(list, "get", nil, index) == wanted then return true end
    end
    return false
end

local function containerHasItems(item)
    local container = safeCall(item, "getItemContainer", nil)
        or safeCall(item, "getInventory", nil)
    local items = safeCall(container, "getItems", nil)
    if type(items) == "table" and type(items.size) ~= "function" then
        return #items > 0
    end
    return items and type(items.size) == "function"
        and (tonumber(safeCall(items, "size", 0)) or 0) > 0 or false
end

local function interactionLocked(item)
    local fullType = tostring(safeCall(item, "getFullType", "") or "")
    local modData
    if fullType == "Base.IDcard" then return true end
    if safeCall(item, "isInteractionLocked", false) == true
        or safeCall(item, "getInteractionLocked", false) == true
    then
        return true
    end
    modData = safeCall(item, "getModData", nil)
    return type(modData) == "table"
        and (modData.interactionLocked == true
            or modData.PNCInteractionLocked == true
            or modData.identityNPCId ~= nil
            or modData.identityNPCName ~= nil)
end

local function addListItemsToSet(list, set)
    if not list or not list.size or not list.get then return end
    for index = 0, list:size() - 1 do
        local entry = list:get(index)
        local candidate = entry and entry.getItem and safeCall(entry, "getItem", nil) or entry
        if candidate ~= nil then set[candidate] = true end
    end
end

local function buildEquippedSet(player)
    if not player then return nil end
    local set = {}
    local primary = safeCall(player, "getPrimaryHandItem", nil)
    if primary ~= nil then set[primary] = true end
    local secondary = safeCall(player, "getSecondaryHandItem", nil)
    if secondary ~= nil then set[secondary] = true end
    addListItemsToSet(safeCall(player, "getWornItems", nil), set)
    addListItemsToSet(safeCall(player, "getAttachedItems", nil), set)
    return set
end

local function equipped(player, item, equippedSet)
    if safeCall(item, "isEquipped", false) == true then return true end
    if player and type(player.isEquipped) == "function" then
        local ok, value = pcall(player.isEquipped, player, item)
        if ok and value == true then return true end
    end
    if equippedSet ~= nil then
        return equippedSet[item] == true
    end
    if safeCall(player, "getPrimaryHandItem", nil) == item
        or safeCall(player, "getSecondaryHandItem", nil) == item
    then
        return true
    end
    if listContains(safeCall(player, "getWornItems", nil), item)
        or listContains(safeCall(player, "getAttachedItems", nil), item)
    then
        return true
    end
    return false
end

local function itemProtectionReason(player, item, equippedSet)
    if not item then return "item_missing" end
    if safeCall(item, "isFavorite", false) == true then return "favorite" end
    if equipped(player, item, equippedSet) then return "equipped" end
    if interactionLocked(item) then return "item_off_limits" end
    if containerHasItems(item) then return "container_not_empty" end
    return nil
end

local function hasActiveRadio(player)
    local state = PsychopatzCore and PsychopatzCore.RadioDeviceState
    if not state or type(state.FindActivePlayerDevice) ~= "function" then
        return false
    end
    local ok, device = pcall(state.FindActivePlayerDevice, player)
    return ok and device ~= nil
end

local function isTraderRetired(record)
    if type(record) ~= "table" then return true end
    local status = tostring(record.s or DTCommon.STATUS_READY)
    if status == tostring(DTCommon.STATUS_RETIRED or "RETIRED") then
        return true
    end
    local ca = type(record.ca) == "table" and record.ca or nil
    if ca and (tostring(ca.lifecycleState or "") == "retired"
        or tostring(ca.availabilityReason or "") == "actor_retired")
    then
        return true
    end
    return false
end

-- Unified access validation for ALL traders (abstract & materialized live,
-- READY & AWAY/traveling). Radio acts strictly as a communication & summon
-- bridge (`allowRadio = true`); Trade (`allowRadio = false`) stays grounded
-- and proximity-gated across both DTAbstract and DTLive.
local function validateAccess(player, record, mode, actorID, options)
    local allowRadio = not (type(options) == "table" and options.allowRadio == false)
    if isTraderRetired(record) then
        return false, "actor_retired"
    end
    local effectiveMode = tostring(mode or "")
    local status = tostring(record and record.s or DTCommon.STATUS_READY)
    local isAway = status == tostring(DTCommon.STATUS_AWAY or "AWAY")
    if not (allowRadio and effectiveMode == "radio" and isAway) then
        local policyOK, policyReason = Policy.IsAvailable(record)
        if not policyOK then return false, policyReason end
        if status ~= tostring(DTCommon.STATUS_READY) and not (allowRadio and effectiveMode == "radio") then
            return false, "trader_unavailable"
        end
    end

    if not allowRadio and tonumber(record and record.a) == 1
        and (effectiveMode == "" or effectiveMode == "trade" or effectiveMode == "radio")
    then
        effectiveMode = "nearby"
    end

    -- Unified radio talk/summon bridge: identical for abstract & live traders,
    -- READY & AWAY (as long as living, non-retired, and player has an active radio).
    if allowRadio and effectiveMode == "radio" then
        if not hasActiveRadio(player) then
            return false, "radio_required"
        end
        local handled, allowed, reason =
            Integrations.ValidateTraderAccess(player, record, "radio", actorID)
        if handled and allowed ~= true and reason ~= "merchant_not_present" then
            return false, reason or "access_denied"
        end
        return true
    end

    local handled, allowed, reason =
        Integrations.ValidateTraderAccess(player, record, effectiveMode, actorID)
    if handled and allowed == true then
        return true, reason
    end
    if not allowRadio and tonumber(record and record.a) == 1 then
        if handled then return false, reason or "trade_proximity_required" end
        return false, "nearby_access_unavailable"
    end
    if effectiveMode == "nearby" and tonumber(record and record.a) == 1 then
        if handled then return false, reason end
        return false, "nearby_access_unavailable"
    end
    if handled then
        return false, reason or "access_denied"
    end
    return false, "access_denied"
end

local function itemID(item)
    return tostring(safeCall(item, "getID", "") or "")
end

local function fullType(item)
    return tostring(safeCall(item, "getFullType", "") or "")
end

local function itemQuantity(item)
    return math.max(1, integer(safeCall(item, "getCount", 1), 1))
end

local function normalizedRows(rows)
    local output = {}
    if type(rows) ~= "table" then return output, nil end
    if #rows > MAX_ROWS then return nil, "too_many_rows" end
    for index = 1, #rows do
        local source = type(rows[index]) == "table" and rows[index] or nil
        local rowFullType = source and bounded(source.fullType, 160) or ""
        local rowQuantity = source and positive(source.quantity, 100) or nil
        if not source or rowFullType == "" then
            return nil, "item_required"
        end
        if not rowQuantity then return nil, "quantity_invalid" end
        output[#output + 1] = {
            fullType = rowFullType,
            quantity = rowQuantity,
            itemIDs = type(source.itemIDs) == "table"
                and source.itemIDs or {},
            itemIDQuantities = type(source.itemIDQuantities) == "table"
                and source.itemIDQuantities or {},
        }
    end
    return output, nil
end

local function selectedItem(physical, wantedID, wantedFullType)
    local matches
    if not physical or type(physical.query) ~= "function" then return nil end
    matches = physical:query({ predicate = function(item)
        return itemID(item) == wantedID and fullType(item) == wantedFullType
    end })
    if #matches ~= 1 then return nil end
    return matches[1]
end

local function prepareSellRows(physical, player, rows, pricingContext)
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
    for rowIndex = 1, #rows do
        local row = rows[rowIndex]
        local ids = row.itemIDs
        local quantities = row.itemIDQuantities
        if #ids < 1 or #ids > MAX_ITEMS_PER_ROW then
            if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
            return nil, nil, "item_identity_required"
        end
        if row.quantity ~= #ids then
            if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
            return nil, nil, "quantity_identity_mismatch"
        end
        for idIndex = 1, #ids do
            local wantedID = bounded(ids[idIndex], 128)
            local requested = quantities[idIndex] ~= nil
                and positive(quantities[idIndex], 1) or 1
            if wantedID == "" then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, "item_identity_required"
            end
            if requested ~= 1 then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, "partial_stack_unsupported"
            end
            if seenIDs[wantedID] then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, "duplicate_item_identity"
            end
            seenIDs[wantedID] = true
            local item = selectedItem(physical, wantedID, row.fullType)
            if not item then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, "item_unavailable"
            end
            if itemQuantity(item) ~= 1 then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, "partial_stack_unsupported"
            end
            local protected = itemProtectionReason(player, item)
            if protected then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, protected
            end
            if type(pricingContext) == "table" then
                pricingContext._flowOffset = flowOffsets[row.fullType] or 0
            end
            local quote = Stock.Quote(row.fullType, DTCommon.OP_SELL, item,
                pricingContext)
            if not quote.ok then
                if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                return nil, nil, quote.reason
            end
            local unitPrice = quote.unitPrice
            if useAppetite then
                local verdict = appetite.Evaluate(traderRecord, traderStore, row.fullType, item, pricingContext, {
                    wantedMatch = quote.wantedMatch == true,
                    itemFlow = quote.itemFlow,
                    eventPriceMultiplier = quote.eventPriceMultiplier,
                })
                if verdict and verdict.refused == true then
                    if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                    return nil, nil, verdict.reasonCode or "appetite_refused"
                end
                local already = acceptedCounts[row.fullType] or 0
                if verdict and verdict.maxAcceptQty ~= nil and (already + 1) > verdict.maxAcceptQty then
                    if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
                    return nil, nil, "appetite_overstocked"
                end
                acceptedCounts[row.fullType] = already + 1
                if verdict and verdict.buybackMult and tonumber(verdict.buybackMult)
                    and math.abs(tonumber(verdict.buybackMult) - (tonumber(quote.commercialMargin) or 0)) > 0.0001
                    and type(pricingContext) == "table"
                then
                    local prevOverride = pricingContext._buybackMarginOverride
                    pricingContext._buybackMarginOverride = tonumber(verdict.buybackMult)
                    local requoted = Stock.Quote(row.fullType, DTCommon.OP_SELL, item, pricingContext)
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
    if type(pricingContext) == "table" then pricingContext._flowOffset = prevOffset end
    return selections, total, nil
end

local function prepareBuyRows(stock, rows, pricingContext)
    local selections = {}
    local seenTypes = {}
    local total = 0
    for rowIndex = 1, #rows do
        local row = rows[rowIndex]
        if seenTypes[row.fullType] then
            return nil, nil, "duplicate_stock_identity"
        end
        seenTypes[row.fullType] = true
        if stock:count(row.fullType) < row.quantity then
            return nil, nil, "insufficient_stock"
        end
        local quote
        if type(Stock.QuoteBatch) == "function" then
            quote = Stock.QuoteBatch(row.fullType, DTCommon.OP_BUY, row.quantity, nil, pricingContext)
        else
            quote = Stock.Quote(row.fullType, DTCommon.OP_BUY, nil, pricingContext)
        end
        if not quote.ok then return nil, nil, quote.reason end
        local recordFactor = 1.0
        if type(Stock.ComputeRecordFactor) == "function" and type(stock.query) == "function" then
            local matching = stock:query(row.fullType)
            if type(matching) == "table" and #matching > 0 then
                recordFactor = Stock.ComputeRecordFactor(matching[1])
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
    return { predicate = function(item)
        return ids[itemID(item)] == true
    end }
end

local function transferSell(physical, stock, selection)
    return Inventory.transfer(
        physical,
        stock,
        selectionQuery(selection),
        #selection,
        { reversible = true }
    )
end

local function transferBuy(stock, physical, selection)
    return Inventory.transfer(
        stock,
        physical,
        selection.fullType,
        selection.quantity,
        { reversible = true }
    )
end

local function validateBuyCapacity(physical, stock, player,
    buySelections, sellSelections)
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
        releasedWeight = releasedWeight
            + math.max(0, number(physical:weightOf(
                sellSelections[index].item), 0))
    end
    for index = 1, #buySelections do
        local selection = buySelections[index]
        local records = stock:query(selection.fullType)
        local remaining = selection.quantity
        if #records < 1 then return false, "insufficient_stock" end
        for recordIndex = #records, 1, -1 do
            if remaining <= 0 then break end
            local record = records[recordIndex]
            local available = integer(record[C.QUANTITY], 1)
            local take = math.min(remaining, math.max(1, available))
            local adjustment = releasedWeight - plannedWeight
            local ok, reason = physical:canAdd(
                record, take, player, adjustment)
            if not ok then return false, reason or "destination_capacity" end
            plannedWeight = plannedWeight
                + math.max(0, number(physical:weightOf(record), 0)) * take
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
        or (stock and type(stock.getWeight) == "function" and number(stock:getWeight(), 0) or 0)
    local releasedWeight = 0
    for index = 1, #(buySelections or {}) do
        local selection = buySelections[index]
        local records = stock and type(stock.query) == "function" and stock:query(selection.fullType) or {}
        local remaining = integer(selection.quantity, 0)
        for recordIndex = #records, 1, -1 do
            if remaining <= 0 then break end
            local rec = records[recordIndex]
            local available = math.max(1, integer(rec[C.QUANTITY], 1))
            local take = math.min(remaining, available)
            local unitW = 0
            if stock and type(stock.weightOf) == "function" then
                unitW = math.max(0, number(stock:weightOf(rec), 0))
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
            w = math.max(0, number(physical:weightOf(sel.item), 0))
        elseif sel.item and type(sel.item.getActualWeight) == "function" then
            w = math.max(0, number(sel.item:getActualWeight(), 0))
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

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, val = pcall(getTimestampMs)
        if ok and tonumber(val) then return tonumber(val) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return 0
end

function Service.Snapshot(traderID, player, accessOptions)
    local t0 = nowMs()
    local record = Service.GetRecord(traderID)
    local store
    local loadReason
    local items
    local reason
    local usedWeight
    local maxWeight
    local snapshot
    local pricingContext
    if not record then return nil, "trader_not_found" end
    if player then
        local mode = type(accessOptions) == "table"
            and accessOptions.mode or nil
        local actorID = type(accessOptions) == "table"
            and accessOptions.actorID or nil
        local accessOK, accessReason = validateAccess(
            player, record, mode, actorID, { allowRadio = false })
        if not accessOK then return nil, accessReason end
    end
    local tAcc = nowMs()
    store, loadReason = Storage.LoadInventory(record)
    if not store then return nil, loadReason end
    local tLoad = nowMs()
    pricingContext = buildPricingContext(record, player)
    pricingContext.traderRecord = record
    pricingContext.traderStore = store
    local tCtx = nowMs()
    items, reason = Stock.SnapshotItems(record, store, pricingContext)
    if reason then return nil, reason end
    local tItems = nowMs()
    usedWeight, maxWeight = applyCaravanCapacity(record, store)
    snapshot = Service.Get(traderID)
    if not snapshot then return nil, "trader_not_found" end
    applyCanonicalDisplayName(record, snapshot)
    snapshot.items = items or {}
    snapshot.sellRows = {}
    if player and type(player.getInventory) == "function" then
        local physical = Inventory.wrapPhysicalInventory(player:getInventory(), {
            recursive = true,
        })
        if physical then
            local equippedSet = buildEquippedSet(player)
            snapshot.sellRows = Stock.SnapshotSellRows(
                physical,
                pricingContext,
                function(item)
                    return itemQuantity(item) == 1
                        and itemProtectionReason(player, item, equippedSet) == nil
                end
            ) or {}
        end
    end
    local tSell = nowMs()
    snapshot.quoteRevision = snapshot.stockVersion
    snapshot.marketRevision = pricingContext.marketRevision
    snapshot.eventRevision = pricingContext.eventRevision
    snapshot.quoteContextRevision = pricingContext.quoteContextRevision
    snapshot.settlementID = pricingContext.settlementID
    snapshot.usedWeight = usedWeight
    snapshot.maxWeight = maxWeight
    local specID = record.sp or (record.ca and record.ca.specialtyID) or nil
    if specID then
        snapshot.archetypeID = tostring(specID)
        local archReg = rawget(DTCommon, "TraderArchetypes")
        local arch = archReg and type(archReg.Get) == "function" and archReg.Get(specID) or nil
        if arch and arch.label then
            snapshot.archetypeLabel = tostring(arch.label)
        end
    end
    if player and Policy and type(Policy.QuerySocialProjection) == "function" then
        snapshot.social = Policy.QuerySocialProjection(record, player)
    end
    local tEnd = nowMs()
    Service.LastSnapshotTiming = {
        totalMs = math.max(0, tEnd - t0),
        accMs = math.max(0, tAcc - t0),
        loadMs = math.max(0, tLoad - tAcc),
        ctxMs = math.max(0, tCtx - tLoad),
        itemsMs = math.max(0, tItems - tCtx),
        sellMs = math.max(0, tSell - tItems),
        socialMs = math.max(0, tEnd - tSell),
        sellRows = #(snapshot.sellRows or {}),
    }
    return snapshot
end

-- Shared server gate for conversational capabilities.  The radio and
-- physical adapters call this same path so a contact-list snapshot can never
-- become an authorization source.  Trade continues to use Snapshot and the
-- existing quote/commit endpoints; this method does not inspect or mutate
-- stock, budget, prices, or player inventory.
function Service.ValidateTalkAccess(player, traderID, mode, actorID)
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    mode = tostring(mode or "")
    -- Live and abstract traders share the exact same radio & in-person talk
    -- contract (no `record.a` split).
    return validateAccess(player, record, mode, actorID, { allowRadio = true })
end

-- Grounded proximity-only gate for trading (parity across DTAbstract and
-- DTLive): remote radio calls can scout stock or summon a trader, never
-- open a trade window or commit a trade basket from afar.
function Service.ValidateTradeAccess(player, traderID, mode, actorID)
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    return validateAccess(player, record, mode, actorID, { allowRadio = false })
end

local function requestVersion(request, record, pricingContext)
    local observed = tonumber(request.observedStockVersion)
    local observedQuote = tonumber(request.observedQuoteRevision)
    local observedMarket = tonumber(request.observedMarketRevision)
    if not observed or observed ~= math.floor(observed) then
        return false, "stock_version_required"
    end
    if observed ~= integer(record.v, 0) then return false, "stale_stock" end
    if observedQuote ~= nil and observedQuote ~= math.floor(observedQuote) then
        return false, "quote_revision_invalid"
    end
    if observedQuote ~= nil and observedQuote ~= integer(record.v, 0) then
        return false, "stale_quote"
    end
    if observedMarket ~= nil
        and observedMarket ~= math.floor(observedMarket)
    then
        return false, "market_revision_invalid"
    end
    if observedMarket ~= nil then
        local currentMarket = pricingContext
            and tonumber(pricingContext.marketRevision) or nil
        if currentMarket == nil
            or observedMarket ~= math.floor(currentMarket)
        then
            return false, "stale_market"
        end
    end
    return true
end

local function restoreAll(physical, currencyDetails, addedCurrency,
    buyTransfers, sellTransfers)
    local complete = true
    if not removeAdded(physical, addedCurrency) then complete = false end
    if not rollbackHandles(buyTransfers) then complete = false end
    if not restoreCurrency(physical, currencyDetails) then complete = false end
    if not rollbackHandles(sellTransfers) then complete = false end
    return complete
end

function Service.BindActor(traderID, actorID, definition)
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    if not actorID or tostring(actorID) == "" then
        return false, "core_actor_required"
    end
    local existing = Policy.Get(record)
    if existing.actorID and tostring(existing.actorID) ~= tostring(actorID) then
        return false, "core_actor_binding_conflict"
    end
    if existing.actorID and tostring(existing.actorID) == tostring(actorID) then
        if not existing.provider then
            existing.provider = "PsychopatzCore"
            existing.providerState = existing.providerState or "abstract"
            record.ca = existing
            Storage.Touch()
            Storage.Transmit()
        end
        return true
    end
    definition = type(definition) == "table" and definition or {}
    definition.provider = definition.provider or "PsychopatzCore"
    Policy.Bind(record, actorID, definition)
    Storage.Touch()
    Storage.Transmit()
    return true
end

function Service.SetProviderLease(traderID, lease)
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    lease = type(lease) == "table" and lease or nil
    if not lease then return false, "provider_lease_required" end
    local current = Policy.Get(record)
    if not current.actorID then return false, "core_actor_required" end
    if lease.actorID ~= nil and tostring(lease.actorID)
        ~= tostring(current.actorID)
    then return false, "core_actor_mismatch" end
    local incomingRevision = tonumber(lease.revision)
    if incomingRevision == nil or incomingRevision ~= math.floor(incomingRevision)
    then return false, "provider_revision_required" end
    incomingRevision = math.max(0, math.floor(incomingRevision))
    if incomingRevision < current.providerRevision then
        return false, "stale_provider_lease"
    end
    if incomingRevision == current.providerRevision then
        local same = tostring(lease.provider or "")
                == tostring(current.provider or "")
            and tostring(lease.state or "")
                == tostring(current.providerState or "")
            and tostring(lease.leaseID or "")
                == tostring(current.providerLeaseID or "")
            and tostring(lease.bodyID or lease.bodyId or "")
                == tostring(current.providerBodyID or "")
        if same then return true end
        return false, "stale_provider_lease"
    end
    local policy, reason = Policy.SetProviderLease(record, lease)
    if not policy then return false, reason end
    Storage.Touch()
    Storage.Transmit()
    return true
end

function Service.SetActorAvailability(traderID, available, reason)
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    Policy.SetAvailable(record, available, reason)
    record.s = available == true and DTCommon.STATUS_READY
        or DTCommon.STATUS_AWAY
    Storage.Touch()
    Storage.Transmit()
    return true
end

-- Settlement recovery is an authoritative, lazy access path. It advances only
-- the market attached to this visit and only when the caller supplies an
-- elapsed-world timestamp; clients and read-only snapshots never mutate
-- market state and there is no per-frame economy loop.
local function recoverSettlementMarket(settlementID, options)
    local marketService = DTCommon and DTCommon.SettlementMarket or nil
    local current
    local recovered
    local reason
    local now
    if not marketService
        or type(marketService.Get) ~= "function"
        or type(marketService.Recover) ~= "function"
    then
        return true
    end
    now = tonumber(options and options.now)
    if not now then return true end
    current = marketService.Get(settlementID)
    if not current then return nil, "market_not_found" end
    if now <= (tonumber(current.lastUpdateAt) or 0) then return true end
    recovered, reason = marketService.Recover(settlementID, nil, {
        now = now,
        recoveryRate = options and options.recoveryRate,
    })
    if not recovered then return nil, reason end
    return true
end

function Service.Restock(traderID, options)
    if not authority() then return nil, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return nil, "trader_not_found" end
    local store, reason = Storage.LoadInventory(record)
    if not store then return nil, reason end
    local result
    result, reason = Policy.Restock(record, store, options)
    if not result then return nil, reason end
    local saved
    saved, reason = Storage.SaveInventory(record, store)
    if not saved then return nil, reason end
    record.v = integer(record.v, 0) + 1
    Stock.SaveAndTransmit()
    return result
end

function Service.MarkSettlementVisit(traderID, options)
    if not authority() then return nil, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    local previousPolicy
    local previousStatus
    local exchangeResult
    local restockResult
    local exchange
    local recovered
    local reason
    if not record then return nil, "trader_not_found" end
    recovered, reason = recoverSettlementMarket(
        options and (options.settlementID or options.communityID),
        options
    )
    if not recovered then return nil, reason end
    previousPolicy = Policy.Get(record)
    previousStatus = record.s
    local policy
    policy, reason = Policy.MarkVisit(record, options)
    if not policy then return nil, reason end
    record.s = DTCommon.STATUS_READY
    if options and options.exchange == true then
        exchange = DTCommon.SettlementExchange
        if not exchange or type(exchange.Execute) ~= "function" then
            record.ca = previousPolicy
            record.s = previousStatus
            return nil, "settlement_exchange_unavailable"
        end
        exchangeResult, reason = exchange.Execute(
            traderID,
            options.settlementID or options.communityID,
            options
        )
        if not exchangeResult then
            record.ca = previousPolicy
            record.s = previousStatus
            return nil, reason
        end
    elseif options and options.restock == true then
        restockResult, reason = Service.Restock(traderID, options)
        if not restockResult then return nil, reason end
        exchangeResult = nil
        record.ca = Policy.Get(record)
    end
    Storage.Touch()
    Storage.Transmit()
    local producer = DTCommon and DTCommon.MarketEventProducer
    local sid = options and (options.settlementID or options.communityID)
    if producer and sid and type(producer.EvaluateSettlement) == "function" then
        pcall(producer.EvaluateSettlement, sid, options)
    end
    return {
        traderID = traderID,
        actorID = policy.actorID,
        visitCount = policy.visitCount,
        restock = restockResult,
        exchange = exchangeResult,
    }
end

function Service.ExecuteTradeBasket(player, request)
    local traderID
    local requestID
    local record
    local buyRows
    local sellRows
    local stock
    local physical
    local buySelections
    local sellSelections
    local buyTotal
    local sellTotal
    local netTotal
    local sellTransfers = {}
    local buyTransfers = {}
    local currencyDetails
    local addedCurrency
    local previousBudget
    local previousVersion
    local previousInventory
    local saved
    local saveReason
    local accessOK
    local reason
    local result
    local pricingContext

    if not authority() then
        return failure(nil, "BASKET", "server_authority_required")
    end
    request = type(request) == "table" and request or {}
    traderID = bounded(request.traderID, 128)
    requestID = bounded(request.requestID, 128)
    if traderID == "" then return failure(traderID, "BASKET", "trader_required") end
    if requestID == "" then
        return failure(traderID, "BASKET", "request_id_required")
    end
    record = Service.GetRecord(traderID)
    if not record then return failure(traderID, "BASKET", "trader_not_found") end
    accessOK, reason = validateAccess(
        player,
        record,
        request.mode,
        request.actorID,
        { allowRadio = false }
    )
    if not accessOK then return failure(traderID, "BASKET", reason) end
    pricingContext = buildPricingContext(record, player)
    local versionOK, versionReason = requestVersion(
        request, record, pricingContext)
    if not versionOK then return failure(traderID, "BASKET", versionReason) end
    local claim, claimReason = claimRequest(player, traderID, requestID)
    if not claim then return failure(traderID, "BASKET", claimReason) end

    buyRows, reason = normalizedRows(request.buyRows)
    if not buyRows then return failure(traderID, "BASKET", reason) end
    sellRows, reason = normalizedRows(request.sellRows)
    if not sellRows then return failure(traderID, "BASKET", reason) end
    if #buyRows < 1 and #sellRows < 1 then
        return failure(traderID, "BASKET", "empty_trade")
    end

    stock, reason = Storage.LoadInventory(record)
    if not stock then return failure(traderID, "BASKET", reason) end
    applyCaravanCapacity(record, stock)
    pricingContext.traderRecord = record
    pricingContext.traderStore = stock
    if not player or type(player.getInventory) ~= "function" then
        return failure(traderID, "BASKET", "player_inventory_unavailable")
    end
    physical = Inventory.wrapPhysicalInventory(player:getInventory(), {
        recursive = true,
        syncOnMutation = true,
    })
    if not physical then return failure(traderID, "BASKET", "inventory_unavailable") end

    buySelections, buyTotal, reason = prepareBuyRows(stock, buyRows,
        pricingContext)
    if not buySelections then return failure(traderID, "BASKET", reason) end
    sellSelections, sellTotal, reason = prepareSellRows(
        physical, player, sellRows, pricingContext)
    if not sellSelections then return failure(traderID, "BASKET", reason) end
    netTotal = buyTotal - sellTotal
    if netTotal > 0 and currencyCount(physical) < netTotal then
        return failure(traderID, "BASKET", "insufficient_money")
    end
    if netTotal < 0
        and integer(record.b, 0) < math.abs(netTotal)
    then
        return failure(traderID, "BASKET", "trader_budget_exhausted")
    end
    local capacityOK, capacityReason = validateBuyCapacity(
        physical, stock, player, buySelections, sellSelections)
    if not capacityOK then
        return failure(traderID, "BASKET", capacityReason)
    end
    local traderCapOK, traderCapReason = validateTraderSellCapacity(
        stock, physical, sellSelections, buySelections)
    if not traderCapOK then
        return failure(traderID, "BASKET", traderCapReason)
    end
    local contextOK, contextReason = validatePricingContext(pricingContext)
    if not contextOK then
        return failure(traderID, "BASKET", contextReason)
    end

    for rowIndex = 1, #sellRows do
        local selection = {}
        for index = 1, #sellSelections do
            if sellSelections[index].rowIndex == rowIndex then
                selection[#selection + 1] = sellSelections[index]
            end
        end
        local moved, handle = transferSell(physical, stock, selection)
        if not moved or not handle then
            local rolled = rollbackHandles(sellTransfers)
            return failure(traderID, "BASKET", rolled
                and "transfer_failed" or "rollback_failed")
        end
        sellTransfers[#sellTransfers + 1] = handle
    end

    if netTotal > 0 then
        local removed, details = removeCurrency(physical, netTotal)
        if not removed then
            local rolled = rollbackHandles(sellTransfers)
            return failure(traderID, "BASKET", rolled and details or "rollback_failed")
        end
        currencyDetails = details
    end

    for index = 1, #buySelections do
        local moved, handle = transferBuy(
            stock,
            physical,
            buySelections[index]
        )
        if not moved or not handle then
            local rolled = restoreAll(
                physical,
                currencyDetails,
                addedCurrency,
                buyTransfers,
                sellTransfers
            )
            return failure(traderID, "BASKET", rolled
                and "transfer_failed" or "rollback_failed")
        end
        buyTransfers[#buyTransfers + 1] = handle
    end

    if netTotal < 0 then
        local moneyRecord
        moneyRecord, reason = Stock.EncodeItem(DTCommon.MONEY_FULL_TYPE, 1)
        if not moneyRecord then
            local rolled = restoreAll(
                physical, currencyDetails, addedCurrency,
                buyTransfers, sellTransfers
            )
            return failure(traderID, "BASKET", rolled and reason or "rollback_failed")
        end
        local added
        local addReason
        added, addReason = physical:add(moneyRecord, math.abs(netTotal))
        if not added then
            local rolled = restoreAll(
                physical, currencyDetails, addedCurrency,
                buyTransfers, sellTransfers
            )
            return failure(traderID, "BASKET", rolled
                and addReason or "rollback_failed")
        end
        addedCurrency = addReason
    end

    previousBudget = integer(record.b, 0)
    previousVersion = integer(record.v, 0)
    previousInventory = record.i
    record.b = math.max(0, previousBudget + netTotal)
    record.v = previousVersion + 1
    saved, saveReason = Storage.SaveInventory(record, stock)
    if not saved then
        local rolled = restoreAll(
            physical, currencyDetails, addedCurrency,
            buyTransfers, sellTransfers
        )
        record.b = previousBudget
        record.v = previousVersion
        record.i = previousInventory
        return failure(traderID, "BASKET", rolled and saveReason or "rollback_failed")
    end

    Stock.SaveAndTransmit()
    -- Push real trade volume into settlement itemFlows + category spillover
    -- and let the parameterized market event producer evaluate glut/shortage.
    if pricingContext and pricingContext.settlementID then
        local marketSvc = rawget(DTCommon, "SettlementMarket")
        if marketSvc and type(marketSvc.ApplyTradeFlow) == "function" then
            local nowHours = 0
            local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
            if signals and type(signals.GetWorldAgeHours) == "function" then
                nowHours = tonumber(signals.GetWorldAgeHours()) or 0
            end
            local okFlow, _, flowChanged = pcall(
                marketSvc.ApplyTradeFlow,
                pricingContext.settlementID,
                buyRows,
                sellRows,
                { now = nowHours }
            )
            if okFlow and flowChanged then
                local producer = rawget(DTCommon, "MarketEventProducer")
                if producer and type(producer.EvaluateSettlement) == "function" then
                    local actorHint = nil
                    if player and type(player.getUsername) == "function" then
                        local okName, uname = pcall(player.getUsername, player)
                        if okName and uname and tostring(uname) ~= "" then
                            actorHint = tostring(uname)
                        end
                    end
                    pcall(producer.EvaluateSettlement, pricingContext.settlementID, {
                        now = nowHours,
                        actorHint = actorHint,
                    })
                end
            end
        end
    end
    -- Replenish the trader caravan's abstracted SurvivorWorld resources when
    -- the player sells food, water, or supplies to them.
    if #(sellRows or {}) > 0 then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local upkeep = sw and sw.ResourceUpkeep or nil
        local actorID = record and record.ca and record.ca.actorID or nil
        local worldReg = sw and type(sw.GetRuntimeRegistry) == "function"
            and sw.GetRuntimeRegistry() or nil
        if upkeep and type(upkeep.Replenish) == "function"
            and actorID and worldReg and type(worldReg.ListGroups) == "function"
        then
            local targetGroup = nil
            local wanted = tostring(actorID)
            for _, g in ipairs(worldReg:ListGroups() or {}) do
                if tostring(g.leaderActorID or "") == wanted then
                    targetGroup = g
                    break
                end
                for _, mid in ipairs(g.memberActorIDs or {}) do
                    if tostring(mid) == wanted then
                        targetGroup = g
                        break
                    end
                end
                if targetGroup then break end
            end
            if targetGroup then
                local gateway = DTCommon and DTCommon.MarketSenseGateway or nil
                local replenished = false
                for _, row in ipairs(sellRows) do
                    local fact = gateway and type(gateway.Get) == "function"
                        and gateway.Get(row.fullType) or nil
                    if fact and fact.category then
                        if upkeep.Replenish(targetGroup, fact.category, row.quantity, false) then
                            replenished = true
                        end
                    end
                end
                if replenished then
                    if type(worldReg.UpsertGroup) == "function" then
                        pcall(worldReg.UpsertGroup, worldReg, targetGroup)
                    end
                    if sw.RuntimeStore and type(sw.RuntimeStore.MarkDirty) == "function" then
                        sw.RuntimeStore.MarkDirty("dtcommon_trade_replenish")
                    end
                end
            end
        end
    end
    -- Shared caravan squad gear adoption: if the player sold a strictly superior
    -- bag, armor, or weapon to a physical DTLive caravan, let the squad member who
    -- benefits most adopt it (visibly equipping it & expanding caravan carry weight).
    if #(sellRows or {}) > 0 and PNC and PNC.Inventory
        and type(PNC.Inventory.ReconcileSquadLoadout) == "function"
        and PNC.Registry and type(PNC.Registry.Get) == "function"
    then
        local squadMembers = {}
        local seenM = {}
        local memberIDs = type(record.m) == "table" and record.m or {}
        for i = 1, #memberIDs do
            local mid = tostring(memberIDs[i] or "")
            if mid ~= "" and not seenM[mid] then
                seenM[mid] = true
                local rec = PNC.Registry.Get(mid)
                if rec and rec.alive ~= false then
                    squadMembers[#squadMembers + 1] = rec
                end
            end
        end
        local leaderID = tostring(record.p or record.l or "")
        if leaderID ~= "" and not seenM[leaderID] then
            local rec = PNC.Registry.Get(leaderID)
            if rec and rec.alive ~= false then
                squadMembers[#squadMembers + 1] = rec
            end
        end
        if #squadMembers > 0 then
            for i = 1, #sellRows do
                local row = sellRows[i]
                if type(row) == "table" and row.fullType then
                    pcall(PNC.Inventory.ReconcileSquadLoadout, squadMembers, {
                        type = row.fullType,
                        stack = 1,
                    }, "caravan_trade_upgrade", {
                        minDeltaRatio = 0.20,
                        addToRecipientInventory = true,
                    })
                end
            end
        end
    end

    -- Record gross trade turnover (buyTotal + sellTotal) toward any active Core
    -- ActorRendezvous contract so pure barter ($0 net cash) fulfills the detour!
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rv and type(rv.RecordProgress) == "function" then
        local grossVolume = math.max(0, tonumber(buyTotal) or 0) + math.max(0, tonumber(sellTotal) or 0)
        local nowHours = 0
        local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
        if signals and type(signals.GetWorldAgeHours) == "function" then
            nowHours = tonumber(signals.GetWorldAgeHours()) or 0
        end
        local actorRef = (record and record.ca and record.ca.actorID) or traderID
        pcall(rv.RecordProgress, actorRef, grossVolume, nowHours, {
            traderID = traderID,
            player = player,
            grossVolume = grossVolume,
        })
    end

    if Policy and type(Policy.RecordTradeEvent) == "function" then
        pcall(Policy.RecordTradeEvent, record, player, {
            requestID = requestID,
            totalValue = netTotal,
            buyTotal = buyTotal,
            sellTotal = sellTotal,
        })
    end
    local snapshot, snapshotReason = Service.Snapshot(traderID, player)
    result = {
        accepted = true,
        traderID = traderID,
        operation = "BASKET",
        requestID = requestID,
        buyRows = buyRows,
        sellRows = sellRows,
        buyTotal = buyTotal,
        sellTotal = sellTotal,
        totalValue = netTotal,
        stockVersion = record.v,
        marketRevision = pricingContext.marketRevision,
        eventRevision = pricingContext.eventRevision,
        quoteContextRevision = pricingContext.quoteContextRevision,
        settlementID = pricingContext.settlementID,
        snapshot = snapshot,
        reason = snapshotReason,
    }
    return result
end

function Service.SetHomeSettlement(traderID, settlementID)
    local Registry = DTCommon and DTCommon.TraderRegistry
    if Registry and type(Registry.SetHomeSettlement) == "function" then
        return Registry.SetHomeSettlement(traderID, settlementID)
    end
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    local previous = Policy.Get(record)
    local policy, reason = Policy.SetHomeSettlement(record, settlementID)
    if not policy then return false, reason end
    if previous.homeSettlementID ~= policy.homeSettlementID
        or previous.currentSettlementID ~= policy.currentSettlementID
    then
        Storage.Touch()
        Storage.Transmit()
    end
    return true, "home_context_bound", record
end

function Service.SetCurrentSettlement(traderID, settlementID)
    local Registry = DTCommon and DTCommon.TraderRegistry
    if Registry and type(Registry.SetCurrentSettlement) == "function" then
        return Registry.SetCurrentSettlement(traderID, settlementID)
    end
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    local previous = Policy.Get(record)
    local policy, reason = Policy.SetCurrentSettlement(record, settlementID)
    if not policy then return false, reason end
    if previous.currentSettlementID ~= policy.currentSettlementID then
        Storage.Touch()
        Storage.Transmit()
    end
    return true, "current_context_updated", record
end

function Service.SetDestinationSettlement(traderID, settlementID)
    local Registry = DTCommon and DTCommon.TraderRegistry
    if Registry and type(Registry.SetDestinationSettlement) == "function" then
        return Registry.SetDestinationSettlement(traderID, settlementID)
    end
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    local previous = Policy.Get(record)
    local policy, reason = Policy.SetDestinationSettlement(record, settlementID)
    if not policy then return false, reason end
    if previous.destinationSettlementID ~= policy.destinationSettlementID then
        Storage.Touch()
        Storage.Transmit()
    end
    return true, "destination_context_updated", record
end

function Service.SetOriginSettlement(traderID, settlementID)
    local Registry = DTCommon and DTCommon.TraderRegistry
    if Registry and type(Registry.SetOriginSettlement) == "function" then
        return Registry.SetOriginSettlement(traderID, settlementID)
    end
    if not authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    local previous = Policy.Get(record)
    local policy, reason = Policy.SetOriginSettlement(record, settlementID)
    if not policy then return false, reason end
    if previous.originSettlementID ~= policy.originSettlementID then
        Storage.Touch()
        Storage.Transmit()
    end
    return true, "origin_context_updated", record
end

return Service
