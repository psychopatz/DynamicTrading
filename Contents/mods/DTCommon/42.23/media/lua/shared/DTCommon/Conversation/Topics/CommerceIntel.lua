-- DynamicTrading vertical slice: price explanations, business status, specialty,
-- arbitrage intel, cash/capacity (Radio OpSec gated), crew expertise (merchants & guards),
-- radio item holds, sourcing requests, and nested Trade & Road Intel hub.
-- Kahlua2-safe Lua 5.1; <= 280 LOC.

local OWNER = "DynamicTrading"

local function commerceTopics()
    local mod = DTCommon and DTCommon.TraderConvoTopicsCommerce or nil
    if mod then return mod end
    local ok, loaded = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function stockQA()
    local mod = DTCommon and DTCommon.TraderConvoStockQA or nil
    if mod then return mod end
    local ok, loaded = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    return (ok and type(loaded) == "table") and loaded or nil
end

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100 }

    -- Nested secondary intel hub (keeps landing pills tight at 5-6 while every
    -- child topic remains directly typeable from landing).
    if type(TopicRegistry.RegisterHub) == "function" then
        TopicRegistry.RegisterHub("dt.hub.trade_intel", {
            owner = OWNER,
            hubID = "dt.hub.trade_intel",
            label = "Trade & Road Intel >",
            order = 60,
            band = "utility",
            salience = 52,
            roles = { "merchant", "trader", "merchant_trader" },
        })
    end

    TopicRegistry.Register({
        id = "dt.price_explain",
        owner = OWNER,
        intent = "QUESTION",
        topic = "price_explain",
        factClass = "price_explain",
        branch = "PRICE_EXPLAIN_RECEIVED",
        priority = P.DOMAIN + 3,
        keywords = { "expensive", "pricey", "steep", "spike", "cheap", "prices" },
        utterances = {
            "Why are bandages so expensive?",
            "Why is ammo so pricey?",
            "Why so expensive?",
            "Why did prices spike?",
            "What drove prices up?",
            "Why is fuel so steep?",
        },
        prefixUtterances = {
            "Why are prices",
            "Why is the price",
            "Why did prices",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.ExplainPrice) == "function" then
                return qa.ExplainPrice(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Prices out here depend on what's moving along the highway lately."
        end,
    })

    TopicRegistry.Register({
        id = "dt.business_status",
        owner = OWNER,
        intent = "QUESTION",
        topic = "business_status",
        factClass = "business_status",
        branch = "BUSINESS_STATUS_RECEIVED",
        priority = P.TOPIC + 5,
        keywords = { "business", "caravan", "post", "cooler", "backpack" },
        utterances = {
            "How's business?",
            "How is business going?",
            "How's trade going?",
            "How is the caravan holding up?",
            "How is the trading post doing?",
            "Do you need a bigger backpack?",
            "Need a cooler?",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
            if Topics and type(Topics.BusinessStatusResponse) == "function" then
                return Topics.BusinessStatusResponse(ctx.traderID, ctx)
            end
            return "Keeping the shelves turning one stop at a time."
        end,
    })

    TopicRegistry.Register({
        id = "dt.specialty",
        owner = OWNER,
        intent = "QUESTION",
        topic = "specialty",
        factClass = "specialty",
        branch = "SPECIALTY_RECEIVED",
        priority = P.TOPIC + 6,
        keywords = { "specialize", "specialty", "specialties", "trader" },
        utterances = {
            "What kind of trader are you?",
            "What do you specialize in?",
            "What are you known for hauling?",
            "What trade do you specialize in?",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local ct = commerceTopics()
            return ct and ct.SpecialtyResponse(ctx.traderID, ctx)
                or "I haul whatever solid supplies move along the Knox roads."
        end,
    })

    TopicRegistry.Register({
        id = "dt.arbitrage_intel",
        owner = OWNER,
        intent = "QUESTION",
        topic = "arbitrage_intel",
        factClass = "arbitrage_intel",
        branch = "ARBITRAGE_INTEL_RECEIVED",
        priority = P.DOMAIN + 2,
        keywords = { "pays", "paying", "settlement", "town", "sell" },
        utterances = {
            "Where's paying best for meds?",
            "Where pays best for meds?",
            "Where pays best for ammo?",
            "Which town pays top dollar?",
            "Where should I sell my supplies?",
            "Best town to sell food?",
        },
        prefixUtterances = {
            "Where pays best for",
            "Where's paying best for",
            "Where is paying best for",
            "Which town pays best for",
            "Where should I sell",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local qa = stockQA()
            if qa and type(qa.ScanArbitrageIntel) == "function" then
                return qa.ScanArbitrageIntel(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Hard to call which settlement is paying best without fresh road tallies."
        end,
    })

    TopicRegistry.Register({
        id = "dt.trader_finances",
        owner = OWNER,
        intent = "QUESTION",
        topic = "trader_finances",
        factClass = "trader_finances",
        branch = "TRADER_FINANCES_RECEIVED",
        priority = P.TOPIC + 7,
        parentHub = "dt.hub.trade_intel",
        keywords = { "cash", "budget", "money", "room", "capacity", "weight" },
        utterances = {
            "How much cash do you have?",
            "Got enough cash to buy my haul?",
            "Got room for heavy loot?",
            "How much weight can you carry?",
            "How full is your pack?",
            "What's your budget?",
        },
        choice = { id = "dt.intel.finances", label = "Cash & pack space?", order = 30, parentHub = "dt.hub.trade_intel" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local qa = stockQA()
            if qa and type(qa.EvaluateFinancesAndCapacity) == "function" then
                return qa.EvaluateFinancesAndCapacity(ctx.traderID, ctx)
            end
            return "Got enough cash and pack space for steady trading."
        end,
    })

    -- Accessible to BOTH merchants AND role-authentic caravan guards!
    TopicRegistry.Register({
        id = "dt.crew_expertise",
        owner = OWNER,
        intent = "QUESTION",
        topic = "crew_expertise",
        factClass = "crew_expertise",
        branch = "CREW_EXPERTISE_RECEIVED",
        priority = P.TOPIC + 7,
        parentHub = "dt.hub.trade_intel",
        keywords = { "crew", "specialties", "outfit", "running", "team" },
        utterances = {
            "What's your crew running?",
            "What is your crew running?",
            "What specialties does your crew cover?",
            "Tell me about your caravan crew.",
            "Who has what skills in your caravan?",
        },
        choice = { id = "dt.intel.crew", label = "What's your crew running?", order = 25, parentHub = "dt.hub.trade_intel" },
        handler = function(ctx)
            local qa = stockQA()
            if qa and type(qa.DescribeCrewExpertise) == "function" then
                return qa.DescribeCrewExpertise(ctx.traderID, ctx)
            end
            return "Got a steady crew covering the haul and watch."
        end,
    })

    TopicRegistry.Register({
        id = "dt.radio_hold",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "radio_hold",
        factClass = "radio_hold",
        branch = "RADIO_HOLD_ACCEPTED",
        priority = P.DOMAIN + 6,
        keywords = { "hold", "save", "reserve", "aside" },
        utterances = {
            "Hold those bandages and head my way",
            "Hold that for me",
            "Set that aside for me",
            "Save those until we meet",
            "Reserve that and head my way",
        },
        prefixUtterances = {
            "Hold those",
            "Hold that",
            "Hold the",
            "Hold some",
            "Set aside",
            "Save those",
            "Save that",
            "Reserve",
            "Put aside",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local ct = commerceTopics()
            return ct and ct.RequestRadioHold(ctx.traderID, ir and ir.rawText, ctx)
                or "Let me know which item you want me to set aside."
        end,
    })

    TopicRegistry.Register({
        id = "dt.trader_deals",
        owner = OWNER,
        intent = "QUESTION",
        topic = "trader_deals",
        factClass = "trader_deals",
        branch = "TRADER_DEALS_PITCHED",
        priority = P.DOMAIN + 4,
        keywords = { "advertising", "specials", "deals", "clearance", "featured" },
        utterances = {
            "What are you advertising?",
            "Got any specials?",
            "Any deals today?",
            "What's on special?",
            "Got anything on clearance?",
            "What are your best deals?",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local adv = rawget(DTCommon, "TraderAdvertiser")
                or (pcall(require, "DTCommon/DTCommon_TraderAdvertiser") and DTCommon.TraderAdvertiser)
            if adv and type(adv.BuildAdPitch) == "function" then
                local pitch = adv.BuildAdPitch(ctx.traderID, nil, { context = ctx })
                if type(pitch) == "table" and type(pitch.dealsLine) == "string" then
                    local wm = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.WorkingMemory or nil
                    if type(pitch.featuredItem) == "table" and wm and type(wm.SetTradeFocus) == "function"
                        and type(ctx.workingMemory) == "table"
                    then
                        wm.SetTradeFocus(ctx.workingMemory, pitch.featuredItem)
                    end
                    local isRadio = string.lower(tostring(ctx.conversationMode or ctx.mode or "")) == "radio"
                    local chips = type(pitch.featuredItem) == "table" and {
                        isRadio and {
                            id = "ctx_ad_hold", label = "Hold & Head My Way",
                            utterance = "Hold " .. tostring(pitch.featuredItem.displayName) .. " and head my way",
                            topic = "radio_hold", variant = "warning",
                        } or {
                            id = "ctx_ad_open", label = "Open Trade",
                            utterance = "Let's trade.", topic = "trade", variant = "warning",
                        },
                    } or nil
                    return {
                        text = pitch.dealsLine,
                        branch = "TRADER_DEALS_PITCHED",
                        itemMeta = pitch.featuredItem,
                        chips = chips,
                    }
                end
            end
            local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
            if Topics and type(Topics.SummarizeTraderStock) == "function" then
                local text, meta, chips = Topics.SummarizeTraderStock(ctx.traderID, "what items do you sell?", ctx)
                return { text = text, branch = "TRADER_DEALS_PITCHED", itemMeta = meta, chips = chips }
            end
            return { text = "Got fresh survival supplies on the rack - ask what you're looking for.", branch = "TRADER_DEALS_PITCHED" }
        end,
    })

    TopicRegistry.Register({
        id = "dt.sourcing_request",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "sourcing_request",
        factClass = "sourcing_request",
        branch = "SOURCING_REQUEST_ACCEPTED",
        priority = P.DOMAIN + 5,
        keywords = { "source", "eye", "spot", "find", "watch" },
        utterances = {
            "Keep an eye out for a sledgehammer",
            "Let me know if you find a generator magazine",
            "Can you source some antibiotics?",
            "Watch out for a crowbar on your next run",
            "Ring my radio if you spot shotgun shells",
        },
        prefixUtterances = {
            "Keep an eye out for",
            "Watch out for",
            "Let me know if you find",
            "Can you source",
            "Source me",
            "Ring me if you find",
            "Call me if you spot",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local ct = commerceTopics()
            return ct and ct.RequestSourcing(ctx.traderID, ir and ir.rawText, ctx)
                or "Tell me what gear you want me to keep an eye out for."
        end,
    })

    TopicRegistry.Register({
        id = "dt.referral_vouch",
        owner = OWNER,
        intent = "INFORM",
        speechAct = "INFORM",
        topic = "referral_vouch",
        factClass = "referral_vouch",
        branch = "REFERRAL_VOUCH_ACCEPTED",
        priority = P.DOMAIN + 6,
        keywords = { "sent", "referred", "vouched", "told" },
        utterances = {
            "Zoe sent me",
            "Beatrice sent me",
            "Referred by Zoe Villa",
            "Zoe told me to find you",
        },
        prefixUtterances = {
            "Referred by",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local sc = rawget(DTCommon, "TraderSocialCommerce")
                or (pcall(require, "DTCommon/DTCommon_TraderSocialCommerce") and DTCommon.TraderSocialCommerce)
            if sc and type(sc.RedeemReferralVouch) == "function" then
                return sc.RedeemReferralVouch(ctx.traderID, ir and ir.rawText, ctx)
            end
            return "Always good to meet folks through another caravan."
        end,
    })

    TopicRegistry.Register({
        id = "dt.ad_response",
        owner = OWNER,
        intent = "QUESTION",
        topic = "ad_response",
        factClass = "ad_response",
        branch = "AD_RESPONSE_ACKNOWLEDGED",
        priority = P.DOMAIN + 5,
        keywords = { "broadcast", "ad", "radio", "clearance" },
        utterances = {
            "I heard your broadcast",
            "Saw your radio ad",
            "Calling about your broadcast",
            "Still got that ad special?",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local sc = rawget(DTCommon, "TraderSocialCommerce")
                or (pcall(require, "DTCommon/DTCommon_TraderSocialCommerce") and DTCommon.TraderSocialCommerce)
            local adv = rawget(DTCommon, "TraderAdvertiser")
                or (pcall(require, "DTCommon/DTCommon_TraderAdvertiser") and DTCommon.TraderAdvertiser)
            local pitch = adv and type(adv.BuildAdPitch) == "function" and adv.BuildAdPitch(ctx.traderID, nil, { context = ctx }) or nil
            if sc and type(sc.RecordAdResponse) == "function" then
                sc.RecordAdResponse(ctx.traderID, ctx.playerKey or "player:local", pitch and pitch.featuredItems or nil)
            end
            if type(pitch) == "table" and type(pitch.itemsText) == "string" and pitch.itemsText ~= "" then
                return {
                    text = "Glad the signal carried - I'll knock a little extra off for folks answering my broadcast. Still got " .. pitch.itemsText .. " on the table.",
                    branch = "AD_RESPONSE_ACKNOWLEDGED",
                    itemMeta = pitch.featuredItem,
                }
            end
            return {
                text = "Glad the signal reached you - answering the broadcast earns you a better shake at the counter today.",
                branch = "AD_RESPONSE_ACKNOWLEDGED",
            }
        end,
    })

    TopicRegistry.Register({
        id = "dt.want_ad",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "want_ad",
        factClass = "want_ad",
        branch = "PLAYER_WANT_AD_POSTED",
        priority = P.DOMAIN + 5,
        keywords = { "want", "ad", "broadcast", "post", "paying" },
        utterances = {
            "Broadcast want ad for a sledgehammer",
            "Post a want ad for shotgun shells",
            "Put out a want ad paying $150 for a generator magazine",
        },
        prefixUtterances = {
            "Broadcast want ad",
            "Post a want ad",
            "Put out a want ad",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx, ir)
            local sc = rawget(DTCommon, "TraderSocialCommerce")
                or (pcall(require, "DTCommon/DTCommon_TraderSocialCommerce") and DTCommon.TraderSocialCommerce)
            if sc and type(sc.PostPlayerWantAd) == "function" then
                local res = sc.PostPlayerWantAd(ctx.playerKey or "player:local", ir and ir.rawText or "", nil, { excludeTraderID = ctx.traderID })
                if res and res.matchedTraderID == tostring(ctx.traderID or "") and res.matchedItem then
                    return {
                        text = string.format("No need to broadcast over the band - I've actually got %s right here in my own pack!", res.matchedItem.displayName),
                        branch = "PLAYER_WANT_AD_SELF_STOCK",
                        wantAdResult = res,
                    }
                elseif res and res.matchedTraderName and res.matchedItem then
                    return {
                        text = string.format("Put your want ad out on the highway band (%s) - looks like %s just flagged that they're hauling %s and should ring your walkie shortly.",
                            res.summary, res.matchedTraderName, res.matchedItem.displayName),
                        branch = "PLAYER_WANT_AD_MATCHED",
                        wantAdResult = res,
                    }
                end
                return {
                    text = "Put your want ad out on the highway band (" .. tostring(res and res.summary or "wanted") .. ") - any passing caravan carrying it will hail your frequency.",
                    branch = "PLAYER_WANT_AD_POSTED",
                    wantAdResult = res,
                }
            end
            return "Put the word out on the highway band."
        end,
    })
end
