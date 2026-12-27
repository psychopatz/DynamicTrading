-- DynamicTrading radio rendezvous negotiation, refusal, arrival, and quota outcome dialogue pack.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice, pure ASCII).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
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
    },
})

return true
