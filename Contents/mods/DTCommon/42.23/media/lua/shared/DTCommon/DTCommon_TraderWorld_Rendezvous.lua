-- Player rendezvous routing, willingness checks, and Core outcome subscription
-- for DTCommon.TraderWorld. Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
DTCommon.TraderWorld = DTCommon.TraderWorld or {}
local World = DTCommon.TraderWorld
local I = World.Internal or {}

local function hasTimeWasterRumor(record)
    local ca = type(record) == "table" and type(record.ca) == "table" and record.ca or nil
    local rumors = ca and type(ca.knownRumors) == "table" and ca.knownRumors or nil
    if rumors then
        for i = 1, #rumors do
            if type(rumors[i]) == "table" and tostring(rumors[i].event or "") == "dt.player.time_waster" then
                return true
            end
        end
    end
    local gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if gossip and type(gossip.GetRecent) == "function" then
        local recent = gossip.GetRecent({ event = "dt.player.time_waster", limit = 4 })
        if type(recent) == "table" and #recent > 0 then
            return true
        end
    end
    return false
end

local function playerIdentityInfo(player)
    local policyMod = I.Policy
    local pKey = "player:local"
    local pName = nil
    if player then
        if policyMod and type(policyMod.PlayerKeys) == "function" then
            local keys = policyMod.PlayerKeys(player)
            if type(keys) == "table" and keys[1] then pKey = tostring(keys[1]) end
        end
        if type(player.getDisplayName) == "function" then
            local ok, v = pcall(player.getDisplayName, player)
            if ok and v and tostring(v) ~= "" then pName = tostring(v) end
        end
        if not pName and type(player.getUsername) == "function" then
            local ok, v = pcall(player.getUsername, player)
            if ok and v and tostring(v) ~= "" then pName = tostring(v) end
        end
    end
    return pKey, pName
end

local function computeMinRendezvousValue(record, dist, rel, pKey)
    local Terms = DTCommon and DTCommon.RendezvousTerms or nil
    local bond = (type(rel) == "table" and tonumber(rel.bond or rel.approval)) or 0
    if Terms and type(Terms.ComputeMinQuota) == "function" then
        return Terms.ComputeMinQuota(record, dist, {
            bond = bond,
            playerKey = pKey,
        })
    end
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rv and type(rv.ComputeMinQuota) == "function" then
        return rv.ComputeMinQuota(dist, { bond = bond })
    end
    local scale = 1.0
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw and type(gw.GetPriceScaleFactor) == "function" then
        local ok, s = pcall(gw.GetPriceScaleFactor)
        if ok and tonumber(s) and tonumber(s) > 0 then scale = tonumber(s) end
    end
    local base = math.max(30, math.floor(20 + math.sqrt(math.max(0, tonumber(dist) or 0) / 50) * 10))
    return math.max(20, math.floor((base * scale) / 5 + 0.5) * 5)
end

World.RENDEZVOUS_APPROACH_CALL_RADIUS = 180

local function dispatchRendezvousRadioCall(callType, traderID, record, policy, contract, curPos, extraMeta)
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if not incoming then
        local okInc, loaded = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioIncomingCall")
        if okInc and type(loaded) == "table" then incoming = loaded end
    end
    if not incoming or type(incoming.DispatchToPlayer) ~= "function" then return false end
    local actorID = tostring((policy and policy.actorID) or (contract and contract.actorID) or traderID)
    local pKey = (contract and contract.playerKey)
        or (policy and policy.route and policy.route.playerKey)
        or "player:local"
    local journeyID = tostring((contract and contract.contractID) or (policy and policy.journeyID) or traderID)
    local freqKhz = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
        and DTCommon.RadioOS.GetFrequencyKhz(traderID) or 0
    local route = type(policy) == "table" and type(policy.route) == "table" and policy.route or {}
    local meta = {
        traderID = tostring(traderID),
        minQuota = math.max(0, math.floor(tonumber((contract and contract.minExpectedValue) or route.minQuota or 0))),
        promisedFee = math.max(0, math.floor(tonumber((contract and contract.promisedFee) or route.promisedFee or 0))),
    }
    if type(extraMeta) == "table" then
        for k, v in pairs(extraMeta) do meta[k] = v end
    end
    local subtitle = callType == "dt.rendezvous_arrived" and "AT RENDEZVOUS"
        or (meta.distance and string.format("~%dm OUT", math.floor(tonumber(meta.distance) + 0.5)) or "APPROACHING")
    local ok = incoming.DispatchToPlayer(pKey, {
        callType = callType,
        dedupeKey = tostring(callType) .. ":" .. journeyID,
        actorID = actorID,
        targetID = tostring(traderID),
        callerLabel = "Unknown Trader",
        subtitle = subtitle,
        freqKhz = tonumber(freqKhz) or 0,
        callerPos = type(curPos) == "table" and curPos or (type(route.destination) == "table" and route.destination or nil),
        meta = meta,
    })
    return ok == true
end

function World.CheckRendezvousApproachCall(traderID, record, policy, provider, now)
    if not I.authority() or type(policy) ~= "table" then return false end
    local route = type(policy.route) == "table" and policy.route or nil
    if not route or route.active ~= true or route.waiting == true then return false end
    if tostring(route.kind or policy.journeyKind or "") ~= "rendezvous" then return false end
    if route.approachNotified == true then return false end
    local dest = type(route.destination) == "table" and route.destination or nil
    if not dest or tonumber(dest.x) == nil or tonumber(dest.y) == nil then return false end

    local rv = I.actorRendezvous()
    local actorID = tostring(policy.actorID or traderID)
    local contract = rv and type(rv.FindContractByTarget) == "function" and rv.FindContractByTarget(actorID) or nil
    if contract and contract.approachNotified == true then
        route.approachNotified = true
        return false
    end

    local curPos = (provider and type(provider.getPosition) == "function")
        and provider.getPosition(traderID, record, now) or nil
    if type(curPos) ~= "table" or tonumber(curPos.x) == nil or tonumber(curPos.y) == nil then
        return false
    end
    local dx = tonumber(dest.x) - tonumber(curPos.x)
    local dy = tonumber(dest.y) - tonumber(curPos.y)
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist > World.RENDEZVOUS_APPROACH_CALL_RADIUS or dist <= 20 then
        return false
    end

    route.approachNotified = true
    if contract then contract.approachNotified = true end
    I.savePolicy(record, policy)
    return dispatchRendezvousRadioCall("dt.rendezvous_approaching", traderID, record, policy, contract, curPos, {
        distance = math.floor(dist + 0.5),
    })
end

function World.MarkRendezvousArrived(traderID, now, opts)
    if not I.authority() then return nil, "server_authority_required" end
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = I.policyFor(record)
    now = I.worldAge(now)
    opts = type(opts) == "table" and opts or {}
    policy.lifecycleState = "waiting"
    policy.journeyState = "waiting"
    policy.journeyKind = "rendezvous"
    if type(policy.route) ~= "table" then
        policy.route = {
            active = true,
            kind = "rendezvous",
            journeyID = policy.journeyID,
        }
    end
    policy.route.active = true
    policy.route.waiting = true
    policy.route.arrivedAt = now

    local rv = I.actorRendezvous()
    local contract, _, interceptInfo
    if rv and type(rv.MarkArrived) == "function" then
        contract, _, interceptInfo = rv.MarkArrived(policy.actorID or traderID, now, opts)
    end
    if type(interceptInfo) == "table" and interceptInfo.qualified == true then
        policy.route.intercepted = true
        policy.route.distanceSaved = interceptInfo.savedDistance
        policy.route.originalMinQuota = interceptInfo.originalQuota
        policy.route.minQuota = interceptInfo.newQuota
        policy.route.quotaReduced = interceptInfo.reduced == true
        if type(opts.interceptPos) == "table"
            and tonumber(opts.interceptPos.x) ~= nil
            and tonumber(opts.interceptPos.y) ~= nil
        then
            policy.route.destination = {
                x = tonumber(opts.interceptPos.x),
                y = tonumber(opts.interceptPos.y),
                z = tonumber(opts.interceptPos.z) or 0,
            }
        end
    elseif contract and contract.minExpectedValue ~= nil then
        policy.route.minQuota = math.max(0, math.floor(tonumber(contract.minExpectedValue) or 0))
    end

    I.savePolicy(record, policy)
    World.MarkProjectionDirty()
    World.EmitJourneyEvent("arrived_rendezvous", {
        traderID = traderID,
        journeyID = policy.journeyID,
        waiting = true,
        intercepted = policy.route.intercepted == true,
        distanceSaved = policy.route.distanceSaved or 0,
    })
    -- Ring the player's radio on arrival (skip if already intercepted face-to-face on the road)
    if opts.intercepted ~= true and opts.met ~= true and policy.route.arrivalNotified ~= true
        and not (contract and contract.arrivalNotified == true)
    then
        policy.route.arrivalNotified = true
        if contract then contract.arrivalNotified = true end
        I.savePolicy(record, policy)
        dispatchRendezvousRadioCall("dt.rendezvous_arrived", traderID, record, policy, contract,
            policy.route.destination, { arrived = true })
    end
    return true, policy.route.intercepted == true and "rendezvous_intercepted" or "rendezvous_waiting", interceptInfo
end

-- Unified mid-route rendezvous interception (shared by DTAbstract and DTLive).
-- Triggered ONLY when the summoning player explicitly initiates face-to-face
-- talk with an en-route summoned caravan. Halts the old journey cleanly at the
-- current road position (zero ghost backtracking) and applies anti-cheese
-- proportional quota relief when significant distance was saved.
function World.InterceptRendezvous(traderID, player, opts)
    if not I.authority() then return false, "server_authority_required" end
    opts = type(opts) == "table" and opts or {}
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = I.policyFor(record)
    local route = type(policy) == "table" and policy.route or nil
    if type(route) ~= "table"
        or tostring(route.kind or policy.journeyKind or "") ~= "rendezvous"
        or route.active ~= true
        or route.waiting == true
    then
        return false, "not_en_route_rendezvous"
    end

    local actorID = tostring(policy.actorID or traderID)
    local rv = I.actorRendezvous()
    local pKey = playerIdentityInfo(player)
    if rv and type(rv.IsSummoner) == "function"
        and rv.FindContractByTarget and rv.FindContractByTarget(actorID) ~= nil
        and not rv.IsSummoner(actorID, pKey)
    then
        return false, "not_summoner"
    end

    local now = I.worldAge(opts.now)
    local provider = I.activeProvider(record)
    local curPos = opts.position
    if not curPos and provider and type(provider.getPosition) == "function" then
        local okPos, pos = pcall(provider.getPosition, traderID, record, now)
        if okPos and type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
            curPos = { x = tonumber(pos.x), y = tonumber(pos.y), z = tonumber(pos.z) or 0 }
        end
    end
    if not curPos and player and type(player.getX) == "function" and type(player.getY) == "function" then
        curPos = {
            x = tonumber(player:getX()) or 0,
            y = tonumber(player:getY()) or 0,
            z = type(player.getZ) == "function" and (tonumber(player:getZ()) or 0) or 0,
        }
    end

    local remainingDist = 0
    local dest = type(route.destination) == "table" and route.destination or nil
    if curPos and dest and tonumber(dest.x) ~= nil and tonumber(dest.y) ~= nil then
        local dx = tonumber(dest.x) - tonumber(curPos.x)
        local dy = tonumber(dest.y) - tonumber(curPos.y)
        remainingDist = math.sqrt(dx * dx + dy * dy)
    end

    -- Halt the provider's active journey right at the road spot so closing chat
    -- never resumes marching toward the player's original empty base.
    if provider and type(provider.haltRendezvousHere) == "function" then
        pcall(provider.haltRendezvousHere, traderID, record, curPos, now)
    end

    local ok, status, interceptInfo = World.MarkRendezvousArrived(traderID, now, {
        met = true,
        intercepted = true,
        interceptPos = curPos,
        remainingDistance = remainingDist,
    })
    local rt = DTCommon and DTCommon.TraderWorldRuntime or nil
    if rt and type(rt.PublishProjectionIfDirty) == "function" then
        pcall(rt.PublishProjectionIfDirty, true)
    end
    return ok == true, status, interceptInfo
end

function World.CancelRendezvous(traderID, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = I.policyFor(record)
    local now = I.worldAge(spec.now)
    local rv = I.actorRendezvous()
    local status = "cancelled_polite"
    if rv and type(rv.CancelContract) == "function" then
        local _, cancelStatus = rv.CancelContract(policy.actorID or traderID, now, spec)
        if cancelStatus then status = cancelStatus end
    end
    policy.lifecycleState = "idle"
    policy.journeyState = "cancelled"
    policy.journeyKind = nil
    policy.route = nil
    policy.destinationSettlementID = nil
    I.savePolicy(record, policy)
    local prov = I.activeProvider(record)
    if prov and type(prov.releaseRendezvous) == "function" then
        pcall(prov.releaseRendezvous, traderID, record, status)
    end
    World.MarkProjectionDirty()
    World.EmitJourneyEvent("cancelled_rendezvous", {
        traderID = traderID,
        status = status,
    })
    return { traderID = traderID, status = status }, status
end

local function shouldEnforceWillingness(spec)
    if type(spec) == "table" and type(spec.enforceWillingness) == "boolean" then
        return spec.enforceWillingness
    end
    local cfg = DTCommon and DTCommon.Config or nil
    if cfg and type(cfg.ShouldEnforceRendezvousWillingness) == "function" then
        return cfg.ShouldEnforceRendezvousWillingness() == true
    end
    return true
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
    local Callout = PsychopatzCore and PsychopatzCore.LocationCallout or nil
    if not Callout then
        local okC, loaded = pcall(require, "PsychopatzCore/Spatial/PsychopatzLocationCallout")
        if okC and type(loaded) == "table" then Callout = loaded end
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

local function evaluateRendezvousContext(traderID, position, spec)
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
    local pKey, pName = playerIdentityInfo(spec.player)
    local actorID = tostring(policy.actorID or traderID)
    local enforceWillingness = shouldEnforceWillingness(spec)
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
            hasTimeWasterRumor = hasTimeWasterRumor(record),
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
                local okSW, swMove = pcall(require, "DTCommon/DTCommon_SurvivorWorldGroupMovement")
                if okSW and type(swMove) == "table" and type(swMove.FindGroup) == "function" then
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
        or computeMinRendezvousValue(record, dist, rel, pKey)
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

function World.QuoteRouteToPosition(traderID, position, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    if type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return nil, "destination_position_required"
    end
    local ctx, reason, intel = evaluateRendezvousContext(traderID, position, spec)
    if not ctx then return nil, reason, intel end
    local terms = ctx.terms or {}
    return {
        traderID = traderID,
        accepted = true,
        distance = math.floor(ctx.dist + 0.5),
        etaHours = ctx.etaHours,
        minQuota = ctx.minQuota,
        isFriend = terms.isFriend == true or ctx.minQuota <= 0,
        personality = terms.personality or "pragmatic",
        timeWasterCount = ctx.timeWasterCount or 0,
        isNight = terms.isNight == true,
        isStorm = terms.isStorm == true,
    }
end

function World.RouteToPosition(traderID, position, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    if type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return nil, "destination_position_required"
    end
    local ctx, evalReason = evaluateRendezvousContext(traderID, position, spec)
    if not ctx then return nil, evalReason end

    local record = ctx.record
    local provider = ctx.provider
    local providerID = ctx.providerID
    local policy = ctx.policy
    local now = ctx.now
    local destPos = ctx.destPos
    local dist = ctx.dist
    local rv = ctx.rv
    local pKey = spec.playerKey or ctx.pKey
    local pName = spec.playerName or ctx.pName
    local actorID = ctx.actorID
    local promisedFee = math.max(0, math.floor(tonumber(spec.promisedFee) or 0))
    local promisedItemSel = spec.promisedItemSelector and tostring(spec.promisedItemSelector) or nil
    local promisedItemLbl = spec.promisedItemLabel and tostring(spec.promisedItemLabel) or nil
    local minQuota = (promisedFee > 0 or promisedItemSel ~= nil) and 0 or ctx.minQuota

    local journeyID = spec.journeyID
        or ("rendezvous:" .. tostring(traderID) .. ":" .. tostring(math.floor(now * 100)))

    local ok, moved, reason = pcall(provider.startMovement, traderID, record, {
        now = now,
        journeyID = journeyID,
        destinationPosition = destPos,
        destinationKind = spec.destinationKind or "RENDEZVOUS",
        destinationLabel = spec.destinationLabel or "Player Rendezvous",
    })
    if not ok then return nil, tostring(moved) end
    if not moved then return nil, reason or "movement_start_failed" end

    policy.provider = policy.provider or providerID
    policy.worldManaged = true
    local alreadyWaiting = type(moved) == "table" and tostring(moved.status or "") == "waiting"
    policy.lifecycleState = alreadyWaiting and "waiting" or "traveling"
    policy.journeyID = type(moved) == "table" and moved.journeyID or journeyID
    policy.journeyKind = "rendezvous"
    policy.journeyState = type(moved) == "table" and moved.status or "en_route"
    policy.destinationSettlementID = nil
    policy.cooldownUntil = 0
    local etaHours = alreadyWaiting and 0 or ctx.etaHours
    policy.route = {
        active = true,
        waiting = alreadyWaiting,
        kind = "rendezvous",
        journeyID = policy.journeyID,
        destination = destPos,
        etaHours = etaHours,
        minQuota = minQuota,
        promisedFee = promisedFee,
        originalPromisedFee = promisedFee,
        promisedItemSelector = promisedItemSel,
        promisedItemLabel = promisedItemLbl,
        feePaid = (promisedFee <= 0 and promisedItemSel == nil),
    }
    I.savePolicy(record, policy)
    if rv and type(rv.StartContract) == "function" and spec.preserveContract ~= true then
        rv.StartContract({
            contractID = policy.journeyID,
            actorID = actorID,
            targetID = traderID,
            playerKey = pKey,
            playerName = pName,
            domain = "dynamic_trading",
            destination = destPos,
            detourDistance = dist,
            nowHours = now,
            minExpectedValue = minQuota,
            promisedFee = promisedFee,
            promisedItemSelector = promisedItemSel,
            promisedItemLabel = promisedItemLbl,
            force = spec.force == true,
        })
        if alreadyWaiting and type(rv.MarkArrived) == "function" then
            rv.MarkArrived(actorID, now)
        end
    end
    World.MarkProjectionDirty()
    World.EmitJourneyEvent("departed", {
        traderID = traderID,
        provider = providerID,
        journeyID = policy.journeyID,
        journeyKind = "rendezvous",
        destination = destPos,
    })

    return {
        traderID = traderID,
        journeyID = policy.journeyID,
        status = policy.journeyState,
        distance = math.floor(dist + 0.5),
        etaHours = policy.route.etaHours,
        minQuota = minQuota,
        promisedFee = promisedFee,
        promisedItemLabel = promisedItemLbl,
    }
end

-- Grounded Cash-on-Arrival / Wanted-Item Persuasion & MP Highest-Bidder Dispatch.
function World.SubmitRendezvousBid(traderID, position, spec)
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
    local pKey, pName = playerIdentityInfo(spec.player)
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

function World.ResolvePendingRendezvousOutbid(traderID, nowSec, opts)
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
function World.SettleRendezvousFee(traderID, player, opts)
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

return World
