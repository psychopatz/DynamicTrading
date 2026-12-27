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
require "DTCommon/Conversation/DTCommon_TraderConvoIdentity"
local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
local SquadWire = require "DTCommon/DTCommon_TraderConversation_Squad"
require "DTCommon/DTCommon_TraderConversation_Open"

if SemanticPack and type(SemanticPack.Init) == "function" then
    SemanticPack.Init()
end

local function presentationModule()
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    if pres then return pres end
    local ok, loaded = pcall(require, "DTCommon/DTCommon_TraderPresentation")
    return (ok and type(loaded) == "table") and loaded or nil
end

local function resolvePlayerSelfLabel(playerObj)
    if not playerObj then return nil end
    if type(playerObj.getDescriptor) == "function" then
        local okD, desc = pcall(playerObj.getDescriptor, playerObj)
        if okD and desc then
            local fn = type(desc.getForename) == "function" and desc:getForename() or nil
            local ln = type(desc.getSurname) == "function" and desc:getSurname() or nil
            if fn and fn ~= "" then
                return (ln and ln ~= "") and (tostring(fn) .. " " .. tostring(ln)) or tostring(fn)
            end
        end
    end
    if type(playerObj.getFullName) == "function" then
        local okN, full = pcall(playerObj.getFullName, playerObj)
        if okN and type(full) == "string" and full ~= "" then return full end
    end
    return nil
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

    local playerSelfLabel = resolvePlayerSelfLabel(options.player or (type(getPlayer) == "function" and getPlayer() or nil))
    local switchToMemberFn = nil
    local function handoffToLeader(targetHost)
        if leaderID == "" or leaderID == actorID then return false end
        local handoffOpts = Context.CopyOptions(options)
        handoffOpts.radioGuardPickup = false
        handoffOpts.allowRadioPickup = false
        handoffOpts.role = "merchant"
        handoffOpts.suppressPauseSwitch = true
        handoffOpts.forcePickupGreeting = true
        handoffOpts.roster = roster
        local nextSpec = Conversation.BuildSpec(traderID, leaderID, handoffOpts)
        local host = targetHost
        if not host then
            local core = PsychopatzCore and PsychopatzCore.Conversation or nil
            host = core and type(core.GetActiveHost) == "function"
                and (core.GetActiveHost(actorID) or core.GetActiveHost()) or nil
            if not host and core and core.Inline and core.Inline.active then
                host = core.Inline.active.host
            end
        end
        if nextSpec and host and type(host.refreshSpec) == "function" then
            return host:refreshSpec(nextSpec) == true
        end
        if nextSpec and host and host.host and type(host.host.refreshSpec) == "function" then
            return host.host:refreshSpec(nextSpec) == true
        end
        return Conversation.Open(traderID, leaderID, handoffOpts) ~= nil
    end
    if channel.isRemote and leaderID ~= "" and leaderID ~= actorID then
        switchToMemberFn = function(memberOrHost)
            local host = (type(memberOrHost) == "table" and (type(memberOrHost.refreshSpec) == "function" or memberOrHost.host))
                and memberOrHost or nil
            return handoffToLeader(host)
        end
    end
    local actorIsFemale = (portrait and portrait.isFemale ~= nil) and (portrait.isFemale == true)
        or (projection and projection.isFemale ~= nil and projection.isFemale == true)
        or (projection and type(projection.appearance) == "table" and projection.appearance.isFemale == true)
        or false
    local actorIdentitySeed = (projection and (projection.identitySeed or (type(projection.identity) == "table" and projection.identity.seed)))
        or (portrait and portrait.identitySeed)
        or nil
    local actorVoiceProfile = (projection and projection.voiceProfile)
        or (portrait and portrait.voiceProfile)
        or nil
    local conversationContext = {
        actorID = actorID, sourceActorID = sourceActorID, traderID = traderID, npcID = actorID,
        npcName = name, playerSelfLabel = playerSelfLabel, provider = semanticOptions.provider, providerState = semanticOptions.providerState,
        isFemale = actorIsFemale, identitySeed = actorIdentitySeed, voiceProfile = actorVoiceProfile,
        voiceRegister = (role == "guard" or role == "caravan_guard") and "tactical" or "mercantile",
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
        pendingRendezvousQuote = options._pendingRendezvousQuote,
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
    local isWaitingRendezvous = (not channel.isRemote)
        and role ~= "guard" and role ~= "caravan_guard"
        and type(ca.route) == "table"
        and (ca.route.waiting == true
            or (tostring(ca.route.kind or ca.journeyKind or "") == "rendezvous"
                and ca.route.active == true))
    local defaultGreeting = isWaitingRendezvous
        and type(DialogueLines.RendezvousArrival) == "function"
        and DialogueLines.RendezvousArrival(ca.route.minQuota, relationship, actorID)
        or DialogueLines.OpeningReply(role, effectiveMode, relationship, actorID, signalInfo, actorTraits, {
            bond = relationship and relationship.bond,
            factionName = faction and faction.factionName,
            listener = { name = playerSelfLabel },
            isFirstMeet = knowledge and knowledge.nameKnown ~= true,
        })
    local landing = Landing.Build({
        context = conversationContext,
        channel = channel,
        mode = effectiveMode,
        landingID = "landing",
        greetingCategory = "greeting",
        useSemanticGreetingBlock = false,
        greetingFallback = defaultGreeting,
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
    landing.nodes.rendezvous_confirm = {
        npc = nil,
        choices = function(liveCtx)
            local q = type(liveCtx) == "table" and liveCtx.pendingRendezvousQuote or conversationContext.pendingRendezvousQuote
            local quota = type(q) == "table" and math.max(0, math.floor(tonumber(q.minQuota) or 0)) or 0
            local acceptLabel = quota > 0
                and ("Deal - head my way ($" .. tostring(quota) .. " min trade).")
                or "Sounds good - head my way."
            local declineLabel = quota > 0
                and "Too steep - never mind."
                or "Never mind, stay on your route."
            return {
                {
                    id = "rendezvous_accept",
                    text = acceptLabel,
                    utterance = "Deal - go ahead and head my way.",
                    variant = "warning",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 10,
                    afterResponse = function()
                        return Topics.DispatchRouteToPlayer(traderID) == true
                    end,
                },
                {
                    id = "rendezvous_decline",
                    text = declineLabel,
                    utterance = "Never mind - stay on your route.",
                    next = "landing",
                    suppressNextPrompt = true,
                    order = 20,
                    response = function(ctxNow)
                        if type(ctxNow) == "table" then ctxNow.pendingRendezvousQuote = nil end
                        conversationContext.pendingRendezvousQuote = nil
                        return DialogueLines.RendezvousDecline(relationship, actorID)
                    end,
                },
            }
        end,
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
        suppressStartPrompt = (options.returningFromMember == true or options.suppressStartPrompt == true),
        suppressPauseSwitch = options.suppressPauseSwitch == true,
        forcePickupGreeting = options.forcePickupGreeting == true,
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
            onPresented = function(view, _, result)
                local wantsHandoff = false
                local wantsQuote = false
                for _, part in ipairs(type(result) == "table" and result.parts or {}) do
                    local dec = part and part.decision or nil
                    if dec and dec.action == "DT.radio_handoff_merchant" then
                        wantsHandoff = true
                    elseif dec and dec.action == "DT.rendezvous_quote" then
                        wantsQuote = true
                    end
                end
                local session = view and view.session or nil
                local targetHost = (view and view.host) or view
                if wantsHandoff and channel.isRemote and leaderID ~= "" and leaderID ~= actorID then
                    if session and type(session.queueAfterResponse) == "function" then
                        session:queueAfterResponse(function()
                            return handoffToLeader(targetHost)
                        end)
                    else
                        handoffToLeader(targetHost)
                    end
                elseif wantsQuote and channel.isRemote then
                    if session and type(session.queueAfterResponse) == "function" then
                        session:queueAfterResponse(function()
                            return Topics.DispatchRendezvousQuote(traderID) == true
                        end)
                    else
                        Topics.DispatchRendezvousQuote(traderID)
                    end
                end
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

    spec.factionKnown = (knowledge and knowledge.factionKnown == true) or false
    if spec.factionKnown then
        spec.factionName = (faction and faction.factionName) or (knowledge and knowledge.factionName) or nil
        spec.factionPresentation = (knowledge and knowledge.factionPresentation)
            or (faction and (faction.presentation or faction.banner)) or nil
        spec.factionBanner = (faction and faction.banner) or nil
        spec.factionColor = (faction and faction.color) or nil
    end

    local prov = tostring(semanticOptions.provider or ca.provider or "")
    local provReg = DTCommon and DTCommon.TraderProviders or nil
    local provDef = prov ~= "" and provReg and type(provReg.Get) == "function"
        and provReg.Get(prov) or nil
    local isBodylessRepresentation = (provDef and provDef.kind == "abstract")
        or (not provDef and prov == "DTAbstract")
    local wantsSquad = isBodylessRepresentation and (not channel.isRemote) and (options.sceneMode == "squad"
        or (effectiveMode == "nearby" and options.fullView == true))
    if wantsSquad then
        switchToMemberFn = SquadWire.AttachSquadStage({
            spec = spec, traderID = traderID, actorID = actorID, leaderID = leaderID,
            record = record, ca = ca, roster = roster, options = options,
            semanticOptions = semanticOptions, knowledge = knowledge, faction = faction,
            portrait = portrait, conversationContext = conversationContext,
            resolveLiveMemberInputs = resolveLiveMemberInputs,
        })
    end

    if (not channel.isRemote) and spec.sceneMode ~= "squad"
        and type(roster) == "table" and #roster >= 2
    then
        SquadWire.AttachRosterSwitch(spec, traderID, actorID, leaderID, roster, rosterIndex, effectiveMode, options)
    end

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
        refreshOpts._pendingRendezvousQuote = target and target.session and target.session.context
            and target.session.context.pendingRendezvousQuote or nil
        return Conversation.BuildSpec(traderID, currentID, refreshOpts)
    end

    return spec
end

return Conversation
