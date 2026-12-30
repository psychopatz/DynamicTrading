local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("butcher") then
    require "PsychopatzCore/Definitions/Archetypes/Butcher"
end

Actors.Archetypes:Extend("butcher", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { farm = 4, default = 2 },
            guaranteedStock = {
                { tag = "FoodPerishableMeat", count = 2, minQty = 2, maxQty = 5, restock = true },
                { tag = "MaterialButchering", count = 2, minQty = 1, maxQty = 4, restock = true },
                { tag = "MiscTrapping", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
            },
            stockPolicy = {
                subcategories = {
                    "Food.Perishable", "Misc.Trapping", "Misc.Fishing",
                    "Container.Cooler", "Tool.Cooking",
                },
                tags = { "FoodPerishableMeat", "FoodPerishableSeafood", "FoodMeat", "FoodSeafood", "MaterialButchering" },
                secondarySubcategories = { "Weapon.Melee", "Weapon.Firearm", "Food.Preserved" },
                allowTags = { "FoodPetFood" },
                includeSurvivalStaples = true,
                allowFreshPerishables = true,
                allowNoveltyJunk = false,
                quantityScale = 1.10,
                quantityRange = { 1, 5 },
            },
            buyPolicy = {
                prefers = {
                    "tag:FoodPerishableMeat", "tag:FoodPerishableSeafood", "tag:FoodMeat", "tag:FoodSeafood",
                    "tag:MaterialButchering", "sub:Misc.Trapping", "sub:Misc.Fishing", "sub:Container.Cooler",
                    "tag:FoodPetFood",
                },
                accepts = { "cat:Food", "tag:Cooking", "tag:WeaponSmallBlade", "tag:Ammo", "tag:LiquidWater" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.15,
                buySpread = 1.03,
                affinityBuyback = 0.72,
            },
            budgetMultiplier = 1.00,
            capacityMultiplier = 1.15,
            fluidReserves = { Water = 25.0 },
        },
    },
})
