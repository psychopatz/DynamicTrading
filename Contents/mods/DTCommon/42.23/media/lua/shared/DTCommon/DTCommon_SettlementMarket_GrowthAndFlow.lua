-- Owner: DTCommon.SettlementMarket
-- Responsibility: Organic community growth/shocks, exponential market recovery, and per-item trade flow spillover.
-- Public API: Attach(Registry, I) attaches ApplyCommunityGrowth, Recover, ApplyTradeFlow.

local Module = {}

local GROWTH_RESOURCE_TO_CATEGORY = {
    food = "Food",
    water = "Liquid",
    medical = "Medical",
    medicine = "Medical",
    materials = "Building",
    supplies = "Resource",
    tools = "Tool",
    ammunition = "Weapon",
}

function Module.Attach(Registry, I)
    local authority = I.authority
    local boundedID = I.boundedID
    local marketData = I.marketData
    local clamp = I.clamp
    local sortedKeys = I.sortedKeys
    local MAX_TIMESTAMP = I.MAX_TIMESTAMP
    local getSchema = I.getSchema
    local getProfiles = I.getProfiles

    -- Single server-authoritative seam for organic settlement growth and shocks
    -- driven by PH scavenging, resident trading excursions, player trades, or raids.
    function Registry.ApplyCommunityGrowth(settlementID, spec, options)
        if not authority() then return nil, "server_authority_required" end
        local id = boundedID(settlementID)
        if id == "" then return nil, "settlement_id_required" end
        local current = Registry.Get(id)
        if not current then return nil, "market_not_found" end
        spec = type(spec) == "table" and spec or {}
        options = type(options) == "table" and options or {}

        local wealthDelta = clamp(spec.wealthDelta, -0.25, 0.25, 0)
        local treasuryDelta = math.floor(tonumber(spec.treasuryDelta) or 0)
        local nextCats = {}
        for k, v in pairs(current.categories or {}) do
            nextCats[k] = { supply = v.supply, demand = v.demand }
        end

        local changed = false
        if type(spec.yields) == "table" then
            for resKey, rawAmt in pairs(spec.yields) do
                local amt = tonumber(rawAmt) or 0
                local cat = GROWTH_RESOURCE_TO_CATEGORY[string.lower(tostring(resKey or ""))]
                    or (nextCats[tostring(resKey)] and tostring(resKey))
                if cat and amt ~= 0 then
                    local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                    local shift = clamp(amt * 0.012, -0.18, 0.18, 0)
                    local ns = clamp(curCat.supply + shift, 0.05, 0.98, 0.5)
                    local nd = clamp(curCat.demand - shift * 0.85, 0.05, 0.98, 0.5)
                    if ns ~= curCat.supply or nd ~= curCat.demand then changed = true end
                    nextCats[cat] = { supply = ns, demand = nd }
                end
            end
        end

        if type(spec.categories) == "table" then
            for cat, delta in pairs(spec.categories) do
                if type(delta) == "table" then
                    local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                    local ns = clamp(curCat.supply + clamp(delta.supplyDelta, -0.35, 0.35, 0), 0.05, 0.98, 0.5)
                    local nd = clamp(curCat.demand + clamp(delta.demandDelta, -0.35, 0.35, 0), 0.05, 0.98, 0.5)
                    if ns ~= curCat.supply or nd ~= curCat.demand then changed = true end
                    nextCats[cat] = { supply = ns, demand = nd }
                end
            end
        end

        local nextWealth = clamp((tonumber(current.wealth) or 0.5) + wealthDelta, 0.15, 0.95, 0.5)
        if nextWealth ~= current.wealth then changed = true end

        local curTreasury = math.max(0, math.floor(tonumber(current.treasury) or 0))
        local nextTreasury = math.max(0, math.min(50000, curTreasury + treasuryDelta))
        if nextTreasury ~= curTreasury then changed = true end

        local now = tonumber(options.now or spec.now)
        local nextUpdated = now and clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt)
            or current.lastUpdateAt
        if not changed and nextUpdated == current.lastUpdateAt then
            return current, false
        end

        local candidate = {
            profileID = current.profileID,
            wealth = nextWealth,
            treasury = nextTreasury,
            lastUpdateAt = nextUpdated,
            categories = nextCats,
            itemFlows = current.itemFlows,
            wantedTags = current.wantedTags,
        }
        local committed, reason = Registry.Commit(id, candidate, options.expectedRevision or current.revision)
        if not committed then return nil, reason end
        return committed, true
    end

    function Registry.Recover(settlementID, elapsedHours, options)
        local Schema = getSchema()
        local Profiles = getProfiles()
        local id = boundedID(settlementID)
        options = type(options) == "table" and options or {}
        local current = Registry.Get(id)
        if not current then return nil, "market_not_found" end
        local profile = Profiles and type(Profiles.Get) == "function" and Profiles.Get(current.profileID) or nil
        profile = profile or { wealth = 0.5, categories = {} }

        local hours = tonumber(elapsedHours or options.elapsedHours)
        local now = tonumber(options.now)
        if hours == nil and now ~= nil then
            hours = math.max(0, now - current.lastUpdateAt)
        end
        hours = clamp(hours, 0, MAX_TIMESTAMP, 0)
        local halfLifeCat = clamp(options.halfLifeHours, 1, 720, 48)
        local halfLifeItem = clamp(options.itemHalfLifeHours, 1, 720, 36)
        local factor
        if options.recoveryRate ~= nil then
            local rate = clamp(options.recoveryRate, 0, 1, 0.1)
            factor = 1.0 - math.exp(-hours * rate)
        else
            factor = 1.0 - math.exp((-0.6931471805599453 * hours) / halfLifeCat)
        end
        if factor > 1 then factor = 1 elseif factor < 0 then factor = 0 end
        if now == nil then now = current.lastUpdateAt + hours end
        now = clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt)

        local categories = {}
        for key, value in pairs(current.categories or {}) do categories[key] = value end
        for key, value in pairs(profile.categories or {}) do categories[key] = categories[key] or value end

        local flowMod = rawget(DTCommon, "ItemFlow")
        local nextFlows = current.itemFlows
        local flowsChanged = false
        if flowMod and type(flowMod.DecayMap) == "function" and type(current.itemFlows) == "table" then
            nextFlows, flowsChanged = flowMod.DecayMap(current.itemFlows, hours, halfLifeItem)
        end

        local changed = false
        local nextTreasury = current.treasury
        if tonumber(current.treasury) and tonumber(current.targetTreasury or current.treasury) then
            local gateway = rawget(DTCommon, "MarketSenseGateway")
            local priceScale = (gateway and type(gateway.GetPriceScaleFactor) == "function")
                and (tonumber(gateway.GetPriceScaleFactor()) or 1.0) or 1.0
            local targetTreasury = tonumber(current.targetTreasury)
                or math.max(500, math.floor((current.wealth or 0.5) * 8000 * priceScale + 0.5))
            local recoveredTreasury = math.floor(current.treasury + (targetTreasury - current.treasury) * factor + 0.5)
            if recoveredTreasury ~= current.treasury then
                nextTreasury = math.max(0, recoveredTreasury)
                changed = true
            end
        end

        local candidate = {
            profileID = current.profileID,
            wealth = current.wealth + (profile.wealth - current.wealth) * factor,
            treasury = nextTreasury,
            itemFlows = nextFlows,
            wantedTags = current.wantedTags,
            lastUpdateAt = now,
            categories = {},
        }
        if flowsChanged then changed = true end
        if candidate.wealth ~= current.wealth then changed = true end
        local keys = sortedKeys(categories)
        for index = 1, math.min(#keys, Schema.MAX_CATEGORIES) do
            local key = keys[index]
            local source = current.categories[key] or { supply = 0.5, demand = 0.5 }
            local target = Profiles and Profiles.Baseline and Profiles.Baseline(current.profileID, key)
                or { supply = 0.5, demand = 0.5 }
            local value = {
                supply = clamp(source.supply + (target.supply - source.supply) * factor, 0, 1, 0.5),
                demand = clamp(source.demand + (target.demand - source.demand) * factor, 0, 1, 0.5),
            }
            if value.supply ~= source.supply or value.demand ~= source.demand then changed = true end
            candidate.categories[key] = value
        end
        if now ~= current.lastUpdateAt then changed = true end
        if not changed then return current, false end
        local committed, reason = Registry.Commit(id, candidate, current.revision)
        if not committed then return nil, reason end
        return committed, true
    end

    function Registry.ApplyTradeFlow(settlementID, buyRows, sellRows, options)
        if not authority() then return nil, "server_authority_required" end
        local id = boundedID(settlementID)
        if id == "" then return nil, "settlement_id_required" end
        local current = Registry.Get(id)
        if not current then return nil, "market_not_found" end
        options = type(options) == "table" and options or {}

        local flowMod = rawget(DTCommon, "ItemFlow")
        if not flowMod or type(flowMod.RecordDelta) ~= "function" then
            return current, false
        end
        local gateway = rawget(DTCommon, "MarketSenseGateway")
        local spillover = flowMod.CATEGORY_SPILLOVER or 0.20

        local nextFlows = flowMod.CopyMap(current.itemFlows)
        local nextCats = {}
        for k, v in pairs(current.categories or {}) do
            nextCats[k] = { supply = v.supply, demand = v.demand }
        end

        local changed = false
        local touchedItems = {}

        local function applyRows(rows, op)
            if type(rows) ~= "table" then return end
            for i = 1, #rows do
                local r = rows[i]
                local ft = type(r) == "table" and tostring(r.fullType or "") or ""
                local qty = type(r) == "table" and math.max(0, math.floor(tonumber(r.quantity) or 0)) or 0
                if ft ~= "" and qty > 0 then
                    local meta = gateway and type(gateway.GetItemMeta) == "function"
                        and gateway.GetItemMeta(ft)
                        or (gateway and type(gateway.Get) == "function" and gateway.Get(ft) or nil)
                    local stockMax = meta and type(meta.stock) == "table" and meta.stock.max or 4
                    local updatedFlow, delta = flowMod.RecordDelta(nextFlows, ft, qty, op, stockMax)
                    if delta ~= 0 then
                        changed = true
                        touchedItems[ft] = updatedFlow
                        local cat = meta and meta.category or (r.category or nil)
                        if cat and cat ~= "" then
                            local curCat = nextCats[cat] or { supply = 0.5, demand = 0.5 }
                            local catShift = delta * spillover * 0.08
                            curCat.supply = clamp(curCat.supply + catShift, 0, 1, 0.5)
                            curCat.demand = clamp(curCat.demand - catShift, 0, 1, 0.5)
                            nextCats[cat] = curCat
                        end
                    end
                end
            end
        end

        applyRows(sellRows, "SELL")
        applyRows(buyRows, "BUY")

        if not changed then return current, false, touchedItems end

        local now = tonumber(options.now)
        local candidate = {
            profileID = current.profileID,
            wealth = current.wealth,
            treasury = current.treasury,
            lastUpdateAt = now and clamp(now, current.lastUpdateAt, MAX_TIMESTAMP, current.lastUpdateAt) or current.lastUpdateAt,
            categories = nextCats,
            itemFlows = nextFlows,
            wantedTags = current.wantedTags,
        }
        local data = marketData()
        if data and data.markets and data.markets[id] then
            local committed, reason = Registry.Commit(id, candidate, current.revision)
            if not committed then return nil, reason end
            return committed, true, touchedItems
        end
        return nil, "market_not_found"
    end
end

return Module
