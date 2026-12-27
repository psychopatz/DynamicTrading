local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("medic") then
    require "PsychopatzCore/Definitions/Archetypes/Medic"
end

Actors.Archetypes:Extend("medic", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { military = 3, commercial = 3, default = 2 },
            guaranteedStock = {
                { fullType = "Base.Bandage", minQty = 4, maxQty = 10, chance = 1.0, restock = true },
                { fullType = "Base.Disinfectant", minQty = 1, maxQty = 3, chance = 0.85, restock = true },
                { fullType = "Base.Pills", minQty = 1, maxQty = 3, chance = 0.75, restock = true },
                { tag = "FirstAid", count = 2, minQty = 2, maxQty = 5, preferModded = true, restock = true },
                { tag = "LiquidWater", count = 1, minQty = 2, maxQty = 5, restock = true },
            },
            stockPolicy = {
                categories = { "Medical" },
                subcategories = { "Medical.FirstAid", "Liquid.Medical", "Liquid.Water", "Container.MedicalKit", "Building.Medical" },
                secondarySubcategories = { "Misc.Safety", "Literature.SkillBook" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.0,
                quantityRange = { 2, 5 },
            },
            buyPolicy = {
                prefers = { "cat:Medical", "tag:FirstAid", "sub:Liquid.Medical", "tag:LiquidWater", "sub:Container.MedicalKit", "sub:Building.Medical", "sub:Misc.Safety" },
                accepts = { "cat:Food", "cat:Container", "tag:ElectronicsBattery", "tag:LiteratureRecipe" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:Smoking", "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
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
        },
    },
})
