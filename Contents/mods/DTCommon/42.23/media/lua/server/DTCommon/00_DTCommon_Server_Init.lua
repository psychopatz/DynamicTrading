require "DTCommon/DTCommon_CoreSettlementDirectoryProvider"
require "DTCommon/DTCommon_TraderWorldRuntime"
require "DTCommon/DTCommon_TraderRepresentationRuntime"
require "DTCommon/DTCommon_Server"

if DTCommon and DTCommon.TraderGifts
    and type(DTCommon.TraderGifts.EnsureCoreGiftHandlerRegistered) == "function"
then
    DTCommon.TraderGifts.EnsureCoreGiftHandlerRegistered(true)
end
