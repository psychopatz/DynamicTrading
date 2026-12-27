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
    local ref = Referral.PerformGuardToMerchantReferral(ctx, rec, ctx.actorID, {
        provider = ctx.provider,
        relationship = ctx.relationship,
        resolveActor = Context.ResolveActorReference,
    })
    return { text = ref and ref.text or "Talk to our merchant.", branch = "GUARD_REFERRAL", action = action }
end

local function handleHaggle(ctx, ir)
    local mode = tostring(ctx.conversationMode or ctx.mode or "radio")
    if mode == "radio" then
        return {
            text = "Let's talk prices when we meet face to face, not over the airwaves.",
            branch = "HAGGLE_RADIO_BLOCKED",
        }
    end
    local haggleSvc = rawget(DTCommon, "Haggle")
    if not haggleSvc then
        local okH, loadedH = pcall(require, "DTCommon/DTCommon_HaggleService")
        if okH and type(loadedH) == "table" then haggleSvc = loadedH end
    end
    if not haggleSvc or type(haggleSvc.Attempt) ~= "function" then
        return { text = "Prices are firm right now.", branch = "HAGGLE_UNAVAILABLE" }
    end
    local lowerRaw = string.lower(tostring(ir and ir.rawText or ""))
    local discount = 0.08
    if string.find(lowerRaw, "35", 1, true)
        or string.find(lowerRaw, "steep", 1, true)
        or string.find(lowerRaw, "demand", 1, true)
        or string.find(lowerRaw, "huge", 1, true)
    then
        discount = 0.35
    elseif string.find(lowerRaw, "20", 1, true)
        or string.find(lowerRaw, "better deal", 1, true)
        or string.find(lowerRaw, "lower", 1, true)
        or string.find(lowerRaw, "cheaper", 1, true)
        or string.find(lowerRaw, "bargain", 1, true)
    then
        discount = 0.20
    end
    local Context = DTCommon and DTCommon.TraderConvoContext
    local rec = Context and Context.RecordFor(ctx.traderID) or nil
    local traderTraits = (rec and (rec.traits or (rec.ca and rec.ca.traits))) or nil
    local res = haggleSvc.Attempt({
        traderID = ctx.traderID,
        playerKey = "player:local",
        requestedDiscount = discount,
        traderTraits = traderTraits,
        relationship = ctx.relationship,
        settlementID = rec and rec.ca and rec.ca.currentSettlementID or nil,
    })
    if not res then return { text = "Not interested right now.", branch = "HAGGLE_REJECTED" } end
    if res.outcome == "accepted" then
        return {
            text = string.format("Deal - I'll knock %d%% off. (Patience %d/%d)",
                math.floor(res.discount * 100), res.patience, res.maxPatience),
            branch = "HAGGLE_ACCEPTED",
        }
    elseif res.outcome == "counter" then
        return {
            text = string.format("Too steep. Best I can do is %d%% off. (Patience %d/%d)",
                math.floor(res.counterDiscount * 100), res.patience, res.maxPatience),
            branch = "HAGGLE_COUNTER",
        }
    elseif res.outcome == "walked_away" then
        return { text = "Enough. We're done haggling for now.", branch = "HAGGLE_WALKED_AWAY" }
    elseif res.outcome == "locked" then
        return { text = "I already told you - price is final today.", branch = "HAGGLE_LOCKED" }
    end
    return {
        text = string.format("No chance. (Patience %d/%d)", res.patience, res.maxPatience),
        branch = "HAGGLE_REJECTED",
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
            "Do you sell",
            "Do you have",
            "Do you have any",
            "Have any",
            "Got any",
            "Got any meds or ammo?",
            "Got any supplies?",
            "Got any food or water?",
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
            "Do you sell",
            "Are you selling",
            "You selling",
            "Selling any",
            "Carry any",
            "Carrying any",
        },
        choice = { id = "stock_query", label = "What do you got?", order = 50 },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and type(Topics.SummarizeTraderStock) == "function"
                and Topics.SummarizeTraderStock(ctx.traderID, ir and ir.rawText, ctx)
                or "I've got a few supplies packed."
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
            "Want to buy",
            "Wanna buy",
            "Buy",
            "Buying",
            "Will you take",
            "Do you take",
            "Take",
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
        choice = { id = "dt.trader.buying_policy", label = "What are you buying?", order = 66 },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and type(Topics.BuyingPolicyResponse) == "function"
                and Topics.BuyingPolicyResponse(ctx.traderID, ctx, ir and ir.rawText)
                or "Mostly looking for useful supplies."
        end,
    })

    TopicRegistry.Register({
        id = "dt.haggle",
        owner = OWNER,
        intent = "REQUEST",
        topic = "haggle",
        factClass = "haggle",
        priority = P.OVERRIDE,
        keywords = { "discount", "haggle", "bargain", "deal", "cheaper" },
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
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = handleHaggle,
    })
end
