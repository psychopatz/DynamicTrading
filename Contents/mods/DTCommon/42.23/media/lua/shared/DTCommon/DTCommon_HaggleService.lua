-- Gamified Haggling & Push-Your-Luck Greed service for DynamicTrading.
-- Combines:
--   - Trader Patience pips (modified by traits + relationship)
--   - Escalating Greed Tiers (fair / bold / greedy)
--   - Near-miss Counter-Offer loop (KCD-style split-the-difference)
--   - Good Customer streak bonus
--   - Walk-Away session lockout + dt.player.greedy / dt.player.fair_dealer gossip
--   - Direct registration of "haggle" and "haggle_greedy" requirements into
--     PsychopatzCore.RelationshipGraph so hovering choices highlights the live
--     green acceptance region on the unified 2D Relationship Graph.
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
Haggle.MAX_DISCOUNT = 0.40

Haggle.TIERS = {
    fair = {
        id = "fair",
        label = "Fair Offer",
        requirementID = "haggle_fair",
        minDiscount = 0.01,
        maxDiscount = 0.12,
        threshold = 18,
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
        maxDiscount = 0.27,
        threshold = 36,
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
        minDiscount = 0.27,
        maxDiscount = 0.40,
        threshold = 65,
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
        description = "Modest, respectful discount request.",
        approvalWeight = 0.55,
        respectWeight = 0.45,
        threshold = 18,
    })
    Graph.RegisterRequirement("haggle", {
        id = "haggle",
        label = "Haggle",
        description = "Goodwill and mutual respect help secure a better deal.",
        approvalWeight = 0.55,
        respectWeight = 0.45,
        threshold = 36,
    })
    Graph.RegisterRequirement("haggle_greedy", {
        id = "haggle_greedy",
        label = "Greedy Haggle",
        description = "Aggressive discount demand. High risk of burning patience and reputation.",
        approvalWeight = 0.40,
        respectWeight = 0.60,
        threshold = 65,
        minimumRespect = 25,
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

local function computePatienceMax(traderTraits, relationship)
    local p = Haggle.BASE_PATIENCE
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
        local tm = tradeTraits.GetCommerceModifiers(traderTraits)
        p = p + (tonumber(tm.patienceDelta) or 0)
    end
    local approval = tonumber(relationship and relationship.approval) or 0
    if approval >= 35 then p = p + 1 end
    if approval <= -25 then p = p - 1 end
    return clamp(math.floor(p), Haggle.MIN_PATIENCE, Haggle.MAX_PATIENCE)
end

function Haggle.GetSession(traderID, playerKey, traderTraits, relationship)
    local key = tostring(traderID or "") .. "|" .. tostring(playerKey or "player:local")
    local s = Haggle._sessions[key]
    if not s then
        local maxP = computePatienceMax(traderTraits, relationship)
        s = {
            traderID = tostring(traderID or ""),
            playerKey = tostring(playerKey or "player:local"),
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
    local key = tostring(traderID or "") .. "|" .. tostring(playerKey or "player:local")
    Haggle._sessions[key] = nil
end

local function computeBonus(traderTraits, playerTraits, streak, greedyMisses)
    local bonus = 0
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
        local tm = tradeTraits.GetCommerceModifiers(traderTraits)
        local pm = tradeTraits.GetCommerceModifiers(playerTraits)
        bonus = bonus + (tonumber(tm.haggleBonus) or 0) * 100
        bonus = bonus + (tonumber(pm.haggleBonus) or 0) * 100
    end
    bonus = bonus + math.min(12, (tonumber(streak) or 0) * 4)
    bonus = bonus - (tonumber(greedyMisses) or 0) * 10
    return bonus
end

-- Build a preview evaluation context suitable for Core's 2D Relationship Graph.
function Haggle.BuildGraphContext(discount, traderTraits, playerTraits, session)
    Haggle.RegisterRequirements()
    local tier = Haggle.ClassifyTier(discount)
    local bonus = computeBonus(
        traderTraits,
        playerTraits,
        session and session.streak or 0,
        session and session.greedyMisses or 0
    )
    return tier.requirementID, {
        bonus = bonus,
        modifiers = {
            { id = "haggle_tier", label = tier.label, value = 0 },
        },
    }
end

-- Evaluate a push-your-luck haggle attempt.
-- Returns result table: outcome ("accepted"|"counter"|"rejected"|"walked_away"|"locked"),
--   discount, counterDiscount, patience, maxPatience, tier, delta, margin, gossipEvent.
function Haggle.Attempt(spec)
    Haggle.RegisterRequirements()
    spec = type(spec) == "table" and spec or {}
    local traderID = tostring(spec.traderID or "")
    local playerKey = tostring(spec.playerKey or "player:local")
    local relationship = type(spec.relationship) == "table" and spec.relationship or {}
    local discount = clamp(spec.requestedDiscount, 0.01, Haggle.MAX_DISCOUNT)
    local session = Haggle.GetSession(traderID, playerKey, spec.traderTraits, relationship)

    if session.lockedOut or session.patience <= 0 then
        return {
            outcome = "locked",
            reason = "patience_exhausted",
            patience = 0,
            maxPatience = session.maxPatience,
            discount = session.activeDiscount,
        }
    end

    local tier = Haggle.ClassifyTier(discount)
    local bonus = computeBonus(spec.traderTraits, spec.playerTraits, session.streak, session.greedyMisses)
    local evaluation
    if Graph and type(Graph.Evaluate) == "function" then
        evaluation = Graph.Evaluate(relationship.approval or 0, relationship.respect or 0, tier.requirementID, {
            bonus = bonus,
        })
    else
        local base = (tonumber(relationship.approval) or 0) * 0.5 + (tonumber(relationship.respect) or 0) * 0.5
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
        return {
            outcome = "accepted",
            tier = tier.id,
            discount = discount,
            patience = session.patience,
            maxPatience = session.maxPatience,
            streak = session.streak,
            margin = margin,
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
            gossipEvent = gossipEvent,
            delta = { approval = tier.failApproval, respect = tier.failRespect },
        }
    end

    if margin >= -Haggle.NEAR_MISS_MARGIN then
        local counter = math.floor((discount * 0.5) * 100 + 0.5) / 100
        session.counterOffer = counter
        return {
            outcome = "counter",
            tier = tier.id,
            counterDiscount = counter,
            patience = session.patience,
            maxPatience = session.maxPatience,
            margin = margin,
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
        gossipEvent = gossipEvent,
        delta = { approval = tier.failApproval, respect = tier.failRespect },
    }
end

function Haggle.AcceptCounterOffer(traderID, playerKey)
    local key = tostring(traderID or "") .. "|" .. tostring(playerKey or "player:local")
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
