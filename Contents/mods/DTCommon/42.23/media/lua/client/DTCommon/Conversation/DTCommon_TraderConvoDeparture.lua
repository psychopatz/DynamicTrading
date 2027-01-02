-- Client conversation helper for DynamicTrading departure Q&A, packing_up urgent
-- greetings, dt.rendezvous_departing_soon incoming radio calls, and unified
-- wrappers retiring split dt.trade_window / dt.delay_rendezvous / dt.cancel_rendezvous.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 210 LOC).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderConvoDeparture = DTCommon.TraderConvoDeparture or {}

local M = DTCommon.TraderConvoDeparture
local Departure = require "PsychopatzCore/Actors/PC_ActorDeparture"
local Format = require "PsychopatzCore/Actors/PC_ActorDeparture_Format"
local CoreTopics = require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics"

PC_Util.optionalRequire("DTCommon/Dialogue/Social/trader_departure")

local function resolveSchedule(traderID, actorID, ctx)
    local targetID = tostring(actorID or traderID or "")
    if targetID == "" then return nil end
    local client = PsychopatzCore and rawget(PsychopatzCore, "ActorDepartureClient") or nil
    if type(client) == "table" and type(client.GetSchedule) == "function" then
        local snap = client.GetSchedule(targetID, ctx)
        if snap then return snap end
    end
    return Departure.ResolveSchedule(targetID, ctx)
end

function M.ResolvePackingGreeting(traderID, actorID, ctx)
    local snap = resolveSchedule(traderID, actorID, ctx)
    if not snap or snap.stage ~= "packing_up" then return nil end
    return Format.SelectLine("opening_urgent", snap, ctx, nil, nil, tostring(actorID or traderID) .. ":open_pack")
end

function M.AnswerTradeWindow(traderID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    if ctx.isTradeLockedOut == true then
        local lockedSnap = { actorID = tostring(ctx.actorID or traderID or "trader"), status = "departing", stage = "rolling_out", dialogueDomain = "trader" }
        return Format.SelectLine("bad_mood", lockedSnap, ctx, nil, nil, tostring(traderID) .. ":locked_win")
            or "Packs are strapped down - catch me at my next stop."
    end
    local qCtx = {}
    for k, v in pairs(ctx) do qCtx[k] = v end
    qCtx.traderID = traderID
    qCtx.actorID = qCtx.actorID or traderID
    qCtx.isTrader = true
    return CoreTopics.AnswerAskDeparture(qCtx)
end

function M.HandleDelayRendezvous(traderID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local qCtx = {}
    for k, v in pairs(ctx) do qCtx[k] = v end
    qCtx.traderID = traderID
    qCtx.actorID = qCtx.actorID or traderID
    qCtx.isTrader = true
    return CoreTopics.HandleExtendStay(qCtx)
end

function M.HandleCancelRendezvous(traderID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local qCtx = {}
    for k, v in pairs(ctx) do qCtx[k] = v end
    qCtx.traderID = traderID
    qCtx.actorID = qCtx.actorID or traderID
    qCtx.isTrader = true
    local res = CoreTopics.HandleDismissPolite(qCtx)
    if type(res) == "table" and res.branch ~= "DEPARTURE_DISMISS_CONFIRM" then
        local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
        if swc and type(swc.RemoveTracked) == "function" and qCtx.actorID then
            pcall(swc.RemoveTracked, qCtx.actorID, { onlyPinnedBy = "auto_rendezvous" })
        end
    end
    return res
end

function M.ApplyDepartingSoonCallOverride(landing, params)
    local traderID = params.traderID
    local actorID = params.actorID
    local incMeta = type(params.incMeta) == "table" and params.incMeta or {}
    local ctx = type(params.conversationContext) == "table" and params.conversationContext or {}
    local snap = resolveSchedule(traderID, actorID, ctx) or {
        actorID = actorID, status = "parked", stage = "packing_up",
        kind = "rendezvous", canExtend = incMeta.canExtend ~= false, dialogueDomain = "trader",
    }
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    local dCtx, tokens = Format.BuildDialogueContext(snap, ctx)
    local line = (dlg and type(dlg.HasPool) == "function" and dlg.HasPool("dt.trader.rv_call_departing_soon"))
        and dlg.Select("dt.trader.rv_call_departing_soon", dCtx, tokens, tostring(actorID) .. ":rv_dep_soon")
        or Format.SelectLine("packing_up", snap, ctx, nil, nil, tostring(actorID) .. ":rv_dep_soon")
        or "Strapping down the packs at your coordinates - speak up now or we're rolling out."
    landing.nodes.landing.npc = line

    local prevChoices = landing.nodes.landing.choices
    landing.nodes.landing.choices = function(liveCtx, session)
        local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
        local out = {
            {
                id = "dt.rv_call.on_my_way_dep",
                text = "On my way - heading out to you right now.",
                utterance = "I'm on my way out right now - keep your radio live.",
                variant = "warning",
                order = 2,
                response = function()
                    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool("dt.trader.rv_call_on_my_way_dep") then
                        local omw = dlg.Select("dt.trader.rv_call_on_my_way_dep", dCtx, tokens, tostring(actorID) .. ":rv_omw_dep")
                        if type(omw) == "string" and omw ~= "" then return omw end
                    end
                    return Format.SelectLine("packing_up", snap, ctx, nil, nil, tostring(actorID) .. ":rv_omw_fb")
                end,
                afterResponse = function()
                    local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
                    if swc and type(swc.AddTracked) == "function" then
                        swc.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
                    end
                    local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
                    if nav and type(nav.NavigateTo) == "function" then nav.NavigateTo(actorID) end
                    return false
                end,
            },
        }
        if snap.canExtend == true then
            out[#out + 1] = {
                id = "dt.rv_call.extend_wait",
                text = "Wait a little longer - I got held up.",
                utterance = "Can you wait a little longer?",
                variant = "primary",
                order = 3,
                response = function()
                    local r = M.HandleDelayRendezvous(traderID, ctx)
                    return type(r) == "table" and r.text or r
                end,
            }
        end
        out[#out + 1] = {
            id = "dt.rv_call.call_it_off_dep",
            text = "Call it off - go ahead and head out.",
            utterance = "We're all set, you can head out.",
            variant = "danger",
            order = 4,
            response = function()
                local r = M.HandleCancelRendezvous(traderID, ctx)
                return type(r) == "table" and r.text or r
            end,
        }
        for i = 1, #list do out[#out + 1] = list[i] end
        return out
    end
end

function M.AppendLandingChoices(choices, params)
    if type(choices) ~= "table" or type(params) ~= "table" then return choices end
    if params.role == "guard" or params.role == "caravan_guard" then return choices end
    local snap = resolveSchedule(params.traderID, params.actorID, params.context)
    if not snap or snap.status == "resident" then return choices end

    if snap.stage == "packing_up" then
        choices[#choices + 1] = {
            id = "dt.departure.packing_urgent",
            text = "Heading out soon?",
            utterance = "When are you leaving?",
            variant = "warning",
            next = "landing",
            suppressNextPrompt = true,
            order = 9,
            response = function() return M.AnswerTradeWindow(params.traderID, params.context) end,
        }
        if snap.canExtend == true then
            choices[#choices + 1] = {
                id = "dt.departure.extend_stay",
                text = "Hold off rolling out a bit longer?",
                utterance = "Can you wait a little longer?",
                variant = "primary",
                next = "landing",
                suppressNextPrompt = true,
                order = 10,
                response = function()
                    local r = M.HandleDelayRendezvous(params.traderID, params.context)
                    return type(r) == "table" and r.text or r
                end,
            }
        end
    end
    return choices
end

return M
