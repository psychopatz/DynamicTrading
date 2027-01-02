-- Owner: DTCommon.TraderDemeanor
-- Responsibility: Unified trader social projection, canonical Core Feeling/Personality resolution, standing derivation, and crew ripple hub.
-- Public API: ResolveStanding, Resolve, IsTradeLockedOut (+ _EscalationAndActs: EvaluateEscalationOutcome, ApplySocialAct, SetStandingForTesting, SetFeelingForTesting).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local EscalationAndActs = require "DTCommon/DTCommon_TraderDemeanor_EscalationAndActs"

DTCommon = DTCommon or {}
DTCommon.TraderDemeanor = DTCommon.TraderDemeanor or {}

local Demeanor = DTCommon.TraderDemeanor

Demeanor.VERSION = 3
Demeanor.CUTOFF_APPROVAL = -20
Demeanor.IRRITATED_APPROVAL = -8
Demeanor.FAVORITE_APPROVAL = 25
Demeanor.CREW_RIPPLE_RATIO = 0.50
Demeanor.WALKAWAY_COOLDOWN_HOURS = 24.0
Demeanor.AGGRO_COOLDOWN_HOURS = 72.0

Demeanor.STANDING_LABELS = {
    cutoff    = "Cut Off",
    irritated = "Irritated",
    stranger  = "Stranger",
    regular   = "Regular",
    favorite  = "Favorite Customer",
}

local _actSerial = 0
local function nextActSerial()
    _actSerial = _actSerial + 1
    return _actSerial
end

local function getFeelingMod()
    local f = PsychopatzCore and PsychopatzCore.Feeling or nil
    if f and type(f.Resolve) == "function" then return f end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_Feeling")
    return (type(loaded) == "table") and loaded or nil
end

local function getPersonalityMod()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if p and type(p.Resolve) == "function" then return p end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorPersonality")
    return (type(loaded) == "table") and loaded or nil
end

local function getSocialActRegistry()
    local r = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SocialActRegistry or nil
    if r and type(r.Get) == "function" then return r end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/Social/SocialActRegistry")
    return (type(loaded) == "table") and loaded or nil
end

local function getSocialServer(allowRequire)
    local s = PsychopatzCore and rawget(PsychopatzCore, "ActorSocialServer") or nil
    if s and type(s.HandleSocialAct) == "function" then return s end
    if allowRequire == false then return nil end
    local role = PsychopatzCore and rawget(PsychopatzCore, "RuntimeRole") or nil
    if role and type(role.AllowsServerCode) == "function" and not role.AllowsServerCode() then
        return nil
    end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorSocialServer")
    if type(loaded) == "table" and type(loaded.HandleSocialAct) == "function" then
        return loaded
    end
    return PsychopatzCore and rawget(PsychopatzCore, "ActorSocialServer") or nil
end

local function getPolicy()
    local p = DTCommon and DTCommon.CoreActorPolicy or nil
    if p and type(p.QuerySocialProjection) == "function" then return p end
    local loaded = require "DTCommon/DTCommon_CoreActorPolicy"
    return (type(loaded) == "table") and loaded or p
end

local function worldAge()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 0
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        return tonumber(gt:getWorldAgeHours()) or 0
    end
    return 0
end

local function playerPrimaryKey(player)
    local Policy = getPolicy()
    if Policy and Policy.Internal and type(Policy.Internal.playerKeys) == "function" then
        local keys = Policy.Internal.playerKeys(player)
        if type(keys) == "table" and keys[1] then return keys[1] end
    end
    if player and type(player.getUsername) == "function" then
        local ok, u = pcall(player.getUsername, player)
        if ok and u and tostring(u) ~= "" then return "player:" .. tostring(u) end
    end
    return "player:sandbox_player"
end

local function resolveActorSeed(record)
    local Policy = getPolicy()
    if Policy and type(Policy.ResolveActor) == "function" then
        local actorObj = Policy.ResolveActor(record)
        if type(actorObj) == "table" then return actorObj end
    end
    return {
        actorID = type(record) == "table" and ((record.ca and record.ca.actorID) or record.id) or "trader",
        id = type(record) == "table" and ((record.ca and record.ca.actorID) or record.id) or "trader",
        name = type(record) == "table" and record.n or "Trader",
        role = "trader",
    }
end

local function findTraderRecordByActorID(actorID)
    if not actorID or actorID == "" then return nil end
    local Svc = rawget(DTCommon, "TraderService")
    if Svc and type(Svc.GetRecord) == "function" then
        local direct = Svc.GetRecord(actorID)
        if type(direct) == "table" then return direct end
    end
    local Storage = rawget(DTCommon, "Storage")
    if Storage and type(Storage.ListTraders) == "function" then
        local list = Storage.ListTraders()
        for i = 1, #(list or {}) do
            local r = list[i]
            if type(r) == "table" then
                local cid = r.ca and r.ca.actorID or nil
                if cid == actorID or r.id == actorID then return r end
            end
        end
    end
    return nil
end

local function recordSocialDeltaForActor(actorID, targetKey, eventType, dApp, dRes, dFam, tags)
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local Auth = actors and actors.SocialAuthority or nil
    if not actorID or not Auth or type(Auth.Get) ~= "function"
        or type(Auth.RecordAuthorizedEvent) ~= "function"
    then
        return false, "social_authority_unavailable"
    end
    local actor = Auth.Get(actorID, PsychopatzCore)
    if not actor or not actor.social then
        return false, "actor_missing"
    end
    local now = worldAge()
    local okActor, err = Auth.RecordAuthorizedEvent(actorID, {
        targetKey = targetKey,
        eventID = "dt:social:" .. tostring(eventType) .. ":" .. tostring(nextActSerial()),
        type = tostring(eventType),
        approvalDelta = math.floor(tonumber(dApp) or 0),
        respectDelta = math.floor(tonumber(dRes) or 0),
        familiarityDelta = math.floor(tonumber(dFam) or 0),
        authority = "server",
        authorized = true,
        createdAt = now,
        worldAgeHours = now,
        retentionClass = "LONG",
        tags = tags or { dynamic_trading = true },
    }, PsychopatzCore, actor.revision)
    return okActor ~= nil, err
end

local function rippleToCaravanCrew(record, primaryActorID, targetKey, eventType, dApp, dRes, dFam)
    local members = type(record) == "table" and type(record.m) == "table" and record.m or nil
    if not members or #members == 0 then return 0 end
    local rApp = math.floor((tonumber(dApp) or 0) * Demeanor.CREW_RIPPLE_RATIO)
    local rRes = math.floor((tonumber(dRes) or 0) * Demeanor.CREW_RIPPLE_RATIO)
    local rFam = math.floor((tonumber(dFam) or 0) * Demeanor.CREW_RIPPLE_RATIO)
    if rApp == 0 and rRes == 0 and rFam == 0 then return 0 end
    local rippled = 0
    for i = 1, math.min(#members, 8) do
        local mid = tostring(members[i] or "")
        if mid ~= "" and mid ~= tostring(primaryActorID or "") then
            local ok = recordSocialDeltaForActor(mid, targetKey, eventType .. ".crew_ripple", rApp, rRes, rFam, {
                dynamic_trading = true,
                crew_ripple = true,
            })
            if ok then rippled = rippled + 1 end
        end
    end
    return rippled
end

function Demeanor.ResolveStanding(record, player)
    local Policy = getPolicy()
    local proj = (Policy and type(Policy.QuerySocialProjection) == "function")
        and Policy.QuerySocialProjection(record, player) or nil
    local priceCtx = (Policy and type(Policy.PriceContext) == "function")
        and Policy.PriceContext(record, player) or nil

    local approval = proj and tonumber(proj.approval) or 0
    local respect = proj and tonumber(proj.respect) or 0
    local familiarity = proj and tonumber(proj.familiarity) or 0
    local trades = (proj and proj.commercial and tonumber(proj.commercial.totalTrades)) or 0
    local relMod = priceCtx and tonumber(priceCtx.relationshipModifier) or 0
    local nowH = worldAge()
    local refuseUntil = type(record) == "table" and record.ca and tonumber(record.ca.refuseTradeUntil) or nil
    local cooldownLocked = refuseUntil ~= nil and nowH > 0 and nowH < refuseUntil
    local fedUp = (type(record) == "table" and record.ca and record.ca.fedUp == true)
        or cooldownLocked
        or approval <= Demeanor.CUTOFF_APPROVAL

    local id = "stranger"
    if fedUp then
        id = "cutoff"
    elseif approval <= Demeanor.IRRITATED_APPROVAL or (proj and proj.state == "enemy") then
        id = "irritated"
    elseif approval >= Demeanor.FAVORITE_APPROVAL or (approval >= 16 and trades >= 3) then
        id = "favorite"
    elseif familiarity >= 4 or trades >= 2 or approval >= 6 then
        id = "regular"
    end

    return {
        id = id,
        label = Demeanor.STANDING_LABELS[id] or "Stranger",
        approval = approval,
        respect = respect,
        familiarity = familiarity,
        totalTrades = trades,
        priceModifier = relMod,
        pricePercent = math.floor((-relMod * 100) + 0.5),
        fedUp = fedUp,
        lockedOut = (id == "cutoff"),
    }
end

function Demeanor.Resolve(record, player, extraCtx)
    local seedObj = resolveActorSeed(record)
    local pMod = getPersonalityMod()
    local fMod = getFeelingMod()
    local profile = pMod and type(pMod.Resolve) == "function" and pMod.Resolve(seedObj) or nil
    local axes = (profile and profile.axes) or {
        compassion = 50, sociability = 50, forgiveness = 50,
        bravery = 50, materialism = 50, aggression = 50, loyalty = 50,
    }
    local standing = Demeanor.ResolveStanding(record, player)
    local tKey = player and playerPrimaryKey(player) or "*"
    local fCtx = {
        actorID = seedObj.actorID or seedObj.id,
        targetKey = tKey,
        approval = standing.approval,
        respect = standing.respect,
        familiarity = standing.familiarity,
        fedUp = standing.fedUp,
        worldAgeHours = worldAge(),
    }
    if type(extraCtx) == "table" then
        for k, v in pairs(extraCtx) do fCtx[k] = v end
    end
    local resolved = fMod and type(fMod.Resolve) == "function"
        and fMod.Resolve(seedObj, fCtx, { targetKey = tKey, worldAgeHours = fCtx.worldAgeHours })
        or {
            feeling = "calm",
            feelingFamily = "baseline",
            feelingIntensity = "mild",
            source = "baseline",
            reasons = { "baseline:calm" },
        }

    local app = rawget(DTCommon, "TraderAppetite")
    local quirk = (app and type(app.ResolveQuirk) == "function") and app.ResolveQuirk(record) or "none"
    local voiceReg = (profile and profile.voiceRegister) or resolved.voiceRegister or "mercantile"
    local style = (profile and profile.socialStyle) or resolved.socialStyle or "neutral"
    return {
        feeling = resolved.feeling,
        feelingFamily = resolved.feelingFamily,
        feelingIntensity = resolved.feelingIntensity,
        secondaryFeeling = resolved.secondaryFeeling,
        source = resolved.source,
        reasons = resolved.reasons,
        trace = fMod and type(fMod.FormatTrace) == "function" and fMod.FormatTrace(resolved) or nil,
        voiceRegister = voiceReg,
        socialStyle = style,
        label = tostring(resolved.feeling) .. " (" .. tostring(voiceReg) .. ")",
        quirk = quirk,
        axes = axes,
        standing = standing,
    }
end

function Demeanor.IsTradeLockedOut(record, player)
    local st = Demeanor.ResolveStanding(record, player)
    return st.lockedOut == true, st
end

Demeanor._Internal = {
    getFeelingMod = getFeelingMod,
    getPersonalityMod = getPersonalityMod,
    getSocialActRegistry = getSocialActRegistry,
    getSocialServer = getSocialServer,
    worldAge = worldAge,
    playerPrimaryKey = playerPrimaryKey,
    resolveActorSeed = resolveActorSeed,
    findTraderRecordByActorID = findTraderRecordByActorID,
    recordSocialDeltaForActor = recordSocialDeltaForActor,
    rippleToCaravanCrew = rippleToCaravanCrew,
    nextActSerial = nextActSerial,
}

EscalationAndActs.Attach(Demeanor, Demeanor._Internal)

return Demeanor
