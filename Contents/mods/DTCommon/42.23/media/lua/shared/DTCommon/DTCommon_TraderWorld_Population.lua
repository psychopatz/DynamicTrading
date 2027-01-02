-- Managed trader enumeration, spawning, reconciliation, and canonical adoption
-- for DTCommon.TraderWorld. Kahlua2-safe Lua 5.1.
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}
DTCommon.TraderWorld = DTCommon.TraderWorld or {}
local World = DTCommon.TraderWorld
local I = World.Internal or {}

local function providerOwnsRecord(traderID, record, providersList)
    local providers = I.Providers
    local list = providersList
    if not list and providers then
        list = type(providers.ListReadOnly) == "function"
            and providers.ListReadOnly() or providers.List()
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
    local policy = I.policyFor(record)
    if not policy then return false end
    if policy.worldManaged == true then return true end

    local owned, providerID = providerOwnsRecord(traderID, record, providersList)
    if owned then
        policy.worldManaged = true
        policy.worldRole = policy.worldRole or World.DEFAULT_ROLE
        policy.provider = policy.provider or providerID
        policy.lifecycleState = policy.lifecycleState or "idle"
        I.savePolicy(record, policy)
        return true
    end
    return false
end

function World.ListManaged(role)
    local service = I.Service
    local providers = I.Providers
    local output = {}
    if not service or type(service.ForEach) ~= "function" then return output end
    role = role and tostring(role) or nil
    local providersList = providers and (
        type(providers.ListReadOnly) == "function"
            and providers.ListReadOnly() or providers.List()
    ) or nil
    local retiredStatus = tostring((DTCommon and DTCommon.STATUS_RETIRED) or "RETIRED")
    service.ForEach(function(traderID, record)
        if type(record) ~= "table" or tostring(record.s or "") == retiredStatus then
            return
        end
        if inferManaged(traderID, record, providersList) then
            local policy = I.policyFor(record)
            if policy and tostring(policy.lifecycleState or "") ~= "retired"
                and (not role or policy.worldRole == role)
            then
                output[#output + 1] = {
                    traderID = traderID,
                    record = record,
                    policy = policy,
                }
            end
        end
    end)
    I.sortByTraderID(output)
    return output
end

function World.CountManaged(role)
    return #World.ListManaged(role)
end

function World.ListByProvider(providerID)
    local service = I.Service
    providerID = tostring(providerID or "")
    local output = {}
    if providerID == "" or not service
        or type(service.ForEach) ~= "function"
    then
        return output
    end
    service.ForEach(function(traderID, record)
        local policy = I.policyFor(record)
        if policy and tostring(policy.provider or "") == providerID then
            output[#output + 1] = {
                traderID = traderID,
                record = record,
                policy = policy,
            }
        end
    end)
    I.sortByTraderID(output)
    return output
end

function World.CountByProvider(providerID)
    return #World.ListByProvider(providerID)
end

function World.SpawnTrader(providerID, spec)
    if not I.authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    providerID = tostring(providerID or "")
    local provider = I.Providers and I.Providers.Get(providerID) or nil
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

local function providerForSpawn(context)
    if not I.Providers then return nil end
    return I.Providers.Select("spawnTrader", context)
end

function World.ReconcileProviders()
    local service = I.Service
    local providers = I.Providers
    local summary = { checked = 0, changed = 0, failed = 0, rebound = 0 }
    if not service or type(service.ForEach) ~= "function" then return summary end
    local fallbackAbstract = providers and providers.Get("DTAbstract") or nil
    service.ForEach(function(traderID, record)
        local provider, providerID, policy = I.activeProvider(record)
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
            PC_Log.Raw("[DT][INFO] provider_hotswap trader=" .. tostring(traderID)
                .. " " .. tostring(providerID) .. "->DTAbstract")
        end
        if provider and type(provider.reconcileRecord) == "function" then
            summary.checked = summary.checked + 1
            local ok, accepted, reason = pcall(provider.reconcileRecord, traderID, record)
            if not ok or accepted == false then
                summary.failed = summary.failed + 1
            elseif reason == "changed" then
                summary.changed = summary.changed + 1
            end
        end
    end)
    if summary.changed > 0 then
        I.persist()
    end
    return summary
end

function World.EnsurePopulation(now, spawnBudget, precomputedManaged)
    if not I.authority() then
        return { managed = 0, spawned = 0, skipped = "not_authority" }
    end
    now = I.worldAge(now)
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
            PC_Log.Raw("[DT][WARN] ensure_population_spawn_failed provider="
                .. tostring(provider.id) .. " seq=" .. tostring(#managed + index)
                .. " reason=" .. tostring(summary.skipped))
            break
        end
        summary.spawned = summary.spawned + 1
        summary.managed = summary.managed + 1
    end
    return summary
end

function World.AdoptCanonicalCaravanGroup(canonicalGroup, plan, _ctx)
    local service = I.Service
    local providers = I.Providers
    if not I.authority() or type(canonicalGroup) ~= "table" then
        return nil, "invalid_canonical_caravan"
    end
    if not service or type(service.Create) ~= "function" then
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
    if type(service.ForEach) == "function" then
        service.ForEach(function(tid, rec)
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

    local hasLiveProvider = providers and providers.Get and providers.Get("DTLive") ~= nil and PNC ~= nil
    local providerID = hasLiveProvider and "DTLive" or "DTAbstract"
    local createdID, record = service.Create({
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
    if hasLiveProvider and type(service.BindFaction) == "function" then
        service.BindFaction(createdID, factionID, leaderID, memberIDs)
    elseif type(service.BindActorGroup) == "function" then
        service.BindActorGroup(createdID, factionID, leaderID, memberIDs)
    end
    World.MarkProjectionDirty()
    return createdID, "adopted"
end

return World
