-- SquadStage composition and roster speaker-switch wiring for TraderConversation.
-- Kahlua2-safe Lua 5.1.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderConversation = DTCommon.TraderConversation or {}
local Conversation = DTCommon.TraderConversation
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local SquadLifecycle = require "DTCommon/Conversation/DTCommon_TraderConvoSquad_Lifecycle"
local M = {}

local function buildKnownSquadParticipants(squadMembers)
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

local function resolveMentionedSquadMembers(squadMembers, conversationContext, rawText)
    local lower = " " .. string.lower(tostring(rawText or "")) .. " "
    local mentioned = {}
    local seenMention = {}
    local knownList = buildKnownSquadParticipants(squadMembers)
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

function M.AttachSquadStage(params)
    local spec = params.spec
    local traderID = params.traderID
    local actorID = params.actorID
    local leaderID = params.leaderID
    local record = params.record
    local ca = params.ca
    local roster = params.roster
    local options = params.options
    local semanticOptions = params.semanticOptions
    local knowledge = params.knowledge
    local faction = params.faction
    local portrait = params.portrait
    local conversationContext = params.conversationContext
    local resolveLiveMemberInputs = params.resolveLiveMemberInputs

    local Squad = require "DTCommon/Conversation/DTCommon_TraderConvoSquad"
    conversationContext.resolveSpeakerName = function(speakerID)
        local key = tostring(speakerID or "")
        return Squad.ResolveMemberName(traderID, key, record, (leaderID ~= "" and key == leaderID), semanticOptions.provider)
    end
    local squadMembers = Squad.BuildMembers(traderID, record, roster, actorID, semanticOptions)
    if #squadMembers == 0 then return nil end

    spec.sceneMode = "squad"
    spec.squadMembers = squadMembers
    spec.backgroundID = options.backgroundID or "auto"
    spec.sceneTitle = Squad.BuildSceneTitle(traderID, record, ca, knowledge, faction, semanticOptions.provider)
    spec.travelState = options.travelState or SquadLifecycle.ResolveTravelState(record)
    spec.departureStage = options.departureStage or SquadLifecycle.ResolveDepartureStage(traderID, record)
    spec.returningFromMember = options.returningFromMember == true
    spec.savedSlotPostures = type(options.savedSlotPostures) == "table" and options.savedSlotPostures or nil
    spec.onSelectSquadMember = function(member, _, slot)
        local targetID = type(member) == "table" and tostring(member.actorID or "") or ""
        if targetID == "" then return false end
        local prevID = spec.npcID
        spec.npcID = targetID
        conversationContext.actorID = targetID
        conversationContext.npcID = targetID
        conversationContext.role = (leaderID ~= "" and targetID == leaderID) and "merchant" or "guard"
        conversationContext.traderRole = conversationContext.role
        conversationContext.activity = (slot and slot.lifecycle and slot.lifecycle.activity) or nil
        conversationContext.interruptedActivity = (slot and slot.interruptedActivity) or nil
        if slot and type(slot.lastAmbientTopic) == "table" then
            conversationContext.lastAmbientTopic = slot.lastAmbientTopic
        else
            conversationContext.lastAmbientTopic = nil
        end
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
        conversationContext.groupParticipants = buildKnownSquadParticipants(squadMembers)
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
            conversationContext.groupParticipants = buildKnownSquadParticipants(squadMembers)
            return true
        end
        spec.actorConversation.submitMulti = function(view, value)
            local mentioned = resolveMentionedSquadMembers(squadMembers, conversationContext, value)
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
        talkOpts.suppressStartPrompt = (targetID == actorID)
        talkOpts.roster = roster
        local returnOpts = Context.CopyOptions(options)
        local coreConv = PsychopatzCore and PsychopatzCore.Conversation or nil
        local activeView = coreConv and coreConv.instance or nil
        if activeView and activeView.squadStage
            and type(activeView.squadStage.getSlotPostures) == "function"
        then
            returnOpts.savedSlotPostures = activeView.squadStage:getSlotPostures()
        end
        talkOpts.returnToSquad = {
            traderID = traderID,
            actorID = actorID,
            options = returnOpts,
        }
        talkOpts.role = (leaderID ~= "" and targetID == leaderID) and "merchant" or "guard"
        return Conversation.Open(traderID, targetID, talkOpts)
    end

    spec.onViewSquadCharacter = function(member)
        local targetID = type(member) == "table" and tostring(member.actorID or "") or actorID
        if targetID == "" then return false end
        local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
        if not cw then
            local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/CharacterWindow/PC_CharacterWindow")
            if loaded then cw = loaded end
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

    return spec.onTalkSquadMember
end

function M.AttachRosterSwitch(spec, traderID, actorID, leaderID, roster, rosterIndex, effectiveMode, options)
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

return M
