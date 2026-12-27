local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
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
}

if not Actors.Archetypes:Get("homegoods") then
    Actors.Archetypes:Register({
        id = "homegoods",
        label = "Curio & Home Goods",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "commercial", "curio", "trader" },
        visualProfile = "dt_homegoods",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" },
                    { "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
                female = {
                    { "Base.HoodieDOWN_WhiteTINT", "Base.Trousers_JeanBaggy", "Base.Shoes_TrainerTINT" },
                    { "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
            },
        },
        skills = {
            Carpentry = { min = 2, max = 4 },
            Tailoring = { min = 2, max = 4 },
            Maintenance = { min = 1, max = 4 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.civilian" },
                meleeWeapon = { pool = "melee.tool", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 5 } },
                radio = { pool = "gear.radio", chance = 95 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 80 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
                pocket = { pool = "pocket.civilian", chance = 65 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("homegoods", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
