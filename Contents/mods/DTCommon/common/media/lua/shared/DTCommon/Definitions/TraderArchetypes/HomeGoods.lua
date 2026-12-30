local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("homegoods") then
    require "PsychopatzCore/Definitions/Archetypes/HomeGoods"
end

Actors.Archetypes:Extend("homegoods", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 4, default = 3 },
            guaranteedStock = {
                { tag = "MiscHousehold", count = 2, minQty = 1, maxQty = 3, restock = true },
                { tag = "Trade.Novelty", count = 2, minQty = 1, maxQty = 2, restock = true },
            },
            stockPolicy = {
                subcategories = {
                    "Misc.Household", "Misc.Memento", "Misc.Junk",
                    "Building.Furniture", "Building.WallDecor", "Building.Garden",
                    "Building.Recreation", "Building.Funeral", "Building.Display",
                    "Liquid.Industrial",
                },
                tags = { "Trade.Novelty", "LiquidHairDye" },
                secondarySubcategories = {
                    "Container.Box", "Container.KeyRing", "Container.General", "Container.Bag",
                    "Electronics.Appliance", "Electronics.Entertainment",
                },
                allowTags = { "LiquidHairDye", "FoodPetFood", "Trade.Novelty" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = true,
                quantityScale = 1.0,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = {
                    "tag:Trade.Novelty", "tag:LiquidHairDye", "sub:Misc.Household", "sub:Misc.Memento", "sub:Misc.Junk",
                    "sub:Building.Furniture", "sub:Building.WallDecor", "sub:Building.Garden",
                    "sub:Building.Recreation", "sub:Building.Funeral", "sub:Liquid.Industrial",
                },
                accepts = { "cat:Clothing", "cat:Container", "cat:Misc", "tag:LiquidWater", "tag:FoodNonPerishable" },
                refuses = { "tag:Trade.Unsellable" },
                acceptOffTrade = true,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.06,
                affinityBuyback = 0.64,
            },
            budgetMultiplier = 0.90,
            capacityMultiplier = 1.20,
            fluidReserves = { Water = 15.0 },
        },
    },
})
