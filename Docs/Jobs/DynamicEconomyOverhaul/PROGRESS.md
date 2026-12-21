# Progress — Dynamic Economy Overhaul

- **Parent Goal Status:** `IN PROGRESS — DT-E3 COMPLETE, STARTING DT-E4`
- **Current Phase:** `DT-E4` (Gameloop Layer, `.convo` Market Rumors, Radio OS & Trade UI Feedback + Full Closure)
- **Last Verified Baseline:** 2026-12-21
  - `MarketSense`: `main` @ `026739c` (`DT-E1` committed; `18/18 lua | tier0=15/15`; pre-existing `marketsense_tool_smoke.py:373` assertion noted on `afaad88`)
  - `DynamicTrading`: `main` @ `5e2fc246` → committing `DT-E3` (`15/15 lua | tier0=15/15`)
  - `psychopatzCore`: `main` @ `378909bc` (clean, no edits)

## Completed
- Live multi-repo audit across `DynamicTrading`, `MarketSense`, and `psychopatzCore` (`AUDIT.md`).
- Architecture, boundary contracts, math model, `FluidService` primitive, PZS1 v2 storage/codec plan, and modular event builder design locked (`ARCHITECTURE.md`, `ROADMAP.md`).
- Updated brief ownership/storage policy in `DynamicTrading/AGENTS.md`.
- **`DT-E1` (Full-Catalog Stratified Sampling & Modded Parity):** Committed (`MarketSense@026739c`, `DynamicTrading@2580d82f`).
- **`DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive):** Committed (`DynamicTrading@5e2fc246`).
- **`DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage):**
  - Upgraded `DTCommon_MarketSchema.lua` & `DTCommon_MarketCodec.lua` to PZS1 v2 (`treasury`, 13 categories, interned `itemFlows` via `WorldCatalog.DOMAINS.ITEMS`, `wantedTags`, typed interned `writeEvents`/`readEvents` with `params`, and v1→v2 reader upgrade).
  - Updated `DTCommon_TraderCodec.lua` (persists `specialtyID`, `targetBudget`, `lastRestockAt`, `fluidReserves`; stops writing dead static `restockItems`; `Util.sort` + `_sortRetired`).
  - Added `Storage.ResetSession()` hooked to `Events.OnMainMenuEnter` in `DTCommon_Storage.lua`, plus revision-keyed MP projection caching & `conditionCooldowns` stripping in `DTCommon_StorageSync.lua`.
  - Expanded `DTCommon_MarketProfiles.lua` to 5 profiles (`default`, `farm`, `military`, `industrial`, `commercial`) across all 13 MarketSense categories.
  - Added `BroadcastPlayerNamesInMarketNews` sandbox toggle in `DTCommon_Config.lua` / `sandbox-options.txt`.
  - Upgraded `DTCommon_MarketEventDefinitions.lua` & `DTCommon_MarketEventProducer.lua` into the parameterized archetype builder (`item_glut`, `item_shortage`, `category_shortage`, `category_surplus`, `trade_windfall`; compound IDs, max 4/settlement, `DTCommon.RegisterMarketEventArchetype`, strict `dt-market:*` loop guard).
  - Added `DTCommon_TraderRestock.lua` (spoiled cleanup, 40% stale trim, `StockGenerator` refill, `record.b` ↔ `settlement.treasury` reconciliation), wired `DTCommon_CoreActorPolicy.lua`, migrated `DTCommon_SettlementExchangeCandidates.lua` onto `MarketGateway.Sample`, and verified `tests/domains/market_economy/economy_soak_90d_test.lua` (`15/15 lua | tier0=15/15`).

## Next Chunk (`DT-E4`)
1. Implement `DTCommon_WantedOrders.lua` (2–3 dynamic Wanted orders per settlement/trader paying elevated buyback bounded by no-arbitrage).
2. Parameterize `DTCommon_MarketEventPresentation.lua` & `DTCommon_RadioOS.lua`, expose compact price-reason tags in `DTCommon_TradePresentation.lua`.
3. Project live market/wanted context in `DTCommon_ConvoDSLAdapter.lua` and add `ConvoBlocks/social/trader_market_rumors.convo` + `EN`/`TL` localization keys.
4. Run final cross-repo verification (`DynamicTrading --suite all`, `MarketSense --suite lua`, `psychopatzCore` relevant suites, bare `table.sort` audit, `git diff --check`), reconcile docs to `READY FOR USER LIVE TEST`, and commit locally.
