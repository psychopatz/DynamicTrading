-- Standalone Dynamic Trading Semantic and Story Pack for PsychopatzCore.
--
-- Registers trader/guard concepts, speech acts, patterns, relationship-aware
-- dialogue blocks, rumors, stories, and trade action providers directly into
-- PsychopatzCore without any Project Hoomans dependency.

DTCommon = DTCommon or {}
local Pack = {}
DTCommon.SemanticPack = Pack
-- DTCommon's composition root loads the generated registry before this pack.
-- Cross-adopter tests may load this module alone, in which case its static
-- compatibility data remains available without importing DynamicTrading.
local GeneratedRegistry = DTCommon.GeneratedSemanticRegistry

Pack.PACK_ID = "pack.DT.trader_story"
local TRADE_CAPABILITY = DTCommon.TRADE_CAPABILITY or "DT.trade"
local TRADE_ACTION = DTCommon.TRADE_ACTION_ID or "DT.trade"
local REFERRAL_ACTION = DTCommon.REFERRAL_ACTION_ID or "DT.referral"
local RUMORS_ACTION = DTCommon.RUMORS_ACTION_ID or "DT.rumors"
local TRADER_NAMESPACE = DTCommon.TRADER_NAMESPACE or "DT.trader"

local function registerPack()
    local Semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    if not Semantics or type(Semantics.RegisterPack) ~= "function" then
        return false, "core_semantics_unavailable"
    end

    local packSpec = {
        id = Pack.PACK_ID,
        ownerModID = "DynamicTrading",
        version = 2,

        -- 1. Semantic Concepts
        concepts = {
            {
                id = "concept.trade.open",
                aliases = { "trade", "barter", "buy", "sell", "shop", "goods", "wares" },
                kind = "intent",
                priority = 100,
            },
            {
                id = "concept.trade.stock_query",
                aliases = {
                    "what do you got", "what you got", "what have you got",
                    "what are you selling", "what do you sell", "do you sell",
                    "do you have", "got any", "in stock", "what is in stock",
                    "what's in stock", "show me your stock", "your stock",
                },
                kind = "intent",
                priority = 105,
            },
            {
                id = "concept.trade.rumors",
                aliases = { "rumor", "news", "stories", "gossip", "word on the road", "road", "road news", "news on the road", "any news", "commercial news", "what's the news" },
                kind = "intent",
                priority = 80,
            },
            {
                id = "concept.trade.story",
                aliases = { "tell me a caravan story", "caravan story", "tell me a story", "caravan stories", "travel story" },
                kind = "intent",
                priority = 85,
            },
            {
                id = "concept.trade.destination",
                aliases = { "where are you heading", "where are you going", "what settlement are you going to", "where is this caravan going", "destination", "next stop" },
                kind = "intent",
                priority = 90,
            },
            {
                id = "concept.trade.origin",
                aliases = { "where did you come from", "where are you from", "origin", "last stop" },
                kind = "intent",
                priority = 90,
            },
            {
                id = "concept.trade.settlement",
                aliases = { "where is the settlement", "what settlement", "which settlement", "nearest settlement" },
                kind = "intent",
                priority = 85,
            },
            {
                id = "concept.trade.summon",
                aliases = { "come to me", "meet me here", "head my way", "come here", "come to my location", "rendezvous", "can you come over", "can you head my way", "come over here" },
                kind = "intent",
                priority = 92,
            },
            {
                id = "concept.trade.trader_location",
                aliases = { "where is the trader", "where is the merchant", "where can i find the trader" },
                kind = "intent",
                priority = 90,
            },
            {
                id = "concept.trade.whereabouts",
                aliases = { "whereabouts", "routes", "route", "direction", "which way", "what route", "where are you travelling" },
                kind = "intent",
                priority = 70,
            },
            {
                id = "concept.trade.who",
                aliases = { "who are you", "who is in charge", "who runs this caravan", "who handles trading", "what is your name", "what's your name", "tell me your name", "your name", "leader", "merchant", "guard" },
                kind = "intent",
                priority = 60,
            },
            {
                id = "concept.social.greeting",
                aliases = { "hello", "hi", "greetings", "good day", "hey", "howdy" },
                kind = "social",
                priority = 50,
            },
            {
                id = "concept.social.farewell",
                aliases = { "goodbye", "farewell", "see you", "bye", "take care", "safe travels" },
                kind = "social",
                priority = 50,
            },
        },

        -- 2. Speech Acts
        speechActs = {
            {
                definition = { id = "act.trade.request", intent = "TRADE" },
                metadata = { priority = 100 },
            },
            {
                definition = { id = "act.trade.ask_rumors", intent = "GOSSIP" },
                metadata = { priority = 80 },
            },
            {
                definition = { id = "act.trade.ask_story", intent = "GOSSIP" },
                metadata = { priority = 85 },
            },
            {
                definition = { id = "act.trade.ask_whereabouts", intent = "QUESTION" },
                metadata = { priority = 70 },
            },
            {
                definition = { id = "act.trade.ask_who", intent = "QUESTION" },
                metadata = { priority = 75 },
            },
            {
                definition = { id = "act.trade.greeting", intent = "GREETING" },
                metadata = { priority = 50 },
            },
            {
                definition = { id = "act.trade.farewell", intent = "FAREWELL" },
                metadata = { priority = 50 },
            },
        },

        -- 3. Patterns
        patterns = {
            {
                id = "pattern.trade.concept_farewell",
                priority = 90,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.social.farewell" } },
                emit = { intent = "FAREWELL", speechAct = "act.trade.farewell" },
            },
            {
                id = "pattern.trade.concept_greeting",
                priority = 90,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.social.greeting" } },
                emit = { intent = "GREETING", speechAct = "act.trade.greeting" },
            },
            {
                id = "pattern.trade.concept_who",
                priority = 85,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.trade.who" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_who", topic = "identity" },
            },
            {
                id = "pattern.trade.concept_summon",
                priority = 90,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.trade.summon" } },
                emit = { intent = "REQUEST", speechAct = "act.trade.summon", topic = "rendezvous", factClass = "summon" },
            },
            {
                id = "pattern.trade.concept_trader_location",
                priority = 88,
                match = { { concept = "concept.trade.trader_location" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_who", topic = "identity", factClass = "trader_location" },
            },
            {
                id = "pattern.trade.concept_destination",
                priority = 86,
                match = { { concept = "concept.trade.destination" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_whereabouts", topic = "whereabouts", factClass = "destination" },
            },
            {
                id = "pattern.trade.concept_origin",
                priority = 86,
                match = { { concept = "concept.trade.origin" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_whereabouts", topic = "whereabouts", factClass = "origin" },
            },
            {
                id = "pattern.trade.concept_settlement",
                priority = 86,
                match = { { concept = "concept.trade.settlement" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_whereabouts", topic = "whereabouts", factClass = "settlement" },
            },
            {
                id = "pattern.trade.concept_whereabouts",
                priority = 80,
                match = { { concept = "concept.trade.whereabouts" } },
                emit = { intent = "QUESTION", speechAct = "act.trade.ask_whereabouts", topic = "whereabouts", factClass = "whereabouts" },
            },
            {
                id = "pattern.trade.concept_rumors",
                priority = 75,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.trade.rumors" } },
                emit = { intent = "GOSSIP", speechAct = "act.trade.ask_rumors", topic = "rumors", factClass = "road_news" },
            },
            {
                id = "pattern.trade.concept_story",
                priority = 82,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.trade.story" } },
                emit = { intent = "GOSSIP", speechAct = "act.trade.ask_story", topic = "story", factClass = "caravan_story" },
            },
            {
                id = "pattern.trade.concept_open",
                priority = 95,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { concept = "concept.trade.open" } },
                emit = { intent = "TRADE", speechAct = "act.trade.request", topic = "trade" },
            },
            {
                id = "pattern.trade.open",
                priority = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "trade" } },
                emit = { intent = "TRADE", speechAct = "act.trade.request" },
            },
            {
                id = "pattern.trade.buy",
                priority = 90,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "buy" } },
                emit = { intent = "TRADE", speechAct = "act.trade.request" },
            },
            {
                id = "pattern.trade.sell",
                priority = 90,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "sell" } },
                emit = { intent = "TRADE", speechAct = "act.trade.request" },
            },
            {
                id = "pattern.trade.rumors",
                priority = 80,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "news" } },
                emit = { intent = "GOSSIP", speechAct = "act.trade.ask_rumors", factClass = "road_news" },
            },
            {
                id = "pattern.trade.greeting_hello",
                priority = 50,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "hello" } },
                emit = { intent = "GREETING", speechAct = "act.trade.greeting" },
            },
            {
                id = "pattern.trade.greeting_hi",
                priority = 50,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "hi" } },
                emit = { intent = "GREETING", speechAct = "act.trade.greeting" },
            },
            {
                id = "pattern.trade.farewell",
                priority = 50,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "bye" } },
                emit = { intent = "FAREWELL", speechAct = "act.trade.farewell" },
            },
            {
                id = "pattern.trade.farewell_goodbye",
                priority = 55,
                capabilitiesRequired = { TRADE_CAPABILITY },
                match = { { kind = "literal", value = "goodbye" } },
                emit = { intent = "FAREWELL", speechAct = "act.trade.farewell" },
            },
        },

        -- 4. Action Providers
        actionProviders = {
            {
                id = "DT.trade_action",
                sourceKind = "dynamic_trading",
                capabilityRequired = TRADE_CAPABILITY,
                order = 20,
                collect = function(ctx)
                    ctx = type(ctx) == "table" and ctx or {}
                    local role = ctx.traderRole or "trader"
                    if role == "guard" then return {} end
                    return {
                        {
                            id = TRADE_ACTION,
                            topic = "trade",
                            capabilityRequired = TRADE_CAPABILITY,
                            sourceKind = "dynamic_trading",
                            semanticOwner = TRADER_NAMESPACE,
                            textKey = "UI_DT_Trade",
                            fallbackText = "Trade with merchant",
                            order = 20,
                        },
                    }
                end,
            },
            {
                id = "DT.referral_action",
                sourceKind = "dynamic_trading",
                order = 25,
                collect = function(ctx)
                    ctx = type(ctx) == "table" and ctx or {}
                    local role = ctx.traderRole or "trader"
                    if role ~= "guard" then return {} end
                    return {
                        {
                            id = REFERRAL_ACTION,
                            topic = "referral",
                            sourceKind = "dynamic_trading",
            semanticOwner = "DT.guard",
                            textKey = "UI_DT_Referral",
                            fallbackText = "Ask who handles trades",
                            order = 25,
                        },
                    }
                end,
            },
            {
                id = "DT.rumors_action",
                sourceKind = "dynamic_trading",
                order = 40,
                collect = function(ctx)
                    return {
                        {
                            id = RUMORS_ACTION,
                            topic = "rumors",
                            sourceKind = "dynamic_trading",
                            semanticOwner = TRADER_NAMESPACE,
                            textKey = "UI_DT_Rumors",
                            fallbackText = "Ask for news from the road",
                            order = 40,
                        },
                    }
                end,
            },
        },

        -- 5. Dialogue Blocks (strictly scoped to active DT.trade capability)
        dialogueBlocks = {
            ["dt_block_greeting_friend"] = {
                category = "greeting",
                priority = 200,
                weight = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                    { field = "relationship.approval", op = ">=", value = 25 },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Greeting_Friend",
                        fallback = "Good to see you again, friend! What can I trade for you today?",
                        choices = {
                            {
                                id = "choice_trade",
                                textKey = "UI_DT_Trade",
                                fallback = "Open trade",
                                capabilityRequired = TRADE_CAPABILITY,
                                outcomes = {
                                    { id = "open_trade", responseKey = "DTCommon_Talk_Opening_Trade" },
                                },
                            },
                            {
                                id = "choice_rumors",
                                textKey = "UI_DT_Rumors",
                                fallback = "Any news from the road?",
                                outcomes = {
                                    { id = "tell_rumor", responseKey = "DTCommon_Talk_Rumors_Friend" },
                                },
                            },
                        },
                    },
                },
            },
            ["dt_block_greeting_neutral"] = {
                category = "greeting",
                priority = 100,
                weight = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                    { field = "relationship.approval", op = ">=", value = -15 },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Greeting_Neutral",
                        fallback = "Welcome. Looking to buy or sell?",
                        choices = {
                            {
                                id = "choice_trade",
                                textKey = "UI_DT_Trade",
                                fallback = "Open trade",
                                capabilityRequired = TRADE_CAPABILITY,
                                outcomes = {
                                    { id = "open_trade", responseKey = "DTCommon_Talk_Opening_Trade" },
                                },
                            },
                        },
                    },
                },
            },
            ["dt_block_greeting_wary"] = {
                category = "greeting",
                priority = 50,
                weight = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Greeting_Wary",
                        fallback = "Keep your hands where I can see them. Make it quick.",
                        choices = {
                            {
                                id = "choice_trade",
                                textKey = "UI_DT_Trade",
                                fallback = "Let's trade",
                                capabilityRequired = TRADE_CAPABILITY,
                                outcomes = {
                                    { id = "open_trade", responseKey = "DTCommon_Talk_Opening_Trade" },
                                },
                            },
                        },
                    },
                },
            },
            ["dt_block_greeting_guard"] = {
                category = "greeting",
                priority = 40,
                weight = 100,
                gates = {
                    { field = "traderRole", op = "==", value = "guard" },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Greeting_Guard",
                        fallback = "I am only here to keep watch. What do you need?",
                    },
                },
            },
            ["dt_block_rumors_friend"] = {
                category = "rumor",
                priority = 200,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                    { field = "relationship.approval", op = ">=", value = 20 },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Rumors_Friend",
                        fallback = "Between you and me, word is the northern supply lines are drying up. Stock up on ammo while you can.",
                    },
                },
            },
            ["dt_block_rumors_neutral"] = {
                category = "rumor",
                priority = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Rumors_Neutral",
                        fallback = "The roads are rough. More infected moving through the valley every week.",
                    },
                },
            },
            ["dt_block_farewell_friend"] = {
                category = "farewell",
                priority = 200,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                    { field = "relationship.approval", op = ">=", value = 20 },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Farewell_Friend",
                        fallback = "Safe travels out there, friend. Until our next deal.",
                    },
                },
            },
            ["dt_block_farewell_neutral"] = {
                category = "farewell",
                priority = 100,
                capabilitiesRequired = { TRADE_CAPABILITY },
                gates = {
                    { field = "capabilities." .. TRADE_CAPABILITY, op = "==", value = true },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Farewell_Neutral",
                        fallback = "Watch your back out there.",
                    },
                },
            },
            ["dt_block_who_trader"] = {
                category = "identity",
                priority = 100,
                weight = 100,
                gates = {
                    { field = "traderRole", op = "!=", value = "guard" },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Identity_Trader",
                        fallback = "I'm the caravan trader. If you need supplies, weapons, or provisions, I'm the one to talk to.",
                    },
                },
            },
            ["dt_block_who_guard"] = {
                category = "identity",
                priority = 100,
                weight = 100,
                gates = {
                    { field = "traderRole", op = "==", value = "guard" },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Identity_Guard",
                        fallback = "I'm on security detail. Keep your weapons lowered and speak to the merchant for business.",
                    },
                },
            },
            ["dt_block_whereabouts_friend"] = {
                category = "whereabouts",
                priority = 200,
                weight = 100,
                gates = {
                    { field = "relationship.approval", op = ">=", value = 20 },
                },
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Whereabouts_Friend",
                        fallback = "I can check our route logs and road reports for you, friend.",
                    },
                },
            },
            ["dt_block_whereabouts_neutral"] = {
                category = "whereabouts",
                priority = 100,
                weight = 100,
                gates = {},
                entryNode = "opening",
                nodes = {
                    opening = {
                        textKey = "DTCommon_Talk_Whereabouts_Neutral",
                        fallback = "Route information depends on current road conditions and confirmed contracts.",
                    },
                },
            },
        },
    }

    local generatedPack
    if GeneratedRegistry then
        for _, candidate in ipairs(GeneratedRegistry.PACKS or {}) do
            if type(candidate) == "table"
                and candidate.id == Pack.PACK_ID
            then
                generatedPack = candidate
                break
            end
        end
    end
    if generatedPack then
        packSpec.concepts = generatedPack.concepts or {}
        packSpec.speechActs = generatedPack.speechActs or {}
        packSpec.patterns = generatedPack.patterns or {}
    end

    -- Core's IR contract keeps intent and speechAct aligned. The pack still
    -- registers Dynamic Trading-specific speech-act IDs as metadata above,
    -- but emitted runtime turns use the normalized public act so the shared
    -- ActorConversationService can validate and process them.
    for _, pattern in ipairs(packSpec.patterns or {}) do
        if type(pattern) == "table" and type(pattern.emit) == "table"
            and pattern.emit.intent ~= nil
        then
            pattern.emit.speechAct = pattern.emit.intent
        end
    end

    local registered, reason = Semantics.RegisterPack(packSpec)
    if not registered then
        print("[DT][WARN] semantic_pack_registration_failed reason=" .. tostring(reason))
        return false, reason
    end
    print("[DT][INFO] semantic_pack_registered id=" .. Pack.PACK_ID)
    Pack._registered = true
    return true
end

function Pack.Register()
    Pack._registered = false
    return registerPack()
end

function Pack.Unregister()
    local Semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    if not Semantics or not Semantics.PackRegistry then
        return false, "core_semantics_unavailable"
    end
    local ok, err = Semantics.PackRegistry.UnregisterPack(Pack.PACK_ID)
    if ok then
        Pack._registered = false
    end
    return ok, err
end

function Pack.Init()
    local Semantics = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    local isRegistered = Semantics and Semantics.PackRegistry and Semantics.PackRegistry.GetPack(Pack.PACK_ID) ~= nil
    if not Pack._registered or not isRegistered then
        return registerPack()
    end
    return true
end

Pack.Init()

return Pack
