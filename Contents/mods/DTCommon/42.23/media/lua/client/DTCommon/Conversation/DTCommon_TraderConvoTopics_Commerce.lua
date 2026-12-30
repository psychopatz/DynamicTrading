-- DynamicTrading cohesive helper slice for specialty, trade window, road danger,
-- radio check-in, rendezvous delay, radio item holds, and trust-gated sourcing requests.
-- Kahlua2-safe Lua 5.1; <= 250 LOC.

DTCommon = DTCommon or {}
DTCommon.TraderConvoTopicsCommerce = DTCommon.TraderConvoTopicsCommerce or {}

local M = DTCommon.TraderConvoTopicsCommerce
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local Promises = require "PsychopatzCore/Actors/PsychopatzSocialPromises"

pcall(require, "DTCommon/Dialogue/Social/trader_stock_qa")

local function pickSurface(key, ctx, fallback)
    local val = SurfaceLexicon and type(SurfaceLexicon.Pick) == "function"
        and SurfaceLexicon.Pick(key, ctx or {}, tostring(ctx and ctx.actorID or "dt") .. ":" .. key) or nil
    return (type(val) == "string" and val ~= "") and val or fallback
end

local function selectHoldSourceLine(topic, ctx, tokens, fallback, salt)
    if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("dt.trader.hold_and_source") then
        local dCtx = {
            topic = topic,
            voiceRegister = type(ctx) == "table" and ctx.voiceRegister or nil,
            feelingFamily = type(ctx) == "table" and ctx.feelingFamily or nil,
            bondClass = type(ctx) == "table" and ctx.bondClass or nil,
            isEstranged = type(ctx) == "table" and ctx.isEstranged == true or false,
        }
        local line = Dialogue.Select("dt.trader.hold_and_source", dCtx, tokens, salt)
        if type(line) == "string" and line ~= "" then return line end
    end
    return fallback
end

local function worldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 0
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) then return tonumber(h) end
    end
    return 0
end

function M.SpecialtyResponse(traderID, ctx)
    local rec = Context.RecordFor(traderID)
    local specID = rec and (rec.sp or (rec.ca and rec.ca.specialtyID)) or "general"
    local archReg = rawget(DTCommon, "TraderArchetypes")
    local arch = archReg and type(archReg.Get) == "function" and archReg.Get(specID) or nil
    local label = (arch and arch.label) or "General Trader"
    local poolMod = rawget(DTCommon, "CaravanPool")
    local pool = (rec and poolMod and type(poolMod.Resolve) == "function") and poolMod.Resolve(rec) or nil
    local cats = {}
    local sp = (pool and pool.stockPolicy) or (arch and arch.stockPolicy) or {}
    for i = 1, math.min(3, #(sp.categories or {})) do
        cats[#cats + 1] = string.lower(tostring(sp.categories[i]))
    end
    local catText = #cats > 0 and table.concat(cats, ", ") or "mixed survival supplies"
    if pool and pool.livingCount and pool.livingCount > 1 then
        return string.format("I run as a %s - mostly hauling %s, backed up by %s.", label, catText, tostring(pool.crewSummary))
    end
    return string.format("I'm a %s - mostly hauling %s, plus whatever solid salvage moves along the highway.", label, catText)
end

function M.TradeWindowResponse(traderID, ctx)
    if type(ctx) == "table" and ctx.isTradeLockedOut == true then
        return "Packs are already strapped down for departure - catch me at my next stop."
    end
    local rec = Context.RecordFor(traderID)
    local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or {}
    local route = type(ca.route) == "table" and ca.route or nil
    local nowH = worldAgeHours()
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local contract = rv and type(rv.FindContractByTarget) == "function"
        and (rv.FindContractByTarget(ca.actorID or traderID) or rv.FindContractByTarget(traderID)) or nil
    if contract and contract.state == "waiting" and tonumber(contract.waitUntilHours) then
        local rem = math.max(0.2, tonumber(contract.waitUntilHours) - nowH)
        return string.format("Holding here at our meet spot for about %.1f more hours before we have to roll out.", rem)
    end
    if route and route.active == true and route.waiting ~= true then
        return "We're still on the move right now - flag us down or call on the radio once we pull up."
    end
    local nextDepart = tonumber(ca.departAt or ca.stayUntilHours)
    if nextDepart and nextDepart > nowH then
        return string.format("Packs are open for trading - planning to stay put roughly %.1f more hours before heading out.", nextDepart - nowH)
    end
    return "Packs are open for business right now - we'll stay put a few hours before moving down the road."
end

function M.RoadDangerResponse(traderID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local role = string.lower(tostring(ctx.traderRole or ctx.role or "merchant"))
    local isGuard = (role == "guard" or role == "caravan_guard")
    local warn = pickSurface("trade.road_warn", ctx, "Keep your lights low past the junction and watch the tree line.")
    local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
    local news = Topics and type(Topics.NewsResponse) == "function" and Topics.NewsResponse(traderID) or nil
    if news and string.find(string.lower(news), "haven't heard", 1, true) then news = nil end
    if isGuard then
        if news then
            return news .. " " .. warn .. " Perimeter's holding here, stay sharp."
        end
        return "Perimeter's clear on our end right now, though highway junctions stay hot. " .. warn
    end
    if news then
        return news .. " " .. warn
    end
    return "Haven't run into an ambush today, though walkers and raiders still work the main stretches. " .. warn
end

function M.DelayRendezvousResponse(traderID, ctx)
    local rec = Context.RecordFor(traderID)
    local actorID = (rec and rec.ca and rec.ca.actorID) or (type(ctx) == "table" and ctx.actorID) or traderID
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local contract = rv and type(rv.FindContractByTarget) == "function"
        and (rv.FindContractByTarget(actorID) or rv.FindContractByTarget(traderID)) or nil
    if contract and (contract.state == "waiting" or contract.state == "en_route") then
        if contract.waitUntilHours then
            contract.waitUntilHours = tonumber(contract.waitUntilHours) + 1.0
        else
            contract.waitDurationHours = math.min(6.0, (tonumber(contract.waitDurationHours) or 3.0) + 1.0)
        end
        return { text = "Copy that - I can give you an extra hour at the meet spot, just don't leave us hanging out in the open.", branch = "RENDEZVOUS_DELAYED" }
    end
    return { text = "We don't have a meet locked in right now - hail me when you're ready for me to head your way.", branch = "RENDEZVOUS_DELAY_NO_ACTIVE" }
end

function M.RadioCheckinResponse(traderID, ctx)
    local rec = Context.RecordFor(traderID)
    local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
    local where = Topics and type(Topics.WhereaboutsResponse) == "function"
        and Topics.WhereaboutsResponse(traderID, rec, ctx) or "Holding steady on our route."
    return {
        text = "Copy, loud and clear - keeping my signal keyed for your map pin. " .. where,
        branch = "RADIO_CHECKIN_RECEIVED",
    }
end

local function resolveTargetItem(traderID, rawText, ctx)
    local wmFocus = (type(ctx) == "table" and type(ctx.workingMemory) == "table") and ctx.workingMemory.activeItemFocus or nil
    local subject, words, qty = Match.ExtractSubject(rawText)
    local slot = Match.ResolveCommerceSlot(words, rawText)
    local rows = Match.CollectStockRows(traderID)
    local gateway = Match.MarketSenseGateway()
    local explicitQuery = (slot ~= nil) or (#words > 0)
    for i = 1, #rows do
        local r = rows[i]
        local fact = gateway and type(gateway.Get) == "function" and gateway.Get(r.fullType) or nil
        if (slot and Match.MatchesFilter(fact, slot, r.fullType, r.name) and (not slot.itemHint or string.find(string.lower(r.name .. " " .. r.fullType), slot.itemHint, 1, true)))
            or (#words > 0 and Match.MatchesSubjectWords(words, r.fullType, r.name, fact))
            or ((not explicitQuery) and wmFocus and wmFocus.fullType and r.fullType == wmFocus.fullType)
        then
            local wantQty = math.min(r.qty, math.max(1, tonumber(qty) or r.qty))
            return { fullType = r.fullType, displayName = r.name, qty = wantQty, inStock = true, cat = fact and fact.category or r.category }
        end
    end
    local label = (slot and slot.label) or subject or (wmFocus and wmFocus.displayName) or nil
    if not label or label == "" then return nil end
    local ft, entry, disp = nil, nil, nil
    if #words > 0 then ft, entry, disp = Match.LookupCatalogSample(subject or label, words, gateway) end
    return {
        fullType = ft or (wmFocus and wmFocus.fullType) or nil,
        displayName = (disp and Match.HumanizeItemName(disp, ft)) or label,
        qty = math.max(1, tonumber(qty) or 1),
        inStock = false,
        cat = (entry and entry.category) or (slot and slot.cat) or (wmFocus and wmFocus.category) or nil,
        sub = (entry and entry.subcategory) or (slot and slot.sub) or nil,
        tag = slot and slot.tag or nil,
    }
end

function M.RequestRadioHold(traderID, rawText, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local mode = string.lower(tostring(ctx.conversationMode or ctx.channel or ctx.mode or "radio"))
    if mode ~= "radio" and mode ~= "remote" then
        return {
            text = "I'm standing right in front of you - no need to hold it over the radio, just open my pack and grab it.",
            branch = "RADIO_HOLD_IN_PERSON",
        }
    end
    local wm = type(ctx.workingMemory) == "table" and ctx.workingMemory or nil
    local multiHold = (wm and type(wm.pendingHoldItems) == "table" and #wm.pendingHoldItems > 0) and wm.pendingHoldItems or nil
    local target = resolveTargetItem(traderID, rawText, ctx)
    if not multiHold and (not target or target.inStock ~= true) then
        local what = (target and target.displayName) or "that"
        return {
            text = "Don't have " .. tostring(what) .. " in my pack to hold right now - want me to keep an eye out for it on my next stop?",
            branch = "RADIO_HOLD_NOT_IN_STOCK",
            chips = {
                { id = "ctx_source_fallback", label = "Ask to Source", utterance = "Keep an eye out for " .. tostring(what), topic = "sourcing_request", variant = "primary" },
            },
        }
    end
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    if (tonumber(rel.approval) or 0) <= -15 or tostring(rel.state or "") == "enemy" then
        local line = selectHoldSourceLine("hold_denied", ctx, nil, "Not holding stock for somebody I don't trust.", tostring(traderID) .. ":hold_deny")
        return { text = line, branch = "RADIO_HOLD_DENIED" }
    end
    local holdItems
    local itemLabel
    if multiHold and (not target or target.inStock ~= true or string.find(string.lower(tostring(rawText or "")), "those", 1, true) ~= nil) then
        holdItems = {}
        local names = {}
        for i = 1, math.min(3, #multiHold) do
            local h = multiHold[i]
            if type(h) == "table" and h.fullType then
                holdItems[#holdItems + 1] = { fullType = h.fullType, displayName = h.displayName or h.fullType, qty = math.max(1, tonumber(h.qty) or 1) }
                names[#names + 1] = tostring(h.displayName or h.fullType)
            end
        end
        itemLabel = table.concat(names, " and ")
        wm.pendingHoldItems = nil
    else
        holdItems = { { fullType = target.fullType, displayName = target.displayName, qty = target.qty } }
        itemLabel = target.displayName
    end
    local dtClient = DTCommon and DTCommon.Client or nil
    if dtClient and type(dtClient.ReserveRendezvousItems) == "function" then
        pcall(dtClient.ReserveRendezvousItems, traderID, holdItems, { triggerRendezvous = true })
    else
        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        local rvID = ctx.actorID or traderID
        if rv and type(rv.FindContractByTarget) == "function" and rv.FindContractByTarget(rvID) then
            if type(rv.SetReservedItems) == "function" then rv.SetReservedItems(rvID, holdItems) end
        elseif rv and type(rv.StartContract) == "function" then
            rv.StartContract({
                actorID = rvID, targetID = rvID, playerKey = ctx.playerKey or "player:local",
                nowHours = worldAgeHours(), reservedItems = holdItems,
            })
        end
    end
    local line = selectHoldSourceLine("hold_accepted", ctx, { ["market.item"] = itemLabel },
        "Alright, I'll set " .. itemLabel .. " aside while I check my route and head your way.", tostring(traderID) .. ":hold_ok")
    return {
        text = line,
        branch = "RADIO_HOLD_ACCEPTED",
        reservedItems = holdItems,
        action = "DT.rendezvous_quote",
    }
end

function M.RequestSourcing(traderID, rawText, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local approval = tonumber(rel.approval) or 0
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    if approval < 10 and totalTrades < 1 then
        local line = selectHoldSourceLine("sourcing_declined", ctx, nil,
            "Do an honest trade with me first or earn a little trust, then I'll take special sourcing requests.", tostring(traderID) .. ":src_gate")
        return { text = line, branch = "SOURCING_TRUST_REQUIRED" }
    end
    local target = resolveTargetItem(traderID, rawText, ctx)
    if not target then
        return { text = "What exact gear do you want me to keep an eye out for?", branch = "SOURCING_ITEM_REQUIRED" }
    end
    if target.inStock == true then
        return {
            text = "Already got " .. target.displayName .. " in my pack right now - no need to wait for a restock!",
            branch = "SOURCING_ALREADY_IN_STOCK",
        }
    end
    local dtClient = DTCommon and DTCommon.Client or nil
    local spec = {
        label = target.displayName,
        itemKey = string.lower(target.displayName),
        fullType = target.fullType,
        cat = target.cat,
        sub = target.sub,
        tag = target.tag,
        nowHours = worldAgeHours(),
    }
    if dtClient and type(dtClient.RegisterSourcingRequest) == "function" then
        local sent = dtClient.RegisterSourcingRequest(traderID, spec)
        if sent == true then
            local line = selectHoldSourceLine("sourcing_taken", ctx, { ["market.item"] = target.displayName },
                "Got it - I'll keep an eye out for " .. target.displayName .. " on my next stop and ring your radio if I find one.", tostring(traderID) .. ":src_ok")
            return { text = line, branch = "SOURCING_REQUEST_ACCEPTED", sourcingRequest = spec }
        end
    end
    -- Local / headless fallback directly onto Core SocialPromises
    local rec = Context.RecordFor(traderID)
    local actorObj = (type(ctx.actor) == "table" and ctx.actor) or (rec and rec.ca) or nil
    if actorObj and Promises and type(Promises.RegisterSourcingRequest) == "function" then
        local req, err = Promises.RegisterSourcingRequest(actorObj, ctx.playerKey or "player:local", spec)
        if not req then
            return {
                text = (err == "sourcing_slot_busy")
                    and "Already tracking down a special request for another buyer right now - ask me again after my next run."
                    or "Couldn't jot that sourcing request down right now.",
                branch = "SOURCING_REQUEST_BUSY",
            }
        end
    end
    local line = selectHoldSourceLine("sourcing_taken", ctx, { ["market.item"] = target.displayName },
        "Got it - I'll keep an eye out for " .. target.displayName .. " on my next stop and ring your radio if I find one.", tostring(traderID) .. ":src_ok")
    return { text = line, branch = "SOURCING_REQUEST_ACCEPTED", sourcingRequest = spec }
end

local QUIRK_FAVOR_SET = {
    smoker = true, coffee_lover = true, bookworm = true, sweet_tooth = true,
}

function M.OfferQuirkFavorIfEligible(traderID, ctx, goalAspect)
    ctx = type(ctx) == "table" and ctx or {}
    local rec = Context.RecordFor(traderID)
    local actorObj = (type(ctx.actor) == "table" and ctx.actor) or (rec and rec.ca) or nil
    if type(actorObj) ~= "table" or not Promises or type(Promises.OfferMicroFavor) ~= "function" then
        return nil, nil
    end
    local appetite = rawget(DTCommon, "TraderAppetite")
    local quirk = (rec and appetite and type(appetite.ResolveQuirk) == "function" and appetite.ResolveQuirk(rec))
        or (actorObj.quirk) or nil
    if not quirk or not QUIRK_FAVOR_SET[string.lower(tostring(quirk))] then
        return nil, nil
    end
    local pKey = ctx.playerKey or "player:local"
    if type(Promises.GetActivePromise) == "function" and Promises.GetActivePromise(actorObj, pKey) ~= nil then
        return nil, nil
    end
    return Promises.OfferMicroFavor(actorObj, pKey, goalAspect or "discount", {
        quirk = quirk,
        nowHours = worldAgeHours(),
    })
end

return M
