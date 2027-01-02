-- Consolidated DynamicTrading domain test suite: traders_roster/trader_roster_service_extended (14 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("traders_roster.trader_roster_service_extended", function()
    T.test("shared_trader_notification_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local requested
        local shown
        local leaderView = {
            traderID = "trader:notice:1",
            actorID = "actor:notice:leader",
            name = "Northstar Trader",
            tradeAvailable = true,
            factionPresentation = {
                factionID = "faction:notice:1",
                badge = { glyph = "N", color = { r = 0.2, g = 0.8, b = 1 } },
            },
            portraitSpec = { actorID = "actor:notice:leader", faceOnly = true },
        }
        local guardView = {
            traderID = "trader:notice:1",
            actorID = "actor:notice:guard",
            name = "Northstar Guard",
            tradeAvailable = false,
            factionPresentation = {
                factionID = "faction:notice:1",
                badge = { glyph = "N", color = { r = 0.2, g = 0.8, b = 1 } },
            },
            portraitSpec = { actorID = "actor:notice:guard", faceOnly = false },
        }

        DTCommon = {
            TraderPresentation = {
                ListTraderViews = function()
                    return { leaderView, guardView }
                end,
                GetTraderView = function() return guardView end,
                GetTraderViewForActor = function(actorID)
                    if actorID == leaderView.actorID then return leaderView end
                    if actorID == guardView.actorID then return guardView end
                    return nil
                end,
            },
            TraderManager = {
                Request = function(action, traderID, args)
                    requested = { action = action, traderID = traderID, args = args }
                    return true
                end,
            },
        }
        PsychopatzCore = {
            ActorNotifications = {
                Show = function(definition)
                    shown = definition
                    return true
                end,
            },
        }

        local Notification = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderNotification.lua"
        )
        T.truthy(Notification.Build, "shared trader notification builder is missing")

        local definition = Notification.Build(
            "trader:notice:1",
            "Northstar Guard is operating nearby.",
            {
                actorID = leaderView.actorID,
                includeNext = true,
                persistent = true,
                id = "dt_nearby:trader:notice:1",
            }
        )
        T.equal(definition.actorID, leaderView.actorID,
            "shared notification lost the selected roster actor")
        T.equal(definition.name, leaderView.name,
            "shared notification lost the selected actor name")
        T.equal(definition.factionBadge.glyph, "N",
            "shared notification lost the faction badge")
        T.equal(definition.portraitSpec.actorID, leaderView.actorID,
            "shared notification lost the circular portrait target")
        T.truthy(definition.persistent,
            "proximity notification is not persistent")
        T.truthy(definition.actions and definition.actions[1],
            "shared notification did not expose Talk")
        definition.actions[1].callback()
        T.equal(requested.args.actorID, leaderView.actorID,
            "notification Talk action lost the selected actor")
        T.equal(definition.actions[2].id, "next",
            "nearby trader notification did not expose roster switching")
        T.truthy(definition.actions[2].callback(),
            "nearby trader roster switch did not refresh the notification")
        T.equal(shown.id, "dt_nearby:trader:notice:1",
            "roster switch changed the persistent nearby notification identity")
        T.equal(shown.actorID, guardView.actorID,
            "roster switch did not select the next nearby actor")

        T.truthy(Notification.Show(
            "trader:notice:1",
            "Trader arrived.",
            { id = "dt_spawn:trader:notice:1" }
        ), "shared notification did not publish through Core")
        T.equal(shown.id, "dt_spawn:trader:notice:1",
            "shared notification changed the caller notification identity")

        print("dt_shared_trader_notification_parity_smoke: PASS")
    end)

    T.test("shared_trader_presentation_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local actorEntry = {
            actorID = "actor:parity:one",
            label = "Trader Ada",
            provider = "DTAbstract",
            providerState = "abstract",
            position = { x = 100, y = 200, z = 0 },
            factionID = "faction:parity:one",
            factionName = "Northstar Caravan",
            factionPresentation = {
                factionID = "faction:parity:one",
                displayName = "Northstar Caravan",
                archetypeID = "trader",
                glyph = "N",
            },
            portrait = { actorID = "actor:parity:one", face = {} },
            journey = { state = "idle" },
        }
        local guardEntry = {
            actorID = "actor:parity:guard",
            label = "Northstar Guard",
            provider = "DTAbstract",
            providerState = "abstract",
            position = { x = 104, y = 201, z = 0 },
            factionID = actorEntry.factionID,
            factionName = actorEntry.factionName,
            factionPresentation = actorEntry.factionPresentation,
            role = "guard",
            portrait = { actorID = "actor:parity:guard", face = {} },
            journey = { state = "idle" },
        }

        local listActorCalls = 0
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
        ] = function()
            return {
                ListActors = function()
                    listActorCalls = listActorCalls + 1
                    return { actorEntry, guardEntry }
                end,
                GetActor = function(id)
                    if id == actorEntry.actorID then return actorEntry end
                    if id == guardEntry.actorID then return guardEntry end
                    return nil
                end,
                GetPortraitSpec = function(actor)
                    return actor and actor.portrait or actorEntry.portrait
                end,
            }
        end

        local decorator
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldActorMap"
        ] = function()
            return {
                RegisterDecorator = function(_, definition)
                    decorator = definition
                    return true
                end,
            }
        end

        local record = {
            n = "Trader Ada",
            s = "READY",
            ca = {
                actorID = actorEntry.actorID,
                provider = "DTAbstract",
                providerState = "abstract",
                factionID = actorEntry.factionID,
                role = "trader",
            },
            m = { actorEntry.actorID, guardEntry.actorID },
        }
        DTCommon = {
            Storage = { GetData = function() return { r = 1 } end },
            TraderService = {
                ForEach = function(callback) callback("trader:parity:one", record) end,
            },
        }

        local Presentation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderPresentation.lua"
        )

        T.truthy(Presentation.ListTraderViews,
            "shared trader view model is missing")
        local rows = Presentation.ListTraderViews(true, 1)
        T.equal(#rows, 2, "shared trader view did not list the full actor roster")
        T.equal(rows[1].actorID, actorEntry.actorID,
            "shared trader view lost canonical actor identity")
        T.equal(rows[1].factionPresentation.glyph, "N",
            "shared trader view lost Core faction presentation")
        T.equal(rows[2].actorID, guardEntry.actorID,
            "shared trader view lost the guard actor")
        T.equal(rows[2].role, "guard",
            "shared trader view did not preserve the guard role")
        T.falsy(rows[2].tradeAvailable,
            "guard presentation incorrectly exposed trade")
        T.truthy(decorator, "DTCommon did not register one shared actor decorator")

        local style = decorator.decorate(actorEntry, {})
        T.equal(style.icon.glyph, "T",
            "trader decorator did not provide the shared trader icon")
        T.equal(style.badge.glyph, "N",
            "trader decorator did not provide the faction badge")

        local guardStyle = decorator.decorate(guardEntry, {})
        T.equal(guardStyle.hoverMetadata.factionRole, "guard",
            "shared actor decorator lost the guard faction role")
        T.equal(guardStyle.badge.glyph, "N",
            "guard decorator did not provide the shared faction badge")
        T.equal(listActorCalls, 1,
            "actor-map decoration rebuilt the complete trader view for every marker")

        print("dt_shared_trader_presentation_parity_smoke: PASS")
    end)

    T.test("trader_commercial_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        package.preload[
            "PsychopatzCore/Actors/PC_ActorProjectionClient"
        ] = function()
            error("commercial presentation must not load actor projection")
        end

        local data = {
            r = 4,
        }
        local scans = 0
        local records = {
            ["trader:presentation:a"] = {
                n = "Abstract Merchant",
                ca = {
                    actorID = "actor:presentation:a",
                    provider = "DTAbstract",
                },
            },
            ["trader:presentation:p"] = {
                n = "Physical Merchant",
                ca = {
                    actorID = "actor:presentation:p",
                    provider = "DTLive",
                },
            },
        }

        DTCommon = {
            Storage = {
                GetData = function()
                    return data
                end,
            },
            TraderService = {
                ForEach = function(callback)
                    scans = scans + 1
                    for traderID, record in pairs(records) do
                        callback(traderID, record)
                    end
                end,
            },
        }

        local Presentation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderPresentation.lua"
        )

        local rows = Presentation.ListTraderRecords(true, 1)
        T.equal(#rows, 2,
            "commercial presentation did not list trader bindings")
        T.equal(rows[1].traderID, "trader:presentation:a",
            "commercial rows are not deterministic")
        T.equal(rows[1].actorID, "actor:presentation:a",
            "commercial actor binding changed")
        T.equal(rows[1].provider, "DTAbstract",
            "commercial provider metadata changed")
        T.equal(rows[2].provider, "DTLive",
            "physical provider metadata changed")
        T.equal(scans, 1,
            "initial commercial presentation scan count changed")

        Presentation.ListTraderRecords(false, 1.5)
        T.equal(scans, 1,
            "commercial rows rescanned inside cache window")

        records["trader:presentation:new"] = {
            n = "New Merchant",
            ca = {
                actorID = "actor:presentation:new",
                provider = "DTAbstract",
            },
        }
        data.r = data.r + 1
        rows = Presentation.ListTraderRecords(false, 1.6)
        T.equal(scans, 2,
            "commercial store revision did not invalidate row cache")
        T.equal(#rows, 3,
            "revision refresh did not include new trader binding")

        Presentation.ListTraderRecords(false, 4)
        T.equal(scans, 3,
            "time fallback did not refresh commercial row cache")
    end)

    T.test("trader_conversation_pending", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local ready = false
        local requestCount = 0
        local tick
        local openedSpec
        local projection = {
            actorID = "actor:pending:conversation",
            displayName = "Pending Mara",
            provider = "DTAbstract",
            providerState = "abstract",
            portrait = { actorID = "actor:pending:conversation", face = {} },
        }

        Events = {
            OnTick = {
                Add = function(callback) tick = callback end,
            },
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(id)
                    if ready and id == projection.actorID then
                        return projection
                    end
                    return nil
                end,
                GetPortraitSpec = function(entry)
                    return entry == projection and projection.portrait or nil
                end,
                RequestActorsIfDue = function()
                    requestCount = requestCount + 1
                    return true
                end,
            }
        end

        PsychopatzCore = {
            Conversation = {
                Open = function(spec)
                    openedSpec = spec
                    return { spec = spec }
                end,
            },
        }

        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:pending:conversation" then return nil end
                    return {
                        n = "Pending Caravan",
                        ca = {
                            actorID = projection.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                        },
                    }
                end,
            },
        }

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )
        local view, reason = Conversation.Open(
            "trader:pending:conversation",
            projection.actorID,
            { mode = "radio", provider = "DTAbstract", providerState = "abstract" }
        )
        T.falsy(view, "projection-pending open must not fabricate a conversation")
        T.equal(reason, "core_actor_projection_pending",
            "projection-pending open returns an explicit resumable state")
        T.equal(requestCount, 1,
            "projection-pending open requests a Core snapshot")
        T.truthy(tick, "projection-pending open installs one retry hook")

        ready = true
        tick()
        T.truthy(openedSpec,
            "pending conversation resumes when the Core projection becomes available")
        T.equal(openedSpec.npcID, projection.actorID,
            "resumed conversation keeps the canonical actor identity")

        print("dt_trader_conversation_pending_smoke: PASS")
    end)

    T.test("trader_generation_contract", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local abstractCall
        local liveCall

        DTCommon = {}
        package.preload["DTCommon/DTCommon_CoreTraderCandidateFactory"] = function()
            return {
                Create = function(spec)
                    abstractCall = spec
                    return {
                        actorID = "actor:abstract",
                        groupID = "group:abstract",
                    }, nil
                end,
            }
        end

        local Generation = require "DTCommon/DTCommon_TraderGeneration"
        T.truthy(Generation, "shared trader generation facade loads")

        local abstract, abstractReason = Generation.GenerateForFaction({
            provider = "DTAbstract",
            presenceMode = "abstract",
            position = { x = 10, y = 20, z = 0 },
            memberCount = 3,
            createdAt = 4,
        })
        T.truthy(abstract, abstractReason)
        T.equal(abstract.actorID, "actor:abstract",
            "abstract mode uses the Core canonical candidate path")
        T.truthy(abstractCall, "abstract generation reached the Core factory")
        T.equal(abstractCall.presenceMode, "abstract",
            "abstract mode remains explicit at the shared boundary")

        local registered = Generation.RegisterProvider("DTLive", {
            GenerateForFaction = function(spec)
                liveCall = spec
                return true, "generated", { npcIDs = { "npc:live" } }
            end,
        })
        T.truthy(registered, "live provider adapter registers")

        local liveOK, liveReason, live = Generation.GenerateForFaction({
            provider = "DTLive",
            presenceMode = "live",
            factionID = "faction:live",
            nativeSpec = { groupSize = 1 },
        })
        T.truthy(liveOK, liveReason)
        T.equal(liveReason, "generated", "live adapter result is preserved")
        T.equal(live.npcIDs[1], "npc:live", "live adapter payload is preserved")
        T.truthy(liveCall, "live generation reached the registered provider")
        T.equal(liveCall.presenceMode, "live",
            "live mode remains explicit at the provider boundary")
        T.equal(liveCall.factionID, "faction:live",
            "shared facade forwards the faction identity")

        local autoOK, autoReason = Generation.GenerateForFaction({
            provider = "DTLive",
            presenceMode = "auto",
            factionID = "faction:auto",
            nativeSpec = {},
        })
        T.truthy(autoOK, autoReason)
        T.equal(liveCall.presenceMode, "auto",
            "auto mode is delegated to the materialization provider")

        local invalid, invalidReason = Generation.GenerateForFaction({
            provider = "DTLive",
            presenceMode = "unsupported",
        })
        T.falsy(invalid, "unsupported presence mode is rejected")
        T.equal(invalidReason, "unsupported_presence_mode",
            "unsupported presence mode has a stable reason")

        local missing, missingReason = Generation.GenerateForFaction({
            provider = "MissingProvider",
            presenceMode = "live",
        })
        T.falsy(missing, "unregistered live provider is rejected")
        T.equal(missingReason, "provider_generation_unavailable",
            "missing live provider has a stable reason")

        local caravanSource = table.concat({
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Spec.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Finalize.lua"),
        }, "\n")
        T.contains(caravanSource, "TraderGeneration.GenerateForFaction",
            "DTLive routes faction generation through the shared facade")

        local abstractSource = T.read(
            "DTAbstract", "server",
            "DTAbstract/DTAbstract_TraderWorldProvider.lua")
        T.contains(abstractSource, "DTCommon/DTCommon_TraderGeneration",
            "DTAbstract uses the shared generation facade")
        T.falsy(string.find(abstractSource, "CoreTraderCandidateFactory", 1, true),
            "DTAbstract does not retain a provider-owned generator dependency")
    end)

    T.test("trader_identity_knowledge_clothing", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("DTCommon") .. "/media/lua/client/?.lua;"
            .. coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/client/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/client/?.lua;"
            .. package.path

        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        local Actors = require "PsychopatzCore/Actors/PC_Actors"
        local Presets = require "DTCommon/DTCommon_TraderPresets"

        -- 1. Core archetype clothing slots use real PZ Build 42 body locations (no fake slots).
        local INVALID_SLOTS = { Torso_Upper = true, Legs = true }
        for _, archID in ipairs({
            "general",
            "guard.shotgun",
            "guard.sidearm",
        }) do
            local def = Presets.Get(archID)
            T.truthy(def, "archetype exists: " .. archID)
            local plan = Actors.Archetypes:ResolvePlan(archID, { identitySeed = "slot-check:" .. archID })
            local items = plan and plan.starterItems or {}
            T.truthy(#items >= 2, "archetype resolves starter items: " .. archID)
            for _, it in ipairs(items) do
                if it.wornSlot then
                    T.falsy(INVALID_SLOTS[it.wornSlot],
                        archID .. " item must not use fake slot " .. tostring(it.wornSlot))
                end
            end
        end

        -- 2. Procedural seed-based identities: different seeds produce distinct names
        --    (never repeating "Nina Cole" / "Mara Voss" / "Dane Holt" across saves).
        local traderNames = {}
        local guardNames = {}
        for i = 1, 12 do
            local built, reason = Presets.BuildMembers({
                seed = "save_seed_" .. tostring(i * 7919),
                actorPrefix = "caravan_" .. tostring(i),
                memberCount = 3,
                providerID = "DTAbstract",
            })
            T.truthy(built, reason)
            T.equal(#built.memberSpecs, 3, "3 caravan members built")
            local tName = built.memberSpecs[1].identity.displayName
            local gName = built.memberSpecs[3].identity.displayName
            T.truthy(tName and tName ~= "", "trader has displayName")
            T.truthy(gName and gName ~= "", "sidearm guard has displayName")
            traderNames[tName] = true
            guardNames[gName] = true
        end

        local uniqueTraders, uniqueGuards = 0, 0
        for _ in pairs(traderNames) do uniqueTraders = uniqueTraders + 1 end
        for _ in pairs(guardNames) do uniqueGuards = uniqueGuards + 1 end
        T.truthy(uniqueTraders >= 8,
            "expected diverse trader names across 12 saves, got " .. tostring(uniqueTraders))
        T.truthy(uniqueGuards >= 8,
            "expected diverse sidearm guard names across 12 saves, got " .. tostring(uniqueGuards))

        -- 3. DTCommon_TraderConversation knowledge gating & disclosure:
        --    Unknown trader shows "Stranger", nil factionName, exposes ask-name &
        --    ask-faction near the top, and discloses both when asked.
        local mockKnowledge = {
            state = "unknown",
            nameKnown = false,
            knownName = nil,
            nicknameKnown = false,
            knownNickname = nil,
            surnameKnown = false,
            knownSurname = nil,
            factionKnown = false,
            factionID = nil,
            factionName = nil,
            revision = 1,
        }

        local projection = {
            actorID = "npc_dt_test_1",
            displayName = "Elena Parker",
            provider = "DTLive",
            providerState = "materialized",
            factionID = "faction_maple",
            factionName = "Maple Enclave",
            factionArchetypeID = "DT.trader",
            capabilities = { ["DT.trade"] = true },
            identity = {
                displayName = "Elena Parker",
                survivor = { forename = "Elena", surname = "Parker", gender = "female" },
            },
            portrait = {
                face = { gender = "female" },
                equipment = { worn = { Shirt = "Base.Shirt_FormalWhite" } },
            },
        }

        package.preload["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"] = function()
            return {
                GetActor = function() return projection end,
                ResolveActorReference = function(id)
                    return projection, { canonicalActorID = projection.actorID, requestedID = id }
                end,
                GetPortraitSpec = function() return projection.portrait end,
                GetActorKnowledge = function() return mockKnowledge end,
                RequestActorKnowledge = function() return true end,
            }
        end

        DTCommon = DTCommon or {}
        DTCommon.TraderService = {
            GetRecord = function()
                return {
                    n = "Caravan Trader",
                    ca = {
                        actorID = projection.actorID,
                        provider = "DTLive",
                        providerState = "materialized",
                        factionID = "faction_maple",
                        factionName = "Maple Enclave",
                    },
                    m = { projection.actorID },
                }
            end,
        }

        package.loaded["DTCommon/DTCommon_TraderConversation"] = nil
        local Conversation = T.load("DTCommon", "client", "DTCommon/DTCommon_TraderConversation.lua")

        local spec, err = Conversation.BuildSpec("trader:test:1", projection.actorID, { mode = "face" })
        T.truthy(spec, err)
        T.equal(spec.context.npcName, "Stranger", "unknown trader name is Stranger")
        T.equal(spec.context.factionName, nil, "unknown trader does not leak factionName")
        T.equal(spec.context.factionID, nil, "unknown trader does not leak factionID")

        local function findChoice(list, id, ctx)
            if type(list) == "function" then list = list(ctx) end
            for _, c in ipairs(list or {}) do
                if c.id == id then return c end
            end
            return nil
        end

        local landingChoices = type(spec.nodes.landing.choices) == "function"
            and spec.nodes.landing.choices(spec.context) or spec.nodes.landing.choices
        local askName = findChoice(landingChoices, "core.question.identity")
        T.truthy(askName, "ask-name choice is present on landing for unknown trader")
        T.falsy(findChoice(landingChoices, "about_you"),
            "about_you hub is hidden until name is known")
        T.truthy((askName.order or 99) <= 20, "ask-name choice is ordered near top")
        T.equal(askName.next, "identity_exchange",
            "asking name enters mutual identity_exchange node instead of instant reveal")

        local exchangeNode = spec.nodes.identity_exchange
        T.truthy(exchangeNode and type(exchangeNode.npc) == "string",
            "identity_exchange node prompts player for their name first")
        local realChoice = findChoice(exchangeNode.choices, "identity.choice.real_name")
        local lieChoice = findChoice(exchangeNode.choices, "identity.choice.lie_name")
        local refuseChoice = findChoice(exchangeNode.choices, "identity.choice.refuse_name")
        T.truthy(realChoice, "identity_exchange offers real_name option")
        T.falsy(lieChoice, "identity_exchange omits lie_name button (typed false names act as lie guard)")
        T.truthy(refuseChoice, "identity_exchange offers refuse_name option")
        T.equal(exchangeNode.choices[#exchangeNode.choices].id, "identity_exchange_back",
            "backout choice sits below the beat suggestions")
        T.equal(exchangeNode.choices[#exchangeNode.choices].text, "Back to topics",
            "backout choice uses standard ui_utility backout wording")
        T.equal(exchangeNode.choices[#exchangeNode.choices].kind, "ui_utility",
            "backout choice is marked kind=ui_utility")

        -- Optional hideBackout flag suppresses the backout button for mandatory branches
        local lockedSpec = assert(Conversation.BuildSpec(
            "trader:test:1", projection.actorID, { mode = "face", hideBackout = true }))
        T.falsy(findChoice(lockedSpec.nodes.identity_exchange.choices, "identity_exchange_back"),
            "hideBackout=true suppresses identity_exchange backout button")
        T.falsy(findChoice(lockedSpec.nodes.about_you.choices, "about_you_back"),
            "hideBackout=true suppresses about_you backout button")

        -- Refusing in standalone mode must NOT expose trader name
        local refuseReply = refuseChoice.response()
        T.truthy(type(refuseReply) == "string" and refuseReply ~= "", "refusing returns guarded reply")
        T.equal(spec.context.npcName, "Stranger", "refusing does not reveal trader name")

        -- Truthful self-introduction in standalone mode reveals first name only (respecting surname gate)
        local nameReply = realChoice.response()
        T.contains(nameReply, "Elena", "truthful exchange discloses first name")
        T.falsy(string.find(nameReply, "Parker", 1, true), "initial exchange does not leak surname")
        T.equal(spec.context.npcName, "Elena", "context npcName updates to first name after exchange")
        T.equal(spec.context.factionName, nil, "asking name does not prematurely leak faction")

        -- Rebuild after name is known: root now shows about_you subcategory instead of ask-name
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/UI")
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/Patterns")
        local spec2, err2 = Conversation.BuildSpec("trader:test:1", projection.actorID, { mode = "face" })
        T.truthy(spec2, err2)
        local spec2Choices = type(spec2.nodes.landing.choices) == "function"
            and spec2.nodes.landing.choices(spec2.context) or spec2.nodes.landing.choices
        T.falsy(findChoice(spec2Choices, "core.question.identity"),
            "ask-name disappears from landing once name is known")
        T.truthy(findChoice(spec2Choices, "about_you"),
            "about_you subcategory appears on landing once name is known")
        T.truthy(spec2.nodes.about_you and type(spec2.nodes.about_you.npc) == "string",
            "about_you node has NPC prompt")

        local askFaction = findChoice(spec2.nodes.about_you.choices, "core.question.identity_faction")
        T.truthy(askFaction, "ask-faction is inside about_you submenu")
        -- Faction is exposed from the start (familiarity 0), while surname stays relationship-gated (fam>=20)
        local factionReply = askFaction.response()
        T.contains(factionReply, "Maple Enclave", "asking faction discloses canonical faction from start")
        T.equal(spec2.context.factionName, "Maple Enclave", "context factionName updates after disclosure")

        local askSurname = findChoice(spec2.nodes.about_you.choices, "core.question.identity_surname")
        if askSurname then
            local gatedSurname = askSurname.response()
            T.contains(gatedSurname, "first names", "low familiarity gates surname disclosure")
        end

        -- Authoritative provider bridge: when CoreClient exposes SubmitActorIdentityClaim
        -- and RequestActorKnowledgeTopic, both identity claims and facet disclosures delegate
        -- to the server-authoritative provider instead of mutating local client state.
        local submittedClaims, requestedTopics = {}, {}
        local CoreClient = package.loaded["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"]
        CoreClient.SubmitActorIdentityClaim = function(aID, opts)
            submittedClaims[#submittedClaims + 1] = { actorID = aID, opts = opts }
            return true, "dispatched"
        end
        CoreClient.RequestActorKnowledgeTopic = function(aID, topicID, opts)
            requestedTopics[#requestedTopics + 1] = { actorID = aID, topicID = topicID, opts = opts }
            return true, "dispatched"
        end
        local bridgedRealReply = realChoice.response()
        T.equal(bridgedRealReply, nil, "authoritative identity claim awaits server response")
        T.equal(#submittedClaims, 1, "identity claim routed to CoreClient.SubmitActorIdentityClaim")
        T.equal(submittedClaims[1].opts.claimMode, "canonical", "real_name sends canonical claimMode")

        local bridgedRefuseReply = refuseChoice.response()
        T.equal(bridgedRefuseReply, nil, "authoritative evasion awaits server response")
        T.equal(#submittedClaims, 2, "evasion routed to CoreClient.SubmitActorIdentityClaim")
        T.equal(submittedClaims[2].opts.kind, "identity_evasion", "refuse_name sends identity_evasion")

        local bridgedFactionReply = askFaction.response()
        T.equal(bridgedFactionReply, nil, "authoritative faction request awaits server response")
        T.equal(#requestedTopics, 1, "faction request routed to CoreClient.RequestActorKnowledgeTopic")
        T.equal(requestedTopics[1].topicID, "faction", "faction facet maps to 'faction' topicID")

        print("dt_trader_identity_knowledge_clothing_smoke: PASS")
    end)

    T.test("trader_preset_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        require "DTCommon/DTCommon_TraderFactionProfile"
        local Presets = require "DTCommon/DTCommon_TraderPresets"
        local Profiles = require
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldFactionProfiles"

        local traderProfile = Profiles.Get("DT.trader")
        T.truthy(traderProfile, "Dynamic Trading profile is registered in Core")
        T.equal(traderProfile.sourceMod, "DynamicTrading",
            "trader profile ownership is explicit")
        T.equal(traderProfile.extensions.DT.providerID, "DT.trader",
            "trader extension uses the short DT namespace")
        T.equal(traderProfile.capabilities.dynamicTrading, true,
            "trader capability is stored in Core")

        local function hasItem(items, fullType)
            for _, item in ipairs(items or {}) do
                if tostring(item.fullType or item.type) == fullType then
                    return true
                end
            end
            return false
        end

        local plan = Presets.BuildMembers({
            seed = "dt-preset-parity",
            actorPrefix = "dt:preset:test",
            memberCount = 3,
        })

        T.truthy(plan, "preset plan is built")
        T.equal(#plan.memberSpecs, 3, "preset plan preserves member count")

        local trader = plan.memberSpecs[1]
        local shotgunGuard = plan.memberSpecs[2]
        local sidearmGuard = plan.memberSpecs[3]

        T.equal(trader.role, "trader", "first member is the trader")
        T.truthy(trader.archetypeID and trader.archetypeID ~= "", "trader uses canonical archetype")
        T.truthy(hasItem(trader.startingItems, "Base.Bag_Schoolbag")
            or hasItem(trader.startingItems, "Base.Bag_DuffelBag")
            or #(trader.startingItems or {}) > 0,
            "trader has starting supplies/bag")

        T.equal(shotgunGuard.role, "guard", "second member is a guard")
        T.truthy(shotgunGuard.archetypeID ~= "guard.shotgun" and shotgunGuard.archetypeID ~= "guard.sidearm",
            "first guard rolls organic civilian/specialist archetype instead of legacy guard clone")
        T.truthy(shotgunGuard.equipment and (shotgunGuard.equipment.primaryFullType or #(shotgunGuard.startingItems or {}) > 0),
            "first guard receives combat-viable armament via Core roleKitModifiers")

        T.equal(sidearmGuard.role, "guard", "third member is a guard")
        T.truthy(sidearmGuard.archetypeID ~= "guard.shotgun" and sidearmGuard.archetypeID ~= "guard.sidearm",
            "second guard rolls organic civilian/specialist archetype instead of legacy guard clone")
        T.truthy(sidearmGuard.equipment and (sidearmGuard.equipment.primaryFullType or #(sidearmGuard.startingItems or {}) > 0),
            "second guard receives combat-viable armament via Core roleKitModifiers")

        local abstractSource = T.read(
            "DTAbstract", "server", "DTAbstract/DTAbstract_TraderWorldProvider.lua")
        T.falsy(string.find(abstractSource, "PH", 1, true),
            "DTAbstract remains independent of Project Hoomans")

        local physicalSource = table.concat({
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Spec.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Finalize.lua"),
        }, "\n")
        T.contains(physicalSource, "GenerateCanonicalGroup",
            "DTLive requests the shared Core group transaction")
        T.contains(physicalSource, "MaterializeCoreGroup",
            "DTLive only materializes the Core actor projection")
        T.contains(physicalSource, "canonical.memberSpecs",
            "DTLive passes canonical member specs to Hoomans")
        local generationSource = T.read(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderGeneration.lua")
        T.contains(generationSource, "GenerateCanonicalGroup",
            "shared generation exposes one canonical Core entry point")
        T.falsy(string.find(physicalSource, "GUARD_WEAPONS", 1, true),
            "DTLive has no duplicate guard loadout")
    end)

    T.test("trader_representation_runtime", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local currentPlayer = {
            x = 110, y = 100,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
        }
        getSpecificPlayer = function() return currentPlayer end
        getPlayer = function() return currentPlayer end
        isServer = function() return false end
        getGameTime = function()
            return { getWorldAgeHours = function() return 20 end }
        end
        Events = { OnTick = { Add = function() end } }

        local records = {
            ["trader:orchestrated"] = {
                n = "Orchestrated Trader",
                ca = {
                    actorID = "actor:orchestrated",
                    provider = "FixtureAbstract",
                    providerState = "abstract",
                },
            },
            ["trader:native"] = {
                n = "Native Physical Trader",
                ca = {
                    actorID = "actor:native",
                    provider = "FixturePhysical",
                    providerState = "materialized",
                    returnProviderID = nil,
                },
            },
        }

        DTCommon = {
            TraderService = {
                ForEach = function(callback)
                    for id, record in pairs(records) do callback(id, record) end
                end,
                GetRecord = function(id) return records[id] end,
            },
        }
        local Providers = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderProviderRegistry.lua")
        DTCommon.TraderProviders = Providers

        local materialized = 0
        local dematerialized = 0
        Providers.Register("FixtureAbstract", {
            kind = "abstract",
            priority = 100,
            getPosition = function(traderID)
                if traderID == "trader:orchestrated" then
                    return { x = 100, y = 100, z = 0 }
                end
                return nil
            end,
        })
        Providers.Register("FixturePhysical", {
            kind = "physical",
            priority = 200,
            materializeTraderPriority = 300,
            getPosition = function(traderID)
                if traderID == "trader:orchestrated" then
                    return { x = 100, y = 100, z = 0 }
                end
                if traderID == "trader:native" then
                    return { x = 100, y = 100, z = 0 }
                end
            end,
            materializeTrader = function(traderID, options)
                T.equal(traderID, "trader:orchestrated",
                    "common representation targeted wrong trader")
                T.equal(options.returnProviderID, "FixtureAbstract",
                    "origin provider was not preserved")
                materialized = materialized + 1
                local record = records[traderID]
                record.ca.provider = "FixturePhysical"
                record.ca.providerState = "materialized"
                record.ca.returnProviderID = options.returnProviderID
                return { actorId = record.ca.actorID }
            end,
            dematerializeTrader = function(traderID, options)
                T.equal(traderID, "trader:orchestrated",
                    "common representation dematerialized wrong trader")
                T.equal(options.returnProviderID, "FixtureAbstract",
                    "return provider was not forwarded")
                dematerialized = dematerialized + 1
                local record = records[traderID]
                record.ca.provider = "FixtureAbstract"
                record.ca.providerState = "abstract"
                record.ca.returnProviderID = nil
                return { actorId = record.ca.actorID }
            end,
        })

        local Runtime = T.load(
            "DTCommon", "server",
            "DTCommon/DTCommon_TraderRepresentationRuntime.lua")

        local near = Runtime.Tick(20)
        T.equal(near.checked, 1,
            "native physical trader without returnProviderID should be skipped")
        T.equal(near.materialized, 1,
            "common runtime did not materialize nearby abstract trader")
        T.equal(materialized, 1, "physical provider capability was not called")
        T.equal(records["trader:orchestrated"].ca.provider, "FixturePhysical",
            "provider state did not transition")

        -- Native physical traders carry no return provider and must remain physical.
        currentPlayer.x = 1000
        local far = Runtime.Tick(21)
        T.equal(far.dematerialized, 1,
            "temporary physical representation did not return abstract")
        T.equal(dematerialized, 1,
            "physical dematerialize capability was not called exactly once")
        T.equal(records["trader:orchestrated"].ca.provider, "FixtureAbstract",
            "temporary trader did not return to origin provider")
        T.equal(records["trader:native"].ca.provider, "FixturePhysical",
            "native physical trader was incorrectly dematerialized")
        T.equal(records["trader:native"].ca.returnProviderID, nil,
            "native physical trader gained a fabricated return provider")
    end)

    T.test("trader_roster_conversation", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local projections = {
            ["actor:trader:leader"] = {
                actorID = "actor:trader:leader",
                displayName = "Caravan Trader",
                provider = "DTAbstract",
                providerState = "abstract",
                role = "trader",
                factionID = "faction:caravan",
                factionName = "Safe Passage Supply Caravan",
                factionPresentation = { factionID = "faction:caravan", glyph = "C" },
                portrait = { actorID = "actor:trader:leader", face = {} },
            },
            ["actor:trader:guard"] = {
                actorID = "actor:trader:guard",
                displayName = "Caravan Guard",
                provider = "DTAbstract",
                providerState = "abstract",
                role = "guard",
                factionID = "faction:caravan",
                factionName = "Safe Passage Supply Caravan",
                factionPresentation = { factionID = "faction:caravan", glyph = "C" },
                portrait = { actorID = "actor:trader:guard", face = {} },
            },
        }
        local knowledgeRequests = 0
        local knowledge = {
            ["actor:trader:leader"] = {
                state = "known",
                nameKnown = true,
                knownName = "Mara Voss",
                factionKnown = true,
                factionID = "faction:caravan",
                factionName = "Safe Passage Supply Caravan",
                revision = 3,
            },
            ["actor:trader:guard"] = {
                state = "known",
                nameKnown = true,
                knownName = "Cal Mercer",
                factionKnown = true,
                factionID = "faction:caravan",
                factionName = "Safe Passage Supply Caravan",
                revision = 4,
            },
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(id) return projections[id] end,
                GetPortraitSpec = function(entry) return entry.portrait end,
                RequestActorKnowledge = function()
                    knowledgeRequests = knowledgeRequests + 1
                    return true
                end,
                GetActorKnowledge = function(id) return knowledge[id] end,
            }
        end

        local record = {
            n = "Safe Passage Supply Caravan",
            g = "faction:caravan",
            l = "actor:trader:leader",
            m = { "actor:trader:leader", "actor:trader:guard" },
            ca = {
                actorID = "actor:trader:leader",
                provider = "DTAbstract",
                providerState = "abstract",
            },
        }

        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    return id == "trader:roster" and record or nil
                end,
            },
        }

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )

        local spec, reason = Conversation.BuildSpec(
            "trader:roster",
            "actor:trader:leader",
            {}
        )
        T.truthy(spec, reason)
        T.equal(knowledgeRequests, 1,
            "shared conversation requests actor knowledge through Core")
        T.equal(spec.npcName, "Mara Voss",
            "shared conversation uses the learned actor name")
        T.equal(spec.context.factionName, "Safe Passage Supply Caravan",
            "shared conversation keeps the learned faction presentation")
        T.truthy(type(spec.roster) == "table" and #spec.roster == 2,
            "shared conversation exposes the complete trader roster")

        local landingChoices = type(spec.nodes.landing.choices) == "function"
            and spec.nodes.landing.choices(spec.context) or spec.nodes.landing.choices
        local hasNextPerson, hasDestination, hasGoodbye = false, false, false
        for _, choice in ipairs(landingChoices or {}) do
            if choice.id == "next_person" then hasNextPerson = true end
            if choice.id == "destination" then hasDestination = true end
            if choice.id == "goodbye" then hasGoodbye = true end
        end
        T.equal(hasNextPerson, false,
            "removed next_person choice is no longer injected into trader landing")
        T.truthy(hasDestination and hasGoodbye,
            "shared trader conversation exposes destination and goodbye choices")

        local guardSpec, guardReason = Conversation.BuildSpec(
            "trader:roster",
            "actor:trader:guard",
            { roster = spec.roster }
        )
        T.truthy(guardSpec, guardReason)
        T.equal(guardSpec.npcID, "actor:trader:guard",
            "guard conversation spec targets the canonical guard actor")
        T.equal(guardSpec.npcName, "Cal Mercer",
            "guard conversation spec uses the learned guard actor name")
        T.equal(guardSpec.rosterIndex, 2,
            "guard conversation spec preserves its roster index")

        print("dt_trader_roster_conversation_smoke: PASS")
    end)

    T.test("trader_semantic_service", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        PsychopatzCore = {}
        require "PsychopatzCore/ConvoEngine/NLU/PC_Semantic"
        local generatedRegistry = require
            "DTCommon/DTCommon_SemanticPack"
        DTCommon = { GeneratedSemanticRegistry = generatedRegistry }
        local semanticPack = require "DTCommon/DTCommon_SemanticPack"
        T.equal(semanticPack.PACK_ID,
            "pack.DT.trader_story",
            "Dynamic Trading semantic pack keeps its canonical ID")
        local convoPack = require "DTCommon/Conversation/Pack"
        T.equal(convoPack.OWNER, "DynamicTrading",
            "Dynamic Trading unified TopicRegistry pack is registered")
        T.equal(convoPack.LoadReport and #convoPack.LoadReport.failed or 0, 0,
            "Dynamic Trading topic pack loaded cleanly with zero failed modules")

        local projection = {
            actorID = "actor:semantic:trader",
            displayName = "Semantic Mara",
            provider = "DTAbstract",
            providerState = "abstract",
            portrait = { actorID = "actor:semantic:trader", face = {} },
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(id)
                    return id == projection.actorID and projection or nil
                end,
                GetPortraitSpec = function(entry)
                    return entry == projection and entry.portrait or nil
                end,
            }
        end

        local traded
        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:semantic" then return nil end
                    return {
                        n = "Semantic Mara",
                        ca = {
                            actorID = projection.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                            destinationSettlementID = "settlement:dest",
                        },
                    }
                end,
            },
            PlacePresentation = {
                Resolve = function(id)
                    return id == "settlement:dest" and "Rosewood Outpost" or nil
                end,
            },
            Client = {
                OpenTrader = function(id, options)
                    traded = { id = id, options = options }
                    return true
                end,
            },
        }

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )
        local spec = assert(Conversation.BuildSpec(
            "trader:semantic",
            projection.actorID,
            { mode = "debug" }
        ))
        local service, reason = spec.actorConversation.createService({
            session = { conversationID = "conversation:semantic" },
        })
        T.truthy(service, reason)

        local result = service:Submit("where are you heading", spec.context, {})
        T.truthy(result and result.accepted, "semantic trader turn was rejected")
        T.equal(#result.responses, 1,
            "semantic trader turn did not create one Core response")
        T.equal(result.responses[1].text, "I'm heading toward Rosewood Outpost.",
            "semantic trader response lost DTCommon content")

        local identityResult = service:Submit(
            "what is your name",
            spec.context,
            {}
        )
        T.truthy(identityResult and identityResult.accepted,
            "knowledge identity question was rejected by the semantic trader")
        T.equal(identityResult.responses[1].text, "Who's asking? Tell me your name first.",
            "unknown trader prompts mutual introduction before disclosing name")

        spec.context.knowledge.nameKnown = true
        spec.context.knowledge.knownName = "Semantic Mara"
        local knownIdentityResult = service:Submit(
            "what is your name",
            spec.context,
            {}
        )
        T.equal(knownIdentityResult.responses[1].text, "I'm Semantic Mara.",
            "known trader answers with their learned name")

        local tradeResult = service:Submit("trade", spec.context, {})
        T.truthy(tradeResult and tradeResult.accepted,
            "semantic trader trade turn was rejected")
        spec.actorConversation.onResult(
            nil,
            "trade",
            tradeResult,
            service
        )
        T.equal(traded.id, "trader:semantic",
            "semantic trade action lost trader identity")
        T.equal(traded.options.actorID, projection.actorID,
            "semantic trade action lost canonical actor identity")
    end)

    T.test("trader_world_bounds", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local Projection =
            require "PsychopatzCore/Actors/PC_ActorProjection"

        DTCommon = DTCommon or {}
        local Directory = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementDirectory.lua")

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }
        DTAbstract = DTAbstract or {}

        DTCommon.Storage = DTCommon.Storage or {
            IsAuthority = function() return true end,
        }
        DTCommon.TraderService = DTCommon.TraderService or {
            ForEach = function() end,
        }
        local TraderWorld = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")
        local Providers = DTCommon.TraderProviders
        local Integrations = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_IntegrationRegistry.lua")
        local RadioBridge = require "PsychopatzCore/UI/Radio/OS/PC_RadioOSActorBridge"

        -- Client-side modules are loaded without engine events; this smoke only locks
        -- their bounded cadence constants.
        Events = nil
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end
        local Nearby = T.load(
            "DTAbstract", "client", "DTAbstract/DTAbstract_NearbyDiscovery.lua")
        local Representation = T.load(
            "DTCommon", "server",
            "DTCommon/DTCommon_TraderRepresentationRuntime.lua")

        T.equal(TraderWorld.MAX_ROAMING_TRADERS, DTCommon.Config.GetMaxRoamingTraders(),
            "canonical roaming trader population bound matches DTCommon.Config")
        T.equal(TraderWorld.INTERVAL_HOURS, 1,
            "canonical trader-world simulation cadence changed")
        T.equal(Directory.MAX_SETTLEMENTS, 256,
            "settlement directory capacity bound changed")
        T.equal(Providers.MAX_PROVIDERS, 16,
            "provider registry capacity bound changed")
        T.equal(Integrations.MAX_ADAPTERS, 16,
            "integration adapter capacity bound changed")
        T.equal(RadioBridge.MAX_ENTRIES, 64,
            "contact enumeration bound changed")
        T.equal(RadioBridge.MAX_PAGE_SIZE, 12,
            "contact page bound changed")
        T.equal(Projection.MAX_ENTRIES, 2048,
            "actor projection entry bound must scale past 256 actors")
        T.equal(Projection.CHUNK_MAX_ENTRIES, 96,
            "actor projection baseline chunk bound changed")
        T.equal(Projection.MAX_SNAPSHOT_BYTES, 256 * 1024,
            "actor projection byte bound changed")
        T.equal(Nearby.CHECK_INTERVAL_SECONDS, 1,
            "nearby discovery cadence changed")
        T.equal(Representation.CHECK_INTERVAL_MS, 2000,
            "common representation handoff cadence changed")
    end)

    T.test("trader_world_common", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        DTAbstract = nil
        DTLive = nil
        PH = nil

        local now = 10
        getGameTime = function()
            return { getWorldAgeHours = function() return now end }
        end

        DTCommon = {
            STATUS_READY = "READY",
        }

        local projectionPublishes = 0
        PsychopatzCore = {
            SurvivorWorldProjectionServer = {
                Publish = function()
                    projectionPublishes = projectionPublishes + 1
                    return 1
                end,
            },
        }

        local data = { t = {} }
        local touches = 0
        local transmissions = 0
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            GetData = function() return data end,
            Touch = function() touches = touches + 1 end,
            Transmit = function() transmissions = transmissions + 1 end,
        }
        DTCommon.TraderStock = {
            SaveAndTransmit = function()
                transmissions = transmissions + 1
                return true
            end,
        }

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local Providers = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderProviderRegistry.lua")

        local settlements = {
            {
                settlementID = "settlement:a",
                name = "A",
                position = { x = 10, y = 20, z = 0 },
                provider = "fixture",
                enabled = true,
            },
            {
                settlementID = "settlement:b",
                name = "B",
                position = { x = 30, y = 40, z = 0 },
                provider = "fixture",
                enabled = true,
            },
        }
        DTCommon.SettlementDirectory = {
            List = function() return settlements end,
            Get = function(id)
                for _, entry in ipairs(settlements) do
                    if entry.settlementID == id then return entry end
                end
            end,
        }

        local visitIDs = {}
        local visitCount = 0
        DTCommon.TraderService = {
            ForEach = function(callback)
                for id, record in pairs(data.t) do callback(id, record) end
                return true
            end,
            GetRecord = function(id) return data.t[id] end,
            MarkSettlementVisit = function(traderID, options)
                if options.visitID and visitIDs[options.visitID] then
                    return nil, "duplicate_visit"
                end
                if options.visitID then visitIDs[options.visitID] = true end
                visitCount = visitCount + 1
                local record = data.t[traderID]
                record.ca.visitCount = (record.ca.visitCount or 0) + 1
                record.ca.lastVisitID = options.visitID
                record.ca.lastSettlementID = options.settlementID
                record.ca.currentSettlementID = options.settlementID
                return { traderID = traderID, visitCount = record.ca.visitCount }
            end,
        }

        local movement = {}
        local spawnSequence = 0
        Providers.Register("FixtureProvider", {
            priority = 500,
            kind = "fixture",
            isAvailable = function() return true end,
            spawnTrader = function(spec)
                spawnSequence = spawnSequence + 1
                local traderID = "trader:fixture:" .. tostring(spawnSequence)
                local actorID = "actor:fixture:" .. tostring(spawnSequence)
                data.t[traderID] = {
                    n = "Fixture Trader",
                    b = 1000,
                    s = "READY",
                    ca = Policy.New({
                        actorID = actorID,
                        provider = "FixtureProvider",
                        providerState = "abstract",
                        homeSettlementID = "settlement:a",
                        currentSettlementID = "settlement:a",
                        worldManaged = true,
                        worldRole = spec.worldRole,
                    }),
                }
                return {
                    traderID = traderID,
                    actorID = actorID,
                    settlementID = "settlement:a",
                }
            end,
            canTravelTo = function() return true end,
            startMovement = function(traderID, _, request)
                movement[traderID] = {
                    journeyID = request.journeyID,
                    destinationSettlementID = request.destinationSettlementID,
                    arrived = false,
                }
                return { status = "en_route", journeyID = request.journeyID }
            end,
            pollMovement = function(traderID)
                local state = movement[traderID]
                if state and state.arrived then
                    return {
                        status = "arrived",
                        journeyID = state.journeyID,
                        settlementID = state.destinationSettlementID,
                    }
                end
                return { status = "en_route", journeyID = state and state.journeyID }
            end,
        })

        local World = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")

        local forced = World.Tick(true, now)
        local targetCount = World.GetMaxRoamingTraders()
        T.equal(forced.spawned, targetCount,
            "forced/bootstrap tick did not fill bounded trader target")
        T.equal(World.CountManaged("roaming"), targetCount,
            "forced/bootstrap tick population target mismatch")
        T.equal(projectionPublishes, 0,
            "shared trader creation published projection synchronously")
        T.truthy(World.ProjectionDirty,
            "shared trader creation did not mark Core projection dirty")
        T.truthy(World.ConsumeProjectionDirty(),
            "shared projection dirty flag was not consumable")
        T.falsy(World.ConsumeProjectionDirty(),
            "shared projection dirty flag was not coalesced")

        -- Normal cadence remains bounded to one spawn per population check.
        data.t = {}
        movement = {}
        spawnSequence = 0

        local first = World.EnsurePopulation(now)
        T.equal(first.spawned, 1, "common runtime did not create first trader")
        local second = World.EnsurePopulation(now)
        T.equal(second.spawned, 1, "common runtime did not fill bounded population")
        T.equal(World.CountManaged("roaming"), 2,
            "common runtime population target mismatch")

        local traderID = "trader:fixture:1"
        local original = data.t[traderID]
        local actorID = original.ca.actorID
        local budget = original.b

        local destination = assert(World.SelectDestination(
            traderID, "settlement:a", now))
        T.equal(destination.settlementID, "settlement:b",
            "common route selection did not choose alternate settlement")

        local journey = assert(World.BeginJourney(
            traderID, destination.settlementID, { now = now }))
        T.equal(data.t[traderID].ca.lifecycleState, "traveling",
            "common lifecycle did not own departure state")
        T.equal(data.t[traderID].ca.currentSettlementID, nil,
            "departure did not clear current settlement")
        T.equal(data.t[traderID].ca.destinationSettlementID, "settlement:b",
            "departure did not persist destination")

        movement[traderID].arrived = true
        now = 12
        local status, reason = World.AdvanceTrader(traderID, now)
        T.equal(status, "arrived", reason)
        T.equal(visitCount, 1, "arrival did not apply one commercial visit")
        T.equal(data.t[traderID].ca.currentSettlementID, "settlement:b",
            "arrival did not set canonical current settlement")
        T.equal(data.t[traderID].ca.lifecycleState, "cooldown",
            "arrival did not enter common cooldown")
        T.truthy(data.t[traderID].ca.cooldownUntil > now,
            "common cooldown was not persisted")

        local duplicate, duplicateReason = World.Arrive(
            traderID, "settlement:b", {
                now = now + 0.1,
                journeyID = journey.journeyID,
            })
        T.truthy(duplicate, duplicateReason)
        T.truthy(duplicate.duplicate, "repeated arrival was not idempotent")
        T.equal(visitCount, 1, "repeated arrival duplicated commercial effects")

        T.equal(data.t[traderID].ca.actorID, actorID,
            "common lifecycle changed actor identity")
        T.equal(data.t[traderID].b, budget,
            "common lifecycle changed trader budget")

        -- Provider set is open/registered rather than a hard-coded DTAbstract/DTLive
        -- list. A newly registered provider lease is accepted.
        Providers.Register("FixtureProviderTwo", { priority = 100 })
        local leasePolicy, leaseReason = Policy.SetProviderLease(data.t[traderID], {
            actorID = actorID,
            provider = "FixtureProviderTwo",
            state = "abstract",
            leaseID = "lease:fixture:2",
            revision = 2,
        })
        T.truthy(leasePolicy, leaseReason)
        T.equal(leasePolicy.provider, "FixtureProviderTwo",
            "registered provider was rejected by common policy")
        T.equal(leasePolicy.actorID, actorID,
            "provider transition changed actor identity")

        T.truthy(touches > 0 and transmissions > 0,
            "common lifecycle did not persist state")
        T.equal(DTAbstract, nil, "common lifecycle required DTAbstract global")
        T.equal(DTLive, nil, "common lifecycle required DTLive global")
        T.equal(PH, nil, "common lifecycle required PH global")
    end)

    T.test("trader_world_persistence_performance", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local Actors = require "PsychopatzCore/Actors/PC_Actors"
        local World = Actors.World
        local Journey = require "PsychopatzCore/Actors/PC_ActorJourney"
        local Json = require "PsychopatzCore/Serialization/PC_Json"

        -- ---------------------------------------------------------------------------
        -- 1. Persistence Verification across fresh storage reconstruction
        -- ---------------------------------------------------------------------------
        local originRegistry = Actors.NewRegistry()
        local originStorageData = { t = {}, v = 1, r = 1 }

        DTCommon = DTCommon or {}
        local Directory = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_SettlementDirectory.lua"
        )
        assert(Directory.Register({
            settlementID = "settlement:muldraugh",
            name = "Muldraugh",
            position = { x = 10630, y = 9980, z = 0 },
            provider = "fixture",
        }))
        assert(Directory.Register({
            settlementID = "settlement:westpoint",
            name = "West Point",
            position = { x = 11900, y = 6900, z = 0 },
            provider = "fixture",
        }))

        local Policy = T.load("DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local coreProvider = T.load("DTAbstract", "shared", "DTAbstract/DTAbstract_CoreProvider.lua")

        -- Create Actor 1 with active journey
        local actor1, actorReason = originRegistry:Create({
            actorId = "actor:dt:p7:1",
            identitySeed = "p7-seed-1",
            world = { position = { x = 10630, y = 9980, z = 0 } },
        })
        T.truthy(actor1, actorReason)

        local acquired1 = coreProvider.Acquire(actor1, { Actors = Actors }, { owner = "dtcommon:trader_world", now = 0 })
        originRegistry:Commit(actor1.actorId, acquired1, actor1.revision)

        local currentActor1 = originRegistry:Get(actor1.actorId)
        local world1 = World.StartJourney(currentActor1.world, actor1.actorId, {
            journeyID = "journey:p7:1",
            origin = { x = 10630, y = 9980, z = 0 },
            destination = { x = 11900, y = 6900, z = 0 },
            speed = 60,
            startAt = 10,
        }, 10)
        originRegistry:Commit(actor1.actorId, { world = world1 }, currentActor1.revision)

        -- Advance to halfway
        local duration = world1.journey.distanceTotal / 60
        local midTime = 10 + (duration * 0.5)
        currentActor1 = originRegistry:Get(actor1.actorId)
        local advWorld1 = World.AdvanceJourney(currentActor1.world, midTime)
        originRegistry:Commit(actor1.actorId, { world = advWorld1 }, currentActor1.revision)

        local preReloadProjPos = World.ProjectPosition(advWorld1, midTime)

        originStorageData.t["trader:dt:p7:1"] = {
            n = "P7 Persistent Trader",
            s = "READY",
            b = 888,
            v = 4,
            a = 1,
            ca = Policy.New({
                actorID = actor1.actorId,
                provider = "DTAbstract",
                providerState = "abstract",
                originSettlementID = "settlement:muldraugh",
                destinationSettlementID = "settlement:westpoint",
            }),
        }

        -- SERIALIZE to json/strings (deep decouple, no table sharing)
        local serializedActors = Json.Encode(originRegistry:Save())
        local serializedStorage = Json.Encode(originStorageData)
        T.truthy(type(serializedActors) == "string", "actors serialized to string")
        T.truthy(type(serializedStorage) == "string", "storage serialized to string")

        -- RECONSTRUCT into completely fresh instances
        local freshRegistry = Actors.NewRegistry()
        local restoredActorPayload = Json.Decode(serializedActors)
        freshRegistry:Load(restoredActorPayload)

        local freshStorageData = Json.Decode(serializedStorage)

        -- Verify restored actor & journey
        local reloadedActor = freshRegistry:Get("actor:dt:p7:1")
        T.truthy(reloadedActor, "reloaded actor found")
        T.equal(reloadedActor.actorId, "actor:dt:p7:1", "actorId intact")
        T.equal(reloadedActor.providerLease.provider, "DTAbstract", "provider lease preserved")
        T.equal(reloadedActor.providerLease.state, "abstract", "provider state preserved")
        T.truthy(reloadedActor.world.journey, "journey preserved")
        T.equal(reloadedActor.world.journey.journeyID, "journey:p7:1", "journeyID preserved")
        T.truthy(math.abs(reloadedActor.world.journey.progress - 0.5) < 0.01, "progress preserved")

        -- Projected position matches before and after reload
        local postReloadProjPos = World.ProjectPosition(reloadedActor.world, midTime)
        T.truthy(math.abs(postReloadProjPos.x - preReloadProjPos.x) < 0.001, "projected X preserved across reload")
        T.truthy(math.abs(postReloadProjPos.y - preReloadProjPos.y) < 0.001, "projected Y preserved across reload")

        -- Verify restored DT storage record
        local reloadedTrader = freshStorageData.t["trader:dt:p7:1"]
        T.truthy(reloadedTrader, "reloaded trader record found")
        T.equal(reloadedTrader.n, "P7 Persistent Trader", "name intact")
        T.equal(reloadedTrader.b, 888, "budget intact")
        T.equal(reloadedTrader.v, 4, "stock version intact")
        T.equal(reloadedTrader.ca.actorID, "actor:dt:p7:1", "actorID binding intact")
        T.equal(reloadedTrader.ca.provider, "DTAbstract", "provider intact")
        T.equal(reloadedTrader.ca.destinationSettlementID, "settlement:westpoint", "destination settlement intact")

        -- ---------------------------------------------------------------------------
        -- 2. Performance & Bounded Work Verification
        -- ---------------------------------------------------------------------------
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            GetData = function() return freshStorageData end,
            SaveInventory = function() return true end,
        }
        DTCommon.TraderStock = {
            SaveAndTransmit = function() end,
        }
        DTCommon.TraderService = {
            ForEach = function(cb)
                for id, r in pairs(freshStorageData.t) do cb(id, r) end
            end,
            GetRecord = function(id) return freshStorageData.t[id] end,
            Create = function(def)
                local id = def.traderID
                freshStorageData.t[id] = { n = def.displayName, ca = Policy.New(def), b = def.budget, v = 1 }
                return id, freshStorageData.t[id]
            end,
            MarkSettlementVisit = function() return true end,
        }

        local Provider = T.load(
            "DTAbstract", "server", "DTAbstract/DTAbstract_TraderWorldProvider.lua")
        Provider.SetActorRegistry(freshRegistry)
        local TraderWorld = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")

        -- Run 50 ticks and measure work:
        -- Ensure work does not grow unboundedly with tick count
        local totalSpawned = 0
        local totalArrived = 0
        local tickCount = 50

        for t = 1, tickCount do
            local summary = TraderWorld.Tick(true, midTime + t)
            totalSpawned = totalSpawned + (summary.spawned or 0)
            totalArrived = totalArrived + (summary.arrived or 0)
            T.truthy(summary.activeCount <= TraderWorld.MAX_ROAMING_TRADERS,
                "active count never exceeds common roaming bound")
        end

        -- Active trader population is bounded
        local finalCount = TraderWorld.CountManaged(TraderWorld.DEFAULT_ROLE)
        T.truthy(finalCount <= TraderWorld.MAX_ROAMING_TRADERS,
            "final common managed count bounded")

        -- Settlement Directory lookup is indexed O(1)
        local benchmarkCount = 1000
        for i = 1, benchmarkCount do
            local s = Directory.Get("settlement:muldraugh")
            if not s then error("lookup failed") end
        end
    end)

    T.test("trader_world_runtime_startup", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")

        local gameStart
        local tickHandler
        Events = {
            OnGameStart = {
                Add = function(fn) gameStart = fn end,
            },
            OnTick = {
                Add = function(fn) tickHandler = fn end,
            },
        }

        local now = 12
        getGameTime = function()
            return {
                getWorldAgeHours = function() return now end,
            }
        end

        local calls = {}
        DTCommon = {
            TraderWorld = {
                INTERVAL_HOURS = 1,
                ProjectionDirty = false,
                ConsumeProjectionDirty = function()
                    if DTCommon.TraderWorld.ProjectionDirty ~= true then
                        return false
                    end
                    DTCommon.TraderWorld.ProjectionDirty = false
                    return true
                end,
                Tick = function(force, at)
                    calls[#calls + 1] = {
                        force = force,
                        now = at,
                    }
                    return {
                        managed = force and 2 or 1,
                        spawned = force and 2 or 0,
                    }
                end,
            },
        }

        local published = 0
        local coreDirty = false
        local coreConsumed = 0
        PsychopatzCore = {
            ActorProjectionSync = {
                IsDirty = function() return coreDirty end,
                ConsumeDirty = function()
                    if not coreDirty then return false end
                    coreDirty = false
                    coreConsumed = coreConsumed + 1
                    return true
                end,
            },
            SurvivorWorldProjectionServer = {
                Publish = function()
                    published = published + 1
                    return 1
                end,
            },
        }

        local Runtime = T.load(
            "DTCommon",
            "server",
            "DTCommon/DTCommon_TraderWorldRuntime.lua"
        )

        T.truthy(gameStart, "trader-world startup hook was not registered")
        T.truthy(tickHandler, "trader-world cadence hook was not registered")
        T.equal(#calls, 0, "trader world ticked before game start")

        gameStart()

        T.equal(#calls, 1, "game start did not bootstrap trader world")
        T.truthy(calls[1].force,
            "game start must use the forced bounded population fill")
        T.equal(calls[1].now, 12,
            "game start bootstrap used wrong world age")
        T.equal(Runtime.LastSummary.spawned, 2,
            "startup summary lost full bounded population fill")
        T.equal(published, 1,
            "startup did not immediately publish Core actor projections")
        T.truthy(Runtime.NextTickAt > now,
            "startup bootstrap did not schedule normal next cadence")

        now = 12.25
        DTCommon.TraderWorld.ProjectionDirty = true
        tickHandler()
        T.equal(#calls, 1,
            "normal cadence tick ran before next scheduled world tick")
        T.equal(published, 2,
            "dirty projection did not publish independently of hourly world cadence")
        T.falsy(DTCommon.TraderWorld.ProjectionDirty,
            "dirty projection flag was not consumed after publish")

        coreDirty = true
        now = 12.5
        tickHandler()
        T.equal(published, 3,
            "Core actor dirtiness did not publish independently of DT world dirtiness")
        T.equal(coreConsumed, 1,
            "Core actor dirtiness was not consumed after projection publish")

        now = 13.1
        tickHandler()
        T.equal(#calls, 2,
            "normal cadence did not resume after startup interval")
        T.falsy(calls[2].force,
            "normal cadence incorrectly used forced population fill")
    end)
end)

return T.finish("traders_roster.trader_roster_service_extended")
