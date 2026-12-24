-- Canonical provider-agnostic DynamicTrading trader-world lifecycle.
-- DTCommon owns commercial/world intent. Representation providers own only
-- how a trader is spawned, moved, materialized, and observed.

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

local function providerOwnsRecord(traderID, record, providersList)
    local list = providersList
    if not list and Providers then
        list = type(Providers.ListReadOnly) == "function"
            and Providers.ListReadOnly() or Providers.List()
    end
    if not list then return false end
    for _, provider in ipairs(list) do
        if type(provider.ownsRecord) == "function" then
            local ok, owned = pcall(provider.ownsRecord, traderID, record)
            if ok and owned == true then return true, provider.id end
        end
    end
    return false
end

local function inferManaged(traderID, record, providersList)
    local policy = policyFor(record)
    if not policy then return false end
    if policy.worldManaged == true then return true end

    local owned, providerID = providerOwnsRecord(traderID, record, providersList)
    if owned then
        policy.worldManaged = true
        policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
        policy.provider = policy.provider or providerID
        policy.lifecycleState = policy.lifecycleState or "idle"
        savePolicy(record, policy)
        return true
    end
    return false
end

function World.AdoptTrader(traderID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end

    local policy = policyFor(record)
    if not policy then return nil, "trader_policy_unavailable" end
    policy.worldManaged = spec.worldManaged ~= false
    policy.worldRole = tostring(spec.worldRole
        or policy.worldRole or World.DEFAULT_ROLE)
    policy.lifecycleState = tostring(spec.lifecycleState
        or policy.lifecycleState or "idle")
    if spec.provider then policy.provider = tostring(spec.provider) end
    if spec.providerState then
        policy.providerState = tostring(spec.providerState)
    end
    if spec.homeSettlementID and not policy.homeSettlementID then
        policy.homeSettlementID = tostring(spec.homeSettlementID)
    end
    if spec.currentSettlementID ~= nil then
        policy.currentSettlementID = spec.currentSettlementID
            and tostring(spec.currentSettlementID) or nil
    end
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0,
            tonumber(spec.cooldownUntil) or 0)
    end
    savePolicy(record, policy)
    return record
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

function World.ListManaged(role)
    local output = {}
    if not Service or type(Service.ForEach) ~= "function" then return output end
    role = role and tostring(role) or nil
    local providersList = Providers and (
        type(Providers.ListReadOnly) == "function"
            and Providers.ListReadOnly() or Providers.List()
    ) or nil
    Service.ForEach(function(traderID, record)
        if inferManaged(traderID, record, providersList) then
            local policy = policyFor(record)
            if policy and (not role or policy.worldRole == role) then
                output[#output + 1] = {
                    traderID = traderID,
                    record = record,
                    policy = policy,
                }
            end
        end
    end)
    sortByTraderID(output)
    return output
end

function World.CountManaged(role)
    return #World.ListManaged(role)
end

function World.ListByProvider(providerID)
    providerID = tostring(providerID or "")
    local output = {}
    if providerID == "" or not Service
        or type(Service.ForEach) ~= "function"
    then
        return output
    end
    Service.ForEach(function(traderID, record)
        local policy = policyFor(record)
        if policy and tostring(policy.provider or "") == providerID then
            output[#output + 1] = {
                traderID = traderID,
                record = record,
                policy = policy,
            }
        end
    end)
    sortByTraderID(output)
    return output
end

function World.CountByProvider(providerID)
    return #World.ListByProvider(providerID)
end

World.ProjectionDirty = World.ProjectionDirty == true

function World.MarkProjectionDirty()
    World.ProjectionDirty = true
    return true
end

function World.ConsumeProjectionDirty()
    if World.ProjectionDirty ~= true then return false end
    World.ProjectionDirty = false
    return true
end

function World.SpawnTrader(providerID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    providerID = tostring(providerID or "")
    local provider = Providers and Providers.Get(providerID) or nil
    if not provider or type(provider.spawnTrader) ~= "function" then
        return nil, "spawn_provider_unavailable"
    end

    local request = {}
    for key, value in pairs(spec) do request[key] = value end
    request.provider = providerID
    request.worldRole = request.worldRole or World.DEFAULT_ROLE

    local ok, result, reason = pcall(provider.spawnTrader, request)
    if not ok then return nil, tostring(result) end
    if not result then return nil, reason or "spawn_failed" end

    local traderID = type(result) == "table"
        and result.traderID or result
    local adopted, adoptReason = World.AdoptTrader(traderID, {
        worldRole = request.worldRole,
        provider = providerID,
        lifecycleState = request.lifecycleState or "idle",
        homeSettlementID = type(result) == "table"
            and result.settlementID or request.homeSettlementID,
        currentSettlementID = type(result) == "table"
            and result.settlementID or request.currentSettlementID,
    })
    if not adopted then return nil, adoptReason end
    if type(result) ~= "table" then result = { traderID = traderID } end
    result.record = adopted
    World.MarkProjectionDirty()
    return result
end

local function hashToken(value)
    local hash = 0
    value = tostring(value or "")
    for i = 1, #value do
        hash = (hash * 31 + string.byte(value, i)) % 1000003
    end
    return hash
end

function World.SelectDestination(traderID, currentSettlementID, now, options)
    options = type(options) == "table" and options or {}
    if not Directory or type(Directory.List) ~= "function" then
        return nil, "settlement_directory_unavailable"
    end
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider = activeProvider(record)
    local candidates = {}
    for _, settlement in ipairs(Directory.List()) do
        if settlement.enabled ~= false
            and tostring(settlement.settlementID or "")
                ~= tostring(currentSettlementID or "")
        then
            local allowed = true
            if provider and type(provider.canTravelTo) == "function" then
                local ok, result = pcall(
                    provider.canTravelTo, traderID, record, settlement, now)
                allowed = ok and result ~= false
            end
            if allowed then
                local score = 0
                if provider and type(provider.scoreDestination) == "function" then
                    local ok, value = pcall(
                        provider.scoreDestination,
                        traderID, record, settlement, now)
                    if ok then score = tonumber(value) or 0 end
                elseif CommercialRouting and type(CommercialRouting.ScoreDestination) == "function" then
                    local ok, value = pcall(
                        CommercialRouting.ScoreDestination,
                        traderID, record, settlement, { at = now })
                    if ok then score = tonumber(value) or 0 end
                end
                candidates[#candidates + 1] = {
                    settlement = settlement,
                    score = math.max(-100, math.min(100, score)),
                }
            end
        end
    end
    if #candidates == 0 then return nil, "no_destination" end
    local cmp = function(left, right)
        if left.score ~= right.score then return left.score > right.score end
        return tostring(left.settlement.settlementID)
            < tostring(right.settlement.settlementID)
    end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(candidates, cmp)
    else
        for i = 2, #candidates do
            local item = candidates[i]
            local j = i - 1
            while j >= 1 and cmp(item, candidates[j]) do
                candidates[j + 1] = candidates[j]
                j = j - 1
            end
            candidates[j + 1] = item
        end
    end
    local bestScore = candidates[1].score
    local minimumScore = tonumber(options.minScore)
    if minimumScore ~= nil and bestScore < minimumScore then
        return nil, "destination_score_below_minimum"
    end
    local top = {}
    for _, entry in ipairs(candidates) do
        if entry.score ~= bestScore then break end
        top[#top + 1] = entry.settlement
    end
    local seed = hashToken(traderID)
        + math.floor(worldAge(now))
        + math.floor(tonumber(policyFor(record).visitCount) or 0)
    local index = (seed % #top) + 1
    return top[index]
end

local function newJourneyID(traderID, destinationSettlementID, now, revision)
    return table.concat({
        "dtworld",
        tostring(traderID),
        tostring(destinationSettlementID),
        tostring(math.floor(worldAge(now) * 1000)),
        tostring(math.floor(tonumber(revision) or 0) + 1),
    }, ":")
end

function World.BeginJourney(traderID, destinationSettlementID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, providerID, policy = activeProvider(record)
    if not provider then return nil, "provider_unavailable" end
    if type(provider.startMovement) ~= "function" then
        return nil, "provider_movement_unavailable"
    end
    local destination = Directory and Directory.Get
        and Directory.Get(destinationSettlementID) or nil
    if not destination then return nil, "destination_not_found" end

    local now = worldAge(spec.now)
    local origin = policy.currentSettlementID or policy.homeSettlementID
    local journeyID = tostring(spec.journeyID
        or newJourneyID(traderID, destinationSettlementID, now,
            policy.worldRevision))
    local request = {
        journeyID = journeyID,
        originSettlementID = origin,
        destinationSettlementID = tostring(destinationSettlementID),
        destination = destination,
        now = now,
        reason = spec.reason or "dtcommon_world_departure",
    }
    local ok, result, reason = pcall(
        provider.startMovement, traderID, record, request)
    if not ok then return nil, tostring(result) end
    if result == false or result == nil then
        return nil, reason or "provider_movement_rejected"
    end
    if type(result) == "string" then
        request.providerReason = result
    elseif type(result) == "table" then
        request.providerResult = result
        if result.journeyID then journeyID = tostring(result.journeyID) end
    end

    policy = policyFor(record)
    policy.worldManaged = true
    policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
    policy.originSettlementID = origin
    policy.currentSettlementID = nil
    policy.destinationSettlementID = tostring(destinationSettlementID)
    policy.lifecycleState = "traveling"
    policy.journeyID = journeyID
    policy.journeyKind = tostring(spec.journeyKind or "settlement")
    policy.journeyState = "en_route"
    policy.route = nil
    policy.cooldownUntil = 0
    savePolicy(record, policy)
    World.EmitJourneyEvent("departed", {
        traderID = traderID,
        provider = providerID,
        journeyID = journeyID,
        journeyKind = policy.journeyKind,
        originSettlementID = origin,
        destinationSettlementID = tostring(destinationSettlementID),
    })

    return {
        traderID = traderID,
        provider = providerID,
        journeyID = journeyID,
        originSettlementID = origin,
        destinationSettlementID = tostring(destinationSettlementID),
    }
end

function World.BeginExternalJourney(traderID, destinationSettlementID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    destinationSettlementID = tostring(destinationSettlementID or "")
    if destinationSettlementID == "" then
        return nil, "destination_required"
    end
    local destination = Directory and Directory.Get
        and Directory.Get(destinationSettlementID) or nil
    if not destination and spec.validatedDestination ~= true then
        return nil, "destination_not_found"
    end

    local policy = policyFor(record)
    local now = worldAge(spec.now)
    local origin = spec.originSettlementID
        or policy.currentSettlementID
        or policy.homeSettlementID
    local journeyID = tostring(spec.journeyID
        or newJourneyID(traderID, destinationSettlementID, now,
            policy.worldRevision))

    policy.worldManaged = true
    policy.worldRole = tostring(spec.worldRole
        or policy.worldRole or World.DEFAULT_ROLE)
    policy.originSettlementID = origin and tostring(origin) or nil
    policy.currentSettlementID = nil
    policy.destinationSettlementID = destinationSettlementID
    policy.lifecycleState = tostring(spec.lifecycleState or "traveling")
    policy.journeyID = journeyID
    policy.journeyState = tostring(spec.journeyState or "en_route")
    savePolicy(record, policy)

    if spec.available ~= nil then
        if Service and type(Service.SetActorAvailability) == "function" then
            Service.SetActorAvailability(
                traderID,
                spec.available == true,
                spec.availabilityReason
            )
        elseif Policy and type(Policy.SetAvailable) == "function" then
            Policy.SetAvailable(record, spec.available == true,
                spec.availabilityReason)
            record.s = spec.available == true
                and DTCommon.STATUS_READY or DTCommon.STATUS_AWAY
            savePolicy(record, Policy.Get(record))
        end
    end

    return {
        traderID = traderID,
        journeyID = journeyID,
        originSettlementID = origin,
        destinationSettlementID = destinationSettlementID,
    }
end

function World.UpdateExternalState(traderID, spec)
    if not authority() then return false, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = policyFor(record)

    if spec.currentProvided == true then
        policy.currentSettlementID = spec.currentSettlementID
            and tostring(spec.currentSettlementID) or nil
    end
    if spec.originProvided == true then
        policy.originSettlementID = spec.originSettlementID
            and tostring(spec.originSettlementID) or nil
    end
    if spec.destinationProvided == true then
        policy.destinationSettlementID = spec.destinationSettlementID
            and tostring(spec.destinationSettlementID) or nil
    end
    if spec.lifecycleState ~= nil then
        policy.lifecycleState = tostring(spec.lifecycleState)
    end
    if spec.journeyID ~= nil then
        policy.journeyID = tostring(spec.journeyID)
    end
    if spec.journeyState ~= nil then
        policy.journeyState = tostring(spec.journeyState)
    end
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0,
            tonumber(spec.cooldownUntil) or 0)
    end
    savePolicy(record, policy)

    if spec.available ~= nil then
        if Service and type(Service.SetActorAvailability) == "function" then
            Service.SetActorAvailability(
                traderID,
                spec.available == true,
                spec.availabilityReason
            )
        elseif Policy and type(Policy.SetAvailable) == "function" then
            Policy.SetAvailable(record, spec.available == true,
                spec.availabilityReason)
            record.s = spec.available == true
                and DTCommon.STATUS_READY or DTCommon.STATUS_AWAY
            savePolicy(record, Policy.Get(record))
        end
    end
    return true
end

function World.ReportJourneyState(traderID, state, spec)
    if not authority() then return false, "server_authority_required" end
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = policyFor(record)
    if spec and spec.journeyID and policy.journeyID
        and tostring(spec.journeyID) ~= tostring(policy.journeyID)
    then
        return false, "journey_identity_mismatch"
    end
    policy.lifecycleState = state == "arrived" and "arriving"
        or state == "en_route" and "traveling"
        or tostring(state or policy.lifecycleState or "idle")
    policy.journeyState = tostring(state or policy.journeyState or "")
    savePolicy(record, policy)
    return true
end

function World.Arrive(traderID, settlementID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    settlementID = tostring(settlementID or "")
    if settlementID == "" then return nil, "settlement_required" end
    local policy = policyFor(record)
    local now = worldAge(spec.now)
    local journeyID = tostring(spec.journeyID
        or policy.journeyID
        or ("arrival:" .. traderID .. ":" .. settlementID
            .. ":" .. tostring(math.floor(now * 1000))))
    local visitID = tostring(spec.visitID
        or ("dtworld:" .. journeyID .. ":" .. settlementID))

    local result, reason = Service.MarkSettlementVisit(traderID, {
        authority = "server",
        atSettlement = true,
        settlementID = settlementID,
        visitID = visitID,
        now = now,
        exchange = spec.exchange ~= false,
        restock = spec.restock == true,
        earned = spec.earned,
        available = spec.available,
    })
    local duplicate = result == nil and reason == "duplicate_visit"
    if not result and not duplicate then return nil, reason end

    policy = policyFor(record)
    policy.worldManaged = true
    policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
    policy.originSettlementID = policy.originSettlementID
        or policy.lastSettlementID
    policy.currentSettlementID = settlementID
    policy.destinationSettlementID = nil
    policy.lifecycleState = "cooldown"
    policy.journeyID = journeyID
    policy.journeyKind = "settlement"
    policy.journeyState = "arrived"
    policy.route = nil
    if CommercialRouting and type(CommercialRouting.PushRecentSettlement) == "function" then
        policy.recentSettlements = CommercialRouting.PushRecentSettlement(
            policy.recentSettlements, settlementID, CommercialRouting.MAX_RECENT_SETTLEMENTS)
    end
    policy.cooldownUntil = now + math.max(0,
        tonumber(spec.cooldownHours) or World.COOLDOWN_HOURS)
    savePolicy(record, policy)
    if not duplicate then
        local dtGossip = rawget(DTCommon, "Gossip")
        if not dtGossip then
            local okG, loadedG = pcall(require, "DTCommon/DTCommon_GossipDefinitions")
            if okG and type(loadedG) == "table" then dtGossip = loadedG end
        end
        if dtGossip and type(dtGossip.SpreadOnArrival) == "function" then
            pcall(dtGossip.SpreadOnArrival, traderID, settlementID, now, record)
        end
    end
    World.EmitJourneyEvent("arrived_settlement", {
        traderID = traderID,
        settlementID = settlementID,
        visitID = visitID,
        journeyID = journeyID,
        duplicate = duplicate,
    })

    return {
        traderID = traderID,
        settlementID = settlementID,
        visitID = visitID,
        journeyID = journeyID,
        duplicate = duplicate,
        visit = result,
    }, duplicate and "duplicate_visit" or "arrived"
end

function World.SetIdle(traderID, spec)
    if not authority() then return false, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = policyFor(record)
    if spec.currentSettlementID ~= nil then
        policy.currentSettlementID = spec.currentSettlementID
            and tostring(spec.currentSettlementID) or nil
    end
    policy.destinationSettlementID = nil
    policy.lifecycleState = "idle"
    policy.journeyState = spec.journeyState or "idle"
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0,
            tonumber(spec.cooldownUntil) or 0)
    end
    savePolicy(record, policy)
    return true
end

local function actorRendezvous()
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rv then return rv end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorRendezvous")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function hasTimeWasterRumor(record)
    local ca = type(record) == "table" and type(record.ca) == "table" and record.ca or nil
    local rumors = ca and type(ca.knownRumors) == "table" and ca.knownRumors or nil
    if rumors then
        for i = 1, #rumors do
            if type(rumors[i]) == "table" and tostring(rumors[i].event or "") == "dt.player.time_waster" then
                return true
            end
        end
    end
    local gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if gossip and type(gossip.GetRecent) == "function" then
        local recent = gossip.GetRecent({ event = "dt.player.time_waster", limit = 4 })
        if type(recent) == "table" and #recent > 0 then
            return true
        end
    end
    return false
end

local function playerIdentityInfo(player)
    local pKey = "player:local"
    local pName = nil
    if player then
        if Policy and type(Policy.PlayerKeys) == "function" then
            local keys = Policy.PlayerKeys(player)
            if type(keys) == "table" and keys[1] then pKey = tostring(keys[1]) end
        end
        if type(player.getDisplayName) == "function" then
            local ok, v = pcall(player.getDisplayName, player)
            if ok and v and tostring(v) ~= "" then pName = tostring(v) end
        end
        if not pName and type(player.getUsername) == "function" then
            local ok, v = pcall(player.getUsername, player)
            if ok and v and tostring(v) ~= "" then pName = tostring(v) end
        end
    end
    return pKey, pName
end

local function computeMinRendezvousValue(dist)
    local scale = 1.0
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw and type(gw.GetPriceScaleFactor) == "function" then
        local ok, s = pcall(gw.GetPriceScaleFactor)
        if ok and tonumber(s) and tonumber(s) > 0 then scale = tonumber(s) end
    end
    local base = math.max(40, math.floor((tonumber(dist) or 0) * 0.15))
    return math.max(20, math.floor(base * scale + 0.5))
end

function World.MarkRendezvousArrived(traderID, now, opts)
    if not authority() then return nil, "server_authority_required" end
    local record = Service and Service.GetRecord and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = policyFor(record)
    now = worldAge(now)
    policy.lifecycleState = "waiting"
    policy.journeyState = "waiting"
    policy.journeyKind = "rendezvous"
    if type(policy.route) ~= "table" then
        policy.route = {
            active = true,
            kind = "rendezvous",
            journeyID = policy.journeyID,
        }
    end
    policy.route.active = true
    policy.route.waiting = true
    policy.route.arrivedAt = now
    savePolicy(record, policy)
    World.MarkProjectionDirty()
    local rv = actorRendezvous()
    if rv and type(rv.MarkArrived) == "function" then
        rv.MarkArrived(policy.actorID or traderID, now, opts)
    end
    World.EmitJourneyEvent("arrived_rendezvous", {
        traderID = traderID,
        journeyID = policy.journeyID,
        waiting = true,
    })
    return true, "rendezvous_waiting"
end

function World.CancelRendezvous(traderID, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local record = Service and Service.GetRecord and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local policy = policyFor(record)
    local now = worldAge(spec.now)
    local rv = actorRendezvous()
    local status = "cancelled_polite"
    if rv and type(rv.CancelContract) == "function" then
        local _, cancelStatus = rv.CancelContract(policy.actorID or traderID, now, spec)
        if cancelStatus then status = cancelStatus end
    end
    policy.lifecycleState = "idle"
    policy.journeyState = "cancelled"
    policy.journeyKind = nil
    policy.route = nil
    policy.destinationSettlementID = nil
    savePolicy(record, policy)
    World.MarkProjectionDirty()
    World.EmitJourneyEvent("cancelled_rendezvous", {
        traderID = traderID,
        status = status,
    })
    return { traderID = traderID, status = status }, status
end

function World.RouteToPosition(traderID, position, spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    if type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return nil, "destination_position_required"
    end
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, providerID, policy = activeProvider(record)
    if not provider or type(provider.startMovement) ~= "function" then
        return nil, "provider_movement_unavailable"
    end

    local now = worldAge(spec.now)
    local destPos = {
        x = tonumber(position.x),
        y = tonumber(position.y),
        z = tonumber(position.z) or 0,
    }
    local curPos = type(provider.getPosition) == "function"
        and provider.getPosition(traderID, record, now) or nil
    local dist = 0
    if type(curPos) == "table" and tonumber(curPos.x) and tonumber(curPos.y) then
        local spatial = PsychopatzCore and PsychopatzCore.SpatialRelation or nil
        if spatial and type(spatial.Between) == "function" then
            local rel = spatial.Between({ x = tonumber(curPos.x), y = tonumber(curPos.y) }, destPos)
            dist = (rel and tonumber(rel.horizontalDistance)) or 0
        else
            local dx = destPos.x - tonumber(curPos.x)
            local dy = destPos.y - tonumber(curPos.y)
            dist = math.sqrt(dx * dx + dy * dy)
        end
    end

    -- Unified Core ActorRendezvous willingness & time-waster refusal evaluation
    -- (identical across DTAbstract and DTLive).
    local rv = actorRendezvous()
    local pKey, pName = playerIdentityInfo(spec.player)
    local actorID = tostring(policy.actorID or traderID)
    if rv and type(rv.EvaluateSummon) == "function" and spec.force ~= true then
        local rel = nil
        if spec.player and Policy and type(Policy.QuerySocialProjection) == "function" then
            local okP, proj = pcall(Policy.QuerySocialProjection, record, spec.player)
            if okP and type(proj) == "table" then rel = proj end
        end
        local eval = rv.EvaluateSummon({
            actorID = actorID,
            playerKey = pKey,
            nowHours = now,
            distance = dist,
            relationship = rel,
            isEnRoute = policy.lifecycleState == "traveling"
                or tostring(record.s or "") == tostring(DTCommon.STATUS_AWAY or "AWAY"),
            hasTimeWasterRumor = hasTimeWasterRumor(record),
            retired = tostring(record.s or "") == tostring(DTCommon.STATUS_RETIRED or "RETIRED"),
        })
        if eval and eval.accepted ~= true then
            return nil, tostring(eval.reason or "summon_refused")
        end
    end

    local journeyID = spec.journeyID
        or ("rendezvous:" .. tostring(traderID) .. ":" .. tostring(math.floor(now * 100)))

    local ok, moved, reason = pcall(provider.startMovement, traderID, record, {
        now = now,
        journeyID = journeyID,
        destinationPosition = destPos,
        destinationKind = spec.destinationKind or "RENDEZVOUS",
        destinationLabel = spec.destinationLabel or "Player Rendezvous",
    })
    if not ok then return nil, tostring(moved) end
    if not moved then return nil, reason or "movement_start_failed" end

    policy.provider = policy.provider or providerID
    policy.worldManaged = true
    local alreadyWaiting = type(moved) == "table" and tostring(moved.status or "") == "waiting"
    policy.lifecycleState = alreadyWaiting and "waiting" or "traveling"
    policy.journeyID = type(moved) == "table" and moved.journeyID or journeyID
    policy.journeyKind = "rendezvous"
    policy.journeyState = type(moved) == "table" and moved.status or "en_route"
    policy.destinationSettlementID = nil
    policy.cooldownUntil = 0
    local speed = tonumber(provider.DEFAULT_SPEED) or 60
    local etaHours = alreadyWaiting and 0 or (dist > 0 and (dist / math.max(1, speed)) or 0)
    policy.route = {
        active = true,
        waiting = alreadyWaiting,
        kind = "rendezvous",
        journeyID = policy.journeyID,
        destination = destPos,
        etaHours = math.floor(etaHours * 10 + 0.5) / 10,
    }
    savePolicy(record, policy)
    if rv and type(rv.StartContract) == "function" then
        rv.StartContract({
            contractID = policy.journeyID,
            actorID = actorID,
            targetID = traderID,
            playerKey = pKey,
            playerName = pName,
            domain = "dynamic_trading",
            destination = destPos,
            detourDistance = dist,
            nowHours = now,
            minExpectedValue = computeMinRendezvousValue(dist),
        })
        if alreadyWaiting and type(rv.MarkArrived) == "function" then
            rv.MarkArrived(actorID, now)
        end
    end
    World.MarkProjectionDirty()
    World.EmitJourneyEvent("departed", {
        traderID = traderID,
        provider = providerID,
        journeyID = policy.journeyID,
        journeyKind = "rendezvous",
        destination = destPos,
    })

    return {
        traderID = traderID,
        journeyID = policy.journeyID,
        status = policy.journeyState,
        distance = math.floor(dist + 0.5),
        etaHours = policy.route.etaHours,
    }
end

function World.AdvanceTrader(traderID, now)
    if not authority() then return nil, "server_authority_required" end
    now = worldAge(now)
    local record = Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, _, policy = activeProvider(record)
    if not provider then return nil, "provider_unavailable" end

    if policy.lifecycleState == "traveling"
        or policy.destinationSettlementID ~= nil
    then
        if type(provider.pollMovement) ~= "function" then
            return "external"
        end
        local ok, result, reason = pcall(
            provider.pollMovement, traderID, record, {
                now = now,
                journeyID = policy.journeyID,
                destinationSettlementID = policy.destinationSettlementID,
            })
        if not ok then return nil, tostring(result) end
        if result == false or result == nil then
            return nil, reason or "provider_poll_failed"
        end
        local status = type(result) == "table"
            and result.status or tostring(result)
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
            local arrived, arriveReason = World.Arrive(
                traderID, destination, {
                    now = now,
                    journeyID = type(result) == "table"
                        and result.journeyID or policy.journeyID,
                    visitID = type(result) == "table"
                        and result.visitID or nil,
                    exchange = type(result) ~= "table"
                        or result.exchange ~= false,
                })
            return arrived and "arrived" or nil, arriveReason
        end
        if status == "en_route" or status == "traveling" then
            return "en_route"
        end
        return status
    end

    if policy.cooldownUntil and now < policy.cooldownUntil then
        return "cooldown"
    end
    local rv = actorRendezvous()
    if rv and type(rv.IsActorHeld) == "function"
        and rv.IsActorHeld(policy.actorID or traderID, now) == true
    then
        return "held"
    end
    if type(provider.isConversationHeld) == "function" then
        local okHold, held = pcall(provider.isConversationHeld, traderID, record, now)
        if okHold and held == true then
            return "held"
        end
    end

    local current = policy.currentSettlementID or policy.homeSettlementID
    local destination, reason =
        World.SelectDestination(traderID, current, now)
    if not destination then return "idle", reason end
    local started, startReason = World.BeginJourney(
        traderID, destination.settlementID, { now = now })
    return started and "departed" or nil, startReason
end

local function providerForSpawn(context)
    if not Providers then return nil end
    return Providers.Select("spawnTrader", context)
end

function World.ReconcileProviders()
    local summary = { checked = 0, changed = 0, failed = 0, rebound = 0 }
    if not Service or type(Service.ForEach) ~= "function" then return summary end
    local fallbackAbstract = Providers and Providers.Get("DTAbstract") or nil
    Service.ForEach(function(traderID, record)
        local provider, providerID, policy = activeProvider(record)
        -- Mid-save hotswap: if a trader's physical provider (e.g. DTLive) is no longer
        -- loaded, seamlessly rebind the record to DTAbstract without losing stock/budget/archetype.
        if not provider and providerID and providerID ~= "DTAbstract" and fallbackAbstract
            and policy and policy.actorID and tostring(policy.actorID) ~= ""
        then
            policy.previousProvider = providerID
            policy.provider = "DTAbstract"
            policy.providerState = "abstract"
            policy.worldManaged = policy.worldManaged ~= false
            policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
            policy.lifecycleState = policy.lifecycleState == "traveling" and "idle" or (policy.lifecycleState or "idle")
            policy.journeyID = nil
            policy.journeyState = nil
            policy.destinationSettlementID = nil
            record.ca = policy
            summary.rebound = summary.rebound + 1
            summary.changed = summary.changed + 1
            provider = fallbackAbstract
            print("[DT][INFO] provider_hotswap trader=" .. tostring(traderID)
                .. " " .. tostring(providerID) .. "->DTAbstract")
        end
        if provider and type(provider.reconcileRecord) == "function" then
            summary.checked = summary.checked + 1
            local ok, accepted, reason = pcall(
                provider.reconcileRecord, traderID, record)
            if not ok or accepted == false then
                summary.failed = summary.failed + 1
            elseif reason == "changed" then
                summary.changed = summary.changed + 1
            end
        end
    end)
    if summary.changed > 0 then
        persist()
    end
    return summary
end

function World.EnsurePopulation(now, spawnBudget, precomputedManaged)
    if not authority() then
        return { managed = 0, spawned = 0, skipped = "not_authority" }
    end
    now = worldAge(now)
    local managed = type(precomputedManaged) == "table"
        and precomputedManaged or World.ListManaged(World.DEFAULT_ROLE)
    local summary = {
        managed = #managed,
        spawned = 0,
        skipped = nil,
    }
    local maxTraders = World.GetMaxRoamingTraders()
    if #managed >= maxTraders then
        summary.skipped = "at_capacity"
        return summary
    end

    local provider = providerForSpawn({
        role = World.DEFAULT_ROLE,
        now = now,
    })
    if not provider then
        summary.skipped = "spawn_provider_unavailable"
        return summary
    end

    local needed = maxTraders - #managed
    local budget = math.min(
        math.max(1, math.floor(tonumber(spawnBudget) or 1)),
        needed
    )
    for index = 1, budget do
        local result, reason = World.SpawnTrader(provider.id, {
            worldRole = World.DEFAULT_ROLE,
            sequence = #managed + index,
            now = now,
        })
        if not result then
            summary.skipped = reason or "spawn_failed"
            print("[DT][WARN] ensure_population_spawn_failed provider="
                .. tostring(provider.id) .. " seq=" .. tostring(#managed + index)
                .. " reason=" .. tostring(summary.skipped))
            break
        end
        summary.spawned = summary.spawned + 1
        summary.managed = summary.managed + 1
    end
    return summary
end

-- Unified canonical caravan adoption hook called by Core PopulationRegistry's
-- `dt.caravan` `onCommitted` callback so PopulationDirector-generated caravans
-- (in ProjectHoomans/DTLive) and DTAbstract caravans share ONE trader/Radio-OS path.
function World.AdoptCanonicalCaravanGroup(canonicalGroup, plan, ctx)
    if not authority() or type(canonicalGroup) ~= "table" then
        return nil, "invalid_canonical_caravan"
    end
    if not Service or type(Service.Create) ~= "function" then
        return nil, "trader_service_unavailable"
    end
    local memberIDs = (type(canonicalGroup.memberIds) == "table" and canonicalGroup.memberIds)
        or (type(canonicalGroup.memberActorIDs) == "table" and canonicalGroup.memberActorIDs)
        or (type(plan) == "table" and type(plan.memberActorIDs) == "table" and plan.memberActorIDs)
        or {}
    local leaderID = tostring(
        canonicalGroup.leaderActorID
            or (type(plan) == "table" and plan.leaderActorID)
            or memberIDs[1]
            or ""
    )
    if leaderID == "" then return nil, "leader_actor_required" end

    local existingID = nil
    if type(Service.ForEach) == "function" then
        Service.ForEach(function(tid, rec)
            if existingID or type(rec) ~= "table" then return end
            local ca = type(rec.ca) == "table" and rec.ca or {}
            if tostring(ca.actorID or "") == leaderID or tostring(rec.l or "") == leaderID then
                existingID = tid
            end
        end)
    end
    if existingID then return existingID, "already_adopted" end

    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local gen = sw and sw.Generation or nil
    local factionID = tostring(canonicalGroup.factionID or (type(plan) == "table" and plan.factionID) or "")
    local traderID = (gen and type(gen.EntityID) == "function")
        and gen.EntityID("trader", factionID ~= "" and factionID or leaderID, "dt", 1, "caravan")
        or ("tr_pop_" .. tostring(leaderID))

    local displayName = nil
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local actorReg = actors and actors.DefaultRegistry or nil
    local coreActor = actorReg and type(actorReg.Get) == "function" and actorReg:Get(leaderID) or nil
    if coreActor and type(coreActor.identity) == "table" and coreActor.identity.displayName then
        displayName = coreActor.identity.displayName
    elseif PNC and PNC.Registry and type(PNC.Registry.Get) == "function" then
        local rec = PNC.Registry.Get(leaderID)
        if type(rec) == "table" then
            displayName = (type(rec.identity) == "table" and rec.identity.displayName)
                or rec.displayName or rec.name
        end
    end

    local hasLiveProvider = Providers and Providers.Get and Providers.Get("DTLive") ~= nil and PNC ~= nil
    local providerID = hasLiveProvider and "DTLive" or "DTAbstract"
    local createdID, record = Service.Create({
        traderID = traderID,
        displayName = displayName,
        caravanID = "caravan_" .. (factionID ~= "" and factionID or leaderID),
        abstractAccessEnabled = true,
        actorID = leaderID,
        provider = providerID,
        providerState = "abstract",
        worldManaged = true,
        worldRole = World.DEFAULT_ROLE,
        lifecycleState = "idle",
    })
    if not createdID or not record then
        return nil, "trader_create_failed"
    end
    if hasLiveProvider and type(Service.BindFaction) == "function" then
        Service.BindFaction(createdID, factionID, leaderID, memberIDs)
    elseif type(Service.BindActorGroup) == "function" then
        Service.BindActorGroup(createdID, factionID, leaderID, memberIDs)
    end
    World.MarkProjectionDirty()
    return createdID, "adopted"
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
    if rv and type(rv.EvaluateAllExpiries) == "function" then
        rv.EvaluateAllExpiries(now)
    end
    summary.reconciliation = World.ReconcileProviders()
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if sw and sw.ResourceUpkeep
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
    local population = World.EnsurePopulation(
        now,
        spawnBudget,
        managed
    )
    summary.spawned = population.spawned or 0
    if population.skipped and summary.spawned == 0 then
        summary.skipped = population.skipped
    end

    local traders = summary.spawned > 0
        and World.ListManaged(World.DEFAULT_ROLE) or managed
    summary.managed = #traders
    summary.activeCount = #traders
    for _, entry in ipairs(traders) do
        local status = World.AdvanceTrader(entry.traderID, now)
        if status == "departed" then
            summary.departed = summary.departed + 1
        elseif status == "en_route" then
            summary.advanced = summary.advanced + 1
        elseif status == "arrived" then
            summary.arrived = summary.arrived + 1
        end
    end
    -- Bounded lazy economy heartbeat (S5): recover <= 2 stale settlements/tick,
    -- evaluate registry-driven market events, and keep Wanted tags fresh.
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
    -- Bounded lazy resident trader restock (S5): rotate stock & reconcile cash
    -- for up to 2 due resident traders per tick.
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
                    authority = "server",
                    atSettlement = true,
                    settlementID = sid,
                    earned = true,
                    now = now,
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

-- Subscribe once to Core ActorRendezvous outcomes for DynamicTrading contracts
-- so wasted detours commit real social grievances + dt.player.time_waster gossip
-- and release the waiting caravan back onto its normal commercial route.
local _rvMod = actorRendezvous()
if _rvMod and type(_rvMod.SubscribeOutcomes) == "function" and not World._rvOutcomeSubscribed then
    World._rvOutcomeSubscribed = true
    _rvMod.SubscribeOutcomes("dtcommon.trader_rendezvous", function(outcomeKind, contract, details)
        if type(contract) ~= "table" or contract.domain ~= "dynamic_trading" then return end
        local tid = tostring(contract.targetID or "")
        local rec = tid ~= "" and Service and type(Service.GetRecord) == "function"
            and Service.GetRecord(tid) or nil
        if not rec then return end
        local pol = policyFor(rec)
        if outcomeKind == "wasted" or outcomeKind == "fulfilled" then
            pol.lifecycleState = "idle"
            pol.journeyState = outcomeKind
            pol.journeyKind = nil
            pol.route = nil
            savePolicy(rec, pol)
            World.MarkProjectionDirty()
            if outcomeKind == "wasted" then
                -- Record grievance into Core SocialAuthority & spread time-waster rumor
                local actors = PsychopatzCore and PsychopatzCore.Actors or nil
                local auth = actors and actors.SocialAuthority or nil
                local actorID = pol.actorID or contract.actorID
                if auth and type(auth.RecordAuthorizedEvent) == "function" and actorID then
                    pcall(auth.RecordAuthorizedEvent, actorID, PsychopatzCore, {
                        targetKey = contract.playerKey,
                        eventID = "dt:rv_wasted:" .. tostring(contract.contractID),
                        type = "trade.price_grievance",
                        approvalDelta = (details and details.reason == "no_show") and -10 or -8,
                        respectDelta = -5,
                        familiarityDelta = 1,
                        authority = "server",
                        authorized = true,
                        createdAt = contract.resolvedAtHours or worldAge(),
                        worldAgeHours = contract.resolvedAtHours or worldAge(),
                        tags = { trade = true, time_waster = true, dynamic_trading = true },
                    })
                end
                local dtGossip = rawget(DTCommon, "Gossip")
                if not dtGossip then
                    local okG, modG = pcall(require, "DTCommon/DTCommon_GossipDefinitions")
                    if okG and type(modG) == "table" then dtGossip = modG end
                end
                if dtGossip and type(dtGossip.EmitPlayerReputation) == "function" then
                    pcall(dtGossip.EmitPlayerReputation,
                        "player_time_waster",
                        contract.playerName or "a drifter",
                        pol.currentSettlementID or pol.lastSettlementID or pol.homeSettlementID,
                        contract.resolvedAtHours or worldAge())
                end
            elseif outcomeKind == "fulfilled" then
                local actors = PsychopatzCore and PsychopatzCore.Actors or nil
                local auth = actors and actors.SocialAuthority or nil
                local actorID = pol.actorID or contract.actorID
                if auth and type(auth.RecordAuthorizedEvent) == "function" and actorID then
                    pcall(auth.RecordAuthorizedEvent, actorID, PsychopatzCore, {
                        targetKey = contract.playerKey,
                        eventID = "dt:rv_fulfilled:" .. tostring(contract.contractID),
                        type = "commercial_trade",
                        approvalDelta = 2,
                        respectDelta = 1,
                        familiarityDelta = 1,
                        authority = "server",
                        authorized = true,
                        createdAt = contract.resolvedAtHours or worldAge(),
                        worldAgeHours = contract.resolvedAtHours or worldAge(),
                        tags = { trade = true, rendezvous_fulfilled = true, dynamic_trading = true },
                    })
                end
            end
        end
    end)
end

function World.LastSummary()
    return World.LastTickSummary
end

return World
