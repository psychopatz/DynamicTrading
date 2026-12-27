local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("tech") then
    require "PsychopatzCore/Definitions/Archetypes/Tech"
end

Actors.Archetypes:Extend("tech", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 3, industrial = 3, default = 2 },
            guaranteedStock = {
                { tag = "ElectronicsBattery", count = 2, minQty = 2, maxQty = 6, restock = true },
                { tag = "ElectronicsFlashlight", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
                { tag = "ElectronicsRadio", count = 1, minQty = 1, maxQty = 1, chance = 0.70, preferModded = true, restock = true },
            },
            stockPolicy = {
                categories = { "Electronics" },
                subcategories = { "Tool.Measurement", "Tool.Craft", "Literature.SkillBook", "Literature.Recipe" },
                secondaryCategories = { "Container" },
                secondaryTags = { "MaterialMetalworking", "MaterialChemical" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 0.9,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = { "cat:Electronics", "tag:ElectronicsBattery", "tag:ElectronicsRadio", "tag:ElectronicsGenerator", "tag:SkillBook", "tag:LiteratureRecipe" },
                accepts = { "cat:Tool", "tag:MaterialMetalworking", "tag:MaterialHardware", "tag:LiquidWater", "tag:FoodNonPerishableCanned" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.05,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.15,
            capacityMultiplier = 0.95,
            fluidReserves = { Water = 15.0 },
        },
    },
})
