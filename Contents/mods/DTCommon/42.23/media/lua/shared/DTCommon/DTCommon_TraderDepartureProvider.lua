-- DynamicTrading ActorDeparture provider ("dt.trader_schedule") and
-- summoned-rendezvous "dt.rendezvous_departing_soon" radio warning hook.
-- Works identically under DT_STANDALONE (DTAbstract) and DT_EXPANDED (DTLive).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next(), <= 350 LOC).

DTCommon = DTCommon or {}
DTCommon.TraderDepartureProvider = DTCommon.TraderDepartureProvider or {}

local Mod = DTCommon.TraderDepartureProvider
local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"

local function finite(v, fallback)
    local n = tonumber(v)
    if n == nil or n ~= n or n == math.huge or n == -math.huge then return fallback or 0 end
    return n
end

local function findTraderByActorOrID(id)
    local want = tostring(id or "")
    if want == "" then return nil, nil end
    local svc = DTCommon and DTCommon.TraderService or nil
    if not svc then return nil, nil end
    if type(svc.GetRecord) == "function" then
        local direct = svc.GetRecord(want)
        if type(direct) == "table" then return want, direct end
    end
    local foundID, foundRec = nil, nil
    if type(svc.ForEach) == "function" then
        svc.ForEach(function(tid, rec)
            if foundRec or type(rec) ~= "table" then return end
            local ca = type(rec.ca) == "table" and rec.ca or nil
            if (ca and tostring(ca.actorID or "") == want)
                or tostring(rec.l or "") == want
                or tostring(rec.p or "") == want
            then
                foundID, foundRec = tid, rec
            end
        end)
    end
    return foundID, foundRec
end

local function resolveSettlementName(settlementID)
    if not settlementID or tostring(settlementID) == "" then return nil end
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if dir and type(dir.Get) == "function" then
        local s = dir.Get(settlementID)
        if type(s) == "table" and type(s.name) == "string" and s.name ~= "" then
            return s.name
        end
    end
    return tostring(settlementID)
end

local function isPlayerOwnedSettlement(settlementID)
    if not settlementID or tostring(settlementID) == "" then return false end
    local dtl = rawget(_G, "DTLive")
    local stl = dtl and dtl.Settlement or nil
    if stl and type(stl.IsPlayerOwnedSettlement) == "function" then
        local pnc = rawget(_G, "PNC")
        local comm = pnc and pnc.Communities and type(pnc.Communities.Get) == "function"
            and pnc.Communities.Get(settlementID) or nil
        if comm then return stl.IsPlayerOwnedSettlement(comm) == true end
    end
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    local s = dir and type(dir.Get) == "function" and dir.Get(settlementID) or nil
    return type(s) == "table" and (s.playerOwned == true or s.ownerType == "player")
end

local function syncDTLiveMobileVisit(record, newExpiresAt, clearNow)
    local pnc = rawget(_G, "PNC")
    local factions = pnc and pnc.Factions or nil
    local fid = type(record) == "table" and record.g or nil
    if not fid or not factions or type(factions.Get) ~= "function" then return end
    local fac = factions.Get(fid)
    local mobile = fac and fac.mobile or nil
    if type(mobile) ~= "table" or type(mobile.visit) ~= "table" then return end
    if clearNow == true then
        if type(factions.SetMobileGroup) == "function" then
            local copy = (pnc.Core and type(pnc.Core.DeepCopy) == "function")
                and pnc.Core.DeepCopy(mobile) or mobile
            copy.visit = nil
            pcall(factions.SetMobileGroup, fac.id, copy, "dt_trader_departure_sync")
        elseif pnc.MobileSettlementVisitService and type(pnc.MobileSettlementVisitService.ExpireFaction) == "function" then
            mobile.visit.expiresAt = 0
            pcall(pnc.MobileSettlementVisitService.ExpireFaction, fac.id, 1)
        end
    elseif newExpiresAt ~= nil then
        mobile.visit.expiresAt = newExpiresAt
        if type(factions.UpdateMobileGroup) == "function" then
            pcall(factions.UpdateMobileGroup, fac.id, { visit = mobile.visit }, "dt_trader_visit_extended")
        end
    end
end

local function activeProviderFor(record)
    local ca = type(record) == "table" and record.ca or nil
    local pid = ca and ca.provider or nil
    local reg = DTCommon and DTCommon.TraderProviders or nil
    return (pid and reg and type(reg.Get) == "function") and reg.Get(pid) or nil
end

local function isTraderConversationHeld(traderID, record, nowHours)
    local prov = activeProviderFor(record)
    if prov and type(prov.isConversationHeld) == "function" then
        local ok, held = pcall(prov.isConversationHeld, traderID, record, nowHours)
        if ok and held == true then return true end
    end
    return false
end

local function ensurePlannedNextSettlement(traderID, record, nowHours)
    local ca = type(record) == "table" and record.ca or nil
    if type(ca) ~= "table" or ca.worldRole == "resident" then return nil end
    local world = DTCommon and DTCommon.TraderWorld or nil
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if ca.plannedNextSettlementID and dir and type(dir.Get) == "function" then
        local existing = dir.Get(ca.plannedNextSettlementID)
        if type(existing) == "table" and existing.enabled ~= false
            and tostring(existing.settlementID or "") ~= tostring(ca.currentSettlementID or "")
        then
            return ca.plannedNextSettlementID
        end
        ca.plannedNextSettlementID = nil
    end
    if world and type(world.SelectDestination) == "function" then
        local cur = ca.currentSettlementID or ca.homeSettlementID
        local okS, dest = pcall(world.SelectDestination, traderID, cur, nowHours)
        if okS and type(dest) == "table" and dest.settlementID then
            ca.plannedNextSettlementID = tostring(dest.settlementID)
            return ca.plannedNextSettlementID
        end
    end
    return nil
end

local function dispatchDepartingSoonCall(snap, _ctx, nowHours)
    if type(snap) ~= "table" or snap.kind ~= "rendezvous" or snap.dialogueDomain ~= "trader" then
        return false
    end
    local incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
    if not incoming or type(incoming.DispatchToPlayer) ~= "function" then return false end
    local tid, rec = findTraderByActorOrID(snap.actorID)
    if not tid or not rec then return false end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local route = type(ca.route) == "table" and ca.route or {}
    local c = Rendezvous.FindContractByTarget(ca.actorID or tid)
    local pKey = (c and c.playerKey) or route.playerKey or "player:local"
    local freqKhz = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
        and DTCommon.RadioOS.GetFrequencyKhz(tid) or 0
    local remMin = math.max(1, math.floor((tonumber(snap.remainingHours) or 0.25) * 60 + 0.5))
    return incoming.DispatchToPlayer(pKey, {
        callType = "dt.rendezvous_departing_soon",
        dedupeKey = "dt.rendezvous_departing_soon:" .. tostring(snap.scheduleID or tid),
        actorID = tostring(ca.actorID or tid),
        targetID = tostring(tid),
        callerLabel = "Unknown Trader",
        subtitle = "PACKING UP (~" .. tostring(remMin) .. "m)",
        freqKhz = tonumber(freqKhz) or 0,
        callerPos = type(route.destination) == "table" and route.destination or nil,
        meta = {
            traderID = tostring(tid),
            remainingMinutes = remMin,
            remainingHours = snap.remainingHours,
            canExtend = snap.canExtend == true,
            scheduleID = snap.scheduleID,
            dispatchedAt = nowHours,
        },
    }) == true
end

function Mod.Register()
    if Mod._registered then return true end
    Mod._registered = true

    Departure.RegisterRadioWarningHook("dtcommon.rendezvous_departing_soon", dispatchDepartingSoonCall)

    Departure.RegisterProvider("dt.trader_schedule", {
        owner = "DynamicTrading",
        priority = 95,
        resolve = function(actorID, ctx, nowHours)
            local tid, rec = findTraderByActorOrID(actorID)
            if not tid or not rec then return nil end
            local ca = type(rec.ca) == "table" and rec.ca or {}
            local canonID = tostring(ca.actorID or tid)
            local groupKey = tostring(rec.g or canonID)
            if ca.worldRole == "resident" then
                return {
                    scheduleID = "dt_resident:" .. tid,
                    actorID = canonID, groupKey = groupKey, leaderActorID = canonID,
                    status = "resident", kind = "settlement_stop", turf = "public_settlement",
                    canExtend = false, canForceLeave = false, dialogueDomain = "trader",
                }
            end
            local held = isTraderConversationHeld(tid, rec, nowHours)
                or (type(ctx) == "table" and ctx.isConversationHeld == true)
            local inTrade = type(ctx) == "table" and ctx.inActiveTrade == true or false
            local nextID = ensurePlannedNextSettlement(tid, rec, nowHours)
            local nextName = resolveSettlementName(nextID)

            -- 1. Active summoned rendezvous
            local c = Rendezvous.FindContractByTarget(canonID) or Rendezvous.FindContractByTarget(tid)
            if type(c) == "table" and (c.state == "waiting" or c.state == "en_route") then
                local needsFee = ((tonumber(c.promisedFee) or 0) > 0 or c.promisedItemSelector ~= nil) and c.feePaid ~= true
                local unmet = needsFee or ((tonumber(c.minExpectedValue) or 0) > 0
                    and (tonumber(c.fulfilledValue) or 0) < (tonumber(c.minExpectedValue) or 0))
                local waiting = c.state == "waiting"
                local depAt = waiting and finite(c.waitUntilHours, nowHours + finite(c.waitDurationHours, Departure.GetRendezvousWaitHours())) or nil
                return {
                    scheduleID = tostring(c.contractID or ("dt_rv:" .. tid)),
                    actorID = canonID, groupKey = groupKey, leaderActorID = canonID,
                    status = waiting and "parked" or "en_route",
                    kind = "rendezvous",
                    startedAtHours = waiting and finite(c.arrivedAtHours, c.startedAtHours) or finite(c.startedAtHours, nowHours),
                    departAtHours = depAt,
                    totalHours = finite(c.waitDurationHours, Departure.GetRendezvousWaitHours()),
                    remainingHours = waiting and (depAt - nowHours) or nil,
                    nextDestination = nextName,
                    reason = "waiting_for_deal",
                    turf = "rendezvous",
                    canExtend = (tonumber(c.extendedCount) or 0) < 1,
                    extendedCount = tonumber(c.extendedCount) or 0,
                    canForceLeave = true,
                    isConversationHeld = held,
                    obligationsUnmet = unmet,
                    summonerPlayerKey = c.playerKey,
                    inActiveTrade = inTrade,
                    dialogueDomain = "trader",
                }
            end

            -- 2. Parked roaming trader in settlement cooldown (or explicit social walkaway while idle)
            local cdUntil = finite(ca.cooldownUntil, 0)
            local allowIdle = type(ctx) == "table" and ctx.allowIdleDeparture == true
            if ca.lifecycleState == "cooldown"
                or (cdUntil > 0 and ca.lifecycleState ~= "traveling")
                or (allowIdle and ca.lifecycleState ~= "traveling")
            then
                local stopHours = Departure.GetActorStopDurationHours()
                local effDepart = cdUntil > 0 and cdUntil or nowHours
                local startedAt = math.max(0, effDepart - stopHours)
                local curSid = ca.currentSettlementID
                local turf = isPlayerOwnedSettlement(curSid) and "player_turf" or "public_settlement"
                return {
                    scheduleID = "dt_stop:" .. tid .. ":" .. tostring(ca.visitCount or 0),
                    actorID = canonID, groupKey = groupKey, leaderActorID = canonID,
                    status = "parked",
                    kind = "settlement_stop",
                    startedAtHours = startedAt,
                    departAtHours = effDepart,
                    totalHours = stopHours,
                    remainingHours = effDepart - nowHours,
                    nextDestination = nextName,
                    reason = "resupply",
                    turf = turf,
                    canExtend = true,
                    canForceLeave = true,
                    isConversationHeld = held,
                    obligationsUnmet = false,
                    inActiveTrade = inTrade,
                    dialogueDomain = "trader",
                }
            end

            if ca.lifecycleState == "traveling" then
                return {
                    scheduleID = tostring(ca.journeyID or ("dt_travel:" .. tid)),
                    actorID = canonID, groupKey = groupKey, leaderActorID = canonID,
                    status = "en_route", kind = "settlement_stop",
                    nextDestination = resolveSettlementName(ca.destinationSettlementID) or nextName,
                    turf = "wilderness", canExtend = false, canForceLeave = false, dialogueDomain = "trader",
                }
            end
            return nil
        end,

        extend = function(actorID, addHours, _ctx, nowHours)
            local tid, rec = findTraderByActorOrID(actorID)
            if not tid or not rec then return false, nil, "trader_not_found" end
            local ca = type(rec.ca) == "table" and rec.ca or {}
            local canonID = tostring(ca.actorID or tid)
            local c = Rendezvous.FindContractByTarget(canonID) or Rendezvous.FindContractByTarget(tid)
            if type(c) == "table" and (c.state == "waiting" or c.state == "en_route") then
                local updated, status = Rendezvous.ExtendWait(c.actorID, addHours, nowHours)
                if not updated then return false, nil, status end
                if type(ca.route) == "table" then ca.route.waitUntilHours = updated.waitUntilHours end
                local world = DTCommon and DTCommon.TraderWorld or nil
                if world and type(world.MarkProjectionDirty) == "function" then world.MarkProjectionDirty() end
                return true, updated.waitUntilHours or (nowHours + finite(updated.waitDurationHours, 1.0)), "extended"
            end
            local base = math.max(nowHours, finite(ca.cooldownUntil, nowHours))
            local nextUntil = base + math.max(0.25, finite(addHours, 1.0))
            ca.cooldownUntil = nextUntil
            syncDTLiveMobileVisit(rec, nextUntil, false)
            local world = DTCommon and DTCommon.TraderWorld or nil
            if world and world.Internal and type(world.Internal.savePolicy) == "function" then
                world.Internal.savePolicy(rec, ca)
            end
            if world and type(world.MarkProjectionDirty) == "function" then world.MarkProjectionDirty() end
            return true, nextUntil, "extended"
        end,

        depart = function(actorID, reason, _ctx, nowHours)
            local tid, rec = findTraderByActorOrID(actorID)
            if not tid or not rec then return false, "trader_not_found" end
            local world = DTCommon and DTCommon.TraderWorld or nil
            local ca = type(rec.ca) == "table" and rec.ca or {}
            local canonID = tostring(ca.actorID or tid)
            local c = Rendezvous.FindContractByTarget(canonID) or Rendezvous.FindContractByTarget(tid)
            if type(c) == "table" and (c.state == "waiting" or c.state == "en_route") then
                if reason == "timer_expired" then
                    Rendezvous.EvaluateExpiry(c.actorID, nowHours, { ignoreHold = true })
                elseif reason == "forced_out" and c.state == "waiting" then
                    local unmet = ((tonumber(c.promisedFee) or 0) > 0 and c.feePaid ~= true)
                        or ((tonumber(c.minExpectedValue) or 0) > 0 and (tonumber(c.fulfilledValue) or 0) < (tonumber(c.minExpectedValue) or 0))
                    if unmet then
                        Rendezvous.ResolveWasted(c.actorID, nowHours, { reason = "forced_out" })
                    elseif world and type(world.CancelRendezvous) == "function" then
                        world.CancelRendezvous(tid, { now = nowHours, polite = false, reason = "forced_out" })
                    end
                elseif world and type(world.CancelRendezvous) == "function" then
                    world.CancelRendezvous(tid, { now = nowHours, polite = (reason == "released_polite"), reason = reason })
                end
            end
            ca.cooldownUntil = 0
            syncDTLiveMobileVisit(rec, nil, true)
            local prov = activeProviderFor(rec)
            if prov and type(prov.ReleaseConversationHold) == "function" and (reason == "forced_out" or reason == "social_walkaway") then
                pcall(prov.ReleaseConversationHold, tid, rec, nil, nowHours)
            end
            if world and type(world.BeginJourney) == "function" and ca.worldRole ~= "resident" then
                local nextID = ensurePlannedNextSettlement(tid, rec, nowHours)
                if nextID then
                    pcall(world.BeginJourney, tid, nextID, { now = nowHours, reason = "departure_" .. tostring(reason) })
                end
            end
            if world and type(world.MarkProjectionDirty) == "function" then world.MarkProjectionDirty() end
            return true, { traderID = tid, reason = reason }
        end,
    })
    return true
end

Mod.Register()
return Mod
