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
                "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld",
                "DTCommon/00_DTCommon_Init",
            },
            serverFiles = {
                "DTCommon/DTCommon_Server",
                "DTCommon/DTCommon_TraderWorldRuntime",
                "DTCommon/DTCommon_TraderRepresentationRuntime",
                "DTCommon/00_DTCommon_Server_Init",
            },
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

    T.test("dtabstract_debug_commands_require_admin_in_mp", function()
        local cluster = MPCluster.New({ profile = "DT_STANDALONE_MP", defaultMod = "DTCommon" })
        loadCoreAndDT(cluster.server, "server")
        cluster.server:require("PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld")
        cluster.server:require("DTCommon/00_DTCommon_Server_Init")
        cluster.server:require("DTAbstract/00_DTAbstract_Init")
        cluster.server:require("DTAbstract/00_DTAbstract_Server_Init")
        cluster:boot({ idleTicks = 1 })

        cluster.server:exec(function()
            DTCommon.TraderService.Create({
                traderID = "trader_auth_1",
                displayName = "Auth Trader",
                provider = "DTAbstract",
                actorID = "actor_auth_1",
            })
        end)
        T.truthy(cluster.server:exec(function()
            return DTCommon.TraderService.GetRecord("trader_auth_1") ~= nil
        end), "seeded trader record exists")

        local alice = cluster:connectClient({ username = "NormalPlayer", x = 1000, y = 1000 })
        local admin = cluster:connectClient({ username = "AdminPlayer", x = 1010, y = 1010 })
        cluster.serverPlayersByID[admin.onlineID].getAccessLevel = function()
            return "Admin"
        end
        loadCoreAndDT(alice, "client")
        loadCoreAndDT(admin, "client")

        local function attachReplyCollector(peer)
            peer:exec(function()
                _G.DTDebugReplies = {}
                Events.OnServerCommand.Add(function(modId, cmd, args)
                    if modId == "DTAbstract" and cmd == "TraderDebugActionResult" then
                        _G.DTDebugReplies[#_G.DTDebugReplies + 1] = args
                    end
                end)
            end)
        end
        attachReplyCollector(alice)
        attachReplyCollector(admin)

        alice:exec(function()
            sendClientCommand(getPlayer(), "DTAbstract", "ForceTick", { now = 9999 })
            sendClientCommand(getPlayer(), "DTAbstract", "ForceArrival", { traderID = "trader_auth_1" })
            sendClientCommand(getPlayer(), "DTAbstract", "RemoveTrader", { traderID = "trader_auth_1" })
        end)
        cluster:flush()

        local aliceReplies = alice:exec(function() return _G.DTDebugReplies end)
        T.equal(#aliceReplies, 3, "non-admin receives 3 rejection replies")
        for i = 1, 3 do
            T.equal(aliceReplies[i].accepted, false, "non-admin debug command must be rejected")
            T.equal(aliceReplies[i].reason, "not_authorized")
        end
        T.truthy(cluster.server:exec(function()
            return DTCommon.TraderService.GetRecord("trader_auth_1") ~= nil
        end), "non-admin RemoveTrader must not delete trader record")

        admin:exec(function()
            sendClientCommand(getPlayer(), "DTAbstract", "ForceTick", { now = 100 })
        end)
        cluster:flush()
        local adminReplies = admin:exec(function() return _G.DTDebugReplies end)
        T.equal(#adminReplies, 1)
        T.equal(adminReplies[1].accepted, true, "admin ForceTick succeeds")
        cluster:teardown()
    end)
end)

T.finish("mp_cluster.mp_cluster_dual_mode")
