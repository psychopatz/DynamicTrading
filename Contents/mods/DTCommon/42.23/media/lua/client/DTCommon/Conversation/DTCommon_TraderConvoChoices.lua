-- DynamicTrading declarative, medium- and knowledge-gated conversation choices.
-- Choices evaluate live against context/knowledge and Core channel capabilities.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoChoices = DTCommon.TraderConvoChoices or {}

local Choices = DTCommon.TraderConvoChoices
local SemanticFoundation = require "PsychopatzCore/ConvoEngine/Foundation"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local DTConvoPack = require "DTCommon/Conversation/Pack"
local SocialLines = require "PsychopatzCore/Conversation/PsychopatzConversationSocialLines"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
pcall(require, "PsychopatzCore/Dialogue/Stories/social_core_stories")
pcall(require, "DTCommon/Dialogue/Stories/trader_social")

if DTConvoPack and type(DTConvoPack.Register) == "function" then
    DTConvoPack.Register()
end
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local ActorLanding = require "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"
local SocialConsequences = require "PsychopatzCore/Actors/PsychopatzSocialConsequences"

local function isTraderCutOff(record, relationship, actorID)
    local cutoff = tonumber(SocialConsequences and SocialConsequences.CUTOFF) or -20
    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    local live = (socialClient and type(socialClient.GetState) == "function" and actorID)
        and socialClient.GetState(actorID) or nil
    if type(live) == "table" then
        if live.reconciled == true and live.fedUp ~= true
            and (tonumber(live.approval) or 0) > cutoff
        then
            return false, live
        end
        if live.fedUp == true or (tonumber(live.approval) or 0) <= cutoff then
            return true, live
        end
    end
    if type(record) == "table" and type(record.ca) == "table" and record.ca.fedUp == true then
        return true, live
    end
    local app = type(relationship) == "table" and tonumber(relationship.approval) or nil
    if app ~= nil and app <= cutoff then
        return true, live
    end
    return false, live
end

local ABOUT_YOU_SUBMENU_ORDER = {
    IDENTITY_NICKNAME = 10,
    IDENTITY_FACTION = 15,
    IDENTITY_SURNAME = 20,
    IDENTITY_OCCUPATION = 25,
}

function Choices.AboutYouPrompt(context)
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool("dt.trader.about_you_prompt") then
        local line = dlg.Select("dt.trader.about_you_prompt", {
            actorID = context and context.actorID or "trader",
            familiarity = Identity.Familiarity(context),
        })
        if type(line) == "string" and line ~= "" then return line end
    end
    return "What do you want to know about me?"
end

function Choices.IdentityExchangePrompt(context)
    local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool("dt.trader.identity_prompt") then
        local line = dlg.Select("dt.trader.identity_prompt", {
            actorID = context and context.actorID or "trader",
            familiarity = Identity.Familiarity(context),
        })
        if type(line) == "string" and line ~= "" then return line end
    end
    return "Who's asking? Tell me your name first."
end

local function getRepeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local ok, mod = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationRepeatHistory")
    return (ok and type(mod) == "table") and mod or nil
end

local function marketRevisionInvalidateKey(ctx)
    local mSvc = rawget(DTCommon, "SettlementMarket")
    if not mSvc then return nil end
    local sid = type(ctx) == "table" and (ctx.settlementID or ctx.currentSettlementID) or nil
    if sid and type(mSvc.Get) == "function" then
        local m = mSvc.Get(sid)
        if type(m) == "table" and m.revision ~= nil then
            return tostring(sid) .. ":" .. tostring(m.revision)
        end
    end
    return nil
end

local function latestGossipInvalidateKey()
    local gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
    if gossip and type(gossip.GetRecent) == "function" then
        local recent = gossip.GetRecent({ limit = 1 })
        if type(recent) == "table" and recent[1] then
            return tostring(recent[1].id or recent[1].createdAt or "")
        end
    end
    return nil
end

local FACET_NONE_SUBJECT = {
    IDENTITY_NICKNAME = "dt:facet_none:nickname",
    IDENTITY_FACTION = "dt:facet_none:faction",
}

function Choices.BuildAboutYouSubmenu(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    options = type(options) == "table" and options or {}
    local liveCtx = type(context) == "table" and context or {}
    local know = (type(liveCtx.knowledge) == "table" and liveCtx.knowledge) or knowledge or {}
    local rh = getRepeatHistory()
    local choices = {}
    local definitions = SemanticFoundation.GetStaticSuggestions(liveCtx)
    for _, definition in ipairs(definitions or {}) do
        local subject = tostring(definition.subject or "")
        local order = ABOUT_YOU_SUBMENU_ORDER[subject]
        if order then
            local noneSubj = FACET_NONE_SUBJECT[subject]
            local hiddenByNone = noneSubj and rh and type(rh.Check) == "function"
                and (not rh.Check(noneSubj, { scope = "pair", maxUses = 1 }, liveCtx))
            if not hiddenByNone then
                choices[#choices + 1] = {
                    id = "core." .. tostring(definition.id),
                    text = definition.utteranceFallback or definition.labelFallback or definition.id,
                    next = "about_you",
                    suppressNextPrompt = true,
                    response = function()
                        return Identity.DiscloseFacet(liveCtx, liveCtx.knowledge or know, subject,
                            canonicalName, canonicalParts, canonicalFaction)
                    end,
                    order = order,
                }
            end
        end
    end
    local roleKnown = (liveCtx.roleKnown == true) or (know.roleKnown == true)
        or (type(know.knownRoleLabel) == "string" and know.knownRoleLabel ~= "")
    if not roleKnown then
        choices[#choices + 1] = {
            id = "core.question.identity_occupation",
            text = "What do you do?",
            next = "about_you",
            suppressNextPrompt = true,
            response = function()
                return Identity.DiscloseFacet(liveCtx, liveCtx.knowledge or know, "IDENTITY_OCCUPATION",
                    canonicalName, canonicalParts, canonicalFaction)
            end,
            order = ABOUT_YOU_SUBMENU_ORDER.IDENTITY_OCCUPATION,
        }
    end
    if options.hideBackout ~= true and options.allowBackout ~= false then
        choices[#choices + 1] = {
            id = "about_you_back",
            kind = "ui_utility",
            text = "Back to topics",
            log = false,
            isBackout = true,
            next = "landing",
            suppressNextPrompt = true,
            order = 99,
        }
    end
    return choices
end

function Choices.HasAboutYouFacets(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    local list = Choices.BuildAboutYouSubmenu(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    for i = 1, #list do
        if list[i] and list[i].isBackout ~= true then
            return true
        end
    end
    return false
end

function Choices.BuildIdentityExchange(context, knowledge, canonicalName, canonicalParts, options)
    options = type(options) == "table" and options or {}
    local playerName = Identity.ResolveLocalPlayerName(context)
    local realUtterance = playerName ~= "" and ("I'm " .. playerName .. ".") or "I'll tell you my real name."
    local realLabel = "[Truth] " .. realUtterance
    local choices = {
        {
            id = "identity.choice.real_name",
            text = realLabel,
            utterance = realUtterance,
            response = function()
                local reply = Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_claim",
                        claimMode = "canonical",
                        claimedName = playerName ~= "" and playerName or nil,
                    }
                )
                return reply
            end,
            next = "landing",
            suppressNextPrompt = true,
            order = 10,
        },
        {
            id = "identity.choice.fake_name",
            text = "[Bluff] You can call me Sam.",
            utterance = "You can call me Sam.",
            response = function()
                local reply = Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_claim",
                        claimMode = "generated",
                        claimedName = "Sam",
                    }
                )
                return reply
            end,
            next = "landing",
            suppressNextPrompt = true,
            order = 15,
        },
        {
            id = "identity.choice.refuse_name",
            text = "[Refuse] I'd rather not say.",
            utterance = "I'd rather not say.",
            response = function()
                local reply = Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_evasion",
                        responseStyle = "rude",
                    }
                )
                return reply
            end,
            next = "landing",
            suppressNextPrompt = true,
            order = 20,
        },
    }
    if options.hideBackout ~= true and options.allowBackout ~= false then
        choices[#choices + 1] = {
            id = "identity_exchange_back",
            kind = "ui_utility",
            text = "Back to topics",
            log = false,
            isBackout = true,
            next = "landing",
            suppressNextPrompt = true,
            order = 99,
        }
    end
    return choices
end

function Choices.BuildActionChoice(action, params)
    local traderID = params.traderID
    local actorID = params.actorID
    local role = params.role
    local mode = params.mode
    local relationship = params.relationship
    local provider = params.provider
    local record = params.record
    local leaderID = params.leaderID
    local conversationContext = params.context

    if action.id == (DTCommon.TRADE_ACTION_ID or "DT.trade") then
        local cutOff = isTraderCutOff(record, relationship, actorID)
        if cutOff then
            return {
                id = action.id,
                text = "[Trade Refused] Packs are closed to you.",
                disabled = true,
                order = 5,
                when = { capability = "physicalTrade" },
                next = "landing",
                suppressNextPrompt = true,
                response = "We're done trading until you make things right.",
            }
        end
        local baseTradeText = DialogueLines.TradeChoice(role, mode, relationship, actorID)
        return {
            id = action.id,
            text = "[Trade] " .. tostring(baseTradeText or "Let's trade."),
            utterance = baseTradeText,
            variant = "warning",
            order = 5,
            when = { capability = "physicalTrade" },
            log = false,
            suppressNextPrompt = true,
            response = nil,
            action = function()
                local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                if core and type(core.CloseInline) == "function" then
                    core.CloseInline("trade_opened")
                end
                if core and type(core.Suspend) == "function" and core.instance then
                    core.Suspend({ keepHistory = false })
                end
                local client = DTCommon and DTCommon.Client
                if client and type(client.OpenTrader) == "function" then
                    return client.OpenTrader(traderID, {
                        mode = "trade",
                        accessMode = mode,
                        actorID = actorID,
                        npcID = actorID,
                        provider = provider,
                    })
                end
                return false, "trade_unavailable"
            end,
        }
    end
    if action.id == (DTCommon.REFERRAL_ACTION_ID or "DT.referral") then
        return {
            id = action.id,
            text = DialogueLines.TradeChoice("guard", mode, relationship, actorID),
            next = "landing",
            suppressNextPrompt = true,
            response = function()
                local ref = TraderReferral.PerformGuardToMerchantReferral(
                    conversationContext, Context.RecordFor(traderID) or record, actorID, {
                        leaderID = leaderID,
                        provider = provider,
                        relationship = relationship,
                        resolveActor = Context.ResolveActorReference,
                    }
                )
                return ref.text
            end,
            afterResponse = (mode == "radio") and function()
                local fn = params.getSwitchMemberFn and params.getSwitchMemberFn() or nil
                if type(fn) == "function" then
                    return fn() == true
                end
                return false
            end or nil,
        }
    end
    if action.id == (DTCommon.RUMORS_ACTION_ID or "DT.rumors") then
        local rh = getRepeatHistory()
        local pol = { scope = "pair", oncePerDay = true, invalidateKey = latestGossipInvalidateKey }
        if rh and type(rh.Check) == "function" and not rh.Check("topic:dt.rumors", pol, conversationContext) then
            return nil
        end
        return {
            id = action.id,
            text = "Any road news?",
            response = function()
                if rh and type(rh.Commit) == "function" then
                    rh.Commit("topic:dt.rumors", pol, conversationContext, "RUMORS_RECEIVED")
                end
                return Topics.NewsResponse(traderID)
            end,
        }
    end
    return {
        id = action.id,
        text = action.fallbackText or action.label or action.id,
        response = "I can help with that part of the caravan's work.",
    }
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
    local cutOff, liveSocial = isTraderCutOff(record, relationship, actorID)
    local liveApproval = (type(liveSocial) == "table" and tonumber(liveSocial.approval))
        or (type(relationship) == "table" and tonumber(relationship.approval))
        or 0
    local giftChoice = ActorLanding.BuildGiftChoice({
        approval = liveApproval,
        fedUp = cutOff,
        isPeaceOffering = cutOff,
        order = cutOff and 7 or 65,
    })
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
        local GUARD_BLOCKED_TOPICS = {
            ["dt.market_rumors"] = true,
            ["dt.buying_policy"] = true,
            ["dt.stock_query"] = true,
            ["dt.road_news"] = true,
            ["dt.whereabouts"] = true,
            ["dt.destination"] = true,
            ["dt.origin"] = true,
            ["dt.haggle"] = true,
        }
        local regChoices = TopicRegistry.BuildChoices("DynamicTrading", builtCtx)
        for i = 1, #regChoices do
            local rc = regChoices[i]
            if rc.topicID ~= "dt.summon" and rc.topicID ~= "dt.companion" and rc.topicID ~= "dt.identity_occupation" then
                if not (isGuardSpeaker and GUARD_BLOCKED_TOPICS[rc.topicID] == true) then
                    choices[#choices + 1] = rc
                end
            end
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
        local rh = getRepeatHistory()
        local marketStoryPol = {
            scope = "pair",
            cooldownHours = 48,
            subjectID = "story:dt.trader.market_negotiation",
            invalidateKey = marketRevisionInvalidateKey,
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
            local rhRv = getRepeatHistory()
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
