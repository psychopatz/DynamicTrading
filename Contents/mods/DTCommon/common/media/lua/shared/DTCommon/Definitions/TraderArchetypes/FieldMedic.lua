local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("medic", {
    label = "Field Medic",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { military = 3, commercial = 3, default = 2 },
    occupationHints = { "Doctor", "Nurse", "Paramedic", "FirstAid", "Medic", "Surgeon" },
    guaranteedStock = {
        { fullType = "Base.Bandage", minQty = 4, maxQty = 10, chance = 1.0, restock = true },
        { fullType = "Base.Disinfectant", minQty = 1, maxQty = 3, chance = 0.85, restock = true },
        { fullType = "Base.Pills", minQty = 1, maxQty = 3, chance = 0.75, restock = true },
        { tag = "FirstAid", count = 2, minQty = 2, maxQty = 5, preferModded = true, restock = true },
        { tag = "BeverageWater", count = 1, minQty = 2, maxQty = 5, restock = true },
    },
    stockPolicy = {
        categories = { "Medical", "Beverage", "Liquid" },
        subcategories = { "Beverage.Water", "Liquid.Medical" },
        secondaryCategories = { "Container", "Literature" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.0,
        quantityRange = { 2, 5 },
    },
    buyPolicy = {
        prefers = { "cat:Medical", "tag:FirstAid", "tag:LiquidMedical", "tag:BeverageWater" },
        accepts = { "cat:Food", "cat:Container", "tag:ElectronicsBattery", "tag:LiteratureRecipe" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:Smoking", "tag:LiquidHairDye", "tag:LiquidBlood", "tag:BrokenWeapon", "tag:FoodPetFood",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.04,
        affinityBuyback = 0.72,
    },
    budgetMultiplier = 1.10,
    capacityMultiplier = 1.00,
    fluidReserves = { Water = 25.0 },
    visual = {
        visualProfile = "dt_trader_medic",
        clothing = {
            { type = "Base.JacketLong_Doctor", wornSlot = "Jacket" },
            { type = "Base.Trousers_Suit", wornSlot = "Pants" },
            { type = "Base.Shoes_Black", wornSlot = "Shoes" },
            { type = "Base.Bag_DuffelBag", wornSlot = "Back" },
        },
    },
})
