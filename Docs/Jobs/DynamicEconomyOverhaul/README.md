# Dynamic Economy Overhaul (`DT-E1`–`DT-E4`)

## Objective
Overhaul DynamicTrading's item/stock generation, price regulation, emergent scarcity/event-driven inflation, fluid commerce primitives, settlement treasuries, and modular market events—delivering true vanilla + modded catalog parity and a strategic, living economy built cleanly over MarketSense's immutable intrinsic pricing and taxonomy.

## Participating Repositories (Strict Dependency Order)
1. **MarketSense** (`/home/psychopatz/Zomboid/Workshop/MarketSense`) — Read-only catalog indexing/sampling upgrade (`SampleItems` + subcategory/tag/rarity index in `MS_ItemsRegistry_Query.lua` and `MS_PublicAPI.lua`). Zero DynamicTrading gameplay policy belongs in MarketSense.
2. **DynamicTrading** (`/home/psychopatz/Zomboid/Workshop/DynamicTrading`) — Primary owner (`DTCommon`, `DTAbstract` standalone `PNC == nil`, `DTHoomans` expanded).
3. **psychopatzCore** (`/home/psychopatz/Zomboid/Workshop/psychopatzCore`) — Verification participant (reuse `StoreManager`, `WorldCatalog`, `PsychopatzInventory`, `RuntimeRole`, `WorldReadiness`, `TickBus`, `Transport`, `Util.sort`, `ConvoDSL`, `ScopedWorldEvents`).

## Locked User Design Decisions
1. **World-Event & Scarcity-Driven Inflation:** No arbitrary time-tax. Prices move organically from real supply/demand pressure, trade volume, and modular world/market events (e.g., Player 1 dumping Cabbage triggers a `item_glut:Base.Cabbage` crash; overbuying Antibiotics or Fuel triggers a shortage spike).
2. **Primitive Fluid Commerce Layer:** Build a reusable server-authoritative `DTCommon.FluidService` primitive (per-liter quoting stripped of vessel value, purity/tainted validation, atomic fluid transfer) so traders can refill player containers now and settlement/generator refueling can reuse the same primitive later.
3. **Pipeline & Storage Modernization:** Exponential tick-independent recovery, marginal batch slippage (kills single-basket dump exploits), strict no-arbitrage bid/ask invariant, PZS1 v2 typed codecs, MP projection caching, unmount session reset, and runtime `.convo` DSL market-rumor integration.

## Document Map
- `AUDIT.md` — Verified live codebase defects across stock, pricing, events, storage/codecs, and sync.
- `ARCHITECTURE.md` — Durable contracts: MarketSense vs. DynamicTrading boundary, stratified stock generator, two-tier market math, `FluidService`, PZS1 v2 schema/codec, parameterized event builder, and `.convo`/Radio OS wiring.
- `ROADMAP.md` — Complete parent objective, non-goals, vertical phases (`DT-E1`–`DT-E4`), and acceptance gates.
- `PROGRESS.md` — Verified current truth and active Next Chunk.
- `HANDOFF.md` — Resumable multi-repo state baton.
- `AGENT_RUNBOOK.md` — Single-agent sequential workflow, Kahlua2/SP-MP rules, test gates, and Git safety.
