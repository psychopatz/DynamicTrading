-- DynamicTrading squad ambient greetings & NPC-NPC caravan banter.
-- Self-registering Lua Dialogue pack.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["squad.ambient.greeting"] = {
            {
                id = "dt_squad_greet_trader_happy",
                when = { role = "trader", feelingFamily = "positive" },
                lines = {
                    "Hey, step right in! Good to have friendly company around the packs.",
                    "Welcome in, friend - pick who you want to talk to or check the stock.",
                },
            },
            {
                id = "dt_squad_greet_trader_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Keep low and speak quiet - we're staying ready to move at a second's notice.",
                },
            },
            {
                id = "dt_squad_greet_guard_aversive",
                when = { role = "guard", feelingFamily = "aversive" },
                lines = {
                    "Hands clear of your belt and keep two steps back from the packs.",
                },
            },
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
                id = "dt_squad_banter_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Did you hear that past the ditch? Keep your rifle up.",
                    "Feels way too quiet on this stretch - let's not linger.",
                },
            },
            {
                id = "dt_squad_banter_sad",
                when = { feeling = "sad" },
                lines = {
                    "Feels like fewer lights on at the town stops every week.",
                    "Long miles and too many empty porches left behind us.",
                },
            },
            {
                id = "dt_squad_banter_positive",
                when = { feelingFamily = "positive" },
                lines = {
                    "Not a bad haul today - should make camp before dark.",
                    "Good trade weather for once. Beats slogging through mud.",
                },
            },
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
