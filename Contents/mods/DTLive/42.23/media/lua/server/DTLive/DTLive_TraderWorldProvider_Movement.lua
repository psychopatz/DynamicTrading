if DTLive and DTLive.Enabled == false then return end

-- Owner: DTLive.TraderWorldProvider
-- Responsibility: Caravan destination resolution, commercial travel/rendezvous movement, polling, intercept halt, and release.
-- Public API: Attach(Provider, I) attaches ResolveSettlementTarget, canTravelTo, scoreDestination, startMovement, pollMovement, haltRendezvousHere, releaseRendezvous.

local SWMovement = require "DTCommon/DTCommon_SurvivorWorldGroupMovement"

local Module = {}

function Module.Attach(Provider, I)
    local authority = I.authority
    local worldAge = I.worldAge
    local factionFor = I.factionFor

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
            if tostring(target.communityID or "") == tostring(settlementID or "") then
                return target
            end
        end
        return nil, "settlement_target_unreachable"
    end

    function Provider.ResolveSettlementTarget(record, settlementID)
        return targetFor(record, settlementID)
    end

    function Provider.canTravelTo(_, record, settlement, now)
        if not settlement or tostring(settlement.settlementID or "") == "" then
            return false
        end
        local target = targetFor(record, settlement.settlementID)
        if not target then return false end
        local faction = factionFor(record)
        local visits = PNC and PNC.MobileSettlementVisitService or nil
        if visits and type(visits.IsSettlementVisitEligible) == "function" then
            local ok = visits.IsSettlementVisitEligible(faction, target, worldAge(now))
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
        return tonumber(mobility.OpportunityScore(faction, target, { at = worldAge(now) })) or 0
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

    function Provider.startMovement(traderID, record, request)
        if not authority() then return nil, "server_authority_required" end
        local faction = factionFor(record)
        if not faction then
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

        local target, reason = targetFor(record, request and request.destinationSettlementID)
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
                return { status = "external", journeyID = request and request.journeyID }
            end
            return nil, swErr or "mobile_group_unavailable"
        end

        if mobile.travel or mobile.pendingSettlementArrival or mobile.visit then
            return { status = "en_route", journeyID = request and request.journeyID }
        end

        -- Hoomans emits authoritative settlement-arrival events directly.
        return { status = "external", journeyID = request and request.journeyID }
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
end

return Module
