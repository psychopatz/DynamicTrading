DTCommon = DTCommon or {}
DTCommon.Client = DTCommon.Client or {}

local Client = DTCommon.Client
local Presentations = DTCommon.TradePresentations
    or require "DTCommon/DTCommon_TradePresentationRegistry"
Client.Snapshots = Client.Snapshots or {}
Client.PendingOpen = Client.PendingOpen or {}
Client.AccessContext = Client.AccessContext or {}
Client.InFlightSnapshotAt = Client.InFlightSnapshotAt or {}
Client.RequestSerial = tonumber(Client.RequestSerial) or 0

local SNAPSHOT_REQUEST_DEDUPE_MS = 500

local function nowMs()
    if getTimeInMillis then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return nil
end

local function log(level, message)
    print("[DT][" .. tostring(level) .. "] " .. tostring(message))
end

local function player()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

function Client.RequestSnapshot(traderID, options)
    local current = player()
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        log("WARN", "snapshot_request_rejected trader=" .. traderID)
        return false, "client_transport_unavailable"
    end
    local now = nowMs()
    local prevAt = tonumber(Client.InFlightSnapshotAt[traderID])
    if options.force ~= true and now and prevAt and now >= prevAt
        and (now - prevAt) < SNAPSHOT_REQUEST_DEDUPE_MS
    then
        return true, "snapshot_request_in_flight"
    end
    if now then Client.InFlightSnapshotAt[traderID] = now end
    log("INFO", "snapshot_request trader=" .. traderID)
    sendClientCommand(current, DTCommon.MOD_ID, "RequestTrader", {
        traderID = traderID,
        mode = options.accessMode or options.mode,
        npcID = options.npcID,
        actorID = options.actorID,
        provider = options.provider,
    })
    return true
end

function Client.OpenTrader(traderID, options)
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    if traderID == "" then return false, "trader_id_required" end
    log("INFO", "open_trader trader=" .. traderID
        .. " npc=" .. tostring(options.npcID))
    local accessMode = options.accessMode or (options.mode ~= "trade" and options.mode or nil)
    local access = {
        mode = options.mode,
        accessMode = accessMode,
        npcID = options.npcID and tostring(options.npcID) or nil,
        actorID = options.actorID and tostring(options.actorID) or nil,
        provider = options.provider,
    }
    Client.AccessContext[traderID] = access
    if options.mode ~= "trade" then
        Client.PendingOpen[traderID] = nil
        log("WARN", "open_trader_unsupported_mode trader=" .. traderID
            .. " mode=" .. tostring(options.mode))
        return false, "trade_mode_required"
    end
    Client.PendingOpen[traderID] = {
        mode = "trade",
        accessMode = accessMode,
        npcID = options.npcID and tostring(options.npcID) or nil,
        actorID = options.actorID and tostring(options.actorID) or nil,
        provider = options.provider,
    }
    local snapshot = Client.Snapshots[traderID]
    if type(snapshot) == "table" and type(snapshot.items) == "table"
        and accessMode ~= "nearby" and accessMode ~= "in_person"
    then
        -- A registered presentation may open immediately from the cached
        -- snapshot. Otherwise request one fresh authority snapshot.
        local opened = Client.OpenSnapshot(traderID, snapshot)
        if opened == true then return true end
    end
    return Client.RequestSnapshot(traderID, access)
end

function Client.OpenSnapshot(traderID, snapshot)
    traderID = tostring(traderID or "")
    local pending = Client.PendingOpen[traderID]
    if pending and pending.mode == "trade" then
        local handled, opened = Presentations.Open({
            traderID = traderID,
            snapshot = snapshot,
            pending = pending,
            client = Client,
        })
        if handled and opened then
            log("INFO", "trade_presentation_opened trader=" .. traderID)
            return true
        end
    end
    log("WARN", "trade_window_missing trader=" .. traderID)
    return false
end

function Client.SubmitTrade(traderID, operation, fullType, quantity)
    local current = player()
    local snapshot = Client.Snapshots[tostring(traderID or "")]
    if not current or not snapshot or type(sendClientCommand) ~= "function" then
        return false, "trade_transport_unavailable"
    end
    Client.RequestSerial = Client.RequestSerial + 1
    local access = Client.AccessContext[tostring(traderID or "")] or {}
    log("INFO", "trade_request trader=" .. tostring(traderID)
        .. " request=" .. tostring(Client.RequestSerial)
        .. " operation=" .. tostring(operation)
        .. " item=" .. tostring(fullType)
        .. " quantity=" .. tostring(quantity))
    sendClientCommand(current, DTCommon.MOD_ID, "TradeRequest", {
        requestID = "dt_trade_" .. tostring(Client.RequestSerial),
        traderID = tostring(traderID),
        operation = operation,
        fullType = fullType,
        quantity = quantity,
        observedStockVersion = snapshot.stockVersion,
        observedQuoteRevision = snapshot.quoteRevision,
        mode = access.accessMode or access.mode,
        npcID = access.npcID,
        actorID = access.actorID,
        provider = access.provider,
    })
    return true
end

function Client.SubmitTradeBasket(traderID, buyRows, sellRows, opts)
    local current = player()
    local snapshot = Client.Snapshots[tostring(traderID or "")]
    if not current or not snapshot or type(sendClientCommand) ~= "function" then
        return false, "trade_transport_unavailable"
    end
    opts = type(opts) == "table" and opts or {}
    Client.RequestSerial = Client.RequestSerial + 1
    local access = Client.AccessContext[tostring(traderID or "")] or {}
    log("INFO", "trade_basket_request trader=" .. tostring(traderID)
        .. " request=" .. tostring(Client.RequestSerial)
        .. " buy=" .. tostring(#(buyRows or {}))
        .. " sell=" .. tostring(#(sellRows or {})))
    sendClientCommand(current, DTCommon.MOD_ID, "TradeBasketRequest", {
        requestID = "dt_trade_basket_" .. tostring(Client.RequestSerial),
        traderID = tostring(traderID),
        buyRows = buyRows or {},
        sellRows = sellRows or {},
        acceptShortfallAsGift = opts.acceptShortfallAsGift == true,
        observedStockVersion = snapshot.stockVersion,
        observedQuoteRevision = snapshot.quoteRevision,
        mode = access.accessMode or access.mode,
        npcID = access.npcID,
        actorID = access.actorID,
        provider = access.provider,
    })
    return true
end

function Client.RequestRendezvousQuote(traderID)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "quote_request_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "QuoteRendezvous", {
        traderID = traderID,
    })
    return true
end

function Client.RequestRouteToPlayer(traderID)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "route_request_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "RouteToPlayer", {
        traderID = traderID,
    })
    return true
end

function Client.CancelRendezvous(traderID)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "cancel_request_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "CancelRendezvous", {
        traderID = traderID,
    })
    return true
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

function Client.SubmitHaggleOffer(traderID, spec)
    local current = player()
    traderID = tostring(traderID or "")
    spec = type(spec) == "table" and spec or {}
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "haggle_unavailable"
    end
    local access = Client.AccessContext[traderID] or {}
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "HaggleDealOffer", {
        traderID = traderID,
        requestedDiscount = tonumber(spec.requestedDiscount) or 0.10,
        buyTotal = tonumber(spec.buyTotal) or 0,
        sellTotal = tonumber(spec.sellTotal) or 0,
        netTotal = tonumber(spec.netTotal) or 0,
        grossTotal = tonumber(spec.grossTotal) or 0,
        wantedSellCount = tonumber(spec.wantedSellCount) or 0,
        specialtySellCount = tonumber(spec.specialtySellCount) or 0,
        wantedItemName = spec.wantedItemName,
        marketPressure = spec.marketPressure,
        mode = access.accessMode or access.mode or "nearby",
        actorID = access.actorID or access.npcID,
    })
    return true
end

function Client.AcceptHaggleCounter(traderID)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "haggle_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "HaggleAcceptCounter", {
        traderID = traderID,
    })
    return true
end

function Client.HandleHaggleDealResult(args)
    args = type(args) == "table" and args or {}
    local host = activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    Client._haggleReplySeq = (tonumber(Client._haggleReplySeq) or 0) + 1
    local pctSig = math.floor(((tonumber(args.appliedDiscount or args.counterDiscount) or 0) * 100) + 0.5)
    local seed = tostring(args.traderID or "haggle") .. ":"
        .. tostring(args.outcome or "") .. ":"
        .. tostring(args.reasonTag or "") .. ":"
        .. tostring(args.patience or 0) .. ":"
        .. tostring(pctSig) .. ":"
        .. tostring(Client._haggleReplySeq)
    local reply = (Lines and type(Lines.FormatHaggleReply) == "function")
        and Lines.FormatHaggleReply(args, rel, seed)
        or tostring(args.replyText or "")
    if host and host.session and reply ~= "" then
        local outcome = string.lower(tostring(args.outcome or ""))
        local haggleFeeling = (outcome == "accepted" or outcome == "accept")
            and { feeling = "happy", feelingIntensity = "mild", feelingFamily = "positive" }
            or ((outcome == "walkaway" or outcome == "cutoff")
                and { feeling = "angry", feelingIntensity = "strong", feelingFamily = "aversive" }
                or ((outcome == "rejected" or outcome == "reject")
                    and { feeling = "annoyed", feelingIntensity = "moderate", feelingFamily = "aversive" }
                    or { feeling = "suspicious", feelingIntensity = "mild", feelingFamily = "aversive" }))
        local convoCtx = DTCommon and DTCommon.TraderConvoContext or nil
        if convoCtx and type(convoCtx.ApplyTraderFeeling) == "function" then
            convoCtx.ApplyTraderFeeling(host, haggleFeeling)
        end
        local pipe = PsychopatzCore and PsychopatzCore.Performance
            and PsychopatzCore.Performance.Pipeline or nil
        local meta = (pipe and type(pipe.BuildMessageMeta) == "function")
            and pipe.BuildMessageMeta({
                branch = args.branch or "HAGGLE",
                portraitAnimation = args.portraitAnimation,
                feeling = haggleFeeling.feeling,
                feelingIntensity = haggleFeeling.feelingIntensity,
                feelingFamily = haggleFeeling.feelingFamily,
            }, ctx)
            or {
                portraitAnimation = args.portraitAnimation,
                performance = { branch = args.branch or "HAGGLE" },
                feeling = haggleFeeling.feeling,
                feelingIntensity = haggleFeeling.feelingIntensity,
                feelingFamily = haggleFeeling.feelingFamily,
            }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = reply, fallback = reply }, meta)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", { text = reply, fallback = reply }, meta)
        end
    end
    local tradeWinAPI = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow or nil
    if tradeWinAPI and type(tradeWinAPI.OnHaggleResult) == "function" then
        args.replyText = reply
        tradeWinAPI.OnHaggleResult(args)
    end
    return true
end

Client.RefusalIntel = Client.RefusalIntel or {}

function Client.SubmitRendezvousBid(traderID, spec)
    local current = player()
    traderID = tostring(traderID or "")
    spec = type(spec) == "table" and spec or {}
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "bid_request_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "SubmitRendezvousBid", {
        traderID = traderID,
        bidAmount = tonumber(spec.bidAmount) or 0,
        useWantedItem = spec.useWantedItem == true,
        wantedItemSelector = spec.wantedItemSelector,
        wantedItemLabel = spec.wantedItemLabel,
    })
    return true
end

function Client.HaggleRendezvousBid(traderID, offerAmount, requestedDiscount)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "bid_haggle_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "HaggleRendezvousBid", {
        traderID = traderID,
        offerAmount = tonumber(offerAmount),
        requestedDiscount = tonumber(requestedDiscount) or 0.15,
    })
    return true
end

function Client.DeclineRendezvousOutbid(traderID)
    local current = player()
    traderID = tostring(traderID or "")
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "decline_unavailable"
    end
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "DeclineRendezvousOutbid", {
        traderID = traderID,
    })
    return true
end

function Client.SettleRendezvousFee(traderID, opts)
    local current = player()
    traderID = tostring(traderID or "")
    opts = type(opts) == "table" and opts or {}
    if traderID == "" or not current or type(sendClientCommand) ~= "function" then
        return false, "settle_unavailable"
    end
    local access = Client.AccessContext[traderID] or {}
    sendClientCommand(current, DTCommon.MOD_ID or "DTCommon", "SettleRendezvousFee", {
        traderID = traderID,
        reneged = opts.reneged == true,
        mode = opts.mode or access.accessMode or access.mode or "nearby",
        actorID = opts.actorID or access.actorID or access.npcID,
    })
    return true
end

local REFUSAL_LINES = {
    time_waster_cooldown = "Last time you dragged my crew out there for nothing. Find us in town if you actually want to trade.",
    time_waster_distrust = "Word on the road says you waste traders' time. I'm not pulling off our route for you.",
    hostile = "Not a chance. Keep your distance.",
    low_trust = "Don't know you well enough to walk off the highway into your yard. Catch us in town.",
    too_far = "You're way too far off our road right now. Hail us again when we're closer.",
    busy_other_player = "Already on a run for another buyer right now - hail me again once I wrap this up.",
    already_en_route = "Already heading your way - sit tight and check your map.",
}

local function resolveActorIDForTrader(traderID, explicitActorID)
    local id = tostring(explicitActorID or "")
    if id ~= "" then return id end
    local service = DTCommon and DTCommon.TraderService or nil
    local rec = service and type(service.GetRecord) == "function"
        and service.GetRecord(tostring(traderID or "")) or nil
    local ca = type(rec) == "table" and rec.ca or nil
    id = tostring((ca and ca.actorID) or (type(rec) == "table" and (rec.l or rec.p)) or "")
    return id ~= "" and id or nil
end

local UNROUTABLE_REFUSE_REASONS = {
    trader_position_unavailable = true,
    actor_group_not_found = true,
    faction_not_found = true,
    core_actor_missing = true,
    survivor_world_unavailable = true,
    provider_movement_unavailable = true,
    destination_position_not_found = true,
    movement_start_failed = true,
    route_failed = true,
    actor_retired = true,
    trader_not_found = true,
}

local function hasResolvableMapTarget(actorID, opts)
    local meta = type(opts) == "table" and type(opts.meta) == "table" and opts.meta or nil
    local coords = meta and type(meta.coords) == "table" and meta.coords or nil
    if coords and tonumber(coords.x) ~= nil and tonumber(coords.y) ~= nil then
        return true
    end
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if swClient and type(swClient.GetActor) == "function" then
        local okA, entry = pcall(swClient.GetActor, actorID)
        if okA and type(entry) == "table"
            and tonumber(entry.x) ~= nil and tonumber(entry.y) ~= nil
        then
            return true
        end
    end
    return false
end

local function trackTraderOnMap(traderID, explicitActorID, opts)
    local actorID = resolveActorIDForTrader(traderID, explicitActorID)
    if not actorID then return false end
    opts = type(opts) == "table" and opts or {}
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if opts.requireResolvable == true and not hasResolvableMapTarget(actorID, opts) then
        if swClient and type(swClient.RemoveTracked) == "function" then
            pcall(swClient.RemoveTracked, actorID, { onlyPinnedBy = "intel_intercept" })
        end
        return false
    end
    if swClient then
        if type(swClient.AddTracked) == "function" then
            pcall(swClient.AddTracked, actorID, {
                pinnedBy = opts.pinnedBy or "intel_intercept",
                category = "trader",
                subtitle = opts.subtitle,
                meta = opts.meta,
            })
            return true
        elseif type(swClient.SetTracked) == "function" then
            pcall(swClient.SetTracked, actorID)
            return true
        end
    end
    local mapTrack = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if mapTrack and type(mapTrack.Pin) == "function" then
        pcall(mapTrack.Pin, {
            id = actorID,
            kind = "actor",
            actorID = actorID,
            category = "trader",
            pinnedBy = opts.pinnedBy or "intel_intercept",
            subtitle = opts.subtitle,
            meta = opts.meta,
        })
        return true
    end
    return false
end

function Client.HandleRendezvousQuoteResult(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local accepted = args.accepted == true
    local host = activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local text
    if accepted then
        local quoteData = {
            traderID = traderID,
            distance = tonumber(args.distance) or 0,
            etaHours = tonumber(args.etaHours) or 0,
            minQuota = tonumber(args.minQuota) or 0,
            isFriend = args.isFriend == true,
            personality = args.personality,
            timeWasterCount = tonumber(args.timeWasterCount) or 0,
            isNight = args.isNight == true,
            isStorm = args.isStorm == true,
        }
        if type(ctx) == "table" then
            ctx.pendingRendezvousQuote = quoteData
        end
        text = (Lines and type(Lines.RendezvousQuote) == "function")
            and Lines.RendezvousQuote(quoteData, rel, traderID .. ":quote")
            or string.format("I can swing your way (~%dm) - make it at least $%d in trade or barter. Deal?",
                math.floor(quoteData.distance + 0.5), math.floor(quoteData.minQuota))
    else
        if type(ctx) == "table" then
            ctx.pendingRendezvousQuote = nil
        end
        local reason = tostring(args.reason or "route_failed")
        local intel = {
            traderID = traderID,
            actorID = args.actorID,
            reason = reason,
            distance = tonumber(args.distance) or 0,
            coords = type(args.coords) == "table" and args.coords or nil,
            currentLocation = args.currentLocation,
            destinationName = args.destinationName,
            canBid = args.canBid == true,
            isOutbid = args.isOutbid == true,
            startingBid = tonumber(args.startingBid) or 0,
            currentAsk = tonumber(args.startingBid) or 0,
            currentHighestBid = tonumber(args.currentHighestBid) or 0,
            wantedItemSelector = args.wantedItemSelector,
            wantedItemLabel = args.wantedItemLabel,
            intelExpiresAtHours = tonumber(args.intelExpiresAtHours),
        }
        Client.RefusalIntel[traderID] = intel
        if type(ctx) == "table" then
            ctx.pendingRendezvousBid = intel.canBid and intel or nil
        end
        local isTechnicalFailure = UNROUTABLE_REFUSE_REASONS[reason] == true
        -- Hide the normal "Can you head my way to trade?" button via RepeatHistory
        -- only for real road refusals, not transient signal/route lock failures.
        if not isTechnicalFailure then
            local rh = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.RepeatHistory or nil
            if rh and type(rh.Commit) == "function" then
                rh.Commit("dt:rv_refused", { scope = "pair", cooldownHours = 12 }, ctx or { actorID = args.actorID or traderID }, reason)
            end
            -- Reveal the trader's current location and route path on the map via
            -- SurvivorWorldClient.AddTracked so the player can intercept them on the road.
            trackTraderOnMap(traderID, args.actorID, {
                pinnedBy = "intel_intercept",
                requireResolvable = true,
                subtitle = intel.destinationName
                    and ("Headed to " .. tostring(intel.destinationName))
                    or "On the road",
                meta = {
                    expiresAtHours = intel.intelExpiresAtHours,
                    coords = intel.coords,
                },
            })
        end
        text = (Lines and type(Lines.RendezvousRefuse) == "function")
            and Lines.RendezvousRefuse(reason, rel, traderID .. ":refuse:" .. reason, intel)
            or REFUSAL_LINES[reason]
            or ("Can't head your way right now (" .. reason:gsub("_", " ") .. ").")
    end
    if host and host.session then
        local session = host.session
        if accepted then
            session.pendingNext = "rendezvous_confirm"
            session.pendingSuppressNextPrompt = true
        else
            session.pendingNext = "landing"
            session.pendingSuppressNextPrompt = true
        end
        local meta = {
            portraitAnimation = accepted and "comehere" or "no",
            performance = { branch = accepted and "RENDEZVOUS_QUOTE" or "RENDEZVOUS_REFUSE" },
        }
        if type(session.queueMessage) == "function" then
            session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(session.append) == "function" then
            session:append("npc", text, meta)
            if type(session.enterNode) == "function" then
                session:enterNode(accepted and "rendezvous_confirm" or "landing", true)
            end
        end
    end
    return accepted, text
end

function Client.HandleRouteToPlayerResult(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local accepted = args.accepted == true
    local host = activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    if type(ctx) == "table" then
        ctx.pendingRendezvousQuote = nil
    end
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local text
    if args.cancelled == true then
        if accepted then
            local service = DTCommon and DTCommon.TraderService or nil
            local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
            local actorID = rec and rec.ca and rec.ca.actorID or nil
            local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if actorID and swClient and type(swClient.RemoveTracked) == "function" then
                swClient.RemoveTracked(actorID, { onlyPinnedBy = "auto_rendezvous" })
            end
        end
        text = accepted
            and "Copy that - calling off the detour. Catch you down the road."
            or "Too late to call it off now."
    elseif accepted then
        local dist = tonumber(args.distance) or 0
        local eta = tonumber(args.etaHours) or 0
        local service = DTCommon and DTCommon.TraderService or nil
        local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
        trackTraderOnMap(traderID, args.actorID, {
            pinnedBy = "auto_rendezvous",
            subtitle = "Heading your way",
        })
        local minQuota = tonumber(args.minQuota)
        if minQuota == nil then
            local Terms = DTCommon and DTCommon.RendezvousTerms or nil
            local terms = (Terms and type(Terms.Evaluate) == "function")
                and Terms.Evaluate(rec, dist, { bond = rel and rel.bond or 0 }) or nil
            minQuota = terms and tonumber(terms.minQuota) or 0
        end
        text = (Lines and type(Lines.RendezvousAccept) == "function")
            and Lines.RendezvousAccept({
                distance = dist,
                etaHours = eta,
                minQuota = minQuota,
            }, rel, traderID .. ":accept")
            or string.format("Copy - heading your way (~%dm).", math.floor(dist + 0.5))
        log("INFO", "route_to_player_result trader=" .. traderID
            .. " accepted=true dist=" .. tostring(dist)
            .. " eta=" .. tostring(eta))
    else
        local reason = tostring(args.reason or "route_failed")
        if UNROUTABLE_REFUSE_REASONS[reason] ~= true then
            trackTraderOnMap(traderID, args.actorID, {
                pinnedBy = "intel_intercept",
                requireResolvable = true,
                subtitle = "On the road",
            })
        end
        text = (Lines and type(Lines.RendezvousRefuse) == "function")
            and Lines.RendezvousRefuse(reason, rel, traderID .. ":refuse:" .. reason)
            or REFUSAL_LINES[reason]
            or ("Can't head your way right now (" .. reason:gsub("_", " ") .. ").")
        log("WARN", "route_to_player_result trader=" .. traderID
            .. " accepted=false reason=" .. reason)
    end
    if host and host.session then
        host.session.pendingNext = "landing"
        host.session.pendingSuppressNextPrompt = true
        local isCancelled = args.cancelled == true
        local meta = {
            portraitAnimation = isCancelled and "shrug" or (accepted and "thumbsup" or "no"),
            performance = {
                branch = isCancelled and "RENDEZVOUS_CANCEL"
                    or (accepted and "RENDEZVOUS_ACCEPT" or "RENDEZVOUS_REFUSE"),
            },
        }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, meta)
        end
        if type(host.markDirty) == "function" then
            host:markDirty()
        end
    end
    return accepted, text
end

function Client.HandleRendezvousBidResult(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local host = activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local intel = Client.RefusalIntel[traderID]
    local text = ""
    local nextNode = "landing"
    local anim = "shrug"

    if args.haggle == true then
        local newAsk = tonumber(args.currentAsk) or (intel and intel.currentAsk) or 0
        if intel and newAsk > 0 then intel.currentAsk = newAsk end
        if type(ctx) == "table" and type(ctx.pendingRendezvousBid) == "table" and newAsk > 0 then
            ctx.pendingRendezvousBid.currentAsk = newAsk
        end
        if args.accepted == true then
            text = (Lines and type(Lines.RendezvousBidHaggle) == "function")
                and Lines.RendezvousBidHaggle(args.outcome, newAsk, rel, traderID .. ":bidhaggle")
                or string.format("Alright, I'll take $%d cash when I pull up. Deal or not?", math.floor(newAsk))
            anim = args.outcome == "accepted" and "thumbsup" or "shrug"
        else
            text = (args.reason == "cannot_haggle_active_auction")
                and string.format("Another buyer is already on the line - $%d minimum, no haggling.", math.floor(newAsk))
                or string.format("Not going lower than $%d for this haul. Take it or catch us on the road.", math.floor(newAsk))
            anim = "no"
        end
        nextNode = "rendezvous_bid"
    elseif args.accepted == true then
        if args.pending == true then
            text = string.format("Copy - putting your $%d offer on the wire. Giving the other buyer %ds to counter, then I'm turning your way.",
                math.floor(tonumber(args.bidAmount) or 0), math.floor(tonumber(args.windowSeconds) or 25))
            anim = "comehere"
            nextNode = "landing"
        else
            Client.RefusalIntel[traderID] = nil
            if type(ctx) == "table" then ctx.pendingRendezvousBid = nil end
            local service = DTCommon and DTCommon.TraderService or nil
            local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
            local actorID = rec and rec.ca and rec.ca.actorID or nil
            local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if actorID and swClient and type(swClient.AddTracked) == "function" then
                swClient.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
            end
            local fee = math.floor(tonumber(args.promisedFee) or 0)
            local itemLbl = args.promisedItemLabel
            if itemLbl and tostring(itemLbl) ~= "" then
                text = string.format("Deal - have that %s ready when I pull up. Heading your way now.", tostring(itemLbl))
            else
                text = (Lines and type(Lines.RendezvousBidAccepted) == "function")
                    and Lines.RendezvousBidAccepted(fee, tonumber(args.distance) or 0, rel, traderID .. ":bidacc")
                    or string.format("Money talks. Have $%d cash ready when I pull up - heading your way now.", fee)
            end
            anim = "thumbsup"
            nextNode = "landing"
        end
    else
        local r = tostring(args.reason or "bid_rejected")
        if r == "insufficient_cash_on_hand" then
            text = "Don't promise money you aren't holding. Come back when you've actually got the cash on you."
        elseif r == "route_locked_near_destination" then
            text = "Too late - I'm practically at their gate already. Catch me on my next stop."
        elseif r == "outbid_limit_reached" then
            text = "Not turning this caravan around again - route's locked."
        elseif r == "fee_reneged_distrust" then
            text = "Word on the road says your promises bounce. Catch us in town."
        elseif r == "bid_too_low" and tonumber(args.minNextBid) then
            text = string.format("Going to take at least $%d to pull me off this run.", math.floor(tonumber(args.minNextBid)))
            nextNode = "rendezvous_bid"
        elseif r == "bid_cooldown" then
            text = "Hold your horses - give me a second between bids."
            nextNode = "rendezvous_bid"
        else
            text = "No deal on that offer. Catch us on the road."
        end
        anim = "no"
    end

    if host and host.session and text ~= "" then
        host.session.pendingNext = nextNode
        host.session.pendingSuppressNextPrompt = true
        local meta = { portraitAnimation = anim, performance = { branch = args.accepted and "RENDEZVOUS_ACCEPT" or "RENDEZVOUS_REFUSE" } }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, meta)
        end
        if type(host.markDirty) == "function" then host:markDirty() end
    end
    return args.accepted == true, text
end

function Client.HandleRendezvousOutbidAlert(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local tName = tostring(args.traderName or "Trader")
    local rivalBid = math.floor(tonumber(args.challengerBid) or 0)
    local minCounter = math.floor(tonumber(args.minCounterBid) or (rivalBid + 20))
    local winSec = math.floor(tonumber(args.windowSeconds) or 25)
    local msg = string.format("[Radio - %s] Someone just promised $%d to pull me their way. Bid $%d+ in %ds or I'm turning around!",
        tName, rivalBid, minCounter, winSec)
    Client.RefusalIntel[traderID] = {
        traderID = traderID,
        canBid = true,
        isOutbid = true,
        isCounterOutbid = true,
        startingBid = minCounter,
        currentAsk = minCounter,
        currentHighestBid = rivalBid,
    }
    local p = player()
    if p and type(p.Say) == "function" then
        pcall(p.Say, p, msg)
    end
    local host = activeConversationHost()
    if host and host.session and host.spec and host.spec.context
        and tostring(host.spec.context.traderID or "") == traderID
    then
        host.spec.context.pendingRendezvousBid = Client.RefusalIntel[traderID]
        host.session.pendingNext = "rendezvous_bid"
        host.session.pendingSuppressNextPrompt = true
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = msg, fallback = msg }, { portraitAnimation = "shrug" })
        end
    end
    return true, msg
end

function Client.HandleRendezvousFeeResult(args)
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local host = activeConversationHost()
    local text
    local anim = "thumbsup"
    if args.accepted == true then
        local fee = math.floor(tonumber(args.paidFee) or 0)
        text = string.format("Counted $%d right here - appreciate a buyer who keeps their word. Packs are open.", fee)
    elseif args.reneged == true then
        text = "You dragged me all the way out here and don't have what you promised? Packs stay shut - word's getting around about you."
        anim = "thumbsdown"
    else
        text = "Couldn't square up the travel fee right now."
        anim = "no"
    end
    if host and host.session then
        host.session.pendingNext = "landing"
        host.session.pendingSuppressNextPrompt = true
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, { portraitAnimation = anim })
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, { portraitAnimation = anim })
        end
        if type(host.markDirty) == "function" then host:markDirty() end
    end
    return args.accepted == true, text
end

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
            local opened = Presentations.UpdateSnapshot({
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
            Presentations.UpdateSnapshot({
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
        Presentations.HandleResult({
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
    end
end

if Events and Events.OnServerCommand
    and type(Events.OnServerCommand.Add) == "function"
then
    Events.OnServerCommand.Add(onServerCommand)
end

-- Register ONE unified Core ActorInteraction client opener for ALL DynamicTrading
-- traders (DTAbstract + DTLive, live + abstract, READY + AWAY) so radio hails
-- open the exact same Core device-anchored inline UI with zero provider branching.
local okIXClient, CoreInteraction = pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")
if okIXClient and type(CoreInteraction) == "table"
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
            local Conv = DTCommon and DTCommon.TraderConversation
                or (pcall(require, "DTCommon/DTCommon_TraderConversation") and DTCommon.TraderConversation)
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

pcall(require, "DTCommon/DTCommon_IncomingCalls")

-- Register merchant-flavored danger heads-up lines on Core's shared DangerGuard
-- so DTAbstract and DTLive traders warn in-character during approaching threats.
local okDG, CoreDangerGuard = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversationDangerGuard")
if okDG and type(CoreDangerGuard) == "table"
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
