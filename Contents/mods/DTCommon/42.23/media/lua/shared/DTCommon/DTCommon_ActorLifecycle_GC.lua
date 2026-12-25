-- Mark-and-sweep GC reference provider callbacks for DTCommon.ActorLifecycle.
-- Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
local Adapter = DTCommon.ActorLifecycle or {}
DTCommon.ActorLifecycle = Adapter
local I = Adapter.Internal or {}

local function collectStrongRefs(_, emit)
    local seen = {}
    local function emitUnique(ref, reason, detail)
        if not I.safeRef(ref) or seen[ref] then return end
        seen[ref] = true
        emit(ref, reason, detail)
    end

    for _, item in ipairs(I.iterTradersSorted()) do
        local hasActive, refs = Adapter.HasActiveObligations(
            item.record, item.traderID
        )
        if hasActive then
            for index = 1, #refs do
                emitUnique(refs[index], "dt_active_obligation", {
                    traderID = item.traderID,
                })
            end
        end
    end

    local storage = I.resolveStorage()
    local data = storage and type(storage.GetData) == "function"
        and storage.GetData() or nil
    if type(data) == "table" then
        for bucketIdx = 1, #I.OBLIGATION_BUCKETS do
            local bucket = data[I.OBLIGATION_BUCKETS[bucketIdx]]
            if type(bucket) == "table" then
                for _, key in ipairs(I.sortedKeys(bucket)) do
                    local entry = bucket[key]
                    if I.isEntryActive(entry) then
                        local refs = {}
                        local localSeen = {}
                        I.collectEntryRefs(entry, localSeen, refs)
                        for index = 1, #refs do
                            emitUnique(refs[index], "dt_active_obligation", {
                                bucket = I.OBLIGATION_BUCKETS[bucketIdx],
                            })
                        end
                    end
                end
            end
        end
    end

    return true
end

local function collectWeakRefs(ctx, emit)
    local reg = ctx and ctx.registry or nil
    local function isRetired(id)
        if not I.safeRef(id) then return false end
        if reg and type(reg.GetLifecycleState) == "function" then
            return reg:GetLifecycleState(id) == "RETIRED"
        end
        return false
    end

    for _, item in ipairs(I.iterTradersSorted()) do
        local record = item.record
        local ca = type(record.ca) == "table" and record.ca or {}
        local primaryID = I.safeRef(ca.actorID or record.l or record.p)
        if primaryID and (isRetired(primaryID) or ca.availabilityReason == "actor_retired") then
            emit(primaryID, "dt_retired_trader_record", {
                traderID = item.traderID,
            })
        end
        for index = 1, #(record.m or {}) do
            local memberID = I.safeRef(record.m[index])
            if memberID and isRetired(memberID) then
                emit(memberID, "dt_retired_member_ref", {
                    traderID = item.traderID,
                })
            end
        end
    end

    return true
end

local function isOwnedActive(ref, ctx)
    local reg = ctx and ctx.registry or nil
    local tombstone = reg and type(reg.tombstones) == "table"
        and reg.tombstones[ref] or nil
    local matchSet = I.buildMatchSet(ref, tombstone)

    for _, item in ipairs(I.iterTradersSorted()) do
        local record = item.record
        if I.isPrimaryMatch(record, matchSet) then
            local ca = type(record.ca) == "table" and record.ca or nil
            if ca and ca.available ~= false
                and ca.availabilityReason ~= "actor_retired"
                and (ca.providerState == "materialized" or ca.lifecycleState == "traveling")
            then
                return true, "dt_active_trader_lease"
            end
        end
    end

    return false
end

local function onBeforePurge(ref, ctx)
    local tombstone = ctx and ctx.tombstone or nil
    local matchSet = I.buildMatchSet(ref, tombstone)
    local compacted = Adapter.ClearDeadWorldKnowledge(
        ref,
        tombstone and tombstone.aliases or nil,
        ctx
    )

    local service = I.resolveService()
    local toRemove = {}
    local touched = false

    for _, item in ipairs(I.iterTradersSorted()) do
        local traderID = item.traderID
        local record = item.record
        if I.isPrimaryMatch(record, matchSet) then
            if not Adapter.HasActiveObligations(record, traderID)
                and service and type(service.Remove) == "function"
            then
                toRemove[#toRemove + 1] = traderID
            end
        else
            local scrubbed = I.scrubMemberList(record, matchSet)
            if scrubbed > 0 then
                compacted = compacted + scrubbed
                touched = true
            end
        end
    end

    for index = 1, #toRemove do
        if service.Remove(toRemove[index]) then
            compacted = compacted + 1
        end
    end

    if touched then I.touchAndTransmit() end
    return true, compacted
end

function Adapter.RegisterGCProvider(gc)
    if not I.isAuthority() then return false, "server_authority_required" end
    local targetGC = gc or (PsychopatzCore and PsychopatzCore.Actors and PsychopatzCore.Actors.GC)
    if not targetGC or type(targetGC.RegisterReferenceProvider) ~= "function" then
        return false, "core_gc_unavailable"
    end
    return targetGC.RegisterReferenceProvider(Adapter.PROVIDER_ID, {
        owner = "DynamicTrading",
        maxRefs = 2048,
        CollectStrongRefs = collectStrongRefs,
        CollectWeakRefs = collectWeakRefs,
        IsOwnedActive = isOwnedActive,
        OnBeforePurge = onBeforePurge,
    })
end

return Adapter
