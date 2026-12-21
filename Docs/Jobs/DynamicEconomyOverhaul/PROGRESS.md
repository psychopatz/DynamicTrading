# Progress — Dynamic Economy Overhaul

- **Parent Goal Status:** `READY FOR USER LIVE TEST`
- **Current Phase:** `DT-E1`–`DT-E5` complete and committed locally; awaiting user native SP/MP smoke test
- **Last Verified Date:** 2026-12-21
  - `MarketSense`: `main` @ `026739c` (`PASS 18/18 lua | tier0=15/15`; pre-existing unrelated `marketsense_tool_smoke.py:373` assertion on `afaad88`)
  - `psychopatzCore`: `main` @ `59a167f3` (`PASS 27/27 lua | py=3/3 | tier0=15/15`)
  - `DynamicTrading`: `main` @ `4fa28081` (`PASS 17/17 lua | tier0=15/15` across `--suite all`, `--profile dt_standalone`, `--profile dt_expanded`, and `--tier 0`; `git diff --check` clean)

## Completed
- Live multi-repo audit across `DynamicTrading`, `MarketSense`, and `psychopatzCore` (`AUDIT.md` Sections 1–5).
- Architecture, boundary contracts, math model, `FluidService` primitive, PZS1 v2 storage/codec plan, modular event builder design, and `common/` modder-friendly registry architecture locked (`ARCHITECTURE.md`, `ROADMAP.md`).
- Updated brief ownership/storage policy in `DynamicTrading/AGENTS.md`.
- **`DT-E1` (Full-Catalog Stratified Sampling & Modded Parity):** Committed (`MarketSense@026739c`, `DynamicTrading@2580d82f`).
- **`DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive):** Committed (`DynamicTrading@5e2fc246`).
- **`DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage):** Committed (`DynamicTrading@34061d42`).
- **`DT-E4` (WantedOrders, `.convo` Market Rumors, Radio OS & Trade Presentation Helpers):** Committed (`DynamicTrading@8db068c9`).
- **`DT-E5` (Modular `common/` Registries, Split-System Consolidation `S1`–`S10`, Co-Located Modder Guide & Live Gameloop Wiring):** Committed (`psychopatzCore@59a167f3`, `DynamicTrading@4fa28081`).
  - Added generic `quoteRowTotal(side, row, quantity)` and `priceTagText`/`priceTooltip` display hooks in `psychopatzCore` (`PsychopatzTradeEndpoint.lua`, `PsychopatzTradeWindow.lua`, `Model/_TradeRows.lua`).
  - Moved 4 canonical registries into `DTCommon/common/media/lua/shared/DTCommon/Registries/`, split built-in definitions into `DTCommon/common/media/lua/shared/DTCommon/Definitions/{MarketEvents,Specialties,MarketProfiles,Fluids}/`, shipped `Definitions/README_MODDING.md`, and added `TL/ConvoBlocks/social/trader_market_rumors.convo`.
  - Converted `42.23/` `DTCommon_MarketEventDefinitions.lua`, `DTCommon_TraderSpecialties.lua`, and `DTCommon_MarketProfiles.lua` into thin wrappers over the `common/` registries; drove `DTCommon_FluidService.lua` from `FluidCommerceRegistry`.
  - Consolidated `S1`–`S10`: single registry-driven `EvaluateSettlement` + `ResolveHeadline`; persisted `specialtyID`/`targetBudget` (including `CoreActorPolicy.Normalize` preservation fix) and hydrated `context.specialty`; routed `SettlementExchange.Execute` through `ApplyTradeFlow`; retired static `restockItems` encoding/fallback; added bounded lazy economy heartbeat in `TraderWorld.Tick`; hooked `Storage.ResetSession()` into `StoreManager.registerUnmountCallback`; wired live `WantedOrders` auto-commit, `TradePresentationHelpers`/`quoteRowTotal`, `RadioOS.BuildMarketAlertSummary`, `dt.trader.market_rumors`, and `WorldKnowledge` localized headline precedence.
  - Added `tests/domains/market_economy/modular_registry_wiring_test.lua` proving third-party addon extensibility (`coffee_craze`, `Biodiesel`, custom profile, `.convo` source), `trade_windfall`, zero double-stacking, specialty hydration, `quoteRowTotal` dollar-exact parity, `WantedOrders` auto-commit, `onUnmount` cache reset, and shipped modder guide / `TL` `.convo`.
- **`DT-E5` Post-Audit Live-Wiring Fixup:**
  - Fixed caravan disposal `itemFlows` (`DTCommon_SettlementExchange.lua` now builds `{ fullType, quantity, category }` arrays from `plan.operations` instead of passing raw `PsychopatzInventory` record tables to `Market.ApplyTradeFlow`, and returns final post-flow `marketRevision`).
  - Fixed live client marginal batch slippage & price tag pills over real SP/MP wire snapshots (`DTCommon_TraderStock.lua` emits compact `quoteBaseUnit`, `pairedBuyBaseUnit`, `itemFlow`, `itemFlowNorm`, `itemFlowMultiplier`, `marketModifier`, `eventPriceMultiplier`, and `wantedMatch` on both `SnapshotItems` and `SnapshotSellRows`, plus `Stock.EstimateBatchTotalFromSnapshotRow`; `DTCommon_TradePresentation.lua` adds `Helpers.QuoteRowTotal` & `Helpers.DecorateRow` resolving metadata from `endpoint.snapshot`).
  - Wired bounded lazy resident trader auto-restock (`<= 2` due `worldRole == "resident"` traders/tick) and static `_sortByTraderID` comparator in `DTCommon_TraderWorld.lua`.
  - Extended `tests/domains/market_economy/modular_registry_wiring_test.lua` with non-bypassed end-to-end assertions covering real wire snapshots (zero `pricingContext`), caravan disposal `itemFlows`, and resident auto-restock.

## Next Step
- User runs native Project Zomboid SP/MP live smoke checklist from `HANDOFF.md`. Do not push, publish Workshop content, or launch native Project Zomboid without explicit authorization.
