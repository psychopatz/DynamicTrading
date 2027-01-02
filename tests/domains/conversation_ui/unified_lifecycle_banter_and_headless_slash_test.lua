-- Phase 4B regression suite for DynamicTrading:
--   1. DT_STANDALONE (PNC == nil) caravan_banter story provider + TL parity
--   2. MP-safe 0-packet DTCommon_TraderConvoSquad_Lifecycle hydration
--   3. Synchronous DTLive headless "/" opener seam (strictly zero SquadStage)
-- @allow-fault-injection: isolated DTCommon client cache stub for 0-packet MP hydration test
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_ui.unified_lifecycle_banter_and_headless_slash", function()
    T.test("dt_standalone_caravan_banter_stories_and_provider_registration", function()
        PNC = nil -- enforce strict DT_STANDALONE isolation
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
        })
        local Stories = require("PsychopatzCore/ConvoEngine/DialogueStories")
        local Ambient = require("PsychopatzCore/ConvoEngine/AmbientCircleRunner")
        require("DTCommon/Dialogue/Stories/caravan_banter")
        require("DTCommon/Dialogue/Text/TL/caravan_banter_tl")

        Ambient.Reset()
        T.truthy(Stories.Get("dt.caravan.watch_shift") ~= nil, "watch_shift story registered")
        T.truthy(Stories.Get("dt.caravan.meal_break") ~= nil, "meal_break story registered")
        T.truthy(Stories.Get("dt.caravan.road_packing") ~= nil, "road_packing story registered")

        local parts = {
            { id = "tr_1", name = "Nora", role = "merchant" },
            { id = "gd_1", name = "Vince", role = "guard" },
        }
        local pickWatch = Ambient.SelectStory(parts, { surface = "squad_stage", travelState = "parked" })
        T.equal(pickWatch and pickWatch.storyID, "dt.caravan.watch_shift")
        local pickPack = Ambient.SelectStory(parts, { surface = "squad_stage", departureStage = "packing_up" })
        T.equal(pickPack and pickPack.storyID, "dt.caravan.road_packing")
        local pickMeal = Ambient.SelectStory(parts, { surface = "squad_stage", activity = "eating" })
        T.equal(pickMeal and pickMeal.storyID, "dt.caravan.meal_break")
    end)

    T.test("mp_safe_zero_packet_squad_hydration_and_trail_ration_fallback", function()
        PNC = nil
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
        })
        local packetsSent = 0
        sendClientCommand = function() packetsSent = packetsSent + 1 end
        isClient = function() return true end

        DTCommon = DTCommon or {}
        DTCommon.Client = DTCommon.Client or {}
        DTCommon.Client.StockSummaries = {
            trader_cached = {
                items = { ["Base.CannedPeaches"] = 2, ["Base.Pop"] = 4 },
            },
        }
        DTCommon.Client.Snapshots = {}
        local Lifecycle = require("DTCommon/Conversation/DTCommon_TraderConvoSquad_Lifecycle")

        local enRouteRec = { id = "tr_move", ca = { actorID = "act_1", journeyState = "en_route", lifecycleState = "traveling" } }
        local parkedRec = { id = "trader_cached", ca = { actorID = "act_2", journeyState = "idle", lifecycleState = "settled" } }

        T.equal(Lifecycle.ResolveTravelState(enRouteRec), "en_route")
        T.equal(Lifecycle.ResolveTravelState(parkedRec), "parked")

        local mCached = { actorID = "act_2", portraitSpec = {} }
        Lifecycle.HydrateMember(mCached, "trader_cached", parkedRec, { personality = { bravery = 30 } })
        T.equal(mCached.travelState, "parked")
        T.equal(mCached.foodProp, "Base.CannedPeaches", "reads cached MP StockSummaries food without packets")
        T.equal(mCached.drinkProp, "Base.Pop", "reads cached MP StockSummaries drink without packets")
        T.equal(mCached.portraitSpec.supportDynamicProps, true)

        local mFallback = { actorID = "act_uncached", portraitSpec = {} }
        Lifecycle.HydrateMember(mFallback, "trader_uncached", enRouteRec, nil)
        T.equal(mFallback.travelState, "en_route")
        T.truthy(type(mFallback.foodProp) == "string" and mFallback.foodProp ~= "", "deterministic trail ration fallback")
        T.truthy(type(mFallback.drinkProp) == "string" and mFallback.drinkProp ~= "", "deterministic water fallback")
        T.equal(packetsSent, 0, "MP SquadStage hydration sends ZERO network packets")
        isClient = nil
    end)

    T.test("dtlive_synchronous_headless_slash_never_opens_squad_stage", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
        })
        -- Verify RegisterExternalOpener publishes buildHeadlessSpec and BuildHeadlessSpecForNPC
        -- enforces sceneMode="single", fullView=false, and character=entry.zombie.
        local registeredSpec = nil
        local fakeOpeners = {
            Register = function(s) registeredSpec = s; return true, s.id end,
        }
        local Open = require("DTCommon/DTCommon_TraderConversation_Open")
        local Conv = DTCommon.TraderConversation
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")

        local okReg = Open.RegisterExternalOpener(fakeOpeners)
        T.equal(okReg, true)
        T.equal(type(registeredSpec.buildHeadlessSpec), "function", "external opener registers buildHeadlessSpec")

        local origTraderForNPC = Context.TraderForNPC
        local origBuildSpec = Conv.BuildSpec
        local capturedOpts = nil
        Context.TraderForNPC = function(npcID)
            if npcID == "dtlive_guard_7" then
                return "tr_live_7", { id = "tr_live_7", ca = { provider = "DTLive", actorID = "dtlive_leader_7" } }
            end
            return nil
        end
        Conv.BuildSpec = function(tid, aid, opts)
            capturedOpts = opts
            return {
                npcID = aid,
                traderID = tid,
                sceneMode = "squad", -- intentionally test that BuildHeadlessSpecForNPC forces single!
                fullView = true,
                squadMembers = { { actorID = aid } },
                context = { traderID = tid },
            }
        end

        local liveZombie = { kind = "live_iso_zombie" }
        local spec = registeredSpec.buildHeadlessSpec({
            id = "dtlive_guard_7",
            name = "Ray",
            zombie = liveZombie,
        }, { username = "Player1" }, { surface = "inline_world" })

        T.truthy(spec ~= nil, "headless spec built synchronously")
        T.equal(capturedOpts.headless, true)
        T.equal(capturedOpts._allowLiveEntryFallback, true)
        T.equal(capturedOpts.sceneMode, "single")
        T.equal(capturedOpts.fullView, false)
        T.equal(spec.sceneMode, "single", "DTLive headless / strictly forces single mode")
        T.equal(spec.fullView, false, "DTLive headless / never opens fullView")
        T.equal(spec.squadMembers, nil, "DTLive headless / strictly forbids SquadStage")
        T.equal(spec.character, liveZombie, "preserves live world body for facing/movement pause")

        Context.TraderForNPC = origTraderForNPC
        Conv.BuildSpec = origBuildSpec
    end)
end)

T.finish("conversation_ui.unified_lifecycle_banter_and_headless_slash")
