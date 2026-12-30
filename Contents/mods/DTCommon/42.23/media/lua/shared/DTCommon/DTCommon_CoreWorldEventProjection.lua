-- Standalone Core-owned scoped world-event projection into DTCommon.MarketEvents.
-- Consumes PsychopatzCore.ScopedWorldEvents directly so DynamicTrading operates
-- independently of ProjectHoomans while remaining loop-free and save/reload safe.
-- Kahlua2-safe Lua 5.1: zero next(), zero SettlementDirectory scans.

DTCommon = DTCommon or {}
DTCommon.CoreWorldEventProjection = DTCommon.CoreWorldEventProjection or {}

local Projection = DTCommon.CoreWorldEventProjection

Projection.VERSION = 1
Projection.EVENT_PREFIX = "core-world-event:"
Projection.DT_NATIVE_PREFIX = "dt-market:"
Projection.HOOMANS_PREFIX = "hoomans-world-event:"
Projection.EXCLUDE_SOURCE = "dt-market"
Projection.LISTENER_ID = "dt_common_core_world_event_projection"
Projection.LISTENER_OWNER = "DTCommon"
Projection.MAX_AFFECTED_SETTLEMENTS = 32
Projection.MAX_ACTIVE_SYNC = 32
Projection.MAX_ID_LENGTH = 192
Projection.MAX_MODIFIERS = 16
Projection.MAX_KEY_LENGTH = 128

local Mod = require "DTCommon/DTCommon_CoreWorldEventProjection_Modifiers"

local _projectedByCoreID = {}
local _tokens = { registered = nil, expired = nil, loaded = nil }
local _subscribedRegistry = nil

local function scopedRegistry()
    return PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
end

local function marketEvents()
    return DTCommon and DTCommon.MarketEvents or nil
end

function Projection.ProjectEvent(event)
    if not Mod.allowsServerCode() then
        return false, "server_authority_required"
    end
    local events = marketEvents()
    if not events or type(events.Register) ~= "function" then
        return false, "market_event_registry_unavailable"
    end
    if Mod.isIgnoredEvent(event) then
        return false, "ignored_event"
    end
    if Mod.hoomansProjectionOwns(event) then
        return false, "delegated_to_dt_live"
    end

    local coreID = Mod.boundedText(event.eventID or event.id, Projection.MAX_ID_LENGTH)
    local modifiers = Mod.buildModifiers(event)
    if #modifiers == 0 then
        return false, "not_economically_relevant"
    end

    local targets = Mod.projectedTargets(event)
    if #targets == 0 then
        return false, "no_projected_targets"
    end

    local presentation = Mod.buildPresentation(event)
    local startsAt = math.max(0, Mod.finite(event.startsAt, 0))
    local endsAt = event.endsAt ~= nil and math.max(startsAt, Mod.finite(event.endsAt, startsAt)) or nil
    local eventType = Mod.boundedText(event.eventType or event.type or "generic", 96) or "generic"

    local nextIDSet = {}
    for index = 1, #targets do
        nextIDSet[targets[index].eventID] = true
    end
    local previousIDs = _projectedByCoreID[coreID]
    if type(previousIDs) == "table" and type(events.Remove) == "function" then
        for index = 1, #previousIDs do
            local prevID = previousIDs[index]
            if not nextIDSet[prevID] then
                events.Remove(prevID)
            end
        end
    end

    local projectedIDs = {}
    for index = 1, #targets do
        local target = targets[index]
        local registered = events.Register(target.eventID, {
            schemaVersion = 1,
            eventID = target.eventID,
            type = eventType,
            startsAt = startsAt,
            endsAt = endsAt,
            scope = target.scope,
            modifiers = modifiers,
            presentation = presentation,
        })
        if registered then
            projectedIDs[#projectedIDs + 1] = target.eventID
        end
    end
    _projectedByCoreID[coreID] = projectedIDs
    return #projectedIDs > 0, projectedIDs
end

function Projection.ExpireEvent(event)
    if not Mod.allowsServerCode() then
        return false, "server_authority_required"
    end
    local events = marketEvents()
    if not events or type(events.Remove) ~= "function" then
        return false, "market_event_registry_unavailable"
    end
    if Mod.isIgnoredEvent(event) then
        return false, "ignored_event"
    end

    local coreID = Mod.boundedText(event.eventID or event.id, Projection.MAX_ID_LENGTH)
    local toRemove = {}
    local seen = {}

    local tracked = _projectedByCoreID[coreID]
    if type(tracked) == "table" then
        for index = 1, #tracked do
            local id = tracked[index]
            if id and not seen[id] then
                seen[id] = true
                toRemove[#toRemove + 1] = id
            end
        end
    end

    local targets = Mod.projectedTargets(event)
    for index = 1, #targets do
        local id = targets[index].eventID
        if id and not seen[id] then
            seen[id] = true
            toRemove[#toRemove + 1] = id
        end
    end

    local removed = 0
    for index = 1, #toRemove do
        if events.Remove(toRemove[index]) == true then
            removed = removed + 1
        end
    end
    _projectedByCoreID[coreID] = nil
    return true, removed
end

function Projection.ReconcileSnapshot(activeEvents)
    if not Mod.allowsServerCode() then
        return 0, "server_authority_required"
    end
    local events = marketEvents()
    local activeSet = {}
    local list = type(activeEvents) == "table" and activeEvents or {}
    for index = 1, math.min(#list, Projection.MAX_ACTIVE_SYNC) do
        local ev = list[index]
        local coreID = type(ev) == "table" and Mod.boundedText(ev.eventID or ev.id, Projection.MAX_ID_LENGTH) or nil
        if coreID then activeSet[coreID] = true end
    end
    local trackedKeys = {}
    for coreID in pairs(_projectedByCoreID) do
        if not activeSet[coreID] then
            trackedKeys[#trackedKeys + 1] = coreID
        end
    end
    for index = 1, #trackedKeys do
        local coreID = trackedKeys[index]
        local ids = _projectedByCoreID[coreID]
        if events and type(events.Remove) == "function" and type(ids) == "table" then
            for j = 1, #ids do
                events.Remove(ids[j])
            end
        end
        _projectedByCoreID[coreID] = nil
    end

    local projected = 0
    for index = 1, math.min(#list, Projection.MAX_ACTIVE_SYNC) do
        local ok = Projection.ProjectEvent(list[index])
        if ok then
            projected = projected + 1
        end
    end
    return projected
end

local function onEventRegistered(event)
    Projection.ProjectEvent(event)
end

local function onEventExpired(event)
    Projection.ExpireEvent(event)
end

local function onStateLoaded(snapshot)
    local active = type(snapshot) == "table" and snapshot.activeEvents or nil
    if type(active) == "table" then
        Projection.ReconcileSnapshot(active)
    else
        Projection.SyncActive()
    end
end

function Projection.IsSubscribed()
    return _subscribedRegistry ~= nil and _tokens.registered ~= nil
end

function Projection.EnsureSubscribed()
    if not Mod.allowsServerCode() then
        return false, "server_authority_required"
    end
    local scoped = scopedRegistry()
    if not scoped
        or type(scoped.OnEventRegistered) ~= "function"
        or type(scoped.OnEventExpired) ~= "function"
    then
        return false, "scoped_world_events_unavailable"
    end
    if _subscribedRegistry == scoped and _tokens.registered and _tokens.expired then
        return true, "already_subscribed"
    end

    _tokens.registered = scoped.OnEventRegistered(onEventRegistered, {
        id = Projection.LISTENER_ID .. ":registered",
        owner = Projection.LISTENER_OWNER,
        excludeSource = Projection.EXCLUDE_SOURCE,
    })
    _tokens.expired = scoped.OnEventExpired(onEventExpired, {
        id = Projection.LISTENER_ID .. ":expired",
        owner = Projection.LISTENER_OWNER,
        excludeSource = Projection.EXCLUDE_SOURCE,
    })
    if type(scoped.OnStateLoaded) == "function" then
        _tokens.loaded = scoped.OnStateLoaded(onStateLoaded, {
            id = Projection.LISTENER_ID .. ":loaded",
            owner = Projection.LISTENER_OWNER,
        })
    end
    _subscribedRegistry = scoped
    local bridge = PsychopatzCore and PsychopatzCore.EventConsequenceBridge or nil
    if bridge and type(bridge.RegisterConsumer) == "function" then
        local lastWantedHourBySettlement = {}
        local function refreshWanted(ev, nowH)
            if type(ev) ~= "table" or ev.scope ~= "settlement" or not ev.scopeID then return end
            local hKey = math.floor(tonumber(nowH) or tonumber(ev.startsAt) or 0)
            if lastWantedHourBySettlement[ev.scopeID] == hKey then return end
            lastWantedHourBySettlement[ev.scopeID] = hKey
            local wanted = rawget(DTCommon, "WantedOrders")
            if wanted and type(wanted.GenerateForSettlement) == "function" then
                pcall(wanted.GenerateForSettlement, ev.scopeID, { now = hKey, commit = true })
            end
        end
        bridge.RegisterConsumer("dt.market", {
            onStart = function(ev, def)
                local coreID = type(ev) == "table" and Mod.boundedText(ev.eventID or ev.id, Projection.MAX_ID_LENGTH) or nil
                if coreID and not _projectedByCoreID[coreID] then
                    Projection.ProjectEvent(ev)
                end
                local hasGoals = type(def) == "table" and type(def.resolution) == "table"
                    and type(def.resolution.progressGoals) == "table" and #def.resolution.progressGoals > 0
                if hasGoals then refreshWanted(ev, ev and ev.startsAt) end
            end,
            onStageChanged = function(ev)
                Projection.ProjectEvent(ev)
            end,
            onResolve = function(ev, _, _, details)
                local coreID = type(ev) == "table" and Mod.boundedText(ev.eventID or ev.id, Projection.MAX_ID_LENGTH) or nil
                if coreID and _projectedByCoreID[coreID] then
                    Projection.ExpireEvent(ev)
                end
                local rewards = type(details) == "table" and type(details.rewards) == "table" and details.rewards or nil
                local contributors = type(details) == "table" and type(details.contributors) == "table" and details.contributors or {}
                if rewards and (tonumber(rewards.traderTrustDelta) or 0) > 0 and #contributors > 0
                    and ev and ev.scope == "settlement" and ev.scopeID
                then
                    local mSvc = rawget(DTCommon, "SettlementMarket")
                    if mSvc and type(mSvc.ApplyCommunityGrowth) == "function" then
                        pcall(mSvc.ApplyCommunityGrowth, ev.scopeID, {
                            source = "crisis_relief_reward",
                            wealthDelta = 0.02,
                            treasuryDelta = math.floor((tonumber(rewards.traderTrustDelta) or 10) * 10),
                            now = tonumber(details.nowHours) or 0,
                        })
                    end
                end
            end,
            onExpire = function(ev)
                local coreID = type(ev) == "table" and Mod.boundedText(ev.eventID or ev.id, Projection.MAX_ID_LENGTH) or nil
                if coreID and _projectedByCoreID[coreID] then
                    Projection.ExpireEvent(ev)
                end
            end,
        })
    end
    return _tokens.registered ~= nil and _tokens.expired ~= nil
end

function Projection.Unsubscribe()
    if _subscribedRegistry and type(_subscribedRegistry.Unsubscribe) == "function" then
        if _tokens.registered then _subscribedRegistry.Unsubscribe(_tokens.registered) end
        if _tokens.expired then _subscribedRegistry.Unsubscribe(_tokens.expired) end
        if _tokens.loaded then _subscribedRegistry.Unsubscribe(_tokens.loaded) end
    end
    _tokens.registered = nil
    _tokens.expired = nil
    _tokens.loaded = nil
    _subscribedRegistry = nil
end

function Projection.SyncActive(nowHours)
    if not Mod.allowsServerCode() then
        return 0, "server_authority_required"
    end
    local scoped = scopedRegistry()
    if not scoped or type(scoped.QueryActive) ~= "function" then
        return 0, "scoped_world_events_unavailable"
    end
    local active = scoped.QueryActive({}, nowHours)
    return Projection.ReconcileSnapshot(active)
end

function Projection.ResetState()
    _projectedByCoreID = {}
    Projection.Unsubscribe()
end

Projection.EnsureSubscribed()

local function onProjectionReady()
    Projection.EnsureSubscribed()
    Projection.SyncActive()
end

if not Projection.StartHookRegistered then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function" then
        Projection.StartHookRegistered = true
        readiness.OnSimulationReady("dtcommon.core_world_event_projection", onProjectionReady, 74)
    elseif Events and Events.OnGameStart
        and type(Events.OnGameStart.Add) == "function"
    then
        Projection.StartHookRegistered = true
        Events.OnGameStart.Add(onProjectionReady)
    end
end

return Projection
