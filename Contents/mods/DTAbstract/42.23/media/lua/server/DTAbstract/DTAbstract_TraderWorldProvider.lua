-- DTAbstract representation provider for DTCommon.TraderWorld.
-- Canonical survivor identity, group membership, geography and movement live in
-- PsychopatzCore SurvivorWorld. DTAbstract only binds commercial roles and
-- executes the abstract representation of those existing canonical entities.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

DTAbstract = DTAbstract or {}
DTAbstract.TraderWorldProvider = DTAbstract.TraderWorldProvider or {}

local Provider = DTAbstract.TraderWorldProvider
local Providers = DTCommon and DTCommon.TraderProviders
    or require "DTCommon/DTCommon_TraderProviderRegistry"
local Service = DTCommon and DTCommon.TraderService
local Directory = DTCommon and DTCommon.SettlementDirectory
local Runtime = DTAbstract.SurvivorWorldRuntime
    or require "DTAbstract/DTAbstract_SurvivorWorldRuntime"
local Travel = (PsychopatzCore and PsychopatzCore.Travel)
    or require "PsychopatzCore/Travel/PsychopatzTravel"
local TraderGeneration = require
    "DTCommon/DTCommon_TraderGeneration"

Provider.ID = "DTAbstract"
Provider.DEFAULT_SPEED = 60
Provider.NEARBY_TALK_RADIUS = (DTCommon and tonumber(DTCommon.NEARBY_EXIT_RADIUS)) or 50
Provider.CONVERSATION_HOLD_TTL_SECONDS = 30
Provider.CONVERSATION_PAUSE_REASON = "dt_conversation_hold"
Provider._conversationHolds = Provider._conversationHolds or {}

local function authority()
    return DTCommon and DTCommon.Storage
        and type(DTCommon.Storage.IsAuthority) == "function"
        and DTCommon.Storage.IsAuthority() == true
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

local function actors()
    if PsychopatzCore and PsychopatzCore.Actors then
        return PsychopatzCore.Actors
    end
    local ok, value = pcall(
        require, "PsychopatzCore/Actors/PsychopatzActors")
    return ok and value or nil
end

local function registry()
    return Runtime.GetActorRegistry()
end

function Provider.SetActorRegistry(value)
    Runtime.SetActorRegistry(value)
end

function Provider.GetActorRegistry()
    return registry()
end

local function generateTraderID(seed, serial, factionHint)
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local gen = sw and sw.Generation or nil
    if not gen then
        local ok, loaded = pcall(require,
            "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationCore")
        if ok then gen = loaded end
    end
    if gen and type(gen.EntityID) == "function" then
        return gen.EntityID("trader", seed, "dt", serial, factionHint)
    end
    return "tr_gen_" .. tostring(serial or 1)
end

local function nextSequence()
    local count = 0
    if Service and type(Service.ForEach) == "function" then
        Service.ForEach(function(id)
            local text = tostring(id)
            if string.sub(text, 1, 3) == "tr_"
                or string.sub(text, 1, 16) == "trader:abstract:"
                or string.sub(text, 1, 13) == "trader:world:"
            then
                count = count + 1
            end
        end)
    end
    return count + 1
end

local function coreProvider()
    return DTAbstract.CoreProvider
        or require "DTAbstract/DTAbstract_CoreProvider"
end

local function acquire(actor, now)
    local presence = PsychopatzCore
        and PsychopatzCore.SurvivorWorldPresence or nil
    if not presence then
        presence = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldPresence"
    end
    local acquired, reason = presence.EnsureAbstract(actor.actorId, {
        actorRegistry = registry(),
        provider = Provider.ID,
        owner = "dtcommon:trader_world",
        now = now,
    })
    if not acquired then return nil, reason end
    return acquired
end

local function releaseAcquired(actor, now)
    if not actor then return true end
    local adapter = coreProvider()
    local released, reason = adapter.Release(actor, {
        Actors = actors(),
    }, {
        owner = "dtcommon:trader_world",
        now = now,
    })
    if not released then return false, reason end
    local reg = registry()
    if not reg then return false, "actor_registry_unavailable" end
    local committed
    committed, reason = reg:Commit(
        actor.actorId,
        released,
        actor.revision
    )
    if not committed then return false, reason end
    return true
end

function Provider.ownsRecord(_, record)
    local ca = record and record.ca or nil
    return ca ~= nil
        and tostring(ca.provider or "") == Provider.ID
end

function Provider.isAvailable()
    if not authority() or registry() == nil then return false end
    local world = Runtime.GetRegistry()
    if world then return true end
    local resolved = Runtime.Ensure({
        actorRegistry = registry(),
    })
    return resolved ~= nil
end

local function placeDebugCandidate(candidate, position)
    if type(candidate) ~= "table"
        or type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return candidate
    end
    local world = Runtime.GetRegistry()
    local group = world
        and type(world.GetGroup) == "function"
        and world:GetGroup(candidate.groupID) or nil
    if not group then return candidate end

    group.location = {
        id = group.location and group.location.id,
        kind = group.location and group.location.kind or "world",
        x = tonumber(position.x),
        y = tonumber(position.y),
        z = tonumber(position.z) or 0,
    }
    group.journey = nil
    group.targetLocation = nil
    group.state = "IDLE"
    group.stateEndsAt = 0

    local updated = world:UpsertGroup(group)
    if updated then
        Runtime.MarkDirty("dtabstract_debug_spawn_reposition")
        if Runtime.SurvivorWorld
            and Runtime.SurvivorWorld.RuntimeStore
            and type(Runtime.SurvivorWorld.RuntimeStore.Save) == "function"
        then
            Runtime.SurvivorWorld.RuntimeStore.Save()
        end
        candidate.position = {
            x = group.location.x,
            y = group.location.y,
            z = group.location.z,
        }
    end
    return candidate
end

local function resolveActorDisplayName(actor)
    if type(actor) ~= "table" then return nil end
    local id = type(actor.identity) == "table" and actor.identity or nil
    if id then
        if type(id.displayName) == "string" and id.displayName ~= "" then
            return id.displayName
        end
        if type(id.fullName) == "string" and id.fullName ~= "" then
            return id.fullName
        end
        local first = type(id.firstName) == "string" and id.firstName or ""
        local last = type(id.lastName) == "string" and id.lastName or ""
        if first ~= "" and last ~= "" then
            return first .. " " .. last
        elseif first ~= "" then
            return first
        end
    end
    if type(actor.displayName) == "string" and actor.displayName ~= "" then
        return actor.displayName
    end
    if type(actor.name) == "string" and actor.name ~= "" then
        return actor.name
    end
    return nil
end

local function resolveSpawnPosition(spec, sequence)
    if type(spec) == "table" and type(spec.position) == "table"
        and tonumber(spec.position.x) ~= nil
        and tonumber(spec.position.y) ~= nil
    then
        return {
            x = tonumber(spec.position.x),
            y = tonumber(spec.position.y),
            z = tonumber(spec.position.z) or 0,
        }
    end
    local world = Runtime.GetRegistry()
    if world and type(world.ListCommunities) == "function" then
        local communities = world:ListCommunities() or {}
        if #communities > 0 then
            local idx = ((math.max(1, math.floor(tonumber(sequence) or 1)) - 1) % #communities) + 1
            local chosen = communities[idx]
            local home = chosen and chosen.home or nil
            if type(home) == "table" and tonumber(home.x) ~= nil and tonumber(home.y) ~= nil then
                return {
                    x = tonumber(home.x),
                    y = tonumber(home.y),
                    z = tonumber(home.z) or 0,
                }
            end
        end
    end
    return Runtime.ResolveAnchor(spec)
end

function Provider.spawnTrader(spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}

    local sequence = tonumber(spec.sequence) or nextSequence()
    local Config = DTCommon and DTCommon.Config or nil
    local separatePool = Config and type(Config.IsSeparateTraderPool) == "function"
        and Config.IsSeparateTraderPool() == true or false
    local candidate, reason = nil, nil
    if not separatePool then
        candidate, reason = Runtime.SelectTraderCandidate({
            anchor = spec.position,
            sequence = sequence,
            now = spec.now,
            actorRegistry = registry(),
        })
    end
    if not candidate then
        -- Ensure SurvivorWorld runtime is initialized before generating a trader group.
        Runtime.Ensure({
            anchor = spec.position,
            actorRegistry = registry(),
        })
        local spawnPosition = resolveSpawnPosition(spec, sequence)
        if not spawnPosition then
            return nil, "spawn_position_unavailable"
        end
        candidate, reason = TraderGeneration.GenerateForFaction({
            provider = Provider.ID,
            presenceMode = "abstract",
            registry = Runtime.GetRegistry(),
            actorRegistry = registry(),
            position = spawnPosition,
            memberCount = spec.memberCount,
            createdAt = spec.now,
            pool = separatePool and "dynamic_trading" or nil,
            source = separatePool and "DT_TRADER_POOL" or nil,
        })
    end
    if not candidate and separatePool then
        candidate, reason = Runtime.SelectTraderCandidate({
            anchor = spec.position,
            sequence = sequence,
            now = spec.now,
            actorRegistry = registry(),
        })
    end
    if not candidate then
        return nil, reason or "canonical_trader_candidate_unavailable"
    end
    if spec.debug == true then
        candidate = placeDebugCandidate(candidate, spec.position)
    end

    local settlementID = candidate.communityID
    if not settlementID then
        return nil, "canonical_home_community_missing"
    end
    local settlement = Directory and Directory.Get
        and Directory.Get(settlementID) or nil
    if Directory and Directory.Get and not settlement then
        return nil, "canonical_home_community_unavailable"
    end

    local reg = registry()
    local actor = reg and reg:Get(candidate.actorID) or nil
    if not actor then return nil, "core_actor_not_found" end

    local now = worldAge(spec.now)
    local committed
    committed, reason = acquire(actor, now)
    if not committed then
        return nil, reason or "lease_acquire_failed"
    end

    local factionObj = candidate.factionID and Runtime.GetRegistry()
        and Runtime.GetRegistry().GetFaction
        and Runtime.GetRegistry():GetFaction(candidate.factionID) or nil
    local traderID = spec.traderID
        or generateTraderID(
            spec.seed or candidate.actorID or sequence,
            sequence,
            (factionObj and factionObj.name) or candidate.archetype or "trader"
        )
    local actorName = resolveActorDisplayName(actor)
    local createdID, record = Service.Create({
        traderID = traderID,
        displayName = spec.displayName
            or actorName
            or DTCommon.DEFAULT_TRADER_NAME,
        traderRole = spec.traderRole,
        budget = spec.budget,
        archetype = spec.archetype or candidate.archetype,
        settlementProfileID = settlement and settlement.profileID or nil,
        abstractAccessEnabled = true,
        actorID = candidate.actorID,
        provider = Provider.ID,
        providerState = "abstract",
        homeSettlementID = settlementID,
        currentSettlementID = settlementID,
        worldManaged = true,
        worldRole = spec.worldRole or "roaming",
        lifecycleState = "idle",
    })
    if not createdID then
        local rolledBack, rollbackReason =
            releaseAcquired(committed, now)
        if not rolledBack then
            Provider.LastRollbackError = tostring(
                rollbackReason or "lease_rollback_failed"
            )
        end
        return nil, record or "trader_create_failed"
    end
    if type(Service.BindActorGroup) == "function" then
        local bound, bindReason = Service.BindActorGroup(
            createdID,
            candidate.factionID,
            candidate.actorID,
            candidate.memberActorIDs
        )
        if not bound then
            if type(Service.Remove) == "function" then
                Service.Remove(createdID)
            end
            local rolledBack, rollbackReason = releaseAcquired(committed, now)
            if not rolledBack then
                Provider.LastRollbackError = tostring(
                    rollbackReason or "lease_rollback_failed"
                )
            end
            return nil, bindReason or "trader_group_bind_failed"
        end
    end
    Provider.LastRollbackError = nil

    return {
        traderID = createdID,
        actorID = candidate.actorID,
        groupID = candidate.groupID,
        factionID = candidate.factionID,
        memberActorIDs = candidate.memberActorIDs,
        settlementID = settlementID,
        record = record,
        position = candidate.position,
    }
end

function Provider.canTravelTo(_, _, settlement)
    return settlement ~= nil
        and settlement.enabled ~= false
        and Directory ~= nil
        and Directory.ResolvePosition ~= nil
        and Directory.ResolvePosition(settlement.settlementID) ~= nil
end

function Provider.startMovement(traderID, record, request)
    if not authority() then return nil, "server_authority_required" end
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return nil, "core_actor_missing" end

    local world, reason = Runtime.Ensure({
        actorRegistry = registry(),
    })
    if not world then return nil, reason end
    local group
    group, reason = Runtime.FindGroupForActor(actorID)
    if not group then return nil, reason end

    local destination = request and request.destination or nil
    local destinationPosition = (request and request.destinationPosition)
        or (destination and destination.position)
        or (Directory and Directory.ResolvePosition
            and request and request.destinationSettlementID
            and Directory.ResolvePosition(request.destinationSettlementID))
    if not destinationPosition then
        return nil, "destination_position_not_found"
    end

    local now = worldAge(request and request.now)
    local origin = Travel.Registry.ProjectPosition(
        world,
        group.id,
        now
    )
        or group.location
    local target = {
        id = request.destinationSettlementID or request.journeyID or "rendezvous",
        kind = request.destinationKind or "SETTLEMENT",
        x = destinationPosition.x,
        y = destinationPosition.y,
        z = destinationPosition.z or 0,
    }
    local updated
    local routeSpec = {
        journeyID = request and request.journeyID,
        ownerMod = "DynamicTrading",
        ownerRef = traderID,
        mode = "abstract",
        origin = origin,
        originAnchorID = group.location and group.location.id,
        destination = target,
        targetLocation = target,
        destinationAnchorID = request.destinationSettlementID,
        speed = Provider.DEFAULT_SPEED,
        startAt = now,
    }
    -- Attach corridor route legs when SurvivorWorld.CorridorGraph/RoutePlanner is present
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    if target.kind == "SETTLEMENT" and sw and sw.RoutePlanner
        and type(sw.RoutePlanner.Plan) == "function" and origin
    then
        local okPlan, plan = pcall(sw.RoutePlanner.Plan, world, origin, target)
        if okPlan and type(plan) == "table" then
            routeSpec.route = plan
        end
    end
    updated, reason = Travel.Registry.Start(world, group.id, routeSpec, now)
    if not updated then return nil, reason end
    local dirty, dirtyReason = Runtime.MarkDirty(
        "dtabstract_group_journey_started")
    if dirty == false then return nil, dirtyReason end

    return {
        status = updated.journey
            and updated.journey.state or "en_route",
        journeyID = updated.journey
            and updated.journey.journeyID
            or request.journeyID,
        kind = target.kind,
        groupID = updated.id,
    }
end

local function realNowSeconds(override)
    override = tonumber(override)
    if override ~= nil then return override end
    if type(getTimeInMillis) == "function" then
        local ok, value = pcall(getTimeInMillis)
        if ok and tonumber(value) ~= nil then return tonumber(value) / 1000 end
    end
    if type(getTimestampMs) == "function" then
        local ok, value = pcall(getTimestampMs)
        if ok and tonumber(value) ~= nil then return tonumber(value) / 1000 end
    end
    return 0
end

local function playerHoldKey(player)
    if not player then return "local" end
    if type(player.getUsername) == "function" then
        local ok, u = pcall(player.getUsername, player)
        if ok and u and tostring(u) ~= "" then return "user:" .. tostring(u) end
    end
    if type(player.getOnlineID) == "function" then
        local ok, id = pcall(player.getOnlineID, player)
        if ok and id ~= nil then return "online:" .. tostring(id) end
    end
    if type(player.getPlayerNum) == "function" then
        local ok, num = pcall(player.getPlayerNum, player)
        if ok and num ~= nil then return "num:" .. tostring(num) end
    end
    return "local"
end

local function countHoldPlayers(players)
    local count = 0
    if type(players) == "table" then
        for _ in pairs(players) do count = count + 1 end
    end
    return count
end

local function resumeHeldJourney(record, hold, now)
    if not hold or not hold.previousJourneyState then return false end
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return false end
    local world = Runtime.GetRegistry()
    if not world then return false end
    local group = Runtime.FindGroupForActor(actorID)
    if not group or type(group.journey) ~= "table" then return false end
    if group.journey.state ~= "paused" then return false end
    local worldHour = worldAge(now)
    group.journey.state = hold.previousJourneyState
    group.journey.failureReason = nil
    group.journey.lastAdvancedAt = worldHour
    if type(world.UpsertGroup) == "function" then
        world:UpsertGroup(group)
    end
    if type(Runtime.MarkDirty) == "function" then
        Runtime.MarkDirty("dtabstract_conversation_hold_released")
    end
    return true
end

local function pruneConversationHold(traderID, record, realNow, now)
    traderID = tostring(traderID or "")
    local hold = Provider._conversationHolds[traderID]
    if type(hold) ~= "table" then return nil end
    realNow = realNowSeconds(realNow)
    if realNow > 0 and type(hold.players) == "table" then
        for key, expiresAt in pairs(hold.players) do
            local exp = tonumber(expiresAt) or 0
            if exp > 0 and exp <= realNow then
                hold.players[key] = nil
            end
        end
    end
    if countHoldPlayers(hold.players) == 0 then
        Provider._conversationHolds[traderID] = nil
        resumeHeldJourney(record, hold, now)
        return nil
    end
    return hold
end

function Provider.IsConversationHeld(traderID, record, now, realNow)
    return pruneConversationHold(traderID, record, realNow, now) ~= nil
end

function Provider.HoldForConversation(traderID, record, player, now, realNow)
    traderID = tostring(traderID or "")
    if traderID == "" then return false, "trader_required" end
    local currentReal = realNowSeconds(realNow)
    local ttl = math.max(5, tonumber(Provider.CONVERSATION_HOLD_TTL_SECONDS) or 30)
    local hold = pruneConversationHold(traderID, record, currentReal, now)
    if not hold then
        hold = {
            players = {},
            previousJourneyState = nil,
        }
        Provider._conversationHolds[traderID] = hold
    end
    hold.players[playerHoldKey(player)] = currentReal > 0 and (currentReal + ttl) or 0

    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    local world = actorID and Runtime.GetRegistry() or nil
    if world and actorID then
        local group = Runtime.FindGroupForActor(actorID)
        local journey = group and group.journey or nil
        if type(journey) == "table"
            and (journey.state == "en_route"
                or journey.state == "planned"
                or journey.state == "waiting")
        then
            local worldHour = worldAge(now)
            local advanced = Travel.Registry.Advance(world, group.id, worldHour)
            if advanced and type(advanced.journey) == "table" then
                group = advanced
                journey = advanced.journey
            end
            if journey.state == "en_route"
                or journey.state == "planned"
                or journey.state == "waiting"
            then
                if not hold.previousJourneyState then
                    hold.previousJourneyState = journey.state
                end
                journey.state = "paused"
                journey.failureReason = Provider.CONVERSATION_PAUSE_REASON
                journey.lastAdvancedAt = worldHour
                if type(world.UpsertGroup) == "function" then
                    world:UpsertGroup(group)
                end
                if type(Runtime.MarkDirty) == "function" then
                    Runtime.MarkDirty("dtabstract_conversation_hold")
                end
            end
        end
    end
    return true
end

function Provider.ReleaseConversationHold(traderID, record, player, now, realNow)
    traderID = tostring(traderID or "")
    local hold = Provider._conversationHolds[traderID]
    if type(hold) ~= "table" then return false end
    if player ~= nil and type(hold.players) == "table" then
        hold.players[playerHoldKey(player)] = nil
    else
        hold.players = {}
    end
    return pruneConversationHold(traderID, record, realNow, now) == nil
end

function Provider.pollMovement(traderID, record, request)
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return nil, "core_actor_missing" end

    local world = Runtime.GetRegistry()
    if not world then return nil, "survivor_world_unavailable" end
    local group, reason = Runtime.FindGroupForActor(actorID)
    if not group then return nil, reason end
    local journey = group.journey
    if not journey then return { status = "idle" } end

    local now = worldAge(request and request.now)
    if Provider.IsConversationHeld(traderID, record, now) then
        return {
            status = "paused",
            journeyID = journey and journey.journeyID or nil,
            groupID = group.id,
        }
    end
    -- Re-fetch group in case an expired hold just resumed it above.
    group = Runtime.FindGroupForActor(actorID) or group
    journey = group.journey
    if not journey then return { status = "idle" } end

    -- Recover orphaned conversation-paused journeys after a crash or server restart.
    if journey.state == "paused"
        and tostring(journey.failureReason or "") == Provider.CONVERSATION_PAUSE_REASON
    then
        journey.state = "en_route"
        journey.failureReason = nil
        journey.lastAdvancedAt = now
        if type(world.UpsertGroup) == "function" then
            world:UpsertGroup(group)
        end
        if type(Runtime.MarkDirty) == "function" then
            Runtime.MarkDirty("dtabstract_conversation_hold_recovered")
        end
    end
    if journey.state == "en_route"
        or journey.state == "planned"
        or journey.state == "waiting"
    then
        group, reason = Travel.Registry.Advance(world, group.id, now)
        if not group then return nil, reason end
        local dirty, dirtyReason = Runtime.MarkDirty(
            "dtabstract_group_journey_advanced")
        if dirty == false then return nil, dirtyReason end
        journey = group.journey
    end

    if journey and journey.state == "arrived" then
        local destSettlement = ca.destinationSettlementID
            or request.destinationSettlementID
        local destKind = journey.destination and journey.destination.kind
            or (destSettlement and "SETTLEMENT" or "RENDEZVOUS")
        return {
            status = "arrived",
            journeyID = journey.journeyID,
            settlementID = destSettlement,
            kind = destKind,
            exchange = destSettlement ~= nil,
            groupID = group.id,
        }
    end
    return {
        status = journey and journey.state or "idle",
        journeyID = journey and journey.journeyID or nil,
        groupID = group.id,
    }
end

function Provider.getPosition(_, record, now)
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return nil, "core_actor_missing" end

    local world = Runtime.GetRegistry()
    local actorRegistry = registry()
    local actor = actorRegistry and actorRegistry:Get(actorID) or nil
    if not world or not actor then
        return nil, "actor_position_unavailable"
    end
    local group, reason = Runtime.FindGroupForActor(actorID)
    if not group then return nil, reason end
    return Travel.Registry.ProjectMemberPosition(
        world,
        group.id,
        actorID,
        actor.world,
        worldAge(now)
    )
end

function Provider.rebaseMovement(_, record, options)
    options = type(options) == "table" and options or {}
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return nil, "core_actor_missing" end
    local position = options.position
    if type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return nil, "rebase_position_required"
    end

    local world = Runtime.GetRegistry()
    if not world then return nil, "survivor_world_unavailable" end
    local group, reason = Runtime.FindGroupForActor(actorID)
    if not group then return nil, reason end
    if not group.journey then
        return group, "no_active_group_journey"
    end

    local updated
    updated, reason = Travel.Registry.Rebase(
        world,
        group.id,
        {
            x = tonumber(position.x),
            y = tonumber(position.y),
            z = tonumber(position.z) or 0,
        },
        worldAge(options.now)
    )
    if not updated then return nil, reason end
    local dirty, dirtyReason = Runtime.MarkDirty(
        "dtabstract_group_journey_rebased")
    if dirty == false then return nil, dirtyReason end
    return updated
end

function Provider.releaseTrader(traderID, record, now)
    local ca = record and record.ca or nil
    local actorID = ca and ca.actorID or nil
    if not actorID then return false, "core_actor_missing" end

    local world = Runtime.GetRegistry()
    if world then
        local group = Runtime.FindGroupForActor(actorID)
        local journey = group and group.journey or nil
        if journey
            and journey.ownerMod == "DynamicTrading"
            and tostring(journey.ownerRef or "") == tostring(traderID)
            and journey.state ~= "arrived"
            and journey.state ~= "cancelled"
            and journey.state ~= "blocked"
        then
            local cancelled, cancelReason =
                Travel.Registry.Cancel(
                    world,
                    group.id,
                    "dt_trader_removed"
                )
            if not cancelled then
                return false, cancelReason
            end
            Runtime.MarkDirty(
                "dtabstract_group_journey_cancelled"
            )
        end
    end

    local actorRegistry = registry()
    local actor = actorRegistry and actorRegistry:Get(actorID) or nil
    if not actor then return true, "actor_already_missing" end
    local lease = actor.providerLease or {}
    if lease.provider ~= Provider.ID then
        return true, "lease_not_owned"
    end

    local released, reason = coreProvider().Release(
        actor,
        { Actors = actors() },
        {
            owner = "dtcommon:trader_world",
            now = worldAge(now),
        }
    )
    if not released then return false, reason end
    local committed
    committed, reason = actorRegistry:Commit(
        actorID,
        released,
        actor.revision
    )
    if not committed then return false, reason end
    return true, "released"
end

function Provider.reconcileRecord(traderID, record)
    local ca = record and record.ca or nil
    if not ca then return false, "trader_policy_missing" end
    local actorID = ca.actorID
    local actorRegistry = registry()
    local actor = actorRegistry and actorID
        and actorRegistry:Get(actorID) or nil
    local Policy = DTCommon and DTCommon.CoreActorPolicy
    if not Policy then return false, "trader_policy_unavailable" end

    local group = actor and Runtime.FindGroupForActor(actorID) or nil

    local lifecycleStatus = actorRegistry and actorID
        and type(actorRegistry.GetLifecycleState) == "function"
        and actorRegistry:GetLifecycleState(actorID) or nil
    if not actor and lifecycleStatus == "RETIRED" then
        local retiredStatus = (DTCommon and DTCommon.STATUS_RETIRED) or "RETIRED"
        local changed = ca.available ~= false
            or ca.availabilityReason ~= "actor_retired"
            or ca.providerState ~= "released"
            or ca.lifecycleState ~= "retired"
            or record.s ~= retiredStatus
        local lifecycleBridge = DTCommon and DTCommon.ActorLifecycle or nil
        if lifecycleBridge and type(lifecycleBridge.OnActorRetired) == "function" then
            lifecycleBridge.OnActorRetired(actorID, {
                traderID = traderID,
                keepCommercialRecord = true,
                now = worldAge(),
            })
        else
            Policy.SetAvailable(record, false, "actor_retired")
            ca = record.ca
            ca.providerState = "released"
            ca.lifecycleState = "retired"
            ca.journeyID = nil
            ca.journeyState = nil
            record.s = retiredStatus
        end
        return true, changed and "changed" or "unchanged"
    end
    if not actor and ca.availabilityReason == "actor_retired" then
        return true, "unchanged"
    end

    local available = actor ~= nil and group ~= nil
    local reason = not actor and "core_actor_missing"
        or not group and "core_group_missing"
        or nil
    local changed = false

    -- Upgrade legacy placeholder names ("Roaming Trader 1/2") to canonical actor name
    if actor and type(record.n) == "string"
        and string.sub(record.n, 1, 14) == "Roaming Trader"
    then
        local canonicalName = resolveActorDisplayName(actor)
        if canonicalName and canonicalName ~= "" and canonicalName ~= record.n then
            record.n = canonicalName
            changed = true
        end
    end

    if not available then
        if ca.available ~= false
            or ca.availabilityReason ~= reason
        then
            Policy.SetAvailable(record, false, reason)
            changed = true
        end
    elseif ca.available == false
        and (ca.availabilityReason == "core_actor_missing"
            or ca.availabilityReason == "core_group_missing")
    then
        Policy.SetAvailable(record, true, nil)
        changed = true
    end
    return true, changed and "changed" or "unchanged"
end

function Provider.BindActorGroupForTalk(actorID, spec)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil, "actor_id_required" end
    spec = type(spec) == "table" and spec or {}
    local existingID, existingRecord = nil, nil
    if Service and type(Service.ForEach) == "function" then
        Service.ForEach(function(tid, rec)
            if existingID then return end
            local ca = rec and rec.ca or nil
            if ca and tostring(ca.actorID or "") == actorID then
                existingID, existingRecord = tid, rec
                return
            end
            if type(rec and rec.m) == "table" then
                for i = 1, #rec.m do
                    if tostring(rec.m[i] or "") == actorID then
                        existingID, existingRecord = tid, rec
                        return
                    end
                end
            end
        end)
    end
    if existingID then return existingID, existingRecord end

    local candidate, reason = Runtime.BuildCandidateForActor(actorID, spec)
    if not candidate then return nil, nil, reason or "actor_group_not_found" end

    local reg = registry()
    local actor = reg and reg:Get(candidate.actorID) or nil
    if not actor then return nil, nil, "core_actor_not_found" end

    local now = worldAge(spec.now)
    local committed
    committed, reason = acquire(actor, now)
    if not committed then return nil, nil, reason or "lease_acquire_failed" end

    local isProper = candidate.isProperTrader == true
    local factionObj = candidate.factionID and Runtime.GetRegistry()
        and Runtime.GetRegistry().GetFaction
        and Runtime.GetRegistry():GetFaction(candidate.factionID) or nil
    local traderID = generateTraderID(
        candidate.groupID or candidate.actorID,
        nextSequence(),
        (factionObj and factionObj.name) or (isProper and candidate.archetype or "drifter")
    )
    local actorName = resolveActorDisplayName(actor)
    local settlementID = candidate.communityID
    local settlement = settlementID and Directory and Directory.Get
        and Directory.Get(settlementID) or nil

    local createdID, record = Service.Create({
        traderID = traderID,
        displayName = actorName or DTCommon.DEFAULT_TRADER_NAME,
        traderRole = isProper and nil or "survivor",
        archetype = isProper and candidate.archetype or "drifter",
        stockItemCount = isProper and nil or 4,
        settlementProfileID = settlement and settlement.profileID or nil,
        abstractAccessEnabled = true,
        actorID = candidate.actorID,
        provider = Provider.ID,
        providerState = "abstract",
        homeSettlementID = settlementID,
        currentSettlementID = settlementID,
        worldManaged = true,
        worldRole = isProper and "roaming" or "survivor_barter",
        lifecycleState = "idle",
    })
    if not createdID then
        releaseAcquired(committed, now)
        return nil, nil, record or "trader_create_failed"
    end
    if type(Service.BindActorGroup) == "function" then
        Service.BindActorGroup(
            createdID,
            candidate.factionID,
            candidate.actorID,
            candidate.memberActorIDs
        )
    end
    if DTCommon and DTCommon.Storage and type(DTCommon.Storage.MarkDirty) == "function" then
        DTCommon.Storage.MarkDirty("dtabstract_actor_group_bound")
    end
    return createdID, record
end

function Provider.scoreDestination(traderID, record, settlement, now)
    local routing = (DTCommon and DTCommon.CommercialRouting)
        or require "DTCommon/DTCommon_CommercialRouting"
    if not routing or type(routing.ScoreDestination) ~= "function" then
        return 0
    end
    return tonumber(routing.ScoreDestination(traderID, record, settlement, {
        at = worldAge(now),
    })) or 0
end

if Providers then
    Providers.Register(Provider.ID, {
        kind = "abstract",
        priority = 100,
        spawnTraderPriority = 200,
        isAvailable = Provider.isAvailable,
        ownsRecord = Provider.ownsRecord,
        spawnTrader = Provider.spawnTrader,
        canTravelTo = Provider.canTravelTo,
        scoreDestination = Provider.scoreDestination,
        startMovement = Provider.startMovement,
        pollMovement = Provider.pollMovement,
        isConversationHeld = Provider.IsConversationHeld,
        reconcileRecord = Provider.reconcileRecord,
        getPosition = Provider.getPosition,
        rebaseMovement = Provider.rebaseMovement,
        getActorRegistry = Provider.GetActorRegistry,
    })
end

return Provider
