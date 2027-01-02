-- Owner: DTCommon.TraderService
-- Responsibility: Server-authoritative atomic trade basket execution, rollback, purchase stamping, progression, and rendezvous progress.
-- Public API: Attach(Service, Internal) attaches Service.ExecuteTradeBasket(player, request).

local Module = {}

local function stampBoughtTransfers(traderID, buyTransfers)
    if #buyTransfers == 0 then return end
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    local boughtAt = (signals and type(signals.GetWorldAgeHours) == "function")
        and tonumber(signals.GetWorldAgeHours()) or nil
    if boughtAt == nil then
        local gt = type(getGameTime) == "function" and getGameTime() or nil
        if gt and type(gt.getWorldAgeHours) == "function" then
            local okH, h = pcall(gt.getWorldAgeHours, gt)
            if okH then boughtAt = tonumber(h) end
        end
    end
    local function stampBoughtItem(nativeItem)
        if not nativeItem or type(nativeItem.getModData) ~= "function" then return end
        local okM, md = pcall(nativeItem.getModData, nativeItem)
        if okM and type(md) == "table" then
            md.dtBoughtFrom = { t = tostring(traderID), at = boughtAt or 0 }
        end
    end
    for i = 1, #buyTransfers do
        local h = buyTransfers[i]
        if type(h) == "table" and type(h.added) == "table" then
            for j = 1, #h.added do
                local addedEntry = h.added[j]
                local res = type(addedEntry) == "table" and addedEntry.result or nil
                if type(res) == "table" then
                    if type(res.getModData) == "function" then
                        stampBoughtItem(res)
                    else
                        for k = 1, #res do
                            local it = type(res[k]) == "table" and (res[k].item or res[k]) or res[k]
                            stampBoughtItem(it)
                        end
                    end
                elseif res ~= nil then
                    stampBoughtItem(res)
                end
            end
        end
    end
end

local function recordCaravanUpgradeMemory(traderID, traderActorObj, progResult, socialPlayerKey, nowHours)
    if type(progResult) ~= "table" or type(traderActorObj) ~= "table" then return end
    local upgradeItem = nil
    if type(progResult.equippedBags) == "table" and #progResult.equippedBags > 0 then
        local b = progResult.equippedBags[1]
        upgradeItem = type(b) == "table" and tostring(b.displayName or b.name or b.fullType or "that pack") or tostring(b)
    elseif type(progResult.unlockedUpgrades) == "table" and #progResult.unlockedUpgrades > 0 then
        local u = progResult.unlockedUpgrades[1]
        upgradeItem = (tostring(u) == "coldStorage") and "that cooler" or tostring(u)
    end
    if not (upgradeItem and upgradeItem ~= "") then return end
    traderActorObj.social = type(traderActorObj.social) == "table" and traderActorObj.social or {}
    traderActorObj.social.memoryBank = type(traderActorObj.social.memoryBank) == "table" and traderActorObj.social.memoryBank or {}
    local bank = traderActorObj.social.memoryBank
    while #bank >= 12 do table.remove(bank, 1) end
    bank[#bank + 1] = {
        id = "caravan_upgrade:" .. tostring(traderID) .. ":" .. tostring(math.floor(nowHours)),
        kind = "caravan_upgrade",
        tag = "caravan_upgrade",
        item = upgradeItem,
        targetKey = socialPlayerKey or "player:local",
        playerKey = socialPlayerKey or "player:local",
        atHours = nowHours,
    }
end

function Module.Attach(Service, Internal)
    local Inventory = Internal.Inventory
    local Storage = Internal.Storage
    local Policy = Internal.Policy
    local integer = Internal.integer
    local bounded = Internal.bounded
    local authority = Internal.authority
    local failure = Internal.failure
    local buildPricingContext = Internal.buildPricingContext
    local validatePricingContext = Internal.validatePricingContext
    local playerKey = Internal.playerKey
    local claimRequest = Internal.claimRequest

    function Service.ExecuteTradeBasket(player, request)
        if not authority() then
            return failure(nil, "BASKET", "server_authority_required")
        end
        request = type(request) == "table" and request or {}
        local traderID = bounded(request.traderID, 128)
        local requestID = bounded(request.requestID, 128)
        if traderID == "" then return failure(traderID, "BASKET", "trader_required") end
        if requestID == "" then return failure(traderID, "BASKET", "request_id_required") end
        local record = Service.GetRecord(traderID)
        if not record then return failure(traderID, "BASKET", "trader_not_found") end
        local accessOK, reason = Internal.validateAccess(
            player, record, request.mode, request.actorID, { allowRadio = false })
        if not accessOK then return failure(traderID, "BASKET", reason) end
        local demeanorMod = rawget(DTCommon, "TraderDemeanor")
        if demeanorMod and type(demeanorMod.IsTradeLockedOut) == "function"
            and demeanorMod.IsTradeLockedOut(record, player)
        then
            return failure(traderID, "BASKET", "trader_hostile_cutoff")
        end
        local pricingContext = buildPricingContext(record, player)
        local versionOK, versionReason = Internal.requestVersion(request, record, pricingContext)
        if not versionOK then return failure(traderID, "BASKET", versionReason) end
        local claim, claimReason = claimRequest(player, traderID, requestID)
        if not claim then return failure(traderID, "BASKET", claimReason) end

        local buyRows, sellRows
        buyRows, reason = Internal.normalizedRows(request.buyRows)
        if not buyRows then return failure(traderID, "BASKET", reason) end
        sellRows, reason = Internal.normalizedRows(request.sellRows)
        if not sellRows then return failure(traderID, "BASKET", reason) end
        if #buyRows < 1 and #sellRows < 1 then return failure(traderID, "BASKET", "empty_trade") end

        local stock
        stock, reason = Storage.LoadInventory(record)
        if not stock then return failure(traderID, "BASKET", reason) end
        Internal.applyCaravanCapacity(record, stock)
        pricingContext.traderRecord = record
        pricingContext.traderStore = stock
        pricingContext.playerKey = playerKey(player)
        if Policy and type(Policy.PlayerKeys) == "function" then
            local pKeys = Policy.PlayerKeys(player)
            if type(pKeys) == "table" and pKeys[1] then
                pricingContext.socialPlayerKey = tostring(pKeys[1])
            end
        end
        if not pricingContext.socialPlayerKey then
            if player and type(player.getUsername) == "function" then
                local okU, uname = pcall(player.getUsername, player)
                if okU and uname and tostring(uname) ~= "" then
                    pricingContext.socialPlayerKey = "player:user:" .. tostring(uname)
                end
            end
            pricingContext.socialPlayerKey = pricingContext.socialPlayerKey or "player:local"
        end
        if not player or type(player.getInventory) ~= "function" then
            return failure(traderID, "BASKET", "player_inventory_unavailable")
        end
        local physical = Inventory.wrapPhysicalInventory(player:getInventory(), {
            recursive = true,
            syncOnMutation = true,
        })
        if not physical then return failure(traderID, "BASKET", "inventory_unavailable") end

        local buySelections, buyTotal, sellSelections, sellTotal
        buySelections, buyTotal, reason = Internal.prepareBuyRows(stock, buyRows, pricingContext)
        if not buySelections then return failure(traderID, "BASKET", reason) end
        sellSelections, sellTotal, reason = Internal.prepareSellRows(physical, player, sellRows, pricingContext)
        if not sellSelections then return failure(traderID, "BASKET", reason) end
        local haggleSvc = rawget(DTCommon, "Haggle")
        local appliedHaggleDiscount, appliedFavorDiscount, haggleSavings = 0, 0, 0
        local netTotal = buyTotal - sellTotal
        local traderActorObj = nil
        local rvActorID = (record.ca and record.ca.actorID) or traderID
        local coreActors = PsychopatzCore and PsychopatzCore.Actors or nil
        if rvActorID and coreActors and coreActors.DefaultRegistry and type(coreActors.DefaultRegistry.Get) == "function" then
            local okA, foundA = pcall(coreActors.DefaultRegistry.Get, coreActors.DefaultRegistry, rvActorID)
            if okA and type(foundA) == "table" then traderActorObj = foundA end
        end
        if not traderActorObj then traderActorObj = record.ca end
        local pcUtil = PsychopatzCore and PsychopatzCore.Util or nil
        local Promises = (PsychopatzCore and PsychopatzCore.SocialPromises)
            or (pcUtil and type(pcUtil.optionalRequire) == "function"
                and pcUtil.optionalRequire("PsychopatzCore/Actors/PC_SocialPromises"))
            or nil
        local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
        local nowHoursForDeal = (signals and type(signals.GetWorldAgeHours) == "function")
            and (tonumber(signals.GetWorldAgeHours()) or 0) or 0
        if type(Promises) == "table" and type(Promises.GetFavorDiscount) == "function" and type(traderActorObj) == "table" then
            appliedFavorDiscount = tonumber(Promises.GetFavorDiscount(traderActorObj, pricingContext.socialPlayerKey, nowHoursForDeal)) or 0
        end
        if haggleSvc and type(haggleSvc.GetActiveDiscount) == "function"
            and type(haggleSvc.ComputeDealAdjustment) == "function"
        then
            local baseDisc = haggleSvc.GetActiveDiscount(traderID, player)
            local maxD = tonumber(haggleSvc.MAX_DISCOUNT) or 0.30
            appliedHaggleDiscount = math.min(maxD, (tonumber(baseDisc) or 0) + appliedFavorDiscount)
            if appliedHaggleDiscount > 0 then
                netTotal, haggleSavings = haggleSvc.ComputeDealAdjustment(buyTotal, sellTotal, appliedHaggleDiscount)
            end
        end
        if netTotal > 0 and Internal.currencyCount(physical) < netTotal then
            return failure(traderID, "BASKET", "insufficient_money")
        end
        local availableBudget = integer(record.b, 0)
        local shortfall = (netTotal < 0) and math.max(0, math.abs(netTotal) - availableBudget) or 0
        local acceptShortfallAsGift = request.acceptShortfallAsGift == true
        if shortfall > 0 and not acceptShortfallAsGift then
            local fail = failure(traderID, "BASKET", "trader_budget_exhausted")
            fail.availableBudget = availableBudget
            fail.shortfall = shortfall
            return fail
        end
        local cashPayout = (netTotal < 0) and math.min(math.abs(netTotal), availableBudget) or 0
        local giftedShortfall = (shortfall > 0 and acceptShortfallAsGift) and shortfall or 0
        local capacityOK, capacityReason = Internal.validateBuyCapacity(
            physical, stock, player, buySelections, sellSelections)
        if not capacityOK then return failure(traderID, "BASKET", capacityReason) end
        local traderCapOK, traderCapReason = Internal.validateTraderSellCapacity(
            stock, physical, sellSelections, buySelections)
        if not traderCapOK then return failure(traderID, "BASKET", traderCapReason) end
        local contextOK, contextReason = validatePricingContext(pricingContext)
        if not contextOK then return failure(traderID, "BASKET", contextReason) end

        local sellTransfers, buyTransfers = {}, {}
        local currencyDetails, addedCurrency
        for rowIndex = 1, #sellRows do
            local selection = {}
            for index = 1, #sellSelections do
                if sellSelections[index].rowIndex == rowIndex then
                    selection[#selection + 1] = sellSelections[index]
                end
            end
            local moved, handle = Internal.transferSell(physical, stock, selection)
            if not moved or not handle then
                local rolled = Internal.rollbackHandles(sellTransfers)
                return failure(traderID, "BASKET", rolled and "transfer_failed" or "rollback_failed")
            end
            sellTransfers[#sellTransfers + 1] = handle
        end

        if netTotal > 0 then
            local removed, details = Internal.removeCurrency(physical, netTotal)
            if not removed then
                local rolled = Internal.rollbackHandles(sellTransfers)
                return failure(traderID, "BASKET", rolled and details or "rollback_failed")
            end
            currencyDetails = details
        end

        for index = 1, #buySelections do
            local moved, handle = Internal.transferBuy(stock, physical, buySelections[index])
            if not moved or not handle then
                local rolled = Internal.restoreAll(physical, currencyDetails, addedCurrency, buyTransfers, sellTransfers)
                return failure(traderID, "BASKET", rolled and "transfer_failed" or "rollback_failed")
            end
            buyTransfers[#buyTransfers + 1] = handle
        end

        local stockMod = Internal.getStock()
        if netTotal < 0 and cashPayout > 0 then
            local moneyRecord
            moneyRecord, reason = stockMod.EncodeItem(DTCommon.MONEY_FULL_TYPE, 1)
            if not moneyRecord then
                local rolled = Internal.restoreAll(physical, currencyDetails, addedCurrency, buyTransfers, sellTransfers)
                return failure(traderID, "BASKET", rolled and reason or "rollback_failed")
            end
            local added, addReason = physical:add(moneyRecord, cashPayout)
            if not added then
                local rolled = Internal.restoreAll(physical, currencyDetails, addedCurrency, buyTransfers, sellTransfers)
                return failure(traderID, "BASKET", rolled and addReason or "rollback_failed")
            end
            addedCurrency = addReason
        end

        local previousBudget = integer(record.b, 0)
        local previousVersion = integer(record.v, 0)
        local previousInventory = record.i
        if netTotal < 0 then
            record.b = math.max(0, previousBudget - cashPayout)
        else
            record.b = math.max(0, previousBudget + netTotal)
        end
        record.v = previousVersion + 1
        local saved, saveReason = Storage.SaveInventory(record, stock)
        if not saved then
            local rolled = Internal.restoreAll(physical, currencyDetails, addedCurrency, buyTransfers, sellTransfers)
            record.b = previousBudget
            record.v = previousVersion
            record.i = previousInventory
            return failure(traderID, "BASKET", rolled and saveReason or "rollback_failed")
        end

        stampBoughtTransfers(traderID, buyTransfers)

        local wealthMod = rawget(DTCommon, "CaravanWealth")
        local progResult = nil
        if wealthMod and type(wealthMod.RecordTrade) == "function" then
            local okW, resW = pcall(
                wealthMod.RecordTrade,
                record, sellSelections, buySelections, buyTotal, sellTotal, pricingContext, nil
            )
            if okW and type(resW) == "table" then progResult = resW end
        end
        recordCaravanUpgradeMemory(traderID, traderActorObj, progResult, pricingContext.socialPlayerKey, nowHoursForDeal)

        stockMod.SaveAndTransmit()
        Internal.applyPostTradeEffects(
            traderID, record, player, requestID, pricingContext,
            buyRows, sellRows, buyTotal, sellTotal, netTotal, giftedShortfall
        )
        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        local rvSummary = nil
        if rv and type(rv.RecordProgress) == "function" then
            local grossVolume = math.max(0, tonumber(buyTotal) or 0) + math.max(0, tonumber(sellTotal) or 0)
            local nowHours = (signals and type(signals.GetWorldAgeHours) == "function")
                and (tonumber(signals.GetWorldAgeHours()) or 0) or 0
            local okRv, _, rvStatus, rvMeta = pcall(
                rv.RecordProgress,
                (record and record.ca and record.ca.actorID) or traderID,
                grossVolume, nowHours,
                { traderID = traderID, player = player, grossVolume = grossVolume }
            )
            if okRv and (rvStatus == "fulfilled" or rvStatus == "partial") then
                rvSummary = {
                    status = (rvStatus == "fulfilled" and type(rvMeta) == "table" and rvMeta.generous == true)
                        and "generous" or rvStatus,
                    generous = type(rvMeta) == "table" and rvMeta.generous == true or false,
                    fulfilled = type(rvMeta) == "table" and tonumber(rvMeta.fulfilledValue) or grossVolume,
                    required = type(rvMeta) == "table" and tonumber(rvMeta.minExpectedValue) or 0,
                    remaining = type(rvMeta) == "table" and tonumber(rvMeta.remaining) or 0,
                }
            end
        end
        local giftThankYouLine = nil
        if giftedShortfall > 0 then
            if cashPayout > 0 then
                giftThankYouLine = string.format(
                    "I appreciate you letting the remaining $%d slide - won't forget the favor.",
                    giftedShortfall
                )
            else
                giftThankYouLine = string.format(
                    "Giving me $%d worth of gear for free? You're a lifesaver - I owe you one.",
                    giftedShortfall
                )
            end
        end
        if appliedHaggleDiscount > 0 and haggleSvc and type(haggleSvc.ConsumeActiveDiscount) == "function" then
            haggleSvc.ConsumeActiveDiscount(traderID, player)
        end
        if appliedFavorDiscount > 0 and okProm and type(Promises) == "table"
            and type(Promises.ConsumeFavorDiscount) == "function" and type(traderActorObj) == "table"
        then
            Promises.ConsumeFavorDiscount(traderActorObj, pricingContext.socialPlayerKey, nowHoursForDeal)
        end
        local snapshot, snapshotReason = Service.Snapshot(traderID, player)
        return {
            accepted = true,
            haggleDiscount = appliedHaggleDiscount > 0 and appliedHaggleDiscount or nil,
            haggleSavings = haggleSavings > 0 and haggleSavings or nil,
            traderID = traderID,
            operation = "BASKET",
            requestID = requestID,
            buyRows = buyRows,
            sellRows = sellRows,
            cashPayout = cashPayout,
            giftedShortfall = giftedShortfall,
            giftThankYouLine = giftThankYouLine,
            buyTotal = buyTotal,
            sellTotal = sellTotal,
            totalValue = netTotal,
            stockVersion = record.v,
            marketRevision = pricingContext.marketRevision,
            eventRevision = pricingContext.eventRevision,
            quoteContextRevision = pricingContext.quoteContextRevision,
            settlementID = pricingContext.settlementID,
            progression = progResult,
            rendezvous = rvSummary,
            snapshot = snapshot,
            reason = snapshotReason,
        }
    end
end

return Module
