-- DynamicTrading trader social acts, spoken gift pipeline & trade registry hooks.
-- Cohesive slice extracted from DTCommon_TraderConvoPolicy.lua (<= 240 LOC, Kahlua2-safe).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local Channel = require "PsychopatzCore/Conversation/PC_ConversationChannel"
local GiftOffer = require "PsychopatzCore/Actors/PC_GiftOffer"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"

local SocialSlice = {}

function SocialSlice.RegisterHooks()
    local CoreTradeRegistry = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorTradeRegistry")
    if type(CoreTradeRegistry) == "table" and type(CoreTradeRegistry.Register) == "function" then
        CoreTradeRegistry.Register("dt.merchant", {
            kind = "merchant", label = "Let's trade.", ownerMod = "DynamicTrading", priority = 100,
            matches = function(ctx)
                if type(ctx) ~= "table" then return false end
                local actorID = ctx.actorID or ctx.npcID
                local traderID = ctx.traderID or (actorID and Context.TraderForNPC(actorID))
                if not traderID then return false end
                local role = string.lower(tostring(ctx.traderRole or ctx.role or ""))
                if role == "guard" or role == "caravan_guard" then return false end
                return true, { traderID = traderID }
            end,
            open = function(ctx, opts, meta)
                local client = DTCommon and DTCommon.Client
                local traderID = (meta and meta.traderID) or (ctx and ctx.traderID)
                if not client or type(client.OpenTrader) ~= "function" or not traderID then
                    return false, "dt_client_unavailable"
                end
                return client.OpenTrader(traderID, {
                    mode = "trade",
                    accessMode = (opts and opts.accessMode) or (ctx and ctx.conversationMode) or "in_person",
                    actorID = ctx and (ctx.actorID or ctx.npcID), npcID = ctx and (ctx.npcID or ctx.actorID),
                    provider = ctx and ctx.provider,
                })
            end,
        })
        CoreTradeRegistry.Register("dt.caravan_guard_referral", {
            kind = "referral", label = "Who's running this caravan?", ownerMod = "DynamicTrading", priority = 90,
            matches = function(ctx)
                if type(ctx) ~= "table" then return false end
                local actorID = ctx.actorID or ctx.npcID
                local traderID = ctx.traderID or (actorID and Context.TraderForNPC(actorID))
                if not traderID then return false end
                local role = string.lower(tostring(ctx.traderRole or ctx.role or ""))
                return (role == "guard" or role == "caravan_guard"), { traderID = traderID }
            end,
            open = function(ctx, _opts, meta)
                local traderID = (meta and meta.traderID) or (ctx and ctx.traderID)
                local rec = traderID and Context.RecordFor(traderID) or nil
                local ref = TraderReferral.PerformGuardToMerchantReferral(
                    ctx, rec, ctx and (ctx.actorID or ctx.npcID), {
                        provider = ctx and ctx.provider, relationship = ctx and ctx.relationship,
                        resolveActor = Context.ResolveActorReference,
                    })
                return true, ref
            end,
        })
    end

    if SocialActRegistry and type(SocialActRegistry.RegisterConsequenceHook) == "function" then
        SocialActRegistry.RegisterConsequenceHook("DynamicTrading.TraderSocial", function(ev)
            if type(ev) ~= "table" or not ev.actorID then return nil end
            local traderID = Context.TraderForNPC(ev.actorID)
            if not traderID then return nil end
            local rec = Context.RecordFor(traderID)
            if type(rec) == "table" then
                rec.socialFeedback = rec.socialFeedback or {}
                rec.socialFeedback[ev.targetKey or "player:local"] = {
                    approval = tonumber(ev.approval) or 0, respect = tonumber(ev.respect) or 0,
                    hostilityCount = tonumber(ev.hostilityCount) or 0, lastActID = ev.actID,
                    priceModifier = (ev.approval and ev.approval <= -15) and 1.25
                        or ((ev.approval and ev.approval >= 25) and 0.92 or 1.0),
                }
            end
            local actID = string.upper(tostring(ev.actID or ""))
            local nextFeeling = nil
            if ev.fedUp == true or actID == "INSULT" or actID == "THREATEN" or actID == "ANTAGONIZE" then
                nextFeeling = { feeling = "angry", feelingIntensity = "strong", feelingFamily = "aversive" }
            elseif actID == "GIFT_BACKFIRE" or ev.disposition == "backfire" then
                nextFeeling = { feeling = "disgust", feelingIntensity = "strong", feelingFamily = "aversive" }
            elseif actID == "GIFT" then
                nextFeeling = { feeling = "grateful", feelingIntensity = "moderate", feelingFamily = "positive" }
            elseif actID == "COMPLIMENT" or actID == "PRAISE" then
                nextFeeling = { feeling = "happy", feelingIntensity = "moderate", feelingFamily = "positive" }
            elseif ev.approval ~= nil then
                nextFeeling = Context.ResolveTraderFeeling(nil, rec, {
                    approval = tonumber(ev.approval) or 0, respect = tonumber(ev.respect) or 0,
                }, { actorID = ev.actorID })
            end
            if nextFeeling and type(Context.ApplyTraderFeeling) == "function" then
                Context.ApplyTraderFeeling(nil, nextFeeling)
            end
            return { traderID = traderID, handled = true }
        end)
    end
end

function SocialSlice.ResolveGiftOffer(traderID, ir, context, mode, sigInfo)
    local rawText = tostring((context and context.rawText) or (ir and ir.rawText) or "")
    local actorID = tostring((context and context.actorID) or traderID or "")
    local player = (context and context.player)
        or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
    local channel = Channel.Resolve({ mode = mode, signalInfo = sigInfo })
    local evalCtx = {
        actorID = actorID, actor = context and context.actor or nil,
        relationship = context and context.relationship or nil,
        rawText = rawText, targetKey = context and context.targetKey or "player:local",
        pad = context and context.pad or nil,
        voiceRegister = context and context.voiceRegister or nil,
        profanityStyle = context and context.profanityStyle or nil,
        warmth = context and context.warmth or nil,
        verbosity = context and context.verbosity or nil,
        feeling = context and context.feeling or nil,
        feelingFamily = context and context.feelingFamily or nil,
        tokens = context and context.tokens or nil,
    }
    local ev = GiftOffer.EvaluateTurn(rawText, ir, player, channel, evalCtx)
    if not ev then return nil end
    if ev.status == "radio_blocked" then
        return { text = ev.reply, branch = "GIFT_RADIO_BLOCKED" }
    end
    if ev.status == "selection" then
        return {
            text = ev.reply, branch = "GIFT_PICKER", nextNode = "gift_offer",
            requestedQty = ev.requestedQty, isPeaceOffering = ev.isPeaceOffering,
        }
    end
    if ev.status == "empty" then
        return { text = ev.reply, branch = "GIFT_NOT_FOUND", requestedQty = ev.requestedQty }
    end
    if ev.status == "ambiguous" then
        return {
            text = ev.reply, branch = "GIFT_AMBIGUOUS", nextNode = "gift_offer",
            chips = ev.chips, requestedQty = ev.requestedQty,
            isPeaceOffering = ev.isPeaceOffering, apologyTopic = ev.apologyTopic,
        }
    end
    if ev.status == "backfire" then
        return {
            text = ev.reply, branch = "GIFT_ROTTEN_BACKFIRE",
            feeling = "disgust", feelingIntensity = "strong", feelingFamily = "aversive",
        }
    end

    -- Fulfill active SocialPromises quirk micro-favor if the gifted item matches!
    local favorReply = nil
    local Promises = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_SocialPromises")
    if type(Promises) == "table" and type(Promises.GetActivePromise) == "function" then
        local rec = Context.RecordFor(traderID)
        local actorObj = (type(context and context.actor) == "table" and context.actor) or (rec and rec.ca) or nil
        local pKey = (context and (context.playerKey or context.targetKey)) or "player:local"
        local activeProm = actorObj and Promises.GetActivePromise(actorObj, pKey) or nil
        if type(activeProm) == "table" and activeProm.itemTag then
            local hay = string.lower(tostring(ev.fullType or "") .. " " .. tostring(ev.displayName or "") .. " " .. rawText)
            local tag = string.lower(tostring(activeProm.itemTag))
            local matched = string.find(hay, tag, 1, true) ~= nil
                or (tag == "cigarettes" and (string.find(hay, "smoke", 1, true) or string.find(hay, "cigar", 1, true)))
                or (tag == "candy" and (string.find(hay, "chocolate", 1, true) or string.find(hay, "pop", 1, true) or string.find(hay, "soda", 1, true)))
                or (tag == "book" and (string.find(hay, "magazine", 1, true) or string.find(hay, "novel", 1, true)))
            if matched then
                local okF, fRes = Promises.FulfillPromise(actorObj, pKey, { nowHours = (context and context.worldAgeHours) or 0 })
                if okF and type(fRes) == "table" and type(fRes.text) == "string" then
                    favorReply = fRes.text .. " I'll knock a fair cut off your next deal at my counter."
                end
            end
        end
    end

    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    if socialClient and type(socialClient.SubmitGiftOffer) == "function" and actorID ~= "" then
        local accepted = socialClient.SubmitGiftOffer(actorID, ev.fullType, {
            itemID = ev.match and ev.match.itemID or nil,
            itemIDs = ev.itemIDs,
            quantity = ev.acceptedQty,
            requestedQty = ev.requestedQty,
            stockStatus = ev.status,
            isPeaceOffering = ev.isPeaceOffering == true,
            apologyTopic = ev.apologyTopic,
            mode = mode, medium = channel.medium, signalQuality = channel.signalQuality,
            actorRole = context and context.traderRole, sourceActorID = context and context.sourceActorID,
        })
        if accepted == true then
            return {
                text = favorReply, branch = favorReply and "FAVOR_PROMISE_FULFILLED" or "GIFT_SUBMITTED",
                stockStatus = ev.status, acceptedQty = ev.acceptedQty, requestedQty = ev.requestedQty,
            }
        end
    end
    return {
        text = favorReply or ev.reply, branch = favorReply and "FAVOR_PROMISE_FULFILLED" or "GIFT_SUBMITTED",
        stockStatus = ev.status, acceptedQty = ev.acceptedQty, requestedQty = ev.requestedQty,
        feeling = "grateful", feelingFamily = "positive",
    }
end

function SocialSlice.ResolveSocialAct(traderID, ir, context, approval, rawText)
    local socialAct = SocialActRegistry and SocialActRegistry.ResolveFromIR
        and SocialActRegistry.ResolveFromIR(ir) or nil
    if not socialAct then return nil end
    local mode = tostring(context and context.conversationMode or "in_person")
    local sigInfo = context and context.signalInfo or nil
    local channel = Channel.Resolve({ mode = mode, signalInfo = sigInfo })
    local actorID = tostring(context and context.actorID or traderID or "")
    local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
    if socialClient and type(socialClient.SubmitSocialAct) == "function" and actorID ~= "" then
        local apTopic = (type(ir and ir.extensions) == "table" and ir.extensions.apologyTopic)
            or (type(ir and ir.slots) == "table" and ir.slots.apologyTopic and ir.slots.apologyTopic.value)
            or nil
        local accepted = socialClient.SubmitSocialAct(actorID, socialAct.id, {
            mode = mode, medium = channel.medium, signalQuality = channel.signalQuality,
            actorRole = context and context.traderRole,
            voiceRegister = (context and context.traderRole == "guard") and "tactical" or "mercantile",
            sourceActorID = context and context.sourceActorID,
            apologyTopic = apTopic, rawText = rawText ~= "" and rawText or nil,
        })
        if accepted == true then return { text = nil, branch = "SOCIAL_ACT_" .. socialAct.id } end
    end
    local engine = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    local reply = nil
    local dlg = engine and engine.Dialogue or nil
    if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(socialAct.poolID) then
        local actCtx = {
            actorID = actorID, roleID = tostring(context and context.traderRole or "trader"),
            channelMedium = channel.medium, channel = channel.medium, signalQuality = channel.signalQuality,
            stance = (approval <= -15 and "negative") or (approval >= 25 and "positive") or "neutral",
            approval = approval,
            voiceRegister = context and context.voiceRegister or nil,
            profanityStyle = context and context.profanityStyle or nil,
            warmth = context and context.warmth or nil,
        }
        if context and context.feeling and context.feeling ~= "calm" then
            actCtx.feeling = context.feeling
            actCtx.feelingFamily = context.feelingFamily
        end
        reply = dlg.Select(socialAct.poolID, actCtx, context and context.tokens or nil)
    end
    local catalog = engine and engine.ResponseCatalog or nil
    if not reply and catalog and type(catalog.Select) == "function" then
        local dslCtx = Channel.ToDSLContext(channel, {
            npcID = actorID, actorRole = tostring(context and context.traderRole or "trader"),
            actorVoiceRegister = (context and context.traderRole == "guard") and "tactical" or "mercantile",
            relationshipTier = (approval <= -15 and "hostile") or (approval < 0 and "wary")
                or (approval >= 25 and "friendly") or "stranger",
        })
        local ok, v = pcall(catalog.Select, socialAct.poolID, dslCtx, actorID .. ":" .. socialAct.id)
        if ok and type(v) == "table" and type(v.fallback) == "string" and v.fallback ~= "" then reply = v.fallback end
    end
    reply = reply or (channel.isRemote and "Watch your mouth over the airwaves." or "Watch how you talk to me.")
    return { text = Channel.WrapDelivery(reply, channel, actorID), branch = "SOCIAL_ACT_" .. socialAct.id }
end

return SocialSlice
