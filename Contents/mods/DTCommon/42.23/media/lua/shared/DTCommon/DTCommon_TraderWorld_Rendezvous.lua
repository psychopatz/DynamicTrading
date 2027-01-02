-- Player rendezvous routing, willingness checks, and Core outcome subscription
-- for DTCommon.TraderWorld. Kahlua2-safe Lua 5.1.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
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

World.RendezvousInternal = {
    hasTimeWasterRumor = hasTimeWasterRumor,
    playerIdentityInfo = playerIdentityInfo,
    computeMinRendezvousValue = computeMinRendezvousValue,
    shouldEnforceWillingness = shouldEnforceWillingness,
}

local Bidding = require "DTCommon/DTCommon_TraderWorld_Rendezvous_Bidding"

World.RENDEZVOUS_APPROACH_CALL_RADIUS = 180

local function dispatchRendezvousRadioCall(callType, traderID, record, policy, contract, curPos, extraMeta)
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if not incoming then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/Radio/PC_RadioIncomingCall")
        if type(loaded) == "table" then incoming = loaded end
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
        reservedItems = (contract and contract.reservedItems) or route.reservedItems,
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
    if type(contract) == "table" and type(contract.reservedItems) == "table" and #contract.reservedItems > 0 then
        policy.route.reservedItems = contract.reservedItems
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
    if type(record.ca) == "table" then record.ca.pendingReservedItems = nil end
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

function World.QuoteRouteToPosition(traderID, position, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    if type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return nil, "destination_position_required"
    end
    local ctx, reason, intel = Bidding.EvaluateRendezvousContext(traderID, position, spec)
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
    local ctx, evalReason = Bidding.EvaluateRendezvousContext(traderID, position, spec)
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
    local heldItems = type(spec.reservedItems) == "table" and #spec.reservedItems > 0 and spec.reservedItems or nil
    if not heldItems and type(record.ca) == "table" and type(record.ca.pendingReservedItems) == "table" then
        local pend = record.ca.pendingReservedItems
        if type(pend.items) == "table" and #pend.items > 0
            and (pend.playerKey == nil or pend.playerKey == pKey or pend.playerKey == "player:local")
        then
            heldItems = pend.items
        end
        record.ca.pendingReservedItems = nil
    end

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
        reservedItems = heldItems,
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
            reservedItems = heldItems,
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

World.SubmitRendezvousBid = Bidding.SubmitRendezvousBid
World.ResolvePendingRendezvousOutbid = Bidding.ResolvePendingRendezvousOutbid
World.SettleRendezvousFee = Bidding.SettleRendezvousFee

return World
