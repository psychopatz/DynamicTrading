-- DynamicTrading trader conversation context, identity, knowledge, faction,
-- roster, role, relationship, and domain speaker-label projection.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderConvoContext = DTCommon.TraderConvoContext or {}

local Context = DTCommon.TraderConvoContext
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient"
local ActorNames = require "PsychopatzCore/Actors/PsychopatzActorNames"
local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"

function Context.CopyOptions(options)
    local copy = {}
    for key, value in pairs(type(options) == "table" and options or {}) do
        copy[key] = value
    end
    return copy
end

function Context.RecordFor(traderID)
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.GetRecord) ~= "function" then
        return nil
    end
    return service.GetRecord(tostring(traderID or ""))
end

function Context.ResolveActorReference(reference)
    local actor = CoreClient and type(CoreClient.GetActor) == "function"
        and CoreClient.GetActor(reference) or nil
    if actor then
        return actor, {
            canonicalActorID = actor.actorID,
            aliasKind = "canonical",
            sourceReference = tostring(reference or ""),
        }
    end
    return nil, "actor_not_found"
end

function Context.SameActorReference(left, right, canonical)
    if tostring(left or "") == tostring(right or "") then return true end
    if not canonical then return false end
    local resolved = Context.ResolveActorReference(left)
    return resolved ~= nil
        and tostring(resolved.actorID or "") == tostring(canonical)
end

function Context.TraderForNPC(npcID)
    npcID = tostring(npcID or "")
    if npcID == "" then return nil, nil end
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then
        return nil, nil
    end
    local foundID, foundRecord
    local selected = Context.ResolveActorReference(npcID)
    local canonical = selected and selected.actorID or nil
    service.ForEach(function(traderID, record)
        if foundID or type(record) ~= "table" then return end
        local ca = type(record.ca) == "table" and record.ca or {}
        local matched = Context.SameActorReference(ca.actorID, npcID, canonical)
            or Context.SameActorReference(record.p or record.l, npcID, canonical)
        if not matched then
            for _, memberID in ipairs(record.m or {}) do
                if Context.SameActorReference(memberID, npcID, canonical) then
                    matched = true
                    break
                end
            end
        end
        if matched then
            foundID = tostring(traderID)
            foundRecord = record
        end
    end)
    return foundID, foundRecord
end

function Context.PlaceName(id)
    if id == nil then return nil end
    local places = DTCommon and DTCommon.PlacePresentation or nil
    if places and type(places.Resolve) == "function" then
        return places.Resolve(id)
    end
    return nil
end

local function isFemaleFor(projection, record)
    local isFemale = projection and projection.isFemale
    if isFemale == nil and record then
        if type(record.isFemale) == "boolean" then
            isFemale = record.isFemale
        elseif record.g == "Female" then
            isFemale = true
        elseif record.g == "Male" then
            isFemale = false
        end
    end
    return isFemale
end

function Context.IdentityParts(projection, record, fallback)
    local source = {
        identity = projection and projection.identity or record and record.identity,
        displayName = projection and (projection.displayName or projection.label or projection.name)
            or record and record.n or fallback,
        identitySeed = projection and projection.identitySeed or record and record.identitySeed,
        isFemale = isFemaleFor(projection, record),
    }
    return ActorNames.ResolveParts(source, { resolveNickname = true })
end

function Context.DisplayName(projection, record, fallback)
    local parts = Context.IdentityParts(projection, record, fallback)
    return tostring(
        fallback
            or parts.displayName
            or projection and (projection.displayName or projection.label or projection.name)
            or record and record.n
            or "Trader"
    )
end

function Context.KnowledgeKey(value)
    value = type(value) == "table" and value or {}
    return table.concat({
        tostring(value.state or ""),
        tostring(value.nameKnown == true),
        tostring(value.knownName or ""),
        tostring(value.knownNickname or ""),
        tostring(value.knownSurname or ""),
        tostring(value.factionKnown == true),
        tostring(value.factionID or ""),
        tostring(value.factionName or ""),
        tostring(value.roleKnown == true),
        tostring(value.knownRoleID or ""),
        tostring(value.knownRoleLabel or ""),
        tostring(value.revision or 0),
    }, "|")
end

function Context.ActorKnowledge(actorID, projection, options, record)
    local provider = options.provider
        or projection and projection.provider
        or record and record.ca and record.ca.provider
        or "Core"
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if options.skipKnowledgeRequest ~= true then
        if akClient and type(akClient.Request) == "function" then
            pcall(akClient.Request, actorID)
        elseif CoreClient.RequestActorKnowledge then
            pcall(CoreClient.RequestActorKnowledge, actorID, { provider = provider })
        end
    end
    local knowledge
    if akClient and type(akClient.Get) == "function" then
        local ok, value = pcall(akClient.Get, actorID)
        if ok and type(value) == "table" then knowledge = value end
    end
    -- DTAbstract strictly uses authoritative knowledge (no discoveryPhase leak).
    if not knowledge and CoreClient.GetActorKnowledge then
        local ok, value = pcall(CoreClient.GetActorKnowledge, actorID, { provider = provider })
        if ok and type(value) == "table"
            and value.rawFallback ~= true
            and not (provider == "DTAbstract" and value.discoveryPhase ~= nil)
        then
            knowledge = value
        end
    end
    if knowledge then
        local parts = knowledge.identity
        if not parts and knowledge.state == "known" and knowledge.nameKnown == true then
            parts = Context.IdentityParts(projection, record, knowledge.knownName)
        end
        if parts then
            knowledge.identity = parts
            knowledge.knownIdentity = parts
            knowledge.nicknameKnown = knowledge.nicknameKnown == true or knowledge.knownNickname ~= nil
            knowledge.surnameKnown = knowledge.surnameKnown == true or knowledge.knownSurname ~= nil
        end
        return knowledge
    end
    return {
        actorID = actorID,
        provider = provider,
        state = "unknown",
        identity = nil,
        knownIdentity = nil,
        nameKnown = false,
        knownName = nil,
        nicknameKnown = false,
        knownNickname = nil,
        surnameKnown = false,
        knownSurname = nil,
        factionKnown = false,
        factionID = nil,
        factionName = nil,
        revision = projection and projection.revision or 0,
    }
end

function Context.FactionContext(projection, record)
    local ca = record and record.ca or {}
    return {
        factionID = projection and projection.factionID or ca.factionID,
        factionName = projection and projection.factionName or ca.factionName,
        factionArchetypeID = projection and projection.factionArchetypeID or ca.factionArchetypeID,
        factionPresentation = projection and projection.factionPresentation or ca.factionPresentation,
        communityID = projection and projection.communityID or ca.communityID,
    }
end

function Context.VisibleFaction(projection, record, knowledge)
    if type(knowledge) ~= "table" or knowledge.factionKnown ~= true then
        return {}
    end
    local faction = Context.FactionContext(projection, record)
    faction.factionID = knowledge.factionID or faction.factionID
    faction.factionName = knowledge.factionName or faction.factionName
    return faction
end

local function appendRosterID(roster, seen, value)
    value = tostring(value or "")
    if value == "" or seen[value] then return end
    seen[value] = true
    roster[#roster + 1] = value
end

function Context.RosterFor(record, activeActorID, supplied)
    local roster, seen = {}, {}
    local source = type(supplied) == "table" and supplied or record and record.m
    for _, memberID in ipairs(type(source) == "table" and source or {}) do
        appendRosterID(roster, seen, memberID)
    end
    local ca = record and record.ca or {}
    appendRosterID(roster, seen, record and record.l)
    appendRosterID(roster, seen, ca.actorID)
    if #roster == 0 then appendRosterID(roster, seen, activeActorID) end
    local index = 1
    for i, memberID in ipairs(roster) do
        if tostring(memberID) == tostring(activeActorID) then
            index = i
            break
        end
    end
    if not seen[tostring(activeActorID or "")] then
        table.insert(roster, 1, tostring(activeActorID))
        index = 1
    end
    return roster, index
end

function Context.IsBoundMerchantActor(record, actorID)
    if type(record) ~= "table" or not actorID or tostring(actorID) == "" then return false end
    local want = tostring(actorID)
    local ca = type(record.ca) == "table" and record.ca or {}
    if tostring(ca.actorID or "") == want or tostring(record.p or "") == want then
        return true
    end
    -- Only treat record.l as the merchant when record.ca.worldRole ~= "resident"
    -- (on a settlement, the settlement leader and resident trader are distinct seats).
    if tostring(ca.worldRole or "") ~= "resident" and tostring(record.l or "") == want then
        return true
    end
    return false
end

function Context.RoleFor(projection, options, record, actorID)
    local role = options and options.role or projection and projection.role or ""
    role = string.lower(tostring(role))
    if role == "caravan_trader" or role == "settlement_trader" or role == "merchant_trader" then
        return "trader"
    end
    -- Preserve settlement leader vs. trader separation: only normalize an
    -- un-stamped legacy "leader"/"member"/"" fallback on the exact bound
    -- merchant actor of a DTCommon trader record.
    if (role == "" or role == "leader" or role == "member")
        and Context.IsBoundMerchantActor(record, actorID or (projection and projection.actorID))
    then
        return "trader"
    end
    return role ~= "" and role or "trader"
end

function Context.CanTradeRole(role)
    return role == "trader" or role == "merchant" or role == "merchant_trader"
end

function Context.CanTrade(projection, role)
    local capabilities = projection and projection.capabilities
    return type(capabilities) == "table"
        and capabilities[DTCommon.TRADE_CAPABILITY or "DT.trade"] == true
        or Context.CanTradeRole(role)
end

function Context.ResolveRelationshipFrom(projection, record, options)
    local rel = projection and (projection.relationship
        or (projection.social and projection.social.relationship))
    if type(rel) == "table" and rel.approval ~= nil then
        return rel
    end
    local policy = DTCommon and DTCommon.CoreActorPolicy
    local player = (options and options.player)
        or (type(getPlayer) == "function" and getPlayer() or nil)
    if policy and type(policy.QuerySocialProjection) == "function" and record and player then
        local queried = policy.QuerySocialProjection(record, player)
        if queried and queried.exists then return queried end
    end
    if type(rel) == "table" then
        local copyRel = {}
        for k, v in pairs(rel) do copyRel[k] = v end
        copyRel.approval = tonumber(copyRel.approval) or 0
        return copyRel
    end
    return { approval = 0, respect = 0, familiarity = 0, state = "unknown" }
end

-- Domain-owned speaker label formatter passed to PsychopatzConversationHost
-- (keeps role strings "Guard" / "Merchant" out of PsychopatzCore).
function Context.FormatSpeakerLabel(ctx, know)
    local k = type(know) == "table" and know or (type(ctx) == "table" and ctx.knowledge or nil)
    local role = string.lower(tostring((type(ctx) == "table" and (ctx.traderRole or ctx.role)) or ""))
    local roleLabel = (role == "guard" or role == "caravan_guard") and "Guard"
        or ((role == "merchant" or role == "trader" or role == "merchant_trader") and "Merchant")
        or nil
    if (not roleLabel) and type(k) == "table" and k.knownRoleLabel and tostring(k.knownRoleLabel) ~= "" then
        roleLabel = tostring(k.knownRoleLabel)
    end
    local roleKnown = (type(k) == "table" and k.roleKnown == true)
        or (type(ctx) == "table" and ctx.roleKnown == true)
    if type(k) == "table" and k.nameKnown == true and k.knownName and tostring(k.knownName) ~= "" then
        local base = tostring(k.knownName)
        if roleKnown and roleLabel then
            return base .. " | " .. roleLabel
        end
        return base
    end
    if roleKnown and roleLabel then
        return "Stranger | " .. roleLabel
    end
    if type(ctx) == "table" and ctx.publicName and tostring(ctx.publicName) ~= "" then
        return tostring(ctx.publicName)
    end
    return "Stranger"
end

function Context.ResolveTraderFeeling(projection, record, relationship, options)
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    if not Feeling then
        local okF, modF = pcall(require, "PsychopatzCore/Actors/PsychopatzFeeling")
        if okF and type(modF) == "table" then Feeling = modF end
    end
    local rel = type(relationship) == "table" and relationship or {}
    local actorID = (options and options.actorID)
        or (projection and projection.actorID)
        or (record and record.ca and record.ca.actorID)
        or "trader"
    local actorRef = type(projection) == "table" and projection or { actorID = actorID }
    local resolved = nil
    if Feeling and type(Feeling.Resolve) == "function" then
        local ok, res = pcall(Feeling.Resolve, actorRef, {
            actorID = actorID,
            relationship = rel,
            approval = tonumber(rel.approval) or 0,
            respect = tonumber(rel.respect) or 0,
            familiarity = tonumber(rel.familiarity) or 0,
            relationshipState = rel.state,
            traits = (projection and projection.traits) or (record and record.traits),
            mood = options and options.mood,
        })
        if ok and type(res) == "table" then resolved = res end
    end
    local feeling = (resolved and (resolved.feeling or resolved.current or resolved.primary)) or "calm"
    local intensity = (resolved and (resolved.feelingIntensity or resolved.intensity)) or "mild"
    local family = (resolved and (resolved.feelingFamily or resolved.family))
        or (Feeling and type(Feeling.FamilyOf) == "function" and Feeling.FamilyOf(feeling))
        or "baseline"
    return {
        feeling = feeling,
        feelingIntensity = intensity,
        feelingFamily = family,
    }
end

function Context.ApplyTraderFeeling(viewOrHost, feelingSpec)
    if type(feelingSpec) ~= "table" then return false end
    local Feeling = PsychopatzCore and PsychopatzCore.Feeling or nil
    local feeling = feelingSpec.feeling or feelingSpec.current or feelingSpec.primary
    local intensity = feelingSpec.feelingIntensity or feelingSpec.intensity
    local family = feelingSpec.feelingFamily or feelingSpec.family
    if not family and feeling and Feeling and type(Feeling.FamilyOf) == "function" then
        family = Feeling.FamilyOf(feeling)
    end
    local target = viewOrHost
    if not target then
        local conv = PsychopatzCore and PsychopatzCore.Conversation or nil
        target = (conv and conv.instance)
            or (conv and type(conv.GetActiveHost) == "function" and conv.GetActiveHost())
            or nil
    end
    if type(target) ~= "table" then return false end
    local ctx = (target.spec and target.spec.context)
        or (target.session and target.session.context)
        or nil
    if type(ctx) == "table" then
        if feeling then ctx.feeling = feeling end
        if intensity then ctx.feelingIntensity = intensity end
        if family then ctx.feelingFamily = family end
    end
    local view = target.view or target
    local overridePart = (view.host and view.host.activePortraitPart)
        or view.activePortraitPart or target.activePortraitPart or nil
    local activePart = (overridePart and overridePart.portrait) and overridePart
        or (view.portraitPart and view.portraitPart.portrait) and view.portraitPart or nil
    if family and activePart and activePart.portrait
        and type(activePart.portrait.setRestingMood) == "function"
    then
        pcall(activePart.portrait.setRestingMood, activePart.portrait, family)
    end
    return true
end

function Context.ResolveChannel(options, signalInfo, freqKhz)
    local mode = tostring(options and options.mode or "radio")
    return Channel.Resolve({
        mode = mode,
        surface = options and options.surface or (mode == "radio" and "inline_radio" or nil),
        channelFreqKhz = freqKhz,
        signalInfo = signalInfo,
        nearbyLive = options and options.nearbyLive == true or false,
        nearbyDistance = options and options.nearbyDistance or nil,
    })
end

return Context
