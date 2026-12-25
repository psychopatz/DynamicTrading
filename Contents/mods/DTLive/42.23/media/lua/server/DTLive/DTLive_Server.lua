DTLive = DTLive or {}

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
    local registry = PNC and PNC.Registry or nil
    local factions = PNC and PNC.Factions or nil
    local accessMode = tostring(mode or "")
    local body
    local affiliation
    local px
    local py
    local nx
    local ny
    local ok
    local dead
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
        local verifier = PNC and PNC.Identity and PNC.Identity.Verifier or nil
        if verifier and type(verifier.IsColonyOwnedNPC) == "function"
            and verifier.IsColonyOwnedNPC(npcRecord) == true
        then
            return false, "merchant_is_colonist"
        end
    end

    -- Remote Radio OS hailing works identically for abstract DTLive caravans
    -- (260-520 tiles away), materialized caravans, and AWAY/en-route caravans
    -- (only permanently RETIRED / dead actors are blocked).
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
    local accessMode = tostring(mode or "")
    local conversationMode = accessMode == "physical"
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
local MAX_DEBUG_ROW_DIAGNOSTICS = 32
local MAX_REFERRAL_REQUESTS = 64
local ReferralRequests = {}

local function log(level, message)
    print("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local Transport = (PsychopatzCore and PsychopatzCore.Transport)
    or require "PsychopatzCore/Runtime/PC_Transport"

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

local function claimReferral(player, requestID)
    local key = playerKey(player) .. ":" .. tostring(requestID)
    if ReferralRequests[key] then return false end
    local count = 0
    local existing
    for existing, _ in pairs(ReferralRequests) do count = count + 1 end
    if count >= MAX_REFERRAL_REQUESTS then ReferralRequests = {} end
    ReferralRequests[key] = true
    return true
end

local function findCaravanForMember(memberNPCID, requestedTraderID)
    local selectedTraderID
    local selectedRecord
    local selectedLeaderID
    local otherTraderID
    if not Service or type(Service.ForEach) ~= "function" then
        return nil, nil, nil, "trader_service_unavailable"
    end
    Service.ForEach(function(traderID, record)
        if selectedRecord or type(record) ~= "table" then return end
        local members = type(record.m) == "table" and record.m or {}
        local isMember = tostring(record.p or record.l or "")
            == tostring(memberNPCID)
        local index
        if not isMember then
            for index = 1, #members do
                if tostring(members[index]) == tostring(memberNPCID) then
                    isMember = true
                    break
                end
            end
        end
        if isMember then
            if not requestedTraderID
                or tostring(traderID) == tostring(requestedTraderID)
            then
                selectedTraderID = tostring(traderID)
                selectedRecord = record
                selectedLeaderID = tostring(record.p or record.l or "")
            else
                otherTraderID = tostring(traderID)
            end
        end
    end)
    if selectedRecord then
        return selectedTraderID, selectedRecord, selectedLeaderID
    end
    if otherTraderID then return nil, nil, nil, "trader_mismatch" end
    return nil, nil, nil, "caravan_member_not_found"
end

-- One canonical name resolver for the whole bridge:
-- DTLive.Caravan.ResolveNPCName reads the Project Hoomans record. The inline
-- chain below only runs when the caravan service did not load.
local function npcDisplayName(npcID)
    local caravan = DTLive and DTLive.Caravan or nil
    local name
    if caravan and type(caravan.ResolveNPCName) == "function" then
        name = caravan.ResolveNPCName(npcID)
    else
        local record = PNC and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(npcID) or nil
        local identity = PNC and PNC.Identity or nil
        local summary = identity
            and type(identity.GetCharacterSummary) == "function"
            and identity.GetCharacterSummary(record) or nil
        name = summary and summary.displayName
            or record and record.identity and record.identity.displayName
            or record and (record.displayName or record.name)
    end
    name = tostring(name or "")
    return name ~= "" and name or tostring(npcID or "the caravan trader")
end

local function discoverMerchantKnowledge(
    player, guardNPCID, merchantNPCID, requestID, choiceID,
    conversationToken
)
    local api = PNC and PNC.NPCKnowledgeAPI or nil
    if not api or type(api.DiscloseRelatedForPlayer) ~= "function" then
        return false, "related_knowledge_api_unavailable"
    end
    local result, reason = api.DiscloseRelatedForPlayer(
        player,
        guardNPCID,
        merchantNPCID,
        {
            topicID = "identity_name",
            requestID = requestID,
            conversationRequestID = requestID,
            requiredChoiceID = choiceID,
            conversationToken = conversationToken,
            origin = "conversation",
            worldAgeHours = worldAge(),
        }
    )
    if not result then return false, reason or "knowledge_discovery_failed" end
    if result.snapshot and PNC.Network
        and type(PNC.Network.SendNPCKnowledge) == "function"
    then
        PNC.Network.SendNPCKnowledge(
            player,
            result.snapshot,
            "dynamic_trading:caravan_referral"
        )
    end
    local learned = #(result.revealed or {}) > 0
    return learned, learned and "learned" or "already_known"
end

local function canUseDebug(player)
    local router = PNC and PNC.ServerCommandRouter
    return router and type(router.CanUseDebug) == "function"
        and router.CanUseDebug(player) == true
end

local function countMembers(faction, record)
    local count = 0
    local _
    if faction and type(faction.memberIDs) == "table" then
        for _, _ in pairs(faction.memberIDs) do count = count + 1 end
    elseif record and type(record.m) == "table" then
        count = #record.m
    end
    return count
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

local function leaderState(npcID)
    local record
    local body
    local x
    local y
    local z
    if not npcID or not PNC or not PNC.Registry then return {} end
    record = type(PNC.Registry.Get) == "function"
        and PNC.Registry.Get(npcID) or nil
    if not record then return {} end
    body = type(PNC.Registry.GetLiveZombie) == "function"
        and PNC.Registry.GetLiveZombie(npcID) or nil
    x = body and body.getX and body:getX() or record.x
    y = body and body.getY and body:getY() or record.y
    z = body and body.getZ and body:getZ() or record.z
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
    local output = {}
    local diagnosticCount = 0
    if not Service or type(Service.ForEach) ~= "function" then
        return output
    end
    Service.ForEach(function(traderID, record)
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
            log("INFO", "debug_trader_moddata trader=" .. tostring(traderID)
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
        log("INFO", "debug_trader_moddata_truncated rows="
            .. tostring(diagnosticCount)
            .. " limit=" .. tostring(MAX_DEBUG_ROW_DIAGNOSTICS))
    end
    sortList(output, compareDebugTraderRow)
    return output
end

local function handleTraderReferral(player, args)
    local requestID = safeID(args and args.requestID, 160)
    local guardNPCID = safeID(args and args.guardNPCID)
    local conversationToken = safeID(args and args.conversationToken, 256)
    local requestedTraderID = safeID(args and args.traderID)
    local choiceID = safeID(args and args.choiceID)
    local traderID
    local record
    local merchantNPCID
    local reason
    local merchantName
    local learned
    local knowledgeReason
    if not requestID or not guardNPCID or not conversationToken
        or choiceID ~= "trader_referral"
    then
        send(player, "TraderReferral", {
            accepted = false,
            guardNPCID = guardNPCID,
            reason = choiceID and "invalid_referral_choice"
                or "invalid_referral_request",
        })
        return true
    end
    if not claimReferral(player, requestID) then return true end
    traderID, record, merchantNPCID, reason = findCaravanForMember(
        guardNPCID, requestedTraderID)
    if not record then
        log("WARN", "conversation_referral_rejected guard=" .. guardNPCID
            .. " request=" .. requestID .. " reason=" .. tostring(reason))
        send(player, "TraderReferral", {
            accepted = false, guardNPCID = guardNPCID, reason = reason,
        })
        return true
    end
    if tostring(merchantNPCID) == tostring(guardNPCID) then
        reason = "merchant_has_no_referral"
        send(player, "TraderReferral", {
            accepted = false, guardNPCID = guardNPCID, reason = reason,
        })
        return true
    end
    learned, knowledgeReason = discoverMerchantKnowledge(
        player,
        guardNPCID,
        merchantNPCID,
        requestID,
        choiceID,
        conversationToken
    )
    if knowledgeReason ~= "learned" and knowledgeReason ~= "already_known" then
        log("WARN", "conversation_referral_rejected guard=" .. guardNPCID
            .. " request=" .. requestID .. " reason="
            .. tostring(knowledgeReason)
            .. " knowledgeReason=" .. tostring(knowledgeReason))
        send(player, "TraderReferral", {
            accepted = false,
            guardNPCID = guardNPCID,
            reason = knowledgeReason,
        })
        return true
    end
    merchantName = npcDisplayName(merchantNPCID)
    log("INFO", "conversation_referral_validated guard=" .. guardNPCID
        .. " trader=" .. tostring(traderID)
        .. " merchant=" .. tostring(merchantNPCID)
        .. " name=" .. merchantName
        .. " knowledge=" .. tostring(learned == true)
        .. " knowledgeReason=" .. tostring(knowledgeReason)
        .. " api=DiscloseRelatedForPlayer")
    send(player, "TraderReferral", {
        accepted = true,
        requestID = requestID,
        guardNPCID = guardNPCID,
        traderID = traderID,
        merchantNPCID = merchantNPCID,
        merchantName = merchantName,
        knowledgeLearned = learned == true,
        knowledgeReason = knowledgeReason,
    })
    return true
end

local function handleConversationAccess(player, args)
    args = type(args) == "table" and args or {}
    local requestID = safeID(args.requestID, 160)
    local traderID = safeID(args.traderID)
    local mode = tostring(args.mode or "physical")
    local record = traderID and Service
        and Service.GetRecord and Service.GetRecord(traderID) or nil
    local ca = record and record.ca or nil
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

local function sendTraderDebugList(player, notice)
    local traders = traderDebugRows()
    local pending = DTLive.Caravan
        and DTLive.Caravan.GetPendingDebug
        and DTLive.Caravan.GetPendingDebug() or {}
    log("INFO", "debug_list_sent traders=" .. tostring(#traders)
        .. " pending=" .. tostring(#pending)
        .. " notice=" .. tostring(notice))
    send(player, "TraderDebugList", {
        traders = traders,
        pending = pending,
        notice = notice,
    })
end

-- Player teleports use the shared PsychopatzCore implementation so multiplayer
-- authority, destination validation, and the debug gate stay identical to
-- every other Psychopatz debug tool. A server cannot move a remote player's
-- client by writing its own copy of the player, which is what the previous
-- local setX/setY/setZ fallback did.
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
    local record
    local npcID
    local handler
    local internal
    local npc
    local teleport
    local x
    local y
    local z
    local ok
    local reason
    if not canUseDebug(player) then return false, "debug_denied" end
    traderID = tostring(traderID or "")
    record = Service and Service.GetRecord(traderID) or nil
    if not record then return false, "trader_not_found" end
    npcID = record.p or record.l
    if not npcID then return false, "trader_leader_missing" end

    handler = PNC and PNC.ServerDebugCommandHandler
    internal = handler and handler.Internal
    if internal and type(internal.TeleportPlayerToRecord) == "function" then
        if internal.TeleportPlayerToRecord(player, npcID) then
            return true
        end
    end

    npc = PNC and PNC.Registry and PNC.Registry.Get
        and PNC.Registry.Get(npcID) or nil
    if not npc then return false, "npc_not_found" end
    x = tonumber(npc.x) or 0
    y = tonumber(npc.y) or 0
    z = tonumber(npc.z) or 0
    teleport = resolveTeleport()
    if not teleport or type(teleport.ToCoordinates) ~= "function" then
        return false, "teleport_unavailable"
    end
    ok, reason = teleport.ToCoordinates(player, x + 1.5, y + 1.5, z)
    if ok then return true end
    return false, reason or "teleport_unavailable"
end

local function spawnTrader(player, args, onComplete, onAccepted)
    local x
    local y
    local z
    if not canUseDebug(player) then
        return nil, "debug_denied"
    end
    if not DTLive.Caravan
        or type(DTLive.Caravan.Spawn) ~= "function"
    then
        return nil, "caravan_service_unavailable"
    end
    x = number(args and args.x, player and player:getX())
    y = number(args and args.y, player and player:getY())
    z = number(args and args.z, player and player:getZ())
    -- The debug request spawns a live caravan at the requested tile and marks it
    -- as a test caravan; the member count still comes from the sandbox option so
    -- debug and the roaming lifecycle cannot diverge.
    return DTLive.Caravan.Spawn(x, y, z, onComplete, onAccepted, {
        debug = true,
        presenceMode = "live",
    })
end

local function sendSpawnResult(player, ok, status, caravan)
    local snapshot
    local traderID = caravan and caravan.traderID or nil
    local npcID = caravan and caravan.leaderNPCID or nil
    if not ok or not traderID or not npcID then
        send(player, "TraderSpawned", {
            accepted = false,
            reason = status or "npc_spawn_failed",
        })
        return
    end
    snapshot = Service and Service.Snapshot
        and Service.Snapshot(traderID, player) or nil
    send(player, "TraderSpawned", {
        accepted = true,
        traderID = traderID,
        npcID = tostring(npcID),
        status = status,
        factionID = caravan.factionID,
        memberNPCIDs = caravan.memberIDs,
        snapshot = snapshot,
    })
    log("INFO", "spawn_completed trader=" .. tostring(traderID)
        .. " merchant=" .. tostring(npcID)
        .. " faction=" .. tostring(caravan.factionID)
        .. " members=" .. tostring(#(caravan.memberIDs or {})))
end

local function handleSpawn(player, args)
    local completed = false
    local function onAccepted(request)
        log("INFO", "spawn_request request=" .. tostring(request.requestID)
            .. " faction=" .. tostring(request.factionID)
            .. " status=" .. tostring(request.status))
        send(player, "TraderSpawnStarted", {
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
            log("WARN", "spawn_failed reason=" .. tostring(status))
        end
        sendSpawnResult(player, ok, status, caravan)
    end
    local request, reason = spawnTrader(
        player, args, onComplete, onAccepted)
    if not request then
        log("WARN", "spawn_rejected reason=" .. tostring(reason))
        send(player, "TraderSpawned", {
            accepted = false,
            reason = reason,
        })
        return
    end
end

local function handleDebugCommand(player, command, args)
    if not canUseDebug(player) then
        send(player, "TraderDebugActionResult", {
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
        log("INFO", "debug_ensure_settlement_traders bound="
            .. tostring(summary and summary.bound)
            .. " alreadyBound=" .. tostring(summary and summary.alreadyBound)
            .. " withoutTrader=" .. tostring(summary and summary.withoutTrader)
            .. " failed=" .. tostring(summary and summary.failed))
        send(player, "TraderDebugActionResult", {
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
        log("INFO", "debug_roaming_tick managed="
            .. tostring(summary and summary.managed)
            .. " spawned=" .. tostring(summary and summary.spawned)
            .. " skipped=" .. tostring(summary and summary.skipped))
        send(player, "TraderDebugActionResult", {
            accepted = summary ~= nil,
            action = "roaming_tick",
            reason = summary and "checked" or "lifecycle_unavailable",
        })
        sendTraderDebugList(player, "refreshed")
        return true
    end
    if command == "DebugTeleportTrader" then
        local ok
        local reason
        ok, reason = teleportToTrader(
            player, args and args.traderID or nil)
        send(player, "TraderDebugActionResult", {
            accepted = ok == true,
            action = "teleport",
            traderID = args and args.traderID or nil,
            reason = ok == true and "teleported" or reason,
        })
        return true
    end
    return false
end

local function onClientCommand(module, command, player, args)
    if module ~= DTLive.MOD_ID then return end
    args = type(args) == "table" and args or {}
    if command == DTLive.SPAWN_COMMAND then
        handleSpawn(player, args)
        return
    end
    if command == "ConversationAccessRequest" then
        handleConversationAccess(player, args)
        return
    end
    if command == "TraderReferralRequest" then
        handleTraderReferral(player, args)
        return
    end
    handleDebugCommand(player, command, args)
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

return DTLive
