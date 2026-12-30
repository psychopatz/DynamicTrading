if DTLive and DTLive.Enabled == false then return end
DTLive = DTLive or {}
DTLive.Conversation = DTLive.Conversation or {}

local Integration = DTLive.Conversation

local CATEGORY_ID = "dtlive:caravan_referral"
local GUARD_ROLE = "guard"
local MERCHANT_ROLE = "trader"

Integration.CATEGORY_ID = CATEGORY_ID
Integration.REFERRAL_CHOICE_ID = "trader_referral"

local function sameID(left, right)
    return tostring(left or "") ~= ""
        and tostring(left) == tostring(right)
end

local function recordRole(record, npcID)
    local ca = record and record.ca or nil
    local leaderID = record and (record.p or record.l) or nil
    local members = record and record.m or nil
    local memberIDs = record and record.memberIDs or nil
    local index
    local memberID

    if ca and sameID(ca.actorID, npcID) then
        return MERCHANT_ROLE
    end
    if sameID(leaderID, npcID) then return MERCHANT_ROLE end

    for index = 1, #(type(members) == "table" and members or {}) do
        memberID = members[index]
        if sameID(memberID, npcID) then return GUARD_ROLE end
    end
    for memberID, _ in pairs(
        type(memberIDs) == "table" and memberIDs or {}
    ) do
        if sameID(memberID, npcID) then return GUARD_ROLE end
    end
    return nil
end

local function roleFromService(npcID)
    local service = DTCommon and DTCommon.TraderService or nil
    local result
    if not service or type(service.ForEach) ~= "function" then
        return nil
    end
    service.ForEach(function(_, record)
        if not result then result = recordRole(record, npcID) end
    end)
    return result
end

local function roleFromAffiliation(npcID)
    local factions = PNC and PNC.Factions or nil
    if not factions
        or type(factions.GetNPCAffiliation) ~= "function"
    then
        return nil
    end
    local affiliation = factions.GetNPCAffiliation(npcID)
    local role = affiliation
        and tostring(affiliation.role or "") or ""
    if role == MERCHANT_ROLE or role == GUARD_ROLE then
        return role
    end
    return nil
end

local function isColonistNPC(npcID)
    npcID = tostring(npcID or "")
    if npcID == "" then return false end
    local registry = PNC and PNC.Registry or nil
    local rec = registry and type(registry.Get) == "function"
        and registry.Get(npcID) or nil
    if type(rec) == "table" then
        if rec.recruited == true or rec.colonyOwned == true then return true end
        local verifier = PNC and PNC.Identity and PNC.Identity.Verifier or nil
        if verifier and type(verifier.IsColonyOwnedNPC) == "function"
            and verifier.IsColonyOwnedNPC(rec) == true
        then
            return true
        end
    end
    return false
end

function Integration.RoleForNPC(npcID)
    if isColonistNPC(npcID) then return nil end
    local role = roleFromAffiliation(npcID)
    if role then return role end

    local client = DTLive.Client
    if client
        and type(client.GetConversationTraderID) == "function"
    then
        local traderID = client.GetConversationTraderID(npcID)
        local leaderID = traderID
            and type(client.GetTraderLeaderID) == "function"
            and client.GetTraderLeaderID(traderID)
            or nil
        if traderID and sameID(leaderID, npcID) then
            return MERCHANT_ROLE
        end
        if traderID then return GUARD_ROLE end
    end

    return roleFromService(npcID)
end

-- Trader/guard conversations run through Core's unified ConversationHost +
-- DTCommon_TraderConversation (no TextCatalog category/block bridge).
function Integration.Register()
    Integration._registered = true
    return true, "unified_host"
end

Integration.Register()

return Integration
