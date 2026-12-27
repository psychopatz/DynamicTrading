local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("mechanic") then
    require "PsychopatzCore/Definitions/Archetypes/Mechanic"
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
                { tag = "MaterialMaintenance", count = 2, minQty = 2, maxQty = 5, restock = true },
            },
            stockPolicy = {
                subcategories = {
                    "Liquid.Fuel", "Liquid.Industrial", "Tool.Mechanics", "Tool.Maintenance",
                    "Misc.Utility", "Misc.Security", "Electronics.Battery", "Electronics.Generator", "Electronics.Power",
                },
                tags = { "MaterialMaintenance", "MaterialChemical", "MaterialMetalworking" },
                secondarySubcategories = { "Misc.Safety", "Container.Utility", "Container.ToolRoll", "Building.Infrastructure" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.1,
                quantityRange = { 1, 4 },
            },
            buyPolicy = {
                prefers = {
                    "sub:Liquid.Fuel", "sub:Liquid.Industrial", "tag:LiquidFuel", "tag:ToolMechanics",
                    "tag:ToolMaintenance", "tag:MaterialMaintenance", "tag:MaterialMetalworking",
                    "sub:Misc.Utility", "sub:Misc.Security", "tag:ElectronicsBattery", "tag:ElectronicsGenerator",
                },
                accepts = { "cat:Tool", "cat:Electronics", "sub:Misc.Safety", "tag:FoodNonPerishableCanned", "tag:LiquidWater" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:FoodPetFood", "tag:Smoking",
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
