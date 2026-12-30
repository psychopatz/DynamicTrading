-- Item/batch slippage price quotes, Build 42 FluidService per-liter refills,
-- and barter swap / TradeWindow gap solver for DTCommon.TraderConvoStockQA (<= 295 LOC).
-- Re-exports cross-settlement arbitrage, Radio OpSec finances, and crew expertise from _Intel.lua.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}

local Commerce = {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local Intel = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Intel"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

Commerce.ScanArbitrageIntel = Intel.ScanArbitrageIntel
Commerce.EvaluateFinancesAndCapacity = Intel.EvaluateFinancesAndCapacity
Commerce.DescribeCrewExpertise = Intel.DescribeCrewExpertise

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

local function writeFocus(ctx, meta, cat)
    if type(ctx) == "table" and type(ctx.workingMemory) == "table" and type(WM.SetTradeFocus) == "function" then
        WM.SetTradeFocus(ctx.workingMemory, meta or (cat and { category = cat } or nil))
    end
end

local function resolvePricingContext(rec, ctx)
    local sid = (type(ctx) == "table" and ctx.settlementID)
        or (rec and rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID or rec.ca.lastSettlementID))
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local market = sid and mSvc and type(mSvc.Get) == "function" and mSvc.Get(sid) or nil
    local pCtx = { settlementID = sid, categories = market and market.categories or nil, traderRecord = rec }
    local evSvc = rawget(DTCommon, "MarketEvents")
    if sid and evSvc and type(evSvc.GetModifiers) == "function" then
        local ok, mods = pcall(evSvc.GetModifiers, sid)
        if ok and type(mods) == "table" then pCtx.eventModifiers = mods end
    end
    return pCtx
end

function Commerce.QuoteItemOrFluid(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local summary = resolveCachedSummary(traderID)
    local subject, words, qty, wantAll = Match.ExtractSubject(rawText)
    local slot = Match.ResolveCommerceSlot(words, rawText)
    local wmFocus = (type(context) == "table" and type(context.workingMemory) == "table")
        and context.workingMemory.activeItemFocus or nil
    local pCtx = resolvePricingContext(rec, context)

    local rawLow = string.lower(tostring(rawText or ""))
    local wantsFluid = string.find(rawLow, "liter", 1, true) ~= nil
        or string.find(rawLow, "refill", 1, true) ~= nil
        or string.find(rawLow, "top off", 1, true) ~= nil
        or string.find(rawLow, "fill ", 1, true) ~= nil
        or (slot and slot.fluid ~= nil and (string.find(rawLow, "gas", 1, true) or string.find(rawLow, "petrol", 1, true)
            or string.find(rawLow, "water", 1, true) or string.find(rawLow, "fuel", 1, true) or string.find(rawLow, "canteen", 1, true)))
    if wantsFluid and slot and slot.fluid then
        local fluidSvc = rawget(DTCommon, "FluidService")
        local reserves = (rec and rec.fluidReserves) or (summary and summary.fluidReserves) or {}
        local avail = tonumber(reserves[slot.fluid]) or 0
        if fluidSvc and type(fluidSvc.QuoteTransfer) == "function" then
            local liters = math.max(1, math.min(20, tonumber(qty) or 1))
            local q = fluidSvc.QuoteTransfer(slot.fluid, liters, "BUY", pCtx)
            if q and q.ok then
                local rate = math.max(1, math.floor((tonumber(q.unitPricePerLiter) or 10) + 0.5))
                writeFocus(context, { displayName = slot.label, fluidType = slot.fluid, unitPrice = rate, category = "Liquid", inStock = avail > 0 })
                if avail > 0.05 then
                    local lead = pickSurface("trade.fluid_refill", context, "I've got reserve on hand.")
                    local reply = string.format("%s Running %s at about $%d per liter (got %.1fL in reserve).", lead, slot.label, rate, avail)
                    if liters > 1 then
                        reply = string.format("%s %dL of %s comes out to about $%d ($%d/L; %.1fL in reserve).", lead, liters, slot.label, math.floor(q.totalPrice + 0.5), rate, avail)
                    end
                    return { text = reply, branch = "FLUID_QUOTE_RECEIVED" }
                end
                local dryLead = pickSurface("trade.fluid_empty", context, "My reserve tanks are dry on that right now.")
                return { text = string.format("%s Going rate would be around $%d a liter once I refill.", dryLead, rate), branch = "FLUID_OUT_OF_STOCK" }
            end
        end
    end

    local rows = Match.CollectStockRows(traderID)
    local gateway = Match.MarketSenseGateway()
    local targetRow = nil
    local explicitQuery = (slot ~= nil) or (#words > 0)
    for i = 1, #rows do
        local r = rows[i]
        local fact = gateway and type(gateway.Get) == "function" and gateway.Get(r.fullType) or nil
        if (slot and Match.MatchesFilter(fact, slot, r.fullType, r.name) and (not slot.itemHint or string.find(string.lower(r.name .. " " .. r.fullType), slot.itemHint, 1, true)))
            or (#words > 0 and Match.MatchesSubjectWords(words, r.fullType, r.name, fact))
            or ((not explicitQuery) and wmFocus and wmFocus.fullType and r.fullType == wmFocus.fullType)
        then
            targetRow = r; break
        end
    end

    if targetRow then
        local isCountAsk = string.find(rawLow, "how many", 1, true) ~= nil
        local availQty = math.max(1, tonumber(targetRow.qty) or 1)
        local reqQty = (wantAll or isCountAsk) and availQty or math.max(1, math.min(availQty, tonumber(qty) or 1))
        local stockMod = rawget(DTCommon, "TraderStock")
        local totalPrice, unitPrice = nil, tonumber(targetRow.unitPrice)
        if stockMod and type(stockMod.QuoteBatch) == "function" then
            local okQ, q = pcall(stockMod.QuoteBatch, targetRow.fullType, DTCommon.OP_BUY or "BUY", reqQty, nil, pCtx)
            if okQ and type(q) == "table" and q.ok then
                totalPrice = math.floor((tonumber(q.totalPrice) or 0) + 0.5)
                unitPrice = math.floor((tonumber(q.unitPrice) or 0) + 0.5)
            end
        end
        if not unitPrice then
            local fact = gateway and type(gateway.Get) == "function" and gateway.Get(targetRow.fullType) or nil
            unitPrice = math.max(1, math.floor((tonumber(fact and fact.price) or 10) + 0.5))
        end
        totalPrice = totalPrice or (unitPrice * reqQty)
        writeFocus(context, {
            fullType = targetRow.fullType, displayName = targetRow.name, side = "buy",
            qty = availQty, unitPrice = unitPrice, category = targetRow.category, inStock = true,
        })
        local chips = {}
        if isRadioMode(context) then
            chips[#chips + 1] = { id = "ctx_hold_item", label = "Hold & Head My Way", utterance = "Hold " .. targetRow.name .. " and head my way", topic = "radio_hold", variant = "warning" }
        else
            chips[#chips + 1] = { id = "ctx_open_trade", label = "Open Trade", utterance = "Let's trade.", topic = "trade", variant = "warning" }
        end
        chips[#chips + 1] = { id = "ctx_why_price", label = "Why so expensive?", utterance = "Why is " .. targetRow.name .. " so expensive?", topic = "price_explain", variant = "quiet" }

        if isCountAsk then
            return {
                text = string.format("Got %d %s left in my pack - running about $%d each ($%d for all %d).",
                    availQty, availQty == 1 and targetRow.name or Match.PluralizeSimple(targetRow.name), unitPrice, totalPrice, availQty),
                branch = "ITEM_PRICE_QUOTE", chips = chips,
            }
        end
        if reqQty > 1 then
            local lead = pickSurface("trade.price_bulk_quote", context, "Taking the lot comes to about")
            return {
                text = string.format("%s $%d for %d %s (roughly $%d apiece, %d on hand).",
                    lead, totalPrice, reqQty, Match.PluralizeSimple(targetRow.name), unitPrice, availQty),
                branch = "ITEM_PRICE_QUOTE", chips = chips,
            }
        end
        local lead = pickSurface("trade.price_quote", context, "Running about")
        return {
            text = string.format("%s $%d for %s %s (%d in stock).",
                lead, unitPrice, Match.IndefiniteArticle(targetRow.name), targetRow.name, availQty),
            branch = "ITEM_PRICE_QUOTE", chips = chips,
        }
    end

    local label = (slot and slot.label) or subject or (wmFocus and wmFocus.displayName) or "that"
    local anyPhrase = (tostring(label) == "that") and "any of that" or ("any " .. tostring(label))
    return {
        text = "Don't have " .. anyPhrase .. " in my pack to quote right now.",
        branch = "ITEM_PRICE_NOT_IN_STOCK",
        chips = {
            { id = "ctx_source_item", label = "Ask to Source", utterance = "Keep an eye out for " .. tostring(label), topic = "sourcing_request", variant = "primary" },
        },
    }
end

local function compareBagOfferDesc(a, b)
    if a.estPrice ~= b.estPrice then return a.estPrice > b.estPrice end
    return tostring(a.name) < tostring(b.name)
end

function Commerce.EvaluateBarterSwap(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local gateway = Match.MarketSenseGateway()
    local appetite = rawget(DTCommon, "TraderAppetite")
    local rawLow = string.lower(tostring(rawText or ""))
    local getter = rawget(_G, "getSpecificPlayer") or rawget(_G, "getPlayer")
    local player = (type(context) == "table" and context.player) or (type(getter) == "function" and getter(0)) or nil
    local inv = player and type(player.getInventory) == "function" and player:getInventory() or nil

    local storage = DTCommon and DTCommon.Storage or nil
    local store = nil
    if rec and storage and type(storage.LoadInventory) == "function" then
        local okS, s = pcall(storage.LoadInventory, rec)
        if okS and type(s) == "table" then store = s end
    end

    local bagOffers, seenFT = {}, {}
    if inv and type(inv.getItems) == "function" then
        local okL, list = pcall(inv.getItems, inv)
        local n = (okL and list and type(list.size) == "function") and math.min(tonumber(list:size()) or 0, 120) or 0
        for i = 0, n - 1 do
            local it = list:get(i)
            local ft = it and type(it.getFullType) == "function" and tostring(it:getFullType() or "") or ""
            if ft ~= "" and ft ~= "Base.Money" and not seenFT[ft] then
                seenFT[ft] = true
                local disp = (type(it.getDisplayName) == "function" and tostring(it:getDisplayName() or "")) or ft
                local human = Match.HumanizeItemName(disp, ft)
                local basePrice = (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(ft))) or 8
                local accepted, mult, tier = true, 0.45, "STANDARD"
                if rec and appetite and type(appetite.Evaluate) == "function" then
                    local okE, ev = pcall(appetite.Evaluate, rec, store, ft, it, nil, {})
                    if okE and type(ev) == "table" then
                        accepted = (ev.accepted ~= false and ev.refused ~= true)
                        mult = tonumber(ev.buybackMult) or mult
                        tier = tostring(ev.tier or tier)
                    end
                end
                if accepted then
                    bagOffers[#bagOffers + 1] = {
                        fullType = ft, name = human, tier = tier,
                        estPrice = math.max(1, math.floor(basePrice * mult + 0.5)),
                    }
                end
            end
        end
    end
    PC_Util.sort(bagOffers, compareBagOfferDesc)

    local tradeWin = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow
        and PsychopatzCore.UI.TradeWindow.instance or nil
    local totals = (tradeWin and type(tradeWin.getTradeTotals) == "function") and tradeWin:getTradeTotals() or nil
    local gap = (type(totals) == "table" and tonumber(totals.netTotal))
        or (type(context) == "table" and tonumber(context.counterNetTotal)) or 0
    if (string.find(rawLow, "even", 1, true) or string.find(rawLow, "difference", 1, true)) and gap > 0 then
        if #bagOffers == 0 then
            return { text = string.format("You're still about $%d short on the counter, and I don't see anything in your pack I can take for it.", math.floor(gap + 0.5)), branch = "BARTER_GAP_NO_MATCH" }
        end
        local picks, covered = {}, 0
        for i = 1, math.min(3, #bagOffers) do
            picks[#picks + 1] = string.format("%s (~$%d)", bagOffers[i].name, bagOffers[i].estPrice)
            covered = covered + bagOffers[i].estPrice
            if covered >= gap then break end
        end
        return {
            text = string.format("You're about $%d shy on the ledger - tossing in %s would square that right up.", math.floor(gap + 0.5), table.concat(picks, " or ")),
            branch = "BARTER_GAP_SOLVED",
        }
    end

    if string.find(rawLow, "bag", 1, true) or string.find(rawLow, "pack", 1, true) or string.find(rawLow, "pays best", 1, true) then
        if #bagOffers == 0 then
            return { text = "Don't see much in your pack that moves well on my route right now.", branch = "BARTER_BAG_EMPTY" }
        end
        local shown = {}
        for i = 1, math.min(3, #bagOffers) do
            local tag = (bagOffers[i].tier == "WANTED" or bagOffers[i].tier == "PREFERRED") and " [top payout]" or ""
            shown[#shown + 1] = string.format("%s (~$%d%s)", bagOffers[i].name, bagOffers[i].estPrice, tag)
        end
        local lead = pickSurface("trade.barter_match", context, "Looking over what you've got -")
        return { text = string.format("%s best value in your pack for me is %s.", lead, table.concat(shown, ", ")), branch = "BARTER_BAG_APPRAISED" }
    end

    local stockRows = Match.CollectStockRows(traderID)
    local wmFocus = (type(context) == "table" and type(context.workingMemory) == "table")
        and context.workingMemory.activeItemFocus or nil
    local targetStock = nil
    local _, words = Match.ExtractSubject(rawText)
    for i = 1, #stockRows do
        local r = stockRows[i]
        if (wmFocus and wmFocus.fullType and r.fullType == wmFocus.fullType)
            or (#words > 0 and Match.MatchesSubjectWords({ words[1] }, r.fullType, r.name, nil))
            or (#words > 1 and Match.MatchesSubjectWords({ words[#words] }, r.fullType, r.name, nil))
        then
            targetStock = r; break
        end
    end
    local targetPrice = (targetStock and tonumber(targetStock.unitPrice))
        or (targetStock and gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(targetStock.fullType)))
        or (wmFocus and tonumber(wmFocus.unitPrice)) or nil
    local targetName = (targetStock and targetStock.name) or (wmFocus and wmFocus.displayName) or nil
    if targetName and targetPrice and #bagOffers > 0 then
        local best = bagOffers[1]
        for i = 1, #bagOffers do
            if string.find(rawLow, string.lower(bagOffers[i].name), 1, true) then best = bagOffers[i]; break end
        end
        local lead = pickSurface("trade.barter_match", context, "Running the numbers on a straight swap -")
        local diff = math.floor(targetPrice - best.estPrice + 0.5)
        if diff <= 0 then
            return { text = string.format("%s your %s (~$%d) covers my %s (~$%d) easily - I'd even owe you change.", lead, best.name, best.estPrice, targetName, math.floor(targetPrice + 0.5)), branch = "BARTER_SWAP_QUOTED" }
        end
        return { text = string.format("%s your %s gets you about $%d toward my %s (~$%d) - toss in $%d cash or another small item and we're square.", lead, best.name, best.estPrice, targetName, math.floor(targetPrice + 0.5), diff), branch = "BARTER_SWAP_QUOTED" }
    end
    return { text = "Bring what you're trading up to the counter and I'll tally straight barter value against my pack.", branch = "BARTER_SWAP_GENERAL" }
end

return Commerce
