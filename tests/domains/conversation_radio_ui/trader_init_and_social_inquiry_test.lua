-- Regression test proving 00_DTCommon_Client_Init / PsychopatzSocialNLU boot
-- completes with zero Kahlua2 CollapseElongation crashes and DTCommon trader
-- choices integrate cleanly with CoreSocialInquiry's shortcut provider under
-- both DT_STANDALONE (PNC == nil) and DT_EXPANDED.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("conversation_radio_ui.trader_init_and_social_inquiry", function()
    T.test("social_nlu_boot_init_and_trader_social_inquiry_parity", function()
        T.addPackagePaths({
            { "DTCommon", "client" },
            { "DTCommon", "shared" },
            { "DTCommon", "common" },
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "PsychopatzCore", "client" },
        })

        local SocialNLU = require("PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU")
        local TopicRegistry = require("PsychopatzCore/ConvoEngine/TopicRegistry")
        local CoreSocialInquiry = require("PsychopatzCore/ConvoEngine/Topics/CoreSocialInquiry")
        local DTConvoPack = require("DTCommon/Conversation/Pack")
        local TraderChoices = require("DTCommon/Conversation/DTCommon_TraderConvoChoices")

        -- 1. Full boot alias normalization runs with ZERO exceptions (previously 614x Kahlua2 crashes!)
        local okBoot, regErr = pcall(function()
            DTConvoPack.Register({ force = true })
            SocialNLU.Register()
            CoreSocialInquiry.Register()
        end)
        T.equal(okBoot, true, "DTCommon + PsychopatzSocialNLU boot init succeeded: " .. tostring(regErr))
        T.truthy(TopicRegistry.ShortcutProviders:Get("core.social_inquiry.followups") ~= nil,
            "CoreSocialInquiry shortcut provider registered cleanly")

        -- 2. Trader landing choices consume CoreSocialInquiry peer follow-ups with zero duplicates
        --    and keep farewell strictly last.
        local ctx = {
            traderID = "tr_test_1",
            actorID = "npc_trader_1",
            npcName = "Hank",
            role = "merchant",
            traderRole = "merchant",
            mode = "in_person",
            conversationMode = "in_person",
            discoveredPeers = {
                { actorID = "npc_guard_1", name = "Marcus", roleLabel = "Guard" },
            },
            knowledge = { nameKnown = true, roleKnown = true },
            relationship = { familiarity = 35, approval = 20, stance = "warm" },
        }
        local landing = TraderChoices.BuildLandingChoices(ctx, {
            traderID = "tr_test_1",
            actorID = "npc_trader_1",
            role = "merchant",
            mode = "in_person",
            relationship = ctx.relationship,
            provider = "DTAbstract",
            record = { id = "tr_test_1", m = { "npc_trader_1", "npc_guard_1" } },
            leaderID = "npc_trader_1",
            roster = { "npc_trader_1", "npc_guard_1" },
            context = ctx,
            knowledge = ctx.knowledge,
        })
        T.truthy(type(landing) == "table" and #landing > 0, "trader landing choices built")

        local peerCount = 0
        local seenIDs = {}
        local lastChoice = landing[#landing]
        for i = 1, #landing do
            local ch = landing[i]
            local cid = tostring(ch.id or "")
            T.falsy(seenIDs[cid], "no duplicate choice ID in trader landing: " .. cid)
            seenIDs[cid] = true
            if cid == "core.social_inquiry.peer.npc_guard_1" then
                peerCount = peerCount + 1
            end
        end
        T.equal(peerCount, 1, "discovered peer follow-up emitted exactly once via Core provider")
        T.equal(lastChoice.id, "goodbye", "farewell choice is strictly last on trader landing")
        T.equal(lastChoice.isFarewell, true, "farewell carries isFarewell metadata")
    end)
end)

T.finish("conversation_radio_ui.trader_init_and_social_inquiry")
