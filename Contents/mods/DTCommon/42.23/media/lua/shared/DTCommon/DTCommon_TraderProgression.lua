-- Living per-trader progression, grounded operational upgrades, player-sold
-- stock provenance, and route-driven regional drift for DynamicTrading.
-- Persisted compactly under record.ca.prog via DTCommon_TraderCodec hot shards.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

DTCommon = DTCommon or {}
DTCommon.TraderProgression = DTCommon.TraderProgression or {}

local Progression = DTCommon.TraderProgression
local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"
local CommerceGrade = DTCommon.CommerceGrade or require "DTCommon/DTCommon_CommerceGrade"

Progression.VERSION = 1
Progression.MIN_TIER = 1
Progression.MAX_TIER = 4
Progression.MAX_CYCLE_XP = 90
Progression.PLAYER_SOLD_PROTECT_RESTOCKS = 2
Progression.MAX_PLAYER_SOLD_KEYS = 32
Progression.MAX_PACK_LEVEL = 2
Progression.MAX_CREW = 5
Progression.BASE_CARRY_PER_MEMBER = 20

Progression.CREW_RECRUIT_RULES = {
    [2] = { minTurnover = 1200, minBudget = 1100, hireCost = 250 },
    [3] = { minTurnover = 2800, minBudget = 1600, hireCost = 350 },
    [4] = { minTurnover = 5200, minBudget = 2200, hireCost = 450 },
    [5] = { minTurnover = 8500, minBudget = 2800, hireCost = 550 },
}

Progression.TIER_THRESHOLDS = {
    [1] = 0,
    [2] = 120,
    [3] = 320,
    [4] = 650,
}

Progression.TIER_LABELS = {
    [1] = "Roadside",
    [2] = "Established",
    [3] = "Connected",
    [4] = "Broker",
}

Progression.PROFILE_REGIONAL_CATEGORIES = {
    farm       = { "Food", "Building", "Tool" },
    military   = { "Weapon", "Clothing", "Medical" },
    industrial = { "Tool", "Resource", "Liquid" },
    commercial = { "Literature", "Electronics", "Container" },
    default    = { "Food", "Tool", "Container" },
}

local function clampInt(v, lo, hi)
    v = math.floor(tonumber(v) or lo)
    if v < lo then return lo end
    if v > hi then return hi end
    return v
end

local function normalizeUpgrades(raw)
    raw = type(raw) == "table" and raw or {}
    return {
        pack = clampInt(raw.pack or 0, 0, Progression.MAX_PACK_LEVEL),
        coldStorage = raw.coldStorage == true,
        supplyLine = raw.supplyLine == true,
    }
end

local function normalizePlayerSold(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    local count = 0
    for ft, ttl in pairs(raw) do
        local n = math.floor(tonumber(ttl) or 0)
        if type(ft) == "string" and ft ~= "" and n > 0 and count < Progression.MAX_PLAYER_SOLD_KEYS then
            out[ft] = n
            count = count + 1
        end
    end
    return out
end

local function normalizeWornBags(raw)
    local out = {}
    if type(raw) ~= "table" then return out end
    for i = 1, math.min(#raw, Progression.MAX_CREW) do
        local cap = clampInt(raw[i] or 0, 1, 50)
        if cap > 0 then out[#out + 1] = cap end
    end
    return out
end

local function inferInitialCrew(record)
    if type(record) == "table" and type(record.m) == "table" and #record.m > 0 then
        return clampInt(#record.m, 1, Progression.MAX_CREW)
    end
    return 1
end

function Progression.Ensure(record)
    if type(record) ~= "table" then return nil end
    record.ca = type(record.ca) == "table" and record.ca or {}
    local p = record.ca.prog
    if type(p) ~= "table" then
        p = {
            tier = 1,
            xp = 0,
            cycleXP = 0,
            turnover = 0,
            trades = 0,
            ordersFilled = 0,
            routesDone = 0,
            crewCount = inferInitialCrew(record),
            wornBags = {},
            upgrades = normalizeUpgrades(nil),
            playerSold = {},
            secondaryBias = nil,
            lastRouteProfile = nil,
        }
        record.ca.prog = p
        return p
    end
    p.tier = clampInt(p.tier or 1, Progression.MIN_TIER, Progression.MAX_TIER)
    p.xp = math.max(0, math.floor(tonumber(p.xp) or 0))
    p.cycleXP = math.max(0, math.floor(tonumber(p.cycleXP) or 0))
    p.turnover = math.max(0, math.floor(tonumber(p.turnover) or 0))
    p.trades = math.max(0, math.floor(tonumber(p.trades) or 0))
    p.ordersFilled = math.max(0, math.floor(tonumber(p.ordersFilled) or 0))
    p.routesDone = math.max(0, math.floor(tonumber(p.routesDone) or 0))
    p.crewCount = clampInt(p.crewCount or inferInitialCrew(record), 1, Progression.MAX_CREW)
    p.wornBags = normalizeWornBags(p.wornBags)
    p.upgrades = normalizeUpgrades(p.upgrades)
    p.playerSold = normalizePlayerSold(p.playerSold)
    return p
end

-- Non-mutating read helper so legacy records without ca.prog return nil/defaults safely.
function Progression.Get(record)
    if type(record) ~= "table" or type(record.ca) ~= "table" then return nil end
    if type(record.ca.prog) ~= "table" then return nil end
    return Progression.Ensure(record)
end

function Progression.GetTier(record)
    local p = Progression.Get(record)
    return p and p.tier or nil
end

function Progression.GetTierLabel(tier)
    local t = clampInt(tier or 1, 1, 4)
    return Progression.TIER_LABELS[t] or "Roadside"
end

function Progression.HasColdStorage(record)
    local p = Progression.Get(record)
    return p ~= nil and p.upgrades and p.upgrades.coldStorage == true
end

function Progression.BudgetMultiplier(record)
    local p = Progression.Get(record)
    if not p then return 1.0 end
    local byTier = { [1] = 0.85, [2] = 1.00, [3] = 1.25, [4] = 1.55 }
    local mult = byTier[p.tier] or 1.0
    if p.upgrades and p.upgrades.supplyLine then
        mult = mult + 0.15
    end
    return mult
end

function Progression.CapacityMultiplier(record)
    local p = Progression.Get(record)
    if not p then return 1.0 end
    local packLvl = (p.upgrades and tonumber(p.upgrades.pack)) or 0
    return 1.0 + ((p.tier - 1) * 0.12) + (packLvl * 0.20)
end

function Progression.ExtraSlots(record)
    local p = Progression.Get(record)
    if not p then return 0 end
    local packLvl = (p.upgrades and tonumber(p.upgrades.pack)) or 0
    return ((p.tier - 1) * 2) + (packLvl * 3)
end

function Progression.BuybackBonus(record)
    local p = Progression.Get(record)
    if not p then return 0 end
    return (p.tier - 1) * 0.02
end

function Progression.RecomputeTier(prog)
    if type(prog) ~= "table" then return 1, false end
    local prev = clampInt(prog.tier or 1, 1, 4)
    local xp = math.max(0, math.floor(tonumber(prog.xp) or 0))
    local target = 1
    if xp >= Progression.TIER_THRESHOLDS[4]
        and ((prog.upgrades and prog.upgrades.supplyLine == true) or (tonumber(prog.ordersFilled) or 0) >= 3)
    then
        target = 4
    elseif xp >= Progression.TIER_THRESHOLDS[3] then
        target = 3
    elseif xp >= Progression.TIER_THRESHOLDS[2] then
        target = 2
    end
    if target < prev then target = prev end
    prog.tier = target
    return target, target > prev
end

local function isPackUpgradeItem(metaRow, tagSet)
    if type(metaRow) ~= "table" then return false end
    if tostring(metaRow.category or "") ~= "Container" then return false end
    if tostring(metaRow.subcategory or "") ~= "Bag" then return false end
    return tagSet["Trade.Specialty"] == true
        or tagSet["ContainerBagBackpack"] == true
        or tagSet["ContainerBagDuffel"] == true
        or true -- any Container.Bag sold to a trader can be evaluated for physical equip
end

function Progression.EstimateBagCapacity(metaRow, tagSet)
    if type(metaRow) ~= "table" then return 0 end
    local ft = tostring(metaRow.fullType or "")
    if ft ~= "" and type(getScriptManager) == "function" then
        local okMgr, mgr = pcall(getScriptManager)
        if okMgr and mgr and type(mgr.FindItem) == "function" then
            local okItem, si = pcall(mgr.FindItem, mgr, ft)
            if okItem and si and type(si.getCapacity) == "function" then
                local okCap, cap = pcall(si.getCapacity, si)
                if okCap and tonumber(cap) and tonumber(cap) > 0 then
                    return clampInt(tonumber(cap), 4, 40)
                end
            end
        end
    end
    tagSet = type(tagSet) == "table" and tagSet or Curation.CollectTagSet(metaRow)
    local lower = string.lower(ft)
    if string.find(lower, "alice", 1, true) or string.find(lower, "big_hiking", 1, true)
        or string.find(lower, "military", 1, true) or string.find(lower, "survivor", 1, true)
    then
        return 28
    end
    if tagSet["ContainerBagBackpack"] == true or string.find(lower, "hiking", 1, true)
        or string.find(lower, "backpack", 1, true)
    then
        return 22
    end
    if tagSet["ContainerBagDuffel"] == true or string.find(lower, "duffel", 1, true)
        or string.find(lower, "satchel", 1, true)
    then
        return 18
    end
    local price = tonumber(metaRow.price) or 0
    if price >= 120 then return 22 end
    if price >= 55 then return 16 end
    return 10
end

function Progression.CarryBreakdown(record)
    local p = Progression.Get(record)
    if not p then
        local baseCrew = inferInitialCrew(record)
        return {
            crewCount = baseCrew,
            baseCrewWeight = baseCrew * Progression.BASE_CARRY_PER_MEMBER,
            wornBags = {},
            wornBagWeight = 0,
            totalPhysicalWeight = baseCrew * Progression.BASE_CARRY_PER_MEMBER,
        }
    end
    local crew = clampInt(p.crewCount or 1, 1, Progression.MAX_CREW)
    local bagSum = 0
    local bags = {}
    for i = 1, #(p.wornBags or {}) do
        local c = clampInt(p.wornBags[i] or 0, 0, 50)
        if c > 0 then
            bags[#bags + 1] = c
            bagSum = bagSum + c
        end
    end
    local baseW = crew * Progression.BASE_CARRY_PER_MEMBER
    return {
        crewCount = crew,
        baseCrewWeight = baseW,
        wornBags = bags,
        wornBagWeight = bagSum,
        totalPhysicalWeight = baseW + bagSum,
    }
end

function Progression.EquipBag(record, metaRow, tagSet)
    local prog = Progression.Ensure(record)
    if not prog or type(metaRow) ~= "table" then return nil end
    if tostring(metaRow.category or "") ~= "Container" or tostring(metaRow.subcategory or "") ~= "Bag" then
        return nil
    end
    local cap = Progression.EstimateBagCapacity(metaRow, tagSet)
    if cap <= 0 then return nil end
    local crew = clampInt(prog.crewCount or 1, 1, Progression.MAX_CREW)
    prog.wornBags = normalizeWornBags(prog.wornBags)

    local equipped = false
    local replaced = nil
    if #prog.wornBags < crew then
        prog.wornBags[#prog.wornBags + 1] = cap
        equipped = true
    else
        local minIdx, minVal = 1, prog.wornBags[1] or 999
        for i = 2, #prog.wornBags do
            if prog.wornBags[i] < minVal then
                minVal = prog.wornBags[i]
                minIdx = i
            end
        end
        if cap > minVal then
            replaced = minVal
            prog.wornBags[minIdx] = cap
            equipped = true
        end
    end
    if not equipped then return nil end

    local totalBagWeight = 0
    for i = 1, #prog.wornBags do totalBagWeight = totalBagWeight + prog.wornBags[i] end
    if totalBagWeight >= 36 or #prog.wornBags >= 2 then
        prog.upgrades.pack = math.max(prog.upgrades.pack, 2)
    elseif totalBagWeight >= 14 then
        prog.upgrades.pack = math.max(prog.upgrades.pack, 1)
    end
    return {
        equipped = true,
        fullType = tostring(metaRow.fullType or ""),
        capacity = cap,
        replaced = replaced,
        wornBagCount = #prog.wornBags,
        totalBagWeight = totalBagWeight,
    }
end

function Progression.EvaluateCrewRecruitment(record, options)
    if type(record) ~= "table" then return nil end
    local role = string.lower(tostring(record.ca and record.ca.worldRole or "roaming"))
    if role == "resident" or role == "settlement" or role == "depot" or role == "scrap" then
        return nil
    end
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local archID = record.sp or (record.ca and record.ca.specialtyID)
    local arch = archReg and archID and type(archReg.Get) == "function" and archReg.Get(archID) or nil
    if type(arch) == "table" and arch.tier == "scrap" then return nil end

    local prog = Progression.Ensure(record)
    if not prog then return nil end
    local currentCrew = clampInt(prog.crewCount or 1, 1, Progression.MAX_CREW)
    if currentCrew >= Progression.MAX_CREW then return nil end

    local nextCrew = currentCrew + 1
    local rule = Progression.CREW_RECRUIT_RULES[nextCrew]
    if not rule then return nil end

    local gw = rawget(DTCommon, "MarketSenseGateway")
    local priceScale = (gw and type(gw.GetPriceScaleFactor) == "function")
        and (tonumber(gw.GetPriceScaleFactor()) or 1.0) or 1.0
    if priceScale <= 0 then priceScale = 1.0 end

    local normTurnover = (tonumber(prog.turnover) or 0) / priceScale
    local curBudget = math.max(0, math.floor(tonumber(record.b) or 0))
    local normBudget = curBudget / priceScale
    if normTurnover < rule.minTurnover or normBudget < rule.minBudget then
        return nil
    end

    local hireCost = math.floor(rule.hireCost * priceScale + 0.5)
    if curBudget > hireCost + 250 then
        record.b = curBudget - hireCost
    else
        hireCost = 0
    end
    prog.crewCount = nextCrew
    local liveSpawned = false
    if DTLive and DTLive.Caravan and type(DTLive.Caravan.RecruitGuardMember) == "function" then
        local okR, spawned = pcall(DTLive.Caravan.RecruitGuardMember, record, options)
        liveSpawned = okR and spawned == true
    end
    return {
        recruited = true,
        previousCrew = currentCrew,
        crewCount = nextCrew,
        hireCost = hireCost,
        liveSpawned = liveSpawned,
    }
end

local function isColdStorageItem(metaRow, tagSet)
    if type(metaRow) ~= "table" then return false end
    local cat = tostring(metaRow.category or "")
    local sub = tostring(metaRow.subcategory or "")
    if cat == "Container" and sub == "Cooler" then return true end
    if tagSet["ContainerCooler"] == true then return true end
    local ft = string.lower(tostring(metaRow.fullType or ""))
    if cat == "Electronics" and (string.find(ft, "fridge", 1, true) or string.find(ft, "freezer", 1, true)) then
        return true
    end
    return false
end

local function countMapKeys(tbl)
    local n = 0
    for _ in pairs(tbl) do n = n + 1 end
    return n
end

function Progression.MarkPlayerSold(record, fullType)
    local ft = tostring(fullType or "")
    if ft == "" then return false end
    local prog = Progression.Ensure(record)
    if not prog then return false end
    if prog.playerSold[ft] == nil and countMapKeys(prog.playerSold) >= Progression.MAX_PLAYER_SOLD_KEYS then
        -- Evict the lowest-TTL key deterministically
        local evictKey, evictTTL = nil, 999
        for k, ttl in pairs(prog.playerSold) do
            if ttl < evictTTL or (ttl == evictTTL and tostring(k) < tostring(evictKey or "")) then
                evictKey = k
                evictTTL = ttl
            end
        end
        if evictKey then prog.playerSold[evictKey] = nil end
    end
    prog.playerSold[ft] = Progression.PLAYER_SOLD_PROTECT_RESTOCKS
    return true
end

function Progression.IsPlayerSoldProtected(record, fullType)
    local p = Progression.Get(record)
    if not p or type(p.playerSold) ~= "table" then return false end
    return (tonumber(p.playerSold[tostring(fullType or "")]) or 0) > 0
end

function Progression.OnRestockCycle(record)
    local p = Progression.Get(record)
    if not p then return end
    p.cycleXP = 0
    if type(p.playerSold) == "table" then
        local expired = {}
        for ft, ttl in pairs(p.playerSold) do
            local nextTTL = math.floor(tonumber(ttl) or 0) - 1
            if nextTTL <= 0 then
                expired[#expired + 1] = ft
            else
                p.playerSold[ft] = nextTTL
            end
        end
        for i = 1, #expired do
            p.playerSold[expired[i]] = nil
        end
    end
end

-- Record a completed player <-> trader basket on server authority.
-- Returns summary table { tier, promoted, xpAdded, unlockedUpgrades }.
function Progression.RecordTrade(record, sellRows, buyRows, buyTotal, sellTotal, pricingContext)
    local prog = Progression.Ensure(record)
    if not prog then return nil end

    local gw = rawget(DTCommon, "MarketSenseGateway")
    local priceScale = (gw and type(gw.GetPriceScaleFactor) == "function")
        and (tonumber(gw.GetPriceScaleFactor()) or 1.0) or 1.0
    if priceScale <= 0 then priceScale = 1.0 end

    local gross = math.max(0, tonumber(buyTotal) or 0) + math.max(0, tonumber(sellTotal) or 0)
    prog.turnover = prog.turnover + math.floor(gross)
    prog.trades = prog.trades + 1

    -- Turnover XP (normalized by MarketSense priceScale and capped per restock cycle)
    local normGross = gross / priceScale
    local rawTurnXP = math.floor(normGross / 12)
    if rawTurnXP < 2 and gross > 0 then rawTurnXP = 2 end
    local cycleRoom = math.max(0, Progression.MAX_CYCLE_XP - prog.cycleXP)
    local turnXP = math.min(rawTurnXP, cycleRoom)
    prog.cycleXP = prog.cycleXP + turnXP
    prog.xp = prog.xp + turnXP

    local bonusXP = 0
    local unlocked = {}
    local equippedBags = {}

    local archReg = rawget(DTCommon, "TraderArchetypes")
    local archID = record.sp or (record.ca and record.ca.specialtyID)
    local arch = archReg and archID and type(archReg.Get) == "function" and archReg.Get(archID) or nil
    local buyPolicy = arch and arch.buyPolicy or nil

    local function matchesPrefers(metaRow, tagSet)
        if not buyPolicy or type(buyPolicy.prefers) ~= "table" then return false end
        for i = 1, #buyPolicy.prefers do
            if Curation.MatchesSelector(buyPolicy.prefers[i], metaRow, tagSet) then return true end
        end
        return false
    end

    local wantedTags = type(pricingContext) == "table" and pricingContext.wantedTags or nil
    local function matchesWanted(metaRow, tagSet)
        if type(wantedTags) ~= "table" then return false end
        for i = 1, #wantedTags do
            if Curation.MatchesSelector(wantedTags[i], metaRow, tagSet) then return true end
        end
        return false
    end

    if type(sellRows) == "table" then
        for i = 1, #sellRows do
            local sr = sellRows[i]
            local ft = type(sr) == "table" and tostring(sr.fullType or "") or ""
            if ft ~= "" then
                Progression.MarkPlayerSold(record, ft)
                local metaRow = (gw and type(gw.GetItemMeta) == "function") and gw.GetItemMeta(ft) or nil
                if type(metaRow) == "table" then
                    metaRow.fullType = metaRow.fullType or ft
                    local tagSet = Curation.CollectTagSet(metaRow)
                    local isWanted = matchesWanted(metaRow, tagSet)
                    local isPref = matchesPrefers(metaRow, tagSet)
                    if isWanted then
                        prog.ordersFilled = prog.ordersFilled + 1
                        bonusXP = bonusXP + 35
                    elseif isPref then
                        prog.ordersFilled = prog.ordersFilled + 1
                        local prefRoom = math.max(0, Progression.MAX_CYCLE_XP - prog.cycleXP)
                        local pAdd = math.min(12, prefRoom)
                        prog.cycleXP = prog.cycleXP + pAdd
                        bonusXP = bonusXP + pAdd
                    end
                    -- Grounded Operational Upgrades & Physical Bag Equipping
                    if isPackUpgradeItem(metaRow, tagSet) then
                        local equipRes = Progression.EquipBag(record, metaRow, tagSet)
                        if equipRes and equipRes.equipped then
                            equippedBags[#equippedBags + 1] = equipRes
                            bonusXP = bonusXP + 35
                            unlocked[#unlocked + 1] = "bag_equipped"
                        elseif prog.upgrades.pack < Progression.MAX_PACK_LEVEL
                            and (tagSet["Trade.Specialty"] == true
                                or tagSet["ContainerBagBackpack"] == true
                                or tagSet["ContainerBagDuffel"] == true)
                        then
                            prog.upgrades.pack = prog.upgrades.pack + 1
                            bonusXP = bonusXP + 45
                            unlocked[#unlocked + 1] = "pack"
                        end
                    end
                    if isColdStorageItem(metaRow, tagSet) and not prog.upgrades.coldStorage then
                        prog.upgrades.coldStorage = true
                        bonusXP = bonusXP + 45
                        unlocked[#unlocked + 1] = "coldStorage"
                    end
                    if not prog.upgrades.supplyLine and (isPref or isWanted) then
                        local itemGrade = CommerceGrade.Evaluate(metaRow, { tagSet = tagSet, priceScale = priceScale })
                        if itemGrade >= 3 then
                            prog.upgrades.supplyLine = true
                            bonusXP = bonusXP + 60
                            unlocked[#unlocked + 1] = "supplyLine"
                        end
                    end
                    -- Lightweight learned secondary corner if player sells an off-core category
                    local cat = tostring(metaRow.category or "")
                    if cat ~= "" and arch and type(arch.categories) == "table" then
                        local inCore = false
                        for c = 1, #arch.categories do
                            if arch.categories[c] == cat then inCore = true; break end
                        end
                        if not inCore and (isPref or isWanted) then
                            prog.secondaryBias = cat
                        end
                    end
                end
            end
        end
    end

    prog.xp = prog.xp + bonusXP
    local newTier, promoted = Progression.RecomputeTier(prog)
    local crewEvent = Progression.EvaluateCrewRecruitment(record, { source = "trade" })
    if crewEvent and crewEvent.recruited then
        unlocked[#unlocked + 1] = "crew_recruited"
    end
    return {
        tier = newTier,
        promoted = promoted,
        xpAdded = turnXP + bonusXP,
        totalXP = prog.xp,
        unlockedUpgrades = unlocked,
        equippedBags = equippedBags,
        crewRecruited = crewEvent,
    }
end

function Progression.RecordRouteVisit(record, settlementID, market)
    local prog = Progression.Ensure(record)
    if not prog then return nil end
    prog.routesDone = prog.routesDone + 1
    if type(market) == "table" and market.profileID and tostring(market.profileID) ~= "" then
        prog.lastRouteProfile = tostring(market.profileID)
    end
    local room = math.max(0, Progression.MAX_CYCLE_XP - prog.cycleXP)
    local add = math.min(15, room)
    prog.cycleXP = prog.cycleXP + add
    prog.xp = prog.xp + add
    local newTier, promoted = Progression.RecomputeTier(prog)
    local crewEvent = Progression.EvaluateCrewRecruitment(record, {
        source = "route_visit",
        settlementID = settlementID,
        market = market,
    })
    return {
        tier = newTier,
        promoted = promoted,
        xpAdded = add,
        routesDone = prog.routesDone,
        lastRouteProfile = prog.lastRouteProfile,
        crewRecruited = crewEvent,
    }
end

return Progression
