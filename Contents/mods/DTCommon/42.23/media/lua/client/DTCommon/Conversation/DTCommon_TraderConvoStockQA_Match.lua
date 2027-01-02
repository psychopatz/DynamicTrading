-- Fuzzy item/category/fluid matching and comparison/exclusion/conjunction parsing
-- for DTCommon.TraderConvoStockQA (<= 260 LOC; catalog helpers in _Catalog.lua).
-- Consumes Core's compiled TradeCommerceSlots_EN + ItemMatcher + ClauseSplitter + Quantity.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local Match = {}

local Catalog = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Catalog"
local ItemMatcher = require "PsychopatzCore/Inventory/PC_InventoryItemMatcher"
local Quantity = require "PsychopatzCore/ConvoEngine/NLU/PC_SemanticQuantity"
local ClauseSplitter = require "PsychopatzCore/ConvoEngine/NLU/PC_SemanticClauseSplitter"

Match.MarketSenseGateway = Catalog.MarketSenseGateway
Match.HumanizeItemName = Catalog.HumanizeItemName
Match.IndefiniteArticle = Catalog.IndefiniteArticle
Match.PluralizeSimple = Catalog.PluralizeSimple
Match.FormatSpokenChip = Catalog.FormatSpokenChip
Match.CollectStockRows = Catalog.CollectStockRows
Match.SortByComparator = Catalog.SortByComparator
Match.ResolvePricingContext = Catalog.ResolvePricingContext

local _slotsMod = nil
function Match.GetSlots()
    if _slotsMod ~= nil then return _slotsMod or nil end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Definitions/Lexicons/TradeCommerceSlots_EN")
    _slotsMod = (type(mod) == "table") and mod or false
    return _slotsMod or nil
end

local STOP_WORDS = {
    ["a"] = true, ["an"] = true, ["i"] = true, ["im"] = true, ["super"] = true,
    ["really"] = true, ["very"] = true, ["so"] = true, ["too"] = true, ["meant"] = true, ["ment"] = true,
    ["ive"] = true, ["wanna"] = true, ["just"] = true, ["maybe"] = true, ["why"] = true,
    ["please"] = true, ["hey"] = true, ["well"] = true, ["here"] = true, ["expensive"] = true,
    ["cheap"] = true, ["cheapest"] = true, ["best"] = true, ["better"] = true, ["strongest"] = true,
    ["lightest"] = true, ["price"] = true, ["prices"] = true, ["cost"] = true, ["much"] = true,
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
    ["grab"] = true, ["one"] = true, ["those"] = true, ["these"] = true, ["them"] = true,
    ["kind"] = true, ["carrying"] = true, ["hauling"] = true, ["stuff"] = true,
    ["things"] = true, ["items"] = true, ["item"] = true, ["anything"] = true,
    ["list"] = true, ["all"] = true, ["left"] = true, ["pricey"] = true, ["steep"] = true,
    ["where"] = true, ["wheres"] = true, ["pays"] = true, ["paying"] = true, ["town"] = true,
    ["settlement"] = true, ["refill"] = true, ["top"] = true, ["fill"] = true, ["up"] = true,
    ["liter"] = true, ["liters"] = true, ["per"] = true, ["hold"] = true, ["save"] = true,
    ["reserve"] = true, ["set"] = true, ["aside"] = true, ["head"] = true, ["way"] = true,
    ["keep"] = true, ["eye"] = true, ["out"] = true, ["find"] = true, ["source"] = true,
    ["spot"] = true, ["watch"] = true, ["swap"] = true, ["trade"] = true, ["offload"] = true,
    ["even"] = true, ["bag"] = true, ["pack"] = true, ["worth"] = true, ["difference"] = true,
    ["besides"] = true, ["except"] = true, ["other"] = true, ["than"] = true, ["not"] = true,
    ["many"] = true, ["and"] = true, ["or"] = true, ["else"] = true,
    ["ill"] = true, ["ll"] = true, ["whats"] = true, ["give"] = true,
    ["two"] = true, ["three"] = true, ["four"] = true, ["five"] = true, ["six"] = true,
    ["couple"] = true, ["few"] = true, ["pair"] = true, ["dozen"] = true,
    ["fresh"] = true, ["still"] = true, ["condition"] = true, ["beat"] = true,
    ["worn"] = true, ["spoiled"] = true, ["shape"] = true, ["rig"] = true,
    ["broadcast"] = true, ["post"] = true, ["put"] = true, ["ad"] = true,
}

function Match.DetectUrgentNeed(rawText)
    local lower = string.lower(tostring(rawText or ""))
    if string.find(lower, "thirst", 1, true) or string.find(lower, "parched", 1, true)
        or string.find(lower, "dehydrat", 1, true)
    then return "water" end
    if string.find(lower, "starv", 1, true) or string.find(lower, "hungry", 1, true)
        or string.find(lower, "famish", 1, true)
    then return "food" end
    if string.find(lower, "bleed", 1, true) or string.find(lower, "wound", 1, true)
        or string.find(lower, "injur", 1, true) or string.find(lower, "hurt", 1, true)
        or string.find(lower, "bitten", 1, true)
    then return "medical" end
    return nil
end

function Match.DetectComparator(rawText)
    local lower = string.lower(tostring(rawText or ""))
    if string.find(lower, "cheapest", 1, true) or string.find(lower, "anything cheaper", 1, true)
        or string.find(lower, "lowest price", 1, true) or string.find(lower, "least expensive", 1, true)
    then return "cheapest" end
    if string.find(lower, "best", 1, true) or string.find(lower, "strongest", 1, true)
        or string.find(lower, "better", 1, true) or string.find(lower, "most expensive", 1, true)
        or string.find(lower, "top tier", 1, true) or string.find(lower, "highest grade", 1, true)
    then return "best" end
    return nil
end

function Match.ExtractExclusion(rawText)
    local s = tostring(rawText or "")
    local lower = string.lower(s)
    local patterns = {
        "^(.-)%s+besides%s+(.+)$",
        "^(.-)%s+except%s+for%s+(.+)$",
        "^(.-)%s+except%s+(.+)$",
        "^(.-)%s+other%s+than%s+(.+)$",
        "^(.-)%s+but%s+not%s+(.+)$",
        "^(.-)%s+not%s+(canned%s*[%a]*)$",
    }
    for i = 1, #patterns do
        local head, excl = string.match(lower, patterns[i])
        if head and excl then
            excl = excl:gsub("[%?%!%.]+$", ""):gsub("^%s+", ""):gsub("%s+$", "")
            head = head:gsub("^%s+", ""):gsub("%s+$", "")
            if head ~= "" and excl ~= "" then return head, excl end
        end
    end
    if ClauseSplitter and type(ClauseSplitter.Split) == "function" then
        local split = ClauseSplitter.Split(s)
        local c1 = split and split.clauses and split.clauses[1] or nil
        if c1 and type(c1.excludeFilter) == "string" and c1.excludeFilter ~= "" then
            return c1.text, string.lower(c1.excludeFilter)
        end
    end
    return s, nil
end

function Match.SplitConjunctionQueries(rawText)
    local s = tostring(rawText or "")
    local lower = string.lower(s)
    if string.find(lower, "head my way", 1, true) or string.find(lower, "swing by", 1, true)
        or string.find(lower, "come over", 1, true)
    then
        return { s }
    end
    -- Support natural 2..4 item shopping lists: "got bandages, nails, and a hammer?" or "got pies and shovels?"
    local normalized = string.gsub(s, ",%s*[Aa][Nn][Dd]%s+", " | ")
    normalized = string.gsub(normalized, "%s+[Aa][Nn][Dd]%s+", " | ")
    normalized = string.gsub(normalized, ",%s+", " | ")
    if string.find(normalized, " | ", 1, true) then
        local out = {}
        local startIdx = 1
        while #out < 4 do
            local p1, p2 = string.find(normalized, " | ", startIdx, true)
            local part = p1 and string.sub(normalized, startIdx, p1 - 1) or string.sub(normalized, startIdx)
            part = part:gsub("^%s+", ""):gsub("%s+$", "")
            local _, pw = Match.ExtractSubject(part)
            if #pw >= 1 then out[#out + 1] = part end
            if not p1 then break end
            startIdx = p2 + 1
        end
        if #out >= 2 then return out end
    end
    return { s }
end

local WORD_NUMBERS = {
    ["one"] = 1, ["two"] = 2, ["couple"] = 2, ["pair"] = 2, ["three"] = 3,
    ["four"] = 4, ["five"] = 5, ["six"] = 6, ["seven"] = 7, ["eight"] = 8,
    ["nine"] = 9, ["ten"] = 10, ["dozen"] = 12,
}

function Match.ExtractSubject(rawText)
    local lower = string.lower(tostring(rawText or ""))
    lower = lower:gsub("'", "")
    lower = lower:gsub("[^%w%s%-]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    if lower == "" then return nil, {}, nil, false end
    local wantAll = string.find(" " .. lower .. " ", " all ", 1, true) ~= nil
        or string.find(lower, "whole stack", 1, true) ~= nil
        or string.find(lower, "all of them", 1, true) ~= nil
    local qty = nil
    if Quantity and type(Quantity.Parse) == "function" then
        local pq = Quantity.Parse(lower)
        if pq and pq.numeric then qty = pq.numeric end
    end
    local words = {}
    for w in string.gmatch(lower, "[%w%-]+") do
        if string.match(w, "^%d+$") then
            qty = qty or tonumber(w)
        elseif WORD_NUMBERS[w] then
            qty = qty or WORD_NUMBERS[w]
        elseif #w >= 2 and not STOP_WORDS[w] then
            words[#words + 1] = w
        end
    end
    if #words == 0 then return nil, {}, qty, wantAll end
    return table.concat(words, " "), words, qty, wantAll
end

function Match.FactHasTag(fact, tag)
    if type(fact) ~= "table" or not tag then return false end
    local want = tostring(tag)
    local bare = string.gsub(want, "^Theme%.", "")
    local function matchesOne(candidate)
        if not candidate then return false end
        local ft = tostring(candidate)
        return ft == want or ft == bare or ft == ("Theme." .. bare)
            or string.gsub(ft, "^Theme%.", "") == bare
    end
    if matchesOne(fact.primary) or matchesOne(fact.leaf) or matchesOne(fact.subcategory) then
        return true
    end
    if type(fact.tags) == "table" then
        for i = 1, #fact.tags do
            if matchesOne(fact.tags[i]) then return true end
        end
    end
    if type(fact.expandedTags) == "table" then
        for i = 1, #fact.expandedTags do
            if matchesOne(fact.expandedTags[i]) then return true end
        end
    end
    return false
end

function Match.MatchesFilter(fact, filter, rawType, humanName)
    if type(fact) ~= "table" or type(filter) ~= "table" then return false end
    if filter.id == "canned_food" and tostring(fact.category or "") == "Food" and (rawType or humanName) then
        local hay = string.lower(tostring(humanName or "") .. " " .. tostring(rawType or ""))
        if string.find(hay, "canned", 1, true) or string.find(hay, "tinned", 1, true) or string.find(hay, "tunatin", 1, true) then
            return true
        end
    end
    local subHit = filter.sub ~= nil and tostring(fact.subcategory or "") == filter.sub
    local anyTagHit = false
    if type(filter.anyTag) == "table" and #filter.anyTag > 0 then
        for i = 1, #filter.anyTag do
            if Match.FactHasTag(fact, filter.anyTag[i]) then
                anyTagHit = true
                break
            end
        end
        if not anyTagHit and not subHit then return false end
    end
    local tagHit = false
    if filter.tag then
        if not Match.FactHasTag(fact, filter.tag) then return false end
        tagHit = true
    end
    if filter.cat and not (anyTagHit and tostring(fact.category or "") == "") then
        if tostring(fact.category or "") ~= filter.cat then return false end
    end
    if filter.sub and not (anyTagHit or tagHit or subHit) then
        return false
    end
    return true
end

local function fuzzyWordHit(w, haystack)
    if #w < 4 or type(ItemMatcher.EditDistance) ~= "function" then return false end
    local maxD = (#w >= 5) and 2 or 1
    for tok in string.gmatch(haystack, "[%w]+") do
        if math.abs(#tok - #w) <= maxD and #tok >= 4 then
            if ItemMatcher.EditDistance(w, tok, maxD) <= maxD then return true end
        end
    end
    return false
end

function Match.ResolveCommerceSlot(words, rawText)
    local slots = Match.GetSlots()
    if not slots or type(slots.LookupWords) ~= "function" then return nil end
    local low = string.lower(tostring(rawText or "")):gsub("[^%w%s]", " "):gsub("%s+", " "):gsub("^%s+", ""):gsub("%s+$", "")
    local exact = slots.LookupWords(words, low)
    if exact then return exact end
    if type(words) == "table" and type(slots.ALL_ALIASES) == "table" and type(ItemMatcher.EditDistance) == "function" then
        local bestSlot, bestDist = nil, 99
        for wi = 1, #words do
            local w = words[wi]
            if #w >= 5 then
                local w2 = string.sub(w, 1, 2)
                for ai = 1, #slots.ALL_ALIASES do
                    local a = slots.ALL_ALIASES[ai]
                    if not string.find(a, " ", 1, true) and string.sub(a, 1, 2) == w2 and math.abs(#a - #w) <= 1 then
                        local d = ItemMatcher.EditDistance(w, a, 1)
                        if d <= 1 and d < bestDist then
                            bestDist = d
                            bestSlot = slots.BY_ALIAS[a]
                        end
                    end
                end
            end
        end
        if bestSlot then return bestSlot end
    end
    -- Dynamic fallback against MarketSense root categories (handles modded/raw roots directly)
    local ROOT_MAP = {
        weapon = "Weapon", liquid = "Liquid", clothing = "Clothing", container = "Container",
        food = "Food", tool = "Tool", resource = "Resource", material = "Resource",
        medical = "Medical", literature = "Literature", building = "Building",
        electronics = "Electronics", misc = "Misc",
    }
    if type(words) == "table" then
        for i = 1, #words do
            local w = string.lower(tostring(words[i] or ""))
            local sing = (#w > 3 and string.sub(w, -1) == "s") and string.sub(w, 1, -2) or w
            local root = ROOT_MAP[w] or ROOT_MAP[sing]
            if root then
                return { id = "root_" .. string.lower(root), label = string.lower(root), cat = root }
            end
        end
    end
    return nil
end

function Match.MatchesSubjectWords(words, rawType, displayName, fact)
    local shortName = string.lower(string.gsub(tostring(rawType or ""), "^[^%.]+%.", ""))
    local humanL = string.lower(Catalog.HumanizeItemName(displayName, rawType))
    local dispL = string.lower(tostring(displayName or ""))
    local catL = string.lower(tostring(type(fact) == "table" and fact.category or ""))
    local subL = string.lower(tostring(type(fact) == "table" and fact.subcategory or ""))
    local leafL = string.lower(tostring(type(fact) == "table" and (fact.leaf or fact.primary) or ""))
    local combined = humanL .. " " .. dispL .. " " .. shortName
    local matched = 0
    for i = 1, #words do
        local w = words[i]
        local singular = (#w > 3 and string.sub(w, -1) == "s") and string.sub(w, 1, -2) or w
        if string.find(humanL, w, 1, true) or string.find(humanL, singular, 1, true)
            or string.find(dispL, w, 1, true) or string.find(dispL, singular, 1, true)
            or string.find(shortName, w, 1, true) or string.find(shortName, singular, 1, true)
            or catL == w or catL == singular or subL == w or subL == singular
            or string.find(leafL, singular, 1, true) or fuzzyWordHit(singular, combined)
        then
            matched = matched + 1
        end
    end
    return matched > 0 and matched >= #words
end

function Match.LookupCatalogSample(subject, words, gateway)
    return Catalog.LookupCatalogSample(subject, words, gateway, Match.MatchesSubjectWords)
end

return Match
