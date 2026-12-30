if DTLive and DTLive.Enabled == false then return end
-- DTLive Caravan Service public coordinator.
-- Delegates spec/provider mechanics and transaction finalization to compact
-- single-responsibility slices and subscribes to WorldSeedCommitted for
-- deterministic SP/MP caravan materialization. Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

DTLive = DTLive or {}
DTLive.Caravan = DTLive.Caravan or {}
DTLive.CaravanRuntime = DTLive.CaravanRuntime or {}

local Caravan = DTLive.Caravan
local Runtime = DTLive.CaravanRuntime
local Spec = require "DTLive/DTLive_CaravanService_Spec"
local Finalize = require "DTLive/DTLive_CaravanService_Finalize"

local pendingTable = type(Runtime.PendingSpawns) == "table"
    and Runtime.PendingSpawns
    or type(Caravan.PendingSpawns) == "table" and Caravan.PendingSpawns
    or {}
Runtime.PendingSpawns = pendingTable
Caravan.PendingSpawns = pendingTable
local PendingSpawns = pendingTable

local spawnSequence = 0
local MAX_RUNTIME_DIAGNOSTIC_SNAPSHOTS = 12
local MAX_RUNTIME_DIAGNOSTIC_ENTRIES = 16

local function log(level, message)
    print("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function pendingCount()
    local count = 0
    for _ in pairs(PendingSpawns) do count = count + 1 end
    return count
end

local function compareRequestID(left, right)
    return tostring(left.requestID) < tostring(right.requestID)
end

local function sortList(list, comp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, comp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and comp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

local function runtimeDiagnostics(phase, targetRequestID, activeState)
    local snapshots = tonumber(Runtime._runtimeDiagnosticSnapshots) or 0
    if snapshots >= MAX_RUNTIME_DIAGNOSTIC_SNAPSHOTS then return end
    Runtime._runtimeDiagnosticSnapshots = snapshots + 1
    log("INFO", "caravan_runtime_diag phase=" .. tostring(phase)
        .. " pendingCount=" .. tostring(pendingCount())
        .. " target=" .. tostring(targetRequestID))
    if activeState then
        log("INFO", "caravan_runtime_active_state phase=" .. tostring(phase)
            .. " requestID=" .. tostring(activeState.requestID)
            .. " factionID=" .. tostring(activeState.faction and activeState.faction.id))
    end
    local entries = 0
    for requestID, state in pairs(PendingSpawns) do
        entries = entries + 1
        if entries <= MAX_RUNTIME_DIAGNOSTIC_ENTRIES then
            log("INFO", "caravan_runtime_pending phase=" .. tostring(phase)
                .. " key=" .. tostring(requestID)
                .. " factionID=" .. tostring(type(state) == "table" and state.faction and state.faction.id))
        end
    end
end

function Caravan.GetCapacity(record)
    return Spec.GetCapacity(record)
end

-- Wealth-driven physical guard recruitment for living DTLive caravans.
-- Uses organic EntityWealth scaling (no artificial 5-body wall); gracefully
-- no-ops when PNC isn't loaded.
function Caravan.RecruitGuardMember(record, options)
    if type(record) ~= "table" or not record.g then return false, "caravan_faction_missing" end
    options = type(options) == "table" and options or {}
    local factions = PNC and PNC.Factions or nil
    if not factions or type(factions.Get) ~= "function" then
        return false, "hoomans_factions_unavailable"
    end
    local faction = factions.Get(record.g)
    if type(faction) ~= "table" or faction.status ~= "active" or not Spec.IsMobileFaction(faction) then
        return false, "caravan_faction_ineligible"
    end
    local liveCount = 0
    for npcID, present in pairs(type(faction.memberIDs) == "table" and faction.memberIDs or {}) do
        if present == true then
            local rec = Spec.LiveNPC(npcID)
            if rec then liveCount = liveCount + 1 end
        end
    end
    local maxLive = math.max(6, math.floor(tonumber(options.maxLiveCrew) or 12))
    if liveCount >= maxLive then return false, "crew_cap_reached" end
    local spawner = PNC.CommunityDirector and PNC.CommunityDirector.NPCSpawner or nil
    if not spawner or type(spawner.CreateMember) ~= "function" then
        return false, "npc_spawner_unavailable"
    end
    local okNew, npcID = pcall(spawner.CreateMember, faction.id, {
        role = Spec.GUARD_ROLE,
        archetypeID = options.archetypeID,
        actorID = options.actorID,
        seed = options.seed,
        source = "dt_caravan_recruitment",
    })
    if okNew and npcID and tostring(npcID) ~= "" then
        record.m = type(record.m) == "table" and record.m or {}
        record.m[#record.m + 1] = tostring(npcID)
        log("INFO", "caravan_guard_recruited faction=" .. tostring(faction.id)
            .. " npc=" .. tostring(npcID) .. " arch=" .. tostring(options.archetypeID or "auto")
            .. " crew=" .. tostring(liveCount + 1))
        return true, tostring(npcID)
    end
    return false, "guard_spawn_skipped"
end

local UNRESOLVED_NAMES = {
    [""] = true,
    Unknown = true,
    ["Unknown survivor"] = true,
}

function Caravan.ResolveNPCName(npcID)
    local registry = PNC and PNC.Registry or nil
    local identity = PNC and PNC.Identity or nil
    if npcID == nil or tostring(npcID) == "" then return nil end
    local record = registry and type(registry.Get) == "function"
        and registry.Get(tostring(npcID)) or nil
    if type(record) ~= "table" then return nil end
    local summary = identity and type(identity.GetCharacterSummary) == "function"
        and identity.GetCharacterSummary(record) or nil
    local name = summary and summary.displayName
        or record.identity and record.identity.displayName
        or record.displayName or record.name
    name = tostring(name or "")
    if UNRESOLVED_NAMES[name] then return nil end
    return name
end

local function traderNPCID(record)
    if type(record) ~= "table" then return nil end
    local npcID = record.p or record.physicalNpcID or record.l or record.leaderNPCID
    if npcID ~= nil and tostring(npcID) ~= "" then return tostring(npcID) end
    local members = record.m or record.memberNPCIDs
    if type(members) == "table" and members[1] ~= nil then
        return tostring(members[1])
    end
    return nil
end

function Caravan.ResolveTraderDisplayName(record)
    return Caravan.ResolveNPCName(traderNPCID(record))
end

function Caravan.FindPriorityShortageSettlement(x, y, maxRadius)
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local cg = sw and sw.CorridorGraph or nil
    if not cg or type(cg.FindSettlementsByDemand) ~= "function" then
        return nil
    end
    local hits = cg.FindSettlementsByDemand(x or 0, y or 0, maxRadius or 2400, true)
    return type(hits) == "table" and hits[1] or nil
end

function Caravan.GetPendingDebug()
    local output = {}
    for requestID, state in pairs(PendingSpawns) do
        output[#output + 1] = {
            requestID = tostring(requestID),
            factionID = state.faction and tostring(state.faction.id) or nil,
            x = tonumber(state.x) or 0,
            y = tonumber(state.y) or 0,
            z = tonumber(state.z) or 0,
            status = "pending",
        }
    end
    sortList(output, compareRequestID)
    return output
end

function Caravan.Spawn(x, y, z, onComplete, onAccepted, options)
    local at = Spec.WorldAge()
    x = tonumber(x) or 0
    y = tonumber(y) or 0
    z = tonumber(z) or 0
    spawnSequence = spawnSequence + 1
    local seed = table.concat({
        "dynamic_trading",
        tostring(math.floor(at * 1000)),
        tostring(spawnSequence),
    }, ":")
    options = type(options) == "table" and options or {}
    local faction = Spec.CreateFaction(seed, at, options.debug == true)
    if not faction then return nil, "faction_create_failed" end
    local requestID = "dt_spawn_" .. tostring(faction.id)
    local state = {
        requestID = requestID,
        seed = seed,
        faction = faction,
        x = x, y = y, z = z, at = at,
        memberCount = Spec.CaravanMemberCount(),
        debug = options.debug == true,
        presenceMode = options.presenceMode,
        traderID = options.traderID,
        worldManaged = options.worldManaged == true,
        mobilityIntent = options.mobilityIntent,
        onComplete = onComplete,
    }
    PendingSpawns[requestID] = state
    local request = {
        requestID = requestID,
        factionID = faction.id,
        status = "processing",
    }
    log("INFO", "caravan_accepted request=" .. tostring(requestID)
        .. " faction=" .. tostring(faction.id)
        .. " pending=" .. tostring(pendingCount()))
    runtimeDiagnostics("accepted", requestID, state)
    if type(onAccepted) == "function" then
        local util = PsychopatzCore and PsychopatzCore.Util or nil
        local acceptedOK, acceptedReason
        if util and type(util.safeBoundary) == "function" then
            acceptedOK, acceptedReason = util.safeBoundary("DTLive.Caravan.OnAccepted", onAccepted, request)
        else
            acceptedOK, acceptedReason = pcall(onAccepted, request)
        end
        if not acceptedOK then
            log("WARN", "spawn_accept_callback_failed request="
                .. tostring(requestID) .. " reason=" .. tostring(acceptedReason))
        end
    end
    local processed, processReason = Finalize.ProcessState(PendingSpawns, state, runtimeDiagnostics)
    request.status = processed and "spawned" or "failed"
    request.reason = processReason
    if processed and state.result then
        request.traderID = state.result.traderID
        request.actorID = state.result.actorID
        request.factionID = state.result.factionID or request.factionID
    end
    return request
end

-- Never pass force=true here: forcing all MaxRoamingTraders (8 caravans = 24 bodies)
-- synchronously on Frame 0 stalls startup and pops the OS "Not Responding" dialog.
-- Trickle at most 1 abstract caravan on world seed and let the periodic world tick
-- fill remaining roaming capacity smoothly over time.
function Caravan.OnWorldSeedCommitted(summary)
    local worldRuntime = DTCommon and DTCommon.TraderWorldRuntime or nil
    if worldRuntime and type(worldRuntime.Tick) == "function" then
        local util = PsychopatzCore and PsychopatzCore.Util or nil
        if util and type(util.safeBoundary) == "function" then
            util.safeBoundary("DTLive.WorldSeedCommitted.TraderWorldTick", function()
                worldRuntime.Tick(false, Spec.WorldAge())
                if type(worldRuntime.PublishProjectionIfDirty) == "function" then
                    worldRuntime.PublishProjectionIfDirty(true)
                end
            end)
        else
            worldRuntime.Tick(false, Spec.WorldAge())
            if type(worldRuntime.PublishProjectionIfDirty) == "function" then
                worldRuntime.PublishProjectionIfDirty(true)
            end
        end
    end
    Caravan.LastWorldSeedSummary = summary
    return true
end

function Caravan.BindWorldSeedEvent()
    if Caravan._worldSeedBound then return true end
    local seedEvt = PNC and PNC.WorldPopulation and PNC.WorldPopulation.Events
        and PNC.WorldPopulation.Events.WorldSeedCommitted or nil
    if seedEvt and type(seedEvt.Subscribe) == "function" then
        Caravan._worldSeedBound = true
        seedEvt.Subscribe("dtlive.caravan_world_seed", Caravan.OnWorldSeedCommitted, 50)
        return true
    end
    return false
end

Caravan.BindWorldSeedEvent()

return Caravan
