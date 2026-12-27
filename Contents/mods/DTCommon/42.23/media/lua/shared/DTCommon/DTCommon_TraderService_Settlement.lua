-- Actor binding, settlement visits, restocking, settlement context mutators,
-- and post-trade world effects for DTCommon.TraderService. Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
local Service = DTCommon.TraderService or {}
DTCommon.TraderService = Service
local I = Service.Internal or {}

function Service.BindActor(traderID, actorID, definition)
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    if not actorID or tostring(actorID) == "" then
        return false, "core_actor_required"
    end
    local existing = I.Policy.Get(record)
    if existing.actorID and tostring(existing.actorID) ~= tostring(actorID) then
        return false, "core_actor_binding_conflict"
    end
    if existing.actorID and tostring(existing.actorID) == tostring(actorID) then
        if not existing.provider then
            existing.provider = "PsychopatzCore"
            existing.providerState = existing.providerState or "abstract"
            record.ca = existing
            I.Storage.Touch()
            I.Storage.Transmit()
        end
        return true
    end
    definition = type(definition) == "table" and definition or {}
    definition.provider = definition.provider or "PsychopatzCore"
    I.Policy.Bind(record, actorID, definition)
    I.Storage.Touch()
    I.Storage.Transmit()
    return true
end

function Service.SetProviderLease(traderID, lease)
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    lease = type(lease) == "table" and lease or nil
    if not lease then return false, "provider_lease_required" end
    local current = I.Policy.Get(record)
    if not current.actorID then return false, "core_actor_required" end
    if lease.actorID ~= nil and tostring(lease.actorID) ~= tostring(current.actorID) then
        return false, "core_actor_mismatch"
    end
    local incomingRevision = tonumber(lease.revision)
    if incomingRevision == nil or incomingRevision ~= math.floor(incomingRevision) then
        return false, "provider_revision_required"
    end
    incomingRevision = math.max(0, math.floor(incomingRevision))
    if incomingRevision < current.providerRevision then
        return false, "stale_provider_lease"
    end
    if incomingRevision == current.providerRevision then
        local same = tostring(lease.provider or "") == tostring(current.provider or "")
            and tostring(lease.state or "") == tostring(current.providerState or "")
            and tostring(lease.leaseID or "") == tostring(current.providerLeaseID or "")
            and tostring(lease.bodyID or lease.bodyId or "") == tostring(current.providerBodyID or "")
        if same then return true end
        return false, "stale_provider_lease"
    end
    local policy, reason = I.Policy.SetProviderLease(record, lease)
    if not policy then return false, reason end
    I.Storage.Touch()
    I.Storage.Transmit()
    return true
end

function Service.SetActorAvailability(traderID, available, reason)
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    I.Policy.SetAvailable(record, available, reason)
    record.s = available == true and DTCommon.STATUS_READY or DTCommon.STATUS_AWAY
    I.Storage.Touch()
    I.Storage.Transmit()
    return true
end

local function recoverSettlementMarket(settlementID, options)
    local marketService = DTCommon and DTCommon.SettlementMarket or nil
    if not marketService
        or type(marketService.Get) ~= "function"
        or type(marketService.Recover) ~= "function"
    then
        return true
    end
    local now = tonumber(options and options.now)
    if not now then return true end
    local current = marketService.Get(settlementID)
    if not current then return nil, "market_not_found" end
    if now <= (tonumber(current.lastUpdateAt) or 0) then return true end
    local recovered, reason = marketService.Recover(settlementID, nil, {
        now = now,
        recoveryRate = options and options.recoveryRate,
    })
    if not recovered then return nil, reason end
    return true
end

function Service.Restock(traderID, options)
    if not I.authority() then return nil, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return nil, "trader_not_found" end
    local store, reason = I.Storage.LoadInventory(record)
    if not store then return nil, reason end
    local result
    result, reason = I.Policy.Restock(record, store, options)
    if not result then return nil, reason end
    local saved
    saved, reason = I.Storage.SaveInventory(record, store)
    if not saved then return nil, reason end
    record.v = I.integer(record.v, 0) + 1
    I.getStock().SaveAndTransmit()
    return result
end

function Service.MarkSettlementVisit(traderID, options)
    if not I.authority() then return nil, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return nil, "trader_not_found" end
    local recovered, reason = recoverSettlementMarket(
        options and (options.settlementID or options.communityID), options)
    if not recovered then return nil, reason end
    local previousPolicy = I.Policy.Get(record)
    local previousStatus = record.s
    local policy
    policy, reason = I.Policy.MarkVisit(record, options)
    if not policy then return nil, reason end
    record.s = DTCommon.STATUS_READY
    local exchangeResult, restockResult
    if options and options.exchange == true then
        local exchange = DTCommon.SettlementExchange
        if not exchange or type(exchange.Execute) ~= "function" then
            record.ca = previousPolicy
            record.s = previousStatus
            return nil, "settlement_exchange_unavailable"
        end
        exchangeResult, reason = exchange.Execute(
            traderID, options.settlementID or options.communityID, options)
        if not exchangeResult then
            record.ca = previousPolicy
            record.s = previousStatus
            return nil, reason
        end
    elseif options and options.restock == true then
        restockResult, reason = Service.Restock(traderID, options)
        if not restockResult then return nil, reason end
        record.ca = I.Policy.Get(record)
    end
    I.Storage.Touch()
    I.Storage.Transmit()
    local producer = DTCommon and DTCommon.MarketEventProducer
    local sid = options and (options.settlementID or options.communityID)
    if producer and sid and type(producer.EvaluateSettlement) == "function" then
        pcall(producer.EvaluateSettlement, sid, options)
    end
    return {
        traderID = traderID,
        actorID = policy.actorID,
        visitCount = policy.visitCount,
        restock = restockResult,
        exchange = exchangeResult,
    }
end

function I.applyPostTradeEffects(traderID, record, player, requestID, pricingContext, buyRows, sellRows, buyTotal, sellTotal, netTotal, giftedShortfall)
    if pricingContext and pricingContext.settlementID then
        local marketSvc = rawget(DTCommon, "SettlementMarket")
        if marketSvc and type(marketSvc.ApplyTradeFlow) == "function" then
            local nowHours = 0
            local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
            if signals and type(signals.GetWorldAgeHours) == "function" then
                nowHours = tonumber(signals.GetWorldAgeHours()) or 0
            end
            local okFlow, _, flowChanged = pcall(
                marketSvc.ApplyTradeFlow, pricingContext.settlementID, buyRows, sellRows, { now = nowHours })
            if okFlow and flowChanged then
                local producer = rawget(DTCommon, "MarketEventProducer")
                if producer and type(producer.EvaluateSettlement) == "function" then
                    local actorHint = nil
                    if player and type(player.getUsername) == "function" then
                        local okName, uname = pcall(player.getUsername, player)
                        if okName and uname and tostring(uname) ~= "" then actorHint = tostring(uname) end
                    end
                    pcall(producer.EvaluateSettlement, pricingContext.settlementID, {
                        now = nowHours,
                        actorHint = actorHint,
                    })
                end
            end
        end
        -- Organic settlement growth from player trade volume & essential relief goods.
        if marketSvc and type(marketSvc.ApplyCommunityGrowth) == "function" then
            local gross = math.max(0, tonumber(buyTotal) or 0) + math.max(0, tonumber(sellTotal) or 0)
            local gateway = rawget(DTCommon, "MarketSenseGateway")
            local priceScale = (gateway and type(gateway.GetPriceScaleFactor) == "function")
                and (tonumber(gateway.GetPriceScaleFactor()) or 1.0) or 1.0
            if priceScale <= 0 then priceScale = 1.0 end
            local normGross = gross / priceScale
            local essentialUnits = 0
            local phSupplyMap = {}
            local phResFood, phResWater, phResSup = 0, 0, 0
            for i = 1, #(sellRows or {}) do
                local row = sellRows[i]
                local qty = math.max(0, math.floor(tonumber(row and row.quantity) or 0))
                if qty > 0 and row.fullType then
                    local fact = gateway and type(gateway.Get) == "function" and gateway.Get(row.fullType) or nil
                    local cat = fact and fact.category or nil
                    if cat == "Food" then
                        essentialUnits = essentialUnits + qty
                        phSupplyMap.food = (phSupplyMap.food or 0) + qty
                        phResFood = phResFood + qty * 2
                    elseif cat == "Liquid" then
                        essentialUnits = essentialUnits + qty
                        phResWater = phResWater + qty * 2
                    elseif cat == "Medical" then
                        essentialUnits = essentialUnits + qty
                        phSupplyMap.medicine = (phSupplyMap.medicine or 0) + qty
                        phResSup = phResSup + qty
                    elseif cat == "Building" or cat == "Resource" then
                        essentialUnits = essentialUnits + qty
                        phSupplyMap.materials = (phSupplyMap.materials or 0) + qty
                        phResSup = phResSup + qty
                    elseif cat == "Tool" then
                        essentialUnits = essentialUnits + qty
                        phSupplyMap.tools = (phSupplyMap.tools or 0) + qty
                        phResSup = phResSup + qty
                    elseif cat == "Weapon" then
                        phSupplyMap.ammunition = (phSupplyMap.ammunition or 0) + qty
                    end
                end
            end
            local isResident = record and record.ca and record.ca.worldRole == "resident"
            if normGross >= 40 or essentialUnits > 0 then
                local wGain = math.min(0.035, (normGross / 4500) + (essentialUnits * 0.0025))
                if not isResident then wGain = wGain * 0.5 end
                local tGain = math.floor(math.min(600, gross * (isResident and 0.12 or 0.05)))
                local nowH = 0
                local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
                if signals and type(signals.GetWorldAgeHours) == "function" then
                    nowH = tonumber(signals.GetWorldAgeHours()) or 0
                end
                pcall(marketSvc.ApplyCommunityGrowth, pricingContext.settlementID, {
                    source = "player_trade",
                    wealthDelta = wGain,
                    treasuryDelta = tGain,
                    now = nowH,
                })
            end
            -- Bi-directional feedback into Project Hoomans community supplies & starvation relief
            if essentialUnits > 0 and PNC and PNC.Communities then
                if type(PNC.Communities.AddSupply) == "function" then
                    for supCat, amt in pairs(phSupplyMap) do
                        pcall(PNC.Communities.AddSupply, pricingContext.settlementID, supCat, math.min(25, amt))
                    end
                end
                if type(PNC.Communities.Get) == "function" then
                    local okComm, comm = pcall(PNC.Communities.Get, pricingContext.settlementID)
                    if okComm and type(comm) == "table" and comm.status ~= "COLLAPSED" then
                        comm.resources = type(comm.resources) == "table" and comm.resources or {}
                        if phResFood > 0 then
                            comm.resources.food = (tonumber(comm.resources.food) or 0) + math.min(30, phResFood)
                        end
                        if phResWater > 0 then
                            comm.resources.water = (tonumber(comm.resources.water) or 0) + math.min(30, phResWater)
                        end
                        if phResSup > 0 then
                            comm.resources.supplies = (tonumber(comm.resources.supplies) or 0) + math.min(20, phResSup)
                        end
                        if (tonumber(comm.resources.food) or 0) >= 10
                            and (tonumber(comm.resources.water) or 0) >= 10
                            and (tonumber(comm.starvationHours) or 0) > 0
                        then
                            comm.starvationHours = math.max(0, (tonumber(comm.starvationHours) or 0) - 18)
                        end
                    end
                end
            end
        end
    end
    if #(sellRows or {}) > 0 then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local upkeep = sw and sw.ResourceUpkeep or nil
        local actorID = record and record.ca and record.ca.actorID or nil
        local worldReg = sw and type(sw.GetRuntimeRegistry) == "function" and sw.GetRuntimeRegistry() or nil
        if upkeep and type(upkeep.Replenish) == "function"
            and actorID and worldReg and type(worldReg.ListGroups) == "function"
        then
            local targetGroup = nil
            local wanted = tostring(actorID)
            for _, g in ipairs(worldReg:ListGroups() or {}) do
                if tostring(g.leaderActorID or "") == wanted then targetGroup = g; break end
                for _, mid in ipairs(g.memberActorIDs or {}) do
                    if tostring(mid) == wanted then targetGroup = g; break end
                end
                if targetGroup then break end
            end
            if targetGroup then
                local gateway = DTCommon and DTCommon.MarketSenseGateway or nil
                local replenished = false
                for _, row in ipairs(sellRows) do
                    local fact = gateway and type(gateway.Get) == "function" and gateway.Get(row.fullType) or nil
                    if fact and fact.category and upkeep.Replenish(targetGroup, fact.category, row.quantity, false) then
                        replenished = true
                    end
                end
                if replenished then
                    if type(worldReg.UpsertGroup) == "function" then
                        pcall(worldReg.UpsertGroup, worldReg, targetGroup)
                    end
                    if sw.RuntimeStore and type(sw.RuntimeStore.MarkDirty) == "function" then
                        sw.RuntimeStore.MarkDirty("dtcommon_trade_replenish")
                    end
                end
            end
        end
    end
    if #(sellRows or {}) > 0 and PNC and PNC.Inventory
        and type(PNC.Inventory.ReconcileSquadLoadout) == "function"
        and PNC.Registry and type(PNC.Registry.Get) == "function"
    then
        local squadMembers, seenM = {}, {}
        for i = 1, #(type(record.m) == "table" and record.m or {}) do
            local mid = tostring(record.m[i] or "")
            if mid ~= "" and not seenM[mid] then
                seenM[mid] = true
                local rec = PNC.Registry.Get(mid)
                if rec and rec.alive ~= false then squadMembers[#squadMembers + 1] = rec end
            end
        end
        local leaderID = tostring(record.p or record.l or "")
        if leaderID ~= "" and not seenM[leaderID] then
            local rec = PNC.Registry.Get(leaderID)
            if rec and rec.alive ~= false then squadMembers[#squadMembers + 1] = rec end
        end
        if #squadMembers > 0 then
            local gwBag = rawget(DTCommon, "MarketSenseGateway")
            for i = 1, #sellRows do
                local row = sellRows[i]
                if type(row) == "table" and row.fullType then
                    local fact = gwBag and type(gwBag.Get) == "function" and gwBag.Get(row.fullType) or nil
                    local isBag = fact and fact.category == "Container" and fact.subcategory == "Bag"
                    pcall(PNC.Inventory.ReconcileSquadLoadout, squadMembers,
                        { type = row.fullType, stack = 1 },
                        isBag and "caravan_bag_upgrade" or "caravan_trade_upgrade",
                        { minDeltaRatio = isBag and 0.05 or 0.20, addToRecipientInventory = true })
                end
            end
        end
    end
    if I.Policy and type(I.Policy.RecordTradeEvent) == "function" then
        local giftVal = math.max(0, math.floor(tonumber(giftedShortfall) or 0))
        pcall(I.Policy.RecordTradeEvent, record, player, {
            requestID = requestID,
            totalValue = netTotal,
            buyTotal = buyTotal,
            sellTotal = sellTotal,
            giftOrFavor = giftVal >= 5,
            giftValue = giftVal,
        })
    end
end

local function setSettlementField(traderID, settlementID, regMethod, policyMethod, field, okMsg)
    local Registry = DTCommon and DTCommon.TraderRegistry
    if Registry and type(Registry[regMethod]) == "function" then
        return Registry[regMethod](traderID, settlementID)
    end
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    local previous = I.Policy.Get(record)
    local policy, reason = I.Policy[policyMethod](record, settlementID)
    if not policy then return false, reason end
    if previous[field] ~= policy[field]
        or (field == "homeSettlementID" and previous.currentSettlementID ~= policy.currentSettlementID)
    then
        I.Storage.Touch()
        I.Storage.Transmit()
    end
    return true, okMsg, record
end

function Service.SetHomeSettlement(traderID, settlementID)
    return setSettlementField(traderID, settlementID, "SetHomeSettlement", "SetHomeSettlement", "homeSettlementID", "home_context_bound")
end

function Service.SetCurrentSettlement(traderID, settlementID)
    return setSettlementField(traderID, settlementID, "SetCurrentSettlement", "SetCurrentSettlement", "currentSettlementID", "current_context_updated")
end

function Service.SetDestinationSettlement(traderID, settlementID)
    return setSettlementField(traderID, settlementID, "SetDestinationSettlement", "SetDestinationSettlement", "destinationSettlementID", "destination_context_updated")
end

function Service.SetOriginSettlement(traderID, settlementID)
    return setSettlementField(traderID, settlementID, "SetOriginSettlement", "SetOriginSettlement", "originSettlementID", "origin_context_updated")
end

return Service
