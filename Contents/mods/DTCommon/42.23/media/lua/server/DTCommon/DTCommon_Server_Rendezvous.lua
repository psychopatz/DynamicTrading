-- Authoritative rendezvous quoting, routing, cancellation, auction bidding,
-- and travel-fee settlement handlers for DTCommon_Server.

local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}

local M = {}
local QUOTE_CACHE_TTL_MS = 300000

local function internal()
    return DTCommon.ServerInternal or {}
end

local function log(level, message)
    local fn = internal().log
    if fn then return fn(level, message) end
    PC_Log.Raw("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function send(player, command, payload)
    local fn = internal().send
    if fn then return fn(player, command, payload) end
    return false
end

local function nowMs()
    local fn = internal().nowMs
    if fn then return fn() end
    if type(getTimeInMillis) == "function" then return tonumber(getTimeInMillis()) or 0 end
    if type(getTimestampMs) == "function" then return tonumber(getTimestampMs()) or 0 end
    return 0
end

local function getService()
    local fn = internal().getService
    return (fn and fn()) or DTCommon.TraderService
end

local function getTraderWorld()
    local fn = internal().getTraderWorld
    return (fn and fn()) or DTCommon.TraderWorld
end

local function getPendingQuotes()
    DTCommon.Server = DTCommon.Server or {}
    DTCommon.Server._pendingRendezvousQuotes = DTCommon.Server._pendingRendezvousQuotes or {}
    return DTCommon.Server._pendingRendezvousQuotes
end

local function quoteCacheKey(player, traderID)
    local pKey = "local"
    if player and type(player.getUsername) == "function" then
        local ok, name = pcall(player.getUsername, player)
        if ok and name and tostring(name) ~= "" then pKey = tostring(name) end
    end
    return pKey .. "|" .. tostring(traderID or "")
end

local function playerInventoryCash(player)
    if not player or type(player.getInventory) ~= "function" then return nil end
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    local Service = getService()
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

function M.HandleQuoteRendezvous(player, args)
    local Service = getService()
    local TraderWorld = getTraderWorld()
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
    local cache = getPendingQuotes()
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
                cache[quoteCacheKey(player, traderID)] = {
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

function M.HandleRouteToPlayer(player, args)
    local Service = getService()
    local TraderWorld = getTraderWorld()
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
    local cache = getPendingQuotes()
    local qKey = quoteCacheKey(player, traderID)
    local cachedQuote = cache[qKey]
    local quotedMinQuota = nil
    if type(cachedQuote) == "table" then
        local elapsed = nowMs() - (tonumber(cachedQuote.quotedAtMs) or 0)
        if elapsed >= 0 and elapsed <= QUOTE_CACHE_TTL_MS then
            quotedMinQuota = tonumber(cachedQuote.minQuota)
        end
        cache[qKey] = nil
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

function M.HandleCancelRendezvous(player, args)
    local TraderWorld = getTraderWorld()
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

function M.HandleSubmitRendezvousBid(player, args)
    local Service = getService()
    local TraderWorld = getTraderWorld()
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
    local cache = getPendingQuotes()
    local qKey = quoteCacheKey(player, traderID)
    local cached = cache[qKey]
    local minAsk = (type(cached) == "table" and tonumber(cached.currentAsk)) or 0
    local isWanted = args.useWantedItem == true
    local wantedSel = isWanted and ((type(cached) == "table" and cached.wantedItemSelector) or args.wantedItemSelector) or nil
    local wantedLbl = isWanted and ((type(cached) == "table" and cached.wantedItemLabel) or args.wantedItemLabel) or nil
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or internal().RuntimeRole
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

    cache[qKey] = nil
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

function M.HandleHaggleRendezvousBid(player, args)
    local Service = getService()
    local traderID = tostring(args.traderID or "")
    local cache = getPendingQuotes()
    local qKey = quoteCacheKey(player, traderID)
    local cached = cache[qKey]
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
    local loadHaggleService = internal().loadHaggleService
    local resolvePlayerHaggleTraits = internal().resolvePlayerHaggleTraits
    local haggle = loadHaggleService and loadHaggleService() or nil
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
        playerTraits = resolvePlayerHaggleTraits and resolvePlayerHaggleTraits(player) or nil,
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

function M.HandleDeclineRendezvousOutbid(player, args)
    local TraderWorld = getTraderWorld()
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

function M.HandleSettleRendezvousFee(player, args)
    local Service = getService()
    local TraderWorld = getTraderWorld()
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

return M
