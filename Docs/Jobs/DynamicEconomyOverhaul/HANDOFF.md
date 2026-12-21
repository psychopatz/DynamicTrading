# Handoff — Dynamic Economy Overhaul

## Active State
- **Job Folder:** `/home/psychopatz/Zomboid/Workshop/DynamicTrading/Docs/Jobs/DynamicEconomyOverhaul/`
- **Phase Status:**
  - `DT-E1` (Full-Catalog Stratified Sampling & Modded Parity): `DONE` (`MarketSense@026739c`, `DynamicTrading@2580d82f`)
  - `DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive): `DONE` (`DynamicTrading@5e2fc246`)
  - `DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage): `DONE` (`DynamicTrading@34061d42`)
  - `DT-E4` (WantedOrders, `.convo` Market Rumors, Radio OS & Trade Presentation Helpers): `DONE` (`DynamicTrading@8db068c9`)
  - `DT-E5` (Modular `common/` Registries, Split-System Consolidation `S1`–`S10`, Co-Located Modder Guide & Live Gameloop Wiring + Post-Audit Live-Wiring Fixup): `DONE` (`psychopatzCore@59a167f3`, `DynamicTrading@4fa28081` + live-wiring fixup commit)
- **Overall Status:** `READY FOR USER LIVE TEST`

## Final Verified Repository State
| Repo | Path | Branch | Verified HEAD | Verification |
| :--- | :--- | :--- | :--- | :--- |
| **MarketSense** | `/home/psychopatz/Zomboid/Workshop/MarketSense` | `main` | `026739c` | `PASS 18/18 lua \| tier0=15/15` (pre-existing `marketsense_tool_smoke.py:373` on `afaad88`) |
| **psychopatzCore** | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `59a167f3` | `PASS 27/27 lua \| py=3/3 \| tier0=15/15` |
| **DynamicTrading** | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `DT-E5 live-wiring fixup` | `PASS 17/17 lua \| tier0=15/15` (`--suite all`, `dt_standalone`, `dt_expanded`, `--tier 0`) |

## Key Invariants Verified
1. **Strict Ownership:** `MarketSense` = immutable intrinsic prices + read-only `SampleItems`; `psychopatzCore` = generic Trade UI hooks (`quoteRowTotal`, `priceTagText`/`priceTooltip`) with zero DT pricing policy; `DynamicTrading` = all economy rules, registries, and commerce state.
2. **Modder-Friendly `common/` Layout:** Extensible registries (`MarketEventRegistry`, `SpecialtyRegistry`, `MarketProfileRegistry`, `FluidCommerceRegistry`) and split built-in definitions live in `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/{Registries,Definitions}/`, with `Definitions/README_MODDING.md` shipped inside the mod.
3. **Zero Split Systems (`S1`–`S10`):** Single registry-driven `EvaluateSettlement`, unified trade + caravan `ApplyTradeFlow`, living `TraderRestock` only (static `restockItems` retired), persisted `specialtyID`/`targetBudget` preserved across `CoreActorPolicy.Normalize`, exact client/server marginal slippage totals, and live wired `WantedOrders`, Trade UI tags/tooltips, Radio OS alerts, and `.convo` market rumors.
4. **Loop Guard & Kahlua2 Hygiene:** `dt-market:*` events never feed back into `ScopedWorldEvents`; zero bare `table.sort` or inline sort closures in touched files; `onUnmount` resets `Storage.ResetSession()`; `git diff --check` clean.

## Native SP/MP Live Test Checklist
1. **Catalog & Modded Parity:** Spawn fresh traders in SP/MP and confirm A–Z vanilla + modded items appear across specialties (respecting `ModdedItemMixPercent`) and degraded/partial items price accurately.
2. **Slippage Preview & Price Tags:** Open Trade UI, queue bulk sell (e.g., 50x Cabbage), verify preview total matches executed server payout exactly, and confirm `[Wanted]` / `[Shortage]` / `[Glut]` tags and tooltips display cleanly.
3. **Specialty Spreads & Persistence:** Confirm newly spawned traders retain specialty buy/sell spreads and `targetBudget` after save/reload and after switching saves (unmount resets caches cleanly).
4. **Radio OS & `.convo` Rumors:** Verify Radio OS shows active market alert summary lines, asking a trader about market rumors triggers `dt.trader.market_rumors` (EN/TL), and `BroadcastPlayerNamesInMarketNews` toggles player names.
5. **Caravan & Economy Heartbeat:** Verify caravan arrivals update `itemFlows` and active events without duplicate `dt-market-condition:*` entries, and `WantedOrders` refresh after events/restocks.
6. **Modder Documentation:** Confirm `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/README_MODDING.md` is clear and matches the `DTCommon.Register*` APIs.
