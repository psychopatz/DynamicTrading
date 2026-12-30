DTCommon = DTCommon or {}

local Service = DTCommon.TraderService or {}
DTCommon.TraderService = Service

local Inventory = require "PsychopatzCore/Inventory/PsychopatzInventory"
local C = require "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
require "PsychopatzCore/Economy/PsychopatzCurrency"
local Storage = setmetatable({}, {
    __index = function(_, k)
        local s = DTCommon and DTCommon.Storage
        return s and s[k]
    end,
    __newindex = function(_, k, v)
        if DTCommon and DTCommon.Storage then
            DTCommon.Storage[k] = v
        end
    end,
})
local Stock = DTCommon.TraderStock
local Support = DTCommon.TraderSupport
local Policy = require "DTCommon/DTCommon_CoreActorPolicy"
local Integrations = DTCommon.Integrations or {
    ApplyCapacity = function() return nil, nil, "unhandled" end,
    ResolveDisplayName = function() return nil, "unhandled" end,
    ValidateTraderAccess = function() return false, false, "unhandled" end,
}

local MAX_REQUESTS = 128

Service.RequestCache = Service.RequestCache or {}
Service.RequestOrder = Service.RequestOrder or {}

local function number(value, fallback)
    value = tonumber(value)
    return value ~= nil and value or fallback
end

local function integer(value, fallback)
    value = tonumber(value)
    if not value then return fallback end
    return math.floor(value)
end

local function bounded(value, maximum)
    if Support and type(Support.Bounded) == "function" then
        return Support.Bounded(value, maximum)
    end
    value = tostring(value or "")
    return #value > maximum and string.sub(value, 1, maximum) or value
end

local function positive(value, maximum)
    value = tonumber(value)
    if not value or value ~= value or value < 1 then return nil end
    value = math.floor(value)
    return value <= maximum and value or nil
end

local function failure(traderID, operation, reason, extra)
    local result = {
        accepted = false,
        traderID = traderID,
        operation = operation,
        reason = reason or "trade_rejected",
    }
    for key, value in pairs(type(extra) == "table" and extra or {}) do
        result[key] = value
    end
    return result
end

local function authority()
    return Storage and type(Storage.IsAuthority) == "function"
        and Storage.IsAuthority() == true
end

local function buildPricingContext(record, player, options)
    local pricing = rawget(DTCommon, "MarketPricing")
    if pricing and type(pricing.BuildContext) == "function" then
        local ok, context = pcall(pricing.BuildContext, record, player, options)
        if ok and type(context) == "table" then return context end
    end
    if Policy and type(Policy.PriceContext) == "function" then
        local context = Policy.PriceContext(record, player)
        return type(context) == "table" and context or {}
    end
    return {}
end

local function validatePricingContext(context)
    local pricing = rawget(DTCommon, "MarketPricing")
    if pricing and type(pricing.IsCurrent) == "function" then
        local ok, reason = pricing.IsCurrent(context)
        if ok == false then return false, reason or "stale_market" end
    end
    return true
end

local function playerKey(player)
    if player and type(player.getOnlineID) == "function" then
        local value = player:getOnlineID()
        if value ~= nil then return "online:" .. tostring(value) end
    end
    if player and type(player.getUsername) == "function" then
        local value = player:getUsername()
        if value ~= nil and tostring(value) ~= "" then
            return "user:" .. tostring(value)
        end
    end
    return "object:" .. tostring(player)
end

local function claimRequest(player, traderID, requestID)
    local key = playerKey(player) .. "\031" .. tostring(traderID)
        .. "\031" .. tostring(requestID)
    if Service.RequestCache[key] then return nil, "duplicate_request" end
    Service.RequestCache[key] = true
    Service.RequestOrder[#Service.RequestOrder + 1] = key
    while #Service.RequestOrder > MAX_REQUESTS do
        local oldest = table.remove(Service.RequestOrder, 1)
        Service.RequestCache[oldest] = nil
    end
    return key
end

local function nowMs()
    if type(getTimestampMs) == "function" then
        local ok, val = pcall(getTimestampMs)
        if ok and tonumber(val) then return tonumber(val) end
    end
    if type(getTimeInMillis) == "function" then
        local ok, val = pcall(getTimeInMillis)
        if ok and tonumber(val) then return tonumber(val) end
    end
    return 0
end

local Internal = Service.Internal or {}
Service.Internal = Internal
Internal.Inventory = Inventory
Internal.C = C
Internal.Storage = Storage
Internal.Policy = Policy
Internal.Integrations = Integrations
Internal.number = number
Internal.integer = integer
Internal.bounded = bounded
Internal.positive = positive
Internal.authority = authority
Internal.getStock = function() return (DTCommon and DTCommon.TraderStock) or Stock end

require "DTCommon/DTCommon_TraderService_Access"
require "DTCommon/DTCommon_TraderService_Basket"
require "DTCommon/DTCommon_TraderService_Settlement"

function Service.Snapshot(traderID, player, accessOptions)
    local t0 = nowMs()
    local record = Service.GetRecord(traderID)
    if not record then return nil, "trader_not_found" end
    if player then
        local demeanorMod = rawget(DTCommon, "TraderDemeanor")
        if demeanorMod and type(demeanorMod.IsTradeLockedOut) == "function" then
            local lockedOut = demeanorMod.IsTradeLockedOut(record, player)
            if lockedOut == true then
                return nil, "trader_hostile_cutoff"
            end
        end
        local mode = type(accessOptions) == "table" and accessOptions.mode or nil
        local actorID = type(accessOptions) == "table" and accessOptions.actorID or nil
        local accessOK, accessReason = Internal.validateAccess(
            player, record, mode, actorID, { allowRadio = false })
        if not accessOK then return nil, accessReason end
    end
    local tAcc = nowMs()
    local store, loadReason = Storage.LoadInventory(record)
    if not store then return nil, loadReason end
    local tLoad = nowMs()
    local pricingContext = buildPricingContext(record, player)
    pricingContext.traderRecord = record
    pricingContext.traderStore = store
    local tCtx = nowMs()
    local stockMod = Internal.getStock()
    local items, reason = stockMod.SnapshotItems(record, store, pricingContext)
    if reason then return nil, reason end
    local tItems = nowMs()
    local usedWeight, maxWeight = Internal.applyCaravanCapacity(record, store)
    local snapshot = Service.Get(traderID)
    if not snapshot then return nil, "trader_not_found" end
    Internal.applyCanonicalDisplayName(record, snapshot)
    snapshot.items = items or {}
    snapshot.sellRows = {}
    if player and type(player.getInventory) == "function" then
        local physical = Inventory.wrapPhysicalInventory(player:getInventory(), {
            recursive = true,
        })
        if physical then
            local equippedSet = Internal.buildEquippedSet(player)
            snapshot.sellRows = stockMod.SnapshotSellRows(
                physical,
                pricingContext,
                function(item)
                    return Internal.itemQuantity(item) == 1
                        and Internal.itemProtectionReason(player, item, equippedSet) == nil
                end
            ) or {}
        end
    end
    local tSell = nowMs()
    snapshot.quoteRevision = snapshot.stockVersion
    snapshot.marketRevision = pricingContext.marketRevision
    snapshot.eventRevision = pricingContext.eventRevision
    snapshot.quoteContextRevision = pricingContext.quoteContextRevision
    snapshot.settlementID = pricingContext.settlementID
    snapshot.usedWeight = usedWeight
    snapshot.maxWeight = maxWeight
    local specID = record.sp or (record.ca and record.ca.specialtyID) or nil
    if specID then
        snapshot.archetypeID = tostring(specID)
        local archReg = rawget(DTCommon, "TraderArchetypes")
        local arch = archReg and type(archReg.Get) == "function" and archReg.Get(specID) or nil
        if arch and arch.label then
            snapshot.archetypeLabel = tostring(arch.label)
        end
    end
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    local poolMod = rawget(DTCommon, "CaravanPool")
    local wealthSnap = wealthMod and type(wealthMod.Evaluate) == "function"
        and wealthMod.Evaluate(record, { store = store }) or nil
    local poolSnap = poolMod and type(poolMod.Resolve) == "function"
        and poolMod.Resolve(record, { settlementID = pricingContext.settlementID }) or nil
    if wealthSnap then
        snapshot.wealthBand = wealthSnap.band
        snapshot.wealthBandLabel = wealthSnap.bandLabel
        snapshot.wealthPoints = wealthSnap.totalWP
        snapshot.needsLiquidity = wealthSnap.needsLiquidity == true
        snapshot.caravanWealth = wealthSnap
    end
    if poolSnap then
        snapshot.crewCount = poolSnap.livingCount
        snapshot.crewSummary = poolSnap.crewSummary
        snapshot.crewSignature = poolSnap.signature
    end
    if player and Policy and type(Policy.QuerySocialProjection) == "function" then
        snapshot.social = Policy.QuerySocialProjection(record, player)
    end
    local demeanorMod = rawget(DTCommon, "TraderDemeanor")
    if player and demeanorMod and type(demeanorMod.Resolve) == "function" then
        local okDem, dem = pcall(demeanorMod.Resolve, record, player)
        if okDem and type(dem) == "table" then
            local st = type(dem.standing) == "table" and dem.standing or {}
            snapshot.demeanor = {
                feeling = dem.feeling,
                feelingFamily = dem.feelingFamily,
                feelingIntensity = dem.feelingIntensity,
                secondaryFeeling = dem.secondaryFeeling,
                standing = st.id,
                approval = st.approval,
                respect = st.respect,
                familiarity = st.familiarity,
                fedUp = st.fedUp == true,
                annoyed = (st.id == "irritated") or (dem.feeling == "annoyed") or (dem.feeling == "angry"),
                hostilityCount = snapshot.social and tonumber(snapshot.social.hostilityCount) or 0,
            }
        end
    end
    local rvSnap = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if rvSnap and type(rvSnap.GetContractProgress) == "function" then
        local rvActorID = (record and record.ca and record.ca.actorID) or traderID
        local prog = rvSnap.GetContractProgress(rvActorID) or rvSnap.GetContractProgress(traderID)
        if type(prog) == "table" and prog.active == true then
            snapshot.rendezvousQuota = prog
        end
    end
    local haggleSvc = rawget(DTCommon, "Haggle")
    if not haggleSvc then
        local okH, loadedH = pcall(require, "DTCommon/DTCommon_HaggleService")
        if okH and type(loadedH) == "table" then haggleSvc = loadedH end
    end
    if haggleSvc and type(haggleSvc.GetStateSummary) == "function" then
        local traits = record.traits or (record.ca and record.ca.traits) or nil
        snapshot.haggle = haggleSvc.GetStateSummary(traderID, player, traits, snapshot.social)
    end
    local tEnd = nowMs()
    Service.LastSnapshotTiming = {
        totalMs = math.max(0, tEnd - t0),
        accMs = math.max(0, tAcc - t0),
        loadMs = math.max(0, tLoad - tAcc),
        ctxMs = math.max(0, tCtx - tLoad),
        itemsMs = math.max(0, tItems - tCtx),
        sellMs = math.max(0, tSell - tItems),
        socialMs = math.max(0, tEnd - tSell),
        sellRows = #(snapshot.sellRows or {}),
    }
    return snapshot
end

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
    local appliedHaggleDiscount = 0
    local appliedFavorDiscount = 0
    local haggleSavings = 0
    local netTotal = buyTotal - sellTotal
    local traderActorObj = nil
    local rvActorID = (record.ca and record.ca.actorID) or traderID
    local coreActors = PsychopatzCore and PsychopatzCore.Actors or nil
    if rvActorID and coreActors and coreActors.DefaultRegistry and type(coreActors.DefaultRegistry.Get) == "function" then
        local okA, foundA = pcall(coreActors.DefaultRegistry.Get, coreActors.DefaultRegistry, rvActorID)
        if okA and type(foundA) == "table" then traderActorObj = foundA end
    end
    if not traderActorObj then traderActorObj = record.ca end
    local okProm, Promises = pcall(require, "PsychopatzCore/Actors/PsychopatzSocialPromises")
    local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    local nowHoursForDeal = (signals and type(signals.GetWorldAgeHours) == "function")
        and (tonumber(signals.GetWorldAgeHours()) or 0) or 0
    if okProm and type(Promises) == "table" and type(Promises.GetFavorDiscount) == "function" and type(traderActorObj) == "table" then
        local rawFavor = Promises.GetFavorDiscount(traderActorObj, pricingContext.socialPlayerKey, nowHoursForDeal)
        appliedFavorDiscount = tonumber(rawFavor) or 0
    end
    if haggleSvc and type(haggleSvc.GetActiveDiscount) == "function"
        and type(haggleSvc.ComputeDealAdjustment) == "function"
    then
        local baseDisc = haggleSvc.GetActiveDiscount(traderID, player)
        local maxD = tonumber(haggleSvc.MAX_DISCOUNT) or 0.30
        appliedHaggleDiscount = math.min(maxD, (tonumber(baseDisc) or 0) + appliedFavorDiscount)
        if appliedHaggleDiscount > 0 then
            netTotal, haggleSavings = haggleSvc.ComputeDealAdjustment(
                buyTotal, sellTotal, appliedHaggleDiscount
            )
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

    -- Stamp purchased items with originating traderID & world age so the player
    -- cannot buy a specialty item (e.g. Cranberry Juice) and immediately flip it
    -- right back to the same trader (selling to OTHER traders still works!).
    if #buyTransfers > 0 then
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

    local wealthMod = rawget(DTCommon, "CaravanWealth")
    local progResult = nil
    if wealthMod and type(wealthMod.RecordTrade) == "function" then
        local okW, resW = pcall(
            wealthMod.RecordTrade,
            record, sellSelections, buySelections, buyTotal, sellTotal, pricingContext, store
        )
        if okW and type(resW) == "table" then
            progResult = resW
        end
    end
    -- Record CaravanWealth bag/cooler upgrades into Core actor memoryBank for ConvoHooks callbacks
    if type(progResult) == "table" and type(traderActorObj) == "table" then
        local upgradeItem = nil
        if type(progResult.equippedBags) == "table" and #progResult.equippedBags > 0 then
            local b = progResult.equippedBags[1]
            upgradeItem = type(b) == "table" and tostring(b.displayName or b.name or b.fullType or "that pack") or tostring(b)
        elseif type(progResult.unlockedUpgrades) == "table" and #progResult.unlockedUpgrades > 0 then
            local u = progResult.unlockedUpgrades[1]
            upgradeItem = (tostring(u) == "coldStorage") and "that cooler" or tostring(u)
        end
        if upgradeItem and upgradeItem ~= "" then
            traderActorObj.social = type(traderActorObj.social) == "table" and traderActorObj.social or {}
            traderActorObj.social.memoryBank = type(traderActorObj.social.memoryBank) == "table" and traderActorObj.social.memoryBank or {}
            local bank = traderActorObj.social.memoryBank
            while #bank >= 12 do table.remove(bank, 1) end
            bank[#bank + 1] = {
                id = "caravan_upgrade:" .. tostring(traderID) .. ":" .. tostring(math.floor(nowHoursForDeal)),
                kind = "caravan_upgrade",
                tag = "caravan_upgrade",
                item = upgradeItem,
                targetKey = pricingContext.socialPlayerKey or "player:local",
                playerKey = pricingContext.socialPlayerKey or "player:local",
                atHours = nowHoursForDeal,
            }
        end
    end
    stockMod.SaveAndTransmit()
    Internal.applyPostTradeEffects(
        traderID, record, player, requestID, pricingContext,
        buyRows, sellRows, buyTotal, sellTotal, netTotal, giftedShortfall
    )
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local rvSummary = nil
    if rv and type(rv.RecordProgress) == "function" then
        local grossVolume = math.max(0, tonumber(buyTotal) or 0) + math.max(0, tonumber(sellTotal) or 0)
        local signals = PsychopatzCore and PsychopatzCore.EngineSignals or nil
        local nowHours = (signals and type(signals.GetWorldAgeHours) == "function")
            and (tonumber(signals.GetWorldAgeHours()) or 0) or 0
        local okRv, _, rvStatus, rvMeta = pcall(
            rv.RecordProgress,
            (record and record.ca and record.ca.actorID) or traderID,
            grossVolume,
            nowHours,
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

return Service
