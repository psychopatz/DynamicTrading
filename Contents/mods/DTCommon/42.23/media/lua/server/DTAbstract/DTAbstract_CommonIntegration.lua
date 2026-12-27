if DTAbstract and DTAbstract.Enabled == false then return end
-- Registers DTAbstract's provider-neutral physical contact authorization.
-- DTCommon owns the access gate; this adapter supplies only the canonical
-- Core position proof for a nearby bodyless trader.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

DTAbstract = DTAbstract or {}

local Integrations = DTCommon and DTCommon.Integrations
    or require "DTCommon/DTCommon_IntegrationRegistry"
local Provider = DTAbstract.TraderWorldProvider
    or require "DTAbstract/DTAbstract_TraderWorldProvider"

local function matches(record)
    local ca = record and record.ca or nil
    return tostring(ca and ca.provider or "") == "DTAbstract"
end

local function coordinate(value, method)
    if value and type(value[method]) == "function" then
        local ok, result = pcall(value[method], value)
        if ok and tonumber(result) ~= nil then
            return tonumber(result)
        end
    end
    local field = method == "getX" and "x" or "y"
    if type(value) == "table" and tonumber(value[field]) ~= nil then
        return tonumber(value[field])
    end
    return nil
end

local function validateAccess(player, record, mode)
    local m = tostring(mode or "")
    if m == "radio" then
        return true
    end
    if m ~= "nearby" and m ~= "in_person" and m ~= "physical" and m ~= "trade" then
        return false, "merchant_not_present"
    end
    if not player or type(Provider.getPosition) ~= "function" then
        return false, "merchant_position_unavailable"
    end

    local position, positionReason = Provider.getPosition(
        nil,
        record
    )
    if not position then
        return false, positionReason or "merchant_position_unavailable"
    end

    local px = coordinate(player, "getX")
    local py = coordinate(player, "getY")
    local nx = tonumber(position.x)
    local ny = tonumber(position.y)
    if not px or not py or not nx or not ny then
        return false, "merchant_position_unavailable"
    end

    local radius = tonumber(Provider.NEARBY_TALK_RADIUS)
        or (DTCommon and tonumber(DTCommon.NEARBY_EXIT_RADIUS))
        or 50
    local coreDist = PsychopatzCore and PsychopatzCore.Distance or nil
    if coreDist and type(coreDist.WithinRadius) == "function" then
        if coreDist.WithinRadius(px, py, nx, ny, radius) then
            return true
        end
        return false, "access_denied"
    end
    local dx = px - nx
    local dy = py - ny
    if dx * dx + dy * dy <= radius * radius then
        return true
    end
    return false, "access_denied"
end

local function getCapacity(record, store)
    local cap = rawget(DTCommon, "TraderCapacity")
        or require "DTCommon/DTCommon_TraderCapacity"
    local usedWeight = cap.ResolveUsedWeight(store)
    local maxWeight = cap.ResolveMaxWeight(record, store)
    return usedWeight, maxWeight
end

Integrations.RegisterTraderAdapter("DTAbstract", {
    priority = 100,
    matches = matches,
    validateAccess = validateAccess,
    getCapacity = getCapacity,
})

return DTAbstract
