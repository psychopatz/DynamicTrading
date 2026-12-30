-- Dynamic Trading UI Detail & Settlement Pulse Providers for Core's Unified
-- World Events Window. Contributes market price multipliers, Wanted goods,
-- specialist caravan draw, active local dt-market:* micro events, and settlement
-- market pulse lines with zero Core -> DT coupling. Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Sync = require "PsychopatzCore/WorldEvents/PsychopatzWorldEventsSync"

DTCommon = DTCommon or {}
DTCommon.WorldEventsUIProvider = DTCommon.WorldEventsUIProvider or {}
local Provider = DTCommon.WorldEventsUIProvider

local function formatModifiers(modifiers)
    if type(modifiers) ~= "table" or #modifiers == 0 then return nil end
    local parts = {}
    for i = 1, math.min(#modifiers, 5) do
        local m = modifiers[i]
        local tag = tostring(m.marketTag or "")
        local pm = tonumber(m.priceMultiplier) or 1.0
        if tag ~= "" and tag ~= "CaravanRisk" then
            local pct = math.floor((pm - 1.0) * 100 + 0.5)
            if pct ~= 0 then
                parts[#parts + 1] = string.format("%s %s%d%%", tag, pct > 0 and "+" or "", pct)
            end
        end
    end
    return #parts > 0 and table.concat(parts, ", ") or nil
end

function Provider.BuildDetailSection(ev, def, ctx)
    local lines = {}
    local extMod = rawget(DTCommon, "CoreWorldEventExtensions")
    local dtExt = (extMod and type(extMod.InferForArchetype) == "function" and extMod.InferForArchetype(def))
        or (type(def) == "table" and type(def.extensions) == "table" and def.extensions["dt.market"]) or nil
    local modifiers = type(dtExt) == "table" and dtExt.modifiers or nil
    if not modifiers then
        local proj = rawget(DTCommon, "CoreWorldEventProjection")
        if proj and type(proj.Internal) == "table" and type(proj.Internal.buildModifiers) == "function" then
            modifiers = proj.Internal.buildModifiers(ev)
        end
    end

    local priceLine = formatModifiers(modifiers)
    if priceLine then lines[#lines + 1] = "Market Prices: " .. priceLine end

    if type(dtExt) == "table" and type(dtExt.wanted) == "table" and #dtExt.wanted > 0 then
        local bonusPct = math.floor(((tonumber(dtExt.wantedBonus) or 1.2) - 1.0) * 100 + 0.5)
        lines[#lines + 1] = string.format("Wanted Goods: %s (+%d%%)", table.concat(dtExt.wanted, ", "), bonusPct)
    end

    local rewards = type(def) == "table" and type(def.resolution) == "table" and def.resolution.rewards or nil
    if type(rewards) == "table" and (tonumber(rewards.traderTrustDelta) or 0) > 0 then
        lines[#lines + 1] = string.format("Relief Reward: +%d Trader Trust", math.floor(rewards.traderTrustDelta + 0.5))
    end

    local bias = type(dtExt) == "table" and type(dtExt.caravanRoutingBias) == "table" and dtExt.caravanRoutingBias or nil
    if bias and type(bias.preferArchetypes) == "table" and #bias.preferArchetypes > 0 then
        lines[#lines + 1] = "Draws Caravans: " .. table.concat(bias.preferArchetypes, ", ")
    end

    local marketEvents = rawget(DTCommon, "MarketEvents")
    if ev and ev.scope == "settlement" and ev.scopeID and marketEvents and type(marketEvents.ListActive) == "function" then
        local localEvs = marketEvents.ListActive(ev.scopeID, nil, { now = ctx and ctx.nowHours }) or {}
        local microNames = {}
        for i = 1, #localEvs do
            local lev = localEvs[i]
            if lev and string.sub(tostring(lev.eventID or ""), 1, 10) == "dt-market:" then
                local target = (type(lev.params) == "table" and (lev.params.targetLabel or lev.params.targetKey)) or lev.type
                microNames[#microNames + 1] = tostring(lev.type) .. " (" .. tostring(target) .. ")"
            end
        end
        if #microNames > 0 then
            lines[#lines + 1] = "Local Market Micro-Events: " .. table.concat(microNames, "; ")
        end
    end

    if #lines == 0 then return nil end
    return { title = "Market Impact (Dynamic Trading)", lines = lines }
end

function Provider.BuildSettlementPulse(comm, ctx)
    if type(comm) ~= "table" or not comm.id then return nil end
    local mSvc = rawget(DTCommon, "SettlementMarket")
    if not mSvc or type(mSvc.Get) ~= "function" then return nil end
    local market = mSvc.Get(comm.id)
    if type(market) ~= "table" then return nil end

    local lines = {}
    local wealthPct = math.floor((tonumber(market.wealth) or 0.5) * 100 + 0.5)
    local treasury = math.floor(tonumber(market.treasury) or 0)
    lines[#lines + 1] = string.format("Market Wealth: %d%% | Treasury: $%d", wealthPct, treasury)

    local bestCat, bestGap = nil, -99
    local catKeys = {}
    for k in pairs(market.categories or {}) do catKeys[#catKeys + 1] = tostring(k) end
    PC_Util.sort(catKeys, PC_Util.compareStringAsc)
    for i = 1, #catKeys do
        local c = market.categories[catKeys[i]]
        if type(c) == "table" then
            local gap = (tonumber(c.demand) or 0.5) - (tonumber(c.supply) or 0.5)
            if gap > bestGap then bestGap, bestCat = gap, catKeys[i] end
        end
    end
    if bestCat and bestGap >= 0.15 then
        lines[#lines + 1] = string.format("Top Market Need: %s (+%d%% pressure)", bestCat, math.floor(bestGap * 100 + 0.5))
    end

    -- Live Arbitrage Hint: if this settlement has a surplus in a category that
    -- another known settlement urgently needs, surface a 1-line trade opportunity.
    if type(mSvc.List) == "function" then
        local allMarkets = mSvc.List(32) or {}
        local bestArb = nil
        local dir = rawget(DTCommon, "SettlementDirectory")
        for i = 1, #catKeys do
            local catName = catKeys[i]
            local localCat = market.categories[catName]
            local localSurplus = type(localCat) == "table"
                and ((tonumber(localCat.supply) or 0.5) - (tonumber(localCat.demand) or 0.5)) or 0
            if localSurplus >= 0.18 then
                for j = 1, #allMarkets do
                    local other = allMarkets[j]
                    local otherID = other and (other.settlementID or other.id) or nil
                    if otherID and tostring(otherID) ~= tostring(comm.id) and type(other.categories) == "table" then
                        local oc = other.categories[catName]
                        local otherGap = type(oc) == "table"
                            and ((tonumber(oc.demand) or 0.5) - (tonumber(oc.supply) or 0.5)) or 0
                        local spread = localSurplus + otherGap
                        if otherGap >= 0.22 and (not bestArb or spread > bestArb.spread) then
                            local otherEntry = dir and type(dir.Get) == "function" and dir.Get(otherID) or nil
                            bestArb = {
                                category = catName,
                                targetName = (otherEntry and otherEntry.name) or tostring(otherID),
                                pct = math.floor(otherGap * 100 + 0.5),
                                spread = spread,
                            }
                        end
                    end
                end
            end
        end
        if bestArb then
            lines[#lines + 1] = string.format(
                "Arbitrage: Buy %s here -> %s (+%d%% demand)",
                bestArb.category, bestArb.targetName, bestArb.pct
            )
        end
    end

    local marketEvents = rawget(DTCommon, "MarketEvents")
    if marketEvents and type(marketEvents.ListActive) == "function" then
        local active = marketEvents.ListActive(comm.id, nil, { now = ctx and ctx.nowHours }) or {}
        local microCount = 0
        for i = 1, #active do
            if string.sub(tostring(active[i].eventID or ""), 1, 10) == "dt-market:" then
                microCount = microCount + 1
            end
        end
        if microCount > 0 then
            lines[#lines + 1] = "Active Local Gluts/Shortages: " .. tostring(microCount)
        end
    end
    return { lines = lines }
end

function Provider.Install()
    if Sync and type(Sync.RegisterDetailProvider) == "function" then
        Sync.RegisterDetailProvider("dt.market", Provider.BuildDetailSection)
    end
    if Sync and type(Sync.RegisterSettlementPulseProvider) == "function" then
        Sync.RegisterSettlementPulseProvider("dt.market", Provider.BuildSettlementPulse)
    end
    Provider.installed = true
    return true
end

Provider.Install()

return Provider
