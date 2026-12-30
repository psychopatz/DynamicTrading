local Actors = (PsychopatzCore and PsychopatzCore.Actors) or require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("archivist") then
    require "PsychopatzCore/Definitions/Archetypes/Archivist"
end

Actors.Archetypes:Extend("archivist", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",
            excludeFromMerchantPool = false,
            profileBias = { commercial = 5, default = 2 },
            guaranteedStock = {
                { tag = "SkillBook", count = 2, minQty = 1, maxQty = 2, preferModded = true, restock = true },
                { tag = "LiteratureRecipe", count = 2, minQty = 1, maxQty = 2, restock = true },
                { tag = "LiteratureMap", count = 1, minQty = 1, maxQty = 2, chance = 0.85, restock = true },
            },
            stockPolicy = {
                categories = { "Literature" },
                subcategories = {
                    "Literature.SkillBook", "Literature.Recipe", "Literature.Map",
                    "Misc.Entertainment", "Container.General", "Electronics.Entertainment",
                },
                secondarySubcategories = { "Electronics.Audio", "Building.WallDecor" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = true,
                quantityScale = 1.0,
                quantityRange = { 1, 3 },
            },
            buyPolicy = {
                prefers = {
                    "cat:Literature", "tag:SkillBook", "tag:LiteratureRecipe", "tag:LiteratureMap",
                    "sub:Misc.Entertainment", "sub:Container.General", "sub:Electronics.Entertainment",
                },
                accepts = { "sub:Electronics.Audio", "sub:Building.WallDecor", "tag:LiquidWater", "tag:FoodNonPerishable", "tag:FirstAid" },
                refuses = {
                    "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:GardeningFertilizer",
                    "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
                },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.10,
                buySpread = 1.04,
                affinityBuyback = 0.70,
            },
            budgetMultiplier = 1.00,
            capacityMultiplier = 0.95,
            fluidReserves = { Water = 15.0 },
        },
    },
})
