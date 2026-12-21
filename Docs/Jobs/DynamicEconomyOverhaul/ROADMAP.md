# Roadmap — Dynamic Economy Overhaul (`DT-E1`–`DT-E4`)

## Parent Objective
Deliver a living, mod-agnostic, player-reactive trading economy across `MarketSense` (read-only sampling) and `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTHoomans`), closing all verified defects in `AUDIT.md` with full SP + Dedicated MP + Standalone (`PNC == nil`) + Expanded (`ProjectHoomans`) parity.

## Explicit Non-Goals (Out of Scope for This Job)
- Generator physical refueling AI / settlement fuel-depot world interactions (only the reusable `DTCommon.FluidService` primitive is built here).
- Player-owned shops / market stalls, courier quest systems (`Dynamic-Objectives`), or new NPC movement/pathing systems.
- Pushing DynamicTrading gameplay policy into `MarketSense` or `psychopatzCore`.
- Launching or driving native Project Zomboid (developer completion stops at `DT-E4` verified green; native SP/MP live test is user-owned).

---

## Vertical Phases & Acceptance Gates

### Phase `DT-E1` — Full-Catalog Stratified Sampling & Modded Parity
**Repo Order:** `MarketSense` → `DynamicTrading`
- **MarketSense (`MS_ItemsRegistry_Query.lua`, `MS_PublicAPI.lua`):**
  - Add lazy subcategory (`obtainableBySubcategory`, `obtainableModdedBySubcategory`) and tag (`obtainableByTag`) read-only indexes keyed by `ItemRegistryRevision`.
  - Add generic `MarketSense.SampleItems(options)` performing O(`limit`) seeded reservoir/stride sampling over the full matching array without copying the catalog.
  - Add unit test in `MarketSense/tests/` verifying A–Z coverage, modded filtering, policy-blocked exclusion, determinism, and O(`limit`) performance on 4k+ items.
- **DynamicTrading (`DTCommon_MarketSenseGateway.lua`, `DTCommon_TraderSpecialties.lua`, `DTCommon_StockGenerator.lua`, `DTCommon_TraderStock.lua`, `DTCommon_Config.lua`, `sandbox-options.txt`):**
  - Extend `MarketSenseGateway` with `Sample(filter)`, `GetStockRange(fullType)`, and `GetItemMeta(fullType)` (including `subcategory`, `primary`, `tags`, `expandedTags`).
  - Implement `DTCommon_StockGenerator.lua` with 4-shelf stratified composition (Core Staples / Specialty Goods / Wealth-Gated Rare / Wildcard), `ModdedItemMixPercent` quota, and `MarketSense.GetStockRange` scaling.
  - Expand `DTCommon_TraderSpecialties.lua` across all 13 root categories + subcategories/tags + `affinityBuyback` (fixing `"Junk"` → `Misc` and fixing `detailsQuote.intrinsicPrice` for `maxBasePrice`).
  - Replace inline/bare `table.sort` calls in touched files with `PsychopatzCore.Util.sort` + static comparators.
- **Gate (`DT-E1`):**
  - `MarketSense`: `python3 tests/run_tests.py --suite all` PASS.
  - `DynamicTrading`: New test in `tests/domains/market_economy/stock_generation_parity_test.lua` proving A–Z vanilla + modded items (`Brita.*`, `Hydrocraft.*`) appear proportionally across 50 seeded traders, all 13 categories are represented, `maxBasePrice` works, and MarketSense blacklist/mod-disable rules are respected immediately.
  - Local commits in dependency order (`MarketSense` → `DynamicTrading`).

### Phase `DT-E2` — Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive
**Repo:** `DynamicTrading`
- **Price Regulation & Feedback (`DTCommon_MarketPricing.lua`, `DTCommon_ItemFlow.lua`, `DTCommon_TraderStock.lua`, `DTCommon_TraderService.lua`, `DTCommon_CoreWorldEventProjection.lua`):**
  - Implement two-tier pressure: widened category modifier (`[0.65, 1.55]`) + sparse per-settlement `itemFlows` hyperbolic curve (`[0.35, 2.40]`, LRU max `32`) with exponential tick-independent decay.
  - Implement specialty buy/sell spreads, marginal batch slippage (1×100 basket == 10×10 baskets), and strict same-trader no-arbitrage (`sellUnitPrice <= floor(buyUnitPrice * 0.92)`).
  - Wire `ExecuteTradeBasket` → `SettlementMarket.ApplyTradeFlow()` (`100%` item flow + `20%` category spillover).
  - Fix concrete instance pricing on trader-held degraded/partial items (`FLAG_CONDITION` / `FLAG_FLUID`) so used goods sell at used prices.
  - Upgrade `MarketPricing.GetItemContext` to match `item:`, `sub:`, `tag:`, and `cat:`/bare selectors; update `DTCommon_CoreWorldEventProjection.lua` to emit `sub:Liquid.Fuel` and `sub:Beverage.Water`.
- **Fluid Commerce Primitive (`DTCommon_FluidService.lua`):**
  - Implement server-authoritative `QuoteTransfer`, `ValidateContainer` (reject tainted/poisoned/mystery mixtures), `TransferFromReserve`, and `TransferToReserve` over `traderRecord.fluidReserves` and PZ `FluidContainer`.
- **Gate (`DT-E2`):**
  - New tests proving: "Bob dumps 150 Cabbages" batch slippage == split sells, zero buy/sell arbitrage under max trust/haggle, used item resale pricing parity, power/water shutoff spikes `Liquid.Fuel` & `Beverage.Water`, and `FluidService` purity rejection + atomic liter transfer.
  - `python3 tests/run_tests.py --suite all` PASS + local commit.

### Phase `DT-E3` — Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage
**Repo:** `DynamicTrading`
- **Schema, Codecs & Storage Hardening (`DTCommon_MarketSchema.lua`, `DTCommon_MarketCodec.lua`, `DTCommon_TraderCodec.lua`, `DTCommon_Storage.lua`, `DTCommon_StorageSync.lua`, `DTCommon_MarketProfiles.lua`):**
  - Upgrade `MarketSchema` & `MarketCodec` to v2: persist `treasury (U32)`, all 13 `categories`, bounded `itemFlows` (interned via `WorldCatalog.DOMAINS.ITEMS`), `wantedTags`, typed interned `writeEvents`/`readEvents` (with `params`), and v1 read-upgrade path.
  - Persist `specialtyID`, `targetBudget`, `lastRestockAt`, `fluidReserves` in `DTCommon_TraderCodec.lua` (retiring dead static `restockItems`).
  - Clear in-memory stores on unmount / `OnMainMenuEnter` in `DTCommon_Storage.lua`; add revision-keyed projection caching and server-only stripping for `"markets"`/`"events"` in `DTCommon_StorageSync.lua`.
  - Expand `MarketProfiles` to cover all 13 categories with realistic regional differentiation (`default`, `farm`, `military`, plus optional `industrial`/`commercial` baselines).
- **Parameterized Modular Event Builder (`DTCommon_MarketEventDefinitions.lua`, `DTCommon_MarketEventProducer.lua`):**
  - Compound event IDs (`dt-market:<archetype>:<targetKey>:<settlementID>`, max `4` concurrent native events/settlement) with independent hysteresis + cooldowns.
  - Register modular archetypes (`item_glut`, `item_shortage`, `category_shortage`, `category_surplus`, `trade_windfall`) + public `DTCommon.RegisterMarketEventArchetype`, carrying flat `params = { targetKey, targetLabel, cause, actorHint }` (respecting `BroadcastPlayerNamesInMarketNews` sandbox toggle).
  - Trigger evaluation lazily after `ExecuteTradeBasket` and settlement visits/ticks while keeping the strict loop guard (`dt-market:*` never re-enters `ScopedWorldEvents`).
- **Living Rotation & Cash Pool Lifecycle (`DTCommon_TraderRestock.lua`, `DTCommon_SettlementExchange*.lua`, `DTCommon_TraderWorld.lua`, `DTCommon_CoreActorPolicy.lua`):**
  - Replace dead `Policy.Restock` with partial stock rotation (expire spoiled perishables, rotate 30–50% stale stock, inject surplus/event stock via `StockGenerator`).
  - Wire exponential `SettlementMarket.Recover` (categories + `itemFlows` + `treasury`) and trader `record.b` ↔ `settlement.treasury` settlement/replenishment on restock/visits; update `SettlementExchangeCandidates` to use full-pool `MarketGateway.Sample` instead of alphabetical `limit = 8`.
- **Gate (`DT-E3`):**
  - Add 90-day headless economy soak test (`tests/domains/market_economy/economy_soak_90d_test.lua`) covering Bob's Cabbage crash event induction, Antibiotics/Fuel overbuy shortage induction, PZS1 v2 binary save/reload round-trip, unmount reset, trader cash recovery (zero permanently broke lockouts), and SP + Dedicated MP + Standalone/Expanded parity.
  - `python3 tests/run_tests.py --suite all` PASS + local commit.

### Phase `DT-E4` — Gameloop Layer, `.convo` Market Rumors, Radio OS & Trade UI Feedback + Full Closure
**Repo:** `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTHoomans`)
- **Wanted Orders & Presentation (`DTCommon_WantedOrders.lua`, `DTCommon_MarketEventPresentation.lua`, `DTCommon_TradePresentation.lua`, `DTCommon_RadioOS.lua`, `DTCommon_ConvoDSLAdapter.lua`):**
  - Generate 2–3 dynamic Wanted tags/items per settlement/trader (from highest demand, active shortages, and caravan upkeep) paying elevated buyback (`85%–115%` bounded by no-arbitrage).
  - Parameterize `MarketEventPresentation` headlines/descriptions and surface active market alerts + Wanted opportunities in Radio OS.
  - Expose compact price-reason tags (`High Demand`, `Surplus`, `Wanted`, `Crash/Glut`, `Shortage`, `Event`) + breakdown in Trade UI snapshots/presentation without bloating wire payloads.
  - Project top market event & Wanted context into `DTCommon_ConvoDSLAdapter.ProjectTraderContext()` and add `ConvoBlocks/social/trader_market_rumors.convo` (grounded 1990s Kentucky survivor speech) + `EN`/`TL` localization keys.
- **Final Closure Gate (`DT-E4`):**
  - `python3 tests/run_tests.py --rebuild-manifest` and `python3 tests/run_tests.py --suite all` (`DT_STANDALONE` + `DT_EXPANDED`) + `--tier 0` PASS.
  - Cross-repo non-regression: `MarketSense` `python3 tests/run_tests.py --suite all` PASS; `psychopatzCore` relevant storage/convo/world suites PASS.
  - Zero bare `table.sort`, zero legacy `ModData`/`getFileWriter`, `git diff --check` clean across all modified repos.
  - Reconcile `PROGRESS.md` and `HANDOFF.md` to `READY FOR USER LIVE TEST`, commit locally, and output concise native SP/MP checklist.
