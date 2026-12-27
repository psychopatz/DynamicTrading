-- DynamicTrading additive merchant & caravan-guard opening/resume packs.
-- Merges automatically into PsychopatzCore's actor.opening.lead & resume pools
-- with zero priority conflicts and zero clobbering (Kahlua2-safe Lua 5.1).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["actor.opening.lead"] = {
            {
                id = "dt_open_trader_family_ip",
                when = { role = "trader", bondClass = "family", relBond = { "parent", "child", "sibling", "family" }, isEstranged = false, channel = "in_person" },
                lines = {
                    "Well look who wandered up to my pack - good to see family still breathing! Need anything from the stock?",
                    "Hey {listener.vocative}! You don't have to stand in line like a customer - what do you need?",
                    "Always a relief catching family out on the road. Come take a look at what I've got.",
                },
            },
            {
                id = "dt_open_trader_family_radio",
                when = { role = "trader", bondClass = "family", relBond = { "parent", "child", "sibling", "family" }, isEstranged = false, channel = "radio" },
                lines = {
                    "Copy that - glad to hear family on this band! You holding up alright?",
                    "Reading you clear, {listener.vocative}. Need supplies, or just checking in?",
                },
            },
            {
                id = "dt_open_trader_estranged_ip",
                when = { role = "trader", bondClass = "family", isEstranged = true, channel = "in_person" },
                lines = {
                    "Don't expect a family discount. State what you're buying and keep moving.",
                    "Yeah, I know who you are. Business is business - what do you want?",
                },
            },
            {
                id = "dt_open_trader_lover_ip",
                when = { role = "trader", relBond = { "lover", "spouse" }, channel = "in_person" },
                lines = {
                    "Best customer on the road just walked up. Missed you - want to look over the pack?",
                    "Hey love. Set aside a couple things I figured you'd like.",
                },
            },
            {
                id = "dt_open_trader_lover_radio",
                when = { role = "trader", relBond = { "lover", "spouse" }, channel = "radio" },
                lines = {
                    "Copy, love - best voice I've heard on this frequency all week. What do you need?",
                    "Reading you loud and clear. Stay safe out there - want me to swing by with supplies?",
                },
            },
            {
                id = "dt_open_trader_nemesis_ip",
                when = { role = "trader", relBond = "nemesis", channel = "in_person" },
                lines = {
                    "You've got nerve showing your face at my caravan. Keep your hands off the goods.",
                    "I haven't forgotten what you pulled. Make it quick before I call the guards.",
                },
            },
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
                id = "dt_open_trader_grateful_ip",
                when = { role = "trader", feeling = "grateful", channel = "in_person" },
                lines = {
                    "Hey - still owe you for helping me out. Pack's wide open and I'll treat you right.",
                    "Always good seeing someone who actually backs up their neighbors. What do you need?",
                },
            },
            {
                id = "dt_open_trader_flirty_ip",
                when = { role = "trader", feeling = "flirty", channel = "in_person" },
                lines = {
                    "Well hey there - always find a way to make a dusty road look better. Want a peek at the good stock?",
                    "Best face on my whole route just walked up. Come see what I saved for you.",
                },
            },
            {
                id = "dt_open_trader_proud_ip",
                when = { role = "trader", feeling = "proud", channel = "in_person" },
                lines = {
                    "Picked up some top-shelf gear on this last run - step right up and take a look.",
                    "Stock's looking sharper than anywhere else in Knox County right now. Need supplies?",
                },
            },
            {
                id = "dt_open_trader_afraid_ip",
                when = { role = "trader", feeling = "afraid", channel = "in_person" },
                lines = {
                    "Keep it quiet and make it quick - roads felt way too hot coming in here.",
                    "Easy now, my nerves are shot from the last stretch. Tell me what you need fast.",
                },
            },
            {
                id = "dt_open_trader_sad_ip",
                when = { role = "trader", feeling = "sad", channel = "in_person" },
                lines = {
                    "Rough week out there... sorry, pack's still open if you need supplies.",
                    "Lost a good stop down the highway, so bear with me. What are you looking for?",
                },
            },
            {
                id = "dt_open_trader_suspicious_ip",
                when = { role = "trader", feeling = "suspicious", channel = "in_person" },
                lines = {
                    "Hold up right there - hands visible while we talk prices.",
                    "Not sure I trust your angle yet, stranger. State what you're buying.",
                },
            },
            {
                id = "dt_open_trader_angry_ip",
                when = { role = "trader", feeling = "angry", channel = "in_person" },
                lines = {
                    "You're lucky I'm even unzipping this pack. State your business and don't push it.",
                    "Short on patience right now - buy what you came for and move along.",
                },
            },
            {
                id = "dt_open_trader_warm_ip",
                when = { role = "trader", channel = "in_person", feelingFamily = "positive" },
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
                id = "dt_open_trader_radio_nearby",
                when = { role = "trader", channel = "radio", nearbyLive = true },
                lines = {
                    "Wait - I can see you right down the road! Save the battery and step up to the pack.",
                    "You're practically standing next to the caravan - put the handset down and browse in person.",
                },
            },
            {
                id = "dt_open_guard_radio_nearby",
                when = { role = "guard", channel = "radio", nearbyLive = true },
                lines = {
                    "I'm twenty paces from you - save the radio channel and just walk over.",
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
