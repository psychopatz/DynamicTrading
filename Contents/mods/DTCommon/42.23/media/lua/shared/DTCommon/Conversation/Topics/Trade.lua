-- Owner: DTCommon.Conversation.Topics.Trade
-- Responsibility: Active trade, haggle, barter, fluid refill, quick-trade, and guard referral topic registrations hub.
-- Public API: Returns function(TopicRegistry) registering active trade topics and delegating read-only queries to Trade_Queries.lua.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local TradeQueries = require "DTCommon/Conversation/Topics/Trade_Queries"

local OWNER = "DynamicTrading"

local function guardReferral(ctx)
    local Referral = DTCommon and DTCommon.TraderReferral
    local Context = DTCommon and DTCommon.TraderConvoContext
    local mode = tostring((type(ctx) == "table" and (ctx.conversationMode or ctx.mode)) or "")
    local action = (mode == "radio") and "DT.radio_handoff_merchant" or nil
    if not Referral or not Context then
        return { text = "Talk to our merchant if you want to trade.", branch = "GUARD_REFERRAL", action = action }
    end
    local rec = Context.RecordFor(ctx.traderID)
    if rec and type(Context.IsBoundMerchantActor) == "function"
        and Context.IsBoundMerchantActor(rec, ctx.actorID)
    then
        local Topics = DTCommon and DTCommon.TraderConvoTopics
        local stockText = Topics and type(Topics.SummarizeTraderStock) == "function"
            and Topics.SummarizeTraderStock(ctx.traderID, nil, ctx)
            or "I handle the trading myself - let me know what you're looking for."
        return { text = stockText, branch = "STOCK_QUERY_RECEIVED" }
    end
    local ref = Referral.PerformGuardToMerchantReferral(ctx, rec, ctx.actorID, {
        provider = ctx.provider,
        relationship = ctx.relationship,
        resolveActor = Context.ResolveActorReference,
    })
    return { text = ref and ref.text or "Talk to our merchant.", branch = "GUARD_REFERRAL", action = action }
end

local function formatHaggleText(result, rel, seed)
    local Lines = DTCommon and DTCommon.TraderDialogueLines or nil
    if Lines and type(Lines.FormatHaggleReply) == "function" then
        return Lines.FormatHaggleReply(result, rel, seed)
    end
    local outcome = tostring(result and result.outcome or "rejected")
    if outcome == "empty_counter" then
        return "Put something on the table first, then we'll talk numbers."
    elseif outcome == "radio_blocked" then
        return "Wait till we're face to face before trying to talk me down."
    elseif outcome == "accepted" or outcome == "counter_accepted" then
        local pct = math.max(1, math.floor((tonumber(result.discount or result.appliedDiscount) or 0.08) * 100 + 0.5))
        return string.format("Alright, %d%% better on this deal.", pct)
    elseif outcome == "counter" then
        local cpct = math.max(1, math.floor((tonumber(result.counterDiscount) or 0.05) * 100 + 0.5))
        return string.format("Too steep. Meet me at %d%% and we've got a deal.", cpct)
    elseif outcome == "walked_away" or outcome == "locked" then
        return "Enough. Prices are final for today."
    end
    return "Can't budge on that. Try a fairer ask or throw in something I'm looking for."
end

local function stockQA()
    local mod = DTCommon and DTCommon.TraderConvoStockQA or nil
    if mod then return mod end
    local loaded = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    return (type(loaded) == "table") and loaded or nil
end

local function handleHaggle(ctx, ir)
    local mode = tostring(ctx.conversationMode or ctx.mode or "radio")
    local rel = type(ctx.relationship) == "table" and ctx.relationship or nil
    local seed = tostring(ctx.traderID or ctx.actorID or "haggle")
    if mode == "radio" then
        return {
            text = formatHaggleText({ outcome = "radio_blocked" }, rel, seed .. ":radio"),
            branch = "HAGGLE_RADIO_BLOCKED",
            portraitAnimation = "shrug",
        }
    end
    local haggleSvc = rawget(DTCommon, "Haggle")
    if not haggleSvc then
        local loadedH = require "DTCommon/DTCommon_HaggleService"
        if type(loadedH) == "table" then haggleSvc = loadedH end
    end
    if not haggleSvc or type(haggleSvc.Attempt) ~= "function" then
        return { text = "Prices are firm right now.", branch = "HAGGLE_UNAVAILABLE", portraitAnimation = "no" }
    end

    local rawText = tostring(ir and ir.rawText or "")
    local tradeWin = PsychopatzCore and PsychopatzCore.UI and PsychopatzCore.UI.TradeWindow
        and PsychopatzCore.UI.TradeWindow.instance or nil
    local matchesWindow = tradeWin and tradeWin.transferEndpoint
        and tostring(tradeWin.transferEndpoint.id or "") == tostring(ctx.traderID or "")
    local dtClient = DTCommon and DTCommon.Client or nil

    if matchesWindow then
        local totals = type(tradeWin.getTradeTotals) == "function" and tradeWin:getTradeTotals() or nil
        local hasItems = totals and ((tonumber(totals.buyQuantity) or 0) + (tonumber(totals.sellQuantity) or 0)) > 0
        if not hasItems then
            return {
                text = formatHaggleText({ outcome = "empty_counter" }, rel, seed .. ":empty"),
                branch = "HAGGLE_EMPTY_COUNTER",
                portraitAnimation = "shrug",
            }
        end
        local hs = type(tradeWin.haggleState) == "table" and tradeWin.haggleState or {}
        local hasCounter = (tonumber(hs.counterDiscount) or 0) > 0
        local parsed = type(haggleSvc.ParseChatOffer) == "function"
            and haggleSvc.ParseChatOffer(rawText, totals, hasCounter)
            or { kind = "offer", discount = 0.08 }

        if parsed.kind == "barter_gap" then
            local qa = stockQA()
            if qa and type(qa.EvaluateBarterSwap) == "function" then
                return qa.EvaluateBarterSwap(ctx.traderID, rawText, ctx)
            end
        elseif parsed.kind == "fluid_refill" then
            local qa = stockQA()
            if qa and type(qa.QuoteItemOrFluid) == "function" then
                return qa.QuoteItemOrFluid(ctx.traderID, rawText, ctx)
            end
        elseif dtClient and parsed.kind == "accept_counter" and type(dtClient.AcceptHaggleCounter) == "function" then
            if dtClient.AcceptHaggleCounter(ctx.traderID) == true then
                return { text = nil, branch = "HAGGLE_COUNTER_DISPATCHED" }
            end
        elseif dtClient and type(dtClient.SubmitHaggleOffer) == "function" then
            local lev = type(haggleSvc.CollectBasketLeverage) == "function"
                and haggleSvc.CollectBasketLeverage(tradeWin) or {}
            local okSent = dtClient.SubmitHaggleOffer(ctx.traderID, {
                requestedDiscount = parsed.discount or 0.08,
                buyTotal = totals.buyTotal,
                sellTotal = totals.sellTotal,
                netTotal = totals.netTotal,
                grossTotal = totals.grossTotal,
                wantedSellCount = lev.wantedSellCount,
                specialtySellCount = lev.specialtySellCount,
                wantedItemName = lev.wantedItemName,
                marketPressure = lev.marketPressure,
                argumentTag = parsed.argumentTag,
                conditionPushback = parsed.conditionPushback == true,
                wantedArgument = parsed.wantedArgument == true,
                bulkArgument = parsed.bulkArgument == true,
            })
            if okSent == true then
                return { text = nil, branch = "HAGGLE_DISPATCHED" }
            end
        end
    end

    local parsed = type(haggleSvc.ParseChatOffer) == "function"
        and haggleSvc.ParseChatOffer(rawText, nil, false)
        or { kind = "offer", discount = 0.08 }
    if parsed.kind == "barter_gap" then
        local qa = stockQA()
        if qa and type(qa.EvaluateBarterSwap) == "function" then
            return qa.EvaluateBarterSwap(ctx.traderID, rawText, ctx)
        end
    elseif parsed.kind == "fluid_refill" then
        local qa = stockQA()
        if qa and type(qa.QuoteItemOrFluid) == "function" then
            return qa.QuoteItemOrFluid(ctx.traderID, rawText, ctx)
        end
    end
    local Context = DTCommon and DTCommon.TraderConvoContext
    local rec = Context and Context.RecordFor(ctx.traderID) or nil
    local traderTraits = (rec and (rec.traits or (rec.ca and rec.ca.traits))) or nil
    local res = haggleSvc.Attempt({
        traderID = ctx.traderID,
        traderActor = (type(ctx.actor) == "table" and ctx.actor) or (rec and rec.ca) or nil,
        playerKey = ctx.playerKey or "player:local",
        requestedDiscount = parsed.discount or 0.08,
        traderTraits = traderTraits,
        relationship = rel,
        settlementID = rec and rec.ca and rec.ca.currentSettlementID or nil,
        argumentTag = parsed.argumentTag,
        wantedArgument = parsed.wantedArgument == true,
        bulkArgument = parsed.bulkArgument == true,
        conditionPushback = parsed.conditionPushback == true,
    })
    if not res then
        return { text = formatHaggleText({ outcome = "rejected" }, rel, seed), branch = "HAGGLE_REJECTED", portraitAnimation = "no" }
    end
    local replyTxt = formatHaggleText(res, rel, seed .. ":" .. tostring(res.outcome))
    if res.outcome == "rejected" or res.outcome == "counter" then
        local ct = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
        if type(ct) == "table" and type(ct.OfferQuirkFavorIfEligible) == "function" then
            local prom, favorLine = ct.OfferQuirkFavorIfEligible(ctx.traderID, ctx, "discount")
            if prom and type(favorLine) == "string" and favorLine ~= "" then
                replyTxt = replyTxt .. " " .. favorLine
            end
        end
    end
    local branchMap = {
        accepted = "HAGGLE_ACCEPTED",
        counter = "HAGGLE_COUNTER",
        walked_away = "HAGGLE_WALKAWAY",
        locked = "HAGGLE_LOCKED",
    }
    local animMap = {
        accepted = "thumbsup",
        counter = "shrug",
        walked_away = "thumbsdown",
        locked = "no",
    }
    return {
        text = replyTxt,
        branch = branchMap[res.outcome] or "HAGGLE_REJECTED",
        portraitAnimation = animMap[res.outcome] or "no",
    }
end

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100, OVERRIDE = 115 }
    TopicRegistry.Register({
        id = "dt.guard_referral",
        owner = OWNER,
        intent = "QUESTION",
        topic = "guard_referral",
        branch = "GUARD_REFERRAL",
        suggest = false,
        handler = guardReferral,
    })

    TopicRegistry.Register({
        id = "dt.trade",
        owner = OWNER,
        intent = "TRADE",
        speechAct = "TRADE",
        topic = "trade",
        priority = P.DOMAIN,
        patternCapabilities = { DTCommon.TRADE_CAPABILITY or "DT.trade" },
        keywords = { "trade", "barter", "shop", "wares" },
        utterances = {
            "Let's trade.", "Trade", "Barter", "Buy", "Sell", "Shop", "Goods", "Wares",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local Lines = DTCommon and DTCommon.TraderDialogueLines
            local role = string.lower(tostring(ctx.traderRole or ctx.role or "merchant"))
            local mode = tostring(ctx.conversationMode or ctx.mode or "radio")
            local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
            local pers = type(ctx.personality) == "table" and ctx.personality or {}
            local text = Lines and Lines.TradeReply(role, mode, rel, pers, ctx.actorID, ctx.signalInfo)
                or "Sure, take a look at what I've got."
            if mode == "radio" then
                return { text = text, branch = "TRADE_RADIO_REDIRECT" }
            end
            return { text = text, branch = "TRADE_REQUESTED", action = DTCommon.TRADE_ACTION_ID or "DT.trade" }
        end,
    })

    TradeQueries.Register(TopicRegistry, stockQA, OWNER)

    TopicRegistry.Register({
        id = "dt.fluid_refill",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "fluid_refill",
        factClass = "fluid_refill",
        branch = "FLUID_QUOTE_RECEIVED",
        priority = P.DOMAIN + 5,
        keywords = { "refill", "top", "pour", "petrol", "canteen", "jerrycan" },
        utterances = {
            "Can you refill my gas can?",
            "Top off my canteen with water",
            "Fill up my jerrycan with petrol",
            "Can you refill water?",
            "Got any fuel reserve to pour?",
        },
        prefixUtterances = { "Refill", "Top off", "Fill up", "Pour" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.QuoteItemOrFluid) == "function" then
                return qa.QuoteItemOrFluid(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Bring a clean container to the counter and I'll check my reserve tank."
        end,
    })

    TopicRegistry.Register({
        id = "dt.barter_swap_check",
        owner = OWNER,
        intent = "QUESTION",
        topic = "barter_swap_check",
        factClass = "barter_swap_check",
        branch = "BARTER_SWAP_QUOTED",
        priority = P.DOMAIN + 5,
        keywords = { "swap", "barter", "bag", "even", "difference" },
        utterances = {
            "Will you trade those shells for canned food?",
            "What in my bag pays best?",
            "What will even this out?",
            "Swap my axe for bandages",
            "Anything in my pack worth swapping?",
        },
        prefixUtterances = { "Swap", "Trade my", "Will you trade", "What in my bag", "What will even" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.EvaluateBarterSwap) == "function" then
                return qa.EvaluateBarterSwap(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Bring what you're offering to the counter and we'll work out straight barter."
        end,
    })

    TopicRegistry.Register({
        id = "dt.haggle",
        owner = OWNER,
        intent = "REQUEST",
        topic = "haggle",
        factClass = "haggle",
        priority = P.OVERRIDE,
        keywords = { "discount", "haggle", "bargain", "deal", "cheaper", "bucks", "dollars" },
        utterances = {
            "Give me a discount", "Can I get a discount", "Give me a better deal", "Give me a deal",
            "Haggle", "Discount", "Ask for a small discount", "Small discount",
            "Push for a better deal", "Better deal", "Demand a steep cut", "Steep cut",
            "Cheaper", "Lower price", "Lower the price", "Cut me a deal",
            "Bargain", "Negotiate", "How about $80", "Can you knock 10% off",
            "Make it cheaper", "Sounds fair", "Deal",
        },
        prefixUtterances = { "How about", "Make it", "Can you knock", "Knock", "I'll pay" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = handleHaggle,
    })

    TopicRegistry.Register({
        id = "dt.quick_trade_request",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "quick_trade_request",
        factClass = "quick_trade_request",
        branch = "QUICK_TRADE_QUOTE_CONFIRM",
        priority = P.DOMAIN + 7,
        keywords = { "take", "buy", "grab", "give", "sell", "all" },
        utterances = {
            "I'll take two pies", "Give me all 5 pies", "I'll buy 3 bandages",
            "Grab me two of those", "Sell you my 3 cans of beans", "I'll take a couple of pies",
        },
        prefixUtterances = { "I'll take", "Ill take", "Give me all", "I'll buy", "Buy me", "Sell you my", "Sell my" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.RequestQuickTrade) == "function" then
                return qa.RequestQuickTrade(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Open trade and we'll square up on the counter."
        end,
    })

    TopicRegistry.Register({
        id = "dt.quick_trade_confirm",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "quick_trade_confirm",
        branch = "QUICK_TRADE_CONFIRMED",
        priority = P.OVERRIDE + 1,
        suggest = false,
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.ConfirmQuickTrade) == "function" then
                return qa.ConfirmQuickTrade(ctx.traderID, ctx, ir and ir.confirmQuickTrade == true)
            end
            return "Nothing pending on the counter right now."
        end,
    })
end
