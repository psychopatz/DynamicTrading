if DTLive and DTLive.Enabled == false then return end
-- DTLive representation provider for DTCommon.TraderWorld.
-- DTCommon owns trader population, destination intent, arrival/cooldown, and
-- commercial effects. This provider owns caravan/body/group execution only.

DTLive = DTLive or {}
DTLive.TraderWorldProvider = DTLive.TraderWorldProvider or {}

local Provider = DTLive.TraderWorldProvider
local Providers = DTCommon and DTCommon.TraderProviders
    or require "DTCommon/DTCommon_TraderProviderRegistry"
local Service = DTCommon and DTCommon.TraderService
local SWMovement = require "DTCommon/DTCommon_SurvivorWorldGroupMovement"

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
    if players and type(players.size) == "function"
        and type(players.get) == "function"
    then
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
    local span = math.max(1,
        Provider.MAX_DISTANCE - Provider.MIN_DISTANCE + 1)
    local offset = Provider.MIN_DISTANCE
        + (tonumber(sequence) or 0) % span
    local angle = ((tonumber(sequence) or 0) * 2.399963)
        % (math.pi * 2)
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
    local factions = PNC and PNC.Factions or nil
    return id and factions and type(factions.Get) == "function"
        and factions.Get(id) or nil
end

function Provider.isAvailable()
    return authority()
        and DTLive.Caravan ~= nil
        and type(DTLive.Caravan.Spawn) == "function"
        and PNC ~= nil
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
            local ok, loaded = pcall(require,
                "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationCore")
            if ok then gen = loaded end
        end
        if gen and type(gen.EntityID) == "function" then
            traderID = gen.EntityID("trader", spec.seed or sequence, "dt", sequence, spec.archetype or "trader")
        else
            traderID = "tr_gen_" .. tostring(sequence)
        end
    end
    local x, y, z = placementFor(player, sequence)
    if position
        and tonumber(position.x) ~= nil
        and tonumber(position.y) ~= nil
    then
        x = tonumber(position.x)
        y = tonumber(position.y)
        z = tonumber(position.z) or 0
    end
    if x == nil or y == nil then return nil, "no_player" end
    local debugSpawn = spec.debug == true
    -- Non-debug roaming caravans start abstract and materialize cleanly via
    -- ProjectHoomans Presence when the player travels near them (zero startup freeze).
    local request, reason = caravan.Spawn(
        x, y, z, nil, nil, {
            debug = debugSpawn,
            presenceMode = debugSpawn and "live" or "abstract",
            traderID = traderID,
            worldManaged = true,
            mobilityIntent = Provider.MOBILITY_INTENT,
        })
    if not request or request.status ~= "spawned" then
        return nil, reason or (request and request.reason)
            or "caravan_spawn_failed"
    end
    return {
        traderID = request.traderID or traderID,
        actorID = request.actorID,
        factionID = request.factionID,
        record = Service and Service.GetRecord
            and Service.GetRecord(request.traderID or traderID) or nil,
    }
end

local function targetFor(record, settlementID)
    local faction = factionFor(record)
    local helper = PNC and PNC.MobileGroupDirectorInternal or nil
    if not faction or not helper
        or type(helper.ResolveSettlementDepartureTargets) ~= "function"
    then
        return nil, "mobile_target_resolver_unavailable"
    end
    local targets = helper.ResolveSettlementDepartureTargets(
        faction, { commercial = true, candidateLimit = 64 })
    for _, target in ipairs(targets or {}) do
        if tostring(target.communityID or "")
            == tostring(settlementID or "")
        then
            return target
        end
    end
    return nil, "settlement_target_unreachable"
end

function Provider.ResolveSettlementTarget(record, settlementID)
    return targetFor(record, settlementID)
end

function Provider.canTravelTo(_, record, settlement, now)
    if not settlement
        or tostring(settlement.settlementID or "") == ""
    then
        return false
    end
    local target = targetFor(record, settlement.settlementID)
    if not target then return false end
    local faction = factionFor(record)
    local visits = PNC and PNC.MobileSettlementVisitService or nil
    if visits and type(visits.IsSettlementVisitEligible) == "function" then
        local ok = visits.IsSettlementVisitEligible(
            faction, target, worldAge(now))
        return ok == true
    end
    return true
end

function Provider.scoreDestination(_, record, settlement, now)
    local target = targetFor(record, settlement and settlement.settlementID)
    local faction = factionFor(record)
    local mobility = DTLive.CommercialMobility
    if not target or not faction or not mobility
        or type(mobility.OpportunityScore) ~= "function"
    then
        return 0
    end
    return tonumber(mobility.OpportunityScore(
        faction, target, { at = worldAge(now) })) or 0
end

local function clearStaleMobileVisit(faction)
    if type(faction) ~= "table" or type(faction.mobile) ~= "table" or type(faction.mobile.visit) ~= "table" then
        return
    end
    local factions = PNC and PNC.Factions or nil
    if factions and type(factions.SetMobileGroup) == "function" then
        local nextMobile = PNC.Core and type(PNC.Core.DeepCopy) == "function"
            and PNC.Core.DeepCopy(faction.mobile) or faction.mobile
        nextMobile.visit = nil
        pcall(factions.SetMobileGroup, faction.id, nextMobile, "dt_trader_departure_clear_visit")
    else
        faction.mobile.visit = nil
    end
end

function Provider.isConversationHeld(traderID, record, _now)
    local reg = PNC and PNC.Registry or nil
    if not reg or type(reg.Get) ~= "function" then return false end
    local ca = type(record) == "table" and record.ca or nil
    local ids = { ca and ca.actorID, record and record.l, record and record.p, traderID }
    for i = 1, #ids do
        local id = ids[i]
        if id and tostring(id) ~= "" then
            local npcRec = reg.Get(tostring(id))
            local lease = npcRec and npcRec.runtime and npcRec.runtime.conversationLease or nil
            if type(lease) == "table" then
                local scene = PNC and PNC.ConversationScene or nil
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
    local reg = PNC and PNC.Registry or nil
    local scene = PNC and PNC.ConversationScene or nil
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

function Provider.startMovement(traderID, record, request)
    if not authority() then return nil, "server_authority_required" end
    local faction = factionFor(record)
    if not faction then
        -- Canonical SurvivorWorld caravans adopted via PopulationRegistry live
        -- in Core's unified SurvivorWorld runtime rather than PNC.Factions.
        return SWMovement.StartMovement(traderID, record, request, Provider.DEFAULT_SPEED or 55)
    end
    clearStaleMobileVisit(faction)

    -- Support player rendezvous (coordinate-only destination) identically to DTAbstract.
    if type(request) == "table"
        and not request.destinationSettlementID
        and type(request.destinationPosition) == "table"
        and tonumber(request.destinationPosition.x) ~= nil
        and tonumber(request.destinationPosition.y) ~= nil
    then
        local pos = {
            x = tonumber(request.destinationPosition.x),
            y = tonumber(request.destinationPosition.y),
            z = tonumber(request.destinationPosition.z) or 0,
        }
        local mobility = PNC and PNC.CommercialMobilityService or nil
        if mobility and type(mobility.StartPositionTravel) == "function" then
            local started, startReason = mobility.StartPositionTravel(
                faction, pos, worldAge(request.now), {
                    managedBy = "DynamicTrading",
                    traderID = traderID,
                    journeyID = request.journeyID,
                    kind = request.destinationKind or "RENDEZVOUS",
                })
            if not started then return nil, startReason end
            return {
                status = "en_route",
                journeyID = request.journeyID,
                kind = request.destinationKind or "RENDEZVOUS",
            }
        end
        local factions = PNC and PNC.Factions or nil
        if factions and type(factions.UpdateMobileGroup) == "function" then
            local ok, updated = pcall(factions.UpdateMobileGroup, faction.id, {
                travelState = "en_route",
                destination = pos,
                destinationKind = request.destinationKind or "RENDEZVOUS",
                journeyID = request.journeyID,
            }, "dt_rendezvous_route")
            if ok and updated ~= false then
                return {
                    status = "en_route",
                    journeyID = request.journeyID,
                    kind = request.destinationKind or "RENDEZVOUS",
                }
            end
        end
        return nil, "rendezvous_position_unavailable"
    end

    local target, reason = targetFor(
        record, request and request.destinationSettlementID)
    if not target then return nil, reason end

    local mobility = PNC and PNC.CommercialMobilityService or nil
    if not mobility or type(mobility.StartCommercialTravel) ~= "function" then
        return nil, "commercial_travel_unavailable"
    end
    local started
    started, reason = mobility.StartCommercialTravel(
        faction,
        target,
        worldAge(request and request.now),
        {
            managedBy = "DynamicTrading",
            traderID = traderID,
            journeyID = request and request.journeyID,
        })
    if not started then return nil, reason end
    return {
        status = "en_route",
        journeyID = request and request.journeyID,
        kind = "SETTLEMENT",
        target = target,
    }
end

function Provider.pollMovement(traderID, record, request)
    local faction = factionFor(record)
    local mobile = faction and faction.mobile or nil
    if not mobile then
        local swResult, swErr = SWMovement.PollMovement(traderID, record, request)
        if swResult then return swResult end
        local ca = record and record.ca or nil
        if ca and tostring(ca.returnProviderID or "") ~= "" then
            return {
                status = "external",
                journeyID = request and request.journeyID,
            }
        end
        return nil, swErr or "mobile_group_unavailable"
    end

    if mobile.travel or mobile.pendingSettlementArrival then
        return {
            status = "en_route",
            journeyID = request and request.journeyID,
        }
    end
    if mobile.visit then
        return {
            status = "en_route",
            journeyID = request and request.journeyID,
        }
    end

    -- Hoomans emits authoritative settlement-arrival events. The DTLive
    -- arrival adapter calls DTCommon.TraderWorld.Arrive exactly once, so an
    -- idle group with a still-pending DT destination remains externally driven
    -- rather than fabricating a second arrival here.
    return {
        status = "external",
        journeyID = request and request.journeyID,
    }
end

function Provider.haltRendezvousHere(traderID, record, pos, now)
    local faction = factionFor(record)
    if not faction then
        return SWMovement.HaltRendezvous(traderID, record, pos, now)
    end
    local factions = PNC and PNC.Factions or nil
    if faction.mobile and factions then
        if type(factions.SetMobileGroup) == "function" then
            local nextMobile = PNC.Core and type(PNC.Core.DeepCopy) == "function"
                and PNC.Core.DeepCopy(faction.mobile) or faction.mobile
            nextMobile.travel = nil
            nextMobile.destination = type(pos) == "table" and pos or nil
            nextMobile.destinationKind = "RENDEZVOUS"
            pcall(factions.SetMobileGroup, faction.id, nextMobile, "dt_rendezvous_intercepted")
        elseif type(factions.UpdateMobileGroup) == "function" then
            pcall(factions.UpdateMobileGroup, faction.id, {
                travel = nil,
                destination = type(pos) == "table" and pos or nil,
            }, "dt_rendezvous_intercepted")
        end
    end
    local groups = PNC and PNC.AbstractGroups or nil
    local group = groups and type(groups.FindByFactionID) == "function"
        and groups.FindByFactionID(faction.id) or nil
    local at = worldAge(now)
    if group then
        if group.journey then
            local okBridge, CoreGroupTravel = pcall(require, "PNC/Core/Director/PNC_CoreGroupTraversalBridge")
            if okBridge and CoreGroupTravel and type(CoreGroupTravel.Cancel) == "function" then
                pcall(CoreGroupTravel.Cancel, group, "rendezvous_intercepted")
            end
        end
        if type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
            group.location = {
                id = "intercept:" .. tostring(traderID or faction.id),
                type = "rendezvous",
                x = tonumber(pos.x),
                y = tonumber(pos.y),
                z = tonumber(pos.z) or 0,
            }
        end
        group.targetLocation = nil
        if type(groups.SetState) == "function" then
            pcall(groups.SetState, group, "WAITING", at, at)
        else
            group.state = "WAITING"
        end
        local orders = PNC and PNC.OrderSystem or nil
        if orders and type(orders.ClearOrder) == "function" and type(group.memberIds) == "table" then
            for i = 1, #group.memberIds do
                pcall(orders.ClearOrder, group.memberIds[i], "rendezvous_intercepted")
            end
        end
    end
    return true
end

function Provider.releaseRendezvous(_, record, outcomeKind)
    local faction = factionFor(record)
    if not faction then
        return SWMovement.ReleaseRendezvous(record, outcomeKind)
    end
    local constants = PNC and PNC.FactionConstants or nil
    local factions = PNC and PNC.Factions or nil
    if faction.mobile and factions then
        local roaming = (constants and constants.MOBILE_ACTIVITY_STREET_ROAMING) or "street_roaming"
        if type(factions.SetMobileGroup) == "function" then
            local nextMobile = PNC.Core and type(PNC.Core.DeepCopy) == "function"
                and PNC.Core.DeepCopy(faction.mobile) or faction.mobile
            nextMobile.activity = roaming
            nextMobile.travel = nil
            nextMobile.destination = nil
            nextMobile.destinationKind = nil
            nextMobile.journeyID = nil
            nextMobile.ambient = nil
            nextMobile.visit = nil
            pcall(factions.SetMobileGroup, faction.id, nextMobile, "dt_rendezvous_released")
        elseif type(factions.UpdateMobileGroup) == "function" then
            pcall(factions.UpdateMobileGroup, faction.id, {
                activity = roaming,
                travel = nil,
                ambient = nil,
            }, "dt_rendezvous_released")
        end
    end
    local groups = PNC and PNC.AbstractGroups or nil
    local group = groups and type(groups.FindByFactionID) == "function"
        and groups.FindByFactionID(faction.id) or nil
    if group then
        local isRendezvousTarget = type(group.targetLocation) == "table"
            and string.lower(tostring(group.targetLocation.type or "")) == "rendezvous"
        if group.state == "WAITING" or isRendezvousTarget then
            if group.journey then
                local okBridge, CoreGroupTravel = pcall(require, "PNC/Core/Director/PNC_CoreGroupTraversalBridge")
                if okBridge and CoreGroupTravel and type(CoreGroupTravel.Cancel) == "function" then
                    pcall(CoreGroupTravel.Cancel, group, "rendezvous_" .. tostring(outcomeKind or "released"))
                end
            end
            group.targetLocation = nil
            local at = worldAge()
            if type(groups.SetState) == "function" then
                pcall(groups.SetState, group, "IDLE", at, at)
            else
                group.state = "IDLE"
            end
        end
    end
    return true
end

function Provider.onSocialEscalation(traderID, record, player, outcome, now)
    if not authority() then return false, "server_authority_required" end
    outcome = tostring(outcome or "walk_away")
    local ca = type(record) == "table" and record.ca or nil
    local memberIDs = {}
    local seen = {}
    local function pushID(id)
        local s = tostring(id or "")
        if s ~= "" and not seen[s] then seen[s] = true; memberIDs[#memberIDs + 1] = s end
    end
    pushID(ca and ca.actorID)
    pushID(record and record.l)
    if type(record and record.m) == "table" then
        for i = 1, #record.m do pushID(record.m[i]) end
    end

    local reg = PNC and PNC.Registry or nil
    if outcome == "aggro" and reg and type(reg.Get) == "function" then
        local pKey = (PNC.PlayerCharacters and type(PNC.PlayerCharacters.GetEntityKey) == "function" and player)
            and PNC.PlayerCharacters.GetEntityKey(player) or "player:local"
        local atHours = worldAge(now)
        local relSvc = PNC and PNC.Relationships or nil
        local escalated = 0
        for i = 1, #memberIDs do
            local npcRec = reg.Get(memberIDs[i])
            if type(npcRec) == "table" and npcRec.alive ~= false then
                -- Directed per-player personal hostility (STATE_ENEMY / personal_enemy_intent)
                -- rather than global tacticalClass="hostile" / hostile_any_player, so unrelated
                -- co-op players are never attacked and standing can cleanly reconcile.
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
                    if PNC.RelationshipConsequences
                        and type(PNC.RelationshipConsequences.OnRelationshipChanged) == "function"
                    then
                        pcall(PNC.RelationshipConsequences.OnRelationshipChanged,
                            npcRec, pKey, { state = "neutral" }, edge, { eventID = "dt:aggro" })
                    end
                end
                npcRec.runtime = type(npcRec.runtime) == "table" and npcRec.runtime or {}
                if player then
                    npcRec.runtime.target = {
                        kind = "player",
                        player = player,
                        worldObject = player,
                    }
                    npcRec.runtime.inCombatUntil = (PNC.Core and PNC.Core.Now and PNC.Core.Now() or 0) + 45000
                end
                if type(reg.MarkDirty) == "function" then
                    pcall(reg.MarkDirty, npcRec, "dt_social_aggro")
                end
                escalated = escalated + 1
            end
        end
        if PNC.Factions and type(PNC.Factions.OnRelationshipChanged) == "function" and #memberIDs > 0 then
            local leaderRec = reg.Get(memberIDs[1])
            if leaderRec then
                pcall(PNC.Factions.OnRelationshipChanged, leaderRec, pKey, {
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
        if type(swGroup) == "table" then
            return true, "unchanged"
        end
        local reg = PNC and PNC.Registry or nil
        if reg and type(reg.Get) == "function" then
            local npcRec = reg.Get(actorID)
            if type(npcRec) == "table" and npcRec.alive ~= false then
                return true, "unchanged"
            end
        end
    end

    -- Wait until SurvivorWorld or PNC.Factions is initialized before declaring
    -- a trader orphaned so early startup ticks never retire valid records.
    local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
    local swReady = sw and type(sw.GetRuntimeRegistry) == "function"
        and sw.GetRuntimeRegistry() ~= nil
    local pncReady = PNC and PNC.Factions and type(PNC.Factions.Get) == "function"
    if not swReady and not pncReady then
        return true, "unchanged"
    end

    local lifecycle = DTCommon and DTCommon.ActorLifecycle or nil
    if actorID ~= "" and lifecycle and type(lifecycle.OnActorRetired) == "function" then
        pcall(lifecycle.OnActorRetired, actorID, {
            traderID = traderID,
            reason = "orphan_reconciled",
        })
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
    print("[DT][WARN] retired_orphaned_trader trader=" .. tostring(traderID)
        .. " actor=" .. tostring(actorID)
        .. " faction=" .. tostring(record.g or ""))
    return true, "changed"
end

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
