# Agent Runbook — Trader Archetypes, Logistics & Appetite (`DT-A1`–`DT-A5`)

## Operating Mode
- **Single-Agent Sequential Execution (No Swarms):** Execute phases sequentially in strict dependency order (`DT-A1` `psychopatzCore` → `DT-A2` → `DT-A3` → `DT-A4` → `DT-A5` `DynamicTrading`). After each accepted phase, update `PROGRESS.md` and `HANDOFF.md`, commit phase-owned paths locally, and continue automatically until `DT-A5` passes (stopping only for a genuine blocker or final user-owned native SP/MP handoff).
- **Read Order:**
  1. `DynamicTrading/AGENTS.md` and `psychopatzCore/AGENTS.md` (before editing Core)
  2. `DynamicTrading/Docs/Jobs/TraderArchetypesLogisticsAppetite/README.md`
  3. `PROGRESS.md` and `HANDOFF.md`
  4. `AUDIT.md` and `ARCHITECTURE.md`
  5. Active phase in `ROADMAP.md`
  6. Live source via `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`) and bounded line-range reads.

## Non-Negotiable Engineering Rules
1. **Strict Ownership:**
   - `psychopatzCore` receives only generic, DT-agnostic Trade UI hooks (`row.maxAcceptQty` clamp + muted/disabled `row.refused`/`row.refusedReason` display). Zero DT policy in Core.
   - `MarketSense` remains read-only (immutable prices/taxonomy + live price scale). Zero DT policy in MarketSense.
   - `DynamicTrading` owns `TraderArchetypeRegistry`, `Definitions/TraderArchetypes/*.lua` (1 file per self-registering archetype), `TraderCapacity`, curated `StockGenerator`, `TraderAppetite`, `DTHoomans` parity, and shipped `Definitions/README_MODDING.md`.
2. **Clean Replacement Over Shims:** Delete superseded `Registries/SpecialtyRegistry.lua`, `Definitions/Specialties/*.lua`, and hardcoded `500.0` capacity defaults as callers migrate. Keep zero compatibility wrappers or dead fallback branches.
3. **Kahlua2 & Modularity:** Zero bare `table.sort`, zero inline sort closures (use `PsychopatzCore.Util.sort` with module-level static comparators), zero hot-path allocations, flat network/storage payloads, cohesive `<= 350 LOC` modules, and strict `dt-market:*` loop guard preserved.
4. **Canonical Test & Dual-Mode Discipline:**
   - Place new DynamicTrading tests under `tests/domains/market_economy/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat `*_smoke.lua`, no hardcoded `42.xx` paths, no phase-named files).
   - Run `python3 tests/run_tests.py --rebuild-manifest` after adding/removing tests.
   - Verify `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` + `--tier 0` via `python3 tests/run_tests.py --suite all`, plus `psychopatzCore` inventory/UI suites and `MarketSense` Lua non-regression (`18/18 | tier0=15/15`).

## Git & Runtime Safety
- Stay on existing `main` in all repos — never create branches, push, force-push, rebase, reset, amend, or auto-stash.
- Verify `git status -sb` and `HEAD` before editing; preserve unrelated work; stage only phase-owned paths; run `git diff --check`.
- Commit locally per phase in strict dependency order (`psychopatzCore` → `DynamicTrading`). Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
