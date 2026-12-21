-- Sparse per-settlement item flow ledger with hyperbolic pressure curve,
-- tick-independent exponential decay, and exact marginal batch integration.
-- Kahlua2-safe Lua 5.1: zero closures in hot paths, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.ItemFlow = DTCommon.ItemFlow or {}

local ItemFlow = DTCommon.ItemFlow

ItemFlow.VERSION = 1
ItemFlow.MAX_ENTRIES = 32
ItemFlow.DEFAULT_HALF_LIFE_HOURS = 36
ItemFlow.EVICT_THRESHOLD = 0.05
ItemFlow.MIN_MULT = 0.35
ItemFlow.MAX_MULT = 2.40
ItemFlow.OVERSUPPLY_K = 0.35
ItemFlow.SHORTAGE_A = 0.45
ItemFlow.SHORTAGE_B = 0.30
ItemFlow.LN2 = 0.6931471805599453
ItemFlow.MAX_EXACT_BATCH = 500
ItemFlow.CATEGORY_SPILLOVER = 0.20

local function finite(value, fallback)
    local num = tonumber(value)
    if not num or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

function ItemFlow.ComputeNorm(baseStockMax)
    local maxStock = finite(baseStockMax, 4)
    if maxStock < 1 then maxStock = 4 end
    return math.max(1, maxStock)
end

-- Hyperbolic pressure curve:
--   flow > 0 (player oversupply / dumping): decays toward 0.35x floor
--   flow < 0 (player overbuying / scarcity): spikes toward 2.40x ceiling
function ItemFlow.Multiplier(flow)
    local f = finite(flow, 0)
    if f > 0 then
        local m = 1.0 / (1.0 + ItemFlow.OVERSUPPLY_K * f)
        if m < ItemFlow.MIN_MULT then return ItemFlow.MIN_MULT end
        return m
    elseif f < 0 then
        local af = -f
        local m = 1.0 + (ItemFlow.SHORTAGE_A * af) / (1.0 + ItemFlow.SHORTAGE_B * af)
        if m > ItemFlow.MAX_MULT then return ItemFlow.MAX_MULT end
        return m
    end
    return 1.0
end

-- Exact tick-independent exponential decay toward zero.
function ItemFlow.DecayValue(flow, elapsedHours, halfLifeHours)
    local f = finite(flow, 0)
    local dt = finite(elapsedHours, 0)
    if dt <= 0 then return f end
    local hl = finite(halfLifeHours, ItemFlow.DEFAULT_HALF_LIFE_HOURS)
    if hl <= 0 then return 0 end
    local decayed = f * math.exp((-ItemFlow.LN2 * dt) / hl)
    if math.abs(decayed) < ItemFlow.EVICT_THRESHOLD then
        return 0
    end
    return decayed
end

-- Accepts either numeric entries ({ [ft] = flow }) or structured entries
-- ({ [ft] = { flow = f, lastAt = t } }), normalizing in a new sparse map.
function ItemFlow.EntryFlow(entry)
    if type(entry) == "table" then
        return finite(entry.flow or entry.f, 0)
    end
    return finite(entry, 0)
end

function ItemFlow.DecayMap(itemFlows, elapsedHours, halfLifeHours)
    local out = {}
    if type(itemFlows) ~= "table" then return out, false end
    local changed = false
    local dt = math.max(0, finite(elapsedHours, 0))
    local count = 0
    for fullType, entry in pairs(itemFlows) do
        if type(fullType) == "string" and fullType ~= "" then
            local prev = ItemFlow.EntryFlow(entry)
            local nextVal = dt > 0 and ItemFlow.DecayValue(prev, dt, halfLifeHours) or prev
            if math.abs(nextVal) < ItemFlow.EVICT_THRESHOLD then
                changed = true
            else
                if nextVal ~= prev then changed = true end
                out[fullType] = nextVal
                count = count + 1
            end
        end
    end
    if count > ItemFlow.MAX_ENTRIES then
        ItemFlow.PruneToLimit(out, ItemFlow.MAX_ENTRIES)
        changed = true
    end
    return out, changed
end

function ItemFlow.PruneToLimit(itemFlows, limit)
    limit = math.max(1, math.floor(finite(limit, ItemFlow.MAX_ENTRIES)))
    local count = 0
    for _ in pairs(itemFlows) do count = count + 1 end
    while count > limit do
        local weakestKey = nil
        local weakestMag = math.huge
        for k, v in pairs(itemFlows) do
            local mag = math.abs(ItemFlow.EntryFlow(v))
            if weakestKey == nil or mag < weakestMag or (mag == weakestMag and k < weakestKey) then
                weakestKey = k
                weakestMag = mag
            end
        end
        if weakestKey == nil then break end
        itemFlows[weakestKey] = nil
        count = count - 1
    end
    return itemFlows
end

-- Apply a trade delta in-place into a sparse flow map.
--   OP_SELL (player -> trader) increases supply flow (+qty / norm)
--   OP_BUY  (trader -> player) decreases supply flow (-qty / norm)
function ItemFlow.RecordDelta(itemFlows, fullType, quantity, operation, norm)
    if type(itemFlows) ~= "table" or type(fullType) ~= "string" or fullType == "" then
        return 0, 0
    end
    local qty = math.max(0, finite(quantity, 0))
    if qty <= 0 then return ItemFlow.EntryFlow(itemFlows[fullType]), 0 end
    local n = ItemFlow.ComputeNorm(norm)
    local op = string.upper(tostring(operation or "BUY"))
    local sign = (op == "SELL") and 1 or -1
    local delta = (sign * qty) / n
    local prev = ItemFlow.EntryFlow(itemFlows[fullType])
    local updated = math.max(-40, math.min(40, prev + delta))
    if math.abs(updated) < ItemFlow.EVICT_THRESHOLD then
        itemFlows[fullType] = nil
        updated = 0
    else
        itemFlows[fullType] = updated
        ItemFlow.PruneToLimit(itemFlows, ItemFlow.MAX_ENTRIES)
    end
    return updated, delta
end

-- Exact step-by-step marginal multiplier average over a batch of `quantity`
-- units starting at `currentFlow`. Guarantee: selling 1x100 == selling 10x10.
function ItemFlow.MarginalAverageMultiplier(currentFlow, quantity, operation, norm)
    local qty = math.max(1, math.floor(finite(quantity, 1)))
    local flow = finite(currentFlow, 0)
    local n = ItemFlow.ComputeNorm(norm)
    local op = string.upper(tostring(operation or "BUY"))
    local step = ((op == "SELL") and 1 or -1) / n
    if qty == 1 then
        return ItemFlow.Multiplier(flow), flow + step
    end
    local sum = 0
    if qty <= ItemFlow.MAX_EXACT_BATCH then
        local f = flow
        for _ = 1, qty do
            sum = sum + ItemFlow.Multiplier(f)
            f = f + step
        end
        return sum / qty, f
    end
    -- Midpoint rule across 64 bins for huge synthetic batches
    local bins = 64
    local binWidth = qty / bins
    for b = 0, bins - 1 do
        local kMid = (b + 0.5) * binWidth
        sum = sum + ItemFlow.Multiplier(flow + kMid * step)
    end
    return sum / bins, flow + qty * step
end

function ItemFlow.CopyMap(itemFlows)
    local out = {}
    if type(itemFlows) ~= "table" then return out end
    local count = 0
    for k, v in pairs(itemFlows) do
        if type(k) == "string" and k ~= "" then
            local val = ItemFlow.EntryFlow(v)
            if math.abs(val) >= ItemFlow.EVICT_THRESHOLD then
                out[k] = val
                count = count + 1
            end
        end
    end
    if count > ItemFlow.MAX_ENTRIES then
        ItemFlow.PruneToLimit(out, ItemFlow.MAX_ENTRIES)
    end
    return out
end

return ItemFlow
