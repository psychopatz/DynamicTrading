-- Live-truth pitch builder for DynamicTrading Trader Advertising System.
-- Selects featured items from actual trader stock minus ActorRendezvous holds,
-- tags SettlementMarket shortages/clearances, highlights fluid reserves and
-- CaravanWealth/WantedOrders buyback hooks, and realizes lines through
-- dt.trader.advertise Dialogue pools (zero cash leaks / Radio OpSec safe).
-- Kahlua2-safe Lua 5.1; <= 250 LOC.

DTCommon = DTCommon or {}
DTCommon.TraderAdvertiserPitch = DTCommon.TraderAdvertiserPitch or {}

local Pitch = DTCommon.TraderAdvertiserPitch
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
PC_Util.optionalRequire("DTCommon/Dialogue/Social/trader_advertise")

local function humanizeName(rawName, fullType)
    local text = tostring(rawName or "")
    if text == "" or text == fullType then
        text = string.gsub(tostring(fullType or ""), "^[^%.]+%.", "")
    end
    text = string.gsub(text, "_", " ")
    text = string.gsub(text, "(%l)(%u)", "%1 %2")
    text = string.gsub(text, "%s+", " ")
    text = string.gsub(text, "^%s+", "")
    text = string.gsub(text, "%s+$", "")
    return text ~= "" and text or "supplies"
end

local function compareCandidateDesc(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return tostring(a.displayName) < tostring(b.displayName)
end

function Pitch.ResolvePlaceLabel(record)
    local ca = type(record) == "table" and type(record.ca) == "table" and record.ca or {}
    local sid = ca.currentSettlementID or ca.lastSettlementID or ca.homeSettlementID
    if sid then
        local dir = rawget(DTCommon, "SettlementDirectory")
        if dir and type(dir.Get) == "function" then
            local entry = dir.Get(sid)
            if type(entry) == "table" and type(entry.name) == "string" and entry.name ~= "" then
                return entry.name
            end
        end
        return tostring(sid):gsub("_", " ")
    end
    return "the Knox highway"
end

function Pitch.SelectAdLine(topic, ctx, tokens, fallback, salt)
    local dCtx = type(ctx) == "table" and {
        topic = topic, voiceRegister = ctx.voiceRegister or "mercantile",
        feelingFamily = ctx.feelingFamily, bondClass = ctx.bondClass,
        isEstranged = ctx.isEstranged == true,
    } or { topic = topic, voiceRegister = "mercantile" }
    if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("dt.trader.advertise") then
        local line = Dialogue.Select("dt.trader.advertise", dCtx, tokens, salt)
        if type(line) == "string" and line ~= "" then return line end
    end
    if SurfaceLexicon and type(SurfaceLexicon.Expand) == "function" then
        return SurfaceLexicon.Expand(fallback, dCtx, tokens, { salt = salt })
    end
    return fallback
end

function Pitch.CollectLiveCandidates(traderID, record)
    local storage = DTCommon and DTCommon.Storage or nil
    local store = (record and storage and type(storage.LoadInventory) == "function")
        and select(2, pcall(storage.LoadInventory, record)) or nil
    if type(store) ~= "table" or type(store.iterate) ~= "function" then
        local client = DTCommon and DTCommon.Client or nil
        local sum = client and type(client.StockSummaries) == "table" and client.StockSummaries[tostring(traderID)] or nil
        local out = {}
        if type(sum) == "table" and type(sum.items) == "table" then
            for i = 1, #sum.items do
                local s = sum.items[i]
                if type(s) == "table" and s.fullType and (tonumber(s.qty) or 0) > 0 then
                    out[#out + 1] = {
                        fullType = tostring(s.fullType),
                        displayName = humanizeName(s.name, s.fullType),
                        qty = math.max(1, math.floor(tonumber(s.qty) or 1)),
                        unitPrice = math.max(1, math.floor(tonumber(s.unitPrice) or 10)),
                        category = s.category,
                        score = (tonumber(s.unitPrice) or 10),
                        dealTag = nil,
                    }
                end
            end
        end
        PC_Util.sort(out, compareCandidateDesc)
        return out
    end

    local gw = rawget(DTCommon, "MarketSenseGateway")
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    local actorID = (record.ca and record.ca.actorID) or traderID
    local sid = record.ca and (record.ca.currentSettlementID or record.ca.homeSettlementID) or nil
    local mSvc = rawget(DTCommon, "SettlementMarket")
    local market = sid and mSvc and type(mSvc.Get) == "function" and mSvc.Get(sid) or nil

    local out, seen = {}, {}
    local iter = store:iterate()
    local itemRec = iter()
    while itemRec do
        local ft = (type(itemRec) == "table" and type(itemRec.fullType) == "string" and itemRec.fullType ~= "" and itemRec.fullType)
            or (type(itemRec) == "table" and tonumber(itemRec[1]) and invMod and type(invMod.getItemFullType) == "function" and invMod.getItemFullType(itemRec[1]))
            or nil
        if ft and ft ~= "" and not seen[ft] then
            seen[ft] = true
            local rawQty = math.max(1, math.floor(tonumber(itemRec[2] or itemRec.qty or itemRec.count) or 1))
            local reserved = (rv and type(rv.GetReservedQty) == "function") and rv.GetReservedQty(actorID, ft) or 0
            local avail = math.max(0, rawQty - reserved)
            if avail > 0 then
                local fact = gw and type(gw.Get) == "function" and gw.Get(ft) or nil
                local disp = (gw and type(gw.GetDisplayName) == "function" and gw.GetDisplayName(ft)) or ft
                local price = (fact and tonumber(fact.price))
                    or (gw and type(gw.GetPrice) == "function" and tonumber(gw.GetPrice(ft))) or 10
                local cat = fact and fact.category or nil
                local score = price + math.min(20, avail * 3)
                local dealTag = nil
                if cat and market and type(market.categories) == "table" and type(market.categories[cat]) == "table" then
                    local c = market.categories[cat]
                    local delta = (tonumber(c.demand) or 0.5) - (tonumber(c.supply) or 0.5)
                    if delta >= 0.25 then
                        score = score + 35
                        dealTag = "shortage"
                    elseif delta <= -0.25 then
                        score = score + 22
                        dealTag = "clearance"
                    end
                end
                out[#out + 1] = {
                    fullType = tostring(ft),
                    displayName = humanizeName(disp, ft),
                    qty = avail,
                    unitPrice = math.max(1, math.floor(price + 0.5)),
                    category = cat,
                    score = score,
                    dealTag = dealTag,
                }
            end
        end
        itemRec = iter()
    end
    PC_Util.sort(out, compareCandidateDesc)
    return out
end

function Pitch.ResolveBuybackHook(record)
    local wealthMod = rawget(DTCommon, "CaravanWealth")
    if record and wealthMod and type(wealthMod.CarryBreakdown) == "function" then
        local carry = wealthMod.CarryBreakdown(record)
        if carry and #(carry.wornBags or {}) == 0 then return "a spare backpack or duffel" end
        if carry and carry.coldStorage ~= true then return "a working cooler" end
    end
    local sid = record and record.ca and (record.ca.currentSettlementID or record.ca.homeSettlementID) or nil
    local wanted = sid and rawget(DTCommon, "WantedOrders") or nil
    if wanted and type(wanted.GenerateForSettlement) == "function" and type(wanted.FormatSummary) == "function" then
        local wText = wanted.FormatSummary(wanted.GenerateForSettlement(sid, { limit = 1 }))
        if type(wText) == "string" and wText ~= "" then return wText end
    end
    return nil
end

function Pitch.Build(traderID, record, options, seqNum, nowHours)
    options = type(options) == "table" and options or {}
    local candidates = Pitch.CollectLiveCandidates(traderID, record)
    if #candidates == 0 then return nil, "no_advertisable_stock" end

    local featured, names, adKind = {}, {}, "radio_broadcast"
    for i = 1, math.min(3, #candidates) do
        local c = candidates[i]
        featured[#featured + 1] = {
            fullType = c.fullType, displayName = c.displayName,
            qty = c.qty, unitPrice = c.unitPrice, category = c.category,
        }
        names[#names + 1] = c.displayName
        if i == 1 and c.dealTag == "shortage" then adKind = "radio_shortage"
        elseif i == 1 and c.dealTag == "clearance" then adKind = "radio_clearance" end
    end
    if type(record.fluidReserves) == "table" and #names < 3 then
        if (tonumber(record.fluidReserves.Petrol) or 0) >= 2 then
            names[#names + 1] = "spare petrol"
        elseif (tonumber(record.fluidReserves.Water) or 0) >= 2 then
            names[#names + 1] = "clean water"
        end
    end

    local itemsText = table.concat(names, ", ")
    local place = Pitch.ResolvePlaceLabel(record)
    local wantedText = Pitch.ResolveBuybackHook(record)
    if adKind == "radio_broadcast" and wantedText then adKind = "radio_wanted" end

    local salt = traderID .. ":ad:" .. tostring(seqNum or 1)
    local tokens = { ["ad.items"] = itemsText, ["ad.place"] = place, ["ad.wanted"] = wantedText or "useful salvage" }
    local ctx = type(options.context) == "table" and options.context or nil
    local radioLine = Pitch.SelectAdLine(adKind, ctx, tokens,
        "Open trade channel near " .. place .. " - packing " .. itemsText .. ". Hail if you're buying or swapping.", salt .. ":r")
    local barkLine = Pitch.SelectAdLine("street_bark", ctx, tokens,
        "Fresh stock on the table: " .. itemsText .. " - step over if you want to deal!", salt .. ":b")
    local dealsLine = Pitch.SelectAdLine("deals_pitch", ctx, tokens,
        "Featured gear in my pack right now: " .. itemsText .. ".", salt .. ":d")
    local headline = "Hauling " .. itemsText .. " (" .. place .. ")"
    local actorID = tostring((record.ca and record.ca.actorID) or record.l or record.p or traderID)
    local freqKhz = DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
        and DTCommon.RadioOS.GetFrequencyKhz(traderID) or nil

    return {
        traderID = traderID, actorID = actorID, kind = adKind,
        headline = headline, radioLine = radioLine, barkLine = barkLine, dealsLine = dealsLine,
        featuredItem = featured[1], featuredItems = featured,
        itemsText = itemsText, wantedText = wantedText, locationLabel = place,
        freqKhz = freqKhz, atHours = nowHours,
    }
end

return Pitch
