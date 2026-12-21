# Roadmap — Trader Archetypes, Logistics & Appetite Pipeline (`DT-A1`–`DT-A5`)

## Parent Objective
Replace flat trader specialties, hardcoded `500.0` carrying weights, uncurated sparse stock with absurd stacks, static out-of-scale budgets, and "buy everything" dumpster behavior with one unified, self-registering `common/` **TraderArchetypeRegistry** (`guaranteedStock` + `stockPolicy` + `buyPolicy` + `occupationHints` + `visual`), realistic tier-based weight logistics, MarketSense-indexed dynamic budgets, and a 5-stage server-authoritative **Trader Appetite (Wants & Refusals)** pipeline across `psychopatzCore` and `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTHoomans`).

## Explicit Non-Goals (Out of Scope for This Job)
- Physical vehicle/trunk convoy inventories or generator refueling AI (capacity tiers are designed cleanly for future vehicle extension without building vehicle AI now).
- Player-owned shops, courier quest systems (`Dynamic-Objectives`), or NPC combat/pathing rewrites.
- Pushing DynamicTrading gameplay policy into `MarketSense` or `psychopatzCore`.
- Launching or driving native Project Zomboid (developer completion stops at `DT-A5` verified green; native SP/MP live test is user-owned).

---

## Vertical Phases & Acceptance Gates

### Phase `DT-A1` — Generic Core Trade UI Hooks (`psychopatzCore`)
**Repo:** `psychopatzCore` (`Contents/mods/PsychopatzCore/42.23/media/lua/client/PsychopatzCore/UI/Inventory/`)
- **`PsychopatzTradeEndpoint.lua` & `PsychopatzTradeWindow.lua`:**
  - Support optional `row.maxAcceptQty` on sell rows: clamp `applyDraft` / `+` button `maximum` to `math.min(available, maxAcceptQty)` when present (defaults to `available` when omitted).
  - Support optional `row.refused == true` and `row.refusedReason` on sell rows: keep refused rows visible at the bottom of `YOUR OFFER` (muted color, `+` / `-` disabled, `catalogCells.unitPrice = tostring(row.refusedReason or "Refused")`, `selectedQuantity = 0`) instead of silently dropping them via `if row.unitPrice > 0`.
  - Keep `psychopatzCore` 100% DT-agnostic (zero DT globals, refusal rules, or pricing policy).
- **Gate (`DT-A1`):**
  - `psychopatzCore`: `python3 tests/run_tests.py --domain inventory --domain ui_preview_map` + `--tier 0` PASS + `pz_kahlua_lint --severity ERROR` (0 errors) + `git diff --check`.
  - Commit locally on `psychopatzCore` `main`.

### Phase `DT-A2` — Self-Registering `TraderArchetypeRegistry` (`common/`) & `guaranteedStock`
**Repo:** `DynamicTrading`
- **Replace `SpecialtyRegistry.lua` + grouped `Specialties/*.lua` cleanly (zero shims):**
  - Create `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Registries/TraderArchetypeRegistry.lua` (`Register`, `Get`, `List`, `PickForSeed`, `PickForOccupation`, `DeriveBudget`, `DTCommon.TraderArchetypes`, `DTCommon.RegisterTraderArchetype`).
  - Create 11 self-registering archetype files under `Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/TraderArchetypes/`:
    `FieldMedic.lua`, `Provisioner.lua`, `ArmsDealer.lua`, `Quartermaster.lua`, `FuelMechanic.lua`, `Builder.lua`, `Outfitter.lua`, `TechSalvager.lua`, `Scavenger.lua`, `GeneralMerchant.lua`, `SurvivorBarter.lua` — each declaring `guaranteedStock` (exact `fullType` + MarketSense tag/subcategory selectors), `stockPolicy`, `buyPolicy`, `occupationHints`, `fluidReserves`, and `visual`.
  - Delete superseded `Registries/SpecialtyRegistry.lua` and `Definitions/Specialties/{Survival,Gear,Trade}Specialties.lua`; update `Registries/LoadBuiltins.lua`, all internal callers (`DTCommon_StockGenerator`, `DTCommon_TraderRegistry`, `DTCommon_TraderRestock`, `DTCommon_TraderStock`, `DTCommon_MarketPricing`, etc.), and `Definitions/README_MODDING.md`.
- **MarketSense-Indexed Budgets & Treasuries:**
  - Add `DTCommon_MarketSenseGateway.GetPriceScaleFactor()` reading MarketSense's live active policy / global price multiplier (clamped `[0.25, 25.0]`, default `1.0`).
  - Scale `TraderArchetypeRegistry.DeriveBudget` and `SettlementMarket` baseline `treasury` by `GetPriceScaleFactor()` so budgets stay proportional to live item prices across any Economy Studio preset.
- **Gate (`DT-A2`):**
  - Unit tests proving all 11 archetypes self-register, `PickForOccupation` maps Hoomans occupations (`Doctor` -> `medic`, `Mechanic` -> `mechanic_fuel`, `Veteran` -> `arms`, etc.), and budgets/treasuries scale cleanly at `0.5x`, `1.0x`, and `5.0x` MarketSense price scales.
  - `python3 tests/run_tests.py --suite all` PASS + local commit on `DynamicTrading` `main`.

### Phase `DT-A3` — Unified Weight Logistics (`DTCommon_TraderCapacity.lua`) & Curated Weight-Aware Stock (`DTCommon_StockGenerator.lua`)
**Repo:** `DynamicTrading`
- **Unified Capacity & Weight (`W1`–`W4`):**
  - Create `DTCommon_TraderCapacity.lua` defining tier `maxWeight` ranges (`survivor_junk`: `20–35`, `roaming` foot caravan: `65–120`, `resident` depot: `400–800`) and tier slot limits (`5–8`, `14–22`, `24–40`).
  - Register `getCapacity` in `DTAbstract_CommonIntegration.lua` (retiring hardcoded `500.0`).
  - Fix `DTHoomans_CaravanService_Spec.lua` (`usedWeight = store:getWeight()`, real bag `maxWeight` without `(1 + red)` inflation, settlement depot capacity for `resident` traders).
  - Add `validateTraderSellCapacity(stock, buySelections, sellSelections)` in `DTCommon_TraderService.lua` crediting weight freed by `buySelections` and returning clean `"trader_capacity_exceeded"` when overloaded.
- **Curated, Weight-Budgeted Stock & Realistic Stack Caps (`G1`–`G3`, `W3`):**
  - Upgrade `DTCommon_StockGenerator.lua` with Shelf 0 (`guaranteedStock` respecting MarketSense blacklists/pricing) → Specialty Core (50%) → Secondary (20%) → Survival Staples (15–20%) → Wealth-Gated Rares (10–15%), budgeted by both slot count and `maxWeight * fillTarget` (`50–75%`).
  - Add tag/property curation filters (exclude `Quality.Waste`, `LiquidHairDye`, `LiquidBlood`, `FoodPetFood`, `GardeningCompost`/`Fertilizer` on specialists; exclude short-lived fresh perishables like `Cake Slice` when `allowFreshPerishables == false`).
  - Enforce role-aware stack caps (`3–15` ammo/fasteners/bandages, `2–8` food/meds, `1–3` tools/clothing/electronics/misc, `1–2` weapons/rare, `1` UltraRare) clamped by remaining carrying weight.
  - Update `DTCommon_TraderRestock.lua` to top up `guaranteedStock` (`restock = true`) before rotating dynamic shelves.
  - Update `DTCommon_Config.lua` & `sandbox-options.txt` (default `StockItemsPerTrader = 18`, range `6..48`, add `TraderBuyStrictness` enum: `1 = Realistic`, `2 = Lenient`, `3 = Open`).
- **Gate (`DT-A3`):**
  - Tests proving: Field Medic always spawns with Bandages + medical staples (and skips blacklisted items cleanly), zero Hair Dye / Dog Bowls / Cake Slices on specialist roaming caravans, realistic stack caps (`<= 3` on tools/misc), `50–75%` weight utilization on `65–120` foot caravans, `validateTraderSellCapacity` barter weight credit, and `DTHoomans` `usedWeight == store:getWeight()`.
  - `python3 tests/run_tests.py --suite all` PASS + local commit.

### Phase `DT-A4` — 5-Stage Server-Authoritative Trader Appetite Pipeline (`DTCommon_TraderAppetite.lua`)
**Repo:** `DynamicTrading`
- **Appetite Engine (`DTCommon_TraderAppetite.lua`):**
  - Implement 5-stage `Appetite.Evaluate(traderRecord, store, fullType, inventoryItem, pricingContext)`:
    1. Hygiene & Condition (`isRotten`, `isTainted`, `isPoison`, `condition < 15%`, `BrokenWeapon` with salvage-archetype exception);
    2. Universal Junk & Deterministic Personal Quirks (`Smoker` buys `Smoking`, `Teetotaler` refuses `BeverageAlcohol`, `Bookworm` prefers `Literature`);
    3. Personal Overstock & Glut Cap (`holdCap`, `maxAcceptQty = holdCap - held`, refuse when at cap or `itemFlow >= 4.0`);
    4. Archetype `buyPolicy` (`prefers` / `accepts` / `refuses` / `acceptOffTrade`) + `TraderBuyStrictness` (`Realistic` / `Lenient` / `Open`);
    5. Urgent `WantedOrders` / Shortage / `SurvivorWorld.ResourceUpkeep` override (always beats Stage 4, bounded by no-arbitrage).
- **Wire Into Both Preview & Server Commit (`A1`, `A2`):**
  - `DTCommon_TraderStock.SnapshotSellRows` runs `Appetite.Evaluate` and emits `appetiteTier`, `maxAcceptQty`, `refused`, and `refusedReason` (in addition to normal quote fields).
  - `DTCommon_TraderService.prepareSellRows` enforces `Appetite.Evaluate` authoritatively on commit (rejecting refused items or quantities exceeding `maxAcceptQty` with explicit reason codes).
  - `DTCommon_TradePresentation.lua` wires `maxAcceptQty`, `refused`, `refusedReason`, and appetite pills (`[Specialty]`, `[Low Interest]`) onto `PsychopatzTradeEndpoint`.
- **Gate (`DT-A4`):**
  - Tests proving: Field Medic refuses Manure (`GardeningCompost`), Hair Dye (`LiquidHairDye`), Cigarettes (`Smoking`, unless Smoker quirk), and Rotten Food; overstocked Apples clamp `maxAcceptQty` and refuse once full; starving Arms Dealer still accepts Food via Stage 5 override; server `ExecuteTradeBasket` rejects forged client requests for refused/over-cap items; `Realistic` vs. `Lenient` vs. `Open` modes behave distinctly.
  - `python3 tests/run_tests.py --suite all` PASS + local commit.

### Phase `DT-A5` — Archetype Visuals, `DTHoomans` Generation Parity, `.convo` Buy Discovery & Full Closure
**Repo:** `DynamicTrading` (`DTCommon`, `DTAbstract`, `DTHoomans`)
- **Archetype Visuals & `DTHoomans` Parity (`A3`, `A4`):**
  - Update `DTCommon_TraderPresets.lua` so caravan merchant member specs apply `archetype.visual` clothing/visualProfile when present (falling back cleanly to default caravan outfit).
  - Fix `DTHoomans_SettlementTrader.lua` to pass `worldManaged = true`, `worldRole = "resident"`, `settlementProfileID`, and `actorOccupation` into `Service.Create` (resolving occupation-matched or settlement-weighted archetype + depot capacity + price-scaled budget + 24–40 curated stock).
  - Fix `DTHoomans_CaravanService_Finalize.lua` to pass `settlementProfileID` (and origin settlement) into `Service.Create` and apply `archetype.visual` onto spawned caravan merchants.
  - Show known trader archetype label in `DTCommon_TradePresentation.lua` title (`Trading - Cami (Field Medic)` respecting knowledge disclosure).
- **`.convo` Buy-Policy Discovery (`EN` + `TL`):**
  - Add `"What are you buying?"` choice in `DTCommon_TraderConversation.lua` backed by `ConvoBlocks/social/trader_market_rumors.convo` (`EN` & `TL`), projecting `market.archetype_label`, `market.buying_summary`, `market.refusing_summary`, and `market.quirk_hint`.
  - Add `EN`/`TL` localization keys for `TraderBuyStrictness` and appetite reasons/tags.
- **Final Closure Gate (`DT-A5`):**
  - Comprehensive domain suite `tests/domains/market_economy/archetype_logistics_appetite_test.lua` + `--rebuild-manifest` + `--suite all` + `--profile dt_standalone` + `--profile dt_expanded` + `--tier 0` PASS.
  - Cross-repo non-regression: `psychopatzCore` inventory/UI suites PASS; `MarketSense` Lua suite (`18/18 | tier0=15/15`) PASS.
  - `pz_kahlua_lint --severity ERROR` (0 errors), zero bare `table.sort`, zero inline sort closures in touched files, zero residue of retired `SpecialtyRegistry`, `git diff --check` clean.
  - Reconcile `PROGRESS.md` & `HANDOFF.md` to `READY FOR USER LIVE TEST`, commit locally, and output concise native SP/MP checklist.
