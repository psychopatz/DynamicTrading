-- Thin delegating entrypoint over canonical common/ SpecialtyRegistry.
local Specialties = require "DTCommon/Registries/SpecialtyRegistry"
require "DTCommon/Definitions/Specialties/SurvivalSpecialties"
require "DTCommon/Definitions/Specialties/GearSpecialties"
require "DTCommon/Definitions/Specialties/TradeSpecialties"
return Specialties
