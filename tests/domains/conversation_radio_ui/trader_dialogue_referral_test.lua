-- DynamicTrading unit tests for natural dialogue pools and mutual referral knowledge.
-- Covers DTCommon_TraderDialogueLines and DTCommon_TraderReferral.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local BAD_GLYPHS = { "\194\183", "\226\128\148", "\226\128\147" } -- ·, —, –

local function assertAsciiSafe(text, label)
    assert(type(text) == "string", label .. " expected string, got " .. type(text))
    for i = 1, #BAD_GLYPHS do
        assert(string.find(text, BAD_GLYPHS[i], 1, true) == nil,
            label .. " contains unsupported non-ASCII UI glyph: " .. text)
    end
end

local function assertNoRoboticTerms(text, label)
    local lower = string.lower(tostring(text or ""))
    assert(string.find(lower, "open trading", 1, true) == nil,
        label .. " must not contain 'open trading': " .. tostring(text))
    assert(string.find(lower, "ledger", 1, true) == nil,
        label .. " must not contain 'ledger': " .. tostring(text))
end

local function loadModulesWithKnowledgeStub()
    T.addPackagePaths({
        { "DTCommon", "common" },
        { "DTCommon", "shared" },
        { "DTCommon", "client" },
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
        { "PsychopatzCore", "client" },
    })
    Events = Events or {}
    Events.OnServerCommand = Events.OnServerCommand or { Add = function() end }
    Events.OnClientCommand = Events.OnClientCommand or { Add = function() end }
    sendClientCommand = function() end
    getSpecificPlayer = function() return nil end
    getPlayer = function() return nil end

    require "PsychopatzCore/Actors/PsychopatzActors"
    package.loaded["PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"] = nil
    package.loaded["DTCommon/DTCommon_TraderDialogueLines"] = nil
    package.loaded["DTCommon/DTCommon_TraderReferral"] = nil
    local akClient = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
    akClient.Store = {}
    local calls = { disclosures = {}, referrals = {} }
    local origDisclose = akClient.RequestDisclosure
    local origSubmit = akClient.SubmitReferral
    akClient.RequestDisclosure = function(actorID, topic, opts)
        calls.disclosures[#calls.disclosures + 1] = { actorID = actorID, topic = topic, opts = opts }
        return origDisclose(actorID, topic, opts)
    end
    akClient.SubmitReferral = function(sourceID, subjectID, facts, opts)
        calls.referrals[#calls.referrals + 1] = {
            sourceID = sourceID, subjectID = subjectID, facts = facts, opts = opts,
        }
        return origSubmit(sourceID, subjectID, facts, opts)
    end

    T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Dialogue")
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Dialogue")
    local Lines = require "DTCommon/DTCommon_TraderDialogueLines"
    local Referral = require "DTCommon/DTCommon_TraderReferral"
    return Lines, Referral, akClient.Store, calls
end

T.suite("conversation_radio_ui.trader_dialogue_referral", function()
    T.test("dialogue_lines_tones_pools_and_ascii_safety", function()
        local Lines = loadModulesWithKnowledgeStub()
        assert(Lines.ClassifyTone({ approval = 30 }) == "friendly", "expected friendly")
        assert(Lines.ClassifyTone({ trust = 30 }) == "friendly", "expected friendly via trust")
        assert(Lines.ClassifyTone({ commercial = { totalTrades = 3 } }) == "friendly", "expected friendly via trades")
        assert(Lines.ClassifyTone({ approval = 0, trust = 0 }) == "neutral", "expected neutral")
        assert(Lines.ClassifyTone({ approval = -5 }) == "cautious", "expected cautious")
        assert(Lines.ClassifyTone({ approval = -20 }) == "hostile", "expected hostile")
        assert(Lines.ClassifyTone({ state = "enemy" }) == "hostile", "expected hostile via state")

        assert(Lines.CanRevealReferredName({ approval = 30 }) == true, "friendly reveals name")
        assert(Lines.CanRevealReferredName({ approval = 0 }) == true, "neutral reveals name")
        assert(Lines.CanRevealReferredName({ approval = -5 }) == false, "cautious hides name")
        assert(Lines.CanRevealReferredName({ hostile = true }) == false, "hostile hides name")

        local rels = {
            friendly = { approval = 30 },
            neutral = { approval = 0 },
            cautious = { approval = -5 },
            hostile = { approval = -25 },
        }
        for tone, rel in pairs(rels) do
            local seed = "seed:" .. tone
            local mc = Lines.TradeChoice("merchant", "nearby", rel, seed)
            local gc = Lines.TradeChoice("guard", "nearby", rel, seed)
            local mr = Lines.TradeReply("merchant", "nearby", rel, { greed = 0.5 }, seed)
            local rr = Lines.TradeReply("merchant", "radio", rel, { greed = 0.5 }, seed)
            local og = Lines.OccupationReply("guard", rel, seed)
            local om = Lines.OccupationReply("merchant", rel, seed)
            local g2m = Lines.GuardToMerchantReferral(rel, "Bob", Lines.CanRevealReferredName(rel), seed)
            local m2g = Lines.MerchantToGuardReferral(rel, "Janine", Lines.CanRevealReferredName(rel), seed)
            local deal = Lines.PostTradeReaction(rel, { trades = 1 }, seed)
            local nodeal = Lines.PostTradeReaction(rel, { trades = 0 }, seed)
            local pickup = Lines.RadioGuardPickup(rel, "Bob", Lines.CanRevealReferredName(rel), seed)

            local texts = { mc, gc, mr, rr, og, om, g2m, m2g, deal, nodeal, pickup }
            for i = 1, #texts do
                assertAsciiSafe(texts[i], tone .. "[" .. i .. "]")
                assertNoRoboticTerms(texts[i], tone .. "[" .. i .. "]")
            end
        end

        assert(Lines.HandoffChoiceLabel("Bob", true, true, "merchant") == "Talk to Bob", "known name handoff")
        assert(Lines.HandoffChoiceLabel("Bob", false, true, "merchant") == "Talk to the merchant", "known merchant role handoff")
        assert(Lines.HandoffChoiceLabel("Janine", false, true, "guard") == "Talk to the guard", "known guard role handoff")
        assert(Lines.HandoffChoiceLabel("Janine", false, false, "guard") == "Talk to them", "unknown handoff")

        assert(Lines.FormatRadioCallsign(91200) == "91.2 MHz", "callsign format")
        assert(Lines.FormatRadioCallsign(0) == nil, "zero freq returns nil")

        local clean = "Copy that."
        assert(Lines.ApplySignalFlavor(clean, { quality = 0.8 }, "s1") == clean, "strong signal untouched")
        local weak = Lines.ApplySignalFlavor(clean, { state = "weak" }, "s1")
        assert(#weak > #clean, "weak signal adds static flavor")
        assertAsciiSafe(weak, "weak_signal")
    end)

    T.test("format_public_label_strictly_gates_name_and_role", function()
        local _, Referral = loadModulesWithKnowledgeStub()
        assert(Referral.FormatPublicLabel("Bob", false, nil) == "Stranger", "unintroduced must be Stranger")
        assert(Referral.FormatPublicLabel("Bob", false, { roleKnown = false, knownRoleLabel = "Merchant" }) == "Stranger",
            "unknown role must not leak")
        assert(Referral.FormatPublicLabel("Bob", false, { roleKnown = true, knownRoleLabel = "Guard" }) == "Stranger | Guard",
            "known role with unknown name uses ASCII pipe")
        assert(Referral.FormatPublicLabel("Bob", true, { roleKnown = false }) == "Bob", "known name without role")
        assert(Referral.FormatPublicLabel("Bob", true, { roleKnown = true, knownRoleLabel = "Merchant" }) == "Bob | Merchant",
            "known name and role uses ASCII pipe")
        assert(Referral.FormatPublicLabel("Bob", true, { roleKnown = true, knownRoleLabel = "Merchant" },
            { includeRole = false }) == "Bob", "includeRole=false omits role")
    end)

    T.test("mutual_guard_and_merchant_referrals_respect_relationship", function()
        local _, Referral, store, calls = loadModulesWithKnowledgeStub()
        local record = {
            l = "npc_merchant",
            n = "Wai Sterling",
            ca = { actorID = "npc_merchant", displayName = "Wai Sterling", provider = "DTAbstract" },
            m = { "npc_merchant", "npc_guard" },
        }

        -- Neutral guard reveals merchant first name + role, and guard's own role
        local gCtx = { actorID = "npc_guard", provider = "DTAbstract", knowledge = {}, relationship = { approval = 0 } }
        local res = Referral.PerformGuardToMerchantReferral(gCtx, record, "npc_guard", {
            relationship = { approval = 0 },
        })
        assert(res.referredActorID == "npc_merchant", "referred leader")
        assert(res.referredNameKnown == true and res.referredName == "Wai", "first name only revealed")
        assert(res.referredRoleID == "merchant", "merchant role revealed")
        assert(store["npc_guard"] and store["npc_guard"].roleKnown == true and store["npc_guard"].knownRoleID == "guard",
            "guard disclosed own role")
        assert(store["npc_merchant"] and store["npc_merchant"].nameKnown == true
            and store["npc_merchant"].knownName == "Wai"
            and store["npc_merchant"].roleKnown == true
            and store["npc_merchant"].knownRoleID == "merchant",
            "merchant name+role recorded")
        assertAsciiSafe(res.text, "guard_to_merchant_neutral")
        assert(#calls.referrals == 1, "submitted Core referral")

        -- Cautious guard reveals merchant role ONLY, never name
        store["npc_merchant"] = nil
        local cCtx = { actorID = "npc_guard2", provider = "DTAbstract", knowledge = {}, relationship = { approval = -5 } }
        local cRes = Referral.PerformGuardToMerchantReferral(cCtx, record, "npc_guard2", {
            relationship = { approval = -5 },
        })
        assert(cRes.referredNameKnown == false and cRes.referredName == nil, "cautious guard must not leak name")
        assert(string.find(cRes.text, "Wai", 1, true) == nil, "cautious referral text must not contain merchant name")
        assert(store["npc_merchant"] and store["npc_merchant"].roleKnown == true
            and store["npc_merchant"].nameKnown ~= true,
            "cautious referral records role only")
        assertAsciiSafe(cRes.text, "guard_to_merchant_cautious")

        -- Friendly merchant mutual referral reveals guard first name + role
        local mCtx = { actorID = "npc_merchant", provider = "DTAbstract", knowledge = {}, relationship = { approval = 30 } }
        local mRes = Referral.PerformMerchantToGuardReferral(mCtx, record, "npc_merchant", {
            relationship = { approval = 30 },
            resolveActor = function(id)
                if id == "npc_guard" then return { displayName = "Janine Major" } end
                return nil
            end,
        })
        assert(mRes.referredActorID == "npc_guard", "referred guard")
        assert(mRes.referredNameKnown == true and mRes.referredName == "Janine", "guard first name only")
        assert(store["npc_guard"] and store["npc_guard"].nameKnown == true and store["npc_guard"].knownName == "Janine",
            "guard name recorded")
        assertAsciiSafe(mRes.text, "merchant_to_guard_friendly")
    end)

    T.test("radio_guard_pickup_and_handoff", function()
        local _, Referral, store = loadModulesWithKnowledgeStub()
        local roster = { "npc_merchant", "npc_guard" }
        assert(Referral.PickRadioGuardPickup("trader:1", "npc_merchant", roster, { mode = "nearby", forceGuardPickup = true }) == nil,
            "nearby must not trigger radio pickup")
        assert(Referral.PickRadioGuardPickup("trader:1", "npc_merchant", roster, { mode = "radio", allowRadioPickup = false, forceGuardPickup = true }) == nil,
            "allowRadioPickup=false must disable pickup")
        local picked = Referral.PickRadioGuardPickup("trader:1", "npc_merchant", roster, { mode = "radio", forceGuardPickup = true })
        assert(picked == "npc_guard", "radio pickup selects non-leader guard")

        local record = { l = "npc_merchant", ca = { actorID = "npc_merchant", displayName = "Wai Sterling", provider = "DTAbstract" } }
        local res = Referral.PerformRadioGuardPickup({ actorID = "npc_guard", knowledge = {} }, record, "npc_guard", "npc_merchant", {
            relationship = { approval = 10 },
        })
        assert(res.referredNameKnown == true and res.referredName == "Wai", "radio guard reveals merchant first name")
        assert(store["npc_guard"].roleKnown == true and store["npc_guard"].knownRoleID == "guard", "radio guard discloses role")
        assert(store["npc_merchant"].roleKnown == true and store["npc_merchant"].knownRoleID == "merchant", "radio pickup discloses merchant role")
        assertAsciiSafe(res.text, "radio_guard_pickup")
    end)

    T.test("survivor_scrap_barter_profile_stays_out_of_merchant_pool", function()
        T.addPackagePaths()
        local Lines = loadModulesWithKnowledgeStub()
        local Archetypes = require "DTCommon/Registries/TraderArchetypeRegistry"
        require "DTCommon/Definitions/TraderArchetypes/FieldMedic"
        require "DTCommon/Definitions/TraderArchetypes/Provisioner"
        require "DTCommon/Definitions/TraderArchetypes/ArmsDealer"
        require "DTCommon/Definitions/TraderArchetypes/Quartermaster"
        require "DTCommon/Definitions/TraderArchetypes/Mechanic"
        require "DTCommon/Definitions/TraderArchetypes/Builder"
        require "DTCommon/Definitions/TraderArchetypes/Outfitter"
        require "DTCommon/Definitions/TraderArchetypes/Tech"
        require "DTCommon/Definitions/TraderArchetypes/Scavenger"
        require "DTCommon/Definitions/TraderArchetypes/GeneralMerchant"
        require "DTCommon/Definitions/TraderArchetypes/Drifter"
        local scrap = Archetypes.Get("drifter")
        assert(type(scrap) == "table", "drifter archetype registered")
        assert(scrap.excludeFromMerchantPool == true, "scrap excluded from merchant pool")
        assert(scrap.tier == "scrap", "scrap tier set")
        assert(scrap.itemCount == 6, "small scrap stock count")
        assert(scrap.maxBasePrice == 60, "low scrap price cap")
        for i = 1, 25 do
            local picked = Archetypes.PickForSeed("merchant_seed_" .. tostring(i), "default")
            assert(picked and picked.id ~= "drifter", "proper merchant must never roll drifter")
        end
        local budget = Archetypes.DeriveBudget("survivor_1", scrap, "default")
        assert(budget >= 40 and budget <= 600, "scrap budget scaled low: " .. tostring(budget))
        local reply = Lines.OccupationReply("survivor", { approval = 0 }, "surv:1")
        assert(string.find(string.lower(reply), "junk", 1, true) ~= nil
            or string.find(string.lower(reply), "scrap", 1, true) ~= nil,
            "survivor occupation mentions junk/scrap barter")
        assertAsciiSafe(reply, "survivor_occupation")
    end)

    T.test("radio_guard_pickup_roll_and_mode_dialogue_variants", function()
        local Lines, Referral = loadModulesWithKnowledgeStub()
        local picked = Referral.PickRadioGuardPickup("tr_test_1", "n_lead", { "n_lead", "n_guard" }, {
            mode = "radio", roll = 10,
        })
        local skipped = Referral.PickRadioGuardPickup("tr_test_1", "n_lead", { "n_lead", "n_guard" }, {
            mode = "radio", roll = 80,
        })
        assert(picked == "n_guard", "low roll selects guard pickup")
        assert(skipped == nil, "high roll routes directly to merchant")

        local occRadio = Lines.OccupationReply("guard", { approval = 0 }, "g1", "radio")
        local occNearby = Lines.OccupationReply("guard", { approval = 0 }, "g1", "nearby")
        assert(occRadio ~= occNearby, "guard occupation differentiates radio vs nearby")
        local watchRadio = Lines.GuardWatchReply({ approval = 0 }, "g1", "radio")
        local watchNearby = Lines.GuardWatchReply({ approval = 0 }, "g1", "nearby")
        assert(watchRadio ~= watchNearby, "guard watch reply differentiates radio vs nearby")
        local refRadio = Lines.GuardToMerchantReferral({ approval = 0 }, "Charles", true, "g1", "radio")
        local refNearby = Lines.GuardToMerchantReferral({ approval = 0 }, "Charles", true, "g1", "nearby")
        assert(refRadio ~= refNearby, "guard referral differentiates radio vs nearby")
        assertAsciiSafe(occRadio, "occ_radio")
        assertAsciiSafe(watchRadio, "watch_radio")
        assertAsciiSafe(refRadio, "ref_radio")
    end)
end)

return T.finish("conversation_radio_ui.trader_dialogue_referral")
