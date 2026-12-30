-- 100% Real-Lua Trader Conversation Engine for trading_sandbox.
-- Runs the actual DTCommon Dialogue packs, DTCommon_TraderConvoTopics,
-- DTCommon_TraderConvoStockQA, DTCommon_TraderDialogueLines, and
-- PsychopatzCore ConvoEngine TopicRegistry / Dialogue directly from disk.

local M = {}

local _sessions = {}
local _loaded = false
local _Dialogue = nil
local _tradeExecutor = nil
local _stateGetter = nil
local _giftExecutor = nil

function M.SetTradeExecutor(fn)
    _tradeExecutor = type(fn) == "function" and fn or nil
end

function M.SetTradeHooks(tradeFn, stateFn, giftFn)
    _tradeExecutor = type(tradeFn) == "function" and tradeFn or _tradeExecutor
    _stateGetter = type(stateFn) == "function" and stateFn or _stateGetter
    _giftExecutor = type(giftFn) == "function" and giftFn or _giftExecutor
end

local function listLuaFiles(dir)
    local out = {}
    local p = io.popen('find "' .. dir .. '" -type f -name "*.lua" 2>/dev/null | sort')
    if not p then return out end
    for line in p:lines() do out[#out + 1] = line end
    p:close()
    return out
end

function M.Init(coreRepo, dtRepo)
    if _loaded then return true end
    _loaded = true
    -- Ensure PZ globals exist for client conversation modules
    _G.getText = _G.getText or function(k) return tostring(k or "") end
    _G.getTextOrNull = _G.getTextOrNull or function() return nil end
    _G.ZombRand = _G.ZombRand or function(a, b)
        if b then return a end
        return 0
    end

    -- Load Core + DTCommon self-registering Dialogue packs + Real Social NLU
    local okD, dMod = pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
    if okD and type(dMod) == "table" then _Dialogue = dMod end
    pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
    pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
    pcall(require, "PsychopatzCore/ConvoEngine/Foundation")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
    pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals")
    pcall(require, "PsychopatzCore/Actors/PsychopatzActorRendezvous")
    pcall(require, "PsychopatzCore/Actors/PsychopatzSocialPromises")

    local dialogueDirs = {
        coreRepo .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/PsychopatzCore/Dialogue/Social",
        dtRepo .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social",
        dtRepo .. "/Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Stories",
    }
    for _, d in ipairs(dialogueDirs) do
        for _, path in ipairs(listLuaFiles(d)) do
            local rel = path:match("/media/lua/shared/(.+)%.lua$")
            if rel then pcall(require, rel) end
        end
    end

    pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
    pcall(require, "DTCommon/DTCommon_SemanticPack")
    if DTCommon.SemanticPack and type(DTCommon.SemanticPack.Init) == "function" then
        pcall(DTCommon.SemanticPack.Init)
    end
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoContext")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoTopics")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoIdentity")
    pcall(require, "DTCommon/DTCommon_TraderAdvertiser")
    pcall(require, "DTCommon/DTCommon_TraderConversation_Nodes")
    return true
end

local function buildLiveConvoContext(traderID, rec, session)
    local ArchReg = DTCommon.TraderArchetypes
    local Wealth = DTCommon.CaravanWealth
    local arch = ArchReg and ArchReg.Get(rec.sp) or nil
    local wState = Wealth and Wealth.Get(rec) or nil
    local sid = rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID) or "sb_commercial"
    local placeNames = {
        sb_refugee = "Dixie Refugee Camp",
        sb_commercial = "West Point Crossroads",
        sb_farm = "Riverside Farmlands",
        sb_industrial = "Muldraugh Railyard",
        sb_military = "March Ridge Outpost",
    }
    -- Pull live relationship projection from PsychopatzCore.Actors when available
    local rel = session.relationship
    local Policy = DTCommon and DTCommon.CoreActorPolicy or nil
    local player = _G.getPlayer and _G.getPlayer() or nil
    if Policy and type(Policy.QuerySocialProjection) == "function" and player then
        local okS, proj = pcall(Policy.QuerySocialProjection, rec, player)
        if okS and type(proj) == "table" and proj.exists then
            rel = {
                approval = tonumber(proj.approval) or 0,
                respect = tonumber(proj.respect) or 0,
                familiarity = tonumber(proj.familiarity) or 0,
                trust = tonumber(proj.approval) or 0,
                bond = tonumber(proj.respect) or 0,
                tier = proj.tier or proj.stance or "neutral",
            }
            session.relationship = rel
        end
    end
    local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
    local demInfo = DemMod and type(DemMod.Resolve) == "function" and DemMod.Resolve(rec, player) or nil
    local wmMod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.WorkingMemory or nil
    if not session.workingMemory and wmMod and type(wmMod.New) == "function" then
        session.workingMemory = wmMod.New()
    end
    local chan = session.channel == "radio" and "radio" or "in_person"
    local app = tonumber(rel and rel.approval) or 0
    local bondClass = (app >= 35 and "friend") or (app >= 10 and "acquaintance") or (app <= -15 and "hostile") or "stranger"
    return {
        traderID = traderID,
        actorID = (rec.ca and rec.ca.actorID) or traderID,
        record = rec,
        isTrader = true,
        traderRole = "merchant",
        role = "merchant",
        worldRole = rec.ca and rec.ca.worldRole or "roaming",
        conversationMode = chan,
        mode = chan,
        channel = chan,
        surface = chan == "radio" and "radio" or "full",
        settlementID = sid,
        settlementName = placeNames[sid] or "Knox Country",
        archetypeID = rec.sp or "general",
        archetypeLabel = arch and arch.label or "Merchant",
        knowledge = session.knowledge,
        relationship = rel,
        workingMemory = session.workingMemory,
        player = player,
        voiceRegister = demInfo and demInfo.voiceRegister or "mercantile",
        feelingFamily = demInfo and demInfo.feelingFamily or "baseline",
        feeling = demInfo and demInfo.feeling or "calm",
        bondClass = bondClass,
        canonicalName = rec.n or traderID,
        displayName = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
    }
end

local function describeBusinessDiegetic(traderID, ctx)
    local Topics = DTCommon.TraderConvoTopics
    if Topics and type(Topics.BusinessStatusResponse) == "function" then
        local ok, reply = pcall(Topics.BusinessStatusResponse, traderID, ctx)
        if ok and type(reply) == "string" and reply ~= "" then
            return reply, "Topics.BusinessStatusResponse (dt.trader.operations)"
        end
    end
    return "Keeping the shelves turning one stop at a time. Good gear and steady trades keep us on the road.", "fallback"
end

local function classifySocialAct(rawText)
    local lower = string.lower(tostring(rawText or "")):gsub("^%s+", ""):gsub("%s+$", "")
    if lower == "" then return nil, nil end

    -- 1. Try real PsychopatzCore SocialNLU parser first
    local sem = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU or nil
    if sem and type(sem.Parse) == "function" then
        local okP, parsed = pcall(sem.Parse, rawText)
        if okP and type(parsed) == "table" then
            local act = tostring(parsed.speechAct or parsed.intent or "")
            local actL = string.lower(act)
            if string.find(actL, "threat", 1, true) then return "threat", "SocialNLU:" .. act end
            if string.find(actL, "insult", 1, true) or string.find(actL, "profan", 1, true) or string.find(actL, "hostil", 1, true) then
                return "insult", "SocialNLU:" .. act
            end
            if string.find(actL, "apolog", 1, true) then return "apology", "SocialNLU:" .. act end
            if string.find(actL, "flirt", 1, true) then return "flirt", "SocialNLU:" .. act end
            if string.find(actL, "comfort", 1, true) then return "comfort", "SocialNLU:" .. act end
            if string.find(actL, "joke", 1, true) then return "joke", "SocialNLU:" .. act end
            if string.find(actL, "brag", 1, true) then return "brag", "SocialNLU:" .. act end
            if string.find(actL, "mock", 1, true) then return "mock", "SocialNLU:" .. act end
            if string.find(actL, "confess", 1, true) then return "confess", "SocialNLU:" .. act end
            if string.find(actL, "compliment", 1, true) or string.find(actL, "praise", 1, true) then
                return "compliment", "SocialNLU:" .. act
            end
            if string.find(actL, "gratitude", 1, true) or string.find(actL, "thank", 1, true) then
                return "gratitude", "SocialNLU:" .. act
            end
        end
    end

    -- 2. Grounded fallback patterns for common profanity/threats/apologies/social banter
    for _, pat in ipairs({ "kill you", "shoot you", "rob you", "bash your", "beat you", "mug you", "hand over everything" }) do
        if string.find(lower, pat, 1, true) then return "threat", "SocialPattern:threat" end
    end
    for _, pat in ipairs({ "fuck", "shit", "bitch", "asshole", "bastard", "idiot", "moron", "dumbass", "screw you", "shut up", "scammer", "ripoff", "rip off", "crook", "prices are garbage", "go to hell", "piss off", "stupid", "loser" }) do
        if string.find(lower, pat, 1, true) then return "insult", "SocialPattern:insult" end
    end
    for _, pat in ipairs({ "sorry", "apologize", "my bad", "forgive me", "didn't mean", "didnt mean", "start fresh" }) do
        if string.find(lower, pat, 1, true) then return "apology", "SocialPattern:apology" end
    end
    for _, pat in ipairs({ "you're cute", "you are cute", "pretty cute", "really cute", "so cute", "charming", "looking good", "sweetheart", "handsome", "gorgeous", "buy you a drink", "date me" }) do
        if string.find(lower, pat, 1, true) then return "flirt", "SocialPattern:flirt" end
    end
    for _, pat in ipairs({ "hang in there", "gonna be okay", "i got your back", "i've got your back", "you're safe", "don't worry", "dont worry", "we'll get through" }) do
        if string.find(lower, pat, 1, true) then return "comfort", "SocialPattern:comfort" end
    end
    for _, pat in ipairs({ "hear a joke", "tell me a joke", "here's a joke", "got a joke", "just teasing", "lighten up", "no more taxes", "knock knock" }) do
        if string.find(lower, pat, 1, true) then return "joke", "SocialPattern:joke" end
    end
    for _, pat in ipairs({ "i took down", "i cleared out", "by myself", "single-handedly", "unstoppable", "handled it myself" }) do
        if string.find(lower, pat, 1, true) then return "brag", "SocialPattern:brag" end
    end
    for _, pat in ipairs({ "i have to admit", "i need to confess", "i have to confess", "i gotta confess", "i lied earlier", "i owe you the truth" }) do
        if string.find(lower, pat, 1, true) then return "confess", "SocialPattern:confess" end
    end
    for _, pat in ipairs({ "thank", "appreciate it", "much obliged", "cheers" }) do
        if string.find(lower, pat, 1, true) then return "gratitude", "SocialPattern:gratitude" end
    end
    for _, pat in ipairs({ "awesome", "great trader", "best trader", "good stock", "love your", "you're great", "youre great", "respect you", "nice gear", "good work" }) do
        if string.find(lower, pat, 1, true) then return "compliment", "SocialPattern:compliment" end
    end
    for _, pat in ipairs({ "how are you", "how're you", "how you holding", "stay safe", "what's up", "whats up", "hello", "hey there", "hi ", "good morning", "good evening" }) do
        if string.find(lower, pat, 1, true) or lower == "hi" or lower == "hey" then
            return "smalltalk", "SocialPattern:smalltalk"
        end
    end
    return nil, nil
end

local function buildChoicesForSession(traderID, rec, session)
    local Topics = DTCommon.TraderConvoTopics
    local Dialogue = _Dialogue or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue) or nil
    local ctx = buildLiveConvoContext(traderID, rec, session)
    local choices = {}

    choices[#choices + 1] = {
        id = "open_trade",
        label = "Let's trade.",
        utterance = "Let's see what you've got to trade.",
        opensTrade = true,
        handler = function()
            if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.trade_ops") then
                local line = Dialogue.Select("dt.trader.trade_ops", { topic = "open_trade", actorID = ctx.actorID })
                if type(line) == "string" and line ~= "" then return line end
            end
            return "Sure thing - take a look at what I've got laid out."
        end,
    }

    -- Contextual quick-deal choice when the player just asked about a specific item!
    if type(session.lastDiscussedItem) == "table" and session.lastDiscussedItem.fullType then
        local ld = session.lastDiscussedItem
        local priceStr = ld.unitPrice and (" (~$" .. tostring(ld.unitPrice) .. ")") or ""
        if ld.side == "buy" then
            choices[#choices + 1] = {
                id = "quick_buy_discussed",
                label = "I'll take one " .. tostring(ld.displayName) .. priceStr,
                utterance = "I'll take one " .. tostring(ld.displayName) .. ".",
                executesQuickTrade = true,
                handler = function()
                    if not _tradeExecutor then
                        return "Open my pack and we'll settle it up.", "fallback"
                    end
                    local res = _tradeExecutor(traderID, { { fullType = ld.fullType, quantity = 1 } }, {}, false)
                    session.lastDiscussedItem = nil
                    return res, "QuickTrade:BUY"
                end,
            }
        elseif ld.side == "sell" then
            local q = math.max(1, tonumber(ld.qty) or 1)
            local qLbl = q > 1 and (tostring(q) .. "x " .. tostring(ld.displayName)) or tostring(ld.displayName)
            choices[#choices + 1] = {
                id = "quick_sell_discussed",
                label = "Sell my " .. qLbl .. priceStr,
                utterance = "Alright, take my " .. qLbl .. ".",
                executesQuickTrade = true,
                handler = function()
                    if not _tradeExecutor then
                        return "Hand it over in trade and I'll pay you out.", "fallback"
                    end
                    local res = _tradeExecutor(traderID, {}, { { fullType = ld.fullType, quantity = q } }, false)
                    session.lastDiscussedItem = nil
                    return res, "QuickTrade:SELL"
                end,
            }
        end
    end

    -- Contextual chips returned by StockQA or Ad Callback (Hold, Ask to Source, Why so expensive?, Price check)
    if type(session.contextualChoices) == "table" then
        for i = 1, math.min(3, #session.contextualChoices) do
            local cc = session.contextualChoices[i]
            if type(cc) == "table" and (cc.label or cc.text) and cc.utterance then
                local cid = "ctx_chip_" .. tostring(i)
                local utt = tostring(cc.utterance)
                choices[#choices + 1] = {
                    id = cid,
                    label = tostring(cc.label or cc.text),
                    utterance = utt,
                    routeAsSay = true,
                }
            end
        end
    end

    choices[#choices + 1] = {
        id = "trader_deals",
        label = "What's on special?",
        utterance = "What are you advertising today?",
        routeAsSay = true,
    }

    choices[#choices + 1] = {
        id = "stock_query",
        label = "What do you have in stock?",
        utterance = "What items do you sell?",
        handler = function()
            local StockQA = DTCommon.TraderConvoStockQA
            if StockQA and type(StockQA.AnswerStockQuery) == "function" then
                local ok, reply, meta, chips = pcall(StockQA.AnswerStockQuery, traderID, "What items do you sell?", ctx)
                if ok and type(reply) == "string" and reply ~= "" then
                    if type(meta) == "table" and meta.fullType then session.lastDiscussedItem = meta end
                    session.contextualChoices = type(chips) == "table" and chips or {}
                    return reply, "StockQA.AnswerStockQuery"
                end
            end
            return "I've got a mix of " .. tostring(ctx.archetypeLabel) .. " gear in the pack."
        end,
    }

    choices[#choices + 1] = {
        id = "buying_policy",
        label = "What are you buying?",
        utterance = "What are you looking to buy off folks right now?",
        handler = function()
            if Topics and type(Topics.BuyingPolicyResponse) == "function" then
                local ok, reply = pcall(Topics.BuyingPolicyResponse, traderID, ctx, nil)
                if ok and type(reply) == "string" and reply ~= "" then return reply end
            end
            return "I stick mostly to " .. tostring(ctx.archetypeLabel) .. " supplies."
        end,
    }

    choices[#choices + 1] = {
        id = "standing_upgrades",
        label = "How's business holding up?",
        utterance = "How's business holding up? Need any gear or help out here?",
        handler = function()
            local reply, src = describeBusinessDiegetic(traderID, ctx)
            return reply, src
        end,
    }

    choices[#choices + 1] = {
        id = "market_rumors",
        label = "Heard any market rumors?",
        utterance = "What's short or moving fast around here lately?",
        handler = function()
            if Topics and type(Topics.MarketRumorResponse) == "function" then
                local ok, reply = pcall(Topics.MarketRumorResponse, traderID, ctx)
                if ok and type(reply) == "string" and reply ~= "" then return reply end
            end
            if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.market_rumors") then
                local line = Dialogue.Select("dt.trader.market_rumors", { actorID = ctx.actorID })
                if type(line) == "string" and line ~= "" then return line end
            end
            return "Prices have been jumpy all week across Knox Country."
        end,
    }

    choices[#choices + 1] = {
        id = "road_news",
        label = "Any news from the road?",
        utterance = "Seen anything out on the roads?",
        handler = function()
            if Topics and type(Topics.NewsResponse) == "function" then
                local ok, reply = pcall(Topics.NewsResponse, traderID)
                if ok and type(reply) == "string" and reply ~= "" then return reply end
            end
            if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.road_news") then
                local line = Dialogue.Select("dt.trader.road_news", { actorID = ctx.actorID })
                if type(line) == "string" and line ~= "" then return line end
            end
            return "Roads are rough, keep your eyes open past the crossroads."
        end,
    }

    if not session.knowledge.nameKnown then
        choices[#choices + 1] = {
            id = "ask_name",
            label = "Who are you? (Introduce yourself)",
            utterance = "Name's Survivor. Who am I dealing with?",
            handler = function()
                session.knowledge.nameKnown = true
                return "Name's " .. tostring(rec.n or traderID) .. ". I run a " .. tostring(ctx.archetypeLabel) .. " line out here."
            end,
        }
    else
        choices[#choices + 1] = {
            id = "ask_route",
            label = "Where are you headed next?",
            utterance = "Where's your route taking you from here?",
            handler = function()
                if Topics and type(Topics.DestinationResponse) == "function" then
                    local ok, r1 = pcall(Topics.DestinationResponse, rec)
                    local ok2, r2 = pcall(Topics.OriginResponse, rec)
                    if ok and r1 then
                        return tostring(r1) .. ((ok2 and r2) and (" " .. tostring(r2)) or "")
                    end
                end
                return "Working the " .. tostring(ctx.settlementName) .. " loop for now."
            end,
        }
    end

    choices[#choices + 1] = {
        id = "farewell",
        label = "Catch you later.",
        utterance = "Take care out there. I'll catch you later.",
        handler = function()
            if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.farewell") then
                local line = Dialogue.Select("dt.trader.farewell", { actorID = ctx.actorID })
                if type(line) == "string" and line ~= "" then return line end
            end
            return "Stay safe on the road."
        end,
    }

    return choices
end

local function serializeChoices(choices)
    local out = {}
    for i = 1, #choices do
        out[#out + 1] = {
            id = choices[i].id,
            label = choices[i].label,
            utterance = choices[i].utterance,
            opensTrade = choices[i].opensTrade == true,
        }
    end
    return out
end

function M.Open(traderID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end

    local session = _sessions[traderID]
    if not session then
        session = {
            traderID = traderID,
            knowledge = { nameKnown = true, occupationKnown = true, factionKnown = false },
            relationship = { approval = 0, respect = 0, familiarity = 0, trust = 0, bond = 0 },
            history = {},
        }
        _sessions[traderID] = session
    end

    local Dialogue = _Dialogue or (PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue) or nil
    local ctx = buildLiveConvoContext(traderID, rec, session)
    local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
    local player = _G.getPlayer and _G.getPlayer() or nil
    local demInfo = DemMod and type(DemMod.Resolve) == "function" and DemMod.Resolve(rec, player) or nil
    local standInfo = DemMod and type(DemMod.ResolveStanding) == "function" and DemMod.ResolveStanding(rec, player) or nil
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil

    local greeting = nil
    local poolUsed = "fallback"
    local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
    if standInfo and standInfo.lockedOut and okDL and type(DL.FormatSocialReaction) == "function" then
        greeting = DL.FormatSocialReaction({ outcome = "insult_fed_up", demeanor = demInfo, fedUp = true }, standInfo, traderID .. ":open_cut")
        poolUsed = "social.act.insult(cutoff)"
    elseif standInfo and standInfo.id == "favorite" and okDL and type(DL.FormatSocialReaction) == "function" then
        greeting = DL.FormatSocialReaction({ outcome = "favorite_greeting", demeanor = demInfo }, standInfo, traderID .. ":open_fav")
        poolUsed = "actor.opening.lead(favorite)"
    end
    local Wealth = DTCommon and DTCommon.CaravanWealth or nil
    local wState = Wealth and type(Wealth.Get) == "function" and Wealth.Get(rec) or nil
    if not greeting and wState and wState.wornBags and #wState.wornBags > 0 and (tonumber(wState.turnover) or 0) > 0 then
        greeting = "Good seeing you again - still putting that pack you sold me to good use. Looking to trade?"
        poolUsed = "callback.bag_upgrade"
    elseif not greeting and wState and wState.coldStorage == true and (tonumber(wState.turnover) or 0) > 0 then
        greeting = "That cooler you traded me is already earning its keep on the road. Need anything from my stock?"
        poolUsed = "callback.cooler_upgrade"
    end
    if not greeting and Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("actor.opening.lead") then
        local openCtx = {
            actorID = ctx.actorID,
            role = "trader",
            channel = "in_person",
            archetype = ctx.archetypeID,
            familiarity = (ctx.relationship and (ctx.relationship.familiarity or 0) >= 5) and "acquaintance" or "stranger",
            voiceRegister = demInfo and demInfo.voiceRegister or "mercantile",
            socialStyle = demInfo and demInfo.socialStyle or "neutral",
        }
        if Feeling and type(demInfo) == "table" then
            Feeling.ApplyToDialogueContext(openCtx, demInfo)
            local composed, _, openerVid = Feeling.ComposeWithOpener("actor.opening.lead", openCtx, nil, traderID .. ":open")
            if type(composed) == "string" and composed ~= "" then
                greeting = composed
                poolUsed = openerVid and ("feeling.opener+actor.opening.lead") or "actor.opening.lead"
            end
        else
            greeting = Dialogue.Select("actor.opening.lead", openCtx)
            if type(greeting) == "string" and greeting ~= "" then poolUsed = "actor.opening.lead" end
        end
    end
    if type(greeting) ~= "string" or greeting == "" then
        greeting = "Easy there. " .. tostring(rec.n or "Trader") .. " - " .. tostring(ctx.archetypeLabel) .. ". Looking to buy or sell?"
    end

    local choices = buildChoicesForSession(traderID, rec, session)
    session._liveChoices = choices
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "CONVO",
            label = "Convo.Open",
            detail = "pool=" .. poolUsed .. " | rel(app=" .. tostring(ctx.relationship.approval or 0)
                .. ", fam=" .. tostring(ctx.relationship.familiarity or 0) .. ")",
            ms = dtMs,
        },
    }
    if demInfo and demInfo.trace then
        trace[#trace + 1] = { kind = "FEELING", label = "Feeling.Resolve", detail = demInfo.trace, ms = 0 }
    end
    return {
        traderID = traderID,
        speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
        archetypeLabel = ctx.archetypeLabel,
        greeting = greeting,
        choices = serializeChoices(choices),
        trace = trace,
    }
end

function M.Choose(traderID, choiceID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = _sessions[traderID]
    if not session then
        M.Open(traderID)
        session = _sessions[traderID]
    end
    local choices = buildChoicesForSession(traderID, rec, session)
    if choiceID == "apologize_to_trader" then
        return M.Say(traderID, "Look, I'm sorry - let's start fresh.")
    end
    local chosen = nil
    for i = 1, #choices do
        if choices[i].id == choiceID then
            chosen = choices[i]
            break
        end
    end
    if not chosen then return nil, "choice_not_found:" .. tostring(choiceID) end
    if chosen.routeAsSay == true then
        return M.Say(traderID, chosen.utterance or chosen.label)
    end
    local reply, src = chosen.handler()
    local nextChoices = buildChoicesForSession(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    if type(reply) == "table" and chosen.executesQuickTrade then
        local beat = reply.spokenBeat or {}
        local traceOut = reply.trace or {}
        traceOut[#traceOut + 1] = { kind = "CONVO", label = "QuickTradeChoice:" .. tostring(choiceID), detail = tostring(src), ms = dtMs }
        return {
            traderID = traderID,
            choiceID = choiceID,
            playerSay = beat.playerLine or chosen.utterance or chosen.label,
            npcSay = beat.npcLine or reply.reactionLine or "Deal's done.",
            speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
            choices = serializeChoices(nextChoices),
            tradeResult = reply,
            tradeState = reply.tradeState,
            trace = traceOut,
        }
    end
    return {
        traderID = traderID,
        choiceID = choiceID,
        playerSay = chosen.utterance or chosen.label,
        npcSay = tostring(reply or "..."),
        opensTrade = chosen.opensTrade == true,
        speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
        choices = serializeChoices(nextChoices),
        trace = {
            {
                kind = "CONVO",
                label = "Choice:" .. tostring(choiceID),
                detail = "handler=" .. tostring(src or choiceID),
                ms = dtMs,
            },
        },
    }
end

function M.Say(traderID, rawText)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = _sessions[traderID]
    if not session then
        M.Open(traderID)
        session = _sessions[traderID]
    end
    local text = tostring(rawText or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "empty_message" end

    local lower = string.lower(text)
    local ctx = buildLiveConvoContext(traderID, rec, session)
    local StockQA = DTCommon.TraderConvoStockQA
    local Match = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match")
        and require("DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match") or nil
    local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.WorkingMemory or nil
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    local reply = nil
    local source = "fallback"
    local extraTraces = {}
    session.contextualChoices = {}

    -- -1. WorkingMemory multi-turn carryover ("how many left?", "how much for all of them?",
    --     "why so expensive?", "what about 9mm?", "swap my axe for it?", "hold those", "keep an eye out for one")
    local effText = text
    local preTopic = nil
    if WM and type(WM.PreResolve) == "function" and type(session.workingMemory) == "table" then
        local okPre, pre = pcall(WM.PreResolve, session.workingMemory, text, ctx)
        if okPre and type(pre) == "table" then
            effText = tostring(pre.rewrittenText or text)
            preTopic = pre.topic
            extraTraces[#extraTraces + 1] = {
                kind = "WM",
                label = "WorkingMemory.PreResolve -> " .. tostring(pre.kind or preTopic),
                detail = 'rewritten="' .. effText .. '"',
                ms = 0,
            }
        end
    end
    local effLower = string.lower(effText)

    -- 0. Social speech acts (insults, threats, apologies, compliments, thanks, smalltalk)
    local socialAct, socialSrc = classifySocialAct(text)
    if socialAct then
        local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
        local player = _G.getPlayer and _G.getPlayer() or nil
        local actRes = DemMod and type(DemMod.ApplySocialAct) == "function"
            and DemMod.ApplySocialAct(rec, player, socialAct) or nil
        local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
        local socialReply = (okDL and type(DL) == "table" and type(DL.FormatSocialReaction) == "function" and actRes)
            and DL.FormatSocialReaction(actRes, actRes.after, tostring(traderID) .. ":" .. tostring(text))
            or "Watch how you talk out here."
        local dtMs = math.floor((os.clock() - t0) * 10000) / 10
        local traceOut = {
            {
                kind = "SOCIAL",
                label = tostring(socialSrc or socialAct) .. " -> " .. tostring(actRes and actRes.actType or socialAct),
                detail = actRes and string.format(
                    "app %+d (->%d) | res %+d | standing=%s | priceMod=%+d%% | pool=%s",
                    actRes.dApproval or 0, actRes.after.approval or 0, actRes.dRespect or 0,
                    tostring(actRes.after.label), tonumber(actRes.after.pricePercent) or 0,
                    tostring(actRes.poolID or "social.act")
                ) or socialAct,
                ms = dtMs,
            },
        }
        if actRes and actRes.feelingTrace then
            traceOut[#traceOut + 1] = {
                kind = "FEELING",
                label = "Feeling.Transition",
                detail = actRes.feelingTrace,
                ms = 0,
            }
        end
        local nextChoices = buildChoicesForSession(traderID, rec, session)
        if actRes and actRes.after and actRes.after.lockedOut then
            table.insert(nextChoices, 1, {
                id = "apologize_to_trader",
                label = "Look, I'm sorry - let's start fresh.",
                utterance = "Look, I'm sorry - let's start fresh.",
            })
        end
        return {
            traderID = traderID,
            playerSay = text,
            npcSay = socialReply,
            source = socialSrc or socialAct,
            speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
            choices = serializeChoices(nextChoices),
            tradeState = _stateGetter and _stateGetter(traderID) or nil,
            trace = traceOut,
        }
    end

    -- 0.5. Lockout gate: if the trader cut the player off, refuse stock/trade chat until apologized.
    do
        local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
        local player = _G.getPlayer and _G.getPlayer() or nil
        local standInfo = DemMod and type(DemMod.ResolveStanding) == "function" and DemMod.ResolveStanding(rec, player) or nil
        local demInfo = DemMod and type(DemMod.Resolve) == "function" and DemMod.Resolve(rec, player) or nil
        if standInfo and standInfo.lockedOut then
            local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
            local cutLine = (okDL and type(DL) == "table" and type(DL.FormatSocialReaction) == "function")
                and DL.FormatSocialReaction({ outcome = "insult_fed_up", demeanor = demInfo, fedUp = true }, standInfo, tostring(traderID) .. ":locked:" .. tostring(text))
                or "Pack's zipped until you learn some manners. Apologize or move along."
            local nextChoices = {
                {
                    id = "apologize_to_trader",
                    label = "Look, I'm sorry - let's start fresh.",
                    utterance = "Look, I'm sorry - let's start fresh.",
                },
                {
                    id = "farewell",
                    label = "Catch you later.",
                    utterance = "Catch you later.",
                },
            }
            local dtMs = math.floor((os.clock() - t0) * 10000) / 10
            return {
                traderID = traderID,
                playerSay = text,
                npcSay = cutLine,
                source = "LockoutGate",
                lockedOut = true,
                speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
                choices = serializeChoices(nextChoices),
                tradeState = _stateGetter and _stateGetter(traderID) or nil,
                trace = {
                    { kind = "SOCIAL", label = "TradeLocked", detail = "standing=Cut Off | apology required to resume", ms = dtMs },
                },
            }
        end
    end

    -- 0a. Conversational quick-buy / quick-sell ("I'll take one", "sell them", "deal")
    local looksLikeQuickAccept = string.find(lower, "i'll take", 1, true)
        or string.find(lower, "ill take", 1, true)
        or string.find(lower, "i will take", 1, true)
        or string.find(lower, "buy one", 1, true)
        or string.find(lower, "buy it", 1, true)
        or string.find(lower, "grab one", 1, true)
        or string.find(lower, "sell them", 1, true)
        or string.find(lower, "sell it", 1, true)
        or string.find(lower, "sell my", 1, true)
        or lower == "deal"
    if looksLikeQuickAccept and type(session.lastDiscussedItem) == "table"
        and session.lastDiscussedItem.fullType and _tradeExecutor
    then
        local ld = session.lastDiscussedItem
        local buyArr = ld.side == "buy" and { { fullType = ld.fullType, quantity = 1 } } or {}
        local sellArr = ld.side == "sell" and { { fullType = ld.fullType, quantity = math.max(1, tonumber(ld.qty) or 1) } } or {}
        local tRes = _tradeExecutor(traderID, buyArr, sellArr, false)
        session.lastDiscussedItem = nil
        local beat = type(tRes) == "table" and tRes.spokenBeat or {}
        local dtMs = math.floor((os.clock() - t0) * 10000) / 10
        local traceOut = type(tRes) == "table" and tRes.trace or {}
        traceOut[#traceOut + 1] = { kind = "CONVO", label = "QuickTradeText", detail = ld.side .. " " .. tostring(ld.fullType), ms = dtMs }
        local nextChoices = buildChoicesForSession(traderID, rec, session)
        return {
            traderID = traderID,
            playerSay = beat.playerLine or text,
            npcSay = beat.npcLine or "Deal's done.",
            source = "QuickTrade:" .. tostring(ld.side),
            speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
            choices = serializeChoices(nextChoices),
            tradeResult = tRes,
            tradeState = type(tRes) == "table" and tRes.tradeState or nil,
            trace = traceOut,
        }
    end

    -- 0b. Trader Deals / Live Advertising pitch ("what are you advertising?", "got any specials?", "any deals today?")
    local looksLikeDeals = string.find(effLower, "advertis", 1, true)
        or string.find(effLower, "special", 1, true)
        or string.find(effLower, "clearance", 1, true)
        or string.find(effLower, "best deal", 1, true)
        or string.find(effLower, "any deal", 1, true)
        or string.find(effLower, "sales going", 1, true)
        or string.find(effLower, "deals are you", 1, true)
    if not reply and looksLikeDeals and Advertiser and type(Advertiser.BuildAdPitch) == "function" then
        local pitch = Advertiser.BuildAdPitch(traderID, rec, { context = ctx })
        if pitch then
            reply = pitch.dealsLine
            source = "TraderAdvertiser.BuildAdPitch(dt.trader_deals)"
            if type(pitch.featuredItem) == "table" then
                session.lastDiscussedItem = {
                    side = "buy", fullType = pitch.featuredItem.fullType,
                    displayName = pitch.featuredItem.displayName,
                    qty = pitch.featuredItem.qty, unitPrice = pitch.featuredItem.unitPrice,
                }
                if WM and type(WM.SetTradeFocus) == "function" and session.workingMemory then
                    WM.SetTradeFocus(session.workingMemory, pitch.featuredItem)
                end
                session.contextualChoices = {
                    { label = "How much for " .. tostring(pitch.featuredItem.displayName) .. "?", utterance = "How much for " .. tostring(pitch.featuredItem.displayName) .. "?" },
                    ctx.channel == "radio"
                        and { label = "Hold " .. tostring(pitch.featuredItem.displayName) .. " & head my way", utterance = "Hold " .. tostring(pitch.featuredItem.displayName) .. " and head my way" }
                        or { label = "Why is " .. tostring(pitch.featuredItem.displayName) .. " priced like that?", utterance = "Why is " .. tostring(pitch.featuredItem.displayName) .. " so expensive?" },
                }
            end
            extraTraces[#extraTraces + 1] = {
                kind = "ADVERT",
                label = "dt.trader_deals (" .. tostring(pitch.kind) .. ")",
                detail = "featured=" .. tostring(pitch.itemsText) .. (pitch.wantedText and (" | wanted=" .. tostring(pitch.wantedText)) or ""),
                ms = 0,
            }
        end
    end

    -- 0c. Radio Item Hold ("hold those bandages and head my way", "set aside ...", "reserve ...")
    local looksLikeHold = (preTopic == "radio_hold")
        or string.find(effLower, "hold ", 1, true)
        or string.find(effLower, "set aside", 1, true)
        or string.find(effLower, "reserve ", 1, true)
        or string.find(effLower, "save that", 1, true)
    if not reply and looksLikeHold then
        local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
        local focus = session.workingMemory and session.workingMemory.activeItemFocus or session.lastDiscussedItem
        if not focus or not focus.fullType then
            if StockQA and type(StockQA.AnswerStockQuery) == "function" then
                local _, fMeta = pcall(StockQA.AnswerStockQuery, traderID, effText, ctx)
                if type(fMeta) == "table" and fMeta.fullType then focus = fMeta end
            end
        end
        if type(focus) == "table" and focus.fullType and rv and type(rv.StartContract) == "function" then
            local holdQty = math.max(1, math.min(3, tonumber(focus.qty) or 1))
            local actorID = (rec.ca and rec.ca.actorID) or traderID
            rv.StartContract({
                actorID = actorID, targetID = actorID, playerKey = "player:sandbox", nowHours = 48,
                reservedItems = { { fullType = focus.fullType, displayName = focus.displayName or focus.fullType, qty = holdQty } },
            })
            reply = "Got " .. tostring(holdQty) .. "x " .. tostring(focus.displayName or focus.fullType)
                .. " tucked aside for you while I route over. It won't be sold or advertised to anyone else until we meet."
            source = "ActorRendezvous.StartContract(reservedItems)"
            extraTraces[#extraTraces + 1] = {
                kind = "HOLD",
                label = "ActorRendezvous.ReservedItems",
                detail = "locked=" .. tostring(focus.fullType) .. " x" .. tostring(holdQty) .. " (excluded from ads & other buyers)",
                ms = 0,
            }
        else
            reply = "Tell me which item in my pack you want held first, and I'll tuck it aside for our meet."
            source = "RadioHold(needs_item)"
        end
    end

    -- 0d. Sourcing Request ("keep an eye out for a sledgehammer", "can you source ...", "let me know if you find ...")
    local looksLikeSource = (preTopic == "sourcing_request")
        or string.find(effLower, "keep an eye out", 1, true)
        or string.find(effLower, "can you source", 1, true)
        or string.find(effLower, "let me know if you find", 1, true)
        or string.find(effLower, "watch out for", 1, true)
        or string.find(effLower, "ring my radio if", 1, true)
    if not reply and looksLikeSource then
        local Promises = PsychopatzCore and PsychopatzCore.SocialPromises or nil
        local app = tonumber(ctx.relationship and ctx.relationship.approval) or 0
        local wState = DTCommon.CaravanWealth and DTCommon.CaravanWealth.Get and DTCommon.CaravanWealth.Get(rec) or nil
        local trades = tonumber(wState and wState.turnover) or 0
        if app < 10 and trades < 1 then
            reply = "I only run special sourcing errands for folks I've traded with or trust a bit more. Do a deal or two with me first."
            source = "SocialPromises(SOURCING_TRUST_REQUIRED)"
            extraTraces[#extraTraces + 1] = {
                kind = "SOURCE", label = "TrustGate", detail = "approval=" .. tostring(app) .. " (<10) -> set Regular/Favorite standing or execute 1 trade", ms = 0,
            }
        else
            local subj = Match and select(1, Match.ExtractSubject(effText)) or nil
            local label = (subj and subj ~= "" and subj) or (session.workingMemory and session.workingMemory.activeItemFocus and session.workingMemory.activeItemFocus.displayName) or "rare supplies"
            local slot = Match and Match.ResolveCommerceSlot(select(2, Match.ExtractSubject(effText)), effText) or nil
            if Promises and type(Promises.RegisterSourcingRequest) == "function" then
                local actorObj = { actorID = ctx.actorID, social = { relationships = {} } }
                Promises.RegisterSourcingRequest(actorObj, "player:sandbox", {
                    label = label, cat = slot and slot.cat or nil, tag = slot and slot.tag or nil, nowHours = 48,
                })
            end
            reply = "Noted - I'll keep an eye out for " .. tostring(label) .. " on my next restock run and ring your radio if I turn one up."
            source = "SocialPromises.RegisterSourcingRequest"
            extraTraces[#extraTraces + 1] = {
                kind = "SOURCE", label = "SourcingRequestAccepted", detail = "target=" .. tostring(label) .. " | cat=" .. tostring(slot and slot.cat or "any"), ms = 0,
            }
        end
    end

    -- 0e. Price explanation ("why is water so expensive / cheap?", "why so expensive?")
    local looksLikeWhyPrice = (preTopic == "price_explain")
        or ((string.find(effLower, "why", 1, true) ~= nil)
            and (string.find(effLower, "expens", 1, true) or string.find(effLower, "cheap", 1, true)
                or string.find(effLower, "price", 1, true) or string.find(effLower, "cost", 1, true)
                or string.find(effLower, "steep", 1, true) or string.find(effLower, "high", 1, true)
                or string.find(effLower, "spike", 1, true)))
    if not reply and looksLikeWhyPrice and StockQA and type(StockQA.ExplainPrice) == "function" then
        local okP, pRes = pcall(StockQA.ExplainPrice, traderID, effText, ctx)
        if okP and type(pRes) == "string" and pRes ~= "" then
            reply = pRes
            source = "StockQA.ExplainPrice"
        end
    end

    -- 0f. Trader Finances & Capacity (with live Radio OpSec gating!)
    local looksLikeFinances = string.find(effLower, "how much cash", 1, true)
        or string.find(effLower, "cash budget", 1, true)
        or string.find(effLower, "enough cash", 1, true)
        or string.find(effLower, "room for heavy", 1, true)
        or string.find(effLower, "how much weight", 1, true)
        or string.find(effLower, "how full is your pack", 1, true)
    if not reply and looksLikeFinances and StockQA and type(StockQA.EvaluateFinancesAndCapacity) == "function" then
        local okF, fRes = pcall(StockQA.EvaluateFinancesAndCapacity, traderID, ctx)
        if okF and type(fRes) == "table" and type(fRes.text) == "string" then
            reply = fRes.text
            source = "StockQA.EvaluateFinancesAndCapacity(" .. tostring(fRes.branch or "OK") .. ")"
        end
    end

    -- 0g. Crew Expertise ("what's your crew running?", "crew specialties")
    local looksLikeCrew = string.find(effLower, "crew running", 1, true)
        or string.find(effLower, "crew specialt", 1, true)
        or string.find(effLower, "caravan crew", 1, true)
        or string.find(effLower, "skills in your caravan", 1, true)
    if not reply and looksLikeCrew and StockQA and type(StockQA.DescribeCrewExpertise) == "function" then
        local okC, cRes = pcall(StockQA.DescribeCrewExpertise, traderID, ctx)
        if okC and type(cRes) == "table" and type(cRes.text) == "string" then
            reply = cRes.text
            source = "StockQA.DescribeCrewExpertise"
        end
    end

    -- 0h. Arbitrage Intel ("where pays best for meds?", "which town pays top dollar")
    local looksLikeArb = string.find(effLower, "where pays best", 1, true)
        or string.find(effLower, "where's paying best", 1, true)
        or string.find(effLower, "wheres paying best", 1, true)
        or string.find(effLower, "which town pays", 1, true)
        or string.find(effLower, "top dollar", 1, true)
    if not reply and looksLikeArb and StockQA and type(StockQA.ScanArbitrageIntel) == "function" then
        local okA, aRes = pcall(StockQA.ScanArbitrageIntel, traderID, effText, ctx)
        if okA and type(aRes) == "table" and type(aRes.text) == "string" then
            reply = aRes.text
            source = "StockQA.ScanArbitrageIntel"
        end
    end

    -- 0i. Barter Swap Check ("swap my axe for bandages", "what in my bag pays best?", "what will even this out?")
    local looksLikeSwap = (preTopic == "barter_swap_check")
        or string.find(effLower, "swap ", 1, true)
        or string.find(effLower, "trade my ", 1, true)
        or string.find(effLower, "in my bag pays best", 1, true)
        or string.find(effLower, "even this out", 1, true)
        or string.find(effLower, "worth swapping", 1, true)
        or string.find(effLower, "covers the difference", 1, true)
    if not reply and looksLikeSwap and StockQA and type(StockQA.EvaluateBarterSwap) == "function" then
        local okSw, swRes = pcall(StockQA.EvaluateBarterSwap, traderID, effText, ctx)
        if okSw and type(swRes) == "table" and type(swRes.text) == "string" then
            reply = swRes.text
            source = "StockQA.EvaluateBarterSwap"
        end
    end

    -- 0j. Item Price / Batch Slippage Quote / Fluid Refill ("how much for ...", "how many left?", "refill my gas can")
    local looksLikePriceOrFluid = (preTopic == "item_price_check")
        or string.find(effLower, "how much", 1, true)
        or string.find(effLower, "price of", 1, true)
        or string.find(effLower, "what do you charge", 1, true)
        or string.find(effLower, "refill", 1, true)
        or string.find(effLower, "top off", 1, true)
        or string.find(effLower, "fill up", 1, true)
        or string.find(effLower, "per liter", 1, true)
    if not reply and looksLikePriceOrFluid and StockQA and type(StockQA.QuoteItemOrFluid) == "function" then
        local okPr, prRes = pcall(StockQA.QuoteItemOrFluid, traderID, effText, ctx)
        if okPr and type(prRes) == "table" and type(prRes.text) == "string" then
            reply = prRes.text
            source = "StockQA.QuoteItemOrFluid(" .. tostring(prRes.branch or "OK") .. ")"
            if type(prRes.meta) == "table" and prRes.meta.fullType then
                session.lastDiscussedItem = prRes.meta
            end
        end
    end

    -- 0k. Relationship-backed haggling ("that's steep", "can you do better?", "discount")
    local looksLikeHaggle = string.find(effLower, "discount", 1, true)
        or string.find(effLower, "do better", 1, true)
        or string.find(effLower, "cut me a break", 1, true)
        or string.find(effLower, "lower the price", 1, true)
        or string.find(effLower, "haggle", 1, true)
        or (string.find(effLower, "steep", 1, true) and not looksLikeWhyPrice)
        or (string.find(effLower, "too much", 1, true) and not looksLikeWhyPrice)
    if not reply and looksLikeHaggle then
        if ctx.channel == "radio" then
            reply = "I don't haggle over open static - bring your trade to the counter and we'll talk numbers."
            source = "Haggle(HAGGLE_RADIO_BLOCKED)"
        elseif StockQA and type(StockQA.EvaluateHaggle) == "function" then
            local okH, hRes = pcall(StockQA.EvaluateHaggle, traderID, session.lastDiscussedItem, ctx.relationship, ctx)
            if okH and type(hRes) == "string" and hRes ~= "" then
                reply = hRes
                source = "StockQA.EvaluateHaggle"
            end
        end
    end

    -- 1. Route specific buy / stock Q&A directly through real DTCommon_TraderConvoStockQA (WITH full ctx + WorkingMemory + contextual chips!)
    local looksLikeBuyQ = string.find(effLower, "buy", 1, true)
        or string.find(effLower, "take my", 1, true)
        or string.find(effLower, "want my", 1, true)
        or string.find(effLower, "accept", 1, true)
        or string.find(effLower, "sell you", 1, true)
        or string.find(effLower, "offload", 1, true)
        or string.find(effLower, "off my hands", 1, true)
    local looksLikeStockQ = (preTopic == "stock_query")
        or string.find(effLower, "have", 1, true)
        or string.find(effLower, "got", 1, true)
        or string.find(effLower, "sell", 1, true)
        or string.find(effLower, "carry", 1, true)
        or string.find(effLower, "stock", 1, true)
        or string.find(effLower, "need", 1, true)
        or string.find(effLower, "looking for", 1, true)
        or string.find(effLower, "cheapest", 1, true)
        or string.find(effLower, "best ", 1, true)
        or string.find(effLower, "list what", 1, true)
        or string.find(effLower, "show me", 1, true)
        or string.find(effLower, "thirst", 1, true)
        or string.find(effLower, "starv", 1, true)
        or string.find(effLower, "hungry", 1, true)
        or string.find(effLower, "bleed", 1, true)

    if not reply and looksLikeBuyQ and StockQA and type(StockQA.AnswerSpecificBuyingQuery) == "function" then
        local okQ, qRes, qMeta = pcall(StockQA.AnswerSpecificBuyingQuery, traderID, ctx, effText)
        if okQ and type(qRes) == "string" and qRes ~= "" then
            reply = qRes
            source = "StockQA.AnswerSpecificBuyingQuery"
            if type(qMeta) == "table" and qMeta.fullType then
                session.lastDiscussedItem = qMeta
            end
        end
    end
    if not reply and looksLikeStockQ and StockQA and type(StockQA.AnswerStockQuery) == "function" then
        if Match and type(Match.ExtractSubject) == "function" and type(Match.ResolveCommerceSlot) == "function" then
            local cleanQ = Match.ExtractExclusion and select(1, Match.ExtractExclusion(effText)) or effText
            local subj, words = Match.ExtractSubject(cleanQ)
            local slot = Match.ResolveCommerceSlot(words, cleanQ)
            if slot then
                local tagDesc = slot.tag or (type(slot.anyTag) == "table" and table.concat(slot.anyTag, "|")) or "none"
                extraTraces[#extraTraces + 1] = {
                    kind = "CONVO",
                    label = "CommerceSlot -> " .. tostring(slot.id),
                    detail = "cat=" .. tostring(slot.cat or "any") .. " | tag=" .. tostring(tagDesc) .. " | sub=" .. tostring(slot.sub or "any"),
                    ms = 0,
                }
            elseif subj then
                extraTraces[#extraTraces + 1] = {
                    kind = "CONVO", label = "ItemQuery", detail = 'subject="' .. tostring(subj) .. '"', ms = 0,
                }
            end
        end
        local okQ, qRes, qMeta, qChips = pcall(StockQA.AnswerStockQuery, traderID, effText, ctx)
        if okQ and type(qRes) == "string" and qRes ~= "" then
            reply = qRes
            source = "StockQA.AnswerStockQuery"
            if type(qMeta) == "table" and qMeta.fullType then
                session.lastDiscussedItem = qMeta
            end
            if type(qChips) == "table" and #qChips > 0 then
                session.contextualChoices = qChips
            end
        end
    end

    -- 2. Route natural keywords to live DTCommon topic handlers
    if not reply then
        local choices = buildChoicesForSession(traderID, rec, session)
        local byId = {}
        for i = 1, #choices do byId[choices[i].id] = choices[i] end
        if string.find(lower, "upgrade", 1, true) or string.find(lower, "tier", 1, true) or string.find(lower, "business", 1, true) or string.find(lower, "help", 1, true) then
            reply, source = describeBusinessDiegetic(traderID, ctx)
        elseif string.find(lower, "buy", 1, true) or string.find(lower, "want", 1, true) or string.find(lower, "take", 1, true) then
            reply = byId.buying_policy and byId.buying_policy.handler()
            source = "TraderConvoTopics.buying_policy"
        elseif string.find(lower, "stock", 1, true) or string.find(lower, "sell", 1, true) or string.find(lower, "have", 1, true) or string.find(lower, "carry", 1, true) then
            reply = byId.stock_query and byId.stock_query.handler()
            source = "TraderConvoTopics.stock_query"
        elseif string.find(lower, "rumor", 1, true) or string.find(lower, "market", 1, true) or string.find(lower, "shortage", 1, true) or string.find(lower, "price", 1, true) then
            reply = byId.market_rumors and byId.market_rumors.handler()
            source = "TraderConvoTopics.market_rumors"
        elseif string.find(lower, "road", 1, true) or string.find(lower, "news", 1, true) then
            reply = byId.road_news and byId.road_news.handler()
            source = "TraderConvoTopics.road_news"
        elseif string.find(lower, "who", 1, true) or string.find(lower, "name", 1, true) then
            session.knowledge.nameKnown = true
            reply = "Name's " .. tostring(rec.n or traderID) .. ". I work as a " .. tostring(ctx.archetypeLabel) .. "."
            source = "Identity"
        elseif string.find(lower, "trade", 1, true) or string.find(lower, "barter", 1, true) then
            reply = byId.open_trade and byId.open_trade.handler()
            source = "TradeOps"
        elseif string.find(lower, "bye", 1, true) or string.find(lower, "later", 1, true) then
            reply = byId.farewell and byId.farewell.handler()
            source = "Farewell"
        end
    end

    if not reply then
        reply = "I mostly deal in " .. tostring(ctx.archetypeLabel) .. " goods. Ask me what I've got in stock, what I'm buying, or open a trade."
    end

    local nextChoices = buildChoicesForSession(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local traceList = {}
    for i = 1, #extraTraces do traceList[#traceList + 1] = extraTraces[i] end
    traceList[#traceList + 1] = {
        kind = "CONVO",
        label = "FreeText:" .. tostring(source),
        detail = 'channel=' .. tostring(ctx.channel) .. ' | query="' .. tostring(text) .. '"',
        ms = dtMs,
    }
    return {
        traderID = traderID,
        playerSay = text,
        npcSay = tostring(reply),
        source = source,
        channel = ctx.channel,
        speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
        choices = serializeChoices(nextChoices),
        trace = traceList,
    }
end

function M.SetChannel(traderID, channel)
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = _sessions[traderID]
    if not session then
        M.Open(traderID)
        session = _sessions[traderID]
    end
    local ch = (string.lower(tostring(channel or "")) == "radio") and "radio" or "in_person"
    session.channel = ch
    local choices = buildChoicesForSession(traderID, rec, session)
    return {
        traderID = traderID,
        channel = ch,
        choices = serializeChoices(choices),
        trace = {
            {
                kind = "CHANNEL",
                label = "Channel -> " .. string.upper(ch),
                detail = ch == "radio"
                    and "Radio mode active: Radio OpSec, Radio Item Holds, and Radio Ad Callbacks enabled"
                    or "In-Person mode active: face-to-face haggling & counter trading enabled",
                ms = 0,
            },
        },
    }
end

function M.ListRadioAds()
    local Ephemeral = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals or nil
    local list = (Ephemeral and type(Ephemeral.List) == "function") and Ephemeral.List(48) or {}
    local out = {}
    for i = 1, #list do
        local sig = list[i]
        if sig and sig.category == "trader_ad" then
            out[#out + 1] = {
                id = sig.id,
                traderID = sig.payload and sig.payload.traderID or nil,
                title = sig.title,
                headline = sig.summary,
                radioLine = sig.lines and sig.lines[1] or "",
                adKind = sig.payload and sig.payload.adKind or "radio_broadcast",
                freqKhz = sig.freqKhz,
            }
        end
    end
    return out
end

function M.BroadcastAd(traderID, force)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = _sessions[traderID]
    if not session then
        M.Open(traderID)
        session = _sessions[traderID]
    end
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    if not Advertiser or type(Advertiser.PublishRadioAd) ~= "function" then
        return nil, "advertiser_unavailable"
    end
    local sig, pitchOrErr = Advertiser.PublishRadioAd(traderID, rec, 48, { force = force ~= false })
    if not sig then return nil, tostring(pitchOrErr or "ad_failed") end
    local pitch = type(pitchOrErr) == "table" and pitchOrErr or Advertiser.LatestAds[traderID]
    session.activeAd = pitch
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local activeAds = M.ListRadioAds()
    return {
        traderID = traderID,
        speaker = rec.n or traderID,
        adKind = pitch and pitch.kind or "radio_broadcast",
        headline = pitch and pitch.headline or sig.summary,
        radioLine = pitch and pitch.radioLine or (sig.lines and sig.lines[1] or ""),
        itemsText = pitch and pitch.itemsText or "",
        wantedText = pitch and pitch.wantedText or nil,
        activeAdCount = #activeAds,
        maxConcurrentAds = Advertiser.MAX_CONCURRENT_ADS or 3,
        trace = {
            {
                kind = "ADVERT",
                label = "TraderAdvertiser.PublishRadioAd (" .. tostring(pitch and pitch.kind or "radio_broadcast") .. ")",
                detail = "RadioOS: AD: " .. tostring(pitch and pitch.headline or "")
                    .. " | activeAds=" .. tostring(#activeAds) .. "/" .. tostring(Advertiser.MAX_CONCURRENT_ADS or 3),
                ms = dtMs,
            },
        },
    }
end

function M.StreetBark(traderID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    if not Advertiser or type(Advertiser.BuildAdPitch) ~= "function" then
        return nil, "advertiser_unavailable"
    end
    local pitch, err = Advertiser.BuildAdPitch(traderID, rec, { nowHours = 48 })
    if not pitch then return nil, tostring(err or "no_pitch") end
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    return {
        traderID = traderID,
        speaker = rec.n or traderID,
        barkLine = pitch.barkLine,
        headline = pitch.headline,
        itemsText = pitch.itemsText,
        trace = {
            {
                kind = "ADVERT",
                label = "TraderAdvertiser.ProximityBark (3..14 tiles)",
                detail = 'liveBody:Say("' .. tostring(pitch.barkLine) .. '")',
                ms = dtMs,
            },
        },
    }
end

function M.AnswerRadioAd(traderID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = _sessions[traderID]
    if not session then
        M.Open(traderID)
        session = _sessions[traderID]
    end
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    local Nodes = DTCommon and DTCommon.TraderConversationNodes
        or (pcall(require, "DTCommon/DTCommon_TraderConversation_Nodes") and require("DTCommon/DTCommon_TraderConversation_Nodes"))
    local pitch = session.activeAd or (Advertiser and Advertiser.LatestAds and Advertiser.LatestAds[traderID])
    if not pitch and Advertiser and type(Advertiser.BuildAdPitch) == "function" then
        pitch = Advertiser.BuildAdPitch(traderID, rec, { nowHours = 48 })
        session.activeAd = pitch
    end
    if not pitch then return nil, "no_active_ad" end

    session.channel = "radio"
    local ctx = buildLiveConvoContext(traderID, rec, session)
    local landing = { nodes = { landing = { npc = "", choices = {} } } }
    if Nodes and type(Nodes.ApplyRadioAndCallOverrides) == "function" then
        Nodes.ApplyRadioAndCallOverrides(landing, {
            channel = { isRemote = true, nearbyLive = false },
            options = { adBroadcast = pitch },
            traderID = traderID,
            actorID = ctx.actorID,
            leaderID = ctx.actorID,
            record = rec,
            relationship = ctx.relationship,
            semanticOptions = {},
            conversationContext = ctx,
        })
    end
    local cbGreeting = (landing.nodes.landing.npc ~= "" and landing.nodes.landing.npc)
        or ("Copy that - calling about my broadcast? Still packing " .. tostring(pitch.itemsText) .. ".")
    local rawChoices = type(landing.nodes.landing.choices) == "function" and landing.nodes.landing.choices({}, {}) or {}
    session.contextualChoices = {}
    for i = 1, math.min(2, #rawChoices) do
        local rc = rawChoices[i]
        if type(rc) == "table" and rc.utterance then
            session.contextualChoices[#session.contextualChoices + 1] = {
                label = rc.text or rc.label or rc.utterance,
                utterance = rc.utterance,
            }
        end
    end
    if type(pitch.featuredItem) == "table" then
        session.lastDiscussedItem = {
            side = "buy", fullType = pitch.featuredItem.fullType,
            displayName = pitch.featuredItem.displayName,
            qty = pitch.featuredItem.qty, unitPrice = pitch.featuredItem.unitPrice,
        }
    end
    local choices = buildChoicesForSession(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local focusName = session.workingMemory and session.workingMemory.activeItemFocus
        and session.workingMemory.activeItemFocus.displayName or tostring(pitch.featuredItem and pitch.featuredItem.displayName or "none")
    return {
        traderID = traderID,
        channel = "radio",
        speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
        archetypeLabel = ctx.archetypeLabel,
        greeting = cbGreeting,
        choices = serializeChoices(choices),
        trace = {
            {
                kind = "ADVERT",
                label = "RadioAdCallback (dt.trader_ad -> TraderConversation)",
                detail = "ad=" .. tostring(pitch.headline) .. " | WorkingMemory.activeItemFocus=" .. focusName,
                ms = dtMs,
            },
        },
    }
end

return M
