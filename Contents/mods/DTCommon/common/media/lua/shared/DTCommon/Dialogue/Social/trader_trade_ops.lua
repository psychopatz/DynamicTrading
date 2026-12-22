-- DynamicTrading trade reply, guard watch, occupation, and referral pools.
-- Hand-converted from trader_trading.convo with 1993 Knox Country voice,
-- auto-priority, rich variety, and weak-signal/trait predicates.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.trade_reply"] = {
            {
                id = "dt_trade_radio_weak",
                when = { channel = "radio", signal = "weak" },
                lines = {
                    "Can't pass goods over static... *kssht*... want me to head your way?",
                    "Signal's breaking up - *kssht* - meet in person if you're trading.",
                },
            },
            {
                id = "dt_trade_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "Can't do business over static. Meet in person or clear the channel.",
                    "Not handing anything over the airwaves. Say where you are or sign off.",
                },
            },
            {
                id = "dt_trade_radio_warm",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Wish I could pass it over the air! Want me to swing by your way?",
                    "Always happy to deal - give me a spot and we can head over.",
                },
            },
            {
                id = "dt_trade_radio_default",
                when = { channel = "radio" },
                lines = {
                    "Can't trade over the radio. Want me to swing your way?",
                    "No way to swap packs over the line - flag us down if you want a look.",
                },
            },
            {
                id = "dt_trade_live_forthcoming",
                when = { channel = "in_person", traits = { "Forthcoming" }, stance = { "neutral", "positive" } },
                lines = {
                    "Step right up - pack's open, take your time looking it over.",
                    "Sure thing! Ask if you want me to set anything aside.",
                },
            },
            {
                id = "dt_trade_live_hostile",
                when = { channel = "in_person", stance = "negative" },
                lines = {
                    "Keep it brief. I'm watching every single item.",
                    "Make it quick and keep your hands where I see them.",
                },
            },
            {
                id = "dt_trade_live_warm",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Always good doing business. Take a look at what I'm carrying.",
                    "Right here for you - let me know what catches your eye.",
                },
            },
            {
                id = "dt_trade_default",
                tier = "fallback",
                lines = {
                    "Sure, take a look at what I've got.",
                    "Pack's open. Let me know what you need.",
                    "Go ahead and look it over.",
                },
            },
        },

        ["dt.trader.guard_watch"] = {
            {
                id = "dt_watch_radio_hostile",
                when = { channel = "radio", stance = "negative" },
                lines = {
                    "None of your concern. Keep the channel clear.",
                    "Don't ask about our watch over open air.",
                },
            },
            {
                id = "dt_watch_radio_warm",
                when = { channel = "radio", stance = "positive" },
                lines = {
                    "Copy - our perimeter's clear for now. Watch the highways if you're moving.",
                    "Quiet stretch out here. Good luck on your end too.",
                },
            },
            {
                id = "dt_watch_radio_default",
                when = { channel = "radio" },
                lines = {
                    "Quiet stretch on this end. Staying on watch in case anything rolls in.",
                    "Holding the channel - nothing moving past the treeline yet.",
                },
            },
            {
                id = "dt_watch_live_hostile",
                when = { channel = "in_person", stance = "negative" },
                lines = {
                    "Clear enough if you keep moving.",
                    "Wouldn't drop my guard around strangers. Keep your distance.",
                },
            },
            {
                id = "dt_watch_live_warm",
                when = { channel = "in_person", stance = "positive" },
                lines = {
                    "Road's been mostly quiet on our side. Watch the corners near town.",
                    "Steady shift so far. Good to have decent folks passing through.",
                },
            },
            {
                id = "dt_watch_default",
                tier = "fallback",
                lines = {
                    "Nothing I can't handle so far. Stay sharp out there.",
                    "Quiet enough right now - never lasts long though.",
                },
            },
        },

        ["dt.trader.occupation"] = {
            {
                id = "dt_occ_guard_radio_hostile",
                when = { role = "guard", channel = "radio", stance = "negative" },
                lines = { "You're talking to the watch. Keep the frequency clear." },
            },
            {
                id = "dt_occ_guard_radio",
                when = { role = "guard", channel = "radio" },
                lines = {
                    "Guard on watch. Handling the radio while we're moving.",
                    "On radio duty for the caravan - keeping an eye on the road.",
                },
            },
            {
                id = "dt_occ_guard_live_hostile",
                when = { role = "guard", channel = "in_person", stance = "negative" },
                lines = { "I'm the one keeping an eye on you. Back off." },
            },
            {
                id = "dt_occ_guard_live",
                when = { role = "guard" },
                lines = {
                    "I'm just a guard - keeping watch so nobody tries anything.",
                    "Security detail. I keep trouble off the caravan's back.",
                },
            },
            {
                id = "dt_occ_trader_radio_hostile",
                when = { role = "trader", channel = "radio", stance = "negative" },
                lines = { "Merchant here. Say what you want before I switch channels." },
            },
            {
                id = "dt_occ_trader_radio",
                when = { role = "trader", channel = "radio" },
                lines = {
                    "Merchant speaking. I handle the trades when we meet up.",
                    "This is the merchant on the line - moving supplies along the roads.",
                },
            },
            {
                id = "dt_occ_trader_live_hostile",
                when = { role = "trader", channel = "in_person", stance = "negative" },
                lines = { "I'm the one with the supplies. Don't push your luck." },
            },
            {
                id = "dt_occ_trader_live",
                when = { role = "trader" },
                lines = {
                    "I'm the merchant - I handle the buying and selling.",
                    "I keep the stock moving and try to make fair deals.",
                },
            },
            {
                id = "dt_occ_survivor_radio",
                when = { role = "survivor", channel = "radio" },
                lines = {
                    "Not a real trader, just monitoring the band with my group. Got a bit of junk to swap.",
                    "Just scraping by on the frequency - got some scrap if you need it.",
                },
            },
            {
                id = "dt_occ_survivor_live",
                when = { role = "survivor" },
                lines = {
                    "Just scraping by with the group. Not a real trader, just got a bit of junk to spare.",
                    "No shop here - just swapping scrap and extras we don't need.",
                },
            },
            {
                id = "dt_occ_default",
                tier = "fallback",
                lines = {
                    "Just pulling my weight out here, same as everyone else.",
                },
            },
        },

        ["dt.trader.referral"] = {
            {
                id = "dt_ref_radio",
                when = { channel = "radio" },
                lines = {
                    "I just monitor the channel. Our merchant handles the deals.",
                    "Guard on the line here - want me to hand the radio to our trader?",
                },
            },
            {
                id = "dt_ref_default",
                tier = "fallback",
                lines = {
                    "I'm just keeping watch. Our merchant handles the deals.",
                    "Talk to our trader if you're looking to buy or sell.",
                },
            },
        },
    },
})
