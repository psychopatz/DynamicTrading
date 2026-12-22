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
                id = "dt_fw_trader_warm",
                when = { role = "trader", stance = "positive" },
                lines = {
                    "Pleasure doing business. Watch the roads until next time.",
                    "Good seeing you - stop by the caravan anytime you're stocked.",
                    "Stay safe out there. Always got a fair price waiting for you.",
                },
            },
            {
                id = "dt_fw_trader_hostile",
                when = { role = "trader", stance = "negative" },
                lines = {
                    "Good. Take your gear and move along.",
                    "We're done here. Keep moving.",
                },
            },
            {
                id = "dt_fw_trader_default",
                when = { role = "trader" },
                lines = {
                    "Safe travels. Flag us down if you need supplies later.",
                    "Catch you on the next run. Stay sharp.",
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
