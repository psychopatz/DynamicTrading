-- DynamicTrading compositional realization, EpistemicReference hydration, PAD/voice
-- conditioning, and in-character `social.action.out_of_scope` deflection slice (E8B).
-- Retires the flat "Tell me what you need from the road." fallback cleanly in both
-- DT_STANDALONE (PH == nil) and DT_EXPANDED modes. Kahlua2-safe Lua 5.1; <= 205 LOC.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local EpistemicRef = require "PsychopatzCore/ConvoEngine/EpistemicReference"
local MicroPlanner = require "PsychopatzCore/ConvoEngine/MicroPlanner"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local Channel = require "PsychopatzCore/Conversation/PC_ConversationChannel"
local ActorPersonality = require "PsychopatzCore/Actors/PC_ActorPersonality"
local Feeling = require "PsychopatzCore/Actors/PC_Feeling"
local SocialRouter = require "PsychopatzCore/ConvoEngine/SocialDefaultRouter"
local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"
local MissedCollector = require "PsychopatzCore/ConvoEngine/NLU/MissedUtteranceCollector"

PC_Util.optionalRequire("PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
PC_Util.optionalRequire("PsychopatzCore/Dialogue/Social/social_action_out_of_scope")
PC_Util.optionalRequire("DTCommon/Dialogue/Social/trader_out_of_scope")

local Realization = {}

local PHYSICAL_COMPANION_ACTIONS = {
    FOLLOW = true, STAY = true, WAIT_AT = true, MOVE_TO = true, MOVE = true,
    GO = true, GO_HOME = true, RETURN_HOME = true, GUARD = true, CAMP = true,
    FETCH = true, PICKUP = true, SCAVENGE = true, STORE = true, DROP = true,
    INTERACT = true, POSTURE = true, SIT = true, STAND = true, EQUIP = true,
    BOARD_VEHICLE = true, EXIT_VEHICLE = true, VEHICLE = true,
    USE_ITEM = true, EAT = true, DRINK = true, HEAL = true, EMOTE = true,
    HOLD_FIRE = true, ATTACK = true, RETREAT = true,
}

local PHYSICAL_ORDER_PATTERNS = {
    "^follow me", "^come with me", "^stay here", "^stay put", "^wait here",
    "^wait by ", "^guard ", "^watch the door", "^check upstairs", "^clear upstairs",
    "^clear the ", "^board up", "^barricade", "^loot ", "^pick up ", "^grab ",
    "^sit down", "^crouch", "^sneak", "^go near ", "^go to the ", "^head home",
    "^refuel the ", "^put it in ",
}

local function normLower(s)
    return (string.gsub(string.gsub(string.lower(tostring(s or "")), "^%s+", ""), "%s+$", ""))
end

local function normalizeMode(mode)
    local m = normLower(mode)
    if m == "radio" or m == "remote" then return "radio" end
    return "in_person"
end

function Realization.IsOutOfScopePhysicalOrder(ir, rawText, context)
    local caps = type(context) == "table" and type(context.capabilities) == "table" and context.capabilities or {}
    local mode = normalizeMode(type(context) == "table" and (context.conversationMode or context.channel or context.channelMedium) or "radio")
    if mode ~= "radio" and caps["hoomans.companion_orders"] == true then return false end

    if type(ir) == "table" then
        local act = string.upper(tostring(ir.action or ""))
        if PHYSICAL_COMPANION_ACTIONS[act] then return true end
        local intent = string.upper(tostring(ir.intent or ""))
        if (intent == "COMMAND" or intent == "ORDER" or intent == "DIRECTIVE") and act ~= "" and act ~= "TRADE" and act ~= "HAGGLE" then
            return true
        end
    end
    local low = normLower(rawText)
    if low ~= "" then
        for i = 1, #PHYSICAL_ORDER_PATTERNS do
            if string.find(low, PHYSICAL_ORDER_PATTERNS[i]) ~= nil then return true end
        end
    end
    return false
end

function Realization.HydrateTraderContext(traderID, context, mode, role, approval)
    local ctx = {}
    if type(context) == "table" then
        for k, v in pairs(context) do ctx[k] = v end
    end
    local chMode = normalizeMode(mode or ctx.conversationMode or ctx.channel or ctx.channelMedium or "radio")
    local roleNorm = (role == "guard" or role == "caravan_guard") and "guard" or "trader"
    ctx.traderID = ctx.traderID or traderID
    ctx.actorID = ctx.actorID or ctx.npcID or traderID or "trader"
    ctx.npcID = ctx.npcID or ctx.actorID
    ctx.role = roleNorm
    ctx.roleID = roleNorm
    ctx.traderRole = roleNorm
    ctx.isTrader = (roleNorm == "trader")
    ctx.channel = chMode
    ctx.channelMedium = chMode
    ctx.conversationMode = chMode

    local actorStub = type(ctx.actor) == "table" and ctx.actor or {
        id = ctx.actorID, actorID = ctx.actorID, name = ctx.npcName,
        role = roleNorm, personality = ctx.personality, traits = ctx.traits,
    }
    if ActorPersonality and type(ActorPersonality.Resolve) == "function" then
        local prof = ActorPersonality.Resolve(actorStub, ctx)
        if type(prof) == "table" then
            ctx.voiceRegister = ctx.voiceRegister or prof.voiceRegister
            ctx.profanityStyle = ctx.profanityStyle or prof.profanityStyle
            ctx.warmth = ctx.warmth or prof.warmth
            ctx.verbosity = ctx.verbosity or prof.verbosity
            ctx.socialStyle = ctx.socialStyle or prof.socialStyle
        end
    end
    ctx.voiceRegister = ctx.voiceRegister or (roleNorm == "guard" and "tactical" or "mercantile")
    ctx.profanityStyle = ctx.profanityStyle or "mild"
    ctx.warmth = ctx.warmth or "steady"
    ctx.verbosity = ctx.verbosity or "normal"

    if (not ctx.feeling or not ctx.feelingFamily or not ctx.pad) and Feeling and type(Feeling.Resolve) == "function" then
        local felt = Feeling.Resolve(actorStub, {
            actorID = ctx.actorID, role = roleNorm, isTrader = (roleNorm == "trader"),
            approval = approval or (type(ctx.relationship) == "table" and ctx.relationship.approval) or 0,
            relationship = ctx.relationship, gist = ctx.gist, worldAgeHours = ctx.worldAgeHours,
        })
        if type(felt) == "table" then
            ctx.feeling = ctx.feeling or felt.feeling
            ctx.feelingIntensity = ctx.feelingIntensity or felt.feelingIntensity
            ctx.feelingFamily = ctx.feelingFamily or felt.feelingFamily
            ctx.pad = ctx.pad or felt.pad
            ctx.padV = ctx.padV or (type(felt.pad) == "table" and felt.pad.v) or 0
            ctx.stance = ctx.stance or felt.stance
        end
    end
    ctx.feeling = ctx.feeling or "calm"
    ctx.feelingFamily = ctx.feelingFamily or "baseline"
    ctx.stance = ctx.stance or ((tonumber(approval) or 0) <= -15 and "negative" or ((tonumber(approval) or 0) >= 25 and "positive" or "neutral"))

    local tokens = type(ctx.tokens) == "table" and ctx.tokens or {}
    if EpistemicRef and type(EpistemicRef.HydrateTurnTokens) == "function" then
        EpistemicRef.HydrateTurnTokens(ctx, tokens)
    end
    ctx.tokens = tokens
    return ctx, tokens
end

function Realization.ResolveOutOfScope(traderID, ir, rawText, hydratedCtx, tokens, sigInfo)
    if not Realization.IsOutOfScopePhysicalOrder(ir, rawText, hydratedCtx) then return nil end
    local salt = tostring(hydratedCtx.actorID or traderID or "trader") .. ":oos:" .. tostring(rawText or (ir and ir.action) or "")
    local line, vid = nil, nil
    if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("social.action.out_of_scope") then
        line, vid = Dialogue.Select("social.action.out_of_scope", hydratedCtx, tokens, salt)
    end
    if type(line) ~= "string" or line == "" then
        local assembled = MicroPlanner.AssembleReply({
            body = (hydratedCtx.channel == "radio")
                and "I'm miles out on this radio, {listener.vocative} - I trade supplies, not run field chores."
                or "I'm a trader, not your hired muscle, {listener.vocative} - handle that end yourself.",
            openerKey = "opener.trade", closerKey = "closer.trade",
            tag = "dt_oos_fallback",
        }, hydratedCtx, tokens, { salt = salt })
        line = assembled and assembled.text or "I'm a trader, not part of your field crew."
        vid = "dt_oos_compositional"
    end
    local ch = Channel.Resolve({ mode = hydratedCtx.channel, signalInfo = sigInfo })
    line = Channel.WrapDelivery(line, ch, tostring(hydratedCtx.actorID or traderID or "trader"))
    return {
        text = line, branch = "ACTION_OUT_OF_SCOPE",
        poolID = "social.action.out_of_scope", variantID = vid,
        feeling = hydratedCtx.feeling, feelingIntensity = hydratedCtx.feelingIntensity,
        feelingFamily = hydratedCtx.feelingFamily,
    }
end

function Realization.ResolveCompositionalFallback(traderID, ir, rawText, hydratedCtx, tokens, sigInfo)
    local salt = tostring(hydratedCtx.actorID or traderID or "trader") .. ":fb:" .. tostring(rawText or "")
    if SocialRouter and type(SocialRouter.Resolve) == "function" and type(ir) == "table" then
        local routed = SocialRouter.Resolve(ir, hydratedCtx, { tokens = tokens, salt = salt })
        if routed and type(routed.text) == "string" and routed.text ~= "" then
            local ch = Channel.Resolve({ mode = hydratedCtx.channel, signalInfo = sigInfo })
            return {
                text = Channel.WrapDelivery(routed.text, ch, tostring(hydratedCtx.actorID or traderID or "trader")),
                branch = routed.branch or "TRADER_SOCIAL",
                poolID = routed.poolID, variantID = routed.variantID,
                feeling = hydratedCtx.feeling, feelingFamily = hydratedCtx.feelingFamily,
            }
        end
    end

    if TurnPipeline and type(TurnPipeline.ResolveAffectiveOrAffordanceFallback) == "function" and rawText ~= "" then
        local fb = TurnPipeline.ResolveAffectiveOrAffordanceFallback(rawText, ir, "ASK_CLARIFICATION", hydratedCtx)
        if fb and type(fb.reply) == "string" and fb.reply ~= "" then
            local ch = Channel.Resolve({ mode = hydratedCtx.channel, signalInfo = sigInfo })
            return {
                text = Channel.WrapDelivery(fb.reply, ch, tostring(hydratedCtx.actorID or traderID or "trader")),
                branch = fb.branch or "TRADER_AFFECT_ADVICE",
                poolID = fb.poolID, variantID = fb.variantID,
                feeling = hydratedCtx.feeling, feelingFamily = hydratedCtx.feelingFamily,
            }
        end
    end

    if MissedCollector and MissedCollector.Enabled == true and rawText ~= "" then
        MissedCollector.Record(rawText, {
            role = hydratedCtx.role or "trader",
            channel = hydratedCtx.channel or "radio",
            branch = "TRADER_UNHANDLED",
        })
    end
    local body = (hydratedCtx.channel == "radio")
        and "{lex.clarify.prompt}, {listener.vocative} - static or not, let me know what {lex.supply.gear} you're looking to buy or swap."
        or "{lex.clarify.prompt}, {listener.vocative} - tell me what {lex.supply.gear} you want on the ledger."
    local assembled = MicroPlanner.AssembleReply({
        body = body, openerKey = "opener.trade", closerKey = "closer.trade",
        tag = "dt_trader_clarify",
    }, hydratedCtx, tokens, { salt = salt })
    local reply = (assembled and assembled.text) or SurfaceLexicon.Expand(body, hydratedCtx, tokens, { salt = salt })
    local ch = Channel.Resolve({ mode = hydratedCtx.channel, signalInfo = sigInfo })
    return {
        text = Channel.WrapDelivery(reply, ch, tostring(hydratedCtx.actorID or traderID or "trader")),
        branch = "TRADER_UNHANDLED",
        feeling = hydratedCtx.feeling, feelingIntensity = hydratedCtx.feelingIntensity,
        feelingFamily = hydratedCtx.feelingFamily,
    }
end

return Realization
