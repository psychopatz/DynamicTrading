-- Grounded 4-tier ESCI recommendation ranking (Exact / Close Substitute / Broad Pitch / Honest Out-of-Stock)
-- for DTCommon.TraderConvoStockQA. Reusable MarketSense hierarchy scoring works on vanilla & modded items.
-- List navigation/pagination lives in DTCommon_TraderConvoStockQA_ListNav.lua.
-- Kahlua2-safe Lua 5.1 (PC_Util.sort); <= 240 LOC.

DTCommon = DTCommon or {}

local Recommend = {}
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local COARSE_OR_META_TAGS = {
    Food = true, Weapon = true, Tool = true, Clothing = true, Container = true,
    Liquid = true, Resource = true, Medical = true, Literature = true,
    Building = true, Electronics = true, Misc = true,
    FoodPerishable = true, FoodNonPerishable = true, FoodPreserved = true,
    LiquidBeverage = true,
}

local PRIMARY_GROUP_LABELS = {
    FoodPerishableFruits = "fruit",
    FoodFruits = "fruit",
    FoodPerishableMeat = "meat",
    FoodMeat = "meat",
    FoodSeafood = "seafood",
    FoodPerishableSeafood = "seafood",
    FoodPerishableVeg = "vegetables",
    FoodPerishableDairy = "dairy",
    FoodBakery = "baked goods",
    FoodSweet = "sweets",
    FoodStaple = "canned and staple food",
    LiquidJuice = "fruit drinks",
    LiquidWater = "drinking water",
    LiquidAlcohol = "booze",
    MedicalBandage = "bandages",
    MedicalFirstAid = "medical supplies",
    WeaponFirearm = "firearms",
    WeaponMelee = "melee weapons",
    Ammo = "ammo",
}

local CATEGORY_GROUP_LABELS = {
    Food = "food",
    Medical = "medical supplies",
    Weapon = "weapons",
    Tool = "tools",
    Liquid = "drinks and liquids",
    Clothing = "clothing",
    Container = "bags and containers",
    Electronics = "electronics",
    Literature = "books and magazines",
    Building = "building materials",
    Resource = "materials and parts",
    Misc = "supplies",
}

Recommend.CATEGORY_GROUP_LABELS = CATEGORY_GROUP_LABELS

-- Culinary/functional cross-category neighbor boosts (e.g. asking for Fruit -> Fruit Juice)
local NEIGHBOR_PRIMARY = {
    FoodPerishableFruits = { LiquidJuice = 48, FoodSweet = 44, FoodBakery = 42 },
    FoodFruits = { LiquidJuice = 48, FoodSweet = 44, FoodBakery = 42 },
    LiquidWater = { LiquidJuice = 46, LiquidMilk = 42, LiquidSoda = 44 },
}

local function isSpecificTag(t)
    local s = tostring(t or "")
    if s == "" or COARSE_OR_META_TAGS[s] then return false end
    if string.find(s, "^Craft%.") or string.find(s, "^Trade%.")
        or string.find(s, "^Rarity%.") or string.find(s, "^Tier%.")
        or string.find(s, "^Origin%.") or string.find(s, "^Role%.")
    then
        return false
    end
    return true
end

local function extractSpecificTagSet(fact)
    local set = {}
    if type(fact) ~= "table" then return set end
    if isSpecificTag(fact.primary) then set[tostring(fact.primary)] = true end
    if isSpecificTag(fact.leaf) then set[tostring(fact.leaf)] = true end
    local lists = { fact.expandedTags, fact.tags }
    for li = 1, #lists do
        local src = lists[li]
        if type(src) == "table" then
            for i = 1, #src do
                local t = tostring(src[i] or "")
                if isSpecificTag(t) then set[t] = true end
            end
        end
    end
    return set
end

function Recommend.FriendlyGroupLabel(cat, primary, slot)
    if primary and PRIMARY_GROUP_LABELS[tostring(primary)] then
        return PRIMARY_GROUP_LABELS[tostring(primary)]
    end
    if type(slot) == "table" and type(slot.label) == "string" and slot.label ~= "" then
        return slot.label
    end
    if cat and CATEGORY_GROUP_LABELS[tostring(cat)] then
        return CATEGORY_GROUP_LABELS[tostring(cat)]
    end
    return "supplies"
end

local function compareRanked(a, b)
    if (a._recScore or 0) ~= (b._recScore or 0) then
        return (a._recScore or 0) > (b._recScore or 0)
    end
    if (a.qty or 0) ~= (b.qty or 0) then
        return (a.qty or 0) > (b.qty or 0)
    end
    return tostring(a.displayName or "") < tostring(b.displayName or "")
end

-- Ranks in-stock items against a missed query into:
--   tier = "close" (score >= 70: name overlap, same primary, or shared specific tag)
--   tier = "broad" (score >= 28: same root category / culinary neighbor; avoids forage/kitchen noise)
--   tier = "none"  (no sensible recommendation)
function Recommend.RankAlternatives(queryInfo, allEntries)
    if type(queryInfo) ~= "table" or type(allEntries) ~= "table" or #allEntries == 0 then
        return { tier = "none", entries = {}, groupLabel = "supplies" }
    end
    local qCat = queryInfo.category
    local qSub = queryInfo.subcategory
    local qPrim = queryInfo.primary
    local qWords = type(queryInfo.words) == "table" and queryInfo.words or {}
    local qTagSet = extractSpecificTagSet(queryInfo.sampleFact)
    local neighborMap = qPrim and NEIGHBOR_PRIMARY[tostring(qPrim)] or nil
    local askedForPickled = false
    for i = 1, #qWords do
        local w = qWords[i]
        if w == "pickled" or w == "violet" or w == "violets" or w == "forage" or w == "flower" or w == "herb" then
            askedForPickled = true
        end
    end

    local closeList, broadList = {}, {}
    for i = 1, #allEntries do
        local e = allEntries[i]
        local eCat, eSub, ePrim = e.category, e.subcategory, e.primary
        local hay = string.lower(tostring(e.displayName or "") .. " " .. tostring(e.fullType or ""))
        local score = 0

        for wi = 1, #qWords do
            local w = qWords[wi]
            if #w >= 4 then
                local sing = (string.sub(w, -1) == "s") and string.sub(w, 1, -2) or w
                if string.find(hay, sing, 1, true) ~= nil then score = math.max(score, 95) end
            end
        end
        if qPrim and ePrim and tostring(qPrim) == tostring(ePrim) then
            score = math.max(score, 82)
        end
        if score < 72 and type(e.tags) == "table" then
            for ti = 1, #e.tags do
                if qTagSet[tostring(e.tags[ti] or "")] then
                    score = math.max(score, 74)
                    break
                end
            end
        end
        if score < 60 and neighborMap and ePrim and neighborMap[tostring(ePrim)] then
            score = math.max(score, neighborMap[tostring(ePrim)])
        end
        if score < 55 and qCat and eCat and tostring(qCat) == tostring(eCat) then
            local skipAwkward = (tostring(qCat) == "Tool" and tostring(eSub or "") == "Kitchen")
            if not skipAwkward then
                score = math.max(score, (qSub and eSub and tostring(qSub) == tostring(eSub)) and 52 or 36)
            end
        end
        if score > 0 and score < 70 and not askedForPickled and tostring(ePrim or "") == "FoodPreservedPickled" then
            score = score - 14
        end
        if score >= 28 then
            if (tonumber(e.qty) or 0) >= 3 then score = score + 3 end
            local copy = {}
            for k, v in pairs(e) do copy[k] = v end
            copy._recScore = score
            if score >= 70 then closeList[#closeList + 1] = copy else broadList[#broadList + 1] = copy end
        end
    end

    if #closeList > 0 then
        PC_Util.sort(closeList, compareRanked)
        return { tier = "close", entries = closeList, groupLabel = Recommend.FriendlyGroupLabel(qCat, qPrim, queryInfo.slot) }
    end
    if #broadList > 0 then
        PC_Util.sort(broadList, compareRanked)
        return { tier = "broad", entries = broadList, groupLabel = Recommend.FriendlyGroupLabel(qCat, nil, nil) }
    end
    return { tier = "none", entries = {}, groupLabel = Recommend.FriendlyGroupLabel(qCat, qPrim, queryInfo.slot) }
end

function Recommend.FormatRemainingTail(remaining, label)
    if not remaining or remaining <= 0 then return "" end
    if remaining == 1 then return ", and 1 more" end
    if label and label ~= "" and label ~= "supplies" then
        return string.format(", and %d more %s", remaining, label)
    end
    return string.format(", and %d more", remaining)
end

function Recommend.BuildMoreChip(remaining)
    if not remaining or remaining <= 0 then return nil end
    return {
        id = "ctx_list_more",
        label = string.format("What else? (%d more)", remaining),
        utterance = "What else do you have?",
        topic = "stock_more",
        variant = "primary",
    }
end

return Recommend
