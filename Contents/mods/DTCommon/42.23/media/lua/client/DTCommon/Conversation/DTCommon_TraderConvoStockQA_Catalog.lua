-- Item name humanizing, catalog lookup, comparator sorting, and unified SP/MP
-- stock row collection for DTCommon.TraderConvoStockQA (<= 190 LOC).
-- Kahlua2-safe Lua 5.1; uses PC_Util.sort with static comparators.

DTCommon = DTCommon or {}

local Catalog = {}
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local NUMBER_WORDS = {
    [1] = "a", [2] = "a couple of", [3] = "three", [4] = "four", [5] = "five",
}

function Catalog.MarketSenseGateway()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw then return gw end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
    return (ok and type(loaded) == "table") and loaded or nil
end

function Catalog.HumanizeItemName(rawName, fullType)
    local text = tostring(rawName or "")
    local ft = tostring(fullType or "")
    if text == "" or text == ft then
        text = string.gsub(ft, "^[^%.]+%.", "")
    end
    if not string.find(text, "_", 1, true) and string.find(text, " ", 1, true) then
        return text
    end
    text = string.gsub(text, "DOWN$", "")
    text = string.gsub(text, "UP$", "")
    text = string.gsub(text, "OPEN$", "")
    text = string.gsub(text, "CLOSED$", "")
    local bagRest = string.match(text, "^Bag_(.+)$")
    if bagRest then
        text = bagRest .. " Bag"
    else
        local jacketRest = string.match(text, "^Jacket_(.+)$")
        if jacketRest then
            text = jacketRest .. " Jacket"
        else
            local needleRest = string.match(text, "^Needle_(.+)$")
            if needleRest then
                text = needleRest .. " Needle"
            else
                local hatRest = string.match(text, "^Hat_(.+)$")
                if hatRest then text = hatRest .. " Hat" end
            end
        end
    end
    text = string.gsub(text, "_", " ")
    text = string.gsub(text, "(%l)(%u)", "%1 %2")
    text = string.gsub(text, "ALICEpack", "ALICE Pack")
    text = string.gsub(text, "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return text ~= "" and text or "item"
end

function Catalog.IndefiniteArticle(noun)
    local first = string.lower(string.sub(tostring(noun or ""), 1, 1))
    if first == "a" or first == "e" or first == "i" or first == "o" or first == "u" then
        return "an"
    end
    return "a"
end

function Catalog.PluralizeSimple(noun)
    local s = tostring(noun or "item")
    local lower = string.lower(s)
    if string.sub(lower, -1) == "s" then return s end
    if string.sub(lower, -1) == "x" or string.sub(lower, -1) == "z"
        or string.sub(lower, -2) == "ch" or string.sub(lower, -2) == "sh"
    then
        return s .. "es"
    end
    if string.sub(lower, -1) == "y" and not string.match(lower, "[aeiou]y$") then
        return string.sub(s, 1, -2) .. "ies"
    end
    return s .. "s"
end

function Catalog.FormatSpokenChip(displayName, qty, unitPrice)
    local name = Catalog.HumanizeItemName(displayName)
    local q = math.max(1, math.floor(tonumber(qty) or 1))
    local price = tonumber(unitPrice)
    local qtyPhrase
    if q == 1 then
        qtyPhrase = Catalog.IndefiniteArticle(name) .. " " .. name
    elseif NUMBER_WORDS[q] then
        qtyPhrase = NUMBER_WORDS[q] .. " " .. Catalog.PluralizeSimple(name)
    else
        qtyPhrase = tostring(q) .. " " .. Catalog.PluralizeSimple(name)
    end
    if price and price > 0 then
        local rounded = math.floor(price + 0.5)
        if q == 1 then
            return string.format("%s (around $%d)", qtyPhrase, rounded)
        end
        return string.format("%s (about $%d each)", qtyPhrase, rounded)
    end
    return qtyPhrase
end

function Catalog.LookupCatalogSample(subject, words, gateway, matchWordsFn)
    local ms = _G.MarketSense
    local catalog = ms and ms.ItemsRegistry and ms.ItemsRegistry.state and ms.ItemsRegistry.state.catalog or nil
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" or type(matchWordsFn) ~= "function" then
        return nil, nil, nil
    end
    local bestFT, bestEntry, bestDisp = nil, nil, nil
    for fullType, entry in pairs(catalog.items) do
        local disp = (gateway and type(gateway.GetDisplayName) == "function")
            and gateway.GetDisplayName(fullType)
            or (type(entry) == "table" and entry.displayName)
            or string.gsub(tostring(fullType), "^[^%.]+%.", "")
        if matchWordsFn(words, fullType, disp, entry) then
            local dispL = string.lower(Catalog.HumanizeItemName(disp, fullType))
            if dispL == subject then
                return fullType, entry, disp
            end
            if not bestFT or #dispL < #tostring(bestDisp or "") then
                bestFT, bestEntry, bestDisp = fullType, entry, disp
            end
        end
    end
    return bestFT, bestEntry, bestDisp
end

local function resolvePricingContext(rec, context)
    local player = (type(context) == "table" and context.player)
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer())
        or nil
    local pricing = rawget(DTCommon, "MarketPricing")
    if rec and pricing and type(pricing.BuildContext) == "function" then
        local ok, pCtx = pcall(pricing.BuildContext, rec, player)
        if ok and type(pCtx) == "table" then
            pCtx.traderRecord = rec
            return pCtx
        end
    end
    local policy = rawget(DTCommon, "TraderPolicy")
    if rec and policy and type(policy.PriceContext) == "function" then
        local ok, pCtx = pcall(policy.PriceContext, rec, player)
        if ok and type(pCtx) == "table" then
            pCtx.traderRecord = rec
            return pCtx
        end
    end
    return rec and { traderRecord = rec } or nil
end

Catalog.ResolvePricingContext = resolvePricingContext

local function resolveLiveBuyPrice(ft, itemRec, fact, stockMod, gateway, pCtx)
    local base = (type(fact) == "table" and tonumber(fact.price))
        or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(ft)))
        or nil
    local recFactor = 1.0
    if stockMod and type(stockMod.ComputeRecordFactor) == "function" and type(itemRec) == "table" then
        local okF, rf = pcall(stockMod.ComputeRecordFactor, itemRec)
        if okF and tonumber(rf) and tonumber(rf) > 0 then recFactor = tonumber(rf) end
    end
    if stockMod and type(stockMod.Quote) == "function" and type(pCtx) == "table" then
        local okQ, q = pcall(stockMod.Quote, ft, DTCommon.OP_BUY or "BUY", nil, pCtx)
        if okQ and type(q) == "table" and q.ok and tonumber(q.unitPrice) then
            local price = tonumber(q.unitPrice)
            if recFactor ~= 1.0 then
                price = math.max(1, math.floor((price * recFactor) + 0.5))
            end
            return math.max(1, math.floor(price + 0.5)), recFactor
        end
    end
    return base and math.max(1, math.floor(base + 0.5)) or nil, recFactor
end

local function isFactPerishable(fact)
    if type(fact) ~= "table" then return false end
    if tostring(fact.subcategory or "") == "Perishable" then return true end
    local src = fact.expandedTags or fact.tags
    if type(src) == "table" then
        for i = 1, #src do
            local t = tostring(src[i])
            if t == "Trade.Perishable" or t == "FoodPerishable" then return true end
        end
    end
    return false
end

function Catalog.CollectStockRows(traderID, context)
    local tid = tostring(traderID or "")
    local rec = Context.RecordFor(tid)
    local storage = DTCommon and DTCommon.Storage or nil
    local gateway = Catalog.MarketSenseGateway()
    local stockMod = rawget(DTCommon, "TraderStock")
    local rows = {}
    if rec and storage and type(storage.LoadInventory) == "function" then
        local ok, store = pcall(storage.LoadInventory, rec)
        if ok and type(store) == "table" and type(store.iterate) == "function" then
            local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
            local pCtx = resolvePricingContext(rec, context)
            if type(pCtx) == "table" then pCtx.traderStore = store end
            local iter = store:iterate()
            local itemRec = iter()
            while itemRec do
                local ft = nil
                if type(itemRec) == "table" and type(itemRec.fullType) == "string" and itemRec.fullType ~= "" then
                    ft = itemRec.fullType
                elseif type(itemRec) == "table" and tonumber(itemRec[1]) and invMod and type(invMod.getItemFullType) == "function" then
                    ft = invMod.getItemFullType(itemRec[1])
                end
                if ft and ft ~= "" then
                    local fact = gateway and type(gateway.Get) == "function" and gateway.Get(ft) or nil
                    local rawDisp = (gateway and type(gateway.GetDisplayName) == "function")
                        and gateway.GetDisplayName(ft) or string.gsub(ft, "^[^%.]+%.", "")
                    local livePrice, recFactor = resolveLiveBuyPrice(ft, itemRec, fact, stockMod, gateway, pCtx)
                    rows[#rows + 1] = {
                        fullType = tostring(ft),
                        name = Catalog.HumanizeItemName(rawDisp, ft),
                        qty = math.max(1, math.floor(tonumber(itemRec[2] or itemRec.qty or itemRec.count) or 1)),
                        category = type(fact) == "table" and fact.category or nil,
                        subcategory = type(fact) == "table" and fact.subcategory or nil,
                        primary = type(fact) == "table" and fact.primary or nil,
                        tags = type(fact) == "table" and (fact.expandedTags or fact.tags) or nil,
                        isPerishable = isFactPerishable(fact),
                        recordFactor = recFactor,
                        unitPrice = livePrice,
                    }
                end
                itemRec = iter()
            end
        end
    end
    if #rows == 0 then
        local client = DTCommon and DTCommon.Client or nil
        local summary = client and type(client.StockSummaries) == "table" and client.StockSummaries[tid] or nil
        if type(summary) == "table" and type(summary.items) == "table" then
            for i = 1, #summary.items do
                local s = summary.items[i]
                if type(s) == "table" and s.fullType then
                    rows[#rows + 1] = {
                        fullType = tostring(s.fullType),
                        name = Catalog.HumanizeItemName(s.name, s.fullType),
                        qty = math.max(1, math.floor(tonumber(s.qty) or 1)),
                        unitPrice = tonumber(s.unitPrice),
                        category = s.category,
                        subcategory = s.subcategory,
                        primary = s.primary,
                        tags = type(s.tags) == "table" and s.tags or nil,
                        isPerishable = tostring(s.subcategory or "") == "Perishable",
                    }
                end
            end
        end
    end
    return rows
end

local function compareCheapest(a, b)
    local pa = tonumber(a.unitPrice) or 999999
    local pb = tonumber(b.unitPrice) or 999999
    if pa ~= pb then return pa < pb end
    return tostring(a.displayName) < tostring(b.displayName)
end

local function compareBest(a, b)
    local pa = tonumber(a.unitPrice) or 0
    local pb = tonumber(b.unitPrice) or 0
    if pa ~= pb then return pa > pb end
    return tostring(a.displayName) < tostring(b.displayName)
end

function Catalog.SortByComparator(entries, cmpKind)
    if type(entries) ~= "table" or #entries <= 1 then return entries end
    if cmpKind == "cheapest" then
        PC_Util.sort(entries, compareCheapest)
    elseif cmpKind == "best" then
        PC_Util.sort(entries, compareBest)
    end
    return entries
end

return Catalog
