-- DTAbstract remote conversation bridge.
--
-- DTAbstract does not depend on ProjectHoomans.
-- It requests server authorization, then opens the Core-owned conversation UI
-- for the canonical Core actor. ProjectHoomans and DTHoomans are incompatible
-- with DTAbstract by activation policy.

DTAbstract = DTAbstract or {}
DTAbstract.CoreConversation =
    DTAbstract.CoreConversation or {}

local Bridge = DTAbstract.CoreConversation

local function log(level, message)
    print("[DT][" .. tostring(level) .. "] " .. tostring(message))
end
local CoreConversation = DTCommon
    and DTCommon.TraderConversation
    or require "DTCommon/DTCommon_TraderConversation"

Bridge.Pending = Bridge.Pending or {}

local function currentPlayer()
    return getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
end

local function send(command, args)
    local player = currentPlayer()
    if not player or type(sendClientCommand) ~= "function" then
        return false, "send_command_unavailable"
    end
    sendClientCommand(
        player,
        "DTAbstract",
        command,
        args or {}
    )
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

    return CoreConversation.Open(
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
        }
    )
end

local function onRouteToPlayerResult(args)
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
        log("INFO", "route_to_player_result trader=" .. traderID
            .. " accepted=true dist=" .. tostring(dist)
            .. " eta=" .. tostring(eta))
    else
        local reason = tostring(args.reason or "route_failed")
        text = "Can't head your way right now (" .. reason:gsub("_", " ") .. ")."
        log("WARN", "route_to_player_result trader=" .. traderID
            .. " accepted=false reason=" .. reason)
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
    if command == "RouteToPlayerResult" then
        onRouteToPlayerResult(args)
        return
    end
    if command ~= "ConversationAccessResult" then
        return
    end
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
        local manager = DTCommon and DTCommon.TraderManager
        if not manager then
            local loaded, value = pcall(
                require,
                "DTCommon/DTCommon_TraderManager"
            )
            if loaded then manager = value end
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

if Events and Events.OnServerCommand
    and type(Events.OnServerCommand.Add) == "function"
    and not Bridge._serverHook
then
    Bridge._serverHook = true
    Events.OnServerCommand.Add(onServerCommand)
end

return Bridge
