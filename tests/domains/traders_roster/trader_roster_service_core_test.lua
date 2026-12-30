-- Consolidated DynamicTrading domain test suite: traders_roster/trader_roster_service_core (14 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("traders_roster.trader_roster_service_core", function()
    T.test("common_trader_debug_client", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local contextHandlers = {}
        local serverHandlers = {}
        Events = {
            OnFillWorldObjectContextMenu = {
                Add = function(fn)
                    contextHandlers[#contextHandlers + 1] = fn
                end,
            },
            OnServerCommand = {
                Add = function(fn)
                    serverHandlers[#serverHandlers + 1] = fn
                end,
            },
        }

        local square = {
            getX = function() return 321 end,
            getY = function() return 654 end,
            getZ = function() return 0 end,
        }
        local object = {
            getSquare = function() return square end,
        }
        local player = {
            getSquare = function() return square end,
        }
        getSpecificPlayer = function() return player end

        local commands = {}
        sendClientCommand = function(current, module, command, args)
            commands[#commands + 1] = {
                player = current,
                module = module,
                command = command,
                args = args,
            }
        end

        local notices = {}
        local managerResults = {}
        local hubTools = {}
        PsychopatzCore = {
            Debug = {
                CanUse = function() return true end,
            },
            DebugHub = {
                RegisterTool = function(definition)
                    hubTools[definition.id] = definition
                    return true
                end,
            },
            ActorNotifications = {
                Show = function(def)
                    notices[#notices + 1] = def
                    return true
                end,
            },
        }

        DTCommon = {
            MOD_ID = "DTCommon",
            T = function(_, fallback) return fallback end,
            TraderNotification = {
                Show = function(traderID, message, options)
                    notices[#notices + 1] = {
                        traderID = traderID,
                        message = message,
                        options = options,
                    }
                    return true
                end,
            },
            TraderManager = {
                SetResult = function(message, args)
                    managerResults[#managerResults + 1] = {
                        message = message,
                        args = args,
                    }
                end,
            },
        }

        local Debug = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderDebug.lua"
        )
        T.truthy(Debug, "shared trader debug module loaded")
        T.equal(#contextHandlers, 1,
            "shared trader debug context hook missing")
        T.truthy(hubTools["dtcommon.spawnTrader"],
            "shared trader debug hub spawn tool missing")
        T.equal(hubTools["dtcommon.spawnTrader"].title,
            "Spawn Trader at Player",
            "shared trader debug hub title changed")

        local options = {}
        local context = {
            addOption = function(_, title, _, callback, ...)
                options[#options + 1] = {
                    title = title,
                    callback = callback,
                    args = { ... },
                }
                return options[#options]
            end,
        }
        contextHandlers[1](0, context, { object }, false)
        T.equal(#options, 1,
            "shared trader debug did not add one spawn option")
        T.equal(options[1].title, "[Debug] Spawn Trader",
            "shared trader debug option title changed")

        options[1].callback(
            nil,
            options[1].args[1],
            options[1].args[2]
        )
        T.equal(commands[1].player, player,
            "shared debug spawn lost local player")
        T.equal(commands[1].module, "DTCommon",
            "shared debug spawn used adopter module")
        T.equal(commands[1].command, "DebugSpawnTrader",
            "shared debug spawn command mismatch")
        T.equal(commands[1].args.x, 321,
            "shared debug spawn X mismatch")
        T.equal(commands[1].args.y, 654,
            "shared debug spawn Y mismatch")

        commands = {}
        hubTools["dtcommon.spawnTrader"].action()
        T.equal(commands[1].command, "DebugSpawnTrader",
            "debug hub spawn did not use shared command")
        T.equal(commands[1].args.x, 321,
            "debug hub spawn did not use player square X")
        T.equal(commands[1].args.y, 654,
            "debug hub spawn did not use player square Y")

        for _, callback in ipairs(serverHandlers) do
            callback("DTCommon", "TraderDebugSpawnResult", {
                accepted = true,
                pending = true,
                requestID = "dt_debug_spawn:1",
                position = { x = 321, y = 654, z = 0 },
                reason = "queued",
            })
        end
        T.truthy(Debug.LastSpawnResult
            and Debug.LastSpawnResult.pending == true,
            "shared debug queued result was not retained")
        T.equal(#notices, 0,
            "shared debug queued result opened an actor notification")
        T.equal(#managerResults, 1,
            "shared debug queued result did not reach the manager")
        T.contains(managerResults[1].message, "queued",
            "shared debug queued manager wording missing")
        T.contains(managerResults[1].message, "321,654",
            "shared debug queued manager result lost position")

        for _, callback in ipairs(serverHandlers) do
            callback("DTCommon", "TraderDebugSpawnResult", {
                accepted = true,
                pending = false,
                requestID = "dt_debug_spawn:1",
                provider = "DTAbstract",
                traderID = "trader:debug:1",
                actorID = "actor:debug:1",
                position = { x = 321, y = 654, z = 0 },
                reason = "spawned",
            })
        end
        T.truthy(Debug.LastSpawnResult
            and Debug.LastSpawnResult.accepted == true
            and Debug.LastSpawnResult.pending == false,
            "shared debug final result was not retained")
        T.equal(#notices, 1,
            "shared debug final result did not use common notification surface")
        T.equal(#managerResults, 2,
            "shared debug final result did not reach the manager")
        T.contains(notices[1].message, "trader:debug:1",
            "shared debug final notification lost trader identity")
        T.contains(notices[1].message, "no visible world body",
            "abstract debug notification did not explain bodyless spawn")
        T.equal(notices[1].options.id, "dt_nearby:trader:debug:1",
            "shared debug notification must reuse canonical dt_nearby toast ID")
        T.equal(notices[1].options.talkLabel, "Meet",
            "shared debug notification must use Meet label instead of legacy Talk")
        T.equal(notices[1].options.mode, "nearby", "Meet mode must be nearby")
        T.equal(notices[1].options.sceneMode, "squad", "Meet must enter squad stage")
        T.equal(notices[1].options.fullView, true, "Meet must open full view")

        for _, callback in ipairs(serverHandlers) do
            callback("DTCommon", "TraderDebugSpawnResult", {
                accepted = true,
                pending = false,
                requestID = "dt_debug_spawn:2",
                provider = "DTLive",
                traderID = "trader:physical:1",
                actorID = "actor:physical:1",
                position = { x = 321, y = 654, z = 0 },
                reason = "spawned",
            })
        end
        T.equal(#notices, 1,
            "physical debug spawn opened an actor notification")
        T.equal(#managerResults, 3,
            "physical debug result did not reach the manager")
        T.contains(managerResults[3].message, "trader:physical:1",
            "physical debug manager result lost trader identity")
    end)

    T.test("common_trader_debug_server", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local clientHandler
        local tickHandler
        Events = {
            OnClientCommand = {
                Add = function(fn) clientHandler = fn end,
            },
            OnTick = {
                Add = function(fn) tickHandler = fn end,
            },
        }

        local selectedContext
        local spawnProvider
        local spawnSpec
        DTCommon = {
            MOD_ID = "DTCommon",
            TraderService = {
                Snapshot = function() return {} end,
                ExecuteTradeBasket = function() return {} end,
            },
            TraderProviders = {
                Select = function(capability, context)
                    T.equal(capability, "spawnTrader",
                        "shared debug selected wrong provider capability")
                    selectedContext = context
                    return {
                        id = "DTAbstract",
                    }
                end,
            },
            TraderWorld = {
                SpawnTrader = function(providerID, spec)
                    spawnProvider = providerID
                    spawnSpec = spec
                    return {
                        traderID = "trader:debug:1",
                        actorID = "actor:debug:1",
                        position = spec.position,
                    }
                end,
            },
        }

        local allowed = true
        PsychopatzCore = {
            Debug = {
                CanUse = function() return allowed end,
            },
        }

        isServer = function() return true end
        getSpecificPlayer = function() return nil end

        local sent = {}
        sendServerCommand = function(player, module, command, args)
            sent[#sent + 1] = {
                player = player,
                module = module,
                command = command,
                args = args,
            }
        end

        local Server = T.load(
            "DTCommon",
            "server",
            "DTCommon/DTCommon_Server.lua"
        )
        T.truthy(Server, "DTCommon server loaded")
        T.truthy(clientHandler, "DTCommon client handler missing")

        local player = {}
        clientHandler("DTCommon", "DebugSpawnTrader", player, {
            x = 123,
            y = 456,
            z = 1,
        })

        T.truthy(tickHandler, "shared debug spawn queue tick hook missing")
        T.equal(selectedContext, nil,
            "provider selection ran synchronously inside client command")
        T.equal(spawnProvider, nil,
            "trader spawn ran synchronously inside client command")
        T.equal(sent[1].command, "TraderDebugSpawnResult",
            "shared debug queue acknowledgement command mismatch")
        T.truthy(sent[1].args.accepted,
            "shared debug queue acknowledgement was not accepted")
        T.truthy(sent[1].args.pending,
            "shared debug queue acknowledgement was not pending")
        T.equal(sent[1].args.reason, "queued",
            "shared debug queue acknowledgement reason mismatch")

        tickHandler()

        T.truthy(selectedContext and selectedContext.debug,
            "queued spawn provider selection lost debug context")
        T.equal(spawnProvider, "DTAbstract",
            "queued spawn did not dispatch to selected provider")
        T.truthy(spawnSpec and spawnSpec.debug,
            "queued provider call lost debug flag")
        T.equal(spawnSpec.position.x, 123,
            "queued provider call lost X")
        T.equal(spawnSpec.position.y, 456,
            "queued provider call lost Y")
        T.equal(sent[2].command, "TraderDebugSpawnResult",
            "shared debug final result command mismatch")
        T.truthy(sent[2].args.accepted,
            "shared debug final spawn was not accepted")
        T.falsy(sent[2].args.pending,
            "shared debug final result remained pending")
        T.equal(sent[2].args.provider, "DTAbstract",
            "shared debug final result lost provider identity")

        allowed = false
        sent = {}
        clientHandler("DTCommon", "DebugSpawnTrader", player, {
            x = 1,
            y = 2,
            z = 0,
        })
        T.equal(sent[1].command, "TraderDebugSpawnResult",
            "unauthorized debug request did not respond")
        T.falsy(sent[1].args.accepted,
            "unauthorized debug request was accepted")
        T.equal(sent[1].args.reason, "not_authorized",
            "unauthorized debug reason mismatch")
    end)

    T.test("common_trader_interaction_surface", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local actorEntry = {
            actorID = "actor:interaction:one",
            label = "Trader Ada",
            provider = "DTAbstract",
            providerState = "abstract",
            position = { x = 100, y = 200, z = 0 },
            factionID = "faction:interaction:one",
            factionName = "Northstar Caravan",
            factionPresentation = {
                factionID = "faction:interaction:one",
                displayName = "Northstar Caravan",
                archetypeID = "trader",
                glyph = "N",
            },
        }
        local guardEntry = {
            actorID = "actor:interaction:guard",
            label = "Northstar Guard",
            provider = "DTAbstract",
            providerState = "abstract",
            position = { x = 110, y = 210, z = 0 },
            factionID = actorEntry.factionID,
            factionName = actorEntry.factionName,
            role = "guard",
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return {
                ListActors = function() return { actorEntry, guardEntry } end,
                GetActor = function(id)
                    if id == actorEntry.actorID then return actorEntry end
                    if id == guardEntry.actorID then return guardEntry end
                    return nil
                end,
            }
        end

        local contexts = {}
        package.preload[
            "PsychopatzCore/UI/Map/PsychopatzMapHost"
        ] = function()
            return {
                Contexts = {
                    Register = function(id, definition)
                        contexts[id] = definition
                        return true
                    end,
                },
            }
        end

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        ] = function()
            return {
                FindMarkerAt = function(x, y)
                    if x == 100 and y == 200 then
                        return {
                            entry = actorEntry,
                            actorID = actorEntry.actorID,
                            marker = {
                                hoverMetadata = {
                                    traderID = "trader:interaction:one",
                                },
                            },
                        }
                    end
                    if x == 110 and y == 210 then
                        return {
                            entry = guardEntry,
                            actorID = guardEntry.actorID,
                            marker = {
                                hoverMetadata = {
                                    traderID = "trader:interaction:one",
                                },
                            },
                        }
                    end
                    return nil
                end,
            }
        end

        local requests = {}
        DTCommon = {
            TraderPresentation = {
                ListTraderViews = function()
                    return {
                        {
                            traderID = "trader:interaction:one",
                            actorID = actorEntry.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                            name = actorEntry.label,
                            factionID = actorEntry.factionID,
                        },
                        {
                            traderID = "trader:interaction:one",
                            actorID = guardEntry.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                            name = guardEntry.label,
                            role = "guard",
                            talkAvailable = true,
                            tradeAvailable = false,
                        },
                    }
                end,
                GetTraderView = function(traderID)
                    if traderID == "trader:interaction:one" then
                        return {
                            traderID = traderID,
                            actorID = actorEntry.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                            name = actorEntry.label,
                            talkAvailable = true,
                            tradeAvailable = true,
                        }
                    end
                    return nil
                end,
                GetTraderViewForActor = function(actorID)
                    if actorID == guardEntry.actorID then
                        return {
                            traderID = "trader:interaction:one",
                            actorID = guardEntry.actorID,
                            provider = "DTAbstract",
                            providerState = "abstract",
                            name = guardEntry.label,
                            talkAvailable = true,
                            tradeAvailable = false,
                        }
                    end
                    return nil
                end,
            },
            TraderManager = {
                Request = function(action, traderID, args)
                    requests[#requests + 1] = {
                        action = action,
                        traderID = traderID,
                        args = args,
                    }
                    return true
                end,
            },
        }

        local Interaction = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderMapContext.lua"
        )
        T.truthy(Interaction, "shared trader map interaction module is missing")
        local definition = contexts["DTCommon:TraderInteraction"]
        T.truthy(definition, "shared trader map interaction context was not registered")

        local optionDefinitions = {}
        local options = {
            addOption = function(_, title, _, callback)
                optionDefinitions[#optionDefinitions + 1] = {
                    title = title,
                    onSelect = callback,
                }
            end,
        }
        definition.augment({ x = 100, y = 200, z = 0 }, options, 100, 200)
        T.truthy(optionDefinitions[1],
            "trader map interaction did not add a Talk option")
        T.truthy(optionDefinitions[2],
            "trader map interaction did not add a Trade option")
        optionDefinitions[1].onSelect()
        T.equal(requests[1].action, "talk",
            "map Talk did not use the shared trader manager request path")
        optionDefinitions[2].onSelect()
        T.equal(requests[2].action, "trade",
            "map Trade did not use the shared trader manager request path")

        optionDefinitions = {}
        definition.augment({ x = 110, y = 210, z = 0 }, options, 110, 210)
        T.truthy(optionDefinitions[1],
            "guard map interaction did not add a Talk option")
        T.falsy(optionDefinitions[2],
            "guard map interaction incorrectly added Trade")
        optionDefinitions[1].onSelect()
        T.equal(requests[3].action, "talk",
            "guard map Talk did not use the shared trader manager request path")
        T.equal(requests[3].args.actorID, guardEntry.actorID,
            "guard map Talk opened the trader leader instead of the guard")

        print("dt_common_trader_interaction_surface_smoke: PASS")
    end)

    T.test("core_authored_archetype_adapter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorProjection = require
            "PsychopatzCore/Actors/PsychopatzActorProjection"
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors

        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        local Presets = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderPresets.lua")

        local trader = Actors.Archetypes:Get("general")
        local guard = Actors.Archetypes:Get("guard.shotgun")
        T.truthy(trader, "Core trader archetype registered")
        T.truthy(guard, "Core guard archetype registered")
        T.equal(guard.role, "guard", "guard role preserved")
        T.equal(guard.inventory.kit.rangedWeapon.item, "Base.DoubleBarrelShotgun",
            "guard weapon uses canonical kit contract")
        T.equal(guard.inventory.kit.rangedWeapon.grants[1].stack, 12,
            "guard ammunition uses canonical kit grant quantity")
        T.equal(Actors.Archetypes:Get("guard.shotgun").id,
            "guard.shotgun", "canonical Core guard archetype ID")

        local plan = Presets.BuildMembers({
            seed = "dt-core-archetype-adapter",
            actorPrefix = "dt:core:archetype",
            archetype = "general",
            memberCount = 2,
            providerID = "DTAbstract",
            presenceMode = "abstract",
        })
        T.truthy(plan, "DT member plan still builds")
        T.equal(plan.memberSpecs[1].archetypeID, "general",
            "DT generation selects canonical trader archetype")
        T.equal(plan.memberSpecs[2].role, "guard",
            "DT generation assigns guard role to crew member")
        T.truthy(plan.memberSpecs[2].archetypeID ~= "guard.shotgun"
            and plan.memberSpecs[2].archetypeID ~= "guard.sidearm"
            and Actors.Archetypes:Get(plan.memberSpecs[2].archetypeID) ~= nil,
            "DT guard rolls organic canonical Core archetype instead of legacy guard clones")
        T.equal(plan.memberSpecs[1].coreArchetypeID,
            "general",
            "DT member carries the canonical Core archetype ID")
        T.truthy(type(plan.memberSpecs[2].appearance) == "table"
            and type(plan.memberSpecs[2].appearance.resolved) == "table"
            and #(plan.memberSpecs[2].appearance.resolved.outfitItemSpecs or {}) > 0,
            "DT member appearance comes from the Core plan")
        T.equal(
            plan.memberSpecs[1].extensions["PsychopatzCore.ActorIdentity"]
                .canonicalActorID,
            plan.memberSpecs[1].actorID,
            "DT member carries the provider-neutral Core identity")
        T.truthy(
            plan.memberSpecs[1].extensions["PsychopatzCore.ActorIdentity"]
                .capabilities["DT.trade"],
            "DT member carries the shared trading capability")

        local actorRegistry = Actors.NewRegistry()
        local member = plan.memberSpecs[1]
        local actor, actorReason = actorRegistry:Create({
            actorId = member.actorID,
            archetypeID = member.coreArchetypeID,
            identitySeed = member.identitySeed,
            identity = member.identity,
            appearance = member.appearance,
            starterItems = member.startingItems,
                extensions = member.extensions,
        })
        T.truthy(actor, actorReason)
        local projected = assert(ActorProjection.ProjectActor(actor, 0, {
            position = { x = 10, y = 20, z = 0 },
        }))
        T.equal(projected.provider, "DTAbstract",
            "DTAbstract actor keeps its provider identity before lease acquisition")
        T.equal(projected.presenceState, "abstract",
            "DTAbstract actor keeps abstract presence in the shared projection")
        local portrait, portraitReason = Actors.Presentation.BuildPortrait(actor)
        T.truthy(portrait, portraitReason)
        T.equal(portrait.actorID, actor.actorId,
            "DTAbstract actor uses the shared Core portrait contract")
        T.equal(
            portrait.appearance.outfitItemSpecs[1].type,
            member.appearance.resolved.outfitItemSpecs[1].type,
            "DT portrait uses the same clothing projection as Hoomans")
    end)

    T.test("core_trader_conversation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local projection = {
            actorID = "actor:core:trader",
            displayName = "Core Mara",
        }
        local portrait = {
            actorID = "actor:core:trader",
            appearance = {
                hairModel = "Long",
            },
            equipment = {
                worn = {
                    Torso_Upper = "Base.Tshirt",
                },
            },
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(actorID)
                    return (actorID == projection.actorID or actorID == "npc:legacy")
                        and projection or nil
                end,
                GetPortraitSpec = function(entry)
                    return entry == projection and portrait or nil
                end,
            }
        end

        local openedSpec
        getModFileReader = function(modID, path)
            if modID ~= "PsychopatzCore" then return nil end
            local file = io.open(T.path("PsychopatzCore", "common_mod", path), "r")
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function() file:close() end,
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

        local tradeOpened
        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:core" then return nil end
                    return {
                        n = "Core Mara",
                        ca = {
                            actorID = projection.actorID,
                            destinationSettlementID = "community_dest",
                            originSettlementID = "community_origin",
                        },
                    }
                end,
            },
            PlacePresentation = {
                Resolve = function(id)
                    if id == "community_dest" then return "Rosewood Outpost" end
                    if id == "community_origin" then return "March Ridge Depot" end
                    return nil
                end,
            },
            WorldKnowledge = {
                BuildConversationContext = function()
                    return {
                        npcGossip = {
                            statements = {
                                "I heard about a BANDIT RAID at West Point.",
                            },
                        },
                    }
                end,
            },
            Client = {
                OpenTrader = function(id, options)
                    tradeOpened = { id = id, options = options }
                    return true
                end,
            },
        }

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )

        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/UI")
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/ConvoEngine/Patterns")
        local spec, reason = Conversation.BuildSpec(
            "trader:core",
            projection.actorID,
            {}
        )
        T.truthy(spec, reason)
        T.equal(spec.npcID, projection.actorID,
            "Core conversation keeps canonical actor identity")
        T.equal(spec.portrait.equipment.worn.Torso_Upper, "Base.Tshirt",
            "Core conversation keeps canonical clothing portrait")
        T.falsy(spec.context.abstractOnly,
            "shared Core conversation retained abstract-only policy")
        T.truthy(type(spec.actorConversation) == "table",
            "shared trader conversation does not expose the Core semantic host")
        T.truthy(type(spec.actorConversation.createService) == "function",
            "shared trader conversation does not provide an actor service factory")
        T.truthy(type(spec.actorConversation.onResult) == "function",
            "shared trader conversation does not provide a semantic result handler")
        T.truthy(type(spec.extensionParts) == "table"
            and spec.extensionParts[1]
            and spec.extensionParts[1].partID == "msgInput",
            "shared trader conversation does not mount the Core semantic input")
        local landing = spec.nodes.landing
        T.truthy(landing, "Core trader conversation exposes a shared landing node")
        local landingChoices = type(landing.choices) == "function"
            and landing.choices(spec.context) or landing.choices
        local function choiceByID(id)
            for _, choice in ipairs(landingChoices or {}) do
                if choice.id == id then return choice end
            end
            return nil
        end
        T.equal(spec.context.npcName, "Stranger",
            "unknown Core trader does not leak canonical displayName")
        T.equal(spec.context.factionName, nil,
            "unknown Core trader does not leak canonical factionName")
        T.equal(#landingChoices, 13,
            "Core radio trader conversation hides DT.trade and groups secondary intel under dt.hub.trade_intel while exposing core landing topics and trader stories")
        T.truthy(choiceByID("where_are_you"),
            "Core radio trader conversation exposes where_are_you location choice")
        T.truthy(choiceByID("dt.story.market_talk"),
            "Core trader conversation exposes dt.story.market_talk story choice")
        T.truthy(choiceByID("dt.story.road_checkin"),
            "Core trader conversation exposes dt.story.road_checkin story choice")
        T.truthy(choiceByID("dt.hub.trade_intel"),
            "Core trader conversation exposes nested Trade & Road Intel hub")
        local intelNode = spec.nodes.trade_intel
        T.truthy(intelNode, "Core trader conversation exposes nested trade_intel submenu node")
        local intelChoices = type(intelNode.choices) == "function"
            and intelNode.choices(spec.context) or (intelNode.choices or {})
        local function intelChoiceByID(id)
            for _, choice in ipairs(intelChoices) do
                if choice.id == id then return choice end
            end
            return nil
        end
        T.truthy(intelChoiceByID("dt.trader.buying_policy"),
            "Core trader trade_intel hub exposes buying_policy choice")
        T.truthy(intelChoiceByID("dt.intel.crew"),
            "Core trader trade_intel hub exposes crew expertise choice")
        T.truthy(intelChoiceByID("dt.intel.finances"),
            "Core trader trade_intel hub exposes cash & capacity choice")
        T.truthy(choiceByID("core.question.identity_occupation"),
            "unknown Core trader exposes ask-occupation choice")
        T.falsy(choiceByID("DT.trade"),
            "Core radio trader conversation must not expose DT.trade remotely")
        T.truthy(choiceByID("stock_query"),
            "Core trader conversation exposes stock_query choice")
        T.truthy(choiceByID("core.question.identity"),
            "unknown Core trader exposes ask-name choice")
        T.equal(choiceByID("core.small_talk.weather").text,
            "Some weather we're having.",
            "Core trader conversation uses the shared small-talk catalog")
        local function aboutChoiceByID(id)
            local raw = spec.nodes.about_you and spec.nodes.about_you.choices
            local list = type(raw) == "function" and raw(spec.context) or (raw or {})
            for _, choice in ipairs(list) do
                if choice.id == id then return choice end
            end
            return nil
        end
        local nicknameChoice = aboutChoiceByID("core.question.identity_nickname")
        T.truthy(nicknameChoice,
            "Core trader about_you submenu exposes the generated nickname identity choice")
        T.equal(nicknameChoice.response(),
            "Most people call me Core.",
            "nickname response discloses the actor nickname")
        local surnameChoice = aboutChoiceByID("core.question.identity_surname")
        T.truthy(surnameChoice,
            "Core trader about_you submenu exposes the generated surname identity choice")
        local function respText(v)
            return type(v) == "table" and v.text or v
        end
        T.equal(respText(choiceByID("destination").response()),
            "I'm heading toward Rosewood Outpost.",
            "destination response uses human-facing place presentation")
        T.equal(respText(choiceByID("origin").response()),
            "I came from March Ridge Depot.",
            "origin response uses human-facing place presentation")
        T.contains(respText(choiceByID("DT.rumors").response()), "BANDIT RAID",
            "road news uses shared WorldKnowledge")

        local aliasSpec, aliasReason = Conversation.BuildSpec(
            "trader:core",
            "npc:legacy",
            {}
        )
        T.truthy(aliasSpec, aliasReason)
        T.equal(aliasSpec.npcID, projection.actorID,
            "conversation resolves legacy actor aliases to the canonical ID")
        T.equal(aliasSpec.sourceActorID, "npc:legacy",
            "conversation preserves the source actor reference")

        projection.capabilities = { ["DT.trade"] = true }
        local companionSpec, companionReason = Conversation.BuildSpec(
            "trader:core",
            projection.actorID,
            { role = "companion", mode = "nearby" }
        )
        T.truthy(companionSpec, companionReason)
        T.equal(companionSpec.role, "companion",
            "conversation preserves a non-specialized actor role")
        T.truthy(companionSpec.context.capabilities["DT.trade"],
            "nearby conversation uses the shared actor trading capability")

        local nearbySpec = Conversation.BuildSpec("trader:core", projection.actorID, { mode = "nearby" })
        local nearbyTrade = nil
        local nearbyNode = nearbySpec and nearbySpec.nodes and nearbySpec.nodes[nearbySpec.start]
        local nearbyChoices = nearbyNode and (type(nearbyNode.choices) == "function"
            and nearbyNode.choices(nearbySpec.context) or nearbyNode.choices) or {}
        for _, choice in ipairs(nearbyChoices) do
            if choice.id == "DT.trade" then nearbyTrade = choice break end
        end
        T.truthy(nearbyTrade, "nearby conversation exposes DT.trade")
        nearbyTrade.action()
        T.equal(tradeOpened.id, "trader:core",
            "Trade action keeps trader identity")
        T.equal(tradeOpened.options.actorID, projection.actorID,
            "Trade action keeps Core actor identity")
        T.equal(tradeOpened.options.accessMode, "nearby",
            "Trade action forwards nearby proximity accessMode")

        local view, openReason = Conversation.Open(
            "trader:core",
            projection.actorID,
            {}
        )
        T.truthy(view, openReason)
        T.truthy(openedSpec,
            "Open did not forward a Core conversation spec")
        T.equal(openedSpec.npcID, spec.npcID,
            "Open keeps canonical Core actor identity")
        T.equal(openedSpec.portrait.equipment.worn.Torso_Upper,
            "Base.Tshirt",
            "Open keeps canonical clothing portrait")

        T.equal(PNC, nil,
            "Core trader conversation must not depend on ProjectHoomans")
    end)

    T.test("debug_trader_teleport", function()
        --[[
            Debug trader teleport must use the shared PsychopatzCore teleport.

            A server cannot move a remote player's client by writing its own copy of the
            player, so the previous DTLive fallback (`player:setX/setY/setZ`) either
            did nothing in multiplayer or desynchronised the player. These assertions
            pin the shared path plus the two properties that made the old code unsafe:
            no direct position write, and no silent success when the shared service
            refuses or is unavailable.
        ]]
        -- uses shared kernel T
        local commandHandler
        local sent

        local rawWrites = {}
        local teleportCalls = {}
        local teleportResult = true
        local teleportReason
        local delegated = {}

        local player = {
            getUsername = function() return "smoke-player" end,
            setX = function(_, value)
                rawWrites[#rawWrites + 1] = { "setX", value }
            end,
            setY = function(_, value)
                rawWrites[#rawWrites + 1] = { "setY", value }
            end,
            setZ = function(_, value)
                rawWrites[#rawWrites + 1] = { "setZ", value }
            end,
        }

        Events = {
            OnClientCommand = {
                Add = function(handler) commandHandler = handler end,
            },
        }
        getSpecificPlayer = function() return nil end
        isServer = function() return true end
        sendServerCommand = function(target, module, command, payload)
            sent = { target = target, module = module, command = command, args = payload }
        end

        DTLive = {
            MOD_ID = "DTLive",
            SPAWN_COMMAND = "SpawnTrader",
        }
        DTCommon = {
            TraderService = {
                GetRecord = function(traderID)
                    if traderID ~= "dt_caravan_one" then return nil end
                    return { p = "merchant_one", l = "merchant_one" }
                end,
            },
        }
        PNC = {
            Registry = {
                Get = function(npcID)
                    if npcID == "merchant_one" then
                        return {
                            id = npcID, alive = true,
                            x = 1000, y = 2000, z = 0,
                        }
                    end
                    return nil
                end,
            },
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
            },
        }
        PsychopatzCore = {
            Teleport = {
                ToCoordinates = function(target, x, y, z, options)
                    teleportCalls[#teleportCalls + 1] = {
                        player = target, x = x, y = y, z = z, options = options,
                    }
                    if teleportResult == true then return true end
                    return false, teleportReason
                end,
            },
        }

        local function teleport()
            commandHandler("DTLive", "DebugTeleportTrader", player, {
                traderID = "dt_caravan_one",
            })
        end

        T.load("DTLive", "server", "DTLive/DTLive_Server.lua")
        T.truthy(commandHandler, "server command handler is registered")

        -- ---------------------------------------------------------------------------
        -- The fallback path uses the shared teleport exactly once.
        -- ---------------------------------------------------------------------------
        teleport()
        T.equal(#teleportCalls, 1, "shared teleport used for the trader fallback")
        T.equal(teleportCalls[1].player, player, "teleport targets the requesting player")
        T.equal(teleportCalls[1].x, 1001.5, "teleport offsets the leader in x")
        T.equal(teleportCalls[1].y, 2001.5, "teleport offsets the leader in y")
        T.equal(teleportCalls[1].z, 0, "teleport keeps the leader level")
        T.equal(#rawWrites, 0, "no direct player position write")
        T.equal(sent.command, "TraderDebugActionResult", "debug result command")
        T.equal(sent.args.accepted, true, "successful teleport is reported")
        T.equal(sent.args.reason, "teleported", "successful teleport reason")
        T.equal(sent.args.action, "teleport", "debug action identity")

        -- ---------------------------------------------------------------------------
        -- A refusal is surfaced, and never becomes a raw write.
        -- ---------------------------------------------------------------------------
        teleportResult = false
        teleportReason = "not_authorized"
        teleport()
        T.equal(#teleportCalls, 2, "refusal still went through the shared service")
        T.equal(sent.args.accepted, false, "refusal is reported as not accepted")
        T.equal(sent.args.reason, "not_authorized", "shared refusal reason propagates")
        T.equal(#rawWrites, 0, "refusal never falls back to a raw write")

        teleportReason = nil
        teleport()
        T.equal(sent.args.reason, "teleport_unavailable",
            "missing refusal reason is normalised")

        -- ---------------------------------------------------------------------------
        -- The Project Hoomans helper stays the preferred path.
        -- ---------------------------------------------------------------------------
        teleportResult = true
        PNC.ServerDebugCommandHandler = {
            Internal = {
                TeleportPlayerToRecord = function(target, npcID)
                    delegated[#delegated + 1] = { player = target, npcID = npcID }
                    return true
                end,
            },
        }
        local callsBefore = #teleportCalls
        teleport()
        T.equal(#delegated, 1, "PNC helper used when available")
        T.equal(delegated[1].player, player, "PNC helper receives the player")
        T.equal(delegated[1].npcID, "merchant_one", "PNC helper receives the leader id")
        T.equal(#teleportCalls, callsBefore, "shared teleport skipped when PNC handled it")
        T.equal(#rawWrites, 0, "delegation performs no raw write")

        PNC.ServerDebugCommandHandler.Internal.TeleportPlayerToRecord =
            function() return false end
        teleport()
        T.equal(#teleportCalls, callsBefore + 1,
            "shared teleport used when the PNC helper refuses")
        T.equal(#rawWrites, 0, "PNC refusal performs no raw write")

        -- ---------------------------------------------------------------------------
        -- With no teleport service at all the player must stay untouched.
        -- ---------------------------------------------------------------------------
        PNC.ServerDebugCommandHandler = nil
        PsychopatzCore = { Teleport = nil }
        package.loaded["PsychopatzCore/World/PsychopatzTeleport"] = nil
        local previousPreload =
            package.preload["PsychopatzCore/World/PsychopatzTeleport"]
        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = function()
            error("teleport service unavailable in test")
        end

        callsBefore = #teleportCalls
        teleport()
        T.equal(sent.args.accepted, false, "unavailable teleport service is reported")
        T.equal(sent.args.reason, "teleport_unavailable", "unavailable reason reported")
        T.equal(#teleportCalls, callsBefore, "no teleport was attempted")
        T.equal(#rawWrites, 0, "unavailable teleport service never mutates the player")

        package.preload["PsychopatzCore/World/PsychopatzTeleport"] = previousPreload
        PsychopatzCore = {
            Teleport = {
                ToCoordinates = function(target, x, y, z)
                    teleportCalls[#teleportCalls + 1] = {
                        player = target, x = x, y = y, z = z,
                    }
                    return true
                end,
            },
        }

        -- ---------------------------------------------------------------------------
        -- The pre-existing guards are unchanged.
        -- ---------------------------------------------------------------------------
        callsBefore = #teleportCalls
        commandHandler("DTLive", "DebugTeleportTrader", player, {
            traderID = "missing_trader",
        })
        T.equal(sent.args.reason, "trader_not_found", "unknown trader is rejected")
        T.equal(#teleportCalls, callsBefore, "unknown trader is never teleported")
        T.equal(#rawWrites, 0, "unknown trader performs no raw write")

        PNC.ServerCommandRouter.CanUseDebug = function() return false end
        commandHandler("DTLive", "DebugTeleportTrader", player, {
            traderID = "dt_caravan_one",
        })
        T.equal(sent.args.reason, "debug_denied", "debug gate still denies")
        T.equal(#teleportCalls, callsBefore, "denied caller is never teleported")
        T.equal(#rawWrites, 0, "denied caller performs no raw write")
    end)

    T.test("guard_conversation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local projection = {
            actorID = "actor:guard:conversation",
            displayName = "Caravan Guard",
            role = "guard",
            provider = "DTAbstract",
            providerState = "abstract",
            portrait = { actorID = "actor:guard:conversation", face = {} },
        }

        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(id)
                    return id == projection.actorID and projection or nil
                end,
                GetPortraitSpec = function(entry)
                    return entry == projection and projection.portrait or nil
                end,
            }
        end

        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:guard:conversation" then return nil end
                    return {
                        n = "Safe Passage Caravan",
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
        local spec, reason = Conversation.BuildSpec(
            "trader:guard:conversation",
            projection.actorID,
            { role = "guard" }
        )
        T.truthy(spec, reason)
        T.equal(spec.role, "guard", "guard role remains provider-neutral")
        local npcGreeting = spec.nodes and spec.nodes.landing and spec.nodes.landing.npc
        T.truthy(type(npcGreeting) == "string" and npcGreeting ~= "",
            "guards receive a composed landing greeting")
        T.falsy(string.find(tostring(npcGreeting), "DTCommon_Talk_", 1, true),
            "guard landing greeting never emits a raw DTCommon_Talk_* key")

        local landingChoices = type(spec.nodes.landing.choices) == "function"
            and spec.nodes.landing.choices(spec.context) or spec.nodes.landing.choices
        local choices = {}
        for _, choice in ipairs(landingChoices or {}) do
            choices[choice.id] = choice
        end
        T.falsy(choices["DT.trade"],
            "guards do not receive the trade action without trade capability")
        T.truthy(choices["DT.referral"],
            "guards receive the shared referral action")
        T.truthy(choices["DT.rumors"],
            "guards receive the shared rumors action")
        local refResponse = choices["DT.referral"].response
        if type(refResponse) == "function" then
            refResponse = refResponse()
        end
        T.contains(refResponse, "merchant",
            "guard referral action has a visible conversation response")

        print("dt_guard_conversation_smoke: PASS")
    end)

    T.test("guard_referral_client", function()
        -- uses shared kernel T
        local commandHandlers = {}
        local sentCommand
        local opened
        local queued
        local player = {}
        local view = {
            spec = {
                npcID = "guard_one",
                context = {
                    conversationLifecycleState = { token = "lease-guard-one" },
                },
            },
            session = {
                queueMessage = function(_, speaker, payload, metadata)
                    queued = { speaker = speaker, payload = payload, metadata = metadata }
                end,
            },
        }

        Events = {
            OnServerCommand = {
                Add = function(handler) commandHandlers[#commandHandlers + 1] = handler end,
            },
            OnFillWorldObjectContextMenu = { Add = function() end },
            OnGameStart = { Add = function() end },
        }
        DTCommon = {
            MOD_ID = "DTCommon",
            T = function(_, fallback) return fallback end,
            TraderService = {
                ForEach = function(callback)
                    callback("dt_caravan_one", {
                        p = "merchant_one", l = "merchant_one",
                        m = { "merchant_one", "guard_one", "guard_two" },
                    })
                end,
            },
            Client = {
                OpenTrader = function(traderID, options)
                    opened = { traderID = traderID, options = options }
                    return true
                end,
                Snapshots = {},
            },
        }
        PNC = {
            Const = {
                MODULE = "ProjectHoomans",
                CMD_CONVERSATION_OUTCOME = "ConversationOutcome",
            },
            Semantics = { DialogueInput = { ActiveView = view } },
        }
        PsychopatzCore = { Conversation = { instance = view } }
        DTLive = {
            MOD_ID = "DTLive",
            Client = {
                RequestTraderConversation = function(traderID, options)
                    opened = { traderID = traderID, options = options }
                    sentCommand = {
                        module = "DTLive",
                        command = "ConversationAccessRequest",
                        args = {
                            traderID = traderID,
                            mode = options.mode,
                            npcID = options.npcID,
                        },
                    }
                    return true, "access_requested"
                end,
            },
        }
        getSpecificPlayer = function() return player end
        sendClientCommand = function(current, module, command, args)
            sentCommand = { player = current, module = module, command = command, args = args }
        end

        T.load("DTLive", "client", "DTLive/DTLive_Context.lua")
        T.load("DTLive", "client", "DTLive/DTLive_Client.lua")
        DTLive.Client.BindTrader(
            "dt_caravan_one", "merchant_one",
            { "merchant_one", "guard_one", "guard_two" }
        )

        local function dispatch(module, command, args)
            for _, handler in ipairs(commandHandlers) do
                handler(module, command, args)
            end
        end

        dispatch("ProjectHoomans", "ConversationOutcome", {
            requestID = "choice-guard-one",
            success = true,
            npcID = "guard_one",
            choiceID = "trader_referral",
        })
        T.truthy(sentCommand, "guard trade requests a server referral")
        T.equal(sentCommand.module, "DTLive", "referral uses DT authority")
        T.equal(sentCommand.command, "TraderReferralRequest",
            "referral uses the dedicated command")
        T.equal(sentCommand.args.guardNPCID, "guard_one",
            "referral identifies the speaking guard")
        T.equal(sentCommand.args.traderID, "dt_caravan_one",
            "referral carries the mapped caravan")
        T.equal(sentCommand.args.choiceID, "trader_referral",
            "referral carries the dedicated guard choice")
        T.equal(sentCommand.args.conversationToken, "lease-guard-one",
            "referral carries the active Hoomans lease")

        dispatch("DTLive", "TraderReferral", {
            accepted = true,
            guardNPCID = "guard_one",
            traderID = "dt_caravan_one",
            merchantNPCID = "merchant_one",
            merchantName = "Rocco Patz",
            knowledgeLearned = true,
        })
        T.truthy(queued, "server referral is appended to Hoomans conversation")
        T.equal(queued.speaker, "npc", "referral is spoken by the guard")
        T.contains(queued.payload.text, "Rocco Patz",
            "referral contains the authoritative merchant name")
        T.equal(queued.metadata.knowledgeLearned, true,
            "referral preserves knowledge result metadata")

        sentCommand = nil
        queued = nil
        dispatch("ProjectHoomans", "ConversationOutcome", {
            requestID = "choice-merchant-one",
            success = true,
            npcID = "merchant_one",
            choiceID = "trade",
        })
        T.equal(sentCommand, nil,
            "superseded native merchant trade outcome was removed")
    end)

    T.test("guard_referral_server", function()
        -- uses shared kernel T
        local commandHandler
        local sent
        local snapshotSent
        local validated
        local discovered
        local allowValidation = true
        local player = {
            getUsername = function() return "smoke-player" end,
        }

        Events = {
            OnClientCommand = {
                Add = function(handler) commandHandler = handler end,
            },
        }
        getSpecificPlayer = function() return nil end
        isServer = function() return true end
        sendServerCommand = function(target, module, command, args)
            sent = { target = target, module = module, command = command, args = args }
        end
        DTLive = {
            MOD_ID = "DTLive",
            SPAWN_COMMAND = "SpawnTrader",
        }
        DTCommon = {
            TraderService = {
                ForEach = function(callback)
                    callback("dt_caravan_one", {
                        g = "faction-one",
                        p = "merchant_one",
                        l = "merchant_one",
                        m = { "merchant_one", "guard_one", "guard_two" },
                    })
                end,
                GetRecord = function(traderID)
                    return traderID == "dt_caravan_one" and {
                        p = "merchant_one", l = "merchant_one",
                        m = { "merchant_one", "guard_one", "guard_two" },
                    } or nil
                end,
            },
        }
        PNC = {
            Registry = {
                Get = function(npcID)
                    if npcID == "guard_one" then
                        return { id = npcID, alive = true }
                    end
                    if npcID == "merchant_one" then
                        return {
                            id = npcID,
                            identity = { displayName = "Rocco Patz" },
                        }
                    end
                    return nil
                end,
            },
            Identity = {
                GetCharacterSummary = function(record)
                    return { displayName = record and record.identity
                        and record.identity.displayName }
                end,
            },
            NPCKnowledgeAPI = {
                DiscloseRelatedForPlayer = function(target, sourceNPCID,
                    targetNPCID, options)
                    validated = {
                        player = target,
                        npcID = sourceNPCID,
                        targetNPCID = targetNPCID,
                        token = options.conversationToken,
                    }
                    if not allowValidation then return nil, "invalid_lease" end
                    discovered = {
                        player = target,
                        npcID = targetNPCID,
                        topicID = options.topicID,
                        origin = options.origin,
                        requestID = options.requestID,
                        conversationRequestID = options.conversationRequestID,
                        requiredChoiceID = options.requiredChoiceID,
                    }
                    return {
                        accepted = true,
                        revealed = { "identity.name" },
                        snapshot = { npcID = targetNPCID, revision = 1 },
                    }
                end,
            },
            Network = {
                SendNPCKnowledge = function(target, snapshot, reason)
                    snapshotSent = { target = target, snapshot = snapshot, reason = reason }
                end,
            },
            ServerCommandRouter = {
                CanUseDebug = function() return true end,
            },
        }

        T.load("DTLive", "server", "DTLive/DTLive_Server.lua")
        T.truthy(commandHandler, "server command handler is registered")

        commandHandler("DTLive", "TraderReferralRequest", player, {
            requestID = "choice-guard-one",
            guardNPCID = "guard_one",
            traderID = "dt_caravan_one",
            choiceID = "trader_referral",
            conversationToken = "lease-guard-one",
        })
        T.truthy(validated, "server validates the Hoomans conversation lease")
        T.equal(validated.npcID, "guard_one", "lease validates the speaking guard")
        T.equal(validated.targetNPCID, "merchant_one",
            "related knowledge targets the merchant")
        T.equal(validated.token, "lease-guard-one",
            "related knowledge carries the active lease")
        T.equal(discovered.npcID, "merchant_one",
            "knowledge discovery targets the merchant, not the guard")
        T.equal(discovered.topicID, "identity_name",
            "referral discovers only the merchant identity topic")
        T.equal(discovered.origin, "conversation",
            "referral uses the Hoomans conversation origin")
        T.equal(discovered.conversationRequestID, "choice-guard-one",
            "referral binds knowledge to the native conversation outcome")
        T.equal(discovered.requiredChoiceID, "trader_referral",
            "referral requires the native referral choice")
        T.equal(snapshotSent.snapshot.npcID, "merchant_one",
            "learned merchant snapshot is transported to the player")
        T.truthy(sent and sent.args.accepted, "referral response is accepted")
        T.equal(sent.args.merchantName, "Rocco Patz",
            "referral response uses the native NPC identity")
        T.equal(sent.args.knowledgeLearned, true,
            "referral response reports newly learned identity")

        local firstSent = sent
        commandHandler("DTLive", "TraderReferralRequest", player, {
            requestID = "choice-guard-one",
            guardNPCID = "guard_one",
            traderID = "dt_caravan_one",
            choiceID = "trader_referral",
            conversationToken = "lease-guard-one",
        })
        T.equal(sent, firstSent, "replayed referral request is bounded and ignored")

        allowValidation = false
        sent = nil
        commandHandler("DTLive", "TraderReferralRequest", player, {
            requestID = "choice-guard-two",
            guardNPCID = "guard_one",
            traderID = "dt_caravan_one",
            choiceID = "trader_referral",
            conversationToken = "expired-lease",
        })
        T.falsy(sent.args.accepted, "invalid Hoomans lease cannot disclose identity")
        T.equal(sent.args.reason, "invalid_lease",
            "invalid lease reason is returned to the client")
    end)

    T.test("npc_foundation_policy", function()
        -- uses shared kernel T
        local encoded = {}
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] = function()
            return {
                encodeItem = function(item, quantity)
                    return { fullType = item.fullType, quantity = quantity }
                end,
            }
        end

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {},
            TraderStock = {},
            TraderSupport = {},
        }
        DTCommon.TraderSupport.Bounded = function(value, maximum)
            value = tostring(value or "")
            return #value > maximum and string.sub(value, 1, maximum) or value
        end
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            return { fullType = fullType, quantity = quantity }
        end

        PsychopatzCore = {
            Actors = {
                Get = function(actorID)
                    if actorID ~= "npc:p7:merchant" then return nil end
                    return {
                        actorId = actorID,
                        social = {
                            relationships = {
                                ["player:user:alice"] = {
                                    approval = 100, respect = 100,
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

        MarketSense = {
            GetPriceDetails = function() return { price = 451 } end,
            GetPriceDetailsForInstance = function() return { price = 451 } end,
        }
        InventoryItemFactory = {
            CreateItem = function(fullType) return { fullType = fullType } end,
        }

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local Stock = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")

        -- Canonical policy normalization preserves canonical keys without retired aliases.
        local normalized = Policy.Normalize({
            actorID = "npc:p7:canonical",
            provider = "DTAbstract",
            providerState = "abstract",
        })
        T.equal(normalized.actorID, "npc:p7:canonical",
            "canonical actor key preserved")
        T.equal(normalized.provider, "DTAbstract",
            "canonical provider key preserved")
        T.equal(normalized.coreActorID, nil,
            "retired actor key must not appear in canonical policy")
        T.equal(normalized.coreProvider, nil,
            "retired provider key must not appear in canonical policy")

        local record = {
            b = 500,
            v = 1,
            ca = Policy.New({
                actorID = "npc:p7:merchant",
                relationshipPricing = true,
                restockIntervalHours = 24,
                restockItems = {
                    { fullType = "Base.Bandage", quantity = 3 },
                },
            }),
        }
        local player = {
            getUsername = function() return "alice" end,
        }
        local context = Policy.PriceContext(record, player)
        T.truthy(math.abs(context.relationshipModifier - 0.25) < 0.000001,
            "relationship price modifier is capped")
        local buy = Stock.Quote("Base.Bandage", DTCommon.OP_BUY, nil, context)
        local sell = Stock.Quote("Base.Bandage", DTCommon.OP_SELL, nil, context)
        T.equal(buy.unitPrice, 338, "friendly relationship lowers buy price")
        T.equal(sell.unitPrice, 281, "friendly relationship raises sell price")

        local available = Policy.IsAvailable(record)
        T.truthy(available, "available Core merchant policy")
        local unavailable = Policy.SetAvailable(record, false, "journey")
        T.equal(unavailable.available, false, "merchant availability state")
        local availableAgain = Policy.SetAvailable(record, true)
        T.truthy(availableAgain.available, "merchant availability restored")

        local stock = { records = {} }
        function stock:add(item)
            self.records[#self.records + 1] = item
            return true
        end
        DTCommon.StockGenerator = {
            GenerateCandidates = function()
                return { { fullType = "Base.Bandage", quantity = 3 } }
            end,
        }
        DTCommon.TraderRestock = T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderRestock.lua")
        local restocked, restockReason = Policy.Restock(record, stock, {
            authority = "server",
            atSettlement = true,
            settlementID = "community_p7",
            earned = true,
            now = 24,
        })
        T.truthy(restocked, restockReason)
        T.equal(restocked.added, 3, "living restock adds StockGenerator stock")
        T.equal(#stock.records, 1, "restock uses DT stock only")
        T.equal(record.ca.restock.nextAt, 48, "restock cooldown persists")
        local notDue, notDueReason = Policy.Restock(record, stock, {
            authority = "server", atSettlement = true,
            settlementID = "community_p7", earned = true, now = 30,
        })
        T.equal(notDue, nil, "restock cooldown enforced")
        T.equal(notDueReason, "restock_not_due", "restock cooldown reason")

        local visit, visitReason = Policy.MarkVisit(record, {
            authority = "server", atSettlement = true, now = 48,
            settlementID = "community_p7",
            visitID = "journey:p7:arrival",
        })
        T.truthy(visit, visitReason)
        T.equal(visit.visitCount, 1, "settlement visit recorded")
        local duplicate, duplicateReason = Policy.MarkVisit(record, {
            authority = "server", atSettlement = true, now = 48,
            settlementID = "community_p7",
            visitID = "journey:p7:arrival",
        })
        T.equal(duplicate, nil, "arrival visit applied once")
        T.equal(duplicateReason, "duplicate_visit", "arrival visit dedupe reason")
    end)

    T.test("npc_foundation_service", function()
        -- uses shared kernel T
        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return {} end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] =
            function() return {} end

        local stock = { records = {} }
        function stock:add(item)
            self.records[#self.records + 1] = item
            return true
        end

        local record = {
            s = "AWAY",
            v = 1,
            b = 500,
            ca = {
                actorID = "npc:p7:service",
                restockItems = {
                    { fullType = "Base.Bandage", quantity = 2 },
                },
            },
        }
        local touched = 0
        DTCommon = {
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
            Storage = {
                IsAuthority = function() return true end,
                LoadInventory = function() return stock end,
                SaveInventory = function() return true end,
                Touch = function() touched = touched + 1 end,
                Transmit = function() end,
            },
            TraderStock = {
                EncodeItem = function(fullType, quantity)
                    return { fullType = fullType, quantity = quantity }
                end,
                SaveAndTransmit = function() end,
            },
            TraderSupport = {},
            TraderService = {},
            DEFAULT_STOCK = {},
            StockGenerator = {
                GenerateCandidates = function()
                    return { { fullType = "Base.Bandage", quantity = 2 } }
                end,
            },
        }
        DTCommon.TraderRestock = T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderRestock.lua")
        DTCommon.TraderSupport.Bounded = function(value, maximum)
            value = tostring(value or "")
            return #value > maximum and string.sub(value, 1, maximum) or value
        end

        PsychopatzCore = {}
        T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        local Service = DTCommon.TraderService
        Service.GetRecord = function() return record end
        PsychopatzCore.Actors = {
            Get = function(actorID)
                return { actorId = actorID, identity = {}, appearance = {}, world = {} }
            end,
        }

        local bound, bindReason = Service.BindActor("trader:p7", "npc:p7:service", {
            restockItems = { { fullType = "Base.Bandage", quantity = 2 } },
        })
        T.truthy(bound, bindReason)
        T.equal(record.ca.provider, "PsychopatzCore", "default generic Core provider")
        local leaseBound, leaseReason = Service.SetProviderLease("trader:p7", {
            provider = "DTLive",
            state = "abstract",
            leaseID = "lease:npc:p7:service",
            revision = 4,
        })
        T.truthy(leaseBound, leaseReason)
        T.equal(record.ca.provider, "DTLive", "provider lease provider")
        T.equal(record.ca.providerLeaseID, "lease:npc:p7:service",
            "provider lease id")
        local visit, visitReason = Service.MarkSettlementVisit("trader:p7", {
            authority = "server",
            atSettlement = true,
            settlementID = "community_p7",
            earned = true,
            restock = true,
            now = 24,
            visitID = "journey:p7:service",
        })
        T.truthy(visit, visitReason)
        T.equal(record.s, "READY", "settlement visit makes merchant available")
        T.equal(#stock.records, 1, "service restock adds DT stock")
        T.equal(record.v, 2, "restock advances stock version")
        T.equal(visit.visitCount, 1, "service records one settlement visit")
        T.truthy(touched > 0, "service persists policy visit")

        local exchangeCalls = 0
        DTCommon.SettlementExchange = {
            Execute = function(traderID, settlementID, options)
                exchangeCalls = exchangeCalls + 1
                T.equal(traderID, "trader:p7", "service forwards exchange trader")
                T.equal(settlementID, "community_p7",
                    "service forwards exchange settlement")
                T.equal(options.exchange, true, "service forwards exchange intent")
                return { changed = true, stockVersion = record.v, marketRevision = 1 }
            end,
        }
        local exchangeVisit, exchangeVisitReason = Service.MarkSettlementVisit(
            "trader:p7", {
                authority = "server",
                atSettlement = true,
                settlementID = "community_p7",
                exchange = true,
                visitID = "journey:p7:exchange",
                now = 48,
            })
        T.truthy(exchangeVisit, exchangeVisitReason)
        T.truthy(exchangeVisit.exchange, "service returns the exchange result")
        T.equal(exchangeCalls, 1, "service executes one settlement exchange")
        local duplicateExchange, duplicateExchangeReason =
            Service.MarkSettlementVisit("trader:p7", {
                authority = "server",
                atSettlement = true,
                settlementID = "community_p7",
                exchange = true,
                visitID = "journey:p7:exchange",
                now = 48,
            })
        T.equal(duplicateExchange, nil, "duplicate exchange visit is rejected")
        T.equal(duplicateExchangeReason, "duplicate_visit",
            "duplicate exchange visit has a stable reason")
        DTCommon.SettlementExchange.Execute = function()
            return nil, "exchange_failed"
        end
        record.s = "AWAY"
        local failedExchange, failedExchangeReason = Service.MarkSettlementVisit(
            "trader:p7", {
                authority = "server",
                atSettlement = true,
                settlementID = "community_p7",
                exchange = true,
                visitID = "journey:p7:failed-exchange",
                now = 72,
            })
        T.equal(failedExchange, nil, "failed exchange is rejected")
        T.equal(failedExchangeReason, "exchange_failed",
            "exchange failure reason is preserved")
        T.equal(record.s, "AWAY", "failed exchange restores trader status")

        local duplicate, duplicateReason = Service.MarkSettlementVisit("trader:p7", {
            authority = "server", atSettlement = true, earned = true,
            settlementID = "community_p7",
            visitID = "journey:p7:service", now = 24,
        })
        T.equal(duplicate, nil, "service rejects duplicate arrival")
        T.equal(duplicateReason, "duplicate_visit", "service arrival dedupe reason")

        local available, availabilityReason = Service.SetActorAvailability(
            "trader:p7", false, "journey")
        T.truthy(available, availabilityReason)
        local unavailable, unavailableReason = Service.Snapshot("trader:p7", {
            getUsername = function() return "alice" end,
        })
        T.equal(unavailable, nil, "unavailable Core merchant snapshot rejected")
        T.equal(unavailableReason, "journey", "availability reason preserved")
    end)

    T.test("npc_provider_adapter", function()
        -- uses shared kernel T
        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;"
            .. coreRepository
            .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = Actors.Inventory

        local function firstInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            local items = ledger:List()
            T.truthy(items[1], "inventory item required")
            return items[1].itemId
        end

        local core = { Actors = Actors }
        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "npc:p8:dt-adapter",
            identitySeed = "p8-dt-adapter-seed",
            world = { position = { x = 20, y = 21, z = 0 } },
        })
        T.truthy(actor, actorReason)

        DTAbstract = {}
        local abstract = dofile(T.repository
            .. "/Contents/mods/DTAbstract/" .. T.runtime("DTAbstract") .. "/media/lua/shared/DTAbstract/"
            .. "DTAbstract_CoreProvider.lua")
        local acquired, acquireReason = abstract.Acquire(actor, core, {
            owner = "radio:provider",
            now = 1,
        })
        T.truthy(acquired, acquireReason)
        T.equal(acquired.providerLease.provider, "DTAbstract",
            "DTAbstract lease provider")
        local abstractProjection, projectionReason = abstract.Project(acquired, core)
        T.truthy(abstractProjection, projectionReason)
        T.equal(abstractProjection.identity.identitySeed,
            acquired.identity.identitySeed, "DTAbstract identity projection")
        local forbiddenBody, forbiddenReason =
            abstract.Materialize(acquired, core, {
                owner = "radio:provider",
                now = 1.5,
            })
        T.equal(forbiddenBody, nil,
            "DTAbstract must never create an in-provider body")
        T.equal(forbiddenReason,
            "abstract_provider_permanently_abstract",
            "DTAbstract materialization rejection reason")
        local released, releaseReason = abstract.Release(acquired, core, {
            owner = "radio:provider",
            now = 2,
        })
        T.truthy(released, releaseReason)

        DTLive = {}
        local hoomans = T.load(
            "DTLive", "shared", "DTLive/DTLive_CoreProvider.lua")
        local hoomansActor, hoomansReason = hoomans.Acquire(released, core, {
            owner = "hoomans:body",
            now = 3,
        })
        T.truthy(hoomansActor, hoomansReason)
        local applied = false
        local materialized, materializeReason = hoomans.Materialize(
            hoomansActor, core, {
                owner = "hoomans:body",
                now = 4,
                bodyFactory = function(projection)
                    return "body:p8:dt", { projection = projection }
                end,
                applyProjection = function(body, projection)
                    applied = body.projection.identity.identitySeed
                        == projection.identity.identitySeed
                        and firstInventoryItemID(
                            body.projection.personalInventory)
                            == firstInventoryItemID(projection.personalInventory)
                    return applied
                end,
            }
        )
        T.truthy(materialized, materializeReason)
        T.equal(materialized.bodyID, "body:p8:dt", "DTLive body id")
        T.truthy(applied, "DTLive applies canonical appearance and inventory")
        T.equal(materialized.actor.providerLease.state, "materialized",
            "DTLive materialized lease")

        local persisted = false
        local destroyed = false
        local dematerialized, dematerializeReason = hoomans.Dematerialize(
            materialized.actor, core, {
                owner = "hoomans:body",
                body = materialized.body,
                now = 5,
                persist = function(projection)
                    persisted = projection.social ~= nil
                        and projection.world ~= nil
                    return persisted
                end,
                cleanup = function(body)
                    destroyed = body == materialized.body
                end,
            }
        )
        T.truthy(dematerialized, dematerializeReason)
        T.truthy(persisted, "DTLive persists social and world state")
        T.truthy(destroyed, "DTLive releases one body")
        T.equal(dematerialized.actor.providerLease.state, "abstract",
            "DTLive dematerialized lease")

        print("dt_npc_provider_adapter_smoke: PASS")
    end)

    T.test("shared_trader_conversation_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local opened
        local projections = {
            ["actor:abstract:conversation"] = {
                actorID = "actor:abstract:conversation",
                displayName = "Abstract Ada",
                provider = "DTAbstract",
                providerState = "abstract",
                factionPresentation = { factionID = "faction:one", glyph = "A" },
                portrait = { actorID = "actor:abstract:conversation", face = {} },
            },
            ["actor:physical:conversation"] = {
                actorID = "actor:physical:conversation",
                displayName = "Physical Bea",
                provider = "DTLive",
                providerState = "materialized",
                factionPresentation = { factionID = "faction:two", glyph = "B" },
                portrait = { actorID = "actor:physical:conversation", face = {} },
            },
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return {
                GetActor = function(id) return projections[id] end,
                GetPortraitSpec = function(entry) return entry.portrait end,
            }
        end
        PsychopatzCore = {
            Conversation = {
                Open = function(spec)
                    opened = spec
                    return spec
                end,
            },
        }
        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id == "trader:abstract:conversation" then
                        return { n = "Abstract Ada", ca = {
                            actorID = "actor:abstract:conversation",
                            provider = "DTAbstract",
                            providerState = "abstract",
                        } }
                    end
                    if id == "trader:physical:conversation" then
                        return { n = "Physical Bea", ca = {
                            actorID = "actor:physical:conversation",
                            provider = "DTLive",
                            providerState = "materialized",
                        } }
                    end
                end,
            },
            Client = { OpenTrader = function() return true end },
        }

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )
        T.truthy(Conversation, "shared trader conversation module is missing")

        local abstract = assert(Conversation.BuildSpec(
            "trader:abstract:conversation", "actor:abstract:conversation", {}))
        local physical = assert(Conversation.BuildSpec(
            "trader:physical:conversation", "actor:physical:conversation", {}))
        T.equal(abstract.namespace, physical.namespace,
            "provider-specific trader conversation namespaces remain")
        local absChoices = type(abstract.nodes.landing.choices) == "function"
            and abstract.nodes.landing.choices(abstract.context) or abstract.nodes.landing.choices
        local physChoices = type(physical.nodes.landing.choices) == "function"
            and physical.nodes.landing.choices(physical.context) or physical.nodes.landing.choices
        T.equal(absChoices[1].id,
            physChoices[1].id,
            "providers do not share the same trader content definition")
        T.falsy(abstract.context.abstractOnly,
            "shared trader content still carries abstract-only policy")
        T.falsy(physical.context.abstractOnly,
            "physical trader content unexpectedly carries abstract-only policy")

        assert(Conversation.Open(
            "trader:physical:conversation", "actor:physical:conversation", {}))
        T.equal(opened.context.provider, "DTLive",
            "shared open path lost physical provider context")

        -- Regression: trader conversation recognizes player self-introductions ("im psycho")
        -- instead of falling back to "Tell me what you need from the road."
        local service = assert(physical.actorConversation.createService({}))
        local introResult = assert(service:Submit("im psycho", physical.actorConversation.buildContext(), {}))
        local introPart = introResult and introResult.parts and introResult.parts[1]
        T.truthy(introPart and introPart.decision, "self-intro produces a trader decision")
        T.equal(introPart.decision.branch, "PLAYER_INTRODUCED",
            "self-intro routes to PLAYER_INTRODUCED instead of TRADER_UNHANDLED")
        T.truthy(string.find(tostring(introPart.decision.response and introPart.decision.response.text or ""), "Psycho", 1, true),
            "self-intro reply addresses player by introduced name")

        print("dt_shared_trader_conversation_parity_smoke: PASS")
    end)

    T.test("shared_trader_manager", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local commands = {}
        local player = {}
        getSpecificPlayer = function() return player end
        sendClientCommand = function(current, module, command, args)
            commands[#commands + 1] = {
                player = current, module = module, command = command, args = args,
            }
        end

        local rows = {
            {
                traderID = "trader:manager:one",
                actorID = "actor:manager:one",
                provider = "DTAbstract",
                displayName = "Abstract Trader",
                position = { x = 10, y = 20, z = 0 },
            },
            {
                traderID = "trader:manager:two",
                actorID = "actor:manager:two",
                provider = "DTLive",
                displayName = "Physical Trader",
                position = { x = 30, y = 40, z = 0 },
            },
            {
                traderID = "trader:manager:one",
                actorID = "actor:manager:guard",
                provider = "DTAbstract",
                displayName = "Abstract Guard",
                talkAvailable = true,
                tradeAvailable = false,
                position = { x = 11, y = 21, z = 0 },
            },
        }

        DTCommon = {
            TraderPresentation = {
                ListTraderViews = function() return rows end,
            },
        }
        local tools = {}
        PsychopatzCore = {
            Debug = { CanUse = function() return true end },
            DebugHub = {
                RegisterTool = function(definition)
                    tools[definition.id] = definition
                    return true
                end,
            },
        }

        local calls = {}
        local Manager = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderManager.lua"
        )
        T.truthy(Manager, "shared trader manager did not load")
        T.truthy(tools["dtcommon.traderManager"],
            "shared trader manager did not register one Core Debug Hub tool")
        T.equal(#Manager.ListTraders(true), 3,
            "shared trader manager did not use one model for both providers")

        Manager.RegisterProvider("DTAbstract", {
            action = function(action, row)
                calls[#calls + 1] = { action = action, row = row }
                return true
            end,
        })
        Manager.RegisterProvider("DTLive", {
            action = function(action, row)
                calls[#calls + 1] = { action = action, row = row }
                return true
            end,
        })

        T.truthy(Manager.Action("talk", "trader:manager:one"),
            "shared manager did not dispatch abstract Talk")
        T.truthy(Manager.Action("talk", "trader:manager:two"),
            "shared manager did not dispatch physical Talk")
        T.equal(calls[1].row.actorID, "actor:manager:one",
            "abstract manager action lost actor identity")
        T.equal(calls[2].row.actorID, "actor:manager:two",
            "physical manager action lost actor identity")

        T.truthy(Manager.Request("talk", "trader:manager:one", {
            actorID = "actor:manager:guard",
        }), "shared manager did not dispatch guard Talk")
        T.equal(calls[3].row.actorID, "actor:manager:guard",
            "shared manager Talk collapsed a guard onto the trader leader")

        print("dt_shared_trader_manager_smoke: PASS")
    end)
end)

return T.finish("traders_roster.trader_roster_service_core")
