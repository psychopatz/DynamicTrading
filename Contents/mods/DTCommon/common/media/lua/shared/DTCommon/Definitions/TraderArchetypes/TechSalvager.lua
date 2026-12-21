local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("tech_salvager", {
    label = "Tech Salvager",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { commercial = 3, industrial = 3, default = 2 },
    occupationHints = { "Electrician", "Technician", "Scientist", "Hacker", "Radio", "IT" },
    guaranteedStock = {
        { tag = "ElectronicsBattery", count = 2, minQty = 2, maxQty = 6, restock = true },
        { tag = "ElectronicsFlashlight", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
        { tag = "ElectronicsRadio", count = 1, minQty = 1, maxQty = 1, chance = 0.70, preferModded = true, restock = true },
    },
    stockPolicy = {
        categories = { "Electronics", "Literature", "Tool", "Resource" },
        secondaryCategories = { "Container" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 0.9,
        quantityRange = { 1, 3 },
    },
    buyPolicy = {
        prefers = { "cat:Electronics", "tag:ElectronicsBattery", "tag:ElectronicsRadio", "tag:ElectronicsGenerator", "tag:SkillBook", "tag:LiteratureRecipe" },
        accepts = { "cat:Tool", "tag:ResourceParts", "tag:ResourceMetal", "tag:BeverageWater", "tag:FoodNonPerishableCanned" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:LiquidBlood", "tag:FoodPetFood", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.05,
        affinityBuyback = 0.70,
    },
    budgetMultiplier = 1.15,
    capacityMultiplier = 0.95,
    fluidReserves = { Water = 15.0 },
    visual = {
        visualProfile = "dt_trader_tech",
        clothing = {
            { type = "Base.Vest_Hunting_Grey", wornSlot = "TorsoExtra" },
            { type = "Base.Shirt_FormalWhite", wornSlot = "Shirt" },
            { type = "Base.Trousers_DefaultTEXTURE", wornSlot = "Pants" },
            { type = "Base.Shoes_Black", wornSlot = "Shoes" },
            { type = "Base.Bag_NormalHikingBag", wornSlot = "Back" },
        },
    },
})
