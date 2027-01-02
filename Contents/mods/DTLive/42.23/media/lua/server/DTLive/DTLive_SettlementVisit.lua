if DTLive and DTLive.Enabled == false then return end
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

-- Owner: DTLive.Settlement
-- Responsibility: Server bridge from Project Hoomans travel/settlement arrivals into DTCommon settlement visits hub.
-- Public API: MarkTraderVisit, HandleHoomansSettlementArrival, StartTraderTravel, ArrivalHandler, RegisterArrivalHandler, HoomansArrivalListener, RegisterHoomansArrivalListener (+ _ProfilesAndGrowth).

DTLive = DTLive or {}
DTLive.Settlement = DTLive.Settlement or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ProfilesAndGrowth = require "DTLive/DTLive_SettlementVisit_ProfilesAndGrowth"
local Settlement = DTLive.Settlement
local Service = DTCommon and DTCommon.TraderService
local TraderWorld = DTCommon and DTCommon.TraderWorld
    or require "DTCommon/DTCommon_TraderWorld"
local ARRIVAL_ACTION = "dynamic_trading_settlement"
local MAX_ID_LENGTH = 192

local function text(value)
    if value == nil then return nil end
    value = tostring(value)
    return value ~= "" and value or nil
end

local function bounded(value, maximum)
    value = text(value) or ""
    maximum = tonumber(maximum) or MAX_ID_LENGTH
    if #value > maximum then return string.sub(value, 1, maximum) end
    return value
end

local function lowerText(value)
    value = text(value)
    return value and string.lower(value) or nil
end

local function worldAge()
    local gameTime = getGameTime and getGameTime() or nil
    if gameTime and type(gameTime.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(gameTime:getWorldAgeHours()) or 0)
    end
    return 0
end

local function activeCommunity(communityID)
    local communities = PNC and PNC.Communities or nil
    if not communities or type(communities.Get) ~= "function" then
        return nil, "settlement_identity_unavailable"
    end
    local community = communities.Get(communityID)
    if type(community) ~= "table"
        or tostring(community.id or "") ~= tostring(communityID or "")
        or community.status ~= "active"
    then
        return nil, "settlement_not_found"
    end
    return community
end

local I = {
    text = text,
    bounded = bounded,
    lowerText = lowerText,
    worldAge = worldAge,
    activeCommunity = activeCommunity,
}
ProfilesAndGrowth.Attach(Settlement, I)

local function settlementIDFor(action, journey)
    local metadata = journey and journey.metadata or nil
    local requested = action and (action.settlementID or action.communityID) or nil
    requested = requested or (metadata and (metadata.settlementID or metadata.communityID)) or nil
    if requested then
        local community, reason = activeCommunity(requested)
        if not community then return nil, reason end
        return bounded(community.id), nil
    end
    local factionID = (action and action.factionID) or (metadata and metadata.factionID) or nil
    if factionID then return Settlement.SettlementIDForFaction(factionID) end
    return nil, "settlement_required"
end

local function traderMatchesNPC(record, npcID)
    local members = type(record and record.m) == "table" and record.m or {}
    if tostring(record and (record.p or record.l) or "") == tostring(npcID or "") then
        return true
    end
    for index = 1, #members do
        if tostring(members[index]) == tostring(npcID or "") then
            return true
        end
    end
    return false
end

local function traderIDForNPC(npcID, requestedTraderID)
    local selected
    local requested = text(requestedTraderID)
    if not Service or type(Service.ForEach) ~= "function" then
        return nil, "trader_service_unavailable"
    end
    Service.ForEach(function(traderID, record)
        if selected or type(record) ~= "table" then return end
        if requested and tostring(traderID) ~= requested then return end
        if traderMatchesNPC(record, npcID) then selected = tostring(traderID) end
    end)
    if selected then return selected end
    return nil, requested and "trader_npc_mismatch" or "trader_not_found"
end

local function arrivalMemberIDs(details)
    local output, seen = {}, {}
    local group = details and details.group or nil
    local faction = details and details.faction or nil
    local source = group and (group.memberIds or group.memberIDs) or nil
    if type(source) == "table" then
        for key, value in pairs(source) do
            local npcID = type(key) == "number" and value or key
            if npcID and not seen[tostring(npcID)] then
                seen[tostring(npcID)] = true
                output[#output + 1] = tostring(npcID)
            end
        end
    end
    if #output == 0 and type(faction and faction.memberIDs) == "table" then
        for npcID, present in pairs(faction.memberIDs) do
            if present == true and not seen[tostring(npcID)] then
                seen[tostring(npcID)] = true
                output[#output + 1] = tostring(npcID)
            end
        end
    end
    PC_Util.sort(output)
    while #output > 24 do table.remove(output) end
    return output
end

local function traderIDForFaction(factionID, details)
    if not text(factionID) then return nil, "faction_required" end
    local requested = Settlement.TraderIDForFaction
        and Settlement.TraderIDForFaction(factionID)
        or "dt_" .. tostring(factionID)
    if requested and Service and type(Service.GetRecord) == "function" then
        local record = Service.GetRecord(requested)
        if record and tostring(record.g or "") == tostring(factionID) then
            return requested
        end
    end
    local memberIDs = arrivalMemberIDs(details)
    for index = 1, #memberIDs do
        local traderID = traderIDForNPC(memberIDs[index])
        if traderID then return traderID end
    end
    return nil, "trader_not_found"
end

local function visitIDFor(action, journey, traderID, settlementID)
    local requested = (action and action.visitID) or (journey and journey.journeyId) or nil
    requested = text(requested) or "arrival"
    return bounded("dt_settlement:" .. tostring(traderID)
        .. ":" .. tostring(settlementID) .. ":" .. requested, 128)
end

local function arrivalTime(action, journey)
    local value = (action and action.now)
        or (journey and journey.arrivedWorldHour)
        or (journey and journey.lastAdvancedWorldHour)
    return tonumber(value) or worldAge()
end

function Settlement.MarkTraderVisit(traderID, settlementID, options)
    options = type(options) == "table" and options or {}
    local resolved = text(settlementID or options.settlementID or options.communityID)
    local reason
    if not resolved and options.factionID then
        resolved, reason = Settlement.SettlementIDForFaction(options.factionID)
        if not resolved then return nil, reason end
    end
    if not resolved then return nil, "settlement_required" end

    local community
    community, reason = activeCommunity(resolved)
    if not community then return nil, reason end
    local market
    market, reason = I.provisionMarket(community)
    if not market then return nil, reason end

    if not TraderWorld or type(TraderWorld.Arrive) ~= "function" then
        return nil, "trader_world_unavailable"
    end
    return TraderWorld.Arrive(traderID, community.id, {
        visitID = options.visitID,
        journeyID = options.journeyID,
        now = options.now,
        exchange = options.exchange ~= false,
        restock = options.restock == true,
        earned = options.earned,
        available = options.available,
        cooldownHours = options.cooldownHours,
    })
end

local function arrivalVisitID(details, traderID, settlementID)
    local travel = details and details.travel or nil
    local faction = details and details.faction or nil
    local visit = faction and faction.mobile and faction.mobile.visit or nil
    local key = details and details.visitID or nil
    key = key or (travel and (travel.visitID or travel.id or travel.journeyId or travel.revision)) or nil
    key = key or (visit and visit.id) or nil
    if not key then return nil end
    return bounded("dt_settlement:" .. tostring(traderID)
        .. ":" .. tostring(settlementID) .. ":" .. tostring(key), 128)
end

local function handleHoomansSettlementArrival(details)
    local faction = details and details.faction or nil
    local community = details and details.community or nil
    if type(details) ~= "table" then return false, "arrival_context_missing" end
    if type(community) ~= "table" then return false, "settlement_community_missing" end
    local settlementID, reason = activeCommunity(community.id)
    if not settlementID then return false, reason end
    if type(faction) ~= "table" or not faction.id then
        return false, "mobile_faction_missing"
    end
    local traderID
    traderID, reason = traderIDForFaction(faction.id, details)
    if not traderID then return false, reason end
    local visitID = arrivalVisitID(details, traderID, settlementID.id)
    if not visitID then return false, "arrival_identity_missing" end
    -- Caravans replenish stock when visiting non-player NPC settlements;
    -- player-owned settlements only perform trade exchange.
    local allowRestock = not I.isPlayerOwnedSettlement(settlementID)
    local result
    result, reason = Settlement.MarkTraderVisit(traderID, settlementID.id, {
        visitID = visitID,
        now = details.at or worldAge(),
        exchange = true,
        restock = allowRestock,
    })
    if reason == "duplicate_visit" then return true, reason end
    if not result then return false, reason end
    return true, "settlement_visit"
end

Settlement.HandleHoomansSettlementArrival = handleHoomansSettlementArrival

function Settlement.StartTraderTravel(traderID, settlementID, request)
    local api = PNC and PNC.API and PNC.API.Travel or nil
    if not api or type(api.Start) ~= "function" then
        return nil, "travel_api_unavailable"
    end
    if DTCommon.Storage and type(DTCommon.Storage.IsAuthority) == "function"
        and DTCommon.Storage.IsAuthority() ~= true
    then
        return nil, "server_authority_required"
    end
    local record = Service and type(Service.GetRecord) == "function"
        and Service.GetRecord(traderID) or nil
    if not record then return nil, "trader_not_found" end
    local npcID = text(record.p or record.l)
    if not npcID then return nil, "trader_npc_missing" end
    local resolved, reason = activeCommunity(settlementID)
    if not resolved then return nil, reason end
    request = type(request) == "table" and request or {}
    local action = {}
    local source = type(request.arrivalAction) == "table" and request.arrivalAction or {}
    for key, value in pairs(source) do action[key] = value end
    action.type = ARRIVAL_ACTION
    action.traderID = bounded(traderID)
    action.settlementID = bounded(resolved.id)
    action.factionID = action.factionID or record.g
    if action.exchange == nil then action.exchange = request.exchange ~= false end
    request.ownerMod = request.ownerMod or "DynamicTrading"
    request.ownerRef = request.ownerRef or bounded(traderID)
    request.arrivalAction = action
    return api.Start(npcID, request)
end

local function arrivalHandler(record, journey, action)
    local npcID = record and record.id or nil
    local traderID, reason = traderIDForNPC(npcID, action and action.traderID)
    if not traderID then return false, reason end
    local settlementID
    settlementID, reason = settlementIDFor(action, journey)
    if not settlementID then return false, reason end
    local result
    result, reason = Settlement.MarkTraderVisit(traderID, settlementID, {
        visitID = visitIDFor(action, journey, traderID, settlementID),
        now = arrivalTime(action, journey),
        available = action and action.available,
        earned = action and action.earned,
        restock = action and action.restock,
        exchange = action and action.exchange == true,
    })
    if reason == "duplicate_visit" then return true, reason end
    if not result then return false, reason end
    return true, "settlement_visit"
end

Settlement.ARRIVAL_ACTION = ARRIVAL_ACTION
Settlement.ArrivalHandler = arrivalHandler

function Settlement.RegisterArrivalHandler()
    local api = PNC and PNC.API and PNC.API.Travel or nil
    local arrivals = PNC and PNC.Travel and PNC.Travel.Arrivals or nil
    if not api or type(api.RegisterArrivalHandler) ~= "function" then
        return false, "travel_arrival_api_unavailable"
    end
    local registered = api.RegisterArrivalHandler(ARRIVAL_ACTION, arrivalHandler)
    if registered and arrivals and type(arrivals.StrictActionTypes) == "table" then
        arrivals.StrictActionTypes[ARRIVAL_ACTION] = true
    end
    Settlement.ArrivalHandlerRegistered = registered == true
    return registered == true, registered and nil or "travel_arrival_registration_failed"
end

local function onHoomansSettlementArrival(details)
    return handleHoomansSettlementArrival(details)
end

Settlement.HoomansArrivalListener = onHoomansSettlementArrival

function Settlement.RegisterHoomansArrivalListener()
    local service = PNC and PNC.MobileSettlementVisitService or nil
    if not service or type(service.RegisterArrivalListener) ~= "function" then
        return false, "mobile_settlement_arrival_api_unavailable"
    end
    if Settlement.HoomansArrivalListenerRegistered then return true end
    local registered = service.RegisterArrivalListener(onHoomansSettlementArrival)
    Settlement.HoomansArrivalListenerRegistered = registered == true
    return registered == true, registered and nil or "mobile_settlement_arrival_registration_failed"
end

Settlement.RegisterArrivalHandler()
Settlement.RegisterHoomansArrivalListener()
Settlement.RegisterScavengeListener()

local function onSettlementVisitReady()
    Settlement.RegisterArrivalHandler()
    Settlement.RegisterHoomansArrivalListener()
    Settlement.RegisterScavengeListener()
end

if not Settlement.ArrivalStartHookRegistered then
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    if readiness and type(readiness.OnSimulationReady) == "function" then
        Settlement.ArrivalStartHookRegistered = true
        Settlement.HoomansArrivalStartHookRegistered = true
        readiness.OnSimulationReady("dtlive.settlement_visit", onSettlementVisitReady, 78)
    elseif Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Settlement.ArrivalStartHookRegistered = true
        Settlement.HoomansArrivalStartHookRegistered = true
        Events.OnGameStart.Add(onSettlementVisitReady)
    end
end

return Settlement
