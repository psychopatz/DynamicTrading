-- Thin DynamicTrading adapter for PsychopatzCore.SocialInquiry.
-- Works identically in DT_STANDALONE (PH == nil) and DT_EXPANDED modes by
-- projecting caravan roster (`rec.m`), role labels, location labels, and
-- TraderAppetite quirks (`smoker`, `teetotaler`, `bookworm`) into the single
-- Core SocialInquiry primitive.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.SocialInquiryAdapter = DTCommon.SocialInquiryAdapter or {}

local Adapter = DTCommon.SocialInquiryAdapter

local function getSocialInquiry()
    local mod = PsychopatzCore and PsychopatzCore.SocialInquiry or nil
    if type(mod) == "table" then return mod end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_SocialInquiry")
    return (type(loaded) == "table") and loaded or nil
end

local function extractID(actor)
    if type(actor) == "string" then return actor end
    if type(actor) ~= "table" then return "" end
    return tostring(actor.actorId or actor.actorID or actor.id or "")
end

local function findCaravanForActor(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil end
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then return nil, nil end
    local foundID, foundRec = nil, nil
    service.ForEach(function(tid, rec)
        if foundRec or type(rec) ~= "table" then return end
        local ca = type(rec.ca) == "table" and rec.ca or {}
        if tostring(ca.actorID or "") == actorID
            or tostring(rec.l or "") == actorID
            or tostring(rec.p or "") == actorID
            or tostring(tid or "") == actorID
        then
            foundID, foundRec = tostring(tid), rec
            return
        end
        if type(rec.m) == "table" then
            for i = 1, #rec.m do
                if tostring(rec.m[i] or "") == actorID then
                    foundID, foundRec = tostring(tid), rec
                    return
                end
            end
        end
    end)
    return foundID, foundRec
end

local function resolveQuirk(rec)
    if type(rec) == "table" and type(rec.ca) == "table" and type(rec.ca.quirk) == "string"
        and rec.ca.quirk ~= "" and rec.ca.quirk ~= "none"
    then
        return rec.ca.quirk
    end
    local app = DTCommon and DTCommon.TraderAppetite or nil
    if app and type(app.ResolveQuirk) == "function" then
        local ok, q = pcall(app.ResolveQuirk, rec)
        if ok and type(q) == "string" and q ~= "" and q ~= "none" then
            return q
        end
    end
    return nil
end

local function resolveLocation(rec)
    if type(rec) ~= "table" then return nil end
    local places = DTCommon and DTCommon.PlacePresentation or nil
    local placeID = rec.loc or rec.zone or rec.dest
    if placeID ~= nil and places and type(places.Resolve) == "function" then
        local ok, label = pcall(places.Resolve, placeID)
        if ok and type(label) == "string" and label ~= "" then
            return label
        end
    end
    if type(rec.locationName) == "string" and rec.locationName ~= "" then
        return rec.locationName
    end
    return nil
end

function Adapter.BuildCaravanContext(rec, speakerID, resolveActorFn)
    if type(rec) ~= "table" then return nil end
    speakerID = tostring(speakerID or "")
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local leaderID = tostring(ca.actorID or rec.l or rec.p or "")
    local locLabel = resolveLocation(rec)
    local merchantQuirk = resolveQuirk(rec)

    local peers = {}
    local quirksByActorID = {}
    local locationByActorID = {}
    local seen = {}

    local function pushPeer(memberID, isLeader)
        memberID = tostring(memberID or "")
        if memberID == "" or memberID == speakerID or seen[memberID] then return end
        seen[memberID] = true

        local resolved = type(resolveActorFn) == "function" and resolveActorFn(memberID) or nil
        local fallbackName = nil
        if isLeader then
            fallbackName = ca.displayName or rec.n
        elseif type(rec.memberNames) == "table" and type(rec.memberNames[memberID]) == "string" then
            fallbackName = rec.memberNames[memberID]
        end

        local peerRec = {
            actorID = memberID,
            displayName = (resolved and (resolved.displayName or resolved.name)) or fallbackName,
            forename = resolved and resolved.forename or nil,
            isFemale = resolved and resolved.isFemale or (isLeader and rec.g == "Female" or nil),
            personality = resolved and resolved.personality or nil,
            roleID = isLeader and "merchant" or "guard",
            roleLabel = isLeader and "Merchant" or "Guard",
            factionID = ca.factionID or rec.f,
            factionName = ca.factionName or rec.fn,
            locationLabel = locLabel,
        }
        if isLeader and merchantQuirk then
            peerRec.quirk = merchantQuirk
            quirksByActorID[memberID] = merchantQuirk
        end
        if locLabel then
            locationByActorID[memberID] = locLabel
        end
        peers[#peers + 1] = peerRec
    end

    if leaderID ~= "" then
        pushPeer(leaderID, true)
    end
    if type(rec.m) == "table" then
        for i = 1, #rec.m do
            local mid = tostring(rec.m[i] or "")
            if mid ~= "" then
                pushPeer(mid, mid == leaderID)
            end
        end
    end

    if #peers == 0 then return nil end
    return {
        peers = peers,
        quirksByActorID = quirksByActorID,
        locationByActorID = locationByActorID,
    }
end

function Adapter.ResolveContext(speakerActor, _options, env)
    local speakerID = extractID(speakerActor)
    if speakerID == "" then return nil end
    local _, rec = findCaravanForActor(speakerID)
    if not rec then return nil end
    local resolveFn = type(env) == "table" and env.resolveActor or nil
    return Adapter.BuildCaravanContext(rec, speakerID, resolveFn)
end

function Adapter.Register()
    local Inquiry = getSocialInquiry()
    if not Inquiry or type(Inquiry.RegisterContextProvider) ~= "function" then
        return false
    end
    return Inquiry.RegisterContextProvider("DynamicTrading", Adapter.ResolveContext)
end

Adapter.Register()

return Adapter
