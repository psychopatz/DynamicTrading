-- Dynamic Wanted Order generator for DynamicTrading settlements and traders.
-- Surfaces 2-3 high-priority items/categories from active shortages, highest
-- demand-supply gaps, and caravan upkeep pressure. Buyback stays capped by
-- TraderStock's no-arbitrage invariant.

DTCommon = DTCommon or {}
DTCommon.WantedOrders = DTCommon.WantedOrders or {}

local Wanted = DTCommon.WantedOrders

Wanted.VERSION = 1
Wanted.MAX_ORDERS = 3

local function _sortScoreDesc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return tostring(a.selector) < tostring(b.selector)
end

local function sortList(list, cmp)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then sorter(list, cmp) else table.sort(list, cmp) end
end

local function prettyLabel(selector, fallback)
    if fallback and tostring(fallback) ~= "" then return tostring(fallback) end
    local text = tostring(selector or "")
    text = string.gsub(text, "^item:", "")
    text = string.gsub(text, "^sub:", "")
    text = string.gsub(text, "^cat:", "")
    text = string.gsub(text, "^tag:", "")
    text = string.gsub(text, "^[^%.]+%.", "")
    text = string.gsub(text, "_", " ")
    return text ~= "" and text or "Supplies"
end

function Wanted.GenerateForSettlement(settlementID, options)
    options = type(options) == "table" and options or {}
    local id = tostring(settlementID or "")
    if id == "" then return {} end
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local market = options.market
        or (mSvc and type(mSvc.Get) == "function" and mSvc.Get(id) or nil)
    if type(market) ~= "table" then return {} end

    local scored = {}
    local seen = {}

    local function pushOrder(selector, label, score, bonusBuyback, reason)
        if not selector or selector == "" or seen[selector] then return end
        seen[selector] = true
        scored[#scored + 1] = {
            selector = selector,
            label = prettyLabel(selector, label),
            score = tonumber(score) or 0,
            bonusBuyback = math.max(0.85, math.min(1.15, tonumber(bonusBuyback) or 0.95)),
            reason = reason or "high_demand",
        }
    end

    -- 1. Active shortage / wanted events take top Wanted priority (100% registry + modifier driven)
    local evReg = rawget(DTCommon, "MarketEvents")
    local defReg = rawget(DTCommon, "MarketEventRegistry")
    if evReg and type(evReg.ListActive) == "function" then
        local active = evReg.ListActive(id, nil, options) or {}
        for i = 1, #active do
            local ev = active[i]
            if type(ev) == "table" then
                local arch = defReg and type(defReg.Get) == "function" and defReg.Get(ev.type) or nil
                local mod = type(ev.modifiers) == "table" and ev.modifiers[1] or nil
                local modIsShortage = type(mod) == "table"
                    and (tonumber(mod.supplyDelta) or 0) < 0
                    and (tonumber(mod.priceMultiplier) or 1) > 1.0
                if (arch and arch.wanted == true) or modIsShortage then
                    local p = type(ev.params) == "table" and ev.params or {}
                    local sel = mod and mod.marketTag or nil
                    if sel then
                        local isItemSel = string.sub(tostring(sel), 1, 5) == "item:"
                        local bonus = (arch and tonumber(arch.wantedBonus))
                            or (isItemSel and 1.15 or 1.00)
                        local imp = tonumber(arch and arch.importance)
                            or tonumber(ev.presentation and ev.presentation.importance) or 2
                        pushOrder(sel, p.targetLabel, 100 + imp * 10 + (isItemSel and 20 or 0),
                            bonus, tostring(ev.type or "shortage"))
                    end
                end
            end
        end
    end

    -- 2. Scarcity itemFlows (flow < -0.5)
    local gateway = rawget(DTCommon, "MarketSenseGateway")
    for ft, fVal in pairs(market.itemFlows or {}) do
        local num = type(fVal) == "table" and (tonumber(fVal.flow or fVal.f) or 0) or (tonumber(fVal) or 0)
        if num <= -0.5 then
            local meta = gateway and type(gateway.GetItemMeta) == "function" and gateway.GetItemMeta(ft) or nil
            pushOrder("item:" .. ft, meta and meta.displayName or nil, 60 + math.abs(num) * 5, 1.05, "item_scarcity")
        end
    end

    -- 3. Highest demand - supply categories
    for cat, state in pairs(market.categories or {}) do
        if type(state) == "table" then
            local sup = tonumber(state.supply) or 0.5
            local dem = tonumber(state.demand) or 0.5
            local gap = dem - sup
            if gap > 0.08 then
                pushOrder("cat:" .. tostring(cat), tostring(cat), 20 + gap * 40, 0.92, "high_demand")
            end
        end
    end

    sortList(scored, _sortScoreDesc)
    local out = {}
    local limit = math.max(1, math.min(Wanted.MAX_ORDERS, tonumber(options.limit) or Wanted.MAX_ORDERS))
    for i = 1, math.min(#scored, limit) do
        out[i] = scored[i]
    end

    if options.commit == true and mSvc and type(mSvc.Commit) == "function" then
        local tags = {}
        for i = 1, #out do tags[i] = out[i].selector end
        market.wantedTags = tags
        mSvc.Commit(id, market, market.revision)
    end
    return out
end

function Wanted.FormatSummary(orders)
    if type(orders) ~= "table" or #orders == 0 then return nil end
    local labels = {}
    for i = 1, math.min(#orders, Wanted.MAX_ORDERS) do
        local o = orders[i]
        if type(o) == "table" and o.label then
            labels[#labels + 1] = tostring(o.label)
        elseif type(o) == "string" then
            labels[#labels + 1] = prettyLabel(o)
        end
    end
    if #labels == 0 then return nil end
    return table.concat(labels, ", ")
end

return Wanted
