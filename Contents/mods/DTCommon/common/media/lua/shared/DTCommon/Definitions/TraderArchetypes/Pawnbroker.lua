local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("pawnbroker") then
    require "PsychopatzCore/Definitions/Archetypes/Pawnbroker"
end

Actors.Archetypes:Extend("pawnbroker", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 5, default = 2 },
            guaranteedStock = {
                { tag = "Trade.Luxury", count = 2, minQty = 1, maxQty = 2, restock = true },
                { tag = "AccessoryJewelry", count = 2, minQty = 1, maxQty = 2, restock = true },
            },
            stockPolicy = {
                subcategories = {
                    "Clothing.Accessory", "Container.Box", "Container.KeyRing",
                    "Container.Wallet", "Container.Personal", "Container.MementoOrContainer",
                    "Building.Display", "Electronics.Personal",
                },
                tags = { "Trade.Luxury", "AccessoryJewelry" },
                secondarySubcategories = { "Misc.Memento", "Misc.Security", "Electronics.Audio" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 0.85,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = {
                    "tag:Trade.Luxury", "tag:AccessoryJewelry", "sub:Clothing.Accessory",
                    "sub:Container.Box", "sub:Container.Wallet", "sub:Container.KeyRing",
                    "sub:Container.Personal", "sub:Container.MementoOrContainer", "sub:Building.Display",
                },
                accepts = { "sub:Misc.Memento", "cat:Electronics", "cat:Weapon", "tag:LiquidWater", "tag:FoodNonPerishable" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:FoodPetFood",
                },
                acceptOffTrade = true,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.08,
                affinityBuyback = 0.72,
            },
            budgetMultiplier = 1.35,
            capacityMultiplier = 0.90,
            fluidReserves = { Water = 15.0 },
        },
    },
})
