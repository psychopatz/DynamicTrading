local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("quartermaster", {
    label = "Quartermaster",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { military = 3, farm = 3, industrial = 3, default = 2 },
    occupationHints = { "Quartermaster", "Logistics", "Warehouse", "FireOfficer", "Foreman" },
    guaranteedStock = {
        { tag = "ResourceHardware", count = 2, minQty = 3, maxQty = 10, restock = true },
        { tag = "Tool", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
        { tag = "ContainerBag", count = 1, minQty = 1, maxQty = 2, chance = 0.70, restock = true },
    },
    stockPolicy = {
        categories = { "Tool", "Resource", "Container", "Building" },
        secondaryCategories = { "Medical", "Clothing" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 1.0,
        quantityRange = { 1, 4 },
    },
    buyPolicy = {
        prefers = { "cat:Tool", "cat:Resource", "cat:Container", "cat:Building", "tag:ResourceHardware" },
        accepts = { "tag:FoodNonPerishable", "tag:BeverageWater", "tag:FirstAid", "tag:LiquidFuel", "tag:ProtectiveGear" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:LiquidHairDye",
            "tag:LiquidBlood", "tag:FoodPetFood", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = true,
        maxHoldMultiplier = 1.15,
        buySpread = 1.03,
        affinityBuyback = 0.68,
    },
    budgetMultiplier = 1.15,
    capacityMultiplier = 1.25,
    fluidReserves = { Water = 20.0, Petrol = 10.0 },
    visual = {
        visualProfile = "dt_trader_quartermaster",
        clothing = {
            { type = "Base.Jacket_Ranger", wornSlot = "Jacket" },
            { type = "Base.Trousers_Ranger", wornSlot = "Pants" },
            { type = "Base.Shoes_ArmyBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_ALICEpack", wornSlot = "Back" },
        },
    },
})
