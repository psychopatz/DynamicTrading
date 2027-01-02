-- Knowledge-gated role formatting and mutual/third-party referral helper.
-- Built on PsychopatzCore.ActorKnowledgeClient so DTAbstract, DTLive, and
-- ProjectHoomans share one authoritative knowledge contract for merchants,
-- guards, friends, and future refugees.
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderReferral = DTCommon.TraderReferral or {}

local Lines = require "DTCommon/DTCommon_TraderDialogueLines"

local Referral = DTCommon.TraderReferral

local function exchangeModule()
    local mod = PsychopatzCore and PsychopatzCore.ActorIdentityExchange or nil
    if mod then return mod end
    local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorIdentityExchange")
    return type(loaded) == "table" and loaded or nil
end

local function knowledgeClient()
    return PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
end

local function formatRoleLabel(roleID)
    local ex = exchangeModule()
    if ex and type(ex.FormatRoleLabel) == "function" then
        local label = ex.FormatRoleLabel(roleID)
        if label and label ~= "" then return label end
    end
    local r = string.lower(tostring(roleID or ""))
    if r == "merchant" or r == "trader" or r == "merchant_trader" then return "Merchant" end
    if r == "guard" or r == "caravan_guard" then return "Guard" end
    return ""
end

local function firstNameFrom(value)
    local ex = exchangeModule()
    if ex and type(ex.FirstName) == "function" then
        return ex.FirstName(value)
    end
    local text = tostring(value or "")
    local first = string.match(text, "^(%S+)")
    return first or text
end

function Referral.GetKnowledge(actorID)
    local key = tostring(actorID or "")
    if key == "" then return nil end
    local client = knowledgeClient()
    if client and type(client.Get) == "function" then
        local ok, snap = pcall(client.Get, key)
        if ok and type(snap) == "table" then return snap end
    end
    return nil
end

-- Formats a strictly knowledge-gated label:
--   unknown name + unknown role -> "Stranger"
--   unknown name + known role   -> "Stranger | Guard"
--   known name   + unknown role -> "Bob"
--   known name   + known role   -> "Bob | Merchant"
function Referral.FormatPublicLabel(baseName, nameKnown, knowledge, options)
    options = type(options) == "table" and options or {}
    local includeRole = options.includeRole ~= false
    local display = (nameKnown and type(baseName) == "string" and baseName ~= "")
        and baseName
        or tostring(options.fallback or "Stranger")
    if includeRole and type(knowledge) == "table" and knowledge.roleKnown == true then
        local roleLabel = knowledge.knownRoleLabel
            or formatRoleLabel(knowledge.knownRoleID)
        if type(roleLabel) == "string" and roleLabel ~= "" then
            return display .. " | " .. roleLabel
        end
    end
    return display
end

local function applyLocalFacts(actorID, sourceActorID, facts, provider)
    local client = knowledgeClient()
    if not client or type(client.ApplySnapshot) ~= "function" then return false end
    local existing = Referral.GetKnowledge(actorID)
    local snap = {}
    if type(existing) == "table" then
        for k, v in pairs(existing) do snap[k] = v end
    end
    snap.actorID = tostring(actorID)
    snap.provider = snap.provider or provider or "DTAbstract"
    snap.state = snap.state or "unknown"
    if type(facts["identity.name"]) == "string" and facts["identity.name"] ~= "" then
        snap.nameKnown = true
        snap.knownName = facts["identity.name"]
        snap.state = "known"
    end
    local roleVal = facts["role.identity"]
    if type(roleVal) == "table" and roleVal.roleID and tostring(roleVal.roleID) ~= "" then
        snap.roleKnown = true
        snap.knownRoleID = string.lower(tostring(roleVal.roleID))
        snap.knownRoleLabel = roleVal.roleLabel or formatRoleLabel(snap.knownRoleID)
    end
    snap.revision = (tonumber(snap.revision) or 0) + 1
    pcall(client.ApplySnapshot, {
        actorID = tostring(actorID),
        sourceActorID = sourceActorID,
        knowledge = snap,
    })
    return true
end

function Referral.DiscloseOwnRole(context, knowledge, roleID, options)
    options = type(options) == "table" and options or {}
    local actorID = tostring(context and context.actorID or "")
    local rID = string.lower(tostring(roleID or context and context.traderRole or ""))
    if rID == "trader" or rID == "merchant_trader" then rID = "merchant" end
    if rID == "caravan_guard" then rID = "guard" end
    if rID == "" then return false end
    local rLabel = formatRoleLabel(rID)
    local provider = context and context.provider or "DTAbstract"
    local client = knowledgeClient()
    local dispatched = false
    if actorID ~= "" and client and type(client.RequestDisclosure) == "function" then
        local ok, accepted = pcall(client.RequestDisclosure, actorID, "occupation", {
            provider = provider,
            sourceActorID = context and context.sourceActorID,
            origin = "trader_conversation",
            suppressReply = options.suppressReply == true,
        })
        if ok and accepted == true then dispatched = true end
    end
    -- Mirror role immediately onto local knowledge & ActorKnowledgeClient so
    -- direct occupation disclosure updates UI/SquadStage/toasts right away,
    -- while the authoritative RequestDisclosure persists server-side.
    if type(knowledge) == "table" then
        knowledge.roleKnown = true
        knowledge.knownRoleID = rID
        knowledge.knownRoleLabel = rLabel
    end
    if type(context) == "table" then
        context.roleKnown = true
        context.knownRoleID = rID
        context.knownRoleLabel = rLabel
    end
    if actorID ~= "" then
        local current = Referral.GetKnowledge(actorID)
        if not dispatched or not (current and current.roleKnown == true) then
            applyLocalFacts(actorID, context and context.sourceActorID, {
                ["role.identity"] = { roleID = rID, roleLabel = rLabel },
            }, provider)
        end
    end
    return true, rID, rLabel
end

function Referral.SubmitThirdParty(sourceActorID, subjectActorID, facts, options)
    subjectActorID = tostring(subjectActorID or "")
    if subjectActorID == "" or type(facts) ~= "table" then return false end
    options = type(options) == "table" and options or {}
    local provider = options.provider or "DTAbstract"
    local client = knowledgeClient()
    local dispatched = false
    if client and type(client.SubmitReferral) == "function" then
        local ok, accepted = pcall(client.SubmitReferral, sourceActorID, subjectActorID, facts, {
            provider = provider,
            sourceType = options.sourceType or "referral",
            revealNameFromAuthority = options.revealNameFromAuthority == true,
        })
        if ok and accepted == true then dispatched = true end
    end
    -- Ensure immediate UI consistency in standalone/offline fallback when the
    -- Core server actor registry does not hold DTAbstract actors.
    local current = Referral.GetKnowledge(subjectActorID)
    local needsRole = type(facts["role.identity"]) == "table"
        and not (current and current.roleKnown == true)
    local needsName = type(facts["identity.name"]) == "string"
        and facts["identity.name"] ~= ""
        and not (current and current.nameKnown == true)
    if not dispatched or needsRole or needsName then
        applyLocalFacts(subjectActorID, subjectActorID, facts, provider)
    end
    return true
end

local PLACEHOLDER_MERCHANT_NAMES = {
    [""] = true,
    ["caravan"] = true,
    ["caravan trader"] = true,
    ["trader"] = true,
    ["merchant"] = true,
    ["unknown"] = true,
    ["unknown survivor"] = true,
    ["stranger"] = true,
}

local function sanitizeLeaderName(raw)
    local text = tostring(raw or "")
    text = string.match(text, "^%s*(.-)%s*$") or ""
    if PLACEHOLDER_MERCHANT_NAMES[string.lower(text)] then
        return ""
    end
    local first = firstNameFrom(text)
    if PLACEHOLDER_MERCHANT_NAMES[string.lower(tostring(first or ""))] then
        return ""
    end
    return first
end

function Referral.ResolveCanonicalLeaderName(record, resolveActorFn)
    local ca = type(record) == "table" and record.ca or {}
    local leaderID = tostring(ca.actorID or (record and record.l) or "")
    local proj = (leaderID ~= "" and type(resolveActorFn) == "function")
        and resolveActorFn(leaderID) or nil
    local c1 = proj and (proj.forename or proj.displayName or proj.name) or nil
    local c2 = ca and ca.displayName or nil
    local c3 = record and record.n or nil
    local clean1 = sanitizeLeaderName(c1)
    if clean1 ~= "" then return clean1, leaderID end
    local clean2 = sanitizeLeaderName(c2)
    if clean2 ~= "" then return clean2, leaderID end
    local clean3 = sanitizeLeaderName(c3)
    if clean3 ~= "" then return clean3, leaderID end
    return "", leaderID
end

function Referral.PerformGuardToMerchantReferral(context, record, activeActorID, options)
    options = type(options) == "table" and options or {}
    local ca = type(record) == "table" and record.ca or {}
    local leaderID = tostring(options.leaderID or ca.actorID or (record and record.l) or "")
    local relationship = options.relationship or (context and context.relationship)
    local provider = options.provider or (context and context.provider) or ca.provider or "DTAbstract"

    Referral.DiscloseOwnRole(context, context and context.knowledge, "guard", { suppressReply = true })

    local merchantName = options.merchantName
    if not merchantName or merchantName == "" then
        merchantName = Referral.ResolveCanonicalLeaderName(record, options.resolveActor)
    end
    local revealName = Lines.CanRevealReferredName(relationship)
        and type(merchantName) == "string"
        and merchantName ~= ""

    local facts = {
        ["role.identity"] = { roleID = "merchant", roleLabel = "Merchant" },
    }
    if revealName then
        facts["identity.name"] = merchantName
    end
    if leaderID ~= "" and leaderID ~= tostring(activeActorID or "") then
        Referral.SubmitThirdParty(activeActorID, leaderID, facts, {
            provider = provider,
            sourceType = "referral",
        })
        if type(context) == "table" and revealName then
            context.discoveredPeers = type(context.discoveredPeers) == "table" and context.discoveredPeers or {}
            local seen = false
            for i = 1, #context.discoveredPeers do
                if context.discoveredPeers[i].actorID == leaderID then seen = true; break end
            end
            if not seen then
                context.discoveredPeers[#context.discoveredPeers + 1] = {
                    actorID = leaderID,
                    name = merchantName,
                    fullName = merchantName,
                    roleID = "merchant",
                    roleLabel = "Merchant",
                    nameKnown = true,
                }
            end
        end
    end

    local text = Lines.GuardToMerchantReferral(
        relationship,
        merchantName,
        revealName,
        tostring(activeActorID or "") .. ":ref_merchant",
        options.mode or (context and context.mode)
    )
    return {
        text = text,
        referredActorID = leaderID ~= "" and leaderID or nil,
        referredName = revealName and merchantName or nil,
        referredNameKnown = revealName,
        referredRoleID = "merchant",
        referredRoleLabel = "Merchant",
    }
end

function Referral.PerformMerchantToGuardReferral(context, record, activeActorID, options)
    options = type(options) == "table" and options or {}
    local ca = type(record) == "table" and record.ca or {}
    local leaderID = tostring(ca.actorID or (record and record.l) or activeActorID or "")
    local relationship = options.relationship or (context and context.relationship)
    local provider = options.provider or (context and context.provider) or ca.provider or "DTAbstract"
    local roster = type(options.roster) == "table" and options.roster
        or (type(record) == "table" and type(record.m) == "table" and record.m)
        or {}
    local guardID = options.guardID
    if not guardID or guardID == "" then
        for i = 1, #roster do
            local key = tostring(roster[i] or "")
            if key ~= "" and key ~= leaderID and key ~= tostring(activeActorID or "") then
                guardID = key
                break
            end
        end
    end
    if not guardID or guardID == "" then
        return nil
    end

    Referral.DiscloseOwnRole(context, context and context.knowledge, "merchant", { suppressReply = true })

    -- Prefer server-authoritative PsychopatzSocialInquiry when live so client-side
    -- "Stranger" masking never suppresses real guard names, and populate
    -- `context.discoveredPeers` for follow-up peer inquiry chips.
    local coreInq = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.CoreSocialInquiry or nil
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    if coreInq and type(coreInq.Execute) == "function"
        and akClient and type(akClient.RequestSocialInquiry) == "function"
        and options.useLegacyFallback ~= true
    then
        local adapter = DTCommon and DTCommon.SocialInquiryAdapter or nil
        local built = adapter and type(adapter.BuildCaravanContext) == "function"
            and adapter.BuildCaravanContext(record, activeActorID, options.resolveActor) or nil
        local inqRoster = (built and built.peers) or roster
        local res = coreInq.Execute(context, "roster", {
            actorID = activeActorID,
            provider = provider,
            roster = inqRoster,
            relationship = relationship,
            suppressReply = true,
        })
        if type(res) == "table" and type(res.text) == "string" and res.text ~= "" then
            local firstPeer = type(res.peers) == "table" and res.peers[1] or nil
            return {
                text = res.text,
                referredActorID = (firstPeer and firstPeer.actorID) or guardID,
                referredName = firstPeer and firstPeer.name or nil,
                referredNameKnown = firstPeer ~= nil and firstPeer.name ~= nil,
                referredRoleID = (firstPeer and firstPeer.roleID) or "guard",
                referredRoleLabel = (firstPeer and firstPeer.roleLabel) or "Guard",
                peers = res.peers,
            }
        end
    end

    local proj = type(options.resolveActor) == "function" and options.resolveActor(guardID) or nil
    local rawGuardName = (proj and (proj.forename or proj.displayName or proj.name))
        or options.guardName or ""
    local loweredRaw = string.lower(tostring(rawGuardName))
    if loweredRaw == "unknown" or loweredRaw == "stranger" or loweredRaw == "unknown survivor" then
        rawGuardName = ""
    end
    local guardName = firstNameFrom(rawGuardName)
    local allowReveal = Lines.CanRevealReferredName(relationship)
    local revealName = allowReveal and guardName ~= ""

    local facts = {
        ["role.identity"] = { roleID = "guard", roleLabel = "Guard" },
    }
    if revealName then
        facts["identity.name"] = guardName
    end
    local speakerKnowledge = context and context.knowledge or nil
    if speakerKnowledge and type(speakerKnowledge.factionName) == "string"
        and speakerKnowledge.factionName ~= ""
    then
        facts["faction.identity"] = {
            factionID = tostring(speakerKnowledge.factionID or ""),
            factionName = speakerKnowledge.factionName,
        }
    end
    Referral.SubmitThirdParty(activeActorID, guardID, facts, {
        provider = provider,
        sourceType = "referral",
        revealNameFromAuthority = allowReveal and not revealName,
    })
    if type(context) == "table" and revealName then
        context.discoveredPeers = type(context.discoveredPeers) == "table" and context.discoveredPeers or {}
        local seen = false
        for i = 1, #context.discoveredPeers do
            if context.discoveredPeers[i].actorID == guardID then seen = true; break end
        end
        if not seen then
            context.discoveredPeers[#context.discoveredPeers + 1] = {
                actorID = guardID,
                name = guardName,
                fullName = guardName,
                roleID = "guard",
                roleLabel = "Guard",
                nameKnown = true,
            }
        end
    end
    return {
        text = Lines.MerchantToGuardReferral(
            relationship,
            guardName,
            revealName,
            tostring(activeActorID or "") .. ":ref_guard",
            options.mode or (context and context.mode)
        ),
        referredActorID = guardID,
        referredName = revealName and guardName or nil,
        referredNameKnown = revealName,
        referredRoleID = "guard",
        referredRoleLabel = "Guard",
    }
end

local function deterministicHash(value)
    local text = tostring(value or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return hash
end

local function worldHourBucket()
    if type(getGameTime) == "function" then
        local ok, gt = pcall(getGameTime)
        if ok and gt and type(gt.getWorldAgeHours) == "function" then
            local okH, hours = pcall(gt.getWorldAgeHours, gt)
            if okH and tonumber(hours) then
                return math.floor(tonumber(hours) / 2)
            end
        end
    end
    return 0
end

function Referral.PickRadioGuardPickup(traderID, leaderID, roster, options)
    options = type(options) == "table" and options or {}
    if tostring(options.mode or "") ~= "radio" then return nil end
    if options.allowRadioPickup == false then return nil end
    local lKey = tostring(leaderID or "")
    local guardID = nil
    for i = 1, #(roster or {}) do
        local key = tostring(roster[i] or "")
        if key ~= "" and key ~= lKey then
            guardID = key
            break
        end
    end
    if not guardID then return nil end
    if options.forceGuardPickup == true then
        return guardID
    end
    local roll
    if options.roll ~= nil then
        roll = tonumber(options.roll) or 99
    elseif options.timeBucket ~= nil then
        -- Deterministic override strictly for unit tests / reproducible scenarios.
        roll = deterministicHash(tostring(traderID or "") .. ":radio_pickup:" .. tostring(options.timeBucket)) % 100
    elseif type(ZombRand) == "function" then
        roll = ZombRand(100)
    elseif math and type(math.random) == "function" then
        roll = math.random(0, 99)
    else
        roll = deterministicHash(tostring(traderID or "") .. ":radio_pickup:" .. tostring(worldHourBucket())) % 100
    end
    local chance = tonumber(options.guardPickupChance) or 35
    if roll < chance then
        return guardID
    end
    return nil
end

function Referral.PerformRadioGuardPickup(context, record, guardID, leaderID, options)
    options = type(options) == "table" and options or {}
    local relationship = options.relationship or (context and context.relationship)
    local provider = options.provider or (context and context.provider) or "DTAbstract"

    Referral.DiscloseOwnRole(context, context and context.knowledge, "guard", { suppressReply = true })

    local merchantName = options.merchantName
    if not merchantName or merchantName == "" then
        merchantName = Referral.ResolveCanonicalLeaderName(record, options.resolveActor)
    end
    local revealName = Lines.CanRevealReferredName(relationship)
        and type(merchantName) == "string"
        and merchantName ~= ""

    local facts = {
        ["role.identity"] = { roleID = "merchant", roleLabel = "Merchant" },
    }
    if revealName then
        facts["identity.name"] = merchantName
    end
    if leaderID and tostring(leaderID) ~= "" and tostring(leaderID) ~= tostring(guardID or "") then
        Referral.SubmitThirdParty(guardID, leaderID, facts, {
            provider = provider,
            sourceType = "referral",
        })
    end
    local text = Lines.RadioGuardPickup(
        relationship,
        merchantName,
        revealName,
        tostring(guardID or "") .. ":radio_pickup"
    )
    return {
        text = text,
        referredActorID = leaderID and tostring(leaderID) or nil,
        referredName = revealName and merchantName or nil,
        referredNameKnown = revealName,
        referredRoleID = "merchant",
        referredRoleLabel = "Merchant",
    }
end

return Referral
