if DTAbstract and DTAbstract.Enabled == false then return end
-- DTAbstract adopter for the canonical PsychopatzCore SurvivorWorld.
-- Owns no population/world persistence; it only activates Core and resolves
-- existing canonical actors/groups for DynamicTrading commercial roles.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

DTAbstract = DTAbstract or {}
DTAbstract.SurvivorWorldRuntime =
    DTAbstract.SurvivorWorldRuntime or {}

local Runtime = DTAbstract.SurvivorWorldRuntime
local SurvivorWorld = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"

local function compareTraderCandidate(left, right)
    if left.distanceSquared ~= nil
        and right.distanceSquared ~= nil
        and left.distanceSquared ~= right.distanceSquared
    then
        return left.distanceSquared < right.distanceSquared
    end
    return tostring(left.groupID) < tostring(right.groupID)
end

local function sortList(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

local customActorRegistry

function Runtime.SetActorRegistry(value)
    customActorRegistry = value
end

function Runtime.GetActorRegistry()
    return customActorRegistry or Actors.DefaultRegistry
end

local function engineSeedString()
    local instance = WorldGenParams and WorldGenParams.INSTANCE or nil
    if not instance or not instance.getSeedString then return nil end
    local ok, value = pcall(instance.getSeedString, instance)
    value = ok and tostring(value or "") or ""
    return value ~= "" and value or nil
end

function Runtime.ResolveAnchor(spec)
    spec = type(spec) == "table" and spec or {}
    local source = spec.anchor or spec.position
    if type(source) == "table"
        and tonumber(source.x) ~= nil
        and tonumber(source.y) ~= nil
    then
        return {
            x = tonumber(source.x),
            y = tonumber(source.y),
            z = tonumber(source.z) or 0,
        }
    end
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.GetAnchor) == "function" then
        local anchored = readiness.GetAnchor()
        if type(anchored) == "table"
            and tonumber(anchored.x) ~= nil
            and tonumber(anchored.y) ~= nil
        then
            return { x = anchored.x, y = anchored.y, z = anchored.z or 0 }
        end
    end
    local corePlayers = PsychopatzCore and PsychopatzCore.Players or nil
    if corePlayers and type(corePlayers.GetFirstAuthorityPlayer) == "function" then
        local _, point = corePlayers.GetFirstAuthorityPlayer()
        if point then return point end
    end
    return nil
end

function Runtime.Ensure(spec)
    spec = type(spec) == "table" and spec or {}
    local registry = SurvivorWorld.GetRuntimeRegistry()
    if registry then
        local counts = registry:Counts()
        local population = registry:GetPopulation()
        if counts.communities > 0
            or counts.groups > 0
            or population.bootstrapCompleted == true
        then
            Runtime.Registry = registry
            return registry, "existing"
        end
    end

    -- When ProjectHoomans is active, PopulationDirector is the single world-seed
    -- authority — do not run a competing DTAbstract world bootstrap that seeds
    -- duplicate communities/groups around spawn.
    if rawget(_G, "PNC") ~= nil and spec.forceBootstrap ~= true then
        registry = registry or SurvivorWorld.ActivateRuntime({
            worldSeed = SurvivorWorld.Generation.ResolveWorldSeed({
                seedString = engineSeedString(),
            }),
        })
        Runtime.Registry = registry
        return registry, "delegated_to_hoomans"
    end

    local anchor = Runtime.ResolveAnchor(spec)
    if not anchor then
        registry = registry or SurvivorWorld.ActivateRuntime({
            worldSeed = SurvivorWorld.Generation.ResolveWorldSeed({
                seedString = engineSeedString(),
            }),
        })
        Runtime.Registry = registry
        return nil, "survivor_world_anchor_unavailable"
    end

    local Config = DTCommon and DTCommon.Config or nil
    local defaultCommunities = Config and type(Config.GetInitialSettlementCount) == "function"
        and Config.GetInitialSettlementCount() or 6
    local separatePool = Config and type(Config.IsSeparateTraderPool) == "function"
        and Config.IsSeparateTraderPool() == true or false
    local maxTraders = Config and type(Config.GetMaxRoamingTraders) == "function"
        and Config.GetMaxRoamingTraders() or 8

    local result
    registry, result = SurvivorWorld.Bootstrap.EnsureRuntime({
        seedString = engineSeedString(),
        anchor = anchor,
        communityCount = spec.communityCount or defaultCommunities,
        groupCount = spec.groupCount or defaultCommunities,
        primaryArchetypeID = DTCommon
            and DTCommon.TRADER_PROFILE_ID or "DT.trader",
        -- When SeparateTraderPool is enabled, do not consume Project Hoomans's
        -- general survivor group slots during world bootstrap; DT spawns its
        -- own dedicated trader groups up to MaxRoamingTraders.
        primaryGroupCount = separatePool and 0 or math.min(maxTraders, defaultCommunities),
        primaryGroupType = "CARAVAN",
        primaryMission = "TRADE",
        source = "WORLD_POPULATION_BOOTSTRAP",
        actorRegistry = spec.actorRegistry
            or Runtime.GetActorRegistry(),
    })
    if not registry then return nil, result end
    Runtime.Registry = registry
    Runtime.LastBootstrapReason = result
    return registry, result
end

local function usedActorIDs()
    local used = {}
    local service = DTCommon and DTCommon.TraderService or nil
    if service and type(service.ForEach) == "function" then
        service.ForEach(function(_, record)
            local ca = record and record.ca or nil
            local actorID = ca
                and (ca.actorID) or nil
            if actorID then used[tostring(actorID)] = true end
        end)
    end
    return used
end

local function traderGroup(registry, group)
    if type(group) ~= "table" then return false end
    local kind = string.upper(tostring(group.groupType or ""))
    if kind == "CARAVAN" or kind == "TRADER" then return true end
    local faction = registry:GetFaction(group.factionID)
    return faction and DTCommon
        and type(DTCommon.IsTraderFaction) == "function"
        and DTCommon.IsTraderFaction(faction) == true
end

function Runtime.ListTraderCandidates(spec)
    spec = type(spec) == "table" and spec or {}
    local registry, reason = Runtime.Ensure(spec)
    if not registry then return {}, reason end
    local actorRegistry = spec.actorRegistry
        or Runtime.GetActorRegistry()
    local used = usedActorIDs()
    local output = {}
    local anchor = Runtime.ResolveAnchor(spec)

    for _, group in ipairs(registry:ListGroups() or {}) do
        if traderGroup(registry, group) then
            local actorID = group.leaderActorID
                or (group.memberActorIDs and group.memberActorIDs[1])
            if actorID and not used[tostring(actorID)] then
                local actor = actorRegistry and actorRegistry:Get(actorID)
                if actor then
                    local position =
                        registry:ProjectGroupMemberPosition(
                            group.id,
                            actorID,
                            actor.world,
                            spec.now
                        )
                    position = position
                        or (group.location and {
                            x = group.location.x,
                            y = group.location.y,
                            z = group.location.z or 0,
                        })
                    local distanceSquared
                    if anchor and position then
                        local dx = position.x - anchor.x
                        local dy = position.y - anchor.y
                        distanceSquared = dx * dx + dy * dy
                    end
                    output[#output + 1] = {
                        actorID = actorID,
                        groupID = group.id,
                        factionID = group.factionID,
                        communityID = group.homeCommunityID,
                        memberActorIDs = group.memberActorIDs,
                        position = position,
                        distanceSquared = distanceSquared,
                    }
                end
            end
        end
    end
    sortList(output, compareTraderCandidate)
    return output
end

function Runtime.SelectTraderCandidate(spec)
    local candidates, reason = Runtime.ListTraderCandidates(spec)
    if #candidates == 0 then
        return nil, reason or "canonical_trader_candidate_unavailable"
    end
    local sequence = math.max(
        1,
        math.floor(tonumber(spec and spec.sequence) or 1)
    )
    return candidates[((sequence - 1) % #candidates) + 1]
end

function Runtime.FindGroupForActor(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, "actor_id_required" end
    local registry = Runtime.GetRegistry()
    if not registry then return nil, "survivor_world_unavailable" end
    for _, group in ipairs(registry:ListGroups() or {}) do
        for _, memberID in ipairs(group.memberActorIDs or {}) do
            if tostring(memberID) == actorID then
                return group
            end
        end
    end
    return nil, "actor_group_not_found"
end

function Runtime.BuildCandidateForActor(actorID, spec)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, "actor_id_required" end
    spec = type(spec) == "table" and spec or {}
    local registry, reason = Runtime.Ensure(spec)
    if not registry then return nil, reason end
    local actorRegistry = spec.actorRegistry or Runtime.GetActorRegistry()
    local group, grpReason = Runtime.FindGroupForActor(actorID)
    if not group then return nil, grpReason end
    local leaderID = tostring(group.leaderActorID or (group.memberActorIDs and group.memberActorIDs[1]) or actorID)
    local actor = actorRegistry and actorRegistry:Get(leaderID) or nil
    if not actor then return nil, "core_actor_not_found" end
    local position = registry:ProjectGroupMemberPosition(group.id, leaderID, actor.world, spec.now)
        or (group.location and {
            x = group.location.x,
            y = group.location.y,
            z = group.location.z or 0,
        })
    return {
        actorID = leaderID,
        requestedActorID = actorID,
        groupID = group.id,
        factionID = group.factionID,
        communityID = group.homeCommunityID,
        memberActorIDs = group.memberActorIDs,
        position = position,
        isProperTrader = traderGroup(registry, group),
    }
end

function Runtime.ProcessCaravanArrival(group, community, nowHours)
    local ops = SurvivorWorld and SurvivorWorld.SettlementOps or nil
    if not ops or type(ops.ResolveTraderBarter) ~= "function" then
        return nil, "settlement_ops_unavailable"
    end
    local report, reason = ops.ResolveTraderBarter(group, community, nowHours)
    if report and report.traded == true then
        Runtime.MarkDirty("dtabstract_caravan_settlement_barter")
    end
    return report, reason
end

function Runtime.MarkDirty(reason)
    return SurvivorWorld.RuntimeStore.MarkDirty(
        reason or "dtabstract_survivor_world_mutation"
    )
end

function Runtime.GetRegistry()
    return Runtime.Registry
        or SurvivorWorld.GetRuntimeRegistry()
end

Runtime.SurvivorWorld = SurvivorWorld
Runtime.Actors = Actors

local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
if readiness and type(readiness.OnWorldAnchored) == "function"
    and not Runtime._readinessBound
then
    Runtime._readinessBound = true
    readiness.OnWorldAnchored("dtabstract.survivor_world_runtime", function(ctx)
        local role = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
        if role and type(role.HasServerAuthority) == "function"
            and not role.HasServerAuthority()
        then
            return
        end
        Runtime.Ensure({
            anchor = type(ctx) == "table" and ctx.anchor or nil,
        })
    end, 45)
end

return Runtime
