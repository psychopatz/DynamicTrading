# Trader Archetypes, Logistics & Appetite Pipeline (`DT-A1`–`DT-A5`)

## Objective
Unify DynamicTrading's trader identity, stock curation, carrying-weight logistics, MarketSense-indexed budgets, and a realistic server-authoritative **Trader Wants & Refusals (Appetite)** pipeline into one self-registering, modder-friendly `common/` architecture—replacing flat specialties, hardcoded `500.0` weights, random clutter/perishable stacks, static out-of-scale budgets, and "buy everything" dumpster behavior.

## Participating Repositories (Strict Dependency Order)
1. **psychopatzCore** (`/home/psychopatz/Zomboid/Workshop/psychopatzCore`) — Two tiny, generic, DT-agnostic Trade UI hooks only (`maxAcceptQty` clamp on `+` controls + muted/disabled refused-row display with reason text in `PsychopatzTradeWindow.lua` / `PsychopatzTradeEndpoint.lua`). Zero DT gameplay policy in Core.
2. **DynamicTrading** (`/home/psychopatz/Zomboid/Workshop/DynamicTrading`) — Primary owner (`DTCommon` `common/` + `42.23/`, `DTAbstract` standalone `PNC == nil`, `DTHoomans` expanded).
3. **MarketSense** (`/home/psychopatz/Zomboid/Workshop/MarketSense`) — Read-only verification participant (exposes live price scale / policy multiplier and immutable taxonomy/prices; zero DT gameplay policy in MarketSense).

## Locked Design Decisions
1. **Self-Registering `TraderArchetypeRegistry` (`common/`):** One file per archetype under `DTCommon/common/media/lua/shared/DTCommon/Definitions/TraderArchetypes/*.lua` (matching `MarketEvents/*.lua`). Zero `42.23/` shims, zero monoliths.
2. **Guaranteed Sellable Stock (`guaranteedStock`):** Each archetype declares guaranteed staples (exact `fullType` and/or MarketSense tag/subcategory selectors, e.g., Field Medic → Bandages, Disinfectant, FirstAid, Water) rolled as **Shelf 0** and topped up on restock, while always respecting MarketSense pricing and Economy Studio blacklists.
3. **Unified Weight & Capacity Logistics (`DTCommon_TraderCapacity.lua`):** Tiered realistic capacity (`survivor_junk` `20–35`, roaming foot caravan `65–120`, stationary settlement depot `400–800`), `usedWeight = store:getWeight()` everywhere, weight-budgeted stock generation (`50–75%` fill), and `validateTraderSellCapacity` with barter weight credit.
4. **MarketSense-Indexed Budgets & Treasuries:** Trader `targetBudget` and settlement `treasury` scale dynamically with MarketSense's live price index so budgets never stall on high-price Economy Studio presets.
5. **5-Stage Server-Authoritative Trader Appetite Pipeline (`DTCommon_TraderAppetite.lua`):** Hygiene/Condition → Junk/Quirk → Personal Overstock & Glut (`maxAcceptQty`) → Archetype `buyPolicy` → Urgent `Wanted`/Upkeep override, with deterministic personal quirks (e.g., Smoker) and a `TraderBuyStrictness` sandbox switch (`Realistic` / `Lenient` / `Open`).

## Document Map
- `AUDIT.md` — Verified live playtest & codebase defects across stock curation, weight/capacity (`W1`–`W5`), budgets, archetypes, and `DTHoomans` generation.
- `ARCHITECTURE.md` — Durable contracts for `TraderArchetypeRegistry`, `guaranteedStock`, `TraderCapacity`, curated `StockGenerator`, MarketSense-indexed budgets, `TraderAppetite`, Core Trade UI hooks, and `.convo` discovery.
- `ROADMAP.md` — Complete parent objective, non-goals, vertical phases (`DT-A1`–`DT-A5`), and behavioral acceptance gates.
- `PROGRESS.md` — Verified baseline (`PLANNED — READY FOR DT-A1`) and active Next Chunk.
- `HANDOFF.md` — Resumable 3-repo state baton.
- `AGENT_RUNBOOK.md` — Single-agent sequential workflow, Kahlua2/SP-MP rules, test gates, and Git safety.
