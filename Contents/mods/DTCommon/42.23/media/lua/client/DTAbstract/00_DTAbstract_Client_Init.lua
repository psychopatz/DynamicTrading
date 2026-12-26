if DTAbstract and DTAbstract.Enabled == false then return end

require "DTCommon/00_DTCommon_Client_Init"

if PsychopatzCore and PsychopatzCore.Require then
    PsychopatzCore.Require("core.radio_os", "DTAbstract")
end
require "DTAbstract/UI/DTA_RadioOSPreview"
require "DTAbstract/DTAbstract_Client"
require "DTAbstract/DTAbstract_WorldMap"
require "DTAbstract/DTAbstract_NearbyDiscovery"
require "DTAbstract/UI/DTAbstract_DebugHub"
