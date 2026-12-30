-- Client-side Trader Advertisement receiver:
--   1. Registers PsychopatzCore.RadioEphemeralSignals interactive handler ("dt.trader_ad")
--      so tuning & breaking into a trader's radio ad opens their live inline conversation
--      with the advertised item pre-loaded in WorkingMemory!
--   2. Renders server-dispatched physical hawker barks ("TraderAdvertBark") onto live
--      trader bodies in SP & Dedicated MP (graceful no-op in DT_STANDALONE when PNC == nil).
-- Kahlua2-safe Lua 5.1; <= 135 LOC.

DTCommon = DTCommon or {}
DTCommon.TraderAdvertiserClient = DTCommon.TraderAdvertiserClient or {}

local ClientAd = DTCommon.TraderAdvertiserClient
local Advertiser = require "DTCommon/DTCommon_TraderAdvertiser"

local function resolveLiveBody(npcID, actorID)
    local id = tostring(npcID or actorID or "")
    if id == "" then return nil end
    if PNC and PNC.ClientPresenceSync and type(PNC.ClientPresenceSync.ResolveBodyForNPC) == "function" then
        local ok, b = pcall(PNC.ClientPresenceSync.ResolveBodyForNPC, id)
        if ok and b then return b end
    end
    if PNC and PNC.Registry and type(PNC.Registry.GetLiveZombie) == "function" then
        local ok, b = pcall(PNC.Registry.GetLiveZombie, id)
        if ok and b then return b end
    end
    return nil
end

function ClientAd.HandleTraderAdvertBark(args)
    args = type(args) == "table" and args or {}
    local text = tostring(args.text or "")
    local traderID = tostring(args.traderID or "")
    if text == "" then return false end
    if traderID ~= "" and args.headline then
        Advertiser.LatestAds[traderID] = Advertiser.LatestAds[traderID] or {}
        Advertiser.LatestAds[traderID].headline = tostring(args.headline)
        Advertiser.LatestAds[traderID].barkLine = text
        if type(args.featuredItem) == "table" then
            Advertiser.LatestAds[traderID].featuredItem = args.featuredItem
        end
    end
    local body = resolveLiveBody(args.npcID, args.actorID)
    if not body then return false, "standalone_or_unloaded" end
    if type(body.Say) == "function" then
        pcall(body.Say, body, text)
        return true
    elseif type(body.addLineChatElement) == "function" then
        pcall(body.addLineChatElement, body, text)
        return true
    end
    return false, "speech_api_unavailable"
end

function ClientAd.OpenAdBroadcastConversation(entry, context, _radioWindow, sigMeta)
    if type(entry) ~= "table" then return nil end
    local payload = type(entry.payload) == "table" and entry.payload or nil
    if not payload or tostring(payload.kind or entry.kind or "") ~= "dt.trader_ad" then
        return nil
    end
    local traderID = tostring(payload.traderID or "")
    local actorID = tostring(payload.actorID or entry.speakerNPCID or traderID)
    if traderID == "" or actorID == "" then return nil end

    local Conv = DTCommon and DTCommon.TraderConversation
        or (pcall(require, "DTCommon/DTCommon_TraderConversation") and DTCommon.TraderConversation)
    if not Conv or type(Conv.Open) ~= "function" then return nil end
    local opened = Conv.Open(traderID, actorID, {
        mode = "radio",
        role = "merchant",
        allowRadioPickup = false,
        radioGuardPickup = false,
        _allowRadioRecordFallback = true,
        channelFreqKhz = tonumber(entry.freqKhz),
        signalInfo = sigMeta,
        player = type(context) == "table" and context.player or nil,
        adBroadcast = payload,
    })
    return opened
end

function ClientAd.Register()
    local okE, Ephemeral = pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals")
    if okE and type(Ephemeral) == "table" and type(Ephemeral.RegisterInteractiveHandler) == "function" then
        Ephemeral.RegisterInteractiveHandler("dt.trader_ad", function(entry, context, radioWindow, sigMeta)
            if type(entry) ~= "table" or tostring(entry.kind or "") ~= "dt.trader_ad" then
                return nil
            end
            local opened = ClientAd.OpenAdBroadcastConversation(entry, context, radioWindow, sigMeta)
            if opened then
                return { handledExternally = true, host = opened }
            end
            return nil
        end)
        ClientAd._registered = true
        return true
    end
    return false
end

if not ClientAd._registered then
    ClientAd.Register()
end

return ClientAd
