-- Owner: DTCommon.TraderPresentation
-- Responsibility: World map actor decorator, live/abstract position & portrait metadata provider, and rendezvous pin reconciliation.
-- Public API: Attach(Presentation, helpers) attaches ReconcileActiveRendezvousPins and registers ActorMap & MapTracking hooks.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Module = {}

local function traderStatusLabel(record)
    if type(record) ~= "table" then return "READY" end
    local ca = type(record.ca) == "table" and record.ca or nil
    local route = ca and ca.route or nil
    if type(route) == "table" then
        if route.waiting == true then return "WAITING" end
        if route.active == true or route.target ~= nil or route.destination ~= nil then
            return "EN ROUTE"
        end
    end
    local life = tostring(ca and ca.lifecycleState or "")
    if life == "waiting" then return "WAITING" end
    if life == "traveling" then return "EN ROUTE" end
    if tostring(record.s or "") == tostring(DTCommon.STATUS_AWAY or "AWAY") then
        return "AWAY"
    end
    return "READY"
end

local function discoveredTraderFrequencyKhz(traderID)
    local radio = DTCommon and DTCommon.RadioOS or nil
    if not radio or type(radio.GetFrequencyKhz) ~= "function" then return nil end
    local freqKhz = radio.GetFrequencyKhz(traderID)
    if not tonumber(freqKhz) or tonumber(freqKhz) <= 0 then return nil end
    local discovered = false
    local player = (type(getSpecificPlayer) == "function" and getSpecificPlayer(0))
        or (type(getPlayer) == "function" and getPlayer()) or nil
    local radioOS = PsychopatzCore and PsychopatzCore.RadioOS or nil
    local signals = radioOS and radioOS.Signals or nil
    if signals and type(signals.IsIdentified) == "function" and player then
        local ok, yes = pcall(signals.IsIdentified, player, { id = "dt:trader:" .. tostring(traderID) })
        if ok and yes == true then discovered = true end
    end
    if not discovered then
        local disc = DTAbstract and DTAbstract.NearbyDiscovery or nil
        if disc and type(disc.IsDiscovered) == "function" then
            local ok, yes = pcall(disc.IsDiscovered, traderID)
            if ok and yes == true then discovered = true end
        end
    end
    return discovered and tonumber(freqKhz) or nil
end

local phPortraitResolved = false
local phPortraitMod = nil
local function getPHPortraitSpec()
    if not phPortraitResolved then
        phPortraitResolved = true
        if PH ~= nil then
            local loaded = PC_Util.optionalRequire("PH/UI/PH_ClientPortraitSpec")
            if type(loaded) == "table" and type(loaded.Build) == "function" then
                phPortraitMod = loaded
            end
        end
    end
    return phPortraitMod
end

function Module.Attach(Presentation, helpers)
    local coreClient = helpers.coreClient
    local TRADER_COLOR = helpers.TRADER_COLOR

    local function decorateTrader(entry, style)
        local actorID = tostring(entry and entry.actorID or "")
        Presentation.ListTraderViews(false)
        local view = Presentation.ViewCache.byActor[actorID]
        if not view then return style end
        local isMerchant = view.isLeader == true or view.tradeAvailable == true
        if isMerchant then
            style.label = view.label
            style.color = TRADER_COLOR
            style.size = math.max(10, tonumber(style.size) or 10)
            style.icon = {
                id = DTCommon.TRADER_NAMESPACE or "DT.trader",
                glyph = "T",
                r = 1, g = 0.85, b = 0.2, a = 1,
            }
        end
        local faction = view.factionPresentation
        if type(faction) == "table" then
            local badge = faction.badge or faction
            style.badge = {
                factionID = faction.factionID or view.factionID,
                glyph = badge.glyph or faction.glyph or "F",
                r = badge.color and badge.color.r or 1,
                g = badge.color and badge.color.g or 1,
                b = badge.color and badge.color.b or 1,
                a = badge.color and badge.color.a or 1,
            }
        end
        if isMerchant then
            style.subtitle = tostring(view.provider or "DynamicTrading")
        end
        style.hoverMetadata = {
            traderID = view.traderID,
            tradeAvailable = view.tradeAvailable == true,
            isLeader = view.isLeader == true,
            name = view.name,
            displayName = view.name,
            factionID = view.factionID,
            factionName = view.factionName,
            factionRole = view.role or "trader",
            role = view.role or "trader",
            -- Provider identity is not a presence state; Core is authoritative.
            presence = view.providerState,
            provider = view.provider,
            providerState = view.providerState,
            communityID = view.communityID,
            factionBadge = style.badge,
            actorIcon = style.icon,
        }
        return style
    end

    local function registerActorMapDecorator()
        local ActorMap = PsychopatzCore and PsychopatzCore.SurvivorWorldActorMap or nil
        if not ActorMap then
            local pkg = rawget(_G, "package")
            local hasMapModule = type(pkg) == "table" and (
                (type(pkg.loaded) == "table" and (
                    pkg.loaded["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldActorMap"] ~= nil
                    or pkg.loaded["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"] ~= nil
                ))
                or (type(pkg.preload) == "table" and (
                    pkg.preload["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldActorMap"] ~= nil
                    or pkg.preload["PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"] ~= nil
                ))
            )
            if ISWorldMap ~= nil or Events ~= nil
                or (PsychopatzCore and PsychopatzCore.SurvivorWorldClient ~= nil)
                or hasMapModule
            then
                ActorMap = PC_Util.optionalRequire(
                    "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldActorMap"
                )
            end
        end
        if type(ActorMap) == "table" and type(ActorMap.RegisterDecorator) == "function" then
            ActorMap.RegisterDecorator("DynamicTrading:Trader", {
                priority = 100,
                decorate = decorateTrader,
            })
        end
    end

    registerActorMapDecorator()
    if Events and Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
        Events.OnGameStart.Add(registerActorMapDecorator)
    end

    local function resolveLiveOrAbstractTraderPos(view, actorID)
        local rec = view and view.record or nil
        local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or nil
        local npcID = tostring((rec and (rec.p or rec.l or rec.npcID)) or (ca and ca.npcID) or actorID or "")

        -- 1. Physically spawned live body (ProjectHoomans / DTLive materialized NPC)
        local phReg = PH and PH.Registry or nil
        if npcID ~= "" and phReg and type(phReg.GetLiveZombie) == "function" then
            local okB, body = pcall(phReg.GetLiveZombie, npcID)
            if okB and body then
                local dead = type(body.isDead) == "function" and select(2, pcall(body.isDead, body)) == true
                if not dead and type(body.getX) == "function" and type(body.getY) == "function" then
                    local okX, bx = pcall(body.getX, body)
                    local okY, by = pcall(body.getY, body)
                    local okZ, bz = type(body.getZ) == "function" and pcall(body.getZ, body) or true, 0
                    if okX and okY and tonumber(bx) ~= nil and tonumber(by) ~= nil then
                        return tonumber(bx), tonumber(by), tonumber(bz) or 0, "live", npcID
                    end
                end
            end
        end

        -- 2. Replicated live/abstract MP client snapshot (ProjectHoomans Dedicated MP)
        local snaps = PH and PH.Network and PH.Network.ClientState
            and (PH.Network.ClientState.npcSnapshots or PH.Network.ClientState.snapshots) or nil
        if npcID ~= "" and type(snaps) == "table" and type(snaps[npcID]) == "table" then
            local snap = snaps[npcID]
            if tonumber(snap.x) ~= nil and tonumber(snap.y) ~= nil then
                local pres = tostring(snap.presenceState or (snap.materialized and "live" or "abstract"))
                return tonumber(snap.x), tonumber(snap.y), tonumber(snap.z) or 0, pres, npcID
            end
        end

        -- 3. Unloaded / abstract PH.AbstractGroups caravan position
        local factionID = rec and rec.g or (ca and ca.factionID) or nil
        local absGroups = PH and PH.AbstractGroups or nil
        if factionID and absGroups and type(absGroups.FindByFactionID) == "function" then
            local okG, grp = pcall(absGroups.FindByFactionID, factionID)
            local loc = okG and type(grp) == "table" and grp.location or nil
            if type(loc) == "table" and tonumber(loc.x) ~= nil and tonumber(loc.y) ~= nil then
                return tonumber(loc.x), tonumber(loc.y), tonumber(loc.z) or 0, "abstract", npcID
            end
        end

        -- 4. Unloaded PH.Registry record coordinates
        if npcID ~= "" and phReg and type(phReg.Get) == "function" then
            local okR, pRec = pcall(phReg.Get, npcID)
            if okR and type(pRec) == "table" and tonumber(pRec.x) ~= nil and tonumber(pRec.y) ~= nil then
                return tonumber(pRec.x), tonumber(pRec.y), tonumber(pRec.z) or 0, "abstract", npcID
            end
        end

        -- 5. Core SurvivorWorld time-projected position
        local swClient = coreClient()
        if swClient and type(swClient.GetProjectedActorPosition) == "function" then
            local okP, pos = pcall(swClient.GetProjectedActorPosition, actorID)
            if okP and type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
                return tonumber(pos.x), tonumber(pos.y), tonumber(pos.z) or 0, "abstract", npcID
            end
        end

        -- 6. Static projected record fallback
        if type(rec) == "table" and tonumber(rec.x) ~= nil and tonumber(rec.y) ~= nil then
            return tonumber(rec.x), tonumber(rec.y), tonumber(rec.z) or 0, "abstract", npcID
        end
        if type(ca) == "table" and type(ca.position) == "table"
            and tonumber(ca.position.x) ~= nil and tonumber(ca.position.y) ~= nil
        then
            return tonumber(ca.position.x), tonumber(ca.position.y), tonumber(ca.position.z) or 0, "abstract", npcID
        end
        return nil, nil, nil, "unknown", npcID
    end

    local MapTracking = PC_Util.optionalRequire("PsychopatzCore/World/PC_MapTracking")
    if type(MapTracking) == "table"
        and type(MapTracking.RegisterMetadataProvider) == "function"
    then
        MapTracking.RegisterMetadataProvider("DynamicTrading:Trader", {
            priority = 100,
            resolve = function(pin)
                if type(pin) ~= "table" or pin.kind ~= "actor" then return nil end
                local actorID = tostring(pin.actorID or pin.id or "")
                if actorID == "" then return nil end
                Presentation.ListTraderViews(false)
                local view = Presentation.ViewCache.byActor and Presentation.ViewCache.byActor[actorID] or nil
                if not view then return nil end
                local label = Presentation.ResolvePublicName(view.traderID, actorID, view.record, {
                    fallback = view.isLeader and "Unknown Trader" or "Stranger",
                    includeRole = true,
                    provider = view.provider,
                })
                local tx, ty, tz, presence, npcID = resolveLiveOrAbstractTraderPos(view, actorID)
                local portraitSpec = nil
                local phPortrait = getPHPortraitSpec()
                if phPortrait and npcID ~= "" then
                    local okSpec, built = pcall(phPortrait.Build, { id = npcID, actorID = actorID }, {
                        faceOnly = true, includeCurrentClothing = true, clothingMode = "current",
                    })
                    if okSpec and type(built) == "table" then portraitSpec = built end
                end
                return {
                    category = "trader",
                    label = label,
                    status = traderStatusLabel(view.record),
                    frequencyKhz = discoveredTraderFrequencyKhz(view.traderID),
                    color = TRADER_COLOR,
                    x = tx, y = ty, z = tz,
                    presence = presence,
                    portraitSpec = portraitSpec,
                }
            end,
        })
    end

    -- Self-healing client pin sync: ensures any active rendezvous trader (en route
    -- or waiting) is always pinned on Core MapTracking across restarts/reloads.
    function Presentation.ReconcileActiveRendezvousPins()
        if not (type(MapTracking) == "table" and type(MapTracking.Pin) == "function") then
            return 0
        end
        local service = DTCommon and DTCommon.TraderService or nil
        if not service or type(service.ForEach) ~= "function" then return 0 end
        local activeActors = {}
        local pinnedCount = 0
        service.ForEach(function(traderID, record)
            if type(record) ~= "table" then return end
            local status = tostring(record.s or "")
            if status == tostring(DTCommon.STATUS_RETIRED or "RETIRED") then return end
            local ca = type(record.ca) == "table" and record.ca or nil
            local route = ca and type(ca.route) == "table" and ca.route or nil
            if not route then return end
            local isRv = (tostring(route.kind or ca.journeyKind or "") == "rendezvous")
                and (route.active == true or route.waiting == true)
            if not isRv then return end
            local actorID = tostring(ca.actorID or record.p or record.l or "")
            if actorID == "" then return end
            activeActors[actorID] = true
            local existing = type(MapTracking.GetPin) == "function" and MapTracking.GetPin(actorID) or nil
            if not existing or existing.expiresAtHours ~= nil then
                local freq = DTCommon and DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
                    and DTCommon.RadioOS.GetFrequencyKhz(traderID) or nil
                MapTracking.Pin({
                    id = actorID,
                    kind = "actor",
                    actorID = actorID,
                    category = "trader",
                    pinnedBy = "auto_rendezvous",
                    status = traderStatusLabel(record),
                    frequencyKhz = freq,
                    x = tonumber(record.x) or (type(ca.position) == "table" and tonumber(ca.position.x)) or nil,
                    y = tonumber(record.y) or (type(ca.position) == "table" and tonumber(ca.position.y)) or nil,
                    expiresAtHours = nil,
                })
                pinnedCount = pinnedCount + 1
            end
        end)
        if type(MapTracking.ListPins) == "function" and type(MapTracking.Unpin) == "function" then
            local existingRv = MapTracking.ListPins({ pinnedBy = "auto_rendezvous" })
            for i = 1, #existingRv do
                local pin = existingRv[i]
                if pin and not activeActors[tostring(pin.id or "")] then
                    MapTracking.Unpin(pin.id, { onlyPinnedBy = "auto_rendezvous" })
                end
            end
        end
        return pinnedCount
    end

    if Events and not Presentation._rendezvousPinHooksInstalled then
        Presentation._rendezvousPinHooksInstalled = true
        local function reconcileHook()
            pcall(Presentation.ReconcileActiveRendezvousPins)
        end
        if Events.OnGameStart and type(Events.OnGameStart.Add) == "function" then
            Events.OnGameStart.Add(reconcileHook)
        end
        if Events.OnCreatePlayer and type(Events.OnCreatePlayer.Add) == "function" then
            Events.OnCreatePlayer.Add(reconcileHook)
        end
        if Events.EveryOneMinute and type(Events.EveryOneMinute.Add) == "function" then
            Events.EveryOneMinute.Add(reconcileHook)
        end
    end
end

return Module
