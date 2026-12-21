# Agent Runbook — Dynamic Economy Overhaul (`DT-E1`–`DT-E4`)

## Operating Mode
- **Single-Agent Sequential Execution (No Swarms):** Execute phases sequentially in dependency order (`DT-E1` → `DT-E2` → `DT-E3` → `DT-E4`). After each accepted phase, update `PROGRESS.md` and `HANDOFF.md`, commit phase-owned paths locally, and continue automatically until `DT-E4` passes (stopping only for a genuine blocker or final user-owned native SP/MP handoff).
- **Read Order:**
  1. `DynamicTrading/AGENTS.md`
  2. `DynamicTrading/Docs/Jobs/DynamicEconomyOverhaul/README.md`
  3. `PROGRESS.md` and `HANDOFF.md`
  4. `AUDIT.md` and `ARCHITECTURE.md`
  5. Active phase in `ROADMAP.md`
  6. Live source via `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`) and bounded line-range reads.

## Non-Negotiable Engineering Rules
1. **Strict Ownership:** `MarketSense` receives only generic read-only catalog indexing/sampling (`SampleItems`). All stock generation, price regulation, scarcity/event inflation, fluid commerce primitives, treasuries, and events live in `DynamicTrading` (`DTCommon` + thin `DTAbstract`/`DTHoomans` wiring).
2. **Reuse Core Primitives:** Use `PsychopatzCore.RuntimeRole`, `WorldReadiness`, `Transport`, `TickBus`, `Players`, `EngineSignals`, `Storage.StoreManager`, `WorldCatalog`, `PsychopatzInventory`, `Util.sort`, `ConvoDSL`, and `ScopedWorldEvents`. No parallel stores, no legacy `ModData`/`getFileWriter`, no raw `isServer()`/`isClient()` guesses.
3. **Kahlua2 & Modularity:** Zero bare `table.sort` (use `PsychopatzCore.Util.sort` with static comparators), zero hot-path closures/allocations, flat network/storage payloads, `<= 350 LOC` cohesive modules, zero `pcall` for normal control flow where avoidable.
4. **Clean Replacement Over Shims:** Retire dead static `policy.restock.items` and alphabetical `limit = 32` / `limit = 8` pulls directly as callers migrate. Keep PZS1 v1→v2 reader compatibility only inside `DTCommon_MarketCodec.lua` so existing dev saves load cleanly.
5. **Dual-Mode & Canonical Test Discipline:**
   - Place new DynamicTrading tests under `tests/domains/market_economy/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat `*_smoke.lua`, no hardcoded `42.xx` paths, no phase-named test files).
   - Run `python3 tests/run_tests.py --rebuild-manifest` after adding/removing tests.
   - Verify `DT_STANDALONE` (`PNC == nil`) + `DT_EXPANDED` + `--tier 0` (`pz-verify --kahlua`) via `python3 tests/run_tests.py --suite all`.
   - When touching `MarketSense`, run `MarketSense/tests/run_tests.py --suite all` before proceeding to `DynamicTrading`.

## Git & Runtime Safety
- Stay on existing `main` in all repos — never create branches, force-push, rebase, reset, amend, or auto-stash.
- Verify `git status -sb` and `HEAD` before editing; preserve unrelated work; stage only phase-owned paths; run `git diff --check`.
- Commit locally per phase in strict dependency order (`MarketSense` → `DynamicTrading`). Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
