-- DynamicTrading vertical slice: binds domain handlers onto shared Core topics
-- (weather, identity facets, greeting, farewell) WITHOUT duplicating Core concepts,
-- plus registers DT's identity_evasion response.
-- Kahlua2-safe Lua 5.1.

local OWNER = "DynamicTrading"

local function discloseIdentityFacet(subject, ctx)
    local Identity = DTCommon and DTCommon.TraderConvoIdentity
    local Context = DTCommon and DTCommon.TraderConvoContext
    local CoreClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient
    if not Identity or not Context then
        return "Let's stick to business for now."
    end
    local actorID = tostring(ctx.actorID or ctx.traderID or "")
    local rec = Context.RecordFor(ctx.traderID)
    local projection = CoreClient and type(CoreClient.GetActor) == "function"
        and actorID ~= "" and CoreClient.GetActor(actorID) or nil
    local canonicalName = Context.DisplayName(projection, rec, ctx.npcName)
    local canonicalParts = Context.IdentityParts(projection, rec, canonicalName)
    local canonicalFaction = Context.FactionContext(projection, rec)
    local reply = Identity.DiscloseFacet(
        ctx, ctx.knowledge, subject, canonicalName, canonicalParts, canonicalFaction
    )
    return {
        text = reply,
        branch = subject == "IDENTITY_OCCUPATION" and "IDENTITY_OCCUPATION_RECEIVED" or "IDENTITY_FACET_RECEIVED",
    }
end

return function(TopicRegistry)
    local P = TopicRegistry.PRIORITY or { TOPIC = 90 }
    -- Weather: binds Core's WEATHER topic AND registers concise weather phrases
    -- so DT works standalone even when ProjectHoomans isn't loaded.
    TopicRegistry.Register({
        id = "dt.weather",
        owner = OWNER,
        intent = "QUESTION",
        topic = "weather",
        subject = "WEATHER",
        factClass = "weather",
        branch = "WEATHER_RECEIVED",
        priority = P.TOPIC + 4,
        keywords = { "weather", "rain", "snow", "fog", "storm", "wind" },
        utterances = {
            "Some weather we're having.",
            "Some weather",
            "How's the weather?",
            "Weather",
            "Raining",
            "Snowing",
            "Foggy",
            "Storm",
            "Windy",
        },
        choice = { id = "core.small_talk.weather", label = "Some weather we're having.", order = 60 },
        choiceRepeat = {
            scope = "pair",
            oncePerDay = true,
            autoRepeatReply = true,
        },
        handler = function()
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and Topics.WeatherResponse() or "Clear skies for once."
        end,
    })
    TopicRegistry.BindHandler("WEATHER", {
        owner = OWNER,
        branch = "WEATHER_RECEIVED",
        handler = function()
            local Topics = DTCommon and DTCommon.TraderConvoTopics
            return Topics and Topics.WeatherResponse() or "Clear skies for once."
        end,
    })

    -- Identity facets: bind Core's IDENTITY_* subjects AND register concise DT
    -- standalone phrases (auto-normalized contractions — zero duplicates!).
    local facetDefs = {
        {
            id = "dt.identity_occupation",
            subject = "IDENTITY_OCCUPATION",
            topic = "occupation",
            knowledgeFacet = "occupation",
            priority = 96,
            utterances = {
                "What do you do?",
                "What's your job?",
                "Your job",
                "Your role",
                "What is your role?",
                "Are you a guard?",
                "Are you the merchant?",
                "Are you a trader?",
                "Occupation",
            },
            choice = { label = "What do you do?", order = 18 },
        },
        {
            id = "dt.identity_faction",
            subject = "IDENTITY_FACTION",
            topic = "faction",
            priority = 95,
            utterances = {
                "What faction are you with?",
                "What faction?",
                "Your faction",
                "Which faction?",
                "Who are you with?",
                "Which group?",
                "Your group",
                "Faction",
                "Affiliation",
            },
        },
        {
            id = "dt.identity_nickname",
            subject = "IDENTITY_NICKNAME",
            topic = "nickname",
            priority = 95,
            utterances = {
                "What's your nickname?",
                "Your nickname",
                "Nickname",
                "What do people call you?",
                "Callsign",
            },
        },
        {
            id = "dt.identity_surname",
            subject = "IDENTITY_SURNAME",
            topic = "surname",
            priority = 95,
            utterances = {
                "What's your surname?",
                "Your surname",
                "Surname",
                "Last name",
                "Family name",
                "Full name",
            },
        },
    }
    for _, def in ipairs(facetDefs) do
        local subj = def.subject
        TopicRegistry.Register({
            id = def.id,
            owner = OWNER,
            intent = "QUESTION",
            topic = def.topic,
            subject = subj,
            priority = def.priority,
            utterances = def.utterances,
            choice = def.choice,
            handler = function(ctx) return discloseIdentityFacet(subj, ctx) end,
        })
        TopicRegistry.BindHandler(subj, {
            owner = OWNER,
            handler = function(ctx) return discloseIdentityFacet(subj, ctx) end,
        })
    end

    TopicRegistry.Register({
        id = "dt.identity_evasion",
        owner = OWNER,
        intent = "REPLY",
        topic = "identity_evasion",
        factClass = "identity_evasion",
        branch = "IDENTITY_EVASION",
        priority = 95,
        utterances = {
            "I'd rather not say.",
            "Rather not say",
            "Don't tell your name",
            "None of your business",
            "Keep it to myself",
            "Not telling you my name",
        },
        handler = function(ctx)
            local Identity = DTCommon and DTCommon.TraderConvoIdentity
            local Context = DTCommon and DTCommon.TraderConvoContext
            local CoreClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient
            if not Identity or not Context then
                return "Fair enough. Then I'll keep mine to myself too."
            end
            local actorID = tostring(ctx.actorID or ctx.traderID or "")
            local rec = Context.RecordFor(ctx.traderID)
            local projection = CoreClient and type(CoreClient.GetActor) == "function"
                and actorID ~= "" and CoreClient.GetActor(actorID) or nil
            local canonicalName = Context.DisplayName(projection, rec, ctx.npcName)
            local canonicalParts = Context.IdentityParts(projection, rec, canonicalName)
            local known = type(ctx.knowledge) == "table" and ctx.knowledge or nil
            if known and known.nameKnown == true then
                return { text = "We've already met - no need to play coy now.", branch = "IDENTITY_EVASION_ALREADY_KNOWN" }
            end
            return Identity.SubmitExchange(ctx, ctx.knowledge, canonicalName, canonicalParts, {
                kind = "identity_evasion",
                responseStyle = "rude",
            })
        end,
    })

    local P_ALL = TopicRegistry.PRIORITY or { AMBIENT = 50, TOPIC = 90 }
    TopicRegistry.Register({
        id = "dt.who",
        owner = OWNER,
        intent = "QUESTION",
        topic = "identity",
        subject = "IDENTITY",
        priority = P_ALL.AMBIENT + 10,
        suggest = false,
        utterances = {
            "Who are you?",
            "Who is in charge?",
            "Who runs this caravan?",
            "Who handles trading?",
            "What's your name?",
            "Tell me your name",
            "Your name",
        },
        handler = function(ctx, ir)
            local role = string.lower(tostring(ctx.traderRole or ctx.role or "merchant"))
            local lowerRaw = string.lower(tostring((ir and ir.rawText) or ctx.rawText or ""))
            if (role == "guard" or role == "caravan_guard")
                and (string.find(lowerRaw, "merchant", 1, true)
                    or string.find(lowerRaw, "trader", 1, true)
                    or string.find(lowerRaw, "handles trading", 1, true)
                    or string.find(lowerRaw, "sell", 1, true))
            then
                local Referral = DTCommon and DTCommon.TraderReferral
                local Context = DTCommon and DTCommon.TraderConvoContext
                if Referral and Context then
                    local rec = Context.RecordFor(ctx.traderID)
                    local ref = Referral.PerformGuardToMerchantReferral(ctx, rec, ctx.actorID, {
                        provider = ctx.provider,
                        relationship = ctx.relationship,
                        resolveActor = Context.ResolveActorReference,
                    })
                    local mode = tostring((type(ctx) == "table" and (ctx.conversationMode or ctx.mode)) or "")
                    return {
                        text = ref and ref.text or "Talk to our merchant.",
                        branch = "GUARD_REFERRAL",
                        action = (mode == "radio") and "DT.radio_handoff_merchant" or nil,
                    }
                end
            end
            local knowledge = type(ctx.knowledge) == "table" and ctx.knowledge or nil
            local Choices = DTCommon and DTCommon.TraderConvoChoices
            local Identity = DTCommon and DTCommon.TraderConvoIdentity
            if knowledge and knowledge.nameKnown == false and Choices then
                return { text = Choices.IdentityExchangePrompt(ctx), branch = "IDENTITY_EXCHANGE_PROMPTED" }
            end
            return {
                text = Identity and Identity.Response(knowledge, ctx.npcName) or "I'm with the caravan.",
                branch = "IDENTITY_RECEIVED",
            }
        end,
    })

    TopicRegistry.Register({
        id = "dt.greeting",
        owner = OWNER,
        intent = "GREETING",
        speechAct = "GREETING",
        topic = "greeting",
        branch = "GREETING_RECEIVED",
        priority = P_ALL.AMBIENT,
        suggest = false,
        utterances = { "Hello", "Hi", "Greetings", "Good day", "Hey", "Howdy" },
        handler = function(ctx)
            local Lines = DTCommon and DTCommon.TraderDialogueLines
            local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
            local pers = type(ctx.personality) == "table" and ctx.personality or {}
            local approval = tonumber(rel.approval) or 0
            local commercial = type(rel.commercial) == "table" and rel.commercial or {}
            local trusted = approval >= 25 or (tonumber(commercial.totalTrades) or 0) >= 3
            local guarded = tostring(rel.state or "") == "enemy" or approval <= -15
            local sociability = tonumber(pers.sociability) or 0.5
            local mode = tostring(ctx.conversationMode or ctx.mode or "in_person")
            local fallback = Lines and Lines.OpeningReply(ctx.traderRole, mode, rel, ctx.traderID, ctx.signalInfo)
                or "What do you need?"
            if guarded then fallback = "State your business quickly."
            elseif trusted then fallback = "Good to see a trusted partner again. What can I trade for you?"
            elseif sociability >= 0.7 then fallback = "Welcome! Always glad for company on the road." end
            return fallback
        end,
    })

    TopicRegistry.Register({
        id = "dt.farewell",
        owner = OWNER,
        intent = "FAREWELL",
        speechAct = "FAREWELL",
        topic = "farewell",
        branch = "FAREWELL_RECEIVED",
        priority = P_ALL.AMBIENT,
        suggest = false,
        utterances = { "Goodbye", "Farewell", "See you", "Bye", "Take care", "Safe travels" },
        handler = function(ctx)
            local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
            local approval = tonumber(rel.approval) or 0
            local commercial = type(rel.commercial) == "table" and rel.commercial or {}
            local trusted = approval >= 25 or (tonumber(commercial.totalTrades) or 0) >= 3
            local guarded = tostring(rel.state or "") == "enemy" or approval <= -15
            if guarded then return "Move along." end
            if trusted then return "Safe travels, friend. Come back when you need supplies." end
            return "Safe travels."
        end,
    })
end
