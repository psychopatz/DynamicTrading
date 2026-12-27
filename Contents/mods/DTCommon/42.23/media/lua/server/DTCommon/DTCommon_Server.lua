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
    local quote, quoteReason, intel = TraderWorld.QuoteRouteToPosition(traderID, {
        x = px,
        y = py,
        z = pz,
    }, {
        player = player,
    })
    if not quote then
        log("WARN", "quote_rendezvous_refused trader=" .. traderID
            .. " reason=" .. tostring(quoteReason or "summon_refused"))
        local payload = {
            accepted = false,
            traderID = traderID,
            reason = quoteReason or "summon_refused",
        }
        if type(intel) == "table" then
            payload.actorID = intel.actorID
            payload.distance = intel.distance
            payload.coords = intel.coords
            payload.currentLocation = intel.currentLocation
            payload.destinationName = intel.destinationName
            payload.canBid = intel.canBid == true
            payload.isOutbid = intel.isOutbid == true
            payload.startingBid = tonumber(intel.startingBid) or 0
            payload.currentHighestBid = tonumber(intel.currentHighestBid) or 0
            payload.wantedItemSelector = intel.wantedItemSelector
            payload.wantedItemLabel = intel.wantedItemLabel
            payload.intelExpiresAtHours = intel.intelExpiresAtHours
            if intel.canBid == true then
                DTCommon.Server._pendingRendezvousQuotes[quoteCacheKey(player, traderID)] = {
                    startingBid = payload.startingBid,
                    currentAsk = payload.startingBid,
                    isOutbid = payload.isOutbid,
                    currentHighestBid = payload.currentHighestBid,
                    wantedItemSelector = intel.wantedItemSelector,
                    wantedItemLabel = intel.wantedItemLabel,
                    distance = intel.distance,
                    quotedAtMs = nowMs(),
                }
            end
        end
        send(player, "RendezvousQuoteResult", payload)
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

local function loadHaggleService()
    local svc = rawget(DTCommon, "Haggle")
    if svc then return svc end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_HaggleService")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function resolvePlayerHaggleTraits(player)
    local actorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if not actorTraits then
        local okT, loadedT = pcall(require, "PsychopatzCore/Actors/PsychopatzActorTraits")
        if okT and type(loadedT) == "table" then actorTraits = loadedT end
    end
    if actorTraits and type(actorTraits.GetPlayerTraits) == "function" and player then
        local ok, list = pcall(actorTraits.GetPlayerTraits, player)
        if ok and type(list) == "table" then return list end
    end
    return nil
end

local function handleHaggleDealOffer(player, args)
    local traderID = tostring(args.traderID or "")
    local accessMode = tostring(args.mode or "nearby")
    local actorID = args.actorID or args.npcID
    local haggle = loadHaggleService()
    if not haggle or type(haggle.Attempt) ~= "function" then
        send(player, "HaggleDealResult", {
            traderID = traderID, outcome = "locked",
            replyText = "Not haggling right now.", portraitAnimation = "no", branch = "HAGGLE_REJECTED",
        })
        return false
    end
    local okAcc, accReason = Service.ValidateTradeAccess(player, traderID, accessMode, actorID)
    if not okAcc then
        send(player, "HaggleDealResult", {
            traderID = traderID, outcome = "locked", reason = accReason or "access_denied",
            replyText = "Step closer if you want to talk numbers.", portraitAnimation = "no", branch = "HAGGLE_REJECTED",
        })
        return false
    end
    local record = Service.GetRecord(traderID)
    local traits = record and (record.traits or (record.ca and record.ca.traits)) or nil
    local rel = (record and DTCommon.CoreActorPolicy and type(DTCommon.CoreActorPolicy.QuerySocialProjection) == "function")
        and DTCommon.CoreActorPolicy.QuerySocialProjection(record, player) or {}
    local pKey = haggle.PlayerKey(player)
    local playerTraits = resolvePlayerHaggleTraits(player)
    local reqDisc = tonumber(args.requestedDiscount) or 0.10
    local buyTotal = math.max(0, tonumber(args.buyTotal) or 0)
    local sellTotal = math.max(0, tonumber(args.sellTotal) or 0)
    local grossTotal = math.max(tonumber(args.grossTotal) or 0, buyTotal + sellTotal)
    if grossTotal <= 0 then
        local summaryEmpty = haggle.GetStateSummary(traderID, pKey, traits, rel, playerTraits)
        send(player, "HaggleDealResult", {
            traderID = traderID,
            outcome = "empty_counter",
            reasonTag = "empty_counter",
            appliedDiscount = summaryEmpty.activeDiscount,
            counterDiscount = summaryEmpty.counterDiscount,
            patience = summaryEmpty.patience,
            maxPatience = summaryEmpty.maxPatience,
            lockedOut = summaryEmpty.lockedOut,
            demeanorLabel = summaryEmpty.demeanorLabel,
            demeanorTone = summaryEmpty.demeanorTone,
            replyText = "Put something on the table first, then we'll talk numbers.",
            portraitAnimation = "shrug",
            branch = "HAGGLE_EMPTY_COUNTER",
        })
        return true
    end
    local ca = type(record) == "table" and record.ca or nil
    local res = haggle.Attempt({
        traderID = traderID,
        playerKey = pKey,
        playerName = pKey,
        requestedDiscount = reqDisc,
        traderTraits = traits,
        playerTraits = playerTraits,
        relationship = rel,
        settlementID = ca and ca.currentSettlementID or nil,
        buyTotal = buyTotal,
        sellTotal = sellTotal,
        netTotal = tonumber(args.netTotal) or (buyTotal - sellTotal),
        grossTotal = grossTotal,
        wantedSellCount = tonumber(args.wantedSellCount) or 0,
        specialtySellCount = tonumber(args.specialtySellCount) or 0,
        wantedItemName = type(args.wantedItemName) == "string" and args.wantedItemName or nil,
        marketPressure = type(args.marketPressure) == "string" and args.marketPressure or nil,
        traderBudget = record and tonumber(record.b) or nil,
        targetBudget = record and tonumber(record.tb) or nil,
        timeWasterCount = ca and tonumber(ca.timeWasterCount) or 0,
    })
    if type(res) == "table" and type(res.delta) == "table" then
        local dApp = tonumber(res.delta.approval) or 0
        local dRes = tonumber(res.delta.respect) or 0
        if (dApp ~= 0 or dRes ~= 0) and record and DTCommon.CoreActorPolicy
            and type(DTCommon.CoreActorPolicy.RecordTradeEvent) == "function"
        then
            pcall(DTCommon.CoreActorPolicy.RecordTradeEvent, record, player, {
                eventID = "haggle_" .. tostring(res.outcome or "attempt"),
                approvalDelta = dApp,
                respectDelta = dRes,
            })
        end
    end
    local outcome = tostring(res and res.outcome or "rejected")
    local replyText, anim, branch
    if outcome == "accepted" then
        local pct = math.floor((tonumber(res.discount) or reqDisc) * 100 + 0.5)
        replyText = string.format("Alright, %d percent better on this deal - you drive a hard bargain.", pct)
        anim = "thumbsup"
        branch = "HAGGLE_ACCEPTED"
    elseif outcome == "counter" then
        local cpct = math.floor((tonumber(res.counterDiscount) or 0) * 100 + 0.5)
        replyText = string.format("Too steep. Meet me at %d percent and we've got a deal.", cpct)
        anim = "shrug"
        branch = "HAGGLE_COUNTER"
    elseif outcome == "walked_away" then
        replyText = "Enough. Prices are final for today - take it or leave it."
        anim = "thumbsdown"
        branch = "HAGGLE_WALKAWAY"
    elseif outcome == "locked" then
        replyText = "Already gave you my final word on prices today."
        anim = "no"
        branch = "HAGGLE_REJECTED"
    else
        replyText = "Can't budge on that. Try a fairer ask or throw in something I'm looking for."
        anim = "no"
        branch = "HAGGLE_REJECTED"
    end
    local summary = haggle.GetStateSummary(traderID, pKey, traits, rel, playerTraits)
    send(player, "HaggleDealResult", {
        traderID = traderID,
        outcome = outcome,
        reasonTag = res and res.reasonTag or "default",
        lastWarning = res and res.lastWarning == true or false,
        wantedItemName = res and res.wantedItemName or nil,
        appliedDiscount = summary.activeDiscount,
        counterDiscount = summary.counterDiscount,
        patience = summary.patience,
        maxPatience = summary.maxPatience,
        lockedOut = summary.lockedOut,
        demeanorLabel = summary.demeanorLabel,
        demeanorTone = summary.demeanorTone,
        replyText = replyText,
        portraitAnimation = anim,
        branch = branch,
    })
    return true
end

local function handleHaggleAcceptCounter(player, args)
    local traderID = tostring(args.traderID or "")
    local haggle = loadHaggleService()
    if not haggle or type(haggle.AcceptCounterOffer) ~= "function" then return false end
    local record = Service.GetRecord(traderID)
    local traits = record and (record.traits or (record.ca and record.ca.traits)) or nil
    local rel = (record and DTCommon.CoreActorPolicy and type(DTCommon.CoreActorPolicy.QuerySocialProjection) == "function")
        and DTCommon.CoreActorPolicy.QuerySocialProjection(record, player) or {}
    local pKey = haggle.PlayerKey(player)
    local ok, acceptedDisc = haggle.AcceptCounterOffer(traderID, pKey)
    local summary = haggle.GetStateSummary(traderID, pKey, traits, rel)
    if ok then
        local pct = math.floor((tonumber(acceptedDisc) or 0) * 100 + 0.5)
        send(player, "HaggleDealResult", {
            traderID = traderID,
            outcome = "counter_accepted",
            appliedDiscount = summary.activeDiscount,
            counterDiscount = nil,
            patience = summary.patience,
            maxPatience = summary.maxPatience,
            lockedOut = summary.lockedOut,
            replyText = string.format("Pleasure doing business - %d percent locked in on this counter.", pct),
            portraitAnimation = "thumbsup",
            branch = "HAGGLE_ACCEPTED",
        })
        return true
    end
    send(player, "HaggleDealResult", {
        traderID = traderID,
        outcome = "rejected",
        appliedDiscount = summary.activeDiscount,
        patience = summary.patience,
        maxPatience = summary.maxPatience,
        lockedOut = summary.lockedOut,
        replyText = "That offer's off the table.",
        portraitAnimation = "shrug",
        branch = "HAGGLE_REJECTED",
    })
    return false
end

local function playerInventoryCash(player)
    if not player or type(player.getInventory) ~= "function" then return nil end
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    local svcInt = Service and Service.Internal or nil
    if invMod and type(invMod.wrapPhysicalInventory) == "function"
        and svcInt and type(svcInt.currencyCount) == "function"
    then
        local physical = invMod.wrapPhysicalInventory(player:getInventory(), { recursive = true })
        if physical then
            return tonumber(svcInt.currencyCount(physical)) or 0
        end
    end
    return nil
end

local function findOnlinePlayerByKey(targetKey)
    if not targetKey or tostring(targetKey) == "" then return nil end
    local want = tostring(targetKey)
    local players = PsychopatzCore and PsychopatzCore.Players or nil
    local found = nil
    local function checkPlayer(p)
        if found or not p then return end
        local uname = type(p.getUsername) == "function" and tostring(p:getUsername() or "") or ""
        if uname ~= "" and (uname == want or ("user:" .. uname) == want or ("player:" .. uname) == want) then
            found = p
            return
        end
        if DTCommon.CoreActorPolicy and type(DTCommon.CoreActorPolicy.PlayerKeys) == "function" then
            local keys = DTCommon.CoreActorPolicy.PlayerKeys(p)
            for i = 1, #(keys or {}) do
                if tostring(keys[i]) == want then found = p; return end
            end
        end
    end
    if players and type(players.ForEachAuthorityPlayer) == "function" then
        players.ForEachAuthorityPlayer(checkPlayer)
    end
    return found
end

local function handleSubmitRendezvousBid(player, args)
    local traderID = tostring(args.traderID or "")
    local accepted, reason = false, "trader_access_service_unavailable"
    if Service and type(Service.ValidateTalkAccess) == "function" then
        accepted, reason = Service.ValidateTalkAccess(player, traderID, "radio")
    end
    if not accepted then
        send(player, "RendezvousBidResult", {
            accepted = false, traderID = traderID, reason = reason or "radio_access_denied",
        })
        return false
    end
    local px = player and type(player.getX) == "function" and tonumber(player:getX()) or nil
    local py = player and type(player.getY) == "function" and tonumber(player:getY()) or nil
    local pz = player and type(player.getZ) == "function" and tonumber(player:getZ()) or 0
    if not px or not py or not TraderWorld or type(TraderWorld.SubmitRendezvousBid) ~= "function" then
        send(player, "RendezvousBidResult", {
            accepted = false, traderID = traderID, reason = "bid_unavailable",
        })
        return false
    end
    local qKey = quoteCacheKey(player, traderID)
    local cached = DTCommon.Server._pendingRendezvousQuotes[qKey]
    local minAsk = (type(cached) == "table" and tonumber(cached.currentAsk)) or 0
    local isWanted = args.useWantedItem == true
    local wantedSel = isWanted and ((type(cached) == "table" and cached.wantedItemSelector) or args.wantedItemSelector) or nil
    local wantedLbl = isWanted and ((type(cached) == "table" and cached.wantedItemLabel) or args.wantedItemLabel) or nil
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    local isMP = role and type(role.HasRemoteClients) == "function" and role.HasRemoteClients() == true or false
    local nowSec = (type(getTimestamp) == "function" and tonumber(getTimestamp())) or (nowMs() / 1000)
    local bidAmount = math.max(0, math.floor(tonumber(args.bidAmount) or minAsk))
    local res, stOrErr, extra = TraderWorld.SubmitRendezvousBid(traderID, { x = px, y = py, z = pz }, {
        player = player,
        bidAmount = bidAmount,
        minAsk = minAsk,
        playerCash = playerInventoryCash(player),
        promisedItemSelector = wantedSel,
        promisedItemLabel = wantedLbl,
        isMultiplayer = isMP,
        nowSec = nowSec,
    })
    if not res then
        send(player, "RendezvousBidResult", {
            accepted = false,
            traderID = traderID,
            reason = tostring(stOrErr or "bid_rejected"),
            minNextBid = type(extra) == "table" and tonumber(extra.minNextBid) or nil,
            maxBid = type(extra) == "table" and tonumber(extra.maxBid) or nil,
        })
        return false
    end

    if stOrErr == "outbid_pending" then
        local ownerPlayer = findOnlinePlayerByKey(res.notifyOwnerKey)
        if ownerPlayer then
            local rec = Service and Service.GetRecord and Service.GetRecord(traderID) or nil
            send(ownerPlayer, "RendezvousOutbidAlert", {
                traderID = traderID,
                traderName = rec and rec.n or "Trader",
                challengerBid = res.bidAmount,
                minCounterBid = res.minCounterBid,
                windowSeconds = res.windowSeconds,
            })
        end
        send(player, "RendezvousBidResult", {
            accepted = true,
            pending = true,
            traderID = traderID,
            status = "outbid_pending",
            bidAmount = res.bidAmount,
            windowSeconds = res.windowSeconds,
        })
        return true
    end

    DTCommon.Server._pendingRendezvousQuotes[qKey] = nil
    local runtime = DTCommon and DTCommon.TraderWorldRuntime or nil
    if runtime then
        runtime.NextActiveTickAt = nil
        if type(runtime.PublishProjectionIfDirty) == "function" then
            pcall(runtime.PublishProjectionIfDirty, true)
        end
    end
    send(player, "RendezvousBidResult", {
        accepted = true,
        traderID = traderID,
        status = tostring(stOrErr or "accepted"),
        distance = res.distance,
        etaHours = res.etaHours,
        promisedFee = res.promisedFee or bidAmount,
        promisedItemLabel = res.promisedItemLabel or wantedLbl,
        rerouted = res.rerouted == true,
    })
    return true
end

local function handleHaggleRendezvousBid(player, args)
    local traderID = tostring(args.traderID or "")
    local qKey = quoteCacheKey(player, traderID)
    local cached = DTCommon.Server._pendingRendezvousQuotes[qKey]
    if type(cached) ~= "table" or (tonumber(cached.currentAsk) or 0) <= 0 then
        send(player, "RendezvousBidResult", {
            accepted = false, traderID = traderID, haggle = true, reason = "no_active_bid_quote",
        })
        return false
    end
    if cached.isOutbid == true then
        send(player, "RendezvousBidResult", {
            accepted = false, traderID = traderID, haggle = true, reason = "cannot_haggle_active_auction",
            currentAsk = cached.currentAsk,
        })
        return false
    end
    local haggle = loadHaggleService()
    if not haggle or type(haggle.Attempt) ~= "function" then
        send(player, "RendezvousBidResult", {
            accepted = false, traderID = traderID, haggle = true, reason = "haggle_unavailable",
        })
        return false
    end
    local record = Service and Service.GetRecord and Service.GetRecord(traderID) or nil
    local traits = record and (record.traits or (record.ca and record.ca.traits)) or nil
    local rel = (record and DTCommon.CoreActorPolicy and type(DTCommon.CoreActorPolicy.QuerySocialProjection) == "function")
        and DTCommon.CoreActorPolicy.QuerySocialProjection(record, player) or {}
    local pKey = haggle.PlayerKey(player)
    local baseAsk = tonumber(cached.currentAsk) or 100
    local offerAmt = tonumber(args.offerAmount)
    local reqDisc = tonumber(args.requestedDiscount) or 0.15
    if offerAmt and offerAmt > 0 and offerAmt < baseAsk then
        reqDisc = math.max(0.05, math.min(0.30, (baseAsk - offerAmt) / baseAsk))
    end
    local res = haggle.Attempt({
        traderID = traderID,
        playerKey = pKey,
        playerName = pKey,
        requestedDiscount = reqDisc,
        traderTraits = traits,
        playerTraits = resolvePlayerHaggleTraits(player),
        relationship = rel,
        buyTotal = baseAsk,
        sellTotal = 0,
        grossTotal = baseAsk,
    })
    local outcome = tostring(res and res.outcome or "rejected")
    local newAsk = baseAsk
    if outcome == "accepted" then
        newAsk = math.max(25, math.floor((baseAsk * (1 - (tonumber(res.discount) or reqDisc))) / 5 + 0.5) * 5)
        cached.currentAsk = newAsk
    elseif outcome == "counter" and tonumber(res.counterDiscount) then
        newAsk = math.max(25, math.floor((baseAsk * (1 - tonumber(res.counterDiscount))) / 5 + 0.5) * 5)
        cached.currentAsk = newAsk
    end
    send(player, "RendezvousBidResult", {
        accepted = outcome == "accepted" or outcome == "counter",
        haggle = true,
        traderID = traderID,
        outcome = outcome,
        currentAsk = newAsk,
        reasonTag = res and res.reasonTag or "default",
    })
    return true
end

local function handleDeclineRendezvousOutbid(player, args)
    local traderID = tostring(args.traderID or "")
    if not TraderWorld or type(TraderWorld.ResolvePendingRendezvousOutbid) ~= "function" then
        return false
    end
    local nowSec = (type(getTimestamp) == "function" and tonumber(getTimestamp())) or (nowMs() / 1000)
    local promoted = TraderWorld.ResolvePendingRendezvousOutbid(traderID, nowSec, { declined = true })
    if promoted then
        local winner = findOnlinePlayerByKey(promoted.playerKey)
        if winner then
            send(winner, "RendezvousBidResult", {
                accepted = true,
                traderID = traderID,
                status = "accepted",
                promisedFee = promoted.promisedFee,
                rerouted = true,
            })
        end
    end
    return promoted ~= nil
end

local function handleSettleRendezvousFee(player, args)
    local traderID = tostring(args.traderID or "")
    local accessMode = tostring(args.mode or "nearby")
    local okAcc, accReason = Service and Service.ValidateTradeAccess and Service.ValidateTradeAccess(player, traderID, accessMode, args.actorID)
    if not okAcc and args.reneged ~= true then
        send(player, "RendezvousFeeResult", {
            accepted = false, traderID = traderID, reason = accReason or "access_denied",
        })
        return false
    end
    if not TraderWorld or type(TraderWorld.SettleRendezvousFee) ~= "function" then
        send(player, "RendezvousFeeResult", {
            accepted = false, traderID = traderID, reason = "settle_unavailable",
        })
        return false
    end
    local ok, st, extra = TraderWorld.SettleRendezvousFee(traderID, player, {
        reneged = args.reneged == true,
    })
    send(player, "RendezvousFeeResult", {
        accepted = ok == true,
        traderID = traderID,
        status = tostring(st or ""),
        paidFee = type(extra) == "table" and tonumber(extra.paidFee) or 0,
        required = type(extra) == "table" and tonumber(extra.required) or 0,
        reneged = (st == "fee_reneged" or st == "insufficient_cash_reneged"),
    })
    return ok == true
end

DTCommon.Server = DTCommon.Server or {}
DTCommon.Server.HandleQuoteRendezvous = handleQuoteRendezvous
DTCommon.Server.HandleRouteToPlayer = handleRouteToPlayer
DTCommon.Server.HandleCancelRendezvous = handleCancelRendezvous
DTCommon.Server.HandleHaggleDealOffer = handleHaggleDealOffer
DTCommon.Server.HandleHaggleAcceptCounter = handleHaggleAcceptCounter
DTCommon.Server.HandleSubmitRendezvousBid = handleSubmitRendezvousBid
DTCommon.Server.HandleHaggleRendezvousBid = handleHaggleRendezvousBid
DTCommon.Server.HandleDeclineRendezvousOutbid = handleDeclineRendezvousOutbid
DTCommon.Server.HandleSettleRendezvousFee = handleSettleRendezvousFee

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
            if mode ~= "radio" and tostring(ctx and ctx.medium or "") ~= "radio"
                and TraderWorld and type(TraderWorld.InterceptRendezvous) == "function"
            then
                pcall(TraderWorld.InterceptRendezvous, traderID, player)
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
    elseif command == "HaggleDealOffer" then
        handleHaggleDealOffer(player, args)
    elseif command == "HaggleAcceptCounter" then
        handleHaggleAcceptCounter(player, args)
    elseif command == "SubmitRendezvousBid" then
        handleSubmitRendezvousBid(player, args)
    elseif command == "HaggleRendezvousBid" then
        handleHaggleRendezvousBid(player, args)
    elseif command == "DeclineRendezvousOutbid" then
        handleDeclineRendezvousOutbid(player, args)
    elseif command == "SettleRendezvousFee" then
        handleSettleRendezvousFee(player, args)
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
