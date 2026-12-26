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

function Terms.Evaluate(record, distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local dist = math.max(0, tonumber(distTiles) or 400)
    local bond = tonumber(opts.bond) or 0
    local isFriend = opts.isFriend == true or bond >= 20 or opts.tradedBefore == true
    local personality = Terms.ResolvePersonality(record)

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

    -- Smooth sublinear distance scaling (no hard cutoff: nearby ~$15, 1km ~$40, 2.5km ~$65)
    local baseFee = math.max(15, math.floor((10 + math.sqrt(dist / 65) * 8) / 5 + 0.5) * 5)
    if personality == "friendly" then
        baseFee = math.max(10, baseFee - 10)
    elseif personality == "cautious" and (isNight or isStorm) then
        baseFee = baseFee + 15
    end

    local fee = isFriend and 0 or baseFee
    local etaMin = math.max(1, math.floor((dist / 220) + 0.5))
    local note = nil
    if isFriend then
        note = "Since we know each other, I'll swing by at no extra charge."
    elseif personality == "cautious" and isNight then
        note = "Roads are dark - keep the area clear. Detour's $" .. tostring(fee) .. " for the risk."
    elseif personality == "cautious" and isStorm then
        note = "Rough weather out here - $" .. tostring(fee) .. " for the detour, and make it quick."
    elseif personality == "route_bound" then
        note = "I'm off-schedule if I detour, so I'll need $" .. tostring(fee) .. " to cover the haul."
    elseif personality == "friendly" then
        note = "Happy to swing by - just $" .. tostring(fee) .. " for the trouble."
    else
        note = "I can divert your way for a $" .. tostring(fee) .. " detour fee."
    end

    return {
        personality = personality,
        fee = fee,
        isFriend = isFriend,
        isNight = isNight,
        isStorm = isStorm,
        etaMinutes = etaMin,
        note = note,
    }
end

return Terms
