-- Binary shard codec and hot/cold splitter for DynamicTrading traders.
-- Uses PsychopatzInventoryBinaryCodec + WorldCatalog (ITEMS) and caps retired traders.

DTCommon = DTCommon or {}
local TraderCodec = DTCommon.TraderCodec or {}
DTCommon.TraderCodec = TraderCodec

local InvBinary = require "PsychopatzCore/Storage/PsychopatzInventoryBinaryCodec"
local WorldCatalog = require "PsychopatzCore/Storage/PsychopatzWorldCatalog"
local P = require "PsychopatzCore/Storage/PsychopatzBinaryPrimitives"

TraderCodec.TRADER_BUCKETS = 8
TraderCodec.MAX_RETIRED_TRADERS = 64

local COLD_CA = {
    "schemaVersion", "actorID", "homeSettlementID", "worldManaged", "worldRole",
    "relationshipPricing", "priceBias", "returnProviderID", "specialtyID", "targetBudget",
}
local HOT_CA = {
    "available", "availabilityReason", "provider", "providerState",
    "providerLeaseID", "providerBodyID", "providerRevision",
    "currentSettlementID", "lastSettlementID", "destinationSettlementID",
    "originSettlementID", "lifecycleState", "journeyID", "journeyState",
    "cooldownUntil", "worldRevision", "visitCount", "lastVisitAt",
    "lastVisitID", "recentVisitIDs", "retiredAt", "lastRestockAt",
}

local function _sortRetired(a, b)
    if a.at == b.at then return tostring(a.id) < tostring(b.id) end
    return a.at < b.at
end

local function copyKeys(src, dst, keys)
    for i = 1, #keys do
        local k = keys[i]
        if src[k] ~= nil then dst[k] = src[k] end
    end
end

local function hasActiveObligation(rec)
    for _, key in ipairs({ "obligations", "contracts", "debts" }) do
        local bucket = rec[key]
        if type(bucket) == "table" then
            for _, entry in pairs(bucket) do
                if type(entry) == "table" then
                    local st = type(entry.status) == "string" and string.lower(entry.status) or ""
                    if entry.active == true or st == "active" or st == "open" then return true end
                end
            end
        end
    end
    return false
end

function TraderCodec.pruneRetiredTraders(traders)
    local retired = {}
    for id, rec in pairs(traders or {}) do
        if type(rec) == "table" and type(rec.ca) == "table"
            and (rec.ca.lifecycleState == "retired" or rec.ca.availabilityReason == "actor_retired")
            and not hasActiveObligation(rec)
        then
            retired[#retired + 1] = { id = id, at = tonumber(rec.ca.retiredAt) or 0 }
        end
    end
    if #retired <= TraderCodec.MAX_RETIRED_TRADERS then return 0 end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(retired, _sortRetired)
    else
        table.sort(retired, _sortRetired)
    end
    local drop = #retired - TraderCodec.MAX_RETIRED_TRADERS
    for i = 1, drop do traders[retired[i].id] = nil end
    return drop
end

function TraderCodec.splitTrader(id, rec)
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local restock = type(ca.restock) == "table" and ca.restock or {}
    local restockItems = {}
    if type(restock.items) == "table" then
        for i = 1, #restock.items do
            local it = restock.items[i]
            if type(it) == "table" and type(it.fullType) == "string" and it.fullType ~= "" then
                local catId = WorldCatalog.getId(WorldCatalog.DOMAINS.ITEMS, it.fullType, true)
                restockItems[#restockItems + 1] = {
                    catId = catId, fullType = catId and nil or it.fullType,
                    quantity = tonumber(it.quantity) or 1,
                }
            end
        end
    end
    local coldCA, hotCA = {}, {}
    copyKeys(ca, coldCA, COLD_CA)
    coldCA.schemaVersion = coldCA.schemaVersion or 1
    coldCA.restockIntervalHours = restock.intervalHours or 48
    coldCA.restockEarnedOnly = restock.earnedOnly ~= false
    copyKeys(ca, hotCA, HOT_CA)
    hotCA.restockNextAt = restock.nextAt or 0
    hotCA.restockLastAt = restock.lastAt or 0
    hotCA.restockCount = restock.count or 0
    local cold = {
        id = id, n = rec.n, r = rec.r, c = rec.c, g = rec.g, l = rec.l,
        m = rec.m or {}, a = rec.a, sp = rec.sp, tb = rec.tb, ca = coldCA,
    }
    local hot = {
        id = id, b = rec.b or 0, s = rec.s or "READY", v = rec.v or 1, p = rec.p, i = rec.i,
        fluidReserves = rec.fluidReserves,
        lastRestockAt = rec.lastRestockAt,
        obligations = rec.obligations, contracts = rec.contracts, debts = rec.debts, ca = hotCA,
    }
    return cold, hot
end

function TraderCodec.mergeTrader(cold, hot)
    local cca = type(cold.ca) == "table" and cold.ca or {}
    local hca = type(hot and hot.ca) == "table" and hot.ca or {}
    local items = {}
    if type(cca.restockItems) == "table" then
        for i = 1, #cca.restockItems do
            local it = cca.restockItems[i]
            local ft = it.catId and WorldCatalog.getValue(WorldCatalog.DOMAINS.ITEMS, it.catId) or it.fullType
            if ft then items[#items + 1] = { fullType = ft, quantity = it.quantity or 1 } end
        end
    end
    local ca = { schemaVersion = cca.schemaVersion or 1 }
    copyKeys(cca, ca, COLD_CA)
    copyKeys(hca, ca, HOT_CA)
    ca.restock = {
        intervalHours = cca.restockIntervalHours or 48,
        earnedOnly = cca.restockEarnedOnly ~= false,
        items = items,
        nextAt = hca.restockNextAt or 0, lastAt = hca.restockLastAt or 0,
        count = hca.restockCount or 0,
    }
    return {
        n = cold.n, r = cold.r, c = cold.c, g = cold.g, l = cold.l, m = cold.m or {}, a = cold.a,
        sp = cold.sp or cca.specialtyID,
        tb = cold.tb or cca.targetBudget,
        b = hot and hot.b or 0, s = hot and hot.s or "READY", v = hot and hot.v or 1,
        p = hot and hot.p or nil, i = hot and hot.i or nil,
        fluidReserves = hot and hot.fluidReserves or nil,
        lastRestockAt = hot and (hot.lastRestockAt or hca.lastRestockAt) or nil,
        obligations = hot and hot.obligations or nil,
        contracts = hot and hot.contracts or nil,
        debts = hot and hot.debts or nil,
        ca = ca,
    }
end

function TraderCodec.writeColdBucket(w, list)
    local sec = w:beginSection(1, 0)
    sec:writeU16(#list)
    for i = 1, #list do sec:writeValue(list[i]) end
end

function TraderCodec.readColdBucket(r)
    local count = r:readU16()
    local list = {}
    for i = 1, count do list[i] = r:readValue() end
    return list
end

function TraderCodec.writeHotBucket(w, list)
    local sec = w:beginSection(1, 0)
    sec:writeU16(#list)
    for i = 1, #list do
        local h = list[i]
        sec:writeString(h.id)
        local inv = h.i
        h.i = nil
        sec:writeValue(h)
        h.i = inv
        if type(inv) == "table" and inv[1] ~= nil then
            sec:writeU8(1)
            InvBinary.writeInventory(sec, inv)
        elseif inv ~= nil then
            sec:writeU8(2)
            sec:writeValue(inv)
        else
            sec:writeU8(0)
        end
    end
end

function TraderCodec.readHotBucket(r)
    local count = r:readU16()
    local map = {}
    for _ = 1, count do
        local id = r:readString()
        local h = r:readValue() or {}
        local invTag = r:readU8()
        if invTag == 1 then h.i = InvBinary.readInventory(r)
        elseif invTag == 2 then h.i = r:readValue() end
        map[id] = h
    end
    return map
end

function TraderCodec.bucketForTrader(traderID)
    return P.bucketIndex(traderID, TraderCodec.TRADER_BUCKETS)
end

return TraderCodec
