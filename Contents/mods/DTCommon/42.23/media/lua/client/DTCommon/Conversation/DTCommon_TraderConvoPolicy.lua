-- DynamicTrading shared NLU policy & Dialogue response dispatch (all surfaces).
-- Kahlua2-safe Lua 5.1; <= 280 LOC (gifts/social/hooks in DTCommon_TraderConvoPolicy_Social.lua).

DTCommon = DTCommon or {}
DTCommon.TraderConvoPolicy = DTCommon.TraderConvoPolicy or {}

local Policy = DTCommon.TraderConvoPolicy
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local TopicRegistry = require "PsychopatzCore/ConvoEngine/TopicRegistry"
local SocialNLU = require "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local SocialSlice = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy_Social"
local Realization = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy_Realization"
local WorkingMemory = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"
local SocialPromises = require "PsychopatzCore/Actors/PsychopatzSocialPromises"
require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
require "DTCommon/Conversation/DTFactProviders"
require "PsychopatzCore/ConvoEngine/TurnPipeline"
require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics"
require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"
require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local DTConvoPack = require "DTCommon/Conversation/Pack"

if DTConvoPack and type(DTConvoPack.Register) == "function" then DTConvoPack.Register() end
if SocialNLU and type(SocialNLU.Register) == "function" then SocialNLU.Register() end
SocialSlice.RegisterHooks()

local function actorService()
    local loaded, service = pcall(require, "PsychopatzCore/Conversation/PsychopatzActorConversationService")
    if not loaded or type(service) ~= "table" or type(service.New) ~= "function" then return nil end
    return service
end

local function patternID(ir)
    return tostring(ir and ir.provenance and ir.provenance.pattern or "")
end

function Policy.ResponseFor(traderID, ir, context)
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
    local rawText = tostring((context and context.rawText) or (ir and ir.rawText) or "")
    local wm = (type(context) == "table" and type(context.workingMemory) == "table") and context.workingMemory or nil
    if not wm and type(context) == "table" and type(WorkingMemory.New) == "function" then
        wm = WorkingMemory.New()
        context.workingMemory = wm
    end
    local hydratedCtx, hydratedTokens = Realization.HydrateTraderContext(traderID, context, mode, role, approval)
    hydratedCtx.workingMemory = wm

    local effectiveIR = ir
    if wm and rawText ~= "" and type(WorkingMemory.PreResolve) == "function" then
        local pre = WorkingMemory.PreResolve(wm, rawText, hydratedCtx)
        if type(pre) == "table" and type(pre.topic) == "string" and pre.topic ~= "" then
            local isReq = (pre.topic == "radio_hold" or pre.topic == "sourcing_request"
                or pre.topic == "quick_trade_request" or pre.topic == "quick_trade_confirm")
            effectiveIR = {
                rawText = pre.rewrittenText or rawText,
                intent = isReq and "REQUEST" or "QUESTION",
                speechAct = isReq and "REQUEST" or "QUESTION",
                topic = pre.topic,
                confidence = 0.90,
                listRefine = pre.refine,
                declineRecommend = pre.declineRecommend == true,
                confirmQuickTrade = pre.confirmQuickTrade,
                pickedItem = pre.pickedItem,
                listKind = pre.listKind,
            }
        end
    end

    if TopicRegistry and type(TopicRegistry.Dispatch) == "function" then
        local dispatched = TopicRegistry.Dispatch(effectiveIR, hydratedCtx, { owner = "DynamicTrading" })
        if dispatched ~= nil then
            if wm and type(WorkingMemory.RecordTurn) == "function" then
                WorkingMemory.RecordTurn(wm, {
                    topic = (effectiveIR and effectiveIR.topic) or (ir and ir.topic),
                    branch = type(dispatched) == "table" and dispatched.branch or nil,
                    intent = effectiveIR and effectiveIR.intent or nil,
                    item = type(dispatched) == "table" and type(dispatched.itemMeta) == "table" and dispatched.itemMeta.displayName or nil,
                })
            end
            return dispatched
        end
    end

    local oosRes = Realization.ResolveOutOfScope(traderID, ir, rawText, hydratedCtx, hydratedTokens, sigInfo)
    if oosRes then return oosRes end

    local introducedName = Identity.ExtractPlayerSelfIntro(ir)
    if introducedName then
        -- Cross-caravan alias contradiction check via Core PsychopatzSocialPromises
        if SocialPromises and type(SocialPromises.CheckAliasContradiction) == "function" then
            local rec = Context.RecordFor(traderID)
            local peerEnv, peerIDs = Identity.BuildCaravanPeerEnv(rec, hydratedCtx.roster or (context and context.roster))
            local actorID = tostring(context and context.actorID or "")
            local actorStub = (actorID ~= "" and peerEnv.actorsByID[actorID])
                or (type(hydratedCtx.actor) == "table" and hydratedCtx.actor)
                or (rec and rec.ca) or nil
            if type(actorStub) == "table" then
                local contr = SocialPromises.CheckAliasContradiction(actorStub, hydratedCtx.playerKey or "player:local", introducedName, {
                    roster = peerIDs,
                    nowHours = hydratedCtx.worldAgeHours or 0,
                }, peerEnv)
                if type(contr) == "table" and contr.contradicted == true and type(contr.line) == "string" and contr.line ~= "" then
                    return { text = contr.line, branch = "ALIAS_CONTRADICTION_CAUGHT", chips = contr.choices, feeling = "suspicious", feelingFamily = "aversive" }
                end
                if type(SocialPromises.RecordPlayerClaim) == "function" then
                    SocialPromises.RecordPlayerClaim(actorStub, hydratedCtx.playerKey or "player:local", introducedName, false, hydratedCtx.worldAgeHours or 0)
                end
            end
        end
        local knowledge = type(context and context.knowledge) == "table" and context.knowledge or nil
        local actorID = tostring(context and context.actorID or "")
        if knowledge and knowledge.nameKnown ~= true and CoreClient
            and type(CoreClient.SubmitActorIdentityClaim) == "function" and actorID ~= ""
        then
            local accepted = CoreClient.SubmitActorIdentityClaim(actorID, {
                provider = context and context.provider, sourceActorID = context and context.sourceActorID,
                kind = "identity_claim", claimedName = introducedName, origin = "trader_conversation",
                trust = tonumber(rel.trust) or 0, approval = approval,
                channelMedium = mode, signalQuality = sigInfo and sigInfo.quality or nil,
            })
            if accepted == true then return { text = nil, branch = "PLAYER_INTRODUCED" } end
        end
        local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
        if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
            local composed = ActorIntro.Compose({
                actorID = actorID, kind = "identity_claim", truthful = true,
                playerFirst = introducedName,
                disclosedName = tostring(knowledge and knowledge.knownName or context and context.npcName or ""),
                roleID = role, factionName = context and context.factionName or nil,
                archetypeID = context and context.factionArchetypeID or nil, traits = context and context.traits or nil,
                familiarity = tonumber(rel.familiarity) or 0, trust = tonumber(rel.trust) or (trusted and 25 or 0),
                approval = approval,
                socialStyle = guarded and "hostile" or (trusted and "warm" or (sociability >= 0.7 and "warm" or nil)),
                personalitySociability = sociability >= 0.7 and "high" or nil, channelMedium = mode,
            })
            if composed and type(composed.reply) == "string" and composed.reply ~= "" then
                return { text = composed.reply, branch = "PLAYER_INTRODUCED" }
            end
        end
        return { text = "Good to meet you, " .. introducedName .. ".", branch = "PLAYER_INTRODUCED" }
    end

    local giftRes = SocialSlice.ResolveGiftOffer(traderID, ir, hydratedCtx, mode, sigInfo)
    if giftRes then return giftRes end

    local socialRes = SocialSlice.ResolveSocialAct(traderID, ir, hydratedCtx, approval, rawText)
    if socialRes then return socialRes end

    return Realization.ResolveCompositionalFallback(traderID, ir, rawText, hydratedCtx, hydratedTokens, sigInfo)
end

function Policy.BuildPolicy(traderID, defaultContext)
    return {
        Decide = function(ir, state, context)
            local effectiveContext = type(context) == "table" and context or defaultContext
            if type(defaultContext) == "table" and type(effectiveContext) == "table" and effectiveContext ~= defaultContext then
                if effectiveContext.relationship == nil then effectiveContext.relationship = defaultContext.relationship end
                if effectiveContext.personality == nil then
                    effectiveContext.personality = defaultContext.personality or (effectiveContext.actor and effectiveContext.actor.personality)
                end
                if effectiveContext.knowledge == nil then effectiveContext.knowledge = defaultContext.knowledge end
                if effectiveContext.npcName == nil then effectiveContext.npcName = defaultContext.npcName end
                if effectiveContext.signalInfo == nil then effectiveContext.signalInfo = defaultContext.signalInfo end
                if effectiveContext.workingMemory == nil then
                    defaultContext.workingMemory = defaultContext.workingMemory or WorkingMemory.New()
                    effectiveContext.workingMemory = defaultContext.workingMemory
                end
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
            return {
                schemaVersion = 1, kind = "dynamictrading_trader_decision",
                route = DTCommon.TRADER_NAMESPACE or "DT.trader",
                branch = response.branch, confidence = tonumber(ir and ir.confidence) or 0,
                intent = ir and ir.intent, speechAct = ir and ir.speechAct, action = response.action,
                chips = response.chips, requestedQty = response.requestedQty, stockStatus = response.stockStatus,
                response = {
                    text = response.text, portraitAnimation = response.portraitAnimation, performance = perfMeta,
                    feeling = response.feeling or (effectiveContext and effectiveContext.feeling),
                    feelingIntensity = response.feelingIntensity or (effectiveContext and effectiveContext.feelingIntensity),
                    feelingFamily = response.feelingFamily or (effectiveContext and effectiveContext.feelingFamily),
                },
                diagnostics = { pattern = patternID(ir), stateSequence = state and state.sequence },
            }
        end,
    }
end

function Policy.ActorFor(projection, actorID, name)
    local social = projection and projection.social or {}
    local identity = projection and projection.identity or Context.IdentityParts(projection, nil, name)
    return {
        actorId = actorID, id = actorID, identity = identity,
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
    local mode = options.mode or "radio"
    local rawCaps = { ["core.social"] = true }
    if Context.CanTrade(projection, role) then
        rawCaps[DTCommon.TRADE_CAPABILITY or "DT.trade"] = true
        rawCaps["dt.trade"] = true
    end
    local capabilities = type(Channel.ResolveForContext) == "function"
        and Channel.ResolveForContext({ mode = mode, signalInfo = options.signalInfo, capabilities = rawCaps, actorRole = role })
        or rawCaps
    local relationship = Context.ResolveRelationshipFrom(projection, record, options)
    local personality = (projection and (projection.personality or (projection.social and projection.social.personality)))
        or (relationship and relationship.personality)
    local resolvedFeeling = Context.ResolveTraderFeeling(projection, record, relationship, { actorID = actorID })
    return {
        actorID = actorID, traderID = traderID, npcID = actorID, npcName = name,
        isTrader = (role ~= "guard" and role ~= "caravan_guard"),
        provider = options.provider or projection and projection.provider or ca.provider or "DynamicTrading",
        providerState = options.providerState or projection and projection.providerState or ca.providerState,
        traderRole = role, capabilities = capabilities,
        feeling = resolvedFeeling.feeling, feelingIntensity = resolvedFeeling.feelingIntensity, feelingFamily = resolvedFeeling.feelingFamily,
        factionID = faction.factionID, factionName = faction.factionName,
        factionArchetypeID = faction.factionArchetypeID, factionPresentation = faction.factionPresentation,
        communityID = faction.communityID, conversationMode = mode, signalInfo = options.signalInfo,
        relationship = relationship, personality = personality,
        traits = (projection and projection.traits) or (record and (record.traits or (ca and ca.traits))) or nil,
        identity = identity, knownNickname = knowledge and knowledge.knownNickname,
        knownSurname = knowledge and knowledge.knownSurname, roleKnown = knowledge and knowledge.roleKnown == true,
        knownRoleID = knowledge and knowledge.knownRoleID, knownRoleLabel = knowledge and knowledge.knownRoleLabel,
        knowledge = knowledge, workingMemory = options.workingMemory or WorkingMemory.New(),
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
        context = context, authority = "client",
        conversationID = session and session.conversationID,
        responsePlanner = function(_, result) return result and result.decision and result.decision.response or nil end,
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
                    mode = "trade", accessMode = "nearby", actorID = actorID, npcID = actorID,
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
    if not loaded or type(input) ~= "table" or type(input.CreatePart) ~= "function" then return nil end
    partOptions = type(partOptions) == "table" and partOptions or {}
    return input.CreatePart(bounds, { owner = partOptions.owner, definition = partOptions.definition, spec = partOptions.spec })
end

return Policy
