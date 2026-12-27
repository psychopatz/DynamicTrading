-- DynamicTrading commercial faction introduction pool (strictly domain-isolated).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["faction.intro.trader"] = {
            {
                id = "ftrad_forthcoming",
                when = { traits = { "Forthcoming" }, stance = { "neutral", "positive" }, requiresTokens = { "spoken" } },
                lines = {
                    "We haul under {spoken} - fair weights, straight trades, no trouble.",
                    "I run with {spoken}. Always happy to make a new contact on the road.",
                },
            },
            {
                id = "ftrad_proud",
                when = { feeling = "proud", requiresTokens = { "spoken" } },
                lines = {
                    "Proud to haul under {spoken} - cleanest ledger and best stock on these roads.",
                },
            },
            {
                id = "ftrad_suspicious",
                when = { feeling = "suspicious", requiresTokens = { "spoken" } },
                lines = {
                    "We run with {spoken} - why, you keeping tabs on our routes?",
                },
            },
            {
                id = "ftrad_lead_pos",
                when = { feelingFamily = "positive", requiresTokens = { "spoken" } },
                lines = {
                    "With {spoken}. We keep supplies moving between folks who still play fair.",
                    "I haul for {spoken} - steady outfit, honest swaps.",
                    "Call ourselves {spoken}. Always glad for good trade partners.",
                },
            },
            {
                id = "ftrad_lead_neg",
                when = { feelingFamily = "aversive", requiresTokens = { "spoken" } },
                lines = {
                    "{spoken}. You're here to trade, not ask our history.",
                    "With {spoken}. Keep it business.",
                },
            },
            {
                id = "ftrad_lead_neu",
                tier = "fallback",
                when = { requiresTokens = { "spoken" } },
                lines = {
                    "I run with {spoken}. We trade along the county roads.",
                    "Part of {spoken} - moving stock wherever folks can still pay for it.",
                    "With {spoken}. Keep the line moving, stay alive.",
                },
            },
            {
                id = "ftrad_repeat",
                tier = "override",
                when = { alreadyDisclosed = true, requiresTokens = { "short" } },
                lines = {
                    "Still hauling for {short}.",
                    "{short}, same as a minute ago.",
                    "Still with {short} - ready to talk stock?",
                },
            },
            {
                id = "ftrad_evade",
                tier = "override",
                when = { refused = true },
                lines = {
                    "Don't need to know who backs our wagons to buy a can of food.",
                    "Trade first, names later.",
                },
            },
        },

        ["faction.intro.role_lead_solo"] = {
            {
                id = "frole_trader",
                when = { role = "trader" },
                lines = {
                    "I run the trades - buying what we need, moving what we can spare.",
                    "Merchant duties. Someone has to keep the packs balanced.",
                    "I handle buying, selling, and keeping track of what's moving on the roads.",
                },
            },
        },

        ["faction.intro.role_clause"] = {
            {
                id = "frcls_trader",
                when = { role = "trader" },
                lines = {
                    "I handle the buying and selling end of things.",
                    "Mostly keep the ledger straight and make sure deals stay fair.",
                },
            },
        },
    },
})
