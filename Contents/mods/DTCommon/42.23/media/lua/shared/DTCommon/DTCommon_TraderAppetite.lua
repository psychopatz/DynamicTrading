-- 5-stage server-authoritative Trader Appetite (Wants & Refusals) pipeline.
-- Runs identically in Stock.SnapshotSellRows (UI preview) and TraderService.prepareSellRows
-- (commit authority). Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderAppetite = DTCommon.TraderAppetite or {}

local Appetite = DTCommon.TraderAppetite
local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"

Appetite.VERSION = 1

Appetite.UNIVERSAL_JUNK_TAGS = {
    ["Trade.Unsellable"] = true,
    ["Hazard.Broken"] = true,
    LiquidHairDye = true,
    LiquidBlood = true,
    FoodPetFood = true,
    GardeningCompost = true,
    GardeningFertilizer = true,
    Smoking = true,
}

Appetite.NO_ARBITRAGE_RATIO = 0.92
Appetite.MIN_CONDITION_RATIO = 0.15
Appetite.GLUT_FLOW_THRESHOLD = 4.0
Appetite.SAME_TRADER_RESALE_COOLDOWN_HOURS = 24.0

local function currentWorldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        local ok, h = pcall(sig.GetWorldAgeHours)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) ~= nil then return tonumber(h) end
    end
    return nil
end

local function isJustBoughtFromSameTrader(traderRecord, inventoryItem, pricingContext)
    if not inventoryItem or type(inventoryItem.getModData) ~= "function" then return false end
    local traderID = tostring(
        (type(traderRecord) == "table" and (traderRecord.id or traderRecord.traderID))
        or (type(pricingContext) == "table" and pricingContext.traderID)
        or ""
    )
    if traderID == "" then return false end
    local ok, md = pcall(inventoryItem.getModData, inventoryItem)
    local stamp = ok and type(md) == "table" and md.dtBoughtFrom or nil
    if type(stamp) ~= "table" or tostring(stamp.t or "") ~= traderID then return false end
    local boughtAt = tonumber(stamp.at)
    local nowH = (type(pricingContext) == "table" and tonumber(pricingContext.nowHours))
        or currentWorldAgeHours()
    if boughtAt ~= nil and nowH ~= nil and nowH >= boughtAt then
        return (nowH - boughtAt) < Appetite.SAME_TRADER_RESALE_COOLDOWN_HOURS
    end
    return true
end

local function hashSeed(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return math.abs(h)
end

local function safeMethod(obj, method)
    if not obj or type(obj[method]) ~= "function" then return nil end
    local ok, val = pcall(obj[method], obj)
    if ok then return val end
    return nil
end

local function resolveStrictness(options)
    if type(options) == "table" and options.strictness then
        local s = string.lower(tostring(options.strictness))
        if s == "realistic" or s == "lenient" or s == "open" then return s end
    end
    local cfg = rawget(DTCommon, "Config")
    if cfg and type(cfg.GetTraderBuyStrictness) == "function" then
        return cfg.GetTraderBuyStrictness()
    end
    return "realistic"
end

local function resolveArchetype(traderRecord, pricingContext)
    local arch = type(pricingContext) == "table"
        and (pricingContext.archetype or pricingContext.specialty) or nil
    if type(arch) == "table" then return arch end
    local reg = rawget(DTCommon, "TraderArchetypes")
    local id = type(arch) == "string" and arch
        or (type(traderRecord) == "table" and (traderRecord.sp or (traderRecord.ca and traderRecord.ca.specialtyID)))
        or nil
    if id and reg and type(reg.Get) == "function" then
        return reg.Get(id)
    end
    return nil
end

function Appetite.ResolveQuirk(traderRecord)
    if type(traderRecord) ~= "table" then return "none" end
    if traderRecord.ca and traderRecord.ca.quirk then
        return tostring(traderRecord.ca.quirk)
    end
    local seed = tostring((traderRecord.ca and traderRecord.ca.actorID)
        or traderRecord.id or traderRecord.n or "")
    if seed == "" then return "none" end
    local roll = hashSeed(seed .. "|quirk") % 20
    if roll == 0 or roll == 1 then return "smoker" end
    if roll == 2 then return "teetotaler" end
    if roll == 3 then return "bookworm" end
    return "none"
end

local function isUniversalSurvivalStaple(metaRow, tagSet)
    if type(metaRow) ~= "table" then return false end
    tagSet = type(tagSet) == "table" and tagSet or {}
    if tagSet["FoodPetFood"] == true or tagSet["Trade.Unsellable"] == true
        or tagSet["Hazard.Broken"] == true or tagSet["Trade.Novelty"] == true
    then
        return false
    end
    local cat = tostring(metaRow.category or "")
    if cat == "Food" then
        return true
    end
    if tagSet["LiquidWater"] == true or tagSet["BeverageWater"] == true then
        return true
    end
    if tagSet["FirstAid"] == true then
        return true
    end
    return false
end

local function matchesAny(selectors, metaRow, tagSet)
    if type(selectors) ~= "table" then return false end
    for i = 1, #selectors do
        if Curation.MatchesSelector(selectors[i], metaRow, tagSet) then
            return true
        end
    end
    return false
end

local function isHygieneBad(item)
    if not item then return nil, nil end
    if safeMethod(item, "isRotten") == true then return "Spoiled", "appetite_spoiled" end
    if safeMethod(item, "isTainted") == true or safeMethod(item, "isTaintedWater") == true then
        return "Tainted", "appetite_tainted"
    end
    if safeMethod(item, "isPoison") == true then return "Poisoned", "appetite_poisoned" end
    return nil, nil
end

local function isSeverelyDamaged(item, tagSet)
    if tagSet and (tagSet["BrokenWeapon"] == true or tagSet["Hazard.Broken"] == true) then return true end
    if not item then return false end
    local cond = tonumber(safeMethod(item, "getCondition"))
    local maxCond = tonumber(safeMethod(item, "getConditionMax"))
    if cond ~= nil and maxCond ~= nil and maxCond > 0 then
        if (cond / maxCond) < Appetite.MIN_CONDITION_RATIO then
            return true
        end
    end
    return false
end

local function isUrgentMatch(traderRecord, metaRow, tagSet, pricingContext, options)
    if type(options) == "table" and options.wantedMatch == true then return true end
    if type(pricingContext) == "table" and pricingContext.wantedMatch == true then return true end
    if type(pricingContext) == "table" and type(pricingContext.wantedTags) == "table" then
        for i = 1, #pricingContext.wantedTags do
            local w = pricingContext.wantedTags[i]
            local sel = type(w) == "table" and (w.selector or w.tag) or w
            if sel and Curation.MatchesSelector(sel, metaRow, tagSet) then
                return true
            end
        end
    end
    local ca = type(traderRecord) == "table" and traderRecord.ca or nil
    local pressure = type(pricingContext) == "table" and pricingContext.traderResourcePressure or nil
    local urgentFood = (type(options) == "table" and options.urgentFood == true)
        or (ca ~= nil and ca.urgentFood == true)
        or (type(pressure) == "table" and (tonumber(pressure.foodDemandBonus) or 0) > 0)
    local urgentWater = (type(options) == "table" and options.urgentWater == true)
        or (ca ~= nil and ca.urgentWater == true)
        or (type(pressure) == "table" and (tonumber(pressure.waterDemandBonus) or 0) > 0)
    if urgentFood and (tostring(metaRow.category or "") == "Food" or (tagSet and tagSet["Food"] == true)) then
        return true
    end
    if urgentWater and (tagSet and (tagSet["BeverageWater"] == true or tagSet["LiquidWater"] == true)) then
        return true
    end
    if type(options) == "table" and tonumber(options.eventPriceMultiplier) and tonumber(options.eventPriceMultiplier) >= 1.25 then
        return true
    end
    return false
end

local function refuse(reason, reasonCode, quirk)
    return {
        accepted = false,
        refused = true,
        tier = "REFUSED",
        reason = reason,
        reasonCode = reasonCode,
        buybackMult = nil,
        maxAcceptQty = 0,
        quirk = quirk,
    }
end

function Appetite.ClampNoArbitrage(sellUnit, buyUnit)
    sellUnit = math.max(0, math.floor(tonumber(sellUnit) or 0))
    buyUnit = math.max(0, math.floor(tonumber(buyUnit) or 0))
    if buyUnit <= 0 then return sellUnit end
    local cap = math.floor(buyUnit * Appetite.NO_ARBITRAGE_RATIO)
    if cap < 1 then cap = 1 end
    return math.min(sellUnit, cap)
end

function Appetite.Evaluate(traderRecord, store, fullType, inventoryItem, pricingContext, options)
    options = type(options) == "table" and options or {}
    local ft = tostring(fullType or "")
    local strictness = resolveStrictness(options)
    local arch = resolveArchetype(traderRecord, pricingContext)
    local poolMod = rawget(DTCommon, "CaravanPool")
    local pool = (poolMod and type(poolMod.Resolve) == "function" and type(traderRecord) == "table")
        and poolMod.Resolve(traderRecord, {
            settlementID = type(pricingContext) == "table" and pricingContext.settlementID or nil,
        }) or nil
    local buyPolicy = (pool and type(pool.buyPolicy) == "table" and #(pool.ordered or {}) > 1)
        and pool.buyPolicy or (arch and arch.buyPolicy) or nil
    local quirk = Appetite.ResolveQuirk(traderRecord)

    local gateway = rawget(DTCommon, "MarketSenseGateway")
    if not gateway and rawget(_G, "MarketSense") ~= nil then
        local okG, modG = pcall(require, "DTCommon/DTCommon_MarketSenseGateway")
        if okG and type(modG) == "table" then gateway = modG end
    end
    local metaRow = options.metaRow
    if type(metaRow) ~= "table" and ft ~= "" and gateway and type(gateway.GetItemMeta) == "function" then
        metaRow = gateway.GetItemMeta(ft)
    end
    if type(metaRow) ~= "table" then
        metaRow = { fullType = ft }
    else
        metaRow.fullType = metaRow.fullType or ft
    end
    local tagSet = Curation.CollectTagSet(metaRow)

    -- Stage 1: Hygiene & Condition Gate (always blocks rotten/tainted/poison even in Open mode)
    local badReason, badCode = isHygieneBad(inventoryItem)
    if badReason then
        return refuse(badReason, badCode, quirk)
    end

    -- Stage 1b: Same-Trader Anti-Flip Guard (blocks buying an item and immediately
    -- reselling it right back to the exact same trader as a [Specialty] item; hauling
    -- to a different trader remains 100% allowed!)
    if isJustBoughtFromSameTrader(traderRecord, inventoryItem, pricingContext) then
        return refuse("Just bought from me", "appetite_just_bought", quirk)
    end

    local salvageHit = false
    if isSeverelyDamaged(inventoryItem, tagSet) then
        if buyPolicy and buyPolicy.salvageBroken == true then
            salvageHit = true
        elseif strictness ~= "open" then
            return refuse("Too damaged", "appetite_damaged", quirk)
        end
    end

    local urgent = isUrgentMatch(traderRecord, metaRow, tagSet, pricingContext, options)

    -- Stage 2: Universal Junk, Novelty & Personal Quirk Gate
    local quirkPrefers = (quirk == "smoker" and (tagSet["Smoking"] == true or tagSet["Theme.Smoking"] == true))
        or (quirk == "bookworm" and tostring(metaRow.category or "") == "Literature")
    local quirkRefuses = (quirk == "teetotaler"
        and (tagSet["BeverageAlcohol"] == true or tagSet["LiquidAlcohol"] == true or tagSet["Theme.Alcohol"] == true))

    if strictness ~= "open" and not urgent then
        if quirkRefuses then
            return refuse("Doesn't drink", "appetite_quirk_refused", quirk)
        end
        if not quirkPrefers then
            local explicitAllow = buyPolicy
                and (matchesAny(buyPolicy.prefers, metaRow, tagSet)
                    or matchesAny(buyPolicy.accepts, metaRow, tagSet))
            if not explicitAllow then
                for junkTag in pairs(Appetite.UNIVERSAL_JUNK_TAGS) do
                    if tagSet[junkTag] == true then
                        return refuse("Won't buy that", "appetite_junk_refused", quirk)
                    end
                end
                if tagSet["Trade.Novelty"] == true and strictness == "realistic"
                    and not (buyPolicy and buyPolicy.acceptOffTrade == true)
                then
                    return refuse("Not interested in novelties", "appetite_novelty_refused", quirk)
                end
            end
        end
    end

    -- Stage 3: Personal Overstock & Market Glut Cap
    local maxAcceptQty = nil
    if strictness ~= "open" then
        local _, capHi = Curation.RoleStackCap(metaRow, ft)
        local holdMult = (buyPolicy and tonumber(buyPolicy.maxHoldMultiplier)) or 1.0
        local holdCap = math.max(2, math.floor(capHi * holdMult + 0.5))
        local held = 0
        if store and type(store.count) == "function" then
            held = math.max(0, math.floor(tonumber(store:count(ft)) or 0))
        end
        local itemFlow = tonumber(options.itemFlow)
        if itemFlow == nil and type(pricingContext) == "table" and type(pricingContext.itemFlows) == "table" then
            local rawFlow = pricingContext.itemFlows[ft]
            local flowMod = rawget(DTCommon, "ItemFlow")
            itemFlow = (flowMod and type(flowMod.EntryFlow) == "function")
                and flowMod.EntryFlow(rawFlow) or tonumber(rawFlow)
        end
        if not urgent and itemFlow ~= nil and itemFlow >= Appetite.GLUT_FLOW_THRESHOLD then
            return refuse("Market's flooded", "appetite_market_glut", quirk)
        end
        if held >= holdCap then
            return refuse("Overstocked", "appetite_overstocked", quirk)
        end
        maxAcceptQty = math.max(1, holdCap - held)
    end

    -- Stage 5 short-circuit: Urgent Wanted / Upkeep Override always beats Stage 4
    if urgent then
        return {
            accepted = true,
            refused = false,
            tier = "WANTED",
            reason = nil,
            reasonCode = nil,
            buybackMult = 0.90,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if salvageHit then
        local explicitSalvagePrefer = buyPolicy
            and tagSet["Hazard.Broken"] ~= true
            and (inventoryItem == nil or not isSeverelyDamaged(inventoryItem, nil))
            and matchesAny(buyPolicy.prefers, metaRow, tagSet)
        return {
            accepted = true,
            refused = false,
            tier = explicitSalvagePrefer and "ACCEPTED" or "RELUCTANT",
            reason = "Salvage",
            reasonCode = nil,
            buybackMult = explicitSalvagePrefer and 0.45 or 0.30,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    -- Stage 4: Archetype buyPolicy & TraderBuyStrictness
    if strictness == "open" then
        return {
            accepted = true,
            refused = false,
            tier = "ACCEPTED",
            reason = nil,
            reasonCode = nil,
            buybackMult = buyPolicy and buyPolicy.affinityBuyback and 0.50 or nil,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if not buyPolicy then
        return {
            accepted = true,
            refused = false,
            tier = "ACCEPTED",
            reason = nil,
            reasonCode = nil,
            buybackMult = nil,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if not quirkPrefers and matchesAny(buyPolicy.refuses, metaRow, tagSet) then
        if strictness == "lenient" then
            return {
                accepted = true,
                refused = false,
                tier = "RELUCTANT",
                reason = nil,
                reasonCode = nil,
                buybackMult = 0.30,
                maxAcceptQty = maxAcceptQty,
                quirk = quirk,
            }
        end
        return refuse("Not my line", "appetite_refused", quirk)
    end

    if quirkPrefers or matchesAny(buyPolicy.prefers, metaRow, tagSet) then
        local baseMult = tonumber(buyPolicy.affinityBuyback) or 0.68
        local rankBonus = (pool and type(poolMod.RankBuybackBonus) == "function" and #(pool.ordered or {}) <= 1)
            and poolMod.RankBuybackBonus(pool.maxRank) or 0
        local effectiveMult = math.min(Appetite.NO_ARBITRAGE_RATIO, baseMult + rankBonus)
        return {
            accepted = true,
            refused = false,
            tier = "PREFERRED",
            reason = nil,
            reasonCode = nil,
            buybackMult = effectiveMult,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if matchesAny(buyPolicy.accepts, metaRow, tagSet) then
        local mult = 0.48
        if tagSet["Craft.Improvised"] == true then mult = 0.40 end
        return {
            accepted = true,
            refused = false,
            tier = "ACCEPTED",
            reason = nil,
            reasonCode = nil,
            buybackMult = mult,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if isUniversalSurvivalStaple(metaRow, tagSet) then
        local mult = (tagSet["Trade.Perishable"] == true or tagSet["FoodPerishable"] == true) and 0.45 or 0.48
        return {
            accepted = true,
            refused = false,
            tier = "ACCEPTED",
            reason = "Survival staple",
            reasonCode = nil,
            buybackMult = mult,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if tagSet["Trade.Luxury"] == true and buyPolicy.acceptOffTrade == true then
        return {
            accepted = true,
            refused = false,
            tier = "ACCEPTED",
            reason = "Luxury barter value",
            reasonCode = nil,
            buybackMult = 0.55,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    if buyPolicy.acceptOffTrade == true or strictness == "lenient" then
        local mult = tagSet["Trade.Novelty"] == true and 0.25 or 0.30
        return {
            accepted = true,
            refused = false,
            tier = "RELUCTANT",
            reason = nil,
            reasonCode = nil,
            buybackMult = mult,
            maxAcceptQty = maxAcceptQty,
            quirk = quirk,
        }
    end

    return refuse("Not my line", "appetite_refused", quirk)
end

return Appetite
