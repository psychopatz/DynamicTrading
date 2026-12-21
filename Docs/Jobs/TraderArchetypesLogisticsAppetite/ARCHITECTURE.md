# Architecture — Trader Archetypes, Logistics & Appetite Pipeline

## 1. Strict Authority Boundary (Zero Split Systems)

| Layer | Owner | Owns | Must Never Own |
| :--- | :--- | :--- | :--- |
| **Immutable Item Intelligence** | **MarketSense** | Taxonomy (`category`, `subcategory`, flat tokens like `FirstAid`, `Smoking`, `Quality.Waste`, `LiquidHairDye`), immutable `intrinsicPrice`, live instance valuation, `SampleItems`, and active `GetPriceScaleFactor()` / policy scale. | Trader archetypes, stock curation, carrying weights, buy refusals, or settlement budgets. |
| **Generic Trade UI Primitives** | **psychopatzCore** | Generic `PsychopatzTradeWindow` / `PsychopatzTradeEndpoint` support for optional `row.maxAcceptQty`, `row.refused == true`, and `row.refusedReason` display (muted/disabled `+` control). | Any DynamicTrading refusal logic, archetype names, or pricing formulas. |
| **Unified Trader Archetypes, Logistics & Appetite** | **DynamicTrading** (`DTCommon`, `DTAbstract`, `DTHoomans`) | Self-registering `TraderArchetypeRegistry` (`common/`), `guaranteedStock`, `TraderCapacity`, curated weight-aware `StockGenerator`, MarketSense-indexed budgets/treasuries, 5-stage `TraderAppetite`, personal quirks, `.convo` buy-policy discovery, and `DTHoomans` occupation/visual parity. | Hardcoded vanilla-only item lists without MarketSense fallback, or shadow registries in `42.23/`. |

---

## 2. Self-Registering `TraderArchetypeRegistry` (`common/`, 1 File = 1 Archetype)

Replace `Registries/SpecialtyRegistry.lua` and grouped `Definitions/Specialties/*.lua` cleanly (zero shims, zero duplicate registries) with one canonical self-registering layout matching `MarketEvents/*.lua`:

```text
Contents/mods/DTCommon/common/media/lua/shared/DTCommon/
├── Registries/
│   ├── TraderArchetypeRegistry.lua      -- Register(id, def), Get, List, PickForSeed, PickForOccupation, DeriveBudget
│   └── LoadBuiltins.lua                 -- Loads all 4 registries + all built-in self-registering files
└── Definitions/
    ├── README_MODDING.md                -- Updated shipped guide for self-registering archetypes + guaranteedStock + buyPolicy
    └── TraderArchetypes/
        ├── FieldMedic.lua               -- id = "medic"
        ├── Provisioner.lua              -- id = "provisioner"
        ├── ArmsDealer.lua               -- id = "arms"
        ├── Quartermaster.lua            -- id = "quartermaster"
        ├── FuelMechanic.lua             -- id = "mechanic_fuel"
        ├── Builder.lua                  -- id = "builder"
        ├── Outfitter.lua                -- id = "outfitter"
        ├── TechSalvager.lua             -- id = "tech_salvager"
        ├── Scavenger.lua                -- id = "scavenger"
        ├── GeneralMerchant.lua          -- id = "general"
        └── SurvivorBarter.lua           -- id = "survivor_junk" (tier = "scrap", excludeFromMerchantPool = true)
```

### Canonical Archetype Schema
```lua
Archetypes.Register("medic", {
    label = "Field Medic",
    tier = "merchant",                    -- "merchant" | "scrap"
    excludeFromMerchantPool = false,
    profileBias = { military = 3, commercial = 3, default = 2 },
    occupationHints = { "Doctor", "Nurse", "Paramedic", "FirstAid" },

    -- Shelf 0: Guaranteed / Fixed Sellable Stock (exact fullTypes AND/OR MarketSense selectors)
    guaranteedStock = {
        { fullType = "Base.Bandage",      minQty = 4, maxQty = 10, chance = 1.0,  restock = true },
        { fullType = "Base.Disinfectant", minQty = 1, maxQty = 3,  chance = 0.85, restock = true },
        { fullType = "Base.Pills",        minQty = 1, maxQty = 3,  chance = 0.75, restock = true },
        { tag = "FirstAid",               count = 2,  minQty = 2, maxQty = 5, preferModded = true, restock = true },
        { tag = "BeverageWater",          count = 1,  minQty = 2, maxQty = 5, restock = true },
    },

    -- Shelves 1-4: Dynamic Curated Stock Policy
    stockPolicy = {
        categories = { "Medical", "Beverage", "Liquid" },
        subcategories = { "Beverage.Water", "Liquid.Medical" },
        includeSurvivalStaples = true,
        allowFreshPerishables = false,    -- roaming caravans skip short-lived perishables (Cake Slice, raw meat)
        allowNoveltyJunk = false,         -- specialists skip Hair Dye, Dog Bowls, Quality.Waste
        quantityScale = 1.0,
        maxBasePrice = nil,
    },

    -- Server-Authoritative Trader Wants & Refusals (Appetite)
    buyPolicy = {
        prefers = { "cat:Medical", "tag:FirstAid", "tag:LiquidMedical", "tag:BeverageWater" },
        accepts = { "cat:Food", "cat:Container", "tag:ElectronicsBattery", "tag:LiteratureRecipe" },
        refuses = {
            "tag:Quality.Waste", "tag:GardeningCompost", "tag:GardeningFertilizer",
            "tag:Smoking", "tag:LiquidHairDye", "tag:BrokenWeapon", "tag:FoodPetFood",
        },
        acceptOffTrade = false,
        maxHoldMultiplier = 1.0,
        buySpread = 1.04,
        affinityBuyback = 0.72,
    },

    budgetMultiplier = 1.10,
    capacityMultiplier = 1.00,
    fluidReserves = { Water = 25.0 },
    visual = {
        visualProfile = "dt_trader_medic",
        clothing = {
            { type = "Base.JacketLong_Doctor", wornSlot = "Jacket" },
            { type = "Base.Trousers_Suit",     wornSlot = "Pants" },
            { type = "Base.Shoes_Black",       wornSlot = "Shoes" },
            { type = "Base.Bag_DuffelBag",     wornSlot = "Back" },
        },
    },
})
```

* Public aliases: `DTCommon.TraderArchetypes` (canonical), `DTCommon.RegisterTraderArchetype = Archetypes.Register` (retiring old `SpecialtyRegistry.lua` cleanly; `DTCommon.TraderSpecialties` may be retired in the same pass with all callers migrated to `DTCommon.TraderArchetypes`).
* **Guaranteed Stock Safety:** Every `guaranteedStock` entry is validated via `Stock.Price(fullType)` + `MarketSenseGateway.Get(fullType)` so blacklisted/disabled items in MarketSense Economy Studio are silently skipped without error, falling back cleanly to selector entries (`tag`/`subcategory`). During `DTCommon_TraderRestock.Run()`, entries with `restock = true` top up to `minQty` before dynamic shelves rotate.

---

## 3. Unified Weight & Capacity Logistics (`DTCommon_TraderCapacity.lua`)

| Trader Scale / `worldRole` | `maxWeight` Range | Target Distinct Slots | Fill Target |
| :--- | :---: | :---: | :---: |
| **`survivor_barter` (`survivor_junk`)** | `20 – 35` | `5 – 8` | `40% – 65%` |
| **`roaming` Foot Caravan (1–3 members)** | `65 – 120` *(~25–40/member + duffel)* | `14 – 22` | `50% – 75%` |
| **`resident` Settlement Trading Post** | `400 – 800` *(scales with settlement wealth)* | `24 – 40` | `45% – 75%` |

- **Single `usedWeight` Source of Truth:** `usedWeight` is **always** `store:getWeight()` (the virtual merchant inventory's actual weight) across both `DTAbstract` and `DTHoomans`.
- **`DTAbstract` Capacity Adapter:** Registers `getCapacity` on `DTCommon.Integrations` delegating to `DTCommon_TraderCapacity.ResolveMaxWeight(record, store)` (eliminating hardcoded `500.0`).
- **`DTHoomans` Capacity Fix (`DTHoomans_CaravanService_Spec.lua`):** Returns `store:getWeight()` for `usedWeight` (never summing guards' personal equipped gear) and realistic `maxWeight` (`baseCargoPerMember + sum(wornBag.maxWeight)` without `(1 + red)` volume inflation; resident settlement traders use settlement depot capacity).
- **Atomic Barter Sell-Capacity Pre-Check (`DTCommon_TraderService.lua`):** Add `validateTraderSellCapacity(stock, buySelections, sellSelections)` right beside `validateBuyCapacity`. Credits `releasedTraderWeight` from `buySelections` so balanced barter swaps succeed even when a trader is 95% full, and rejects overloaded sells cleanly with `"trader_capacity_exceeded"` before any inventory transfer begins.

---

## 4. Curated Weight-Aware Stock Generation & Realistic Stack Caps (`DTCommon_StockGenerator.lua`)

1. **Five Ordered Shelves (Budgeted by Both Slot Limit AND `maxWeight * fillTarget`):**
   - **Shelf 0 — Guaranteed Archetype Staples:** `archetype.guaranteedStock` (exact `fullType` + selector guarantees).
   - **Shelf 1 — Specialty Core (~50% of remaining slots):** Primary categories/subcategories of `stockPolicy`.
   - **Shelf 2 — Specialty Secondary (~20%):** Secondary categories/subcategories.
   - **Shelf 3 — Universal Survival Staples (~15–20%):** Practical road essentials (`FoodNonPerishable`, `BeverageWater`, `Medical`, `Tool`, `LiquidFuel`) — never novelty clutter.
   - **Shelf 4 — Wealth-Gated Rare / Featured Finds (~10–15%, 1–3 slots):** `Rarity.Rare` / `Rarity.UltraRare` / modded showcase gear gated by settlement wealth (`>= 0.45` Rare, `>= 0.70` UltraRare).
2. **Merchant Curation Filters (Tag/Property-Driven, Mod-Agnostic):**
   - Reject `Quality.Waste`, `LiquidHairDye`, `LiquidBlood`, `FoodPetFood`, and `GardeningCompost`/`GardeningFertilizer` on specialists unless explicitly listed in their `stockPolicy` or `allowNoveltyJunk == true`.
   - Reject short-lived fresh perishables (`FoodPerishable*` such as `Cake Slice`) when `stockPolicy.allowFreshPerishables == false` (roaming caravans); stationary Farm trading posts may set `allowFreshPerishables = true`.
3. **Role-Aware Stack Caps (Replaces Raw Weight-Bucket Over-Stacking):**
   - Small consumables / ammo / fasteners (`Ammo`, `Bandage`, `ResourceHardware`): `3 – 15`
   - Food / Beverages / Meds: `2 – 8` (perishables `1 – 4`)
   - Tools / Clothing / Containers / Electronics / Literature / Misc: `1 – 3`
   - Weapons / Rare / UltraRare: `1 – 2` (`UltraRare` always `1`)
   - Every candidate's quantity is further clamped by remaining `maxWeight` so heavy items never silently drop on `store:add()`.

---

## 5. MarketSense-Indexed Dynamic Budgets & Treasuries

- **`DTCommon_MarketSenseGateway.GetPriceScaleFactor()`:** Reads MarketSense's live active policy / global price multiplier (e.g., `MarketSense.PolicyEngine.GetActivePolicy().global.globalPricePercent / 100` or `ItemRuntimeConfig.pricing.baseMultiplier`, clamped safely to `[0.25, 25.0]`, default `1.0`).
- **Dynamic Scaling:**
  - `TraderArchetypeRegistry.DeriveBudget`: `baseRange * priceScale * archetype.budgetMultiplier * wealthMult * tierMult` (so roaming caravans and wealthy settlement posts always afford ~4–12 typical items regardless of MarketSense's economy scale).
  - `SettlementMarket` baseline `treasury`: `baseTreasury(wealth) * priceScale`.

---

## 6. 5-Stage Server-Authoritative Trader Appetite Pipeline (`DTCommon_TraderAppetite.lua`)

Single evaluator `Appetite.Evaluate(traderRecord, store, fullType, inventoryItem, pricingContext)` invoked by **both** `Stock.SnapshotSellRows` (UI preview) and `TraderService.prepareSellRows` (server commit authority):

1. **Stage 1 — Hygiene & Condition Gate:** Refuse `isRotten()`, `isTainted()`, `isPoison()`, and severely broken items (`condition / conditionMax < 0.15` or `BrokenWeapon`) with explicit reasons (`"Spoiled"`, `"Tainted"`, `"Too damaged"`). Exception: salvage-capable archetypes (`mechanic_fuel`, `quartermaster`, `builder`, `scavenger`) accept `BrokenWeapon` / damaged tools at salvage buyback (`0.30×`).
2. **Stage 2 — Universal Junk & Personal Quirk Gate:** Refuse `Quality.Waste`, `LiquidHairDye`, `LiquidBlood`, `FoodPetFood`, `GardeningCompost`, `GardeningFertilizer`, `Smoking` by default unless matched by the archetype's `buyPolicy.prefers`/`accepts` OR the trader's deterministic personal quirk (derived from `actorID` or live Core actor traits: e.g., `Smoker` prefers `tag:Smoking`, `Teetotaler` refuses `tag:BeverageAlcohol`, `Bookworm` prefers `cat:Literature`).
3. **Stage 3 — Personal Overstock & Market Glut Cap (`maxAcceptQty`):** Compute `holdCap = math.max(2, math.floor(roleCap * buyPolicy.maxHoldMultiplier))` and `held = store:count(fullType)`. If settlement `itemFlows[fullType]` is in severe glut (`>= 4.0`) or `held >= holdCap`, refuse (`"Overstocked"` / `"Market's flooded"`). Otherwise clamp `maxAcceptQty = math.max(1, holdCap - held)`.
4. **Stage 4 — Archetype `buyPolicy` & Sandbox Strictness (`TraderBuyStrictness`):**
   - `Realistic` (default): Match `buyPolicy.refuses` → `REFUSED ("Not my line")`; match `prefers` → `PREFERRED` (`affinityBuyback`, e.g., `65–75%`); match `accepts` → `ACCEPTED` (`45–55%`); otherwise if `acceptOffTrade == true` (`general`, `scavenger`) → `RELUCTANT` (`25–38%`), else `REFUSED`.
   - `Lenient`: Off-trade items downgrade to `RELUCTANT` (`30%`) instead of `REFUSED` (still refusing Stage 1–3 hygiene/waste/severe overstock).
   - `Open`: Any non-spoiled item accepted (still respecting Stage 1 hygiene).
5. **Stage 5 — Urgent Override (Always Beats Stage 4):** Active `WantedOrders` (`wantedMatch == true`), active shortage events, or live caravan `SurvivorWorld.ResourceUpkeep` food/water pressure promote matching items to **`WANTED`** (`90%–115%`, strictly capped by no-arbitrage `<= floor(buy * 0.92)`).

### Generic Core Trade UI & `.convo` Discovery
- **`psychopatzCore` (`PsychopatzTradeWindow.lua`, `PsychopatzTradeEndpoint.lua`):**
  - Clamp player sell `+` button to `math.min(available, tonumber(row.maxAcceptQty) or available)`.
  - Preserve rows with `row.refused == true` at the bottom of `YOUR OFFER` in a muted style with `+` disabled and `row.catalogCells.unitPrice = tostring(row.refusedReason or "Refused")` (never silently hiding player items).
- **`DTCommon_TradePresentation.lua`:** Display known archetype in Trade Window title (`Trading - Cami (Field Medic)` respecting knowledge-disclosure rules).
- **`DTCommon_TraderConversation.lua` + `ConvoBlocks/social/trader_market_rumors.convo`:** Add `"What are you buying?"` choice reporting the trader's archetype focus, active `Wanted` items, and notable refusals/quirks in natural 1990s Kentucky speech.
