-- Read-only settlement geography adapter backed by the canonical Core
-- SurvivorWorld. DTCommon owns market/economy state, never settlement identity.

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then
    return
end

DTCommon = DTCommon or {}
DTCommon.CoreSettlementDirectoryProvider =
    DTCommon.CoreSettlementDirectoryProvider or {}

local Provider = DTCommon.CoreSettlementDirectoryProvider
local Directory = DTCommon.SettlementDirectory
    or require "DTCommon/DTCommon_SettlementDirectory"
local SurvivorWorld = require
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorld"

local function descriptor(community)
    if type(community) ~= "table" then return nil end
    local id = tostring(
        community.id or community.communityID or ""
    )
    local home = community.home
    if id == "" or type(home) ~= "table"
        or tonumber(home.x) == nil
        or tonumber(home.y) == nil
    then
        return nil
    end
    local regionID = community.regionID or community.regionId or community.region
    if regionID ~= nil and tostring(regionID) ~= "" then
        regionID = tostring(regionID)
    else
        regionID = nil
    end
    return {
        settlementID = id,
        name = tostring(community.name or id),
        position = {
            x = tonumber(home.x),
            y = tonumber(home.y),
            z = tonumber(home.z) or 0,
        },
        provider = "PsychopatzCore",
        profileID = tostring(
            community.profile or "survivor_world"
        ),
        regionID = regionID,
        enabled = community.status == nil
            or community.status == "active",
    }
end

function Provider.Registry()
    return SurvivorWorld.GetRuntimeRegistry()
end

function Provider.Get(settlementID)
    local registry = Provider.Registry()
    if not registry then return nil end
    return descriptor(
        registry:GetCommunity(tostring(settlementID or ""))
    )
end

function Provider.List()
    local output = {}
    local registry = Provider.Registry()
    if not registry then return output end
    for _, community in ipairs(
        registry:ListCommunities() or {}
    ) do
        local item = descriptor(community)
        if item and item.enabled ~= false then
            output[#output + 1] = item
        end
    end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    local cmp = function(left, right)
        return left.settlementID < right.settlementID
    end
    if type(sorter) == "function" then
        sorter(output, cmp)
    else
        for i = 2, #output do
            local item = output[i]
            local j = i - 1
            while j >= 1 and cmp(item, output[j]) do
                output[j + 1] = output[j]
                j = j - 1
            end
            output[j + 1] = item
        end
    end
    return output
end

Directory.RegisterProvider("PsychopatzCore", Provider)

return Provider
