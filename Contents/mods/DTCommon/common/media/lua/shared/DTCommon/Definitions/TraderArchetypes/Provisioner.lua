local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("provisioner", {
    label = "Provisioner",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { farm = 5, default = 2 },
    occupationHints = { "Chef", "Cook", "Farmer", "Grocer", "Fisherman", "ParkRanger" },
    guaranteedStock = {
        { tag = "FoodNonPerishableCanned", count = 2, minQty = 2, maxQty = 6, restock = true },
        { tag = "BeverageWater", count = 2, minQty = 2, maxQty = 6, restock = true },
        { tag = "FoodNonPerishable", count = 2, minQty = 2, maxQty = 5, preferModded = true, restock = true },
    },
    stockPolicy = {
        categories = { "Food", "Beverage" },
        subcategories = { "Beverage.Water" },
        secondaryCategories = { "Container", "Tool" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.2,
        quantityRange = { 2, 6 },
    },
    buyPolicy = {
        prefers = { "cat:Food", "cat:Beverage", "tag:FoodNonPerishable", "tag:BeverageWater", "tag:Cooking" },
        accepts = { "tag:GardeningSeed", "tag:GardeningSeedPacket", "cat:Container", "tag:MaterialFireSource", "tag:FirstAid" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:LiquidHairDye",
            "tag:LiquidBlood", "tag:Smoking", "tag:BrokenWeapon",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.25,
        buySpread = 1.02,
        affinityBuyback = 0.70,
    },
    budgetMultiplier = 0.95,
    capacityMultiplier = 1.15,
    fluidReserves = { Water = 40.0 },
    visual = {
        visualProfile = "dt_trader_provisioner",
        clothing = {
            { type = "Base.Shirt_Workman", wornSlot = "Shirt" },
            { type = "Base.Trousers_JeanBaggy", wornSlot = "Pants" },
            { type = "Base.Shoes_WorkBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_DuffelBag", wornSlot = "Back" },
        },
    },
})
