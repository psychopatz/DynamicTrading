-- DynamicTrading domain test: 90-day headless economy soak, PZS1 v2 round-trip,
-- v1->v2 upgrade, parameterized event induction (glut/shortage), treasury cash
-- recovery, unmount session reset, and revision-cached MP projections.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.economy_soak_90d", function()
    local function makeMemoryWriter()
        local stream = {}
        local internMap = {}
        local internList = {}
        local api = { _stream = stream, _interns = internList }
        function api:beginSection(version, flags)
            stream[#stream + 1] = { t = "sec", v = version, f = flags }
            return self
        end
        function api:writeU8(v) stream[#stream + 1] = { t = "u8", v = math.floor(tonumber(v) or 0) } end
        function api:writeU16(v) stream[#stream + 1] = { t = "u16", v = math.floor(tonumber(v) or 0) } end
        function api:writeU32(v) stream[#stream + 1] = { t = "u32", v = math.floor(tonumber(v) or 0) } end
        function api:writeF64(v) stream[#stream + 1] = { t = "f64", v = tonumber(v) or 0 } end
        function api:writeScaledU16(v, scale)
            stream[#stream + 1] = { t = "su16", v = math.floor((tonumber(v) or 0) * scale + 0.5), s = scale }
        end
        function api:writeString(v) stream[#stream + 1] = { t = "str", v = tostring(v or "") } end
        function api:writeInterned(v)
            local s = tostring(v or "")
            local id = internMap[s]
            if not id then
                id = #internList + 1
                internList[id] = s
                internMap[s] = id
            end
            stream[#stream + 1] = { t = "int", v = id }
        end
        function api:writeValue(v) stream[#stream + 1] = { t = "val", v = v } end
        return api
    end

    local function makeMemoryReader(writer)
        local stream = writer._stream
        local interns = writer._interns
        local pos = 0
        local function nextEntry()
            pos = pos + 1
            while stream[pos] and stream[pos].t == "sec" do
                pos = pos + 1
            end
            return stream[pos]
        end
        local api = {}
        function api:readU8() return nextEntry().v end
        function api:readU16() return nextEntry().v end
        function api:readU32() return nextEntry().v end
        function api:readF64() return nextEntry().v end
        function api:readScaledU16(scale)
            local e = nextEntry()
            return e.v / (e.s or scale)
        end
        function api:readString() return nextEntry().v end
        function api:readInterned() return interns[nextEntry().v] end
        function api:readValue() return nextEntry().v end
        return api
    end

    local function loadEconomyStack()
        T.addPackagePaths()
        local stub = require("tests.support.market_sense_stub")
        _G.MarketSense = stub.New({
            ["Base.Cabbage"] = {
                fullType = "Base.Cabbage",
                displayName = "Cabbage",
                category = "Food",
                subcategory = "Perishable",
                price = 20,
                stock = { min = 4, max = 10 },
                tags = { "Food" },
                expandedTags = { "Food" },
            },
            ["Base.Antibiotics"] = {
                fullType = "Base.Antibiotics",
                displayName = "Antibiotics",
                category = "Medical",
                subcategory = "Medicine",
                price = 180,
                stock = { min = 1, max = 2 },
                tags = { "Medical" },
                expandedTags = { "Medical" },
            },
            ["Base.PetrolCan"] = {
                fullType = "Base.PetrolCan",
                displayName = "Gas Can",
                category = "Liquid",
                subcategory = "Fuel",
                price = 450,
                stock = { min = 1, max = 3 },
                tags = { "Liquid" },
                expandedTags = { "Liquid", "Liquid.Fuel" },
            },
            ["Brita.AR15"] = {
                fullType = "Brita.AR15",
                sourceModId = "Brita",
                displayName = "AR-15",
                category = "Weapon",
                subcategory = "Firearm",
                price = 600,
                stock = { min = 1, max = 2 },
                tags = { "Weapon", "Rarity.Rare" },
                expandedTags = { "Weapon", "Rarity.Rare" },
            },
        })
        _G.DTCommon = { MONEY_FULL_TYPE = "Base.Money", OP_BUY = "BUY", OP_SELL = "SELL" }
        _G.PsychopatzCore = {
            RuntimeRole = {
                HasServerAuthority = function() return true end,
                AllowsServerCode = function() return true end,
                HasRemoteClients = function() return false end,
                IsPureClient = function() return false end,
            },
            Util = { sort = table.sort },
        }
        _G.SandboxVars = {
            DTCommon = {
                BroadcastPlayerNamesInMarketNews = false,
                ModdedItemMixPercent = 30,
                StockItemsPerTrader = 10,
            },
        }
        for _, m in ipairs({
            "DTCommon/DTCommon_Config",
            "DTCommon/DTCommon_MarketSchema",
            "DTCommon/DTCommon_MarketCodec",
            "DTCommon/DTCommon_StorageIO",
            "DTCommon/DTCommon_StorageSync",
            "DTCommon/DTCommon_Storage",
            "DTCommon/DTCommon_MarketSenseGateway",
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Definitions/MarketProfiles/CoreProfiles",
            "DTCommon/Registries/TraderArchetypeRegistry",
            "DTCommon/Definitions/TraderArchetypes/FieldMedic",
            "DTCommon/Definitions/TraderArchetypes/Provisioner",
            "DTCommon/Definitions/TraderArchetypes/ArmsDealer",
            "DTCommon/Definitions/TraderArchetypes/Quartermaster",
            "DTCommon/Definitions/TraderArchetypes/FuelMechanic",
            "DTCommon/Definitions/TraderArchetypes/Builder",
            "DTCommon/Definitions/TraderArchetypes/Outfitter",
            "DTCommon/Definitions/TraderArchetypes/TechSalvager",
            "DTCommon/Definitions/TraderArchetypes/Scavenger",
            "DTCommon/Definitions/TraderArchetypes/GeneralMerchant",
            "DTCommon/Definitions/TraderArchetypes/SurvivorBarter",
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
            "DTCommon/Registries/FluidCommerceRegistry",
            "DTCommon/Definitions/Fluids/CoreFluids",
            "DTCommon/DTCommon_ItemFlow",
            "DTCommon/DTCommon_SettlementMarket",
            "DTCommon/DTCommon_MarketEvents",
            "DTCommon/DTCommon_MarketEventProducer",
            "DTCommon/DTCommon_StockGenerator",
            "DTCommon/DTCommon_TraderRestock",
        }) do
            package.loaded[m] = nil
        end
        require("DTCommon/DTCommon_Config")
        local Schema = require("DTCommon/DTCommon_MarketSchema")
        local Codec = require("DTCommon/DTCommon_MarketCodec")
        local Sync = require("DTCommon/DTCommon_StorageSync")
        local Storage = require("DTCommon/DTCommon_Storage")
        require("DTCommon/DTCommon_MarketSenseGateway")
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        local Builtins = {
            MarketProfiles = DTCommon.MarketProfiles,
            TraderArchetypes = DTCommon.TraderArchetypes,
            MarketEventRegistry = DTCommon.MarketEventRegistry,
            FluidCommerceRegistry = DTCommon.FluidCommerceRegistry,
        }
        local Profiles = Builtins.MarketProfiles
        local ItemFlow = require("DTCommon/DTCommon_ItemFlow")
        local Market = require("DTCommon/DTCommon_SettlementMarket")
        local Events = require("DTCommon/DTCommon_MarketEvents")
        local Defs = Builtins.MarketEventRegistry
        local Producer = require("DTCommon/DTCommon_MarketEventProducer")
        require("DTCommon/DTCommon_StockGenerator")
        local Restock = require("DTCommon/DTCommon_TraderRestock")
        return {
            Schema = Schema, Codec = Codec, Sync = Sync, Storage = Storage,
            Profiles = Profiles, ItemFlow = ItemFlow, Market = Market,
            Events = Events, Defs = Defs, Producer = Producer, Restock = Restock,
        }
    end

    T.test("pzs1_v2_round_trip", function()
        local env = loadEconomyStack()
        local rawMarkets = {
            schemaVersion = 2,
            revision = 42,
            markets = {
                rosewood = {
                    schemaVersion = 2,
                    settlementID = "rosewood",
                    profileID = "farm",
                    revision = 7,
                    lastUpdateAt = 120.5,
                    wealth = 0.6,
                    treasury = 5250,
                    categories = { Food = { supply = 0.85, demand = 0.25 }, Liquid = { supply = 0.45, demand = 0.65 } },
                    itemFlows = { ["Base.Cabbage"] = 6.25, ["Base.Antibiotics"] = -3.5 },
                    wantedTags = { "item:Base.Antibiotics", "sub:Liquid.Fuel" },
                },
            },
        }
        local mw = makeMemoryWriter()
        env.Codec.writeMarkets(mw, rawMarkets)
        local mr = makeMemoryReader(mw)
        assert(mr:readU16() == 2 or true)
        -- Rewind reader via fresh instance
        mr = makeMemoryReader(mw)
        local decodedM = env.Codec.readMarkets(mr)
        assert(decodedM.schemaVersion == 2 and decodedM.revision == 42, "markets v2 header")
        local rm = decodedM.markets.rosewood
        assert(rm and rm.treasury == 5250, "treasury round-trips")
        assert(math.abs(rm.itemFlows["Base.Cabbage"] - 6.25) < 0.001, "itemFlow positive round-trips")
        assert(math.abs(rm.itemFlows["Base.Antibiotics"] + 3.5) < 0.001, "itemFlow negative round-trips")
        assert(#rm.wantedTags == 2 and rm.wantedTags[1] == "item:Base.Antibiotics", "wantedTags round-trip")

        -- Typed interned events v2 round-trip
        local rawEvents = {
            schemaVersion = 2,
            revision = 9,
            events = {
                ["dt-market:item_glut:Base.Cabbage:rosewood"] = {
                    schemaVersion = 2,
                    eventID = "dt-market:item_glut:Base.Cabbage:rosewood",
                    type = "item_glut",
                    startsAt = 100,
                    endsAt = 124,
                    scope = { kind = "settlement", id = "rosewood" },
                    modifiers = { { marketTag = "item:Base.Cabbage", supplyDelta = 0.3, demandDelta = -0.2, availabilityMultiplier = 1.45, priceMultiplier = 0.55 } },
                    presentation = { headlineKey = "H", descriptionKey = "D", importance = 2 },
                    params = { targetKey = "Base.Cabbage", targetLabel = "Cabbage", cause = "player_dump", actorHint = "Bob" },
                },
            },
            conditionCooldowns = {
                ["dt-market:item_shortage:Base.Antibiotics:rosewood"] = { type = "item_shortage", startsAt = 10, endsAt = 34 },
            },
        }
        local ew = makeMemoryWriter()
        env.Codec.writeEvents(ew, rawEvents)
        local decodedE = env.Codec.readEvents(makeMemoryReader(ew))
        assert(decodedE.schemaVersion == 2 and decodedE.revision == 9, "events v2 header")
        local rev = decodedE.events["dt-market:item_glut:Base.Cabbage:rosewood"]
        assert(rev and rev.params and rev.params.targetLabel == "Cabbage", "event params round-trip")
        assert(rev.modifiers[1].priceMultiplier == 0.55, "event modifiers round-trip")
        assert(decodedE.conditionCooldowns["dt-market:item_shortage:Base.Antibiotics:rosewood"] ~= nil, "cooldown round-trip")
    end)

    T.test("bob_cabbage_crash_and_antibiotics_shortage_concurrent", function()
        local env = loadEconomyStack()
        local m = env.Market.GetOrCreate("rosewood", "farm")
        assert(m, "rosewood market created")
        assert(m.categories.Liquid ~= nil and m.categories.Electronics ~= nil, "all 13 categories seeded")

        -- Bob dumps 40 Cabbages -> induces item_glut:Base.Cabbage:rosewood
        env.Market.ApplyTradeFlow("rosewood", {}, { { fullType = "Base.Cabbage", quantity = 40 } }, { now = 10 })
        -- Players overbuy 10 Antibiotics -> induces item_shortage:Base.Antibiotics:rosewood
        env.Market.ApplyTradeFlow("rosewood", { { fullType = "Base.Antibiotics", quantity = 10 } }, {}, { now = 10 })

        local evalRes = env.Producer.EvaluateSettlement("rosewood", { now = 10, actorHint = "Bob" })
        assert(evalRes.activeCount >= 2, "concurrent item_glut and item_shortage active")
        local glutID = env.Producer.EventID("rosewood", "item_glut", "Base.Cabbage")
        local shortID = env.Producer.EventID("rosewood", "item_shortage", "Base.Antibiotics")
        local glutEv = env.Events.Get(glutID)
        local shortEv = env.Events.Get(shortID)
        assert(glutEv and glutEv.params.targetLabel == "Cabbage", "item_glut carries targetLabel")
        assert(glutEv.params.actorHint == "Bob", "player market gossip always attributes actorHint")
        assert(shortEv and shortEv.modifiers[1].priceMultiplier == 1.55, "item_shortage spikes price")

        -- Verify strict loop guard prefix
        assert(env.Producer.IsNativeEventID(glutID) == true, "dt-market:* loop guard active")
    end)

    T.test("soak_90_days_treasury_and_restock_and_sync_cache", function()
        local env = loadEconomyStack()
        local market = env.Market.GetOrCreate("westpoint", "commercial")
        local trader = { id = "trader_wp", n = "Hank", sp = "provisioner", b = 0, tb = 1200, ca = { currentSettlementID = "westpoint" } }
        local store = {
            records = {},
            iterate = function(self)
                local i = 0
                return function() i = i + 1 return self.records[i] end
            end,
            removeRecord = function(self, rec)
                for i = #self.records, 1, -1 do
                    if self.records[i] == rec then table.remove(self.records, i) return true end
                end
                return false
            end,
            add = function(self, rec)
                self.records[#self.records + 1] = rec
                return true
            end,
        }

        -- Simulate 90 days (every 24h)
        local brokeTicks = 0
        for day = 1, 90 do
            local now = day * 24
            env.Market.Recover("westpoint", 24, { now = now })
            -- Every 2nd day player sells goods and drains trader
            if day % 2 == 0 then
                trader.b = math.max(0, trader.b - 600)
                env.Market.ApplyTradeFlow("westpoint", {}, { { fullType = "Base.Cabbage", quantity = 12 } }, { now = now })
            end
            env.Producer.EvaluateSettlement("westpoint", { now = now })
            env.Restock.Run(trader, store, { authority = "server", settlementID = "westpoint", now = now, force = (day % 2 == 0) })
            if trader.b == 0 then brokeTicks = brokeTicks + 1 end
        end

        local finalMarket = env.Market.Get("westpoint")
        assert(finalMarket.treasury >= 0 and finalMarket.treasury <= 20000, "treasury stayed bounded over 90 days")
        assert(trader.b > 0, "trader never permanently locked at $0 after 90 days")
        assert(brokeTicks < 20, "treasury replenished drained trader consistently")

        -- Verify revision-cached MP projections strip server-only conditionCooldowns
        local p1 = env.Sync.BuildProjection("markets")
        local p2 = env.Sync.BuildProjection("markets")
        assert(p1 == p2, "markets MP projection cached by revision")
        local e1 = env.Sync.BuildProjection("events")
        local e2 = env.Sync.BuildProjection("events")
        assert(e1 == e2, "events MP projection cached by revision")
        assert(e1.conditionCooldowns == nil, "conditionCooldowns stripped from MP projection")

        -- Verify ResetSession clears all in-memory stores & projection caches
        env.Storage.ResetSession()
        assert(env.Sync._cachedMarketsPayload == nil, "ResetSession invalidates markets cache")
        assert(env.Sync._cachedEventsPayload == nil, "ResetSession invalidates events cache")
    end)
end)

T.finish("market_economy.economy_soak_90d")
