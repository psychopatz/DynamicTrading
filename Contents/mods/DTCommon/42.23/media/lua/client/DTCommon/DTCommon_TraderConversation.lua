-- Thin public facade for Dynamic Trading trader conversations.
-- Composes Core Channel + Landing + Host with cohesive DTCommon/Conversation/*
-- slices. Skips SquadStage completely on radio calls and uses event-driven
-- rebuildOnDirty (zero 500ms polling).

DTCommon = DTCommon or {}
DTCommon.TraderConversation = DTCommon.TraderConversation or {}

local Conversation = DTCommon.TraderConversation
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local Landing = require "PsychopatzCore/Conversation/PsychopatzActorConversationLanding"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
local SemanticPack = require "DTCommon/DTCommon_SemanticPack"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"

local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Topics = require "DTCommon/Conversation/DTCommon_TraderConvoTopics"
local Identity = require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"

if SemanticPack and type(SemanticPack.Init) == "function" then
    SemanticPack.Init()
end

Conversation.EXTERNAL_OPENER_ID = DTCommon.TRADER_NAMESPACE or "DT.trader"
Conversation.ProviderTransports = Conversation.ProviderTransports or {}
Conversation.PendingOpens = Conversation.PendingOpens or {}

local PENDING_OPEN_MAX_ATTEMPTS = 120
local PENDING_OPEN_TICK_HOOK = false
local NON_TRADER_ROLES = {
    colonist = true, companion = true, survivor = true, looter = true,
    bandit = true, raider = true, hostile = true, family = true,
}

local function processPendingOpens()
    for key, pending in pairs(Conversation.PendingOpens) do
        pending.attempts = (tonumber(pending.attempts) or 0) + 1
        if pending.attempts > PENDING_OPEN_MAX_ATTEMPTS then
            Conversation.PendingOpens[key] = nil
        else
            local options = Context.CopyOptions(pending.options)
            options._pendingRetry = true
            -- For radio inline calls, if Core actor projection hasn't arrived
            -- after ~10 ticks (e.g. live caravan not yet synced into CoreClient),
            -- allow record-backed opening so the radio call never silently drops.
            if tostring(options.mode or "") == "radio" and pending.attempts >= 10 then
                options._allowRadioRecordFallback = true
            end
            local opened, reason = Conversation.Open(pending.traderID, pending.actorID, options)
            if opened ~= nil or reason ~= "core_actor_projection_pending" then
                Conversation.PendingOpens[key] = nil
            end
        end
    end
end

local function queuePendingOpen(traderID, actorID, options)
    local key = tostring(traderID) .. "|" .. tostring(actorID)
    Conversation.PendingOpens[key] = {
        traderID = tostring(traderID),
        actorID = tostring(actorID),
        options = Context.CopyOptions(options),
        attempts = 0,
    }
    if not PENDING_OPEN_TICK_HOOK and Events and Events.OnTick and type(Events.OnTick.Add) == "function" then
        Events.OnTick.Add(processPendingOpens)
        PENDING_OPEN_TICK_HOOK = true
    end
end

function Conversation.RegisterProviderTransport(providerID, transport)
    providerID = tostring(providerID or "")
    if providerID == "" or type(transport) ~= "function" then
        return false, "conversation_transport_invalid"
    end
    Conversation.ProviderTransports[providerID] = transport
    return true, providerID
end

function Conversation.OpenForNPC(entry, player)
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = Context.TraderForNPC(npcID)
    if not traderID then return false, "trader_not_found" end
    local ca = record and record.ca or {}
    local transport = Conversation.ProviderTransports[tostring(ca.provider or "")]
    if type(transport) ~= "function" then
        return false, "physical_trader_transport_unavailable"
    end
    return transport(traderID, entry, player, {
        mode = "physical", npcID = npcID, actorID = npcID, displayName = entry and entry.name,
    })
end

local function isNonTraderEntry(entry)
    if type(entry) ~= "table" then return false end
    if entry.isCompanion == true or entry.isPlayerCompanion == true or entry.colonist == true then return true end
    if (entry.ownerKey ~= nil and tostring(entry.ownerKey) ~= "")
        or (entry.playerOwner ~= nil and tostring(entry.playerOwner) ~= "") then return true end
    local snap = type(entry.snapshot) == "table" and entry.snapshot or nil
    if snap and (snap.isCompanion == true or snap.colonist == true or snap.isPlayerCompanion == true) then return true end
    local role = string.lower(tostring(entry.npcType or entry.role or (snap and (snap.npcType or snap.role)) or ""))
    if role ~= "" and NON_TRADER_ROLES[role] == true then return true end
    return entry.isPlayerFaction == true or (snap and snap.isPlayerFaction == true) or false
end

function Conversation.CanOpenNPC(entry)
    if isNonTraderEntry(entry) then return false end
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = Context.TraderForNPC(npcID)
    if not traderID then return false end
    local ca = record and record.ca or {}
    return type(Conversation.ProviderTransports[tostring(ca.provider or "")]) == "function"
end

function Conversation.RegisterExternalOpener(openers)
    if not openers or type(openers.Register) ~= "function" then
        return false, "conversation_opener_registry_unavailable"
    end
    return openers.Register({
        id = Conversation.EXTERNAL_OPENER_ID,
        priority = 100,
        canOpen = Conversation.CanOpenNPC,
        open = function(entry, player) return Conversation.OpenForNPC(entry, player) end,
    })
end

local function presentationModule()
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    if pres then return pres end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_TraderPresentation")
    return (ok and type(loaded) == "table") and loaded or nil
end

function Conversation.BuildSpec(traderID, actorID, options)
    traderID = tostring(traderID or "")
    actorID = tostring(actorID or "")
    options = type(options) == "table" and options or {}
    if traderID == "" then return nil, "trader_required" end
    if actorID == "" then return nil, "core_actor_required" end

    local record = Context.RecordFor(traderID)
    if not record then return nil, "trader_not_found" end
    local ca = record.ca or {}
    local effectiveMode = tostring(options.mode or "radio")
    local sourceActorID = actorID
    local projection, resolution = Context.ResolveActorReference(actorID)
    if not projection then
        if effectiveMode == "radio" and options._allowRadioRecordFallback == true then
            projection = {
                actorID = actorID,
                displayName = options.displayName or record.n or "Trader",
                role = "trader",
                provider = options.provider or ca.provider or "DynamicTrading",
                providerState = options.providerState or ca.providerState or "abstract",
            }
        elseif CoreClient and type(CoreClient.RequestActorsIfDue) == "function" then
            CoreClient.RequestActorsIfDue(1000)
            return nil, "core_actor_projection_pending"
        elseif CoreClient and type(CoreClient.RequestActors) == "function" then
            CoreClient.RequestActors()
            return nil, "core_actor_projection_pending"
        else
            return nil, "actor_identity_unresolved"
        end
    end
    actorID = tostring(resolution and resolution.canonicalActorID or projection.actorID or actorID)
    local portrait = CoreClient and type(CoreClient.GetPortraitSpec) == "function"
        and CoreClient.GetPortraitSpec(projection) or nil
    if not portrait and effectiveMode ~= "radio" then
        return nil, "core_actor_portrait_unavailable"
    end
    local knowledge = Context.ActorKnowledge(actorID, projection, options, record)
    local canonicalName = Context.DisplayName(projection, record, options.displayName)
    local identity = knowledge.identity or (knowledge.nameKnown ~= false and Context.IdentityParts(projection, record, canonicalName) or nil)
    local leaderID = tostring(ca.actorID or record and record.l or "")
    local role = Context.RoleFor(projection, options)
    if leaderID ~= "" and actorID ~= leaderID and (role == "trader" or role == "member" or role == "") then
        role = "guard"
    end
    local name = TraderReferral.FormatPublicLabel(knowledge.knownName or canonicalName, knowledge.nameKnown == true, knowledge, { fallback = "Stranger" })
    local canonicalParts = Context.IdentityParts(projection, record, canonicalName)
    local canonicalFaction = Context.FactionContext(projection, record)
    local faction = Context.VisibleFaction(projection, record, knowledge)
    local roster, rosterIndex = Context.RosterFor(record, actorID, options.roster)

    local activeRadioWin = (PsychopatzCore and PsychopatzCore.RadioOS and type(PsychopatzCore.RadioOS.GetOpenWindow) == "function")
        and PsychopatzCore.RadioOS.GetOpenWindow(0) or nil
    local signalInfo = (effectiveMode == "radio" and DTCommon.RadioOS and type(DTCommon.RadioOS.GetSignalInfo) == "function")
        and DTCommon.RadioOS.GetSignalInfo(activeRadioWin and activeRadioWin.context or nil, traderID) or nil
    local resolvedFreqKhz = tonumber(options.channelFreqKhz) or (signalInfo and signalInfo.freqKhz)
        or (DTCommon.RadioOS and type(DTCommon.RadioOS.GetFrequencyKhz) == "function" and DTCommon.RadioOS.GetFrequencyKhz(traderID)) or nil

    local channel = Context.ResolveChannel(options, signalInfo, resolvedFreqKhz)
    local tradeAvailable = Context.CanTrade(projection, role) and Channel.HasCapability(channel, "physicalTrade")
    local relationship = Context.ResolveRelationshipFrom(projection, record, options)
    local semanticOptions = {
        provider = options.provider or projection.provider or ca.provider or "DynamicTrading",
        providerState = options.providerState or projection.providerState or ca.providerState,
        mode = effectiveMode,
        role = role,
        player = options.player,
        signalInfo = signalInfo,
    }

    local playerObj = options.player or (type(getPlayer) == "function" and getPlayer() or nil)
    local playerSelfLabel = nil
    if playerObj then
        if type(playerObj.getDescriptor) == "function" then
            local okD, desc = pcall(playerObj.getDescriptor, playerObj)
            if okD and desc then
                local fn = type(desc.getForename) == "function" and desc:getForename() or nil
                local ln = type(desc.getSurname) == "function" and desc:getSurname() or nil
                if fn and fn ~= "" then
                    playerSelfLabel = (ln and ln ~= "") and (tostring(fn) .. " " .. tostring(ln)) or tostring(fn)
                end
            end
        end
        if not playerSelfLabel and type(playerObj.getFullName) == "function" then
            local okN, full = pcall(playerObj.getFullName, playerObj)
            if okN and type(full) == "string" and full ~= "" then playerSelfLabel = full end
        end
    end

    local switchToMemberFn = nil
    local conversationContext = {
        actorID = actorID, sourceActorID = sourceActorID, traderID = traderID, npcID = actorID,
        npcName = name, playerSelfLabel = playerSelfLabel, provider = semanticOptions.provider, providerState = semanticOptions.providerState,
        factionID = faction.factionID, factionName = faction.factionName,
        factionArchetypeID = faction.factionArchetypeID, factionPresentation = faction.factionPresentation,
        communityID = faction.communityID, conversationMode = effectiveMode, mode = effectiveMode,
        traderRole = role, role = role, signalInfo = signalInfo,
        capabilities = tradeAvailable and { [DTCommon.TRADE_CAPABILITY or "DT.trade"] = true } or {},
        strictCapabilities = true, relationship = relationship,
        identityState = knowledge.state, identityNameKnown = knowledge.nameKnown == true,
        knownName = knowledge.knownName, identity = identity,
        knownNickname = knowledge.knownNickname, knownSurname = knowledge.knownSurname,
        nicknameKnown = knowledge.nicknameKnown == true, surnameKnown = knowledge.surnameKnown == true,
        factionKnown = knowledge.factionKnown == true, roleKnown = knowledge.roleKnown == true,
        knownRoleID = knowledge.knownRoleID, knownRoleLabel = knowledge.knownRoleLabel,
        knowledgeRevision = knowledge.revision, knowledge = knowledge,
    }
    Channel.ToDSLContext(channel, conversationContext)

    local aboutYouChoices = Choices.BuildAboutYouSubmenu(conversationContext, knowledge, canonicalName, canonicalParts, canonicalFaction, options)
    local choiceParams = {
        traderID = traderID, actorID = actorID, role = role, mode = effectiveMode,
        relationship = relationship, provider = semanticOptions.provider, record = record,
        leaderID = leaderID, roster = roster, context = conversationContext, knowledge = knowledge,
        canonicalName = canonicalName, canonicalParts = canonicalParts, canonicalFaction = canonicalFaction,
        hasAboutYouFacets = #aboutYouChoices > 1,
        getSwitchMemberFn = function() return switchToMemberFn end,
    }

    local actorTraits = (projection and projection.traits)
        or (record and (record.traits or (ca and ca.traits))) or nil
    local landing = Landing.Build({
        context = conversationContext,
        channel = channel,
        mode = effectiveMode,
        landingID = "landing",
        greetingCategory = "greeting",
        useSemanticGreetingBlock = false,
        greetingFallback = DialogueLines.OpeningReply(role, effectiveMode, relationship, actorID, signalInfo, actorTraits, {
            bond = relationship and relationship.bond,
            factionName = faction and faction.factionName,
            listener = { name = playerSelfLabel },
        }),
        seed = actorID,
        actionFilter = function(action)
            return action.sourceKind == "dynamic_trading" or string.find(tostring(action.id or ""), "^DT%.") ~= nil
        end,
        actionChoice = function(action)
            return Choices.BuildActionChoice(action, choiceParams)
        end,
        choices = function(liveCtx)
            return Choices.BuildLandingChoices(liveCtx, choiceParams)
        end,
    })

    landing.nodes.about_you = { npc = Choices.AboutYouPrompt(conversationContext), choices = aboutYouChoices }
    landing.nodes.identity_exchange = {
        npc = Choices.IdentityExchangePrompt(conversationContext),
        choices = Choices.BuildIdentityExchange(conversationContext, knowledge, canonicalName, canonicalParts, options),
    }

    if channel.isRemote and channel.nearbyLive == true then
        landing.nodes.landing.npc = "I can literally see you holding that radio right over there. Walk over if you want to talk business."
        local prevChoices = landing.nodes.landing.choices
        landing.nodes.landing.choices = function(liveCtx, session)
            local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
            local out = {
                {
                    id = "dt.radio.nearby_testing",
                    text = "Just testing the radio.",
                    utterance = "Relax, just checking the frequency.",
                    order = 2,
                    response = "Well it works. Come talk to me in person if you're actually buying.",
                },
                {
                    id = "dt.radio.nearby_trade_handoff",
                    text = "Fair point - let's trade.",
                    utterance = "Fair point - let's do business face-to-face.",
                    log = false,
                    suppressNextPrompt = true,
                    order = 3,
                    action = function()
                        local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                        if core and type(core.CloseInline) == "function" then
                            core.CloseInline("handoff_trade")
                        end
                        local client = DTCommon and DTCommon.Client or nil
                        if client and type(client.OpenTrader) == "function" then
                            return client.OpenTrader(traderID, {
                                mode = "trade",
                                accessMode = "physical",
                                actorID = actorID,
                                npcID = actorID,
                                provider = semanticOptions.provider,
                            })
                        end
                        return false
                    end,
                },
            }
            for i = 1, #list do out[#out + 1] = list[i] end
            return out
        end
    elseif channel.isRemote and options.radioGuardPickup == true and leaderID ~= "" and leaderID ~= actorID then
        local pickup = TraderReferral.PerformRadioGuardPickup(conversationContext, record, actorID, leaderID, {
            provider = semanticOptions.provider, relationship = relationship, resolveActor = Context.ResolveActorReference,
        })
        landing.nodes.landing.npc = DialogueLines.ApplySignalFlavor(pickup.text, signalInfo, actorID)
        local prevChoices = landing.nodes.landing.choices
        landing.nodes.landing.choices = function(liveCtx, session)
            local list = type(prevChoices) == "function" and prevChoices(liveCtx, session) or (prevChoices or {})
            local out = {
                {
                    id = "radio_guard_handoff",
                    text = DialogueLines.HandoffChoiceLabel(pickup.referredName, pickup.referredNameKnown == true, true, "merchant"),
                    log = false, suppressNextPrompt = true, order = 5,
                    action = function()
                        local handoffOpts = Context.CopyOptions(options)
                        handoffOpts.radioGuardPickup = false
                        handoffOpts.allowRadioPickup = false
                        handoffOpts.role = "merchant"
                        return Conversation.Open(traderID, leaderID, handoffOpts)
                    end,
                },
            }
            for i = 1, #list do out[#out + 1] = list[i] end
            return out
        end
    elseif channel.isRemote and signalInfo and type(landing.nodes.landing.npc) == "string" then
        landing.nodes.landing.npc = DialogueLines.ApplySignalFlavor(landing.nodes.landing.npc, signalInfo, actorID)
    end

    local presMod = presentationModule()
    local publicLabel = (presMod and type(presMod.ResolvePublicName) == "function")
        and presMod.ResolvePublicName(traderID, actorID, record, {
            fallback = "Stranger", includeRole = true, provider = semanticOptions.provider,
        }) or nil

    local spec
    local function resolveLiveMemberInputs(targetActorID)
        local liveID = tostring(targetActorID or (spec and spec.npcID) or actorID)
        local liveRecord = Context.RecordFor(traderID) or record
        local liveProj = Context.ResolveActorReference(liveID) or projection
        local liveKnow = Context.ActorKnowledge(liveID, liveProj, options, liveRecord) or knowledge
        local liveCanonical = Context.DisplayName(liveProj, liveRecord, options.displayName)
        local liveName = TraderReferral.FormatPublicLabel(
            liveKnow and liveKnow.knownName or liveCanonical,
            liveKnow and liveKnow.nameKnown == true,
            liveKnow,
            { fallback = "Stranger" }
        )
        local liveRole = Context.RoleFor(liveProj, options)
        if leaderID ~= "" and liveID ~= leaderID and (liveRole == "trader" or liveRole == "member" or liveRole == "") then
            liveRole = "guard"
        end
        local liveSemOpts = {}
        for k, v in pairs(semanticOptions) do liveSemOpts[k] = v end
        liveSemOpts.role = liveRole
        return liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow
    end

    spec = {
        namespace = DTCommon.TRADER_NAMESPACE or "DT.trader",
        npcID = actorID, sourceActorID = sourceActorID, npcName = name, publicName = publicLabel,
        choicePartVisible = (options.sceneMode ~= "squad"),
        suppressStartPrompt = options.returningFromMember == true,
        suppressFarewellOnClose = type(options.returnToSquad) == "table",
        onClosed = type(options.returnToSquad) == "table" and function()
            local back = options.returnToSquad
            local backOpts = Context.CopyOptions(back.options)
            backOpts.sceneMode = "squad"
            backOpts.fullView = true
            backOpts.returnToSquad = nil
            backOpts.returningFromMember = true
            return Conversation.Open(back.traderID, back.actorID, backOpts)
        end or (type(options.onClosed) == "function" and options.onClosed or nil),
        mode = effectiveMode, channel = channel, surfaceProfile = channel.isRemote and "radio" or "world",
        channelFreqKhz = resolvedFreqKhz, radioCallsign = DialogueLines.FormatRadioCallsign(resolvedFreqKhz),
        signalInfo = signalInfo, formatSpeakerLabel = Context.FormatSpeakerLabel,
        onExpandFullView = (not channel.isRemote) and function()
            local expandOpts = Context.CopyOptions(options)
            expandOpts.fullView = true
            return Conversation.Open(traderID, actorID, expandOpts)
        end or nil,
        persistHistory = true, animateOpening = true, portrait = portrait,
        context = conversationContext, roster = roster, rosterIndex = rosterIndex,
        role = role, knowledge = knowledge, knowledgeKey = Context.KnowledgeKey(knowledge),
        actorConversation = {
            id = DTCommon.TRADER_NAMESPACE or "DT.trader",
            createService = function(view)
                local liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow = resolveLiveMemberInputs()
                return Policy.CreateService(view, traderID, liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow)
            end,
            buildContext = function()
                local liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow = resolveLiveMemberInputs()
                return Policy.ContextFor(traderID, liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow)
            end,
            onResult = function(_, _, result)
                local liveID, _, liveProj, liveRecord = resolveLiveMemberInputs()
                return Policy.HandleSemanticResult(traderID, liveID, liveProj, liveRecord, result)
            end,
        },
        extensionParts = {
            {
                partID = "msgInput",
                title = { key = "UI_PsychopatzConversation_Panel_MsgInput", fallback = "TYPE TO TALK" },
                factory = Policy.SemanticInputFactory,
            },
        },
        start = landing.start, nodes = landing.nodes,
        semanticActions = landing.actions, greetingBlock = landing.greetingBlock,
    }

    -- Forward known faction presentation & banner uniformly to ALL conversation
    -- surfaces (SquadStage, live single-NPC Portrait, and radio calls).
    spec.factionKnown = (knowledge and knowledge.factionKnown == true) or false
    if spec.factionKnown then
        spec.factionName = (faction and faction.factionName) or (knowledge and knowledge.factionName) or nil
        spec.factionPresentation = (knowledge and knowledge.factionPresentation)
            or (faction and (faction.presentation or faction.banner)) or nil
        spec.factionBanner = (faction and faction.banner) or nil
        spec.factionColor = (faction and faction.color) or nil
    end

    -- SquadStage is strictly a bodyless standalone fill-in surface; physical
    -- providers always converse via live world bodies. Driven from the shared
    -- TraderProviders registry kind (never hardcoded physical provider names).
    local prov = tostring(semanticOptions.provider or ca.provider or "")
    local provReg = DTCommon and DTCommon.TraderProviders or nil
    local provDef = prov ~= "" and provReg and type(provReg.Get) == "function"
        and provReg.Get(prov) or nil
    local isBodylessRepresentation = (provDef and provDef.kind == "abstract")
        or (not provDef and prov == "DTAbstract")
    local wantsSquad = isBodylessRepresentation and (not channel.isRemote) and (options.sceneMode == "squad"
        or (effectiveMode == "nearby" and options.fullView == true))
    if wantsSquad then
        local Squad = require "DTCommon/Conversation/DTCommon_TraderConvoSquad"
        conversationContext.resolveSpeakerName = function(speakerID)
            local key = tostring(speakerID or "")
            return Squad.ResolveMemberName(traderID, key, record, (leaderID ~= "" and key == leaderID), semanticOptions.provider)
        end
        local squadMembers = Squad.BuildMembers(traderID, record, roster, actorID, semanticOptions)
        if #squadMembers > 0 then
            spec.sceneMode = "squad"
            spec.squadMembers = squadMembers
            spec.backgroundID = options.backgroundID or "auto"
            spec.sceneTitle = Squad.BuildSceneTitle(traderID, record, ca, knowledge, faction, semanticOptions.provider)
            -- Lightweight retargeting: selecting a survivor spotlights them and
            -- retargets TYPE TO TALK without tearing down or re-greeting the session.
            spec.onSelectSquadMember = function(member)
                local targetID = type(member) == "table" and tostring(member.actorID or "") or ""
                if targetID == "" then return false end
                local prevID = spec.npcID
                spec.npcID = targetID
                conversationContext.actorID = targetID
                conversationContext.npcID = targetID
                conversationContext.role = (leaderID ~= "" and targetID == leaderID) and "merchant" or "guard"
                conversationContext.traderRole = conversationContext.role
                if type(member.displayName) == "string" and member.displayName ~= "" then
                    spec.npcName = member.displayName
                    conversationContext.npcName = member.displayName
                end
                if type(member.relationship) == "table" then
                    conversationContext.relationship = member.relationship
                end
                if TraderReferral and type(TraderReferral.GetKnowledge) == "function" then
                    local okKnow, nextKnowledge = pcall(TraderReferral.GetKnowledge, targetID)
                    if okKnow and type(nextKnowledge) == "table" then
                        conversationContext.knowledge = nextKnowledge
                        conversationContext.identityState = nextKnowledge.state
                        conversationContext.identityNameKnown = nextKnowledge.nameKnown == true
                        conversationContext.knownName = nextKnowledge.knownName
                        conversationContext.knownNickname = nextKnowledge.knownNickname
                        conversationContext.knownSurname = nextKnowledge.knownSurname
                        conversationContext.nicknameKnown = nextKnowledge.nicknameKnown == true
                        conversationContext.surnameKnown = nextKnowledge.surnameKnown == true
                        conversationContext.factionKnown = nextKnowledge.factionKnown == true
                        conversationContext.roleKnown = nextKnowledge.roleKnown == true
                        conversationContext.knownRoleID = nextKnowledge.knownRoleID
                        conversationContext.knownRoleLabel = nextKnowledge.knownRoleLabel
                        conversationContext.knowledgeRevision = nextKnowledge.revision
                    end
                end
                local core = PsychopatzCore and PsychopatzCore.Conversation or nil
                local activeHost = core and type(core.GetActiveHost) == "function"
                    and (core.GetActiveHost(prevID) or core.GetActiveHost(actorID))
                    or (core and core.instance or nil)
                if activeHost and activeHost.session then
                    activeHost.session.npcID = targetID
                    activeHost.session.actorConversationService = nil
                end
                return true
            end
            if #squadMembers >= 2 then
                local function buildKnownSquadParticipants()
                    local out = {}
                    for i = 1, #squadMembers do
                        local m = squadMembers[i]
                        local mid = m and tostring(m.actorID or "") or ""
                        if mid ~= "" then
                            local mk = TraderReferral and type(TraderReferral.GetKnowledge) == "function"
                                and TraderReferral.GetKnowledge(mid) or nil
                            local knownName = (mk and mk.nameKnown == true and mk.knownName)
                                or (mk and mk.nicknameKnown == true and mk.knownNickname)
                                or nil
                            if type(knownName) == "string" and knownName ~= "" then
                                local first = string.match(knownName, "^(%S+)") or knownName
                                out[#out + 1] = {
                                    id = mid,
                                    name = knownName,
                                    fullName = knownName,
                                    firstName = first,
                                }
                            end
                        end
                    end
                    return out
                end
                conversationContext.groupParticipants = buildKnownSquadParticipants()
                conversationContext.squadInputMode = "single"
                spec.multiline = true
                spec.maxInputLines = 4
                spec.maxInputHeight = 96
                spec.initialMode = "single"
                spec.modeButtons = {
                    {
                        id = "single",
                        mode = "single",
                        title = { key = "UI_PsychopatzConversation_LLM_ModeNearest", fallback = "SINGLE NPC" },
                        image = "media/ui/MP/mp_ui_emptyServer.png",
                    },
                    {
                        id = "squad",
                        mode = "squad",
                        title = { key = "UI_PsychopatzConversation_LLM_ModeSquad", fallback = "WHOLE SQUAD" },
                        image = "media/ui/MP/mp_ui_playerCount.png",
                    },
                }
                spec.onModeChanged = function(_, nextMode)
                    conversationContext.squadInputMode = (nextMode == "squad") and "squad" or "single"
                    conversationContext.groupParticipants = buildKnownSquadParticipants()
                    return true
                end
                local function resolveMentionedSquadMembers(rawText)
                    local lower = " " .. string.lower(tostring(rawText or "")) .. " "
                    local mentioned = {}
                    local seenMention = {}
                    local knownList = buildKnownSquadParticipants()
                    conversationContext.groupParticipants = knownList
                    for i = 1, #knownList do
                        local p = knownList[i]
                        local aliases = { p.firstName, p.name }
                        for a = 1, #aliases do
                            local al = string.lower(tostring(aliases[a] or ""))
                            if al ~= "" and (string.find(lower, "@" .. al, 1, true)
                                or string.find(lower, " " .. al .. " ", 1, true)
                                or string.find(lower, " " .. al .. ",", 1, true)
                                or string.find(lower, " " .. al .. "?", 1, true)
                                or string.find(lower, " " .. al .. "!", 1, true))
                            then
                                if not seenMention[p.id] then
                                    seenMention[p.id] = true
                                    mentioned[#mentioned + 1] = p.id
                                end
                                break
                            end
                        end
                    end
                    return mentioned
                end
                spec.actorConversation.submitMulti = function(view, value)
                    local mentioned = resolveMentionedSquadMembers(value)
                    local modeNow = tostring(conversationContext.squadInputMode or "single")
                    if modeNow ~= "squad" and #mentioned == 0 then
                        return false
                    end
                    local targetIDs = {}
                    if #mentioned > 0 then
                        for i = 1, math.min(3, #mentioned) do
                            targetIDs[#targetIDs + 1] = mentioned[i]
                        end
                    else
                        local activeID = tostring(
                            (view and view.squadStage and view.squadStage.activeActorID)
                            or spec.npcID
                            or actorID
                        )
                        if activeID ~= "" then targetIDs[#targetIDs + 1] = activeID end
                        for i = 1, #squadMembers do
                            local mid = tostring(squadMembers[i] and squadMembers[i].actorID or "")
                            if mid ~= "" and mid ~= activeID then
                                targetIDs[#targetIDs + 1] = mid
                                if #targetIDs >= 3 then break end
                            end
                        end
                    end
                    if #targetIDs == 0 then return false end
                    local responses = {}
                    for i = 1, #targetIDs do
                        local mid = targetIDs[i]
                        local liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow = resolveLiveMemberInputs(mid)
                        local svc = Policy.CreateService(view, traderID, liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow)
                        local mCtx = Policy.ContextFor(traderID, liveID, liveName, liveProj, liveRecord, liveSemOpts, liveKnow)
                        if svc and type(svc.Submit) == "function" then
                            local res = svc:Submit(value, mCtx, {})
                            if type(res) == "table" and res.accepted == true then
                                Policy.HandleSemanticResult(traderID, liveID, liveProj, liveRecord, res)
                                local memberLabel = Squad.ResolveMemberName(
                                    traderID, liveID, liveRecord,
                                    (leaderID ~= "" and liveID == leaderID),
                                    semanticOptions.provider
                                ) or liveName
                                for r = 1, #(res.responses or {}) do
                                    local respItem = res.responses[r]
                                    local rText = type(respItem) == "table" and (respItem.text or respItem.fallback) or tostring(respItem or "")
                                    if type(rText) == "string" and rText ~= "" then
                                        responses[#responses + 1] = {
                                            text = rText,
                                            fallback = rText,
                                            speakerID = liveID,
                                            speakerName = memberLabel,
                                        }
                                    end
                                end
                            end
                        end
                    end
                    return true, { actorID = targetIDs[1], responses = responses }
                end
                local function cycleSquadStage(view, delta)
                    local currentID = tostring(
                        (view and view.squadStage and view.squadStage.activeActorID)
                        or (view and view.session and view.session.npcID)
                        or spec.npcID
                        or actorID
                    )
                    local currentIdx = 1
                    for i = 1, #squadMembers do
                        local mid = tostring(squadMembers[i] and squadMembers[i].actorID or "")
                        if mid ~= "" and Context.SameActorReference(mid, currentID, mid) then
                            currentIdx = i
                            break
                        end
                    end
                    local step = (tonumber(delta) or 1) < 0 and -1 or 1
                    local nextIdx = currentIdx + step
                    if nextIdx < 1 then nextIdx = #squadMembers
                    elseif nextIdx > #squadMembers then nextIdx = 1 end
                    if view and view.squadStage and type(view.squadStage.selectMemberIndex) == "function" then
                        return view.squadStage:selectMemberIndex(nextIdx) == true
                    end
                    local nextMember = squadMembers[nextIdx]
                    return nextMember and spec.onSelectSquadMember(nextMember) == true or false
                end
                spec.onPrevTarget = function(view) return cycleSquadStage(view, -1) end
                spec.onNextTarget = function(view) return cycleSquadStage(view, 1) end
            end
            -- Clicking "Talk" beneath a selected survivor enters the EXACT same
            -- focused Talk pipeline as right-clicking a live NPC in the world.
            spec.onTalkSquadMember = function(member)
                local targetID = type(member) == "table" and tostring(member.actorID or "") or actorID
                if targetID == "" then return false end
                local talkHandler = Conversation._externalTalkMemberHandler
                if type(talkHandler) == "function" then
                    local ok, handled = pcall(talkHandler, targetID, member, {
                        traderID = traderID,
                        record = record,
                        roster = roster,
                        options = options,
                    })
                    if ok and handled == true then return true end
                end
                local talkOpts = Context.CopyOptions(options)
                talkOpts.sceneMode = "single"
                talkOpts.fullView = false
                talkOpts.inline = false
                talkOpts.mode = "in_person"
                talkOpts.allowRadioPickup = false
                talkOpts.radioGuardPickup = false
                talkOpts.animateOpening = true
                talkOpts.roster = roster
                talkOpts.returnToSquad = {
                    traderID = traderID,
                    actorID = actorID,
                    options = Context.CopyOptions(options),
                }
                talkOpts.role = (leaderID ~= "" and targetID == leaderID) and "merchant" or "guard"
                return Conversation.Open(traderID, targetID, talkOpts)
            end
            -- Clicking "View Character" beneath a selected survivor opens the
            -- unified Core CharacterWindow (with PH disclaimer tabs in standalone).
            spec.onViewSquadCharacter = function(member)
                local targetID = type(member) == "table" and tostring(member.actorID or "") or actorID
                if targetID == "" then return false end
                local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
                if not cw then
                    local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
                    if ok then cw = loaded end
                end
                if cw and type(cw.Open) == "function" then
                    cw.Open(targetID, "Info", {
                        displayName = member and member.displayName or nil,
                        role = member and member.role or nil,
                        provider = semanticOptions.provider,
                        portraitSpec = member and member.portraitSpec or portrait,
                        character = member and member.character or nil,
                    })
                    return true
                end
                return false
            end
            switchToMemberFn = spec.onTalkSquadMember
        end
    end

    -- Input-box speaker switching (< / >) parity with ProjectHoomans:
    -- works across abstract/squad rosters without requiring live world bodies.
    if (not channel.isRemote) and spec.sceneMode ~= "squad"
        and type(roster) == "table" and #roster >= 2
    then
        local function switchRosterTarget(view, delta)
            local currentID = tostring(
                (view and view.session and view.session.npcID)
                or (view and view.spec and view.spec.npcID)
                or actorID
            )
            local currentIdx = tonumber(rosterIndex) or 1
            for i = 1, #roster do
                local rid = tostring(roster[i] or "")
                if rid ~= "" and Context.SameActorReference(rid, currentID, rid) then
                    currentIdx = i
                    break
                end
            end
            local step = (tonumber(delta) or 1) < 0 and -1 or 1
            local nextIdx = currentIdx + step
            if nextIdx < 1 then nextIdx = #roster
            elseif nextIdx > #roster then nextIdx = 1 end
            local nextID = tostring(roster[nextIdx] or "")
            if nextID == "" or nextID == currentID then return false end
            local nextOpts = Context.CopyOptions(options)
            nextOpts.sceneMode = options.sceneMode or "single"
            nextOpts.fullView = options.fullView == true
            nextOpts.inline = options.inline == true
            nextOpts.mode = effectiveMode
            nextOpts.allowRadioPickup = false
            nextOpts.radioGuardPickup = false
            nextOpts.animateOpening = true
            nextOpts.roster = roster
            nextOpts.rosterIndex = nextIdx
            nextOpts.returnToSquad = options.returnToSquad
            nextOpts.role = (leaderID ~= "" and nextID == leaderID) and "merchant" or "guard"
            local nextSpec, reason = Conversation.BuildSpec(traderID, nextID, nextOpts)
            if not nextSpec then
                return false, reason
            end
            if view and type(view.refreshConversationSpec) == "function" then
                return view:refreshConversationSpec(nextSpec) == true
            end
            if view and view.host and type(view.host.refreshSpec) == "function" then
                return view.host:refreshSpec(nextSpec) == true
            end
            return false, "conversation_refresh_unavailable"
        end
        spec.onPrevTarget = function(view) return switchRosterTarget(view, -1) end
        spec.onNextTarget = function(view) return switchRosterTarget(view, 1) end
    end

    -- Event-driven dirty refresh invoked by PsychopatzConversationHost only
    -- when ActorKnowledgeClient publishes a change for the active actor.
    spec.rebuildOnDirty = function(target)
        if target and target.suspended == true then return nil end
        local currentID = (target and target.session and tostring(target.session.npcID or "")) or actorID
        if currentID == "" then currentID = actorID end
        local refreshOpts = Context.CopyOptions(options)
        refreshOpts.roster = roster
        refreshOpts.rosterIndex = rosterIndex
        refreshOpts.skipKnowledgeRequest = true
        refreshOpts.radioGuardPickup = false
        refreshOpts.allowRadioPickup = false
        refreshOpts.role = (leaderID ~= "" and currentID == leaderID) and "merchant" or "guard"
        return Conversation.BuildSpec(traderID, currentID, refreshOpts)
    end

    return spec
end

function Conversation.SetExternalTalkMemberHandler(fn)
    Conversation._externalTalkMemberHandler = type(fn) == "function" and fn or nil
    return true
end

function Conversation.Open(traderID, actorID, options)
    options = type(options) == "table" and options or {}
    if tostring(options.mode or "") == "radio" and options.allowRadioPickup ~= false and options.radioGuardPickup ~= true then
        local rec = Context.RecordFor(traderID)
        local ca = rec and rec.ca or nil
        local leaderID = tostring((ca and ca.actorID) or (rec and rec.l) or "")
        local rosterList = type(options.roster) == "table" and options.roster or (rec and rec.m) or {}
        if leaderID ~= "" and tostring(actorID or "") == leaderID and #rosterList > 1 then
            local guardID = TraderReferral.PickRadioGuardPickup(traderID, leaderID, rosterList, options)
            if guardID and guardID ~= "" then
                local pickupOpts = Context.CopyOptions(options)
                pickupOpts.radioGuardPickup = true
                pickupOpts.allowRadioPickup = false
                pickupOpts.role = "guard"
                pickupOpts.roster = rosterList
                actorID = guardID
                options = pickupOpts
            end
        end
    end
    local spec, reason = Conversation.BuildSpec(traderID, actorID, options)
    if not spec then
        if reason == "core_actor_projection_pending" and options._pendingRetry ~= true then
            queuePendingOpen(traderID, actorID, options)
        end
        return nil, reason
    end
    local core = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not core or type(core.Open) ~= "function" then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/Conversation/PsychopatzConversation")
        core = ok and loaded or (PsychopatzCore and PsychopatzCore.Conversation or nil)
    end
    if not core or (type(core.Open) ~= "function" and type(core.OpenInline) ~= "function") then
        return nil, "core_conversation_unavailable"
    end
    local useInline = (tostring(options.mode or "") == "radio" or options.inline == true)
        and options.fullView ~= true and type(core.OpenInline) == "function"
    if useInline then
        return core.OpenInline(spec)
    end
    if type(core.Open) ~= "function" then
        return nil, "core_conversation_unavailable"
    end
    return core.Open(spec)
end

return Conversation
