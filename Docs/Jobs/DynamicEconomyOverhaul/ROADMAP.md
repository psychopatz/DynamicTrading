# Roadmap — Dynamic Economy Overhaul (`DT-E1`–`DT-E5`)

## Parent Objective
Deliver a living, mod-agnostic, modder-extensible, player-reactive trading economy across `MarketSense` (read-only sampling), `psychopatzCore` (2 tiny generic Trade UI hooks), and `DynamicTrading` (`DTCommon` `common/` + `42.23/`, `DTAbstract`, `DTHoomans`), closing all verified defects and split systems in `AUDIT.md` (`A1`–`D5` and `S1`–`S10`) with full SP + Dedicated MP + Standalone (`PNC == nil`) + Expanded (`ProjectHoomans`) parity.

## Explicit Non-Goals (Out of Scope for This Job)
- Generator physical refueling AI / settlement fuel-depot world interactions (only the reusable `DTCommon.FluidService` primitive + `FluidCommerceRegistry` are built here).
- Player-owned shops / market stalls, courier quest systems (`Dynamic-Objectives`), or new NPC movement/pathing systems.
- Pushing DynamicTrading gameplay policy into `MarketSense` or `psychopatzCore`.
- Launching or driving native Project Zomboid (developer completion stops at `DT-E5` verified green; native SP/MP live test is user-owned).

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

---

### Phase `DT-E5` — Modular `common/` Registries, Split-System Consolidation (`S1`–`S10`), Co-Located Modder Guide & Live Gameloop Wiring
**Repo Order:** `psychopatzCore` (2 tiny generic UI hooks) → `DynamicTrading`
- **psychopatzCore (`PsychopatzTradeEndpoint.lua`, `PsychopatzTradeWindow.lua`):**
  - Add optional `options.quoteRowTotal(side, row, quantity)` callback on `PsychopatzTradeEndpoint` (defaulting to `quantity * unitPrice` when omitted) and invoke it in `ISPsychopatzTradeWindow:getTradeTotals()` so client basket totals match server marginal slippage (`S3`) without putting any DT pricing policy in Core.
  - Support optional generic `row.priceTagText` / `row.priceTooltip` display metadata in `PsychopatzTradeWindow` (rendered cleanly if present, ignored if nil) so DT's `TradePresentationHelpers` tags appear live (`S8`).
  - Run `psychopatzCore` UI/inventory test suites + `--tier 0` and commit locally on `psychopatzCore` `main`.
- **DynamicTrading `common/` Modular Registries & Co-Located Modder Guide (`S7`, `S10`):**
  - Create `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Registries/{MarketEventRegistry,SpecialtyRegistry,MarketProfileRegistry,FluidCommerceRegistry}.lua`.
  - Split built-in data into cohesive packs under `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/`:
    - `MarketEvents/{ItemGlut,ItemShortage,CategoryShortage,CategorySurplus,TradeWindfall}.lua`
    - `Specialties/{SurvivalSpecialties,GearSpecialties,TradeSpecialties}.lua`
    - `MarketProfiles/CoreProfiles.lua`
    - `Fluids/CoreFluids.lua`
  - Add `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/README_MODDING.md` (shipped inside Workshop mod files — concise, copy-pasteable examples for registering new events, specialties, profiles, fluids, and `.convo` rumor extensions via `DTCommon.RegisterEventAddon(modID)` + `extend dialogue dt.trader.market_rumors`).
  - Add `Contents/mods/DTCommon/common/media/translation/TL/ConvoBlocks/social/trader_market_rumors.convo`.
  - Convert `42.23/` `DTCommon_MarketEventDefinitions.lua`, `DTCommon_TraderSpecialties.lua`, `DTCommon_MarketProfiles.lua` into thin delegating entrypoints over the `common/` registries (zero duplicated data), and wire `DTCommon_FluidService.lua` to `FluidCommerceRegistry`.
- **Split-System Consolidation (`S1`, `S2`, `S4`, `S5`, `S9`):**
  - **S1:** Make `MarketEventProducer.EvaluateSettlement` iterate `MarketEventRegistry.List()` using declarative `trigger` specs (including deterministic world-seed `opportunity` for `trade_windfall` + custom modder `evaluate`/`shouldClear` hooks); route `MarkSettlementVisit` and legacy `Producer.Evaluate` through the single registry evaluator (zero double-stacking Food shortages).
  - **S1/S7 Presentation:** Drive `MarketEventPresentation` headlines directly from `MarketEventRegistry.ResolveHeadline()` (localized via `DTCommon.T` with `{target}`, `{settlement}`, `{actor}` interpolation; zero hardcoded `if eventType == ...` chains).
  - **S2:** Persist `record.sp`, `record.tb`, `record.ca.specialtyID`, `record.ca.targetBudget` in `DTCommon_TraderRegistry.Create` and populate `context.specialty` in `DTCommon_MarketPricing.BuildContext` so specialty buy/sell spreads and restocks work live.
  - **S4:** Route `DTCommon_SettlementExchange.Execute` through `SettlementMarket.ApplyTradeFlow` so caravan deliveries update `itemFlows` + category pressure identically to player trades.
  - **S5:** Retire dead static `restockItems` encoding/fallback in `DTCommon_CoreActorPolicy.lua` and `DTCommon_TraderCodec.lua`; add a bounded lazy economy heartbeat in `DTCommon_TraderWorld.Tick` (recover <= 2 stale settlements/tick, evaluate due resident restocks, refresh `market.wantedTags` when revisions/events change).
  - **S9:** Hook `Storage.ResetSession()` into `StoreManager.registerUnmountCallback` in `DTCommon_StorageIO.lua`; remove inline sort closure in `MarketEventRegistry.List` and bare `table.sort` in `DTCommon_SettlementMarket.lua:471`; clean stale v1 comment in `ApplyTradeFlow`.
- **Live Gameloop Wiring (`S3`, `S6`, `S8`):**
  - Commit `WantedOrders.GenerateForSettlement(sid, { commit = true })` automatically after `MarketEventProducer.EvaluateSettlement`, `TraderRestock.Run`, and `SettlementMarket.Recover` when pressure/events change.
  - Wire `DTCommon.TradePresentationHelpers` (`FormatPriceTags`, `FormatBreakdown`) and `quoteRowTotal` (marginal slippage preview via `Stock.QuoteBatch`) into `DTCommon_TradePresentation.lua` → `PsychopatzTradeEndpoint`.
  - Wire `DTCommon.RadioOS.BuildMarketAlertSummary` into live Radio OS rendering in `DTCommon_RadioOS.lua`.
  - Wire `dt.trader.market_rumors` (`.convo` DSL, respecting `convoTopic` from `MarketEventRegistry`) into `DTCommon_TraderConversation.lua`, and update `DTCommon_WorldKnowledge.lua` to prefer `payload.displayHeadline` / `MarketEventRegistry.ResolveHeadline`.
- **Final Closure Gate (`DT-E5`):**
  - New regression tests in `tests/domains/market_economy/modular_registry_wiring_test.lua` proving:
    1. A third-party addon registering a custom event (`coffee_craze`) + custom fluid (`Biodiesel`) + custom profile + `.convo` extension automatically triggers, prices, formats localized headlines, clears/cools down, and resolves `.convo` rumors with zero `DTCommon` edits.
    2. `trade_windfall` deterministically fires via the registry opportunity trigger.
    3. Zero double-stacking on `MarkSettlementVisit` + `ExecuteTradeBasket` (`S1`).
    4. Newly created traders persist `specialtyID`/`targetBudget` and apply live specialty spreads (`S2`).
    5. Client `endpoint:quoteRowTotal(...)` matches server `ExecuteTradeBasket` marginal slippage to the exact dollar (`S3`).
    6. Caravan `SettlementExchange` updates `itemFlows` (`S4`).
    7. `WantedOrders` auto-commits `market.wantedTags` and activates Wanted buyback bonus + Trade UI tags + Radio OS alert lines + `.convo` rumor selection live (`S6`, `S8`).
    8. Unmount callback resets in-memory storage caches (`S9`).
  - Run `python3 tests/run_tests.py --rebuild-manifest && python3 tests/run_tests.py --suite all` in `DynamicTrading`, relevant suites in `psychopatzCore`, and `MarketSense` Lua suite (`18/18 | tier0=15/15`); confirm zero bare `table.sort`, zero inline sort closures in touched files, `git diff --check` clean.
  - Reconcile `PROGRESS.md` & `HANDOFF.md` with exact final commit SHAs (`psychopatzCore` → `DynamicTrading`) and output concise native SP/MP checklist.
