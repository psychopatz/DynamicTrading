-- DynamicTrading declarative, medium- and knowledge-gated conversation choices.
-- Choices evaluate live against context/knowledge and Core channel capabilities.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderConvoChoices = DTCommon.TraderConvoChoices or {}

local Choices = DTCommon.TraderConvoChoices
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local DTConvoPack = require "DTCommon/Conversation/Pack"
local SocialLines = require "PsychopatzCore/Conversation/PC_ConversationSocialLines"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local SocialBonds = require "PsychopatzCore/Actors/PC_SocialBonds"
PC_Util.optionalRequire("PsychopatzCore/Dialogue/Stories/social_core_stories")
PC_Util.optionalRequire("DTCommon/Dialogue/Stories/trader_social")

if DTConvoPack and type(DTConvoPack.Register) == "function" then
    DTConvoPack.Register()
end
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local ActorLanding = require "PsychopatzCore/Conversation/PC_ActorConversationLanding"
local Submenus = require "DTCommon/Conversation/DTCommon_TraderConvoChoices_Submenus"
local DepartureConvo = require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"

Choices.AboutYouPrompt = Submenus.AboutYouPrompt
Choices.IdentityExchangePrompt = Submenus.IdentityExchangePrompt
Choices.BuildAboutYouSubmenu = Submenus.BuildAboutYouSubmenu
Choices.HasAboutYouFacets = Submenus.HasAboutYouFacets
Choices.BuildIdentityExchange = Submenus.BuildIdentityExchange
Choices.BuildActionChoice = Submenus.BuildActionChoice

local GUARD_BLOCKED_TOPICS = {
    ["dt.market_rumors"] = true,
    ["dt.buying_policy"] = true,
    ["dt.stock_query"] = true,
    ["dt.road_news"] = true,
    ["dt.whereabouts"] = true,
    ["dt.destination"] = true,
    ["dt.origin"] = true,
    ["dt.haggle"] = true,
    ["dt.trader_finances"] = true,
    ["dt.trade_window"] = true,
    ["dt.hub.trade_intel"] = true,
    ["dt.arbitrage_intel"] = true,
    ["dt.item_price_check"] = true,
    ["dt.fluid_refill"] = true,
    ["dt.barter_swap_check"] = true,
    ["dt.radio_hold"] = true,
    ["dt.sourcing_request"] = true,
    ["dt.trader_deals"] = true,
}

function Choices.BuildTradeIntelSubmenu(liveCtx, params)
    local ctx = type(liveCtx) == "table" and liveCtx or params.context
    local builtCtx = {
        traderID = params.traderID,
        actorID = params.actorID,
        traderRole = params.role,
        role = params.role,
        conversationMode = params.mode,
        mode = params.mode,
        relationship = params.relationship,
        signalInfo = ctx and ctx.signalInfo or nil,
        knowledge = (type(ctx) == "table" and ctx.knowledge) or params.knowledge or {},
        workingMemory = type(ctx) == "table" and ctx.workingMemory or nil,
    }
    local out = {}
    if TopicRegistry and type(TopicRegistry.BuildChoices) == "function" then
        local regChoices = TopicRegistry.BuildChoices("DynamicTrading", builtCtx)
        for i = 1, #regChoices do
            local rc = regChoices[i]
            if rc.parentHub == "dt.hub.trade_intel" then
                rc.next = "trade_intel"
                rc.suppressNextPrompt = true
                out[#out + 1] = rc
            end
        end
    end
    out[#out + 1] = {
        id = "trade_intel_back",
        kind = "ui_utility",
        text = "Back to topics",
        log = false,
        isBackout = true,
        next = "landing",
        suppressNextPrompt = true,
        order = 99,
    }
    return out
end

function Choices.BuildLandingChoices(liveCtx, params)
    local ctx = type(liveCtx) == "table" and liveCtx or params.context
    local know = (type(ctx.knowledge) == "table" and ctx.knowledge) or params.knowledge or {}
    local nameKnown = (ctx.identityNameKnown == true) or (know.nameKnown == true)
    local roleKnown = (ctx.roleKnown == true) or (know.roleKnown == true)
    local role = params.role
    local mode = params.mode
    local traderID = params.traderID
    local actorID = params.actorID
    local record = params.record
    local leaderID = params.leaderID
    local roster = params.roster or {}
    local relationship = params.relationship
    local provider = params.provider
    local switchFn = params.getSwitchMemberFn and params.getSwitchMemberFn() or nil
    local choices = {}

    -- Live social remedy choices: face-to-face gift/peace offering + grievance-grounded apology
    local cutOff, liveSocial = Submenus.isTraderCutOff(record, relationship, actorID)
    local liveApproval = (type(liveSocial) == "table" and tonumber(liveSocial.approval))
        or (type(relationship) == "table" and tonumber(relationship.approval))
        or 0
    local giftChoice = (mode ~= "radio") and ActorLanding.BuildGiftChoice({
        approval = liveApproval,
        fedUp = cutOff,
        isPeaceOffering = cutOff,
        order = cutOff and 7 or 65,
    }) or nil
    if giftChoice then
        choices[#choices + 1] = giftChoice
    end
    local socialActor = (type(ctx.actor) == "table" and ctx.actor) or record
    local socialState = (type(socialActor) == "table" and socialActor.social)
        or (type(relationship) == "table" and { relationships = { ["player:local"] = relationship } })
        or nil
    local apologyChoice = ActorLanding.BuildApologyChoice({
        actorID = actorID,
        sourceActorID = ctx.sourceActorID,
        actor = socialActor,
        actorSocial = socialState,
        targetKey = "player:local",
        mode = mode,
        medium = mode,
        actorRole = role,
        fedUp = cutOff,
        order = cutOff and 8 or 25,
    })
    if apologyChoice then
        choices[#choices + 1] = apologyChoice
    end

    if not nameKnown then
        choices[#choices + 1] = {
            id = "core.question.identity",
            text = "What's your name?",
            next = "identity_exchange",
            order = 15,
        }
    elseif Choices.HasAboutYouFacets(ctx, know, params.canonicalName, params.canonicalParts, params.canonicalFaction, params.aboutYouOptions) then
        choices[#choices + 1] = {
            id = "about_you",
            text = "Tell me about yourself.",
            next = "about_you",
            order = 15,
        }
    end

    -- Living memory / world-fact hook follow-up chip (deduplicated via RepeatHistory)
    if type(ctx.activeConvoHook) == "table" then
        local hooksMod = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.ConvoHooks or nil
        if hooksMod and type(hooksMod.BuildFollowUpChoice) == "function" then
            local chip = hooksMod.BuildFollowUpChoice({ ctx.activeConvoHook })
            if type(chip) == "table" then
                chip.next = "landing"
                chip.suppressNextPrompt = true
                chip.order = 12
                chip.response = function()
                    local res = hooksMod.TryDispatch(ctx, { rawText = chip.utterance or chip.text })
                    return type(res) == "table" and res.text or nil
                end
                choices[#choices + 1] = chip
            end
        end
    end

    if not nameKnown and not roleKnown then
        choices[#choices + 1] = {
            id = "core.question.identity_occupation",
            text = "What do you do?",
            next = "landing",
            suppressNextPrompt = true,
            response = function()
                return Identity.DiscloseFacet(ctx, ctx.knowledge or know, "IDENTITY_OCCUPATION",
                    params.canonicalName, params.canonicalParts, params.canonicalFaction)
            end,
            order = 18,
        }
    end

    local isGuardSpeaker = (role == "guard" or role == "caravan_guard")
    if isGuardSpeaker and leaderID ~= "" and leaderID ~= actorID and type(switchFn) == "function" then
        local leaderKnowledge = TraderReferral.GetKnowledge(leaderID)
        if mode == "radio" or (leaderKnowledge and leaderKnowledge.roleKnown == true) then
            local knownLeaderName = leaderKnowledge and leaderKnowledge.knownName or nil
            local knownLeaderFlag = leaderKnowledge and leaderKnowledge.nameKnown == true
            choices[#choices + 1] = {
                id = "referral_handoff_merchant",
                text = DialogueLines.HandoffChoiceLabel(knownLeaderName,
                    knownLeaderFlag, true, "merchant"),
                log = false,
                suppressNextPrompt = true,
                action = function()
                    local fn = params.getSwitchMemberFn and params.getSwitchMemberFn() or nil
                    if type(fn) == "function" then
                        return fn({ actorID = leaderID })
                    end
                    return false
                end,
                order = (mode == "radio") and 5 or 28,
            }
        end
    elseif not isGuardSpeaker and #roster > 1 then
        local guardIDForChoice = nil
        for i = 1, #roster do
            local key = tostring(roster[i] or "")
            if key ~= "" and key ~= actorID then guardIDForChoice = key; break end
        end
        local guardKnowledge = guardIDForChoice and TraderReferral.GetKnowledge(guardIDForChoice) or nil
        if guardIDForChoice and not (guardKnowledge and guardKnowledge.nameKnown == true and guardKnowledge.roleKnown == true) then
            choices[#choices + 1] = {
                id = "ask_companion_guard",
                text = "Who else is with you?",
                next = "landing",
                suppressNextPrompt = true,
                response = function()
                    local ref = TraderReferral.PerformMerchantToGuardReferral(
                        ctx, Context.RecordFor(traderID) or record, actorID, {
                            guardID = guardIDForChoice,
                            roster = roster,
                            provider = provider,
                            relationship = relationship,
                            resolveActor = Context.ResolveActorReference,
                        }
                    )
                    return ref and ref.text or "It's just me out here."
                end,
                order = 32,
            }
        end
    end

    -- Discovered-peer follow-up chips from Core's unified TopicRegistry provider
    -- ("core.social_inquiry.followups") with zero duplicate peer-building loops.
    local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    if coreInq and type(coreInq.Register) == "function" then
        coreInq.Register()
    end
    local seenChoiceIDs = {}
    for i = 1, #choices do
        if type(choices[i]) == "table" and choices[i].id then
            seenChoiceIDs[tostring(choices[i].id)] = true
        end
    end
    local spReg = TopicRegistry and TopicRegistry.ShortcutProviders or nil
    local peerProvider = (type(spReg) == "table" and type(spReg.Get) == "function")
        and spReg:Get("core.social_inquiry.followups") or nil
    local peerChoices = (peerProvider and type(peerProvider.matches) == "function"
        and peerProvider.matches(ctx) and type(peerProvider.collect) == "function")
        and peerProvider.collect(ctx)
        or (coreInq and type(coreInq.BuildFollowUpChoices) == "function" and coreInq.BuildFollowUpChoices(ctx))
        or {}
    for i = 1, #peerChoices do
        local pc = peerChoices[i]
        local pcID = type(pc) == "table" and tostring(pc.id or "") or ""
        if pcID ~= "" and not seenChoiceIDs[pcID] then
            seenChoiceIDs[pcID] = true
            pc.next = "landing"
            pc.suppressNextPrompt = true
            if pc.kind ~= "ui_utility" and coreInq and type(coreInq.TryDispatch) == "function" then
                pc.response = function()
                    local res = coreInq.TryDispatch(ctx, { rawText = pc.utterance or pc.text })
                    if type(res) == "table" then
                        if res.async == true or res.suppressReply == true then return nil end
                        return (type(res.text) == "string" and res.text ~= "") and res.text or nil
                    end
                    return nil
                end
            end
            choices[#choices + 1] = pc
        end
    end

    -- Static/role-gated choices come directly from TopicRegistry (single source of truth
    -- for button label, spoken `utterance`, role gate, and response handler).
    if TopicRegistry and type(TopicRegistry.BuildChoices) == "function" then
        local builtCtx = {
            traderID = traderID,
            actorID = actorID,
            traderRole = role,
            role = role,
            conversationMode = mode,
            mode = mode,
            relationship = relationship,
            signalInfo = ctx.signalInfo,
            knowledge = know,
        }
        local regChoices = TopicRegistry.BuildChoices("DynamicTrading", builtCtx)
        local hasIntelChildren = false
        for i = 1, #regChoices do
            local rc = regChoices[i]
            if rc.parentHub == "dt.hub.trade_intel" then
                if isGuardSpeaker then
                    if not GUARD_BLOCKED_TOPICS[rc.topicID] then
                        choices[#choices + 1] = rc
                    end
                else
                    hasIntelChildren = true
                end
            elseif rc.opensHub == "dt.hub.trade_intel" then
                -- Replaced below by explicit trade_intel submenu pill when children exist
            elseif rc.topicID ~= "dt.summon" and rc.topicID ~= "dt.companion" and rc.topicID ~= "dt.identity_occupation" then
                if not (isGuardSpeaker and GUARD_BLOCKED_TOPICS[rc.topicID] == true) then
                    choices[#choices + 1] = rc
                end
            end
        end
        if hasIntelChildren and not isGuardSpeaker then
            choices[#choices + 1] = {
                id = "dt.hub.trade_intel",
                kind = "ui_utility",
                text = "Trade & Road Intel >",
                log = false,
                next = "trade_intel",
                suppressNextPrompt = true,
                order = 56,
            }
        end
    end

    if not isGuardSpeaker and Stories and type(Stories.OpenInSession) == "function" then
        local function openTraderStory(storyID, sessionObj)
            local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
            local host = conv and type(conv.GetActiveHost) == "function" and conv.GetActiveHost(actorID) or nil
            local sess = sessionObj or (host and host.session) or (conv and conv.instance and conv.instance.session)
            if not sess then return false end
            local storyCtx = SocialBonds.BuildDialogueContext({
                actorID = actorID,
                role = role,
                relationship = relationship,
                bond = relationship and relationship.bond,
                channel = mode == "radio" and "radio" or "in_person",
                factionName = ctx.factionName,
                listener = { name = ctx.playerSelfLabel },
            })
            return Stories.OpenInSession(sess, storyID, storyCtx, {
                actorID = actorID,
                targetKey = "player:local",
                returnNode = "landing",
                allowBackout = true,
                onAction = function(actID)
                    if actID == "trade" then
                        local client = DTCommon and DTCommon.Client
                        if client and type(client.OpenTrader) == "function" then
                            client.OpenTrader(traderID, {
                                mode = "trade", accessMode = mode,
                                actorID = actorID, npcID = actorID, provider = provider,
                            })
                            return true
                        end
                    elseif actID == "summon_caravan" then
                        Topics.RequestRendezvousQuote(traderID)
                        return true
                    end
                    return false
                end,
            })
        end
        local rh = Submenus.getRepeatHistory()
        local marketStoryPol = {
            scope = "pair",
            cooldownHours = 48,
            subjectID = "story:dt.trader.market_negotiation",
            invalidateKey = Submenus.marketRevisionInvalidateKey,
        }
        local checkinStoryPol = {
            scope = "pair",
            cooldownDays = 3,
            subjectID = "story:core.social.bond_checkin",
        }
        if not rh or rh.Check(marketStoryPol.subjectID, marketStoryPol, ctx) then
            choices[#choices + 1] = {
                id = "dt.story.market_talk",
                text = "How's the market looking out on the roads?",
                utterance = "How's the market looking out on the roads?",
                log = false,
                suppressNextPrompt = true,
                action = function(_, source, sessionObj)
                    if rh and type(rh.Commit) == "function" then
                        rh.Commit(marketStoryPol.subjectID, marketStoryPol, ctx, "opened")
                    end
                    openTraderStory("dt.trader.market_negotiation", sessionObj or source)
                end,
                order = 46,
            }
        end
        if not rh or rh.Check(checkinStoryPol.subjectID, checkinStoryPol, ctx) then
            choices[#choices + 1] = {
                id = "dt.story.road_checkin",
                text = "How are you holding up out there?",
                utterance = "How are you holding up out there?",
                log = false,
                suppressNextPrompt = true,
                action = function(_, source, sessionObj)
                    if rh and type(rh.Commit) == "function" then
                        rh.Commit(checkinStoryPol.subjectID, checkinStoryPol, ctx, "opened")
                    end
                    openTraderStory("core.social.bond_checkin", sessionObj or source)
                end,
                order = 47,
            }
        end
    end

    if not isGuardSpeaker then
        local liveRec = Context.RecordFor(traderID) or record
        local route = liveRec and liveRec.ca and liveRec.ca.route or nil
        local waitingRv = type(route) == "table" and route.waiting == true
        local enRoute = type(route) == "table" and not waitingRv
            and (route.active == true or route.target ~= nil or route.destination ~= nil)
        if mode == "radio" then
            choices[#choices + 1] = {
                id = "where_are_you",
                text = "Where are you right now?",
                utterance = "Where are you holding up right now?",
                response = function()
                    return Topics.WhereaboutsResponse(traderID, liveRec, {
                        knowledge = know,
                        relationship = relationship,
                    })
                end,
                order = 14,
            }
            local dtClient = DTCommon and DTCommon.Client or nil
            local intel = (type(ctx.pendingRendezvousBid) == "table" and ctx.pendingRendezvousBid)
                or (dtClient and type(dtClient.RefusalIntel) == "table" and dtClient.RefusalIntel[traderID])
                or nil
            local rhRv = Submenus.getRepeatHistory()
            local summonRefusedRecently = rhRv and type(rhRv.Check) == "function"
                and (not rhRv.Check("dt:rv_refused", { scope = "pair", cooldownHours = 12 }, ctx))
            local summonAvailable = (not enRoute) and (not waitingRv) and (not summonRefusedRecently)
            if intel and intel.canBid == true and (not waitingRv) and ((not enRoute) or intel.isOutbid == true) then
                local askAmt = math.max(25, math.floor(tonumber(intel.currentAsk or intel.startingBid) or 60))
                local bidLabel = intel.isCounterOutbid == true
                    and string.format("Counter-bid ($%d+)", askAmt)
                    or (intel.isOutbid == true
                        and string.format("Outbid rival buyer ($%d+)", askAmt)
                        or string.format("Persuade with cash ($%d)", askAmt))
                choices[#choices + 1] = {
                    id = "persuade_rendezvous_bid",
                    text = bidLabel,
                    utterance = "What'll it take to get you over here?",
                    variant = "warning",
                    next = "rendezvous_bid",
                    suppressNextPrompt = true,
                    order = 15,
                }
            elseif not summonRefusedRecently or enRoute or waitingRv then
                local summonLabel = waitingRv and "Waiting at your coordinates"
                    or (enRoute and "Heading your way (en route)"
                        or "Can you head my way to trade?")
                choices[#choices + 1] = {
                    id = "summon_trader",
                    text = summonLabel,
                    utterance = "Can you head my way to trade?",
                    variant = summonAvailable and "warning" or nil,
                    enabled = summonAvailable,
                    tooltip = waitingRv and "Already arrived at your rendezvous point - go meet them to trade."
                        or (enRoute and "Already travelling to your coordinates - check your World Map for their route." or nil),
                    next = "landing",
                    suppressNextPrompt = true,
                    response = "Checking my map for your coordinates...",
                    afterResponse = function()
                        return Topics.DispatchRendezvousQuote(traderID) == true
                    end,
                    order = 15,
                }
            end
            if enRoute and not waitingRv then
                choices[#choices + 1] = {
                    id = "cancel_rendezvous",
                    text = "Call it off - don't head my way after all.",
                    utterance = "Call it off - don't head my way after all.",
                    tooltip = "Politely cancel the detour before they arrive (avoids wasting their time).",
                    response = function() return Topics.CancelRendezvous(traderID) end,
                    order = 16,
                }
            end
        else
            -- In-person frequency exchange (relationship-gated, hides automatically once earned)
            local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
            local Signals = radioOS and radioOS.Signals or nil
            local p = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
                or (type(getPlayer) == "function" and getPlayer()) or nil
            local sigID = "dt:trader:" .. tostring(traderID or "")
            local alreadyEarned = Signals and type(Signals.IsContactEarned) == "function"
                and Signals.IsContactEarned(p, sigID) == true
            if not alreadyEarned then
                choices[#choices + 1] = {
                    id = "ask_radio_frequency",
                    text = "Can I get your radio frequency?",
                    utterance = "Can I get your radio frequency so I can reach you on the road?",
                    next = "landing",
                    suppressNextPrompt = true,
                    response = function()
                        return Topics.ExchangeRadioFrequency(traderID, liveRec, {
                            actorID = actorID,
                            knowledge = know,
                            relationship = relationship,
                        })
                    end,
                    order = 19,
                }
            end
        end
    end

    if DepartureConvo and type(DepartureConvo.AppendLandingChoices) == "function" then
        DepartureConvo.AppendLandingChoices(choices, {
            traderID = traderID,
            actorID = actorID,
            role = role,
            mode = mode,
            context = ctx,
        })
    end

    local fw = SocialLines and type(SocialLines.ResolveFarewell) == "function"
        and SocialLines.ResolveFarewell({
            npcID = actorID,
            actorID = actorID,
            traderRole = role,
            role = role,
            conversationMode = mode,
            mode = mode,
            relationship = relationship,
            bond = relationship and relationship.bond,
            factionName = ctx.factionName,
        }, tostring(actorID) .. ":bye")
        or nil
    choices[#choices + 1] = {
        id = "goodbye",
        semanticRole = "farewell",
        isFarewell = true,
        variant = "danger",
        text = (fw and fw.playerLine and fw.playerLine ~= "") and fw.playerLine or "That's all. Stay safe.",
        response = (fw and fw.npcReply and fw.npcReply ~= "") and fw.npcReply or "Stay safe out there.",
        suppressNextPrompt = true,
        close = true,
        order = 100,
    }
    return choices
end

return Choices
