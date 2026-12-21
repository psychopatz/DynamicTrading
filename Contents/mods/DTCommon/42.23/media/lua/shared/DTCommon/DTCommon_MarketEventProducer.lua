-- Single, 100% registry-driven market event producer.
-- Iterates MarketEventRegistry.List() using declarative trigger specs:
--   item_flow | category_pressure | opportunity | custom
-- Zero hardcoded event-type branches, strict dt-market:* loop guard, and
-- automatic WantedOrders refresh when settlement events change.

DTCommon = DTCommon or {}

local Producer = DTCommon.MarketEventProducer or {}
DTCommon.MarketEventProducer = Producer

local MAX_ID_LENGTH = 192
local MAX_TIMESTAMP = 2147483647

Producer.VERSION = 3
Producer.NATIVE_PREFIX = "dt-market:"
Producer.LEGACY_PREFIX = "dt-market-condition:"
Producer.MAX_ACTIVE_PER_SETTLEMENT = 4
Producer.DURATION_HOURS = 12
Producer.ITEM_DURATION_HOURS = 24
Producer.COOLDOWN_HOURS = 12

local function _sortAsc(a, b) return tostring(a) < tostring(b) end

local function sortList(list)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then sorter(list, _sortAsc) else table.sort(list, _sortAsc) end
end

local function authority()
    local storage = DTCommon and DTCommon.Storage
    return storage and type(storage.IsAuthority) == "function"
        and storage.IsAuthority() == true
end

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge or value == -math.huge then
        return fallback
    end
    return value
end

local function clamp(value, low, high, fallback)
    return math.max(low, math.min(high, number(value, fallback)))
end

local function bounded(value, maximum)
    value = tostring(value or "")
    maximum = tonumber(maximum) or MAX_ID_LENGTH
    return #value > maximum and string.sub(value, 1, maximum) or value
end

local function hashInt(value)
    local result = 17
    local text = tostring(value or "")
    for index = 1, #text do
        result = (result * 31 + string.byte(text, index)) % MAX_TIMESTAMP
    end
    return math.abs(result)
end

local function compoundEventID(archetype, targetKey, settlementID)
    local base = Producer.NATIVE_PREFIX .. tostring(archetype) .. ":"
        .. tostring(targetKey) .. ":" .. tostring(settlementID)
    if #base <= MAX_ID_LENGTH then return base end
    return bounded(Producer.NATIVE_PREFIX .. tostring(archetype) .. ":"
        .. tostring(hashInt(targetKey .. "|" .. settlementID)) .. ":" .. bounded(settlementID, 64))
end

local function worldAge()
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if signals and type(signals.GetWorldAgeHours) == "function" then
        return clamp(signals.GetWorldAgeHours(), 0, MAX_TIMESTAMP, 0)
    end
    local getter = rawget(_G, "getGameTime")
    if type(getter) ~= "function" then return 0 end
    local ok, gt = pcall(getter)
    if not ok or not gt or type(gt.getWorldAgeHours) ~= "function" then return 0 end
    local okVal, val = pcall(gt.getWorldAgeHours, gt)
    return okVal and clamp(val, 0, MAX_TIMESTAMP, 0) or 0
end

local function resolveNow(options, market)
    options = type(options) == "table" and options or {}
    local now = options.now == nil and worldAge() or options.now
    now = clamp(now, 0, MAX_TIMESTAMP, 0)
    return math.max(now, number(market and market.lastUpdateAt, 0))
end

local function shouldBroadcastActor(options)
    local cfg = rawget(DTCommon, "Config")
    if cfg and type(cfg.ShouldBroadcastPlayerNamesInMarketNews) == "function" then
        return cfg.ShouldBroadcastPlayerNamesInMarketNews() == true
    end
    return type(options) == "table" and options.broadcastActorNames == true
end

local function marketSvc() return rawget(DTCommon, "SettlementMarket") end
local function eventsSvc() return rawget(DTCommon, "MarketEvents") end
local function registrySvc() return rawget(DTCommon, "MarketEventRegistry") end

function Producer.EventID(settlementID, archetype, targetKey)
    local id = bounded(settlementID)
    if id == "" then return nil end
    if archetype and targetKey then
        return compoundEventID(archetype, targetKey, id)
    end
    return compoundEventID("category_shortage", "Food", id)
end

function Producer.IsNativeEventID(eventID)
    local text = tostring(eventID or "")
    return string.sub(text, 1, #Producer.NATIVE_PREFIX) == Producer.NATIVE_PREFIX
        or string.sub(text, 1, #Producer.LEGACY_PREFIX) == Producer.LEGACY_PREFIX
end

local function clearByID(eid, ev, now)
    local evReg = eventsSvc()
    if not evReg then return nil, "market_event_registry_unavailable" end
    local startsAt = number(ev and ev.startsAt, now)
    local endedAt = math.max(startsAt, now)
    if type(evReg.RecordCooldown) == "function" and type(evReg.Remove) == "function" then
        local okCd, cdErr = evReg.RecordCooldown(eid, {
            type = ev and ev.type or "generic",
            startsAt = startsAt,
            endsAt = endedAt,
        })
        if not okCd then return nil, cdErr end
        evReg.Remove(eid)
        return ev
    end
    return evReg.Remove(eid)
end

local function onCooldown(eid, now, cooldownHours)
    local evReg = eventsSvc()
    if not evReg then return false end
    local cd = type(evReg.GetCooldown) == "function" and evReg.GetCooldown(eid) or nil
    local dur = tonumber(cooldownHours) or Producer.COOLDOWN_HOURS
    if cd and number(cd.endsAt, nil) and now < number(cd.endsAt, 0) + dur then
        return true
    end
    return false
end

local function shouldClearTrigger(arch, ev, market, flows, ctx)
    local trig = type(arch and arch.trigger) == "table" and arch.trigger or nil
    if not trig then return false end
    local targetKey = ev.params and ev.params.targetKey or nil
    if trig.kind == "item_flow" and targetKey then
        local f = tonumber(flows[targetKey]) or 0
        if trig.clearMax ~= nil and f <= trig.clearMax then return true end
        if trig.clearMin ~= nil and f >= trig.clearMin then return true end
    elseif trig.kind == "category_pressure" and targetKey then
        local cat = market.categories and market.categories[targetKey] or nil
        local sup = number(cat and cat.supply, 0.5)
        local dem = number(cat and cat.demand, 0.5)
        if trig.clearSupplyMin ~= nil and sup >= trig.clearSupplyMin then return true end
        if trig.clearDemandMax ~= nil and dem <= trig.clearDemandMax then return true end
        if trig.clearSupplyMax ~= nil and sup <= trig.clearSupplyMax then return true end
        if trig.clearDemandMin ~= nil and dem >= trig.clearDemandMin then return true end
    elseif trig.kind == "custom" and type(trig.shouldClear) == "function" then
        local ok, result = pcall(trig.shouldClear, ev, market, ctx)
        if ok and result == true then return true end
    end
    return false
end

local function matchItemFlowTrigger(trig, fVal)
    if trig.enterMin ~= nil and fVal >= trig.enterMin then return true end
    if trig.enterMax ~= nil and fVal <= trig.enterMax then return true end
    return false
end

local function matchCategoryTrigger(trig, sup, dem)
    local ok = true
    local hasBound = false
    if trig.enterSupplyMax ~= nil then hasBound = true; if sup > trig.enterSupplyMax then ok = false end end
    if trig.enterDemandMin ~= nil then hasBound = true; if dem < trig.enterDemandMin then ok = false end end
    if trig.enterSupplyMin ~= nil then hasBound = true; if sup < trig.enterSupplyMin then ok = false end end
    if trig.enterDemandMax ~= nil then hasBound = true; if dem > trig.enterDemandMax then ok = false end end
    return hasBound and ok
end

local function matchOpportunityTrigger(trig, settlementID, market, now, options)
    if trig.minWealth ~= nil and number(market.wealth, 0.5) < trig.minWealth then
        return false
    end
    local bucketHours = math.max(1, math.floor(tonumber(trig.bucketHours) or 72))
    local bucket = math.floor(now / bucketHours)
    local seed = tostring(options.worldSeed or "") .. "|" .. tostring(settlementID) .. "|" .. tostring(bucket)
    local chance = math.max(0, math.min(100, tonumber(trig.chancePercent) or 20))
    return (hashInt(seed) % 100) < chance
end

local function tryRegister(evReg, reg, arch, targetKey, id, now, activeByID, created, extra)
    local trig = type(arch.trigger) == "table" and arch.trigger or {}
    local eid = compoundEventID(arch.id, targetKey, id)
    if activeByID[eid] or onCooldown(eid, now, trig.cooldownHours) then
        return false
    end
    local dur = tonumber(trig.durationHours) or Producer.DURATION_HOURS
    local endsAt = math.min(MAX_TIMESTAMP, now + dur)
    local ev = reg.BuildEvent(arch.id, targetKey, eid, { kind = "settlement", id = id }, now, endsAt, extra)
    if ev and evReg.Register(eid, ev) then
        activeByID[eid] = ev
        created[#created + 1] = eid
        return true
    end
    return false
end

-- Single canonical registry-driven evaluator (S1).
function Producer.EvaluateSettlement(settlementID, options)
    local id = bounded(settlementID)
    local mSvc = marketSvc()
    local evReg = eventsSvc()
    local reg = registrySvc()
    if not authority() then return nil, "server_authority_required" end
    if id == "" then return nil, "settlement_id_required" end
    if not mSvc or type(mSvc.Get) ~= "function" then return nil, "market_service_unavailable" end
    if not evReg or type(evReg.Register) ~= "function" then return nil, "market_event_registry_unavailable" end
    if not reg or type(reg.List) ~= "function" then return nil, "market_event_definition_unavailable" end

    options = type(options) == "table" and options or {}
    local market, reason = mSvc.Get(id)
    if not market then return nil, reason end
    local now = resolveNow(options, market)
    local flows = type(market.itemFlows) == "table" and market.itemFlows or {}
    local activeList = (type(evReg.ListActive) == "function" and evReg.ListActive(id, nil, { now = now })) or {}
    local activeByID = {}
    local nativeList = {}
    for i = 1, #activeList do
        local ev = activeList[i]
        if ev and Producer.IsNativeEventID(ev.eventID) then
            nativeList[#nativeList + 1] = ev
            activeByID[ev.eventID] = ev
        end
    end
    local activeCount = #nativeList
    local created = {}
    local cleared = {}
    local ctx = { settlementID = id, now = now, options = options, flows = flows }

    -- 1. Hysteresis clearing across all registered archetypes
    for i = 1, #nativeList do
        local ev = nativeList[i]
        local arch = reg.Get(ev.type)
        if arch and shouldClearTrigger(arch, ev, market, flows, ctx) then
            clearByID(ev.eventID, ev, now)
            cleared[#cleared + 1] = ev.eventID
            activeByID[ev.eventID] = nil
            activeCount = activeCount - 1
        end
    end

    local actorHint = shouldBroadcastActor(options) and options.actorHint or nil
    local gateway = rawget(DTCommon, "MarketSenseGateway")
    local archetypes = reg.List()
    local flowKeys = {}
    for k in pairs(flows) do flowKeys[#flowKeys + 1] = k end
    sortList(flowKeys)
    local catKeys = {}
    for k in pairs(market.categories or {}) do catKeys[#catKeys + 1] = k end
    sortList(catKeys)

    -- 2. Evaluate item_flow triggers first (highest specificity)
    for ai = 1, #archetypes do
        if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
        local arch = archetypes[ai]
        local trig = type(arch.trigger) == "table" and arch.trigger or nil
        if trig and trig.kind == "item_flow" then
            for fi = 1, #flowKeys do
                if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
                local ft = flowKeys[fi]
                local fVal = tonumber(flows[ft]) or 0
                if matchItemFlowTrigger(trig, fVal) then
                    local meta = gateway and type(gateway.GetItemMeta) == "function" and gateway.GetItemMeta(ft) or nil
                    local label = (meta and meta.displayName)
                        or (gateway and type(gateway.GetDisplayName) == "function" and gateway.GetDisplayName(ft))
                        or nil
                    local subKey = (meta and meta.category and meta.subcategory)
                        and (meta.category .. "." .. meta.subcategory) or nil
                    local cause = (trig.enterMin ~= nil) and "player_dump" or "player_buyout"
                    if tryRegister(evReg, reg, arch, ft, id, now, activeByID, created, {
                        targetLabel = label,
                        subcategory = subKey,
                        cause = cause,
                        actorHint = actorHint,
                    }) then
                        activeCount = activeCount + 1
                    end
                end
            end
        end
    end

    -- 3. Evaluate custom & opportunity triggers
    for ai = 1, #archetypes do
        if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
        local arch = archetypes[ai]
        local trig = type(arch.trigger) == "table" and arch.trigger or nil
        if trig and trig.kind == "custom" and type(trig.evaluate) == "function" then
            local ok, matched, customTarget, customLabel = pcall(trig.evaluate, market, ctx)
            if ok and matched == true then
                local tk = tostring(customTarget or trig.targetKey or arch.id)
                local tl = customLabel or trig.targetLabel or tk
                if tryRegister(evReg, reg, arch, tk, id, now, activeByID, created, {
                    targetLabel = tl,
                    cause = arch.defaultCause,
                    actorHint = actorHint,
                }) then
                    activeCount = activeCount + 1
                end
            end
        elseif trig and trig.kind == "opportunity" then
            if matchOpportunityTrigger(trig, id, market, now, options) then
                local tk = tostring(trig.targetKey or arch.id)
                if tryRegister(evReg, reg, arch, tk, id, now, activeByID, created, {
                    targetLabel = trig.targetLabel or tk,
                    cause = arch.defaultCause,
                }) then
                    activeCount = activeCount + 1
                end
            end
        end
    end

    -- 4. Evaluate category_pressure triggers across all 13 categories
    for ai = 1, #archetypes do
        if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
        local arch = archetypes[ai]
        local trig = type(arch.trigger) == "table" and arch.trigger or nil
        if trig and trig.kind == "category_pressure" then
            for ci = 1, #catKeys do
                if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
                local catName = catKeys[ci]
                local cat = market.categories[catName]
                local sup = number(cat and cat.supply, 0.5)
                local dem = number(cat and cat.demand, 0.5)
                if matchCategoryTrigger(trig, sup, dem) then
                    if tryRegister(evReg, reg, arch, catName, id, now, activeByID, created, {
                        targetLabel = catName,
                        cause = arch.defaultCause,
                    }) then
                        activeCount = activeCount + 1
                    end
                end
            end
        end
    end

    -- 5. Auto-commit WantedOrders when settlement events change (S6/S8)
    if (#created > 0 or #cleared > 0) then
        local wanted = rawget(DTCommon, "WantedOrders")
        if wanted and type(wanted.GenerateForSettlement) == "function" then
            pcall(wanted.GenerateForSettlement, id, { now = now, commit = true })
        end
    end

    return {
        settlementID = id,
        now = now,
        activeCount = activeCount,
        created = created,
        cleared = cleared,
        changed = (#created > 0 or #cleared > 0),
    }
end

-- Legacy alias delegates to EvaluateSettlement so zero duplicate events can stack (S1).
function Producer.Evaluate(settlementID, options)
    local res, err = Producer.EvaluateSettlement(settlementID, options)
    if not res then return nil, err end
    res.eventID = res.created[1] or res.cleared[1] or Producer.EventID(settlementID)
    res.state = (res.created[1] and "condition_entered")
        or (res.cleared[1] and "cleared")
        or (res.activeCount > 0 and "active")
        or "neutral"
    return res
end

return Producer
