-- @allow-fault-injection: headless MP transport, storage, and MarketSense seam adapters for StockQA, holds, and sourcing tests
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.trader_commerce_convo_and_mp_loop", function()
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

    local function makeMockInventory(entries)
        local list = {}
        for i = 1, #entries do
            local e = entries[i]
            list[#list + 1] = {
                fullType = e.fullType,
                displayName = e.displayName or e.fullType,
                qty = e.qty or 1,
                getFullType = function(self) return self.fullType end,
                getDisplayName = function(self) return self.displayName end,
                isRotten = function() return e.rotten == true end,
                isTainted = function() return false end,
                isPoison = function() return false end,
                getCondition = function() return e.cond or 10 end,
                getConditionMax = function() return e.condMax or 10 end,
            }
        end
        return {
            getItems = function()
                return {
                    size = function() return #list end,
                    get = function(_, idx) return list[idx + 1] end,
                }
            end,
        }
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
            add = function(self, item)
                if type(item) ~= "table" then return false end
                local ft = item.fullType or item[1]
                local q = tonumber(item.qty or item.quantity or item[2]) or 1
                self._rows[#self._rows + 1] = { fullType = tostring(ft), qty = q, [2] = q }
                return true
            end,
            removeRecord = function(self, rec)
                for i = 1, #self._rows do
                    if self._rows[i] == rec then table.remove(self._rows, i); return true end
                end
                return false
            end,
        }
    end

    T.test("fuzzy_stock_qa_comparisons_exclusions_conjunctions_and_working_memory_focus", function()
        setupPaths()
        local StockQA = require("DTCommon/Conversation/DTCommon_TraderConvoStockQA")
        local WM = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")

        local store = makeMockStore({
            { fullType = "Base.Bandage", qty = 4 },
            { fullType = "Base.Antibiotics", qty = 2 },
            { fullType = "Base.Shotgun", qty = 1 },
            { fullType = "Base.Pistol", qty = 1 },
            { fullType = "Base.TinnedBeans", qty = 3 },
            { fullType = "Base.Crisps", qty = 2 },
            { fullType = "Base.Crowbar", qty = 1 },
            { fullType = "Base.ShotgunShells", qty = 6 },
        })
        local fakeCatalog = {
            ["Base.Bandage"] = { displayName = "Bandage", category = "Medical", price = 14, tags = { "Theme.Medical" } },
            ["Base.Antibiotics"] = { displayName = "Antibiotics", category = "Medical", price = 42, tags = { "Theme.Medical" } },
            ["Base.Shotgun"] = { displayName = "JS-2000 Shotgun", category = "Weapon", subcategory = "Ranged", price = 140, tags = { "Theme.Firearms" } },
            ["Base.Pistol"] = { displayName = "M9 Pistol", category = "Weapon", subcategory = "Ranged", price = 65, tags = { "Theme.Firearms" } },
            ["Base.TinnedBeans"] = { displayName = "Canned Beans", category = "Food", price = 12, tags = { "FoodNonPerishable" } },
            ["Base.Crisps"] = { displayName = "Chips", category = "Food", price = 8, tags = { "FoodNonPerishable" } },
            ["Base.Crowbar"] = { displayName = "Crowbar", category = "Weapon", price = 48, tags = { "Theme.Tools" } },
            ["Base.ShotgunShells"] = { displayName = "Shotgun Shells", category = "Weapon", subcategory = "Ammo", price = 18, tags = { "Theme.Ammo" } },
        }
        local savedMS = _G.MarketSense
        local savedGW = DTCommon.MarketSenseGateway
        local savedStorage = DTCommon.Storage
        local savedRecordFor = Context.RecordFor

        _G.MarketSense = { ItemsRegistry = { state = { catalog = { items = fakeCatalog } } } }
        DTCommon.MarketSenseGateway = {
            Get = function(ft) return fakeCatalog[ft] end,
            GetDisplayName = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].displayName or ft end,
            GetPrice = function(ft) return fakeCatalog[ft] and fakeCatalog[ft].price or 10 end,
        }
        DTCommon.Storage = { LoadInventory = function() return store end }
        local fakeRec = { id = "tr_qa_1", b = 220, sp = "general", ca = { actorID = "act_qa_1", currentSettlementID = "rosewood" } }
        Context.RecordFor = function(tid) return tid == "tr_qa_1" and fakeRec or nil end

        local wm = WM.New()
        local radioCtx = { conversationMode = "radio", mode = "radio", workingMemory = wm, actorID = "act_qa_1", traderID = "tr_qa_1" }

        -- 1. Fuzzy typo ("bandges") resolves to Bandage + writes WorkingMemory + emits Hold radio chip
        local rTypo, metaTypo, chipsTypo = StockQA.AnswerStockQuery("tr_qa_1", "got any bandges?", radioCtx)
        T.truthy(string.find(string.lower(rTypo), "bandage", 1, true), "fuzzy typo resolves Bandage: " .. tostring(rTypo))
        T.equal(metaTypo and metaTypo.fullType, "Base.Bandage")
        T.equal(wm.activeItemFocus and wm.activeItemFocus.fullType, "Base.Bandage", "WorkingMemory stores activeItemFocus")
        T.truthy(type(chipsTypo) == "table" and chipsTypo[1] and chipsTypo[1].topic == "radio_hold", "radio stock answer offers Hold & Head My Way chip")

        -- 2. Multi-turn WorkingMemory anaphora ("how many left?", "how much for all of them?")
        local preCount = WM.PreResolve(wm, "how many left?", radioCtx)
        T.equal(preCount and preCount.topic, "item_price_check")
        local qCount = StockQA.QuoteItemOrFluid("tr_qa_1", preCount.rewrittenText, radioCtx)
        T.truthy(string.find(string.lower(qCount.text), "4 bandage", 1, true), "count follow-up quotes 4 bandages: " .. tostring(qCount.text))

        -- 3. Comparisons ("cheapest gun")
        local rCheap = StockQA.AnswerStockQuery("tr_qa_1", "what's your cheapest gun?", radioCtx)
        T.truthy(string.find(string.lower(rCheap), "m9 pistol", 1, true), "cheapest gun picks M9 Pistol over JS-2000 Shotgun: " .. tostring(rCheap))

        -- 4. Exclusions ("any food besides canned beans")
        local rExcl = StockQA.AnswerStockQuery("tr_qa_1", "any food besides canned beans?", radioCtx)
        T.truthy(string.find(string.lower(rExcl), "chips", 1, true), "exclusion returns Chips: " .. tostring(rExcl))
        T.falsy(string.find(string.lower(rExcl), "canned beans", 1, true), "exclusion filters out Canned Beans: " .. tostring(rExcl))

        -- 5. Conjunction ("got bandages and antibiotics?")
        local rConj = StockQA.AnswerStockQuery("tr_qa_1", "got bandages and antibiotics?", radioCtx)
        T.truthy(string.find(string.lower(rConj), "bandage", 1, true) and string.find(string.lower(rConj), "antibiotic", 1, true),
            "conjunction answers both items: " .. tostring(rConj))

        -- 6. Out-of-stock item surfaces Ask to Source chip
        local rOos, metaOos, chipsOos = StockQA.AnswerStockQuery("tr_qa_1", "need a sledgehammer", radioCtx)
        T.falsy(metaOos, "sledgehammer is out of stock")
        T.truthy(string.find(string.lower(rOos), "sledgehammer", 1, true), "out of stock mentions sledgehammer: " .. tostring(rOos))
        T.truthy(type(chipsOos) == "table" and chipsOos[1] and chipsOos[1].topic == "sourcing_request", "out of stock offers Ask to Source chip")

        -- 7. Radio OpSec: stranger denied, trusted allowed
        local rOpSecDeny = StockQA.EvaluateFinancesAndCapacity("tr_qa_1", { conversationMode = "radio", relationship = { approval = 0 } })
        T.equal(rOpSecDeny.branch, "TRADER_FINANCES_OPSEC_DENIED", "radio stranger cannot read trader cash")
        local rOpSecOk = StockQA.EvaluateFinancesAndCapacity("tr_qa_1", { conversationMode = "radio", identityNameKnown = true, relationship = { approval = 25 } })
        T.equal(rOpSecOk.branch, "TRADER_FINANCES_RECEIVED", "trusted radio contact gets cash/capacity")
        T.truthy(string.find(rOpSecOk.text, "220", 1, true), "trusted finance quote shows real budget $220: " .. tostring(rOpSecOk.text))

        _G.MarketSense = savedMS
        DTCommon.MarketSenseGateway = savedGW
        DTCommon.Storage = savedStorage
        Context.RecordFor = savedRecordFor
    end)

    T.test("mp_stock_summary_opsec_and_radio_item_hold_protection_loop", function()
        setupPaths()
        local ServerSummary = require("DTCommon/DTCommon_Server_StockSummary")
        local ClientSummary = require("DTCommon/DTCommon_Client_StockSummary")
        local StockQA = require("DTCommon/Conversation/DTCommon_TraderConvoStockQA")
        require("DTCommon/DTCommon_SettlementExchange")
        local Candidates = require("DTCommon/DTCommon_SettlementExchangeCandidates")
        local RV = require("PsychopatzCore/Actors/PsychopatzActorRendezvous")
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")

        RV.ResetForTests()
        local store = makeMockStore({
            { fullType = "Base.Bandage", qty = 3 },
            { fullType = "Base.Shotgun", qty = 1 },
        })
        local fakeRec = { id = "tr_mp_1", v = 7, b = 340, sp = "general", ca = { actorID = "act_mp_1" } }
        local sentPackets = {}
        local savedInternal = DTCommon.ServerInternal
        local savedStorage = DTCommon.Storage
        local savedGW = DTCommon.MarketSenseGateway
        local savedCap = DTCommon.TraderCapacity
        local savedPolicy = DTCommon.CoreActorPolicy
        local savedRecordFor = Context.RecordFor

        DTCommon.ServerInternal = {
            send = function(_, cmd, payload) sentPackets[#sentPackets + 1] = { cmd = cmd, payload = payload }; return true end,
            getService = function()
                return {
                    GetRecord = function(tid) return tid == "tr_mp_1" and fakeRec or nil end,
                    ValidateTalkAccess = function() return true end,
                }
            end,
        }
        DTCommon.Storage = { LoadInventory = function() return store end }
        DTCommon.MarketSenseGateway = {
            Get = function(ft)
                if ft == "Base.Bandage" then return { category = "Medical", price = 15 } end
                return { category = "Weapon", price = 120 }
            end,
            GetDisplayName = function(ft) return ft == "Base.Bandage" and "Bandage" or "Shotgun" end,
            GetPrice = function(ft) return ft == "Base.Bandage" and 15 or 120 end,
            GetPricingRevision = function() return 4 end,
        }
        DTCommon.TraderCapacity = { ResolveMaxWeight = function() return 50 end, ResolveUsedWeight = function() return 10 end }
        local currentApproval = 0
        DTCommon.CoreActorPolicy = {
            PlayerKeys = function(p) return { "player:user:" .. tostring(p and p:getUsername() or "alice") } end,
            QuerySocialProjection = function() return { approval = currentApproval, commercial = { totalTrades = 0 } } end,
        }

        local alice = { getUsername = function() return "alice" end }
        local bob = { getUsername = function() return "bob" end }

        -- 1. Untrusted MP radio QueryStockSummary redacts budget
        local ok1, pay1 = ServerSummary.HandleQueryStockSummary(alice, { traderID = "tr_mp_1", mode = "radio" })
        T.truthy(ok1 and pay1.accepted == true and pay1.budgetRedacted == true and pay1.budget == nil,
            "MP radio QueryStockSummary redacts budget for untrusted stranger")

        -- 2. Trusted MP radio QueryStockSummary reveals budget and hydrates Client.StockSummaries
        currentApproval = 20
        local ok2, pay2 = ServerSummary.HandleQueryStockSummary(alice, { traderID = "tr_mp_1", mode = "radio" })
        T.truthy(ok2 and pay2.budgetRedacted == false and pay2.budget == 340, "MP trusted summary includes budget")
        ClientSummary.HandleStockSummaryResult(pay2)

        -- Client without local Storage.LoadInventory still answers StockQA from cached MP summary!
        DTCommon.Storage = nil
        Context.RecordFor = function() return nil end
        local rMP = StockQA.AnswerStockQuery("tr_mp_1", "got any shotgun?", { mode = "radio" })
        T.truthy(string.find(string.lower(rMP), "shotgun", 1, true), "MP client answers StockQA from cached summary: " .. tostring(rMP))

        -- 3. Alice reserves 2 Bandages; Bob sees only 1 available; SettlementExchange protects held items!
        DTCommon.Storage = { LoadInventory = function() return store end }
        local okHold, verified = ServerSummary.HandleReserveRendezvousItems(alice, {
            traderID = "tr_mp_1",
            items = { { fullType = "Base.Bandage", displayName = "Bandage", qty = 2 } },
        })
        T.truthy(okHold and #verified == 1 and verified[1].qty == 2, "ReserveRendezvousItems queues pending hold")

        -- Start rendezvous contract attaching Alice's pending hold
        RV.StartContract({
            contractID = "rv_mp_1", actorID = "act_mp_1", targetID = "tr_mp_1",
            playerKey = "player:user:alice", domain = "dynamic_trading",
            destination = { x = 10, y = 10, z = 0 }, nowHours = 12,
            reservedItems = fakeRec.ca.pendingReservedItems.items,
        })
        fakeRec.ca.pendingReservedItems = nil
        T.equal(RV.GetReservedQty("act_mp_1", "Base.Bandage", "player:user:alice"), 0, "summoner Alice is NOT blocked by her own hold")
        T.equal(RV.GetReservedQty("act_mp_1", "Base.Bandage", "player:user:bob"), 2, "other MP player Bob sees 2 Bandages reserved")

        -- SettlementExchangeCandidates.PlanDisposals respects reserved qty (3 total - 2 reserved = max 1 disposable!)
        local plan = {
            traderID = "tr_mp_1", maxUnits = 5, needsLiquidity = true,
            market = { categories = { Medical = { demand = 0.9, supply = 0.2 } } },
            operations = {}, deltas = {},
        }
        -- Set up Stock quote helper for PlanDisposals
        local savedStock = DTCommon.TraderStock
        DTCommon.TraderStock = { Quote = function() return { ok = true, unitPrice = 15 } end }
        Candidates.PlanDisposals(plan, store, { traderRecord = fakeRec })
        local disposedBandages = 0
        for _, op in ipairs(plan.operations or {}) do
            if op.fullType == "Base.Bandage" then disposedBandages = disposedBandages + (op.quantity or 0) end
        end
        T.truthy(disposedBandages <= 1, "SettlementExchange never disposes reserved Bandages (disposed=" .. tostring(disposedBandages) .. ")")

        -- Cancelling rendezvous releases reserved items cleanly
        RV.CancelContract("act_mp_1", 13)
        T.equal(RV.GetReservedQty("act_mp_1", "Base.Bandage", "player:user:bob"), 0, "cancelled rendezvous releases reservedItems")

        DTCommon.TraderStock = savedStock
        DTCommon.ServerInternal = savedInternal
        DTCommon.Storage = savedStorage
        DTCommon.MarketSenseGateway = savedGW
        DTCommon.TraderCapacity = savedCap
        DTCommon.CoreActorPolicy = savedPolicy
        Context.RecordFor = savedRecordFor
    end)

    T.test("sourcing_restock_callback_quirk_favor_haggle_leverage_and_upgrade_memory_hook", function()
        setupPaths()
        local Restock = require("DTCommon/DTCommon_TraderRestock")
        local Promises = require("PsychopatzCore/Actors/PsychopatzSocialPromises")
        local Haggle = require("DTCommon/DTCommon_HaggleService")
        local ConvoHooks = require("PsychopatzCore/ConvoEngine/PsychopatzConvoHooks")
        local Nodes = require("DTCommon/DTCommon_TraderConversation_Nodes")
        local Incoming = require("PsychopatzCore/Radio/PsychopatzRadioIncomingCall")
        local TopicsCommerce = require("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
        local Missed = require("PsychopatzCore/ConvoEngine/NLU/MissedUtteranceCollector")
        local Realization = require("DTCommon/Conversation/DTCommon_TraderConvoPolicy_Realization")

        -- 1. Sourcing request -> TraderRestock acquires item -> dispatches dt.sourcing_found incoming call
        local traderActor = { actorID = "act_src_1", id = "act_src_1", quirk = "smoker", social = { extensions = {}, memoryBank = {} } }
        local req = Promises.RegisterSourcingRequest(traderActor, "player:local", {
            label = "Sledgehammer", itemKey = "sledgehammer", fullType = "Base.Sledgehammer", cat = "Tool", nowHours = 10,
        })
        T.truthy(req, "registered bounded sourcing request")

        local dispatchedCall = nil
        local savedDispatch = Incoming.DispatchToPlayer
        Incoming.DispatchToPlayer = function(pKey, callSpec) dispatchedCall = { pKey = pKey, spec = callSpec }; return true end
        local savedStockMod = DTCommon.TraderStock
        DTCommon.TraderStock = { EncodeItem = function(ft, q) return { fullType = ft, qty = q } end }
        local savedActors = PsychopatzCore.Actors
        PsychopatzCore.Actors = PsychopatzCore.Actors or {}
        local savedReg = PsychopatzCore.Actors.DefaultRegistry
        PsychopatzCore.Actors.DefaultRegistry = { Get = function(_, id) return id == "act_src_1" and traderActor or nil end }

        local store = makeMockStore({ { fullType = "Base.Bandage", qty = 2 } })
        local traderRec = { id = "tr_src_1", b = 150, ca = { actorID = "act_src_1" } }
        local rRes = Restock.Run(traderRec, store, { authority = "server", force = true, now = 36, forceSourcingRoll = true })
        T.truthy(type(rRes) == "table" and rRes.sourcingFound and rRes.sourcingFound.fullType == "Base.Sledgehammer",
            "TraderRestock fulfills sourcing request on roll")
        T.equal(store:count("Base.Sledgehammer"), 1, "sourced Sledgehammer added to trader stock")
        T.truthy(dispatchedCall and dispatchedCall.spec.callType == "dt.sourcing_found",
            "dispatched dt.sourcing_found RadioIncomingCall")

        -- Verify Nodes.ApplyRadioAndCallOverrides builds dedicated sourcing callback greeting & choices
        local landing = { nodes = { landing = { npc = "Hi", choices = function() return {} end } } }
        Nodes.ApplyRadioAndCallOverrides(landing, {
            channel = { isRemote = true },
            options = { incomingCall = dispatchedCall.spec },
            traderID = "tr_src_1", actorID = "act_src_1", record = traderRec,
        })
        T.truthy(string.find(string.lower(landing.nodes.landing.npc), "sledgehammer", 1, true),
            "sourcing callback greeting names Sledgehammer: " .. tostring(landing.nodes.landing.npc))
        local cbChoices = landing.nodes.landing.choices({}, nil)
        T.equal(cbChoices[1].id, "dt.src_call.hold_and_head", "sourcing callback offers Hold it & head my way quick reply")

        -- 2. Quirk micro-favor -> Haggle.EvaluateLeverage favor_kept bonus + ParseChatOffer upgrades
        local prom, favorLine = TopicsCommerce.OfferQuirkFavorIfEligible("tr_src_1", { actor = traderActor, playerKey = "player:local" }, "discount")
        T.truthy(prom and prom.itemTag == "cigarettes" and type(favorLine) == "string", "smoker trader offers cigarettes micro-favor")
        local okFul = Promises.FulfillPromise(traderActor, "player:local", { nowHours = 40 })
        T.truthy(okFul, "fulfilled micro-favor grants favorDiscountCredit")
        local lev = Haggle.EvaluateLeverage({
            traderActor = traderActor, playerKey = "player:local", now = 41,
            buyTotal = 100, sellTotal = 20, wantedSellCount = 1, wantedArgument = true, conditionPushback = true,
        }, {})
        T.truthy(lev.favorBonus and lev.favorBonus > 0 and lev.bonus >= 20,
            "EvaluateLeverage includes favor_kept + wanted_argument + condition_pushback (bonus=" .. tostring(lev.bonus) .. ")")

        local pOff = Haggle.ParseChatOffer("that jacket is beat up, knock $20 off", { netTotal = 100 }, false)
        T.equal(pOff.kind, "offer")
        T.equal(pOff.conditionPushback, true)
        T.truthy(math.abs((pOff.discount or 0) - 0.20) < 0.01, "knock $20 off on $100 net parses as 20% discount, got " .. tostring(pOff.discount))

        local pGap = Haggle.ParseChatOffer("what will even this out?", { netTotal = 45 }, false)
        T.equal(pGap.kind, "barter_gap", "counter chat detects barter_gap query")

        -- 3. CaravanWealth bag/cooler upgrade memory hook surfaces via Core ConvoHooks
        traderActor.social.memoryBank[#traderActor.social.memoryBank + 1] = {
            id = "caravan_upgrade:tr_src_1:42", kind = "caravan_upgrade", tag = "caravan_upgrade",
            item = "Military Backpack", playerKey = "player:local", atHours = 42,
        }
        local hooks = ConvoHooks.Select(traderActor, { actorID = "act_src_1" }, { playerKey = "player:local", maxHooks = 3 })
        local foundUpgrade = false
        for i = 1, #(hooks or {}) do
            if hooks[i].memoryKind == "caravan_upgrade" or hooks[i].kind == "caravan_upgrade" then
                foundUpgrade = true; break
            end
        end
        T.truthy(foundUpgrade, "ConvoHooks surfaces caravan_upgrade deal memory callback")

        -- 4. MissedUtteranceCollector records TRADER_UNHANDLED when enabled (0 overhead when off)
        Missed.Reset()
        Missed.SetEnabled(false)
        Realization.ResolveCompositionalFallback("tr_src_1", { intent = "UNKNOWN" }, "ignored when disabled", { actorID = "act_src_1", mode = "radio" }, {}, nil)
        T.equal(#Missed.GetEntries(), 0, "MissedUtteranceCollector records nothing when disabled")
        Missed.SetEnabled(true)
        local fb = Realization.ResolveCompositionalFallback("tr_src_1", { intent = "UNKNOWN" }, "zyxwvut mysterious phrase", { actorID = "act_src_1", mode = "radio" }, {}, nil)
        T.equal(fb.branch, "TRADER_UNHANDLED")
        local entries = Missed.GetEntries()
        T.equal(#entries, 1, "MissedUtteranceCollector records TRADER_UNHANDLED when enabled")
        T.equal(entries[1].branch, "TRADER_UNHANDLED")
        Missed.SetEnabled(false)
        Missed.Reset()

        Incoming.DispatchToPlayer = savedDispatch
        DTCommon.TraderStock = savedStockMod
        PsychopatzCore.Actors.DefaultRegistry = savedReg
        PsychopatzCore.Actors = savedActors
    end)

    T.test("tiered_recommendations_exact_pricing_and_list_pagination", function()
        setupPaths()
        local StockQA = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA"
        local Recommend = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Recommend"
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

        -- 1. ESCI 4-tier recommendation ranking: Apple vs (Orange close) vs (Pie/TurkeyFillet/JuiceLemon broad, Violets filtered!)
        local appleFact = {
            category = "Food", subcategory = "Perishable", primary = "FoodPerishableFruits",
            expandedTags = { "FoodPerishableFruits", "FoodPerishable", "FoodFruits", "Food", "Trade.Perishable" },
        }
        local closeEntries = {
            { fullType = "Base.Pie", displayName = "Pie", qty = 5, unitPrice = 17, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat", tags = { "FoodPerishableMeat", "FoodMeat", "Food" } },
            { fullType = "Base.Orange", displayName = "Orange", qty = 3, unitPrice = 13, category = "Food", subcategory = "Perishable", primary = "FoodPerishableFruits", tags = { "FoodPerishableFruits", "FoodFruits", "Food" } },
            { fullType = "Base.Violets", displayName = "Violets", qty = 8, unitPrice = 7, category = "Food", subcategory = "Preserved", primary = "FoodPreservedPickled", tags = { "FoodPreservedPickled", "Food" } },
        }
        local closeRes = Recommend.RankAlternatives({ category = "Food", subcategory = "Perishable", primary = "FoodPerishableFruits", sampleFact = appleFact, words = { "apple" } }, closeEntries)
        T.equal(closeRes.tier, "close", "same-primary Orange ranks as close substitute for Apple")
        T.equal(closeRes.groupLabel, "fruit", "close substitute uses friendly 'fruit' label (never 'gear')")
        T.equal(closeRes.entries[1].fullType, "Base.Orange", "Orange ranked #1 close substitute")

        local broadEntries = {
            { fullType = "Base.Violets", displayName = "Violets", qty = 8, unitPrice = 7, category = "Food", subcategory = "Preserved", primary = "FoodPreservedPickled", tags = { "FoodPreservedPickled", "Food" } },
            { fullType = "Base.Pie", displayName = "Pie", qty = 5, unitPrice = 17, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat", tags = { "FoodPerishableMeat", "FoodMeat", "Food" } },
            { fullType = "Base.TurkeyFillet", displayName = "Turkey Fillet", qty = 2, unitPrice = 14, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat", tags = { "FoodPerishableMeat", "FoodMeat", "Food" } },
            { fullType = "Base.JuiceLemon", displayName = "Juice Lemon", qty = 3, unitPrice = 23, category = "Liquid", subcategory = "Juice", primary = "LiquidJuice", tags = { "LiquidJuice", "Liquid" } },
        }
        local broadRes = Recommend.RankAlternatives({ category = "Food", subcategory = "Perishable", primary = "FoodPerishableFruits", sampleFact = appleFact, words = { "apple" } }, broadEntries)
        T.equal(broadRes.tier, "broad", "no fruit in stock -> broad category recommendation")
        T.equal(broadRes.groupLabel, "food", "broad recommendation uses 'food' label")
        T.equal(#broadRes.entries, 3, "Violets forage/pickled noise excluded from Apple broad recommendation")
        T.equal(broadRes.entries[1].fullType, "Base.Pie", "Perishable food ranked #1")

        -- 2. End-to-end StockQA pagination + broad pitch + recommendation decline using cached MP stock summary
        local prevClient = DTCommon.Client
        DTCommon.Client = DTCommon.Client or {}
        local prevSums = DTCommon.Client.StockSummaries
        DTCommon.Client.StockSummaries = {
            tr_pg_1 = {
                items = {
                    { fullType = "Base.Pie", name = "Pie", qty = 5, unitPrice = 17, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat", tags = { "FoodPerishableMeat", "Food" } },
                    { fullType = "Base.TurkeyFillet", name = "Turkey Fillet", qty = 2, unitPrice = 14, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat", tags = { "FoodPerishableMeat", "Food" } },
                    { fullType = "Base.Hammer", name = "Hammer", qty = 1, unitPrice = 22, category = "Tool", subcategory = "Carpentry", primary = "ToolCarpentry", tags = { "ToolCarpentry", "Tool" } },
                    { fullType = "Base.Saw", name = "Saw", qty = 1, unitPrice = 28, category = "Tool", subcategory = "Carpentry", primary = "ToolCarpentry", tags = { "ToolCarpentry", "Tool" } },
                    { fullType = "Base.Bandage", name = "Bandage", qty = 4, unitPrice = 9, category = "Medical", subcategory = "FirstAid", primary = "MedicalBandage", tags = { "MedicalBandage", "Medical" } },
                    { fullType = "Base.Antibiotics", name = "Antibiotics", qty = 2, unitPrice = 34, category = "Medical", subcategory = "Medicine", primary = "MedicalMedicine", tags = { "MedicalMedicine", "Medical" } },
                },
            },
        }
        local wm = WM.New()
        local ctx = { isTrader = true, traderID = "tr_pg_1", conversationMode = "in_person", workingMemory = wm }
        local txt1, meta1, chips1 = StockQA.AnswerStockQuery("tr_pg_1", "what do you got?", ctx)
        T.truthy(string.find(txt1, "and 2 more", 1, true), "browse lists exact remaining count ('and 2 more'): " .. tostring(txt1))
        T.truthy(chips1 and chips1[1] and chips1[1].id == "ctx_list_more", "surfaces 'What else? (2 more)' chip")
        T.equal(meta1 and meta1.unitPrice, 17, "live summary price preserved ($17)")

        local page2 = StockQA.ContinueActiveList("tr_pg_1", "what more?", ctx, { topic = "stock_more" })
        T.equal(page2.branch, "STOCK_LIST_END", "page 2 reaches final page cleanly")
        T.truthy(string.find(page2.text, "Bandage", 1, true) and string.find(page2.text, "Antibiotics", 1, true), "page 2 lists remaining items")

        local page3 = StockQA.ContinueActiveList("tr_pg_1", "what else?", ctx, { topic = "stock_more" })
        T.equal(page3.branch, "STOCK_LIST_EXHAUSTED", "asking again cleanly exhausts without repeating")

        -- 3. In-list refinement ("anything cheaper?") sorts cheapest first
        StockQA.AnswerStockQuery("tr_pg_1", "what do you got?", ctx)
        local cheapRes = StockQA.ContinueActiveList("tr_pg_1", "anything cheaper?", ctx, { topic = "stock_more", listRefine = "cheapest" })
        T.truthy(string.find(cheapRes.text, "Cheapest in this batch", 1, true), "cheapest refinement uses tailored lead-in")
        T.equal(cheapRes.itemMeta and cheapRes.itemMeta.fullType, "Base.Bandage", "cheapest refinement puts Bandage ($9) first")

        DTCommon.Client.StockSummaries = prevSums
        DTCommon.Client = prevClient
    end)

    T.test("living_world_quick_trade_condition_referrals_ad_special_and_want_ad", function()
        setupPaths()
        local StockQA = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA"
        local SocialCommerce = require "DTCommon/DTCommon_TraderSocialCommerce"
        local Haggle = require "DTCommon/DTCommon_HaggleService"
        local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
        SocialCommerce.ResetForTests()

        -- 1. Multi-unit quick trade request + YES_NO confirm + 3-item shopping list + condition Q&A
        local prevClient = DTCommon.Client
        DTCommon.Client = DTCommon.Client or {}
        local prevSums = DTCommon.Client.StockSummaries
        DTCommon.Client.StockSummaries = {
            tr_lw_1 = {
                items = {
                    { fullType = "Base.Pie", name = "Pie", qty = 5, unitPrice = 17, category = "Food", subcategory = "Perishable", primary = "FoodPerishableMeat" },
                    { fullType = "Base.HandShovel", name = "Hand Shovel", qty = 3, unitPrice = 78, category = "Tool", subcategory = "Gardening", primary = "ToolGardening" },
                },
            },
        }
        local wm = WM.New()
        local ctx = { isTrader = true, traderID = "tr_lw_1", conversationMode = "in_person", workingMemory = wm }
        local qtReq = StockQA.RequestQuickTrade("tr_lw_1", "I'll take two pies", ctx)
        T.equal(qtReq.branch, "QUICK_TRADE_QUOTE_CONFIRM", "spoken multi-unit buy quotes batch and asks confirmation")
        T.truthy(wm.pendingQuickTrade and wm.pendingQuickTrade.qty == 2 and wm.pendingQuickTrade.totalPrice == 34, "pendingQuickTrade holds 2 Pies @ $34")
        local qtConf = StockQA.ConfirmQuickTrade("tr_lw_1", ctx, true)
        T.equal(qtConf.branch, "QUICK_TRADE_CONFIRMED", "confirming executes quick trade")
        T.truthy(wm.confirmedQuickTrade and wm.confirmedQuickTrade.qty == 2, "confirmedQuickTrade populated on WM")

        local condRes = StockQA.InspectConditionOrFreshness("tr_lw_1", "are those pies still fresh?", ctx)
        T.equal(condRes.branch, "CONDITION_NO_COOLER", "perishable check reflects coldStorage=false")

        local listTxt, _, listChips = StockQA.AnswerStockQuery("tr_lw_1", "got pies, hand shovels, and a sledgehammer?", { isTrader = true, traderID = "tr_lw_1", conversationMode = "radio", workingMemory = wm })
        T.truthy(string.find(listTxt, "Pies", 1, true) and string.find(listTxt, "Hand Shovels", 1, true) and string.find(listTxt, "sledgehammer", 1, true),
            "3-item shopping list reports available + missing items: " .. tostring(listTxt))
        T.truthy(wm.pendingHoldItems and #wm.pendingHoldItems == 2, "shopping list queues both available items for multi-item hold")
        T.truthy(listChips and listChips[1] and string.find(listChips[1].label, "Hold available (2)", 1, true), "radio shopping list surfaces Hold available (2) chip")

        -- 2. Named trader referral vouch + one-time +5 approval + ad-special leverage bonus
        SocialCommerce.RecordVouch("tr_zoe", "Zoe Villa", "tr_marcy", "player:alice")
        local rel = { approval = 0 }
        local vRes = SocialCommerce.RedeemReferralVouch("tr_marcy", "Zoe sent me", { playerKey = "player:alice", relationship = rel })
        T.equal(vRes.branch, "REFERRAL_VOUCH_ACCEPTED", "recorded vouch accepted")
        T.equal(rel.approval, 5, "vouch grants +5 approval")
        local vDup = SocialCommerce.RedeemReferralVouch("tr_marcy", "Zoe sent me", { playerKey = "player:alice", relationship = rel })
        T.equal(vDup.branch, "REFERRAL_VOUCH_ALREADY_USED", "duplicate vouch does not stack approval")
        T.equal(rel.approval, 5, "approval remains +5 on repeat")

        SocialCommerce.RecordAdResponse("tr_lw_1", "player:alice", { "Base.Pie" }, 10)
        local lev = Haggle.EvaluateLeverage({ traderID = "tr_lw_1", playerKey = "player:alice", now = 11, buyTotal = 40, sellTotal = 0 }, {})
        T.truthy(lev.bonus >= 10, "active ad-special grants +10 haggle leverage bonus (got " .. tostring(lev.bonus) .. ")")

        SocialCommerce.ResetForTests()
        DTCommon.Client.StockSummaries = prevSums
        DTCommon.Client = prevClient
    end)
end)

T.finish()
