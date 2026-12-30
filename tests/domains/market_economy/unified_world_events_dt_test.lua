-- DynamicTrading unified world events integration & 90-day intertwined soak:
--   * dt.market O(1) extension projection + multi-stage escalation refresh
--   * 3rd-party addon event generic EFFECT_SPECS fallback
--   * Bi-directional micro category_shortage -> Core macro crisis with 0 echo loops
--   * Micro category_surplus -> Core 6-resource gentle replenishment (player-base exempt)
--   * Specialist caravan archetype affinity routing (CommercialRouting)
--   * Trade delivery -> RecordDelivery -> early Resolve -> relief_recovery
--   * DT detail & settlement pulse UI providers in Core.WorldEventsSync
--   * 90-day (2,160h) headless event + market + resource soak (< 1.0s)

local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function bootDTWorldEvents()
    T.addPackagePaths({ "PsychopatzCore", "DynamicTrading", "DTCommon", "DTAbstract", "DTLive" })
    _G.isServer = function() return true end
    _G.isClient = function() return false end
    T.installMemoryStorage({ mount = true })

    local items = {
        { fullType = "Base.CannedBeans", displayName = "Canned Beans", category = "Food", subcategory = "Canned", price = 30, tags = { "Food" } },
        { fullType = "Base.WaterBottleFull", displayName = "Water Bottle", category = "Beverage", subcategory = "Water", price = 25, tags = { "Beverage" } },
        { fullType = "Base.Bandage", displayName = "Bandage", category = "Medical", subcategory = "FirstAid", price = 40, tags = { "Medical" } },
        { fullType = "Base.ShotgunShells", displayName = "Shotgun Shells", category = "Weapon", subcategory = "Ammo", price = 50, tags = { "Weapon", "Ammo" } },
    }
    local byType = {}
    for i = 1, #items do byType[items[i].fullType] = items[i] end

    _G.MarketSense = {
        IsCatalogReady = function() return true end,
        GetCatalogRevision = function() return 1 end,
        GetPricingRevision = function() return 1 end,
        GetActivePolicy = function() return { global = { globalPricePercent = 100 } } end,
        GetCatalogItem = function(ft) return byType[ft] end,
        SampleItems = function() return items end,
        QueryItems = function() return items end,
    }

    local CoreScoped = require "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
    local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"
    local CoreScheduler = require "PsychopatzCore/WorldEvents/PsychopatzEventBudgetScheduler"
    local CoreBridge = require "PsychopatzCore/WorldEvents/PsychopatzEventConsequenceBridge"
    local CoreLifecycle = require "PsychopatzCore/WorldEvents/PsychopatzEventLifecycleEngine"
    local CoreTrigger = require "PsychopatzCore/WorldEvents/PsychopatzEventTriggerIndex"
    local CoreSync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

    CoreArchetypes.EnsureBuiltins()
    require "DTCommon/00_DTCommon_Init"
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")

    CoreScoped.Reset()
    CoreBridge.ResetAllCaches()
    if DTCommon.Storage and type(DTCommon.Storage.ResetForTests) == "function" then
        DTCommon.Storage.ResetForTests()
    end
    if DTCommon.Storage and type(DTCommon.Storage.Initialize) == "function" then
        DTCommon.Storage.Initialize()
    end
    DTCommon.CoreWorldEventProjection.ResetState()
    DTCommon.CoreWorldEventProjection.EnsureSubscribed()
    DTCommon.CoreWorldEventExtensions.Apply()
    DTCommon.WorldEventsUIProvider.Install()

    local function ensureSettlement(sid, name, x, y, now)
        DTCommon.SettlementDirectory.Register({
            settlementID = sid,
            name = name or sid,
            position = { x = x or 10000, y = y or 9000, z = 0 },
        })
        return DTCommon.SettlementMarket.GetOrCreate(sid, { now = now or 0 })
    end

    return {
        CoreScoped = CoreScoped,
        CoreArchetypes = CoreArchetypes,
        CoreScheduler = CoreScheduler,
        CoreBridge = CoreBridge,
        CoreLifecycle = CoreLifecycle,
        CoreTrigger = CoreTrigger,
        CoreSync = CoreSync,
        SurvivorWorld = SurvivorWorld,
        ensureSettlement = ensureSettlement,
    }
end

T.suite("market_economy.unified_world_events_dt", function()
    T.test("dt.market extension projects O(1) modifiers, refreshes on stage escalation, and falls back for 3rd-party addons", function()
        local M = bootDTWorldEvents()

    local ev = M.CoreLifecycle.Start("food_crisis", {
            scope = "settlement", scopeID = "st_proj_1", scopeLabel = "Muldraugh",
        }, { nowHours = 10, frequencyLevel = 3 })
        T.truthy(ev ~= nil, "food_crisis started")

        local active1 = DTCommon.MarketEvents.ListActive("st_proj_1", nil, { now = 12 })
        T.truthy(#active1 >= 1, "food_crisis projected into DTCommon.MarketEvents")
        local stage1Price = 1.0
        for i = 1, #(active1[1].modifiers or {}) do
            if active1[1].modifiers[i].marketTag == "Food" then
                stage1Price = active1[1].modifiers[i].priceMultiplier
            end
        end
        T.truthy(stage1Price >= 1.35, "stage 1 applies dt.market Food priceMultiplier")

        -- Escalate to Stage 2 (Famine) -> dt.market consumer refreshes projected modifiers
        M.CoreLifecycle.TickLifecycle(47)
        local active2 = DTCommon.MarketEvents.ListActive("st_proj_1", nil, { now = 48 })
        local stage2Price = 1.0
        for i = 1, #(active2[1].modifiers or {}) do
            if active2[1].modifiers[i].marketTag == "Food" then
                stage2Price = active2[1].modifiers[i].priceMultiplier
            end
        end
        T.truthy(stage2Price > stage1Price, "stage 2 escalation intensifies projected DT Food price")

        -- 3rd-party addon event with NO dt.market extension projects via generic EFFECT_SPECS
        local okAddon = M.CoreArchetypes.Register("addon_flu_test", {
            sourceMod = "ThirdPartyAddon",
            label = "Flu Season",
            category = "resource",
            allowedScopes = { "settlement" },
            durationHours = 24,
            effects = { medicalDemand = 0.85 },
        })
        T.truthy(okAddon, "3rd-party addon event registered")
        local addonEv = M.CoreLifecycle.Start("addon_flu_test", {
            scope = "settlement", scopeID = "st_proj_2", scopeLabel = "Rosewood",
        }, { nowHours = 50, frequencyLevel = 3 })
        T.truthy(addonEv ~= nil, "3rd-party addon event started")
        local addonMods = DTCommon.CoreWorldEventProjection.Internal.buildModifiers(addonEv)
        local sawMedical = false
        for i = 1, #addonMods do
            if addonMods[i].marketTag == "Medical" and addonMods[i].priceMultiplier > 1.1 then
                sawMedical = true
            end
        end
        T.truthy(sawMedical, "generic EFFECT_SPECS fallback projects Medical pressure for 3rd-party addon")

        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("micro category_shortage escalates into Core food_crisis with zero echo loops and UI providers render cleanly", function()
        local M = bootDTWorldEvents()
        local sid = "st_micro_macro"
        local world = M.SurvivorWorld.ActivateRuntime({ worldSeed = 12345 })
        world:UpsertFaction({ id = "fac_dt_test", name = "West Point Traders", archetypeID = "settler" })
        local comm = {
            id = sid, factionID = "fac_dt_test", name = "West Point Market", population = 6,
            home = { x = 11800, y = 6900, z = 0, radius = 14 },
            resources = { food = 16, water = 30, medical = 12, ammo = 14, materials = 16, weapons = 8 },
        }
        T.truthy(world:UpsertCommunity(comm) ~= nil, "community registered in SurvivorWorld")

        M.ensureSettlement(sid, comm.name, comm.home.x, comm.home.y, 100)
        DTCommon.SettlementMarket.ApplyDelta(sid, {
            categories = { Food = { supplyDelta = -0.40, demandDelta = 0.40 } },
        }, { now = 100 })

        local eval1 = DTCommon.MarketEventProducer.EvaluateSettlement(sid, { now = 100 })
        T.truthy(eval1 and #eval1.created >= 1, "micro category_shortage created")

        local macroActive = M.CoreScoped.QueryActive({ settlementID = sid, includeGlobal = false }, 100)
        local sawFoodCrisis = false
        for i = 1, #macroActive do
            if macroActive[i].eventType == "food_crisis" then sawFoodCrisis = true end
        end
        T.truthy(sawFoodCrisis, "micro category_shortage escalated into Core food_crisis")

        -- Re-evaluating settlement market causes ZERO echo loops or duplicate macro events
        local countBefore = #M.CoreScoped.QueryActive({ settlementID = sid, includeGlobal = false }, 101)
        DTCommon.MarketEventProducer.EvaluateSettlement(sid, { now = 101 })
        local countAfter = #M.CoreScoped.QueryActive({ settlementID = sid, includeGlobal = false }, 101)
        T.equal(countAfter, countBefore, "zero infinite feedback loop on re-evaluation")

        -- Unified GUI snapshot includes dt.market detail section and settlement pulse lines
        local snap = M.CoreSync.BuildSnapshot({ nowHours = 101, bypassCache = true })
        T.truthy(snap.activeCount >= 1, "active macro event in Unified GUI snapshot")
        local foundDTDetail = false
        for i = 1, #(snap.active[1].sections or {}) do
            if snap.active[1].sections[i].providerID == "dt.market" then foundDTDetail = true end
        end
        T.truthy(foundDTDetail, "dt.market detail section rendered in Unified GUI")

        local foundDTPulse = false
        for i = 1, #(snap.settlements or {}) do
            if snap.settlements[i].id == sid and #(snap.settlements[i].pulseLines or {}) > 0 then
                foundDTPulse = true
            end
        end
        T.truthy(foundDTPulse, "dt.market settlement pulse lines rendered in WORLD PULSE tab")

        -- Player trade delivery resolves food_crisis into relief_recovery
        M.CoreTrigger.RecordDelivery(sid, "food", 25, { kind = "player_trade" }, { nowHours = 105, entity = comm })
        local afterDelivery = M.CoreScoped.QueryActive({ settlementID = sid, includeGlobal = false }, 105)
        T.equal(#afterDelivery, 1, "1 follow-up event active after delivery")
        T.equal(afterDelivery[1].eventType, "relief_recovery", "trade delivery resolved food_crisis into relief_recovery")

        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("specialist caravans gain routing affinity toward matching active world events", function()
        local M = bootDTWorldEvents()
        M.ensureSettlement("st_route_med", "Clinic Town", 10200, 9600, 20)
        M.ensureSettlement("st_route_calm", "Calm Town", 10200, 9600, 20)

        M.CoreLifecycle.Start("medical_outbreak", {
            scope = "settlement", scopeID = "st_route_med", scopeLabel = "Clinic Town",
        }, { nowHours = 20, frequencyLevel = 3 })

        local doctorRecord = { id = "tr_doc_1", sp = "doctor" }
        local scoreMed = DTCommon.CommercialRouting.ScoreDestination(
            doctorRecord.id, doctorRecord, { communityID = "st_route_med" }, { now = 22 }
        )
        local scoreCalm = DTCommon.CommercialRouting.ScoreDestination(
            doctorRecord.id, doctorRecord, { communityID = "st_route_calm" }, { now = 22 }
        )
        T.truthy(scoreMed > scoreCalm, "doctor caravan strongly prefers medical_outbreak settlement")

        -- Zero-boilerplate template event (ammo_crisis, NO dt.market extension) still draws gunsmith caravans
        M.ensureSettlement("st_route_ammo", "Armory Town", 10200, 9600, 20)
        M.CoreLifecycle.Start("ammo_crisis", {
            scope = "settlement", scopeID = "st_route_ammo", scopeLabel = "Armory Town",
        }, { nowHours = 22, frequencyLevel = 3 })
        local gunsmith = { id = "tr_gun_1", sp = "gunsmith" }
        local scoreAmmo = DTCommon.CommercialRouting.ScoreDestination(
            gunsmith.id, gunsmith, { communityID = "st_route_ammo" }, { now = 24 }
        )
        local scoreCalmGun = DTCommon.CommercialRouting.ScoreDestination(
            gunsmith.id, gunsmith, { communityID = "st_route_calm" }, { now = 24 }
        )
        T.truthy(scoreAmmo > scoreCalmGun, "gunsmith caravan prefers ammo_crisis via zero-boilerplate inference")

        -- WORLD PULSE surfaces live Arbitrage Hint between Food surplus and Food shortage settlements
        local world = M.SurvivorWorld.ActivateRuntime({ worldSeed = 7070 })
        world:UpsertFaction({ id = "fac_arb", name = "Arb Faction", archetypeID = "settler" })
        local farmTown = { id = "st_arb_surplus", factionID = "fac_arb", name = "Farm Valley", population = 6, home = { x = 10000, y = 9000, z = 0 } }
        local hungryTown = { id = "st_arb_shortage", factionID = "fac_arb", name = "Muldraugh Hub", population = 6, home = { x = 10600, y = 9800, z = 0 } }
        world:UpsertCommunity(farmTown)
        world:UpsertCommunity(hungryTown)
        M.ensureSettlement(farmTown.id, farmTown.name, 10000, 9000, 30)
        M.ensureSettlement(hungryTown.id, hungryTown.name, 10600, 9800, 30)
        DTCommon.SettlementMarket.ApplyDelta(farmTown.id, { categories = { Food = { supplyDelta = 0.30, demandDelta = -0.20 } } }, { now = 30 })
        DTCommon.SettlementMarket.ApplyDelta(hungryTown.id, { categories = { Food = { supplyDelta = -0.25, demandDelta = 0.25 } } }, { now = 30 })
        local pulseSnap = M.CoreSync.BuildSnapshot({ nowHours = 30, bypassCache = true })
        local foundArb = false
        for i = 1, #(pulseSnap.settlements or {}) do
            if pulseSnap.settlements[i].id == farmTown.id then
                for _, line in ipairs(pulseSnap.settlements[i].pulseLines or {}) do
                    if string.find(line, "Arbitrage: Buy Food here -> Muldraugh Hub", 1, true) then
                        foundArb = true
                    end
                end
            end
        end
        T.truthy(foundArb, "WORLD PULSE tab surfaces live cross-settlement Arbitrage hint")

        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
    end)

    T.test("90-day (2,160h) headless intertwined world-event & economy soak runs < 1s with zero loops and player-base immunity", function()
        local M = bootDTWorldEvents()
        local Upkeep = M.SurvivorWorld.ResourceUpkeep
        local Wealth = M.SurvivorWorld.EntityWealth
        local world = M.SurvivorWorld.ActivateRuntime({ worldSeed = 9090 })
        world:UpsertFaction({ id = "fac_soak", name = "Knox Settlements", archetypeID = "settler" })
        Wealth.ClearCache()

        local settlements = {
            {
                id = "soak_muldraugh", factionID = "fac_soak", name = "Muldraugh", population = 8,
                home = { x = 10600, y = 9800, z = 0, radius = 14 },
                resources = { food = 48, water = 48, medical = 18, ammo = 22, materials = 24, weapons = 12 },
                fortificationLevel = 0.35, lastUpkeepAt = 0,
            },
            {
                id = "soak_riverside", factionID = "fac_soak", name = "Riverside", population = 6,
                home = { x = 6400, y = 5300, z = 0, radius = 14 },
                resources = { food = 30, water = 26, medical = 14, ammo = 18, materials = 18, weapons = 10 },
                fortificationLevel = 0.15, lastUpkeepAt = 0,
            },
            {
                id = "soak_westpoint", factionID = "fac_soak", name = "West Point", population = 10,
                home = { x = 11900, y = 6900, z = 0, radius = 14 },
                resources = { food = 80, water = 80, medical = 36, ammo = 40, materials = 45, weapons = 24 },
                fortificationLevel = 0.55, lastUpkeepAt = 0,
            },
        }
        local playerBase = {
            id = "soak_player_base", factionID = "fac_soak", name = "Player Base", owner = "player", isPlayerBase = true, population = 4,
            home = { x = 8000, y = 8000, z = 0, radius = 14 },
            resources = { food = 20, water = 20, medical = 10, ammo = 10, materials = 10, weapons = 6 },
            fortificationLevel = 0.10, lastUpkeepAt = 0,
        }
        for i = 1, #settlements do
            world:UpsertCommunity(settlements[i])
            M.ensureSettlement(settlements[i].id, settlements[i].name, settlements[i].home.x, settlements[i].home.y, 0)
            Wealth.EvaluateSnapshot("community", settlements[i], { isCommunity = true, notify = false })
        end
        world:UpsertCommunity(playerBase)

        local tStart = os.clock()
        local maxGlobalObserved = 0
        local maxScopeObserved = 0
        local playerNegativeEvents = 0
        local seasons = { "Spring", "Summer", "Autumn", "Winter" }

        for hour = 6, 2160, 6 do
            local season = seasons[(math.floor((hour / 24) / 30) % 4) + 1]
            local isDaily = (hour % 24) == 0
            local isVisit = (hour % 48) == 0
            M.CoreLifecycle.TickLifecycle(hour)

            local scopes = isDaily and {} or nil
            for i = 1, #settlements do
                local c = settlements[i]
                local agg = M.CoreScoped.AggregateEffects({ settlementID = c.id }, hour)
                Upkeep.TickCommunity(c, hour, { effects = agg.effects })
                if isVisit then
                    DTCommon.SettlementMarket.Recover(c.id, nil, { now = hour })
                    Upkeep.Replenish(c, "food", 14, true)
                    Upkeep.Replenish(c, "water", 14, true)
                    Upkeep.Replenish(c, "medical", 4, true)
                    M.CoreTrigger.RecordDelivery(c.id, "food", 14, { kind = "caravan" }, { nowHours = hour, entity = c })
                    M.CoreTrigger.RecordDelivery(c.id, "water", 14, { kind = "caravan" }, { nowHours = hour, entity = c })
                end
                local wSnap = Wealth.EvaluateSnapshot("community", c, { isCommunity = true, notify = true })
                if isDaily then
                    DTCommon.MarketEventProducer.EvaluateSettlement(c.id, { now = hour })
                    scopes[#scopes + 1] = {
                        scope = "settlement", scopeID = c.id, entity = c, scopeLabel = c.name,
                        x = c.home.x, y = c.home.y,
                        evalCtx = {
                            scope = "settlement", entity = c, season = season,
                            nowHours = hour, wealthBand = wSnap.band,
                            pressureTags = wSnap.pressureTags,
                        },
                    }
                end
            end

            if isDaily then
                scopes[#scopes + 1] = {
                    scope = "settlement", scopeID = playerBase.id, entity = playerBase, scopeLabel = playerBase.name,
                    evalCtx = { scope = "settlement", entity = playerBase, season = season, nowHours = hour, wealthBand = "modest" },
                }
                M.CoreScheduler.TickStoryteller(scopes, hour, { worldSeed = "soak90", frequencyLevel = 3, budget = 2 })
                local allActive = M.CoreScoped.QueryActive({}, hour)
                if #allActive > maxGlobalObserved then maxGlobalObserved = #allActive end
                local countsByScope = {}
                for i = 1, #allActive do
                    local aev = allActive[i]
                    if aev.scope == "settlement" and aev.scopeID then
                        local nextC = (countsByScope[aev.scopeID] or 0) + 1
                        countsByScope[aev.scopeID] = nextC
                        if nextC > maxScopeObserved then maxScopeObserved = nextC end
                        if aev.scopeID == playerBase.id then
                            local def = M.CoreArchetypes.Get(aev.eventType)
                            if def and def.allowPlayerBase ~= true then
                                playerNegativeEvents = playerNegativeEvents + 1
                            end
                        end
                    end
                end
            end
        end

        local elapsed = os.clock() - tStart
        local diag = M.CoreLifecycle.GetDiagnostics()
        T.truthy(elapsed < 1.0, string.format("90-day soak completed in %.3fs (< 1.0s)", elapsed))
        T.truthy(diag.started >= 5 and diag.started <= 120, "healthy bounded event volume: " .. tostring(diag.started))
        T.truthy((diag.resolved + diag.expired) >= 4, "events resolve and expire over 90 days")
        T.truthy(maxGlobalObserved <= M.CoreScheduler.FREQUENCY_PROFILES[3].maxGlobal, "never exceeded Standard global cap")
        T.truthy(maxScopeObserved <= M.CoreScheduler.FREQUENCY_PROFILES[3].maxPerSettlement + 1, "per-settlement cap respected")
        T.equal(playerNegativeEvents, 0, "player-owned base strictly exempt from negative events over 90 days")
        T.equal(playerBase.resources.food, 20, "player-owned base resources untouched by negative shocks")

        -- Verify WorldEventFrequency = 1 (Off) starts 0 storyteller events
        M.CoreScoped.Reset()
        M.CoreBridge.ResetAllCaches()
        local offStarted = M.CoreScheduler.TickStoryteller({
            { scope = "settlement", scopeID = "soak_muldraugh", entity = settlements[1], evalCtx = { scope = "settlement", entity = settlements[1], season = "Summer", nowHours = 3000 } },
        }, 3000, { worldSeed = "soakOff", frequencyLevel = 1 })
        T.equal(offStarted, 0, "WorldEventFrequency=Off starts 0 events")
    end)
end)

T.finish()
