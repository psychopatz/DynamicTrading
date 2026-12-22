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
        onBlocked = "dt.guard_referral",
        handler = function(ctx)
            local Referral = DTCommon and DTCommon.TraderReferral
            local Context = DTCommon and DTCommon.TraderConvoContext
            if not Referral or not Context then return "It's just me out here." end
            local rec = Context.RecordFor(ctx.traderID)
            local ref = Referral.PerformMerchantToGuardReferral(ctx, rec, ctx.actorID, {
                roster = rec and rec.m or nil,
                provider = ctx.provider,
                relationship = ctx.relationship,
                resolveActor = Context.ResolveActorReference,
            })
            return ref and ref.text or "It's just me out here."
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

    for _, key in ipairs({ "destination", "pattern.trade.concept_destination" }) do
        TopicRegistry.BindHandler(key, {
            owner = OWNER,
            branch = "DESTINATION_RECEIVED",
            handler = destHandler,
        })
    end

    for _, key in ipairs({ "origin", "pattern.trade.concept_origin" }) do
        TopicRegistry.BindHandler(key, {
            owner = OWNER,
            branch = "ORIGIN_RECEIVED",
            handler = originHandler,
        })
    end

    for _, key in ipairs({
        "whereabouts", "settlement",
        "pattern.trade.concept_whereabouts", "pattern.trade.concept_settlement",
    }) do
        TopicRegistry.BindHandler(key, {
            owner = OWNER,
            branch = "WHEREABOUTS_RECEIVED",
            handler = destHandler,
        })
    end
end
