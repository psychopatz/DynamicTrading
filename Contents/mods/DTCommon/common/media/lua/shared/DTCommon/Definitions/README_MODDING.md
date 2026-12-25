# DynamicTrading — Modding & Addon Guide

This guide ships directly inside `DTCommon/common/media/lua/shared/DTCommon/Definitions/` so you can extend DynamicTrading's economy without editing any core DynamicTrading files or maintaining shims.

Every definition file is **self-registering**: drop a `.lua` file anywhere in your mod's `common/media/lua/shared/` directory, `require` the canonical registry under `DTCommon/Registries/`, and call `Register(...)` (or call the `DTCommon.Register*` helper directly). Project Zomboid automatically loads every file in `shared/`, and `require` guarantees the registry loads first regardless of mod or folder order. Just list `DTCommon` in your `mod.info` `require=`.

---

## 1. Register a Custom Market Event

```lua
-- File: Contents/mods/MyMod/common/media/lua/shared/MyMod_CoffeeEvent.lua
local Registry = require "DTCommon/Registries/MarketEventRegistry"

Registry.Register("coffee_craze", {
    type = "coffee_craze",
    convoTopic = "coffee_craze", -- matches dialogue dt.trader.market_rumors
    importance = 2,
    wanted = true,               -- optional: auto-generates a Wanted Order while active
    wantedBonus = 1.10,          -- optional: buyback target (capped by no-arbitrage)
    headlineKey = "MyMod_CoffeeCraze_Headline",
    headlineFallback = "{target} craze in {settlement}",
    descriptionKey = "MyMod_CoffeeCraze_Description",
    defaultCause = "rumor",

    -- Trigger kinds: "item_flow", "category_pressure", "opportunity", or "custom"
    trigger = {
        kind = "custom",
        targetKey = "Base.Coffee2",
        targetLabel = "Coffee",
        durationHours = 18,
        cooldownHours = 36,
        evaluate = function(market, ctx)
            -- Return true to activate, or false to skip
            return (market.wealth or 0.5) >= 0.55
        end,
        shouldClear = function(event, market, ctx)
            return false -- let durationHours expire naturally
        end,
    },

    buildModifiers = function(targetKey, extra)
        return {
            {
                marketTag = "item:" .. tostring(targetKey),
                supplyDelta = -0.25,
                demandDelta = 0.35,
                availabilityMultiplier = 0.65,
                priceMultiplier = 1.45,
            },
        }
    end,
})
```

### Supported Modifier Selectors
- `item:<fullType>` (e.g., `item:Base.Cabbage` or `item:Brita.AR15`)
- `sub:<Category.Subcategory>` (e.g., `sub:Liquid.Fuel`, `sub:Beverage.Water`)
- `tag:<ExpandedTag>` (e.g., `tag:Rarity.Rare`, `tag:Theme.Winter`)
- `cat:<Category>` or bare `<Category>` (e.g., `cat:Medical`)

### Built-in Trigger Kinds
- `item_flow`: `{ enterMin?, clearMax?, enterMax?, clearMin?, durationHours, cooldownHours }`
- `category_pressure`: `{ enterSupplyMax?, enterDemandMin?, enterSupplyMin?, enterDemandMax?, clearSupplyMin?, clearDemandMax?, clearSupplyMax?, clearDemandMin?, durationHours, cooldownHours }`
- `opportunity`: `{ bucketHours, chancePercent, minWealth?, targetKey, targetLabel, durationHours, cooldownHours }`
- `custom`: `{ targetKey, targetLabel, durationHours, cooldownHours, evaluate(market, ctx), shouldClear(event, market, ctx) }`

---

## 2. Register or Extend a Trader Archetype

Base actor archetypes (label, outfits, skills, starter loadout) live in
`PsychopatzCore` under `common/media/lua/shared/PsychopatzCore/Definitions/Archetypes/`.
Drop one file per archetype extension under your mod's `common/media/lua/shared/` directory
and attach commerce metadata under the `dt.trade` extension namespace:

```lua
-- File: Contents/mods/MyMod/common/media/lua/shared/MyMod_ApothecaryArchetype.lua
local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
if not Actors.Archetypes:Get("medic") then
    -- Base Core archetypes auto-load via PsychopatzCore; require only the parent if running standalone tests.
end

-- Register a new base archetype in Core first if it does not already exist,
-- or call Extend directly for built-in IDs (general, medic, mechanic,
-- provisioner, builder, scavenger, arms, quartermaster, outfitter, tech, drifter):
Actors.Archetypes:Extend("medic", {
    extensions = {
        ["dt.trade"] = {
            tier = "merchant",                    -- "merchant" | "scrap"
            excludeFromMerchantPool = false,
            profileBias = { commercial = 4, military = 2, default = 2 },

            -- Shelf 0: Guaranteed / Fixed Sellable Stock (exact fullTypes and/or MarketSense selectors)
            guaranteedStock = {
                { fullType = "Base.Bandage", minQty = 3, maxQty = 8, chance = 1.0, restock = true },
                { tag = "FirstAid", count = 2, minQty = 1, maxQty = 4, preferModded = true, restock = true },
            },

            -- Shelves 1-4: Curated Dynamic Stock Policy
            stockPolicy = {
                categories = { "Medical", "Beverage" },
                subcategories = { "Beverage.Water", "Liquid.Medical" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
                quantityScale = 1.1,
                quantityRange = { 1, 4 },
            },

            -- Server-Authoritative Trader Appetite (Wants & Refusals)
            buyPolicy = {
                prefers = { "cat:Medical", "tag:FirstAid", "tag:LiquidMedical" },
                accepts = { "cat:Food", "cat:Container", "tag:BeverageWater" },
                refuses = { "tag:Trade.Unsellable", "tag:GardeningCompost", "tag:LiquidHairDye", "tag:Smoking" },
                acceptOffTrade = false,
                salvageBroken = false,
                maxHoldMultiplier = 1.0,
                buySpread = 1.03,
                affinityBuyback = 0.74,
            },

            budgetMultiplier = 1.15,
            capacityMultiplier = 1.00,
            fluidReserves = { Water = 25.0 },
        },
    },
})
```

Every `guaranteedStock` entry is checked against `Stock.Price` and `MarketSenseGateway.Get`, so blacklisted or missing items are skipped cleanly without error. You can also call `DTCommon.RegisterTraderArchetype("id", def)` directly.

---

## 3. Register a Custom Settlement Market Profile

```lua
DTCommon.RegisterMarketProfile("harbor", {
    wealth = 0.68,
    categories = {
        Food = { supply = 0.72, demand = 0.40 },
        Liquid = { supply = 0.78, demand = 0.48 },
        Container = { supply = 0.80, demand = 0.35 },
        Tool = { supply = 0.65, demand = 0.50 },
    },
})
```

---

## 4. Register a Custom B42 Fluid

```lua
DTCommon.RegisterFluidCommerce("Biodiesel", {
    baseRatePerLiter = 36,
    selector = "sub:Liquid.Fuel",
    referenceItem = "MyMod.BiodieselCan", -- optional MarketSense item to strip vessel value from
    fluidCapacity = 10,
    category = "Liquid",
})
```

---

## 5. Extend Trader Market Rumor Dialogue (`Dialogue`)

Add a self-registering Lua pack under `Contents/mods/MyMod/common/media/lua/shared/MyMod/Dialogue/my_rumors.lua` (PZ Build 42 loads it automatically; no manifest or `Dialogue` registration needed):
```lua
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    id = "mymod.market_rumors",
    owner = "MyModID",
    pools = {
        ["dt.trader.market_rumors"] = {
            {
                id = "coffee_craze",
                when = { topic = "coffee_craze", requiresTokens = { "market.settlement", "market.target_label" } },
                lines = {
                    "Everyone in {market.settlement} is tearing the town apart for {market.target_label}.",
                },
            },
        },
    },
})
```
Available tokens: `{market.settlement}`, `{market.event_type}`, `{market.target_label}`, `{market.cause}`, `{market.actor}`, `{market.wanted_label}`.
