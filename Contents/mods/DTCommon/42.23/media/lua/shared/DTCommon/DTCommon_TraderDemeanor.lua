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

Demeanor.VERSION = 2
Demeanor.CUTOFF_APPROVAL = -20
Demeanor.IRRITATED_APPROVAL = -8
Demeanor.FAVORITE_APPROVAL = 25
Demeanor.CREW_RIPPLE_RATIO = 0.50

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
    local fedUp = type(record) == "table" and record.ca and record.ca.fedUp == true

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

-- Core SocialActRegistry consequence hook: applies DT trade lockout and caravan
-- crew ripple whenever ANY Core social act lands on a DynamicTrading trader.
local function onCoreSocialActApplied(event)
    if type(event) ~= "table" then return nil end
    local rec = findTraderRecordByActorID(event.actorID)
    if type(rec) ~= "table" then return nil end
    rec.ca = type(rec.ca) == "table" and rec.ca or {}

    local actID = string.upper(tostring(event.actID or ""))
    local approval = tonumber(event.approval) or 0
    local fedUp = event.fedUp == true

    if actID == "THREATEN" or fedUp or (event.valence == "negative" and approval <= Demeanor.CUTOFF_APPROVAL) then
        rec.ca.fedUp = true
    elseif actID == "APOLOGIZE" then
        if approval > Demeanor.CUTOFF_APPROVAL and event.feeling ~= "suspicious" then
            rec.ca.fedUp = false
        end
    end

    local dApp = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.approval) or 0
    local dRes = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.respect) or 0
    local dFam = type(event.appliedDelta) == "table" and tonumber(event.appliedDelta.familiarity) or 0
    local rippled = 0
    if math.abs(dApp) >= 8 then
        rippled = rippleToCaravanCrew(rec, event.actorID, event.targetKey, "social." .. string.lower(actID), dApp, dRes, dFam)
    end
    return {
        traderID = rec.id,
        fedUp = rec.ca.fedUp == true,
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

-- Authoritative direct item gift: physically transfers item from player to
-- trader, evaluates quirk/upgrade/peace/rotten outcome, updates SocialAuthority
-- and records a canonical Core Feeling stimulus.
function Demeanor.GiveGift(record, player, fullType, options)
    if type(record) ~= "table" or not player then return nil, "invalid_gift_args" end
    local ft = tostring(fullType or "")
    if ft == "" then return nil, "item_required" end
    options = type(options) == "table" and options or {}

    local inv = type(player.getInventory) == "function" and player:getInventory() or nil
    local list = inv and type(inv.getItems) == "function" and inv:getItems() or nil
    if not list or type(list.size) ~= "function" then return nil, "inventory_unavailable" end

    local itemObj = nil
    local sz = tonumber(list:size()) or 0
    for i = 0, sz - 1 do
        local cand = list:get(i)
        if cand and type(cand.getFullType) == "function" and tostring(cand:getFullType()) == ft then
            itemObj = cand
            break
        end
    end
    if not itemObj then return nil, "item_not_in_bag" end

    local isSpoiled = (type(itemObj.isRotten) == "function" and itemObj:isRotten() == true)
        or (type(itemObj.isTainted) == "function" and itemObj:isTainted() == true)
        or (type(itemObj.isPoison) == "function" and itemObj:isPoison() == true)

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
        elseif before.lockedOut or before.id == "irritated" then
            local price = tonumber(meta.price) or 0
            local forgiving = (dem.axes.forgiveness or 50) >= 50
            if price >= 25 or (verdict and verdict.tier == "PREFERRED") or forgiving then
                outcome = "gift_peace_accepted"
                dApp, dRes, dFam = 18, 8, 2
                record.ca = record.ca or {}
                record.ca.fedUp = false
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

    if consumeItem then
        if type(inv.DoRemoveItem) == "function" then
            inv:DoRemoveItem(itemObj)
        elseif type(inv.Remove) == "function" then
            inv:Remove(itemObj)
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

    return {
        ok = true,
        accepted = consumeItem,
        fullType = ft,
        outcome = outcome,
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

return Demeanor
