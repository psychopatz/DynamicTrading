# Progress — Dynamic Economy Overhaul

- **Parent Goal Status:** `IN PROGRESS — DT-E1 COMPLETE, STARTING DT-E2`
- **Current Phase:** `DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive)
- **Last Verified Baseline:** 2026-12-21
  - `MarketSense`: `main` @ `026739c` (`DT-E1` committed; `18/18 lua | tier0=15/15`; pre-existing `marketsense_tool_smoke.py:373` assertion noted on `afaad88`)
  - `DynamicTrading`: `main` @ `de936482` → committing `DT-E1` (`13/13 lua | tier0=15/15`)
  - `psychopatzCore`: `main` @ `378909bc` (clean, no edits)

## Completed
- Live multi-repo audit across `DynamicTrading`, `MarketSense`, and `psychopatzCore` (`AUDIT.md`).
- Architecture, boundary contracts, math model, `FluidService` primitive, PZS1 v2 storage/codec plan, and modular event builder design locked (`ARCHITECTURE.md`, `ROADMAP.md`).
- Updated brief ownership/storage policy in `DynamicTrading/AGENTS.md`.
- **`DT-E1` (Full-Catalog Stratified Sampling & Modded Parity):**
  - `MarketSense` (`026739c`): Added lazy `bySubcategory`, `byTag`, `obtainableBySubcategory`, `obtainableModdedBySubcategory`, `obtainableByTag` indexes in `MS_ItemsRegistry_Query.lua`, O(`limit`) coprime-stride `MarketSense.SampleItems(options)` via `MS_PublicAPI.lua`, and `marketsense_sample_items_smoke.lua` (`18/18 lua | tier0=15/15`).
  - `DynamicTrading`: Extended `DTCommon_MarketSenseGateway.lua` (`Sample`, `GetStockRange`, `GetItemMeta`, enriched `factFrom`), expanded `DTCommon_TraderSpecialties.lua` across all 13 root categories (retired `"Junk"` → `"Misc"`, replaced inline sort closures with `Util.sort` + `_sortAsc`), implemented 4-shelf stratified `DTCommon_StockGenerator.lua` with `ModdedItemMixPercent` quota and `GetStockRange` scaling, wired `DTCommon_TraderStock.lua` + `DTCommon_Config.lua` / `sandbox-options.txt`, added `tests/domains/market_economy/stock_generation_parity_test.lua`, and verified `13/13 lua | tier0=15/15`.

## Next Chunk (`DT-E2`)
1. Implement `DTCommon_ItemFlow.lua` (sparse LRU max 32, hyperbolic `[0.35, 2.40]`, exponential tick-independent decay, marginal batch integral).
2. Widen category pressure to `[0.65, 1.55]`, add specialty buy/sell spreads, strict no-arbitrage (`sell <= floor(buy * 0.92)`), and wire `ExecuteTradeBasket` → `SettlementMarket.ApplyTradeFlow` (`100%` item + `20%` category spillover).
3. Fix degraded/partial trader-held instance pricing (`FLAG_CONDITION` / `FLAG_FLUID`), upgrade `MarketPricing.GetItemContext` for `item:` / `sub:` / `tag:` / `cat:` selectors, fix `DTCommon_CoreWorldEventProjection.lua` to emit `sub:Liquid.Fuel` & `sub:Beverage.Water`, and implement `DTCommon_FluidService.lua`.
4. Add `DT-E2` domain tests, verify `python3 tests/run_tests.py --suite all`, commit locally, and continue to `DT-E3`.
