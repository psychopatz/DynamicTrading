# Agent Runbook — Dynamic Economy Overhaul (`DT-E1`–`DT-E5`)

## Operating Mode
- **Single-Agent Sequential Execution (No Swarms):** Execute phases sequentially in strict dependency order (`DT-E1`–`DT-E4` done → `DT-E5`: `psychopatzCore` generic hooks → `DynamicTrading` `common/` registries, `S1`–`S10` consolidation & live wiring). After each accepted phase, update `PROGRESS.md` and `HANDOFF.md`, commit phase-owned paths locally, and stop only for a genuine blocker or final user-owned native SP/MP handoff.
- **Read Order:**
  1. `DynamicTrading/AGENTS.md` (and `psychopatzCore/AGENTS.md` before editing `psychopatzCore`)
  2. `DynamicTrading/Docs/Jobs/DynamicEconomyOverhaul/README.md`
  3. `PROGRESS.md` and `HANDOFF.md`
  4. `AUDIT.md` (especially Section 5: `S1`–`S10`) and `ARCHITECTURE.md` (especially Section 8)
  5. Active phase (`DT-E5`) in `ROADMAP.md`
  6. Live source via `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`) and bounded line-range reads.

## Non-Negotiable Engineering Rules
1. **Strict Ownership:**
   - `MarketSense` owns immutable intrinsic prices, taxonomy, availability, and read-only sampling (`SampleItems`). No DT policy in `MarketSense`.
   - `psychopatzCore` owns generic UI/storage/convo primitives only (`quoteRowTotal` callback + optional `priceTagText`/`priceTooltip` display fields). No DT pricing policy in `psychopatzCore`.
   - `DynamicTrading` owns all economy registries (`DTCommon/common/.../{Registries,Definitions}/`), modder docs shipped inside `Definitions/README_MODDING.md`, stock generation/rotation, price regulation, events, fluid commerce, and live UI/Radio/`.convo` wiring.
2. **Reuse Core Primitives & Zero Split Systems:** Reuse `RuntimeRole`, `WorldReadiness`, `Transport`, `TickBus`, `Players`, `EngineSignals`, `StoreManager`, `WorldCatalog`, `PsychopatzInventory`, `Util.sort`, `ConvoDSL`, and `ScopedWorldEvents`. Collapse dual event producers (`S1`), dual trade/caravan flows (`S4`), dual restock paths (`S5`), and hardcoded monoliths (`S7`, `S10`).
3. **Kahlua2 & Modularity:** Zero bare `table.sort`, zero inline sort closures (use `PsychopatzCore.Util.sort` with module-level static comparators), zero hot-path allocations, flat network/storage payloads, cohesive `<= 350 LOC` modules, and `Storage.ResetSession()` wired on `StoreManager` unmount + `OnMainMenuEnter`.
4. **Dual-Mode & Canonical Test Discipline:**
   - Place new DynamicTrading tests under `tests/domains/market_economy/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat `*_smoke.lua`, no hardcoded `42.xx` paths, no phase-named files).
   - Run `python3 tests/run_tests.py --rebuild-manifest` after adding/removing tests.
   - Verify `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` + `--tier 0` via `python3 tests/run_tests.py --suite all`, plus relevant `psychopatzCore` suites and `MarketSense` Lua non-regression (`18/18 | tier0=15/15`).

## Git & Runtime Safety
- Stay on existing `main` in all repos — never create branches, push, force-push, rebase, reset, amend, or auto-stash.
- Verify `git status -sb` and `HEAD` before editing; preserve unrelated work; stage only phase-owned paths; run `git diff --check`.
- Commit locally per phase in strict dependency order (`psychopatzCore` → `DynamicTrading`). Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
