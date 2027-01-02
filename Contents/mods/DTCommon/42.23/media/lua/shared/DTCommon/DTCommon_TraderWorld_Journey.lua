-- Destination selection, settlement journeys, external journey state, and arrival
-- handling for DTCommon.TraderWorld. Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
DTCommon.TraderWorld = DTCommon.TraderWorld or {}
local World = DTCommon.TraderWorld
local I = World.Internal or {}

local function hashToken(value)
    local hash = 0
    value = tostring(value or "")
    for i = 1, #value do
        hash = (hash * 31 + string.byte(value, i)) % 1000003
    end
    return hash
end

local function _sortByScoreAndID(left, right)
    if left.score ~= right.score then return left.score > right.score end
    return tostring(left.settlement.settlementID)
        < tostring(right.settlement.settlementID)
end

local function sortCandidates(candidates)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(candidates, _sortByScoreAndID)
    else
        for i = 2, #candidates do
            local item = candidates[i]
            local j = i - 1
            while j >= 1 and _sortByScoreAndID(item, candidates[j]) do
                candidates[j + 1] = candidates[j]
                j = j - 1
            end
            candidates[j + 1] = item
        end
    end
end

function World.SelectDestination(traderID, currentSettlementID, now, options)
    options = type(options) == "table" and options or {}
    local directory = I.Directory
    local service = I.Service
    local routing = I.CommercialRouting
    if not directory or type(directory.List) ~= "function" then
        return nil, "settlement_directory_unavailable"
    end
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider = I.activeProvider(record)
    local candidates = {}
    for _, settlement in ipairs(directory.List()) do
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
                elseif routing and type(routing.ScoreDestination) == "function" then
                    local ok, value = pcall(
                        routing.ScoreDestination,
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
    sortCandidates(candidates)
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
        + math.floor(I.worldAge(now))
        + math.floor(tonumber(I.policyFor(record).visitCount) or 0)
    local index = (seed % #top) + 1
    return top[index]
end

local function newJourneyID(traderID, destinationSettlementID, now, revision)
    return table.concat({
        "dtworld",
        tostring(traderID),
        tostring(destinationSettlementID),
        tostring(math.floor(I.worldAge(now) * 1000)),
        tostring(math.floor(tonumber(revision) or 0) + 1),
    }, ":")
end

function World.BeginJourney(traderID, destinationSettlementID, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local directory = I.Directory
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local provider, providerID, policy = I.activeProvider(record)
    if not provider then return nil, "provider_unavailable" end
    if type(provider.startMovement) ~= "function" then
        return nil, "provider_movement_unavailable"
    end
    local destination = directory and directory.Get
        and directory.Get(destinationSettlementID) or nil
    if not destination then return nil, "destination_not_found" end

    local now = I.worldAge(spec.now)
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
    local ok, result, reason = pcall(provider.startMovement, traderID, record, request)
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

    policy = I.policyFor(record)
    policy.worldManaged = true
    policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
    policy.originSettlementID = origin
    policy.currentSettlementID = nil
    policy.destinationSettlementID = tostring(destinationSettlementID)
    policy.plannedNextSettlementID = nil
    policy.lifecycleState = "traveling"
    policy.journeyID = journeyID
    policy.journeyKind = tostring(spec.journeyKind or "settlement")
    policy.journeyState = "en_route"
    policy.route = nil
    policy.cooldownUntil = 0
    I.savePolicy(record, policy)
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
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local directory = I.Directory
    local policyMod = I.Policy
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    destinationSettlementID = tostring(destinationSettlementID or "")
    if destinationSettlementID == "" then
        return nil, "destination_required"
    end
    local destination = directory and directory.Get
        and directory.Get(destinationSettlementID) or nil
    if not destination and spec.validatedDestination ~= true then
        return nil, "destination_not_found"
    end

    local policy = I.policyFor(record)
    local now = I.worldAge(spec.now)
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
    I.savePolicy(record, policy)

    if spec.available ~= nil then
        if service and type(service.SetActorAvailability) == "function" then
            service.SetActorAvailability(traderID, spec.available == true, spec.availabilityReason)
        elseif policyMod and type(policyMod.SetAvailable) == "function" then
            policyMod.SetAvailable(record, spec.available == true, spec.availabilityReason)
            record.s = spec.available == true and DTCommon.STATUS_READY or DTCommon.STATUS_AWAY
            I.savePolicy(record, policyMod.Get(record))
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
    if not I.authority() then return false, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local policyMod = I.Policy
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = I.policyFor(record)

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
    if spec.lifecycleState ~= nil then policy.lifecycleState = tostring(spec.lifecycleState) end
    if spec.journeyID ~= nil then policy.journeyID = tostring(spec.journeyID) end
    if spec.journeyState ~= nil then policy.journeyState = tostring(spec.journeyState) end
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0, tonumber(spec.cooldownUntil) or 0)
    end
    I.savePolicy(record, policy)

    if spec.available ~= nil then
        if service and type(service.SetActorAvailability) == "function" then
            service.SetActorAvailability(traderID, spec.available == true, spec.availabilityReason)
        elseif policyMod and type(policyMod.SetAvailable) == "function" then
            policyMod.SetAvailable(record, spec.available == true, spec.availabilityReason)
            record.s = spec.available == true and DTCommon.STATUS_READY or DTCommon.STATUS_AWAY
            I.savePolicy(record, policyMod.Get(record))
        end
    end
    return true
end

function World.ReportJourneyState(traderID, state, spec)
    if not I.authority() then return false, "server_authority_required" end
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = I.policyFor(record)
    if spec and spec.journeyID and policy.journeyID
        and tostring(spec.journeyID) ~= tostring(policy.journeyID)
    then
        return false, "journey_identity_mismatch"
    end
    policy.lifecycleState = state == "arrived" and "arriving"
        or state == "en_route" and "traveling"
        or tostring(state or policy.lifecycleState or "idle")
    policy.journeyState = tostring(state or policy.journeyState or "")
    I.savePolicy(record, policy)
    return true
end

function World.Arrive(traderID, settlementID, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local routing = I.CommercialRouting
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    settlementID = tostring(settlementID or "")
    if settlementID == "" then return nil, "settlement_required" end
    local policy = I.policyFor(record)
    local now = I.worldAge(spec.now)
    local journeyID = tostring(spec.journeyID
        or policy.journeyID
        or ("arrival:" .. traderID .. ":" .. settlementID
            .. ":" .. tostring(math.floor(now * 1000))))
    local visitID = tostring(spec.visitID
        or ("dtworld:" .. journeyID .. ":" .. settlementID))

    local result, reason = service.MarkSettlementVisit(traderID, {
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

    policy = I.policyFor(record)
    policy.worldManaged = true
    policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
    policy.originSettlementID = policy.originSettlementID or policy.lastSettlementID
    policy.currentSettlementID = settlementID
    policy.destinationSettlementID = nil
    policy.lifecycleState = "cooldown"
    policy.journeyID = journeyID
    policy.journeyKind = "settlement"
    policy.journeyState = "arrived"
    policy.route = nil
    if routing and type(routing.PushRecentSettlement) == "function" then
        policy.recentSettlements = routing.PushRecentSettlement(
            policy.recentSettlements, settlementID, routing.MAX_RECENT_SETTLEMENTS)
    end
    local stopHours = tonumber(spec.cooldownHours)
        or (type(World.GetCooldownHours) == "function" and World.GetCooldownHours())
        or World.COOLDOWN_HOURS
    policy.cooldownUntil = now + math.max(0, stopHours)
    policy.plannedNextSettlementID = nil
    if policy.worldRole ~= "resident" and type(World.SelectDestination) == "function" then
        local okNext, planned = pcall(World.SelectDestination, traderID, settlementID, now)
        if okNext and type(planned) == "table" and planned.settlementID then
            policy.plannedNextSettlementID = tostring(planned.settlementID)
        end
    end
    I.savePolicy(record, policy)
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
    if not I.authority() then return false, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local service = I.Service
    local record = service and service.GetRecord and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local policy = I.policyFor(record)
    if spec.currentSettlementID ~= nil then
        policy.currentSettlementID = spec.currentSettlementID
            and tostring(spec.currentSettlementID) or nil
    end
    policy.destinationSettlementID = nil
    policy.lifecycleState = "idle"
    policy.journeyState = spec.journeyState or "idle"
    if spec.cooldownUntil ~= nil then
        policy.cooldownUntil = math.max(0, tonumber(spec.cooldownUntil) or 0)
    end
    I.savePolicy(record, policy)
    return true
end

return World
