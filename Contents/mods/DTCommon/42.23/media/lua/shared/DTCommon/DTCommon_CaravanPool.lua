-- DynamicTrading multi-archetype caravan & resident post pool aggregator.
-- Wraps PsychopatzCore.SurvivorWorld.RosterPool with commerce-specific merging
-- (leader presence bias, Rank I/II/III shelf ceilings, composite buyPolicy,
-- guaranteedStock & fluidReserves union, and formatted crew summary).
-- 100% RAM-derived (0 bytes persisted), Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.CaravanPool = DTCommon.CaravanPool or {}

local CaravanPool = DTCommon.CaravanPool
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RosterPool = require "PsychopatzCore/World/SurvivorWorld/PsychopatzRosterPool"
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"

CaravanPool.VERSION = 1
CaravanPool.MAX_CACHE = 256
CaravanPool.LEADER_BIAS = 0.50
CaravanPool.MAX_GUARANTEED = 8

local _cache = {}
local _cacheCount = 0

local function compareOrdered(a, b)
    if a.powerWeight ~= b.powerWeight then return a.powerWeight > b.powerWeight end
    return tostring(a.id) < tostring(b.id)
end

local function romanRank(rank)
    if rank >= 3 then return "III" end
    if rank == 2 then return "II" end
    return "I"
end

local function appendUnique(dst, seen, src)
    if type(src) ~= "table" then return end
    for i = 1, #src do
        local v = tostring(src[i] or "")
        if v ~= "" and not seen[v] then
            seen[v] = true
            dst[#dst + 1] = v
        end
    end
end

local function coreArchetypes()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
        if ok and type(loaded) == "table" then actors = loaded end
    end
    return actors and actors.Archetypes or nil
end

local function dtArchetypes()
    return rawget(DTCommon, "TraderArchetypes")
        or require "DTCommon/Registries/TraderArchetypeRegistry"
end

local function resolveMemberIDs(record, options)
    options = type(options) == "table" and options or {}
    if type(options.memberActorIDs) == "table" and #options.memberActorIDs > 0 then
        return options.memberActorIDs
    end
    if type(record) ~= "table" then return {} end

    local isResident = (record.ca and record.ca.worldRole == "resident")
        or options.worldRole == "resident"
    if isResident then
        local sid = options.settlementID
            or (record.ca and (record.ca.homeSettlementID or record.ca.currentSettlementID))
        if sid and PNC and PNC.Communities and type(PNC.Communities.Get) == "function" then
            local ok, comm = pcall(PNC.Communities.Get, sid)
            if ok and type(comm) == "table" then
                local ids = type(comm.memberIds) == "table" and #comm.memberIds > 0 and comm.memberIds
                    or (type(comm.memberActorIDs) == "table" and #comm.memberActorIDs > 0 and comm.memberActorIDs)
                if ids then return ids end
            end
        end
    end

    if type(record.m) == "table" and #record.m > 0 then
        return record.m
    end
    local primary = (record.ca and record.ca.actorID) or record.l or record.p
    if primary and tostring(primary) ~= "" then
        return { tostring(primary) }
    end
    return {}
end

local function resolveLeaderArchetypeID(record, options)
    if type(options) == "table" and type(options.leaderArchetypeID) == "string" and options.leaderArchetypeID ~= "" then
        return string.lower(options.leaderArchetypeID)
    end
    if type(record) == "table" then
        local sp = record.sp or (record.ca and record.ca.specialtyID)
        if type(sp) == "string" and sp ~= "" then return string.lower(sp) end
    end
    return "general"
end

function CaravanPool.RankBuybackBonus(rank)
    local r = math.floor(tonumber(rank) or 1)
    if r >= 3 then return 0.10 end
    if r == 2 then return 0.05 end
    return 0.0
end

function CaravanPool.RankHoldMultiplier(rank)
    local r = math.floor(tonumber(rank) or 1)
    if r >= 3 then return 1.75 end
    if r == 2 then return 1.35 end
    return 1.0
end

function CaravanPool.Resolve(record, options)
    options = type(options) == "table" and options or {}
    local dtReg = dtArchetypes()
    local coreReg = coreArchetypes()
    local leaderArchID = resolveLeaderArchetypeID(record, options)
    local memberIDs = resolveMemberIDs(record, options)

    local resolveOpts = {
        leaderArchetypeID = leaderArchID,
        leaderActorID = type(record) == "table" and ((record.ca and record.ca.actorID) or record.l or record.p) or nil,
        fallbackArchetypeID = leaderArchID,
        memberArchetypes = options.memberArchetypes,
    }
    if #memberIDs == 0 and type(options.memberArchetypes) ~= "table" then
        resolveOpts.memberArchetypes = { leaderArchID }
    end
    local corePool = RosterPool.Resolve(memberIDs, resolveOpts)

    local coreRev = coreReg and tonumber(coreReg.revision) or 0
    local cacheKey = tostring(corePool.signature) .. "#" .. tostring(leaderArchID) .. "#" .. tostring(coreRev)
    if _cache[cacheKey] ~= nil then return _cache[cacheKey] end

    local byArchetype, ordered = {}, {}
    local totalPower, maxRank = 0, 1
    local srcList = corePool.orderedArchetypes or {}
    if #srcList == 0 then
        srcList = { { id = leaderArchID, count = 1, rank = 1, powerWeight = 1.0, yieldMult = 1.0, maxGrade = 2, wealthyMaxGrade = 3 } }
    elseif #srcList == 1 and srcList[1].id == "general" and leaderArchID ~= "general" then
        srcList = { {
            id = leaderArchID, count = srcList[1].count or 1, rank = srcList[1].rank or 1,
            powerWeight = srcList[1].powerWeight or 1.0, yieldMult = srcList[1].yieldMult or 1.0,
            maxGrade = srcList[1].maxGrade or 2, wealthyMaxGrade = srcList[1].wealthyMaxGrade or 3,
        } }
    end

    for i = 1, #srcList do
        local item = srcList[i]
        local effID = item.id
        local def = dtReg and type(dtReg.Get) == "function" and dtReg.Get(effID) or nil
        if not def and (#srcList == 1 or effID == leaderArchID) and leaderArchID ~= "" then
            effID = leaderArchID
            def = dtReg and type(dtReg.Get) == "function" and dtReg.Get(effID) or nil
        end
        if not def and effID ~= leaderArchID then
            def = dtReg and type(dtReg.Get) == "function" and dtReg.Get("general") or nil
        end
        local pw = tonumber(item.powerWeight) or 1.0
        if effID == leaderArchID then pw = pw + CaravanPool.LEADER_BIAS end
        local entry = {
            id = effID,
            label = (def and def.label) or effID,
            count = item.count or 1,
            rank = item.rank or 1,
            powerWeight = pw,
            share = 0,
            maxGrade = item.maxGrade or 2,
            wealthyMaxGrade = item.wealthyMaxGrade or 3,
            def = def,
            isLeader = (effID == leaderArchID),
        }
        if entry.rank > maxRank then maxRank = entry.rank end
        byArchetype[entry.id] = entry
        ordered[#ordered + 1] = entry
        totalPower = totalPower + pw
    end

    PC_Util.sort(ordered, compareOrdered)
    for i = 1, #ordered do
        ordered[i].share = totalPower > 0 and (ordered[i].powerWeight / totalPower) or (1 / math.max(1, #ordered))
    end

    -- Merge commerce policies across living crew archetypes (positive interest beats indifference).
    local categories, catSeen = {}, {}
    local subcategories, subSeen = {}, {}
    local tags, tagSeen = {}, {}
    local secCats, secCatSeen = {}, {}
    local secSubs, secSubSeen = {}, {}
    local secTags, secTagSeen = {}, {}
    local allowTags, allowSeen = {}, {}
    local prefers, prefSeen = {}, {}
    local accepts, accSeen = {}, {}
    local rawRefuses, refSeen = {}, {}
    local guaranteed, gSeen = {}, {}
    local fluidReserves = {}
    local allowFresh, allowNovelty, includeSurvival = false, false, false
    local salvageBroken, acceptOffTrade = false, false
    local spreadSum, spreadW = 0, 0
    local bestBuyback, bestHoldMult, capMultSum = 0.64, 1.0, 0
    local summaryParts = {}

    for i = 1, #ordered do
        local e = ordered[i]
        local d = e.def
        summaryParts[#summaryParts + 1] = tostring(e.label) .. " " .. romanRank(e.rank)
        if type(d) == "table" then
            local sp = d.stockPolicy or {}
            appendUnique(categories, catSeen, sp.categories)
            appendUnique(subcategories, subSeen, sp.subcategories)
            appendUnique(tags, tagSeen, sp.tags)
            appendUnique(secCats, secCatSeen, sp.secondaryCategories)
            appendUnique(secSubs, secSubSeen, sp.secondarySubcategories)
            appendUnique(secTags, secTagSeen, sp.secondaryTags)
            appendUnique(allowTags, allowSeen, sp.allowTags)
            if sp.allowFreshPerishables == true then allowFresh = true end
            if sp.allowNoveltyJunk == true then allowNovelty = true end
            if sp.includeSurvivalStaples ~= false then includeSurvival = true end

            local bp = d.buyPolicy or {}
            appendUnique(prefers, prefSeen, bp.prefers)
            appendUnique(accepts, accSeen, bp.accepts)
            appendUnique(rawRefuses, refSeen, bp.refuses)
            if bp.salvageBroken == true then salvageBroken = true end
            if bp.acceptOffTrade == true then acceptOffTrade = true end
            spreadSum = spreadSum + (tonumber(bp.buySpread) or 1.04) * e.powerWeight
            spreadW = spreadW + e.powerWeight
            local rankBuy = (tonumber(bp.affinityBuyback) or 0.68) + CaravanPool.RankBuybackBonus(e.rank)
            if rankBuy > bestBuyback then bestBuyback = rankBuy end
            local rankHold = (tonumber(bp.maxHoldMultiplier) or 1.0) * CaravanPool.RankHoldMultiplier(e.rank)
            if rankHold > bestHoldMult then bestHoldMult = rankHold end

            capMultSum = capMultSum + (tonumber(d.capacityMultiplier) or 1.0) * e.share
            if type(d.fluidReserves) == "table" then
                for fk, fv in pairs(d.fluidReserves) do
                    local num = tonumber(fv) or 0
                    if num > (fluidReserves[fk] or 0) then fluidReserves[fk] = num end
                end
            end
            for g = 1, #(d.guaranteedStock or {}) do
                if #guaranteed >= CaravanPool.MAX_GUARANTEED then break end
                local ge = d.guaranteedStock[g]
                local gKey = tostring(ge.fullType or ge.tag or ge.subcategory or ge.category or "")
                if gKey ~= "" and not gSeen[gKey] then
                    gSeen[gKey] = true
                    guaranteed[#guaranteed + 1] = ge
                end
            end
        end
    end

    -- Positive interest beats indifference: drop any refusal matched by a member's prefers/accepts.
    local refuses = {}
    for i = 1, #rawRefuses do
        local tok = rawRefuses[i]
        if not prefSeen[tok] and not accSeen[tok] then
            refuses[#refuses + 1] = tok
        end
    end

    local result = {
        signature = corePool.signature,
        livingCount = math.max(1, corePool.livingCount or #ordered),
        leaderArchetypeID = leaderArchID,
        maxRank = maxRank,
        totalPower = totalPower,
        byArchetype = byArchetype,
        ordered = ordered,
        crewSummary = table.concat(summaryParts, ", "),
        capacityMultiplier = capMultSum > 0 and capMultSum or 1.0,
        guaranteedStock = guaranteed,
        fluidReserves = fluidReserves,
        stockPolicy = {
            categories = categories,
            subcategories = subcategories,
            tags = tags,
            secondaryCategories = secCats,
            secondarySubcategories = secSubs,
            secondaryTags = secTags,
            allowTags = allowTags,
            includeSurvivalStaples = includeSurvival,
            allowFreshPerishables = allowFresh,
            allowNoveltyJunk = allowNovelty,
        },
        buyPolicy = {
            prefers = prefers,
            accepts = accepts,
            refuses = refuses,
            salvageBroken = salvageBroken,
            acceptOffTrade = acceptOffTrade,
            buySpread = spreadW > 0 and (spreadSum / spreadW) or 1.04,
            affinityBuyback = math.min(0.85, bestBuyback),
            maxHoldMultiplier = bestHoldMult,
        },
    }

    if _cacheCount >= CaravanPool.MAX_CACHE then _cache, _cacheCount = {}, 0 end
    _cache[cacheKey] = result
    _cacheCount = _cacheCount + 1
    return result
end

function CaravanPool.FormatCrewSummary(record, options)
    local pool = CaravanPool.Resolve(record, options)
    return pool and pool.crewSummary or "General Trader I"
end

function CaravanPool.ClearCache()
    _cache, _cacheCount = {}, 0
end

if StoreManager and type(StoreManager.registerUnmountCallback) == "function" then
    StoreManager.registerUnmountCallback("dt.caravan_pool_cache", CaravanPool.ClearCache)
end

return CaravanPool
