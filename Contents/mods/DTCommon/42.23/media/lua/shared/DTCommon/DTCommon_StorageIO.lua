-- ModStorage shard persistence I/O for DynamicTrading (worlds/<worldUuid>/trading/).
-- Tracks dirty trader buckets so checkpoints only encode and commit mutated shards.

DTCommon = DTCommon or {}
local S = DTCommon.StorageIO or {}
DTCommon.StorageIO = S

local SM = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local BE = require "PsychopatzCore/Storage/PsychopatzStorageBackend"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local TC = require "DTCommon/DTCommon_TraderCodec"
local MC = require "DTCommon/DTCommon_MarketCodec"

S.STORE_TRADERS = "trading.traders"
S.STORE_TRADERS_META = "trading.traders_meta"
S.STORE_MARKETS = "trading.settlement_markets"
S.STORE_EVENTS = "trading.market_events"
S.SCHEMA_VERSION = 1

local reg = false
local d = { full = true, cold = 0, hot = 0, meta = true, mask = 0 }

local function setBit(m, b) local v = 2 ^ b; return P.band32(m, v) == 0 and (m + v) or m end
local function hasBit(m, b) return P.band32(m, 2 ^ b) ~= 0 end
local function sortById(a, b) return tostring(a.id) < tostring(b.id) end

function S.resetDirty() d.full, d.cold, d.hot, d.meta, d.mask = true, 0, 0, true, 0 end
function S.markAllTradersDirty() d.full, d.meta = true, true end

function S.markTraderDirty(traderId, tier)
    if traderId == nil then S.markAllTradersDirty(); return end
    local b = TC.bucketForTrader(tostring(traderId))
    if tier == "hot" then d.hot = setBit(d.hot, b)
    elseif tier == "cold" then d.cold = setBit(d.cold, b)
    else d.cold = setBit(d.cold, b); d.hot = setBit(d.hot, b) end
    d.meta = true
end

local function onUnmount()
    S.resetDirty()
    local storage = DTCommon and DTCommon.Storage or nil
    if storage and type(storage.ResetSession) == "function" then
        storage.ResetSession()
    end
end

function S.resetRegistration() reg = false; S.resetDirty() end

function S.ensureRegistered()
    if reg and SM.getStore(S.STORE_TRADERS) then return end
    reg = true
    local defs = {
        { storeId = S.STORE_TRADERS, namespace = "trading", scope = "world", baseName = "traders",
          bucketCount = TC.TRADER_BUCKETS, hotCold = true, priority = 40, schemaVersion = S.SCHEMA_VERSION },
        { storeId = S.STORE_TRADERS_META, namespace = "trading", scope = "world", baseName = "traders_meta",
          priority = 41, schemaVersion = S.SCHEMA_VERSION },
        { storeId = S.STORE_MARKETS, namespace = "trading", scope = "world", baseName = "settlement_markets",
          priority = 42, schemaVersion = S.SCHEMA_VERSION },
        { storeId = S.STORE_EVENTS, namespace = "trading", scope = "world", baseName = "market_events",
          priority = 43, schemaVersion = S.SCHEMA_VERSION },
    }
    for i = 1, #defs do
        if not SM.getStore(defs[i].storeId) then SM.registerStore(defs[i]) end
    end
    if type(SM.registerUnmountCallback) == "function" then
        SM.registerUnmountCallback("trading.storage", onUnmount)
    end
end

function S.registerSaveCallback(fn)
    if type(SM.registerSaveCallback) == "function" then SM.registerSaveCallback("trading.all", fn) end
end
function S.isAvailable() return BE.isAvailable() end

local function ready()
    if not BE.isAvailable() then return false, "storage_unavailable" end
    S.ensureRegistered()
    local uuid, err = SM.ensureWorldMounted()
    if not uuid then return false, err end
    return true
end

function S.saveTraders(data, forceFull)
    local okR, rErr = ready(); if not okR then return false, rErr end
    if TC.pruneRetiredTraders(data.t) > 0 then d.full, d.meta = true, true end
    local full = forceFull == true or d.full
    if not full and d.cold == 0 and d.hot == 0 and not d.meta then return true end

    local coldB, hotB, seen, mask = {}, {}, {}, 0
    for id, rec in pairs(data.t) do
        if type(rec) == "table" then
            local b = TC.bucketForTrader(id)
            if not seen[b] then seen[b] = true; mask = mask + (2 ^ b) end
            local needC, needH = full or hasBit(d.cold, b), full or hasBit(d.hot, b)
            if needC or needH then
                local cold, hot = TC.splitTrader(id, rec)
                if needC then coldB[b] = coldB[b] or {}; coldB[b][#coldB[b] + 1] = cold end
                if needH then hotB[b] = hotB[b] or {}; hotB[b][#hotB[b] + 1] = hot end
            end
        end
    end
    local skip = { skipIfUnchanged = true }
    for b = 0, TC.TRADER_BUCKETS - 1 do
        if seen[b] and coldB[b] then
            local cList = coldB[b]; PC_Util.sort(cList, sortById)
            local ok, err = SM.commitShard(S.STORE_TRADERS, "cold", b, function(w) TC.writeColdBucket(w, cList) end, skip)
            if not ok then return false, err end
        end
        if seen[b] and hotB[b] then
            local hList = hotB[b]; PC_Util.sort(hList, sortById)
            local ok, err = SM.commitShard(S.STORE_TRADERS, "hot", b, function(w) TC.writeHotBucket(w, hList) end, skip)
            if not ok then return false, err end
        end
    end
    if full or d.meta or mask ~= d.mask then
        local ok, err = SM.commitShard(S.STORE_TRADERS_META, nil, nil, function(w)
            local sec = w:beginSection(1, 0)
            sec:writeU16(data.v); sec:writeU32(data.r); sec:writeU16(mask)
            sec:writeValue(data.obligations); sec:writeValue(data.contracts); sec:writeValue(data.debts)
        end, skip)
        if not ok then return false, err end
    end
    d.full, d.cold, d.hot, d.meta, d.mask = false, 0, 0, false, mask
    return true
end

function S.loadTraders()
    local okR, rErr = ready(); if not okR then return nil, rErr end
    local meta, st = SM.loadShard(S.STORE_TRADERS_META, nil, nil, function(r)
        return {
            v = r:readU16(), r = r:readU32(), mask = r:readU16(),
            obligations = r:readValue(), contracts = r:readValue(), debts = r:readValue(),
        }
    end)
    if not meta then return nil, st end
    local traders = {}
    for b = 0, TC.TRADER_BUCKETS - 1 do
        if hasBit(meta.mask, b) then
            local cList = SM.loadShard(S.STORE_TRADERS, "cold", b, TC.readColdBucket)
            local hMap = SM.loadShard(S.STORE_TRADERS, "hot", b, TC.readHotBucket)
            if type(cList) == "table" then
                for i = 1, #cList do
                    local c = cList[i]
                    if type(c) == "table" and c.id then traders[c.id] = TC.mergeTrader(c, hMap and hMap[c.id] or nil) end
                end
            end
        end
    end
    d.full, d.cold, d.hot, d.meta, d.mask = false, 0, 0, false, meta.mask
    return {
        v = meta.v, r = meta.r, t = traders,
        obligations = meta.obligations, contracts = meta.contracts, debts = meta.debts,
    }
end

function S.saveMarkets(data)
    local okR, rErr = ready(); if not okR then return false, rErr end
    return SM.commitShard(S.STORE_MARKETS, nil, nil, function(w) MC.writeMarkets(w, data) end, { skipIfUnchanged = true })
end
function S.loadMarkets()
    local okR, rErr = ready(); if not okR then return nil, rErr end
    return SM.loadShard(S.STORE_MARKETS, nil, nil, MC.readMarkets)
end
function S.saveEvents(data)
    local okR, rErr = ready(); if not okR then return false, rErr end
    return SM.commitShard(S.STORE_EVENTS, nil, nil, function(w) MC.writeEvents(w, data) end, { skipIfUnchanged = true })
end
function S.loadEvents()
    local okR, rErr = ready(); if not okR then return nil, rErr end
    return SM.loadShard(S.STORE_EVENTS, nil, nil, MC.readEvents)
end

return S
