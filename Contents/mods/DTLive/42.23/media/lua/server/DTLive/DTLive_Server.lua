if DTLive and DTLive.Enabled == false then return end
DTLive = DTLive or {}
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"

local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"

-- DTCommon calls this server-side hook for physical trade access. The
-- merchant role, live body and distance all come from Project Hoomans; the
-- client-side Core contact list is never an authorization source.
function DTLive.ValidateTraderAccess(player, record, mode, requestedNPCID)
    local ca = type(record) == "table" and type(record.ca) == "table" and record.ca or nil
    local npcID = requestedNPCID
        or (record and (record.p or record.l))
        or (ca and ca.actorID)
        or nil
    local registry = PH and PH.Registry or nil
    local factions = PH and PH.Factions or nil
    local accessMode = tostring(mode or "")
    local body, affiliation, px, py, nx, ny, ok, dead
    if not player or not record or not npcID then
        return false, "merchant_not_present"
    end
    local npcRecord = registry and type(registry.Get) == "function"
        and registry.Get(npcID) or nil
    if type(npcRecord) == "table" then
        if npcRecord.alive == false then
            return false, "merchant_unavailable"
        end
        if npcRecord.recruited == true or npcRecord.colonyOwned == true then
            return false, "merchant_is_colonist"
        end
        local verifier = PH and PH.Identity and PH.Identity.Verifier or nil
        if verifier and type(verifier.IsColonyOwnedNPC) == "function"
            and verifier.IsColonyOwnedNPC(npcRecord) == true
        then
            return false, "merchant_is_colonist"
        end
    end

    if accessMode == "radio" then
        local st = tostring(record.s or DTCommon.STATUS_READY)
        if st == tostring(DTCommon.STATUS_RETIRED or "RETIRED")
            or (ca and (tostring(ca.lifecycleState or "") == "retired"
                or tostring(ca.availabilityReason or "") == "actor_retired"))
        then
            return false, "actor_retired"
        end
        local target = tostring(npcID)
        local matchesTrader = target == tostring(record.p or "")
            or target == tostring(record.l or "")
            or target == tostring(ca and ca.actorID or "")
        if not matchesTrader and type(record.m) == "table" then
            for i = 1, #record.m do
                if tostring(record.m[i]) == target then
                    matchesTrader = true
                    break
                end
            end
        end
        if not matchesTrader then
            return false, "conversation_actor_invalid"
        end
        return true
    end

    if not registry or type(registry.GetLiveZombie) ~= "function" then
        return false, "merchant_not_present"
    end
    ok, body = pcall(registry.GetLiveZombie, npcID)
    if not ok then body = nil end
    if not body then return false, "merchant_not_present" end
    if type(body.isDead) == "function" then
        ok, dead = pcall(body.isDead, body)
        if not ok or dead == true then
            return false, "merchant_unavailable"
        end
    end
    if not factions or type(factions.GetNPCAffiliation) ~= "function" then
        return false, "merchant_role_unavailable"
    end
    ok, affiliation = pcall(factions.GetNPCAffiliation, npcID)
    if not ok then affiliation = nil end
    local conversationMode = accessMode == "physical"
        or accessMode == "in_person"
        or accessMode == "nearby"
        or accessMode == "radio"
        or accessMode == "map"
    if type(affiliation) ~= "table"
        or (not conversationMode
            and tostring(affiliation.role or "") ~= "trader")
    then
        return false, "merchant_role_invalid"
    end
    if record.g and affiliation.factionID
        and tostring(record.g) ~= tostring(affiliation.factionID)
    then
        return false, "merchant_faction_mismatch"
    end
    if player.getX then
        ok, px = pcall(player.getX, player)
        px = ok and tonumber(px) or nil
    end
    if player.getY then
        ok, py = pcall(player.getY, player)
        py = ok and tonumber(py) or nil
    end
    if body.getX then
        ok, nx = pcall(body.getX, body)
        nx = ok and tonumber(nx) or nil
    end
    if body.getY then
        ok, ny = pcall(body.getY, body)
        ny = ok and tonumber(ny) or nil
    end
    if not px or not py or not nx or not ny then
        return false, "merchant_position_unavailable"
    end
    if (px - nx) * (px - nx) + (py - ny) * (py - ny) > 36 then
        return false, "access_denied"
    end
    return true
end

local Service = DTCommon and DTCommon.TraderService
local Transport = (PsychopatzCore and PsychopatzCore.Transport)
    or require "PsychopatzCore/Runtime/PC_Transport"

local function log(level, message)
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function send(player, command, payload)
    payload = payload or {}
    local transport = (PsychopatzCore and PsychopatzCore.Transport) or Transport
    if not transport or type(transport.SendToClient) ~= "function" then
        return false
    end
    local ok = transport.SendToClient(player, DTLive.MOD_ID, command, payload, {
        immediate = not transport.HasTickLoop(),
    })
    return ok == true
end

local function number(value, fallback)
    value = tonumber(value)
    return value or fallback or 0
end

local function safeID(value, limit)
    value = tostring(value or "")
    limit = tonumber(limit) or 128
    if value == "" or #value > limit or string.find(value, "%c") then
        return nil
    end
    return value
end

local function worldAge()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gameTime:getWorldAgeHours()) or 0)
    end
    return 0
end

local function playerKey(player)
    if player and type(player.getUsername) == "function" then
        return tostring(player:getUsername())
    end
    if player and type(player.getOnlineID) == "function" then
        return tostring(player:getOnlineID())
    end
    return tostring(player)
end

local function canUseDebug(player)
    local router = PH and PH.ServerCommandRouter
    return router and type(router.CanUseDebug) == "function"
        and router.CanUseDebug(player) == true
end

local function traderActorFor(record, requestedID)
    local requested = tostring(requestedID or "")
    local ca = record and record.ca or nil
    local leader = ca and ca.actorID or record and (record.p or record.l)
    if requested == "" then return leader end
    if tostring(leader or "") == requested
        or tostring(record and record.p or "") == requested
        or tostring(record and record.l or "") == requested
    then
        return requested
    end
    local members = record and type(record.m) == "table"
        and record.m or {}
    for _, memberID in ipairs(members) do
        if tostring(memberID) == requested then return requested end
    end
    return nil
end

local Internal = DTLive.Internal or {}
DTLive.Internal = Internal
Internal.log = log
Internal.send = send
Internal.number = number
Internal.safeID = safeID
Internal.worldAge = worldAge
Internal.playerKey = playerKey
Internal.canUseDebug = canUseDebug
Internal.getService = function() return (DTCommon and DTCommon.TraderService) or Service end

require "DTLive/DTLive_Server_Referral"
require "DTLive/DTLive_Server_Debug"

local function handleConversationAccess(player, args)
    args = type(args) == "table" and args or {}
    local svc = Internal.getService()
    local requestID = safeID(args.requestID, 160)
    local traderID = safeID(args.traderID)
    local mode = tostring(args.mode or "physical")
    local record = traderID and svc
        and svc.GetRecord and svc.GetRecord(traderID) or nil
    local requestedID = args.actorID or args.npcID
    local actorID = traderActorFor(record, requestedID)
    local accepted = false
    local reason

    if not requestID or not traderID or not record then
        reason = "invalid_conversation_request"
    elseif requestedID and not actorID then
        reason = "conversation_actor_invalid"
    elseif mode == "debug" then
        accepted = canUseDebug(player)
        reason = accepted and "debug_conversation_authorized"
            or "debug_denied"
    elseif mode == "physical" or mode == "radio"
        or mode == "nearby" or mode == "map"
    then
        accepted, reason = DTLive.ValidateTraderAccess(
            player,
            record,
            mode,
            args.actorID or args.npcID
        )
        if accepted ~= true then accepted = false end
    else
        reason = "conversation_mode_invalid"
    end

    if accepted == true and (mode == "physical" or mode == "nearby" or mode == "in_person") then
        local tw = DTCommon and DTCommon.TraderWorld or nil
        if tw and type(tw.InterceptRendezvous) == "function" then
            pcall(tw.InterceptRendezvous, traderID, player)
        end
    end

    send(player, "ConversationAccessResult", {
        accepted = accepted == true,
        requestID = requestID,
        traderID = traderID,
        actorID = actorID,
        npcID = record and (record.p or record.l) or nil,
        mode = mode,
        reason = accepted and "conversation_authorized" or reason,
    })
    return true
end

local function onClientCommand(module, command, player, args)
    if module ~= DTLive.MOD_ID then return end
    args = type(args) == "table" and args or {}
    if command == DTLive.SPAWN_COMMAND then
        Internal.handleSpawn(player, args)
        return
    end
    if command == "ConversationAccessRequest" then
        handleConversationAccess(player, args)
        return
    end
    if command == "TraderReferralRequest" then
        Internal.handleTraderReferral(player, args)
        return
    end
    Internal.handleDebugCommand(player, command, args)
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
    onClientCommand(DTLive.MOD_ID, command, player, args)
end

if allowsServerCode() then
    local transport = (PsychopatzCore and PsychopatzCore.Transport)
        or require "PsychopatzCore/Runtime/PC_Transport"
    if transport and type(transport.RegisterServerModule) == "function" then
        transport.RegisterServerModule(DTLive.MOD_ID or "DTLive", "dtlive.server", onTransportClientCommand)
    end
end

return DTLive
