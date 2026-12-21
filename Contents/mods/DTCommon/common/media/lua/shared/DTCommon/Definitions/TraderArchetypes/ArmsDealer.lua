local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("arms", {
    label = "Arms Dealer",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { military = 5, default = 2 },
    occupationHints = { "Veteran", "PoliceOfficer", "SecurityGuard", "Soldier", "Hunter", "Gunsmith" },
    guaranteedStock = {
        { tag = "AmmoBox", count = 2, minQty = 2, maxQty = 6, preferModded = true, restock = true },
        { tag = "WeaponMelee", count = 1, minQty = 1, maxQty = 2, restock = true },
        { tag = "Firearm", count = 1, minQty = 1, maxQty = 1, chance = 0.75, preferModded = true, restock = true },
    },
    stockPolicy = {
        categories = { "Weapon", "Container", "Clothing" },
        subcategories = { "Weapon.Ammo", "Weapon.Firearm", "Weapon.Melee" },
        secondaryCategories = { "Resource", "Medical" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = false,
        quantityScale = 0.85,
        quantityRange = { 1, 3 },
    },
    buyPolicy = {
        prefers = { "cat:Weapon", "tag:Ammo", "tag:AmmoBox", "tag:Firearm", "tag:WeaponPart", "tag:ProtectiveGear" },
        accepts = { "tag:ContainerBag", "tag:FirstAid", "tag:BeverageWater", "tag:FoodNonPerishableCanned", "tag:ResourceMetal" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:LiquidHairDye", "tag:LiquidBlood", "tag:FoodPetFood", "tag:Smoking",
        },
        acceptOffTrade = false,
        salvageBroken = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.06,
        affinityBuyback = 0.70,
    },
    budgetMultiplier = 1.35,
    capacityMultiplier = 1.05,
    fluidReserves = { Water = 15.0 },
    visual = {
        visualProfile = "dt_trader_arms",
        clothing = {
            { type = "Base.Jacket_ArmyCamoGreen", wornSlot = "Jacket" },
            { type = "Base.Trousers_ArmyService", wornSlot = "Pants" },
            { type = "Base.Shoes_ArmyBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_ALICEpack_Army", wornSlot = "Back" },
        },
    },
})
