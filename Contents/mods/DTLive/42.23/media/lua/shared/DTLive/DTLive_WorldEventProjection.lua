if DTLive and DTLive.Enabled == false then return end
-- DTLive adapter over DTCommon_CoreWorldEventProjection_Modifiers.
-- Projects Hoomans-sourced scoped world events (`hoomans-world-event:`) into
-- DTCommon.MarketEvents without duplicating target/modifier/lifecycle logic.
-- Kahlua2-safe Lua 5.1: zero next(), zero per-tick polling.

local Mod = require "DTCommon/DTCommon_CoreWorldEventProjection_Modifiers"

DTLive = DTLive or {}
DTLive.WorldEventProjection = DTLive.WorldEventProjection or {}

local Projection = DTLive.WorldEventProjection

Projection.VERSION = 1
Projection.EVENT_PREFIX = "hoomans-world-event:"
Projection.DT_NATIVE_PREFIX = "dt-market:"
Projection.EXCLUDE_SOURCE = "dt-market"
Projection.LISTENER_ID = "dt_live_world_event_projection"
Projection.LISTENER_OWNER = "DTLive"
Projection.MAX_AFFECTED_SETTLEMENTS = 32
Projection.MAX_ACTIVE_SYNC = 32
Projection.MAX_ID_LENGTH = 192
Projection.MAX_MODIFIERS = 16
Projection.MAX_KEY_LENGTH = 128

local _projectedByCoreID = {}
local _tokens = { registered = nil, expired = nil }
local _subscribedRegistry = nil

local function scopedRegistry()
    return PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
end

local function marketEvents()
    return DTCommon and DTCommon.MarketEvents or nil
end

local function isIgnoredEvent(event)
    if Mod.isIgnoredEvent(event) then return true end
    local source = tostring(event.source or "")
    local coreProj = DTCommon and DTCommon.CoreWorldEventProjection or nil
    if coreProj and type(coreProj.IsSubscribed) == "function"
        and coreProj.IsSubscribed() == true
        and source ~= "hoomans-world-event"
    then
        return true
    end
    return false
end

function Projection.IsSubscribed()
    return _subscribedRegistry ~= nil and _tokens.registered ~= nil
end

function Projection.ProjectEvent(event)
    if not Mod.allowsServerCode() then
        return false, "server_authority_required"
    end
    local events = marketEvents()
    if not events or type(events.Register) ~= "function" then
        return false, "market_event_registry_unavailable"
    end
    if isIgnoredEvent(event) then
        return false, "ignored_event"
    end

    local coreID = Mod.boundedText(event.eventID or event.id, Projection.MAX_ID_LENGTH)
    local targets = Mod.projectedTargetsFor(event, Projection.EVENT_PREFIX, false)
    if #targets == 0 then
        return false, "no_projected_targets"
    end

    local modifiers = Mod.buildEffectModifiers(event, {
        useTypeDefaults = true,
        includeExtendedPressures = false,
    })
    local presentation = Mod.buildPresentationFor(event, "DTLive_WorldEvent_")
    local startsAt = math.max(0, Mod.finite(event.startsAt, 0))
    local endsAt = event.endsAt ~= nil and math.max(startsAt, Mod.finite(event.endsAt, startsAt)) or nil
    local eventType = Mod.boundedText(event.eventType or event.type or "generic", 96) or "generic"
    return Mod.registerProjectedTargets(
        events, _projectedByCoreID, coreID, targets, eventType,
        startsAt, endsAt, modifiers, presentation
    )
end

function Projection.ExpireEvent(event)
    if not Mod.allowsServerCode() then
        return false, "server_authority_required"
    end
    local events = marketEvents()
    if not events or type(events.Remove) ~= "function" then
        return false, "market_event_registry_unavailable"
    end
    if isIgnoredEvent(event) then
        return false, "ignored_event"
    end

    local coreID = Mod.boundedText(event.eventID or event.id, Projection.MAX_ID_LENGTH)
    local targets = Mod.projectedTargetsFor(event, Projection.EVENT_PREFIX, false)
    return Mod.expireProjectedTargets(events, _projectedByCoreID, coreID, targets)
end

local function onEventRegistered(event)
    Projection.ProjectEvent(event)
end

local function onEventExpired(event)
    Projection.ExpireEvent(event)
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
    _subscribedRegistry = scoped
    return _tokens.registered ~= nil and _tokens.expired ~= nil
end

function Projection.Unsubscribe()
    if _subscribedRegistry and type(_subscribedRegistry.Unsubscribe) == "function" then
        if _tokens.registered then _subscribedRegistry.Unsubscribe(_tokens.registered) end
        if _tokens.expired then _subscribedRegistry.Unsubscribe(_tokens.expired) end
    end
    _tokens.registered = nil
    _tokens.expired = nil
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
    local projected = 0
    local limit = math.min(#(active or {}), Projection.MAX_ACTIVE_SYNC)
    for index = 1, limit do
        local ok = Projection.ProjectEvent(active[index])
        if ok then
            projected = projected + 1
        end
    end
    return projected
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
        readiness.OnSimulationReady("dtlive.world_event_projection", onProjectionReady, 79)
    elseif Events and Events.OnGameStart
        and type(Events.OnGameStart.Add) == "function"
    then
        Projection.StartHookRegistered = true
        Events.OnGameStart.Add(onProjectionReady)
    end
end

return Projection
