-- Built-in market event definition: item_glut (oversupply price crash).
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("item_glut", {
    type = "item_glut",
    convoTopic = "item_glut",
    importance = 2,
    headlineKey = "DTCommon_MarketEvent_ItemGlut_Headline",
    headlineFallback = "{target} glut in {settlement}",
    descriptionKey = "DTCommon_MarketEvent_ItemGlut_Description",
    defaultCause = "oversupply",
    trigger = {
        kind = "item_flow",
        enterMin = 3.0,
        clearMax = 1.2,
        durationHours = 24,
        cooldownHours = 12,
    },
    buildModifiers = function(targetKey, extra)
        local mods = {
            {
                marketTag = "item:" .. tostring(targetKey),
                supplyDelta = 0.30,
                demandDelta = -0.20,
                availabilityMultiplier = 1.45,
                priceMultiplier = 0.55,
            },
        }
        if type(extra) == "table" and extra.subcategory and extra.subcategory ~= "" then
            mods[2] = {
                marketTag = "sub:" .. tostring(extra.subcategory),
                supplyDelta = 0.10,
                demandDelta = -0.05,
                availabilityMultiplier = 1.15,
                priceMultiplier = 0.90,
            }
        end
        return mods
    end,
})
