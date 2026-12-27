local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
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
}

if not Actors.Archetypes:Get("blacksmith") then
    Actors.Archetypes:Register({
        id = "blacksmith",
        label = "Blacksmith",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "industrial", "craft", "trader" },
        visualProfile = "dt_blacksmith",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Apron_Black", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Gloves_LeatherGlovesBlack", "Base.Shoes_WorkBoots" },
                    { "Base.Apron_Black", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_WorkBoots" },
                },
                female = {
                    { "Base.Apron_Black", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Gloves_LeatherGlovesBlack", "Base.Shoes_WorkBoots" },
                    { "Base.Apron_Black", "Base.Tshirt_WhiteTINT", "Base.Dungarees", "Base.Shoes_WorkBoots" },
                },
            },
        },
        skills = {
            Blacksmith = { min = 5, max = 8 },
            MetalWelding = { min = 3, max = 6 },
            Maintenance = { min = 3, max = 6 },
            Strength = { min = 4, max = 7 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.work" },
                meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
                radio = { pool = "gear.radio", chance = 95 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
                pocket = { pool = "pocket.civilian", chance = 45 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("blacksmith", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
