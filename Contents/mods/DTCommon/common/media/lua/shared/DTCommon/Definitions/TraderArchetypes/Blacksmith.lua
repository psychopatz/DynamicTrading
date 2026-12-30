local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("blacksmith") then
    require "PsychopatzCore/Definitions/Archetypes/Blacksmith"
end

Actors.Archetypes:Extend("blacksmith", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { industrial = 5, farm = 2, default = 2 },
            guaranteedStock = {
                { tag = "ToolBlacksmith", count = 2, minQty = 1, maxQty = 2, restock = true },
                { tag = "MaterialMetalworking", count = 2, minQty = 2, maxQty = 6, restock = true },
                { tag = "WeaponMelee", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
            },
            stockPolicy = {
                subcategories = { "Weapon.Melee", "Tool.Craft", "Tool.Maintenance", "Building.Crafting" },
                tags = { "ToolBlacksmith", "MaterialMetalworking", "Craft.Forged", "WeaponAxe" },
                secondarySubcategories = { "Tool.Mechanics", "Misc.Fire", "Clothing.ProtectiveGear" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.0,
                quantityRange = { 1, 4 },
            },
            buyPolicy = {
                prefers = {
                    "sub:Weapon.Melee", "sub:Weapon.BrokenWeapon", "tag:ToolBlacksmith", "tag:MaterialMetalworking",
                    "tag:Craft.Forged", "tag:WeaponAxe", "tag:MaterialHardware",
                },
                accepts = { "cat:Tool", "cat:Resource", "sub:Misc.Fire", "tag:LiquidWater", "tag:FoodNonPerishableCanned" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:FoodPetFood", "tag:Smoking",
                },
                acceptOffTrade = false,
                salvageBroken = true,
                maxHoldMultiplier = 1.15,
                buySpread = 1.04,
                affinityBuyback = 0.72,
            },
            budgetMultiplier = 1.15,
            capacityMultiplier = 1.25,
            fluidReserves = { Water = 20.0 },
        },
    },
})
