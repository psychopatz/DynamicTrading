if DTLive and DTLive.Enabled == false then return end
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

-- Thin Project Hoomans bridge delegating all commercial destination scoring
-- to the shared DTCommon.CommercialRouting engine so DTAbstract and DTLive
-- run the exact same town-to-town/settlement lifecycle logic.

DTLive = DTLive or {}
DTLive.CommercialMobility = DTLive.CommercialMobility or {}

local Mobility = DTLive.CommercialMobility
local CommercialRouting = (DTCommon and DTCommon.CommercialRouting)
    or require "DTCommon/DTCommon_CommercialRouting"
local MAX_CARAVAN_MIGRATIONS = 8

function Mobility.OpportunityScore(faction, target, context)
    return CommercialRouting.OpportunityScore(faction, target, context)
end

function Mobility.Register()
    local service = PNC and PNC.CommercialMobilityService or nil
    if not service or type(service.RegisterOpportunityScorer) ~= "function" then
        return false, "commercial_mobility_service_unavailable"
    end
    if Mobility.Registered then return true, "already_registered" end
    local ok, registered, reason = pcall(
        service.RegisterOpportunityScorer,
        "dynamic_trading",
        Mobility.OpportunityScore
    )
    if not ok then return false, registered end
    Mobility.Registered = registered == true
        and (reason == "scorer_registered" or reason == "scorer_replaced")
    if not Mobility.Registered then
        return false, reason or "scorer_registration_failed"
    end
    return Mobility.Registered, reason
end

function Mobility.MigrateExistingCaravans()
    local factions = PNC and PNC.Factions or nil
    local registry = factions and factions.Registry and factions.Registry.byID or nil
    local migrated = 0
    if not registry or not factions or type(factions.UpdateMobileGroup) ~= "function" then
        return 0
    end
    for _, faction in pairs(registry) do
        if migrated >= MAX_CARAVAN_MIGRATIONS then break end
        if type(faction) == "table"
            and faction.status == "active"
            and faction.tags and faction.tags.dynamicTrading == true
            and faction.mobile and faction.mobile.active == true
            and tostring(faction.mobile.mobilityIntent or "") ~= "dynamic_trading_managed"
        then
            local ok, updated = pcall(
                factions.UpdateMobileGroup,
                faction.id,
                { mobilityIntent = "dynamic_trading_managed" },
                "dynamic_trading_managed_mobility_migration"
            )
            if ok and updated ~= false then migrated = migrated + 1 end
        end
    end
    return migrated
end

Mobility.Register()

local function onCommercialMobilityReady()
    Mobility.Register()
    Mobility.MigrateExistingCaravans()
end

if not Mobility.StartHookRegistered then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function" then
        Mobility.StartHookRegistered = true
        readiness.OnSimulationReady("dtlive.commercial_mobility", onCommercialMobilityReady, 75)
    elseif Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Mobility.StartHookRegistered = true
        Events.OnGameStart.Add(onCommercialMobilityReady)
    end
end

return Mobility
