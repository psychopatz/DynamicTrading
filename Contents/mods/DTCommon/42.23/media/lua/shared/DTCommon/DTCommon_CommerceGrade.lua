-- Deterministic Commerce Grade (1..4) classifier for DynamicTrading.
-- Combines MarketSense's immutable rarity, within-category normalized price
-- quantile, Trade.* liquidity class, and Tier.* capability score so every
-- vanilla and modded item across all 12 categories maps to a stable progression
-- band without hand-authored per-item tables.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

DTCommon = DTCommon or {}
DTCommon.CommerceGrade = DTCommon.CommerceGrade or {}

local Grade = DTCommon.CommerceGrade
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"

Grade.VERSION = 1
Grade.MIN_GRADE = 1
Grade.MAX_GRADE = 4

-- Pre-calibrated within-category normalized price quantiles (p40, p50, p65, p75, p80, p90)
-- measured against the live Project Zomboid 42.2x MarketSense catalog.
-- Dynamically refreshed via Grade.RebuildAnchorsFromCatalog when catalog updates.
Grade.DEFAULT_ANCHORS = {
    Building    = { p40 = 16, p50 = 18, p65 = 32, p75 = 44, p80 = 56, p90 = 91 },
    Clothing    = { p40 = 22, p50 = 26, p65 = 56, p75 = 88, p80 = 104, p90 = 141 },
    Container   = { p40 = 36, p50 = 50, p65 = 74, p75 = 93, p80 = 118, p90 = 181 },
    Electronics = { p40 = 60, p50 = 78, p65 = 84, p75 = 90, p80 = 115, p90 = 185 },
    Food        = { p40 = 10, p50 = 12, p65 = 15, p75 = 18, p80 = 21, p90 = 28 },
    Liquid      = { p40 = 17, p50 = 20, p65 = 34, p75 = 47, p80 = 52, p90 = 58 },
    Literature  = { p40 = 8,  p50 = 9,  p65 = 40, p75 = 67, p80 = 95, p90 = 148 },
    Medical     = { p40 = 7,  p50 = 7,  p65 = 18, p75 = 27, p80 = 40, p90 = 69 },
    Misc        = { p40 = 7,  p50 = 7,  p65 = 11, p75 = 14, p80 = 15, p90 = 17 },
    Resource    = { p40 = 10, p50 = 13, p65 = 19, p75 = 24, p80 = 27, p90 = 34 },
    Tool        = { p40 = 40, p50 = 56, p65 = 66, p75 = 74, p80 = 78, p90 = 83 },
    Weapon      = { p40 = 55, p50 = 85, p65 = 105, p75 = 121, p80 = 165, p90 = 310 },
}

local FALLBACK_ANCHOR = { p40 = 15, p50 = 25, p65 = 45, p75 = 70, p80 = 100, p90 = 180 }

local _cachedAnchors = nil
local _cachedRevision = -1

local function _cmpNumAsc(a, b)
    return a < b
end

local function quantile(sorted, q)
    local n = #sorted
    if n == 0 then return 0 end
    local idx = math.floor((n - 1) * q + 0.5) + 1
    if idx < 1 then idx = 1 elseif idx > n then idx = n end
    return sorted[idx]
end

local function resolvePriceScale(options)
    if type(options) == "table" and tonumber(options.priceScale) and tonumber(options.priceScale) > 0 then
        return tonumber(options.priceScale)
    end
    local gw = rawget(DTCommon, "MarketSenseGateway")
    if gw and type(gw.GetPriceScaleFactor) == "function" then
        local s = tonumber(gw.GetPriceScaleFactor())
        if s and s > 0 then return s end
    end
    return 1.0
end

local function extractMarketTier(tagSet)
    for t = 5, 1, -1 do
        if tagSet["Tier." .. tostring(t)] == true then
            return t
        end
    end
    return 1
end

local function extractRarity(row, tagSet)
    local r = type(row) == "table" and row.rarity and tostring(row.rarity) or ""
    if r == "UltraRare" or tagSet["Rarity.UltraRare"] == true then return "UltraRare" end
    if r == "Rare" or tagSet["Rarity.Rare"] == true then return "Rare" end
    if r == "Uncommon" or tagSet["Rarity.Uncommon"] == true then return "Uncommon" end
    return "Common"
end

function Grade.ResetCache()
    _cachedAnchors = nil
    _cachedRevision = -1
end

function Grade.RebuildAnchorsFromCatalog(items, revision, priceScale)
    if type(items) ~= "table" or #items == 0 then return Grade.DEFAULT_ANCHORS end
    local scale = tonumber(priceScale) or 1.0
    if scale <= 0 then scale = 1.0 end
    local byCat = {}
    for i = 1, #items do
        local row = items[i]
        if type(row) == "table" then
            local cat = tostring(row.category or "")
            local p = tonumber(row.price or row.basePrice or row.intrinsicPrice) or 0
            if cat ~= "" and p > 0 then
                local bucket = byCat[cat]
                if not bucket then
                    bucket = {}
                    byCat[cat] = bucket
                end
                bucket[#bucket + 1] = p / scale
            end
        end
    end
    local anchors = {}
    for cat, def in pairs(Grade.DEFAULT_ANCHORS) do
        anchors[cat] = def
    end
    for cat, list in pairs(byCat) do
        if #list >= 8 then
            PC_Util.sort(list, _cmpNumAsc)
            anchors[cat] = {
                p40 = quantile(list, 0.40),
                p50 = quantile(list, 0.50),
                p65 = quantile(list, 0.65),
                p75 = quantile(list, 0.75),
                p80 = quantile(list, 0.80),
                p90 = quantile(list, 0.90),
            }
        end
    end
    _cachedAnchors = anchors
    _cachedRevision = tonumber(revision) or 0
    return anchors
end

function Grade.GetAnchors(category)
    local map = _cachedAnchors or Grade.DEFAULT_ANCHORS
    return map[tostring(category or "")] or FALLBACK_ANCHOR
end

-- Deterministically classify any MarketSense item row into Commerce Grade 1..4.
function Grade.Evaluate(row, options)
    if type(row) ~= "table" then return 1 end
    local tagSet = (type(options) == "table" and options.tagSet) or Curation.CollectTagSet(row)
    local cat = tostring(row.category or "")
    local anchors = Grade.GetAnchors(cat)
    local scale = resolvePriceScale(options)
    local rawPrice = tonumber(row.price or row.basePrice or row.intrinsicPrice) or 0
    local normPrice = rawPrice / scale
    local rarity = extractRarity(row, tagSet)
    local msTier = extractMarketTier(tagSet)
    local isSpecialty = tagSet["Trade.Specialty"] == true
    local isLuxury = tagSet["Trade.Luxury"] == true

    -- Grade 4: UltraRare, Rare top-10% value, high-value Tier.5, or extreme luxury/specialty price
    if rarity == "UltraRare"
        or (rarity == "Rare" and normPrice >= anchors.p90)
        or (msTier >= 5 and normPrice >= anchors.p80)
        or ((isSpecialty or isLuxury) and anchors.p90 > 0 and normPrice >= anchors.p90 * 1.5)
    then
        return 4
    end

    -- Grade 3: Rare, high-value Specialty/Luxury, solid Tier.4, or top-20% price band
    if rarity == "Rare"
        or ((isSpecialty or isLuxury) and normPrice >= anchors.p75)
        or (msTier >= 4 and normPrice >= anchors.p65)
        or (anchors.p80 > 0 and normPrice >= anchors.p80)
    then
        return 3
    end

    -- Grade 2: Uncommon, above-median price, or mid-value Tier.3
    if rarity == "Uncommon"
        or (anchors.p50 > 0 and normPrice >= anchors.p50)
        or (msTier >= 3 and normPrice >= anchors.p40)
    then
        return 2
    end

    return 1
end

-- Maximum item grade routinely stocked for a trader's standing tier (1..4).
-- Guaranteed staples are always exempt; rare shelf gets +1 ceiling when unlocked.
function Grade.MaxGradeForStanding(tradeTier, shelf)
    local t = tonumber(tradeTier)
    if not t then return 4 end
    t = math.max(1, math.min(4, math.floor(t)))
    if shelf == "guaranteed" then return 4 end
    if shelf == "rare" then
        if t <= 1 then return 2 end
        if t == 2 then return 3 end
        return 4
    end
    if t == 1 then return 2 end
    if t == 2 then return 3 end
    if t == 3 then return 3 end
    return 4
end

function Grade.IsAllowedForStanding(row, tradeTier, shelf, options)
    if tonumber(tradeTier) == nil or shelf == "guaranteed" then
        return true, 1
    end
    local g = Grade.Evaluate(row, options)
    local maxG = Grade.MaxGradeForStanding(tradeTier, shelf)
    return g <= maxG, g
end

return Grade
