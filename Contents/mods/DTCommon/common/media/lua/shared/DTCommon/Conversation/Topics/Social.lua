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
end
