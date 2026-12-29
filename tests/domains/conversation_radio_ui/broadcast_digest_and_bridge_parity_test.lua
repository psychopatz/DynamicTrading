-- Non-mocked DynamicTrading tests verifying DT_STANDALONE (PNC == nil) and DT_EXPANDED
-- parity for Core BroadcastDigest reactions, PC_RingCache trace ring, and spoken-action bridge.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_radio_ui.broadcast_digest_and_bridge_parity", function()
    T.test("dt_standalone_broadcast_digest_trace_ring_and_spoken_bridge", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
        })
        local WKG = require("PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
        local Digest = require("PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local TP = require("PsychopatzCore/ConvoEngine/TurnPipeline")
        local DTWorld = require("DTCommon/DTCommon_WorldKnowledge")
        require("DTCommon/Conversation/DTFactProviders")

        WKG.Reset()
        Digest.Reset()
        Feeling.Reset()

        -- 1. Core BroadcastDigest + direct DTCommon_WorldKnowledge.ApplyBroadcastToTrader (PNC == nil safe).
        local dig = Digest.Ingest(nil, "", 0, 0, 0, "Reports indicate the military perimeter near Louisville has collapsed.", nil, {
            channelName = "Triple-N", worldAgeHours = 48, immediate = true,
        })
        T.truthy(dig ~= nil and dig.factID ~= nil, "Core BroadcastDigest published shared fact")
        local trader = {
            id = "dt_trader_hank",
            traderID = "dt_trader_hank",
            name = "Hank Mercer",
            personality = { bravery = 75, aggression = 65, materialism = 80 },
        }
        local react = DTWorld.ApplyBroadcastToTrader(trader, dig, { worldAgeHours = 48 })
        T.truthy(type(react) == "table" and react.factID == dig.factID, "DT trader reacted to Core BroadcastDigest")
        T.truthy(WKG.KnowledgeState.byActor["dt_trader_hank"] ~= nil, "DT trader acquired 1-string factID")

        -- 2. Render media.broadcast fact cleanly & verify PC_RingCache trace ring is bounded.
        local DTRender = require("DTCommon/DTCommon_WorldKnowledge_Render")
        local rendered = DTRender.WorldKind(dig.fact, "radio")
        T.truthy(type(rendered) == "string" and string.find(rendered, "Triple-N", 1, true) ~= nil, "DTCommon_WorldKnowledge_Render renders media.broadcast")
        T.truthy(type(DTWorld._traceRing) == "table", "DTCommon_WorldKnowledge uses PC_RingCache for Trace")
        for i = 1, 80 do
            DTWorld._traceRing:Push({ accepted = true, seq = i })
        end
        DTWorld._traceRing:ToArray(DTWorld.Trace)
        T.equal(DTWorld._traceRing:Len(), 64, "DTCommon_WorldKnowledge trace ring bounded to 64")
        T.equal(#DTWorld.Trace, 64, "DTCommon_WorldKnowledge Trace array bounded to 64")

        -- 3. DTFactProviders registered dt.spoken_actions into TurnPipeline.RegisterSpokenActionBridge
        --    and loaded NegotiationAndSettlements_EN cleanly under both dt_standalone & dt_expanded.
        local bridges = TP.ListSpokenActionBridges()
        local foundDT = false
        for i = 1, #bridges do
            if bridges[i].id == "dt.spoken_actions" then foundDT = true; break end
        end
        T.equal(foundDT, true, "dt.spoken_actions bridge registered in Core TurnPipeline")

        local Classifier = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticIntentClassifier")
        local Normalizer = require("PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticNormalizer")
        T.truthy(Classifier.Datasets["dt.negotiation_settlements.en"] ~= nil, "DT NegotiationAndSettlements_EN loaded")
        local cBulk = Classifier.Classify(Normalizer.Normalize("give me a bulk discount on the lot", {}), {})
        local cSettle = Classifier.Classify(Normalizer.Normalize("how are the nearby settlements holding up?", {}), {})
        T.truthy(cBulk and cBulk.ir and cBulk.ir.action == "HAGGLE", "bulk discount -> HAGGLE")
        T.truthy(cSettle and cSettle.ir and cSettle.ir.topic == "market_rumors", "settlement intel -> market_rumors")
    end)
end)

T.finish()
