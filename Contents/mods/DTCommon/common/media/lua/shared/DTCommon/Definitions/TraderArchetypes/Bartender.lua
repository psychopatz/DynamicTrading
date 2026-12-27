local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { commercial = 5, default = 3 },
    guaranteedStock = {
        { tag = "LiquidAlcohol", count = 2, minQty = 2, maxQty = 5, restock = true },
        { tag = "LiquidSoda", count = 1, minQty = 2, maxQty = 6, restock = true },
        { tag = "Smoking", count = 1, minQty = 2, maxQty = 5, restock = true },
    },
    stockPolicy = {
        subcategories = {
            "Liquid.Alcohol", "Liquid.Beverage", "Liquid.Soda", "Liquid.Juice",
            "Food.Beverage", "Tool.Smoking", "Misc.Recreation", "Container.Liquid",
        },
        secondarySubcategories = { "Misc.Fire", "Liquid.Water", "Food.NonPerishable" },
        allowTags = { "Smoking" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.15,
        quantityRange = { 2, 6 },
    },
    buyPolicy = {
        prefers = {
            "sub:Liquid.Alcohol", "sub:Liquid.Beverage", "sub:Liquid.Soda", "sub:Liquid.Juice",
            "sub:Food.Beverage", "sub:Tool.Smoking", "tag:Smoking", "tag:Theme.Alcohol",
            "sub:Misc.Recreation", "sub:Container.Liquid",
        },
        accepts = { "tag:LiquidWater", "sub:Misc.Fire", "tag:FoodNonPerishable", "tag:Trade.Luxury" },
        refuses = {
            "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.20,
        buySpread = 1.06,
        affinityBuyback = 0.70,
    },
    budgetMultiplier = 1.05,
    capacityMultiplier = 1.05,
    fluidReserves = { Water = 25.0 },
}

if not Actors.Archetypes:Get("bartender") then
    Actors.Archetypes:Register({
        id = "bartender",
        label = "Tavernkeeper",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "commercial", "hospitality", "trader" },
        visualProfile = "dt_bartender",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Apron_Black", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Vest_Waistcoat", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
                female = {
                    { "Base.Apron_Black", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Vest_Waistcoat", "Base.Shirt_Denim", "Base.Trousers_Denim", "Base.Shoes_Black" },
                },
            },
        },
        skills = {
            Cooking = { min = 3, max = 6 },
            Nimble = { min = 2, max = 4 },
            SmallBlunt = { min = 2, max = 5 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.civilian" },
                meleeWeapon = { pool = "melee.combat", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 10 } },
                radio = { pool = "gear.radio", chance = 95 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 80 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 90 },
                pocket = { pool = "pocket.civilian", chance = 60 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("bartender", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
