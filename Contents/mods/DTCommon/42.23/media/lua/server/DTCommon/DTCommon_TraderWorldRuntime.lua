-- Owner: DTCommon.TraderWorldRuntime
-- Responsibility: Coarse-cadence authoritative trader-world ticks, journey progression, departure cadence, and dirty projection publishing.
-- Public API: Tick, AdvanceActiveJourneys, EvaluateDepartureCadence, PublishProjectionIfDirty

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and type(PsychopatzCore.RuntimeRole.AllowsServerCode) == "function"
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

DTCommon = DTCommon or {}
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole) or require "PsychopatzCore/Runtime/PC_RuntimeRole"
local World = DTCommon.TraderWorld or require "DTCommon/DTCommon_TraderWorld"

local Runtime = DTCommon.TraderWorldRuntime or {}
DTCommon.TraderWorldRuntime = Runtime

Runtime.NextTickAt = Runtime.NextTickAt or nil
Runtime.NextActiveTickAt = Runtime.NextActiveTickAt or nil
Runtime.NextDepartureTickAt = Runtime.NextDepartureTickAt or nil
Runtime.TICK_INTERVAL_MS = 500
Runtime.ACTIVE_JOURNEY_INTERVAL_HOURS = 0.02
Runtime.DEPARTURE_CADENCE_INTERVAL_HOURS = 0.05
Runtime.LastSummary = Runtime.LastSummary or nil
Runtime.INITIAL_ABSTRACT_CARAVAN_BUDGET = 3

local _journeyNow, _journeyAdvanced, _journeyCandidates, _lastJourneyEmptyRev = 0, 0, 0, nil
local _departureNow, _departureTicked, _departureService, _lastDepartureEmptyRev = 0, 0, nil, nil
local _departureMeta = { traderID = nil }

local function worldAge()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    return (sig and type(sig.GetWorldAgeHours) == "function") and sig.GetWorldAgeHours() or PC_Util.worldAgeHours()
end

local function allowsServerCode()
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if role and type(role.HasServerAuthority) == "function" then return role.HasServerAuthority() == true end
    return not (role and type(role.AllowsServerCode) == "function") or role.AllowsServerCode() == true
end

local function currentTraderRevision()
    local storage = DTCommon and DTCommon.Storage or nil
    local data = storage and type(storage.GetData) == "function" and storage.GetData() or nil
    return type(data) == "table" and (tonumber(data.r) or 0) or nil
end

function Runtime.Tick(force, now, options)
    now = tonumber(now) or worldAge()
    if force ~= true and Runtime.NextTickAt and now < Runtime.NextTickAt then
        return Runtime.LastSummary or { managed = 0, spawned = 0, skipped = "not_due" }
    end
    Runtime.NextTickAt = now + math.max(0.1, tonumber(World.INTERVAL_HOURS) or 1)
    _lastJourneyEmptyRev, _lastDepartureEmptyRev = nil, nil
    Runtime.LastSummary = World.Tick(force, now, options)
    local adv = rawget(DTCommon, "TraderAdvertiser") or PC_Util.optionalRequire("DTCommon/DTCommon_TraderAdvertiser")
    if adv and type(adv.Tick) == "function" then pcall(adv.Tick, now) end
    return Runtime.LastSummary
end

function Runtime.PublishProjectionIfDirty(force)
    local dirty = World.ProjectionDirty == true
    local coreSync = PsychopatzCore and PsychopatzCore.ActorProjectionSync or nil
    local coreDirty = coreSync and type(coreSync.IsDirty) == "function" and coreSync.IsDirty() == true
    if force ~= true and not dirty and not coreDirty then return false, "not_dirty" end
    local projection = PsychopatzCore and PsychopatzCore.SurvivorWorldProjectionServer or nil
    if not projection or type(projection.Publish) ~= "function" then return false, "projection_server_unavailable" end
    if dirty and type(World.ConsumeProjectionDirty) == "function" then World.ConsumeProjectionDirty() end
    projection.Publish()
    if coreDirty and type(coreSync.ConsumeDirty) == "function" then coreSync.ConsumeDirty() end
    return true
end

local function onSimulationReady()
    if not allowsServerCode() then return end
    Runtime.Tick(true, worldAge(), { spawnBudget = Runtime.INITIAL_ABSTRACT_CARAVAN_BUDGET })
    Runtime.PublishProjectionIfDirty(true)
end

local function visitActiveJourneyTrader(traderID, record)
    local ca = type(record) == "table" and record.ca or nil
    if ca and (ca.lifecycleState == "traveling" or ca.journeyState == "en_route") then
        _journeyCandidates = _journeyCandidates + 1
        local status = World.AdvanceTrader(traderID, _journeyNow)
        if status == "en_route" or status == "arrived" then
            _journeyAdvanced = _journeyAdvanced + 1
            if type(World.MarkProjectionDirty) == "function" then World.MarkProjectionDirty() end
        end
    end
end

function Runtime.AdvanceActiveJourneys(now, skipIfIdle)
    now = tonumber(now) or worldAge()
    if Runtime.NextActiveTickAt and now < Runtime.NextActiveTickAt then return 0 end
    Runtime.NextActiveTickAt = now + Runtime.ACTIVE_JOURNEY_INTERVAL_HOURS
    local rev = currentTraderRevision()
    if skipIfIdle == true and rev ~= nil and _lastJourneyEmptyRev == rev and World.ProjectionDirty ~= true then return 0 end
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" or type(World.AdvanceTrader) ~= "function" then return 0 end
    _journeyNow, _journeyAdvanced, _journeyCandidates = now, 0, 0
    service.ForEach(visitActiveJourneyTrader)
    _lastJourneyEmptyRev = (_journeyCandidates == 0) and rev or nil
    return _journeyAdvanced
end

local function visitDepartureTrader(traderID, record)
    local ca = type(record) == "table" and record.ca or nil
    if ca and ca.worldRole ~= "resident" and (ca.lifecycleState == "waiting" or ca.lifecycleState == "cooldown") then
        _departureMeta.traderID = traderID
        _departureService.TickActor(ca.actorID or traderID, _departureMeta, _departureNow)
        _departureTicked = _departureTicked + 1
    end
end

function Runtime.EvaluateDepartureCadence(now, skipIfIdle)
    now = tonumber(now) or worldAge()
    if Runtime.NextDepartureTickAt and now < Runtime.NextDepartureTickAt then return 0 end
    Runtime.NextDepartureTickAt = now + Runtime.DEPARTURE_CADENCE_INTERVAL_HOURS
    local rev = currentTraderRevision()
    if skipIfIdle == true and rev ~= nil and _lastDepartureEmptyRev == rev and World.ProjectionDirty ~= true then return 0 end
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    local service = DTCommon and DTCommon.TraderService or nil
    if not dep or type(dep.TickActor) ~= "function" or not service or type(service.ForEach) ~= "function" then return 0 end
    _departureNow, _departureTicked, _departureService = now, 0, dep
    service.ForEach(visitDepartureTrader)
    _departureService, _departureMeta.traderID = nil, nil
    _lastDepartureEmptyRev = (_departureTicked == 0) and rev or nil
    return _departureTicked
end

local function onTick()
    if not allowsServerCode() then return end
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and readiness._hooksInstalled == true
        and type(readiness.IsSimulationActive) == "function"
        and not readiness.IsSimulationActive()
    then return end
    local now = worldAge()
    Runtime.Tick(false, now)
    Runtime.AdvanceActiveJourneys(now, true)
    Runtime.EvaluateDepartureCadence(now, true)
    Runtime.PublishProjectionIfDirty(false)
end

if allowsServerCode() then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function" and not Runtime.StartHookRegistered then
        Runtime.StartHookRegistered = true
        readiness.OnSimulationReady("dtcommon.trader_world_runtime", onSimulationReady, 70)
    elseif Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" and not Runtime.StartHookRegistered then
        Runtime.StartHookRegistered = true
        Events.OnGameStart.Add(onSimulationReady)
    end
    local tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (require "PsychopatzCore/Events/PC_TickBus").TickBus
    if tickBus and type(tickBus.Subscribe) == "function" and not Runtime.TickHookRegistered then
        Runtime.TickHookRegistered = true
        tickBus.Subscribe("dtcommon.trader_world_runtime", onTick, { priority = 150, intervalMs = Runtime.TICK_INTERVAL_MS })
    end
end

return Runtime
