DTCommon = DTCommon or {}
DTCommon.TraderStock = DTCommon.TraderStock or {}

local Stock = DTCommon.TraderStock
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local Storage = DTCommon.Storage
local Support = DTCommon.TraderSupport
local MarketGateway = DTCommon.MarketSenseGateway
    or require "DTCommon/DTCommon_MarketSenseGateway"
local INITIAL_STOCK_LIMIT = 8
local STOCK_SEED_CANDIDATE_LIMIT = 32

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

function Stock.Quote(fullType, operation, inventoryItem, pricingContext)
    local price = Stock.Price(fullType, inventoryItem)
    local audit = tradeAudit()
    local auditEnabled = auditIsEnabled(audit)
    local pricing = rawget(DTCommon, "MarketPricing")
    local itemContext
    local commercialBase
    local commercialMargin
    local relationshipFactor
    local marketModifier
    local eventPriceMultiplier
    local priceBeforeRounding
    local unitPrice
    operation = string.upper(tostring(operation or DTCommon.OP_BUY))
    if not price.ok then
        if auditEnabled and type(audit.RecordQuote) == "function" then
            audit.RecordQuote(fullType, operation, price)
        end
        return price
    end
    if operation == DTCommon.OP_SELL then
        unitPrice = math.floor(price.intrinsicPrice * 0.5)
        -- This floor applies only after a valid positive MarketSense price.
        unitPrice = math.max(1, unitPrice)
        commercialMargin = 0.5
    elseif operation == DTCommon.OP_BUY then
        unitPrice = price.intrinsicPrice
        commercialMargin = 1
    else
        local result = unavailable(price.fullType, "operation_not_supported")
        if auditEnabled and type(audit.RecordQuote) == "function" then
            audit.RecordQuote(fullType, operation, result)
        end
        return result
    end
    commercialBase = unitPrice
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
    }
    if pricing and type(pricing.GetItemContext) == "function" then
        local ok
        local resolved
        ok, resolved = pcall(pricing.GetItemContext, fullType,
            pricingContext)
        if ok and type(resolved) == "table" then itemContext = resolved end
    end
    marketModifier = tonumber(itemContext.marketModifier) or 0
    marketModifier = math.max(-0.25, math.min(0.25, marketModifier))
    eventPriceMultiplier = tonumber(itemContext.eventPriceMultiplier) or 1
    if eventPriceMultiplier ~= eventPriceMultiplier then
        eventPriceMultiplier = 1
    end
    eventPriceMultiplier = math.max(0, math.min(4, eventPriceMultiplier))
    priceBeforeRounding = commercialBase * (1 + marketModifier)
        * eventPriceMultiplier * relationshipFactor
    unitPrice = math.floor(priceBeforeRounding + 0.5)
    price.operation = operation
    price.unitPrice = math.max(1, unitPrice)
    price.relationshipModifier = modifier
    price.commercialMargin = commercialMargin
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

-- Compatibility helper for the old stock callers.  It deliberately returns
-- nil on an unavailable price; callers must carry the reason instead of
-- inventing a generic fallback amount.
function Stock.MarketPrice(fullType, inventoryItem, pricingContext)
    local quote = Stock.Quote(fullType, DTCommon.OP_BUY, inventoryItem,
        pricingContext)
    if not quote.ok then return nil, quote.reason end
    return quote.unitPrice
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

local function hashToken(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

local function targetItemLimit(spec)
    local requested = type(spec) == "table" and tonumber(spec.itemCount) or nil
    if requested and requested >= 1 then
        return math.min(24, math.floor(requested))
    end
    local specialty = type(spec) == "table" and spec.specialty or nil
    if type(specialty) == "string" and DTCommon.TraderSpecialties and type(DTCommon.TraderSpecialties.Get) == "function" then
        specialty = DTCommon.TraderSpecialties.Get(specialty)
    end
    if type(specialty) == "table" and tonumber(specialty.itemCount) and tonumber(specialty.itemCount) >= 1 then
        return math.min(24, math.floor(tonumber(specialty.itemCount)))
    end
    local cfg = DTCommon and DTCommon.Config or nil
    if cfg and type(cfg.GetStockItemsPerTrader) == "function" then
        return cfg.GetStockItemsPerTrader()
    end
    return INITIAL_STOCK_LIMIT
end

local function seedCandidates(spec)
    if not MarketGateway
        or type(MarketGateway.GetStockSeedCandidates) ~= "function"
    then
        return {}
    end

    spec = type(spec) == "table" and spec or {}
    local limit = targetItemLimit(spec)
    local seedStr = tostring(spec.seed or "")
    local specialty = type(spec.specialty) == "table" and spec.specialty or nil
    if not specialty and type(spec.specialty) == "string"
        and DTCommon.TraderSpecialties
        and type(DTCommon.TraderSpecialties.Get) == "function"
    then
        specialty = DTCommon.TraderSpecialties.Get(spec.specialty)
    end

    local candidates = {}
    local seen = {}

    local maxBasePrice = specialty and tonumber(specialty.maxBasePrice) or nil
    local function tryAdd(fullType, quantity, workshop, fixture, ignoreMaxPrice)
        if #candidates >= limit then return end
        fullType = tostring(fullType or "")
        if fullType == "" or seen[fullType] or isCurrency(fullType) then return end
        local detailsQuote = Stock.Price(fullType)
        if detailsQuote.ok then
            if maxBasePrice and not ignoreMaxPrice then
                local bp = tonumber(detailsQuote.basePrice or detailsQuote.price)
                if bp and bp > maxBasePrice then return end
            end
            seen[fullType] = true
            candidates[#candidates + 1] = {
                fullType = fullType,
                quantity = seedQuantity(quantity),
                workshop = workshop == true,
                fixture = fixture == true,
            }
        end
    end

    -- 1. Specialty + settlement-weighted MarketSense category candidates (seeded per trader)
    if seedStr ~= "" and specialty and type(MarketGateway.GetCandidates) == "function" then
        local categories = specialty.categories or {}
        local qMin = specialty.quantityRange and specialty.quantityRange[1] or 1
        local qMax = specialty.quantityRange and specialty.quantityRange[2] or 4
        local qSpan = math.max(1, qMax - qMin + 1)

        local rankedPool = {}
        for catIndex = 1, #categories do
            local cat = categories[catIndex]
            local items = MarketGateway.GetCandidates(cat, { limit = 32 })
            for i = 1, #(items or {}) do
                local ft = items[i]
                if ft and not isCurrency(ft) then
                    -- Primary categories get a deterministic score bonus so specialty leads stock
                    local score = (hashToken(seedStr .. "|" .. cat .. "|" .. ft) % 10000)
                        - (catIndex == 1 and 3500 or 0)
                    rankedPool[#rankedPool + 1] = {
                        fullType = ft,
                        score = score,
                        qty = qMin + (hashToken(seedStr .. "|qty|" .. ft) % qSpan),
                    }
                end
            end
        end
        table.sort(rankedPool, function(a, b)
            if a.score ~= b.score then return a.score < b.score end
            return a.fullType < b.fullType
        end)
        for i = 1, #rankedPool do
            if #candidates >= limit then break end
            tryAdd(rankedPool[i].fullType, rankedPool[i].qty, false, false)
        end
    end

    -- 2. General MarketSense fill (skip expensive fallback for scrap-tier barterers
    --    once they have at least 2 cheap items).
    local skipGeneralFill = specialty and specialty.tier == "scrap" and #candidates >= 2
    if #candidates < limit and not skipGeneralFill then
        local pool = MarketGateway.GetStockSeedCandidates({
            defaults = (seedStr == "" or #candidates == 0)
                and (DTCommon.DEFAULT_STOCK or {}) or {},
            limit = math.max(STOCK_SEED_CANDIDATE_LIMIT, limit * 3),
        })
        if seedStr ~= "" and type(pool) == "table" and #pool > 1 then
            local shuffled = {}
            for i = 1, #pool do
                shuffled[i] = {
                    item = pool[i],
                    rank = hashToken(seedStr .. "|fill|" .. tostring(pool[i].fullType or i)),
                }
            end
            table.sort(shuffled, function(a, b) return a.rank < b.rank end)
            for i = 1, #shuffled do
                if #candidates >= limit then break end
                local c = shuffled[i].item
                local qty = c.fixture and c.quantity
                    or (1 + (hashToken(seedStr .. "|fq|" .. tostring(c.fullType)) % 4))
                tryAdd(c.fullType, qty, c.workshop, c.fixture)
            end
        else
            for _, candidate in ipairs(pool or {}) do
                if #candidates >= limit then break end
                tryAdd(candidate.fullType, candidate.quantity, candidate.workshop, candidate.fixture)
            end
        end
    end

    return candidates
end

function Stock.New(spec)
    local store = Inventory.createVirtualInventory({
        authority = "server",
        maxWeight = 500,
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

local function computeSellUnitPriceFromBuyQuote(buyQuote)
    local commercialBase = math.max(1, math.floor(buyQuote.intrinsicPrice * 0.5))
    local modifier = tonumber(buyQuote.relationshipModifier) or 0
    if modifier ~= modifier then modifier = 0 end
    modifier = math.max(-0.25, math.min(0.25, modifier))
    local relationshipFactor = 1 + modifier
    local marketModifier = tonumber(buyQuote.marketModifier) or 0
    marketModifier = math.max(-0.25, math.min(0.25, marketModifier))
    local eventPriceMultiplier = tonumber(buyQuote.eventPriceMultiplier) or 1
    if eventPriceMultiplier ~= eventPriceMultiplier then eventPriceMultiplier = 1 end
    eventPriceMultiplier = math.max(0, math.min(4, eventPriceMultiplier))
    local raw = commercialBase * (1 + marketModifier)
        * eventPriceMultiplier * relationshipFactor
    return math.max(1, math.floor(raw + 0.5))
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
            local buyQuote = Stock.Quote(fullType, DTCommon.OP_BUY, nil,
                pricingContext)
            if buyQuote.ok then
                if auditEnabled then
                    local sellQuote = Stock.Quote(fullType, DTCommon.OP_SELL, nil,
                        pricingContext)
                    if sellQuote.ok then
                        accepted = accepted + 1
                        items[#items + 1] = {
                            fullType = tostring(fullType),
                            quantity = math.max(1, math.floor(tonumber(itemRecord[2]) or 1)),
                            unitPrice = buyQuote.unitPrice,
                            sellPrice = sellQuote.unitPrice,
                            availabilityMultiplier = buyQuote.availabilityMultiplier,
                            buyExplanation = buyQuote.explanation,
                            sellExplanation = sellQuote.explanation,
                        }
                    end
                else
                    accepted = accepted + 1
                    items[#items + 1] = {
                        fullType = tostring(fullType),
                        quantity = math.max(1, math.floor(tonumber(itemRecord[2]) or 1)),
                        unitPrice = buyQuote.unitPrice,
                        sellPrice = computeSellUnitPriceFromBuyQuote(buyQuote),
                        availabilityMultiplier = buyQuote.availabilityMultiplier,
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
            local dtItem = math.max(0, clockMs() - tItem0)
            if dtItem > slowMs then
                slowMs = dtItem
                slowItem = fullType
            end
            if quote.ok then
                accepted = accepted + 1
                local quantity = math.max(1, math.floor(
                    tonumber(itemValue(item, "getCount", 1)) or 1))
                local key = fullType .. "\031" .. tostring(quote.unitPrice)
                local row = byKey[key]
                if not row then
                    row = {
                        fullType = fullType,
                        itemIDs = {},
                        itemIDQuantities = {},
                        quantity = 0,
                        unitPrice = quote.unitPrice,
                        availabilityMultiplier = quote.availabilityMultiplier,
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
