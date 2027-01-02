local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
if DTLive and DTLive.Enabled == false then return end

-- Owner: DTLive.TraderWorldProvider
-- Responsibility: Physical DTLive caravan provider registration, spawning, conversation holds, social escalation, and orphan reconciliation hub.
-- Public API: isAvailable, ownsRecord, spawnTrader, isConversationHeld, ReleaseConversationHold, onSocialEscalation, reconcileRecord (+ _Movement).

DTLive = DTLive or {}
DTLive.TraderWorldProvider = DTLive.TraderWorldProvider or {}

local Provider = DTLive.TraderWorldProvider
local Providers = DTCommon and DTCommon.TraderProviders
    or require "DTCommon/DTCommon_TraderProviderRegistry"
local Service = DTCommon and DTCommon.TraderService
local SWMovement = require "DTCommon/DTCommon_SurvivorWorldGroupMovement"
local Movement = require "DTLive/DTLive_TraderWorldProvider_Movement"

Provider.ID = "DTLive"
Provider.MOBILITY_INTENT = "dynamic_trading_managed"
-- Respect anti-pop-in distance (>= 250 tiles) matching Core PopulationRegistry
-- & ProjectHoomans PopulationDirector so caravans never flood the starting block.
Provider.MIN_DISTANCE = 260
Provider.MAX_DISTANCE = 520

local function authority()
    return DTCommon and DTCommon.Storage
        and type(DTCommon.Storage.IsAuthority) == "function"
        and DTCommon.Storage.IsAuthority() == true
end

local function worldAge(value)
    value = tonumber(value)
    if value ~= nil then return math.max(0, value) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return sig.GetWorldAgeHours()
    end
    local time = getGameTime and getGameTime() or nil
    if time and type(time.getWorldAgeHours) == "function" then
        return math.max(0, tonumber(time:getWorldAgeHours()) or 0)
    end
    return 0
end

local function firstPlayer()
    local corePlayers = PsychopatzCore and PsychopatzCore.Players or nil
    if corePlayers and type(corePlayers.GetFirstAuthorityPlayer) == "function" then
        local player = corePlayers.GetFirstAuthorityPlayer()
        if player then return player end
    end
    local players = getOnlinePlayers and getOnlinePlayers() or nil
    if players and type(players.size) == "function" and type(players.get) == "function" then
        for index = 0, players:size() - 1 do
            local player = players:get(index)
            if player then return player end
        end
    elseif type(players) == "table" then
        for _, player in ipairs(players) do
            if player then return player end
        end
    end
    return getPlayer and getPlayer() or nil
end

local function placementFor(player, sequence)
    local span = math.max(1, Provider.MAX_DISTANCE - Provider.MIN_DISTANCE + 1)
    local offset = Provider.MIN_DISTANCE + (tonumber(sequence) or 0) % span
    local angle = ((tonumber(sequence) or 0) * 2.399963) % (math.pi * 2)
    local bx, by, bz
    if player and type(player.getX) == "function" and type(player.getY) == "function" then
        bx = tonumber(player:getX()) or 0
        by = tonumber(player:getY()) or 0
        bz = type(player.getZ) == "function" and tonumber(player:getZ()) or 0
    else
        local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
        local anchor = readiness and type(readiness.GetAnchor) == "function" and readiness.GetAnchor() or nil
        if anchor then
            bx, by, bz = tonumber(anchor.x) or 0, tonumber(anchor.y) or 0, tonumber(anchor.z) or 0
        else
            return nil, nil, nil
        end
    end
    return math.floor(bx + math.cos(angle) * offset),
        math.floor(by + math.sin(angle) * offset),
        math.floor(bz or 0)
end

local function factionFor(record)
    local id = record and record.g or nil
    local factions = PH and PH.Factions or nil
    return id and factions and type(factions.Get) == "function"
        and factions.Get(id) or nil
end

function Provider.isAvailable()
    return authority()
        and DTLive.Caravan ~= nil
        and type(DTLive.Caravan.Spawn) == "function"
        and PH ~= nil
end

function Provider.ownsRecord(_, record)
    local faction = factionFor(record)
    local tags = faction and faction.tags or nil
    if type(tags) ~= "table"
        or tags.dynamicTrading ~= true
        or tags.mobileGroup ~= true
        or faction.status ~= "active"
    then
        return false
    end
    return true
end

function Provider.spawnTrader(spec)
    if not authority() then return nil, "server_authority_required" end
    spec = type(spec) == "table" and spec or {}
    local player = firstPlayer()
    local position = type(spec.position) == "table" and spec.position or nil
    local readiness = PsychopatzCore and PsychopatzCore.WorldReadiness or nil
    local worldAnchor = readiness and type(readiness.GetAnchor) == "function" and readiness.GetAnchor() or nil
    if not player and not position and not worldAnchor then
        return nil, "no_player"
    end
    local caravan = DTLive.Caravan
    if not caravan or type(caravan.Spawn) ~= "function" then
        return nil, "caravan_service_unavailable"
    end

    local sequence = tonumber(spec.sequence) or 1
    local traderID = spec.traderID
    if not traderID then
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        local gen = sw and sw.Generation or nil
        if not gen then
            local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/Generation/PC_SurvivorWorldGenerationCore")
            if loaded then gen = loaded end
        end
        if gen and type(gen.EntityID) == "function" then
            traderID = gen.EntityID("trader", spec.seed or sequence, "dt", sequence, spec.archetype or "trader")
        else
            traderID = "tr_gen_" .. tostring(sequence)
        end
    end
    local x, y, z = placementFor(player, sequence)
    if position and tonumber(position.x) ~= nil and tonumber(position.y) ~= nil then
        x = tonumber(position.x)
        y = tonumber(position.y)
        z = tonumber(position.z) or 0
    end
    if x == nil or y == nil then return nil, "no_player" end
    local debugSpawn = spec.debug == true
    local request, reason = caravan.Spawn(x, y, z, nil, nil, {
        debug = debugSpawn,
        presenceMode = debugSpawn and "live" or "abstract",
        traderID = traderID,
        worldManaged = true,
        mobilityIntent = Provider.MOBILITY_INTENT,
    })
    if not request or request.status ~= "spawned" then
        return nil, reason or (request and request.reason) or "caravan_spawn_failed"
    end
    return {
        traderID = request.traderID or traderID,
        actorID = request.actorID,
        factionID = request.factionID,
        record = Service and Service.GetRecord
            and Service.GetRecord(request.traderID or traderID) or nil,
    }
end

function Provider.isConversationHeld(traderID, record, _now)
    local reg = PH and PH.Registry or nil
    if not reg or type(reg.Get) ~= "function" then return false end
    local ca = type(record) == "table" and record.ca or nil
    local ids = { ca and ca.actorID, record and record.l, record and record.p, traderID }
    for i = 1, #ids do
        local id = ids[i]
        if id and tostring(id) ~= "" then
            local npcRec = reg.Get(tostring(id))
            local lease = npcRec and npcRec.runtime and npcRec.runtime.conversationLease or nil
            if type(lease) == "table" then
                local scene = PH and PH.ConversationScene or nil
                if scene and type(scene.ValidateConversationLease) == "function" and lease.token then
                    local ok, active = pcall(scene.ValidateConversationLease, npcRec, lease.player, lease.token)
                    if ok and active == true then return true end
                else
                    return true
                end
            end
        end
    end
    return false
end

function Provider.ReleaseConversationHold(traderID, record, reason, _now)
    local reg = PH and PH.Registry or nil
    local scene = PH and PH.ConversationScene or nil
    if not reg or type(reg.Get) ~= "function" then return false end
    local ca = type(record) == "table" and record.ca or nil
    local ids = { ca and ca.actorID, record and record.l, record and record.p, traderID }
    local released = false
    for i = 1, #ids do
        local id = ids[i]
        if id and tostring(id) ~= "" then
            local npcRec = reg.Get(tostring(id))
            if npcRec and npcRec.runtime and npcRec.runtime.conversationLease then
                if scene and type(scene.End) == "function" then
                    pcall(scene.End, npcRec, reason or "trader_departed")
                else
                    npcRec.runtime.conversationLease = nil
                end
                released = true
            end
        end
    end
    return released
end

function Provider.onSocialEscalation(traderID, record, player, outcome, now)
    if not authority() then return false, "server_authority_required" end
    outcome = tostring(outcome or "walk_away")
    local ca = type(record) == "table" and record.ca or nil
    local memberIDs, seen = {}, {}
    local function pushID(id)
        local s = tostring(id or "")
        if s ~= "" and not seen[s] then seen[s] = true; memberIDs[#memberIDs + 1] = s end
    end
    pushID(ca and ca.actorID)
    pushID(record and record.l)
    if type(record and record.m) == "table" then
        for i = 1, #record.m do pushID(record.m[i]) end
    end

    local reg = PH and PH.Registry or nil
    if outcome == "aggro" and reg and type(reg.Get) == "function" then
        local pKey = (PH.PlayerCharacters and type(PH.PlayerCharacters.GetEntityKey) == "function" and player)
            and PH.PlayerCharacters.GetEntityKey(player) or "player:local"
        local atHours = worldAge(now)
        local relSvc = PH and PH.Relationships or nil
        local escalated = 0
        for i = 1, #memberIDs do
            local npcRec = reg.Get(memberIDs[i])
            if type(npcRec) == "table" and npcRec.alive ~= false then
                -- Directed per-player personal hostility (STATE_ENEMY / personal_enemy_intent)
                -- so unrelated co-op players are never attacked and standing can cleanly reconcile.
                if relSvc and type(relSvc.ApplyEventMutation) == "function" then
                    pcall(relSvc.ApplyEventMutation, npcRec.id, pKey, {
                        eventID = "dt:aggro:" .. tostring(npcRec.id) .. ":" .. tostring(math.floor(atHours * 1000)),
                        worldAgeHours = atHours,
                        interactionType = "social_aggro",
                        memory = {
                            id = "dt:aggro:" .. tostring(npcRec.id) .. ":" .. tostring(math.floor(atHours * 1000)),
                            type = "social_threat",
                            aboutKey = pKey,
                            createdAt = atHours,
                            lastEvaluatedAt = atHours,
                            approvalEffect = -40,
                            respectEffect = -25,
                            moraleEffect = 0,
                            strength = 1,
                            decayPerDay = 0.05,
                            sourceKey = pKey,
                        },
                        sourceSystem = "dt_social_aggro",
                    })
                else
                    npcRec.social = type(npcRec.social) == "table" and npcRec.social or { relationships = {} }
                    npcRec.social.relationships = type(npcRec.social.relationships) == "table"
                        and npcRec.social.relationships or {}
                    local edge = type(npcRec.social.relationships[pKey]) == "table"
                        and npcRec.social.relationships[pKey] or { targetKey = pKey }
                    edge.approval = math.min(tonumber(edge.approval) or 0, -40)
                    edge.state = "enemy"
                    npcRec.social.relationships[pKey] = edge
                    if PH.RelationshipConsequences
                        and type(PH.RelationshipConsequences.OnRelationshipChanged) == "function"
                    then
                        pcall(PH.RelationshipConsequences.OnRelationshipChanged,
                            npcRec, pKey, { state = "neutral" }, edge, { eventID = "dt:aggro" })
                    end
                end
                npcRec.runtime = type(npcRec.runtime) == "table" and npcRec.runtime or {}
                if player then
                    npcRec.runtime.target = { kind = "player", player = player, worldObject = player }
                    npcRec.runtime.inCombatUntil = (PH.Core and PH.Core.Now and PH.Core.Now() or 0) + 45000
                end
                if type(reg.MarkDirty) == "function" then
                    pcall(reg.MarkDirty, npcRec, "dt_social_aggro")
                end
                escalated = escalated + 1
            end
        end
        if PH.Factions and type(PH.Factions.OnRelationshipChanged) == "function" and #memberIDs > 0 then
            local leaderRec = reg.Get(memberIDs[1])
            if leaderRec then
                pcall(PH.Factions.OnRelationshipChanged, leaderRec, pKey, {
                    state = "enemy",
                    lastEvaluatedAt = atHours,
                })
            end
        end
        return escalated > 0, "aggro"
    end

    pcall(Provider.releaseRendezvous, traderID, record, outcome)
    local world = DTCommon and DTCommon.TraderWorld or nil
    if world and type(world.SelectDestination) == "function" and type(world.BeginJourney) == "function" then
        local cur = ca and (ca.currentSettlementID or ca.homeSettlementID) or nil
        local dest = world.SelectDestination(traderID, cur, now)
        if dest and dest.settlementID then
            pcall(world.BeginJourney, traderID, dest.settlementID, { now = now })
        end
    end
    return true, "walk_away"
end

function Provider.reconcileRecord(traderID, record)
    if not authority() or type(record) ~= "table" then return true, "unchanged" end
    local retiredStatus = tostring((DTCommon and DTCommon.STATUS_RETIRED) or "RETIRED")
    local ca = type(record.ca) == "table" and record.ca or nil
    if tostring(record.s or "") == retiredStatus
        or (ca and tostring(ca.lifecycleState or "") == "retired")
    then
        return true, "unchanged"
    end

    local faction = factionFor(record)
    if type(faction) == "table" and faction.status == "active" then
        return true, "unchanged"
    end

    local actorID = tostring((ca and ca.actorID) or record.l or record.p or "")
    if actorID ~= "" then
        local swGroup = SWMovement.FindGroup(actorID)
        if type(swGroup) == "table" then return true, "unchanged" end
        local reg = PH and PH.Registry or nil
        if reg and type(reg.Get) == "function" then
            local npcRec = reg.Get(actorID)
            if type(npcRec) == "table" and npcRec.alive ~= false then return true, "unchanged" end
        end
    end

    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local swReady = sw and type(sw.GetRuntimeRegistry) == "function" and sw.GetRuntimeRegistry() ~= nil
    local phReady = PH and PH.Factions and type(PH.Factions.Get) == "function"
    if not swReady and not phReady then return true, "unchanged" end

    local lifecycle = DTCommon and DTCommon.ActorLifecycle or nil
    if actorID ~= "" and lifecycle and type(lifecycle.OnActorRetired) == "function" then
        pcall(lifecycle.OnActorRetired, actorID, { traderID = traderID, reason = "orphan_reconciled" })
    end
    record.s = retiredStatus
    record.ca = type(record.ca) == "table" and record.ca or {}
    record.ca.available = false
    record.ca.availabilityReason = "actor_retired"
    record.ca.lifecycleState = "retired"
    record.ca.providerState = "released"
    record.ca.journeyID = nil
    record.ca.journeyState = nil
    record.ca.route = nil
    if DTCommon and DTCommon.TraderWorld
        and type(DTCommon.TraderWorld.MarkProjectionDirty) == "function"
    then
        pcall(DTCommon.TraderWorld.MarkProjectionDirty)
    end
    PC_Log.Raw("[DT][WARN] retired_orphaned_trader trader=" .. tostring(traderID)
        .. " actor=" .. tostring(actorID)
        .. " faction=" .. tostring(record.g or ""))
    return true, "changed"
end

Movement.Attach(Provider, {
    authority = authority,
    worldAge = worldAge,
    factionFor = factionFor,
})

if Providers then
    Providers.Register(Provider.ID, {
        kind = "physical",
        priority = 200,
        spawnTraderPriority = 100,
        materializeTraderPriority = 300,
        isAvailable = Provider.isAvailable,
        ownsRecord = Provider.ownsRecord,
        reconcileRecord = Provider.reconcileRecord,
        spawnTrader = Provider.spawnTrader,
        canTravelTo = Provider.canTravelTo,
        scoreDestination = Provider.scoreDestination,
        startMovement = Provider.startMovement,
        pollMovement = Provider.pollMovement,
        haltRendezvousHere = Provider.haltRendezvousHere,
        releaseRendezvous = Provider.releaseRendezvous,
        isConversationHeld = Provider.isConversationHeld,
        ReleaseConversationHold = Provider.ReleaseConversationHold,
        onSocialEscalation = Provider.onSocialEscalation,
        getPosition = function(traderID, _, now)
            local runtime = DTLive.ProviderRuntime
            if runtime and type(runtime.GetPosition) == "function" then
                return runtime.GetPosition(traderID, now)
            end
            return nil, "physical_position_unavailable"
        end,
        materializeTrader = function(traderID, options)
            local runtime = DTLive.ProviderRuntime
            if not runtime or type(runtime.MaterializeTrader) ~= "function" then
                return nil, "physical_provider_unavailable"
            end
            return runtime.MaterializeTrader(traderID, options)
        end,
        dematerializeTrader = function(traderID, options)
            local runtime = DTLive.ProviderRuntime
            if not runtime or type(runtime.DematerializeTrader) ~= "function" then
                return nil, "physical_provider_unavailable"
            end
            return runtime.DematerializeTrader(traderID, options)
        end,
        recoverMissingBody = function(traderID, options)
            local runtime = DTLive.ProviderRuntime
            if not runtime or type(runtime.RecoverMissingBody) ~= "function" then
                return nil, "physical_provider_unavailable"
            end
            return runtime.RecoverMissingBody(traderID, options)
        end,
    })
end

return Provider
