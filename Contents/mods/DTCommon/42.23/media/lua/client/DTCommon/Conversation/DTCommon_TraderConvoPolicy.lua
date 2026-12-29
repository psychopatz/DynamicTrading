-- DynamicTrading shared NLU policy & Dialogue response dispatch (all surfaces).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoPolicy = DTCommon.TraderConvoPolicy or {}

local Policy = DTCommon.TraderConvoPolicy
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local SemanticFoundation = require "PsychopatzCore/ConvoEngine/Foundation"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local SocialNLU = require "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU"
local SocialActRegistry = require "PsychopatzCore/ConvoEngine/Social/SocialActRegistry"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local GiftOffer = require "PsychopatzCore/Actors/PsychopatzGiftOffer"
local ItemMatcher = require "PsychopatzCore/Inventory/PsychopatzInventoryItemMatcher"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
require "DTCommon/Conversation/DTFactProviders"
require "PsychopatzCore/ConvoEngine/TurnPipeline"
local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local DTConvoPack = require "DTCommon/Conversation/Pack"

if DTConvoPack and type(DTConvoPack.Register) == "function" then
    DTConvoPack.Register()
end

if SocialNLU and type(SocialNLU.Register) == "function" then
    SocialNLU.Register()
end

local okTR, CoreTradeRegistry = pcall(require, "PsychopatzCore/Actors/PsychopatzActorTradeRegistry")
if okTR and type(CoreTradeRegistry) == "table" and type(CoreTradeRegistry.Register) == "function" then
    CoreTradeRegistry.Register("dt.merchant", {
        kind = "merchant",
        label = "Let's trade.",
        ownerMod = "DynamicTrading",
        priority = 100,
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
                actorID = ctx and (ctx.actorID or ctx.npcID),
                npcID = ctx and (ctx.npcID or ctx.actorID),
                provider = ctx and ctx.provider,
            })
        end,
    })

    CoreTradeRegistry.Register("dt.caravan_guard_referral", {
        kind = "referral",
        label = "Who's running this caravan?",
        ownerMod = "DynamicTrading",
        priority = 90,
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
                    provider = ctx and ctx.provider,
                    relationship = ctx and ctx.relationship,
                    resolveActor = Context.ResolveActorReference,
                }
            )
            return true, ref
        end,
    })
end

-- Adopter consequence hook: tracks hostility/goodwill on DynamicTrading
-- traders without modifying PsychopatzCore.
if SocialActRegistry and type(SocialActRegistry.RegisterConsequenceHook) == "function" then
    SocialActRegistry.RegisterConsequenceHook("DynamicTrading.TraderSocial", function(ev)
        if type(ev) ~= "table" or not ev.actorID then return nil end
        local traderID = Context.TraderForNPC(ev.actorID)
        if not traderID then return nil end
        local rec = Context.RecordFor(traderID)
        if type(rec) == "table" then
            rec.socialFeedback = rec.socialFeedback or {}
            rec.socialFeedback[ev.targetKey or "player:local"] = {
                approval = tonumber(ev.approval) or 0,
                respect = tonumber(ev.respect) or 0,
                hostilityCount = tonumber(ev.hostilityCount) or 0,
                lastActID = ev.actID,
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
                approval = tonumber(ev.approval) or 0,
                respect = tonumber(ev.respect) or 0,
            }, { actorID = ev.actorID })
        end
        if nextFeeling and type(Context.ApplyTraderFeeling) == "function" then
            Context.ApplyTraderFeeling(nil, nextFeeling)
        end
        return { traderID = traderID, handled = true }
    end)
end

local function foundationResponse(poolID, seed, fallback)
    if SemanticFoundation and type(SemanticFoundation.GetResponse) == "function" then
        local variant = SemanticFoundation.GetResponse(poolID, { seed = seed })
        if type(variant) == "table" then
            local text = (DTCommon and type(DTCommon.TConvo) == "function" and variant.templateID)
                and DTCommon.TConvo(variant.templateID, variant.fallback)
                or variant.fallback
            if text and tostring(text) ~= "" and tostring(text) ~= tostring(variant.templateID) then
                return tostring(text)
            end
        end
    end
    return fallback
end

local function actorService()
    local loaded, service = pcall(require, "PsychopatzCore/Conversation/PsychopatzActorConversationService")
    if not loaded or type(service) ~= "table" or type(service.New) ~= "function" then
        return nil
    end
    return service
end

local function patternID(ir)
    return tostring(ir and ir.provenance and ir.provenance.pattern or "")
end

local function hasPattern(ir, value)
    return string.find(patternID(ir), value, 1, true) ~= nil
end

function Policy.ResponseFor(traderID, ir, context)
    local intent = tostring(ir and ir.intent or "")
    local topic = tostring(ir and ir.topic or "")
    local pattern = patternID(ir)
    local record = Context.RecordFor(traderID)
    local rel = type(context and context.relationship) == "table" and context.relationship or {}
    local pers = type(context and context.personality) == "table" and context.personality or {}
    local approval = tonumber(rel.approval) or 0
    local state = tostring(rel.state or "unknown")
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    local sociability = tonumber(pers.sociability) or 0.5
    local trusted = approval >= 25 or totalTrades >= 3
    local guarded = state == "enemy" or approval <= -15
    local sigInfo = context and context.signalInfo or nil
    local role = string.lower(tostring(context and context.traderRole or "merchant"))
    local mode = tostring(context and context.conversationMode or "radio")
    local isGuard = (role == "guard" or role == "caravan_guard")

    local function guardReferralResponse()
        local ref = TraderReferral.PerformGuardToMerchantReferral(context, record, context and context.actorID, {
            provider = context and context.provider,
            relationship = rel,
            resolveActor = Context.ResolveActorReference,
        })
        return {
            text = ref.text,
            branch = "GUARD_REFERRAL",
            action = (mode == "radio") and "DT.radio_handoff_merchant" or nil,
        }
    end

    -- 1. Primary path: O(1) dispatch through PsychopatzCore.ConvoEngine.TopicRegistry
    --    (owns ALL DynamicTrading topics: trade, stock_query, buying_policy, haggle,
    --    summon, guard_watch, companion, market_rumors, rumors, story, weather,
    --    origin, destination, settlement, whereabouts, trader_location, who, greeting,
    --    farewell, identity facets, and identity_evasion).
    if TopicRegistry and type(TopicRegistry.Dispatch) == "function" then
        local dispatchCtx = type(context) == "table" and context or {}
        if dispatchCtx.traderID == nil then dispatchCtx.traderID = traderID end
        if dispatchCtx.traderRole == nil then dispatchCtx.traderRole = role end
        if dispatchCtx.conversationMode == nil then dispatchCtx.conversationMode = mode end
        local dispatched = TopicRegistry.Dispatch(ir, dispatchCtx, { owner = "DynamicTrading" })
        if dispatched ~= nil then
            return dispatched
        end
    end
    local introducedName = Identity.ExtractPlayerSelfIntro(ir)
    if introducedName then
        local knowledge = type(context and context.knowledge) == "table" and context.knowledge or nil
        local actorID = tostring(context and context.actorID or "")
        if knowledge and knowledge.nameKnown ~= true and CoreClient
            and type(CoreClient.SubmitActorIdentityClaim) == "function"
            and actorID ~= ""
        then
            local accepted = CoreClient.SubmitActorIdentityClaim(actorID, {
                provider = context and context.provider,
                sourceActorID = context and context.sourceActorID,
                kind = "identity_claim",
                claimedName = introducedName,
                origin = "trader_conversation",
                trust = tonumber(rel.trust) or 0,
                approval = approval,
                channelMedium = mode,
                signalQuality = sigInfo and sigInfo.quality or nil,
            })
            if accepted == true then
                return { text = nil, branch = "PLAYER_INTRODUCED" }
            end
        end
        local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
        if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
            local composed = ActorIntro.Compose({
                actorID = actorID,
                kind = "identity_claim",
                truthful = true,
                playerFirst = introducedName,
                disclosedName = tostring(knowledge and knowledge.knownName or context and context.npcName or ""),
                roleID = role,
                factionName = context and context.factionName or nil,
                archetypeID = context and context.factionArchetypeID or nil,
                traits = context and context.traits or nil,
                familiarity = tonumber(rel.familiarity) or 0,
                trust = tonumber(rel.trust) or (trusted and 25 or 0),
                approval = approval,
                socialStyle = guarded and "hostile" or (trusted and "warm" or (sociability >= 0.7 and "warm" or nil)),
                personalitySociability = sociability >= 0.7 and "high" or nil,
                channelMedium = mode,
            })
            if composed and type(composed.reply) == "string" and composed.reply ~= "" then
                return { text = composed.reply, branch = "PLAYER_INTRODUCED" }
            end
        end
        return { text = "Good to meet you, " .. introducedName .. ".", branch = "PLAYER_INTRODUCED" }
    end
    -- 2. Unified spoken gift offers (single-recipient active speaker, strictly face-to-face)
    local rawText = tostring((context and context.rawText) or (ir and ir.rawText) or "")
    local compound = (rawText ~= "" and string.find(rawText, ",", 1, true) ~= nil)
        and GiftOffer.ParseCompound(rawText, nil, context) or nil
    local giftClass = (compound and compound.classification) or GiftOffer.Classify(ir)
    if giftClass then
        local channel = Channel.Resolve({ mode = mode, signalInfo = sigInfo })
        local actorID = tostring(context and context.actorID or traderID or "")
        if not Channel.HasCapability(channel, "physicalGift") then
            return {
                text = Channel.WrapDelivery(
                    "Can't hand things through a radio - hold onto it until we meet up.",
                    channel, actorID),
                branch = "GIFT_RADIO_BLOCKED",
            }
        end
        if giftClass.kind == "selection" then
            return {
                text = giftClass.isPeaceOffering
                    and "Alright - show me what you're offering."
                    or "What have you got?",
                branch = "GIFT_PICKER",
                nextNode = "gift_offer",
            }
        end
        local player = (context and context.player)
            or (type(getSpecificPlayer) == "function" and getSpecificPlayer(0) or nil)
        local match = player and ItemMatcher.Match(player, giftClass.query) or { status = "not_found" }
        if match.status == "matched" then
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            if socialClient and type(socialClient.SubmitGiftOffer) == "function" and actorID ~= "" then
                local accepted = socialClient.SubmitGiftOffer(actorID, match.fullType, {
                    itemID = match.itemID,
                    quantity = giftClass.quantity,
                    isPeaceOffering = giftClass.isPeaceOffering == true,
                    apologyTopic = giftClass.apologyTopic,
                    mode = mode,
                    medium = channel.medium,
                    signalQuality = channel.signalQuality,
                    actorRole = context and context.traderRole,
                    sourceActorID = context and context.sourceActorID,
                })
                if accepted == true then
                    return { text = nil, branch = "GIFT_SUBMITTED" }
                end
            end
            return { text = "Appreciate it.", branch = "GIFT_SUBMITTED" }
        elseif match.status == "ambiguous" then
            return {
                text = "Which one did you mean? Pick it from your pack.",
                branch = "GIFT_AMBIGUOUS",
                nextNode = "gift_offer",
            }
        else
            return {
                text = "Doesn't look like you've got any " .. tostring(giftClass.query or "of that") .. " on you.",
                branch = "GIFT_NOT_FOUND",
            }
        end
    end

    local socialAct = SocialActRegistry and SocialActRegistry.ResolveFromIR
        and SocialActRegistry.ResolveFromIR(ir) or nil
    if socialAct then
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
                mode = mode,
                medium = channel.medium,
                signalQuality = channel.signalQuality,
                actorRole = context and context.traderRole,
                voiceRegister = (context and context.traderRole == "guard") and "tactical" or "mercantile",
                sourceActorID = context and context.sourceActorID,
                apologyTopic = apTopic,
                rawText = rawText ~= "" and rawText or nil,
            })
            if accepted == true then
                return { text = nil, branch = "SOCIAL_ACT_" .. socialAct.id }
            end
        end
        -- Direct local fallback when ActorSocialClient transport isn't loaded
        local engine = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
        local reply = nil
        local dlg = engine and engine.Dialogue or nil
        if dlg and type(dlg.HasPool) == "function" and dlg.HasPool(socialAct.poolID) then
            reply = dlg.Select(socialAct.poolID, {
                actorID = actorID,
                roleID = tostring(context and context.traderRole or "trader"),
                channelMedium = channel.medium,
                signalQuality = channel.signalQuality,
                stance = (approval <= -15 and "negative") or (approval >= 25 and "positive") or "neutral",
                approval = approval,
            })
        end
        local catalog = engine and engine.ResponseCatalog or nil
        if not reply and catalog and type(catalog.Select) == "function" then
            local dslCtx = Channel.ToDSLContext(channel, {
                npcID = actorID,
                actorRole = tostring(context and context.traderRole or "trader"),
                actorVoiceRegister = (context and context.traderRole == "guard") and "tactical" or "mercantile",
                relationshipTier = (approval <= -15 and "hostile") or (approval < 0 and "wary")
                    or (approval >= 25 and "friendly") or "stranger",
            })
            local ok, v = pcall(catalog.Select, socialAct.poolID, dslCtx, actorID .. ":" .. socialAct.id)
            if ok and type(v) == "table" and type(v.fallback) == "string" and v.fallback ~= "" then
                reply = v.fallback
            end
        end
        reply = reply or (channel.isRemote
            and "Watch your mouth over the airwaves."
            or "Watch how you talk to me.")
        return {
            text = Channel.WrapDelivery(reply, channel, actorID),
            branch = "SOCIAL_ACT_" .. socialAct.id,
        }
    end
    return { text = "Tell me what you need from the road.", branch = "TRADER_UNHANDLED" }
end

function Policy.BuildPolicy(traderID, defaultContext)
    return {
        Decide = function(ir, state, context)
            local effectiveContext = type(context) == "table" and context or defaultContext
            if type(defaultContext) == "table" and type(effectiveContext) == "table" and effectiveContext ~= defaultContext then
                if effectiveContext.relationship == nil then effectiveContext.relationship = defaultContext.relationship end
                if effectiveContext.personality == nil then
                    effectiveContext.personality = defaultContext.personality
                        or (effectiveContext.actor and effectiveContext.actor.personality)
                end
                if effectiveContext.knowledge == nil then effectiveContext.knowledge = defaultContext.knowledge end
                if effectiveContext.npcName == nil then effectiveContext.npcName = defaultContext.npcName end
                if effectiveContext.signalInfo == nil then effectiveContext.signalInfo = defaultContext.signalInfo end
            end
            local response = Policy.ResponseFor(traderID, ir, effectiveContext)
            local sigInfo = type(effectiveContext) == "table" and effectiveContext.signalInfo or nil
            local perfMeta = {}
            if type(response.performance) == "table" then
                for k, v in pairs(response.performance) do perfMeta[k] = v end
            elseif type(response.performance) == "string" and response.performance ~= "" then
                perfMeta.anim = response.performance
            end
            perfMeta.branch = perfMeta.branch or response.branch
            perfMeta.act = perfMeta.act or (ir and (ir.speechAct or ir.intent))
            perfMeta.channelMedium = perfMeta.channelMedium or (effectiveContext and effectiveContext.conversationMode) or "radio"
            perfMeta.signalQuality = perfMeta.signalQuality or (type(sigInfo) == "table" and tonumber(sigInfo.quality) or nil)
            perfMeta.voiceRegister = perfMeta.voiceRegister or (effectiveContext and effectiveContext.voiceRegister)
                or ((effectiveContext and (effectiveContext.traderRole == "guard" or effectiveContext.traderRole == "caravan_guard"))
                    and "tactical" or "mercantile")
            local feeling = response.feeling or (effectiveContext and effectiveContext.feeling)
            local feelingIntensity = response.feelingIntensity or (effectiveContext and effectiveContext.feelingIntensity)
            local feelingFamily = response.feelingFamily or (effectiveContext and effectiveContext.feelingFamily)
            return {
                schemaVersion = 1,
                kind = "dynamictrading_trader_decision",
                route = DTCommon.TRADER_NAMESPACE or "DT.trader",
                branch = response.branch,
                confidence = tonumber(ir and ir.confidence) or 0,
                intent = ir and ir.intent,
                speechAct = ir and ir.speechAct,
                action = response.action,
                response = {
                    text = response.text,
                    portraitAnimation = response.portraitAnimation,
                    performance = perfMeta,
                    feeling = feeling,
                    feelingIntensity = feelingIntensity,
                    feelingFamily = feelingFamily,
                },
                diagnostics = {
                    pattern = patternID(ir),
                    stateSequence = state and state.sequence,
                },
            }
        end,
    }
end

function Policy.ActorFor(projection, actorID, name)
    local social = projection and projection.social or {}
    local identity = projection and projection.identity or Context.IdentityParts(projection, nil, name)
    return {
        actorId = actorID,
        id = actorID,
        identity = identity,
        persona = projection and projection.persona,
        social = {
            personality = projection and projection.personality or social.personality,
            relationships = projection and projection.relationships or social.relationships,
        },
        knowledge = projection and projection.knowledge,
    }
end

function Policy.ContextFor(traderID, actorID, name, projection, record, options, knowledge)
    local faction = Context.VisibleFaction(projection, record, knowledge)
    local identity = knowledge and knowledge.identity
    if not identity and (not knowledge or knowledge.nameKnown ~= false) then
        identity = Context.IdentityParts(projection, record, name)
    end
    local ca = record and record.ca or {}
    local role = Context.RoleFor(projection, options, record, actorID)
    local capabilities = {}
    if Context.CanTrade(projection, role) then
        capabilities[DTCommon.TRADE_CAPABILITY or "DT.trade"] = true
    end
    local relationship = Context.ResolveRelationshipFrom(projection, record, options)
    local personality = (projection and (projection.personality
        or (projection.social and projection.social.personality)))
        or (relationship and relationship.personality)
    local resolvedFeeling = Context.ResolveTraderFeeling(projection, record, relationship, {
        actorID = actorID,
    })
    return {
        actorID = actorID,
        traderID = traderID,
        npcID = actorID,
        npcName = name,
        provider = options.provider or projection and projection.provider or ca.provider or "DynamicTrading",
        providerState = options.providerState or projection and projection.providerState or ca.providerState,
        traderRole = role,
        capabilities = capabilities,
        feeling = resolvedFeeling.feeling,
        feelingIntensity = resolvedFeeling.feelingIntensity,
        feelingFamily = resolvedFeeling.feelingFamily,
        factionID = faction.factionID,
        factionName = faction.factionName,
        factionArchetypeID = faction.factionArchetypeID,
        factionPresentation = faction.factionPresentation,
        communityID = faction.communityID,
        conversationMode = options.mode or "radio",
        signalInfo = options.signalInfo,
        relationship = relationship,
        personality = personality,
        traits = (projection and projection.traits) or (record and (record.traits or (ca and ca.traits))) or nil,
        identity = identity,
        knownNickname = knowledge and knowledge.knownNickname,
        knownSurname = knowledge and knowledge.knownSurname,
        roleKnown = knowledge and knowledge.roleKnown == true,
        knownRoleID = knowledge and knowledge.knownRoleID,
        knownRoleLabel = knowledge and knowledge.knownRoleLabel,
        knowledge = knowledge,
    }
end

function Policy.CreateService(view, traderID, actorID, name, projection, record, options, knowledge)
    local Service = actorService()
    if not Service then return nil, "core_actor_service_unavailable" end
    local context = Policy.ContextFor(traderID, actorID, name, projection, record, options, knowledge)
    local session = view and view.session
    local service, reason = Service.New({
        actor = Policy.ActorFor(projection, actorID, name),
        policy = Policy.BuildPolicy(traderID, context),
        context = context,
        authority = "client",
        conversationID = session and session.conversationID,
        responsePlanner = function(_, result)
            return result and result.decision and result.decision.response or nil
        end,
    })
    if not service then return nil, reason or "core_actor_service_create_failed" end
    return service
end

function Policy.HandleSemanticResult(traderID, actorID, projection, record, result)
    for _, part in ipairs(result and result.parts or {}) do
        local decision = part and part.decision or nil
        if decision and decision.action == (DTCommon.TRADE_ACTION_ID or "DT.trade") then
            local client = DTCommon and DTCommon.Client or nil
            if client and type(client.OpenTrader) == "function" then
                local opened, reason = client.OpenTrader(traderID, {
                    mode = "trade",
                    accessMode = "nearby",
                    actorID = actorID,
                    npcID = actorID,
                    provider = projection and projection.provider or record and record.ca and record.ca.provider,
                })
                if opened ~= true then return false, reason or "trade_unavailable" end
            else
                return false, "trade_unavailable"
            end
        end
    end
    return true
end

function Policy.SemanticInputFactory(bounds, partOptions)
    local loaded, input = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzActorConversationInput")
    if not loaded or type(input) ~= "table" or type(input.CreatePart) ~= "function" then
        return nil
    end
    partOptions = type(partOptions) == "table" and partOptions or {}
    return input.CreatePart(bounds, {
        owner = partOptions.owner,
        definition = partOptions.definition,
        spec = partOptions.spec,
    })
end

return Policy
