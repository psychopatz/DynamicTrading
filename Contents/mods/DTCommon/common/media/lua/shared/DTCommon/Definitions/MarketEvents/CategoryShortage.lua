-- Built-in market event definition: category_shortage (generic across all 13 categories).
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("category_shortage", {
    type = "category_shortage",
    convoTopic = "category_shortage",
    importance = 2,
    wanted = true,
    wantedBonus = 1.00,
    headlineKey = "DTCommon_MarketEvent_CategoryShortage_Headline",
    headlineFallback = "{target} running scarce",
    descriptionKey = "DTCommon_MarketEvent_CategoryShortage_Description",
    defaultCause = "shortage",
    trigger = {
        kind = "category_pressure",
        enterSupplyMax = 0.25,
        enterDemandMin = 0.70,
        clearSupplyMin = 0.45,
        clearDemandMax = 0.55,
        durationHours = 12,
        cooldownHours = 12,
    },
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "cat:" .. tostring(targetKey),
                supplyDelta = -0.25,
                demandDelta = 0.20,
                availabilityMultiplier = 0.65,
                priceMultiplier = 1.25,
            },
        }
    end,
})
