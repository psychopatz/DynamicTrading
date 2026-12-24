-- Domain test suite: DynamicTrading Core plug-in registration (PopulationRegistry,
-- DestinationDirector, TradeRegistry), anti-freeze abstract caravan pacing,
-- guard referral placeholder sanitization (no "Caravan" leak), and guard choice decoupling.

local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("traders_roster.caravan_pacing_referral_and_plugin", function()
    T.test("caravan_entry_plugs_into_core_population_and_destination_director", function()
        T.addPackagePaths()
        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        require "DTCommon/Definitions/Population/CaravanEntry"

        local entry = SurvivorWorld.PopulationRegistry.Get("dt.caravan")
        T.truthy(entry, "dt.caravan registered in Core PopulationRegistry")
        T.equal(entry.factionType, "DT.trader", "caravan uses canonical DT.trader factionType")
        T.equal(entry.startPresence, "abstract", "caravans start abstract to prevent Frame-0 freeze")
        T.truthy(entry.minPlayerDistance >= 250, "caravans enforce >= 250 tile anti-pop-in distance")
        T.equal(entry.allowPassiveScavenge, false, "caravans do not passively scavenge neighborhoods")
        T.equal(SurvivorWorld.PopulationRegistry.AllowsPassiveScavenge("DT.trader"), false,
            "AllowsPassiveScavenge returns false for DT.trader")

        local scorer = SurvivorWorld.DestinationDirector.scorers["dt.commercial_opportunity"]
        T.truthy(scorer and type(scorer.score) == "function",
            "dt.commercial_opportunity registered in Core DestinationDirector")
    end)

    T.test("guard_referral_sanitizes_caravan_placeholder_and_uses_real_name", function()
        T.addPackagePaths()
        require "DTCommon/DTCommon_Translation"
        require "DTCommon/DTCommon_Constants"
        local Referral = require "DTCommon/DTCommon_TraderReferral"

        -- Generic placeholders ("Caravan Trader", "Caravan", "Trader", "Unknown") must NEVER leak as {target.name}!
        local placeholderRecord = {
            n = "Caravan Trader",
            l = "n_leader_1",
            ca = { actorID = "n_leader_1" },
        }
        local name1 = Referral.ResolveCanonicalLeaderName(placeholderRecord, nil)
        T.equal(name1, "", "placeholder 'Caravan Trader' rejected so guard never says 'talk to Caravan'")

        local name2 = Referral.ResolveCanonicalLeaderName({ n = "Trader", ca = {} }, nil)
        T.equal(name2, "", "placeholder 'Trader' rejected")

        local realRecord = {
            n = "Hattie Miller",
            l = "n_leader_2",
            ca = { actorID = "n_leader_2", displayName = "Hattie Miller" },
        }
        local name3 = Referral.ResolveCanonicalLeaderName(realRecord, nil)
        T.equal(name3, "Hattie", "real merchant first name preserved cleanly")
    end)

    T.test("dtlive_provider_enforces_abstract_start_and_anti_popin_distance", function()
        T.addPackagePaths()
        local providerSrc = T.read("DTLive", "server", "DTLive/DTLive_TraderWorldProvider.lua")
        T.contains(providerSrc, "Provider.MIN_DISTANCE = 260",
            "DTLive roaming placement enforces >= 250 tile minimum distance")
        T.contains(providerSrc, 'presenceMode = debugSpawn and "live" or "abstract"',
            "DTLive roaming caravans spawn abstractly to prevent Frame-0 freeze")

        local caravanSrc = T.read("DTLive", "server", "DTLive/DTLive_CaravanService.lua")
        T.contains(caravanSrc, "worldRuntime.Tick(false,",
            "OnWorldSeedCommitted trickles caravans (force=false) instead of Frame-0 8-caravan storm")

        local finalizeSrc = T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Finalize.lua")
        T.contains(finalizeSrc, "displayName = merchantDisplayName",
            "DTLive passes real merchant displayName to Service.Create")

        local abstractRtSrc = T.read("DTAbstract", "server", "DTAbstract/DTAbstract_SurvivorWorldRuntime.lua")
        T.contains(abstractRtSrc, 'delegated_to_hoomans',
            "DTAbstract delegates world bootstrap when ProjectHoomans is active")
    end)
end)

return T.finish("traders_roster.caravan_pacing_referral_and_plugin")
