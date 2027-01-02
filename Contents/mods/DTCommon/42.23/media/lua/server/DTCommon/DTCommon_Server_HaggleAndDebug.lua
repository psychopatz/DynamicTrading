-- Authoritative debug trader spawn queue and deal-haggling handlers for
-- DTCommon_Server.

local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}

local M = {}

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

local function canUseDebug(player)
    local fn = internal().canUseDebug
    if fn then return fn(player) end
    return true
end

local function getService()
    local fn = internal().getService
    return (fn and fn()) or DTCommon.TraderService
end

local function getTraderWorld()
    local fn = internal().getTraderWorld
    return (fn and fn()) or DTCommon.TraderWorld
end

local function getProviders()
    local fn = internal().getProviders
    return (fn and fn()) or DTCommon.TraderProviders
end

local function getDebugServer()
    DTCommon.TraderDebugServer = DTCommon.TraderDebugServer or {}
    local DebugServer = DTCommon.TraderDebugServer
    DebugServer.Queue = DebugServer.Queue or {}
    DebugServer.Serial = tonumber(DebugServer.Serial) or 0
    DebugServer.MAX_PENDING = DebugServer.MAX_PENDING or 8
    DebugServer.Processing = DebugServer.Processing == true
    return DebugServer
end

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

function M.QueueDebugSpawn(player, args)
    local DebugServer = getDebugServer()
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
    local Providers = getProviders()
    local TraderWorld = getTraderWorld()
    local position = job.position
    log("INFO", "debug_spawn_processing request=" .. tostring(job.requestID))

    local provider = Providers and Providers.Select("spawnTrader", {
        debug = true,
        position = position,
    }) or nil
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

function M.ProcessDebugSpawnQueue()
    local DebugServer = getDebugServer()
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

function M.HandleHaggleDealOffer(player, args)
    local Service = getService()
    local traderID = tostring(args.traderID or "")
    local accessMode = tostring(args.mode or "nearby")
    local actorID = args.actorID or args.npcID
    local loadHaggleService = internal().loadHaggleService
    local resolvePlayerHaggleTraits = internal().resolvePlayerHaggleTraits
    local haggle = loadHaggleService and loadHaggleService() or nil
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
    local playerTraits = resolvePlayerHaggleTraits and resolvePlayerHaggleTraits(player) or nil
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
    local traderActor = nil
    local rvActorID = (ca and ca.actorID) or traderID
    local coreActors = PsychopatzCore and PsychopatzCore.Actors or nil
    if rvActorID and coreActors and coreActors.DefaultRegistry and type(coreActors.DefaultRegistry.Get) == "function" then
        local okA, foundA = pcall(coreActors.DefaultRegistry.Get, coreActors.DefaultRegistry, rvActorID)
        if okA and type(foundA) == "table" then traderActor = foundA end
    end
    if not traderActor then traderActor = ca end
    local res = haggle.Attempt({
        traderID = traderID,
        traderActor = traderActor,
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
        argumentTag = type(args.argumentTag) == "string" and args.argumentTag or nil,
        wantedArgument = args.wantedArgument == true,
        bulkArgument = args.bulkArgument == true,
        conditionPushback = args.conditionPushback == true,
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

function M.HandleHaggleAcceptCounter(player, args)
    local Service = getService()
    local traderID = tostring(args.traderID or "")
    local loadHaggleService = internal().loadHaggleService
    local haggle = loadHaggleService and loadHaggleService() or nil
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

return M
