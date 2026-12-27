if DTAbstract and DTAbstract.Enabled == false then return end
-- Movement, position projection, release, and record reconciliation for DTAbstract.TraderWorldProvider.
-- Kahlua2-safe Lua 5.1.
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

local M = {}

function M.Attach(Provider, I)
    function Provider.canTravelTo(_, _, settlement)
        local directory = I.Directory
        return settlement ~= nil
            and settlement.enabled ~= false
            and directory ~= nil
            and directory.ResolvePosition ~= nil
            and directory.ResolvePosition(settlement.settlementID) ~= nil
    end

    function Provider.startMovement(traderID, record, request)
        if not I.authority() then return nil, "server_authority_required" end
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return nil, "core_actor_missing" end

        local runtime = I.Runtime
        local directory = I.Directory
        local travel = I.Travel
        local world, reason = runtime.Ensure({ actorRegistry = I.registry() })
        if not world then return nil, reason end
        local group
        group, reason = runtime.FindGroupForActor(actorID)
        if not group then return nil, reason end

        local destination = request and request.destination or nil
        local destinationPosition = (request and request.destinationPosition)
            or (destination and destination.position)
            or (directory and directory.ResolvePosition
                and request and request.destinationSettlementID
                and directory.ResolvePosition(request.destinationSettlementID))
        if not destinationPosition then
            return nil, "destination_position_not_found"
        end

        local now = I.worldAge(request and request.now)
        local origin = travel.Registry.ProjectPosition(world, group.id, now) or group.location
        local target = {
            id = request.destinationSettlementID or request.journeyID or "rendezvous",
            kind = request.destinationKind or "SETTLEMENT",
            x = destinationPosition.x,
            y = destinationPosition.y,
            z = destinationPosition.z or 0,
        }
        local routeSpec = {
            journeyID = request and request.journeyID,
            ownerMod = "DynamicTrading",
            ownerRef = traderID,
            mode = "abstract",
            origin = origin,
            originAnchorID = group.location and group.location.id,
            destination = target,
            targetLocation = target,
            destinationAnchorID = request.destinationSettlementID,
            speed = Provider.DEFAULT_SPEED,
            startAt = now,
        }
        local sw = PsychopatzCore and PsychopatzCore.SurvivorWorld or nil
        if sw and sw.RoutePlanner and type(sw.RoutePlanner.PlanRoute) == "function" and origin then
            local okPlan, plan = pcall(sw.RoutePlanner.PlanRoute, origin, target, {
                archetype = "TRADER",
                worldAgeHours = now,
            })
            if okPlan and type(plan) == "table" then
                routeSpec.route = plan
            end
        end
        local updated
        updated, reason = travel.Registry.Start(world, group.id, routeSpec, now)
        if not updated then return nil, reason end
        local dirty, dirtyReason = runtime.MarkDirty("dtabstract_group_journey_started")
        if dirty == false then return nil, dirtyReason end

        return {
            status = updated.journey and updated.journey.state or "en_route",
            journeyID = updated.journey and updated.journey.journeyID or request.journeyID,
            kind = target.kind,
            groupID = updated.id,
        }
    end

    function Provider.pollMovement(traderID, record, request)
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return nil, "core_actor_missing" end

        local runtime = I.Runtime
        local travel = I.Travel
        local world = runtime.GetRegistry()
        if not world then return nil, "survivor_world_unavailable" end
        local group, reason = runtime.FindGroupForActor(actorID)
        if not group then return nil, reason end
        local journey = group.journey
        if not journey then return { status = "idle" } end

        local now = I.worldAge(request and request.now)
        if Provider.IsConversationHeld(traderID, record, now) then
            return {
                status = "paused",
                journeyID = journey and journey.journeyID or nil,
                groupID = group.id,
            }
        end
        group = runtime.FindGroupForActor(actorID) or group
        journey = group.journey
        if not journey then return { status = "idle" } end

        if journey.state == "paused"
            and tostring(journey.failureReason or "") == Provider.CONVERSATION_PAUSE_REASON
        then
            journey.state = "en_route"
            journey.failureReason = nil
            journey.lastAdvancedAt = now
            if type(world.UpsertGroup) == "function" then
                world:UpsertGroup(group)
            end
            if type(runtime.MarkDirty) == "function" then
                runtime.MarkDirty("dtabstract_conversation_hold_recovered")
            end
        end
        if journey.state == "en_route"
            or journey.state == "planned"
            or journey.state == "waiting"
        then
            group, reason = travel.Registry.Advance(world, group.id, now)
            if not group then return nil, reason end
            local dirty, dirtyReason = runtime.MarkDirty("dtabstract_group_journey_advanced")
            if dirty == false then return nil, dirtyReason end
            journey = group.journey
        end

        if journey and journey.state == "arrived" then
            local destSettlement = ca.destinationSettlementID
                or request.destinationSettlementID
            local destKind = journey.destination and journey.destination.kind
                or (destSettlement and "SETTLEMENT" or "RENDEZVOUS")
            return {
                status = "arrived",
                journeyID = journey.journeyID,
                settlementID = destSettlement,
                kind = destKind,
                exchange = destSettlement ~= nil,
                groupID = group.id,
            }
        end
        return {
            status = journey and journey.state or "idle",
            journeyID = journey and journey.journeyID or nil,
            groupID = group.id,
        }
    end

    function Provider.getPosition(_, record, now)
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return nil, "core_actor_missing" end

        local runtime = I.Runtime
        local world = runtime.GetRegistry()
        local actorRegistry = I.registry()
        local actor = actorRegistry and actorRegistry:Get(actorID) or nil
        if not world or not actor then
            return nil, "actor_position_unavailable"
        end
        local group, reason = runtime.FindGroupForActor(actorID)
        if not group then return nil, reason end
        return I.Travel.Registry.ProjectMemberPosition(
            world, group.id, actorID, actor.world, I.worldAge(now))
    end

    function Provider.rebaseMovement(_, record, options)
        options = type(options) == "table" and options or {}
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return nil, "core_actor_missing" end
        local position = options.position
        if type(position) ~= "table"
            or tonumber(position.x) == nil
            or tonumber(position.y) == nil
        then
            return nil, "rebase_position_required"
        end

        local runtime = I.Runtime
        local world = runtime.GetRegistry()
        if not world then return nil, "survivor_world_unavailable" end
        local group, reason = runtime.FindGroupForActor(actorID)
        if not group then return nil, reason end
        if not group.journey then return group, "no_active_group_journey" end

        local updated
        updated, reason = I.Travel.Registry.Rebase(
            world, group.id,
            { x = tonumber(position.x), y = tonumber(position.y), z = tonumber(position.z) or 0 },
            I.worldAge(options.now)
        )
        if not updated then return nil, reason end
        local dirty, dirtyReason = runtime.MarkDirty("dtabstract_group_journey_rebased")
        if dirty == false then return nil, dirtyReason end
        return updated
    end

    function Provider.releaseTrader(traderID, record, now)
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return false, "core_actor_missing" end

        local runtime = I.Runtime
        local world = runtime.GetRegistry()
        if world then
            local group = runtime.FindGroupForActor(actorID)
            local journey = group and group.journey or nil
            if journey
                and journey.ownerMod == "DynamicTrading"
                and tostring(journey.ownerRef or "") == tostring(traderID)
                and journey.state ~= "arrived"
                and journey.state ~= "cancelled"
                and journey.state ~= "blocked"
            then
                local cancelled, cancelReason = I.Travel.Registry.Cancel(
                    world, group.id, "dt_trader_removed")
                if not cancelled then return false, cancelReason end
                runtime.MarkDirty("dtabstract_group_journey_cancelled")
            end
        end

        local actorRegistry = I.registry()
        local actor = actorRegistry and actorRegistry:Get(actorID) or nil
        if not actor then return true, "actor_already_missing" end
        local lease = actor.providerLease or {}
        if lease.provider ~= Provider.ID then return true, "lease_not_owned" end

        local released, reason = I.coreProvider().Release(
            actor, { Actors = I.actors() },
            { owner = "dtcommon:trader_world", now = I.worldAge(now) }
        )
        if not released then return false, reason end
        local committed
        committed, reason = actorRegistry:Commit(actorID, released, actor.revision)
        if not committed then return false, reason end
        return true, "released"
    end

    function Provider.haltRendezvousHere(traderID, record, pos, now)
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return false, "core_actor_missing" end

        local worldHour = I.worldAge(now)
        local runtime = I.Runtime
        local world = runtime and runtime.GetRegistry and runtime.GetRegistry() or nil
        if world then
            local group = runtime.FindGroupForActor(actorID)
            if group then
                if group.journey then
                    if group.journey.state == "en_route" or group.journey.state == "planned" then
                        pcall(I.Travel.Registry.Advance, world, group.id, worldHour)
                        group = runtime.FindGroupForActor(actorID) or group
                    end
                    if group.journey then
                        pcall(I.Travel.Registry.Cancel, world, group.id, "rendezvous_intercepted")
                        group = runtime.FindGroupForActor(actorID) or group
                    end
                end
                if type(pos) == "table" and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
                    group.location = {
                        id = group.location and group.location.id or ("intercept:" .. tostring(traderID)),
                        kind = "RENDEZVOUS",
                        x = tonumber(pos.x),
                        y = tonumber(pos.y),
                        z = tonumber(pos.z) or 0,
                    }
                    if type(world.UpsertGroup) == "function" then
                        world:UpsertGroup(group)
                    end
                end
                if type(runtime.MarkDirty) == "function" then
                    runtime.MarkDirty("dtabstract_rendezvous_intercepted")
                end
            end
        end
        -- Clear previousJourneyState on any active conversation hold so closing
        -- chat NEVER resumes marching toward the player's old destination!
        local hold = Provider._conversationHolds and Provider._conversationHolds[tostring(traderID or "")] or nil
        if type(hold) == "table" then
            hold.previousJourneyState = nil
        end
        return true
    end

    function Provider.releaseRendezvous(traderID, record, outcomeKind)
        local ca = record and record.ca or nil
        local actorID = ca and ca.actorID or nil
        if not actorID then return false end
        local runtime = I.Runtime
        local world = runtime and runtime.GetRegistry and runtime.GetRegistry() or nil
        if world then
            local group = runtime.FindGroupForActor(actorID)
            if group and group.journey
                and group.journey.state ~= "arrived"
                and group.journey.state ~= "cancelled"
            then
                pcall(I.Travel.Registry.Cancel, world, group.id, "rendezvous_" .. tostring(outcomeKind or "released"))
                if type(runtime.MarkDirty) == "function" then
                    runtime.MarkDirty("dtabstract_rendezvous_released")
                end
            end
        end
        local hold = Provider._conversationHolds and Provider._conversationHolds[tostring(traderID or "")] or nil
        if type(hold) == "table" then
            hold.previousJourneyState = nil
        end
        return true
    end

    function Provider.onSocialEscalation(traderID, record, _player, outcome, now)
        if type(Provider.ReleaseConversationHold) == "function" then
            pcall(Provider.ReleaseConversationHold, traderID, record, now)
        end
        if type(Provider.releaseRendezvous) == "function" then
            pcall(Provider.releaseRendezvous, traderID, record, outcome)
        end
        -- Dispatch the abstract caravan to depart immediately toward another settlement
        local world = DTCommon and DTCommon.TraderWorld or nil
        if world and type(world.SelectDestination) == "function" and type(world.BeginJourney) == "function" then
            local ca = type(record) == "table" and record.ca or nil
            local cur = ca and (ca.currentSettlementID or ca.homeSettlementID) or nil
            local dest = world.SelectDestination(traderID, cur, now)
            if dest and dest.settlementID then
                pcall(world.BeginJourney, traderID, dest.settlementID, { now = now })
            end
        end
        return true, outcome
    end

    function Provider.reconcileRecord(traderID, record)
        local ca = record and record.ca or nil
        if not ca then return false, "trader_policy_missing" end
        local actorID = ca.actorID
        local actorRegistry = I.registry()
        local actor = actorRegistry and actorID and actorRegistry:Get(actorID) or nil
        local Policy = DTCommon and DTCommon.CoreActorPolicy
        if not Policy then return false, "trader_policy_unavailable" end

        local group = actor and I.Runtime.FindGroupForActor(actorID) or nil
        local lifecycleStatus = actorRegistry and actorID
            and type(actorRegistry.GetLifecycleState) == "function"
            and actorRegistry:GetLifecycleState(actorID) or nil
        if not actor and lifecycleStatus == "RETIRED" then
            local retiredStatus = (DTCommon and DTCommon.STATUS_RETIRED) or "RETIRED"
            local changed = ca.available ~= false
                or ca.availabilityReason ~= "actor_retired"
                or ca.providerState ~= "released"
                or ca.lifecycleState ~= "retired"
                or record.s ~= retiredStatus
            local lifecycleBridge = DTCommon and DTCommon.ActorLifecycle or nil
            if lifecycleBridge and type(lifecycleBridge.OnActorRetired) == "function" then
                lifecycleBridge.OnActorRetired(actorID, {
                    traderID = traderID, keepCommercialRecord = true, now = I.worldAge(),
                })
            else
                Policy.SetAvailable(record, false, "actor_retired")
                ca = record.ca
                ca.providerState = "released"
                ca.lifecycleState = "retired"
                ca.journeyID = nil
                ca.journeyState = nil
                record.s = retiredStatus
            end
            return true, changed and "changed" or "unchanged"
        end
        if not actor and ca.availabilityReason == "actor_retired" then
            return true, "unchanged"
        end

        local available = actor ~= nil and group ~= nil
        local reason = not actor and "core_actor_missing"
            or not group and "core_group_missing"
            or nil
        local changed = false
        if not available then
            if ca.available ~= false or ca.availabilityReason ~= reason then
                Policy.SetAvailable(record, false, reason)
                changed = true
            end
        elseif ca.available == false
            and (ca.availabilityReason == "core_actor_missing"
                or ca.availabilityReason == "core_group_missing")
        then
            Policy.SetAvailable(record, true, nil)
            changed = true
        end
        return true, changed and "changed" or "unchanged"
    end

    function Provider.scoreDestination(traderID, record, settlement, now)
        local routing = (DTCommon and DTCommon.CommercialRouting)
            or require "DTCommon/DTCommon_CommercialRouting"
        if not routing or type(routing.ScoreDestination) ~= "function" then
            return 0
        end
        return tonumber(routing.ScoreDestination(traderID, record, settlement, {
            at = I.worldAge(now),
        })) or 0
    end
end

return M
