local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"

Archetypes.Register("scavenger", {
    label = "Scavenger",
    tier = "merchant",
    excludeFromMerchantPool = false,
    profileBias = { default = 3, farm = 2 },
    occupationHints = { "Scavenger", "Burglar", "Unemployed", "Looter", "Survivalist", "Drifter" },
    guaranteedStock = {
        { tag = "ResourceParts", count = 2, minQty = 2, maxQty = 5, restock = true },
        { tag = "FoodNonPerishable", count = 1, minQty = 1, maxQty = 3, restock = true },
        { tag = "Tool", count = 1, minQty = 1, maxQty = 2, chance = 0.80, restock = true },
    },
    stockPolicy = {
        categories = { "Misc", "Resource", "Tool", "Food", "Literature" },
        secondaryCategories = { "Container", "Clothing", "Medical" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,
        allowNoveltyJunk = true,
        quantityScale = 1.0,
        quantityRange = { 1, 4 },
    },
    buyPolicy = {
        prefers = { "cat:Resource", "cat:Tool", "tag:ResourceParts", "tag:MaterialFireSource", "tag:LiteratureRecipe" },
        accepts = { "cat:Food", "cat:Beverage", "cat:Medical", "cat:Container", "cat:Electronics", "cat:Literature" },
        refuses = { "tag:Quality.Waste", "tag:LiquidBlood" },
        acceptOffTrade = true,
        salvageBroken = true,
        maxHoldMultiplier = 1.0,
        buySpread = 1.08,
        affinityBuyback = 0.62,
    },
    budgetMultiplier = 0.85,
    capacityMultiplier = 1.00,
    fluidReserves = { Water = 15.0 },
    visual = {
        visualProfile = "dt_trader_scavenger",
        clothing = {
            { type = "Base.HoodieDOWN_GreenTINT", wornSlot = "Sweater" },
            { type = "Base.Trousers_JeanBaggy", wornSlot = "Pants" },
            { type = "Base.Shoes_ArmyBoots", wornSlot = "Shoes" },
            { type = "Base.Bag_DuffelBag", wornSlot = "Back" },
        },
    },
})
