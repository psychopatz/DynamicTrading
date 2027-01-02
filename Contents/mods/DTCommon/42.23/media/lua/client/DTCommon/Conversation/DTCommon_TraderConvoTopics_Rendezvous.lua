-- Owner: DTCommon.TraderConvoTopics
-- Responsibility: Trader whereabouts callouts, timed map tracking, radio frequency exchange, and rendezvous quote/summon/cancel replies.
-- Public API: Attach(Topics, Context) attaches ResolveTraderCoords, ExchangeRadioFrequency, WhereaboutsResponse, DispatchRendezvousQuote, RequestRendezvousQuote, DispatchRouteToPlayer, RequestRouteToPlayer, CancelRendezvous.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Module = {}

local function resolvePlayerCoords()
    local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
    if not player then return nil, nil end
    local px = type(player.getX) == "function" and tonumber(player:getX()) or nil
    local py = type(player.getY) == "function" and tonumber(player:getY()) or nil
    return px, py
end

local function coreLocationCallout()
    local lc = PsychopatzCore and PsychopatzCore.LocationCallout or nil
    if lc then return lc end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Spatial/PC_LocationCallout")
    return (type(loaded) == "table") and loaded or nil
end

local function coreWorldClient()
    local swc = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if swc then return swc end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient")
    return (type(loaded) == "table") and loaded or nil
end

local function currentWorldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, h = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    return 0
end

local function pinTimedTraderTrack(traderID, record, tx, ty, ctx)
    local tracking = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if not tracking or type(tracking.Pin) ~= "function" or not tx or not ty then return false end
    local ca = type(record) == "table" and record.ca or nil
    local actorID = tostring((ca and ca.actorID) or (type(ctx) == "table" and ctx.actorID) or traderID or "")
    if actorID == "" then return false end
    local existing = type(tracking.GetPin) == "function" and tracking.GetPin(actorID) or nil
    local pinnedBy = (existing and existing.pinnedBy == "auto_rendezvous") and "auto_rendezvous" or "radio_locate"
    local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    local activeDev = (rds and type(rds.FindActivePlayerDevice) == "function" and player)
        and rds.FindActivePlayerDevice(player) or nil
    local isHam = activeDev and rds and type(rds.IsStationaryHam) == "function" and rds.IsStationaryHam(activeDev) == true
    local dur = type(tracking.GetRadioTrackingDurationHours) == "function"
        and tracking.GetRadioTrackingDurationHours(isHam) or 2.0
    local exp = nil
    if pinnedBy ~= "auto_rendezvous" and dur ~= nil and dur > 0 then
        exp = currentWorldAgeHours() + dur
    end
    local freqKhz = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
        and DTCommon.RadioOS.GetFrequencyKhz(traderID) or nil
    tracking.Pin({
        id = actorID,
        kind = "actor",
        actorID = actorID,
        category = "trader",
        pinnedBy = pinnedBy,
        x = tx, y = ty, z = 0,
        frequencyKhz = freqKhz,
        expiresAtHours = exp,
    })
    return true
end

function Module.Attach(Topics, Context)
    function Topics.ResolveTraderCoords(traderID, record)
        local rec = record or Context.RecordFor(traderID)
        local ca = type(rec) == "table" and rec.ca or nil
        local actorID = ca and tostring(ca.actorID or "") or ""
        if actorID ~= "" and type(Context.ResolveActorReference) == "function" then
            local proj = Context.ResolveActorReference(actorID)
            local pos = type(proj) == "table" and proj.position or nil
            if type(pos) == "table" and tonumber(pos.x) and tonumber(pos.y) then
                return tonumber(pos.x), tonumber(pos.y)
            end
        end
        local pos = ca and type(ca.position) == "table" and ca.position or nil
        if pos and tonumber(pos.x) and tonumber(pos.y) then
            return tonumber(pos.x), tonumber(pos.y)
        end
        if type(rec) == "table" and tonumber(rec.x) and tonumber(rec.y) then
            return tonumber(rec.x), tonumber(rec.y)
        end
        return nil, nil
    end

    function Topics.ExchangeRadioFrequency(traderID, record, ctx)
        local rec = record or Context.RecordFor(traderID)
        local ca = type(rec) == "table" and rec.ca or nil
        local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
            or (type(getPlayer) == "function" and getPlayer()) or nil
        local rel = (type(ctx) == "table" and type(ctx.relationship) == "table") and ctx.relationship or {}
        local know = (type(ctx) == "table" and type(ctx.knowledge) == "table") and ctx.knowledge or {}
        local commercial = type(rel.commercial) == "table" and rel.commercial or {}
        local extraBonus = 0
        local traits = rec and (rec.traits or (ca and ca.traits)) or nil
        if type(traits) == "table" then
            if traits["dt_suspicious"] == true then extraBonus = extraBonus - 6 end
            if traits["dt_generous"] == true then extraBonus = extraBonus + 5 end
        end

        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        if rv and type(rv.EvaluateContactExchange) == "function" then
            local eval = rv.EvaluateContactExchange({
                relationship = rel,
                completedTrades = tonumber(commercial.totalTrades) or 0,
                nameKnown = know.nameKnown == true,
                extraBonus = extraBonus,
            })
            if not (eval and eval.accepted == true) then
                if eval and (eval.reason == "hostile" or eval.reason == "negative_approval") then
                    return "Not a chance. I'm not giving you my channel."
                end
                return "Barely know you yet - let's do some honest business first before I hand out my frequency."
            end
        end

        local freqKhz = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
            and DTCommon.RadioOS.GetFrequencyKhz(traderID) or nil
        local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
        local Signals = radioOS and radioOS.Signals or nil
        local sigID = "dt:trader:" .. tostring(traderID or "")
        if Signals then
            if type(Signals.MarkContactEarned) == "function" then Signals.MarkContactEarned(player, sigID) end
            if type(Signals.MarkIdentified) == "function" then Signals.MarkIdentified(player, sigID) end
        end

        local freqText = (tonumber(freqKhz) and tonumber(freqKhz) > 0)
            and string.format("%.1f MHz", tonumber(freqKhz) / 1000) or "my usual band"
        local rds = PsychopatzCore and PsychopatzCore.RadioDeviceState or nil
        local dev = player and rds and (
            (type(rds.FindActivePlayerDevice) == "function" and rds.FindActivePlayerDevice(player))
            or (type(rds.FindPlayerDevice) == "function" and rds.FindPlayerDevice(player))
        ) or nil
        if dev and Signals and type(Signals.SaveMemorySlot) == "function" and tonumber(freqKhz) and tonumber(freqKhz) > 0 then
            local label = (know.nameKnown == true and know.knownName) or (rec and rec.n) or "Trader"
            local devCtx = {
                device = dev,
                player = player,
                fullType = (type(dev.getFullType) == "function" and dev:getFullType()) or "",
            }
            local okSave, saveStatus, used, cap = Signals.SaveMemorySlot(devCtx, freqKhz, {
                label = tostring(label),
                signalID = sigID,
                providerID = "dynamictrading:traders",
            })
            if okSave then
                return string.format("Sure - tune to %s whenever you need supplies. Saved it to your radio (%d/%d).",
                    freqText, used or 1, cap or 8)
            elseif saveStatus == "memory_full" then
                return string.format("I'm on %s - looks like your radio memory is full (%d/%d). Clear an old slot or sync to a HAM radio to save it.",
                    freqText, used or 0, cap or 0)
            end
        end
        return string.format("Sure - I monitor %s on the road. Punch it into your radio when you get the chance.", freqText)
    end

    function Topics.WhereaboutsResponse(traderID, record, ctx)
        local Callout = coreLocationCallout()
        local rec = record or Context.RecordFor(traderID)
        local tx, ty = Topics.ResolveTraderCoords(traderID, rec)
        local px, py = resolvePlayerCoords()
        if tx and ty then
            pinTimedTraderTrack(traderID, rec, tx, ty, ctx)
        end
        if Callout and type(Callout.Describe) == "function" and tx and ty then
            local know = type(ctx) == "table" and ctx.knowledge or nil
            local rel = type(ctx) == "table" and ctx.relationship or nil
            local bond = tonumber(rel and rel.bond) or 0
            local precise = (know and know.nameKnown == true) or bond >= 10
            return Callout.Describe(
                { x = tx, y = ty, z = 0 },
                (px and py) and { x = px, y = py, z = 0 } or nil,
                { precise = precise }
            )
        end
        return Topics.DestinationResponse(rec)
    end

    function Topics.DispatchRendezvousQuote(traderID)
        local client = DTCommon and DTCommon.Client or nil
        if client and type(client.RequestRendezvousQuote) == "function" then
            return client.RequestRendezvousQuote(traderID) == true
        end
        local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        local modId = DTCommon.MOD_ID or "DTCommon"
        if player and transport and transport.CanSendToAuthority(modId, "QuoteRendezvous") then
            return transport.SendToAuthority(modId, "QuoteRendezvous", {
                traderID = tostring(traderID or ""),
            }, player) == true
        end
        return false
    end

    function Topics.RequestRendezvousQuote(traderID)
        if not Topics.DispatchRendezvousQuote(traderID) then
            return "I can't get a fix on your coordinates right now."
        end
        return "Checking my map for your coordinates..."
    end

    function Topics.DispatchRouteToPlayer(traderID)
        local client = DTCommon and DTCommon.Client or nil
        if client and type(client.RequestRouteToPlayer) == "function" then
            return client.RequestRouteToPlayer(traderID) == true
        end
        local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
        local transport = (PsychopatzCore and PsychopatzCore.Transport)
            or require "PsychopatzCore/Runtime/PC_Transport"
        local modId = DTCommon.MOD_ID or "DTCommon"
        if player and transport and transport.CanSendToAuthority(modId, "RouteToPlayer") then
            return transport.SendToAuthority(modId, "RouteToPlayer", {
                traderID = tostring(traderID or ""),
            }, player) == true
        end
        return false
    end

    function Topics.RequestRouteToPlayer(traderID, _opts)
        if not Topics.DispatchRouteToPlayer(traderID) then
            return "I can't get a fix on your coordinates right now."
        end
        -- Authoritative acceptance/refusal and Core map tracking happen in
        -- DTCommon.Client.HandleRouteToPlayerResult once the server responds.
        return nil
    end

    function Topics.CancelRendezvous(traderID)
        local rec = Context.RecordFor(traderID)
        local actorID = rec and rec.ca and rec.ca.actorID or nil
        local swClient = coreWorldClient()
        if actorID and swClient then
            if type(swClient.RemoveTracked) == "function" then
                swClient.RemoveTracked(actorID, { onlyPinnedBy = "auto_rendezvous" })
            elseif type(swClient.GetTracked) == "function" and type(swClient.SetTracked) == "function" then
                local tracked = swClient.GetTracked()
                if tracked and tostring(tracked.actorID or "") == tostring(actorID) then
                    swClient.SetTracked(nil)
                end
            end
        end
        local client = DTCommon and DTCommon.Client or nil
        if client and type(client.CancelRendezvous) == "function" then
            if client.CancelRendezvous(traderID) then
                return "Understood - calling off the detour. Appreciate the heads-up."
            end
            return "Can't reach them to cancel right now."
        end
        return "Can't reach them to cancel right now."
    end
end

return Module
