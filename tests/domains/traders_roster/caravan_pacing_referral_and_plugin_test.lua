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

    T.test("abstract_dtlive_generation_routes_to_provider_and_extracts_native_position", function()
        T.addPackagePaths()
        local TraderGen = require "DTCommon/DTCommon_TraderGeneration"
        local Runtime = require "DTCommon/DTCommon_TraderWorldRuntime"
        local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
        require "DTCommon/Definitions/Gossip/MarketGossip"

        T.equal(Runtime.INITIAL_ABSTRACT_CARAVAN_BUDGET, 3,
            "onSimulationReady seeds 3 abstract caravans immediately for Radio OS signals")
        T.truthy(Gossip.GetTopic("dt.market.item_crash"),
            "MarketGossip self-registers dt.market.item_crash into Core Gossip")
        T.truthy(Gossip.GetTopic("dt.player.fair_dealer"),
            "MarketGossip self-registers dt.player.fair_dealer into Core Gossip")

        -- Verify presenceMode='abstract' does NOT bypass registered provider or fail with position_required
        local receivedSpec = nil
        TraderGen.RegisterProvider("TestLiveProvider", {
            GenerateForFaction = function(spec)
                receivedSpec = spec
                return true, "ok", { createdCount = 3 }
            end,
        })
        local ok, reason = TraderGen.GenerateForFaction({
            provider = "TestLiveProvider",
            presenceMode = "abstract",
            factionID = "fc_test_1",
            nativeSpec = { x = 10900, y = 9800, z = 0, groupSize = 3 },
        })
        TraderGen.UnregisterProvider("TestLiveProvider")
        T.equal(ok, true, "abstract DTLive generation routes cleanly to provider instead of position_required: " .. tostring(reason))
        T.truthy(receivedSpec and receivedSpec.position and receivedSpec.position.x == 10900 and receivedSpec.position.y == 9800,
            "GenerateForFaction normalizes position from nativeSpec")

        local caravanEntrySrc = T.read("DTCommon", "common_shared", "DTCommon/Definitions/Population/CaravanEntry.lua")
        T.contains(caravanEntrySrc, "AdoptCanonicalCaravanGroup",
            "CaravanEntry onCommitted adopts PopulationDirector caravans into DTCommon TraderWorld")
    end)

    T.test("dtlive_radio_hail_accepts_abstract_caravans_and_uses_unified_radio_mode", function()
        T.addPackagePaths()
        local prevPNC = _G.PNC
        _G.PNC = {
            Registry = {
                Get = function(id) return { id = id, alive = true, recruited = false } end,
                GetLiveZombie = function() return nil end, -- abstract caravan 300 tiles away (no live body!)
            },
        }
        require "DTCommon/DTCommon_Constants"
        require "DTLive/DTLive_Server"

        local abstractCaravanRecord = {
            a = 1,
            s = DTCommon.STATUS_READY,
            l = "npc_caravan_leader_1",
            m = { "npc_caravan_leader_1", "npc_guard_1" },
            ca = { actorID = "npc_caravan_leader_1", provider = "DTLive" },
        }
        local fakePlayer = { getX = function() return 10638 end, getY = function() return 10255 end }

        local okRadio, reasonRadio = DTLive.ValidateTraderAccess(
            fakePlayer, abstractCaravanRecord, "radio", "npc_caravan_leader_1"
        )
        T.equal(okRadio, true,
            "DTLive radio hail must authorize abstract caravans without requiring a 6-tile live body: " .. tostring(reasonRadio))

        local okPhys, reasonPhys = DTLive.ValidateTraderAccess(
            fakePlayer, abstractCaravanRecord, "physical", "npc_caravan_leader_1"
        )
        T.equal(okPhys, false, "physical mode still strictly requires live body within 6 tiles: " .. tostring(reasonPhys))

        local radioOSSrc = T.read("DTCommon", "client", "DTCommon/DTCommon_RadioOS.lua")
        T.falsy(string.find(radioOSSrc, 'tonumber%(record and record%.a%) ~= 1'),
            "DTCommon_RadioOS must route record.a == 1 DTLive abstract caravans to DTLive instead of OpenTrader('talk')")

        _G.PNC = prevPNC
    end)

    T.test("away_traders_remain_exposed_retired_blocked_and_rendezvous_refusal_works", function()
        T.addPackagePaths()
        require "DTCommon/DTCommon_Constants"
        local Gossip = require "PsychopatzCore/WorldKnowledge/PsychopatzGossip"
        require "DTCommon/Definitions/Gossip/MarketGossip"
        local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
        Rendezvous.ResetForTests()

        T.equal(DTCommon.STATUS_RETIRED, "RETIRED", "STATUS_RETIRED separated from STATUS_AWAY")
        T.truthy(Gossip.GetTopic("dt.player.time_waster"),
            "MarketGossip self-registers dt.player.time_waster topic into Core Gossip")

        -- Verify STATUS_AWAY is allowed on DTLive radio hailing while STATUS_RETIRED is blocked
        local prevPNC = _G.PNC
        _G.PNC = {
            Registry = {
                Get = function(id) return { id = id, alive = true, recruited = false } end,
                GetLiveZombie = function() return nil end,
            },
        }
        require "DTLive/DTLive_Server"
        local fakePlayer = { getX = function() return 1000 end, getY = function() return 1000 end }
        local awayRec = { a = 1, s = DTCommon.STATUS_AWAY, l = "npc_away_1", ca = { actorID = "npc_away_1" } }
        local retiredRec = { a = 1, s = DTCommon.STATUS_RETIRED, l = "npc_ret_1", ca = { actorID = "npc_ret_1" } }

        local okAway, rAway = DTLive.ValidateTraderAccess(fakePlayer, awayRec, "radio", "npc_away_1")
        T.equal(okAway, true, "AWAY traveling trader remains hailable over radio: " .. tostring(rAway))
        local okRet, rRet = DTLive.ValidateTraderAccess(fakePlayer, retiredRec, "radio", "npc_ret_1")
        T.equal(okRet, false, "RETIRED trader is blocked on radio")
        T.equal(rRet, "actor_retired", "clear actor_retired reason")
        _G.PNC = prevPNC

        -- Verify cancel_rendezvous & gross-volume progress wiring in DTCommon
        local choicesSrc = T.read("DTCommon", "client", "DTCommon/Conversation/DTCommon_TraderConvoChoices.lua")
        T.contains(choicesSrc, "cancel_rendezvous", "radio conversation offers polite cancel_rendezvous while en route")
        local svcSrc = T.read("DTCommon", "shared", "DTCommon/DTCommon_TraderService_Execution.lua")
        T.contains(svcSrc, "rv.RecordProgress", "ExecuteTradeBasket records gross trade turnover toward rendezvous")
        local worldSrc = T.read("DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")
        T.contains(worldSrc, "dt.player.time_waster", "wasted rendezvous emits dt.player.time_waster reputation gossip")
        Rendezvous.ResetForTests()
    end)
end)

return T.finish("traders_roster.caravan_pacing_referral_and_plugin")
