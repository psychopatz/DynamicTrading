local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { farm = 4, default = 2 },
    guaranteedStock = {
        { tag = "FoodPerishableMeat", count = 2, minQty = 2, maxQty = 5, restock = true },
        { tag = "MaterialButchering", count = 2, minQty = 1, maxQty = 4, restock = true },
        { tag = "MiscTrapping", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
    },
    stockPolicy = {
        subcategories = {
            "Food.Perishable", "Misc.Trapping", "Misc.Fishing",
            "Container.Cooler", "Tool.Cooking",
        },
        tags = { "FoodPerishableMeat", "FoodPerishableSeafood", "FoodMeat", "FoodSeafood", "MaterialButchering" },
        secondarySubcategories = { "Weapon.Melee", "Weapon.Firearm", "Food.Preserved" },
        allowTags = { "FoodPetFood" },
        includeSurvivalStaples = true,
        allowFreshPerishables = true,
        allowNoveltyJunk = false,
        quantityScale = 1.10,
        quantityRange = { 1, 5 },
    },
    buyPolicy = {
        prefers = {
            "tag:FoodPerishableMeat", "tag:FoodPerishableSeafood", "tag:FoodMeat", "tag:FoodSeafood",
            "tag:MaterialButchering", "sub:Misc.Trapping", "sub:Misc.Fishing", "sub:Container.Cooler",
            "tag:FoodPetFood",
        },
        accepts = { "cat:Food", "tag:Cooking", "tag:WeaponSmallBlade", "tag:Ammo", "tag:LiquidWater" },
        refuses = {
            "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.15,
        buySpread = 1.03,
        affinityBuyback = 0.72,
    },
    budgetMultiplier = 1.00,
    capacityMultiplier = 1.15,
    fluidReserves = { Water = 25.0 },
}

if not Actors.Archetypes:Get("butcher") then
    Actors.Archetypes:Register({
        id = "butcher",
        label = "Butcher & Hunter",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "hunter", "food", "trader" },
        visualProfile = "dt_butcher",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Apron_White", "Base.Shirt_Lumberjack", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                    { "Base.Vest_Hunting_Camo", "Base.Shirt_Denim", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                },
                female = {
                    { "Base.Apron_White", "Base.Shirt_Lumberjack", "Base.Trousers_Denim", "Base.Shoes_WorkBoots" },
                    { "Base.Vest_Hunting_Camo", "Base.Shirt_Denim", "Base.Trousers_CamoGreen", "Base.Shoes_HikingBoots" },
                },
            },
        },
        skills = {
            Butchering = { min = 5, max = 8 },
            Trapping = { min = 3, max = 6 },
            Cooking = { min = 2, max = 5 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.work" },
                meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.rifle", chance = { base = "sandbox", add = 15 } },
                radio = { pool = "gear.radio", chance = 95 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.fresh", preferredContainer = "bag", chance = 100 },
                pocket = { pool = "pocket.civilian", chance = 45 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("butcher", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
