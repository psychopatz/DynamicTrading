-- DynamicTrading domain test: common/ modular registries, S1-S10 split-system
-- consolidation, third-party addon extensibility, Core Trade UI quoteRowTotal
-- parity, and live gameloop wiring.
-- @allow-fault-injection: stubs ConvoDSL.RegisterModSource to verify addon registration
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.modular_registry_wiring", function()
    local function loadStack()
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
            },
            ["Base.Coffee2"] = {
                fullType = "Base.Coffee2",
                displayName = "Coffee",
                category = "Beverage",
                subcategory = "Hot",
                price = 45,
                stock = { min = 1, max = 3 },
            },
            ["Base.PetrolCan"] = {
                fullType = "Base.PetrolCan",
                displayName = "Gas Can",
                category = "Liquid",
                subcategory = "Fuel",
                price = 450,
                stock = { min = 1, max = 3 },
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
        for _, m in ipairs({
            "DTCommon/DTCommon_Config",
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
            "DTCommon/DTCommon_MarketSchema",
            "DTCommon/DTCommon_MarketCodec",
            "DTCommon/DTCommon_StorageIO",
            "DTCommon/DTCommon_StorageSync",
            "DTCommon/DTCommon_Storage",
            "DTCommon/DTCommon_MarketSenseGateway",
            "DTCommon/DTCommon_ItemFlow",
            "DTCommon/DTCommon_SettlementMarket",
            "DTCommon/DTCommon_MarketEvents",
            "DTCommon/DTCommon_MarketEventProducer",
            "DTCommon/DTCommon_MarketEventPresentation",
            "DTCommon/DTCommon_MarketPricing",
            "DTCommon/DTCommon_StockGenerator",
            "DTCommon/DTCommon_TraderStock",
            "DTCommon/DTCommon_FluidService",
            "DTCommon/DTCommon_WantedOrders",
        }) do
            package.loaded[m] = nil
        end
        require("DTCommon/DTCommon_Config")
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
        local ProfileReg = Builtins.MarketProfiles
        local SpecReg = Builtins.TraderArchetypes
        local EventReg = Builtins.MarketEventRegistry
        local FluidReg = Builtins.FluidCommerceRegistry

        require("DTCommon/DTCommon_MarketSchema")
        require("DTCommon/DTCommon_MarketCodec")
        local Storage = require("DTCommon/DTCommon_Storage")
        require("DTCommon/DTCommon_MarketSenseGateway")
        require("DTCommon/DTCommon_ItemFlow")
        local Market = require("DTCommon/DTCommon_SettlementMarket")
        local Events = require("DTCommon/DTCommon_MarketEvents")
        local Producer = require("DTCommon/DTCommon_MarketEventProducer")
        local Presentation = require("DTCommon/DTCommon_MarketEventPresentation")
        local Pricing = require("DTCommon/DTCommon_MarketPricing")
        require("DTCommon/DTCommon_StockGenerator")
        local Stock = require("DTCommon/DTCommon_TraderStock")
        local FluidService = require("DTCommon/DTCommon_FluidService")
        local Wanted = require("DTCommon/DTCommon_WantedOrders")
        return {
            ProfileReg = ProfileReg, SpecReg = SpecReg, EventReg = EventReg, FluidReg = FluidReg,
            Storage = Storage, Market = Market, Events = Events, Producer = Producer,
            Presentation = Presentation, Pricing = Pricing, Stock = Stock,
            FluidService = FluidService, Wanted = Wanted,
        }
    end

    T.test("third_party_addon_event_fluid_profile_and_convo_without_dt_edits", function()
        local env = loadStack()
        local okAddon, addonID = DTCommon.RegisterEventAddon("CoffeeMod")
        assert(okAddon == true and addonID == "CoffeeMod", "addon accepted without ConvoDSL")

        -- Register custom profile
        assert(DTCommon.RegisterMarketProfile("harbor", {
            wealth = 0.72,
            categories = {
                Food = { supply = 0.70, demand = 0.40 },
                Beverage = { supply = 0.30, demand = 0.80 },
                Liquid = { supply = 0.75, demand = 0.45 },
            },
        }))
        local harbor = env.Market.GetOrCreate("port_ky", "harbor")
        assert(harbor and harbor.profileID == "harbor" and harbor.wealth == 0.72, "custom profile works")

        -- Register custom B42 fluid
        assert(DTCommon.RegisterFluidCommerce("Biodiesel", {
            baseRatePerLiter = 36,
            selector = "sub:Liquid.Fuel",
            fluidCapacity = 10,
            category = "Liquid",
        }))
        local fq = env.FluidService.QuoteTransfer("Biodiesel", 4, "BUY", {
            categories = { Liquid = { supply = 0.2, demand = 0.8 } },
            eventModifiers = { { marketTag = "sub:Liquid.Fuel", priceMultiplier = 1.25 } },
        })
        assert(fq.ok and fq.selector == "sub:Liquid.Fuel" and fq.totalPrice > 36 * 4, "custom fluid quotes via FluidCommerceRegistry")

        -- Register custom market event with custom evaluate/shouldClear trigger
        local crazeActive = true
        assert(DTCommon.RegisterMarketEvent("coffee_craze", {
            type = "coffee_craze",
            convoTopic = "coffee_craze_topic",
            importance = 4,
            headlineFallback = "{target} craze in {settlement}",
            defaultCause = "rumor",
            trigger = {
                kind = "custom",
                targetKey = "Base.Coffee2",
                targetLabel = "Coffee",
                durationHours = 18,
                cooldownHours = 36,
                evaluate = function(market) return crazeActive and market.wealth >= 0.5 end,
                shouldClear = function() return not crazeActive end,
            },
            buildModifiers = function(targetKey)
                return { { marketTag = "item:" .. targetKey, supplyDelta = -0.25, demandDelta = 0.35, priceMultiplier = 1.50 } }
            end,
        }))

        local res = env.Producer.EvaluateSettlement("port_ky", { now = 10 })
        assert(#res.created >= 1, "custom coffee_craze triggered automatically")
        local summary = env.Presentation.Summary("port_ky", nil, { now = 10 })
        local top = summary.events[1]
        assert(top.eventType == "coffee_craze", "importance=4 coffee_craze leads summary")
        assert(top.convoTopic == "coffee_craze_topic", "convoTopic preserved from registry")
        assert(top.displayHeadline == "Coffee craze in port_ky", "registry headline template interpolated")

        -- Modded shortage event automatically surfaces as a WantedOrder without hardcoding its type
        local wantedOrders = env.Wanted.GenerateForSettlement("port_ky", { now = 10 })
        assert(#wantedOrders >= 1 and wantedOrders[1].selector == "item:Base.Coffee2",
            "modded shortage event automatically generates WantedOrder")

        -- Clear via custom shouldClear hook
        crazeActive = false
        local clearedRes = env.Producer.EvaluateSettlement("port_ky", { now = 12 })
        assert(#clearedRes.cleared >= 1, "custom shouldClear cleared event")
    end)

    T.test("trade_windfall_and_zero_double_stacking", function()
        local env = loadStack()
        local m = env.Market.GetOrCreate("rich_town", "commercial")
        m.categories.Food = { supply = 0.15, demand = 0.90 }
        env.Market.Commit("rich_town", m, m.revision)

        -- S1: Repeated EvaluateSettlement calls stay idempotent on canonical dt-market:* prefix
        assert(env.Producer.Evaluate == nil, "legacy Producer.Evaluate alias removed")
        env.Producer.EvaluateSettlement("rich_town", { now = 10, worldSeed = "seed-windfall" })
        env.Producer.EvaluateSettlement("rich_town", { now = 10, worldSeed = "seed-windfall" })
        local active = env.Events.ListActive("rich_town", nil, { now = 10 }) or {}
        local foodCount = 0
        for i = 1, #active do
            assert(string.sub(active[i].eventID, 1, 10) == "dt-market:", "only canonical dt-market:* prefix emitted")
            if active[i].type == "category_shortage" and active[i].params and active[i].params.targetKey == "Food" then
                foodCount = foodCount + 1
            end
        end
        assert(foodCount == 1, "zero double-stacking of Food shortage")

        -- L1: CoreWorldEventProjection ignores canonical dt-market: prefix and dt-market source
        package.loaded["DTCommon/DTCommon_CoreWorldEventProjection"] = nil
        local CoreProj = require("DTCommon/DTCommon_CoreWorldEventProjection")
        assert(CoreProj.DT_NATIVE_PREFIX == "dt-market:", "CoreWorldEventProjection guards dt-market: prefix")
        assert(CoreProj.EXCLUDE_SOURCE == "dt-market", "CoreWorldEventProjection guards dt-market source")

        -- Verify trade_windfall fires deterministically for at least one world seed
        local windfallFired = false
        for s = 1, 40 do
            local sid = "wf_" .. s
            env.Market.GetOrCreate(sid, "commercial")
            local r = env.Producer.EvaluateSettlement(sid, { now = 200, worldSeed = "wf-" .. s })
            for _, eid in ipairs(r.created) do
                if string.find(eid, "trade_windfall", 1, true) then
                    windfallFired = true
                    break
                end
            end
            if windfallFired then break end
        end
        assert(windfallFired, "trade_windfall fired via registry opportunity trigger")
    end)

    T.test("specialty_context_hydration_and_trade_ui_quote_parity", function()
        local env = loadStack()
        env.Market.GetOrCreate("town_sp", "farm")
        local trader = {
            id = "t1",
            sp = "provisioner",
            tb = 1500,
            ca = { currentSettlementID = "town_sp", specialtyID = "provisioner" },
        }
        local ctx = env.Pricing.BuildContext(trader, nil)
        assert(ctx.specialty == "provisioner", "S2: MarketPricing.BuildContext hydrates context.specialty")

        -- S3: Core TradeEndpoint:quoteRowTotal matches server Stock.QuoteBatch to the exact dollar
        local coreRepo = os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore"
        package.path = coreRepo .. "/Contents/mods/PsychopatzCore/" .. T.runtime("DTCommon") .. "/media/lua/client/?.lua;"
            .. package.path
        package.preload["PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"] = function()
            return { BuildTradeStockRows = function(items) return items or {} end }
        end
        local Endpoint = require("PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint")
        local ep = Endpoint.New("t1", {
            snapshot = { pricingContext = ctx },
            quoteRowTotal = function(side, row, qty)
                local op = side == "sell" and "SELL" or "BUY"
                local q = env.Stock.QuoteBatch(row.fullType, op, qty, nil, ctx)
                return q.ok and q.totalPrice or (qty * row.unitPrice)
            end,
        })
        local serverQuote = env.Stock.QuoteBatch("Base.Cabbage", "SELL", 50, nil, ctx)
        local clientTotal = ep:quoteRowTotal("sell", { fullType = "Base.Cabbage", unitPrice = 14 }, 50)
        assert(clientTotal == serverQuote.totalPrice,
            "S3: client preview matches server slippage exactly: " .. clientTotal .. " vs " .. serverQuote.totalPrice)

        -- S8: Generic decorateRow formats priceTagText and tooltipText without Core knowing DT
        local row = { unitPrice = 20, priceTagText = "Wanted, Shortage", priceTooltip = "Wanted | Shortage" }
        ep:decorateRow("buy", row)
        assert(row.catalogCells.unitPrice == "$20 [Wanted, Shortage]", "priceTagText rendered on cell")
        assert(row.tooltipText == "Wanted | Shortage", "priceTooltip attached")
    end)

    T.test("unmount_resets_session_and_wanted_orders_autocommit", function()
        local env = loadStack()
        -- S6/S8: EvaluateSettlement auto-commits WantedOrders.wantedTags when events fire
        local m = env.Market.GetOrCreate("wanted_town", "farm")
        m.categories.Food = { supply = 0.10, demand = 0.92 }
        env.Market.Commit("wanted_town", m, m.revision)
        env.Producer.EvaluateSettlement("wanted_town", { now = 25 })
        local updated = env.Market.Get("wanted_town")
        local wantedCount = 0
        if type(updated.wantedTags) == "table" then
            for _ in pairs(updated.wantedTags) do wantedCount = wantedCount + 1 end
        end
        assert(wantedCount > 0, "S6: EvaluateSettlement auto-committed market.wantedTags")

        -- S9: StorageIO unmount callback resets Storage.ResetSession()
        local SM = require("PsychopatzCore/Storage/PsychopatzStoreManager")
        local capturedUnmount = nil
        local origReg = SM.registerUnmountCallback
        SM.registerUnmountCallback = function(id, fn)
            if id == "trading.storage" then capturedUnmount = fn end
            if type(origReg) == "function" then return origReg(id, fn) end
        end
        package.loaded["DTCommon/DTCommon_StorageIO"] = nil
        local StorageIO = require("DTCommon/DTCommon_StorageIO")
        StorageIO.resetRegistration()
        StorageIO.ensureRegistered()
        SM.registerUnmountCallback = origReg
        assert(type(capturedUnmount) == "function", "S9: trading.storage unmount callback registered")
        assert(env.Market.Get("wanted_town") ~= nil, "market present before unmount")
        capturedUnmount()
        assert(env.Market.Get("wanted_town") == nil, "S9: unmount callback cleared in-memory market cache")
    end)

    T.test("modder_guide_and_tl_dialogue_ship_inside_common", function()
        for _, p in ipairs({
            "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/README_MODDING.md",
            "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social/trader_market_rumors.lua",
            "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Text/TL/trader_social_tl.lua",
        }) do
            local fh = io.open(p, "r")
            assert(fh ~= nil, "expected shipped file: " .. p)
            fh:close()
        end
    end)

    T.test("live_snapshot_quote_parity_price_tags_caravan_disposal_and_resident_restock", function()
        local env = loadStack()
        -- Ensure settlement has high Food demand + Cabbage wanted tag
        local m = env.Market.GetOrCreate("live_town", "farm")
        m.categories.Food = { supply = 0.15, demand = 0.90 }
        m.wantedTags = { "item:Base.Cabbage" }
        env.Market.Commit("live_town", m, m.revision)

        local traderRec = {
            id = "live_trader",
            sp = "provisioner",
            tb = 1200,
            b = 1200,
            ca = { currentSettlementID = "live_town", homeSettlementID = "live_town", specialtyID = "provisioner" },
        }
        local ctx = env.Pricing.BuildContext(traderRec, nil, { settlementID = "live_town" })
        assert(ctx.settlementID == "live_town" and ctx.marketAvailable == true, "pricing context bound to live_town")

        -- 1. Build real SnapshotItems & SnapshotSellRows with ZERO pricingContext attached to snapshot
        local fakeStore = {
            iterate = function()
                local done = false
                return function()
                    if done then return nil end
                    done = true
                    return { "Base.Cabbage", 5, 0, nil, nil }
                end
            end,
        }
        local fakePhysical = {
            iterate = function()
                local idx = 0
                return function()
                    idx = idx + 1
                    if idx > 50 then return nil end
                    return {
                        getFullType = function() return "Base.Cabbage" end,
                        getID = function() return "cab_" .. tostring(idx) end,
                        getCount = function() return 1 end,
                    }
                end
            end,
        }
        local Inventory = require("PsychopatzCore/Inventory/PsychopatzInventory")
        local origGetFt = Inventory.getItemFullType
        Inventory.getItemFullType = function(v) return tostring(v) end
        local snapItems = env.Stock.SnapshotItems(traderRec, fakeStore, ctx)
        Inventory.getItemFullType = origGetFt
        local snapSellRows = env.Stock.SnapshotSellRows(fakePhysical, ctx)
        assert(#snapItems == 1 and tonumber(snapItems[1].quoteBaseUnit) ~= nil, "SnapshotItems emits quoteBaseUnit")
        assert(#snapSellRows == 1 and tonumber(snapSellRows[1].quoteBaseUnit) ~= nil and snapSellRows[1].wantedMatch == true,
            "SnapshotSellRows emits quoteBaseUnit and wantedMatch")

        -- 2. Wire real DTCommon_TradePresentation Helpers onto Core PsychopatzTradeEndpoint
        package.loaded["DTCommon/DTCommon_TradePresentation"] = nil
        package.preload["DTCommon/DTCommon_TradePresentationRegistry"] = function()
            return { Register = function() end }
        end
        package.preload["DTCommon/DTCommon_TraderDialogueLines"] = function()
            return { PostTradeReaction = function() return "" end }
        end
        require("DTCommon/DTCommon_TradePresentation")
        local Helpers = DTCommon.TradePresentationHelpers
        assert(type(Helpers.QuoteRowTotal) == "function" and type(Helpers.DecorateRow) == "function",
            "TradePresentationHelpers exposes QuoteRowTotal and DecorateRow")

        local coreRepo = os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore"
        package.path = coreRepo .. "/Contents/mods/PsychopatzCore/" .. T.runtime("DTCommon") .. "/media/lua/client/?.lua;"
            .. package.path
        package.preload["PsychopatzCore/UI/Inventory/PsychopatzInventoryModel"] = function()
            return { BuildTradeStockRows = function(items) return items or {} end }
        end
        local Endpoint = require("PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint")
        local wireSnapshot = { items = snapItems, sellRows = snapSellRows } -- NO pricingContext (matches real SP/MP wire)
        local ep = Endpoint.New("live_trader", {
            snapshot = wireSnapshot,
            quoteRowTotal = function(side, row, qty, selfEp)
                return Helpers.QuoteRowTotal(side, row, qty, selfEp, wireSnapshot)
            end,
            decorateRow = function(side, row, selfEp)
                return Helpers.DecorateRow(side, row, selfEp, wireSnapshot)
            end,
        })

        -- Exact client/server slippage parity without snapshot.pricingContext
        local serverSell50 = env.Stock.QuoteBatch("Base.Cabbage", "SELL", 50, nil, ctx)
        local uiSellRow = { fullType = "Base.Cabbage", unitPrice = snapSellRows[1].unitPrice }
        local clientSell50 = ep:quoteRowTotal("sell", uiSellRow, 50)
        assert(clientSell50 == serverSell50.totalPrice,
            "live wire client sell batch matches server exactly: " .. tostring(clientSell50) .. " vs " .. tostring(serverSell50.totalPrice))

        -- Live priceTagText renders on stripped UI rows via snapshot lookup (both buy and sell)
        local uiBuyRow = { fullType = "Base.Cabbage", unitPrice = snapItems[1].unitPrice }
        ep:decorateRow("buy", uiBuyRow)
        ep:decorateRow("sell", uiSellRow)
        assert(uiBuyRow.priceTagText and string.find(uiBuyRow.priceTagText, "Wanted", 1, true),
            "buy row receives Wanted tag from snapshot metadata")
        assert(uiSellRow.catalogCells and string.find(uiSellRow.catalogCells.unitPrice, "[Wanted", 1, true),
            "sell row displays Wanted tag pill on unitPrice cell")

        -- 3. Bug #1: Caravan SettlementExchange disposal records into itemFlows
        package.loaded["DTCommon/DTCommon_SettlementExchange"] = nil
        package.loaded["DTCommon/DTCommon_SettlementExchangePlan"] = nil
        package.loaded["DTCommon/DTCommon_SettlementExchangeCandidates"] = nil
        local Exchange = require("DTCommon/DTCommon_SettlementExchange")
        local traderStore = {
            remove = function(_, ft, qty) return true, { { ft, qty } } end,
            add = function() return true end,
            iterate = function()
                local done = false
                return function()
                    if done then return nil end
                    done = true
                    return { "Base.Cabbage", 3 }
                end
            end,
            count = function(_, ft) return ft == "Base.Cabbage" and 3 or 0 end,
        }
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "live_trader" and traderRec or nil end,
        }
        traderRec.v = 1
        local origLoadInv = env.Storage.LoadInventory
        local origSaveInv = env.Storage.SaveInventory
        env.Storage.LoadInventory = function() return traderStore end
        env.Storage.SaveInventory = function() return true end
        local origGetFt2 = Inventory.getItemFullType
        Inventory.getItemFullType = function(v) return tostring(v) end
        local origPlan = Exchange.Plan
        Exchange.Plan = function()
            local curM = env.Market.Get("live_town")
            return {
                traderID = "live_trader",
                settlementID = "live_town",
                stockVersion = traderRec.v,
                marketRevision = curM.revision,
                eventRevision = 0,
                quoteContextRevision = "0",
                pricingContext = nil,
                budgetBefore = traderRec.b,
                budgetAfter = traderRec.b + 40,
                saleTotal = 40,
                purchaseTotal = 0,
                operations = {
                    { direction = "dispose", category = "Food", fullType = "Base.Cabbage", quantity = 3, unitPrice = 14 },
                },
                deltas = { Food = { supplyDelta = 0.05, demandDelta = -0.02 } },
            }
        end
        local exRes, exErr = Exchange.Execute("live_trader", "live_town", { now = 50 })
        Exchange.Plan = origPlan
        Inventory.getItemFullType = origGetFt2
        env.Storage.LoadInventory = origLoadInv
        env.Storage.SaveInventory = origSaveInv
        assert(exRes and exRes.changed == true, "SettlementExchange executed: " .. tostring(exErr))
        local postExMarket = env.Market.Get("live_town")
        assert((tonumber(postExMarket.itemFlows and postExMarket.itemFlows["Base.Cabbage"]) or 0) > 0,
            "Bug #1: caravan disposal recorded positive Base.Cabbage itemFlow")
        assert(exRes.marketRevision == postExMarket.revision,
            "SettlementExchange returns final post-ApplyTradeFlow marketRevision")

        -- 4. Bug #4: TraderWorld.Tick lazily auto-restocks due resident traders
        package.loaded["DTCommon/DTCommon_CoreActorPolicy"] = nil
        package.loaded["DTCommon/DTCommon_TraderRestock"] = nil
        package.loaded["DTCommon/DTCommon_TraderWorld"] = nil
        require("DTCommon/DTCommon_CoreActorPolicy")
        require("DTCommon/DTCommon_TraderRestock")
        local restockCalled = 0
        DTCommon.TraderService = {
            ForEach = function(fn) fn("res_1", {
                id = "res_1", sp = "provisioner", tb = 1000, b = 100,
                ca = {
                    worldManaged = true,
                    worldRole = "resident",
                    lifecycleState = "idle",
                    homeSettlementID = "live_town",
                    currentSettlementID = "live_town",
                    restock = { intervalHours = 48, nextAt = 10, count = 0 },
                },
            }) end,
            Restock = function(id, opts)
                if id == "res_1" and opts and opts.atSettlement == true and opts.settlementID == "live_town" then
                    restockCalled = restockCalled + 1
                    return { added = 5, count = 1 }
                end
                return nil, "unexpected"
            end,
        }
        local World = require("DTCommon/DTCommon_TraderWorld")
        local tickSummary = World.Tick(false, 60)
        assert(restockCalled == 1 and (tickSummary.residentsRestocked or 0) == 1,
            "Bug #4: TraderWorld.Tick auto-restocked due resident trader")
    end)
end)

T.finish("market_economy.modular_registry_wiring")
