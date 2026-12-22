-- Closed-end interactive trader social & haggle story backed by DialogueStories.
-- One blueprint serves Player-initiated, NPC-initiated, and NPC-NPC autonomous
-- exchanges with bounded ActorSocialAuthority effects.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

Stories.Define({
    id = "dt.trader.social_exchange",
    owner = "DynamicTrading",
    maxDepth = 2,
    trigger = { intent = "GREET", subject = "TRADE" },
    cooldownMs = 120000,

    opening = {
        {
            id = "dt_story_open_warm",
            when = { stance = "positive" },
            lines = {
                "Good to see a friendly face on the road. Looking to trade or catching your breath?",
                "Glad you stopped by. Ready to look at stock or just swap news?",
            },
        },
        {
            id = "dt_story_open_guarded",
            when = { stance = "negative" },
            lines = {
                "Keep your hands where I can see them. Here to trade or waste my daylight?",
            },
        },
        {
            id = "dt_story_open_material",
            when = { personalityMaterialism = "high" },
            lines = {
                "Stock's moving fast this week - hope you brought something worth bartering.",
            },
        },
        {
            id = "dt_story_open_default",
            tier = "fallback",
            lines = {
                "Road's been rough, but I've still got gear to move. What are you after?",
            },
        },
    },

    choices = {
        {
            id = "fair_deal",
            label = "Respect their work - offer fair barter",
            say = { "Long as the gear's solid, I'm happy to pay a fair price. Rough roads out there." },
            aiBias = { compassion = 2, sociability = 1, friend = 2, forthcoming = 2, aggression = -1 },
            replies = {
                {
                    id = "dt_story_fair_warm",
                    when = { stance = "positive" },
                    lines = { "Appreciate a straight shooter. I'll knock a little off the top for you." },
                    effects = { approval = 3, respect = 2, familiarity = 2, tradeDiscount = 5 },
                    action = "trade",
                    done = true,
                },
                {
                    id = "dt_story_fair_material",
                    when = { personalityMaterialism = "high" },
                    lines = { "Fair pay's my favorite kind of talk. Let's see what you're carrying." },
                    effects = { approval = 2, respect = 2, familiarity = 1 },
                    action = "trade",
                    done = true,
                },
                {
                    id = "dt_story_fair_default",
                    tier = "fallback",
                    lines = { "Good to hear. Take a look at what I've got." },
                    effects = { approval = 1, familiarity = 1 },
                    action = "trade",
                    done = true,
                },
            },
        },
        {
            id = "haggle_firm",
            label = "Haggle firmly - drive a sharp bargain",
            say = { "I know what supplies are worth out here. Cut the padding and give me real numbers." },
            aiBias = { materialism = 2, bravery = 1, aggression = 1 },
            replies = {
                {
                    id = "dt_story_haggle_material",
                    when = { personalityMaterialism = "high" },
                    lines = { "Hah - sharp eye. I respect someone who knows the market. Let's talk numbers." },
                    effects = { respect = 3, familiarity = 1, tradeDiscount = 3 },
                    action = "trade",
                    done = true,
                },
                {
                    id = "dt_story_haggle_warm",
                    when = { stance = "positive" },
                    lines = { "Easy - I'm not trying to fleece you, just trying to stay fed like everyone else." },
                    effects = { approval = -1, respect = 1 },
                    action = "trade",
                    done = true,
                },
                {
                    id = "dt_story_haggle_default",
                    tier = "fallback",
                    lines = { "Alright, alright - let's see if we can meet in the middle." },
                    effects = { respect = 1 },
                    action = "trade",
                    done = true,
                },
            },
        },
        {
            id = "road_intel",
            label = "Swap road intel first",
            say = { "Before we open bags - anything nasty on the roads you came through?" },
            aiBias = { loyalty = 1, sociability = 2, forthcoming = 2 },
            replies = {
                {
                    id = "dt_story_intel_brave",
                    when = { personalityBravery = "high" },
                    lines = { "Smart to ask first. Keep off the main strip - dead are thicker there since yesterday." },
                    effects = { respect = 2, approval = 1, familiarity = 2 },
                    action = "trade",
                    done = true,
                },
                {
                    id = "dt_story_intel_default",
                    tier = "fallback",
                    lines = { "Quiet enough if you stick to the back lanes. Anyway, want to see my stock?" },
                    effects = { familiarity = 2 },
                    action = "trade",
                    done = true,
                },
            },
        },
        {
            id = "accuse_gouging",
            label = "Call out their prices as a rip-off",
            say = { "Half the traders on these roads are vultures charging double for scrap." },
            aiBias = { aggression = 3, rival = 2, compassion = -2, stressed = 1 },
            replies = {
                {
                    id = "dt_story_accuse_hostile",
                    when = { stance = "negative" },
                    lines = { "Don't like my prices, walk your own road and scavenge it yourself." },
                    effects = { approval = -4, respect = -1, morale = -2, tradeMarkup = 5 },
                    choices = {
                        {
                            id = "apologize_trader",
                            label = "Walk it back - keep trade open",
                            say = { "Alright, that was out of line. Been a long week - let's just trade." },
                            aiBias = { forgiveness = 2, compassion = 1 },
                            replies = {
                                {
                                    id = "dt_story_apology_ok",
                                    tier = "fallback",
                                    lines = { "Fine. Keep it civil and we've got no problem." },
                                    effects = { approval = 2, respect = 1 },
                                    action = "trade",
                                    done = true,
                                },
                            },
                        },
                        {
                            id = "walk_away_clash",
                            label = "Double down and walk off",
                            say = { "Keep your overpriced junk. Plenty of other folks willing to deal." },
                            aiBias = { aggression = 2, rival = 2, forgiveness = -1 },
                            replies = {
                                {
                                    id = "dt_story_walk_off",
                                    tier = "fallback",
                                    lines = { "Get moving then. Don't bother flagging me down next time." },
                                    effects = { approval = -5, morale = -3 },
                                    action = "walk_away",
                                    done = true,
                                },
                            },
                        },
                    },
                },
                {
                    id = "dt_story_accuse_material",
                    when = { personalityMaterialism = "high" },
                    lines = { "Risking my neck to haul this across county lines ain't free. Take it or leave it." },
                    effects = { approval = -3, tradeMarkup = 5 },
                    done = true,
                },
                {
                    id = "dt_story_accuse_default",
                    tier = "fallback",
                    lines = { "Nobody's forcing you to buy. Look or move along." },
                    effects = { approval = -2, tradeMarkup = 3 },
                    done = true,
                },
            },
        },
    },
})
