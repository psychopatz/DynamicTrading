if DTAbstract and DTAbstract.Enabled == false then return end
-- Spawn, actor-group binding, and lease acquisition helpers for DTAbstract.TraderWorldProvider.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local M = {}

local function generateTraderID(seed, serial, factionHint)
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local gen = sw and sw.Generation or nil
    if not gen then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/Generation/PC_SurvivorWorldGenerationCore")
        if loaded then gen = loaded end
    end
    if gen and type(gen.EntityID) == "function" then
        return gen.EntityID("trader", seed, "dt", serial, factionHint)
    end
    return "tr_gen_" .. tostring(serial or 1)
end

local function nextSequence(I)
    local service = I.Service
    local count = 0
    if service and type(service.ForEach) == "function" then
        service.ForEach(function(id)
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

local function acquire(Provider, I, actor, now)
    local presence = PsychopatzCore
        and PsychopatzCore.SurvivorWorldPresence or nil
    if not presence then
        presence = require
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldPresence"
    end
    local acquired, reason = presence.EnsureAbstract(actor.actorId, {
        actorRegistry = I.registry(),
        provider = Provider.ID,
        owner = "dtcommon:trader_world",
        now = now,
    })
    if not acquired then return nil, reason end
    return acquired
end

local function releaseAcquired(I, actor, now)
    if not actor then return true end
    local adapter = I.coreProvider()
    local released, reason = adapter.Release(actor, {
        Actors = I.actors(),
    }, {
        owner = "dtcommon:trader_world",
        now = now,
    })
    if not released then return false, reason end
    local reg = I.registry()
    if not reg then return false, "actor_registry_unavailable" end
    local committed
    committed, reason = reg:Commit(actor.actorId, released, actor.revision)
    if not committed then return false, reason end
    return true
end

local function placeDebugCandidate(I, candidate, position)
    if type(candidate) ~= "table"
        or type(position) ~= "table"
        or tonumber(position.x) == nil
        or tonumber(position.y) == nil
    then
        return candidate
    end
    local runtime = I.Runtime
    local world = runtime.GetRegistry()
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
        runtime.MarkDirty("dtabstract_debug_spawn_reposition")
        if runtime.SurvivorWorld
            and runtime.SurvivorWorld.RuntimeStore
            and type(runtime.SurvivorWorld.RuntimeStore.Save) == "function"
        then
            runtime.SurvivorWorld.RuntimeStore.Save()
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

local function resolveSpawnPosition(I, spec, sequence)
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
    local runtime = I.Runtime
    local world = runtime.GetRegistry()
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
    return runtime.ResolveAnchor(spec)
end

function M.Attach(Provider, I)
    function Provider.spawnTrader(spec)
        if not I.authority() then return nil, "server_authority_required" end
        spec = type(spec) == "table" and spec or {}
        local runtime = I.Runtime
        local service = I.Service
        local directory = I.Directory
        local traderGen = I.TraderGeneration

        local sequence = tonumber(spec.sequence) or nextSequence(I)
        local Config = DTCommon and DTCommon.Config or nil
        local separatePool = Config and type(Config.IsSeparateTraderPool) == "function"
            and Config.IsSeparateTraderPool() == true or false
        local candidate, reason = nil, nil
        if not separatePool then
            candidate, reason = runtime.SelectTraderCandidate({
                anchor = spec.position,
                sequence = sequence,
                now = spec.now,
                actorRegistry = I.registry(),
            })
        end
        if not candidate then
            runtime.Ensure({
                anchor = spec.position,
                actorRegistry = I.registry(),
            })
            local spawnPosition = resolveSpawnPosition(I, spec, sequence)
            if not spawnPosition then
                return nil, "spawn_position_unavailable"
            end
            candidate, reason = traderGen.GenerateForFaction({
                provider = Provider.ID,
                presenceMode = "abstract",
                registry = runtime.GetRegistry(),
                actorRegistry = I.registry(),
                position = spawnPosition,
                memberCount = spec.memberCount,
                createdAt = spec.now,
                pool = separatePool and "dynamic_trading" or nil,
                source = separatePool and "DT_TRADER_POOL" or nil,
            })
        end
        if not candidate and separatePool then
            candidate, reason = runtime.SelectTraderCandidate({
                anchor = spec.position,
                sequence = sequence,
                now = spec.now,
                actorRegistry = I.registry(),
            })
        end
        if not candidate then
            return nil, reason or "canonical_trader_candidate_unavailable"
        end
        if spec.debug == true then
            candidate = placeDebugCandidate(I, candidate, spec.position)
        end

        local settlementID = candidate.communityID
        if not settlementID then
            return nil, "canonical_home_community_missing"
        end
        local settlement = directory and directory.Get
            and directory.Get(settlementID) or nil
        if directory and directory.Get and not settlement then
            return nil, "canonical_home_community_unavailable"
        end

        local reg = I.registry()
        local actor = reg and reg:Get(candidate.actorID) or nil
        if not actor then return nil, "core_actor_not_found" end

        local now = I.worldAge(spec.now)
        local committed
        committed, reason = acquire(Provider, I, actor, now)
        if not committed then
            return nil, reason or "lease_acquire_failed"
        end

        local factionObj = candidate.factionID and runtime.GetRegistry()
            and runtime.GetRegistry().GetFaction
            and runtime.GetRegistry():GetFaction(candidate.factionID) or nil
        local traderID = spec.traderID
            or generateTraderID(
                spec.seed or candidate.actorID or sequence,
                sequence,
                (factionObj and factionObj.name) or candidate.archetype or "trader"
            )
        local actorName = resolveActorDisplayName(actor)
        local createdID, record = service.Create({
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
            local rolledBack, rollbackReason = releaseAcquired(I, committed, now)
            if not rolledBack then
                Provider.LastRollbackError = tostring(rollbackReason or "lease_rollback_failed")
            end
            return nil, record or "trader_create_failed"
        end
        if type(service.BindActorGroup) == "function" then
            local bound, bindReason = service.BindActorGroup(
                createdID,
                candidate.factionID,
                candidate.actorID,
                candidate.memberActorIDs
            )
            if not bound then
                if type(service.Remove) == "function" then
                    service.Remove(createdID)
                end
                local rolledBack, rollbackReason = releaseAcquired(I, committed, now)
                if not rolledBack then
                    Provider.LastRollbackError = tostring(rollbackReason or "lease_rollback_failed")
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

    function Provider.BindActorGroupForTalk(actorID, spec)
        actorID = tostring(actorID or "")
        if actorID == "" then return nil, nil, "actor_id_required" end
        spec = type(spec) == "table" and spec or {}
        local runtime = I.Runtime
        local service = I.Service
        local directory = I.Directory
        local existingID, existingRecord = nil, nil
        if service and type(service.ForEach) == "function" then
            service.ForEach(function(tid, rec)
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

        local candidate, reason = runtime.BuildCandidateForActor(actorID, spec)
        if not candidate then return nil, nil, reason or "actor_group_not_found" end

        local reg = I.registry()
        local actor = reg and reg:Get(candidate.actorID) or nil
        if not actor then return nil, nil, "core_actor_not_found" end

        local now = I.worldAge(spec.now)
        local committed
        committed, reason = acquire(Provider, I, actor, now)
        if not committed then return nil, nil, reason or "lease_acquire_failed" end

        local isProper = candidate.isProperTrader == true
        local factionObj = candidate.factionID and runtime.GetRegistry()
            and runtime.GetRegistry().GetFaction
            and runtime.GetRegistry():GetFaction(candidate.factionID) or nil
        local traderID = generateTraderID(
            candidate.groupID or candidate.actorID,
            nextSequence(I),
            (factionObj and factionObj.name) or (isProper and candidate.archetype or "drifter")
        )
        local actorName = resolveActorDisplayName(actor)
        local settlementID = candidate.communityID
        local settlement = settlementID and directory and directory.Get
            and directory.Get(settlementID) or nil

        local createdID, record = service.Create({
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
            releaseAcquired(I, committed, now)
            return nil, nil, record or "trader_create_failed"
        end
        if type(service.BindActorGroup) == "function" then
            service.BindActorGroup(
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
end

return M
