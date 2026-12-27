-- DynamicTrading road-news and radio broadcast rumor pool.
-- Self-registering Lua Dialogue pack.lua).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.road_news"] = {
            {
                id = "dt_news_threat_pattern_7d",
                when = { topic = "threat_pattern_7d" },
                lines = {
                    "We've been hearing about raids non-stop this past week - stay sharp on the road.",
                    "Bad stretch of ambushes lately. Keep off the main highways if you can.",
                },
            },
            {
                id = "dt_news_broadcast_headline",
                when = { topic = "broadcast_channel_headline", requiresTokens = { "slot.broadcast.channel", "slot.gossip_summary" } },
                lines = {
                    "Caught {slot.broadcast.channel} on the air {slot.gossip_time} - {slot.gossip_summary}.",
                    "Heard {slot.broadcast.channel} {slot.gossip_time}: {slot.gossip_summary}.",
                },
            },
            {
                id = "dt_news_broadcast_channel_only",
                when = { topic = "broadcast_channel_only", requiresTokens = { "slot.broadcast.channel" } },
                lines = {
                    "Caught {slot.broadcast.channel} on the air {slot.gossip_time}, though the signal was rough.",
                    "Picked up {slot.broadcast.channel} briefly {slot.gossip_time} before it faded to static.",
                },
            },
            {
                id = "dt_news_broadcast_generic",
                when = { topic = "broadcast_generic", requiresTokens = { "slot.gossip_summary" } },
                lines = {
                    "Heard {slot.gossip_summary} {slot.gossip_time}.",
                    "Someone passed along word about {slot.gossip_summary} {slot.gossip_time}.",
                },
            },
            {
                id = "dt_news_road_location",
                when = { topic = "road_location", requiresTokens = { "slot.gossip_summary", "scene.location" } },
                lines = {
                    "Word on the road {slot.gossip_time} is there was {slot.gossip_summary} over near {scene.location}.",
                    "Runners mentioned {slot.gossip_summary} around {scene.location} {slot.gossip_time}.",
                },
            },
            {
                id = "dt_news_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "slot.gossip_summary" } },
                lines = {
                    "Be careful out there, {listener.vocative} - heard {slot.gossip_summary} {slot.gossip_time}.",
                    "Keep your eyes open for me, {listener.vocative} - word {slot.gossip_time} is {slot.gossip_summary}.",
                },
            },
            {
                id = "dt_news_afraid",
                when = { feeling = "afraid" },
                lines = {
                    "Stay off the main stretch - heard bad chatter and my gut's screaming trouble.",
                    "Too many dead drifting across the crossroads lately... move fast if you head out.",
                },
            },
            {
                id = "dt_news_grateful",
                when = { feeling = "grateful", requiresTokens = { "slot.gossip_summary" } },
                lines = {
                    "Least I can do after how you helped me: heard {slot.gossip_summary} {slot.gossip_time}. Watch your step.",
                    "Owe you a straight tip - runners passed word {slot.gossip_time} about {slot.gossip_summary}.",
                },
            },
            {
                id = "dt_news_warm",
                when = { feelingFamily = "positive", requiresTokens = { "slot.gossip_summary" } },
                lines = {
                    "Just for you - caught word {slot.gossip_time} about {slot.gossip_summary}. Stay clear if you're heading that way.",
                    "Wanted to give you a heads-up: folks were talking {slot.gossip_time} about {slot.gossip_summary}.",
                },
            },
            {
                id = "dt_news_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Road's dangerous. Figure out the rest yourself.",
                    "Not running a free newspaper out here. Watch your own back.",
                },
            },
            {
                id = "dt_news_default",
                tier = "fallback",
                when = { requiresTokens = { "slot.gossip_summary" } },
                lines = {
                    "Word on the road {slot.gossip_time} is there was {slot.gossip_summary} nearby.",
                    "Heard chatter {slot.gossip_time} about {slot.gossip_summary} close by.",
                },
            },
        },
    },
})
