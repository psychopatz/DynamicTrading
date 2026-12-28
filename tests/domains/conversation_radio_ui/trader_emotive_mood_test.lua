-- Tests DynamicTrading trader feeling resolution on open and live resting mood
-- + emotive portrait/body reactions across trade deals, gifts, insults, and hagglings.
-- Runs cleanly in DT_STANDALONE (PNC == nil) as well as DT_EXPANDED.

local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.trader_emotive_mood", function()
    T.test("trader_feeling_resolution_and_mid_chat_mood_shifts_standalone", function()
        T.addPackagePaths()
        local ConvoContext = require("DTCommon/Conversation/DTCommon_TraderConvoContext")
        local Policy = require("DTCommon/Conversation/DTCommon_TraderConvoPolicy")
        local Pipeline = require("PsychopatzCore/Performance/PsychopatzPerformancePipeline")
        local Animations = require("PsychopatzCore/Performance/PsychopatzPerformanceAnimations")
        Pipeline.Reset()
        Animations.ResetHistory()

        -- 1. Standalone feeling resolution (hostile vs friendly trader)
        local hostileFeeling = ConvoContext.ResolveTraderFeeling(
            { actorID = "tr_hostile" },
            { ca = { actorID = "tr_hostile" } },
            { approval = -45, respect = -20, state = "enemy" },
            { actorID = "tr_hostile" }
        )
        T.equal(hostileFeeling.feelingFamily, "aversive",
            "hostile trader resolves aversive feeling family: " .. tostring(hostileFeeling.feeling))

        local friendlyFeeling = ConvoContext.ResolveTraderFeeling(
            { actorID = "tr_friendly" },
            { ca = { actorID = "tr_friendly" } },
            { approval = 55, respect = 30, state = "friendly" },
            { actorID = "tr_friendly" }
        )
        T.equal(friendlyFeeling.feelingFamily, "positive",
            "friendly trader resolves positive feeling family: " .. tostring(friendlyFeeling.feeling))

        -- 2. Policy.ContextFor stamps feeling/feelingIntensity/feelingFamily
        local ctx = Policy.ContextFor(
            "trader_1",
            "tr_actor_1",
            "Sam",
            { actorID = "tr_actor_1", relationship = { approval = -40, respect = -15, state = "rival" } },
            { ca = { actorID = "tr_actor_1", provider = "DTAbstract" } },
            { mode = "radio", provider = "DTAbstract" },
            { state = "known", nameKnown = true, knownName = "Sam" }
        )
        T.truthy(type(ctx.feeling) == "string" and ctx.feeling ~= "", "Policy.ContextFor stamps feeling")
        T.equal(ctx.feelingFamily, "aversive", "Policy.ContextFor stamps aversive family")

        -- 3. ApplyTraderFeeling updates context + portrait resting mood and drives emotive variation
        local restingMoods = {}
        local playedAnims = {}
        local fakeView = {
            spec = { context = ctx },
            portraitPart = {
                portrait = {
                    setRestingMood = function(_, fam) restingMoods[#restingMoods + 1] = fam end,
                    pulseSpeech = function() end,
                    playAnimation = function(_, anim) playedAnims[#playedAnims + 1] = anim end,
                },
            },
        }

        -- Good trade deal -> happy / positive
        ConvoContext.ApplyTraderFeeling(fakeView, { feeling = "happy", feelingIntensity = "moderate", feelingFamily = "positive" })
        T.equal(ctx.feeling, "happy")
        T.equal(ctx.feelingFamily, "positive")
        T.equal(restingMoods[#restingMoods], "positive", "good deal switches resting mood to positive")

        local rHappy = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "tr_actor_1",
            text = "Pleasure doing business.",
            provenance = { branch = "TRADER_UNHANDLED" },
        }, { view = fakeView, channelMedium = "radio", now = 1000 })
        T.truthy(rHappy.pickedVariant and string.find(rHappy.pickedVariant, "^emotion%.happy%.v"),
            "happy trader plays emotion.happy.* variation: " .. tostring(rHappy.pickedVariant))

        -- Junk gift -> disgust / aversive
        ConvoContext.ApplyTraderFeeling(fakeView, { feeling = "disgust", feelingIntensity = "strong", feelingFamily = "aversive" })
        T.equal(restingMoods[#restingMoods], "aversive", "junk gift switches resting mood to aversive")
        local rDisgust = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "tr_actor_1",
            text = "Keep that garbage.",
            provenance = { branch = "TRADER_UNHANDLED" },
        }, { view = fakeView, channelMedium = "in_person", now = 5000 })
        T.truthy(rDisgust.pickedVariant and string.find(rDisgust.pickedVariant, "^emotion%.disgust%.v"),
            "disgusted trader plays emotion.disgust.* variation: " .. tostring(rDisgust.pickedVariant))

        -- Insult/cutoff -> angry / aversive
        ConvoContext.ApplyTraderFeeling(fakeView, { feeling = "angry", feelingIntensity = "strong", feelingFamily = "aversive" })
        local rAngry = Pipeline.HandleConversationMessage({
            speakerKind = "npc",
            speakerID = "tr_actor_1",
            text = "We are done here.",
            provenance = { speechAct = "CHAT" },
        }, { view = fakeView, channelMedium = "in_person", now = 9000 })
        T.truthy(rAngry.pickedVariant and string.find(rAngry.pickedVariant, "^emotion%.angry%.v"),
            "angry trader plays emotion.angry.* variation: " .. tostring(rAngry.pickedVariant))
    end)
end)

T.finish()
