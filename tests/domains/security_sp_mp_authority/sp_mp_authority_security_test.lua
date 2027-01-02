-- Consolidated DynamicTrading domain test suite: security_sp_mp_authority/sp_mp_authority_security (5 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("security_sp_mp_authority.sp_mp_authority_security", function()
    T.test("common_client_command_filter", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local handlers = {}
        Events = {
            OnServerCommand = {
                Add = function(callback)
                    handlers[#handlers + 1] = callback
                end,
            },
        }

        local previousPrint = print
        local logs = {}
        print = function(...)
            logs[#logs + 1] = table.concat({ ... }, " ")
        end

        DTCommon = {
            MOD_ID = "DTCommon",
            TradePresentations = {
                Open = function() return false end,
                UpdateSnapshot = function() return false end,
                HandleResult = function() return false end,
            },
        }

        local Client = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_Client.lua"
        )
        T.truthy(Client, "DTCommon client module failed to load")

        for _, callback in ipairs(handlers) do
            callback("DTCommon", "TraderDebugSpawnResult", {
                accepted = true,
                pending = true,
                requestID = "dt_debug_spawn:1",
                position = { x = 10724, y = 10619, z = 0 },
                reason = "queued",
            })
        end

        print = previousPrint
        for _, line in ipairs(logs) do
            T.falsy(
                string.find(line, "server_command_missing_trader", 1, true),
                "debug spawn response was misclassified as a missing trader"
            )
        end
    end)

    T.test("provider_hotswap_persistence", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local Actors = require "PsychopatzCore/Actors/PC_Actors"
        local ActorInventory = Actors.Inventory
        local Knowledge = require "PsychopatzCore/Actors/PC_ActorKnowledge"
        local Json = require "PsychopatzCore/Serialization/PC_Json"
        local ActorService = require
            "PsychopatzCore/Conversation/PC_ActorConversationService"
        local Router = require "PsychopatzCore/ConvoEngine/DialogueRouter"
        local State = require "PsychopatzCore/ConvoEngine/DialogueState"


        local function firstInventoryItemID(payload)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            local items = ledger:List()
            T.truthy(items[1], "inventory item required")
            return items[1].itemId
        end

        local data = { t = {} }
        local touched = 0
        local transmitted = 0
        local stock = {}

        DTCommon = {
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
            Storage = {
                IsAuthority = function() return true end,
                GetData = function() return data end,
                Touch = function() touched = touched + 1 end,
                Transmit = function() transmitted = transmitted + 1 end,
                LoadInventory = function() return stock end,
                SaveInventory = function() return true end,
            },
            TraderStock = {
                SaveAndTransmit = function() end,
                SnapshotItems = function() return {} end,
            },
            TraderSupport = {},
        }
        DTCommon.TraderSupport.Bounded = function(value, maximum)
            value = tostring(value or "")
            return #value > maximum and string.sub(value, 1, maximum) or value
        end

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        T.load("DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        local TraderService = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        local abstract = dofile(T.repository
            .. "/Contents/mods/DTAbstract/" .. T.runtime("DTAbstract") .. "/media/lua/shared/DTAbstract/"
            .. "DTAbstract_CoreProvider.lua")
        local hoomans = T.load(
            "DTLive", "shared", "DTLive/DTLive_CoreProvider.lua")

        local core = { Actors = Actors }
        local registry = Actors.NewRegistry()
        local actorID = "npc:c5:portable-trader"
        local traderID = "trader:c5:portable"
        local actor, reason = registry:Create({
            actorId = actorID,
            identitySeed = "c5-portable-trader-seed",
            starterItems = {
                { fullType = "Base.Bandage", quantity = 2 },
            },
            social = {
                relationships = {
                    ["player:user:alice"] = {
                        target = "player:user:alice",
                        approval = 31,
                        respect = 17,
                        familiarity = 9,
                    },
                },
            },
        })
        T.truthy(actor, reason)

        local knowledge = Knowledge.Record(actor.knowledge, {
            playerKey = "alice",
            factID = "safehouse",
            value = "north",
            status = "confirmed",
            confidence = 0.9,
            discoveredAt = 10,
            evidence = { id = "c5-alice-safehouse", sourceType = "conversation" },
        }, "server")
        T.truthy(knowledge, "alice Knowledge record")
        knowledge = Knowledge.Record(knowledge, {
            playerKey = "bob",
            factID = "safehouse",
            value = "east",
            status = "suspected",
            confidence = 0.4,
            discoveredAt = 11,
            evidence = { id = "c5-bob-safehouse", sourceType = "conversation" },
        }, "server")
        T.truthy(knowledge, "bob Knowledge record")
        actor, reason = registry:Commit(actorID, { knowledge = knowledge }, actor.revision)
        T.truthy(actor, reason)

        local record = {
            n = "Portable Trader",
            r = "merchant",
            c = "c5-caravan",
            s = "READY",
            a = 1,
            b = 777,
            v = 9,
            ca = Policy.New({ actorID = actorID }),
        }
        data.t[traderID] = record
        local bound, bindReason = TraderService.BindActor(traderID, actorID)
        T.truthy(bound, bindReason)

        local function commit(nextActor, previous)
            local committed, commitReason = registry:Commit(actorID, {
                providerLease = nextActor.providerLease,
            }, previous.revision)
            T.truthy(committed, commitReason)
            return committed
        end

        local function syncLease(nextActor, abstractAccess, bodyID)
            local lease = nextActor.providerLease
            local synced, syncReason = TraderService.SetProviderLease(traderID, {
                actorID = actorID,
                provider = lease.provider,
                state = lease.state,
                leaseID = lease.leaseID,
                revision = lease.revision,
                bodyID = bodyID or lease.bodyID,
            })
            T.truthy(synced, syncReason)
            record.a = abstractAccess and 1 or 0
            record.p = bodyID
        end

        -- Abstract radio provider.
        local previous = actor
        actor, reason = abstract.Acquire(actor, core, {
            owner = "dtabstract:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 1,
        })
        T.truthy(actor, reason)
        actor = commit(actor, previous)
        syncLease(actor, true)
        T.equal(record.ca.actorID, actorID, "trader binding keeps actor ID")

        -- A stale radio-side transition cannot mutate the Core lease.
        local stale, staleReason = abstract.Release(actor, core, {
            owner = "dtabstract:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision - 1,
            now = 2,
        })
        T.equal(stale, nil, "stale provider transition rejected")
        T.equal(staleReason, "provider_revision_conflict",
            "stale provider transition reason")

        previous = actor
        actor, reason = abstract.Release(actor, core, {
            owner = "dtabstract:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 3,
        })
        T.truthy(actor, reason)
        actor = commit(actor, previous)
        syncLease(actor, true)

        -- Physical provider takes the same lease and actor without rerolling state.
        previous = actor
        actor, reason = hoomans.Acquire(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 4,
        })
        T.truthy(actor, reason)
        actor = commit(actor, previous)
        syncLease(actor, false)

        local bodyCount = 0
        local body
        local rejected, rejectedReason = hoomans.Materialize(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 5,
            bodyFactory = function()
                bodyCount = bodyCount + 1
                return "body:c5:rejected", { id = "body:c5:rejected" }
            end,
            applyProjection = function()
                return false
            end,
            cleanup = function()
                bodyCount = bodyCount - 1
            end,
        })
        T.equal(rejected, nil, "failed body projection rejects transition")
        T.equal(rejectedReason, "body_projection_rejected",
            "failed body projection reason")
        T.equal(bodyCount, 0, "failed projection cleans up its body")
        T.equal(actor.providerLease.state, "abstract",
            "failed projection does not strand materialized lease")

        local materialized, materializeReason = hoomans.Materialize(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 6,
            bodyFactory = function()
                bodyCount = bodyCount + 1
                return "body:c5:merchant", { id = "body:c5:merchant" }
            end,
            applyProjection = function(_, projection)
                return projection.actorId == actorID
                    and projection.identity.identitySeed == "c5-portable-trader-seed"
            end,
        })
        T.truthy(materialized, materializeReason)
        body = materialized.body
        T.equal(materialized.bodyID, "body:c5:merchant", "one physical body ID")
        T.equal(actor.providerLease.state, "abstract",
            "caller retains pre-transition actor until commit")
        actor = commit(materialized.actor, actor)
        syncLease(actor, false, materialized.bodyID)
        T.equal(actor.providerLease.state, "materialized", "physical lease state")
        T.equal(bodyCount, 1, "one physical body exists")
        local duplicateBody, duplicateBodyReason = hoomans.Materialize(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            bodyFactory = function()
                bodyCount = bodyCount + 1
                return "body:c5:duplicate", { id = "body:c5:duplicate" }
            end,
        })
        T.equal(duplicateBody, nil, "duplicate materialization rejected")
        T.equal(duplicateBodyReason, "body_lease_active",
            "duplicate materialization reason")
        T.equal(bodyCount, 1, "duplicate materialization spawns no body")

        previous = actor
        local dematerialized, dematerializeReason = hoomans.Dematerialize(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            body = body,
            bodyID = materialized.bodyID,
            now = 7,
            persist = function(projection)
                return projection.personalInventory ~= nil
                    and projection.social ~= nil
            end,
            cleanup = function()
                bodyCount = bodyCount - 1
            end,
        })
        T.truthy(dematerialized, dematerializeReason)
        actor = commit(dematerialized.actor, previous)
        syncLease(actor, false)
        T.equal(bodyCount, 0, "dematerialization removes exactly one body")

        previous = actor
        actor, reason = hoomans.Release(actor, core, {
            owner = "dtlive:c5",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 8,
        })
        T.truthy(actor, reason)
        actor = commit(actor, previous)
        syncLease(actor, false)

        previous = actor
        actor, reason = abstract.Acquire(actor, core, {
            owner = "dtabstract:c5:return",
            authority = "server",
            expectedRevision = actor.providerLease.revision,
            now = 9,
        })
        T.truthy(actor, reason)
        actor = commit(actor, previous)
        syncLease(actor, true)

        T.equal(record.ca.actorID, actorID, "return keeps one actor binding")
        T.equal(record.ca.provider, "DTAbstract", "return provider")
        T.equal(record.ca.providerState, "abstract", "return provider state")
        T.equal(record.b, 777, "merchant budget is not copied into actor")
        T.equal(record.v, 9, "merchant stock version is not changed")
        T.truthy(touched > 0 and transmitted > 0, "trader lease persists")

        local conversation = ActorService.New({
            actor = actor,
            router = Router.New({
                state = State.New({
                    pendingQuestion = { id = "c5-question", topic = "home" },
                    recentSemanticEvents = {
                        { sequence = 1, topic = "home", rawText = "where do you live" },
                    },
                }),
            }),
            conversationID = "c5-continuity",
        })
        local conversationSnapshot = conversation:Snapshot()
        local resumed = ActorService.New({
            actor = actor,
            router = Router.New(),
        })
        local resumedSnapshot, resumeReason = resumed:Restore(conversationSnapshot)
        T.truthy(resumedSnapshot, resumeReason)
        T.equal(resumedSnapshot.state.pendingQuestion.id, "c5-question",
            "bounded pending question survives handoff")
        T.equal(#resumedSnapshot.state.recentSemanticEvents, 1,
            "bounded topic history survives handoff")

        local savedActors, actorSaveReason = registry:Save()
        T.truthy(savedActors, actorSaveReason)
        local fresh = Actors.NewRegistry()
        T.truthy(fresh:Load(savedActors), "actor registry reload")
        local restored = fresh:Get(actorID)
        local traderPayload = Json.Encode({ traderID = traderID, record = record })
        local traderReloaded = Json.Decode(traderPayload)
        T.equal(restored.actorId, actorID, "actor ID survives reload")
        T.equal(restored.identity.identitySeed, "c5-portable-trader-seed",
            "identity seed survives reload")
        T.equal(firstInventoryItemID(restored.personalInventory),
            firstInventoryItemID(actor.personalInventory),
            "personal inventory survives reload")
        T.equal(restored.social.relationships["player:user:alice"].approval, 31,
            "relationship survives reload")
        T.equal(Knowledge.Get(restored.knowledge, "alice", "safehouse").value,
            "north", "Alice Knowledge survives reload")
        T.equal(Knowledge.Get(restored.knowledge, "bob", "safehouse").value,
            "east", "Bob Knowledge remains isolated")
        T.equal(restored.providerLease.provider, "DTAbstract",
            "final abstract provider survives reload")
        T.equal(restored.providerLease.state, "abstract",
            "final abstract state survives reload")
        T.equal(traderReloaded.record.ca.actorID, actorID,
            "trader actor binding survives reload")
        T.equal(traderReloaded.record.ca.providerLeaseID, record.ca.providerLeaseID,
            "trader lease ID survives reload")
        T.equal(traderReloaded.record.b, 777, "trader budget survives reload")
        T.equal(traderReloaded.record.v, 9, "trader stock version survives reload")

        print("dt_provider_hotswap_persistence_smoke: PASS")
    end)

    T.test("trade_access_security", function()
        -- uses shared kernel T
        local record = {
            traderID = "settlement-near",
            s = "READY",
            a = 0,
            p = "merchant",
            l = "merchant",
            g = "faction-one",
            v = 1,
        }
        local body = {
            getX = function() return 103 end,
            getY = function() return 104 end,
            isDead = function() return false end,
        }
        local player = {
            getX = function() return 100 end,
            getY = function() return 100 end,
        }
        local radioPresent = false
        local nearbyAbstractGranted = true

        package.preload["PsychopatzCore/Inventory/PC_Inventory"] =
            function() return {} end
        package.preload["PsychopatzCore/Inventory/PC_InventoryConstants"] =
            function() return {} end
        package.preload["PsychopatzCore/Economy/PC_Currency"] =
            function() return {} end

        PsychopatzCore = {
            RadioDeviceState = {
                FindActivePlayerDevice = function()
                    return radioPresent and {} or nil
                end,
            },
        }
        DTCommon = {
            STATUS_READY = "READY",
            Storage = {
                IsAuthority = function() return true end,
                LoadInventory = function() return {} end,
            },
            TraderStock = {
                SnapshotItems = function() return {} end,
            },
            TraderSupport = {},
            TraderService = {},
        }
        PH = {
            Registry = {
                GetLiveZombie = function(id)
                    return id == "merchant" and body or nil
                end,
                Get = function(id)
                    return id == "merchant" and { id = id } or nil
                end,
            },
            Factions = {
                GetNPCAffiliation = function()
                    return { role = "trader", factionID = "faction-one" }
                end,
            },
        }
        DTLive = { MOD_ID = "DTLive", SPAWN_COMMAND = "SpawnTrader" }
        Events = { OnClientCommand = { Add = function() end } }

        T.load("DTLive", "server", "DTLive/DTLive_Server.lua")
        DTCommon.Integrations = {
            ApplyCapacity = function() return nil, nil, "unhandled" end,
            ResolveDisplayName = function() return nil, "unhandled" end,
            ValidateTraderAccess = function(current, currentRecord, mode)
                if currentRecord.a == 1 and mode == "nearby" then
                    if nearbyAbstractGranted then
                        return true, true
                    end
                    return true, false, "access_denied"
                end
                local allowed, reason =
                    DTLive.ValidateTraderAccess(current, currentRecord)
                return true, allowed, reason
            end,
        }
        local Service = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        DTCommon.TraderService.GetRecord = function() return record end
        DTCommon.TraderService.Get = function(_, id)
            return { traderID = id, stockVersion = record.v, items = {} }
        end

        local snapshot, reason = Service.Snapshot(record.traderID, player)
        T.truthy(snapshot, "nearby physical merchant is permitted: " .. tostring(reason))
        T.equal(reason, nil, "nearby physical merchant has no denial reason")

        body.getX = function() return 200 end
        body.getY = function() return 200 end
        local denied, deniedReason = Service.Snapshot(record.traderID, player)
        T.falsy(denied, "far physical merchant is denied")
        T.equal(deniedReason, "access_denied", "far physical denial is explicit")

        body.getX = function() return 103 end
        body.getY = function() return 104 end
        PH.Factions.GetNPCAffiliation = function()
            return { role = "guard", factionID = "faction-one" }
        end
        local wrongRole, wrongRoleReason = Service.Snapshot(record.traderID, player)
        T.falsy(wrongRole, "wrong-role nearby body is denied")
        T.equal(wrongRoleReason, "merchant_role_invalid",
            "wrong role does not grant trade access")

        record.a = 1
        record.p = "abstract-only"
        PH.Factions.GetNPCAffiliation = function()
            return { role = "trader", factionID = "faction-one" }
        end
        radioPresent = false
        local noRadioTalk, noRadioTalkReason = Service.ValidateTalkAccess(
            player, record.traderID, "radio")
        T.falsy(noRadioTalk, "abstract radio Talk requires an active radio")
        T.equal(noRadioTalkReason, "radio_required", "radio Talk denial is explicit")
        radioPresent = true
        local remoteTalk, remoteTalkReason = Service.ValidateTalkAccess(
            player, record.traderID, "radio")
        T.truthy(remoteTalk, "abstract radio Talk is allowed with an active radio")
        T.equal(remoteTalkReason, nil, "remote Talk has no denial reason")

        -- Grounded parity: trading (Snapshot) strictly requires proximity, never remote radio.
        nearbyAbstractGranted = false
        local remoteTrade, remoteTradeReason = Service.Snapshot(record.traderID, player)
        T.falsy(remoteTrade, "abstract trade Snapshot must reject remote radio access")
        T.equal(remoteTradeReason, "access_denied", "remote trade denial is explicit")
        nearbyAbstractGranted = true
        local nearbyTrade, nearbyTradeReason = Service.Snapshot(record.traderID, player)
        T.truthy(nearbyTrade, "abstract trade Snapshot is allowed when nearby")
        T.equal(nearbyTradeReason, nil, "nearby trade Snapshot has no denial reason")

        nearbyAbstractGranted = true
        local nearby, nearbyReason = Service.ValidateTalkAccess(
            player, record.traderID, "nearby")
        T.truthy(nearby,
            "abstract nearby Talk must use the proximity authorization contract")
        T.equal(nearbyReason, nil,
            "abstract nearby Talk returned an unexpected denial")

        nearbyAbstractGranted = false
        local farNearby, farNearbyReason = Service.ValidateTalkAccess(
            player, record.traderID, "nearby")
        T.falsy(farNearby,
            "abstract nearby Talk must deny a stale/out-of-range contact")
        T.equal(farNearbyReason, "access_denied",
            "abstract nearby Talk denial must remain explicit")
    end)

    T.test("trade_transport_access", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local sent = {}
        local player = { id = "player:one" }
        getSpecificPlayer = function() return player end
        sendClientCommand = function(current, module, command, payload)
            sent[#sent + 1] = {
                current = current,
                module = module,
                command = command,
                payload = payload,
            }
        end
        Events = { OnServerCommand = { Add = function() end } }

        DTCommon = {
            MOD_ID = "DynamicTrading",
            TradePresentations = {},
        }

        local Client = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_Client.lua"
        )

        T.truthy(Client.RequestSnapshot("trader:transport", {
            mode = "physical",
            npcID = "npc:guard",
            actorID = "actor:guard",
        }), "snapshot request was accepted")
        T.equal(sent[1].payload.mode, "physical",
            "snapshot transport keeps the conversation access mode")
        T.equal(sent[1].payload.npcID, "npc:guard",
            "snapshot transport keeps the contacted NPC")
        T.equal(sent[1].payload.actorID, "actor:guard",
            "snapshot transport keeps the canonical actor")

        print("dt_trade_transport_access_smoke: PASS")
    end)

    T.test("unified_sp_mp_dual_profile", function()
        -- Dual-profile (Profile A Standalone PH==nil + Profile B Expanded ProjectHoomans)
        -- SP & Delayed-Connect Dedicated MP parity smoke for DynamicTrading.
        -- uses shared kernel T
        local function buildEnv(mode, expanded)
            for k in pairs(package.loaded) do
                if string.find(k, "^PsychopatzCore/")
                    or string.find(k, "^DTCommon/")
                    or string.find(k, "^DTAbstract/")
                    or string.find(k, "^DTLive/")
                    or string.find(k, "^PH/")
                then
                    package.loaded[k] = nil
                end
            end

            local CORE_COMMON = T.path("PsychopatzCore", "common", "")
            local CORE_SHARED = T.path("PsychopatzCore", "shared", "")
            local CORE_SERVER = T.path("PsychopatzCore", "server", "")
            local DTCOMMON_SHARED = T.path("DTCommon", "shared", "")
            local DTCOMMON_SERVER = T.path("DTCommon", "server", "")
            local DTABSTRACT_SERVER = T.path("DTAbstract", "server", "")
            local DTLIVE_SHARED = T.path("DTLive", "shared", "")
            local DTLIVE_SERVER = T.path("DTLive", "server", "")
            local PH_SERVER = T.path("ProjectHoomans", "server", "")
            package.path = table.concat({
                CORE_COMMON .. "?.lua",
                CORE_SHARED .. "?.lua",
                CORE_SERVER .. "?.lua",
                DTCOMMON_SHARED .. "?.lua",
                DTCOMMON_SERVER .. "?.lua",
                DTABSTRACT_SERVER .. "?.lua",
                DTLIVE_SHARED .. "?.lua",
                DTLIVE_SERVER .. "?.lua",
                PH_SERVER .. "?.lua",
                package.path,
            }, ";")

            local eventCallbacks = {}
            local function makeEvent(name)
                eventCallbacks[name] = {}
                return {
                    Add = function(fn) eventCallbacks[name][#eventCallbacks[name] + 1] = fn end,
                    Remove = function(fn)
                        local list = eventCallbacks[name]
                        for i = #list, 1, -1 do
                            if list[i] == fn then table.remove(list, i) end
                        end
                    end,
                    Fire = function(...)
                        local copy = {}
                        for i = 1, #eventCallbacks[name] do copy[i] = eventCallbacks[name][i] end
                        for i = 1, #copy do copy[i](...) end
                    end,
                }
            end

            Events = {
                OnInitGlobalModData = makeEvent("OnInitGlobalModData"),
                OnServerStarted = makeEvent("OnServerStarted"),
                OnGameStart = makeEvent("OnGameStart"),
                OnCreatePlayer = makeEvent("OnCreatePlayer"),
                OnClientCommand = makeEvent("OnClientCommand"),
                OnServerCommand = makeEvent("OnServerCommand"),
                OnResetLua = makeEvent("OnResetLua"),
                OnSave = makeEvent("OnSave"),
                OnTick = makeEvent("OnTick"),
                OnPreUIDraw = makeEvent("OnPreUIDraw"),
            }

            local modData = {}
            ModData = {
                getOrCreate = function(key)
                    modData[key] = modData[key] or {}
                    return modData[key]
                end,
                get = function(key) return modData[key] end,
            }

            local socketSent = {}
            local loopbackReceived = {}
            sendServerCommand = function(a1, a2, a3, a4)
                if a4 ~= nil then
                    socketSent[#socketSent + 1] = { player = a1, module = a2, command = a3, payload = a4 }
                else
                    socketSent[#socketSent + 1] = { player = nil, module = a1, command = a2, payload = a3 }
                end
            end
            sendClientCommand = function() end
            triggerEvent = function(evName, mod, cmd, payload)
                if Events[evName] then Events[evName].Fire(mod, cmd, payload) end
            end
            Events.OnServerCommand.Add(function(mod, cmd, payload)
                loopbackReceived[#loopbackReceived + 1] = { module = mod, command = cmd, payload = payload }
            end)

            local isDedicated = (mode == "DEDICATED_MP")
            isClient = function() return false end
            isServer = function() return isDedicated end

            local hero = {
                id = mode .. "_trader_hero",
                getX = function() return 10600 end,
                getY = function() return 9700 end,
                getZ = function() return 0 end,
                getUsername = function() return "TraderHero" end,
                getOnlineID = function() return isDedicated and 5 or 0 end,
            }
            local localPlayers = isDedicated and {} or { [0] = hero }
            local onlinePlayers = {}
            getNumActivePlayers = function() return isDedicated and 0 or 1 end
            getSpecificPlayer = function(idx) return localPlayers[idx or 0] end
            getOnlinePlayers = function()
                return {
                    size = function() return #onlinePlayers end,
                    get = function(_, i) return onlinePlayers[i + 1] end,
                }
            end
            getGameTime = function() return { getWorldAgeHours = function() return 18.0 end } end
            getTimeInMillis = function() return 50000 end
            WorldGenParams = { INSTANCE = { getSeedString = function() return "DT-DUAL-PROFILE-SEED" end } }

            -- Clear globals before loading
            PsychopatzCore = nil
            PH = nil
            DTCommon = nil
            DTAbstract = nil
            DTLive = nil

            require "PsychopatzCore/00_PsychopatzCore_Init"
            local CoreActors = require "PsychopatzCore/Actors/PC_Actors"
            PsychopatzCore.Actors = CoreActors
            CoreActors.DefaultRegistry = CoreActors.NewRegistry()
            local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorld"
            PsychopatzCore.SurvivorWorld = SurvivorWorld
            require "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldBootstrapServer"

            return {
                isDedicated = isDedicated,
                hero = hero,
                setOnline = function(list) onlinePlayers = list end,
                socketSent = socketSent,
                loopbackReceived = loopbackReceived,
            }
        end

        -- =========================================================================
        -- PROFILE A: Standalone DynamicTrading (PH == nil) — SP & Dedicated MP
        -- =========================================================================
        local function runStandaloneProfile(mode)
            local env = buildEnv(mode, false)
            T.equal(PH, nil, mode .. " Standalone: PH must be nil")

            DTCommon = { MOD_ID = "DTCommon", TRADER_PROFILE_ID = "DT.trader" }
            local traders = {}
            DTCommon.Storage = {
                IsAuthority = function() return PsychopatzCore.RuntimeRole.HasServerAuthority() end,
                GetData = function() return { v = 1, r = 1, t = traders } end,
                GetMarketData = function() return { schemaVersion = 1, revision = 1, markets = {} } end,
                GetEventData = function() return { schemaVersion = 1, revision = 1, events = {} } end,
            }
            DTCommon.TraderService = {
                ForEach = function(cb)
                    for id, rec in pairs(traders) do cb(id, rec) end
                end,
            }
            DTCommon.TraderWorld = {
                INTERVAL_HOURS = 1,
                Tick = function() return { managed = 1, spawned = 1 } end,
            }

            local StorageSync = require "DTCommon/DTCommon_StorageSync"
            local WorldRuntime = require "DTCommon/DTCommon_TraderWorldRuntime"
            local SurvivorRuntime = require "DTAbstract/DTAbstract_SurvivorWorldRuntime"

            Events.OnServerStarted.Fire()

            if env.isDedicated then
                T.equal(PsychopatzCore.WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
                    "Standalone MP 0-player holds at PERSISTENCE_LOADED")
                for _ = 1, 50 do PsychopatzCore.TickBus.Pump() end
                T.equal(PsychopatzCore.WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
                    "Standalone MP 50 idle ticks stay at PERSISTENCE_LOADED")
                env.setOnline({ env.hero })
                for _ = 1, 20 do PsychopatzCore.TickBus.Pump() end
            end

            T.equal(PsychopatzCore.WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
                mode .. " Standalone: reaches SIMULATION_ACTIVE")
            local reg = SurvivorRuntime.GetRegistry()
            T.truthy(reg ~= nil, mode .. " Standalone: DTAbstract bootstrapped Core SurvivorWorld with PH==nil")
            local counts = reg:Counts()
            T.truthy(counts.communities > 0 and counts.groups > 0,
                mode .. " Standalone: communities and caravan groups created without ProjectHoomans")
            T.truthy(WorldRuntime.LastSummary ~= nil and WorldRuntime.LastSummary.spawned == 1,
                mode .. " Standalone: DTCommon.TraderWorldRuntime ticked at SIMULATION_ACTIVE")

            -- StorageSync projection flush via PC_Transport
            traders["dt_standalone_1"] = { n = "Sam", ca = { provider = "DTAbstract", actorID = "a1" } }
            StorageSync.MarkDirty("traders")
            local sent = StorageSync.Flush(true)
            if env.isDedicated then
                T.equal(sent, 1, "Standalone MP StorageSync flushed via PC_Transport socket")
                T.equal(#env.socketSent, 1, "Standalone MP emitted 1 socket projection")
            else
                T.equal(sent, 0, "Standalone SP StorageSync skips redundant MP broadcast")
            end
        end

        -- =========================================================================
        -- PROFILE B: Expanded DynamicTrading + ProjectHoomans (DTLive) — SP & MP
        -- =========================================================================
        local function runExpandedProfile(mode)
            local env = buildEnv(mode, true)

            -- Load ProjectHoomans WorldSeedCommitted event
            require "PH/Director/Population/PopulationDirector/PH_WorldPopulationEvents"
            local factions = {}
            local npcs = {}
            local savedTraders = {}
            PH.Const = { PRESENCE_LIVE = "live" }
            PH.Registry = { Get = function(id) return npcs[id] end }
            PH.Factions = {
                Create = function(spec)
                    local id = "caravan_faction_" .. tostring(#factions + 1)
                    local f = { id = id, name = spec.name, archetypeID = spec.archetypeID, status = "active", tags = spec.tags, memberIDs = {} }
                    factions[id] = f
                    factions[#factions + 1] = f
                    return true, "created", f
                end,
                Get = function(id) return factions[id] end,
                SetNPCRole = function() return true end,
                GetNPCAffiliation = function(id) return { role = id == "npc_c_1" and "trader" or "guard" } end,
            }
            PH.MobileGroupDirector = {
                MaterializeCoreGroup = function(factionID, native)
                    local ids = { "npc_c_1", "npc_c_2", "npc_c_3" }
                    for i = 1, #ids do
                        npcs[ids[i]] = { id = ids[i], alive = true, presenceState = "live", x = native.x, y = native.y, z = native.z }
                    end
                    return true, "materialized", { createdCount = 3, npcIDs = ids, pathMode = "random" }
                end,
            }

            DTCommon = { MOD_ID = "DTCommon", TRADER_PROFILE_ID = "DT.trader" }
            DTCommon.Storage = {
                IsAuthority = function() return PsychopatzCore.RuntimeRole.HasServerAuthority() end,
            }
            DTCommon.TraderGeneration = {
                RegisterProvider = function(id, def) DTCommon.TraderGeneration._providers[id] = def end,
                _providers = {},
                GenerateCanonicalGroup = function(spec)
                    return {
                        groupID = "dt.trader.caravan.1",
                        memberActorIDs = { "npc_c_1", "npc_c_2", "npc_c_3" },
                        createdActorIDs = { "npc_c_1", "npc_c_2", "npc_c_3" },
                        memberSpecs = {},
                    }
                end,
                GenerateForFaction = function(spec)
                    return DTCommon.TraderGeneration._providers[spec.provider].GenerateForFaction(spec)
                end,
                RemoveCanonicalGroup = function() end,
            }
            package.loaded["DTCommon/DTCommon_TraderGeneration"] = DTCommon.TraderGeneration

            DTCommon.TraderService = {
                Create = function(spec)
                    savedTraders[spec.traderID] = spec
                    return spec.traderID, spec
                end,
                BindFaction = function(traderID, factionID, merchantID, npcIDs)
                    savedTraders[traderID].g = factionID
                    savedTraders[traderID].p = merchantID
                    savedTraders[traderID].m = npcIDs
                    return true
                end,
                Remove = function(id) savedTraders[id] = nil end,
            }

            local caravanTicks = 0
            local caravanTickForce = nil
            DTCommon.TraderWorldRuntime = {
                Tick = function(force)
                    caravanTickForce = force == true
                    caravanTicks = caravanTicks + 1
                    local anchor = PsychopatzCore.WorldReadiness.GetAnchor()
                    DTLive.Caravan.Spawn(anchor.x + 300, anchor.y + 300, anchor.z, nil, nil, {
                        traderID = "dt.trader.caravan.world_1",
                        worldManaged = true,
                        presenceMode = "abstract",
                    })
                    return { spawned = 1 }
                end,
                PublishProjectionIfDirty = function() return true end,
            }

            local Caravan = require "DTLive/DTLive_CaravanService"

            Events.OnServerStarted.Fire()
            if env.isDedicated then
                T.equal(PsychopatzCore.WorldReadiness.GetStage(), "PERSISTENCE_LOADED",
                    "Expanded MP 0-player holds at PERSISTENCE_LOADED")
                for _ = 1, 50 do PsychopatzCore.TickBus.Pump() end
                env.setOnline({ env.hero })
                for _ = 1, 20 do PsychopatzCore.TickBus.Pump() end
            end

            T.equal(PsychopatzCore.WorldReadiness.GetStage(), "SIMULATION_ACTIVE",
                mode .. " Expanded: reaches SIMULATION_ACTIVE")

            -- ProjectHoomans PopulationDirector publishes WorldSeedCommitted -> DTLive materializes caravan!
            PH.WorldPopulation.Events.WorldSeedCommitted.Publish({
                worldAgeHours = 18.0,
                factionCount = 2,
                communityCount = 1,
                groupCount = 1,
            })

            T.equal(caravanTicks, 1, mode .. " Expanded: WorldSeedCommitted triggered DTLive caravan materialization")
            local persisted = savedTraders["dt.trader.caravan.world_1"]
            T.truthy(persisted ~= nil, mode .. " Expanded: caravan trader record persisted")
            T.equal(persisted.g, "caravan_faction_1", mode .. " Expanded: caravan bound to faction")
            T.equal(persisted.p, "npc_c_1", mode .. " Expanded: caravan bound to merchant NPC")
            T.truthy(Caravan.LastWorldSeedSummary ~= nil, mode .. " Expanded: caravan recorded WorldSeedCommitted summary")
        end

        runStandaloneProfile("SINGLEPLAYER")
        runStandaloneProfile("DEDICATED_MP")
        runExpandedProfile("SINGLEPLAYER")
        runExpandedProfile("DEDICATED_MP")
    end)

    T.test("storage_sync_per_id_delta_wire_compaction_and_gap_repair", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "shared" },
        })
        local prevServer, prevClient, prevSend = _G.isServer, _G.isClient, _G.sendServerCommand
        local prevClientSend, prevSpec = _G.sendClientCommand, _G.getSpecificPlayer
        local serverMode, clientMode = true, false
        _G.isServer = function() return serverMode end
        _G.isClient = function() return clientMode end

        local emitted, clientReqs = {}, {}
        _G.sendServerCommand = function(target, mod, cmd, args)
            if type(target) == "string" then mod, cmd, args = target, mod, cmd end
            emitted[#emitted + 1] = { mod = mod, cmd = cmd, args = args }
        end
        _G.sendClientCommand = function(_, mod, cmd, args)
            clientReqs[#clientReqs + 1] = { mod = mod, cmd = cmd, args = args }
        end
        _G.getSpecificPlayer = function() return { getOnlineID = function() return 1 end } end

        local Storage = require "DTCommon/DTCommon_Storage"
        local Sync = require "DTCommon/DTCommon_StorageSync"
        Storage.ResetForTests()
        Sync.ResetForTests()

        local data = Storage.GetData()
        for i = 1, 10 do
            local id = "tr_" .. tostring(i)
            data.t[id] = {
                n = "Trader " .. i, r = "scavenger", b = 500, s = "ready", v = 1, x = 100 + i, y = 200 + i,
                m = { "m1", "m2" },
                ca = {
                    actorID = "actor:" .. id, provider = "DTAbstract", providerState = "abstract",
                    providerBodyID = "body_" .. i, journeyID = "j_" .. i, cooldownUntil = 12,
                },
            }
        end
        data.r = 1
        Sync.MarkDirty("traders")
        T.equal(Sync.Flush(true), 1, "initial flush sends baseline")
        T.equal(emitted[1].args.mode, "full", "first broadcast is full baseline")
        -- Verify 3-way wire deduplication stripped Core-owned fields on linked actors
        local proj1 = emitted[1].args.t["tr_1"]
        T.equal(proj1.x, nil, "Core-linked trader omits duplicate x")
        T.equal(proj1.m, nil, "trader projection omits duplicate member list m")
        T.equal(proj1.ca.providerState, nil, "trader projection omits Core-owned providerState")
        T.equal(proj1.ca.cooldownUntil, 12, "trader projection keeps commercial cooldownUntil")

        -- Mutate 1 trader & delete 1 trader -> incremental per-ID delta!
        data.t["tr_2"].b = 750
        data.t["tr_10"] = nil
        Storage.Touch("tr_2", "hot")
        Sync.MarkKeyRemoved("traders", "tr_10")
        T.equal(Sync.Flush(true), 1, "incremental flush sends delta")
        local delta = emitted[2].args
        T.equal(delta.mode, "delta", "incremental flush emits delta mode")
        T.equal(delta.baseRev, 1, "delta records baseRev=1")
        T.truthy(delta.upserts["tr_2"] ~= nil and delta.upserts["tr_1"] == nil, "delta sends only dirty trader")
        T.equal(delta.removed[1], "tr_10", "delta emits removed key")

        -- Apply baseline + delta on pure MP client, then verify gap repair
        serverMode, clientMode = false, true
        Storage.ResetSession()
        T.equal(Sync.OnServerCommand(DTCommon.MOD_ID or "DTCommon", Sync.COMMAND_PROJECTION, emitted[1].args), true)
        T.equal(Sync.OnServerCommand(DTCommon.MOD_ID or "DTCommon", Sync.COMMAND_PROJECTION, delta), true)
        local cData = Storage.GetData()
        T.equal(cData.t["tr_2"].b, 750, "client applied per-ID upsert")
        T.equal(cData.t["tr_10"], nil, "client applied per-ID removal")
        T.equal(cData.t["tr_1"].b, 500, "client preserved untouched trader")

        -- Inject a revision gap -> client requests full resync
        local gapped = { channel = "traders", mode = "delta", baseRev = 99, r = 100, upserts = {} }
        T.equal(Sync.OnServerCommand(DTCommon.MOD_ID or "DTCommon", Sync.COMMAND_PROJECTION, gapped), false)
        T.equal(#clientReqs, 1, "revision gap triggered full resync request")

        Storage.ResetForTests()
        _G.isServer, _G.isClient, _G.sendServerCommand = prevServer, prevClient, prevSend
        _G.sendClientCommand, _G.getSpecificPlayer = prevClientSend, prevSpec
    end)
end)

return T.finish("security_sp_mp_authority.sp_mp_authority_security")
