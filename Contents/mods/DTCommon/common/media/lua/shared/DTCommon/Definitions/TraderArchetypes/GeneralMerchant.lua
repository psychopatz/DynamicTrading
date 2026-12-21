local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("general", {
    label = "General Merchant",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { default = 3, commercial = 3 },
    occupationHints = { "Merchant", "Trader", "Salesman", "Clerk", "Shopkeeper", "Vendor" },
    guaranteedStock = {
        { tag = "FoodNonPerishable", count = 2, minQty = 2, maxQty = 5, restock = true },
        { tag = "BeverageWater", count = 1, minQty = 2, maxQty = 5, restock = true },
        { tag = "FirstAid", count = 1, minQty = 2, maxQty = 4, restock = true },
        { tag = "Tool", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
    },
    stockPolicy = {
        categories = {
            "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
            "Clothing", "Container", "Electronics", "Literature", "Building",
            "Resource", "Misc",
        },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.0,
        quantityRange = { 1, 4 },
    },
    buyPolicy = {
        prefers = { "tag:FoodNonPerishable", "tag:BeverageWater", "tag:FirstAid", "tag:LiquidFuel", "tag:AmmoBox" },
        accepts = { "cat:Food", "cat:Beverage", "cat:Medical", "cat:Tool", "cat:Weapon", "cat:Clothing", "cat:Container", "cat:Electronics", "cat:Literature", "cat:Building", "cat:Resource" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:LiquidHairDye",
            "tag:LiquidBlood", "tag:BrokenWeapon",
        },
        acceptOffTrade = true,
        salvageBroken = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.04,
        affinityBuyback = 0.65,
    },
    budgetMultiplier = 1.00,
    capacityMultiplier = 1.05,
    fluidReserves = { Water = 25.0, Petrol = 10.0 },
    visual = {
        visualProfile = "dt_trader_general",
        clothing = {
            { type = "Base.Hat_Cowboy", wornSlot = "Hat" },
            { type = "Base.Vest_Hunting_CamoGreen", wornSlot = "TorsoExtra" },
            { type = "Base.Shirt_Workman", wornSlot = "Shirt" },
            { type = "Base.Trousers_JeanBaggy", wornSlot = "Pants" },
            { type = "Base.Shoes_ArmyBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_ALICEpack", wornSlot = "Back" },
        },
    },
})
