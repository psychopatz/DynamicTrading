-- ModStorage shard persistence I/O for DynamicTrading (worlds/<worldUuid>/trading/).
-- Isolated from DTCommon_Storage facade to keep every module focused and under token limits.

DTCommon = DTCommon or {}
local StorageIO = DTCommon.StorageIO or {}
DTCommon.StorageIO = StorageIO

local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local Backend = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local TraderCodec = require "DTCommon/DTCommon_TraderCodec"
local MarketCodec = require "DTCommon/DTCommon_MarketCodec"

StorageIO.STORE_TRADERS = "trading.traders"
StorageIO.STORE_TRADERS_META = "trading.traders_meta"
StorageIO.STORE_MARKETS = "trading.settlement_markets"
StorageIO.STORE_EVENTS = "trading.market_events"
StorageIO.SCHEMA_VERSION = 1

local registered = false

function StorageIO.resetRegistration()
    registered = false
end

function StorageIO.ensureRegistered()
    if registered and StoreManager.getStore(StorageIO.STORE_TRADERS) then return end
    registered = true
    if not StoreManager.getStore(StorageIO.STORE_TRADERS) then
        StoreManager.registerStore({
            storeId = StorageIO.STORE_TRADERS, namespace = "trading", scope = "world",
            baseName = "traders", bucketCount = TraderCodec.TRADER_BUCKETS, hotCold = true,
            priority = 40, schemaVersion = StorageIO.SCHEMA_VERSION,
        })
    end
    if not StoreManager.getStore(StorageIO.STORE_TRADERS_META) then
        StoreManager.registerStore({
            storeId = StorageIO.STORE_TRADERS_META, namespace = "trading", scope = "world",
            baseName = "traders_meta", priority = 41, schemaVersion = StorageIO.SCHEMA_VERSION,
        })
    end
    if not StoreManager.getStore(StorageIO.STORE_MARKETS) then
        StoreManager.registerStore({
            storeId = StorageIO.STORE_MARKETS, namespace = "trading", scope = "world",
            baseName = "settlement_markets", priority = 42, schemaVersion = StorageIO.SCHEMA_VERSION,
        })
    end
    if not StoreManager.getStore(StorageIO.STORE_EVENTS) then
        StoreManager.registerStore({
            storeId = StorageIO.STORE_EVENTS, namespace = "trading", scope = "world",
            baseName = "market_events", priority = 43, schemaVersion = StorageIO.SCHEMA_VERSION,
        })
    end
end

function StorageIO.registerSaveCallback(fn)
    if type(StoreManager.registerSaveCallback) == "function" then
        StoreManager.registerSaveCallback("trading.all", fn)
    end
end

function StorageIO.isAvailable()
    return Backend.isAvailable()
end

function StorageIO.saveTraders(data)
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    TraderCodec.pruneRetiredTraders(data.t)

    local coldB, hotB, activeMask = {}, {}, 0
    for id, rec in pairs(data.t) do
        if type(rec) == "table" then
            local b = TraderCodec.bucketForTrader(id)
            if not coldB[b] then
                coldB[b], hotB[b] = {}, {}
                activeMask = activeMask + (2 ^ b)
            end
            local cold, hot = TraderCodec.splitTrader(id, rec)
            coldB[b][#coldB[b] + 1] = cold
            hotB[b][#hotB[b] + 1] = hot
        end
    end
    local skipOpts = { skipIfUnchanged = true }
    local function sortById(a, b) return tostring(a.id) < tostring(b.id) end
    for b = 0, TraderCodec.TRADER_BUCKETS - 1 do
        if coldB[b] then
            local cList, hList = coldB[b], hotB[b]
            table.sort(cList, sortById)
            table.sort(hList, sortById)
            local okC, errC = StoreManager.commitShard(StorageIO.STORE_TRADERS, "cold", b, function(w)
                TraderCodec.writeColdBucket(w, cList)
            end, skipOpts)
            if not okC then return false, errC end
            local okH, errH = StoreManager.commitShard(StorageIO.STORE_TRADERS, "hot", b, function(w)
                TraderCodec.writeHotBucket(w, hList)
            end, skipOpts)
            if not okH then return false, errH end
        end
    end
    return StoreManager.commitShard(StorageIO.STORE_TRADERS_META, nil, nil, function(w)
        local sec = w:beginSection(1, 0)
        sec:writeU16(data.v); sec:writeU32(data.r); sec:writeU16(activeMask)
        sec:writeValue(data.obligations); sec:writeValue(data.contracts); sec:writeValue(data.debts)
    end, skipOpts)
end

function StorageIO.loadTraders()
    if not Backend.isAvailable() then return nil, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return nil, mErr end
    local meta, st = StoreManager.loadShard(StorageIO.STORE_TRADERS_META, nil, nil, function(r)
        return {
            v = r:readU16(), r = r:readU32(), mask = r:readU16(),
            obligations = r:readValue(), contracts = r:readValue(), debts = r:readValue(),
        }
    end)
    if not meta then return nil, st end
    local traders = {}
    for b = 0, TraderCodec.TRADER_BUCKETS - 1 do
        if P.band32(meta.mask, 2 ^ b) ~= 0 then
            local cList = StoreManager.loadShard(StorageIO.STORE_TRADERS, "cold", b, TraderCodec.readColdBucket)
            local hMap = StoreManager.loadShard(StorageIO.STORE_TRADERS, "hot", b, TraderCodec.readHotBucket)
            if type(cList) == "table" then
                for i = 1, #cList do
                    local c = cList[i]
                    if type(c) == "table" and c.id then
                        traders[c.id] = TraderCodec.mergeTrader(c, hMap and hMap[c.id] or nil)
                    end
                end
            end
        end
    end
    return {
        v = meta.v, r = meta.r, t = traders,
        obligations = meta.obligations, contracts = meta.contracts, debts = meta.debts,
    }
end

function StorageIO.saveMarkets(data)
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    return StoreManager.commitShard(StorageIO.STORE_MARKETS, nil, nil, function(w)
        MarketCodec.writeMarkets(w, data)
    end, { skipIfUnchanged = true })
end

function StorageIO.loadMarkets()
    if not Backend.isAvailable() then return nil, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return nil, mErr end
    return StoreManager.loadShard(StorageIO.STORE_MARKETS, nil, nil, MarketCodec.readMarkets)
end

function StorageIO.saveEvents(data)
    if not Backend.isAvailable() then return false, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return false, mErr end
    return StoreManager.commitShard(StorageIO.STORE_EVENTS, nil, nil, function(w)
        MarketCodec.writeEvents(w, data)
    end, { skipIfUnchanged = true })
end

function StorageIO.loadEvents()
    if not Backend.isAvailable() then return nil, "storage_unavailable" end
    StorageIO.ensureRegistered()
    local uuid, mErr = StoreManager.ensureWorldMounted()
    if not uuid then return nil, mErr end
    return StoreManager.loadShard(StorageIO.STORE_EVENTS, nil, nil, MarketCodec.readEvents)
end

return StorageIO
