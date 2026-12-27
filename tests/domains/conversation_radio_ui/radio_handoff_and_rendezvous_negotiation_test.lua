-- Regression tests for:
-- 1. Radio guard mic-pass handoff (pickup, dirty refresh persistence, DT.referral button, typed NLU).
-- 2. Two-step radio summon negotiation (no upfront price, yellow special button, Quote -> Accept/Decline).
-- 3. Negative approval refusal + DTCommon.EnforceRendezvousWillingness Sandbox toggle + RimWorld arrival/progress beats.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function flushSession(session)
    local guard = 0
    while (session.busy or #(session.queue or {}) > 0) and guard < 40 do
        guard = guard + 1
        if session.queue and session.queue[1] then
            session.queue[1].readyAt = 0
        end
        session:update()
    end
end

local function findChoice(list, id)
    for i = 1, #(list or {}) do
        if tostring(list[i] and list[i].id or "") == tostring(id) then
            return list[i], i
        end
    end
    return nil, nil
end

local function setupRadioEnv()
    T.addPackagePaths({
        { "DTCommon", "common" },
        { "DTCommon", "shared" },
        { "DTCommon", "client" },
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
        { "PsychopatzCore", "client" },
    })

    local clockMs = 1000
    _G.getTimeInMillis = function()
        clockMs = clockMs + 5000
        return clockMs
    end
    _G.getTimestampMs = _G.getTimeInMillis
    _G.Events = _G.Events or {}
    _G.Events.OnServerCommand = _G.Events.OnServerCommand or { Add = function() end }
    _G.Events.OnClientCommand = _G.Events.OnClientCommand or { Add = function() end }
    _G.Events.OnTick = _G.Events.OnTick or { Add = function() end }
    _G.getGameTime = function()
        return {
            getWorldAgeHours = function() return 24 end,
            getTimeOfDay = function() return 13 end,
        }
    end
    _G.getClimateManager = function()
        return {
            getRainIntensity = function() return 0 end,
            getFogIntensity = function() return 0 end,
        }
    end
    local stubPlayer = {
        getX = function() return 1000 end,
        getY = function() return 1000 end,
        getZ = function() return 0 end,
        getUsername = function() return "PsychoPatz" end,
        getDisplayName = function() return "Psycho patz" end,
    }
    _G.getPlayer = function() return stubPlayer end
    _G.getSpecificPlayer = function() return stubPlayer end

    local sentCommands = {}
    _G.sendClientCommand = function(player, mod, cmd, args)
        sentCommands[#sentCommands + 1] = { player = player, mod = mod, cmd = cmd, args = args }
    end

    _G.ISUIElement = _G.ISUIElement or { derive = function(self, name) local c = { Type = name }; c.__index = c; setmetatable(c, { __index = self }); return c end }
    local function makeISClass(name)
        local c = { Type = name }
        c.__index = c
        function c:derive(sub)
            local child = { Type = sub }
            child.__index = child
            setmetatable(child, { __index = self })
            return child
        end
        function c:new(x, y, w, h)
            return setmetatable({ x = x or 0, y = y or 0, width = w or 100, height = h or 24, children = {} }, self)
        end
        function c:initialise() end
        function c:instantiate() end
        function c:addChild(ch) self.children[#self.children + 1] = ch end
        return c
    end
    for _, clsName in ipairs({
        "ISButton", "ISPanel", "ISScrollingListBox", "ISCollapsableWindow",
        "ISTextEntryBox", "ISRichTextPanel", "ISLabel", "ISPanelJoypad", "ISTickBox",
        "ISResizeableButton", "ISComboBox", "ISSliderPanel", "ISUIElement",
    }) do
        _G[clsName] = _G[clsName] or makeISClass(clsName)
        package.preload["ISUI/" .. clsName] = function() return _G[clsName] end
    end
    _G.ISResizableButton = _G.ISResizeableButton
    if not _G._dtRadioTestISUILoaderInstalled then
        _G._dtRadioTestISUILoaderInstalled = true
        table.insert(package.loaders, function(modName)
            if type(modName) == "string" and string.sub(modName, 1, 5) == "ISUI/" then
                return function()
                    local leaf = string.match(modName, "([^/]+)$") or "ISUIElement"
                    _G[leaf] = _G[leaf] or makeISClass(leaf)
                    return _G[leaf]
                end
            end
            return nil
        end)
    end

    require "PsychopatzCore/Actors/PsychopatzActors"
    require "DTCommon/00_DTCommon_Init"
    T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Dialogue")
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Dialogue")

    local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
    local akClient = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
    akClient.Store = {}

    local actors = {
        npc_princess = {
            actorID = "npc_princess",
            displayName = "Princess Hayes",
            role = "trader",
            provider = "DTAbstract",
            providerState = "abstract",
            isFemale = true,
            relationship = { approval = 0, respect = 0, familiarity = 0, state = "neutral" },
        },
        npc_kristin = {
            actorID = "npc_kristin",
            displayName = "Kristin Bell",
            role = "guard",
            provider = "DTAbstract",
            providerState = "abstract",
            isFemale = true,
            relationship = { approval = 0, respect = 0, familiarity = 0, state = "neutral" },
        },
    }
    CoreClient.Store = CoreClient.Store or {}
    CoreClient.Store.actors = actors
    CoreClient.Actors = actors
    CoreClient.GetActor = function(id) return actors[tostring(id or "")] end
    CoreClient.GetPortraitSpec = function() return nil end
    CoreClient.RequestActorsIfDue = function() end

    local record = {
        n = "Princess Hayes",
        l = "npc_princess",
        m = { "npc_princess", "npc_kristin" },
        s = "READY",
        a = 1,
        ca = {
            actorID = "npc_princess",
            displayName = "Princess Hayes",
            provider = "DTAbstract",
            providerState = "abstract",
            specialtyID = "general_merchant",
            route = nil,
        },
    }
    DTCommon.Storage.ResetSession()
    DTCommon.Storage.GetData().t["trader_princess"] = record

    require "DTCommon/DTCommon_Config"
    require "DTCommon/DTCommon_RendezvousTerms"
    local Client = require "DTCommon/DTCommon_Client"
    local Conversation = require "DTCommon/DTCommon_TraderConversation"
    local Host = require "PsychopatzCore/UI/Conversation/PsychopatzConversationHost"
    local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
    local Lines = require "DTCommon/DTCommon_TraderDialogueLines"
    local Parser = PsychopatzCore.ConvoEngine.NLU.Parser
    local Pack = require "DTCommon/Conversation/Pack"
    Pack.Register()

    return {
        record = record,
        actors = actors,
        akClient = akClient,
        sentCommands = sentCommands,
        Client = Client,
        Conversation = Conversation,
        Host = Host,
        Policy = Policy,
        Lines = Lines,
        Parser = Parser,
        stubPlayer = stubPlayer,
    }
end

T.suite("conversation_radio_ui.radio_handoff_and_rendezvous_negotiation", function()
    T.test("radio_guard_handoff_survives_dirty_refresh_and_passes_mic_in_place", function()
        local env = setupRadioEnv()
        local spec, err = env.Conversation.BuildSpec("trader_princess", "npc_kristin", {
            mode = "radio",
            role = "guard",
            radioGuardPickup = true,
            allowRadioPickup = false,
            roster = env.record.m,
        })
        T.truthy(spec ~= nil, "guard radio spec built: " .. tostring(err))

        local host = env.Host.New(spec, { surface = "inline_radio", skipLifecycle = true })
        host:start()
        flushSession(host.session)

        -- Knowledge refresh (rebuildOnDirty) previously deleted radio_guard_handoff!
        host:markDirty("npc_kristin")
        host:flushDirty()
        flushSession(host.session)

        local choicesAfterDirty = host.choicesPart.choices or {}
        local handoffChoice, handoffIdx = findChoice(choicesAfterDirty, "referral_handoff_merchant")
        T.truthy(handoffChoice ~= nil, "Talk to Princess handoff survives rebuildOnDirty")
        T.equal(handoffIdx, 1, "handoff choice stays at top priority on radio")
        T.truthy(string.find(tostring(handoffChoice.text or ""), "Princess", 1, true) ~= nil,
            "handoff button displays referred merchant name: " .. tostring(handoffChoice.text))

        -- Clicking 'You selling anything?' (DT.referral) must play Kristin's line FIRST
        -- and then pass the mic in-place to Princess (no 'Hold on a second').
        local refChoice = findChoice(choicesAfterDirty, "DT.referral")
        T.truthy(refChoice ~= nil, "guard has DT.referral choice")
        T.equal(host.session.npcID, "npc_kristin", "guard active before DT.referral")

        host:selectChoice(refChoice)
        flushSession(host.session)

        T.equal(host.session.npcID, "npc_princess", "mic passed in-place to merchant npc_princess")
        local merchantChoices = host.choicesPart.choices or {}
        local summonChoice = findChoice(merchantChoices, "summon_trader")
        T.truthy(summonChoice ~= nil, "merchant landing exposes summon_trader after handoff")
        T.equal(summonChoice.variant, "warning", "summon_trader highlighted with yellow special variant")
        T.falsy(string.find(tostring(summonChoice.text or ""), "$", 1, true) ~= nil,
            "summon_trader must NOT spoil price before asking: " .. tostring(summonChoice.text))

        -- Typed NLU on radio to guard also signals DT.radio_handoff_merchant
        local buyIR = env.Parser.Parse("I'm looking to buy something.", { capabilities = {}, strictCapabilities = true })
        local buyRes = env.Policy.ResponseFor("trader_princess", buyIR, {
            actorID = "npc_kristin",
            traderID = "trader_princess",
            traderRole = "guard",
            conversationMode = "radio",
            relationship = { approval = 0 },
            knowledge = { nameKnown = true, knownName = "Kristin" },
        })
        T.equal(buyRes.branch, "GUARD_REFERRAL", "typed buy to guard routes to GUARD_REFERRAL")
        T.equal(buyRes.action, "DT.radio_handoff_merchant", "typed buy on radio emits DT.radio_handoff_merchant")

        local summonGuardIR = env.Parser.Parse("Can you head my way?", { capabilities = {}, strictCapabilities = true })
        local summonGuardRes = env.Policy.ResponseFor("trader_princess", summonGuardIR, {
            actorID = "npc_kristin",
            traderID = "trader_princess",
            traderRole = "guard",
            conversationMode = "radio",
            relationship = { approval = 0 },
            knowledge = { nameKnown = true, knownName = "Kristin" },
        })
        T.equal(summonGuardRes.branch, "GUARD_REFERRAL", "typed summon to guard routes to GUARD_REFERRAL")
        T.equal(summonGuardRes.action, "DT.radio_handoff_merchant", "typed summon on radio emits DT.radio_handoff_merchant")

        host:close("test_done")
    end)

    T.test("two_step_radio_summon_quote_accept_and_decline_loopback", function()
        local env = setupRadioEnv()
        local routedCount = 0
        local quoteCount = 0
        _G.sendClientCommand = function(_, _, cmd, args)
            if cmd == "QuoteRendezvous" then
                quoteCount = quoteCount + 1
                -- Simulate synchronous SP server response right inside sendClientCommand
                env.Client.HandleRendezvousQuoteResult({
                    accepted = true,
                    traderID = args.traderID,
                    distance = 601,
                    etaHours = 10.0,
                    minQuota = 55,
                    isFriend = false,
                    personality = "pragmatic",
                    timeWasterCount = 0,
                })
            elseif cmd == "RouteToPlayer" then
                routedCount = routedCount + 1
                env.record.ca.route = { active = true, waiting = false, minQuota = 55 }
                env.Client.HandleRouteToPlayerResult({
                    accepted = true,
                    traderID = args.traderID,
                    distance = 601,
                    etaHours = 10.0,
                    minQuota = 55,
                })
            end
        end

        local spec = env.Conversation.BuildSpec("trader_princess", "npc_princess", {
            mode = "radio",
            role = "merchant",
            allowRadioPickup = false,
            roster = env.record.m,
        })
        local host = env.Host.New(spec, { surface = "inline_radio", skipLifecycle = true })
        host:start()
        flushSession(host.session)

        -- 1. Click summon_trader -> synchronous quote loopback enters rendezvous_confirm
        local summonChoice = findChoice(host.choicesPart.choices, "summon_trader")
        T.truthy(summonChoice ~= nil, "summon_trader exists on merchant radio landing")
        T.equal(summonChoice.variant, "warning", "summon_trader has yellow variant")
        host:selectChoice(summonChoice)
        flushSession(host.session)

        T.equal(quoteCount, 1, "QuoteRendezvous dispatched once")
        T.equal(routedCount, 0, "RouteToPlayer NOT dispatched before accept")
        T.equal(host.session.currentNodeID, "rendezvous_confirm", "entered rendezvous_confirm node")

        local acceptChoice = findChoice(host.choicesPart.choices, "rendezvous_accept")
        local declineChoice = findChoice(host.choicesPart.choices, "rendezvous_decline")
        T.truthy(acceptChoice ~= nil, "rendezvous_accept sub-button shown")
        T.truthy(declineChoice ~= nil, "rendezvous_decline sub-button shown")
        T.equal(acceptChoice.variant, "warning", "accept button carries yellow special highlight")
        T.truthy(string.find(tostring(acceptChoice.text or ""), "$55", 1, true) ~= nil,
            "accept button shows quoted $55 trade quota: " .. tostring(acceptChoice.text))
        T.falsy(declineChoice.variant == "danger" or declineChoice.variant == "warning",
            "decline button remains standard style")

        -- 2. Declining returns cleanly to landing with zero RouteToPlayer calls
        host:selectChoice(declineChoice)
        flushSession(host.session)
        T.equal(routedCount, 0, "declining never dispatches RouteToPlayer")
        T.equal(host.session.currentNodeID, "landing", "declining returns to landing")

        -- 3. Re-request quote and accept -> dispatches RouteToPlayer and updates landing
        local summonAgain = findChoice(host.choicesPart.choices, "summon_trader")
        host:selectChoice(summonAgain)
        flushSession(host.session)
        T.equal(host.session.currentNodeID, "rendezvous_confirm", "re-entered rendezvous_confirm")
        local acceptAgain = findChoice(host.choicesPart.choices, "rendezvous_accept")
        host:selectChoice(acceptAgain)
        flushSession(host.session)
        host:flushDirty()
        flushSession(host.session)

        T.equal(routedCount, 1, "accepting dispatches RouteToPlayer once")
        T.equal(host.session.currentNodeID, "landing", "accepting returns to landing")
        local updatedSummon = findChoice(host.choicesPart.choices, "summon_trader")
        T.truthy(updatedSummon and updatedSummon.enabled == false, "en-route summon button disabled")
        T.truthy(findChoice(host.choicesPart.choices, "cancel_rendezvous") ~= nil, "cancel_rendezvous appears en route")

        host:close("test_done")
    end)

    T.test("willingness_sandbox_toggle_and_arrival_progress_dialogue", function()
        local env = setupRadioEnv()
        local Config = DTCommon.Config

        -- Default sandbox toggle is ON (true)
        _G.SandboxVars = { DTCommon = {} }
        T.equal(Config.ShouldEnforceRendezvousWillingness(), true, "EnforceRendezvousWillingness defaults to true")
        _G.SandboxVars = { DTCommon = { EnforceRendezvousWillingness = false } }
        T.equal(Config.ShouldEnforceRendezvousWillingness(), false, "EnforceRendezvousWillingness respects false")
        _G.SandboxVars = { DTCommon = { EnforceRendezvousWillingness = true } }

        -- Arrival greeting in-person when caravan is waiting OR still active rendezvous at nearby meet
        env.record.ca.route = { active = true, waiting = false, kind = "rendezvous", minQuota = 55 }
        env.actors.npc_princess.providerState = "materialized"
        local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        CoreClient.GetPortraitSpec = function() return { isFemale = true } end
        local arrivalSpec = env.Conversation.BuildSpec("trader_princess", "npc_princess", {
            mode = "in_person",
            role = "merchant",
            allowRadioPickup = false,
            roster = env.record.m,
        })
        T.truthy(arrivalSpec and arrivalSpec.nodes and arrivalSpec.nodes.landing, "arrival spec built")
        local arrivalLine = tostring(arrivalSpec.nodes.landing.npc or "")
        T.truthy(string.find(arrivalLine, "55", 1, true) ~= nil,
            "active rendezvous arrival greeting reminds player of $55 quota: " .. arrivalLine)

        -- DT.trade is pinned to slot #1 with yellow special variant and [Trade] label
        local landingChoices = arrivalSpec.nodes.landing.choices(arrivalSpec.context, nil)
        T.truthy(type(landingChoices) == "table" and #landingChoices > 0, "in-person landing choices built")
        T.equal(landingChoices[1].id, "DT.trade", "DT.trade is pinned at slot #1")
        T.equal(landingChoices[1].variant, "warning", "DT.trade uses yellow special highlight")
        T.truthy(string.find(tostring(landingChoices[1].text or ""), "[Trade]", 1, true) ~= nil,
            "DT.trade clearly labeled with [Trade]: " .. tostring(landingChoices[1].text))

        -- Known contact (introduced over radio) never gets first-meet night stranger line
        env.record.ca.route = nil
        env.akClient.Store["npc_princess"] = { nameKnown = true, knownName = "Princess", roleKnown = true, knownRoleLabel = "Merchant" }
        local knownSpec = env.Conversation.BuildSpec("trader_princess", "npc_princess", {
            mode = "in_person",
            role = "merchant",
            allowRadioPickup = false,
            suppressStartPrompt = true,
            roster = env.record.m,
        })
        T.equal(knownSpec.suppressStartPrompt, true, "suppressStartPrompt passes through from options")
        local knownLine = string.lower(tostring(knownSpec.nodes.landing.npc or ""))
        T.falsy(string.find(knownLine, "who are you", 1, true) ~= nil
            or string.find(knownLine, "stranger walking up", 1, true) ~= nil,
            "radio-introduced merchant must not ask 'Who are you?': " .. tostring(knownSpec.nodes.landing.npc))

        -- Refusal & progress dialogue pools return non-empty ASCII lines
        local negRefuse = env.Lines.RendezvousRefuse("negative_approval", { approval = -5 }, "t:neg")
        T.truthy(type(negRefuse) == "string" and #negRefuse > 10, "negative_approval refusal line present")
        local genProg = env.Lines.RendezvousProgress({ status = "generous", fulfilled = 130, required = 55 }, { approval = 10 }, "t:gen")
        T.truthy(string.find(genProg, "130", 1, true) ~= nil, "generous progress mentions fulfilled amount: " .. genProg)
        local partProg = env.Lines.RendezvousProgress({ status = "partial", fulfilled = 25, required = 55, remaining = 30 }, { approval = 0 }, "t:part")
        T.truthy(string.find(partProg, "30", 1, true) ~= nil, "partial progress mentions remaining amount: " .. partProg)
    end)

    T.test("map_tracking_strict_knowledge_gating_and_multi_trader_pins", function()
        local env = setupRadioEnv()
        local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        local MapTracking = require "PsychopatzCore/World/PsychopatzMapTracking"
        local Presentation = require "DTCommon/DTCommon_TraderPresentation"
        MapTracking.ResetForTests()
        env.akClient.Store = {}

        -- 1. Before introduction, map label must NEVER leak raw record.n ("Princess Hayes")
        local viewsBefore = Presentation.ListTraderViews(true, 100)
        local princessView = nil
        for i = 1, #viewsBefore do
            if viewsBefore[i].actorID == "npc_princess" then princessView = viewsBefore[i]; break end
        end
        T.truthy(princessView ~= nil, "Princess trader view resolved")
        T.falsy(string.find(tostring(princessView.label or ""), "Princess", 1, true) ~= nil,
            "unintroduced map label must not leak raw first name: " .. tostring(princessView.label))
        T.falsy(string.find(tostring(princessView.label or ""), "Hayes", 1, true) ~= nil,
            "unintroduced map label must not leak raw surname: " .. tostring(princessView.label))
        T.truthy(string.find(tostring(princessView.label or ""), "Unknown Trader", 1, true) ~= nil,
            "unintroduced trader shows Unknown Trader: " .. tostring(princessView.label))

        -- 2. After learning first name + role, label shows Princess | Merchant (still no raw surname)
        env.akClient.Store["npc_princess"] = {
            nameKnown = true,
            knownName = "Princess",
            roleKnown = true,
            knownRoleLabel = "Merchant",
        }
        local viewsAfter = Presentation.ListTraderViews(true, 200)
        local knownView = nil
        for i = 1, #viewsAfter do
            if viewsAfter[i].actorID == "npc_princess" then knownView = viewsAfter[i]; break end
        end
        T.truthy(string.find(tostring(knownView.label or ""), "Princess | Merchant", 1, true) ~= nil,
            "known trader shows gated name + role: " .. tostring(knownView.label))
        T.falsy(string.find(tostring(knownView.label or ""), "Hayes", 1, true) ~= nil,
            "known first name must still not leak unknown surname: " .. tostring(knownView.label))

        -- 3. Multi-tracking preserves manual pins while auto-untracking cancelled auto_rendezvous pins
        env.record.ca.route = { active = true, waiting = false, minQuota = 55 }
        CoreClient.AddTracked("npc_princess", { pinnedBy = "auto_rendezvous", category = "trader" })
        CoreClient.AddTracked("npc_kristin", { pinnedBy = "manual", category = "trader" })
        T.equal(MapTracking.Count({ category = "trader" }), 2, "tracks multiple traders simultaneously")

        local resolved = MapTracking.ResolvePin(MapTracking.GetPin("npc_princess"), {
            playerPos = { x = 1000, y = 1000, z = 0 },
        })
        T.equal(resolved.category, "trader", "metadata provider classifies trader category")
        T.equal(resolved.label, "Princess | Merchant", "metadata provider uses strict knowledge-gated label")
        T.equal(resolved.status, "EN ROUTE", "metadata provider reports live EN ROUTE status")
        T.equal(resolved.frequencyKhz, nil, "undiscovered radio frequency stays hidden")

        CoreClient.RemoveTracked("npc_princess", { onlyPinnedBy = "auto_rendezvous" })
        CoreClient.RemoveTracked("npc_kristin", { onlyPinnedBy = "auto_rendezvous" })
        T.equal(CoreClient.IsTracked("npc_princess"), false, "auto_rendezvous pin cleared on cancel")
        T.equal(CoreClient.IsTracked("npc_kristin"), true, "manual pin preserved on cancel")

        -- 4. Unified trade access accepts mode="in_person" for DTAbstract (no empty Trade UI)
        --    via the real Integrations registry (zero first-party mocks).
        local seenModes = {}
        DTCommon.Integrations.RegisterTraderAdapter("test_in_person_check", {
            priority = 999,
            matches = function() return true end,
            validateAccess = function(_, _, mode)
                seenModes[#seenModes + 1] = tostring(mode)
                return tostring(mode) == "nearby", "ok"
            end,
        })
        local okInPerson, reasonInPerson = DTCommon.TraderService.ValidateTradeAccess(
            env.stubPlayer, "trader_princess", "in_person", "npc_princess"
        )
        DTCommon.Integrations.UnregisterTraderAdapter("test_in_person_check")
        T.equal(okInPerson, true, "ValidateTradeAccess normalizes in_person -> nearby for abstract traders: " .. tostring(reasonInPerson))
        T.equal(seenModes[1], "nearby", "DTCommon normalizes in_person to nearby before adapter check")

        MapTracking.ResetForTests()
    end)
end)

T.finish()
