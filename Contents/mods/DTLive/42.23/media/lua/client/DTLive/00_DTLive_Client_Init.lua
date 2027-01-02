local PC_Util = require "PsychopatzCore/Collections/PC_Util"
if DTLive and DTLive.Enabled == false then return end

require "DTLive/DTLive_Context"
require "DTCommon/DTCommon_TraderPresentation"
require "DTCommon/DTCommon_TraderConversation"
require "DTLive/DTLive_Client"
require "DTLive/DTLive_DebugAdapter"

-- Project Hoomans owns the learned-identity adapter used by Core's shared
-- actor-map hover. DTLive may load before the Hoomans map composition root,
-- so make the one shared adapter available at the provider boundary too.
PC_Util.optionalRequire("PH/UI/Map/PH_MapCoreActorKnowledge")

if DTCommon and DTCommon.TraderConversation
    and type(DTCommon.TraderConversation.RegisterProviderTransport)
        == "function"
then
    DTCommon.TraderConversation.RegisterProviderTransport(
        "DTLive",
        function(traderID, entry, player, options)
            return DTLive.Client.RequestTraderConversation(
                traderID,
                options
            )
        end
    )
end

if DTCommon and DTCommon.TraderConversation
    and type(DTCommon.TraderConversation.RegisterExternalOpener)
        == "function"
then
    local openers = PC_Util.optionalRequire(
        "PH/Conversation/PH_ConversationOpeners"
    )
    if openers ~= nil then
        DTCommon.TraderConversation.RegisterExternalOpener(openers)
    end
end
