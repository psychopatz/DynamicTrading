-- DynamicTrading additive merchant self-introduction variants.
-- Merges cleanly into PsychopatzCore's actor.intro.lead pool without clobbering.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["actor.intro.lead"] = {
            {
                id = "dt_intro_trader_forthcoming",
                when = { role = "trader", traits = { "Forthcoming" }, hasPlayerName = true, stance = { "neutral", "positive" }, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Pleasure doing business, {player}. I'm {npc} - always easier dealing when folks give a straight name.",
                    "Good to know who I'm trading with, {player}. Name's {npc}.",
                },
            },
            {
                id = "dt_intro_trader_grateful",
                when = { role = "trader", feeling = "grateful", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Really glad to finally put a name to your face, {player}. I'm {npc} - won't forget your kindness.",
                },
            },
            {
                id = "dt_intro_trader_suspicious",
                when = { role = "trader", feeling = "suspicious", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "{player}, huh? Call me {npc} - keep your hands clear of the pack while we talk.",
                },
            },
            {
                id = "dt_intro_trader_warm",
                when = { role = "trader", hasPlayerName = true, feelingFamily = "positive", requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Good to meet a fair customer, {player}. Name's {npc}.",
                    "Pleasure, {player}. I'm {npc} - glad to put a name to a steady buyer.",
                },
            },
            {
                id = "dt_intro_trader_hostile",
                when = { role = "trader", hasPlayerName = true, feelingFamily = "aversive", requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "{player}, alright. I'm {npc}. Stick to business.",
                    "Noted, {player}. {npc}. Keep it fair and quick.",
                },
            },
            {
                id = "dt_intro_trader_neutral",
                when = { role = "trader", hasPlayerName = true, requiresTokens = { "player", "npc" } },
                facts = { "identity.name" },
                lines = {
                    "Alright {player}, I'm {npc}. Always good to know who I'm trading with.",
                    "Fair enough, {player}. {npc} - I run the trades here.",
                },
            },
        },
    },
})
