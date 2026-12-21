-- Loads all canonical build-agnostic common/ registries and their built-in
-- self-registering definition packs. Safe and idempotent in both live PZ
-- (where PZ auto-discovers shared/ files) and headless Lua tests.

require "DTCommon/Registries/MarketProfileRegistry"
require "DTCommon/Definitions/MarketProfiles/CoreProfiles"

require "DTCommon/Registries/SpecialtyRegistry"
require "DTCommon/Definitions/Specialties/SurvivalSpecialties"
require "DTCommon/Definitions/Specialties/GearSpecialties"
require "DTCommon/Definitions/Specialties/TradeSpecialties"

require "DTCommon/Registries/MarketEventRegistry"
require "DTCommon/Definitions/MarketEvents/ItemGlut"
require "DTCommon/Definitions/MarketEvents/ItemShortage"
require "DTCommon/Definitions/MarketEvents/CategoryShortage"
require "DTCommon/Definitions/MarketEvents/CategorySurplus"
require "DTCommon/Definitions/MarketEvents/TradeWindfall"

require "DTCommon/Registries/FluidCommerceRegistry"
require "DTCommon/Definitions/Fluids/CoreFluids"

return {
    MarketProfiles = DTCommon.MarketProfiles,
    TraderSpecialties = DTCommon.TraderSpecialties,
    MarketEventRegistry = DTCommon.MarketEventRegistry,
    FluidCommerceRegistry = DTCommon.FluidCommerceRegistry,
}
