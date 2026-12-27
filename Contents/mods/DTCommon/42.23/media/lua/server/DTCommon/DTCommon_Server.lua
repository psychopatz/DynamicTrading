DTCommon = DTCommon or {}
local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Transport = (PsychopatzCore and PsychopatzCore.Transport)
    or require "PsychopatzCore/Runtime/PC_Transport"
local Service = DTCommon.TraderService
local TraderWorld = DTCommon.TraderWorld
    or require "DTCommon/DTCommon_TraderWorld"
local Providers = DTCommon.TraderProviders
    or require "DTCommon/DTCommon_TraderProviderRegistry"

local function log(level, message)
    print("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function canUseDebug(player)
    if not player then return true end
    if PsychopatzCore and PsychopatzCore.Debug
        and type(PsychopatzCore.Debug.CanUse) == "function"
    then
        return PsychopatzCore.Debug.CanUse(player) == true
    end
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    local hasRemote = role and type(role.HasRemoteClients) == "function"
        and role.HasRemoteClients() == true or false
    if hasRemote and type(player.getAccessLevel) == "function" then
        local access = player:getAccessLevel()
        return access ~= nil and access ~= "" and access ~= "None"
    end
    return true
end

local function send(player, command, payload)
    payload = payload or {}
    local transport = (PsychopatzCore and PsychopatzCore.Transport) or Transport
    if not transport or type(transport.SendToClient) ~= "function" then
        return false
    end
    local ok = transport.SendToClient(player, DTCommon.MOD_ID, command, payload, {
        immediate = not transport.HasTickLoop(),
    })
    return ok == true
end

DTCommon.TraderDebugServer = DTCommon.TraderDebugServer or {}
local DebugServer = DTCommon.TraderDebugServer
DebugServer.Queue = DebugServer.Queue or {}
DebugServer.Serial = tonumber(DebugServer.Serial) or 0
DebugServer.MAX_PENDING = 8
DebugServer.Processing = DebugServer.Processing == true

local function spawnPosition(args)
    local x = tonumber(args and args.x)
    local y = tonumber(args and args.y)
    local z = tonumber(args and args.z) or 0
    if x == nil or y == nil
        or x ~= x or y ~= y
        or x == math.huge or x == -math.huge
        or y == math.huge or y == -math.huge
    then
        return nil
    end
    return { x = x, y = y, z = z }
end

local function queueDebugSpawn(player, args)
    if not canUseDebug(player) then
        send(player, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            reason = "not_authorized",
        })
        return false
    end

    local position = spawnPosition(args)
    if not position then
        send(player, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            reason = "invalid_position",
        })
        return false
    end
    if #DebugServer.Queue >= DebugServer.MAX_PENDING then
        send(player, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            reason = "spawn_queue_full",
        })
        return false
    end

    DebugServer.Serial = DebugServer.Serial + 1
    local requestID = "dt_debug_spawn:" .. tostring(DebugServer.Serial)
    DebugServer.Queue[#DebugServer.Queue + 1] = {
        requestID = requestID,
        player = player,
        position = position,
    }
    log("INFO", "debug_spawn_queued request=" .. requestID
        .. " x=" .. tostring(position.x)
        .. " y=" .. tostring(position.y)
        .. " pending=" .. tostring(#DebugServer.Queue))
    send(player, "TraderDebugSpawnResult", {
        accepted = true,
        pending = true,
        requestID = requestID,
        position = position,
        reason = "queued",
    })
    return true
end

local function processDebugSpawn(job)
    local position = job.position
    log("INFO", "debug_spawn_processing request=" .. tostring(job.requestID))

    local provider = Providers.Select("spawnTrader", {
        debug = true,
        position = position,
    })
    if not provider then
        send(job.player, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            requestID = job.requestID,
            reason = "spawn_provider_unavailable",
        })
        return
    end

    local spawned, reason = TraderWorld.SpawnTrader(
        provider.id,
        {
            debug = true,
            position = position,
            worldRole = "roaming",
        }
    )
    if not spawned then
        send(job.player, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            requestID = job.requestID,
            provider = provider.id,
            reason = reason or "spawn_failed",
        })
        return
    end

    log("INFO", "debug_spawn_completed request=" .. tostring(job.requestID)
        .. " provider=" .. tostring(provider.id)
        .. " trader=" .. tostring(spawned.traderID)
        .. " actor=" .. tostring(spawned.actorID))
    send(job.player, "TraderDebugSpawnResult", {
        accepted = true,
        pending = false,
        requestID = job.requestID,
        provider = provider.id,
        traderID = spawned.traderID,
        actorID = spawned.actorID,
        position = spawned.position or position,
        reason = "spawned",
    })
end

local function processDebugSpawnQueue()
    if DebugServer.Processing or #DebugServer.Queue == 0 then return end
    local job = table.remove(DebugServer.Queue, 1)
    DebugServer.Processing = true
    local ok, err = pcall(processDebugSpawn, job)
    DebugServer.Processing = false
    if not ok then
        log("ERROR", "debug_spawn_failed request="
            .. tostring(job and job.requestID)
            .. " error=" .. tostring(err))
        send(job and job.player or nil, "TraderDebugSpawnResult", {
            accepted = false,
            pending = false,
            requestID = job and job.requestID or nil,
            reason = "spawn_internal_error",
        })
    end
end

local function buildSingleTradeBasket(args)
    local request = {}
    for key, value in pairs(args) do request[key] = value end
    local operation = string.upper(tostring(args.operation or ""))
    local row = {
        fullType = args.fullType,
        quantity = args.quantity,
        itemIDs = args.itemIDs,
        itemIDQuantities = args.itemIDQuantities,
    }
    request.buyRows = operation == DTCommon.OP_BUY and { row } or {}
    request.sellRows = operation == DTCommon.OP_SELL and { row } or {}
    return request
end

local QUOTE_CACHE_TTL_MS = 300000
DTCommon.Server = DTCommon.Server or {}
DTCommon.Server._pendingRendezvousQuotes = DTCommon.Server._pendingRendezvousQuotes or {}

local function quoteCacheKey(player, traderID)
    local pKey = "local"
    if player and type(player.getUsername) == "function" then
        local ok, name = pcall(player.getUsername, player)
        if ok and name and tostring(name) ~= "" then pKey = tostring(name) end
    end
    return pKey .. "|" .. tostring(traderID or "")
end

local function nowMs()
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function handleQuoteRendezvous(player, args)
    local traderID = tostring(args.traderID or "")
    log("INFO", "quote_rendezvous_requested trader=" .. traderID)
    local accepted, reason = false, "trader_access_service_unavailable"
    if Service and type(Service.ValidateTalkAccess) == "function" then
        accepted, reason = Service.ValidateTalkAccess(player, traderID, "radio")
    end
    if not accepted then
        send(player, "RendezvousQuoteResult", {
            accepted = false,
            traderID = traderID,
            reason = reason or "radio_access_denied",
        })
        return false, reason or "radio_access_denied"
    end
    local px = player and type(player.getX) == "function" and tonumber(player:getX()) or nil
    local py = player and type(player.getY) == "function" and tonumber(player:getY()) or nil
    local pz = player and type(player.getZ) == "function" and tonumber(player:getZ()) or 0
    if not px or not py then
        send(player, "RendezvousQuoteResult", {
            accepted = false,
            traderID = traderID,
            reason = "player_position_unavailable",
        })
        return false, "player_position_unavailable"
    end
    if not TraderWorld or type(TraderWorld.QuoteRouteToPosition) ~= "function" then
        send(player, "RendezvousQuoteResult", {
            accepted = false,
            traderID = traderID,
            reason = "trader_world_unavailable",
        })
        return false, "trader_world_unavailable"
    end
    local quote, quoteReason = TraderWorld.QuoteRouteToPosition(traderID, {
        x = px,
        y = py,
        z = pz,
    }, {
        player = player,
    })
    if not quote then
        log("WARN", "quote_rendezvous_refused trader=" .. traderID
            .. " reason=" .. tostring(quoteReason or "summon_refused"))
        send(player, "RendezvousQuoteResult", {
            accepted = false,
            traderID = traderID,
            reason = quoteReason or "summon_refused",
        })
        return false, quoteReason or "summon_refused"
    end
    local cache = DTCommon.Server._pendingRendezvousQuotes
    cache[quoteCacheKey(player, traderID)] = {
        minQuota = quote.minQuota,
        distance = quote.distance,
        etaHours = quote.etaHours,
        quotedAtMs = nowMs(),
    }
    send(player, "RendezvousQuoteResult", {
        accepted = true,
        traderID = traderID,
        distance = quote.distance,
        etaHours = quote.etaHours,
        minQuota = quote.minQuota,
        isFriend = quote.isFriend == true,
        personality = quote.personality,
        timeWasterCount = quote.timeWasterCount or 0,
        isNight = quote.isNight == true,
        isStorm = quote.isStorm == true,
    })
    return true, quote
end

local function handleRouteToPlayer(player, args)
    local traderID = tostring(args.traderID or "")
    log("INFO", "route_to_player_requested trader=" .. traderID)
    local accepted, reason = false, "trader_access_service_unavailable"
    if Service and type(Service.ValidateTalkAccess) == "function" then
        accepted, reason = Service.ValidateTalkAccess(player, traderID, "radio")
    end
    if not accepted then
        log("WARN", "route_to_player_denied trader=" .. traderID
            .. " reason=" .. tostring(reason or "radio_access_denied"))
        send(player, "RouteToPlayerResult", {
            accepted = false,
            traderID = traderID,
            reason = reason or "radio_access_denied",
        })
        return false, reason or "radio_access_denied"
    end
    local px = player and type(player.getX) == "function" and tonumber(player:getX()) or nil
    local py = player and type(player.getY) == "function" and tonumber(player:getY()) or nil
    local pz = player and type(player.getZ) == "function" and tonumber(player:getZ()) or 0
    if not px or not py then
        log("WARN", "route_to_player_no_pos trader=" .. traderID)
        send(player, "RouteToPlayerResult", {
            accepted = false,
            traderID = traderID,
            reason = "player_position_unavailable",
        })
        return false, "player_position_unavailable"
    end
    if not TraderWorld or type(TraderWorld.RouteToPosition) ~= "function" then
        send(player, "RouteToPlayerResult", {
            accepted = false,
            traderID = traderID,
            reason = "trader_world_unavailable",
        })
        return false, "trader_world_unavailable"
    end
    local qKey = quoteCacheKey(player, traderID)
    local cachedQuote = DTCommon.Server._pendingRendezvousQuotes[qKey]
    local quotedMinQuota = nil
    if type(cachedQuote) == "table" then
        local elapsed = nowMs() - (tonumber(cachedQuote.quotedAtMs) or 0)
        if elapsed >= 0 and elapsed <= QUOTE_CACHE_TTL_MS then
            quotedMinQuota = tonumber(cachedQuote.minQuota)
        end
        DTCommon.Server._pendingRendezvousQuotes[qKey] = nil
    end
    local routed, routeReason = TraderWorld.RouteToPosition(traderID, {
        x = px,
        y = py,
        z = pz,
    }, {
        player = player,
        quotedMinQuota = quotedMinQuota,
    })
    if not routed then
        log("WARN", "route_to_player_failed trader=" .. traderID
            .. " reason=" .. tostring(routeReason or "route_failed"))
        send(player, "RouteToPlayerResult", {
            accepted = false,
            traderID = traderID,
            reason = routeReason or "route_failed",
        })
        return false, routeReason or "route_failed"
    end
    local runtime = DTCommon and DTCommon.TraderWorldRuntime or nil
    if runtime then
        runtime.NextActiveTickAt = nil
        if type(runtime.PublishProjectionIfDirty) == "function" then
            pcall(runtime.PublishProjectionIfDirty, true)
        end
    end
    log("INFO", "route_to_player_accepted trader=" .. traderID
        .. " dist=" .. tostring(routed.distance)
        .. " eta=" .. tostring(routed.etaHours)
        .. " journey=" .. tostring(routed.journeyID))
    send(player, "RouteToPlayerResult", {
        accepted = true,
        traderID = traderID,
        distance = routed.distance,
        etaHours = routed.etaHours,
        journeyID = routed.journeyID,
        minQuota = routed.minQuota,
    })
    return true, routed
end

local function handleCancelRendezvous(player, args)
    local traderID = tostring(args.traderID or "")
    if traderID == "" or not TraderWorld or type(TraderWorld.CancelRendezvous) ~= "function" then
        send(player, "RouteToPlayerResult", {
            accepted = false,
            cancelled = true,
            traderID = traderID,
            reason = "cancel_unavailable",
        })
        return false, "cancel_unavailable"
    end
    local res, status = TraderWorld.CancelRendezvous(traderID, { player = player })
    send(player, "RouteToPlayerResult", {
        accepted = res ~= nil,
        cancelled = true,
        traderID = traderID,
        reason = tostring(status or "cancelled_polite"),
    })
    return res ~= nil, status
end

DTCommon.Server = DTCommon.Server or {}
DTCommon.Server.HandleQuoteRendezvous = handleQuoteRendezvous
DTCommon.Server.HandleRouteToPlayer = handleRouteToPlayer
DTCommon.Server.HandleCancelRendezvous = handleCancelRendezvous

-- Register ONE unified Core ActorInteraction server policy for ALL DynamicTrading
-- traders (both DTAbstract and DTLive, READY and AWAY, materialized and abstract).
local okIX, CoreInteraction = pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")
if okIX and type(CoreInteraction) == "table" and type(CoreInteraction.RegisterPolicy) == "function" then
    CoreInteraction.RegisterPolicy("dtcommon:trader", {
        ownerMod = "DynamicTrading",
        priority = 100,
        requirePlayerRadio = true,
        enforceRadioRange = false,
        matches = function(args)
            if type(args) ~= "table" then return false end
            if tostring(args.domain or "") == "dtcommon:trader" then return true end
            local tid = tostring(args.traderID or args.targetID or "")
            return tid ~= "" and Service and type(Service.GetRecord) == "function"
                and Service.GetRecord(tid) ~= nil
        end,
        validate = function(player, args, ctx)
            local traderID = tostring(args.traderID or args.targetID or "")
            local record = Service and type(Service.GetRecord) == "function"
                and Service.GetRecord(traderID) or nil
            if not record then return false, "trader_not_found" end
            local mode = tostring(args.mode or ctx.medium or "radio")
            local reqActorID = args.actorID or args.npcID
            local okAcc, accReason = Service.ValidateTalkAccess(player, traderID, mode, reqActorID)
            if okAcc ~= true then
                return false, accReason or "access_denied"
            end
            local ca = type(record.ca) == "table" and record.ca or {}
            local resolvedActorID = tostring(reqActorID or ca.actorID or record.p or record.l or "")
            return true, "authorized", {
                traderID = traderID,
                targetID = traderID,
                actorID = resolvedActorID ~= "" and resolvedActorID or nil,
                provider = tostring(ca.provider or (DTLive and "DTLive" or "DTAbstract")),
                providerState = tostring(ca.providerState or (tonumber(record.a) == 1 and "abstract" or "materialized")),
                displayName = record.n,
            }
        end,
    })
end

local function onClientCommand(module, command, player, args)
    if module ~= DTCommon.MOD_ID then return end
    args = type(args) == "table" and args or {}
    if command == "DebugSpawnTrader" then
        queueDebugSpawn(player, args)
    elseif command == "QuoteRendezvous" then
        handleQuoteRendezvous(player, args)
    elseif command == "RouteToPlayer" then
        handleRouteToPlayer(player, args)
    elseif command == "CancelRendezvous" then
        handleCancelRendezvous(player, args)
    elseif command == "RequestTrader" then
        log("INFO", "snapshot_request trader=" .. tostring(args.traderID))
        local snapshot, reason = Service.Snapshot(
            args.traderID,
            player,
            args
        )
        local timing = Service.LastSnapshotTiming
        local sellStats = DTCommon.TraderStock and DTCommon.TraderStock.LastSellScanStats or nil
        local timingText = ""
        if type(timing) == "table" then
            timingText = " sell=" .. tostring(timing.sellRows or 0)
                .. " ms=" .. tostring(timing.totalMs or 0)
                .. " (acc=" .. tostring(timing.accMs or 0)
                .. " load=" .. tostring(timing.loadMs or 0)
                .. " ctx=" .. tostring(timing.ctxMs or 0)
                .. " items=" .. tostring(timing.itemsMs or 0)
                .. " sell=" .. tostring(timing.sellMs or 0)
                .. " social=" .. tostring(timing.socialMs or 0) .. ")"
            if type(sellStats) == "table" then
                timingText = timingText
                    .. " scan=" .. tostring(sellStats.scanned or 0)
                    .. "/" .. tostring(sellStats.eligible or 0)
                if (tonumber(sellStats.slowMs) or 0) > 0 then
                    timingText = timingText
                        .. " slow=" .. tostring(sellStats.slowItem or "")
                        .. ":" .. tostring(sellStats.slowMs) .. "ms"
                end
            end
        end
        log("INFO", "snapshot_response trader=" .. tostring(args.traderID)
            .. " items=" .. tostring(snapshot and #(snapshot.items or {}) or 0)
            .. " reason=" .. tostring(reason)
            .. timingText)
        send(player, "TraderSnapshot", snapshot or {
            traderID = args.traderID,
            reason = reason,
        })
    elseif command == "TradeRequest" then
        log("INFO", "trade_request trader=" .. tostring(args.traderID)
            .. " request=" .. tostring(args.requestID))
        local result = Service.ExecuteTradeBasket(
            player,
            buildSingleTradeBasket(args)
        )
        log("INFO", "trade_response trader=" .. tostring(args.traderID)
            .. " accepted=" .. tostring(result and result.accepted)
            .. " reason=" .. tostring(result and result.reason))
        send(player, "TradeResult", result)
    elseif command == "RequestStorageProjection" then
        local Sync = DTCommon and DTCommon.StorageSync
        if Sync and type(Sync.SendAllToPlayer) == "function" then
            Sync.SendAllToPlayer(player)
        end
    elseif command == "TradeBasketRequest" then
        log("INFO", "trade_basket_request trader=" .. tostring(args.traderID)
            .. " request=" .. tostring(args.requestID))
        local result = Service.ExecuteTradeBasket(player, args)
        log("INFO", "trade_basket_response trader=" .. tostring(args.traderID)
            .. " accepted=" .. tostring(result and result.accepted)
            .. " reason=" .. tostring(result and result.reason))
        send(player, "TradeResult", result)
    end
end

local function allowsServerCode()
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if role and type(role.HasServerAuthority) == "function" then
        return role.HasServerAuthority() == true
    end
    if role and type(role.AllowsServerCode) == "function" then
        return role.AllowsServerCode() == true
    end
    return true
end

if allowsServerCode() and Events and Events.OnClientCommand
    and type(Events.OnClientCommand.Add) == "function"
then
    Events.OnClientCommand.Add(onClientCommand)
end

if allowsServerCode() and not DebugServer.TickHookRegistered then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if tickBus and type(tickBus.Subscribe) == "function" then
        DebugServer.TickHookRegistered = true
        tickBus.Subscribe("dtcommon.debug_spawn_queue", processDebugSpawnQueue, { priority = 155 })
    elseif Events and Events.OnTick
        and type(Events.OnTick.Add) == "function"
    then
        DebugServer.TickHookRegistered = true
        Events.OnTick.Add(processDebugSpawnQueue)
    end
end

return DTCommon
