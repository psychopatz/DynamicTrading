-- Hand-maintained Dynamic Trading runtime conversation plans.
-- Spoken text pools live in ConvoBlocks/social/trader_trading.convo and
-- ConvoBlocks/social/trader_small_talk.convo (loaded by PsychopatzCore ConvoDSL).
return {
    {
        id = "trade.conversation.opening",
        kind = "dialogue",
        domain = "trading",
        namespace = "trade.conversation",
        owner = "DTCommon",
        payload = {
            metadata = {
                responseAct = "TRADE_OPENING",
                textTarget = "dynamic_trading/trade/opening",
            },
        },
    },
    {
        id = "trade.conversation.referral",
        kind = "dialogue",
        domain = "trading",
        namespace = "trade.conversation",
        owner = "DTCommon",
        payload = {
            metadata = {
                responseAct = "TRADER_REFERRAL",
                textTarget = "dynamic_trading/caravan/referral/guard",
                runtime = {
                    blockID = "dthoomans:caravan_referral",
                    categoryID = "dthoomans:caravan_referral",
                    categoryKey = "category.caravan_referral",
                    choiceID = "trader_referral",
                    entryKey = "opening",
                    openingKey = "opening",
                    responseKey = "response.trader_referral",
                },
                textRows = {
                    { key = "category.caravan_referral", fallback = "Caravan" },
                    { key = "choice.trader_referral", fallback = "Who handles the trading?" },
                    { key = "opening", fallback = "I am only here to keep watch. What do you need?" },
                    { key = "response.trader_referral", fallback = "I am just a mercenary. Our trader handles the deals." },
                },
            },
        },
    },
}
