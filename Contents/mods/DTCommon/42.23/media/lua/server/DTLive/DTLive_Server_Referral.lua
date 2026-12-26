if DTLive and DTLive.Enabled == false then return end
-- Caravan referral discovery handlers for DTLive.Server.
-- Kahlua2-safe Lua 5.1.
DTLive = DTLive or {}
local I = DTLive.Internal or {}

local MAX_REFERRAL_REQUESTS = 64
local ReferralRequests = {}

local function claimReferral(player, requestID)
    local key = I.playerKey(player) .. ":" .. tostring(requestID)
    if ReferralRequests[key] then return false end
    local count = 0
    for _ in pairs(ReferralRequests) do count = count + 1 end
    if count >= MAX_REFERRAL_REQUESTS then ReferralRequests = {} end
    ReferralRequests[key] = true
    return true
end

local function findCaravanForMember(memberNPCID, requestedTraderID)
    local service = I.getService()
    local selectedTraderID
    local selectedRecord
    local selectedLeaderID
    local otherTraderID
    if not service or type(service.ForEach) ~= "function" then
        return nil, nil, nil, "trader_service_unavailable"
    end
    service.ForEach(function(traderID, record)
        if selectedRecord or type(record) ~= "table" then return end
        local members = type(record.m) == "table" and record.m or {}
        local isMember = tostring(record.p or record.l or "")
            == tostring(memberNPCID)
        if not isMember then
            for index = 1, #members do
                if tostring(members[index]) == tostring(memberNPCID) then
                    isMember = true
                    break
                end
            end
        end
        if isMember then
            if not requestedTraderID
                or tostring(traderID) == tostring(requestedTraderID)
            then
                selectedTraderID = tostring(traderID)
                selectedRecord = record
                selectedLeaderID = tostring(record.p or record.l or "")
            else
                otherTraderID = tostring(traderID)
            end
        end
    end)
    if selectedRecord then
        return selectedTraderID, selectedRecord, selectedLeaderID
    end
    if otherTraderID then return nil, nil, nil, "trader_mismatch" end
    return nil, nil, nil, "caravan_member_not_found"
end

local function npcDisplayName(npcID)
    local caravan = DTLive and DTLive.Caravan or nil
    local name
    if caravan and type(caravan.ResolveNPCName) == "function" then
        name = caravan.ResolveNPCName(npcID)
    else
        local record = PNC and PNC.Registry and PNC.Registry.Get
            and PNC.Registry.Get(npcID) or nil
        local identity = PNC and PNC.Identity or nil
        local summary = identity
            and type(identity.GetCharacterSummary) == "function"
            and identity.GetCharacterSummary(record) or nil
        name = summary and summary.displayName
            or record and record.identity and record.identity.displayName
            or record and (record.displayName or record.name)
    end
    name = tostring(name or "")
    return name ~= "" and name or tostring(npcID or "the caravan trader")
end

local function discoverMerchantKnowledge(
    player, guardNPCID, merchantNPCID, requestID, choiceID,
    conversationToken
)
    local api = PNC and PNC.NPCKnowledgeAPI or nil
    if not api or type(api.DiscloseRelatedForPlayer) ~= "function" then
        return false, "related_knowledge_api_unavailable"
    end
    local result, reason = api.DiscloseRelatedForPlayer(
        player,
        guardNPCID,
        merchantNPCID,
        {
            topicID = "identity_name",
            requestID = requestID,
            conversationRequestID = requestID,
            requiredChoiceID = choiceID,
            conversationToken = conversationToken,
            origin = "conversation",
            worldAgeHours = I.worldAge(),
        }
    )
    if not result then return false, reason or "knowledge_discovery_failed" end
    if result.snapshot and PNC.Network
        and type(PNC.Network.SendNPCKnowledge) == "function"
    then
        PNC.Network.SendNPCKnowledge(
            player,
            result.snapshot,
            "dynamic_trading:caravan_referral"
        )
    end
    local learned = #(result.revealed or {}) > 0
    return learned, learned and "learned" or "already_known"
end

function I.handleTraderReferral(player, args)
    local requestID = I.safeID(args and args.requestID, 160)
    local guardNPCID = I.safeID(args and args.guardNPCID)
    local conversationToken = I.safeID(args and args.conversationToken, 256)
    local requestedTraderID = I.safeID(args and args.traderID)
    local choiceID = I.safeID(args and args.choiceID)
    if not requestID or not guardNPCID or not conversationToken
        or choiceID ~= "trader_referral"
    then
        I.send(player, "TraderReferral", {
            accepted = false,
            guardNPCID = guardNPCID,
            reason = choiceID and "invalid_referral_choice"
                or "invalid_referral_request",
        })
        return true
    end
    if not claimReferral(player, requestID) then return true end
    local traderID, record, merchantNPCID, reason = findCaravanForMember(
        guardNPCID, requestedTraderID)
    if not record then
        I.log("WARN", "conversation_referral_rejected guard=" .. guardNPCID
            .. " request=" .. requestID .. " reason=" .. tostring(reason))
        I.send(player, "TraderReferral", {
            accepted = false, guardNPCID = guardNPCID, reason = reason,
        })
        return true
    end
    if tostring(merchantNPCID) == tostring(guardNPCID) then
        reason = "merchant_has_no_referral"
        I.send(player, "TraderReferral", {
            accepted = false, guardNPCID = guardNPCID, reason = reason,
        })
        return true
    end
    local learned, knowledgeReason = discoverMerchantKnowledge(
        player,
        guardNPCID,
        merchantNPCID,
        requestID,
        choiceID,
        conversationToken
    )
    if knowledgeReason ~= "learned" and knowledgeReason ~= "already_known" then
        I.log("WARN", "conversation_referral_rejected guard=" .. guardNPCID
            .. " request=" .. requestID .. " reason="
            .. tostring(knowledgeReason)
            .. " knowledgeReason=" .. tostring(knowledgeReason))
        I.send(player, "TraderReferral", {
            accepted = false,
            guardNPCID = guardNPCID,
            reason = knowledgeReason,
        })
        return true
    end
    local merchantName = npcDisplayName(merchantNPCID)
    I.log("INFO", "conversation_referral_validated guard=" .. guardNPCID
        .. " trader=" .. tostring(traderID)
        .. " merchant=" .. tostring(merchantNPCID)
        .. " name=" .. merchantName
        .. " knowledge=" .. tostring(learned == true)
        .. " knowledgeReason=" .. tostring(knowledgeReason)
        .. " api=DiscloseRelatedForPlayer")
    I.send(player, "TraderReferral", {
        accepted = true,
        requestID = requestID,
        guardNPCID = guardNPCID,
        traderID = traderID,
        merchantNPCID = merchantNPCID,
        merchantName = merchantName,
        knowledgeLearned = learned == true,
        knowledgeReason = knowledgeReason,
    })
    return true
end

return I
