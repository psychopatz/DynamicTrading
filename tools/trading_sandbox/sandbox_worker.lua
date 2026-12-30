-- Persistent stdio JSON-lines Lua 5.1 worker for trading_sandbox.
-- Mirrors psychopatzCore/tools/convo_sandbox/sandbox_worker.lua: loads the real
-- PsychopatzCore + DTCommon Lua modules against the live save + MarketSense catalog.

local SCRIPT_DIR = debug.getinfo(1, "S").source:match("^@(.*/)") or "./"
local CORE_REPO = os.getenv("TRADING_SANDBOX_CORE_REPO")
local DT_REPO = os.getenv("TRADING_SANDBOX_DT_REPO")
assert(CORE_REPO and DT_REPO, "TRADING_SANDBOX_CORE_REPO and TRADING_SANDBOX_DT_REPO required")

-- Keep stdout strictly reserved for JSONL RPC; redirect any mod print() to stderr.
print = function(...)
    local args = { ... }
    local parts = {}
    for i = 1, select("#", ...) do parts[i] = tostring(args[i]) end
    io.stderr:write(table.concat(parts, "\t") .. "\n")
    io.stderr:flush()
end

local function newestRuntime(modDir)
    local h = io.popen(string.format('ls -1 %q 2>/dev/null', modDir), "r")
    if not h then return "42.23" end
    local best, bestMaj, bestMin = nil, -1, -1
    for line in h:lines() do
        local maj, min = line:match("^(%d+)%.(%d+)$")
        if maj then
            maj, min = tonumber(maj), tonumber(min)
            if maj > bestMaj or (maj == bestMaj and min > bestMin) then
                best, bestMaj, bestMin = line, maj, min
            end
        end
    end
    h:close()
    return best or "42.23"
end

local coreRT = newestRuntime(CORE_REPO .. "/Contents/mods/PsychopatzCore")
local dtRT = newestRuntime(DT_REPO .. "/Contents/mods/DTCommon")

local function addLuaPath(path)
    package.path = path .. ";" .. package.path
end

addLuaPath(SCRIPT_DIR .. "?.lua")
addLuaPath(CORE_REPO .. "/tools/convo_sandbox/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/" .. coreRT .. "/media/lua/shared/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/" .. coreRT .. "/media/lua/server/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/common/media/lua/server/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/" .. coreRT .. "/media/lua/client/?.lua")
addLuaPath(CORE_REPO .. "/Contents/mods/PsychopatzCore/common/media/lua/client/?.lua")
addLuaPath(DT_REPO .. "/Contents/mods/DTCommon/" .. dtRT .. "/media/lua/shared/?.lua")
addLuaPath(DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/?.lua")
addLuaPath(DT_REPO .. "/Contents/mods/DTCommon/" .. dtRT .. "/media/lua/client/?.lua")
addLuaPath(DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/client/?.lua")

local json = require("json_codec")
local LiveTrade = require("sandbox_live_trade")
local LiveConvo = require("sandbox_live_convo")

-- Minimal PZ engine globals expected by shared/client mod Lua
Events = Events or setmetatable({}, {
    __index = function(t, k)
        local e = { Add = function() end, Remove = function() end }
        t[k] = e
        return e
    end,
})
isServer = isServer or function() return true end
isClient = isClient or function() return false end
isDebugEnabled = isDebugEnabled or function() return false end
getText = getText or function(k) return tostring(k or "") end
getTextOrNull = getTextOrNull or function() return nil end
ZombRand = ZombRand or function(a, b)
    if b then return a end
    return 0
end

local function listLuaModules(dir)
    local out = {}
    local p = io.popen('find "' .. dir .. '" -maxdepth 1 -type f -name "*.lua" | sort')
    if not p then return out end
    for line in p:lines() do
        local base = line:match("([^/]+)%.lua$")
        if base then out[#out + 1] = base end
    end
    p:close()
    return out
end

-- Minimal globals needed by PsychopatzCore / DTCommon in standalone Lua 5.1
_G.DTCommon = {
    MONEY_FULL_TYPE = "Base.Money",
    OP_BUY = "BUY",
    OP_SELL = "SELL",
    STATUS_READY = "ready",
    DEFAULT_TRADER_NAME = "Trader",
    DEFAULT_TRADER_ROLE = "Merchant",
    DEFAULT_CARAVAN_ID = "caravan",
}

local function loadAllBuiltins()
    local coreDir = CORE_REPO .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Definitions/Archetypes"
    for _, name in ipairs(listLuaModules(coreDir)) do
        pcall(require, "PsychopatzCore/Definitions/Archetypes/" .. name)
    end
    require("DTCommon/00_DTCommon_Init")
    local profDir = DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/MarketProfiles"
    for _, name in ipairs(listLuaModules(profDir)) do
        pcall(require, "DTCommon/Definitions/MarketProfiles/" .. name)
    end
    local evDir = DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/MarketEvents"
    for _, name in ipairs(listLuaModules(evDir)) do
        pcall(require, "DTCommon/Definitions/MarketEvents/" .. name)
    end
    local flDir = DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/Fluids"
    for _, name in ipairs(listLuaModules(flDir)) do
        pcall(require, "DTCommon/Definitions/Fluids/" .. name)
    end
    local archDir = DT_REPO .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Definitions/TraderArchetypes"
    for _, name in ipairs(listLuaModules(archDir)) do
        require("DTCommon/Definitions/TraderArchetypes/" .. name)
    end
    LiveConvo.Init(CORE_REPO, DT_REPO)
end

-- Faithful MarketSense query/sampling shim matching MS_ItemsRegistry_Query.lua semantics
local STATE = {
    items = {},
    obtainable = {},
    byFullType = {},
    byCategory = {},
    bySubcategory = {},
    byTag = {},
    save = nil,
}

local function addToBucket(map, key, row)
    if not key or key == "" then return end
    local list = map[key]
    if not list then
        list = {}
        map[key] = list
    end
    list[#list + 1] = row
end

local function hashSeed(raw)
    local text = tostring(raw or "marketsense")
    local h = 5381
    for i = 1, #text do
        h = (h * 33 + string.byte(text, i)) % 2147483647
    end
    return h > 0 and h or 1
end

local function gcd(a, b)
    while b ~= 0 do
        local t = a % b
        a = b
        b = t
    end
    return a
end

local function coprimeStep(n, seed)
    if n <= 1 then return 1 end
    local step = ((math.floor(n * 0.61803398875) + (seed % n)) % n)
    if step <= 0 then step = 1 end
    if gcd(step, n) == 1 then return step end
    for delta = 1, n do
        local cand = ((step + delta - 1) % n) + 1
        if gcd(cand, n) == 1 then return cand end
    end
    return 1
end

local function subcategoryKey(row)
    local c = tostring(row.category or "")
    local s = tostring(row.subcategory or "")
    if c == "" or s == "" then return nil end
    if string.find(s, ".", 1, true) then return s end
    return c .. "." .. s
end

local function installMarketSenseAdapter(rawItems)
    STATE.items = {}
    STATE.obtainable = {}
    STATE.byFullType = {}
    STATE.byCategory = {}
    STATE.bySubcategory = {}
    STATE.byTag = {}

    for i = 1, #rawItems do
        local r = rawItems[i]
        local row = {
            fullType = tostring(r.fullType or ""),
            displayName = tostring(r.displayName or r.fullType or ""),
            category = tostring(r.category or ""),
            subcategory = tostring(r.subcategory or ""),
            primary = tostring(r.primary or ""),
            price = tonumber(r.price) or 0,
            weight = tonumber(r.weight) or 0.5,
            rarity = tostring(r.rarity or "Common"),
            sourceModId = tostring(r.sourceModId or "Vanilla"),
            tags = type(r.tags) == "table" and r.tags or {},
            expandedTags = type(r.expandedTags) == "table" and r.expandedTags or (type(r.tags) == "table" and r.tags or {}),
            stock = type(r.stock) == "table" and r.stock or { min = 1, max = 4 },
            availability = { obtainable = r.obtainable ~= false, status = (r.obtainable ~= false) and "obtainable" or "excluded" },
            blacklisted = r.blacklisted == true,
        }
        if row.fullType ~= "" then
            STATE.items[#STATE.items + 1] = row
            STATE.byFullType[row.fullType] = row
            if row.availability.obtainable and not row.blacklisted then
                STATE.obtainable[#STATE.obtainable + 1] = row
                addToBucket(STATE.byCategory, row.category, row)
                local sk = subcategoryKey(row)
                if sk then addToBucket(STATE.bySubcategory, sk, row) end
                local seenTag = {}
                local lists = { row.expandedTags, row.tags }
                for l = 1, #lists do
                    for j = 1, #lists[l] do
                        local t = tostring(lists[l][j] or "")
                        if t ~= "" and not seenTag[t] then
                            seenTag[t] = true
                            addToBucket(STATE.byTag, t, row)
                        end
                    end
                end
                if row.rarity and row.rarity ~= "" then
                    seenTag["Rarity." .. row.rarity] = true
                end
                row._tagSet = seenTag
                -- Build deterministic taxonomy signature for lossless Appetite memoization
                local sigTags = {}
                for t in pairs(seenTag) do sigTags[#sigTags + 1] = t end
                table.sort(sigTags)
                row._appetiteSig = row.category .. "|" .. row.subcategory .. "|" .. row.rarity .. "|" .. table.concat(sigTags, ",")
            end
        end
    end

    local function rowHasTag(row, want)
        local lists = { row.expandedTags, row.tags }
        for l = 1, #lists do
            for j = 1, #lists[l] do
                if lists[l][j] == want then return true end
            end
        end
        return false
    end

    local function sampleItems(req)
        req = type(req) == "table" and req or {}
        local limit = math.max(1, tonumber(req.limit) or 16)
        local cat = (req.category and req.category ~= "") and tostring(req.category) or nil
        local sub = (req.subcategory and req.subcategory ~= "") and tostring(req.subcategory) or nil
        if sub and cat and not string.find(sub, ".", 1, true) then
            sub = cat .. "." .. sub
        end
        local tag = (req.tag and req.tag ~= "") and tostring(req.tag) or nil
        local rarity = (req.rarity and req.rarity ~= "") and tostring(req.rarity) or nil
        local maxPrice = tonumber(req.maxPrice)
        local minPrice = tonumber(req.minPrice)
        local moddedOnly = req.moddedOnly == true
        local vanillaOnly = req.vanillaOnly == true

        -- Choose smallest indexed candidate pool (matching MS_ItemsRegistry_Query)
        local pool
        if sub then
            pool = STATE.bySubcategory[sub] or {}
        elseif tag then
            pool = STATE.byTag[tag] or {}
        elseif cat then
            pool = STATE.byCategory[cat] or {}
        else
            pool = STATE.obtainable
        end
        local n = #pool
        if n == 0 then return {} end
        local seed = hashSeed(req.seed or "sample")
        local startIdx = (seed % n) + 1
        local step = coprimeStep(n, seed)
        local out = {}
        local idx = startIdx
        for _ = 1, n do
            local row = pool[idx]
            local ok = true
            if cat and row.category ~= cat then ok = false end
            if ok and sub and subcategoryKey(row) ~= sub then ok = false end
            if ok and tag and not rowHasTag(row, tag) then ok = false end
            if ok and rarity and row.rarity ~= rarity then ok = false end
            if ok and maxPrice and row.price > maxPrice then ok = false end
            if ok and minPrice and row.price < minPrice then ok = false end
            if ok and moddedOnly and (row.sourceModId == "Vanilla" or row.sourceModId == "") then ok = false end
            if ok and vanillaOnly and row.sourceModId ~= "Vanilla" then ok = false end
            if ok then
                out[#out + 1] = row
                if #out >= limit then break end
            end
            idx = ((idx - 1 + step) % n) + 1
        end
        return out
    end

    _G.MarketSense = {
        IsCatalogReady = function() return true end,
        ItemsRegistry = { state = { loaded = true, catalog = { items = STATE.byFullType } } },
        GetCatalogRevision = function() return 1 end,
        GetPricingRevision = function() return 1 end,
        GetActivePolicy = function() return { global = { globalPricePercent = 100 } } end,
        GetCatalogItem = function(ft)
            local row = STATE.byFullType[ft]
            if not row or row.blacklisted then return nil, "market_item_unavailable" end
            return row
        end,
        GetItemMeta = function(ft)
            local row = STATE.byFullType[ft]
            if not row or row.blacklisted then return nil, "market_item_unavailable" end
            return row
        end,
        GetPriceDetails = function(ft)
            local row = STATE.byFullType[ft]
            if not row or row.blacklisted or row.price <= 0 then return nil end
            return { price = row.price }
        end,
        GetPriceDetailsForInstance = function(item)
            local ft = type(item) == "table" and (item.getFullType and item:getFullType() or item.fullType) or tostring(item or "")
            local row = STATE.byFullType[ft]
            if not row or row.blacklisted or row.price <= 0 then return nil end
            local price = row.price
            if type(item) == "table" and type(item.getCondition) == "function" and type(item.getConditionMax) == "function" then
                local c, cm = tonumber(item:getCondition()), tonumber(item:getConditionMax())
                if c and cm and cm > 0 and c < cm then
                    price = math.max(1, math.floor(price * (0.25 + 0.75 * (c / cm)) + 0.5))
                end
            end
            return { price = price }
        end,
        GetTags = function(ft)
            local row = STATE.byFullType[ft]
            if not row then return nil end
            return { tags = row.tags, expandedTags = row.expandedTags }
        end,
        QueryItems = sampleItems,
        SampleItems = sampleItems,
    }
end

local function priceCheckFn(ft)
    local row = STATE.byFullType[ft]
    if not row or row.blacklisted or not row.availability.obtainable or row.price <= 0 then
        return { ok = false, reason = "unavailable" }
    end
    return { ok = true, intrinsicPrice = row.price }
end

local function listContains(list, needle)
    if type(list) ~= "table" then return false end
    for i = 1, #list do
        if list[i] == needle then return true end
    end
    return false
end

-- Exact deterministic check: can archetype `arch` legitimately sell `row` in its
-- dedicated stock pool (guaranteed / core / secondary) passing live Curation?
local function checkArchetypeCanSell(arch, row)
    local Curation = DTCommon.StockCuration
    local tagSet = Curation.CollectTagSet(row)
    local ft = row.fullType
    local cat = row.category
    local subKey = subcategoryKey(row) or ""
    local maxBasePrice = arch.maxBasePrice and tonumber(arch.maxBasePrice) or nil
    if maxBasePrice and row.price > maxBasePrice then
        return false, "price_cap", nil
    end

    -- Exact fullType guaranteed stock (exempt from novelty/perishable, never Trade.Unsellable)
    local guaranteed = arch.guaranteedStock or {}
    for i = 1, #guaranteed do
        local g = guaranteed[i]
        if g.fullType == ft then
            if tagSet["Trade.Unsellable"] == true or tagSet["Hazard.Broken"] == true then
                return false, "unsellable", nil
            end
            return true, nil, "guaranteed"
        end
    end

    -- All selector-driven shelves (guaranteed selectors, core, secondary) must pass live Curation
    local allowed, curReason = Curation.IsAllowedForStock(row, arch)
    if not allowed then
        return false, curReason or "curated_out", nil
    end

    for i = 1, #guaranteed do
        local g = guaranteed[i]
        if not g.fullType then
            if (g.tag and tagSet[g.tag] == true)
                or (g.subcategory and g.subcategory == subKey)
                or (g.category and g.category == cat)
            then
                return true, nil, "guaranteed"
            end
        end
    end

    local sp = arch.stockPolicy or {}
    if subKey ~= "" and listContains(sp.subcategories, subKey) then
        return true, nil, "core"
    end
    if type(sp.tags) == "table" then
        for i = 1, #sp.tags do
            if Curation.MatchesSelector(sp.tags[i], row, tagSet) then
                return true, nil, "core"
            end
        end
    end
    if cat ~= "" and listContains(sp.categories, cat) then
        return true, nil, "core"
    end
    if subKey ~= "" and listContains(sp.secondarySubcategories, subKey) then
        return true, nil, "secondary"
    end
    if type(sp.secondaryTags) == "table" then
        for i = 1, #sp.secondaryTags do
            if Curation.MatchesSelector(sp.secondaryTags[i], row, tagSet) then
                return true, nil, "secondary"
            end
        end
    end
    if cat ~= "" and listContains(sp.secondaryCategories, cat) then
        return true, nil, "secondary"
    end
    return false, "not_in_stock_policy", nil
end

local function selectorHasCatalogMatch(sel)
    sel = tostring(sel or "")
    if sel == "" then return false end
    if string.sub(sel, 1, 5) == "item:" then
        local r = STATE.byFullType[string.sub(sel, 6)]
        return r ~= nil and r.availability.obtainable and not r.blacklisted
    end
    if string.sub(sel, 1, 4) == "cat:" then
        return #(STATE.byCategory[string.sub(sel, 5)] or {}) > 0
    end
    if string.sub(sel, 1, 4) == "sub:" then
        local want = string.sub(sel, 5)
        if #(STATE.bySubcategory[want] or {}) > 0 then return true end
        for k, list in pairs(STATE.bySubcategory) do
            if #list > 0 and string.sub(k, -(#want + 1)) == ("." .. want) then return true end
        end
        return false
    end
    if string.sub(sel, 1, 4) == "tag:" then
        local want = string.sub(sel, 5)
        if #(STATE.byTag[want] or {}) > 0 then return true end
        local wlen = #want
        for t, list in pairs(STATE.byTag) do
            if #list > 0 and string.sub(t, 1, wlen) == want then return true end
        end
        return false
    end
    return #(STATE.byCategory[sel] or {}) > 0
        or #(STATE.bySubcategory[sel] or {}) > 0
        or #(STATE.byTag[sel] or {}) > 0
end

local function auditSelectors(archetypes)
    local Curation = DTCommon.StockCuration
    local dead = {}
    local function pushDead(archId, field, value)
        dead[#dead + 1] = { archetype = archId, field = field, value = value }
    end

    for i = 1, #archetypes do
        local a = archetypes[i]
        local sp = a.stockPolicy or {}
        local bp = a.buyPolicy or {}
        for _, g in ipairs(a.guaranteedStock or {}) do
            if g.fullType then
                local row = STATE.byFullType[g.fullType]
                if not row or not row.availability.obtainable or row.blacklisted then
                    pushDead(a.id, "guaranteedStock.fullType", g.fullType)
                end
            elseif g.tag then
                if #(STATE.byTag[g.tag] or {}) == 0 then
                    pushDead(a.id, "guaranteedStock.tag", g.tag)
                end
            elseif g.subcategory then
                if #(STATE.bySubcategory[g.subcategory] or {}) == 0 then
                    pushDead(a.id, "guaranteedStock.subcategory", g.subcategory)
                end
            elseif g.category then
                if #(STATE.byCategory[g.category] or {}) == 0 then
                    pushDead(a.id, "guaranteedStock.category", g.category)
                end
            end
        end
        for _, c in ipairs(sp.categories or {}) do
            if #(STATE.byCategory[c] or {}) == 0 then pushDead(a.id, "stockPolicy.categories", c) end
        end
        for _, s in ipairs(sp.subcategories or {}) do
            if #(STATE.bySubcategory[s] or {}) == 0 then pushDead(a.id, "stockPolicy.subcategories", s) end
        end
        for _, t in ipairs(sp.tags or {}) do
            if not selectorHasCatalogMatch(t) then pushDead(a.id, "stockPolicy.tags", t) end
        end
        for _, c in ipairs(sp.secondaryCategories or {}) do
            if #(STATE.byCategory[c] or {}) == 0 then pushDead(a.id, "stockPolicy.secondaryCategories", c) end
        end
        for _, s in ipairs(sp.secondarySubcategories or {}) do
            if #(STATE.bySubcategory[s] or {}) == 0 then pushDead(a.id, "stockPolicy.secondarySubcategories", s) end
        end
        for _, t in ipairs(sp.secondaryTags or {}) do
            if not selectorHasCatalogMatch(t) then pushDead(a.id, "stockPolicy.secondaryTags", t) end
        end
        for _, field in ipairs({ "prefers", "accepts", "refuses" }) do
            for _, sel in ipairs(bp[field] or {}) do
                if not selectorHasCatalogMatch(sel) then pushDead(a.id, "buyPolicy." .. field, sel) end
            end
        end
    end

    for _, t in ipairs(Curation.UNIVERSAL_SURVIVAL_TAGS or {}) do
        if #(STATE.byTag[t] or {}) == 0 then
            pushDead("GLOBAL", "StockCuration.UNIVERSAL_SURVIVAL_TAGS", t)
        end
    end
    return dead
end

local function isCurrency(ft)
    return ft == "Base.Money" or ft == "Base.MoneyBundle"
end

local function runFullAudit(opts)
    opts = opts or {}
    local rollsPerArchetype = math.max(0, math.floor(tonumber(opts.rolls) or 5))
    local Archetypes = DTCommon.TraderArchetypes
    local Curation = DTCommon.StockCuration
    local Appetite = DTCommon.TraderAppetite
    local Generator = DTCommon.StockGenerator

    local allArchetypes = Archetypes.List()
    local merchants = {}
    local specialists = {}
    for i = 1, #allArchetypes do
        local a = allArchetypes[i]
        if a.excludeFromMerchantPool ~= true then
            merchants[#merchants + 1] = a
            if a.id ~= "general" and a.id ~= "scavenger" then
                specialists[#specialists + 1] = a
            end
        end
    end

    local deadSelectors = auditSelectors(allArchetypes)
    local emptyStore = { count = function() return 0 end }
    local merchantRecords = {}
    local merchantAppCache = {}
    local merchantSellCache = {}
    local merchantExactGuaranteed = {}
    local merchantHasItemSelector = {}
    for m = 1, #merchants do
        local a = merchants[m]
        merchantRecords[m] = { id = "audit:" .. a.id, sp = a.id, ca = { quirk = "none" } }
        merchantAppCache[m] = {}
        merchantSellCache[m] = {}
        local exactMap = {}
        for _, g in ipairs(a.guaranteedStock or {}) do
            if g.fullType then exactMap[g.fullType] = true end
        end
        merchantExactGuaranteed[m] = exactMap
        local hasItem = false
        local bp = a.buyPolicy or {}
        for _, field in ipairs({ "prefers", "accepts", "refuses" }) do
            for _, sel in ipairs(bp[field] or {}) do
                if string.sub(tostring(sel), 1, 5) == "item:" then hasItem = true; break end
            end
        end
        merchantHasItemSelector[m] = hasItem
    end

    local totalObtainable = #STATE.obtainable
    local unsellableQuarantined = 0
    local currencySkipped = 0
    local totalTradable = 0
    local merchantSellCovered = 0
    local specialistSellCovered = 0
    local buyPreferredOrAccepted = 0
    local buyReluctantOnly = 0
    local buyRefusedAll = 0

    local unsellableLeaks = {}
    local uncoveredMerchantSell = {}
    local uncoveredSpecialistSell = {}
    local uncoveredBuy = {}
    local reluctantOnlyBuy = {}
    local perArchStats = {}
    for i = 1, #allArchetypes do
        perArchStats[allArchetypes[i].id] = {
            id = allArchetypes[i].id,
            label = allArchetypes[i].label,
            excluded = allArchetypes[i].excludeFromMerchantPool == true,
            sellableCount = 0,
            buyPreferredCount = 0,
            buyAcceptedCount = 0,
        }
    end

    for i = 1, totalObtainable do
        local row = STATE.obtainable[i]
        local ft = row.fullType
        if isCurrency(ft) then
            currencySkipped = currencySkipped + 1
        else
            local tagSet = Curation.CollectTagSet(row)
            local isQuarantined = (tagSet["Trade.Unsellable"] == true or tagSet["Hazard.Broken"] == true)
            if isQuarantined then
                unsellableQuarantined = unsellableQuarantined + 1
                for m = 1, #merchants do
                    local ok = checkArchetypeCanSell(merchants[m], row)
                    if ok then
                        unsellableLeaks[#unsellableLeaks + 1] = {
                            fullType = ft, archetype = merchants[m].id, category = row.category, subcategory = row.subcategory,
                        }
                    end
                end
            else
                totalTradable = totalTradable + 1
                local anyMerchant = false
                local anySpecialist = false
                for m = 1, #merchants do
                    local a = merchants[m]
                    local ok
                    local sig = row._appetiteSig
                    if sig and a.maxBasePrice == nil and not merchantExactGuaranteed[m][ft] then
                        local sc = merchantSellCache[m]
                        ok = sc[sig]
                        if ok == nil then
                            ok = checkArchetypeCanSell(a, row) and true or false
                            sc[sig] = ok
                        end
                    else
                        ok = checkArchetypeCanSell(a, row)
                    end
                    if ok then
                        anyMerchant = true
                        perArchStats[a.id].sellableCount = perArchStats[a.id].sellableCount + 1
                        if a.id ~= "general" and a.id ~= "scavenger" then
                            anySpecialist = true
                        end
                    end
                end
                if anyMerchant then
                    merchantSellCovered = merchantSellCovered + 1
                else
                    uncoveredMerchantSell[#uncoveredMerchantSell + 1] = {
                        fullType = ft, category = row.category, subcategory = row.subcategory,
                        primary = row.primary, price = row.price,
                    }
                end
                if anySpecialist then
                    specialistSellCovered = specialistSellCovered + 1
                else
                    uncoveredSpecialistSell[#uncoveredSpecialistSell + 1] = {
                        fullType = ft, category = row.category, subcategory = row.subcategory,
                        primary = row.primary, price = row.price,
                    }
                end

                -- Buyable check (Player -> Trader in Realistic mode, no quirks, empty store)
                -- Memoized per unique taxonomy signature when buyPolicy has no item: selector (lossless).
                local bestTier = "REFUSED"
                local sig = row._appetiteSig
                for m = 1, #merchants do
                    local a = merchants[m]
                    local cache = merchantAppCache[m]
                    local v
                    if sig and not merchantHasItemSelector[m] then
                        v = cache[sig]
                        if v == nil then
                            v = Appetite.Evaluate(merchantRecords[m], emptyStore, ft, nil, {}, { strictness = "realistic", metaRow = row })
                            cache[sig] = v
                        end
                    else
                        v = Appetite.Evaluate(merchantRecords[m], emptyStore, ft, nil, {}, { strictness = "realistic", metaRow = row })
                    end
                    if v and v.accepted then
                        if v.tier == "PREFERRED" or v.tier == "WANTED" then
                            perArchStats[a.id].buyPreferredCount = perArchStats[a.id].buyPreferredCount + 1
                            bestTier = "PREFERRED"
                        elseif v.tier == "ACCEPTED" then
                            perArchStats[a.id].buyAcceptedCount = perArchStats[a.id].buyAcceptedCount + 1
                            if bestTier ~= "PREFERRED" then bestTier = "ACCEPTED" end
                        elseif v.tier == "RELUCTANT" then
                            if bestTier == "REFUSED" then bestTier = "RELUCTANT" end
                        end
                    end
                end
                if bestTier == "PREFERRED" or bestTier == "ACCEPTED" then
                    buyPreferredOrAccepted = buyPreferredOrAccepted + 1
                elseif bestTier == "RELUCTANT" then
                    buyReluctantOnly = buyReluctantOnly + 1
                    reluctantOnlyBuy[#reluctantOnlyBuy + 1] = {
                        fullType = ft, category = row.category, subcategory = row.subcategory, primary = row.primary,
                    }
                else
                    buyRefusedAll = buyRefusedAll + 1
                    uncoveredBuy[#uncoveredBuy + 1] = {
                        fullType = ft, category = row.category, subcategory = row.subcategory, primary = row.primary,
                    }
                end
            end
        end
    end

    -- Monte Carlo StockGenerator roll checks
    local rollIssues = {}
    local rollSummary = {}
    if rollsPerArchetype > 0 then
        for i = 1, #merchants do
            local a = merchants[i]
            local minItems, maxItems, leakCount = 9999, 0, 0
            for r = 1, rollsPerArchetype do
                local cands, meta = Generator.GenerateCandidates({
                    seed = "mc:" .. a.id .. ":" .. tostring(r),
                    specialty = a.id,
                    worldRole = (r % 2 == 0) and "resident" or "roaming",
                    wealth = (r == rollsPerArchetype) and 0.85 or 0.50,
                    maxWeight = (r % 2 == 0) and 500 or 90,
                    itemCount = (r % 2 == 0) and 28 or 16,
                }, priceCheckFn)
                local cnt = #cands
                if cnt < minItems then minItems = cnt end
                if cnt > maxItems then maxItems = cnt end
                if cnt == 0 then
                    rollIssues[#rollIssues + 1] = { archetype = a.id, seed = r, issue = "empty_roll" }
                end
                for cIdx = 1, cnt do
                    local row = STATE.byFullType[cands[cIdx].fullType]
                    if row then
                        local ts = Curation.CollectTagSet(row)
                        if ts["Trade.Unsellable"] == true or ts["Hazard.Broken"] == true then
                            leakCount = leakCount + 1
                            rollIssues[#rollIssues + 1] = {
                                archetype = a.id, seed = r, issue = "unsellable_roll_leak", fullType = row.fullType,
                            }
                        end
                    end
                end
            end
            rollSummary[#rollSummary + 1] = {
                id = a.id, minItems = minItems, maxItems = maxItems, leakCount = leakCount,
            }
        end
    end

    local archList = {}
    for _, v in pairs(perArchStats) do archList[#archList + 1] = v end
    table.sort(archList, function(a, b) return a.id < b.id end)

    return {
        totals = {
            obtainable = totalObtainable,
            currencySkipped = currencySkipped,
            unsellableQuarantined = unsellableQuarantined,
            tradable = totalTradable,
            archetypesTotal = #allArchetypes,
            merchantsCount = #merchants,
            specialistsCount = #specialists,
            merchantSellCovered = merchantSellCovered,
            specialistSellCovered = specialistSellCovered,
            buyPreferredOrAccepted = buyPreferredOrAccepted,
            buyReluctantOnly = buyReluctantOnly,
            buyRefusedAll = buyRefusedAll,
            deadSelectorCount = #deadSelectors,
            unsellableLeakCount = #unsellableLeaks,
            rollIssueCount = #rollIssues,
        },
        deadSelectors = deadSelectors,
        unsellableLeaks = unsellableLeaks,
        uncoveredMerchantSell = uncoveredMerchantSell,
        uncoveredSpecialistSell = uncoveredSpecialistSell,
        uncoveredBuy = uncoveredBuy,
        reluctantOnlyBuy = reluctantOnlyBuy,
        perArchetype = archList,
        rollSummary = rollSummary,
        rollIssues = rollIssues,
    }
end

local function inspectItem(fullType)
    local row = STATE.byFullType[fullType]
    if not row then return { found = false, fullType = fullType } end
    local Archetypes = DTCommon.TraderArchetypes
    local Appetite = DTCommon.TraderAppetite
    local emptyStore = { count = function() return 0 end }
    local sellers, buyers = {}, {}
    local list = Archetypes.List()
    for i = 1, #list do
        local a = list[i]
        local ok, reason, pool = checkArchetypeCanSell(a, row)
        sellers[#sellers + 1] = {
            id = a.id, label = a.label, excluded = a.excludeFromMerchantPool == true,
            canSell = ok, pool = pool, reason = reason,
        }
        local rec = { id = "inspect:" .. a.id, sp = a.id, ca = { quirk = "none" } }
        local v = Appetite.Evaluate(rec, emptyStore, fullType, nil, {}, { strictness = "realistic", metaRow = row })
        buyers[#buyers + 1] = {
            id = a.id, label = a.label, accepted = v.accepted == true,
            tier = v.tier, reason = v.reason, buybackMult = v.buybackMult,
        }
    end
    return {
        found = true,
        item = row,
        sellers = sellers,
        buyers = buyers,
    }
end

local function inspectArchetype(archId, seed)
    local Archetypes = DTCommon.TraderArchetypes
    local Generator = DTCommon.StockGenerator
    local arch = Archetypes.Get(archId)
    if not arch then return { found = false, id = archId } end
    local byCat = {}
    local total = 0
    for i = 1, #STATE.obtainable do
        local row = STATE.obtainable[i]
        if not isCurrency(row.fullType) then
            local ok = checkArchetypeCanSell(arch, row)
            if ok then
                total = total + 1
                local key = row.category .. "." .. (row.subcategory or "")
                byCat[key] = (byCat[key] or 0) + 1
            end
        end
    end
    local roll = Generator.GenerateCandidates({
        seed = seed or ("inspect:" .. arch.id),
        specialty = arch.id,
        worldRole = "resident",
        wealth = 0.75,
        maxWeight = 450,
        itemCount = 24,
    }, priceCheckFn)
    return {
        found = true,
        archetype = arch,
        sellableTotal = total,
        sellableBySubcategory = byCat,
        sampleRoll = roll,
    }
end

local function inspectSave()
    local save = STATE.save
    if not save or not save.available then
        return { available = false, reason = save and save.reason or "no_save_loaded" }
    end
    local Archetypes = DTCommon.TraderArchetypes
    local Curation = DTCommon.StockCuration
    local rows = {}
    local unknownArchetypes = 0
    local unknownItems = 0
    local unsellableStock = 0
    for tid, tr in pairs(save.traders or {}) do
        local arch = Archetypes.Get(tr.archetypeID)
        if not arch then unknownArchetypes = unknownArchetypes + 1 end
        local inv = tr.inventory or {}
        local badItems = {}
        for i = 1, #inv do
            local rec = inv[i]
            local ft = rec.fullType
            local catRow = STATE.byFullType[ft]
            if not catRow then
                unknownItems = unknownItems + 1
                badItems[#badItems + 1] = { fullType = ft, issue = "not_in_catalog" }
            else
                local ts = Curation.CollectTagSet(catRow)
                if ts["Trade.Unsellable"] == true or ts["Hazard.Broken"] == true then
                    unsellableStock = unsellableStock + 1
                    badItems[#badItems + 1] = { fullType = ft, issue = "trade_unsellable_in_stock" }
                end
            end
        end
        rows[#rows + 1] = {
            id = tid, name = tr.name, archetypeID = tr.archetypeID,
            archetypeKnown = arch ~= nil,
            worldRole = tr.worldRole, lifecycleState = tr.lifecycleState,
            budget = tr.budget, targetBudget = tr.targetBudget,
            stockSlots = #inv, badItems = badItems,
        }
    end
    table.sort(rows, function(a, b) return a.id < b.id end)
    return {
        available = true,
        meta = save.meta,
        unknownArchetypes = unknownArchetypes,
        unknownItems = unknownItems,
        unsellableStock = unsellableStock,
        traders = rows,
    }
end

local function runGradeAudit()
    local Grade = DTCommon.CommerceGrade
    local Curation = DTCommon.StockCuration
    Grade.RebuildAnchorsFromCatalog(STATE.obtainable, 1, 1.0)
    local byCat = {}
    local totals = { [1] = 0, [2] = 0, [3] = 0, [4] = 0 }
    local samples = { [1] = {}, [2] = {}, [3] = {}, [4] = {} }
    for i = 1, #STATE.obtainable do
        local row = STATE.obtainable[i]
        local ts = Curation.CollectTagSet(row)
        if not isCurrency(row.fullType) and ts["Trade.Unsellable"] ~= true and ts["Hazard.Broken"] ~= true then
            local g = Grade.Evaluate(row, { tagSet = ts, priceScale = 1.0 })
            totals[g] = totals[g] + 1
            local cat = row.category or "Unknown"
            local bucket = byCat[cat]
            if not bucket then
                bucket = { category = cat, g1 = 0, g2 = 0, g3 = 0, g4 = 0, total = 0 }
                byCat[cat] = bucket
            end
            bucket["g" .. tostring(g)] = bucket["g" .. tostring(g)] + 1
            bucket.total = bucket.total + 1
            if #samples[g] < 6 then
                samples[g][#samples[g] + 1] = row.fullType .. "($" .. tostring(math.floor(row.price + 0.5)) .. ")"
            end
        end
    end
    local catRows = {}
    for _, v in pairs(byCat) do catRows[#catRows + 1] = v end
    table.sort(catRows, function(a, b) return a.category < b.category end)
    return {
        totals = { g1 = totals[1], g2 = totals[2], g3 = totals[3], g4 = totals[4] },
        byCategory = catRows,
        samples = { g1 = samples[1], g2 = samples[2], g3 = samples[3], g4 = samples[4] },
    }
end

local function simulateLifecycle(archId, days)
    local Archetypes = DTCommon.TraderArchetypes
    local Wealth = DTCommon.CaravanWealth
    local Pool = DTCommon.CaravanPool
    local Capacity = DTCommon.TraderCapacity
    local Generator = DTCommon.StockGenerator
    local Grade = DTCommon.CommerceGrade
    local Curation = DTCommon.StockCuration

    local arch = Archetypes.Get(archId or "medic")
    if not arch then return { found = false, id = archId } end
    Grade.RebuildAnchorsFromCatalog(STATE.obtainable, 1, 1.0)
    days = math.max(4, math.min(180, math.floor(tonumber(days) or 30)))

    local record = {
        id = "sim:" .. arch.id,
        n = "Sim " .. arch.label,
        sp = arch.id,
        b = 600,
        tb = 800,
        ca = { worldRole = "roaming", specialtyID = arch.id },
    }
    local wState = Wealth.Ensure(record)
    wState.stockWP = 600

    -- Pick a real pack, cooler, and preferred Grade 3+ item from the live catalog
    local packFt, coolerFt, prefG3Ft, commonFt = nil, nil, nil, nil
    local bp = arch.buyPolicy or {}
    for i = 1, #STATE.obtainable do
        local r = STATE.obtainable[i]
        local ts = Curation.CollectTagSet(r)
        if not isCurrency(r.fullType) and ts["Trade.Unsellable"] ~= true and ts["Hazard.Broken"] ~= true then
            if not packFt and r.category == "Container" and r.subcategory == "Bag"
                and (ts["Trade.Specialty"] == true or ts["ContainerBagBackpack"] == true or ts["ContainerBagDuffel"] == true)
            then
                packFt = r.fullType
            end
            if not coolerFt and r.category == "Container" and r.subcategory == "Cooler" then
                coolerFt = r.fullType
            end
            local isPref = false
            for p = 1, #(bp.prefers or {}) do
                if Curation.MatchesSelector(bp.prefers[p], r, ts) then isPref = true; break end
            end
            if isPref then
                local g = Grade.Evaluate(r, { tagSet = ts, priceScale = 1.0 })
                if not prefG3Ft and g >= 3 then prefG3Ft = r.fullType end
                if not commonFt and g <= 2 then commonFt = r.fullType end
            end
        end
    end

    local profiles = { "commercial", "farm", "industrial", "military" }
    local timeline = {}
    local restockStep = 0
    for day = 1, days do
        -- Simulate periodic player trading & grounded wealth scaling
        if day == 3 and packFt then
            Wealth.RecordTrade(record, { { fullType = packFt } }, {}, 120, 90, {})
        elseif day == 7 and coolerFt then
            Wealth.RecordTrade(record, { { fullType = coolerFt } }, {}, 150, 70, {})
        elseif day == 11 and prefG3Ft then
            Wealth.RecordTrade(record, { { fullType = prefG3Ft } }, {}, 260, 220, { wantedTags = { "item:" .. prefG3Ft } })
        elseif day % 2 == 0 and commonFt then
            local wanted = (day % 6 == 0) and { "item:" .. commonFt } or nil
            Wealth.RecordTrade(record, { { fullType = commonFt } }, {}, 220, 140, { wantedTags = wanted })
        end
        if day % 4 == 0 then
            local prof = profiles[((math.floor(day / 4) - 1) % #profiles) + 1]
            Wealth.RecordRouteVisit(record, "sim_set_" .. tostring(day), { profileID = prof })
        end
        if day == 1 or day % 2 == 0 or day == days then
            restockStep = restockStep + 1
            local wSnap = Wealth.Evaluate(record)
            local pSnap = Pool.Resolve(record)
            local wCur = Wealth.Get(record)
            local maxW = Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" })
            local slotLim = Capacity.ResolveSlotLimit(record, arch, { worldRole = "roaming" })
            local cands = Generator.GenerateCandidates({
                seed = "sim:" .. arch.id .. ":d" .. tostring(day),
                specialty = arch.id,
                caravanPool = pSnap,
                prosperityBand = wSnap.band,
                worldRole = "roaming",
                wealth = wSnap.prosperity,
                coldStorage = wCur and wCur.coldStorage == true,
                maxWeight = maxW,
                itemCount = slotLim,
            }, priceCheckFn)
            local maxG, sumG = 0, 0
            for c = 1, #cands do
                local cr = STATE.byFullType[cands[c].fullType]
                local g = cr and Grade.Evaluate(cr, { priceScale = 1.0 }) or 1
                if g > maxG then maxG = g end
                sumG = sumG + g
            end
            if day == 1 or day == 6 or day == 12 or day == 20 or day == days then
                timeline[#timeline + 1] = {
                    day = day,
                    wealthBand = wSnap.bandLabel,
                    wealthPoints = wSnap.totalWP,
                    crewCount = pSnap.livingCount,
                    crewSummary = pSnap.crewSummary,
                    routesDone = wCur and wCur.routesDone or 0,
                    wornBags = wCur and #(wCur.wornBags or {}) or 0,
                    coldStorage = wCur and wCur.coldStorage == true or false,
                    maxWeight = maxW,
                    slotLimit = slotLim,
                    rolledCount = #cands,
                    maxItemGrade = maxG,
                    avgItemGrade = (#cands > 0) and (math.floor((sumG / #cands) * 100) / 100) or 0,
                }
            end
            Wealth.OnRestockCycle(record)
        end
    end
    local finalSnap = Wealth.Evaluate(record)
    local finalW = Wealth.Get(record)
    return {
        found = true,
        archetypeID = arch.id,
        label = arch.label,
        days = days,
        wealthBand = finalSnap.bandLabel,
        wealthPoints = finalSnap.totalWP,
        coldStorage = finalW and finalW.coldStorage == true or false,
        timeline = timeline,
    }
end

local function matchesCategoryChip(r, chip)
    if not chip or chip == "" or chip == "All" then return true end
    local cat = tostring(r.category or "")
    local sub = tostring(r.subcategory or "")
    if chip == "Food" then return cat == "Food" or cat == "Liquid" end
    if chip == "Meds" then return cat == "Medical" end
    if chip == "Weapons" then return cat == "Weapon" end
    if chip == "Bags" then return cat == "Container" and sub == "Bag" end
    if chip == "Coolers" then
        return (cat == "Container" and sub == "Cooler")
            or (cat == "Electronics" and string.find(string.lower(r.fullType or ""), "fridge", 1, true) ~= nil)
    end
    if chip == "Luxury" then
        for _, t in ipairs(r.tags or {}) do
            if t == "Trade.Luxury" or t == "Trade.Specialty" then return true end
        end
        return (tonumber(r.price) or 0) >= 150
    end
    if chip == "Junk" then
        for _, t in ipairs(r.tags or {}) do
            if t == "Trade.Novelty" or t == "Trade.Unsellable" or t == "LiquidHairDye" then return true end
        end
        return false
    end
    return string.lower(cat) == string.lower(chip)
end

local function searchCatalog(query, limit, categoryChip)
    local q = string.lower(tostring(query or "")):gsub("^%s+", ""):gsub("%s+$", "")
    local cap = math.max(1, math.min(100, math.floor(tonumber(limit) or 40)))
    local out = {}
    for i = 1, #STATE.obtainable do
        local r = STATE.obtainable[i]
        if matchesCategoryChip(r, categoryChip) then
            local hit = (q == "")
                or string.find(string.lower(r.fullType), q, 1, true) ~= nil
                or string.find(string.lower(r.displayName), q, 1, true) ~= nil
                or string.find(string.lower(r.category), q, 1, true) ~= nil
                or string.find(string.lower(r.subcategory), q, 1, true) ~= nil
            if hit then
                out[#out + 1] = {
                    fullType = r.fullType,
                    displayName = r.displayName,
                    category = r.category,
                    subcategory = r.subcategory,
                    price = r.price,
                    rarity = r.rarity,
                }
                if #out >= cap then break end
            end
        end
    end
    return out
end

-- Main stdio JSON-lines loop
loadAllBuiltins()

while true do
    local line = io.read("*l")
    if not line then break end
    local okReq, req = pcall(json.decode, line)
    if not okReq or type(req) ~= "table" then
        io.write(json.encode({ ok = false, error = "invalid_json" }) .. "\n")
        io.flush()
    elseif req.cmd == "QUIT" then
        io.write(json.encode({ ok = true }) .. "\n")
        io.flush()
        break
    elseif req.cmd == "INIT" then
        local okInit, err = pcall(function()
            installMarketSenseAdapter(req.items or {})
            STATE.save = req.save
            DTCommon.CommerceGrade.RebuildAnchorsFromCatalog(STATE.obtainable, 1, 1.0)
            LiveTrade.Init(function(ft) return STATE.byFullType[ft] end, req.save)
            LiveConvo.SetTradeHooks(LiveTrade.ExecuteTrade, LiveTrade.GetTradeState, LiveTrade.GiveGift, LiveTrade.ListTraders)
        end)
        if okInit then
            io.write(json.encode({
                ok = true,
                loaded = {
                    items = #STATE.items,
                    obtainable = #STATE.obtainable,
                    archetypes = #DTCommon.TraderArchetypes.List(),
                    traders = #LiveTrade.ListTraders(),
                    coreRuntime = coreRT,
                    dtRuntime = dtRT,
                },
            }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "LIST_TRADERS" then
        local okRes, res = pcall(LiveTrade.ListTraders)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "SPAWN_TRADER" then
        local okRes, res, err = pcall(LiveTrade.SpawnTrader, req.options)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "GET_TRADE_STATE" then
        local okRes, res, err = pcall(LiveTrade.GetTradeState, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "EXECUTE_TRADE" then
        local okRes, res, err = pcall(LiveTrade.ExecuteTrade, req.traderID, req.buyItems, req.sellItems, req.acceptShortfallAsGift)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "GIVE_PLAYER_MONEY" then
        local okRes, res = pcall(LiveTrade.GivePlayerMoney, req.amount)
        io.write(json.encode(okRes and { ok = true, result = { playerMoney = res } } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "SET_PLAYER_MONEY" then
        local okRes, res = pcall(LiveTrade.SetPlayerMoney, req.amount)
        io.write(json.encode(okRes and { ok = true, result = { playerMoney = res } } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "GIVE_PLAYER_ITEM" then
        local okRes, res, err = pcall(LiveTrade.GivePlayerItem, req.fullType, req.quantity, req.options)
        io.write(json.encode((okRes and res) and { ok = true, result = { added = err } } or { ok = false, error = tostring(err or res) }) .. "\n")
        io.flush()
    elseif req.cmd == "CLEAR_PLAYER_BAG" then
        local okRes, res = pcall(LiveTrade.ClearPlayerBag, req.keepMoney)
        io.write(json.encode(okRes and { ok = true, result = { ok = res } } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "RESTOCK_TRADER" then
        local okRes, res, err = pcall(LiveTrade.RestockTrader, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "ROUTE_VISIT" then
        local okRes, res, err = pcall(LiveTrade.SimulateRouteVisit, req.traderID, req.profileID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "SEARCH_CATALOG" then
        local okRes, res = pcall(searchCatalog, req.query, req.limit, req.category)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "LIST_SETTLEMENTS" then
        local okRes, res = pcall(LiveTrade.ListSettlements)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "SETTLEMENT_EVENT" then
        local okRes, res, err = pcall(LiveTrade.SimulateSettlementEvent, req.settlementID, req.kind, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "GIVE_GIFT" then
        local okRes, res, err = pcall(LiveTrade.GiveGift, req.traderID, req.fullType)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "SET_STANDING" then
        local okRes, res, err = pcall(LiveTrade.SetStandingPreset, req.traderID, req.preset)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "SET_FEELING" then
        local okRes, res, err = pcall(LiveTrade.SetFeelingPreset, req.traderID, req.feeling)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "FEELING_AUDIT" then
        local okRes, res, err = pcall(LiveTrade.AuditFeelingCoverage)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "RUN_BENCHMARK" then
        local okRes, res, err = pcall(LiveTrade.RunBenchmark, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_OPEN" then
        local okRes, res, err = pcall(LiveConvo.Open, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_CHOICE" then
        local okRes, res, err = pcall(LiveConvo.Choose, req.traderID, req.choiceID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_SAY" then
        local okRes, res, err = pcall(LiveConvo.Say, req.traderID, req.text)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_AUTOCOMPLETE" then
        local okRes, res, err = pcall(LiveConvo.Autocomplete, req.traderID, req.text, req.limit)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_SET_CHANNEL" then
        local okRes, res, err = pcall(LiveConvo.SetChannel, req.traderID, req.channel)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "CONVO_SET_ROLE" then
        local okRes, res, err = pcall(LiveConvo.SetRole, req.traderID, req.role)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "AD_BROADCAST" then
        local okRes, res, err = pcall(LiveConvo.BroadcastAd, req.traderID, req.force ~= false)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "AD_BARK" then
        local okRes, res, err = pcall(LiveConvo.StreetBark, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "AD_ANSWER" then
        local okRes, res, err = pcall(LiveConvo.AnswerRadioAd, req.traderID)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "AD_LIST" then
        local okRes, res, err = pcall(LiveConvo.ListRadioAds)
        if okRes and res then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(err or res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "AUDIT" then
        local okAud, res = pcall(runFullAudit, req.options)
        if okAud then
            io.write(json.encode({ ok = true, result = res }) .. "\n")
        else
            io.write(json.encode({ ok = false, error = tostring(res) }) .. "\n")
        end
        io.flush()
    elseif req.cmd == "INSPECT_ITEM" then
        local okRes, res = pcall(inspectItem, req.fullType)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "INSPECT_ARCHETYPE" then
        local okRes, res = pcall(inspectArchetype, req.archetypeID, req.seed)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "INSPECT_SAVE" then
        local okRes, res = pcall(inspectSave)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "GRADE_AUDIT" then
        local okRes, res = pcall(runGradeAudit)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    elseif req.cmd == "SIMULATE_LIFECYCLE" then
        local okRes, res = pcall(simulateLifecycle, req.archetypeID, req.days)
        io.write(json.encode(okRes and { ok = true, result = res } or { ok = false, error = tostring(res) }) .. "\n")
        io.flush()
    else
        io.write(json.encode({ ok = false, error = "unknown_cmd:" .. tostring(req.cmd) }) .. "\n")
        io.flush()
    end
end
