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

        -- 1-3. Concepts, Speech Acts, and Patterns are sourced strictly from
        -- GeneratedSemanticRegistry (Packs/Dialogue/Trading.lua) and DTCommon/Conversation/Topics/*.lua.
        concepts = {},
        speechActs = {},
        patterns = {},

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
                            fallbackText = "I'd like to see what you're selling.",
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
                            fallbackText = "I'm looking to buy something.",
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
    local okConvo, convoPack = pcall(require, "DTCommon/Conversation/Pack")
    if okConvo and type(convoPack) == "table" and type(convoPack.Register) == "function" then
        convoPack.Register({ force = true })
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
    local okConvo, convoPack = pcall(require, "DTCommon/Conversation/Pack")
    if okConvo and type(convoPack) == "table" and type(convoPack.Unregister) == "function" then
        convoPack.Unregister()
    end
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
