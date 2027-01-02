-- Domain test suite: settlement_logistics/settlement_lifecycle_and_context (4 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("settlement_logistics.settlement_lifecycle_and_context", function()
    local function loadMarketProfiles()
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketProfileRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketProfiles/CoreProfiles"] = nil
        local Profiles = require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        return Profiles
    end

    local function loadMarketEventRegistry()
        T.addPackagePaths()
        for _, m in ipairs({
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
        }) do
            package.loaded[m] = nil
        end
        local Reg = require("DTCommon/Registries/MarketEventRegistry")
        require("DTCommon/Definitions/MarketEvents/ItemGlut")
        require("DTCommon/Definitions/MarketEvents/ItemShortage")
        require("DTCommon/Definitions/MarketEvents/CategoryShortage")
        require("DTCommon/Definitions/MarketEvents/CategorySurplus")
        require("DTCommon/Definitions/MarketEvents/TradeWindfall")
        return Reg
    end

    T.test("m9d_no_fixture_lifecycle", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.CannedBeans",
            [2] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.CannedBeans"] = 1,
            ["Base.Unrelated"] = 2,
        }

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            local index
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end

            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local record = self.rows[cursor]
                    return record and cloneRecord(record) or nil
                end
            end

            function store:count(fullType)
                local typeID = ID_BY_TYPE[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end

            function store:remove(fullType, quantity)
                local typeID = ID_BY_TYPE[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                local record
                local take
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end

            return store
        end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local authority = true
        local currentTime = 10
        local modData = {}
        local travelStarts = 0
        local sourceFaction
        local targetFaction
        local community
        local npcRecord
        local radioProvider

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
                end
                return { rows = rows }
            end,
            deserialize = function(payload)
                return newStore(payload and payload.rows or {})
            end,
        }
        Inventory.createVirtualInventory = function() return newStore() end

        DTCommon = {
            MODDATA_KEY = "DTCommon.Traders",
            MARKET_MODDATA_KEY = "DTCommon.SettlementMarkets",
            EVENT_MODDATA_KEY = "DTCommon.MarketEvents",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {},
            DEFAULT_TRADER_NAME = "Caravan Trader",
            DEFAULT_TRADER_ROLE = "trader",
            DEFAULT_CARAVAN_ID = "debug_caravan",
            STATUS_READY = "READY",
            T = function(_, fallback) return fallback end,
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }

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
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        })


        community = {
            id = "community_m9d_farm",
            factionID = "faction_m9d_target",
            name = "M9D Farm",
            mode = "settled",
            status = "active",
            siteID = "site_m9d_farm",
            capacity = { population = 12 },
            memberIDs = {},
        }
        targetFaction = {
            id = "faction_m9d_target",
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            playerMemberKeys = { player_one = true },
            memberIDs = {},
        }
        sourceFaction = {
            id = "faction_m9d_caravan",
            status = "active",
            archetypeID = "trader",
            tags = { dynamicTrading = true, mobileGroup = true },
            mobile = { active = true },
            memberIDs = { npc_m9d_merchant = true },
        }
        npcRecord = {
            id = "npc_m9d_merchant",
            alive = true,
            getX = function() return 0 end,
            getY = function() return 0 end,
            isDead = function() return false end,
            hostility = { attackPlayers = false },
            affiliation = {
                factionID = sourceFaction.id,
                role = "trader",
                rank = "member",
                membershipStatus = "member",
            },
        }

        PH = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
            },
            DirectorConfig = {
                MOBILE_SETTLEMENT_VISIT_HOURS = 12,
                MOBILE_SETTLEMENT_AI_JOIN_CHANCE = 0,
            },
            Registry = {
                Get = function(id)
                    return tostring(id) == npcRecord.id and npcRecord or nil
                end,
                GetLiveZombie = function(id)
                    return tostring(id) == npcRecord.id and npcRecord or nil
                end,
            },
            Communities = {
                Get = function(id)
                    return tostring(id) == community.id and copy(community) or nil
                end,
                GetForFaction = function(id)
                    if tostring(id) == targetFaction.id then
                        return { copy(community) }
                    end
                    return {}
                end,
            },
            Factions = {
                Get = function(id)
                    if tostring(id) == sourceFaction.id then return sourceFaction end
                    if tostring(id) == targetFaction.id then return targetFaction end
                    return nil
                end,
                GetRelation = function() return nil end,
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
                GetNPCAffiliation = function(id)
                    return tostring(id) == npcRecord.id
                        and npcRecord.affiliation or nil
                end,
                UpdateMobileGroup = function(id, patch)
                    local faction = id == sourceFaction.id and sourceFaction or nil
                    if not faction then return false, "faction_not_found" end
                    for key, value in pairs(patch or {}) do
                        faction.mobile[key] = copy(value)
                    end
                    return true, "updated", copy(faction.mobile)
                end,
            },
            HoomansWorldView = { Registry = { encounters = {} } },
            Travel = { Arrivals = { StrictActionTypes = {} } },
            API = {
                Travel = {
                    RegisterArrivalHandler = function() return true end,
                    Start = function()
                        travelStarts = travelStarts + 1
                        return nil, "not_used_by_normal_arrival"
                    end,
                },
            },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return currentTime end }
        end
        function getSpecificPlayer()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
            }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()

        DTCommon.TraderSupport = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.CoreActorPolicy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSenseGateway = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEvents = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEventRegistry = loadMarketEventRegistry()
        DTCommon.MarketEventProducer = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventProducer.lua")
        DTCommon.MarketEventPresentation = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")
        DTCommon.MarketPricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected dependency while loading stock: " .. tostring(moduleName))
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            if not typeID then return nil, "item_type_unavailable" end
            return { [1] = typeID, [2] = quantity }
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "PsychopatzCore/Economy/PC_Currency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected dependency while loading service: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected dependency while loading exchange: " .. tostring(moduleName))
        end
        DTCommon.SettlementExchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire

        local traderID, record = DTCommon.TraderService.Create({
            traderID = "dt_" .. sourceFaction.id,
            caravanID = "caravan_m9d",
            budget = 200,
            abstractAccessEnabled = false,
        })
        T.truthy(traderID, "bound trader fixture exists")
        T.truthy(DTCommon.TraderService.BindFaction(
            traderID,
            sourceFaction.id,
            npcRecord.id,
            { npcRecord.id }
        ), "bound trader fixture uses the Hoomans faction")
        DTCommon.CoreActorPolicy.Bind(record, "actor_m9d", {
            provider = "DTLive",
            providerState = "materialized",
            providerBodyID = npcRecord.id,
            providerLeaseID = "lease_m9d",
            providerRevision = 1,
        })
        local stock = DTCommon.Storage.LoadInventory(record)
        T.truthy(stock:add({ [1] = 2, [2] = 3 }),
            "unrelated carried stock is seeded")
        T.truthy(DTCommon.Storage.SaveInventory(record, stock),
            "carried stock persists before arrival")
        DTCommon.Storage.Touch()
        DTCommon.Storage.Transmit()
        local startingVersion = record.v

        local hoomansServerPath = T.path("ProjectHoomans", "server", "?.lua")
        local hoomansSharedPath = T.path("ProjectHoomans", "shared", "?.lua")
        package.path = hoomansServerPath .. ";" .. hoomansSharedPath
            .. ";" .. package.path
        local MobileSettlement = loadSource(
            "ProjectHoomans", "server",
            "PH/Director/PH_MobileSettlementVisitService.lua")
        T.truthy(type(MobileSettlement.RegisterArrivalListener) == "function",
            "real Hoomans service exposes the arrival observer")

        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        T.truthy(Settlement.HoomansArrivalListenerRegistered,
            "DT observes the real Hoomans arrival service")
        T.falsy(DTCommon.SettlementMarket.Get(community.id),
            "flagship starts without a DT market")
        T.equal(#DTCommon.MarketEvents.List({ activeOnly = true, now = currentTime }), 0,
            "flagship starts without a pre-registered proof event")

        local target = {
            kind = "player_colony",
            factionID = targetFaction.id,
            communityID = community.id,
            locationID = "location_m9d_farm",
        }
        local group = { memberIds = { npcRecord.id } }
        local travel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 17,
        }
        local arrived, arrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, travel, 10, group, {})
        T.truthy(arrived, arrivalReason)
        T.equal(travelStarts, 0,
            "normal Hoomans arrival does not start DT-owned travel")

        local market = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(market, "normal Hoomans arrival provisions the market")
        T.equal(market.settlementID, community.id,
            "market identity is the active Hoomans community id")
        T.equal(market.profileID, "farm",
            "initial profile resolves from bounded Hoomans faction metadata")
        T.equal(#DTCommon.SettlementMarket.List(16), 1,
            "automatic provisioning creates exactly one market")
        T.equal(record.ca.lastSettlementID, community.id,
            "arrival forwards the canonical settlement context")
        T.equal(record.ca.visitCount, 1,
            "normal arrival records one DT visit")
        T.equal(record.v, startingVersion + 1,
            "normal arrival performs one bounded exchange")
        local afterArrival = DTCommon.Storage.LoadInventory(record)
        T.equal(afterArrival:count("Base.Unrelated"), 3,
            "exchange preserves unrelated exact stock")
        T.truthy(afterArrival:count("Base.CannedBeans") > 0,
            "exchange acquires a MarketSense-backed food item")

        local producer = DTCommon.MarketEventProducer
        local eventID = producer.EventID(community.id, "category_surplus", "Food")
        local firstEvent, firstEventReason = DTCommon.MarketEvents.Get(eventID)
        T.truthy(firstEvent, firstEventReason)
        T.equal(firstEvent.type, "category_surplus",
            "arrival conditions trigger a canonical category_surplus event")
        T.equal(firstEvent.startsAt, 10,
            "production event starts from the authoritative arrival time")
        T.equal(firstEvent.endsAt, 22,
            "production event has bounded duration")

        local firstRecord = DTCommon.TraderService.GetRecord(traderID)
        local firstContext = DTCommon.MarketPricing.BuildContext(firstRecord, nil, {
            settlementID = community.id,
            now = 10,
        })
        local firstQuote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", firstContext)
        T.equal(firstQuote.eventCount, 1,
            "quote reacts immediately to the production event")
        T.equal(firstQuote.eventPriceMultiplier, 0.80,
            "surplus event changes the commercial quote")
        T.equal(firstQuote.availabilityMultiplier, 1.35,
            "surplus event changes bounded availability")
        local firstPresentation = DTCommon.MarketEventPresentation.Summary(
            community.id, firstRecord, { now = 10 })
        T.equal(firstPresentation.activeEventCount, 1,
            "presentation exposes the active arrival event")

        -- Move pressure away from the farm baseline through the normal market
        -- mutation API, then let a later Hoomans arrival drive lazy recovery.
        local beforeRecovery = DTCommon.SettlementMarket.ApplyDelta(community.id, {
            categories = {
                Food = { supplyDelta = -0.4, demandDelta = 0.4 },
            },
        }, { now = 12 })
        T.truthy(beforeRecovery, "normal market action moves pressure away from baseline")
        local recoverySupply = beforeRecovery.categories.Food.supply
        local recoveryDemand = beforeRecovery.categories.Food.demand
        currentTime = 24
        local secondTravel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 18,
        }
        local secondArrival, secondArrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, secondTravel, currentTime, group, {})
        T.truthy(secondArrival, secondArrivalReason)
        local afterRecovery = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(afterRecovery.categories.Food.supply > recoverySupply,
            "later normal arrival recovers supply toward the farm baseline")
        T.truthy(afterRecovery.categories.Food.demand < recoveryDemand,
            "later normal arrival recovers demand toward the farm baseline")
        T.equal(afterRecovery.lastUpdateAt, currentTime,
            "lazy recovery records authoritative world time")
        T.equal(record.ca.visitCount, 2,
            "a new Hoomans travel revision records one new visit")
        T.equal(#DTCommon.MarketEventPresentation.Summary(
            community.id, record, { now = currentTime }).events, 0,
            "the first event expires through normal runtime time resolution")

        -- Persist a new severe condition, then let the next normal Hoomans arrival
        -- register the shortage after the prior event's cooldown has elapsed.
        local shortageFixture = DTCommon.SettlementMarket.ApplyDelta(community.id, {
            categories = {
                Food = { supplyDelta = -0.7, demandDelta = 0.68 },
            },
        }, { now = 36 })
        T.truthy(shortageFixture, "normal market action creates shortage conditions")
        currentTime = 37
        local thirdTravel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 19,
        }
        local thirdArrival, thirdArrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, thirdTravel, currentTime, group, {})
        T.truthy(thirdArrival, thirdArrivalReason)
        local shortageEventID = producer.EventID(community.id, "category_shortage", "Food")
        local shortage, shortageReason = DTCommon.MarketEvents.Get(shortageEventID)
        T.truthy(shortage, shortageReason)
        T.equal(shortage.type, "category_shortage",
            "normal Hoomans arrival registers the later shortage event")
        T.equal(shortage.startsAt, 37,
            "shortage starts through production runtime rather than test registration")

        local stockAfterEvent = DTCommon.Storage.LoadInventory(record)
        local stockVersionAfterEvent = record.v
        local replayed, replayReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, thirdTravel, currentTime, group, {})
        T.truthy(replayed, replayReason)
        local stockAfterReplay = DTCommon.Storage.LoadInventory(record)
        T.equal(stockAfterReplay:count("Base.CannedBeans"),
            stockAfterEvent:count("Base.CannedBeans"),
            "replayed arrival keeps exact stock unchanged")
        T.equal(record.v, stockVersionAfterEvent,
            "replayed arrival does not apply a second exchange")
        T.equal(record.ca.visitCount, 3,
            "replayed arrival does not increment the visit ledger")

        local shortageContext = DTCommon.MarketPricing.BuildContext(record, nil, {
            settlementID = community.id,
            now = currentTime,
        })
        local shortageQuote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", shortageContext)
        T.equal(shortageQuote.eventPriceMultiplier, 1.25,
            "later shortage immediately changes the quote presentation")
        T.equal(shortageQuote.availabilityMultiplier, 0.65,
            "later shortage immediately changes availability presentation")
        local shortagePresentation = DTCommon.MarketEventPresentation.Summary(
            community.id, record, { now = currentTime })
        T.equal(shortagePresentation.activeEventCount, 1,
            "later shortage is visible in the common event presentation")
        T.equal(shortagePresentation.events[1].eventType, "category_shortage",
            "common presentation exposes the later typed event")

        -- Exercise the existing WorldKnowledge adapter with a deterministic Core
        -- ledger double; the adapter remains the production presentation boundary.
        local publishedFacts = {}
        package.preload["PsychopatzCore/WorldKnowledge/PC_WorldKnowledge"] =
            function()
                return {
                    Publish = function(specification)
                        publishedFacts[specification.factID] = specification
                        return { factID = specification.factID }
                    end,
                    Acquire = function(actorID, factID)
                        return { actorID = actorID, factID = factID }
                    end,
                    Context = function() return { references = {} } end,
                    Reset = function() return true end,
                }
            end
        local WorldKnowledge = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_WorldKnowledge.lua")
        local synced, syncReason = WorldKnowledge.SyncMarketEvents(traderID, {
            settlementID = community.id,
            now = currentTime,
        })
        T.truthy(synced, syncReason)
        T.equal(synced.activeEventCount, 1,
            "WorldKnowledge receives the active production event")
        T.equal(#synced.facts, 1,
            "WorldKnowledge publishes one bounded market-event fact")

        -- Exercise the unified Radio OS trader source, which consumes the same bounded
        -- MarketEventPresentation projection as the WorldKnowledge path.
        local radioSource = nil
        package.preload["PsychopatzCore/UI/Radio/OS/PC_RadioOS"] = function()
            return {
                RegisterApp = function() return true end,
                UnregisterApp = function() return true end,
                RegisterActorChannelSource = function(id, spec)
                    if id == "dynamictrading:traders" then radioSource = spec end
                    return true
                end,
            }
        end
        package.preload["PsychopatzCore/UI/Radio/OS/PC_RadioOSActorBridge"] = function()
            return {}
        end
        local radioDefinition = loadSource(
            "DTCommon", "client", "DTCommon/DTCommon_RadioOS.lua")
        T.truthy(radioDefinition and radioSource,
            "unified radio registers its single production trader channel source")
        local radioRows = radioSource.listActors({ player = player, active = true })
        T.equal(#radioRows, 1,
            "unified radio lists the bound Hoomans trader")
        T.equal(radioRows[1].marketEvents[1].eventType,
            "category_shortage",
            "unified radio presents the active production event")

        -- Reload the authoritative DT persistence readers over ModStorage binary shards
        -- and prove that market, event, and exact stock state survive.
        T.installMemoryStorage()
        T.truthy(DTCommon.Storage.SaveAll(true), "save DT binary shards before reload")
        local savedRequireForReload = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected dependency while reloading DTCommon: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequireForReload
        DTCommon.Storage = reloadedStorage
        T.truthy(reloadedStorage.LoadAll(), "load DT binary shards after reload")
        DTCommon.MarketEvents = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEventPresentation = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")
        local reloadedMarket = DTCommon.SettlementMarket.Get(community.id)
        local reloadedEvent, reloadedEventReason = DTCommon.MarketEvents.Get(shortageEventID)
        T.truthy(reloadedMarket, "reloaded market remains persisted")
        T.truthy(reloadedEvent, reloadedEventReason)
        T.equal(reloadedMarket.profileID, "farm",
            "reloaded market preserves its bounded profile")
        T.equal(reloadedEvent.type, "category_shortage",
            "reloaded event preserves its typed definition")
        T.equal(reloadedEvent.startsAt, shortage.startsAt,
            "reloaded event preserves its timing")
        local reloadedStock = reloadedStorage.LoadInventory(record)
        T.equal(reloadedStock:count("Base.Unrelated"),
            stockAfterReplay:count("Base.Unrelated"),
            "reloaded stock preserves unrelated inventory")
    end)

    T.test("m9e_resident_market_context", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.CannedBeans",
            [2] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.CannedBeans"] = 1,
            ["Base.Unrelated"] = 2,
        }

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end
            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local record = self.rows[cursor]
                    return record and cloneRecord(record) or nil
                end
            end
            function store:count(fullType)
                local typeID = ID_BY_TYPE[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end
            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end
            return store
        end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local authority = true
        local modData = {}
        local community = {
            id = "community_m9e_farm",
            factionID = "faction_m9e_settlement",
            name = "M9E Farm",
            mode = "settled",
            status = "active",
            siteID = "site_m9e_farm",
            capacity = { population = 12 },
            memberIDs = { npc_m9e_trader = true },
        }
        local faction = {
            id = community.factionID,
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            memberIDs = { npc_m9e_trader = true, npc_m9e_worker = true },
        }
        local members = {
            { npcID = "npc_m9e_trader", affiliation = { role = "trader" } },
            { npcID = "npc_m9e_worker", affiliation = { role = "worker" } },
        }

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
                end
                return { rows = rows }
            end,
            deserialize = function(payload)
                return newStore(payload and payload.rows or {})
            end,
        }
        Inventory.createVirtualInventory = function() return newStore() end

        DTCommon = {
            MODDATA_KEY = "DTCommon.Traders",
            MARKET_MODDATA_KEY = "DTCommon.SettlementMarkets",
            EVENT_MODDATA_KEY = "DTCommon.MarketEvents",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {},
            DEFAULT_TRADER_NAME = "Caravan Trader",
            DEFAULT_TRADER_ROLE = "trader",
            DEFAULT_CARAVAN_ID = "debug_caravan",
            STATUS_READY = "READY",
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() end,
        }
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
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        })


        PH = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
            },
            DirectorConfig = { MOBILE_SETTLEMENT_VISIT_HOURS = 12 },
            Communities = {
                Get = function(id)
                    return tostring(id) == community.id and copy(community) or nil
                end,
                GetForFaction = function(id)
                    return tostring(id) == faction.id and { copy(community) } or {}
                end,
            },
            Factions = {
                Get = function(id)
                    return tostring(id) == faction.id and faction or nil
                end,
                GetMembers = function(id)
                    return tostring(id) == faction.id and members or {}
                end,
                GetRelation = function() return nil end,
                IsMobileGroup = function() return false end,
            },
            SettlementTraderStaffing = {
                TraderMember = function(id)
                    return tostring(id) == faction.id and "npc_m9e_trader" or nil
                end,
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
            API = {
                Travel = {
                    RegisterArrivalHandler = function() return true end,
                },
            },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return 10 end }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()

        DTCommon.TraderSupport = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.CoreActorPolicy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSenseGateway = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketPricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected dependency while loading stock: " .. tostring(moduleName))
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            return typeID and { [1] = typeID, [2] = quantity } or nil
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "PsychopatzCore/Economy/PC_Currency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected dependency while loading service: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        -- Load the same Hoomans-owned community/arrival bridge used by production.
        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        local TraderBinding = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementTrader.lua")
        T.truthy(Settlement.ProvisionMarket, "market provisioning seam is available")

        T.falsy(DTCommon.SettlementMarket.Get(community.id),
            "resident acceptance starts with no pre-created DT market")
        local bound, bindReason = TraderBinding.EnsureTraderForFaction(faction.id)
        T.truthy(bound, bindReason)
        T.equal(bindReason, "bound", "newly staffed resident binds once")

        local traderID = TraderBinding.TraderIDFor(faction.id)
        local record = DTCommon.TraderService.GetRecord(traderID)
        local market = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(market, "resident binding provisions the canonical community market")
        T.equal(market.settlementID, community.id, "market uses community.id")
        T.equal(market.profileID, "farm", "market profile uses bounded Hoomans tags")
        T.equal(record.ca.homeSettlementID, community.id,
            "home context stores the canonical community identity")
        T.equal(record.ca.currentSettlementID, community.id,
            "first pricing context is the resident home market")
        T.falsy(record.ca.lastSettlementID,
            "home binding does not fabricate a commercial visit")
        T.equal(record.ca.visitCount, 0,
            "home binding does not increment commercial visit count")
        T.falsy(record.ca.lastVisitID,
            "home binding does not fabricate a visit id")

        local beforeStock = DTCommon.Storage.LoadInventory(record)
        local beforeUnrelated = beforeStock:count("Base.Unrelated")
        local beforeVersion = record.v
        local beforeBudget = record.b
        local beforePressure = market.categories.Food.supply
        local context = DTCommon.MarketPricing.BuildContext(record, nil, { now = 10 })
        local quote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", context)
        T.equal(context.settlementID, community.id,
            "pricing resolves the local market without an explicit visit")
        T.equal(quote.marketSupply, 0.85,
            "quote uses the resident farm market supply")
        T.equal(quote.marketDemand, 0.25,
            "quote uses the resident farm market demand")
        local snapshot = DTCommon.TraderService.Snapshot(traderID)
        T.truthy(snapshot, "resident snapshot is available")
        T.equal(snapshot.settlementID, community.id,
            "snapshot exposes the resident local market")

        local repeated, repeatedReason = TraderBinding.EnsureTraderForFaction(faction.id)
        T.truthy(repeated, repeatedReason)
        T.equal(repeatedReason, "already_bound", "resident binding is idempotent")
        local afterMarket = DTCommon.SettlementMarket.Get(community.id)
        local afterRecord = DTCommon.TraderService.GetRecord(traderID)
        local afterStock = DTCommon.Storage.LoadInventory(afterRecord)
        T.equal(afterRecord.v, beforeVersion, "context refresh does not reroll stock")
        T.equal(afterRecord.b, beforeBudget, "context refresh does not change budget")
        T.equal(afterStock:count("Base.Unrelated"), beforeUnrelated,
            "context refresh preserves exact stock")
        T.equal(afterMarket.categories.Food.supply, beforePressure,
            "context refresh does not mutate market pressure")
        T.equal(afterRecord.ca.lastSettlementID, nil,
            "repeat resident binding still has no commercial history")
        T.equal(afterRecord.ca.visitCount, 0,
            "repeat resident binding still has no visit count")
    end)

    T.test("settlement_baseline_contract", function()
        -- uses shared kernel T
        local persistentStore = {
            records = {
                { fullType = "Base.Bandage", quantity = 4 },
                { fullType = "Base.CannedBeans", quantity = 2 },
            },
        }
        local record = {
            s = "READY",
            v = 7,
            b = 500,
            i = { version = 1, rows = 2 },
            ca = {},
        }
        local seedCalls = 0
        local snapshotCalls = 0
        local authority = true

        DTCommon = {
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {
                IsAuthority = function() return authority end,
                LoadInventory = function() return persistentStore end,
            },
            TraderSupport = {},
            TraderStock = {
                New = function()
                    seedCalls = seedCalls + 1
                    error("snapshot must not seed stock")
                end,
                SnapshotItems = function(_, store)
                    snapshotCalls = snapshotCalls + 1
                    return store.records
                end,
            },
            TraderService = {},
            DEFAULT_STOCK = {},
        }
        DTCommon.TraderSupport.Bounded = function(value, maximum)
            value = tostring(value or "")
            return #value > maximum and string.sub(value, 1, maximum) or value
        end

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return Policy
            end
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory"
                or moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants"
                or moduleName == "PsychopatzCore/Economy/PC_Currency"
            then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected module in settlement baseline: " .. tostring(moduleName))
        end
        local Service = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire
        Service.GetRecord = function() return record end
        Service.Get = function(traderID)
            return {
                traderID = traderID,
                stockVersion = record.v,
                items = {},
            }
        end

        local first, firstReason = Service.Snapshot("trader:persistent")
        T.truthy(first, firstReason)
        T.equal(#first.items, 2, "first snapshot exposes persisted stock")
        local second, secondReason = Service.Snapshot("trader:persistent")
        T.truthy(second, secondReason)
        T.equal(#second.items, 2, "reopening exposes the same stock")
        T.equal(seedCalls, 0, "opening a trader never rerolls stock")
        T.equal(snapshotCalls, 2, "snapshots load the existing inventory each time")
        T.equal(record.i.rows, 2, "serialized stock envelope remains untouched")

        local missingContext, missingContextReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            visitID = "visit:missing-context",
        })
        T.equal(missingContext, nil, "visit without a settlement identity is rejected")
        T.equal(missingContextReason, "settlement_required",
            "missing settlement identity has an explicit reason")

        local visit, visitReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            settlementID = "community_alpha",
            visitID = "visit:alpha:1",
            now = 12,
        })
        T.truthy(visit, visitReason)
        T.equal(visit.lastSettlementID, "community_alpha",
            "visit stores the supplied settlement context")
        local duplicate, duplicateReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            settlementID = "community_alpha",
            visitID = "visit:alpha:1",
            now = 12,
        })
        T.equal(duplicate, nil, "duplicate visit is rejected")
        T.equal(duplicateReason, "duplicate_visit", "duplicate visit reason is stable")

        authority = false
        local rejected = Service.ExecuteTradeBasket(nil, {
            traderID = "trader:persistent",
            requestID = "trade:client",
            observedStockVersion = record.v,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(rejected.accepted, false, "client-side trade execution is rejected")
        T.equal(rejected.reason, "server_authority_required",
            "trade authority rejection is explicit")
    end)

    T.test("settlement_visit_contract", function()
        -- uses shared kernel T
        local loadSource = T.load

        local registered = {}
        local calls = {}
        local seen = {}
        local travelStarts = {}

        DTCommon = {
            Storage = { IsAuthority = function() return true end },
            SettlementMarket = {
                GetOrCreate = function(settlementID, options)
                    return { id = settlementID, options = options }, true
                end,
            },
            TraderService = {
                GetRecord = function(traderID)
                    if traderID == "dt_caravan_1" then
                        return { p = "npc_trader_1", g = "faction_caravan_1" }
                    end
                    return nil
                end,
                ForEach = function(callback)
                    callback("dt_caravan_1", {
                        p = "npc_trader_1",
                        g = "faction_caravan_1",
                        m = { "npc_trader_1", "npc_guard_1" },
                    })
                end,
                MarkSettlementVisit = function(traderID, options)
                    calls[#calls + 1] = { traderID = traderID, options = options }
                    if seen[options.visitID] then return nil, "duplicate_visit" end
                    seen[options.visitID] = true
                    return {
                        traderID = traderID,
                        visitCount = #calls,
                    }
                end,
            },
        }

        PH = {
            Communities = {
                Get = function(id)
                    if id == "community_target" then
                        return { id = id, status = "active", siteID = "community_site_target" }
                    end
                    return nil
                end,
                GetForFaction = function(id)
                    if id == "faction_target" then
                        return {
                            { id = "community_target", status = "active", siteID = "community_site_target" },
                        }
                    end
                    return {}
                end,
            },
            API = {
                Travel = {
                    RegisterArrivalHandler = function(id, handler)
                        registered[id] = handler
                        return true
                    end,
                    Start = function(npcID, request)
                        travelStarts[#travelStarts + 1] = {
                            npcID = npcID,
                            request = request,
                        }
                        return { journeyId = "journey:started" }, "started"
                    end,
                },
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
        }
        DTLive = {}

        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        T.truthy(registered[Settlement.ARRIVAL_ACTION],
            "Hoomans arrival handler is registered")
        T.truthy(PH.Travel.Arrivals.StrictActionTypes[Settlement.ARRIVAL_ACTION],
            "settlement arrival action is strict")
        T.equal(Settlement.SettlementIDForFaction("faction_target"),
            "community_target", "active Hoomans community is canonical settlement ID")

        local started, startedReason = Settlement.StartTraderTravel(
            "dt_caravan_1", "community_target", {
                destination = { x = 100, y = 200, z = 0 },
                metadata = { route = "test" },
            })
        T.truthy(started, startedReason)
        T.equal(#travelStarts, 1, "settlement travel delegates to Hoomans once")
        T.equal(travelStarts[1].npcID, "npc_trader_1",
            "settlement travel uses the physical Hoomans NPC identity")
        T.equal(travelStarts[1].request.ownerMod, "DynamicTrading",
            "travel action identifies DynamicTrading as the owner")
        T.equal(travelStarts[1].request.ownerRef, "dt_caravan_1",
            "travel action keeps the DT trader reference")
        T.equal(travelStarts[1].request.arrivalAction.type,
            Settlement.ARRIVAL_ACTION, "travel action uses the strict DT type")
        T.equal(travelStarts[1].request.arrivalAction.settlementID,
            "community_target", "travel action uses canonical settlement identity")
        T.equal(travelStarts[1].request.arrivalAction.exchange, true,
            "travel action defaults to partial exchange")
        local noExchange = Settlement.StartTraderTravel(
            "dt_caravan_1", "community_target", {
                destination = { x = 300, y = 400, z = 0 },
                exchange = false,
            })
        T.truthy(noExchange, "travel action can explicitly disable exchange")
        T.equal(travelStarts[2].request.arrivalAction.exchange, false,
            "travel action preserves explicit exchange opt-out")

        local handler = registered[Settlement.ARRIVAL_ACTION]
        local handled, handledReason = handler(
            { id = "npc_trader_1" },
            {
                state = "arrived",
                journeyId = "journey:one",
                arrivedWorldHour = 42,
            },
            {
                type = Settlement.ARRIVAL_ACTION,
                settlementID = "community_target",
                exchange = true,
            },
            "route_complete"
        )
        T.truthy(handled, handledReason)
        T.equal(handledReason, "settlement_visit", "arrival forwards one visit")
        T.equal(#calls, 1, "one DT visit call is made")
        T.equal(calls[1].traderID, "dt_caravan_1", "arrival resolves trader by NPC")
        T.equal(calls[1].options.authority, "server", "arrival is server-authoritative")
        T.equal(calls[1].options.atSettlement, true, "arrival carries settlement context")
        T.equal(calls[1].options.settlementID, "community_target",
            "arrival uses canonical community identity")
        T.equal(calls[1].options.exchange, true,
            "arrival forwards bounded exchange intent")
        T.contains(calls[1].options.visitID, "journey:one",
            "arrival visit ID is derived from the journey")

        local duplicate, duplicateReason = handler(
            { id = "npc_trader_1" },
            {
                state = "arrived",
                journeyId = "journey:one",
                arrivedWorldHour = 42,
            },
            {
                type = Settlement.ARRIVAL_ACTION,
                settlementID = "community_target",
            },
            "arrival_recovery"
        )
        T.truthy(duplicate, "duplicate arrival is treated as handled")
        T.equal(duplicateReason, "duplicate_visit",
            "duplicate arrival preserves the DT idempotency reason")

        local invalid, invalidReason = handler(
            { id = "npc_trader_1" },
            { state = "arrived", journeyId = "journey:two" },
            { type = Settlement.ARRIVAL_ACTION },
            "route_complete"
        )
        T.equal(invalid, false, "arrival without settlement context is rejected")
        T.equal(invalidReason, "settlement_required",
            "arrival context failure is explicit")
    end)

end)

return T.finish("settlement_logistics.settlement_markets_recovery")
