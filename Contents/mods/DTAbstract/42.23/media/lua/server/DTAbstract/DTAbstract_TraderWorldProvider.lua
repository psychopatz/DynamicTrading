if DTAbstract and DTAbstract.Enabled == false then return end
-- DTAbstract representation provider for DTCommon.TraderWorld.
-- Canonical survivor identity, group membership, geography and movement live in
-- PsychopatzCore SurvivorWorld. DTAbstract only binds commercial roles and
-- executes the abstract representation of those existing canonical entities.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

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
    or require "PsychopatzCore/Travel/PC_Travel"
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
    local value = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_Actors")
    return value or nil
end

local function registry()
    return Runtime.GetActorRegistry()
end

local function coreProvider()
    return DTAbstract.CoreProvider
        or require "DTAbstract/DTAbstract_CoreProvider"
end

local Internal = Provider.Internal or {}
Provider.Internal = Internal
Internal.Service = Service
Internal.Directory = Directory
Internal.Runtime = Runtime
Internal.Travel = Travel
Internal.TraderGeneration = TraderGeneration
Internal.authority = authority
Internal.worldAge = worldAge
Internal.actors = actors
Internal.registry = registry
Internal.coreProvider = coreProvider

function Provider.SetActorRegistry(value)
    Runtime.SetActorRegistry(value)
end

function Provider.GetActorRegistry()
    return registry()
end

function Provider.ownsRecord(_, record)
    local ca = record and record.ca or nil
    return ca ~= nil and tostring(ca.provider or "") == Provider.ID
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

local SpawnSlice = require "DTAbstract/DTAbstract_TraderWorldProvider_Spawn"
local MovementSlice = require "DTAbstract/DTAbstract_TraderWorldProvider_Movement"
if SpawnSlice and type(SpawnSlice.Attach) == "function" then
    SpawnSlice.Attach(Provider, Internal)
end
if MovementSlice and type(MovementSlice.Attach) == "function" then
    MovementSlice.Attach(Provider, Internal)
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
        haltRendezvousHere = Provider.haltRendezvousHere,
        releaseRendezvous = Provider.releaseRendezvous,
        onSocialEscalation = Provider.onSocialEscalation,
        isConversationHeld = Provider.IsConversationHeld,
        reconcileRecord = Provider.reconcileRecord,
        getPosition = Provider.getPosition,
        rebaseMovement = Provider.rebaseMovement,
        getActorRegistry = Provider.GetActorRegistry,
    })
end

return Provider
