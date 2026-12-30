local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("outdoorsman") then
    require "PsychopatzCore/Definitions/Archetypes/Outdoorsman"
end

Actors.Archetypes:Extend("outdoorsman", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { farm = 3, military = 2, default = 3 },
            guaranteedStock = {
                { tag = "BuildingSurvival", count = 1, minQty = 1, maxQty = 2, restock = true },
                { tag = "MiscFishing", count = 2, minQty = 1, maxQty = 3, restock = true },
                { tag = "MiscFire", count = 2, minQty = 2, maxQty = 5, restock = true },
            },
            stockPolicy = {
                subcategories = {
                    "Building.Survival", "Misc.Fishing", "Misc.Trapping", "Misc.Fire",
                    "Misc.Navigation", "Misc.Safety", "Container.Cooler", "Liquid.Water",
                },
                tags = { "Theme.Survival", "Theme.Winter", "Theme.Rain" },
                secondarySubcategories = { "Container.Bag", "Container.Liquid", "Food.Perishable" },
                includeSurvivalStaples = true,
                allowFreshPerishables = true,
                allowNoveltyJunk = false,
                quantityScale = 1.0,
                quantityRange = { 1, 4 },
            },
            buyPolicy = {
                prefers = {
                    "sub:Building.Survival", "sub:Misc.Fishing", "sub:Misc.Trapping", "sub:Misc.Fire",
                    "sub:Misc.Navigation", "sub:Misc.Safety", "tag:LiquidWater", "tag:ContainerBag",
                    "tag:Theme.Survival", "tag:Theme.Winter", "tag:Theme.Rain",
                },
                accepts = { "cat:Food", "cat:Container", "tag:FirstAid", "tag:WeaponAxe", "tag:LiteratureMap" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.1,
                buySpread = 1.04,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.00,
            capacityMultiplier = 1.15,
            fluidReserves = { Water = 30.0 },
        },
    },
})
