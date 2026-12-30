-- DynamicTrading trader identity exchange, self-introduction parsing,
-- repeat-ask tracking, and facet disclosure over Core ActorKnowledgeClient.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoIdentity = DTCommon.TraderConvoIdentity or {}

local Identity = DTCommon.TraderConvoIdentity
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local SocialPromises = require "PsychopatzCore/Actors/PsychopatzSocialPromises"

local FACET_TO_DISCLOSURE_TOPIC = {
    IDENTITY_NICKNAME = "identity_nickname",
    IDENTITY_SURNAME = "identity_full_name",
    IDENTITY_FACTION = "faction",
    IDENTITY_OCCUPATION = "occupation",
}

local NON_INTRO_WORDS = {
    looking = true, here = true, ["not"] = true, hungry = true, thirsty = true,
    tired = true, hurt = true, injured = true, bleeding = true, sick = true,
    bitten = true, fine = true, good = true, ok = true, okay = true,
    ready = true, sorry = true, trying = true, going = true, leaving = true,
    done = true, back = true, new = true, lost = true, busy = true,
    friendly = true, armed = true, alone = true, trading = true, buying = true,
    selling = true, asking = true, just = true, only = true, very = true,
    really = true, pretty = true, kind = true, sort = true, out = true,
    ["in"] = true, on = true, at = true, from = true, with = true, a = true,
    an = true, the = true,
}

function Identity.Familiarity(context)
    local rel = type(context) == "table" and type(context.relationship) == "table"
        and context.relationship or nil
    return math.max(0, rel and (tonumber(rel.familiarity) or tonumber(rel.trust) or tonumber(rel.affinity)) or 0)
end

function Identity.Response(knowledge, fallbackName)
    knowledge = type(knowledge) == "table" and knowledge or {}
    if knowledge.nameKnown == false then
        return "I haven't told you my name yet."
    end
    return "I'm " .. tostring(knowledge.knownName or fallbackName or "the caravan trader") .. "."
end

function Identity.RepeatAskReply(context, facetKey, value)
    context.knownFacetAskCounts = type(context.knownFacetAskCounts) == "table"
        and context.knownFacetAskCounts or {}
    local count = (tonumber(context.knownFacetAskCounts[facetKey]) or 0) + 1
    context.knownFacetAskCounts[facetKey] = count
    if count == 1 then
        if facetKey == "identity" then
            local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
            if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
                return ActorIntro.Compose({
                    actorID = context and context.actorID or nil,
                    alreadyDisclosed = true,
                    askCount = count,
                    disclosedName = value,
                    playerFirst = context and context.playerName or nil,
                }).reply
            end
            return "I already told you - it's " .. value .. ". Everything alright?"
        elseif facetKey == "faction" then
            local okFI, FactionIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzFactionIntro")
            if okFI and type(FactionIntro) == "table" and type(FactionIntro.Compose) == "function" then
                return FactionIntro.Compose({
                    actorID = context and context.actorID or nil,
                    factionName = value,
                    alreadyDisclosed = true,
                }).reply
            end
            return "I told you before, I'm with " .. value .. "."
        elseif facetKey == "occupation" then
            pcall(require, "PsychopatzCore/Dialogue/Social/repeat_topic")
            local dlg = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
            if dlg and type(dlg.HasPool) == "function" and dlg.HasPool("core.social.occupation_repeat") then
                local rel = type(context) == "table" and type(context.relationship) == "table" and context.relationship or {}
                local app = tonumber(rel.approval) or 0
                local ff = (app <= -15 and "aversive") or (app >= 20 and "positive") or "neutral"
                local line = dlg.Select("core.social.occupation_repeat", {
                    actorID = context and context.actorID or "trader",
                    feelingFamily = ff,
                    bondClass = type(rel.bond) == "table" and rel.bond.class or nil,
                    isEstranged = type(rel.bond) == "table" and rel.bond.estranged == true or false,
                }, { role_label = value })
                if type(line) == "string" and line ~= "" then return line end
            end
            return "Like I said earlier, I'm a " .. value .. "."
        elseif facetKey == "surname" then return "Already told you - my surname is " .. value .. "." end
        return "I already said most people call me " .. value .. "."
    elseif count == 2 then
        if facetKey == "identity" then return "Seriously? It's " .. value .. ". You already asked me that."
        elseif facetKey == "faction" then return "You've asked me twice now - " .. value .. ". Are you even listening?"
        elseif facetKey == "occupation" then return "Still a " .. value .. ". You already asked what I do."
        elseif facetKey == "surname" then return "Again? It's " .. value .. ". Try to keep up." end
        return "Still " .. value .. ". You just asked me that."
    end
    if facetKey == "identity" then return "You don't even remember my name, do you? It's " .. value .. ". Stop asking."
    elseif facetKey == "faction" then return "How many times are you going to ask? " .. value .. ". Drop it already."
    elseif facetKey == "occupation" then return "I'm a " .. value .. " - same as five minutes ago. Drop it already."
    elseif facetKey == "surname" then return "Do you remember anything I tell you? It's " .. value .. ". I'm not saying it again." end
    return "Forget it - if you can't remember " .. value .. " by now, stop asking."
end

function Identity.FirstNameFrom(canonicalParts, canonicalName)
    local fore = type(canonicalParts) == "table" and (canonicalParts.forename or canonicalParts.firstName) or nil
    if type(fore) == "string" and fore ~= "" then return fore end
    local text = tostring(canonicalName or "")
    local first = string.match(text, "^(%S+)")
    return first and first ~= "" and first or text
end

function Identity.ResolveLocalPlayerName(context)
    local player = (type(context) == "table" and context.player)
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if player then
        if type(player.getDescriptor) == "function" then
            local ok, desc = pcall(player.getDescriptor, player)
            if ok and desc then
                local okF, fore = pcall(desc.getForename, desc)
                local okS, sur = pcall(desc.getSurname, desc)
                local f = okF and (tostring(fore or ""):gsub("^%s+", ""):gsub("%s+$", "")) or ""
                local s = okS and (tostring(sur or ""):gsub("^%s+", ""):gsub("%s+$", "")) or ""
                if f ~= "" and s ~= "" then return f .. " " .. s end
                if f ~= "" then return f end
            end
        end
        if type(player.getDisplayName) == "function" then
            local ok, display = pcall(player.getDisplayName, player)
            if ok and type(display) == "string" and display ~= "" then return display end
        end
        if type(player.getUsername) == "function" then
            local ok, uname = pcall(player.getUsername, player)
            if ok and type(uname) == "string" and uname ~= "" then return uname end
        end
    end
    return tostring(type(context) == "table" and (context.playerName or context.playerFullName) or "")
end

function Identity.PublishKnowledgeSnapshot(context, knowledge)
    local actorID = tostring(context and context.actorID or "")
    if actorID == "" or type(knowledge) ~= "table" then return end
    knowledge.actorID = actorID
    knowledge.revision = (tonumber(knowledge.revision) or 0) + 1
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if akClient and type(akClient.ApplySnapshot) == "function" then
        local copy = {}
        for k, v in pairs(knowledge) do copy[k] = v end
        pcall(akClient.ApplySnapshot, {
            actorID = actorID,
            sourceActorID = context and context.sourceActorID,
            knowledge = copy,
        })
    end
end

function Identity.BuildCaravanPeerEnv(record, roster)
    local actorsByID = {}
    local peerIDs = {}
    local seen = {}
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    local reg = actors and actors.DefaultRegistry or nil
    local function addMember(entry)
        local id, actorObj = nil, nil
        if type(entry) == "table" then
            id = tostring(entry.actorID or entry.actorId or entry.id or "")
            if entry.social ~= nil or entry.identity ~= nil then actorObj = entry end
        elseif type(entry) == "string" and entry ~= "" then
            id = entry
        end
        if not id or id == "" or seen[id] then return end
        seen[id] = true
        if not actorObj and reg and type(reg.Get) == "function" then
            local ok, found = pcall(reg.Get, reg, id)
            if ok and type(found) == "table" then actorObj = found end
        end
        if type(actorObj) == "table" then
            actorsByID[id] = actorObj
            peerIDs[#peerIDs + 1] = id
        end
    end
    if type(record) == "table" then
        if type(record.ca) == "table" then
            local lid = tostring(record.ca.actorID or record.l or "")
            if lid ~= "" then
                addMember(lid)
                if not actorsByID[lid] then
                    actorsByID[lid] = record.ca
                    peerIDs[#peerIDs + 1] = lid
                end
            end
        end
        if type(record.m) == "table" then
            for i = 1, #record.m do addMember(record.m[i]) end
        end
    end
    if type(roster) == "table" then
        for i = 1, #roster do addMember(roster[i]) end
    end
    return { actorsByID = actorsByID }, peerIDs
end

function Identity.SubmitExchange(context, knowledge, canonicalName, canonicalParts, options)
    options = type(options) == "table" and options or {}
    local actorID = tostring(context and context.actorID or "")
    local claimedForCheck = tostring(options.claimedName or "")
    if claimedForCheck ~= "" and SocialPromises and type(SocialPromises.CheckAliasContradiction) == "function" then
        local ctxMod = DTCommon and DTCommon.TraderConvoContext or nil
        local rec = (ctxMod and type(ctxMod.RecordFor) == "function" and context and context.traderID)
            and ctxMod.RecordFor(context.traderID) or nil
        local peerEnv, peerIDs = Identity.BuildCaravanPeerEnv(rec, context and context.roster)
        local speakerActor = (actorID ~= "" and peerEnv.actorsByID[actorID])
            or (type(context and context.actor) == "table" and context.actor)
            or (rec and rec.ca) or nil
        if type(speakerActor) == "table" then
            local pKey = (context and context.playerKey) or "player:local"
            local contr = SocialPromises.CheckAliasContradiction(speakerActor, pKey, claimedForCheck, {
                roster = peerIDs, nowHours = (context and context.worldAgeHours) or 0,
            }, peerEnv)
            if type(contr) == "table" and contr.contradicted == true and type(contr.line) == "string" and contr.line ~= "" then
                return contr.line, false, contr
            end
            if type(SocialPromises.RecordPlayerClaim) == "function" then
                SocialPromises.RecordPlayerClaim(speakerActor, pKey, claimedForCheck, options.claimMode == "generated", (context and context.worldAgeHours) or 0)
            end
        end
    end
    if CoreClient and type(CoreClient.SubmitActorIdentityClaim) == "function" and actorID ~= "" then
        local rel = type(context and context.relationship) == "table" and context.relationship or {}
        local accepted, res = CoreClient.SubmitActorIdentityClaim(actorID, {
            provider = context and context.provider,
            sourceActorID = context and context.sourceActorID,
            kind = options.kind,
            claimMode = options.claimMode,
            claimedName = options.claimedName,
            responseStyle = options.responseStyle,
            origin = options.origin or "trader_conversation",
            trust = tonumber(rel.trust) or 0,
            approval = tonumber(rel.approval) or 0,
            socialStyle = options.socialStyle or (context and context.socialStyle) or nil,
            channelMedium = (context and (context.conversationMode or context.mode)) or nil,
            signalQuality = context and context.signalInfo and context.signalInfo.quality or nil,
            turnIndex = tonumber(context and context.turnIndex) or 0,
        })
        if accepted == true or type(res) == "table" then
            return nil, true
        end
    end
    if options.kind == "identity_evasion" then
        local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
        if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
            return ActorIntro.Compose({
                actorID = actorID,
                kind = "identity_evasion",
                channelMedium = context and context.mode or nil,
            }).reply, false
        end
        return "Fair enough. Then I'll keep mine to myself too.", false
    end
    if options.claimMode == "generated" then
        return "Alright, " .. tostring(options.claimedName or "stranger") .. "... if you say so.", false
    end
    local disclosed = Identity.FirstNameFrom(canonicalParts, canonicalName)
    if disclosed and disclosed ~= "" then
        knowledge.state = "known"
        knowledge.nameKnown = true
        knowledge.knownName = disclosed
        knowledge.identity = knowledge.identity or {
            forename = disclosed, firstName = disclosed, displayName = disclosed,
        }
        knowledge.knownIdentity = knowledge.knownIdentity or knowledge.identity
        if type(context) == "table" then
            context.npcName = disclosed
            context.knownName = disclosed
            context.identityState = "known"
            context.identityNameKnown = true
            context.identity = knowledge.identity
        end
        Identity.PublishKnowledgeSnapshot(context, knowledge)
        local claimed = tostring(options.claimedName or "")
        local okAI, ActorIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzActorIntro")
        if okAI and type(ActorIntro) == "table" and type(ActorIntro.Compose) == "function" then
            local rel = type(context and context.relationship) == "table" and context.relationship or {}
            return ActorIntro.Compose({
                actorID = actorID,
                kind = "identity_claim",
                truthful = true,
                playerFirst = claimed,
                disclosedName = disclosed,
                roleID = context and context.traderRole or "merchant",
                factionName = context and context.factionName or nil,
                archetypeID = context and context.factionArchetypeID or nil,
                traits = context and context.traits or nil,
                familiarity = Identity.Familiarity(context),
                trust = tonumber(rel.trust) or 0,
                approval = tonumber(rel.approval) or 0,
                socialStyle = context and context.socialStyle or nil,
                channelMedium = context and (context.conversationMode or context.mode) or nil,
            }).reply, false
        end
        if claimed ~= "" then
            return "Good to meet you, " .. claimed .. ". I'm " .. disclosed .. ".", false
        end
        return "I'm " .. disclosed .. ".", false
    end
    return "I'm the caravan trader.", false
end

function Identity.DiscloseFacet(context, knowledge, subject, canonicalName, canonicalParts, canonicalFaction)
    knowledge = type(knowledge) == "table" and knowledge or {}
    canonicalParts = type(canonicalParts) == "table" and canonicalParts or {}
    canonicalFaction = type(canonicalFaction) == "table" and canonicalFaction or {}
    local familiarity = Identity.Familiarity(context)
    local topicID = FACET_TO_DISCLOSURE_TOPIC[subject]
    if topicID and CoreClient and type(CoreClient.RequestActorKnowledgeTopic) == "function" then
        local actorID = tostring(context and context.actorID or "")
        if actorID ~= "" then
            local rel = type(context and context.relationship) == "table" and context.relationship or {}
            local accepted, res = CoreClient.RequestActorKnowledgeTopic(actorID, topicID, {
                provider = context and context.provider,
                sourceActorID = context and context.sourceActorID,
                origin = "trader_conversation",
                trust = tonumber(rel.trust) or 0,
                approval = tonumber(rel.approval) or 0,
                socialStyle = context and context.socialStyle or nil,
                channelMedium = context and (context.conversationMode or context.mode) or nil,
                signalQuality = context and context.signalInfo and context.signalInfo.quality or nil,
                turnIndex = tonumber(context and context.turnIndex) or 0,
            })
            if accepted == true or type(res) == "table" then
                return nil
            end
        end
    end
    if subject == "IDENTITY" then
        if knowledge.nameKnown == true and knowledge.knownName then
            return Identity.RepeatAskReply(context, "identity", knowledge.knownName)
        end
        local disclosed = knowledge.knownName or Identity.FirstNameFrom(canonicalParts, canonicalName)
        if disclosed and tostring(disclosed) ~= "" then
            knowledge.state = "known"
            knowledge.nameKnown = true
            knowledge.knownName = tostring(disclosed)
            knowledge.identity = knowledge.identity or {
                forename = disclosed, firstName = disclosed, displayName = disclosed,
            }
            knowledge.knownIdentity = knowledge.knownIdentity or knowledge.identity
            if type(context) == "table" then
                context.npcName = knowledge.knownName
                context.knownName = knowledge.knownName
                context.identityState = "known"
                context.identityNameKnown = true
                context.identity = knowledge.identity
            end
            Identity.PublishKnowledgeSnapshot(context, knowledge)
            return "I'm " .. knowledge.knownName .. "."
        end
        return "I'm the caravan trader."
    elseif subject == "IDENTITY_NICKNAME" then
        if knowledge.nicknameKnown == true and knowledge.knownNickname then
            return Identity.RepeatAskReply(context, "nickname", knowledge.knownNickname)
        end
        local nick = knowledge.knownNickname or canonicalParts.nickname
        if nick and tostring(nick) ~= "" then
            knowledge.nicknameKnown = true
            knowledge.knownNickname = tostring(nick)
            if type(context) == "table" then
                context.nicknameKnown = true
                context.knownNickname = knowledge.knownNickname
            end
            Identity.PublishKnowledgeSnapshot(context, knowledge)
            return "Most people call me " .. knowledge.knownNickname .. "."
        end
        local rh = PsychopatzCore and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.RepeatHistory or nil
        if rh and type(rh.Commit) == "function" then
            rh.Commit("dt:facet_none:nickname", { scope = "pair", maxUses = 1 }, context, "no_nickname")
        end
        return "I don't really use a nickname."
    elseif subject == "IDENTITY_SURNAME" then
        if knowledge.surnameKnown == true and knowledge.knownSurname then
            return Identity.RepeatAskReply(context, "surname", knowledge.knownSurname)
        end
        if familiarity < 20 then
            return "Let's stick to first names until we know each other a bit better."
        end
        local surname = knowledge.knownSurname or canonicalParts.surname
        if surname and tostring(surname) ~= "" then
            knowledge.surnameKnown = true
            knowledge.knownSurname = tostring(surname)
            if type(context) == "table" then
                context.surnameKnown = true
                context.knownSurname = knowledge.knownSurname
            end
            Identity.PublishKnowledgeSnapshot(context, knowledge)
            return "My surname is " .. knowledge.knownSurname .. "."
        end
        return Identity.Response(knowledge, canonicalName)
    elseif subject == "IDENTITY_FACTION" then
        if knowledge.factionKnown == true and knowledge.factionName then
            return Identity.RepeatAskReply(context, "faction", knowledge.factionName)
        end
        local minFactionFam = PsychopatzCore and PsychopatzCore.ActorIdentityExchange
            and PsychopatzCore.ActorIdentityExchange.FAMILIARITY_THRESHOLDS
            and tonumber(PsychopatzCore.ActorIdentityExchange.FAMILIARITY_THRESHOLDS.faction) or 0
        if familiarity < minFactionFam then
            return "We haven't known each other long enough for me to get into who I'm with."
        end
        local fname = knowledge.factionName or canonicalFaction.factionName
        local fid = knowledge.factionID or canonicalFaction.factionID
        if fname and tostring(fname) ~= "" then
            knowledge.factionKnown = true
            knowledge.factionID = fid
            knowledge.factionName = tostring(fname)
            if type(context) == "table" then
                context.factionKnown = true
                context.factionID = fid
                context.factionName = knowledge.factionName
                context.factionArchetypeID = canonicalFaction.factionArchetypeID
                context.factionPresentation = canonicalFaction.factionPresentation
                if type(canonicalFaction.factionBanner) == "table" or type(knowledge.factionBanner) == "table" then
                    context.factionBanner = knowledge.factionBanner or canonicalFaction.factionBanner
                end
                if type(canonicalFaction.factionColor) == "table" or type(knowledge.factionColor) == "table" then
                    context.factionColor = knowledge.factionColor or canonicalFaction.factionColor
                end
                context.communityID = canonicalFaction.communityID
            end
            Identity.PublishKnowledgeSnapshot(context, knowledge)
            local okFI, FactionIntro = pcall(require, "PsychopatzCore/Actors/PsychopatzFactionIntro")
            if okFI and type(FactionIntro) == "table" and type(FactionIntro.Compose) == "function" then
                local rel = type(context and context.relationship) == "table" and context.relationship or {}
                return FactionIntro.Compose({
                    actorID = context and context.actorID or nil,
                    factionID = fid,
                    factionName = knowledge.factionName,
                    archetypeID = canonicalFaction.factionArchetypeID,
                    roleID = context and context.traderRole or nil,
                    traits = context and context.traits or nil,
                    familiarity = familiarity,
                    trust = tonumber(rel.trust) or 0,
                    approval = tonumber(rel.approval) or 0,
                    socialStyle = context and context.socialStyle or nil,
                    channelMedium = context and (context.conversationMode or context.mode) or nil,
                }).reply
            end
            return "I'm with " .. knowledge.factionName .. "."
        end
        local rh = PsychopatzCore and PsychopatzCore.Conversation
            and PsychopatzCore.Conversation.RepeatHistory or nil
        if rh and type(rh.Commit) == "function" then
            rh.Commit("dt:facet_none:faction", { scope = "pair", maxUses = 1 }, context, "no_faction")
        end
        return "I don't belong to any group I can name."
    elseif subject == "IDENTITY_OCCUPATION" then
        local roleID = context and context.traderRole or "merchant"
        if knowledge.roleKnown == true and knowledge.knownRoleLabel and knowledge.knownRoleLabel ~= "" then
            return Identity.RepeatAskReply(context, "occupation", knowledge.knownRoleLabel)
        end
        TraderReferral.DiscloseOwnRole(context, knowledge, roleID)
        Identity.PublishKnowledgeSnapshot(context, knowledge)
        return DialogueLines.OccupationReply(
            roleID, context and context.relationship, context and context.actorID,
            context and context.mode, context and context.signalInfo
        )
    end
    return Identity.Response(knowledge, canonicalName)
end

function Identity.ExtractPlayerSelfIntro(ir)
    local raw = tostring(ir and (ir.rawText or ir.normalizedText) or "")
    local trimmed = (raw:gsub("^%s+", ""):gsub("[%s%.%!%?]+$", ""))
    if trimmed == "" then return nil end
    local lower = string.lower(trimmed)
    local patterns = {
        "^my%s+name%s+is%s+(.+)$",
        "^my%s+name'?s%s+(.+)$",
        "^name'?s%s+(.+)$",
        "^they%s+call%s+me%s+(.+)$",
        "^call%s+me%s+(.+)$",
        "^i%s+am%s+(.+)$",
        "^i'?m%s+(.+)$",
    }
    local captured = nil
    for index = 1, #patterns do
        local match = string.match(lower, patterns[index])
        if match then captured = match; break end
    end
    if not captured then return nil end
    local words = {}
    for word in string.gmatch(captured, "%S+") do words[#words + 1] = word end
    if #words == 0 or #words > 2 or NON_INTRO_WORDS[words[1]] then return nil end
    local formatted = {}
    for index = 1, #words do
        local word = words[index]
        if not string.find(word, "^[%a][%a'%-]*$") or #word < 2 or #word > 18 then return nil end
        formatted[#formatted + 1] = string.upper(string.sub(word, 1, 1)) .. string.sub(word, 2)
    end
    return table.concat(formatted, " ")
end

return Identity
