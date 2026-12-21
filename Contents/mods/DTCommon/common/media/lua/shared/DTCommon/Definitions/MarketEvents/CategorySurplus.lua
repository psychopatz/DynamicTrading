-- Built-in market event definition: category_surplus (generic across all 13 categories).
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("category_surplus", {
    type = "category_surplus",
    convoTopic = "category_surplus",
    importance = 1,
    headlineKey = "DTCommon_MarketEvent_CategorySurplus_Headline",
    headlineFallback = "{target} surplus",
    descriptionKey = "DTCommon_MarketEvent_CategorySurplus_Description",
    defaultCause = "surplus",
    trigger = {
        kind = "category_pressure",
        enterSupplyMin = 0.75,
        enterDemandMax = 0.35,
        clearSupplyMax = 0.60,
        clearDemandMin = 0.45,
        durationHours = 12,
        cooldownHours = 12,
    },
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "cat:" .. tostring(targetKey),
                supplyDelta = 0.25,
                demandDelta = -0.20,
                availabilityMultiplier = 1.35,
                priceMultiplier = 0.80,
            },
        }
    end,
})
