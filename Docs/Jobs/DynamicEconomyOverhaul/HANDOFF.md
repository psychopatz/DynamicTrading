# Handoff — Dynamic Economy Overhaul

## Active State
- **Job Folder:** `/home/psychopatz/Zomboid/Workshop/DynamicTrading/Docs/Jobs/DynamicEconomyOverhaul/`
- **Phase Status:**
  - `DT-E1` (Full-Catalog Stratified Sampling & Modded Parity): `DONE` (`MarketSense@026739c`, `DynamicTrading@2580d82f`)
  - `DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive): `DONE` (`DynamicTrading@5e2fc246`)
  - `DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage): `DONE` (`DynamicTrading@34061d42`)
  - `DT-E4` (WantedOrders, `.convo` Market Rumors, Radio OS & Trade Presentation Helpers): `DONE` (`DynamicTrading@8db068c9`)
  - `DT-E5` (Modular `common/` Registries, Split-System Consolidation `S1`–`S10`, Co-Located Modder Guide & Live Gameloop Wiring + Post-Audit Live-Wiring Fixup): `DONE` (`psychopatzCore@59a167f3`, `DynamicTrading@4fa28081`, `2b832145`)
  - `DT-E6` (Self-Registering `common/` Registries, Pre-Publication Legacy Purge & `WorldKnowledge` Fact Payload Fix): `DONE` (committed locally on `DynamicTrading` `main`)
- **Overall Status:** `READY FOR USER LIVE TEST`

## Final Verified Repository State
| Repo | Path | Branch | Verified HEAD | Verification |
| :--- | :--- | :--- | :--- | :--- |
| **MarketSense** | `/home/psychopatz/Zomboid/Workshop/MarketSense` | `main` | `026739c` | `PASS 18/18 lua \| tier0=15/15` (pre-existing `marketsense_tool_smoke.py:373` on `afaad88`) |
| **psychopatzCore** | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `59a167f3` | `PASS 27/27 lua \| py=3/3 \| tier0=15/15` |
| **DynamicTrading** | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `DT-E6` | `PASS 17/17 lua \| tier0=15/15` (`--suite all`, `dt_standalone`, `dt_expanded`, `--tier 0`; 0 legacy residue) |

## Key Invariants Verified
1. **Strict Ownership:** `MarketSense` = immutable intrinsic prices + read-only `SampleItems`; `psychopatzCore` = generic Trade UI hooks (`quoteRowTotal`, `priceTagText`/`priceTooltip`) with zero DT pricing policy; `DynamicTrading` = all economy rules, registries, and commerce state.
2. **Modder-Friendly Self-Registering `common/` Layout:** Extensible registries (`MarketEventRegistry`, `SpecialtyRegistry`, `MarketProfileRegistry`, `FluidCommerceRegistry`, plus `LoadBuiltins.lua`) and split self-registering definitions live in `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/{Registries,Definitions}/` with zero `42.23/` registry wrappers, and `Definitions/README_MODDING.md` ships inside the mod.
3. **Zero Split Systems & Zero Legacy Shims:** Single registry-driven `EvaluateSettlement`, unified trade + caravan `ApplyTradeFlow`, living `TraderRestock` only (`restockItems`, `DEFAULT_STOCK`, `Producer.Evaluate`, `dt-market-condition:`, `Stock.MarketPrice`, `Service.BindCaravan`, PZS1 v1 decode branches, and hardcoded `"food_shortage"` all retired), persisted `specialtyID`/`targetBudget`, exact client/server marginal slippage totals, and live wired `WantedOrders` (100% registry/modifier-driven), Trade UI tags, Radio OS alerts, `.convo` market rumors, and <= 11-key `WorldKnowledge` facts.
4. **Loop Guard & Kahlua2 Hygiene:** `dt-market:*` / `dt-market` loop guards active in both `CoreWorldEventProjection` and `DTHoomans_WorldEventProjection`; zero bare `table.sort` or inline sort closures in touched files; `onUnmount` resets `Storage.ResetSession()`; `git diff --check` clean.

## Native SP/MP Live Test Checklist
1. **Catalog & Modded Parity:** Spawn fresh traders in SP/MP and confirm A–Z vanilla + modded items appear across specialties (respecting `ModdedItemMixPercent`) and degraded/partial items price accurately.
2. **Slippage Preview & Price Tags:** Open Trade UI, queue bulk sell (e.g., 50x Cabbage), verify preview total matches executed server payout exactly, and confirm `[Wanted]` / `[Shortage]` / `[Glut]` tags and tooltips display cleanly.
3. **Specialty Spreads & Persistence:** Confirm newly spawned traders retain specialty buy/sell spreads and `targetBudget` after save/reload and after switching saves (unmount resets caches cleanly).
4. **Radio OS & `.convo` Rumors:** Verify Radio OS shows active market alert summary lines, asking a trader about market rumors triggers `dt.trader.market_rumors` (EN/TL), and `BroadcastPlayerNamesInMarketNews` toggles player names.
5. **Caravan & Economy Heartbeat:** Verify caravan arrivals update `itemFlows` and active events without duplicate `dt-market-condition:*` entries, and `WantedOrders` refresh after events/restocks.
6. **Modder Documentation:** Confirm `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/README_MODDING.md` is clear and matches the `DTCommon.Register*` APIs.
