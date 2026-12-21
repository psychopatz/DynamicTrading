local Stub = {}

local function copy(value)
    if type(value) ~= "table" then return value end
    local output = {}
    for key, child in pairs(value) do
        output[key] = copy(child)
    end
    return output
end

local function normalizeRow(fullType, row)
    row = copy(type(row) == "table" and row or {})
    row.fullType = row.fullType or fullType
    row.moduleName = row.moduleName
        or tostring(row.fullType):match("^([^%.]+)")
        or "Base"
    row.sourceModId = row.sourceModId
        or (row.moduleName == "Base" and "Vanilla" or row.moduleName)
    row.category = row.category or "Misc"
    row.primary = row.primary or row.category
    row.availability = row.availability or {
        status = "obtainable",
        obtainable = true,
    }
    if row.availability.obtainable == nil then
        row.availability.obtainable =
            tostring(row.availability.status or "") == "obtainable"
            or tostring(row.availability.status or "") == "cached"
    end
    return row
end

function Stub.New(rows, options)
    rows = type(rows) == "table" and rows or {}
    options = type(options) == "table" and options or {}
    local normalized = {}
    for fullType, row in pairs(rows) do
        normalized[fullType] = normalizeRow(fullType, row)
    end

    local api = {}
    api._rows = normalized
    api._queryCalls = 0
    api._exactCalls = 0
    api._allKnownCalls = 0
    api._catalogRevision = tonumber(options.catalogRevision) or 1
    api._pricingRevision = tonumber(options.pricingRevision) or 1

    function api.IsCatalogReady()
        return options.ready ~= false
    end

    function api.GetCatalogRevision()
        return api._catalogRevision
    end

    function api.GetPricingRevision()
        return api._pricingRevision
    end

    function api.GetCatalogItem(fullType)
        api._exactCalls = api._exactCalls + 1
        return copy(normalized[tostring(fullType or "")])
    end

    function api.QueryItems(query)
        api._queryCalls = api._queryCalls + 1
        query = type(query) == "table" and query or {}
        local keys = {}
        for fullType, row in pairs(normalized) do
            local categoryOK = not query.category
                or tostring(row.category) == tostring(query.category)
            local obtainableOK = not query.obtainableOnly
                or (row.availability
                    and row.availability.obtainable == true)
            local moddedOK = not query.moddedOnly
                or tostring(row.sourceModId or "") ~= "Vanilla"
            if categoryOK and obtainableOK and moddedOK then
                keys[#keys + 1] = fullType
            end
        end
        table.sort(keys, function(a, b) return a < b end)
        local output = {}
        local offset = math.max(0, math.floor(
            tonumber(query.offset) or 0
        ))
        local limit = math.max(1, math.floor(
            tonumber(query.limit) or 32
        ))
        for index = offset + 1, math.min(#keys, offset + limit) do
            output[#output + 1] = copy(normalized[keys[index]])
        end
        return output, nil, {
            revision = api._catalogRevision,
            total = #keys,
            offset = offset,
            limit = limit,
            nextOffset = offset + limit < #keys
                and offset + limit or nil,
        }
    end

    function api.GetStockRange(fullType)
        local row = normalized[tostring(fullType or "")]
        if row and type(row.stock) == "table" then
            return {
                min = math.max(0, math.floor(tonumber(row.stock.min) or 0)),
                max = math.max(0, math.floor(tonumber(row.stock.max) or 0)),
            }
        end
        return nil
    end

    function api.SampleItems(query)
        api._queryCalls = api._queryCalls + 1
        query = type(query) == "table" and query or {}
        local keys = {}
        local wantSub = query.subcategory and tostring(query.subcategory) or nil
        if wantSub and query.category and not string.find(wantSub, ".", 1, true) then
            wantSub = tostring(query.category) .. "." .. wantSub
        end
        local wantRarity = query.rarity and tostring(query.rarity) or nil
        local wantTag = query.tag and tostring(query.tag) or nil
        local minPrice = tonumber(query.minPrice)
        local maxPrice = tonumber(query.maxPrice)
        local obtainableOnly = query.obtainableOnly == nil and true or (query.obtainableOnly == true)
        for fullType, row in pairs(normalized) do
            local ok = row.policyBlocked ~= true
            if ok and query.category and tostring(row.category) ~= tostring(query.category) then ok = false end
            if ok and wantSub then
                local rSub = tostring(row.subcategory or "")
                local rKey = string.find(rSub, ".", 1, true) and rSub or (tostring(row.category or "") .. "." .. rSub)
                if rKey ~= wantSub then ok = false end
            end
            if ok and obtainableOnly and not (row.availability and row.availability.obtainable == true) then ok = false end
            if ok and query.moddedOnly and tostring(row.sourceModId or "") == "Vanilla" then ok = false end
            if ok and query.vanillaOnly and tostring(row.sourceModId or "") ~= "Vanilla" then ok = false end
            if ok and wantTag then
                local found = false
                for _, t in ipairs(row.expandedTags or row.tags or {}) do
                    if t == wantTag then found = true break end
                end
                if not found then ok = false end
            end
            if ok and wantRarity then
                local found = tostring(row.rarity or "") == wantRarity
                if not found then
                    local needle = string.find(wantRarity, ".", 1, true) and wantRarity or ("Rarity." .. wantRarity)
                    for _, t in ipairs(row.expandedTags or row.tags or {}) do
                        if t == needle then found = true break end
                    end
                end
                if not found then ok = false end
            end
            if ok and (minPrice or maxPrice) then
                local p = tonumber(row.price)
                if not p or (minPrice and p < minPrice) or (maxPrice and p > maxPrice) then ok = false end
            end
            if ok then keys[#keys + 1] = fullType end
        end
        table.sort(keys, function(a, b) return a < b end)
        local limit = math.max(1, math.floor(tonumber(query.limit) or 16))
        local n = #keys
        if n == 0 then
            return {}, nil, { revision = api._catalogRevision, total = 0, sampled = 0 }
        end
        local seed = 5381
        local s = tostring(query.seed or "stub")
        for i = 1, #s do seed = (seed * 33 + string.byte(s, i)) % 2147483647 end
        local step = math.max(1, math.floor(n * 0.61803398875))
        local function gcd(a, b) while b ~= 0 do a, b = b, a % b end return a end
        while gcd(step, n) ~= 1 do step = (step % n) + 1 end
        local cursor = (seed % n) + 1
        local output = {}
        local count = math.min(n, limit)
        for _ = 1, count do
            output[#output + 1] = copy(normalized[keys[cursor]])
            cursor = ((cursor - 1 + step) % n) + 1
        end
        return output, nil, { revision = api._catalogRevision, total = n, sampled = #output }
    end

    function api.GetPriceDetails(fullType, ...)
        if type(options.getPriceDetails) == "function" then
            return options.getPriceDetails(fullType, ...)
        end
        local row = normalized[tostring(fullType or "")]
        if not row then return nil end
        return { price = tonumber(row.price) or 100 }
    end

    function api.GetPriceDetailsForInstance(fullType, item, ...)
        if type(options.getPriceDetailsForInstance) == "function" then
            return options.getPriceDetailsForInstance(
                fullType, item, ...
            )
        end
        return api.GetPriceDetails(fullType, ...)
    end

    function api.GetAllKnownItems()
        api._allKnownCalls = api._allKnownCalls + 1
        error("DynamicTrading test called forbidden GetAllKnownItems()")
    end

    return api
end

return Stub
