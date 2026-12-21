-- Built-in gear, arms, and construction trader specialties.
local Specialties = require "DTCommon/Registries/SpecialtyRegistry"

Specialties.Register({
    id = "arms",
    label = "Arms Dealer",
    categories = { "Weapon", "Container", "Clothing" },
    subcategories = { "Weapon.Ammo", "Weapon.Firearm", "Weapon.Melee" },
    budgetMultiplier = 1.35,
    buySpread = 1.06,
    affinityBuyback = 0.70,
    quantityScale = 0.85,
    quantityRange = { 1, 3 },
    profileBias = { military = 5, default = 2 },
})

Specialties.Register({
    id = "quartermaster",
    label = "Quartermaster",
    categories = { "Tool", "Resource", "Container", "Building" },
    budgetMultiplier = 1.15,
    buySpread = 1.03,
    affinityBuyback = 0.68,
    quantityScale = 1.0,
    quantityRange = { 1, 4 },
    profileBias = { military = 3, farm = 3, industrial = 3, default = 2 },
})

Specialties.Register({
    id = "outfitter",
    label = "Outfitter",
    categories = { "Clothing", "Container", "Tool" },
    budgetMultiplier = 0.95,
    buySpread = 1.02,
    affinityBuyback = 0.66,
    quantityScale = 1.0,
    quantityRange = { 1, 3 },
    profileBias = { commercial = 4, default = 2 },
})

Specialties.Register({
    id = "builder",
    label = "Builder",
    categories = { "Building", "Resource", "Tool" },
    budgetMultiplier = 1.05,
    buySpread = 1.02,
    affinityBuyback = 0.68,
    quantityScale = 1.25,
    quantityRange = { 2, 6 },
    profileBias = { farm = 3, industrial = 4, default = 2 },
})
