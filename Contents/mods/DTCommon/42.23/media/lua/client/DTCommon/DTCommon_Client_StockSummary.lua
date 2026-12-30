-- Client outbound requests and response handlers for MP StockSummary,
-- Radio Item Holds (reservedItems), and Sourcing Requests ("keep an eye out").
-- Keeps MP clients in full parity with SP without opening the full TradeWindow.
-- Kahlua2-safe Lua 5.1; <= 160 LOC.

DTCommon = DTCommon or {}

local M = {}
local SUMMARY_DEDUPE_MS = 2500

local function getClient()
    DTCommon.Client = DTCommon.Client or {}
    return DTCommon.Client
end

local function internal()
    local Client = getClient()
    return Client.Internal or {}
end

function M.RequestStockSummary(traderID, options)
    local Client = getClient()
    local I = internal()
    local current = I.player and I.player() or nil
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    if traderID == "" or not current then
        return false, "stock_summary_unavailable"
    end
    Client.StockSummaries = Client.StockSummaries or {}
    Client.InFlightSummaryAt = Client.InFlightSummaryAt or {}
    local now = I.nowMs and I.nowMs() or nil
    local prevAt = tonumber(Client.InFlightSummaryAt[traderID])
    local existing = Client.StockSummaries[traderID]
    local mode = tostring(options.mode or "radio")
    if options.force ~= true and now and prevAt and now >= prevAt
        and (now - prevAt) < SUMMARY_DEDUPE_MS
        and type(existing) == "table" and existing.mode == mode
    then
        return true, "stock_summary_cached"
    end
    if now then Client.InFlightSummaryAt[traderID] = now end
    local ok = I.sendToAuthority and I.sendToAuthority("QueryStockSummary", {
        traderID = traderID,
        mode = mode,
        actorID = options.actorID,
    }, current, DTCommon.MOD_ID) or false
    if not ok then
        Client.InFlightSummaryAt[traderID] = nil
        return false, "stock_summary_transport_unavailable"
    end
    return true
end

function M.HandleStockSummaryResult(args)
    local Client = getClient()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    if traderID == "" then return false end
    Client.StockSummaries = Client.StockSummaries or {}
    Client.InFlightSummaryAt = Client.InFlightSummaryAt or {}
    Client.InFlightSummaryAt[traderID] = nil
    if args.accepted == true then
        Client.StockSummaries[traderID] = args
        return true
    end
    return false
end

function M.ReserveRendezvousItems(traderID, items, options)
    local I = internal()
    local current = I.player and I.player() or nil
    traderID = tostring(traderID or "")
    options = type(options) == "table" and options or {}
    if traderID == "" or type(items) ~= "table" or #items == 0 or not current then
        return false, "reserve_items_invalid"
    end
    local ok = I.sendToAuthority and I.sendToAuthority("ReserveRendezvousItems", {
        traderID = traderID,
        items = items,
        mode = options.mode or "radio",
        actorID = options.actorID,
    }, current, DTCommon.MOD_ID) or false
    if not ok then return false, "reserve_transport_unavailable" end
    return true
end

function M.HandleReserveItemsResult(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    if traderID == "" then return false end
    Client.LastReserveResult = Client.LastReserveResult or {}
    Client.LastReserveResult[traderID] = args
    if args.accepted ~= true then
        local host = I.activeConversationHost and I.activeConversationHost() or nil
        if host and host.session then
            local msg = "Couldn't lock that item hold in - someone might've just grabbed it."
            if type(host.session.queueMessage) == "function" then
                host.session:queueMessage("npc", { text = msg, fallback = msg })
            elseif type(host.session.append) == "function" then
                host.session:append("npc", msg)
            end
        end
    end
    return args.accepted == true
end

function M.RegisterSourcingRequest(traderID, spec)
    local I = internal()
    local current = I.player and I.player() or nil
    traderID = tostring(traderID or "")
    spec = type(spec) == "table" and spec or {}
    if traderID == "" or not current then
        return false, "sourcing_unavailable"
    end
    local ok = I.sendToAuthority and I.sendToAuthority("RegisterSourcingRequest", {
        traderID = traderID,
        label = spec.label,
        itemKey = spec.itemKey,
        fullType = spec.fullType,
        cat = spec.cat,
        sub = spec.sub,
        tag = spec.tag,
        bypassTrustForTest = spec.bypassTrustForTest == true,
    }, current, DTCommon.MOD_ID) or false
    if not ok then return false, "sourcing_transport_unavailable" end
    return true
end

function M.HandleSourcingRequestResult(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    if traderID == "" then return false end
    Client.LastSourcingResult = Client.LastSourcingResult or {}
    Client.LastSourcingResult[traderID] = args
    if args.accepted ~= true then
        local host = I.activeConversationHost and I.activeConversationHost() or nil
        if host and host.session then
            local reason = tostring(args.reason or "")
            local msg = (reason == "sourcing_slot_busy")
                and "Already tracking down a special request for another buyer - catch me after my next stop."
                or ((reason == "trust_required")
                    and "Do an honest trade with me first, then I'll take special sourcing requests."
                    or "Couldn't log that sourcing request right now.")
            if type(host.session.queueMessage) == "function" then
                host.session:queueMessage("npc", { text = msg, fallback = msg })
            elseif type(host.session.append) == "function" then
                host.session:append("npc", msg)
            end
        end
    end
    return args.accepted == true
end

return M
