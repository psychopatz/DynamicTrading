# Dynamic Economy Overhaul (`DT-E1`–`DT-E5`)

## Objective
Overhaul DynamicTrading's item/stock generation, price regulation, emergent scarcity/event-driven inflation, fluid commerce primitives, settlement treasuries, and modular market events—delivering true vanilla + modded catalog parity, a clean modder-extensible `common/` registry architecture, zero split systems, and a strategic, living economy built cleanly over MarketSense's immutable intrinsic pricing and taxonomy.

## Participating Repositories (Strict Dependency Order)
1. **MarketSense** (`/home/psychopatz/Zomboid/Workshop/MarketSense`) — Read-only catalog indexing/sampling upgrade (`SampleItems` + subcategory/tag/rarity index in `MS_ItemsRegistry_Query.lua` and `MS_PublicAPI.lua`). Completed in `DT-E1` (`026739c`). Zero DynamicTrading gameplay policy belongs in MarketSense.
2. **psychopatzCore** (`/home/psychopatz/Zomboid/Workshop/psychopatzCore`) — Reused infrastructure (`StoreManager`, `WorldCatalog`, `PsychopatzInventory`, `RuntimeRole`, `WorldReadiness`, `TickBus`, `Transport`, `Util.sort`, `ConvoDSL`, `ScopedWorldEvents`) plus two tiny, generic, DT-agnostic Trade UI hooks in `DT-E5` (`endpoint.quoteRowTotal` callback and optional `row.priceTagText`/`row.priceTooltip` display fields in `PsychopatzTradeEndpoint` / `PsychopatzTradeWindow`).
3. **DynamicTrading** (`/home/psychopatz/Zomboid/Workshop/DynamicTrading`) — Primary owner (`DTCommon` `common/` + `42.23/`, `DTAbstract` standalone `PNC == nil`, `DTHoomans` expanded).

## Locked User Design Decisions
1. **World-Event & Scarcity-Driven Inflation:** No arbitrary time-tax. Prices move organically from real supply/demand pressure, trade volume, and modular world/market events (e.g., Player 1 dumping Cabbage triggers an `item_glut:Base.Cabbage` crash; overbuying Antibiotics or Fuel triggers a shortage spike).
2. **Primitive Fluid Commerce Layer:** Reusable server-authoritative `DTCommon.FluidService` primitive (per-liter quoting stripped of vessel value, purity/tainted validation, atomic fluid transfer) backed by a modder-extensible `common/` fluid registry so traders can refill player containers now and settlement/generator refueling can reuse the same primitive later.
3. **Modder-Friendly `common/` Registries (Not Build-Locked `42.23/` Monoliths):** Extensible registries (`MarketEventRegistry`, `SpecialtyRegistry`, `MarketProfileRegistry`, `FluidCommerceRegistry`) and split built-in definition files live under `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/{Registries,Definitions}/`, with the modder guide (`README_MODDING.md`) co-located inside `Definitions/` so Workshop subscribers can read it directly without needing repository access.
4. **Zero Split Systems:** One registry-driven event evaluator (`EvaluateSettlement`), one trade/caravan flow path (`ApplyTradeFlow`), one living restock path (`TraderRestock`), one live `.convo` market-rumor pipeline (`extend dialogue dt.trader.market_rumors`), and matching server/client marginal slippage totals.

## Document Map
- `AUDIT.md` — Verified pre-`DT-E1` defects plus post-`DT-E4` split-system & modder-ergonomics audit (`S1`–`S10`).
- `ARCHITECTURE.md` — Durable contracts: MarketSense vs. DynamicTrading boundary, stratified stock generator, two-tier market math, `FluidService`, PZS1 v2 schema/codec, `common/` modular registries, and live UI/Radio/`.convo` wiring.
- `ROADMAP.md` — Complete parent objective, non-goals, vertical phases (`DT-E1`–`DT-E5`), and acceptance gates.
- `PROGRESS.md` — Verified current truth and active Next Chunk.
- `HANDOFF.md` — Resumable multi-repo state baton.
- `AGENT_RUNBOOK.md` — Single-agent sequential workflow, Kahlua2/SP-MP rules, test gates, and Git safety.
