local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("bartender") then
    require "PsychopatzCore/Definitions/Archetypes/Bartender"
end

Actors.Archetypes:Extend("bartender", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 5, default = 3 },
            guaranteedStock = {
                { tag = "LiquidAlcohol", count = 2, minQty = 2, maxQty = 5, restock = true },
                { tag = "LiquidSoda", count = 1, minQty = 2, maxQty = 6, restock = true },
                { tag = "Smoking", count = 1, minQty = 2, maxQty = 5, restock = true },
            },
            stockPolicy = {
                categories = { "Beverage" },
                subcategories = {
                    "Liquid.Alcohol", "Liquid.Beverage", "Liquid.Soda", "Liquid.Juice",
                    "Food.Beverage", "Tool.Smoking", "Misc.Recreation", "Container.Liquid",
                },
                secondarySubcategories = { "Misc.Fire", "Liquid.Water", "Food.NonPerishable" },
                allowTags = { "Smoking" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.15,
                quantityRange = { 2, 6 },
            },
            buyPolicy = {
                prefers = {
                    "cat:Beverage", "sub:Liquid.Alcohol", "sub:Liquid.Beverage", "sub:Liquid.Soda", "sub:Liquid.Juice",
                    "sub:Food.Beverage", "sub:Tool.Smoking", "tag:Smoking", "tag:Theme.Alcohol",
                    "sub:Misc.Recreation", "sub:Container.Liquid",
                },
                accepts = { "tag:LiquidWater", "sub:Misc.Fire", "tag:FoodNonPerishable", "tag:Trade.Luxury" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.20,
                buySpread = 1.06,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.05,
            capacityMultiplier = 1.05,
            fluidReserves = { Water = 25.0 },
        },
    },
})
