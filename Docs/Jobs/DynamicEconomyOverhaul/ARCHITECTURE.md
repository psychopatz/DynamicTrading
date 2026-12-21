# Architecture — Dynamic Economy Overhaul

## 1. Strict Authority Boundary (Zero Split Systems)

| Layer | Authoritative Owner | Owns | Must Never Own |
| :--- | :--- | :--- | :--- |
| **Immutable Item Intelligence** | **MarketSense** | Taxonomy (`category`, `subcategory`, `leaf`, `primary`, `tags`, `expandedTags`, `Rarity.*`, `Quality.*`, `Theme.*`), `sourceModId`, `availability`, immutable `intrinsicPrice` (definition + live `inventoryItem` condition/fluid/freshness), `baseStock` range, and read-only catalog indexes/sampling. | Settlement supply/demand, player trade volume, trader cash, market events, buy/sell spreads, or DT restock rules. |
| **Living Economy & Commerce** | **DynamicTrading** (`DTCommon`) | Stratified stock generation & partial rotation, modded mix quotas, settlement supply/demand & sparse item flow ledgers, scarcity/event-driven inflation, specialty buy/sell spreads, marginal batch slippage, parameterized market event builder, `FluidService` primitive, settlement treasuries & trader cash lifecycle, Wanted orders, and `.convo` / Radio OS market presentation. | Shadow item catalogs, fallback taxonomies, fallback intrinsic prices, or NPC body/movement AI. |
| **Shared Infrastructure** | **psychopatzCore** | `StoreManager` (PZS1 v2 shards), `WorldCatalog`, `PsychopatzInventory`, `RuntimeRole`, `WorldReadiness`, `TickBus`, `Transport`, `Util.sort`, `ConvoDSL`, `ScopedWorldEvents`, `WorldKnowledge`. | Trading gameplay policy. |

---

## 2. MarketSense Read-Only Sampling Seam (`DT-E1`)
Add a generic, adopter-agnostic indexed query/sampling capability in `MarketSense`:
- **Extended `MS_ItemsRegistry_Query.lua` index:** Alongside `byCategory` and `obtainableModdedByCategory`, maintain sorted read-only lists for `obtainableBySubcategory` (`Cat.Subcat`), `obtainableByTag` (descriptor/taxonomy tags such as `Rarity.Rare`, `Theme.Winter`, `Liquid.Fuel`), and `obtainableModdedBySubcategory`, rebuilt lazily only when `ItemRegistryRevision` changes.
- **Public API `MarketSense.SampleItems(options)` (exposed via `MS_PublicAPI.lua`):**
  - Inputs: `{ category?, subcategory?, tag?, obtainableOnly = true, moddedOnly?, vanillaOnly?, rarity?, maxPrice?, minPrice?, seed, limit = 16, includeTags = false }`.
  - Uses deterministic O(`limit`) seeded stride / Fisher-Yates index picking over the **entire** matching sorted array (`1 .. #rows`) without copying or sorting all 4,400+ rows.
  - Returns `(rows, err, meta)` with `fullType`, `category`, `subcategory`, `primary`, `sourceModId`, `price`, `stock` (`{ min, max }`), and optional `tags`/`expandedTags`.
- **`DTCommon_MarketSenseGateway.lua`:** Stays 100% stateless; adds `Gateway.Sample(filter)` and `Gateway.GetStockRange(fullType)` + `Gateway.GetItemMeta(fullType)` (including `subcategory`, `primary`, `tags`, `expandedTags`, `vesselFloor`).

---

## 3. Stratified Dynamic Stock Generator & Living Rotation (`DT-E1` + `DT-E3`)

### A. Tiered Shelf Composition (`DTCommon_StockGenerator.lua`)
Every trader stock draw (initial spawn + restock rotation) builds bounded slots (`Config.GetStockItemsPerTrader()`, default `10`, range `4..24`) across 4 shelves:
1. **Core Staples (40%):** Common/Uncommon items from primary specialty categories/subcategories, biased toward current settlement surplus.
2. **Specialty Goods (35%):** Mid-tier items matching the trader's specialty categories/subcategories/tags.
3. **Rare / Featured Finds (10–15%, min 0 / max 2):** `Rarity.Rare` / `Rarity.UltraRare` / `Quality.Luxury` items gated by `settlement.wealth` (e.g., `wealth >= 0.45` for Rare, `>= 0.70` for UltraRare).
4. **Local Flavor / Wildcard (10–15%):** Draws across all remaining MarketSense categories (`Beverage`, `Liquid`, `Clothing`, `Container`, `Electronics`, `Literature`, `Building`, `Misc`) and active seasonal/event tags.

### B. Modded Parity Guarantee
- Respects MarketSense `policyBlocked` / whitelist / blacklist / disabled-mod rules automatically (filtered upstream in `Query.buildIndex`).
- Configurable `SandboxVars.DTCommon.ModdedItemMixPercent` (default `30`, range `0..80`): when matching modded items exist in the queried pool, reserves up to that share of slots via `SampleItems({ moddedOnly = true, ... })` before filling remaining slots from the combined pool.

### C. Quantity Scaling & Expanded 13-Category Specialties
- Quantities derive from `MarketSense.GetStockRange(fullType)` scaled by settlement category `supply`, active event `availabilityMultiplier`, and `specialty.quantityScale`, clamped to `[1, maxStack]`.
- Expand `DTCommon_TraderSpecialties.lua` to cover all 13 root categories via `categories` + `subcategories` + `tags` + `affinityBuyback` (e.g., `provisioner`, `medic`, `arms`, `quartermaster`, `mechanic_fuel`, `outfitter`, `tech_salvager`, `builder`, `scavenger`, `general`, and fixed `survivor_junk` using `Misc`/`Resource`/`Literature`/`Clothing` with working `maxBasePrice`).

### D. Living Stock Rotation (`DTCommon_TraderRestock.lua`)
- Replaces dead static `policy.restock.items`.
- On restock interval (default `48` in-game hours, earned on caravan settlement visit or lazy resident cycle):
  1. Drops spoiled/rotten perishables and trims ~30–50% of oldest stale/overstocked slots (gradually clearing player-dumped loot).
  2. Acquires replacement items via `StockGenerator` biased toward the settlement's current surplus and active opportunity events, bounded by caravan weight capacity (`maxWeight`).
  3. Settles/replenishes trader cash (`record.b`) against `settlement.treasury` (Section 6).

---

## 4. Two-Tier Market Math, Marginal Slippage & No-Arbitrage (`DT-E2`)

### A. Unified Transparent Price Formula
$$\text{UnitPrice} = \max\!\Big(1,\ \text{round}\big(\text{IntrinsicPrice} \times M_{\text{spread}} \times M_{\text{market}} \times M_{\text{itemFlow}} \times M_{\text{event}} \times M_{\text{season}} \times M_{\text{relation}}\big)\Big)$$

- **Zero Time-Tax Inflation:** Inflation/deflation emerges strictly from `M_market` (category supply/demand), `M_itemFlow` (per-item trade pressure), `M_event` (modular world & scarcity/glut events), and `M_season` (optional seasonal demand).
- **Specialty Spread (`M_spread`):**
  - Buy: `1.00–1.18` (traders slightly cheaper on their specialty surplus, steeper on off-specialty gear).
  - Sell: `0.40` (non-specialty) / `0.68` (specialty affinity) / `0.90–1.15` (active Wanted / Shortage order).
- **Category Pressure (`M_market`):** Widened to `[0.65, 1.55]` (`pressure = demand - supply`), rewarding inter-settlement hauling.
- **Two-Tier Recovery (Tick-Independent Exponential Decay):**
  - Category `supply`/`demand` revert toward `MarketProfiles` baseline: $x' = x_0 + (x - x_0) e^{-\lambda_{\text{cat}} \Delta t}$ (default half-life ~48h).
  - Sparse per-settlement `itemFlows` (LRU max `32` entries, keyed by `WorldCatalog.DOMAINS.ITEMS` ID in storage) decay toward `0`: $f' = f \cdot e^{-\lambda_{\text{item}} \Delta t}$ (default half-life ~36h) and auto-evict when $|f| < 0.05$.
- **Per-Item Hyperbolic Pressure (`M_itemFlow`):**
  - Each unit sold adds `+(1 / itemNorm)` to `netFlow`; each unit bought adds `-(1 / itemNorm)` (where `itemNorm` scales from MarketSense `baseStock.max` so bulk crops absorb more units than rare firearms).
  - Oversupply (`flow > 0`): $M_{\text{itemFlow}} = \max(0.35,\ 1 / (1 + 0.35 \cdot \text{flow}))$.
  - Scarcity (`flow < 0`): $M_{\text{itemFlow}} = \min(2.40,\ 1 + 0.45 \cdot |\text{flow}| / (1 + 0.30 \cdot |\text{flow}|))$.
  - Asymmetric spillover: `100%` into `itemFlows[fullType]`, `20%` into `categories[category]`.
- **Marginal Batch Pricing:** Buying or selling `Q` units integrates `M_itemFlow` across `k = 0 .. Q-1` (step loop capped at `Q <= 100`, analytic midpoint beyond), so selling 100 Cabbages in 1 basket pays identically to selling 10 × 10.
- **Hard No-Arbitrage Invariant:** After all multipliers (including trust/haggle), enforce `sellUnitPrice <= math.floor(buyUnitPrice * 0.92)` for any single trader/context unless an explicit external quest subsidy applies.
- **Concrete Instance Pricing on Trader Stock:** When `PsychopatzInventory` encoded stock records carry `FLAG_CONDITION` or `FLAG_FLUID` (from player-sold worn/partial items), `Stock.SnapshotItems` and `prepareBuyRows` scale `IntrinsicPrice` by the encoded condition/fill ratio so traders sell used gear at fair used prices.

---

## 5. Primitive Fluid Commerce Layer (`DTCommon_FluidService.lua`, `DT-E2`)
Server-authoritative, generator-ready primitive (UI/generator wiring deferred out of scope):
- **`FluidService.QuoteTransfer(fluidType, liters, operation, pricingContext)`:** Derives per-liter base rate from MarketSense fluid valuation (stripping `VesselPricing` floor so container value is never double-charged) × DynamicTrading's selector-matched `sub:Liquid.Fuel` / `sub:Beverage.Water` / `cat:Liquid` price multipliers.
- **`FluidService.ValidateContainer(fluidContainer, expectedFluidType, options)`:** Rejects tainted, poisoned, or incompatible mystery mixtures unless `allowTainted = true` (returning explicit reason codes such as `"fluid_tainted"` / `"fluid_mixture_rejected"`).
- **`FluidService.TransferFromReserve(traderRecord, targetFluidContainer, fluidType, liters)`** & **`FluidService.TransferToReserve(...)`:** Atomic, reversible liter transfer between a trader's compact `fluidReserves` map (`{ Petrol = L, Water = L }`) and any PZ `FluidContainer` (player gas can now; settlement tank or generator later).

---

## 6. Parameterized Modular Event Builder & `.convo` / Radio OS Wiring (`DT-E3` + `DT-E4`)

### A. Unified Target Selector Prefixes (O(1) Match in `DTCommon_MarketPricing`)
Every modifier's `marketTag` supports clean prefixes (backward-compatible with bare category strings):
- `item:<fullType>` (e.g., `item:Base.Cabbage` or any modded item)
- `sub:<Category.Subcategory>` (e.g., `sub:Liquid.Fuel`, `sub:Beverage.Water`, `sub:Weapon.Ammo`)
- `tag:<ExpandedTag>` (e.g., `tag:Theme.Winter`, `tag:Rarity.Rare`)
- `cat:<Category>` or bare `<Category>` (e.g., `Food`, `Medical`)

Fix `DTCommon_CoreWorldEventProjection.lua` to emit `sub:Liquid.Fuel` and `sub:Beverage.Water` (plus `cat:Electronics`, `cat:Medical`) so power and water shutoffs immediately move real liquid/fuel prices.

### B. Parameterized Event Archetypes (`DTCommon_MarketEventDefinitions.lua` + `DTCommon_MarketEventProducer.lua`)
- **Compound Identity:** `dt-market:<archetype>:<targetKey>:<settlementID>` — allows up to `MAX_ACTIVE_PER_SETTLEMENT = 4` concurrent native events (e.g., `item_glut:Base.Cabbage` + `cat_shortage:Medical`) with independent hysteresis and cooldowns.
- **Core Archetypes (extensible via `DTCommon.RegisterMarketEventArchetype`):**
  1. `item_glut` — Induced when `itemFlow >= +enterThreshold` (e.g., Bob dumps Cabbage); applies `item:<ft>` `0.55×` price / `1.45×` avail + soft `sub:<subcat>` `0.90×`.
  2. `item_shortage` — Induced when `itemFlow <= -enterThreshold` (players overbuy Antibiotics/Ammo); applies `item:<ft>` `1.55×` price / `0.55×` avail + Wanted buyback bonus.
  3. `category_shortage` / `category_surplus` — Generic across all 13 MarketSense categories.
  4. `trade_windfall` / `convoy_arrival` — Seeded opportunity event boosting `tag:Rarity.Rare` & modded specialty slots temporarily.
- **Causal Params:** Compact flat metadata `{ targetKey, targetLabel, cause, actorHint }` (optional `BroadcastPlayerNamesInMarketNews` sandbox toggle for MP servers).
- **Loop Guard Preserved:** `dt-market:*` events remain strictly downstream of `ScopedWorldEvents` and never recurse back into Hoomans world events.

### C. `.convo` DSL & Radio OS Integration (`DT-E4`)
- Project top active settlement event + Wanted tags into `DTCommon_ConvoDSLAdapter.ProjectTraderContext()` (`market.event_type`, `market.target_label`, `market.cause`, `market.actor`, `market.settlement`, `market.wanted_label`).
- Author `ConvoBlocks/social/trader_market_rumors.convo` (natural 1990s Kentucky survivor voice) so traders organically reference **any vanilla or modded item** experiencing a crash, shortage, or windfall.
- Extend `DTCommon_MarketEventPresentation.lua` and `DTCommon_RadioOS.lua` to broadcast parameterized headlines + Wanted opportunities.

---

## 7. Settlement Treasury, Trader Cash Lifecycle & PZS1 v2 Storage (`DT-E3`)
- **`MarketSchema` v2 (`DTCommon_MarketSchema.lua` + `DTCommon_MarketCodec.lua`):**
  - Per settlement: `wealth`, `treasury (U32)`, `categories` (all 13), bounded `itemFlows` (max 32, item IDs interned via `WorldCatalog.DOMAINS.ITEMS`), `wantedTags` (max 4), and optional `fluidReserves`.
  - Typed interned PZS1 v2 `writeEvents` / `readEvents` (replacing generic `writeValue(data.events)`), persisting `params` cleanly.
  - Version-branched `readMarkets` / `readEvents` so v1 saves upgrade smoothly with zero corruption.
- **Cash Lifecycle:**
  - `settlement.treasury` lazily recovers exponentially toward its `wealth`-scaled baseline (modulated by active crisis/prosperity events).
  - On restock/visit, resident and caravan traders top up `record.b` from `settlement.treasury` up to `targetBudget` (or remit surplus cash back), capped by what the settlement can afford. Pure barter always succeeds even at `$0` cash.
- **Storage & MP Sync Hardening (`DTCommon_Storage.lua`, `DTCommon_StorageSync.lua`, `DTCommon_TraderCodec.lua`):**
  - Clear in-memory `traderData`, `marketData`, `eventData` on `StoreManager` unmount / `OnMainMenuEnter`.
  - Revision-keyed projection caching for `"markets"` and `"events"` in `DTCommon_StorageSync.lua`, stripping server-only fields (`conditionCooldowns`, raw flow history).
  - Persist `specialtyID`, `targetBudget`, `lastRestockAt`, and `fluidReserves` in `DTCommon_TraderCodec.lua`; replace all inline/bare `table.sort` calls with `PsychopatzCore.Util.sort` + static comparators.

---

## 8. Modder-Friendly `common/` Registries & Split-System Consolidation (`DT-E5`)

### A. Build-Agnostic `common/` Directory Layout (Zero Monoliths)
Move all extensible economy registries and split built-in data packs into `DTCommon/common/` so modders targeting `DynamicTrading` never depend on a build-specific `42.xx` directory, and ship the modder guide directly beside the definitions:

```text
Contents/mods/DTCommon/common/media/
├── lua/shared/DTCommon/
│   ├── Registries/
│   │   ├── MarketEventRegistry.lua       -- Canonical event archetype registry + headline formatter
│   │   ├── SpecialtyRegistry.lua         -- Canonical trader specialty registry
│   │   ├── MarketProfileRegistry.lua     -- Canonical settlement profile registry (+ Register API)
│   │   └── FluidCommerceRegistry.lua     -- Canonical B42 fluid commerce metadata registry
│   └── Definitions/
│       ├── README_MODDING.md             -- Shipped Workshop modder guide (copy-pasteable examples)
│       ├── Factions/Trader.lua           -- Existing faction name pool
│       ├── MarketEvents/
│       │   ├── ItemGlut.lua              -- item_glut (trigger + modifiers + headline + convoTopic)
│       │   ├── ItemShortage.lua          -- item_shortage
│       │   ├── CategoryShortage.lua      -- category_shortage (all 13 categories)
│       │   ├── CategorySurplus.lua       -- category_surplus (all 13 categories)
│       │   └── TradeWindfall.lua         -- trade_windfall (deterministic world-seed opportunity)
│       ├── Specialties/
│       │   ├── SurvivalSpecialties.lua   -- provisioner, medic, scavenger
│       │   ├── GearSpecialties.lua       -- arms, quartermaster, outfitter, builder
│       │   └── TradeSpecialties.lua      -- mechanic_fuel, tech_salvager, general, survivor_junk
│       ├── MarketProfiles/
│       │   └── CoreProfiles.lua          -- default, farm, military, industrial, commercial
│       └── Fluids/
│           └── CoreFluids.lua            -- Petrol/Gasoline/Fuel, Water, Alcohol/Liquors, Bleach, Milk
└── translation/
    ├── EN/ConvoBlocks/social/trader_market_rumors.convo
    └── TL/ConvoBlocks/social/trader_market_rumors.convo
```

- Existing `42.23` module paths (`DTCommon_MarketEventDefinitions.lua`, `DTCommon_TraderSpecialties.lua`, `DTCommon_MarketProfiles.lua`) delegate cleanly to or alias the canonical `common/` registries with zero duplicated data tables and zero split registries.
- Public registration entry points on `DTCommon`:
  - `DTCommon.RegisterMarketEvent(id, def)` (with `DTCommon.RegisterMarketEventArchetype` alias)
  - `DTCommon.RegisterTraderSpecialty(def)`
  - `DTCommon.RegisterMarketProfile(id, def)`
  - `DTCommon.RegisterFluidCommerce(fluidType, def)`
  - `DTCommon.RegisterEventAddon(modID, packSubdir)` (thin wrapper over `ConvoDSL.RegisterModSource` so addon `.convo` packs can `extend dialogue dt.trader.market_rumors`)

### B. 100% Registry-Driven Event Evaluation & Presentation (Zero Hardcoded `if/elseif`)
- Every registered event archetype declares its own declarative `trigger` (`kind = "item_flow" | "category_pressure" | "opportunity" | "custom"`, thresholds, `durationHours`, `cooldownHours`, optional `fullTypes`/`categories`, or `evaluate(market, ctx)` / `shouldClear(ev, market, ctx)` hooks), `convoTopic` (defaults to `id`), `headlineKey`, and `headlineFallback` template (`{target}`, `{settlement}`, `{actor}`).
- **`MarketEventProducer.EvaluateSettlement`** is the single authoritative evaluator (called from `ExecuteTradeBasket`, `MarkSettlementVisit`, and bounded `TraderWorld.Tick`). Legacy `Producer.Evaluate` delegates to the same registry pipeline rather than creating competing `dt-market-condition:*` duplicates (fixing `S1`).
- **`MarketEventPresentation`** resolves headlines directly via `MarketEventRegistry.ResolveHeadline(eventType, params, settlementID)` (localized via `DTCommon.T`), never via hardcoded `if eventType == ...` chains.

### C. Consolidated Runtime Links & Generic Core Trade UI Hooks
- **Specialty & Budget Continuity (`S2`):** `TraderRegistry.Create` persists `record.sp`, `record.tb`, `record.ca.specialtyID`, and `record.ca.targetBudget`; `MarketPricing.BuildContext` populates `context.specialty` so live buy/sell specialty spreads and restocks always honor the trader's true specialty.
- **Caravan Flow Parity & Lazy Economy Heartbeat (`S4`, `S5`):** `SettlementExchange.Execute` routes acquired/disposed units through `SettlementMarket.ApplyTradeFlow` (updating `itemFlows` + category pressure together); `Policy.Restock` and `TraderCodec` retire dead static `restockItems`; `TraderWorld.Tick` runs a bounded lazy economy step (recover <= 2 stale settlements/tick, evaluate due resident restocks, and refresh `market.wantedTags` when revisions/events change).
- **Generic Core Trade UI Hooks (`S3`, `S8` — `psychopatzCore`):**
  - `PsychopatzTradeEndpoint`: optional `options.quoteRowTotal(side, row, quantity)` callback (defaults to `quantity * row.unitPrice` when absent, keeping Core 100% DT-agnostic).
  - `PsychopatzTradeWindow`: uses `endpoint:quoteRowTotal(...)` inside `getTradeTotals()` so client preview matches server marginal slippage identically, and renders optional `row.priceTagText` / `row.priceTooltip` metadata populated by `DTCommon_TradePresentation.lua` via `TradePresentationHelpers`.
- **Live Radio OS & `.convo` Market Rumors (`S6`, `S8`):**
  - Wire `DTCommon.RadioOS.BuildMarketAlertSummary` into the live Radio OS trader screen subtitle/alert strip.
  - Wire `dt.trader.market_rumors` (via `DTCommon.ConvoDSL`) into `DTCommon_TraderConversation.lua` and update `DTCommon_WorldKnowledge.lua` to prefer `payload.displayHeadline` / `MarketEventRegistry.ResolveHeadline`.
