-- Optional Core actor policy bridge. DynamicTrading owns this compact merchant
-- policy and its stock/budget; PsychopatzCore remains authoritative for actor
-- identity, social state, and personal inventory.

DTCommon = DTCommon or {}
local Policy = DTCommon.CoreActorPolicy or {}
DTCommon.CoreActorPolicy = Policy

Policy.SCHEMA_VERSION = 1
Policy.MAX_PRICE_MODIFIER = 0.25
Policy.MAX_RECENT_VISIT_IDS = 32
Policy.PROVIDERS = Policy.PROVIDERS or {}
Policy.STATES = {
    abstract = true,
    materialized = true,
    released = true,
}

local function number(value, fallback)
    value = tonumber(value)
    if not value or value ~= value or value == math.huge
        or value == -math.huge
    then return fallback end
    return value
end

local function text(value, fallback)
    if type(value) ~= "string" or value == "" then return fallback end
    return value
end

local function bounded(value, low, high)
    return math.max(low, math.min(high, number(value, 0)))
end

local function playerKeys(player)
    local canonical = nil
    if PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.PlayerIdentity
        and type(PsychopatzCore.Actors.PlayerIdentity.GetTargetKey) == "function"
    then
        canonical = PsychopatzCore.Actors.PlayerIdentity.GetTargetKey(player)
    end
    if canonical then
        return { canonical }
    end
    if player and type(player.getUsername) == "function" then
        local username = player:getUsername()
        if username ~= nil and tostring(username) ~= "" then
            return { "player:user:" .. tostring(username) }
        end
    end
    if player and type(player.getOnlineID) == "function" then
        local id = player:getOnlineID()
        if id ~= nil then
            return { "player:online:" .. tostring(id) }
        end
    end
    return {}
end

local Internal = Policy.Internal or {}
Policy.Internal = Internal
Internal.number = number
Internal.text = text
Internal.bounded = bounded
Internal.playerKeys = playerKeys

function Policy.New(spec)
    spec = type(spec) == "table" and spec or {}
    local recentVisitIDs = {}
    local configuredVisitIDs = type(spec.recentVisitIDs) == "table"
        and spec.recentVisitIDs or {}
    for index = 1, math.min(Policy.MAX_RECENT_VISIT_IDS,
        #configuredVisitIDs) do
        local visitID = text(configuredVisitIDs[index], nil)
        if visitID then recentVisitIDs[#recentVisitIDs + 1] = visitID end
    end
    local lastVisitID = text(spec.lastVisitID, nil)
    local providerLease = type(spec.providerLease) == "table"
        and spec.providerLease or {}
    return {
        schemaVersion = Policy.SCHEMA_VERSION,
        actorID = text(spec.actorID or spec.actorId, nil),
        provider = text(spec.provider
            or providerLease.provider, nil),
        providerState = text(spec.providerState or providerLease.state, nil),
        providerLeaseID = text(spec.providerLeaseID or providerLease.leaseID,
            nil),
        providerBodyID = text(spec.providerBodyID or providerLease.bodyID,
            nil),
        returnProviderID = text(spec.returnProviderID, nil),
        providerRevision = math.max(0, math.floor(number(
            spec.providerRevision or providerLease.revision, 0))),
        available = spec.available ~= false,
        availabilityReason = text(spec.availabilityReason, nil),
        relationshipPricing = spec.relationshipPricing ~= false,
        priceBias = bounded(spec.priceBias, -Policy.MAX_PRICE_MODIFIER,
            Policy.MAX_PRICE_MODIFIER),
        restock = {
            intervalHours = math.max(0, number(spec.restockIntervalHours,
                number(spec.restock and spec.restock.intervalHours, 48))),
            nextAt = number(spec.restockNextAt,
                number(spec.restock and spec.restock.nextAt, 0)),
            earnedOnly = spec.restockEarnedOnly ~= false,
            lastAt = number(spec.restockLastAt,
                number(spec.restock and spec.restock.lastAt, 0)),
            count = math.max(0, math.floor(number(spec.restockCount,
                number(spec.restock and spec.restock.count, 0)))),
        },
        visitCount = math.max(0, math.floor(number(spec.visitCount, 0))),
        lastVisitAt = number(spec.lastVisitAt, 0),
        lastVisitID = lastVisitID,
        recentVisitIDs = recentVisitIDs,
        homeSettlementID = text(spec.homeSettlementID
            or spec.homeCommunityID, nil),
        currentSettlementID = text(spec.currentSettlementID
            or spec.currentCommunityID, nil),
        lastSettlementID = text(spec.lastSettlementID
            or spec.settlementID or spec.communityID, nil),
        destinationSettlementID = text(spec.destinationSettlementID
            or spec.destinationCommunityID or spec.destination
            or spec.nextSettlementID, nil),
        plannedNextSettlementID = text(spec.plannedNextSettlementID, nil),
        originSettlementID = text(spec.originSettlementID
            or spec.originCommunityID or spec.origin, nil),
        worldManaged = spec.worldManaged == true,
        worldRole = text(spec.worldRole, nil),
        lifecycleState = text(spec.lifecycleState, "idle"),
        journeyID = text(spec.journeyID, nil),
        journeyKind = text(spec.journeyKind, nil),
        journeyState = text(spec.journeyState, nil),
        route = type(spec.route) == "table" and spec.route or nil,
        cooldownUntil = math.max(0, number(spec.cooldownUntil, 0)),
        retiredAt = spec.retiredAt ~= nil and math.max(0, number(spec.retiredAt, 0)) or nil,
        worldRevision = math.max(0, math.floor(number(spec.worldRevision, 0))),
        specialtyID = text(spec.specialtyID, nil),
        targetBudget = spec.targetBudget ~= nil and math.max(0, math.floor(number(spec.targetBudget, 0))) or nil,
        quirk = text(spec.quirk, nil),
        wealth = type(spec.wealth) == "table" and spec.wealth or nil,
        fedUp = spec.fedUp == true and true or nil,
    }
end

function Policy.Normalize(value)
    if type(value) ~= "table" then return Policy.New() end
    local normalized = Policy.New(value)
    normalized.schemaVersion = Policy.SCHEMA_VERSION
    return normalized
end

function Policy.Bind(record, actorID, definition)
    if type(record) ~= "table" then return nil, "trader_required" end
    definition = type(definition) == "table" and definition or {}
    definition.actorID = actorID or definition.actorID
    record.ca = Policy.New(definition)
    return record.ca
end

function Policy.Get(record)
    if type(record) ~= "table" then return Policy.New() end
    return Policy.Normalize(record.ca)
end

function Policy.IsAvailable(record)
    local policy = Policy.Get(record)
    if policy.available ~= true then
        return false, policy.availabilityReason or "actor_unavailable"
    end
    local actorID = policy.actorID
    if actorID and actorID ~= "" then
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        local reg = actors and actors.DefaultRegistry or nil
        if reg and type(reg.GetLifecycleState) == "function"
            and reg:GetLifecycleState(actorID) == "RETIRED"
        then
            return false, "actor_retired"
        end
    end
    return true
end

function Policy.SetAvailable(record, available, reason)
    if type(record) ~= "table" then return nil, "trader_required" end
    local policy = Policy.Get(record)
    policy.available = available == true
    policy.availabilityReason = text(reason, nil)
    record.ca = policy
    return policy
end

function Policy.SetHomeSettlement(record, settlementID)
    if type(record) ~= "table" then return nil, "trader_required" end
    settlementID = text(settlementID, nil)
    if not settlementID then return nil, "settlement_required" end
    local policy = Policy.Get(record)
    local previousHome = policy.homeSettlementID
    policy.homeSettlementID = settlementID
    if not policy.currentSettlementID
        or policy.currentSettlementID == previousHome
    then
        policy.currentSettlementID = settlementID
    end
    record.ca = policy
    return policy
end

function Policy.SetCurrentSettlement(record, settlementID)
    if type(record) ~= "table" then return nil, "trader_required" end
    if settlementID ~= nil then
        settlementID = text(settlementID, nil)
        if not settlementID then return nil, "settlement_required" end
    end
    local policy = Policy.Get(record)
    policy.currentSettlementID = settlementID
    record.ca = policy
    return policy
end

function Policy.SetDestinationSettlement(record, settlementID)
    if type(record) ~= "table" then return nil, "trader_required" end
    if settlementID ~= nil then
        settlementID = text(settlementID, nil)
        if not settlementID then return nil, "settlement_required" end
    end
    local policy = Policy.Get(record)
    policy.destinationSettlementID = settlementID
    record.ca = policy
    return policy
end

function Policy.SetOriginSettlement(record, settlementID)
    if type(record) ~= "table" then return nil, "trader_required" end
    if settlementID ~= nil then
        settlementID = text(settlementID, nil)
        if not settlementID then return nil, "settlement_required" end
    end
    local policy = Policy.Get(record)
    policy.originSettlementID = settlementID
    record.ca = policy
    return policy
end

function Policy.SetProviderLease(record, lease)
    if type(record) ~= "table" then return nil, "trader_required" end
    if type(lease) ~= "table" then return nil, "provider_lease_required" end
    local policy = Policy.Get(record)
    if lease.actorID ~= nil and policy.actorID ~= tostring(lease.actorID) then
        return nil, "core_actor_mismatch"
    end
    if lease.provider ~= nil then
        local providerID = tostring(lease.provider)
        local registry = DTCommon and DTCommon.TraderProviders or nil
        if registry and type(registry.IsKnown) == "function"
            and not registry.IsKnown(providerID)
        then
            return nil, "provider_invalid"
        end
    end
    if lease.state ~= nil and not Policy.STATES[tostring(lease.state)] then
        return nil, "provider_state_invalid"
    end
    if tostring(lease.state or "") == "materialized"
        and text(lease.bodyID or lease.bodyId, nil) == nil
    then return nil, "body_id_required" end
    policy.provider = text(lease.provider, nil)
    policy.providerState = text(lease.state, nil)
    policy.providerLeaseID = text(lease.leaseID, nil)
    policy.providerBodyID = text(lease.bodyID, nil)
    policy.providerRevision = math.max(0, math.floor(number(lease.revision, 0)))
    record.ca = policy
    return policy
end

function Policy.ResolveActor(record)
    local actorID = Policy.Get(record).actorID
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actorID or not actors or type(actors.Get) ~= "function" then
        return nil, "core_actor_unavailable"
    end
    return actors.Get(actorID)
end

function Policy.PlayerKeys(player)
    return playerKeys(player)
end

function Policy.MarkVisit(record, options)
    options = type(options) == "table" and options or {}
    if options.authority ~= "server" then
        return nil, "server_authority_required"
    end
    local settlementID = text(options.settlementID or options.communityID, nil)
    if options.atSettlement ~= true or not settlementID then
        return nil, "settlement_required"
    end
    local policy = Policy.Get(record)
    local visitID = text(options.visitID, nil)
    if visitID then
        for index = 1, #policy.recentVisitIDs do
            if policy.recentVisitIDs[index] == visitID then
                return nil, "duplicate_visit"
            end
        end
    end
    policy.available = options.available ~= false
    policy.availabilityReason = nil
    policy.visitCount = policy.visitCount + 1
    policy.lastVisitAt = number(options.now, policy.lastVisitAt)
    policy.lastVisitID = visitID
    if visitID then
        policy.recentVisitIDs[#policy.recentVisitIDs + 1] = visitID
        while #policy.recentVisitIDs > Policy.MAX_RECENT_VISIT_IDS do
            table.remove(policy.recentVisitIDs, 1)
        end
    end
    policy.lastSettlementID = settlementID
    policy.currentSettlementID = settlementID
    record.ca = policy
    return policy
end

function Policy.Restock(record, stock, options)
    options = type(options) == "table" and options or {}
    if options.authority ~= "server" then
        return nil, "server_authority_required"
    end
    local settlementID = text(options.settlementID or options.communityID, nil)
    if options.atSettlement ~= true or not settlementID then
        return nil, "settlement_required"
    end
    if options.earned ~= true and Policy.Get(record).restock.earnedOnly then
        return nil, "restock_not_earned"
    end
    if not stock or type(stock.add) ~= "function" then
        return nil, "stock_unavailable"
    end
    local livingRestock = rawget(DTCommon, "TraderRestock")
    if livingRestock and type(livingRestock.Run) == "function" then
        return livingRestock.Run(record, stock, options)
    end
    return nil, "trader_restock_unavailable"
end

require "DTCommon/DTCommon_CoreActorPolicy_Social"

return Policy
