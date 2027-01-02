DTCommon = DTCommon or {}
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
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
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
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

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local nowMs = PC_Util.nowMs

local function loadHaggleService()
    local svc = rawget(DTCommon, "Haggle")
    if svc then return svc end
    local loaded = require "DTCommon/DTCommon_HaggleService"
    return (type(loaded) == "table") and loaded or nil
end

local function resolvePlayerHaggleTraits(player)
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if not actorTraits then
        local loadedT = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorTraits")
        if type(loadedT) == "table" then actorTraits = loadedT end
    end
    if actorTraits and type(actorTraits.GetPlayerTraits) == "function" and player then
        local ok, list = pcall(actorTraits.GetPlayerTraits, player)
        if ok and type(list) == "table" then return list end
    end
    return nil
end

DTCommon.TraderDebugServer = DTCommon.TraderDebugServer or {}
local DebugServer = DTCommon.TraderDebugServer
DebugServer.Queue = DebugServer.Queue or {}
DebugServer.Serial = tonumber(DebugServer.Serial) or 0
DebugServer.MAX_PENDING = 8
DebugServer.Processing = DebugServer.Processing == true

DTCommon.Server = DTCommon.Server or {}
DTCommon.Server._pendingRendezvousQuotes = DTCommon.Server._pendingRendezvousQuotes or {}
DTCommon.ServerInternal = {
    RuntimeRole = RuntimeRole,
    log = log,
    canUseDebug = canUseDebug,
    send = send,
    nowMs = nowMs,
    loadHaggleService = loadHaggleService,
    resolvePlayerHaggleTraits = resolvePlayerHaggleTraits,
    getService = function() return DTCommon.TraderService or Service end,
    getTraderWorld = function() return DTCommon.TraderWorld or TraderWorld end,
    getProviders = function() return DTCommon.TraderProviders or Providers end,
}

local Rendezvous = require "DTCommon/DTCommon_Server_Rendezvous"
local HaggleAndDebug = require "DTCommon/DTCommon_Server_HaggleAndDebug"
local StockSummary = require "DTCommon/DTCommon_Server_StockSummary"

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

DTCommon.Server.HandleQuoteRendezvous = Rendezvous.HandleQuoteRendezvous
DTCommon.Server.HandleRouteToPlayer = Rendezvous.HandleRouteToPlayer
DTCommon.Server.HandleCancelRendezvous = Rendezvous.HandleCancelRendezvous
DTCommon.Server.HandleHaggleDealOffer = HaggleAndDebug.HandleHaggleDealOffer
DTCommon.Server.HandleHaggleAcceptCounter = HaggleAndDebug.HandleHaggleAcceptCounter
DTCommon.Server.HandleSubmitRendezvousBid = Rendezvous.HandleSubmitRendezvousBid
DTCommon.Server.HandleHaggleRendezvousBid = Rendezvous.HandleHaggleRendezvousBid
DTCommon.Server.HandleDeclineRendezvousOutbid = Rendezvous.HandleDeclineRendezvousOutbid
DTCommon.Server.HandleSettleRendezvousFee = Rendezvous.HandleSettleRendezvousFee
DTCommon.Server.HandleQueryStockSummary = StockSummary.HandleQueryStockSummary
DTCommon.Server.HandleReserveRendezvousItems = StockSummary.HandleReserveRendezvousItems
DTCommon.Server.HandleRegisterSourcingRequest = StockSummary.HandleRegisterSourcingRequest

-- Register ONE unified Core ActorInteraction server policy for ALL DynamicTrading
-- traders (both DTAbstract and DTLive, READY and AWAY, materialized and abstract).
local CoreInteraction = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorInteraction")
if type(CoreInteraction) == "table" and type(CoreInteraction.RegisterPolicy) == "function" then
    CoreInteraction.RegisterPolicy("dtcommon:trader", {
        ownerMod = "DynamicTrading",
        priority = 100,
        requirePlayerRadio = true,
        enforceRadioRange = false,
        matches = function(args)
            if type(args) ~= "table" then return false end
            if tostring(args.domain or "") == "dtcommon:trader" then return true end
            local tid = tostring(args.traderID or args.targetID or "")
            local svc = DTCommon.TraderService or Service
            return tid ~= "" and svc and type(svc.GetRecord) == "function"
                and svc.GetRecord(tid) ~= nil
        end,
        validate = function(player, args, ctx)
            local svc = DTCommon.TraderService or Service
            local world = DTCommon.TraderWorld or TraderWorld
            local traderID = tostring(args.traderID or args.targetID or "")
            local record = svc and type(svc.GetRecord) == "function"
                and svc.GetRecord(traderID) or nil
            if not record then return false, "trader_not_found" end
            local mode = tostring(args.mode or ctx.medium or "radio")
            local reqActorID = args.actorID or args.npcID
            local okAcc, accReason = svc.ValidateTalkAccess(player, traderID, mode, reqActorID)
            if okAcc ~= true then
                return false, accReason or "access_denied"
            end
            if mode ~= "radio" and tostring(ctx and ctx.medium or "") ~= "radio"
                and world and type(world.InterceptRendezvous) == "function"
            then
                pcall(world.InterceptRendezvous, traderID, player)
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
    local svc = DTCommon.TraderService or Service
    if command == "DebugSpawnTrader" then
        HaggleAndDebug.QueueDebugSpawn(player, args)
    elseif command == "QuoteRendezvous" then
        Rendezvous.HandleQuoteRendezvous(player, args)
    elseif command == "RouteToPlayer" then
        Rendezvous.HandleRouteToPlayer(player, args)
    elseif command == "CancelRendezvous" then
        Rendezvous.HandleCancelRendezvous(player, args)
    elseif command == "HaggleDealOffer" then
        HaggleAndDebug.HandleHaggleDealOffer(player, args)
    elseif command == "HaggleAcceptCounter" then
        HaggleAndDebug.HandleHaggleAcceptCounter(player, args)
    elseif command == "SubmitRendezvousBid" then
        Rendezvous.HandleSubmitRendezvousBid(player, args)
    elseif command == "HaggleRendezvousBid" then
        Rendezvous.HandleHaggleRendezvousBid(player, args)
    elseif command == "DeclineRendezvousOutbid" then
        Rendezvous.HandleDeclineRendezvousOutbid(player, args)
    elseif command == "SettleRendezvousFee" then
        Rendezvous.HandleSettleRendezvousFee(player, args)
    elseif command == "QueryStockSummary" then
        StockSummary.HandleQueryStockSummary(player, args)
    elseif command == "ReserveRendezvousItems" then
        StockSummary.HandleReserveRendezvousItems(player, args)
    elseif command == "RegisterSourcingRequest" then
        StockSummary.HandleRegisterSourcingRequest(player, args)
    elseif command == "RequestTrader" then
        log("INFO", "snapshot_request trader=" .. tostring(args.traderID))
        local snapshot, reason = svc.Snapshot(
            args.traderID,
            player,
            args
        )
        local timing = svc.LastSnapshotTiming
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
        local result = svc.ExecuteTradeBasket(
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
        local result = svc.ExecuteTradeBasket(player, args)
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

local function onTransportClientCommand(command, player, args)
    onClientCommand(DTCommon.MOD_ID, command, player, args)
end

if allowsServerCode() and Transport and type(Transport.RegisterServerModule) == "function" then
    Transport.RegisterServerModule(DTCommon.MOD_ID or "DTCommon", "dtcommon.server", onTransportClientCommand)
end

if allowsServerCode() and not DebugServer.TickHookRegistered then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        DebugServer.TickHookRegistered = true
        tickBus.Subscribe("dtcommon.debug_spawn_queue", HaggleAndDebug.ProcessDebugSpawnQueue, { priority = 155 })
    end
end

return DTCommon
