local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("outfitter") then
    require "PsychopatzCore/Definitions/Archetypes/Outfitter"
end

Actors.Archetypes:Extend("outfitter", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 4, default = 2 },
            guaranteedStock = {
                { tag = "ContainerBag", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
                { tag = "ClothingOuterwear", count = 2, minQty = 1, maxQty = 2, restock = true },
                { tag = "ToolTailoring", count = 1, minQty = 1, maxQty = 2, chance = 0.80, restock = true },
            },
            stockPolicy = {
                categories = { "Clothing" },
                subcategories = { "Container.Bag", "Container.Wearable", "Container.Wallet", "Clothing.Accessory" },
                tags = { "ToolTailoring", "MaterialTailoring" },
                secondaryCategories = { "Container" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.0,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = { "cat:Clothing", "cat:Container", "tag:ContainerBag", "tag:ProtectiveGear", "tag:MaterialTailoring", "tag:ToolTailoring" },
                accepts = { "cat:Tool", "tag:LiquidWater", "tag:FoodNonPerishable", "tag:FirstAid" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.02,
                affinityBuyback = 0.66,
            },
            budgetMultiplier = 0.95,
            capacityMultiplier = 1.10,
            fluidReserves = { Water = 15.0 },
        },
    },
})
