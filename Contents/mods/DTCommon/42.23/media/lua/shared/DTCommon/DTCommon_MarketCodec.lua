-- Binary PZS1 v2 shard codec for DynamicTrading settlement markets and events.
-- Persists treasuries, all 13 categories, interned itemFlows, wantedTags, and
-- typed interned events (with params). Includes clean v1 -> v2 reader upgrade.

DTCommon = DTCommon or {}
local MarketCodec = DTCommon.MarketCodec or {}
DTCommon.MarketCodec = MarketCodec

MarketCodec.MAX_COOLDOWNS = 256
MarketCodec.MAX_ITEM_FLOWS = 32
MarketCodec.MAX_WANTED_TAGS = 4
MarketCodec.SCALE_UNIT = 10000

local function _sortAsc(a, b) return a < b end

local function _sortCooldown(a, b)
    if a.endsAt == b.endsAt then return tostring(a.id) < tostring(b.id) end
    return a.endsAt < b.endsAt
end

local function sortList(list, cmp)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, cmp)
    else
        table.sort(list, cmp)
    end
end

local function worldCatalog()
    return PsychopatzCore and PsychopatzCore.WorldCatalog or nil
end

function MarketCodec.pruneCooldowns(cooldowns)
    local entries = {}
    for k, v in pairs(cooldowns or {}) do
        if type(v) == "table" then
            entries[#entries + 1] = { id = k, endsAt = tonumber(v.endsAt) or 0 }
        end
    end
    if #entries <= MarketCodec.MAX_COOLDOWNS then return 0 end
    sortList(entries, _sortCooldown)
    local drop = #entries - MarketCodec.MAX_COOLDOWNS
    for i = 1, drop do cooldowns[entries[i].id] = nil end
    return drop
end

function MarketCodec.writeMarkets(w, data)
    local sec = w:beginSection(2, 0)
    sec:writeU16(2)
    sec:writeU32(tonumber(data.revision) or 0)
    local keys = {}
    for k in pairs(data.markets or {}) do keys[#keys + 1] = tostring(k) end
    sortList(keys, _sortAsc)
    sec:writeU16(#keys)
    local wc = worldCatalog()
    for i = 1, #keys do
        local m = data.markets[keys[i]]
        sec:writeString(m.settlementID or keys[i])
        sec:writeInterned(m.profileID or "default")
        sec:writeU32(tonumber(m.revision) or 0)
        sec:writeF64(tonumber(m.lastUpdateAt) or 0)
        sec:writeScaledU16(tonumber(m.wealth) or 0.5, MarketCodec.SCALE_UNIT)
        local defaultTreasury = math.max(500, math.floor((tonumber(m.wealth) or 0.5) * 8000 + 0.5))
        sec:writeU32(math.max(0, math.floor(tonumber(m.treasury) or defaultTreasury)))
        local cKeys = {}
        for ck in pairs(m.categories or {}) do cKeys[#cKeys + 1] = tostring(ck) end
        sortList(cKeys, _sortAsc)
        sec:writeU8(#cKeys)
        for j = 1, #cKeys do
            local cat = m.categories[cKeys[j]]
            sec:writeInterned(cKeys[j])
            sec:writeScaledU16(tonumber(cat.supply) or 0.5, MarketCodec.SCALE_UNIT)
            sec:writeScaledU16(tonumber(cat.demand) or 0.5, MarketCodec.SCALE_UNIT)
        end
        -- Sparse itemFlows (interned via WorldCatalog.DOMAINS.ITEMS when available)
        local fKeys = {}
        for fk, fv in pairs(m.itemFlows or {}) do
            local num = type(fv) == "table" and tonumber(fv.flow or fv.f) or tonumber(fv)
            if type(fk) == "string" and fk ~= "" and num and math.abs(num) >= 0.05 then
                fKeys[#fKeys + 1] = fk
            end
        end
        sortList(fKeys, _sortAsc)
        local fCount = math.min(#fKeys, MarketCodec.MAX_ITEM_FLOWS)
        sec:writeU8(fCount)
        for j = 1, fCount do
            local fk = fKeys[j]
            local fv = m.itemFlows[fk]
            local num = type(fv) == "table" and (tonumber(fv.flow or fv.f) or 0) or (tonumber(fv) or 0)
            local catId = wc and type(wc.getId) == "function"
                and wc.DOMAINS and wc.getId(wc.DOMAINS.ITEMS, fk, true) or nil
            if catId then
                sec:writeU8(1)
                sec:writeU32(catId)
            else
                sec:writeU8(0)
                sec:writeInterned(fk)
            end
            sec:writeF64(num)
        end
        -- Bounded wantedTags
        local wanted = type(m.wantedTags) == "table" and m.wantedTags or {}
        local wCount = math.min(#wanted, MarketCodec.MAX_WANTED_TAGS)
        sec:writeU8(wCount)
        for j = 1, wCount do
            local wEntry = wanted[j]
            local sel = type(wEntry) == "table" and tostring(wEntry.selector or wEntry.tag or "") or tostring(wEntry or "")
            sec:writeInterned(sel)
        end
    end
end

function MarketCodec.readMarkets(r)
    local schemaVersion = r:readU16()
    local revision = r:readU32()
    local count = r:readU16()
    local markets = {}
    local isV2 = schemaVersion >= 2
    local wc = worldCatalog()
    for _ = 1, count do
        local sid = r:readString()
        local profileID = r:readInterned() or "default"
        local mRev = r:readU32()
        local lastAt = r:readF64()
        local wealth = r:readScaledU16(MarketCodec.SCALE_UNIT)
        local treasury = isV2 and r:readU32()
            or math.max(500, math.floor((wealth or 0.5) * 8000 + 0.5))
        local cCount = r:readU8()
        local cats = {}
        for _ = 1, cCount do
            local ck = r:readInterned()
            local sup = r:readScaledU16(MarketCodec.SCALE_UNIT)
            local dem = r:readScaledU16(MarketCodec.SCALE_UNIT)
            if ck then cats[ck] = { supply = sup, demand = dem } end
        end
        local itemFlows = {}
        local wantedTags = {}
        if isV2 then
            local fCount = r:readU8()
            for _ = 1, fCount do
                local tag = r:readU8()
                local fk
                if tag == 1 then
                    local catId = r:readU32()
                    fk = wc and type(wc.getValue) == "function"
                        and wc.DOMAINS and wc.getValue(wc.DOMAINS.ITEMS, catId) or nil
                else
                    fk = r:readInterned()
                end
                local fVal = r:readF64()
                if fk and fk ~= "" and math.abs(fVal) >= 0.05 then
                    itemFlows[fk] = fVal
                end
            end
            local wCount = r:readU8()
            for _ = 1, wCount do
                local sel = r:readInterned()
                if sel and sel ~= "" then wantedTags[#wantedTags + 1] = sel end
            end
        end
        markets[sid] = {
            schemaVersion = 2,
            settlementID = sid,
            profileID = profileID,
            revision = mRev,
            lastUpdateAt = lastAt,
            wealth = wealth,
            treasury = treasury,
            categories = cats,
            itemFlows = itemFlows,
            wantedTags = wantedTags,
        }
    end
    return { schemaVersion = 2, revision = revision, markets = markets }
end

function MarketCodec.writeEvents(w, data)
    MarketCodec.pruneCooldowns(data.conditionCooldowns)
    local sec = w:beginSection(2, 0)
    sec:writeU16(2)
    sec:writeU32(tonumber(data.revision) or 0)
    local keys = {}
    for k in pairs(data.events or {}) do keys[#keys + 1] = tostring(k) end
    sortList(keys, _sortAsc)
    sec:writeU16(#keys)
    for i = 1, #keys do
        local ev = data.events[keys[i]]
        sec:writeString(ev.eventID or keys[i])
        sec:writeInterned(ev.type or "generic")
        sec:writeF64(tonumber(ev.startsAt) or 0)
        if ev.endsAt ~= nil then
            sec:writeU8(1)
            sec:writeF64(tonumber(ev.endsAt) or 0)
        else
            sec:writeU8(0)
        end
        local scope = type(ev.scope) == "table" and ev.scope or {}
        sec:writeInterned(scope.kind or "global")
        if scope.id and scope.kind ~= "global" then
            sec:writeU8(1)
            sec:writeInterned(tostring(scope.id))
        else
            sec:writeU8(0)
        end
        local mods = type(ev.modifiers) == "table" and ev.modifiers or {}
        local mCount = math.min(#mods, 16)
        sec:writeU8(mCount)
        for j = 1, mCount do
            local m = mods[j]
            sec:writeInterned(tostring(m.marketTag or ""))
            sec:writeF64(tonumber(m.supplyDelta) or 0)
            sec:writeF64(tonumber(m.demandDelta) or 0)
            sec:writeF64(tonumber(m.availabilityMultiplier) or 1)
            sec:writeF64(tonumber(m.priceMultiplier) or 1)
        end
        if type(ev.presentation) == "table" then
            sec:writeU8(1)
            sec:writeInterned(ev.presentation.headlineKey or "")
            sec:writeInterned(ev.presentation.descriptionKey or "")
            sec:writeU8(math.max(0, math.min(5, math.floor(tonumber(ev.presentation.importance) or 0))))
        else
            sec:writeU8(0)
        end
        if type(ev.params) == "table" then
            sec:writeU8(1)
            sec:writeInterned(ev.params.targetKey or "")
            sec:writeInterned(ev.params.targetLabel or "")
            sec:writeInterned(ev.params.cause or "")
            sec:writeInterned(ev.params.actorHint or "")
        else
            sec:writeU8(0)
        end
    end
    local cdKeys = {}
    for ck in pairs(data.conditionCooldowns or {}) do cdKeys[#cdKeys + 1] = tostring(ck) end
    sortList(cdKeys, _sortAsc)
    sec:writeU16(#cdKeys)
    for i = 1, #cdKeys do
        local cd = data.conditionCooldowns[cdKeys[i]]
        sec:writeString(cdKeys[i])
        sec:writeInterned(tostring(cd.type or "generic"))
        sec:writeF64(tonumber(cd.startsAt) or 0)
        sec:writeF64(tonumber(cd.endsAt) or 0)
    end
end

function MarketCodec.readEvents(r)
    local schemaVersion = r:readU16()
    local revision = r:readU32()
    if schemaVersion < 2 then
        return {
            schemaVersion = 2,
            revision = revision,
            events = r:readValue() or {},
            conditionCooldowns = r:readValue() or {},
        }
    end
    local eCount = r:readU16()
    local events = {}
    for _ = 1, eCount do
        local eid = r:readString()
        local eType = r:readInterned() or "generic"
        local startsAt = r:readF64()
        local hasEnd = r:readU8()
        local endsAt = hasEnd == 1 and r:readF64() or nil
        local sKind = r:readInterned() or "global"
        local hasScopeId = r:readU8()
        local sId = hasScopeId == 1 and r:readInterned() or nil
        local mCount = r:readU8()
        local mods = {}
        for _ = 1, mCount do
            local tag = r:readInterned()
            local supD = r:readF64()
            local demD = r:readF64()
            local availM = r:readF64()
            local priceM = r:readF64()
            if tag and tag ~= "" then
                mods[#mods + 1] = {
                    marketTag = tag,
                    supplyDelta = supD,
                    demandDelta = demD,
                    availabilityMultiplier = availM,
                    priceMultiplier = priceM,
                }
            end
        end
        local presentation = nil
        if r:readU8() == 1 then
            local hk = r:readInterned()
            local dk = r:readInterned()
            local imp = r:readU8()
            presentation = {
                headlineKey = (hk ~= "" and hk or nil),
                descriptionKey = (dk ~= "" and dk or nil),
                importance = imp,
            }
        end
        local params = nil
        if r:readU8() == 1 then
            local tk = r:readInterned()
            local tl = r:readInterned()
            local cause = r:readInterned()
            local actor = r:readInterned()
            if (tk and tk ~= "") or (tl and tl ~= "") or (cause and cause ~= "") or (actor and actor ~= "") then
                params = {
                    targetKey = (tk ~= "" and tk or nil),
                    targetLabel = (tl ~= "" and tl or nil),
                    cause = (cause ~= "" and cause or nil),
                    actorHint = (actor ~= "" and actor or nil),
                }
            end
        end
        events[eid] = {
            schemaVersion = 2,
            eventID = eid,
            type = eType,
            startsAt = startsAt,
            endsAt = endsAt,
            scope = { kind = sKind, id = sId },
            modifiers = mods,
            presentation = presentation,
            params = params,
        }
    end
    local cdCount = r:readU16()
    local cooldowns = {}
    for _ = 1, cdCount do
        local cid = r:readString()
        local cType = r:readInterned() or "generic"
        local cStart = r:readF64()
        local cEnd = r:readF64()
        cooldowns[cid] = { type = cType, startsAt = cStart, endsAt = cEnd }
    end
    return {
        schemaVersion = 2,
        revision = revision,
        events = events,
        conditionCooldowns = cooldowns,
    }
end

return MarketCodec
