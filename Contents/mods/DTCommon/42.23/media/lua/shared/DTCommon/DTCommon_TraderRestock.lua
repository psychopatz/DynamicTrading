-- Living partial stock rotation and trader cash <-> settlement treasury lifecycle.
-- Replaces dead static policy.restock.items with organic turnover, perishable
-- expiration, surplus-biased StockGenerator refills, and treasury reconciliation.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderRestock = DTCommon.TraderRestock or {}

local Restock = DTCommon.TraderRestock

Restock.VERSION = 1
Restock.DEFAULT_INTERVAL_HOURS = 48
Restock.STALE_TRIM_RATIO = 0.40

local function hasBit(flags, bit)
    if type(flags) ~= "number" or flags <= 0 then return false end
    return (math.floor(flags / bit) % 2) == 1
end

local function isSpoiledRecord(itemRecord)
    if type(itemRecord) ~= "table" then return false end
    local flags = tonumber(itemRecord[3]) or 0
    local state = type(itemRecord[5]) == "table" and itemRecord[5] or nil
    if not state then return false end
    if hasBit(flags, 32) and state.rotten == true then return true end
    return false
end

local function resolveTargetBudget(record, market)
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    if wealthMod and type(wealthMod.Evaluate) == "function" and type(record) == "table" then
        local snap = wealthMod.Evaluate(record)
        if snap and tonumber(snap.targetCash) and snap.targetCash > 0 and (snap.totalWP or 0) > 0 then
            return math.max(200, math.floor(snap.targetCash / 10 + 0.5) * 10)
        end
    end
    if type(record) == "table" and tonumber(record.tb) and tonumber(record.tb) > 0 then
        return math.floor(tonumber(record.tb))
    end
    local archetypes = rawget(DTCommon, "TraderArchetypes")
    local specID = record and (record.sp or (record.ca and record.ca.specialtyID)) or nil
    local spec = archetypes and specID and type(archetypes.Get) == "function"
        and archetypes.Get(specID) or nil
    if archetypes and type(archetypes.DeriveBudget) == "function" then
        local worldRole = record and record.ca and record.ca.worldRole or nil
        local derived = archetypes.DeriveBudget(
            record and (record.id or record.n) or "trader",
            spec,
            market and market.profileID or "default",
            { worldRole = worldRole }
        )
        return math.max(100, math.floor(derived / 10 + 0.5) * 10)
    end
    return 1000
end

-- Settle / replenish trader cash (`record.b`) against `settlement.treasury`.
-- Never drives either cash pool below zero; barter always works even at $0.
function Restock.ReconcileCash(record, settlementID, options)
    if type(record) ~= "table" or not settlementID then return 0, false end
    local mSvc = rawget(DTCommon, "SettlementMarket")
    if not mSvc or type(mSvc.Get) ~= "function" or type(mSvc.Commit) ~= "function" then
        return 0, false
    end
    local market = mSvc.Get(settlementID)
    if not market then return 0, false end
    local target = resolveTargetBudget(record, market)
    local curBudget = math.max(0, math.floor(tonumber(record.b) or 0))
    local treasury = math.max(0, math.floor(tonumber(market.treasury) or 0))
    local delta = 0

    if curBudget < target and treasury > 0 then
        -- Top up trader cash from settlement treasury (capped at available funds)
        delta = math.min(target - curBudget, treasury)
        record.b = curBudget + delta
        treasury = treasury - delta
    elseif curBudget > math.floor(target * 1.5) then
        -- Remit excess profit above 150% target back to settlement treasury
        local excess = curBudget - math.floor(target * 1.5)
        delta = -excess
        record.b = curBudget - excess
        treasury = treasury + excess
    else
        return 0, false
    end

    market.treasury = treasury
    if type(options) == "table" and tonumber(options.now) then
        market.lastUpdateAt = math.max(market.lastUpdateAt or 0, tonumber(options.now))
    end
    mSvc.Commit(settlementID, market, market.revision)
    record.tb = target
    return delta, true
end

function Restock.Run(record, stock, options)
    options = type(options) == "table" and options or {}
    if options.authority ~= "server" then
        return nil, "server_authority_required"
    end
    if type(record) ~= "table" or not stock then
        return nil, "stock_unavailable"
    end
    local settlementID = options.settlementID or options.communityID
        or (record.ca and (record.ca.currentSettlementID or record.ca.homeSettlementID))
    local now = tonumber(options.now) or 0
    local restockMeta = (record.ca and type(record.ca.restock) == "table") and record.ca.restock or {}
    local interval = math.max(12, tonumber(restockMeta.intervalHours) or Restock.DEFAULT_INTERVAL_HOURS)
    local nextAt = tonumber(restockMeta.nextAt) or 0
    if not options.force and now < nextAt then
        return nil, "restock_not_due"
    end

    -- 1. Expire spoiled perishables (cold storage shields perishables) & trim stale slots
    --    while preserving recently player-sold items for organic SP/MP stock persistence.
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    local poolMod = rawget(DTCommon, "CaravanPool")
    local wealthState = (wealthMod and type(wealthMod.Ensure) == "function") and wealthMod.Ensure(record) or nil
    local wealthSnap = (wealthMod and type(wealthMod.Evaluate) == "function") and wealthMod.Evaluate(record, { store = stock }) or nil
    local caravanPool = (poolMod and type(poolMod.Resolve) == "function") and poolMod.Resolve(record, { settlementID = settlementID }) or nil
    local hasColdStorage = wealthState ~= nil and wealthState.coldStorage == true
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    local removedSpoiled = 0
    local trimmedStale = 0
    local protectedSold = 0
    local canRemove = type(stock.removeRecord) == "function" or type(stock.remove) == "function"
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local rvActorID = (record.ca and record.ca.actorID) or record.id
    local function isReservedItem(ft)
        if not ft or ft == "" then return false end
        if rvActorID and rv and type(rv.IsItemReserved) == "function" and rv.IsItemReserved(rvActorID, ft) then
            return true
        end
        if type(record.ca) == "table" and type(record.ca.pendingReservedItems) == "table" then
            for _, h in ipairs(record.ca.pendingReservedItems.items or {}) do
                if type(h) == "table" and h.fullType == ft then return true end
            end
        end
        return false
    end
    if type(stock.iterate) == "function" and canRemove then
        local toDrop = {}
        local trimmable = {}
        local iter = stock:iterate()
        local rec = iter()
        while rec do
            local recFt = nil
            if type(stock.resolveFullType) == "function" then
                recFt = stock:resolveFullType(rec)
            elseif type(rec) == "table" and type(rec.fullType) == "string" and rec.fullType ~= "" then
                recFt = rec.fullType
            elseif type(rec) == "table" and tonumber(rec[1]) and invMod and type(invMod.getItemFullType) == "function" then
                recFt = invMod.getItemFullType(rec[1])
            end
            local recQty = (type(rec) == "table" and math.max(1, math.floor(tonumber(rec[2] or rec.quantity) or 1))) or 1
            if isSpoiledRecord(rec) and not hasColdStorage then
                toDrop[#toDrop + 1] = { rec = rec, ft = recFt, qty = recQty }
                removedSpoiled = removedSpoiled + 1
            elseif (recFt and wealthMod and type(wealthMod.IsPlayerSoldProtected) == "function"
                and wealthMod.IsPlayerSoldProtected(record, recFt))
                or isReservedItem(recFt)
            then
                protectedSold = protectedSold + 1
            else
                trimmable[#trimmable + 1] = { rec = rec, ft = recFt, qty = recQty }
            end
            rec = iter()
        end
        local trimCount = math.floor(#trimmable * Restock.STALE_TRIM_RATIO)
        for i = 1, trimCount do
            toDrop[#toDrop + 1] = trimmable[i]
            trimmedStale = trimmedStale + 1
        end
        for i = 1, #toDrop do
            local drop = toDrop[i]
            if type(stock.removeRecord) == "function" then
                pcall(stock.removeRecord, stock, drop.rec)
            elseif drop.ft and type(stock.remove) == "function" then
                pcall(stock.remove, stock, drop.ft, drop.qty)
            end
        end
    end

    -- 2. Top up guaranteedStock staples (restock ~= false) & refill dynamic shelves
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local market = settlementID and mSvc and type(mSvc.Get) == "function" and mSvc.Get(settlementID) or nil
    local generator = rawget(DTCommon, "StockGenerator")
    local stockMod = rawget(DTCommon, "TraderStock")
    local added = 0
    local restockCount = (tonumber(restockMeta.count) or 0) + 1
    if generator and stockMod and type(stockMod.EncodeItem) == "function"
        and type(stock.add) == "function"
    then
        local specID = record.sp or (record.ca and record.ca.specialtyID) or nil
        local seed = tostring(record.id or record.n or "trader") .. "|restock|" .. tostring(restockCount)
        local worldRole = record.ca and record.ca.worldRole or nil
        local maxWeight = tonumber(stock.maxWeight) or nil

        -- 2a. Top up guaranteed archetype staples to minQty
        if type(generator.ResolveGuaranteedStock) == "function" and specID then
            local gList = generator.ResolveGuaranteedStock({
                seed = seed .. "|g",
                specialty = specID,
                market = market,
                settlementProfileID = market and market.profileID or nil,
                restockOnly = true,
                maxWeight = maxWeight,
            }, stockMod.Price)
            for i = 1, #(gList or {}) do
                local g = gList[i]
                local currentQty = (type(stock.count) == "function")
                    and (tonumber(stock:count(g.fullType)) or 0) or 0
                local targetMin = math.max(1, math.floor(tonumber(g.minQty or g.quantity) or 1))
                if currentQty < targetMin then
                    local addQty = targetMin - currentQty
                    local encoded = stockMod.EncodeItem(g.fullType, addQty)
                    if encoded then
                        local ok = stock:add(encoded)
                        if ok ~= false then added = added + addQty end
                    end
                end
            end
        end

        -- 2b. Refill remaining slots via stratified StockGenerator
        if type(generator.GenerateCandidates) == "function" then
            local candidates = generator.GenerateCandidates({
                seed = seed,
                specialty = specID,
                caravanPool = caravanPool,
                prosperityBand = wealthSnap and wealthSnap.band or nil,
                market = market,
                settlementProfileID = market and market.profileID or nil,
                wealth = (wealthSnap and wealthSnap.prosperity) or (market and market.wealth) or 0.5,
                worldRole = worldRole,
                lastRouteProfile = wealthState and wealthState.lastRouteProfile or nil,
                secondaryBias = wealthState and wealthState.secondaryBias or nil,
                coldStorage = hasColdStorage,
                maxWeight = maxWeight,
                usedWeight = (type(stock.getWeight) == "function") and (tonumber(stock:getWeight()) or 0) or 0,
                itemCount = options.itemCount or (6 + ((wealthMod and type(wealthMod.ExtraSlots) == "function") and wealthMod.ExtraSlots(record) or 0)),
            }, stockMod.Price)
            for i = 1, #(candidates or {}) do
                local c = candidates[i]
                local encoded = stockMod.EncodeItem(c.fullType, c.quantity)
                if encoded then
                    local ok = stock:add(encoded)
                    if ok ~= false then added = added + (tonumber(c.quantity) or 1) end
                end
            end
        end
    end

    -- 3. Reconcile trader cash <-> settlement treasury and refresh WantedOrders
    local cashDelta = 0
    if settlementID then
        cashDelta = Restock.ReconcileCash(record, settlementID, { now = now })
        local wanted = rawget(DTCommon, "WantedOrders")
        if wanted and type(wanted.GenerateForSettlement) == "function" then
            pcall(wanted.GenerateForSettlement, settlementID, { now = now, commit = true })
        end
    end

    record.ca = record.ca or {}
    record.ca.restock = {
        intervalHours = interval,
        earnedOnly = restockMeta.earnedOnly ~= false,
        lastAt = now,
        nextAt = now + interval,
        count = restockCount,
    }
    local crewRecruited = nil
    if wealthMod and type(wealthMod.OnRestockCycle) == "function" then
        crewRecruited = wealthMod.OnRestockCycle(record, stock, {
            source = "restock",
            settlementID = settlementID,
            market = market,
            now = now,
        })
    end
    -- 4. Fulfill bounded SocialPromises sourcing request ("keep an eye out") if rolled
    local sourcingFound = nil
    local Promises = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_SocialPromises")
    if type(Promises) == "table" and type(Promises.GetSourcingRequest) == "function" then
        local actorObj = nil
        local actors = PsychopatzCore and PsychopatzCore.Actors or nil
        if rvActorID and actors and actors.DefaultRegistry and type(actors.DefaultRegistry.Get) == "function" then
            local okA, foundA = pcall(actors.DefaultRegistry.Get, actors.DefaultRegistry, rvActorID)
            if okA and type(foundA) == "table" then actorObj = foundA end
        end
        if not actorObj then
            record.ca = record.ca or {}
            actorObj = record.ca
        end
        local srcReq = Promises.GetSourcingRequest(actorObj, nil, now)
        if type(srcReq) == "table" and options.forceSourcingRoll ~= false then
            local rollHit = options.forceSourcingRoll == true
            if not rollHit then
                local hash = 0
                local sig = tostring(record.id or "tr") .. "|" .. tostring(restockCount) .. "|" .. tostring(srcReq.id or "")
                for ci = 1, #sig do hash = (hash * 31 + string.byte(sig, ci)) % 1000 end
                rollHit = (hash % 100) < 25
            end
            if rollHit then
                local foundFt = srcReq.fullType
                local foundLabel = srcReq.label or srcReq.itemKey or "supplies"
                local gw = rawget(DTCommon, "MarketSenseGateway")
                if not foundFt and gw and type(gw.ListAll) == "function" then
                    local all = gw.ListAll() or {}
                    for i = 1, #all do
                        local e = all[i]
                        local ft = e and e.fullType
                        if ft and ((srcReq.cat and e.category == srcReq.cat)
                            or (srcReq.itemKey and string.find(string.lower(tostring(ft) .. " " .. tostring(e.displayName or "")), srcReq.itemKey, 1, true)))
                        then
                            foundFt = ft
                            foundLabel = (gw.GetDisplayName and gw.GetDisplayName(ft)) or e.displayName or foundLabel
                            break
                        end
                    end
                end
                if foundFt and stockMod and type(stockMod.EncodeItem) == "function" and type(stock.add) == "function" then
                    local curCnt = (type(stock.count) == "function") and (tonumber(stock:count(foundFt)) or 0) or 0
                    if curCnt < 1 then
                        local enc = stockMod.EncodeItem(foundFt, 1)
                        if enc then stock:add(enc); added = added + 1 end
                    end
                    Promises.FulfillSourcingRequest(actorObj, srcReq.playerKey, {
                        nowHours = now, foundFullType = foundFt, foundLabel = foundLabel,
                    })
                    record.ca = record.ca or {}
                    record.ca.pendingReservedItems = {
                        playerKey = srcReq.playerKey,
                        items = { { fullType = foundFt, displayName = foundLabel, qty = 1 } },
                        atHours = now,
                    }
                    local Incoming = PC_Util.optionalRequire("PsychopatzCore/Radio/PC_RadioIncomingCall")
                    if type(Incoming) == "table" and type(Incoming.DispatchToPlayer) == "function" then
                        local tid = tostring(record.id or rvActorID or "")
                        local freqKhz = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
                            and DTCommon.RadioOS.GetFrequencyKhz(tid) or 0
                        Incoming.DispatchToPlayer(srcReq.playerKey, {
                            callType = "dt.sourcing_found",
                            dedupeKey = "dt.sourcing_found:" .. tostring(srcReq.id or tid),
                            actorID = tostring(rvActorID or tid),
                            targetID = tid,
                            callerLabel = "Unknown Trader",
                            subtitle = "SOURCING FOUND",
                            freqKhz = tonumber(freqKhz) or 0,
                            meta = {
                                traderID = tid,
                                itemFullType = foundFt,
                                itemLabel = foundLabel,
                                requestID = srcReq.id,
                            },
                        })
                    end
                    sourcingFound = { fullType = foundFt, label = foundLabel, playerKey = srcReq.playerKey }
                end
            end
        end
    end

    record.lastRestockAt = now
    record.ca.lastRestockAt = now
    if added > 0 and record.id then
        local adv = rawget(DTCommon, "TraderAdvertiser")
        if adv and type(adv.PublishRadioAd) == "function" then
            pcall(adv.PublishRadioAd, tostring(record.id), record, now)
        end
    end
    return {
        added = added,
        removedSpoiled = removedSpoiled,
        trimmedStale = trimmedStale,
        protectedSold = protectedSold,
        cashDelta = cashDelta,
        crewRecruited = crewRecruited,
        sourcingFound = sourcingFound,
        nextAt = record.ca.restock.nextAt,
        count = restockCount,
    }
end

return Restock
