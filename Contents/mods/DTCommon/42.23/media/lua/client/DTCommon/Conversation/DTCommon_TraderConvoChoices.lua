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

function Choices.BuildAboutYouSubmenu(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    options = type(options) == "table" and options or {}
    local choices = {}
    local definitions = SemanticFoundation.GetStaticSuggestions(context)
    for _, definition in ipairs(definitions or {}) do
        local subject = tostring(definition.subject or "")
        local order = ABOUT_YOU_SUBMENU_ORDER[subject]
        if order then
            choices[#choices + 1] = {
                id = "core." .. tostring(definition.id),
                text = definition.utteranceFallback or definition.labelFallback or definition.id,
                next = "about_you",
                suppressNextPrompt = true,
                response = function()
                    return Identity.DiscloseFacet(context, context.knowledge or knowledge, subject,
                        canonicalName, canonicalParts, canonicalFaction)
                end,
                order = order,
            }
        end
    end
    choices[#choices + 1] = {
        id = "core.question.identity_occupation",
        text = "What do you do?",
        next = "about_you",
        suppressNextPrompt = true,
        response = function()
            return Identity.DiscloseFacet(context, context.knowledge or knowledge, "IDENTITY_OCCUPATION",
                canonicalName, canonicalParts, canonicalFaction)
        end,
        order = ABOUT_YOU_SUBMENU_ORDER.IDENTITY_OCCUPATION,
    }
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
        return {
            id = action.id,
            text = DialogueLines.TradeChoice(role, mode, relationship, actorID),
            when = { capability = "physicalTrade" },
            log = false,
            suppressNextPrompt = true,
            response = nil,
            action = function()
                local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                if core and type(core.CloseInline) == "function" then
                    core.CloseInline("trade_opened")
                end
                if core and type(core.Suspend) == "function"
                    and core.instance and core.instance.squadStage
                then
                    core.Suspend({ keepHistory = true })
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
        }
    end
    if action.id == (DTCommon.RUMORS_ACTION_ID or "DT.rumors") then
        return {
            id = action.id,
            text = "Any road news?",
            response = function() return Topics.NewsResponse(traderID) end,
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

    if not nameKnown then
        choices[#choices + 1] = {
            id = "core.question.identity",
            text = "What's your name?",
            next = "identity_exchange",
            order = 15,
        }
    elseif params.hasAboutYouFacets then
        choices[#choices + 1] = {
            id = "about_you",
            text = "Tell me about yourself.",
            next = "about_you",
            order = 15,
        }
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
        if leaderKnowledge and leaderKnowledge.roleKnown == true then
            choices[#choices + 1] = {
                id = "referral_handoff_merchant",
                text = DialogueLines.HandoffChoiceLabel(leaderKnowledge.knownName,
                    leaderKnowledge.nameKnown == true, true, "merchant"),
                log = false,
                suppressNextPrompt = true,
                action = function()
                    local fn = params.getSwitchMemberFn and params.getSwitchMemberFn() or nil
                    if type(fn) == "function" then
                        return fn({ actorID = leaderID })
                    end
                    return false
                end,
                order = 28,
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

    -- Discovered-peer follow-up chips ("Tell me about Marcus." -> "What's Marcus like?", etc.)
    local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    if coreInq and type(coreInq.BuildFollowUpChoices) == "function" then
        local peerChoices = coreInq.BuildFollowUpChoices(ctx)
        for i = 1, #peerChoices do
            local pc = peerChoices[i]
            if pc.kind ~= "ui_utility" then
                pc.next = "landing"
                pc.suppressNextPrompt = true
                pc.response = function()
                    local res = coreInq.TryDispatch(ctx, { rawText = pc.utterance or pc.text })
                    return type(res) == "table" and res.text or ""
                end
            else
                pc.next = "landing"
                pc.suppressNextPrompt = true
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
                        Topics.RequestRouteToPlayer(traderID)
                        return true
                    end
                    return false
                end,
            })
        end
        choices[#choices + 1] = {
            id = "dt.story.market_talk",
            text = "How's the market looking out on the roads?",
            utterance = "How's the market looking out on the roads?",
            log = false,
            suppressNextPrompt = true,
            action = function(_, source, sessionObj)
                openTraderStory("dt.trader.market_negotiation", sessionObj or source)
            end,
            order = 46,
        }
        choices[#choices + 1] = {
            id = "dt.story.road_checkin",
            text = "How are you holding up out there?",
            utterance = "How are you holding up out there?",
            log = false,
            suppressNextPrompt = true,
            action = function(_, source, sessionObj)
                openTraderStory("core.social.bond_checkin", sessionObj or source)
            end,
            order = 47,
        }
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
            local Terms = DTCommon and DTCommon.RendezvousTerms or nil
            local terms = nil
            if Terms and type(Terms.Evaluate) == "function" then
                local tx, ty = Topics.ResolveTraderCoords(traderID, liveRec)
                local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
                local px = player and type(player.getX) == "function" and tonumber(player:getX()) or nil
                local py = player and type(player.getY) == "function" and tonumber(player:getY()) or nil
                local distTiles = (tx and ty and px and py)
                    and math.sqrt((tx - px) * (tx - px) + (ty - py) * (ty - py)) or 450
                terms = Terms.Evaluate(liveRec, distTiles, {
                    bond = relationship and relationship.bond or 0,
                })
            end
            local summonQuota = terms and (tonumber(terms.minQuota or terms.fee) or 0) or 0
            local summonLabel = waitingRv and "Waiting at your coordinates"
                or (enRoute and "Heading your way (en route)"
                    or (summonQuota > 0
                        and ("Can you head my way? (min $" .. tostring(summonQuota) .. " trade)")
                        or "Can you head my way to trade?"))
            choices[#choices + 1] = {
                id = "summon_trader",
                text = summonLabel,
                utterance = "Can you head my way to trade?",
                enabled = (not enRoute) and (not waitingRv),
                tooltip = waitingRv and "Already arrived at your rendezvous point - go meet them to trade."
                    or (enRoute and "Already travelling to your coordinates - check your World Map for their route." or nil),
                response = function()
                    return Topics.RequestRouteToPlayer(traderID, {
                        bond = relationship and relationship.bond or 0,
                    })
                end,
                order = 15,
            }
            if enRoute then
                choices[#choices + 1] = {
                    id = "cancel_rendezvous",
                    text = "Call it off - don't head my way after all.",
                    utterance = "Call it off - don't head my way after all.",
                    tooltip = "Politely cancel the detour before they arrive (avoids wasting their time).",
                    response = function() return Topics.CancelRendezvous(traderID) end,
                    order = 16,
                }
            end
        end
        -- Gamified haggle choices: hovering highlights live green acceptance
        -- zones on Core's unified 2D Relationship Graph.
        local haggleSvc = rawget(DTCommon, "Haggle")
        if not haggleSvc then
            local okH, loadedH = pcall(require, "DTCommon/DTCommon_HaggleService")
            if okH and type(loadedH) == "table" then haggleSvc = loadedH end
        end
        if mode ~= "radio" and haggleSvc and type(haggleSvc.Attempt) == "function" then
            local traderTraits = (liveRec and (liveRec.traits or (liveRec.ca and liveRec.ca.traits))) or nil
            local haggleOptions = {
                { id = "dt.haggle.fair", text = "[Haggle] Any chance you can knock 8% off?", discount = 0.08, order = 67 },
                { id = "dt.haggle.bold", text = "[Haggle] Give me 20% off and we've got a deal.", discount = 0.20, order = 68 },
                { id = "dt.haggle.greedy", text = "[Haggle] Cut 35% off that price.", discount = 0.35, order = 69 },
            }
            for hi = 1, #haggleOptions do
                local opt = haggleOptions[hi]
                local reqID, reqCtx = haggleSvc.BuildGraphContext(opt.discount, traderTraits, nil, nil)
                choices[#choices + 1] = {
                    id = opt.id,
                    text = opt.text,
                    requirement = reqID,
                    requirementContext = reqCtx,
                    response = function()
                        local res = haggleSvc.Attempt({
                            traderID = traderID,
                            playerKey = "player:local",
                            requestedDiscount = opt.discount,
                            traderTraits = traderTraits,
                            relationship = relationship,
                            settlementID = liveRec and liveRec.ca and liveRec.ca.currentSettlementID or nil,
                        })
                        if not res then return "Not interested right now." end
                        if res.outcome == "accepted" then
                            return string.format("Deal - I'll knock %d%% off. (Patience %d/%d)",
                                math.floor(res.discount * 100), res.patience, res.maxPatience)
                        elseif res.outcome == "counter" then
                            return string.format("Too steep. Best I can do is %d%% off. (Patience %d/%d)",
                                math.floor(res.counterDiscount * 100), res.patience, res.maxPatience)
                        elseif res.outcome == "walked_away" then
                            return "Enough. We're done haggling for now."
                        elseif res.outcome == "locked" then
                            return "I already told you - price is final today."
                        end
                        return string.format("No chance. (Patience %d/%d)", res.patience, res.maxPatience)
                    end,
                    order = opt.order,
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
