-- Grounded Build 42 world-location, POI/road/town callout, and trader
-- rendezvous personality/detour-fee helper for DynamicTrading.
-- Works on both vanilla Knox Country and modded maps (zero hardcoded item IDs).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.WorldLocation = DTCommon.WorldLocation or {}

local WL = DTCommon.WorldLocation

WL.ActiveRendezvous = WL.ActiveRendezvous or {}
WL.LocationPings = WL.LocationPings or {}

local KNOX_TOWNS = {
    { name = "Muldraugh",      x = 10630, y = 9800,  radius = 750 },
    { name = "West Point",     x = 11900, y = 6900,  radius = 750 },
    { name = "Riverside",      x = 6350,  y = 5300,  radius = 750 },
    { name = "Rosewood",       x = 8150,  y = 11550, radius = 650 },
    { name = "March Ridge",    x = 10050, y = 12750, radius = 550 },
    { name = "Dixie",          x = 11650, y = 8850,  radius = 450 },
    { name = "Valley Station", x = 13100, y = 5550,  radius = 750 },
    { name = "Louisville",     x = 12800, y = 2400,  radius = 1800 },
    { name = "Ekron",          x = 7250,  y = 8350,  radius = 500 },
    { name = "Echo Creek",     x = 3550,  y = 10900, radius = 550 },
    { name = "Irvington",      x = 2450,  y = 14100, radius = 650 },
    { name = "Brandenburg",    x = 2150,  y = 6100,  radius = 650 },
}

local POI_ROOM_LABELS = {
    { needle = "gasstation",    label = "the gas station" },
    { needle = "fossoil",       label = "the Fossoil station" },
    { needle = "gigamart",      label = "the GigaMart" },
    { needle = "grocery",       label = "the grocery store" },
    { needle = "supermarket",   label = "the supermarket" },
    { needle = "spiffo",        label = "Spiffo's" },
    { needle = "policestorage", label = "the police station" },
    { needle = "police",        label = "the police station" },
    { needle = "firestation",   label = "the firehouse" },
    { needle = "pharmacy",      label = "the pharmacy" },
    { needle = "clinic",        label = "the clinic" },
    { needle = "medical",       label = "the clinic" },
    { needle = "hospital",      label = "the hospital" },
    { needle = "warehouse",     label = "the warehouse" },
    { needle = "storage",       label = "the storage units" },
    { needle = "church",        label = "the church" },
    { needle = "school",        label = "the school" },
    { needle = "motel",         label = "the motel" },
    { needle = "hotel",         label = "the hotel" },
    { needle = "tavern",        label = "the tavern" },
    { needle = "bar",           label = "the bar" },
    { needle = "diner",         label = "the diner" },
    { needle = "restaurant",    label = "the restaurant" },
    { needle = "bakery",        label = "the bakery" },
    { needle = "hardware",      label = "the hardware store" },
    { needle = "gunstore",      label = "the gun shop" },
    { needle = "bookstore",     label = "the bookstore" },
    { needle = "library",       label = "the library" },
    { needle = "bank",          label = "the bank" },
    { needle = "postoffice",    label = "the post office" },
    { needle = "mechanic",      label = "the auto shop" },
    { needle = "garage",        label = "the garage" },
    { needle = "laundromat",    label = "the laundromat" },
    { needle = "barn",          label = "the old barn" },
    { needle = "farm",          label = "the farmhouse" },
    { needle = "logging",       label = "the logging camp" },
    { needle = "factory",       label = "the factory" },
}

local ZONE_LABELS = {
    Nav         = "the main highway",
    TrailerPark = "the trailer park",
    FarmLand    = "the farm roads",
    Farm        = "the farmland",
    TownZone    = "the residential streets",
    DeepForest  = "the tree line",
    Forest      = "the woods",
    Vegitation  = "the outskirts",
}

local PROBE_OFFSETS = {
    { 0, 0 },
    { 24, 0 }, { -24, 0 }, { 0, 24 }, { 0, -24 },
    { 48, 48 }, { -48, 48 }, { 48, -48 }, { -48, -48 },
}

local function compassFromDelta(dx, dy)
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 25 then return nil end
    local angle = math.deg(math.atan2(dy, dx))
    if angle < 0 then angle = angle + 360 end
    if angle >= 337.5 or angle < 22.5 then return "east"
    elseif angle < 67.5 then return "southeast"
    elseif angle < 112.5 then return "south"
    elseif angle < 157.5 then return "southwest"
    elseif angle < 202.5 then return "west"
    elseif angle < 247.5 then return "northwest"
    elseif angle < 292.5 then return "north"
    else return "northeast" end
end

local function matchPoiRoom(roomName)
    if type(roomName) ~= "string" or roomName == "" then return nil end
    local lower = string.lower(roomName)
    for i = 1, #POI_ROOM_LABELS do
        if string.find(lower, POI_ROOM_LABELS[i].needle, 1, true) ~= nil then
            return POI_ROOM_LABELS[i].label
        end
    end
    return nil
end

function WL.ProbeNearestPOI(x, y)
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil end
    local world = type(getWorld) == "function" and getWorld() or nil
    local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
    if not meta or type(meta.getRoomAt) ~= "function" then return nil end
    for i = 1, #PROBE_OFFSETS do
        local ox, oy = PROBE_OFFSETS[i][1], PROBE_OFFSETS[i][2]
        local ok, room = pcall(meta.getRoomAt, meta, math.floor(x + ox), math.floor(y + oy), 0)
        if ok and room and type(room.getName) == "function" then
            local okN, rName = pcall(room.getName, room)
            if okN and rName then
                local label = matchPoiRoom(rName)
                if label then return label end
            end
        end
    end
    return nil
end

function WL.ProbeZoneLabel(x, y)
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil end
    local world = type(getWorld) == "function" and getWorld() or nil
    local meta = world and type(world.getMetaGrid) == "function" and world:getMetaGrid() or nil
    if not meta or type(meta.getZoneAt) ~= "function" then return nil end
    local ok, zone = pcall(meta.getZoneAt, meta, math.floor(x), math.floor(y), 0)
    if not ok or not zone then return nil end
    local zType = type(zone.getType) == "function" and tostring(zone:getType() or "") or ""
    if ZONE_LABELS[zType] then return ZONE_LABELS[zType] end
    local zName = type(zone.getName) == "function" and tostring(zone:getName() or "") or ""
    if zName ~= "" and string.lower(zName) ~= "none" then
        return zName
    end
    return nil
end

function WL.FindNearestTown(x, y)
    x, y = tonumber(x), tonumber(y)
    if not x or not y then return nil, nil, nil end
    local bestName, bestDist, bestDir = nil, nil, nil
    for i = 1, #KNOX_TOWNS do
        local t = KNOX_TOWNS[i]
        local dx, dy = x - t.x, y - t.y
        local d = math.sqrt(dx * dx + dy * dy)
        if not bestDist or d < bestDist then
            bestDist = d
            bestName = t.name
            bestDir = d > (t.radius * 0.45) and compassFromDelta(dx, dy) or nil
        end
    end
    return bestName, bestDist, bestDir
end

function WL.FormatRelativeDistance(tx, ty, px, py)
    tx, ty, px, py = tonumber(tx), tonumber(ty), tonumber(px), tonumber(py)
    if not (tx and ty and px and py) then return nil, nil end
    local dx, dy = tx - px, ty - py
    local dist = math.sqrt(dx * dx + dy * dy)
    local dir = compassFromDelta(dx, dy)
    if dist < 90 then
        return "right nearby", dist
    elseif dist < 240 then
        return dir and ("a couple blocks " .. dir .. " of you") or "a couple blocks away", dist
    elseif dist < 900 then
        local meters = math.floor((dist + 25) / 50) * 50
        return dir and ("about " .. tostring(meters) .. "m " .. dir .. " of your signal")
            or ("about " .. tostring(meters) .. "m away"), dist
    else
        local km = math.floor((dist / 1000) * 10 + 0.5) / 10
        return dir and ("roughly " .. tostring(km) .. "km " .. dir .. " of you")
            or ("roughly " .. tostring(km) .. "km away"), dist
    end
end

function WL.DescribeForRadio(tx, ty, px, py, opts)
    opts = type(opts) == "table" and opts or {}
    local precise = opts.precise == true
    local poi = precise and WL.ProbeNearestPOI(tx, ty) or nil
    local zone = WL.ProbeZoneLabel(tx, ty)
    local town, townDist, townDir = WL.FindNearestTown(tx, ty)
    local relText, distTiles = WL.FormatRelativeDistance(tx, ty, px, py)

    local townPhrase = nil
    if town then
        if townDist and townDist <= 650 then
            townPhrase = townDir and ("the " .. townDir .. " side of " .. town) or town
        elseif townDist and townDist <= 1800 then
            townPhrase = townDir and ("just " .. townDir .. " of " .. town) or ("outside " .. town)
        else
            townPhrase = townDir and ("out " .. townDir .. " of " .. town) or ("out past " .. town)
        end
    end

    local spot = poi or zone or "the backroads"
    if not precise then
        local vagueArea = townPhrase or (zone or "out on the roads")
        if relText then
            return "Holding somewhere near " .. vagueArea .. " (" .. relText .. ") - not broadcasting my exact spot over open air.", distTiles, spot
        end
        return "Holding somewhere near " .. vagueArea .. " - not giving my exact spot over open air.", distTiles, spot
    end

    local where = spot
    if townPhrase then
        where = spot .. " near " .. townPhrase
    end
    if relText then
        return "I'm holding by " .. where .. " - " .. relText .. ".", distTiles, where
    end
    return "I'm holding by " .. where .. ".", distTiles, where
end

function WL.ResolvePersonality(record)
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

function WL.EvaluateRendezvousTerms(record, distTiles, opts)
    opts = type(opts) == "table" and opts or {}
    local dist = math.max(0, tonumber(distTiles) or 400)
    local bond = tonumber(opts.bond) or 0
    local isFriend = opts.isFriend == true or bond >= 20 or opts.tradedBefore == true
    local personality = WL.ResolvePersonality(record)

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

    local baseFee = 15
    if dist > 1200 then
        baseFee = 45
    elseif dist > 500 then
        baseFee = 30
    end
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

function WL.TrackRendezvous(traderID, info)
    traderID = tostring(traderID or "")
    if traderID == "" or type(info) ~= "table" then return end
    WL.ActiveRendezvous[traderID] = info
end

function WL.ClearRendezvous(traderID)
    traderID = tostring(traderID or "")
    if traderID == "" then return end
    WL.ActiveRendezvous[traderID] = nil
end

function WL.RememberPing(traderID, x, y, label, precise)
    traderID = tostring(traderID or "")
    if traderID == "" or not tonumber(x) or not tonumber(y) then return end
    WL.LocationPings[traderID] = {
        traderID = traderID,
        x = tonumber(x),
        y = tonumber(y),
        label = tostring(label or "Trader"),
        precise = precise == true,
        at = type(getTimeInMillis) == "function" and tonumber(getTimeInMillis()) or 0,
    }
end

return WL
