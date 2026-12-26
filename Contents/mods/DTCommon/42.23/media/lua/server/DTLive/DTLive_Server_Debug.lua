if DTLive and DTLive.Enabled == false then return end
-- Debug, teleport, and caravan spawn command handlers for DTLive.Server.
-- Kahlua2-safe Lua 5.1.
DTLive = DTLive or {}
local I = DTLive.Internal or {}

local MAX_DEBUG_ROW_DIAGNOSTICS = 32

local function compareDebugTraderRow(left, right)
    return tostring(left.traderID) < tostring(right.traderID)
end

local function sortList(list, cmp)
    if type(list) ~= "table" or #list < 2 then return list end
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        return util.sort(list, cmp)
    end
    for i = 2, #list do
        local item = list[i]
        local j = i - 1
        while j >= 1 and cmp(item, list[j]) do
            list[j + 1] = list[j]
            j = j - 1
        end
        list[j + 1] = item
    end
    return list
end

local function countMembers(faction, record)
    local count = 0
    if faction and type(faction.memberIDs) == "table" then
        for _, _ in pairs(faction.memberIDs) do count = count + 1 end
    elseif record and type(record.m) == "table" then
        count = #record.m
    end
    return count
end

local function leaderState(npcID)
    if not npcID or not PNC or not PNC.Registry then return {} end
    local record = type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(npcID) or nil
    if not record then return {} end
    local body = type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(npcID) or nil
    local x = body and body.getX and body:getX() or record.x
    local y = body and body.getY and body:getY() or record.y
    local z = body and body.getZ and body:getZ() or record.z
    return {
        npcID = tostring(record.id or npcID),
        x = tonumber(x) or 0,
        y = tonumber(y) or 0,
        z = tonumber(z) or 0,
        presence = tostring(record.presenceState or "unknown"),
        alive = record.alive ~= false,
    }
end

local function traderDebugRows()
    local service = I.getService()
    local output = {}
    local diagnosticCount = 0
    if not service or type(service.ForEach) ~= "function" then
        return output
    end
    service.ForEach(function(traderID, record)
        local faction = record and record.g and PNC.Factions
            and PNC.Factions.Get(record.g) or nil
        local leaderID = record and (record.p or record.l)
            or faction and faction.leaderNPCID or nil
        local leader = leaderState(leaderID)
        local mobile = faction and faction.mobile or nil
        output[#output + 1] = {
            traderID = tostring(traderID),
            name = tostring(record and record.n or traderID),
            status = tostring(record and record.s or "UNKNOWN"),
            factionID = record and record.g and tostring(record.g) or nil,
            factionStatus = faction and tostring(faction.status) or "missing",
            leaderNPCID = leader.npcID or (leaderID and tostring(leaderID)),
            memberNPCIDs = type(record and record.m) == "table"
                and record.m or {},
            memberCount = countMembers(faction, record),
            x = leader.x or 0,
            y = leader.y or 0,
            z = leader.z or 0,
            presence = leader.presence or "unknown",
            alive = leader.alive ~= false,
            pathMode = mobile and tostring(mobile.pathMode) or "none",
            controlMode = mobile and tostring(mobile.controlMode) or "none",
            abstractAccess = record and record.a == 1 or false,
        }
        diagnosticCount = diagnosticCount + 1
        if diagnosticCount <= MAX_DEBUG_ROW_DIAGNOSTICS then
            I.log("INFO", "debug_trader_moddata trader=" .. tostring(traderID)
                .. " faction=" .. tostring(record and record.g)
                .. " leader=" .. tostring(record and record.l)
                .. " physical=" .. tostring(record and record.p)
                .. " members=" .. tostring(#((record and record.m) or {}))
                .. " factionStatus=" .. tostring(faction and faction.status)
                .. " mobile=" .. tostring(mobile ~= nil)
                .. " path=" .. tostring(mobile and mobile.pathMode)
                .. " control=" .. tostring(mobile and mobile.controlMode))
        end
    end)
    if diagnosticCount > MAX_DEBUG_ROW_DIAGNOSTICS then
        I.log("INFO", "debug_trader_moddata_truncated rows="
            .. tostring(diagnosticCount)
            .. " limit=" .. tostring(MAX_DEBUG_ROW_DIAGNOSTICS))
    end
    sortList(output, compareDebugTraderRow)
    return output
end

local function sendTraderDebugList(player, notice)
    local traders = traderDebugRows()
    local pending = DTLive.Caravan
        and DTLive.Caravan.GetPendingDebug
        and DTLive.Caravan.GetPendingDebug() or {}
    I.log("INFO", "debug_list_sent traders=" .. tostring(#traders)
        .. " pending=" .. tostring(#pending)
        .. " notice=" .. tostring(notice))
    I.send(player, "TraderDebugList", {
        traders = traders,
        pending = pending,
        notice = notice,
    })
end

local function resolveTeleport()
    if PsychopatzCore and PsychopatzCore.Teleport then
        return PsychopatzCore.Teleport
    end
    local loaded, teleport = pcall(
        require, "PsychopatzCore/World/PsychopatzTeleport")
    if loaded and type(teleport) == "table" then return teleport end
    return nil
end

local function teleportToTrader(player, traderID)
    if not I.canUseDebug(player) then return false, "debug_denied" end
    local service = I.getService()
    traderID = tostring(traderID or "")
    local record = service and service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    local npcID = record.p or record.l
    if not npcID then return false, "trader_leader_missing" end

    local handler = PNC and PNC.ServerDebugCommandHandler
    local internal = handler and handler.Internal
    if internal and type(internal.TeleportPlayerToRecord) == "function" then
        if internal.TeleportPlayerToRecord(player, npcID) then
            return true
        end
    end

    local npc = PNC and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(npcID) or nil
    if not npc then return false, "npc_not_found" end
    local x = tonumber(npc.x) or 0
    local y = tonumber(npc.y) or 0
    local z = tonumber(npc.z) or 0
    local teleport = resolveTeleport()
    if not teleport or type(teleport.ToCoordinates) ~= "function" then
        return false, "teleport_unavailable"
    end
    local ok, reason = teleport.ToCoordinates(player, x + 1.5, y + 1.5, z)
    if ok then return true end
    return false, reason or "teleport_unavailable"
end

local function spawnTrader(player, args, onComplete, onAccepted)
    if not I.canUseDebug(player) then
        return nil, "debug_denied"
    end
    if not DTLive.Caravan
        or type(DTLive.Caravan.Spawn) ~= "function"
    then
        return nil, "caravan_service_unavailable"
    end
    local x = I.number(args and args.x, player and player:getX())
    local y = I.number(args and args.y, player and player:getY())
    local z = I.number(args and args.z, player and player:getZ())
    return DTLive.Caravan.Spawn(x, y, z, onComplete, onAccepted, {
        debug = true,
        presenceMode = "live",
    })
end

local function sendSpawnResult(player, ok, status, caravan)
    local service = I.getService()
    local traderID = caravan and caravan.traderID or nil
    local npcID = caravan and caravan.leaderNPCID or nil
    if not ok or not traderID or not npcID then
        I.send(player, "TraderSpawned", {
            accepted = false,
            reason = status or "npc_spawn_failed",
        })
        return
    end
    local snapshot = service and service.Snapshot
        and service.Snapshot(traderID, player) or nil
    I.send(player, "TraderSpawned", {
        accepted = true,
        traderID = traderID,
        npcID = tostring(npcID),
        status = status,
        factionID = caravan.factionID,
        memberNPCIDs = caravan.memberIDs,
        snapshot = snapshot,
    })
    I.log("INFO", "spawn_completed trader=" .. tostring(traderID)
        .. " merchant=" .. tostring(npcID)
        .. " faction=" .. tostring(caravan.factionID)
        .. " members=" .. tostring(#(caravan.memberIDs or {})))
end

function I.handleSpawn(player, args)
    local completed = false
    local function onAccepted(request)
        I.log("INFO", "spawn_request request=" .. tostring(request.requestID)
            .. " faction=" .. tostring(request.factionID)
            .. " status=" .. tostring(request.status))
        I.send(player, "TraderSpawnStarted", {
            accepted = true,
            requestID = request.requestID,
            factionID = request.factionID,
            status = request.status,
        })
    end
    local function onComplete(ok, status, caravan)
        if completed then return end
        completed = true
        if not ok then
            I.log("WARN", "spawn_failed reason=" .. tostring(status))
        end
        sendSpawnResult(player, ok, status, caravan)
    end
    local request, reason = spawnTrader(
        player, args, onComplete, onAccepted)
    if not request then
        I.log("WARN", "spawn_rejected reason=" .. tostring(reason))
        I.send(player, "TraderSpawned", {
            accepted = false,
            reason = reason,
        })
        return
    end
end

function I.handleDebugCommand(player, command, args)
    if not I.canUseDebug(player) then
        I.send(player, "TraderDebugActionResult", {
            accepted = false,
            reason = "debug_denied",
        })
        return true
    end
    if command == "DebugListTraders" then
        sendTraderDebugList(player, "refreshed")
        return true
    end
    if command == "DebugEnsureSettlementTraders" then
        local settlement = DTLive and DTLive.Settlement or nil
        local summary = settlement
            and type(settlement.EnsureBindings) == "function"
            and settlement.EnsureBindings() or nil
        I.log("INFO", "debug_ensure_settlement_traders bound="
            .. tostring(summary and summary.bound)
            .. " alreadyBound=" .. tostring(summary and summary.alreadyBound)
            .. " withoutTrader=" .. tostring(summary and summary.withoutTrader)
            .. " failed=" .. tostring(summary and summary.failed))
        I.send(player, "TraderDebugActionResult", {
            accepted = summary ~= nil,
            action = "ensure_settlement_traders",
            reason = summary ~= nil
                and "swept" or "settlement_service_unavailable",
        })
        sendTraderDebugList(player, "refreshed")
        return true
    end
    if command == "DebugRoamingTick" then
        local runtime = DTCommon and DTCommon.TraderWorldRuntime or nil
        local world = DTCommon and DTCommon.TraderWorld or nil
        local summary = runtime
            and type(runtime.Tick) == "function"
            and runtime.Tick(true) or (
                world and type(world.Tick) == "function"
                and world.Tick(true) or nil
            )
        I.log("INFO", "debug_roaming_tick managed="
            .. tostring(summary and summary.managed)
            .. " spawned=" .. tostring(summary and summary.spawned)
            .. " skipped=" .. tostring(summary and summary.skipped))
        I.send(player, "TraderDebugActionResult", {
            accepted = summary ~= nil,
            action = "roaming_tick",
            reason = summary and "checked" or "lifecycle_unavailable",
        })
        sendTraderDebugList(player, "refreshed")
        return true
    end
    if command == "DebugTeleportTrader" then
        local ok, reason = teleportToTrader(
            player, args and args.traderID or nil)
        I.send(player, "TraderDebugActionResult", {
            accepted = ok == true,
            action = "teleport",
            traderID = args and args.traderID or nil,
            reason = ok == true and "teleported" or reason,
        })
        return true
    end
    return false
end

return I
