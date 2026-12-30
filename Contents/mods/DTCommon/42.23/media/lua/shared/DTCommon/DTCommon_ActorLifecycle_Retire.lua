-- Trader retirement and lease-release operations for DTCommon.ActorLifecycle.
-- Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
local Adapter = DTCommon.ActorLifecycle or {}
DTCommon.ActorLifecycle = Adapter
local I = Adapter.Internal or {}

local function isPrimaryMatch(record, matchSet)
    if type(record) ~= "table" then return false end
    local ca = type(record.ca) == "table" and record.ca or nil
    local candidates = {
        ca and I.safeRef(ca.actorID),
        I.safeRef(record.l),
        I.safeRef(record.p),
    }
    for index = 1, 3 do
        if candidates[index] and matchSet[candidates[index]] then
            return true
        end
    end
    return false
end

local function scrubMemberList(record, matchSet)
    if type(record) ~= "table" or type(record.m) ~= "table" then
        return 0
    end
    local kept = {}
    local removed = 0
    for index = 1, #record.m do
        local memberID = I.safeRef(record.m[index])
        if memberID and matchSet[memberID] then
            removed = removed + 1
        elseif memberID then
            kept[#kept + 1] = record.m[index]
        end
    end
    if removed > 0 then
        record.m = kept
    end
    return removed
end

local function promoteSurvivingMember(record, matchSet, options)
    if type(record) ~= "table" or type(record.m) ~= "table" then return nil end
    local reg = I.resolveCoreRegistry(options)
    local survivors = {}
    for index = 1, #record.m do
        local memberID = I.safeRef(record.m[index])
        if memberID and not matchSet[memberID] then
            local alive = true
            if reg and type(reg.GetLifecycleState) == "function"
                and reg:GetLifecycleState(memberID) == "RETIRED"
            then
                alive = false
            end
            if alive then survivors[#survivors + 1] = memberID end
        end
    end
    record.m = survivors
    if #survivors == 0 then return nil end

    local successorID = survivors[1]
    record.l = successorID
    record.p = successorID
    record.ca = type(record.ca) == "table" and record.ca or {}
    record.ca.actorID = successorID

    local actor = reg and type(reg.Get) == "function" and reg:Get(successorID) or nil
    if type(actor) == "table" then
        local ident = type(actor.identity) == "table" and actor.identity or nil
        if ident and type(ident.displayName) == "string" and ident.displayName ~= "" then
            record.n = ident.displayName
        end
        local archID = (ident and ident.archetypeID)
            or (type(actor.source) == "table" and actor.source.archetypeID)
            or actor.archetypeID
        if type(archID) == "string" and archID ~= "" then
            record.sp = string.lower(archID)
            record.ca.specialtyID = record.sp
        end
    end
    if type(record.ca.wealth) == "table" and type(record.ca.wealth.wornBags) == "table" then
        while #record.ca.wealth.wornBags > #survivors do
            table.remove(record.ca.wealth.wornBags)
        end
    end
    local poolMod = rawget(DTCommon, "CaravanPool")
    if poolMod and type(poolMod.ClearCache) == "function" then poolMod.ClearCache() end
    return successorID
end

local function markRecordRetired(record, at)
    local policy = I.resolvePolicy()
    if policy and type(policy.SetAvailable) == "function" then
        policy.SetAvailable(record, false, "actor_retired")
    else
        record.ca = type(record.ca) == "table" and record.ca or {}
        record.ca.available = false
        record.ca.availabilityReason = "actor_retired"
    end
    record.s = (DTCommon and DTCommon.STATUS_RETIRED) or "RETIRED"
    record.ca = type(record.ca) == "table" and record.ca or {}
    record.ca.providerState = "released"
    record.ca.lifecycleState = "retired"
    record.ca.journeyID = nil
    record.ca.journeyState = nil
    record.ca.retiredAt = at
end

local function releaseLiveLeaseForRetirement(traderID, record, actorID, reg, at)
    if DTAbstract and DTAbstract.TraderWorldProvider
        and type(DTAbstract.TraderWorldProvider.releaseTrader) == "function"
        and record and traderID
    then
        pcall(DTAbstract.TraderWorldProvider.releaseTrader, traderID, record, at)
    end

    local actor = reg and type(reg.Get) == "function" and reg:Get(actorID) or nil
    local actorsMod = I.resolveActorsModule()
    if actor and type(actor.providerLease) == "table"
        and actor.providerLease.state ~= "released"
        and actorsMod and type(actorsMod.Provider) == "table"
        and type(actorsMod.Provider.Release) == "function"
    then
        local released = actorsMod.Provider.Release(actor, {
            authority = "server",
            owner = actor.providerLease.owner,
            now = at,
            force = true,
        })
        if released and released.providerLease and type(reg.Commit) == "function" then
            reg:Commit(actor.actorId or actorID, {
                providerLease = released.providerLease,
            }, actor.revision)
        end
    end

    if PNC and PNC.Registry and type(PNC.Registry.Get) == "function"
        and type(PNC.Registry.RemoveRecord) == "function"
    then
        local pncRec = PNC.Registry.Get(actorID)
        if type(pncRec) == "table" and type(pncRec.runtime) == "table"
            and pncRec.runtime.dtProviderProjection == true
        then
            PNC.Registry.RemoveRecord(actorID)
        end
    end
    return actor
end

function Adapter.OnActorRetired(actorID, options)
    if not I.isAuthority() then return false, "server_authority_required" end
    options = type(options) == "table" and options or {}
    local targetActorID = I.safeRef(actorID)
    if not targetActorID then return false, "core_actor_required" end

    local at = I.worldAgeHours(options)
    Adapter.ClearDeadWorldKnowledge(targetActorID, options.aliases, options)

    local service = I.resolveService()
    local matchSet = I.buildMatchSet(targetActorID, options.tombstone, options.aliases)
    local targetTrader = I.safeRef(options.traderID)
    local toRemove = {}
    local updated = 0
    local removed = 0
    local scrubbedMembers = 0
    local touched = false

    local promoted = 0
    for _, item in ipairs(I.iterTradersSorted()) do
        local traderID = item.traderID
        local record = item.record
        local matchesPrimary = (targetTrader ~= nil and traderID == targetTrader)
            or (targetTrader == nil and isPrimaryMatch(record, matchSet))

        if matchesPrimary then
            -- If a roaming caravan still has living members, promote the highest-seniority
            -- survivor to lead the caravan instead of dissolving the entire caravan.
            local canPromote = options.forceRetireCaravan ~= true
                and not (record.ca and record.ca.worldRole == "resident")
            local successor = canPromote and promoteSurvivingMember(record, matchSet, options) or nil
            if successor then
                promoted = promoted + 1
                updated = updated + 1
                touched = true
            else
                local hasObligation = Adapter.HasActiveObligations(record, traderID)
                markRecordRetired(record, at)
                if options.removeCommercialRecord == true
                    and not hasObligation
                    and service and type(service.Remove) == "function"
                then
                    toRemove[#toRemove + 1] = traderID
                else
                    updated = updated + 1
                    touched = true
                end
            end
        else
            local scrubbed = scrubMemberList(record, matchSet)
            if scrubbed > 0 then
                if type(record.ca) == "table" and type(record.ca.wealth) == "table"
                    and type(record.ca.wealth.wornBags) == "table"
                then
                    while #record.ca.wealth.wornBags > math.max(1, #(record.m or {})) do
                        table.remove(record.ca.wealth.wornBags)
                    end
                end
                local poolMod = rawget(DTCommon, "CaravanPool")
                if poolMod and type(poolMod.ClearCache) == "function" then poolMod.ClearCache() end
                scrubbedMembers = scrubbedMembers + scrubbed
                touched = true
            end
        end
    end

    for index = 1, #toRemove do
        local ok = service.Remove(toRemove[index])
        if ok then removed = removed + 1 end
    end

    if touched then I.touchAndTransmit() end
    return true, {
        updated = updated,
        removed = removed,
        scrubbedMembers = scrubbedMembers,
        promoted = promoted,
    }
end

function Adapter.RetireTraderActor(traderIDOrActorID, options)
    if not I.isAuthority() then return nil, "server_authority_required" end
    options = type(options) == "table" and options or {}

    local reg = I.resolveCoreRegistry(options)
    if not reg or type(reg.Retire) ~= "function" then
        return nil, "core_registry_unavailable"
    end

    local service = I.resolveService()
    local key = I.safeRef(traderIDOrActorID)
    if not key then return nil, "trader_or_actor_required" end

    local traderID = nil
    local record = nil
    if service and type(service.GetRecord) == "function" then
        record = service.GetRecord(key)
        if record then traderID = key end
    end

    local actorID = I.safeRef(options.actorID)
        or (record and type(record.ca) == "table" and I.safeRef(record.ca.actorID))
        or (record and I.safeRef(record.p or record.l))
        or (not record and key)
        or nil
    if not actorID then return nil, "core_actor_required" end

    if not record then
        local matchSet = I.buildMatchSet(actorID, nil, options.aliases)
        for _, item in ipairs(I.iterTradersSorted()) do
            if isPrimaryMatch(item.record, matchSet) then
                traderID = item.traderID
                record = item.record
                break
            end
        end
    end

    local at = I.worldAgeHours(options)
    local actor = releaseLiveLeaseForRetirement(traderID, record, actorID, reg, at)
    local identity = type(actor) == "table" and type(actor.identity) == "table"
        and actor.identity or nil

    local tombstone, retireErr = reg:Retire(actorID, {
        authority = "server",
        reason = options.reason or "death",
        retiredAt = at,
        graceHours = options.graceHours,
        label = options.label
            or (record and record.n)
            or (identity and identity.displayName),
        owner = options.owner or "DynamicTrading",
        role = options.role
            or (record and record.r)
            or (identity and identity.role),
        aliases = options.aliases,
        allowAlreadyRetired = options.allowAlreadyRetired ~= false,
        expectedLifecycleRevision = options.expectedLifecycleRevision,
        adoptUnissued = options.adoptUnissued,
    })
    if not tombstone then return nil, retireErr or "core_retire_failed" end

    local _, reconcileResult = Adapter.OnActorRetired(actorID, {
        traderID = traderID,
        aliases = tombstone.aliases or options.aliases,
        tombstone = tombstone,
        worldKnowledge = options.worldKnowledge,
        removeCommercialRecord = options.keepCommercialRecord ~= true,
        now = at,
    })
    return tombstone, reconcileResult
end

I.isPrimaryMatch = isPrimaryMatch
I.scrubMemberList = scrubMemberList
return Adapter
