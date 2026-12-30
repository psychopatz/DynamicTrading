local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("police") then
    require "PsychopatzCore/Definitions/Archetypes/Police"
end

Actors.Archetypes:Extend("police", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { military = 4, commercial = 3, default = 2 },
            guaranteedStock = {
                { tag = "AmmoBox", count = 2, minQty = 1, maxQty = 4, preferModded = true, restock = true },
                { tag = "ProtectiveGear", count = 1, minQty = 1, maxQty = 1, chance = 0.80, restock = true },
                { tag = "FirstAid", count = 1, minQty = 1, maxQty = 3, restock = true },
            },
            stockPolicy = {
                categories = { "Weapon" },
                subcategories = {
                    "Weapon.Firearm", "Weapon.Ammo", "Weapon.Part",
                    "Clothing.ProtectiveGear", "Container.Ammo", "Misc.Security",
                },
                secondarySubcategories = { "Medical.FirstAid", "Electronics.Communication", "Misc.Safety" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 0.90,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = {
                    "sub:Weapon.Ammo", "sub:Weapon.Firearm", "sub:Clothing.ProtectiveGear",
                    "tag:AmmoBox", "tag:Firearm", "tag:ProtectiveGear", "sub:Misc.Security",
                },
                accepts = {
                    "cat:Medical", "tag:FirstAid", "tag:LiquidWater",
                    "tag:FoodNonPerishableCanned", "sub:Electronics.Communication",
                },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:FoodPetFood",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.05,
                buySpread = 1.05,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.25,
            capacityMultiplier = 1.05,
            fluidReserves = { Water = 20.0 },
        },
    },
})
