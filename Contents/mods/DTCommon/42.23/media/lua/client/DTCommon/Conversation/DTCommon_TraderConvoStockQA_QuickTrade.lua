-- Spoken multi-unit quick-trade confirmation, Build 42 condition/freshness/cold-storage
-- Q&A, and 2..4 item shopping-list checklist answers for DTCommon.TraderConvoStockQA.
-- Reuses TraderStock.QuoteBatch, CaravanWealth, and Core WorkingMemory QUD (0 save bytes).
-- Kahlua2-safe Lua 5.1; <= 285 LOC.

DTCommon = DTCommon or {}

local QuickTrade = {}

local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

local function isRadioMode(ctx)
    if type(ctx) ~= "table" then return false end
    local m = string.lower(tostring(ctx.conversationMode or ctx.mode or ctx.channel or ctx.channelMedium or ""))
    return m == "radio" or m == "remote"
end

local function findMatchingStockRow(rows, words, slot, wmFocus, gateway)
    local explicit = (slot ~= nil) or (#words > 0)
    for i = 1, #rows do
        local r = rows[i]
        local fact = gateway and type(gateway.Get) == "function" and gateway.Get(r.fullType) or nil
        if (slot and fact and Match.MatchesFilter(fact, slot, r.fullType, r.name)
                and (not slot.itemHint or string.find(string.lower(r.name .. " " .. r.fullType), slot.itemHint, 1, true)))
            or (#words > 0 and Match.MatchesSubjectWords(words, r.fullType, r.name, fact))
            or ((not explicit) and wmFocus and wmFocus.fullType and r.fullType == wmFocus.fullType)
        then
            return r
        end
    end
    return nil
end

local function quoteBatchTotal(rec, context, ft, reqQty, fallbackUnit, recFactor)
    local stockMod = rawget(DTCommon, "TraderStock")
    local pCtx = type(Match.ResolvePricingContext) == "function" and Match.ResolvePricingContext(rec, context) or nil
    local unit = tonumber(fallbackUnit) or 10
    local total = unit * reqQty
    if stockMod and type(stockMod.QuoteBatch) == "function" and type(pCtx) == "table" then
        local okQ, q = pcall(stockMod.QuoteBatch, ft, DTCommon.OP_BUY or "BUY", reqQty, nil, pCtx)
        if okQ and type(q) == "table" and q.ok then
            local rf = tonumber(recFactor) or 1.0
            total = math.max(reqQty, math.floor(((tonumber(q.totalPrice) or total) * rf) + 0.5))
            unit = math.max(1, math.floor((total / reqQty) + 0.5))
        end
    end
    return total, unit
end

local function findPlayerSellItem(words, slot, wmFocus, context, gateway)
    local getter = rawget(_G, "getSpecificPlayer") or rawget(_G, "getPlayer")
    local player = (type(context) == "table" and context.player) or (type(getter) == "function" and getter(0)) or nil
    local inv = player and type(player.getInventory) == "function" and player:getInventory() or nil
    if not inv or type(inv.getItems) ~= "function" then return nil end
    local okL, list = pcall(inv.getItems, inv)
    if not okL or not list or type(list.size) ~= "function" then return nil end
    local bestFT, bestName, count = nil, nil, 0
    for i = 0, (tonumber(list:size()) or 0) - 1 do
        local it = list:get(i)
        if it and type(it.getFullType) == "function" then
            local ft = tostring(it:getFullType() or "")
            local disp = type(it.getDisplayName) == "function" and tostring(it:getDisplayName() or "") or ft
            local fact = gateway and type(gateway.Get) == "function" and gateway.Get(ft) or nil
            local hit = (bestFT and ft == bestFT)
                or (not bestFT and (
                    (slot and fact and Match.MatchesFilter(fact, slot, ft, disp))
                    or (#words > 0 and Match.MatchesSubjectWords(words, ft, disp, fact))
                    or (#words == 0 and wmFocus and wmFocus.side == "sell" and wmFocus.fullType == ft)
                ))
            if hit then
                bestFT = bestFT or ft
                bestName = bestName or Match.HumanizeItemName(disp, ft)
                count = count + 1
            end
        end
    end
    if bestFT and count > 0 then
        return { fullType = bestFT, name = bestName, qty = count }
    end
    return nil
end

-- #2 Spoken Multi-Unit Quick Buy / Sell with exact batch slippage quote + YES_NO QUD
function QuickTrade.HandleRequest(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local wm = type(context) == "table" and type(context.workingMemory) == "table" and context.workingMemory or nil
    local wmFocus = wm and wm.activeItemFocus or nil
    local gateway = Match.MarketSenseGateway()
    local rawLow = string.lower(tostring(rawText or ""))
    local isSell = string.find(rawLow, "sell ", 1, true) ~= nil
        or string.find(rawLow, "offload ", 1, true) ~= nil
        or string.find(rawLow, "take my ", 1, true) ~= nil
    local subject, words, parsedQty, wantAll = Match.ExtractSubject(rawText)
    local slot = Match.ResolveCommerceSlot(words, rawText)

    if isRadioMode(context) then
        local targetName = (slot and slot.label) or subject or (wmFocus and wmFocus.displayName) or "that"
        return {
            text = "Can't pass goods over the airwaves - want me to hold " .. targetName .. " and head your way?",
            branch = "QUICK_TRADE_RADIO_REDIRECT",
            chips = {
                {
                    id = "ctx_hold_head_way", label = "Hold & Head My Way",
                    utterance = "Hold " .. targetName .. " and head my way",
                    topic = "radio_hold", variant = "warning",
                },
            },
        }
    end

    if isSell then
        local bagRow = findPlayerSellItem(words, slot, wmFocus, context, gateway)
        if not bagRow then
            return { text = "Don't see any " .. tostring(subject or "of that") .. " in your pack to buy right now.", branch = "QUICK_TRADE_UNAVAILABLE" }
        end
        local reqQty = wantAll and bagRow.qty or math.max(1, math.min(bagRow.qty, tonumber(parsedQty) or 1))
        local fact = gateway and type(gateway.Get) == "function" and gateway.Get(bagRow.fullType) or nil
        local basePrice = (type(fact) == "table" and tonumber(fact.price)) or 10
        local mult = 0.50
        local appetite = rawget(DTCommon, "TraderAppetite")
        if rec and appetite and type(appetite.Evaluate) == "function" then
            local store = DTCommon.Storage and type(DTCommon.Storage.LoadInventory) == "function" and DTCommon.Storage.LoadInventory(rec) or nil
            local okE, eval = pcall(appetite.Evaluate, rec, store, bagRow.fullType, nil, nil, {})
            if okE and type(eval) == "table" then
                if eval.refused == true or eval.accepted == false then
                    return { text = "Not buying " .. Match.PluralizeSimple(bagRow.name) .. " right now.", branch = "QUICK_TRADE_REFUSED" }
                end
                mult = tonumber(eval.buybackMult) or mult
            end
        end
        local unit = math.max(1, math.floor(basePrice * mult + 0.5))
        local total = unit * reqQty
        local order = {
            side = "sell", fullType = bagRow.fullType, displayName = bagRow.name,
            qty = reqQty, unitPrice = unit, totalPrice = total,
            expiresAtTurn = (wm and tonumber(wm.turnCount) or 0) + 2,
        }
        if wm then
            wm.pendingQuickTrade = order
            if type(WM.PushQUD) == "function" then WM.PushQUD(wm, { kind = "YES_NO", topic = "quick_trade_confirm", ttlTurns = 2 }) end
        end
        local qtyPhrase = reqQty == 1 and (Match.IndefiniteArticle(bagRow.name) .. " " .. bagRow.name)
            or (tostring(reqQty) .. " " .. Match.PluralizeSimple(bagRow.name))
        return {
            text = string.format("I can give you $%d for %s - deal?", total, qtyPhrase),
            branch = "QUICK_TRADE_QUOTE_CONFIRM",
            chips = {
                { id = "ctx_qt_yes", label = string.format("Deal (+$%d)", total), utterance = "Deal", topic = "quick_trade_confirm", variant = "success" },
                { id = "ctx_qt_no", label = "Nevermind", utterance = "Nevermind", topic = "quick_trade_confirm", variant = "quiet" },
            },
        }
    end

    local rows = Match.CollectStockRows(traderID, context)
    local targetRow = findMatchingStockRow(rows, words, slot, wmFocus, gateway)
    if not targetRow then
        local lbl = (slot and slot.label) or subject or (wmFocus and wmFocus.displayName) or "that"
        return { text = "Don't have any " .. lbl .. " left in my pack to hand over.", branch = "QUICK_TRADE_UNAVAILABLE" }
    end

    local avail = math.max(1, tonumber(targetRow.qty) or 1)
    local reqQty = wantAll and avail or math.max(1, math.min(avail, tonumber(parsedQty) or 1))
    local total, unit = quoteBatchTotal(rec, context, targetRow.fullType, reqQty, targetRow.unitPrice, targetRow.recordFactor)
    local order = {
        side = "buy", fullType = targetRow.fullType, displayName = targetRow.name,
        qty = reqQty, unitPrice = unit, totalPrice = total,
        expiresAtTurn = (wm and tonumber(wm.turnCount) or 0) + 2,
    }
    if wm then
        wm.pendingQuickTrade = order
        if type(WM.SetTradeFocus) == "function" then
            WM.SetTradeFocus(wm, { fullType = targetRow.fullType, displayName = targetRow.name, side = "buy", qty = avail, unitPrice = unit, category = targetRow.category, inStock = true })
        end
        if type(WM.PushQUD) == "function" then WM.PushQUD(wm, { kind = "YES_NO", topic = "quick_trade_confirm", ttlTurns = 2 }) end
    end
    local lead = (wantAll and avail > 1) and string.format("All %d %s", reqQty, Match.PluralizeSimple(targetRow.name))
        or (reqQty == 1 and (Match.IndefiniteArticle(targetRow.name) .. " " .. targetRow.name)
            or string.format("%d %s", reqQty, Match.PluralizeSimple(targetRow.name)))
    local stockCapNote = (parsedQty and parsedQty > avail) and string.format(" (only got %d left)", avail) or ""
    return {
        text = string.format("%s comes to $%d%s - want to lock it in?", lead, total, stockCapNote),
        branch = "QUICK_TRADE_QUOTE_CONFIRM",
        chips = {
            { id = "ctx_qt_yes", label = string.format("Deal ($%d)", total), utterance = "Deal", topic = "quick_trade_confirm", variant = "success" },
            { id = "ctx_qt_no", label = "Nevermind", utterance = "Nevermind", topic = "quick_trade_confirm", variant = "quiet" },
        },
    }
end

function QuickTrade.HandleConfirm(traderID, context, confirmed)
    local wm = type(context) == "table" and type(context.workingMemory) == "table" and context.workingMemory or nil
    local order = wm and wm.pendingQuickTrade or nil
    if wm then
        wm.pendingQuickTrade = nil
        if type(WM.ConsumeQUD) == "function" then WM.ConsumeQUD(wm) end
    end
    if not order then
        return { text = "Nothing on the table right now - tell me what you want to buy or sell.", branch = "QUICK_TRADE_NONE" }
    end
    if confirmed ~= true then
        return { text = "Fair enough - call it off then.", branch = "QUICK_TRADE_CANCELLED" }
    end
    if wm then wm.confirmedQuickTrade = order end
    local qtyPhrase = order.qty == 1 and order.displayName or (tostring(order.qty) .. " " .. Match.PluralizeSimple(order.displayName))
    local txt = (order.side == "sell")
        and string.format("Done - bought your %s for $%d.", qtyPhrase, order.totalPrice)
        or string.format("Done - handed over %s for $%d.", qtyPhrase, order.totalPrice)
    return {
        text = txt,
        branch = "QUICK_TRADE_CONFIRMED",
        action = "DT.quick_trade",
        quickTradeOrder = order,
    }
end

-- #3 Build 42 Condition, Freshness & Cold-Storage Q&A
function QuickTrade.InspectConditionOrFreshness(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local wm = type(context) == "table" and type(context.workingMemory) == "table" and context.workingMemory or nil
    local wmFocus = wm and wm.activeItemFocus or nil
    local wealth = rawget(DTCommon, "CaravanWealth")
    local carry = (rec and wealth and type(wealth.CarryBreakdown) == "function") and wealth.CarryBreakdown(rec) or nil
    local hasCooler = carry and carry.coldStorage == true or false

    local rawLow = string.lower(tostring(rawText or ""))
    local subject, words = Match.ExtractSubject(rawText)
    local slot = Match.ResolveCommerceSlot(words, rawText)
    if (string.find(rawLow, "cooler", 1, true) or string.find(rawLow, "cold storage", 1, true) or string.find(rawLow, "keep food fresh", 1, true))
        and (not wmFocus or not string.find(rawLow, "fresh", 1, true))
    then
        if hasCooler then
            return { text = "Yeah, I've got a cooler rigged up on this run - keeps my fresh food from turning on the road.", branch = "CONDITION_COOLER_YES" }
        end
        return { text = "No cooler on this rig yet - if you spot a spare one, I'll pay strong for it.", branch = "CONDITION_COOLER_NO" }
    end

    local rows = Match.CollectStockRows(traderID, context)
    local gateway = Match.MarketSenseGateway()
    local target = findMatchingStockRow(rows, words, slot, wmFocus, gateway)
    if not target then
        if hasCooler then
            return { text = "Everything I'm hauling is road-checked, and I've got a cooler for the perishables.", branch = "CONDITION_GENERAL" }
        end
        return { text = "Gear's all checked before I pack it - ask about a specific item and I'll give you the honest shape on it.", branch = "CONDITION_GENERAL" }
    end

    local rf = tonumber(target.recordFactor) or 1.0
    local pct = math.max(15, math.min(100, math.floor(rf * 100 + 0.5)))
    if target.isPerishable == true or target.category == "Food" then
        if target.isPerishable == true then
            if hasCooler then
                return { text = string.format("Still fresh - I'm running a cooler on this rig, so those %s hold up nicely ($%d each).", Match.PluralizeSimple(target.name), target.unitPrice or 10), branch = "CONDITION_FRESH" }
            end
            return { text = string.format("Still good to eat right now, though I don't have a cooler on this rig - wouldn't sit on %s too long ($%d each).", Match.PluralizeSimple(target.name), target.unitPrice or 10), branch = "CONDITION_NO_COOLER" }
        end
        return { text = string.format("Shelf-stable and sealed - %s will keep as long as you need ($%d each).", Match.PluralizeSimple(target.name), target.unitPrice or 10), branch = "CONDITION_SEALED" }
    end
    if pct >= 95 then
        return { text = string.format("Solid shape - barely a scratch on that %s ($%d).", target.name, target.unitPrice or 10), branch = "CONDITION_PRISTINE" }
    elseif pct >= 70 then
        return { text = string.format("Used but dependable - %s is sitting around %d%% shape ($%d).", target.name, pct, target.unitPrice or 10), branch = "CONDITION_USED" }
    end
    return { text = string.format("Heads up, that %s has seen some miles (around %d%% condition) - already knocked the asking price down to $%d.", target.name, pct, target.unitPrice or 10), branch = "CONDITION_WORN" }
end

-- #5 Multi-Item Shopping-List Checklist ("got bandages, nails, and a hammer?")
function QuickTrade.AnswerShoppingList(traderID, clauses, context, singleClauseFn)
    local haveChips, missingNames, holdItems, firstMeta = {}, {}, {}, nil
    for i = 1, math.min(4, #clauses) do
        local c = clauses[i]
        local txt, meta = singleClauseFn(traderID, c, context)
        if type(meta) == "table" and meta.inStock ~= false and meta.isRecommendation ~= true and meta.fullType then
            firstMeta = firstMeta or meta
            haveChips[#haveChips + 1] = Match.FormatSpokenChip(meta.displayName, meta.qty or 1, meta.unitPrice)
            if #holdItems < 3 then
                holdItems[#holdItems + 1] = { fullType = meta.fullType, displayName = meta.displayName, qty = 1 }
            end
        else
            local subj, _ = Match.ExtractSubject(c)
            missingNames[#missingNames + 1] = subj or c
        end
    end
    local wm = type(context) == "table" and type(context.workingMemory) == "table" and context.workingMemory or nil
    if wm and #holdItems > 0 then wm.pendingHoldItems = holdItems end
    local chips = {}
    if #holdItems > 0 and isRadioMode(context) then
        chips[#chips + 1] = {
            id = "ctx_hold_multi",
            label = string.format("Hold available (%d) & head my way", #holdItems),
            utterance = "Hold those and head my way",
            topic = "radio_hold", variant = "warning",
        }
    elseif #holdItems > 0 then
        chips[#chips + 1] = { id = "ctx_open_trade", label = "Open Trade", utterance = "Let's trade.", topic = "trade", variant = "warning" }
    end
    if #missingNames > 0 and #chips < 2 then
        local m1 = missingNames[1]
        chips[#chips + 1] = {
            id = "ctx_ask_source",
            label = "Ask to Source " .. string.upper(string.sub(m1, 1, 1)) .. string.sub(m1, 2),
            utterance = "Keep an eye out for " .. m1,
            topic = "sourcing_request", variant = "primary",
        }
    end
    if #haveChips > 0 and #missingNames > 0 then
        return "Got " .. table.concat(haveChips, " and ") .. " right here - fresh out of " .. table.concat(missingNames, ", ") .. ".", firstMeta, chips
    elseif #haveChips > 0 then
        return "You're in luck - I've got " .. table.concat(haveChips, ", ") .. " on me right now.", firstMeta, chips
    end
    return "Fresh out of " .. table.concat(missingNames, ", ") .. " right now - want me to keep an eye out for one of those?", nil, chips
end

return QuickTrade
