-- Unified Trader Social Bridge, Customer Standing, Caravan Crew Ripple,
-- and Physical Direct Gift Service for DynamicTrading.
--
-- Architecture Contract (Docs/Jobs/UnifiedPrimitiveFeeling/ARCHITECTURE.md):
--   * ZERO DT-only demeanor enums or duplicate insult counters.
--   * Delegates all emotional state to PsychopatzCore.Feeling (12 canonical feelings,
--     0 bytes persisted) + PsychopatzCore.ActorPersonality (7 axes, voiceRegister).
--   * Routes social acts through PsychopatzCore.ConvoEngine.SocialActRegistry and
--     PsychopatzCore.ActorSocialServer, attaching DT trade lockout & caravan crew
--     ripple via SocialActRegistry.RegisterConsequenceHook("DTCommon.TraderSocial").
-- Kahlua2-safe Lua 5.1.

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

local ACT_ALIAS_TO_CORE = {
    insult = "INSULT",
    hostile_remark = "HOSTILE_REMARK",
    threat = "THREATEN",
    threaten = "THREATEN",
    apology = "APOLOGIZE",
    apologize = "APOLOGIZE",
    compliment = "COMPLIMENT",
    gratitude = "THANK",
    thank = "THANK",
    gift = "GIFT",
    flirt = "FLIRT",
    comfort = "COMFORT",
    joke = "JOKE",
    brag = "BRAG",
    mock = "MOCK",
    confess = "CONFESS",
    complain = "COMPLAIN",
    smalltalk = "GREET",
}

local _actSerial = 0

local function getFeelingMod()
    local f = PsychopatzCore and PsychopatzCore.Feeling or nil
    if f and type(f.Resolve) == "function" then return f end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function getPersonalityMod()
    local p = PsychopatzCore and PsychopatzCore.ActorPersonality or nil
    if p and type(p.Resolve) == "function" then return p end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorPersonality")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function getSocialActRegistry()
    local r = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.SocialActRegistry or nil
    if r and type(r.Get) == "function" then return r end
    local ok, loaded = pcall(require, "PsychopatzCore/ConvoEngine/Social/SocialActRegistry")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function getSocialServer()
    local s = PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
    if s and type(s.HandleSocialAct) == "function" then return s end
    local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorSocialServer")
    if ok and type(loaded) == "table" and type(loaded.HandleSocialAct) == "function" then
        return loaded
    end
    return PsychopatzCore and PsychopatzCore.ActorSocialServer or nil
end

local function getPolicy()
    local p = DTCommon and DTCommon.CoreActorPolicy or nil
    if p and type(p.QuerySocialProjection) == "function" then return p end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_CoreActorPolicy")
    return (ok and type(loaded) == "table") and loaded or p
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
    _actSerial = _actSerial + 1
    local now = worldAge()
    local okActor, err = Auth.RecordAuthorizedEvent(actorID, {
        targetKey = targetKey,
        eventID = "dt:social:" .. tostring(eventType) .. ":" .. tostring(_actSerial),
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

-- Propagate a bounded fraction of strong social acts to caravan guards (record.m).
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

-- Derive Customer Standing directly from real CoreActorPolicy social projection.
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
        pricePercent = math.floor((-relMod * 100) + 0.5), -- +pct = surcharge, -pct = discount
        fedUp = fedUp,
        lockedOut = (id == "cutoff"),
    }
end

-- Resolve canonical Core Feeling + ActorPersonality voice register + trade quirk
-- (0 bytes persisted, zero DT-only demeanor enum).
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

local function hasTrait(record, traitID)
    local traits = type(record) == "table" and (record.traits or (record.ca and record.ca.traits)) or nil
    if type(traits) ~= "table" then return false end
    if traits[traitID] == true then return true end
    for i = 1, #traits do
        if tostring(traits[i]) == traitID then return true end
    end
    return false
end

-- Personality-driven escalation evaluation (shared by DTAbstract and DTLive):
--   * Low bravery / afraid traders ALWAYS walk away / flee (never suicide into combat)
--   * High aggression / rough / armed traders escalate to "aggro" on THREATEN or
--     repeated post-cutoff abuse (hostilityCount >= 4 or approval <= -35)
function Demeanor.EvaluateEscalationOutcome(record, event, profile)
    local actID = string.upper(tostring(event and event.actID or ""))
    local approval = tonumber(event and event.approval) or 0
    local hostility = tonumber(event and event.hostilityCount) or 0
    local wasFedUp = type(record) == "table" and record.ca and record.ca.fedUp == true
    local axes = (type(profile) == "table" and type(profile.axes) == "table") and profile.axes or {}
    local aggression = tonumber(axes.aggression) or 50
    local bravery = tonumber(axes.bravery) or 50
    local forgiveness = tonumber(axes.forgiveness) or 50
    local voiceReg = type(profile) == "table" and tostring(profile.voiceRegister or "") or ""
    local feeling = tostring(event and event.feeling or "")
    local isNegative = (actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK" or actID == "THREATEN")
    if not isNegative then return nil, false end

    local isShrewdOrArms = hasTrait(record, "dt_shrewd")
        or tostring(record and (record.sp or (record.ca and record.ca.specialtyID)) or "") == "arms"
    local isGenerous = hasTrait(record, "dt_generous") or forgiveness >= 68
    local cutoffThreshold = isShrewdOrArms and 2 or (isGenerous and 4 or 3)
    local triggersFedUp = (event and event.fedUp == true)
        or actID == "THREATEN"
        or hostility >= cutoffThreshold
        or approval <= Demeanor.CUTOFF_APPROVAL

    if not triggersFedUp then
        return nil, false
    end

    -- Low-bravery / afraid traders never aggro; they pack up and walk away cleanly.
    if bravery <= 35 or feeling == "afraid" then
        return "walk_away", false
    end

    local canAggro = (aggression >= 62) or (voiceReg == "rough") or isShrewdOrArms or (bravery >= 60 and approval <= -35)
    local aggroTrigger = (actID == "THREATEN" and canAggro)
        or (wasFedUp and hostility >= (cutoffThreshold + 1) and canAggro)
        or (approval <= -35 and bravery >= 55 and hostility >= cutoffThreshold)
    if aggroTrigger then
        return "aggro", true
    end
    return "walk_away", false
end

local function syncHagglePatienceOnSocialAct(traderID, player, actID, isFedUp)
    local haggle = rawget(DTCommon, "Haggle")
    if not haggle or type(haggle.GetSession) ~= "function" then return end
    local pKey = type(haggle.PlayerKey) == "function" and haggle.PlayerKey(player) or "player:local"
    local sess = haggle.GetSession(traderID, pKey)
    if type(sess) ~= "table" then return end
    if isFedUp then
        sess.patience = 0
        sess.lockedOut = true
        sess.activeDiscount = 0
        sess.counterOffer = nil
    elseif actID == "INSULT" or actID == "HOSTILE_REMARK" or actID == "MOCK" or actID == "THREATEN" then
        sess.patience = math.max(0, (tonumber(sess.patience) or 3) - 1)
        if sess.patience <= 0 then
            sess.lockedOut = true
            sess.activeDiscount = 0
            sess.counterOffer = nil
        end
    end
end

local function triggerWorldEscalation(rec, player, outcome)
    if type(rec) ~= "table" or not outcome then return false end
    local traderID = tostring(rec.id or (rec.ca and rec.ca.actorID) or "")
    if traderID == "" then return false end
    local world = rawget(DTCommon, "TraderWorld")
    if world and type(world.HandleSocialEscalation) == "function" then
        local ok = pcall(world.HandleSocialEscalation, traderID, rec, player, outcome)
        return ok == true
    end
    return false
end

-- Core SocialActRegistry consequence hook: applies DT trade lockout, haggle
-- patience sync, caravan crew ripple, and DTAbstract/DTLive world escalation
-- (walk away or aggro) whenever ANY Core social act lands on a trader.
local function onCoreSocialActApplied(event)
    if type(event) ~= "table" then return nil end
    local rec = findTraderRecordByActorID(event.actorID)
    if type(rec) ~= "table" then return nil end
    rec.ca = type(rec.ca) == "table" and rec.ca or {}

    local actID = string.upper(tostring(event.actID or ""))
    local approval = tonumber(event.approval) or 0
    local nowH = worldAge()
    local seedObj = resolveActorSeed(rec)
    local pMod = getPersonalityMod()
    local profile = pMod and type(pMod.Resolve) == "function" and pMod.Resolve(seedObj) or nil

    local escalationAction, aggro = Demeanor.EvaluateEscalationOutcome(rec, event, profile)
    if escalationAction ~= nil then
        rec.ca.fedUp = true
        local cdHours = aggro and Demeanor.AGGRO_COOLDOWN_HOURS or Demeanor.WALKAWAY_COOLDOWN_HOURS
        rec.ca.refuseTradeUntil = nowH + cdHours
        if aggro then rec.ca.aggroTriggeredAt = nowH end
    elseif actID == "APOLOGIZE" or actID == "GIFT" or actID == "COMPLIMENT" or actID == "THANK" or actID == "COMFORT" then
        local apOut = tostring(event.apologyOutcome or "")
        local blockedByApology = (actID == "APOLOGIZE")
            and (apOut == "unforgivable" or apOut == "needs_gift_or_deed" or apOut == "generic_mismatch" or apOut == "no_grievance")
        if (not blockedByApology) and (event.reconciled == true or approval > Demeanor.CUTOFF_APPROVAL) then
            rec.ca.fedUp = false
            rec.ca.refuseTradeUntil = nil
        end
    end

    syncHagglePatienceOnSocialAct(rec.id or event.actorID, event.player or event.targetKey, actID, escalationAction ~= nil)

    local dApp = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.approval) or 0
    local dRes = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.respect) or 0
    local dFam = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.familiarity) or 0
    local rippled = 0
    if math.abs(dApp) >= 8 then
        rippled = rippleToCaravanCrew(rec, event.actorID, event.targetKey, "social." .. string.lower(actID), dApp, dRes, dFam)
    end

    if escalationAction ~= nil then
        local dtGossip = rawget(DTCommon, "Gossip")
        if dtGossip and type(dtGossip.EmitPlayerReputation) == "function" then
            pcall(dtGossip.EmitPlayerReputation, "player_hostile_customer",
                tostring(event.targetKey or "player:local"),
                rec.ca and rec.ca.currentSettlementID or nil, nowH)
        end
        triggerWorldEscalation(rec, event.player, escalationAction)
    end

    return {
        traderID = rec.id,
        fedUp = rec.ca.fedUp == true,
        aggro = aggro == true,
        escalationAction = escalationAction,
        crewRippled = rippled,
    }
end

local function ensureCoreHookRegistered()
    local Reg = getSocialActRegistry()
    if Reg and type(Reg.RegisterConsequenceHook) == "function" then
        Reg.RegisterConsequenceHook("DTCommon.TraderSocial", onCoreSocialActApplied, { order = 40 })
    end
end
ensureCoreHookRegistered()

-- Route a social act through Core SocialActRegistry + PsychopatzActorSocialServer
-- (single authority, zero parallel insult counter or split demeanor router).
function Demeanor.ApplySocialAct(record, player, actType)
    if type(record) ~= "table" then return nil, "trader_required" end
    ensureCoreHookRegistered()
    record.ca = type(record.ca) == "table" and record.ca or {}
    local actorID = tostring(record.ca.actorID or record.id or "")
    local rawKey = string.lower(tostring(actType or ""))
    local coreActID = ACT_ALIAS_TO_CORE[rawKey] or string.upper(rawKey)
    local Reg = getSocialActRegistry()
    local actSpec = Reg and type(Reg.Get) == "function" and Reg.Get(coreActID) or nil
    if not actSpec then
        coreActID = "COMPLAIN"
        actSpec = Reg and Reg.Get("COMPLAIN") or nil
    end

    local before = Demeanor.ResolveStanding(record, player)
    local seedObj = resolveActorSeed(record)
    local pMod = getPersonalityMod()
    local prof = pMod and pMod.Resolve(seedObj) or nil
    local voiceReg = prof and prof.voiceRegister or "mercantile"

    _actSerial = _actSerial + 1
    local reqID = "dt:act:" .. tostring(actorID) .. ":" .. tostring(_actSerial)
    local Srv = getSocialServer()
    local fMod = getFeelingMod()
    local targetKey = playerPrimaryKey(player)

    local event = nil
    local responseText = nil
    local crewRippled = 0

    if Srv and type(Srv.HandleSocialAct) == "function" then
        local ok, ev = Srv.HandleSocialAct(player, {
            requestID = reqID,
            actorID = actorID,
            actID = coreActID,
            actorRole = "trader",
            voiceRegister = voiceReg,
            medium = "in_person",
        })
        if ok and type(ev) == "table" then
            event = ev
            -- Mirror Core escalation/lockout onto the active trader record even if not yet persisted in Storage
            if ev.fedUp == true or coreActID == "THREATEN"
                or (actSpec and actSpec.valence == "negative" and (tonumber(ev.approval) or 0) <= Demeanor.CUTOFF_APPROVAL)
            then
                record.ca.fedUp = true
            elseif coreActID == "APOLOGIZE" and (tonumber(ev.approval) or 0) > Demeanor.CUTOFF_APPROVAL
                and ev.feeling ~= "suspicious"
            then
                record.ca.fedUp = false
            end
            -- Select trader-aware response using the exact resolved feeling
            local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
            if Dialogue and actSpec and Dialogue.HasPool(actSpec.poolID) then
                local dlgCtx = {
                    actorID = actorID,
                    role = "trader",
                    roleID = "trader",
                    channel = "in_person",
                    voiceRegister = voiceReg,
                    fed_up = (ev.fedUp == true) or (record.ca.fedUp == true),
                    annoyed = ev.annoyed == true,
                    stance = (ev.feelingFamily == "positive" and "positive")
                        or ((ev.feelingFamily == "aversive" or ev.feelingFamily == "vulnerable") and "negative")
                        or "neutral",
                }
                if fMod then
                    fMod.ApplyToDialogueContext(dlgCtx, {
                        feeling = ev.feeling,
                        feelingFamily = ev.feelingFamily,
                        feelingIntensity = ev.feelingIntensity,
                        secondaryFeeling = ev.secondaryFeeling,
                    })
                end
                if pMod and type(pMod.ApplyToDialogueContext) == "function" then
                    pMod.ApplyToDialogueContext(dlgCtx, seedObj)
                end
                responseText = Dialogue.Select(actSpec.poolID, dlgCtx, nil, reqID)
            end
        end
    end

    if not event and actSpec then
        local dApp = tonumber(actSpec.approvalDelta) or 0
        local dRes = tonumber(actSpec.respectDelta) or 0
        local dFam = tonumber(actSpec.familiarityDelta) or 0
        recordSocialDeltaForActor(actorID, targetKey, actSpec.memoryType, dApp, dRes, dFam, {
            dynamic_trading = true,
            social_act = coreActID,
        })
        local afterSt = Demeanor.ResolveStanding(record, player)
        local fedUp = (coreActID == "THREATEN") or (actSpec.valence == "negative" and afterSt.approval <= Demeanor.CUTOFF_APPROVAL)
        if fedUp then record.ca.fedUp = true end
        if coreActID == "APOLOGIZE" and afterSt.approval > Demeanor.CUTOFF_APPROVAL then
            record.ca.fedUp = false
        end
        if fMod then
            fMod.RecordStimulus(seedObj, targetKey, {
                actID = coreActID,
                worldAgeHours = worldAge(),
                approval = afterSt.approval,
                respect = afterSt.respect,
                familiarity = afterSt.familiarity,
                fedUp = record.ca.fedUp == true,
            })
        end
        if math.abs(dApp) >= 8 then
            crewRippled = rippleToCaravanCrew(record, actorID, targetKey, "social." .. string.lower(coreActID), dApp, dRes, dFam)
        end
    end

    local after = Demeanor.ResolveStanding(record, player)
    local resolved = Demeanor.Resolve(record, player)
    local dApp = (after.approval or 0) - (before.approval or 0)
    local dRes = (after.respect or 0) - (before.respect or 0)
    local dFam = (after.familiarity or 0) - (before.familiarity or 0)

    return {
        ok = true,
        actType = coreActID,
        poolID = actSpec and actSpec.poolID or nil,
        outcome = (after.lockedOut and (coreActID == "INSULT" or coreActID == "HOSTILE_REMARK" or coreActID == "MOCK"))
            and "insult_fed_up" or string.lower(coreActID),
        responseText = responseText,
        feeling = resolved.feeling,
        feelingFamily = resolved.feelingFamily,
        feelingIntensity = resolved.feelingIntensity,
        secondaryFeeling = resolved.secondaryFeeling,
        feelingTrace = resolved.trace,
        demeanor = resolved,
        before = before,
        after = after,
        dApproval = dApp,
        dRespect = dRes,
        dFamiliarity = dFam,
        crewRippled = crewRippled,
        fedUp = after.lockedOut == true,
    }
end

-- Set a real standing target for sandbox benchmarking by recording a genuine
-- SocialAuthority event + matching Core Feeling stimulus (never mutates fake numbers).
function Demeanor.SetStandingForTesting(record, player, preset)
    if type(record) ~= "table" then return nil, "trader_required" end
    record.ca = type(record.ca) == "table" and record.ca or {}
    local actorID = tostring(record.ca.actorID or record.id or "")
    local targetKey = playerPrimaryKey(player)
    local before = Demeanor.ResolveStanding(record, player)
    local targets = {
        hostile  = { app = -35, res = -20, fam = 4,  fedUp = true,  feeling = "angry",    intensity = "strong" },
        stranger = { app = 0,   res = 0,   fam = 0,  fedUp = false, feeling = "calm",     intensity = "mild" },
        regular  = { app = 14,  res = 8,   fam = 12, fedUp = false, feeling = "happy",    intensity = "mild" },
        favorite = { app = 45,  res = 25,  fam = 30, fedUp = false, feeling = "grateful", intensity = "moderate" },
    }
    local key = string.lower(tostring(preset or "stranger"))
    local t = targets[key]
    if not t then return nil, "unknown_preset" end
    record.ca.fedUp = t.fedUp
    local dApp = t.app - before.approval
    local dRes = t.res - before.respect
    local dFam = t.fam - before.familiarity
    recordSocialDeltaForActor(actorID, targetKey, "sandbox.preset." .. key, dApp, dRes, dFam, {
        dynamic_trading = true,
        sandbox_preset = key,
    })
    local fMod = getFeelingMod()
    if fMod then
        local seedObj = resolveActorSeed(record)
        fMod.RecordStimulus(seedObj, targetKey, {
            feeling = t.feeling,
            feelingIntensity = t.intensity,
            reason = "preset:" .. key,
            worldAgeHours = worldAge(),
        })
    end
    local resolved = Demeanor.Resolve(record, player)
    return {
        preset = key,
        before = before,
        after = Demeanor.ResolveStanding(record, player),
        feeling = resolved.feeling,
        feelingFamily = resolved.feelingFamily,
        feelingIntensity = resolved.feelingIntensity,
        feelingTrace = resolved.trace,
    }
end

-- Set any of the 12 canonical feelings as a RAM stimulus for sandbox testing.
function Demeanor.SetFeelingForTesting(record, player, feelingName, intensity)
    if type(record) ~= "table" then return nil, "trader_required" end
    local fMod = getFeelingMod()
    if not fMod or not fMod.IsValid(feelingName) then
        return nil, "invalid_feeling"
    end
    local seedObj = resolveActorSeed(record)
    local targetKey = playerPrimaryKey(player)
    fMod.RecordStimulus(seedObj, targetKey, {
        feeling = feelingName,
        feelingIntensity = intensity or "moderate",
        reason = "sandbox:test_" .. string.lower(tostring(feelingName)),
        worldAgeHours = worldAge(),
        ttlHours = 4.0,
    })
    local resolved = Demeanor.Resolve(record, player)
    return {
        feeling = resolved.feeling,
        feelingFamily = resolved.feelingFamily,
        feelingIntensity = resolved.feelingIntensity,
        secondaryFeeling = resolved.secondaryFeeling,
        feelingTrace = resolved.trace,
        standing = resolved.standing,
    }
end

local function findGiftItemRecursive(player, itemID, fullType)
    if not player or type(player.getInventory) ~= "function" then return nil, nil end
    local rootInv = player:getInventory()
    if not rootInv then return nil, nil end
    local queue = { { c = rootInv, d = 0 } }
    local visited = {}
    local head = 1
    local fallbackItem, fallbackCont = nil, nil
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local c = node.c
        if c and not visited[c] then
            visited[c] = true
            local list = type(c.getItems) == "function" and c:getItems() or nil
            local sz = list and type(list.size) == "function" and tonumber(list:size()) or 0
            for i = 0, sz - 1 do
                local cand = list:get(i)
                if cand then
                    local sub = type(cand.getInventory) == "function" and cand:getInventory() or nil
                    if sub and node.d < 4 then
                        queue[#queue + 1] = { c = sub, d = node.d + 1 }
                    end
                    local isEq = (type(cand.isEquipped) == "function" and cand:isEquipped() == true)
                        or (type(player.isEquipped) == "function" and player:isEquipped(cand) == true)
                    local isFav = type(cand.isFavorite) == "function" and cand:isFavorite() == true
                    if not isEq and not isFav then
                        local cid = type(cand.getID) == "function" and cand:getID() or nil
                        local cft = type(cand.getFullType) == "function" and tostring(cand:getFullType()) or ""
                        if itemID ~= nil and cid ~= nil and tostring(cid) == tostring(itemID) then
                            return cand, c
                        end
                        if not fallbackItem and fullType ~= "" and cft == fullType then
                            fallbackItem = cand
                            fallbackCont = c
                        end
                    end
                end
            end
        end
    end
    return fallbackItem, fallbackCont
end

local GIFT_FALLBACK_REPLIES = {
    gift_rotten_backfire = "Are you kidding me? Trying to hand me spoiled junk? Get out of here.",
    gift_junk_backfire = "What am I supposed to do with garbage like that? Keep it.",
    gift_peace_accepted = "Alright... I appreciate you stepping up. Let's put the bad blood behind us.",
    gift_peace_insufficient = "That's a start, but it's going to take more than that to square things.",
    gift_bag_upgrade = "Now that's a proper pack - I can haul a lot more stock with this. Thanks!",
    gift_cooler_upgrade = "A cooler? That'll keep perishables fresh on the road. Much appreciated!",
    gift_quirk = "Hey, how'd you know I was looking for one of these? Really appreciate it.",
    gift_preferred = "Good eye - this is actually useful out here. Thanks!",
    gift_useful = "Hey, appreciate the gesture. I'll put this to good use.",
}

-- Authoritative direct item gift: physically transfers item from player to
-- trader (exact B42 itemID preferred), evaluates quirk/upgrade/peace/rotten
-- outcome, updates SocialAuthority, clears fedUp/refuseTradeUntil on recovery,
-- and records a canonical Core Feeling stimulus.
function Demeanor.GiveGift(record, player, fullType, options)
    if type(record) ~= "table" or not player then return nil, "invalid_gift_args" end
    options = type(options) == "table" and options or {}
    local ft = tostring(fullType or "")
    local targetItemID = options.itemID
    if ft == "" and targetItemID == nil then return nil, "item_required" end

    local itemObj, itemCont = findGiftItemRecursive(player, targetItemID, ft)
    if not itemObj then return nil, "item_not_in_bag" end
    if ft == "" and type(itemObj.getFullType) == "function" then
        ft = tostring(itemObj:getFullType() or "")
    end

    local cond = type(itemObj.getCondition) == "function" and tonumber(itemObj:getCondition()) or nil
    local condMax = type(itemObj.getConditionMax) == "function" and tonumber(itemObj:getConditionMax()) or nil
    local isSpoiled = (type(itemObj.isRotten) == "function" and itemObj:isRotten() == true)
        or (type(itemObj.isTaintedWater) == "function" and itemObj:isTaintedWater() == true)
        or (type(itemObj.isTainted) == "function" and itemObj:isTainted() == true)
        or (type(itemObj.getPoisonPower) == "function" and (tonumber(itemObj:getPoisonPower()) or 0) > 0)
        or (type(itemObj.isPoison) == "function" and itemObj:isPoison() == true)
        or (type(itemObj.isBroken) == "function" and itemObj:isBroken() == true)
        or (cond ~= nil and condMax ~= nil and condMax > 0 and cond <= 0)

    local gw = rawget(DTCommon, "MarketSenseGateway")
    local meta = gw and type(gw.GetItemMeta) == "function" and gw.GetItemMeta(ft) or { fullType = ft }
    meta.fullType = meta.fullType or ft
    local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"
    local tagSet = Curation.CollectTagSet(meta)
    local App = rawget(DTCommon, "TraderAppetite")
    local dem = Demeanor.Resolve(record, player)
    local before = Demeanor.ResolveStanding(record, player)
    local actorID = tostring((record.ca and record.ca.actorID) or record.id or "")
    local targetKey = playerPrimaryKey(player)

    local outcome = "gift_useful"
    local dApp, dRes, dFam = 7, 3, 2
    local consumeItem = true
    local equippedBag = nil
    local highValue = false
    local repulsive = false

    if isSpoiled then
        outcome = "gift_rotten_backfire"
        dApp, dRes, dFam = -12, -6, 0
        consumeItem = false
        repulsive = true
    elseif tagSet["Trade.Unsellable"] == true or tagSet["Hazard.Broken"] == true
        or tagSet["GardeningCompost"] == true or tagSet["LiquidHairDye"] == true
    then
        outcome = "gift_junk_backfire"
        dApp, dRes, dFam = -6, -3, 0
        consumeItem = false
        repulsive = true
    else
        local isQuirkHit = (dem.quirk == "smoker" and (tagSet["Smoking"] == true or tagSet["Theme.Smoking"] == true))
            or (dem.quirk == "bookworm" and tostring(meta.category or "") == "Literature")
        local isBag = tostring(meta.category or "") == "Container" and tostring(meta.subcategory or "") == "Bag"
        local isCooler = (tostring(meta.category or "") == "Container" and tostring(meta.subcategory or "") == "Cooler")
            or tagSet["ContainerCooler"] == true
        local verdict = (App and type(App.Evaluate) == "function")
            and App.Evaluate(record, nil, ft, itemObj, {}, { strictness = "realistic" }) or nil

        if isBag then
            local Prog = rawget(DTCommon, "TraderProgression")
            if Prog and type(Prog.EquipBag) == "function" then
                equippedBag = Prog.EquipBag(record, meta, tagSet)
            end
            outcome = "gift_bag_upgrade"
            dApp, dRes, dFam = 22, 12, 5
            highValue = true
        elseif isCooler then
            local Prog = rawget(DTCommon, "TraderProgression")
            if Prog and type(Prog.Ensure) == "function" then
                local p = Prog.Ensure(record)
                if p and p.upgrades then p.upgrades.coldStorage = true end
            end
            outcome = "gift_cooler_upgrade"
            dApp, dRes, dFam = 20, 10, 5
            highValue = true
        elseif isQuirkHit then
            outcome = "gift_quirk"
            dApp, dRes, dFam = 18, 8, 4
            highValue = true
        elseif before.lockedOut or before.id == "irritated" or options.isPeaceOffering == true then
            local price = tonumber(meta.price) or 0
            local forgiving = (dem.axes.forgiveness or 50) >= 50
            if price >= 25 or (verdict and verdict.tier == "PREFERRED") or forgiving or options.isPeaceOffering == true then
                outcome = "gift_peace_accepted"
                dApp = math.max(18, (Demeanor.CUTOFF_APPROVAL + 5) - (before.approval or 0))
                dRes, dFam = 8, 2
                record.ca = record.ca or {}
                record.ca.fedUp = false
                record.ca.refuseTradeUntil = nil
                highValue = true
            else
                outcome = "gift_peace_insufficient"
                dApp, dRes, dFam = 5, 2, 1
            end
        elseif verdict and (verdict.tier == "PREFERRED" or verdict.tier == "WANTED") then
            outcome = "gift_preferred"
            dApp, dRes, dFam = 14, 6, 3
            highValue = true
        end
    end

    if consumeItem and itemCont then
        if type(itemCont.DoRemoveItem) == "function" then
            itemCont:DoRemoveItem(itemObj)
        elseif type(itemCont.Remove) == "function" then
            itemCont:Remove(itemObj)
        end
        if type(sendRemoveItemFromContainer) == "function" then
            pcall(sendRemoveItemFromContainer, itemCont, itemObj)
        end
        if not equippedBag and DTCommon.Storage and DTCommon.TraderStock then
            local store = DTCommon.Storage.LoadInventory(record)
            local enc = DTCommon.TraderStock.EncodeItem(ft, 1)
            if store and enc and type(store.add) == "function" then
                pcall(store.add, store, enc)
                DTCommon.Storage.SaveInventory(record, store)
            end
        end
    end

    recordSocialDeltaForActor(actorID, targetKey, "trade." .. outcome, dApp, dRes, dFam, {
        dynamic_trading = true,
        gift = true,
        outcome = outcome,
    })
    local rippled = rippleToCaravanCrew(record, actorID, targetKey, "trade." .. outcome, dApp, dRes, dFam)
    local after = Demeanor.ResolveStanding(record, player)
    if consumeItem and not repulsive and after.approval > Demeanor.CUTOFF_APPROVAL then
        record.ca = record.ca or {}
        record.ca.fedUp = false
        record.ca.refuseTradeUntil = nil
        after = Demeanor.ResolveStanding(record, player)
    end
    local reconciled = consumeItem and (not repulsive) and before.lockedOut == true and after.lockedOut ~= true

    local fMod = getFeelingMod()
    if fMod then
        local seedObj = resolveActorSeed(record)
        fMod.RecordStimulus(seedObj, targetKey, {
            actID = "GIFT",
            spoiled = isSpoiled,
            repulsive = repulsive,
            highValue = highValue,
            giftDisposition = consumeItem and "accepted" or "rejected",
            approval = after.approval,
            respect = after.respect,
            familiarity = after.familiarity,
            worldAgeHours = worldAge(),
        })
    end
    local resolvedAfter = Demeanor.Resolve(record, player)

    local responseText = nil
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.gift_reaction") then
        responseText = Dialogue.Select("dt.trader.gift_reaction", {
            actorID = actorID,
            topic = outcome,
            feeling = resolvedAfter.feeling,
            feelingFamily = resolvedAfter.feelingFamily,
            reconciled = reconciled,
        })
    end
    responseText = responseText or GIFT_FALLBACK_REPLIES[outcome] or GIFT_FALLBACK_REPLIES.gift_useful

    return {
        ok = true,
        accepted = consumeItem,
        fullType = ft,
        itemID = type(itemObj.getID) == "function" and itemObj:getID() or targetItemID,
        outcome = outcome,
        reconciled = reconciled,
        responseText = responseText,
        feeling = resolvedAfter.feeling,
        feelingFamily = resolvedAfter.feelingFamily,
        feelingIntensity = resolvedAfter.feelingIntensity,
        feelingTrace = resolvedAfter.trace,
        demeanor = resolvedAfter,
        equippedBag = equippedBag,
        before = before,
        after = after,
        dApproval = dApp,
        dRespect = dRes,
        dFamiliarity = dFam,
        crewRippled = rippled,
    }
end

-- Plug Demeanor.GiveGift into Core's ActorSocialServer gift handler registry
-- (priority = 100, above ProjectHoomans priority = 80).
local function ensureCoreGiftHandlerRegistered()
    local Srv = getSocialServer()
    if Srv and type(Srv.RegisterGiftHandler) == "function" then
        Srv.RegisterGiftHandler("dynamictrading.trader_gift", {
            priority = 100,
            matches = function(actorID)
                return findTraderRecordByActorID(actorID) ~= nil
            end,
            execute = function(actorID, player, args)
                local rec = findTraderRecordByActorID(actorID)
                if not rec then return nil end
                local res, err = Demeanor.GiveGift(rec, player, args.itemType, {
                    itemID = args.itemID,
                    isPeaceOffering = args.isPeaceOffering == true,
                    apologyTopic = args.apologyTopic,
                })
                if not res then
                    return false, tostring(err or "gift_failed")
                end
                local after = type(res.after) == "table" and res.after or {}
                return res.accepted == true, {
                    accepted = res.accepted == true,
                    status = res.accepted and "applied" or "backfire",
                    disposition = res.outcome,
                    itemType = res.fullType,
                    itemID = res.itemID,
                    approval = after.approval,
                    respect = after.respect,
                    familiarity = after.familiarity,
                    state = after.lockedOut and "enemy" or "neutral",
                    fedUp = after.lockedOut == true,
                    annoyed = after.id == "irritated",
                    reconciled = res.reconciled == true,
                    feeling = res.feeling,
                    feelingFamily = res.feelingFamily,
                    feelingIntensity = res.feelingIntensity,
                    responseText = res.responseText,
                }
            end,
        })
    end
end
ensureCoreGiftHandlerRegistered()

return Demeanor
