-- Unified, provider-neutral commercial destination scoring for DynamicTrading.
-- Shared by BOTH DTAbstract (standalone) and DTHoomans (expanded) so traders
-- evaluate towns/settlements using the exact same market, risk, distance,
-- revisit-cooldown, and low-stock restock factors.
-- Extensible via CommercialRouting.RegisterFactor(id, fn).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.CommercialRouting = DTCommon.CommercialRouting or {}

local Routing = DTCommon.CommercialRouting

Routing.CATEGORY_ORDER = { "Food", "Medical", "Resource", "Tool", "Weapon" }
Routing.MAX_SCORE = 25
Routing.MAX_RECENT_SETTLEMENTS = 3
Routing.RISK_PENALTY_SCALE = 10
Routing.MAX_RISK_PENALTY = 12
Routing.MAX_DISTANCE_PENALTY = 10
Routing.DISTANCE_PENALTY_DIVISOR = 600
Routing.LOW_STOCK_THRESHOLD = 0.35
Routing.LOW_STOCK_RESTOCK_BONUS = 10

Routing._factors = Routing._factors or {}
Routing._factorOrder = Routing._factorOrder or {}

local function clamp(value, low, high)
    value = tonumber(value) or 0
    if value ~= value or value == math.huge or value == -math.huge then
        value = 0
    end
    return math.max(low, math.min(high, value))
end

local function marketFor(settlementID)
    if settlementID == nil or tostring(settlementID) == "" then return nil end
    local markets = DTCommon and DTCommon.SettlementMarket or nil
    if not markets or type(markets.Get) ~= "function" then return nil end
    return markets.Get(settlementID)
end

local function modifierRiskSignal(modifier)
    if type(modifier) ~= "table" then return 0 end
    local tag = tostring(modifier.marketTag or "")
    if tag ~= "CaravanRisk" and tag ~= "TravelRisk" then
        return 0
    end
    local fromDemand = math.max(0, tonumber(modifier.demandDelta) or 0)
    local fromPrice = math.max(0, (tonumber(modifier.priceMultiplier) or 1) - 1)
    return math.max(fromDemand, fromPrice)
end

local function extractMarketEventRisk(events, eventContext)
    local risk = 0
    local modifiers = type(eventContext) == "table" and eventContext.modifiers or nil
    if type(modifiers) == "table" then
        for index = 1, math.min(#modifiers, 16) do
            risk = math.max(risk, modifierRiskSignal(modifiers[index]))
        end
    end
    if type(events) == "table" then
        for index = 1, math.min(#events, 16) do
            local ev = events[index]
            if type(ev) == "table" then
                risk = math.max(risk, math.max(0, tonumber(ev.caravanRisk) or 0))
                risk = math.max(risk, math.max(0, tonumber(ev.travelRisk) or 0))
                if type(ev.modifiers) == "table" then
                    for mIndex = 1, math.min(#ev.modifiers, 16) do
                        risk = math.max(risk, modifierRiskSignal(ev.modifiers[mIndex]))
                    end
                end
            end
        end
    end
    return risk
end

local function extractScopedEventRisk(faction, target, eventContext, context)
    local scoped = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
    if not scoped or type(scoped.AggregateEffects) ~= "function" then
        return 0
    end
    local communityID = target and (target.communityID or target.settlementID) or nil
    local regionID = (type(eventContext) == "table" and eventContext.regionID)
        or (target and (target.regionID or target.regionId))
    local factionID = faction and (faction.id or faction.factionID or faction.g) or nil
    if not communityID and not regionID and not factionID then
        return 0
    end
    local agg = scoped.AggregateEffects({
        settlementID = communityID,
        regionID = regionID,
        factionID = factionID,
    }, context and context.at)
    if type(agg) ~= "table" or type(agg.effects) ~= "table" then
        return 0
    end
    local caravanRisk = math.max(0, tonumber(agg.effects.caravanRisk) or 0)
    local travelRisk = math.max(0, tonumber(agg.effects.travelRisk) or 0)
    local hostilityDelta = math.max(0, (tonumber(agg.effects.hostileActivityMultiplier) or 1) - 1)
    return math.max(0, math.max(caravanRisk, travelRisk) + hostilityDelta * 0.5)
end

local function resolveOriginXY(faction, record, context)
    if type(context) == "table" then
        local ox = tonumber(context.originX)
        local oy = tonumber(context.originY)
        if ox and oy then return ox, oy end
        if type(context.originPosition) == "table" then
            ox = tonumber(context.originPosition.x)
            oy = tonumber(context.originPosition.y)
            if ox and oy then return ox, oy end
        end
    end
    if faction and faction.mobile then
        local fx = tonumber(faction.mobile.x)
        local fy = tonumber(faction.mobile.y)
        if fx and fy then return fx, fy end
    end
    local ca = record and record.ca or nil
    local curSid = ca and (ca.currentSettlementID or ca.homeSettlementID) or nil
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if curSid and dir and type(dir.ResolvePosition) == "function" then
        local pos = dir.ResolvePosition(curSid)
        if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
            return tonumber(pos.x), tonumber(pos.y)
        end
    end
    return nil, nil
end

local function resolveTargetXY(target)
    if type(target) ~= "table" then return nil, nil end
    local tx = tonumber(target.x or (target.home and target.home.x) or (target.position and target.position.x))
    local ty = tonumber(target.y or (target.home and target.home.y) or (target.position and target.position.y))
    return tx, ty
end

local function resolveRecentSettlements(faction, record, context)
    if type(context) == "table" and type(context.recentSettlements) == "table" then
        return context.recentSettlements
    end
    local ca = record and record.ca or nil
    if ca and type(ca.recentSettlements) == "table" then
        return ca.recentSettlements
    end
    if faction and faction.mobile and type(faction.mobile.recentSettlements) == "table" then
        return faction.mobile.recentSettlements
    end
    return nil
end

function Routing.PushRecentSettlement(list, settlementID, maxEntries)
    maxEntries = math.max(1, math.floor(tonumber(maxEntries) or Routing.MAX_RECENT_SETTLEMENTS))
    local sid = tostring(settlementID or "")
    local out = {}
    if sid ~= "" then
        out[1] = sid
    end
    if type(list) == "table" then
        for i = 1, #list do
            local entry = tostring(list[i] or "")
            if entry ~= "" and entry ~= sid then
                out[#out + 1] = entry
                if #out >= maxEntries then break end
            end
        end
    end
    return out
end

function Routing.RegisterFactor(id, fn)
    if type(id) ~= "string" or id == "" or type(fn) ~= "function" then
        return false, "invalid_factor"
    end
    if not Routing._factors[id] then
        Routing._factorOrder[#Routing._factorOrder + 1] = id
    end
    Routing._factors[id] = fn
    return true
end

function Routing.UnregisterFactor(id)
    if not Routing._factors[id] then return false end
    Routing._factors[id] = nil
    for i = #Routing._factorOrder, 1, -1 do
        if Routing._factorOrder[i] == id then
            table.remove(Routing._factorOrder, i)
        end
    end
    return true
end

-- Built-in factors (only register once so reloads remain idempotent).
if not Routing._builtinsRegistered then
    Routing._builtinsRegistered = true

    Routing.RegisterFactor("market_pressure", function(ctx)
        local market = ctx.market
        if not market or type(market.categories) ~= "table" then return 0 end
        local score = 0
        for i = 1, #Routing.CATEGORY_ORDER do
            local category = market.categories[Routing.CATEGORY_ORDER[i]]
            if category then
                local pressure = (tonumber(category.demand) or 0.5) - (tonumber(category.supply) or 0.5)
                score = score + clamp(pressure, -1, 1) * 5
                ctx.categoryReads = (ctx.categoryReads or 0) + 1
            end
        end
        return score
    end)

    Routing.RegisterFactor("event_opportunity_and_risk", function(ctx)
        local target = ctx.target
        local settlementID = ctx.settlementID
        local cache = ctx.cache
        local cacheKey = tostring(settlementID or "")
        local cached = cache and cacheKey ~= "" and cache[cacheKey] or nil
        local eventBonus, marketRisk, scopedRisk = 0, 0, 0
        if cached then
            eventBonus = cached.eventBonus or 0
            marketRisk = cached.marketRisk or 0
            scopedRisk = cached.scopedRisk or 0
        else
            local events, eventContext = nil, nil
            local eventRegistry = DTCommon and DTCommon.MarketEvents or nil
            if eventRegistry and type(eventRegistry.ListActive) == "function" then
                events, eventContext = eventRegistry.ListActive(
                    settlementID,
                    ctx.faction,
                    {
                        now = ctx.now,
                        regionID = target and (target.regionID or target.regionId),
                    }
                )
                if eventContext and eventContext.activeEventCount then
                    eventBonus = math.min(4, tonumber(eventContext.activeEventCount) or 0) * 2
                else
                    eventBonus = math.min(4, #(events or {})) * 2
                end
            end
            marketRisk = extractMarketEventRisk(events, eventContext)
            scopedRisk = extractScopedEventRisk(ctx.faction, target, eventContext, ctx.options)
            if cache and cacheKey ~= "" then
                cache[cacheKey] = {
                    eventBonus = eventBonus,
                    marketRisk = marketRisk,
                    scopedRisk = scopedRisk,
                }
            end
        end
        local effectiveRisk = math.max(marketRisk, scopedRisk)
        local penalty = effectiveRisk > 0
            and clamp(effectiveRisk * Routing.RISK_PENALTY_SCALE, 0, Routing.MAX_RISK_PENALTY)
            or 0
        return eventBonus - penalty
    end)

    Routing.RegisterFactor("distance_decay", function(ctx)
        local fx, fy = resolveOriginXY(ctx.faction, ctx.record, ctx.options)
        local tx, ty = resolveTargetXY(ctx.target)
        if not (fx and fy and tx and ty) then return 0 end
        local spatial = PsychopatzCore and PsychopatzCore.SpatialRelation or nil
        local dist = nil
        if spatial and type(spatial.Between) == "function" then
            local rel = spatial.Between({ x = fx, y = fy }, { x = tx, y = ty })
            dist = rel and tonumber(rel.horizontalDistance)
        end
        if dist == nil then
            local dx, dy = tx - fx, ty - fy
            dist = math.sqrt(dx * dx + dy * dy)
        end
        return -clamp(dist / Routing.DISTANCE_PENALTY_DIVISOR, 0, Routing.MAX_DISTANCE_PENALTY)
    end)

    Routing.RegisterFactor("revisit_cooldown", function(ctx)
        local recent = resolveRecentSettlements(ctx.faction, ctx.record, ctx.options)
        local cid = tostring(ctx.settlementID or "")
        if type(recent) ~= "table" or cid == "" then return 0 end
        if tostring(recent[1] or "") == cid then
            return -8
        elseif tostring(recent[2] or "") == cid then
            return -4
        elseif tostring(recent[3] or "") == cid then
            return -2
        end
        return 0
    end)

    Routing.RegisterFactor("low_stock_restock", function(ctx)
        local stockRatio = type(ctx.options) == "table" and tonumber(ctx.options.stockRatio) or nil
        if stockRatio == nil or stockRatio >= Routing.LOW_STOCK_THRESHOLD then return 0 end
        local target = ctx.target
        local settlementMod = DTHoomans and DTHoomans.Settlement or nil
        local isPlayerBase = (target and target.playerOwned == true)
            or (settlementMod and type(settlementMod.IsPlayerOwnedSettlement) == "function"
                and settlementMod.IsPlayerOwnedSettlement(target) == true)
        return isPlayerBase and 0 or Routing.LOW_STOCK_RESTOCK_BONUS
    end)

    Routing.RegisterFactor("trader_specialist", function(ctx)
        if ctx.faction and DTCommon
            and type(DTCommon.IsTraderFaction) == "function"
            and DTCommon.IsTraderFaction(ctx.faction)
        then
            return 2
        end
        if ctx.record and type(ctx.record) == "table" then
            local role = string.lower(tostring(ctx.record.role or (ctx.record.ca and ctx.record.ca.worldRole) or ""))
            if role == "roaming" or role == "trader" or role == "merchant" then
                return 2
            end
        end
        return 0
    end)
end

-- Core entry point shared by DTAbstract, DTHoomans, and DTCommon.TraderWorld.
function Routing.ScoreDestination(traderID, record, target, context)
    context = type(context) == "table" and context or {}
    local settlementID = target and (target.settlementID or target.communityID) or nil
    local market = marketFor(settlementID)
    if not market then return 0 end

    local cache = context._mobilityCache
    if not cache then
        cache = {}
        context._mobilityCache = cache
    end
    local ctx = {
        traderID = traderID,
        record = record,
        faction = context.faction,
        target = target,
        settlementID = settlementID,
        market = market,
        now = context.at or context.now,
        options = context,
        cache = cache,
        categoryReads = 0,
    }
    local score = 0
    for i = 1, #Routing._factorOrder do
        local fn = Routing._factors[Routing._factorOrder[i]]
        if fn then
            score = score + (tonumber(fn(ctx)) or 0)
        end
    end
    if ctx.categoryReads == 0 then return 0 end
    return clamp(score, -Routing.MAX_SCORE, Routing.MAX_SCORE)
end

-- Compatibility signature matching DTHoomans.CommercialMobility.OpportunityScore.
function Routing.OpportunityScore(faction, target, context)
    context = type(context) == "table" and context or {}
    context.faction = faction
    return Routing.ScoreDestination(nil, nil, target, context)
end

return Routing
