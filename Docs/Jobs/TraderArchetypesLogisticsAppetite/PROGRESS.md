# Progress — Trader Archetypes, Logistics & Appetite Pipeline

- **Parent Goal Status:** `READY FOR USER LIVE TEST`
- **Current Phase:** Closure Complete (`DT-A1`–`DT-A5` committed locally)
- **Last Verified Date:** 2026-12-21
  - `psychopatzCore`: `main` @ `f753d8b2` (`DT-A1` committed)
  - `DynamicTrading`: `main` (HEAD after `DT-A5` commit below)
  - `MarketSense`: `main` @ `026739c` (read-only, untouched)

## Completed Phases
- **`DT-A1` (`psychopatzCore` `f753d8b2`):** Generic, DT-agnostic `row.maxAcceptQty` clamp and muted/disabled `row.refused` / `row.refusedReason` display hooks in `PsychopatzTradeEndpoint.lua`, `PsychopatzTradeWindow.lua`, and `Model/_TradeRows.lua`, plus `trade_ui_generic_hooks` unit test.
- **`DT-A2` (`DynamicTrading` `39f38d82`):** Self-registering `common/` `TraderArchetypeRegistry.lua` + 11 individual `Definitions/TraderArchetypes/*.lua` files (`guaranteedStock`, `stockPolicy`, `buyPolicy`, `occupationHints`, `fluidReserves`, `visual`), retired `SpecialtyRegistry.lua` & `Definitions/Specialties/*.lua` (zero residue), updated `LoadBuiltins.lua` & `Definitions/README_MODDING.md`, and added `MarketSenseGateway.GetPriceScaleFactor()` scaling for trader budgets and settlement treasuries.
- **`DT-A3` (`DynamicTrading` `75dc4ad6`):** Added `DTCommon_TraderCapacity.lua` (tier `maxWeight` + slot limits), registered `DTAbstract` `getCapacity`, fixed `DTHoomans_CaravanService_Spec.lua` (`usedWeight = store:getWeight()`, real bag volume without `(1 + red)` inflation), added `validateTraderSellCapacity` (with barter weight credit returning `"trader_capacity_exceeded"`) in `DTCommon_TraderService.lua`, added `DTCommon_StockCuration.lua` + upgraded 5-shelf weight-budgeted `DTCommon_StockGenerator.lua` (Shelf 0 `guaranteedStock`, curation filters, role stack caps), updated `DTCommon_TraderRestock.lua` (`guaranteedStock` top-up), updated `DTCommon_Config.lua` / `sandbox-options.txt` / EN+TL `Sandbox.json` (`StockItemsPerTrader = 18`, `TraderBuyStrictness`).
- **`DT-A4` (`DynamicTrading` `100ede70`):** Added 5-stage server-authoritative `DTCommon_TraderAppetite.lua` (hygiene/condition with salvage exception, universal junk & deterministic personal quirks, overstock/glut `maxAcceptQty`, archetype `buyPolicy` + `TraderBuyStrictness`, urgent `Wanted`/upkeep override bounded by no-arbitrage `<= floor(buy * 0.92)`), wired into `SnapshotSellRows`, `prepareSellRows`, and `DTCommon_TradePresentation.lua`.
- **`DT-A5` (`DynamicTrading`):** Wired `archetype.visual` in `DTCommon_TraderPresets.lua`, fixed `DTHoomans_SettlementTrader.lua` & `DTHoomans_CaravanService_Finalize.lua` (`worldManaged`, `worldRole`, `settlementProfileID`, `actorOccupation`), exposed `archetypeID`/`archetypeLabel` in snapshots and Trade Window title (`Name (Archetype)` when role is known), added `"What are you buying?"` `.convo` discovery (`EN` & `TL`), added `tests/domains/market_economy/archetype_logistics_appetite_test.lua`, and reconciled job docs.

## Latest Verification Evidence
- `DynamicTrading`:
  - `--suite all`: `PASS 18/18 lua | tier0=15/15` (5.42s)
  - `--profile dt_standalone`: `PASS 18/18 lua | tier0=15/15` (5.23s)
  - `--profile dt_expanded`: `PASS 18/18 lua | tier0=15/15` (5.80s)
  - `--tier 0`: `PASS 0/0 lua | tier0=15/15` (2.01s)
  - `pz_kahlua_lint --severity ERROR`: `No issues found.`
  - `git diff --check`: clean
- `psychopatzCore`:
  - `--domain inventory --domain ui_preview_map`: `PASS 3/3 lua | tier0=15/15` (0.57s)
  - `--tier 0`: `PASS 0/0 lua | tier0=15/15` (0.21s)
- `MarketSense`:
  - Lua suite: `PASS 18/18 lua | tier0=15/15` (0.43s)
  - Note: pre-existing read-only Python `marketsense_tool_smoke.py:373` assertion (`projected_rare["rarity"] == "Rare"`) left untouched.

## Next Step
User-owned native Build 42 SP/MP live playtest (see final acceptance checklist). Do not push or publish without explicit authorization.
