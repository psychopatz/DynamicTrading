-- DTAbstract world-map adapter.
--
-- PsychopatzCore owns canonical per-actor dots, hover, selection, tracking
-- and routes. DTAbstract contributes only settlement/group/signal discovery
-- presentation; DTCommon owns trader decoration.

DTAbstract = DTAbstract or {}
DTAbstract.WorldMap = DTAbstract.WorldMap or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local WorldMap = DTAbstract.WorldMap

local function compareMarkerByKindAndID(left, right)
    if tostring(left.kind) ~= tostring(right.kind) then
        return tostring(left.kind) < tostring(right.kind)
    end
    return tostring(left.id) < tostring(right.id)
end
local CoreClient = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local MarkerDiagnostics = require
    "PsychopatzCore/UI/Map/PsychopatzMapMarkerDiagnostics"
local MapHost = require "PsychopatzCore/UI/Map/PsychopatzMapHost"
local BannerRenderer = require
    "PsychopatzCore/UI/Components/PsychopatzFactionBannerRenderer"
require "DTCommon/DTCommon_TraderPresentation"

WorldMap.Enabled = WorldMap.Enabled ~= false
WorldMap.ShowAll = WorldMap.ShowAll == true
WorldMap.MarkerSize = tonumber(WorldMap.MarkerSize) or 10

local COLORS = {
    settlement = { r = 0.2, g = 0.65, b = 0.95, a = 1.0 },
    group = { r = 0.85, g = 0.55, b = 0.2, a = 0.9 },
    signal = { r = 0.72, g = 0.45, b = 0.95, a = 0.9 },
}

local function markerTime()
    if getTimestampMs then return tonumber(getTimestampMs()) end
    if getTimeInMillis then return tonumber(getTimeInMillis()) end
    return nil
end

local function canUseDebug()
    local player = getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
    if not player then return true end
    if PsychopatzCore and PsychopatzCore.Debug
        and type(PsychopatzCore.Debug.CanUse) == "function"
    then
        return PsychopatzCore.Debug.CanUse(player) == true
    end
    return false
end

local function debugMode(showAll)
    if CoreClient.IsDebugPresentationEnabled then
        return CoreClient.IsDebugPresentationEnabled()
    end
    return showAll == true
        or WorldMap.ShowAll == true
        or canUseDebug()
end

local function refresh()
    if CoreClient.RequestActorsIfDue then
        -- Keep discovery presentation and canonical actor-map transport on
        -- the same bounded network cadence. Rendering remains independently
        -- cached by Core, so opening the map cannot create a 2 Hz roster
        -- request lane on top of the shared actor renderer.
        CoreClient.RequestActorsIfDue(1000)
    end
    if CoreClient.RequestDiscoveryIfDue then
        CoreClient.RequestDiscoveryIfDue(5000)
    end
end

local function discoveryLabel(entity)
    if entity.factionKnown == true and entity.factionName and tostring(entity.factionName) ~= "" then
        return tostring(entity.factionName)
    end
    if entity.name and tostring(entity.name) ~= "" then
        return tostring(entity.name)
    end
    if entity.kind == "community" then
        return "Unknown settlement"
    end
    if entity.kind == "group" then
        return "Unknown group"
    end
    return "Unknown signal"
end

function WorldMap.GetDiscoveryMarkers(showAll)
    refresh()
    local snapshot = CoreClient.GetDiscoverySnapshot() or {}
    local debugVisible = debugMode(showAll)
    local now = markerTime()
    local cache = WorldMap.DiscoveryMarkerCache
    if cache and cache.snapshot == snapshot
        and cache.revision == snapshot.revision
        and cache.debugVisible == debugVisible
        and now ~= nil and cache.at ~= nil
        and now >= cache.at and now - cache.at < 500
    then
        return cache.markers
    end
    local markers = {}
    local seen = {}

    for _, entity in ipairs(snapshot.entities or {}) do
        local x = tonumber(entity.x)
        local y = tonumber(entity.y)
        if x and y and (tonumber(entity.phase) or 0) > 0 then
            local kind = tostring(entity.kind or "")
            local markerKind = kind == "community"
                and "settlement" or kind
            local color = COLORS[markerKind] or COLORS.signal
            local factionKnown = (entity.factionKnown == true)
            local banner = (markerKind == "settlement" or markerKind == "group")
                and BannerRenderer and BannerRenderer.ResolveBanner
                and BannerRenderer.ResolveBanner({
                    factionKnown = factionKnown,
                    factionName = entity.factionName,
                    factionPresentation = entity.factionPresentation,
                    factionBanner = entity.factionBanner,
                    factionColor = entity.factionColor,
                }) or nil
            markers[#markers + 1] = {
                id = tostring(entity.entityID),
                entityID = tostring(entity.entityID),
                discoveryKind = kind,
                kind = markerKind,
                phase = tonumber(entity.phase) or 0,
                phaseName = entity.phaseName,
                position = {
                    x = x,
                    y = y,
                    z = tonumber(entity.z) or 0,
                },
                name = entity.name,
                label = discoveryLabel(entity),
                factionKnown = factionKnown,
                factionName = entity.factionName,
                factionPresentation = entity.factionPresentation,
                factionBanner = entity.factionBanner,
                banner = banner,
                approximate = entity.approximate == true,
                color = color,
                size = markerKind == "settlement" and 12 or 8,
            }
            seen[kind .. ":" .. tostring(entity.entityID)] = true
        end
    end

    -- Debug can show canonical settlement geography without creating discovery.
    if debugVisible then
        local Directory = DTCommon and DTCommon.SettlementDirectory
        for _, settlement in ipairs(
            Directory and Directory.List and Directory.List() or {}
        ) do
            local key = "community:"
                .. tostring(settlement.settlementID or "")
            if settlement.enabled ~= false
                and settlement.position
                and not seen[key]
            then
                markers[#markers + 1] = {
                    id = tostring(settlement.settlementID),
                    entityID = tostring(settlement.settlementID),
                    discoveryKind = "community",
                    kind = "settlement",
                    rawDebug = true,
                    position = {
                        x = settlement.position.x,
                        y = settlement.position.y,
                        z = settlement.position.z or 0,
                    },
                    name = settlement.name,
                    label = tostring(
                        settlement.name or settlement.settlementID
                    ) .. " [raw]",
                    color = COLORS.settlement,
                    size = 10,
                }
            end
        end
    end

    PC_Util.sort(markers, compareMarkerByKindAndID)
    -- Keep directory/provider copying and sorting out of the frame loop.
    -- TTL also refreshes in-place settlement changes without a revision API.
    WorldMap.DiscoveryMarkerCache = {
        snapshot = snapshot, revision = snapshot.revision,
        debugVisible = debugVisible, at = now, markers = markers,
    }
    return markers
end

function WorldMap.GetSettlementMarkers(showAll)
    local output = {}
    for _, marker in ipairs(
        WorldMap.GetDiscoveryMarkers(showAll)
    ) do
        if marker.kind == "settlement" then
            output[#output + 1] = marker
        end
    end
    return output
end

function WorldMap.ListDiagnostics()
    local output = {}
    for _, marker in ipairs(WorldMap.GetDiscoveryMarkers(true) or {}) do
        local markerKind = tostring(marker.kind or "signal")
        local kind = markerKind == "settlement"
            and "settlement_site"
            or markerKind == "group"
                and "abstract_group"
                or "discovery_signal"
        output[#output + 1] = {
            kind = kind,
            source = "DynamicTrading:DTAbstractDiscovery",
            id = tostring(marker.id or marker.entityID or ""),
            entityID = marker.entityID,
            label = marker.label,
            discoveryKind = marker.discoveryKind,
            phase = marker.phase,
            phaseName = marker.phaseName,
            position = marker.position,
            presence = kind == "abstract_group" and "abstract" or "unknown",
            providerMode = "DTAbstract",
            rawDebug = marker.rawDebug == true,
            rendered = WorldMap.Enabled == true,
        }
    end
    return output
end

MarkerDiagnostics.RegisterSource("DynamicTrading:DTAbstractDiscovery", {
    kind = "discovery_signal",
    priority = 50,
    list = WorldMap.ListDiagnostics,
})

local function drawDashedPath(map, x1, y1, x2, y2, r, g, b, a)
    if not map or not map.drawRect then return end
    local dx, dy = x2 - x1, y2 - y1
    local dist = math.sqrt(dx * dx + dy * dy)
    if dist < 4 then return end
    local step = 8
    local count = math.min(240, math.floor(dist / step))
    for i = 0, count do
        local t = count > 0 and (i / count) or 0
        local px = x1 + dx * t
        local py = y1 + dy * t
        map:drawRect(px - 1.5, py - 1.5, 3, 3, a, r, g, b)
    end
end

local function renderRendezvousRoutes(map)
    local WL = DTCommon and DTCommon.WorldLocation or nil
    if not WL then return end
    local service = DTCommon and DTCommon.TraderService or nil
    local drawn = {}

    -- 1. Draw live rendezvous path lines from active tracked routes
    for traderID, rv in pairs(WL.ActiveRendezvous or {}) do
        local tx, ty = tonumber(rv.fromX), tonumber(rv.fromY)
        local dx, dy = tonumber(rv.targetX), tonumber(rv.targetY)
        -- Refresh live trader position from CoreClient actor projection if available
        if rv.actorID and CoreClient and type(CoreClient.GetActor) == "function" then
            local proj = CoreClient.GetActor(rv.actorID)
            if type(proj) == "table" and type(proj.position) == "table" then
                tx = tonumber(proj.position.x) or tx
                ty = tonumber(proj.position.y) or ty
            end
        end
        if tx and ty and dx and dy then
            local ux1 = map.mapAPI:worldToUIX(tx, ty)
            local uy1 = map.mapAPI:worldToUIY(tx, ty)
            local ux2 = map.mapAPI:worldToUIX(dx, dy)
            local uy2 = map.mapAPI:worldToUIY(dx, dy)
            if ux1 and uy1 and ux2 and uy2 then
                drawDashedPath(map, ux1, uy1, ux2, uy2, 0.25, 0.90, 0.55, 0.90)
                if map.drawRect then
                    map:drawRect(ux1 - 4, uy1 - 4, 8, 8, 0.95, 0.95, 0.72, 0.20)
                    map:drawRect(ux2 - 5, uy2 - 5, 10, 10, 0.95, 0.25, 0.90, 0.55)
                end
                if map.drawTextCentre then
                    local rem = math.floor(math.sqrt((dx - tx) * (dx - tx) + (dy - ty) * (dy - ty)))
                    local lbl = tostring(rv.name or "Trader") .. " (En route ~" .. tostring(rem) .. "m)"
                    map:drawTextCentre(lbl, ux2, uy2 + 8, 0.25, 0.95, 0.60, 0.95, UIFont and UIFont.Small or nil)
                end
                drawn[traderID] = true
            end
        end
    end

    -- 2. Also draw any server-synced ca.route targets not yet in ActiveRendezvous
    if service and type(service.ForEach) == "function" then
        service.ForEach(function(traderID, rec)
            if drawn[traderID] then return end
            local ca = type(rec) == "table" and rec.ca or nil
            local route = ca and type(ca.route) == "table" and ca.route or nil
            local target = route and (route.target or route.destination) or nil
            local dx = type(target) == "table" and tonumber(target.x) or nil
            local dy = type(target) == "table" and tonumber(target.y) or nil
            if not (dx and dy) then return end
            local pos = ca.position
            if ca.actorID and CoreClient and type(CoreClient.GetActor) == "function" then
                local proj = CoreClient.GetActor(ca.actorID)
                if type(proj) == "table" and type(proj.position) == "table" then
                    pos = proj.position
                end
            end
            local tx = type(pos) == "table" and tonumber(pos.x) or nil
            local ty = type(pos) == "table" and tonumber(pos.y) or nil
            if tx and ty then
                local ux1 = map.mapAPI:worldToUIX(tx, ty)
                local uy1 = map.mapAPI:worldToUIY(tx, ty)
                local ux2 = map.mapAPI:worldToUIX(dx, dy)
                local uy2 = map.mapAPI:worldToUIY(dx, dy)
                if ux1 and uy1 and ux2 and uy2 then
                    drawDashedPath(map, ux1, uy1, ux2, uy2, 0.25, 0.90, 0.55, 0.85)
                    if map.drawRect then
                        map:drawRect(ux2 - 4, uy2 - 4, 8, 8, 0.90, 0.25, 0.90, 0.55)
                    end
                end
            end
        end)
    end

    -- 3. Draw location pings from "Where are you right now?" radio callouts
    for traderID, ping in pairs(WL.LocationPings or {}) do
        if not drawn[traderID] and ping.x and ping.y then
            local ux = map.mapAPI:worldToUIX(ping.x, ping.y)
            local uy = map.mapAPI:worldToUIY(ping.x, ping.y)
            if ux and uy then
                local r = ping.precise and 6 or 12
                if map.drawRect then
                    map:drawRect(ux - r, uy - r, r * 2, r * 2, ping.precise and 0.45 or 0.22, 0.95, 0.78, 0.25)
                end
                if map.drawTextCentre and ping.label then
                    map:drawTextCentre(ping.label, ux, uy + r + 2, 0.98, 0.85, 0.35, 0.90, UIFont and UIFont.Small or nil)
                end
            end
        end
    end
end

function WorldMap.Render(map)
    if not WorldMap.Enabled or not map or not map.mapAPI then return end
    renderRendezvousRoutes(map)
    local markers = WorldMap.GetDiscoveryMarkers(false)
    for _, marker in ipairs(markers) do
        local x = marker.position and tonumber(marker.position.x)
        local y = marker.position and tonumber(marker.position.y)
        if x and y then
            local uiX = map.mapAPI:worldToUIX(x, y)
            local uiY = map.mapAPI:worldToUIY(x, y)
            if uiX and uiY then
                local size = marker.size or WorldMap.MarkerSize
                local color = marker.color
                    or { r = 1, g = 1, b = 1, a = 1 }
                local labelY = uiY + size / 2 + 2
                local bannerInfo = marker.banner
                if bannerInfo and BannerRenderer and BannerRenderer.DrawBanner then
                    local bw, bh = 18, 26
                    BannerRenderer.DrawBanner(
                        map,
                        bannerInfo.banner,
                        uiX - bw / 2,
                        uiY - bh / 2,
                        bw,
                        bh,
                        {
                            alpha = color.a or 1,
                            accentColor = bannerInfo.accentColor or color,
                            fallbackGlyph = bannerInfo.glyph,
                            useBannerBackground = true,
                        }
                    )
                    labelY = uiY + bh / 2 + 4
                elseif map.drawRect then
                    map:drawRect(
                        uiX - size / 2,
                        uiY - size / 2,
                        size,
                        size,
                        color.a or 1,
                        color.r or 1,
                        color.g or 1,
                        color.b or 1
                    )
                end
                if map.drawTextCentre and marker.label then
                    map:drawTextCentre(
                        marker.label,
                        uiX,
                        labelY,
                        color.r or 1,
                        color.g or 1,
                        color.b or 1,
                        color.a or 1,
                        UIFont and UIFont.Small or nil
                    )
                end
            end
        end
    end
end

MapHost.Overlays.Register("DynamicTrading:DTAbstractDiscovery", {
    order = 80,
    render = WorldMap.Render,
    enabled = function() return WorldMap.Enabled end,
    owner = "DynamicTrading",
})

return WorldMap
