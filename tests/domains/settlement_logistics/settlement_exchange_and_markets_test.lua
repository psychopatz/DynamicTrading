-- Domain test suite: settlement_logistics/settlement_exchange_and_markets (6 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("settlement_logistics.settlement_exchange_and_markets", function()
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

    T.test("settlement_exchange", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.Bandage",
            [2] = "Base.CannedBeans",
            [3] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.Bandage"] = 1,
            ["Base.CannedBeans"] = 2,
            ["Base.Unrelated"] = 3,
        }

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore()
            local store = {
                rows = {
                    { [1] = 1, [2] = 2 },
                    { [1] = 3, [2] = 3 },
                },
            }

            function store:iterate()
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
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
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                if type(record) ~= "table" or not record[1] or not record[2] then
                    return false, "invalid_record"
                end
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

        local function quantities(store)
            local output = {}
            for index = 1, #store.rows do
                local fullType = TYPE_BY_ID[store.rows[index][1]]
                output[fullType] = store.rows[index][2]
            end
            return output
        end

        local authority = true
        local record = { v = 4, b = 5, i = { serialized = "old" } }
        local currentStore = newStore()
        local saveShouldFail = false
        local saveCalls = 0
        local stockTransmissions = 0
        local marketApplyCalls = 0
        local marketGets = 0
        local marketRevisionRace = false
        local stockVersionRace = false
        local recordGets = 0
        local market = {
            revision = 11,
            categories = {
                Food = { supply = 0.8, demand = 0.2 },
                Medical = { supply = 0.2, demand = 0.8 },
            },
        }

        local function copyMarket()
            return {
                revision = market.revision,
                categories = {
                    Food = {
                        supply = market.categories.Food.supply,
                        demand = market.categories.Food.demand,
                    },
                    Medical = {
                        supply = market.categories.Medical.supply,
                        demand = market.categories.Medical.demand,
                    },
                },
            }
        end

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        local Constants = { TYPE_ID = 1, QUANTITY = 2 }

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            Storage = {
                IsAuthority = function() return authority end,
                LoadInventory = function() return currentStore end,
                SaveInventory = function(target)
                    saveCalls = saveCalls + 1
                    if saveShouldFail then return false, "save_failed" end
                    target.i = { serialized = "saved", rows = #currentStore.rows }
                    return true
                end,
            },
            TraderStock = {
                Quote = function(fullType, operation)
                    if not ID_BY_TYPE[fullType] then
                        return { ok = false, reason = "unknown_item" }
                    end
                    return {
                        ok = true,
                        fullType = fullType,
                        unitPrice = operation == "SELL" and 5 or 10,
                    }
                end,
                EncodeItem = function(fullType, quantity)
                    local typeID = ID_BY_TYPE[fullType]
                    return typeID and { [1] = typeID, [2] = quantity } or nil,
                        typeID and nil or "item_type_unavailable"
                end,
                SaveAndTransmit = function() stockTransmissions = stockTransmissions + 1 end,
            },
            TraderSupport = {},
            CoreActorPolicy = {
                PriceContext = function() return { relationshipModifier = 0 } end,
            },
            SettlementMarket = {
                Get = function()
                    marketGets = marketGets + 1
                    local value = copyMarket()
                    if marketRevisionRace and marketGets >= 2 then
                        value.revision = 12
                    end
                    return value
                end,
                ApplyDelta = function(_, delta, options)
                    marketApplyCalls = marketApplyCalls + 1
                    if options.expectedRevision ~= market.revision then
                        return nil, "market_revision_conflict"
                    end
                    T.truthy(delta.categories.Food, "food pressure delta is present")
                    T.truthy(delta.categories.Medical, "medical pressure delta is present")
                    return { revision = market.revision + 1 }, true
                end,
            },
            MarketSenseGateway = {
                Get = function(fullType)
                    if fullType == "Base.Bandage" then
                        return { fullType = fullType, category = "Medical" }
                    end
                    if fullType == "Base.CannedBeans" then
                        return { fullType = fullType, category = "Food" }
                    end
                    return nil
                end,
                GetCandidates = function(category)
                    if category == "Food" then return { "Base.CannedBeans" } end
                    return {}
                end,
            },
            TraderService = {
                GetRecord = function()
                    recordGets = recordGets + 1
                    if stockVersionRace and recordGets >= 2 then record.v = 5 end
                    return record
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return Constants
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in settlement exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire

        local plan, planReason = Exchange.Plan("trader:exchange", "community_farm", {
            maxOperations = 4,
            maxUnits = 4,
        })
        T.truthy(plan, planReason)
        T.equal(#plan.operations, 2, "planner stays within the bounded exchange")
        T.equal(plan.operations[1].direction, "dispose", "shortage stock is disposed first")
        T.equal(plan.operations[1].fullType, "Base.Bandage",
            "disposal follows the MarketSense category")
        T.equal(plan.operations[2].direction, "acquire", "surplus stock is acquired")
        T.equal(plan.operations[2].fullType, "Base.CannedBeans",
            "acquisition follows the bounded category candidates")
        T.equal(plan.budgetAfter, 0, "planned budget never goes negative")
        T.equal(plan.deltas.Food.supplyDelta, -0.05,
            "acquisition records only its actual supply delta")
        T.equal(plan.deltas.Medical.supplyDelta, 0.05,
            "disposal records only its actual supply delta")

        marketGets = 0
        recordGets = 0
        saveCalls = 0
        stockTransmissions = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local executed, executeReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 24 })
        T.truthy(executed, executeReason)
        T.equal(executed.changed, true, "exchange commits actual operations")
        T.equal(executed.stockVersion, 5, "exchange increments stock version once")
        T.equal(executed.marketRevision, 12, "exchange returns the new market revision")
        T.equal(record.v, 5, "persistent stock version increments once")
        T.equal(record.b, 0, "persistent trader budget remains non-negative")
        T.equal(saveCalls, 1, "exchange serializes stock once")
        T.equal(stockTransmissions, 1, "exchange transmits stock once")
        T.equal(marketApplyCalls, 1, "exchange applies market pressure once")
        local afterExchange = quantities(currentStore)
        T.equal(afterExchange["Base.Bandage"], 1,
            "exchange changes only one unit of shortage stock")
        T.equal(afterExchange["Base.CannedBeans"], 1,
            "exchange acquires one bounded candidate")
        T.equal(afterExchange["Base.Unrelated"], 3,
            "unrelated existing stock is preserved")

        saveShouldFail = true
        marketRevisionRace = false
        stockVersionRace = false
        marketGets = 0
        recordGets = 0
        saveCalls = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local failed, failedReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 25 })
        T.equal(failed, nil, "save failure rejects the exchange")
        T.equal(failedReason, "save_failed", "save failure reason is preserved")
        T.equal(record.v, 4, "save failure restores stock version")
        T.equal(record.b, 5, "save failure restores budget")
        local afterSaveFailure = quantities(currentStore)
        T.equal(afterSaveFailure["Base.Bandage"], 2,
            "save failure restores disposed stock")
        T.equal(afterSaveFailure["Base.CannedBeans"], nil,
            "save failure removes acquired stock")
        T.equal(marketApplyCalls, 0, "save failure never mutates market pressure")

        saveShouldFail = false
        marketRevisionRace = true
        marketGets = 0
        recordGets = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local staleMarket, staleMarketReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 26 })
        T.equal(staleMarket, nil, "stale market plan is rejected before mutation")
        T.equal(staleMarketReason, "market_revision_conflict",
            "stale market plan has an explicit reason")
        T.equal(quantities(currentStore)["Base.Bandage"], 2,
            "stale market plan preserves stock")

        marketRevisionRace = false
        stockVersionRace = true
        marketGets = 0
        recordGets = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local staleStock, staleStockReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 27 })
        T.equal(staleStock, nil, "stale stock plan is rejected before mutation")
        T.equal(staleStockReason, "stock_version_conflict",
            "stale stock plan has an explicit reason")
        T.equal(quantities(currentStore)["Base.Bandage"], 2,
            "stale stock plan preserves exact stock")

        stockVersionRace = false
        market.categories.Food.supply = 0.5
        market.categories.Food.demand = 0.5
        market.categories.Medical.supply = 0.5
        market.categories.Medical.demand = 0.5
        marketGets = 0
        recordGets = 0
        saveCalls = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local unchanged, unchangedReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 28 })
        T.truthy(unchanged, unchangedReason)
        T.equal(unchanged.changed, false, "balanced pressure produces no exchange")
        T.equal(saveCalls, 0, "no-op exchange does not save stock")
        T.equal(marketApplyCalls, 0, "no-op exchange does not mutate pressure")

        authority = false
        local denied, deniedReason = Exchange.Execute(
            "trader:exchange", "community_farm", {})
        T.equal(denied, nil, "client cannot execute settlement exchange")
        T.equal(deniedReason, "server_authority_required",
            "exchange authority rejection is explicit")
    end)

    T.test("settlement_logistics", function()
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
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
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
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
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

        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local authority = true
        local modData = {}
        local transmissions = {}
        local travelStarts = {}
        local registered = {}
        local traderID = "trader:two-settlement-lifecycle"
        local npcID = "npc:two-settlement-lifecycle"
        local record = {
            v = 0,
            b = 200,
            s = "AWAY",
            p = npcID,
            g = "faction:caravan",
            i = { rows = { { [1] = 2, [2] = 3 } } },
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
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        modData[DTCommon.MODDATA_KEY] = {
            t = { [traderID] = record },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }

        PH = {
            Communities = {
                Get = function(id)
                    if id == "settlement_a" then
                        return { id = id, status = "active", siteID = "site:a" }
                    end
                    if id == "settlement_b" then
                        return { id = id, status = "active", siteID = "site:b" }
                    end
                    return nil
                end,
                GetForFaction = function(id)
                    if id == "faction:caravan" then
                        return {
                            { id = "settlement_a", status = "active" },
                        }
                    end
                    return {}
                end,
            },
            API = {
                Travel = {
                    RegisterArrivalHandler = function(actionType, handler)
                        registered[actionType] = handler
                        return true
                    end,
                    Start = function(physicalNPC, request)
                        travelStarts[#travelStarts + 1] = {
                            npcID = physicalNPC,
                            request = request,
                        }
                        return { journeyId = "journey:started" }, "started"
                    end,
                },
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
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
                return nil
            end,
        })

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected module in logistics storage: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        local Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()
        DTCommon.Storage = Storage
        Storage.GetData().t[traderID] = record

        DTCommon.TraderSupport = {}
        local Support = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.TraderSupport = Support
        local Policy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.CoreActorPolicy = Policy

        local Catalog = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.MarketSenseGateway = Catalog
        local Registry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.SettlementMarket = Registry
        local Pricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        DTCommon.MarketPricing = Pricing

        DTCommon.TraderStock = {}
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected module in logistics stock: " .. tostring(moduleName))
        end
        local Stock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock = Stock
        Stock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            if not typeID then return nil, "item_type_unavailable" end
            return { [1] = typeID, [2] = quantity }
        end
        Stock.SaveAndTransmit = function() end

        DTCommon.TraderService = {}
        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return Policy
            end
            error("unexpected module in logistics registry: " .. tostring(moduleName))
        end
        local TraderRegistry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire
        DTCommon.TraderService = TraderRegistry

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
                return Policy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected module in logistics service: " .. tostring(moduleName))
        end
        local Service = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire
        DTCommon.TraderService = Service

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
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in logistics exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire
        DTCommon.SettlementExchange = Exchange

        local farm, farmCreated = Registry.GetOrCreate("settlement_a", "farm")
        local military, militaryCreated = Registry.GetOrCreate(
            "settlement_b", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm market creation is persisted")
        T.equal(militaryCreated, true, "military market creation is persisted")
        T.truthy(Catalog.IsReady(),
            "logistics uses the canonical MarketSense gateway")
        T.falsy(Catalog.Diagnostics().persistentUniverseState,
            "logistics gateway owns no shadow catalog")

        local farmBefore = Registry.Get("settlement_a")
        local farmBeforeQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(record, nil, { settlementID = "settlement_a" }))
        local militaryBefore = Registry.Get("settlement_b")
        local militaryBeforeQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(record, nil, { settlementID = "settlement_b" }))
        T.truthy(farmBeforeQuote.ok, "farm quote resolves from intrinsic value")
        T.truthy(militaryBeforeQuote.ok, "military quote resolves from intrinsic value")
        T.truthy(militaryBeforeQuote.unitPrice > farmBeforeQuote.unitPrice,
            "shortage settlement quote is locally higher before logistics")

        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        local handler = registered[Settlement.ARRIVAL_ACTION]
        T.truthy(handler, "Hoomans registers the settlement arrival action")
        T.truthy(PH.Travel.Arrivals.StrictActionTypes[Settlement.ARRIVAL_ACTION],
            "settlement arrival remains strict")

        local startedA, startedAReason = Settlement.StartTraderTravel(
            traderID, "settlement_a", {
                destination = { x = 10, y = 20, z = 0 },
                arrivalAction = { visitID = "arrival:a" },
            })
        T.truthy(startedA, startedAReason)
        T.equal(travelStarts[1].npcID, npcID,
            "farm travel delegates the physical Hoomans NPC")
        T.equal(travelStarts[1].request.arrivalAction.settlementID, "settlement_a",
            "farm travel carries the canonical settlement ID")
        T.equal(travelStarts[1].request.arrivalAction.exchange, true,
            "farm travel enables partial exchange")

        local handledA, handledAReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:a", arrivedWorldHour = 10 },
            travelStarts[1].request.arrivalAction)
        T.truthy(handledA, handledAReason)
        T.equal(handledAReason, "settlement_visit",
            "farm arrival reaches the DT settlement visit seam")
        local afterFarmRecord = Service.GetRecord(traderID)
        local afterFarmStock = Storage.LoadInventory(afterFarmRecord)
        local farmAfter = Registry.Get("settlement_a")
        T.equal(afterFarmRecord.v, 1, "farm arrival commits exactly one stock version")
        T.equal(afterFarmStock:count("Base.CannedBeans"), 1,
            "farm surplus adds one carried food unit")
        T.equal(afterFarmStock:count("Base.Unrelated"), 3,
            "farm exchange preserves unrelated persistent stock")
        T.equal(afterFarmRecord.ca.lastSettlementID, "settlement_a",
            "farm arrival persists the canonical settlement identity")
        T.equal(afterFarmRecord.ca.visitCount, 1,
            "farm arrival records one lifecycle visit")
        T.truthy(farmAfter.categories.Food.supply
            < farmBefore.categories.Food.supply,
            "farm acquisition lowers local food supply")
        T.truthy(farmAfter.categories.Food.demand
            > farmBefore.categories.Food.demand,
            "farm acquisition raises local food demand")
        T.truthy(farmAfter.revision > farmBefore.revision,
            "farm acquisition commits a market revision")
        local farmAfterQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(afterFarmRecord, nil,
                { settlementID = "settlement_a" }))
        T.truthy(farmAfterQuote.unitPrice > farmBeforeQuote.unitPrice,
            "later farm quote reflects local acquisition pressure")

        local activeStorage = DTCommon.Storage
        local activeMarket = DTCommon.SettlementMarket
        T.installMemoryStorage()
        T.truthy(activeStorage.SaveAll(true), "save logistics stores before reload")
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected module during logistics reload: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = reloadedStorage
        T.truthy(reloadedStorage.LoadAll(), "load logistics stores after reload")
        DTCommon.SettlementMarket = nil
        local reloadedMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local reloadedRecord = reloadedStorage.GetData().t[traderID]
        local reloadedStock = reloadedStorage.LoadInventory(reloadedRecord)
        local reloadedFarm = reloadedMarket.Get("settlement_a")
        T.equal(reloadedStock:count("Base.CannedBeans"), 1,
            "reloaded stock keeps the farm acquisition")
        T.equal(reloadedStock:count("Base.Unrelated"), 3,
            "reloaded stock keeps unrelated goods")
        near(reloadedFarm.categories.Food.supply,
            farmAfter.categories.Food.supply,
            "reloaded farm pressure is exact")
        T.equal(reloadedRecord.v, afterFarmRecord.v,
            "reloaded stock version is exact")
        DTCommon.Storage = activeStorage
        DTCommon.SettlementMarket = activeMarket

        local militaryAfterReload = Registry.Get("settlement_b")
        local militaryBeforeQuoteAgain = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(Service.GetRecord(traderID), nil,
                { settlementID = "settlement_b" }))
        T.equal(militaryAfterReload.revision, militaryBefore.revision,
            "military market remains unchanged before logistics")
        T.equal(militaryBeforeQuoteAgain.unitPrice, militaryBeforeQuote.unitPrice,
            "military quote remains local and unchanged before disposal")

        local startedB, startedBReason = Settlement.StartTraderTravel(
            traderID, "settlement_b", {
                destination = { x = 30, y = 40, z = 0 },
                arrivalAction = { visitID = "arrival:b" },
            })
        T.truthy(startedB, startedBReason)
        T.equal(travelStarts[2].npcID, npcID,
            "military travel keeps the same physical trader identity")
        T.equal(travelStarts[2].request.arrivalAction.settlementID, "settlement_b",
            "military travel carries the canonical settlement ID")

        local handledB, handledBReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:b", arrivedWorldHour = 20 },
            travelStarts[2].request.arrivalAction)
        T.truthy(handledB, handledBReason)
        T.equal(handledBReason, "settlement_visit",
            "military arrival reaches the same DT visit seam")
        local afterMilitaryRecord = Service.GetRecord(traderID)
        local afterMilitaryStock = Storage.LoadInventory(afterMilitaryRecord)
        local militaryAfter = Registry.Get("settlement_b")
        T.equal(afterMilitaryRecord.v, 2,
            "military arrival commits one additional stock version")
        T.equal(afterMilitaryStock:count("Base.CannedBeans"), 0,
            "military shortage disposes the carried food")
        T.equal(afterMilitaryStock:count("Base.Unrelated"), 3,
            "military disposal preserves unrelated persistent stock")
        T.equal(afterMilitaryRecord.ca.lastSettlementID, "settlement_b",
            "military arrival updates the canonical settlement identity")
        T.equal(afterMilitaryRecord.ca.visitCount, 2,
            "two distinct arrival IDs record two visits")
        T.truthy(militaryAfter.categories.Food.supply
            > militaryBefore.categories.Food.supply,
            "military disposal raises local food supply")
        T.truthy(militaryAfter.categories.Food.demand
            < militaryBefore.categories.Food.demand,
            "military disposal lowers local food demand")
        T.truthy(militaryAfter.revision > militaryBefore.revision,
            "military disposal commits a market revision")
        local militaryAfterQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(afterMilitaryRecord, nil,
                { settlementID = "settlement_b" }))
        T.truthy(militaryAfterQuote.unitPrice < militaryBeforeQuote.unitPrice,
            "later military quote reflects local disposal pressure")

        local duplicateVersion = afterMilitaryRecord.v
        local duplicateBudget = afterMilitaryRecord.b
        local duplicateRevision = militaryAfter.revision
        local duplicate, duplicateReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:b", arrivedWorldHour = 20 },
            travelStarts[2].request.arrivalAction)
        T.truthy(duplicate, "replayed arrival is handled idempotently")
        T.equal(duplicateReason, "duplicate_visit",
            "replayed arrival returns the duplicate visit reason")
        T.equal(Service.GetRecord(traderID).v, duplicateVersion,
            "duplicate arrival does not increment stock version")
        T.equal(Service.GetRecord(traderID).b, duplicateBudget,
            "duplicate arrival does not repeat the transaction")
        T.equal(Registry.Get("settlement_b").revision, duplicateRevision,
            "duplicate arrival does not increment market revision")
        local finalStock = Storage.LoadInventory(Service.GetRecord(traderID))
        T.equal(finalStock:count("Base.CannedBeans"), 0,
            "duplicate arrival does not recreate disposed food")
        T.equal(finalStock:count("Base.Unrelated"), 3,
            "duplicate arrival keeps exact persistent stock")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "logistics persistence scheduled coalesced sync")
    end)

    T.test("settlement_market_pressure", function()
        -- uses shared kernel T
        local authority = true
        local marketKey = "DTCommon.SettlementMarkets"
        local modData = {}

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            MarketSchema = T.load(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
        }
        DTCommon.MarketProfiles = loadMarketProfiles()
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
        PH = {
            Communities = {
                Get = function(id)
                    if id and id ~= "" then return { id = id, status = "active" } end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return {}
            end
            error("unexpected module in market pressure: " .. tostring(moduleName))
        end
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local farm, farmCreated = Registry.GetOrCreate("community_farm", "farm")
        local military, militaryCreated = Registry.GetOrCreate(
            "community_military", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm creation is reported")
        T.equal(militaryCreated, true, "military creation is reported")
        T.equal(farm.categories.Food.supply, 0.85,
            "farm profile has high food supply")
        T.equal(military.categories.Food.supply, 0.35,
            "military profile has low food supply")
        T.equal(farm.categories.Food.demand, 0.25,
            "farm profile has low food demand")
        T.equal(military.categories.Food.demand, 0.75,
            "military profile has high food demand")

        local pressured, pressureChanged = Registry.ApplyDelta("community_farm", {
            categories = {
                Food = { supplyDelta = -0.5, demandDelta = 0.4 },
            },
            wealthDelta = 0.2,
        }, {
            expectedRevision = 0,
            now = 10,
        })
        T.truthy(pressured, "market pressure mutation succeeds")
        T.equal(pressureChanged, true, "market pressure reports a change")
        T.equal(pressured.revision, 1, "pressure mutation advances market revision")
        T.equal(pressured.lastUpdateAt, 10, "pressure mutation records its time")
        T.equal(pressured.categories.Food.supply, 0.35,
            "pressure mutation lowers food supply")
        T.equal(pressured.categories.Food.demand, 0.65,
            "pressure mutation raises food demand")
        T.equal(pressured.wealth, 0.8, "pressure mutation clamps wealth")
        T.equal(Storage.GetMarketData().markets.community_farm.revision, 1,
            "pressure mutation persists market revision")
        T.equal(modData["DTCommon.Traders"], nil,
            "market pressure does not create trader stock state")

        local stale, staleReason = Registry.ApplyDelta("community_farm", {
            Food = { supplyDelta = 0.1 },
        }, { expectedRevision = 0, now = 11 })
        T.equal(stale, nil, "stale pressure mutation is rejected")
        T.equal(staleReason, "market_revision_conflict",
            "stale pressure rejection is explicit")

        local recovered, recoveryChanged = Registry.Recover("community_farm", 1, {
            now = 11,
        })
        T.truthy(recovered, "market recovery succeeds")
        T.equal(recoveryChanged, true, "market recovery reports a change")
        T.equal(recovered.revision, 2, "recovery advances market revision")
        T.truthy(recovered.categories.Food.supply > 0.35
            and recovered.categories.Food.supply < 0.85,
            "recovery moves supply toward the profile baseline")
        T.truthy(recovered.categories.Food.demand < 0.65
            and recovered.categories.Food.demand > 0.25,
            "recovery moves demand toward the profile baseline")
        T.equal(recovered.lastUpdateAt, 11, "recovery records its time")

        local clone = Registry.GetOrCreate("community_farm_clone", "farm")
        Registry.ApplyDelta("community_farm_clone", {
            Food = { supplyDelta = -0.5, demandDelta = 0.4 },
        }, { expectedRevision = 0, now = 10 })
        local recoveredClone = Registry.Recover("community_farm_clone", 1, {
            now = 11,
        })
        near(recoveredClone.categories.Food.supply,
            recovered.categories.Food.supply,
            "identical recovery inputs are deterministic")
        near(recoveredClone.categories.Food.demand,
            recovered.categories.Food.demand,
            "identical recovery demand is deterministic")

        local fullyRecovered = Registry.Recover("community_farm", 100, { now = 111 })
        T.truthy(fullyRecovered.categories.Food.supply > 0.70
            and fullyRecovered.categories.Food.supply <= 0.85,
            "long recovery asymptotically approaches the farm supply baseline")
        T.truthy(fullyRecovered.categories.Food.demand < 0.35
            and fullyRecovered.categories.Food.demand >= 0.25,
            "long recovery asymptotically approaches the farm demand baseline")

        local custom = Registry.GetOrCreate("community_custom", {
            profileID = "farm",
            categories = { Food = { supply = 0.2 } },
        })
        T.equal(custom.categories.Food.supply, 0.2,
            "profile overrides can change one baseline field")
        T.equal(custom.categories.Food.demand, 0.25,
            "profile overrides preserve the other baseline field")
        local unknown = Registry.GetOrCreate("community_unknown", "not_a_profile")
        T.equal(unknown.profileID, "default", "unknown profiles use a safe default")

        local savedAllows = PsychopatzCore.RuntimeRole.AllowsServerCode
        T.installMemoryStorage()
        T.truthy(Storage.SaveAll(true), "save market pressure store before reload")
        local reloadRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return {}
            end
            error("unexpected module during market reload: " .. tostring(moduleName))
        end
        local ReloadedStorage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = reloadRequire
        DTCommon.Storage = ReloadedStorage
        T.truthy(ReloadedStorage.LoadAll(), "load market pressure store after reload")
        PsychopatzCore.RuntimeRole.AllowsServerCode = savedAllows
        local ReloadedRegistry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local reloadedFarm = ReloadedRegistry.Get("community_farm")
        T.truthy(reloadedFarm, "market state survives a storage reload")
        T.truthy(math.abs(reloadedFarm.categories.Food.supply
            - fullyRecovered.categories.Food.supply) < 0.001,
            "reloaded market keeps recovered supply")
        T.equal(reloadedFarm.profileID, "farm",
            "reloaded market keeps its profile identity")

        local profileDiagnostics = DTCommon.MarketProfiles.Diagnostics()
        T.equal(profileDiagnostics.profileCount, 6,
            "profile diagnostics expose the bounded profile set")
        T.truthy(profileDiagnostics.categoryCount > 0,
            "profile diagnostics expose category coverage")

        authority = false
        local denied, deniedReason = Registry.ApplyDelta("community_farm", {
            Food = { supplyDelta = 0.1 },
        })
        T.equal(denied, nil, "client pressure mutation is rejected")
        T.equal(deniedReason, "server_authority_required",
            "client pressure rejection is explicit")
    end)

    T.test("settlement_market_registry", function()
        -- uses shared kernel T
        local authority = true
        local marketKey = "DTCommon.SettlementMarkets"
        local modData = {
            [marketKey] = {
                schemaVersion = 0,
                revision = -2,
                markets = {
                    community_seed = {
                        profileID = "farm",
                        ignoredField = true,
                    },
                },
                ignoredField = true,
            },
        }
        local transmissions = {}

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            MarketSchema = T.load(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
        }
        DTCommon.SettlementDirectory = {
            Get = function(id)
                if id == "community_alpha" or id == "community_beta"
                    or id == "community_seed"
                then
                    return { settlementID = id, enabled = true }
                end
                if id == "community_closed" then
                    return nil, "settlement_not_found"
                end
                if id and id ~= "" then
                    return { settlementID = id, enabled = true }
                end
                return nil, "settlement_not_found"
            end,
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }
        PH = {
            Communities = {
                Get = function(id)
                    if id == "community_alpha" or id == "community_beta"
                        or id == "community_seed"
                    then
                        return { id = id, status = "active" }
                    end
                    if id == "community_closed" then
                        return { id = id, status = "closed" }
                    end
                    if id and id ~= "" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return {}
            end
            error("unexpected module in market registry: " .. tostring(moduleName))
        end
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")

        local data, dataReason = Storage.GetMarketData()
        T.truthy(data, dataReason)
        T.equal(data.schemaVersion, 2, "storage initializes canonical market envelope")
        T.equal(data.revision, 0, "storage starts at market revision 0")
        T.equal(data.ignoredField, nil, "storage drops unknown envelope fields")
        local normalizedSeed = DTCommon.MarketSchema.NormalizeMarketStore(modData[marketKey])
        T.equal(normalizedSeed.markets.community_seed.profileID, "farm",
            "schema keeps partial market defaults")
        T.equal(normalizedSeed.markets.community_seed.ignoredField, nil,
            "schema drops unknown market fields")
        data.markets.community_seed = normalizedSeed.markets.community_seed

        local alpha, created = Registry.GetOrCreate("community_alpha", {
            profileID = "farm",
            wealth = 0.75,
        })
        T.truthy(alpha, "active canonical settlement creates a market")
        T.equal(created, true, "new market reports creation")
        T.equal(alpha.settlementID, "community_alpha",
            "market stores the canonical settlement ID")
        T.equal(alpha.profileID, "farm", "market stores its profile")
        T.equal(Storage.GetMarketData().revision, 1,
            "market creation advances the persistent envelope revision")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "market creation schedules coalesced market projection sync")

        local sameAlpha, createdAgain = Registry.GetOrCreate("community_alpha", {
            profileID = "military",
        })
        T.equal(createdAgain, false, "existing market is not recreated")
        T.equal(sameAlpha.profileID, "farm", "existing profile is preserved")
        T.equal(Storage.GetMarketData().revision, 1,
            "reading an existing market does not write")

        sameAlpha.categories.food = { supply = 0, demand = 1 }
        local persistedAlpha = Registry.Get("community_alpha")
        T.equal(persistedAlpha.categories.food, nil,
            "market reads return a protected normalized copy")

        local beta, betaCreated = Registry.GetOrCreate("community_beta", "military")
        T.truthy(beta, "second active settlement creates a market")
        T.equal(betaCreated, true, "second market reports creation")
        T.equal(beta.profileID, "military", "second profile persists")

        local listed = Registry.List()
        T.equal(#listed, 3, "bounded registry lists all current markets")
        T.equal(listed[1].settlementID, "community_alpha",
            "registry list is deterministic")
        T.equal(listed[2].settlementID, "community_beta",
            "registry list remains sorted")
        T.equal(listed[3].settlementID, "community_seed",
            "migrated market remains registered")

        local committed, commitReason = Registry.Commit("community_alpha", {
            profileID = "farm",
            categories = { Food = { supply = 0.9, demand = 0.2 } },
        }, 0)
        T.truthy(committed, commitReason)
        T.equal(committed.revision, 1, "market commit advances its own revision")
        T.equal(committed.categories.Food.supply, 0.9,
            "market commit stores bounded category pressure")
        local stale, staleReason = Registry.Commit("community_alpha", {
            profileID = "farm",
        }, 0)
        T.equal(stale, nil, "stale market commits are rejected")
        T.equal(staleReason, "market_revision_conflict",
            "stale market commits have a stable reason")

        local diagnostics, diagnosticReason = Registry.Diagnostics()
        T.truthy(diagnostics, diagnosticReason)
        T.equal(diagnostics.marketCount, 3, "market diagnostics count records")
        T.equal(diagnostics.categoryCount, 1,
            "market diagnostics count compact categories")

        local closed, closedReason = Registry.GetOrCreate("community_closed", "farm")
        T.equal(closed, nil, "inactive settlement cannot create market state")
        T.equal(closedReason, "settlement_not_found",
            "inactive settlement rejection is explicit")

        authority = false
        local denied, deniedReason = Registry.GetOrCreate("community_beta", "farm")
        T.truthy(denied, "existing market remains readable on a client")
        T.equal(deniedReason, false, "client read does not attempt creation")
        local missing, missingReason = Registry.GetOrCreate("community_alpha_new", "farm")
        T.equal(missing, nil, "client cannot create a market")
        T.equal(missingReason, "server_authority_required",
            "client market creation is server-authoritative")
    end)

    T.test("two_settlement_exchange", function()
        -- uses shared kernel T
        local loadSource = T.load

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
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
                    return record and cloneRecord(record) or nil
                end
            end

            function store:count(fullType)
                local typeID = ({
                    ["Base.CannedBeans"] = 1,
                    ["Base.Unrelated"] = 2,
                })[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end

            function store:remove(fullType, quantity)
                local typeID = ({
                    ["Base.CannedBeans"] = 1,
                    ["Base.Unrelated"] = 2,
                })[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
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

        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local modData = {}
        local transmissions = {}
        local authority = true
        local record = {
            v = 0,
            b = 20,
            i = { rows = { { [1] = 2, [2] = 3 } } },
        }

        local Inventory = {
            getItemFullType = function(typeID)
                if typeID == 1 then return "Base.CannedBeans" end
                if typeID == 2 then return "Base.Unrelated" end
                return nil
            end,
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
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            MarketSchema = loadSource(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
            MarketProfiles = loadMarketProfiles(),
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }
        PH = {
            Communities = {
                Get = function(id)
                    if id == "settlement_a" or id == "settlement_b" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            error("unexpected module in two-settlement storage: " .. tostring(moduleName))
        end
        local Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.SettlementMarket = Registry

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
                return nil
            end,
        })
        local Catalog = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.MarketSenseGateway = Catalog
        DTCommon.TraderSupport = {}
        DTCommon.CoreActorPolicy = {
            PriceContext = function() return { relationshipModifier = 0 } end,
        }
        DTCommon.TraderStock = {
            Quote = function(_, operation)
                return { ok = true, unitPrice = operation == "BUY" and 10 or 5 }
            end,
            EncodeItem = function(fullType, quantity)
                if fullType == "Base.CannedBeans" then
                    return { [1] = 1, [2] = quantity }
                end
                return nil, "item_type_unavailable"
            end,
            SaveAndTransmit = function() end,
        }
        DTCommon.TraderService = {
            GetRecord = function() return record end,
        }

        local savedExchangeRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in two-settlement exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedExchangeRequire

        local farm, farmCreated = Registry.GetOrCreate("settlement_a", "farm")
        local military, militaryCreated = Registry.GetOrCreate("settlement_b", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm market creation is persisted")
        T.equal(militaryCreated, true, "military market creation is persisted")
        T.truthy(Catalog.IsReady(),
            "exchange uses the canonical MarketSense gateway")
        T.falsy(Catalog.Diagnostics().persistentUniverseState,
            "exchange gateway owns no shadow catalog")

        local arrivedFarm, farmReason = Exchange.Execute(
            "trader:two-settlement", "settlement_a", { now = 10 })
        T.truthy(arrivedFarm, farmReason)
        T.equal(arrivedFarm.changed, true, "farm visit acquires food")
        T.equal(record.v, 1, "farm visit increments stock once")
        T.equal(record.b, 10, "farm acquisition uses the trader budget")
        local afterFarm = Storage.LoadInventory(record)
        T.equal(afterFarm:count("Base.CannedBeans"), 1,
            "farm visit adds one food unit")
        T.equal(afterFarm:count("Base.Unrelated"), 3,
            "farm visit preserves unrelated stock")
        local farmAfter = Registry.Get("settlement_a")
        near(farmAfter.categories.Food.supply, 0.8,
            "farm visit lowers local food surplus")
        near(farmAfter.categories.Food.demand, 0.27,
            "farm visit raises local food demand")

        local arrivedMilitary, militaryReason = Exchange.Execute(
            "trader:two-settlement", "settlement_b", { now = 20 })
        T.truthy(arrivedMilitary, militaryReason)
        T.equal(arrivedMilitary.changed, true, "military visit disposes carried food")
        T.equal(record.v, 2, "military visit increments stock once")
        T.equal(record.b, 15, "military disposal credits the trader")
        local afterMilitary = Storage.LoadInventory(record)
        T.equal(afterMilitary:count("Base.CannedBeans"), 0,
            "military visit disposes the carried food")
        T.equal(afterMilitary:count("Base.Unrelated"), 3,
            "military visit preserves unrelated stock")
        local militaryAfter = Registry.Get("settlement_b")
        near(militaryAfter.categories.Food.supply, 0.4,
            "military visit raises local food supply")
        near(militaryAfter.categories.Food.demand, 0.73,
            "military visit lowers local food demand")

        T.installMemoryStorage()
        T.truthy(Storage.SaveAll(true), "save two-settlement stores before reload")
        local savedReloadRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_SettlementMarket_GrowthAndFlow" then
                return savedReloadRequire(moduleName)
            end
            error("unexpected module during two-settlement reload: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        DTCommon.Storage = reloadedStorage
        local reloadedRegistry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        require = savedReloadRequire
        T.truthy(reloadedStorage.LoadAll(), "load two-settlement stores after reload")
        DTCommon.SettlementMarket = reloadedRegistry
        local reloadedFarm = reloadedRegistry.Get("settlement_a")
        local reloadedMilitary = reloadedRegistry.Get("settlement_b")
        T.truthy(reloadedFarm, "farm market survives a storage reload")
        T.truthy(reloadedMilitary, "military market survives a storage reload")
        near(reloadedFarm.categories.Food.supply, farmAfter.categories.Food.supply,
            "reloaded farm pressure remains exact")
        near(reloadedMilitary.categories.Food.supply,
            militaryAfter.categories.Food.supply,
            "reloaded military pressure remains exact")
        local reloadedStock = reloadedStorage.LoadInventory(record)
        T.equal(reloadedStock:count("Base.CannedBeans"), 0,
            "reloaded trader stock keeps the exchanged result")
        T.equal(reloadedStock:count("Base.Unrelated"), 3,
            "reloaded trader stock keeps unrelated goods")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "market persistence scheduled coalesced sync")
    end)

    T.test("ph_settlement_trader_staffing", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local SHARED =
            T.path("ProjectHoomans", "shared", "PH/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PH/")
        local DTLIVE =
            T.path("DTLive", "server", "DTLive/")

        local worldHour = 420
        local globalData = {}

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function ZombRand() return 11 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnGameStart = { Add = function() end },
            OnSave = { Add = function() end },
        }

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PH = {}
        T.load(SHARED .. "Base/PH_Core.lua")
        T.load(SHARED .. "Relationships/PH_EntityRef.lua")
        T.load(SHARED .. "Factions/PH_FactionConstants.lua")
        T.load(SHARED .. "Factions/PH_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PC_FactionBanners"
        T.load(SHARED .. "Factions/PH_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PH_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PH_FactionTypes.lua")
        T.load(SHARED .. "Communities/PH_CommunityConstants.lua")

        local Types = PH.FactionTypes
        local Archetypes = PH.FactionArchetypes
        local Constants = PH.FactionConstants
        local CommunityConstants = PH.CommunityConstants

        local dirty = {}
        PH.Registry = {
            Data = {},
            DirtyByID = dirty,
        }
        function PH.Registry.Get(id)
            return PH.Registry.Data[tostring(id)]
        end
        function PH.Registry.EnsureLoaded() return true end
        function PH.Registry.MarkDirty(record, _domain)
            record.recordRevision = (tonumber(record.recordRevision) or 0) + 1
            return true
        end

        local function newNPC(id)
            local record = {
                id = id,
                name = id,
                alive = true,
                tacticalClass = "neutral",
                affiliation = Types.NewAffiliation(),
                recordRevision = 0,
                presenceRevision = 1,
            }
            PH.Registry.Data[id] = record
            return record
        end

        T.load(SERVER .. "Factions/PH_FactionService.lua")

        local factionIndex = 0
        PH.Factions.IDGenerator = function()
            factionIndex = factionIndex + 1
            return "faction_staffing_" .. tostring(factionIndex)
        end

        -- The settlement roster helpers live with the director they belong to.
        PH.CommunityDirector = PH.CommunityDirector or { Internal = {} }
        PH.Communities = PH.Communities or {}
        T.load(SERVER .. "Communities/CommunityDirector/PH_CommunityDirector_Core.lua")
        T.load(DTLIVE .. "DTLive_SettlementTraderStaffing.lua")

        local H = PH.CommunityDirector.Internal
        local Factions = PH.Factions
        local Staffing = PH.SettlementTraderStaffing

        -- 1. Role model: a settlement may hold a trader, and a member with no job is a
        --    civilian, while unrelated archetypes keep their own defaults.
        T.truthy(Constants.VALID_ROLES.trader, "trader is a valid faction role")
        T.equal(Constants.VALID_ROLES.worker, nil, "worker is not a faction role")
        T.equal(Archetypes.Get("settler").defaultRole, "civilian",
            "settler default role is a civilian")
        T.truthy(Archetypes.Get("settler").allowedRoles.trader,
            "settler allows a trader")
        T.equal(Archetypes.Get("settler").allowedRoles.worker, nil,
            "settler has no worker role")
        T.equal(Archetypes.Get("refugee").defaultRole, "civilian",
            "refugee default role is a civilian")
        T.truthy(Archetypes.Get("refugee").allowedRoles.trader,
            "refugee allows a trader")
        T.equal(Archetypes.Get("looter").defaultRole, "civilian",
            "looter roster unchanged")
        T.falsy(Archetypes.Get("looter").allowedRoles.trader,
            "looter camps stay coercion-only")
        T.falsy(Archetypes.Get("trader"),
            "Hoomans does not own the Dynamic Trading profile")

        -- 2. Settlement roster: leader, trader, guard, then specialists, then civilians.
        T.equal(H.FactionRole("settler", 1), "leader", "settlement leader slot")
        T.equal(H.FactionRole("settler", 2), "trader", "settlement trader slot")
        T.equal(H.FactionRole("settler", 3), "guard", "settlement guard slot")
        T.equal(H.FactionRole("settler", 4), "medic", "settlement medic slot")
        T.equal(H.FactionRole("settler", 10), "civilian",
            "a member with no job is a civilian")
        T.equal(H.FactionRole("refugee", 1), "leader", "refugee leader slot")
        T.equal(H.FactionRole("refugee", 2), "trader", "refugee trader slot")
        T.equal(H.FactionRole("refugee", 7), "civilian",
            "refugee member with no job is a civilian")
        T.equal(H.FactionRole("looter", 2), "raider", "looter roster unchanged")

        -- 3. Community roles derive from the faction role instead of a second table.
        T.equal(H.CommunityRole("leader"), "resident", "leader community role")
        T.equal(H.CommunityRole("guard"), "guard", "guard community role")
        T.equal(H.CommunityRole("medic"), "medic", "medic community role")
        T.equal(H.CommunityRole("trader"), "resident", "trader community role")
        T.equal(H.CommunityRole("farmer"), "resident", "farmer community role")
        T.equal(H.CommunityRole("worker"), "resident",
            "unknown faction role falls back to resident")
        T.equal(H.CommunityRole("civilian"), "resident", "civilian community role")
        T.truthy(CommunityConstants.VALID_ROLES[H.CommunityRole("trader")],
            "derived community role is valid")
        T.truthy(CommunityConstants.VALID_ROLES[H.CommunityRole("leader")],
            "derived leader community role is valid")

        -- 4. The role service now accepts a settlement trader and still rejects junk.
        local function createSettlement(archetypeID, roles, name)
            local ok, reason, faction = Factions.Create({
                name = name or ("Roster " .. tostring(archetypeID)),
                archetypeID = archetypeID,
                createdAt = worldHour,
            })
            T.truthy(ok, "create faction " .. tostring(archetypeID)
                .. " reason=" .. tostring(reason))
            local ids = {}
            for index = 1, #roles do
                local record = newNPC(
                    "npc_" .. tostring(faction.id)
                        .. "_" .. tostring(#ids + 1)
                )
                local added, addReason = Factions.AddNPC(
                    faction.id, record.id, { role = roles[index] })
                T.truthy(added, "add " .. tostring(roles[index])
                    .. " reason=" .. tostring(addReason))
                ids[#ids + 1] = record.id
            end
            return faction, ids
        end

        local legacy, legacyIDs = createSettlement(
            "settler", { "leader", "guard", "civilian" }, "Legacy Settlement")
        T.equal(
            Factions.GetNPCAffiliation(legacyIDs[3]).role,
            "civilian",
            "legacy member keeps its civilian role"
        )
        local promoted, promoteReason = Factions.SetNPCRole(legacyIDs[3], "trader")
        T.truthy(promoted, "settler accepts a trader role: "
            .. tostring(promoteReason))
        T.equal(Factions.GetNPCAffiliation(legacyIDs[3]).role, "trader",
            "trader role stored")
        local rejected, rejectReason = Factions.SetNPCRole(legacyIDs[1], "not_a_role")
        T.falsy(rejected, "unknown role rejected")
        T.equal(rejectReason, "role_not_allowed", "unknown role reason")

        -- 5. EnsureTrader reconciles a legacy settlement through the staffed path.
        local staffed, staffedReason = Staffing.EnsureTrader(legacy.id, worldHour)
        T.truthy(staffed, "legacy settlement staffed: " .. tostring(staffedReason))
        T.equal(staffedReason, "already_staffed",
            "an existing trader is not replaced")
        T.equal(Staffing.TraderMember(legacy.id), legacyIDs[3], "trader member lookup")

        local fresh, freshIDs = createSettlement(
            "settler", { "leader", "guard", "civilian" }, "Fresh Settlement")
        T.falsy(Staffing.TraderMember(fresh.id), "fresh settlement has no trader yet")
        local assigned, assignedReason = Staffing.EnsureTrader(fresh.id, worldHour)
        T.truthy(assigned, "civilian promoted: " .. tostring(assignedReason))
        T.equal(assignedReason, "trader_assigned", "assignment reason")
        T.equal(Staffing.TraderMember(fresh.id), freshIDs[3],
            "the member with no job became the trader")

        local small = createSettlement(
            "settler", { "leader", "guard" }, "Small Settlement")
        local smallOK, smallReason = Staffing.EnsureTrader(small.id, worldHour)
        T.falsy(smallOK, "a two member settlement is left alone")
        T.equal(smallReason, "too_small", "too small reason")

        local camp = createSettlement(
            "looter", { "leader", "raider", "civilian" }, "Looter Camp")
        local campOK, campReason = Staffing.EnsureTrader(camp.id, worldHour)
        T.falsy(campOK, "looter camps do not trade")
        T.equal(campReason, "archetype_not_eligible", "looter reason")

        local mobileFaction = createSettlement(
            "settler", { "leader", "trader", "guard" }, "Mobile Group")
        Factions.Registry.byID[mobileFaction.id].mobile = { active = true }
        local mobileOK, mobileReason = Staffing.EnsureTrader(mobileFaction.id, worldHour)
        T.falsy(mobileOK, "mobile groups are not settlements")
        T.equal(mobileReason, "mobile_group", "mobile reason")

        local ready = createSettlement(
            "settler", { "leader", "trader", "civilian" }, "Ready Settlement")
        local readyOK, readyReason = Staffing.EnsureTrader(ready.id, worldHour)
        T.truthy(readyOK, "already staffed settlement accepted")
        T.equal(readyReason, "already_staffed", "already staffed reason")

        -- 6. The bounded pass reports exactly what it did.
        local pending, pendingIDs = createSettlement(
            "settler", { "leader", "guard", "civilian", "civilian" }, "Pending Settlement")
        local summary = Staffing.Reconcile(worldHour)
        T.equal(summary.scanned, 7, "reconcile scanned every faction")
        T.equal(summary.staffed, 1, "reconcile staffed the pending settlement")
        T.equal(summary.alreadyStaffed, 3, "reconcile skipped staffed settlements")
        T.equal(summary.tooSmall, 1, "reconcile skipped the small settlement")
        T.equal(summary.skipped, 2, "reconcile skipped camp and mobile group")
        T.equal(summary.failed, 0, "reconcile had no failures")
        T.equal(summary.truncated, false, "reconcile stayed inside its budget")
        T.equal(Staffing.TraderMember(pending.id), pendingIDs[3],
            "reconcile promoted a member with no job")
        T.equal(Staffing.MINIMUM_MEMBERS, 3, "minimum roster documented")

        -- 7. A second pass changes nothing.
        local second = Staffing.Reconcile(worldHour)
        T.equal(second.staffed, 0, "second pass is a no-op")
        T.equal(second.failed, 0, "second pass has no failures")
        T.truthy(Staffing.StartHookRegistered, "world start hook registered")
    end)
end)

return T.finish("settlement_logistics.settlement_markets_recovery")
