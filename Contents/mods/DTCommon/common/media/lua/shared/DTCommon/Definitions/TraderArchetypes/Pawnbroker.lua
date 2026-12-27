local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"

local TRADE_EXT = {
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
}

if not Actors.Archetypes:Get("pawnbroker") then
    Actors.Archetypes:Register({
        id = "pawnbroker",
        label = "Pawnbroker",
        sourceMod = "DynamicTrading",
        tags = { "civilian", "commercial", "luxury", "trader" },
        visualProfile = "dt_pawnbroker",
        appearance = {
            schemaVersion = 2, mode = "authored", authority = "authored",
            spawnOutfit = { male = "PNCCompanionMale", female = "PNCCompanionFemale" },
            variants = {
                male = {
                    { "Base.Jacket_Suit", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Vest_Waistcoat", "Base.Shirt_FormalTINT", "Base.Trousers_Suit", "Base.Shoes_Black" },
                },
                female = {
                    { "Base.Jacket_Suit", "Base.Shirt_FormalWhite", "Base.Trousers_Suit", "Base.Shoes_Black" },
                    { "Base.Vest_Waistcoat", "Base.Shirt_FormalTINT", "Base.Trousers_Suit", "Base.Shoes_Black" },
                },
            },
        },
        skills = {
            Aiming = { min = 2, max = 5 },
            Maintenance = { min = 2, max = 5 },
            Nimble = { min = 2, max = 4 },
        },
        loadout = {
            kit = {
                bag = { pool = "bag.civilian" },
                meleeWeapon = { pool = "melee.combat", chance = "sandbox" },
                rangedWeapon = { pool = "ranged.sidearm", chance = { base = "sandbox", add = 20 } },
                radio = { pool = "gear.radio", chance = 100 },
                medical = { pool = "medical.basic", preferredContainer = "bag", chance = 85 },
                water = { pool = "water.bottle", preferredContainer = "bag", chance = 100 },
                food = { pool = "food.snack", preferredContainer = "bag", chance = 85 },
                pocket = { pool = "pocket.civilian", chance = 70 },
            },
        },
        extensions = { ["dt.trade"] = TRADE_EXT },
    })
else
    Actors.Archetypes:Extend("pawnbroker", { extensions = { ["dt.trade"] = TRADE_EXT } })
end
