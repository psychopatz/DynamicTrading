-- Consolidated DynamicTrading domain test suite: debug_config/common_debug_runtime (7 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("debug_config.common_debug_runtime", function()
    T.test("modstorage_sharding_and_sync", function()
        -- Smoke test for DynamicTrading Phase 4 unified ModStorage binary sharding,
        -- retired/settlement/event caps, and coalesced MP projection transport.
        -- uses shared kernel T
        T.addPackagePaths()

        local serverFlag = true
        local clientFlag = false
        local nowMs = 1000
        local worldHours = 20
        local sentCommands = {}

        isServer = function() return serverFlag end
        isClient = function() return clientFlag end
        getTimeInMillis = function() return nowMs end
        getGameTime = function() return { getWorldAgeHours = function() return worldHours end } end
        sendServerCommand = function(a, b, c, d)
            if type(a) == "string" then
                sentCommands[#sentCommands + 1] = { player = nil, module = a, command = b, args = c }
            else
                sentCommands[#sentCommands + 1] = { player = a, module = b, command = c, args = d }
            end
        end
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
            OnServerStartSaving = { Add = function() end },
            OnTick = { Add = function() end },
            OnServerCommand = { Add = function() end },
            OnCreatePlayer = { Add = function() end },
        }
        local modDataRoots = {}
        ModData = {
            getOrCreate = function(key) modDataRoots[key] = modDataRoots[key] or {}; return modDataRoots[key] end,
            get = function(key) return modDataRoots[key] end,
            transmit = function() error("ModData.transmit must never be called in Phase 4") end,
        }

        local mem = T.installMemoryStorage()
        require "DTCommon/00_DTCommon_Init"

        local Storage = DTCommon.Storage
        local Sync = DTCommon.StorageSync
        local Policy = DTCommon.CoreActorPolicy
        local TraderService = DTCommon.TraderService
        local TraderStock = DTCommon.TraderStock
        local SettlementMarket = DTCommon.SettlementMarket
        local MarketEvents = DTCommon.MarketEvents
        local Producer = DTCommon.MarketEventProducer

        Storage.ResetForTests()

        -- 1. Create traders with real virtual inventory + restock items + retiredAt preservation
        local ItemRegistry = require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
        local ItemRecord = require "PsychopatzCore/Inventory/PsychopatzItemRecord"
        local beansTypeId = assert(ItemRegistry.getId("Base.CannedBeans", true))
        for i = 1, 16 do
            local id = "trader:bin:" .. tostring(i)
            local _, rec = TraderService.Create({
                traderID = id,
                displayName = "Trader " .. tostring(i),
                budget = 400 + i,
                coreActor = {
                    actorID = "actor:bin:" .. tostring(i),
                    restockItems = { { fullType = "Base.Bandage", quantity = 3 } },
                },
            })
            local store = Storage.LoadInventory(rec)
            local item = assert(ItemRecord.new(beansTypeId, i, 0, 1, {}, 0.5))
            assert(store:add(item))
            assert(Storage.SaveInventory(rec, store))
        end

        -- Add 70 retired traders (cap is 64) + 1 retired with an active obligation (must survive)
        for i = 1, 70 do
            local id = "trader:retired:" .. string.format("%03d", i)
            local _, rec = TraderService.Create({ traderID = id, displayName = "Retired " .. i })
            rec.ca.lifecycleState = "retired"
            rec.ca.availabilityReason = "actor_retired"
            rec.ca.retiredAt = i * 10
            if i == 1 then
                rec.obligations = { ob1 = { active = true, actorID = "actor:pinned" } }
            end
        end
        -- Verify Policy.Normalize preserves retiredAt
        local normCa = Policy.Normalize(TraderService.GetRecord("trader:retired:050").ca)
        T.equal(normCa.retiredAt, 500, "Policy.Normalize preserves retiredAt")

        -- 2. Save traders to binary shards, reset memory, reload and verify
        T.truthy(Storage.SaveTraders(), "SaveTraders succeeds")
        local shardFiles = 0
        for path in pairs(mem.files) do
            if string.find(path, "/trading/traders_", 1, true) then shardFiles = shardFiles + 1 end
        end
        T.truthy(shardFiles >= 8, "traders distributed across bucketed cold/hot binary shards")

        Storage.ResetForTests()
        T.truthy(Storage.LoadTraders(), "LoadTraders succeeds")
        local reloadedTrader = assert(TraderService.GetRecord("trader:bin:5"))
        T.equal(reloadedTrader.b, 405, "reloaded trader budget matches")
        T.equal(reloadedTrader.ca.restock.items, nil, "static restockItems field fully retired")
        local reloadedStore = Storage.LoadInventory(reloadedTrader)
        T.equal(reloadedStore:count("Base.CannedBeans"), 5, "binary virtual inventory count survived reload")
        T.truthy(TraderService.GetRecord("trader:retired:001") ~= nil, "retired trader with active obligation preserved")
        T.equal(TraderService.GetRecord("trader:retired:002"), nil, "oldest unpinned retired trader pruned to cap 64")
        T.truthy(TraderService.GetRecord("trader:retired:070") ~= nil, "newest retired trader kept within cap 64")

        -- 2b. Bug 3c regression: mutating 1 trader's hot budget rewrites 0 cold buckets and only 1 hot bucket
        local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
        local commitsBefore = StoreManager.getDiagnostics().perStore[DTCommon.StorageIO.STORE_TRADERS].commits
        reloadedTrader.b = 999
        T.truthy(Storage.SaveTraders(), "SaveTraders after 1 hot mutation succeeds")
        local commitsAfter = StoreManager.getDiagnostics().perStore[DTCommon.StorageIO.STORE_TRADERS].commits
        T.equal(commitsAfter - commitsBefore, 1, "only 1 hot trader bucket committed; 0 cold buckets rewritten")
        reloadedTrader.b = 405
        T.truthy(Storage.SaveTraders(), "restore trader budget")

        -- 2c. Dedicated Server checkpoint persists dirty traders via StoreManager.checkpoint without OnSave
        reloadedTrader.b = 777
        Storage.Touch()
        local dsCommits = StoreManager.checkpoint("server_every_ten_minutes")
        T.truthy(dsCommits >= 1, "Dedicated Server checkpoint persisted dirty trader without OnSave")
        Storage.ResetForTests()
        T.truthy(Storage.LoadTraders(), "LoadTraders after dedicated server checkpoint")
        T.equal(TraderService.GetRecord("trader:bin:5").b, 777, "dedicated server checkpointed trader budget survived reload")
        TraderService.GetRecord("trader:bin:5").b = 405
        T.truthy(Storage.SaveTraders(), "restore trader budget after checkpoint test")

        -- 3. Settlement markets binary persistence & PruneDestroyed
        DTCommon.SettlementDirectory = {
            Get = function(id)
                if id == "set:alive" or id == "set:dead" then
                    return { settlementID = id, enabled = true, regionID = "reg:1" }
                end
                return nil
            end,
        }
        assert(SettlementMarket.GetOrCreate("set:alive", "farm"))
        assert(SettlementMarket.GetOrCreate("set:dead", "military"))
        T.equal(SettlementMarket.PruneDestroyed({ ["set:alive"] = true }), 1, "pruned destroyed settlement market")
        T.truthy(Storage.SaveMarketStore(), "SaveMarketStore succeeds")
        Storage.ResetForTests()
        T.truthy(Storage.LoadMarketStore(), "LoadMarketStore succeeds")
        T.truthy(SettlementMarket.Get("set:alive") ~= nil, "alive market survived binary reload")
        T.equal(SettlementMarket.Get("set:dead"), nil, "pruned market stayed deleted")

        -- 4. Market events + separate conditionCooldowns (150 clear cycles do NOT saturate 128 cap!)
        for i = 1, 150 do
            local sid = "set:cycle:" .. tostring(i)
            local eid = Producer.EventID(sid)
            assert(MarketEvents.RecordCooldown(eid, { type = "food_shortage", startsAt = 1, endsAt = i }))
        end
        T.equal(#MarketEvents.List(), 0, "cleared condition cooldowns do not occupy active events slots")
        T.truthy(Storage.SaveEventStore(), "SaveEventStore succeeds")
        Storage.ResetForTests()
        T.truthy(Storage.LoadEventStore(), "LoadEventStore succeeds")
        T.truthy(MarketEvents.GetCooldown(Producer.EventID("set:cycle:150")) ~= nil, "conditionCooldowns survived binary reload")

        -- 5. Coalesced MP projection transport omits record.i and respects AntiCheatPacketRate window
        sentCommands = {}
        Sync.ResetForTests()
        Storage.LoadTraders()
        for _ = 1, 10 do Storage.Transmit() end
        T.equal(#sentCommands, 0, "Transmit coalesces mutations without immediate broadcast burst")
        T.equal(Sync.Flush(false), 1, "Flush emits exactly 1 coalesced packet")
        T.equal(#sentCommands, 1, "1 broadcast sent for 10 mutations")
        local pkt = sentCommands[1]
        T.equal(pkt.command, Sync.COMMAND_PROJECTION, "uses StorageProjection command")
        T.equal(pkt.args.t["trader:bin:5"].i, nil, "MP projection strictly omits raw record.i virtual inventory")
        T.equal(pkt.args.t["trader:bin:5"].b, 405, "MP projection preserves trader metadata")

        -- Pure MP client applies projection without touching ModData
        serverFlag = false; clientFlag = true
        Storage.ResetForTests()
        T.truthy(Sync.OnServerCommand(DTCommon.MOD_ID, pkt.command, pkt.args), "client applied StorageProjection")
        T.equal(TraderService.GetRecord("trader:bin:5").b, 405, "client reads projected trader metadata")

        -- Verify ZERO DTCommon ModData keys created
        for key in pairs(modDataRoots) do
            T.equal(key, "PsychopatzCore.WorldAnchor", "unexpected GlobalModData key: " .. tostring(key))
        end

        print("dt_modstorage_sharding_and_sync_smoke: PASS")
    end)

    T.test("place_presentation", function()
        -- uses shared kernel T
        T.addPackagePaths()

        DTCommon = {
            T = function(key, fallback)
                if key == "Place_named_translation" then
                    return "Translated Market"
                end
                return fallback
            end,
        }

        local Places = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_PlacePresentation.lua"
        )

        T.truthy(Places.RegisterResolver(
            "low",
            function(id)
                if id == "community_alpha" then
                    return "Low Priority Name"
                end
            end,
            10
        ), "low-priority resolver registration")
        T.truthy(Places.RegisterResolver(
            "high",
            function(id)
                if id == "community_alpha" then
                    return "High Priority Name"
                end
            end,
            90
        ), "high-priority resolver registration")

        local name, reason = Places.Resolve("community_alpha")
        T.equal(name, "High Priority Name",
            "highest-priority human resolver wins")
        T.equal(reason, nil,
            "resolved place has no rejection reason")

        T.truthy(Places.UnregisterResolver("high"),
            "resolver removal succeeds")
        name = Places.Resolve("community_alpha")
        T.equal(name, "Low Priority Name",
            "resolver removal exposes next candidate")

        name = Places.Resolve("community_market", {
            worldKnowledge = {
                candidates = {
                    {
                        payload = {
                            communityID = "community_market",
                            marketName = "Riverside Exchange",
                        },
                    },
                },
            },
        })
        T.equal(name, "Riverside Exchange",
            "world knowledge can present canonical community ID")

        name = Places.Resolve("named_translation")
        T.equal(name, "Translated Market",
            "translation fallback remains available")

        name, reason = Places.Resolve("actor:machine-only")
        T.equal(name, nil,
            "machine actor ID must never leak to player-facing text")
        T.equal(reason, "unpresentable_machine_id",
            "machine ID rejection reason")

        name = Places.Resolve("West Point Outpost")
        T.equal(name, "West Point Outpost",
            "human-authored place names pass through unchanged")
    end)

    T.test("provider_runtime_handoff", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local ActorInventory = Actors.Inventory
        local registry = Actors.NewRegistry()
        Actors.DefaultRegistry = registry
        PsychopatzCore = PsychopatzCore or {}
        PsychopatzCore.Actors = Actors

        local worldNow = 5
        getGameTime = function()
            return { getWorldAgeHours = function() return worldNow end }
        end

        DTCommon = DTCommon or {}
        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.CoreActorPolicy = Policy

        local records = {}
        DTCommon.TraderStock = { SaveAndTransmit = function() return true end }
        DTCommon.TraderService = {
            GetRecord = function(id) return records[id] end,
            BindPhysical = function(id, npcID)
                records[id].p = npcID
                return true
            end,
            ClearPhysical = function(id)
                records[id].p = nil
                return true
            end,
        }

        local actor = assert(registry:Create({
            actorId = "actor:handoff:runtime",
            identitySeed = "handoff-runtime",
            world = { position = { x = 100, y = 200, z = 0 } },
        }))
        local acquired = assert(Actors.Provider.Acquire(actor, {
            provider = "DTAbstract",
            owner = "dtcommon:trader_world",
            authority = "server",
            now = 0,
        }))
        assert(registry:Commit(actor.actorId, {
            providerLease = acquired.providerLease,
        }, actor.revision))

        local current = registry:Get(actor.actorId)
        local journey = assert(Actors.World.StartJourney(
            current.world, actor.actorId, {
                journeyID = "journey:handoff:runtime",
                origin = { x = 100, y = 200, z = 0 },
                destination = { x = 300, y = 200, z = 0 },
                speed = 20,
                startAt = 0,
                arrivalAction = {
                    type = "dt_settlement_visit",
                    settlementID = "settlement:westpoint",
                },
            }, 0))
        assert(registry:Commit(actor.actorId, { world = journey }, current.revision))

        records["trader:handoff:runtime"] = {
            n = "Handoff Trader",
            b = 500,
            v = 1,
            ca = Policy.New({
                actorID = actor.actorId,
                provider = "DTAbstract",
                providerState = "abstract",
                destinationSettlementID = "settlement:westpoint",
            }),
        }


        local function addCoreInventoryItem(payload, itemID, fullType)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            local existing = ledger:Get(itemID)
            if not existing then
                local added
                added, reason = ledger:Add({
                    itemId = itemID,
                    fullType = fullType or "Base.Bandage",
                })
                T.truthy(added, reason)
            end
            local compact, mode = ActorInventory.ToSmallestPayload(ledger)
            T.truthy(compact, mode)
            return compact
        end

        local function hasCoreInventoryItem(payload, itemID)
            local ledger, reason = ActorInventory.Decode(payload)
            T.truthy(ledger, reason)
            return ledger:Get(itemID) ~= nil
        end

        local body = {
            x = 200, y = 200, z = 0,
            getX = function(self) return self.x end,
            getY = function(self) return self.y end,
            getZ = function(self) return self.z end,
        }

        local hoomansRecords = {}
        PNC = {
            Types = {
                NewRecord = function(def)
                    return {
                        id = def.id,
                        name = def.displayName,
                        displayName = def.displayName,
                        identity = def.identity,
                        appearance = def.appearance,
                        x = def.x, y = def.y, z = def.z,
                        persist = true,
                        runtime = {},
                    }
                end,
            },
            Registry = {
                Get = function(id) return hoomansRecords[id] end,
                AddRecord = function(record)
                    hoomansRecords[record.id] = record
                    return true
                end,
                RemoveRecord = function(id)
                    hoomansRecords[id] = nil
                end,
                GetLiveZombie = function(id)
                    if id == actor.actorId then return body end
                end,
            },
            Persistence = {
                CoreProvider = {},
            },
        }

        function PNC.Persistence.CoreProvider.BuildRecord(source, core, base)
            base = base or {}
            base.id = source.actorId
            base.identity = source.identity
            base.appearance = source.appearance
            base.social = source.social
            base.personalInventory = source.personalInventory
            base.runtime = base.runtime or {}
            return base, { actorID = source.actorId }
        end

        function PNC.Persistence.CoreProvider.Materialize(source, core, spec)
            T.equal(source.providerLease.provider, "DTLive",
                "runtime did not switch provider before materialization")
            local nextActor, reason = Actors.Provider.Materialize(source, {
                provider = "DTLive",
                owner = "dtlive:runtime",
                bodyID = "body:handoff:runtime",
                authority = "server",
                now = spec.now,
            })
            if not nextActor then return nil, reason end
            return {
                actor = nextActor,
                body = body,
                bodyID = "body:handoff:runtime",
            }
        end

        function PNC.Persistence.CoreProvider.Dematerialize(source, core, spec)
            local nextActor, reason = Actors.Provider.Dematerialize(source, {
                provider = "DTLive",
                owner = "dtlive:runtime",
                bodyID = source.providerLease.bodyID,
                authority = "server",
                now = spec.now,
            })
            if not nextActor then return nil, reason end
            nextActor.personalInventory = addCoreInventoryItem(
                source.personalInventory,
                source.actorId .. ":physical:bandage",
                "Base.Bandage"
            )
            return {
                actor = nextActor,
                body = body,
                bodyID = "body:handoff:runtime",
            }
        end

        function PNC.Persistence.CoreProvider.CaptureInventory(source, _record)
            return addCoreInventoryItem(
                source.personalInventory,
                source.actorId .. ":recovery:water",
                "Base.WaterBottleFull"
            ), "BASELINE_DELTA", "fixture_capture"
        end

        DTLive = {}
        local Runtime = T.load(
            "DTLive", "server", "DTLive/DTLive_ProviderRuntime.lua")

        local materialized, matResult = Runtime.MaterializeTrader(
            "trader:handoff:runtime", { now = 5 })
        T.truthy(materialized, matResult)
        T.equal(materialized.providerLease.provider, "DTLive",
            "materialized provider mismatch")
        T.equal(materialized.providerLease.state, "materialized",
            "provider state not materialized")
        T.equal(records["trader:handoff:runtime"].ca.provider, "DTLive",
            "trader policy did not follow provider")
        T.equal(records["trader:handoff:runtime"].p, actor.actorId,
            "physical binding was not set")
        T.truthy(math.abs(materialized.world.location.position.x - 200) < 0.001,
            "materialization did not freeze projected journey position")
        T.truthy(hoomansRecords[actor.actorId]
            and hoomansRecords[actor.actorId].runtime.dtProviderProjection == true,
            "DT-only actor was not adopted into a provider-owned Hoomans record")

        -- Simulate a physical move before returning to abstract.
        body.x = 218
        worldNow = 6
        local resumed, dematResult = Runtime.DematerializeTrader(
            "trader:handoff:runtime", { now = 6 })
        T.truthy(resumed, dematResult)
        T.equal(resumed.providerLease.provider, "DTAbstract",
            "provider did not return to DTAbstract")
        T.equal(resumed.providerLease.state, "abstract",
            "returned provider is not abstract")
        T.equal(records["trader:handoff:runtime"].ca.provider, "DTAbstract",
            "trader policy did not return to DTAbstract")
        T.equal(records["trader:handoff:runtime"].p, nil,
            "physical binding was not cleared")

        local resumedPos = Actors.World.ProjectPosition(resumed.world, 6)
        T.truthy(math.abs(resumedPos.x - 218) < 0.001,
            "abstract journey did not rebase from physical final position")
        T.equal(resumed.world.journey.journeyID, "journey:handoff:runtime",
            "handoff changed canonical journey identity")
        T.equal(resumed.world.journey.destination.x, 300,
            "handoff lost route destination")
        T.equal(hoomansRecords[actor.actorId], nil,
            "provider-owned Hoomans record survived dematerialization")
        T.truthy(hasCoreInventoryItem(
            registry:Get(actor.actorId).personalInventory,
            actor.actorId .. ":physical:bandage"
        ), "normal dematerialization did not commit durable Core inventory")

        -- Failed materialization must roll the lease back and clear temporary return
        -- metadata rather than poisoning later representation decisions.
        local successfulMaterialize = PNC.Persistence.CoreProvider.Materialize
        PNC.Persistence.CoreProvider.Materialize = function()
            return nil, "fixture_materialize_failed"
        end
        local failedMaterialize, failedReason = Runtime.MaterializeTrader(
            "trader:handoff:runtime", { now = 7 })
        T.falsy(failedMaterialize, "failed physical spawn unexpectedly succeeded")
        T.equal(failedReason, "fixture_materialize_failed",
            "failed materialization reason mismatch")
        T.equal(records["trader:handoff:runtime"].ca.returnProviderID, nil,
            "failed materialization left stale return provider")
        T.equal(registry:Get(actor.actorId).providerLease.provider, "DTAbstract",
            "failed materialization did not roll Core lease back")
        T.equal(hoomansRecords[actor.actorId], nil,
            "failed materialization left provider-owned Hoomans record")
        PNC.Persistence.CoreProvider.Materialize = successfulMaterialize

        -- Simulate a later save/reload recovery edge: Core restored a materialized
        -- DTLive lease, but Hoomans startup has conclusively reconciled the
        -- provider-owned record to abstract/missing with no live body.
        local recoveredActor = registry:Get(actor.actorId)
        local switched = assert(registry:SwitchProvider(actor.actorId, {
            provider = "DTLive",
            owner = "dtlive:runtime",
            handoffFrom = "dtcommon:trader_world",
            authority = "server",
            now = 10,
        }))
        local materializedLease = assert(Actors.Provider.Materialize(switched, {
            provider = "DTLive",
            owner = "dtlive:runtime",
            bodyID = "body:stale:restart",
            authority = "server",
            now = 10,
        }))
        assert(registry:Commit(actor.actorId, {
            providerLease = materializedLease.providerLease,
        }, switched.revision))
        records["trader:handoff:runtime"].ca =
            assert(Policy.SetProviderLease(
                records["trader:handoff:runtime"],
                registry:Get(actor.actorId).providerLease))
        records["trader:handoff:runtime"].ca.returnProviderID = "DTAbstract"

        body = nil
        hoomansRecords[actor.actorId] = {
            id = actor.actorId,
            runtime = {
                dtProviderProjection = true,
                lifecycle = { phase = "abstract", bodyState = "missing" },
            },
        }
        local recovered, recoveryReason = Runtime.RecoverMissingBody(
            "trader:handoff:runtime", { now = 11 })
        T.truthy(recovered, recoveryReason)
        T.equal(recoveryReason, "recovered_missing_body",
            "missing-body recovery reason mismatch")
        T.equal(recovered.providerLease.provider, "DTAbstract",
            "missing-body recovery did not return actor to abstract provider")
        T.equal(recovered.providerLease.state, "abstract",
            "missing-body recovery did not restore abstract lease state")
        T.equal(hoomansRecords[actor.actorId], nil,
            "missing-body recovery did not remove provider-owned Hoomans record")
        T.truthy(hasCoreInventoryItem(
            registry:Get(actor.actorId).personalInventory,
            actor.actorId .. ":recovery:water"
        ), "missing-body recovery did not commit logical inventory capture")

        -- A fresh Hoomans startup may already have hydrated this Core actor before
        -- DynamicTrading asks DTLive to materialize it. That record is canonical
        -- Hoomans state, not a temporary DT projection, so the hotswap must preserve
        -- the same table across materialize/dematerialize.
        local hydratedRecord = {
            id = actor.actorId,
            runtime = {},
            hydratedByCore = true,
        }
        hoomansRecords[actor.actorId] = hydratedRecord
        local materializedHydrated, hydratedMaterializeReason =
            Runtime.MaterializeTrader("trader:handoff:runtime", { now = 12 })
        T.truthy(materializedHydrated, hydratedMaterializeReason)
        T.equal(hoomansRecords[actor.actorId], hydratedRecord,
            "provider hotswap replaced the pre-hydrated Hoomans record")
        T.falsy(hydratedRecord.runtime.dtProviderProjection,
            "pre-hydrated Hoomans record became a temporary DT projection")

        local resumedHydrated, hydratedDematerializeReason =
            Runtime.DematerializeTrader("trader:handoff:runtime", { now = 13 })
        T.truthy(resumedHydrated, hydratedDematerializeReason)
        T.equal(hoomansRecords[actor.actorId], hydratedRecord,
            "dematerialization removed the pre-hydrated Hoomans record")
        T.falsy(hydratedRecord.runtime.dtProviderProjection,
            "dematerialization left temporary DT projection metadata")
    end)

    T.test("survivor_world_identity_parity", function()
        -- uses shared kernel T
        T.addPackagePaths()
        local mem = T.installMemoryStorage()

        isClient = function() return false end
        isServer = function() return true end

        local roots = {}
        ModData = {
            get = function(key) return roots[key] end,
            getOrCreate = function(key)
                roots[key] = roots[key] or {}
                return roots[key]
            end,
        }
        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnSave = { Add = function() end },
        }
        WorldGenParams = {
            INSTANCE = {
                getSeedString = function()
                    return "dt-survivor-world-parity"
                end,
            },
        }

        PNC = nil
        DTLive = nil
        ProjectHoomans = nil
        DTCommon = nil
        DTAbstract = {}

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local actorRegistry = Actors.NewRegistry()
        local SurvivorWorld = require
            "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
        SurvivorWorld.RuntimeStore.ResetForTests()

        local anchor = { x = 9000, y = 8500, z = 0 }
        local Config = DTCommon and DTCommon.Config or nil
        local expectedCommunities = Config and type(Config.GetInitialSettlementCount) == "function"
            and Config.GetInitialSettlementCount() or 6
        local separatePool = Config and type(Config.IsSeparateTraderPool) == "function"
            and Config.IsSeparateTraderPool() == true or false
        local maxTraders = Config and type(Config.GetMaxRoamingTraders) == "function"
            and Config.GetMaxRoamingTraders() or 8
        local expected, expectedReason =
            SurvivorWorld.Bootstrap.BuildPlan({
                seedString = "dt-survivor-world-parity",
                anchor = anchor,
                communityCount = expectedCommunities,
                groupCount = expectedCommunities,
                primaryArchetypeID = DTCommon and DTCommon.TRADER_PROFILE_ID or "DT.trader",
                primaryGroupCount = separatePool and 0 or math.min(maxTraders, expectedCommunities),
                source = "WORLD_POPULATION_BOOTSTRAP",
            })
        T.truthy(expected, expectedReason)

        local Runtime = T.load(
            "DTAbstract",
            "server",
            "DTAbstract/DTAbstract_SurvivorWorldRuntime.lua"
        )
        Runtime.SetActorRegistry(actorRegistry)

        local registry, reason = Runtime.Ensure({
            anchor = anchor,
            actorRegistry = actorRegistry,
        })
        T.truthy(registry, reason)
        T.equal(PNC, nil,
            "standalone DTAbstract unexpectedly required ProjectHoomans PNC")
        T.equal(DTLive, nil,
            "standalone DTAbstract unexpectedly required DTLive")

        local function sortedKeys(map)
            local output = {}
            for id in pairs(map or {}) do
                output[#output + 1] = id
            end
            table.sort(output, function(a, b) return a < b end)
            return output
        end

        local expectedCommunityIDs = {}
        local expectedFactionIDs = {}
        for _, item in ipairs(expected.communities or {}) do
            expectedCommunityIDs[item.communityID] = true
            expectedFactionIDs[item.factionID] = true
        end
        local expectedGroupIDs = {}
        local expectedActorIDs = {}
        for _, item in ipairs(expected.groups or {}) do
            expectedGroupIDs[item.groupID] = true
            expectedFactionIDs[item.factionID] = true
            for _, actorID in ipairs(item.memberActorIDs or {}) do
                expectedActorIDs[actorID] = true
            end
        end
        for _, item in ipairs(expected.communities or {}) do
            for _, actorID in ipairs(item.memberActorIDs or {}) do
                expectedActorIDs[actorID] = true
            end
        end

        local snapshot = registry:Snapshot()
        local actualCommunityIDs = sortedKeys(snapshot.communities)
        local actualFactionIDs = sortedKeys(snapshot.factions)
        local actualGroupIDs = sortedKeys(snapshot.groups)
        local plannedCommunityIDs = sortedKeys(expectedCommunityIDs)
        local plannedFactionIDs = sortedKeys(expectedFactionIDs)
        local plannedGroupIDs = sortedKeys(expectedGroupIDs)

        T.equal(#actualCommunityIDs, #plannedCommunityIDs,
            "canonical community count diverged from Core plan")
        T.equal(#actualFactionIDs, #plannedFactionIDs,
            "canonical faction count diverged from Core plan")
        T.equal(#actualGroupIDs, #plannedGroupIDs,
            "canonical group count diverged from Core plan")

        for index, id in ipairs(plannedCommunityIDs) do
            T.equal(actualCommunityIDs[index], id,
                "community identity diverged from Core plan")
        end
        for index, id in ipairs(plannedFactionIDs) do
            T.equal(actualFactionIDs[index], id,
                "faction identity diverged from Core plan")
        end
        for index, id in ipairs(plannedGroupIDs) do
            T.equal(actualGroupIDs[index], id,
                "group identity diverged from Core plan")
        end

        for actorID in pairs(expectedActorIDs) do
            local actor = actorRegistry:Get(actorID)
            T.truthy(actor,
                "planned Core actor missing: " .. tostring(actorID))
            T.falsy(
                actor.personalInventory
                    and actor.personalInventory.mode == "FULL",
                "untouched abstract actor persisted FULL inventory: "
                    .. tostring(actorID)
            )
        end

        local persistedWorld = false
        for path in pairs(mem.files) do
            if string.find(path, "/core/survivor_world_static", 1, true) then
                persistedWorld = true
                break
            end
        end
        T.truthy(
            persistedWorld,
            "standalone DTAbstract did not persist canonical Core world"
        )
        T.equal(
            roots["DTAbstract.SurvivorWorld"],
            nil,
            "DTAbstract created a parallel world ModData root"
        )
    end)

    T.test("trading_t0_currency_rollback", function()
        -- uses shared kernel T
        -- PsychopatzCore's physical currency adapter returns the rollback handle as
        -- its third result.  DTCommon must retain that handle, not the first boolean,
        -- when a later transfer fails.
        local record = { v = 7, b = 100, a = 1 }
        local stock = {
            count = function(_, fullType)
                return fullType == "Base.Bandage" and 1 or 0
            end,
            getWeight = function() return 0 end,
        }
        function stock:query(fullType)
            local count = self:count(fullType)
            if count < 1 then return {} end
            return { { [2] = count, [6] = 1 } }
        end
        local restorationCalls = 0
        local physical = {
            countCurrency = function() return 100 end,
            removeCurrency = function(_, amount)
                T.equal(amount, 10, "currency removal amount")
                return true, "removed", {
                    currency = true,
                    restore = function()
                        restorationCalls = restorationCalls + 1
                        return true
                    end,
                }
            end,
            restoreRemoved = function(_, details)
                if type(details) ~= "table" then
                    error("rollback requires the Core currency details table")
                end
                return details.restore() == true
            end,
        }
        function physical:weightOf() return 1 end
        function physical:canAdd() return true end

        local inventoryAPI = {
            wrapPhysicalInventory = function() return physical end,
            transfer = function(source)
                if source == stock then
                    return false, "destination_add_failed"
                end
                return true
            end,
        }

        package.preload["PsychopatzCore/Inventory/PsychopatzInventory"] =
            function() return inventoryAPI end
        package.preload["PsychopatzCore/Inventory/PsychopatzInventoryConstants"] =
            function() return { QUANTITY = 2 } end
        package.preload["PsychopatzCore/Economy/PsychopatzCurrency"] =
            function() return {} end

        PsychopatzCore = {
            RadioDeviceState = {
                FindActivePlayerDevice = function() return {} end,
            },
        }
        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {
                IsAuthority = function() return true end,
                LoadInventory = function() return stock end,
            },
            TraderStock = {
                Quote = function(_, fullType, operation)
                    return {
                        ok = true,
                        fullType = fullType,
                        operation = operation,
                        unitPrice = 10,
                    }
                end,
                MarketPrice = function() return 10 end,
            },
            TraderSupport = {
                Bounded = function(value) return tostring(value or "") end,
                PositiveInteger = function(value) return math.floor(tonumber(value) or 1) end,
            },
            TraderService = {
                GetRecord = function() return record end,
            },
        }

        DTCommon.Integrations = {
            ApplyCapacity = function() return nil, nil, "unhandled" end,
            ResolveDisplayName = function() return nil, "unhandled" end,
            ValidateTraderAccess = function() return true, true, nil end,
        }
        local Service = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderService.lua"
        )
        local ok, result = pcall(Service.ExecuteTradeBasket, {
            getInventory = function() return {} end,
        }, {
            traderID = "trader_kestrel",
            requestID = "t0-currency-rollback",
            observedStockVersion = 7,
            buyRows = {{
                fullType = "Base.Bandage",
                quantity = 1,
            }},
            sellRows = {},
        })

        T.truthy(ok, "currency rollback does not throw after transfer failure")
        T.equal(result and result.accepted, false, "failed transfer is rejected")
        T.equal(result and result.reason, "transfer_failed", "transfer failure reason")
        T.equal(restorationCalls, 1, "currency rollback handle is invoked")
    end)

    T.test("trading_t0_katana", function()
        -- uses shared kernel T
        -- The merchant stock is buy-side data only.  A player may still have an
        -- authoritative MarketSense sell quote for a concrete item outside that
        -- stock.
        PNC = {
            InventoryTransferEndpoint = {},
            InventoryUIModel = {
                BuildTradeStockRows = function(items) return items end,
            },
            ColonyStorageViewModel = {},
        }

        T.addPackagePaths({
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
            { "ProjectHoomans", "client" },
        })

        local CoreTradeEndpoint = require "PsychopatzCore/UI/Inventory/PsychopatzTradeEndpoint"

        local endpoint = CoreTradeEndpoint.New("trader_kestrel", {
            snapshot = {
                stockVersion = 4,
                items = {
                    {
                        fullType = "Base.Bandage",
                        quantity = 5,
                        unitPrice = 30,
                        sellPrice = 15,
                    },
                },
                sellRows = {
                    {
                        fullType = "Base.Katana",
                        itemIDs = { "katana-1" },
                        quantity = 1,
                        unitPrice = 225,
                    },
                },
            },
        })

        T.equal(
            endpoint:priceFor("Base.Katana", "SELL"),
            225,
            "non-stocked Base.Katana keeps its MarketSense sell quote"
        )
    end)

    T.test("world_knowledge", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.installMemoryStorage()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        PsychopatzCore = {}
        local WorldKnowledge = require
            "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"

        local data = { t = {} }
        local eventData = { events = {}, revision = 0 }
        local records = {}
        DTCommon = {
            Storage = {
                IsAuthority = function() return true end,
                GetData = function() return data end,
                GetEventData = function() return eventData end,
                Touch = function() data.touched = (data.touched or 0) + 1 end,
                Transmit = function() data.transmitted = (data.transmitted or 0) + 1 end,
                SaveEventData = function()
                    eventData.revision = eventData.revision + 1
                    return true
                end,
            },
            TraderService = {
                GetRecord = function(id) return records[id] end,
            },
            T = function(key, fallback)
                if key == "DTCommon_MarketEvent_CategoryShortage_Headline" then
                    return "FOOD SHORTAGE"
                end
                return fallback
            end,
        }

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSchema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.MarketEvents = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEventPresentation = T.load(
            "DTCommon", "shared",
            "DTCommon/DTCommon_MarketEventPresentation.lua")
        local Adapter = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_WorldKnowledge.lua")
        local actorA = "npc:dt:caravan-a"
        local actorB = "npc:dt:caravan-b"
        local actorC = "npc:dt:caravan-c"
        local actorD = "npc:dt:market-event"
        PNC = {
            Communities = {
                Get = function(id)
                    if id == "settlement:food" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }
        records["trader:caravan-a"] = {
            b = 17,
            v = 4,
            i = { rows = { { [1] = 7, [2] = 2 } } },
            ca = Policy.New({
                actorID = actorA,
                providerRevision = 1,
                lastSettlementID = "settlement:food",
            }),
        }
        records["trader:caravan-b"] = {
            ca = Policy.New({ actorID = actorB, providerRevision = 1 }),
        }
        records["trader:caravan-c"] = {
            ca = Policy.New({ actorID = actorC, providerRevision = 1 }),
        }
        records["trader:market-event"] = {
            b = 29,
            v = 8,
            i = { rows = { { [1] = 9, [2] = 1 } } },
            ca = Policy.New({
                actorID = actorD,
                providerRevision = 1,
                lastSettlementID = "settlement:food",
            }),
        }

        Adapter.Reset({ maxFacts = 32, maxActors = 8, maxRefs = 8 })
        local fact, factReason = Adapter.Publish({
            kind = "market.route",
            producer = "dynamictrading:route",
            eventID = "route:ridge:open",
            subject = { id = "route:ridge" },
            payload = { routeID = "route:ridge", marketID = "market:west" },
            occurredAt = 10,
            observedAt = 10,
            retention = "historical",
            confidence = 0.95,
        })
        T.truthy(fact, factReason)

        local acquired, acquireReason = Adapter.Acquire("trader:caravan-a",
            fact.factID, {
                authorized = true,
                provenance = "experienced",
                source = "caravan_route_observation",
                acquisitionPath = "route_observation",
                confidence = 0.95,
                learnedAt = 10,
            })
        T.truthy(acquired, acquireReason)

        local context, contextReason = Adapter.BuildConversationContext(
            "trader:caravan-a", { now = 11 })
        T.truthy(context, contextReason)
        T.equal(context.traderID, "trader:caravan-a", "context trader identity")
        T.equal(context.actorID, actorA, "context Core actor identity")
        T.equal(context.npcGossip.factRefs[1], fact.factID,
            "context references the same fact")
        T.contains(context.npcGossip.statements[1], "route:ridge",
            "DT renderer grounds the route statement")

        local unknown = Adapter.BuildConversationContext("trader:caravan-b", { now = 11 })
        T.equal(#unknown.npcGossip.statements, 0,
            "an uninformed trader has no gossip statement")

        local transferred, transferReason = Adapter.Propagate(
            "trader:caravan-a", "trader:caravan-b", {
                authorized = true,
                channel = "conversation",
                now = 12,
            })
        T.truthy(transferred, transferReason)
        T.equal(transferred[1].factID, fact.factID,
            "propagation keeps the same fact ID")
        T.equal(transferred[1].provenance, "told",
            "conversation propagation records told provenance")

        local informed = Adapter.BuildConversationContext("trader:caravan-b", {
            now = 13,
        })
        T.equal(informed.npcGossip.factRefs[1], fact.factID,
            "recipient can discuss the same fact")
        T.contains(informed.npcGossip.statements[1], "I heard",
            "recipient does not pretend to have witnessed it")

        local explanation, explainReason = Adapter.Explain(
            "trader:caravan-b", fact.factID, 13)
        T.truthy(explanation, explainReason)
        T.equal(explanation.producer, "dynamictrading:route",
            "explainability retains DT producer")
        T.equal(explanation.provenance, "told",
            "explainability retains transferred provenance")
        T.equal(explanation.sourceActorID, actorA,
            "explainability retains source actor")

        -- Provider hot-swaps keep the same trader binding and Core fact references.
        local before = Adapter.BuildConversationContext("trader:caravan-a", { now = 14 })
        records["trader:caravan-a"].ca.provider = "DTAbstract"
        records["trader:caravan-a"].ca.providerState = "abstract"
        records["trader:caravan-a"].ca.providerRevision = 2
        local materialized = Adapter.BuildConversationContext("trader:caravan-a", {
            now = 15,
        })
        records["trader:caravan-a"].ca.provider = "DTLive"
        records["trader:caravan-a"].ca.providerState = "materialized"
        records["trader:caravan-a"].ca.providerRevision = 3
        local released = Adapter.BuildConversationContext("trader:caravan-a", { now = 16 })
        T.equal(before.actorID, actorA, "abstract stage retains actor ID")
        T.equal(materialized.actorID, actorA, "physical stage retains actor ID")
        T.equal(released.actorID, actorA, "release stage retains actor ID")
        T.equal(released.npcGossip.factRefs[1], fact.factID,
            "provider hot-swap does not duplicate or lose knowledge")

        local ephemeral = Adapter.Publish({
            kind = "market.route_probe",
            producer = "dynamictrading:route",
            eventID = "probe:1",
            retention = "ephemeral",
            observedAt = 20,
        })
        T.truthy(ephemeral, "ephemeral fact accepted at runtime")
        local payload = Adapter.Save()
        T.truthy(payload, "DT save payload")
        T.equal(#payload.ledger.facts, 1,
            "ephemeral runtime observation is not persisted")

        WorldKnowledge.Reset({ maxFacts = 32, maxActors = 8, maxRefs = 8 })
        local loaded, loadReason = Adapter.Load()
        T.truthy(loaded, loadReason)
        local restored = Adapter.BuildConversationContext("trader:caravan-b", { now = 21 })
        T.equal(restored.npcGossip.factRefs[1], fact.factID,
            "reload preserves intended historical trader knowledge")

        local EventRegistry = require("DTCommon/Registries/MarketEventRegistry")
        require("DTCommon/Definitions/MarketEvents/CategoryShortage")
        local eventDefinition = EventRegistry.BuildEvent(
            "category_shortage",
            "Food",
            "dt-market:category_shortage:Food:settlement:food",
            { kind = "settlement", id = "settlement:food" },
            0,
            30,
            { targetLabel = "Food" })
        local registeredEvent, registeredReason = DTCommon.MarketEvents.Register(
            eventDefinition.eventID, eventDefinition)
        T.truthy(registeredEvent, registeredReason)
        local eventSummary, eventSummaryReason =
            DTCommon.MarketEventPresentation.Summary(
                "settlement:food", records["trader:caravan-a"], { now = 15 })
        T.truthy(eventSummary, eventSummaryReason)
        T.equal(#eventSummary.events, 1,
            "one active settlement event is presented")
        T.equal(eventSummary.events[1].scope.id, "settlement:food",
            "event presentation keeps its settlement scope")
        T.equal(eventSummary.events[1].startsAt, 0,
            "event presentation keeps its start time")
        T.equal(eventSummary.events[1].endsAt, 30,
            "event presentation keeps its expiry time")
        local eventRecord = records["trader:market-event"]
        local eventBudget = eventRecord.b
        local eventVersion = eventRecord.v
        local eventInventory = eventRecord.i
        local eventSync, eventSyncReason = Adapter.SyncMarketEvents(
            "trader:market-event", { now = 15 })
        T.truthy(eventSync, eventSyncReason)
        T.equal(eventSync.activeEventCount, 1,
            "active event is acquired on demand for one presented trader")
        T.equal(eventRecord.b, eventBudget,
            "event presentation does not mutate trader budget")
        T.equal(eventRecord.v, eventVersion,
            "event presentation does not mutate stock version")
        T.equal(eventRecord.i, eventInventory,
            "event presentation does not replace exact stock")
        local eventFactID = eventSync.facts[1].factID
        T.equal(eventSummary.events[1].factID, eventFactID,
            "Radio and WorldKnowledge projections share one fact identity")
        local eventFact = WorldKnowledge.Ledger.Get(
            WorldKnowledge.LedgerState, eventFactID)
        T.equal(eventFact.kind, "market.event",
            "published fact is typed as a market event")
        T.equal(eventFact.producer, "dynamictrading:market-events",
            "published fact keeps the authoritative producer")
        T.equal(eventFact.payload.eventID, eventDefinition.eventID,
            "published fact keeps the event identity")
        T.equal(eventFact.payload.scopeID, "settlement:food",
            "published fact keeps the event scope")
        T.equal(eventFact.expiresAt, 30,
            "published fact expires with the authoritative event")
        local eventExplanation, eventExplanationReason = Adapter.Explain(
            "trader:market-event", eventFactID, 15)
        T.truthy(eventExplanation, eventExplanationReason)
        T.equal(eventExplanation.payload.scopeID, "settlement:food",
            "event explanation exposes its scope")
        T.equal(eventExplanation.expiresAt, 30,
            "event explanation exposes its expiry")
        local eventContext = Adapter.BuildConversationContext(
            "trader:market-event", { now = 15 })
        T.contains(eventContext.npcGossip.statements[1], "FOOD SHORTAGE",
            "WorldKnowledge renders the localized event headline")
        local expiredContext = Adapter.BuildConversationContext(
            "trader:market-event", { now = 31 })
        local expiredEventSeen = false
        for _, factID in ipairs(expiredContext.npcGossip.factRefs) do
            if factID == eventFactID then expiredEventSeen = true end
        end
        T.falsy(expiredEventSeen, "expired market fact is not presented")

        -- Exercise the existing Core actor conversation service through DTCommon Talk:
        -- the adapter supplies context, while the shared semantic router still owns
        -- parsing and response selection.
        local Semantics = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local Knowledge = require "PsychopatzCore/Actors/PsychopatzActorKnowledge"
        local actorObjects = {
            [actorA] = {
                actorId = actorA,
                identity = { displayName = "Caravan A" },
                persona = { selectionSetVersion = 1 },
                social = { personality = {}, relationships = {} },
                knowledge = Knowledge.NewState(),
            },
            [actorB] = {
                actorId = actorB,
                identity = { displayName = "Caravan B" },
                persona = { selectionSetVersion = 1 },
                social = { personality = {}, relationships = {} },
                knowledge = Knowledge.NewState(),
            },
            [actorC] = {
                actorId = actorC,
                identity = { displayName = "Caravan C" },
                persona = { selectionSetVersion = 1 },
                social = { personality = {}, relationships = {} },
                knowledge = Knowledge.NewState(),
            },
            [actorD] = {
                actorId = actorD,
                identity = { displayName = "Market Event Trader" },
                persona = { selectionSetVersion = 1 },
                social = { personality = {}, relationships = {} },
                knowledge = Knowledge.NewState(),
            },
        }
        Policy.ResolveActor = function(record)
            local id = record and record.ca and record.ca.actorID
            return actorObjects[id], actorObjects[id] and nil or "actor_not_found"
        end
        DTCommon.STATUS_READY = "READY"
        DTCommon.T = function(key, fallback)
            local values = {
                DTCommon_MarketEvent_FoodShortage_Headline = "FOOD SHORTAGE",
            }
            return values[key] or fallback
        end
    end)
end)

return T.finish("debug_config.common_debug_runtime")
