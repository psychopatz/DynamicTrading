-- Shared Dynamic Trading trader notification payloads.
--
-- Core owns the bounded toast queue and portrait widget.  This module owns
-- the trader-facing payload and actions so DTAbstract and DTLive cannot
-- drift into separate notification contracts.

DTCommon = DTCommon or {}
DTCommon.TraderNotification = DTCommon.TraderNotification or {}

local Notification = DTCommon.TraderNotification
Notification.SelectionByID = Notification.SelectionByID or {}
local Presentation = DTCommon.TraderPresentation
    or require "DTCommon/DTCommon_TraderPresentation"

local function coreClient()
    local ok, value = pcall(
        require,
        "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
    )
    return ok and type(value) == "table" and value or nil
end

local function toastSurface()
    local toast = PsychopatzCore
        and PsychopatzCore.ActorNotifications
    if toast and type(toast.Show) == "function" then return toast end
    local ok, value = pcall(
        require,
        "PsychopatzCore/UI/PsychopatzActorNotificationToast"
    )
    if ok and type(value) == "table" then return value end
    return nil
end

local function traderManager()
    local manager = DTCommon and DTCommon.TraderManager or nil
    if manager then return manager end
    local ok, value = pcall(
        require,
        "DTCommon/DTCommon_TraderManager"
    )
    return ok and value or nil
end

local function viewFor(traderID, actorID)
    if actorID and type(Presentation.GetTraderViewForActor) == "function" then
        local view = Presentation.GetTraderViewForActor(actorID, false)
        if view then return view end
    end
    if type(Presentation.GetTraderView) == "function" then
        return Presentation.GetTraderView(traderID, false)
    end
    return nil
end

local function rosterFor(traderID)
    if type(Presentation.ListTraderViews) ~= "function" then
        return {}
    end
    local rows = Presentation.ListTraderViews(false) or {}
    local roster = {}
    for _, row in ipairs(rows) do
        if row and tostring(row.traderID or "") == tostring(traderID) then
            roster[#roster + 1] = row
        end
    end
    return roster
end

local function nextRosterView(traderID, actorID)
    local roster = rosterFor(traderID)
    if #roster < 2 then return nil end
    local currentIndex
    for index, row in ipairs(roster) do
        if tostring(row.actorID or "") == tostring(actorID or "") then
            currentIndex = index
            break
        end
    end
    if not currentIndex then return roster[1] end
    local nextIndex = currentIndex + 1
    if nextIndex > #roster then nextIndex = 1 end
    return roster[nextIndex]
end

local function rosterViewFor(traderID, actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil end
    for _, row in ipairs(rosterFor(traderID)) do
        if tostring(row.actorID or "") == actorID then return row end
    end
    return nil
end

local function badgeFor(view)
    local faction = view and view.factionPresentation or nil
    if type(faction) ~= "table" then return nil end
    return faction.badge or faction
end

local function publicNameFor(traderID, actorID, view, fallback)
    if Presentation and type(Presentation.ResolvePublicName) == "function" then
        local record = view and view.record or nil
        return Presentation.ResolvePublicName(traderID, actorID, record, {
            fallback = fallback,
            provider = view and view.provider or nil,
        })
    end
    return tostring(view and view.name or fallback or traderID or "Dynamic Trading")
end

local function actionFor(actionID, label, traderID, actorID, options)
    return {
        id = actionID,
        label = label,
        callback = function()
            local manager = traderManager()
            if not manager or type(manager.Request) ~= "function" then
                return false, "trader_manager_unavailable"
            end
            local ok, reason = manager.Request(
                actionID,
                traderID,
                {
                    mode = options.mode or "nearby",
                    actorID = actorID,
                    npcID = actorID,
                    provider = options.provider,
                    sceneMode = options.sceneMode,
                    fullView = options.fullView,
                    backgroundID = options.backgroundID,
                }
            )
            if not ok and type(manager.SetNotice) == "function" then
                manager.SetNotice(reason)
            end
            return ok, reason
        end,
    }
end

function Notification.Build(traderID, message, options)
    traderID = tostring(traderID or "")
    if type(message) == "table" and options == nil then
        options = message
        message = options.message
    end
    options = type(options) == "table" and options or {}
    local id = tostring(options.id or options.notificationID or "")
    if id == "" then
        id = "dt_trader:" .. traderID .. ":leader"
    end
    local selectedActorID = options.actorID
    if options.preserveSelection == true then
        local remembered = Notification.SelectionByID[id]
        if remembered and rosterViewFor(traderID, remembered) then
            selectedActorID = remembered
        elseif remembered then
            Notification.SelectionByID[id] = nil
        end
    end
    local view = viewFor(traderID, selectedActorID)
    local actorID = tostring(selectedActorID
        or view and view.actorID or "")
    if actorID == "" then actorID = nil end
    local portraitSpec = options.portraitSpec
        or view and view.portraitSpec or nil
    if not portraitSpec and actorID then
        local client = coreClient()
        local actor = client and client.GetActor
            and client.GetActor(actorID) or nil
        if client and type(client.GetPortraitSpec) == "function" then
            portraitSpec = client.GetPortraitSpec(actor or actorID)
        end
    end

    if options.preserveSelection == true and actorID then
        Notification.SelectionByID[id] = actorID
    end

    local actions = {}
    if type(options.actions) == "table" then
        for index = 1, math.min(#options.actions, 2) do
            actions[#actions + 1] = options.actions[index]
        end
    else
        if options.includeTalk ~= false then
            actions[#actions + 1] = actionFor(
                "talk", tostring(options.talkLabel or "Talk"), traderID, actorID, options)
        end
        if options.includeTrade == true
            and view and view.tradeAvailable ~= false
        then
            actions[#actions + 1] = actionFor(
                "trade", "Trade", traderID, actorID, options)
        end
        if options.includeNext == true and #actions < 2 then
            local nextView = nextRosterView(traderID, actorID)
            if nextView then
                actions[#actions + 1] = {
                    id = "next",
                    label = tostring(options.nextLabel or "Next"),
                    callback = function()
                        local nextActorID = tostring(nextView.actorID or "")
                        if nextActorID == "" then
                            return false, "trader_roster_actor_missing"
                        end
                        local nextFallback = (nextView.isLeader == false)
                            and "Guard" or "Unknown Trader"
                        local nextName = publicNameFor(
                            traderID, nextActorID, nextView, nextFallback
                        )
                        local nextMessage = options.nextMessage
                        if type(nextMessage) ~= "string"
                            or nextMessage == ""
                        then
                            if options.mode == "nearby" then
                                nextMessage = nextName
                                    .. " is operating nearby."
                            else
                                nextMessage = "You are speaking with "
                                    .. nextName .. "."
                            end
                        end
                        local nextOptions = {}
                        for key, value in pairs(options) do
                            nextOptions[key] = value
                        end
                        nextOptions.id = id
                        nextOptions.actorID = nextActorID
                        nextOptions.name = nil
                        nextOptions.message = nextMessage
                        nextOptions.includeNext = true
                        nextOptions.preserveSelection = true
                        Notification.SelectionByID[id] = nextActorID
                        local shown, reason = Notification.Show(
                            traderID,
                            nextMessage,
                            nextOptions
                        )
                        return shown, reason
                    end,
                }
            end
        end
    end

    local nameFallback = options.name
        or ((view and view.isLeader == false) and "Guard" or "Unknown Trader")
    return {
        id = id,
        actorID = actorID,
        name = publicNameFor(traderID, actorID, view, nameFallback),
        message = tostring(message or options.message or ""),
        secondary = options.secondary,
        secondaryColor = type(options.secondaryColor) == "table" and options.secondaryColor or nil,
        portraitSpec = portraitSpec,
        factionBadge = options.factionBadge or badgeFor(view),
        persistent = options.persistent == true,
        durationMs = options.durationMs,
        actions = actions,
    }
end

local function ensureKnowledgeSync()
    if Notification._knowledgeSubscribed then return end
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if not akClient or type(akClient.Subscribe) ~= "function" then return end
    Notification._knowledgeSubscribed = true
    akClient.Subscribe(function(actorID)
        local key = tostring(actorID or "")
        if key == "" then return end
        local view = Presentation and type(Presentation.GetTraderViewForActor) == "function"
            and Presentation.GetTraderViewForActor(key, false) or nil
        if not view or not view.traderID then return end
        local toastID = "dt_nearby:" .. tostring(view.traderID)
        local toast = toastSurface()
        if not toast or type(toast.Update) ~= "function" then return end
        local tracked = (type(toast.IsShown) == "function" and toast.IsShown(toastID))
            or (type(toast.IsStored) == "function" and toast.IsStored(toastID))
            or (toast.instance and toast.instance.notification
                and tostring(toast.instance.notification.id or "") == toastID)
        if not tracked then return end
        local selectedActorID = Notification.SelectionByID[toastID] or view.actorID or key
        local selectedView = viewFor(view.traderID, selectedActorID) or view
        local fallback = (selectedView and selectedView.isLeader == false) and "Guard" or "Unknown Trader"
        local displayName = publicNameFor(view.traderID, selectedActorID, selectedView, fallback)
        local existing = toast.Stored and toast.Stored[toastID] or nil
        local isAbstract = tostring(
            (selectedView and selectedView.provider) or view.provider or ""
        ) == "DTAbstract"
        toast.Update(toastID, Notification.Build(view.traderID, tostring(displayName) .. " is operating nearby.", {
            id = toastID,
            actorID = selectedActorID,
            secondary = existing and existing.secondary or nil,
            secondaryColor = existing and existing.secondaryColor or nil,
            includeNext = false,
            mode = "nearby",
            talkLabel = isAbstract and "Meet" or "Talk",
            sceneMode = isAbstract and "squad" or nil,
            fullView = isAbstract and true or nil,
            persistent = true,
            preserveSelection = true,
        }))
    end)
end

function Notification.Show(traderID, message, options)
    ensureKnowledgeSync()
    local definition = Notification.Build(traderID, message, options)
    local toast = toastSurface()
    if not toast then return false, "actor_notification_unavailable" end
    if type(toast.Update) == "function" then
        local updated = toast.Update(definition.id, definition)
        if updated == true then return true, definition end
    end
    if type(toast.Show) ~= "function" then
        return false, "actor_notification_unavailable"
    end
    local shown, reason = toast.Show(definition)
    return shown, reason or definition
end

ensureKnowledgeSync()

function Notification.UpdateSecondary(notificationID, secondary, secondaryColor)
    local toast = toastSurface()
    if not toast or type(toast.UpdateSecondary) ~= "function" then
        return false, "actor_notification_unavailable"
    end
    return toast.UpdateSecondary(notificationID, secondary, secondaryColor)
end

function Notification.Dismiss(notificationID, options)
    local permanent = type(options) == "table" and options.permanent == true
    if permanent then
        Notification.SelectionByID[tostring(notificationID or "")] = nil
    end
    local toast = toastSurface()
    if not toast then
        return false, "actor_notification_unavailable"
    end
    if permanent and type(toast.Remove) == "function" then
        return toast.Remove(notificationID)
    end
    if type(toast.Dismiss) ~= "function" then
        return false, "actor_notification_unavailable"
    end
    return toast.Dismiss(notificationID, nil, permanent)
end

return Notification
