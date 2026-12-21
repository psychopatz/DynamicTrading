# Handoff — Dynamic Economy Overhaul

## Active State
- **Job Folder:** `/home/psychopatz/Zomboid/Workshop/DynamicTrading/Docs/Jobs/DynamicEconomyOverhaul/`
- **Phase Status:**
  - `DT-E1` (Full-Catalog Stratified Sampling & Modded Parity): `DONE` (`MarketSense@026739c`, `DynamicTrading@2580d82f`)
  - `DT-E2` (Two-Tier Market Math, Player-Driven Inflation, Slippage & Fluid Primitive): `DONE` (`DynamicTrading@5e2fc246`)
  - `DT-E3` (Market Lifecycle, Treasuries, Living Rotation, Parameterized Event Builder & PZS1 v2 Storage): `DONE` (`DynamicTrading` committing now)
  - `DT-E4` (Wanted Orders, `.convo` Market Rumors, Radio OS & Trade UI Feedback + Full Closure): `IN_PROGRESS`

## Repository Baseline (Verify Fresh Before Editing)
| Repo | Path | Branch | Verified HEAD | Role |
| :--- | :--- | :--- | :--- | :--- |
| **MarketSense** | `/home/psychopatz/Zomboid/Workshop/MarketSense` | `main` | `026739c` | Upstream read-only `SampleItems` + subcategory/tag index (`DT-E1` done) |
| **DynamicTrading** | `/home/psychopatz/Zomboid/Workshop/DynamicTrading` | `main` | `5e2fc246` | Primary implementation owner (`DT-E3` committing → `DT-E4`) |
| **psychopatzCore** | `/home/psychopatz/Zomboid/Workshop/psychopatzCore` | `main` | `378909bc` | Verification participant (no edits expected) |

## Key Invariants to Carry Across All Phases
1. **MarketSense Boundary:** Immutable intrinsic prices + read-only catalog sampling only. Never put settlement pressure, trader budgets, or DT policy in MarketSense.
2. **Inflation Model:** Strictly world-event + scarcity/trade-volume driven (zero arbitrary time-tax).
3. **Fluid Primitive:** Server-authoritative `DTCommon.FluidService` decoupled from UI/generator specifics (pure primitive contract + trader reserve support).
4. **Loop Guard:** `dt-market:*` events never feed back into `PsychopatzCore.ScopedWorldEvents` or ProjectHoomans world events.
5. **Zero Bare `table.sort` & Dual-Mode Parity:** Use `PsychopatzCore.Util.sort` with static comparators; test both `DT_STANDALONE` (`PNC == nil`) and `DT_EXPANDED` across SP and Dedicated MP.
