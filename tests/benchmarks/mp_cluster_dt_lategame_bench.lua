-- Tier 3 MPCluster-backed full-stack benchmark for DynamicTrading:
-- 1) dt_standalone_mp8_lategame: DT_STANDALONE_MP (PNC == nil), 8 concurrent clients,
--    60 active traders, roaming TraderWorldRuntime.Tick + RequestTrader bursts + saveAndReload.
-- 2) dt_expanded_mp4_lategame: DT_EXPANDED_MP, 4 concurrent clients, roaming + snapshot traffic.
package.path = (os.getenv("PZ_TEST_CORE_REPOSITORY") or "../psychopatzCore") .. "/?.lua;" .. package.path
local Bench = require("tools.test_kernel.lua.bench_harness")

local function loadCore(peer, withSurvivorWorld)
    peer.env.print = function() end
    peer:require("PsychopatzCore/00_PsychopatzCore_Init")
    peer:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    peer:require("PsychopatzCore/Runtime/PC_Players")
    peer:require("PsychopatzCore/Runtime/PC_WorldReadiness")
    peer:require("PsychopatzCore/Runtime/PC_Transport")
    if withSurvivorWorld then
        peer:require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld")
    end
end

local function loadDTServer(cluster, withAbstract, seedTraders)
    loadCore(cluster.server, true)
    cluster.server:require("DTCommon/00_DTCommon_Init")
    cluster.server:require("DTCommon/00_DTCommon_Server_Init")
    if withAbstract then
        cluster.server:require("DTAbstract/00_DTAbstract_Init")
        cluster.server:require("DTAbstract/00_DTAbstract_Server_Init")
    end
    if seedTraders then
        cluster:boot({ idleTicks = 0 })
        cluster.server:exec(function()
            PsychopatzCore.WorldReadiness.AnchorWorld({ x = 1000, y = 1000, z = 0 })
            for i = 1, 60 do
                DTCommon.TraderService.Create({
                    traderID = "bench_trader_" .. tostring(i),
                    displayName = "Bench Trader " .. tostring(i),
                    provider = withAbstract and "DTAbstract" or "DTCommon",
                    actorID = "bench_actor_" .. tostring(i),
                    budget = 5000 + i * 25,
                })
            end
            local md = ModData.getOrCreate("DT_BenchSave")
            md.tradersCount = 60
        end)
    end
end

local function loadDTClient(client, withAbstract)
    loadCore(client, false)
    client:require("DTCommon/00_DTCommon_Init")
    client:require("DTCommon/DTCommon_Client")
    if withAbstract then
        client:require("DTAbstract/00_DTAbstract_Init")
    end
end

local standalone = Bench.RunScenario({
    name = "dt_standalone_mp8_lategame",
    profile = "DT_STANDALONE_MP",
    defaultMod = "DTCommon",
    clients = 8,
    chunkStreaming = true,
    warmupTicks = 5,
    ticks = 60,
    minuteEvery = 30,
    tenMinuteEvery = 60,
    hourEvery = 60,
    setup = function(cluster)
        loadDTServer(cluster, true, true)
    end,
    onClientConnected = function(_, client)
        loadDTClient(client, true)
    end,
    onTick = function(cluster, tick)
        if tick > 0 and tick % 15 == 0 then
            cluster.server:exec(function(t)
                DTCommon.TraderWorldRuntime.Tick(true, 100 + t * 0.25)
            end, tick)
        end
        if tick > 0 and tick % 5 == 0 then
            local clientIdx = ((tick / 5 - 1) % #cluster.clients) + 1
            local traderIdx = ((tick - 1) % 60) + 1
            cluster.clients[clientIdx]:exec(function(tid)
                DTCommon.Client.RequestSnapshot(tid, { mode = "trade" })
            end, "bench_trader_" .. tostring(traderIdx))
        end
    end,
    onTeardown = function(cluster)
        local data = cluster.server:exec(function()
            assert(PNC == nil, "DT_STANDALONE_MP must never leak PNC")
            return DTCommon.Storage.GetData()
        end)
        local modBytes = require("tools.test_kernel.lua.mp_cluster").EstimatePacketBytes(data)
        cluster:saveAndReload(function(srv)
            loadDTServer({ server = srv }, true, false)
        end, function(cli)
            loadDTClient(cli, true)
        end)
        local surviving = cluster.server:exec(function()
            local md = ModData.get("DT_BenchSave")
            return md and md.tradersCount == 60
        end)
        assert(surviving, "ModData epoch must survive cold saveAndReload")
        assert(cluster.clients[1]:exec(function() return PNC == nil end), "reloaded client must not leak PNC")
        return { traderStoreBytes = modBytes }
    end,
    budgets = {
        maxModDataPctOfBlock = 50.0,
    },
})

local expanded = Bench.RunScenario({
    name = "dt_expanded_mp4_lategame",
    profile = "DT_EXPANDED_MP",
    defaultMod = "DTCommon",
    clients = 4,
    chunkStreaming = true,
    warmupTicks = 5,
    ticks = 60,
    minuteEvery = 30,
    tenMinuteEvery = 60,
    hourEvery = 60,
    setup = function(cluster)
        loadDTServer(cluster, false, true)
    end,
    onClientConnected = function(_, client)
        loadDTClient(client, false)
    end,
    onTick = function(cluster, tick)
        if tick > 0 and tick % 15 == 0 then
            cluster.server:exec(function(t)
                DTCommon.TraderWorldRuntime.Tick(true, 200 + t * 0.25)
            end, tick)
        end
        if tick > 0 and tick % 6 == 0 then
            local clientIdx = ((tick / 6 - 1) % #cluster.clients) + 1
            local traderIdx = ((tick - 1) % 60) + 1
            cluster.clients[clientIdx]:exec(function(tid)
                DTCommon.Client.RequestSnapshot(tid, { mode = "trade" })
            end, "bench_trader_" .. tostring(traderIdx))
        end
    end,
    budgets = {
        maxModDataPctOfBlock = 50.0,
    },
})

Bench.EmitReport("mp_cluster_dt_lategame", { standalone, expanded }, {})
