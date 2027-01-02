-- Self-registering DynamicTrading market gossip definitions on top of
-- PsychopatzCore.Gossip (inflation, deflation, and player market-crash rumors).
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
local Gossip = PC_Util.optionalRequire("PsychopatzCore/WorldKnowledge/PC_Gossip")
if type(Gossip) ~= "table" then
    Gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
end

DTCommon = DTCommon or {}
DTCommon.Gossip = DTCommon.Gossip or {}

local DTGossip = DTCommon.Gossip

local EVENT_TO_GOSSIP_TOPIC = {
    item_glut = "dt.market.item_crash",
    item_shortage = "dt.market.item_inflation",
    category_surplus = "dt.market.category_crash",
    category_shortage = "dt.market.category_inflation",
    player_greedy = "dt.player.greedy",
    player_fair_dealer = "dt.player.fair_dealer",
    player_time_waster = "dt.player.time_waster",
}

DTGossip.MAX_HOPS = 3
DTGossip.SPREAD_COOLDOWN_HOURS = 6
DTGossip.MAX_CARAVAN_RUMORS = 8
DTGossip.BASE_SPREAD_BATCH = 2
DTGossip._spreadCooldowns = DTGossip._spreadCooldowns or {}

local function isSpreadDebugEnabled()
    local dbg = PsychopatzCore and PsychopatzCore.Debug or nil
    if dbg and type(dbg.IsCategoryEnabled) == "function" then
        local ok, on = pcall(dbg.IsCategoryEnabled, "dt.gossip_spread")
        if ok and on == true then return true end
    end
    if DTCommon and DTCommon.Debug and type(DTCommon.Debug.IsEnabled) == "function" then
        local ok, on = pcall(DTCommon.Debug.IsEnabled, "gossip_spread")
        if ok and on == true then return true end
    end
    return false
end

local function logSpread(msg)
    if not isSpreadDebugEnabled() then return end
    PC_Log.Raw("[DT][GOSSIP] " .. tostring(msg))
end

local function installDefinitions()
    if DTGossip._installed or not Gossip or type(Gossip.RegisterTemplate) ~= "function" then
        return DTGossip._installed == true
    end
    DTGossip._installed = PC_Util.optionalRequire("DTCommon/Definitions/Gossip/MarketGossip") ~= nil
    return DTGossip._installed
end

local function resolveSettlementLabel(settlementID)
    local id = tostring(settlementID or "")
    local ctx = DTCommon and DTCommon.TraderConvoContext or nil
    if ctx and type(ctx.PlaceName) == "function" then
        local name = ctx.PlaceName(id)
        if name and name ~= "" then return tostring(name) end
    end
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if dir and type(dir.Get) == "function" then
        local entry = dir.Get(id)
        if entry and entry.name and entry.name ~= "" then return tostring(entry.name) end
    end
    return id ~= "" and id or "town"
end

function DTGossip.EmitMarketEvent(ev, settlementID, extra, now)
    if not installDefinitions() or not Gossip or type(Gossip.Emit) ~= "function" then
        return nil
    end
    if type(ev) ~= "table" then return nil end
    local topic = EVENT_TO_GOSSIP_TOPIC[tostring(ev.type or "")]
    if not topic then return nil end
    extra = type(extra) == "table" and extra or {}
    local targetLabel = tostring(extra.targetLabel or (ev.params and ev.params.targetLabel) or (ev.params and ev.params.targetKey) or "goods")
    local settlementLabel = resolveSettlementLabel(settlementID)
    local culprit = (extra.actorHint and tostring(extra.actorHint) ~= "") and tostring(extra.actorHint) or nil
    return Gossip.Emit({
        event = topic,
        topic = topic,
        settlementID = tostring(settlementID or ""),
        factID = ev.eventID,
        timestamp = tonumber(now) or 0,
        seed = tostring(ev.eventID or settlementID or "") .. ":" .. tostring(math.floor(tonumber(now) or 0)),
        args = {
            item = targetLabel,
            settlement = settlementLabel,
            culprit = culprit,
        },
        context = {
            culprit = culprit,
            cause = extra.cause,
            eventType = ev.type,
        },
    })
end

function DTGossip.GetRecentMarketRumors(settlementID, limit)
    if not installDefinitions() or not Gossip or type(Gossip.GetRecent) ~= "function" then
        return {}
    end
    return Gossip.GetRecent({
        settlementID = settlementID and tostring(settlementID) or nil,
        limit = tonumber(limit) or 5,
    })
end

function DTGossip.EmitPlayerReputation(kind, culprit, settlementID, now)
    if not installDefinitions() or not Gossip or type(Gossip.Emit) ~= "function" then
        return nil
    end
    local topic = EVENT_TO_GOSSIP_TOPIC[tostring(kind or "")]
    if not topic then return nil end
    local settlementLabel = resolveSettlementLabel(settlementID)
    culprit = (culprit and tostring(culprit) ~= "") and tostring(culprit) or "a drifter"
    return Gossip.Emit({
        event = topic,
        topic = topic,
        settlementID = settlementID and tostring(settlementID) or nil,
        timestamp = tonumber(now) or 0,
        seed = tostring(kind) .. ":" .. culprit .. ":" .. tostring(math.floor(tonumber(now) or 0)),
        args = { culprit = culprit, settlement = settlementLabel },
        context = { culprit = culprit, kind = kind },
    })
end

-- Lightweight, event-driven rumor spread on caravan settlement arrival.
-- Copies up to 2 (or 3 if Chatty) newest rumors across towns with hop cap 3
-- and 6h cooldown per (trader, settlement). Zero polling, zero O(n^2) scans.
function DTGossip.SpreadOnArrival(traderID, settlementID, now, record)
    if not installDefinitions() or not Gossip or type(Gossip.GetRecent) ~= "function" then
        return 0, "gossip_unavailable"
    end
    traderID = tostring(traderID or "")
    settlementID = tostring(settlementID or "")
    now = tonumber(now) or 0
    if traderID == "" or settlementID == "" then return 0, "invalid_args" end

    local cdKey = traderID .. "|" .. settlementID
    local nextAllowed = DTGossip._spreadCooldowns[cdKey] or 0
    if now < nextAllowed then
        logSpread("skip reason=cooldown trader=" .. traderID .. " settlement=" .. settlementID)
        return 0, "cooldown"
    end
    DTGossip._spreadCooldowns[cdKey] = now + DTGossip.SPREAD_COOLDOWN_HOURS

    local batchLimit = DTGossip.BASE_SPREAD_BATCH
    local tradeTraits = rawget(DTCommon, "TradeTraits")
    local traits = (type(record) == "table" and (record.traits or (record.ca and record.ca.traits))) or nil
    local chattyBonus = false
    if tradeTraits and type(tradeTraits.GetCommerceModifiers) == "function" and type(traits) == "table" then
        local mods = tradeTraits.GetCommerceModifiers(traits)
        if (tonumber(mods.gossipShareMult) or 1.0) > 1.1 then
            batchLimit = batchLimit + 1
            chattyBonus = true
        end
    end

    local recent = Gossip.GetRecent({ limit = 16 })
    if #recent == 0 then return 0, "empty" end
    local ca = type(record) == "table" and type(record.ca) == "table" and record.ca or {}
    local known = type(ca.knownRumors) == "table" and ca.knownRumors or {}
    local knownSet = {}
    for i = 1, #known do
        local k = known[i]
        if type(k) == "table" and k.factID then knownSet[tostring(k.factID)] = true end
    end

    local spread = 0
    local fromTown = (type(ca.recentSettlements) == "table" and ca.recentSettlements[1]) or settlementID
    for i = 1, #recent do
        if spread >= batchLimit then break end
        local rec = recent[i]
        local factID = rec and rec.factID and tostring(rec.factID) or nil
        local hops = tonumber(rec and rec.hops) or 0
        if factID and not knownSet[factID] then
            if hops >= DTGossip.MAX_HOPS then
                logSpread("skip reason=hop_cap trader=" .. traderID .. " fact=" .. factID .. " hops=" .. tostring(hops))
            elseif rec.settlementID ~= settlementID then
                known[#known + 1] = {
                    factID = factID,
                    event = rec.event,
                    originSettlementID = rec.settlementID,
                    heardAt = settlementID,
                    hops = hops + 1,
                    text = rec.text,
                    culprit = rec.args and rec.args.culprit or nil,
                }
                while #known > DTGossip.MAX_CARAVAN_RUMORS do
                    table.remove(known, 1)
                end
                knownSet[factID] = true
                spread = spread + 1
                logSpread("spread trader=" .. traderID
                    .. " from=" .. tostring(rec.settlementID or fromTown)
                    .. " to=" .. settlementID
                    .. " fact=" .. factID
                    .. " hops=" .. tostring(hops + 1) .. "/" .. tostring(DTGossip.MAX_HOPS)
                    .. (chattyBonus and " chatty=true" or "")
                    .. ((rec.args and rec.args.culprit) and (" culprit=" .. tostring(rec.args.culprit)) or ""))
            end
        elseif factID and knownSet[factID] then
            logSpread("skip reason=already_known trader=" .. traderID .. " fact=" .. factID)
        end
    end
    if type(record) == "table" and spread > 0 then
        record.ca = record.ca or {}
        record.ca.knownRumors = known
    end
    return spread, spread > 0 and "spread" or "no_new_rumors"
end

installDefinitions()

return DTGossip
