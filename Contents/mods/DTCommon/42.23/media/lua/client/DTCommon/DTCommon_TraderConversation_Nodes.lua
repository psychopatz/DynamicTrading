-- Greeting resolution, secondary conversation nodes (about_you, identity_exchange,
-- gift_offer, rendezvous confirm/bid/fee), and radio/incoming-call landing
-- overrides for DTCommon.TraderConversation. Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}

local M = {}

local Landing = require "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local DepartureConvo = require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"

function M.ResolveDefaultGreeting(params)
    local ca = params.ca or {}
    local channel = params.channel
    local role = params.role
    local effectiveMode = params.effectiveMode
    local relationship = params.relationship
    local actorID = params.actorID
    local signalInfo = params.signalInfo
    local actorTraits = params.actorTraits
    local faction = params.faction
    local playerSelfLabel = params.playerSelfLabel
    local knowledge = params.knowledge
    local conversationContext = params.conversationContext

    local isWaitingRendezvous = (not channel.isRemote)
        and role ~= "guard" and role ~= "caravan_guard"
        and type(ca.route) == "table"
        and (ca.route.waiting == true
            or (tostring(ca.route.kind or ca.journeyKind or "") == "rendezvous"
                and ca.route.active == true))
    local isInterceptedRendezvous = isWaitingRendezvous
        and type(ca.route) == "table"
        and ca.route.intercepted == true
    local needsFeeSettlement = isWaitingRendezvous
        and type(ca.route) == "table"
        and ca.route.feePaid ~= true
        and ((tonumber(ca.route.promisedFee) or 0) > 0 or ca.route.promisedItemSelector ~= nil)

    local defaultGreeting
    if needsFeeSettlement then
        local feeDue = math.max(0, math.floor(tonumber(ca.route.promisedFee) or 0))
        if ca.route.promisedItemLabel and tostring(ca.route.promisedItemLabel) ~= "" then
            defaultGreeting = string.format("Made the haul like we agreed. Got that %s ready before I open my packs?", tostring(ca.route.promisedItemLabel))
        elseif isInterceptedRendezvous then
            defaultGreeting = string.format("Appreciate you meeting me on the road - cut your travel fee down to $%d cash. Hand it over and I'll open my packs.", feeDue)
        else
            defaultGreeting = string.format("Here as promised. Hand over the $%d cash we agreed on and I'll open my packs.", feeDue)
        end
    elseif isInterceptedRendezvous and type(DialogueLines.RendezvousIntercept) == "function" then
        defaultGreeting = DialogueLines.RendezvousIntercept(ca.route, relationship, actorID)
    elseif isWaitingRendezvous and type(DialogueLines.RendezvousArrival) == "function" then
        defaultGreeting = DialogueLines.RendezvousArrival(ca.route.minQuota, relationship, actorID)
    else
        local packingLine = (role ~= "guard" and role ~= "caravan_guard"
            and DepartureConvo and type(DepartureConvo.ResolvePackingGreeting) == "function")
            and DepartureConvo.ResolvePackingGreeting(params.traderID, actorID, conversationContext)
            or nil
        if type(packingLine) == "string" and packingLine ~= "" then
            defaultGreeting = packingLine
        else
            local sessMod = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.Session or nil
            local timeGapLine = (knowledge and knowledge.nameKnown == true
                and sessMod and type(sessMod.GetTimeGapGreeting) == "function")
                and sessMod.GetTimeGapGreeting(conversationContext.characterUUID or "local", actorID, relationship, conversationContext)
                or nil
            if timeGapLine and timeGapLine ~= "" then
                defaultGreeting = timeGapLine
            else
                defaultGreeting = DialogueLines.OpeningReply(role, effectiveMode, relationship, actorID, signalInfo, actorTraits, {
                    bond = relationship and relationship.bond,
                    factionName = faction and faction.factionName,
                    listener = { name = playerSelfLabel },
                    isFirstMeet = knowledge and knowledge.nameKnown ~= true,
                })
            end
        end
    end

    local function formatHeldSummary(list)
        if type(list) ~= "table" or #list == 0 then return nil end
        local names = {}
        for i = 1, math.min(3, #list) do
            local r = list[i]
            if type(r) == "table" and (r.displayName or r.fullType) then
                local lbl = tostring(r.displayName or r.fullType)
                local q = math.max(1, math.floor(tonumber(r.qty) or 1))
                names[#names + 1] = q > 1 and (tostring(q) .. " " .. lbl) or lbl
            end
        end
        return #names > 0 and table.concat(names, ", ") or nil
    end
    if isWaitingRendezvous and type(defaultGreeting) == "string" then
        local heldTxt = formatHeldSummary(ca.route and ca.route.reservedItems)
        if heldTxt then
            defaultGreeting = defaultGreeting .. " Still got " .. heldTxt .. " tucked aside for you."
        end
    end

    local landingAnim = isInterceptedRendezvous and "thumbsup"
        or (isWaitingRendezvous and "comehere"
            or ((role == "guard" or role == "caravan_guard") and "salute" or "wavehi"))
    return defaultGreeting, landingAnim, needsFeeSettlement
end

function M.AttachNodes(landing, params)
    local traderID = params.traderID
    local actorID = params.actorID
    local sourceActorID = params.sourceActorID
    local role = params.role
    local effectiveMode = params.effectiveMode
    local channel = params.channel
    local record = params.record
    local relationship = params.relationship
    local knowledge = params.knowledge
    local canonicalName = params.canonicalName
    local canonicalParts = params.canonicalParts
    local canonicalFaction = params.canonicalFaction
    local options = params.options
    local conversationContext = params.conversationContext
    local needsFeeSettlement = params.needsFeeSettlement == true

    if landing and landing.nodes and landing.nodes.landing and params.landingAnim then
        landing.nodes.landing.portraitAnimation = params.landingAnim
    end

    landing.nodes.about_you = {
        npc = Choices.AboutYouPrompt(conversationContext),
        portraitAnimation = "shrug",
        choices = function(liveCtx)
            return Choices.BuildAboutYouSubmenu(liveCtx or conversationContext,
                (type(liveCtx) == "table" and liveCtx.knowledge) or knowledge,
                canonicalName, canonicalParts, canonicalFaction, options)
        end,
    }
    landing.nodes.trade_intel = {
        npc = "What do you want to check on the ledger or the roads?",
        portraitAnimation = "shrug",
        choices = function(liveCtx)
            return Choices.BuildTradeIntelSubmenu(liveCtx or conversationContext, {
                traderID = traderID, actorID = actorID, role = role, mode = effectiveMode,
                relationship = relationship, knowledge = knowledge, context = conversationContext,
            })
        end,
    }
    landing.nodes.identity_exchange = {
        npc = Choices.IdentityExchangePrompt(conversationContext),
        portraitAnimation = "wavehi",
        choices = Choices.BuildIdentityExchange(conversationContext, knowledge, canonicalName, canonicalParts, options),
    }
    landing.nodes.gift_offer = Landing.BuildGiftOfferNode({
        actorID = actorID,
        sourceActorID = sourceActorID,
        landingID = "landing",
        channel = channel,
        actorRole = role,
        fedUp = type(record) == "table" and type(record.ca) == "table" and record.ca.fedUp == true,
    })
    landing.nodes.rendezvous_confirm = {
        npc = nil,
        choices = function(liveCtx)
            local q = type(liveCtx) == "table" and liveCtx.pendingRendezvousQuote or conversationContext.pendingRendezvousQuote
            local quota = type(q) == "table" and math.max(0, math.floor(tonumber(q.minQuota) or 0)) or 0
            local acceptLabel = quota > 0
                and ("Deal - head my way ($" .. tostring(quota) .. " min trade).")
                or "Sounds good - head my way."
            local declineLabel = quota > 0
                and "Too steep - never mind."
                or "Never mind, stay on your route."
            return {
                {
                    id = "rendezvous_accept",
                    text = acceptLabel,
                    utterance = "Deal - go ahead and head my way.",
                    variant = "warning",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 10,
                    afterResponse = function()
                        return Topics.DispatchRouteToPlayer(traderID) == true
                    end,
                },
                {
                    id = "rendezvous_decline",
                    text = declineLabel,
                    utterance = "Never mind - stay on your route.",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 20,
                    response = function(ctxNow)
                        if type(ctxNow) == "table" then ctxNow.pendingRendezvousQuote = nil end
                        conversationContext.pendingRendezvousQuote = nil
                        return DialogueLines.RendezvousDecline(relationship, actorID)
                    end,
                },
            }
        end,
    }
    landing.nodes.rendezvous_bid = {
        npc = nil,
        choices = function(liveCtx)
            local dtClient = DTCommon and DTCommon.Client or nil
            local bidInfo = (type(liveCtx) == "table" and liveCtx.pendingRendezvousBid)
                or conversationContext.pendingRendezvousBid
                or (dtClient and dtClient.RefusalIntel and dtClient.RefusalIntel[traderID])
                or {}
            local ask = math.max(25, math.floor(tonumber(bidInfo.currentAsk or bidInfo.startingBid) or 80))
            local haggleTarget = math.max(25, math.floor((ask * 0.85) / 5 + 0.5) * 5)
            local out = {
                {
                    id = "rv_bid_accept",
                    text = string.format("Promise $%d cash on arrival", ask),
                    utterance = string.format("Deal - I'll have $%d cash ready when you pull up.", ask),
                    variant = "warning",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 10,
                    afterResponse = function()
                        return dtClient and type(dtClient.SubmitRendezvousBid) == "function"
                            and dtClient.SubmitRendezvousBid(traderID, { bidAmount = ask }) == true
                    end,
                },
            }
            if bidInfo.isOutbid ~= true and haggleTarget < ask then
                out[#out + 1] = {
                    id = "rv_bid_haggle",
                    text = string.format("Haggle: how about $%d?", haggleTarget),
                    utterance = string.format("Too steep - how about $%d cash when you get here?", haggleTarget),
                    next = "rendezvous_bid",
                    suppressNextPrompt = true,
                    order = 15,
                    afterResponse = function()
                        return dtClient and type(dtClient.HaggleRendezvousBid) == "function"
                            and dtClient.HaggleRendezvousBid(traderID, haggleTarget, 0.15) == true
                    end,
                }
            end
            if type(bidInfo.wantedItemLabel) == "string" and bidInfo.wantedItemLabel ~= "" and bidInfo.isOutbid ~= true then
                out[#out + 1] = {
                    id = "rv_bid_wanted",
                    text = string.format("Promise %s instead", bidInfo.wantedItemLabel),
                    utterance = string.format("Forget the cash - I've got %s waiting for you if you swing by.", bidInfo.wantedItemLabel),
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 20,
                    afterResponse = function()
                        return dtClient and type(dtClient.SubmitRendezvousBid) == "function"
                            and dtClient.SubmitRendezvousBid(traderID, {
                                useWantedItem = true,
                                wantedItemSelector = bidInfo.wantedItemSelector,
                                wantedItemLabel = bidInfo.wantedItemLabel,
                            }) == true
                    end,
                }
            end
            if bidInfo.isOutbid == true then
                local stepUp = ask + math.max(20, math.floor((ask * 0.15) / 5 + 0.5) * 5)
                out[#out + 1] = {
                    id = "rv_bid_raise",
                    text = string.format("Bid higher ($%d)", stepUp),
                    utterance = string.format("I'll raise it to $%d cash on arrival.", stepUp),
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 22,
                    afterResponse = function()
                        return dtClient and type(dtClient.SubmitRendezvousBid) == "function"
                            and dtClient.SubmitRendezvousBid(traderID, { bidAmount = stepUp }) == true
                    end,
                }
            end
            out[#out + 1] = {
                id = "rv_bid_cancel",
                kind = "ui_utility",
                isBackout = true,
                text = bidInfo.isCounterOutbid == true and "Let the other buyer take them" or "Never mind - I'll catch you on the road",
                utterance = "Never mind - I'll catch you on the road.",
                next = "landing",
                suppressNextPrompt = true,
                order = 99,
                afterResponse = bidInfo.isCounterOutbid == true and function()
                    if dtClient and type(dtClient.DeclineRendezvousOutbid) == "function" then
                        dtClient.DeclineRendezvousOutbid(traderID)
                    end
                    return false
                end or nil,
            }
            return out
        end,
    }
    landing.nodes.rendezvous_fee_settle = {
        npc = nil,
        choices = function()
            local dtClient = DTCommon and DTCommon.Client or nil
            local liveRec = Context.RecordFor(traderID) or record
            local r = liveRec and liveRec.ca and liveRec.ca.route or {}
            local feeDue = math.max(0, math.floor(tonumber(r.promisedFee) or 0))
            return {
                {
                    id = "rv_fee_pay",
                    text = feeDue > 0 and string.format("Hand over $%d cash", feeDue) or "Confirm promised goods",
                    utterance = feeDue > 0 and string.format("Here's your $%d as promised.", feeDue) or "Got what I promised right here.",
                    variant = "warning",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 10,
                    afterResponse = function()
                        return dtClient and type(dtClient.SettleRendezvousFee) == "function"
                            and dtClient.SettleRendezvousFee(traderID, { mode = effectiveMode, actorID = actorID }) == true
                    end,
                },
                {
                    id = "rv_fee_renege",
                    text = "I don't have it on me...",
                    utterance = "Look, I don't actually have the money on me.",
                    variant = "danger",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 20,
                    afterResponse = function()
                        return dtClient and type(dtClient.SettleRendezvousFee) == "function"
                            and dtClient.SettleRendezvousFee(traderID, { reneged = true, mode = effectiveMode, actorID = actorID }) == true
                    end,
                },
            }
        end,
    }
    if needsFeeSettlement and landing.nodes.landing then
        local origLandingChoices = landing.nodes.landing.choices
        landing.nodes.landing.choices = function(liveCtx, session)
            local liveRec = Context.RecordFor(traderID) or record
            local r = liveRec and liveRec.ca and liveRec.ca.route or nil
            local unpaid = type(r) == "table" and r.waiting == true and r.feePaid ~= true
                and ((tonumber(r.promisedFee) or 0) > 0 or r.promisedItemSelector ~= nil)
            if unpaid then
                return landing.nodes.rendezvous_fee_settle.choices(liveCtx, session)
            end
            return type(origLandingChoices) == "function" and origLandingChoices(liveCtx, session) or (origLandingChoices or {})
        end
    end
end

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
        local okWM, wmMod = pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
        if not okWM or type(wmMod) ~= "table" then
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

DTCommon.TraderConversationNodes = M
return M
