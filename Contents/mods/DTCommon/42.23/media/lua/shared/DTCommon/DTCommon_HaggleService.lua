-- Unified, leverage-grounded Haggling & Push-Your-Luck Negotiation service for
-- DynamicTrading (single authoritative engine shared by TradeWindow Haggle Bar,
-- TYPE TO TALK chat input, and DTCommon_Server / ExecuteTradeBasket).
--
-- Combines:
--   - Economic Leverage: bulk volume, Wanted/Specialty goods sold, Settlement
--     Market surplus vs. shortage pressure, and trader cash liquidity
--   - Social Standing & Traits: PsychopatzRelationshipGraph (approval/respect),
--     DTCommon_TradeTraits, Good Customer streak, and Gossip reputation drag
--   - Patience pips & KCD-style split-the-difference Counter-Offers
--   - One locked negotiated deal per trade (consumed on commit, anti-arbitrage safe)
--   - Natural chat offer parser (% discounts, exact $ offers, counter acceptance)
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local okGraph, Graph = pcall(require, "PsychopatzCore/Actors/PsychopatzRelationshipGraph")
if not okGraph or type(Graph) ~= "table" then
    Graph = PsychopatzCore and PsychopatzCore.RelationshipGraph or nil
end

DTCommon = DTCommon or {}
DTCommon.Haggle = DTCommon.Haggle or {}

local Haggle = DTCommon.Haggle

Haggle.BASE_PATIENCE = 3
Haggle.MIN_PATIENCE = 1
Haggle.MAX_PATIENCE = 5
Haggle.NEAR_MISS_MARGIN = 15
Haggle.MAX_DISCOUNT = 0.30

Haggle.TIERS = {
    fair = {
        id = "fair",
        label = "Fair Offer",
        requirementID = "haggle_fair",
        minDiscount = 0.01,
        maxDiscount = 0.12,
        threshold = 10,
        failPatienceCost = 1,
        winRespect = 1,
        winApproval = 1,
        failApproval = -1,
        failRespect = 0,
    },
    bold = {
        id = "bold",
        label = "Bold Ask",
        requirementID = "haggle",
        minDiscount = 0.12,
        maxDiscount = 0.22,
        threshold = 28,
        failPatienceCost = 1,
        winRespect = 2,
        winApproval = 0,
        failApproval = -3,
        failRespect = -1,
    },
    greedy = {
        id = "greedy",
        label = "Greedy Demand",
        requirementID = "haggle_greedy",
        minDiscount = 0.22,
        maxDiscount = 0.30,
        threshold = 54,
        failPatienceCost = 2,
        winRespect = 0,
        winApproval = -2,
        failApproval = -8,
        failRespect = -4,
    },
}

Haggle._sessions = Haggle._sessions or {}

local function clamp(v, lo, hi)
    v = tonumber(v) or 0
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

function Haggle.RegisterRequirements()
    if Haggle._reqsRegistered or not Graph or type(Graph.RegisterRequirement) ~= "function" then
        return Haggle._reqsRegistered == true
    end
    Graph.RegisterRequirement("haggle_fair", {
        id = "haggle_fair",
        label = "Fair Haggle",
        description = "Modest, respectful price negotiation.",
        approvalWeight = 0.55,
        respectWeight = 0.45,
        threshold = Haggle.TIERS.fair.threshold,
    })
    Graph.RegisterRequirement("haggle", {
        id = "haggle",
        label = "Haggle",
        description = "Goodwill, mutual respect, and deal leverage secure a better cut.",
        approvalWeight = 0.55,
        respectWeight = 0.45,
        threshold = Haggle.TIERS.bold.threshold,
    })
    Graph.RegisterRequirement("haggle_greedy", {
        id = "haggle_greedy",
        label = "Greedy Haggle",
        description = "Aggressive demand. High risk of burning patience and reputation.",
        approvalWeight = 0.40,
        respectWeight = 0.60,
        threshold = Haggle.TIERS.greedy.threshold,
        minimumRespect = 20,
    })
    Haggle._reqsRegistered = true
    return true
end

function Haggle.ClassifyTier(discount)
    discount = clamp(discount, 0, Haggle.MAX_DISCOUNT)
    if discount >= Haggle.TIERS.greedy.minDiscount then return Haggle.TIERS.greedy end
    if discount >= Haggle.TIERS.bold.minDiscount then return Haggle.TIERS.bold end
    return Haggle.TIERS.fair
end

local function computePatienceMax(traderTraits, relationship, playerTraits)
    local p = Haggle.BASE_PATIENCE
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
        local tm = tradeTraits.GetCommerceModifiers(traderTraits)
        p = p + (tonumber(tm.patienceDelta) or 0)
        if playerTraits then
            local pm = tradeTraits.GetCommerceModifiers(playerTraits)
            p = p + (tonumber(pm.patienceDelta) or 0)
        end
    end
    local approval = tonumber(relationship and relationship.approval) or 0
    if approval >= 35 then p = p + 1 end
    if approval <= -25 then p = p - 1 end
    return clamp(math.floor(p), Haggle.MIN_PATIENCE, Haggle.MAX_PATIENCE)
end

function Haggle.PlayerKey(player)
    if type(player) == "string" and player ~= "" then return player end
    if player and type(player.getUsername) == "function" then
        local ok, name = pcall(player.getUsername, player)
        if ok and name and tostring(name) ~= "" then return tostring(name) end
    end
    return "player:local"
end

function Haggle.GetSession(traderID, playerKey, traderTraits, relationship, playerTraits)
    local pKey = Haggle.PlayerKey(playerKey)
    local key = tostring(traderID or "") .. "|" .. pKey
    local s = Haggle._sessions[key]
    if not s then
        local maxP = computePatienceMax(traderTraits, relationship, playerTraits)
        s = {
            traderID = tostring(traderID or ""),
            playerKey = pKey,
            patience = maxP,
            maxPatience = maxP,
            streak = 0,
            lockedOut = false,
            activeDiscount = 0,
            counterOffer = nil,
            priceFloorMult = 1.0,
            greedyMisses = 0,
        }
        Haggle._sessions[key] = s
    end
    return s
end

function Haggle.ResetSession(traderID, playerKey)
    local key = tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)
    Haggle._sessions[key] = nil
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
-- Returns { bonus, positiveReason, negativeReason, factors }.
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

    -- 1. Trade traits (trader resistance/weakness vs. player haggle traits)
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
        local tm = tradeTraits.GetCommerceModifiers(spec.traderTraits)
        local pm = tradeTraits.GetCommerceModifiers(spec.playerTraits)
        local tResist = tonumber(tm.traderHaggleResist)
        if tResist ~= nil and tResist ~= 0 then
            -- Positive traderHaggleResist makes the trader harder to haggle with;
            -- negative (e.g. NPC with dt_bad_haggler) makes them an easy mark!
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

    -- 2. Bringing Wanted or Specialty goods to the counter
    local wantedCount = math.max(0, math.floor(tonumber(spec.wantedSellCount) or 0))
    local specCount = math.max(0, math.floor(tonumber(spec.specialtySellCount) or 0))
    if wantedCount > 0 then
        addFactor("wanted", math.min(14, 10 + wantedCount * 2))
    elseif specCount > 0 then
        addFactor("specialty", math.min(10, 5 + specCount * 2))
    end

    -- 3. Bulk deal volume leverage (scaled softly by MarketSense price scale if available)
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
    if normGross >= 400 then
        addFactor("bulk", 14)
    elseif normGross >= 200 then
        addFactor("bulk", 9)
    elseif normGross >= 100 then
        addFactor("bulk", 5)
    end

    -- 4. Settlement Market pressure on the items being negotiated
    local pressure = string.lower(tostring(spec.marketPressure or ""))
    if pressure == "surplus" or pressure == "glut" then
        addFactor("surplus", 8)
    elseif pressure == "shortage" or pressure == "crisis" then
        addFactor("shortage", -11)
    end

    -- 5. Trader cash liquidity (hungry for cash vs. cash-strapped on payouts)
    local tBudget = tonumber(spec.traderBudget)
    local tTarget = tonumber(spec.targetBudget)
    if tBudget ~= nil and tTarget ~= nil and tTarget > 0 then
        local ratio = tBudget / tTarget
        if netTotal > 0 and ratio <= 0.35 then
            addFactor("cash_needed", 6)
        elseif netTotal < 0 and ratio <= 0.35 then
            addFactor("tight_cash", -9)
        end
    end

    -- 6. Good-customer streak, greedy misses, and time-waster history
    local streak = session and tonumber(session.streak) or 0
    local greedyMisses = session and tonumber(session.greedyMisses) or 0
    if streak > 0 then
        addFactor("streak", math.min(12, streak * 4))
    end
    if greedyMisses > 0 then
        addFactor("greedy", -(greedyMisses * 10))
    end
    local twCount = math.max(0, math.floor(tonumber(spec.timeWasterCount) or 0))
    if twCount > 0 then
        addFactor("low_trust", -math.min(24, twCount * 10))
    end

    return {
        bonus = bonus,
        positiveReason = bestPosTag,
        negativeReason = bestNegTag,
    }
end

-- Build a preview evaluation context suitable for Core's 2D Relationship Graph.
function Haggle.BuildGraphContext(discount, traderTraits, playerTraits, session)
    Haggle.RegisterRequirements()
    local tier = Haggle.ClassifyTier(discount)
    local lev = Haggle.EvaluateLeverage({
        traderTraits = traderTraits,
        playerTraits = playerTraits,
    }, session)
    return tier.requirementID, {
        bonus = lev.bonus,
        modifiers = {
            { id = "haggle_tier", label = tier.label, value = 0 },
        },
    }
end

-- Diegetic UI demeanor descriptor (replaces raw "Patience: 2/3" text).
function Haggle.DescribeDemeanor(summary)
    if type(summary) ~= "table" then return "Receptive", "neutral" end
    if (tonumber(summary.activeDiscount) or 0) > 0 then
        return string.format("Deal: -%d%%", math.floor(summary.activeDiscount * 100 + 0.5)), "locked_deal"
    end
    local p = math.max(0, math.floor(tonumber(summary.patience) or 0))
    local mp = math.max(1, math.floor(tonumber(summary.maxPatience) or Haggle.BASE_PATIENCE))
    if summary.lockedOut == true or p <= 0 then
        return "Fed Up", "locked"
    elseif p == 1 then
        return "Guarded", "warning"
    elseif p < mp then
        return "Firm", "cautious"
    end
    return "Receptive", "open"
end

-- Parses natural player chat negotiation into an exact offer spec:
--   * "deal" / "sounds fair" / "okay" (when counterOffer active) -> { kind = "accept_counter" }
--   * "knock 12% off" / "15 percent off" -> { kind = "offer", discount = 0.12 }
--   * "how about $80?" / "make it 90 bucks" -> implied % discount vs totals.netTotal
--   * generic "can i get a discount" -> { kind = "offer", discount = 0.08 }
function Haggle.ParseChatOffer(rawText, totals, hasActiveCounter)
    local text = string.lower(tostring(rawText or ""))
    text = string.gsub(string.gsub(text, "^%s+", ""), "%s+$", "")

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

    -- 1. Explicit percentage ("12%", "15 percent")
    local pctNum = tonumber(string.match(text, "(%d+)%s*%%"))
        or tonumber(string.match(text, "(%d+)%s*percent"))
    if pctNum and pctNum > 0 then
        return { kind = "offer", discount = clamp(pctNum / 100, 0.03, Haggle.MAX_DISCOUNT), explicitPct = true }
    end

    -- 2. Explicit dollar offer ("$80", "80 bucks", "80 dollars", "how about 80", "make it 80")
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
            return { kind = "offer", discount = clamp(implied, 0.03, Haggle.MAX_DISCOUNT), explicitDollar = dollarNum }
        elseif rawNet < 0 and dollarNum > math.abs(rawNet) then
            local basePay = math.abs(rawNet)
            local implied = (dollarNum - basePay) / basePay
            return { kind = "offer", discount = clamp(implied, 0.03, Haggle.MAX_DISCOUNT), explicitDollar = dollarNum }
        end
    end

    -- 3. Tone-based natural phrasing fallback
    local discount = 0.08
    if string.find(text, "steep", 1, true)
        or string.find(text, "demand", 1, true)
        or string.find(text, "huge", 1, true)
        or string.find(text, "half", 1, true)
    then
        discount = 0.25
    elseif string.find(text, "better deal", 1, true)
        or string.find(text, "lower", 1, true)
        or string.find(text, "cheaper", 1, true)
        or string.find(text, "bargain", 1, true)
    then
        discount = 0.15
    end
    return { kind = "offer", discount = discount }
end

-- Evaluate a push-your-luck haggle attempt with full economic leverage & grounded reasonTag.
function Haggle.Attempt(spec)
    Haggle.RegisterRequirements()
    spec = type(spec) == "table" and spec or {}
    local traderID = tostring(spec.traderID or "")
    local playerKey = Haggle.PlayerKey(spec.playerKey)
    local relationship = type(spec.relationship) == "table" and spec.relationship or {}
    local discount = clamp(spec.requestedDiscount, 0.01, Haggle.MAX_DISCOUNT)
    local session = Haggle.GetSession(traderID, playerKey, spec.traderTraits, relationship, spec.playerTraits)

    if session.lockedOut or session.patience <= 0 then
        return {
            outcome = "locked",
            reason = "patience_exhausted",
            reasonTag = "locked",
            patience = 0,
            maxPatience = session.maxPatience,
            discount = session.activeDiscount,
            lastWarning = false,
        }
    end

    local tier = Haggle.ClassifyTier(discount)
    local lev = Haggle.EvaluateLeverage(spec, session)
    local bonus = lev.bonus
    local evaluation
    if Graph and type(Graph.Evaluate) == "function" then
        evaluation = Graph.Evaluate(relationship.approval or 0, relationship.respect or 0, tier.requirementID, {
            bonus = bonus,
        })
    else
        local base = (tonumber(relationship.approval) or 0) * 0.55 + (tonumber(relationship.respect) or 0) * 0.45
        local finalScore = base + bonus
        evaluation = {
            finalScore = finalScore,
            threshold = tier.threshold,
            margin = finalScore - tier.threshold,
            insideSuccessRegion = finalScore >= tier.threshold,
        }
    end

    local margin = tonumber(evaluation.margin) or -999
    local gossipEvent = nil
    local dtGossip = rawget(DTCommon, "Gossip")
    local playerName = spec.playerName or spec.culprit or playerKey
    local settlementID = spec.settlementID
    local now = tonumber(spec.now) or 0
    local approval = tonumber(relationship.approval) or 0

    if evaluation.insideSuccessRegion then
        session.activeDiscount = math.max(session.activeDiscount, discount)
        session.counterOffer = nil
        if tier.id == "fair" then
            session.streak = session.streak + 1
            if session.streak >= 3 and dtGossip and type(dtGossip.EmitPlayerReputation) == "function" then
                dtGossip.EmitPlayerReputation("player_fair_dealer", playerName, settlementID, now)
                gossipEvent = "dt.player.fair_dealer"
            end
        end
        local posReason = lev.positiveReason or (approval >= 20 and "warm_bond" or "default")
        return {
            outcome = "accepted",
            tier = tier.id,
            discount = discount,
            patience = session.patience,
            maxPatience = session.maxPatience,
            streak = session.streak,
            margin = margin,
            reasonTag = posReason,
            wantedItemName = spec.wantedItemName,
            lastWarning = false,
            gossipEvent = gossipEvent,
            delta = { approval = tier.winApproval, respect = tier.winRespect },
        }
    end

    -- Failure path: burn patience; near-miss produces KCD-style counter-offer.
    session.patience = math.max(0, session.patience - tier.failPatienceCost)
    session.streak = 0
    if tier.id == "greedy" then
        session.greedyMisses = session.greedyMisses + 1
        session.priceFloorMult = math.min(1.20, session.priceFloorMult + 0.05)
        if dtGossip and type(dtGossip.EmitPlayerReputation) == "function" then
            dtGossip.EmitPlayerReputation("player_greedy", playerName, settlementID, now)
            gossipEvent = "dt.player.greedy"
        end
    end

    local negReason = lev.negativeReason
        or (tier.id == "greedy" and "greedy")
        or (approval < 5 and "low_trust")
        or "default"
    local lastWarning = (session.patience == 1)

    if session.patience <= 0 then
        session.lockedOut = true
        session.counterOffer = nil
        return {
            outcome = "walked_away",
            tier = tier.id,
            discount = session.activeDiscount,
            priceFloorMult = session.priceFloorMult,
            patience = 0,
            maxPatience = session.maxPatience,
            margin = margin,
            reasonTag = negReason,
            lastWarning = false,
            gossipEvent = gossipEvent,
            delta = { approval = tier.failApproval, respect = tier.failRespect },
        }
    end

    if margin >= -Haggle.NEAR_MISS_MARGIN then
        local counter = math.max(0.03, math.floor((discount * 0.5) * 100 + 0.5) / 100)
        session.counterOffer = counter
        return {
            outcome = "counter",
            tier = tier.id,
            counterDiscount = counter,
            patience = session.patience,
            maxPatience = session.maxPatience,
            margin = margin,
            reasonTag = negReason,
            lastWarning = lastWarning,
            gossipEvent = gossipEvent,
            delta = { approval = 0, respect = 0 },
        }
    end

    return {
        outcome = "rejected",
        tier = tier.id,
        discount = session.activeDiscount,
        priceFloorMult = session.priceFloorMult,
        patience = session.patience,
        maxPatience = session.maxPatience,
        margin = margin,
        reasonTag = negReason,
        lastWarning = lastWarning,
        gossipEvent = gossipEvent,
        delta = { approval = tier.failApproval, respect = tier.failRespect },
    }
end

function Haggle.GetStateSummary(traderID, playerKey, traderTraits, relationship, playerTraits)
    local s = Haggle.GetSession(traderID, Haggle.PlayerKey(playerKey), traderTraits, relationship, playerTraits)
    local summary = {
        patience = math.max(0, math.floor(tonumber(s.patience) or 0)),
        maxPatience = math.max(1, math.floor(tonumber(s.maxPatience) or Haggle.BASE_PATIENCE)),
        lockedOut = s.lockedOut == true or (tonumber(s.patience) or 0) <= 0,
        activeDiscount = math.max(0, tonumber(s.activeDiscount) or 0),
        counterDiscount = tonumber(s.counterOffer) or nil,
        streak = math.max(0, math.floor(tonumber(s.streak) or 0)),
    }
    summary.demeanorLabel, summary.demeanorTone = Haggle.DescribeDemeanor(summary)
    return summary
end

function Haggle.GetActiveDiscount(traderID, playerKey)
    local key = tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)
    local s = Haggle._sessions[key]
    if not s then return 0 end
    return clamp(s.activeDiscount, 0, Haggle.MAX_DISCOUNT)
end

function Haggle.ConsumeActiveDiscount(traderID, playerKey)
    local key = tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)
    local s = Haggle._sessions[key]
    if not s then return 0 end
    local consumed = clamp(s.activeDiscount, 0, Haggle.MAX_DISCOUNT)
    s.activeDiscount = 0
    s.counterOffer = nil
    return consumed
end

-- Canonical Deal-First Haggle net adjustment (shared by client preview & server
-- ExecuteTradeBasket). Preserves strict anti-arbitrage safety when both buying
-- and selling in the same basket.
function Haggle.ComputeDealAdjustment(buyTotal, sellTotal, discount)
    buyTotal = math.max(0, math.floor(tonumber(buyTotal) or 0))
    sellTotal = math.max(0, math.floor(tonumber(sellTotal) or 0))
    local rawNet = buyTotal - sellTotal
    local gross = buyTotal + sellTotal
    local d = clamp(discount, 0, Haggle.MAX_DISCOUNT)
    if d <= 0 or gross <= 0 then
        return rawNet, 0
    end
    if rawNet > 0 then
        local save = math.max(1, math.floor(rawNet * d + 0.5))
        save = math.min(math.max(0, rawNet - 1), save)
        return rawNet - save, save
    elseif rawNet < 0 then
        local basePay = math.abs(rawNet)
        local bonus = math.max(1, math.floor(basePay * d + 0.5))
        local maxBonus = math.floor(basePay * 0.35)
        if buyTotal > 0 then
            local arbCap = math.max(0, math.floor(buyTotal * 0.92) - sellTotal)
            if arbCap < maxBonus then maxBonus = arbCap end
        end
        bonus = math.max(0, math.min(bonus, maxBonus))
        return -(basePay + bonus), bonus
    else
        local sweetener = math.max(1, math.floor(gross * d * 0.35 + 0.5))
        return -sweetener, sweetener
    end
end

function Haggle.AcceptCounterOffer(traderID, playerKey)
    local key = tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)
    local s = Haggle._sessions[key]
    if not s or not s.counterOffer then return false, "no_counter_offer" end
    s.activeDiscount = s.counterOffer
    local accepted = s.counterOffer
    s.counterOffer = nil
    s.streak = s.streak + 1
    return true, accepted
end

Haggle.RegisterRequirements()

return Haggle
