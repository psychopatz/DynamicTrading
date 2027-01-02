-- Owner: DTCommon.TraderConversationNodes
-- Responsibility: Default greeting resolution and secondary conversation node attachment hub (about_you, trade_intel, identity, gift, rendezvous).
-- Public API: ResolveDefaultGreeting, AttachNodes, ApplyRadioAndCallOverrides (via _RadioOverrides).

DTCommon = DTCommon or {}

local M = {}

local Landing = require "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local DepartureConvo = require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"
local RadioOverrides = require "DTCommon/DTCommon_TraderConversation_Nodes_RadioOverrides"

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
            local declineLabel = quota > 0 and "Too steep - never mind." or "Never mind, stay on your route."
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

RadioOverrides.Attach(M)

DTCommon.TraderConversationNodes = M
return M
