-- Specific buyback evaluation, player bag inspection, real specialist/settlement
-- referrals, and causal price explanations for DTCommon.TraderConvoStockQA (<= 220 LOC).
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local Buying = {}
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PC_ConvoWorkingMemory"

local function writeTradeFocus(ctx, meta, cat)
    if type(ctx) == "table" and type(ctx.workingMemory) == "table" and type(WM.SetTradeFocus) == "function" then
        WM.SetTradeFocus(ctx.workingMemory, meta or (cat and { category = cat } or nil))
    end
end

function Buying.BuildRealReferral(categoryName, tagName, excludeArchID, context)
    local sc = rawget(DTCommon, "TraderSocialCommerce")
        or PC_Util.optionalRequire("DTCommon/DTCommon_TraderSocialCommerce")
    if sc and type(sc.FindLiveTraderReferral) == "function" and type(context) == "table" then
        local liveLine = sc.FindLiveTraderReferral(categoryName, tagName, context.traderID, excludeArchID, context)
        if type(liveLine) == "string" and liveLine ~= "" then
            return liveLine
        end
    end
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local specialistLabel = nil
    if archReg and type(archReg.List) == "function" then
        local list = archReg.List() or {}
        for i = 1, #list do
            local a = list[i]
            if a and a.excludeFromMerchantPool ~= true and a.id ~= excludeArchID
                and a.id ~= "general" and a.id ~= "scavenger"
            then
                local sp = a.stockPolicy or {}
                local hit = false
                if categoryName then
                    for _, c in ipairs(sp.categories or {}) do
                        if c == categoryName then hit = true; break end
                    end
                end
                if not hit and tagName then
                    for _, t in ipairs(sp.tags or {}) do
                        if tostring(t) == tagName or tostring(t) == ("tag:" .. tagName) then
                            hit = true; break
                        end
                    end
                end
                if hit then specialistLabel = tostring(a.label or a.id); break end
            end
        end
    end
    local townName = nil
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local dir = rawget(DTCommon, "SettlementDirectory")
    if categoryName and mSvc and type(mSvc.List) == "function" then
        local bestSupply = 0.55
        for _, m in ipairs(mSvc.List(32) or {}) do
            local c = m.categories and m.categories[categoryName] or nil
            local sup = c and tonumber(c.supply) or 0
            if sup > bestSupply then
                bestSupply = sup
                local entry = dir and type(dir.Get) == "function" and dir.Get(m.settlementID) or nil
                townName = (entry and entry.name) or Context.PlaceName(m.settlementID) or nil
            end
        end
    end
    if specialistLabel and townName then
        return "Your best bet is catching " .. Match.IndefiniteArticle(specialistLabel) .. " " .. specialistLabel .. " or checking over at " .. townName .. "."
    elseif specialistLabel then
        return "Your best bet is tracking down " .. Match.IndefiniteArticle(specialistLabel) .. " " .. specialistLabel .. "."
    elseif townName then
        return "Folks over at " .. townName .. " usually keep a better stock of that."
    end
    return "You'll want to check another caravan or a nearby trading post."
end

local function inspectPlayerBagForItem(fullType, words, context)
    local getter = rawget(_G, "getSpecificPlayer") or rawget(_G, "getPlayer")
    local player = (type(context) == "table" and context.player) or (type(getter) == "function" and getter(0)) or nil
    local inv = player and type(player.getInventory) == "function" and player:getInventory() or nil
    if not inv or type(inv.getItems) ~= "function" then return nil end
    local okList, list = pcall(inv.getItems, inv)
    if not okList or not list or type(list.size) ~= "function" then return nil end
    local size = tonumber(list:size()) or 0
    local found = { count = 0, good = 0, spoiled = 0, damaged = 0, fullType = nil, displayName = nil }
    for i = 0, size - 1 do
        local item = list:get(i)
        if item and type(item.getFullType) == "function" then
            local ft = tostring(item:getFullType() or "")
            local disp = type(item.getDisplayName) == "function" and tostring(item:getDisplayName() or "") or ft
            local hit = (fullType and ft == fullType)
                or (not fullType and words and #words > 0 and Match.MatchesSubjectWords(words, ft, disp, nil))
            if hit then
                found.count = found.count + 1
                found.fullType = found.fullType or ft
                found.displayName = found.displayName or Match.HumanizeItemName(disp, ft)
                local isRot = (type(item.isRotten) == "function" and item:isRotten() == true)
                    or (type(item.isTainted) == "function" and item:isTainted() == true)
                    or (type(item.isPoison) == "function" and item:isPoison() == true)
                local cond = type(item.getCondition) == "function" and tonumber(item:getCondition()) or nil
                local condMax = type(item.getConditionMax) == "function" and tonumber(item:getConditionMax()) or nil
                local isDmg = (cond and condMax and condMax > 0 and (cond / condMax) < 0.15)
                if isRot then found.spoiled = found.spoiled + 1
                elseif isDmg then found.damaged = found.damaged + 1
                else found.good = found.good + 1 end
            end
        end
    end
    return found.count > 0 and found or nil
end

function Buying.AnswerSpecificBuyingQuery(traderID, context, rawText)
    local subject, words, qty = Match.ExtractSubject(rawText)
    if not subject then return nil, nil end
    local rec = Context.RecordFor(traderID)
    local gateway = Match.MarketSenseGateway()
    local fullType, entry, displayName = Match.LookupCatalogSample(subject, words, gateway)
    local humanName = Match.HumanizeItemName(displayName or subject, fullType)
    local bagInfo = inspectPlayerBagForItem(fullType, words, context)
    if not fullType and bagInfo and bagInfo.fullType then
        fullType, humanName = bagInfo.fullType, bagInfo.displayName or humanName
        entry = gateway and type(gateway.GetItemMeta) == "function" and gateway.GetItemMeta(fullType) or entry
    end
    local appetite = rawget(DTCommon, "TraderAppetite")
    if rec and fullType and appetite and type(appetite.Evaluate) == "function" then
        local store = nil
        if DTCommon.Storage and type(DTCommon.Storage.LoadInventory) == "function" then
            local okS, s = pcall(DTCommon.Storage.LoadInventory, rec)
            if okS and type(s) == "table" then store = s end
        end
        local okE, eval = pcall(appetite.Evaluate, rec, store, fullType, nil, nil, {})
        if okE and type(eval) == "table" then
            local basePrice = (type(entry) == "table" and tonumber(entry.price))
                or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(fullType))) or 0
            local est = math.max(1, math.floor(basePrice * (tonumber(eval.buybackMult) or 0.45) + 0.5))
            if eval.accepted == false or eval.refused == true then
                local quirk = type(appetite.ResolveQuirk) == "function" and appetite.ResolveQuirk(rec) or "none"
                if quirk == "teetotaler" and Match.FactHasTag(entry, "Theme.Alcohol") then
                    return "Not buying " .. humanName .. " - I don't touch booze. Save your pack weight.", nil
                end
                local ref = Buying.BuildRealReferral(entry and entry.category or nil, nil, rec.sp)
                return "Not really buying " .. Match.PluralizeSimple(humanName) .. " right now - " .. ref, nil
            end
            local sellMeta = { side = "sell", fullType = fullType, displayName = humanName, qty = qty or 1, unitPrice = est, category = entry and entry.category or nil }
            writeTradeFocus(context, sellMeta, sellMeta.category)
            if bagInfo then
                if bagInfo.good == 0 and bagInfo.spoiled > 0 then
                    return string.format("Normally I'd buy %s for around $%d each, though what you've got on you looks spoiled - I can't take that.", Match.PluralizeSimple(humanName), est), nil
                elseif bagInfo.good == 0 and bagInfo.damaged > 0 then
                    return string.format("Normally I'd take %s, though yours looks too busted up to resell.", humanName), nil
                elseif bagInfo.good > 0 then
                    sellMeta.qty = math.min(bagInfo.good, eval.maxAcceptQty or bagInfo.good)
                    if bagInfo.good == 1 then
                        return string.format("Yeah, I see you've got %s %s on you - I'd give you about $%d for it. Want to sell?", Match.IndefiniteArticle(humanName), humanName, est), sellMeta
                    end
                    return string.format("Yeah, I see you've got %d %s on you - I'd pay around $%d apiece. Want to offload them?", bagInfo.good, Match.PluralizeSimple(humanName), est), sellMeta
                end
            end
            if eval.tier == "PREFERRED" or eval.tier == "WANTED" then
                return string.format("Definitely - I pay top dollar for %s (around $%d each in good shape).", Match.PluralizeSimple(humanName), est), sellMeta
            elseif basePrice > 0 then
                return string.format("Yeah, I'll buy %s - probably around $%d each depending on condition.", Match.PluralizeSimple(humanName), est), sellMeta
            end
            return "Yeah, I can take " .. Match.PluralizeSimple(humanName) .. " off your hands if it's in decent shape.", sellMeta
        end
    end
    local slot = Match.ResolveCommerceSlot(words, rawText)
    local label = (qty and qty > 1) and (tostring(qty) .. " " .. subject) or ((slot and slot.label) or subject)
    writeTradeFocus(context, { side = "sell", displayName = label, category = slot and slot.cat or nil }, slot and slot.cat or nil)
    if slot and slot.perishable then
        return "If " .. ((qty and qty > 1) and ("those " .. label .. " are") or (label .. " is")) .. " still fresh, yeah - I can take it off your hands. Let's open trade and take a look.", nil
    end
    return "Bring " .. ((qty and qty > 1) and ("those " .. label) or ("that " .. label)) .. " up when we trade - if it's in decent shape, I'll make you a fair offer.", nil
end

function Buying.ExplainPrice(traderID, rawText, context)
    local rec = Context.RecordFor(traderID)
    local sid = (type(context) == "table" and context.settlementID)
        or (rec and rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID)) or nil
    local mSvc, evSvc = rawget(DTCommon, "SettlementMarket"), rawget(DTCommon, "MarketEvents")
    local market = sid and mSvc and type(mSvc.Get) == "function" and mSvc.Get(sid) or nil
    if not market then
        return "Prices out here just depend on what's been moving along the highway lately."
    end
    local subject, words = Match.ExtractSubject(rawText)
    local wmFocus = (type(context) == "table" and type(context.workingMemory) == "table") and context.workingMemory.activeItemFocus or nil
    local gateway = Match.MarketSenseGateway()
    local fullType, entry, disp = nil, nil, nil
    if subject then fullType, entry, disp = Match.LookupCatalogSample(subject, words, gateway) end
    if not fullType and wmFocus and wmFocus.fullType then
        fullType, disp = wmFocus.fullType, wmFocus.displayName
        entry = gateway and type(gateway.Get) == "function" and gateway.Get(fullType) or nil
    end
    local slot = Match.ResolveCommerceSlot(words, rawText)
    local targetCat = (entry and entry.category) or (slot and slot.cat) or (wmFocus and wmFocus.category) or nil
    local targetLabel = (disp and Match.HumanizeItemName(disp, fullType)) or (slot and slot.label) or subject or (wmFocus and wmFocus.displayName) or "supplies"

    if evSvc and type(evSvc.ListActive) == "function" then
        for _, ev in ipairs(evSvc.ListActive(sid, nil, {}) or {}) do
            local p = ev and ev.params or {}
            local hitItem = fullType and p.targetKey == fullType
            local hitCat = targetCat and (p.targetKey == targetCat or string.find(tostring(ev.eventID or ""), targetCat, 1, true))
            if hitItem or hitCat then
                local who = p.actorHint and tostring(p.actorHint) or "some traveler"
                if ev.type == "item_glut" then
                    return string.format("Market's flooded with %s right now - %s dumped a huge haul here recently, so prices tanked.", Match.PluralizeSimple(targetLabel), who)
                elseif ev.type == "item_shortage" then
                    return string.format("Folks have been buying out %s left and right - %s cleared half the shelves, so prices spiked.", Match.PluralizeSimple(targetLabel), who)
                elseif ev.type == "category_shortage" then
                    return string.format("%s has been running scarce around here lately - supply's thin, so everyone's charging more.", targetCat or targetLabel)
                end
            end
        end
    end
    if targetCat and market.categories and market.categories[targetCat] then
        local c = market.categories[targetCat]
        local sup, dem = tonumber(c.supply) or 0.5, tonumber(c.demand) or 0.5
        if dem - sup >= 0.25 then
            return string.format("Demand for %s is sky-high around here and shelves are thin - that's why prices are steep.", string.lower(targetCat))
        elseif sup - dem >= 0.25 then
            return string.format("There's plenty of %s floating around this stop right now - surplus keeps prices low.", string.lower(targetCat))
        end
    end
    return "Prices on " .. targetLabel .. " are holding pretty close to normal right now - nothing unusual moving the market."
end

return Buying
