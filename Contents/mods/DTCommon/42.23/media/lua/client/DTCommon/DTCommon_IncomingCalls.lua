-- DynamicTrading plug-in for Core PsychopatzCore.RadioIncomingCall.
-- Registers trader-initiated incoming radio calls (rendezvous approaching and
-- rendezvous arrived) so the player's walkie-talkie / Base HAM rings with an
-- appropriate inline conversation and contextual quick replies.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Incoming = PC_Util.optionalRequire("PsychopatzCore/Radio/PC_RadioIncomingCall")
if type(Incoming) ~= "table" or type(Incoming.RegisterCallType) ~= "function" then
    return nil
end

DTCommon = DTCommon or {}
DTCommon.IncomingCalls = DTCommon.IncomingCalls or {}
local Mod = DTCommon.IncomingCalls

local function openIncomingTraderCall(call, player, ctx)
    local Conv = (DTCommon and DTCommon.TraderConversation)
        or PC_Util.optionalRequire("DTCommon/DTCommon_TraderConversation")
    if not Conv or type(Conv.Open) ~= "function" then return false end
    local traderID = tostring(call.targetID or (call.meta and call.meta.traderID) or "")
    local actorID = tostring(call.actorID or traderID)
    if traderID == "" or actorID == "" then return false end
    local opened = Conv.Open(traderID, actorID, {
        mode = "radio",
        role = "merchant",
        allowRadioPickup = false,
        radioGuardPickup = false,
        _allowRadioRecordFallback = true,
        channelFreqKhz = tonumber(call.freqKhz),
        displayName = call.callerLabel,
        player = player,
        incomingCall = call,
    })
    return opened ~= nil
end

local function resolveIncomingTraderLabel(call)
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    local traderID = tostring(call.targetID or (call.meta and call.meta.traderID) or "")
    local actorID = tostring(call.actorID or traderID)
    if pres and type(pres.ResolvePublicName) == "function" and traderID ~= "" then
        local svc = DTCommon and DTCommon.TraderService or nil
        local rec = svc and type(svc.GetRecord) == "function" and svc.GetRecord(traderID) or nil
        local ok, lbl = pcall(pres.ResolvePublicName, traderID, actorID, rec, {
            fallback = "Unknown Trader",
            includeRole = true,
        })
        if ok and type(lbl) == "string" and lbl ~= "" then return lbl end
    end
    return tostring(call.callerLabel or "Unknown Trader")
end

local function resolveIncomingTraderFreq(call)
    local traderID = tostring(call.targetID or (call.meta and call.meta.traderID) or "")
    local radio = DTCommon and DTCommon.RadioOS or nil
    if radio and type(radio.GetFrequencyKhz) == "function" and traderID ~= "" then
        return radio.GetFrequencyKhz(traderID)
    end
    return nil
end

if not Mod._registered then
    Mod._registered = true

    Incoming.RegisterCallType("dt.rendezvous_approaching", {
        priority = 70,
        ringDurationSec = 25,
        ringIntervalMs = 2600,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveIncomingTraderLabel,
        resolveFrequencyKhz = resolveIncomingTraderFreq,
        buildConversation = function(call, player, ctx)
            return openIncomingTraderCall(call, player, ctx)
        end,
    })

    Incoming.RegisterCallType("dt.rendezvous_arrived", {
        priority = 75,
        ringDurationSec = 28,
        ringIntervalMs = 2400,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveIncomingTraderLabel,
        resolveFrequencyKhz = resolveIncomingTraderFreq,
        buildConversation = function(call, player, ctx)
            return openIncomingTraderCall(call, player, ctx)
        end,
    })

    Incoming.RegisterCallType("dt.rendezvous_departing_soon", {
        priority = 78,
        ringDurationSec = 28,
        ringIntervalMs = 2200,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveIncomingTraderLabel,
        resolveFrequencyKhz = resolveIncomingTraderFreq,
        buildConversation = function(call, player, ctx)
            return openIncomingTraderCall(call, player, ctx)
        end,
    })

    Incoming.RegisterCallType("dt.sourcing_found", {
        priority = 72,
        ringDurationSec = 28,
        ringIntervalMs = 2400,
        requireRFLink = true,
        soundName = "WalkieTalkieClick",
        resolveCallerLabel = resolveIncomingTraderLabel,
        resolveFrequencyKhz = resolveIncomingTraderFreq,
        buildConversation = function(call, player, ctx)
            return openIncomingTraderCall(call, player, ctx)
        end,
    })
end

return Mod
