-- Shared Dynamic Trading map interaction surface.
-- Core owns the actor marker and hover card; DTCommon adds trader actions.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local function getPresentation()
    return DTCommon.TraderPresentation
        or require "DTCommon/DTCommon_TraderPresentation"
end

local function getManager()
    return DTCommon.TraderManager
        or require "DTCommon/DTCommon_TraderManager"
end
local ActorMap = require
    "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldActorMap"
local Host = require "PsychopatzCore/UI/Map/PC_MapHost"

local Interaction = DTCommon.TraderMapContext
    or {}
DTCommon.TraderMapContext = Interaction

local function viewAt(x, y)
    local hit = ActorMap and ActorMap.FindMarkerAt
        and ActorMap.FindMarkerAt(x, y, 3) or nil
    if not hit then return nil, nil end
    local metadata = hit.marker
        and type(hit.marker.hoverMetadata) == "table"
        and hit.marker.hoverMetadata or {}
    local traderID = metadata.traderID
    local Presentation = getPresentation()
    local view
    if Presentation and Presentation.GetTraderViewForActor then
        view = Presentation.GetTraderViewForActor(hit.actorID, false)
    end
    if not view and traderID and Presentation and Presentation.GetTraderView then
        view = Presentation.GetTraderView(traderID, false)
    end
    return view, hit
end

local function player()
    return getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
end

local function request(action, view)
    local Manager = getManager()
    if not view or not Manager or type(Manager.Request) ~= "function" then
        return false, "trader_manager_unavailable"
    end
    local isAbstract = tostring(view.provider or "") == "DTAbstract"
    local requestOptions = {
        mode = "nearby",
        player = player(),
        actorID = view.actorID,
        npcID = view.actorID,
    }
    if action == "talk" and isAbstract then
        requestOptions.sceneMode = "squad"
        requestOptions.fullView = true
    end
    local ok, reason = Manager.Request(action, view.traderID, requestOptions)
    if not ok and Manager.SetNotice then Manager.SetNotice(reason) end
    return ok, reason
end

local function addOption(context, title, callback)
    if not context or type(context.addOption) ~= "function" then
        return false
    end
    context:addOption(title, nil, callback)
    return true
end

local function knowledgeLabelFor(traderID, actorID, view)
    local Presentation = getPresentation()
    if Presentation and type(Presentation.ResolvePublicName) == "function" then
        local record = view and view.record or nil
        return Presentation.ResolvePublicName(traderID, actorID, record, {
            fallback = "Stranger",
            provider = view and view.provider or nil,
        })
    end
    return "Stranger"
end

local function requestActorTalk(actorID)
    local Bridge = DTAbstract and DTAbstract.CoreConversation or nil
    if not Bridge then
        local loaded = PC_Util.optionalRequire("DTAbstract/DTAbstract_CoreConversation")
        if type(loaded) == "table" then Bridge = loaded end
    end
    if Bridge and type(Bridge.Request) == "function" then
        return Bridge.Request("actor:" .. tostring(actorID), "map", {
            actorID = tostring(actorID),
            sceneMode = "squad",
            fullView = true,
        })
    end
    return false, "conversation_bridge_unavailable"
end

if Host and Host.Contexts and type(Host.Contexts.Register) == "function" then
    Host.Contexts.Register("DTCommon:TraderInteraction", {
        order = 70,
        available = function(_, x, y)
            local view, hit = viewAt(x, y)
            return view ~= nil or (hit ~= nil and hit.actorID ~= nil)
        end,
        augment = function(_, context, x, y)
            local view, hit = viewAt(x, y)
            if not context then return false end
            if not view then
                if not hit or not hit.actorID then return false end
                local label = knowledgeLabelFor(nil, hit.actorID, nil)
                return addOption(
                    context,
                    "Talk to " .. tostring(label),
                    function() requestActorTalk(hit.actorID) end
                )
            end
            local label = knowledgeLabelFor(view.traderID, view.actorID, view)
            local added = false
            if view.talkAvailable ~= false then
                added = addOption(
                    context,
                    "Talk to " .. tostring(label),
                    function() request("talk", view) end
                ) or added
            end
            if view.tradeAvailable ~= false then
                added = addOption(
                    context,
                    "Trade with " .. tostring(label),
                    function() request("trade", view) end
                ) or added
            end
            return added
        end,
    })
end

return Interaction
