-- Unified, leverage-grounded Haggling & Push-Your-Luck Negotiation service for
-- DynamicTrading (single authoritative engine shared by TradeWindow Haggle Bar,
-- TYPE TO TALK chat input, and DTCommon_Server / ExecuteTradeBasket).
-- Delegates leverage/parsing to DTCommon_HaggleLeverage and emergent utility
-- outcome scoring to DTCommon_HaggleUtility (<= 330 LOC).
-- Kahlua2-safe Lua 5.1, zero bare table.sort, DT_STANDALONE + DT_EXPANDED safe.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Graph = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_RelationshipGraph")
if type(Graph) ~= "table" then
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
        id = "fair", label = "Fair Offer", requirementID = "haggle_fair",
        minDiscount = 0.01, maxDiscount = 0.12, threshold = 10,
        failPatienceCost = 1, winRespect = 1, winApproval = 1, failApproval = -1, failRespect = 0,
    },
    bold = {
        id = "bold", label = "Bold Ask", requirementID = "haggle",
        minDiscount = 0.12, maxDiscount = 0.22, threshold = 28,
        failPatienceCost = 1, winRespect = 2, winApproval = 0, failApproval = -3, failRespect = -1,
    },
    greedy = {
        id = "greedy", label = "Greedy Demand", requirementID = "haggle_greedy",
        minDiscount = 0.22, maxDiscount = 0.30, threshold = 54,
        failPatienceCost = 2, winRespect = 0, winApproval = -2, failApproval = -8, failRespect = -4,
    },
}

Haggle._sessions = Haggle._sessions or {}

local function clamp(v, lo, hi)
    v = tonumber(v) or 0
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

require "DTCommon/DTCommon_HaggleLeverage"
require "DTCommon/DTCommon_HaggleUtility"

function Haggle.RegisterRequirements()
    if Haggle._reqsRegistered or not Graph or type(Graph.RegisterRequirement) ~= "function" then
        return Haggle._reqsRegistered == true
    end
    Graph.RegisterRequirement("haggle_fair", {
        id = "haggle_fair", label = "Fair Haggle",
        description = "Modest, respectful price negotiation.",
        approvalWeight = 0.55, respectWeight = 0.45, threshold = Haggle.TIERS.fair.threshold,
    })
    Graph.RegisterRequirement("haggle", {
        id = "haggle", label = "Haggle",
        description = "Goodwill, mutual respect, and deal leverage secure a better cut.",
        approvalWeight = 0.55, respectWeight = 0.45, threshold = Haggle.TIERS.bold.threshold,
    })
    Graph.RegisterRequirement("haggle_greedy", {
        id = "haggle_greedy", label = "Greedy Haggle",
        description = "Aggressive demand. High risk of burning patience and reputation.",
        approvalWeight = 0.40, respectWeight = 0.60, threshold = Haggle.TIERS.greedy.threshold,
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
            traderID = tostring(traderID or ""), playerKey = pKey,
            patience = maxP, maxPatience = maxP, streak = 0, lockedOut = false,
            activeDiscount = 0, counterOffer = nil, priceFloorMult = 1.0, greedyMisses = 0,
        }
        Haggle._sessions[key] = s
    end
    return s
end

function Haggle.ResetSession(traderID, playerKey)
    Haggle._sessions[tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)] = nil
end

-- Evaluate a push-your-luck haggle attempt with economic leverage + emergent utility outcome.
function Haggle.Attempt(spec)
    Haggle.RegisterRequirements()
    spec = type(spec) == "table" and spec or {}
    local traderID = tostring(spec.traderID or "")
    local playerKey = Haggle.PlayerKey(spec.playerKey)
    local relationship = type(spec.relationship) == "table" and spec.relationship or {}
    local discount = clamp(spec.requestedDiscount, 0.01, Haggle.MAX_DISCOUNT)
    local session = Haggle.GetSession(traderID, playerKey, spec.traderTraits, relationship, spec.playerTraits)

    -- Hard non-probabilistic lockout invariant (IsTradeLockedOut / exhausted patience).
    if spec.isTradeLockedOut == true or session.lockedOut or session.patience <= 0 then
        return {
            outcome = "locked",
            utilityOutcome = "GET_ANNOYED",
            reason = spec.isTradeLockedOut == true and "trade_locked_out" or "patience_exhausted",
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
            finalScore = finalScore, threshold = tier.threshold,
            margin = finalScore - tier.threshold, insideSuccessRegion = finalScore >= tier.threshold,
        }
    end

    local utilityOutcome, utilityDiag = Haggle.ResolveEmergentOutcome(spec, session)
    local margin = tonumber(evaluation.margin) or -999
    local gossipEvent = nil
    local dtGossip = rawget(DTCommon, "Gossip")
    local playerName = spec.playerName or spec.culprit or playerKey
    local settlementID = spec.settlementID
    local now = tonumber(spec.now) or 0
    local approval = tonumber(relationship.approval) or 0

    local acceptedByUtility = (spec.useUtilityOutcome == true and utilityOutcome == "ACCEPT_DISCOUNT")
    local forcedHoldByUtility = (spec.useUtilityOutcome == true and (utilityOutcome == "HOLD_FIRM" or utilityOutcome == "GET_ANNOYED"))
    local accepted = (spec.useUtilityOutcome == true) and acceptedByUtility or evaluation.insideSuccessRegion

    if accepted and not forcedHoldByUtility then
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
            utilityOutcome = utilityOutcome or "ACCEPT_DISCOUNT",
            utilityDiag = utilityDiag,
            tier = tier.id, discount = discount,
            patience = session.patience, maxPatience = session.maxPatience,
            streak = session.streak, margin = margin,
            reasonTag = posReason, wantedItemName = spec.wantedItemName,
            lastWarning = false, gossipEvent = gossipEvent,
            delta = { approval = tier.winApproval, respect = tier.winRespect },
        }
    end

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

    local negReason = lev.negativeReason or (tier.id == "greedy" and "greedy") or (approval < 5 and "low_trust") or "default"
    local lastWarning = (session.patience == 1)

    if session.patience <= 0 then
        session.lockedOut = true
        session.counterOffer = nil
        return {
            outcome = "walked_away",
            utilityOutcome = utilityOutcome or "GET_ANNOYED",
            utilityDiag = utilityDiag,
            tier = tier.id, discount = session.activeDiscount, priceFloorMult = session.priceFloorMult,
            patience = 0, maxPatience = session.maxPatience, margin = margin,
            reasonTag = negReason, lastWarning = false, gossipEvent = gossipEvent,
            delta = { approval = tier.failApproval, respect = tier.failRespect },
        }
    end

    local wantsCounter = (spec.useUtilityOutcome == true and utilityOutcome == "COUNTER_OFFER")
        or (spec.useUtilityOutcome ~= true and margin >= -Haggle.NEAR_MISS_MARGIN)
    if wantsCounter then
        local counter = math.max(0.03, math.floor((discount * 0.5) * 100 + 0.5) / 100)
        session.counterOffer = counter
        return {
            outcome = "counter",
            utilityOutcome = utilityOutcome or "COUNTER_OFFER",
            utilityDiag = utilityDiag,
            tier = tier.id, counterDiscount = counter,
            patience = session.patience, maxPatience = session.maxPatience, margin = margin,
            reasonTag = negReason, lastWarning = lastWarning, gossipEvent = gossipEvent,
            delta = { approval = 0, respect = 0 },
        }
    end

    return {
        outcome = "rejected",
        utilityOutcome = utilityOutcome or "HOLD_FIRM",
        utilityDiag = utilityDiag,
        tier = tier.id, discount = session.activeDiscount, priceFloorMult = session.priceFloorMult,
        patience = session.patience, maxPatience = session.maxPatience, margin = margin,
        reasonTag = negReason, lastWarning = lastWarning, gossipEvent = gossipEvent,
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
    local s = Haggle._sessions[tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)]
    return s and clamp(s.activeDiscount, 0, Haggle.MAX_DISCOUNT) or 0
end

function Haggle.ConsumeActiveDiscount(traderID, playerKey)
    local s = Haggle._sessions[tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)]
    if not s then return 0 end
    local consumed = clamp(s.activeDiscount, 0, Haggle.MAX_DISCOUNT)
    s.activeDiscount, s.counterOffer = 0, nil
    return consumed
end

function Haggle.ComputeDealAdjustment(buyTotal, sellTotal, discount)
    buyTotal = math.max(0, math.floor(tonumber(buyTotal) or 0))
    sellTotal = math.max(0, math.floor(tonumber(sellTotal) or 0))
    local rawNet, gross = buyTotal - sellTotal, buyTotal + sellTotal
    local d = clamp(discount, 0, Haggle.MAX_DISCOUNT)
    if d <= 0 or gross <= 0 then return rawNet, 0 end
    if rawNet > 0 then
        local save = math.min(math.max(0, rawNet - 1), math.max(1, math.floor(rawNet * d + 0.5)))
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
    local s = Haggle._sessions[tostring(traderID or "") .. "|" .. Haggle.PlayerKey(playerKey)]
    if not s or not s.counterOffer then return false, "no_counter_offer" end
    s.activeDiscount = s.counterOffer
    local accepted = s.counterOffer
    s.counterOffer = nil
    s.streak = s.streak + 1
    return true, accepted
end

Haggle.RegisterRequirements()

return Haggle
