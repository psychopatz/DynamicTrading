-- Shared Core SurvivorWorld group traversal bridge for DynamicTrading providers.
-- Used by DTLive for canonical SurvivorWorld caravans adopted via PopulationRegistry
-- (CaravanEntry -> AdoptCanonicalCaravanGroup) so DTLive and DTAbstract share one
-- movement/position pipeline with zero split systems.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.SurvivorWorldGroupMovement = DTCommon.SurvivorWorldGroupMovement or {}

local Movement = DTCommon.SurvivorWorldGroupMovement

local function survivorWorldModule()
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and type(sw.GetRuntimeRegistry) == "function" then return sw end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorld")
    return (type(loaded) == "table") and loaded or sw
end

local function travelModule(opts)
    if type(opts) == "table" and opts.travel then return opts.travel end
    if PsychopatzCore and PsychopatzCore.Travel then return PsychopatzCore.Travel end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Travel/PC_Travel")
    return (type(loaded) == "table") and loaded or nil
end

local function actorRegistry(opts)
    if type(opts) == "table" and opts.actorRegistry then return opts.actorRegistry end
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_Actors")
        if type(loaded) == "table" then actors = loaded end
    end
    return actors and actors.DefaultRegistry or nil
end

local function markWorldDirty(runtime, reason)
    if type(runtime) == "table" and type(runtime.MarkDirty) == "function" then
        return runtime.MarkDirty(reason)
    end
    local sw = survivorWorldModule()
    if sw and sw.RuntimeStore and type(sw.RuntimeStore.MarkDirty) == "function" then
        return sw.RuntimeStore.MarkDirty(reason)
    end
    return true
end

local function worldAge(value, opts)
    if type(opts) == "table" and type(opts.worldAge) == "function" then
        return opts.worldAge(value)
    end
    value = tonumber(value)
    if value ~= nil then return math.max(0, value) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return sig.GetWorldAgeHours()
    end
    local time = getGameTime and getGameTime() or nil
    if time and type(time.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(time:getWorldAgeHours()) or 0)
    end
    return 0
end

local function actorIDFor(record)
    local ca = type(record) == "table" and record.ca or nil
    local id = (ca and ca.actorID) or (type(record) == "table" and (record.l or record.p)) or nil
    if id == nil then return nil end
    id = tostring(id)
    return id ~= "" and id or nil
end

function Movement.FindGroup(actorID, opts)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, "core_actor_missing" end

    local injectedRuntime = type(opts) == "table" and opts.runtime or nil
    if injectedRuntime and type(injectedRuntime.FindGroupForActor) == "function" then
        local world = type(injectedRuntime.GetRegistry) == "function"
            and injectedRuntime.GetRegistry() or nil
        if not world and type(injectedRuntime.Ensure) == "function" then
            world = injectedRuntime.Ensure({ actorRegistry = actorRegistry(opts) })
        end
        if not world then return nil, "survivor_world_unavailable" end
        local group, reason = injectedRuntime.FindGroupForActor(actorID)
        if not group then return nil, reason or "actor_group_not_found" end
        return group, nil, world, injectedRuntime
    end

    local sw = survivorWorldModule()
    local world = sw and type(sw.GetRuntimeRegistry) == "function"
        and sw.GetRuntimeRegistry() or nil
    if not world then return nil, "survivor_world_unavailable" end
    if type(world.ListGroups) == "function" then
        for _, group in ipairs(world:ListGroups() or {}) do
            if tostring(group.leaderActorID or "") == actorID then
                return group, nil, world, nil
            end
            for _, memberID in ipairs(group.memberActorIDs or {}) do
                if tostring(memberID) == actorID then
                    return group, nil, world, nil
                end
            end
        end
    end
    return nil, "actor_group_not_found"
end

function Movement.GetPosition(actorID, now, opts)
    local group, reason, world = Movement.FindGroup(actorID, opts)
    if not group then return nil, reason end
    local travel = travelModule(opts)
    local reg = actorRegistry(opts)
    local actor = reg and type(reg.Get) == "function" and reg:Get(actorID) or nil
    local at = worldAge(now, opts)
    if travel and travel.Registry then
        if type(travel.Registry.ProjectMemberPosition) == "function" then
            local pos = travel.Registry.ProjectMemberPosition(
                world, group.id, actorID, actor and actor.world or nil, at)
            if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
                return pos
            end
        end
        if type(travel.Registry.ProjectPosition) == "function" then
            local pos = travel.Registry.ProjectPosition(world, group.id, at)
            if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
                return pos
            end
        end
    end
    if type(group.location) == "table"
        and tonumber(group.location.x) ~= nil
        and tonumber(group.location.y) ~= nil
    then
        return {
            x = tonumber(group.location.x),
            y = tonumber(group.location.y),
            z = tonumber(group.location.z) or 0,
        }
    end
    return nil, "actor_position_unavailable"
end

function Movement.StartMovement(traderID, record, request, defaultSpeed, opts)
    local actorID = actorIDFor(record)
    if not actorID then return nil, "core_actor_missing" end
    local group, reason, world, runtime = Movement.FindGroup(actorID, opts)
    if not group then return nil, reason end
    local travel = travelModule(opts)
    if not travel or not travel.Registry or type(travel.Registry.Start) ~= "function" then
        return nil, "group_traversal_unavailable"
    end

    local destPos = request and request.destinationPosition or nil
    if not destPos and request and request.destination and request.destination.position then
        destPos = request.destination.position
    end
    if type(destPos) ~= "table"
        or tonumber(destPos.x) == nil
        or tonumber(destPos.y) == nil
    then
        local dir = (type(opts) == "table" and opts.directory)
            or (DTCommon and DTCommon.SettlementDirectory) or nil
        if dir and type(dir.ResolvePosition) == "function"
            and request and request.destinationSettlementID
        then
            destPos = dir.ResolvePosition(request.destinationSettlementID)
        end
    end
    if type(destPos) ~= "table"
        or tonumber(destPos.x) == nil
        or tonumber(destPos.y) == nil
    then
        return nil, "destination_position_not_found"
    end

    local now = worldAge(request and request.now, opts)
    local origin = (type(travel.Registry.ProjectPosition) == "function"
        and travel.Registry.ProjectPosition(world, group.id, now))
        or group.location
    local target = {
        id = (request and (request.destinationSettlementID or request.journeyID)) or "rendezvous",
        kind = (request and request.destinationKind) or "SETTLEMENT",
        x = tonumber(destPos.x),
        y = tonumber(destPos.y),
        z = tonumber(destPos.z) or 0,
    }
    local routeSpec = {
        journeyID = request and request.journeyID,
        ownerMod = "DynamicTrading",
        ownerRef = traderID,
        mode = "abstract",
        origin = origin,
        originAnchorID = group.location and group.location.id,
        destination = target,
        targetLocation = target,
        destinationAnchorID = request and request.destinationSettlementID,
        speed = tonumber(defaultSpeed) or 55,
        startAt = now,
    }
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and sw.RoutePlanner and type(sw.RoutePlanner.PlanRoute) == "function" and origin then
        local okPlan, plan = pcall(sw.RoutePlanner.PlanRoute, origin, target, {
            archetype = "TRADER",
            worldAgeHours = now,
        })
        if okPlan and type(plan) == "table" then
            routeSpec.route = plan
        end
    end

    local updated, startErr = travel.Registry.Start(world, group.id, routeSpec, now)
    if not updated then return nil, startErr or "movement_start_failed" end
    local dirty, dirtyReason = markWorldDirty(runtime, "dt_survivor_world_journey_started")
    if dirty == false then return nil, dirtyReason end
    return {
        status = updated.journey and updated.journey.state or "en_route",
        journeyID = updated.journey and updated.journey.journeyID or (request and request.journeyID),
        kind = target.kind,
        groupID = updated.id,
    }
end

function Movement.PollMovement(traderID, record, request, opts)
    local actorID = actorIDFor(record)
    if not actorID then return nil, "core_actor_missing" end
    local group, reason, world, runtime = Movement.FindGroup(actorID, opts)
    if not group then return nil, reason end
    local journey = group.journey
    if not journey then return { status = "idle", groupID = group.id } end

    local travel = travelModule(opts)
    local now = worldAge(request and request.now, opts)
    if travel and travel.Registry and type(travel.Registry.Advance) == "function"
        and (journey.state == "en_route" or journey.state == "planned" or journey.state == "waiting")
    then
        local advanced, advErr = travel.Registry.Advance(world, group.id, now)
        if not advanced then return nil, advErr end
        group = advanced
        journey = group.journey
        local dirty, dirtyReason = markWorldDirty(runtime, "dt_survivor_world_journey_advanced")
        if dirty == false then return nil, dirtyReason end
    end

    local ca = type(record) == "table" and record.ca or nil
    if journey and journey.state == "arrived" then
        local destSettlement = (ca and ca.destinationSettlementID)
            or (request and request.destinationSettlementID)
        local destKind = journey.destination and journey.destination.kind
            or (destSettlement and "SETTLEMENT" or "RENDEZVOUS")
        return {
            status = "arrived",
            journeyID = journey.journeyID,
            settlementID = destSettlement,
            kind = destKind,
            exchange = destSettlement ~= nil,
            groupID = group.id,
        }
    end
    return {
        status = journey and journey.state or "idle",
        journeyID = journey and journey.journeyID or (request and request.journeyID),
        groupID = group.id,
    }
end

function Movement.HaltRendezvous(traderID, record, pos, now, opts)
    local actorID = actorIDFor(record)
    if not actorID then return false, "core_actor_missing" end
    local group, _, world, runtime = Movement.FindGroup(actorID, opts)
    if not group then return false end
    local travel = travelModule(opts)
    local at = worldAge(now, opts)
    if group.journey then
        if travel and travel.Registry and type(travel.Registry.Advance) == "function"
            and (group.journey.state == "en_route" or group.journey.state == "planned")
        then
            pcall(travel.Registry.Advance, world, group.id, at)
            group = Movement.FindGroup(actorID, opts) or group
        end
        if group.journey then
            if travel and travel.Registry and type(travel.Registry.Cancel) == "function" then
                pcall(travel.Registry.Cancel, world, group.id, "rendezvous_intercepted", at)
                group = Movement.FindGroup(actorID, opts) or group
            else
                group.journey = nil
            end
        end
    end
    if type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
        group.location = {
            id = (group.location and group.location.id) or ("intercept:" .. tostring(traderID or group.id)),
            kind = "RENDEZVOUS",
            x = tonumber(pos.x),
            y = tonumber(pos.y),
            z = tonumber(pos.z) or 0,
        }
    end
    group.targetLocation = nil
    if type(world.UpsertGroup) == "function" then
        pcall(world.UpsertGroup, world, group)
    end
    markWorldDirty(runtime, "dt_survivor_world_rendezvous_halted")
    return true
end

function Movement.ReleaseRendezvous(record, outcomeKind, opts)
    local actorID = actorIDFor(record)
    if not actorID then return false end
    local group, _, world, runtime = Movement.FindGroup(actorID, opts)
    if not group then return false end
    local travel = travelModule(opts)
    if group.journey
        and group.journey.state ~= "arrived"
        and group.journey.state ~= "cancelled"
    then
        if travel and travel.Registry and type(travel.Registry.Cancel) == "function" then
            pcall(travel.Registry.Cancel, world, group.id, "rendezvous_" .. tostring(outcomeKind or "released"), worldAge(nil, opts))
        else
            group.journey = nil
        end
        group.targetLocation = nil
        if type(world.UpsertGroup) == "function" then
            pcall(world.UpsertGroup, world, group)
        end
        markWorldDirty(runtime, "dt_survivor_world_rendezvous_released")
    end
    return true
end

return Movement
