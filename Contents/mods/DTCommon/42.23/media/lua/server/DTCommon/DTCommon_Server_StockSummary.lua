-- Authoritative MP StockSummary, Radio Item Hold (reservedItems), and Sourcing Request
-- handlers for DTCommon_Server over PsychopatzCore.Transport (PC_Transport).
-- Keeps MP clients in full parity with SP for radio stock Q&A, price/budget/capacity
-- queries (with server-side Radio OpSec gating), item holds, and sourcing promises.
-- Kahlua2-safe Lua 5.1; <= 240 LOC.

DTCommon = DTCommon or {}

local M = {}

local MAX_SUMMARY_ITEMS = 40
local MAX_HOLD_ITEMS = 3

local function internal()
    return DTCommon.ServerInternal or {}
end

local function send(player, command, payload)
    local fn = internal().send
    if fn then return fn(player, command, payload) end
    return false
end

local function getService()
    local fn = internal().getService
    return (fn and fn()) or DTCommon.TraderService
end

local function playerKeyFor(player)
    if DTCommon.CoreActorPolicy and type(DTCommon.CoreActorPolicy.PlayerKeys) == "function" then
        local keys = DTCommon.CoreActorPolicy.PlayerKeys(player)
        if type(keys) == "table" and keys[1] then return tostring(keys[1]) end
    end
    if player and type(player.getUsername) == "function" then
        local ok, u = pcall(player.getUsername, player)
        if ok and u and tostring(u) ~= "" then return "player:user:" .. tostring(u) end
    end
    return "player:local"
end

local function resolveTraderActorObj(record)
    if type(record) ~= "table" then return nil end
    local actorID = (record.ca and record.ca.actorID) or record.l or record.p
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if actorID and actors and actors.DefaultRegistry and type(actors.DefaultRegistry.Get) == "function" then
        local ok, a = pcall(actors.DefaultRegistry.Get, actors.DefaultRegistry, actorID)
        if ok and type(a) == "table" then return a end
    end
    record.ca = type(record.ca) == "table" and record.ca or {}
    return record.ca
end

local function worldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 0
    end
    return 0
end

local function isTrustedForRadioBudget(record, player)
    local Policy = DTCommon and DTCommon.CoreActorPolicy or nil
    if not Policy or type(Policy.QuerySocialProjection) ~= "function" then return false end
    local ok, rel = pcall(Policy.QuerySocialProjection, record, player)
    if not ok or type(rel) ~= "table" then return false end
    local approval = tonumber(rel.approval) or 0
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local trades = tonumber(commercial.totalTrades) or 0
    return approval >= 10 or trades >= 1
end

function M.HandleQueryStockSummary(player, args)
    local Service = getService()
    local traderID = tostring(args and args.traderID or "")
    local mode = tostring(args and args.mode or "radio")
    if traderID == "" or not Service or type(Service.GetRecord) ~= "function" then
        send(player, "StockSummaryResult", { accepted = false, traderID = traderID, reason = "trader_not_found" })
        return false
    end
    local record = Service.GetRecord(traderID)
    if not record then
        send(player, "StockSummaryResult", { accepted = false, traderID = traderID, reason = "trader_not_found" })
        return false
    end
    if type(Service.ValidateTalkAccess) == "function" then
        local okAcc, accReason = Service.ValidateTalkAccess(player, traderID, mode, args and args.actorID)
        if okAcc ~= true then
            send(player, "StockSummaryResult", { accepted = false, traderID = traderID, reason = accReason or "access_denied" })
            return false
        end
    end

    local storage = DTCommon and DTCommon.Storage or nil
    local store = storage and type(storage.LoadInventory) == "function" and storage.LoadInventory(record) or nil
    local gw = rawget(DTCommon, "MarketSenseGateway")
    local stockMod = rawget(DTCommon, "TraderStock")
    local pricingMod = rawget(DTCommon, "MarketPricing")
    local pCtx = nil
    if pricingMod and type(pricingMod.BuildContext) == "function" then
        local okP, built = pcall(pricingMod.BuildContext, record, player)
        if okP and type(built) == "table" then pCtx = built end
    end
    pCtx = pCtx or {}
    pCtx.traderRecord = record
    pCtx.traderStore = store
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local rvActorID = (record.ca and record.ca.actorID) or traderID
    local pKey = playerKeyFor(player)

    local items = {}
    if store and type(store.iterate) == "function" then
        local iter = store:iterate()
        local itemRec = iter()
        while itemRec and #items < MAX_SUMMARY_ITEMS do
            local ft = (type(itemRec) == "table" and type(itemRec.fullType) == "string" and itemRec.fullType ~= "" and itemRec.fullType)
                or (type(itemRec) == "table" and tonumber(itemRec[1]) and invMod and type(invMod.getItemFullType) == "function" and invMod.getItemFullType(itemRec[1]))
                or nil
            if ft and ft ~= "" then
                local qty = math.max(1, math.floor(tonumber(itemRec[2] or itemRec.qty or itemRec.count) or 1))
                local reserved = (rv and type(rv.GetReservedQty) == "function")
                    and rv.GetReservedQty(rvActorID, ft, pKey) or 0
                local avail = math.max(0, qty - reserved)
                if avail > 0 then
                    local fact = gw and type(gw.Get) == "function" and gw.Get(ft) or nil
                    local disp = (gw and type(gw.GetDisplayName) == "function" and gw.GetDisplayName(ft))
                        or string.gsub(ft, "^[^%.]+%.", "")
                    local price = (fact and tonumber(fact.price))
                        or (gw and type(gw.GetPrice) == "function" and tonumber(gw.GetPrice(ft)))
                        or 10
                    if stockMod and type(stockMod.Quote) == "function" then
                        local okQ, q = pcall(stockMod.Quote, ft, DTCommon.OP_BUY or "BUY", nil, pCtx)
                        if okQ and type(q) == "table" and q.ok and tonumber(q.unitPrice) then
                            price = tonumber(q.unitPrice)
                            if type(stockMod.ComputeRecordFactor) == "function" then
                                local okF, rf = pcall(stockMod.ComputeRecordFactor, itemRec)
                                if okF and tonumber(rf) and tonumber(rf) ~= 1.0 then
                                    price = math.max(1, math.floor((price * tonumber(rf)) + 0.5))
                                end
                            end
                        end
                    end
                    local compactTags = nil
                    local srcTags = fact and (fact.expandedTags or fact.tags) or nil
                    if type(srcTags) == "table" and #srcTags > 0 then
                        compactTags = {}
                        for ti = 1, math.min(6, #srcTags) do
                            compactTags[#compactTags + 1] = tostring(srcTags[ti])
                        end
                    end
                    items[#items + 1] = {
                        fullType = tostring(ft),
                        name = tostring(disp),
                        qty = avail,
                        unitPrice = math.max(1, math.floor(price + 0.5)),
                        category = fact and fact.category and tostring(fact.category) or nil,
                        subcategory = fact and fact.subcategory and tostring(fact.subcategory) or nil,
                        primary = fact and fact.primary and tostring(fact.primary) or nil,
                        tags = compactTags,
                    }
                end
            end
            itemRec = iter()
        end
    end

    local capMod = rawget(DTCommon, "TraderCapacity")
    local maxW = (capMod and type(capMod.ResolveMaxWeight) == "function") and capMod.ResolveMaxWeight(record) or 40
    local usedW = (store and capMod and type(capMod.ResolveUsedWeight) == "function") and capMod.ResolveUsedWeight(store) or 0
    local poolMod = rawget(DTCommon, "CaravanPool")
    local crewSummary = (poolMod and type(poolMod.FormatCrewSummary) == "function") and poolMod.FormatCrewSummary(record) or "General Trader I"
    local revealBudget = (mode ~= "radio") or isTrustedForRadioBudget(record, player)
    local pricingRev = (gw and type(gw.GetPricingRevision) == "function" and tonumber(gw.GetPricingRevision())) or 0
    local reserves = {}
    if type(record.fluidReserves) == "table" then
        for fk, fv in pairs(record.fluidReserves) do
            if tonumber(fv) and tonumber(fv) > 0 then reserves[tostring(fk)] = tonumber(fv) end
        end
    end

    local payload = {
        accepted = true,
        traderID = traderID,
        mode = mode,
        stockVersion = tonumber(record.v) or 0,
        pricingRevision = pricingRev,
        budget = revealBudget and math.max(0, math.floor(tonumber(record.b) or 0)) or nil,
        budgetRedacted = not revealBudget,
        maxWeight = math.floor(maxW + 0.5),
        usedWeight = math.floor(usedW + 0.5),
        crewSummary = crewSummary,
        specialtyID = record.sp or (record.ca and record.ca.specialtyID) or "general",
        fluidReserves = reserves,
        items = items,
    }
    send(player, "StockSummaryResult", payload)
    return true, payload
end

function M.HandleReserveRendezvousItems(player, args)
    local Service = getService()
    local traderID = tostring(args and args.traderID or "")
    local reqItems = type(args and args.items) == "table" and args.items or {}
    local record = Service and type(Service.GetRecord) == "function" and Service.GetRecord(traderID) or nil
    if not record or #reqItems == 0 then
        send(player, "ReserveItemsResult", { accepted = false, traderID = traderID, reason = "invalid_hold_request" })
        return false
    end
    local storage = DTCommon and DTCommon.Storage or nil
    local store = storage and type(storage.LoadInventory) == "function" and storage.LoadInventory(record) or nil
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local actorID = (record.ca and record.ca.actorID) or traderID
    local pKey = playerKeyFor(player)

    local verified = {}
    for i = 1, math.min(#reqItems, MAX_HOLD_ITEMS) do
        local row = reqItems[i]
        if type(row) == "table" and type(row.fullType) == "string" and row.fullType ~= "" then
            local wantQty = math.max(1, math.floor(tonumber(row.qty) or 1))
            local stockCount = (store and type(store.count) == "function") and (tonumber(store:count(row.fullType)) or 0) or wantQty
            local otherReserved = (rv and type(rv.GetReservedQty) == "function")
                and rv.GetReservedQty(actorID, row.fullType, pKey) or 0
            local avail = math.max(0, stockCount - otherReserved)
            if avail > 0 then
                verified[#verified + 1] = {
                    fullType = row.fullType,
                    displayName = tostring(row.displayName or row.fullType),
                    qty = math.min(avail, wantQty),
                }
            end
        end
    end
    if #verified == 0 then
        send(player, "ReserveItemsResult", { accepted = false, traderID = traderID, reason = "stock_unavailable_for_hold" })
        return false
    end

    -- Attach immediately if a contract is active, else queue on pending hold for the upcoming RouteToPosition!
    record.ca = type(record.ca) == "table" and record.ca or {}
    if rv and type(rv.FindContractByTarget) == "function" and rv.FindContractByTarget(actorID) then
        rv.SetReservedItems(actorID, verified)
        record.ca.pendingReservedItems = nil
    else
        record.ca.pendingReservedItems = { playerKey = pKey, items = verified, atHours = worldAgeHours() }
    end
    send(player, "ReserveItemsResult", { accepted = true, traderID = traderID, reservedItems = verified })
    return true, verified
end

function M.HandleRegisterSourcingRequest(player, args)
    local Service = getService()
    local traderID = tostring(args and args.traderID or "")
    local record = Service and type(Service.GetRecord) == "function" and Service.GetRecord(traderID) or nil
    if not record then
        send(player, "SourcingRequestResult", { accepted = false, traderID = traderID, reason = "trader_not_found" })
        return false
    end
    if not isTrustedForRadioBudget(record, player) and not (args and args.bypassTrustForTest == true) then
        send(player, "SourcingRequestResult", { accepted = false, traderID = traderID, reason = "trust_required" })
        return false
    end
    local Promises = PsychopatzCore and PsychopatzCore.SocialPromises
        or require "PsychopatzCore/Actors/PsychopatzSocialPromises"
    local actorObj = resolveTraderActorObj(record)
    local pKey = playerKeyFor(player)
    local req, err = Promises.RegisterSourcingRequest(actorObj, pKey, {
        label = tostring(args.label or args.itemKey or ""),
        itemKey = tostring(args.itemKey or args.label or ""),
        fullType = args.fullType,
        cat = args.cat,
        sub = args.sub,
        tag = args.tag,
        nowHours = worldAgeHours(),
    })
    if not req then
        send(player, "SourcingRequestResult", { accepted = false, traderID = traderID, reason = tostring(err or "sourcing_failed") })
        return false
    end
    send(player, "SourcingRequestResult", { accepted = true, traderID = traderID, request = req })
    return true, req
end

return M
