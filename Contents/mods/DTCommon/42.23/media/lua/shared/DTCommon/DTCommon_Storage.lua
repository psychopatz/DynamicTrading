-- Unified PsychopatzCore ModStorage persistence facade for DynamicTrading.
DTCommon = DTCommon or {}
local Storage = DTCommon.Storage or {}
DTCommon.Storage = Storage
local Inventory = require "PsychopatzCore/Inventory/PC_Inventory"
local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"
local StorageIO, Sync
local function ioModule() if not StorageIO then StorageIO = DTCommon.StorageIO or require "DTCommon/DTCommon_StorageIO" end; return StorageIO end
local function syncModule() if not Sync then Sync = DTCommon.StorageSync or require "DTCommon/DTCommon_StorageSync" end; return Sync end
local traderData, marketData, eventData
local dirty = { traders = false, markets = false, events = false }
local function authority()
    local rt = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if rt and type(rt.HasServerAuthority) == "function" then return rt.HasServerAuthority() == true end
    if rt and type(rt.AllowsServerCode) == "function" then return rt.AllowsServerCode() == true end
    return true
end
local function normTraders(d)
    if type(d) ~= "table" then d = {} end
    d.v, d.r, d.t = tonumber(d.v) or 1, math.max(0, math.floor(tonumber(d.r) or 0)), type(d.t) == "table" and d.t or {}
    return d
end
local function normMarkets(d)
    local s = DTCommon.MarketSchema
    if not s or type(s.NormalizeMarketStore) ~= "function" then return nil, "market_schema_unavailable" end
    return s.NormalizeMarketStore(d or {})
end
local function normEvents(d)
    local s = DTCommon.MarketSchema
    if not s or type(s.NormalizeEventStore) ~= "function" then return nil, "event_schema_unavailable" end
    local norm, err = s.NormalizeEventStore(d or {}); if not norm then return nil, err end
    norm.conditionCooldowns = type(d and d.conditionCooldowns) == "table" and d.conditionCooldowns or {}
    return norm
end
local function bumpRev(getFn, key)
    local d, e = getFn(); if not d then return nil, e end
    d.revision = math.min(2147483647, math.max(0, math.floor(tonumber(d.revision) or 0)) + 1)
    dirty[key] = true; return d.revision
end
local function txChannel(ch)
    if not authority() then return false end
    dirty[ch] = true; syncModule().MarkDirty(ch); return true
end
function Storage.IsAuthority() return authority() end
function Storage.GetData() traderData = normTraders(traderData); return traderData end
function Storage.MarkTraderDirty(id, tier)
    dirty.traders = true
    ioModule().markTraderDirty(id, tier)
    if id ~= nil then
        local s = syncModule()
        if s and type(s.MarkKeyDirty) == "function" then s.MarkKeyDirty("traders", tostring(id)) end
    end
end
function Storage.Touch(id, tier)
    local d = Storage.GetData(); d.r = d.r + 1; dirty.traders = true; ioModule().markTraderDirty(id, tier)
    if id ~= nil then
        local s = syncModule()
        if s and type(s.MarkKeyDirty) == "function" then s.MarkKeyDirty("traders", tostring(id)) end
    end
    return d.r
end
function Storage.Transmit() return txChannel("traders") end
function Storage.GetMarketData()
    if not marketData then local n, e = normMarkets({}); if not n then return nil, e end; marketData = n end; return marketData
end
function Storage.TouchMarket(id)
    local rev, err = bumpRev(Storage.GetMarketData, "markets")
    if rev and id ~= nil then
        local s = syncModule()
        if s and type(s.MarkKeyDirty) == "function" then s.MarkKeyDirty("markets", tostring(id)) end
    end
    return rev, err
end
function Storage.TransmitMarket() return txChannel("markets") end
function Storage.SaveMarketData(id) local r, e = Storage.TouchMarket(id); if not r then return false, e end; return txChannel("markets") end
function Storage.GetEventData()
    if not eventData then local n, e = normEvents({}); if not n then return nil, e end; eventData = n end; return eventData
end
function Storage.TouchEvent(id)
    local rev, err = bumpRev(Storage.GetEventData, "events")
    if rev and id ~= nil then
        local s = syncModule()
        if s and type(s.MarkKeyDirty) == "function" then s.MarkKeyDirty("events", tostring(id)) end
    end
    return rev, err
end
function Storage.TransmitEvent() return txChannel("events") end
function Storage.SaveEventData() local r, e = Storage.TouchEvent(); if not r then return false, e end; return txChannel("events") end
function Storage.LoadInventory(rec)
    rec = type(rec) == "table" and rec or {}
    local cap = rawget(DTCommon, "TraderCapacity")
    local maxWeight = (cap and type(cap.ResolveMaxWeight) == "function")
        and cap.ResolveMaxWeight(rec) or 120
    if type(rec.i) ~= "table" then return Inventory.createVirtualInventory({ authority = "server", maxWeight = maxWeight }) end
    return Inventory.Serializer.deserialize(rec.i, { authority = "server", maxWeight = maxWeight })
end
function Storage.SaveInventory(rec, store, traderId)
    if type(rec) ~= "table" or not store then return false, "inventory_record_required" end
    local p, e = Inventory.Serializer.serialize(store); if not p then return false, e end
    rec.i = p; dirty.traders = true; ioModule().markTraderDirty(traderId or rec.id, "hot"); return true
end
local function saveStore(getFn, ioFn, key)
    if not authority() then return false, "server_authority_required" end
    local d, e = getFn(); if not d then return false, e end
    local ok, se = ioFn(d); if ok then dirty[key] = false end; return ok, se
end
local function loadStore(ioFn, normFn, key)
    if not authority() then return nil, "server_authority_required" end
    local d, st = ioFn(); if not d then return st == "missing", st end
    local n, e = normFn(d); if not n then return false, e end; dirty[key] = false; return true, n
end
function Storage.SaveTraders(forceFull)
    if not authority() then return false, "server_authority_required" end
    local ok, err = ioModule().saveTraders(Storage.GetData(), forceFull == true or not dirty.traders)
    if ok then dirty.traders = false end; return ok, err
end
function Storage.LoadTraders()
    if not authority() then return false, "server_authority_required" end
    local d, st = ioModule().loadTraders(); if not d then return st == "missing", st end
    traderData = normTraders(d); dirty.traders = false; return true
end
function Storage.SaveMarketStore() return saveStore(Storage.GetMarketData, ioModule().saveMarkets, "markets") end
function Storage.LoadMarketStore()
    local ok, n = loadStore(ioModule().loadMarkets, normMarkets, "markets")
    if ok == true and type(n) == "table" then marketData = n end; return ok == true, n
end
function Storage.SaveEventStore() return saveStore(Storage.GetEventData, ioModule().saveEvents, "events") end
function Storage.LoadEventStore()
    local ok, n = loadStore(ioModule().loadEvents, normEvents, "events")
    if ok == true and type(n) == "table" then eventData = n end; return ok == true, n
end

function Storage.SaveAll(force)
    if not authority() or not ioModule().isAvailable() then return false end
    return ((not dirty.traders and not force) or Storage.SaveTraders() == true)
        and ((not dirty.markets and not force) or Storage.SaveMarketStore() == true)
        and ((not dirty.events and not force) or Storage.SaveEventStore() == true)
end
function Storage.LoadAll()
    if not authority() or not ioModule().isAvailable() then return false end
    Storage.LoadTraders(); Storage.LoadMarketStore(); Storage.LoadEventStore(); return true
end
function Storage._applyProjection(args)
    if type(args) ~= "table" then return false, "invalid_projection" end
    local ch = args.channel
    if args.mode == "delta" then
        local baseRev = tonumber(args.baseRev)
        if ch == "traders" then
            local d = Storage.GetData()
            if baseRev == nil or (tonumber(d.r) or 0) ~= baseRev then return false, "revision_gap" end
            for i = 1, #(args.removed or {}) do d.t[args.removed[i]] = nil end
            for id, rec in pairs(args.upserts or {}) do d.t[id] = rec end
            d.r = math.max(0, math.floor(tonumber(args.r) or d.r))
            return true
        elseif ch == "markets" then
            local d = Storage.GetMarketData()
            if not d or baseRev == nil or (tonumber(d.revision) or 0) ~= baseRev then return false, "revision_gap" end
            for i = 1, #(args.removed or {}) do d.markets[args.removed[i]] = nil end
            for id, m in pairs(args.upserts or {}) do d.markets[id] = m end
            d.revision = math.max(0, math.floor(tonumber(args.revision) or d.revision))
            return true
        elseif ch == "events" then
            local d = Storage.GetEventData()
            if not d or baseRev == nil or (tonumber(d.revision) or 0) ~= baseRev then return false, "revision_gap" end
            for i = 1, #(args.removed or {}) do d.events[args.removed[i]] = nil end
            for id, ev in pairs(args.upserts or {}) do d.events[id] = ev end
            d.revision = math.max(0, math.floor(tonumber(args.revision) or d.revision))
            return true
        end
        return false, "unknown_channel"
    end
    if ch == "traders" then traderData = normTraders({ v = args.v, r = args.r, t = args.t }); return true
    elseif ch == "markets" then local n = normMarkets(args); if n then marketData = n; return true end
    elseif ch == "events" then local n = normEvents(args); if n then eventData = n; return true end end
    return false, "projection_apply_failed"
end
local function hookSaveCallback() ioModule().registerSaveCallback(function() Storage.SaveAll(false) end) end
function Storage.Initialize()
    if authority() then
        hookSaveCallback(); if ioModule().isAvailable() then Storage.LoadAll() end
        Storage.GetData(); Storage.GetMarketData(); Storage.GetEventData()
        local s = syncModule(); s.MarkDirty("traders"); s.MarkDirty("markets"); s.MarkDirty("events")
    else
        Storage.GetData(); Storage.GetMarketData(); Storage.GetEventData(); syncModule().RequestFromServer()
    end
    return traderData
end
function Storage.ResetSession()
    traderData, marketData, eventData = nil, nil, nil
    dirty = { traders = false, markets = false, events = false }
    local s = Sync or DTCommon.StorageSync
    if s and type(s.InvalidateCaches) == "function" then s.InvalidateCaches() end
end
function Storage.ResetForTests()
    Storage.ResetSession()
    if StorageIO then StorageIO.resetRegistration() end; if Sync then Sync.ResetForTests() end
end
if Events and not Storage._hooksInstalled then
    Storage._hooksInstalled = true
    if Events.OnInitGlobalModData and Events.OnInitGlobalModData.Add then Events.OnInitGlobalModData.Add(Storage.Initialize) end
    local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
    local lifecycleBus = (PsychopatzCore and PsychopatzCore.LifecycleBus)
        or (type(TickBusMod) == "table" and TickBusMod.LifecycleBus) or nil
    if lifecycleBus and type(lifecycleBus.OnSessionReset) == "function" then
        lifecycleBus.OnSessionReset("dtcommon.storage", Storage.ResetSession, 30)
    end
    hookSaveCallback()
end
return Storage
