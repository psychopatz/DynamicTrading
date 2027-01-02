-- DynamicTrading trader conversation affect, cadence, token hydration, and channel helpers.
-- Cohesive internal slice attached directly onto DTCommon.TraderConvoContext.
-- Kahlua2-safe Lua 5.1 (DT_STANDALONE + DT_EXPANDED parity).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Channel = require "PsychopatzCore/Conversation/PC_ConversationChannel"

return function(Context)
    function Context.HydrateTurnTokens(ctx, tokens)
        ctx = type(ctx) == "table" and ctx or {}
        tokens = type(tokens) == "table" and tokens or (type(ctx.tokens) == "table" and ctx.tokens or {})
        local ActorPers = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
        if not ActorPers then
            local modP = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorPersonality")
            if type(modP) == "table" then ActorPers = modP end
        end
        if ActorPers and type(ActorPers.ApplyToDialogueContext) == "function" then
            ActorPers.ApplyToDialogueContext(ctx, ctx.speakerActor or ctx.actor or {
                actorID = ctx.actorID or ctx.npcID,
                role = ctx.traderRole or ctx.role or "trader",
                personality = ctx.personality,
                traits = ctx.traits,
            })
        end
        local EpiRef = PsychopatzCore and PsychopatzCore.ConvoEngine
            and PsychopatzCore.ConvoEngine.EpistemicReference or nil
        if not EpiRef then
            local modE = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/EpistemicReference")
            if type(modE) == "table" then EpiRef = modE end
        end
        if EpiRef and type(EpiRef.HydrateTurnTokens) == "function" then
            return EpiRef.HydrateTurnTokens(ctx, tokens)
        end
        ctx.tokens = tokens
        return tokens
    end

    function Context.ResolveTraderFeeling(projection, record, relationship, options)
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        if not Feeling then
            local modF = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_Feeling")
            if type(modF) == "table" then Feeling = modF end
        end
        local rel = type(relationship) == "table" and relationship or {}
        local actorID = (options and options.actorID)
            or (projection and projection.actorID)
            or (record and record.ca and record.ca.actorID)
            or "trader"
        local actorRef = type(projection) == "table" and projection or { actorID = actorID }
        local resolved = nil
        local fCtx = {
            actorID = actorID,
            relationship = rel,
            approval = tonumber(rel.approval) or 0,
            respect = tonumber(rel.respect) or 0,
            familiarity = tonumber(rel.familiarity) or 0,
            relationshipState = rel.state,
            traits = (projection and projection.traits) or (record and record.traits),
            mood = options and options.mood,
            speakerActor = actorRef,
            listenerActor = options and options.listener or nil,
            role = (options and options.role) or (projection and projection.role) or "trader",
            turnCount = options and options.turnCount or 0,
        }
        if Feeling and type(Feeling.Resolve) == "function" then
            local ok, res = pcall(Feeling.Resolve, actorRef, fCtx)
            if ok and type(res) == "table" then resolved = res end
        end
        local feeling = (resolved and (resolved.feeling or resolved.current or resolved.primary)) or "calm"
        local intensity = (resolved and (resolved.feelingIntensity or resolved.intensity)) or "mild"
        local family = (resolved and (resolved.feelingFamily or resolved.family))
            or (Feeling and type(Feeling.FamilyOf) == "function" and Feeling.FamilyOf(feeling))
            or "baseline"
        fCtx.feeling, fCtx.feelingIntensity, fCtx.feelingFamily = feeling, intensity, family
        if resolved and type(resolved.pad) == "table" then fCtx.padV = resolved.pad.v end
        local hydratedTokens = Context.HydrateTurnTokens(fCtx, options and options.tokens or nil)
        return {
            feeling = feeling,
            feelingIntensity = intensity,
            feelingFamily = family,
            pad = resolved and resolved.pad or nil,
            legacyMood = resolved and resolved.legacyMood or "calm",
            voiceRegister = fCtx.voiceRegister,
            profanityStyle = fCtx.profanityStyle,
            warmth = fCtx.warmth,
            verbosity = fCtx.verbosity,
            tokens = hydratedTokens,
        }
    end

    function Context.ApplyTraderFeeling(viewOrHost, feelingSpec)
        if type(feelingSpec) ~= "table" then return false end
        local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
        local feeling = feelingSpec.feeling or feelingSpec.current or feelingSpec.primary
        local intensity = feelingSpec.feelingIntensity or feelingSpec.intensity
        local family = feelingSpec.feelingFamily or feelingSpec.family
        if not family and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
            family = Feeling.FamilyOf(feeling)
        end
        local target = viewOrHost
        if not target then
            local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
            target = (conv and conv.instance)
                or (conv and type(conv.GetActiveHost) == "function" and conv.GetActiveHost())
                or nil
        end
        if type(target) ~= "table" then return false end
        local ctx = (target.spec and target.spec.context)
            or (target.session and target.session.context)
            or nil
        if type(ctx) == "table" then
            if feeling then ctx.feeling = feeling end
            if intensity then ctx.feelingIntensity = intensity end
            if family then ctx.feelingFamily = family end
            if feelingSpec.profanityStyle then ctx.profanityStyle = feelingSpec.profanityStyle end
            if feelingSpec.warmth then ctx.warmth = feelingSpec.warmth end
            if feelingSpec.verbosity then ctx.verbosity = feelingSpec.verbosity end
            Context.HydrateTurnTokens(ctx, ctx.tokens)
        end
        local perfPipe = PsychopatzCore and PsychopatzCore.Performance
            and PsychopatzCore.Performance.Pipeline or nil
        if not (perfPipe and type(perfPipe.SyncRestingMood) == "function") then
            PC_Util.optionalRequire("PsychopatzCore/Performance/PC_PerformancePipeline_MoodSync")
            perfPipe = PsychopatzCore and PsychopatzCore.Performance
                and PsychopatzCore.Performance.Pipeline or nil
        end
        if perfPipe and type(perfPipe.SyncRestingMood) == "function" then
            perfPipe.SyncRestingMood(target, feelingSpec.actorID or (type(ctx) == "table" and ctx.actorID), {
                feeling = feeling,
                feelingFamily = family,
            })
        else
            local view = target.view or target
            local overridePart = (view.host and view.host.activePortraitPart)
                or view.activePortraitPart or target.activePortraitPart or nil
            local activePart = (overridePart and overridePart.portrait) and overridePart
                or (view.portraitPart and view.portraitPart.portrait) and view.portraitPart or nil
            if family and activePart and activePart.portrait
                and type(activePart.portrait.setRestingMood) == "function"
            then
                pcall(activePart.portrait.setRestingMood, activePart.portrait, family)
            end
        end
        return true
    end

    function Context.ResolveChannel(options, signalInfo, freqKhz)
        local mode = tostring(options and options.mode or "radio")
        return Channel.Resolve({
            mode = mode,
            surface = options and options.surface or (mode == "radio" and "inline_radio" or nil),
            channelFreqKhz = freqKhz,
            signalInfo = signalInfo,
            nearbyLive = options and options.nearbyLive == true or false,
            nearbyDistance = options and options.nearbyDistance or nil,
        })
    end
end
