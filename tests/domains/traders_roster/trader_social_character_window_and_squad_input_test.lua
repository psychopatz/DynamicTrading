local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function installStandalonePZBoundary()
    PNC = nil -- Strictly verify DT_STANDALONE (PNC == nil)
    isServer = function() return false end
    isClient = function() return false end
    getGameTime = function() return { getWorldAgeHours = function() return 36 end } end
    getTimeInMillis = function() return 10000 end
    getTimestampMs = getTimeInMillis
    local playerObj = {
        getOnlineID = function() return 0 end,
        getUsername = function() return "Pat" end,
        getFullName = function() return "Pat Survivor" end,
        isLocalPlayer = function() return true end,
    }
    getSpecificPlayer = function() return playerObj end
    getPlayer = getSpecificPlayer
    getNumActivePlayers = function() return 1 end
    getOnlinePlayers = function()
        return { size = function() return 1 end, get = function() return playerObj end }
    end

    local serverCmdHandlers = {}
    Events = {
        OnServerCommand = { Add = function(fn) serverCmdHandlers[#serverCmdHandlers + 1] = fn end, Remove = function() end },
        OnClientCommand = { Add = function() end, Remove = function() end },
        OnResetLua = { Add = function() end, Remove = function() end },
    }
    triggerEvent = function(evName, modId, cmd, args)
        if evName == "OnServerCommand" then
            for i = 1, #serverCmdHandlers do
                serverCmdHandlers[i](modId, cmd, args)
            end
        end
    end
    sendServerCommand = function() end
    UIFont = { Small = "Small", Medium = "Medium" }
    return playerObj
end

T.suite("traders_roster.trader_social_character_window_and_squad_input", function()
    T.test("dt_standalone_character_window_hydrates_bonds_memories_and_social_circle", function()
        T.addPackagePaths()
        installStandalonePZBoundary()

        package.loaded["PsychopatzCore/Runtime/PC_RuntimeRole"] = nil
        package.loaded["PsychopatzCore/Runtime/PC_Players"] = nil
        package.loaded["PsychopatzCore/Runtime/PC_Transport"] = nil
        package.loaded["PsychopatzCore/Actors/PsychopatzActorSocialServer"] = nil
        package.loaded["PsychopatzCore/Actors/PsychopatzActorSocialClient"] = nil
        if PsychopatzCore and PsychopatzCore.ActorSocialClient then
            PsychopatzCore.ActorSocialClient._serverHook = nil
            local stMap = PsychopatzCore.ActorSocialClient.State
            if type(stMap) == "table" then for k in pairs(stMap) do stMap[k] = nil end end
            local dMap = PsychopatzCore.ActorSocialClient.Diary
            if type(dMap) == "table" then for k in pairs(dMap) do dMap[k] = nil end end
        end

        local SocialBonds = require "PsychopatzCore/Actors/PsychopatzSocialBonds"
        local SocialServer = require "PsychopatzCore/Actors/PsychopatzActorSocialServer"
        local SocialClient = require "PsychopatzCore/Actors/PsychopatzActorSocialClient"
        local CW = require "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow"

        SocialBonds.RegisterKind("trade_ally", {
            class = "friend",
            badge = "TRADE ALLY",
            reciprocal = "trade_ally",
        })

        SocialServer.FallbackSocial["actor_merchant_1"] = {
            revision = 2,
            relationships = {
                ["player:online_0"] = {
                    approval = 28,
                    respect = 20,
                    familiarity = 40,
                    state = "friend",
                    bond = { class = "friend", kind = "trade_ally", source = "caravan_trade" },
                    memories = {
                        { id = "tm_1", type = "social_gift", approvalEffect = 8, respectEffect = 4, createdAt = 22, sourceMode = "direct" },
                    },
                    revision = 2,
                },
                ["actor:guard_arturo"] = {
                    approval = 40,
                    respect = 35,
                    familiarity = 65,
                    state = "friend",
                    bond = { class = "friend", kind = "trade_ally" },
                    historicalLabel = "Arturo",
                },
            },
        }

        require "DTCommon/00_DTCommon_Init"
        require "DTCommon/DTCommon_TraderSupport"
        require "DTCommon/DTCommon_Storage"
        require "DTCommon/DTCommon_TraderRegistry"
        DTCommon.Storage.GetData().t["trader_1"] = {
            n = "Ora",
            r = "merchant",
            s = "READY",
            ca = { actorID = "actor_merchant_1", provider = "DTAbstract", providerState = "abstract", lifecycleState = "camped" },
        }

        local Bridge = require "DTCommon/DTCommon_CoreActorUIBridge"
        Bridge._installed = false
        Bridge.Install()

        local ctx = CW.BuildContext("actor_merchant_1")
        T.truthy(ctx and ctx.socialState ~= nil, "standalone trader context hydrates socialState via real PC_Transport snapshot")
        T.equal(ctx.socialState.bond and ctx.socialState.bond.kind, "trade_ally", "hydrates established bond")
        T.equal(#(ctx.socialState.memories or {}), 1, "hydrates key memories")
        T.equal(ctx.socialState.memories[1].label, "Exchanged a gift", "humanizes trader memory via Core")
        T.equal(#(ctx.socialState.socialCircle or {}), 1, "hydrates social circle")
        T.equal(ctx.socialState.socialCircle[1].name, "Arturo", "includes caravan social circle member")

        local drawn = {}
        local view = {
            actorID = "actor_merchant_1",
            width = 480,
            height = 420,
            drawRect = function() end,
            drawText = function(_, txt) drawn[#drawn + 1] = tostring(txt) end,
            drawTextRight = function(_, txt) drawn[#drawn + 1] = tostring(txt) end,
        }
        CW.GetTab("Interactions").render(view, ctx, 12)
        local joined = table.concat(drawn, "\n")
        T.truthy(string.find(joined, "ESTABLISHED BOND", 1, true), "standalone trader Interactions renders ESTABLISHED BOND")
        T.truthy(string.find(joined, "KEY MEMORIES", 1, true), "standalone trader Interactions renders KEY MEMORIES")
        T.truthy(string.find(joined, "SOCIAL CIRCLE", 1, true), "standalone trader Interactions renders SOCIAL CIRCLE")
    end)

    T.test("dtabstract_squad_live_retargeting_single_squad_modes_and_mention_fanout", function()
        T.addPackagePaths()
        installStandalonePZBoundary()

        local ProjClient = require "PsychopatzCore/Actors/PsychopatzActorProjectionClient"
        local KnowClient = require "PsychopatzCore/Actors/PsychopatzActorKnowledgeClient"
        require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
        require "DTCommon/00_DTCommon_Init"
        require "DTCommon/DTCommon_TraderSupport"
        require "DTCommon/DTCommon_Storage"
        require "DTCommon/DTCommon_TraderRegistry"
        require "DTCommon/DTCommon_TraderPresentation"

        ProjClient.ApplySnapshot({
            schema = "PsychopatzCore.ActorProjection",
            schemaVersion = 1,
            sourceID = "SurvivorWorld",
            snapshotRevision = 10,
            entries = {
                {
                    actorID = "lead_1",
                    displayName = "Ora",
                    label = "Ora",
                    role = "merchant",
                    provider = "DTAbstract",
                    providerState = "abstract",
                    position = { x = 100, y = 100, z = 0 },
                    portrait = { schemaVersion = 1, actorID = "lead_1", face = { gender = "female" }, policy = {} },
                },
                {
                    actorID = "guard_2",
                    displayName = "Carroll",
                    label = "Carroll",
                    role = "guard",
                    provider = "DTAbstract",
                    providerState = "abstract",
                    position = { x = 101, y = 100, z = 0 },
                    portrait = { schemaVersion = 1, actorID = "guard_2", face = { gender = "male" }, policy = {} },
                },
                {
                    actorID = "guard_3",
                    displayName = "SecretGuard",
                    label = "SecretGuard",
                    role = "guard",
                    provider = "DTAbstract",
                    providerState = "abstract",
                    position = { x = 102, y = 100, z = 0 },
                    portrait = { schemaVersion = 1, actorID = "guard_3", face = { gender = "male" }, policy = {} },
                },
            },
        })

        KnowClient.Store["lead_1"] = {
            actorID = "lead_1", state = "known", nameKnown = true, knownName = "Ora",
            roleKnown = true, knownRoleID = "merchant", knownRoleLabel = "Merchant", revision = 1,
        }
        KnowClient.Store["guard_2"] = {
            actorID = "guard_2", state = "known", nameKnown = true, knownName = "Carroll",
            roleKnown = true, knownRoleID = "guard", knownRoleLabel = "Guard", revision = 1,
        }
        KnowClient.Store["guard_3"] = {
            actorID = "guard_3", state = "unknown", nameKnown = false, roleKnown = false, revision = 1,
        }

        DTCommon.Storage.GetData().t["tr_sq_1"] = {
            n = "Ora",
            r = "merchant",
            s = "READY",
            l = "lead_1",
            m = { "lead_1", "guard_2", "guard_3" },
            ca = { actorID = "lead_1", provider = "DTAbstract", providerState = "abstract" },
        }

        local Convo = require "DTCommon/DTCommon_TraderConversation"
        local spec, err = Convo.BuildSpec("tr_sq_1", "lead_1", {
            mode = "nearby",
            sceneMode = "squad",
            fullView = true,
            provider = "DTAbstract",
            roster = { "lead_1", "guard_2", "guard_3" },
        })
        T.truthy(spec ~= nil, "BuildSpec builds DTAbstract squad spec: " .. tostring(err))
        T.equal(spec.sceneMode, "squad", "activates squad sceneMode")
        T.equal(spec.initialMode, "single", "defaults squad input mode to single")
        T.equal(spec.multiline, true, "enables multiline input")
        T.equal(spec.maxInputLines, 4, "sets bounded maxInputLines")
        T.equal(#(spec.modeButtons or {}), 2, "exposes SINGLE NPC / WHOLE SQUAD modeButtons")

        -- Knowledge-safe groupParticipants omits unrevealed stranger guard_3
        local gp = spec.context.groupParticipants or {}
        T.equal(#gp, 2, "groupParticipants includes only the 2 known members (Ora, Carroll)")
        for i = 1, #gp do
            T.falsy(gp[i].name == "SecretGuard", "never leaks unknown member SecretGuard into @Name autocomplete")
        end

        -- Regression test: clicking Carroll on SquadStage retargets buildContext/createService to guard_2 (not stale lead_1)
        spec.onSelectSquadMember(spec.squadMembers[2])
        local liveCtx = spec.actorConversation.buildContext({ spec = spec })
        T.equal(liveCtx.actorID, "guard_2", "selecting Carroll retargets live buildContext to guard_2")
        T.equal(liveCtx.traderRole, "guard", "selecting Carroll updates traderRole to guard")

        -- Explicit @Ora mention in single mode targets Ora via real Policy.CreateService
        local handledMention, mentionRes = spec.actorConversation.submitMulti({ spec = spec }, "@Ora hello there")
        T.equal(handledMention, true, "@Ora mention triggers submitMulti even in single mode")
        T.equal(#(mentionRes and mentionRes.responses or {}), 1, "only mentioned member answers")
        T.equal(mentionRes.responses[1].speakerID, "lead_1", "reply attributed to Ora")
        T.equal(mentionRes.responses[1].speakerName, "Ora | Merchant", "speakerName resolved cleanly with role label")

        -- Switching to WHOLE SQUAD fans out bounded up to 3 staggered replies with per-member attribution
        spec.onModeChanged(nil, "squad")
        local handledSquad, squadRes = spec.actorConversation.submitMulti({ spec = spec }, "hello everyone")
        T.equal(handledSquad, true, "squad mode broadcasts via submitMulti")
        T.equal(#(squadRes and squadRes.responses or {}), 3, "bounded squad fan-out returns up to 3 staggered member replies")
        T.equal(squadRes.responses[1].speakerID, "guard_2", "active selected member responds first")
        T.equal(squadRes.responses[2].speakerID, "lead_1", "leader chimes in second")
        T.equal(squadRes.responses[3].speakerID, "guard_3", "third squad member chimes in")
        T.falsy(string.find(tostring(squadRes.responses[3].speakerName), "SecretGuard", 1, true), "unknown guard never leaks SecretGuard")
    end)

    T.test("sandbox_translations_contain_no_invalid_java_percent_format_specifiers", function()
        local enPath = T.layerRoot("runtime_shared") .. "Translate/EN/Sandbox.json"
        local tlPath = T.layerRoot("runtime_shared") .. "Translate/TL/Sandbox.json"
        for _, path in ipairs({ enPath, tlPath }) do
            local fh = io.open(path, "r")
            T.truthy(fh ~= nil, "Sandbox.json exists: " .. tostring(path))
            local text = fh:read("*a")
            fh:close()
            T.falsy(string.find(text, "%)", 1, true), "no unescaped %) Java Formatter crash in " .. tostring(path))
        end
    end)
end)

return T.finish("traders_roster.trader_social_character_window_and_squad_input")
