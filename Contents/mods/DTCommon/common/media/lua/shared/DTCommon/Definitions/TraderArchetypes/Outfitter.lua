local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("outfitter", {
    label = "Outfitter",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { commercial = 4, default = 2 },
    occupationHints = { "Tailor", "Clothier", "Designer", "Merchant", "Shopkeeper" },
    guaranteedStock = {
        { tag = "ContainerBag", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
        { tag = "ClothingOuterwear", count = 2, minQty = 1, maxQty = 2, restock = true },
        { tag = "ToolTailoring", count = 1, minQty = 1, maxQty = 2, chance = 0.80, restock = true },
    },
    stockPolicy = {
        categories = { "Clothing", "Container", "Tool" },
        secondaryCategories = { "Resource", "Accessory" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.0,
        quantityRange = { 1, 3 },
    },
    buyPolicy = {
        prefers = { "cat:Clothing", "cat:Container", "tag:ContainerBag", "tag:ProtectiveGear", "tag:ResourceFabric", "tag:ToolTailoring" },
        accepts = { "cat:Tool", "tag:BeverageWater", "tag:FoodNonPerishable", "tag:FirstAid" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:LiquidBlood", "tag:BrokenWeapon", "tag:FoodPetFood", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.02,
        affinityBuyback = 0.66,
    },
    budgetMultiplier = 0.95,
    capacityMultiplier = 1.10,
    fluidReserves = { Water = 15.0 },
    visual = {
        visualProfile = "dt_trader_outfitter",
        clothing = {
            { type = "Base.Jacket_Padded", wornSlot = "Jacket" },
            { type = "Base.Trousers_DefaultTEXTURE", wornSlot = "Pants" },
            { type = "Base.Shoes_Black", wornSlot = "Shoes" },
            { type = "Base.Bag_BigHikingBag", wornSlot = "Back" },
        },
    },
})
