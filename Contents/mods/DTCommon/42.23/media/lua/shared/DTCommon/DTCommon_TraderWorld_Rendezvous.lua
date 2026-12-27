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

function World.MarkRendezvousArrived(traderID, now, opts)
    if not I.authority() then return nil, "server_authority_required" end
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = I.policyFor(record)
    now = I.worldAge(now)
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
    I.savePolicy(record, policy)
    World.MarkProjectionDirty()
    local rv = I.actorRendezvous()
    if rv and type(rv.MarkArrived) == "function" then
        rv.MarkArrived(policy.actorID or traderID, now, opts)
    end
    World.EmitJourneyEvent("arrived_rendezvous", {
        traderID = traderID,
        journeyID = policy.journeyID,
        waiting = true,
    })
    return true, "rendezvous_waiting"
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
            return nil, tostring(eval.reason or "summon_refused")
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
    local ctx, reason = evaluateRendezvousContext(traderID, position, spec)
    if not ctx then return nil, reason end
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
    local pKey = ctx.pKey
    local pName = ctx.pName
    local actorID = ctx.actorID
    local minQuota = ctx.minQuota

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
    }
    I.savePolicy(record, policy)
    if rv and type(rv.StartContract) == "function" then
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
    }
end

return World
