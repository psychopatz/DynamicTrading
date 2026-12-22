-- DynamicTrading vertical slice: market rumors, prices, and road news.
-- Kahlua2-safe Lua 5.1.

local OWNER = "DynamicTrading"

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90 }
    TopicRegistry.Register({
        id = "dt.market_rumors",
        owner = OWNER,
        intent = "QUESTION",
        topic = "market_rumors",
        factClass = "market_rumors",
        branch = "MARKET_RUMORS_RECEIVED",
        priority = P.TOPIC + 6,
        keywords = { "market", "prices", "economy", "shortage", "demand" },
        utterances = {
            "How's the market looking?",
            "How's the market?",
            "Market rumors",
            "Market news",
            "How are prices?",
            "Prices",
            "Market",
            "Economy",
            "Demand",
            "Shortage",
        },
        choice = { id = "core.small_talk.market_rumors", label = "How's the market looking?", order = 65 },
        handler = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and Topics.MarketRumorResponse(ctx.traderID, ctx)
                or "Prices are steady enough for now."
        end,
    })

    TopicRegistry.Register({
        id = "dt.rumors",
        owner = OWNER,
        intent = "GOSSIP",
        topic = "rumors",
        factClass = "road_news",
        branch = "RUMORS_RECEIVED",
        priority = P.TOPIC - 10,
        keywords = { "news", "rumor", "gossip" },
        utterances = {
            "Any news from the road?",
            "Any news",
            "News",
            "Rumor",
            "Stories",
            "Gossip",
            "Word on the road",
            "Road news",
            "News on the road",
            "Commercial news",
            "What's the news",
        },
        handler = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and Topics.NewsResponse(ctx.traderID)
                or "I haven't heard any news lately."
        end,
    })

    TopicRegistry.Register({
        id = "dt.story",
        owner = OWNER,
        intent = "GOSSIP",
        topic = "story",
        factClass = "caravan_story",
        branch = "STORY_RECEIVED",
        priority = P.TOPIC - 5,
        keywords = { "story", "stories" },
        utterances = {
            "Tell me a caravan story.",
            "Caravan story",
            "Tell me a story",
            "Caravan stories",
            "Travel story",
        },
        handler = function(ctx)
            local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
            local pers = type(ctx.personality) == "table" and ctx.personality or {}
            local approval = tonumber(rel.approval) or 0
            local commercial = type(rel.commercial) == "table" and rel.commercial or {}
            local trusted = approval >= 25 or (tonumber(commercial.totalTrades) or 0) >= 3
            local guarded = tostring(rel.state or "") == "enemy" or approval <= -15
            local sociability = tonumber(pers.sociability) or 0.5
            if guarded then return "Not in the mood for stories right now." end
            if trusted and sociability >= 0.6 then
                return "Between reliable runs like ours, the road feels a little less bleak."
            end
            return "The road has been long, but the caravan keeps moving."
        end,
    })
end
