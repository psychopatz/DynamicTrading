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
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoIdentity")
    return true
end

local function buildLiveConvoContext(traderID, rec, session)
    local ArchReg = DTCommon.TraderArchetypes
    local Progression = DTCommon.TraderProgression
    local arch = ArchReg and ArchReg.Get(rec.sp) or nil
    local prog = Progression and Progression.Get(rec) or nil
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
    return {
        traderID = traderID,
        actorID = (rec.ca and rec.ca.actorID) or traderID,
        record = rec,
        traderRole = "merchant",
        role = "merchant",
        worldRole = rec.ca and rec.ca.worldRole or "roaming",
        conversationMode = "in_person",
        mode = "nearby",
        settlementID = sid,
        settlementName = placeNames[sid] or "Knox Country",
        archetypeID = rec.sp or "general",
        archetypeLabel = arch and arch.label or "Merchant",
        knowledge = session.knowledge,
        relationship = rel,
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

    choices[#choices + 1] = {
        id = "stock_query",
        label = "What do you have in stock?",
        utterance = "What kind of goods are you carrying right now?",
        handler = function()
            if Topics and type(Topics.SummarizeTraderStock) == "function" then
                local ok, reply = pcall(Topics.SummarizeTraderStock, traderID, nil)
                if ok and type(reply) == "string" and reply ~= "" then return reply end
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
        poolUsed = "dt.trader.demeanor_social(cutoff)"
    elseif standInfo and standInfo.id == "favorite" and okDL and type(DL.FormatSocialReaction) == "function" then
        greeting = DL.FormatSocialReaction({ outcome = "favorite_greeting", demeanor = demInfo }, standInfo, traderID .. ":open_fav")
        poolUsed = "dt.trader.demeanor_social(favorite)"
    end
    local Progression = DTCommon and DTCommon.TraderProgression or nil
    local prog = Progression and type(Progression.Get) == "function" and Progression.Get(rec) or nil
    if not greeting and prog and prog.wornBags and #prog.wornBags > 0 and (tonumber(prog.trades) or 0) >= 1 then
        greeting = "Good seeing you again - still putting that pack you sold me to good use. Looking to trade?"
        poolUsed = "callback.bag_upgrade"
    elseif not greeting and prog and prog.upgrades and prog.upgrades.coldStorage == true and (tonumber(prog.trades) or 0) >= 1 then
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
    local reply = nil
    local source = "fallback"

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

    -- 0b. Price explanation ("why is water so expensive / cheap?")
    local looksLikeWhyPrice = (string.find(lower, "why", 1, true) ~= nil)
        and (string.find(lower, "expens", 1, true) or string.find(lower, "cheap", 1, true)
            or string.find(lower, "price", 1, true) or string.find(lower, "cost", 1, true)
            or string.find(lower, "steep", 1, true) or string.find(lower, "high", 1, true))
    if looksLikeWhyPrice and StockQA and type(StockQA.ExplainPrice) == "function" then
        local okP, pRes = pcall(StockQA.ExplainPrice, traderID, text, ctx)
        if okP and type(pRes) == "string" and pRes ~= "" then
            reply = pRes
            source = "StockQA.ExplainPrice"
        end
    end

    -- 0c. Relationship-backed haggling ("that's steep", "can you do better?", "discount")
    local looksLikeHaggle = string.find(lower, "discount", 1, true)
        or string.find(lower, "do better", 1, true)
        or string.find(lower, "cut me a break", 1, true)
        or string.find(lower, "lower the price", 1, true)
        or string.find(lower, "haggle", 1, true)
        or (string.find(lower, "steep", 1, true) and not looksLikeWhyPrice)
        or (string.find(lower, "too much", 1, true) and not looksLikeWhyPrice)
    if not reply and looksLikeHaggle and StockQA and type(StockQA.EvaluateHaggle) == "function" then
        local okH, hRes = pcall(StockQA.EvaluateHaggle, traderID, session.lastDiscussedItem, ctx.relationship, ctx)
        if okH and type(hRes) == "string" and hRes ~= "" then
            reply = hRes
            source = "StockQA.EvaluateHaggle"
        end
    end

    -- 1. Route specific buy / stock Q&A directly through real DTCommon_TraderConvoStockQA!
    local Topics = DTCommon.TraderConvoTopics
    local looksLikeBuyQ = string.find(lower, "buy", 1, true)
        or string.find(lower, "take", 1, true)
        or string.find(lower, "want", 1, true)
        or string.find(lower, "accept", 1, true)
        or string.find(lower, "sell you", 1, true)
        or string.find(lower, "off my hands", 1, true)
    local looksLikeStockQ = string.find(lower, "have", 1, true)
        or string.find(lower, "got", 1, true)
        or string.find(lower, "sell", 1, true)
        or string.find(lower, "carry", 1, true)
        or string.find(lower, "stock", 1, true)
        or string.find(lower, "how much", 1, true)
        or string.find(lower, "thirst", 1, true)
        or string.find(lower, "starv", 1, true)
        or string.find(lower, "hungry", 1, true)
        or string.find(lower, "bleed", 1, true)

    if not reply and looksLikeBuyQ and StockQA and type(StockQA.AnswerSpecificBuyingQuery) == "function" then
        local okQ, qRes, qMeta = pcall(StockQA.AnswerSpecificBuyingQuery, traderID, ctx, text)
        if okQ and type(qRes) == "string" and qRes ~= "" then
            reply = qRes
            source = "StockQA.AnswerSpecificBuyingQuery"
            if type(qMeta) == "table" and qMeta.fullType then
                session.lastDiscussedItem = qMeta
            end
        end
    end
    if not reply and looksLikeStockQ and StockQA and type(StockQA.AnswerStockQuery) == "function" then
        local okQ, qRes, qMeta = pcall(StockQA.AnswerStockQuery, traderID, text)
        if okQ and type(qRes) == "string" and qRes ~= "" then
            reply = qRes
            source = "StockQA.AnswerStockQuery"
            if type(qMeta) == "table" and qMeta.fullType then
                session.lastDiscussedItem = qMeta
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
    return {
        traderID = traderID,
        playerSay = text,
        npcSay = tostring(reply),
        source = source,
        speaker = session.knowledge.nameKnown and (rec.n or traderID) or "Stranger",
        choices = serializeChoices(nextChoices),
        trace = {
            {
                kind = "CONVO",
                label = "FreeText:" .. tostring(source),
                detail = 'query="' .. tostring(text) .. '"',
                ms = dtMs,
            },
        },
    }
end

return M
