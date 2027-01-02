-- Compact zero-cost-when-closed Lifecycle & Posture Preview Lab controls for
-- DTCommon_TraderManager (also reachable via DTAbstract_DebugHub).
-- Zero OnTick polling; executes ONLY when user clicks a debug toolbar button.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderManagerLifecycleLab = DTCommon.TraderManagerLifecycleLab or {}

local Lab = DTCommon.TraderManagerLifecycleLab

local HOURS = { 8.0, 13.0, 18.5, 22.5, 2.0 }

function Lab.AttachToolbar(win, addButton)
    if not win or type(addButton) ~= "function" then return nil end
    win._labHourIdx = 1
    local y = 44
    win.labHourBtn = addButton(win, "LAB_CYCLE_HOUR", "Clock: 08:00", 310, y, 102)
    win.labParkedBtn = addButton(win, "LAB_OPEN_PARKED", "Squad: Parked", 418, y, 110)
    win.labEnRouteBtn = addButton(win, "LAB_OPEN_ENROUTE", "Squad: EnRoute", 534, y, 118)
    win.labAlertBtn = addButton(win, "LAB_TEST_OUTQUICK", "Test OutQuick", 658, y, 112)
    return true
end

local function pickFirstTrader(win)
    local list = win and win.traders or nil
    if type(list) == "table" and #list > 0 then return list[1] end
    return nil
end

function Lab.HandleButton(win, id, manager)
    if id == "LAB_CYCLE_HOUR" then
        win._labHourIdx = ((tonumber(win._labHourIdx) or 1) % #HOURS) + 1
        local h = HOURS[win._labHourIdx]
        local clock = PsychopatzCore and PsychopatzCore.WorldClock or nil
        if clock and type(clock.SetTestWorldAgeHours) == "function" then
            clock.SetTestWorldAgeHours(24 + h)
        end
        if win.labHourBtn and win.labHourBtn.setTitle then
            win.labHourBtn:setTitle(string.format("Clock: %04.1f", h))
        end
        if manager and manager.SetNotice then
            manager.SetNotice("Lifecycle Lab clock override set to " .. tostring(h) .. "h")
        end
        return true
    end

    if id == "LAB_OPEN_PARKED" or id == "LAB_OPEN_ENROUTE" then
        local row = pickFirstTrader(win)
        if not row then
            if manager and manager.SetNotice then manager.SetNotice("No trader caravan available") end
            return true
        end
        local travelState = (id == "LAB_OPEN_ENROUTE") and "en_route" or "parked"
        local conv = DTCommon and DTCommon.TraderConversation or nil
        if conv and type(conv.Open) == "function" then
            conv.Open(row.traderID, row.actorID, {
                mode = "nearby",
                sceneMode = "squad",
                fullView = true,
                travelState = travelState,
                provider = row.provider,
            })
        end
        return true
    end

    if id == "LAB_TEST_OUTQUICK" then
        local core = PsychopatzCore and PsychopatzCore.Conversation or nil
        local inst = core and core.instance or nil
        if inst and inst.squadStage and type(inst.squadStage.applyAlertStance) == "function" then
            inst.squadStage:applyAlertStance(true, { text = "Lifecycle Lab: threat scramble test!" })
            if manager and manager.SetNotice then manager.SetNotice("Triggered SquadStage OutQuick scramble") end
        elseif manager and manager.SetNotice then
            manager.SetNotice("Open a SquadStage caravan view first")
        end
        return true
    end

    return false
end

return Lab
