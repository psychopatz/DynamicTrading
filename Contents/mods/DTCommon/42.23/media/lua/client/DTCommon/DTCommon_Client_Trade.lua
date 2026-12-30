-- Client outbound requests and deal-haggle response handling for DTCommon.Client.

DTCommon = DTCommon or {}

local M = {}
local SNAPSHOT_REQUEST_DEDUPE_MS = 500

local function getClient()
    DTCommon.Client = DTCommon.Client or {}
    return DTCommon.Client
end

local function internal()
    local Client = getClient()
    return Client.Internal or {}
end

function M.RequestSnapshot(traderID, options)
    local Client = getClient()
    local I = internal()
    local current = I.player()
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    local transport = I.resolveTransport()
    if traderID == "" or not current or not transport or not transport.CanSendToAuthority(DTCommon.MOD_ID, "RequestTrader") then
        I.log("WARN", "snapshot_request_rejected trader=" .. traderID)
        return false, "client_transport_unavailable"
    end
    local now = I.nowMs()
    local prevAt = tonumber(Client.InFlightSnapshotAt[traderID])
    if options.force ~= true and now and prevAt and now >= prevAt
        and (now - prevAt) < SNAPSHOT_REQUEST_DEDUPE_MS
    then
        return true, "snapshot_request_in_flight"
    end
    if now then Client.InFlightSnapshotAt[traderID] = now end
    I.log("INFO", "snapshot_request trader=" .. traderID)
    I.sendToAuthority("RequestTrader", {
        traderID = traderID,
        mode = options.accessMode or options.mode,
        npcID = options.npcID,
        actorID = options.actorID,
        provider = options.provider,
    }, current, DTCommon.MOD_ID)
    return true
end

function M.OpenTrader(traderID, options)
    local Client = getClient()
    local I = internal()
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    if traderID == "" then return false, "trader_id_required" end
    I.log("INFO", "open_trader trader=" .. traderID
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
        I.log("WARN", "open_trader_unsupported_mode trader=" .. traderID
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

function M.OpenSnapshot(traderID, snapshot)
    local Client = getClient()
    local I = internal()
    local Presentations = I.getPresentations()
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
            I.log("INFO", "trade_presentation_opened trader=" .. traderID)
            return true
        end
    end
    I.log("WARN", "trade_window_missing trader=" .. traderID)
    return false
end

function M.SubmitTrade(traderID, operation, fullType, quantity)
    local Client = getClient()
    local I = internal()
    local current = I.player()
    local snapshot = Client.Snapshots[tostring(traderID or "")]
    local transport = I.resolveTransport()
    if not current or not snapshot or not transport or not transport.CanSendToAuthority(DTCommon.MOD_ID, "TradeRequest") then
        return false, "trade_transport_unavailable"
    end
    Client.RequestSerial = Client.RequestSerial + 1
    local access = Client.AccessContext[tostring(traderID or "")] or {}
    I.log("INFO", "trade_request trader=" .. tostring(traderID)
        .. " request=" .. tostring(Client.RequestSerial)
        .. " operation=" .. tostring(operation)
        .. " item=" .. tostring(fullType)
        .. " quantity=" .. tostring(quantity))
    I.sendToAuthority("TradeRequest", {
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
    }, current, DTCommon.MOD_ID)
    return true
end

function M.SubmitTradeBasket(traderID, buyRows, sellRows, opts)
    local Client = getClient()
    local I = internal()
    local current = I.player()
    local snapshot = Client.Snapshots[tostring(traderID or "")]
    local transport = I.resolveTransport()
    if not current or not snapshot or not transport or not transport.CanSendToAuthority(DTCommon.MOD_ID, "TradeBasketRequest") then
        return false, "trade_transport_unavailable"
    end
    opts = type(opts) == "table" and opts or {}
    Client.RequestSerial = Client.RequestSerial + 1
    local access = Client.AccessContext[tostring(traderID or "")] or {}
    I.log("INFO", "trade_basket_request trader=" .. tostring(traderID)
        .. " request=" .. tostring(Client.RequestSerial)
        .. " buy=" .. tostring(#(buyRows or {}))
        .. " sell=" .. tostring(#(sellRows or {})))
    I.sendToAuthority("TradeBasketRequest", {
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
    }, current, DTCommon.MOD_ID)
    return true
end

function M.RequestRendezvousQuote(traderID)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("QuoteRendezvous", { traderID = traderID }, current) then
        return false, "quote_request_unavailable"
    end
    return true
end

function M.RequestRouteToPlayer(traderID)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("RouteToPlayer", { traderID = traderID }, current) then
        return false, "route_request_unavailable"
    end
    return true
end

function M.CancelRendezvous(traderID)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("CancelRendezvous", { traderID = traderID }, current) then
        return false, "cancel_request_unavailable"
    end
    return true
end

function M.SubmitHaggleOffer(traderID, spec)
    local Client = getClient()
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    spec = type(spec) == "table" and spec or {}
    local access = Client.AccessContext[traderID] or {}
    if traderID == "" or not I.sendToAuthority("HaggleDealOffer", {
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
        argumentTag = spec.argumentTag,
        wantedArgument = spec.wantedArgument == true,
        bulkArgument = spec.bulkArgument == true,
        conditionPushback = spec.conditionPushback == true,
        mode = access.accessMode or access.mode or "nearby",
        actorID = access.actorID or access.npcID,
    }, current) then
        return false, "haggle_unavailable"
    end
    return true
end

function M.AcceptHaggleCounter(traderID)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("HaggleAcceptCounter", { traderID = traderID }, current) then
        return false, "haggle_unavailable"
    end
    return true
end

function M.HandleHaggleDealResult(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local host = I.activeConversationHost()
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

function M.SubmitRendezvousBid(traderID, spec)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    spec = type(spec) == "table" and spec or {}
    if traderID == "" or not I.sendToAuthority("SubmitRendezvousBid", {
        traderID = traderID,
        bidAmount = tonumber(spec.bidAmount) or 0,
        useWantedItem = spec.useWantedItem == true,
        wantedItemSelector = spec.wantedItemSelector,
        wantedItemLabel = spec.wantedItemLabel,
    }, current) then
        return false, "bid_request_unavailable"
    end
    return true
end

function M.HaggleRendezvousBid(traderID, offerAmount, requestedDiscount)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("HaggleRendezvousBid", {
        traderID = traderID,
        offerAmount = tonumber(offerAmount),
        requestedDiscount = tonumber(requestedDiscount) or 0.15,
    }, current) then
        return false, "bid_haggle_unavailable"
    end
    return true
end

function M.DeclineRendezvousOutbid(traderID)
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    if traderID == "" or not I.sendToAuthority("DeclineRendezvousOutbid", { traderID = traderID }, current) then
        return false, "decline_unavailable"
    end
    return true
end

function M.SettleRendezvousFee(traderID, opts)
    local Client = getClient()
    local I = internal()
    local current = I.player()
    traderID = tostring(traderID or "")
    opts = type(opts) == "table" and opts or {}
    local access = Client.AccessContext[traderID] or {}
    if traderID == "" or not I.sendToAuthority("SettleRendezvousFee", {
        traderID = traderID,
        reneged = opts.reneged == true,
        mode = opts.mode or access.accessMode or access.mode or "nearby",
        actorID = opts.actorID or access.actorID or access.npcID,
    }, current) then
        return false, "settle_unavailable"
    end
    return true
end

return M
