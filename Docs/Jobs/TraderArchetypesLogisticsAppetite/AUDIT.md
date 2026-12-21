# Live Codebase & Playtest Audit — Trader Archetypes, Logistics & Appetite

Verified against live repositories on `main` (and live Build 42.23.0 playtest screenshot `Trading - Cami`, `trader:world:3`):
- `DynamicTrading` @ `fc588ce1`
- `psychopatzCore` @ `59a167f3`
- `MarketSense` @ `026739c`

---

## 1. Stock Curation, Stack Scale & Budget Defects
| # | File & Location | Verified Current Behavior | Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **G1** | `DTCommon_Config.lua:13`, `DTCommon_StockGenerator.lua:21,54` | Default `StockItemsPerTrader = 10` (save rolled `8`, cap `24`) with zero tier scaling between scrap barterers, roaming caravans, and stationary settlement trading posts. | Traders feel sparse (`8` items total) and settlement depots look identical to lone foot drifters. |
| **G2** | `DTCommon_StockGenerator.lua:102–131`, `MarketSense/MS_Config.lua:115` | `ComputeQuantity` blindly scales `MarketSense.GetStockRange` (which uses raw weight buckets `<= 0.05 -> 50`, `<= 0.20 -> 25`, `<= 0.50 -> 15`). | Lightweight novelty/perishable items spawn in absurd stacks (`16` Bottles of Hair Dye, `15` Cake Slices, `13` Dried Tobacco, `7` Dog Water Dishes). |
| **G3** | `DTCommon_StockGenerator.lua:250–380` | Wildcard & final-fill shelves sample uniformly across all 13 categories with zero curation filters and zero guaranteed archetype staples. | A Field Medic sells Dog Bowls, Hair Dye, and Cake Slices, and is not guaranteed to carry Bandages or Disinfectant. |
| **G4** | `SpecialtyRegistry.lua:119–144`, `DTCommon_MarketSchema.lua:182` | Trader `targetBudget` rolls static `$600–$2,400` and settlement `treasury` rolls static `$4,000–$8,000` regardless of MarketSense's live price multiplier / Economy Studio preset. | In high-price presets (`$1,358` Box of Nails, `$1,319` Bandage), a `$1,700` trader cannot even buy 2 items from the player. |

---

## 2. Weight & Capacity System Defects (`W1`–`W5`)
| # | File & Location | Verified Current Behavior | Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **W1** | `DTCommon_Storage.lua:64–65`, `DTCommon_TraderStock.lua:488`, `DTAbstract_CommonIntegration.lua` | `DTAbstract` registers no `getCapacity` adapter; virtual inventories default to hardcoded `maxWeight = 500.0`. | Every bodyless foot trader shows `Capacity: 20.6 / 500.0` (cargo-truck capacity, 4% filled). |
| **W2** | `DTHoomans_CaravanService_Spec.lua:139–164`, `DTCommon_TraderService.lua:198–205` | `Caravan.GetCapacity` sums NPCs' **personal** `state.usedWeight` (clothes/weapons) and returns it as merchant `usedWeight` instead of `store:getWeight()`, and inflates bag volume by `bagCapacity * (1 + red)`. | UI displays guard gear weight while `VirtualInventory:add` enforces virtual stock weight; mismatched capacity math. |
| **W3** | `DTCommon_TraderStock.lua:486–498`, `DTCommon_StockGenerator.lua` | Stock generation ignores `maxWeight` and item weights when selecting items and rolling quantities. | Traders either barely fill capacity (4%) or silently drop heavy items on `store:add()`. |
| **W4** | `DTCommon_TraderService.lua:1045–1068` | `ExecuteTradeBasket` validates player `validateBuyCapacity`, but has **no `validateTraderSellCapacity`** pre-check and does not credit weight freed by `buySelections` during barter swaps. | Selling heavy loot to a near-full trader fails mid-transfer with generic `"transfer_failed"` rollback instead of clean `"trader_capacity_exceeded"`, and breaks balanced barter swaps. |
| **W5** | `PsychopatzTradeWindow.lua`, `DTCommon_TradePresentation.lua` | No tier distinction (scrap vs. foot caravan vs. settlement post) and no specialty identity shown in the Trade Window title (`Trading - Cami` hides her role). | Capacity feels decorative and players cannot tell what specialty a trader has at a glance. |

---

## 3. Trader Appetite (Wants & Refusals) & Archetype Wiring Defects
| # | File & Location | Verified Current Behavior | Gameplay Impact |
| :--- | :--- | :--- | :--- |
| **A1** | `DTCommon_TraderStock.lua:585–640`, `DTCommon_TraderService.lua:420–490` | `SnapshotSellRows` and `prepareSellRows` accept **every** non-currency item with `price >= 1`. | Every trader acts as a magic dumpster buying manure/compost, cigarettes, hair dye, rotting fruit, broken weapons, and unlimited apples even when already overstocked. |
| **A2** | `PsychopatzTradeWindow.lua:159` | `if row.unitPrice > 0 then pricedRows[#pricedRows + 1] = row end` silently hides any `$0` / refused item and has no `maxAcceptQty` clamp on `+` controls. | Refused items would vanish invisibly (looking like a bug), and players could queue more units than an overstocked trader is willing to accept. |
| **A3** | `DTCommon_TraderPresets.lua`, `SpecialtyRegistry.lua` | Specialties (`common/.../Definitions/Specialties/{Survival,Gear,Trade}Specialties.lua`) are disconnected from `DTCommon_TraderPresets.lua` (`archetypeID = "General"`, single cowboy-hat outfit for all caravans). | Arms Dealers, Field Medics, and Fuel Mechanics all share one visual preset and cannot declare custom visuals or guaranteed stock in one self-registering file. |
| **A4** | `DTHoomans_SettlementTrader.lua:319`, `DTHoomans_CaravanService_Finalize.lua:145` | `DTHoomans_SettlementTrader` calls `Service.Create` without `worldManaged = true`, `specialty`, `settlementProfileID`, or actor occupation; `CaravanService_Finalize` omits `settlementProfileID`. | Every `DTHoomans` resident settlement trader spawns with `specialty = nil`, `$500` budget, flat `50%` buyback, and unseeded stock; Hoomans caravans lose settlement-profile bias. |
