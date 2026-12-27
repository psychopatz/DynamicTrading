-- Closed-end interactive trader social, haggle, and market negotiation stories
-- backed by PsychopatzCore.ConvoEngine.DialogueStories.
-- One blueprint serves Player-initiated, NPC-initiated, and NPC-NPC autonomous
-- exchanges with bounded ActorSocialAuthority effects, >= 3 choices at every
-- branch, and kinship/bond awareness.

local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"

Stories.Define({
    id = "dt.trader.social_exchange",
    owner = "DynamicTrading",
    maxDepth = 2,
    trigger = { intent = "GREET", subject = "TRADE" },
    cooldownMs = 120000,

    opening = {
        {
            id = "dt_story_open_family",
            when = { bondClass = "family", isEstranged = false },
            lines = {
                "Hey {listener.vocative} - glad to see family still breathing! Need gear from the pack or just catching your breath?",
                "You don't have to stand in line like a stranger. What can I pull from the stock for you?",
            },
        },
        {
            id = "dt_story_open_lover",
            when = { relBond = { "lover", "spouse" } },
            lines = {
                "Best sight on the highway all week. Want to look over what I saved for you, love?",
            },
        },
        {
            id = "dt_story_open_estranged",
            when = { bondClass = "family", isEstranged = true },
            lines = {
                "Save the family talk - business is business. Here to trade or not?",
            },
        },
        {
            id = "dt_story_open_grateful",
            when = { feeling = "grateful" },
            lines = {
                "Still remember how you came through for me - pack's open and I'll treat you right today.",
            },
        },
        {
            id = "dt_story_open_afraid",
            when = { feeling = "afraid" },
            lines = {
                "Keep your voice down - roads felt hot coming in. Let's make our swap fast.",
            },
        },
        {
            id = "dt_story_open_warm",
            when = { feelingFamily = "positive" },
            lines = {
                "Good to see a friendly face on the road. Looking to trade or catching your breath?",
                "Glad you stopped by. Ready to look at stock or just swap news?",
            },
        },
        {
            id = "dt_story_open_guarded",
            when = { feelingFamily = "aversive" },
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
            label = "Long as the gear's solid, I'm happy to pay a fair price. Rough roads out there.",
            say = {
                "Long as the gear's solid, I'm happy to pay a fair price. Rough roads out there.",
                "You haul supplies through this mess, you earn your cut. Let's make a fair deal.",
            },
            aiBias = { compassion = 2, sociability = 1, friend = 2, family = 3, lover = 3, forthcoming = 2, happy = 2, grateful = 3, aggression = -1 },
            replies = {
                {
                    id = "dt_story_fair_kin",
                    when = { bondClass = { "family", "lover" }, isEstranged = false },
                    lines = { "Always look out for our own. I'll knock extra off the price for you." },
                    effects = { approval = 3, respect = 2, familiarity = 2, tradeDiscount = 8 },
                    action = "trade",
                    done = true,
                },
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
            label = "[Haggle] I know what supplies are worth out here. Cut the padding and give me real numbers.",
            say = {
                "I know what supplies are worth out here. Cut the padding and give me real numbers.",
                "Skip the tourist markup and give me honest numbers.",
            },
            aiBias = { materialism = 2, bravery = 1, aggression = 1, tactical = 1, proud = 2, suspicious = 2 },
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
            label = "Before we open bags - anything nasty on the roads you came through?",
            say = {
                "Before we open bags - anything nasty on the roads you came through?",
                "How's the highway looking? Tell me what you saw before we deal.",
            },
            aiBias = { loyalty = 1, sociability = 2, forthcoming = 2, caution = 1 },
            replies = {
                {
                    id = "dt_story_intel_brave",
                    when = { personalityBravery = "high" },
                    lines = { "Smart to ask first. Keep off the main strip - dead are thicker there since yesterday." },
                    effects = { respect = 2, approval = 1, familiarity = 2 },
                    action = "share_gossip",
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
            label = "Half the traders on these roads are vultures charging double for scrap.",
            say = {
                "Half the traders on these roads are vultures charging double for scrap.",
                "These prices are highway robbery without the gun.",
            },
            aiBias = { aggression = 3, rival = 2, nemesis = 3, compassion = -2, stressed = 1 },
            replies = {
                {
                    id = "dt_story_accuse_hostile",
                    when = { stance = "negative" },
                    lines = { "Don't like my prices, walk your own road and scavenge it yourself." },
                    effects = { approval = -4, respect = -1, morale = -2, tradeMarkup = 5 },
                    choices = {
                        {
                            id = "apologize_trader",
                            label = "[Apologize] Alright, that was out of line. Been a long week - let's just trade.",
                            say = { "Alright, that was out of line. Been a long week - let's just trade." },
                            aiBias = { forgiveness = 2, compassion = 1, friend = 1 },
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
                            id = "pragmatic_look_anyway",
                            label = "[Firm] Skip the lecture. Open the pack and let the gear speak for itself.",
                            say = { "Skip the lecture. Open the pack and let the gear speak for itself." },
                            aiBias = { tactical = 2, materialism = 2, caution = 1 },
                            replies = {
                                {
                                    id = "dt_story_prag_ok",
                                    tier = "fallback",
                                    lines = { "Look all you want. Prices stay where they are." },
                                    effects = { respect = 1 },
                                    action = "trade",
                                    done = true,
                                },
                            },
                        },
                        {
                            id = "walk_away_clash",
                            label = "[Dismiss] Keep your overpriced junk. Plenty of other folks willing to deal.",
                            say = { "Keep your overpriced junk. Plenty of other folks willing to deal." },
                            aiBias = { aggression = 2, rival = 2, nemesis = 2, forgiveness = -1 },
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

-- ============================================================================
-- 2. TRADER MARKET & SUPPLY NEGOTIATION (3-choice closed-end branching story)
-- ============================================================================
Stories.Define({
    id = "dt.trader.market_negotiation",
    owner = "DynamicTrading",
    maxDepth = 2,
    trigger = { intent = "QUESTION", subject = "MARKET_RUMOR" },
    cooldownMs = 120000,

    endings = {
        deal_locked = {
            lines = { "Good doing business. Keep my frequency handy." },
            effects = { approval = 2, respect = 2, familiarity = 2 },
            action = "trade",
        },
        route_note = {
            lines = { "I'll remember you next time I'm hauling through this stretch." },
            effects = { familiarity = 2, trust = 1 },
        },
    },

    opening = {
        {
            id = "dt_mkt_open_warm",
            when = { stance = "positive" },
            lines = {
                "Market's been shifting fast this week - shortages in one town, surplus in the next. Want the full picture?",
            },
        },
        {
            id = "dt_mkt_open_neg",
            when = { stance = "negative" },
            lines = {
                "Prices go up when the roads turn red. You buying, selling, or just fishing for free tips?",
            },
        },
        {
            id = "dt_mkt_open_default",
            tier = "fallback",
            lines = {
                "Supply lines are tight right now, which means good trades if you know what folks are desperate for.",
            },
        },
    },

    choices = {
        {
            id = "mkt_offer_supply",
            label = "[Offer] Tell me what's running short and I'll keep an eye out on my runs.",
            say = {
                "Tell me what's running short and I'll keep an eye out on my runs.",
                "If folks are paying extra for certain gear, point me at the shortlist.",
            },
            aiBias = { materialism = 2, sociability = 2, friend = 2, forthcoming = 2 },
            replies = {
                {
                    id = "dt_mkt_sup_warm",
                    when = { stance = "positive" },
                    lines = { "Now you're talking like a partner. Bring me clean stock and I'll cut you a better margin." },
                    effects = { approval = 2, respect = 2, tradeDiscount = 4 },
                    choices = {
                        {
                            id = "mkt_open_pack_now",
                            label = "Might already have some of it in my bag. Let's look.",
                            say = { "Might already have some of it in my bag. Let's look." },
                            aiBias = { materialism = 2, forthcoming = 1 },
                            replies = {
                                { id = "dt_mkt_now_ok", tier = "fallback", lines = { "Pack's open - show me what you brought." }, ["goto"] = "deal_locked" },
                            },
                        },
                        {
                            id = "mkt_summon_later",
                            label = "Swing by our spot on your next loop - we'll have a haul ready.",
                            say = { "Swing by our spot on your next loop - we'll have a haul ready." },
                            aiBias = { loyalty = 2, sociability = 2, tactical = 1 },
                            replies = {
                                { id = "dt_mkt_sum_ok", tier = "fallback", lines = { "Mark your coordinates - I'll route past when the pack's loaded." }, action = "summon_caravan", done = true },
                            },
                        },
                        {
                            id = "mkt_keep_in_mind",
                            label = "Got it. I'll flag you down once I turn some up.",
                            say = { "Got it. I'll flag you down once I turn some up." },
                            aiBias = { caution = 2, guarded = 1 },
                            replies = {
                                { id = "dt_mkt_kim_ok", tier = "fallback", lines = { "Fair enough - don't wait too long before prices settle." }, ["goto"] = "route_note" },
                            },
                        },
                    },
                },
                {
                    id = "dt_mkt_sup_def",
                    tier = "fallback",
                    lines = { "Meds, ammo, and canned goods always move. Bring clean stock and we'll deal." },
                    effects = { respect = 1, familiarity = 1 },
                    ["goto"] = "route_note",
                },
            },
        },
        {
            id = "mkt_swap_rumor",
            label = "I'll tell you which roads are clear if you tell me where prices are spiking.",
            say = {
                "I'll tell you which roads are clear if you tell me where prices are spiking.",
                "Information's currency too - let's swap notes.",
            },
            aiBias = { tactical = 2, sociability = 2, caution = 1 },
            replies = {
                {
                    id = "dt_mkt_rum_def",
                    tier = "fallback",
                    lines = { "Fair swap. Keep that intel coming and I'll keep you ahead of the price swings." },
                    effects = { trust = 2, respect = 2, familiarity = 2 },
                    action = "share_gossip",
                    done = true,
                },
            },
        },
        {
            id = "mkt_skeptical",
            label = "[Haggle] Sounds like traders talking up shortages just to pad their cut.",
            say = {
                "Sounds like traders talking up shortages just to pad their cut.",
                "Every merchant claims there's a shortage right before raising prices.",
            },
            aiBias = { aggression = 2, rival = 2, guarded = 2 },
            replies = {
                {
                    id = "dt_mkt_skep_neg",
                    when = { stance = "negative" },
                    lines = { "Think it's a scam, go haul three crates past a horde yourself." },
                    effects = { approval = -3, tradeMarkup = 3 },
                    done = true,
                },
                {
                    id = "dt_mkt_skep_def",
                    tier = "fallback",
                    lines = { "Hah - healthy skepticism's fair. Check the next caravan and you'll see I'm not bluffing." },
                    effects = { respect = 1 },
                    ["goto"] = "route_note",
                },
            },
        },
    },
})
