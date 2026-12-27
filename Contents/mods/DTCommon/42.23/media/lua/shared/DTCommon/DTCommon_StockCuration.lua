-- Tag/property curation filters & role-aware stack caps for DynamicTrading stock.
-- Keeps DTCommon_StockGenerator.lua lean and gives DTCommon_TraderAppetite.lua
-- a single shared helper for MarketSense tag matching & role stack caps.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.StockCuration = DTCommon.StockCuration or {}

local Curation = DTCommon.StockCuration

Curation.NOVELTY_JUNK_TAGS = {
    ["Trade.Unsellable"] = true,
    ["Trade.Novelty"] = true,
    ["Hazard.Broken"] = true,
    LiquidHairDye = true,
    LiquidBlood = true,
    FoodPetFood = true,
    GardeningCompost = true,
    GardeningFertilizer = true,
}

Curation.UNIVERSAL_SURVIVAL_TAGS = {
    "Trade.Staple",
    "FoodNonPerishable",
    "LiquidWater",
    "FirstAid",
    "Tool",
    "LiquidFuel",
}

local function collectTagSet(row)
    local set = {}
    if type(row) ~= "table" then return set end
    local lists = { row.expandedTags, row.tags }
    for l = 1, #lists do
        local arr = lists[l]
        if type(arr) == "table" then
            for i = 1, #arr do
                local t = tostring(arr[i] or "")
                if t ~= "" then set[t] = true end
            end
        end
    end
    if row.rarity and tostring(row.rarity) ~= "" then
        set["Rarity." .. tostring(row.rarity)] = true
    end
    return set
end

function Curation.CollectTagSet(row)
    return collectTagSet(row)
end

function Curation.HasTagPrefix(tagSet, prefix)
    if type(tagSet) ~= "table" then return false end
    local plen = #prefix
    for tag, active in pairs(tagSet) do
        if active and string.sub(tag, 1, plen) == prefix then
            return true
        end
    end
    return false
end

function Curation.MatchesSelector(selector, row, tagSet)
    local sel = tostring(selector or "")
    if sel == "" or type(row) ~= "table" then return false end
    if string.sub(sel, 1, 5) == "item:" then
        return tostring(row.fullType or "") == string.sub(sel, 6)
    end
    if string.sub(sel, 1, 4) == "cat:" then
        return tostring(row.category or "") == string.sub(sel, 5)
    end
    if string.sub(sel, 1, 4) == "sub:" then
        local wantedSub = string.sub(sel, 5)
        local rowSub = tostring(row.subcategory or "")
        if rowSub == wantedSub then return true end
        local rowCat = tostring(row.category or "")
        if rowCat ~= "" and rowSub ~= "" and (rowCat .. "." .. rowSub) == wantedSub then
            return true
        end
        return false
    end
    if string.sub(sel, 1, 4) == "tag:" then
        local wanted = string.sub(sel, 5)
        tagSet = tagSet or collectTagSet(row)
        if tagSet[wanted] == true then return true end
        return Curation.HasTagPrefix(tagSet, wanted)
    end
    -- Bare token matches category, subcategory, or tag
    if tostring(row.category or "") == sel or tostring(row.subcategory or "") == sel then
        return true
    end
    tagSet = tagSet or collectTagSet(row)
    return tagSet[sel] == true
end

local function hasExplicitAllowTag(stockPolicy, row, tagSet)
    local allowTags = type(stockPolicy) == "table" and stockPolicy.allowTags or nil
    if type(allowTags) ~= "table" or #allowTags == 0 then return false end
    for i = 1, #allowTags do
        local token = tostring(allowTags[i] or "")
        if token ~= "" then
            if tagSet[token] == true or Curation.MatchesSelector(token, row, tagSet) then
                return true
            end
        end
    end
    return false
end

function Curation.IsAllowedForStock(row, archetype, options)
    if type(row) ~= "table" then return false end
    local stockPolicy = type(archetype) == "table" and archetype.stockPolicy or nil
    local allowNovelty = stockPolicy ~= nil and stockPolicy.allowNoveltyJunk == true
    local allowFresh = (stockPolicy ~= nil and stockPolicy.allowFreshPerishables == true)
        or (type(options) == "table" and options.coldStorage == true)
    local tagSet = collectTagSet(row)

    if tagSet["Trade.Unsellable"] == true or tagSet["Hazard.Broken"] == true then
        return false, "unsellable"
    end

    if not allowNovelty and not hasExplicitAllowTag(stockPolicy, row, tagSet) then
        for blockedTag in pairs(Curation.NOVELTY_JUNK_TAGS) do
            if tagSet[blockedTag] == true then
                return false, "novelty_junk"
            end
        end
    end

    if not allowFresh then
        if tagSet["Trade.Perishable"] == true
            or tagSet["FoodPerishable"] == true
            or Curation.HasTagPrefix(tagSet, "FoodPerishable")
            or tostring(row.subcategory or "") == "Perishable"
        then
            return false, "fresh_perishable"
        end
    end

    return true
end

-- Realistic role-aware stack caps replacing raw weight-bucket over-stacking.
-- Returns minCap, maxCap.
function Curation.RoleStackCap(row, fullType)
    local tagSet = collectTagSet(row)
    local cat = tostring(type(row) == "table" and row.category or "")
    local ft = tostring(fullType or (type(row) == "table" and row.fullType) or "")

    -- UltraRare always 1
    if tagSet["Rarity.UltraRare"] == true then
        return 1, 1
    end
    -- Rare or weapons: 1-2
    if tagSet["Rarity.Rare"] == true or cat == "Weapon"
        or tagSet["Firearm"] == true or tagSet["WeaponMelee"] == true
    then
        -- Ammo inside Weapon category gets consumable cap below
        if tagSet["Ammo"] ~= true and tagSet["AmmoBox"] ~= true
            and not string.find(ft, "Bullets", 1, true)
            and not string.find(ft, "Ammo", 1, true)
        then
            return 1, 2
        end
    end
    -- Small consumables / ammo / fasteners / bandages: 3-15
    if tagSet["Ammo"] == true or tagSet["AmmoBox"] == true
        or tagSet["Bandage"] == true or tagSet["MaterialHardware"] == true
        or tagSet["ResourceHardware"] == true
        or string.find(ft, "Bandage", 1, true)
        or string.find(ft, "Nails", 1, true)
        or string.find(ft, "Screws", 1, true)
        or string.find(ft, "Bullets", 1, true)
    then
        return 3, 15
    end
    -- Perishable food: 1-4
    if tagSet["FoodPerishable"] == true or Curation.HasTagPrefix(tagSet, "FoodPerishable")
        or (type(row) == "table" and tostring(row.subcategory or "") == "Perishable")
    then
        return 1, 4
    end
    -- Food / Beverages / Meds: 2-8
    if cat == "Food" or cat == "Beverage" or cat == "Medical" then
        return 2, 8
    end
    -- Tools, Clothing, Containers, Electronics, Literature, Building, Resource, Liquid, Misc: 1-3
    return 1, 3
end

return Curation
