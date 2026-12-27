local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("builder") then
    require "PsychopatzCore/Definitions/Archetypes/Builder"
end

Actors.Archetypes:Extend("builder", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { farm = 3, industrial = 4, default = 2 },
            guaranteedStock = {
                { fullType = "Base.NailsBox", minQty = 2, maxQty = 5, chance = 0.90, restock = true },
                { tag = "ToolCarpentry", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
                { tag = "MaterialHardware", count = 2, minQty = 2, maxQty = 6, restock = true },
            },
            stockPolicy = {
                categories = { "Building", "Resource", "Tool" },
                subcategories = { "Building.Fixture", "Building.Infrastructure", "Building.Crafting", "Building.Logistics" },
                secondaryCategories = { "Container" },
                secondarySubcategories = { "Clothing.ProtectiveGear", "Misc.Safety" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.25,
                quantityRange = { 2, 6 },
            },
            buyPolicy = {
                prefers = { "cat:Building", "tag:ToolCarpentry", "tag:ToolCraft", "tag:MaterialHardware", "tag:MaterialConstruction", "tag:MaterialMetalworking", "tag:MaterialPottery" },
                accepts = { "cat:Tool", "cat:Resource", "tag:FoodNonPerishableCanned", "tag:LiquidWater", "tag:FirstAid" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:LiquidHairDye",
                    "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = true,
                maxHoldMultiplier = 1.2,
                buySpread = 1.02,
                affinityBuyback = 0.68,
            },
            budgetMultiplier = 1.05,
            capacityMultiplier = 1.25,
            fluidReserves = { Water = 20.0 },
        },
    },
})
