# Handoff — Trader Archetypes, Logistics & Appetite Pipeline

## Active State
- **Job Folder:** `/home/psychopatz/Zomboid/Workshop/DynamicTrading/Docs/Jobs/TraderArchetypesLogisticsAppetite/`
- **Phase Status:**
  - `DT-A1` (Generic Core Trade UI Hooks — `maxAcceptQty` & Refused-Row Display): `DONE` (`psychopatzCore` `f753d8b2`)
  - `DT-A2` (Self-Registering `TraderArchetypeRegistry`, 11 Archetypes w/ `guaranteedStock`, & MarketSense-Indexed Budgets): `DONE` (`DynamicTrading` `39f38d82`)
  - `DT-A3` (Unified Weight Logistics `TraderCapacity` & Curated Weight-Aware `StockGenerator`): `DONE` (`DynamicTrading` `75dc4ad6`)
  - `DT-A4` (5-Stage Server-Authoritative `TraderAppetite` Wants & Refusals Pipeline): `DONE` (`DynamicTrading` `100ede70`)
  - `DT-A5` (Archetype Visuals, `DTHoomans` Generation Parity, `.convo` Buy Discovery & Closure): `DONE` (`DynamicTrading` closure commit)
- **Overall Status:** `READY FOR USER LIVE TEST`

## Repository State
| Repo | Path | Branch | Role | Status |
| :--- | :--- | :--- | :--- | :--- |
| **psychopatzCore** | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | Generic `maxAcceptQty` + refused-row Trade UI hooks (`DT-A1`) | `f753d8b2`, clean |
| **DynamicTrading** | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | Primary owner (`DT-A2`–`DT-A5`) | Committed locally |
| **MarketSense** | `/home/psychopatz/Zomboid/Workshop/MarketSense` | `main` | Read-only verification participant | `026739c`, untouched |

## Verified Invariants
1. **Self-Registering `common/` Archetypes (Zero Shims):** 11 individual files under `DTCommon/common/media/lua/shared/DTCommon/Definitions/TraderArchetypes/*.lua` self-register into `TraderArchetypeRegistry`. `SpecialtyRegistry.lua` and `Definitions/Specialties/*.lua` are retired with zero residue. `Definitions/README_MODDING.md` is updated.
2. **Guaranteed Stock Safety:** Shelf 0 resolves exact `fullType` and MarketSense selectors, validates via `Stock.Price` + `MarketSenseGateway.Get` (skipping Economy Studio blacklists cleanly), fits carrying weight, and tops up `restock ~= false` entries on restock.
3. **Single Weight Truth:** `usedWeight` is always `store:getWeight()` across `DTAbstract` and `DTHoomans`; `DTHoomans_CaravanService_Spec.lua` drops `(1 + red)` bag inflation; `validateTraderSellCapacity` credits freed barter weight before rejecting with `"trader_capacity_exceeded"`.
4. **MarketSense-Indexed Budgets:** Trader `targetBudget` and settlement baseline `treasury` scale dynamically by `MarketSenseGateway.GetPriceScaleFactor()` (`[0.25, 25.0]`).
5. **Server-Authoritative Appetite:** `DTCommon_TraderAppetite.Evaluate` runs identically in `SnapshotSellRows` and `prepareSellRows` with `TraderBuyStrictness` (`Realistic` / `Lenient` / `Open`), deterministic quirks (`smoker` / `teetotaler` / `bookworm`), and Stage 5 urgent override bounded by no-arbitrage (`<= floor(buy * 0.92)`).
6. **Pre-existing External Note:** `MarketSense` Lua suite passes `18/18 | tier0=15/15`; its Python `marketsense_tool_smoke.py:373` has a pre-existing assertion (`projected_rare["rarity"] == "Rare"`), untouched since `MarketSense` is read-only for this job.
