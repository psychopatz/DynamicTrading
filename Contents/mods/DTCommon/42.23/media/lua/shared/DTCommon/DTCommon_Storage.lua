-- Unified PsychopatzCore ModStorage persistence facade for DynamicTrading.
DTCommon = DTCommon or {}
local Storage = DTCommon.Storage or {}
DTCommon.Storage = Storage
local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local StorageIO, Sync
local function ioModule()
    if not StorageIO then StorageIO = DTCommon.StorageIO or require "DTCommon/DTCommon_StorageIO" end
    return StorageIO
end
local function syncModule()
    if not Sync then Sync = DTCommon.StorageSync or require "DTCommon/DTCommon_StorageSync" end
    return Sync
end
local traderData, marketData, eventData
local dirty = { traders = false, markets = false, events = false }
local function authority()
    local rt = PsychopatzCore and PsychopatzCore.RuntimeRole
    if rt and type(rt.AllowsServerCode) == "function" then return rt.AllowsServerCode() == true end
    return not (isClient and isClient() == true)
end
local function normTraders(d)
    if type(d) ~= "table" then d = {} end
    d.v = tonumber(d.v) or 1
    d.r = math.max(0, math.floor(tonumber(d.r) or 0))
    d.t = type(d.t) == "table" and d.t or {}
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
    local norm, err = s.NormalizeEventStore(d or {})
    if not norm then return nil, err end
    norm.conditionCooldowns = type(d and d.conditionCooldowns) == "table" and d.conditionCooldowns or {}
    return norm
end
function Storage.IsAuthority() return authority() end
function Storage.GetData() traderData = normTraders(traderData); return traderData end
function Storage.Touch() local d = Storage.GetData(); d.r = d.r + 1; dirty.traders = true; return d.r end
function Storage.Transmit() if not authority() then return false end; dirty.traders = true; syncModule().MarkDirty("traders"); return true end
function Storage.GetMarketData()
    if not marketData then local n, e = normMarkets({}); if not n then return nil, e end; marketData = n end
    return marketData
end
function Storage.TouchMarket()
    local d, e = Storage.GetMarketData(); if not d then return nil, e end
    d.revision = math.min(2147483647, math.max(0, math.floor(tonumber(d.revision) or 0)) + 1)
    dirty.markets = true; return d.revision
end
function Storage.TransmitMarket() if not authority() then return false end; dirty.markets = true; syncModule().MarkDirty("markets"); return true end
function Storage.SaveMarketData() local r, e = Storage.TouchMarket(); if not r then return false, e end; Storage.TransmitMarket(); return true end
function Storage.GetEventData()
    if not eventData then local n, e = normEvents({}); if not n then return nil, e end; eventData = n end
    return eventData
end
function Storage.TouchEvent()
    local d, e = Storage.GetEventData(); if not d then return nil, e end
    d.revision = math.min(2147483647, math.max(0, math.floor(tonumber(d.revision) or 0)) + 1)
    dirty.events = true; return d.revision
end
function Storage.TransmitEvent() if not authority() then return false end; dirty.events = true; syncModule().MarkDirty("events"); return true end
function Storage.SaveEventData() local r, e = Storage.TouchEvent(); if not r then return false, e end; Storage.TransmitEvent(); return true end
function Storage.LoadInventory(rec)
    rec = type(rec) == "table" and rec or {}
    if type(rec.i) ~= "table" then return Inventory.createVirtualInventory({ authority = "server", maxWeight = 500 }) end
    return Inventory.Serializer.deserialize(rec.i, { authority = "server", maxWeight = 500 })
end
function Storage.SaveInventory(rec, store)
    if type(rec) ~= "table" or not store then return false, "inventory_record_required" end
    local p, e = Inventory.Serializer.serialize(store); if not p then return false, e end
    rec.i = p; dirty.traders = true; return true
end

function Storage.SaveTraders()
    if not authority() then return false, "server_authority_required" end
    local ok, err = ioModule().saveTraders(Storage.GetData())
    if ok then dirty.traders = false end; return ok, err
end
function Storage.LoadTraders()
    if not authority() then return false, "server_authority_required" end
    local d, st = ioModule().loadTraders()
    if not d then return st == "missing", st end
    traderData = normTraders(d); dirty.traders = false; return true
end
function Storage.SaveMarketStore()
    if not authority() then return false, "server_authority_required" end
    local d, err = Storage.GetMarketData()
    if not d then return false, err end
    local ok, sErr = ioModule().saveMarkets(d)
    if ok then dirty.markets = false end; return ok, sErr
end
function Storage.LoadMarketStore()
    if not authority() then return false, "server_authority_required" end
    local d, st = ioModule().loadMarkets()
    if not d then return st == "missing", st end
    local n, err = normMarkets(d); if not n then return false, err end
    marketData = n; dirty.markets = false; return true
end
function Storage.SaveEventStore()
    if not authority() then return false, "server_authority_required" end
    local d, err = Storage.GetEventData()
    if not d then return false, err end
    local ok, sErr = ioModule().saveEvents(d)
    if ok then dirty.events = false end; return ok, sErr
end
function Storage.LoadEventStore()
    if not authority() then return false, "server_authority_required" end
    local d, st = ioModule().loadEvents()
    if not d then return st == "missing", st end
    local n, err = normEvents(d); if not n then return false, err end
    eventData = n; dirty.events = false; return true
end

function Storage.SaveAll(force)
    if not authority() or not ioModule().isAvailable() then return false end
    return ((not dirty.traders and not force) or Storage.SaveTraders() == true)
        and ((not dirty.markets and not force) or Storage.SaveMarketStore() == true)
        and ((not dirty.events and not force) or Storage.SaveEventStore() == true)
end
function Storage.LoadAll()
    if not authority() or not ioModule().isAvailable() then return false end
    Storage.LoadTraders(); Storage.LoadMarketStore(); Storage.LoadEventStore()
    return true
end
function Storage._applyProjection(args)
    if args.channel == "traders" then traderData = normTraders({ v = args.v, r = args.r, t = args.t })
    elseif args.channel == "markets" then local n = normMarkets(args); if n then marketData = n end
    elseif args.channel == "events" then local n = normEvents(args); if n then eventData = n end
    end
end
function Storage.Initialize()
    if authority() then
        if ioModule().isAvailable() then Storage.LoadAll() end
        Storage.GetData(); Storage.GetMarketData(); Storage.GetEventData()
        local s = syncModule(); s.MarkDirty("traders"); s.MarkDirty("markets"); s.MarkDirty("events")
    else
        Storage.GetData(); Storage.GetMarketData(); Storage.GetEventData()
        syncModule().RequestFromServer()
    end
    return traderData
end
function Storage.ResetForTests()
    traderData, marketData, eventData = nil, nil, nil
    dirty = { traders = false, markets = false, events = false }
    if StorageIO then StorageIO.resetRegistration() end
    if Sync then Sync.ResetForTests() end
end
if Events and not Storage._hooksInstalled then
    Storage._hooksInstalled = true
    if Events.OnInitGlobalModData and Events.OnInitGlobalModData.Add then Events.OnInitGlobalModData.Add(Storage.Initialize) end
    if Events.OnSave and Events.OnSave.Add then Events.OnSave.Add(function() Storage.SaveAll(false) end) end
    if Events.OnServerStartSaving and Events.OnServerStartSaving.Add then Events.OnServerStartSaving.Add(function() Storage.SaveAll(false) end) end
end
return Storage
