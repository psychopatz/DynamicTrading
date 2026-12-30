-- Natural item/category stock Q&A facade, Core Autocomplete registration, and
-- proactive MixedInitiative commerce hooks for DynamicTrading (<= 305 LOC).
-- Cohesive slices: _Catalog.lua, _Match.lua, _Buying.lua, _Commerce.lua, _Intel.lua.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoStockQA = DTCommon.TraderConvoStockQA or {}

local StockQA = DTCommon.TraderConvoStockQA
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local Buying = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Buying"
local Commerce = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Commerce"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

pcall(require, "DTCommon/Dialogue/Social/trader_stock_qa")

StockQA.HumanizeItemName = Match.HumanizeItemName
StockQA.AnswerSpecificBuyingQuery = Buying.AnswerSpecificBuyingQuery
StockQA.ExplainPrice = Buying.ExplainPrice
StockQA.QuoteItemOrFluid = Commerce.QuoteItemOrFluid
StockQA.EvaluateBarterSwap = Commerce.EvaluateBarterSwap
StockQA.ScanArbitrageIntel = Commerce.ScanArbitrageIntel
StockQA.EvaluateFinancesAndCapacity = Commerce.EvaluateFinancesAndCapacity
StockQA.DescribeCrewExpertise = Commerce.DescribeCrewExpertise

local function isRadioMode(ctx)
    if type(ctx) ~= "table" then return false end
    local m = string.lower(tostring(ctx.conversationMode or ctx.mode or ctx.channel or ctx.channelMedium or ""))
    return m == "radio" or m == "remote"
end

local function writeTradeFocus(ctx, meta, cat)
    if type(ctx) == "table" and type(ctx.workingMemory) == "table" and type(WM.SetTradeFocus) == "function" then
        WM.SetTradeFocus(ctx.workingMemory, meta or (cat and { category = cat } or nil))
    end
end

local function selectStockQALine(topic, ctx, tokens, fallback, salt)
    local dCtx = type(ctx) == "table" and {
        topic = topic, voiceRegister = ctx.voiceRegister,
        feelingFamily = ctx.feelingFamily, feeling = ctx.feeling,
        bondClass = ctx.bondClass, isEstranged = ctx.isEstranged == true,
        channel = isRadioMode(ctx) and "radio" or "in_person",
    } or { topic = topic }
    if Dialogue and type(Dialogue.Select) == "function" and Dialogue.HasPool("dt.trader.stock_qa") then
        local line = Dialogue.Select("dt.trader.stock_qa", dCtx, tokens, salt)
        if type(line) == "string" and line ~= "" then return line end
    end
    if SurfaceLexicon and type(SurfaceLexicon.Expand) == "function" then
        return SurfaceLexicon.Expand(fallback, dCtx, tokens, { salt = salt })
    end
    return fallback
end

local function buildPostAnswerChips(ctx, meta, outOfStockLabel)
    local chips = {}
    if meta and meta.inStock ~= false then
        if isRadioMode(ctx) then
            chips[#chips + 1] = {
                id = "ctx_hold_head_way", label = "Hold & Head My Way",
                utterance = "Hold " .. tostring(meta.displayName) .. " and head my way",
                topic = "radio_hold", variant = "warning",
            }
        else
            chips[#chips + 1] = {
                id = "ctx_open_trade", label = "Open Trade",
                utterance = "Let's trade.", topic = "trade", variant = "warning",
            }
        end
        if (tonumber(meta.unitPrice) or 0) >= 35 then
            chips[#chips + 1] = {
                id = "ctx_why_expensive", label = "Why so expensive?",
                utterance = "Why is " .. tostring(meta.displayName) .. " so expensive?",
                topic = "price_explain", variant = "quiet",
            }
        end
    end
    if outOfStockLabel and outOfStockLabel ~= "" and #chips < 2 then
        chips[#chips + 1] = {
            id = "ctx_ask_source", label = "Ask to Source",
            utterance = "Keep an eye out for " .. tostring(outOfStockLabel),
            topic = "sourcing_request", variant = "primary",
        }
    end
    return #chips > 0 and chips or nil
end

local function answerSingleStockClause(traderID, queryText, context)
    local rec = Context.RecordFor(traderID)
    local stockRows = Match.CollectStockRows(traderID)
    local urgentNeed = Match.DetectUrgentNeed(queryText)
    local cleanQuery, exclText = Match.ExtractExclusion(queryText)
    local comparator = Match.DetectComparator(cleanQuery)
    local subject, words = Match.ExtractSubject(cleanQuery)
    local slot = Match.ResolveCommerceSlot(words, cleanQuery)
    if not slot and urgentNeed then
        slot = Match.ResolveCommerceSlot({ urgentNeed }, urgentNeed)
    end
    if #stockRows == 0 and not rec then
        if subject or slot then
            local lbl = (slot and slot.label) or subject
            if slot and slot.cat and not string.find(string.lower(lbl), string.lower(slot.cat), 1, true) then
                lbl = lbl .. " (" .. string.lower(slot.cat) .. " supplies)"
            end
            return "Let me check my packs for " .. lbl .. " - open trade and I'll show you what I've got left.", nil, nil
        end
        return "I've got a few supplies packed, come meet me if you want to look.", nil, nil
    end

    local gateway = Match.MarketSenseGateway()
    local exclWords = {}
    if exclText then
        local _, ew = Match.ExtractSubject(exclText)
        exclWords = ew
    end
    local exclSlot = exclText and Match.ResolveCommerceSlot(exclWords, exclText) or nil

    local fallbackCat, fallbackCatLabel = nil, nil
    if subject and not slot then
        local _, sampleEntry = Match.LookupCatalogSample(subject, words, gateway)
        if type(sampleEntry) == "table" and sampleEntry.category then
            fallbackCat = tostring(sampleEntry.category)
            fallbackCatLabel = string.lower(fallbackCat)
        end
    end

    local exactEntries, catEntries, allEntries, seen = {}, {}, {}, {}
    for _, item in ipairs(stockRows) do
        local rawType = tostring(item.fullType or "")
        local shortName = string.gsub(rawType, "^[^%.]+%.", "")
        if shortName ~= "" and not seen[shortName] then
            seen[shortName] = true
            local fact = (gateway and type(gateway.Get) == "function") and gateway.Get(rawType) or nil
            if not fact and (item.category or item.subcategory or item.primary or item.tags) then
                fact = {
                    category = item.category, subcategory = item.subcategory,
                    primary = item.primary, tags = item.tags, expandedTags = item.tags,
                }
            end
            local price = tonumber(item.unitPrice)
                or (type(fact) == "table" and tonumber(fact.price))
                or (gateway and type(gateway.GetPrice) == "function" and tonumber(gateway.GetPrice(rawType)))
                or nil
            local qty = math.max(1, math.floor(tonumber(item.qty) or 1))
            local humanName = Match.HumanizeItemName(item.name, rawType)
            local excluded = false
            if exclText then
                local slotExclHit = exclSlot and #exclWords <= 1 and Match.MatchesFilter(fact, exclSlot)
                    and (not exclSlot.itemHint or string.find(string.lower(humanName .. " " .. rawType), exclSlot.itemHint, 1, true))
                if slotExclHit or (#exclWords > 0 and Match.MatchesSubjectWords(exclWords, rawType, humanName, fact)) then
                    excluded = true
                end
            end
            if not excluded then
                local entry = {
                    side = "buy", fullType = rawType, displayName = humanName, qty = qty,
                    unitPrice = price and math.floor(price + 0.5) or nil,
                    category = fact and fact.category or item.category,
                    chip = Match.FormatSpokenChip(humanName, qty, price),
                    inStock = true,
                }
                allEntries[#allEntries + 1] = entry
                if subject or slot then
                    local slotHit = slot and fact and Match.MatchesFilter(fact, slot, rawType, humanName)
                        and not (slot.cat == "Tool" and fact and tostring(fact.subcategory or "") == "Kitchen")
                    if slotHit and slot.itemHint then
                        local hay = string.lower(humanName .. " " .. rawType)
                        if string.find(hay, slot.itemHint, 1, true) then
                            exactEntries[#exactEntries + 1] = entry
                        else
                            catEntries[#catEntries + 1] = entry
                        end
                    elseif slotHit then
                        exactEntries[#exactEntries + 1] = entry
                    elseif (not slot or (not slot.tag and not slot.anyTag and not slot.sub))
                        and subject and Match.MatchesSubjectWords(words, rawType, humanName, fact)
                    then
                        exactEntries[#exactEntries + 1] = entry
                    elseif slot and (slot.tag or slot.anyTag or slot.sub)
                        and (type(fact) ~= "table" or (not fact.primary and (type(fact.tags) ~= "table" or #fact.tags == 0) and (type(fact.expandedTags) ~= "table" or #fact.expandedTags == 0)))
                        and subject and Match.MatchesSubjectWords(words, rawType, humanName, nil)
                    then
                        exactEntries[#exactEntries + 1] = entry
                    elseif slot and slot.cat and (slot.tag or slot.anyTag or slot.sub)
                        and type(fact) == "table" and tostring(fact.category or "") == slot.cat
                    then
                        catEntries[#catEntries + 1] = entry
                    elseif fallbackCat and type(fact) == "table" and tostring(fact.category or "") == fallbackCat then
                        catEntries[#catEntries + 1] = entry
                    end
                end
            end
        end
    end

    if #allEntries == 0 then
        return "I'm running light right now - mostly just looking to buy.", nil, nil
    end

    local salt = tostring(traderID) .. ":" .. tostring(queryText or "browse")
    if subject or slot then
        if #exactEntries > 0 then
            Match.SortByComparator(exactEntries, comparator)
            local firstMeta = exactEntries[1]
            writeTradeFocus(context, firstMeta, firstMeta.category or (slot and slot.cat))
            local limit = comparator and 2 or 4
            local shown = {}
            for i = 1, math.min(limit, #exactEntries) do shown[i] = exactEntries[i].chip end
            local listStr = table.concat(shown, ", ") .. (#exactEntries > limit and ", plus a few more" or "")
            local chips = buildPostAnswerChips(context, firstMeta, nil)
            if comparator == "cheapest" then
                return "Cheapest I've got is " .. listStr .. ".", firstMeta, chips
            elseif comparator == "best" then
                return "Best I'm hauling is " .. listStr .. ".", firstMeta, chips
            elseif urgentNeed == "water" then
                return "You look parched - I've got " .. listStr .. " right here. Say the word if you want to grab one.", firstMeta, chips
            elseif urgentNeed == "food" then
                return "Rough stretch out there - I've got " .. listStr .. " ready to go if you need a bite.", firstMeta, chips
            elseif urgentNeed == "medical" then
                return "Hold still - I've got " .. listStr .. " on me right now. Want me to hand one over?", firstMeta, chips
            end
            local line = selectStockQALine("in_stock", context, { ["market.items"] = listStr }, "Yeah, I've got " .. listStr .. ".", salt)
            return line, firstMeta, chips
        end
        if #catEntries > 0 then
            Match.SortByComparator(catEntries, comparator)
            local firstCat = catEntries[1]
            writeTradeFocus(context, firstCat, firstCat.category or fallbackCat or (slot and slot.cat))
            local shown = {}
            for i = 1, math.min(3, #catEntries) do shown[i] = catEntries[i].chip end
            local qLabel = (slot and slot.label) or subject or "that"
            local line = selectStockQALine("close_match", context, {
                ["market.query"] = qLabel, ["market.items"] = table.concat(shown, ", "),
            }, "No " .. qLabel .. " on me right now - closest " .. tostring(fallbackCatLabel or "gear") .. " I've got is " .. table.concat(shown, ", ") .. ".", salt)
            return line, firstCat, buildPostAnswerChips(context, firstCat, qLabel)
        end
        local what = (slot and slot.label) or subject or "that"
        local refCat = (slot and slot.cat) or fallbackCat
        local refTag = slot and slot.tag or nil
        writeTradeFocus(context, { displayName = what, category = refCat, inStock = false }, refCat)
        local referral = Buying.BuildRealReferral(refCat, refTag, rec and rec.sp or nil)
        local chips = buildPostAnswerChips(context, nil, what)
        if urgentNeed then
            return "Wish I could help, but I'm fresh out of " .. what .. " right now - " .. referral, nil, chips
        end
        local line = selectStockQALine("out_of_stock", context, {
            ["market.query"] = what, ["market.referral"] = referral,
        }, "Fresh out of " .. what .. " right now - " .. referral, salt)
        return line, nil, chips
    end

    Match.SortByComparator(allEntries, comparator)
    local shown = {}
    for i = 1, math.min(4, #allEntries) do shown[i] = allEntries[i].chip end
    local listStr = table.concat(shown, ", ") .. (#allEntries > 4 and ", plus a few other things" or "")
    writeTradeFocus(context, allEntries[1], allEntries[1] and allEntries[1].category or nil)
    local line = selectStockQALine("browse", context, { ["market.items"] = listStr }, "Right now I'm hauling " .. listStr .. ".", salt)
    return line, allEntries[1], buildPostAnswerChips(context, allEntries[1], nil)
end

function StockQA.AnswerStockQuery(traderID, queryText, context)
    local clauses = Match.SplitConjunctionQueries(queryText)
    if #clauses <= 1 then
        return answerSingleStockClause(traderID, queryText, context)
    end
    local parts, firstMeta, firstChips = {}, nil, nil
    for i = 1, math.min(2, #clauses) do
        local text, meta, chips = answerSingleStockClause(traderID, clauses[i], context)
        if type(text) == "string" and text ~= "" then parts[#parts + 1] = text end
        if not firstMeta and meta then firstMeta = meta end
        if not firstChips and chips then firstChips = chips end
    end
    return table.concat(parts, " "), firstMeta, firstChips
end

-- Plug live trader stock into Core's reusable NLU Autocomplete provider
do
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if ac and type(ac.RegisterNpcInventoryProvider) == "function" then
        ac.RegisterNpcInventoryProvider("dtcommon.trader_stock", function(options)
            local ctx = type(options) == "table" and options.context or nil
            local traderID = (type(ctx) == "table" and (ctx.traderID or ctx.targetID))
                or (type(options) == "table" and options.traderID) or nil
            if not traderID or tostring(traderID) == "" then return nil end
            local rows = Match.CollectStockRows(tostring(traderID))
            if type(rows) ~= "table" or #rows == 0 then return nil end
            local out = {}
            for i = 1, #rows do
                local r = rows[i]
                local name = r and r.name
                if name and tostring(name) ~= "" then
                    out[#out + 1] = {
                        label = tostring(name),
                        fullType = r.fullType,
                        iconFullType = r.fullType,
                        category = r.category,
                        qty = r.qty,
                        unitPrice = r.unitPrice,
                    }
                end
            end
            return out
        end)
    end
end

-- Plug trader proactive commerce hooks (CaravanWealth + WantedOrders) into Core MixedInitiative
do
    local MI = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.MixedInitiative or nil
    if MI and type(MI.RegisterProvider) == "function" then
        MI.RegisterProvider("dt.commerce_proactive", {
            owner = "DynamicTrading",
            priority = 62,
            evaluate = function(wm, _, ctx)
                if type(ctx) ~= "table" or ctx.isTrader ~= true or not ctx.traderID then return nil end
                if wm.lastProactiveCommerceTag then return nil end
                local rec = Context.RecordFor(ctx.traderID)
                local wealthMod = rawget(DTCommon, "CaravanWealth")
                if rec and wealthMod and type(wealthMod.CarryBreakdown) == "function" then
                    local carry = wealthMod.CarryBreakdown(rec)
                    if carry and #(carry.wornBags or {}) == 0 then
                        wm.lastProactiveCommerceTag = "needs_bag"
                        return {
                            question = "By the way - if you've got a spare backpack or duffel, I'll pay strong for it to haul more stock.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    elseif carry and carry.coldStorage ~= true then
                        wm.lastProactiveCommerceTag = "needs_cooler"
                        return {
                            question = "Side note - if you ever run across a cooler, bring it my way so I can haul fresh food.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    end
                end
                local sid = ctx.settlementID or (rec and rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID))
                local wanted = sid and rawget(DTCommon, "WantedOrders") or nil
                if wanted and type(wanted.GenerateForSettlement) == "function" and type(wanted.FormatSummary) == "function" then
                    local wText = wanted.FormatSummary(wanted.GenerateForSettlement(sid, { limit = 1 }))
                    if type(wText) == "string" and wText ~= "" then
                        wm.lastProactiveCommerceTag = "wanted"
                        return {
                            question = "Heads up - folks here are paying extra for " .. wText .. " if you've got any to offload.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    end
                end
                return nil
            end,
        })
    end
end

return StockQA
