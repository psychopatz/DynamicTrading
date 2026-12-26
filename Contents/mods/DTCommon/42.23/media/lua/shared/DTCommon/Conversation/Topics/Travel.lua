-- DynamicTrading vertical slice: origin, destination, settlement, whereabouts,
-- summon, guard watch, and companion referral.
-- Kahlua2-safe Lua 5.1.

local OWNER = "DynamicTrading"

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90, DOMAIN = 100 }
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
        onBlocked = function()
            return { text = "I'm already right here in front of you.", branch = "SUMMON_ALREADY_NEARBY" }
        end,
        handler = function(ctx)
            local tid = ctx.traderID
            local client = DTCommon and DTCommon.Client or nil
            if tid and client and type(client.RequestRouteToPlayer) == "function" then
                if client.RequestRouteToPlayer(tid) then
                    return {
                        text = "Copy that - plotting a course to your coordinates now. Keep your radio on.",
                        branch = "SUMMON_DISPATCHED",
                    }
                end
            end
            local player = getSpecificPlayer and getSpecificPlayer(0) or (getPlayer and getPlayer() or nil)
            if tid and player and type(sendClientCommand) == "function" then
                sendClientCommand(player, (DTCommon and DTCommon.MOD_ID) or "DTCommon", "RouteToPlayer", { traderID = tostring(tid) })
                return {
                    text = "Copy that - plotting a course to your coordinates now. Keep your radio on.",
                    branch = "SUMMON_DISPATCHED",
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
            if not Referral or not Context then
                return { text = "Talk to our merchant.", branch = "GUARD_REFERRAL" }
            end
            local rec = Context.RecordFor(ctx.traderID)
            local ref = Referral.PerformGuardToMerchantReferral(ctx, rec, ctx.actorID, {
                provider = ctx.provider,
                relationship = ctx.relationship,
                resolveActor = Context.ResolveActorReference,
            })
            return { text = ref and ref.text or "Talk to our merchant.", branch = "GUARD_REFERRAL" }
        end,
    })
end
