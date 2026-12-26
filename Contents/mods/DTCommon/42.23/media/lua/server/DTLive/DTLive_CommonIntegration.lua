if DTLive and DTLive.Enabled == false then return end
-- Registers Hoomans-specific physical trader capabilities behind DTCommon's
-- adopter-agnostic integration seam.

DTLive = DTLive or {}

local Integrations = DTCommon and DTCommon.Integrations
    or require "DTCommon/DTCommon_IntegrationRegistry"

local function matches(record)
    if type(record) ~= "table" then return false end
    local ca = record.ca or {}
    if tostring(ca.provider or "") == "DTLive" then
        return true
    end
    return record.g ~= nil
        and tostring(record.g) ~= ""
        and (record.p ~= nil or record.l ~= nil)
end

local function resolveBody(record)
    local npcID = record and (record.p or record.l) or nil
    local registry = PNC and PNC.Registry or nil
    if not npcID or not registry then return nil end
    if type(registry.GetLiveZombie) == "function" then
        local ok, body = pcall(registry.GetLiveZombie, npcID)
        if ok and body then return body end
    end
    if type(registry.Get) == "function" then
        local ok, value = pcall(registry.Get, npcID)
        if ok then return value end
    end
    return nil
end

Integrations.RegisterTraderAdapter("DTLive", {
    priority = 200,
    matches = matches,
    getCapacity = function(record, store)
        local caravan = DTLive.Caravan
        if not caravan or type(caravan.GetCapacity) ~= "function" then
            return nil
        end
        return caravan.GetCapacity(record, store)
    end,
    displayName = function(record)
        local caravan = DTLive.Caravan
        if not caravan
            or type(caravan.ResolveTraderDisplayName) ~= "function"
        then
            return nil
        end
        return caravan.ResolveTraderDisplayName(record)
    end,
    resolveBody = resolveBody,
    validateAccess = function(player, record, mode, requestedNPCID)
        if type(DTLive.ValidateTraderAccess) ~= "function" then
            return false, "physical_access_unavailable"
        end
        return DTLive.ValidateTraderAccess(
            player, record, mode, requestedNPCID)
    end,
})

return DTLive
