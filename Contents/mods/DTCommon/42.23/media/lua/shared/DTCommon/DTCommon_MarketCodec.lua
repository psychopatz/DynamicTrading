-- Binary shard codec for DynamicTrading settlement markets and market events
-- (with separate bounded LRU conditionCooldowns to prevent 128-event saturation).

local function _sortAsc(a, b) return a < b end
DTCommon = DTCommon or {}
local MarketCodec = DTCommon.MarketCodec or {}
DTCommon.MarketCodec = MarketCodec

MarketCodec.MAX_COOLDOWNS = 256
MarketCodec.SCALE_UNIT = 10000

function MarketCodec.pruneCooldowns(cooldowns)
    local entries = {}
    for k, v in pairs(cooldowns or {}) do
        if type(v) == "table" then
            entries[#entries + 1] = { id = k, endsAt = tonumber(v.endsAt) or 0 }
        end
    end
    if #entries <= MarketCodec.MAX_COOLDOWNS then return 0 end
    table.sort(entries, function(a, b)
        if a.endsAt == b.endsAt then return tostring(a.id) < tostring(b.id) end
        return a.endsAt < b.endsAt
    end)
    local drop = #entries - MarketCodec.MAX_COOLDOWNS
    for i = 1, drop do cooldowns[entries[i].id] = nil end
    return drop
end

function MarketCodec.writeMarkets(w, data)
    local sec = w:beginSection(1, 0)
    sec:writeU16(tonumber(data.schemaVersion) or 1)
    sec:writeU32(tonumber(data.revision) or 0)
    local keys = {}
    for k in pairs(data.markets or {}) do keys[#keys + 1] = tostring(k) end
    table.sort(keys, _sortAsc)
    sec:writeU16(#keys)
    for i = 1, #keys do
        local m = data.markets[keys[i]]
        sec:writeString(m.settlementID or keys[i])
        sec:writeInterned(m.profileID or "default")
        sec:writeU32(tonumber(m.revision) or 0)
        sec:writeF64(tonumber(m.lastUpdateAt) or 0)
        sec:writeScaledU16(tonumber(m.wealth) or 0.5, MarketCodec.SCALE_UNIT)
        local cKeys = {}
        for ck in pairs(m.categories or {}) do cKeys[#cKeys + 1] = tostring(ck) end
        table.sort(cKeys, _sortAsc)
        sec:writeU8(#cKeys)
        for j = 1, #cKeys do
            local cat = m.categories[cKeys[j]]
            sec:writeInterned(cKeys[j])
            sec:writeScaledU16(tonumber(cat.supply) or 0.5, MarketCodec.SCALE_UNIT)
            sec:writeScaledU16(tonumber(cat.demand) or 0.5, MarketCodec.SCALE_UNIT)
        end
    end
end

function MarketCodec.readMarkets(r)
    local schemaVersion = r:readU16()
    local revision = r:readU32()
    local count = r:readU16()
    local markets = {}
    for _ = 1, count do
        local sid = r:readString()
        local profileID = r:readInterned() or "default"
        local mRev = r:readU32()
        local lastAt = r:readF64()
        local wealth = r:readScaledU16(MarketCodec.SCALE_UNIT)
        local cCount = r:readU8()
        local cats = {}
        for _ = 1, cCount do
            local ck = r:readInterned()
            local sup = r:readScaledU16(MarketCodec.SCALE_UNIT)
            local dem = r:readScaledU16(MarketCodec.SCALE_UNIT)
            if ck then cats[ck] = { supply = sup, demand = dem } end
        end
        markets[sid] = {
            schemaVersion = 1, settlementID = sid, profileID = profileID,
            revision = mRev, lastUpdateAt = lastAt, wealth = wealth, categories = cats,
        }
    end
    return { schemaVersion = schemaVersion, revision = revision, markets = markets }
end

function MarketCodec.writeEvents(w, data)
    MarketCodec.pruneCooldowns(data.conditionCooldowns)
    local sec = w:beginSection(1, 0)
    sec:writeU16(tonumber(data.schemaVersion) or 1)
    sec:writeU32(tonumber(data.revision) or 0)
    sec:writeValue(data.events or {})
    sec:writeValue(data.conditionCooldowns or {})
end

function MarketCodec.readEvents(r)
    return {
        schemaVersion = r:readU16(),
        revision = r:readU32(),
        events = r:readValue() or {},
        conditionCooldowns = r:readValue() or {},
    }
end

return MarketCodec
