require "DTCommon/00_DTCommon_Init"
DTLive = DTLive or {}
DTLive.VERSION = 1
DTLive.MOD_ID = "DTLive"

local Activation = DTCommon and DTCommon.ModActivationPolicy
    or require "DTCommon/DTCommon_ModActivationPolicy"
local hasProjectHoomans = Activation.IsActive("ProjectHoomans") or (PNC ~= nil)
if not hasProjectHoomans then
    DTLive.Enabled = false
    DTLive.ActivationReason = "project_hoomans_not_active"
    return DTLive
end
local enabled = Activation.Apply(DTLive, DTLive.MOD_ID)
if enabled ~= true then
    return DTLive
end

DTLive.SPAWN_COMMAND = "SpawnTrader"

-- Conversation definitions and the shared eligibility provider are loaded
-- after Project Hoomans so both client menu composition and server authority
-- use the same caravan-role contract.
require "DTLive/DTLive_Conversation"
require "DTLive/DTLive_CoreProvider"
require "DTLive/DTLive_WorldEventProjection"

if DTCommon and DTCommon.TraderProviders
    and type(DTCommon.TraderProviders.Register) == "function"
then
    DTCommon.TraderProviders.Register("DTLive", {
        kind = "physical",
        priority = 200,
    })
end

if DTCommon and DTCommon.PlacePresentation and type(DTCommon.PlacePresentation.RegisterResolver) == "function" then
    DTCommon.PlacePresentation.RegisterResolver("hoomans_community", function(placeID)
        if not placeID then return nil end
        local Communities = PNC and PNC.Communities
        if Communities and type(Communities.Get) == "function" then
            local community = Communities.Get(placeID)
            if community and type(community.name) == "string" and community.name ~= "" then
                return community.name
            end
        end
        return nil
    end, 100)
end

return DTLive
