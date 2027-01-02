local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
if DTAbstract and DTAbstract.Enabled == false then return end
-- Nearby notification/hysteresis for canonical SurvivorWorld trader actors.
--
-- Discovery truth is owned by PsychopatzCore SurvivorWorld. This module keeps
-- only ephemeral notification state (inside/cooldown) and advances Core
-- discovery when a trader's canonical group/community is encountered.

DTAbstract = DTAbstract or {}
DTAbstract.NearbyDiscovery = DTAbstract.NearbyDiscovery or {}

local Discovery = DTAbstract.NearbyDiscovery

local CoreClient = require
    "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
local Presentation = DTCommon.TraderPresentation
    or require "DTCommon/DTCommon_TraderPresentation"
local Notification = DTCommon.TraderNotification
    or require "DTCommon/DTCommon_TraderNotification"

Discovery.DETECTION_RADIUS = (DTCommon and tonumber(DTCommon.NEARBY_DETECTION_RADIUS)) or 40
Discovery.WARN_RADIUS = (DTCommon and tonumber(DTCommon.NEARBY_WARN_RADIUS)) or Discovery.DETECTION_RADIUS
Discovery.EXIT_RADIUS = (DTCommon and tonumber(DTCommon.NEARBY_EXIT_RADIUS)) or 50
Discovery.REENTRY_COOLDOWN_SECONDS = (DTCommon and tonumber(DTCommon.NEARBY_REENTRY_COOLDOWN_SECONDS)) or 15
Discovery.COOLDOWN_SECONDS = 300
Discovery.CHECK_INTERVAL_SECONDS = 1
Discovery.ACTOR_SYNC_INTERVAL_MS = 5000
Discovery.ACTIVE_ACTOR_SYNC_INTERVAL_MS = 1500
Discovery.RECORD_CACHE_SECONDS = 5
Discovery.CONTACT_PHASE = 3

local DISTANCE_COLOR_OK = { r = 0.66, g = 0.86, b = 0.84 }
local DISTANCE_COLOR_WARN = { r = 0.95, g = 0.62, b = 0.22 }

local traderStates = {}
local lastCheckTime = 0
local cachedAbstractRecords = nil
local lastRecordCacheAt = 0

local function tr(key, fallback)
    if DTCommon and type(DTCommon.T) == "function" then
        return DTCommon.T(key, fallback)
    end
    return fallback
end

local function coreDistance()
    local d = PsychopatzCore and PsychopatzCore.Distance or nil
    if d and type(d.GetCached) == "function" then return d end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Spatial/PC_Distance")
    if type(loaded) == "table" then return loaded end
    return nil
end

local function computeDistance(cacheKey, px, py, nx, ny)
    local distMod = coreDistance()
    if distMod and type(distMod.GetCached) == "function" then
        local cached = distMod.GetCached(cacheKey, px, py, nx, ny, {
            includeDirection = true,
        })
        if cached then
            return cached.dist, cached.formatted, cached.distSq
        end
    end
    local dx = nx - px
    local dy = ny - py
    local dSq = dx * dx + dy * dy
    local dist = math.sqrt(dSq)
    local label
    if dist < 1000 then
        label = string.format("%.0fm", dist)
    elseif dist < 10000 then
        label = string.format("%.1fkm", dist / 1000)
    else
        label = string.format("%.0fkm", dist / 1000)
    end
    return dist, label, dSq
end

local function distanceColor(dist)
    if (tonumber(dist) or 0) > Discovery.WARN_RADIUS then
        return DISTANCE_COLOR_WARN
    end
    return DISTANCE_COLOR_OK
end

local function hasActiveNearbySession()
    local bridge = DTAbstract and DTAbstract.CoreConversation or nil
    if bridge and bridge.ActiveNearby ~= nil then return true end
    for _, state in pairs(traderStates) do
        if state and state.inside == true then return true end
    end
    return false
end

local function abstractTraderRecords(now)
    if cachedAbstractRecords and now > 0 and lastRecordCacheAt > 0
        and now >= lastRecordCacheAt
        and (now - lastRecordCacheAt) < Discovery.RECORD_CACHE_SECONDS
    then
        return cachedAbstractRecords
    end
    local list = {}
    for _, row in ipairs(Presentation.ListTraderRecords(false, now) or {}) do
        local record = row and row.record or nil
        local ca = record and record.ca or nil
        local abstractLineage = ca
            and (row.provider == "DTAbstract"
                or tostring(ca.returnProviderID or "") == "DTAbstract")
        if abstractLineage then
            list[#list + 1] = row
        end
    end
    cachedAbstractRecords = list
    lastRecordCacheAt = now
    return list
end

local function notifyTraderNearby(traderID, record, actorID, distLabel, dist)
    local name = (Presentation and type(Presentation.ResolvePublicName) == "function")
        and Presentation.ResolvePublicName(traderID, actorID, record, {
            fallback = tr("UI_DTAbstract_UnknownTrader", "Unknown Trader"),
        })
        or tr("UI_DTAbstract_UnknownTrader", "Unknown Trader")
    local message = tostring(name) .. " " .. tr("UI_DTAbstract_OperatingNearby", "is operating nearby.")
    local options = {
        id = "dt_nearby:" .. tostring(traderID),
        actorID = actorID,
        secondary = distLabel,
        secondaryColor = dist ~= nil and distanceColor(dist) or nil,
        includeNext = false,
        mode = "nearby",
        talkLabel = tr("UI_DTAbstract_Meet", "Meet"),
        sceneMode = "squad",
        fullView = true,
        persistent = true,
        preserveSelection = true,
    }
    local shown = Notification.Show(traderID, message, options)
    if not shown then
        PC_Log.Raw("[DT][NEARBY] " .. tostring(message))
    end
end

local function traderRecord(traderID)
    return DTCommon
        and DTCommon.TraderService
        and DTCommon.TraderService.GetRecord
        and DTCommon.TraderService.GetRecord(
            tostring(traderID or "")
        )
        or nil
end

local function actorForRecord(record)
    local ca = record and record.ca or nil
    local actorID = ca and (ca.actorID) or nil
    if not actorID or not CoreClient then return nil, actorID end
    return CoreClient.GetActor(actorID), actorID
end

local function discoveryTarget(record)
    local actor = actorForRecord(record)
    if not actor then return nil end
    if actor.groupID then
        return "group", tostring(actor.groupID)
    end
    if actor.communityID then
        return "community", tostring(actor.communityID)
    end
    return nil
end

function Discovery.GetTraderState(traderID)
    traderID = tostring(traderID or "")
    if not traderStates[traderID] then
        traderStates[traderID] = {
            inside = false,
            lastNotifiedAt = 0,
            lastExitedAt = 0,
        }
    end
    return traderStates[traderID]
end

function Discovery.IsTraderDiscovered(traderID)
    local record = traderRecord(traderID)
    local kind, entityID = discoveryTarget(record)
    if not kind then return false end
    local entity = CoreClient.FindDiscovery(kind, entityID)
    return entity ~= nil
        and (tonumber(entity.phase) or 0)
            >= Discovery.CONTACT_PHASE
end

function Discovery.ResetDiscovery(traderID)
    if traderID ~= nil then
        local record = traderRecord(traderID)
        local kind, entityID = discoveryTarget(record)
        if not kind then return false, "discovery_target_unavailable" end
        return CoreClient.DiscoveryAction(
            "debug_reset_entity",
            {
                kind = kind,
                entityID = entityID,
            }
        )
    end
    traderStates = {}
    return CoreClient.DiscoveryAction("debug_reset", {})
end

function Discovery.MarkDiscovered(traderID)
    local record = traderRecord(traderID)
    local kind, entityID = discoveryTarget(record)
    if not kind then return false, "discovery_target_unavailable" end
    return CoreClient.DiscoveryAction(
        "mark_contacted",
        {
            kind = kind,
            entityID = entityID,
            source = "dtabstract_nearby",
        }
    )
end

function Discovery.CheckNearbyTraders(player, now)
    player = player
        or (getSpecificPlayer and getSpecificPlayer(0)
            or (getPlayer and getPlayer() or nil))
    if not player or not DTCommon or not DTCommon.TraderService then
        return 0
    end

    local px = player.getX and tonumber(player:getX()) or nil
    local py = player.getY and tonumber(player:getY()) or nil
    if not px or not py then return 0 end

    now = tonumber(now)
        or (getTimeInMillis and getTimeInMillis() / 1000 or 0)
    local detectedCount = 0

    if CoreClient and CoreClient.RequestActorsIfDue then
        local syncInterval = hasActiveNearbySession()
            and Discovery.ACTIVE_ACTOR_SYNC_INTERVAL_MS
            or Discovery.ACTOR_SYNC_INTERVAL_MS
        CoreClient.RequestActorsIfDue(syncInterval)
    end

    local bridge = DTAbstract and DTAbstract.CoreConversation or nil
    if bridge and type(bridge.TickNearbySession) == "function" then
        bridge.TickNearbySession(now)
    end

    local rows = abstractTraderRecords(now)
    for i = 1, #rows do
        local row = rows[i]
        local traderID = row.traderID
        local record = row.record
        local actor, actorID = actorForRecord(record)
        local pos = actor and actor.position or nil
        if pos and tonumber(pos.x) and tonumber(pos.y) then
            local expectedID = "dt_nearby:" .. tostring(traderID)
            local dist, distLabel = computeDistance(expectedID, px, py, tonumber(pos.x), tonumber(pos.y))
            local state = Discovery.GetTraderState(traderID)
            local isLeaving = dist > Discovery.WARN_RADIUS
            local toast = PsychopatzCore and PsychopatzCore.ActorNotifications or nil
            local isShown = toast and type(toast.IsShown) == "function" and toast.IsShown(expectedID)
            local alreadyTracked = toast and (
                isShown
                or (type(toast.IsStored) == "function" and toast.IsStored(expectedID))
                or (toast.instance and toast.instance.notification
                    and tostring(toast.instance.notification.id or "") == expectedID)
            )

            if dist <= Discovery.DETECTION_RADIUS then
                local inReentryCooldown = (tonumber(state.lastExitedAt) or 0) > 0
                    and now > 0
                    and (now - state.lastExitedAt) < Discovery.REENTRY_COOLDOWN_SECONDS
                if not state.inside and not inReentryCooldown then
                    state.inside = true
                    Discovery.MarkDiscovered(traderID)
                    state.lastNotifiedAt = now
                    state.lastDistLabel = distLabel
                    state.lastLeaving = false
                    PC_Log.Raw("[DT][INFO] nearby_trader_entered trader="
                        .. tostring(traderID)
                        .. " dist=" .. tostring(distLabel))
                    notifyTraderNearby(traderID, record, actorID, distLabel, dist)
                    detectedCount = detectedCount + 1
                elseif state.inside and not alreadyTracked then
                    state.lastDistLabel = distLabel
                    state.lastLeaving = false
                    notifyTraderNearby(traderID, record, actorID, distLabel, dist)
                elseif state.inside and isShown and (state.lastDistLabel ~= distLabel or state.lastLeaving ~= false) then
                    state.lastDistLabel = distLabel
                    state.lastLeaving = false
                    local updated = Notification.UpdateSecondary
                        and Notification.UpdateSecondary(expectedID, distLabel, distanceColor(dist))
                    if updated ~= true then
                        notifyTraderNearby(traderID, record, actorID, distLabel, dist)
                    end
                end
            elseif dist <= Discovery.EXIT_RADIUS and state.inside then
                if isShown and (state.lastDistLabel ~= distLabel or state.lastLeaving ~= isLeaving) then
                    state.lastDistLabel = distLabel
                    state.lastLeaving = isLeaving
                    local updated = Notification.UpdateSecondary
                        and Notification.UpdateSecondary(expectedID, distLabel, distanceColor(dist))
                    if updated ~= true then
                        notifyTraderNearby(traderID, record, actorID, distLabel, dist)
                    end
                end
            elseif dist > Discovery.EXIT_RADIUS and state.inside then
                state.inside = false
                state.lastExitedAt = now
                state.lastDistLabel = nil
                state.lastLeaving = nil
                local distMod = coreDistance()
                if distMod and type(distMod.ClearCache) == "function" then
                    distMod.ClearCache(expectedID)
                end
                if bridge and type(bridge.CloseNearbyUI) == "function" then
                    bridge.CloseNearbyUI(traderID, "out_of_range")
                else
                    Notification.Dismiss(expectedID, { permanent = true })
                end
            end
        end
    end

    return detectedCount
end

local function onTick()
    local now = getTimeInMillis
        and (getTimeInMillis() / 1000) or 0
    if now > 0
        and (now - lastCheckTime)
            < Discovery.CHECK_INTERVAL_SECONDS
    then
        return
    end
    lastCheckTime = now
    Discovery.CheckNearbyTraders(nil, now)
end

if not Discovery.TickHookRegistered then
    local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
    if not tickBus then
        local mod = require "PsychopatzCore/Events/PC_TickBus"
        tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
    end
    if tickBus and type(tickBus.Subscribe) == "function" then
        Discovery.TickHookRegistered = true
        tickBus.Subscribe("dtabstract.nearby_discovery", onTick, { priority = 165 })
    end
end

return Discovery
