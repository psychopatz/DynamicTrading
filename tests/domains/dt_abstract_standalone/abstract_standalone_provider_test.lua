-- Consolidated DynamicTrading domain test suite: dt_abstract_standalone/abstract_standalone_provider (9 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("dt_abstract_standalone.abstract_standalone_provider", function()
    T.test("abstract_debug_hub", function()
        -- uses shared kernel T
        T.addPackagePaths()

        -- Minimal native UI surface for production Debug Manager construction.
        ISPanel = {}
        function ISPanel:derive()
            local child = {}
            setmetatable(child, { __index = self })
            child.__index = child
            return child
        end
        function ISPanel:new(x, y, width, height)
            local panel = {
                x = x, y = y, width = width, height = height,
                children = {}, visible = true,
            }
            setmetatable(panel, { __index = self })
            return panel
        end
        function ISPanel:initialise() end
        function ISPanel:createChildren() end
        function ISPanel:instantiate() self:createChildren() end
        function ISPanel:addChild(child) self.children[#self.children + 1] = child end
        function ISPanel:addToUIManager() end
        function ISPanel:removeFromUIManager() end
        function ISPanel:bringToTop() end
        function ISPanel:setVisible(value) self.visible = value end
        function ISPanel:drawRect() end
        function ISPanel:drawRectBorder() end
        function ISPanel:drawText() end
        function ISPanel:prerender() end

        ISButton = {}
        function ISButton:new(x, y, width, height, title, target, onclick)
            local button = {
                x = x, y = y, width = width, height = height,
                title = title, target = target, onclick = onclick,
                visible = true, enable = true,
            }
            setmetatable(button, { __index = self })
            return button
        end
        function ISButton:initialise() end
        function ISButton:instantiate() end
        function ISButton:setY(v) self.y = v end
        function ISButton:setVisible(v) self.visible = v end
        function ISButton:setTitle(v) self.title = v end
        function ISButton:setEnable(v) self.enable = v end

        package.preload["ISUI/ISPanel"] = function() return ISPanel end
        package.preload["ISUI/ISButton"] = function() return ISButton end

        local shownMap = nil
        ISWorldMap = {
            ShowWorldMap = function(playerNum, x, y, zoom)
                shownMap = { playerNum = playerNum, x = x, y = y, zoom = zoom }
            end,
        }
        package.preload["ISUI/Maps/ISWorldMap"] = function() return ISWorldMap end

        local debugTalkOpened

        local serverHandlers = {}
        Events = {
            OnServerCommand = {
                Add = function(callback) serverHandlers[#serverHandlers + 1] = callback end,
            },
            OnGameStart = { Add = function() end },
            OnCreatePlayer = { Add = function() end },
        }

        local player = {
            getX = function() return 100 end,
            getY = function() return 200 end,
            getZ = function() return 0 end,
        }
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        getCore = function()
            return {
                getScreenWidth = function() return 1280 end,
                getScreenHeight = function() return 720 end,
            }
        end

        local commands = {}
        sendClientCommand = function(current, module, command, args)
            commands[#commands + 1] = {
                player = current, module = module, command = command, args = args or {},
            }
        end

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Projection = Actors.Projection
        local authority = Actors.NewRegistry()
        local clientStore = Projection.NewStore()
        Projection.ClientStore = clientStore

        local registeredTools = {}
        local notices = {}
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.Debug = { CanUse = function() return true end }
        PsychopatzCore.DebugHub = {
            RegisterTool = function(tool)
                registeredTools[tool.id] = tool
                return true
            end,
        }
        PsychopatzCore.ActorNotifications = {
            Show = function(definition)
                notices[#notices + 1] = definition
                return true
            end,
        }
        package.preload["PsychopatzCore/00_PsychopatzCore_Init"] =
            function() return PsychopatzCore end

        DTCommon = DTCommon or {}
        local traderStore = { t = {} }
        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.TraderService = {
            ForEach = function(callback)
                for id, record in pairs(traderStore.t) do callback(id, record) end
            end,
            GetRecord = function(id) return traderStore.t[id] end,
        }
        DTCommon.TraderConversation = {
            Open = function(traderID, actorID, options)
                debugTalkOpened = {
                    traderID = traderID,
                    actorID = actorID,
                    options = options,
                }
                return {
                    traderID = traderID,
                    actorID = actorID,
                }
            end,
        }

        local actor = assert(authority:Create({
            actorId = "actor:debug:1",
            identitySeed = "debug-seed",
            world = { position = { x = 100, y = 200, z = 0 } },
        }))
        local acquired = assert(Actors.Provider.Acquire(actor, {
            provider = "DTAbstract",
            owner = "test",
            authority = "server",
            now = 0,
        }))
        assert(authority:Commit(
            actor.actorId, { providerLease = acquired.providerLease }, actor.revision))

        local entry = assert(Projection.ProjectActor(
            authority:Get(actor.actorId), 0, {
                sourceID = "DTAbstract",
                provider = "DTAbstract",
                providerState = "abstract",
            }))
        assert(clientStore:ApplySnapshot({
            schema = Projection.SCHEMA,
            schemaVersion = Projection.SCHEMA_VERSION,
            sourceID = "DTAbstract",
            snapshotRevision = 1,
            entries = { entry },
        }))

        traderStore.t["trader:debug:1"] = {
            n = "Inspected Trader",
            s = "READY",
            b = 750,
            v = 2,
            ca = Policy.New({
                actorID = actor.actorId,
                provider = "DTAbstract",
                providerState = "abstract",
                homeSettlementID = "settlement:muldraugh",
                currentSettlementID = "settlement:muldraugh",
            }),
        }

        DTAbstract = {}
        local DebugHub = T.load(
            "DTAbstract", "client", "DTAbstract/UI/DTAbstract_DebugHub.lua")
        T.truthy(DebugHub, "DebugHub loaded")

        local tool = registeredTools["dtcommon.traderManager"]
        T.truthy(tool, "shared Trader Manager registered")
        T.truthy(tool.available(), "debug tool unavailable")

        -- Registration must open a real production manager window.
        local window = tool.action()
        T.truthy(window, "Debug Hub action did not return manager window")
        T.truthy(DTCommon.TraderManager.instance == window,
            "manager instance was not retained")
        T.truthy(window.refreshButton and window.spawnNearButton
            and window.spawnAtButton and window.tickButton,
            "manager controls were not constructed")
        T.truthy(window.rows and window.rows[1] and window.rows[1].talk,
            "manager row did not construct the debug Talk button")

        local list = DebugHub.ListTraders()
        T.equal(#list, 1, "one synchronized trader listed")
        T.equal(list[1].actorID, "actor:debug:1", "actor ID mismatch")
        T.equal(list[1].position.x, 100, "client projection X mismatch")
        T.equal(list[1].provider, "DTAbstract", "provider mismatch")

        local located, locatedPos = DebugHub.LocateOnMap("trader:debug:1")
        T.truthy(located and locatedPos, "Locate on Map failed")
        T.truthy(shownMap, "Locate on Map did not open production map API")
        T.equal(shownMap.x, 100, "Locate on Map did not center X")
        T.equal(shownMap.y, 200, "Locate on Map did not center Y")

        commands = {}
        T.truthy(DebugHub.SpawnNear({ displayName = "Near" }))
        T.equal(commands[1].player, player, "debug command omitted local player")
        T.equal(commands[1].module, "DTCommon", "wrong module")
        T.equal(commands[1].command, "DebugSpawnTrader",
            "spawn-near did not use shared DTCommon debug command")
        T.equal(commands[1].args.x, 125, "spawn-near X mismatch")
        T.equal(commands[1].args.y, 200, "spawn-near Y mismatch")

        commands = {}
        T.truthy(DebugHub.SpawnAt(321, 654, 0))
        T.equal(commands[1].module, "DTCommon", "SpawnAt wrong module")
        T.equal(commands[1].command, "DebugSpawnTrader",
            "SpawnAt did not use shared DTCommon debug command")
        T.equal(commands[1].args.x, 321, "SpawnAt X lost")
        T.equal(commands[1].args.y, 654, "SpawnAt Y lost")

        commands = {}
        T.truthy(DebugHub.OpenDebugTalk("trader:debug:1"),
            "debug Talk action was rejected")
        T.equal(debugTalkOpened, nil,
            "debug Talk opened before the server authorized the Core conversation")
        T.equal(commands[1].module, "DTAbstract",
            "debug Talk used the wrong command module")
        T.equal(commands[1].command, "ConversationAccessRequest",
            "debug Talk did not use the shared Core access bridge")
        T.equal(commands[1].args.traderID, "trader:debug:1",
            "debug Talk command lost trader identity")
        T.equal(commands[1].args.mode, "debug",
            "debug Talk did not identify debug authorization mode")

        for _, callback in ipairs(serverHandlers) do
            callback("DTAbstract", "ConversationAccessResult", {
                accepted = true,
                reason = "core_conversation_authorized",
                traderID = "trader:debug:1",
                actorID = "actor:debug:1",
                mode = "debug",
            })
        end
        T.truthy(debugTalkOpened,
            "debug Talk did not open the Core conversation")
        T.equal(debugTalkOpened.traderID, "trader:debug:1",
            "debug Talk lost trader identity")
        T.equal(debugTalkOpened.actorID, "actor:debug:1",
            "debug Talk lost canonical Core actor identity")
        T.equal(debugTalkOpened.options.mode, "debug",
            "debug Talk lost authorization mode")

        -- Server result must be received and presented distinctly from gameplay notice.
        for _, callback in ipairs(serverHandlers) do
            callback("DTCommon", "TraderDebugSpawnResult", {
                accepted = true,
                reason = "spawned",
                traderID = "trader:debug:2",
                actorID = "actor:debug:2",
            })
        end
        T.truthy(DebugHub.LastResult
            and DebugHub.LastResult.action == "spawn",
            "shared debug result receiver did not run")
        T.contains(window.notice, "spawn", "manager did not show shared spawn result")
        window:close()
        T.falsy(DTCommon.TraderManager.instance,
            "manager did not close cleanly")
    end)

    T.test("abstract_hybrid_handoff", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = Actors.World
        local actorRegistry = Actors.NewRegistry()

        local storeData = { t = {} }
        local touched = 0

        DTCommon = DTCommon or {}
        DTCommon.STATUS_READY = "READY"
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            GetData = function() return storeData end,
            Touch = function() touched = touched + 1 end,
            Transmit = function() end,
        }
        DTCommon.TraderStock = {
            SaveAndTransmit = function() end,
        }

        local Policy = T.load("DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.TraderService = {
            ForEach = function(callback)
                for id, record in pairs(storeData.t) do
                    callback(id, record)
                end
            end,
            GetRecord = function(id) return storeData.t[id] end,
            SetProviderLease = function(traderID, lease)
                local record = storeData.t[traderID]
                if not record then return nil, "trader_not_found" end
                record.ca = record.ca or Policy.New({ actorID = lease.actorID })
                record.ca.provider = lease.provider
                record.ca.providerState = lease.state
                record.ca.providerLeaseID = lease.leaseID
                record.ca.providerRevision = lease.revision
                record.ca.providerBodyID = lease.bodyID
                return record.ca
            end,
        }

        DTAbstract = DTAbstract or {}
        local abstract = T.load("DTAbstract", "shared", "DTAbstract/DTAbstract_CoreProvider.lua")
        local hoomans = T.load("DTLive", "shared", "DTLive/DTLive_CoreProvider.lua")

        local core = { Actors = Actors }

        -- ---------------------------------------------------------------------------
        -- 1. Create canonical Core actor and bind with DT trader record
        -- ---------------------------------------------------------------------------
        local actorID = "actor:dt:hybrid:1"
        local traderID = "trader:dt:hybrid:1"

        local actor, actorReason = actorRegistry:Create({
            actorId = actorID,
            identitySeed = "hybrid-seed-1",
            world = { position = { x = 10000, y = 10000, z = 0 } },
        })
        T.truthy(actor, actorReason)

        local acquired, acqReason = abstract.Acquire(actor, core, {
            owner = "abstract:lifecycle",
            now = 0,
        })
        T.truthy(acquired, acqReason)
        T.equal(acquired.providerLease.provider, "DTAbstract", "initial provider is DTAbstract")
        T.equal(acquired.providerLease.state, "abstract", "initial provider state is abstract")

        actorRegistry:Commit(actorID, acquired, actor.revision)

        local traderRecord = {
            n = "Hybrid Trader",
            s = "READY",
            b = 1500,
            v = 3,
            ca = Policy.New({
                actorID = actorID,
                provider = "DTAbstract",
                providerState = "abstract",
                homeSettlementID = "settlement:muldraugh",
                currentSettlementID = "settlement:muldraugh",
            }),
        }
        storeData.t[traderID] = traderRecord

        -- ---------------------------------------------------------------------------
        -- 2. Handoff to physical provider (DTLive)
        -- ---------------------------------------------------------------------------
        local currentActor = actorRegistry:Get(actorID)
        local released, relReason = abstract.Release(currentActor, core, {
            owner = "abstract:lifecycle",
            expectedRevision = currentActor.providerLease.revision,
            now = 1,
        })
        T.truthy(released, relReason)
        currentActor = actorRegistry:Commit(actorID, released, currentActor.revision)

        local hoomansAcquired, hAcqReason = hoomans.Acquire(currentActor, core, {
            owner = "hoomans:body",
            expectedRevision = currentActor.providerLease.revision,
            now = 2,
        })
        T.truthy(hoomansAcquired, hAcqReason)
        currentActor = actorRegistry:Commit(actorID, hoomansAcquired, currentActor.revision)

        local bodyCount = 0
        local materialized, matReason = hoomans.Materialize(currentActor, core, {
            owner = "hoomans:body",
            expectedRevision = currentActor.providerLease.revision,
            now = 3,
            bodyFactory = function()
                bodyCount = bodyCount + 1
                return "body:hybrid:1", { id = "body:hybrid:1" }
            end,
            applyProjection = function() return true end,
        })
        T.truthy(materialized, matReason)
        currentActor = actorRegistry:Commit(actorID, materialized.actor, currentActor.revision)
        T.equal(bodyCount, 1, "exactly one physical body exists")
        T.equal(currentActor.providerLease.provider, "DTLive", "current provider is DTLive")
        T.equal(currentActor.providerLease.state, "materialized", "current state is materialized")

        -- Sync DT trader record
        DTCommon.TraderService.SetProviderLease(traderID, currentActor.providerLease)
        traderRecord.p = materialized.bodyID
        T.equal(traderRecord.ca.actorID, actorID, "same canonical actor ID preserved")
        T.equal(traderRecord.ca.provider, "DTLive", "provider updated to DTLive")
        T.equal(traderRecord.b, 1500, "merchant budget preserved untouched")
        T.equal(traderRecord.v, 3, "merchant stock version preserved untouched")

        -- ---------------------------------------------------------------------------
        -- 3. Dematerialize and return to DTAbstract
        -- ---------------------------------------------------------------------------
        local dematerialized, demReason = hoomans.Dematerialize(currentActor, core, {
            owner = "hoomans:body",
            expectedRevision = currentActor.providerLease.revision,
            body = materialized.body,
            bodyID = materialized.bodyID,
            now = 4,
            cleanup = function() bodyCount = bodyCount - 1 end,
            persist = function(proj) return true end,
        })
        T.truthy(dematerialized, demReason)
        currentActor = actorRegistry:Commit(actorID, dematerialized.actor, currentActor.revision)
        T.equal(bodyCount, 0, "body cleanly destroyed on dematerialize")

        local hoomansReleased, hRelReason = hoomans.Release(currentActor, core, {
            owner = "hoomans:body",
            expectedRevision = currentActor.providerLease.revision,
            now = 5,
        })
        T.truthy(hoomansReleased, hRelReason)
        currentActor = actorRegistry:Commit(actorID, hoomansReleased, currentActor.revision)

        local abstractResumed, absReason = abstract.Acquire(currentActor, core, {
            owner = "abstract:lifecycle",
            expectedRevision = currentActor.providerLease.revision,
            now = 6,
        })
        T.truthy(abstractResumed, absReason)
        currentActor = actorRegistry:Commit(actorID, abstractResumed, currentActor.revision)

        DTCommon.TraderService.SetProviderLease(traderID, currentActor.providerLease)
        traderRecord.p = nil
        T.equal(currentActor.providerLease.provider, "DTAbstract", "provider returned to DTAbstract")
        T.equal(currentActor.providerLease.state, "abstract", "state returned to abstract")
        T.equal(traderRecord.ca.actorID, actorID, "actor ID preserved")
        T.equal(traderRecord.b, 1500, "budget unchanged")
        T.equal(traderRecord.v, 3, "stock version unchanged")

        -- ---------------------------------------------------------------------------
        -- 4. Save / Reload Persistence Verification
        -- ---------------------------------------------------------------------------
        local savedRegistry = actorRegistry:Save()
        local freshRegistry = Actors.NewRegistry()
        T.truthy(freshRegistry:Load(savedRegistry), "fresh registry loaded")

        local reloaded = freshRegistry:Get(actorID)
        T.truthy(reloaded, "reloaded actor found")
        T.equal(reloaded.actorId, actorID, "actorId matches")
        T.equal(reloaded.providerLease.provider, "DTAbstract", "reloaded provider lease is DTAbstract")
        T.equal(reloaded.providerLease.state, "abstract", "reloaded provider lease state is abstract")
    end)

    T.test("abstract_map", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local directoryLists = 0
        local actorRefreshes = 0
        local discoveryRefreshes = 0
        local selectedActor
        local highlightedActor
        local trackedActor
        local actorEntry = {
            actorID = "actor:map:test1",
            label = "Canonical Trader Actor",
            provider = "DTAbstract",
            providerState = "abstract",
            groupID = "group:map:test1",
            communityID = "community:map:home",
            factionID = "faction:map:test1",
            role = "leader",
            position = { x = 10633, y = 9980, z = 0 },
            canonicalPosition = { x = 10630, y = 9980, z = 0 },
            positionSource = "group",
            portrait = {
                schemaVersion = 1,
                actorID = "actor:map:test1",
                gender = "male",
                face = { hairModel = "Short" },
                policy = {},
            },
            journey = {
                journeyID = "journey:map:1",
                state = "en_route",
                progress = 0.5,
                eta = 12,
                distanceTotal = 200,
                distanceTravelled = 100,
                route = {
                    points = {
                        { x = 10630, y = 9980, z = 0 },
                        { x = 11900, y = 6900, z = 0 },
                    },
                },
            },
        }
        local discoverySnapshot = {
            state = "known",
            playerKey = "player:map",
            revision = 3,
            entities = {
                {
                    entityID = "community:map:home",
                    kind = "community",
                    phase = 3,
                    phaseName = "CONTACTED",
                    name = "Canonical Haven",
                    x = 10630,
                    y = 9980,
                    z = 0,
                },
                {
                    entityID = "group:map:test1",
                    kind = "group",
                    phase = 3,
                    phaseName = "CONTACTED",
                    name = "Trader Caravan",
                    x = 10630,
                    y = 9980,
                    z = 0,
                },
                {
                    entityID = "signal:map:test1",
                    kind = "signal",
                    phase = 1,
                    phaseName = "RUMORED",
                    x = 11000,
                    y = 9000,
                    z = 0,
                    approximate = true,
                },
            },
        }
        local CoreClient
        CoreClient = {
            Selection = { selectedActorID = nil },
            RequestActorsIfDue = function(interval)
                actorRefreshes = actorRefreshes + 1
                T.equal(interval, 1000,
                    "DT map actor refresh cadence changed")
                return true
            end,
            RequestDiscoveryIfDue = function(interval)
                discoveryRefreshes = discoveryRefreshes + 1
                T.equal(interval, 5000,
                    "DT map discovery refresh cadence changed")
                return true
            end,
            ListActors = function(raw)
                if raw == true then
                    local rawEntry = {}
                    for key, value in pairs(actorEntry) do
                        rawEntry[key] = value
                    end
                    rawEntry.position = actorEntry.canonicalPosition
                    return { rawEntry }
                end
                return { actorEntry }
            end,
            GetDiscoverySnapshot = function()
                return discoverySnapshot
            end,
            SetSelected = function(actorID)
                selectedActor = actorID
                CoreClient.Selection.selectedActorID = actorID
                return { selectedActorID = actorID }
            end,
            SetHighlighted = function(actorID)
                highlightedActor = actorID
                return { highlightedActorID = actorID }
            end,
            SetTracked = function(actorID)
                trackedActor = actorID
                return { trackedActorID = actorID }
            end,
            GetTracked = function()
                return trackedActor == actorEntry.actorID
                    and actorEntry or nil
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return CoreClient
        end

        local hoverUpdates = 0
        local hoverHides = 0
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldMapHover"
        ] = function()
            return {
                Update = function(_, entry)
                    hoverUpdates = hoverUpdates + 1
                    T.equal(entry.actorID, actorEntry.actorID,
                        "hover used wrong canonical actor")
                    return true
                end,
                Hide = function()
                    hoverHides = hoverHides + 1
                    return true
                end,
            }
        end

        local registered = {
            overlays = {},
            events = {},
            contexts = {},
        }
        local MapHost = {
            Overlays = {
                Register = function(id, def)
                    registered.overlays[id] = def
                    return true
                end,
            },
            Events = {
                Register = function(id, def)
                    registered.events[id] = def
                    return true
                end,
            },
            Contexts = {
                Register = function(id, def)
                    registered.contexts[id] = def
                    return true
                end,
            },
        }
        package.preload[
            "PsychopatzCore/UI/Map/PsychopatzMapHost"
        ] = function()
            return MapHost
        end

        local mapPlayer = {}
        getSpecificPlayer = function() return mapPlayer end
        getPlayer = function() return mapPlayer end

        PsychopatzCore = {
            Debug = {
                CanUse = function() return false end,
            },
        }

        local record = {
            n = "Traveling Merchant",
            b = 500,
            v = 1,
            ca = {
                actorID = actorEntry.actorID,
                provider = "DTAbstract",
                providerState = "abstract",
                currentSettlementID = "community:map:home",
                destinationSettlementID = "community:map:destination",
            },
        }
        DTCommon = {
            SettlementDirectory = {
                List = function()
                    directoryLists = directoryLists + 1
                    return {
                        {
                            settlementID = "community:map:home",
                            name = "Canonical Haven",
                            enabled = true,
                            position = { x = 10630, y = 9980, z = 0 },
                        },
                        {
                            settlementID = "community:raw:hidden",
                            name = "Raw Hidden",
                            enabled = true,
                            position = { x = 12000, y = 10000, z = 0 },
                        },
                    }
                end,
                Get = function(id)
                    if id == "community:map:home" then
                        return { name = "Canonical Haven" }
                    end
                    if id == "community:map:destination" then
                        return { name = "Destination Camp" }
                    end
                end,
            },
            TraderPresentation = {
                ListTraderRecords = function()
                    return {
                        {
                            traderID = "trader:map:1",
                            record = record,
                            provider = "DTAbstract",
                        },
                    }
                end,
            },
        }
        DTAbstract = {
            NearbyDiscovery = {
                IsTraderDiscovered = function(traderID)
                    return traderID == "trader:map:1"
                end,
            },
        }

        local WorldMap = T.load(
            "DTAbstract",
            "client",
            "DTAbstract/DTAbstract_WorldMap.lua"
        )
        T.truthy(WorldMap, "DTAbstract.WorldMap loaded")

        local discoveryMarkers = WorldMap.GetDiscoveryMarkers(false)
        T.equal(#discoveryMarkers, 3,
            "Core community/group/signal discovery markers missing")
        local byKind = {}
        for _, marker in ipairs(discoveryMarkers) do
            byKind[marker.kind] = marker
        end
        T.truthy(byKind.settlement,
            "Core community did not render as settlement")
        T.truthy(byKind.group,
            "Core group discovery marker missing")
        T.truthy(byKind.signal,
            "Core signal discovery marker missing")
        T.equal(byKind.settlement.id, "community:map:home",
            "settlement identity changed")
        T.equal(byKind.signal.approximate, true,
            "rumored signal approximation flag lost")

        local settlements = WorldMap.GetSettlementMarkers(false)
        T.equal(#settlements, 1,
            "undiscovered raw settlement leaked in normal map mode")

        local ActorMap = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
        local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
        MapTracking.ResetForTests()
        -- Strict fog-of-war: distant untracked trader stays hidden until radio-tracked
        T.equal(#ActorMap.BuildMarkers(), 0,
            "untracked distant trader must stay hidden until tracked")
        MapTracking.Pin({
            id = actorEntry.actorID,
            kind = "actor",
            actorID = actorEntry.actorID,
            category = "trader",
            pinnedBy = "radio_locate",
            x = actorEntry.position.x,
            y = actorEntry.position.y,
        })
        ActorMap.InvalidateCache()
        local traders = ActorMap.BuildMarkers()
        T.equal(#traders, 1, "canonical trader actor marker missing")
        local trader = traders[1]
        T.equal(trader.actorID, actorEntry.actorID,
            "trader marker actor identity changed")
        T.equal(trader.position.x, 10633,
            "trader marker ignored Core overlap-spread position")
        T.equal(trader.entry.canonicalPosition.x, 10630,
            "canonical unspread actor position missing")
        T.equal(trader.entry.journey.route.points[2].x, 11900,
            "Core group route missing from trader marker")
        T.equal(trader.entry.journey.progress, 0.5,
            "Core group journey progress missing")
        T.contains(trader.label, "Destination Camp",
            "shared commercial destination label was not retained")
        T.equal(trader.entry.positionSource, "group",
            "Core position source missing")
        T.equal(trader.icon.glyph, "T",
            "shared trader icon was not applied to Core marker")
        T.equal(trader.badge.factionID, actorEntry.factionID,
            "shared faction badge was not applied to Core marker")

        UIFont = { Small = {} }
        local lines = {}
        local rects = {}
        local texts = {}
        local mockMap = {
            width = 1280,
            height = 1200,
            mouseX = 1063.3,
            mouseY = 998,
            getMouseX = function(self) return self.mouseX end,
            getMouseY = function(self) return self.mouseY end,
            mapAPI = {
                worldToUIX = function(_, wx) return wx / 10 end,
                worldToUIY = function(_, _, wy) return wy / 10 end,
            },
            javaObject = {
                DrawLine = function(_, _, x1, y1, x2, y2)
                    lines[#lines + 1] = { x1, y1, x2, y2 }
                end,
            },
            drawRect = function(_, x, y, w, h)
                rects[#rects + 1] = { x = x, y = y, w = w, h = h }
            end,
            drawRectBorder = function() end,
            drawTextCentre = function(_, text, x, y)
                texts[#texts + 1] = { text = text, x = x, y = y }
            end,
        }

        local discoveryOverlay = registered.overlays[
            "DynamicTrading:DTAbstractDiscovery"
        ]
        T.truthy(discoveryOverlay,
            "DTAbstract discovery overlay was not registered")
        local actorOverlay = registered.overlays[
            "PsychopatzCore:SurvivorWorldActors"
        ]
        T.truthy(actorOverlay,
            "Core SurvivorWorld actor overlay was not registered")
        T.falsy(registered.events["DynamicTrading:DTAbstractActors"],
            "DTAbstract retained a duplicate actor event system")
        T.falsy(registered.contexts["DynamicTrading:DTAbstractActors"],
            "DTAbstract retained a duplicate actor context system")

        discoveryOverlay.render(mockMap)
        T.truthy(#rects >= 3,
            "DTAbstract discovery overlay did not render discovery entities")
        local beforeActors = #rects
        actorOverlay.render(mockMap)
        T.truthy(#rects > beforeActors,
            "Core actor overlay did not render canonical NPC dot")
        T.equal(highlightedActor, actorEntry.actorID,
            "Core actor hover did not mirror highlighted actor")
        T.equal(hoverUpdates, 1,
            "Core actor overlay did not use Core portrait hover")

        local event = registered.events[
            "PsychopatzCore:SurvivorWorldActors"
        ]
        T.truthy(event, "Core actor map event adapter missing")
        T.truthy(event.onMouseDown(mockMap, 1063.3, 998),
            "Core actor marker click was not handled")
        T.equal(selectedActor, actorEntry.actorID,
            "Core actor selection did not preserve canonical actor ID")

        mockMap.mouseX = 0
        mockMap.mouseY = 0
        actorOverlay.render(mockMap)
        T.truthy(#lines >= 1,
            "selected Core actor did not render canonical group route")
        local foundCommercialLabel = false
        for _, text in ipairs(texts) do
            if tostring(text.text):find("Destination Camp", 1, true) then
                foundCommercialLabel = true
                break
            end
        end
        T.truthy(foundCommercialLabel,
            "DTAbstract trader decorator did not enrich Core actor label")

        local contextDef = registered.contexts[
            "PsychopatzCore:SurvivorWorldActors"
        ]
        T.truthy(contextDef,
            "Core actor tracking context was not registered")
        -- Manual right-click map tracking stays hidden in normal gameplay
        T.falsy(contextDef.available(mockMap, 1063.3, 998),
            "manual map tracking context must be gated behind debug presentation")
        local origDbg = CoreClient.IsDebugPresentationEnabled
        CoreClient.IsDebugPresentationEnabled = function() return true end
        T.truthy(
            contextDef.available(mockMap, 1063.3, 998),
            "Core actor tracking context did not hit canonical marker in debug mode"
        )
        local options = {}
        local context = {
            addOption = function(_, title, _, callback)
                options[#options + 1] = {
                    title = title,
                    callback = callback,
                }
            end,
        }
        T.truthy(
            contextDef.augment(
                mockMap,
                context,
                1063.3,
                998
            ),
            "Core actor tracking context did not add action"
        )
        CoreClient.IsDebugPresentationEnabled = origDbg
        T.equal(#options, 1,
            "Core actor tracking should expose one shared tracking action")
        options[1].callback()
        T.equal(trackedActor, actorEntry.actorID,
            "Core tracking action lost canonical actor identity")

        event.onClose(mockMap)
        T.equal(selectedActor, nil,
            "Core map close did not clear selection")
        T.equal(highlightedActor, nil,
            "Core map close did not clear highlight")
        T.equal(trackedActor, actorEntry.actorID,
            "Core map close unexpectedly cleared tracking")
        T.truthy(hoverHides >= 1,
            "Core map close did not hide portrait hover")

        T.truthy(actorRefreshes >= 1,
            "map never refreshed Core actor projection")
        T.truthy(discoveryRefreshes >= 1,
            "map never refreshed Core discovery projection")

        local cacheNow = 1000
        getTimestampMs = function() return cacheNow end
        WorldMap.DiscoveryMarkerCache = nil
        WorldMap.GetDiscoveryMarkers(true)
        local before = directoryLists
        for frame = 1, 120 do WorldMap.GetDiscoveryMarkers(true) end
        T.equal(directoryLists, before, "unchanged map frames recopied settlement directory")
        cacheNow = 1500
        WorldMap.GetDiscoveryMarkers(true)
        T.equal(directoryLists, before + 1, "directory cache did not expire")
        discoverySnapshot.revision = discoverySnapshot.revision + 1
        WorldMap.GetDiscoveryMarkers(true)
        T.equal(directoryLists, before + 2, "snapshot revision did not invalidate cache")
        cacheNow = 900
        WorldMap.GetDiscoveryMarkers(true)
        T.equal(directoryLists, before + 3, "clock rollback retained stale directory")
        local sharedDebug = false
        CoreClient.IsDebugPresentationEnabled = function() return sharedDebug end
        local normalMarkers = WorldMap.GetDiscoveryMarkers(true)
        for _, marker in ipairs(normalMarkers) do
            T.falsy(marker.rawDebug, "provider showAll bypassed shared debug permission")
        end
        sharedDebug = true
        local debugMarkers = WorldMap.GetDiscoveryMarkers(false)
        T.truthy(#debugMarkers > #normalMarkers, "shared debug did not expose DTAbstract geography")
    end)

    T.test("abstract_nearby_discovery", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local notificationsShown = {}
        local notificationsUpdated = {}
        local notificationsDismissed = {}
        local notificationIDs = {}
        PsychopatzCore = {
            ActorNotifications = {
                Show = function(def)
                    notificationsShown[#notificationsShown + 1] = def
                    notificationIDs[def.id] = true
                    return true
                end,
                Update = function(id, def)
                    if not notificationIDs[id] then return false end
                    notificationsUpdated[#notificationsUpdated + 1] = {
                        id = id,
                        definition = def,
                    }
                    return true
                end,
                Dismiss = function(id)
                    notificationsDismissed[#notificationsDismissed + 1] = id
                    notificationIDs[id] = nil
                    return true
                end,
            },
        }

        local actor = {
            actorID = "actor:disc:1",
            groupID = "group:disc:1",
            communityID = "community:disc:1",
            position = { x = 10000, y = 10000, z = 0 },
        }
        local discovery = {}
        local coreActions = {}
        local actorRequests = 0
        local CoreClient = {
            GetActor = function(actorID)
                if actorID == actor.actorID then return actor end
            end,
            RequestActorsIfDue = function(interval)
                actorRequests = actorRequests + 1
                T.truthy(interval == 5000 or interval == 1500,
                    "nearby actor refresh cadence must be 5000 (idle) or 1500 (active), got " .. tostring(interval))
                return true
            end,
            FindDiscovery = function(kind, entityID)
                return discovery[kind .. ":" .. entityID]
            end,
            DiscoveryAction = function(action, args)
                coreActions[#coreActions + 1] = {
                    action = action,
                    args = args,
                }
                if action == "mark_contacted" then
                    discovery[args.kind .. ":" .. args.entityID] = {
                        kind = args.kind,
                        entityID = args.entityID,
                        phase = 3,
                    }
                elseif action == "debug_reset_entity" then
                    discovery[args.kind .. ":" .. args.entityID] = nil
                elseif action == "debug_reset" then
                    discovery = {}
                end
                return true
            end,
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function()
            return CoreClient
        end

        local record = {
            n = "Nearby Merchant",
            s = "READY",
            b = 500,
            v = 1,
            ca = {
                actorID = actor.actorID,
                provider = "DTAbstract",
                providerState = "abstract",
            },
        }
        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id == "trader:disc:1" then return record end
                end,
            },
            TraderPresentation = {
                ListTraderRecords = function()
                    return {
                        {
                            traderID = "trader:disc:1",
                            record = record,
                            provider = "DTAbstract",
                        },
                    }
                end,
                ListTraderViews = function()
                    return {
                        {
                            traderID = "trader:disc:1",
                            actorID = actor.actorID,
                            name = "Nearby Merchant",
                        },
                        {
                            traderID = "trader:disc:1",
                            actorID = "actor:disc:guard",
                            name = "Nearby Guard",
                        },
                    }
                end,
            },
        }
        DTAbstract = {}

        local Discovery = T.load(
            "DTAbstract",
            "client",
            "DTAbstract/DTAbstract_NearbyDiscovery.lua"
        )
        T.truthy(Discovery, "DTAbstract.NearbyDiscovery loaded")
        T.falsy(
            Discovery.IsTraderDiscovered("trader:disc:1"),
            "trader started discovered without Core knowledge"
        )

        local player = {
            x = 10100,
            y = 10000,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
        }

        local detected = Discovery.CheckNearbyTraders(player, 100)
        T.equal(detected, 0, "no detection outside radius")
        T.equal(#notificationsShown, 0, "no notification shown")
        T.falsy(
            Discovery.IsTraderDiscovered("trader:disc:1"),
            "outside trader became discovered"
        )

        player.x = 10035
        detected = Discovery.CheckNearbyTraders(player, 105)
        T.equal(detected, 1, "exactly 1 trader detected")
        T.equal(#notificationsShown, 1,
            "exactly 1 notification emitted")
        T.equal(
            notificationsShown[1].id,
            "dt_nearby:trader:disc:1",
            "notification ID identifies trader"
        )
        T.truthy(
            notificationsShown[1].persistent == true,
            "nearby trader notification must remain visible while in proximity"
        )
        T.equal(
            #notificationsShown[1].actions,
            1,
            "nearby trader notification exposes only Meet (switching happens in SquadStage)"
        )
        T.equal(
            notificationsShown[1].actions[1].label,
            "Meet",
            "nearby trader notification primary button is Meet"
        )
        T.equal(
            notificationsShown[1].secondary,
            "35m W",
            "nearby trader notification displays standardized metric distance with direction"
        )

        Discovery.CheckNearbyTraders(player, 106)
        T.truthy(
            Discovery.IsTraderDiscovered("trader:disc:1"),
            "Core contact discovery did not become canonical truth"
        )
        T.equal(coreActions[1].action, "mark_contacted",
            "nearby discovery did not advance Core")
        T.equal(coreActions[1].args.kind, "group",
            "nearby discovery did not use canonical group")
        T.equal(coreActions[1].args.entityID, "group:disc:1",
            "nearby discovery group identity changed")

        for step = 1, 5 do
            detected = Discovery.CheckNearbyTraders(
                player,
                105 + step
            )
            T.equal(detected, 0,
                "no repeated detection while remaining inside")
            T.equal(#notificationsShown, 1,
                "notification count remains 1")
        end
        T.truthy(#notificationsUpdated >= 1,
            "nearby trader notification did not refresh while still in range")
        T.equal(#coreActions, 1,
            "remaining inside repeatedly rewrote Core discovery")

        player.x = 10045
        detected = Discovery.CheckNearbyTraders(player, 120)
        T.equal(detected, 0,
            "jitter inside hysteresis does not re-detect")
        local state =
            Discovery.GetTraderState("trader:disc:1")
        T.truthy(state.inside,
            "state remains inside due to hysteresis")

        player.x = 10060
        detected = Discovery.CheckNearbyTraders(player, 130)
        T.equal(detected, 0, "no detection on exit")
        T.falsy(state.inside,
            "state marked outside after exceeding exit radius")
        T.equal(#notificationsDismissed, 1,
            "nearby trader notification did not dismiss on proximity exit")

        player.x = 10035
        detected = Discovery.CheckNearbyTraders(player, 135)
        T.equal(detected, 0,
            "re-entry within cooldown does not immediately re-pop toast")

        player.x = 10035
        detected = Discovery.CheckNearbyTraders(player, 160)
        T.equal(detected, 1,
            "re-entering proximity must restore the contact notification")
        T.equal(#notificationsShown, 2,
            "re-entering proximity did not restore the contact notification")
        T.equal(#coreActions, 2,
            "re-entry should reassert contact once, not every tick")
        T.equal(coreActions[2].action, "mark_contacted",
            "re-entry did not use Core contact action")

        player.x = 10080
        Discovery.CheckNearbyTraders(player, 400)
        player.x = 10035
        detected = Discovery.CheckNearbyTraders(player, 500)
        T.equal(detected, 1,
            "detection triggers again after cooldown")
        T.equal(#notificationsShown, 3,
            "third proximity entry emitted a fresh contact notification")

        local reset, resetReason =
            Discovery.ResetDiscovery("trader:disc:1")
        T.truthy(reset, resetReason)
        T.falsy(
            Discovery.IsTraderDiscovered("trader:disc:1"),
            "per-trader debug reset did not clear Core entity discovery"
        )
        T.equal(
            coreActions[#coreActions].action,
            "debug_reset_entity",
            "per-trader reset used transient local state"
        )

        T.truthy(actorRequests >= 1,
            "nearby discovery did not refresh Core actor positions")
    end)

    T.test("abstract_orphan_reconciliation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local registry = Actors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors

        DTCommon = DTCommon or {}
        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.CoreActorPolicy = Policy

        local records = {
            ["trader:missing"] = {
                n = "Missing Actor Trader",
                ca = Policy.New({
                    actorID = "actor:missing",
                    provider = "DTAbstract",
                    providerState = "abstract",
                }),
            },
            ["trader:ungrouped"] = {
                n = "Ungrouped Actor Trader",
                ca = Policy.New({
                    actorID = "actor:ungrouped",
                    provider = "DTAbstract",
                    providerState = "abstract",
                }),
            },
            ["trader:valid"] = {
                n = "Valid Actor Trader",
                ca = Policy.New({
                    actorID = "actor:valid",
                    provider = "DTAbstract",
                    providerState = "abstract",
                }),
            },
        }

        assert(registry:Create({
            actorId = "actor:valid",
            identitySeed = "valid",
            world = { position = { x = 10, y = 20, z = 0 } },
        }))
        assert(registry:Create({
            actorId = "actor:ungrouped",
            identitySeed = "ungrouped",
            world = { position = { x = 15, y = 25, z = 0 } },
        }))

        local transmissions = 0
        DTCommon.TraderService = {
            ForEach = function(callback)
                for id, record in pairs(records) do callback(id, record) end
            end,
        }
        DTCommon.TraderStock = {
            SaveAndTransmit = function()
                transmissions = transmissions + 1
                return true
            end,
        }

        local groupsByActor = {
            ["actor:valid"] = { id = "agroup:valid" },
        }
        DTAbstract = {
            SurvivorWorldRuntime = {
                GetActorRegistry = function() return registry end,
                SetActorRegistry = function() end,
                FindGroupForActor = function(actorID)
                    local group = groupsByActor[actorID]
                    if group then return group end
                    return nil, "actor_group_not_found"
                end,
            },
        }
        local Provider = T.load(
            "DTAbstract", "server", "DTAbstract/DTAbstract_TraderWorldProvider.lua")
        Provider.SetActorRegistry(registry)
        local TraderWorld = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")

        local first = TraderWorld.ReconcileProviders()
        T.equal(first.checked, 3,
            "reconciliation did not inspect all abstract traders")
        T.equal(first.changed, 2,
            "actor/group orphans were not quarantined")
        T.equal(records["trader:missing"].ca.available, false,
            "missing actor trader remained available")
        T.equal(records["trader:missing"].ca.availabilityReason,
            "core_actor_missing", "missing actor reason was not recorded")
        T.equal(records["trader:ungrouped"].ca.available, false,
            "ungrouped actor trader remained available")
        T.equal(records["trader:ungrouped"].ca.availabilityReason,
            "core_group_missing", "missing group reason was not recorded")
        T.equal(records["trader:valid"].ca.available, true,
            "valid canonical actor/group was quarantined")
        T.equal(transmissions, 1,
            "quarantine changes were not persisted once")

        -- Restore both canonical requirements. Availability must recover without
        -- creating replacement actors or a parallel DTAbstract world.
        assert(registry:Create({
            actorId = "actor:missing",
            identitySeed = "restored",
            world = { position = { x = 30, y = 40, z = 0 } },
        }))
        groupsByActor["actor:missing"] = { id = "agroup:missing" }
        groupsByActor["actor:ungrouped"] = { id = "agroup:ungrouped" }

        local second = TraderWorld.ReconcileProviders()
        T.equal(second.changed, 2,
            "restored canonical actor/group bindings did not reactivate traders")
        T.equal(records["trader:missing"].ca.available, true,
            "restored actor trader stayed quarantined")
        T.equal(records["trader:ungrouped"].ca.available, true,
            "restored group trader stayed quarantined")

        local activeAfterSecond = 0
        for _, record in pairs(records) do
            if record.ca.available ~= false then
                activeAfterSecond = activeAfterSecond + 1
            end
        end
        T.equal(activeAfterSecond, 3,
            "restored canonical traders did not rejoin availability")
        T.equal(transmissions, 2,
            "reactivation was not persisted once")
    end)

    T.test("abstract_provider_world", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        local mem = T.installMemoryStorage()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Travel = require "PsychopatzCore/Travel/PsychopatzTravel"
        local actorRegistry = Actors.NewRegistry()

        local travelEvents = {}
        local function onTravelEvent(event)
            travelEvents[#travelEvents + 1] = event
        end
        local travelOwner = "dt-abstract-provider-world-smoke"
        for _, eventType in pairs(Travel.EventTypes) do
            Travel.Subscribe(eventType, onTravelEvent, travelOwner)
        end

        local sentCommands = {}
        local clientCommandHandler
        local worldHours = 10
        local roots = {}

        isClient = function() return false end
        isServer = function() return true end
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end
        sendServerCommand = function(player, module, command, args)
            sentCommands[#sentCommands + 1] = {
                player = player,
                module = module,
                command = command,
                args = args,
            }
        end
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }
        Events = {
            OnClientCommand = {
                Add = function(fn) clientCommandHandler = fn end,
            },
            OnGameStart = { Add = function() end },
            OnTick = { Add = function() end },
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }
        PsychopatzCore.Debug = {
            CanUse = function(player)
                return player and player.debugAllowed ~= false
            end,
        }

        DTCommon = DTCommon or {}
        local Directory = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementDirectory.lua")
        T.truthy(Directory, "Directory loaded")
        T.equal(#Directory.List(), 0,
            "standalone directory must not auto-register Kentucky defaults")

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")

        local storeData = { t = {} }
        local visitCalls = {}

        DTCommon.STATUS_READY = "READY"
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            GetData = function() return storeData end,
            Touch = function() end,
            Transmit = function() end,
            SaveInventory = function(record)
                record.i = { rows = {} }
                return true
            end,
        }
        DTCommon.TraderStock = {
            New = function() return {} end,
            SaveAndTransmit = function() return true end,
        }
        DTCommon.TraderService = {
            ForEach = function(callback)
                for id, record in pairs(storeData.t) do
                    callback(id, record)
                end
            end,
            GetRecord = function(traderID)
                return storeData.t[traderID]
            end,
            Create = function(def)
                local id = def.traderID or "trader:test"
                if storeData.t[id] then
                    return nil, "trader_exists"
                end
                local record = {
                    n = def.displayName or "Trader",
                    r = def.traderRole or "Roaming Trader",
                    b = def.budget or 1000,
                    s = DTCommon.STATUS_READY,
                    v = 1,
                    a = 1,
                    ca = Policy.New(def),
                }
                storeData.t[id] = record
                return id, record
            end,
            Remove = function(traderID)
                if storeData.t[traderID] then
                    storeData.t[traderID] = nil
                    return true
                end
                return false
            end,
            MarkSettlementVisit = function(traderID, options)
                visitCalls[#visitCalls + 1] = {
                    traderID = traderID,
                    options = options,
                }
                local record = storeData.t[traderID]
                if record and record.ca then
                    record.ca.lastSettlementID = options.settlementID
                    record.ca.visitCount =
                        (record.ca.visitCount or 0) + 1
                end
                return true
            end,
        }

        -- Register the Core-backed commercial settlement facade before the world
        -- exists. It must become populated from SurvivorWorld, not static defaults.
        T.load(
            "DTCommon",
            "server",
            "DTCommon/DTCommon_CoreSettlementDirectoryProvider.lua"
        )

        DTAbstract = DTAbstract or {}
        T.load(
            "DTAbstract",
            "shared",
            "DTAbstract/DTAbstract_CoreProvider.lua"
        )
        local SurvivorRuntime = T.load(
            "DTAbstract",
            "server",
            "DTAbstract/DTAbstract_SurvivorWorldRuntime.lua"
        )
        SurvivorRuntime.SetActorRegistry(actorRegistry)

        -- Explicitly test shared-pool binding (SeparateTraderPool = false) so
        -- DT reuses a canonical SurvivorWorld group without allocating a new actor.
        local previousSandboxVars = rawget(_G, "SandboxVars")
        _G.SandboxVars = { DTCommon = { SeparateTraderPool = false } }

        local bootstrapAnchor = { x = 10625, y = 9950, z = 0 }
        local survivorWorld, bootstrapReason = SurvivorRuntime.Ensure({
            anchor = bootstrapAnchor,
            actorRegistry = actorRegistry,
        })
        T.truthy(survivorWorld, bootstrapReason)
        local counts = survivorWorld:Counts()
        T.truthy(counts.communities >= 3, "Core communities bootstrapped")
        T.truthy(counts.groups >= 3, "Core groups bootstrapped")
        T.truthy(#Directory.List() >= 3,
            "commercial settlement directory reads Core communities")
        T.equal(Directory.Get("settlement:rosewood"), nil,
            "static Kentucky fallback is not active")

        local actorCountBeforeBinding = actorRegistry:Count()
        local groupCountBeforeBinding = counts.groups

        local Provider = T.load(
            "DTAbstract",
            "server",
            "DTAbstract/DTAbstract_TraderWorldProvider.lua"
        )
        Provider.SetActorRegistry(actorRegistry)
        local TraderWorld = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderWorld.lua")
        T.truthy(TraderWorld, "DTCommon.TraderWorld loaded")

        local Server = T.load(
            "DTAbstract", "server", "DTAbstract/DTAbstract_Server.lua")
        T.truthy(Server, "DTAbstract.Server loaded")
        T.truthy(clientCommandHandler, "client command handler registered")

        local testPlayer = {
            debugAllowed = true,
            getX = function() return 10600 end,
            getY = function() return 9950 end,
            getZ = function() return 0 end,
            getUsername = function() return "tester" end,
        }

        local spawned, reason = TraderWorld.SpawnTrader(
            "DTAbstract",
            {
                debug = true,
                position = {
                    x = testPlayer:getX() + 25,
                    y = testPlayer:getY(),
                    z = testPlayer:getZ(),
                },
                displayName = "Debug Trader One",
            }
        )
        T.truthy(spawned, reason)
        T.truthy(spawned.traderID, "spawned trader has ID")
        T.truthy(spawned.actorID, "spawned trader has actor ID")
        T.truthy(spawned.groupID, "spawned trader binds canonical group")
        T.truthy(spawned.position, "spawned trader has canonical position")
        T.equal(spawned.position.x, 10625,
            "shared debug spawn did not place canonical group at requested X")
        T.equal(spawned.position.y, 9950,
            "shared debug spawn did not place canonical group at requested Y")
        T.equal(
            actorRegistry:Count(),
            actorCountBeforeBinding,
            "binding a trader must not create another Core actor"
        )
        T.equal(
            SurvivorRuntime.GetRegistry():Counts().groups,
            groupCountBeforeBinding,
            "binding a trader must not create another survivor group"
        )
        T.equal(
            TraderWorld.CountByProvider("DTAbstract"),
            1,
            "exactly one commercial role bound"
        )

        local traderID = spawned.traderID
        local actorID = spawned.actorID

        sentCommands = {}
        clientCommandHandler(
            "DTAbstract",
            "ConversationAccessRequest",
            testPlayer,
            { traderID = traderID, mode = "debug" }
        )
        T.equal(sentCommands[1].module, "DTAbstract",
            "debug Talk authorization used the wrong command module")
        T.equal(sentCommands[1].command, "ConversationAccessResult",
            "debug Talk did not publish Core conversation access result")
        T.truthy(sentCommands[1].args.accepted,
            "debug Talk Core authorization was not accepted")
        T.equal(sentCommands[1].args.reason, "core_conversation_authorized",
            "debug Talk Core authorization reason mismatch")
        T.equal(sentCommands[1].args.actorID, actorID,
            "debug Talk authorization lost canonical actor identity")
        T.equal(sentCommands[1].args.mode, "debug",
            "debug Talk authorization mode mismatch")

        local actor = actorRegistry:Get(actorID)
        T.truthy(actor, "canonical actor exists")
        T.equal(
            actor.providerLease.provider,
            "DTAbstract",
            "canonical actor lease is DTAbstract"
        )
        T.equal(
            actor.providerLease.state,
            "abstract",
            "canonical actor state is abstract"
        )

        local boundGroup = assert(
            SurvivorRuntime.FindGroupForActor(actorID)
        )
        T.equal(
            boundGroup.id,
            spawned.groupID,
            "commercial role bound to canonical group"
        )
        local record = DTCommon.TraderService.GetRecord(traderID)
        T.truthy(record, "trader record exists")
        T.equal(
            record.ca.actorID,
            actorID,
            "trader record references canonical actor"
        )
        T.equal(
            record.ca.provider,
            "DTAbstract",
            "trader record provider is DTAbstract"
        )

        T.load(
            "DTAbstract",
            "server",
            "DTAbstract/DTAbstract_CommonIntegration.lua"
        )
        local handled, nearbyAllowed, nearbyReason =
            DTCommon.Integrations.ValidateTraderAccess(
                testPlayer,
                record,
                "nearby"
            )
        T.truthy(handled, "DTAbstract nearby access adapter did not claim the record")
        T.truthy(nearbyAllowed,
            "DTAbstract nearby access rejected an in-range canonical trader")
        T.equal(nearbyReason, nil,
            "DTAbstract nearby access returned an unexpected reason")
        testPlayer = {
            debugAllowed = true,
            getX = function() return 10800 end,
            getY = function() return 9950 end,
            getZ = function() return 0 end,
        }
        local _, farAllowed, farReason =
            DTCommon.Integrations.ValidateTraderAccess(
                testPlayer,
                record,
                "nearby"
            )
        T.falsy(farAllowed,
            "DTAbstract nearby access ignored the provider proximity radius")
        T.equal(farReason, "access_denied",
            "DTAbstract nearby access denial reason changed")
        testPlayer = {
            debugAllowed = true,
            getX = function() return 10600 end,
            getY = function() return 9950 end,
            getZ = function() return 0 end,
        }

        -- A second debug bind selects another unused canonical trader-group leader and
        -- repositions that canonical group to the requested debug tile.
        local explicit, explicitReason = TraderWorld.SpawnTrader(
            "DTAbstract",
            {
                debug = true,
                displayName = "Second Canonical Trader",
                position = { x = 4321, y = 8765, z = 0 },
            }
        )
        T.truthy(explicit, explicitReason)
        T.truthy(explicit.groupID, "second bind has canonical group")
        T.truthy(explicit.actorID ~= actorID,
            "second trader uses a distinct canonical actor")
        T.equal(explicit.position.x, 4321,
            "second shared debug spawn X mismatch")
        T.equal(explicit.position.y, 8765,
            "second shared debug spawn Y mismatch")
        T.equal(
            actorRegistry:Count(),
            actorCountBeforeBinding,
            "second bind also creates no actor"
        )
        T.equal(
            SurvivorRuntime.GetRegistry():Counts().groups,
            groupCountBeforeBinding,
            "second bind creates no group"
        )
        T.equal(
            TraderWorld.CountByProvider("DTAbstract"),
            2,
            "second canonical trader role bound"
        )
        _G.SandboxVars = previousSandboxVars

        -- Once all bootstrap trader candidates are already bound, the shared debug
        -- path asks Core to generate one additional canonical group instead of
        -- inventing a DT-owned actor ID or failing the debug spawn.
        local actorsBeforeGeneratedDebug = actorRegistry:Count()
        local groupsBeforeGeneratedDebug =
            SurvivorRuntime.GetRegistry():Counts().groups
        local generated, generatedReason = TraderWorld.SpawnTrader(
            "DTAbstract",
            {
                debug = true,
                position = { x = 2222, y = 3333, z = 0 },
            }
        )
        T.truthy(generated, generatedReason)
        T.equal(generated.position.x, 2222,
            "generated debug trader X mismatch")
        T.equal(generated.position.y, 3333,
            "generated debug trader Y mismatch")
        T.equal(actorRegistry:Count(), actorsBeforeGeneratedDebug + 3,
            "Core debug group did not create its bounded three canonical actors")
        T.equal(
            SurvivorRuntime.GetRegistry():Counts().groups,
            groupsBeforeGeneratedDebug + 1,
            "Core debug group was not committed to SurvivorWorld"
        )
        T.equal(
            TraderWorld.CountByProvider("DTAbstract"),
            3,
            "generated canonical debug trader was not commercially bound"
        )
        T.truthy(
            SurvivorRuntime.GetRegistry():GetGroup(generated.groupID),
            "generated debug trader group is missing from Core"
        )
        local persistedFound = false
        for path, raw in pairs(mem.files) do
            if string.find(path, "/core/survivor_world_dynamic", 1, true)
                and string.find(raw, generated.groupID, 1, true)
            then
                persistedFound = true
                break
            end
        end
        T.truthy(
            persistedFound,
            "generated debug trader group was not written to Core ModStorage world persistence"
        )

        -- Select any other canonical community as the commercial destination.
        local destinationID
        for _, settlement in ipairs(Directory.List()) do
            if settlement.settlementID
                ~= record.ca.currentSettlementID
            then
                destinationID = settlement.settlementID
                break
            end
        end
        T.truthy(destinationID, "alternate Core community available")

        local started, startReason = TraderWorld.BeginJourney(
            traderID,
            destinationID,
            { now = worldHours }
        )
        T.truthy(started, startReason)
        T.truthy(
            travelEvents[#travelEvents]
                and travelEvents[#travelEvents].type
                    == Travel.EventTypes.GROUP_STARTED,
            "DTAbstract movement did not use the Core travel lifecycle"
        )

        local movingGroup = assert(
            SurvivorRuntime.FindGroupForActor(actorID)
        )
        local journey = movingGroup.journey
        T.truthy(journey, "provider created Core group journey")
        T.equal(journey.state, "en_route", "group journey en route")
        T.equal(
            journey.destinationAnchorID,
            destinationID,
            "group destination matches commercial destination"
        )
        T.equal(
            actorRegistry:Get(actorID).world.journey,
            nil,
            "normal group travel must not duplicate actor journey state"
        )

        local duration =
            journey.distanceTotal / Provider.DEFAULT_SPEED
        local midTime = worldHours + (duration * 0.5)
        local midStatus = TraderWorld.AdvanceTrader(
            traderID,
            midTime
        )
        T.equal(
            midStatus,
            "en_route",
            "mid-journey status is en_route"
        )

        local midPos = assert(
            Provider.getPosition(
                traderID,
                DTCommon.TraderService.GetRecord(traderID),
                midTime
            )
        )
        local targetPos = Directory.ResolvePosition(destinationID)
        local expectedMidX =
            journey.origin.x
            + (targetPos.x - journey.origin.x) * 0.5
        local expectedMidY =
            journey.origin.y
            + (targetPos.y - journey.origin.y) * 0.5
        T.truthy(
            math.abs(midPos.x - expectedMidX) < 2,
            "group midpoint X within 2 tiles"
        )
        T.truthy(
            math.abs(midPos.y - expectedMidY) < 2,
            "group midpoint Y within 2 tiles"
        )

        local arrTime = worldHours + duration + 1
        local arrStatus = TraderWorld.AdvanceTrader(
            traderID,
            arrTime
        )
        T.equal(arrStatus, "arrived", "arrival status is arrived")

        local arrivedRecord =
            DTCommon.TraderService.GetRecord(traderID)
        T.equal(
            arrivedRecord.ca.currentSettlementID,
            destinationID,
            "current settlement updated to destination"
        )
        T.equal(
            arrivedRecord.ca.destinationSettlementID,
            nil,
            "destination cleared on arrival"
        )
        T.equal(#visitCalls, 1,
            "exactly one settlement visit recorded")
        T.equal(
            visitCalls[1].options.settlementID,
            destinationID,
            "visit destination recorded"
        )

        for _, eventType in pairs(Travel.EventTypes) do
            Travel.Unsubscribe(eventType, onTravelEvent)
        end

        local arrivedGroup = assert(
            SurvivorRuntime.FindGroupForActor(actorID)
        )
        T.equal(
            arrivedGroup.location.id,
            destinationID,
            "canonical group location arrived at same community"
        )
        T.equal(
            arrivedGroup.state,
            "ARRIVED",
            "canonical group lifecycle arrived"
        )

        TraderWorld.AdvanceTrader(traderID, arrTime + 0.1)
        T.equal(
            #visitCalls,
            1,
            "repeat advance does not duplicate settlement visit"
        )

        sentCommands = {}
        clientCommandHandler(
            "DTAbstract",
            "ForceTick",
            testPlayer,
            { now = arrTime + 10 }
        )
        T.truthy(#sentCommands >= 1, "ForceTick responded")
        T.equal(
            sentCommands[1].args.action,
            "force_tick",
            "action was force_tick"
        )
        T.equal(
            sentCommands[1].args.accepted,
            true,
            "force_tick accepted"
        )
    end)

    T.test("abstract_server_conversation_loopback", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local handlers = {}
        Events = {
            OnClientCommand = {
                Add = function(callback)
                    handlers[#handlers + 1] = callback
                end,
            },
        }

        local player = {}
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        triggerEvent = function(...)
            _G.loopback = { ... }
        end
        sendServerCommand = nil

        DTCommon = {
            TraderWorld = {
                Tick = function() return {} end,
            },
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:abstract:loopback" then return nil end
                    return {
                        ca = {
                            actorID = "actor:abstract:loopback",
                        },
                        m = {
                            "actor:abstract:loopback",
                            "actor:abstract:guard",
                        },
                    }
                end,
                ValidateTalkAccess = function(_, _, _, actorID)
                    T.equal(actorID, "actor:abstract:guard",
                        "abstract access validation lost the selected guard")
                    return true, "radio_access_granted"
                end,
            },
        }

        DTAbstract = {
            TraderWorldProvider = {
                releaseTrader = function() return true end,
            },
            SurvivorWorldRuntime = {
                FindGroupForActor = function() return nil end,
            },
        }

        local Server = T.load(
            "DTAbstract",
            "server",
            "DTAbstract/DTAbstract_Server.lua"
        )
        T.truthy(Server, "server module loaded")
        T.truthy(#handlers >= 1, "server command hook registered")

        for i = 1, #handlers do
            handlers[i](
                "DTAbstract",
                "ConversationAccessRequest",
                player,
                {
                    traderID = "trader:abstract:loopback",
                    mode = "nearby",
                    actorID = "actor:abstract:guard",
                }
            )
        end

        T.truthy(loopback, "single-player conversation response looped back")
        T.equal(loopback[1], "OnServerCommand", "loopback event")
        T.equal(loopback[2], "DTAbstract", "loopback module")
        T.equal(loopback[3], "ConversationAccessResult", "loopback command")
        T.equal(loopback[4].accepted, true, "conversation access accepted")
        T.equal(loopback[4].actorID, "actor:abstract:guard",
            "selected canonical actor returned")
    end)

    T.test("mod_activation_exclusivity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local active = {}
        getActivatedMods = function()
            return {
                contains = function(_, modID)
                    return active[tostring(modID)] == true
                end,
            }
        end

        DTCommon = {}
        local Policy = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_ModActivationPolicy.lua"
        )

        active = {}
        local ok, reason = Policy.Check("DTAbstract")
        T.truthy(ok, reason)

        active.ProjectHoomans = true
        ok, reason = Policy.Check("DTAbstract")
        T.falsy(ok, "DTAbstract must reject ProjectHoomans")
        T.equal(reason, "incompatible_mod_active:ProjectHoomans",
            "ProjectHoomans conflict reason")

        active = { DTLive = true }
        ok, reason = Policy.Check("DTAbstract")
        T.falsy(ok, "DTAbstract must reject DTLive")
        T.equal(reason, "incompatible_mod_active:DTLive",
            "DTLive conflict reason")

        active = { DTAbstract = true }
        ok, reason = Policy.Check("DTLive")
        T.falsy(ok, "DTLive must reject DTAbstract")
        T.equal(reason, "incompatible_mod_active:DTAbstract",
            "DTAbstract conflict reason")

        local namespace = {}
        local enabled, applyReason, conflictID =
            Policy.Apply(namespace, "DTLive")
        T.falsy(enabled, "runtime guard must fail closed")
        T.falsy(namespace.Enabled,
            "runtime guard marks conflicting provider disabled")
        T.equal(conflictID, "DTAbstract",
            "runtime guard exposes conflicting mod ID")
        T.equal(namespace.ActivationReason, applyReason,
            "runtime guard preserves activation reason")
    end)

    T.test("radio_os_abstract_provider", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local registered
        local opened
        local talked
        local legacyTalkCalled = false
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] = function()
            return {
                RegisterContactProvider = function(provider) registered = provider end,
                UnregisterContactProvider = function() end,
            }
        end

        DTCommon = {
            STATUS_READY = "READY",
            T = function(_, fallback) return fallback end,
            TraderService = {
                ForEach = function(callback)
                    callback("trader:remote", {
                        n = "Remote Mara", s = "READY", a = 1, p = "npc:mara",
                    })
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
        local requestedIX = nil
        local registeredSource = nil
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] = function()
            return {
                RegisterApp = function() return true end,
                UnregisterApp = function() return true end,
                RegisterActorChannelSource = function(id, spec)
                    if id == "dynamictrading:traders" then registeredSource = spec end
                    return true
                end,
            }
        end
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge"] = function()
            return {}
        end
        PsychopatzCore = {
            ActorInteraction = {
                Request = function(spec)
                    requestedIX = spec
                    return true, "ix_req_remote"
                end,
            },
        }
        DTAbstract = { Enabled = true }

        dofile(T.repository
            .. "/Contents/mods/DTCommon/" .. T.runtime("DTCommon") .. "/media/lua/client/DTCommon/"
            .. "DTCommon_RadioOS.lua")
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.ActorInteraction = {
            Request = function(spec)
                requestedIX = spec
                return true, "ix_req_remote"
            end,
        }
        T.truthy(registeredSource, "unified trader channel source registers")
        local rows = registeredSource.listActors({ active = true })
        T.equal(#rows, 1, "one authenticated abstract trader is listed")
        T.truthy(rows[1].capabilities.talk,
            "abstract contact advertises Talk")

        local accepted = registeredSource.onInvoke(rows[1],
            "dynamictrading:talk", 96200, {})
        T.truthy(accepted and requestedIX ~= nil, "abstract Talk routes through unified Core ActorInteraction")
        T.equal(requestedIX.traderID, "trader:remote", "Talk keeps remote trader identity")
        T.equal(requestedIX.medium, "radio", "Talk identifies radio authorization mode")
        T.falsy(legacyTalkCalled,
            "RadioOS Talk must not invoke the legacy DT TalkService path")

        accepted = registeredSource.onInvoke(rows[1], "dynamictrading:trade", 96200, {})
        T.truthy(accepted, "trade invocation routes to DTCommon.Client.OpenTrader")
        T.equal(opened.id, "trader:remote", "trade keeps trader identity")
    end)

    T.test("unified_commercial_routing_and_rendezvous_arrival", function()
        T.addPackagePaths({
            { "DTCommon", "shared" },
            { "DTAbstract", "server" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
        })
        DTCommon = DTCommon or {}
        DTCommon.Storage = {
            IsAuthority = function() return true end,
            Touch = function() end,
            Transmit = function() end,
        }
        local markets = {
            ["town:high"] = {
                categories = {
                    Food = { demand = 0.95, supply = 0.1 },
                    Medical = { demand = 0.9, supply = 0.2 },
                },
            },
            ["town:low"] = {
                categories = {
                    Food = { demand = 0.1, supply = 0.9 },
                    Medical = { demand = 0.2, supply = 0.8 },
                },
            },
        }
        DTCommon.SettlementMarket = { Get = function(id) return markets[id] end }
        local Routing = require("DTCommon/DTCommon_CommercialRouting")
        local highScore = Routing.ScoreDestination("tr:1", { ca = { worldRole = "roaming" } }, {
            settlementID = "town:high", position = { x = 100, y = 100 },
        }, { originX = 100, originY = 100 })
        local lowScore = Routing.ScoreDestination("tr:1", { ca = { worldRole = "roaming" } }, {
            settlementID = "town:low", position = { x = 100, y = 100 },
        }, { originX = 100, originY = 100 })
        T.truthy(highScore > lowScore, "high-demand settlement outscores oversupplied settlement")

        -- Revisit cooldown penalty prevents A<->B ping-pong
        local penalized = Routing.ScoreDestination("tr:1", {
            ca = { worldRole = "roaming", recentSettlements = { "town:high" } },
        }, {
            settlementID = "town:high", position = { x = 100, y = 100 },
        }, { originX = 100, originY = 100 })
        T.truthy(penalized < highScore, "recently visited settlement receives revisit cooldown penalty")

        -- Custom factor extension works cleanly
        Routing.RegisterFactor("test_bonus", function(ctx)
            return ctx.settlementID == "town:low" and 5 or 0
        end)
        local boosted = Routing.ScoreDestination("tr:1", { ca = { worldRole = "roaming" } }, {
            settlementID = "town:low", position = { x = 100, y = 100 },
        }, { originX = 100, originY = 100 })
        Routing.UnregisterFactor("test_bonus")
        T.truthy(boosted > lowScore, "custom RegisterFactor adjusts destination score")

        -- PushRecentSettlement stays bounded to 3 unique IDs
        local ring = Routing.PushRecentSettlement(nil, "a")
        ring = Routing.PushRecentSettlement(ring, "b")
        ring = Routing.PushRecentSettlement(ring, "c")
        ring = Routing.PushRecentSettlement(ring, "d")
        ring = Routing.PushRecentSettlement(ring, "b")
        T.equal(#ring, 3, "recentSettlements ring bounded to max 3")
        T.equal(ring[1], "b", "most recent settlement is first")

        -- Rendezvous arrival clears route and transitions cleanly to idle (no settlement_required error)
        local rec = {
            id = "tr:rz",
            s = "READY",
            ca = { actorID = "actor:rz", provider = "test_rz", worldManaged = true, worldRole = "roaming" },
        }
        DTCommon.TraderService = {
            GetRecord = function(id) return id == "tr:rz" and rec or nil end,
            ForEach = function(fn) fn("tr:rz", rec) end,
            MarkSettlementVisit = function() return { ok = true } end,
        }
        local arrivedFlag = false
        local emittedEvents = {}
        local Providers = require("DTCommon/DTCommon_TraderProviderRegistry")
        Providers.Register("test_rz", {
            getPosition = function() return { x = 0, y = 0, z = 0 } end,
            startMovement = function(_, _, req)
                return { status = "en_route", journeyID = req.journeyID, kind = "RENDEZVOUS" }
            end,
            pollMovement = function()
                if arrivedFlag then return { status = "arrived", kind = "RENDEZVOUS" } end
                return { status = "en_route" }
            end,
        })
        local World = require("DTCommon/DTCommon_TraderWorld")
        local unsub = World.SubscribeJourneyEvents(function(kind, payload)
            emittedEvents[#emittedEvents + 1] = { kind = kind, traderID = payload and payload.traderID }
        end)
        local routed, routeErr = World.RouteToPosition("tr:rz", { x = 120, y = 0, z = 0 }, { now = 10 })
        T.truthy(routed and not routeErr, "RouteToPosition starts rendezvous journey")
        T.equal(rec.ca.journeyKind, "rendezvous", "journeyKind marked as rendezvous")
        T.equal(rec.ca.route.active, true, "route.active set while en route")

        arrivedFlag = true
        local advStatus, advReason = World.AdvanceTrader("tr:rz", 12)
        unsub()
        T.equal(advStatus, "arrived", "rendezvous arrival completes cleanly")
        T.equal(advReason, "rendezvous_waiting", "rendezvous arrival transitions into waiting window")
        T.equal(rec.ca.lifecycleState, "waiting", "rendezvous arrival sets lifecycleState to waiting")
        T.equal(rec.ca.route.waiting, true, "rendezvous arrival marks route.waiting during hold window")
        T.equal(rec.ca.journeyKind, "rendezvous", "rendezvous arrival preserves journeyKind while waiting")
        T.equal(emittedEvents[#emittedEvents].kind, "arrived_rendezvous", "emits arrived_rendezvous event")
    end)

    T.test("conversation_hold_and_autoclose", function()
        local commands = {}
        local closed = { convo = 0, trade = 0, char = 0, dismissed = 0, notice = nil }
        local activeGroup = {
            id = "grp:hold:1",
            memberActorIDs = { "actor:hold:1" },
            journey = { journeyID = "j:hold:1", state = "en_route", lastAdvancedAt = 10 },
        }
        local upserted = nil
        local fakeWorld = {
            UpsertGroup = function(_, g)
                upserted = g
                activeGroup = g
                return g
            end,
        }
        local fakeRuntime = {
            GetRegistry = function() return fakeWorld end,
            FindGroupForActor = function(aid)
                if aid == "actor:hold:1" then return activeGroup end
            end,
            MarkDirty = function() return true end,
            GetActorRegistry = function() return nil end,
        }
        package.preload["DTAbstract/DTAbstract_SurvivorWorldRuntime"] = function()
            return fakeRuntime
        end
        package.preload["PsychopatzCore/Travel/PsychopatzTravel"] = function()
            return {
                Registry = {
                    Advance = function(_, _, now)
                        activeGroup.journey.lastAdvancedAt = now
                        return activeGroup
                    end,
                },
            }
        end
        DTAbstract = { SurvivorWorldRuntime = fakeRuntime }
        DTCommon = {
            TraderProviders = { Register = function() end },
            TraderService = {
                GetRecord = function()
                    return { ca = { actorID = "actor:hold:1", provider = "DTAbstract" } }
                end,
            },
            TraderConversation = { Open = function() return { spec = {} } end },
            TraderNotification = {
                Dismiss = function(id)
                    if id == "dt_nearby:tr:hold:1" then closed.dismissed = closed.dismissed + 1 end
                end,
            },
            TraderManager = {
                SetNotice = function(msg) closed.notice = msg end,
            },
        }
        local Provider = T.load("DTAbstract", "server", "DTAbstract/DTAbstract_TraderWorldProvider.lua")
        local rec = { ca = { actorID = "actor:hold:1", provider = "DTAbstract" } }
        local player = { getUsername = function() return "alice" end }

        Provider.HoldForConversation("tr:hold:1", rec, player, 12, 100)
        T.truthy(Provider.IsConversationHeld("tr:hold:1", rec, 12, 105), "hold stays active within TTL")
        T.equal(upserted.journey.state, "paused", "journey pauses while talking")
        local pausedPoll = Provider.pollMovement("tr:hold:1", rec, { now = 13 })
        T.equal(pausedPoll.status, "paused", "pollMovement stays paused during hold")

        Provider.ReleaseConversationHold("tr:hold:1", rec, player, 15, 110)
        T.falsy(Provider.IsConversationHeld("tr:hold:1", rec, 15, 110), "hold clears on release")
        T.equal(activeGroup.journey.state, "en_route", "journey resumes previous state on release")
        T.equal(activeGroup.journey.lastAdvancedAt, 15, "journey resets lastAdvancedAt to avoid teleport jump")

        Provider.HoldForConversation("tr:hold:1", rec, player, 16, 200)
        T.equal(activeGroup.journey.state, "paused", "second hold re-pauses journey")
        T.equal(activeGroup.journey.failureReason, "dt_conversation_hold", "pause reason tagged for crash recovery")
        T.falsy(Provider.IsConversationHeld("tr:hold:1", rec, 18, 250), "expired hold auto-releases")
        T.equal(activeGroup.journey.state, "en_route", "expired hold restores journey state")
        T.equal(activeGroup.journey.failureReason, nil, "pause reason cleared on release")

        -- Simulate server restart: persisted journey is paused with dt_conversation_hold,
        -- but in-memory _conversationHolds is empty.
        Provider._conversationHolds = {}
        activeGroup.journey.state = "paused"
        activeGroup.journey.failureReason = "dt_conversation_hold"
        local recoveredPoll = Provider.pollMovement("tr:hold:1", rec, { now = 20 })
        T.equal(recoveredPoll.status, "en_route", "orphaned paused journey auto-recovers on poll")
        T.equal(activeGroup.journey.state, "en_route", "orphaned journey state restored")
        T.equal(activeGroup.journey.failureReason, nil, "orphaned pause reason cleared")

        getSpecificPlayer = function() return player end
        sendClientCommand = function(_, mod, cmd, args)
            commands[#commands + 1] = { mod = mod, cmd = cmd, args = args }
        end
        local shownAlerts = {}
        PsychopatzCore = {
            ActorNotifications = {
                Show = function(def) shownAlerts[#shownAlerts + 1] = def; return true end,
            },
            Conversation = {
                instance = { spec = { npcID = "actor:hold:1", context = { traderID = "tr:hold:1" } } },
                Close = function()
                    closed.convo = closed.convo + 1
                    PsychopatzCore.Conversation.instance = nil
                end,
            },
            UI = {
                TradeWindow = {
                    instance = { transferEndpoint = { id = "tr:hold:1" } },
                    Close = function()
                        closed.trade = closed.trade + 1
                        PsychopatzCore.UI.TradeWindow.instance = nil
                    end,
                },
            },
            CharacterWindow = {
                instance = { actorID = "actor:hold:1" },
                Reset = function()
                    closed.char = closed.char + 1
                    PsychopatzCore.CharacterWindow.instance = nil
                end,
            },
        }
        local Bridge = T.load("DTAbstract", "client", "DTAbstract/DTAbstract_CoreConversation.lua")
        Bridge.ActiveNearby = { traderID = "tr:hold:1", actorID = "actor:hold:1", lastHeartbeatAt = 0 }
        T.truthy(Bridge.IsNearbyUIOpen("tr:hold:1", "actor:hold:1"), "detects open nearby UI")
        Bridge.CloseNearbyUI("tr:hold:1", "out_of_range")
        T.equal(closed.convo, 1, "auto-closes conversation view")
        T.equal(closed.trade, 1, "auto-closes trade window")
        T.equal(closed.char, 1, "auto-closes character window")
        T.equal(closed.dismissed, 1, "dismisses stale nearby toast")
        T.equal(Bridge.ActiveNearby, nil, "clears active nearby session")
        T.equal(closed.notice, "Trader is out of range.", "sets out-of-range notice")
        T.equal(#shownAlerts, 1, "shows non-persistent auto-close toast alert")
        T.equal(shownAlerts[1].persistent, false, "auto-close alert is non-persistent")
        T.equal(commands[#commands].cmd, "ConversationHoldRelease", "releases server hold on close")
    end)
end)

return T.finish("dt_abstract_standalone.abstract_standalone_provider")
