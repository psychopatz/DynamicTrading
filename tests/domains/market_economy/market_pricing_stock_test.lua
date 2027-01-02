-- Consolidated DynamicTrading domain test suite: market_economy/market_pricing_stock (13 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.market_pricing_stock", function()
    T.test("core_vanilla_world_event_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepo = os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore"
        package.path = coreRepo .. "/Contents/mods/PsychopatzCore/" .. T.runtime("DTCommon") .. "/media/lua/shared/?.lua;"
            .. coreRepo .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] = function() return {} end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] = function() return {} end

        local mockHours = 120
        local modData = {}
        local hooks = {
            OnGameStart = {},
            OnInitGlobalModData = {},
            OnSave = {},
            OnElectricityChanged = {},
            EveryHours = {},
            EveryTenMinutes = {},
            OnAmbientSound = {},
            OnWorldSound = {},
            OnThunderEvent = {},
            OnNewFire = {},
            LoadChunk = {},
            OnSpawnVehicleEnd = {},
            OnSeeNewRoom = {},
        }

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeDaysSinceBegin = function() return mockHours / 24 end,
                getWorldAgeHours = function() return mockHours end,
            }
        end
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            get = function(key) return modData[key] end,
            transmit = function() return true end,
        }
        Events = {}
        for k, v in pairs(hooks) do
            Events[k] = {
                Add = function(fn) v[#v + 1] = fn end,
            }
        end

        -- Explicitly prove standalone Core + DynamicTrading integration WITHOUT ProjectHoomans (PNC = nil).
        PNC = nil
        DTLive = nil
        DTCommon = {}
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local Core = require "PsychopatzCore/00_PsychopatzCore_Init"
        local ScopedEvents = Core.ScopedWorldEvents
        local Observer = Core.VanillaEventObserver
        local PZAdapter = Core.WorldEventAdapter
        local DiscoveryAdapter = Core.VanillaDiscoveryAdapter
        local Location = Core.WorldEventLocation
        local CoreWKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        ScopedEvents.Reset({ nowHours = mockHours })
        Observer.Reset()
        DiscoveryAdapter.Reset()
        CoreWKG.Reset({ maxFacts = 64, maxRefs = 8, now = mockHours })

        -- Load standalone DTCommon pipeline via DTCommon modules (zero DTLive loaded).
        local dtRecords = {}

        T.load("DTCommon", "shared", "DTCommon/DTCommon_Constants.lua")
        DTCommon.MarketSchema = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        T.addPackagePaths()
        for _, m in ipairs({
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Definitions/MarketProfiles/CoreProfiles",
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
        }) do
            package.loaded[m] = nil
        end
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        DTCommon.Storage = T.load("DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        local settlements = {
            comm_rosewood = {
                settlementID = "comm_rosewood",
                regionID = "region_south",
                name = "Rosewood Haven",
                status = "active",
            },
            comm_muldraugh = {
                settlementID = "comm_muldraugh",
                regionID = "region_central",
                name = "Muldraugh Outpost",
                status = "active",
            },
        }
        local listCalls = 0
        DTCommon.SettlementDirectory = {
            Get = function(id) return settlements[id] end,
            List = function()
                listCalls = listCalls + 1
                return { settlements.comm_rosewood, settlements.comm_muldraugh }
            end,
        }
        DTCommon.CoreActorPolicy = T.load("DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketEvents = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEventPresentation = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")
        DTCommon.SettlementMarket = T.load("DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEventProducer = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketEventProducer.lua")
        DTCommon.TraderService = {
            GetRecord = function(id) return dtRecords[id] end,
        }
        DTCommon.CoreWorldEventProjection = T.load("DTCommon", "shared", "DTCommon/DTCommon_CoreWorldEventProjection.lua")
        DTCommon.WorldKnowledge = T.load("DTCommon", "shared", "DTCommon/DTCommon_WorldKnowledge.lua")

        DTCommon.SettlementMarket.GetOrCreate("comm_rosewood", "default")
        DTCommon.SettlementMarket.GetOrCreate("comm_muldraugh", "default")

        DTCommon.MarketSenseGateway = {
            Get = function(fullType)
                if fullType == "Base.CannedBeans" then return { fullType = fullType, category = "Food" } end
                if fullType == "Base.PetrolCan" then return { fullType = fullType, category = "Liquid", subcategory = "Fuel" } end
                if fullType == "Base.Bandage" then return { fullType = fullType, category = "Medical" } end
                if fullType == "Base.Shotgun" then return { fullType = fullType, category = "Weapon" } end
                return nil
            end,
        }
        MarketSense = {
            GetPriceDetails = function() return { price = 100 } end,
            GetPriceDetailsForInstance = function() return { price = 100 } end,
        }
        local Pricing = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        local Stock = T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")

        local rosewoodTrader = {
            id = "trader_rosewood",
            g = "faction_traders",
            ca = DTCommon.CoreActorPolicy.New({
                actorID = "actor:dt:rosewood",
                currentSettlementID = "comm_rosewood",
            }),
        }
        local muldraughTrader = {
            id = "trader_muldraugh",
            g = "faction_traders",
            ca = DTCommon.CoreActorPolicy.New({
                actorID = "actor:dt:muldraugh",
                currentSettlementID = "comm_muldraugh",
            }),
        }
        dtRecords[rosewoodTrader.id] = rosewoodTrader
        dtRecords[muldraughTrader.id] = muldraughTrader

        Location.ClearProviders()
        Location.RegisterProvider("dt_settlements", function(x, y)
            if x >= 8000 and x <= 8300 and y >= 11400 and y <= 11700 then
                return {
                    settlementID = "comm_rosewood",
                    regionID = "region_south",
                    localAreaID = "area_rosewood_main",
                    label = "Rosewood Haven",
                    kind = "settlement",
                }
            elseif x >= 10500 and x <= 10800 and y >= 9900 and y <= 10200 then
                return {
                    settlementID = "comm_muldraugh",
                    regionID = "region_central",
                    localAreaID = "area_muldraugh_main",
                    label = "Muldraugh Outpost",
                    kind = "settlement",
                }
            end
            return nil
        end, 10)

        local baseFuelQuote = Stock.Quote("Base.PetrolCan", DTCommon.OP_BUY, nil, Pricing.BuildContext(rosewoodTrader, nil, { now = mockHours })).unitPrice
        local baseMedQuote = Stock.Quote("Base.Bandage", DTCommon.OP_BUY, nil, Pricing.BuildContext(rosewoodTrader, nil, { now = mockHours })).unitPrice

        -- 1. Global utility cutoffs (electricity + water) project directly without ProjectHoomans.
        PZAdapter.ObserveUtilities(mockHours, { powerOn = true, waterOn = true })
        mockHours = mockHours + 2
        PZAdapter.ObserveUtilities(mockHours, { powerOn = false, waterOn = false })

        local elecEvent = DTCommon.MarketEvents.Get("core-world-event:core:utility:electricity_cutoff")
        local waterEvent = DTCommon.MarketEvents.Get("core-world-event:core:utility:water_cutoff")
        T.truthy(elecEvent, "global electricity cutoff projects into DTCommon.MarketEvents")
        T.truthy(waterEvent, "global water cutoff projects into DTCommon.MarketEvents")
        T.equal(elecEvent.scope.kind, "global", "electricity cutoff keeps global market scope")

        local fuelAfterCutoff = Stock.Quote("Base.PetrolCan", DTCommon.OP_BUY, nil, Pricing.BuildContext(rosewoodTrader, nil, { now = mockHours })).unitPrice
        T.truthy(fuelAfterCutoff > baseFuelQuote, "electricity cutoff raises Fuel buy price pressure (" .. baseFuelQuote .. " -> " .. fuelAfterCutoff .. ")")

        -- 2. Regional helicopter affects region_south traders only, never region_central.
        PZAdapter.ObserveHelicopter(mockHours, {
            helicopter = {
                isActive = function() return true end,
                x = 8150,
                y = 11520,
            },
        })
        local rosewoodHeliCtx = Pricing.BuildContext(rosewoodTrader, nil, { now = mockHours })
        local muldraughHeliCtx = Pricing.BuildContext(muldraughTrader, nil, { now = mockHours })
        local rwGun = Stock.Quote("Base.Shotgun", DTCommon.OP_BUY, nil, rosewoodHeliCtx).unitPrice
        local mdGun = Stock.Quote("Base.Shotgun", DTCommon.OP_BUY, nil, muldraughHeliCtx).unitPrice
        T.truthy(rwGun > mdGun, "regional helicopter raises Weapon/CaravanRisk pressure in Rosewood only")

        -- 3. Economically relevant discoveries (Ambulance Crash + Bandit Road) project; Dog Bark & Campsite do not.
        PZAdapter.OnAmbientSound("MetaDogBark", 8150, 11520, { hours = mockHours })
        for _, fn in ipairs(hooks.LoadChunk) do
            fn({
                vehicleStorySpawnData = {
                    story = { getName = function() return "Ambulance Crash" end },
                    spawnX = 8160,
                    spawnY = 11530,
                },
                zones = {
                    {
                        type = "ZoneStory",
                        pickedRzStory = { getName = function() return "Campsite" end },
                        pickedXForZoneStory = 8170,
                        pickedYForZoneStory = 11540,
                    },
                },
            })
        end
        local disc = DiscoveryAdapter.DiscoverNearPoint(8160, 11530, { radius = 80, nowHours = mockHours })
        T.equal(#disc, 2, "discovery adapter finds ambulance crash and campsite locally")

        local ambEvents = DTCommon.MarketEvents.ListActive("comm_rosewood", rosewoodTrader, { now = mockHours })
        local foundAmb = false
        local foundCamp = false
        for _, ev in ipairs(ambEvents) do
            if string.find(ev.eventID, "ambulance", 1, true) then foundAmb = true end
            if string.find(ev.eventID, "campsite", 1, true) then foundCamp = true end
        end
        T.truthy(foundAmb, "ambulance crash discovery projects economically onto comm_rosewood")
        T.falsy(foundCamp, "non-economic campsite discovery does NOT clutter market events")
        T.equal(listCalls, 0, "DTCore projection never scans SettlementDirectory.List()")

        -- 4. DT native market event never recurses into Core ScopedWorldEvents.
        local coreActiveBeforeDT = ScopedEvents.GetStats().activeCount
        DTCommon.SettlementMarket.ApplyDelta("comm_rosewood", {
            categories = { Food = { supplyDelta = -0.35, demandDelta = 0.35 } },
        }, { now = mockHours })
        local prod = DTCommon.MarketEventProducer.EvaluateSettlement("comm_rosewood", { now = mockHours })
        T.truthy(prod and prod.changed, "DT MarketEventProducer emits native dt-market event")
        T.equal(ScopedEvents.GetStats().activeCount, coreActiveBeforeDT,
            "DT market-native event NEVER recurses back into Core ScopedWorldEvents")

        -- 5. Save / Reload reconciliation: expired Core events prune on load and disappear from DTCommon.MarketEvents cleanly.
        local ambCoreID = ScopedEvents.QueryActive({ eventType = "discovery_vehicle_story_ambulance_crash" }, mockHours)[1].eventID
        ScopedEvents.SaveToModData({ nowHours = mockHours })

        -- Advance time past local discovery expiry (12+ hours) and reload Core ModData -> OnStateLoaded removes expired DT projection!
        local reloadHours = mockHours + 72
        ScopedEvents.Reset({ nowHours = 0 })
        ScopedEvents.LoadFromModData({ nowHours = reloadHours })
        local afterReloadEvents = DTCommon.MarketEvents.ListActive("comm_rosewood", rosewoodTrader, { now = reloadHours })
        local stillAmbAfterReload = false
        for _, ev in ipairs(afterReloadEvents) do
            if string.find(ev.eventID, ambCoreID, 1, true) then
                stillAmbAfterReload = true
            end
        end
        T.falsy(stillAmbAfterReload, "expired discovery pruned on Core reload also clears projected DT market event")
        T.truthy(DTCommon.MarketEvents.Get("core-world-event:core:utility:electricity_cutoff"),
            "durable historical electricity cutoff survives reload in DTCommon.MarketEvents")

        -- 6. DTCommon.WorldKnowledge renders Core vanilla world facts standalone.
        local elecFactID = "fact:core:utility.electricity_cutoff:global"
        local acquired = DTCommon.WorldKnowledge.Acquire(rosewoodTrader.id, elecFactID, {
            authorized = true,
            provenance = "witnessed",
            learnedAt = reloadHours,
        })
        T.truthy(acquired, "trader acquires Core utility fact directly")
        local dtCtx = DTCommon.WorldKnowledge.BuildConversationContext(rosewoodTrader.id, { max = 6, now = reloadHours })
        local foundPowerLine = false
        for _, stmt in ipairs(dtCtx.npcGossip.statements or {}) do
            local s = tostring(stmt or "")
            if string.find(string.lower(s), "power grid", 1, true) or string.find(string.lower(s), "grid's out", 1, true) then
                foundPowerLine = true
            end
        end
        T.truthy(foundPowerLine, "DTCommon.WorldKnowledge renders Core utility fact standalone")

        DTCommon.CoreWorldEventProjection.Unsubscribe()
    end)

    T.test("market_event_proof", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return {} end

        DTCommon = {}
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        T.load("DTCommon", "shared", "DTCommon/DTCommon_Constants.lua")
        local Schema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        local Events = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketEventRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketEvents/CategoryShortage"] = nil
        package.loaded["DTCommon/Definitions/MarketEvents/CategorySurplus"] = nil
        local EventRegistry = require("DTCommon/Registries/MarketEventRegistry")
        require("DTCommon/Definitions/MarketEvents/CategoryShortage")
        require("DTCommon/Definitions/MarketEvents/CategorySurplus")
        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")

        DTCommon.MarketSchema = Schema
        DTCommon.Storage = Storage
        DTCommon.MarketEvents = Events
        DTCommon.TraderSupport = {}
        DTCommon.SettlementMarket = {
            Get = function()
                return {
                    revision = 1,
                    categories = { Food = { supply = 0.5, demand = 0.5 } },
                }
            end,
        }
        DTCommon.MarketSenseGateway = {
            Get = function(fullType)
                if fullType == "Base.CannedBeans"
                    or fullType == "Base.Bandage"
                then
                    return { fullType = fullType, category = "Food" }
                end
                return nil
            end,
            GetCandidates = function()
                return { "Base.CannedBeans", "Base.Bandage" }
            end,
        }
        MarketSense = {
            GetPriceDetails = function() return { price = 100 } end,
            GetPriceDetailsForInstance = function() return { price = 100 } end,
        }
        local Pricing = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        local Stock = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        DTCommon.TraderStock = Stock
        DTCommon.SettlementExchange = {
            MAX_OPERATIONS = 8,
            MAX_UNITS = 8,
            MAX_ACQUISITION_UNITS = 4,
            SUPPLY_DELTA_PER_UNIT = 0.05,
            DEMAND_DELTA_PER_UNIT = 0.02,
        }
        local Candidates = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangeCandidates.lua")

        local record = {
            g = "faction-proof",
            ca = Policy.New({ lastSettlementID = "settlement-proof" }),
            stockSentinel = "unchanged",
        }
        local shortage = EventRegistry.BuildEvent(
            "category_shortage",
            "Food",
            "dt-market:category_shortage:Food:settlement-proof",
            { kind = "settlement", id = "settlement-proof" },
            10,
            20,
            { targetLabel = "Food" }
        )
        local registeredShortage, shortageReason = Events.Register(
            shortage.eventID, shortage)
        T.truthy(registeredShortage, shortageReason)

        local shortageContext = Pricing.BuildContext(record, nil, { now = 15 })
        local shortageQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil, shortageContext)
        T.equal(shortageQuote.intrinsicPrice, 100,
            "shortage proof keeps MarketSense intrinsic value")
        T.equal(shortageQuote.unitPrice, 156,
            "category shortage raises price through generic event modifiers")
        T.equal(shortageQuote.availabilityMultiplier, 0.65,
            "category shortage lowers generic availability")

        local function newAcquisitionPlan()
            return {
                market = {
                    categories = { Food = { supply = 0.8, demand = 0.1 } },
                },
                budgetBefore = 500,
                saleTotal = 0,
                operationCount = 0,
                unitCount = 0,
                maxOperations = 8,
                maxUnits = 8,
                purchaseTotal = 0,
                operations = {},
                disposals = {},
                deltas = {},
            }
        end

        local shortagePlan = newAcquisitionPlan()
        Candidates.PlanAcquisitions(shortagePlan, shortageContext)
        T.equal(#shortagePlan.operations, 1,
            "shortage availability bounds the candidate set deterministically")
        T.equal(shortagePlan.operations[1].availabilityMultiplier, 0.65,
            "exchange operation carries the server availability factor")
        T.equal(record.stockSentinel, "unchanged",
            "planning an event never mutates trader stock")

        local removedShortage, removeShortageReason = Events.Remove(
            "dt-market:category_shortage:Food:settlement-proof")
        T.truthy(removedShortage, removeShortageReason)
        local surplus = EventRegistry.BuildEvent(
            "category_surplus",
            "Food",
            "dt-market:category_surplus:Food:settlement-proof",
            { kind = "settlement", id = "settlement-proof" },
            10,
            20,
            { targetLabel = "Food" }
        )
        local registeredSurplus, surplusReason = Events.Register(
            surplus.eventID, surplus)
        T.truthy(registeredSurplus, surplusReason)

        local surplusContext = Pricing.BuildContext(record, nil, { now = 15 })
        local surplusQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil, surplusContext)
        T.equal(surplusQuote.intrinsicPrice, 100,
            "surplus proof keeps the same intrinsic item value")
        T.equal(surplusQuote.unitPrice, 60,
            "category surplus lowers price through the same pipeline")
        T.equal(surplusQuote.availabilityMultiplier, 1.35,
            "category surplus raises generic availability")

        local surplusPlan = newAcquisitionPlan()
        Candidates.PlanAcquisitions(surplusPlan, surplusContext)
        T.equal(#surplusPlan.operations, 2,
            "surplus availability exposes the bounded candidate set")
        T.equal(record.stockSentinel, "unchanged",
            "surplus planning still does not mutate trader stock")

        local expiredContext = Pricing.BuildContext(record, nil, { now = 20 })
        local expiredQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil, expiredContext)
        T.equal(expiredQuote.unitPrice, 100,
            "proof event expiry restores the neutral quote")
        T.equal(expiredQuote.activeEventCount, 0,
            "expired proof event is absent from effective context")
    end)

    T.test("market_events", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end

        DTCommon = {}
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local Constants = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua")
        local Schema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        local Events = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")

        local function register(eventID, definition)
            local event, created = Events.Register(eventID, definition)
            T.truthy(event, "event registered: " .. tostring(eventID))
            T.truthy(created, "new event is reported as created")
            return event
        end

        register("event:global", {
            type = "synthetic_global",
            startsAt = 10,
            endsAt = 20,
            scope = { kind = "global" },
            modifiers = {
                {
                    marketTag = "Food",
                    demandDelta = 0.1,
                    availabilityMultiplier = 0.9,
                    priceMultiplier = 1.1,
                },
            },
        })
        register("event:faction", {
            type = "synthetic_faction",
            startsAt = 10,
            endsAt = 20,
            scope = { kind = "faction", id = "faction-a" },
            modifiers = {
                { marketTag = "Food", supplyDelta = 0.1 },
            },
        })
        register("event:region", {
            type = "synthetic_region",
            startsAt = 10,
            endsAt = 20,
            scope = { kind = "region", id = "region-a" },
            modifiers = {
                { marketTag = "Food", demandDelta = 0.1 },
            },
        })
        register("event:settlement-a", {
            type = "synthetic_settlement",
            startsAt = 10,
            endsAt = 20,
            scope = { kind = "settlement", id = "settlement-a" },
            modifiers = {
                {
                    marketTag = "Food",
                    supplyDelta = -0.2,
                    demandDelta = 0.2,
                    availabilityMultiplier = 0.7,
                    priceMultiplier = 1.2,
                },
            },
        })

        local record = { g = "faction-a", unchanged = true }
        local active = Events.ResolveContext("settlement-a", record, {
            regionID = "region-a",
            now = 15,
        })
        T.equal(active.activeEventCount, 4,
            "all matching global, region, faction, settlement events resolve")
        T.equal(#active.modifiers, 1, "same category modifiers aggregate")
        T.truthy(math.abs(active.modifiers[1].supplyDelta + 0.1) < 0.000001,
            "scoped supply deltas aggregate deterministically")
        T.truthy(math.abs(active.modifiers[1].demandDelta - 0.4) < 0.000001,
            "scoped demand deltas aggregate deterministically")
        T.truthy(math.abs(active.modifiers[1].availabilityMultiplier - 0.63)
            < 0.000001, "availability factors stay bounded and compose")
        T.truthy(math.abs(active.modifiers[1].priceMultiplier - 1.32)
            < 0.000001, "price factors stay bounded and compose")
        T.truthy(active.revision > 0, "active context has a deterministic revision")

        local factionOnly = Events.ResolveContext("settlement-b", record, {
            regionID = "region-a",
            now = 15,
        })
        T.equal(factionOnly.activeEventCount, 3,
            "settlement scope does not leak to another settlement")

        local globalOnly = Events.ResolveContext("settlement-b", {
            g = "faction-b",
        }, {
            regionID = "region-b",
            now = 15,
        })
        T.equal(globalOnly.activeEventCount, 1,
            "global scope remains available without matching local scopes")

        local beforeStart = Events.ResolveContext("settlement-a", record, {
            regionID = "region-a",
            now = 5,
        })
        local afterExpiry = Events.ResolveContext("settlement-a", record, {
            regionID = "region-a",
            now = 20,
        })
        T.equal(beforeStart.activeEventCount, 0, "future events are inactive")
        T.equal(afterExpiry.activeEventCount, 0,
            "end timestamp is an exclusive deterministic expiry")
        T.truthy(beforeStart.revision ~= active.revision,
            "event activation changes context revision")
        T.truthy(afterExpiry.revision ~= active.revision,
            "event expiry changes context revision")

        local badVersion, badVersionReason = Events.Register("event:future", {
            schemaVersion = 3,
            scope = { kind = "global" },
        })
        T.equal(badVersion, nil, "future event schema is rejected")
        T.equal(badVersionReason, "event_schema_version_unsupported",
            "future event schema reason is explicit")
        local badScope, badScopeReason = Events.Register("event:scope-missing", {
            scope = { kind = "settlement" },
        })
        T.equal(badScope, nil, "non-global scope requires an identity")
        T.equal(badScopeReason, "event_scope_id_required",
            "missing event scope identity reason is explicit")

        local stored = Storage.GetEventData()
        T.truthy(stored.events["event:settlement-a"],
            "event registry persists in its separate envelope")
        T.truthy(stored.revision >= 4, "event writes advance the event revision")
        T.equal(record.unchanged, true,
            "event registration does not rewrite trader state")

        DTCommon.CoreActorPolicy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSchema = Schema
        DTCommon.MarketEvents = Events
        DTCommon.SettlementMarket = {
            Get = function()
                return {
                    revision = 2,
                    categories = { Food = { supply = 0.5, demand = 0.5 } },
                }
            end,
        }
        DTCommon.MarketSenseGateway = {
            Get = function(fullType)
                return fullType == "Base.CannedBeans"
                    and { fullType = fullType, category = "Food" } or nil
            end,
        }
        MarketSense = {
            GetPriceDetails = function() return { price = 100 } end,
            GetPriceDetailsForInstance = function() return { price = 100 } end,
        }
        local Pricing = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        local Stock = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        local pricedRecord = {
            g = "faction-a",
            ca = DTCommon.CoreActorPolicy.New({
                lastSettlementID = "settlement-a",
            }),
        }
        local pricedContext = Pricing.BuildContext(pricedRecord, nil, {
            regionID = "region-a",
            now = 15,
        })
        local priced = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            pricedContext)
        T.equal(priced.unitPrice, 168,
            "generic scoped event modifiers reach the existing quote boundary")
        T.equal(priced.availabilityMultiplier, 0.63,
            "generic event availability reaches the quote context")
        T.equal(priced.explanation.eventCount, 1,
            "quote explanation reports the aggregated active event context")
        T.equal(priced.explanation.activeEventCount, 4,
            "quote explanation reports all matching active events")
        T.truthy(Pricing.IsCurrent(pricedContext),
            "pricing context is current at its deterministic timestamp")

        local expiredContext = Pricing.BuildContext(pricedRecord, nil, {
            regionID = "region-a",
            now = 20,
        })
        local expiredQuote = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            expiredContext)
        T.equal(expiredQuote.unitPrice, 100,
            "event expiry restores the neutral market context")
        T.equal(expiredQuote.activeEventCount, 0,
            "expired events no longer reach commercial quotes")

        local worldHours = 15
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end
        local timedContext = Pricing.BuildContext(pricedRecord)
        worldHours = 20
        local timedCurrent, timedReason = Pricing.IsCurrent(timedContext)
        T.falsy(timedCurrent, "time-window change invalidates a live quote context")
        T.equal(timedReason, "stale_event", "stale event reason is explicit")
        getGameTime = nil

        local removed, removeReason = Events.Remove("event:settlement-a")
        T.truthy(removed, removeReason)
        local afterRemove = Events.ResolveContext("settlement-a", record, {
            regionID = "region-a",
            now = 15,
        })
        T.equal(afterRemove.activeEventCount, 3,
            "removing a typed event updates only the effective context")
    end)

    T.test("market_hardening", function()
        -- uses shared kernel T
        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory"
                or moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
            then
                return {}
            end
            return savedRequire(moduleName)
        end

        local authority = true
        local marketKey = "DTCommon.SettlementMarkets"
        local eventKey = "DTCommon.MarketEvents"
        local modData = {
            [marketKey] = {
                schemaVersion = 0,
                revision = -3,
                markets = {
                    community_hardening = {
                        profileID = "farm",
                        categories = {
                            Food = { supply = 0.85, demand = 0.25 },
                        },
                        ignoredField = true,
                    },
                },
                ignoredField = true,
            },
            [eventKey] = {
                schemaVersion = 0,
                revision = -2,
                events = {},
                ignoredField = true,
            },
        }

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            EVENT_MODDATA_KEY = eventKey,
            MONEY_FULL_TYPE = "Base.Money",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
        }
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return authority end,
            },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if not id or id == "" then return nil end
                    return { id = id, status = "active", regionID = "hardening" }
                end,
            },
        }

        local Schema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.MarketSchema = Schema
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        DTCommon.Storage = Storage
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketProfileRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketProfiles/CoreProfiles"] = nil
        DTCommon.MarketProfiles = require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        local Market = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.SettlementMarket = Market
        local Events = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEvents = Events
        local Catalog = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.MarketSenseGateway = Catalog

        local function countEntries(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local marketData, marketReason = Storage.GetMarketData()
        T.truthy(marketData, marketReason)
        T.equal(marketData.schemaVersion, 2,
            "market storage initializes canonical schemaVersion")
        T.equal(marketData.revision, 0,
            "market storage starts at revision 0")
        T.equal(marketData.ignoredField, nil,
            "market storage drops unknown envelope fields")
        local normalizedLegacy = Schema.NormalizeMarketStore(modData[marketKey])
        T.equal(normalizedLegacy.revision, 0,
            "market schema clamps negative revision")
        T.equal(normalizedLegacy.markets.community_hardening.ignoredField, nil,
            "market schema drops unknown record fields")
        local eventData, eventReason = Storage.GetEventData()
        T.truthy(eventData, eventReason)
        T.equal(eventData.schemaVersion, 2,
            "event storage initializes canonical schemaVersion")
        T.equal(eventData.revision, 0,
            "event storage starts at revision 0")
        T.equal(eventData.ignoredField, nil,
            "event storage drops unknown envelope fields")

        local market, marketGetReason = Market.GetOrCreate(
            "community_hardening", "farm")
        T.truthy(market, marketGetReason)
        local pressured, pressureReason = Market.ApplyDelta("community_hardening", {
            categories = {
                Food = { supplyDelta = -0.5, demandDelta = 0.5 },
            },
        }, { expectedRevision = market.revision, now = 10 })
        T.truthy(pressured, pressureReason)
        local recovered, recoveryReason = Market.Recover("community_hardening", 1000000000, {
            now = Schema.MAX_TIMESTAMP,
        })
        T.truthy(recovered, recoveryReason)
        T.equal(recovered.lastUpdateAt, Schema.MAX_TIMESTAMP,
            "recovery clamps a large timestamp to the schema bound")
        T.equal(recovered.categories.Food.supply, 0.85,
            "large recovery reaches the profile supply baseline exactly")
        T.equal(recovered.categories.Food.demand, 0.25,
            "large recovery reaches the profile demand baseline exactly")
        local reversed, reversedChanged = Market.Recover("community_hardening", -100, {
            now = 0,
        })
        T.truthy(reversed, "negative recovery remains readable")
        T.equal(reversedChanged, false,
            "negative or backwards recovery cannot move market time backwards")
        T.equal(reversed.lastUpdateAt, Schema.MAX_TIMESTAMP,
            "backwards recovery preserves the latest market timestamp")

        local window, windowReason = Events.Register("hardening:window", {
            type = "hardening_window",
            startsAt = 10,
            endsAt = 12,
            scope = { kind = "settlement", id = "community_hardening" },
            modifiers = {
                { marketTag = "Food", demandDelta = 0.2 },
            },
        })
        T.truthy(window, windowReason)
        local zeroWindow, zeroWindowReason = Events.Register("hardening:zero", {
            type = "hardening_zero_window",
            startsAt = 12,
            endsAt = 12,
            scope = { kind = "settlement", id = "community_hardening" },
        })
        T.truthy(zeroWindow, zeroWindowReason)
        local beforeWindow = Events.ResolveContext("community_hardening", nil, {
            now = 9,
        })
        local atWindow = Events.ResolveContext("community_hardening", nil, {
            now = 10,
        })
        local atExpiry = Events.ResolveContext("community_hardening", nil, {
            now = 12,
        })
        T.equal(beforeWindow.activeEventCount, 0,
            "event before-start resolution is empty")
        T.equal(atWindow.activeEventCount, 1,
            "event start is inclusive")
        T.equal(atExpiry.activeEventCount, 0,
            "event expiry is exclusive and zero-length windows stay inactive")
        T.truthy(beforeWindow.revision ~= atWindow.revision,
            "event activation changes the effective revision")
        T.truthy(atWindow.revision ~= atExpiry.revision,
            "event expiry changes the effective revision")

        T.installMemoryStorage()
        T.truthy(Storage.SaveAll(true), "save hardening stores to ModStorage")
        local reloadedStorage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        DTCommon.Storage = reloadedStorage
        T.truthy(reloadedStorage.LoadAll(), "reload hardening stores from ModStorage")
        local reloadedEvents = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEvents = reloadedEvents
        local persistedWindow, persistedWindowReason = reloadedEvents.Get(
            "hardening:window")
        T.truthy(persistedWindow, persistedWindowReason)
        T.equal(persistedWindow.startsAt, 10,
            "event start time survives a fresh registry load")
        T.equal(persistedWindow.endsAt, 12,
            "event expiry time survives a fresh registry load")

        local oversizedEvents = { schemaVersion = 0, events = {} }
        for index = 1, Schema.MAX_EVENTS + 16 do
            oversizedEvents.events["hardening:bounded:" .. tostring(index)] = {
                type = "bounded",
                scope = { kind = "global" },
            }
        end
        local boundedEvents, boundedEventsReason = Schema.NewEventStore(oversizedEvents)
        T.truthy(boundedEvents, boundedEventsReason)
        T.equal(countEntries(boundedEvents.events), Schema.MAX_EVENTS,
            "event migration bounds the persisted event envelope")

        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function() return { price = 100 } end,
            getPriceDetailsForInstance = function() return { price = 100 } end,
        })

        T.truthy(Catalog.IsReady(),
            "canonical MarketSense gateway is ready")
        local candidates = Catalog.GetCandidates("Food", { limit = 4 })
        T.equal(#candidates, 1,
            "gateway exposes bounded canonical category candidates")
        T.equal(candidates[1], "Base.CannedBeans",
            "gateway keeps canonical item identity")
        T.equal(MarketSense._allKnownCalls, 0,
            "gateway never requests the full MarketSense universe")
        local fact = assert(Catalog.Get("Base.CannedBeans"))
        T.equal(fact.category, "Food",
            "gateway exact lookup preserves MarketSense taxonomy")
        T.falsy(Catalog.Diagnostics().persistentUniverseState,
            "gateway owns no persistent item universe")

        DTCommon.CoreActorPolicy = {
            Get = function(record) return record and record.ca end,
            PriceContext = function() return { relationshipModifier = 0 } end,
        }
        local Pricing = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        DTCommon.MarketPricing = Pricing
        local Stock = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        DTCommon.TraderStock = Stock
        local pricingContext = Pricing.BuildContext({
            ca = { lastSettlementID = "community_hardening" },
        }, nil, { now = 5 })
        for _ = 1, 20 do
            local quote = Stock.Quote(
                "Base.CannedBeans", DTCommon.OP_BUY, nil, pricingContext)
            T.equal(quote.intrinsicPrice, 100,
                "warm catalog quote preserves MarketSense intrinsic value")
            T.equal(quote.unitPrice, 67,
                "warm catalog quote applies the bounded settlement context")
        end
        T.equal(MarketSense._allKnownCalls, 0,
            "repeated quotes never perform a full MarketSense registry scan")
        T.truthy(MarketSense._exactCalls <= 2,
            "quote context reuses bounded canonical item facts")

        local coreRepository = T.repository .. "/../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path
        local Json = require "PsychopatzCore/Serialization/PsychopatzJson"
        local representativeMarkets = { schemaVersion = 1, revision = 64, markets = {} }
        for settlementIndex = 1, 64 do
            local categories = {}
            for categoryIndex = 1, 8 do
                categories["category_" .. tostring(categoryIndex)] = {
                    supply = 0.25,
                    demand = 0.75,
                }
            end
            representativeMarkets.markets["community_" .. tostring(settlementIndex)] = {
                schemaVersion = 1,
                settlementID = "community_" .. tostring(settlementIndex),
                profileID = "default",
                revision = settlementIndex,
                lastUpdateAt = 10,
                wealth = 0.5,
                categories = categories,
            }
        end
        local representativeEvents = { schemaVersion = 1, revision = 32, events = {} }
        for eventIndex = 1, 32 do
            local modifiers = {}
            for modifierIndex = 1, 4 do
                modifiers[modifierIndex] = {
                    marketTag = "category_" .. tostring(modifierIndex),
                    supplyDelta = -0.1,
                    demandDelta = 0.1,
                    availabilityMultiplier = 0.9,
                    priceMultiplier = 1.1,
                }
            end
            representativeEvents.events["event_" .. tostring(eventIndex)] = {
                schemaVersion = 1,
                eventID = "event_" .. tostring(eventIndex),
                type = "bounded",
                startsAt = 10,
                endsAt = 20,
                scope = { kind = "global" },
                modifiers = modifiers,
            }
        end
        local marketBytes = #Json.Encode(representativeMarkets, {
            maxCollection = 4096,
        })
        local eventBytes = #Json.Encode(representativeEvents, {
            maxCollection = 4096,
        })
        T.truthy(marketBytes > 0, "representative market envelope has a byte estimate")
        T.truthy(eventBytes > 0, "representative event envelope has a byte estimate")
        T.falsy(string.find(Json.Encode(representativeMarkets), "Base.CannedBeans", 1, true),
            "market persistence estimate contains no item definitions")
        print("dt_market_hardening: settlements=64 market_bytes="
            .. tostring(marketBytes) .. " events=32 event_bytes="
            .. tostring(eventBytes))

        local audit = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TradeAudit.lua")
        local metrics = {
            audit.METRIC_MARKET_CONTEXT,
            audit.METRIC_EVENT_RESOLUTION,
            audit.METRIC_EVENT_PRESENTATION,
            audit.METRIC_CATALOG_QUERY,
            audit.METRIC_MARKET_RECOVERY,
            audit.METRIC_SETTLEMENT_VISIT,
            audit.METRIC_SETTLEMENT_EXCHANGE,
        }
        local registeredDefinition
        local savedProfilerRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Profiler/PsychopatzProfilerFeatureRegistry"
            then
                return {
                    Register = function(definition)
                        registeredDefinition = definition
                        return true
                    end,
                }
            end
            return savedProfilerRequire(moduleName)
        end

        DTCommon = {
            TradeAudit = audit,
            TraderStock = {
                Price = function() end,
                Quote = function() end,
                SnapshotItems = function() end,
                SnapshotSellRows = function() end,
            },
            TraderService = {
                Snapshot = function() end,
                ExecuteTradeBasket = function() end,
                MarkSettlementVisit = function() end,
            },
            MarketPricing = { BuildContext = function() end },
            MarketEvents = {
                ResolveContext = function() end,
                ListActive = function() end,
            },
            MarketSenseGateway = { GetCandidates = function() end },
            SettlementMarket = { Recover = function() end },
            SettlementExchange = { Execute = function() end },
        }
        T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TradeAuditProfiler.lua")
        require = savedProfilerRequire
        T.truthy(registeredDefinition, "trade profiler feature registers")
        local wrapped = {}
        local wrapperCalls = {}
        local profiler = {
            Wrap = function(name, callback)
                local wrapper = function(...)
                    wrapperCalls[name] = (wrapperCalls[name] or 0) + 1
                    return callback(...)
                end
                wrapped[name] = wrapper
                return wrapper
            end,
        }
        local cleanup = registeredDefinition.install(profiler)
        T.truthy(audit.PerformanceEnabled,
            "trade profiler enables performance capture only when installed")
        for index = 1, #metrics do
            T.truthy(wrapped[metrics[index]],
                "profiler exposes bounded market metric " .. tostring(metrics[index]))
        end
        DTCommon.MarketPricing.BuildContext()
        DTCommon.MarketEvents.ResolveContext()
        DTCommon.MarketEvents.ListActive()
        DTCommon.MarketSenseGateway.GetCandidates()
        DTCommon.SettlementMarket.Recover()
        DTCommon.TraderService.MarkSettlementVisit()
        DTCommon.SettlementExchange.Execute()
        for index = 1, #metrics do
            T.equal(wrapperCalls[metrics[index]], 1,
                "installed profiler wrapper records " .. tostring(metrics[index]))
        end
        T.truthy(cleanup, "trade profiler returns a cleanup boundary")
        cleanup()
        T.falsy(audit.PerformanceEnabled,
            "trade profiler cleanup disables performance capture")
        T.equal(audit.Profiler, nil,
            "trade profiler cleanup releases the profiler reference")
    end)

    T.test("market_pricing", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end

        local markets = {
            farm = {
                revision = 4,
                categories = { Food = { supply = 0.85, demand = 0.25 } },
            },
            military = {
                revision = 8,
                categories = { Food = { supply = 0.35, demand = 0.75 } },
            },
        }
        local catalogCalls = 0
        local marketSenseCatalogRevision = 11
        local marketSensePricingRevision = 3

        local function copyMarket(value)
            local categories = {}
            for key, category in pairs(value.categories or {}) do
                categories[key] = {
                    supply = category.supply,
                    demand = category.demand,
                }
            end
            return { revision = value.revision, categories = categories }
        end

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            MarketSchema = { MAX_MODIFIERS = 16, MAX_CATEGORIES = 32 },
            SettlementMarket = {
                Get = function(settlementID)
                    return markets[settlementID] and copyMarket(markets[settlementID])
                        or nil, "market_not_found"
                end,
            },
            MarketSenseGateway = {
                Get = function(fullType)
                    catalogCalls = catalogCalls + 1
                    return fullType == "Base.CannedBeans"
                        and { fullType = fullType, category = "Food" } or nil
                end,
                GetCatalogRevision = function()
                    return marketSenseCatalogRevision
                end,
                GetPricingRevision = function()
                    return marketSensePricingRevision
                end,
            },
            TraderSupport = {},
        }

        MarketSense = {
            GetPriceDetails = function() return { price = 100 } end,
            GetPriceDetailsForInstance = function() return { price = 100 } end,
        }

        PsychopatzCore = {
            Actors = {
                Get = function()
                    return {
                        social = {
                            relationships = {
                                ["player:user:alice"] = {
                                    approval = 100,
                                    respect = 100,
                                    familiarity = 100,
                                },
                            },
                        },
                    }
                end,
                Social = {
                    Get = function(state, target)
                        return state.relationships[target]
                    end,
                },
            },
        }

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local Pricing = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        local Stock = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")

        local player = { getUsername = function() return "alice" end }
        local record = {
            ca = Policy.New({
                actorID = "npc:merchant",
                lastSettlementID = "farm",
                relationshipPricing = true,
            }),
        }

        local intrinsic = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY)
        T.equal(intrinsic.unitPrice, 100,
            "without settlement context quote stays intrinsic")
        T.equal(intrinsic.commercialMargin, 1,
            "buy quote exposes the existing commercial margin")

        local farmContext = Pricing.BuildContext(record, nil)
        local farmBuy = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            farmContext)
        local farmSell = Stock.Quote("Base.CannedBeans", DTCommon.OP_SELL, nil,
            farmContext)
        T.equal(farmBuy.unitPrice, 67, "farm surplus lowers buy quote")
        T.equal(farmSell.unitPrice, 34, "farm surplus lowers sell quote")
        T.equal(farmBuy.marketRevision, 4, "buy quote carries market revision")
        T.equal(farmBuy.explanation.marketCategory, "Food",
            "quote explanation carries MarketSense category")
        T.truthy(math.abs(farmBuy.explanation.marketModifier + 0.33) < 0.000001,
            "surplus pressure maps to the bounded negative modifier")
        T.equal(farmBuy.explanation.commercialBase, 100,
            "buy explanation preserves intrinsic commercial base")
        T.equal(farmSell.explanation.commercialBase, 50,
            "sell explanation preserves the half-price commercial base")
        T.equal(farmSell.explanation.unitPrice, farmSell.unitPrice,
            "sell explanation matches server unit price")

        record.ca.lastSettlementID = "military"
        local militaryContext = Pricing.BuildContext(record, nil)
        local militaryBuy = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            militaryContext)
        local militarySell = Stock.Quote("Base.CannedBeans", DTCommon.OP_SELL, nil,
            militaryContext)
        T.equal(militaryBuy.unitPrice, 122, "military shortage raises buy quote")
        T.equal(militarySell.unitPrice, 61, "military shortage raises sell quote")
        T.truthy(militaryBuy.unitPrice > farmBuy.unitPrice,
            "opposite settlement pressure produces different buy quotes")
        T.truthy(militarySell.unitPrice > farmSell.unitPrice,
            "opposite settlement pressure produces different sell quotes")
        T.truthy(math.abs(militaryBuy.explanation.priceBeforeRounding - 122)
            < 0.000001, "explanation arithmetic is exact for shortage buy")

        local relationship = Pricing.BuildContext(record, player)
        local friendly = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            relationship)
        T.equal(friendly.unitPrice, 92,
            "relationship bias composes with market pressure")
        T.equal(friendly.explanation.relationshipFactor, 0.75,
            "relationship factor remains separately explained")

        DTCommon.MarketEvents = {
            ResolveContext = function()
                return {
                    revision = 7,
                    modifiers = {
                        {
                            marketTag = "Food",
                            demandDelta = 0.2,
                            priceMultiplier = 1.1,
                        },
                    },
                }
            end,
            GetRevision = function() return 7 end,
        }
        record.ca.lastSettlementID = "farm"
        local eventContext = Pricing.BuildContext(record, nil)
        local eventQuote = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            eventContext)
        T.equal(eventQuote.eventRevision, 7,
            "active event context revision reaches the quote")
        T.equal(eventQuote.unitPrice, 86,
            "typed event modifier reacts immediately without changing intrinsic value")
        T.equal(eventQuote.intrinsicPrice, 100,
            "event does not replace MarketSense intrinsic valuation")
        T.equal(eventQuote.explanation.eventCount, 1,
            "quote explanation identifies applied event modifiers")
        T.truthy(Pricing.IsCurrent(eventContext), "current market and event context")
        T.equal(eventContext.marketSenseCatalogRevision, 11,
            "quote context captures canonical MarketSense catalog revision")
        T.equal(eventContext.marketSensePricingRevision, 3,
            "quote context captures MarketSense pricing revision")
        T.equal(eventContext.quoteContextRevision, "4:7:11:3",
            "quote context revision includes MarketSense revisions")

        marketSenseCatalogRevision = 12
        local current, currentReason = Pricing.IsCurrent(eventContext)
        T.falsy(current,
            "MarketSense catalog revision invalidates cached taxonomy context")
        T.equal(currentReason, "stale_marketsense_catalog",
            "stale MarketSense catalog reason is explicit")
        marketSenseCatalogRevision = 11

        marketSensePricingRevision = 4
        current, currentReason = Pricing.IsCurrent(eventContext)
        T.falsy(current,
            "MarketSense pricing revision invalidates an old quote context")
        T.equal(currentReason, "stale_marketsense_pricing",
            "stale MarketSense pricing reason is explicit")
        marketSensePricingRevision = 3

        markets.farm.revision = 5
        current, currentReason = Pricing.IsCurrent(eventContext)
        T.falsy(current, "market revision invalidates an old quote context")
        T.equal(currentReason, "stale_market", "stale market reason is explicit")

        DTCommon.MarketEvents = nil
        markets.farm.categories.Food = { supply = 0.2, demand = 0.8 }
        markets.farm.revision = 6
        local reloadedContext = Pricing.BuildContext(record, nil)
        local reloadedQuote = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            reloadedContext)
        T.equal(reloadedQuote.unitPrice, 133,
            "a reloaded market context reacts immediately to shortage pressure")
        T.truthy(Pricing.IsCurrent(reloadedContext),
            "newly reloaded market revision is current")

        markets.farm.categories.Food = { supply = 0, demand = 1 }
        markets.farm.revision = 7
        local boundedContext = Pricing.BuildContext(record, nil)
        local boundedQuote = Stock.Quote("Base.CannedBeans", DTCommon.OP_BUY, nil,
            boundedContext)
        T.equal(boundedQuote.unitPrice, 155,
            "extreme pressure is clamped to the market modifier bound")
        T.truthy(math.abs(boundedQuote.marketModifier - 0.55) < 0.000001,
            "market modifier never exceeds the positive bound")

        T.equal(catalogCalls, 7,
            "item taxonomy lookup stays bounded and cached per quote context")
    end)

    T.test("market_schema", function()
        -- uses shared kernel T
        DTCommon = {}
        local Schema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        local function countEntries(value)
            local count = 0
            for _, _ in pairs(value or {}) do count = count + 1 end
            return count
        end

        local empty = Schema.NewSettlementMarket("community_empty")
        T.truthy(empty, "empty market gets a schema default")
        T.equal(empty.schemaVersion, 2, "market schema version is explicit")
        T.equal(empty.settlementID, "community_empty", "market identity is explicit")
        T.equal(empty.profileID, "default", "partial market gets a default profile")
        T.equal(empty.revision, 0, "partial market gets a zero revision")
        T.equal(empty.wealth, 0.5, "partial market gets neutral wealth")
        T.equal(countEntries(empty.categories), 0, "partial market has no item ledger")

        local market, marketReason = Schema.NormalizeMarket({
            schemaVersion = 0,
            settlementID = "community_partial",
            profileID = "farm",
            revision = -4,
            lastUpdateAt = -2,
            wealth = 2,
            categories = {
                food = { supply = 2, demand = -1 },
                unknown_market_tag = { supply = 0.25, demand = 0.75 },
            },
            ignoredField = "dropped",
        })
        T.truthy(market, marketReason)
        T.equal(market.schemaVersion, 2, "old market version migrates")
        T.equal(market.revision, 0, "market revision clamps at zero")
        T.equal(market.lastUpdateAt, 0, "market timestamp clamps at zero")
        T.equal(market.wealth, 1, "market wealth clamps to one")
        T.equal(market.categories.food.supply, 1, "category supply clamps")
        T.equal(market.categories.food.demand, 0, "category demand clamps")
        T.equal(market.categories.unknown_market_tag.supply, 0.25,
            "unknown categories remain generic data")
        T.equal(market.ignoredField, nil, "unknown market fields are not persisted")

        local missingID, missingIDReason = Schema.NormalizeMarket({})
        T.equal(missingID, nil, "market identity is required")
        T.equal(missingIDReason, "settlement_id_required",
            "missing market identity has a stable reason")
        local futureMarket, futureMarketReason = Schema.NormalizeMarket({
            schemaVersion = 99,
            settlementID = "community_future",
        })
        T.equal(futureMarket, nil, "future market schemas are not silently accepted")
        T.equal(futureMarketReason, "market_schema_version_unsupported",
            "future market schema has a stable reason")

        local marketStore = Schema.NewMarketStore({
            schemaVersion = 0,
            revision = -2,
            markets = {
                community_a = { profileID = "farm" },
                community_b = { profileID = "military", wealth = 0.8 },
            },
            ignoredField = true,
        })
        T.truthy(marketStore, "market store has a default envelope")
        T.equal(marketStore.schemaVersion, 2, "market store schema is explicit")
        T.equal(marketStore.revision, 0, "market store revision clamps")
        T.equal(marketStore.markets.community_a.settlementID, "community_a",
            "market store supplies the map identity")
        T.equal(marketStore.markets.community_b.profileID, "military",
            "market store keeps bounded records")
        T.equal(marketStore.ignoredField, nil, "unknown store fields are dropped")
        local emptyMarketStore = Schema.NewMarketStore()
        T.equal(emptyMarketStore.schemaVersion, 2,
            "absent market store gets a schema default")
        T.equal(countEntries(emptyMarketStore.markets), 0,
            "absent market store has no item ledger")

        local event, eventReason = Schema.NewEvent({
            schemaVersion = 0,
            eventID = "event_shortage",
            type = "food_shortage",
            startsAt = 10,
            endsAt = 3,
            scope = { kind = "settlement", id = "community_a" },
            modifiers = {
                {
                    marketTag = "food",
                    supplyDelta = -2,
                    demandDelta = 2,
                    availabilityMultiplier = 8,
                    priceMultiplier = -1,
                },
                { category = "medical", demandDelta = 0.25 },
            },
            presentation = { headlineKey = "UI_shortage", importance = 9 },
            ignoredField = "dropped",
        })
        T.truthy(event, eventReason)
        T.equal(event.schemaVersion, 2, "old event version migrates")
        T.equal(event.endsAt, 10, "event expiry cannot precede its start")
        T.equal(event.scope.kind, "settlement", "event scope is typed")
        T.equal(event.scope.id, "community_a", "event scope carries its identity")
        T.equal(event.modifiers[1].supplyDelta, -1, "event supply delta clamps")
        T.equal(event.modifiers[1].demandDelta, 1, "event demand delta clamps")
        T.equal(event.modifiers[1].availabilityMultiplier, 4,
            "availability multiplier clamps")
        T.equal(event.modifiers[1].priceMultiplier, 0,
            "price multiplier clamps")
        T.equal(event.modifiers[2].marketTag, "medical",
            "event category aliases remain data-driven")
        T.equal(event.presentation.importance, 5, "event importance clamps")
        T.equal(event.ignoredField, nil, "unknown event fields are dropped")

        local generic = Schema.NewEvent("event_generic")
        T.truthy(generic, "event identity can be supplied by the registry")
        T.equal(generic.type, "generic", "partial event gets a generic type")
        T.equal(generic.scope.kind, "global", "partial event defaults to global scope")
        T.equal(#generic.modifiers, 0, "partial event has no modifiers")

        local invalidScope, invalidScopeReason = Schema.NewEvent({
            eventID = "event_invalid_scope",
            scope = { kind = "item", id = "Base.Bandage" },
        })
        T.equal(invalidScope, nil, "unknown event scope is rejected")
        T.equal(invalidScopeReason, "event_scope_invalid",
            "unknown event scope has a stable reason")
        local missingEventID, missingEventIDReason = Schema.NewEvent({})
        T.equal(missingEventID, nil, "event identity is required")
        T.equal(missingEventIDReason, "event_id_required",
            "missing event identity has a stable reason")
        local futureEvent, futureEventReason = Schema.NewEvent({
            schemaVersion = 99,
            eventID = "event_future",
        })
        T.equal(futureEvent, nil, "future event schemas are not silently accepted")
        T.equal(futureEventReason, "event_schema_version_unsupported",
            "future event schema has a stable reason")

        local eventStore = Schema.NewEventStore({
            schemaVersion = 0,
            revision = 4,
            events = {
                event_one = { type = "generic" },
                event_two = { type = "generic", scope = { kind = "global" } },
            },
        })
        T.truthy(eventStore, "event store has a default envelope")
        T.equal(eventStore.schemaVersion, 2, "event store schema is explicit")
        T.equal(eventStore.revision, 4, "event store revision persists")
        T.equal(eventStore.events.event_one.eventID, "event_one",
            "event store supplies the map identity")
        T.equal(eventStore.events.event_two.scope.kind, "global",
            "event store keeps generic scope data")
        local emptyEventStore = Schema.NewEventStore()
        T.equal(emptyEventStore.schemaVersion, 2,
            "absent event store gets a schema default")
        T.equal(countEntries(emptyEventStore.events), 0,
            "absent event store has no active events")
    end)

    T.test("marketsense_gateway", function()
        -- uses shared kernel T
        DTCommon = { MONEY_FULL_TYPE = "Base.Money" }

        local rows = {
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                moduleName = "Base",
                sourceModId = "Vanilla",
                category = "Food",
                primary = "FoodPreserved",
                availability = { status = "obtainable", obtainable = true },
            },
            ["Base.Bandage"] = {
                fullType = "Base.Bandage",
                moduleName = "Base",
                sourceModId = "Vanilla",
                category = "Medical",
                primary = "MedicalBandage",
                availability = { status = "obtainable", obtainable = true },
            },
            ["Base.UnavailableFood"] = {
                fullType = "Base.UnavailableFood",
                moduleName = "Base",
                sourceModId = "Vanilla",
                category = "Food",
                availability = { status = "unobtainable", obtainable = false },
            },
            ["Base.Money"] = {
                fullType = "Base.Money",
                moduleName = "Base",
                sourceModId = "Vanilla",
                category = "Currency",
                availability = { status = "obtainable", obtainable = true },
            },
            ["Workshop.RareTool"] = {
                fullType = "Workshop.RareTool",
                moduleName = "Workshop",
                sourceModId = "WorkshopMod",
                category = "Tool",
                primary = "ToolRare",
                availability = { status = "obtainable", obtainable = true },
            },
        }

        local queryCalls = 0
        local exactCalls = 0
        local allKnownCalls = 0

        MarketSense = {
            IsCatalogReady = function() return true end,
            GetCatalogRevision = function() return 41 end,
            GetPricingRevision = function() return 7 end,
            GetAllKnownItems = function()
                allKnownCalls = allKnownCalls + 1
                error("DT gateway must never request the full MarketSense universe")
            end,
            GetCatalogItem = function(fullType)
                exactCalls = exactCalls + 1
                return rows[fullType]
            end,
            QueryItems = function(options)
                queryCalls = queryCalls + 1
                local output = {}
                local keys = {}
                for key, row in pairs(rows) do
                    local available = not options.obtainableOnly
                        or (row.availability and row.availability.obtainable == true)
                    local category = not options.category
                        or row.category == options.category
                    local modded = not options.moddedOnly
                        or row.sourceModId ~= "Vanilla"
                    if available and category and modded then
                        keys[#keys + 1] = key
                    end
                end
                table.sort(keys, function(a, b) return a < b end)
                for index = 1, math.min(#keys, options.limit or #keys) do
                    output[#output + 1] = rows[keys[index]]
                end
                return output
            end,
        }

        local Gateway = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")

        T.truthy(Gateway.IsReady(), "gateway reports canonical MarketSense ready")
        T.equal(Gateway.GetCatalogRevision(), 41, "catalog revision passthrough")
        T.equal(Gateway.GetPricingRevision(), 7, "pricing revision passthrough")

        local food = Gateway.GetCandidates("Food", {
            limit = 8,
            availableOnly = true,
        })
        T.equal(#food, 1, "gateway filters unavailable candidate via MarketSense")
        T.equal(food[1], "Base.CannedBeans", "food candidate identity")

        local exact = assert(Gateway.Get("Workshop.RareTool"))
        T.equal(exact.category, "Tool", "exact fact comes from MarketSense")
        T.truthy(exact.obtainable, "exact fact availability")
        T.truthy(exact.tradeable, "non-currency item is tradeable")

        local money = assert(Gateway.Get("Base.Money"))
        T.falsy(money.tradeable, "DT commercial policy excludes currency")

        local seed = Gateway.GetStockSeedCandidates({
            defaults = {
                { fullType = "Base.Bandage", quantity = 5 },
                { fullType = "Base.CannedBeans", quantity = 5 },
            },
            limit = 8,
        })
        T.truthy(#seed >= 3, "bounded seed pool contains defaults and modded row")
        local foundWorkshop = false
        for _, candidate in ipairs(seed) do
            if candidate.fullType == "Workshop.RareTool" then
                foundWorkshop = true
                T.truthy(candidate.workshop, "modded source is identified")
            end
        end
        T.truthy(foundWorkshop, "bounded MarketSense query preserves modded preference")
        T.equal(allKnownCalls, 0, "gateway never scans full MarketSense catalog")
        T.truthy(queryCalls <= 3, "gateway uses bounded canonical queries")
        T.truthy(exactCalls <= 4, "gateway exact lookups remain bounded")

        local diagnostics = Gateway.Diagnostics()
        T.falsy(diagnostics.persistentUniverseState,
            "gateway explicitly owns no item-universe state")
        T.equal(diagnostics.catalogRevision, 41, "diagnostics expose canonical revision")

        MarketSense = nil
        local missing, reason = Gateway.Get("Base.CannedBeans")
        T.equal(missing, nil, "gateway fails boundedly without MarketSense")
        T.equal(reason, "marketsense_unavailable", "missing MarketSense reason")
    end)

    T.test("trade_relationship_event", function()
        -- uses shared kernel T
        local ROOT = "../psychopatzCore/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/"
        package.path = "../psychopatzCore/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;" .. package.path
        package.path = ROOT .. "?.lua;" .. package.path

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social

        -- Initialize test registry
        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        -- Create Core actor for trader
        local actor, createErr = registry:Create({
            actorId = "actor:dt:merchant:one",
            identitySeed = "seed-merchant-one",
            archetypeID = "trader.general",
            providerLease = { leaseID = "lease:dt:1", provider = "DTAbstract", owner = "DynamicTrading" },
        })
        T.truthy(actor, createErr)

        T.load("DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local Policy = DTCommon.CoreActorPolicy

        local playerModData = { Core_CharacterUUID = "char_alice_1" }
        if CoreActors.PlayerIdentity and CoreActors.PlayerIdentity.RegisterIssuedIdentity then
            CoreActors.PlayerIdentity.RegisterIssuedIdentity("char_alice_1", "alice", { source = "hoom_created" })
        end
        local player = {
            getOnlineID = function() return 12 end,
            getUsername = function() return "alice" end,
            getModData = function() return playerModData end,
        }

        local keys = Policy.PlayerKeys(player)
        T.equal(keys[1], "player:alice:char_alice_1", "canonical player key is primary")
        T.equal(#keys, 1, "legacy aliases must not be emitted when canonical key exists")

        local traderRecord = {
            s = "READY",
            v = 1,
            b = 500,
            ca = {
                actorID = "actor:dt:merchant:one",
                relationshipPricing = true,
                priceBias = 0.0,
            },
        }

        -- Initial pricing context before trade
        local initialPrice = Policy.PriceContext(traderRecord, player)
        T.equal(initialPrice.relationshipModifier, 0.0, "initial modifier is 0")

        -- Record a successful trade event
        local updatedSocial, tradeErr = Policy.RecordTradeEvent(traderRecord, player, {
            requestID = "req-1001",
            totalValue = 150,
            approvalDelta = 10,
            familiarityDelta = 5,
        })
        T.truthy(updatedSocial, tradeErr)

        -- Verify Core actor was updated in registry under canonical key
        local fetchedActor = registry:Get("actor:dt:merchant:one")
        local rel = Social.Get(fetchedActor.social, "player:alice:char_alice_1")
        T.truthy(rel, "relationship found")
        T.equal(rel.approval, 10, "approval delta recorded in Core Social")
        T.equal(rel.familiarity, 5, "familiarity delta recorded in Core Social")
        T.equal(rel.memories[1].id, "dt:trade:req-1001", "trade memory recorded")

        local ext = Social.GetExtension(fetchedActor.social, "player:alice:char_alice_1", "DynamicTrading")
        T.truthy(ext, "DT commercial extension present")
        T.equal(ext.totalTrades, 1, "first trade recorded in extension")
        T.equal(ext.lastTradeValue, 150, "last trade value recorded")

        local fallbackSocial, fallbackErr = Policy.RecordTradeEvent(
            traderRecord,
            player,
            { totalValue = 25 }
        )
        T.truthy(fallbackSocial, fallbackErr)
        local fallbackRel = Social.Get(
            registry:Get("actor:dt:merchant:one").social,
            "player:alice:char_alice_1"
        )
        local lastMem = fallbackRel.memories[#fallbackRel.memories]
        T.equal(
            lastMem.lastEventID or lastMem.id,
            "dt:trade:trade:0:1",
            "request-less trade updates consolidated lastEventID with Kahlua-safe serial"
        )
        T.equal(lastMem.count, 2, "repeated commercial_trade coalesced into single consolidated memory")

        -- New price context reflects the improved relationship!
        local discountedPrice = Policy.PriceContext(traderRecord, player)
        T.truthy(discountedPrice.relationshipModifier > 0, "relationship discount applied after trade")
    end)

    T.test("trading_basket", function()
        -- uses shared kernel T
        local function makeItem(id, fullType, options)
            options = options or {}
            local item = {
                id = tostring(id),
                fullType = fullType,
                favorite = options.favorite == true,
                equipped = options.equipped == true,
                count = options.count or 1,
            }
            function item:getID() return self.id end
            function item:getFullType() return self.fullType end
            function item:getCount() return self.count end
            function item:isFavorite() return self.favorite end
            function item:isEquipped() return self.equipped end
            function item:getModData() return {} end
            function item:getItemContainer() return nil end
            return item
        end

        local physical = {
            items = {
                makeItem("katana-1", "Base.Katana"),
            },
            currency = 20,
        }
        function physical:query(query)
            local result = {}
            for index = 1, #self.items do
                local item = self.items[index]
                local matches = query and query.predicate
                    and query.predicate(item) or false
                if matches then result[#result + 1] = item end
            end
            return result
        end
        function physical:countCurrency() return self.currency end
        function physical:removeCurrency(amount)
            if self.currency < amount then return false, "insufficient_currency" end
            self.currency = self.currency - amount
            local restored = false
            return true, "removed", {
                restore = function()
                    if restored then return true end
                    restored = true
                    self.currency = self.currency + amount
                    return true
                end,
            }
        end
        function physical:add(_, amount)
            self.currency = self.currency + amount
            local added = {}
            for index = 1, amount do
                added[index] = { currency = true, index = index }
            end
            return true, added
        end
        function physical:removeAdded(added)
            self.currency = self.currency - #added
            return true
        end
        function physical:restoreRemoved(details)
            return details and details.restore and details.restore() == true
        end
        function physical:getWeight() return 1 end
        function physical:weightOf() return 1 end
        function physical:canAdd(_, quantity, _, adjustment)
            local available = 100 - self:getWeight() + (adjustment or 0)
            if quantity > available then return false, "destination_capacity" end
            return true
        end
        function physical:iterate()
            local index = 0
            return function()
                index = index + 1
                return self.items[index]
            end
        end

        local stock = {
            counts = { ["Base.Bandage"] = 3 },
            getWeight = function() return 0 end,
            maxWeight = 100,
        }
        function stock:count(fullType) return self.counts[fullType] or 0 end
        function stock:query(fullType)
            local count = self:count(fullType)
            if count < 1 then return {} end
            return { { [2] = count, [6] = 1 } }
        end

        local function removeByIdentity(list, wanted)
            for index = #list, 1, -1 do
                if list[index] == wanted then
                    table.remove(list, index)
                    return true
                end
            end
            return false
        end

        local transferSerial = 0
        local inventoryAPI
        inventoryAPI = {
            failNextBuy = false,
            wrapPhysicalInventory = function() return physical end,
            transfer = function(source, destination, query, quantity)
                transferSerial = transferSerial + 1
                local moved = {}
                if source == physical then
                    local candidates = physical:query(query)
                    if #candidates < quantity then return false, "item_unavailable" end
                    for index = 1, quantity do
                        local item = candidates[index]
                        removeByIdentity(physical.items, item)
                        stock.counts[item.fullType] = stock:count(item.fullType) + 1
                        moved[#moved + 1] = item
                    end
                    local rolledBack = false
                    return true, {
                        rollback = function()
                            if rolledBack then return true end
                            rolledBack = true
                            for index = 1, #moved do
                                physical.items[#physical.items + 1] = moved[index]
                                stock.counts[moved[index].fullType] =
                                    stock:count(moved[index].fullType) - 1
                            end
                            return true
                        end,
                    }
                end
                local fullType = query
                if inventoryAPI.failNextBuy then
                    inventoryAPI.failNextBuy = false
                    return false, "destination_add_failed"
                end
                if stock:count(fullType) < quantity then
                    return false, "insufficient_stock"
                end
                stock.counts[fullType] = stock:count(fullType) - quantity
                for index = 1, quantity do
                    moved[#moved + 1] = makeItem(
                        "buy-" .. tostring(transferSerial) .. "-" .. tostring(index),
                        fullType
                    )
                    physical.items[#physical.items + 1] = moved[index]
                end
                local rolledBack = false
                return true, {
                    rollback = function()
                        if rolledBack then return true end
                        rolledBack = true
                        for index = 1, #moved do
                            removeByIdentity(physical.items, moved[index])
                        end
                        stock.counts[fullType] = stock:count(fullType) + quantity
                        return true
                    end,
                }
            end,
        }

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return inventoryAPI end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return { QUANTITY = 2 } end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] =
            function() return {} end

        local record = { v = 1, b = 100, a = 1 }
        local snapshotCount = 0
        local storageFailSave = false
        PsychopatzCore = {
            RadioDeviceState = {
                FindActivePlayerDevice = function() return {} end,
            },
        }
        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            STATUS_READY = "READY",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {
                IsAuthority = function() return true end,
                LoadInventory = function() return stock end,
                SaveInventory = function()
                    if storageFailSave then return false, "save_failed" end
                    return true
                end,
                Touch = function() return 1 end,
                Transmit = function() return true end,
            },
            TraderSupport = {
                Bounded = function(value)
                    return tostring(value or "")
                end,
            },
            TraderStock = {
                Quote = function(fullType, operation, item)
                    if item and item.fullType ~= fullType then
                        return { ok = false, reason = "item_type_mismatch" }
                    end
                    local unitPrice = operation == "SELL" and 5 or 10
                    if operation == "SELL" and item
                        and item:getID() == "katana-3"
                    then
                        unitPrice = 7
                    elseif operation == "SELL" and item
                        and item:getID() == "katana-4"
                    then
                        unitPrice = 3
                    end
                    return {
                        ok = true,
                        fullType = fullType,
                        operation = operation,
                        unitPrice = unitPrice,
                    }
                end,
                SnapshotItems = function()
                    snapshotCount = snapshotCount + 1
                    return {
                        { fullType = "Base.Bandage", quantity = stock:count("Base.Bandage"), unitPrice = 10, sellPrice = 5 },
                    }
                end,
                SnapshotSellRows = function() return {} end,
                SaveAndTransmit = function() end,
                EncodeItem = function() return { fullType = "Base.Money" } end,
            },
            TraderService = {
                GetRecord = function() return record end,
                Get = function(_, traderID)
                    return {
                        traderID = traderID,
                        stockVersion = record.v,
                        budget = record.b,
                    }
                end,
            },
        }

        local allowNearbyTrade = true
        DTCommon.Integrations = {
            ApplyCapacity = function() return nil, nil, "unhandled" end,
            ResolveDisplayName = function() return nil, "unhandled" end,
            ValidateTraderAccess = function(_, _, mode)
                if allowNearbyTrade and mode == "nearby" then
                    return true, true, nil
                end
                return false, false, "nearby_access_unavailable"
            end,
        }
        local Service = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderService.lua"
        )
        local player = {
            getInventory = function() return {} end,
            getOnlineID = function() return 12 end,
        }

        local result = Service.ExecuteTradeBasket(player, {
            requestID = "basket-1",
            traderID = "trader-kestrel",
            observedStockVersion = 1,
            buyRows = {
                { fullType = "Base.Bandage", quantity = 2 },
            },
            sellRows = {
                { fullType = "Base.Katana", quantity = 1, itemIDs = { "katana-1" } },
            },
        })
        T.truthy(result.accepted, "mixed basket accepted")
        T.equal(result.buyTotal, 20, "mixed basket buy total")
        T.equal(result.sellTotal, 5, "mixed basket sell total")
        T.equal(result.totalValue, 15, "mixed basket net total")
        T.equal(record.b, 115, "trader budget conservation")
        T.equal(record.v, 2, "stock version increments once")
        T.equal(physical.currency, 5, "player currency netting")
        T.equal(#physical.items, 2, "player item transfer")
        T.equal(stock:count("Base.Bandage"), 1, "stock item transfer")
        T.equal(stock:count("Base.Katana"), 1, "sold item enters stock")

        physical.items[#physical.items + 1] = makeItem("katana-3", "Base.Katana")
        physical.items[#physical.items + 1] = makeItem("katana-4", "Base.Katana")
        local sameType = Service.ExecuteTradeBasket(player, {
            requestID = "basket-same-type",
            traderID = "trader-kestrel",
            observedStockVersion = 2,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1, itemIDs = { "katana-3" } },
                { fullType = "Base.Katana", quantity = 1, itemIDs = { "katana-4" } },
            },
        })
        T.truthy(sameType.accepted,
            "same full type with distinct instance quotes accepted")
        T.equal(sameType.sellTotal, 10,
            "same full type rows preserve concrete MarketSense quotes")
        T.equal(sameType.totalValue, -10, "sell-only basket has negative net total")
        T.equal(physical.currency, 15, "sell-only basket credits player")
        T.equal(record.b, 105, "sell-only basket debits trader budget")
        T.equal(record.v, 3, "second basket increments stock version once")
        T.equal(stock:count("Base.Katana"), 3,
            "both same-type identities enter stock")

        local duplicate = Service.ExecuteTradeBasket(player, {
            requestID = "basket-1",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {
                { fullType = "Base.Bandage", quantity = 1 },
            },
            sellRows = {},
        })
        T.equal(duplicate.reason, "duplicate_request", "replay is rejected")
        T.equal(record.v, 3, "replay leaves version unchanged")
        T.equal(record.b, 105, "replay leaves budget unchanged")

        local stale = Service.ExecuteTradeBasket(player, {
            requestID = "basket-stale",
            traderID = "trader-kestrel",
            observedStockVersion = 1,
            buyRows = {
                { fullType = "Base.Bandage", quantity = 1 },
            },
            sellRows = {},
        })
        T.equal(stale.reason, "stale_stock", "stale version is rejected")

        physical.items[#physical.items + 1] = makeItem(
            "katana-favorite", "Base.Katana", { favorite = true }
        )
        local protected = Service.ExecuteTradeBasket(player, {
            requestID = "basket-protected",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1, itemIDs = { "katana-favorite" } },
            },
        })
        T.equal(protected.reason, "favorite", "protected item is rejected")
        T.equal(record.v, 3, "protected rejection leaves version unchanged")

        physical.items[#physical.items + 1] = makeItem("katana-2", "Base.Katana")
        inventoryAPI.failNextBuy = true
        local beforeCurrency = physical.currency
        local beforeBudget = record.b
        local rollback = Service.ExecuteTradeBasket(player, {
            requestID = "basket-rollback",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {
                { fullType = "Base.Bandage", quantity = 1 },
            },
            sellRows = {
                { fullType = "Base.Katana", quantity = 1, itemIDs = { "katana-2" } },
            },
        })
        T.equal(rollback.reason, "transfer_failed", "later transfer failure is reported")
        T.equal(physical.currency, beforeCurrency, "rollback restores currency")
        T.equal(record.b, beforeBudget, "rollback restores trader budget")
        T.equal(record.v, 3, "rollback restores stock version")
        T.equal(stock:count("Base.Bandage"), 1, "rollback restores buy stock")
        T.equal(#physical:query({ predicate = function(item)
            return item:getID() == "katana-2"
        end }), 1, "rollback restores sold item identity")

        physical.items[#physical.items + 1] = makeItem("katana-save", "Base.Katana")
        local beforeSaveFailureCurrency = physical.currency
        local beforeSaveFailureBudget = record.b
        storageFailSave = true
        local saveFailure = Service.ExecuteTradeBasket(player, {
            requestID = "basket-save-failure",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1,
                    itemIDs = { "katana-save" } },
            },
        })
        storageFailSave = false
        T.equal(saveFailure.reason, "save_failed", "save failure is reported")
        T.equal(physical.currency, beforeSaveFailureCurrency,
            "save failure removes credited currency")
        T.equal(record.b, beforeSaveFailureBudget,
            "save failure restores trader budget")
        T.equal(record.v, 3, "save failure restores stock version")
        T.equal(stock:count("Base.Katana"), 3,
            "save failure restores stock item")
        T.equal(#physical:query({ predicate = function(item)
            return item:getID() == "katana-save"
        end }), 1, "save failure restores sold identity")

        local noMoneyBeforeCurrency = physical.currency
        physical.currency = 0
        local noMoney = Service.ExecuteTradeBasket(player, {
            requestID = "basket-no-money",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(noMoney.reason, "insufficient_money", "insufficient funds rejected")
        T.equal(physical.currency, 0, "insufficient funds do not mutate currency")
        physical.currency = noMoneyBeforeCurrency

        local beforeBudgetReject = record.b
        record.b = 0
        local noBudget = Service.ExecuteTradeBasket(player, {
            requestID = "basket-no-budget",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1,
                    itemIDs = { "katana-save" } },
            },
        })
        T.equal(noBudget.reason, "trader_budget_exhausted", "budget rejection")
        T.equal(record.b, 0, "budget rejection leaves budget unchanged")
        T.equal(#physical:query({ predicate = function(item)
            return item:getID() == "katana-save"
        end }), 1, "budget rejection leaves item unchanged")
        record.b = beforeBudgetReject

        local staleQuote = Service.ExecuteTradeBasket(player, {
            requestID = "basket-stale-quote",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            observedQuoteRevision = 2,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(staleQuote.reason, "stale_quote", "stale quote is rejected")

        DTCommon.MarketPricing = {
            BuildContext = function()
                return {
                    relationshipModifier = 0,
                    marketRevision = 7,
                    quoteContextRevision = "7:none",
                }
            end,
            IsCurrent = function() return true end,
        }
        local staleMarket = Service.ExecuteTradeBasket(player, {
            requestID = "basket-stale-market",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            observedMarketRevision = 6,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(staleMarket.reason, "stale_market",
            "market revision invalidates an old basket quote")
        T.equal(record.v, 3, "stale market leaves stock version unchanged")

        physical.items[#physical.items + 1] = makeItem(
            "katana-stack", "Base.Katana", { count = 5 })
        local stacked = Service.ExecuteTradeBasket(player, {
            requestID = "basket-stacked",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1,
                    itemIDs = { "katana-stack" } },
            },
        })
        T.equal(stacked.reason, "partial_stack_unsupported", "counted stack rejected")
        T.equal(#physical:query({ predicate = function(item)
            return item:getID() == "katana-stack"
        end }), 1, "counted stack remains in inventory")

        physical.items[#physical.items + 1] = makeItem(
            "katana-equipped", "Base.Katana", { equipped = true })
        local equipped = Service.ExecuteTradeBasket(player, {
            requestID = "basket-equipped",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = {},
            sellRows = {
                { fullType = "Base.Katana", quantity = 1,
                    itemIDs = { "katana-equipped" } },
            },
        })
        T.equal(equipped.reason, "equipped", "equipped item rejected")

        physical.items[#physical.items + 1] = makeItem("katana-capacity", "Base.Katana")
        physical.canAdd = function(_, quantity)
            return false, "destination_capacity"
        end
        local capacity = Service.ExecuteTradeBasket(player, {
            requestID = "basket-capacity",
            traderID = "trader-kestrel",
            observedStockVersion = 3,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(capacity.reason, "destination_capacity",
            "destination capacity rejected before settlement")
        T.equal(record.v, 3, "capacity rejection leaves version unchanged")
        physical.canAdd = function(_, quantity, _, adjustment)
            local available = 100 - physical:getWeight() + (adjustment or 0)
            if quantity > available then return false, "destination_capacity" end
            return true
        end

        T.truthy(snapshotCount > 0, "accepted trade refreshes snapshot")
        PsychopatzCore.RadioDeviceState.FindActivePlayerDevice = function() return nil end
        local deniedTalk, deniedTalkReason = Service.ValidateTalkAccess(player, "trader-kestrel", "radio")
        T.falsy(deniedTalk, "abstract radio Talk requires an active radio")
        T.equal(deniedTalkReason, "radio_required",
            "abstract radio Talk reports the device denial")
        allowNearbyTrade = false
        PsychopatzCore.RadioDeviceState.FindActivePlayerDevice = function() return { id = "radio" } end
        local deniedTrade, deniedTradeReason = Service.Snapshot("trader-kestrel", player)
        T.falsy(deniedTrade, "abstract trade Snapshot must reject remote radio access")
        T.equal(deniedTradeReason, "nearby_access_unavailable",
            "abstract trade Snapshot requires proximity")
    end)

    T.test("trading_price_adapter", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {},
            TraderSupport = {},
            TraderStock = {},
        }

        MarketSense = {
            GetPriceDetails = function(fullType)
                if fullType == "Base.Unknown" then return nil end
                if fullType == "Base.Zero" then return { price = 0 } end
                return { price = 451 }
            end,
            GetPriceDetailsForInstance = function(_, item)
                return { price = item and item.condition }
            end,
        }

        local Stock = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderStock.lua"
        )

        local buy = Stock.Quote("Base.Katana", "BUY")
        T.truthy(buy.ok, "definition quote is available")
        T.equal(buy.unitPrice, 451, "buy uses the integer intrinsic price")

        local sell = Stock.Quote("Base.Katana", "SELL")
        T.truthy(sell.ok, "definition sell quote is available")
        T.equal(sell.unitPrice, 225, "sell applies one deterministic half-price floor")

        local worn = Stock.Quote("Base.Katana", "SELL", { condition = 301 })
        local damaged = Stock.Quote("Base.Katana", "SELL", { condition = 101 })
        T.equal(worn.unitPrice, 150, "instance condition affects sell quote")
        T.equal(damaged.unitPrice, 50, "instance quote is not a pristine definition quote")

        local missing = Stock.Quote("Base.Unknown", "BUY")
        T.falsy(missing.ok, "missing MarketSense price is unavailable")
        T.equal(missing.reason, "price_details_unavailable", "missing price reason")

        local zero = Stock.Quote("Base.Zero", "BUY")
        T.falsy(zero.ok, "zero MarketSense price is unavailable")
        T.equal(zero.reason, "price_unavailable", "zero price reason")

        local currency = Stock.Quote("Base.Money", "BUY")
        T.falsy(currency.ok, "settlement currency is not merchandise")
        T.equal(currency.reason, "currency_not_tradeable", "currency rejection reason")
    end)

    T.test("trading_stock_seed_bounded_catalog", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local stores = {}
        local inventoryAPI = {
            createVirtualInventory = function()
                local store = { records = {} }
                function store:add(record)
                    self.records[#self.records + 1] = record
                    return true
                end
                stores[#stores + 1] = store
                return store
            end,
            encodeItem = function(item, quantity)
                return {
                    fullType = item.fullType,
                    quantity = quantity,
                }
            end,
        }
        package.preload[
            "PsychopatzCore/Inventory/PsychopatzInventory"
        ] = function()
            return inventoryAPI
        end

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {
                { fullType = "Base.Item0001", quantity = 2 },
                { fullType = "Base.Item0002", quantity = 2 },
            },
            Storage = {},
            TraderSupport = {
                PositiveInteger = function(value, minimum, maximum)
                    value = math.floor(tonumber(value) or minimum)
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            TraderStock = {},
        }

        local known = {}
        for index = 1, 4412 do
            local prefix = index == 4300 and "WorkshopMod." or "Base."
            local fullType = prefix .. "Item" .. string.format("%04d", index)
            known[fullType] = {
                fullType = fullType,
                moduleName = prefix == "Base." and "Base" or "WorkshopMod",
                sourceModId = prefix == "Base." and "Vanilla" or "WorkshopMod",
                category = "Misc",
                primary = "Misc",
                availability = {
                    status = "obtainable",
                    obtainable = true,
                },
            }
        end

        local MarketSenseStub = require "tests/support/market_sense_stub"
        local priceCalls = 0
        MarketSense = MarketSenseStub.New(known, {
            getPriceDetails = function()
                priceCalls = priceCalls + 1
                return { price = 100 }
            end,
        })

        InventoryItemFactory = {
            CreateItem = function(fullType)
                return { fullType = fullType }
            end,
        }

        DTCommon.MarketSenseGateway = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_MarketSenseGateway.lua"
        )
        DTCommon.StockGenerator = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_StockGenerator.lua"
        )
        local Stock = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderStock.lua"
        )

        local first = Stock.New()
        T.equal(#first.records, 18,
            "first trader did not seed bounded 18-slot stock")
        T.equal(MarketSense._allKnownCalls, 0,
            "first trader requested forbidden full MarketSense catalog")
        T.truthy(MarketSense._queryCalls <= 3,
            "first trader exceeded bounded canonical query count")
        T.truthy(priceCalls <= 18,
            "first trader priced more items than initial stock limit")

        local foundBeyondFormerCap = false
        for _, record in ipairs(first.records) do
            if record.fullType == "WorkshopMod.Item4300" then
                foundBeyondFormerCap = true
                break
            end
        end
        T.truthy(foundBeyondFormerCap,
            "eligible modded item beyond former 4096 boundary was excluded")

        local firstPriceCalls = priceCalls
        local firstQueryCalls = MarketSense._queryCalls

        local second = Stock.New()
        T.equal(#second.records, 18,
            "second trader did not seed bounded 18-slot stock")
        T.equal(MarketSense._allKnownCalls, 0,
            "second trader requested forbidden full MarketSense catalog")
        T.truthy(MarketSense._queryCalls - firstQueryCalls <= 3,
            "second trader exceeded bounded canonical query count")
        T.truthy(priceCalls - firstPriceCalls <= 18,
            "second trader repriced the MarketSense universe")
        T.falsy(DTCommon.MarketSenseGateway.Diagnostics().persistentUniverseState,
            "DT gateway unexpectedly owns persistent catalog state")
    end)

    T.test("trading_stock_seed", function()
        -- uses shared kernel T
        local store = { records = {} }
        function store:add(record)
            self.records[#self.records + 1] = record
            return true
        end

        local inventoryAPI = {
            createVirtualInventory = function() return store end,
            encodeItem = function(item, quantity)
                return { fullType = item.fullType, quantity = quantity }
            end,
        }
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return inventoryAPI end

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {},
            TraderSupport = {
                PositiveInteger = function(value, minimum, maximum)
                    value = math.floor(tonumber(value) or minimum)
                    return math.max(minimum, math.min(maximum, value))
                end,
            },
            TraderStock = {},
        }

        local MarketSenseStub = require "tests/support/market_sense_stub"
        local definitionRequests = 0
        MarketSense = MarketSenseStub.New({
            ["Base.Bandage"] = {
                fullType = "Base.Bandage",
                category = "Medical",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
            ["WorkshopMod.RareThing"] = {
                fullType = "WorkshopMod.RareThing",
                sourceModId = "WorkshopMod",
                category = "Tool",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
            ["WorkshopMod.Unavailable"] = {
                fullType = "WorkshopMod.Unavailable",
                sourceModId = "WorkshopMod",
                category = "Tool",
                availability = { status = "not_obtainable", obtainable = false },
                price = 100,
            },
            ["Base.Money"] = {
                fullType = "Base.Money",
                category = "Currency",
                availability = { status = "obtainable", obtainable = true },
                price = 1,
            },
        }, {
            getPriceDetails = function(fullType)
                definitionRequests = definitionRequests + 1
                return { price = 100 }
            end,
        })


        InventoryItemFactory = {
            CreateItem = function(fullType) return { fullType = fullType } end,
        }

        DTCommon.MarketSenseGateway = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_MarketSenseGateway.lua"
        )
        DTCommon.StockGenerator = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_StockGenerator.lua"
        )
        local Stock = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderStock.lua"
        )

        local seeded = Stock.New()
        T.equal(seeded, store, "stock seed uses one Core virtual inventory")
        T.equal(#store.records, 3,
            "seed is bounded and includes eligible vanilla plus Workshop candidates")
        local seededByType = {}
        for _, rec in ipairs(store.records) do
            seededByType[rec.fullType] = rec.quantity
        end
        T.truthy(seededByType["Base.Bandage"] ~= nil,
            "eligible vanilla medical item seeded from MarketSense")
        T.truthy(seededByType["Base.CannedBeans"] ~= nil,
            "eligible vanilla food item seeded from MarketSense")
        T.equal(seededByType["WorkshopMod.RareThing"], 1,
            "eligible Workshop item is seeded without DT registration")
        T.equal(seededByType["WorkshopMod.Unavailable"], nil,
            "unobtainable Workshop item excluded")
        T.equal(seededByType["Base.Money"], nil,
            "currency excluded from seeded stock")
        T.equal(definitionRequests, 3,
            "only eligible non-currency candidates are valued")
    end)

    T.test("world_event_projection", function()
        -- uses shared kernel T
        T.addPackagePaths()

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return {} end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] =
            function() return {} end

        local modData = {}
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }

        DTCommon = {}
        DTLive = {}
        PsychopatzCore = {
            RuntimeRole = {
                AllowsServerCode = function() return true end,
            },
        }

        local ScopedWorldEvents = require
            "PsychopatzCore/WorldEvents/PsychopatzScopedWorldEvents"
        PsychopatzCore.ScopedWorldEvents = ScopedWorldEvents
        ScopedWorldEvents.Reset()

        local SurvivorWorld = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        local worldRegistry = assert(SurvivorWorld.ActivateRuntime({ worldSeed = 101 }))

        assert(worldRegistry:UpsertFaction({
            id = "faction_traders",
            name = "Traders",
            archetypeID = "trader",
        }))
        assert(worldRegistry:UpsertCommunity({
            id = "comm_rosewood",
            factionID = "faction_traders",
            name = "Rosewood Haven",
            regionID = "region_south",
            home = { x = 8000, y = 11500, z = 0, radius = 30 },
        }))
        assert(worldRegistry:UpsertCommunity({
            id = "comm_muldraugh",
            factionID = "faction_traders",
            name = "Muldraugh Outpost",
            regionID = "region_central",
            home = { x = 10600, y = 10000, z = 0, radius = 30 },
        }))
        assert(worldRegistry:UpsertCommunity({
            id = "comm_westpoint",
            factionID = "faction_traders",
            name = "West Point Camp",
            regionID = "region_north",
            home = { x = 11900, y = 6900, z = 0, radius = 30 },
        }))

        T.load("DTCommon", "shared", "DTCommon/DTCommon_Constants.lua")
        DTCommon.MarketSchema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        for _, m in ipairs({
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Definitions/MarketProfiles/CoreProfiles",
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
        }) do
            package.loaded[m] = nil
        end
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        DTCommon.Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        DTCommon.SettlementDirectory = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementDirectory.lua")
        T.load("DTCommon", "server", "DTCommon/DTCommon_CoreSettlementDirectoryProvider.lua")
        DTCommon.CoreActorPolicy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketEvents = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.SettlementMarket = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEventProducer = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventProducer.lua")

        DTCommon.MarketSenseGateway = {
            Get = function(fullType)
                if fullType == "Base.CannedBeans" then
                    return { fullType = fullType, category = "Food" }
                end
                if fullType == "Base.Pistol" then
                    return { fullType = fullType, category = "Weapon" }
                end
                if fullType == "Base.Bandage" then
                    return { fullType = fullType, category = "Medical" }
                end
                return nil
            end,
        }
        MarketSense = {
            GetPriceDetails = function() return { price = 100 } end,
            GetPriceDetailsForInstance = function() return { price = 100 } end,
        }

        local Pricing = T.load("DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        local Stock = T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        local Projection = T.load(
            "DTLive", "shared", "DTLive/DTLive_WorldEventProjection.lua")
        local Mobility = T.load(
            "DTLive", "server", "DTLive/DTLive_CommercialMobility.lua")

        -- 1. regionID flows through DTCommon_CoreSettlementDirectoryProvider
        local rosewood = DTCommon.SettlementDirectory.Get("comm_rosewood")
        T.truthy(rosewood, "Core settlement descriptor resolves via Directory")
        T.equal(rosewood.regionID, "region_south",
            "regionID flows through DTCommon_CoreSettlementDirectoryProvider")

        local listed = DTCommon.SettlementDirectory.List()
        local listedRosewood
        for index = 1, #listed do
            if listed[index].settlementID == "comm_rosewood" then
                listedRosewood = listed[index]
                break
            end
        end
        T.truthy(listedRosewood, "comm_rosewood appears in Directory.List()")
        T.equal(listedRosewood.regionID, "region_south",
            "regionID flows through Directory.List()")

        -- Seed baseline markets for settlements
        T.truthy(DTCommon.SettlementMarket.GetOrCreate("comm_rosewood", "default"))
        T.truthy(DTCommon.SettlementMarket.GetOrCreate("comm_muldraugh", "default"))
        T.truthy(DTCommon.SettlementMarket.GetOrCreate("comm_westpoint", "default"))

        local rosewoodRecord = {
            g = "faction_traders",
            ca = DTCommon.CoreActorPolicy.New({ currentSettlementID = "comm_rosewood" }),
        }
        local muldraughRecord = {
            g = "faction_traders",
            ca = DTCommon.CoreActorPolicy.New({ currentSettlementID = "comm_muldraugh" }),
        }

        local baselinePrice = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(rosewoodRecord, nil, { now = 10 })
        ).unitPrice

        -- 2. food_crisis projects into DTCommon.MarketEvents under hoomans-world-event:
        --    with lower Food supply & higher price pressure (region-scoped via regionID)
        assert(ScopedWorldEvents.Register({
            eventID = "ev_south_food_crisis",
            eventType = "food_crisis",
            scope = "region",
            scopeID = "region_south",
            startsAt = 5,
            endsAt = 50,
            severity = 0.8,
            source = "hoomans-world-event",
            effects = {
                foodAvailabilityPressure = 0.8,
                tradeScarcity = 0.3,
            },
        }))

        local projectedFood = DTCommon.MarketEvents.Get("hoomans-world-event:ev_south_food_crisis")
        T.truthy(projectedFood, "food_crisis projected under hoomans-world-event: prefix")
        T.equal(projectedFood.scope.kind, "region", "region scope preserved on projection")
        T.equal(projectedFood.scope.id, "region_south", "region scopeID preserved on projection")

        local rosewoodFoodCtx = Pricing.GetItemContext(
            "Base.CannedBeans", Pricing.BuildContext(rosewoodRecord, nil, { now = 10 }))
        local muldraughFoodCtx = Pricing.GetItemContext(
            "Base.CannedBeans", Pricing.BuildContext(muldraughRecord, nil, { now = 10 }))
        local crisisPrice = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(rosewoodRecord, nil, { now = 10 })
        ).unitPrice

        T.truthy(rosewoodFoodCtx.effectiveSupply < rosewoodFoodCtx.marketSupply,
            "food_crisis lowers effective Food supply in affected region")
        T.truthy(rosewoodFoodCtx.effectiveDemand > rosewoodFoodCtx.marketDemand,
            "food_crisis raises effective Food demand in affected region")
        T.truthy(crisisPrice > baselinePrice,
            "food_crisis raises Food price pressure in affected region")
        T.equal(muldraughFoodCtx.activeEventCount, 0,
            "region-scoped food_crisis does not leak to other regions")

        -- 2b. agricultural_surplus lowers price pressure and raises Food supply
        assert(ScopedWorldEvents.Register({
            eventID = "ev_central_surplus",
            eventType = "agricultural_surplus",
            scope = "region",
            scopeID = "region_central",
            startsAt = 5,
            endsAt = 50,
            severity = 0.6,
            source = "hoomans-world-event",
            effects = {
                foodAvailabilityPressure = -0.7,
            },
        }))
        local surplusFoodCtx = Pricing.GetItemContext(
            "Base.CannedBeans", Pricing.BuildContext(muldraughRecord, nil, { now = 10 }))
        local surplusPrice = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(muldraughRecord, nil, { now = 10 })
        ).unitPrice
        T.truthy(surplusFoodCtx.effectiveSupply > surplusFoodCtx.marketSupply,
            "agricultural_surplus raises effective Food supply")
        T.truthy(surplusPrice < baselinePrice,
            "agricultural_surplus lowers Food price pressure")

        -- 3. bandit_bonanza projects caravanRisk penalty into DTLive_CommercialMobility.OpportunityScore
        local baselineMobilityScore = Mobility.OpportunityScore(
            { id = "faction_other", archetypeID = "trader" },
            { communityID = "comm_westpoint" },
            { at = 10 }
        )

        assert(ScopedWorldEvents.Register({
            eventID = "ev_north_bandit_bonanza",
            eventType = "bandit_bonanza",
            scope = "region",
            scopeID = "region_north",
            startsAt = 5,
            endsAt = 50,
            severity = 0.85,
            source = "hoomans-world-event",
            effects = {
                hostileActivityMultiplier = 2.0,
                caravanRisk = 0.9,
                travelRisk = 0.7,
            },
        }))

        local projectedBandit = DTCommon.MarketEvents.Get(
            "hoomans-world-event:ev_north_bandit_bonanza")
        T.truthy(projectedBandit, "bandit_bonanza projected under hoomans-world-event:")

        local banditMobilityScore = Mobility.OpportunityScore(
            { id = "faction_other", archetypeID = "trader" },
            { communityID = "comm_westpoint" },
            { at = 10 }
        )
        T.truthy(banditMobilityScore < baselineMobilityScore,
            "bandit_bonanza caravanRisk reduces CommercialMobility.OpportunityScore")

        -- 4. local_area event affects ONLY its pre-resolved affectedSettlements
        local directoryListCalls = 0
        local originalDirectoryList = DTCommon.SettlementDirectory.List
        DTCommon.SettlementDirectory.List = function(...)
            directoryListCalls = directoryListCalls + 1
            return originalDirectoryList(...)
        end

        assert(ScopedWorldEvents.Register({
            eventID = "ev_local_bridge_ambush",
            eventType = "trade_disruption",
            scope = "local_area",
            scopeID = "area_muldraugh_road",
            startsAt = 5,
            endsAt = 50,
            severity = 0.7,
            source = "hoomans-world-event",
            affectedSettlements = { "comm_muldraugh" },
            effects = {
                tradeScarcity = 0.5,
                travelRisk = 0.4,
            },
        }))

        T.equal(directoryListCalls, 0,
            "local_area projection never scans SettlementDirectory.List()")

        local muldraughLocalEvents = DTCommon.MarketEvents.ListActive(
            "comm_muldraugh", muldraughRecord, { now = 10 })
        local rosewoodLocalEvents = DTCommon.MarketEvents.ListActive(
            "comm_rosewood", rosewoodRecord, { now = 10 })

        local foundLocalOnMuldraugh = false
        local foundLocalOnRosewood = false
        for index = 1, #muldraughLocalEvents do
            if string.find(muldraughLocalEvents[index].eventID, "ev_local_bridge_ambush", 1, true) then
                foundLocalOnMuldraugh = true
            end
        end
        for index = 1, #rosewoodLocalEvents do
            if string.find(rosewoodLocalEvents[index].eventID, "ev_local_bridge_ambush", 1, true) then
                foundLocalOnRosewood = true
            end
        end
        T.truthy(foundLocalOnMuldraugh,
            "local_area event affects its pre-resolved affectedSettlements")
        T.falsy(foundLocalOnRosewood,
            "local_area event does NOT affect unrelated settlements")

        DTCommon.SettlementDirectory.List = originalDirectoryList

        -- 5. Expired event cleanly removes its DT MarketEvent projection
        local prunedCount = ScopedWorldEvents.PruneExpired(60)
        T.truthy(prunedCount >= 4, "ScopedWorldEvents expired active events at t=60")

        local removedFood, removedFoodErr = DTCommon.MarketEvents.Get(
            "hoomans-world-event:ev_south_food_crisis")
        T.falsy(removedFood, "expired food_crisis removed from DT MarketEvents")
        T.equal(removedFoodErr, "event_not_found", "expired event returns event_not_found")

        local removedBandit = DTCommon.MarketEvents.Get(
            "hoomans-world-event:ev_north_bandit_bonanza")
        T.falsy(removedBandit, "expired bandit_bonanza removed from DT MarketEvents")

        local postExpiryScore = Mobility.OpportunityScore(
            { id = "faction_other", archetypeID = "trader" },
            { communityID = "comm_westpoint" },
            { at = 60 }
        )
        T.equal(postExpiryScore, baselineMobilityScore,
            "CommercialMobility.OpportunityScore recovers cleanly after event expiry")

        -- 6. DT market-native dt-market: events do NOT feed back recursively
        local coreCountBefore = ScopedWorldEvents.GetStats().activeCount
        local shifted = DTCommon.SettlementMarket.ApplyDelta("comm_rosewood", {
            categories = {
                Food = { supplyDelta = -0.35, demandDelta = 0.35 },
            },
        }, { now = 70 })
        T.truthy(shifted, "settlement market shifted to trigger native producer")
        local producerResult = DTCommon.MarketEventProducer.EvaluateSettlement("comm_rosewood", { now = 70 })
        T.truthy(producerResult and producerResult.changed and producerResult.created[1],
            "DT MarketEventProducer generated canonical dt-market: event")
        T.equal(string.sub(producerResult.created[1], 1, 10), "dt-market:",
            "native event uses canonical dt-market: prefix")

        local coreCountAfter = ScopedWorldEvents.GetStats().activeCount
        T.equal(coreCountAfter, coreCountBefore,
            "DT market-native event NEVER registers back into ScopedWorldEvents")

        -- Even if an external caller registers a dt-market: event in Core,
        -- projection ignores it cleanly.
        assert(ScopedWorldEvents.Register({
            eventID = "dt-market:loopback_guard",
            eventType = "category_shortage",
            scope = "settlement",
            scopeID = "comm_rosewood",
            startsAt = 70,
            endsAt = 80,
            source = "dt-market",
            effects = { foodAvailabilityPressure = 0.5 },
        }))
        local loopProjected = DTCommon.MarketEvents.Get(
            "hoomans-world-event:dt-market:loopback_guard")
        T.falsy(loopProjected,
            "projection ignores dt-market source and prefix")

        Projection.Unsubscribe()
    end)
end)

return T.finish("market_economy.market_pricing_stock")
