-- DynamicTrading vertical slice: trade, stock query, buying policy, haggle, and guard referral.
-- Shared/client-safe: handlers resolve DTCommon runtime modules lazily at dispatch time.
-- Kahlua2-safe Lua 5.1.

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
    -- Self-referral guard: a bound merchant must NEVER tell the player "I'm just a guard, talk to <self>."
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
    local ok, loaded = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    return (ok and type(loaded) == "table") and loaded or nil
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
        local okH, loadedH = pcall(require, "DTCommon/DTCommon_HaggleService")
        if okH and type(loadedH) == "table" then haggleSvc = loadedH end
    end
    if not haggleSvc or type(haggleSvc.Attempt) ~= "function" then
        return { text = "Prices are firm right now.", branch = "HAGGLE_UNAVAILABLE", portraitAnimation = "no" }
    end

    -- Unified path: when TradeWindow is open for this trader, route straight
    -- through the single server-authoritative HaggleDealOffer / AcceptCounter command.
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
            -- Never burn patience when the counter is empty!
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

    -- Non-window / headless conversation fallback (never leaks raw system counters)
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
        local okC, ct = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
        if okC and type(ct) == "table" and type(ct.OfferQuirkFavorIfEligible) == "function" then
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
            "Let's trade.",
            "Trade",
            "Barter",
            "Buy",
            "Sell",
            "Shop",
            "Goods",
            "Wares",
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
            return {
                text = text,
                branch = "TRADE_REQUESTED",
                action = DTCommon.TRADE_ACTION_ID or "DT.trade",
            }
        end,
    })

    TopicRegistry.Register({
        id = "dt.stock_query",
        owner = OWNER,
        intent = "QUESTION",
        topic = "stock_query",
        factClass = "stock_query",
        branch = "STOCK_QUERY_RECEIVED",
        priority = P.DOMAIN + 5,
        keywords = { "stock", "sell", "goods", "inventory", "got" },
        utterances = {
            "What do you got?",
            "What you got?",
            "What have you got?",
            "What are you selling?",
            "You selling anything?",
            "Selling anything",
            "Looking to buy something",
            "I'm looking to buy something",
            "I want to buy something",
            "Want to buy something",
            "What do you sell?",
            "What items do you sell?",
            "What kind of stuff do you sell?",
            "Got anything in stock?",
            "What are you carrying?",
            "List what you got",
            "Do you sell bandages?",
            "Do you have seafood?",
            "Do you have cans of food?",
            "Got any fresh meat?",
            "Do you carry carpentry tools?",
            "Got any car parts?",
            "Got any electronics?",
            "Got any literature?",
            "Do you have containers?",
            "Got any liquids?",
            "Got any fishing gear?",
            "Need a sledgehammer",
            "What's your cheapest gun?",
            "What's your best melee weapon?",
            "Got a better backpack?",
            "Got any food besides canned beans?",
            "Do you sell",
            "Do you have",
            "Do you have any",
            "Have any",
            "Got any",
            "Got any meds or ammo?",
            "Got any supplies?",
            "Got any food or water?",
            "Got bandages, nails, and a hammer?",
            "Got pies, hand shovels, and a sledgehammer?",
            "Got any gear?",
            "What do you have for sale?",
            "What food do you have",
            "What meds do you have",
            "What weapons do you have",
            "What tools do you have",
            "What's in stock?",
            "In stock",
            "Show me your stock",
            "Your stock",
            "Your inventory",
            "Inventory",
            "Supplies for sale",
        },
        prefixUtterances = {
            "Do you have",
            "Do you have any",
            "Have any",
            "Got any",
            "Got some",
            "Got ",
            "Do you sell",
            "Are you selling",
            "You selling",
            "Selling any",
            "Carry any",
            "Carrying any",
            "What items",
            "Need a",
            "Need some",
            "Looking for",
            "Cheapest",
            "Best",
            "Any food",
            "Any medical",
            "Any ammo",
            "Any weapons",
            "Any tools",
            "Any drinks",
            "Any gear",
            "Any supplies",
        },
        choice = { id = "stock_query", label = "What do you got?", order = 50 },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            if Topics and type(Topics.SummarizeTraderStock) == "function" then
                local text, meta, chips = Topics.SummarizeTraderStock(ctx.traderID, ir and ir.rawText, ctx)
                return { text = text, branch = "STOCK_QUERY_RECEIVED", itemMeta = meta, chips = chips }
            end
            return "I've got a few supplies packed."
        end,
    })

    TopicRegistry.Register({
        id = "dt.stock_more",
        owner = OWNER,
        intent = "QUESTION",
        topic = "stock_more",
        factClass = "stock_more",
        branch = "STOCK_LIST_MORE",
        priority = P.DOMAIN + 6,
        keywords = { "more", "else", "rest", "other", "next" },
        utterances = {
            "What else do you have?",
            "What else you got?",
            "What else are you selling?",
            "Show me the rest",
            "List the rest",
            "What are the other ones?",
            "What else is in your pack?",
            "Got anything else?",
            "What more?",
            "What else?",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.ContinueActiveList) == "function" then
                return qa.ContinueActiveList(ctx.traderID, ir and ir.rawText, ctx, ir)
            end
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            if Topics and type(Topics.SummarizeTraderStock) == "function" then
                local text, meta, chips = Topics.SummarizeTraderStock(ctx.traderID, nil, ctx)
                return { text = text, branch = "STOCK_QUERY_RECEIVED", itemMeta = meta, chips = chips }
            end
            return "Open trade and I'll show you the rest of my pack."
        end,
    })

    TopicRegistry.Register({
        id = "dt.buying_policy",
        owner = OWNER,
        intent = "QUESTION",
        topic = "buying_policy",
        factClass = "buying_policy",
        branch = "BUYING_POLICY_RECEIVED",
        priority = P.DOMAIN + 4,
        parentHub = "dt.hub.trade_intel",
        keywords = { "buy", "buying", "want", "accept" },
        utterances = {
            "What are you buying?",
            "Are you buying",
            "Will you buy",
            "Do you buy",
            "What do you buy?",
            "What are you looking to buy?",
            "What do you want to buy?",
            "What do you need?",
            "Buying policy",
            "What will you buy?",
            "What do you take?",
            "Accepting",
        },
        prefixUtterances = {
            "Will you buy",
            "Do you buy",
            "Are you buying",
            "Would you buy",
            "Buy",
            "Buying",
            "Will you take",
            "Do you take",
            "Can I sell you",
            "Can I sell",
            "Sell",
            "Sell you",
            "Interested in",
            "I have",
            "I got",
            "I've got",
            "I meant",
            "I meant I have",
            "I meant I got",
        },
        choice = { id = "dt.trader.buying_policy", label = "What are you buying?", order = 10, parentHub = "dt.hub.trade_intel" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            if Topics and type(Topics.BuyingPolicyResponse) == "function" then
                local text, meta = Topics.BuyingPolicyResponse(ctx.traderID, ctx, ir and ir.rawText)
                return { text = text, branch = "BUYING_POLICY_RECEIVED", itemMeta = meta }
            end
            return "Mostly looking for useful supplies."
        end,
    })

    TopicRegistry.Register({
        id = "dt.item_price_check",
        owner = OWNER,
        intent = "QUESTION",
        topic = "item_price_check",
        factClass = "item_price_check",
        branch = "ITEM_PRICE_QUOTE",
        priority = P.DOMAIN + 6,
        keywords = { "much", "price", "cost", "charge", "liter" },
        utterances = {
            "How much for a shotgun?",
            "How much for all 4?",
            "How much for all of them?",
            "What's the price of bandages?",
            "How much are shotgun shells?",
            "How much per liter for petrol?",
            "How many left?",
            "How many bandages left?",
        },
        prefixUtterances = {
            "How much for",
            "How much is",
            "How much are",
            "Price of",
            "What's the price of",
            "What do you charge for",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.QuoteItemOrFluid) == "function" then
                return qa.QuoteItemOrFluid(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Open trade and I'll give you exact numbers on the counter."
        end,
    })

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
        prefixUtterances = {
            "Refill",
            "Top off",
            "Fill up",
            "Pour",
        },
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
        prefixUtterances = {
            "Swap",
            "Trade my",
            "Will you trade",
            "What in my bag",
            "What will even",
        },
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
            "Give me a discount",
            "Can I get a discount",
            "Give me a better deal",
            "Give me a deal",
            "Haggle",
            "Discount",
            "Ask for a small discount",
            "Small discount",
            "Push for a better deal",
            "Better deal",
            "Demand a steep cut",
            "Steep cut",
            "Cheaper",
            "Lower price",
            "Lower the price",
            "Cut me a deal",
            "Bargain",
            "Negotiate",
            "How about $80",
            "Can you knock 10% off",
            "Make it cheaper",
            "Sounds fair",
            "Deal",
        },
        prefixUtterances = {
            "How about",
            "Make it",
            "Can you knock",
            "Knock",
            "I'll pay",
        },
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
            "I'll take two pies",
            "Give me all 5 pies",
            "I'll buy 3 bandages",
            "Grab me two of those",
            "Sell you my 3 cans of beans",
            "I'll take a couple of pies",
        },
        prefixUtterances = {
            "I'll take",
            "Ill take",
            "Give me all",
            "I'll buy",
            "Buy me",
            "Sell you my",
            "Sell my",
        },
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

    TopicRegistry.Register({
        id = "dt.item_condition_check",
        owner = OWNER,
        intent = "QUESTION",
        topic = "item_condition_check",
        factClass = "item_condition_check",
        branch = "CONDITION_PRISTINE",
        priority = P.DOMAIN + 6,
        keywords = { "fresh", "spoiled", "condition", "worn", "beat", "cooler", "shape" },
        utterances = {
            "Are those pies still fresh?",
            "How beat up is that axe?",
            "What's the condition on that shotgun?",
            "Is your food still fresh?",
            "Do you have a cooler on your rig?",
            "Got cold storage for perishables?",
        },
        prefixUtterances = {
            "Are those",
            "How beat up",
            "What's the condition",
            "Is that",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.InspectConditionOrFreshness) == "function" then
                return qa.InspectConditionOrFreshness(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Everything in my pack is checked before I haul it."
        end,
    })
end
