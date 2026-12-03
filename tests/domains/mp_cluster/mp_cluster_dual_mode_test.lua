-- Multi-peer MP Cluster integration suite verifying DT_STANDALONE_MP (PNC == nil)
-- and DT_EXPANDED_MP dual-mode isolation, transport routing, and client isolation.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")
local MPCluster = require("tools.test_kernel.lua.mp_cluster")
local BootMatrix = require("tools.test_kernel.lua.boot_matrix")

local function loadCoreAndDT(peer, mode)
    peer:require("PsychopatzCore/Collections/PC_Util")
    peer:require("PsychopatzCore/Events/PC_TickBus")
    peer:require("PsychopatzCore/Runtime/PC_RuntimeRole")
    peer:require("PsychopatzCore/Runtime/PC_Players")
    peer:require("PsychopatzCore/Runtime/PC_WorldReadiness")
    peer:require("PsychopatzCore/Runtime/PC_Transport")
    peer:require("DTCommon/00_DTCommon_Init")
    peer:require("DTCommon/DTCommon_Constants")
    peer:require("DTCommon/DTCommon_ModActivationPolicy")
    if mode == "server" then
        peer:require("DTCommon/DTCommon_TradePresentationRegistry")
        peer:require("DTCommon/DTCommon_TraderProviderRegistry")
        peer:require("DTCommon/DTCommon_TraderWorld")
        peer:require("DTCommon/DTCommon_TraderService")
        peer:require("DTCommon/DTCommon_Server")
    else
        peer:require("DTCommon/DTCommon_TradePresentationRegistry")
        peer:require("DTCommon/DTCommon_Client")
    end
end

T.suite("mp_cluster.mp_cluster_dual_mode", function()
    T.test("dt_standalone_and_expanded_mp_cluster_isolation", function()
        for _, profileName in ipairs({ "DT_STANDALONE_MP", "DT_EXPANDED_MP" }) do
            local cluster = MPCluster.New({ profile = profileName, defaultMod = "DTCommon" })
            loadCoreAndDT(cluster.server, "server")
            cluster:boot({ idleTicks = 2 })

            local c1 = cluster:connectClient({ username = "TraderClient1", x = 1000, y = 1000 })
            local c2 = cluster:connectClient({ username = "TraderClient2", x = 2000, y = 2000 })
            loadCoreAndDT(c1, "client")
            loadCoreAndDT(c2, "client")

            if profileName == "DT_STANDALONE_MP" then
                T.equal(cluster.server:exec(function() return PNC end), nil, "DT_STANDALONE_MP server has PNC == nil")
                T.equal(c1:exec(function() return PNC end), nil, "DT_STANDALONE_MP client has PNC == nil")
            end

            -- DTCommon_Client requests missing trader snapshot -> DTCommon_Server responds ONLY to requesting client
            c1:exec(function()
                _G.DTSnapshots = {}
                Events.OnServerCommand.Add(function(modId, cmd, args)
                    if modId == DTCommon.MOD_ID and cmd == "TraderSnapshot" then
                        _G.DTSnapshots[#_G.DTSnapshots + 1] = args
                    end
                end)
                DTCommon.Client.RequestSnapshot("trader:missing_1", { mode = "trade" })
            end)
            c2:exec(function()
                _G.DTSnapshots = {}
                Events.OnServerCommand.Add(function(modId, cmd, args)
                    if modId == DTCommon.MOD_ID and cmd == "TraderSnapshot" then
                        _G.DTSnapshots[#_G.DTSnapshots + 1] = args
                    end
                end)
            end)

            cluster:flush()
            T.equal(c1:exec(function() return #_G.DTSnapshots end), 1, profileName .. ": requesting client got TraderSnapshot")
            T.equal(c1:exec(function() return _G.DTSnapshots[1].traderID end), "trader:missing_1")
            T.equal(c2:exec(function() return #_G.DTSnapshots end), 0, profileName .. ": non-requesting client did not get snapshot")

            -- Client disconnect & reconnect stays residue-free
            cluster:disconnectClient(c1.onlineID)
            local c1Re = cluster:reconnectClient(c1.onlineID, { x = 1000, y = 1000 })
            loadCoreAndDT(c1Re, "client")
            c1Re:exec(function()
                _G.DTSnapshots = {}
                Events.OnServerCommand.Add(function(modId, cmd, args)
                    if modId == DTCommon.MOD_ID and cmd == "TraderSnapshot" then
                        _G.DTSnapshots[#_G.DTSnapshots + 1] = args
                    end
                end)
                DTCommon.Client.RequestSnapshot("trader:missing_2", { mode = "trade" })
            end)
            cluster:flush()
            T.equal(c1Re:exec(function() return #_G.DTSnapshots end), 1)
            T.equal(c1Re:exec(function() return _G.DTSnapshots[1].traderID end), "trader:missing_2")

            -- Pure MP client loading DTCommon_Server must attach 0 OnTick / OnClientCommand server hooks
            local beforeTick = c1Re.events.OnTick.Count()
            local beforeCmd = c1Re.events.OnClientCommand.Count()
            c1Re:require("DTCommon/DTCommon_TraderProviderRegistry")
            c1Re:require("DTCommon/DTCommon_TraderWorld")
            c1Re:require("DTCommon/DTCommon_TraderService")
            c1Re:require("DTCommon/DTCommon_Server")
            T.equal(c1Re.events.OnTick.Count(), beforeTick, profileName .. ": pure MP client must not hook DTCommon_Server OnTick")
            T.equal(c1Re.events.OnClientCommand.Count(), beforeCmd, profileName .. ": pure MP client must not hook DTCommon_Server OnClientCommand")
            cluster:teardown()
        end
    end)

    T.test("boot_matrix_and_cold_save_reload_dt_standalone", function()
        T.truthy(BootMatrix.VerifyServerClientIsolation({
            profile = "DT_STANDALONE_MP",
            modName = "DTCommon",
            forbidPNC = true,
            preludeModules = {
                "PsychopatzCore/00_PsychopatzCore_Init",
                "PsychopatzCore/Runtime/PC_RuntimeRole",
                "PsychopatzCore/Runtime/PC_Players",
                "PsychopatzCore/Runtime/PC_WorldReadiness",
                "PsychopatzCore/Runtime/PC_Transport",
                "DTCommon/00_DTCommon_Init",
                "DTCommon/DTCommon_Constants",
                "DTCommon/DTCommon_ModActivationPolicy",
                "DTCommon/DTCommon_TradePresentationRegistry",
                "DTCommon/DTCommon_TraderProviderRegistry",
                "DTCommon/DTCommon_TraderWorld",
                "DTCommon/DTCommon_TraderService",
            },
            serverFiles = { "DTCommon/DTCommon_Server" },
            clientFiles = { "DTCommon/DTCommon_Client" },
        }))

        local cluster = MPCluster.New({ profile = "DT_STANDALONE_MP", defaultMod = "DTCommon" })
        loadCoreAndDT(cluster.server, "server")
        cluster:boot({ idleTicks = 1 })
        local c1 = cluster:connectClient({ username = "TraderReload", x = 1000, y = 1000 })
        loadCoreAndDT(c1, "client")

        cluster.server:exec(function()
            local md = ModData.getOrCreate("DT_SaveCheck")
            md.epoch = 4
        end)
        local reloaded = cluster:saveAndReload(function(srv)
            loadCoreAndDT(srv, "server")
        end, function(cli)
            loadCoreAndDT(cli, "client")
        end)
        T.equal(#reloaded, 1)
        T.equal(cluster.server:exec(function() return ModData.get("DT_SaveCheck").epoch end), 4)
        T.equal(reloaded[1]:exec(function() return PNC end), nil)
        cluster:teardown()
    end)
end)

T.finish("mp_cluster.mp_cluster_dual_mode")
