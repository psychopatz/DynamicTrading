-- DynamicTrading radio rendezvous negotiation, refusal, arrival, and quota outcome dialogue pack.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice, pure ASCII).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    poolMeta = {
        ["dt.radio.signal_static"] = { feelingPolicy = "utility" },
    },
    pools = {
        ["dt.trader.rendezvous_quote"] = {
            {
                id = "dt_rv_quote_kin",
                when = { topic = "rv_quote_waived", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "dist", "eta" } },
                lines = {
                    "For you, {listener.vocative}? I'll make the detour - about {dist}m out, ETA {eta}, no minimum order. Say the word and I'll head over.",
                },
            },
            {
                id = "dt_rv_quote_waived",
                when = { topic = "rv_quote_waived", requiresTokens = { "dist", "eta" } },
                lines = {
                    "Since we know each other, I can swing by your spot - about {dist}m off my road, roughly {eta}. No minimum trade needed. Want me to head over?",
                    "Good to hear you on the band - about {dist}m out, ETA {eta}, and no minimum order for a friend. Say the word and I'll start walking.",
                },
            },
            {
                id = "dt_rv_quote_strike",
                when = { topic = "rv_quote_strike", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Last time you wasted my trip. I'm {dist}m out, roughly {eta} - if I walk over, you move at least ${quota} in trade or barter. Deal or not?",
                    "Not burning boot leather for nothing again. About {dist}m out, ETA {eta} - make it at least ${quota} in business and I'll come. You in?",
                },
            },
            {
                id = "dt_rv_quote_cautious_night",
                when = { topic = "rv_quote_cautious_night", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Roads are pitch dark out here - I'm about {dist}m away, ETA {eta}. Keep the yard clear and plan on at least ${quota} in trade or barter. Sound fair?",
                },
            },
            {
                id = "dt_rv_quote_cautious_storm",
                when = { topic = "rv_quote_cautious_storm", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Weather's ugly for a detour - about {dist}m out, ETA {eta}. Make it at least ${quota} in trade or barter and keep it quick. Want me to come?",
                },
            },
            {
                id = "dt_rv_quote_route_bound",
                when = { topic = "rv_quote_route_bound", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Pulling off schedule puts me behind - about {dist}m off my road, ETA {eta}. Commit to at least ${quota} in trade or barter to cover the haul?",
                },
            },
            {
                id = "dt_rv_quote_friendly",
                when = { topic = "rv_quote_friendly", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Happy to swing by - I'm about {dist}m away, roughly {eta}. Just plan on at least ${quota} in buying, selling, or barter so the walk pays off. Deal?",
                },
            },
            {
                id = "dt_rv_quote_warm",
                when = { feelingFamily = "positive", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Always glad to do business with you - about {dist}m out, ETA {eta}. Plan on at least ${quota} in trade or barter and I'll swing over.",
                },
            },
            {
                id = "dt_rv_quote_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "I'm {dist}m away, roughly {eta}. If I bother walking over, you're moving at least ${quota} in trade or barter. Yes or no?",
                },
            },
            {
                id = "dt_rv_quote_default",
                tier = "fallback",
                when = { requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "I can swing your way - about {dist}m out, ETA {eta}. Just make it at least ${quota} in trade or barter so it's worth the detour. Want me to head over?",
                    "Looks like about {dist}m off my route, roughly {eta}. If you can move at least ${quota} in gear or cash, I'll make the trip. Deal?",
                },
            },
        },

        ["dt.trader.rendezvous_refuse"] = {
            {
                id = "dt_rv_refuse_hostile",
                when = { topic = "rv_refuse_hostile" },
                lines = {
                    "Not a chance. Keep your distance and stay off my channel.",
                    "Walk into your yard after how things stand between us? Forget it.",
                },
            },
            {
                id = "dt_rv_refuse_negative",
                when = { topic = "rv_refuse_negative" },
                lines = {
                    "We're not on good enough terms for me to haul my pack off the highway for you. Catch us in town and square things up first.",
                    "No deal - I don't detour for folks I'm already uneasy about. Earn back some goodwill in town first.",
                },
            },
            {
                id = "dt_rv_refuse_cooldown",
                when = { topic = "rv_refuse_cooldown" },
                lines = {
                    "Last time you dragged my crew out there for nothing. Find us on the road if you actually want to trade.",
                    "Not falling for another dead-end walk so soon. Give it a day or meet us in town.",
                },
            },
            {
                id = "dt_rv_refuse_distrust",
                when = { topic = "rv_refuse_distrust" },
                lines = {
                    "Word on the road says you waste traders' time. I'm not pulling off my route for you.",
                    "Heard you left another outfit standing in the dirt. I'll stick to my route.",
                },
            },
            {
                id = "dt_rv_refuse_too_far",
                when = { topic = "rv_refuse_too_far" },
                lines = {
                    "You're way too far off our road right now. Hail us again when we're closer.",
                    "That's too long a hike off my route. Catch me when I'm working your side of the county.",
                },
            },
            {
                id = "dt_rv_refuse_busy",
                when = { topic = "rv_refuse_busy" },
                lines = {
                    "Already on a run for another buyer right now - hail me again once I wrap this up.",
                },
            },
            {
                id = "dt_rv_refuse_already",
                when = { topic = "rv_refuse_already" },
                lines = {
                    "Already heading your way - sit tight and check your map.",
                },
            },
            {
                id = "dt_rv_refuse_low_trust",
                when = { topic = "rv_refuse_low_trust" },
                lines = {
                    "Don't know you well enough to walk off the highway into your yard. Catch us in town first.",
                    "Can't justify pulling off my route for a stranger right now. Meet us down the road.",
                },
            },
            {
                id = "dt_rv_refuse_dead_channel",
                tier = "override",
                when = { topic = "rv_refuse_dead_channel" },
                lines = {
                    "*static* ...no signal on this frequency.",
                    "*dead air* ...nothing coming back on this band.",
                },
            },
            {
                id = "dt_rv_refuse_signal_lost",
                tier = "override",
                when = { topic = "rv_refuse_signal_lost" },
                lines = {
                    "Static's too thick to lock a route right now - hail me again once we're back in range.",
                    "Too much interference to plot your coordinates - try this frequency again in a bit.",
                },
            },
            {
                id = "dt_rv_refuse_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Sorry, {listener.vocative} - I really can't break off the route right now. Catch me when I pass closer.",
                },
            },
            {
                id = "dt_rv_refuse_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Wish I could swing by right now, friend, but I'm tied up on this run. Try me again later.",
                },
            },
            {
                id = "dt_rv_refuse_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "No. I'm not going out of my way for you.",
                },
            },
            {
                id = "dt_rv_refuse_default",
                tier = "fallback",
                lines = {
                    "Can't swing your way right now - catch us on the road.",
                },
            },
        },

        ["dt.trader.rendezvous_accept"] = {
            {
                id = "dt_rv_accept_kin",
                when = { topic = "rv_accept_waived", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "dist", "eta" } },
                lines = {
                    "On my way, {listener.vocative} (~{dist}m, ETA {eta}). Keep the porch light on.",
                },
            },
            {
                id = "dt_rv_accept_waived",
                when = { topic = "rv_accept_waived", requiresTokens = { "dist", "eta" } },
                lines = {
                    "Copy that - plotting a course to your coordinates now (~{dist}m, ETA {eta}). Keep the radio handy.",
                    "You got it - heading your way now (~{dist}m, ETA {eta}). See you soon.",
                },
            },
            {
                id = "dt_rv_accept_warm",
                when = { feelingFamily = "positive", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Sounds great - heading your way now (~{dist}m, ETA {eta}). We'll aim for at least ${quota} in trade or barter when I arrive.",
                },
            },
            {
                id = "dt_rv_accept_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Fine - walking over now (~{dist}m, ETA {eta}). Have at least ${quota} worth of trade ready and don't waste my time.",
                },
            },
            {
                id = "dt_rv_accept_quota",
                when = { topic = "rv_accept_quota", requiresTokens = { "quota", "dist", "eta" } },
                lines = {
                    "Deal - plotting a course to your spot now (~{dist}m, ETA {eta}). Have at least ${quota} worth of trade or barter ready when I get there.",
                    "Copy that - heading your way (~{dist}m, ETA {eta}). Remember our ${quota} minimum in trade or barter.",
                },
            },
            {
                id = "dt_rv_accept_default",
                tier = "fallback",
                lines = {
                    "Copy that - heading your way now. Watch your map.",
                },
            },
        },

        ["dt.trader.rendezvous_decline"] = {
            {
                id = "dt_rv_decline_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "No worries, {listener.vocative} - holler whenever you need a hand.",
                },
            },
            {
                id = "dt_rv_decline_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "No hard feelings - catch me down the road when you're ready to deal.",
                    "Fair enough. Keep my frequency saved if you change your mind.",
                },
            },
            {
                id = "dt_rv_decline_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Fine by me - saves my boots.",
                    "Suit yourself. Don't tie up the band if you're not buying.",
                },
            },
            {
                id = "dt_rv_decline_default",
                tier = "fallback",
                lines = {
                    "Fair enough - I'll stay on my route. Hail me if you change your mind.",
                    "Understood. Catch us at the next stop if you need supplies.",
                },
            },
        },

        ["dt.trader.rendezvous_arrival"] = {
            {
                id = "dt_rv_arrival_kin",
                when = { topic = "rv_arrival_waived", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Made it over safe, {listener.vocative}. Let's open the packs and see what you need.",
                },
            },
            {
                id = "dt_rv_arrival_waived",
                when = { topic = "rv_arrival_waived" },
                lines = {
                    "Made it to your spot right on time. Let's open the packs and see what you need.",
                    "Good seeing you in person - haul wasn't bad. Ready to look over my stock?",
                },
            },
            {
                id = "dt_rv_arrival_warm",
                when = { feelingFamily = "positive", requiresTokens = { "quota" } },
                lines = {
                    "Good to see you in person - let's move at least ${quota} in gear or barter like we planned and make the trip worthwhile.",
                },
            },
            {
                id = "dt_rv_arrival_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "quota" } },
                lines = {
                    "I walked all this way, so let's keep it moving - at least ${quota} in trade or barter like you promised.",
                },
            },
            {
                id = "dt_rv_arrival_quota",
                when = { topic = "rv_arrival_quota", requiresTokens = { "quota" } },
                lines = {
                    "Made it to your spot. Let's move at least ${quota} in trade or barter like we agreed so the walk pays off.",
                    "Here as promised. Open the packs whenever you're ready - remember we agreed on at least ${quota} in business.",
                },
            },
            {
                id = "dt_rv_arrival_default",
                tier = "fallback",
                lines = {
                    "Made the detour - let's do some business while the road's quiet.",
                },
            },
        },

        ["dt.trader.rendezvous_intercept"] = {
            {
                id = "dt_rv_intercept_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "saved_dist" } },
                lines = {
                    "Look who walked out to meet me - saved me about {saved_dist}m of hauling, {listener.vocative}. Let's open the packs right here.",
                    "Didn't expect you halfway down the road, {listener.vocative} - saves me {saved_dist}m of boot leather. Let's trade right here.",
                },
            },
            {
                id = "dt_rv_intercept_waived",
                when = { topic = "rv_intercept_waived", requiresTokens = { "saved_dist" } },
                lines = {
                    "Good call meeting me out here - saved me about {saved_dist}m of hauling. Let's trade right here while the road's quiet.",
                    "Appreciate you walking out to meet me - saves me {saved_dist}m off my boots. Open the packs whenever you're ready.",
                },
            },
            {
                id = "dt_rv_intercept_reduced_warm",
                when = { topic = "rv_intercept_reduced", feelingFamily = "positive", requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "Didn't expect you to come meet me halfway! Saved me about {saved_dist}m of hauling - let's call it ${quota} minimum instead and open the packs right here.",
                    "You just saved my crew {saved_dist}m on foot, friend. Fair's fair - let's drop the minimum to ${quota} and trade right here.",
                },
            },
            {
                id = "dt_rv_intercept_reduced_aversive",
                when = { topic = "rv_intercept_reduced", feelingFamily = "aversive", requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "You're the one from the radio? Good - saves my boots {saved_dist}m. Move at least ${quota} right here and I'll get back on my route.",
                    "At least you walked out to save me {saved_dist}m of the haul. Let's call it ${quota} minimum right here and keep it quick.",
                },
            },
            {
                id = "dt_rv_intercept_reduced",
                when = { topic = "rv_intercept_reduced", requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "Didn't expect you to meet me on the road - saved me about {saved_dist}m of hauling. Let's trim the minimum down to ${quota} and trade right here.",
                    "Good thinking cutting the walk short by {saved_dist}m. I'll knock our minimum down to ${quota} - let's open the packs right here.",
                },
            },
            {
                id = "dt_rv_intercept_quota_warm",
                when = { feelingFamily = "positive", requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "Glad you caught me on the road - saves me about {saved_dist}m. Move at least ${quota} in trade or barter right here and we're square.",
                },
            },
            {
                id = "dt_rv_intercept_quota_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "Saves me walking the last {saved_dist}m. Let's do at least ${quota} in business right here so I can get moving again.",
                },
            },
            {
                id = "dt_rv_intercept_default",
                tier = "fallback",
                when = { requiresTokens = { "saved_dist", "quota" } },
                lines = {
                    "Good call meeting me on the road - saved me about {saved_dist}m. Let's handle our ${quota} in trade or barter right here.",
                    "Saved me the last {saved_dist}m of the haul. Let's open the packs right here and move at least ${quota} in business.",
                },
            },
        },

        ["dt.trader.rendezvous_progress"] = {
            {
                id = "dt_rv_prog_kin",
                when = { topic = "rv_prog_generous", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "fulfilled" } },
                lines = {
                    "${fulfilled} in one stop, {listener.vocative}? You always look out for me - anytime you call, I'm there.",
                },
            },
            {
                id = "dt_rv_prog_generous",
                when = { topic = "rv_prog_generous", requiresTokens = { "fulfilled" } },
                lines = {
                    "${fulfilled} in business? Now that's worth every step of the detour - I won't forget how solid you trade.",
                    "You went way past what I asked - ${fulfilled} moved in one stop! Anytime you hail me, I'm listening.",
                },
            },
            {
                id = "dt_rv_prog_fulfilled_warm",
                when = { topic = "rv_prog_fulfilled", feelingFamily = "positive", requiresTokens = { "fulfilled" } },
                lines = {
                    "Always a pleasure trading with you - ${fulfilled} more than pays for the detour.",
                },
            },
            {
                id = "dt_rv_prog_fulfilled",
                when = { topic = "rv_prog_fulfilled", requiresTokens = { "fulfilled" } },
                lines = {
                    "Solid business - ${fulfilled} in trade covers the detour nicely. Pleasure dealing with you.",
                    "That squares up our detour - appreciate you keeping your word out here.",
                },
            },
            {
                id = "dt_rv_prog_partial",
                when = { topic = "rv_prog_partial", requiresTokens = { "remaining" } },
                lines = {
                    "Good start - still about ${remaining} short of the trade volume we agreed on for the detour.",
                    "Appreciate that, though we're still around ${remaining} shy of what I walked out here for.",
                },
            },
            {
                id = "dt_rv_prog_shortfall",
                when = { topic = "rv_prog_shortfall", requiresTokens = { "quota" } },
                lines = {
                    "Look, I know you traded a little, but it didn't hit the ${quota} we shook on. Next time make sure the trip's worth it.",
                },
            },
            {
                id = "dt_rv_prog_wasted",
                when = { topic = "rv_prog_wasted" },
                lines = {
                    "You dragged me off the highway for nothing? Don't expect me to answer next time you call.",
                },
            },
            {
                id = "dt_rv_prog_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "We're squared up for now. Don't make me regret answering next time.",
                },
            },
            {
                id = "dt_rv_prog_default",
                tier = "fallback",
                lines = {
                    "Appreciate the business - safe travels out here.",
                },
            },
        },

        ["dt.trader.rendezvous_bid_accepted"] = {
            {
                id = "dt_rv_bid_acc_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "fee" } },
                lines = {
                    "Alright, {listener.vocative} - have ${fee} cash ready when I pull up. Heading your way now.",
                    "Fair enough, {listener.vocative}. Keep ${fee} on hand for the haul and I'll swing right over.",
                },
            },
            {
                id = "dt_rv_bid_acc_warm",
                when = { feelingFamily = "positive", requiresTokens = { "fee" } },
                lines = {
                    "You've got a deal - have ${fee} cash ready when I get there, and I'll turn the caravan your way.",
                    "That covers the haul nicely. Keep ${fee} on hand when I pull up - on my way.",
                },
            },
            {
                id = "dt_rv_bid_acc_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "fee" } },
                lines = {
                    "Money talks. Have ${fee} cash in hand when I arrive - don't try any funny business.",
                    "Fine - turning your way for ${fee}. Better actually have the bills on you when I get there.",
                },
            },
            {
                id = "dt_rv_bid_acc_default",
                tier = "fallback",
                when = { requiresTokens = { "fee" } },
                lines = {
                    "Money talks. Have ${fee} cash ready when I pull up - heading your way now.",
                    "Deal - plotting a course to your spot now. Have ${fee} cash in hand when I arrive.",
                },
            },
        },

        ["dt.trader.rendezvous_bid_haggle"] = {
            {
                id = "dt_rv_bid_hag_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "fee" } },
                lines = {
                    "For you, {listener.vocative}, I'll come down to ${fee} cash on arrival. Deal?",
                    "Alright, {listener.vocative} - ${fee} when I pull up, not a dollar less.",
                },
            },
            {
                id = "dt_rv_bid_hag_warm",
                when = { feelingFamily = "positive", requiresTokens = { "fee" } },
                lines = {
                    "Fair enough, friend - I can trim the travel fee down to ${fee} cash on arrival. Deal?",
                    "Tell you what, make it ${fee} when I get there and I'll head over.",
                },
            },
            {
                id = "dt_rv_bid_hag_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "fee" } },
                lines = {
                    "I'll bend to ${fee} and not a cent lower. Take it or catch us on the road.",
                    "${fee} cash on arrival - final number.",
                },
            },
            {
                id = "dt_rv_bid_hag_default",
                tier = "fallback",
                when = { requiresTokens = { "fee" } },
                lines = {
                    "Alright, I can come down to ${fee} cash when I pull up. Deal or not?",
                    "Meet me at ${fee} cash on arrival and I'll turn the caravan your way.",
                },
            },
        },

        ["dt.trader.rv_call_approaching"] = {
            {
                id = "dt_rv_call_app_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "dist" } },
                lines = {
                    "Almost there, {listener.vocative} - about {dist}m down the road from your spot. Everything clear out front?",
                },
            },
            {
                id = "dt_rv_call_app_warm",
                when = { feelingFamily = "positive", requiresTokens = { "dist" } },
                lines = {
                    "Coming up the road toward your coordinates - roughly {dist}m out. Yard clear for us to pull up?",
                    "Nearly at your spot, friend - about {dist}m away now. Want us to come straight in or meet on the road?",
                },
            },
            {
                id = "dt_rv_call_app_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "dist" } },
                lines = {
                    "About {dist}m from your coordinates. Keep the street clear and have your end ready when I get there.",
                },
            },
            {
                id = "dt_rv_call_app_default",
                tier = "fallback",
                when = { requiresTokens = { "dist" } },
                lines = {
                    "Coming up the road toward your spot - about {dist}m out. Area clear for us to pull in?",
                    "Heads up on the band - we're roughly {dist}m from your coordinates. Still good to meet?",
                },
            },
        },

        ["dt.trader.rv_call_arrived"] = {
            {
                id = "dt_rv_call_arr_kin",
                when = { topic = "rv_call_arr_waived", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Made it outside your spot, {listener.vocative}. Step out whenever you're ready and we'll open the packs.",
                },
            },
            {
                id = "dt_rv_call_arr_fee",
                when = { topic = "rv_call_arr_fee", requiresTokens = { "fee" } },
                lines = {
                    "Right outside your coordinates with the packs ready. Bring the ${fee} cash we shook on and come meet us.",
                    "Pulled up to your spot like we agreed. Have that ${fee} ready and step on out before we roll out.",
                },
            },
            {
                id = "dt_rv_call_arr_quota",
                when = { topic = "rv_call_arr_quota", requiresTokens = { "quota" } },
                lines = {
                    "We're right outside your coordinates - packs are ready. Come meet us for that ${quota} in business before we move on.",
                    "Made it to your spot. Step out when you're ready - remember we agreed on at least ${quota} in trade or barter.",
                },
            },
            {
                id = "dt_rv_call_arr_waived",
                when = { topic = "rv_call_arr_waived" },
                lines = {
                    "We're right outside your coordinates with the packs open. Come meet us before we get back on the road.",
                    "Made it to your spot - step out whenever you're ready to browse.",
                },
            },
            {
                id = "dt_rv_call_arr_default",
                tier = "fallback",
                lines = {
                    "We're right outside your coordinates - come meet us before we roll out.",
                },
            },
        },

        ["dt.trader.rv_intel_route"] = {
            {
                id = "dt_rv_intel_kin_both",
                when = { topic = "loc_and_dest", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "loc", "dest" } },
                lines = {
                    "I'm {loc} right now, {listener.vocative}, heading toward {dest} - catch us along that stretch if you can.",
                },
            },
            {
                id = "dt_rv_intel_warm_both",
                when = { topic = "loc_and_dest", feelingFamily = "positive", requiresTokens = { "loc", "dest" } },
                lines = {
                    "We're passing {loc} on our way toward {dest}, friend - flag us down on the highway if you're nearby.",
                    "Right now I'm {loc}, rolling toward {dest}. Always glad to meet you along the road.",
                },
            },
            {
                id = "dt_rv_intel_aversive_both",
                when = { topic = "loc_and_dest", feelingFamily = "aversive", requiresTokens = { "loc", "dest" } },
                lines = {
                    "I'm {loc}, moving toward {dest}. Catch up yourself if you want to deal.",
                },
            },
            {
                id = "dt_rv_intel_loc_and_dest",
                when = { topic = "loc_and_dest", requiresTokens = { "loc", "dest" } },
                lines = {
                    "I'm {loc} headed toward {dest} - you can catch us on the road.",
                    "Currently {loc}, working my way toward {dest} if you want to meet up.",
                },
            },
            {
                id = "dt_rv_intel_dest_only",
                when = { topic = "dest_only", requiresTokens = { "dest" } },
                lines = {
                    "Headed toward {dest} right now if you want to catch us on the road.",
                    "Rolling toward {dest} on this leg - meet us along the way if you need stock.",
                },
            },
            {
                id = "dt_rv_intel_loc_only",
                when = { topic = "loc_only", requiresTokens = { "loc" } },
                lines = {
                    "I'm {loc} right now if you want to catch up.",
                    "Stopping around {loc} at the moment if you're close enough to walk over.",
                },
            },
            {
                id = "dt_rv_intel_route_default",
                tier = "fallback",
                lines = {
                    "You can still catch us out on the road.",
                    "Keep an eye on the highway and flag us down when we pass through.",
                },
            },
        },

        ["dt.trader.rv_intel_bid"] = {
            {
                id = "dt_rv_intel_bid_kin",
                when = { topic = "cash_only", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "bid" } },
                lines = {
                    "Have ${bid} ready when I pull up, {listener.vocative}, and I'll bend the route for you.",
                },
            },
            {
                id = "dt_rv_intel_bid_warm",
                when = { topic = "cash_only", feelingFamily = "positive", requiresTokens = { "bid" } },
                lines = {
                    "Tell you what, friend - promise ${bid} cash on arrival and I'll make the detour work.",
                    "For you, ${bid} cash in hand when I roll in covers the extra miles.",
                },
            },
            {
                id = "dt_rv_intel_bid_aversive",
                when = { topic = "cash_only", feelingFamily = "aversive", requiresTokens = { "bid" } },
                lines = {
                    "Unless you've got ${bid} cash waiting when I get there, I'm not turning around.",
                },
            },
            {
                id = "dt_rv_intel_bid_outbid",
                when = { topic = "outbid", requiresTokens = { "bid" } },
                lines = {
                    "Or put up at least ${bid} cash on arrival to outbid my current buyer.",
                    "Beat my current buyer with ${bid} cash on arrival and I'll head to your spot instead.",
                },
            },
            {
                id = "dt_rv_intel_bid_wanted",
                when = { topic = "wanted_item", requiresTokens = { "bid", "wanted_item" } },
                lines = {
                    "Or promise ${bid} cash on arrival (or {wanted_item} waiting for me) and I'll swing over.",
                    "Have ${bid} cash or {wanted_item} ready when I pull up and I'll make the detour.",
                },
            },
            {
                id = "dt_rv_intel_bid_cash",
                when = { topic = "cash_only", requiresTokens = { "bid" } },
                lines = {
                    "Or promise ${bid} cash in hand when I pull up to make the detour worth my while.",
                    "Line up ${bid} cash on arrival and I'll pull off my route for you.",
                },
            },
            {
                id = "dt_rv_intel_bid_default",
                tier = "fallback",
                lines = {
                    "Put up enough cash on arrival and I can make the detour worth my while.",
                    "Make the detour worth the shoe leather and I'll swing your way.",
                },
            },
        },

        ["dt.radio.signal_static"] = {
            {
                id = "dt_signal_static_default",
                tier = "fallback",
                lines = {
                    "...*kssht*... copy?",
                    "*static* ...signal's breaking up.",
                    "...*crackle*... you still on this band?",
                    "*kssht* ...barely reading you.",
                },
            },
        },
    },
})

return true
