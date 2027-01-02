-- Owner: DTCommon.TraderService
-- Responsibility: Trader service snapshot assembly, request idempotency, pricing context helpers, and submodule hub.
-- Public API: Snapshot (+ _Access, _Basket, _Settlement, _Execution: ExecuteTradeBasket).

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
Internal.failure = failure
Internal.buildPricingContext = buildPricingContext
Internal.validatePricingContext = validatePricingContext
Internal.playerKey = playerKey
Internal.claimRequest = claimRequest
Internal.getStock = function() return (DTCommon and DTCommon.TraderStock) or Stock end

require "DTCommon/DTCommon_TraderService_Access"
require "DTCommon/DTCommon_TraderService_Basket"
require "DTCommon/DTCommon_TraderService_Settlement"
local Execution = require "DTCommon/DTCommon_TraderService_Execution"

function Service.Snapshot(traderID, player, accessOptions)
    local t0 = nowMs()
    local record = Service.GetRecord(traderID)
    if not record then return nil, "trader_not_found" end
    if player then
        local demeanorMod = rawget(DTCommon, "TraderDemeanor")
        if demeanorMod and type(demeanorMod.IsTradeLockedOut) == "function" then
            if demeanorMod.IsTradeLockedOut(record, player) == true then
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
        local physical = Inventory.wrapPhysicalInventory(player:getInventory(), { recursive = true })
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
        if arch and arch.label then snapshot.archetypeLabel = tostring(arch.label) end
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

Execution.Attach(Service, Internal)

return Service
