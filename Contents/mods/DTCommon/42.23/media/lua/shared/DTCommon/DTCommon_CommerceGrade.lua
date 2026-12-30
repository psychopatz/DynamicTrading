-- Deterministic Commerce Grade (1..4) classifier and MarketSense 7-axis filter builder.
-- Uses MarketSense's 13 root categories (including Beverage), immutable rarity,
-- within-category normalized price quantiles (dynamically refreshed on catalog/pricing
-- revision), Trade.* liquidity class, and Tier.* capability score.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

DTCommon = DTCommon or {}
DTCommon.CommerceGrade = DTCommon.CommerceGrade or {}

local Grade = DTCommon.CommerceGrade
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"

Grade.VERSION = 2
Grade.MIN_GRADE = 1
Grade.MAX_GRADE = 4

-- Pre-calibrated fallback quantiles across all 13 MarketSense root categories.
-- Automatically refreshed from live MarketSense catalog when catalog/pricing revisions advance.
Grade.DEFAULT_ANCHORS = {
    Beverage    = { p40 = 8,  p50 = 11, p65 = 16, p75 = 22, p80 = 28, p90 = 42 },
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
local _cachedCatalogRev = -1
local _cachedPricingRev = -1

local function _cmpNumAsc(a, b) return a < b end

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
        if tagSet["Tier." .. tostring(t)] == true then return t end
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
    _cachedCatalogRev = -1
    _cachedPricingRev = -1
end

function Grade.RebuildAnchorsFromCatalog(items, catalogRev, priceScale, pricingRev)
    if type(items) ~= "table" or #items == 0 then return Grade.DEFAULT_ANCHORS end
    local scale = tonumber(priceScale) or resolvePriceScale(nil)
    if scale <= 0 then scale = 1.0 end
    local byCat = {}
    for i = 1, #items do
        local row = items[i]
        if type(row) == "table" then
            local cat = tostring(row.category or "")
            local p = tonumber(row.price or row.basePrice or row.intrinsicPrice) or 0
            if cat ~= "" and p > 0 then
                local bucket = byCat[cat]
                if not bucket then bucket = {}; byCat[cat] = bucket end
                bucket[#bucket + 1] = p / scale
            end
        end
    end
    local anchors = {}
    for cat, def in pairs(Grade.DEFAULT_ANCHORS) do anchors[cat] = def end
    for cat, list in pairs(byCat) do
        if #list >= 8 then
            PC_Util.sort(list, _cmpNumAsc)
            anchors[cat] = {
                p40 = quantile(list, 0.40), p50 = quantile(list, 0.50),
                p65 = quantile(list, 0.65), p75 = quantile(list, 0.75),
                p80 = quantile(list, 0.80), p90 = quantile(list, 0.90),
            }
        end
    end
    _cachedAnchors = anchors
    _cachedCatalogRev = tonumber(catalogRev) or 0
    _cachedPricingRev = tonumber(pricingRev) or 0
    return anchors
end

function Grade.EnsureAnchorsFresh()
    local gw = rawget(DTCommon, "MarketSenseGateway")
    if not gw or type(gw.IsReady) ~= "function" or not gw.IsReady() then
        return _cachedAnchors or Grade.DEFAULT_ANCHORS
    end
    local cRev = type(gw.GetCatalogRevision) == "function" and gw.GetCatalogRevision() or 0
    local pRev = type(gw.GetPricingRevision) == "function" and gw.GetPricingRevision() or 0
    if _cachedAnchors and _cachedCatalogRev == cRev and _cachedPricingRev == pRev then
        return _cachedAnchors
    end
    local ms = rawget(_G, "MarketSense")
    if type(ms) == "table" and type(ms.QueryItems) == "function" then
        local ok, rows = pcall(ms.QueryItems, { obtainableOnly = true, limit = 5000 })
        if ok and type(rows) == "table" and #rows > 0 then
            return Grade.RebuildAnchorsFromCatalog(rows, cRev, gw.GetPriceScaleFactor(), pRev)
        end
    end
    _cachedCatalogRev = cRev
    _cachedPricingRev = pRev
    return _cachedAnchors or Grade.DEFAULT_ANCHORS
end

function Grade.GetAnchors(category)
    local map = Grade.EnsureAnchorsFresh()
    return map[tostring(category or "")] or FALLBACK_ANCHOR
end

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

    if rarity == "UltraRare"
        or (rarity == "Rare" and normPrice >= anchors.p90)
        or (msTier >= 5 and normPrice >= anchors.p80)
        or ((isSpecialty or isLuxury) and anchors.p90 > 0 and normPrice >= anchors.p90 * 1.5)
    then
        return 4
    end
    if rarity == "Rare"
        or ((isSpecialty or isLuxury) and normPrice >= anchors.p75)
        or (msTier >= 4 and normPrice >= anchors.p65)
        or (anchors.p80 > 0 and normPrice >= anchors.p80)
    then
        return 3
    end
    if rarity == "Uncommon"
        or (anchors.p50 > 0 and normPrice >= anchors.p50)
        or (msTier >= 3 and normPrice >= anchors.p40)
    then
        return 2
    end
    return 1
end

local function isWealthyBand(prosperityBand)
    local b = string.lower(tostring(prosperityBand or ""))
    return b == "prosperous" or b == "opulent"
end

-- Maximum item grade stocked for an archetype's organic roster Rank (1..3)
-- and caravan prosperity band. Guaranteed staples are always exempt.
function Grade.MaxGradeForArchetypeRank(rank, prosperityBand, shelf)
    if shelf == "guaranteed" then return 4 end
    local r = math.max(1, math.min(3, math.floor(tonumber(rank) or 1)))
    local wealthy = isWealthyBand(prosperityBand)
    if shelf == "rare" then
        if r >= 3 then return 4 end
        if r == 2 then return wealthy and 4 or 3 end
        return wealthy and 3 or 2
    end
    if r >= 3 then return 4 end
    if r == 2 then return 3 end
    return wealthy and 3 or 2
end

function Grade.IsAllowedForArchetypeRank(row, rank, prosperityBand, shelf, options)
    if shelf == "guaranteed" then return true, 1 end
    local g = Grade.Evaluate(row, options)
    local maxG = Grade.MaxGradeForArchetypeRank(rank, prosperityBand, shelf)
    return g <= maxG, g
end

-- Builds read-only MarketSense 7-axis query filters directly from organic
-- archetype Rank (1..3) and prosperity band.
local EXCLUDE_BASE = { "Trade.Unsellable" }
local EXCLUDE_STRICT = { "Trade.Unsellable", "Trade.Novelty", "Trade.Perishable" }
local EXCLUDE_NO_NOVELTY = { "Trade.Unsellable", "Trade.Novelty" }
local EXCLUDE_NO_PERISH = { "Trade.Unsellable", "Trade.Perishable" }
local CRAFT_RANK1 = { "Improvised", "Handcrafted", "Manufactured" }
local CRAFT_RANK2 = { "Handcrafted", "Forged", "Manufactured" }
local RARITY_RANK1 = { "Common", "Uncommon" }
local RARITY_RANK2 = { "Common", "Uncommon", "Rare" }

function Grade.BuildAxisFiltersForRank(rank, prosperityBand, options)
    options = type(options) == "table" and options or {}
    local r = math.max(1, math.min(3, math.floor(tonumber(rank) or 1)))
    local band = string.lower(tostring(prosperityBand or "established"))
    local wealthy = (band == "prosperous" or band == "opulent")
    local poor = (band == "destitute" or band == "modest")

    local allowNovelty = options.allowNoveltyJunk == true
    local allowPerish = options.allowFreshPerishables == true
    local excludeTags
    if allowNovelty and allowPerish then
        excludeTags = EXCLUDE_BASE
    elseif allowNovelty then
        excludeTags = EXCLUDE_NO_PERISH
    elseif allowPerish then
        excludeTags = EXCLUDE_NO_NOVELTY
    else
        excludeTags = EXCLUDE_STRICT
    end

    if r == 1 then
        return {
            maxTier = poor and 2 or 3,
            craft = CRAFT_RANK1,
            rarity = wealthy and RARITY_RANK2 or RARITY_RANK1,
            excludeTags = excludeTags,
        }
    elseif r == 2 then
        return {
            maxTier = wealthy and 5 or 4,
            craft = wealthy and nil or CRAFT_RANK2,
            rarity = wealthy and nil or RARITY_RANK2,
            excludeTags = excludeTags,
        }
    end
    return {
        maxTier = 5,
        craft = nil,
        rarity = nil,
        excludeTags = excludeTags,
    }
end

return Grade
