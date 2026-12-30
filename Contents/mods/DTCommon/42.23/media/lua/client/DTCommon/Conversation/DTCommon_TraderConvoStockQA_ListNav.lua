-- Multi-turn WorkingMemory list pagination, in-list refinement, category pivot,
-- and graceful recommendation decline handler for DTCommon.TraderConvoStockQA.
-- Kahlua2-safe Lua 5.1; <= 210 LOC.

DTCommon = DTCommon or {}

local ListNav = {}

local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"
local Buying = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Buying"
local Recommend = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Recommend"
local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local SurfaceLexicon = require "PsychopatzCore/ConvoEngine/SurfaceLexicon"
local WM = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory"

local function isRadioMode(ctx)
    if type(ctx) ~= "table" then return false end
    local m = string.lower(tostring(ctx.conversationMode or ctx.mode or ctx.channel or ctx.channelMedium or ""))
    return m == "radio" or m == "remote"
end

local function selectLine(topic, ctx, tokens, fallback, salt)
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

local function titleCaseFirst(s)
    local str = tostring(s or "")
    if str == "" then return "" end
    return string.upper(string.sub(str, 1, 1)) .. string.sub(str, 2)
end

function ListNav.ContinueActiveList(traderID, rawText, context, ir, fallbackAnswerFn)
    local wm = type(context) == "table" and type(context.workingMemory) == "table" and context.workingMemory or nil
    local al = wm and type(WM.GetActiveList) == "function" and WM.GetActiveList(wm) or nil
    local salt = tostring(traderID or "dt") .. ":more:" .. tostring(wm and wm.turnCount or 0)

    -- 1. Graceful decline of an out-of-stock recommendation ("nah, only looking for apples")
    if type(ir) == "table" and ir.declineRecommend == true and al and al.requestedQuery then
        local req = tostring(al.requestedQuery)
        local ref = al.referral or Buying.BuildRealReferral(al.category, nil, nil)
        if type(WM.ClearActiveList) == "function" then WM.ClearActiveList(wm) end
        if type(WM.SetTradeFocus) == "function" then
            WM.SetTradeFocus(wm, { displayName = req, category = al.category, inStock = false })
        end
        local line = selectLine("recommend_decline", context, {
            ["market.query"] = req, ["market.referral"] = ref,
        }, "Fair enough - " .. ref .. " Want me to keep an eye out for " .. req .. "?", salt)
        return {
            text = line,
            branch = "RECOMMEND_DECLINED",
            chips = {
                {
                    id = "ctx_ask_source",
                    label = "Ask to Source " .. titleCaseFirst(Match.HumanizeItemName(req)),
                    utterance = "Keep an eye out for " .. req,
                    topic = "sourcing_request",
                    variant = "primary",
                },
            },
        }
    end

    -- 2. Explicit category pivot inside continuation ("what else in tools?", "more weapons?")
    local _, words = Match.ExtractSubject(rawText)
    local pivotSlot = (#words > 0) and Match.ResolveCommerceSlot(words, rawText) or nil
    if pivotSlot and (not al or (pivotSlot.cat and al.category and pivotSlot.cat ~= al.category)) then
        if type(fallbackAnswerFn) == "function" then
            local txt, meta, chips = fallbackAnswerFn(traderID, rawText, context)
            return { text = txt, branch = "STOCK_QUERY_RECEIVED", itemMeta = meta, chips = chips }
        end
    end

    -- No active list in memory -> run fresh stock browse
    if not al then
        if type(fallbackAnswerFn) == "function" then
            local txt, meta, chips = fallbackAnswerFn(traderID, nil, context)
            return { text = txt, branch = "STOCK_QUERY_RECEIVED", itemMeta = meta, chips = chips }
        end
        return { text = "Open trade and I'll lay out what I'm hauling.", branch = "STOCK_MORE_EMPTY" }
    end

    -- 3. In-list refinement ("anything cheaper?", "anything non-perishable?")
    local refine = type(ir) == "table" and ir.listRefine or nil
    if refine and type(al.items) == "table" and #al.items > 0 then
        local filtered = {}
        for i = 1, #al.items do
            local it = al.items[i]
            if refine == "non_perishable" then
                if it.isPerishable ~= true then filtered[#filtered + 1] = it end
            elseif refine == "perishable" then
                if it.isPerishable == true then filtered[#filtered + 1] = it end
            else
                filtered[#filtered + 1] = it
            end
        end
        if #filtered == 0 then
            return {
                text = "Nothing matching that in this batch - want to see the rest of my pack?",
                branch = "STOCK_MORE_REFINED_EMPTY",
                chips = { { id = "ctx_browse_all", label = "Show full stock", utterance = "What do you got?", topic = "stock_query", variant = "primary" } },
            }
        end
        if refine == "cheapest" or refine == "best" then
            Match.SortByComparator(filtered, refine)
        end
        al.items = filtered
        al.offset = 0
        al.total = #filtered
    end

    -- 4. Advance next page from bounded WorkingMemory cursor
    local page, remaining, isLast = WM.AdvanceActiveList(wm, al.pageSize or 4)
    if #page == 0 then
        local otherHint = nil
        if al.category then
            local allRows = Match.CollectStockRows(traderID, context)
            local catLabels = Recommend.CATEGORY_GROUP_LABELS or {}
            local otherCats, seen = {}, {}
            for i = 1, #allRows do
                local c = allRows[i].category
                if c and c ~= al.category and not seen[c] then
                    seen[c] = true
                    otherCats[#otherCats + 1] = catLabels[c] or string.lower(c)
                    if #otherCats >= 3 then break end
                end
            end
            if #otherCats > 0 then
                otherHint = "That's all the " .. tostring(al.label or "items") .. " I'm hauling - I've still got "
                    .. table.concat(otherCats, ", ") .. " if you want a look."
            end
        end
        WM.ClearActiveList(wm)
        if otherHint then
            return {
                text = otherHint,
                branch = "STOCK_LIST_EXHAUSTED",
                chips = { { id = "ctx_browse_all", label = "Show full stock", utterance = "What do you got?", topic = "stock_query", variant = "primary" } },
            }
        end
        local doneLine = selectLine("list_exhausted", context, {}, "That's the whole pack - nothing else left to show.", salt)
        return { text = doneLine, branch = "STOCK_LIST_EXHAUSTED" }
    end

    local shown = {}
    for i = 1, #page do
        shown[i] = page[i].chip or Match.FormatSpokenChip(page[i].displayName, page[i].qty, page[i].unitPrice)
    end
    local firstItem = page[1]
    if firstItem and type(WM.SetTradeFocus) == "function" then
        WM.SetTradeFocus(wm, firstItem)
    end
    local listStr = table.concat(shown, ", ") .. Recommend.FormatRemainingTail(remaining, al.kind == "category" and al.label or nil)
    local line
    if refine == "cheapest" then
        line = "Cheapest in this batch: " .. listStr .. "."
    elseif refine == "non_perishable" then
        line = "Shelf-stable options from that lot: " .. listStr .. "."
    elseif refine == "perishable" then
        line = "Fresh stock from that lot: " .. listStr .. "."
    else
        local topic = isLast and "list_end" or "list_more"
        local fallback = isLast and ("That's the last of it - " .. listStr .. ".") or ("Also carrying " .. listStr .. ".")
        line = selectLine(topic, context, { ["market.items"] = listStr }, fallback, salt)
    end

    local chips = {}
    local moreChip = Recommend.BuildMoreChip(remaining)
    if moreChip then chips[#chips + 1] = moreChip end
    if isRadioMode(context) and firstItem then
        chips[#chips + 1] = {
            id = "ctx_hold_head_way", label = "Hold & Head My Way",
            utterance = "Hold " .. tostring(firstItem.displayName) .. " and head my way",
            topic = "radio_hold", variant = "warning",
        }
    else
        chips[#chips + 1] = {
            id = "ctx_open_trade", label = "Open Trade",
            utterance = "Let's trade.", topic = "trade", variant = "warning",
        }
    end
    return {
        text = line,
        branch = isLast and "STOCK_LIST_END" or "STOCK_LIST_MORE",
        itemMeta = firstItem,
        chips = #chips > 0 and chips or nil,
    }
end

return ListNav
