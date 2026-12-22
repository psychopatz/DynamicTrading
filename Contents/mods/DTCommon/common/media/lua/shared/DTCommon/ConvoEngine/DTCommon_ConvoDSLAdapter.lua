-- Dynamic Trading adopter bridge for PsychopatzCore's shared runtime .convo DSL engine
-- and server-authoritative ActorSocialAuthority relationship pipeline.
-- Enables Dynamic Trading traders to use actor-agnostic .convo branching stories and
-- earn/lose persistent approval, respect, familiarity, and morale identically to ProjectHoomans NPCs.
-- Kahlua2 / Lua 5.1 safe.

DTCommon = DTCommon or {}
DTCommon.ConvoDSL = DTCommon.ConvoDSL or {}

local Adapter = DTCommon.ConvoDSL
local CoreDSL = require "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL"
local OfferRealizer = CoreDSL.OfferRealizer

Adapter.VERSION = 2
Adapter.MOD_ID = "DTCommon"
Adapter.CoreDSL = CoreDSL
Adapter.SpeechTransport = CoreDSL.SpeechTransport
Adapter.EpistemicReference = CoreDSL.EpistemicReference
Adapter.ConversationDirector = CoreDSL.ConversationDirector
Adapter.PacingQueue = CoreDSL.PacingQueue

CoreDSL.RegisterModSource(Adapter.MOD_ID)

local function extractPersonality(traderRecord)
    if type(traderRecord) ~= "table" then return {} end
    if type(traderRecord.social) == "table" and type(traderRecord.social.personality) == "table" then
        return traderRecord.social.personality
    end
    if type(traderRecord.personality) == "table" then
        return traderRecord.personality
    end
    return {}
end

local function extractActorID(traderRecord)
    if type(traderRecord) ~= "table" then return nil end
    if type(traderRecord.ca) == "table" and traderRecord.ca.actorID then
        return tostring(traderRecord.ca.actorID)
    end
    if traderRecord.actorID then return tostring(traderRecord.actorID) end
    if traderRecord.id then return tostring(traderRecord.id) end
    return nil
end

function Adapter.ProjectTraderContext(traderRecord, baseContext)
    local ctx = {}
    if type(baseContext) == "table" then
        for k, v in pairs(baseContext) do ctx[k] = v end
    end
    ctx.actorRole = ctx.actorRole or "trader"
    local personality = extractPersonality(traderRecord)
    CoreDSL.ProjectPersonalityContext(personality, ctx)
    if type(traderRecord) == "table" then
        if traderRecord.archetype and not ctx.tradeArchetype then
            ctx.tradeArchetype = tostring(traderRecord.archetype)
        end
        if traderRecord.isCaravan ~= nil and ctx.tradeIsCaravan == nil then
            ctx.tradeIsCaravan = traderRecord.isCaravan == true
        end
        local settlementID = ctx.settlementID
            or (type(traderRecord.ca) == "table"
                and (traderRecord.ca.currentSettlementID or traderRecord.ca.homeSettlementID or traderRecord.ca.lastSettlementID))
            or nil
        if settlementID and settlementID ~= "" then
            local placePres = rawget(DTCommon, "PlacePresentation")
            local placeName = (placePres and type(placePres.Resolve) == "function")
                and placePres.Resolve(settlementID)
                or nil
            if placeName and placeName ~= "" then
                ctx["market.settlement"] = tostring(placeName)
            end
            local sumOpts = ctx.now ~= nil and { now = ctx.now } or nil
            local pres = rawget(DTCommon, "MarketEventPresentation")
            if pres and type(pres.Summary) == "function" then
                local summary = pres.Summary(settlementID, traderRecord, sumOpts)
                local top = summary and summary.events and summary.events[1] or nil
                if top then
                    ctx["market.event_type"] = tostring(top.eventType or "")
                    ctx["market.target_label"] = tostring(top.targetLabel or top.targetKey or "")
                    ctx["market.cause"] = tostring(top.cause or "")
                    if top.actorHint then
                        ctx["market.actor"] = tostring(top.actorHint)
                    end
                end
            end
            local wanted = rawget(DTCommon, "WantedOrders")
            if wanted and type(wanted.GenerateForSettlement) == "function" then
                local orders = wanted.GenerateForSettlement(settlementID)
                local wText = wanted.FormatSummary(orders)
                if wText then ctx["market.wanted_label"] = wText end
            end
        end
    end
    return ctx
end

function Adapter.PickAutonomousChoice(storyID, nodeID, traderRecord, context, opts)
    local story = CoreDSL.GetStory(storyID)
    if type(story) ~= "table" or type(story.nodes) ~= "table" then return nil end
    local node = story.nodes[tostring(nodeID or story.initial or "start")]
    if type(node) ~= "table" or type(node.branchOffers) ~= "table" then return nil end
    local personality = extractPersonality(traderRecord)
    local ctx = Adapter.ProjectTraderContext(traderRecord, context)
    return OfferRealizer.PickAutonomous(node.branchOffers, personality, ctx, opts)
end

function Adapter.ResolveAndApplyReaction(storyID, nodeID, traderRecord, targetKey, context, opts)
    opts = type(opts) == "table" and opts or {}
    local ctx = Adapter.ProjectTraderContext(traderRecord, context)
    local reaction = CoreDSL.ResolveReaction(storyID, nodeID, ctx, opts)
    if not reaction then return nil, "reaction_not_found" end

    local actorID = opts.actorID or extractActorID(traderRecord)
    local appliedOk, appliedInfo = true, nil
    if opts.applyEffects ~= false and actorID and targetKey and tostring(targetKey) ~= "" then
        appliedOk, appliedInfo = CoreDSL.ApplyReactionEffects(actorID, tostring(targetKey), reaction, opts)
    end

    return reaction, appliedOk, appliedInfo
end

function Adapter.StartSession(storyID, traderRecord, targetActor, context, hooks)
    local ConvoSession = CoreDSL.Session
        or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.ConvoSession)
        or require "PsychopatzCore/ConvoEngine/ConvoSession"
    if type(ConvoSession) ~= "table" or type(ConvoSession.Open) ~= "function" then
        return nil, "convo_session_unavailable"
    end
    local traderID = extractActorID(traderRecord) or "dt_trader"
    local traderName = type(traderRecord) == "table"
        and tostring(traderRecord.name or traderRecord.displayName or traderID)
        or traderID
    local traderFirst = string.match(traderName, "^(%S+)") or traderName
    local participants = {
        {
            id = traderID,
            name = traderFirst,
            actor = traderRecord,
            disposition = extractPersonality(traderRecord),
            context = Adapter.ProjectTraderContext(traderRecord, context),
        },
    }
    local targetID = nil
    if type(targetActor) == "table" then
        targetID = tostring(targetActor.id or targetActor.key or "player")
        local tName = tostring(targetActor.name or targetActor.displayName or targetID)
        participants[#participants + 1] = {
            id = targetID,
            name = string.match(tName, "^(%S+)") or tName,
            isPlayer = targetActor.isPlayer == true,
            actor = targetActor,
            disposition = type(targetActor.personality) == "table" and targetActor.personality or {},
            context = type(targetActor.context) == "table" and targetActor.context or {},
        }
    end
    return ConvoSession.Open({
        storyID = storyID,
        mode = (type(context) == "table" and context.mode) or "encounter",
        initiatorID = traderID,
        waitForActorID = (type(targetActor) == "table" and targetActor.isPlayer == true) and targetID or nil,
        topic = type(context) == "table" and context.topic or storyID,
        location = type(context) == "table" and context.location or nil,
        context = Adapter.ProjectTraderContext(traderRecord, context),
        tokens = type(context) == "table" and context.tokens or nil,
        participants = participants,
        hooks = hooks,
    })
end

return Adapter
