# Live Codebase Audit — Dynamic Economy Overhaul

Verified against live repositories on `main`:
- `DynamicTrading` @ `de9364822d49d5a845d0e7f296582916efa51ddc`
- `MarketSense` @ `afaad88d5e1439bd560fa7fe6f6fad90a5e13756`
- `psychopatzCore` @ `378909bc5967d8ab417e19f48a3357215e3620bc`

---

## 1. Item & Stock Generation Defects
| # | File & Location | Verified Current Behavior | Economic / Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **A1** | `MarketSense/.../MS_ItemsRegistry_Query.lua:192–243`<br>`DTCommon_TraderStock.lua:348`<br>`DTCommon_SettlementExchangeCandidates.lua:158` | `QueryItems` sorts every category alphabetically and returns slice `offset+1 .. offset+limit`. `DTCommon_TraderStock` asks for `limit = 32`; `SettlementExchangeCandidates` asks for `limit = 8`. | **Alphabetical First-32 Trap:** Every trader only shuffles from the first 32 alphabetical items (`Base.A*`–`Base.B*`) per category. ~95% of vanilla and modded items are unreachable. |
| **A2** | `DTCommon_MarketSenseGateway.lua:231–246` | `GetStockSeedCandidates` queries `{ moddedOnly = true, limit = 8 }` only as a fallback when specialty slots fail to fill. | Third-party Workshop items rarely appear; when they do, only the first 8 alphabetical modded items across the entire load order are ever considered. |
| **A3** | `DTCommon_TraderStock.lua:323` | `tryAdd` reads `detailsQuote.basePrice or detailsQuote.price`, while `Stock.Price()` returns `intrinsicPrice`. | `specialty.maxBasePrice` is a silent no-op. |
| **A4** | `DTCommon_TraderSpecialties.lua:120–186`<br>`DTCommon_MarketProfiles.lua:15–45` | Specialties only use 5 of MarketSense's 13 root categories (`Food`, `Medical`, `Tool`, `Weapon`, `Resource`) plus a non-existent `"Junk"` category. `MarketProfiles` only seeds 4–5 categories. | 8 root categories (`Beverage`, `Liquid`, `Clothing`, `Container`, `Electronics`, `Literature`, `Building`, `Misc`) are systematically under-represented and frozen at `0.5 / 0.5`. |
| **A5** | `DTCommon_TraderStock.lua:340–375` | Never queries `MarketSense.GetStockRange(fullType)`; uses uniform `quantityRange` per specialty regardless of item rarity or bundle scale. | Rare weapons and common consumables roll flat arbitrary counts. |

---

## 2. Lifecycle, Restock & Budget Pool Defects
| # | File & Location | Verified Current Behavior | Economic / Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **B1** | `DTCommon_CoreActorPolicy.lua:657–696` | `Policy.Restock` iterates a static `policy.restock.items` array, which is `{}` for dynamically generated traders, returning `"restock_empty"`. | Trader stock never organically rotates, clears stale player-dumped loot, or adapts to new events/seasons. |
| **B2** | `DTCommon_TraderSpecialties.lua:99–118`<br>`DTCommon_TraderService.lua:1095` | Trader budget (`record.b`) is rolled once at spawn (`$600–$2,400`) with no settlement treasury backing or periodic replenishment. | Selling loot drains traders to `$0` permanently unless the player buys from them. |
| **B3** | `DTCommon_SettlementMarket.lua:303` | `Registry.Recover` uses linear `math.min(1, hours * rate)` with `RECOVERY_RATE_PER_HOUR = 0.1`. | Any market shock snaps completely back to baseline in 10 hours regardless of severity, and recovery rate is tick-cadence sensitive when clamped. |

---

## 3. Price Regulation, Player Feedback & Liquid Defects
| # | File & Location | Verified Current Behavior | Economic / Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **C1** | `DTCommon_TraderService.lua:920–1155` | `ExecuteTradeBasket` updates `record.b` and caravan upkeep, but never pushes trade deltas into `SettlementMarket` or an item flow ledger. | Player trades have zero effect on settlement supply/demand or item prices. |
| **C2** | `DTCommon_TraderStock.lua:149–205` | Flat `0.5` sell margin regardless of specialty; `MARKET_PRESSURE_SCALE = 0.25` (`±25%` max); zero marginal batch slippage. | No incentive to sell to specialists, too narrow a regional spread for profitable logistics/arbitrage, and dumping 100 units in one basket pays peak unit price on every unit. |
| **C3** | `DTCommon_TraderStock.lua:457`<br>`DTCommon_TraderService.lua:497` | Trader-held stock is quoted with `inventoryItem = nil` even for degraded/partially-filled items sold by players. | Players sell worn/half-empty items at instance value (`$40`) and traders list those exact items for sale at brand-new catalog value (`$300`). |
| **C4** | `DTCommon_CoreWorldEventProjection.lua:225–232`<br>`DTCommon_MarketPricing.lua:372` | Power/Water shutoff projections emit `marketTag = "Fuel"` and `"Water"`, while `MarketPricing.GetItemContext` only checks exact root category equality (`modifier.marketTag == fact.category`). MarketSense root categories are `Liquid` and `Beverage`. | Power and water shutoff market modifiers currently match **zero** items. No fluid purity rejection or bulk liquid transfer primitive exists. |

---

## 4. Event Builder, ModStorage & Sync Pipeline Defects
| # | File & Location | Verified Current Behavior | Impact |
| :--- | :--- | :--- | :--- |
| **D1** | `DTCommon_MarketEventProducer.lua:66, 223`<br>`DTCommon_MarketEventDefinitions.lua:9–45` | `eventID(settlementID)` hashes only `settlementID` (1 native event max per settlement); producer only inspects `market.categories.Food` for 2 static definitions (`food_shortage`, `agricultural_surplus`). | Impossible to run concurrent multi-category or parameterized item events (e.g., `item_glut:Base.Cabbage` alongside `cat_shortage:Medical`). |
| **D2** | `DTCommon_MarketCodec.lua:89` | `writeEvents` uses generic `writeValue(data.events)` instead of typed interned PZS1 fields; `MarketSchema` v1 has no `treasury` or sparse `itemFlows`. | Bloated event serialization and missing schema fields for treasuries and per-item flow tracking. |
| **D3** | `DTCommon_Storage.lua:119–134` | `Storage.lua` does not clear in-memory `traderData` / `marketData` / `eventData` on unmount / `OnMainMenuEnter`. | SP save switching can retain stale in-memory market/trader tables if a shard is missing. |
| **D4** | `DTCommon_StorageSync.lua:101–125` | `BuildProjection` caches `"traders"` by revision but rebuilds raw `"markets"` and `"events"` payloads every flush and sends full internal tables. | Unnecessary MP packet overhead once player trades mutate settlement markets. |
| **D5** | `DTCommon_MarketCodec.lua:19`, `DTCommon_TraderCodec.lua:60`, `DTCommon_TraderStock.lua:361,408`, `DTCommon_SettlementExchangeCandidates.lua:130`, `DTCommon_TraderWorld.lua:186,214` | Inline closure `table.sort(...)` calls remain across stock/codec/world paths; `DTCommon_ConvoDSLAdapter.lua` injects zero market-event context into `.convo` stories. | Violates Kahlua2 static-comparator hygiene (`PsychopatzCore.Util.sort`) and leaves traders unable to mention live crashes/shortages naturally. |
