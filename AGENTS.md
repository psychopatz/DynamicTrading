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
- **Unified Lua `Dialogue` standard (`0` `.convo` files):** Author **all** spoken dialogue, stories, and overlays as self-registering pure-data Lua packs under `DTCommon/common/media/lua/shared/DTCommon/Dialogue/{Social,Stories,Text/<LANG>}/` using `PsychopatzCore/ConvoEngine/Dialogue` and `DialogueStories` (see Core `ConvoEngine/DIALOGUE_GUIDE.md`). Zero manual priority numbers, pure ASCII (`-`), 1993 Knox Country voice (no `"caps"`/`"coins"`/`"mercenary"`/`"Tier"`/`"XP"` in spoken prose), closed-end story leaves, `EN` + `TL` overlay parity, and zero inline spoken strings in handlers/UI.
- **Unified Primitive Feeling & Social Acts (Zero Split Demeanor):** Never create DT-only demeanor enums, parallel insult/escalation counters, or bespoke social-act routers. Consume `PsychopatzCore.Feeling` (12 canonical feelings in 4 families, 0 bytes persisted), route all social acts (`INSULT`, `GIFT`, `COMPLIMENT`, `APOLOGIZE`, `FLIRT`, `COMFORT`, `JOKE`, etc.) through `PsychopatzSocialNLU` + `SocialActRegistry`, hook DT consequences (trade cutoff, haggle patience) via `SocialActRegistry.RegisterConsequenceHook`, and author trader social lines additively in `social.act.*` / `dt.trader.*` with `feeling` / `feelingFamily` predicates (see Core `Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md`).

## Canonical test suite
- Run `python3 tests/run_tests.py --suite all` (covers `DT_STANDALONE` + `DT_EXPANDED`; use `--domain`, `--case`, `--locate`, `--affected`, `--tier 0`).
- Place new Lua tests in `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named files). Run `--rebuild-manifest` after adding/removing tests.

## Git, runtime & publication
- Stay on existing `main` (never create branches across DynamicTrading/ProjectHoomans/PsychopatzCore). Verify local HEAD, dirty work, and worktrees first; preserve unrelated work; never blind-pull, force-push, reset, rebase, or auto-stash.
- Local commit != push != Workshop publication. Never push, publish Workshop content, or launch native Project Zomboid unless explicitly authorized.
