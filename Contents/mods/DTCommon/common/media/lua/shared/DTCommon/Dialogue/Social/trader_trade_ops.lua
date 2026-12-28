-- DynamicTrading trade reply, guard watch, occupation, and referral pools.
-- Self-registering Lua Dialogue pack.
-- auto-priority, rich variety, and weak-signal/trait predicates.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    poolMeta = {
        ["dt.trader.trade_choice"] = { feelingPolicy = "utility" },
    },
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
                id = "dt_trade_live_grateful",
                when = { channel = "in_person", feeling = "grateful" },
                lines = {
                    "For you? Pack's wide open - take your pick and I'll treat you right.",
                    "Always glad to open the pack for someone who actually came through for me.",
                },
            },
            {
                id = "dt_trade_live_flirty",
                when = { channel = "in_person", feeling = "flirty" },
                lines = {
                    "Step a little closer and see what I saved for you in the pack.",
                },
            },
            {
                id = "dt_trade_live_suspicious",
                when = { channel = "in_person", feeling = "suspicious" },
                lines = {
                    "Look with your eyes, not your hands - tell me what you're buying.",
                },
            },
            {
                id = "dt_trade_live_afraid",
                when = { channel = "in_person", feeling = "afraid" },
                lines = {
                    "Make it quick - I don't like staying unzipped out in the open right now.",
                },
            },
            {
                id = "dt_trade_live_hostile",
                when = { channel = "in_person", feelingFamily = "aversive" },
                lines = {
                    "Keep it brief. I'm watching every single item.",
                    "Make it quick and keep your hands where I see them.",
                },
            },
            {
                id = "dt_trade_live_warm",
                when = { channel = "in_person", feelingFamily = "positive" },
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
                id = "dt_watch_live_afraid",
                when = { channel = "in_person", feeling = "afraid" },
                lines = {
                    "Too much movement past the treeline - keep your voice low and stay sharp.",
                },
            },
            {
                id = "dt_watch_live_proud",
                when = { channel = "in_person", feeling = "proud" },
                lines = {
                    "Perimeter's locked down tight - nothing gets past my watch.",
                },
            },
            {
                id = "dt_watch_live_hostile",
                when = { channel = "in_person", feelingFamily = "aversive" },
                lines = {
                    "Clear enough if you keep moving.",
                    "Wouldn't drop my guard around strangers. Keep your distance.",
                },
            },
            {
                id = "dt_watch_live_warm",
                when = { channel = "in_person", feelingFamily = "positive" },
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
                id = "dt_occ_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Same old caravan grind, {listener.vocative} - hauling supplies and keeping the roads alive.",
                    "Still moving stock town to town, {listener.vocative}. Somebody's got to keep goods circulating.",
                },
            },
            {
                id = "dt_occ_trader_proud",
                when = { role = "trader", feeling = "proud" },
                lines = {
                    "I keep supplies moving across half of Knox County - best pack on the road.",
                },
            },
            {
                id = "dt_occ_trader_sad",
                when = { role = "trader", feeling = "sad" },
                lines = {
                    "Trader, if you can still call it that - mostly hauling what's left between quiet towns.",
                },
            },
            {
                id = "dt_occ_trader_warm",
                when = { role = "trader", feelingFamily = "positive" },
                lines = {
                    "I run this pack along the county roads - always glad to deal with honest folks like you.",
                    "Merchant by necessity these days. I haul what settlements need and try to trade fair.",
                },
            },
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
                when = { role = "trader", channel = "in_person", feelingFamily = "aversive" },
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
                id = "dt_ref_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Go talk to our merchant, {listener.vocative} - tell them you're with me and they'll treat you right.",
                    "I'm just pulling watch, {listener.vocative}. Flag our trader down for the good stock.",
                },
            },
            {
                id = "dt_ref_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Go see our merchant - I'll put in a good word so they cut you a fair deal.",
                },
            },
            {
                id = "dt_ref_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "I'm just on security duty - head over to our merchant, they've got fresh gear packed.",
                    "Good seeing you - our trader's got the pack open if you're looking to barter.",
                },
            },
            {
                id = "dt_ref_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Wrong person. Take your business to the merchant and keep your hands visible.",
                    "I'm security, not a clerk. Deal with our trader or move along.",
                },
            },
            {
                id = "dt_ref_radio",
                when = { channel = "radio" },
                lines = {
                    "I just monitor the channel. Our merchant handles the deals.",
                    "Guard on the line here - want me to hand the radio to our trader?",
                },
            },
            {
                id = "dt_referral_default",
                tier = "fallback",
                lines = {
                    "I'm just keeping watch. Our merchant handles the deals.",
                    "Talk to our trader if you're looking to buy or sell.",
                },
            },
        },

        ["dt.trader.trade_choice"] = {
            {
                id = "dt_tch_guard",
                when = { role = "guard" },
                lines = {
                    "I'm looking to buy something.",
                    "You selling anything?",
                },
            },
            {
                id = "dt_tch_family",
                when = { bondClass = "family", isEstranged = false },
                lines = {
                    "Got anything set aside in your pack?",
                    "Let's see what you picked up on the road.",
                },
            },
            {
                id = "dt_tch_warm",
                when = { stance = "positive" },
                lines = {
                    "Mind showing me what you've got today?",
                    "Got anything good for trade?",
                },
            },
            {
                id = "dt_tch_neg",
                when = { stance = "negative" },
                lines = {
                    "Show me what you're selling.",
                    "Let me see what you have to trade.",
                },
            },
            {
                id = "dt_tch_default",
                tier = "fallback",
                lines = {
                    "I'd like to see what you're selling.",
                    "Got anything to trade?",
                },
            },
        },

        ["dt.trader.post_trade"] = {
            {
                id = "dt_pt_deal_family",
                when = { didTrade = true, bondClass = "family", isEstranged = false },
                lines = {
                    "Always happy to keep family stocked up. Need anything else before I pack up?",
                },
            },
            {
                id = "dt_pt_deal_grateful",
                when = { didTrade = true, feeling = "grateful" },
                lines = {
                    "Seriously, appreciate the fair trade - come back anytime and I'll look out for you.",
                },
            },
            {
                id = "dt_pt_deal_proud",
                when = { didTrade = true, feeling = "proud" },
                lines = {
                    "Now that's how business ought to be done. Need anything else from the pack?",
                },
            },
            {
                id = "dt_pt_deal_sad",
                when = { didTrade = true, feelingFamily = "vulnerable" },
                lines = {
                    "Appreciate it... every fair swap helps keep us going another day.",
                },
            },
            {
                id = "dt_pt_deal_warm",
                when = { didTrade = true, feelingFamily = "positive" },
                lines = {
                    "Pleasure doing business with you. Anything else while I've got the pack open?",
                    "Solid swap. Need anything else while we're stopped?",
                },
            },
            {
                id = "dt_pt_deal_neg",
                when = { didTrade = true, feelingFamily = "aversive" },
                lines = {
                    "There. Take your stuff. We done?",
                    "Done. Anything else, make it quick.",
                },
            },
            {
                id = "dt_pt_deal_def",
                when = { didTrade = true },
                lines = {
                    "Good deal. Anything else while we're here?",
                    "Fair trade. Need another look before I zip the pack?",
                },
            },
            {
                id = "dt_pt_nodeal_warm",
                when = { didTrade = false, stance = "positive" },
                lines = {
                    "No worries - let me know if you change your mind.",
                },
            },
            {
                id = "dt_pt_nodeal_neg",
                when = { didTrade = false, stance = "negative" },
                lines = {
                    "Don't waste my time if you aren't buying.",
                    "Nothing you want? Then move along.",
                },
            },
            {
                id = "dt_pt_default",
                tier = "fallback",
                lines = {
                    "Changed your mind? Just let me know if you need something.",
                },
            },
        },

        ["dt.trader.guard_referral"] = {
            {
                id = "dt_gr_radio_named_warm",
                when = { channel = "radio", revealName = true, stance = "positive", requiresTokens = { "target.name" } },
                lines = { "Copy - I'm just on watch. {target.name} is our merchant - I can pass the radio over." },
            },
            {
                id = "dt_gr_radio_named",
                when = { channel = "radio", revealName = true, requiresTokens = { "target.name" } },
                lines = { "Guard on watch here. {target.name} is our merchant - let me pass the mic." },
            },
            {
                id = "dt_gr_live_named_warm",
                when = { channel = "in_person", revealName = true, feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = { "Oh, I'm just keeping watch. {target.name} is the merchant - go talk to them if you want to buy something." },
            },
            {
                id = "dt_gr_live_named",
                when = { channel = "in_person", revealName = true, requiresTokens = { "target.name" } },
                lines = { "I'm just a guard. {target.name} is the merchant selling stuff - you should talk to {target.name}." },
            },
            {
                id = "dt_gr_radio_neg",
                when = { channel = "radio", stance = "negative" },
                lines = { "Wrong person on the mic. Wait if you want the merchant." },
            },
            {
                id = "dt_gr_radio_def",
                when = { channel = "radio" },
                lines = { "I just monitor the channel. Hold on, I'll see if our merchant wants to talk." },
            },
            {
                id = "dt_gr_live_neg",
                when = { feelingFamily = "aversive" },
                lines = { "Do I look like a shopkeeper? Go bother the merchant over there." },
            },
            {
                id = "dt_gr_default",
                tier = "fallback",
                lines = { "I just watch the perimeter. Talk to the merchant over there if you want to deal." },
            },
        },

        ["dt.trader.merchant_referral"] = {
            {
                id = "dt_mr_radio_named_warm",
                when = { channel = "radio", revealName = true, stance = "positive", requiresTokens = { "target.name" } },
                lines = { "That's {target.name} - keeping watch and monitoring the band for me." },
            },
            {
                id = "dt_mr_radio_named",
                when = { channel = "radio", revealName = true, requiresTokens = { "target.name" } },
                lines = { "{target.name} handles security and takes the radio when I'm busy." },
            },
            {
                id = "dt_mr_live_named_warm",
                when = { channel = "in_person", revealName = true, feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = { "That's {target.name} - keeps watch and watches my back out on the road." },
            },
            {
                id = "dt_mr_live_named",
                when = { channel = "in_person", revealName = true, requiresTokens = { "target.name" } },
                lines = { "{target.name} is guarding the caravan for me." },
            },
            {
                id = "dt_mr_radio_neg",
                when = { channel = "radio", stance = "negative" },
                lines = { "My guard covers the channel when I'm busy. Stick to business." },
            },
            {
                id = "dt_mr_radio_def",
                when = { channel = "radio" },
                lines = { "One of my guards watches the perimeter and covers the radio." },
            },
            {
                id = "dt_mr_live_neg",
                when = { feelingFamily = "aversive" },
                lines = { "My guard doesn't need to know you. Stick to trading." },
            },
            {
                id = "dt_mr_default",
                tier = "fallback",
                lines = { "One of my guards handles security." },
            },
        },

        ["dt.trader.radio_guard_pickup"] = {
            {
                id = "dt_rgp_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Hey {listener.vocative}, I'm on radio watch - hang tight, I'll hand the mic to our merchant.",
                    "Good hearing your voice, {listener.vocative}. Give me a second to pass the radio over.",
                },
            },
            {
                id = "dt_rgp_named_warm",
                when = { revealName = true, feelingFamily = "positive", requiresTokens = { "target.name" } },
                lines = {
                    "Hold on, I'm on watch right now - I'll pass the radio to {target.name}, our merchant.",
                    "Good catching you on the band - getting {target.name} on the line for you now.",
                },
            },
            {
                id = "dt_rgp_named",
                when = { revealName = true, requiresTokens = { "target.name" } },
                lines = { "This is the guard on watch. Hang on, {target.name} is the merchant - let me pass the mic." },
            },
            {
                id = "dt_rgp_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "What do you want? I'm not the merchant - wait a second.",
                    "Keep it short - I'm on security watch, not taking orders.",
                },
            },
            {
                id = "dt_rgp_default",
                tier = "fallback",
                lines = {
                    "I'm watching the perimeter right now. Hold on, I'll get the merchant.",
                    "Guard on the mic - stand by while I pass this to our trader.",
                },
            },
        },

        ["dt.trader.about_you_prompt"] = {
            {
                id = "dt_ay_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "You already know half my stories, {listener.vocative} - what else are you curious about?",
                    "Ask away, {listener.vocative}. Nothing to hide from you.",
                },
            },
            {
                id = "dt_ay_flirty",
                when = { feeling = "flirty" },
                lines = {
                    "Curious about me already? Go ahead - ask whatever you like.",
                },
            },
            {
                id = "dt_ay_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Sure thing - what do you want to know about me?",
                    "Always happy to chat with a straight shooter. Ask away.",
                },
            },
            {
                id = "dt_ay_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Depends on why you're asking. Make it quick.",
                    "Not big on sharing my life story with everyone on the road. What do you want?",
                },
            },
            {
                id = "dt_ay_default",
                tier = "fallback",
                lines = {
                    "What do you want to know about me?",
                    "Go ahead - ask what you want to know.",
                },
            },
        },

        ["dt.trader.identity_prompt"] = {
            {
                id = "dt_idp_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Very funny - you know who I am, {listener.vocative}.",
                    "Didn't forget my name already, did you?",
                },
            },
            {
                id = "dt_idp_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Slow down - tell me who you run with before asking for my name.",
                },
            },
            {
                id = "dt_idp_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Tell me your name first, and I'll gladly give you mine.",
                    "Fair swap - give me your name and I'll tell you who you're trading with.",
                },
            },
            {
                id = "dt_idp_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Names cost trust out here. Give me yours first.",
                    "Not handing out my name to strangers. Who's asking?",
                },
            },
            {
                id = "dt_idp_default",
                tier = "fallback",
                lines = {
                    "Who's asking? Tell me your name first.",
                    "Start with your name and I'll tell you mine.",
                },
            },
        },
    },
})
