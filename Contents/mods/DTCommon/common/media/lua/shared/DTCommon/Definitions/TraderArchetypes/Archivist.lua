local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { commercial = 5, default = 2 },
    guaranteedStock = {
        { tag = "SkillBook", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
        { tag = "LiteratureRecipe", count = 2, minQty = 1, maxQty = 2, restock = true },
        { tag = "LiteratureMap", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
    },
    stockPolicy = {
        categories = { "Literature" },
        subcategories = {
            "Literature.SkillBook", "Literature.Recipe", "Literature.Map",
            "Misc.Entertainment", "Container.General", "Electronics.Entertainment",
        },
        secondarySubcategories = { "Electronics.Audio", "Building.WallDecor" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = true,
        quantityScale = 1.0,
        quantityRange = { 1, 3 },
    },
    buyPolicy = {
        prefers = {
            "cat:Literature", "tag:SkillBook", "tag:LiteratureRecipe", "tag:LiteratureMap",
            "sub:Misc.Entertainment", "sub:Container.General", "sub:Electronics.Entertainment",
        },
        accepts = { "sub:Electronics.Audio", "sub:Building.WallDecor", "tag:LiquidWater", "tag:FoodNonPerishable", "tag:FirstAid" },
        refuses = {
            "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.10,
        buySpread = 1.04,
        affinityBuyback = 0.70,
    },
    budgetMultiplier = 1.00,
    capacityMultiplier = 0.95,
    fluidReserves = { Water = 15.0 },
}

if not Actors.Archetypes:Get("archivist") then
    Actors.Archetypes:Register({
        id = "archivist",
        label = "Archivist",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "commercial", "scholar", "trader" },
        visualProfile = "dt_archivist",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Glasses_Reading", "Base.Jumper_VNeck", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Glasses_Reading", "Base.Shirt_FormalWhite", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
                female = {
                    { "Base.Glasses_Reading", "Base.Jumper_VNeck", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Glasses_Reading", "Base.Shirt_FormalWhite", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
            },
        },
        skills = {
            Maintenance = { min = 2, max = 4 },
            Electricity = { min = 2, max = 4 },
            FirstAid = { min = 1, max = 3 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.civilian" },
                meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
                radio = { pool = "gear.radio", chance = 100 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
                pocket = { pool = "pocket.civilian", chance = 60 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("archivist", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
