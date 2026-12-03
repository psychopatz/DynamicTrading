-- Consolidated DynamicTrading domain test suite: conversation_radio_ui/conversation_radio_ui (7 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.conversation_radio_ui", function()
    T.test("convo_ui_projection", function()
        local suggestions = dofile(
            "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/ConvoEngine/UI/Dialogue/Trading.lua"
        )
        local packs = dofile(
            "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/ConvoEngine/Packs/Dialogue/Trading.lua"
        )

        assert(type(packs) == "table" and #packs == 1, "ConvoEngine recognition projection changed pack count")
        assert(packs[1].id == "pack.DT.trader_story", "ConvoEngine recognition lost trader pack identity")
        assert(#packs[1].concepts == 11, "ConvoEngine recognition changed concept parity")
        assert(#packs[1].speechActs == 7, "ConvoEngine recognition changed speech-act parity")
        assert(#packs[1].patterns == 19, "ConvoEngine recognition changed pattern parity")
        assert(packs[1].actionProviders[1].effectID == "DT.trade", "ConvoEngine recognition lost trade action provider")

        local expected = {
            "question.trader",
            "question.destination",
            "question.origin",
            "question.settlement",
            "question.rumors",
            "question.whereabouts",
            "question.story",
            "action.trade",
        }

        assert(type(suggestions) == "table", "Core ConvoEngine UI projection did not return a table")
        assert(#suggestions == #expected, "Core ConvoEngine UI projection changed suggestion count")
        for index, expectedID in ipairs(expected) do
            local row = suggestions[index]
            assert(row.id == expectedID, "Core ConvoEngine UI projection reordered " .. expectedID)
            assert(row.patternID and row.patternID ~= "", "ConvoEngine offer lost its semantic pattern reference")
            assert(row.intent and row.speechAct, "ConvoEngine offer lost its semantic frame")
            assert(row.labelKey and row.utteranceKey, "Core did not generate UI translation keys")
            assert(row.labelFallback and row.utteranceFallback, "ConvoEngine offer lost EN fallback text")
            assert(row.display == nil, "ConvoEngine offer must not embed multi-locale display corpus")
        end

        print("dt_convo_ui_projection_smoke: PASS")
    end)

    T.test("core_map_host_combined", function()
        -- uses shared kernel T
        T.addPackagePaths({
            { "DTAbstract", "client" },
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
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

        T.load("DTHoomans", "client", "DTHoomans/DTHoomans_Context.lua")

        local Client = DTHoomans.Client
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
        DTHoomans = {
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

        T.load("DTHoomans", "client", "DTHoomans/DTHoomans_RadioOS.lua")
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
        local Hoomans = require "provider/DTHoomans"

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
        T.equal(physical:describe().providerID, "DTHoomans",
            "DTHoomans adapter lost provider identity")
        T.equal(physical:describe().materializationMode, "physical",
            "DTHoomans adapter is not physical")
        T.equal(physical:submitFrame({ id = "choice-1" }).frame.id, "choice-1",
            "DTHoomans adapter did not delegate Core frame callback")

        local missing, missingReason = Abstract.New(nil, {}, {})
        T.equal(missing, nil, "adapter accepted missing Core execution contract")
        T.equal(missingReason, "core_execution_contract_required",
            "adapter reported the wrong missing Core contract reason")
    end)
end)

return T.finish("conversation_radio_ui.conversation_radio_ui")
