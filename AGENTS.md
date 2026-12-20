# DynamicTrading — Agent Repository Instructions

## Repository instruction-file hygiene

`AGENTS.md` contains durable repository-wide policy only.

- Never store the active goal, current phase, Next Chunk, implementation progress, accepted/completed phase history, migration status, or superseded goal instructions here.
- Goal-specific state belongs in the relevant `Docs/` roadmap/progress/runbook/architecture documents.
- Remove obsolete policy instead of retaining large `HISTORICAL` or `SUPERSEDED` sections; Git history is the archive.
- Keep executable `/goal` prompts conversational unless the user explicitly requests a checked-in prompt.

## Git and concurrent-work policy

- Never create a new Git branch for DynamicTrading work. This standing user rule also applies when coordinating ProjectHoomans and PsychopatzCore.
- Use existing `main` for authorized work only after checking the actual local branch/HEAD, upstream/remote state, dirty worktree, worktrees, and concurrent edits.
- Preserve unrelated work. Never use blind `git pull`, force-push, destructive reset/rebase, automatic stash/discard, or conflict resolution that overwrites uncertain changes.
- Remote GitHub state does not prove the user's local checkout is clean.
- If safe integration cannot be proven, report the concrete conflict instead of creating another branch or discarding work.

## Cross-system ownership

- DynamicTrading owns merchant/trader stock, budgets, quotes, and trade authority.
- PsychopatzCore actor personal inventory is a separate ownership boundary. Do not merge merchant stock/budget state into actor personal inventory merely because both concern items.
- Reuse public Core/Hoomans contracts where they exist rather than duplicating their state or gameplay authority.

## Unified SP/MP & Kahlua2 structural creed

- **Dual-mode isolation:** `DTCommon` + `DTAbstract` must run cleanly standalone (`PNC == nil`) in SP and Dedicated MP; `DTHoomans` attaches as a bounded optional expansion listening to `PNC.WorldPopulation.Events.WorldSeedCommitted` and Core readiness.
- **Core runtime primitives only:** Use `PsychopatzCore.RuntimeRole`, `WorldReadiness` (gate ticks on `IsSimulationActive()`), `Transport` (`SendToClient`/`SendToAuthority`), `TickBus`, `Players`, and `EngineSignals` (`GetWorldAgeHours`). Zero raw `isServer()`/`isClient()`/`triggerEvent("OnServerCommand")` copies or legacy shims.
- **Kahlua2-native modularity:** Use `PsychopatzCore.Util.sort` with static comparators (zero bare `table.sort`), zero hot-path allocations/closures, flat payloads, `safeBoundary` on cross-mod boundaries, and compact single-responsibility slices (`<= 350 LOC` target for refactored domains).
- **Execution hygiene:** Work sequentially as a single agent (no swarms); use `codebase-memory-mcp` for structural discovery before broad reads. Before implementing any helper, UI widget, math utility, or item taxonomy/name lookup, inspect and reuse existing PsychopatzCore (e.g. `SpatialRelation`, `Conversation.Inline`, `TickBus`, `Util.sort`) and `MarketSense` (via `DTCommon.MarketSenseGateway`) seams rather than duplicating logic or creating split systems.

## Canonical test suite

- Run `python3 tests/run_tests.py --suite all` (Lua 5.1.5 + Tier 0 static/B42 signature gates across `DT_STANDALONE` and `DT_EXPANDED`). Use `--domain <name>`, `--case <name>`, `--locate <name>`, or `--affected` for targeted runs and `--tier 0` for static gates only.
- Author new Lua tests under `tests/domains/<domain>/*_test.lua` using `require("tools.test_kernel.lua.kernel").forMod("DTCommon")` (no flat root `*_smoke.lua`, no bare `table.sort`, no hardcoded `42.xx` paths, no phase-named filenames). Run `python3 tests/run_tests.py --rebuild-manifest` after adding or removing test files.

## Native runtime and publication authority

- A Git commit or push is not Steam Workshop publication.
- Do not publish Workshop content or drive native Project Zomboid unless the user explicitly authorizes that action.
- If native SP/MP validation is user-owned, finish all developer-side implementation, harness, and regression work before handing off the live test.
