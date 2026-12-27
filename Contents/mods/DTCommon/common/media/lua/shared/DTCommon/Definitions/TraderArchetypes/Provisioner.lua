local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("provisioner") then
    require "PsychopatzCore/Definitions/Archetypes/Provisioner"
end

Actors.Archetypes:Extend("provisioner", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { farm = 5, default = 2 },
            guaranteedStock = {
                { tag = "FoodNonPerishableCanned", count = 2, minQty = 2, maxQty = 6, restock = true },
                { tag = "LiquidWater", count = 2, minQty = 2, maxQty = 6, restock = true },
                { tag = "FoodNonPerishable", count = 2, minQty = 2, maxQty = 5, preferModded = true, restock = true },
            },
            stockPolicy = {
                categories = { "Food" },
                subcategories = { "Food.NonPerishable", "Food.Preserved", "Liquid.Water", "Liquid.Juice", "Liquid.Soda", "Liquid.Dairy", "Tool.Cooking" },
                secondarySubcategories = { "Container.Cooler", "Container.Liquid", "Container.Parcel", "Misc.Fire" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.2,
                quantityRange = { 2, 6 },
            },
            buyPolicy = {
                prefers = { "cat:Food", "sub:Liquid.Water", "sub:Liquid.Juice", "sub:Liquid.Soda", "sub:Liquid.Dairy", "tag:FoodNonPerishable", "tag:LiquidWater", "tag:Cooking" },
                accepts = { "tag:GardeningSeed", "tag:GardeningSeedPacket", "cat:Container", "sub:Misc.Fire", "tag:FirstAid" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:LiquidHairDye",
                    "tag:Smoking", "tag:BrokenWeapon",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.25,
                buySpread = 1.02,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 0.95,
            capacityMultiplier = 1.15,
            fluidReserves = { Water = 40.0 },
        },
    },
})
