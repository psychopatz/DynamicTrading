-- DynamicTrading squad ambient greetings & NPC-NPC caravan banter.
-- Hand-converted from squad_ambient.convo (feeds DialogueCircle directly).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["squad.ambient.greeting"] = {
            {
                id = "dt_squad_greet_trader",
                when = { role = "trader" },
                lines = {
                    "Welcome in. Pick who you want to talk to, or just speak up.",
                    "Take a look around - we're keeping the lane quiet for now.",
                    "Step up whenever you're ready to look over stock.",
                },
            },
            {
                id = "dt_squad_greet_guard",
                when = { role = "guard" },
                lines = {
                    "Hands visible and we'll get along fine.",
                    "Keep it civil around the camp.",
                },
            },
            {
                id = "dt_squad_greet_default",
                tier = "fallback",
                lines = {
                    "Hey there.",
                    "Go ahead if you need something.",
                },
            },
        },

        ["squad.ambient.banter"] = {
            {
                id = "dt_squad_banter_guard",
                when = { role = "guard" },
                lines = {
                    "Treeline looks quiet for now.",
                    "Road back north was rougher than last week.",
                    "Boot's wearing thin - hope we stop somewhere dry tonight.",
                },
            },
            {
                id = "dt_squad_banter_trader",
                when = { role = "trader" },
                lines = {
                    "Let's keep inventory strapped down before dark.",
                    "Hope the next town actually has clean stock.",
                    "Ledger's looking light on meds this run.",
                },
            },
            {
                id = "dt_squad_banter_default",
                tier = "fallback",
                lines = {
                    "Quiet shift so far.",
                    "Could use a hot meal before we pack up.",
                },
            },
        },
    },
})
