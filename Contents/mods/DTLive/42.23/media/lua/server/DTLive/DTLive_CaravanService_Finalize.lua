if DTLive and DTLive.Enabled == false then return end
-- Caravan member role configuration, finalization, and transaction runner
-- for DTLive. Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not (PsychopatzCore.RuntimeRole.HasServerAuthority
        and PsychopatzCore.RuntimeRole.HasServerAuthority()
        or PsychopatzCore.RuntimeRole.AllowsServerCode
        and PsychopatzCore.RuntimeRole.AllowsServerCode())
then return end
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"

local TraderGeneration = require "DTCommon/DTCommon_TraderGeneration"
local Spec = require "DTLive/DTLive_CaravanService_Spec"

local Finalize = {}

local function log(level, message)
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function safeCall(boundaryId, fn, ...)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.safeBoundary) == "function" then
        return util.safeBoundary(boundaryId, fn, ...)
    end
    return pcall(fn, ...)
end

local function affiliationRole(npcID)
    local factions = PH and PH.Factions or nil
    if not factions or type(factions.GetNPCAffiliation) ~= "function" then
        return nil
    end
    local affiliation = factions.GetNPCAffiliation(npcID)
    return affiliation and tostring(affiliation.role or "") or nil
end

local function merchantFor(npcIDs)
    local leaderID
    for index = 1, #npcIDs do
        local role = affiliationRole(npcIDs[index])
        if role == Spec.MERCHANT_ROLE then return npcIDs[index] end
        if role == Spec.LEADER_ROLE and not leaderID then
            leaderID = npcIDs[index]
        end
    end
    return leaderID or npcIDs[1]
end

local function configureMembers(factionID, npcIDs)
    local merchantID = merchantFor(npcIDs)
    if not merchantID then return nil, "merchant_missing" end

    if PH and PH.Factions and PH.Factions.SetNPCRole then
        local ok, reason = PH.Factions.SetNPCRole(merchantID, Spec.MERCHANT_ROLE)
        if not ok and reason ~= "unchanged" then
            return nil, reason or "merchant_role_failed"
        end
        for index = 1, #npcIDs do
            local npcID = npcIDs[index]
            if tostring(npcID) ~= tostring(merchantID) then
                ok, reason = PH.Factions.SetNPCRole(npcID, Spec.GUARD_ROLE)
                if not ok and reason ~= "unchanged" then
                    return nil, reason or "guard_role_failed"
                end
            end
        end
    end
    return merchantID
end

function Finalize.Finish(pendingSpawns, state, ok, status, caravan)
    if state.finished then return end
    state.finished = true
    state.result = caravan
    state.resultStatus = status
    pendingSpawns[state.requestID] = nil
    if type(state.onComplete) == "function" then
        local callbackOK, callbackReason = safeCall(
            "DTLive.Caravan.OnComplete",
            state.onComplete,
            ok,
            status,
            caravan
        )
        if not callbackOK then
            log("WARN", "spawn_callback_failed request="
                .. tostring(state.requestID) .. " reason=" .. tostring(callbackReason))
        end
    end
end

local function cleanupCanonical(generated)
    if generated and generated.canonicalCreatedActorIDs then
        TraderGeneration.RemoveCanonicalGroup({
            groupID = generated.groupID,
            createdActorIDs = generated.canonicalCreatedActorIDs,
        })
    end
end

function Finalize.Commit(pendingSpawns, state, generated)
    local Service = DTCommon and DTCommon.TraderService
    local npcIDs = {}
    local createdCount = tonumber(generated and generated.createdCount) or 0
    for index = 1, #(generated and generated.npcIDs or {}) do
        npcIDs[#npcIDs + 1] = tostring(generated.npcIDs[index])
    end

    local wanted = tonumber(state.memberCount) or Spec.MEMBER_COUNT_DEFAULT
    if #npcIDs < wanted or createdCount < wanted then
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, "caravan_group_incomplete")
        Finalize.Finish(pendingSpawns, state, false, "caravan_group_incomplete")
        return false, "caravan_group_incomplete"
    end

    local merchantID, reason = configureMembers(state.faction.id, npcIDs)
    if not merchantID then
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, reason or "role_setup_failed")
        Finalize.Finish(pendingSpawns, state, false, reason or "role_setup_failed")
        return false, reason or "role_setup_failed"
    end

    local requireLiveBody = tostring(state.presenceMode or "live") == "live"
        and state.worldManaged ~= true
    local merchant = requireLiveBody and Spec.PhysicalNPC(merchantID) or Spec.LiveNPC(merchantID)
    if not merchant then
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, "merchant_not_live")
        Finalize.Finish(pendingSpawns, state, false, "merchant_not_live")
        return false, "merchant_not_live"
    end

    local faction = PH.Factions.Get(state.faction.id) or state.faction
    local traderID = state.traderID
    if not traderID then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local gen = sw and sw.Generation or nil
        if not gen then
            local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/Generation/PC_SurvivorWorldGenerationCore")
            if loaded then gen = loaded end
        end
        if gen and type(gen.EntityID) == "function" then
            traderID = gen.EntityID("trader", faction.id, "dt", 1, faction.name or "trader")
        else
            traderID = "tr_gen_" .. tostring(faction.id)
        end
    end
    if not Service or type(Service.Create) ~= "function"
        or type(Service.BindFaction) ~= "function"
    then
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, "trader_service_unavailable")
        Finalize.Finish(pendingSpawns, state, false, "trader_service_unavailable")
        return false, "trader_service_unavailable"
    end

    local originProfileID = state.settlementProfileID
    if not originProfileID and state.settlementID then
        local mSvc = DTCommon and rawget(DTCommon, "SettlementMarket") or nil
        local m = mSvc and type(mSvc.Get) == "function" and mSvc.Get(state.settlementID) or nil
        if m and m.profileID then originProfileID = m.profileID end
    end
    local merchantDisplayName = (type(merchant) == "table"
        and ((type(merchant.identity) == "table" and merchant.identity.displayName)
            or merchant.displayName or merchant.name))
        or nil
    if merchantDisplayName == nil or tostring(merchantDisplayName) == "" then
        local caravanMod = DTLive and DTLive.Caravan or nil
        if caravanMod and type(caravanMod.ResolveNPCName) == "function" then
            merchantDisplayName = caravanMod.ResolveNPCName(merchantID)
        end
    end
    local record
    traderID, record = Service.Create({
        traderID = traderID,
        displayName = merchantDisplayName,
        caravanID = "caravan_" .. tostring(faction.id),
        abstractAccessEnabled = true,
        actorID = merchantID,
        provider = "DTLive",
        providerState = tostring(state.presenceMode or "abstract") == "live"
            and "materialized" or "abstract",
        worldManaged = state.worldManaged == true,
        worldRole = state.worldManaged == true and "roaming" or nil,
        settlementProfileID = originProfileID or "default",
        archetype = (generated and generated.archetype) or state.archetype,
        lifecycleState = "idle",
    })
    if not traderID or not record then
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, "trader_record_failed")
        Finalize.Finish(pendingSpawns, state, false, "trader_record_failed")
        return false, "trader_record_failed"
    end

    local bound
    bound, reason = Service.BindFaction(traderID, faction.id, merchantID, npcIDs)
    if not bound then
        if type(Service.Remove) == "function" then Service.Remove(traderID) end
        cleanupCanonical(generated)
        Spec.CleanupFaction(state.faction.id, npcIDs, state.at, reason or "trader_binding_failed")
        Finalize.Finish(pendingSpawns, state, false, reason or "trader_binding_failed")
        return false, reason or "trader_binding_failed"
    end

    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local coreRegistry = actors and actors.DefaultRegistry or nil
    local coreActor = coreRegistry and type(coreRegistry.Get) == "function"
        and coreRegistry:Get(merchantID) or nil
    if coreActor and coreActor.providerLease
        and tostring(coreActor.providerLease.state or "") ~= "released"
        and type(Service.SetProviderLease) == "function"
    then
        safeCall("DTLive.Caravan.SetProviderLease", Service.SetProviderLease, traderID, coreActor.providerLease)
    end

    local caravan = {
        traderID = traderID,
        factionID = faction.id,
        leaderNPCID = merchantID,
        actorID = merchantID,
        leader = merchant,
        memberIDs = npcIDs,
        mobile = generated.mobile,
    }
    log("INFO", "caravan_ready request=" .. tostring(state.requestID)
        .. " trader=" .. tostring(traderID)
        .. " faction=" .. tostring(faction.id)
        .. " members=" .. tostring(#npcIDs))
    Finalize.Finish(pendingSpawns, state, true, "spawned", caravan)
    return true, "spawned"
end

function Finalize.ProcessState(pendingSpawns, state, diagnosticsFn)
    local Service = DTCommon and DTCommon.TraderService
    if type(state) ~= "table" then return false, "spawn_state_missing" end
    if state.finished then return false, "spawn_already_finished" end
    if state.processing then return false, "spawn_already_processing" end
    state.processing = true

    if diagnosticsFn then diagnosticsFn("processing", state.requestID, state) end
    log("INFO", "caravan_processing request=" .. tostring(state.requestID)
        .. " faction=" .. tostring(state.faction and state.faction.id))
    local callOK, ok, reason, generated = safeCall(
        "DTLive.Caravan.GenerateForFaction",
        TraderGeneration.GenerateForFaction,
        {
            provider = "DTLive",
            presenceMode = state.presenceMode or "live",
            factionID = state.faction.id,
            nativeSpec = Spec.BuildNativeSpec(state),
        }
    )
    if not callOK then
        log("WARN", "native_generation_exception request=" .. tostring(state.requestID)
            .. " reason=" .. tostring(ok))
        Spec.CleanupFaction(state.faction.id, {}, state.at, "native_generation_exception")
        Finalize.Finish(pendingSpawns, state, false, "native_generation_exception")
        return false, "native_generation_exception"
    end
    if not ok then
        log("WARN", "native_generation_failed request=" .. tostring(state.requestID)
            .. " reason=" .. tostring(reason))
        Spec.CleanupFaction(state.faction.id, {}, state.at, reason or "native_generation_failed")
        Finalize.Finish(pendingSpawns, state, false, reason or "native_generation_failed")
        return false, reason or "native_generation_failed"
    end

    local finalizeOK, finalized, finalizeReason = safeCall(
        "DTLive.Caravan.Commit",
        Finalize.Commit,
        pendingSpawns,
        state,
        generated
    )
    if not finalizeOK then
        log("WARN", "native_finalize_exception request=" .. tostring(state.requestID)
            .. " reason=" .. tostring(finalizeReason))
        if Service and type(Service.Remove) == "function" then
            Service.Remove("dt_" .. tostring(state.faction.id))
        end
        cleanupCanonical(generated)
        Spec.CleanupFaction(
            state.faction.id,
            generated and generated.npcIDs or {},
            state.at,
            "native_finalize_exception"
        )
        Finalize.Finish(pendingSpawns, state, false, "native_finalize_exception")
        return false, "native_finalize_exception"
    end
    if finalized ~= true then
        if diagnosticsFn then diagnosticsFn("processed", state.requestID, state) end
        return false, finalizeReason or "caravan_finalize_failed"
    end
    if diagnosticsFn then diagnosticsFn("processed", state.requestID, state) end
    return true, finalizeReason or "processed"
end

return Finalize
