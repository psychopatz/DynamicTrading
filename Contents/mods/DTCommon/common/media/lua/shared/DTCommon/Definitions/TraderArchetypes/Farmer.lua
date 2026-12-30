local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("farmer") then
    require "PsychopatzCore/Definitions/Archetypes/Farmer"
end

Actors.Archetypes:Extend("farmer", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { farm = 6, default = 2 },
            guaranteedStock = {
                { tag = "FoodPerishable", count = 2, minQty = 2, maxQty = 5, restock = true },
                { tag = "GardeningSeedPacket", count = 2, minQty = 1, maxQty = 3, restock = true },
                { tag = "ToolFarming", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
            },
            stockPolicy = {
                categories = { "Food" },
                subcategories = {
                    "Food.Perishable", "Food.Preserved", "Liquid.Dairy", "Liquid.Juice",
                    "Building.Gardening", "Building.Agriculture", "Container.SeedBag",
                    "Tool.Farming", "Tool.Gardening", "Misc.Animal",
                },
                secondarySubcategories = { "Liquid.Water", "Container.Cooler", "Tool.Cooking" },
                allowTags = { "GardeningCompost", "GardeningFertilizer", "FoodPetFood" },
                includeSurvivalStaples = true,
                allowFreshPerishables = true,
                allowNoveltyJunk = false,
                quantityScale = 1.25,
                quantityRange = { 2, 6 },
            },
            buyPolicy = {
                prefers = {
                    "cat:Food", "sub:Food.Perishable", "sub:Liquid.Dairy", "sub:Liquid.Juice",
                    "sub:Building.Gardening", "sub:Building.Agriculture", "sub:Container.SeedBag",
                    "sub:Tool.Farming", "sub:Tool.Gardening", "sub:Misc.Animal",
                    "tag:GardeningCompost", "tag:GardeningFertilizer", "tag:FoodPetFood",
                },
                accepts = { "tag:LiquidWater", "cat:Container", "tag:ToolCarpentry", "tag:MaterialHardware", "tag:FirstAid" },
                refuses = { "tag:Trade.Unsellable", "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:Smoking" },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.25,
                buySpread = 1.02,
                affinityBuyback = 0.72,
            },
            budgetMultiplier = 0.95,
            capacityMultiplier = 1.20,
            fluidReserves = { Water = 45.0 },
        },
    },
})
