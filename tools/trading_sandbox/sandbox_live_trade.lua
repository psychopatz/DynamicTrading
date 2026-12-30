-- 100% Real-Lua Trade Workbench engine for trading_sandbox.
-- Runs the actual DTCommon.TraderService, TraderStock, TraderRestock,
-- TraderProgression, SettlementMarket, and PsychopatzInventory modules in RAM
-- over a lightweight PZ ItemContainer / InventoryItem / IsoPlayer shim.

local M = {}

local _nextItemId = 1000
local _nextTraderSeq = 1
local _simWorldAgeHours = 48

local SETTLEMENT_META = {
    { id = "sb_refugee", profile = "refugee", name = "Dixie Refugee Camp", mode = "camped" },
    { id = "sb_farm", profile = "farm", name = "Riverside Farmlands", mode = "settled" },
    { id = "sb_industrial", profile = "industrial", name = "Muldraugh Railyard", mode = "settled" },
    { id = "sb_military", profile = "military", name = "March Ridge Outpost", mode = "settled" },
    { id = "sb_commercial", profile = "commercial", name = "West Point Crossroads", mode = "settled" },
}

local function ensureSandboxActor(actorID, displayName, role)
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then return nil end
    local existing = type(actors.Get) == "function" and actors.Get(actorID) or nil
    if existing then return existing end
    local spec = {
        id = actorID,
        actorID = actorID,
        displayName = tostring(displayName or actorID),
        role = tostring(role or "Merchant"),
        ownerMod = "DynamicTrading",
    }
    if type(actors.Ensure) == "function" then
        local ok, res = pcall(actors.Ensure, spec)
        if ok and res then return res end
    end
    if type(actors.Create) == "function" then
        local ok, res = pcall(actors.Create, spec)
        if ok and res then return res end
    end
    return nil
end

local function snapshotSocial(rec)
    local Policy = DTCommon and DTCommon.CoreActorPolicy or nil
    if not Policy or type(Policy.QuerySocialProjection) ~= "function" then
        return { available = false, approval = 0, respect = 0, familiarity = 0, reliability = 0, tier = "n/a" }
    end
    local ok, proj = pcall(Policy.QuerySocialProjection, rec, M.player)
    if not ok or type(proj) ~= "table" then
        return { available = false, approval = 0, respect = 0, familiarity = 0, reliability = 0, tier = "n/a" }
    end
    local relScore = 0
    if proj.extensions and type(proj.extensions.DynamicTrading) == "table" then
        relScore = tonumber(proj.extensions.DynamicTrading.reliability) or 0
    elseif tonumber(proj.reliability) then
        relScore = tonumber(proj.reliability) or 0
    end
    return {
        available = true,
        exists = proj.exists == true,
        approval = tonumber(proj.approval) or 0,
        respect = tonumber(proj.respect) or 0,
        familiarity = tonumber(proj.familiarity) or 0,
        reliability = relScore,
        tier = tostring(proj.tier or proj.stance or "neutral"),
    }
end

local function listActiveSettlementEvents(settlementID)
    local evSvc = DTCommon and DTCommon.MarketEvents or nil
    if not evSvc or type(evSvc.ListActive) ~= "function" then return {} end
    local raw = evSvc.ListActive(settlementID, nil, { now = _simWorldAgeHours }) or {}
    local out = {}
    local reg = DTCommon and DTCommon.MarketEventRegistry or nil
    for i = 1, #raw do
        local ev = raw[i]
        local headline = ev.params and ev.params.targetLabel
            and (tostring(ev.type) .. ": " .. tostring(ev.params.targetLabel))
            or tostring(ev.type or "event")
        if reg and type(reg.ResolveHeadline) == "function" then
            local okH, h = pcall(reg.ResolveHeadline, ev.type, ev.params, settlementID)
            if okH and type(h) == "string" and h ~= "" then headline = h end
        end
        out[#out + 1] = {
            eventID = ev.eventID,
            type = ev.type,
            targetLabel = ev.params and ev.params.targetLabel or nil,
            actorHint = ev.params and ev.params.actorHint or nil,
            cause = ev.params and ev.params.cause or nil,
            headline = headline,
        }
    end
    return out
end

-- Minimal Java-compatible ArrayList wrapper expected by PsychopatzInventoryUtil.javaList
local function makeJavaList(arr)
    return {
        size = function() return #arr end,
        get = function(_, idx) return arr[idx + 1] end,
    }
end

local function makeSandboxItem(fullType, catalogLookup, opts)
    opts = opts or {}
    local meta = catalogLookup(fullType) or {}
    _nextItemId = _nextItemId + 1
    local id = _nextItemId
    local weight = tonumber(opts.weight or meta.weight) or 0.5
    local condMax = tonumber(opts.conditionMax) or 10
    local cond = tonumber(opts.condition)
    if cond == nil then
        cond = (opts.damaged == true) and 1 or condMax
    end
    local count = math.max(1, math.floor(tonumber(opts.count) or 1))
    local item = {
        _id = id,
        _fullType = fullType,
        _displayName = tostring(opts.displayName or meta.displayName or fullType),
        _weight = weight,
        _count = count,
        _cond = cond,
        _condMax = condMax,
        _rotten = opts.rotten == true,
        _tainted = opts.tainted == true,
        _poison = opts.poison == true,
        _container = nil,
    }
    function item:getID() return self._id end
    function item:getFullType() return self._fullType end
    function item:getType() return self._fullType:match("%.([^%.]+)$") or self._fullType end
    function item:getDisplayName() return self._displayName end
    function item:getName() return self._displayName end
    function item:getActualWeight() return self._weight end
    function item:getUnequippedWeight() return self._weight end
    function item:getWeight() return self._weight end
    function item:getCount() return self._count end
    function item:setCount(v) self._count = math.max(1, math.floor(tonumber(v) or 1)) end
    function item:getCondition() return self._cond end
    function item:getConditionMax() return self._condMax end
    function item:setCondition(v) self._cond = math.max(0, math.floor(tonumber(v) or 0)) end
    function item:isRotten() return self._rotten end
    function item:isTainted() return self._tainted end
    function item:isTaintedWater() return self._tainted end
    function item:isPoison() return self._poison end
    function item:isEquipped() return false end
    function item:isFavorite() return false end
    function item:getContainer() return self._container end
    function item:getModData()
        self._modData = self._modData or {}
        return self._modData
    end
    return item
end

local function makeSandboxContainer(catalogLookup, maxWeight)
    local items = {}
    local cont = {
        _items = items,
        _maxWeight = tonumber(maxWeight) or 50.0,
    }
    function cont:getItems()
        return makeJavaList(self._items)
    end
    function cont:AddItem(arg)
        local item
        if type(arg) == "string" then
            item = makeSandboxItem(arg, catalogLookup)
        elseif type(arg) == "table" then
            item = arg
        else
            return nil
        end
        item._container = self
        self._items[#self._items + 1] = item
        return item
    end
    function cont:DoRemoveItem(target)
        for i = 1, #self._items do
            if self._items[i] == target then
                table.remove(self._items, i)
                target._container = nil
                return true
            end
        end
        return false
    end
    cont.Remove = cont.DoRemoveItem
    cont.RemoveItem = cont.DoRemoveItem
    function cont:getCapacityWeight()
        local total = 0
        for i = 1, #self._items do
            local it = self._items[i]
            total = total + ((tonumber(it._weight) or 0) * (tonumber(it._count) or 1))
        end
        return total
    end
    function cont:getMaxWeight() return self._maxWeight end
    function cont:getEffectiveCapacity() return self._maxWeight end
    function cont:clear(keepMoney)
        local nextItems = {}
        for i = 1, #self._items do
            local it = self._items[i]
            if keepMoney and (it._fullType == "Base.Money" or it._fullType == "Base.MoneyBundle") then
                nextItems[#nextItems + 1] = it
            else
                it._container = nil
            end
        end
        self._items = nextItems
    end
    return cont
end

local function makeSandboxPlayer(catalogLookup)
    local inv = makeSandboxContainer(catalogLookup, 50.0)
    local descriptor = {
        getForename = function() return "Survivor" end,
        getSurname = function() return "Tester" end,
    }
    local player = {
        _inv = inv,
        _username = "sandbox_player",
        _desc = descriptor,
    }
    function player:getInventory() return self._inv end
    function player:getUsername() return self._username end
    function player:getDisplayName() return "Survivor Tester" end
    function player:getFullName() return "Survivor Tester" end
    function player:getDescriptor() return self._desc end
    function player:getMaxWeight() return 50.0 end
    function player:getInventoryWeight() return self._inv:getCapacityWeight() end
    function player:isEquipped() return false end
    function player:isEquippedClothing() return false end
    function player:getPrimaryHandItem() return nil end
    function player:getSecondaryHandItem() return nil end
    function player:getClothingItem_Back() return nil end
    return player
end

function M.Init(catalogLookup, saveState)
    M.catalogLookup = catalogLookup
    M.player = makeSandboxPlayer(catalogLookup)

    -- Expose PZ globals expected by PsychopatzCore + DTCommon real Lua modules
    _G.instanceItem = function(ft)
        return makeSandboxItem(tostring(ft or ""), catalogLookup)
    end
    _G.getSpecificPlayer = function() return M.player end
    _G.getPlayer = function() return M.player end
    _G.getScriptManager = function()
        return {
            FindItem = function(_, ft)
                local meta = catalogLookup(tostring(ft or ""))
                if not meta then return nil end
                return {
                    getFullName = function() return meta.fullType end,
                    getDisplayName = function() return meta.displayName or meta.fullType end,
                    getActualWeight = function() return tonumber(meta.weight) or 0.5 end,
                }
            end,
        }
    end
    _G.getGameTime = function()
        return {
            getWorldAgeHours = function() return _simWorldAgeHours end,
        }
    end

    -- Reset DTCommon storage in-memory for clean sandbox state
    local Storage = DTCommon.Storage
    if Storage and type(Storage.ResetForTests) == "function" then
        Storage.ResetForTests()
    end
    -- Ensure server authority in standalone sandbox
    if PsychopatzCore and PsychopatzCore.RuntimeRole then
        PsychopatzCore.RuntimeRole.HasServerAuthority = function() return true end
        PsychopatzCore.RuntimeRole.IsAuthority = function() return true end
        PsychopatzCore.RuntimeRole.AllowsServerCode = function() return true end
        PsychopatzCore.RuntimeRole.AllowsClientCode = function() return true end
    end
    if PsychopatzCore and PsychopatzCore.EngineSignals then
        PsychopatzCore.EngineSignals.GetWorldAgeHours = function() return _simWorldAgeHours end
    end

    -- Ensure PsychopatzCore.Currency + Server Currency + Actors social + Feeling stack load live
    pcall(require, "PsychopatzCore/Economy/PsychopatzCurrency")
    pcall(require, "PsychopatzCore/Economy/PsychopatzCurrencyServer")
    pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
    pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
    pcall(require, "PsychopatzCore/Actors/PsychopatzActorSocialServer")
    pcall(require, "PsychopatzCore/Dialogue/Social/feeling_openers")
    pcall(require, "PsychopatzCore/Dialogue/Social/social_acts_emotional")
    pcall(require, "DTCommon/SocialPolicy/Registry")

    -- Register sandbox trader adapter through the real DTCommon.Integrations seam
    -- (identical seam used by DTAbstract and DTLive in-game).
    if DTCommon.Integrations and type(DTCommon.Integrations.RegisterTraderAdapter) == "function" then
        DTCommon.Integrations.RegisterTraderAdapter("trading_sandbox", {
            priority = 500,
            matches = function() return true end,
            validateAccess = function() return true, "sandbox_physical_access" end,
            getCapacity = function(record, store)
                local cap = DTCommon.TraderCapacity
                local used = cap and cap.ResolveUsedWeight(store) or 0
                local maxW = cap and cap.ResolveMaxWeight(record, store) or 100
                return used, maxW
            end,
            displayName = function(record)
                return record and record.n or nil
            end,
        })
    end

    -- Register & create default sandbox settlement markets across the full maturity spectrum
    local dir = DTCommon.SettlementDirectory
    local mSvc = DTCommon.SettlementMarket
    if mSvc and type(mSvc.GetOrCreate) == "function" then
        for idx, pair in ipairs(SETTLEMENT_META) do
            if dir and type(dir.Register) == "function" then
                pcall(dir.Register, {
                    settlementID = pair.id,
                    name = pair.name,
                    profileID = pair.profile,
                    position = { x = 10000 + idx * 500, y = 10000, z = 0 },
                    provider = "trading_sandbox",
                })
            end
            pcall(mSvc.GetOrCreate, pair.id, { profileID = pair.profile, name = pair.name })
            if DTCommon.WantedOrders and type(DTCommon.WantedOrders.GenerateForSettlement) == "function" then
                pcall(DTCommon.WantedOrders.GenerateForSettlement, pair.id, { now = _simWorldAgeHours, commit = true })
            end
        end
    end

    -- Give the sandbox player starter cash ($1,500) so trading works out of the box
    M.GivePlayerMoney(1500)

    -- Import live traders from the loaded PZ save into DTCommon.Storage (strictly in RAM!)
    M.saveTraderIDs = {}
    if type(saveState) == "table" and saveState.available and type(saveState.traders) == "table" then
        M.ImportSaveTraders(saveState)
    end
    return true
end

function M.ImportSaveTraders(saveState)
    local Storage = DTCommon.Storage
    local Stock = DTCommon.TraderStock
    local Capacity = DTCommon.TraderCapacity
    local Inventory = PsychopatzCore and PsychopatzCore.Inventory or nil
    if not Storage or not Stock or not Inventory then return 0 end

    local data = Storage.GetData()
    local imported = 0
    for tid, tr in pairs(saveState.traders or {}) do
        local archID = tostring(tr.archetypeID or "general")
        local worldRole = tostring(tr.worldRole or "roaming")
        local rec = {
            id = tid,
            n = tostring(tr.name or tid),
            r = "Merchant",
            c = "save_caravan",
            s = "READY",
            b = math.max(0, math.floor(tonumber(tr.budget) or 800)),
            tb = math.max(100, math.floor(tonumber(tr.targetBudget) or 1000)),
            v = 1,
            sp = archID,
            ca = {
                schemaVersion = 1,
                actorID = tid,
                specialtyID = archID,
                worldRole = worldRole,
                homeSettlementID = tr.homeSettlementID or "sb_commercial",
                currentSettlementID = tr.currentSettlementID or "sb_commercial",
                lifecycleState = tostring(tr.lifecycleState or "idle"),
                provider = "DTAbstract",
                providerState = "abstract",
                fromLiveSave = true,
                restock = { intervalHours = 48, earnedOnly = true, lastAt = 0, nextAt = 48, count = tonumber(tr.restockCount) or 0 },
            },
        }
        local maxW = tonumber(tr.maxWeight) or Capacity.ResolveMaxWeight(rec, nil, { worldRole = worldRole })
        local store = Inventory.createVirtualInventory({ maxWeight = maxW })
        local invRows = type(tr.inventory) == "table" and tr.inventory or {}
        for i = 1, #invRows do
            local ir = invRows[i]
            local ft = tostring(ir.fullType or "")
            local qty = math.max(1, math.floor(tonumber(ir.quantity) or 1))
            if ft ~= "" and M.catalogLookup(ft) then
                local enc = Stock.EncodeItem(ft, qty)
                if enc then pcall(store.add, store, enc) end
            end
        end
        Storage.SaveInventory(rec, store)
        data.t[tid] = rec
        ensureSandboxActor(tid, rec.n, rec.r)
        M.saveTraderIDs[tid] = true
        imported = imported + 1
    end
    return imported
end

function M.SpawnTrader(opts)
    opts = type(opts) == "table" and opts or {}
    local archID = tostring(opts.archetypeID or "medic")
    local worldRole = tostring(opts.worldRole or "roaming")
    local profileID = tostring(opts.profileID or "commercial")
    local tier = math.max(1, math.min(4, math.floor(tonumber(opts.tier) or 1)))
    local ArchReg = DTCommon.TraderArchetypes
    local arch = ArchReg and ArchReg.Get(archID) or nil
    if not arch then return nil, "archetype_not_found:" .. archID end

    local settlementMap = {
        refugee = "sb_refugee",
        commercial = "sb_commercial",
        farm = "sb_farm",
        industrial = "sb_industrial",
        military = "sb_military",
    }
    local settlementID = settlementMap[profileID] or "sb_commercial"

    _nextTraderSeq = _nextTraderSeq + 1
    local tid = string.format("sb_%s_%02d", archID, _nextTraderSeq)
    local names = { "Cami Brooks", "Owen Dawson", "Hannah Keller", "Caleb Mercer", "Tessa Grant", "Arthur Hayes", "Nora Sutton", "Gideon Parker" }
    local name = opts.name or names[((_nextTraderSeq - 1) % #names) + 1]

    local Progression = DTCommon.TraderProgression
    local Capacity = DTCommon.TraderCapacity
    local Generator = DTCommon.StockGenerator
    local Stock = DTCommon.TraderStock
    local Storage = DTCommon.Storage
    local Inventory = PsychopatzCore and PsychopatzCore.Inventory or nil

    local baseBudget = ArchReg.DeriveBudget(tid, arch, profileID, { worldRole = worldRole })
    local rec = {
        id = tid,
        n = name,
        r = arch.label or "Merchant",
        c = "sandbox_caravan",
        s = "READY",
        b = baseBudget,
        tb = baseBudget,
        v = 1,
        sp = archID,
        ca = {
            schemaVersion = 1,
            actorID = tid,
            specialtyID = archID,
            worldRole = worldRole,
            homeSettlementID = settlementID,
            currentSettlementID = settlementID,
            lifecycleState = "idle",
            provider = "DTAbstract",
            providerState = "abstract",
            fromLiveSave = false,
            restock = { intervalHours = 48, earnedOnly = true, lastAt = _simWorldAgeHours, nextAt = _simWorldAgeHours + 48, count = 0 },
        },
    }
    local prog = Progression.Ensure(rec)
    if tier > 1 then
        prog.tier = tier
        prog.xp = Progression.TIER_THRESHOLDS[tier] or 0
        if tier >= 3 then prog.upgrades.pack = 1 end
        if tier >= 4 then prog.upgrades.supplyLine = true end
        local scaledB = math.floor(baseBudget * Progression.BudgetMultiplier(rec))
        rec.b = scaledB
        rec.tb = scaledB
    end

    local maxW = Capacity.ResolveMaxWeight(rec, nil, { worldRole = worldRole })
    local slotLim = Capacity.ResolveSlotLimit(rec, arch, { worldRole = worldRole })
    local store = Inventory.createVirtualInventory({ maxWeight = maxW })
    local cands = Generator.GenerateCandidates({
        seed = tid .. "|init",
        specialty = archID,
        settlementProfileID = profileID,
        wealth = (tier >= 4 and 0.85) or (tier >= 3 and 0.65) or 0.50,
        worldRole = worldRole,
        progression = prog,
        maxWeight = maxW,
        itemCount = slotLim,
    }, Stock.Price)
    for i = 1, #(cands or {}) do
        local c = cands[i]
        local enc = Stock.EncodeItem(c.fullType, c.quantity)
        if enc then pcall(store.add, store, enc) end
    end
    Storage.SaveInventory(rec, store)
    Storage.GetData().t[tid] = rec
    ensureSandboxActor(tid, rec.n, rec.r)
    return M.SummarizeTrader(tid, rec)
end

function M.SummarizeTrader(tid, rec)
    local ArchReg = DTCommon.TraderArchetypes
    local Progression = DTCommon.TraderProgression
    local arch = ArchReg and ArchReg.Get(rec.sp) or nil
    local carry = Progression and type(Progression.CarryBreakdown) == "function"
        and Progression.CarryBreakdown(rec) or nil
    return {
        id = tid,
        name = rec.n or tid,
        archetypeID = rec.sp or "general",
        archetypeLabel = arch and arch.label or (rec.sp or "General"),
        worldRole = rec.ca and rec.ca.worldRole or "roaming",
        budget = tonumber(rec.b) or 0,
        targetBudget = tonumber(rec.tb) or 0,
        crewCount = carry and carry.crewCount or 1,
        wornBagCount = carry and #(carry.wornBags or {}) or 0,
        wornBagWeight = carry and carry.wornBagWeight or 0,
        fromLiveSave = rec.ca and rec.ca.fromLiveSave == true or false,
    }
end

function M.ListTraders()
    local data = DTCommon.Storage.GetData()
    local out = {}
    for tid, rec in pairs(data.t or {}) do
        out[#out + 1] = M.SummarizeTrader(tid, rec)
    end
    table.sort(out, function(a, b)
        if a.fromLiveSave ~= b.fromLiveSave then return a.fromLiveSave end
        return a.id < b.id
    end)
    return out
end

function M.GivePlayerMoney(amount)
    amount = math.floor(tonumber(amount) or 0)
    if amount <= 0 then return M.GetPlayerMoney() end
    local inv = M.player:getInventory()
    local curr = PsychopatzCore and PsychopatzCore.Currency or nil
    if curr and type(curr.AddUnits) == "function" then
        local ok = pcall(curr.AddUnits, inv, amount)
        if ok then return M.GetPlayerMoney() end
    end
    local item = makeSandboxItem("Base.Money", M.catalogLookup, { count = amount, weight = 0.001, displayName = "Money" })
    inv:AddItem(item)
    return M.GetPlayerMoney()
end

function M.SetPlayerMoney(amount)
    amount = math.max(0, math.floor(tonumber(amount) or 0))
    local inv = M.player:getInventory()
    local keep = {}
    for i = 1, #inv._items do
        local it = inv._items[i]
        if it._fullType ~= "Base.Money" and it._fullType ~= "Base.MoneyBundle" then
            keep[#keep + 1] = it
        end
    end
    inv._items = keep
    if amount > 0 then
        M.GivePlayerMoney(amount)
    end
    return M.GetPlayerMoney()
end

function M.GetPlayerMoney()
    local inv = M.player:getInventory()
    local total = 0
    for i = 1, #inv._items do
        local it = inv._items[i]
        if it._fullType == "Base.Money" then
            total = total + (tonumber(it._count) or 1)
        elseif it._fullType == "Base.MoneyBundle" then
            total = total + (tonumber(it._count) or 1) * 100
        end
    end
    return total
end

function M.GivePlayerItem(fullType, quantity, opts)
    opts = opts or {}
    local ft = tostring(fullType or "")
    if ft == "" then return false, "item_required" end
    local qty = math.max(1, math.min(50, math.floor(tonumber(quantity) or 1)))
    if ft == "Base.Money" then
        M.GivePlayerMoney(qty)
        return true, qty
    end
    local inv = M.player:getInventory()
    for _ = 1, qty do
        inv:AddItem(makeSandboxItem(ft, M.catalogLookup, opts))
    end
    return true, qty
end

function M.ClearPlayerBag(keepMoney)
    M.player:getInventory():clear(keepMoney ~= false)
    return true
end

function M.GetTradeState(traderID)
    local Service = DTCommon.TraderService
    local Grade = DTCommon.CommerceGrade
    local Progression = DTCommon.TraderProgression
    local rec = Service.GetRecord(traderID)
    if not rec then return nil, "trader_not_found" end

    local snap, err = Service.Snapshot(traderID, M.player)
    if not snap then return nil, err or "snapshot_failed" end

    -- Annotate Commerce Grade on trader items for clear UI visibility
    for i = 1, #(snap.items or {}) do
        local row = snap.items[i]
        local meta = M.catalogLookup(row.fullType)
        row.grade = meta and Grade.Evaluate(meta) or 1
        row.category = meta and meta.category or ""
        row.subcategory = meta and meta.subcategory or ""
    end
    for i = 1, #(snap.sellRows or {}) do
        local row = snap.sellRows[i]
        local meta = M.catalogLookup(row.fullType)
        row.grade = meta and Grade.Evaluate(meta) or 1
        row.category = meta and meta.category or ""
    end

    local prog = Progression.Ensure(rec)
    local carry = type(Progression.CarryBreakdown) == "function" and Progression.CarryBreakdown(rec) or nil
    local mSvc = DTCommon.SettlementMarket
    local sid = rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID) or nil
    local market = sid and mSvc and mSvc.Get(sid) or nil
    local maturity = market and mSvc and type(mSvc.ResolveMaturity) == "function"
        and mSvc.ResolveMaturity(market) or nil
    local wantedLabels = {}
    if market and type(market.wantedTags) == "table" then
        for i = 1, #market.wantedTags do
            wantedLabels[#wantedLabels + 1] = tostring(market.wantedTags[i])
        end
    end
    local social = snapshotSocial(rec)
    local activeEvents = sid and listActiveSettlementEvents(sid) or {}
    local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
    local demInfo = DemMod and type(DemMod.Resolve) == "function" and DemMod.Resolve(rec) or nil
    local standingInfo = DemMod and type(DemMod.ResolveStanding) == "function" and DemMod.ResolveStanding(rec, M.player) or nil

    return {
        trader = M.SummarizeTrader(traderID, rec),
        budget = snap.budget,
        targetBudget = rec.tb or 0,
        usedWeight = snap.usedWeight or 0,
        maxWeight = snap.maxWeight or 0,
        stockVersion = snap.stockVersion or 1,
        marketRevision = snap.marketRevision,
        eventRevision = snap.eventRevision,
        quoteContextRevision = snap.quoteContextRevision,
        settlementID = snap.settlementID or sid,
        settlement = market and {
            id = sid,
            profileID = market.profileID,
            wealth = math.floor((tonumber(market.wealth) or 0.5) * 1000) / 1000,
            treasury = tonumber(market.treasury) or 0,
            maturity = maturity and maturity.label or "Trading Post",
            maturityID = maturity and maturity.id or "post",
            activeEvents = activeEvents,
        } or nil,
        social = social,
        demeanor = demInfo,
        standing = standingInfo,
        carry = carry,
        wantedTags = wantedLabels,
        playerMoney = M.GetPlayerMoney(),
        playerWeight = M.player:getInventoryWeight(),
        playerMaxWeight = M.player:getMaxWeight(),
        progression = {
            tier = prog.tier,
            tierLabel = Progression.GetTierLabel(prog.tier),
            xp = prog.xp,
            nextTierXP = Progression.TIER_THRESHOLDS[math.min(4, prog.tier + 1)] or prog.xp,
            cycleXP = prog.cycleXP,
            maxCycleXP = Progression.MAX_CYCLE_XP,
            turnover = prog.turnover,
            trades = prog.trades,
            ordersFilled = prog.ordersFilled,
            routesDone = prog.routesDone,
            crewCount = prog.crewCount or 1,
            wornBags = prog.wornBags or {},
            upgrades = prog.upgrades,
            lastRouteProfile = prog.lastRouteProfile,
            secondaryBias = prog.secondaryBias,
            playerSold = prog.playerSold,
        },
        items = snap.items or {},
        sellRows = snap.sellRows or {},
    }
end

function M.ExecuteTrade(traderID, buyItems, sellItems, acceptShortfallAsGift)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local Progression = DTCommon.TraderProgression
    local mSvc = DTCommon.SettlementMarket
    local rec = Service.GetRecord(traderID)
    if not rec then return nil, "trader_not_found" end
    ensureSandboxActor((rec.ca and rec.ca.actorID) or traderID, rec.n, rec.r)
    local snap = Service.Snapshot(traderID, M.player)
    if not snap then return nil, "snapshot_failed" end

    local sid = snap.settlementID or (rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID))
    local beforeSocial = snapshotSocial(rec)
    local beforeMarket = sid and mSvc and mSvc.Get(sid) or nil
    local beforeEvents = {}
    if sid then
        for _, ev in ipairs(listActiveSettlementEvents(sid)) do
            beforeEvents[ev.eventID] = true
        end
    end
    local beforeCarry = Progression and Progression.CarryBreakdown(rec) or nil
    local beforeProg = Progression and Progression.Ensure(rec) or nil
    local beforeCold = beforeProg and beforeProg.upgrades and beforeProg.upgrades.coldStorage == true
    local beforeSupplyLine = beforeProg and beforeProg.upgrades and beforeProg.upgrades.supplyLine == true

    -- Map requested buy/sell rows + display labels for natural spoken dialogue
    local buyByFt = {}
    for i = 1, #(snap.items or {}) do
        local r = snap.items[i]
        buyByFt[r.fullType] = r
    end
    local sellByFt = {}
    for i = 1, #(snap.sellRows or {}) do
        local r = snap.sellRows[i]
        sellByFt[r.fullType] = r
    end
    local sellRows = {}
    local sellTotalEst = 0
    local hadPreferredSell = false
    for i = 1, #(sellItems or {}) do
        local req = sellItems[i]
        local ft = tostring(req.fullType or "")
        local qty = math.max(1, math.floor(tonumber(req.quantity) or 1))
        local row = sellByFt[ft]
        if not row or type(row.itemIDs) ~= "table" or #row.itemIDs < qty then
            return { accepted = false, reason = "item_unavailable:" .. ft }
        end
        if row.appetiteTier == "PREFERRED" or row.appetiteTier == "WANTED" then
            hadPreferredSell = true
        end
        sellTotalEst = sellTotalEst + (tonumber(row.unitPrice) or 0) * qty
        local ids = {}
        local idQtys = {}
        for j = 1, qty do
            ids[j] = tostring(row.itemIDs[j])
            idQtys[j] = 1
        end
        sellRows[#sellRows + 1] = {
            fullType = ft,
            displayName = row.displayName,
            quantity = qty,
            itemIDs = ids,
            itemIDQuantities = idQtys,
        }
    end

    local buyRows = {}
    local buyTotalEst = 0
    for i = 1, #(buyItems or {}) do
        local req = buyItems[i]
        local ft = tostring(req.fullType or "")
        local qty = math.max(1, math.floor(tonumber(req.quantity) or 1))
        if ft ~= "" then
            local row = buyByFt[ft]
            buyTotalEst = buyTotalEst + (tonumber(row and row.unitPrice) or 0) * qty
            buyRows[#buyRows + 1] = {
                fullType = ft,
                displayName = row and row.displayName or nil,
                quantity = qty,
            }
        end
    end

    local playerMoneyBefore = M.GetPlayerMoney()
    local traderCashBefore = tonumber(rec.b) or 0
    local reqID = "sb_req_" .. tostring(_nextItemId)
    _nextItemId = _nextItemId + 1
    local tExec0 = os.clock()
    local res = Service.ExecuteTradeBasket(M.player, {
        traderID = traderID,
        requestID = reqID,
        buyRows = buyRows,
        sellRows = sellRows,
        observedStockVersion = snap.stockVersion or rec.v or 1,
        observedQuoteRevision = snap.quoteRevision or snap.stockVersion or rec.v or 1,
        observedMarketRevision = snap.marketRevision,
        acceptShortfallAsGift = acceptShortfallAsGift == true,
    })
    local execMs = math.floor((os.clock() - tExec0) * 10000) / 10

    -- Build detailed subsystem telemetry trace (like convo_sandbox)
    local trace = {}
    if res and res.accepted then
        trace[#trace + 1] = {
            kind = "TRADE",
            label = "Service.ExecuteTradeBasket",
            detail = string.format("buy=%d sell=%d net=$%d cash=$%d",
                #buyRows, #sellRows, tonumber(res.totalValue) or 0, tonumber(rec.b) or 0),
            ms = execMs,
        }
        -- Social relationship telemetry
        local afterSocial = snapshotSocial(rec)
        if afterSocial.available then
            local dApp = (afterSocial.approval or 0) - (beforeSocial.approval or 0)
            local dFam = (afterSocial.familiarity or 0) - (beforeSocial.familiarity or 0)
            local dRel = (afterSocial.reliability or 0) - (beforeSocial.reliability or 0)
            trace[#trace + 1] = {
                kind = "SOCIAL",
                label = "CoreActorPolicy.RecordTradeEvent",
                detail = string.format("app %+d (->%d) | fam %+d (->%d) | rel %+d (->%d) | stance=%s",
                    dApp, afterSocial.approval, dFam, afterSocial.familiarity, dRel, afterSocial.reliability, tostring(afterSocial.tier)),
                ms = 0,
            }
        end
        -- Caravan physical upgrades (bags, cooler, crew recruitment)
        local afterCarry = Progression and Progression.CarryBreakdown(rec) or nil
        local afterProg = Progression and Progression.Get(rec) or nil
        if beforeCarry and afterCarry then
            if afterCarry.wornBagWeight > beforeCarry.wornBagWeight then
                trace[#trace + 1] = {
                    kind = "CARAVAN",
                    label = "EquipBag",
                    detail = string.format("wornBags=%d (%d->%d wt) | totalPhysical=%d wt",
                        #afterCarry.wornBags, beforeCarry.wornBagWeight, afterCarry.wornBagWeight, afterCarry.totalPhysicalWeight),
                    ms = 0,
                }
            end
            if afterCarry.crewCount > beforeCarry.crewCount then
                trace[#trace + 1] = {
                    kind = "CARAVAN",
                    label = "CrewRecruited",
                    detail = string.format("crew %d -> %d members | baseCarry=%d wt + bags=%d wt",
                        beforeCarry.crewCount, afterCarry.crewCount, afterCarry.baseCrewWeight, afterCarry.wornBagWeight),
                    ms = 0,
                }
            end
        end
        if afterProg and afterProg.upgrades then
            if not beforeCold and afterProg.upgrades.coldStorage then
                trace[#trace + 1] = { kind = "CARAVAN", label = "ColdStorageInstalled", detail = "perishables shielded on restock", ms = 0 }
            end
            if not beforeSupplyLine and afterProg.upgrades.supplyLine then
                trace[#trace + 1] = { kind = "CARAVAN", label = "SupplyLineUnlocked", detail = "+15% budget & deeper stock reach", ms = 0 }
            end
        end
        -- Economy & Market Gossip telemetry
        if sid and mSvc then
            local afterMarket = mSvc.Get(sid)
            if beforeMarket and afterMarket then
                local dw = (tonumber(afterMarket.wealth) or 0) - (tonumber(beforeMarket.wealth) or 0)
                local dt = (tonumber(afterMarket.treasury) or 0) - (tonumber(beforeMarket.treasury) or 0)
                if math.abs(dw) >= 0.0005 or dt ~= 0 then
                    local mat = mSvc.ResolveMaturity(afterMarket)
                    trace[#trace + 1] = {
                        kind = "SETTLEMENT",
                        label = "ApplyCommunityGrowth(" .. tostring(sid) .. ")",
                        detail = string.format("wealth %+.3f (->%.3f %s) | treasury %+d (->%d)",
                            dw, tonumber(afterMarket.wealth) or 0, mat.label, dt, tonumber(afterMarket.treasury) or 0),
                        ms = 0,
                    }
                end
            end
            local afterEvents = listActiveSettlementEvents(sid)
            for _, ev in ipairs(afterEvents) do
                if not beforeEvents[ev.eventID] then
                    trace[#trace + 1] = {
                        kind = "GOSSIP",
                        label = "MarketEvent:" .. tostring(ev.type),
                        detail = tostring(ev.headline) .. " (by " .. tostring(ev.actorHint or "some traveler") .. ")",
                        ms = 0,
                    }
                end
            end
        end
    else
        trace[#trace + 1] = {
            kind = "TRADE",
            label = "ExecuteTradeBasket:REJECTED",
            detail = tostring(res and res.reason or "unknown"),
            ms = execMs,
        }
    end

    -- Generate two-sided natural spoken trade exchange via real DTCommon_TraderDialogueLines
    local spokenBeat = nil
    local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
    if okDL and type(DL) == "table" and type(DL.FormatTradeBeat) == "function" then
        local afterSocialForDlg = snapshotSocial(rec)
        spokenBeat = DL.FormatTradeBeat({
            requestID = reqID,
            buyRows = buyRows,
            sellRows = sellRows,
            buyTotal = buyTotalEst,
            sellTotal = sellTotalEst,
            hadPreferredSell = hadPreferredSell,
            giftedShortfall = res and res.giftedShortfall or 0,
            playerMoney = playerMoneyBefore,
            traderCash = traderCashBefore,
        }, res, afterSocialForDlg, {
            traderID = traderID,
            archetypeID = rec.sp,
            playerMoney = playerMoneyBefore,
            traderCash = traderCashBefore,
        })
        if spokenBeat then
            trace[#trace + 1] = {
                kind = "CONVO",
                label = "TradeBeat:" .. tostring(spokenBeat.topic or "exchange"),
                detail = "pool=" .. tostring(spokenBeat.pool or "dt.trader.trade_exchange"),
                ms = 0,
            }
        end
    end
    res.spokenBeat = spokenBeat
    res.reactionLine = spokenBeat and spokenBeat.npcLine or nil
    res.trace = trace
    res.totalMs = math.floor((os.clock() - t0) * 10000) / 10
    res.tradeState = M.GetTradeState(traderID)
    return res
end

function M.RestockTrader(traderID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local Storage = DTCommon.Storage
    local Restock = DTCommon.TraderRestock
    local rec = Service.GetRecord(traderID)
    if not rec then return nil, "trader_not_found" end
    local store = Storage.LoadInventory(rec)
    if not store then return nil, "stock_unavailable" end
    _simWorldAgeHours = _simWorldAgeHours + 48
    local res, err = Restock.Run(rec, store, {
        authority = "server",
        force = true,
        now = _simWorldAgeHours,
    })
    if not res then return nil, err or "restock_failed" end
    Storage.SaveInventory(rec, store)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "ECONOMY",
            label = "TraderRestock.Run (+48h)",
            detail = string.format("added=%d trimmed=%d protectedSold=%d cashDelta=%+d",
                res.added or 0, res.trimmedStale or 0, res.protectedSold or 0, res.cashDelta or 0),
            ms = dtMs,
        },
    }
    if res.crewRecruited and res.crewRecruited.recruited then
        trace[#trace + 1] = {
            kind = "CARAVAN",
            label = "CrewRecruited",
            detail = string.format("crew %d -> %d (hireAdvance=$%d)",
                res.crewRecruited.previousCrew or 1, res.crewRecruited.crewCount or 2, res.crewRecruited.hireCost or 0),
            ms = 0,
        }
    end
    res.trace = trace
    res.worldAgeHours = _simWorldAgeHours
    res.tradeState = M.GetTradeState(traderID)
    return res
end

function M.SimulateRouteVisit(traderID, profileID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local Progression = DTCommon.TraderProgression
    local rec = Service.GetRecord(traderID)
    if not rec then return nil, "trader_not_found" end
    profileID = tostring(profileID or "farm")
    local sidMap = {
        refugee = "sb_refugee",
        commercial = "sb_commercial",
        farm = "sb_farm",
        industrial = "sb_industrial",
        military = "sb_military",
    }
    local sid = sidMap[profileID] or "sb_farm"
    rec.ca.currentSettlementID = sid
    local mSvc = DTCommon.SettlementMarket
    local market = mSvc and mSvc.Get(sid) or { profileID = profileID }
    local res = Progression.RecordRouteVisit(rec, sid, market)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "CARAVAN",
            label = "RouteVisit -> " .. tostring(sid),
            detail = string.format("profile=%s | routesDone=%d", profileID, res and res.routesDone or 0),
            ms = dtMs,
        },
    }
    if res and res.crewRecruited and res.crewRecruited.recruited then
        trace[#trace + 1] = {
            kind = "CARAVAN",
            label = "CrewRecruited",
            detail = string.format("crew %d -> %d (hireAdvance=$%d)",
                res.crewRecruited.previousCrew or 1, res.crewRecruited.crewCount or 2, res.crewRecruited.hireCost or 0),
            ms = 0,
        }
    end
    return {
        route = res,
        profileID = profileID,
        trace = trace,
        tradeState = M.GetTradeState(traderID),
    }
end

function M.GiveGift(traderID, fullType)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local GiftsMod = DTCommon.TraderGifts or require "DTCommon/DTCommon_TraderGifts"
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    ensureSandboxActor((rec.ca and rec.ca.actorID) or traderID, rec.n, rec.r)
    if not GiftsMod or type(GiftsMod.GiveGift) ~= "function" then
        return nil, "gift_service_unavailable"
    end
    local gRes, err = GiftsMod.GiveGift(rec, M.player, fullType)
    if not gRes then return nil, err or "gift_failed" end

    local StockQA = DTCommon and DTCommon.TraderConvoStockQA or nil
    local meta = M.catalogLookup(fullType)
    local itemName = (StockQA and type(StockQA.HumanizeItemName) == "function")
        and StockQA.HumanizeItemName(meta and meta.displayName or fullType, fullType)
        or fullType
    local playerLine = "Here, take this " .. tostring(itemName) .. " - on the house."
    local npcLine = "Appreciate it."
    local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
    if okDL and type(DL) == "table" and type(DL.FormatGiftReaction) == "function" then
        npcLine = DL.FormatGiftReaction(gRes, gRes.after, tostring(traderID) .. ":" .. tostring(fullType))
    end
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "SOCIAL",
            label = "GiveGift:" .. tostring(gRes.outcome),
            detail = string.format("item=%s | app %+d (->%d) | fam %+d (->%d) | standing=%s | priceMod=%+d%%",
                tostring(fullType), gRes.dApproval or 0, gRes.after.approval or 0,
                gRes.dFamiliarity or 0, gRes.after.familiarity or 0,
                tostring(gRes.after.label), tonumber(gRes.after.pricePercent) or 0),
            ms = dtMs,
        },
    }
    if gRes.equippedBag and gRes.equippedBag.equipped then
        trace[#trace + 1] = {
            kind = "CARAVAN",
            label = "EquipBag (Gift)",
            detail = string.format("bag +%d wt equipped immediately", tonumber(gRes.equippedBag.capacity) or 0),
            ms = 0,
        }
    end
    return {
        ok = true,
        accepted = gRes.accepted,
        outcome = gRes.outcome,
        speaker = rec.n or traderID,
        playerLine = playerLine,
        npcLine = npcLine,
        trace = trace,
        tradeState = M.GetTradeState(traderID),
    }
end

function M.SetStandingPreset(traderID, preset)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local DemMod = DTCommon.TraderDemeanor
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    ensureSandboxActor((rec.ca and rec.ca.actorID) or traderID, rec.n, rec.r)
    if not DemMod or type(DemMod.SetStandingForTesting) ~= "function" then
        return nil, "demeanor_service_unavailable"
    end
    local sRes, err = DemMod.SetStandingForTesting(rec, M.player, preset)
    if not sRes then return nil, err or "standing_preset_failed" end
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "SOCIAL",
            label = "SetStanding:" .. tostring(preset),
            detail = string.format("app=%d res=%d fam=%d | standing=%s | priceMod=%+d%%",
                sRes.after.approval or 0, sRes.after.respect or 0, sRes.after.familiarity or 0,
                tostring(sRes.after.label), tonumber(sRes.after.pricePercent) or 0),
            ms = dtMs,
        },
    }
    if sRes.feelingTrace then
        trace[#trace + 1] = { kind = "FEELING", label = "Feeling.Resolve", detail = sRes.feelingTrace, ms = 0 }
    end
    return {
        ok = true,
        preset = preset,
        trace = trace,
        tradeState = M.GetTradeState(traderID),
    }
end

function M.SetFeelingPreset(traderID, feelingName)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local DemMod = DTCommon.TraderDemeanor
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    ensureSandboxActor((rec.ca and rec.ca.actorID) or traderID, rec.n, rec.r)
    if not DemMod or type(DemMod.SetFeelingForTesting) ~= "function" then
        return nil, "feeling_service_unavailable"
    end
    local fRes, err = DemMod.SetFeelingForTesting(rec, M.player, feelingName, "moderate")
    if not fRes then return nil, err or "feeling_preset_failed" end
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    return {
        ok = true,
        feeling = fRes.feeling,
        feelingFamily = fRes.feelingFamily,
        feelingIntensity = fRes.feelingIntensity,
        trace = {
            {
                kind = "FEELING",
                label = "SetFeeling:" .. tostring(fRes.feeling),
                detail = tostring(fRes.feelingTrace or fRes.feeling),
                ms = dtMs,
            },
        },
        tradeState = M.GetTradeState(traderID),
    }
end

function M.AuditFeelingCoverage()
    local t0 = os.clock()
    local okAud, Audit = pcall(require, "PsychopatzCore/ConvoEngine/DialogueQualityAudit")
    if not okAud or type(Audit) ~= "table" or type(Audit.AuditFeelingCoverage) ~= "function" then
        return nil, "dialogue_quality_audit_unavailable"
    end
    local coreCov = Audit.AuditFeelingCoverage({ owner = "PsychopatzCore", backlogLimit = 5 })
    local dtCov = Audit.AuditFeelingCoverage({ owner = "DynamicTrading", backlogLimit = 5 })
    local openerProbe = Audit.ProbePoolFeelings("feeling.opener")
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    return {
        core = coreCov,
        dt = dtCov,
        openerExact = openerProbe and openerProbe.exactHits or 0,
        trace = {
            {
                kind = "FEELING",
                label = "AuditFeelingCoverage",
                detail = string.format("feeling.opener=%d/12 exact | Core=%d/%d aware | DT=%d/%d aware (flat=%d)",
                    openerProbe and openerProbe.exactHits or 0,
                    coreCov.feelingAwarePools or 0, coreCov.poolCount or 0,
                    dtCov.feelingAwarePools or 0, dtCov.poolCount or 0, dtCov.flatPools or 0),
                ms = dtMs,
            },
        },
    }
end

function M.ListSettlements()
    local mSvc = DTCommon.SettlementMarket
    local out = {}
    for _, meta in ipairs(SETTLEMENT_META) do
        local m = mSvc and mSvc.Get(meta.id) or nil
        if m then
            local mat = mSvc.ResolveMaturity(m)
            out[#out + 1] = {
                id = meta.id,
                name = meta.name,
                profileID = m.profileID,
                wealth = math.floor((tonumber(m.wealth) or 0.5) * 1000) / 1000,
                treasury = tonumber(m.treasury) or 0,
                maturity = mat.label,
                maturityID = mat.id,
                foodSupply = math.floor(((m.categories.Food and m.categories.Food.supply) or 0.5) * 100),
                medSupply = math.floor(((m.categories.Medical and m.categories.Medical.supply) or 0.5) * 100),
                activeEvents = listActiveSettlementEvents(meta.id),
            }
        end
    end
    return out
end

function M.SimulateSettlementEvent(settlementID, kind, activeTraderID)
    local t0 = os.clock()
    local mSvc = DTCommon.SettlementMarket
    if not mSvc then return nil, "market_unavailable" end
    local sid = tostring(settlementID or "sb_refugee")
    local before = mSvc.Get(sid)
    if not before then return nil, "settlement_not_found:" .. sid end
    _simWorldAgeHours = _simWorldAgeHours + 6

    local spec
    if kind == "scavenge" then
        spec = {
            source = "ph_scavenge",
            wealthDelta = 0.04,
            treasuryDelta = 320,
            yields = { food = 10, water = 8, medical = 5, materials = 8 },
            now = _simWorldAgeHours,
        }
    elseif kind == "excursion" then
        spec = {
            source = "resident_excursion",
            wealthDelta = 0.05,
            treasuryDelta = 480,
            yields = { food = 6, supplies = 8, tools = 6, materials = 5 },
            now = _simWorldAgeHours,
        }
    elseif kind == "raid" then
        spec = {
            source = "community_raid",
            wealthDelta = -0.09,
            treasuryDelta = -450,
            categories = {
                Food = { supplyDelta = -0.18, demandDelta = 0.20 },
                Medical = { supplyDelta = -0.15, demandDelta = 0.22 },
                Weapon = { supplyDelta = -0.10, demandDelta = 0.16 },
            },
            now = _simWorldAgeHours,
        }
    else
        return nil, "unknown_event_kind:" .. tostring(kind)
    end

    local after, changed = mSvc.ApplyCommunityGrowth(sid, spec)
    if DTCommon.MarketEventProducer and type(DTCommon.MarketEventProducer.EvaluateSettlement) == "function" then
        pcall(DTCommon.MarketEventProducer.EvaluateSettlement, sid, { now = _simWorldAgeHours })
    end
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local matBefore = mSvc.ResolveMaturity(before)
    local matAfter = mSvc.ResolveMaturity(after or before)
    local trace = {
        {
            kind = "SETTLEMENT",
            label = "Sim:" .. tostring(kind) .. " (" .. sid .. ")",
            detail = string.format("wealth %.3f->%.3f (%s->%s) | treasury $%d->$%d",
                before.wealth or 0, (after or before).wealth or 0,
                matBefore.label, matAfter.label,
                before.treasury or 0, (after or before).treasury or 0),
            ms = dtMs,
        },
    }
    return {
        changed = changed,
        settlements = M.ListSettlements(),
        trace = trace,
        tradeState = activeTraderID and M.GetTradeState(activeTraderID) or nil,
    }
end

local function percentile(sortedArr, p)
    if #sortedArr == 0 then return 0 end
    local idx = math.max(1, math.min(#sortedArr, math.ceil(#sortedArr * p)))
    return math.floor(sortedArr[idx] * 100) / 100
end

function M.RunBenchmark(traderID)
    local Service = DTCommon.TraderService
    local Storage = DTCommon.Storage
    local Restock = DTCommon.TraderRestock
    local Codec = DTCommon.TraderCodec
    local MarketCodec = DTCommon.MarketCodec
    local mSvc = DTCommon.SettlementMarket
    local Producer = DTCommon.MarketEventProducer
    local rec = (traderID and Service.GetRecord(traderID)) or nil
    if not rec then
        local list = M.ListTraders()
        if list[1] then rec = Service.GetRecord(list[1].id); traderID = list[1].id end
    end
    if not rec then return nil, "no_trader_for_benchmark" end

    local snapTimes = {}
    for _ = 1, 25 do
        local t0 = os.clock()
        Service.Snapshot(traderID, M.player)
        snapTimes[#snapTimes + 1] = (os.clock() - t0) * 1000
    end
    table.sort(snapTimes)

    local restockTimes = {}
    local store = Storage.LoadInventory(rec)
    for i = 1, 5 do
        local t0 = os.clock()
        Restock.Run(rec, store, { authority = "server", force = true, now = _simWorldAgeHours + i * 48 })
        restockTimes[#restockTimes + 1] = (os.clock() - t0) * 1000
    end
    table.sort(restockTimes)

    local flowTimes = {}
    for i = 1, 15 do
        local t0 = os.clock()
        mSvc.ApplyTradeFlow("sb_commercial", {}, { { fullType = "Base.Bandage", quantity = 1 } }, { now = _simWorldAgeHours + i })
        if Producer and type(Producer.EvaluateSettlement) == "function" then
            Producer.EvaluateSettlement("sb_commercial", { now = _simWorldAgeHours + i, actorHint = "Bench" })
        end
        flowTimes[#flowTimes + 1] = (os.clock() - t0) * 1000
    end
    table.sort(flowTimes)

    local traderColdBytes, traderHotBytes, marketBytes = 0, 0, 0
    local okBC, BinaryCodec = pcall(require, "PsychopatzCore/Storage/PsychopatzBinaryCodec")
    if okBC and type(BinaryCodec) == "table" and type(BinaryCodec.newShardWriter) == "function" and Codec then
        local function measureShard(writeFn)
            local sw = BinaryCodec.newShardWriter()
            writeFn(sw)
            local prep = sw:finalize()
            local payload = prep and (prep.payload or prep.bytes) or ""
            return (BinaryCodec.HEADER_BYTES or 28) + 2 + #tostring(payload)
        end
        local cold, hot = Codec.splitTrader(traderID, rec)
        local ok1, b1 = pcall(measureShard, function(sw) Codec.writeColdBucket(sw, { cold }) end)
        if ok1 then traderColdBytes = b1 end
        local ok2, b2 = pcall(measureShard, function(sw) Codec.writeHotBucket(sw, { hot }) end)
        if ok2 then traderHotBytes = b2 end
        if MarketCodec and type(MarketCodec.writeMarkets) == "function" then
            local ok3, b3 = pcall(measureShard, function(sw) MarketCodec.writeMarkets(sw, Storage.GetMarketData()) end)
            if ok3 then marketBytes = b3 end
        end
    end

    local mCount = #M.ListSettlements()
    return {
        traderID = traderID,
        snapshotMs = { p50 = percentile(snapTimes, 0.5), p95 = percentile(snapTimes, 0.95), max = percentile(snapTimes, 1.0) },
        restockMs = { p50 = percentile(restockTimes, 0.5), p95 = percentile(restockTimes, 0.95), max = percentile(restockTimes, 1.0) },
        marketFlowMs = { p50 = percentile(flowTimes, 0.5), p95 = percentile(flowTimes, 0.95), max = percentile(flowTimes, 1.0) },
        saveBytes = {
            traderCold = traderColdBytes,
            traderHot = traderHotBytes,
            traderTotal = traderColdBytes + traderHotBytes,
            marketsTotal = marketBytes,
            settlementCount = mCount,
            perSettlement = mCount > 0 and math.floor(marketBytes / mCount) or 0,
        },
        trace = {
            {
                kind = "BENCH",
                label = "Perf & Save Footprint",
                detail = string.format("Snap p50=%.2fms | Restock p50=%.2fms | Flow p50=%.2fms | Trader=%dB (cold %d + hot %d) | Market=%dB/town",
                    percentile(snapTimes, 0.5), percentile(restockTimes, 0.5), percentile(flowTimes, 0.5),
                    traderColdBytes + traderHotBytes, traderColdBytes, traderHotBytes,
                    mCount > 0 and math.floor(marketBytes / mCount) or 0),
                ms = 0,
            },
        },
    }
end

return M
