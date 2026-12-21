# Progress — Dynamic Economy Overhaul

- **Parent Goal Status:** `IN PROGRESS — DT-E2 COMPLETE, STARTING DT-E3`
- **Current Phase:** `DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage)
- **Last Verified Baseline:** 2026-12-21
  - `MarketSense`: `main` @ `026739c` (`DT-E1` committed; `18/18 lua | tier0=15/15`; pre-existing `marketsense_tool_smoke.py:373` assertion noted on `afaad88`)
  - `DynamicTrading`: `main` @ `2580d82f` → committing `DT-E2` (`14/14 lua | tier0=15/15`)
  - `psychopatzCore`: `main` @ `378909bc` (clean, no edits)

## Completed
- Live multi-repo audit across `DynamicTrading`, `MarketSense`, and `psychopatzCore` (`AUDIT.md`).
- Architecture, boundary contracts, math model, `FluidService` primitive, PZS1 v2 storage/codec plan, and modular event builder design locked (`ARCHITECTURE.md`, `ROADMAP.md`).
- Updated brief ownership/storage policy in `DynamicTrading/AGENTS.md`.
- **`DT-E1` (Full-Catalog Stratified Sampling & Modded Parity):** Committed (`MarketSense@026739c`, `DynamicTrading@2580d82f`).
- **`DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive):**
  - Added `DTCommon_ItemFlow.lua` (sparse LRU max 32, hyperbolic `[0.35, 2.40]`, tick-independent exponential decay, exact marginal batch integration).
  - Upgraded `DTCommon_MarketPricing.lua` (widened category modifier `[-0.35, +0.55]` -> `[0.65, 1.55]`, `item:`/`sub:`/`tag:`/`cat:` selector matching, `itemFlows`/`wantedTags` context, `Util.sort` + `_sortAsc`).
  - Fixed `DTCommon_CoreWorldEventProjection.lua` to emit `sub:Liquid.Fuel`, `cat:Electronics`, and `sub:Beverage.Water` on utility shutoffs.
  - Upgraded `DTCommon_TraderStock.lua` (specialty buy/sell spreads, `QuoteBatch`, strict `sell <= floor(buy * 0.92)` no-arbitrage, `ComputeRecordFactor` for degraded/partial `FLAG_CONDITION`/`FLAG_USED_DELTA`/`FLAG_FLUID`/`FLAG_FOOD` records).
  - Upgraded `DTCommon_SettlementMarket.lua` (exponential recovery + `ApplyTradeFlow` with `100%` item + `20%` category spillover) and `DTCommon_TraderService.lua` (basket slippage + post-trade `ApplyTradeFlow` + optional `MarketEventProducer.EvaluateSettlement` hook).
  - Added server-authoritative `DTCommon_FluidService.lua` (vessel-floor stripping, purity/tainted/poison/mixture rejection, atomic reserve ↔ `FluidContainer` transfer).
  - Added `tests/domains/market_economy/pricing_slippage_fluid_test.lua` and verified `14/14 lua | tier0=15/15`.

## Next Chunk (`DT-E3`)
1. Upgrade `DTCommon_MarketSchema.lua` & `DTCommon_MarketCodec.lua` to PZS1 v2 (`treasury`, 13 categories, interned `itemFlows`, `wantedTags`, typed interned `writeEvents`/`readEvents` with `params`, v1→v2 reader support).
2. Update `DTCommon_TraderCodec.lua` (`specialtyID`, `targetBudget`, `lastRestockAt`, `fluidReserves`), `DTCommon_Storage.lua` (unmount/`OnMainMenuEnter` reset), `DTCommon_StorageSync.lua` (revision-cached projections), and `DTCommon_MarketProfiles.lua` (all 13 categories).
3. Upgrade `DTCommon_MarketEventDefinitions.lua` & `DTCommon_MarketEventProducer.lua` into the parameterized archetype builder (`item_glut`, `item_shortage`, `category_shortage`, `category_surplus`, `trade_windfall`; compound IDs, max 4/settlement, `BroadcastPlayerNamesInMarketNews` toggle).
4. Implement `DTCommon_TraderRestock.lua`, migrate `DTCommon_SettlementExchangeCandidates.lua` onto full-pool `MarketGateway.Sample`, prove with `economy_soak_90d_test.lua`, commit locally, and continue to `DT-E4`.
