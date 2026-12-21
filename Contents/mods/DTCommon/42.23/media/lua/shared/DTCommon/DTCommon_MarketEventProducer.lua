-- Parameterized settlement market event producer.
-- Preserves legacy Evaluate() for food_shortage / agricultural_surplus while
-- adding EvaluateSettlement() with compound IDs (max 4 concurrent native
-- events/settlement) for item_glut, item_shortage, category_shortage,
-- category_surplus, and trade_windfall. Strict dt-market:* loop guard.

DTCommon = DTCommon or {}

local Producer = DTCommon.MarketEventProducer or {}
DTCommon.MarketEventProducer = Producer

local Market = DTCommon.SettlementMarket
local Events = DTCommon.MarketEvents
local Definitions = DTCommon.MarketEventDefinitions
local MAX_ID_LENGTH = 192
local MAX_TIMESTAMP = 2147483647

Producer.VERSION = 2
Producer.NATIVE_PREFIX = "dt-market:"
Producer.LEGACY_PREFIX = "dt-market-condition:"
Producer.MAX_ACTIVE_PER_SETTLEMENT = 4
Producer.DURATION_HOURS = 12
Producer.ITEM_DURATION_HOURS = 24
Producer.COOLDOWN_HOURS = 12
Producer.ITEM_GLUT_ENTER = 3.0
Producer.ITEM_GLUT_CLEAR = 1.2
Producer.ITEM_SHORTAGE_ENTER = -2.5
Producer.ITEM_SHORTAGE_CLEAR = -1.0
Producer.SHORTAGE_ENTER_SUPPLY = 0.25
Producer.SHORTAGE_ENTER_DEMAND = 0.70
Producer.SHORTAGE_CLEAR_SUPPLY = 0.45
Producer.SHORTAGE_CLEAR_DEMAND = 0.55
Producer.SURPLUS_ENTER_SUPPLY = 0.75
Producer.SURPLUS_ENTER_DEMAND = 0.35
Producer.SURPLUS_CLEAR_SUPPLY = 0.60
Producer.SURPLUS_CLEAR_DEMAND = 0.45

local function _sortAsc(a, b) return a < b end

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

local function hash(value)
    local result = 17
    for index = 1, #value do
        result = (result * 31 + string.byte(value, index)) % MAX_TIMESTAMP
    end
    return tostring(result)
end

local function legacyEventID(settlementID)
    local id = bounded(settlementID)
    return bounded(Producer.LEGACY_PREFIX .. hash(id) .. ":" .. bounded(id, 96))
end

local function compoundEventID(archetype, targetKey, settlementID)
    local base = Producer.NATIVE_PREFIX .. tostring(archetype) .. ":"
        .. tostring(targetKey) .. ":" .. tostring(settlementID)
    if #base <= MAX_ID_LENGTH then return base end
    return bounded(Producer.NATIVE_PREFIX .. tostring(archetype) .. ":"
        .. hash(targetKey .. "|" .. settlementID) .. ":" .. bounded(settlementID, 64))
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

local function isActive(event, now)
    if type(event) ~= "table" then return false end
    local startsAt = number(event.startsAt, 0)
    local endsAt = number(event.endsAt, nil)
    if now < startsAt then return false end
    return endsAt == nil or now < endsAt
end

local function shouldBroadcastActor(options)
    local cfg = rawget(DTCommon, "Config")
    if cfg and type(cfg.ShouldBroadcastPlayerNamesInMarketNews) == "function" then
        return cfg.ShouldBroadcastPlayerNamesInMarketNews() == true
    end
    return type(options) == "table" and options.broadcastActorNames == true
end

local function legacyDefinitionFor(eventType)
    local defs = Definitions or rawget(DTCommon, "MarketEventDefinitions")
    if not defs then return nil end
    if eventType == "food_shortage" then return defs.FOOD_SHORTAGE end
    if eventType == "agricultural_surplus" then return defs.AGRICULTURAL_SURPLUS end
    return nil
end

local function conditionForFood(food)
    local supply = number(food and food.supply, 0.5)
    local demand = number(food and food.demand, 0.5)
    if supply <= Producer.SHORTAGE_ENTER_SUPPLY and demand >= Producer.SHORTAGE_ENTER_DEMAND then
        return "food_shortage"
    end
    if supply >= Producer.SURPLUS_ENTER_SUPPLY and demand <= Producer.SURPLUS_ENTER_DEMAND then
        return "agricultural_surplus"
    end
    return nil
end

local function clearFoodCondition(eventType, food)
    local supply = number(food and food.supply, 0.5)
    local demand = number(food and food.demand, 0.5)
    if eventType == "food_shortage" then
        return supply >= Producer.SHORTAGE_CLEAR_SUPPLY or demand <= Producer.SHORTAGE_CLEAR_DEMAND
    end
    if eventType == "agricultural_surplus" then
        return supply <= Producer.SURPLUS_CLEAR_SUPPLY or demand >= Producer.SURPLUS_CLEAR_DEMAND
    end
    return true
end

local function marketSvc() return Market or rawget(DTCommon, "SettlementMarket") end
local function eventsSvc() return Events or rawget(DTCommon, "MarketEvents") end
local function defsSvc() return Definitions or rawget(DTCommon, "MarketEventDefinitions") end

function Producer.EventID(settlementID, archetype, targetKey)
    local id = bounded(settlementID)
    if id == "" then return nil end
    if archetype and targetKey then
        return compoundEventID(archetype, targetKey, id)
    end
    return legacyEventID(id)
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

local function onCooldown(eid, now)
    local evReg = eventsSvc()
    if not evReg then return false end
    local cd = type(evReg.GetCooldown) == "function" and evReg.GetCooldown(eid) or nil
    if cd and number(cd.endsAt, nil) and now < number(cd.endsAt, 0) + Producer.COOLDOWN_HOURS then
        return true
    end
    return false
end

local function countNativeForSettlement(settlementID, now)
    local evReg = eventsSvc()
    if not evReg or type(evReg.ListActive) ~= "function" then return 0, {} end
    local list = evReg.ListActive(settlementID, nil, { now = now }) or {}
    local native = {}
    for i = 1, #list do
        local ev = list[i]
        if ev and Producer.IsNativeEventID(ev.eventID) then
            native[#native + 1] = ev
        end
    end
    return #native, native
end

-- Legacy single-event Food evaluator (preserves existing unit test contract).
function Producer.Evaluate(settlementID, options)
    local id = bounded(settlementID)
    local mSvc = marketSvc()
    local evReg = eventsSvc()
    local defs = defsSvc()
    if not authority() then return nil, "server_authority_required" end
    if id == "" then return nil, "settlement_id_required" end
    if not mSvc or type(mSvc.Get) ~= "function" then return nil, "market_service_unavailable" end
    if not evReg or type(evReg.Get) ~= "function" or type(evReg.Register) ~= "function" then
        return nil, "market_event_registry_unavailable"
    end
    local market, reason = mSvc.Get(id)
    if not market then return nil, reason end
    local food = market.categories and market.categories.Food or nil
    local now = resolveNow(options, market)
    local currentType = conditionForFood(food)
    local eid = legacyEventID(id)
    local previous, previousReason = evReg.Get(eid)
    if not previous and previousReason ~= "event_not_found" then return nil, previousReason end
    if previous and not legacyDefinitionFor(previous.type) then
        return nil, "producer_event_identity_conflict"
    end
    local prevActive = isActive(previous, now)
    if prevActive and not clearFoodCondition(previous.type, food) then
        return { settlementID = id, eventID = eid, now = now, state = previous.type,
            event = previous, changed = false, reason = "condition_sustained" }
    end
    if prevActive then
        local cleared, clearErr = clearByID(eid, previous, now)
        if not cleared then return nil, clearErr end
        return { settlementID = id, eventID = eid, now = now, state = "cleared",
            event = cleared, changed = true, reason = "condition_cleared" }
    end
    if currentType then
        local cd = type(evReg.GetCooldown) == "function" and evReg.GetCooldown(eid) or nil
        local prevEnds = previous and number(previous.endsAt, nil) or nil
        local cdEnds = cd and number(cd.endsAt, nil) or nil
        local cooldownUntil = (prevEnds and cdEnds) and math.max(prevEnds, cdEnds) or (cdEnds or prevEnds)
        if cooldownUntil and now < cooldownUntil + Producer.COOLDOWN_HOURS then
            return { settlementID = id, eventID = eid, now = now, state = "cooldown",
                event = previous or cd, changed = false, reason = "producer_cooldown" }
        end
        local def = legacyDefinitionFor(currentType)
        if not def or not defs or type(defs.Instantiate) ~= "function" then
            return nil, "market_event_definition_unavailable"
        end
        local endsAt = math.min(MAX_TIMESTAMP, now + Producer.DURATION_HOURS)
        local inst = defs.Instantiate(def, eid, { kind = "settlement", id = id }, now, endsAt)
        local started, regErr = evReg.Register(eid, inst)
        if not started then return nil, regErr end
        return { settlementID = id, eventID = eid, now = now, state = currentType,
            event = started, changed = true, reason = "condition_entered" }
    end
    return { settlementID = id, eventID = eid, now = now, state = "neutral",
        event = previous, changed = false, reason = "no_condition" }
end

-- Parameterized multi-event evaluator: induces up to MAX_ACTIVE_PER_SETTLEMENT
-- concurrent compound events from itemFlows (glut/shortage) and all 13 categories.
function Producer.EvaluateSettlement(settlementID, options)
    local id = bounded(settlementID)
    local mSvc = marketSvc()
    local evReg = eventsSvc()
    local defs = defsSvc()
    if not authority() then return nil, "server_authority_required" end
    if id == "" then return nil, "settlement_id_required" end
    if not mSvc or type(mSvc.Get) ~= "function" then return nil, "market_service_unavailable" end
    if not evReg or type(evReg.Register) ~= "function" then return nil, "market_event_registry_unavailable" end
    if not defs or type(defs.BuildArchetypeEvent) ~= "function" then return nil, "market_event_definition_unavailable" end

    options = type(options) == "table" and options or {}
    local market, reason = mSvc.Get(id)
    if not market then return nil, reason end
    local now = resolveNow(options, market)
    local flows = type(market.itemFlows) == "table" and market.itemFlows or {}
    local activeCount, nativeList = countNativeForSettlement(id, now)
    local created = {}
    local cleared = {}
    local activeByID = {}

    -- 1. Hysteresis clearing of existing compound item_glut / item_shortage / category events
    for i = 1, #nativeList do
        local ev = nativeList[i]
        local eid = ev.eventID
        activeByID[eid] = ev
        if string.sub(eid, 1, #Producer.NATIVE_PREFIX) == Producer.NATIVE_PREFIX then
            local targetKey = ev.params and ev.params.targetKey or nil
            if ev.type == "item_glut" and targetKey then
                local f = tonumber(flows[targetKey]) or 0
                if f <= Producer.ITEM_GLUT_CLEAR then
                    clearByID(eid, ev, now)
                    cleared[#cleared + 1] = eid
                    activeByID[eid] = nil
                    activeCount = activeCount - 1
                end
            elseif ev.type == "item_shortage" and targetKey then
                local f = tonumber(flows[targetKey]) or 0
                if f >= Producer.ITEM_SHORTAGE_CLEAR then
                    clearByID(eid, ev, now)
                    cleared[#cleared + 1] = eid
                    activeByID[eid] = nil
                    activeCount = activeCount - 1
                end
            elseif (ev.type == "category_shortage" or ev.type == "category_surplus") and targetKey then
                local cat = market.categories and market.categories[targetKey] or nil
                local sup = number(cat and cat.supply, 0.5)
                local dem = number(cat and cat.demand, 0.5)
                local shouldClear = (ev.type == "category_shortage" and (sup >= Producer.SHORTAGE_CLEAR_SUPPLY or dem <= Producer.SHORTAGE_CLEAR_DEMAND))
                    or (ev.type == "category_surplus" and (sup <= Producer.SURPLUS_CLEAR_SUPPLY or dem >= Producer.SURPLUS_CLEAR_DEMAND))
                if shouldClear then
                    clearByID(eid, ev, now)
                    cleared[#cleared + 1] = eid
                    activeByID[eid] = nil
                    activeCount = activeCount - 1
                end
            end
        end
    end

    local actorHint = shouldBroadcastActor(options) and options.actorHint or nil
    local gateway = rawget(DTCommon, "MarketSenseGateway")

    -- 2. Induce item_glut / item_shortage from sparse itemFlows (highest priority)
    local flowKeys = {}
    for k in pairs(flows) do flowKeys[#flowKeys + 1] = k end
    sortList(flowKeys)
    for i = 1, #flowKeys do
        if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
        local ft = flowKeys[i]
        local fVal = tonumber(flows[ft]) or 0
        local arch = (fVal >= Producer.ITEM_GLUT_ENTER and "item_glut")
            or (fVal <= Producer.ITEM_SHORTAGE_ENTER and "item_shortage")
            or nil
        if arch then
            local eid = compoundEventID(arch, ft, id)
            if not activeByID[eid] and not onCooldown(eid, now) then
                local meta = gateway and type(gateway.GetItemMeta) == "function" and gateway.GetItemMeta(ft) or nil
                local label = (meta and meta.displayName)
                    or (gateway and type(gateway.GetDisplayName) == "function" and gateway.GetDisplayName(ft))
                    or nil
                local subKey = (meta and meta.category and meta.subcategory)
                    and (meta.category .. "." .. meta.subcategory) or nil
                local endsAt = math.min(MAX_TIMESTAMP, now + Producer.ITEM_DURATION_HOURS)
                local ev = defs.BuildArchetypeEvent(arch, ft, eid, { kind = "settlement", id = id }, now, endsAt, {
                    targetLabel = label,
                    subcategory = subKey,
                    cause = (arch == "item_glut") and "player_dump" or "player_buyout",
                    actorHint = actorHint,
                })
                if ev and evReg.Register(eid, ev) then
                    activeByID[eid] = ev
                    created[#created + 1] = eid
                    activeCount = activeCount + 1
                end
            end
        end
    end

    -- 3. Induce category_shortage / category_surplus across all 13 categories
    local catKeys = {}
    for k in pairs(market.categories or {}) do catKeys[#catKeys + 1] = k end
    sortList(catKeys)
    for i = 1, #catKeys do
        if activeCount >= Producer.MAX_ACTIVE_PER_SETTLEMENT then break end
        local catName = catKeys[i]
        local cat = market.categories[catName]
        local sup = number(cat and cat.supply, 0.5)
        local dem = number(cat and cat.demand, 0.5)
        local arch = (sup <= Producer.SHORTAGE_ENTER_SUPPLY and dem >= Producer.SHORTAGE_ENTER_DEMAND and "category_shortage")
            or (sup >= Producer.SURPLUS_ENTER_SUPPLY and dem <= Producer.SURPLUS_ENTER_DEMAND and "category_surplus")
            or nil
        if arch then
            local eid = compoundEventID(arch, catName, id)
            if not activeByID[eid] and not onCooldown(eid, now) then
                local endsAt = math.min(MAX_TIMESTAMP, now + Producer.DURATION_HOURS)
                local ev = defs.BuildArchetypeEvent(arch, catName, eid, { kind = "settlement", id = id }, now, endsAt, {
                    targetLabel = catName,
                    cause = arch,
                })
                if ev and evReg.Register(eid, ev) then
                    activeByID[eid] = ev
                    created[#created + 1] = eid
                    activeCount = activeCount + 1
                end
            end
        end
    end

    return {
        settlementID = id,
        now = now,
        activeCount = activeCount,
        created = created,
        cleared = cleared,
    }
end

return Producer
