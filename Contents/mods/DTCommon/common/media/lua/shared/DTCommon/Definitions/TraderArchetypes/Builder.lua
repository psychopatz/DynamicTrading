local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("builder", {
    label = "Builder",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { farm = 3, industrial = 4, default = 2 },
    occupationHints = { "Carpenter", "ConstructionWorker", "Builder", "Mason", "Plumber", "Lumberjack" },
    guaranteedStock = {
        { fullType = "Base.NailsBox", minQty = 2, maxQty = 5, chance = 0.90, restock = true },
        { tag = "ToolCarpentry", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
        { tag = "ResourceHardware", count = 2, minQty = 2, maxQty = 6, restock = true },
    },
    stockPolicy = {
        categories = { "Building", "Resource", "Tool" },
        secondaryCategories = { "Container", "Clothing" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.25,
        quantityRange = { 2, 6 },
    },
    buyPolicy = {
        prefers = { "cat:Building", "tag:ToolCarpentry", "tag:ToolMasonry", "tag:ResourceHardware", "tag:ResourceMetal", "tag:MaterialWood" },
        accepts = { "cat:Tool", "cat:Resource", "tag:FoodNonPerishableCanned", "tag:BeverageWater", "tag:FirstAid" },
        refuses = {
            "tag:Quality.Waste", "tag:LiquidHairDye", "tag:LiquidBlood",
            "tag:FoodPetFood", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = true,
        maxHoldMultiplier = 1.2,
        buySpread = 1.02,
        affinityBuyback = 0.68,
    },
    budgetMultiplier = 1.05,
    capacityMultiplier = 1.25,
    fluidReserves = { Water = 20.0 },
    visual = {
        visualProfile = "dt_trader_builder",
        clothing = {
            { type = "Base.Vest_HighViz", wornSlot = "TorsoExtra" },
            { type = "Base.Shirt_Workman", wornSlot = "Shirt" },
            { type = "Base.Trousers_JeanBaggy", wornSlot = "Pants" },
            { type = "Base.Shoes_WorkBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_DuffelBag", wornSlot = "Back" },
        },
    },
})
