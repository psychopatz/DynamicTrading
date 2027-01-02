-- Rendezvous willingness evaluation, refusal intel discovery, persuasion/auction
-- bidding, and Cash-on-Arrival fee settlement for DTCommon.TraderWorld.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local M = {}

local function getWorld()
    DTCommon.TraderWorld = DTCommon.TraderWorld or {}
    return DTCommon.TraderWorld
end

local function getInternal()
    return getWorld().Internal or {}
end

local function getRendezvousInternal()
    return getWorld().RendezvousInternal or {}
end

local function resolveTraderWantedItem(record)
    local ca = type(record) == "table" and record.ca or nil
    local sid = ca and (ca.currentSettlementID or ca.homeSettlementID or ca.lastSettlementID) or nil
    local wanted = rawget(DTCommon, "WantedOrders")
    if sid and sid ~= "" and wanted and type(wanted.GenerateForSettlement) == "function" then
        local ok, orders = pcall(wanted.GenerateForSettlement, sid, { limit = 1 })
        if ok and type(orders) == "table" and type(orders[1]) == "table" then
            return orders[1].selector, orders[1].label
        end
    end
    return nil, nil
end

local function resolveRefusalIntel(traderID, record, provider, policy, curPos, destPos, dist, reason, rel, pKey, now)
    local I = getInternal()
    local Callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
    if not Callout then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/Spatial/PC_LocationCallout")
        if type(loaded) == "table" then Callout = loaded end
    end
    local currentLoc = nil
    if Callout and type(Callout.Describe) == "function" and type(curPos) == "table"
        and tonumber(curPos.x) and tonumber(curPos.y)
    then
        local okD, desc = pcall(Callout.Describe, curPos, destPos, { precise = false })
        if okD and type(desc) == "string" and desc ~= "" then currentLoc = desc end
    end
    local places = DTCommon and DTCommon.PlacePresentation or nil
    local destID = policy and (policy.destinationSettlementID or policy.currentSettlementID or policy.homeSettlementID) or nil
    local destName = (destID and places and type(places.Resolve) == "function")
        and places.Resolve(destID) or nil
    if type(destName) == "string" and destName == "" then destName = nil end

    local rv = I.actorRendezvous()
    local actorID = tostring((policy and policy.actorID) or traderID)
    local canBid = false
    local startingBid = 0
    local currentHighestBid = 0
    local isOutbid = (reason == "busy_other_player")
    local nonBiddable = (reason == "hostile" or reason == "actor_unavailable"
        or reason == "already_en_route" or reason == "time_waster_cooldown"
        or reason == "fee_reneged_distrust")
    if not nonBiddable and rv and type(rv.ComputePersuasionFee) == "function" then
        local okCredit = true
        if type(rv.CanAcceptVerbalPromise) == "function" then
            okCredit = rv.CanAcceptVerbalPromise(actorID, pKey, now) == true
        end
        if okCredit then
            if isOutbid then
                local existing = type(rv.FindContractByTarget) == "function"
                    and rv.FindContractByTarget(actorID) or nil
                if type(existing) == "table" and existing.state == "en_route" then
                    currentHighestBid = math.max(
                        tonumber(existing.promisedFee) or 0,
                        tonumber(existing.minExpectedValue) or 0,
                        tonumber(existing.pendingOutbid and existing.pendingOutbid.bidAmount) or 0,
                        40
                    )
                    canBid = true
                end
            else
                canBid = true
            end
            if canBid then
                local scale = 1.0
                local gw = DTCommon and DTCommon.MarketSenseGateway or nil
                if gw and type(gw.GetPriceScaleFactor) == "function" then
                    local okS, s = pcall(gw.GetPriceScaleFactor)
                    if okS and tonumber(s) and tonumber(s) > 0 then scale = tonumber(s) end
                end
                local traitMult = 1.0
                local tradeTraits = rawget(DTCommon, "TradeTraits")
                if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" then
                    local tm = tradeTraits.GetCommerceModifiers(record and (record.traits or (record.ca and record.ca.traits)))
                    if type(tm) == "table" and tonumber(tm.sellPriceMult) then
                        traitMult = math.max(0.80, math.min(1.30, tonumber(tm.sellPriceMult)))
                    end
                end
                startingBid = rv.ComputePersuasionFee(dist, {
                    refusalReason = reason,
                    currentHighestBid = isOutbid and currentHighestBid or 0,
                    priceScale = scale,
                    traitMult = traitMult,
                })
            end
        end
    end
    local wantedSel, wantedLbl = nil, nil
    if canBid and not isOutbid then
        wantedSel, wantedLbl = resolveTraderWantedItem(record)
    end
    return {
        traderID = traderID,
        actorID = actorID,
        reason = reason,
        distance = math.floor(tonumber(dist) or 0),
        coords = type(curPos) == "table" and {
            x = tonumber(curPos.x), y = tonumber(curPos.y), z = tonumber(curPos.z) or 0,
        } or nil,
        currentLocation = currentLoc,
        destinationName = destName,
        canBid = canBid,
        isOutbid = isOutbid,
        startingBid = startingBid,
        currentHighestBid = currentHighestBid,
        wantedItemSelector = wantedSel,
        wantedItemLabel = wantedLbl,
        intelExpiresAtHours = now + (rv and tonumber(rv.INTEL_PIN_HOURS) or 5.0),
    }
end

function M.EvaluateRendezvousContext(traderID, position, spec)
    local I = getInternal()
    local RI = getRendezvousInternal()
    local service = I.Service
    local policyMod = I.Policy
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, providerID, policy = I.activeProvider(record)
    if not provider or type(provider.startMovement) ~= "function" then
        return nil, "provider_movement_unavailable"
    end
    local now = I.worldAge(spec.now)
    local destPos = {
        x = tonumber(position.x),
        y = tonumber(position.y),
        z = tonumber(position.z) or 0,
    }
    local curPos = type(provider.getPosition) == "function"
        and provider.getPosition(traderID, record, now) or nil
    if type(provider.getPosition) == "function"
        and (type(curPos) ~= "table"
            or tonumber(curPos.x) == nil
            or tonumber(curPos.y) == nil)
    then
        return nil, "trader_position_unavailable"
    end
    local dist = 0
    if type(curPos) == "table" and tonumber(curPos.x) and tonumber(curPos.y) then
        local spatial = PsychopatzCore and PsychopatzCore.SpatialRelation or nil
        if spatial and type(spatial.Between) == "function" then
            local relSp = spatial.Between({ x = tonumber(curPos.x), y = tonumber(curPos.y) }, destPos)
            dist = (relSp and tonumber(relSp.horizontalDistance)) or 0
        else
            local dx = destPos.x - tonumber(curPos.x)
            local dy = destPos.y - tonumber(curPos.y)
            dist = math.sqrt(dx * dx + dy * dy)
        end
    end
    local rel = nil
    if spec.player and policyMod and type(policyMod.QuerySocialProjection) == "function" then
        local okP, proj = pcall(policyMod.QuerySocialProjection, record, spec.player)
        if okP and type(proj) == "table" then rel = proj end
    elseif type(spec.relationship) == "table" then
        rel = spec.relationship
    end
    local rv = I.actorRendezvous()
    local pKey, pName = RI.playerIdentityInfo(spec.player)
    local actorID = tostring(policy.actorID or traderID)
    local enforceWillingness = RI.shouldEnforceWillingness(spec)
    if rv and type(rv.EvaluateSummon) == "function" and spec.force ~= true then
        local eval = rv.EvaluateSummon({
            actorID = actorID,
            playerKey = pKey,
            nowHours = now,
            distance = dist,
            relationship = rel,
            enforceWillingness = enforceWillingness,
            isEnRoute = policy.lifecycleState == "traveling"
                or tostring(record.s or "") == tostring(DTCommon.STATUS_AWAY or "AWAY"),
            hasTimeWasterRumor = RI.hasTimeWasterRumor(record),
            retired = tostring(record.s or "") == tostring(DTCommon.STATUS_RETIRED or "RETIRED"),
        })
        if eval and eval.accepted ~= true then
            local refReason = tostring(eval.reason or "summon_refused")
            local intel = resolveRefusalIntel(
                traderID, record, provider, policy, curPos, destPos, dist, refReason, rel, pKey, now
            )
            -- Reveal the live trader & group in Core Discovery (phase 2 = LOCATED)
            -- so their live dot and route polyline appear on the World Map.
            local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
            local disc = sw and sw.Discovery or nil
            local swReg = sw and type(sw.GetRuntimeRegistry) == "function"
                and sw.GetRuntimeRegistry() or nil
            if swReg and disc and type(disc.SetPhase) == "function"
                and actorID ~= "" and pKey and pKey ~= ""
            then
                pcall(disc.SetPhase, swReg, pKey, "actor", actorID, 2, "radio_rendezvous_intel", now)
                local swMove = require "DTCommon/DTCommon_SurvivorWorldGroupMovement"
                if type(swMove) == "table" and type(swMove.FindGroup) == "function" then
                    local grp = swMove.FindGroup(actorID)
                    if type(grp) == "table" and grp.id then
                        pcall(disc.SetPhase, swReg, pKey, "group", grp.id, 2, "radio_rendezvous_intel", now)
                    end
                end
            end
            return nil, refReason, intel
        end
    end
    local speed = tonumber(provider.DEFAULT_SPEED) or 60
    local etaHours = dist > 0 and (dist / math.max(1, speed)) or 0
    local rep = (rv and type(rv.GetReputation) == "function")
        and rv.GetReputation(actorID, pKey) or nil
    local Terms = DTCommon and DTCommon.RendezvousTerms or nil
    local bond = (type(rel) == "table" and tonumber(rel.bond or rel.approval)) or 0
    local terms = (Terms and type(Terms.Evaluate) == "function")
        and Terms.Evaluate(record, dist, {
            bond = bond,
            playerKey = pKey,
            timeWasterCount = rep and rep.timeWasterCount or 0,
        }) or nil
    local minQuota = (spec.quotedMinQuota ~= nil and tonumber(spec.quotedMinQuota))
        or (terms and tonumber(terms.minQuota))
        or RI.computeMinRendezvousValue(record, dist, rel, pKey)
    return {
        record = record,
        provider = provider,
        providerID = providerID,
        policy = policy,
        now = now,
        destPos = destPos,
        dist = dist,
        etaHours = math.floor(etaHours * 10 + 0.5) / 10,
        rel = rel,
        rv = rv,
        pKey = pKey,
        pName = pName,
        actorID = actorID,
        terms = terms,
        minQuota = math.max(0, math.floor(tonumber(minQuota) or 0)),
        timeWasterCount = rep and tonumber(rep.timeWasterCount) or 0,
    }
end

-- Grounded Cash-on-Arrival / Wanted-Item Persuasion & MP Highest-Bidder Dispatch.
function M.SubmitRendezvousBid(traderID, position, spec)
    local World = getWorld()
    local I = getInternal()
    local RI = getRendezvousInternal()
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, _, policy = I.activeProvider(record)
    if not provider then return nil, "provider_unavailable" end
    local rv = I.actorRendezvous()
    if not rv or type(rv.PlaceBid) ~= "function" then
        return nil, "rendezvous_bid_unavailable"
    end

    local now = I.worldAge(spec.now)
    local actorID = tostring(policy.actorID or traderID)
    local pKey, pName = RI.playerIdentityInfo(spec.player)
    local curPos = type(provider.getPosition) == "function"
        and provider.getPosition(traderID, record, now) or nil
    local remainingDist = nil
    local existing = type(rv.FindContractByTarget) == "function" and rv.FindContractByTarget(actorID) or nil
    if curPos and existing and type(existing.destination) == "table"
        and tonumber(curPos.x) and tonumber(existing.destination.x)
    then
        local dx = tonumber(existing.destination.x) - tonumber(curPos.x)
        local dy = tonumber(existing.destination.y) - tonumber(curPos.y)
        remainingDist = math.sqrt(dx * dx + dy * dy)
    end
    local detourDist = 0
    if curPos and type(position) == "table" and tonumber(curPos.x) and tonumber(position.x) then
        local dx = tonumber(position.x) - tonumber(curPos.x)
        local dy = tonumber(position.y) - tonumber(curPos.y)
        detourDist = math.sqrt(dx * dx + dy * dy)
    end

    local placed, statusOrErr, extra = rv.PlaceBid(actorID, {
        playerKey = pKey,
        playerName = pName,
        bidAmount = tonumber(spec.bidAmount) or 0,
        minAsk = tonumber(spec.minAsk) or 0,
        playerCash = spec.playerCash,
        promisedItemSelector = spec.promisedItemSelector,
        promisedItemLabel = spec.promisedItemLabel,
        destination = position,
        detourDistance = detourDist,
        remainingDistance = remainingDist,
        isMultiplayer = spec.isMultiplayer == true,
        ownerOnline = spec.ownerOnline ~= false,
        nowHours = now,
        nowSec = tonumber(spec.nowSec) or 0,
    })
    if not placed then
        return nil, statusOrErr, extra
    end

    if placed.status == "outbid_pending" then
        return placed, "outbid_pending"
    end
    if placed.status == "counter_won" then
        if type(policy.route) == "table" then
            policy.route.promisedFee = placed.bidAmount
            policy.route.originalPromisedFee = placed.bidAmount
            policy.route.feePaid = false
            I.savePolicy(record, policy)
        end
        return placed, "counter_won"
    end

    local routed, routeErr = World.RouteToPosition(traderID, position, {
        player = spec.player,
        playerKey = pKey,
        playerName = pName,
        now = now,
        force = true,
        preserveContract = placed.rerouted == true,
        promisedFee = placed.bidAmount,
        promisedItemSelector = placed.promisedItemSelector,
        promisedItemLabel = placed.promisedItemLabel,
    })
    if not routed then return nil, routeErr end
    routed.status = "accepted"
    routed.rerouted = placed.rerouted == true
    routed.previousOwnerKey = placed.previousOwnerKey
    return routed, "accepted"
end

function M.ResolvePendingRendezvousOutbid(traderID, nowSec, opts)
    local World = getWorld()
    local I = getInternal()
    if not I.authority() then return nil, "server_authority_required" end
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = I.policyFor(record)
    local rv = I.actorRendezvous()
    if not rv or type(rv.ResolvePendingOutbid) ~= "function" then return nil, "unavailable" end
    local contract, st = rv.ResolvePendingOutbid(policy.actorID or traderID, nowSec, opts)
    if not contract then return nil, st end
    if type(contract.destination) == "table" then
        World.RouteToPosition(traderID, contract.destination, {
            playerKey = contract.playerKey,
            playerName = contract.playerName,
            force = true,
            preserveContract = true,
            promisedFee = contract.promisedFee,
        })
    end
    return contract, "promoted"
end

-- Physical face-to-face settlement of a promised Cash-on-Arrival detour fee.
-- Deducts real Base.Money from the player's inventory into record.b on arrival.
function M.SettleRendezvousFee(traderID, player, opts)
    local World = getWorld()
    local I = getInternal()
    if not I.authority() then return false, "server_authority_required" end
    opts = type(opts) == "table" and opts or {}
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = I.policyFor(record)
    local actorID = tostring(policy.actorID or traderID)
    local rv = I.actorRendezvous()
    local now = I.worldAge(opts.now)

    if opts.reneged == true then
        if rv and type(rv.ResolveFeeReneged) == "function" then
            rv.ResolveFeeReneged(actorID, now)
        end
        return false, "fee_reneged"
    end

    local contract = rv and type(rv.FindContractByTarget) == "function" and rv.FindContractByTarget(actorID) or nil
    local fee = math.max(0, math.floor(tonumber(
        (contract and contract.promisedFee)
        or (policy.route and policy.route.promisedFee) or 0
    )))
    if fee > 0 and opts.skipPhysicalTransfer ~= true then
        local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
        local svcInt = service and service.Internal or nil
        if player and type(player.getInventory) == "function" and invMod and type(invMod.wrapPhysicalInventory) == "function"
            and svcInt and type(svcInt.currencyCount) == "function" and type(svcInt.removeCurrency) == "function"
        then
            local physical = invMod.wrapPhysicalInventory(player:getInventory(), { recursive = true, syncOnMutation = true })
            if not physical or svcInt.currencyCount(physical) < fee then
                if rv and type(rv.ResolveFeeReneged) == "function" then
                    rv.ResolveFeeReneged(actorID, now)
                end
                return false, "insufficient_cash_reneged", { required = fee }
            end
            local removed, remErr = svcInt.removeCurrency(physical, fee)
            if not removed then
                return false, remErr or "currency_transfer_failed"
            end
        end
        record.b = math.max(0, math.floor(tonumber(record.b) or 0) + fee)
    end
    if type(policy.route) == "table" then
        policy.route.feePaid = true
        policy.route.promisedFee = 0
        I.savePolicy(record, policy)
    end
    if rv and type(rv.SettlePromisedFee) == "function" then
        rv.SettlePromisedFee(actorID, now, { paidFee = fee })
    end
    if I.Storage and type(I.Storage.Touch) == "function" then
        I.Storage.Touch()
        if type(I.Storage.Transmit) == "function" then I.Storage.Transmit() end
    end
    World.MarkProjectionDirty()
    return true, "fee_settled", { paidFee = fee }
end

return M
