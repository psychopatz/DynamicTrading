-- Built-in trade, fuel, tech, general, and scrap barter specialties.
local Specialties = require "DTCommon/Registries/SpecialtyRegistry"

Specialties.Register({
    id = "mechanic_fuel",
    label = "Fuel & Mechanic",
    categories = { "Liquid", "Tool", "Electronics", "Resource" },
    subcategories = { "Liquid.Fuel" },
    budgetMultiplier = 1.20,
    buySpread = 1.05,
    affinityBuyback = 0.70,
    quantityScale = 1.1,
    quantityRange = { 1, 4 },
    profileBias = { industrial = 5, military = 2, default = 2 },
})

Specialties.Register({
    id = "tech_salvager",
    label = "Tech Salvager",
    categories = { "Electronics", "Literature", "Tool", "Resource" },
    budgetMultiplier = 1.15,
    buySpread = 1.05,
    affinityBuyback = 0.70,
    quantityScale = 0.9,
    quantityRange = { 1, 3 },
    profileBias = { commercial = 3, industrial = 3, default = 2 },
})

Specialties.Register({
    id = "general",
    label = "General Merchant",
    categories = {
        "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
        "Clothing", "Container", "Electronics", "Literature", "Building",
        "Resource", "Misc",
    },
    budgetMultiplier = 1.00,
    buySpread = 1.04,
    affinityBuyback = 0.65,
    quantityScale = 1.0,
    quantityRange = { 1, 4 },
    profileBias = { default = 3, commercial = 3 },
})

Specialties.Register({
    id = "survivor_junk",
    label = "Scavenger",
    categories = { "Misc", "Resource", "Literature", "Clothing" },
    budgetMultiplier = 0.25,
    buySpread = 1.12,
    affinityBuyback = 0.55,
    quantityScale = 0.75,
    quantityRange = { 1, 2 },
    itemCount = 4,
    maxBasePrice = 60,
    tier = "scrap",
    excludeFromMerchantPool = true,
})
