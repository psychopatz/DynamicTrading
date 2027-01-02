if DTLive and DTLive.Enabled == false then return end
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"

-- Settlement trade binding.
--
-- Project Hoomans owns settlement staffing: a settler/refugee settlement is
-- generated with one member holding the `trader` role (see
-- PNC.CommunityDirector, and PNC.SettlementTraderStaffing for pre-existing
-- worlds). DynamicTrading never creates settlement NPCs and never assigns their
-- roles; it only binds a trader record to whichever member Project Hoomans made
-- the trader, so the existing trade UI, conversation gate and stock contract
-- work unchanged.

DTLive = DTLive or {}
DTLive.Settlement = DTLive.Settlement or {}

local Settlement = DTLive.Settlement
local Service = DTCommon and DTCommon.TraderService
local TraderWorld = DTCommon and DTCommon.TraderWorld
    or require "DTCommon/DTCommon_TraderWorld"

local TRADER_ROLE = "trader"
local TRADER_ID_PREFIX = "dt_"
local SETTLEMENT_BINDING_PREFIX = "settlement_"
local MAX_BOUND_MEMBERS = 24
-- Bounded work for the periodic pass. A world with many settlements is bound
-- across several passes instead of in one long server tick.
local MAX_BINDINGS_PER_PASS = 16
-- Low-frequency sweep so a settlement generated mid-session becomes tradeable
-- without a restart. The pass is one registry scan and exits early when every
-- eligible faction is already bound.
local SWEEP_INTERVAL_HOURS = 0.5

local nextSweepAt

local function log(level, message)
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function authority()
    return DTCommon and DTCommon.Storage
        and type(DTCommon.Storage.IsAuthority) == "function"
        and DTCommon.Storage.IsAuthority() == true
end

local function worldAge()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gameTime:getWorldAgeHours()) or 0)
    end
    return 0
end

-- The settlement trader as Project Hoomans staffed it. Prefer Project Hoomans'
-- own query; fall back to reading affiliation roles so the bridge still works
-- against a world whose staffing service is older or absent.
local function traderMember(factionID)
    local staffing = PNC and PNC.SettlementTraderStaffing or nil
    local factions = PNC and PNC.Factions or nil
    local members
    local index
    local affiliation
    local npcID
    if staffing and type(staffing.TraderMember) == "function" then
        npcID = staffing.TraderMember(factionID)
        npcID = npcID and tostring(npcID) or ""
        if npcID ~= "" then return npcID end
    end
    if not factions or type(factions.GetMembers) ~= "function" then
        return nil
    end
    members = factions.GetMembers(factionID)
    for index = 1, #(type(members) == "table" and members or {}) do
        affiliation = members[index].affiliation
        if affiliation and tostring(affiliation.role or "") == TRADER_ROLE then
            return tostring(members[index].npcID)
        end
    end
    return nil
end

local function isPlayerFaction(faction)
    if type(faction) ~= "table" then return false end
    if faction.ownerPlayerKey ~= nil and tostring(faction.ownerPlayerKey) ~= "" then
        return true
    end
    if type(faction.tags) == "table" and faction.tags.playerFaction == true then
        return true
    end
    if type(faction.playerMemberKeys) == "table" then
        for _, present in pairs(faction.playerMemberKeys) do
            if present == true then return true end
        end
    end
    local verifier = PNC and PNC.Identity and PNC.Identity.Verifier or nil
    if verifier and type(verifier.IsPlayerFaction) == "function" then
        if verifier.IsPlayerFaction(faction) == true then return true end
    end
    return false
end

local function isColonistNPC(npcID)
    local registry = PNC and PNC.Registry or nil
    local rec = registry and type(registry.Get) == "function"
        and registry.Get(npcID) or nil
    if type(rec) ~= "table" then return false end
    if rec.recruited == true or rec.colonyOwned == true then return true end
    local verifier = PNC and PNC.Identity and PNC.Identity.Verifier or nil
    if verifier and type(verifier.IsColonyOwnedNPC) == "function" then
        return verifier.IsColonyOwnedNPC(rec) == true
    end
    return false
end

local function cleanupPlayerFactionBinding(factionID)
    local traderID = Settlement.TraderIDFor(factionID)
    local existing = traderID and Service and Service.GetRecord
        and Service.GetRecord(traderID) or nil
    if existing and type(Service.Remove) == "function" then
        Service.Remove(traderID)
        log("INFO", "settlement_trader_unbound_player_faction faction="
            .. tostring(factionID) .. " trader=" .. tostring(traderID))
    end
    local factions = PNC and PNC.Factions or nil
    if factions and type(factions.GetMembers) == "function"
        and type(factions.SetNPCRole) == "function"
    then
        local members = factions.GetMembers(factionID)
        for index = 1, #(type(members) == "table" and members or {}) do
            local member = members[index]
            local affiliation = member and member.affiliation or nil
            if affiliation and tostring(affiliation.role or "") == TRADER_ROLE then
                factions.SetNPCRole(tostring(member.npcID), "civilian")
            end
        end
    end
end

local function boundMemberIDs(factionID)
    local factions = PNC and PNC.Factions or nil
    local members
    local output = {}
    local index
    if not factions or type(factions.GetMembers) ~= "function" then
        return output
    end
    members = factions.GetMembers(factionID)
    for index = 1, #(type(members) == "table" and members or {}) do
        if #output >= MAX_BOUND_MEMBERS then break end
        local id = tostring(members[index].npcID)
        if not isColonistNPC(id) then
            output[#output + 1] = id
        end
    end
    return output
end

local function isMobileGroup(faction)
    local factions = PNC and PNC.Factions or nil
    if type(factions) == "table"
        and type(factions.IsMobileGroup) == "function"
    then
        return factions.IsMobileGroup(faction) == true
    end
    return type(faction.tags) == "table"
        and faction.tags.mobileGroup == true
end

-- Project Hoomans owns the settlement identity. Resolve the active community
-- through its public faction index rather than inventing a DT settlement key
-- from the faction id. The query is already bounded and sorted by Hoomans.
local function activeCommunityForFaction(factionID)
    local communities = PNC and PNC.Communities or nil
    local values
    if not communities or type(communities.GetForFaction) ~= "function" then
        return nil, "settlement_identity_unavailable"
    end
    values = communities.GetForFaction(factionID)
    for index = 1, #(type(values) == "table" and values or {}) do
        local community = values[index]
        if type(community) == "table"
            and community.status == "active"
            and tostring(community.factionID or "") == tostring(factionID)
            and tostring(community.id or "") ~= ""
        then
            return community
        end
    end
    return nil, "settlement_not_found"
end

-- Provisioning is deliberately separate from a commercial visit. This path
-- runs when Hoomans has staffed a resident trader, so a first quote has a
-- local market context even if no mobile trader has ever arrived.
local function ensureResidentMarket(factionID)
    local communities = PNC and PNC.Communities or nil
    local provision = Settlement.ProvisionMarket
    local community
    local reason
    local market
    -- Older bridge-only harnesses may load this binding module without the
    -- Hoomans community service or the settlement market adapter. Production
    -- Hoomans loads both; retain the binding-only compatibility surface when
    -- those optional services are absent.
    if not communities or type(communities.GetForFaction) ~= "function"
        or type(Service.SetHomeSettlement) ~= "function"
        or type(provision) ~= "function"
    then
        return true, "context_service_unavailable", nil
    end
    community, reason = activeCommunityForFaction(factionID)
    if not community then return false, reason, nil end
    market, reason = provision(community)
    if not market then
        return false, reason or "market_provision_failed", nil
    end
    return true, "market_provisioned", community
end

local function adoptResidentWorld(traderID, community)
    if not community or not TraderWorld
        or type(TraderWorld.AdoptTrader) ~= "function"
    then
        return true, "world_service_unavailable"
    end
    local adopted, reason = TraderWorld.AdoptTrader(traderID, {
        worldRole = "resident",
        provider = "DTLive",
        lifecycleState = "idle",
        homeSettlementID = community.id,
        currentSettlementID = community.id,
    })
    if not adopted then return false, reason or "world_adoption_failed" end
    return true, "world_adopted"
end

local function bindResidentContext(traderID, community)
    if not community or type(Service.SetHomeSettlement) ~= "function" then
        return true, "context_service_unavailable"
    end
    local bound, reason = Service.SetHomeSettlement(traderID, community.id)
    if not bound then return false, reason or "home_context_failed" end
    return true, "home_context_bound"
end

Settlement.TRADER_ROLE = TRADER_ROLE
Settlement.SWEEP_INTERVAL_HOURS = SWEEP_INTERVAL_HOURS
Settlement.MAX_BINDINGS_PER_PASS = MAX_BINDINGS_PER_PASS

function Settlement.TraderIDFor(factionID)
    if factionID == nil or tostring(factionID) == "" then return nil end
    return TRADER_ID_PREFIX .. tostring(factionID)
end

-- Stable name used by the settlement-visit and excursion bridges. Keep the
-- shorter historical helper as the implementation so existing callers remain
-- compatible.
Settlement.TraderIDForFaction = Settlement.TraderIDFor

Settlement.ActiveCommunityForFaction = activeCommunityForFaction

-- Bind a trader record to an existing settlement faction. Returns
-- ok, reason where reason is one of:
--   "bound", "rebound", "already_bound", "settlement_has_no_trader",
--   "mobile_group" (the caravan path owns it), "faction_not_found",
--   "faction_not_active", "not_authority", "trader_service_unavailable",
--   "trader_record_failed", "binding_failed".
function Settlement.EnsureTraderForFaction(factionID)
    local factions = PNC and PNC.Factions or nil
    local faction
    local npcID
    local traderID
    local record
    local members
    local bound
    local reason
    local existing
    if not authority() then return false, "not_authority" end
    if not Service or type(Service.Create) ~= "function"
        or type(Service.BindFaction) ~= "function"
    then
        return false, "trader_service_unavailable"
    end
    if not factions or type(factions.Get) ~= "function" then
        return false, "faction_service_unavailable"
    end
    if factionID == nil or tostring(factionID) == "" then
        return false, "faction_not_found"
    end
    faction = factions.Get(factionID)
    if type(faction) ~= "table" then return false, "faction_not_found" end
    if faction.status ~= "active" then return false, "faction_not_active" end
    if isPlayerFaction(faction) then
        cleanupPlayerFactionBinding(factionID)
        return false, "player_faction"
    end
    if isMobileGroup(faction) then return false, "mobile_group" end
    npcID = traderMember(factionID)
    if not npcID then return false, "settlement_has_no_trader" end
    traderID = Settlement.TraderIDFor(factionID)
    existing = Service.GetRecord and Service.GetRecord(traderID) or nil
    local contextOK, contextReason, residentCommunity =
        ensureResidentMarket(factionID)
    if not contextOK then return false, contextReason end
    if existing and tostring(existing.p or existing.l or "") == npcID then
        if (not existing.ca or not existing.ca.actorID or existing.ca.actorID == "")
            and type(Service.BindActor) == "function"
        then
            Service.BindActor(traderID, npcID)
        end
        local boundContext, boundReason = bindResidentContext(
            traderID, residentCommunity)
        if not boundContext then return false, boundReason end
        local adopted, adoptReason = adoptResidentWorld(
            traderID, residentCommunity)
        if not adopted then return false, adoptReason end
        return true, "already_bound", existing
    end
    local npcRec = PNC and PNC.Registry and type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(npcID) or nil
    local actorArchetype = npcRec and npcRec.archetypeID or nil
    local dtArch = DTCommon and rawget(DTCommon, "TraderArchetypes") or nil
    if actorArchetype and (not dtArch or not dtArch.Get(actorArchetype)) then
        actorArchetype = nil
    end
    local settlementProfileID = "default"
    local mSvc = DTCommon and DTCommon.SettlementMarket or nil
    local market = residentCommunity and residentCommunity.id and mSvc
        and type(mSvc.Get) == "function" and mSvc.Get(residentCommunity.id) or nil
    if type(market) == "table" and market.profileID then
        settlementProfileID = tostring(market.profileID)
    elseif residentCommunity and (residentCommunity.profileID or residentCommunity.archetypeID) then
        settlementProfileID = tostring(residentCommunity.profileID or residentCommunity.archetypeID)
    end
    -- Poor/camped settlements start scrappy (scavenger/barter stall) unless
    -- Hoomans already assigned a specialist archetype to the resident trader.
    if not actorArchetype and mSvc and type(mSvc.ResolveMaturity) == "function" then
        local maturity = mSvc.ResolveMaturity(market, residentCommunity)
        if maturity and maturity.id == "camp" then
            actorArchetype = "scavenger"
        end
    end
    record, reason = Service.Create({
        traderID = traderID,
        actorID = npcID,
        provider = "DTLive",
        providerState = "materialized",
        worldManaged = true,
        worldRole = "resident",
        settlementProfileID = settlementProfileID,
        archetype = actorArchetype,
        -- The DT record's binding label: a settlement rather than a caravan.
        caravanID = SETTLEMENT_BINDING_PREFIX .. tostring(factionID),
        -- A settlement trader is met in person. The radio shortcut stays a
        -- caravan feature.
        abstractAccessEnabled = false,
    })
    if not record then return false, reason or "trader_record_failed" end
    members = boundMemberIDs(factionID)
    bound, reason = Service.BindFaction(traderID, factionID, npcID, members)
    if not bound then return false, reason or "binding_failed" end
    local boundContext, boundReason = bindResidentContext(
        traderID, residentCommunity)
    if not boundContext then return false, boundReason end
    local adopted, adoptReason = adoptResidentWorld(
        traderID, residentCommunity)
    if not adopted then return false, adoptReason end
    return true, existing and "rebound" or "bound",
        Service.GetRecord and Service.GetRecord(traderID) or record
end

-- Bounded sweep over the persistent faction registry. Skips mobile groups,
-- inactive factions and settlements Project Hoomans did not staff with a trader.
function Settlement.EnsureBindings()
    local factions = PNC and PNC.Factions or nil
    local summary = {
        scanned = 0,
        bound = 0,
        alreadyBound = 0,
        withoutTrader = 0,
        skipped = 0,
        failed = 0,
        truncated = false,
    }
    local list
    local index
    local ok
    local reason
    local factionID
    if not authority() then
        summary.reason = "not_authority"
        return summary
    end
    if not factions or type(factions.List) ~= "function" then
        summary.reason = "faction_service_unavailable"
        return summary
    end
    list = factions.List()
    for index = 1, #(type(list) == "table" and list or {}) do
        factionID = list[index].id
        summary.scanned = summary.scanned + 1
        if summary.bound >= MAX_BINDINGS_PER_PASS then
            summary.truncated = true
        else
            ok, reason = Settlement.EnsureTraderForFaction(factionID)
            if ok and reason == "already_bound" then
                summary.alreadyBound = summary.alreadyBound + 1
            elseif ok then
                summary.bound = summary.bound + 1
                log("INFO", "settlement_trader_bound faction="
                    .. tostring(factionID))
            elseif reason == "settlement_has_no_trader" then
                summary.withoutTrader = summary.withoutTrader + 1
            elseif reason == "mobile_group"
                or reason == "player_faction"
                or reason == "faction_not_active"
                or reason == "faction_not_found"
            then
                summary.skipped = summary.skipped + 1
            else
                summary.failed = summary.failed + 1
                log("WARN", "settlement_trader_bind_failed faction="
                    .. tostring(factionID)
                    .. " reason=" .. tostring(reason))
            end
        end
    end
    if summary.bound > 0 or summary.failed > 0 or summary.truncated then
        log("INFO", "settlement_trader_sweep scanned="
            .. tostring(summary.scanned)
            .. " bound=" .. tostring(summary.bound)
            .. " alreadyBound=" .. tostring(summary.alreadyBound)
            .. " withoutTrader=" .. tostring(summary.withoutTrader)
            .. " skipped=" .. tostring(summary.skipped)
            .. " failed=" .. tostring(summary.failed)
            .. " truncated=" .. tostring(summary.truncated))
    end
    return summary
end

-- Bindings must reach the client before it can offer the trade option, so the
-- sweep runs at world start and then on a slow clock for settlements generated
-- during the session.
local function onTick()
    local at = worldAge()
    if nextSweepAt and at < nextSweepAt then return end
    nextSweepAt = at + SWEEP_INTERVAL_HOURS
    Settlement.EnsureBindings()
end

local function onSettlementTraderReady()
    nextSweepAt = worldAge() + SWEEP_INTERVAL_HOURS
    Settlement.EnsureBindings()
end

if not Settlement.StartHookRegistered then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function" then
        Settlement.StartHookRegistered = true
        readiness.OnSimulationReady("dtlive.settlement_trader", onSettlementTraderReady, 77)
    elseif Events and Events.OnGameStart
        and type(Events.OnGameStart.Add) == "function"
    then
        Settlement.StartHookRegistered = true
        Events.OnGameStart.Add(onSettlementTraderReady)
    end
end

if not Settlement.TickHookRegistered then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        Settlement.TickHookRegistered = true
        tickBus.Subscribe("dtlive.settlement_trader", onTick, { priority = 160 })
    end
end

return Settlement
