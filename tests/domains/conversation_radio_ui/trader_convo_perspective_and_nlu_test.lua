-- Phase 4 regression tests for DynamicTrading 1st-person choices, nearbyLive radio
-- openings, trader intent dataset, and DT_STANDALONE (PNC == nil) cleanliness.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.trader_convo_perspective_and_nlu", function()
    T.test("standalone_trader_choices_1st_person_and_nearby_live_radio_openings", function()
        T.addPackagePaths({
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        -- Verify clean DT_STANDALONE mode (PNC == nil).
        local savedPNC = PNC
        PNC = nil

        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Dialogue")
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Dialogue")

        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        local Audit = require("PsychopatzCore/ConvoEngine/DialogueQualityAudit")
        local Choices = require("DTCommon/Conversation/DTCommon_TraderConvoChoices")
        local IntentDS = require("DTCommon/Conversation/IntentDataset_EN")

        T.truthy(type(IntentDS) == "table", "DTCommon IntentDataset_EN loads cleanly in DT_STANDALONE")

        -- Verify nearbyLive radio openings for trader and guard
        local traderLine, traderVar = Dialogue.Select("actor.opening.lead", {
            role = "trader",
            channel = "radio",
            nearbyLive = true,
            stance = "neutral",
        }, {}, "dt_nearby_t")
        T.equal(traderVar, "dt_open_trader_radio_nearby",
            "nearbyLive radio trader selects dt_open_trader_radio_nearby (got " .. tostring(traderVar) .. ")")
        T.truthy(type(traderLine) == "string" and traderLine ~= "", "trader nearbyLive line non-empty")

        local guardLine, guardVar = Dialogue.Select("actor.opening.lead", {
            role = "guard",
            channel = "radio",
            nearbyLive = true,
            stance = "neutral",
        }, {}, "dt_nearby_g")
        T.equal(guardVar, "dt_open_guard_radio_nearby",
            "nearbyLive radio guard selects dt_open_guard_radio_nearby (got " .. tostring(guardVar) .. ")")
        T.truthy(type(guardLine) == "string" and guardLine ~= "", "guard nearbyLive line non-empty")

        -- Verify trader choices contain no 3rd-person narrator copy
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local built = TopicRegistry.BuildChoices("DynamicTrading", {
            traderID = "tr_test_1",
            actorID = "tr_test_1",
            role = "trader",
            isTrader = true,
            channel = "in_person",
            stance = "neutral",
        })
        T.truthy(type(built) == "table" and #built > 0, "DynamicTrading TopicRegistry builds choices in DT_STANDALONE")
        for _, ch in ipairs(built) do
            if ch.kind ~= "ui_utility" then
                local lower = string.lower(tostring(ch.label or ch.utterance or ""))
                T.falsy(string.find(lower, "open trading", 1, true), "choice must not say 'open trading': " .. lower)
                T.falsy(string.match(lower, "^ask about "), "choice must not start with 'ask about': " .. lower)
                T.falsy(string.match(lower, "^trade with "), "choice must not start with 'trade with': " .. lower)
            end
        end
        T.truthy(type(Choices.BuildLandingChoices) == "function", "DTCommon_TraderConvoChoices exposes BuildLandingChoices")

        -- Verify DT dialogue quality gate passes with 0 perspective/tag/when-key errors
        local gate = Audit.VerifyGate({
            owner = "DynamicTrading",
            minStoryScore = 85,
            minHighFreqScore = 80,
            allowDuplicates = false,
        })
        T.truthy(gate.passed, "DynamicTrading DialogueQualityAudit.VerifyGate must pass: " .. table.concat(gate.violations or {}, "; "))

        PNC = savedPNC
    end)

    T.test("specific_buying_and_stock_queries_handle_seafood_and_cod_fish", function()
        T.addPackagePaths({
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local StockQA = require("DTCommon/Conversation/DTCommon_TraderConvoStockQA")
        local rSeafood = StockQA.AnswerSpecificBuyingQuery("tr_offline_1", { archetypeID = "drifter" }, "will you buy a seafood?")
        T.truthy(type(rSeafood) == "string" and string.find(string.lower(rSeafood), "seafood", 1, true) ~= nil,
            "seafood buying query mentions seafood: " .. tostring(rSeafood))

        local rCod = StockQA.AnswerSpecificBuyingQuery("tr_offline_1", { archetypeID = "drifter" }, "i ment i have 6 cod fish")
        T.truthy(type(rCod) == "string" and string.find(string.lower(rCod), "6 cod fish", 1, true) ~= nil,
            "cod fish sell-offer mentions 6 cod fish: " .. tostring(rCod))

        local rBand = StockQA.AnswerStockQuery("tr_offline_1", "got any bandages?")
        T.truthy(type(rBand) == "string" and string.find(string.lower(rBand), "medical", 1, true) ~= nil,
            "bandages stock query mentions medical supplies: " .. tostring(rBand))
    end)

    T.test("social_inquiry_adapter_reveals_caravan_peers_and_quirk_in_dt_standalone", function()
        T.addPackagePaths({
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local savedPNC = PNC
        PNC = nil

        local Inquiry = require("PsychopatzCore/Actors/PsychopatzSocialInquiry")
        local CoreTopics = require("PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
        local Adapter = require("DTCommon/Conversation/DTCommon_SocialInquiryAdapter")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")

        local caravanRec = {
            id = "tr_caravan_1",
            n = "Abdul Karim",
            l = "actor_abdul",
            m = { "actor_abdul", "actor_marcus" },
            ca = { actorID = "actor_abdul", displayName = "Abdul Karim", quirk = "smoker" },
            memberNames = { actor_marcus = "Marcus Cole" },
            locationName = "Muldraugh Highway",
        }
        local built = Adapter.BuildCaravanContext(caravanRec, "actor_abdul", nil)
        T.truthy(type(built) == "table" and #built.peers == 1, "caravan context resolves Marcus as peer")
        T.equal(built.peers[1].actorID, "actor_marcus")

        local resRoster = Inquiry.Evaluate({ actorId = "actor_abdul", displayName = "Abdul Karim" }, {
            aspect = "roster",
            roster = built.peers,
            relationship = { familiarity = 0, approval = 0 },
        })
        T.truthy(resRoster.allowed == true, "merchant reveals guard roster at neutral familiarity")
        T.truthy(string.find(resRoster.responseText, "Marcus", 1, true) ~= nil,
            "merchant names Marcus instead of generic anonymous guard: " .. tostring(resRoster.responseText))

        -- Guard asked about merchant gets smoker quirk hint
        local guardBuilt = Adapter.BuildCaravanContext(caravanRec, "actor_marcus", nil)
        local resPers = Inquiry.Evaluate({ actorId = "actor_marcus", displayName = "Marcus Cole" }, {
            aspect = "personality",
            targetActorID = "actor_abdul",
            roster = guardBuilt.peers,
            relationship = { familiarity = 15, approval = 10 },
        })
        T.truthy(resPers.allowed == true, "guard shares merchant personality at fam=15")
        T.truthy(string.find(string.lower(resPers.responseText), "cigarettes", 1, true) ~= nil,
            "guard shares merchant smoker quirk hint: " .. tostring(resPers.responseText))

        -- TopicRegistry audit across CoreSocialInquiry + DynamicTrading has 0 error conflicts
        CoreTopics.Register()
        local issues = TopicRegistry.AuditConflicts({})
        local errs = {}
        for _, it in ipairs(issues or {}) do
            if it.severity == "error" then
                errs[#errs + 1] = tostring(it.kind) .. ":" .. tostring(it.id) .. "(" .. tostring(it.detail) .. ")"
            end
        end
        T.equal(#errs, 0, "DT + CoreSocialInquiry TopicRegistry audit errors: " .. table.concat(errs, "; "))

        PNC = savedPNC
    end)

    T.test("road_news_surfaces_world_knowledge_spatial_horde_intel", function()
        T.addPackagePaths({
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
            { "DTCommon", "client" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })
        local savedPNC = PNC
        PNC = nil

        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        local Topics = require("DTCommon/Conversation/DTCommon_TraderConvoTopics")

        WKG.Reset()
        WKG.RecordSpatialHordeIntel({
            locationLabel = "inside the GigaMart",
            count = 20,
            worldAgeHours = 0,
            ttlHours = 12,
        })
        local line = Topics.NewsResponse("tr_caravan_road_1")
        T.truthy(type(line) == "string" and string.find(line, "GigaMart", 1, true) ~= nil,
            "DT road news surfaces WorldKnowledge spatial horde intel: " .. tostring(line))
        T.truthy(string.find(string.lower(line), "horde", 1, true) ~= nil,
            "DT road news includes horde subject: " .. tostring(line))
        T.falsy(string.find(string.lower(line), "near around", 1, true) ~= nil,
            "DT road news strips duplicate prepositions: " .. tostring(line))

        -- Once GigaMart is cleared, DT road news switches from horde warning to cleared-POI intel
        WKG.RecordSpatialPoiCleared({
            locationLabel = "inside the GigaMart",
            worldAgeHours = 0,
            ttlHours = 24,
        })
        local clearedLine = Topics.NewsResponse("tr_caravan_road_1")
        T.truthy(type(clearedLine) == "string" and string.find(clearedLine, "GigaMart", 1, true) ~= nil,
            "DT road news mentions cleared GigaMart: " .. tostring(clearedLine))
        T.truthy(string.find(string.lower(clearedLine), "clearing", 1, true) ~= nil,
            "DT road news switches to cleared-POI intel: " .. tostring(clearedLine))

        WKG.Reset()
        PNC = savedPNC
    end)
end)

T.finish("conversation_radio_ui.trader_convo_perspective_and_nlu")
