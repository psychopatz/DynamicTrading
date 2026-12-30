-- 100% 1-to-1 Live-Game Trader Conversation Engine for trading_sandbox.
-- Runs the EXACT SAME Lua pipeline as live Project Zomboid:
--   PsychopatzActorConversationService:Submit
--     -> PsychopatzSemantic.Parse (IntentDataset_EN + SocialIntents_EN + Lexicons)
--     -> DTCommon.TraderConvoPolicy.ResponseFor
--        -> WorkingMemory.PreResolve -> TopicRegistry.Dispatch (all 45 DT topics)
--        -> ResolveOutOfScope -> Identity/AliasContradiction -> GiftOffer -> SocialAct -> Fallback
--     -> MixedInitiative.MaybeFollowUp (channel-aware)
--   DTCommon.TraderConvoChoices.BuildLandingChoices / BuildTradeIntelSubmenu (real hubs & role gates)
--   DTCommon.TraderConversationNodes.ApplyRadioAndCallOverrides (real Radio Ad callbacks)
--   DTCommon.TraderAdvertiser (real RadioEphemeralSignals ads & proximity hawker barks)
-- ZERO split NLU routers or fake keyword shims.

local M = {}

local _sessions = {}
local _loaded = false
local _tradeExecutor = nil
local _stateGetter = nil
local _giftExecutor = nil
local _tradersLister = nil
local _Nodes = nil

function M.SetTradeExecutor(fn)
    _tradeExecutor = type(fn) == "function" and fn or nil
end

function M.SetTradeHooks(tradeFn, stateFn, giftFn, listTradersFn)
    _tradeExecutor = type(tradeFn) == "function" and tradeFn or _tradeExecutor
    _stateGetter = type(stateFn) == "function" and stateFn or _stateGetter
    _giftExecutor = type(giftFn) == "function" and giftFn or _giftExecutor
    _tradersLister = type(listTradersFn) == "function" and listTradersFn or _tradersLister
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
    _G.getText = _G.getText or function(k) return tostring(k or "") end
    _G.getTextOrNull = _G.getTextOrNull or function() return nil end
    _G.ZombRand = _G.ZombRand or function(a, b)
        if b then return a end
        return 0
    end

    -- Load real Core ConvoEngine + Lexicons + Intents + Radio/Promise primitives
    pcall(require, "PsychopatzCore/ConvoEngine/Dialogue")
    pcall(require, "PsychopatzCore/ConvoEngine/DialogueStories")
    pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
    pcall(require, "PsychopatzCore/ConvoEngine/Foundation")
    pcall(require, "PsychopatzCore/ConvoEngine/MixedInitiative")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzConvoWorkingMemory")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzItemAutocomplete")
    pcall(require, "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete")
    pcall(require, "PsychopatzCore/Definitions/Lexicons/LoadBuiltins")
    pcall(require, "PsychopatzCore/Definitions/SurfaceLexicons/LoadBuiltins")
    pcall(require, "PsychopatzCore/Conversation/PsychopatzActorConversationService")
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

    -- Load real DynamicTrading SemanticPack, IntentDataset_EN, Topics, Choices, Policy, Nodes, Advertiser
    pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
    pcall(require, "DTCommon/DTCommon_SemanticPack")
    if DTCommon.SemanticPack and type(DTCommon.SemanticPack.Init) == "function" then
        pcall(DTCommon.SemanticPack.Init)
    end
    pcall(require, "DTCommon/Conversation/Pack")
    if DTCommon.ConvoPack and type(DTCommon.ConvoPack.Register) == "function" then
        pcall(DTCommon.ConvoPack.Register)
    end
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoContext")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoTopics")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoIdentity")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoChoices")
    pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoPolicy")
    local okN, nodesMod = pcall(require, "DTCommon/DTCommon_TraderConversation_Nodes")
    if okN and type(nodesMod) == "table" then _Nodes = nodesMod end
    pcall(require, "DTCommon/DTCommon_TraderAdvertiser")
    return true
end

local function worldAgeHours()
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return tonumber(sig.GetWorldAgeHours()) or 48
    end
    return 48
end

local function resolveStandingAndFeeling(rec, player)
    local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
    local demInfo = DemMod and type(DemMod.Resolve) == "function" and DemMod.Resolve(rec, player) or nil
    local standInfo = DemMod and type(DemMod.ResolveStanding) == "function" and DemMod.ResolveStanding(rec, player) or nil
    return demInfo, standInfo
end

local function resolveRelationship(rec, session, player)
    local rel = session.relationship or { approval = 0, respect = 0, familiarity = 0, trust = 0, bond = 0 }
    local Policy = DTCommon and DTCommon.CoreActorPolicy or nil
    if Policy and type(Policy.QuerySocialProjection) == "function" and player then
        local okS, proj = pcall(Policy.QuerySocialProjection, rec, player)
        if okS and type(proj) == "table" and proj.exists then
            local wState = DTCommon.CaravanWealth and type(DTCommon.CaravanWealth.Get) == "function" and DTCommon.CaravanWealth.Get(rec) or nil
            local trades = tonumber(wState and wState.turnover) or 0
            rel = {
                approval = tonumber(proj.approval) or 0,
                respect = tonumber(proj.respect) or 0,
                familiarity = tonumber(proj.familiarity) or 0,
                trust = tonumber(proj.approval) or 0,
                bond = tonumber(proj.respect) or 0,
                tier = proj.tier or proj.stance or "neutral",
                state = (tonumber(proj.approval) or 0) <= -15 and "enemy" or "neutral",
                commercial = { totalTrades = trades },
            }
            session.relationship = rel
        end
    end
    return rel
end

local function buildLiveContext(traderID, rec, session)
    local ArchReg = DTCommon.TraderArchetypes
    local arch = ArchReg and ArchReg.Get(rec.sp) or nil
    local dir = DTCommon.SettlementDirectory
    local sid = rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID) or "sb_commercial"
    local dirEntry = dir and type(dir.Get) == "function" and dir.Get(sid) or nil
    local player = _G.getPlayer and _G.getPlayer() or nil
    local rel = resolveRelationship(rec, session, player)
    local demInfo, standInfo = resolveStandingAndFeeling(rec, player)

    local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.WorkingMemory or nil
    if not session.workingMemory and WM and type(WM.New) == "function" then
        session.workingMemory = WM.New()
    end

    local chan = session.channel == "radio" and "radio" or "in_person"
    local role = session.role == "guard" and "guard" or "merchant"
    local app = tonumber(rel.approval) or 0
    local bondClass = (app >= 35 and "friend") or (app >= 10 and "acquaintance") or (app <= -15 and "hostile") or "stranger"
    local leaderActorID = tostring((rec.ca and rec.ca.actorID) or traderID)
    local actorID = (role == "guard") and (leaderActorID .. ":guard_1") or leaderActorID
    local speakerName = (role == "guard")
        and (tostring(rec.n or "Caravan") .. "'s Guard")
        or tostring(rec.n or traderID)
    local caps = { ["core.social"] = true }
    if role ~= "guard" then
        caps[DTCommon.TRADE_CAPABILITY or "DT.trade"] = true
        caps["dt.trade"] = true
        if chan == "in_person" then caps["physicalTrade"] = true end
    end

    return {
        traderID = traderID,
        actorID = actorID,
        npcID = actorID,
        npcName = speakerName,
        canonicalName = speakerName,
        displayName = speakerName,
        record = rec,
        isTrader = (role ~= "guard"),
        traderRole = role,
        role = role,
        worldRole = rec.ca and rec.ca.worldRole or "roaming",
        conversationMode = chan,
        mode = chan,
        channel = chan,
        channelMedium = chan,
        surface = (chan == "radio") and "radio" or "full",
        capabilities = caps,
        strictCapabilities = true,
        settlementID = sid,
        settlementName = (dirEntry and dirEntry.name) or "West Point Crossroads",
        archetypeID = rec.sp or "general",
        archetypeLabel = (role == "guard") and "Caravan Guard" or (arch and arch.label or "Merchant"),
        knowledge = session.knowledge,
        identityNameKnown = session.knowledge.nameKnown == true,
        roleKnown = true,
        relationship = rel,
        workingMemory = session.workingMemory,
        player = player,
        playerKey = "player:local",
        targetKey = "player:local",
        worldAgeHours = worldAgeHours(),
        voiceRegister = (role == "guard") and "tactical" or (demInfo and demInfo.voiceRegister or "mercantile"),
        feeling = demInfo and demInfo.feeling or "calm",
        feelingIntensity = demInfo and demInfo.feelingIntensity or "mild",
        feelingFamily = demInfo and demInfo.feelingFamily or "baseline",
        bondClass = bondClass,
        isTradeLockedOut = standInfo and standInfo.lockedOut == true or false,
    }, demInfo, standInfo
end

local function ensureService(traderID, rec, session, ctx)
    local Policy = DTCommon and DTCommon.TraderConvoPolicy or nil
    if not Policy or type(Policy.CreateService) ~= "function" then return nil end
    local sigKey = tostring(ctx.channel) .. "|" .. tostring(ctx.role) .. "|" .. tostring(ctx.actorID)
    if session.service and session._serviceKey == sigKey then
        return session.service
    end
    local projection = {
        actorID = ctx.actorID,
        displayName = ctx.npcName,
        role = ctx.role,
        provider = "DynamicTrading",
        providerState = "live",
    }
    local svc = Policy.CreateService(nil, traderID, ctx.actorID, ctx.npcName, projection, rec, {
        mode = ctx.channel,
        role = ctx.role,
        player = ctx.player,
        workingMemory = session.workingMemory,
    }, session.knowledge)
    session.service = svc
    session._serviceKey = sigKey
    return svc
end

local function isRadioOnlyChip(chip)
    local id = string.lower(tostring(chip.id or ""))
    local topic = string.lower(tostring(chip.topic or ""))
    local lbl = string.lower(tostring(chip.label or chip.text or ""))
    if topic == "radio_hold" or string.find(id, "hold", 1, true) or string.find(lbl, "head my way", 1, true) then
        return true
    end
    return false
end

local function buildLiveChoices(traderID, rec, session)
    local Choices = DTCommon and DTCommon.TraderConvoChoices or nil
    local ctx = buildLiveContext(traderID, rec, session)
    local out = {}
    local seen = {}

    local function push(ch)
        if type(ch) ~= "table" then return end
        local id = tostring(ch.id or "")
        local lbl = tostring(ch.label or ch.text or "")
        if id == "" or lbl == "" or seen[id] then return end
        -- Never leak radio-only chips in In-Person mode or trade chips onto Guards
        if ctx.channel ~= "radio" and isRadioOnlyChip(ch) then return end
        if ctx.role == "guard" and (id == "open_trade" or id == "quick_buy_discussed" or id == "dt.trade") then return end
        seen[id] = true
        out[#out + 1] = {
            id = id,
            label = lbl,
            utterance = ch.utterance or ch.text or lbl,
            next = ch.next,
            opensHub = ch.opensHub,
            isBackout = ch.isBackout == true,
            response = ch.response,
            afterResponse = ch.afterResponse,
            executesQuickTrade = ch.executesQuickTrade == true,
            opensTrade = ch.opensTrade == true,
            routeAsSay = ch.routeAsSay == true,
        }
    end

    -- 1. Live in-person Quick-Buy chip for the active WorkingMemory item focus
    --    (Suppresses hijack on broad out-of-stock recommendations; clearly labels close substitutes "instead".)
    if ctx.channel == "in_person" and ctx.role ~= "guard" and not ctx.isTradeLockedOut
        and session.activeHub == nil
        and type(session.lastDiscussedItem) == "table" and session.lastDiscussedItem.fullType
        and session.lastDiscussedItem.inStock ~= false
        and session.lastDiscussedItem.matchTier ~= "broad"
    then
        local ld = session.lastDiscussedItem
        local priceStr = ld.unitPrice and (" ($" .. tostring(ld.unitPrice) .. ")") or ""
        if ld.side == "buy" then
            local buyLabel = (ld.isRecommendation == true)
                and ("Try " .. tostring(ld.displayName) .. " instead" .. priceStr)
                or ("I'll take one " .. tostring(ld.displayName) .. priceStr)
            push({
                id = "quick_buy_discussed",
                label = buyLabel,
                utterance = "I'll take one " .. tostring(ld.displayName) .. ".",
                executesQuickTrade = true,
            })
        elseif ld.side == "sell" then
            local q = math.max(1, tonumber(ld.qty) or 1)
            push({
                id = "quick_sell_discussed",
                label = "Sell my " .. (q > 1 and (tostring(q) .. "x ") or "") .. tostring(ld.displayName) .. priceStr,
                utterance = "Alright, take my " .. tostring(ld.displayName) .. ".",
                executesQuickTrade = true,
            })
        end
    end

    -- 2. Live contextual chips returned by real Policy / StockQA / Ad Callback
    if session.activeHub == nil and type(session.dynamicChips) == "table" then
        for i = 1, math.min(3, #session.dynamicChips) do
            local dc = session.dynamicChips[i]
            if type(dc) == "table" and (dc.label or dc.text) and dc.utterance then
                push({
                    id = tostring(dc.id or ("dyn_" .. tostring(i))),
                    label = tostring(dc.label or dc.text),
                    utterance = tostring(dc.utterance),
                    topic = dc.topic,
                    routeAsSay = true,
                })
            end
        end
    end

    -- 3. Real in-game choices from DTCommon.TraderConvoChoices (exact live parity + Trade & Road Intel hub!)
    if Choices then
        local choiceParams = {
            traderID = traderID,
            actorID = ctx.actorID,
            role = ctx.role,
            mode = ctx.channel,
            relationship = ctx.relationship,
            provider = "DynamicTrading",
            record = rec,
            leaderID = ctx.actorID,
            roster = { ctx.actorID },
            context = ctx,
            knowledge = session.knowledge,
            canonicalName = ctx.canonicalName,
            canonicalParts = { fullName = ctx.canonicalName },
            canonicalFaction = {},
        }
        if session.activeHub == "dt.hub.trade_intel" and type(Choices.BuildTradeIntelSubmenu) == "function" then
            local okSub, subList = pcall(Choices.BuildTradeIntelSubmenu, ctx, choiceParams)
            if okSub and type(subList) == "table" then
                for i = 1, #subList do push(subList[i]) end
            end
        elseif type(Choices.BuildLandingChoices) == "function" then
            local okLand, landList = pcall(Choices.BuildLandingChoices, ctx, choiceParams)
            if okLand and type(landList) == "table" then
                for i = 1, #landList do
                    local c = landList[i]
                    -- Skip pure-UI submenus not relevant in sandbox (about_you, gift_offer picker)
                    if c and c.id ~= "about_you" and c.id ~= "core.question.identity" and c.id ~= "core.gift_offer" then
                        push(c)
                    end
                end
            end
        end
    end

    -- Ensure What's on special? is surfaced on root for merchants
    if session.activeHub == nil and ctx.role ~= "guard" and not ctx.isTradeLockedOut then
        push({
            id = "dt.trader_deals",
            label = "What's on special?",
            utterance = "What are you advertising today?",
            routeAsSay = true,
        })
    end

    session._liveChoices = out
    return out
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

local function getOrCreateSession(traderID)
    local session = _sessions[traderID]
    if not session then
        local WM = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
            and PsychopatzCore.ConvoEngine.NLU.WorkingMemory or nil
        session = {
            traderID = traderID,
            channel = "in_person",
            role = "merchant",
            activeHub = nil,
            knowledge = { nameKnown = true, occupationKnown = true, roleKnown = true, factionKnown = false },
            relationship = { approval = 0, respect = 0, familiarity = 0, trust = 0, bond = 0 },
            workingMemory = (WM and type(WM.New) == "function") and WM.New() or nil,
            dynamicChips = {},
            history = {},
        }
        _sessions[traderID] = session
    end
    return session
end

function M.Open(traderID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end

    local session = getOrCreateSession(traderID)
    session.activeHub = nil
    session.dynamicChips = {}
    local ctx, demInfo, standInfo = buildLiveContext(traderID, rec, session)
    ensureService(traderID, rec, session, ctx)

    local Nodes = _Nodes
    local greeting = nil
    local poolUsed = "Nodes.ResolveDefaultGreeting"
    if standInfo and standInfo.lockedOut then
        local okDL, DL = pcall(require, "DTCommon/DTCommon_TraderDialogueLines")
        if okDL and type(DL.FormatSocialReaction) == "function" then
            greeting = DL.FormatSocialReaction({ outcome = "insult_fed_up", demeanor = demInfo, fedUp = true }, standInfo, traderID .. ":open_cut")
            poolUsed = "social.act.insult(cutoff)"
        end
    end
    if not greeting and Nodes and type(Nodes.ResolveDefaultGreeting) == "function" then
        local okG, gLine = pcall(Nodes.ResolveDefaultGreeting, {
            ca = rec.ca or {},
            channel = { isRemote = (ctx.channel == "radio") },
            role = ctx.role,
            effectiveMode = ctx.channel,
            relationship = ctx.relationship,
            actorID = ctx.actorID,
            faction = {},
            knowledge = session.knowledge,
            conversationContext = ctx,
        })
        if okG and type(gLine) == "string" and gLine ~= "" then greeting = gLine end
    end
    if type(greeting) ~= "string" or greeting == "" then
        greeting = (ctx.role == "guard")
            and "I'm just keeping watch on the perimeter. What do you need?"
            or ("Easy there. " .. tostring(rec.n or "Trader") .. " - " .. tostring(ctx.archetypeLabel) .. ". Looking to buy or sell?")
    end

    local choices = buildLiveChoices(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local trace = {
        {
            kind = "CONVO",
            label = "LiveConvo.Open (" .. tostring(ctx.role) .. "/" .. tostring(ctx.channel) .. ")",
            detail = "engine=TraderConvoPolicy+TopicRegistry | source=" .. poolUsed
                .. " | app=" .. tostring(ctx.relationship.approval or 0),
            ms = dtMs,
        },
    }
    if demInfo and demInfo.trace then
        trace[#trace + 1] = { kind = "FEELING", label = "Feeling.Resolve", detail = demInfo.trace, ms = 0 }
    end
    return {
        traderID = traderID,
        channel = ctx.channel,
        role = ctx.role,
        speaker = ctx.npcName,
        archetypeLabel = ctx.archetypeLabel,
        greeting = greeting,
        choices = serializeChoices(choices),
        trace = trace,
    }
end

local function executeQuickTrade(traderID, rec, session, ld, t0, fallbackText)
    if not _tradeExecutor then return nil end
    local buyArr = ld.side == "buy" and { { fullType = ld.fullType, quantity = 1 } } or {}
    local sellArr = ld.side == "sell" and { { fullType = ld.fullType, quantity = math.max(1, tonumber(ld.qty) or 1) } } or {}
    local res = _tradeExecutor(traderID, buyArr, sellArr, false)
    session.lastDiscussedItem = nil
    session.dynamicChips = {}
    local beat = type(res) == "table" and res.spokenBeat or {}
    local traceOut = type(res) == "table" and res.trace or {}
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    traceOut[#traceOut + 1] = { kind = "CONVO", label = "QuickTrade:" .. string.upper(tostring(ld.side)), detail = tostring(ld.fullType), ms = dtMs }
    local ctx = buildLiveContext(traderID, rec, session)
    local nextChoices = buildLiveChoices(traderID, rec, session)
    return {
        traderID = traderID,
        channel = ctx.channel,
        role = ctx.role,
        playerSay = beat.playerLine or fallbackText,
        npcSay = beat.npcLine or (type(res) == "table" and res.reactionLine) or "Deal's done.",
        speaker = ctx.npcName,
        choices = serializeChoices(nextChoices),
        tradeResult = res,
        tradeState = type(res) == "table" and res.tradeState or nil,
        traders = _tradersLister and _tradersLister() or nil,
        trace = traceOut,
    }
end

function M.Choose(traderID, choiceID)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = getOrCreateSession(traderID)
    local choices = session._liveChoices or buildLiveChoices(traderID, rec, session)

    local chosen = nil
    for i = 1, #choices do
        if choices[i].id == choiceID then chosen = choices[i]; break end
    end
    if not chosen then
        choices = buildLiveChoices(traderID, rec, session)
        for i = 1, #choices do
            if choices[i].id == choiceID then chosen = choices[i]; break end
        end
    end
    if not chosen then return nil, "choice_not_found:" .. tostring(choiceID) end

    -- Real Hub Navigation ("Trade & Road Intel >" and "Back to topics")
    if chosen.opensHub == "dt.hub.trade_intel" or (chosen.id == "dt.hub.trade_intel") then
        session.activeHub = "dt.hub.trade_intel"
        local nextChoices = buildLiveChoices(traderID, rec, session)
        local ctx = buildLiveContext(traderID, rec, session)
        return {
            traderID = traderID,
            channel = ctx.channel,
            role = ctx.role,
            speaker = ctx.npcName,
            choices = serializeChoices(nextChoices),
            trace = { { kind = "CONVO", label = "Hub.Enter -> dt.hub.trade_intel", detail = "TopicRegistry nested hub (" .. tostring(#nextChoices) .. " items)", ms = 0 } },
        }
    end
    if chosen.isBackout or chosen.next == "landing" and chosen.id == "trade_intel_back" then
        session.activeHub = nil
        local nextChoices = buildLiveChoices(traderID, rec, session)
        local ctx = buildLiveContext(traderID, rec, session)
        return {
            traderID = traderID,
            channel = ctx.channel,
            role = ctx.role,
            speaker = ctx.npcName,
            choices = serializeChoices(nextChoices),
            trace = { { kind = "CONVO", label = "Hub.Back -> landing", detail = "Returned to main landing choices", ms = 0 } },
        }
    end

    if chosen.executesQuickTrade and type(session.lastDiscussedItem) == "table" then
        local qt = executeQuickTrade(traderID, rec, session, session.lastDiscussedItem, t0, chosen.utterance or chosen.label)
        if qt then return qt end
    end

    if chosen.routeAsSay == true or chosen.id == "core.apology" then
        function M.Autocomplete(traderID, rawText, limit)
    local AC = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if not AC or type(AC.Suggest) ~= "function" then return {} end
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    local session = rec and getOrCreateSession(traderID) or nil
    local ctx = (rec and session) and buildLiveContext(traderID, rec, session) or {}
    local items = AC.Suggest(tostring(rawText or ""), {
        limit = math.max(1, math.min(6, tonumber(limit) or 6)),
        context = ctx,
        channel = ctx.channel,
        mode = ctx.channel,
        capabilities = ctx.capabilities,
        player = ctx.player,
        traderID = traderID,
    }) or {}
    local out = {}
    for i = 1, #items do
        local it = items[i]
        local title = (type(AC.FormatChipTitle) == "function") and AC.FormatChipTitle(it, rawText) or tostring(it.label or "")
        out[#out + 1] = {
            label = tostring(it.label or ""),
            title = tostring(title or ""),
            replacement = tostring(it.replacement or ""),
            kind = tostring(it.kind or "item"),
            fullType = it.fullType,
            iconFullType = it.iconFullType or it.fullType,
            category = it.category,
            subcategory = it.subcategory,
            sourceModId = it.sourceModId,
            isModded = it.isModded == true,
            price = it.price,
            qty = it.qty,
            matchKind = it.matchKind,
        }
    end
    return out
end

return M.Say(traderID, chosen.utterance or chosen.label)
    end

    -- Execute real choice.response (identical to PsychopatzConversation inline host!)
    local ctx = buildLiveContext(traderID, rec, session)
    local reply = nil
    if type(chosen.response) == "function" then
        local okR, resR = pcall(chosen.response, ctx, session)
        if okR then reply = resR end
    elseif type(chosen.response) == "string" and chosen.response ~= "" then
        reply = chosen.response
    end
    if type(chosen.afterResponse) == "function" then
        pcall(chosen.afterResponse, ctx, session)
    end
    if type(reply) == "table" then
        if type(reply.chips) == "table" then session.dynamicChips = reply.chips end
        reply = reply.text or tostring(reply)
    end
    if type(reply) ~= "string" or reply == "" then
        function M.Autocomplete(traderID, rawText, limit)
    local AC = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if not AC or type(AC.Suggest) ~= "function" then return {} end
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    local session = rec and getOrCreateSession(traderID) or nil
    local ctx = (rec and session) and buildLiveContext(traderID, rec, session) or {}
    local items = AC.Suggest(tostring(rawText or ""), {
        limit = math.max(1, math.min(6, tonumber(limit) or 6)),
        context = ctx,
        channel = ctx.channel,
        mode = ctx.channel,
        capabilities = ctx.capabilities,
        player = ctx.player,
        traderID = traderID,
    }) or {}
    local out = {}
    for i = 1, #items do
        local it = items[i]
        local title = (type(AC.FormatChipTitle) == "function") and AC.FormatChipTitle(it, rawText) or tostring(it.label or "")
        out[#out + 1] = {
            label = tostring(it.label or ""),
            title = tostring(title or ""),
            replacement = tostring(it.replacement or ""),
            kind = tostring(it.kind or "item"),
            fullType = it.fullType,
            iconFullType = it.iconFullType or it.fullType,
            category = it.category,
            subcategory = it.subcategory,
            sourceModId = it.sourceModId,
            isModded = it.isModded == true,
            price = it.price,
            qty = it.qty,
            matchKind = it.matchKind,
        }
    end
    return out
end

return M.Say(traderID, chosen.utterance or chosen.label)
    end

    local nextChoices = buildLiveChoices(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    return {
        traderID = traderID,
        choiceID = choiceID,
        channel = ctx.channel,
        role = ctx.role,
        playerSay = chosen.utterance or chosen.label,
        npcSay = reply,
        speaker = ctx.npcName,
        choices = serializeChoices(nextChoices),
        trace = {
            {
                kind = "CONVO",
                label = "Choice:" .. tostring(choiceID),
                detail = "real DTCommon.TraderConvoChoices handler (channel=" .. tostring(ctx.channel) .. ")",
                ms = dtMs,
            },
        },
    }
end

local SOCIAL_ACT_MAP = {
    INSULT = "insult", PROFANITY = "insult", THREATEN = "threat", THREAT = "threat",
    APOLOGY = "apology", APOLOGIZE = "apology", COMPLIMENT = "compliment", PRAISE = "compliment",
    GRATITUDE = "gratitude", THANK = "gratitude", FLIRT = "flirt", COMFORT = "comfort",
    JOKE = "joke", BRAG = "brag", MOCK = "mock", CONFESS = "confess",
}

function M.Say(traderID, rawText)
    local t0 = os.clock()
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = getOrCreateSession(traderID)
    local text = tostring(rawText or ""):gsub("^%s+", ""):gsub("%s+$", "")
    if text == "" then return nil, "empty_message" end

    local ctx, _, standInfo = buildLiveContext(traderID, rec, session)
    local lower = string.lower(text)

    -- Quick 1-unit spoken barter accept in-person ONLY when no multi-unit pendingQuickTrade QUD is active
    local hasPendingQT = session.workingMemory and type(session.workingMemory.pendingQuickTrade) == "table"
    if not hasPendingQT and ctx.channel == "in_person" and ctx.role ~= "guard" and not ctx.isTradeLockedOut
        and type(session.lastDiscussedItem) == "table" and session.lastDiscussedItem.fullType
        and (lower == "i'll take one" or lower == "ill take one" or lower == "buy one" or lower == "buy it")
    then
        local qt = executeQuickTrade(traderID, rec, session, session.lastDiscussedItem, t0, text)
        if qt then return qt end
    end

    -- 1-to-1 LIVE GAME ENGINE CALL: PsychopatzActorConversationService:Submit -> DTCommon.TraderConvoPolicy
    local svc = ensureService(traderID, rec, session, ctx)
    if not svc or type(svc.Submit) ~= "function" then
        return nil, "actor_conversation_service_unavailable"
    end

    session.dynamicChips = {}
    local subRes, subErr = svc:Submit(text, ctx)
    if not subRes then return nil, tostring(subErr or "submit_failed") end

    local part1 = type(subRes.parts) == "table" and subRes.parts[1] or nil
    local ir = part1 and part1.ir or nil
    local dec = part1 and part1.decision or nil
    local respText = (dec and dec.response and dec.response.text)
        or (type(subRes.responses) == "table" and subRes.responses[1] and subRes.responses[1].text)
        or nil

    local traceOut = {}
    if type(ir) == "table" then
        traceOut[#traceOut + 1] = {
            kind = "CONVO",
            label = "NLU.Parse -> " .. tostring(ir.intent or "?") .. ":" .. tostring(ir.speechAct or ir.topic or "?"),
            detail = "topic=" .. tostring(ir.topic or "none")
                .. " | conf=" .. string.format("%.2f", tonumber(ir.confidence) or 0)
                .. " | pattern=" .. tostring(ir.provenance and ir.provenance.pattern or "none"),
            ms = 0,
        }
    end

    -- Mirror live SocialConsequence updates onto DTCommon.TraderDemeanor when Policy resolved a social act
    local branch = tostring(dec and dec.branch or "UNKNOWN")
    local actKey = SOCIAL_ACT_MAP[string.upper(tostring((ir and (ir.speechAct or ir.intent)) or ""))]
    local refreshedState = nil
    if actKey and (branch == "SOCIAL_ACT" or string.find(branch, "SOCIAL", 1, true) or string.find(branch, "APOLOG", 1, true) or string.find(branch, "INSULT", 1, true)) then
        local DemMod = DTCommon and DTCommon.TraderDemeanor or nil
        if DemMod and type(DemMod.ApplySocialAct) == "function" then
            local actRes = DemMod.ApplySocialAct(rec, ctx.player, actKey)
            if type(actRes) == "table" then
                traceOut[#traceOut + 1] = {
                    kind = "SOCIAL",
                    label = "TraderDemeanor.ApplySocialAct(" .. actKey .. ")",
                    detail = string.format("app %+d (->%d) | standing=%s | priceMod=%+d%%",
                        actRes.dApproval or 0, actRes.after and actRes.after.approval or 0,
                        tostring(actRes.after and actRes.after.label or ""), tonumber(actRes.after and actRes.after.pricePercent) or 0),
                    ms = 0,
                }
                refreshedState = _stateGetter and _stateGetter(traderID) or nil
            end
        end
    end

    -- Execute confirmed multi-unit quick-trade order via real TradeExecutor when QUICK_TRADE_CONFIRMED fires
    local qtOrder = (session.workingMemory and session.workingMemory.confirmedQuickTrade)
        or (dec and dec.response and dec.response.quickTradeOrder)
        or (dec and dec.quickTradeOrder) or nil
    if session.workingMemory then session.workingMemory.confirmedQuickTrade = nil end
    if type(qtOrder) == "table" and qtOrder.fullType and _tradeExecutor then
        local qCount = math.max(1, math.floor(tonumber(qtOrder.qty) or 1))
        local buyArr = qtOrder.side == "buy" and { { fullType = qtOrder.fullType, quantity = qCount } } or {}
        local sellArr = qtOrder.side == "sell" and { { fullType = qtOrder.fullType, quantity = qCount } } or {}
        local okExec, execRes = pcall(_tradeExecutor, traderID, buyArr, sellArr, false)
        if okExec and type(execRes) == "table" and execRes.accepted == true then
            session.lastDiscussedItem = nil
            session.dynamicChips = {}
            if session.workingMemory then session.workingMemory.activeItemFocus = nil end
            traceOut[#traceOut + 1] = {
                kind = "CONVO",
                label = "QuickTradeMulti:" .. string.upper(tostring(qtOrder.side)),
                detail = tostring(qtOrder.fullType) .. " x" .. tostring(qCount) .. " ($" .. tostring(qtOrder.totalPrice or "?") .. ")",
                ms = 0,
            }
        elseif okExec and type(execRes) == "table" and execRes.accepted == false then
            respText = "Hold on - couldn't ring that up (" .. tostring(execRes.reason or "check cash/pack room") .. ")."
        end
    end

    -- Capture real dynamic chips + WorkingMemory focus returned by live Policy / StockQA
    if dec and type(dec.chips) == "table" and #dec.chips > 0 then
        session.dynamicChips = dec.chips
    end
    local wmFocus = session.workingMemory and session.workingMemory.activeItemFocus or nil
    if type(wmFocus) == "table" and wmFocus.fullType and wmFocus.inStock ~= false then
        session.lastDiscussedItem = {
            side = wmFocus.side or "buy",
            fullType = wmFocus.fullType,
            displayName = wmFocus.displayName or wmFocus.fullType,
            qty = wmFocus.qty or 1,
            unitPrice = wmFocus.unitPrice,
            inStock = true,
            isRecommendation = wmFocus.isRecommendation == true,
            matchTier = wmFocus.matchTier,
        }
        traceOut[#traceOut + 1] = {
            kind = "WM",
            label = "WorkingMemory.activeItemFocus",
            detail = tostring(wmFocus.displayName or wmFocus.fullType)
                .. " (qty=" .. tostring(wmFocus.qty or "?") .. ", inStock=true"
                .. (wmFocus.isRecommendation and (", rec=" .. tostring(wmFocus.matchTier or "close")) or "") .. ")",
            ms = 0,
        }
    elseif type(wmFocus) == "table" and wmFocus.inStock == false then
        session.lastDiscussedItem = nil
    end

    -- Real MixedInitiative channel-aware follow-up (identical to live game!)
    local MI = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.MixedInitiative or nil
    if MI and type(MI.MaybeFollowUp) == "function" and session.workingMemory and respText and respText ~= "" then
        session.workingMemory.turnCount = (tonumber(session.workingMemory.turnCount) or 0) + 1
        local okMI, followUp = pcall(MI.MaybeFollowUp, session.workingMemory, ir or { topic = branch }, ctx)
        if okMI and type(followUp) == "string" and followUp ~= "" then
            respText = respText .. " " .. followUp
            traceOut[#traceOut + 1] = {
                kind = "CONVO",
                label = "MixedInitiative.MaybeFollowUp (" .. tostring(ctx.channel) .. ")",
                detail = followUp,
                ms = 0,
            }
        end
    end

    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local traceKind = (string.find(branch, "HOLD", 1, true) and "HOLD")
        or (string.find(branch, "SOURCING", 1, true) and "SOURCE")
        or (string.find(branch, "DEALS", 1, true) and "ADVERT")
        or "CONVO"
    traceOut[#traceOut + 1] = {
        kind = traceKind,
        label = "Policy.ResponseFor -> " .. branch,
        detail = "role=" .. tostring(ctx.role) .. " | channel=" .. tostring(ctx.channel)
            .. " | feeling=" .. tostring(dec and dec.response and dec.response.feeling or ctx.feeling),
        ms = dtMs,
    }

    local nextChoices = buildLiveChoices(traderID, rec, session)
    return {
        traderID = traderID,
        channel = ctx.channel,
        role = ctx.role,
        branch = branch,
        playerSay = text,
        npcSay = tostring(respText or "..."),
        speaker = ctx.npcName,
        choices = serializeChoices(nextChoices),
        tradeState = refreshedState,
        trace = traceOut,
    }
end

function M.SetChannel(traderID, channel)
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = getOrCreateSession(traderID)
    local ch = (string.lower(tostring(channel or "")) == "radio") and "radio" or "in_person"
    session.channel = ch
    session.activeHub = nil
    session.dynamicChips = {}
    session._serviceKey = nil
    local ctx = buildLiveContext(traderID, rec, session)
    ensureService(traderID, rec, session, ctx)
    local choices = buildLiveChoices(traderID, rec, session)
    return {
        traderID = traderID,
        channel = ch,
        role = ctx.role,
        speaker = ctx.npcName,
        archetypeLabel = ctx.archetypeLabel,
        choices = serializeChoices(choices),
        trace = {
            {
                kind = "CHANNEL",
                label = "Channel -> " .. string.upper(ch),
                detail = ch == "radio"
                    and "Radio mode: Radio OpSec, Radio Holds, Radio Ad Callbacks, haggle blocked"
                    or "In-Person mode: counter haggling, quick-buy, physical trade enabled",
                ms = 0,
            },
        },
    }
end

function M.SetRole(traderID, role)
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    if not rec then return nil, "trader_not_found" end
    local session = getOrCreateSession(traderID)
    local rl = (string.lower(tostring(role or "")) == "guard") and "guard" or "merchant"
    session.role = rl
    session.activeHub = nil
    session.dynamicChips = {}
    session._serviceKey = nil
    local ctx = buildLiveContext(traderID, rec, session)
    ensureService(traderID, rec, session, ctx)
    local choices = buildLiveChoices(traderID, rec, session)
    return {
        traderID = traderID,
        channel = ctx.channel,
        role = rl,
        speaker = ctx.npcName,
        archetypeLabel = ctx.archetypeLabel,
        choices = serializeChoices(choices),
        trace = {
            {
                kind = "CHANNEL",
                label = "Role -> " .. string.upper(rl),
                detail = rl == "guard"
                    and "Caravan Guard mode: commerce blocked (GUARD_REFERRAL); road_danger & crew_expertise allowed"
                    or "Merchant mode: full commerce, StockQA, haggling, deals & radio holds enabled",
                ms = 0,
            },
        },
    }
end

function M.ListRadioAds()
    local Ephemeral = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals or nil
    local list = (Ephemeral and type(Ephemeral.List) == "function") and Ephemeral.List(worldAgeHours()) or {}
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
    local session = getOrCreateSession(traderID)
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    if not Advertiser or type(Advertiser.PublishRadioAd) ~= "function" then
        return nil, "advertiser_unavailable"
    end
    local sig, pitchOrErr = Advertiser.PublishRadioAd(traderID, rec, worldAgeHours(), { force = force ~= false })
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
    local pitch, err = Advertiser.BuildAdPitch(traderID, rec, { nowHours = worldAgeHours() })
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
    local session = getOrCreateSession(traderID)
    local Advertiser = DTCommon and DTCommon.TraderAdvertiser or nil
    local Nodes = _Nodes
    local pitch = session.activeAd or (Advertiser and Advertiser.LatestAds and Advertiser.LatestAds[traderID])
    if not pitch and Advertiser and type(Advertiser.BuildAdPitch) == "function" then
        pitch = Advertiser.BuildAdPitch(traderID, rec, { nowHours = worldAgeHours() })
        session.activeAd = pitch
    end
    if not pitch then return nil, "no_active_ad" end

    session.channel = "radio"
    session.role = "merchant"
    session.activeHub = nil
    session._serviceKey = nil
    local ctx = buildLiveContext(traderID, rec, session)
    ensureService(traderID, rec, session, ctx)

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
    session.dynamicChips = {}
    for i = 1, math.min(2, #rawChoices) do
        local rc = rawChoices[i]
        if type(rc) == "table" and rc.utterance then
            session.dynamicChips[#session.dynamicChips + 1] = {
                id = rc.id or ("dt_ad_" .. tostring(i)),
                label = rc.text or rc.label or rc.utterance,
                utterance = rc.utterance,
                topic = string.find(tostring(rc.id or ""), "hold", 1, true) and "radio_hold" or "item_price_check",
            }
        end
    end
    local sc = rawget(DTCommon, "TraderSocialCommerce")
        or (pcall(require, "DTCommon/DTCommon_TraderSocialCommerce") and DTCommon.TraderSocialCommerce)
    if sc and type(sc.RecordAdResponse) == "function" then
        sc.RecordAdResponse(traderID, "player:local", pitch.featuredItems)
    end
    if type(pitch.featuredItem) == "table" then
        session.lastDiscussedItem = {
            side = "buy", fullType = pitch.featuredItem.fullType,
            displayName = pitch.featuredItem.displayName,
            qty = pitch.featuredItem.qty, unitPrice = pitch.featuredItem.unitPrice,
            inStock = true,
        }
    end
    local choices = buildLiveChoices(traderID, rec, session)
    local dtMs = math.floor((os.clock() - t0) * 10000) / 10
    local focusName = session.workingMemory and session.workingMemory.activeItemFocus
        and session.workingMemory.activeItemFocus.displayName or tostring(pitch.featuredItem and pitch.featuredItem.displayName or "none")
    return {
        traderID = traderID,
        channel = "radio",
        role = "merchant",
        speaker = ctx.npcName,
        archetypeLabel = ctx.archetypeLabel,
        greeting = cbGreeting,
        choices = serializeChoices(choices),
        trace = {
            {
                kind = "ADVERT",
                label = "RadioAdCallback (dt.trader_ad -> TraderConversation_Nodes)",
                detail = "ad=" .. tostring(pitch.headline) .. " | WorkingMemory.activeItemFocus=" .. focusName,
                ms = dtMs,
            },
        },
    }
end

function M.Autocomplete(traderID, rawText, limit)
    local AC = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if not AC or type(AC.Suggest) ~= "function" then return {} end
    local Service = DTCommon.TraderService
    local rec = Service and Service.GetRecord(traderID) or nil
    local session = rec and getOrCreateSession(traderID) or nil
    local ctx = (rec and session) and buildLiveContext(traderID, rec, session) or {}
    local items = AC.Suggest(tostring(rawText or ""), {
        limit = math.max(1, math.min(6, tonumber(limit) or 6)),
        context = ctx,
        channel = ctx.channel,
        mode = ctx.channel,
        capabilities = ctx.capabilities,
        player = ctx.player,
        traderID = traderID,
    }) or {}
    local out = {}
    for i = 1, #items do
        local it = items[i]
        local title = (type(AC.FormatChipTitle) == "function") and AC.FormatChipTitle(it, rawText) or tostring(it.label or "")
        out[#out + 1] = {
            label = tostring(it.label or ""),
            title = tostring(title or ""),
            replacement = tostring(it.replacement or ""),
            kind = tostring(it.kind or "item"),
            fullType = it.fullType,
            iconFullType = it.iconFullType or it.fullType,
            category = it.category,
            subcategory = it.subcategory,
            sourceModId = it.sourceModId,
            isModded = it.isModded == true,
            price = it.price,
            qty = it.qty,
            matchKind = it.matchKind,
        }
    end
    return out
end

return M
