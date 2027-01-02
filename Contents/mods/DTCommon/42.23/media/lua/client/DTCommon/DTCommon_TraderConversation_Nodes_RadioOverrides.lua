-- Owner: DTCommon.TraderConversationNodes
-- Responsibility: Radio & incoming-call landing overrides (nearby radio, rendezvous calls, sourcing found, ad broadcast, guard pickup).
-- Public API: Attach(M) attaches M.ApplyRadioAndCallOverrides(landing, params).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local DepartureConvo = require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"

local Module = {}

function Module.Attach(M)
    function M.ApplyRadioAndCallOverrides(landing, params)
        local channel = params.channel
        local options = params.options
        local traderID = params.traderID
        local actorID = params.actorID
        local leaderID = params.leaderID
        local record = params.record
        local relationship = params.relationship
        local semanticOptions = params.semanticOptions
        local signalInfo = params.signalInfo
        local conversationContext = params.conversationContext

        if channel.isRemote and channel.nearbyLive == true then
            landing.nodes.landing.npc = "I can literally see you holding that radio right over there. Walk over if you want to talk business."
            local prevChoices = landing.nodes.landing.choices
            landing.nodes.landing.choices = function(liveCtx, session)
                local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
                local out = {
                    {
                        id = "dt.radio.nearby_testing",
                        text = "Just testing the radio.",
                        utterance = "Relax, just checking the frequency.",
                        order = 2,
                        response = "Well it works. Come talk to me in person if you're actually buying.",
                    },
                    {
                        id = "dt.radio.nearby_trade_handoff",
                        text = "Fair point - let's trade.",
                        utterance = "Fair point - let's do business face-to-face.",
                        log = false,
                        suppressNextPrompt = true,
                        order = 3,
                        action = function()
                            local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                            if core and type(core.CloseInline) == "function" then
                                core.CloseInline("handoff_trade")
                            end
                            local client = DTCommon and DTCommon.Client or nil
                            if client and type(client.OpenTrader) == "function" then
                                return client.OpenTrader(traderID, {
                                    mode = "trade",
                                    accessMode = "physical",
                                    actorID = actorID,
                                    npcID = actorID,
                                    provider = semanticOptions.provider,
                                })
                            end
                            return false
                        end,
                    },
                }
                for i = 1, #list do out[#out + 1] = list[i] end
                return out
            end
        elseif channel.isRemote and type(options.incomingCall) == "table" then
            local incCall = options.incomingCall
            local callType = tostring(incCall.callType or "")
            local incMeta = type(incCall.meta) == "table" and incCall.meta or {}
            if callType == "dt.rendezvous_approaching" then
                landing.nodes.landing.npc = type(DialogueLines.RendezvousCallApproaching) == "function"
                    and DialogueLines.RendezvousCallApproaching(incMeta, relationship, actorID .. ":rv_app")
                    or "Coming up the road toward your spot - area clear for us to pull in?"
                local prevChoices = landing.nodes.landing.choices
                landing.nodes.landing.choices = function(liveCtx, session)
                    local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
                    local out = {
                        {
                            id = "dt.rv_call.all_clear",
                            text = "All clear - pull right up.",
                            utterance = "All clear here - pull right up to my coordinates.",
                            order = 2,
                            response = "Copy that - keeping the pace up. See you in a few.",
                        },
                        {
                            id = "dt.rv_call.meet_on_road",
                            text = "Hold up - I'll come meet you on the road.",
                            utterance = "Hold on - I'll walk out and meet you on the road.",
                            variant = "warning",
                            order = 3,
                            response = "Works for me - follow my signal and wave us down when you spot the crew.",
                            afterResponse = function()
                                local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
                                if swc and type(swc.AddTracked) == "function" then
                                    swc.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
                                end
                                local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
                                if nav and type(nav.NavigateTo) == "function" then
                                    nav.NavigateTo(actorID)
                                end
                                return false
                            end,
                        },
                        {
                            id = "dt.rv_call.abort_too_hot",
                            text = "Abort! Too hot here - call off the meet.",
                            utterance = "Abort! Area's too hot right now - call off the meet and stay safe.",
                            variant = "danger",
                            order = 4,
                            response = function() return Topics.CancelRendezvous(traderID) end,
                        },
                    }
                    for i = 1, #list do out[#out + 1] = list[i] end
                    return out
                end
            elseif callType == "dt.rendezvous_arrived" then
                local arrLine = type(DialogueLines.RendezvousCallArrived) == "function"
                    and DialogueLines.RendezvousCallArrived(incMeta, relationship, actorID .. ":rv_arr")
                    or "We're right outside your coordinates with the packs ready. Come meet us before we roll out."
                if type(incMeta.reservedItems) == "table" and #incMeta.reservedItems > 0 then
                    local firstHeld = incMeta.reservedItems[1]
                    local hName = type(firstHeld) == "table" and tostring(firstHeld.displayName or firstHeld.fullType or "") or ""
                    if hName ~= "" then
                        arrLine = arrLine .. " Still holding that " .. hName .. " off the shelf for you."
                    end
                end
                landing.nodes.landing.npc = arrLine
                local prevChoices = landing.nodes.landing.choices
                landing.nodes.landing.choices = function(liveCtx, session)
                    local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
                    local out = {
                        {
                            id = "dt.rv_call.guide_me",
                            text = "On my way out - guide me to you.",
                            utterance = "On my way out now - keep your radio keyed so I can spot you.",
                            variant = "warning",
                            order = 2,
                            response = "Copy - keeping the signal live right here. Follow the marker and come look through the packs.",
                            afterResponse = function()
                                local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
                                if swc and type(swc.AddTracked) == "function" then
                                    swc.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
                                end
                                local nav = PsychopatzCore and PsychopatzCore.MapTrackingNavigator or nil
                                if nav and type(nav.NavigateTo) == "function" then
                                    nav.NavigateTo(actorID)
                                end
                                return false
                            end,
                        },
                        {
                            id = "dt.rv_call.give_minutes",
                            text = "Give me a couple minutes.",
                            utterance = "Hold tight - give me a couple minutes to grab my gear.",
                            order = 3,
                            response = "No rush, just don't leave us hanging out in the open all day.",
                        },
                        {
                            id = "dt.rv_call.cant_make_it",
                            text = "Can't make it - sorry, head out.",
                            utterance = "Something came up and I can't make it out - go ahead and head out.",
                            variant = "danger",
                            order = 4,
                            response = function() return Topics.CancelRendezvous(traderID) end,
                        },
                    }
                    for i = 1, #list do out[#out + 1] = list[i] end
                    return out
                end
            elseif callType == "dt.rendezvous_departing_soon" then
                if DepartureConvo and type(DepartureConvo.ApplyDepartingSoonCallOverride) == "function" then
                    DepartureConvo.ApplyDepartingSoonCallOverride(landing, {
                        traderID = traderID,
                        actorID = actorID,
                        incMeta = incMeta,
                        conversationContext = conversationContext,
                    })
                end
            elseif callType == "dt.sourcing_found" then
                local itemLabel = tostring(incMeta.itemLabel or "that gear")
                landing.nodes.landing.npc = "Good news over the airwaves - managed to source " .. itemLabel
                    .. " for you at my last stop. Want me to hold it and head your way?"
                local prevChoices = landing.nodes.landing.choices
                landing.nodes.landing.choices = function(liveCtx, session)
                    local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
                    local out = {
                        {
                            id = "dt.src_call.hold_and_head",
                            text = "Hold it & head my way",
                            utterance = "Hold " .. itemLabel .. " and head my way.",
                            variant = "warning",
                            order = 2,
                            response = "Keeping " .. itemLabel .. " tucked aside - checking my map for your coordinates.",
                            afterResponse = function()
                                return Topics.DispatchRendezvousQuote(traderID) == true
                            end,
                        },
                        {
                            id = "dt.src_call.where_are_you",
                            text = "Where are you right now?",
                            utterance = "Where are you right now?",
                            order = 3,
                            response = function()
                                return Topics.WhereaboutsResponse(traderID, record, { relationship = relationship })
                            end,
                        },
                        {
                            id = "dt.src_call.catch_next_stop",
                            text = "Save it - I'll catch you at your next stop",
                            utterance = "Hold onto it for now - I'll catch you at your next stop.",
                            order = 4,
                            response = "Copy that - keeping " .. itemLabel .. " in the side pack until we cross paths.",
                        },
                    }
                    for i = 1, #list do out[#out + 1] = list[i] end
                    return out
                end
            end
        elseif channel.isRemote and type(options.adBroadcast) == "table" then
            local ad = options.adBroadcast
            local itemsTxt = tostring(ad.itemsText or (ad.featuredItem and ad.featuredItem.displayName) or "fresh supplies")
            local featName = tostring((ad.featuredItem and ad.featuredItem.displayName) or itemsTxt)
            local wmMod = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/NLU/PC_ConvoWorkingMemory")
            if type(wmMod) ~= "table" then
                wmMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
                    and PsychopatzCore.ConvoEngine.NLU.WorkingMemory or nil
            end
            if type(ad.featuredItem) == "table" and wmMod and type(wmMod.SetTradeFocus) == "function"
                and type(conversationContext) == "table" and type(conversationContext.workingMemory) == "table"
            then
                wmMod.SetTradeFocus(conversationContext.workingMemory, ad.featuredItem)
            end
            local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
            local cbLine = (dlg and type(dlg.HasPool) == "function" and dlg.HasPool("dt.trader.advertise"))
                and dlg.Select("dt.trader.advertise", {
                    topic = "ad_callback",
                    bondClass = type(conversationContext) == "table" and conversationContext.bondClass or nil,
                    isEstranged = type(conversationContext) == "table" and conversationContext.isEstranged == true or false,
                }, { ["ad.items"] = itemsTxt }, tostring(actorID) .. ":ad_cb")
                or ("Copy that - caught my broadcast on the band? Still got " .. itemsTxt .. " packed and ready to move.")
            landing.nodes.landing.npc = cbLine
            local prevChoices = landing.nodes.landing.choices
            landing.nodes.landing.choices = function(liveCtx, session)
                local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
                local out = {
                    {
                        id = "dt.ad.ask_price",
                        text = "How much for " .. featName .. "?",
                        utterance = "How much for " .. featName .. "?",
                        order = 2,
                        response = function()
                            local qa = DTCommon and DTCommon.TraderConvoStockQA or nil
                            if qa and type(qa.QuoteItemOrFluid) == "function" then
                                local q = qa.QuoteItemOrFluid(traderID, "How much for " .. featName .. "?", conversationContext)
                                return type(q) == "table" and q.text or q
                            end
                            return "Fair price on the counter - come take a look."
                        end,
                    },
                    {
                        id = "dt.ad.hold_and_head",
                        text = "Hold " .. featName .. " & head my way",
                        utterance = "Hold " .. featName .. " and head my way.",
                        variant = "warning",
                        order = 3,
                        response = "Setting " .. featName .. " aside while I check my map for your coordinates.",
                        afterResponse = function()
                            return Topics.DispatchRendezvousQuote(traderID) == true
                        end,
                    },
                }
                for i = 1, #list do out[#out + 1] = list[i] end
                return out
            end
        elseif channel.isRemote and options.radioGuardPickup == true and leaderID ~= "" and leaderID ~= actorID then
            local pickup = TraderReferral.PerformRadioGuardPickup(conversationContext, record, actorID, leaderID, {
                provider = semanticOptions.provider, relationship = relationship, resolveActor = Context.ResolveActorReference,
            })
            landing.nodes.landing.npc = DialogueLines.ApplySignalFlavor(pickup.text, signalInfo, actorID)
        elseif channel.isRemote and signalInfo and type(landing.nodes.landing.npc) == "string" then
            landing.nodes.landing.npc = DialogueLines.ApplySignalFlavor(landing.nodes.landing.npc, signalInfo, actorID)
        end
    end
end

return Module
