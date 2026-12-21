-- Built-in B42 fluid commerce metadata definitions.
local Fluids = require "DTCommon/Registries/FluidCommerceRegistry"

Fluids.Register("Petrol", {
    baseRatePerLiter = 40,
    selector = "sub:Liquid.Fuel",
    referenceItem = "Base.PetrolCan",
    fluidCapacity = 10,
    category = "Liquid",
})

Fluids.Register("Gasoline", {
    baseRatePerLiter = 40,
    selector = "sub:Liquid.Fuel",
    referenceItem = "Base.PetrolCan",
    fluidCapacity = 10,
    category = "Liquid",
})

Fluids.Register("Fuel", {
    baseRatePerLiter = 40,
    selector = "sub:Liquid.Fuel",
    fluidCapacity = 10,
    category = "Liquid",
})

Fluids.Register("Water", {
    baseRatePerLiter = 12,
    selector = "sub:Beverage.Water",
    referenceItem = "Base.WaterBottle",
    fluidCapacity = 1,
    category = "Beverage",
})

Fluids.Register("TaintedWater", {
    baseRatePerLiter = 2,
    selector = "sub:Beverage.Water",
    fluidCapacity = 1,
    category = "Beverage",
})

Fluids.Register("Milk", {
    baseRatePerLiter = 18,
    selector = "cat:Beverage",
    fluidCapacity = 1,
    category = "Beverage",
})

Fluids.Register("Bleach", {
    baseRatePerLiter = 20,
    selector = "cat:Liquid",
    fluidCapacity = 1,
    category = "Liquid",
})

Fluids.Register("Alcohol", {
    baseRatePerLiter = 35,
    selector = "cat:Liquid",
    fluidCapacity = 1,
    category = "Liquid",
})

Fluids.Register("Whiskey", {
    baseRatePerLiter = 55,
    selector = "cat:Beverage",
    fluidCapacity = 1,
    category = "Beverage",
})

Fluids.Register("Beer", {
    baseRatePerLiter = 22,
    selector = "cat:Beverage",
    fluidCapacity = 1,
    category = "Beverage",
})

Fluids.Register("Wine", {
    baseRatePerLiter = 38,
    selector = "cat:Beverage",
    fluidCapacity = 1,
    category = "Beverage",
})
