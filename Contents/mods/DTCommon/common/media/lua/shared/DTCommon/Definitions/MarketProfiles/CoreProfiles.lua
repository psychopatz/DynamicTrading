-- Built-in settlement market baseline profiles covering all 13 MarketSense categories.
local Profiles = require "DTCommon/Registries/MarketProfileRegistry"

Profiles.Register("default", {
    wealth = 0.5,
    categories = {
        Food = { supply = 0.5, demand = 0.5 },
        Beverage = { supply = 0.5, demand = 0.5 },
        Liquid = { supply = 0.5, demand = 0.5 },
        Medical = { supply = 0.5, demand = 0.5 },
        Tool = { supply = 0.5, demand = 0.5 },
        Weapon = { supply = 0.5, demand = 0.5 },
        Clothing = { supply = 0.5, demand = 0.5 },
        Container = { supply = 0.5, demand = 0.5 },
        Electronics = { supply = 0.5, demand = 0.5 },
        Literature = { supply = 0.5, demand = 0.5 },
        Building = { supply = 0.5, demand = 0.5 },
        Resource = { supply = 0.5, demand = 0.5 },
        Misc = { supply = 0.5, demand = 0.5 },
    },
})

Profiles.Register("farm", {
    wealth = 0.6,
    categories = {
        Food = { supply = 0.85, demand = 0.25 },
        Beverage = { supply = 0.70, demand = 0.35 },
        Liquid = { supply = 0.45, demand = 0.65 },
        Medical = { supply = 0.35, demand = 0.70 },
        Tool = { supply = 0.60, demand = 0.45 },
        Weapon = { supply = 0.40, demand = 0.60 },
        Clothing = { supply = 0.50, demand = 0.55 },
        Container = { supply = 0.55, demand = 0.50 },
        Electronics = { supply = 0.30, demand = 0.65 },
        Literature = { supply = 0.45, demand = 0.50 },
        Building = { supply = 0.65, demand = 0.45 },
        Resource = { supply = 0.70, demand = 0.40 },
        Misc = { supply = 0.55, demand = 0.45 },
    },
})

Profiles.Register("military", {
    wealth = 0.65,
    categories = {
        Food = { supply = 0.35, demand = 0.75 },
        Beverage = { supply = 0.45, demand = 0.70 },
        Liquid = { supply = 0.70, demand = 0.65 },
        Medical = { supply = 0.65, demand = 0.80 },
        Tool = { supply = 0.65, demand = 0.60 },
        Weapon = { supply = 0.80, demand = 0.70 },
        Clothing = { supply = 0.70, demand = 0.50 },
        Container = { supply = 0.65, demand = 0.55 },
        Electronics = { supply = 0.70, demand = 0.65 },
        Literature = { supply = 0.35, demand = 0.55 },
        Building = { supply = 0.55, demand = 0.60 },
        Resource = { supply = 0.50, demand = 0.65 },
        Misc = { supply = 0.45, demand = 0.50 },
    },
})

Profiles.Register("industrial", {
    wealth = 0.62,
    categories = {
        Food = { supply = 0.40, demand = 0.70 },
        Beverage = { supply = 0.45, demand = 0.60 },
        Liquid = { supply = 0.80, demand = 0.45 },
        Medical = { supply = 0.40, demand = 0.65 },
        Tool = { supply = 0.82, demand = 0.35 },
        Weapon = { supply = 0.45, demand = 0.55 },
        Clothing = { supply = 0.55, demand = 0.50 },
        Container = { supply = 0.68, demand = 0.42 },
        Electronics = { supply = 0.72, demand = 0.50 },
        Literature = { supply = 0.40, demand = 0.45 },
        Building = { supply = 0.85, demand = 0.35 },
        Resource = { supply = 0.82, demand = 0.35 },
        Misc = { supply = 0.55, demand = 0.45 },
    },
})

Profiles.Register("refugee", {
    wealth = 0.22,
    categories = {
        Food = { supply = 0.20, demand = 0.90 },
        Beverage = { supply = 0.22, demand = 0.85 },
        Liquid = { supply = 0.25, demand = 0.85 },
        Medical = { supply = 0.20, demand = 0.90 },
        Tool = { supply = 0.30, demand = 0.72 },
        Weapon = { supply = 0.25, demand = 0.70 },
        Clothing = { supply = 0.35, demand = 0.65 },
        Container = { supply = 0.30, demand = 0.70 },
        Electronics = { supply = 0.20, demand = 0.55 },
        Literature = { supply = 0.30, demand = 0.45 },
        Building = { supply = 0.28, demand = 0.78 },
        Resource = { supply = 0.32, demand = 0.72 },
        Misc = { supply = 0.42, demand = 0.50 },
    },
})

Profiles.Register("commercial", {
    wealth = 0.70,
    categories = {
        Food = { supply = 0.55, demand = 0.60 },
        Beverage = { supply = 0.70, demand = 0.45 },
        Liquid = { supply = 0.50, demand = 0.60 },
        Medical = { supply = 0.68, demand = 0.55 },
        Tool = { supply = 0.50, demand = 0.55 },
        Weapon = { supply = 0.42, demand = 0.62 },
        Clothing = { supply = 0.78, demand = 0.40 },
        Container = { supply = 0.75, demand = 0.42 },
        Electronics = { supply = 0.72, demand = 0.48 },
        Literature = { supply = 0.78, demand = 0.38 },
        Building = { supply = 0.42, demand = 0.58 },
        Resource = { supply = 0.40, demand = 0.62 },
        Misc = { supply = 0.72, demand = 0.40 },
    },
})
