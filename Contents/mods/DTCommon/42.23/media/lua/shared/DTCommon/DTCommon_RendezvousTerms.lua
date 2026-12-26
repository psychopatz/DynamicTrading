-- Commercial rendezvous detour terms & trader personality flavor.
-- Geography and map route rendering belong strictly to PsychopatzCore
-- (LocationCallout + SurvivorWorldActorMap).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.RendezvousTerms = DTCommon.RendezvousTerms or {}

local Terms = DTCommon.RendezvousTerms

function Terms.ResolvePersonality(record)
    local spec = string.lower(tostring(
        (record and (record.sp or (record.ca and record.ca.specialtyID))) or ""
    ))
    if string.find(spec, "smuggl", 1, true) or string.find(spec, "scaveng", 1, true)
        or string.find(spec, "medic", 1, true) or string.find(spec, "doctor", 1, true)
    then
        return "cautious"
    elseif string.find(spec, "arm", 1, true) or string.find(spec, "gun", 1, true)
        or string.find(spec, "milit", 1, true) or string.find(spec, "caravan", 1, true)
    then
        return "route_bound"
    elseif string.find(spec, "farm", 1, true) or string.find(spec, "mech", 1, true)
        or string.find(spec, "drift", 1, true) or string.find(spec, "cook", 1, true)
    then
        return "friendly"
    end
    return "pragmatic"
end

local function marketSensePriceScale()
    local gw = DTCommon and DTCommon.MarketSenseGateway or nil
    if gw and type(gw.GetPriceScaleFactor) == "function" then
        local ok, s = pcall(gw.GetPriceScaleFactor)
        if ok and tonumber(s) and tonumber(s) > 0 then return tonumber(s) end
    end
    return 1.0
end

-- Single source of truth for rendezvous minimum business quota (delegates to Core.ActorRendezvous).
function Terms.ComputeMinQuota(record, distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local priceScale = tonumber(opts.priceScale) or marketSensePriceScale()
    local strikes = tonumber(opts.timeWasterCount)
    if strikes == nil and rv and type(rv.GetReputation) == "function" and opts.playerKey then
        local rep = rv.GetReputation(opts.playerKey)
        strikes = rep and tonumber(rep.timeWasterCount) or 0
    end
    if rv and type(rv.ComputeMinQuota) == "function" then
        return rv.ComputeMinQuota(distTiles, {
            bond = opts.bond,
            isFriend = opts.isFriend,
            priceScale = priceScale,
            timeWasterCount = strikes or 0,
            forceQuota = opts.forceQuota,
        })
    end
    local bond = tonumber(opts.bond) or 0
    if opts.isFriend == true or bond >= 20 then return 0 end
    local dist = math.max(0, tonumber(distTiles) or 0)
    local base = math.max(30, math.floor(20 + math.sqrt(dist / 50) * 10))
    local mult = 1.0 + (math.max(0, math.floor(strikes or 0)) * 0.50)
    return math.max(20, math.floor((base * priceScale * mult) / 5 + 0.5) * 5)
end

function Terms.Evaluate(record, distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local dist = math.max(0, tonumber(distTiles) or 400)
    local bond = tonumber(opts.bond) or 0
    local isFriend = opts.isFriend == true or bond >= 20 or opts.tradedBefore == true
    local personality = Terms.ResolvePersonality(record)
    local strikes = math.max(0, math.floor(tonumber(opts.timeWasterCount) or 0))

    local hour = 12
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getTimeOfDay) == "function" then
        hour = tonumber(gt:getTimeOfDay()) or 12
    end
    local isNight = (hour >= 21 or hour < 5)

    local isStorm = false
    local cm = type(getClimateManager) == "function" and getClimateManager() or nil
    if cm then
        local rain = type(cm.getRainIntensity) == "function" and (tonumber(cm:getRainIntensity()) or 0) or 0
        local fog = type(cm.getFogIntensity) == "function" and (tonumber(cm:getFogIntensity()) or 0) or 0
        isStorm = rain >= 0.45 or fog >= 0.45
    end

    local quota = Terms.ComputeMinQuota(record, dist, {
        bond = bond,
        isFriend = isFriend,
        timeWasterCount = strikes,
        playerKey = opts.playerKey,
    })
    local etaMin = math.max(1, math.floor((dist / 220) + 0.5))
    local note = nil
    if isFriend or quota <= 0 then
        note = "Since we know each other, I'll swing by - no minimum trade needed."
    elseif strikes > 0 then
        note = "Last time you wasted my trip - make it at least $" .. tostring(quota)
            .. " in trade or barter this time, or don't bother."
    elseif personality == "cautious" and isNight then
        note = "Roads are dark - keep the area clear, and make it at least $" .. tostring(quota) .. " in trade or barter."
    elseif personality == "cautious" and isStorm then
        note = "Rough weather out here - make it at least $" .. tostring(quota) .. " in trade or barter, and make it quick."
    elseif personality == "route_bound" then
        note = "I'm off-schedule if I detour - make it at least $" .. tostring(quota) .. " in trade or barter to cover the haul."
    elseif personality == "friendly" then
        note = "Happy to swing by - just make it at least $" .. tostring(quota) .. " in trade or barter so it's worth the trip."
    else
        note = "I can swing your way - just make it at least $" .. tostring(quota) .. " in trade or barter so it's worth the detour."
    end

    return {
        personality = personality,
        minQuota = quota,
        fee = quota,
        isFriend = isFriend,
        isNight = isNight,
        isStorm = isStorm,
        timeWasterCount = strikes,
        etaMinutes = etaMin,
        note = note,
    }
end

return Terms
