-- Thin delegating entrypoint over canonical common/ MarketProfileRegistry.
local Profiles = require "DTCommon/Registries/MarketProfileRegistry"
require "DTCommon/Definitions/MarketProfiles/CoreProfiles"
return Profiles
