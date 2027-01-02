-- Coalesced, AntiCheatPacketRate-safe per-ID delta MP projection transport for DynamicTrading.
-- Sends compact commercial-only per-ID delta patches on incremental flushes and
-- full baselines only on join or revision-gap repair (eliminating 3-way wire duplication).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
local Sync = DTCommon.StorageSync or {}
DTCommon.StorageSync = Sync

Sync.COMMAND_PROJECTION = "StorageProjection"
Sync.COMMAND_REQUEST = "RequestStorageProjection"
Sync.MIN_BROADCAST_INTERVAL_MS = 500
Sync._pending = Sync._pending or { traders = false, markets = false, events = false }
Sync._dirtyIDs = Sync._dirtyIDs or { traders = {}, markets = {}, events = {} }
Sync._removedIDs = Sync._removedIDs or { traders = {}, markets = {}, events = {} }
Sync._lastSentRev = Sync._lastSentRev or { traders = nil, markets = nil, events = nil }
Sync._lastSentDigests = Sync._lastSentDigests or { traders = {}, markets = {}, events = {} }
Sync._lastSentAtMs = Sync._lastSentAtMs or { traders = 0, markets = 0, events = 0 }
Sync._stats = Sync._stats or { sends = 0, deltaSends = 0, fullSends = 0, coalesced = 0, received = 0, gapRepairs = 0 }
Sync._hooksInstalled = Sync._hooksInstalled == true

local CHANNELS = { "traders", "markets", "events" }

local function nowMs() return PC_Util.nowMs() end
local function resolveRuntimeRole()
    return (PsychopatzCore and PsychopatzCore.RuntimeRole) or PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_RuntimeRole")
end
local function resolveTransport()
    return (PsychopatzCore and PsychopatzCore.Transport) or PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Transport")
end
local function resolvePlayers()
    return (PsychopatzCore and PsychopatzCore.Players) or PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Players")
end
local function hasRemoteClients()
    local role = resolveRuntimeRole()
    return role and type(role.HasRemoteClients) == "function" and role.HasRemoteClients() == true or false
end
local function isPureClient()
    local role = resolveRuntimeRole()
    return role and type(role.IsPureClient) == "function" and role.IsPureClient() == true or false
end

-- Commercial-only trader projection: omits position/body/journey/member fields
-- already owned on Core ActorProjection (zero 3-way wire duplication in dt_expanded).
local function projectTrader(id, rec)
    if type(rec) ~= "table" then return nil end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local compactCA = {
        actorID = ca.actorID,
        available = ca.available == false and false or nil,
        availabilityReason = ca.available == false and ca.availabilityReason or nil,
        provider = ca.provider,
        worldRole = ca.worldRole,
        lifecycleState = ca.lifecycleState,
        homeSettlementID = ca.homeSettlementID,
        currentSettlementID = ca.currentSettlementID,
        lastSettlementID = ca.lastSettlementID,
        destinationSettlementID = ca.destinationSettlementID,
        plannedNextSettlementID = ca.plannedNextSettlementID,
        cooldownUntil = ca.cooldownUntil,
        fedUp = ca.fedUp == true and true or nil,
        specialtyID = ca.specialtyID,
        quirk = ca.quirk,
        route = type(ca.route) == "table" and ca.route or nil,
    }
    local out = {
        n = rec.n, r = rec.r, c = rec.c, b = rec.b, s = rec.s, v = rec.v,
        p = rec.p, g = rec.g, l = rec.l, a = rec.a, sp = rec.sp,
        ca = compactCA,
    }
    if ca.actorID == nil and tonumber(rec.x) ~= nil and tonumber(rec.y) ~= nil then
        out.x, out.y = tonumber(rec.x), tonumber(rec.y)
    end
    return out
end

local function projectMarket(sid, m)
    if type(m) ~= "table" then return nil end
    return {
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

local function projectEvent(eid, ev)
    if type(ev) ~= "table" then return nil end
    return {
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

local function digestTrader(rec)
    local ca = type(rec.ca) == "table" and rec.ca or {}
    return tostring(rec.v or 0) .. "|" .. tostring(rec.b or 0) .. "|" .. tostring(rec.s or "")
        .. "|" .. tostring(rec.n or "") .. "|" .. tostring(rec.r or "") .. "|" .. tostring(rec.a or "")
        .. "|" .. tostring(ca.actorID or "") .. "|" .. tostring(ca.lifecycleState or "")
        .. "|" .. tostring(ca.currentSettlementID or "") .. "|" .. tostring(ca.destinationSettlementID or "")
        .. "|" .. tostring(ca.plannedNextSettlementID or "") .. "|" .. tostring(ca.cooldownUntil or "")
        .. "|" .. tostring(ca.available ~= false) .. "|" .. tostring(ca.fedUp == true)
        .. "|" .. tostring(ca.route and ca.route.waiting or "")
end

local function digestMarket(m)
    return tostring(m.revision or 0) .. "|" .. tostring(m.lastUpdateAt or 0)
        .. "|" .. tostring(m.wealth or 0) .. "|" .. tostring(m.treasury or 0)
end

local function digestEvent(ev)
    return tostring(ev.type or "") .. "|" .. tostring(ev.startsAt or 0) .. "|" .. tostring(ev.endsAt or "")
end

local function channelSource(channel)
    local Storage = DTCommon and DTCommon.Storage
    if not Storage then return nil end
    if channel == "traders" then
        local data = Storage.GetData()
        return data, data.t or {}, tonumber(data.r) or 0, projectTrader, digestTrader
    elseif channel == "markets" then
        local data = Storage.GetMarketData()
        if not data then return nil end
        return data, data.markets or {}, tonumber(data.revision) or 0, projectMarket, digestMarket
    elseif channel == "events" then
        local data = Storage.GetEventData()
        if not data then return nil end
        return data, data.events or {}, tonumber(data.revision) or 0, projectEvent, digestEvent
    end
    return nil
end

Sync._cache = Sync._cache or {}

function Sync.BuildProjection(channel)
    local data, map, rev, projector = channelSource(channel)
    if not data then return nil end
    local schemaVer = (channel == "traders") and (data.v or 1) or (data.schemaVersion or 2)
    local key = tostring(schemaVer) .. ":" .. tostring(rev)
    local slot = Sync._cache[channel]
    if slot and slot.key == key and slot.ref == data and type(slot.payload) == "table" then
        return slot.payload
    end
    local projected = {}
    for id, item in pairs(map) do projected[id] = projector(id, item) end
    local payload
    if channel == "traders" then
        payload = { channel = "traders", mode = "full", v = data.v, r = rev, t = projected }
    elseif channel == "markets" then
        payload = { channel = "markets", mode = "full", schemaVersion = schemaVer, revision = rev, markets = projected }
    else
        payload = { channel = "events", mode = "full", schemaVersion = schemaVer, revision = rev, events = projected }
    end
    Sync._cache[channel] = { key = key, ref = data, payload = payload }
    return payload
end

local function snapshotDigests(map, digester)
    local out = {}
    for id, item in pairs(map) do
        if type(item) == "table" then out[id] = digester(item) end
    end
    return out
end

function Sync.BuildDelta(channel)
    local data, map, rev, projector, digester = channelSource(channel)
    if not data then return nil end
    local prevRev = Sync._lastSentRev[channel]
    local prevDigests = Sync._lastSentDigests[channel]
    if prevRev == nil or type(prevDigests) ~= "table" then
        local full = Sync.BuildProjection(channel)
        return full, snapshotDigests(map, digester), rev
    end
    local dirtySet = Sync._dirtyIDs[channel]
    local upserts, removed, nextDigests = {}, {}, {}
    local total, changed = 0, 0
    for id, item in pairs(map) do
        if type(item) == "table" then
            total = total + 1
            local dig = digester(item)
            nextDigests[id] = dig
            if dirtySet[id] or prevDigests[id] ~= dig then
                upserts[id] = projector(id, item)
                changed = changed + 1
            end
        end
    end
    for prevID in pairs(prevDigests) do
        if map[prevID] == nil then
            removed[#removed + 1] = prevID
            changed = changed + 1
        end
    end
    if changed == 0 and rev == prevRev then return nil, nextDigests, rev end
    if total > 0 and changed >= math.ceil(total * 0.6) and total > 4 then
        local full = Sync.BuildProjection(channel)
        return full, nextDigests, rev
    end
    local payload = {
        channel = channel,
        mode = "delta",
        baseRev = prevRev,
        upserts = upserts,
        removed = #removed > 0 and removed or nil,
    }
    if channel == "traders" then
        payload.v, payload.r = data.v, rev
    else
        payload.schemaVersion, payload.revision = data.schemaVersion or 2, rev
    end
    return payload, nextDigests, rev
end

function Sync.MarkDirty(channel)
    if Sync._pending[channel] == nil then return false end
    if Sync._pending[channel] then Sync._stats.coalesced = Sync._stats.coalesced + 1 end
    Sync._pending[channel] = true
    return true
end

function Sync.MarkKeyDirty(channel, key)
    if Sync._pending[channel] == nil or key == nil then return false end
    Sync._dirtyIDs[channel][tostring(key)] = true
    Sync._removedIDs[channel][tostring(key)] = nil
    return Sync.MarkDirty(channel)
end

function Sync.MarkKeyRemoved(channel, key)
    if Sync._pending[channel] == nil or key == nil then return false end
    Sync._removedIDs[channel][tostring(key)] = true
    Sync._dirtyIDs[channel][tostring(key)] = nil
    return Sync.MarkDirty(channel)
end

local function emitCommand(player, payload)
    local modId = DTCommon.MOD_ID or "DTCommon"
    local transport = resolveTransport()
    if not transport or type(transport.SendToClient) ~= "function" then return false end
    local ok = transport.SendToClient(player, modId, Sync.COMMAND_PROJECTION, payload, {
        immediate = not transport.HasTickLoop(),
    }) == true
    if ok then
        Sync._stats.sends = Sync._stats.sends + 1
        if payload.mode == "delta" then Sync._stats.deltaSends = (Sync._stats.deltaSends or 0) + 1
        else Sync._stats.fullSends = (Sync._stats.fullSends or 0) + 1 end
        return true
    end
    return false
end

function Sync.SendAllToPlayer(player)
    if not hasRemoteClients() or not player then return 0 end
    local sent = 0
    for i = 1, #CHANNELS do
        local ch = CHANNELS[i]
        local payload = Sync.BuildProjection(ch)
        if payload and emitCommand(player, payload) then
            local data, map, rev, _, digester = channelSource(ch)
            if data and Sync._lastSentRev[ch] == nil then
                Sync._lastSentRev[ch] = rev
                Sync._lastSentDigests[ch] = snapshotDigests(map, digester)
            end
            sent = sent + 1
        end
    end
    return sent
end

function Sync.Flush(force)
    if not hasRemoteClients() then
        Sync._pending.traders, Sync._pending.markets, Sync._pending.events = false, false, false
        return 0
    end
    local now, sent = nowMs(), 0
    for i = 1, #CHANNELS do
        local ch = CHANNELS[i]
        if Sync._pending[ch] then
            local elapsed = now - (Sync._lastSentAtMs[ch] or 0)
            if force == true or now == 0 or elapsed >= Sync.MIN_BROADCAST_INTERVAL_MS then
                local payload, nextDigests, nextRev = Sync.BuildDelta(ch)
                if payload == nil then
                    Sync._pending[ch] = false
                    PC_Util.clearTable(Sync._dirtyIDs[ch])
                    PC_Util.clearTable(Sync._removedIDs[ch])
                elseif emitCommand(nil, payload) then
                    Sync._pending[ch] = false
                    Sync._lastSentAtMs[ch] = now
                    Sync._lastSentRev[ch] = nextRev
                    Sync._lastSentDigests[ch] = nextDigests
                    PC_Util.clearTable(Sync._dirtyIDs[ch])
                    PC_Util.clearTable(Sync._removedIDs[ch])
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
    player = player or (corePlayers and type(corePlayers.GetLocalClientPlayer) == "function" and corePlayers.GetLocalClientPlayer(0)) or nil
    if not player then return false end
    local transport = resolveTransport()
    if not transport or type(transport.SendToAuthority) ~= "function" then return false end
    return transport.SendToAuthority(DTCommon.MOD_ID or "DTCommon", Sync.COMMAND_REQUEST, {}, player) == true
end

function Sync.OnServerCommand(module, command, args)
    if module ~= (DTCommon.MOD_ID or "DTCommon") or command ~= Sync.COMMAND_PROJECTION or type(args) ~= "table" then
        return false
    end
    if not isPureClient() then return false end
    local Storage = DTCommon and DTCommon.Storage
    if not Storage or type(Storage._applyProjection) ~= "function" then return false end
    Sync._stats.received = Sync._stats.received + 1
    local ok, reason = Storage._applyProjection(args)
    if ok == false and reason == "revision_gap" then
        Sync._stats.gapRepairs = (Sync._stats.gapRepairs or 0) + 1
        Sync.RequestFromServer()
        return false
    end
    if DTCommon.TraderPresentation and type(DTCommon.TraderPresentation.InvalidateRecordCache) == "function" then
        DTCommon.TraderPresentation.InvalidateRecordCache()
    end
    return true
end

function Sync.InvalidateCaches()
    Sync._cache = {}
end

function Sync.ResetForTests()
    Sync._pending = { traders = false, markets = false, events = false }
    Sync._dirtyIDs = { traders = {}, markets = {}, events = {} }
    Sync._removedIDs = { traders = {}, markets = {}, events = {} }
    Sync._lastSentRev = { traders = nil, markets = nil, events = nil }
    Sync._lastSentDigests = { traders = {}, markets = {}, events = {} }
    Sync._lastSentAtMs = { traders = 0, markets = 0, events = 0 }
    Sync._stats = { sends = 0, deltaSends = 0, fullSends = 0, coalesced = 0, received = 0, gapRepairs = 0 }
    Sync.InvalidateCaches()
end

local function hasPendingSync()
    return Sync._pending.traders == true or Sync._pending.markets == true or Sync._pending.events == true
end
local function onSyncTick() if hasPendingSync() then Sync.Flush(false) end end
local function onTransportServerCommand(command, args) Sync.OnServerCommand(DTCommon.MOD_ID or "DTCommon", command, args) end

if Events and not Sync._hooksInstalled then
    Sync._hooksInstalled = true
    local tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (require "PsychopatzCore/Events/PC_TickBus").TickBus
    if tickBus and type(tickBus.Subscribe) == "function" then
        tickBus.Subscribe("dtcommon.storage_sync", onSyncTick, { priority = 200, isActive = hasPendingSync })
    end
    local transport = (PsychopatzCore and PsychopatzCore.Transport) or require "PsychopatzCore/Runtime/PC_Transport"
    if transport and type(transport.RegisterClientModule) == "function" then
        transport.RegisterClientModule(DTCommon.MOD_ID or "DTCommon", "dtcommon.storage_sync", onTransportServerCommand)
    end
    if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
        Events.OnCreatePlayer.Add(function(_, player) if isPureClient() then Sync.RequestFromServer(player) end end)
    end
end

return Sync
