-- Client rendezvous quote, route, bid, outbid-alert, and fee result handlers
-- plus map-tracking helpers for DTCommon.Client.

DTCommon = DTCommon or {}

local M = {}

local function getClient()
    DTCommon.Client = DTCommon.Client or {}
    return DTCommon.Client
end

local function internal()
    local Client = getClient()
    return Client.Internal or {}
end

local REFUSAL_LINES = {
    time_waster_cooldown = "Last time you dragged my crew out there for nothing. Find us in town if you actually want to trade.",
    time_waster_distrust = "Word on the road says you waste traders' time. I'm not pulling off our route for you.",
    hostile = "Not a chance. Keep your distance.",
    low_trust = "Don't know you well enough to walk off the highway into your yard. Catch us in town.",
    too_far = "You're way too far off our road right now. Hail us again when we're closer.",
    busy_other_player = "Already on a run for another buyer right now - hail me again once I wrap this up.",
    already_en_route = "Already heading your way - sit tight and check your map.",
}

local function resolveActorIDForTrader(traderID, explicitActorID)
    local id = tostring(explicitActorID or "")
    if id ~= "" then return id end
    local service = DTCommon and DTCommon.TraderService or nil
    local rec = service and type(service.GetRecord) == "function"
        and service.GetRecord(tostring(traderID or "")) or nil
    local ca = type(rec) == "table" and rec.ca or nil
    id = tostring((ca and ca.actorID) or (type(rec) == "table" and (rec.l or rec.p)) or "")
    return id ~= "" and id or nil
end

local UNROUTABLE_REFUSE_REASONS = {
    trader_position_unavailable = true,
    actor_group_not_found = true,
    faction_not_found = true,
    core_actor_missing = true,
    survivor_world_unavailable = true,
    provider_movement_unavailable = true,
    destination_position_not_found = true,
    movement_start_failed = true,
    route_failed = true,
    actor_retired = true,
    trader_not_found = true,
}

local function hasResolvableMapTarget(actorID, opts)
    local meta = type(opts) == "table" and type(opts.meta) == "table" and opts.meta or nil
    local coords = meta and type(meta.coords) == "table" and meta.coords or nil
    if coords and tonumber(coords.x) ~= nil and tonumber(coords.y) ~= nil then
        return true
    end
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if swClient and type(swClient.GetActor) == "function" then
        local okA, entry = pcall(swClient.GetActor, actorID)
        if okA and type(entry) == "table"
            and tonumber(entry.x) ~= nil and tonumber(entry.y) ~= nil
        then
            return true
        end
    end
    return false
end

local function trackTraderOnMap(traderID, explicitActorID, opts)
    local actorID = resolveActorIDForTrader(traderID, explicitActorID)
    if not actorID then return false end
    opts = type(opts) == "table" and opts or {}
    local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
    if opts.requireResolvable == true and not hasResolvableMapTarget(actorID, opts) then
        if swClient and type(swClient.RemoveTracked) == "function" then
            pcall(swClient.RemoveTracked, actorID, { onlyPinnedBy = "intel_intercept" })
        end
        return false
    end
    if swClient then
        if type(swClient.AddTracked) == "function" then
            pcall(swClient.AddTracked, actorID, {
                pinnedBy = opts.pinnedBy or "intel_intercept",
                category = "trader",
                subtitle = opts.subtitle,
                meta = opts.meta,
            })
            return true
        elseif type(swClient.SetTracked) == "function" then
            pcall(swClient.SetTracked, actorID)
            return true
        end
    end
    local mapTrack = PsychopatzCore and PsychopatzCore.MapTracking or nil
    if mapTrack and type(mapTrack.Pin) == "function" then
        pcall(mapTrack.Pin, {
            id = actorID,
            kind = "actor",
            actorID = actorID,
            category = "trader",
            pinnedBy = opts.pinnedBy or "intel_intercept",
            subtitle = opts.subtitle,
            meta = opts.meta,
        })
        return true
    end
    return false
end

function M.HandleRendezvousQuoteResult(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local accepted = args.accepted == true
    local host = I.activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local text
    if accepted then
        local quoteData = {
            traderID = traderID,
            distance = tonumber(args.distance) or 0,
            etaHours = tonumber(args.etaHours) or 0,
            minQuota = tonumber(args.minQuota) or 0,
            isFriend = args.isFriend == true,
            personality = args.personality,
            timeWasterCount = tonumber(args.timeWasterCount) or 0,
            isNight = args.isNight == true,
            isStorm = args.isStorm == true,
        }
        if type(ctx) == "table" then
            ctx.pendingRendezvousQuote = quoteData
        end
        text = (Lines and type(Lines.RendezvousQuote) == "function")
            and Lines.RendezvousQuote(quoteData, rel, traderID .. ":quote")
            or string.format("I can swing your way (~%dm) - make it at least $%d in trade or barter. Deal?",
                math.floor(quoteData.distance + 0.5), math.floor(quoteData.minQuota))
    else
        if type(ctx) == "table" then
            ctx.pendingRendezvousQuote = nil
        end
        local reason = tostring(args.reason or "route_failed")
        local intel = {
            traderID = traderID,
            actorID = args.actorID,
            reason = reason,
            distance = tonumber(args.distance) or 0,
            coords = type(args.coords) == "table" and args.coords or nil,
            currentLocation = args.currentLocation,
            destinationName = args.destinationName,
            canBid = args.canBid == true,
            isOutbid = args.isOutbid == true,
            startingBid = tonumber(args.startingBid) or 0,
            currentAsk = tonumber(args.startingBid) or 0,
            currentHighestBid = tonumber(args.currentHighestBid) or 0,
            wantedItemSelector = args.wantedItemSelector,
            wantedItemLabel = args.wantedItemLabel,
            intelExpiresAtHours = tonumber(args.intelExpiresAtHours),
        }
        Client.RefusalIntel[traderID] = intel
        if type(ctx) == "table" then
            ctx.pendingRendezvousBid = intel.canBid and intel or nil
        end
        local isTechnicalFailure = UNROUTABLE_REFUSE_REASONS[reason] == true
        -- Hide the normal "Can you head my way to trade?" button via RepeatHistory
        -- only for real road refusals, not transient signal/route lock failures.
        if not isTechnicalFailure then
            local rh = PsychopatzCore and PsychopatzCore.Conversation
                and PsychopatzCore.Conversation.RepeatHistory or nil
            if rh and type(rh.Commit) == "function" then
                rh.Commit("dt:rv_refused", { scope = "pair", cooldownHours = 12 }, ctx or { actorID = args.actorID or traderID }, reason)
            end
            -- Reveal the trader's current location and route path on the map via
            -- SurvivorWorldClient.AddTracked so the player can intercept them on the road.
            trackTraderOnMap(traderID, args.actorID, {
                pinnedBy = "intel_intercept",
                requireResolvable = true,
                subtitle = intel.destinationName
                    and ("Headed to " .. tostring(intel.destinationName))
                    or "On the road",
                meta = {
                    expiresAtHours = intel.intelExpiresAtHours,
                    coords = intel.coords,
                },
            })
        end
        text = (Lines and type(Lines.RendezvousRefuse) == "function")
            and Lines.RendezvousRefuse(reason, rel, traderID .. ":refuse:" .. reason, intel)
            or REFUSAL_LINES[reason]
            or ("Can't head your way right now (" .. reason:gsub("_", " ") .. ").")
    end
    if host and host.session then
        local session = host.session
        if accepted then
            session.pendingNext = "rendezvous_confirm"
            session.pendingSuppressNextPrompt = true
        else
            session.pendingNext = "landing"
            session.pendingSuppressNextPrompt = true
        end
        local meta = {
            portraitAnimation = accepted and "comehere" or "no",
            performance = { branch = accepted and "RENDEZVOUS_QUOTE" or "RENDEZVOUS_REFUSE" },
        }
        if type(session.queueMessage) == "function" then
            session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(session.append) == "function" then
            session:append("npc", text, meta)
            if type(session.enterNode) == "function" then
                session:enterNode(accepted and "rendezvous_confirm" or "landing", true)
            end
        end
    end
    return accepted, text
end

function M.HandleRouteToPlayerResult(args)
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local accepted = args.accepted == true
    local host = I.activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    if type(ctx) == "table" then
        ctx.pendingRendezvousQuote = nil
    end
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local text
    if args.cancelled == true then
        if accepted then
            local service = DTCommon and DTCommon.TraderService or nil
            local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
            local actorID = rec and rec.ca and rec.ca.actorID or nil
            local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if actorID and swClient and type(swClient.RemoveTracked) == "function" then
                swClient.RemoveTracked(actorID, { onlyPinnedBy = "auto_rendezvous" })
            end
        end
        text = accepted
            and "Copy that - calling off the detour. Catch you down the road."
            or "Too late to call it off now."
    elseif accepted then
        local dist = tonumber(args.distance) or 0
        local eta = tonumber(args.etaHours) or 0
        local service = DTCommon and DTCommon.TraderService or nil
        local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
        trackTraderOnMap(traderID, args.actorID, {
            pinnedBy = "auto_rendezvous",
            subtitle = "Heading your way",
        })
        local minQuota = tonumber(args.minQuota)
        if minQuota == nil then
            local Terms = DTCommon and DTCommon.RendezvousTerms or nil
            local terms = (Terms and type(Terms.Evaluate) == "function")
                and Terms.Evaluate(rec, dist, { bond = rel and rel.bond or 0 }) or nil
            minQuota = terms and tonumber(terms.minQuota) or 0
        end
        text = (Lines and type(Lines.RendezvousAccept) == "function")
            and Lines.RendezvousAccept({
                distance = dist,
                etaHours = eta,
                minQuota = minQuota,
            }, rel, traderID .. ":accept")
            or string.format("Copy - heading your way (~%dm).", math.floor(dist + 0.5))
        I.log("INFO", "route_to_player_result trader=" .. traderID
            .. " accepted=true dist=" .. tostring(dist)
            .. " eta=" .. tostring(eta))
    else
        local reason = tostring(args.reason or "route_failed")
        if UNROUTABLE_REFUSE_REASONS[reason] ~= true then
            trackTraderOnMap(traderID, args.actorID, {
                pinnedBy = "intel_intercept",
                requireResolvable = true,
                subtitle = "On the road",
            })
        end
        text = (Lines and type(Lines.RendezvousRefuse) == "function")
            and Lines.RendezvousRefuse(reason, rel, traderID .. ":refuse:" .. reason)
            or REFUSAL_LINES[reason]
            or ("Can't head your way right now (" .. reason:gsub("_", " ") .. ").")
        I.log("WARN", "route_to_player_result trader=" .. traderID
            .. " accepted=false reason=" .. reason)
    end
    if host and host.session then
        host.session.pendingNext = "landing"
        host.session.pendingSuppressNextPrompt = true
        local isCancelled = args.cancelled == true
        local meta = {
            portraitAnimation = isCancelled and "shrug" or (accepted and "thumbsup" or "no"),
            performance = {
                branch = isCancelled and "RENDEZVOUS_CANCEL"
                    or (accepted and "RENDEZVOUS_ACCEPT" or "RENDEZVOUS_REFUSE"),
            },
        }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, meta)
        end
        if type(host.markDirty) == "function" then
            host:markDirty()
        end
    end
    return accepted, text
end

function M.HandleRendezvousBidResult(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local host = I.activeConversationHost()
    local ctx = host and host.spec and host.spec.context or nil
    local rel = type(ctx) == "table" and ctx.relationship or nil
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local intel = Client.RefusalIntel[traderID]
    local text = ""
    local nextNode = "landing"
    local anim = "shrug"

    if args.haggle == true then
        local newAsk = tonumber(args.currentAsk) or (intel and intel.currentAsk) or 0
        if intel and newAsk > 0 then intel.currentAsk = newAsk end
        if type(ctx) == "table" and type(ctx.pendingRendezvousBid) == "table" and newAsk > 0 then
            ctx.pendingRendezvousBid.currentAsk = newAsk
        end
        if args.accepted == true then
            text = (Lines and type(Lines.RendezvousBidHaggle) == "function")
                and Lines.RendezvousBidHaggle(args.outcome, newAsk, rel, traderID .. ":bidhaggle")
                or string.format("Alright, I'll take $%d cash when I pull up. Deal or not?", math.floor(newAsk))
            anim = args.outcome == "accepted" and "thumbsup" or "shrug"
        else
            text = (args.reason == "cannot_haggle_active_auction")
                and string.format("Another buyer is already on the line - $%d minimum, no haggling.", math.floor(newAsk))
                or string.format("Not going lower than $%d for this haul. Take it or catch us on the road.", math.floor(newAsk))
            anim = "no"
        end
        nextNode = "rendezvous_bid"
    elseif args.accepted == true then
        if args.pending == true then
            text = string.format("Copy - putting your $%d offer on the wire. Giving the other buyer %ds to counter, then I'm turning your way.",
                math.floor(tonumber(args.bidAmount) or 0), math.floor(tonumber(args.windowSeconds) or 25))
            anim = "comehere"
            nextNode = "landing"
        else
            Client.RefusalIntel[traderID] = nil
            if type(ctx) == "table" then ctx.pendingRendezvousBid = nil end
            local service = DTCommon and DTCommon.TraderService or nil
            local rec = service and type(service.GetRecord) == "function" and service.GetRecord(traderID) or nil
            local actorID = rec and rec.ca and rec.ca.actorID or nil
            local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if actorID and swClient and type(swClient.AddTracked) == "function" then
                swClient.AddTracked(actorID, { pinnedBy = "auto_rendezvous", category = "trader" })
            end
            local fee = math.floor(tonumber(args.promisedFee) or 0)
            local itemLbl = args.promisedItemLabel
            if itemLbl and tostring(itemLbl) ~= "" then
                text = string.format("Deal - have that %s ready when I pull up. Heading your way now.", tostring(itemLbl))
            else
                text = (Lines and type(Lines.RendezvousBidAccepted) == "function")
                    and Lines.RendezvousBidAccepted(fee, tonumber(args.distance) or 0, rel, traderID .. ":bidacc")
                    or string.format("Money talks. Have $%d cash ready when I pull up - heading your way now.", fee)
            end
            anim = "thumbsup"
            nextNode = "landing"
        end
    else
        local r = tostring(args.reason or "bid_rejected")
        if r == "insufficient_cash_on_hand" then
            text = "Don't promise money you aren't holding. Come back when you've actually got the cash on you."
        elseif r == "route_locked_near_destination" then
            text = "Too late - I'm practically at their gate already. Catch me on my next stop."
        elseif r == "outbid_limit_reached" then
            text = "Not turning this caravan around again - route's locked."
        elseif r == "fee_reneged_distrust" then
            text = "Word on the road says your promises bounce. Catch us in town."
        elseif r == "bid_too_low" and tonumber(args.minNextBid) then
            text = string.format("Going to take at least $%d to pull me off this run.", math.floor(tonumber(args.minNextBid)))
            nextNode = "rendezvous_bid"
        elseif r == "bid_cooldown" then
            text = "Hold your horses - give me a second between bids."
            nextNode = "rendezvous_bid"
        else
            text = "No deal on that offer. Catch us on the road."
        end
        anim = "no"
    end

    if host and host.session and text ~= "" then
        host.session.pendingNext = nextNode
        host.session.pendingSuppressNextPrompt = true
        local meta = { portraitAnimation = anim, performance = { branch = args.accepted and "RENDEZVOUS_ACCEPT" or "RENDEZVOUS_REFUSE" } }
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, meta)
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, meta)
        end
        if type(host.markDirty) == "function" then host:markDirty() end
    end
    return args.accepted == true, text
end

function M.HandleRendezvousOutbidAlert(args)
    local Client = getClient()
    local I = internal()
    args = type(args) == "table" and args or {}
    local traderID = tostring(args.traderID or "")
    local tName = tostring(args.traderName or "Trader")
    local rivalBid = math.floor(tonumber(args.challengerBid) or 0)
    local minCounter = math.floor(tonumber(args.minCounterBid) or (rivalBid + 20))
    local winSec = math.floor(tonumber(args.windowSeconds) or 25)
    local msg = string.format("[Radio - %s] Someone just promised $%d to pull me their way. Bid $%d+ in %ds or I'm turning around!",
        tName, rivalBid, minCounter, winSec)
    Client.RefusalIntel[traderID] = {
        traderID = traderID,
        canBid = true,
        isOutbid = true,
        isCounterOutbid = true,
        startingBid = minCounter,
        currentAsk = minCounter,
        currentHighestBid = rivalBid,
    }
    local p = I.player()
    if p and type(p.Say) == "function" then
        pcall(p.Say, p, msg)
    end
    local host = I.activeConversationHost()
    if host and host.session and host.spec and host.spec.context
        and tostring(host.spec.context.traderID or "") == traderID
    then
        host.spec.context.pendingRendezvousBid = Client.RefusalIntel[traderID]
        host.session.pendingNext = "rendezvous_bid"
        host.session.pendingSuppressNextPrompt = true
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = msg, fallback = msg }, { portraitAnimation = "shrug" })
        end
    end
    return true, msg
end

function M.HandleRendezvousFeeResult(args)
    local I = internal()
    args = type(args) == "table" and args or {}
    local host = I.activeConversationHost()
    local text
    local anim = "thumbsup"
    if args.accepted == true then
        local fee = math.floor(tonumber(args.paidFee) or 0)
        text = string.format("Counted $%d right here - appreciate a buyer who keeps their word. Packs are open.", fee)
    elseif args.reneged == true then
        text = "You dragged me all the way out here and don't have what you promised? Packs stay shut - word's getting around about you."
        anim = "thumbsdown"
    else
        text = "Couldn't square up the travel fee right now."
        anim = "no"
    end
    if host and host.session then
        host.session.pendingNext = "landing"
        host.session.pendingSuppressNextPrompt = true
        if type(host.session.queueMessage) == "function" then
            host.session:queueMessage("npc", { text = text, fallback = text }, { portraitAnimation = anim })
        elseif type(host.session.append) == "function" then
            host.session:append("npc", text, { portraitAnimation = anim })
        end
        if type(host.markDirty) == "function" then host:markDirty() end
    end
    return args.accepted == true, text
end

return M
