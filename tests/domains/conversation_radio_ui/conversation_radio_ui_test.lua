-- Consolidated DynamicTrading domain test suite: conversation_radio_ui/conversation_radio_ui (7 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.conversation_radio_ui", function()
    T.test("convo_ui_projection", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local DTConvoPack = require "DTCommon/Conversation/Pack"
        DTConvoPack.Register({ force = true })

        local merchChoices = TopicRegistry.BuildChoices("DynamicTrading", {
            traderRole = "merchant",
            conversationMode = "in_person",
        })
        local guardChoices = TopicRegistry.BuildChoices("DynamicTrading", {
            traderRole = "guard",
            conversationMode = "in_person",
        })
        local byID = {}
        for _, c in ipairs(merchChoices) do byID[c.id] = c end
        for _, expectedID in ipairs({
            "stock_query", "core.small_talk.weather",
            "core.small_talk.market_rumors", "dt.trader.buying_policy",
            "destination", "origin",
        }) do
            local row = byID[expectedID]
            assert(row ~= nil, "TopicRegistry missing merchant choice: " .. expectedID)
            assert(type(row.utterance) == "string" and row.utterance ~= "", "Choice missing utterance: " .. expectedID)
            assert(type(row.response) == "function", "Choice missing response handler: " .. expectedID)
        end

        local guardByID = {}
        for _, c in ipairs(guardChoices) do guardByID[c.id] = c end
        assert(guardByID["guard_watch_status"] ~= nil, "Guard must receive guard_watch_status choice")
        assert(guardByID["stock_query"] == nil, "Guard must not receive merchant-only stock_query choice")

        assert(DTConvoPack.OWNER == "DynamicTrading", "Conversation/Pack owns DynamicTrading")
        assert(DTConvoPack.LoadReport and #DTConvoPack.LoadReport.failed == 0,
            "Conversation/Pack loaded all topic modules without errors")
        assert(#DTConvoPack.LoadReport.loaded == #DTConvoPack.MODULES,
            "Conversation/Pack loaded count matches MODULES")

        print("dt_convo_ui_projection_smoke: PASS")
    end)

    T.test("core_map_host_combined", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "DTAbstract", "client" },
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                visible = true,
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setX(v) self.x = v end
        function ISButton:setY(v) self.y = v end
        function ISButton:setHeight(v) self.height = v end
        function ISButton:setVisible(v) self.visible = v end
        function ISButton:setEnable(v) self.enable = v end
        function ISButton:setTitle(v) self.title = v end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, height = 32 }
            end,
            prerender = function() end,
            render = function() end,
            close = function() return true end,
        }
        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISButton"] = function() return ISButton end

        PsychopatzCore = {}
        PNC = { Core = {} }

        -- Hoomans loads first and must adopt Core as its host rather than patching map.
        local Layers =
            require "PNC/UI/Map/PNC_MapLayerRegistry"
        T.truthy(Layers.Register("fixture", {
            order = 10,
            render = function() end,
        }), "Hoomans layer registration failed")

        DTCommon = {
            SettlementDirectory = { List = function() return {} end },
            TraderService = { ForEach = function() end },
        }
        DTCommon.TraderPresentation = {
            GetPosition = function() return nil end,
            ListTraderRecords = function() return {} end,
        }
        DTAbstract = {}
        local WorldMap = require "DTAbstract/DTAbstract_WorldMap"
        T.truthy(WorldMap, "DTAbstract map module did not load")

        local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
        local ids = {}
        for _, entry in ipairs(Host.Overlays.List()) do
            ids[entry.id] = true
        end

        T.truthy(ids["ProjectHoomans:fixture"],
            "Hoomans did not register through Core host")
        T.truthy(ids["PsychopatzCore:SurvivorWorldActors"],
            "Core SurvivorWorld actor-dot overlay was not registered")
        T.truthy(ids["DynamicTrading:DTAbstractDiscovery"],
            "DTAbstract discovery overlay did not register through Core host")
        T.truthy(ISWorldMap._psychopatzCoreMapHostPatched,
            "Core did not own vanilla map patch")
        T.falsy(ISWorldMap._pncMapLayersPatched,
            "legacy Hoomans map-layer patch remains active")
        T.falsy(ISWorldMap._dtAbstractMapPatched,
            "legacy DTAbstract map patch remains active")
    end)

    T.test("core_map_host_dt_first", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "DTAbstract", "client" },
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "ProjectHoomans", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })

        ISButton = {}
        function ISButton:new()
            local value = { visible = true }
            setmetatable(value, { __index = self })
            return value
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setX() end
        function ISButton:setY() end
        function ISButton:setHeight() end
        function ISButton:setVisible(v) self.visible = v end
        function ISButton:setEnable() end
        function ISButton:setTitle() end

        ISWorldMap = {
            createChildren = function(self)
                self.buttonPanel = { x = 300, y = 400, height = 32 }
            end,
            prerender = function() end,
            render = function() end,
            close = function() return true end,
        }
        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end
        package.preload["ISUI/ISButton"] = function() return ISButton end

        PsychopatzCore = {}
        DTCommon = {
            SettlementDirectory = { List = function() return {} end },
            TraderService = { ForEach = function() end },
        }
        DTCommon.TraderPresentation = {
            GetPosition = function() return nil end,
            ListTraderRecords = function() return {} end,
        }
        DTAbstract = {}

        -- Reverse order: Dynamic Trading initializes the Core host first.
        T.truthy(require "DTAbstract/DTAbstract_WorldMap",
            "DTAbstract world map did not load first")

        PNC = { Core = {} }
        local Layers = require "PNC/UI/Map/PNC_MapLayerRegistry"
        T.truthy(Layers.Register("reverse_fixture", {
            render = function() end,
        }), "Hoomans reverse-order registration failed")

        local Host = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
        local ids = {}
        for _, entry in ipairs(Host.Overlays.List()) do ids[entry.id] = true end
        T.truthy(ids["PsychopatzCore:SurvivorWorldActors"],
            "Core SurvivorWorld actor-dot overlay disappeared")
        T.truthy(ids["DynamicTrading:DTAbstractDiscovery"],
            "DTAbstract discovery registration disappeared")
        T.truthy(ids["ProjectHoomans:reverse_fixture"],
            "Hoomans failed to register after DTAbstract")
        T.truthy(ISWorldMap._psychopatzCoreMapHostPatched,
            "reverse load order did not retain Core host")
        T.falsy(ISWorldMap._pncMapLayersPatched,
            "reverse load order restored Hoomans legacy patch")
        T.falsy(ISWorldMap._dtAbstractMapPatched,
            "reverse load order restored DT legacy patch")
    end)

    T.test("mapping", function()
        -- uses shared kernel T
        local registered
        DTCommon = {
            T = function(_, fallback) return fallback end,
            TraderService = {
                ForEach = function(callback)
                    callback("dt_caravan_one", {
                        p = "merchant_one",
                        l = "merchant_one",
                        m = { "merchant_one", "guard_one", "guard_two" },
                    })
                    callback("dt_caravan_two", {
                        p = "merchant_two",
                        l = "merchant_two",
                        m = { "merchant_two", "guard_three", "guard_four" },
                    })
                end,
            },
        }
        PNC = {
            ContextHub = {
                RegisterProvider = function(provider)
                    registered = provider
                end,
            },
        }

        T.load("DTLive", "client", "DTLive/DTLive_Context.lua")

        local Client = DTLive.Client
        Client.RefreshTraderMap()
        T.equal(Client.GetTraderID("merchant_one"), "dt_caravan_one",
            "merchant maps to its trader")
        T.equal(Client.GetTraderID("guard_one"), nil,
            "guard has no context-menu trade mapping")
        T.equal(Client.GetConversationTraderID("guard_one"), "dt_caravan_one",
            "guard maps to its caravan for conversation handoff")
        T.equal(Client.GetTraderLeaderID("dt_caravan_one"), "merchant_one",
            "conversation map resolves the merchant leader")
        T.truthy(registered and registered.isEnabled({ id = "merchant_one" }),
            "context provider enables the merchant")
        T.falsy(registered.isEnabled({ id = "guard_one" }),
            "context provider stays disabled for guards")

        local options = {}
        local menu = {
            addOption = function(_, label, _, callback)
                options[#options + 1] = { label = label, callback = callback }
            end,
        }
        registered.addOptions(menu, { id = "merchant_one" })
        T.equal(#options, 1, "merchant gets one context action")
        options = {}
        registered.addOptions(menu, { id = "guard_one" })
        T.equal(#options, 0, "guard gets no Dynamic Trading context action")

        Client.BindTrader("dt_caravan_three", "merchant_three", {
            "merchant_three", "guard_five", "guard_six",
        })
        T.equal(Client.GetConversationTraderID("guard_five"), "dt_caravan_three",
            "a repeated spawn binds a separate guard group")
        T.equal(Client.GetTraderID("merchant_two"), "dt_caravan_two",
            "repeated spawns preserve prior merchant records")
    end)

    T.test("radio_os_app", function()
        -- uses shared kernel T
        local app
        local invoked
        local remoteCalls = 0
        local providers = {
            { id = "dynamictrading:remote_traders" },
            { id = "dynamictrading:physical_traders" },
            { id = "projecthoomans:contacts" },
        }

        local OS = {
            RegisterApp = function(definition) app = definition end,
            UnregisterApp = function() end,
            ListContactProviders = function() return providers end,
            GetRegistryRevision = function() return 3 end,
            ListContacts = function(providerID, _, page)
                if providerID == "projecthoomans:contacts" then
                    return true, { contacts = {
                        { id = "npc:guard", title = "Guard", providerID = providerID,
                            actions = {} },
                    } }
                end
                if providerID == "dynamictrading:remote_traders" then
                    remoteCalls = remoteCalls + 1
                    if page and page.offset == 1 then
                        return true, { contacts = {
                            { id = "remote:two", title = "Trader Two",
                                providerID = providerID,
                                actions = { { id = "dynamictrading:trade",
                                    label = "Trade" } } },
                        } }
                    end
                    return true, { contacts = {
                        { id = "remote:one", title = "Trader One",
                            providerID = providerID,
                            marketEvents = {},
                            actions = { { id = "dynamictrading:trade",
                                label = "Trade" } } },
                    }, nextOffset = 1 }
                end
                return true, { contacts = {
                    { id = providerID .. ":one", title = "Trader One",
                        providerID = providerID,
                        marketEvents = providerID
                            == "dynamictrading:physical_traders" and {
                                {
                                    eventType = "food_shortage",
                                    headlineKey =
                                        "DTCommon_MarketEvent_FoodShortage_Headline",
                                },
                            } or {},
                        actions = { { id = "dynamictrading:trade", label = "Trade" } } },
                } }
            end,
            InvokeContact = function(providerID, _, contactID, actionID)
                invoked = {
                    providerID = providerID,
                    contactID = contactID,
                    actionID = actionID,
                }
                return true
            end,
        }
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] =
            function() return OS end

        DTCommon = {
            T = function(key, fallback)
                if key == "DTCommon_MarketEvent_FoodShortage_Headline" then
                    return "FOOD SHORTAGE"
                end
                return fallback
            end,
        }

        T.load("DTCommon", "client", "DTCommon/DTCommon_RadioOS.lua")
        T.truthy(app, "DTCommon registers its Core app")
        T.truthy(app.isAvailable({ active = true }),
            "scanner requires an active radio context")
        T.falsy(app.isAvailable({ active = false }),
            "scanner is unavailable without an active radio")

        local windowHeader
        local window = {
            customState = {},
            scale = 1,
            screenColors = function() return { r = 1, g = 1, b = 1, a = 1 } end,
            drawScreenHeader = function(_, title, status)
                windowHeader = { title = title, status = status }
                return { metrics = { x = 0, width = 240, lineHeight = 12 },
                    contentY = 20 }
            end,
            headerLayout = function()
                return { metrics = { x = 0, width = 240, lineHeight = 12 },
                    contentY = 20 }
            end,
            screenListLayout = function(_, count, _, selected, header)
                return { first = selected or 1, visible = math.min(count, 2),
                    rowHeight = 13, x = 0, y = header.contentY, width = 240,
                    metrics = { scale = 1 } }
            end,
            screenRowRect = function(_, layout, offset)
                return { x = layout.x, y = layout.y + offset * layout.rowHeight,
                    w = layout.width, h = 12 }
            end,
            isInside = function(_, rect, x, y)
                return x >= rect.x and x <= rect.x + rect.w
                    and y >= rect.y and y <= rect.y + rect.h
            end,
            drawSprite = function() end,
            drawTextClipped = function() end,
            drawRect = function() end,
        }
        local context = { active = true }
        T.equal(app.open(context, window), "custom", "scanner opens a custom Core page")
        T.equal(#window.customState.traderRows, 3,
            "scanner combines only namespaced trader providers")
        T.equal(remoteCalls, 2, "scanner follows bounded provider pagination")
        app.render(context, window, { x = 0, y = 0, w = 256, h = 160 })
        T.contains(windowHeader.status, "MARKET NEWS: FOOD SHORTAGE",
            "Radio OS exposes grounded active market news")
        window.customState.traderIndex = 3
        app.render(context, window, { x = 0, y = 0, w = 256, h = 160 })
        T.equal(windowHeader.status, "NO MARKET NEWS",
            "Radio OS reports truthful no-news for an unaffected trader")
        window.customState.traderIndex = 1
        local hit = app.hitTest(context, window, 12, 21)
        T.truthy(hit and hit.index, "scanner row is directly clickable")
        T.truthy(app.onScreenClick(context, window, hit),
            "scanner delegates a clicked trade row")
        T.equal(invoked.providerID, "dynamictrading:physical_traders",
            "selected row keeps its owning provider")
        T.equal(invoked.actionID, "dynamictrading:trade",
            "selected row keeps its provider action")
    end)

    T.test("radio_os_physical_provider", function()
        -- uses shared kernel T
        local registered
        local opened
        local talked
        local legacyTalkCalled = false
        local player = {
            getX = function() return 100 end,
            getY = function() return 100 end,
        }

        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] = function()
            return {
                UnregisterContactProvider = function() end,
                RegisterContactProvider = function(provider) registered = provider end,
            }
        end

        DTCommon = {
            STATUS_READY = "READY",
            T = function(_, fallback) return fallback end,
            TraderService = {
                ForEach = function(callback)
                    callback("settlement_near", {
                        n = "Near Settlement",
                        s = "READY",
                        a = 0,
                        p = "merchant_near",
                        g = "faction_near",
                    })
                    callback("settlement_far", {
                        n = "Far Settlement",
                        s = "READY",
                        a = 0,
                        p = "merchant_far",
                        g = "faction_far",
                    })
                    callback("caravan_near", {
                        n = "Remote Caravan",
                        s = "READY",
                        a = 1,
                        p = "merchant_caravan",
                        g = "faction_caravan",
                    })
                    callback("guard_binding", {
                        n = "Guard Binding",
                        s = "READY",
                        a = 0,
                        p = "guard_near",
                        g = "faction_near",
                    })
                end,
                GetRecord = function(id)
                    if id == "settlement_near" then
                        return { s = "READY", a = 0, p = "merchant_near",
                            g = "faction_near" }
                    end
                    return nil
                end,
            },
            Client = {
                OpenTrader = function(id, options)
                    opened = { id = id, options = options }
                    return true
                end,
                RequestTalk = function()
                    legacyTalkCalled = true
                    return false, "legacy_talk_must_not_run"
                end,
            },
        }

        local bodies = {
            merchant_near = {
                getX = function() return 103 end,
                getY = function() return 104 end,
                isDead = function() return false end,
            },
            merchant_far = {
                getX = function() return 200 end,
                getY = function() return 200 end,
                isDead = function() return false end,
            },
            merchant_caravan = {
                getX = function() return 101 end,
                getY = function() return 101 end,
                isDead = function() return false end,
            },
            guard_near = {
                getX = function() return 101 end,
                getY = function() return 101 end,
                isDead = function() return false end,
            },
        }

        PNC = {
            NPCSelection = {
                BuildEntry = function(body, record, snapshot)
                    return {
                        id = record.id,
                        zombie = body,
                        record = record,
                        snapshot = snapshot,
                    }
                end,
            },
            Conversation = {},
            Registry = {
                GetLiveZombie = function(id) return bodies[id] end,
                Get = function(id)
                    return {
                        id = id,
                        identitySeed = 7,
                        presenceState = "live",
                    }
                end,
            },
            Factions = {
                GetNPCAffiliation = function(id)
                    if id == "guard_near" then
                        return { role = "guard", factionID = "faction_near" }
                    end
                    if id == "merchant_caravan" then
                        return { role = "trader", factionID = "faction_caravan" }
                    end
                    return { role = "trader", factionID = "faction_near" }
                end,
            },
            CharacterWindowShared = {
                BuildPortraitSpec = function(id)
                    return { id = id, identitySeed = 7, preferDescriptor = true }
                end,
            },
        }
        DTLive = {
            Caravan = {
                ResolveTraderDisplayName = function(record)
                    return record.n .. " Canonical"
                end,
            },
            Client = {
                RequestTraderConversation = function(traderID, options)
                    talked = { traderID = traderID, options = options }
                    return true, "access_requested"
                end,
            },
        }
        getSpecificPlayer = function() return player end

        T.load("DTLive", "client", "DTLive/DTLive_RadioOS.lua")
        T.truthy(registered, "physical provider registers with Core")
        local page = registered.list(registered, { offset = 0, limit = 12 })
        T.equal(page.total, 1, "only one nearby physical merchant is listed")
        T.equal(page.contacts[1].id, "settlement_near",
            "abstract, far and guard bindings are excluded")
        T.truthy(page.contacts[1].portraitDescriptor,
            "verified local merchant may provide a portrait descriptor")
        T.equal(page.contacts[1].capabilities.npcID, "merchant_near",
            "contact retains the verified merchant target")

        local accepted = registered.invoke(registered, "settlement_near",
            "dynamictrading:physical_trade")
        T.truthy(accepted, "physical action delegates to V2 OpenTrader")
        T.equal(opened.id, "settlement_near", "action keeps trader identity")
        T.equal(opened.options.mode, "trade", "action uses existing trade mode")
        T.equal(opened.options.npcID, "merchant_near",
            "action carries the verified nearby merchant")
        local talkAccepted = registered.invoke(registered, "settlement_near",
            "dynamictrading:physical_talk")
        T.truthy(talkAccepted, "physical Talk requests shared conversation")
        T.truthy(talked and talked.traderID,
            "physical Talk did not reach shared conversation adapter")
        T.equal(talked.traderID, "settlement_near",
            "Talk keeps canonical trader identity")
        T.equal(talked.options.mode, "physical",
            "Talk carries physical provider mode")
        T.equal(talked.options.npcID, "merchant_near",
            "Talk carries the verified nearby Hoomans body")
        T.falsy(legacyTalkCalled,
            "physical RadioOS Talk must not invoke legacy DT TalkService")
        T.falsy(registered.invoke(registered, "settlement_near", "bad_action"),
            "provider rejects unsupported actions")
    end)

    T.test("semantic_execution_adapter", function()
        -- uses shared kernel T
        package.path = (os.getenv("PZ_TEST_REPOSITORY")
            or ".")
            .. "/tools/providers/dt/lua/?.lua;"
            .. (os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore")
            .. "/tools/semantic_harness/lua/?.lua;"
            .. package.path

        local SemanticExecution = require "worker/SemanticExecution"
        local Abstract = require "provider/DTAbstract"
        local Hoomans = require "provider/DTLive"

        local function callbacks()
            return {
                buildContext = function(context)
                    return { provider = context.provider }
                end,
                submitText = function(_, text)
                    return { accepted = true, text = text }
                end,
                previewText = function(_, text)
                    return { preview = text }
                end,
                submitFrame = function(_, frame)
                    return { frame = frame }
                end,
                snapshot = function(context)
                    return { provider = context.provider }
                end,
            }
        end

        local abstract, abstractReason = Abstract.New(
            SemanticExecution,
            { provider = "abstract" },
            callbacks()
        )
        T.truthy(abstract, abstractReason)
        T.equal(abstract:describe().providerID, "DTAbstract",
            "DTAbstract adapter lost provider identity")
        T.equal(abstract:describe().materializationMode, "abstract",
            "DTAbstract adapter is not abstract")
        T.equal(abstract:submitText("hello").text, "hello",
            "DTAbstract adapter did not delegate Core text callback")

        local physical, physicalReason = Hoomans.New(
            SemanticExecution,
            { provider = "physical" },
            callbacks()
        )
        T.truthy(physical, physicalReason)
        T.equal(physical:describe().providerID, "DTLive",
            "DTLive adapter lost provider identity")
        T.equal(physical:describe().materializationMode, "physical",
            "DTLive adapter is not physical")
        T.equal(physical:submitFrame({ id = "choice-1" }).frame.id, "choice-1",
            "DTLive adapter did not delegate Core frame callback")

        local missing, missingReason = Abstract.New(nil, {}, {})
        T.equal(missing, nil, "adapter accepted missing Core execution contract")
        T.equal(missingReason, "core_execution_contract_required",
            "adapter reported the wrong missing Core contract reason")
    end)

    T.test("radio_identity_reveal_and_medium_convo_parity", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local nowBox = { t = 1000 }
        getCore = function()
            return { getScreenWidth = function() return 1280 end, getScreenHeight = function() return 720 end }
        end
        getTimeInMillis = function() return nowBox.t end
        getSpecificPlayer = function()
            return { getUsername = function() return "Psycho patz" end, Say = function() end }
        end
        getPlayer = getSpecificPlayer
        Events = Events or {
            OnTick = { Add = function() end, Remove = function() end },
            OnServerCommand = { Add = function() end, Remove = function() end },
        }
        ISPanel = ISPanel or {}
        function ISPanel:derive(name) local cls = { _name = name }; setmetatable(cls, { __index = self }); return cls end
        function ISPanel:new(x, y, w, h) local o = { x = x, y = y, width = w, height = h, children = {} }; setmetatable(o, { __index = self }); return o end
        function ISPanel:initialise() end
        function ISPanel:instantiate() end
        function ISPanel:addToUIManager() end
        function ISPanel:removeFromUIManager() end
        function ISPanel:setVisible(v) self._visible = v end
        function ISPanel:setX(v) self.x = v end
        function ISPanel:setY(v) self.y = v end
        function ISPanel:setWidth(v) self.width = v end
        function ISPanel:setHeight(v) self.height = v end
        function ISPanel:getX() return self.x end
        function ISPanel:getY() return self.y end
        function ISPanel:getWidth() return self.width end
        function ISPanel:getHeight() return self.height end
        function ISPanel:setAlwaysOnTop() end
        function ISPanel:bringToTop() end
        function ISPanel:addChild(c) self.children[#self.children + 1] = c end
        function ISPanel:update() end
        function ISPanel:prerender() end
        function ISPanel:drawRect() end
        function ISPanel:drawTextCentre() end
        function ISPanel:onKeyRelease() return false end
        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() ISButton = ISButton or ISPanel:derive("ISButton"); return ISButton end
        package.preload["ISUI/ISTextEntryBox"] = function() ISTextEntryBox = ISTextEntryBox or ISPanel:derive("ISTextEntryBox"); return ISTextEntryBox end
        package.preload["ISUI/ISCollapsableWindow"] = function() ISCollapsableWindow = ISCollapsableWindow or ISPanel:derive("ISCollapsableWindow"); return ISCollapsableWindow end
        package.preload["ISUI/ISUIElement"] = function() ISUIElement = ISUIElement or ISPanel:derive("ISUIElement"); return ISUIElement end
        package.preload["ISUI/ISScrollingListBox"] = function() ISScrollingListBox = ISScrollingListBox or ISPanel:derive("ISScrollingListBox"); return ISScrollingListBox end
        package.preload["ISUI/ISComboBox"] = function() ISComboBox = ISComboBox or ISPanel:derive("ISComboBox"); return ISComboBox end
        package.preload["ISUI/ISTickBox"] = function() ISTickBox = ISTickBox or ISPanel:derive("ISTickBox"); return ISTickBox end
        package.preload["ISUI/ISToolTip"] = function() ISToolTip = ISToolTip or ISPanel:derive("ISToolTip"); return ISToolTip end
        package.preload["ISUI/ISModalDialog"] = function() ISModalDialog = ISModalDialog or ISPanel:derive("ISModalDialog"); return ISModalDialog end
        package.preload["ISUI/ISLabel"] = function() ISLabel = ISLabel or ISPanel:derive("ISLabel"); return ISLabel end
        package.preload["ISUI/ISSliderPanel"] = function() ISSliderPanel = ISSliderPanel or ISPanel:derive("ISSliderPanel"); return ISSliderPanel end
        package.preload["ISUI/ISRichTextPanel"] = function() ISRichTextPanel = ISRichTextPanel or ISPanel:derive("ISRichTextPanel"); return ISRichTextPanel end
        package.preload["ISUI/ISPanelJoypad"] = function() ISPanelJoypad = ISPanelJoypad or ISPanel:derive("ISPanelJoypad"); return ISPanelJoypad end
        package.preload["ISUI/ISTabPanel"] = function() ISTabPanel = ISTabPanel or ISPanel:derive("ISTabPanel"); return ISTabPanel end
        package.preload["ISUI/ISResizeableButton"] = function()
            ISResizableButton = ISResizableButton or ISPanel:derive("ISResizableButton")
            ISResizeableButton = ISResizableButton
            return ISResizableButton
        end
        package.preload["ISUI/ISResizeWidget"] = function() ISResizeWidget = ISResizeWidget or ISPanel:derive("ISResizeWidget"); return ISResizeWidget end
        package.preload["ISUI/ISImage"] = function() ISImage = ISImage or ISPanel:derive("ISImage"); return ISImage end
        package.preload["ISUI/ISProgressBar"] = function() ISProgressBar = ISProgressBar or ISPanel:derive("ISProgressBar"); return ISProgressBar end
        package.preload["ISUI/ISUI3DModel"] = function() ISUI3DModel = ISUI3DModel or ISPanel:derive("ISUI3DModel"); return ISUI3DModel end

        PsychopatzConversationMsgInput = {
            new = function(_, x, y, w, h, opts)
                local part = {
                    x = x, y = y, width = w, height = h, opts = opts, title = opts.title,
                    entry = { focus = function() end, unfocus = function() end },
                }
                function part:initialise() end
                function part:instantiate() end
                function part:addToUIManager() end
                function part:removeFromUIManager() end
                function part:setReveal() end
                function part:setAlwaysOnTop() end
                function part:bringToTop() end
                function part:setVisible(v) self._visible = v end
                function part:setX(v) self.x = v end
                function part:setY(v) self.y = v end
                function part:getX() return self.x end
                function part:getY() return self.y end
                function part:getWidth() return self.width end
                function part:getHeight() return self.height end
                function part:refreshControls() end
                function part:blurInput() end
                return part
            end,
        }

        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local Lines = require("DTCommon/DTCommon_TraderDialogueLines")
        local Channel = require("PsychopatzCore/Conversation/PsychopatzConversationChannel")
        local KnowledgeClient = require("PsychopatzCore/Actors/PsychopatzActorKnowledgeClient")
        local CoreConv = require("PsychopatzCore/UI/Conversation/PsychopatzConversation")
        local CoreClient = require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
        require("PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSDevice")
        require("PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSWindow")
        local prevGetOpen = PsychopatzCore.RadioOS.GetOpenWindow
        PsychopatzCore.RadioOS.GetOpenWindow = function()
            return {
                _closed = false, presentationState = "visible", context = { powered = true },
                isVisible = function() return true end,
                visibleBodyRect = function() return { x = 100, y = 100, w = 220, h = 360 } end,
                pulseTransmit = function() end,
            }
        end

        -- 1) Parse real EN trader_trading.convo pack & verify medium-aware selection (standalone PNC == nil)
        local prevPNC = _G.PNC
        _G.PNC = nil
        local f = assert(io.open("Contents/mods/DTCommon/common/media/translation/EN/ConvoBlocks/social/trader_trading.convo", "r"))
        local convoText = f:read("*a")
        f:close()
        local parsed, parseErr = ConvoDSL.ParseText(convoText, "trader_trading.convo", "EN")
        T.truthy(parsed and not parseErr, "EN trader_trading.convo parses cleanly: " .. tostring(parseErr))
        ConvoDSL.ApplyScripts({ parsed }, "EN")

        local weakReply = Lines.TradeReply("merchant", "radio", { approval = 0 }, {}, "hattie", { quality = "weak" })
        local radioReply = Lines.TradeReply("merchant", "radio", { approval = 0 }, {}, "hattie", { quality = "clear" })
        local liveReply = Lines.TradeReply("merchant", "in_person", { approval = 0 }, {}, "hattie")
        T.contains(weakReply, "static", "weak radio trade reply uses weak .convo variant")
        T.contains(radioReply, "radio", "clear radio trade reply uses radio .convo variant")
        T.contains(liveReply, "take a look", "in_person trade reply uses live .convo variant")

        -- 2) Screenshot repro: radio identity reveal while typing removes "What's your name?" and persists on landing
        local record = {
            id = "trader:hattie",
            l = "actor:hattie",
            m = { "actor:hattie", "actor:guard_h" },
            n = "Hattie Cross",
            ca = { actorID = "actor:hattie", provider = "DTAbstract" },
        }
        DTCommon = DTCommon or {}
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "trader:hattie" and record or nil end,
            ForEach = function(fn) fn("trader:hattie", record) end,
        }
        local hattieProj = {
            actorID = "actor:hattie", provider = "DTAbstract", role = "trader",
            displayName = "Hattie Cross", identitySeed = 42, isFemale = true,
            portrait = { id = "actor:hattie", identitySeed = 42, isFemale = true },
        }
        local prevResolve = CoreClient.Resolve
        local prevPortrait = CoreClient.GetPortraitSpec
        CoreClient.Resolve = function(id)
            if tostring(id) == "actor:hattie" then return hattieProj, { canonicalActorID = "actor:hattie" } end
            return nil, "not_found"
        end
        CoreClient.GetPortraitSpec = function(p) return p and p.portrait or nil end

        KnowledgeClient.Store = {}
        package.loaded["DTCommon/Conversation/DTCommon_TraderConvoSquad"] = nil
        local TraderConvo = require("DTCommon/DTCommon_TraderConversation")
        local host = TraderConvo.Open("trader:hattie", "actor:hattie", {
            mode = "radio", channelFreqKhz = 101.0, allowRadioPickup = false, persistHistory = false,
        })
        T.truthy(host ~= nil, "radio trader conversation opened")
        T.equal(package.loaded["DTCommon/Conversation/DTCommon_TraderConvoSquad"], nil,
            "radio call NEVER loads or constructs SquadStage builder")
        T.equal(host.spec.rebuildOnDirty ~= nil, true, "uses event-driven rebuildOnDirty")
        T.equal(host.spec.refreshPresentation, nil, "no 500ms refreshPresentation polling callback")
        T.equal(host:resolveSpeakerLabel(), "Stranger", "initial radio header is Stranger")

        nowBox.t = 2500
        host:tick(nowBox.t)
        local function hasChoice(id)
            for _, c in ipairs(host.choicesPart.choices or {}) do
                if c.id == id then return true end
            end
            return false
        end
        T.equal(hasChoice("core.question.identity"), true, "What's your name? visible initially")
        T.equal(hasChoice("DT.trade"), false, "DT.trade hidden on radio")
        T.equal(hasChoice("summon_trader"), true, "remoteSummon choice visible on radio")

        -- Async identity reply arrives while busy typing
        host.session:queueMessage("npc", { text = "Okay Psycho, nice to meet you. I'm Hattie.", delayMs = 600 })
        T.equal(host.session.busy, true, "busy while Hattie types reply")
        KnowledgeClient.ApplySnapshot({
            actorID = "actor:hattie",
            knowledge = {
                actorID = "actor:hattie", state = "known",
                nameKnown = true, knownName = "Hattie", revision = 2,
            },
        })
        host:tick(nowBox.t)
        T.equal(host:resolveSpeakerLabel(), "Hattie", "header updated to Hattie")
        T.truthy(host.session.pendingChoices ~= nil, "updated choices queued into pendingChoices while busy")

        nowBox.t = 4200
        host:tick(nowBox.t)
        T.equal(host.session.busy, false, "typing complete")
        T.equal(hasChoice("core.question.identity"), false, "What's your name? removed immediately after reveal")
        T.equal(hasChoice("about_you"), true, "Tell me about yourself. replaces ask name")

        host.session:enterNode("landing", true)
        T.equal(hasChoice("core.question.identity"), false, "What's your name? NEVER resurrects on landing re-entry")
        T.equal(hasChoice("about_you"), true, "about_you persists on landing re-entry")

        CoreConv.CloseInline("test_done")
        PsychopatzCore.RadioOS.GetOpenWindow = prevGetOpen
        CoreClient.Resolve = prevResolve
        CoreClient.GetPortraitSpec = prevPortrait
        _G.PNC = prevPNC
    end)

    T.test("radio_profanity_uses_core_social_pipeline_and_route_result_updates_active_host", function()
        T.addPackagePaths({
            { "DTAbstract", "client" },
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        local clockHours = 20.0
        getGameTime = function() return { getWorldAgeHours = function() return clockHours end } end
        getTimeInMillis = function() return 1000 end
        isClient = function() return false end
        isServer = function() return true end
        local serverCmdHandler = nil
        Events = Events or {}
        Events.OnTick = Events.OnTick or { Add = function() end, Remove = function() end }
        Events.OnClientCommand = Events.OnClientCommand or { Add = function() end, Remove = function() end }
        Events.OnServerCommand = {
            Add = function(fn) serverCmdHandler = fn end,
            Remove = function() end,
        }
        getSpecificPlayer = function() return { getUsername = function() return "Psycho" end } end
        getPlayer = getSpecificPlayer

        local prevPNC = _G.PNC
        _G.PNC = nil

        local ConvoDSL = require("PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
        local Semantic = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        local Policy = require("DTCommon/Conversation/DTCommon_TraderConvoPolicy")
        local Choices = require("DTCommon/Conversation/DTCommon_TraderConvoChoices")
        local Context = require("DTCommon/Conversation/DTCommon_TraderConvoContext")

        -- Parse Core insult.convo + DT trader_social_ext.convo override
        local fBase = assert(io.open("../psychopatzCore/Contents/mods/PsychopatzCore/common/media/translation/EN/ConvoBlocks/social/acts/insult.convo", "r"))
        local pBase, eBase = ConvoDSL.ParseText(fBase:read("*a"), "insult.convo", "EN")
        fBase:close()
        T.truthy(pBase and not eBase, "Core insult.convo parses cleanly")
        local fExt = assert(io.open("Contents/mods/DTCommon/common/media/translation/EN/ConvoBlocks/social/trader_social_ext.convo", "r"))
        local pExt, eExt = ConvoDSL.ParseText(fExt:read("*a"), "trader_social_ext.convo", "EN")
        fExt:close()
        T.truthy(pExt and not eExt, "DT trader_social_ext.convo parses cleanly")
        ConvoDSL.ApplyScripts({ pBase, pExt }, "EN")

        local record = {
            id = "trader:hattie", l = "actor:hattie", m = { "actor:hattie" },
            ca = { actorID = "actor:hattie", provider = "DTAbstract", route = { active = true } },
        }
        DTCommon = DTCommon or {}
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "trader:hattie" and record or nil end,
            ForEach = function(fn) fn("trader:hattie", record) end,
        }

        -- 1) Standalone "fuck you" hits Core social act pipeline (NOT "Tell me what you need from the road.")
        SocialNLU.Register(true)
        local ir = Semantic.Parser.Parse("fuck you")
        local resp = Policy.ResponseFor("trader:hattie", ir, {
            actorID = "actor:hattie", traderID = "trader:hattie",
            traderRole = "trader", conversationMode = "radio",
            signalInfo = { quality = "clear" }, relationship = { approval = 0 },
        })
        T.equal(resp.branch, "SOCIAL_ACT_INSULT", "fuck you hits SOCIAL_ACT_INSULT in standalone DT")
        T.truthy(resp.text ~= "Tell me what you need from the road.", "never falls through to generic road line")
        T.contains(resp.text, "prices", "uses DT trader_social_ext.convo radio override")

        -- 2) En-route state updates "Can you head my way?" choice cleanly
        local enRouteChoices = Choices.BuildLandingChoices(
            { identityNameKnown = true, knowledge = { nameKnown = true }, channel = { capabilities = { remoteSummon = true } } },
            { traderID = "trader:hattie", actorID = "actor:hattie", role = "trader", mode = "radio", record = record, leaderID = "actor:hattie", roster = { "actor:hattie" }, context = {} }
        )
        local summonRow = nil
        for _, c in ipairs(enRouteChoices) do
            if c.id == "summon_trader" then summonRow = c break end
        end
        T.truthy(summonRow ~= nil, "summon_trader choice present")
        T.equal(summonRow.enabled, false, "summon_trader disabled while en route")
        T.contains(summonRow.text, "en route", "summon_trader label reflects en route status")

        -- 3) DTAbstract RouteToPlayerResult appends message through Conversation.GetActiveHost()
        local queued = {}
        local fakeHost = {
            session = {
                queueMessage = function(_, speaker, payload)
                    queued[#queued + 1] = { speaker = speaker, text = payload.text }
                end,
            },
            markDirty = function() end,
        }
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        local prevGetActive = PsychopatzCore.Conversation.GetActiveHost
        PsychopatzCore.Conversation.GetActiveHost = function() return fakeHost end
        package.loaded["DTAbstract/DTAbstract_CoreConversation"] = nil
        require("DTAbstract/DTAbstract_CoreConversation")
        T.truthy(type(serverCmdHandler) == "function", "DTAbstract server command hook registered")
        serverCmdHandler("DTAbstract", "RouteToPlayerResult", {
            traderID = "trader:hattie", accepted = true, distance = 120, etaHours = 1.5,
        })
        T.equal(#queued, 1, "RouteToPlayerResult delivers reply through GetActiveHost")
        T.contains(queued[1].text, "120m", "RouteToPlayerResult includes distance")
        T.contains(queued[1].text, "1.5h", "RouteToPlayerResult includes ETA")

        -- 4) Shared DTCommon RequestRouteToPlayer uses DTCommon module for both providers
        local sentCommands = {}
        local prevSend = sendClientCommand
        sendClientCommand = function(_, modID, cmd, args)
            sentCommands[#sentCommands + 1] = { modID = modID, cmd = cmd, args = args }
        end
        DTCommon.MOD_ID = "DTCommon"
        package.loaded["DTCommon/DTCommon_Client"] = nil
        local DTClient = require("DTCommon/DTCommon_Client")
        T.equal(DTClient.RequestRouteToPlayer("trader:hattie"), true, "DTCommon.Client.RequestRouteToPlayer succeeded")
        T.equal(sentCommands[1].modID, "DTCommon", "RouteToPlayer dispatches on shared DTCommon module")
        T.equal(sentCommands[1].cmd, "RouteToPlayer", "RouteToPlayer command name preserved")
        T.equal(sentCommands[1].args.traderID, "trader:hattie", "RouteToPlayer carries traderID")
        DTClient.HandleRouteToPlayerResult({
            traderID = "trader:hattie", accepted = true, distance = 250, etaHours = 2.0,
        })
        T.equal(#queued, 2, "DTCommon RouteToPlayerResult delivers reply through GetActiveHost")
        T.contains(queued[2].text, "250m", "DTCommon RouteToPlayerResult includes distance")
        sendClientCommand = prevSend

        PsychopatzCore.Conversation.GetActiveHost = prevGetActive
        _G.PNC = prevPNC
    end)

    T.test("dt_standalone_core_actor_ui_bridge_exposes_trader_rows_and_disclaimer_tabs", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local prevPNC = _G.PNC
        _G.PNC = nil

        local record = {
            id = "trader:hattie",
            n = "Hattie",
            role = "trader",
            ca = {
                actorID = "actor:hattie",
                provider = "DTAbstract",
                providerState = "abstract",
                worldRole = "roaming",
                lifecycleState = "traveling",
                journeyKind = "settlement",
                destinationSettlementID = "town:westpoint",
                recentSettlements = { "town:muldraugh", "town:rosewood" },
            },
            socialFeedback = {
                ["player:local"] = { approval = -20, respect = -5, hostilityCount = 2, priceModifier = 1.25 },
            },
        }
        DTCommon = DTCommon or {}
        DTCommon = DTCommon or {}
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "trader:hattie" and record or nil end,
            ForEach = function(fn) fn("trader:hattie", record) end,
        }

        local CW = require("PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        local RUI = require("PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        local DebugClient = require("PsychopatzCore/Actors/PsychopatzActorDebugClient")
        local Bridge = require("DTCommon/DTCommon_CoreActorUIBridge")
        Bridge._installed = false
        Bridge.Install()

        -- Standalone still shows PH disclaimer tabs cleanly
        T.equal(CW.GetTab("Skills").isPlaceholder, true, "Skills shows PH disclaimer in DT_STANDALONE")
        T.equal(CW.GetTab("Health").isPlaceholder, true, "Health shows PH disclaimer in DT_STANDALONE")

        -- CharacterWindow context enriched by DT provider
        local ctx = CW.BuildContext("actor:hattie")
        T.equal(ctx.displayName, "Hattie", "CharacterWindow resolves DT trader displayName")
        T.equal(ctx.provider, "DTAbstract", "CharacterWindow resolves DTAbstract provider")

        -- RelationshipDebugUI includes DT section rows (Trader ID, Journey Kind, Price Mod)
        local relRows = RUI.BuildRows({
            authorized = true,
            actorID = "actor:hattie",
            actorName = "Hattie",
            targetKey = "player:local",
            relationship = { approval = -20, respect = -5, state = "enemy", hostilityCount = 2 },
        })
        local flat = {}
        for i = 1, #relRows do flat[#flat + 1] = relRows[i].label .. "=" .. relRows[i].value end
        local joined = table.concat(flat, " | ")
        T.contains(joined, "Trader ID=trader:hattie", "DT section exposes Trader ID")
        T.contains(joined, "Journey Kind=settlement", "DT section exposes Journey Kind")
        T.contains(joined, "Price Mod=1.25x", "DT section exposes Price Modifier")
        T.contains(joined, "Recent Towns=town:muldraugh, town:rosewood", "DT section exposes recent towns")

        -- ActorDebugClient roster includes DT traders even in standalone
        local roster = DebugClient.GetRoster()
        local found = false
        for i = 1, #roster do
            if roster[i].id == "actor:hattie" then found = true break end
        end
        T.truthy(found, "ActorDebugClient roster includes Hattie in DT_STANDALONE")

        _G.PNC = prevPNC
    end)

    T.test("input_box_target_switch_supports_squad_and_single_roster_not_radio", function()
        T.addPackagePaths({
            { "DTAbstract", "client" },
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        local CoreClient = require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"] = function()
            return {}
        end
        local ActorInput = require("PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
        package.preload["PsychopatzCore/UI/Conversation/Parts/PsychopatzConversationMsgInput"] = nil
        local prevPNC = _G.PNC
        _G.PNC = nil

        local record = {
            id = "trader:caravan",
            n = "Patti Cole",
            l = "actor:patti",
            m = { "actor:patti", "actor:guard1" },
            s = "READY",
            ca = { provider = "DTAbstract", actorID = "actor:patti" },
        }
        DTCommon = DTCommon or {}
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "trader:caravan" and record or nil end,
            ForEach = function(fn) fn("trader:caravan", record) end,
        }
        local actors = {
            ["actor:patti"] = {
                actorID = "actor:patti", provider = "DTAbstract", role = "merchant",
                displayName = "Patti Cole", identitySeed = 11, isFemale = true,
                portrait = { id = "actor:patti", identitySeed = 11, isFemale = true },
            },
            ["actor:guard1"] = {
                actorID = "actor:guard1", provider = "DTAbstract", role = "guard",
                displayName = "Marcus Vance", identitySeed = 22, isFemale = false,
                portrait = { id = "actor:guard1", identitySeed = 22, isFemale = false },
            },
        }
        local prevResolve = CoreClient.Resolve
        local prevPortrait = CoreClient.GetPortraitSpec
        CoreClient.Resolve = function(id)
            local row = actors[tostring(id)]
            if row then return row, { canonicalActorID = row.actorID } end
            return nil, "not_found"
        end
        CoreClient.GetPortraitSpec = function(p) return p and p.portrait or nil end

        local TraderConvo = require("DTCommon/DTCommon_TraderConversation")

        -- 1. Single-NPC in-person conversation with squad roster enables < / >
        local returnToSquad = { traderID = "trader:caravan", actorID = "actor:patti", options = { mode = "nearby" } }
        local singleSpec, err = TraderConvo.BuildSpec("trader:caravan", "actor:patti", {
            mode = "in_person",
            sceneMode = "single",
            fullView = false,
            roster = { "actor:patti", "actor:guard1" },
            returnToSquad = returnToSquad,
        })
        T.truthy(singleSpec, "single-NPC spec built: " .. tostring(err))
        T.equal(type(singleSpec.onPrevTarget), "function", "single-NPC wires onPrevTarget")
        T.equal(type(singleSpec.onNextTarget), "function", "single-NPC wires onNextTarget")

        local refreshedSpec = nil
        local mockView = {
            spec = singleSpec,
            session = { npcID = "actor:patti", busy = false, queue = {} },
            isConversationInteractive = function() return true end,
            refreshConversationSpec = function(self, nextSpec)
                refreshedSpec = nextSpec
                self.spec = nextSpec
                self.session.npcID = nextSpec.npcID
                return true
            end,
        }
        local inputState = ActorInput.GetState(mockView)
        T.equal(inputState.hasMultipleTargets, true, "ActorInput reports hasMultipleTargets for squad roster")
        T.equal(singleSpec.onNextTarget(mockView), true, "onNextTarget switched speaker")
        T.truthy(refreshedSpec, "refreshConversationSpec was invoked")
        T.equal(refreshedSpec.npcID, "actor:guard1", "switched to guard1")
        T.equal(type(refreshedSpec.onClosed), "function", "returnToSquad preserved on switch")

        -- 2. SquadStage conversation cycles spotlight without tearing down session
        local squadSpec, squadErr = TraderConvo.BuildSpec("trader:caravan", "actor:patti", {
            mode = "nearby",
            sceneMode = "squad",
            fullView = true,
            roster = { "actor:patti", "actor:guard1" },
        })
        T.truthy(squadSpec, "squad spec built: " .. tostring(squadErr))
        T.equal(type(squadSpec.onPrevTarget), "function", "squad wires onPrevTarget")
        T.equal(type(squadSpec.onNextTarget), "function", "squad wires onNextTarget")

        local selectedIdx = nil
        local squadView = {
            spec = squadSpec,
            session = { npcID = "actor:patti", actorConversationService = { stale = true }, busy = false, queue = {} },
            isConversationInteractive = function() return true end,
            squadStage = {
                activeActorID = "actor:patti",
                selectMemberIndex = function(self, idx)
                    selectedIdx = idx
                    local m = squadSpec.squadMembers[idx]
                    self.activeActorID = m.actorID
                    squadSpec.onSelectSquadMember(m)
                    return true
                end,
            },
        }
        local squadState = ActorInput.GetState(squadView)
        T.equal(squadState.hasMultipleTargets, true, "ActorInput reports hasMultipleTargets for SquadStage")
        T.equal(squadSpec.onNextTarget(squadView), true, "SquadStage onNextTarget succeeded")
        T.equal(selectedIdx, 2, "SquadStage spotlighted second member")
        T.equal(squadSpec.npcID, "actor:guard1", "SquadStage retargeted spec.npcID")
        T.equal(squadSpec.context.actorID, "actor:guard1", "SquadStage retargeted context.actorID")

        -- 3. Radio conversation keeps switcher hidden
        local radioSpec, radioErr = TraderConvo.BuildSpec("trader:caravan", "actor:patti", {
            mode = "radio",
            channelFreqKhz = 101.0,
            allowRadioPickup = false,
            roster = { "actor:patti", "actor:guard1" },
        })
        T.truthy(radioSpec, "radio spec built: " .. tostring(radioErr))
        T.equal(radioSpec.onPrevTarget, nil, "radio does not wire onPrevTarget")
        T.equal(radioSpec.onNextTarget, nil, "radio does not wire onNextTarget")
        local radioState = ActorInput.GetState({
            spec = radioSpec,
            session = { npcID = "actor:patti", busy = false, queue = {} },
            isConversationInteractive = function() return true end,
        })
        T.equal(radioState.hasMultipleTargets, false, "radio hides nearby switcher arrows")

        -- 4. Physical DTLive trader NEVER enters SquadStage even if squad options are passed
        local liveRecord = {
            id = "trader:live",
            n = "Sam Reed",
            l = "actor:live_lead",
            m = { "actor:live_lead", "actor:live_guard" },
            s = "READY",
            ca = { provider = "DTLive", actorID = "actor:live_lead" },
        }
        actors["actor:live_lead"] = {
            actorID = "actor:live_lead", provider = "DTLive", role = "merchant",
            displayName = "Sam Reed", identitySeed = 33, isFemale = false,
            portrait = { id = "actor:live_lead", identitySeed = 33, isFemale = false },
        }
        actors["actor:live_guard"] = {
            actorID = "actor:live_guard", provider = "DTLive", role = "guard",
            displayName = "Alex Cole", identitySeed = 44, isFemale = true,
            portrait = { id = "actor:live_guard", identitySeed = 44, isFemale = true },
        }
        local prevGetRecord = DTCommon.TraderService.GetRecord
        DTCommon.TraderService.GetRecord = function(id)
            if id == "trader:live" then return liveRecord end
            return prevGetRecord(id)
        end
        local liveSpec, liveErr = TraderConvo.BuildSpec("trader:live", "actor:live_lead", {
            mode = "nearby",
            provider = "DTLive",
            sceneMode = "squad",
            fullView = true,
            roster = { "actor:live_lead", "actor:live_guard" },
        })
        T.truthy(liveSpec, "DTLive spec built: " .. tostring(liveErr))
        T.equal(liveSpec.sceneMode, nil, "physical DTLive trader NEVER enters SquadStage")
        T.equal(liveSpec.squadMembers, nil, "physical DTLive trader does not build squadMembers")
        DTCommon.TraderService.GetRecord = prevGetRecord

        CoreClient.Resolve = prevResolve
        CoreClient.GetPortraitSpec = prevPortrait
        _G.PNC = prevPNC
    end)

    T.test("place_id_raw_leak_guard_and_resolution", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local Place = require "DTCommon/DTCommon_PlacePresentation"
        local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
        local Dir = require "DTCommon/DTCommon_SettlementDirectory"

        -- Machine ID prefixes must all be detected and never leaked
        for _, badID in ipairs({
            "cm_gen_jd2ri", "tr_gen_12", "n_gen_abc", "gr_gen_5",
            "lc_gen_9", "fc_gen_2", "community_1", "settlement_42",
        }) do
            T.equal(Place.IsMachineIdentifier(badID), true, "Must flag machine ID: " .. badID)
        end
        T.equal(Place.IsMachineIdentifier("Muldraugh"), false, "Must allow human place name")

        -- Unresolved cm_gen_* must NOT leak in OriginResponse / DestinationResponse
        local rec = { ca = { originSettlementID = "cm_gen_jd2ri", destinationSettlementID = "cm_gen_unknown" } }
        local originUnresolved = Topics.OriginResponse(rec)
        local destUnresolved = Topics.DestinationResponse(rec)
        T.equal(string.find(originUnresolved, "cm_gen_", 1, true), nil, "Origin must not leak raw ID: " .. originUnresolved)
        T.equal(string.find(destUnresolved, "cm_gen_", 1, true), nil, "Destination must not leak raw ID: " .. destUnresolved)

        -- Resolving via SettlementDirectory returns real place name
        local prevDirGet = Dir and Dir.Get
        if Dir then
            Dir.Get = function(id)
                if id == "cm_gen_jd2ri" then return { settlementID = id, name = "Rosewood" } end
                return nil
            end
        end
        local originResolved = Topics.OriginResponse(rec)
        if Dir then Dir.Get = prevDirGet end
        T.equal(originResolved, "I came from Rosewood.", "Origin resolves cm_gen ID via SettlementDirectory")

        -- Resolving via SurvivorWorldClient discovery snapshot falls back cleanly
        local prevSWClient = PsychopatzCore.SurvivorWorldClient
        PsychopatzCore.SurvivorWorldClient = {
            FindDiscovery = function(kind, id)
                if kind == "community" and id == "cm_gen_jd2ri" then
                    return { entityID = id, kind = "community", name = "cm_gen_jd2ri", factionName = "Iron Traders" }
                end
                return nil
            end,
        }
        local originFaction = Topics.OriginResponse(rec)
        PsychopatzCore.SurvivorWorldClient = prevSWClient
        T.equal(originFaction, "I came from Iron Traders.", "Origin falls back to factionName when community name is raw ID")
    end)

    T.test("referral_disclosure_suppresses_duplicate_reply", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local Referral = require "DTCommon/DTCommon_TraderReferral"
        local AKClient = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
        local captured = {}
        local prevReq = AKClient.RequestDisclosure
        local prevSubmit = AKClient.SubmitReferral
        AKClient.RequestDisclosure = function(actorID, topicID, opts)
            captured[#captured + 1] = { actorID = actorID, topicID = topicID, suppressReply = opts and opts.suppressReply }
            return true
        end
        AKClient.SubmitReferral = function() return true end

        local ctx = { actorID = "n_guard_1", traderRole = "guard", provider = "DTAbstract", knowledge = {} }
        local rec = { n = "Sheree", ca = { actorID = "n_merch_1" }, m = { "n_merch_1", "n_guard_1" } }
        local res = Referral.PerformGuardToMerchantReferral(ctx, rec, "n_guard_1", {
            leaderID = "n_merch_1",
            mode = "in_person",
            relationship = { approval = 0 },
        })
        AKClient.RequestDisclosure = prevReq
        AKClient.SubmitReferral = prevSubmit

        T.truthy(res and type(res.text) == "string" and res.text ~= "", "Referral produced player-facing reply")
        T.equal(#captured, 1, "Disclosed own role exactly once")
        T.equal(captured[1].topicID, "occupation", "Disclosed occupation topic")
        T.equal(captured[1].suppressReply, true, "Referral suppresses duplicate server occupation reply")
    end)

    T.test("all_dt_convos_reachable_via_typed_input_and_autocorrect", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        DTCommon = DTCommon or {}
        DTCommon.GeneratedSemanticRegistry = require "DTCommon/ConvoEngine/Registry"
        local Pack = require "DTCommon/DTCommon_SemanticPack"
        local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
        local Parser = PsychopatzCore.ConvoEngine.NLU.Parser
        local Autocomplete = PsychopatzCore.ConvoEngine.NLU.Autocomplete

        Pack.Register()
        Autocomplete.ResetCache()

        -- Stub record & weather & haggle so Policy routes cleanly offline
        local prevGetRec = DTCommon.TraderService and DTCommon.TraderService.GetRecord
        DTCommon.TraderService = DTCommon.TraderService or {}
        DTCommon.TraderService.GetRecord = function()
            return { n = "Sheree", m = { "n_merch", "n_guard" }, ca = { actorID = "n_merch", originSettlementID = "cm_gen_jd2ri" } }
        end

        local merchantCases = {
            { "What do you got?", "STOCK_QUERY_RECEIVED" },
            { "What are you buying?", "BUYING_POLICY_RECEIVED" },
            { "How's the market looking?", "MARKET_RUMORS_RECEIVED" },
            { "Some weather we're having.", "WEATHER_RECEIVED" },
            { "Who else is with you?", "MERCHANT_REFERRAL" },
            { "Can you head my way?", "SUMMON_DISPATCHED" },
            { "Where did you come from?", "ORIGIN_RECEIVED" },
            { "Where are you heading?", "DESTINATION_RECEIVED" },
            { "What faction are you with?", "IDENTITY_FACET_RECEIVED" },
            { "What's your nickname?", "IDENTITY_FACET_RECEIVED" },
            { "What's your surname?", "IDENTITY_FACET_RECEIVED" },
            { "What do you do?", "IDENTITY_OCCUPATION_RECEIVED" },
            { "I'd rather not say.", "IDENTITY_EVASION" },
            { "Let's trade.", "TRADE_REQUESTED" },
        }
        local prevSend = _G.sendClientCommand
        local prevGetPlayer = _G.getPlayer
        _G.sendClientCommand = function() end
        _G.getPlayer = function() return {} end

        for _, row in ipairs(merchantCases) do
            local utt, expectedBranch = row[1], row[2]
            local ir = Parser.Parse(utt, { capabilities = { ["DT.trade"] = true } })
            local mode = (expectedBranch == "SUMMON_DISPATCHED") and "radio" or "in_person"
            local out = Policy.ResponseFor("t1", ir, {
                actorID = "n_merch", traderID = "t1", traderRole = "merchant",
                conversationMode = mode, relationship = { approval = 0 }, knowledge = { nameKnown = false },
            })
            T.equal(out.branch, expectedBranch,
                "Merchant input '" .. utt .. "' -> " .. tostring(out.branch)
                .. " (intent=" .. tostring(ir.intent)
                .. " topic=" .. tostring(ir.topic)
                .. " subj=" .. tostring(ir.subject)
                .. " pat=" .. tostring(ir.provenance and ir.provenance.pattern) .. ")")
        end

        -- Guard must hear trade/stock/watch/greeting/farewell WITHOUT DT.trade capability!
        local guardCases = {
            { "You selling anything?", "GUARD_REFERRAL" },
            { "How's the road looking?", "GUARD_WATCH_RECEIVED" },
            { "Hello", "GREETING_RECEIVED" },
            { "Goodbye", "FAREWELL_RECEIVED" },
            { "Some weather we're having.", "WEATHER_RECEIVED" },
        }
        for _, row in ipairs(guardCases) do
            local utt, expectedBranch = row[1], row[2]
            local ir = Parser.Parse(utt, { capabilities = {}, strictCapabilities = true })
            local out = Policy.ResponseFor("t1", ir, {
                actorID = "n_guard", traderID = "t1", traderRole = "guard",
                conversationMode = "in_person", relationship = { approval = 0 }, knowledge = { nameKnown = false },
            })
            T.equal(out.branch, expectedBranch, "Guard input '" .. utt .. "' -> " .. tostring(out.branch) .. " (expected " .. expectedBranch .. ")")
        end

        -- Autocorrect coverage: first-letter typo, transposition, long-word dist-2
        local function hasSuggestion(input, target)
            local items = Autocomplete.Suggest(input, { limit = 6 })
            for _, item in ipairs(items or {}) do
                if string.find(string.lower(tostring(item.replacement or item.label or "")), string.lower(target), 1, true) then
                    return true
                end
            end
            return false
        end
        T.equal(hasSuggestion("kuy", "buy"), true, "Autocorrect catches first-letter typo 'kuy' -> 'buy'")
        T.equal(hasSuggestion("trdae", "trade"), true, "Autocorrect catches transposition 'trdae' -> 'trade'")
        T.equal(hasSuggestion("destinatn", "destination"), true, "Autocorrect catches distance-2 long word 'destinatn' -> 'destination'")

        -- Live conflict audit across Core + DynamicTrading registered together!
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local audit = TopicRegistry.AuditConflicts({ parser = Parser, requireOnBlocked = true })
        if not audit.ok then
            local msgs = {}
            for _, iss in ipairs(audit.issues) do
                if iss.severity == "error" then
                    msgs[#msgs + 1] = iss.kind .. ":" .. iss.id .. " (" .. iss.detail .. ")"
                end
            end
            T.equal(audit.ok, true, "Core + DT TopicRegistry.AuditConflicts failed: " .. table.concat(msgs, "; "))
        end

        _G.sendClientCommand = prevSend
        _G.getPlayer = prevGetPlayer
        DTCommon.TraderService.GetRecord = prevGetRec
    end)

    T.test("role_mode_knowledge_matrix_and_leak_audit", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        DTCommon = DTCommon or {}
        DTCommon.GeneratedSemanticRegistry = require "DTCommon/ConvoEngine/Registry"
        local Pack = require "DTCommon/DTCommon_SemanticPack"
        local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local Parser = PsychopatzCore.ConvoEngine.NLU.Parser
        Pack.Register()

        local prevGetRec = DTCommon.TraderService and DTCommon.TraderService.GetRecord
        local prevSend = _G.sendClientCommand
        local prevGetPlayer = _G.getPlayer
        DTCommon.TraderService = DTCommon.TraderService or {}
        DTCommon.TraderService.GetRecord = function()
            return {
                n = "Sheree",
                m = { "n_merch", "n_guard" },
                ca = {
                    actorID = "n_merch",
                    originSettlementID = "cm_gen_jd2ri",
                    destinationSettlementID = "cm_gen_dest9",
                    currentSettlementID = "cm_gen_curr1",
                },
            }
        end
        _G.sendClientCommand = function() end
        _G.getPlayer = function() return {} end

        local forbidden = { "{", "cm_", "tr_gen_", "n_gen_", "gr_gen_", "fc_gen_", "lc_gen_" }
        local sampleInputs = {
            "What do you got?", "What are you buying?", "How's the market looking?",
            "Some weather we're having.", "How's the road looking?", "Who else is with you?",
            "Can you head my way?", "Where did you come from?", "Where are you heading?",
            "What faction are you with?", "What's your nickname?", "What's your surname?",
            "What do you do?", "I'd rather not say.", "Let's trade.",
            "Give me a discount.", "Hello", "Goodbye",
        }
        local checked = 0
        for _, role in ipairs({ "merchant", "guard" }) do
            for _, mode in ipairs({ "in_person", "radio" }) do
                for _, known in ipairs({ false, true }) do
                    local caps = (role == "merchant") and { ["DT.trade"] = true } or {}
                    for _, utt in ipairs(sampleInputs) do
                        local ir = Parser.Parse(utt, { capabilities = caps, strictCapabilities = true })
                        local out = Policy.ResponseFor("t1", ir, {
                            actorID = role == "guard" and "n_guard" or "n_merch",
                            traderID = "t1",
                            traderRole = role,
                            conversationMode = mode,
                            relationship = { approval = known and 30 or 0, familiarity = known and 40 or 0 },
                            knowledge = { nameKnown = known, knownName = known and "Sheree" or nil },
                        })
                        local label = role .. "/" .. mode .. "/known=" .. tostring(known) .. " '" .. utt .. "'"
                        -- Bare dt.trade phrases are intentionally isolated behind DT.trade
                        -- (verified by ProjectHoomans compatibility_integrations_test).
                        if role == "guard" and utt == "Let's trade." then
                            T.equal(out.branch, "TRADER_UNHANDLED", "Guard without DT.trade isolates bare trade pattern")
                        else
                            T.truthy(type(out) == "table" and out.branch ~= "TRADER_UNHANDLED",
                                "Matrix hit TRADER_UNHANDLED for " .. label)
                        end
                        local text = tostring(out.text or "")
                        for _, bad in ipairs(forbidden) do
                            T.equal(string.find(text, bad, 1, true), nil,
                                "Raw leak '" .. bad .. "' in " .. label .. " -> " .. text)
                        end
                        checked = checked + 1
                    end
                end
            end
        end
        T.truthy(checked == 144, "Executed full 144-cell Role x Mode x Knowledge matrix: " .. tostring(checked))

        -- Verify identity_evasion handles already-known name gracefully
        local evIR = Parser.Parse("I'd rather not say.", { capabilities = {} })
        local evOut = Policy.ResponseFor("t1", evIR, {
            actorID = "n_merch", traderID = "t1", traderRole = "merchant",
            conversationMode = "in_person", relationship = { approval = 0 },
            knowledge = { nameKnown = true, knownName = "Sheree" },
        })
        T.equal(evOut.branch, "IDENTITY_EVASION_ALREADY_KNOWN", "Already-known evasion branch triggers cleanly")

        _G.sendClientCommand = prevSend
        _G.getPlayer = prevGetPlayer
        DTCommon.TraderService.GetRecord = prevGetRec
    end)

    T.test("typo_and_paraphrase_fuzz_matrix", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        DTCommon = DTCommon or {}
        DTCommon.GeneratedSemanticRegistry = require "DTCommon/ConvoEngine/Registry"
        local Pack = require "DTCommon/DTCommon_SemanticPack"
        local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
        local Parser = PsychopatzCore.ConvoEngine.NLU.Parser
        local Autocomplete = PsychopatzCore.ConvoEngine.NLU.Autocomplete
        Pack.Register()
        Autocomplete.ResetCache()

        -- Deterministic typo / missing-apostrophe / paraphrase matrix
        local fuzzCases = {
            { "hows the market looking", "MARKET_RUMORS_RECEIVED" },
            { "some weathr we are having", "WEATHER_RECEIVED" },
            { "whats your nckname", "IDENTITY_FACET_RECEIVED" },
            { "whats your surnmae", "IDENTITY_FACET_RECEIVED" },
            { "wher did you come from", "ORIGIN_RECEIVED" },
            { "where are you headng", "DESTINATION_RECEIVED" },
            { "what are you buing", "BUYING_POLICY_RECEIVED" },
            { "got any goods", "STOCK_QUERY_RECEIVED" },
            { "give me a discunt", "HAGGLE_ACCEPTED" },
            { "lower the pric", "HAGGLE_COUNTER" },
            { "come ovr here", "SUMMON_DISPATCHED" },
            { "helo", "GREETING_RECEIVED" },
            { "goodby", "FAREWELL_RECEIVED" },
        }
        local prevSend = _G.sendClientCommand
        local prevGetPlayer = _G.getPlayer
        _G.sendClientCommand = function() end
        _G.getPlayer = function() return {} end

        local hits = 0
        for _, row in ipairs(fuzzCases) do
            local utt, expectedPrefix = row[1], row[2]
            local ir = Parser.Parse(utt, { capabilities = { ["DT.trade"] = true }, enableFuzzy = true })
            local mode = (expectedPrefix == "SUMMON_DISPATCHED") and "radio" or "in_person"
            local out = Policy.ResponseFor("t1", ir, {
                actorID = "n_merch", traderID = "t1", traderRole = "merchant",
                conversationMode = mode, relationship = { approval = 20 }, knowledge = { nameKnown = false },
            })
            if out and out.branch and out.branch ~= "TRADER_UNHANDLED" then
                hits = hits + 1
            end
        end
        _G.sendClientCommand = prevSend
        _G.getPlayer = prevGetPlayer

        -- Require >= 85% hit rate across the fuzz/typo matrix
        T.truthy(hits >= math.floor(#fuzzCases * 0.85),
            "Typo/paraphrase hit rate too low: " .. tostring(hits) .. "/" .. tostring(#fuzzCases))
    end)

    T.test("three_mod_conflict_audit_core_ph_dt", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "PsychopatzCore", "server" },
        })
        local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
        local Parser = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticParser"
        DTCommon = DTCommon or {}
        DTCommon.GeneratedSemanticRegistry = require "DTCommon/ConvoEngine/Registry"
        require("DTCommon/DTCommon_SemanticPack").Register()
        require("DTCommon/Conversation/Pack").Register()

        -- Load Core FoundationRegistry patterns when present
        pcall(require, "PsychopatzCore/ConvoEngine/FoundationRegistry")

        -- Load ProjectHoomans ConvoEngine Registry if sibling repo exists
        local phRoot = "/home/psychopatz/Zomboid/Workshop/ProjectHoomans/Contents/mods/ProjectHoomans"
        local probe = io.open(phRoot .. "/common/media/lua/shared/PNC/ConvoEngine/Registry.lua", "r")
        if probe then
            probe:close()
            package.path = phRoot .. "/common/media/lua/shared/?.lua;" .. package.path
            pcall(require, "PNC/ConvoEngine/Registry")
        end

        local audit = TopicRegistry.AuditConflicts({ parser = Parser, requireOnBlocked = true })
        local errMsgs = {}
        for _, iss in ipairs(audit.issues) do
            if iss.severity == "error" then
                errMsgs[#errMsgs + 1] = iss.kind .. ":" .. iss.id .. " (" .. iss.detail .. ")"
            end
        end
        T.equal(audit.ok, true,
            "3-mod conflict audit failed (" .. tostring(#errMsgs) .. " errors): " .. table.concat(errMsgs, "; "))
    end)
end)

return T.finish("conversation_radio_ui.conversation_radio_ui")
