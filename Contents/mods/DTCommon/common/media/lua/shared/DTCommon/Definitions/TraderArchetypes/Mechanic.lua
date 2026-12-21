local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("mechanic") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("mechanic", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { industrial = 5, military = 2, default = 2 },
            guaranteedStock = {
                { fullType = "Base.PetrolCan", minQty = 1, maxQty = 3, chance = 0.90, restock = true },
                { tag = "ToolMechanics", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
                { tag = "ResourceParts", count = 2, minQty = 2, maxQty = 5, restock = true },
            },
            stockPolicy = {
                categories = { "Liquid", "Tool", "Electronics", "Resource" },
                subcategories = { "Liquid.Fuel" },
                secondaryCategories = { "Building", "Container" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.1,
                quantityRange = { 1, 4 },
            },
            buyPolicy = {
                prefers = { "sub:Liquid.Fuel", "tag:LiquidFuel", "tag:ResourceFuel", "tag:ToolMechanics", "tag:ToolWelding", "tag:ResourceParts", "tag:ResourceMetal" },
                accepts = { "cat:Tool", "cat:Electronics", "tag:ElectronicsBattery", "tag:FoodNonPerishableCanned", "tag:BeverageWater" },
                refuses = {
                    "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:LiquidBlood", "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = true,
                maxHoldMultiplier = 1.1,
                buySpread = 1.05,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.20,
            capacityMultiplier = 1.20,
            fluidReserves = { Petrol = 45.0, Water = 15.0 },
        },
    },
})
