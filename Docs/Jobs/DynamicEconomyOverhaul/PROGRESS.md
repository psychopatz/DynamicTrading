# Progress — Dynamic Economy Overhaul

- **Parent Goal Status:** `READY FOR USER LIVE TEST` (`DT-E1`–`DT-E4` complete)
- **Current Phase:** `COMPLETE — AWAITING USER NATIVE SP/MP VERIFICATION`
- **Last Verified Baseline:** 2026-12-21
  - `MarketSense`: `main` @ `026739c` (`18/18 lua | tier0=15/15`; pre-existing `marketsense_tool_smoke.py:373` assertion noted on `afaad88`)
  - `DynamicTrading`: `main` @ `34061d42` → committing `DT-E4` (`16/16 lua | tier0=15/15`)
  - `psychopatzCore`: `main` @ `378909bc` (clean, no edits)

## Completed
- Live multi-repo audit across `DynamicTrading`, `MarketSense`, and `psychopatzCore` (`AUDIT.md`).
- Architecture, boundary contracts, math model, `FluidService` primitive, PZS1 v2 storage/codec plan, and modular event builder design locked (`ARCHITECTURE.md`, `ROADMAP.md`).
- Updated brief ownership/storage policy in `DynamicTrading/AGENTS.md`.
- **`DT-E1` (Full-Catalog Stratified Sampling & Modded Parity):** Committed (`MarketSense@026739c`, `DynamicTrading@2580d82f`).
- **`DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive):** Committed (`DynamicTrading@5e2fc246`).
- **`DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage):** Committed (`DynamicTrading@34061d42`).
- **`DT-E4` (Gameloop Layer, `.convo` Market Rumors, Radio OS & Trade UI Feedback + Full Closure):**
  - Added `DTCommon_WantedOrders.lua` (2–3 dynamic Wanted orders from shortages, scarcity itemFlows, and demand gaps; optional commit to `market.wantedTags`).
  - Upgraded `DTCommon_MarketEventPresentation.lua` (importance/specificity sorting so item events lead over category events, parameterized `displayHeadline` / `targetLabel` / `cause` / `actorHint` propagated to `FactSpecification`).
  - Added `DTCommon.TradePresentationHelpers` (`FormatPriceTags`, `FormatBreakdown`) in `DTCommon_TradePresentation.lua`.
  - Added `DTCommon.RadioOS.BuildMarketAlertSummary` and static `_sortTraderRow` in `DTCommon_RadioOS.lua`.
  - Projected `market.settlement`, `market.event_type`, `market.target_label`, `market.cause`, `market.actor`, and `market.wanted_label` in `DTCommon_ConvoDSLAdapter.lua` (passing `{ now = ctx.now }`).
  - Added `ConvoBlocks/social/trader_market_rumors.convo` and `EN`/`TL` localization (`Sandbox.json`, `UI.json`).
  - Added `tests/domains/market_economy/gameloop_presentation_test.lua` and verified `16/16 lua | tier0=15/15` + `MarketSense 18/18 lua | tier0=15/15`.

## Next Chunk (User-Owned Native SP/MP Acceptance)
See final handoff checklist for SP/MP live verification (A–Z + modded stock variety, batch dump crash & rumor, power/water shutoff fuel/water spike, used item resale, save/reload persistence, and standalone/expanded parity).
