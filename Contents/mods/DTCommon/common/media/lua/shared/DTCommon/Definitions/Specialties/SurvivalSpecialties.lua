-- Built-in survival trader specialties.
local Specialties = require "DTCommon/Registries/SpecialtyRegistry"

Specialties.Register({
    id = "provisioner",
    label = "Provisioner",
    categories = { "Food", "Beverage" },
    subcategories = { "Beverage.Water" },
    budgetMultiplier = 0.95,
    buySpread = 1.02,
    affinityBuyback = 0.70,
    quantityScale = 1.2,
    quantityRange = { 2, 6 },
    profileBias = { farm = 5, default = 2 },
})

Specialties.Register({
    id = "medic",
    label = "Field Medic",
    categories = { "Medical", "Beverage", "Liquid" },
    subcategories = { "Beverage.Water" },
    budgetMultiplier = 1.10,
    buySpread = 1.04,
    affinityBuyback = 0.72,
    quantityScale = 1.0,
    quantityRange = { 2, 5 },
    profileBias = { military = 3, commercial = 3, default = 2 },
})

Specialties.Register({
    id = "scavenger",
    label = "Scavenger",
    categories = { "Misc", "Resource", "Tool", "Food", "Literature" },
    budgetMultiplier = 0.85,
    buySpread = 1.08,
    affinityBuyback = 0.62,
    quantityScale = 1.0,
    quantityRange = { 1, 5 },
    profileBias = { default = 3, farm = 2 },
})
