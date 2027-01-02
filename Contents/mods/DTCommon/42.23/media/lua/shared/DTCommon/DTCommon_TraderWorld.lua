-- Canonical provider-agnostic DynamicTrading trader-world lifecycle.
-- DTCommon owns commercial/world intent. Representation providers own only
-- how a trader is spawned, moved, materialized, and observed.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderWorld = DTCommon.TraderWorld or {}

local World = DTCommon.TraderWorld
local Providers = DTCommon.TraderProviders
    or require "DTCommon/DTCommon_TraderProviderRegistry"
local Policy = DTCommon.CoreActorPolicy
    or require "DTCommon/DTCommon_CoreActorPolicy"
local Service = DTCommon.TraderService
local Directory = DTCommon.SettlementDirectory
local Storage = DTCommon.Storage

local Config = DTCommon.Config or require "DTCommon/DTCommon_Config"
local CommercialRouting = DTCommon.CommercialRouting
    or require "DTCommon/DTCommon_CommercialRouting"

World._journeyListeners = World._journeyListeners or {}

function World.SubscribeJourneyEvents(listener)
    if type(listener) ~= "function" then return function() end end
    World._journeyListeners[#World._journeyListeners + 1] = listener
    return function()
        for i = #World._journeyListeners, 1, -1 do
            if World._journeyListeners[i] == listener then
                table.remove(World._journeyListeners, i)
            end
        end
    end
end

function World.EmitJourneyEvent(eventKind, payload)
    local listeners = World._journeyListeners
    if type(listeners) ~= "table" then return end
    for i = 1, #listeners do
        local fn = listeners[i]
        if type(fn) == "function" then
            pcall(fn, eventKind, payload)
        end
    end
end

World.MAX_ROAMING_TRADERS = Config.GetMaxRoamingTraders()
World.INTERVAL_HOURS = 1
World.COOLDOWN_HOURS = 4
World.DEFAULT_ROLE = "roaming"
World.ProjectionDirty = World.ProjectionDirty == true

function World.GetCooldownHours()
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    if dep and type(dep.GetActorStopDurationHours) == "function" then
        return dep.GetActorStopDurationHours()
    end
    return math.max(1.0, tonumber(World.COOLDOWN_HOURS) or 4.0)
end

function World.GetMaxRoamingTraders()
    local limit = Config and type(Config.GetMaxRoamingTraders) == "function"
        and Config.GetMaxRoamingTraders()
        or tonumber(World.MAX_ROAMING_TRADERS) or 8
    World.MAX_ROAMING_TRADERS = limit
    return limit
end

World.LastTickSummary = World.LastTickSummary or {
    managed = 0, activeCount = 0, spawned = 0, departed = 0,
    advanced = 0, arrived = 0, skipped = "not_run",
}

local function authority()
    return Storage and type(Storage.IsAuthority) == "function"
        and Storage.IsAuthority() == true
end

local function worldAge(value)
    value = tonumber(value)
    if value ~= nil then return math.max(0, value) end
    local time = getGameTime and getGameTime() or nil
    if time and type(time.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(time:getWorldAgeHours()) or 0)
    end
    return 0
end

local function persist()
    if Storage and type(Storage.Touch) == "function"
        and type(Storage.Transmit) == "function"
    then
        Storage.Touch()
        Storage.Transmit()
        return true
    end
    if DTCommon.TraderStock
        and type(DTCommon.TraderStock.SaveAndTransmit) == "function"
    then
        return DTCommon.TraderStock.SaveAndTransmit()
    end
    return true
end

local function policyFor(record)
    return Policy and Policy.Get and Policy.Get(record) or nil
end

local function savePolicy(record, policy)
    if not record or not policy then return false end
    policy.worldRevision = math.max(0,
        math.floor(tonumber(policy.worldRevision) or 0)) + 1
    record.ca = policy
    persist()
    return true
end

local function activeProvider(record)
    local policy = policyFor(record)
    local id = policy and policy.provider or nil
    return id and Providers and Providers.Get(id) or nil, id, policy
end

local function _sortByTraderID(left, right)
    return tostring(left.traderID) < tostring(right.traderID)
end

local function sortByTraderID(output)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(output, _sortByTraderID)
    else
        for i = 2, #output do
            local item = output[i]
            local j = i - 1
            while j >= 1 and _sortByTraderID(item, output[j]) do
                output[j + 1] = output[j]
                j = j - 1
            end
            output[j + 1] = item
        end
    end
end

local function actorRendezvous()
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rv then return rv end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorRendezvous")
    return (type(loaded) == "table") and loaded or nil
end

local Internal = World.Internal or {}
World.Internal = Internal
Internal.Providers = Providers
Internal.Policy = Policy
Internal.Service = Service
Internal.Directory = Directory
Internal.Storage = Storage
Internal.Config = Config
Internal.CommercialRouting = CommercialRouting
Internal.authority = authority
Internal.worldAge = worldAge
Internal.persist = persist
Internal.policyFor = policyFor
Internal.savePolicy = savePolicy
Internal.activeProvider = activeProvider
Internal.sortByTraderID = sortByTraderID
Internal.actorRendezvous = actorRendezvous

function World.AdoptTrader(traderID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end

    local policy = policyFor(record)
    if not policy then return nil, "trader_policy_unavailable" end
    policy.worldManaged = spec.worldManaged ~= false
    policy.worldRole = tostring(spec.worldRole or policy.worldRole or World.DEFAULT_ROLE)
    policy.lifecycleState = tostring(spec.lifecycleState or policy.lifecycleState or "idle")
    if spec.provider then policy.provider = tostring(spec.provider) end
    if spec.providerState then policy.providerState = tostring(spec.providerState) end
    if spec.homeSettlementID and not policy.homeSettlementID then
        policy.homeSettlementID = tostring(spec.homeSettlementID)
    end
    if spec.currentSettlementID ~= nil then
        policy.currentSettlementID = spec.currentSettlementID
            and tostring(spec.currentSettlementID) or nil
    end
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0, tonumber(spec.cooldownUntil) or 0)
    end
    savePolicy(record, policy)
    return record
end

function World.MarkProjectionDirty()
    World.ProjectionDirty = true
    return true
end

function World.ConsumeProjectionDirty()
    if World.ProjectionDirty ~= true then return false end
    World.ProjectionDirty = false
    return true
end

require "DTCommon/DTCommon_TraderWorld_Population"
require "DTCommon/DTCommon_TraderWorld_Journey"
require "DTCommon/DTCommon_TraderWorld_Rendezvous"
require "DTCommon/DTCommon_TraderDepartureProvider"

function World.AdvanceTrader(traderID, now)
    if not authority() then return nil, "server_authority_required" end
    now = worldAge(now)
    local record = Service and Service.GetRecord and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, _, policy = activeProvider(record)
    if not provider then return nil, "provider_unavailable" end

    if policy.lifecycleState == "traveling"
        or policy.destinationSettlementID ~= nil
    then
        if type(provider.pollMovement) ~= "function" then
            return "external"
        end
        local ok, result, reason = pcall(provider.pollMovement, traderID, record, {
            now = now,
            journeyID = policy.journeyID,
            destinationSettlementID = policy.destinationSettlementID,
        })
        if not ok then return nil, tostring(result) end
        if result == false or result == nil then
            return nil, reason or "provider_poll_failed"
        end
        local status = type(result) == "table" and result.status or tostring(result)
        if status == "arrived" then
            local destination = type(result) == "table"
                and result.settlementID or policy.destinationSettlementID
            local isRendezvous = (policy.journeyKind == "rendezvous")
                or (type(result) == "table" and tostring(result.kind or "") == "RENDEZVOUS")
                or (destination == nil and policy.route and policy.route.active == true)
            if isRendezvous and not destination then
                World.MarkRendezvousArrived(traderID, now)
                return "arrived", "rendezvous_waiting"
            end
            local arrived, arriveReason = World.Arrive(traderID, destination, {
                now = now,
                journeyID = type(result) == "table" and result.journeyID or policy.journeyID,
                visitID = type(result) == "table" and result.visitID or nil,
                exchange = type(result) ~= "table" or result.exchange ~= false,
            })
            return arrived and "arrived" or nil, arriveReason
        end
        if status == "en_route" or status == "traveling" then
            if policy.journeyKind == "rendezvous" and type(World.CheckRendezvousApproachCall) == "function" then
                pcall(World.CheckRendezvousApproachCall, traderID, record, policy, provider, now)
            end
            return "en_route"
        end
        return status
    end

    if policy.cooldownUntil and now < policy.cooldownUntil then return "cooldown" end
    local rv = actorRendezvous()
    if rv and type(rv.IsActorHeld) == "function"
        and rv.IsActorHeld(policy.actorID or traderID, now) == true
    then
        return "held"
    end
    if type(provider.isConversationHeld) == "function" then
        local okHold, held = pcall(provider.isConversationHeld, traderID, record, now)
        if okHold and held == true then return "held" end
    end

    local current = policy.currentSettlementID or policy.homeSettlementID
    local destination, reason = nil, nil
    if policy.plannedNextSettlementID and Directory and type(Directory.Get) == "function" then
        local planned = Directory.Get(policy.plannedNextSettlementID)
        if type(planned) == "table" and planned.enabled ~= false
            and tostring(planned.settlementID or "") ~= tostring(current or "")
        then
            destination = planned
        end
    end
    if not destination then
        destination, reason = World.SelectDestination(traderID, current, now)
    end
    if not destination then return "idle", reason end
    local started, startReason = World.BeginJourney(traderID, destination.settlementID, { now = now })
    return started and "departed" or nil, startReason
end

-- Unified social escalation world handler (shared across DTAbstract & DTLive):
-- drops active rendezvous, marks projection dirty, and delegates physical/abstract
-- departure or aggro directly to the active representation provider.
function World.HandleSocialEscalation(traderID, record, player, outcome)
    if not authority() then return false, "server_authority_required" end
    record = record or (Service and Service.GetRecord and Service.GetRecord(traderID))
    if not record then return false, "trader_not_found" end
    outcome = tostring(outcome or "walk_away")
    local now = worldAge()
    local provider, _, policy = activeProvider(record)

    if outcome == "walk_away" then
        local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
        if dep and type(dep.ForceDepart) == "function" then
            local depRes = dep.ForceDepart(policy.actorID or traderID, "social_walkaway", {
                player = player,
                traderID = traderID,
                allowIdleDeparture = true,
            }, now)
            if type(depRes) == "table" and depRes.ok == true then
                World.MarkProjectionDirty()
                return true, outcome
            end
        end
    end

    -- Cancel any active rendezvous so a pissed-off caravan doesn't sit in the player's yard
    if type(policy.route) == "table" and policy.route.active == true
        and type(World.CancelRendezvous) == "function"
    then
        pcall(World.CancelRendezvous, traderID, { now = now, reason = "social_" .. outcome, polite = false })
    end

    if provider and type(provider.onSocialEscalation) == "function" then
        pcall(provider.onSocialEscalation, traderID, record, player, outcome, now)
    elseif outcome == "walk_away" and type(World.SelectDestination) == "function"
        and type(World.BeginJourney) == "function"
    then
        local current = policy.currentSettlementID or policy.homeSettlementID
        local dest = World.SelectDestination(traderID, current, now)
        if dest and dest.settlementID then
            pcall(World.BeginJourney, traderID, dest.settlementID, { now = now })
        end
    end

    World.MarkProjectionDirty()
    return true, outcome
end

-- Reconstructs any active rendezvous contract from persisted `ca.route` on load
-- (handles saves created before the Core `rendezvous` shard existed).
function World.ReconcileRendezvousContracts(now)
    if not authority() or not Service or type(Service.ForEach) ~= "function" then return 0 end
    local rv = actorRendezvous()
    if not rv or type(rv.StartContract) ~= "function" or type(rv.FindContractByTarget) ~= "function" then
        return 0
    end
    now = worldAge(now)
    local restored = 0
    Service.ForEach(function(traderID, record)
        if type(record) ~= "table" then return end
        local ca = type(record.ca) == "table" and record.ca or nil
        local route = ca and type(ca.route) == "table" and ca.route or nil
        if not route or route.active ~= true then return end
        local kind = tostring(route.kind or ca.journeyKind or "")
        if kind ~= "rendezvous" then return end
        local actorID = tostring(ca.actorID or traderID)
        if rv.FindContractByTarget(actorID) ~= nil or rv.FindContractByTarget(traderID) ~= nil then
            return
        end
        rv.StartContract({
            contractID = route.journeyID or ca.journeyID or ("rendezvous:" .. tostring(traderID)),
            actorID = actorID,
            targetID = tostring(traderID),
            playerKey = tostring(route.playerKey or "player:local"),
            domain = "dynamic_trading",
            destination = type(route.destination) == "table" and route.destination or nil,
            detourDistance = tonumber(route.distance) or 300,
            nowHours = tonumber(route.startedAt) or now,
            minExpectedValue = math.max(0, tonumber(route.minQuota) or 0),
            promisedFee = math.max(0, tonumber(route.promisedFee) or 0),
            promisedItemSelector = route.promisedItemSelector,
            promisedItemLabel = route.promisedItemLabel,
            force = true,
        })
        if route.waiting == true and type(rv.MarkArrived) == "function" then
            rv.MarkArrived(actorID, tonumber(route.arrivedAt) or now)
        end
        restored = restored + 1
    end)
    return restored
end

function World.Tick(force, now, options)
    options = type(options) == "table" and options or {}
    local summary = {
        managed = 0, activeCount = 0, spawned = 0, departed = 0,
        advanced = 0, arrived = 0, skipped = nil,
    }
    if not authority() then
        summary.skipped = "not_authority"
        return summary
    end
    now = worldAge(now)

    local rv = actorRendezvous()
    if not World._rendezvousReconciled then
        World._rendezvousReconciled = true
        pcall(World.ReconcileRendezvousContracts, now)
    end
    if rv and type(rv.EvaluateAllExpiries) == "function" then
        rv.EvaluateAllExpiries(now)
    end
    if rv and type(rv._contracts) == "table" and type(World.ResolvePendingRendezvousOutbid) == "function" then
        local nowSec = (type(getTimestamp) == "function" and tonumber(getTimestamp()))
            or (type(getTimeInMillis) == "function" and (tonumber(getTimeInMillis()) or 0) / 1000) or 0
        if nowSec > 0 then
            for _, c in pairs(rv._contracts) do
                if type(c) == "table" and c.domain == "dynamic_trading"
                    and type(c.pendingOutbid) == "table"
                    and nowSec >= (tonumber(c.pendingOutbid.expiresAtSec) or 0)
                then
                    pcall(World.ResolvePendingRendezvousOutbid, c.targetID, nowSec)
                end
            end
        end
    end
    summary.reconciliation = World.ReconcileProviders()
    local services = PsychopatzCore and PsychopatzCore.Services or nil
    local sustainabilityOwner = services and type(services.GetProvider) == "function"
        and services.GetProvider("world_sustainability_owner") or nil
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if not sustainabilityOwner
        and sw and sw.ResourceUpkeep
        and type(sw.ResourceUpkeep.TickRegistry) == "function"
        and type(sw.GetRuntimeRegistry) == "function"
    then
        local worldReg = sw.GetRuntimeRegistry()
        if worldReg then
            summary.resourceUpkeep = sw.ResourceUpkeep.TickRegistry(worldReg, now)
            if summary.resourceUpkeep and (summary.resourceUpkeep.updated or 0) > 0
                and sw.RuntimeStore and type(sw.RuntimeStore.MarkDirty) == "function"
            then
                sw.RuntimeStore.MarkDirty("dtcommon_resource_upkeep")
            end
        end
    end
    local managed = World.ListManaged(World.DEFAULT_ROLE)
    local spawnBudget = tonumber(options.spawnBudget)
        or (force == true and World.GetMaxRoamingTraders() or 1)
    local population = World.EnsurePopulation(now, spawnBudget, managed)
    summary.spawned = population.spawned or 0
    if population.skipped and summary.spawned == 0 then
        summary.skipped = population.skipped
    end

    local traders = summary.spawned > 0 and World.ListManaged(World.DEFAULT_ROLE) or managed
    summary.managed = #traders
    summary.activeCount = #traders
    local totalTraders = #traders
    local maxAdvance = (force == true) and totalTraders
        or math.max(1, math.min(totalTraders, math.floor(tonumber(options.advanceBudget) or 3)))
    World._economyCursor = math.max(0, math.floor(tonumber(World._economyCursor) or 0))
    for i = 1, maxAdvance do
        World._economyCursor = (World._economyCursor % totalTraders) + 1
        local entry = traders[World._economyCursor]
        local status = entry and World.AdvanceTrader(entry.traderID, now) or nil
        if status == "departed" then summary.departed = summary.departed + 1
        elseif status == "en_route" then summary.advanced = summary.advanced + 1
        elseif status == "arrived" then summary.arrived = summary.arrived + 1 end
    end
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local producer = rawget(DTCommon, "MarketEventProducer")
    local wanted = rawget(DTCommon, "WantedOrders")
    if mSvc and type(mSvc.List) == "function" and type(mSvc.Recover) == "function" then
        local recoveredCount = 0
        local markets = mSvc.List() or {}
        for i = 1, #markets do
            if recoveredCount >= 2 then break end
            local m = markets[i]
            local sid = m and m.settlementID
            local lastAt = tonumber(m and m.lastUpdateAt) or 0
            local elapsed = now - lastAt
            if sid and elapsed >= 6 then
                local _, changed = mSvc.Recover(sid, elapsed, { now = now })
                if producer and type(producer.EvaluateSettlement) == "function" then
                    pcall(producer.EvaluateSettlement, sid, { now = now })
                end
                if changed and wanted and type(wanted.GenerateForSettlement) == "function" then
                    pcall(wanted.GenerateForSettlement, sid, { now = now, commit = true })
                end
                recoveredCount = recoveredCount + 1
            end
        end
        summary.marketsRecovered = recoveredCount
    end
    if Service and type(Service.Restock) == "function" then
        local restockedCount = 0
        local residents = World.ListManaged("resident")
        for i = 1, #residents do
            if restockedCount >= 2 then break end
            local entry = residents[i]
            local pol = entry and entry.policy or nil
            local sid = pol and (pol.currentSettlementID or pol.homeSettlementID) or nil
            local restockMeta = pol and type(pol.restock) == "table" and pol.restock or nil
            local nextAt = restockMeta and tonumber(restockMeta.nextAt) or 0
            if sid and sid ~= "" and pol.lifecycleState ~= "traveling" and pol.lifecycleState ~= "retired"
                and now >= nextAt
            then
                local okRestock, res = pcall(Service.Restock, entry.traderID, {
                    authority = "server", atSettlement = true, settlementID = sid,
                    earned = true, now = now,
                })
                if okRestock and type(res) == "table" then
                    restockedCount = restockedCount + 1
                end
            end
        end
        summary.residentsRestocked = restockedCount
    end
    World.LastTickSummary = summary
    return summary
end

-- Subscribe once to Core ActorRendezvous outcomes so wasted detours emit
-- dt.player.time_waster reputation gossip and release waiting caravans.
local _rvMod = actorRendezvous()
if _rvMod and type(_rvMod.SubscribeOutcomes) == "function" and not World._rvOutcomeSubscribed then
    World._rvOutcomeSubscribed = true
    _rvMod.SubscribeOutcomes("dtcommon.trader_rendezvous", function(outcomeKind, contract, details)
        if type(contract) ~= "table" or contract.domain ~= "dynamic_trading" then return end
        local svc = Internal.Service
        local tid = tostring(contract.targetID or "")
        local rec = tid ~= "" and svc and type(svc.GetRecord) == "function" and svc.GetRecord(tid) or nil
        if not rec then return end
        local pol = policyFor(rec)
        if outcomeKind ~= "wasted" and outcomeKind ~= "fulfilled" then return end
        pol.lifecycleState, pol.journeyState, pol.journeyKind, pol.route = "idle", outcomeKind, nil, nil
        savePolicy(rec, pol)
        local prov = activeProvider(rec)
        if prov and type(prov.releaseRendezvous) == "function" then
            pcall(prov.releaseRendezvous, tid, rec, outcomeKind)
        end
        World.MarkProjectionDirty()
        local auth = PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.SocialAuthority or nil
        local actorID = pol.actorID or contract.actorID
        local at = contract.resolvedAtHours or worldAge()
        if outcomeKind == "wasted" then
            local isPartial = type(details) == "table" and details.partial == true
            if auth and type(auth.RecordAuthorizedEvent) == "function" and actorID then
                local appDelta = (type(details) == "table" and tonumber(details.approvalDelta))
                    or (isPartial and -4 or ((details and details.reason == "no_show") and -10 or -8))
                local respDelta = (type(details) == "table" and tonumber(details.respectDelta))
                    or (isPartial and -2 or -5)
                pcall(auth.RecordAuthorizedEvent, actorID, PsychopatzCore, {
                    targetKey = contract.playerKey, eventID = "dt:rv_wasted:" .. tostring(contract.contractID),
                    type = "trade.price_grievance", approvalDelta = appDelta,
                    respectDelta = respDelta, familiarityDelta = 1, authority = "server", authorized = true,
                    createdAt = at, worldAgeHours = at,
                    tags = isPartial
                        and { trade = true, rendezvous_shortfall = true, dynamic_trading = true }
                        or { trade = true, time_waster = true, dynamic_trading = true },
                })
            end
            if not isPartial then
                local dtGossip = rawget(DTCommon, "Gossip")
                if not dtGossip then
                    local modG = require "DTCommon/DTCommon_GossipDefinitions"
                    if type(modG) == "table" then dtGossip = modG end
                end
                if dtGossip and type(dtGossip.EmitPlayerReputation) == "function" then
                    pcall(dtGossip.EmitPlayerReputation, "player_time_waster", contract.playerName or "a drifter",
                        pol.currentSettlementID or pol.lastSettlementID or pol.homeSettlementID, at)
                end
            end
        elseif auth and type(auth.RecordAuthorizedEvent) == "function" and actorID then
            local isGenerous = (type(details) == "table" and details.generous == true)
                or contract.generous == true
            local appDelta = (type(details) == "table" and tonumber(details.approvalDelta))
                or (isGenerous and 6 or 3)
            local respDelta = (type(details) == "table" and tonumber(details.respectDelta))
                or (isGenerous and 4 or 2)
            pcall(auth.RecordAuthorizedEvent, actorID, PsychopatzCore, {
                targetKey = contract.playerKey, eventID = "dt:rv_fulfilled:" .. tostring(contract.contractID),
                type = "commercial_trade",
                approvalDelta = appDelta,
                respectDelta = respDelta,
                familiarityDelta = (type(details) == "table" and details.feeSettled == true) and 2 or (isGenerous and 2 or 1),
                authority = "server", authorized = true, createdAt = at, worldAgeHours = at,
                tags = { trade = true, rendezvous_fulfilled = true, dynamic_trading = true },
            })
        end
    end)
end

function World.LastSummary()
    return World.LastTickSummary
end

return World
