# DynamicTrading — Agent Policy

## Durable-policy & ownership rules
- Keep `AGENTS.md` small and durable; put goal state, phases, Next Chunks, and progress in `Docs/` job docs (keep `/goal` prompts conversational).
- **Ownership boundary:** `MarketSense` owns immutable intrinsic prices, taxonomy, availability, and read-only catalog queries/sampling (`DTCommon.MarketSenseGateway`). `DynamicTrading` owns stock generation/rotation, budgets/treasuries, price regulation, scarcity/event-driven inflation, market events, fluid commerce primitives, and trade authority. Never merge merchant stock/budget into PsychopatzCore actor personal inventory or push DT gameplay policy into MarketSense.
- **Storage & MP hygiene:** Persist compact typed PZS1 shards via `PsychopatzCore.Storage.StoreManager` (`DTCommon_StorageIO` / `DTCommon_MarketCodec` / `DTCommon_TraderCodec`), reset in-memory stores on unmount / `OnMainMenuEnter`, and cache MP projections in `DTCommon_StorageSync` without leaking server-only state.

## Unified SP/MP & Kahlua2 rules
- **Dual-mode isolation:** `DTCommon` + `DTAbstract` must run cleanly standalone (`PNC == nil`) in SP and Dedicated MP; `DTLive` attaches as an optional expansion listening to `PNC.WorldPopulation.Events.WorldSeedCommitted` and Core readiness.
- **Core primitives only:** Use `PsychopatzCore.RuntimeRole`, `WorldReadiness` (`IsSimulationActive()`), `Transport` (`SendToClient`/`SendToAuthority`), `TickBus`, `Players`, and `EngineSignals` (`GetWorldAgeHours`). Zero raw `isServer()`/`isClient()`/`triggerEvent("OnServerCommand")` copies or legacy shims.
- **Kahlua2 & modularity:** Use `PsychopatzCore.Util.sort` with static comparators (zero bare `table.sort`), zero hot-path allocations/closures, flat payloads, `safeBoundary` on cross-mod boundaries, and cohesive slices (`<= 350 LOC` target).
- **Execution hygiene:** Work sequentially (no swarms); use `codebase-memory-mcp` (`search_graph`, `get_file_outline`, `get_code_snippet`) before broad reads. Reuse PsychopatzCore (`SpatialRelation`, `Conversation.Inline`, `TickBus`, `Util.sort`) and `MarketSense` (`DTCommon.MarketSenseGateway`) seams instead of duplicating helpers.
- **`.convo` vs. Lua data tables (zero split prose systems):** Author **all** player-facing spoken dialogue/clauses in `DTCommon/common/media/translation/<LANG>/ConvoBlocks/**/*.convo` (loaded by `PsychopatzCore`'s runtime `ConvoDSL` for `EN`/`TL`, predicates, and Convo Inspector). Keep Lua data tables strictly for non-prose combinatorial data (faction name word lists, archetypes, weights, coordinates).

## Canonical test suite
- Run `python3 tests/run_tests.py --suite all` (covers `DT_STANDALONE` + `DT_EXPANDED`; use `--domain`, `--case`, `--locate`, `--affected`, `--tier 0`).
- Place new Lua tests in `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named files). Run `--rebuild-manifest` after adding/removing tests.

## Git, runtime & publication
- Stay on existing `main` (never create branches across DynamicTrading/ProjectHoomans/PsychopatzCore). Verify local HEAD, dirty work, and worktrees first; preserve unrelated work; never blind-pull, force-push, reset, rebase, or auto-stash.
- Local commit != push != Workshop publication. Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
