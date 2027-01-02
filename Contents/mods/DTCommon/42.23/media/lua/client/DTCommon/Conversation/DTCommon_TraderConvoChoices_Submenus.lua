-- About-you submenu, identity exchange choices, action choice builder, and
-- shared RepeatHistory/cutoff helpers for DTCommon.TraderConvoChoices.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local M = {}

local SemanticFoundation = require "PsychopatzCore/ConvoEngine/Foundation"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local SocialConsequences = require "PsychopatzCore/Actors/PC_SocialConsequences"

function M.isTraderCutOff(record, relationship, actorID)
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

function M.AboutYouPrompt(context)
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

function M.IdentityExchangePrompt(context)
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

function M.getRepeatHistory()
    local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
    if conv and type(conv.RepeatHistory) == "table" then return conv.RepeatHistory end
    local mod = PC_Util.optionalRequire("PsychopatzCore/Conversation/PC_ConversationRepeatHistory")
    return (type(mod) == "table") and mod or nil
end

function M.marketRevisionInvalidateKey(ctx)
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

function M.BuildAboutYouSubmenu(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    options = type(options) == "table" and options or {}
    local liveCtx = type(context) == "table" and context or {}
    local know = (type(liveCtx.knowledge) == "table" and liveCtx.knowledge) or knowledge or {}
    local rh = M.getRepeatHistory()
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

function M.HasAboutYouFacets(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    local list = M.BuildAboutYouSubmenu(context, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    for i = 1, #list do
        if list[i] and list[i].isBackout ~= true then
            return true
        end
    end
    return false
end

function M.BuildIdentityExchange(context, knowledge, canonicalName, canonicalParts, options)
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
                return Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_claim",
                        claimMode = "canonical",
                        claimedName = playerName ~= "" and playerName or nil,
                    }
                )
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
                return Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_claim",
                        claimMode = "generated",
                        claimedName = "Sam",
                    }
                )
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
                return Identity.SubmitExchange(
                    context, context.knowledge or knowledge, canonicalName, canonicalParts, {
                        kind = "identity_evasion",
                        responseStyle = "rude",
                    }
                )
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

function M.BuildActionChoice(action, params)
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
        local cutOff = M.isTraderCutOff(record, relationship, actorID)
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
        local rh = M.getRepeatHistory()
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

return M
