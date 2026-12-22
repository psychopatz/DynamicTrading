-- DynamicTrading additive merchant & caravan-guard opening/resume packs.
-- Merges automatically into PsychopatzCore's actor.opening.lead & resume pools
-- with zero priority conflicts and zero clobbering (Kahlua2-safe Lua 5.1).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["actor.opening.lead"] = {
            {
                id = "dt_open_trader_forthcoming_ip",
                when = { role = "trader", traits = { "Forthcoming" }, channel = "in_person", stance = { "neutral", "positive" } },
                lines = {
                    "Come on over - always happy to talk shop with a straight shooter.",
                    "Pack's open if you want a look. How's the road treating you?",
                    "Good to see someone decent out here. Buying, selling, or just swapping news?",
                },
            },
            {
                id = "dt_open_trader_warm_ip",
                when = { role = "trader", channel = "in_person", stance = "positive" },
                lines = {
                    "Good to see you again. Got a few decent finds saved if you're looking.",
                    "Always got time for a fair customer. What are you after today?",
                    "Glad you caught us on the move. Want to look over the stock?",
                },
            },
            {
                id = "dt_open_trader_guarded_ip",
                when = { role = "trader", traits = { "Guarded" }, channel = "in_person" },
                lines = {
                    "Easy now - keep back a step. You here to trade or cause trouble?",
                    "Hands where I can see them. Tell me what you want to buy.",
                },
            },
            {
                id = "dt_open_trader_hostile_ip",
                when = { role = "trader", channel = "in_person", stance = "negative" },
                lines = {
                    "Keep it business and keep it brief.",
                    "Don't waste my daylight. What do you want?",
                    "Say your piece - I'm not standing around for fun.",
                },
            },
            {
                id = "dt_open_trader_radio_weak",
                when = { role = "trader", channel = "radio", signal = "weak" },
                lines = {
                    "Copy... *kssht*... who's on this frequency?",
                    "*kssht*... barely catching you - say again?",
                },
            },
            {
                id = "dt_open_trader_radio_warm",
                when = { role = "trader", channel = "radio", stance = "positive" },
                lines = {
                    "Reading you clear! Good to catch a reliable buyer on the band.",
                    "Copy that - pack's still full if you want to make a run. Over.",
                    "Glad you called in. Looking to trade or check road news?",
                },
            },
            {
                id = "dt_open_trader_radio_hostile",
                when = { role = "trader", channel = "radio", stance = "negative" },
                lines = {
                    "Air's busy - make your offer or clear the frequency.",
                    "State what you're buying and get off the channel.",
                },
            },
            {
                id = "dt_open_trader_radio_default",
                when = { role = "trader", channel = "radio" },
                lines = {
                    "Copy, you're coming through. Looking to trade?",
                    "Signal's holding - got supplies if you've got something worth swapping.",
                    "Merchant reading you. What do you need on the line?",
                },
            },
            {
                id = "dt_open_trader_default",
                when = { role = "trader" },
                lines = {
                    "Looking to trade, or just passing through?",
                    "Got stock if you've got something worth swapping.",
                    "Take a look if you're buying - otherwise keep it quick.",
                    "We're open for a minute. What are you after?",
                },
            },
            {
                id = "dt_open_guard_warm_ip",
                when = { role = "guard", channel = "in_person", stance = "positive" },
                lines = {
                    "Hey - road's quiet on our end. Want to speak with our merchant?",
                    "Good to see you back. Boss has the pack open if you need anything.",
                },
            },
            {
                id = "dt_open_guard_hostile_ip",
                when = { role = "guard", channel = "in_person", stance = "negative" },
                lines = {
                    "Keep your hands off the packs. State your business.",
                    "Move slow. Our merchant doesn't like surprises.",
                },
            },
            {
                id = "dt_open_guard_radio",
                when = { role = "guard", channel = "radio" },
                lines = {
                    "Guard on watch here - signal's clear. Looking for our merchant?",
                    "Copy, caravan security speaking. What's your business on this channel?",
                },
            },
            {
                id = "dt_open_guard_default",
                when = { role = "guard" },
                lines = {
                    "I'm just keeping watch. Want to talk trade with the boss?",
                    "Perimeter's steady for now. What brings you by the caravan?",
                    "State your business - I'll wave the merchant over if you're buying.",
                },
            },
        },

        ["actor.opening.resume"] = {
            {
                id = "dt_resume_trader_warm",
                when = { role = "trader", stance = "positive" },
                lines = {
                    "Back to the counter? Anything else catch your eye?",
                    "All sorted over there? Ready when you are.",
                },
            },
            {
                id = "dt_resume_trader_default",
                when = { role = "trader" },
                lines = {
                    "Still looking to trade?",
                    "Back with me - anything else on your list?",
                },
            },
            {
                id = "dt_resume_guard_default",
                when = { role = "guard" },
                lines = {
                    "Done with the boss? Anything else?",
                    "Back on my post - need something?",
                },
            },
        },
    },
})
