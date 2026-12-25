-- DynamicTrading adapter for PsychopatzCore.VoiceGateway (PBrainZ TTS).
-- Resolves DTAbstract & DTLive actor voice profiles via PsychopatzCore.Voice.Profile
-- so portrait, live body, and TTS share one deterministic voice identity.
-- Kahlua2-safe Lua 5.1.

require "PsychopatzCore/Voice/PsychopatzVoiceGateway"
require "PsychopatzCore/Voice/PsychopatzVoiceProfile"

DTCommon = DTCommon or {}
DTCommon.VoiceGateway = DTCommon.VoiceGateway or {}

local Adapter = DTCommon.VoiceGateway
local Gateway = PsychopatzCore and PsychopatzCore.VoiceGateway
local Profile = PsychopatzCore and PsychopatzCore.Voice and PsychopatzCore.Voice.Profile
local registered = false

local function trim(value)
    local s = tostring(value or "")
    s = string.gsub(s, "^%s+", "")
    s = string.gsub(s, "%s+$", "")
    return s
end

local function isTraderNamespace(message)
    local ns = trim(message and message.namespace)
    local traderNS = DTCommon and DTCommon.TRADER_NAMESPACE or "DT.trader"
    return ns == traderNS or string.sub(ns, 1, 3) == "DT."
end

local function activeViewContext(message)
    local conversation = PsychopatzCore and PsychopatzCore.Conversation or nil
    local view = conversation and conversation.instance or nil
    local session = view and view.session or nil
    if not view or not session then return nil, nil end
    local msgConvID = trim(message and message.conversationID)
    if msgConvID ~= "" and trim(session.conversationID) ~= msgConvID then
        return nil, nil
    end
    local spec = view.spec or {}
    return spec.context, spec.portrait
end

local function accepts(message)
    if type(message) ~= "table" then return false end
    if not isTraderNamespace(message) then return false end
    local speakerKind = string.lower(tostring(message.speakerKind or message.speaker or "npc"))
    if speakerKind ~= "npc" then return false end
    if trim(message.text) == "" then return false end
    local state = type(message.presentationState) == "table" and message.presentationState or {}
    if state.tts == false then return false end
    return message.ttsManaged ~= true
end

local function enrich(message)
    if not Profile or type(Profile.GetForActor) ~= "function" then return {} end
    local actorID = trim(message.npcUUID or message.speakerID)
    if actorID == "" then return {} end
    local ctx, portrait = activeViewContext(message)
    local actorSpec = {
        actorID = actorID,
        isFemale = (ctx and ctx.isFemale ~= nil and ctx.isFemale == true)
            or (portrait and portrait.isFemale == true)
            or false,
        identitySeed = (ctx and ctx.identitySeed) or (portrait and portrait.identitySeed),
        voiceRegister = (ctx and ctx.voiceRegister) or "mercantile",
        voiceProfile = (ctx and ctx.voiceProfile) or (portrait and portrait.voiceProfile),
    }
    local profile = Profile.GetForActor(actorSpec, nil)
    local binding = Profile.ToTTSBinding(profile, actorID)
    if not binding then return {} end

    local mode = string.lower(tostring(
        (ctx and (ctx.conversationMode or ctx.mode))
        or (type(message.performance) == "table" and message.performance.channelMedium)
        or "radio"
    ))
    local isRadio = (mode == "radio" or mode == "walkie")
    local speech = {
        mode = "RESPONSE",
        allow_overlap = false,
        can_interrupt = false,
        cancel_group = trim(message.conversationID) ~= "" and trim(message.conversationID) or actorID,
    }
    if isRadio then
        speech.effect_profile = "radio"
        speech.environment = "normal"
        speech.intensity = 0.8
    end
    return {
        voice_binding = binding,
        speech = speech,
    }
end

function Adapter.Register()
    if registered then return true end
    if not Gateway or type(Gateway.RegisterSource) ~= "function" then
        return false, "core_voice_gateway_unavailable"
    end
    if type(Gateway.IsBridgeReady) == "function" and not Gateway.IsBridgeReady() then
        return false, "bridge_disabled"
    end
    local ok, reason = Gateway.RegisterSource("DynamicTrading", {
        filter = accepts,
        enrich = enrich,
        bufferUntilReady = true,
        pendingTTL = 15000,
    })
    registered = ok == true
    return ok, reason
end

function Adapter.Unregister()
    local ok = Gateway and Gateway.UnregisterSource
        and Gateway.UnregisterSource("DynamicTrading") or false
    registered = false
    return ok
end

Adapter.Register()

return Adapter
