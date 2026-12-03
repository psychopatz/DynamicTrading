-- Consolidated DynamicTrading domain test suite: dt_hoomans_bridge/hoomans_bridge_continuity (8 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("dt_hoomans_bridge.hoomans_bridge_continuity", function()
    T.test("abstract_core_conversation_bridge", function()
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

        local player = {}
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end

        local sent = {}
        sendClientCommand = function(current, module, command, args)
            sent[#sent + 1] = {
                player = current,
                module = module,
                command = command,
                args = args,
            }
        end

        local opened
        DTCommon = {
            TraderService = {
                GetRecord = function(id)
                    if id ~= "trader:abstract:bridge" then return nil end
                    return {
                        n = "Remote Mara",
                        ca = {
                            actorID = "actor:abstract:bridge",
                            provider = "DTAbstract",
                            providerState = "abstract",
                        },
                    }
                end,
            },
            TraderConversation = {
                Open = function(traderID, actorID, options)
                    opened = {
                        traderID = traderID,
                        actorID = actorID,
                        options = options,
                    }
                    return opened
                end,
            },
        }

        local debugResult
        DTAbstract = {
            DebugHub = {
                OnConversationResult = function(result)
                    debugResult = result
                    return result.accepted == true
                end,
            },
        }

        local Bridge = T.load(
            "DTAbstract",
            "client",
            "DTAbstract/DTAbstract_CoreConversation.lua"
        )

        local requested, reason = Bridge.Request(
            "trader:abstract:bridge",
            "debug",
            {
                actorID = "actor:abstract:bridge",
                displayName = "Remote Mara",
            }
        )
        T.truthy(requested, reason)
        T.equal(sent[1].command, "ConversationAccessRequest",
            "debug Talk uses server authorization")
        T.equal(sent[1].args.mode, "debug",
            "debug mode preserved")
        T.equal(sent[1].args.actorID, "actor:abstract:bridge",
            "selected actor was not forwarded to abstract authorization")
        T.equal(opened, nil,
            "Core conversation opened before authorization")

        for _, callback in ipairs(handlers) do
            callback("DTAbstract", "ConversationAccessResult", {
                accepted = true,
                traderID = "trader:abstract:bridge",
                actorID = "actor:abstract:bridge",
                mode = "debug",
                reason = "core_conversation_authorized",
            })
        end

        T.truthy(opened,
            "authorized bridge did not open Core conversation")
        T.equal(opened.traderID, "trader:abstract:bridge",
            "Core bridge lost trader identity")
        T.equal(opened.actorID, "actor:abstract:bridge",
            "Core bridge lost canonical actor identity")
        T.equal(opened.options.displayName, "Remote Mara",
            "Core bridge lost display-name hint")
        T.equal(opened.options.mode, "debug",
            "Core bridge lost authorization mode")
        T.truthy(debugResult and debugResult.accepted == true,
            "debug bridge did not report final conversation-open success")
        T.equal(debugResult.reason, "conversation_opened",
            "debug bridge reported authorization instead of final open result")

        opened = nil
        sent = {}
        requested = Bridge.Request(
            "trader:abstract:bridge",
            "radio"
        )
        T.truthy(requested)
        for _, callback in ipairs(handlers) do
            callback("DTAbstract", "ConversationAccessResult", {
                accepted = false,
                traderID = "trader:abstract:bridge",
                actorID = "actor:abstract:bridge",
                mode = "radio",
                reason = "radio_talk_unavailable",
            })
        end
        T.equal(opened, nil,
            "denied radio access still opened Core conversation")
        T.equal(Bridge.LastResult.reason, "radio_talk_unavailable",
            "bridge retained server denial reason")

        T.equal(PNC, nil,
            "DTAbstract Core bridge must not require ProjectHoomans globals")
    end)

    T.test("actor_lifecycle_gc_adoption", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            transmit = function() end,
        }

        local commandHandlers = {}
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnServerStarted = { Add = function() end },
            OnGameStart = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
            OnClientCommand = {
                Add = function(fn) commandHandlers[#commandHandlers + 1] = fn end,
            },
        }

        isServer = function() return true end
        isClient = function() return false end

        local worldHours = 200
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end

        local serverEvents = {}
        triggerEvent = function(eventName, moduleName, commandName, payload)
            serverEvents[#serverEvents + 1] = {
                eventName = eventName,
                moduleName = moduleName,
                commandName = commandName,
                payload = payload,
            }
        end

        -- Phase 1: Core + DTCommon + DTAbstract WITHOUT ProjectHoomans (PNC = nil)
        PNC = nil

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local GC = CoreActors.GC
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"
        local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.WorldKnowledge = WKG
        PsychopatzCore.RuntimeRole = {
            AllowsServerCode = function() return true end,
        }

        local registry = CoreActors.NewRegistry()
        CoreActors.DefaultRegistry = registry

        local dtPolicyReg = require "DTCommon/SocialPolicy/Registry"
        CoreActors.SocialPolicy.RegisterRegistry(dtPolicyReg)

        dofile(T.path("DTCommon", "shared", "DTCommon/00_DTCommon_Init.lua"))

        local Service = DTCommon.TraderService
        local Policy = DTCommon.CoreActorPolicy
        local Generation = DTCommon.TraderGeneration
        local LifecycleBridge = DTCommon.ActorLifecycle
        T.truthy(LifecycleBridge, "DTCommon.ActorLifecycle loaded via 00_DTCommon_Init")
        LifecycleBridge.RegisterGCProvider(GC)

        -- Verify 1: Rollback group/actor deletion uses HardDelete and leaves 0 tombstones
        local rbActor = assert(registry:Create({
            actorId = "actor:dt:rollback",
            identitySeed = "dt-rollback-seed",
            world = { position = { x = 100, y = 100, z = 0 } },
        }))
        local rbRemoved = Generation.RemoveCanonicalGroup({
            createdActorIDs = { rbActor.actorId },
        })
        T.truthy(rbRemoved, "RemoveCanonicalGroup succeeded")
        T.equal(registry:Get(rbActor.actorId), nil, "rollback actor removed from live records")
        T.equal(#registry:ListTombstones(), 0, "rollback deletion creates zero tombstones")
        T.equal(registry:GetLifecycleState(rbActor.actorId), "FORGOTTEN",
            "rollback actor is FORGOTTEN")

        -- Verify 2: DTAbstract commercial-role removal (RemoveTrader) leaves Core actor LIVE
        local roleActor = assert(registry:Create({
            actorId = "actor:dt:role_only",
            identitySeed = "dt-role-only",
            social = Social.NewState({
                relationships = {
                    ["player:user:bob"] = {
                        target = "player:user:bob",
                        familiarity = 25,
                        approval = 15,
                    },
                },
                memoryBank = {
                    {
                        id = "mem:role:1",
                        aboutKey = "player:user:bob",
                        eventType = "trade_fair",
                        retentionClass = "LONG",
                        refStrength = "WEAK",
                        salience = 5,
                        createdAt = worldHours,
                    },
                },
            }),
            world = { position = { x = 220, y = 220, z = 0 } },
        }))
        Service.Create({
            traderID = "trader:role_only",
            displayName = "Temporary Role Merchant",
            actorID = roleActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })

        DTAbstract = {
            SurvivorWorldRuntime = {
                GetActorRegistry = function() return registry end,
                SetActorRegistry = function() end,
                GetRegistry = function() return nil end,
                FindGroupForActor = function() return nil end,
                SelectTraderCandidate = function() return nil end,
            },
            TraderWorldProvider = {
                releaseTrader = function() return true, "released" end,
            },
        }
        T.load("DTAbstract", "shared", "DTAbstract/DTAbstract_CoreProvider.lua")
        T.load("DTAbstract", "server", "DTAbstract/DTAbstract_Server.lua")
        local adminPlayer = {}
        for _, handler in ipairs(commandHandlers) do
            handler("DTAbstract", "RemoveTrader", adminPlayer, { traderID = "trader:role_only" })
        end
        T.equal(Service.GetRecord("trader:role_only"), nil,
            "RemoveTrader deleted DT commercial listing")
        T.equal(registry:GetLifecycleState(roleActor.actorId), "LIVE",
            "commercial-role removal never retires Core actor")
        T.equal(#registry:ListTombstones(), 0,
            "commercial-role removal creates zero tombstones")
        T.truthy(Social.Get(registry:Get(roleActor.actorId).social, "player:user:bob"),
            "commercial-role removal preserves Core social history")

        -- Prepare canonical actor and WorldKnowledge fact for unreferenced retirement check
        WKG.Reset()
        local migratedFact = assert(WKG.Publish({
            factID = "fact:mig:1",
            kind = "market_event",
            topic = "market",
            text = "Westpoint needs canned food.",
        }, { now = worldHours }))
        local canonicalMig = assert(registry:Create({
            actorId = "npc_core_mig_target",
            identitySeed = "canonical-mig",
            world = { position = { x = 500, y = 600, z = 0 } },
        }))
        local AbstractProvider = T.load(
            "DTAbstract", "server", "DTAbstract/DTAbstract_TraderWorldProvider.lua"
        )
        AbstractProvider.SetActorRegistry(registry)

        -- Verify 4: Unreferenced trader retirement + WorldKnowledge clearing + GC purge + member scrub
        local unrefActor = assert(registry:Create({
            actorId = "actor:dt:dead_unreferenced",
            identitySeed = "dead-unref",
            world = { position = { x = 700, y = 700, z = 0 } },
        }))
        WKG.Acquire(unrefActor.actorId, migratedFact.factID, {
            authorized = true,
            provenance = "public",
            source = "test",
            confidence = 1,
            learnedAt = worldHours,
        })
        Service.Create({
            traderID = "trader:dead_unreferenced",
            displayName = "Unreferenced Merchant",
            actorID = unrefActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        local _, survivorDT = Service.Create({
            traderID = "trader:surviving_caravan",
            displayName = "Surviving Merchant",
            actorID = canonicalMig.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        survivorDT.m = { canonicalMig.actorId, unrefActor.actorId }

        -- Keep commercial record initially to confirm OnBeforePurge scrubs & Policy rejects
        local tsUnref = assert(LifecycleBridge.RetireTraderActor("trader:dead_unreferenced", {
            retiredAt = worldHours,
            graceHours = 12,
            reason = "death",
            keepCommercialRecord = true,
        }))
        T.equal(registry:GetLifecycleState(unrefActor.actorId), "RETIRED",
            "RetireTraderActor creates Core tombstone")
        T.equal(WKG.KnowledgeState.byActor[unrefActor.actorId], nil,
            "RetireTraderActor clears dead outgoing WorldKnowledge")
        local availOK, availErr = Policy.IsAvailable(Service.GetRecord("trader:dead_unreferenced"))
        T.falsy(availOK, "Policy.IsAvailable rejects retired trader")
        T.equal(availErr, "actor_retired", "Policy.IsAvailable returns actor_retired")
        T.equal(#Service.GetRecord("trader:surviving_caravan").m, 1,
            "OnActorRetired scrubbed dead member ref from surviving trader roster")

        worldHours = worldHours + 24
        local unrefSummary = GC.RunFull(registry, {
            authority = "server",
            now = worldHours,
            worldKnowledge = WKG,
        })
        T.truthy(unrefSummary.completed, "GC RunFull completed")
        T.equal(registry:GetLifecycleState(unrefActor.actorId), "FORGOTTEN",
            "unreferenced dead trader purged to FORGOTTEN after grace")
        T.equal(Service.GetRecord("trader:dead_unreferenced"), nil,
            "GC OnBeforePurge removed unreferenced lingering dead trader listing")

        -- Verify 5: Strong betrayal anchor & active DT debt/contract pin tombstone, then purge when settled
        local betrayerActor = assert(registry:Create({
            actorId = "actor:dt:dead_betrayer",
            identitySeed = "dead-betrayer",
            world = { position = { x = 800, y = 800, z = 0 } },
        }))
        Service.Create({
            traderID = "trader:dead_betrayer",
            displayName = "Backstabber Pete",
            actorID = betrayerActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        -- Witness actor holds STRONG betrayal anchor toward betrayerActor
        local witnessActor = assert(registry:Create({
            actorId = "actor:dt:witness",
            identitySeed = "witness",
            social = Social.NewState({
                relationships = {
                    ["actor:dt:dead_betrayer"] = {
                        target = "actor:dt:dead_betrayer",
                        trust = -70,
                        fear = 30,
                    },
                },
                memoryBank = {
                    {
                        id = "mem:betrayal:1",
                        aboutKey = "actor:dt:dead_betrayer",
                        eventType = "betrayed_player",
                        retentionClass = "ANCHOR",
                        refStrength = "STRONG",
                        salience = 95,
                        createdAt = worldHours,
                    },
                },
            }),
        }))
        assert(LifecycleBridge.RetireTraderActor("trader:dead_betrayer", {
            retiredAt = worldHours,
            graceHours = 12,
            reason = "death",
        }))
        T.equal(Service.GetRecord("trader:dead_betrayer"), nil,
            "unencumbered dead betrayer commercial listing removed immediately on RetireTraderActor")

        local obligorActor = assert(registry:Create({
            actorId = "actor:dt:dead_obligor",
            identitySeed = "dead-obligor",
            world = { position = { x = 900, y = 900, z = 0 } },
        }))
        local _, obligorRec = Service.Create({
            traderID = "trader:dead_obligor",
            displayName = "Bonded Merchant",
            actorID = obligorActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        obligorRec.obligations = {
            { id = "debt:1", active = true, counterparty = witnessActor.actorId },
        }
        assert(LifecycleBridge.RetireTraderActor("trader:dead_obligor", {
            retiredAt = worldHours,
            graceHours = 12,
            reason = "death",
        }))
        T.truthy(Service.GetRecord("trader:dead_obligor"),
            "trader record preserved while active commercial obligation exists")

        worldHours = worldHours + 24
        GC.RunFull(registry, { authority = "server", now = worldHours, worldKnowledge = WKG })
        T.equal(registry:GetLifecycleState(betrayerActor.actorId), "RETIRED",
            "betrayed dead trader tombstone retained by STRONG anchor memory")
        T.equal(registry:GetLifecycleState(obligorActor.actorId), "RETIRED",
            "obligor dead trader tombstone retained by active DT obligation")
        local obligorExplain = GC.ExplainRetention(registry, obligorActor.actorId, { now = worldHours })
        local foundDTReason = false
        for _, root in ipairs(obligorExplain.strongRoots or {}) do
            if root.providerID == "DynamicTrading.CommercialRoots"
                and root.reason == "dt_active_obligation"
            then
                foundDTReason = true
            end
        end
        T.truthy(foundDTReason, "ExplainRetention identifies DynamicTrading.CommercialRoots obligation")

        -- Settle obligation and verify obligor purges while betrayer stays pinned
        obligorRec.obligations[1].active = false
        GC.RunFull(registry, { authority = "server", now = worldHours, worldKnowledge = WKG })
        T.equal(registry:GetLifecycleState(obligorActor.actorId), "FORGOTTEN",
            "settled obligor purges to FORGOTTEN")
        T.equal(Service.GetRecord("trader:dead_obligor"), nil,
            "GC OnBeforePurge cleaned up settled obligor commercial listing")
        T.equal(registry:GetLifecycleState(betrayerActor.actorId), "RETIRED",
            "betrayer remains RETIRED while STRONG anchor survives")

        -- Verify 6: DTAbstract reconcileRecord recognizes Core RETIRED as actor_retired, never core_actor_missing
        local extDeadActor = assert(registry:Create({
            actorId = "actor:dt:external_death",
            identitySeed = "ext-dead",
            world = { position = { x = 1000, y = 1000, z = 0 } },
        }))
        local _, extDT = Service.Create({
            traderID = "trader:external_death",
            displayName = "Externally Retired Merchant",
            actorID = extDeadActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        assert(registry:Retire(extDeadActor.actorId, {
            authority = "server",
            reason = "death",
            retiredAt = worldHours,
            graceHours = 12,
        }))
        local recOK, recReason = AbstractProvider.reconcileRecord("trader:external_death", extDT)
        T.truthy(recOK, recReason)
        T.equal(recReason, "changed", "reconcileRecord transitions retired actor record")
        T.equal(extDT.ca.available, false, "external retirement marks DT record unavailable")
        T.equal(extDT.ca.availabilityReason, "actor_retired",
            "reconcileRecord uses actor_retired instead of core_actor_missing")
        T.equal(extDT.ca.lifecycleState, "retired", "reconcileRecord sets lifecycleState = retired")
        T.equal(extDT.s, DTCommon.STATUS_AWAY, "reconcileRecord marks trader AWAY")

        worldHours = worldHours + 24
        GC.RunFull(registry, { authority = "server", now = worldHours, worldKnowledge = WKG })
        T.equal(registry:GetLifecycleState(extDeadActor.actorId), "FORGOTTEN",
            "external dead trader purged")
        -- Even after purge, never treat an actor_retired record as core_actor_missing or auto-resurrect
        local postPurgeOK, postPurgeReason = AbstractProvider.reconcileRecord("trader:external_death", {
            s = DTCommon.STATUS_AWAY,
            ca = Policy.New({
                actorID = extDeadActor.actorId,
                provider = "DTAbstract",
                providerState = "released",
                available = false,
                availabilityReason = "actor_retired",
            }),
        })
        T.truthy(postPurgeOK, postPurgeReason)
        T.equal(postPurgeReason, "unchanged", "post-purge retired record never flips to core_actor_missing")

        -- Phase 2: Combined DTHoomans + ProjectHoomans continuity, SettlementTrader BindActor, and physical death
        local SHARED = T.path("ProjectHoomans", "shared", "PNC/Core/")
        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        local physicalRecords = {}
        PNC.Types = {
            NewRecord = function(spec)
                return {
                    id = spec.id,
                    displayName = spec.displayName,
                    name = spec.displayName,
                    alive = true,
                    x = spec.x,
                    y = spec.y,
                    z = spec.z or 0,
                    persist = spec.persist == true,
                    runtime = {},
                }
            end,
        }
        PNC.Registry = {
            Data = physicalRecords,
            DeathMarkers = {},
            Get = function(id) return physicalRecords[tostring(id)] end,
            AddRecord = function(rec)
                physicalRecords[tostring(rec.id)] = rec
                return true
            end,
            RemoveRecord = function(id)
                local key = tostring(id)
                local removed = physicalRecords[key]
                physicalRecords[key] = nil
                return removed
            end,
            List = function()
                local out = {}
                for _, r in pairs(physicalRecords) do out[#out + 1] = r end
                return out
            end,
        }
        PNC.Persistence = {
            CoreProvider = {
                BuildRecord = function(_, _, base) return base end,
                Release = function(actor, _, opts)
                    return {
                        providerLease = {
                            schema = "PsychopatzCore.NPC.ProviderLease",
                            schemaVersion = 1,
                            actorID = actor.actorId,
                            provider = opts.provider or "ProjectHoomans",
                            owner = nil,
                            state = "released",
                            revision = ((actor.providerLease and actor.providerLease.revision) or 1) + 1,
                        },
                    }
                end,
            },
        }
        T.load(SHARED .. "Persistence/PNC_Persistence_CoreLifecycle.lua")

        local settleActor = assert(registry:Create({
            actorId = "actor:hoom:settle_trader",
            identitySeed = "hoom-settle-trader",
            social = Social.NewState({
                relationships = {
                    ["player:user:carol"] = {
                        target = "player:user:carol",
                        familiarity = 30,
                        approval = 25,
                    },
                },
            }),
            world = { position = { x = 1200, y = 1200, z = 0 } },
        }))

        -- Test DTHoomans_SettlementTrader BindActor fix on an existing record missing ca.actorID
        PNC.Factions = {
            Get = function(id)
                if id == "faction:settle_1" then
                    return { id = id, status = "active" }
                end
            end,
            GetMembers = function()
                return {
                    {
                        npcID = settleActor.actorId,
                        affiliation = { role = "trader" },
                    },
                }
            end,
            IsMobileGroup = function() return false end,
        }
        Service.Create({
            traderID = "dt_faction:settle_1",
            displayName = "Settlement Shopkeep",
            provider = "DTHoomans",
            providerState = "materialized",
            abstractAccessEnabled = false,
        })
        local settleRec = Service.GetRecord("dt_faction:settle_1")
        settleRec.p = settleActor.actorId
        settleRec.l = settleActor.actorId
        settleRec.ca.actorID = nil

        T.load("DTHoomans", "server", "DTHoomans/DTHoomans_SettlementTrader.lua")
        local settledOK, settledReason = DTHoomans.Settlement.EnsureTraderForFaction("faction:settle_1")
        T.truthy(settledOK, settledReason)
        T.equal(Service.GetRecord("dt_faction:settle_1").ca.actorID, settleActor.actorId,
            "SettlementTrader repaired missing ca.actorID via Service.BindActor")

        -- Materialize -> dematerialize continuity keeps single canonical Core actor LIVE
        T.load("DTHoomans", "server", "DTHoomans/DTHoomans_ProviderRuntime.lua")
        local matRec = PNC.Types.NewRecord({
            id = settleActor.actorId,
            displayName = "Settlement Shopkeep",
            x = 1200,
            y = 1200,
            z = 0,
        })
        matRec.runtime.dtProviderProjection = true
        PNC.Registry.AddRecord(matRec)
        T.truthy(PNC.Registry.Get(settleActor.actorId), "physical body materialized")
        T.truthy(PNC.Registry.Get(settleActor.actorId).runtime.dtProviderProjection, "projection marked")
        -- Dematerialize: remove transient body record without retiring canonical Core actor
        PNC.Registry.RemoveRecord(settleActor.actorId)
        T.equal(registry:GetLifecycleState(settleActor.actorId), "LIVE",
            "dematerialize leaves canonical Core actor LIVE")
        T.truthy(Social.Get(registry:Get(settleActor.actorId).social, "player:user:carol"),
            "dematerialize preserves Core social state")

        -- Physical death via Project Hoomans retires canonical Core actor cleanly
        local deadOK, deadReason = PNC.Persistence.CoreLifecycle.RetireActor({
            id = settleActor.actorId,
            coreActorID = settleActor.actorId,
            displayName = "Settlement Shopkeep",
            role = "trader",
        }, "death", { retiredAt = worldHours, graceHours = 12 })
        T.truthy(deadOK, deadReason)
        T.equal(registry:GetLifecycleState(settleActor.actorId), "RETIRED",
            "PNC death retires single canonical trader actor into Core tombstone")
        local physAvailOK, physAvailErr = Policy.IsAvailable(Service.GetRecord("dt_faction:settle_1"))
        T.falsy(physAvailOK, "Policy.IsAvailable rejects physically retired trader immediately")
        T.equal(physAvailErr, "actor_retired", "physical death returns actor_retired")

        local reconPhysOK = LifecycleBridge.OnActorRetired(settleActor.actorId, {
            removeCommercialRecord = false,
            now = worldHours,
        })
        T.truthy(reconPhysOK, "OnActorRetired reconciled DT commercial record")
        local finalSettleRec = Service.GetRecord("dt_faction:settle_1")
        T.equal(finalSettleRec.ca.providerState, "released",
            "physical death releases DT providerState")
        T.equal(finalSettleRec.ca.availabilityReason, "actor_retired",
            "physical death records actor_retired reason")

        -- Phase 3 (D4): Lifecycle-aware Policy.QuerySocialProjection (LIVE, RETIRED historical, FORGOTTEN)
        local liveProjActor = assert(registry:Create({
            actorId = "actor:dt:live_projection",
            identitySeed = "live-proj",
            identity = { displayName = "Merchant Nora", role = "trader" },
            social = Social.NewState({
                relationships = {
                    ["player:user:dave"] = {
                        target = "player:user:dave",
                        approval = 30,
                        respect = 20,
                        familiarity = 25,
                        revision = 2,
                    },
                },
                memoryBank = {
                    {
                        id = "mem:dt:live_1",
                        aboutKey = "player:user:dave",
                        eventType = "trade.fair_high_value",
                        retentionClass = "LONG",
                        refStrength = "WEAK",
                        salience = 80,
                        createdAt = worldHours,
                    },
                },
            }),
        }))
        local _, liveProjDT = Service.Create({
            traderID = "trader:dt:live_proj",
            displayName = "Merchant Nora",
            traderRole = "Caravan Merchant",
            actorID = liveProjActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        local mockDave = {
            getUsername = function() return "dave" end,
            getModData = function() return {} end,
        }
        local liveSocProj = assert(Policy.QuerySocialProjection(liveProjDT, mockDave, {
            worldAgeHours = worldHours,
        }))
        T.equal(liveSocProj.lifecycleStatus, "LIVE", "D4 live trader projection status")
        T.equal(liveSocProj.lifecycleRevision, 1, "D4 live trader lifecycleRevision")

        assert(LifecycleBridge.RetireTraderActor("trader:dt:live_proj", {
            retiredAt = worldHours,
            graceHours = 12,
            reason = "death",
            keepCommercialRecord = true,
        }))
        local retiredSocProjNil = Policy.QuerySocialProjection(liveProjDT, mockDave)
        T.equal(retiredSocProjNil, nil, "retired trader has nil active social projection by default")
        local retiredHistProj = assert(Policy.QuerySocialProjection(liveProjDT, mockDave, {
            allowHistorical = true,
        }))
        T.equal(retiredHistProj.historical, true, "D4 historical flag set")
        T.equal(retiredHistProj.lifecycleStatus, "RETIRED", "D4 retired lifecycleStatus")
        T.equal(retiredHistProj.displayName, "Merchant Nora", "D4 retired displayName preserved")

        worldHours = worldHours + 24
        GC.RunFull(registry, { authority = "server", now = worldHours, worldKnowledge = WKG })
        T.equal(registry:GetLifecycleState(liveProjActor.actorId), "FORGOTTEN",
            "D4 trader purged to FORGOTTEN")
        local forgottenHistProj = assert(Policy.QuerySocialProjection(liveProjDT, mockDave, {
            allowHistorical = true,
            degradedLabel = "old_trader",
        }))
        T.equal(forgottenHistProj.lifecycleStatus, "FORGOTTEN", "D4 forgotten lifecycleStatus")
        T.equal(forgottenHistProj.displayName, nil, "D4 forgotten projection omits name")
        T.equal(forgottenHistProj.degradedLabel, "old_trader", "D4 forgotten projection uses role label")
    end)

    T.test("actor_lifecycle_gc_scale_soak", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local modDataStore = {}
        ModData = {
            getOrCreate = function(k)
                modDataStore[k] = modDataStore[k] or {}
                return modDataStore[k]
            end,
            transmit = function() end,
        }

        local commandHandlers = {}
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnServerStarted = { Add = function() end },
            OnGameStart = { Add = function() end },
            OnSave = { Add = function() end },
            EveryDays = { Add = function() end },
            OnClientCommand = {
                Add = function(fn) commandHandlers[#commandHandlers + 1] = fn end,
            },
        }
        isServer = function() return true end
        isClient = function() return false end

        local worldHours = 300
        getGameTime = function()
            return { getWorldAgeHours = function() return worldHours end }
        end
        triggerEvent = function() end

        -- Phase 1: PNC-disabled (Core + DTCommon + DTAbstract) scale soak across 200 actors
        PNC = nil
        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local GC = CoreActors.GC
        local WKG = require "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.WorldKnowledge = WKG
        PsychopatzCore.RuntimeRole = { AllowsServerCode = function() return true end }

        local registry = CoreActors.NewRegistry()
        CoreActors.DefaultRegistry = registry
        local dtPolicyReg = require "DTCommon/SocialPolicy/Registry"
        CoreActors.SocialPolicy.RegisterRegistry(dtPolicyReg)

        dofile(T.path("DTCommon", "shared", "DTCommon/00_DTCommon_Init.lua"))

        local Service = DTCommon.TraderService
        local Policy = DTCommon.CoreActorPolicy
        local Generation = DTCommon.TraderGeneration
        local LifecycleBridge = DTCommon.ActorLifecycle
        LifecycleBridge.RegisterGCProvider(GC)
        DTCommon.TraderProviders.Register("DTAbstract", {
            kind = "abstract",
            isAvailable = function() return true end,
        })
        DTCommon.TraderProviders.Register("DTHoomans", {
            kind = "physical",
            isAvailable = function() return true end,
        })

        WKG.Reset()
        local soakFact = assert(WKG.Publish({
            factID = "fact:dt_soak:1",
            kind = "market_event",
            topic = "market",
            text = "Caravan routes open.",
        }, { now = worldHours }))

        -- Witness holding 20 STRONG betrayal anchors (actors 161..180)
        local witnessMems = {}
        local witnessRels = {}
        for idx = 161, 180 do
            local id = string.format("actor:dt_soak:%04d", idx)
            witnessRels[id] = { target = id, trust = -60, approval = -60 }
            witnessMems[#witnessMems + 1] = {
                id = "mem:dt_soak:betray:" .. tostring(idx),
                aboutKey = id,
                type = "betrayed_player",
                retentionClass = "ANCHOR",
                refStrength = "STRONG",
                permanent = true,
                salience = 95,
                createdAt = worldHours,
            }
        end
        assert(registry:Create({
            actorId = "actor:dt_soak:witness",
            identitySeed = "dt-soak-witness",
            social = Social.NewState({ relationships = witnessRels, memoryBank = witnessMems }),
        }))

        -- 1..20: rollback HardDelete
        for idx = 1, 20 do
            local id = string.format("actor:dt_soak:rb:%04d", idx)
            assert(registry:Create({ actorId = id, identitySeed = id }))
            assert(Generation.RemoveCanonicalGroup({ createdActorIDs = { id } }))
            T.equal(registry:GetLifecycleState(id), "FORGOTTEN")
        end
        T.equal(#registry:ListTombstones(), 0, "rollbacks create zero tombstones")

        -- 21..40: commercial-role removal only
        DTAbstract = {
            SurvivorWorldRuntime = {
                GetActorRegistry = function() return registry end,
                SetActorRegistry = function() end,
                GetRegistry = function() return nil end,
                FindGroupForActor = function() return nil end,
                SelectTraderCandidate = function() return nil end,
            },
            TraderWorldProvider = { releaseTrader = function() return true end },
        }
        T.load("DTAbstract", "shared", "DTAbstract/DTAbstract_CoreProvider.lua")
        T.load("DTAbstract", "server", "DTAbstract/DTAbstract_Server.lua")
        for idx = 21, 40 do
            local id = string.format("actor:dt_soak:role:%04d", idx)
            assert(registry:Create({ actorId = id, identitySeed = id }))
            Service.Create({
                traderID = "trader:soak:role:" .. tostring(idx),
                actorID = id,
                provider = "DTAbstract",
                providerState = "abstract",
                abstractAccessEnabled = true,
            })
            for _, handler in ipairs(commandHandlers) do
                handler("DTAbstract", "RemoveTrader", {}, { traderID = "trader:soak:role:" .. tostring(idx) })
            end
            T.equal(registry:GetLifecycleState(id), "LIVE")
        end
        T.equal(#registry:ListTombstones(), 0, "commercial-role removals create zero tombstones")

        -- 41..60: direct HardDelete zero-tombstone soak
        for idx = 41, 60 do
            local oldID = string.format("actor:dt:world:soak_%04d", idx)
            assert(registry:Create({
                actorId = oldID,
                identitySeed = oldID,
            }))
            local deleted, delErr = registry:HardDelete(oldID, {
                authority = "server",
                reason = "test_cleanup",
            })
            T.truthy(deleted, delErr)
            T.equal(registry:Get(oldID), nil, "direct deleted actor removed")
        end
        T.equal(#registry:ListTombstones(), 0, "hard deletes create zero tombstones")

        -- 61..160: ordinary deaths (100 traders, kept briefly to test OnBeforePurge)
        -- 161..180: betrayal-pinned deaths (20 traders)
        -- 181..200: active obligation deaths (20 traders: 181..190 settled later, 191..200 stay active)
        for idx = 61, 200 do
            local id = string.format("actor:dt_soak:%04d", idx)
            local tID = "trader:dt_soak:" .. tostring(idx)
            assert(registry:Create({ actorId = id, identitySeed = id }))
            local _, rec = Service.Create({
                traderID = tID,
                actorID = id,
                provider = "DTAbstract",
                providerState = "abstract",
                abstractAccessEnabled = true,
            })
            if idx >= 181 then
                rec.obligations = {
                    { id = "ob_" .. tostring(idx), active = true, counterparty = "actor:dt_soak:witness" },
                }
            end
            assert(LifecycleBridge.RetireTraderActor(tID, {
                registry = registry,
                retiredAt = worldHours,
                graceHours = 12,
                keepCommercialRecord = (idx <= 160),
            }))
        end

        T.equal(#registry:ListTombstones(), 140, "all 140 retired traders create Core tombstones")

        -- Advance time & sweep Gen 1 across budgeted slices (budget = 25)
        worldHours = worldHours + 36
        local stepSlices = 0
        local stepOut
        repeat
            stepOut = assert(GC.Step(registry, {
                authority = "server",
                budget = 25,
                now = worldHours,
                worldKnowledge = WKG,
            }))
            stepSlices = stepSlices + 1
            assert(stepSlices <= 100)
        until stepOut.completed == true

        -- Expected remaining after Gen 1: 20 betrayal anchors + 20 active obligations = 40 tombstones
        T.equal(#registry:ListTombstones(), 40, "Gen 1 must retain only 20 betrayers + 20 obligors")

        -- Settle obligations 181..190 & sweep Gen 2 -> 30 remain
        for idx = 181, 190 do
            Service.GetRecord("trader:dt_soak:" .. tostring(idx)).obligations[1].active = false
        end
        worldHours = worldHours + 24
        GC.RunFull(registry, { authority = "server", now = worldHours, worldKnowledge = WKG })
        T.equal(#registry:ListTombstones(), 30, "Gen 2 must retain 20 betrayers + 10 active obligors")
        T.equal(Service.GetRecord("trader:dt_soak:185"), nil, "settled obligor record cleaned")
        T.truthy(Service.GetRecord("trader:dt_soak:195"), "active obligor record preserved")

        -- Save/Load roundtrip under _G.next = nil
        local savedNext = _G.next
        _G.next = nil
        local okS, ser = pcall(registry.Save, registry)
        local reloaded = CoreActors.NewRegistry()
        local okL, loadRes, loadErr = pcall(reloaded.Load, reloaded, ser)
        _G.next = savedNext
        T.truthy(okS and ser)
        T.truthy(okL and loadRes, loadErr)
        T.equal(#reloaded:ListTombstones(), 30, "reloaded DT soak tombstones preserved")

        -- Phase 2: Combined DTHoomans continuity + physical death check
        PNC = {
            Core = { IsAuthority = function() return true end },
            Registry = { Data = {}, DeathMarkers = {}, Get = function() return nil end },
            Persistence = {},
        }
        T.load(T.path("ProjectHoomans", "shared", "PNC/Core/") .. "Persistence/PNC_Persistence_CoreLifecycle.lua")
        local physActor = assert(registry:Create({
            actorId = "actor:dt_soak:dthoomans_1",
            identitySeed = "dthoom-soak-1",
        }))
        Service.Create({
            traderID = "trader:dt_soak:dthoom_1",
            actorID = physActor.actorId,
            provider = "DTHoomans",
            providerState = "materialized",
            abstractAccessEnabled = false,
        })
        assert(PNC.Persistence.CoreLifecycle.RetireActor({
            id = physActor.actorId,
            coreActorID = physActor.actorId,
        }, "death", { retiredAt = worldHours }))
        local availOK, availErr = Policy.IsAvailable(Service.GetRecord("trader:dt_soak:dthoom_1"))
        T.falsy(availOK)
        T.equal(availErr, "actor_retired")
    end)

    T.test("hoomans_conversation_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local registered
        local requested
        PNC = {
            Conversation = {
                Openers = {
                    Register = function(spec)
                        registered = spec
                        return true, spec.id
                    end,
                },
            },
        }
        DTHoomans = {
            Client = {
                RequestTraderConversation = function(traderID, options)
                    requested = { traderID = traderID, options = options }
                    return true, "access_requested"
                end,
            },
        }

        local records = {
            ["trader:physical"] = {
                ca = {
                    actorID = "actor:physical",
                    provider = "DTHoomans",
                    providerState = "materialized",
                },
                p = "actor:physical",
                l = "actor:physical",
            },
        }
        DTCommon = {
            TraderService = {
                ForEach = function(callback)
                    for id, record in pairs(records) do
                        callback(id, record)
                    end
                end,
            },
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        ] = function() return {} end

        local Conversation = T.load(
            "DTCommon",
            "client",
            "DTCommon/DTCommon_TraderConversation.lua"
        )
        local transportOK, transportReason =
            Conversation.RegisterProviderTransport(
                "DTHoomans",
                function(traderID, entry, player, options)
                    return DTHoomans.Client.RequestTraderConversation(
                        traderID,
                        options
                    )
                end
            )
        T.truthy(transportOK, transportReason)
        local registeredOK, registeredReason =
            Conversation.RegisterExternalOpener(PNC.Conversation.Openers)
        T.truthy(registeredOK, registeredReason)
        T.truthy(registered, "shared trader opener was not registered")
        T.falsy(string.find(
            T.read("DTCommon", "client", "DTCommon/DTCommon_TraderConversation.lua"),
            "PNC",
            1,
            true
        ), "DTCommon trader conversation must not depend on PNC")
        T.falsy(string.find(
            T.read("DTCommon", "client", "DTCommon/DTCommon_TraderConversation.lua"),
            "DTHoomans",
            1,
            true
        ), "DTCommon trader conversation must not depend on a provider")
        T.equal(registered.id, "DT.trader",
            "trader opener identity changed")
        T.truthy(registered.canOpen({ id = "actor:physical" }),
            "physical trader was not eligible for the shared Talk opener")

        local result, reason = registered.open({ id = "actor:physical" }, {})
        T.truthy(result, reason)
        T.equal(requested.traderID, "trader:physical",
            "shared Talk opener lost the trader identity")
        T.equal(requested.options.mode, "physical",
            "shared Talk opener did not use physical authorization")
        T.equal(requested.options.npcID, "actor:physical",
            "shared Talk opener lost the selected NPC")
        T.equal(Conversation.EXTERNAL_OPENER_ID, registered.id,
            "conversation opener is not owned by DTCommon")
    end)

    T.test("hoomans_player_colonist_isolation", function()
        -- uses shared kernel T
        local DTHOOMANS_ROOT = "Contents/mods/DTHoomans/" .. T.runtime("DTCommon") .. "/media/lua/"
        local removedTraders = {}
        local roleChanges = {}
        local existingTraders = {
            ["dt_faction_player_1"] = {
                p = "npc_colonist_1",
                l = "npc_colonist_1",
                m = { "npc_colonist_1", "npc_colonist_2", "npc_colonist_3" },
            },
        }

        DTCommon = {
            Storage = {
                IsAuthority = function() return true end,
            },
            TraderService = {
                Create = function() return nil, "should_not_create" end,
                BindFaction = function() return false, "should_not_bind" end,
                GetRecord = function(id) return existingTraders[id] end,
                Remove = function(id)
                    removedTraders[id] = true
                    existingTraders[id] = nil
                    return true
                end,
                ForEach = function(cb)
                    for id, rec in pairs(existingTraders) do cb(id, rec) end
                end,
            },
            TraderWorld = {},
            T = function(_, fallback) return fallback end,
        }

        local playerFaction = {
            id = "faction_player_1",
            archetypeID = "settler",
            status = "active",
            ownerPlayerKey = "player:alice",
            memberIDs = {
                npc_colonist_1 = true,
                npc_colonist_2 = true,
                npc_colonist_3 = true,
            },
        }

        local npcRecords = {
            npc_colonist_1 = { id = "npc_colonist_1", recruited = true, colonyOwned = true },
            npc_colonist_2 = { id = "npc_colonist_2", recruited = true, colonyOwned = true },
            npc_colonist_3 = { id = "npc_colonist_3", recruited = true, colonyOwned = true },
        }

        PNC = {
            Core = { IsAuthority = function() return true end },
            Registry = {
                Get = function(id) return npcRecords[id] end,
                GetLiveZombie = function() return { isDead = function() return false end } end,
            },
            Factions = {
                Get = function(id)
                    if id == "faction_player_1" then return playerFaction end
                    return nil
                end,
                List = function() return { playerFaction } end,
                GetMembers = function(id)
                    if id ~= "faction_player_1" then return {} end
                    return {
                        { npcID = "npc_colonist_1", affiliation = { role = "trader" } },
                        { npcID = "npc_colonist_2", affiliation = { role = "civilian" } },
                        { npcID = "npc_colonist_3", affiliation = { role = "civilian" } },
                    }
                end,
                GetNPCAffiliation = function(npcID)
                    if npcID == "npc_colonist_1" then
                        return { factionID = "faction_player_1", role = "trader" }
                    end
                    return nil
                end,
                SetNPCRole = function(npcID, role)
                    roleChanges[npcID] = role
                    return true
                end,
            },
        }

        package.preload["DTCommon/DTCommon_TraderWorld"] = function() return DTCommon.TraderWorld end
        package.preload["PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"] = function()
            return { Source = function(spec) return spec end }
        end

        T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_SettlementTraderStaffing.lua")
        T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_SettlementTrader.lua")
        T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_Server.lua")
        local Provider = T.load(DTHOOMANS_ROOT .. "client/DTHoomans/DTHoomans_Context.lua")
        T.load(DTHOOMANS_ROOT .. "shared/DTHoomans/DTHoomans_Conversation.lua")

        -- 1. SettlementTraderStaffing must skip player-owned settler factions.
        local staffOk, staffReason = PNC.SettlementTraderStaffing.EnsureTrader("faction_player_1", 10)
        T.falsy(staffOk, "player faction must not be staffed with a DT trader")
        T.equal(staffReason, "player_faction", "explicit player_faction skip reason")

        -- 2. SettlementTrader.EnsureTraderForFaction must skip AND clean up stale bindings + role.
        local bindOk, bindReason = DTHoomans.Settlement.EnsureTraderForFaction("faction_player_1")
        T.falsy(bindOk, "player faction must not be bound as a DT settlement trader")
        T.equal(bindReason, "player_faction", "explicit player_faction bind skip reason")
        T.truthy(removedTraders["dt_faction_player_1"], "stale DT trader record for player faction is removed")
        T.equal(roleChanges["npc_colonist_1"], "civilian", "wrongly promoted colonist trader role is reset to civilian")

        -- 3. Context menu must not expose Trade on a recruited colonist even if stale cache exists.
        DTHoomans.Client.BindTrader("dt_stale", "npc_colonist_1", { "npc_colonist_2" })
        T.falsy(Provider.isEnabled({ id = "npc_colonist_1", recruited = true }),
            "recruited colonist must not show Trade context option")

        -- 4. Conversation role must not classify a recruited colonist as trader or caravan guard.
        T.equal(DTHoomans.Conversation.RoleForNPC("npc_colonist_1"), nil,
            "recruited colonist must not have DT merchant/guard conversation role")

        -- 5. Server ValidateTraderAccess must reject trade requests targeting a recruited colonist.
        local accessOk, accessReason = DTHoomans.ValidateTraderAccess(
            { getX = function() return 0 end, getY = function() return 0 end },
            { p = "npc_colonist_1" },
            "trade",
            "npc_colonist_1"
        )
        T.falsy(accessOk, "server must reject trade access on recruited colonist")
        T.equal(accessReason, "merchant_is_colonist", "explicit merchant_is_colonist rejection reason")
    end)

    T.test("hoomans_shared_conversation_bridge", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local handlers = {}
        local sent
        local opened
        local player = {}
        Events = {
            OnServerCommand = {
                Add = function(handler) handlers[#handlers + 1] = handler end,
            },
        }
        getSpecificPlayer = function() return player end
        getPlayer = function() return player end
        sendClientCommand = function(current, module, command, args)
            sent = { player = current, module = module, command = command, args = args }
        end

        local projection = {
            actorID = "actor:physical:bridge",
            displayName = "Physical Bea",
            provider = "DTHoomans",
            providerState = "materialized",
            portrait = { actorID = "actor:physical:bridge", face = {} },
            factionPresentation = { factionID = "faction:physical", glyph = "P" },
        }
        package.preload[
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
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
                    if id ~= "trader:physical:bridge" then return nil end
                    return {
                        n = "Physical Bea",
                        ca = {
                            actorID = projection.actorID,
                            provider = "DTHoomans",
                            providerState = "materialized",
                        },
                    }
                end,
            },
            Client = { OpenTrader = function() return true end },
        }
        DTHoomans = { MOD_ID = "DTHoomans" }

        local Client = T.load(
            "DTHoomans",
            "client",
            "DTHoomans/DTHoomans_Client.lua"
        )
        local requested, reason = Client.RequestTraderConversation(
            "trader:physical:bridge",
            { mode = "physical", npcID = "merchant:physical" }
        )
        T.truthy(requested, reason)
        T.equal(sent.command, "ConversationAccessRequest",
            "physical Talk did not request provider authorization")
        T.equal(sent.args.mode, "physical",
            "physical Talk lost provider mode")

        for _, handler in ipairs(handlers) do
            handler("DTHoomans", "ConversationAccessResult", {
                accepted = true,
                requestID = sent.args.requestID,
                traderID = "trader:physical:bridge",
                actorID = projection.actorID,
                mode = "physical",
            })
        end
        T.truthy(opened, "authorized physical Talk did not open shared content")
        T.equal(opened.namespace, "DT.trader",
            "physical Talk opened provider-specific content")
        T.equal(opened.context.provider, "DTHoomans",
            "physical Talk lost provider context")
        T.equal(opened.context.actorID, projection.actorID,
            "physical Talk lost canonical actor identity")
        T.equal(PNC, nil,
            "shared physical trader conversation must not require PNC content")

        print("dt_hoomans_shared_conversation_bridge_smoke: PASS")
    end)

    T.test("hoomans_spawn_notification_policy", function()
        -- uses shared kernel T
        local commandHandlers = {}
        local notifications = {}
        local managerResults = {}
        local bound

        Events = {
            OnServerCommand = {
                Add = function(handler)
                    commandHandlers[#commandHandlers + 1] = handler
                end,
            },
            OnGameStart = {
                Add = function() end,
            },
        }

        PsychopatzCore = {
            ActorNotifications = {
                Show = function(definition)
                    notifications[#notifications + 1] = definition
                    return true
                end,
            },
        }

        DTCommon = {
            MOD_ID = "DTCommon",
            T = function(_, fallback) return fallback end,
            Client = { Snapshots = {} },
            TraderManager = {
                SetResult = function(message, args)
                    managerResults[#managerResults + 1] = {
                        message = message,
                        args = args,
                    }
                end,
            },
        }

        DTHoomans = {
            MOD_ID = "DTHoomans",
            Client = {
                BindTrader = function(traderID, npcID, memberNPCIDs)
                    bound = {
                        traderID = traderID,
                        npcID = npcID,
                        memberNPCIDs = memberNPCIDs,
                    }
                end,
            },
        }

        T.load("DTHoomans", "client", "DTHoomans/DTHoomans_Client.lua")

        local function dispatch(command, args)
            for _, handler in ipairs(commandHandlers) do
                handler("DTHoomans", command, args)
            end
        end

        dispatch("TraderSpawnStarted", {
            requestID = "request:physical:1",
            factionID = "faction:physical:1",
        })
        dispatch("TraderSpawned", {
            accepted = true,
            traderID = "trader:physical:1",
            npcID = "npc:physical:1",
            memberNPCIDs = { "npc:physical:1", "npc:guard:1" },
            snapshot = { stockVersion = 1 },
        })
        dispatch("TraderSpawned", {
            accepted = false,
            traderID = "trader:physical:failed",
            reason = "spawn_failed",
        })

        T.equal(#notifications, 0,
            "DTHoomans lifecycle events opened an actor notification")
        T.equal(#managerResults, 3,
            "DTHoomans lifecycle results did not reach the manager")
        T.truthy(bound, "DTHoomans successful spawn did not bind the NPC")
        T.equal(bound.traderID, "trader:physical:1",
            "DTHoomans binding lost trader identity")
        T.equal(DTCommon.Client.Snapshots["trader:physical:1"].stockVersion, 1,
            "DTHoomans successful spawn lost its snapshot")
        T.contains(managerResults[3].message, "spawn_failed",
            "DTHoomans failure result lost its reason")
    end)

    T.test("portable_social_trader_adoption", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local modDataStore = {}
        ModData = {
            getOrCreate = function(key)
                modDataStore[key] = modDataStore[key] or {}
                return modDataStore[key]
            end,
            transmit = function() end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        isServer = function() return true end
        isClient = function() return false end

        -- Explicitly keep Project Hoomans absent (Core + DTCommon + DTAbstract only)
        PNC = nil

        local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
        local Social = CoreActors.Social
        local dtPolicyReg = require "DTCommon/SocialPolicy/Registry"
        CoreActors.SocialPolicy.RegisterRegistry(dtPolicyReg)

        local registry = CoreActors.NewRegistry()
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = CoreActors
        PsychopatzCore.Actors.DefaultRegistry = registry

        local worldHours = 120
        getGameTime = function()
            return {
                getWorldAgeHours = function() return worldHours end,
            }
        end

        dofile(T.path("DTCommon", "shared", "DTCommon/00_DTCommon_Init.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_Storage.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_TraderSupport.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua"))
        dofile(T.path("DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua"))

        local Policy = DTCommon.CoreActorPolicy
        local Service = DTCommon.TraderService
        local Pricing = DTCommon.MarketPricing

        -- 1. Create two abstract traders with different personalities & social history
        local trustedActor = assert(registry:Create({
            actorId = "actor:dt:trusted",
            identitySeed = "dt-trusted-seed",
            providerLease = { leaseID = "lease:dt:trusted", provider = "DTAbstract", owner = "DTAbstract" },
            social = Social.NewState({ personality = { greed = 0.2, sociability = 0.85, forgiveness = 0.7 } }),
        }))
        local guardedActor = assert(registry:Create({
            actorId = "actor:dt:guarded",
            identitySeed = "dt-guarded-seed",
            providerLease = { leaseID = "lease:dt:guarded", provider = "DTAbstract", owner = "DTAbstract" },
            social = Social.NewState({ personality = { greed = 0.85, sociability = 0.2, forgiveness = 0.1 } }),
        }))

        local _, trustedRec = Service.Create({
            traderID = "trader:dt:trusted",
            displayName = "Friendly Hal",
            actorID = trustedActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        T.truthy(trustedRec, "trustedRec created")
        local _, guardedRec = Service.Create({
            traderID = "trader:dt:guarded",
            displayName = "Grumpy Vance",
            actorID = guardedActor.actorId,
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        T.truthy(guardedRec, "guardedRec created")

        -- 2. Verify BindFaction populates missing ca.actorID for settlement traders
        local _, settlementRec = Service.Create({
            traderID = "trader:settlement:test",
            displayName = "Settlement Sue",
            abstractAccessEnabled = false,
        })
        T.truthy(settlementRec, "settlementRec created")
        T.equal(settlementRec.ca.actorID, nil, "settlement record starts without actorID")
        T.truthy(Service.BindFaction("trader:settlement:test", "faction:settlement:1", "npc:settlement:sue", { "npc:settlement:sue" }))
        T.equal(Service.GetRecord("trader:settlement:test").ca.actorID, "npc:settlement:sue",
            "BindFaction repairs missing ca.actorID automatically")

        local playerModData = { PNC_CharacterUUID = "char_dt_adopt" }
        if CoreActors.PlayerIdentity and CoreActors.PlayerIdentity.RegisterIssuedIdentity then
            CoreActors.PlayerIdentity.RegisterIssuedIdentity(
                "char_dt_adopt", "SurvivorOne", { source = "test_issued" }
            )
        end
        local player = {
            getUsername = function() return "SurvivorOne" end,
            getOnlineID = function() return 77 end,
            getModData = function() return playerModData end,
        }

        -- 3. Trusted trader accumulates 5 routine trades (consolidated) + 1 high-value trade
        for i = 1, 5 do
            worldHours = worldHours + 1
            assert(Policy.RecordTradeEvent(trustedRec, player, {
                requestID = "trusted-routine-" .. i,
                totalValue = 50,
            }))
        end
        assert(Policy.RecordTradeEvent(trustedRec, player, {
            requestID = "trusted-high",
            totalValue = 400,
        }))

        -- Guarded trader receives a price grievance
        assert(Policy.RecordTradeEvent(guardedRec, player, {
            requestID = "guarded-grievance",
            totalValue = 20,
            grievance = true,
            approvalDelta = -20,
            respectDelta = -10,
        }))

        local tProj = assert(Policy.QuerySocialProjection(trustedRec, player, { worldAgeHours = worldHours }))
        local gProj = assert(Policy.QuerySocialProjection(guardedRec, player, { worldAgeHours = worldHours }))

        T.equal(tProj.activeMemoryCount, 2, "5 routine + 1 high-value trades occupy only 2 consolidated slots")
        T.equal(tProj.commercial.totalTrades, 6, "totalTrades tracked across trades")
        T.equal(tProj.willingnessTier, "high", "trusted trader reaches high willingnessTier")
        T.equal(gProj.willingnessTier, "guarded", "aggrieved trader enters guarded willingnessTier")

        -- 4. Relationship pricing context reflects distinct modifiers and revision without owning market prices
        local tPriceCtx = Pricing.BuildContext(trustedRec, player)
        local gPriceCtx = Pricing.BuildContext(guardedRec, player)
        T.truthy(tPriceCtx.relationshipModifier > 0, "trusted trader gives positive discount modifier")
        T.truthy(gPriceCtx.relationshipModifier < 0, "guarded trader gives negative penalty modifier")
        T.truthy(tPriceCtx.relationshipRevision > 0, "relationshipRevision surfaced in price context")
        T.truthy(string.find(tPriceCtx.quoteContextRevision, ":" .. tostring(tPriceCtx.relationshipRevision), 1, true) ~= nil,
            "ContextRevision includes relationshipRevision")

        -- 5. Trader conversation differentiates responses for two traders without an LLM
        package.preload["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"] = function()
            return {
                GetActor = function(actorID)
                    local a = registry:Get(actorID)
                    if not a then return nil end
                    local p = Policy.QuerySocialProjection(
                        actorID == trustedActor.actorId and trustedRec or guardedRec,
                        player
                    )
                    return {
                        actorID = a.actorId,
                        displayName = actorID == trustedActor.actorId and "Friendly Hal" or "Grumpy Vance",
                        personality = a.social.personality,
                        relationship = p,
                    }
                end,
                Resolve = function(actorID)
                    local a = registry:Get(actorID)
                    if not a then return nil, "actor_not_found" end
                    local p = Policy.QuerySocialProjection(
                        actorID == trustedActor.actorId and trustedRec or guardedRec,
                        player
                    )
                    return {
                        actorID = a.actorId,
                        displayName = actorID == trustedActor.actorId and "Friendly Hal" or "Grumpy Vance",
                        personality = a.social.personality,
                        relationship = p,
                    }, { canonicalActorID = a.actorId, aliasKind = "canonical" }
                end,
                GetPortraitSpec = function(proj)
                    return {
                        actorID = proj.actorID,
                        appearance = { hairModel = "Short" },
                        equipment = { worn = {} },
                    }
                end,
            }
        end
        getModFileReader = function(modID, path)
            if modID ~= "PsychopatzCore" then return nil end
            local file = io.open(T.path("PsychopatzCore", "common_mod", path), "r")
            if not file then return nil end
            return {
                readLine = function() return file:read("*l") end,
                close = function() file:close() end,
            }
        end
        PsychopatzCore.Conversation = PsychopatzCore.Conversation or {}
        PsychopatzCore.Conversation.Open = function(spec) return { spec = spec } end
        dofile(T.path("DTCommon", "client", "DTCommon/DTCommon_TraderConversation.lua"))

        local tSpec = assert(DTCommon.TraderConversation.BuildSpec(
            "trader:dt:trusted", trustedActor.actorId, { mode = "radio", player = player }
        ))
        local gSpec = assert(DTCommon.TraderConversation.BuildSpec(
            "trader:dt:guarded", guardedActor.actorId, { mode = "radio", player = player }
        ))
        local tSvc = assert(tSpec.actorConversation.createService())
        local gSvc = assert(gSpec.actorConversation.createService())
        local tResult = assert(tSvc:Process("trade"))
        local gResult = assert(gSvc:Process("trade"))
        local tText = tResult.decision and tResult.decision.response and tResult.decision.response.text
        local gText = gResult.decision and gResult.decision.response and gResult.decision.response.text
        T.truthy(tResult.accepted and gResult.accepted and type(tText) == "string" and type(gText) == "string" and tText ~= gText,
            "Trusted and guarded traders produce distinct non-LLM commercial responses")
    end)
end)

return T.finish("dt_hoomans_bridge.hoomans_bridge_continuity")
