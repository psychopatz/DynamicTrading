-- Natural item/category stock & buy-interest Q&A for DynamicTrading conversations.
-- Powered by MarketSense's live catalog (vanilla + modded) and DTCommon.TraderAppetite.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoStockQA = DTCommon.TraderConvoStockQA or {}

local StockQA = DTCommon.TraderConvoStockQA
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"

local CATEGORY_SYNONYMS = {
    food       = { cat = "Food", label = "food" },
    eat        = { cat = "Food", label = "food" },
    snacks     = { cat = "Food", label = "food" },
    seafood    = { cat = "Food", label = "seafood", perishable = true },
    fish       = { cat = "Food", label = "fish", perishable = true },
    fishes     = { cat = "Food", label = "fish", perishable = true },
    cod        = { cat = "Food", label = "cod fish", perishable = true },
    salmon     = { cat = "Food", label = "salmon", perishable = true },
    trout      = { cat = "Food", label = "trout", perishable = true },
    pike       = { cat = "Food", label = "pike", perishable = true },
    perch      = { cat = "Food", label = "perch", perishable = true },
    bass       = { cat = "Food", label = "bass", perishable = true },
    catfish    = { cat = "Food", label = "catfish", perishable = true },
    meat       = { cat = "Food", label = "meat", perishable = true },
    produce    = { cat = "Food", label = "fresh produce", perishable = true },
    vegetables = { cat = "Food", label = "vegetables", perishable = true },
    fruit      = { cat = "Food", label = "fruit", perishable = true },
    canned     = { cat = "Food", tag = "FoodNonPerishable", label = "canned food" },
    meds       = { cat = "Medical", label = "medical supplies" },
    medical    = { cat = "Medical", label = "medical supplies" },
    medicine   = { cat = "Medical", label = "medical supplies" },
    firstaid   = { cat = "Medical", label = "medical supplies" },
    bandages   = { cat = "Medical", label = "medical supplies" },
    bandage    = { cat = "Medical", label = "bandages" },
    painkillers = { cat = "Medical", label = "painkillers" },
    antibiotics = { cat = "Medical", label = "antibiotics" },
    guns       = { cat = "Weapon", sub = "Ranged", label = "firearms" },
    firearms   = { cat = "Weapon", sub = "Ranged", label = "firearms" },
    weapons    = { cat = "Weapon", label = "weapons" },
    ammo       = { cat = "Weapon", sub = "Ammo", label = "ammo" },
    bullets    = { cat = "Weapon", sub = "Ammo", label = "ammo" },
    tools      = { cat = "Tool", label = "tools" },
    clothes    = { cat = "Clothing", label = "clothing" },
    clothing   = { cat = "Clothing", label = "clothing" },
    armor      = { cat = "Clothing", tag = "Protection.Armored", label = "armor" },
    winter     = { cat = "Clothing", tag = "Theme.Winter", label = "winter gear" },
    bags       = { cat = "Container", label = "bags" },
    backpack   = { cat = "Container", label = "backpacks" },
    books      = { cat = "Literature", label = "books" },
    magazines  = { cat = "Literature", label = "magazines" },
    drinks     = { cat = "Liquid", label = "drinks" },
    water      = { cat = "Liquid", label = "water" },
    alcohol    = { tag = "Theme.Alcohol", label = "alcohol" },
    booze      = { tag = "Theme.Alcohol", label = "alcohol" },
    liquor     = { tag = "Theme.Alcohol", label = "liquor" },
    smokes     = { tag = "Theme.Smoking", label = "cigarettes" },
    cigarettes = { tag = "Theme.Smoking", label = "cigarettes" },
    fuel       = { tag = "Theme.Fuel", label = "fuel" },
    gas        = { tag = "Theme.Fuel", label = "fuel" },
    electronics = { cat = "Electronics", label = "electronics" },
    building   = { cat = "Building", label = "building supplies" },
}

local STOP_WORDS = {
    ["a"] = true, ["an"] = true, ["i"] = true, ["meant"] = true, ["ment"] = true,
    ["ive"] = true, ["wanna"] = true, ["just"] = true, ["maybe"] = true,
    ["please"] = true, ["hey"] = true, ["well"] = true, ["here"] = true,
    ["with"] = true, ["from"] = true, ["off"] = true, ["hands"] = true,
    ["do"] = true, ["you"] = true, ["have"] = true, ["got"] = true, ["any"] = true,
    ["some"] = true, ["the"] = true, ["what"] = true, ["are"] = true, ["selling"] = true,
    ["sell"] = true, ["buying"] = true, ["buy"] = true, ["will"] = true, ["take"] = true,
    ["want"] = true, ["need"] = true, ["your"] = true, ["stock"] = true, ["inventory"] = true,
    ["goods"] = true, ["supplies"] = true, ["for"] = true, ["sale"] = true, ["on"] = true,
    ["hand"] = true, ["right"] = true, ["now"] = true, ["there"] = true, ["me"] = true,
    ["my"] = true, ["can"] = true, ["could"] = true, ["would"] = true, ["show"] = true,
    ["tell"] = true, ["about"] = true, ["in"] = true, ["of"] = true, ["to"] = true,
    ["is"] = true, ["it"] = true, ["this"] = true, ["that"] = true, ["looking"] = true,
    ["interested"] = true, ["policy"] = true, ["accepting"] = true, ["accept"] = true,
}

local function marketSenseGateway()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw then return gw end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function extractSubject(rawText)
    local lower = string.lower(tostring(rawText or ""))
    lower = lower:gsub("[^%w%s%-]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if lower == "" then return nil, {}, nil end
    local words = {}
    local qty = nil
    for w in string.gmatch(lower, "[%w%-]+") do
        if string.match(w, "^%d+$") then
            qty = qty or tonumber(w)
        elseif #w >= 2 and not STOP_WORDS[w] then
            words[#words + 1] = w
        end
    end
    if #words == 0 then return nil, {}, qty end
    return table.concat(words, " "), words, qty
end

local function factHasTag(fact, tag)
    if type(fact) ~= "table" or type(fact.tags) ~= "table" then return false end
    for i = 1, #fact.tags do
        if tostring(fact.tags[i]) == tag then return true end
    end
    return false
end

local function matchesFilter(fact, filter)
    if type(fact) ~= "table" or type(filter) ~= "table" then return false end
    if filter.cat and tostring(fact.category or "") ~= filter.cat then return false end
    if filter.sub and tostring(fact.subcategory or "") ~= filter.sub then return false end
    if filter.tag and not factHasTag(fact, filter.tag) then return false end
    return true
end

local function matchesSubjectWords(words, rawType, displayName, fact)
    local shortName = string.lower(string.gsub(tostring(rawType or ""), "^[^%.]+%.", ""))
    local dispL = string.lower(tostring(displayName or ""))
    local catL = string.lower(tostring(type(fact) == "table" and fact.category or ""))
    local leafL = string.lower(tostring(type(fact) == "table" and (fact.leaf or fact.primary) or ""))
    local matched = 0
    for i = 1, #words do
        local w = words[i]
        local singular = (#w > 3 and string.sub(w, -1) == "s") and string.sub(w, 1, -2) or w
        if string.find(dispL, w, 1, true) or string.find(dispL, singular, 1, true)
            or string.find(shortName, w, 1, true) or string.find(shortName, singular, 1, true)
            or catL == w or catL == singular
            or string.find(leafL, singular, 1, true)
        then
            matched = matched + 1
        end
    end
    return matched > 0 and matched >= #words
end

local function lookupCatalogSample(subject, words, gateway)
    local ms = _G.MarketSense
    local catalog = ms and ms.ItemsRegistry and ms.ItemsRegistry.state and ms.ItemsRegistry.state.catalog or nil
    if type(catalog) ~= "table" or type(catalog.items) ~= "table" then
        return nil, nil, nil
    end
    local bestFT, bestEntry, bestDisp = nil, nil, nil
    for fullType, entry in pairs(catalog.items) do
        local disp = (gateway and type(gateway.GetDisplayName) == "function")
            and gateway.GetDisplayName(fullType)
            or (type(entry) == "table" and entry.displayName)
            or string.gsub(tostring(fullType), "^[^%.]+%.", "")
        if matchesSubjectWords(words, fullType, disp, entry) then
            local dispL = string.lower(tostring(disp))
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

local function formatItemChip(displayName, qty, fact, gateway, fullType)
    local price = type(fact) == "table" and tonumber(fact.price) or nil
    if not price and gateway and type(gateway.GetPrice) == "function" then
        price = tonumber(gateway.GetPrice(fullType))
    end
    if price and price > 0 then
        return string.format("%s (x%d, ~$%d)", tostring(displayName), qty, math.floor(price + 0.5))
    end
    return string.format("%s (x%d)", tostring(displayName), qty)
end

local function resolveCategorySynonym(words)
    if type(words) ~= "table" then return nil end
    for i = 1, #words do
        local syn = CATEGORY_SYNONYMS[words[i]]
        if syn then return syn end
    end
    return nil
end

function StockQA.AnswerStockQuery(traderID, queryText)
    local rec = Context.RecordFor(traderID)
    local storage = DTCommon and DTCommon.Storage or nil
    if not rec or not storage or type(storage.LoadInventory) ~= "function" then
        local subject, words = extractSubject(queryText)
        if subject then
            local syn = resolveCategorySynonym(words)
            local label = (syn and syn.label) or subject
            return "Let me check my packs for " .. label .. " - open trade and I'll show you what I've got left."
        end
        return "I've got a few supplies packed, come meet me if you want to look."
    end
    local ok, store = pcall(storage.LoadInventory, rec)
    if not ok or type(store) ~= "table" then
        return "My packs are closed up right now, catch me when we meet."
    end
    local rows = {}
    if type(store.getItems) == "function" then
        local okItems, list = pcall(store.getItems, store)
        if okItems and type(list) == "table" then rows = list end
    elseif type(store.items) == "table" then
        rows = store.items
    end

    local gateway = marketSenseGateway()
    local subject, words = extractSubject(queryText)
    local catFilter = nil
    if #words == 1 and CATEGORY_SYNONYMS[words[1]] then
        catFilter = CATEGORY_SYNONYMS[words[1]]
    elseif #words >= 1 then
        for i = 1, #words do
            if CATEGORY_SYNONYMS[words[i]] then
                catFilter = CATEGORY_SYNONYMS[words[i]]
                break
            end
        end
    end

    -- If player asked for a specific item not in CATEGORY_SYNONYMS (e.g. "apple"),
    -- resolve its MarketSense category so we can offer closest same-category alternatives!
    local fallbackCat, fallbackCatLabel = nil, nil
    if subject and not catFilter then
        local _, sampleEntry = lookupCatalogSample(subject, words, gateway)
        if type(sampleEntry) == "table" and sampleEntry.category then
            fallbackCat = tostring(sampleEntry.category)
            fallbackCatLabel = string.lower(fallbackCat)
        end
    end

    local exactMatches, catMatches, allChips, seen = {}, {}, {}, {}
    for _, item in ipairs(rows) do
        local rawType = type(item) == "table" and tostring(item.fullType or item.type or item.id or "") or ""
        local shortName = string.gsub(rawType, "^[^%.]+%.", "")
        if shortName ~= "" and not seen[shortName] then
            seen[shortName] = true
            local fact = (gateway and type(gateway.Get) == "function") and gateway.Get(rawType) or nil
            local displayName = (gateway and type(gateway.GetDisplayName) == "function")
                and gateway.GetDisplayName(rawType) or shortName
            local qty = type(item) == "table" and math.max(1, math.floor(tonumber(item.qty or item.count) or 1)) or 1
            local chip = formatItemChip(displayName, qty, fact, gateway, rawType)
            allChips[#allChips + 1] = chip
            if subject then
                if catFilter and matchesFilter(fact, catFilter) then
                    exactMatches[#exactMatches + 1] = chip
                elseif matchesSubjectWords(words, rawType, displayName, fact) then
                    exactMatches[#exactMatches + 1] = chip
                elseif fallbackCat and type(fact) == "table" and tostring(fact.category or "") == fallbackCat then
                    catMatches[#catMatches + 1] = chip
                end
            end
        end
    end

    if #allChips == 0 then
        return "I'm running light right now - mostly just looking to buy."
    end
    if subject then
        if #exactMatches > 0 then
            local shown = {}
            for i = 1, math.min(4, #exactMatches) do shown[i] = exactMatches[i] end
            local tail = #exactMatches > 4 and ", plus a few more." or "."
            return "Yeah, I've got " .. table.concat(shown, ", ") .. tail
        end
        if #catMatches > 0 then
            local shown = {}
            for i = 1, math.min(3, #catMatches) do shown[i] = catMatches[i] end
            return "No " .. subject .. " on me right now - closest "
                .. tostring(fallbackCatLabel or "gear") .. " I've got is "
                .. table.concat(shown, ", ") .. "."
        end
        local what = (catFilter and catFilter.label) or subject
        return "Fresh out of " .. what .. " right now - you'll want to hail another trader for that."
    end

    local shown = {}
    for i = 1, math.min(4, #allChips) do shown[i] = allChips[i] end
    local suffix = #allChips > 4 and ", plus a few more things." or "."
    return "Right now I'm carrying " .. table.concat(shown, ", ") .. suffix
end

local function selectorMentionsCategory(list, cat)
    if type(list) ~= "table" or not cat then return false end
    local catL = string.lower(tostring(cat))
    for i = 1, #list do
        if string.find(string.lower(tostring(list[i] or "")), catL, 1, true) then
            return true
        end
    end
    return false
end

function StockQA.AnswerSpecificBuyingQuery(traderID, context, rawText)
    local subject, words, qty = extractSubject(rawText)
    if not subject then return nil end

    local rec = Context.RecordFor(traderID)
    local gateway = marketSenseGateway()
    local fullType, entry, displayName = lookupCatalogSample(subject, words, gateway)

    local appetite = rawget(DTCommon, "TraderAppetite")
    if rec and fullType and appetite and type(appetite.Evaluate) == "function" then
        local storage = DTCommon and DTCommon.Storage or nil
        local store = nil
        if storage and type(storage.LoadInventory) == "function" then
            local okS, loadedS = pcall(storage.LoadInventory, rec)
            if okS and type(loadedS) == "table" then store = loadedS end
        end

        local okE, eval = pcall(appetite.Evaluate, rec, store, fullType, nil, nil, {})
        if okE and type(eval) == "table" then
            local name = tostring(displayName or subject)
            local basePrice = (type(entry) == "table" and tonumber(entry.price))
                or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(fullType)))
                or 0
            local mult = tonumber(eval.multiplier or eval.appetiteMultiplier) or 1.0
            local est = math.max(1, math.floor(basePrice * mult + 0.5))

            if eval.accepted == false or mult <= 0.05 then
                local quirk = type(appetite.ResolveQuirk) == "function" and appetite.ResolveQuirk(rec) or "none"
                if quirk == "teetotaler" and factHasTag(entry, "Theme.Alcohol") then
                    return "Not buying " .. name .. " - I don't touch booze. Save your pack weight."
                end
                return "Not buying " .. name .. " right now - no use for it on my route."
            end
            local qtyPrefix = (qty and qty > 1) and (tostring(qty) .. " " .. name) or name
            if mult >= 1.15 then
                return string.format(
                    "Definitely - I'm paying well for %s right now (roughly ~$%d each depending on condition).",
                    qtyPrefix, est
                )
            end
            if basePrice > 0 then
                return string.format(
                    "Yeah, I'll buy %s - probably around ~$%d each depending on condition.",
                    qtyPrefix, est
                )
            end
            return "Yeah, I can take " .. qtyPrefix .. " off your hands if it's in decent shape."
        end
    end

    -- Grounded category/archetype fallback when MarketSense or live TraderRecord
    -- has no exact item hit (e.g. broad category queries like "seafood" or offline sandbox).
    local syn = resolveCategorySynonym(words)
    local label = (qty and qty > 1)
        and (tostring(qty) .. " " .. subject)
        or ((syn and syn.label) or subject)
    local specID = (rec and (rec.sp or (rec.ca and rec.ca.specialtyID)))
        or (type(context) == "table" and (context.specialtyID or context.archetypeID))
        or nil
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local arch = specID and archReg and type(archReg.Get) == "function" and archReg.Get(specID) or nil
    local buyPolicy = arch and arch.buyPolicy or nil
    if syn and buyPolicy then
        if selectorMentionsCategory(buyPolicy.refuses, syn.cat) then
            return "Not buying " .. label .. " right now - doesn't move on my route."
        end
        if selectorMentionsCategory(buyPolicy.prefers, syn.cat) then
            return "Definitely - I'm always looking for " .. label .. ". Show me what you've got when we trade."
        end
    end
    if syn and syn.perishable then
        if qty and qty > 1 then
            return "If those " .. label .. " are still fresh, yeah - I can take them off your hands. Let's open trade and take a look."
        end
        return "If " .. label .. " is still fresh, yeah - I can take it off your hands. Let's open trade and take a look."
    end
    if syn then
        if qty and qty > 1 then
            return "Yeah, I can take those " .. label .. " off your hands if they're in decent shape - let's open trade and see what you've got."
        end
        return "Yeah, I can take " .. label .. " off your hands if it's in decent shape - let's open trade and see what you've got."
    end
    if qty and qty > 1 then
        return "Bring those " .. label .. " up when we trade - if they're in decent shape, I'll make you a fair offer."
    end
    return "Bring " .. label .. " up when we trade - if it's in decent shape, I'll make you a fair offer."
end

-- Plug trader stock into Core's reusable NPC inventory autocomplete provider.
do
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.Semantics
        and PsychopatzCore.ConvoEngine.Semantics.Autocomplete or nil
    if ac and type(ac.RegisterNpcInventoryProvider) == "function" then
        ac.RegisterNpcInventoryProvider("dtcommon.trader_stock", function(options)
            local ctx = type(options) == "table" and options.context or nil
            local traderID = (type(ctx) == "table" and (ctx.traderID or ctx.targetID))
                or (type(options) == "table" and options.traderID) or nil
            if not traderID or tostring(traderID) == "" then return nil end
            local rows = collectStockRows(tostring(traderID))
            if type(rows) ~= "table" or #rows == 0 then return nil end
            local out = {}
            for i = 1, #rows do
                local name = rows[i] and rows[i].name
                if name and tostring(name) ~= "" then
                    out[#out + 1] = tostring(name)
                end
            end
            return out
        end)
    end
end

return StockQA
