-- Single authoritative cadence for DynamicTrading roaming trader-world
-- decisions. Providers may maintain their own body/group mechanics, but do not
-- own a second commercial lifecycle tick.

DTCommon = DTCommon or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"
local World = DTCommon.TraderWorld
    or require "DTCommon/DTCommon_TraderWorld"

local Runtime = DTCommon.TraderWorldRuntime or {}
DTCommon.TraderWorldRuntime = Runtime

Runtime.NextTickAt = Runtime.NextTickAt or nil
Runtime.NextActiveTickAt = Runtime.NextActiveTickAt or nil
Runtime.NextDepartureTickAt = Runtime.NextDepartureTickAt or nil
Runtime.ACTIVE_JOURNEY_INTERVAL_HOURS = 0.02
Runtime.DEPARTURE_CADENCE_INTERVAL_HOURS = 0.05
Runtime.LastSummary = Runtime.LastSummary or nil

local function worldAge()
    local time = getGameTime and getGameTime() or nil
    if time and type(time.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(time:getWorldAgeHours()) or 0)
    end
    return 0
end

Runtime.INITIAL_ABSTRACT_CARAVAN_BUDGET = 3

function Runtime.Tick(force, now, options)
    now = tonumber(now) or worldAge()
    if force ~= true and Runtime.NextTickAt
        and now < Runtime.NextTickAt
    then
        return Runtime.LastSummary or {
            managed = 0,
            spawned = 0,
            skipped = "not_due",
        }
    end
    Runtime.NextTickAt = now + math.max(
        0.1, tonumber(World.INTERVAL_HOURS) or 1)
    Runtime.LastSummary = World.Tick(force, now, options)
    local adv = rawget(DTCommon, "TraderAdvertiser")
        or PC_Util.optionalRequire("DTCommon/DTCommon_TraderAdvertiser")
    if adv and type(adv.Tick) == "function" then
        pcall(adv.Tick, now)
    end
    return Runtime.LastSummary
end

function Runtime.PublishProjectionIfDirty(force)
    local dirty = World.ProjectionDirty == true
    local coreSync = PsychopatzCore and PsychopatzCore.ActorProjectionSync
        or nil
    local coreDirty = coreSync
        and type(coreSync.IsDirty) == "function"
        and coreSync.IsDirty() == true
    if force ~= true and not dirty and not coreDirty then
        return false, "not_dirty"
    end

    local projection = PsychopatzCore
        and PsychopatzCore.SurvivorWorldProjectionServer or nil
    if not projection or type(projection.Publish) ~= "function" then
        return false, "projection_server_unavailable"
    end

    if dirty and type(World.ConsumeProjectionDirty) == "function" then
        World.ConsumeProjectionDirty()
    end
    projection.Publish()
    if coreDirty and type(coreSync.ConsumeDirty) == "function" then
        coreSync.ConsumeDirty()
    end
    return true
end

local function allowsServerCode()
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if role and type(role.HasServerAuthority) == "function" then
        return role.HasServerAuthority() == true
    end
    if role and type(role.AllowsServerCode) == "function" then
        return role.AllowsServerCode() == true
    end
    return true
end

local function onSimulationReady()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasServerAuthority) == "function"
        and not role.HasServerAuthority()
    then
        return
    end
    local now = worldAge()
    -- Seed 3 abstract caravans immediately on world boot (< 15 ms, zero live
    -- body freeze) so Radio OS has live signals right away while trickling up
    -- to MaxRoamingTraders on subsequent hourly ticks.
    Runtime.Tick(true, now, { spawnBudget = Runtime.INITIAL_ABSTRACT_CARAVAN_BUDGET })
    Runtime.PublishProjectionIfDirty(true)
end

-- Smoothly advance already-traveling traders (e.g., player-summoned
-- rendezvous caravans) without waiting a full in-game hour between moves.
function Runtime.AdvanceActiveJourneys(now)
    now = tonumber(now) or worldAge()
    if Runtime.NextActiveTickAt and now < Runtime.NextActiveTickAt then
        return 0
    end
    Runtime.NextActiveTickAt = now + Runtime.ACTIVE_JOURNEY_INTERVAL_HOURS
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function"
        or type(World.AdvanceTrader) ~= "function"
    then
        return 0
    end
    local advanced = 0
    service.ForEach(function(traderID, record)
        local ca = type(record) == "table" and record.ca or nil
        if ca and (ca.lifecycleState == "traveling" or ca.journeyState == "en_route") then
            local status = World.AdvanceTrader(traderID, now)
            if status == "en_route" or status == "arrived" then
                advanced = advanced + 1
                if type(World.MarkProjectionDirty) == "function" then
                    World.MarkProjectionDirty()
                end
            end
        end
    end)
    return advanced
end

-- Evaluate unified ActorDeparture stage transitions (winding_down -> packing_up
-- -> rolling_out + summoned rendezvous departing-soon radio call) for parked/waiting
-- traders on a lightweight 0.05h (~3 in-game min) cadence inside the existing TickBus loop.
function Runtime.EvaluateDepartureCadence(now)
    now = tonumber(now) or worldAge()
    if Runtime.NextDepartureTickAt and now < Runtime.NextDepartureTickAt then
        return 0
    end
    Runtime.NextDepartureTickAt = now + Runtime.DEPARTURE_CADENCE_INTERVAL_HOURS
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    local service = DTCommon and DTCommon.TraderService or nil
    if not dep or type(dep.TickActor) ~= "function"
        or not service or type(service.ForEach) ~= "function"
    then
        return 0
    end
    local ticked = 0
    service.ForEach(function(traderID, record)
        local ca = type(record) == "table" and record.ca or nil
        if ca and ca.worldRole ~= "resident"
            and (ca.lifecycleState == "waiting" or ca.lifecycleState == "cooldown")
        then
            dep.TickActor(ca.actorID or traderID, { traderID = traderID }, now)
            ticked = ticked + 1
        end
    end)
    return ticked
end

local function onTick()
    local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if role and type(role.HasServerAuthority) == "function"
        and not role.HasServerAuthority()
    then
        return
    end
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and readiness._hooksInstalled == true
        and type(readiness.IsSimulationActive) == "function"
        and not readiness.IsSimulationActive()
    then
        return
    end
    local now = worldAge()
    Runtime.Tick(false, now)
    Runtime.AdvanceActiveJourneys(now)
    Runtime.EvaluateDepartureCadence(now)
    Runtime.PublishProjectionIfDirty(false)
end

if allowsServerCode() then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function"
        and not Runtime.StartHookRegistered
    then
        Runtime.StartHookRegistered = true
        readiness.OnSimulationReady("dtcommon.trader_world_runtime", onSimulationReady, 70)
    elseif Events and Events.OnGameStart
        and type(Events.OnGameStart.Add) == "function"
        and not Runtime.StartHookRegistered
    then
        Runtime.StartHookRegistered = true
        Events.OnGameStart.Add(onSimulationReady)
    end

    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function"
        and not Runtime.TickHookRegistered
    then
        Runtime.TickHookRegistered = true
        tickBus.Subscribe("dtcommon.trader_world_runtime", onTick, { priority = 150 })
    end
end

return Runtime
