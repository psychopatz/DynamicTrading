-- Leverage, demeanor, and natural chat offer parsing helpers for DTCommon.Haggle.
-- Cohesive slice extracted from DTCommon_HaggleService.lua (<= 270 LOC).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, DT_STANDALONE + DT_EXPANDED safe).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.Haggle = DTCommon.Haggle or {}
local Haggle = DTCommon.Haggle

local function clamp(v, lo, hi)
    v = tonumber(v) or 0
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

-- Collects real economic leverage (Wanted/Specialty sells + Shortage/Surplus
-- market pressure) from a TradeWindow's queued rows (single shared helper).
function Haggle.CollectBasketLeverage(win)
    local wantedCount, specCount = 0, 0
    local wantedName = nil
    local shortageHits, surplusHits = 0, 0
    if type(win) == "table" then
        for _, r in ipairs(win.tradePlayerRows or {}) do
            if r and (tonumber(r.selectedQuantity) or 0) > 0 then
                local tag = string.lower(tostring(r.priceTagText or ""))
                if string.find(tag, "wanted", 1, true) then
                    wantedCount = wantedCount + 1
                    if not wantedName then wantedName = r.name end
                elseif string.find(tag, "specialty", 1, true) then
                    specCount = specCount + 1
                end
                if string.find(tag, "shortage", 1, true) then shortageHits = shortageHits + 1 end
                if string.find(tag, "glut", 1, true) or string.find(tag, "surplus", 1, true) then surplusHits = surplusHits + 1 end
            end
        end
        for _, r in ipairs(win.tradeStockRows or {}) do
            if r and (tonumber(r.selectedQuantity) or 0) > 0 then
                local tag = string.lower(tostring(r.priceTagText or ""))
                if string.find(tag, "shortage", 1, true) or string.find(tag, "crisis", 1, true) then shortageHits = shortageHits + 1 end
                if string.find(tag, "glut", 1, true) or string.find(tag, "surplus", 1, true) then surplusHits = surplusHits + 1 end
            end
        end
    end
    local pressure = nil
    if shortageHits > surplusHits then pressure = "shortage"
    elseif surplusHits > shortageHits then pressure = "surplus" end
    return {
        wantedSellCount = wantedCount,
        specialtySellCount = specCount,
        wantedItemName = wantedName,
        marketPressure = pressure,
    }
end

-- Computes real economic & trait leverage from the active counter deal.
function Haggle.EvaluateLeverage(spec, session)
    spec = type(spec) == "table" and spec or {}
    local bonus = 0
    local bestPosTag, bestPosVal = nil, 0
    local bestNegTag, bestNegVal = nil, 0

    local function addFactor(tag, delta)
        delta = tonumber(delta) or 0
        if delta == 0 then return end
        bonus = bonus + delta
        if delta > bestPosVal then
            bestPosVal = delta
            bestPosTag = tag
        elseif delta < bestNegVal then
            bestNegVal = delta
            bestNegTag = tag
        end
    end

    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
        local tm = tradeTraits.GetCommerceModifiers(spec.traderTraits)
        local pm = tradeTraits.GetCommerceModifiers(spec.playerTraits)
        local tResist = tonumber(tm.traderHaggleResist)
        if tResist ~= nil and tResist ~= 0 then
            addFactor(tResist > 0 and "shrewd" or "easy_mark", -tResist * 100)
        else
            local tBonus = (tonumber(tm.haggleBonus) or 0) * 100
            if (tonumber(tm.sellPriceMult) or 1.0) > 1.04 and (tonumber(tm.patienceDelta) or 0) < 0 then
                addFactor("shrewd", -math.abs(tBonus ~= 0 and tBonus or 10))
            elseif tBonus ~= 0 then
                addFactor(tBonus > 0 and "generous" or "shrewd", tBonus)
            end
        end
        local pBonus = (tonumber(pm.haggleBonus) or 0) * 100
        if pBonus > 0 then
            addFactor("silver_tongue", pBonus)
        elseif pBonus < 0 then
            addFactor("bad_haggler", pBonus)
        end
    end

    local wantedCount = math.max(0, math.floor(tonumber(spec.wantedSellCount) or 0))
    local specCount = math.max(0, math.floor(tonumber(spec.specialtySellCount) or 0))
    if wantedCount > 0 then
        addFactor("wanted", math.min(14, 10 + wantedCount * 2))
    elseif specCount > 0 then
        addFactor("specialty", math.min(10, 5 + specCount * 2))
    end

    local buyTotal = math.max(0, tonumber(spec.buyTotal) or 0)
    local sellTotal = math.max(0, tonumber(spec.sellTotal) or 0)
    local gross = math.max(tonumber(spec.grossTotal) or 0, buyTotal + sellTotal)
    local netTotal = tonumber(spec.netTotal)
    if netTotal == nil then netTotal = buyTotal - sellTotal end
    local scale = 1.0
    local gw = rawget(DTCommon, "MarketSenseGateway")
    if gw and type(gw.GetPriceScaleFactor) == "function" then
        local s = tonumber(gw.GetPriceScaleFactor())
        if s and s > 0.1 then scale = s end
    end
    local normGross = gross / scale
    if normGross >= 400 then addFactor("bulk", 14)
    elseif normGross >= 200 then addFactor("bulk", 9)
    elseif normGross >= 100 then addFactor("bulk", 5) end

    local pressure = string.lower(tostring(spec.marketPressure or ""))
    if pressure == "surplus" or pressure == "glut" then addFactor("surplus", 8)
    elseif pressure == "shortage" or pressure == "crisis" then addFactor("shortage", -11) end

    -- Ad-special follow-through leverage bonus (+10 when player responded to this trader's live ad)
    local sc = rawget(DTCommon, "TraderSocialCommerce")
    if sc and type(sc.GetAdSpecialBonus) == "function" and spec.traderID then
        local adBonus = sc.GetAdSpecialBonus(spec.traderID, spec.playerKey, spec.now)
        if adBonus and adBonus > 0 then
            addFactor("ad_special", adBonus)
        end
    end

    local tBudget = tonumber(spec.traderBudget)
    local tTarget = tonumber(spec.targetBudget)
    if tBudget ~= nil and tTarget ~= nil and tTarget > 0 then
        local ratio = tBudget / tTarget
        if netTotal > 0 and ratio <= 0.35 then addFactor("cash_needed", 6)
        elseif netTotal < 0 and ratio <= 0.35 then addFactor("tight_cash", -9) end
    end

    local streak = session and tonumber(session.streak) or 0
    local greedyMisses = session and tonumber(session.greedyMisses) or 0
    if streak > 0 then addFactor("streak", math.min(12, streak * 4)) end
    if greedyMisses > 0 then addFactor("greedy", -(greedyMisses * 10)) end
    local twCount = math.max(0, math.floor(tonumber(spec.timeWasterCount) or 0))
    if twCount > 0 then addFactor("low_trust", -math.min(24, twCount * 10)) end

    -- Bounded chat argument rewards (strictly backed by live basket facts, anti-exploit)
    if spec.wantedArgument == true and wantedCount > 0 then addFactor("wanted_argument", 4) end
    if spec.bulkArgument == true and normGross >= 100 then addFactor("bulk_argument", 4) end
    if spec.conditionPushback == true and buyTotal > 0 then addFactor("condition_pushback", 4) end

    -- Fulfilled PsychopatzSocialPromises micro-favor credit grants real leverage
    local favorBonus = tonumber(spec.favorDiscountBonus) or 0
    if favorBonus <= 0 and type(spec.traderActor) == "table" then
        local Promises = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_SocialPromises")
        if type(Promises) == "table" and type(Promises.GetFavorDiscount) == "function" then
            local rawFavor = Promises.GetFavorDiscount(spec.traderActor, spec.playerKey, spec.now)
            favorBonus = tonumber(rawFavor) or 0
        end
    end
    if favorBonus > 0 then addFactor("favor_kept", 12) end

    return { bonus = bonus, positiveReason = bestPosTag, negativeReason = bestNegTag, favorBonus = favorBonus }
end

function Haggle.BuildGraphContext(discount, traderTraits, playerTraits, session)
    Haggle.RegisterRequirements()
    local tier = Haggle.ClassifyTier(discount)
    local lev = Haggle.EvaluateLeverage({ traderTraits = traderTraits, playerTraits = playerTraits }, session)
    return tier.requirementID, {
        bonus = lev.bonus,
        modifiers = { { id = "haggle_tier", label = tier.label, value = 0 } },
    }
end

function Haggle.DescribeDemeanor(summary)
    if type(summary) ~= "table" then return "Receptive", "neutral" end
    if (tonumber(summary.activeDiscount) or 0) > 0 then
        return string.format("Deal: -%d%%", math.floor(summary.activeDiscount * 100 + 0.5)), "locked_deal"
    end
    local p = math.max(0, math.floor(tonumber(summary.patience) or 0))
    local mp = math.max(1, math.floor(tonumber(summary.maxPatience) or Haggle.BASE_PATIENCE))
    if summary.lockedOut == true or p <= 0 then return "Fed Up", "locked"
    elseif p == 1 then return "Guarded", "warning"
    elseif p < mp then return "Firm", "cautious" end
    return "Receptive", "open"
end

function Haggle.ParseChatOffer(rawText, totals, hasActiveCounter)
    local text = string.lower(tostring(rawText or ""))
    text = string.gsub(string.gsub(text, "^%s+", ""), "%s+$", "")

    if string.find(text, "even this out", 1, true)
        or string.find(text, "cover the difference", 1, true)
        or string.find(text, "covers the difference", 1, true)
        or string.find(text, "make up the difference", 1, true)
        or string.find(text, "close the gap", 1, true)
    then
        return { kind = "barter_gap" }
    end

    if string.find(text, "refill ", 1, true)
        or string.find(text, "top off ", 1, true)
        or string.find(text, "fill up ", 1, true)
    then
        return { kind = "fluid_refill" }
    end

    if hasActiveCounter == true then
        if text == "deal" or text == "ok" or text == "okay" or text == "sure"
            or text == "yes" or text == "fine" or text == "alright"
            or string.find(text, "sounds fair", 1, true)
            or string.find(text, "i'll take it", 1, true)
            or string.find(text, "take that", 1, true)
            or string.find(text, "shake on it", 1, true)
        then
            return { kind = "accept_counter" }
        end
    end

    local wantedArg = string.find(text, "you wanted", 1, true) ~= nil
        or string.find(text, "you're looking for", 1, true) ~= nil
        or string.find(text, "you need", 1, true) ~= nil
        or string.find(text, "what you wanted", 1, true) ~= nil
    local condPush = string.find(text, "beat up", 1, true) ~= nil
        or string.find(text, "worn out", 1, true) ~= nil
        or string.find(text, "busted", 1, true) ~= nil
        or string.find(text, "rough shape", 1, true) ~= nil
        or string.find(text, "damaged", 1, true) ~= nil
        or string.find(text, "scratched", 1, true) ~= nil
    local bulkArg = string.find(text, "whole lot", 1, true) ~= nil
        or string.find(text, "all of it", 1, true) ~= nil
        or string.find(text, "in bulk", 1, true) ~= nil
        or string.find(text, "big order", 1, true) ~= nil
    local argTag = (wantedArg and "wanted") or (condPush and "condition") or (bulkArg and "bulk") or nil

    local function withArgs(tbl)
        tbl.wantedArgument = wantedArg
        tbl.conditionPushback = condPush
        tbl.bulkArgument = bulkArg
        tbl.argumentTag = argTag
        return tbl
    end

    local pctNum = tonumber(string.match(text, "(%d+)%s*%%"))
        or tonumber(string.match(text, "(%d+)%s*percent"))
    if pctNum and pctNum > 0 then
        return withArgs({ kind = "offer", discount = clamp(pctNum / 100, 0.03, Haggle.MAX_DISCOUNT), explicitPct = true })
    end

    -- Explicit dollar reduction ("knock $20 off", "$15 off", "take 10 bucks off")
    local offNum = tonumber(string.match(text, "%$%s*(%d+)%s+off"))
        or tonumber(string.match(text, "knock%s+%$?%s*(%d+)%s+off"))
        or tonumber(string.match(text, "take%s+%$?%s*(%d+)%s+off"))
        or tonumber(string.match(text, "(%d+)%s+bucks%s+off"))
        or tonumber(string.match(text, "(%d+)%s+dollars%s+off"))
    if offNum and offNum > 0 and type(totals) == "table" then
        local rawNet = math.abs(tonumber(totals.netTotal) or 0)
        if rawNet > 0 then
            local implied = offNum / rawNet
            return withArgs({ kind = "offer", discount = clamp(implied, 0.03, Haggle.MAX_DISCOUNT), explicitDollarOff = offNum })
        end
    end

    local dollarNum = tonumber(string.match(text, "%$%s*(%d+)"))
        or tonumber(string.match(text, "(%d+)%s*bucks"))
        or tonumber(string.match(text, "(%d+)%s*dollars"))
        or tonumber(string.match(text, "about%s+(%d+)"))
        or tonumber(string.match(text, "make it%s+(%d+)"))
        or tonumber(string.match(text, "pay%s+(%d+)"))
        or tonumber(string.match(text, "give me%s+(%d+)"))
    if dollarNum and dollarNum > 0 and type(totals) == "table" then
        local rawNet = tonumber(totals.netTotal) or 0
        if rawNet > 0 and dollarNum < rawNet then
            local implied = (rawNet - dollarNum) / rawNet
            return withArgs({ kind = "offer", discount = clamp(implied, 0.03, Haggle.MAX_DISCOUNT), explicitDollar = dollarNum })
        elseif rawNet < 0 and dollarNum > math.abs(rawNet) then
            local basePay = math.abs(rawNet)
            local implied = (dollarNum - basePay) / basePay
            return withArgs({ kind = "offer", discount = clamp(implied, 0.03, Haggle.MAX_DISCOUNT), explicitDollar = dollarNum })
        end
    end

    local discount = 0.08
    if string.find(text, "steep", 1, true) or string.find(text, "demand", 1, true)
        or string.find(text, "huge", 1, true) or string.find(text, "half", 1, true)
    then
        discount = 0.25
    elseif string.find(text, "better deal", 1, true) or string.find(text, "lower", 1, true)
        or string.find(text, "cheaper", 1, true) or string.find(text, "bargain", 1, true)
    then
        discount = 0.15
    end
    return withArgs({ kind = "offer", discount = discount })
end

return Haggle
