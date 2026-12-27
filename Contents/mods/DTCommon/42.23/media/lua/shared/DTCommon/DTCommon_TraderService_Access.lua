-- Item protection, radio/proximity access validation, capacity, and display name
-- helpers for DTCommon.TraderService. Kahlua2-safe Lua 5.1.
DTCommon = DTCommon or {}
local Service = DTCommon.TraderService or {}
DTCommon.TraderService = Service
local I = Service.Internal or {}

local function safeCall(object, method, fallback, ...)
    local fn = object and object[method]
    local ok, value
    if type(fn) ~= "function" then return fallback end
    ok, value = pcall(fn, object, ...)
    return ok and value ~= nil and value or fallback
end

local function listContains(list, wanted)
    if not list then return false end
    if type(list) == "table" and type(list.size) ~= "function" then
        for index = 1, #list do
            if list[index] == wanted then return true end
        end
        return false
    end
    if type(list.size) ~= "function" or type(list.get) ~= "function" then
        return false
    end
    local size = tonumber(safeCall(list, "size", 0)) or 0
    for index = 0, size - 1 do
        if safeCall(list, "get", nil, index) == wanted then return true end
    end
    return false
end

local function containerHasItems(item)
    local container = safeCall(item, "getItemContainer", nil)
        or safeCall(item, "getInventory", nil)
    local items = safeCall(container, "getItems", nil)
    if type(items) == "table" and type(items.size) ~= "function" then
        return #items > 0
    end
    return items and type(items.size) == "function"
        and (tonumber(safeCall(items, "size", 0)) or 0) > 0 or false
end

local function interactionLocked(item)
    local fullType = tostring(safeCall(item, "getFullType", "") or "")
    if fullType == "Base.IDcard" then return true end
    if safeCall(item, "isInteractionLocked", false) == true
        or safeCall(item, "getInteractionLocked", false) == true
    then
        return true
    end
    local modData = safeCall(item, "getModData", nil)
    return type(modData) == "table"
        and (modData.interactionLocked == true
            or modData.PNCInteractionLocked == true
            or modData.identityNPCId ~= nil
            or modData.identityNPCName ~= nil)
end

local function addListItemsToSet(list, set)
    if not list or not list.size or not list.get then return end
    for index = 0, list:size() - 1 do
        local entry = list:get(index)
        local candidate = entry and entry.getItem and safeCall(entry, "getItem", nil) or entry
        if candidate ~= nil then set[candidate] = true end
    end
end

local function buildEquippedSet(player)
    if not player then return nil end
    local set = {}
    local primary = safeCall(player, "getPrimaryHandItem", nil)
    if primary ~= nil then set[primary] = true end
    local secondary = safeCall(player, "getSecondaryHandItem", nil)
    if secondary ~= nil then set[secondary] = true end
    addListItemsToSet(safeCall(player, "getWornItems", nil), set)
    addListItemsToSet(safeCall(player, "getAttachedItems", nil), set)
    return set
end

local function equipped(player, item, equippedSet)
    if safeCall(item, "isEquipped", false) == true then return true end
    if player and type(player.isEquipped) == "function" then
        local ok, value = pcall(player.isEquipped, player, item)
        if ok and value == true then return true end
    end
    if equippedSet ~= nil then
        return equippedSet[item] == true
    end
    if safeCall(player, "getPrimaryHandItem", nil) == item
        or safeCall(player, "getSecondaryHandItem", nil) == item
    then
        return true
    end
    if listContains(safeCall(player, "getWornItems", nil), item)
        or listContains(safeCall(player, "getAttachedItems", nil), item)
    then
        return true
    end
    return false
end

local function itemProtectionReason(player, item, equippedSet)
    if not item then return "item_missing" end
    if safeCall(item, "isFavorite", false) == true then return "favorite" end
    if equipped(player, item, equippedSet) then return "equipped" end
    if interactionLocked(item) then return "item_off_limits" end
    if containerHasItems(item) then return "container_not_empty" end
    return nil
end

local function hasActiveRadio(player)
    local state = PsychopatzCore and PsychopatzCore.RadioDeviceState
    if not state or type(state.FindActivePlayerDevice) ~= "function" then
        return false
    end
    local ok, device = pcall(state.FindActivePlayerDevice, player)
    return ok and device ~= nil
end

local function isTraderRetired(record)
    if type(record) ~= "table" then return true end
    local status = tostring(record.s or DTCommon.STATUS_READY)
    if status == tostring(DTCommon.STATUS_RETIRED or "RETIRED") then
        return true
    end
    local ca = type(record.ca) == "table" and record.ca or nil
    if ca and (tostring(ca.lifecycleState or "") == "retired"
        or tostring(ca.availabilityReason or "") == "actor_retired")
    then
        return true
    end
    return false
end

local function validateAccess(player, record, mode, actorID, options)
    local allowRadio = not (type(options) == "table" and options.allowRadio == false)
    if isTraderRetired(record) then
        return false, "actor_retired"
    end
    local effectiveMode = tostring(mode or "")
    local status = tostring(record and record.s or DTCommon.STATUS_READY)
    local isAway = status == tostring(DTCommon.STATUS_AWAY or "AWAY")
    if not (allowRadio and effectiveMode == "radio" and isAway) then
        local policyOK, policyReason = I.Policy.IsAvailable(record)
        if not policyOK then return false, policyReason end
        if status ~= tostring(DTCommon.STATUS_READY) and not (allowRadio and effectiveMode == "radio") then
            return false, "trader_unavailable"
        end
    end

    if not allowRadio and tonumber(record and record.a) == 1
        and (effectiveMode == "" or effectiveMode == "trade" or effectiveMode == "radio"
            or effectiveMode == "in_person" or effectiveMode == "physical")
    then
        effectiveMode = "nearby"
    end

    if allowRadio and effectiveMode == "radio" then
        if not hasActiveRadio(player) then
            return false, "radio_required"
        end
        local handled, allowed, reason =
            I.Integrations.ValidateTraderAccess(player, record, "radio", actorID)
        if handled and allowed ~= true and reason ~= "merchant_not_present" then
            return false, reason or "access_denied"
        end
        return true
    end

    local handled, allowed, reason =
        I.Integrations.ValidateTraderAccess(player, record, effectiveMode, actorID)
    if handled and allowed == true then
        return true, reason
    end
    if not allowRadio and tonumber(record and record.a) == 1 then
        if handled then return false, reason or "trade_proximity_required" end
        return false, "nearby_access_unavailable"
    end
    if effectiveMode == "nearby" and tonumber(record and record.a) == 1 then
        if handled then return false, reason end
        return false, "nearby_access_unavailable"
    end
    if handled then
        return false, reason or "access_denied"
    end
    return false, "access_denied"
end

local function applyCaravanCapacity(record, store)
    local usedWeight, maxWeight = I.Integrations.ApplyCapacity(record, store)
    if tonumber(maxWeight) and tonumber(maxWeight) > 0 then
        store.maxWeight = tonumber(maxWeight)
    end
    return I.number(usedWeight, store.getWeight and store:getWeight() or 0),
        I.number(maxWeight, I.number(store.maxWeight, 0))
end

local function applyCanonicalDisplayName(record, snapshot)
    if not snapshot then return end
    local name = I.Integrations.ResolveDisplayName(record)
    if type(name) == "string" and name ~= "" then
        snapshot.displayName = name
    end
end

function Service.ValidateTalkAccess(player, traderID, mode, actorID)
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    return validateAccess(player, record, tostring(mode or ""), actorID, { allowRadio = true })
end

function Service.ValidateTradeAccess(player, traderID, mode, actorID)
    if not I.authority() then return false, "server_authority_required" end
    local record = Service.GetRecord(traderID)
    if not record then return false, "trader_not_found" end
    return validateAccess(player, record, mode, actorID, { allowRadio = false })
end

I.safeCall = safeCall
I.buildEquippedSet = buildEquippedSet
I.itemProtectionReason = itemProtectionReason
I.validateAccess = validateAccess
I.applyCaravanCapacity = applyCaravanCapacity
I.applyCanonicalDisplayName = applyCanonicalDisplayName
return Service
