-- Dual-profile (Profile A Standalone PNC==nil + Profile B Expanded ProjectHoomans)
-- SP & Delayed-Connect Dedicated MP parity smoke for DynamicTrading.

local T = require "tests/support/test"

local function buildEnv(mode, expanded)
    for k in pairs(package.loaded) do
        if string.find(k, "^PsychopatzCore/")
            or string.find(k, "^DTCommon/")
            or string.find(k, "^DTAbstract/")
            or string.find(k, "^DTHoomans/")
            or string.find(k, "^PNC/")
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
    local DTHOOMANS_SHARED = T.path("DTHoomans", "shared", "")
    local DTHOOMANS_SERVER = T.path("DTHoomans", "server", "")
    local PNC_SERVER = T.path("ProjectHoomans", "server", "")
    package.path = table.concat({
        CORE_COMMON .. "?.lua",
        CORE_SHARED .. "?.lua",
        CORE_SERVER .. "?.lua",
        DTCOMMON_SHARED .. "?.lua",
        DTCOMMON_SERVER .. "?.lua",
        DTABSTRACT_SERVER .. "?.lua",
        DTHOOMANS_SHARED .. "?.lua",
        DTHOOMANS_SERVER .. "?.lua",
        PNC_SERVER .. "?.lua",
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
    PNC = nil
    DTCommon = nil
    DTAbstract = nil
    DTHoomans = nil

    require "PsychopatzCore/00_PsychopatzCore_Init"
    local CoreActors = require "PsychopatzCore/Actors/PsychopatzActors"
    PsychopatzCore.Actors = CoreActors
    CoreActors.DefaultRegistry = CoreActors.NewRegistry()
    local SurvivorWorld = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"
    PsychopatzCore.SurvivorWorld = SurvivorWorld
    require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldBootstrapServer"

    return {
        isDedicated = isDedicated,
        hero = hero,
        setOnline = function(list) onlinePlayers = list end,
        socketSent = socketSent,
        loopbackReceived = loopbackReceived,
    }
end

-- =========================================================================
-- PROFILE A: Standalone DynamicTrading (PNC == nil) — SP & Dedicated MP
-- =========================================================================
local function runStandaloneProfile(mode)
    local env = buildEnv(mode, false)
    T.equal(PNC, nil, mode .. " Standalone: PNC must be nil")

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
    T.truthy(reg ~= nil, mode .. " Standalone: DTAbstract bootstrapped Core SurvivorWorld with PNC==nil")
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
-- PROFILE B: Expanded DynamicTrading + ProjectHoomans (DTHoomans) — SP & MP
-- =========================================================================
local function runExpandedProfile(mode)
    local env = buildEnv(mode, true)

    -- Load ProjectHoomans WorldSeedCommitted event
    require "PNC/Director/Population/PopulationDirector/PNC_WorldPopulationEvents"
    local factions = {}
    local npcs = {}
    local savedTraders = {}
    PNC.Const = { PRESENCE_LIVE = "live" }
    PNC.Registry = { Get = function(id) return npcs[id] end }
    PNC.Factions = {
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
    PNC.MobileGroupDirector = {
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
        BindCaravan = function(traderID, factionID, merchantID, npcIDs)
            savedTraders[traderID].g = factionID
            savedTraders[traderID].p = merchantID
            savedTraders[traderID].m = npcIDs
            return true
        end,
        Remove = function(id) savedTraders[id] = nil end,
    }

    local caravanTicks = 0
    DTCommon.TraderWorldRuntime = {
        Tick = function(force)
            if force then
                caravanTicks = caravanTicks + 1
                local anchor = PsychopatzCore.WorldReadiness.GetAnchor()
                DTHoomans.Caravan.Spawn(anchor.x + 50, anchor.y + 50, anchor.z, nil, nil, {
                    traderID = "dt.trader.caravan.world_1",
                    worldManaged = true,
                    presenceMode = "auto",
                })
            end
            return { spawned = 1 }
        end,
        PublishProjectionIfDirty = function() return true end,
    }

    local Caravan = require "DTHoomans/DTHoomans_CaravanService"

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

    -- ProjectHoomans PopulationDirector publishes WorldSeedCommitted -> DTHoomans materializes caravan!
    PNC.WorldPopulation.Events.WorldSeedCommitted.Publish({
        worldAgeHours = 18.0,
        factionCount = 2,
        communityCount = 1,
        groupCount = 1,
    })

    T.equal(caravanTicks, 1, mode .. " Expanded: WorldSeedCommitted triggered DTHoomans caravan materialization")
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

T.finish("dt_unified_sp_mp_dual_profile_smoke")
