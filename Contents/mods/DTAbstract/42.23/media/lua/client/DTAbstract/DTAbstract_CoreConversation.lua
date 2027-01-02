local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
if DTAbstract and DTAbstract.Enabled == false then return end
-- DTAbstract remote conversation bridge.
--
-- DTAbstract does not depend on ProjectHoomans.
-- It requests server authorization, then opens the Core-owned conversation UI
-- for the canonical Core actor. ProjectHoomans and DTLive are incompatible
-- with DTAbstract by activation policy.

DTAbstract = DTAbstract or {}
DTAbstract.CoreConversation =
    DTAbstract.CoreConversation or {}

local Bridge = DTAbstract.CoreConversation

local function log(level, message)
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end
local CoreConversation = DTCommon
    and DTCommon.TraderConversation
    or require "DTCommon/DTCommon_TraderConversation"

Bridge.Pending = Bridge.Pending or {}
Bridge.ActiveNearby = Bridge.ActiveNearby or nil
Bridge.HOLD_HEARTBEAT_SECONDS = 10

local function nowSeconds(override)
    override = tonumber(override)
    if override ~= nil then return override end
    if type(getTimeInMillis) == "function" then
        local ok, value = pcall(getTimeInMillis)
        if ok and tonumber(value) ~= nil then return tonumber(value) / 1000 end
    end
    return 0
end

local function tr(key, fallback)
    if DTCommon and type(DTCommon.T) == "function" then
        return DTCommon.T(key, fallback)
    end
    return fallback
end

local function syncExitRadius(args)
    local serverRadius = type(args) == "table" and tonumber(args.exitRadius) or nil
    if serverRadius and serverRadius > 0 then
        local discovery = DTAbstract and DTAbstract.NearbyDiscovery or nil
        if discovery then
            discovery.EXIT_RADIUS = serverRadius
        end
    end
end

local function currentPlayer()
    return getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
end

local function send(command, args)
    local player = currentPlayer()
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if not player or not transport or not transport.CanSendToAuthority("DTAbstract", command) then
        return false, "send_command_unavailable"
    end
    transport.SendToAuthority("DTAbstract", command, args or {}, player)
    return true
end

local function traderRecord(traderID)
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.GetRecord) ~= "function" then
        return nil
    end
    return service.GetRecord(tostring(traderID or ""))
end

local function actorIDFor(traderID, hintedActorID)
    if hintedActorID ~= nil and tostring(hintedActorID) ~= "" then
        return tostring(hintedActorID)
    end
    local record = traderRecord(traderID)
    local ca = record and record.ca or nil
    return ca and ca.actorID
        and tostring(ca.actorID) or nil
end

function Bridge.Request(
    traderID,
    mode,
    options
)
    traderID = tostring(traderID or "")
    mode = tostring(mode or "radio")
    options = type(options) == "table"
        and options or {}
    if traderID == "" and options.actorID and tostring(options.actorID) ~= "" then
        traderID = "actor:" .. tostring(options.actorID)
    end
    if traderID == "" then
        return false, "trader_required"
    end
    if mode ~= "radio" and mode ~= "debug"
        and mode ~= "nearby" and mode ~= "map"
    then
        return false, "conversation_mode_invalid"
    end

    Bridge.Pending[traderID] = {
        traderID = traderID,
        actorID = actorIDFor(
            traderID,
            options.actorID
        ),
        displayName = options.displayName,
        mode = mode,
        channelFreqKhz = options.channelFreqKhz,
        sceneMode = options.sceneMode,
        fullView = options.fullView,
        backgroundID = options.backgroundID,
    }
    local sent, reason = send(
        "ConversationAccessRequest",
        {
            traderID = traderID,
            mode = mode,
            actorID = options.actorID or options.npcID,
            npcID = options.npcID or options.actorID,
        }
    )
    if not sent then
        Bridge.Pending[traderID] = nil
        return false, reason
    end
    log(
        "INFO",
        "abstract_talk_requested trader=" .. traderID
            .. " actor=" .. tostring(options.actorID or options.npcID or "")
            .. " mode=" .. mode
    )
    return true, "access_requested"
end

function Bridge.HandleAccessResult(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    if traderID == "" then
        return false, "trader_required"
    end
    local pending = Bridge.Pending[traderID]
    Bridge.Pending[traderID] = nil
    if not pending and args.actorID and tostring(args.actorID) ~= "" then
        local actorKey = "actor:" .. tostring(args.actorID)
        pending = Bridge.Pending[actorKey]
        Bridge.Pending[actorKey] = nil
    end

    log(
        "INFO",
        "abstract_talk_access trader=" .. traderID
            .. " actor=" .. tostring(args.actorID
                or pending and pending.actorID or "")
            .. " accepted=" .. tostring(args.accepted == true)
            .. " reason=" .. tostring(args.reason or "")
    )

    if args.accepted ~= true then
        return false, args.reason
            or "conversation_access_denied"
    end

    local actorID = actorIDFor(
        traderID,
        args.actorID
            or pending and pending.actorID
    )
    if not actorID then
        return false, "core_actor_required"
    end

    local effectiveMode = tostring(args.mode or pending and pending.mode or "")
    local view, openReason = CoreConversation.Open(
        traderID,
        actorID,
        {
            displayName = pending
                and pending.displayName or nil,
            mode = args.mode
                or pending and pending.mode,
            channelFreqKhz = pending
                and pending.channelFreqKhz or nil,
            sceneMode = pending
                and pending.sceneMode or nil,
            fullView = pending
                and pending.fullView or nil,
            backgroundID = pending
                and pending.backgroundID or nil,
            onClosed = effectiveMode == "nearby" and function(closeReason)
                if Bridge.ActiveNearby and Bridge.ActiveNearby.traderID == traderID then
                    Bridge.ReleaseNearbySession(closeReason or "user_closed")
                end
            end or nil,
        }
    )
    if effectiveMode == "nearby" then
        if view then
            Bridge.ActiveNearby = {
                traderID = traderID,
                actorID = actorID,
                lastHeartbeatAt = nowSeconds(),
            }
        elseif openReason ~= "core_actor_projection_pending" then
            send("ConversationHoldRelease", { traderID = traderID })
        end
    end
    return view, openReason
end

function Bridge.IsNearbyUIOpen(traderID, actorID)
    traderID = tostring(traderID or "")
    actorID = tostring(actorID or "")
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = convo and convo.instance or nil
    if view then
        local spec = view.spec or {}
        local ctx = spec.context or {}
        if (traderID ~= "" and tostring(ctx.traderID or "") == traderID)
            or (actorID ~= "" and (tostring(spec.npcID or "") == actorID
                or tostring(spec.sourceActorID or "") == actorID))
        then
            return true
        end
    end
    local trade = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow or nil
    local tw = trade and trade.instance or nil
    if tw and tw.transferEndpoint and traderID ~= ""
        and tostring(tw.transferEndpoint.id or "") == traderID
    then
        return true
    end
    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    local cwi = cw and cw.instance or nil
    if cwi and actorID ~= "" and tostring(cwi.actorID or "") == actorID then
        return true
    end
    return false
end

function Bridge.ReleaseNearbySession(reason)
    local active = Bridge.ActiveNearby
    if not active then return false end
    Bridge.ActiveNearby = nil
    send("ConversationHoldRelease", {
        traderID = active.traderID,
        reason = tostring(reason or "ui_closed"),
    })
    return true
end

function Bridge.TickNearbySession(now)
    local active = Bridge.ActiveNearby
    if not active then return false end
    if not Bridge.IsNearbyUIOpen(active.traderID, active.actorID) then
        Bridge.ReleaseNearbySession("ui_closed")
        return false
    end
    now = nowSeconds(now)
    if now <= 0 or (now - (tonumber(active.lastHeartbeatAt) or 0)) >= Bridge.HOLD_HEARTBEAT_SECONDS then
        active.lastHeartbeatAt = now
        send("ConversationHoldHeartbeat", { traderID = active.traderID })
    end
    return true
end

function Bridge.CloseNearbyUI(traderID, reason)
    traderID = tostring(traderID or "")
    local active = Bridge.ActiveNearby
    local actorID = (active and active.traderID == traderID and active.actorID)
        or actorIDFor(traderID, nil)
        or ""

    local closedAnyUI = false
    local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = convo and convo.instance or nil
    if view then
        local spec = view.spec or {}
        local ctx = spec.context or {}
        if (traderID ~= "" and tostring(ctx.traderID or "") == traderID)
            or (actorID ~= "" and (tostring(spec.npcID or "") == actorID
                or tostring(spec.sourceActorID or "") == actorID))
        then
            if type(convo.Close) == "function" then
                pcall(convo.Close)
                closedAnyUI = true
            end
        end
    end

    local trade = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow or nil
    local tw = trade and trade.instance or nil
    if tw and tw.transferEndpoint and traderID ~= ""
        and tostring(tw.transferEndpoint.id or "") == traderID
    then
        if type(trade.Close) == "function" then
            pcall(trade.Close)
            closedAnyUI = true
        end
    end

    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    local cwi = cw and cw.instance or nil
    if cwi and actorID ~= "" and tostring(cwi.actorID or "") == actorID then
        if type(cw.Reset) == "function" then
            pcall(cw.Reset)
            closedAnyUI = true
        end
    end

    if traderID ~= "" then
        local notif = DTCommon and DTCommon.TraderNotification or nil
        if notif and type(notif.Dismiss) == "function" then
            pcall(notif.Dismiss, "dt_nearby:" .. traderID, { permanent = true })
        end
    end

    if active and (traderID == "" or active.traderID == traderID) then
        Bridge.ReleaseNearbySession(reason or "out_of_range")
    end

    local outOfRangeMsg = tr("UI_DTAbstract_OutOfRange", "Trader is out of range.")
    local manager = DTCommon and DTCommon.TraderManager or nil
    if manager and type(manager.SetNotice) == "function" then
        if reason == "out_of_range" or reason == "access_denied" then
            manager.SetNotice(outOfRangeMsg)
        end
    end
    if (closedAnyUI or reason == "access_denied")
        and (reason == "out_of_range" or reason == "access_denied")
    then
        local toast = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
        if toast and type(toast.Show) == "function" then
            pcall(toast.Show, {
                id = "dt_nearby_closed:" .. (traderID ~= "" and traderID or "trader"),
                actorID = actorID ~= "" and actorID or nil,
                name = tr("UI_DTAbstract_OutOfRangeTitle", "Out of Range"),
                message = outOfRangeMsg,
                persistent = false,
                durationMs = 3500,
            })
        end
    end
    return true
end

local function onRouteToPlayerResult(args)
    local commonClient = DTCommon and DTCommon.Client or nil
    if commonClient and type(commonClient.HandleRouteToPlayerResult) == "function" then
        return commonClient.HandleRouteToPlayerResult(args)
    end
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local accepted = args.accepted == true
    local text
    if accepted then
        local dist = tonumber(args.distance) or 0
        local eta = tonumber(args.etaHours) or 0
        text = string.format(
            "Copy - heading your way (~%dm, ETA ~%.1fh).",
            math.floor(dist + 0.5), eta
        )
    else
        local reason = tostring(args.reason or "route_failed")
        text = "Can't head your way right now (" .. reason:gsub("_", " ") .. ")."
    end
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    local host = conv and type(conv.GetActiveHost) == "function"
        and conv.GetActiveHost() or nil
    if not host then
        local inline = conv and conv.Inline and conv.Inline.active or nil
        host = (inline and inline.host) or (conv and conv.instance) or nil
    end
    if host and host.session then
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text })
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text)
        end
        if type(host.markDirty) == "function" then
            host:markDirty()
        end
    end
end

local function onServerCommand(module, command, args)
    if module ~= "DTAbstract" then return end
    if command == "RendezvousQuoteResult" then
        local commonClient = DTCommon and DTCommon.Client or nil
        if commonClient and type(commonClient.HandleRendezvousQuoteResult) == "function" then
            commonClient.HandleRendezvousQuoteResult(args)
        end
        return
    end
    if command == "RouteToPlayerResult" then
        onRouteToPlayerResult(args)
        return
    end
    if command == "ConversationHoldHeartbeatResult" then
        syncExitRadius(args)
        if type(args) == "table" and args.accepted ~= true then
            Bridge.CloseNearbyUI(args.traderID, args.reason or "access_denied")
        end
        return
    end
    if command ~= "ConversationAccessResult" then
        return
    end
    syncExitRadius(args)
    local view, reason = Bridge.HandleAccessResult(args)
    Bridge.LastResult = {
        accepted = view ~= nil,
        traderID = args and args.traderID or nil,
        actorID = args and args.actorID or nil,
        mode = args and args.mode or nil,
        reason = view and "conversation_opened"
            or reason,
        pending = reason == "core_actor_projection_pending",
        view = view,
    }
    if not view
        and reason ~= "core_actor_projection_pending"
    then
        if tostring(Bridge.LastResult.mode or "") == "nearby"
            and (reason == "access_denied"
                or reason == "merchant_position_unavailable"
                or reason == "trader_not_found")
        then
            Bridge.CloseNearbyUI(Bridge.LastResult.traderID, reason)
            return
        end
        local manager = DTCommon and DTCommon.TraderManager
        if not manager then
            manager = PC_Util.optionalRequire("DTCommon/DTCommon_TraderManager")
        end
        if manager and type(manager.SetNotice) == "function" then
            manager.SetNotice(
                "Talk unavailable: "
                    .. tostring(Bridge.LastResult.reason)
            )
        end
    end
    local debugHub = DTAbstract and DTAbstract.DebugHub or nil
    if tostring(Bridge.LastResult.mode or "") == "debug"
        and debugHub
        and type(debugHub.OnConversationResult) == "function"
    then
        debugHub.OnConversationResult(Bridge.LastResult)
    end
end

local function onTransportServerCommand(command, args)
    onServerCommand("DTAbstract", command, args)
end

local transport = (PsychopatzCore and PsychopatzCore.Transport)
    or require "PsychopatzCore/Runtime/PC_Transport"
if transport and type(transport.RegisterClientModule) == "function" then
    Bridge._serverHook = true
    transport.RegisterClientModule("DTAbstract", "dtabstract.core_conversation", onTransportServerCommand)
end

return Bridge
