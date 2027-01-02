if DTLive and DTLive.Enabled == false then return end
-- Caravan faction/spec builder, cleanup, capacity, and TraderGeneration provider
-- for DTLive. Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end

DTLive = DTLive or {}
DTLive.Caravan = DTLive.Caravan or {}

local Generation = require
    "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldGeneration"
local TraderGeneration = require
    "DTCommon/DTCommon_TraderGeneration"

local Spec = {}

Spec.MERCHANT_ROLE = "trader"
Spec.GUARD_ROLE = "guard"
Spec.LEADER_ROLE = "leader"
Spec.MEDIC_ROLE = "medic"
Spec.FACTION_ARCHETYPE = DTCommon and DTCommon.TRADER_PROFILE_ID or "DT.trader"
Spec.FACTION_NAME_FALLBACK = "Trading Caravan"
Spec.MEMBER_COUNT_OPTION = "CaravanMemberCount"
Spec.MEMBER_COUNT_DEFAULT = 3
Spec.MEMBER_COUNT_MIN = 1
Spec.MEMBER_COUNT_MAX = 24
Spec.DEBUG_SITE_RADIUS = 3

local UNRESOLVED_NAMES = {
    [""] = true,
    Unknown = true,
    ["Unknown survivor"] = true,
}

function Spec.WorldAge()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return sig.GetWorldAgeHours()
    end
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gameTime:getWorldAgeHours()) or 0)
    end
    return 0
end

function Spec.CaravanMemberCount(seed)
    local vars = SandboxVars and SandboxVars.DTLive or nil
    local explicit = tonumber(vars and vars[Spec.MEMBER_COUNT_OPTION])
    local value = explicit
    if not value then
        local cfg = DTCommon and DTCommon.Config or nil
        if cfg and type(cfg.RollStartingCrew) == "function" then
            value = cfg.RollStartingCrew(seed or "dtlive_caravan")
        else
            value = Spec.MEMBER_COUNT_DEFAULT
        end
    end
    value = math.floor(value)
    return math.max(Spec.MEMBER_COUNT_MIN, math.min(Spec.MEMBER_COUNT_MAX, value))
end

function Spec.CaravanRoleOrder(count)
    local order = {}
    local total = math.max(1, tonumber(count) or Spec.MEMBER_COUNT_DEFAULT)
    for index = 1, total do
        if index == 1 then
            order[index] = Spec.MERCHANT_ROLE
        elseif index == 3 and total >= 4 then
            order[index] = Spec.MEDIC_ROLE
        else
            order[index] = Spec.GUARD_ROLE
        end
    end
    return order
end

function Spec.LiveNPC(npcID)
    local registry = PH and PH.Registry
    local record = registry and type(registry.Get) == "function"
        and registry.Get(npcID) or nil
    if not record or record.alive == false then return nil end
    return record
end

function Spec.PhysicalNPC(npcID)
    local record = Spec.LiveNPC(npcID)
    local liveState = PH and PH.Const and PH.Const.PRESENCE_LIVE or "live"
    if not record or record.presenceState ~= liveState then return nil end
    return record
end

function Spec.SiteFor(factionID, x, y, z, at)
    local radius = Spec.DEBUG_SITE_RADIUS
    return {
        id = "community_site_dt_" .. tostring(factionID),
        kind = "radius",
        home = { x = x, y = y, z = z, radius = radius },
        bounds = {
            minX = x - radius, minY = y - radius,
            maxX = x + radius, maxY = y + radius,
            minZ = z, maxZ = z,
        },
        createdAt = at,
        revision = 1,
    }
end

function Spec.IsMobileFaction(faction)
    if type(faction) ~= "table" then return false end
    if PH and PH.Factions and type(PH.Factions.IsMobileGroup) == "function" then
        return PH.Factions.IsMobileGroup(faction) == true
    end
    return type(faction.tags) == "table" and faction.tags.mobileGroup == true
end

function Spec.GetCapacity(record, store)
    local cap = DTCommon and (rawget(DTCommon, "TraderCapacity")
        or require "DTCommon/DTCommon_TraderCapacity") or nil
    local usedWeight = 0
    if store and type(store.getWeight) == "function" then
        local ok, w = pcall(store.getWeight, store)
        if ok and tonumber(w) ~= nil then usedWeight = math.max(0, tonumber(w)) end
    end
    local faction = record and record.g and PH and PH.Factions
        and type(PH.Factions.Get) == "function" and PH.Factions.Get(record.g) or nil
    -- Stationary settlement trading posts use settlement depot capacity.
    local worldRole = record and record.ca and record.ca.worldRole or nil
    if (faction and not Spec.IsMobileFaction(faction)) or worldRole == "resident" then
        if cap and type(cap.ResolveMaxWeight) == "function" then
            return usedWeight, cap.ResolveMaxWeight(record, store, { worldRole = "resident" })
        end
        return usedWeight, 500
    end
    if not record or not PH or not PH.Factions
        or type(PH.Factions.Get) ~= "function"
    then
        if cap and type(cap.ResolveMaxWeight) == "function" then
            return usedWeight, cap.ResolveMaxWeight(record, store)
        end
        return nil
    end
    local ids, seen = {}, {}
    if faction and type(faction.memberIDs) == "table" then
        for npcID in pairs(faction.memberIDs) do
            if not seen[npcID] then
                seen[npcID] = true
                ids[#ids + 1] = npcID
            end
        end
    elseif type(record.m) == "table" then
        for index = 1, #record.m do
            local npcID = record.m[index]
            if not seen[npcID] then
                seen[npcID] = true
                ids[#ids + 1] = npcID
            end
        end
    end
    local liveCount = 0
    local bagMaxWeight = 0
    for index = 1, #ids do
        local member = Spec.LiveNPC(ids[index])
        if member and member.alive ~= false then
            liveCount = liveCount + 1
            for _, item in pairs(member.inventory and member.inventory.items or {}) do
                if type(item) == "table" and item.wornSlot ~= nil
                    and item.bagContainer ~= nil
                then
                    local bagCapacity = tonumber(item.maxWeight) or 0
                    if bagCapacity > 0 then
                        bagMaxWeight = bagMaxWeight + bagCapacity
                    end
                end
            end
        end
    end
    if liveCount < 1 then
        if cap and type(cap.ResolveMaxWeight) == "function" then
            return usedWeight, cap.ResolveMaxWeight(record, store)
        end
        return nil
    end
    -- Realistic roaming foot caravan capacity: base cargo/member + real worn bag volume (no (1+red) inflation).
    local archReg = DTCommon and rawget(DTCommon, "TraderArchetypes") or nil
    local archID = record.sp or (record.ca and record.ca.specialtyID) or nil
    local arch = archReg and archID and type(archReg.Get) == "function" and archReg.Get(archID) or nil
    local capMult = arch and tonumber(arch.capacityMultiplier) or 1.0
    local maxWeight = math.floor(((liveCount * 20) + bagMaxWeight) * capMult + 0.5)
    if maxWeight < 65 then maxWeight = 65 end
    return usedWeight, maxWeight
end

local function factionName(seed)
    local profiles = Generation and Generation.Profiles or nil
    if not profiles or type(profiles.FactionName) ~= "function" then
        return Spec.FACTION_NAME_FALLBACK
    end
    local usedNames = nil
    if PH and PH.Factions and type(PH.Factions.List) == "function" then
        usedNames = {}
        local list = PH.Factions.List() or {}
        for index = 1, #list do
            local faction = list[index]
            if faction and faction.name then
                usedNames[string.lower(tostring(faction.name))] = true
            end
        end
    end
    local name = profiles.FactionName(
        Spec.FACTION_ARCHETYPE,
        Generation.SeedText(seed),
        usedNames and { usedNames = usedNames } or nil
    )
    name = type(name) == "string" and name or ""
    if name == "" then return Spec.FACTION_NAME_FALLBACK end
    return name
end

local function factionTags(debug)
    local constants = PH and PH.FactionConstants or {}
    local policy = PH and PH.PopulationHoomansPolicy or nil
    local tags = policy and type(policy.FactionTags) == "function"
        and policy.FactionTags(Spec.FACTION_ARCHETYPE, "MOBILE_GROUP") or {}
    if tags.mobileGroup == nil then tags.mobileGroup = true end
    if tags.mobilePathMode == nil then
        tags.mobilePathMode = constants.MOBILE_PATH_RANDOM or "random"
    end
    tags.dynamicTrading = true
    tags.abstractSurvivalTolerance = 1.75
    tags.abstractCasualtyResistance = 0.50
    tags.protectLeaderInAttrition = true
    if debug == true then tags.debugCaravan = true end
    return tags
end

function Spec.CreateFaction(seed, at, debug)
    if not PH or not PH.Factions or type(PH.Factions.Create) ~= "function" then
        return nil, "project_hoomans_faction_unavailable"
    end
    local ok, reason, faction = PH.Factions.Create({
        name = factionName(seed),
        archetypeID = Spec.FACTION_ARCHETYPE,
        createdAt = at,
        tags = factionTags(debug),
    })
    if not ok then return nil, reason end
    return faction
end

function Spec.CleanupFaction(factionID, npcIDs, at, reason)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if PH and PH.Factions and type(PH.Factions.RemoveNPC) == "function" then
        for index = #(npcIDs or {}), 1, -1 do
            PH.Factions.RemoveNPC(factionID, npcIDs[index], reason or "caravan_rollback", at)
        end
    end
    if PH and PH.API and type(PH.API.Despawn) == "function" then
        for index = #(npcIDs or {}), 1, -1 do
            PH.API.Despawn(npcIDs[index])
        end
    end
    if PH and PH.Factions and type(PH.Factions.Destroy) == "function" then
        PH.Factions.Destroy(factionID, reason or "caravan_rollback", at)
    end
    if PH and PH.AbstractGroups and type(PH.AbstractGroups.FindByFactionID) == "function" then
        local orphanGroup = PH.AbstractGroups.FindByFactionID(factionID)
        if orphanGroup then
            if PH.AbstractLocations and type(PH.AbstractLocations.Depart) == "function" then
                if util and type(util.safeBoundary) == "function" then
                    util.safeBoundary("DTLive.Cleanup.Depart", PH.AbstractLocations.Depart, orphanGroup, at)
                else
                    pcall(PH.AbstractLocations.Depart, orphanGroup, at)
                end
            end
            if type(PH.AbstractGroups.Remove) == "function" then
                if util and type(util.safeBoundary) == "function" then
                    util.safeBoundary("DTLive.Cleanup.RemoveGroup", PH.AbstractGroups.Remove, orphanGroup.id, reason or "caravan_rollback")
                else
                    pcall(PH.AbstractGroups.Remove, orphanGroup.id, reason or "caravan_rollback")
                end
            elseif PH.HoomansWorldView and PH.HoomansWorldView.Registry
                and type(PH.HoomansWorldView.Registry.groupsByID) == "table"
            then
                PH.HoomansWorldView.Registry.groupsByID[orphanGroup.id] = nil
                if type(PH.HoomansWorldView.Touch) == "function" then
                    PH.HoomansWorldView.Touch("caravan_rollback_group_removed")
                end
            end
        end
    end
end

function Spec.BuildNativeSpec(state)
    local constants = PH and PH.FactionConstants or {}
    local GROUP_SIZE = state.memberCount
    return {
        x = state.x, y = state.y, z = state.z,
        groupSize = GROUP_SIZE,
        actorPrefix = "dt:" .. tostring(state.seed) .. ":" .. tostring(state.faction.id),
        roleOrder = Spec.CaravanRoleOrder(state.memberCount),
        assignLeader = false,
        presenceMode = state.presenceMode or "live",
        allowLive = true,
        useExisting = false,
        mobilePathMode = constants.MOBILE_PATH_RANDOM or "random",
        mobileControlMode = constants.MOBILE_CONTROL_STRATEGIC or "strategic",
        mobilityIntent = state.mobilityIntent or "dynamic_trading_managed",
        siteSpec = Spec.SiteFor(state.faction.id, state.x, state.y, state.z, state.at),
        debug = state.debug == true,
        uniqueNPC = false,
        generation = {
            source = "dynamic_trading",
            generationId = state.requestID,
            seed = state.seed,
            createdAt = state.at,
            requestID = state.requestID,
        },
    }
end

TraderGeneration.RegisterProvider("DTLive", {
    GenerateForFaction = function(spec)
        if not PH or not PH.Factions or type(PH.Factions.Get) ~= "function"
            or not PH.MobileGroupDirector
            or type(PH.MobileGroupDirector.MaterializeCoreGroup) ~= "function"
        then
            return false, "mobile_director_unavailable"
        end
        local native = {}
        for key, value in pairs(spec.nativeSpec or {}) do native[key] = value end
        native.presenceMode = spec.presenceMode or native.presenceMode or "live"
        local faction = PH.Factions.Get(spec.factionID)
        if not faction then return false, "faction_not_found" end

        local canonical, reason = TraderGeneration.GenerateCanonicalGroup({
            provider = "DTLive",
            presenceMode = "abstract",
            position = { x = native.x, y = native.y, z = native.z },
            factionID = spec.factionID,
            factionName = faction.name,
            factionArchetypeID = faction.archetypeID,
            actorPrefix = native.actorPrefix,
            groupID = native.groupID,
            locationID = native.siteSpec and native.siteSpec.id or nil,
            locationKind = "temporary",
            groupType = "CARAVAN",
            initialMission = "TRADE",
            memberCount = native.groupSize,
            source = "DYNAMIC_TRADING_CARAVAN",
            createdAt = native.generation and native.generation.createdAt or nil,
            archetype = spec.archetype or spec.specialty,
            settlementProfileID = spec.settlementProfileID,
        })
        if not canonical then return false, reason end
        native.actorIDs = canonical.memberActorIDs
        native.groupID = canonical.groupID
        native.memberSpecs = canonical.memberSpecs
        native.canonicalGroup = true

        local util = PsychopatzCore and PsychopatzCore.Util or nil
        local callOK, ok, matReason, generated
        if util and type(util.safeBoundary) == "function" then
            callOK, ok, matReason, generated = util.safeBoundary(
                "DTLive.MaterializeCoreGroup",
                PH.MobileGroupDirector.MaterializeCoreGroup,
                spec.factionID,
                native
            )
        else
            callOK, ok, matReason, generated = pcall(
                PH.MobileGroupDirector.MaterializeCoreGroup,
                spec.factionID,
                native
            )
        end
        if not callOK then return false, "mobile_generation_exception" end
        if not ok then return ok, matReason, generated end
        generated = generated or {}
        generated.canonicalCreatedActorIDs = canonical.createdActorIDs
        generated.canonicalActorIDs = canonical.memberActorIDs
        generated.memberSpecs = canonical.memberSpecs
        generated.groupID = canonical.groupID
        generated.archetype = canonical.archetype
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        if actors and actors.RuntimeStore and type(actors.RuntimeStore.Save) == "function" then
            actors.RuntimeStore.Save()
        end
        return ok, matReason, generated
    end,
})

return Spec
