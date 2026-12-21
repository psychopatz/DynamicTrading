local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("drifter") then
    require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"
end

Actors.Archetypes:Extend("drifter", {
    extensions = {
        ["dt.trade"] = {
            tier = "scrap",
            excludeFromMerchantPool = true,
            guaranteedStock = {
                { tag = "ResourceParts", count = 1, minQty = 1, maxQty = 2, chance = 0.70, restock = true },
            },
            stockPolicy = {
                categories = { "Misc", "Resource", "Literature", "Clothing" },
                includeSurvivalStaples = false,
                allowFreshPerishables = false,
                allowNoveltyJunk = true,
                quantityScale = 0.75,
                quantityRange = { 1, 2 },
                itemCount = 6,
                maxBasePrice = 60,
            },
            buyPolicy = {
                prefers = { "tag:FoodNonPerishable", "tag:BeverageWater", "tag:FirstAid" },
                accepts = { "cat:Food", "cat:Beverage", "cat:Medical", "cat:Resource", "cat:Tool" },
                refuses = { "tag:Quality.Waste", "tag:LiquidBlood", "tag:LiquidHairDye" },
                acceptOffTrade = true,
                salvageBroken = true,
                maxHoldMultiplier = 0.75,
                buySpread = 1.12,
                affinityBuyback = 0.55,
            },
            budgetMultiplier = 0.25,
            capacityMultiplier = 0.85,
            fluidReserves = { Water = 5.0 },
        },
    },
})
