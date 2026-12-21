-- Built-in market event definition: trade_windfall (deterministic world-seed opportunity).
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("trade_windfall", {
    type = "trade_windfall",
    convoTopic = "trade_windfall",
    importance = 2,
    headlineKey = "DTCommon_MarketEvent_TradeWindfall_Headline",
    headlineFallback = "Rare trade windfall in {settlement}",
    descriptionKey = "DTCommon_MarketEvent_TradeWindfall_Description",
    defaultCause = "convoy_arrival",
    trigger = {
        kind = "opportunity",
        bucketHours = 72,
        chancePercent = 20,
        minWealth = 0.45,
        targetKey = "rare_goods",
        targetLabel = "Rare Goods",
        durationHours = 18,
        cooldownHours = 48,
    },
    buildModifiers = function()
        return {
            {
                marketTag = "tag:Rarity.Rare",
                supplyDelta = 0.25,
                demandDelta = -0.10,
                availabilityMultiplier = 1.60,
                priceMultiplier = 0.85,
            },
        }
    end,
})
