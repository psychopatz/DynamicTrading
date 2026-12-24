-- Physical Hoomans trader adapter for the Core Radio OS.
-- DTCommon.TraderContacts owns common enumeration/paging/market/actions;
-- this adapter contributes only physical eligibility and presentation details.

local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table"
    or type(OS.RegisterContactProvider) ~= "function"
then
    return nil
end

DTLive = DTLive or {}
local Contacts = DTCommon and DTCommon.TraderContacts
    or require "DTCommon/DTCommon_TraderContacts"

local PROVIDER_ID = "dynamictrading:physical_traders"
local MAX_DISTANCE_SQUARED = 36

local function player()
    return getSpecificPlayer and getSpecificPlayer(0) or nil
end

local function coordinate(object, method)
    if not object or type(object[method]) ~= "function" then return nil end
    local ok, value = pcall(object[method], object)
    return ok and tonumber(value) or nil
end

local function registryRecord(npcID)
    local registry = PNC and PNC.Registry or nil
    if not registry or type(registry.Get) ~= "function" then return nil end
    local ok, record = pcall(registry.Get, npcID)
    return ok and record or nil
end

local function liveBody(npcID)
    local registry = PNC and PNC.Registry or nil
    if not registry or type(registry.GetLiveZombie) ~= "function" then
        return nil
    end
    local ok, body = pcall(registry.GetLiveZombie, npcID)
    if not ok or not body then return nil end
    if type(body.isDead) == "function" then
        local deadOK, dead = pcall(body.isDead, body)
        if not deadOK or dead == true then return nil end
    end
    return body
end

local function nearby(body, current)
    local px, py = coordinate(current, "getX"), coordinate(current, "getY")
    local nx, ny = coordinate(body, "getX"), coordinate(body, "getY")
    if not px or not py or not nx or not ny then return false end
    return (px - nx) * (px - nx) + (py - ny) * (py - ny)
        <= MAX_DISTANCE_SQUARED
end

local function affiliation(npcID)
    local factions = PNC and PNC.Factions or nil
    if not factions or type(factions.GetNPCAffiliation) ~= "function" then
        return nil
    end
    local ok, value = pcall(factions.GetNPCAffiliation, npcID)
    return ok and type(value) == "table" and value or nil
end

local function displayName(record, npcID)
    local caravan = DTLive.Caravan
    local identity = PNC and PNC.Identity or nil
    local npcRecord = registryRecord(npcID)
    local name
    if caravan and type(caravan.ResolveTraderDisplayName) == "function" then
        local ok, value = pcall(caravan.ResolveTraderDisplayName, record)
        name = ok and value or nil
    end
    if not name and identity
        and type(identity.GetCharacterSummary) == "function"
    then
        local ok, summary = pcall(
            identity.GetCharacterSummary, npcRecord)
        name = ok and summary and summary.displayName or nil
    end
    name = name or npcRecord and npcRecord.identity
        and npcRecord.identity.displayName
    name = name or npcRecord and (npcRecord.displayName or npcRecord.name)
    name = tostring(name or record.n or npcID)
    return name ~= "" and name or npcID
end

local function portraitDescriptor(npcID)
    local shared = PNC and PNC.CharacterWindowShared or nil
    local record = registryRecord(npcID)
    if not shared or type(shared.BuildPortraitSpec) ~= "function"
        or type(record) ~= "table"
    then
        return nil
    end
    local ok, descriptor = pcall(
        shared.BuildPortraitSpec, npcID, record, nil)
    return ok and type(descriptor) == "table" and descriptor or nil
end

local REMOTE_PROVIDER_ID = "dynamictrading:live_remote_traders"

local remoteSpec = {
    talkActionID = "dynamictrading:talk",
    talkMode = "radio",
    capabilities = { remote = true, talk = true },
    eligible = function(_, record)
        if type(record) ~= "table" then return false end
        local st = tostring(record.s or DTCommon.STATUS_READY)
        local ca = type(record.ca) == "table" and record.ca or nil
        if st == tostring(DTCommon.STATUS_RETIRED or "RETIRED")
            or (ca and (tostring(ca.lifecycleState or "") == "retired"
                or tostring(ca.availabilityReason or "") == "actor_retired"))
        then
            return false
        end
        local npcID = record.p or record.l or (ca and ca.actorID)
        npcID = npcID and tostring(npcID) or ""
        if npcID == "" then return false end
        local body = liveBody(npcID)
        local current = player()
        -- Nearby physical traders are already listed by physical_traders;
        -- remote_traders lists abstract, away, or distant DTLive caravans for radio hailing.
        if tonumber(record.a) ~= 1 and body and current and nearby(body, current) then
            return false
        end
        return true, {
            title = displayName(record, npcID),
            capabilities = {
                npcID = npcID,
                actorID = (ca and ca.actorID) or npcID,
            },
        }
    end,
}

local remoteDefinition = {
    id = REMOTE_PROVIDER_ID,
    ownerModID = "DTLive",
    order = 28,
    isAvailable = function(context)
        return context and context.active == true
    end,
    list = function(context, page)
        return Contacts.List(remoteSpec, context, page)
    end,
    invoke = function(context, contactID, actionID)
        if tostring(actionID or "") ~= tostring(remoteSpec.talkActionID) then
            return false, "action_unsupported"
        end
        local row = Contacts.Find(remoteSpec, contactID, context)
        if not row then return false, "trader_unavailable" end
        local caps = row.capabilities or {}
        local npcID = caps.npcID or caps.actorID
        local actorID = caps.actorID or npcID
        local current = player()
        if not npcID or not current
            or not DTLive.Client
            or type(DTLive.Client.RequestTraderConversation) ~= "function"
        then
            return false, "hoomans_conversation_unavailable"
        end
        local freqKhz = DTCommon and DTCommon.RadioOS
            and type(DTCommon.RadioOS.GetFrequencyKhz) == "function"
            and DTCommon.RadioOS.GetFrequencyKhz(contactID) or nil
        return DTLive.Client.RequestTraderConversation(contactID, {
            mode = "radio",
            actorID = actorID,
            npcID = npcID,
            displayName = row.title,
            channelFreqKhz = freqKhz,
        })
    end,
}

if OS.UnregisterContactProvider then
    OS.UnregisterContactProvider(REMOTE_PROVIDER_ID)
end
OS.RegisterContactProvider(remoteDefinition)

local spec = {
    tradeActionID = "dynamictrading:physical_trade",
    talkActionID = "dynamictrading:physical_talk",
    talkMode = "physical",
    capabilities = { physical = true, talk = true },
    eligible = function(_, record)
        if type(record) ~= "table"
            or tonumber(record.a) == 1
            or tostring(record.s or DTCommon.STATUS_READY)
                ~= tostring(DTCommon.STATUS_READY)
        then
            return false
        end
        local npcID = record.p or record.l
        npcID = npcID and tostring(npcID) or ""
        if npcID == "" then return false end
        local body = liveBody(npcID)
        local current = player()
        if not body or not current or not nearby(body, current) then
            return false
        end
        local aff = affiliation(npcID)
        if not aff or tostring(aff.role or "") ~= "trader" then
            return false
        end
        if record.g and aff.factionID
            and tostring(record.g) ~= tostring(aff.factionID)
        then
            return false
        end
        return true, {
            title = displayName(record, npcID),
            portraitDescriptor = portraitDescriptor(npcID),
            capabilities = { npcID = npcID },
        }
    end,
}

local definition = {
    id = PROVIDER_ID,
    ownerModID = "DTLive",
    order = 25,
    isAvailable = function(context)
        return context and context.active == true
    end,
    list = function(context, page)
        return Contacts.List(spec, context, page)
    end,
    invoke = function(context, contactID, actionID, snapshot)
        if tostring(actionID or "")
            == tostring(spec.talkActionID)
        then
            local row = Contacts.Find(
                spec,
                contactID,
                context
            )
            if not row then
                return false, "trader_unavailable"
            end
            local npcID = row.capabilities
                and row.capabilities.npcID
            local body = npcID and liveBody(npcID) or nil
            local record = npcID and registryRecord(npcID) or nil
            local current = player()
            if not npcID or not body or not record or not current
                or not DTLive.Client
                or type(DTLive.Client.RequestTraderConversation)
                    ~= "function"
            then
                return false, "hoomans_conversation_unavailable"
            end
            return DTLive.Client.RequestTraderConversation(
                contactID,
                {
                    mode = "physical",
                    npcID = npcID,
                    displayName = displayName(record, npcID),
                }
            )
        end
        return Contacts.Invoke(
            spec, context, contactID, actionID, snapshot)
    end,
}

if OS.UnregisterContactProvider then
    OS.UnregisterContactProvider(PROVIDER_ID)
end
OS.RegisterContactProvider(definition)

return definition
