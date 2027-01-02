-- DynamicTrading vertical slice: origin, destination, settlement, whereabouts,
-- summon, guard watch, and companion referral.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local OWNER = "DynamicTrading"

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100 }
    TopicRegistry.Register({
        id = "dt.ask_frequency",
        owner = OWNER,
        intent = "REQUEST",
        topic = "radio_frequency",
        factClass = "radio_frequency",
        branch = "RADIO_FREQUENCY_EXCHANGE",
        priority = P.TOPIC + 6,
        roles = { "merchant", "trader", "merchant_trader" },
        keywords = { "frequency", "channel", "radio", "contact", "callsign" },
        utterances = {
            "Can I get your radio frequency?",
            "What's your radio frequency?",
            "What channel are you on?",
            "Give me your frequency",
            "Can I save your contact?",
            "Your radio channel",
        },
        handler = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            local Context = DTCommon and DTCommon.TraderConvoContext
            local rec = Context and Context.RecordFor(ctx.traderID) or nil
            if Topics and type(Topics.ExchangeRadioFrequency) == "function" then
                return Topics.ExchangeRadioFrequency(ctx.traderID, rec, ctx)
            end
            return "Catch me on the highway band when you've got a working walkie."
        end,
    })

    TopicRegistry.Register({
        id = "dt.rendezvous_bid",
        owner = OWNER,
        intent = "REQUEST",
        topic = "rendezvous_bid",
        factClass = "rendezvous_bid",
        priority = P.TOPIC + 9,
        modes = { "radio" },
        roles = { "merchant", "trader", "merchant_trader" },
        keywords = { "bid", "outbid", "persuade", "pay", "bucks", "dollars" },
        utterances = {
            "I'll pay $100 to come here",
            "I'll pay $150 to come here",
            "Match the bid",
            "Raise the bid",
            "Outbid them",
            "I've got supplies you want",
        },
        prefixUtterances = {
            "I'll pay",
            "Offer",
            "Bid",
            "Outbid",
            "How about",
        },
        handler = function(ctx, ir)
            local dtClient = DTCommon and DTCommon.Client or nil
            local tid = tostring(ctx and ctx.traderID or "")
            local intel = (type(ctx) == "table" and ctx.pendingRendezvousBid)
                or (dtClient and dtClient.RefusalIntel and dtClient.RefusalIntel[tid]) or nil
            if not intel or intel.canBid ~= true then
                return { text = "We haven't talked detour numbers yet - ask if I can head your way first.", branch = "RENDEZVOUS_BID_NO_QUOTE" }
            end
            local raw = string.lower(tostring(ir and ir.rawText or ""))
            local amt = tonumber(string.match(raw, "%$%s*(%d+)"))
                or tonumber(string.match(raw, "(%d+)%s*bucks"))
                or tonumber(string.match(raw, "(%d+)%s*dollars"))
                or tonumber(string.match(raw, "pay%s+(%d+)"))
                or tonumber(string.match(raw, "bid%s+(%d+)"))
                or tonumber(string.match(raw, "offer%s+(%d+)"))
                or tonumber(string.match(raw, "about%s+(%d+)"))
            local curAsk = math.max(25, math.floor(tonumber(intel.currentAsk or intel.startingBid) or 80))
            if (string.find(raw, "supplies", 1, true) or string.find(raw, "wanted", 1, true))
                and intel.wantedItemSelector and dtClient and type(dtClient.SubmitRendezvousBid) == "function"
            then
                dtClient.SubmitRendezvousBid(tid, {
                    useWantedItem = true,
                    wantedItemSelector = intel.wantedItemSelector,
                    wantedItemLabel = intel.wantedItemLabel,
                })
                return { text = nil, branch = "RENDEZVOUS_BID_DISPATCHED" }
            end
            if amt and amt < curAsk and intel.isOutbid ~= true
                and dtClient and type(dtClient.HaggleRendezvousBid) == "function"
            then
                dtClient.HaggleRendezvousBid(tid, amt)
                return { text = nil, branch = "RENDEZVOUS_BID_HAGGLE_DISPATCHED" }
            end
            local submitAmt = amt or curAsk
            if dtClient and type(dtClient.SubmitRendezvousBid) == "function" then
                dtClient.SubmitRendezvousBid(tid, { bidAmount = submitAmt })
                return { text = nil, branch = "RENDEZVOUS_BID_DISPATCHED" }
            end
            return { text = "Radio link broke up before I caught your offer.", branch = "RENDEZVOUS_BID_UNAVAILABLE" }
        end,
    })

    TopicRegistry.Register({
        id = "dt.summon",
        owner = OWNER,
        intent = "REQUEST",
        topic = "rendezvous",
        factClass = "summon",
        priority = P.TOPIC + 8,
        keywords = { "come", "head", "meet", "rendezvous", "swing" },
        utterances = {
            "Can you head my way?",
            "Head my way",
            "Come to me",
            "Meet me here",
            "Come here",
            "Come to my location",
            "Rendezvous",
            "Can you come over?",
            "Come over here",
            "Swing by",
            "Swing my way",
            "Route to me",
        },
        choice = { label = "Can you head my way?", order = 55 },
        modes = { "radio" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = function(ctx, ir)
            local role = string.lower(tostring(ctx and (ctx.traderRole or ctx.role) or ""))
            local mode = tostring(ctx and (ctx.conversationMode or ctx.mode) or "")
            if (role == "guard" or role == "caravan_guard") then
                local guardTopic = TopicRegistry.Topics and TopicRegistry.Topics["dt.guard_referral"] or nil
                if guardTopic and type(guardTopic.handler) == "function" then
                    local ok, out = pcall(guardTopic.handler, ctx, ir)
                    if ok and out ~= nil then
                        if type(out) == "string" then
                            return { text = out, branch = "GUARD_REFERRAL", action = (mode == "radio") and "DT.radio_handoff_merchant" or nil }
                        end
                        return out
                    end
                end
            end
            return { text = "I'm already right here in front of you.", branch = "SUMMON_ALREADY_NEARBY" }
        end,
        handler = function(ctx)
            local tid = ctx.traderID
            if tid and tostring(tid) ~= "" then
                return {
                    text = "Checking my map for your coordinates...",
                    branch = "SUMMON_QUOTE_REQUESTED",
                    action = "DT.rendezvous_quote",
                }
            end
            return { text = "I can't get a lock on your position right now.", branch = "SUMMON_UNAVAILABLE" }
        end,
    })

    TopicRegistry.Register({
        id = "dt.guard_watch",
        owner = OWNER,
        intent = "QUESTION",
        topic = "guard_watch",
        factClass = "guard_watch",
        branch = "GUARD_WATCH_RECEIVED",
        priority = P.TOPIC + 5,
        keywords = { "road", "safe", "watch", "perimeter", "trouble" },
        utterances = {
            "How's the road looking?",
            "How's the road?",
            "Is the road safe?",
            "Road safe",
            "Watch status",
            "Perimeter",
            "Any trouble on the road?",
        },
        choice = { id = "guard_watch_status", label = "How's the road looking?", order = 50 },
        choiceRepeat = {
            scope = "pair",
            oncePerDay = true,
            autoRepeatReply = true,
        },
        roles = { "guard", "caravan_guard" },
        onBlocked = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return {
                text = Topics and Topics.NewsResponse(ctx.traderID) or "I haven't heard any news lately.",
                branch = "RUMORS_RECEIVED",
            }
        end,
        handler = function(ctx)
            local Lines = DTCommon and DTCommon.TraderDialogueLines
            local mode = tostring(ctx.conversationMode or ctx.mode or "radio")
            return Lines and Lines.GuardWatchReply(ctx.relationship, ctx.actorID, mode, ctx.signalInfo)
                or "Nothing I can't handle so far. Stay sharp out there."
        end,
    })

    TopicRegistry.Register({
        id = "dt.companion",
        owner = OWNER,
        intent = "QUESTION",
        topic = "companion",
        factClass = "companion",
        branch = "MERCHANT_REFERRAL",
        priority = 96,
        utterances = {
            "Who else is with you?",
            "Who's with you?",
            "Who's your guard?",
            "Your guard",
            "Your partner",
            "Anyone with you?",
        },
        choice = { label = "Who else is with you?", order = 32 },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = function(ctx, ir)
            local role = string.lower(tostring(ctx and (ctx.traderRole or ctx.role or ctx.npcRole) or ""))
            local isCaravanGuard = (role == "caravan_guard")
                or (role == "guard" and type(ctx) == "table" and (ctx.traderID ~= nil or ctx.isTrader == true or ctx.traderRole == "guard"))
            if isCaravanGuard then
                local guardTopic = TopicRegistry.Topics and TopicRegistry.Topics["dt.guard_referral"] or nil
                if guardTopic and type(guardTopic.handler) == "function" then
                    local ok, out = pcall(guardTopic.handler, ctx, ir)
                    if ok and out ~= nil then
                        return type(out) == "string" and { text = out, branch = "GUARD_REFERRAL" } or out
                    end
                end
            end
            local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
            if coreInq and type(coreInq.HandleRoster) == "function" then
                return coreInq.HandleRoster(ctx, ir)
            end
            return { text = "It's just me out here.", branch = "SOCIAL_INQUIRY_ROSTER" }
        end,
        handler = function(ctx, ir)
            local Referral = DTCommon and DTCommon.TraderReferral
            local Context = DTCommon and DTCommon.TraderConvoContext
            local rec = Context and type(Context.RecordFor) == "function" and Context.RecordFor(ctx.traderID) or nil
            if Referral and Context and rec then
                local ref = Referral.PerformMerchantToGuardReferral(ctx, rec, ctx.actorID, {
                    roster = rec and rec.m or nil,
                    provider = ctx.provider,
                    relationship = ctx.relationship,
                    resolveActor = Context.ResolveActorReference,
                })
                if ref and type(ref.text) == "string" and ref.text ~= "" then
                    return ref.text
                end
            end
            local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
                and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
            if coreInq and type(coreInq.HandleRoster) == "function" then
                return coreInq.HandleRoster(ctx, ir)
            end
            return "It's just me out here."
        end,
    })

    local function destHandler(ctx)
        local Topics = DTCommon and DTCommon.TraderConvoTopics
        local Context = DTCommon and DTCommon.TraderConvoContext
        return Topics and Context and Topics.DestinationResponse(Context.RecordFor(ctx.traderID))
            or "I can't confirm where I'm heading next yet."
    end
    local function originHandler(ctx)
        local Topics = DTCommon and DTCommon.TraderConvoTopics
        local Context = DTCommon and DTCommon.TraderConvoContext
        return Topics and Context and Topics.OriginResponse(Context.RecordFor(ctx.traderID))
            or "I can't confirm where I came from."
    end

    TopicRegistry.Register({
        id = "dt.destination",
        owner = OWNER,
        intent = "QUESTION",
        topic = "destination",
        factClass = "destination",
        branch = "DESTINATION_RECEIVED",
        priority = P.TOPIC,
        keywords = { "heading", "destination", "next" },
        utterances = {
            "Where are you heading?",
            "Where are you heading next?",
            "Where are you headed?",
            "Where are you headed next?",
            "Where are you going?",
            "What settlement are you going to?",
            "Where is this caravan going?",
            "Destination",
            "Next stop",
        },
        choice = { id = "destination", label = "Where are you heading?", order = 80 },
        handler = destHandler,
    })

    TopicRegistry.Register({
        id = "dt.origin",
        owner = OWNER,
        intent = "QUESTION",
        topic = "origin",
        factClass = "origin",
        branch = "ORIGIN_RECEIVED",
        priority = P.TOPIC,
        keywords = { "origin", "from", "last" },
        utterances = {
            "Where did you come from?",
            "Where are you from?",
            "Origin",
            "Last stop",
        },
        choice = { id = "origin", label = "Where did you come from?", order = 90 },
        handler = originHandler,
    })

    TopicRegistry.Register({
        id = "dt.settlement",
        owner = OWNER,
        intent = "QUESTION",
        topic = "settlement",
        factClass = "settlement",
        branch = "WHEREABOUTS_RECEIVED",
        priority = P.TOPIC - 4,
        suggest = false,
        utterances = {
            "Where is the settlement?",
            "What settlement?",
            "Which settlement?",
            "Nearest settlement",
        },
        handler = destHandler,
    })

    TopicRegistry.Register({
        id = "dt.whereabouts",
        owner = OWNER,
        intent = "QUESTION",
        topic = "whereabouts",
        factClass = "whereabouts",
        branch = "WHEREABOUTS_RECEIVED",
        priority = P.TOPIC - 10,
        suggest = false,
        utterances = {
            "Where are you",
            "Where are you right now",
            "What is your location",
            "Whereabouts",
            "Routes",
            "Route",
            "Direction",
            "Which way",
            "What route",
            "Where are you travelling",
        },
        handler = function(ctx)
            local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
            local Context = DTCommon and DTCommon.TraderConvoContext or nil
            local rec = Context and type(Context.RecordFor) == "function"
                and Context.RecordFor(ctx.traderID) or nil
            if Topics and type(Topics.WhereaboutsResponse) == "function" then
                return {
                    text = Topics.WhereaboutsResponse(ctx.traderID, rec, ctx),
                    branch = "WHEREABOUTS_RECEIVED",
                }
            end
            return destHandler(ctx)
        end,
    })

    TopicRegistry.Register({
        id = "dt.trader_location",
        owner = OWNER,
        intent = "QUESTION",
        topic = "trader_location",
        factClass = "trader_location",
        priority = P.TOPIC,
        suggest = false,
        utterances = {
            "Where is the trader?",
            "Where is the merchant?",
            "Where can I find the trader?",
            "Pass the mic",
            "Put the merchant on",
            "Put the trader on",
            "Let me talk to the merchant",
            "Let me talk to the trader",
        },
        roles = { "guard", "caravan_guard" },
        onBlocked = function(ctx)
            local Identity = DTCommon and DTCommon.TraderConvoIdentity
            local know = type(ctx.knowledge) == "table" and ctx.knowledge or {}
            return {
                text = Identity and Identity.Response(know, ctx.npcName) or "Right here.",
                branch = "IDENTITY_RECEIVED",
            }
        end,
        handler = function(ctx)
            local Referral = DTCommon and DTCommon.TraderReferral
            local Context = DTCommon and DTCommon.TraderConvoContext
            local mode = tostring((type(ctx) == "table" and (ctx.conversationMode or ctx.mode)) or "")
            local action = (mode == "radio") and "DT.radio_handoff_merchant" or nil
            if not Referral or not Context then
                return { text = "Talk to our merchant.", branch = "GUARD_REFERRAL", action = action }
            end
            local rec = Context.RecordFor(ctx.traderID)
            local ref = Referral.PerformGuardToMerchantReferral(ctx, rec, ctx.actorID, {
                provider = ctx.provider,
                relationship = ctx.relationship,
                resolveActor = Context.ResolveActorReference,
            })
            return { text = ref and ref.text or "Talk to our merchant.", branch = "GUARD_REFERRAL", action = action }
        end,
    })

    -- Road danger intel: accessible to BOTH merchants AND role-authentic caravan guards!
    TopicRegistry.Register({
        id = "dt.road_danger",
        owner = OWNER,
        intent = "QUESTION",
        topic = "road_danger",
        subject = "THREAT",
        factClass = "road_danger",
        branch = "ROAD_DANGER_RECEIVED",
        priority = P.TOPIC + 7,
        parentHub = "dt.hub.trade_intel",
        keywords = { "bandits", "raiders", "ambushes", "looters", "highway", "safe" },
        utterances = {
            "Any bandits on the highway?",
            "Are the roads safe ahead?",
            "See any raiders on your route?",
            "Any trouble on the main road?",
            "Looters near the junction?",
            "Heard about any ambushes?",
        },
        choice = { id = "dt.intel.road_danger", label = "Any road danger ahead?", order = 40, parentHub = "dt.hub.trade_intel" },
        handler = function(ctx)
            local ct = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
            if type(ct) == "table" and type(ct.RoadDangerResponse) == "function" then
                return ct.RoadDangerResponse(ctx.traderID, ctx)
            end
            return "Watch the tree line on the highway and stay off main roads after dusk."
        end,
    })

    TopicRegistry.Register({
        id = "dt.trade_window",
        owner = OWNER,
        intent = "QUESTION",
        topic = "trade_window",
        factClass = "trade_window",
        branch = "TRADE_WINDOW_RECEIVED",
        priority = P.TOPIC + 5,
        parentHub = "dt.hub.trade_intel",
        keywords = { "open", "counter", "trading" },
        utterances = {
            "Still open for trading?",
        },
        choice = { id = "dt.intel.trade_window", label = "When do you roll out?", order = 35, parentHub = "dt.hub.trade_intel" },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local dep = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoDeparture")
            if type(dep) == "table" and type(dep.AnswerTradeWindow) == "function" then
                return dep.AnswerTradeWindow(ctx.traderID, ctx)
            end
            local ct = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
            if type(ct) == "table" and type(ct.TradeWindowResponse) == "function" then
                return ct.TradeWindowResponse(ctx.traderID, ctx)
            end
            return "Packs are open for trading right now."
        end,
    })

    TopicRegistry.Register({
        id = "dt.cancel_rendezvous",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "cancel_rendezvous",
        factClass = "cancel_rendezvous",
        branch = "RENDEZVOUS_CANCEL_REQUESTED",
        priority = P.TOPIC + 9,
        keywords = { "scrub", "meetup" },
        utterances = {
            "Forget the meetup",
            "Never mind meeting up",
            "Scrub the trade meet",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local dep = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoDeparture")
            if type(dep) == "table" and type(dep.HandleCancelRendezvous) == "function" then
                return dep.HandleCancelRendezvous(ctx.traderID, ctx)
            end
            local Topics = DTCommon and DTCommon.TraderConvoTopics or nil
            if Topics and type(Topics.CancelRendezvous) == "function" then
                return Topics.CancelRendezvous(ctx.traderID)
            end
            return "Copy that - scrubbing the rendezvous."
        end,
    })

    TopicRegistry.Register({
        id = "dt.delay_rendezvous",
        owner = OWNER,
        intent = "REQUEST",
        speechAct = "REQUEST",
        topic = "delay_rendezvous",
        factClass = "delay_rendezvous",
        branch = "RENDEZVOUS_DELAYED",
        priority = P.TOPIC + 8,
        keywords = { "late", "later", "delayed" },
        utterances = {
            "I'm running late for the meet",
            "Can we meet later instead?",
            "Hold on I got delayed",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local dep = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoDeparture")
            if type(dep) == "table" and type(dep.HandleDelayRendezvous) == "function" then
                return dep.HandleDelayRendezvous(ctx.traderID, ctx)
            end
            local ct = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
            if type(ct) == "table" and type(ct.DelayRendezvousResponse) == "function" then
                return ct.DelayRendezvousResponse(ctx.traderID, ctx)
            end
            return "Copy that - I can hold a little longer at the meet spot."
        end,
    })

    TopicRegistry.Register({
        id = "dt.radio_checkin",
        owner = OWNER,
        intent = "INFORM",
        speechAct = "INFORM",
        topic = "radio_checkin",
        factClass = "radio_checkin",
        branch = "RADIO_CHECKIN_RECEIVED",
        priority = P.TOPIC + 8,
        keywords = { "checkin", "pin", "coordinates", "way" },
        utterances = {
            "I'm on my way",
            "Headed to your pin now",
            "Still holding at the meet spot?",
            "Coming to your coordinates",
            "Checking in on our meet",
        },
        roles = { "merchant", "trader", "merchant_trader" },
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local ct = PC_Util.optionalRequire("DTCommon/Conversation/DTCommon_TraderConvoTopics_Commerce")
            if type(ct) == "table" and type(ct.RadioCheckinResponse) == "function" then
                return ct.RadioCheckinResponse(ctx.traderID, ctx)
            end
            return "Copy, loud and clear - keeping my signal live."
        end,
    })
end
