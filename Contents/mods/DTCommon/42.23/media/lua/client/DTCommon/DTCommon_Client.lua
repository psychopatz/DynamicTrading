local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}
DTCommon.Client = DTCommon.Client or {}

local Client = DTCommon.Client
local Presentations = DTCommon.TradePresentations
    or require "DTCommon/DTCommon_TradePresentationRegistry"
Client.Snapshots = Client.Snapshots or {}
Client.StockSummaries = Client.StockSummaries or {}
Client.PendingOpen = Client.PendingOpen or {}
Client.AccessContext = Client.AccessContext or {}
Client.InFlightSnapshotAt = Client.InFlightSnapshotAt or {}
Client.RequestSerial = tonumber(Client.RequestSerial) or 0
Client.RefusalIntel = Client.RefusalIntel or {}

local function nowMs()
    if getTimeInMillis then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return nil
end

local function log(level, message)
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function player()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

local function resolveTransport()
    if PsychopatzCore and PsychopatzCore.Transport then
        return PsychopatzCore.Transport
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Runtime/PC_Transport")
    if type(mod) == "table" then return mod end
    return nil
end

local function sendToAuthority(command, payload, current, moduleId)
    local transport = resolveTransport()
    local modId = tostring(moduleId or DTCommon.MOD_ID or "DTCommon")
    if not current or not transport or not transport.CanSendToAuthority(modId, command) then
        return false
    end
    local ok = transport.SendToAuthority(modId, command, payload or {}, current)
    return ok == true
end

local function activeConversationHost()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local host = conv and type(conv.GetActiveHost) == "function"
        and conv.GetActiveHost() or nil
    if not host then
        local inline = conv and conv.Inline and conv.Inline.active or nil
        host = (inline and inline.host) or (conv and conv.instance) or nil
    end
    return host
end

Client.Internal = {
    nowMs = nowMs,
    log = log,
    player = player,
    resolveTransport = resolveTransport,
    sendToAuthority = sendToAuthority,
    activeConversationHost = activeConversationHost,
    getPresentations = function() return DTCommon.TradePresentations or Presentations end,
}

local Trade = require "DTCommon/DTCommon_Client_Trade"
local Rendezvous = require "DTCommon/DTCommon_Client_Rendezvous"
local StockSummary = require "DTCommon/DTCommon_Client_StockSummary"
local AdvertiserClient = require "DTCommon/DTCommon_TraderAdvertiser_Client"

Client.RequestSnapshot = Trade.RequestSnapshot
Client.OpenTrader = Trade.OpenTrader
Client.OpenSnapshot = Trade.OpenSnapshot
Client.SubmitTrade = Trade.SubmitTrade
Client.SubmitTradeBasket = Trade.SubmitTradeBasket
Client.RequestRendezvousQuote = Trade.RequestRendezvousQuote
Client.RequestRouteToPlayer = Trade.RequestRouteToPlayer
Client.CancelRendezvous = Trade.CancelRendezvous
Client.SubmitHaggleOffer = Trade.SubmitHaggleOffer
Client.AcceptHaggleCounter = Trade.AcceptHaggleCounter
Client.HandleHaggleDealResult = Trade.HandleHaggleDealResult
Client.SubmitRendezvousBid = Trade.SubmitRendezvousBid
Client.HaggleRendezvousBid = Trade.HaggleRendezvousBid
Client.DeclineRendezvousOutbid = Trade.DeclineRendezvousOutbid
Client.SettleRendezvousFee = Trade.SettleRendezvousFee

Client.HandleRendezvousQuoteResult = Rendezvous.HandleRendezvousQuoteResult
Client.HandleRouteToPlayerResult = Rendezvous.HandleRouteToPlayerResult
Client.HandleRendezvousBidResult = Rendezvous.HandleRendezvousBidResult
Client.HandleRendezvousOutbidAlert = Rendezvous.HandleRendezvousOutbidAlert
Client.HandleRendezvousFeeResult = Rendezvous.HandleRendezvousFeeResult
Client.RequestStockSummary = StockSummary.RequestStockSummary
Client.HandleStockSummaryResult = StockSummary.HandleStockSummaryResult
Client.ReserveRendezvousItems = StockSummary.ReserveRendezvousItems
Client.HandleReserveItemsResult = StockSummary.HandleReserveItemsResult
Client.RegisterSourcingRequest = StockSummary.RegisterSourcingRequest
Client.HandleSourcingRequestResult = StockSummary.HandleSourcingRequestResult
Client.HandleTraderAdvertBark = AdvertiserClient.HandleTraderAdvertBark

local function onServerCommand(module, command, args)
    if module ~= DTCommon.MOD_ID then return end
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    if traderID == "" then
        -- Queued debug-spawn acknowledgements intentionally carry only a
        -- request ID and position. DTCommon_TraderDebug owns that surface;
        -- do not misclassify its provider-neutral response as a trader
        -- snapshot/trade response or emit a false warning.
        if command == "TraderDebugSpawnResult" or command == "StorageProjection" then return end
        log("WARN", "server_command_missing_trader command=" .. tostring(command))
        return
    end
    local currentPresentations = DTCommon.TradePresentations or Presentations
    if command == "TraderSnapshot" then
        Client.InFlightSnapshotAt[traderID] = nil
        local validSnapshot = type(args.items) == "table"
        log("INFO", "snapshot_received trader=" .. traderID
            .. " items=" .. tostring(validSnapshot and #args.items or 0)
            .. " reason=" .. tostring(args.reason))
        if not validSnapshot then
            Client.PendingOpen[traderID] = nil
            local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
            if convo and type(convo.Resume) == "function" and convo.instance and convo.instance.suspended then
                convo.Resume()
            end
            local host = activeConversationHost()
            if host and host.session then
                local reasonCode = tostring(args.reason or "")
                local reasonText
                if reasonCode == "trader_hostile_cutoff" then
                    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
                    if Lines and type(Lines.TradeCutoffRefusal) == "function" then
                        reasonText = Lines.TradeCutoffRefusal(traderID)
                    else
                        reasonText = "We're done trading until you make things right."
                    end
                elseif reasonCode == "access_denied" or reasonCode == "merchant_not_present" then
                    reasonText = "Step a little closer if you want to look through my packs."
                else
                    reasonText = "Can't open trade right now (" .. (reasonCode ~= "" and reasonCode or "unavailable"):gsub("_", " ") .. ")."
                end
                if type(host.session.queueMessage) == "function" then
                    host.session:queueMessage("npc", { text = reasonText, fallback = reasonText })
                elseif type(host.session.append) == "function" then
                    host.session:append("npc", reasonText)
                end
            end
            return
        end
        Client.Snapshots[traderID] = args
        if Client.PendingOpen[traderID] then
            local opened = currentPresentations.UpdateSnapshot({
                traderID = traderID,
                snapshot = args,
                pending = Client.PendingOpen[traderID],
                client = Client,
            })
            if not opened then
                opened = Client.OpenSnapshot(traderID, args)
            end
            if not opened then
                log("WARN", "trade_open_failed trader=" .. traderID
                    .. " reason=" .. tostring(args.reason))
            end
            Client.PendingOpen[traderID] = nil
        else
            currentPresentations.UpdateSnapshot({
                traderID = traderID,
                snapshot = args,
                client = Client,
            })
        end
    elseif command == "TradeResult" then
        if args.snapshot then Client.Snapshots[traderID] = args.snapshot end
        log("INFO", "trade_result trader=" .. traderID
            .. " accepted=" .. tostring(args.accepted)
            .. " reason=" .. tostring(args.reason))
        currentPresentations.HandleResult({
            traderID = traderID,
            result = args,
            snapshot = args.snapshot,
            client = Client,
        })
    elseif command == "RendezvousQuoteResult" then
        Client.HandleRendezvousQuoteResult(args)
    elseif command == "RouteToPlayerResult" then
        Client.HandleRouteToPlayerResult(args)
    elseif command == "HaggleDealResult" then
        Client.HandleHaggleDealResult(args)
    elseif command == "RendezvousBidResult" then
        Client.HandleRendezvousBidResult(args)
    elseif command == "RendezvousOutbidAlert" then
        Client.HandleRendezvousOutbidAlert(args)
    elseif command == "RendezvousFeeResult" then
        Client.HandleRendezvousFeeResult(args)
    elseif command == "StockSummaryResult" then
        Client.HandleStockSummaryResult(args)
    elseif command == "ReserveItemsResult" then
        Client.HandleReserveItemsResult(args)
    elseif command == "SourcingRequestResult" then
        Client.HandleSourcingRequestResult(args)
    elseif command == "TraderAdvertBark" then
        Client.HandleTraderAdvertBark(args)
    end
end

local function onTransportServerCommand(command, args)
    onServerCommand(DTCommon.MOD_ID, command, args)
end

local transport = (PsychopatzCore and PsychopatzCore.Transport)
    or require "PsychopatzCore/Runtime/PC_Transport"
if transport and type(transport.RegisterClientModule) == "function" then
    transport.RegisterClientModule(DTCommon.MOD_ID or "DTCommon", "dtcommon.client", onTransportServerCommand)
end

-- Register ONE unified Core ActorInteraction client opener for ALL DynamicTrading
-- traders (DTAbstract + DTLive, live + abstract, READY + AWAY) so radio hails
-- open the exact same Core device-anchored inline UI with zero provider branching.
local CoreInteraction = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorInteraction")
if type(CoreInteraction) == "table"
    and type(CoreInteraction.RegisterClientOpener) == "function"
then
    CoreInteraction.RegisterClientOpener("dtcommon:trader", {
        ownerMod = "DynamicTrading",
        priority = 100,
        matches = function(outcome)
            return type(outcome) == "table"
                and (outcome.domain == "dtcommon:trader" or outcome.policyID == "dtcommon:trader")
        end,
        open = function(outcome)
            local Conv = (DTCommon and DTCommon.TraderConversation)
                or PC_Util.optionalRequire("DTCommon/DTCommon_TraderConversation")
            if not Conv or type(Conv.Open) ~= "function" then
                return false, "trader_conversation_unavailable"
            end
            local pd = type(outcome.policyData) == "table" and outcome.policyData or {}
            local traderID = tostring(pd.traderID or outcome.targetID or "")
            local actorID = tostring(pd.actorID or outcome.actorID or "")
            if traderID == "" or actorID == "" then
                return false, "trader_actor_required"
            end
            local opts = type(outcome.options) == "table" and outcome.options or {}
            return Conv.Open(traderID, actorID, {
                mode = outcome.medium == "radio" and "radio" or (opts.mode or "nearby"),
                provider = pd.provider or outcome.provider,
                providerState = pd.providerState or outcome.providerState,
                displayName = outcome.displayName or pd.displayName,
                channelFreqKhz = outcome.channelFreqKhz,
                nearbyLive = opts.nearbyLive == true,
                nearbyDistance = opts.nearbyDistance,
                physicalNearby = opts.physicalNearby == true,
            })
        end,
    })
end

require "DTCommon/DTCommon_IncomingCalls"

-- Register merchant-flavored danger heads-up lines on Core's shared DangerGuard
-- so DTAbstract and DTLive traders warn in-character during approaching threats.
local CoreDangerGuard = PC_Util.optionalRequire("PsychopatzCore/UI/Conversation/PC_ConversationDangerGuard")
if type(CoreDangerGuard) == "table"
    and type(CoreDangerGuard.RegisterWarningLineProvider) == "function"
then
    local TRADER_WARN_LINES = {
        "Watch out - zed heading straight for us from %s! Pack it up!",
        "Heads up! Dead one closing from %s - grab your gear!",
        "Cut the deal short - company coming in from %s!",
    }
    local warnSeq = 0
    CoreDangerGuard.RegisterWarningLineProvider("dynamictrading:trader_danger", function(info, ctx)
        if type(ctx) ~= "table" or ctx.isTradeWindow ~= true then return nil end
        if type(info) == "table" and info.panic == true then
            return "Watch out - right on top of us! Pack it up!"
        end
        warnSeq = warnSeq + 1
        local bearing = tostring((type(info) == "table" and info.threatBearing) or "nearby")
        local tmpl = TRADER_WARN_LINES[((warnSeq - 1) % #TRADER_WARN_LINES) + 1]
        return string.format(tmpl, bearing)
    end, 70)
end

return Client
