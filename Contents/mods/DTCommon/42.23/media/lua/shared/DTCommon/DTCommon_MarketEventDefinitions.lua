-- Thin delegating entrypoint over canonical common/ MarketEventRegistry.
-- Preserves legacy FOOD_SHORTAGE / AGRICULTURAL_SURPLUS fixture tables while
-- keeping all extensible definitions in DTCommon/common/.

DTCommon = DTCommon or {}
local Registry = DTCommon.MarketEventRegistry
    or require "DTCommon/Registries/MarketEventRegistry"

require "DTCommon/Definitions/MarketEvents/ItemGlut"
require "DTCommon/Definitions/MarketEvents/ItemShortage"
require "DTCommon/Definitions/MarketEvents/CategoryShortage"
require "DTCommon/Definitions/MarketEvents/CategorySurplus"
require "DTCommon/Definitions/MarketEvents/TradeWindfall"

local Definitions = DTCommon.MarketEventDefinitions or {}
DTCommon.MarketEventDefinitions = Definitions

Definitions.VERSION = Registry.VERSION or 3
Definitions.RegisterArchetype = Registry.Register
Definitions.GetArchetype = Registry.Get
Definitions.ListArchetypes = Registry.ListIDs
Definitions.BuildArchetypeEvent = Registry.BuildEvent
Definitions.ResolveHeadline = Registry.ResolveHeadline
Definitions.RegisterAddon = Registry.RegisterAddon

Definitions.FOOD_SHORTAGE = {
    schemaVersion = 2,
    type = "food_shortage",
    presentation = {
        headlineKey = "DTCommon_MarketEvent_FoodShortage_Headline",
        descriptionKey = "DTCommon_MarketEvent_FoodShortage_Description",
        importance = 2,
    },
    modifiers = {
        {
            marketTag = "Food",
            supplyDelta = -0.25,
            demandDelta = 0.20,
            availabilityMultiplier = 0.65,
            priceMultiplier = 1.20,
        },
    },
}

Definitions.AGRICULTURAL_SURPLUS = {
    schemaVersion = 2,
    type = "agricultural_surplus",
    presentation = {
        headlineKey = "DTCommon_MarketEvent_AgriculturalSurplus_Headline",
        descriptionKey = "DTCommon_MarketEvent_AgriculturalSurplus_Description",
        importance = 1,
    },
    modifiers = {
        {
            marketTag = "Food",
            supplyDelta = 0.25,
            demandDelta = -0.20,
            availabilityMultiplier = 1.35,
            priceMultiplier = 0.85,
        },
    },
}

function Definitions.Instantiate(definition, eventID, scope, startsAt, endsAt, params)
    local output = {}
    for key, value in pairs(type(definition) == "table" and definition or {}) do
        output[key] = value
    end
    output.schemaVersion = output.schemaVersion or 2
    output.eventID = eventID
    output.scope = scope
    output.startsAt = startsAt
    output.endsAt = endsAt
    if type(params) == "table" then output.params = params end
    return output
end

DTCommon.RegisterMarketEvent = Registry.Register
DTCommon.RegisterMarketEventArchetype = Registry.Register
DTCommon.RegisterEventAddon = Registry.RegisterAddon

return Definitions
