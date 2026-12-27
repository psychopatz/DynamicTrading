local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("arms") then
    require "PsychopatzCore/Definitions/Archetypes/Arms"
end

Actors.Archetypes:Extend("arms", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { military = 5, default = 2 },
            guaranteedStock = {
                { tag = "AmmoBox", count = 2, minQty = 2, maxQty = 6, preferModded = true, restock = true },
                { tag = "WeaponMelee", count = 1, minQty = 1, maxQty = 2, restock = true },
                { tag = "Firearm", count = 1, minQty = 1, maxQty = 1, chance = 0.75, preferModded = true, restock = true },
            },
            stockPolicy = {
                categories = { "Weapon" },
                subcategories = { "Weapon.Ammo", "Weapon.Firearm", "Weapon.Part", "Weapon.Explosive", "Container.Ammo", "Clothing.ProtectiveGear" },
                secondarySubcategories = { "Weapon.Melee", "Container.Bag", "Misc.Safety" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 0.85,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = { "cat:Weapon", "tag:Ammo", "tag:AmmoBox", "tag:Firearm", "tag:WeaponPart", "tag:WeaponExplosive", "tag:ProtectiveGear", "sub:Container.Ammo" },
                accepts = { "tag:ContainerBag", "tag:FirstAid", "tag:LiquidWater", "tag:FoodNonPerishableCanned", "tag:MaterialMetalworking" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.06,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.35,
            capacityMultiplier = 1.05,
            fluidReserves = { Water = 15.0 },
        },
    },
})
