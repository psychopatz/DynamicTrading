-- DT_STANDALONE (PNC == nil) & DT_EXPANDED tests for non-robotic DTAbstract compositional
-- realization (EpistemicReference + MicroPlanner + SurfaceLexicon + PAD) and pure-data
-- `social.action.out_of_scope` deflections across radio vs in-person x voiceRegister x feelingFamily.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_radio_ui.trader_compositional_and_out_of_scope", function()
    T.test("dt_standalone_retires_robotic_fallback_and_answers_physical_orders_in_character", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" }, { "PsychopatzCore", "client" },
            { "DTCommon", "common" }, { "DTCommon", "shared" }, { "DTCommon", "client" },
        })
        local savedPNC = _G.PNC
        _G.PNC = nil

        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins"
        require "PsychopatzCore/Dialogue/Social/social_action_out_of_scope"
        require "DTCommon/Dialogue/Social/trader_out_of_scope"

        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"

        local orders = { "follow me", "check upstairs", "board up the windows" }
        local seenRadio, seenInPerson = {}, {}

        for i = 1, #orders do
            local txt = orders[i]
            local ir = Sem.Parser.Parse(txt, {})
            local rRadio = Policy.ResponseFor("dt_abs_1", ir, {
                actorID = "dt_abs_1", traderID = "dt_abs_1", traderRole = "trader",
                conversationMode = "radio", voiceRegister = "mercantile", feelingFamily = "baseline",
                playerFirstName = "Patz", knowsListenerName = true, rawText = txt,
                relationship = { approval = 10 },
            })
            T.equal(rRadio.branch, "ACTION_OUT_OF_SCOPE", "radio order hits ACTION_OUT_OF_SCOPE: " .. txt)
            T.equal(rRadio.poolID, "social.action.out_of_scope", "radio order uses social.action.out_of_scope")
            T.truthy(rRadio.text and rRadio.text ~= "Tell me what you need from the road.", "never robotic fallback")
            T.falsy(string.find(rRadio.text, "{", 1, true), "no unexpanded token: " .. tostring(rRadio.text))
            seenRadio[rRadio.text] = true

            local rLive = Policy.ResponseFor("dt_abs_2", ir, {
                actorID = "dt_abs_2", traderID = "dt_abs_2", traderRole = "trader",
                conversationMode = "in_person", voiceRegister = "mercantile", feelingFamily = "positive",
                playerFirstName = "Patz", knowsListenerName = true, rawText = txt,
                relationship = { approval = 40 },
            })
            T.equal(rLive.branch, "ACTION_OUT_OF_SCOPE", "in-person order hits ACTION_OUT_OF_SCOPE: " .. txt)
            T.truthy(rLive.text and rLive.text ~= "Tell me what you need from the road.", "never robotic fallback in-person")
            T.falsy(string.find(rLive.text, "{", 1, true), "no unexpanded token in-person: " .. tostring(rLive.text))
            seenInPerson[rLive.text] = true
        end

        -- Aversive rough radio trader diverges cleanly from warm/positive mercantile trader
        local irFollow = Sem.Parser.Parse("follow me", {})
        local rAversive = Policy.ResponseFor("dt_abs_3", irFollow, {
            actorID = "dt_abs_3", traderRole = "trader", conversationMode = "radio",
            voiceRegister = "rough", feelingFamily = "aversive", rawText = "follow me",
            relationship = { approval = -35 },
        })
        local rWarm = Policy.ResponseFor("dt_abs_4", irFollow, {
            actorID = "dt_abs_4", traderRole = "trader", conversationMode = "radio",
            voiceRegister = "mercantile", feelingFamily = "positive", rawText = "follow me",
            relationship = { approval = 45 },
        })
        T.equal(rAversive.branch, "ACTION_OUT_OF_SCOPE")
        T.equal(rWarm.branch, "ACTION_OUT_OF_SCOPE")
        T.truthy(rAversive.text ~= rWarm.text, "aversive vs positive trader out-of-scope replies diverge")

        -- Unhandled gibberish uses compositional MicroPlanner fallback, NOT "Tell me what you need from the road."
        local irGib = Sem.Parser.Parse("purple elephant saxophone", {})
        local rGib = Policy.ResponseFor("dt_abs_5", irGib, {
            actorID = "dt_abs_5", traderRole = "trader", conversationMode = "radio",
            voiceRegister = "mercantile", feelingFamily = "baseline", rawText = "purple elephant saxophone",
            playerFirstName = "Patz", knowsListenerName = true, relationship = { approval = 0 },
        })
        T.equal(rGib.branch, "TRADER_UNHANDLED", "preserves TRADER_UNHANDLED branch contract")
        T.truthy(type(rGib.text) == "string" and #rGib.text > 10, "non-empty compositional fallback")
        T.truthy(rGib.text ~= "Tell me what you need from the road.", "retired robotic flat road fallback")
        T.falsy(string.find(rGib.text, "{", 1, true), "no unexpanded token in compositional fallback: " .. tostring(rGib.text))

        _G.PNC = savedPNC
    end)
end)

T.finish()
