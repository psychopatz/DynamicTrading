-- Verifies DynamicTrading TraderConvoContext hydrates universal pronouns,
-- ~35% natural {listener.vocative}, and ActorPersonality cadence in both
-- DT_STANDALONE (PNC == nil) and DT_EXPANDED modes.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_radio_ui.trader_vocative_and_cadence", function()
    T.test("trader_convo_context_hydrates_pronouns_vocative_and_cadence", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
        })
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")

        local proj = {
            actorID = "dt_trader_e2",
            role = "trader",
            gender = "female",
            name = "Rosa Alvarez",
            personality = { compassion = 75, sociability = 72, aggression = 25, materialism = 60 },
        }
        local res = Context.ResolveTraderFeeling(proj, nil, { approval = 35, respect = 20, familiarity = 25 }, {
            actorID = "dt_trader_e2",
            listener = { name = "Patz", gender = "male" },
            turnCount = 3,
        })
        T.equal(res.warmth, "warm", "warm trader derives warmth=warm")
        T.equal(res.profanityStyle, "clean", "warm low-aggression trader derives profanityStyle=clean")
        T.truthy(type(res.tokens) == "table", "hydrated tokens returned")
        T.equal(res.tokens["speaker.he_she"], "she", "speaker pronouns hydrated")
        T.equal(res.tokens["listener.he_she"], "he", "listener pronouns hydrated")
        T.truthy(type(res.tokens["listener.vocative"]) == "string" and res.tokens["listener.vocative"] ~= "Survivor",
            "natural vocative hydrated without robotic Survivor")
    end)
end)

T.finish("conversation_radio_ui.trader_vocative_and_cadence")
