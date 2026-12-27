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

local REFUSAL_LINES = {
    time_waster_cooldown = "Last time you dragged my crew out there for nothing. Find us in town if you actually want to trade.",
    time_waster_distrust = "Word on the road says you waste traders' time. I'm not pulling off our route for you.",
    hostile = "Not a chance. Keep your distance.",
    low_trust = "Don't know you well enough to walk off the highway into your yard. Catch us in town.",
    too_far = "You're way too far off our road right now. Hail us again when we're closer.",
    busy_other_player = "Already on a run for another buyer right now - hail me again once I wrap this up.",
    already_en_route = "Already heading your way - sit tight and check your map.",
}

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
        text = (Lines and type(Lines.RendezvousRefuse) == "function")
            and Lines.RendezvousRefuse(reason, rel, traderID .. ":refuse:" .. reason)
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
        if type(session.queueMessage) == "function" then
            session:queueMessage("npc", { text = text, fallback = text })
        elseif type(session.append) == "function" then
            session:append("npc", text)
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
        local actorID = rec and rec.ca and rec.ca.actorID or nil
        local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
        if actorID and swClient then
            if type(swClient.AddTracked) == "function" then
                swClient.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
            elseif type(swClient.SetTracked) == "function" then
                swClient.SetTracked(actorID)
            end
        end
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
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text })
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text)
        end
        if type(host.markDirty) == "function" then
            host:markDirty()
        end
    end
    return accepted, text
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
                local reasonText = (tostring(args.reason or "") == "access_denied" or tostring(args.reason or "") == "merchant_not_present")
                    and "Step a little closer if you want to look through my packs."
                    or ("Can't open trade right now (" .. tostring(args.reason or "unavailable"):gsub("_", " ") .. ").")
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

return Client
