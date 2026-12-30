-- Cross-settlement arbitrage intel, Radio OpSec-gated cash & capacity checks,
-- and live CaravanPool crew expertise for DTCommon.TraderConvoStockQA (<= 175 LOC).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}

local Intel = {}
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"

local function pickSurface(key, ctx, fallback)
    local val = SurfaceLexicon and type(SurfaceLexicon.Pick) == "function"
        and SurfaceLexicon.Pick(key, ctx or {}, tostring(ctx and ctx.actorID or "dt") .. ":" .. key)
        or nil
    return (type(val) == "string" and val ~= "") and val or fallback
end

local function isRadioMode(ctx)
    if type(ctx) ~= "table" then return false end
    local m = string.lower(tostring(ctx.conversationMode or ctx.mode or ctx.channel or ctx.channelMedium or ""))
    return m == "radio" or m == "remote"
end

local function resolveCachedSummary(traderID)
    local client = DTCommon and DTCommon.Client or nil
    return (client and type(client.StockSummaries) == "table") and client.StockSummaries[tostring(traderID or "")] or nil
end

function Intel.ScanArbitrageIntel(traderID, rawText, context)
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local dir = rawget(DTCommon, "SettlementDirectory")
    local _, words = Match.ExtractSubject(rawText)
    local slot = Match.ResolveCommerceSlot(words, rawText)
    local catName = (slot and slot.cat) or nil
    local label = (slot and slot.label) or (words[1] or "supplies")
    if not mSvc or type(mSvc.List) ~= "function" then
        return { text = "Hard to say which town is paying best for " .. tostring(label) .. " without fresh road tallies.", branch = "ARBITRAGE_UNAVAILABLE" }
    end
    local bestTown, bestScore, bestCat = nil, -999, catName
    local markets = mSvc.List(32) or {}
    for i = 1, #markets do
        local m = markets[i]
        if type(m) == "table" and type(m.categories) == "table" then
            if catName and type(m.categories[catName]) == "table" then
                local c = m.categories[catName]
                local pressure = (tonumber(c.demand) or 0.5) - (tonumber(c.supply) or 0.5)
                if pressure > bestScore then
                    bestScore = pressure
                    local entry = dir and type(dir.Get) == "function" and dir.Get(m.settlementID) or nil
                    bestTown = (entry and entry.name) or Context.PlaceName(m.settlementID) or tostring(m.settlementID)
                end
            elseif not catName then
                for ck, c in pairs(m.categories) do
                    local pressure = (tonumber(c.demand) or 0.5) - (tonumber(c.supply) or 0.5)
                    if pressure > bestScore then
                        bestScore = pressure
                        bestCat = ck
                        local entry = dir and type(dir.Get) == "function" and dir.Get(m.settlementID) or nil
                        bestTown = (entry and entry.name) or Context.PlaceName(m.settlementID) or tostring(m.settlementID)
                    end
                end
            end
        end
    end
    if bestTown and bestScore > 0.05 then
        local lead = pickSurface("trade.arbitrage_tip", context, "Best payout right now looks like")
        return {
            text = string.format("%s %s - demand for %s is running high there.", lead, tostring(bestTown), string.lower(tostring(bestCat or label))),
            branch = "ARBITRAGE_INTEL_RECEIVED",
        }
    end
    return { text = "Prices on " .. tostring(label) .. " are pretty flat across the settlements right now - nobody's paying a big premium.", branch = "ARBITRAGE_FLAT" }
end

function Intel.EvaluateFinancesAndCapacity(traderID, context)
    local ctx = type(context) == "table" and context or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local know = type(ctx.knowledge) == "table" and ctx.knowledge or {}
    local approval = tonumber(rel.approval) or 0
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    local nameKnown = (ctx.identityNameKnown == true) or (know.nameKnown == true)
    local trusted = (nameKnown and (approval >= 10 or totalTrades >= 1)) or approval >= 20

    if isRadioMode(ctx) and not trusted then
        local line = (Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("dt.trader.finances_opsec"))
            and Dialogue.Select("dt.trader.finances_opsec", {
                topic = "opsec_deflect", voiceRegister = ctx.voiceRegister,
                feelingFamily = ctx.feelingFamily, bondClass = ctx.bondClass,
            }, nil, tostring(traderID) .. ":opsec")
            or pickSurface("trade.opsec_deflect", ctx, "Not broadcasting my cash over an open radio channel - catch me in person first.")
        return { text = line, branch = "TRADER_FINANCES_OPSEC_DENIED" }
    end

    local rec = Context.RecordFor(traderID)
    local summary = resolveCachedSummary(traderID)
    local cash = math.max(0, math.floor(tonumber((rec and rec.b) or (summary and summary.budget) or 0)))
    local capMod = rawget(DTCommon, "TraderCapacity")
    local maxW = tonumber(summary and summary.maxWeight) or (rec and capMod and type(capMod.ResolveMaxWeight) == "function" and capMod.ResolveMaxWeight(rec)) or 40
    local usedW = tonumber(summary and summary.usedWeight) or 0
    if usedW == 0 and rec and DTCommon.Storage and type(DTCommon.Storage.LoadInventory) == "function" then
        local okS, st = pcall(DTCommon.Storage.LoadInventory, rec)
        if okS and st and capMod and type(capMod.ResolveUsedWeight) == "function" then
            usedW = tonumber(capMod.ResolveUsedWeight(st)) or 0
        end
    end
    local freeRoom = math.max(0, math.floor((maxW - usedW) + 0.5))
    local lowCash = cash < 60
    local topic = lowCash and "low_cash" or "open_books"
    local tokens = { ["market.cash"] = tostring(cash), ["market.room"] = tostring(freeRoom) }
    local line = (Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("dt.trader.finances_opsec"))
        and Dialogue.Select("dt.trader.finances_opsec", {
            topic = topic, voiceRegister = ctx.voiceRegister,
            feelingFamily = ctx.feelingFamily, bondClass = ctx.bondClass,
        }, tokens, tostring(traderID) .. ":fin")
        or nil
    if type(line) ~= "string" or line == "" then
        local tail = lowCash and (" " .. pickSurface("trade.cash_low_barter_hint", ctx, "Barter swaps will go a lot further right now.")) or ""
        line = string.format("Carrying about $%d cash right now, with room for roughly %d more weight in the packs.%s", cash, freeRoom, tail)
    end
    return { text = line, branch = "TRADER_FINANCES_RECEIVED" }
end

function Intel.DescribeCrewExpertise(traderID, context)
    local ctx = type(context) == "table" and context or {}
    local rec = Context.RecordFor(traderID)
    local summary = resolveCachedSummary(traderID)
    local role = string.lower(tostring(ctx.traderRole or ctx.role or "merchant"))
    local isGuard = (role == "guard" or role == "caravan_guard")
    local poolMod = rawget(DTCommon, "CaravanPool")
    local pool = (rec and poolMod and type(poolMod.Resolve) == "function") and poolMod.Resolve(rec) or nil
    local crewSummary = (pool and pool.crewSummary) or (summary and summary.crewSummary) or "General Trader I"
    local livingCount = (pool and pool.livingCount) or (rec and type(rec.m) == "table" and #rec.m) or 1

    if isGuard then
        local myArch = tostring(ctx.archetypeLabel or ctx.archetype or ctx.knownRoleLabel or "caravan security")
        return {
            text = string.format("I handle watch and pull weight on %s - whole outfit's running %s (%d hands strong). Talk to our merchant if you want to cut a deal.",
                myArch, crewSummary, livingCount),
            branch = "GUARD_CREW_EXPERTISE",
        }
    end
    local lead = pickSurface("trade.crew_pride", ctx, "Here's what my outfit brings to the table:")
    if livingCount <= 1 then
        return {
            text = string.format("Running solo right now as %s - once I build up more haul, I'll hire extra specialists.", crewSummary),
            branch = "CREW_EXPERTISE_RECEIVED",
        }
    end
    return {
        text = string.format("%s Running %d strong: %s.", lead, livingCount, crewSummary),
        branch = "CREW_EXPERTISE_RECEIVED",
    }
end

return Intel
