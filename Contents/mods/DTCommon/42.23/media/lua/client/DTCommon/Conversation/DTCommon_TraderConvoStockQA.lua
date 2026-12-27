-- Natural item/category stock, buy-interest, price-explanation, and haggle Q&A
-- for DynamicTrading conversations. Powered by MarketSense's live catalog,
-- DTCommon.TraderAppetite, DTCommon.SettlementMarket, and Core social standing.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoStockQA = DTCommon.TraderConvoStockQA or {}

local StockQA = DTCommon.TraderConvoStockQA
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"

local CATEGORY_SYNONYMS = {
    food        = { cat = "Food", label = "food" },
    eat         = { cat = "Food", label = "food" },
    hungry      = { cat = "Food", label = "food", urgent = "food" },
    starving    = { cat = "Food", label = "food", urgent = "food" },
    snacks      = { cat = "Food", label = "food" },
    seafood     = { cat = "Food", label = "seafood", perishable = true },
    fish        = { cat = "Food", label = "fish", perishable = true },
    fishes      = { cat = "Food", label = "fish", perishable = true },
    cod         = { cat = "Food", label = "cod fish", perishable = true },
    salmon      = { cat = "Food", label = "salmon", perishable = true },
    trout       = { cat = "Food", label = "trout", perishable = true },
    meat        = { cat = "Food", label = "meat", perishable = true },
    produce     = { cat = "Food", label = "fresh produce", perishable = true },
    vegetables  = { cat = "Food", label = "vegetables", perishable = true },
    fruit       = { cat = "Food", label = "fruit", perishable = true },
    canned      = { cat = "Food", tag = "FoodNonPerishable", label = "canned food" },
    meds        = { cat = "Medical", label = "medical supplies" },
    medical     = { cat = "Medical", label = "medical supplies" },
    medicine    = { cat = "Medical", label = "medical supplies" },
    firstaid    = { cat = "Medical", label = "medical supplies" },
    bleeding    = { cat = "Medical", label = "bandages", urgent = "medical" },
    injured     = { cat = "Medical", label = "medical supplies", urgent = "medical" },
    hurt        = { cat = "Medical", label = "medical supplies", urgent = "medical" },
    bandages    = { cat = "Medical", label = "medical supplies" },
    bandage     = { cat = "Medical", label = "bandages" },
    painkillers = { cat = "Medical", label = "painkillers" },
    antibiotics = { cat = "Medical", label = "antibiotics" },
    guns        = { cat = "Weapon", sub = "Ranged", label = "firearms" },
    firearms    = { cat = "Weapon", sub = "Ranged", label = "firearms" },
    weapons     = { cat = "Weapon", label = "weapons" },
    ammo        = { cat = "Weapon", sub = "Ammo", label = "ammo" },
    bullets     = { cat = "Weapon", sub = "Ammo", label = "ammo" },
    tools       = { cat = "Tool", label = "tools" },
    clothes     = { cat = "Clothing", label = "clothing" },
    clothing    = { cat = "Clothing", label = "clothing" },
    armor       = { cat = "Clothing", tag = "Protection.Armored", label = "armor" },
    winter      = { cat = "Clothing", tag = "Theme.Winter", label = "winter gear" },
    bags        = { cat = "Container", sub = "Bag", label = "bags" },
    bag         = { cat = "Container", sub = "Bag", label = "bags" },
    backpack    = { cat = "Container", sub = "Bag", label = "backpacks" },
    backpacks   = { cat = "Container", sub = "Bag", label = "backpacks" },
    coolers     = { cat = "Container", sub = "Cooler", label = "coolers" },
    cooler      = { cat = "Container", sub = "Cooler", label = "coolers" },
    books       = { cat = "Literature", label = "books" },
    magazines   = { cat = "Literature", label = "magazines" },
    drinks      = { cat = "Liquid", label = "drinks" },
    water       = { cat = "Liquid", tag = "LiquidWater", label = "water" },
    thirsty     = { cat = "Liquid", tag = "LiquidWater", label = "water", urgent = "water" },
    parched     = { cat = "Liquid", tag = "LiquidWater", label = "water", urgent = "water" },
    alcohol     = { tag = "Theme.Alcohol", label = "alcohol" },
    booze       = { tag = "Theme.Alcohol", label = "alcohol" },
    liquor      = { tag = "Theme.Alcohol", label = "liquor" },
    smokes      = { tag = "Theme.Smoking", label = "cigarettes" },
    cigarettes  = { tag = "Theme.Smoking", label = "cigarettes" },
    fuel        = { tag = "Theme.Fuel", label = "fuel" },
    gas         = { tag = "Theme.Fuel", label = "fuel" },
    electronics = { cat = "Electronics", label = "electronics" },
    building    = { cat = "Building", label = "building supplies" },
}

local STOP_WORDS = {
    ["a"] = true, ["an"] = true, ["i"] = true, ["im"] = true, ["super"] = true,
    ["really"] = true, ["very"] = true, ["so"] = true, ["too"] = true, ["meant"] = true, ["ment"] = true,
    ["ive"] = true, ["wanna"] = true, ["just"] = true, ["maybe"] = true, ["why"] = true,
    ["please"] = true, ["hey"] = true, ["well"] = true, ["here"] = true, ["expensive"] = true,
    ["cheap"] = true, ["price"] = true, ["prices"] = true, ["cost"] = true, ["much"] = true,
    ["with"] = true, ["from"] = true, ["off"] = true, ["hands"] = true, ["are"] = true,
    ["do"] = true, ["you"] = true, ["have"] = true, ["got"] = true, ["any"] = true,
    ["some"] = true, ["the"] = true, ["what"] = true, ["selling"] = true, ["how"] = true,
    ["sell"] = true, ["buying"] = true, ["buy"] = true, ["will"] = true, ["take"] = true,
    ["want"] = true, ["need"] = true, ["your"] = true, ["stock"] = true, ["inventory"] = true,
    ["goods"] = true, ["supplies"] = true, ["for"] = true, ["sale"] = true, ["on"] = true,
    ["hand"] = true, ["right"] = true, ["now"] = true, ["there"] = true, ["me"] = true,
    ["my"] = true, ["can"] = true, ["could"] = true, ["would"] = true, ["show"] = true,
    ["tell"] = true, ["about"] = true, ["in"] = true, ["of"] = true, ["to"] = true,
    ["is"] = true, ["it"] = true, ["this"] = true, ["that"] = true, ["looking"] = true,
    ["interested"] = true, ["policy"] = true, ["accepting"] = true, ["accept"] = true,
    ["grab"] = true, ["one"] = true, ["those"] = true, ["these"] = true,
    ["kind"] = true, ["carrying"] = true, ["hauling"] = true, ["stuff"] = true,
    ["things"] = true, ["items"] = true, ["item"] = true, ["anything"] = true,
}

local NUMBER_WORDS = {
    [1] = "a", [2] = "a couple of", [3] = "three", [4] = "four", [5] = "five",
}

local function marketSenseGateway()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw then return gw end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
    return (ok and type(loaded) == "table") and loaded or nil
end

-- Turn raw PZ script identifiers (e.g. "Jacket_Padded_HuntingCamoDOWN",
-- "Bag_SWAT", "Needle_Bone", "SmallSaw") into clean spoken English.
function StockQA.HumanizeItemName(rawName, fullType)
    local text = tostring(rawName or "")
    local ft = tostring(fullType or "")
    if text == "" or text == ft then
        text = string.gsub(ft, "^[^%.]+%.", "")
    end
    -- Already clean display name with spaces and no underscores? Keep it natural.
    if not string.find(text, "_", 1, true) and string.find(text, " ", 1, true) then
        return text
    end
    text = string.gsub(text, "DOWN$", "")
    text = string.gsub(text, "UP$", "")
    text = string.gsub(text, "OPEN$", "")
    text = string.gsub(text, "CLOSED$", "")
    -- Flip common PZ "Prefix_Noun" patterns into English word order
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

local function indefiniteArticle(noun)
    local first = string.lower(string.sub(tostring(noun or ""), 1, 1))
    if first == "a" or first == "e" or first == "i" or first == "o" or first == "u" then
        return "an"
    end
    return "a"
end

local function pluralizeSimple(noun)
    local s = tostring(noun or "item")
    local lower = string.lower(s)
    if string.sub(lower, -1) == "s" then return s end
    if string.sub(lower, -1) == "y" and not string.match(lower, "[aeiou]y$") then
        return string.sub(s, 1, -2) .. "ies"
    end
    return s .. "s"
end

local function formatSpokenChip(displayName, qty, unitPrice)
    local name = StockQA.HumanizeItemName(displayName)
    local q = math.max(1, math.floor(tonumber(qty) or 1))
    local price = tonumber(unitPrice)
    local qtyPhrase
    if q == 1 then
        qtyPhrase = indefiniteArticle(name) .. " " .. name
    elseif NUMBER_WORDS[q] then
        qtyPhrase = NUMBER_WORDS[q] .. " " .. pluralizeSimple(name)
    else
        qtyPhrase = tostring(q) .. " " .. pluralizeSimple(name)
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

local function detectUrgentNeed(rawText)
    local lower = string.lower(tostring(rawText or ""))
    if string.find(lower, "thirst", 1, true) or string.find(lower, "parched", 1, true)
        or string.find(lower, "dehydrat", 1, true)
    then
        return "water"
    end
    if string.find(lower, "starv", 1, true) or string.find(lower, "hungry", 1, true)
        or string.find(lower, "famish", 1, true)
    then
        return "food"
    end
    if string.find(lower, "bleed", 1, true) or string.find(lower, "wound", 1, true)
        or string.find(lower, "injur", 1, true) or string.find(lower, "hurt", 1, true)
        or string.find(lower, "bitten", 1, true)
    then
        return "medical"
    end
    return nil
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
    local humanL = string.lower(StockQA.HumanizeItemName(displayName, rawType))
    local dispL = string.lower(tostring(displayName or ""))
    local catL = string.lower(tostring(type(fact) == "table" and fact.category or ""))
    local subL = string.lower(tostring(type(fact) == "table" and fact.subcategory or ""))
    local leafL = string.lower(tostring(type(fact) == "table" and (fact.leaf or fact.primary) or ""))
    local matched = 0
    for i = 1, #words do
        local w = words[i]
        local singular = (#w > 3 and string.sub(w, -1) == "s") and string.sub(w, 1, -2) or w
        if string.find(humanL, w, 1, true) or string.find(humanL, singular, 1, true)
            or string.find(dispL, w, 1, true) or string.find(dispL, singular, 1, true)
            or string.find(shortName, w, 1, true) or string.find(shortName, singular, 1, true)
            or catL == w or catL == singular
            or subL == w or subL == singular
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
            local dispL = string.lower(StockQA.HumanizeItemName(disp, fullType))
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

local function resolveCategorySynonym(words)
    if type(words) ~= "table" then return nil end
    for i = 1, #words do
        local syn = CATEGORY_SYNONYMS[words[i]]
        if syn then return syn end
    end
    return nil
end

-- Real grounded referral: finds a specialist archetype and/or surplus settlement
-- that actually carries the category the player is looking for.
local function buildRealReferral(categoryName, tagName, excludeArchID)
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local specialistLabel = nil
    if archReg and type(archReg.List) == "function" then
        local list = archReg.List() or {}
        for i = 1, #list do
            local a = list[i]
            if a and a.excludeFromMerchantPool ~= true and a.id ~= excludeArchID
                and a.id ~= "general" and a.id ~= "scavenger"
            then
                local sp = a.stockPolicy or {}
                local hit = false
                if categoryName then
                    for _, c in ipairs(sp.categories or {}) do
                        if c == categoryName then hit = true; break end
                    end
                end
                if not hit and tagName then
                    for _, t in ipairs(sp.tags or {}) do
                        if tostring(t) == tagName or tostring(t) == ("tag:" .. tagName) then
                            hit = true; break
                        end
                    end
                end
                if hit then
                    specialistLabel = tostring(a.label or a.id)
                    break
                end
            end
        end
    end

    local townName = nil
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local dir = rawget(DTCommon, "SettlementDirectory")
    if categoryName and mSvc and type(mSvc.List) == "function" then
        local bestSupply = 0.55
        for _, m in ipairs(mSvc.List(32) or {}) do
            local c = m.categories and m.categories[categoryName] or nil
            local sup = c and tonumber(c.supply) or 0
            if sup > bestSupply then
                bestSupply = sup
                local entry = dir and type(dir.Get) == "function" and dir.Get(m.settlementID) or nil
                townName = (entry and entry.name) or Context.PlaceName(m.settlementID) or nil
            end
        end
    end

    if specialistLabel and townName then
        return "your best bet is catching a " .. specialistLabel .. " or checking over at " .. townName .. "."
    elseif specialistLabel then
        return "your best bet is tracking down a " .. specialistLabel .. "."
    elseif townName then
        return "folks over at " .. townName .. " usually keep a better stock of that."
    end
    return "you'll want to check another caravan or a nearby trading post."
end

-- Inspect the player's actual inventory for matching items (for bag-aware Q&A).
local function inspectPlayerBagForItem(fullType, words, gateway)
    local getter = rawget(_G, "getSpecificPlayer") or rawget(_G, "getPlayer")
    local player = type(getter) == "function" and getter(0) or nil
    local inv = player and type(player.getInventory) == "function" and player:getInventory() or nil
    if not inv or type(inv.getItems) ~= "function" then return nil end
    local okList, list = pcall(inv.getItems, inv)
    if not okList or not list or type(list.size) ~= "function" then return nil end
    local size = tonumber(list:size()) or 0
    local found = { count = 0, good = 0, spoiled = 0, damaged = 0, fullType = nil, displayName = nil }
    for i = 0, size - 1 do
        local item = list:get(i)
        if item and type(item.getFullType) == "function" then
            local ft = tostring(item:getFullType() or "")
            local disp = type(item.getDisplayName) == "function" and tostring(item:getDisplayName() or "") or ft
            local hit = (fullType and ft == fullType)
                or (not fullType and words and #words > 0 and matchesSubjectWords(words, ft, disp, nil))
            if hit then
                found.count = found.count + 1
                found.fullType = found.fullType or ft
                found.displayName = found.displayName or StockQA.HumanizeItemName(disp, ft)
                local isRot = (type(item.isRotten) == "function" and item:isRotten() == true)
                    or (type(item.isTainted) == "function" and item:isTainted() == true)
                    or (type(item.isPoison) == "function" and item:isPoison() == true)
                local cond = type(item.getCondition) == "function" and tonumber(item:getCondition()) or nil
                local condMax = type(item.getConditionMax) == "function" and tonumber(item:getConditionMax()) or nil
                local isDmg = (cond and condMax and condMax > 0 and (cond / condMax) < 0.15)
                if isRot then
                    found.spoiled = found.spoiled + 1
                elseif isDmg then
                    found.damaged = found.damaged + 1
                else
                    found.good = found.good + 1
                end
            end
        end
    end
    return found.count > 0 and found or nil
end

local function collectStockRows(traderID)
    local rec = Context.RecordFor(traderID)
    local storage = DTCommon and DTCommon.Storage or nil
    if not rec or not storage or type(storage.LoadInventory) ~= "function" then return {} end
    local ok, store = pcall(storage.LoadInventory, rec)
    if not ok or type(store) ~= "table" then return {} end
    local gateway = marketSenseGateway()
    local rows = {}
    if type(store.iterate) == "function" then
        local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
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
                local rawDisp = (gateway and type(gateway.GetDisplayName) == "function")
                    and gateway.GetDisplayName(ft) or string.gsub(ft, "^[^%.]+%.", "")
                rows[#rows + 1] = {
                    fullType = tostring(ft),
                    name = StockQA.HumanizeItemName(rawDisp, ft),
                    qty = math.max(1, math.floor(tonumber(itemRec[2] or itemRec.qty or itemRec.count) or 1)),
                }
            end
            itemRec = iter()
        end
    end
    return rows
end

function StockQA.AnswerStockQuery(traderID, queryText)
    local rec = Context.RecordFor(traderID)
    local storage = DTCommon and DTCommon.Storage or nil
    local urgentNeed = detectUrgentNeed(queryText)
    if not rec or not storage or type(storage.LoadInventory) ~= "function" then
        local subject, words = extractSubject(queryText)
        if subject then
            local syn = resolveCategorySynonym(words)
            local label = (syn and syn.label) or subject
            return "Let me check my packs for " .. label .. " - open trade and I'll show you what I've got left.", nil
        end
        return "I've got a few supplies packed, come meet me if you want to look.", nil
    end

    local stockRows = collectStockRows(traderID)
    local gateway = marketSenseGateway()
    local subject, words = extractSubject(queryText)
    local catFilter = nil
    if #words >= 1 then
        for i = 1, #words do
            if CATEGORY_SYNONYMS[words[i]] then
                catFilter = CATEGORY_SYNONYMS[words[i]]
                break
            end
        end
    end
    if not catFilter and urgentNeed then
        if urgentNeed == "water" then catFilter = CATEGORY_SYNONYMS.water
        elseif urgentNeed == "food" then catFilter = CATEGORY_SYNONYMS.food
        elseif urgentNeed == "medical" then catFilter = CATEGORY_SYNONYMS.meds end
    end

    local fallbackCat, fallbackCatLabel = nil, nil
    if subject and not catFilter then
        local _, sampleEntry = lookupCatalogSample(subject, words, gateway)
        if type(sampleEntry) == "table" and sampleEntry.category then
            fallbackCat = tostring(sampleEntry.category)
            fallbackCatLabel = string.lower(fallbackCat)
        end
    end

    local exactMatches, catMatches, allChips, seen = {}, {}, {}, {}
    local firstExactMeta, firstCatMeta = nil, nil
    for _, item in ipairs(stockRows) do
        local rawType = tostring(item.fullType or "")
        local shortName = string.gsub(rawType, "^[^%.]+%.", "")
        if shortName ~= "" and not seen[shortName] then
            seen[shortName] = true
            local fact = (gateway and type(gateway.Get) == "function") and gateway.Get(rawType) or nil
            local price = (type(fact) == "table" and tonumber(fact.price))
                or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(rawType)))
                or nil
            local qty = math.max(1, math.floor(tonumber(item.qty) or 1))
            local humanName = StockQA.HumanizeItemName(item.name, rawType)
            local chip = formatSpokenChip(humanName, qty, price)
            local entryMeta = {
                side = "buy",
                fullType = rawType,
                displayName = humanName,
                qty = qty,
                unitPrice = price and math.floor(price + 0.5) or nil,
            }
            allChips[#allChips + 1] = chip
            if subject or catFilter then
                if catFilter and matchesFilter(fact, catFilter) then
                    -- Avoid classifying utensils like plastic forks as real workshop tools
                    if not (catFilter.cat == "Tool" and fact and tostring(fact.subcategory or "") == "Kitchen") then
                        exactMatches[#exactMatches + 1] = chip
                        if not firstExactMeta then firstExactMeta = entryMeta end
                    end
                elseif subject and matchesSubjectWords(words, rawType, humanName, fact) then
                    exactMatches[#exactMatches + 1] = chip
                    if not firstExactMeta then firstExactMeta = entryMeta end
                elseif fallbackCat and type(fact) == "table" and tostring(fact.category or "") == fallbackCat then
                    catMatches[#catMatches + 1] = chip
                    if not firstCatMeta then firstCatMeta = entryMeta end
                end
            end
        end
    end

    if #allChips == 0 then
        return "I'm running light right now - mostly just looking to buy.", nil
    end
    if subject or catFilter then
        if #exactMatches > 0 then
            local shown = {}
            for i = 1, math.min(4, #exactMatches) do shown[i] = exactMatches[i] end
            local tail = #exactMatches > 4 and ", plus a few more." or "."
            if urgentNeed == "water" then
                return "You look parched - I've got " .. table.concat(shown, ", ") .. " right here. Say the word if you want to grab one.", firstExactMeta
            elseif urgentNeed == "food" then
                return "Rough stretch out there - I've got " .. table.concat(shown, ", ") .. " ready to go if you need a bite.", firstExactMeta
            elseif urgentNeed == "medical" then
                return "Hold still - I've got " .. table.concat(shown, ", ") .. " on me right now. Want me to hand one over?", firstExactMeta
            end
            return "Yeah, I've got " .. table.concat(shown, ", ") .. tail, firstExactMeta
        end
        if #catMatches > 0 then
            local shown = {}
            for i = 1, math.min(3, #catMatches) do shown[i] = catMatches[i] end
            return "No " .. tostring(subject) .. " on me right now - closest "
                .. tostring(fallbackCatLabel or "gear") .. " I've got is "
                .. table.concat(shown, ", ") .. ".", firstCatMeta
        end
        local what = (catFilter and catFilter.label) or subject or "that"
        local refCat = (catFilter and catFilter.cat) or fallbackCat
        local refTag = catFilter and catFilter.tag or nil
        local referral = buildRealReferral(refCat, refTag, rec.sp)
        if urgentNeed then
            return "Wish I could help, but I'm fresh out of " .. what .. " right now - " .. referral, nil
        end
        return "Fresh out of " .. what .. " right now - " .. referral, nil
    end

    local shown = {}
    for i = 1, math.min(4, #allChips) do shown[i] = allChips[i] end
    local suffix = #allChips > 4 and ", plus a few other things." or "."
    return "Right now I'm hauling " .. table.concat(shown, ", ") .. suffix, nil
end

function StockQA.AnswerSpecificBuyingQuery(traderID, context, rawText)
    local subject, words, qty = extractSubject(rawText)
    if not subject then return nil, nil end

    local rec = Context.RecordFor(traderID)
    local gateway = marketSenseGateway()
    local fullType, entry, displayName = lookupCatalogSample(subject, words, gateway)
    local humanName = StockQA.HumanizeItemName(displayName or subject, fullType)
    local bagInfo = inspectPlayerBagForItem(fullType, words, gateway)
    if not fullType and bagInfo and bagInfo.fullType then
        fullType = bagInfo.fullType
        humanName = bagInfo.displayName or humanName
        entry = gateway and type(gateway.GetItemMeta) == "function" and gateway.GetItemMeta(fullType) or entry
    end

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
            local basePrice = (type(entry) == "table" and tonumber(entry.price))
                or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(fullType)))
                or 0
            local mult = tonumber(eval.buybackMult) or 0.45
            local est = math.max(1, math.floor(basePrice * mult + 0.5))

            if eval.accepted == false then
                local quirk = type(appetite.ResolveQuirk) == "function" and appetite.ResolveQuirk(rec) or "none"
                if quirk == "teetotaler" and factHasTag(entry, "Theme.Alcohol") then
                    return "Not buying " .. humanName .. " - I don't touch booze. Save your pack weight.", nil
                end
                local ref = buildRealReferral(entry and entry.category or nil, nil, rec.sp)
                return "Not really buying " .. pluralizeSimple(humanName) .. " right now - " .. ref, nil
            end

            -- Bag-aware condition reaction!
            if bagInfo then
                if bagInfo.good == 0 and bagInfo.spoiled > 0 then
                    return string.format(
                        "Normally I'd buy %s for around $%d each, though what you've got on you looks spoiled - I can't take that.",
                        pluralizeSimple(humanName), est
                    ), nil
                end
                if bagInfo.good == 0 and bagInfo.damaged > 0 then
                    return string.format(
                        "Normally I'd take %s, though yours looks too busted up to resell.",
                        humanName
                    ), nil
                end
                if bagInfo.good > 0 then
                    local sellMeta = {
                        side = "sell",
                        fullType = fullType,
                        displayName = humanName,
                        qty = math.min(bagInfo.good, eval.maxAcceptQty or bagInfo.good),
                        unitPrice = est,
                    }
                    if bagInfo.good == 1 then
                        return string.format(
                            "Yeah, I see you've got %s %s on you - I'd give you about $%d for it. Want to sell?",
                            indefiniteArticle(humanName), humanName, est
                        ), sellMeta
                    end
                    return string.format(
                        "Yeah, I see you've got %d %s on you - I'd pay around $%d apiece. Want to offload them?",
                        bagInfo.good, pluralizeSimple(humanName), est
                    ), sellMeta
                end
            end

            local sellMeta = { side = "sell", fullType = fullType, displayName = humanName, qty = qty or 1, unitPrice = est }
            if eval.tier == "PREFERRED" or eval.tier == "WANTED" then
                return string.format(
                    "Definitely - I pay top dollar for %s (around $%d each in good shape).",
                    pluralizeSimple(humanName), est
                ), sellMeta
            end
            if basePrice > 0 then
                return string.format(
                    "Yeah, I'll buy %s - probably around $%d each depending on condition.",
                    pluralizeSimple(humanName), est
                ), sellMeta
            end
            return "Yeah, I can take " .. pluralizeSimple(humanName) .. " off your hands if it's in decent shape.", sellMeta
        end
    end

    local syn = resolveCategorySynonym(words)
    local label = (qty and qty > 1)
        and (tostring(qty) .. " " .. subject)
        or ((syn and syn.label) or subject)
    if syn and syn.perishable then
        if qty and qty > 1 then
            return "If those " .. label .. " are still fresh, yeah - I can take them off your hands. Let's open trade and take a look.", nil
        end
        return "If " .. label .. " is still fresh, yeah - I can take it off your hands. Let's open trade and take a look.", nil
    end
    if qty and qty > 1 then
        return "Bring those " .. label .. " up when we trade - if they're in decent shape, I'll make you a fair offer.", nil
    end
    return "Bring that " .. label .. " up when we trade - if it's in decent shape, I'll make you a fair offer.", nil
end

-- Explain why an item or category is expensive/cheap using REAL SettlementMarket & MarketEvents!
function StockQA.ExplainPrice(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local sid = (type(context) == "table" and context.settlementID)
        or (rec and rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID))
        or nil
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local evSvc = rawget(DTCommon, "MarketEvents")
    local market = sid and mSvc and type(mSvc.Get) == "function" and mSvc.Get(sid) or nil
    if not market then
        return "Prices out here just depend on what's been moving along the highway lately."
    end

    local subject, words = extractSubject(rawText)
    local gateway = marketSenseGateway()
    local fullType, entry, disp = nil, nil, nil
    if subject then
        fullType, entry, disp = lookupCatalogSample(subject, words, gateway)
    end
    local syn = resolveCategorySynonym(words)
    local targetCat = (entry and entry.category) or (syn and syn.cat) or nil
    local targetLabel = (disp and StockQA.HumanizeItemName(disp, fullType)) or (syn and syn.label) or subject or "supplies"

    -- 1. Check active market events (gluts / shortages / windfalls) first
    if evSvc and type(evSvc.ListActive) == "function" then
        local active = evSvc.ListActive(sid, nil, {}) or {}
        for i = 1, #active do
            local ev = active[i]
            local p = ev and ev.params or {}
            local hitItem = fullType and p.targetKey == fullType
            local hitCat = targetCat and (p.targetKey == targetCat or string.find(tostring(ev.eventID or ""), targetCat, 1, true))
            if hitItem or hitCat then
                local who = p.actorHint and tostring(p.actorHint) or "some traveler"
                if ev.type == "item_glut" then
                    return string.format("Market's flooded with %s right now - %s dumped a huge haul here recently, so prices tanked.", pluralizeSimple(targetLabel), who)
                elseif ev.type == "item_shortage" then
                    return string.format("Folks have been buying out %s left and right - %s cleared half the shelves, so prices spiked.", pluralizeSimple(targetLabel), who)
                elseif ev.type == "category_shortage" then
                    return string.format("%s has been running scarce around here lately - supply's thin, so everyone's charging more.", targetCat or targetLabel)
                end
            end
        end
    end

    -- 2. Fall back to live SettlementMarket category supply/demand pressure
    if targetCat and market.categories and market.categories[targetCat] then
        local c = market.categories[targetCat]
        local sup = tonumber(c.supply) or 0.5
        local dem = tonumber(c.demand) or 0.5
        if dem - sup >= 0.25 then
            return string.format("Demand for %s is sky-high around here and shelves are thin - that's why prices are steep.", string.lower(targetCat))
        elseif sup - dem >= 0.25 then
            return string.format("There's plenty of %s floating around this stop right now - surplus keeps prices low.", string.lower(targetCat))
        end
    end
    return "Prices on " .. targetLabel .. " are holding pretty close to normal right now - nothing unusual moving the market."
end

-- Grounded, anti-arbitrage-safe haggle check driven by Core social standing & upgrades.
function StockQA.EvaluateHaggle(traderID, itemMeta, relationship, context)
    local rec = Context.RecordFor(traderID)
    local rel = type(relationship) == "table" and relationship or {}
    local approval = tonumber(rel.approval) or 0
    local familiarity = tonumber(rel.familiarity) or 0
    local progMod = rawget(DTCommon, "TraderProgression")
    local prog = rec and progMod and type(progMod.Get) == "function" and progMod.Get(rec) or nil
    local helpedUpgrade = prog ~= nil and (
        (prog.wornBags and #prog.wornBags > 0)
        or (prog.upgrades and (prog.upgrades.coldStorage == true or prog.upgrades.supplyLine == true))
        or (tonumber(prog.ordersFilled) or 0) >= 2
    )
    local score = approval + math.floor(familiarity * 0.5) + (helpedUpgrade and 10 or 0)

    if approval < -5 then
        return "You're lucky I'm dealing with you at all. Price stays where it is.", { accepted = false, discount = 0 }
    end
    if score >= 10 then
        local disc = score >= 25 and 0.10 or 0.06
        local itemName = itemMeta and itemMeta.displayName or "that"
        local pct = math.floor(disc * 100 + 0.5)
        if helpedUpgrade then
            return string.format(
                "Since you've helped me build this rig up, I'll knock %d%% off %s for you - don't tell the others.",
                pct, itemName
            ), { accepted = true, discount = disc }
        end
        return string.format(
            "You've been steady business - tell you what, I'll take %d%% off %s this once.",
            pct, itemName
        ), { accepted = true, discount = disc }
    end
    return "Prices aren't a charity out here - build some steady trade with me first, then we can talk discounts.", { accepted = false, discount = 0 }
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
