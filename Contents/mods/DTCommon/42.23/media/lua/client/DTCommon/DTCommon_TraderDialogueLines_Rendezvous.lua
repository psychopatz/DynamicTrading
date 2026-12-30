-- Rendezvous, deal-haggle, and radio-signal dialogue line formatters for
-- DTCommon.TraderDialogueLines. Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}

local M = {}

local function selectFromDialogue(poolID, role, mode, relationship, seed, signalInfo, extra)
    local lines = DTCommon and DTCommon.TraderDialogueLines or nil
    local fn = lines and lines.Internal and lines.Internal.selectFromDialogue or nil
    if type(fn) == "function" then
        return fn(poolID, role, mode, relationship, seed, signalInfo, extra)
    end
    return nil
end

local function formatEtaText(etaHours)
    local eta = tonumber(etaHours) or 0
    if eta < 0.25 then return "a few minutes" end
    return string.format("~%.1fh", eta)
end

function M.RendezvousQuote(quote, relationship, seed)
    quote = type(quote) == "table" and quote or {}
    local dist = math.max(0, math.floor((tonumber(quote.distance) or 0) + 0.5))
    local etaStr = formatEtaText(quote.etaHours)
    local quota = math.max(0, math.floor(tonumber(quote.minQuota) or 0))
    local waived = quote.isFriend == true or quota <= 0
    local strikes = tonumber(quote.timeWasterCount) or 0
    local personality = tostring(quote.personality or "pragmatic")
    local topic = "rv_quote_default"
    if waived then
        topic = "rv_quote_waived"
    elseif strikes > 0 then
        topic = "rv_quote_strike"
    elseif personality == "cautious" and quote.isNight == true then
        topic = "rv_quote_cautious_night"
    elseif personality == "cautious" and quote.isStorm == true then
        topic = "rv_quote_cautious_storm"
    elseif personality == "route_bound" then
        topic = "rv_quote_route_bound"
    elseif personality == "friendly" then
        topic = "rv_quote_friendly"
    end
    return selectFromDialogue("dt.trader.rendezvous_quote", "trader", "radio", relationship, seed or "rv_quote", nil, {
        topic = topic,
        tokens = {
            dist = tostring(dist),
            eta = etaStr,
            quota = tostring(quota),
        },
    }) or ""
end

local RV_REFUSE_TOPICS = {
    hostile = "rv_refuse_hostile",
    negative_approval = "rv_refuse_negative",
    time_waster_cooldown = "rv_refuse_cooldown",
    time_waster_distrust = "rv_refuse_distrust",
    too_far = "rv_refuse_too_far",
    busy_other_player = "rv_refuse_busy",
    already_en_route = "rv_refuse_already",
    low_trust = "rv_refuse_low_trust",
}

local RV_SIGNAL_REFUSE_REASONS = {
    trader_position_unavailable = true,
    actor_group_not_found = true,
    faction_not_found = true,
    core_actor_missing = true,
    survivor_world_unavailable = true,
    provider_movement_unavailable = true,
    destination_position_not_found = true,
    movement_start_failed = true,
    route_failed = true,
}

local RV_DEAD_CHANNEL_REASONS = {
    actor_retired = true,
    trader_not_found = true,
}

function M.RendezvousRefuse(reason, relationship, seed, intel)
    local r = tostring(reason or "route_failed")
    if RV_DEAD_CHANNEL_REASONS[r] == true then
        return selectFromDialogue("dt.trader.rendezvous_refuse", "trader", "radio", relationship, seed or ("rv_dead:" .. r), nil, {
            topic = "rv_refuse_dead_channel",
        }) or ""
    end
    if RV_SIGNAL_REFUSE_REASONS[r] == true then
        return selectFromDialogue("dt.trader.rendezvous_refuse", "trader", "radio", relationship, seed or ("rv_sig:" .. r), nil, {
            topic = "rv_refuse_signal_lost",
        }) or ""
    end
    local topic = RV_REFUSE_TOPICS[r] or "rv_refuse_default"
    local base = selectFromDialogue("dt.trader.rendezvous_refuse", "trader", "radio", relationship, seed or ("rv_refuse:" .. r), nil, {
        topic = topic,
    }) or ""
    if type(intel) ~= "table" then return base end
    local extra = {}
    local loc = type(intel.currentLocation) == "string" and intel.currentLocation ~= "" and intel.currentLocation or nil
    local dest = type(intel.destinationName) == "string" and intel.destinationName ~= "" and intel.destinationName or nil
    if loc or dest then
        local routeTopic = (loc and dest and "loc_and_dest") or (dest and "dest_only") or "loc_only"
        local routeLine = selectFromDialogue("dt.trader.rv_intel_route", "trader", "radio", relationship, seed or ("rv_route:" .. r), nil, {
            topic = routeTopic,
            tokens = { loc = loc or "", dest = dest or "" },
        })
        if routeLine and routeLine ~= "" then extra[#extra + 1] = routeLine end
    end
    if intel.canBid == true and (tonumber(intel.startingBid) or 0) > 0 then
        local bid = math.floor(tonumber(intel.startingBid))
        local wanted = type(intel.wantedItemLabel) == "string" and intel.wantedItemLabel ~= "" and intel.wantedItemLabel or nil
        local bidTopic = (intel.isOutbid == true and "outbid") or (wanted and "wanted_item") or "cash_only"
        local bidLine = selectFromDialogue("dt.trader.rv_intel_bid", "trader", "radio", relationship, seed or ("rv_bid:" .. r), nil, {
            topic = bidTopic,
            tokens = { bid = tostring(bid), wanted_item = wanted or "" },
        })
        if bidLine and bidLine ~= "" then extra[#extra + 1] = bidLine end
    end
    if #extra > 0 then
        return base ~= "" and (base .. " " .. table.concat(extra, " ")) or table.concat(extra, " ")
    end
    return base
end

function M.RendezvousBidAccepted(fee, dist, relationship, seed)
    local f = math.max(0, math.floor(tonumber(fee) or 0))
    return selectFromDialogue("dt.trader.rendezvous_bid_accepted", "trader", "radio", relationship, seed or "rv_bid_acc", nil, {
        tokens = { fee = tostring(f) },
    }) or ""
end

function M.RendezvousBidHaggle(outcome, fee, relationship, seed)
    local f = math.max(0, math.floor(tonumber(fee) or 0))
    return selectFromDialogue("dt.trader.rendezvous_bid_haggle", "trader", "radio", relationship, seed or "rv_bid_hag", nil, {
        tokens = { fee = tostring(f) },
    }) or ""
end

function M.RendezvousAccept(info, relationship, seed)
    info = type(info) == "table" and info or {}
    local dist = math.max(0, math.floor((tonumber(info.distance) or 0) + 0.5))
    local etaStr = formatEtaText(info.etaHours)
    local quota = math.max(0, math.floor(tonumber(info.minQuota) or 0))
    local waived = quota <= 0
    return selectFromDialogue("dt.trader.rendezvous_accept", "trader", "radio", relationship, seed or "rv_accept", nil, {
        topic = waived and "rv_accept_waived" or "rv_accept_quota",
        tokens = {
            dist = tostring(dist),
            eta = etaStr,
            quota = tostring(quota),
        },
    }) or ""
end

function M.RendezvousDecline(relationship, seed)
    return selectFromDialogue("dt.trader.rendezvous_decline", "trader", "radio", relationship, seed or "rv_decline") or ""
end

function M.RendezvousCallApproaching(meta, relationship, seed)
    meta = type(meta) == "table" and meta or {}
    local dist = math.max(10, math.floor((tonumber(meta.distance) or 140) + 0.5))
    return selectFromDialogue("dt.trader.rv_call_approaching", "trader", "radio", relationship,
        seed or "rv_call_app", nil, {
            tokens = { dist = tostring(dist) },
        }) or ""
end

function M.RendezvousCallArrived(meta, relationship, seed)
    meta = type(meta) == "table" and meta or {}
    local fee = math.max(0, math.floor(tonumber(meta.promisedFee) or 0))
    local quota = math.max(0, math.floor(tonumber(meta.minQuota) or 0))
    local topic = (fee > 0) and "rv_call_arr_fee"
        or ((quota > 0) and "rv_call_arr_quota" or "rv_call_arr_waived")
    return selectFromDialogue("dt.trader.rv_call_arrived", "trader", "radio", relationship,
        seed or "rv_call_arr", nil, {
            topic = topic,
            tokens = {
                fee = tostring(fee),
                quota = tostring(quota),
            },
        }) or ""
end

function M.RendezvousArrival(minQuota, relationship, seed)
    local quota = math.max(0, math.floor(tonumber(minQuota) or 0))
    local waived = quota <= 0
    return selectFromDialogue("dt.trader.rendezvous_arrival", "trader", "in_person", relationship, seed or "rv_arrival", nil, {
        topic = waived and "rv_arrival_waived" or "rv_arrival_quota",
        tokens = {
            quota = tostring(quota),
        },
    }) or ""
end

function M.RendezvousIntercept(route, relationship, seed)
    route = type(route) == "table" and route or {}
    local quota = math.max(0, math.floor(tonumber(route.minQuota) or 0))
    local origQuota = math.max(0, math.floor(tonumber(route.originalMinQuota) or quota))
    local savedDist = math.max(1, math.floor((tonumber(route.distanceSaved) or 0) + 0.5))
    local waived = quota <= 0
    local reduced = (not waived) and (route.quotaReduced == true or quota < origQuota)
    local topic = waived and "rv_intercept_waived"
        or (reduced and "rv_intercept_reduced" or "rv_intercept_quota")
    return selectFromDialogue("dt.trader.rendezvous_intercept", "trader", "in_person", relationship, seed or "rv_intercept", nil, {
        topic = topic,
        tokens = {
            quota = tostring(quota),
            saved_dist = tostring(savedDist),
        },
    }) or ""
end

local RV_PROG_TOPICS = {
    generous = "rv_prog_generous",
    fulfilled = "rv_prog_fulfilled",
    partial = "rv_prog_partial",
    shortfall = "rv_prog_shortfall",
    wasted = "rv_prog_wasted",
}

function M.RendezvousProgress(summary, relationship, seed)
    summary = type(summary) == "table" and summary or {}
    local status = tostring(summary.status or "fulfilled")
    local fulfilled = math.max(0, math.floor(tonumber(summary.fulfilled) or 0))
    local required = math.max(0, math.floor(tonumber(summary.required) or 0))
    local remaining = math.max(0, math.floor(tonumber(summary.remaining) or math.max(0, required - fulfilled)))
    return selectFromDialogue("dt.trader.rendezvous_progress", "trader", "in_person", relationship, seed or ("rv_prog:" .. status), nil, {
        topic = RV_PROG_TOPICS[status] or "rv_prog_default",
        tokens = {
            fulfilled = tostring(fulfilled),
            quota = tostring(required),
            remaining = tostring(remaining),
        },
    }) or ""
end

local HAGGLE_OUTCOME_POOLS = {
    empty_counter = "dt.trader.haggle_empty_counter",
    radio_blocked = "dt.trader.haggle_radio_blocked",
    accepted = "dt.trader.haggle_accepted",
    counter = "dt.trader.haggle_counter",
    counter_accepted = "dt.trader.haggle_counter_accepted",
    rejected = "dt.trader.haggle_rejected",
    walked_away = "dt.trader.haggle_walkaway",
    locked = "dt.trader.haggle_locked",
}

function M.FormatHaggleReply(result, relationship, seed)
    result = type(result) == "table" and result or {}
    local outcome = tostring(result.outcome or "rejected")
    local poolID = HAGGLE_OUTCOME_POOLS[outcome] or "dt.trader.haggle_rejected"
    local pct = math.floor(((tonumber(result.appliedDiscount or result.discount) or 0) * 100) + 0.5)
    local cpct = math.floor(((tonumber(result.counterDiscount) or 0) * 100) + 0.5)
    local tokens = {
        pct = tostring(math.max(1, pct)),
        counter_pct = tostring(math.max(1, cpct)),
    }
    if type(result.wantedItemName) == "string" and result.wantedItemName ~= "" then
        tokens.wanted_item = result.wantedItemName
    end
    local reasonTag = tostring(result.reasonTag or "default")
    local topic = reasonTag
    if outcome == "rejected" and result.lastWarning == true then
        topic = (reasonTag == "greedy") and "greedy_warning" or "last_warning"
    end
    local line = selectFromDialogue(poolID, "trader", "in_person", relationship,
        tostring(seed or ("haggle:" .. outcome)), nil, {
            topic = topic,
            tokens = tokens,
        })
    if line and line ~= "" then return line end
    if type(result.replyText) == "string" and result.replyText ~= "" then
        return result.replyText
    end
    return ""
end

function M.FormatRadioCallsign(freqKhz)
    local khz = tonumber(freqKhz)
    if khz and khz > 0 then
        return string.format("%.1f MHz", khz / 1000.0)
    end
    return nil
end

function M.SignalStrength(signalInfo)
    if type(signalInfo) ~= "table" then return 1.0 end
    local q = tonumber(signalInfo.quality) or tonumber(signalInfo.strength)
    if q ~= nil then
        if q > 1 then q = q / 100.0 end
        return math.max(0, math.min(1, q))
    end
    local state = string.lower(tostring(signalInfo.state or signalInfo.quality or signalInfo.label or ""))
    if state == "weak" or state == "poor" or state == "static" then return 0.25 end
    if state == "fair" or state == "degraded" then return 0.55 end
    return 1.0
end

function M.ApplySignalFlavor(text, signalInfo, seed)
    if type(text) ~= "string" or text == "" then return text end
    local quality = M.SignalStrength(signalInfo)
    if quality >= 0.45 then return text end
    local suffix = selectFromDialogue("dt.radio.signal_static", "trader", "radio", nil, seed or "sig_static")
    if suffix and suffix ~= "" then
        return text .. " " .. suffix
    end
    return text
end

return M
