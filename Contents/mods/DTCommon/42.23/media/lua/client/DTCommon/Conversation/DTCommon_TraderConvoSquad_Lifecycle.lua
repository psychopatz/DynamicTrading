-- MP-safe SquadStage lifecycle hydration for DynamicTrading caravans.
-- Reads ONLY already-replicated DTCommon record/client-cache fields (0 extra
-- network packets in SP and Dedicated MP). Safe under DT_STANDALONE (PNC == nil).
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero next()).

local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole)
    or require "PsychopatzCore/Runtime/PC_RuntimeRole"

DTCommon = DTCommon or {}
DTCommon.TraderConvoSquadLifecycle = DTCommon.TraderConvoSquadLifecycle or {}

local M = DTCommon.TraderConvoSquadLifecycle

local FALLBACK_FOODS = { "Base.TinnedBeans", "Base.Crisps", "Base.CannedCorn", "Base.TinnedSoup" }
local FALLBACK_DRINKS = { "Base.WaterBottle", "Base.Pop", "Base.Pop2" }

local AppetiteCache = nil
local function getAppetite()
    if AppetiteCache ~= nil then return AppetiteCache or nil end
    local mod = DTCommon and DTCommon.TraderAppetite or nil
    if not mod then
        local ok, loaded = pcall(require, "DTCommon/DTCommon_TraderAppetite")
        mod = (ok and type(loaded) == "table") and loaded or false
    end
    AppetiteCache = mod
    return mod or nil
end

local function hashIndex(seed, count)
    if count <= 1 then return 1 end
    local s = tostring(seed or "")
    local h = 5381
    for i = 1, #s do
        h = (h * 33 + string.byte(s, i)) % 2147483647
    end
    return (h % count) + 1
end

function M.ResolveTravelState(record)
    local ca = type(record) == "table" and record.ca or nil
    if type(ca) ~= "table" then return "parked" end
    local lc = string.lower(tostring(ca.lifecycleState or ""))
    local js = string.lower(tostring(ca.journeyState or ""))
    if lc == "traveling" or js == "en_route" then
        return "en_route"
    end
    return "parked"
end

function M.ResolveDepartureStage(traderID, record)
    local ca = type(record) == "table" and record.ca or nil
    if type(ca) == "table" and type(ca.departureStage) == "string" and ca.departureStage ~= "" then
        return ca.departureStage
    end
    local depClient = PsychopatzCore and PsychopatzCore.ActorDepartureClient or nil
    if depClient and type(depClient.GetStage) == "function" then
        local st = depClient.GetStage(traderID)
        if type(st) == "string" and st ~= "" then return st end
    end
    local dep = PsychopatzCore and PsychopatzCore.ActorDeparture or nil
    if dep and type(dep.GetStage) == "function" then
        local st = dep.GetStage(traderID)
        if type(st) == "string" and st ~= "" then return st end
    end
    return "settled"
end

function M.ResolveQuirk(actorID, record)
    local app = getAppetite()
    if app and type(app.ResolveQuirk) == "function" then
        local probe = type(record) == "table" and {
            id = actorID or record.id,
            n = record.n,
            ca = { actorID = actorID, quirk = record.ca and record.ca.quirk },
        } or { id = actorID }
        local q = app.ResolveQuirk(probe)
        if type(q) == "string" and q ~= "" and q ~= "none" then
            return q
        end
    end
    return nil
end

local function isFoodFullType(ft)
    local s = string.lower(tostring(ft or ""))
    return string.find(s, "bean", 1, true) ~= nil
        or string.find(s, "canned", 1, true) ~= nil
        or string.find(s, "tinned", 1, true) ~= nil
        or string.find(s, "crisp", 1, true) ~= nil
        or string.find(s, "chip", 1, true) ~= nil
        or string.find(s, "peach", 1, true) ~= nil
        or string.find(s, "jerky", 1, true) ~= nil
        or string.find(s, "chocolate", 1, true) ~= nil
end

local function isDrinkFullType(ft)
    local s = string.lower(tostring(ft or ""))
    return string.find(s, "water", 1, true) ~= nil
        or string.find(s, "pop", 1, true) ~= nil
        or string.find(s, "soda", 1, true) ~= nil
        or string.find(s, "juice", 1, true) ~= nil
        or string.find(s, "bottle", 1, true) ~= nil
end

local function scanStockTable(tbl)
    if type(tbl) ~= "table" then return nil, nil end
    local food, drink = nil, nil
    for k, v in pairs(tbl) do
        local ft = type(k) == "string" and k or (type(v) == "table" and (v.fullType or v.type)) or nil
        if type(ft) == "string" and ft ~= "" then
            if not food and isFoodFullType(ft) then food = ft end
            if not drink and isDrinkFullType(ft) then drink = ft end
            if food and drink then break end
        end
    end
    return food, drink
end

-- Strictly reads already-cached client summaries/snapshots (0 extra network packets!).
function M.ResolveCachedConsumables(traderID, actorID)
    local tid = tostring(traderID or "")
    local food, drink = nil, nil
    local client = DTCommon and DTCommon.Client or nil

    local summary = client and type(client.StockSummaries) == "table" and client.StockSummaries[tid] or nil
    if type(summary) == "table" then
        food, drink = scanStockTable(summary.items or summary.highlights or summary)
    end
    if not food or not drink then
        local snap = client and type(client.Snapshots) == "table" and client.Snapshots[tid] or nil
        if type(snap) == "table" then
            local f2, d2 = scanStockTable(snap.items or snap.inventory or snap)
            food = food or f2
            drink = drink or d2
        end
    end
    if (not food or not drink) and RuntimeRole and type(RuntimeRole.HasServerAuthority) == "function"
        and RuntimeRole.HasServerAuthority()
    then
        local storage = DTCommon and DTCommon.Storage or nil
        if storage and type(storage.LoadInventory) == "function" then
            local inv = storage.LoadInventory(tid)
            local f3, d3 = scanStockTable(inv)
            food = food or f3
            drink = drink or d3
        end
    end

    food = food or FALLBACK_FOODS[hashIndex(tostring(actorID or tid) .. ":food", #FALLBACK_FOODS)]
    drink = drink or FALLBACK_DRINKS[hashIndex(tostring(actorID or tid) .. ":drink", #FALLBACK_DRINKS)]
    return food, drink
end

function M.HydrateMember(member, traderID, record, proj)
    if type(member) ~= "table" then return member end
    local aid = tostring(member.actorID or "")
    member.travelState = M.ResolveTravelState(record)
    member.departureStage = M.ResolveDepartureStage(traderID, record)
    member.quirk = member.quirk or M.ResolveQuirk(aid, record)
    if type(proj) == "table" and type(proj.personality) == "table" then
        member.personality = proj.personality
    end
    local foodProp, drinkProp = M.ResolveCachedConsumables(traderID, aid)
    member.foodProp = foodProp
    member.drinkProp = drinkProp
    if type(member.portraitSpec) == "table" then
        member.portraitSpec.supportDynamicProps = true
    end
    return member
end

return M
