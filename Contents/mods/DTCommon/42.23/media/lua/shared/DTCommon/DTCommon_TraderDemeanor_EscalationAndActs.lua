-- Owner: DTCommon.TraderDemeanor
-- Responsibility: Personality-driven escalation evaluation, Core social consequence hook, social act application, and sandbox test setters.
-- Public API: Attach(Demeanor, I) attaches EvaluateEscalationOutcome, ApplySocialAct, SetStandingForTesting, SetFeelingForTesting.

local Module = {}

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

local function hasTrait(record, traitID)
    local traits = type(record) == "table" and (record.traits or (record.ca and record.ca.traits)) or nil
    if type(traits) ~= "table" then return false end
    if traits[traitID] == true then return true end
    for i = 1, #traits do
        if tostring(traits[i]) == traitID then return true end
    end
    return false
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

function Module.Attach(Demeanor, I)
    local getFeelingMod = I.getFeelingMod
    local getPersonalityMod = I.getPersonalityMod
    local getSocialActRegistry = I.getSocialActRegistry
    local getSocialServer = I.getSocialServer
    local worldAge = I.worldAge
    local playerPrimaryKey = I.playerPrimaryKey
    local resolveActorSeed = I.resolveActorSeed
    local findTraderRecordByActorID = I.findTraderRecordByActorID
    local recordSocialDeltaForActor = I.recordSocialDeltaForActor
    local rippleToCaravanCrew = I.rippleToCaravanCrew
    local nextActSerial = I.nextActSerial

    -- Personality-driven escalation evaluation (shared by DTAbstract and DTLive):
    --   * Low bravery / afraid traders ALWAYS walk away / flee
    --   * High aggression / rough / armed traders escalate to "aggro" on THREATEN or repeated abuse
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

        if not triggersFedUp then return nil, false end
        if bravery <= 35 or feeling == "afraid" then return "walk_away", false end

        local canAggro = (aggression >= 62) or (voiceReg == "rough") or isShrewdOrArms
            or (bravery >= 60 and approval <= -35)
        local aggroTrigger = (actID == "THREATEN" and canAggro)
            or (wasFedUp and hostility >= (cutoffThreshold + 1) and canAggro)
            or (approval <= -35 and bravery >= 55 and hostility >= cutoffThreshold)
        if aggroTrigger then return "aggro", true end
        return "walk_away", false
    end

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

        local reqID = "dt:act:" .. tostring(actorID) .. ":" .. tostring(nextActSerial())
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
                if ev.fedUp == true or coreActID == "THREATEN"
                    or (actSpec and actSpec.valence == "negative" and (tonumber(ev.approval) or 0) <= Demeanor.CUTOFF_APPROVAL)
                then
                    record.ca.fedUp = true
                elseif coreActID == "APOLOGIZE" and (tonumber(ev.approval) or 0) > Demeanor.CUTOFF_APPROVAL
                    and ev.feeling ~= "suspicious"
                then
                    record.ca.fedUp = false
                end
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
            dApproval = (after.approval or 0) - (before.approval or 0),
            dRespect = (after.respect or 0) - (before.respect or 0),
            dFamiliarity = (after.familiarity or 0) - (before.familiarity or 0),
            crewRippled = crewRippled,
            fedUp = after.lockedOut == true,
        }
    end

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
        recordSocialDeltaForActor(actorID, targetKey, "sandbox.preset." .. key,
            t.app - before.approval, t.res - before.respect, t.fam - before.familiarity, {
                dynamic_trading = true,
                sandbox_preset = key,
            })
        local fMod = getFeelingMod()
        if fMod then
            fMod.RecordStimulus(resolveActorSeed(record), targetKey, {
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

    function Demeanor.SetFeelingForTesting(record, player, feelingName, intensity)
        if type(record) ~= "table" then return nil, "trader_required" end
        local fMod = getFeelingMod()
        if not fMod or not fMod.IsValid(feelingName) then return nil, "invalid_feeling" end
        fMod.RecordStimulus(resolveActorSeed(record), playerPrimaryKey(player), {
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
end

return Module
