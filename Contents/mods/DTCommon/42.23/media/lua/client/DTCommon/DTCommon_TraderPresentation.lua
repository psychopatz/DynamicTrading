-- Read-only client view of DynamicTrading commercial trader bindings.
--
-- Canonical actor/world presentation is owned by PsychopatzCore SurvivorWorld.
-- This module intentionally exposes only trader records and commercial provider
-- metadata for adopter UI surfaces.

DTCommon = DTCommon or {}
DTCommon.TraderPresentation = DTCommon.TraderPresentation or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Presentation = DTCommon.TraderPresentation

local function compareRowByTraderID(left, right)
    return tostring(left.traderID) < tostring(right.traderID)
end

local function compareRosterEntry(left, right)
    if left.traderID == right.traderID then
        if left.isLeader ~= right.isLeader then
            return left.isLeader == true
        end
        return left.actorID < right.actorID
    end
    return left.traderID < right.traderID
end

Presentation.RECORD_CACHE_SECONDS = 2
Presentation.RecordCache = Presentation.RecordCache or {
    at = -1,
    revision = -1,
    rows = {},
}
Presentation.VIEW_CACHE_SECONDS = 0.5
Presentation.ViewCache = Presentation.ViewCache or {
    at = -1,
    revision = -1,
    rows = {},
    byActor = {},
}
Presentation.ViewCache.rows = Presentation.ViewCache.rows or {}
Presentation.ViewCache.byActor = Presentation.ViewCache.byActor or {}

local function wallSeconds()
    if getTimeInMillis then
        local value = tonumber(getTimeInMillis())
        if value then return value / 1000 end
    end
    return 0
end

local function commercialRevision()
    local storage = DTCommon and DTCommon.Storage or nil
    if not storage or type(storage.GetData) ~= "function" then
        return -1
    end
    local ok, data = pcall(storage.GetData)
    if not ok or type(data) ~= "table" then return -1 end
    return math.max(0, math.floor(tonumber(data.r) or 0))
end

function Presentation.InvalidateRecordCache()
    Presentation.RecordCache.at = -1
    Presentation.RecordCache.revision = -1
    Presentation.RecordCache.rows = {}
    Presentation.ViewCache.at = -1
    Presentation.ViewCache.revision = -1
    Presentation.ViewCache.rows = {}
    Presentation.ViewCache.byActor = {}
end

local function listTraderRecords(force, now)
    local cache = Presentation.RecordCache
    now = tonumber(now) or wallSeconds()
    local revision = commercialRevision()
    local expired = cache.at < 0
        or (now > 0
            and (now - cache.at)
                >= Presentation.RECORD_CACHE_SECONDS)

    if force == true
        or revision ~= cache.revision
        or expired
    then
        local rows = {}
        local service = DTCommon and DTCommon.TraderService or nil
        if service and type(service.ForEach) == "function" then
            service.ForEach(function(traderID, record)
                local ca = record and record.ca or nil
                local actorID = ca
                    and (ca.actorID)
                    or nil
                if actorID then
                    rows[#rows + 1] = {
                        traderID = traderID,
                        record = record,
                        actorID = actorID,
                        provider = ca.provider,
                        providerState = ca.providerState,
                    }
                end
            end)
        end
        PC_Util.sort(rows, compareRowByTraderID)
        cache.rows = rows
        cache.at = now
        cache.revision = revision
    end
    return cache.rows
end

if type(Presentation.ListTraderRecords) ~= "function" then
    Presentation.ListTraderRecords = listTraderRecords
end

local CoreClient
local function coreClient()
    if CoreClient == false then return nil end
    if CoreClient then return CoreClient end
    local ok, value = pcall(
        require,
        "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
    )
    if not ok or type(value) ~= "table" then
        CoreClient = false
        return nil
    end
    CoreClient = value
    return CoreClient
end
local FactionPresentation
do
    local ok, value = pcall(
        require,
        "PsychopatzCore/Actors/PsychopatzActorFactionPresentation"
    )
    if ok then FactionPresentation = value end
end

local TRADER_COLOR = {
    r = 0.95, g = 0.75, b = 0.15, a = 1,
}

-- Single knowledge-gated public name resolver shared by Radio OS, Contacts,
-- Nearby Discovery notifications, Squad Stage nameplates, and Conversations.
-- Strictly uses PsychopatzCore.ActorKnowledgeClient (actual introductions /
-- disclosures) — never trusts raw record.n OR SurvivorWorldClient's
-- discovery.phase >= 3 shortcut (which leaks names just for spotting a group).
function Presentation.ResolvePublicName(traderID, actorID, record, options)
    options = type(options) == "table" and options or {}
    local fallback = tostring(options.fallback or "Stranger")
    local ca = type(record) == "table" and record.ca or nil
    actorID = actorID or (ca and ca.actorID) or nil
    if actorID ~= nil then actorID = tostring(actorID) end
    if not actorID or actorID == "" then
        return fallback, false
    end

    local provider = tostring(options.provider or (ca and ca.provider) or "Core")
    local knowledge = nil

    -- 1. Check live client ActorKnowledge store (actual introductions/disclosures).
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.Get) == "function" then
        local ok, snap = pcall(akClient.Get, actorID)
        if ok and type(snap) == "table" then
            knowledge = snap
        elseif type(akClient.Request) == "function" then
            -- Proactively hydrate missing knowledge after restart/re-enter range
            -- so nearby toast cards resolve from "Unknown Trader" automatically.
            pcall(akClient.Request, actorID)
        end
    end

    -- 2. For non-DTAbstract providers, fall back to SurvivorWorldClient provider adapter.
    if not knowledge and provider ~= "DTAbstract" then
        local client = coreClient()
        if client and type(client.GetActorKnowledge) == "function" then
            local ok, snap = pcall(client.GetActorKnowledge, actorID, { provider = provider })
            if ok and type(snap) == "table" and snap.discoveryPhase == nil then
                knowledge = snap
            end
        end
    end

    local baseName = fallback
    local nameKnown = false
    if type(knowledge) == "table" then
        if knowledge.nameKnown == true and type(knowledge.knownName) == "string"
            and knowledge.knownName ~= ""
        then
            baseName = knowledge.knownName
            nameKnown = true
        elseif knowledge.nicknameKnown == true and type(knowledge.knownNickname) == "string"
            and knowledge.knownNickname ~= ""
        then
            baseName = knowledge.knownNickname
            nameKnown = true
        end
        if options.includeRole == true and knowledge.roleKnown == true then
            local roleLabel = (type(knowledge.knownRoleLabel) == "string" and knowledge.knownRoleLabel ~= "")
                and knowledge.knownRoleLabel or nil
            if roleLabel then
                return baseName .. " | " .. roleLabel, nameKnown
            end
            local archLabel = options.archetypeLabel
            if archLabel and archLabel ~= "" then
                return baseName .. " (" .. tostring(archLabel) .. ")", nameKnown
            end
        end
    end
    return baseName, nameKnown
end

function Presentation.ResolvePublicRole(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil, false end
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.Get) == "function" then
        local ok, snap = pcall(akClient.Get, actorID)
        if ok and type(snap) == "table" and snap.roleKnown == true then
            return snap.knownRoleID, snap.knownRoleLabel, true
        end
    end
    return nil, nil, false
end

function Presentation.FormatPublicLabel(traderID, actorID, record, options)
    local opts = {}
    if type(options) == "table" then
        for k, v in pairs(options) do opts[k] = v end
    end
    opts.fallback = opts.fallback or "Stranger"
    opts.includeRole = true
    return Presentation.ResolvePublicName(traderID, actorID, record, opts)
end

local function actorIndex()
    local output = {}
    local client = coreClient()
    local entries = client and client.ListActors
        and client.ListActors(false) or {}
    for _, entry in ipairs(entries) do
        if entry and entry.actorID then
            output[tostring(entry.actorID)] = entry
        end
    end
    return output
end

local function factionFor(entry, ca)
    local source = entry and entry.factionPresentation
    if type(source) == "table" then return source end
    if FactionPresentation and FactionPresentation.Build then
        return FactionPresentation.Build({
            factionID = entry and entry.factionID
                or ca and ca.factionID,
            factionName = entry and entry.factionName
                or ca and ca.factionName,
            factionArchetypeID = entry and entry.factionArchetypeID
                or ca and ca.factionArchetypeID,
            factionPresentation = ca and ca.factionPresentation,
        })
    end
    return nil
end

local function appendUnique(output, seen, value)
    value = tostring(value or "")
    if value == "" or seen[value] then return end
    seen[value] = true
    output[#output + 1] = value
end

local function actorIDsForRecord(row, record, ca)
    local output = {}
    local seen = {}
    local leaderID = row and row.actorID or ca and ca.actorID
    appendUnique(output, seen, leaderID)
    if type(record and record.m) == "table" then
        for _, memberID in ipairs(record.m) do
            appendUnique(output, seen, memberID)
        end
    end
    return output
end

local function roleAllowsTrade(role)
    role = string.lower(tostring(role or "trader"))
    return role == "trader" or role == "merchant"
end

local function commercialLabel(traderID, record, ca, journey, actorID, isLeader)
    local label = Presentation.ResolvePublicName(traderID, actorID, record, {
        fallback = isLeader ~= false and "Unknown Trader" or "Stranger",
        includeRole = true,
        provider = ca and ca.provider or nil,
    })
    local route = ca and ca.route or nil
    if type(route) == "table" and route.waiting == true then
        return label .. " [WAITING]"
    end
    local active = journey and (
        journey.state == "en_route"
            or journey.state == "planned"
            or journey.state == "waiting"
    )
    local directory = DTCommon.SettlementDirectory
    if active and ca and ca.destinationSettlementID then
        local destination = directory
            and directory.Get
            and directory.Get(ca.destinationSettlementID)
            or nil
        label = label .. " -> " .. tostring(
            destination and destination.name
                or ca.destinationSettlementID
        )
    elseif ca and ca.currentSettlementID then
        local current = directory
            and directory.Get
            and directory.Get(ca.currentSettlementID)
            or nil
        label = label .. " [" .. tostring(
            current and current.name or ca.currentSettlementID
        ) .. "]"
    end
    return label
end

function Presentation.ListTraderViews(force, now)
    now = tonumber(now) or wallSeconds()
    local records = Presentation.ListTraderRecords(force, now)
    local cache = Presentation.ViewCache
    local revision = Presentation.RecordCache.revision
    local expired = cache.at < 0
        or (now > 0
            and (now - cache.at)
                >= Presentation.VIEW_CACHE_SECONDS)
    if force ~= true
        and cache.revision == revision
        and not expired
    then
        return cache.rows
    end

    local actors = actorIndex()
    local output = {}
    for _, row in ipairs(records) do
        local record = row.record or {}
        local ca = record.ca or {}
        local client = coreClient()
        for _, boundActorID in ipairs(actorIDsForRecord(
            row, record, ca
        )) do
            local actor = actors[tostring(boundActorID or "")]
            if not actor and client and client.GetActor and boundActorID then
                actor = client.GetActor(boundActorID)
            end
            local faction = factionFor(actor, ca)
            if actor then
                local role = actor.role or ca.role or "trader"
                local isLeader = tostring(boundActorID)
                    == tostring(row.actorID or ca.actorID or "")
                local publicBaseName = Presentation.ResolvePublicName(row.traderID, boundActorID, record, {
                    fallback = isLeader and "Unknown Trader" or "Stranger",
                    includeRole = false,
                    provider = row.provider or ca.provider,
                })
                local publicLabel = isLeader
                    and commercialLabel(
                        row.traderID,
                        record,
                        ca,
                        actor.journey,
                        boundActorID,
                        true
                    )
                    or Presentation.ResolvePublicName(row.traderID, boundActorID, record, {
                        fallback = "Stranger",
                        includeRole = true,
                        provider = row.provider or ca.provider,
                    })
                output[#output + 1] = {
                    traderID = tostring(row.traderID),
                    actorID = tostring(boundActorID),
                    isLeader = isLeader,
                    provider = row.provider or ca.provider,
                    providerState = row.providerState or ca.providerState
                        or actor.providerState,
                    name = tostring(publicBaseName),
                    label = tostring(publicLabel),
                    record = record,
                    commercial = ca,
                    actor = actor,
                    position = actor.position,
                    canonicalPosition = actor.canonicalPosition
                        or actor.position,
                    journey = actor.journey,
                    route = actor.journey and actor.journey.route or nil,
                    portrait = actor.portrait,
                    portraitSpec = client
                        and client.GetPortraitSpec
                        and client.GetPortraitSpec(actor)
                        or nil,
                    factionID = actor.factionID or ca.factionID,
                    factionName = actor.factionName or ca.factionName,
                    factionPresentation = faction,
                    communityID = actor.communityID or ca.communityID,
                    role = role,
                    seen = ca.seen == true or record.seen == true,
                    talkAvailable = ca.talkAvailable ~= false,
                    tradeAvailable = isLeader
                        and ca.tradeAvailable ~= false
                        and roleAllowsTrade(role),
                    debug = {
                        bodyID = actor.bodyID,
                        sourceID = actor.sourceID,
                        provider = row.provider or ca.provider,
                        providerState = row.providerState
                            or ca.providerState or actor.providerState,
                    },
                }
            end
        end
    end
    PC_Util.sort(output, compareRosterEntry)
    local byActor = {}
    for _, row in ipairs(output) do
        if not byActor[row.actorID] then
            byActor[row.actorID] = row
        end
    end
    cache.at = now
    cache.revision = revision
    cache.rows = output
    cache.byActor = byActor
    return output
end

function Presentation.GetTraderView(traderID, force, now)
    traderID = tostring(traderID or "")
    for _, row in ipairs(Presentation.ListTraderViews(force, now)) do
        if row.traderID == traderID then return row end
    end
    return nil, "trader_not_found"
end

function Presentation.GetTraderViewForActor(actorID, force, now)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, "actor_required" end
    for _, row in ipairs(Presentation.ListTraderViews(force, now)) do
        if row.actorID == actorID then return row end
    end
    return nil, "trader_not_found"
end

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
            r = 1,
            g = 0.85,
            b = 0.2,
            a = 1,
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
        -- Provider identity is not a presence state.  Core is authoritative;
        -- leave the field absent if the canonical projection is not ready so
        -- the map cannot render a provider name as UNKNOWN presence.
        presence = view.providerState,
        provider = view.provider,
        providerState = view.providerState,
        communityID = view.communityID,
        factionBadge = style.badge,
        actorIcon = style.icon,
    }
    return style
end

local actorMapOK, ActorMap = pcall(
    require,
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldActorMap"
)
if actorMapOK and ActorMap
    and type(ActorMap.RegisterDecorator) == "function"
then
    ActorMap.RegisterDecorator("DynamicTrading:Trader", {
        priority = 100,
        decorate = decorateTrader,
    })
end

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

local function resolveLiveOrAbstractTraderPos(view, actorID)
    local rec = view and view.record or nil
    local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or nil
    local npcID = tostring((rec and (rec.p or rec.l or rec.npcID)) or (ca and ca.npcID) or actorID or "")

    -- 1. Physically spawned live body (ProjectHoomans / DTLive materialized NPC)
    local pncReg = PNC and PNC.Registry or nil
    if npcID ~= "" and pncReg then
        if type(pncReg.GetLiveZombie) == "function" then
            local okB, body = pcall(pncReg.GetLiveZombie, npcID)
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
    end

    -- 2. Replicated live/abstract MP client snapshot (ProjectHoomans Dedicated MP)
    local snaps = PNC and PNC.Network and PNC.Network.ClientState
        and (PNC.Network.ClientState.npcSnapshots or PNC.Network.ClientState.snapshots) or nil
    if npcID ~= "" and type(snaps) == "table" and type(snaps[npcID]) == "table" then
        local snap = snaps[npcID]
        if tonumber(snap.x) ~= nil and tonumber(snap.y) ~= nil then
            local pres = tostring(snap.presenceState or (snap.materialized and "live" or "abstract"))
            return tonumber(snap.x), tonumber(snap.y), tonumber(snap.z) or 0, pres, npcID
        end
    end

    -- 3. Unloaded / abstract PNC.AbstractGroups caravan position (DTLive traveling abstractly)
    local factionID = rec and rec.g or (ca and ca.factionID) or nil
    local absGroups = PNC and PNC.AbstractGroups or nil
    if factionID and absGroups and type(absGroups.FindByFactionID) == "function" then
        local okG, grp = pcall(absGroups.FindByFactionID, factionID)
        local loc = okG and type(grp) == "table" and grp.location or nil
        if type(loc) == "table" and tonumber(loc.x) ~= nil and tonumber(loc.y) ~= nil then
            return tonumber(loc.x), tonumber(loc.y), tonumber(loc.z) or 0, "abstract", npcID
        end
    end

    -- 4. Unloaded PNC.Registry record coordinates
    if npcID ~= "" and pncReg and type(pncReg.Get) == "function" then
        local okR, pRec = pcall(pncReg.Get, npcID)
        if okR and type(pRec) == "table" and tonumber(pRec.x) ~= nil and tonumber(pRec.y) ~= nil then
            return tonumber(pRec.x), tonumber(pRec.y), tonumber(pRec.z) or 0, "abstract", npcID
        end
    end

    -- 5. Core SurvivorWorld time-projected position (DTAbstract & Core journeys)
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

local pncPortraitResolved = false
local pncPortraitMod = nil
local function getPNCPortraitSpec()
    if not pncPortraitResolved then
        pncPortraitResolved = true
        if PNC ~= nil then
            local okPNC, loaded = pcall(require, "PNC/UI/PNC_ClientPortraitSpec")
            if okPNC and type(loaded) == "table" and type(loaded.Build) == "function" then
                pncPortraitMod = loaded
            end
        end
    end
    return pncPortraitMod
end

local trackingOK, MapTracking = pcall(require, "PsychopatzCore/World/PsychopatzMapTracking")
if trackingOK and type(MapTracking) == "table"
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
            local pncPortrait = getPNCPortraitSpec()
            if pncPortrait and npcID ~= "" then
                local okSpec, built = pcall(pncPortrait.Build, { id = npcID, actorID = actorID }, {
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
                x = tx,
                y = ty,
                z = tz,
                presence = presence,
                portraitSpec = portraitSpec,
            }
        end,
    })
end

-- Self-healing client pin sync: ensures any active rendezvous trader (en route
-- or waiting) is always pinned on Core MapTracking across restarts/reloads,
-- even on saves created before MapTracking persistence existed.
function Presentation.ReconcileActiveRendezvousPins()
    if not (trackingOK and type(MapTracking) == "table" and type(MapTracking.Pin) == "function") then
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

return Presentation
