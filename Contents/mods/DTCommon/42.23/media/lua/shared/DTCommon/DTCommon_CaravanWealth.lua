-- RimWorld-style Wealth Points, Economy Studio price-scale-normalized valuation,
-- grounded physical logistics (worn bags, cold storage, playerSold TTL),
-- auto-liquidation signaling, and unified DTAbstract/DTLive organic crew growth
-- & distress contraction for DynamicTrading caravans. Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.CaravanWealth = DTCommon.CaravanWealth or {}

local Wealth = DTCommon.CaravanWealth
local EntityWealth = require "PsychopatzCore/World/SurvivorWorld/PsychopatzEntityWealth"
local RosterPool = require "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local CaravanPool = DTCommon.CaravanPool or require "DTCommon/DTCommon_CaravanPool"
local PC_Util = require "PsychopatzCore/Collections/PC_Util"

Wealth.VERSION = 1
Wealth.PLAYER_SOLD_TTL = 2
Wealth.BASE_CARRY_PER_MEMBER = 20
Wealth.MAX_CREW_ORGANIC = 12
Wealth.PROFILE_REGIONAL_CATEGORIES = {
    farm = { "Food", "Beverage", "Building" },
    industrial = { "Tool", "Resource", "Electronics" },
    commercial = { "Clothing", "Container", "Literature" },
    military = { "Weapon", "Medical", "Electronics" },
    medical = { "Medical", "Liquid", "Clothing" },
}

local function finite(v, fb)
    local n = tonumber(v)
    return (n == nil or n ~= n or n == math.huge or n == -math.huge) and fb or n
end

local function clampInt(v, lo, hi)
    local n = math.floor(finite(v, lo))
    if n < lo then return lo elseif n > hi then return hi end
    return n
end

local function gateway() return rawget(DTCommon, "MarketSenseGateway") end

local function priceScaleFactor()
    local gw = gateway()
    local s = gw and type(gw.GetPriceScaleFactor) == "function" and tonumber(gw.GetPriceScaleFactor()) or 1.0
    return (s and s > 0) and s or 1.0
end

local function pricingRevision()
    local gw = gateway()
    return gw and type(gw.GetPricingRevision) == "function"
        and math.max(0, math.floor(tonumber(gw.GetPricingRevision()) or 0)) or 0
end

local function livingCountFor(record)
    return (type(record) == "table" and type(record.m) == "table" and #record.m > 0) and #record.m or 1
end

local function normalizeWornBags(raw, maxSlots)
    local out = {}
    if type(raw) ~= "table" then return out end
    for i = 1, math.min(#raw, math.max(1, maxSlots)) do
        local b = raw[i]
        if type(b) == "table" and type(b.fullType) == "string" and b.fullType ~= "" then
            out[#out + 1] = { fullType = b.fullType, capacity = clampInt(b.capacity or 18, 6, 40) }
        end
    end
    return out
end

function Wealth.Get(record)
    return (type(record) == "table" and type(record.ca) == "table" and type(record.ca.wealth) == "table")
        and record.ca.wealth or nil
end

function Wealth.Ensure(record)
    if type(record) ~= "table" then return nil end
    record.ca = type(record.ca) == "table" and record.ca or {}
    local w = record.ca.wealth
    if type(w) ~= "table" then
        w = {
            wornBags = {}, coldStorage = false, playerSold = {},
            turnover = 0, routesDone = 0, lastRouteProfile = nil, secondaryBias = nil,
            stockWP = 0, stockWPRevision = -1, wealthPoints = 0, wealthBand = nil, shortageCycles = 0,
        }
        record.ca.wealth = w
    else
        w.wornBags = normalizeWornBags(w.wornBags, math.max(1, livingCountFor(record)))
        w.coldStorage = w.coldStorage == true
        w.playerSold = type(w.playerSold) == "table" and w.playerSold or {}
        w.turnover = math.max(0, finite(w.turnover, 0))
        w.routesDone = math.max(0, math.floor(finite(w.routesDone, 0)))
        w.stockWP = math.max(0, finite(w.stockWP, 0))
        w.stockWPRevision = math.floor(finite(w.stockWPRevision, -1))
        w.wealthPoints = math.max(0, finite(w.wealthPoints, 0))
        w.shortageCycles = math.max(0, math.floor(finite(w.shortageCycles, 0)))
    end
    return w
end

function Wealth.EstimateBagCapacity(metaOrFullType)
    local ft = type(metaOrFullType) == "table" and tostring(metaOrFullType.fullType or "") or tostring(metaOrFullType or "")
    local low = string.lower(ft)
    if string.find(low, "alice", 1, true) or string.find(low, "big", 1, true)
        or string.find(low, "hiking", 1, true) or string.find(low, "military", 1, true)
    then return 28 end
    if string.find(low, "duffel", 1, true) or string.find(low, "duffle", 1, true)
        or string.find(low, "golf", 1, true) or string.find(low, "school", 1, true)
    then return 20 end
    if string.find(low, "satchel", 1, true) or string.find(low, "fanny", 1, true) then return 14 end
    local price = type(metaOrFullType) == "table" and tonumber(metaOrFullType.price) or nil
    if price and price > 0 then
        local norm = price / priceScaleFactor()
        if norm >= 120 then return 28 elseif norm >= 75 then return 22 end
    end
    return 18
end

function Wealth.CarryBreakdown(record)
    local w, crew = Wealth.Get(record), livingCountFor(record)
    local bags = (w and type(w.wornBags) == "table") and w.wornBags or {}
    local bagWeight = 0
    for i = 1, math.min(#bags, crew) do bagWeight = bagWeight + (tonumber(bags[i].capacity) or 18) end
    local baseWeight = crew * Wealth.BASE_CARRY_PER_MEMBER
    return {
        crewCount = crew, baseWeight = baseWeight, wornBagWeight = bagWeight,
        totalPhysicalWeight = baseWeight + bagWeight, wornBags = bags,
        coldStorage = w ~= nil and w.coldStorage == true,
    }
end

function Wealth.EquipBag(record, metaOrFullType)
    local w = Wealth.Ensure(record)
    local ft = type(metaOrFullType) == "table" and tostring(metaOrFullType.fullType or "") or tostring(metaOrFullType or "")
    if not w or ft == "" then return nil end
    local cap, crew = Wealth.EstimateBagCapacity(metaOrFullType), livingCountFor(record)
    if #w.wornBags < crew then
        w.wornBags[#w.wornBags + 1] = { fullType = ft, capacity = cap }
        return { fullType = ft, capacity = cap, replaced = false }
    end
    local worstIdx, worstCap = nil, cap
    for i = 1, #w.wornBags do
        local c = tonumber(w.wornBags[i].capacity) or 0
        if c < worstCap then worstCap = c; worstIdx = i end
    end
    if worstIdx then
        w.wornBags[worstIdx] = { fullType = ft, capacity = cap }
        return { fullType = ft, capacity = cap, replaced = true }
    end
    return nil
end

function Wealth.RecordPlayerSold(record, fullType)
    local w = Wealth.Ensure(record)
    local ft = tostring(fullType or "")
    if w and ft ~= "" then w.playerSold[ft] = Wealth.PLAYER_SOLD_TTL end
end

function Wealth.IsPlayerSoldProtected(record, fullType)
    local w = Wealth.Get(record)
    return w ~= nil and type(w.playerSold) == "table" and (tonumber(w.playerSold[tostring(fullType or "")]) or 0) > 0
end

function Wealth.UpdateStockWP(record, store)
    local w = Wealth.Ensure(record)
    if not w then return 0 end
    local scale, rev = priceScaleFactor(), pricingRevision()
    if store and type(store.iterate) == "function" then
        local gw, invMod = gateway(), PsychopatzCore and PsychopatzCore.Inventory or nil
        local sum, iter = 0, store:iterate()
        local rec = iter()
        while rec do
            local ft = (type(store.resolveFullType) == "function" and store:resolveFullType(rec))
                or (type(rec) == "table" and rec.fullType)
                or (type(rec) == "table" and tonumber(rec[1]) and invMod and invMod.getItemFullType and invMod.getItemFullType(rec[1]))
            local qty = (type(rec) == "table" and math.max(1, math.floor(tonumber(rec[2] or rec.quantity) or 1))) or 1
            if ft and ft ~= "" then
                local fact = gw and type(gw.Get) == "function" and gw.Get(ft) or nil
                sum = sum + (qty * math.max(1, (fact and tonumber(fact.price)) or 10) / scale)
            end
            rec = iter()
        end
        w.stockWP, w.stockWPRevision = math.floor(sum + 0.5), rev
    elseif w.stockWPRevision < 0 then
        w.stockWPRevision = rev
    end
    return w.stockWP
end

function Wealth.Evaluate(record, options)
    options = type(options) == "table" and options or {}
    local w, scale, rev = Wealth.Ensure(record), priceScaleFactor(), pricingRevision()
    if options.store ~= nil or (w and w.stockWPRevision ~= rev and options.recomputeIfStale == true) then
        local store = options.store or (DTCommon.Storage and type(DTCommon.Storage.LoadInventory) == "function" and DTCommon.Storage.LoadInventory(record))
        if store then Wealth.UpdateStockWP(record, store) end
    end
    local carry = Wealth.CarryBreakdown(record)
    local cash = math.max(0, finite(type(record) == "table" and record.b or 0, 0))
    local cashWP, stockWP = cash / scale, w and math.max(0, finite(w.stockWP, 0)) or 0
    local totalWP = EntityWealth.ComputeWP(options.groupEntity, {
        wornBagCapacitySum = carry.wornBagWeight, coldStorage = carry.coldStorage, externalWP = cashWP + stockWP,
    })
    local band, bandInfo = EntityWealth.BandForWP(totalWP, w and w.wealthBand or nil)
    if w then w.wealthPoints, w.wealthBand = totalWP, band end
    local targetCash = math.max(200, math.floor(totalWP * 0.35 * scale + 0.5))
    return {
        totalWP = totalWP, cashWP = math.floor(cashWP + 0.5), stockWP = math.floor(stockWP + 0.5),
        band = band, bandLabel = bandInfo.label, prosperity = bandInfo.prosperity,
        targetCash = targetCash, needsLiquidity = (cash < math.floor(targetCash * 0.35)) and (stockWP >= 200),
        livingCount = carry.crewCount, recruitWP = EntityWealth.RecruitThresholdWP(carry.crewCount + 1),
        floorWP = EntityWealth.FloorWP(carry.crewCount), shortageCycles = w and w.shortageCycles or 0,
    }
end

function Wealth.NeedsLiquidity(record)
    local snap = Wealth.Evaluate(record)
    return snap.needsLiquidity == true, snap
end

function Wealth.ExtraSlots(record)
    local carry, snap = Wealth.CarryBreakdown(record), Wealth.Evaluate(record)
    local bonus = math.max(0, carry.crewCount - 1) * 2
    if snap.band == "prosperous" then bonus = bonus + 3 elseif snap.band == "opulent" then bonus = bonus + 6 end
    return bonus
end

local function recruitCanonicalGuard(record, options)
    local nextIdx = livingCountFor(record) + 1
    local seed = tostring(record.id or record.n or "caravan") .. ":recruit:" .. tostring(nextIdx) .. ":" .. tostring(math.floor(finite(options.now, 0)))
    local archID = RosterPool.RollArchetype(seed, { requireExtension = "dt.trade" }) or "general"
    local actorID = tostring(record.id or "dt:caravan") .. ":recruit:" .. tostring(nextIdx) .. ":" .. tostring(archID)
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if actors and actors.Factory and actors.DefaultRegistry then
        local generated = actors.Factory.Generate({
            actorId = actorID, ownerMod = "DynamicTrading", archetypeID = archID, identitySeed = seed,
            source = { ownerMod = "DynamicTrading", kind = "caravan_recruit", archetypeID = archID, factionRole = "guard" },
        })
        if generated then pcall(actors.DefaultRegistry.Register, actors.DefaultRegistry, generated) end
    end
    local dtLiveCaravan = rawget(_G, "DTLive") and DTLive.Caravan or nil
    if dtLiveCaravan and type(dtLiveCaravan.RecruitGuardMember) == "function" and record.g then
        local okLive, liveID = pcall(dtLiveCaravan.RecruitGuardMember, record, { actorID = actorID, archetypeID = archID, seed = seed })
        if okLive and liveID and tostring(liveID) ~= "" then
            CaravanPool.ClearCache()
            return { recruited = true, actorID = tostring(liveID), archetypeID = archID, crewCount = livingCountFor(record) }
        end
    end
    record.m = type(record.m) == "table" and record.m or {}
    if #record.m == 0 then
        local primary = (record.ca and record.ca.actorID) or record.l or record.p
        if primary then record.m[1] = tostring(primary) end
    end
    record.m[#record.m + 1] = actorID
    CaravanPool.ClearCache()
    return { recruited = true, actorID = actorID, archetypeID = archID, crewCount = #record.m }
end

local function departGuard(record)
    if type(record) ~= "table" or type(record.m) ~= "table" or #record.m <= 1 then return nil end
    local primary = tostring((record.ca and record.ca.actorID) or record.l or record.p or "")
    local removeIdx = nil
    for i = #record.m, 1, -1 do if tostring(record.m[i]) ~= primary then removeIdx = i; break end end
    if not removeIdx then return nil end
    local departedID = table.remove(record.m, removeIdx)
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if actors and actors.DefaultRegistry and type(actors.DefaultRegistry.Retire) == "function" then
        pcall(actors.DefaultRegistry.Retire, actors.DefaultRegistry, departedID, "caravan_distress_departure")
    end
    local w = Wealth.Ensure(record)
    if w then while #w.wornBags > #record.m do table.remove(w.wornBags) end end
    CaravanPool.ClearCache()
    return { departed = true, actorID = departedID, crewCount = #record.m }
end

function Wealth.EvaluateCrewChange(record, options)
    if type(record) ~= "table" or (record.ca and record.ca.worldRole == "resident") then return nil end
    options = type(options) == "table" and options or {}
    local w, snap = Wealth.Ensure(record), Wealth.Evaluate(record, options)
    local decision = EntityWealth.EvaluateGrowthDecision({ id = record.id, shortageCycles = w.shortageCycles },
        snap.livingCount, {
            totalWP = snap.totalWP, previousBand = w.wealthBand, shortageCycles = w.shortageCycles,
            effects = options.effects, maxMembers = Wealth.MAX_CREW_ORGANIC,
        })
    w.shortageCycles = decision.shortageCycles
    if decision.action == "recruit" then return recruitCanonicalGuard(record, options) end
    if decision.action == "depart" then return departGuard(record) end
    return nil
end

function Wealth.RecordTrade(record, sellSelections, buySelections, buyTotal, sellTotal, pricingContext, store)
    local w = Wealth.Ensure(record)
    if not w then return {} end
    local scale = priceScaleFactor()
    w.turnover = w.turnover + ((math.max(0, finite(buyTotal, 0)) + math.max(0, finite(sellTotal, 0))) / scale)
    local gw, equippedBags, unlockedUpgrades = gateway(), {}, {}
    for i = 1, #(sellSelections or {}) do
        local ft = type(sellSelections[i]) == "table" and tostring(sellSelections[i].fullType or "") or ""
        if ft ~= "" then
            Wealth.RecordPlayerSold(record, ft)
            local meta = gw and type(gw.GetItemMeta) == "function" and gw.GetItemMeta(ft) or nil
            if type(meta) == "table" then
                if meta.category == "Container" and meta.subcategory == "Bag" then
                    local eq = Wealth.EquipBag(record, meta)
                    if eq then equippedBags[#equippedBags + 1] = eq end
                elseif (meta.category == "Container" and meta.subcategory == "Cooler")
                    or (type(meta.tags) == "table" and PC_Util.contains and PC_Util.contains(meta.tags, "ContainerCooler"))
                then
                    if not w.coldStorage then w.coldStorage = true; unlockedUpgrades[#unlockedUpgrades + 1] = "coldStorage" end
                end
            end
        end
    end
    if store then
        Wealth.UpdateStockWP(record, store)
    else
        w.stockWP = math.max(0, math.floor(w.stockWP + ((finite(sellTotal, 0) - finite(buyTotal, 0)) / scale) + 0.5))
        w.stockWPRevision = pricingRevision()
    end
    local crewChange = Wealth.EvaluateCrewChange(record, { source = "trade" })
    return {
        wealth = Wealth.Evaluate(record), equippedBags = equippedBags, unlockedUpgrades = unlockedUpgrades,
        crewRecruited = crewChange and crewChange.recruited == true and crewChange or nil,
        crewDeparted = crewChange and crewChange.departed == true and crewChange or nil,
    }
end

function Wealth.OnRestockCycle(record, store, options)
    local w = Wealth.Ensure(record)
    if not w then return nil end
    local expired = {}
    for ft, ttl in pairs(w.playerSold) do
        local nextTTL = math.floor(tonumber(ttl) or 0) - 1
        if nextTTL <= 0 then expired[#expired + 1] = ft else w.playerSold[ft] = nextTTL end
    end
    for i = 1, #expired do w.playerSold[expired[i]] = nil end
    if store then Wealth.UpdateStockWP(record, store) end
    return Wealth.EvaluateCrewChange(record, options)
end

function Wealth.RecordRouteVisit(record, settlementID, market, store)
    local w = Wealth.Ensure(record)
    if not w then return nil end
    w.routesDone = w.routesDone + 1
    if type(market) == "table" and type(market.profileID) == "string" and market.profileID ~= "" then
        w.lastRouteProfile = market.profileID
    end
    if store then Wealth.UpdateStockWP(record, store) end
    return Wealth.EvaluateCrewChange(record, { source = "route", settlementID = settlementID })
end

return Wealth
