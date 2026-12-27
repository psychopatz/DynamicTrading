-- Wire-safe snapshot builders for trader stock and player-side sell rows.
-- Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
DTCommon.TraderStock = DTCommon.TraderStock or {}
local Stock = DTCommon.TraderStock
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local Storage = DTCommon.Storage
local I = Stock.Internal or {}

local NO_ARBITRAGE_RATIO = I.NO_ARBITRAGE_RATIO or 0.92
local MIN_CATEGORY_MOD = I.MIN_CATEGORY_MOD or -0.35
local MAX_CATEGORY_MOD = I.MAX_CATEGORY_MOD or 0.55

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

local DisplayState = (Inventory and Inventory.DisplayState)
    or (pcall(require, "PsychopatzCore/Inventory/PsychopatzInventoryDisplayState")
        and PsychopatzCore and PsychopatzCore.Inventory and PsychopatzCore.Inventory.DisplayState)
    or nil
local okInvConst, InvConst = pcall(require, "PsychopatzCore/Inventory/PsychopatzInventoryConstants")
if not okInvConst or type(InvConst) ~= "table" then InvConst = nil end
local DEFAULT_FLUID_STATE_CACHE = {}

local function probeDefaultFluidTooltipState(fullType)
    if not fullType or fullType == "" then return nil end
    local cached = DEFAULT_FLUID_STATE_CACHE[fullType]
    if cached ~= nil then
        return cached ~= false and cached or nil
    end
    local item = nil
    if InventoryItemFactory and type(InventoryItemFactory.CreateItem) == "function" then
        local ok, created = pcall(InventoryItemFactory.CreateItem, fullType)
        if ok and created then item = created end
    end
    if not item and type(instanceItem) == "function" then
        local ok, created = pcall(instanceItem, fullType)
        if ok and created then item = created end
    end
    if item and DisplayState and type(DisplayState.ProjectNativeState) == "function" then
        local okP, state = pcall(DisplayState.ProjectNativeState, item, { fullFluid = true, network = true })
        if okP and type(state) == "table"
            and (state.fluidPrimaryType ~= nil or state.fluidAmount ~= nil or state.fluidCapacity ~= nil)
        then
            DEFAULT_FLUID_STATE_CACHE[fullType] = state
            return state
        end
    end
    DEFAULT_FLUID_STATE_CACHE[fullType] = false
    return nil
end

local function projectCompactTooltipState(itemRecord, fullType)
    if not DisplayState or type(DisplayState.ProjectRecord) ~= "function" then
        return nil
    end
    local ok, state, known = pcall(DisplayState.ProjectRecord, itemRecord, { network = true })
    if ok and known == true and type(state) == "table" then
        return state
    end
    -- Fallback for legacy/default-delta CODEC_FLUID bottles whose encoded delta was empty
    if InvConst and tonumber(itemRecord and itemRecord[InvConst.CODEC_ID]) == InvConst.CODEC_FLUID then
        return probeDefaultFluidTooltipState(fullType)
    end
    return nil
end

function Stock.SnapshotItems(record, existingStore, pricingContext)
    local store = existingStore
    local reason
    local audit = I.tradeAudit()
    local auditEnabled = I.auditIsEnabled(audit)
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
                local tooltipState = projectCompactTooltipState(itemRecord, fullType)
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
                            tooltipState = tooltipState,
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
                        tooltipState = tooltipState,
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

function Stock.SnapshotSellRows(physical, pricingContext, itemFilter)
    local rows = {}
    local byKey = {}
    local audit = I.tradeAudit()
    local auditEnabled = I.auditIsEnabled(audit)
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
        local fullType = tostring(I.itemValue(item, "getFullType", "") or "")
        local itemID = tostring(I.itemValue(item, "getID", "") or "")
        if fullType ~= "" and itemID ~= "" and not I.isCurrency(fullType)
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
                tonumber(I.itemValue(item, "getCount", 1)) or 1))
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
