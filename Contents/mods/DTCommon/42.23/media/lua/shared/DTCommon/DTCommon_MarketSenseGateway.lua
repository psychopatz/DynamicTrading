-- Stateless DynamicTrading dependency seam over canonical MarketSense APIs.
-- This module owns no item-universe state, taxonomy cache, or intrinsic price.

DTCommon = DTCommon or {}

local Gateway = DTCommon.MarketSenseGateway or {}
DTCommon.MarketSenseGateway = Gateway

Gateway.VERSION = 1
Gateway.MAX_QUERY_RESULTS = 64

local function api()
    local marketSense = rawget(_G, "MarketSense")
    return type(marketSense) == "table" and marketSense or nil
end

local function text(value, maximum)
    value = tostring(value or "")
    if value == "" then return nil end
    maximum = math.max(1, math.floor(tonumber(maximum) or 192))
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

local function unavailable()
    local marketSense = api()
    if not marketSense then return nil, "marketsense_unavailable" end
    if type(marketSense.QueryItems) ~= "function"
        or type(marketSense.GetCatalogItem) ~= "function"
    then
        return nil, "marketsense_query_unavailable"
    end
    if type(marketSense.IsCatalogReady) == "function"
        and marketSense.IsCatalogReady() ~= true
    then
        return nil, "marketsense_catalog_not_ready"
    end
    return marketSense
end

local function isCurrency(fullType)
    fullType = tostring(fullType or "")
    return fullType == tostring(DTCommon.MONEY_FULL_TYPE or "Base.Money")
        or fullType == "Base.MoneyBundle"
end

local function extractRarity(row)
    if type(row) ~= "table" then return nil end
    if row.rarity and tostring(row.rarity) ~= "" then
        return tostring(row.rarity)
    end
    local expanded = row.expandedTags or row.tags
    if type(expanded) == "table" then
        for i = 1, #expanded do
            local tag = tostring(expanded[i] or "")
            if string.sub(tag, 1, 7) == "Rarity." then
                return string.sub(tag, 8)
            end
        end
    end
    return nil
end

local function factFrom(row)
    if type(row) ~= "table" then return nil end
    local fullType = text(row.fullType, 192)
    local category = text(row.category, 96)
    if not fullType or not category then return nil end
    local availability = type(row.availability) == "table"
        and row.availability or nil
    local srcMod = text(row.sourceModId, 96)
    local stock = nil
    if type(row.stock) == "table" then
        stock = {
            min = math.max(0, math.floor(tonumber(row.stock.min) or 0)),
            max = math.max(0, math.floor(tonumber(row.stock.max) or 0)),
        }
    end
    return {
        fullType = fullType,
        displayName = text(row.displayName or row.name, 128),
        category = category,
        subcategory = text(row.subcategory, 96),
        leaf = text(row.leaf, 96),
        primary = text(row.primary, 96),
        tags = type(row.tags) == "table" and row.tags or nil,
        expandedTags = type(row.expandedTags) == "table" and row.expandedTags or nil,
        rarity = extractRarity(row),
        price = tonumber(row.price),
        stock = stock,
        vesselFloor = tonumber(row.vesselFloor) or 0,
        availabilityStatus = availability
            and text(availability.status, 48) or nil,
        obtainable = availability
            and availability.obtainable == true or false,
        tradeable = not isCurrency(fullType),
        sourceModId = srcMod,
        moduleName = text(row.moduleName, 96),
        workshop = srcMod ~= nil and srcMod ~= "Vanilla" and srcMod ~= "",
    }
end

function Gateway.IsReady()
    local marketSense = api()
    return marketSense ~= nil
        and type(marketSense.QueryItems) == "function"
        and type(marketSense.GetCatalogItem) == "function"
        and (type(marketSense.IsCatalogReady) ~= "function"
            or marketSense.IsCatalogReady() == true)
end

function Gateway.GetCatalogRevision()
    local marketSense = api()
    if marketSense
        and type(marketSense.GetCatalogRevision) == "function"
    then
        return math.max(0, math.floor(tonumber(
            marketSense.GetCatalogRevision()
        ) or 0))
    end
    return 0
end

function Gateway.GetPricingRevision()
    local marketSense = api()
    if marketSense
        and type(marketSense.GetPricingRevision) == "function"
    then
        return math.max(0, math.floor(tonumber(
            marketSense.GetPricingRevision()
        ) or 0))
    end
    return 0
end

function Gateway.Get(fullType)
    local marketSense, reason = unavailable()
    local key = text(fullType, 192)
    if not key then return nil, "item_required" end
    if not marketSense then return nil, reason end

    local ok, row, rowReason = pcall(
        marketSense.GetCatalogItem,
        key
    )
    if not ok then
        return nil, "marketsense_query_failed"
    end
    if type(row) ~= "table" then
        return nil, rowReason or "market_item_unavailable"
    end
    local fact = factFrom(row)
    if not fact then return nil, "market_category_unavailable" end
    return fact
end

function Gateway.GetDisplayName(fullType)
    local key = text(fullType, 192)
    if not key then return "" end
    local fact = Gateway.Get(key)
    if fact and fact.displayName and fact.displayName ~= "" then
        return fact.displayName
    end
    if getScriptManager then
        local ok, mgr = pcall(getScriptManager)
        if ok and mgr and type(mgr.FindItem) == "function" then
            local okItem, scriptItem = pcall(mgr.FindItem, mgr, key)
            if okItem and scriptItem and type(scriptItem.getDisplayName) == "function" then
                local okName, dn = pcall(scriptItem.getDisplayName, scriptItem)
                if okName and dn and tostring(dn) ~= "" then
                    return tostring(dn)
                end
            end
        end
    end
    local shortName = string.gsub(key, "^[^%.]+%.", "")
    shortName = string.gsub(shortName, "_", " ")
    shortName = string.gsub(shortName, "(%l)(%u)", "%1 %2")
    return shortName
end

function Gateway.GetCandidates(category, options)
    local marketSense, reason = unavailable()
    local output = {}
    category = text(category, 96)
    if not category then return output, "category_required" end
    if not marketSense then return output, reason end

    options = type(options) == "table" and options or {}
    local limit = math.max(1, math.min(
        Gateway.MAX_QUERY_RESULTS,
        math.floor(tonumber(options.limit) or 8)
    ))
    local ok, rows, queryReason = pcall(
        marketSense.QueryItems,
        {
            category = category,
            obtainableOnly = options.availableOnly ~= false,
            limit = limit,
        }
    )
    if not ok or type(rows) ~= "table" then
        return output, queryReason or "marketsense_query_failed"
    end
    for _, row in ipairs(rows) do
        local fullType = row and text(row.fullType, 192) or nil
        if fullType and not isCurrency(fullType) then
            output[#output + 1] = fullType
        end
    end
    return output
end

function Gateway.GetStockSeedCandidates(options)
    local marketSense, reason = unavailable()
    local output = {}
    local selected = {}
    if not marketSense then return output, reason end

    options = type(options) == "table" and options or {}
    local limit = math.max(1, math.min(
        Gateway.MAX_QUERY_RESULTS,
        math.floor(tonumber(options.limit) or 32)
    ))
    local defaults = type(options.defaults) == "table"
        and options.defaults or {}

    local function add(row, quantity, fixture)
        if #output >= limit or type(row) ~= "table" then return end
        local fact = factFrom(row)
        if not fact or fact.obtainable ~= true
            or fact.tradeable == false
            or selected[fact.fullType]
        then
            return
        end
        selected[fact.fullType] = true
        output[#output + 1] = {
            fullType = fact.fullType,
            quantity = quantity,
            fixture = fixture == true,
            workshop = tostring(fact.sourceModId or "") ~= "Vanilla"
                and tostring(fact.sourceModId or "") ~= "",
        }
    end

    for _, value in ipairs(defaults) do
        if #output >= limit then break end
        if type(value) == "table" and value.fullType then
            local ok, row = pcall(
                marketSense.GetCatalogItem,
                tostring(value.fullType)
            )
            if ok then add(row, value.quantity, true) end
        end
    end

    if #output < limit then
        local ok, rows = pcall(
            marketSense.QueryItems,
            {
                obtainableOnly = true,
                moddedOnly = true,
                limit = math.min(limit, 8),
            }
        )
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                add(row, 1, false)
                if #output >= limit then break end
            end
        end
    end

    if #output < limit then
        local ok, rows = pcall(
            marketSense.QueryItems,
            {
                obtainableOnly = true,
                limit = limit,
            }
        )
        if ok and type(rows) == "table" then
            for _, row in ipairs(rows) do
                add(row, 1, false)
                if #output >= limit then break end
            end
        end
    end

    return output
end

function Gateway.GetItemMeta(fullType)
    local marketSense, reason = unavailable()
    local key = text(fullType, 192)
    if not key then return nil, "item_required" end
    if not marketSense then return nil, reason end

    local ok, row, rowReason = pcall(marketSense.GetCatalogItem, key, { includeTags = true })
    if not ok then
        return nil, "marketsense_query_failed"
    end
    if type(row) ~= "table" then
        return nil, rowReason or "market_item_unavailable"
    end
    local fact = factFrom(row)
    if not fact then return nil, "market_category_unavailable" end
    if type(marketSense.GetTags) == "function" then
        local okTags, tagInfo = pcall(marketSense.GetTags, key)
        if okTags and type(tagInfo) == "table" then
            if not fact.tags and type(tagInfo.tags) == "table" then
                fact.tags = tagInfo.tags
            end
            if not fact.expandedTags and type(tagInfo.expandedTags) == "table" then
                fact.expandedTags = tagInfo.expandedTags
            end
            if not fact.rarity then
                fact.rarity = extractRarity(tagInfo)
            end
        end
    end
    if not fact.stock and type(marketSense.GetStockRange) == "function" then
        local okStock, range = pcall(marketSense.GetStockRange, key)
        if okStock and type(range) == "table" then
            local lo = math.max(0, math.floor(tonumber(range.min) or 0))
            local hi = math.max(lo, math.floor(tonumber(range.max) or lo))
            if hi > 0 then fact.stock = { min = lo, max = hi } end
        end
    end
    return fact
end

function Gateway.GetStockRange(fullType)
    local marketSense = api()
    local key = text(fullType, 192)
    if not marketSense or not key then return nil end
    if type(marketSense.GetStockRange) == "function" then
        local ok, range = pcall(marketSense.GetStockRange, key)
        if ok and type(range) == "table" then
            local lo = math.max(0, math.floor(tonumber(range.min) or 0))
            local hi = math.max(lo, math.floor(tonumber(range.max) or lo))
            if hi > 0 then return { min = lo, max = hi } end
        end
    end
    if type(marketSense.GetCatalogItem) == "function" then
        local ok, row = pcall(marketSense.GetCatalogItem, key)
        if ok and type(row) == "table" and type(row.stock) == "table" then
            local lo = math.max(0, math.floor(tonumber(row.stock.min) or 0))
            local hi = math.max(lo, math.floor(tonumber(row.stock.max) or lo))
            if hi > 0 then return { min = lo, max = hi } end
        end
    end
    return nil
end

local function sanitizeAxisFilter(value)
    if type(value) == "string" then return text(value, 64) end
    if type(value) == "table" then return value end
    return nil
end

function Gateway.Sample(options)
    local marketSense, reason = unavailable()
    local output = {}
    if not marketSense then return output, reason end
    options = type(options) == "table" and options or {}
    local limit = math.max(1, math.min(
        Gateway.MAX_QUERY_RESULTS,
        math.floor(tonumber(options.limit) or 16)
    ))
    local req = {
        category = options.category and text(options.category, 96) or nil,
        subcategory = options.subcategory and text(options.subcategory, 96) or nil,
        tag = options.tag and text(options.tag, 96) or nil,
        rarity = sanitizeAxisFilter(options.rarity),
        craft = sanitizeAxisFilter(options.craft),
        trade = sanitizeAxisFilter(options.trade),
        tier = sanitizeAxisFilter(options.tier),
        minTier = tonumber(options.minTier),
        maxTier = tonumber(options.maxTier),
        role = sanitizeAxisFilter(options.role),
        theme = sanitizeAxisFilter(options.theme),
        origin = sanitizeAxisFilter(options.origin),
        excludeTags = type(options.excludeTags) == "table" and options.excludeTags or nil,
        obtainableOnly = options.obtainableOnly == nil and true or (options.obtainableOnly == true),
        moddedOnly = options.moddedOnly == true,
        vanillaOnly = options.vanillaOnly == true,
        minPrice = tonumber(options.minPrice),
        maxPrice = tonumber(options.maxPrice),
        seed = options.seed,
        limit = limit,
        includeTags = options.includeTags == true,
    }
    local ok, rows, sampleReason, meta
    if type(marketSense.SampleItems) == "function" then
        ok, rows, sampleReason, meta = pcall(marketSense.SampleItems, req)
    else
        ok, rows, sampleReason, meta = pcall(marketSense.QueryItems, req)
    end
    if not ok or type(rows) ~= "table" then
        return output, sampleReason or "marketsense_sample_failed"
    end
    for i = 1, #rows do
        local fact = factFrom(rows[i])
        if fact and fact.tradeable and (req.obtainableOnly ~= true or fact.obtainable) then
            output[#output + 1] = fact
        end
    end
    return output, nil, meta
end

function Gateway.GetPriceScaleFactor()
    local ms = api()
    local scale = nil
    if ms and type(ms.ItemRuntimeConfig) == "table" and type(ms.ItemRuntimeConfig.pricing) == "table" then
        local mult = tonumber(ms.ItemRuntimeConfig.pricing.baseMultiplier)
        if mult and mult == mult and mult > 0 then
            scale = mult
        else
            local pct = tonumber(ms.ItemRuntimeConfig.pricing.globalPricePercent)
            if pct and pct == pct and pct > 0 then
                scale = pct / 100.0
            end
        end
    end
    if scale == nil and ms and type(ms.GetActivePolicy) == "function" then
        local ok, policy = pcall(ms.GetActivePolicy)
        if ok and type(policy) == "table" and type(policy.global) == "table" then
            local pct = tonumber(policy.global.globalPricePercent)
            if pct and pct == pct and pct > 0 then
                scale = pct / 100.0
            end
        end
    end
    if scale == nil and ms and type(ms.Config) == "table" and type(ms.Config.pricing) == "table" then
        local mult = tonumber(ms.Config.pricing.baseMultiplier)
        if mult and mult == mult and mult > 0 then
            scale = mult
        else
            local pct = tonumber(ms.Config.pricing.globalPricePercent)
            if pct and pct == pct and pct > 0 then
                scale = pct / 100.0
            end
        end
    end
    if scale == nil and ms and type(ms.GetPriceScaleFactor) == "function" then
        local ok, direct = pcall(ms.GetPriceScaleFactor)
        local num = ok and tonumber(direct) or nil
        if num and num == num and num > 0 then
            scale = num
        end
    end
    if scale == nil or scale ~= scale or scale <= 0 then return 1.0 end
    if scale < 0.25 then return 0.25 end
    if scale > 25.0 then return 25.0 end
    return scale
end

-- Canonical mapping from MarketSense 13-category/subcategory/tag facts
-- to Core SurvivorWorld's 6 canonical resource buckets.
function Gateway.ClassifyResourceBucket(factOrFullType)
    local fact = type(factOrFullType) == "table" and factOrFullType
        or (type(factOrFullType) == "string" and Gateway.Get(factOrFullType) or nil)
    if type(fact) ~= "table" then return nil end

    local cat = string.lower(tostring(fact.category or ""))
    local sub = string.lower(tostring(fact.subcategory or ""))
    local tags = fact.expandedTags or fact.tags
    if type(tags) == "table" then
        for i = 1, #tags do
            local low = string.lower(tostring(tags[i] or ""))
            if low == "ammo" or low == "ammobox" or low == "weapon.ammo" or low == "container.ammo" then
                return "ammo"
            end
            if low == "theme.medical" or low == "firstaid" then
                return "medical"
            end
            if low == "liquidfuel" or low == "liquid.fuel" then
                return "materials"
            end
        end
    end

    if sub == "weapon.ammo" or sub == "container.ammo" or string.find(sub, "ammo", 1, true) then
        return "ammo"
    end
    if sub == "liquid.fuel" or string.find(sub, "fuel", 1, true) then
        return "materials"
    end
    if cat == "food" then
        if string.find(sub, "beverage", 1, true) then return "water" end
        return "food"
    end
    if cat == "beverage" or cat == "liquid" then
        return "water"
    end
    if cat == "medical" then
        return "medical"
    end
    if cat == "weapon" or sub == "clothing.protectivegear" then
        return "weapons"
    end
    if cat == "building" or cat == "tool" or cat == "resource"
        or cat == "electronics" or cat == "container"
    then
        return "materials"
    end
    return "materials"
end

function Gateway.Diagnostics()
    local ms = api()
    return {
        version = Gateway.VERSION,
        ready = Gateway.IsReady(),
        catalogRevision = Gateway.GetCatalogRevision(),
        pricingRevision = Gateway.GetPricingRevision(),
        priceScaleFactor = Gateway.GetPriceScaleFactor(),
        sampleSupported = ms ~= nil and type(ms.SampleItems) == "function",
        persistentUniverseState = false,
    }
end

return Gateway
