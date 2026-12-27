local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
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
}

if not Actors.Archetypes:Get("outdoorsman") then
    Actors.Archetypes:Register({
        id = "outdoorsman",
        label = "Outdoorsman",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "survival", "ranger", "trader" },
        visualProfile = "dt_outdoorsman",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Hat_BoonieHat", "Base.Shirt_Lumberjack_Green", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                    { "Base.Hat_Beany", "Base.Vest_Hunting_Camo", "Base.Trousers_Denim", "Base.Shoes_HikingBoots" },
                },
                female = {
                    { "Base.Hat_BoonieHat", "Base.Shirt_Lumberjack_Green", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                    { "Base.Hat_Beany", "Base.Vest_Hunting_Camo", "Base.Trousers_Denim", "Base.Shoes_HikingBoots" },
                },
            },
        },
        skills = {
            Fishing = { min = 4, max = 7 },
            Trapping = { min = 4, max = 7 },
            Foraging = { min = 4, max = 7 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.work" },
                meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 15 } },
                radio = { pool = "gear.radio", chance = 100 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 90 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 95 },
                pocket = { pool = "pocket.civilian", chance = 50 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("outdoorsman", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
