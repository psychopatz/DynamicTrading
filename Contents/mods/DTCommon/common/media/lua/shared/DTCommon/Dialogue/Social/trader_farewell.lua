-- DynamicTrading additive merchant & guard farewell variants.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["actor.farewell.npc"] = {
            {
                id = "dt_fw_trader_family",
                when = { role = "trader", bondClass = "family", isEstranged = false },
                lines = {
                    "Watch yourself out there - don't make me worry. Flag my caravan down anytime.",
                    "Stay safe! You know I'll keep the good stock set aside for you.",
                },
            },
            {
                id = "dt_fw_trader_lover",
                when = { role = "trader", relBond = { "lover", "spouse" } },
                lines = {
                    "Stay safe out there, love. I'll find you on the next run.",
                    "Take care of yourself until I swing back through.",
                },
            },
            {
                id = "dt_fw_trader_grateful",
                when = { role = "trader", feeling = "grateful" },
                lines = {
                    "Thanks again for backing me up out here. Flag my pack down anytime.",
                    "Won't forget your help - watch yourself on the highway.",
                },
            },
            {
                id = "dt_fw_trader_flirty",
                when = { role = "trader", feeling = "flirty" },
                lines = {
                    "Don't be a stranger now - I'll keep an eye out for you on my next loop.",
                    "Stay safe out there, charmer. Save me a dance after we survive the summer.",
                },
            },
            {
                id = "dt_fw_trader_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Move quick and stick to cover - something's wrong with how quiet it is.",
                    "Packing up fast - watch the treeline on your way out.",
                },
            },
            {
                id = "dt_fw_trader_angry",
                when = { role = "trader", feeling = "angry" },
                lines = {
                    "Take your business down the road. We're done.",
                    "Keep walking and don't come back until you cool off.",
                },
            },
            {
                id = "dt_fw_trader_warm",
                when = { role = "trader", feelingFamily = "positive" },
                lines = {
                    "Pleasure doing business. Watch the roads until next time.",
                    "Good seeing you - stop by the caravan anytime you're stocked.",
                    "Stay safe out there. Always got a fair price waiting for you.",
                },
            },
            {
                id = "dt_fw_trader_hostile",
                when = { role = "trader", feelingFamily = "aversive" },
                lines = {
                    "Good. Take your gear and move along.",
                    "We're done here. Keep moving.",
                },
            },
            {
                id = "dt_fw_trader_default",
                when = { role = "trader" },
                lines = {
                    "{lex.trade.farewell} Flag us down if you need supplies later.",
                    "Catch you on the next run. {lex.farewell.signoff}",
                    "Alright, packing up then. Keep your eyes open.",
                },
            },
            {
                id = "dt_fw_guard_default",
                when = { role = "guard" },
                lines = {
                    "Watch yourself past the treeline.",
                    "Stay sharp out there. Moving on.",
                },
            },
        },
    },
})
