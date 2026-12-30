-- @allow-fault-injection: headless MarketSense, transport, storage, RadioEphemeralSignals, and PNC body adapters for root-category StockQA and Trader Advertising end-to-end tests
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.trader_root_categories_and_advertising", function()
    local function setupPaths()
        T.addPackagePaths({
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
            { "DTCommon", "server" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
    end

    local function makeMockStore(entries)
        local rows = {}
        for i = 1, #entries do
            rows[#rows + 1] = { fullType = entries[i].fullType, qty = entries[i].qty or 1, [2] = entries[i].qty or 1 }
        end
        return {
            _rows = rows,
            iterate = function(self)
                local idx = 0
                return function()
                    idx = idx + 1
                    return self._rows[idx]
                end
            end,
            count = function(self, ft)
                local total = 0
                for i = 1, #self._rows do
                    if self._rows[i].fullType == ft then total = total + (self._rows[i].qty or 1) end
                end
                return total
            end,
        }
    end

    local function makeTaxonomyCatalog()
        return {
            ["Base.Salmon"] = {
                displayName = "Fresh Salmon", category = "Food", primary = "FoodPerishableSeafood", price = 26,
                tags = { "FoodPerishableSeafood", "FoodSeafood" },
                expandedTags = { "FoodPerishableSeafood", "FoodPerishable", "FoodSeafood", "Food" },
            },
            ["Base.TinnedBeans"] = {
                displayName = "Canned Beans", category = "Food", primary = "FoodNonPerishableCanned", price = 14,
                tags = { "FoodNonPerishableCanned" },
                expandedTags = { "FoodNonPerishableCanned", "FoodNonPerishable", "Food" },
            },
            ["Base.Steak"] = {
                displayName = "Raw Steak", category = "Food", primary = "FoodPerishableMeat", price = 28,
                tags = { "FoodPerishableMeat", "FoodMeat" },
                expandedTags = { "FoodPerishableMeat", "FoodPerishable", "FoodMeat", "Food" },
            },
            ["Base.Hammer"] = {
                displayName = "Ball-Peen Hammer", category = "Tool", primary = "ToolCarpentry", price = 22,
                tags = { "ToolCarpentry" },
                expandedTags = { "ToolCarpentry", "Tool" },
            },
            ["Base.EngineParts"] = {
                displayName = "Spare Engine Parts", category = "Resource", primary = "ResourceParts", price = 45,
                tags = { "ResourceParts", "ToolMechanics" },
                expandedTags = { "ResourceParts", "ToolMechanics", "Resource" },
            },
            ["Base.RadioBlack"] = {
                displayName = "ValuTech Radio", category = "Electronics", primary = "Electronics", price = 52,
                tags = { "Electronics" }, expandedTags = { "Electronics" },
            },
            ["Base.BookCarpentry1"] = {
                displayName = "Carpentry Vol. 1", category = "Literature", primary = "SkillBook", price = 30,
                tags = { "SkillBook", "Literature" }, expandedTags = { "SkillBook", "Literature" },
            },
            ["Base.Bag_DuffelBag"] = {
                displayName = "Duffel Bag", category = "Container", primary = "Container", price = 55,
                tags = { "Container" }, expandedTags = { "Container" },
            },
            ["Base.WaterBottleFull"] = {
                displayName = "Water Bottle", category = "Liquid", primary = "Liquid", price = 9,
                tags = { "Liquid" }, expandedTags = { "Liquid" },
            },
            ["Base.Plank"] = {
                displayName = "Wooden Plank", category = "Building", primary = "Building", price = 11,
                tags = { "Building" }, expandedTags = { "Building" },
            },
            ["Base.FishingRod"] = {
                displayName = "Fishing Rod", category = "Tool", primary = "ToolFishing", price = 36,
                tags = { "ToolFishing", "MiscFishing" }, expandedTags = { "ToolFishing", "MiscFishing", "Tool" },
            },
            ["Base.Spiffo"] = {
                displayName = "Spiffo Plush", category = "Misc", primary = "Misc", price = 18,
                tags = { "Misc" }, expandedTags = { "Misc" },
            },
        }
    end

    T.test("root_categories_and_subtypes_match_with_taxonomy_precision_sp_and_mp", function()
        setupPaths()
        local StockQA = require("DTCommon/Conversation/DTCommon_TraderConvoStockQA")
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")
        local ServerSummary = require("DTCommon/DTCommon_Server_StockSummary")
        local Client = require("DTCommon/DTCommon_Client")

        local fakeCatalog = makeTaxonomyCatalog()
        local fullStore = makeMockStore({
            { fullType = "Base.Salmon", qty = 2 },
            { fullType = "Base.TinnedBeans", qty = 5 },
            { fullType = "Base.Steak", qty = 2 },
            { fullType = "Base.Hammer", qty = 1 },
            { fullType = "Base.EngineParts", qty = 3 },
            { fullType = "Base.RadioBlack", qty = 1 },
            { fullType = "Base.BookCarpentry1", qty = 1 },
            { fullType = "Base.Bag_DuffelBag", qty = 1 },
            { fullType = "Base.WaterBottleFull", qty = 4 },
            { fullType = "Base.Plank", qty = 6 },
            { fullType = "Base.FishingRod", qty = 1 },
            { fullType = "Base.Spiffo", qty = 1 },
        })

        local savedMS = _G.MarketSense
        local savedGW = DTCommon.MarketSenseGateway
        local savedStorage = DTCommon.Storage
        local savedRecordFor = Context.RecordFor
        local savedSvc = DTCommon.TraderService

        _G.MarketSense = { ItemsRegistry = { state = { catalog = { items = fakeCatalog } } } }
        DTCommon.MarketSenseGateway = {
            Get = function(ft) return fakeCatalog[ft] end,
            GetDisplayName = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].displayName or ft end,
            GetPrice = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].price or 10 end,
        }
        DTCommon.Storage = { LoadInventory = function() return fullStore end }
        local fakeRec = { id = "tr_tax_1", b = 260, sp = "general", ca = { actorID = "act_tax_1", currentSettlementID = "rosewood" } }
        Context.RecordFor = function(tid) return tid == "tr_tax_1" and fakeRec or nil end
        DTCommon.TraderService = { GetRecord = function(tid) return tid == "tr_tax_1" and fakeRec or nil end }

        local okRun, errRun = pcall(function()
            local ctx = { conversationMode = "in_person", actorID = "act_tax_1", traderID = "tr_tax_1" }
            -- Exact subtype precision: seafood ONLY returns Fresh Salmon, never Canned Beans or Raw Steak
            local rSea, metaSea = StockQA.AnswerStockQuery("tr_tax_1", "do you have seafood?", ctx)
            T.truthy(metaSea and string.find(rSea, "Fresh Salmon", 1, true), "seafood matches Fresh Salmon: " .. tostring(rSea))
            T.equal(string.find(rSea, "Canned Beans", 1, true), nil, "seafood does NOT leak Canned Beans")
            T.equal(string.find(rSea, "Raw Steak", 1, true), nil, "seafood does NOT leak Raw Steak")

            -- Exact subtype precision: cans of food ONLY returns Canned Beans, never Fresh Salmon or Raw Steak
            local rCan, metaCan = StockQA.AnswerStockQuery("tr_tax_1", "do you have cans of food?", ctx)
            T.truthy(metaCan and string.find(rCan, "Canned Beans", 1, true), "cans of food matches Canned Beans: " .. tostring(rCan))
            T.equal(string.find(rCan, "Fresh Salmon", 1, true), nil, "cans of food does NOT leak Fresh Salmon")
            T.equal(string.find(rCan, "Raw Steak", 1, true), nil, "cans of food does NOT leak Raw Steak")

            -- Exact subtype precision: fresh meat ONLY returns Raw Steak
            local rMeat, metaMeat = StockQA.AnswerStockQuery("tr_tax_1", "got any fresh meat?", ctx)
            T.truthy(metaMeat and string.find(rMeat, "Raw Steak", 1, true), "fresh meat matches Raw Steak: " .. tostring(rMeat))
            T.equal(string.find(rMeat, "Canned Beans", 1, true), nil, "fresh meat does NOT leak Canned Beans")

            -- Root categories across all remaining MarketSense families
            local checks = {
                { "do you carry carpentry tools?", "Ball-Peen Hammer" },
                { "got any car parts?", "Spare Engine Parts" },
                { "got any electronics?", "ValuTech Radio" },
                { "got any literature?", "Carpentry Vol. 1" },
                { "do you have containers?", "Duffel Bag" },
                { "got any liquids?", "Water Bottle" },
                { "got any building materials?", "Wooden Plank" },
                { "got any fishing gear?", "Fishing Rod" },
                { "got any misc stuff?", "Spiffo Plush" },
            }
            for i = 1, #checks do
                local q, want = checks[i][1], checks[i][2]
                local res, meta = StockQA.AnswerStockQuery("tr_tax_1", q, ctx)
                T.truthy(meta and string.find(res, want, 1, true), q .. " matches " .. want .. " (got: " .. tostring(res) .. ")")
            end

            -- Missing subtype falls back naturally to same-root Food item + Ask to Source chip
            local noSeafoodStore = makeMockStore({
                { fullType = "Base.TinnedBeans", qty = 5 },
                { fullType = "Base.Steak", qty = 2 },
            })
            DTCommon.Storage = { LoadInventory = function() return noSeafoodStore end }
            local rMiss, _, missChips = StockQA.AnswerStockQuery("tr_tax_1", "do you have seafood?", ctx)
            T.truthy(string.find(string.lower(rMiss), "out", 1, true) or string.find(string.lower(rMiss), "no ", 1, true),
                "missing seafood reports out of stock / close match: " .. tostring(rMiss))
            T.truthy(string.find(rMiss, "Canned Beans", 1, true) or string.find(rMiss, "Raw Steak", 1, true),
                "missing seafood offers closest Food match: " .. tostring(rMiss))
            local hasSourceChip = false
            for i = 1, #(missChips or {}) do
                if missChips[i].topic == "sourcing_request" then hasSourceChip = true end
            end
            T.truthy(hasSourceChip, "missing seafood surfaces [Ask to Source] chip")

            -- MP StockSummary propagates primary/tags over DTCommon.ServerInternal.send so MP clients keep seafood vs cans precision
            DTCommon.Storage = { LoadInventory = function() return fullStore end }
            local prevInternal = DTCommon.ServerInternal
            local capturedPayload = nil
            DTCommon.ServerInternal = {
                getService = function() return DTCommon.TraderService end,
                send = function(_, cmd, args)
                    if cmd == "StockSummaryResult" then capturedPayload = args end
                    return true
                end,
            }
            local okSum = ServerSummary.HandleQueryStockSummary({ getUsername = function() return "Alice" end }, {
                traderID = "tr_tax_1", mode = "radio",
            })
            DTCommon.ServerInternal = prevInternal
            T.equal(okSum, true, "MP HandleQueryStockSummary succeeds")
            T.truthy(capturedPayload and #(capturedPayload.items or {}) >= 10, "MP StockSummaryResult emitted")
            local sawSalmonTags = false
            for i = 1, #capturedPayload.items do
                if capturedPayload.items[i].fullType == "Base.Salmon" then
                    sawSalmonTags = (capturedPayload.items[i].primary == "FoodPerishableSeafood")
                        and type(capturedPayload.items[i].tags) == "table" and #capturedPayload.items[i].tags >= 1
                end
            end
            T.truthy(sawSalmonTags, "MP StockSummary propagates primary and tags for seafood")

            -- Simulate MP client with no local storage, receiving StockSummaryResult via Client handler
            DTCommon.Storage = { LoadInventory = function() return nil end }
            Client.StockSummaries = Client.StockSummaries or {}
            Client.StockSummaries["tr_tax_1"] = capturedPayload
            local rMpSea, metaMpSea = StockQA.AnswerStockQuery("tr_tax_1", "do you have seafood?", ctx)
            T.truthy(metaMpSea and string.find(rMpSea, "Fresh Salmon", 1, true), "MP client seafood matches Fresh Salmon")
            T.equal(string.find(rMpSea, "Canned Beans", 1, true), nil, "MP client seafood excludes Canned Beans")
            local rMpCan, metaMpCan = StockQA.AnswerStockQuery("tr_tax_1", "do you have cans of food?", ctx)
            T.truthy(metaMpCan and string.find(rMpCan, "Canned Beans", 1, true), "MP client cans of food matches Canned Beans")
            T.equal(string.find(rMpCan, "Fresh Salmon", 1, true), nil, "MP client cans of food excludes Fresh Salmon")
            Client.StockSummaries["tr_tax_1"] = nil
        end)

        _G.MarketSense = savedMS
        DTCommon.MarketSenseGateway = savedGW
        DTCommon.Storage = savedStorage
        Context.RecordFor = savedRecordFor
        DTCommon.TraderService = savedSvc
        if not okRun then error(errRun) end
    end)

    T.test("trader_advertising_radio_broadcasts_caps_callbacks_barks_and_standalone_parity", function()
        setupPaths()
        local Advertiser = require("DTCommon/DTCommon_TraderAdvertiser")
        local ClientAd = require("DTCommon/DTCommon_TraderAdvertiser_Client")
        local Ephemeral = require("PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals")
        local RV = require("PsychopatzCore/Actors/PsychopatzActorRendezvous")
        local Nodes = require("DTCommon/DTCommon_TraderConversation_Nodes")
        local RadioOS = require("DTCommon/DTCommon_RadioOS")
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")

        local fakeCatalog = makeTaxonomyCatalog()
        local storeA = makeMockStore({
            { fullType = "Base.Salmon", qty = 1 },
            { fullType = "Base.Bag_DuffelBag", qty = 1 },
            { fullType = "Base.Hammer", qty = 2 },
        })
        local storeOther = makeMockStore({ { fullType = "Base.TinnedBeans", qty = 3 } })

        local savedMS = _G.MarketSense
        local savedGW = DTCommon.MarketSenseGateway
        local savedStorage = DTCommon.Storage
        local savedMarket = DTCommon.SettlementMarket
        local savedPNC = _G.PNC
        local savedTransport = PsychopatzCore and PsychopatzCore.Transport or nil
        local savedOpen = DTCommon.TraderConversation and DTCommon.TraderConversation.Open or nil

        _G.MarketSense = { ItemsRegistry = { state = { catalog = { items = fakeCatalog } } } }
        DTCommon.MarketSenseGateway = {
            Get = function(ft) return fakeCatalog[ft] end,
            GetDisplayName = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].displayName or ft end,
            GetPrice = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].price or 10 end,
        }
        DTCommon.Storage = {
            LoadInventory = function(rec)
                if rec and rec.id == "tr_ad_1" then return storeA end
                return storeOther
            end,
        }
        DTCommon.SettlementMarket = {
            Get = function(sid)
                if sid == "rosewood" then
                    return { categories = { Container = { demand = 0.9, supply = 0.2 } } }
                end
                return nil
            end,
        }

        local okRun, errRun = pcall(function()
            Advertiser.ResetForTests()
            Ephemeral.ResetForTests()
            RV.ResetForTests()

            local rec1 = {
                id = "tr_ad_1", b = 9876, sp = "general", p = "npc_ad_1",
                fluidReserves = { Petrol = 4 },
                ca = { actorID = "act_ad_1", currentSettlementID = "rosewood" },
            }

            -- Reserve Base.Salmon so Advertiser MUST NOT advertise a player's held item
            RV.StartContract({
                actorID = "act_ad_1", targetID = "act_ad_1", playerKey = "player:alice", nowHours = 10,
                reservedItems = { { fullType = "Base.Salmon", displayName = "Fresh Salmon", qty = 1 } },
            })
            local pitch = Advertiser.BuildAdPitch("tr_ad_1", rec1, { nowHours = 10 })
            T.truthy(pitch, "BuildAdPitch returned pitch")
            T.equal(pitch.kind, "radio_shortage", "high-demand Container shortage selects radio_shortage")
            T.equal(string.find(pitch.itemsText, "Fresh Salmon", 1, true), nil, "reserved Fresh Salmon excluded from ad")
            T.truthy(string.find(pitch.itemsText, "Duffel Bag", 1, true), "available Duffel Bag featured")
            T.truthy(string.find(pitch.itemsText, "spare petrol", 1, true), "fluid reserve highlighted in ad")
            T.equal(string.find(pitch.radioLine, "9876", 1, true), nil, "Radio OpSec: cash budget never leaked in broadcast")

            -- Publish radio ad + cooldown + MAX_CONCURRENT_ADS = 3 enforcement
            local sig1 = Advertiser.PublishRadioAd("tr_ad_1", rec1, 10)
            T.truthy(sig1 and sig1.id == "dt:ad:tr_ad_1", "radio ad published onto RadioEphemeralSignals")
            local sigDup, dupErr = Advertiser.PublishRadioAd("tr_ad_1", rec1, 11)
            T.equal(sigDup, nil, "same trader blocked during 4h cooldown")
            T.equal(dupErr, "ad_cooldown", "returns ad_cooldown")

            for i = 2, 4 do
                local r = { id = "tr_ad_" .. i, b = 150, ca = { actorID = "act_ad_" .. i, currentSettlementID = "muldraugh" } }
                local s = Advertiser.PublishRadioAd(r.id, r, 10 + i * 0.1)
                T.truthy(s, "trader " .. i .. " ad published")
            end
            local activeCount = 0
            for _, sig in ipairs(Ephemeral.List(11) or {}) do
                if sig.category == "trader_ad" then activeCount = activeCount + 1 end
            end
            T.equal(activeCount, Advertiser.MAX_CONCURRENT_ADS, "concurrent trader ads capped at MAX_CONCURRENT_ADS (3)")

            -- RadioOS surfaces AD: headline and adFeatured via unified ListUnifiedTraders
            local prevSvc = DTCommon.TraderService
            DTCommon.TraderService = {
                GetRecord = function(tid) return tid == "tr_ad_1" and rec1 or nil end,
                ForEach = function(fn) fn("tr_ad_1", rec1) end,
            }
            local radioRows = RadioOS.ListUnifiedTraders({ purpose = "signals" })
            DTCommon.TraderService = prevSvc
            T.truthy(type(radioRows) == "table" and #radioRows == 1, "RadioOS lists advertised trader")
            local sub = tostring(radioRows[1].subtitle or "")
            T.truthy(string.find(sub, "AD:", 1, true) and string.find(sub, "Duffel Bag", 1, true),
                "RadioOS subtitle surfaces live AD: headline: " .. sub)
            T.truthy(radioRows[1].adFeatured and radioRows[1].adFeatured.fullType == "Base.Bag_DuffelBag",
                "RadioOS entry exposes adFeatured metadata")

            -- Interactive radio break-in triggers dt.trader_ad handler and opens TraderConversation with adBroadcast
            local openedArgs = nil
            DTCommon.TraderConversation = DTCommon.TraderConversation or {}
            DTCommon.TraderConversation.Open = function(tid, actorID, opts)
                openedArgs = { traderID = tid, actorID = actorID, options = opts }
                return { opened = true, traderID = tid }
            end
            ClientAd.Register()
            local sigRe = Advertiser.PublishRadioAd("tr_ad_1", rec1, 20, { force = true })
            T.truthy(sigRe, "forced republish for callback test")
            local host, openErr = Ephemeral.OpenInteractiveSession(sigRe, { player = { name = "Alice" } }, nil, nil)
            T.equal(openErr, nil, "radio ad interactive session opens cleanly")
            T.truthy(host and openedArgs and openedArgs.traderID == "tr_ad_1" and openedArgs.options.adBroadcast,
                "dt.trader_ad opens TraderConversation with adBroadcast payload")

            -- Nodes.ApplyRadioAndCallOverrides greets about the ad, pre-loads WorkingMemory focus, and adds quick chips
            local wm = WM.New()
            local landing = { nodes = { landing = { npc = "Base greeting", choices = {} } } }
            Nodes.ApplyRadioAndCallOverrides(landing, {
                channel = { isRemote = true, nearbyLive = false },
                options = { adBroadcast = openedArgs.options.adBroadcast },
                traderID = "tr_ad_1",
                actorID = "act_ad_1",
                leaderID = "act_ad_1",
                record = rec1,
                relationship = { approval = 10 },
                semanticOptions = {},
                conversationContext = { workingMemory = wm, bondClass = "acquaintance" },
            })
            local greeting = landing.nodes.landing.npc
            local choices = type(landing.nodes.landing.choices) == "function" and landing.nodes.landing.choices({}, {}) or {}
            T.truthy(type(greeting) == "string" and string.find(greeting, "Duffel Bag", 1, true),
                "ad callback greeting references advertised item: " .. tostring(greeting))
            T.truthy(wm.activeItemFocus and wm.activeItemFocus.fullType == "Base.Bag_DuffelBag",
                "WorkingMemory activeItemFocus pre-loaded from ad")
            local hasAskPrice, hasHoldChip = false, false
            for i = 1, #choices do
                local l = tostring(choices[i].text or choices[i].label or "")
                if string.find(l, "How much for Duffel Bag", 1, true) then hasAskPrice = true end
                if string.find(l, "Hold Duffel Bag", 1, true) then hasHoldChip = true end
            end
            T.truthy(hasAskPrice and hasHoldChip, "ad callback surfaces price + hold quick replies")

            -- DT_STANDALONE graceful degradation for proximity barks (PNC == nil)
            _G.PNC = nil
            local okStand, standReason = Advertiser.TryProximityBark("tr_ad_1", rec1, 20, { force = true })
            T.equal(okStand, false, "TryProximityBark gracefully no-ops in DT_STANDALONE")
            T.equal(standReason, "standalone_no_body", "returns standalone_no_body when PNC == nil")

            -- DT_EXPANDED proximity bark: sends TraderAdvertBark over PC_Transport and delivers liveBody:Say
            local saidLines = {}
            local sentPackets = {}
            local fakeBody = {
                getX = function() return 100 end,
                getY = function() return 100 end,
                isDead = function() return false end,
                Say = function(_, text) saidLines[#saidLines + 1] = text end,
            }
            _G.PNC = {
                Registry = { GetLiveZombie = function(id) return id == "npc_ad_1" and fakeBody or nil end },
                ClientPresenceSync = { ResolveBodyForNPC = function(id) return id == "npc_ad_1" and fakeBody or nil end },
            }
            PsychopatzCore.Transport = {
                HasTickLoop = function() return false end,
                SendToClient = function(player, modID, cmd, args)
                    sentPackets[#sentPackets + 1] = { player = player, modID = modID, cmd = cmd, args = args }
                end,
            }
            local farPlayer = { getX = function() return 140 end, getY = function() return 100 end }
            local nearPlayer = { getX = function() return 107 end, getY = function() return 100 end }
            local okFar, farReason = Advertiser.TryProximityBark("tr_ad_1", rec1, 20, { players = { farPlayer } })
            T.equal(okFar, false, "far player (>14 tiles) does not trigger bark")
            T.equal(farReason, "no_nearby_player", "returns no_nearby_player")

            local okNear = Advertiser.TryProximityBark("tr_ad_1", rec1, 20, { players = { nearPlayer } })
            T.equal(okNear, true, "nearby player (7 tiles) triggers TraderAdvertBark")
            T.equal(#sentPackets, 1, "one TraderAdvertBark packet sent")
            T.equal(sentPackets[1].cmd, "TraderAdvertBark", "packet command is TraderAdvertBark")
            local okClientBark = ClientAd.HandleTraderAdvertBark(sentPackets[1].args)
            T.equal(okClientBark, true, "client handler delivers overhead bark")
            T.equal(#saidLines, 1, "liveBody:Say invoked once")
            T.truthy(string.find(saidLines[1], "Duffel Bag", 1, true), "overhead bark advertises live featured ware")

            -- Cooldown prevents spamming the player on immediate repeat
            local okCool, coolReason = Advertiser.TryProximityBark("tr_ad_1", rec1, 20.1, { players = { nearPlayer } })
            T.equal(okCool, false, "proximity bark cooldown blocks spam")
            T.equal(coolReason, "bark_cooldown", "returns bark_cooldown")

            Advertiser.ResetForTests()
            Ephemeral.ResetForTests()
            RV.ResetForTests()
        end)

        _G.MarketSense = savedMS
        DTCommon.MarketSenseGateway = savedGW
        DTCommon.Storage = savedStorage
        DTCommon.SettlementMarket = savedMarket
        _G.PNC = savedPNC
        if PsychopatzCore then PsychopatzCore.Transport = savedTransport end
        if DTCommon.TraderConversation then DTCommon.TraderConversation.Open = savedOpen end
        if not okRun then error(errRun) end
    end)
end)

T.finish()
