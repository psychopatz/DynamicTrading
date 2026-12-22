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
end
