if DTAbstract and DTAbstract.Enabled == false then return end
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

local function drawTerritoryCircle(map, cx, cy, uiRadius, r, g, b, a)
    if not map or not map.javaObject or not map.javaObject.DrawLine then return end
    local segments = 28
    local step = (math.pi * 2) / segments
    local prevX = cx + uiRadius
    local prevY = cy
    for i = 1, segments do
        local ang = step * i
        local nx = cx + math.cos(ang) * uiRadius
        local ny = cy + math.sin(ang) * uiRadius
        map.javaObject:DrawLine(nil, prevX, prevY, nx, ny, 1, r, g, b, a)
        prevX, prevY = nx, ny
    end
end

local function syncDiscoveredSettlementPins(markers)
    local tracking = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if not tracking or type(tracking.Pin) ~= "function" then return end
    for i = 1, #(markers or {}) do
        local m = markers[i]
        if m and m.kind == "settlement" and m.rawDebug ~= true
            and type(m.position) == "table" and tonumber(m.position.x) and tonumber(m.position.y)
        then
            local pinID = "dt:settlement:" .. tostring(m.id or m.entityID or "")
            if pinID ~= "dt:settlement:" and not tracking.IsPinned(pinID) then
                tracking.Pin({
                    id = pinID,
                    kind = "waypoint",
                    category = "settlement",
                    pinnedBy = "auto_settlement",
                    label = tostring(m.label or m.name or m.id),
                    status = "KNOWN SETTLEMENT",
                    x = tonumber(m.position.x),
                    y = tonumber(m.position.y),
                    z = tonumber(m.position.z) or 0,
                    color = { r = 0.36, g = 0.80, b = 1.00, a = 1.0 },
                    meta = { requiresRadio = false, markerIcon = "tent.png" },
                })
            end
        end
    end
end

function WorldMap.Render(map)
    if not WorldMap.Enabled or not map or not map.mapAPI then return end
    local display = PsychopatzCore and PsychopatzCore.MapDisplaySettings or nil
    local debugOn = CoreClient and type(CoreClient.IsDebugPresentationEnabled) == "function"
        and CoreClient.IsDebugPresentationEnabled() == true
    if (not debugOn) and display and type(display.AreSettlementsVisible) == "function"
        and display.AreSettlementsVisible() == false
    then
        return
    end
    local markers = WorldMap.GetDiscoveryMarkers(false)
    syncDiscoveredSettlementPins(markers)
    local dotTex = getTexture and getTexture("media/ui/circle.png") or nil

    -- Index settlement positions so stationary 'Unknown group' markers sitting
    -- on top of a settlement do not smash their labels into the settlement banner.
    local settlementCoords = {}
    for _, marker in ipairs(markers) do
        if marker.kind == "settlement" and marker.position
            and tonumber(marker.position.x) and tonumber(marker.position.y)
        then
            settlementCoords[#settlementCoords + 1] = {
                x = tonumber(marker.position.x),
                y = tonumber(marker.position.y),
            }
        end
    end

    local function overlapsSettlement(mx, my)
        for i = 1, #settlementCoords do
            local dx = mx - settlementCoords[i].x
            local dy = my - settlementCoords[i].y
            if (dx * dx + dy * dy) <= (36 * 36) then
                return true
            end
        end
        return false
    end

    for _, marker in ipairs(markers) do
        local x = marker.position and tonumber(marker.position.x)
        local y = marker.position and tonumber(marker.position.y)
        if x and y then
            local skipOverlap = (marker.kind == "group") and overlapsSettlement(x, y)
            if not skipOverlap then
                local uiX = map.mapAPI:worldToUIX(x, y)
                local uiY = map.mapAPI:worldToUIY(x, y)
                if uiX and uiY then
                    local color = marker.color or { r = 0.36, g = 0.80, b = 1.00, a = 1 }
                    if marker.kind == "settlement" and BannerRenderer and BannerRenderer.DrawMapSettlementMarker then
                        local bannerInfo = marker.banner
                        local isUnknown = (marker.factionKnown ~= true) and (bannerInfo == nil)
                        local accent = (bannerInfo and bannerInfo.accentColor) or color
                        BannerRenderer.DrawMapSettlementMarker(map, uiX, uiY, {
                            banner = bannerInfo and bannerInfo.banner or nil,
                            unknown = isUnknown,
                            label = marker.label,
                            subtitle = marker.rawDebug and "DEBUG SITE" or (marker.approximate and "RUMORED" or nil),
                            color = accent,
                            fallbackGlyph = bannerInfo and bannerInfo.glyph or (isUnknown and "?" or "S"),
                            territoryRadius = 65,
                            worldX = x,
                            worldY = y,
                            alpha = color.a or 1,
                        })
                    else
                        local size = marker.size or WorldMap.MarkerSize
                        local labelY = uiY + size / 2 + 3
                        local bannerInfo = marker.banner
                        if bannerInfo and BannerRenderer and BannerRenderer.DrawBanner then
                            local bw, bh = 18, 24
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
                        elseif dotTex and map.drawTextureScaledAspect then
                            local half = size / 2
                            map:drawTextureScaledAspect(dotTex, uiX - half - 1.5, uiY - half - 1.5,
                                size + 3, size + 3, 0.92, 0.05, 0.05, 0.05)
                            map:drawTextureScaledAspect(dotTex, uiX - half, uiY - half,
                                size, size, color.a or 1, color.r or 1, color.g or 1, color.b or 1)
                        elseif map.drawRect then
                            map:drawRect(
                                uiX - size / 2, uiY - size / 2, size, size,
                                color.a or 1, color.r or 1, color.g or 1, color.b or 1
                            )
                        end
                        if map.drawTextCentre and marker.label then
                            map:drawTextCentre(
                                marker.label, uiX, labelY,
                                color.r or 1, color.g or 1, color.b or 1, color.a or 1,
                                UIFont and UIFont.Small or nil
                            )
                        end
                    end
                end
            end
        end
    end
end

MapHost.Overlays.Register("DynamicTrading:DTAbstractDiscovery", {
    order = 86,
    render = WorldMap.Render,
    enabled = function() return WorldMap.Enabled end,
    owner = "DynamicTrading",
})

return WorldMap
