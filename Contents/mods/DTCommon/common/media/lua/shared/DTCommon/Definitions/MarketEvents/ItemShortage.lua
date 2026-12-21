-- Built-in market event definition: item_shortage (scarcity price spike).
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("item_shortage", {
    type = "item_shortage",
    convoTopic = "item_shortage",
    importance = 3,
    wanted = true,
    wantedBonus = 1.15,
    headlineKey = "DTCommon_MarketEvent_ItemShortage_Headline",
    headlineFallback = "{target} shortage in {settlement}",
    descriptionKey = "DTCommon_MarketEvent_ItemShortage_Description",
    defaultCause = "overbuy",
    trigger = {
        kind = "item_flow",
        enterMax = -2.5,
        clearMin = -1.0,
        durationHours = 24,
        cooldownHours = 12,
    },
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "item:" .. tostring(targetKey),
                supplyDelta = -0.30,
                demandDelta = 0.25,
                availabilityMultiplier = 0.55,
                priceMultiplier = 1.55,
            },
        }
    end,
})
