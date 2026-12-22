-- DynamicTrading road-news and radio broadcast rumor pool.
-- Hand-converted from trader_small_talk.convo (weather merged into Core env_hooks.lua).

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
