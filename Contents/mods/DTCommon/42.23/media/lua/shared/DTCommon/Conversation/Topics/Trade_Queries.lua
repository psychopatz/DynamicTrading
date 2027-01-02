-- Owner: DTCommon.Conversation.Topics.Trade
-- Responsibility: Read-only commercial inquiry topic registrations (stock query, stock continuation, buying policy, price check, item condition).
-- Public API: Register(TopicRegistry, stockQA, OWNER).

local Module = {}

function Module.Register(TopicRegistry, stockQA, OWNER)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100, OVERRIDE = 115 }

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

return Module
