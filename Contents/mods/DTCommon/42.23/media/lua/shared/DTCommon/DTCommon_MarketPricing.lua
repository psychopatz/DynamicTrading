-- Resolves bounded settlement and event context for commercial quotes.
-- MarketSense remains the intrinsic valuation and taxonomy authority; this
-- module only supplies DynamicTrading-owned pressure and event factors.

local function _sortAsc(a, b) return a < b end
DTCommon = DTCommon or {}

local Pricing = DTCommon.MarketPricing or {}
DTCommon.MarketPricing = Pricing

local MarketGateway = DTCommon.MarketSenseGateway
local Market = DTCommon.SettlementMarket
local Policy = DTCommon.CoreActorPolicy
local Schema = DTCommon.MarketSchema

Pricing.VERSION = 2
Pricing.MARKET_PRESSURE_SCALE = 0.55
Pricing.MIN_MARKET_MODIFIER = -0.35
Pricing.MAX_MARKET_MODIFIER = 0.55
Pricing.MAX_EVENT_PRICE_MULTIPLIER = 4
Pricing.MAX_ITEM_CACHE = 256
Pricing.MAX_EVENT_MODIFIERS = Schema and Schema.MAX_MODIFIERS or 16
Pricing.MAX_CATEGORIES = Schema and Schema.MAX_CATEGORIES or 32

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge
        or value == -math.huge
    then return fallback end
    return value
end

local function integer(value, fallback)
    return math.floor(number(value, fallback))
end

local function clamp(value, low, high, fallback)
    value = number(value, fallback)
    return math.max(low, math.min(high, value))
end

local function text(value, maximum)
    value = tostring(value or "")
    if value == "" then return nil end
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

local function sortedKeys(value)
    local keys = {}
    for key, _ in pairs(value or {}) do
        if type(key) == "string" and key ~= "" then
            keys[#keys + 1] = key
        end
    end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(keys, _sortAsc)
    else
        table.sort(keys, _sortAsc)
    end
    return keys
end

local function selectorMatches(selector, fullType, category, fact)
    local raw = tostring(selector or "")
    if raw == "" then return false end
    local colon = string.find(raw, ":", 1, true)
    if not colon then
        return raw == category
    end
    local prefix = string.sub(raw, 1, colon - 1)
    local target = string.sub(raw, colon + 1)
    if prefix == "item" then
        return target == fullType
    elseif prefix == "cat" then
        return target == category
    elseif prefix == "sub" then
        local sub = fact and tostring(fact.subcategory or "") or ""
        if sub == "" then return false end
        local fullSub = string.find(sub, ".", 1, true) and sub or (tostring(category) .. "." .. sub)
        return target == fullSub or target == sub
    elseif prefix == "tag" then
        if not fact then return false end
        local expanded = fact.expandedTags
        if type(expanded) == "table" then
            for i = 1, #expanded do
                if tostring(expanded[i]) == target then return true end
            end
        end
        local tags = fact.tags
        if type(tags) == "table" then
            for i = 1, #tags do
                if tostring(tags[i]) == target then return true end
            end
        end
        return false
    end
    return raw == category
end

local function copyCategories(value)
    local categories = {}
    local keys = sortedKeys(value)
    for index = 1, math.min(#keys, Pricing.MAX_CATEGORIES) do
        local key = keys[index]
        local source = value[key]
        if type(source) == "table" then
            categories[key] = {
                supply = clamp(source.supply, 0, 1, 0.5),
                demand = clamp(source.demand, 0, 1, 0.5),
            }
        end
    end
    return categories
end

local function copyEventModifiers(value)
    local modifiers = {}
    if type(value) ~= "table" then return modifiers end
    for index = 1, math.min(#value, Pricing.MAX_EVENT_MODIFIERS) do
        local source = value[index]
        local marketTag
        if type(source) == "table" then
            marketTag = text(source.marketTag or source.category
                or source.tag, 96)
            if marketTag then
                modifiers[#modifiers + 1] = {
                    marketTag = marketTag,
                    supplyDelta = clamp(source.supplyDelta, -1, 1, 0),
                    demandDelta = clamp(source.demandDelta, -1, 1, 0),
                    availabilityMultiplier = clamp(
                        source.availabilityMultiplier, 0, 4, 1),
                    priceMultiplier = clamp(source.priceMultiplier, 0,
                        Pricing.MAX_EVENT_PRICE_MULTIPLIER, 1),
                    eventID = text(source.eventID or source.id, 192),
                }
            end
        end
    end
    return modifiers
end

local function eventAPI()
    local events = rawget(DTCommon, "MarketEvents")
    return type(events) == "table" and events or nil
end

local function resolveEventContext(settlementID, record, options)
    local events = eventAPI()
    local resolver
    local ok
    local result
    local reason
    if not events then return nil end
    resolver = events.ResolveContext or events.GetContext
    if type(resolver) ~= "function" then return nil end
    ok, result, reason = pcall(resolver, settlementID, record, options)
    if not ok or type(result) ~= "table" then
        return {
            revision = 0,
            modifiers = {},
            unavailable = true,
            reason = reason or "event_context_unavailable",
        }
    end
    return {
        revision = math.max(0, integer(result.revision, 0)),
        modifiers = copyEventModifiers(result.modifiers),
        activeEventIDs = result.activeEventIDs,
        activeEventCount = math.max(0, integer(result.activeEventCount, 0)),
        unavailable = result.unavailable == true,
        reason = result.reason,
    }
end

local function policySettlementID(record)
    if not Policy or type(Policy.Get) ~= "function" then return nil end
    local policy = Policy.Get(record)
    if not policy then return nil end
    -- Prefer the trader's actual current/home context. The last commercial
    -- visit remains a separate historical field and is only a compatibility
    -- fallback for older records that predate resident context.
    return text(policy.currentSettlementID, 192)
        or text(policy.lastSettlementID, 192)
        or text(policy.homeSettlementID, 192)
end

local function settlementIDFor(record, options)
    local requested = type(options) == "table" and options.settlementID or nil
    return text(requested or policySettlementID(record), 192)
end

local function neutralItemContext(fullType, context, reason)
    return {
        fullType = text(fullType, 192),
        settlementID = context and context.settlementID or nil,
        marketRevision = context and context.marketRevision or nil,
        eventRevision = context and context.eventRevision or nil,
        category = nil,
        marketApplied = false,
        marketSupply = nil,
        marketDemand = nil,
        effectiveSupply = nil,
        effectiveDemand = nil,
        marketPressure = 0,
        marketModifier = 0,
        availabilityMultiplier = 1,
        eventPriceMultiplier = 1,
        eventCount = 0,
        activeEventCount = context and context.activeEventCount or 0,
        reason = reason or "market_context_unavailable",
    }
end

function Pricing.BuildContext(record, player, options)
    local context = {}
    local policyContext
    local settlementID
    local market
    local marketReason
    local eventContext
    options = type(options) == "table" and options or {}
    if Policy and type(Policy.PriceContext) == "function" then
        local ok
        ok, policyContext = pcall(Policy.PriceContext, record, player)
        if ok and type(policyContext) == "table" then
            for key, value in pairs(policyContext) do
                context[key] = value
            end
        end
    end
    context.relationshipModifier = clamp(context.relationshipModifier,
        -0.25, 0.25, 0)
    if type(record) == "table" and context.specialty == nil then
        local specID = record.sp or (type(record.ca) == "table" and record.ca.specialtyID) or nil
        if specID then context.specialty = specID end
    end
    settlementID = settlementIDFor(record, options)
    context.settlementID = settlementID
    context.categories = {}
    context.itemFlows = {}
    context.wantedTags = {}
    context.itemFacts = {}
    context.itemFactCount = 0
    context.marketAvailable = false
    context.marketRevision = nil
    context.eventRevision = nil
    context.marketSenseCatalogRevision = MarketGateway
        and type(MarketGateway.GetCatalogRevision) == "function"
        and MarketGateway.GetCatalogRevision() or 0
    context.marketSensePricingRevision = MarketGateway
        and type(MarketGateway.GetPricingRevision) == "function"
        and MarketGateway.GetPricingRevision() or 0
    context.eventModifiers = {}
    if settlementID and Market and type(Market.Get) == "function" then
        market, marketReason = Market.Get(settlementID)
        if type(market) == "table" then
            context.marketAvailable = true
            context.marketRevision = math.max(0,
                integer(market.revision, 0))
            context.marketProfileID = text(market.profileID, 96)
            context.categories = copyCategories(market.categories)
            if type(market.itemFlows) == "table" then
                local flowMod = rawget(DTCommon, "ItemFlow")
                context.itemFlows = (flowMod and type(flowMod.CopyMap) == "function")
                    and flowMod.CopyMap(market.itemFlows) or market.itemFlows
            end
            if type(market.wantedTags) == "table" then
                context.wantedTags = market.wantedTags
            end
        else
            context.marketReason = marketReason or "market_not_found"
        end
    elseif settlementID then
        context.marketReason = "market_service_unavailable"
    else
        context.marketReason = "settlement_unresolved"
    end
    eventContext = resolveEventContext(settlementID, record, options)
    if eventContext then
        context.eventRevision = eventContext.revision
        context.eventModifiers = eventContext.modifiers
        context.activeEventIDs = eventContext.activeEventIDs or {}
        context.activeEventCount = eventContext.activeEventCount or 0
        context.eventReason = eventContext.reason
        context.eventsUnavailable = eventContext.unavailable == true
    end
local function resolveTraderResourcePressure(record)
    local actorID = record and record.ca and record.ca.actorID or nil
    if not actorID or tostring(actorID) == "" then return nil end
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if not sw or not sw.ResourceUpkeep
        or type(sw.ResourceUpkeep.GetResourcePressure) ~= "function"
        or type(sw.GetRuntimeRegistry) ~= "function"
    then
        return nil
    end
    local worldReg = sw.GetRuntimeRegistry()
    if not worldReg or type(worldReg.ListGroups) ~= "function" then return nil end
    local wanted = tostring(actorID)
    for _, group in ipairs(worldReg:ListGroups() or {}) do
        if tostring(group.leaderActorID or "") == wanted then
            return sw.ResourceUpkeep.GetResourcePressure(group, false)
        end
        for _, memberID in ipairs(group.memberActorIDs or {}) do
            if tostring(memberID) == wanted then
                return sw.ResourceUpkeep.GetResourcePressure(group, false)
            end
        end
    end
    return nil
end

    -- These are server-only references used by IsCurrent; they never cross
    -- the snapshot or quote wire projection.
    context.traderResourcePressure = resolveTraderResourcePressure(record)
    context.eventRecord = record
    context.eventOptions = options
    context.quoteContextRevision = Pricing.ContextRevision(context)
    return context
end

function Pricing.ContextRevision(context)
    context = type(context) == "table" and context or {}
    local base = tostring(context.marketRevision or "none") .. ":"
        .. tostring(context.eventRevision or "none") .. ":"
        .. tostring(context.marketSenseCatalogRevision or 0) .. ":"
        .. tostring(context.marketSensePricingRevision or 0)
    local relRev = tonumber(context.relationshipRevision) or 0
    if relRev > 0 then
        return base .. ":" .. tostring(math.floor(relRev))
    end
    return base
end

function Pricing.IsCurrent(context)
    local current
    if type(context) ~= "table" then return true end

    if MarketGateway
        and type(MarketGateway.GetCatalogRevision) == "function"
        and integer(MarketGateway.GetCatalogRevision(), 0)
            ~= integer(context.marketSenseCatalogRevision, 0)
    then
        return false, "stale_marketsense_catalog"
    end
    if MarketGateway
        and type(MarketGateway.GetPricingRevision) == "function"
        and integer(MarketGateway.GetPricingRevision(), 0)
            ~= integer(context.marketSensePricingRevision, 0)
    then
        return false, "stale_marketsense_pricing"
    end
    if context.settlementID and context.marketRevision ~= nil
        and Market and type(Market.Get) == "function"
    then
        current = Market.Get(context.settlementID)
        if type(current) ~= "table"
            or integer(current.revision, -1)
                ~= integer(context.marketRevision, -2)
        then
            return false, "stale_market"
        end
    end
    local events = eventAPI()
    if context.eventRevision ~= nil
        and events and type(events.GetRevision) == "function"
    then
        local ok
        local revision
        ok, revision = pcall(events.GetRevision, context.settlementID,
            context.eventRecord, context.eventOptions)
        if not ok or integer(revision, -1)
            ~= integer(context.eventRevision, -2)
        then
            return false, "stale_event"
        end
    end
    return true
end

function Pricing.GetItemContext(fullType, context)
    local key = text(fullType, 192)
    local fact
    local category
    local base
    local baseSupply
    local baseDemand
    local supply
    local demand
    local eventPriceMultiplier = 1
    local availabilityMultiplier = 1
    local eventCount = 0
    local pressure
    local marketModifier
    local modifiers
    if type(context) ~= "table" then
        context = Pricing.BuildContext(nil, nil)
    end
    if not key then return neutralItemContext(fullType, context, "item_required") end
    if type(context.itemFacts) ~= "table" then context.itemFacts = {} end
    fact = context.itemFacts[key]
    if not fact and MarketGateway
        and type(MarketGateway.GetItemMeta) == "function"
    then
        fact = MarketGateway.GetItemMeta(key)
        if not fact and type(MarketGateway.Get) == "function" then
            fact = MarketGateway.Get(key)
        end
        if type(fact) == "table"
            and (context.itemFactCount or 0) < Pricing.MAX_ITEM_CACHE
        then
            context.itemFacts[key] = fact
            context.itemFactCount = (context.itemFactCount or 0) + 1
        end
    elseif not fact and MarketGateway
        and type(MarketGateway.Get) == "function"
    then
        fact = MarketGateway.Get(key)
        if type(fact) == "table"
            and (context.itemFactCount or 0) < Pricing.MAX_ITEM_CACHE
        then
            context.itemFacts[key] = fact
            context.itemFactCount = (context.itemFactCount or 0) + 1
        end
    end
    category = fact and text(fact.category, 96) or nil
    if not category then
        return neutralItemContext(key, context, "market_category_unavailable")
    end
    base = context.categories and context.categories[category] or nil
    baseSupply = type(base) == "table"
        and clamp(base.supply, 0, 1, 0.5) or 0.5
    baseDemand = type(base) == "table"
        and clamp(base.demand, 0, 1, 0.5) or 0.5
    supply = baseSupply
    demand = baseDemand
    local resourcePressure = context.traderResourcePressure
    if type(resourcePressure) == "table" then
        local catLower = string.lower(tostring(category or ""))
        if catLower == "food" and (tonumber(resourcePressure.foodDemandBonus) or 0) > 0 then
            demand = clamp(demand + tonumber(resourcePressure.foodDemandBonus), 0, 1, demand)
        elseif (catLower == "water" or catLower == "drink" or catLower == "beverage")
            and (tonumber(resourcePressure.waterDemandBonus) or 0) > 0
        then
            demand = clamp(demand + tonumber(resourcePressure.waterDemandBonus), 0, 1, demand)
        end
    end
    modifiers = context.eventModifiers or {}
    for index = 1, math.min(#modifiers, Pricing.MAX_EVENT_MODIFIERS) do
        local modifier = modifiers[index]
        if type(modifier) == "table"
            and selectorMatches(modifier.marketTag, key, category, fact)
        then
            supply = clamp(supply + clamp(modifier.supplyDelta, -1, 1, 0),
                0, 1, supply)
            demand = clamp(demand + clamp(modifier.demandDelta, -1, 1, 0),
                0, 1, demand)
            availabilityMultiplier = clamp(availabilityMultiplier
                * clamp(modifier.availabilityMultiplier, 0, 4, 1),
                0, 4, 1)
            eventPriceMultiplier = clamp(eventPriceMultiplier
                * clamp(modifier.priceMultiplier, 0,
                    Pricing.MAX_EVENT_PRICE_MULTIPLIER, 1),
                0, Pricing.MAX_EVENT_PRICE_MULTIPLIER, 1)
            eventCount = eventCount + 1
        end
    end
    pressure = demand - supply
    marketModifier = clamp(pressure * Pricing.MARKET_PRESSURE_SCALE,
        Pricing.MIN_MARKET_MODIFIER, Pricing.MAX_MARKET_MODIFIER, 0)
    local flowMod = rawget(DTCommon, "ItemFlow")
    local rawFlow = (type(context.itemFlows) == "table" and context.itemFlows[key]) or 0
    local itemFlowVal = (flowMod and type(flowMod.EntryFlow) == "function")
        and flowMod.EntryFlow(rawFlow) or (tonumber(rawFlow) or 0)
    local stockMax = (fact and type(fact.stock) == "table" and tonumber(fact.stock.max)) or 4
    local itemFlowNorm = (flowMod and type(flowMod.ComputeNorm) == "function")
        and flowMod.ComputeNorm(stockMax) or math.max(1, stockMax)
    local itemFlowMultiplier = (flowMod and type(flowMod.Multiplier) == "function")
        and flowMod.Multiplier(itemFlowVal) or 1.0
    local wantedMatch = false
    if type(context.wantedTags) == "table" then
        for i = 1, #context.wantedTags do
            local w = context.wantedTags[i]
            local sel = type(w) == "table" and (w.selector or w.tag) or w
            if sel and selectorMatches(sel, key, category, fact) then
                wantedMatch = true
                break
            end
        end
    end
    return {
        fullType = key,
        settlementID = context.settlementID,
        marketRevision = context.marketRevision,
        eventRevision = context.eventRevision,
        category = category,
        subcategory = fact and fact.subcategory or nil,
        marketApplied = context.marketAvailable == true
            and type(base) == "table",
        marketSupply = baseSupply,
        marketDemand = baseDemand,
        effectiveSupply = supply,
        effectiveDemand = demand,
        marketPressure = pressure,
        marketModifier = marketModifier,
        itemFlow = itemFlowVal,
        itemFlowNorm = itemFlowNorm,
        itemFlowMultiplier = itemFlowMultiplier,
        wantedMatch = wantedMatch,
        availabilityMultiplier = availabilityMultiplier,
        eventPriceMultiplier = eventPriceMultiplier,
        eventCount = eventCount,
        activeEventCount = context.activeEventCount or 0,
        reason = type(base) == "table" and context.marketAvailable == true
            and nil or (context.marketReason
                or "market_category_untracked"),
    }
end

-- Compute combined NPC + Player trade trait price multiplier (safe clamped 0.75..1.35).
-- side: "buy" (player buying from trader) or "sell" (player selling to trader).
function Pricing.ComputeTraitPriceMultiplier(traderTraits, playerTraits, side, isRare, isUtility)
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    if not tradeTraits then
        local ok, loaded = pcall(require, "DTCommon/DTCommon_TradeTraits")
        if ok and type(loaded) == "table" then tradeTraits = loaded end
    end
    if not tradeTraits or type(tradeTraits.GetCommerceModifiers) ~= "function" then
        return 1.0
    end
    local mult = 1.0
    local tm = tradeTraits.GetCommerceModifiers(traderTraits)
    local pm = tradeTraits.GetCommerceModifiers(playerTraits)
    if side == "sell" then
        -- Player selling TO trader: trader buyPriceMult & player playerSellMult
        mult = mult * (tonumber(tm.buyPriceMult) or 1.0)
        mult = mult * (tonumber(pm.playerSellMult) or 1.0)
    else
        -- Player buying FROM trader: trader sellPriceMult & player playerBuyMult
        mult = mult * (tonumber(tm.sellPriceMult) or 1.0)
        mult = mult * (tonumber(pm.playerBuyMult) or 1.0)
    end
    if isRare then
        mult = mult * (tonumber(tm.rareValueMult) or 1.0)
    end
    if isUtility then
        mult = mult * (tonumber(tm.utilityValueMult) or 1.0)
    end
    return clamp(mult, 0.75, 1.35, 1.0)
end

return Pricing
