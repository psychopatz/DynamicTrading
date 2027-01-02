-- Coalesced, AntiCheatPacketRate-safe MP projection transport for DynamicTrading.
-- Replaces whole-store ModData.transmit broadcasts with rate-limited
-- sendServerCommand projections that omit heavy virtual inventories (record.i).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
local Sync = DTCommon.StorageSync or {}
DTCommon.StorageSync = Sync

Sync.COMMAND_PROJECTION = "StorageProjection"
Sync.COMMAND_REQUEST = "RequestStorageProjection"
Sync.MIN_BROADCAST_INTERVAL_MS = 500
Sync._pending = Sync._pending or { traders = false, markets = false, events = false }
Sync._lastSentAtMs = Sync._lastSentAtMs or { traders = 0, markets = 0, events = 0 }
Sync._stats = Sync._stats or { sends = 0, coalesced = 0, received = 0 }
Sync._hooksInstalled = Sync._hooksInstalled == true

local function nowMs()
    if type(getTimeInMillis) == "function" then
        local ok, v = pcall(getTimeInMillis)
        if ok and tonumber(v) then return tonumber(v) end
    end
    return 0
end

local function resolveRuntimeRole()
    if PsychopatzCore and PsychopatzCore.RuntimeRole then
        return PsychopatzCore.RuntimeRole
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_RuntimeRole")
    if type(mod) == "table" then return mod end
    return nil
end

local function resolveTransport()
    if PsychopatzCore and PsychopatzCore.Transport then
        return PsychopatzCore.Transport
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Transport")
    if type(mod) == "table" then return mod end
    return nil
end

local function resolvePlayers()
    if PsychopatzCore and PsychopatzCore.Players then
        return PsychopatzCore.Players
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Players")
    if type(mod) == "table" then return mod end
    return nil
end

local function hasRemoteClients()
    local role = resolveRuntimeRole()
    return role and type(role.HasRemoteClients) == "function"
        and role.HasRemoteClients() == true or false
end

local function isPureClient()
    local role = resolveRuntimeRole()
    return role and type(role.IsPureClient) == "function"
        and role.IsPureClient() == true or false
end

local function resolveProjectedCoords(id, rec, ca)
    if tonumber(rec.x) ~= nil and tonumber(rec.y) ~= nil then
        return tonumber(rec.x), tonumber(rec.y)
    end
    local providers = DTCommon and DTCommon.TraderProviders or nil
    local provID = ca and ca.provider or nil
    if providers and provID and type(providers.Get) == "function" then
        local prov = providers.Get(provID)
        if prov and type(prov.getPosition) == "function" then
            local ok, pos = pcall(prov.getPosition, id, rec)
            if ok and type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
                return tonumber(pos.x), tonumber(pos.y)
            end
        end
    end
    return nil, nil
end

local function projectTrader(id, rec)
    if type(rec) ~= "table" then return nil end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local px, py = resolveProjectedCoords(id, rec, ca)
    return {
        n = rec.n, r = rec.r, c = rec.c, b = rec.b, s = rec.s, v = rec.v,
        p = rec.p, g = rec.g, l = rec.l, m = rec.m, a = rec.a,
        x = px, y = py,
        ca = {
            schemaVersion = ca.schemaVersion or 1,
            actorID = ca.actorID,
            available = ca.available,
            availabilityReason = ca.availabilityReason,
            provider = ca.provider,
            providerState = ca.providerState,
            providerBodyID = ca.providerBodyID,
            homeSettlementID = ca.homeSettlementID,
            currentSettlementID = ca.currentSettlementID,
            lastSettlementID = ca.lastSettlementID,
            destinationSettlementID = ca.destinationSettlementID,
            plannedNextSettlementID = ca.plannedNextSettlementID,
            originSettlementID = ca.originSettlementID,
            cooldownUntil = ca.cooldownUntil,
            worldManaged = ca.worldManaged,
            worldRole = ca.worldRole,
            lifecycleState = ca.lifecycleState,
            journeyID = ca.journeyID,
            journeyState = ca.journeyState,
            retiredAt = ca.retiredAt,
            route = ca.route,
        },
    }
end

function Sync.BuildProjection(channel)
    local Storage = DTCommon and DTCommon.Storage
    if not Storage then return nil end
    if channel == "traders" then
        local data = Storage.GetData()
        local key = tostring(data.v or 1) .. ":" .. tostring(data.r or 0)
        if Sync._cachedTradersKey == key
            and Sync._cachedTradersDataRef == data
            and type(Sync._cachedTradersPayload) == "table"
        then
            return Sync._cachedTradersPayload
        end
        local entries = {}
        for id, rec in pairs(data.t or {}) do
            entries[id] = projectTrader(id, rec)
        end
        local payload = { channel = "traders", v = data.v, r = data.r, t = entries }
        Sync._cachedTradersKey = key
        Sync._cachedTradersDataRef = data
        Sync._cachedTradersPayload = payload
        return payload
    elseif channel == "markets" then
        local data = Storage.GetMarketData()
        if not data then return nil end
        local key = tostring(data.schemaVersion or 2) .. ":" .. tostring(data.revision or 0)
        if Sync._cachedMarketsKey == key
            and Sync._cachedMarketsDataRef == data
            and type(Sync._cachedMarketsPayload) == "table"
        then
            return Sync._cachedMarketsPayload
        end
        local projected = {}
        for sid, m in pairs(data.markets or {}) do
            if type(m) == "table" then
                projected[sid] = {
                    schemaVersion = m.schemaVersion or 2,
                    settlementID = m.settlementID or sid,
                    profileID = m.profileID or "default",
                    revision = m.revision or 0,
                    lastUpdateAt = m.lastUpdateAt or 0,
                    wealth = m.wealth or 0.5,
                    treasury = m.treasury or 0,
                    categories = m.categories or {},
                    wantedTags = m.wantedTags or {},
                }
            end
        end
        local payload = {
            channel = "markets",
            schemaVersion = data.schemaVersion or 2,
            revision = data.revision or 0,
            markets = projected,
        }
        Sync._cachedMarketsKey = key
        Sync._cachedMarketsDataRef = data
        Sync._cachedMarketsPayload = payload
        return payload
    elseif channel == "events" then
        local data = Storage.GetEventData()
        if not data then return nil end
        local key = tostring(data.schemaVersion or 2) .. ":" .. tostring(data.revision or 0)
        if Sync._cachedEventsKey == key
            and Sync._cachedEventsDataRef == data
            and type(Sync._cachedEventsPayload) == "table"
        then
            return Sync._cachedEventsPayload
        end
        local projected = {}
        for eid, ev in pairs(data.events or {}) do
            if type(ev) == "table" then
                projected[eid] = {
                    schemaVersion = ev.schemaVersion or 2,
                    eventID = ev.eventID or eid,
                    type = ev.type or "generic",
                    startsAt = ev.startsAt or 0,
                    endsAt = ev.endsAt,
                    scope = ev.scope,
                    modifiers = ev.modifiers or {},
                    presentation = ev.presentation,
                    params = ev.params,
                }
            end
        end
        local payload = {
            channel = "events",
            schemaVersion = data.schemaVersion or 2,
            revision = data.revision or 0,
            events = projected,
        }
        Sync._cachedEventsKey = key
        Sync._cachedEventsDataRef = data
        Sync._cachedEventsPayload = payload
        return payload
    end
    return nil
end

function Sync.MarkDirty(channel)
    if Sync._pending[channel] == nil then return false end
    if Sync._pending[channel] then
        Sync._stats.coalesced = Sync._stats.coalesced + 1
    end
    Sync._pending[channel] = true
    return true
end

local function emitCommand(player, payload)
    local modId = DTCommon.MOD_ID or "DTCommon"
    local transport = resolveTransport()
    if not transport or type(transport.SendToClient) ~= "function" then
        return false
    end
    local ok = transport.SendToClient(player, modId, Sync.COMMAND_PROJECTION, payload, {
        immediate = not transport.HasTickLoop(),
    }) == true
    if ok then
        Sync._stats.sends = Sync._stats.sends + 1
        return true
    end
    return false
end

function Sync.SendAllToPlayer(player)
    if not hasRemoteClients() or not player then return 0 end
    local sent = 0
    for _, ch in ipairs({ "traders", "markets", "events" }) do
        local payload = Sync.BuildProjection(ch)
        if payload and emitCommand(player, payload) then
            sent = sent + 1
        end
    end
    return sent
end

function Sync.Flush(force)
    if not hasRemoteClients() then
        Sync._pending.traders = false
        Sync._pending.markets = false
        Sync._pending.events = false
        return 0
    end
    local now = nowMs()
    local sent = 0
    for _, ch in ipairs({ "traders", "markets", "events" }) do
        if Sync._pending[ch] then
            local elapsed = now - (Sync._lastSentAtMs[ch] or 0)
            if force == true or now == 0 or elapsed >= Sync.MIN_BROADCAST_INTERVAL_MS then
                local payload = Sync.BuildProjection(ch)
                if payload and emitCommand(nil, payload) then
                    Sync._pending[ch] = false
                    Sync._lastSentAtMs[ch] = now
                    sent = sent + 1
                end
            end
        end
    end
    return sent
end

function Sync.RequestFromServer(player)
    if not isPureClient() then return false end
    local corePlayers = resolvePlayers()
    player = player
        or (corePlayers and type(corePlayers.GetLocalClientPlayer) == "function" and corePlayers.GetLocalClientPlayer(0))
        or nil
    if not player then return false end
    local modId = DTCommon.MOD_ID or "DTCommon"
    local transport = resolveTransport()
    if not transport or type(transport.SendToAuthority) ~= "function" then
        return false
    end
    return transport.SendToAuthority(modId, Sync.COMMAND_REQUEST, {}, player) == true
end

function Sync.OnServerCommand(module, command, args)
    if module ~= (DTCommon.MOD_ID or "DTCommon")
        or command ~= Sync.COMMAND_PROJECTION
        or type(args) ~= "table"
    then
        return false
    end
    if not isPureClient() then return false end
    local Storage = DTCommon and DTCommon.Storage
    if not Storage or type(Storage._applyProjection) ~= "function" then return false end
    Sync._stats.received = Sync._stats.received + 1
    Storage._applyProjection(args)
    if DTCommon.TraderPresentation and type(DTCommon.TraderPresentation.InvalidateRecordCache) == "function" then
        DTCommon.TraderPresentation.InvalidateRecordCache()
    end
    return true
end

function Sync.InvalidateCaches()
    Sync._cachedTradersKey, Sync._cachedTradersDataRef, Sync._cachedTradersPayload = nil, nil, nil
    Sync._cachedMarketsKey, Sync._cachedMarketsDataRef, Sync._cachedMarketsPayload = nil, nil, nil
    Sync._cachedEventsKey, Sync._cachedEventsDataRef, Sync._cachedEventsPayload = nil, nil, nil
end

function Sync.ResetForTests()
    Sync._pending = { traders = false, markets = false, events = false }
    Sync._lastSentAtMs = { traders = 0, markets = 0, events = 0 }
    Sync._stats = { sends = 0, coalesced = 0, received = 0 }
    Sync.InvalidateCaches()
end

local function hasPendingSync()
    return Sync._pending.traders == true
        or Sync._pending.markets == true
        or Sync._pending.events == true
end

local function onSyncTick()
    if hasPendingSync() then
        Sync.Flush(false)
    end
end

local function onTransportServerCommand(command, args)
    Sync.OnServerCommand(DTCommon.MOD_ID or "DTCommon", command, args)
end

if Events and not Sync._hooksInstalled then
    Sync._hooksInstalled = true
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("dtcommon.storage_sync", onSyncTick, {
            priority = 200,
            isActive = hasPendingSync,
        })
    end
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if transport and type(transport.RegisterClientModule) == "function" then
        transport.RegisterClientModule(DTCommon.MOD_ID or "DTCommon", "dtcommon.storage_sync", onTransportServerCommand)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(function(_, player)
            if isPureClient() then Sync.RequestFromServer(player) end
        end)
    end
end

return Sync
