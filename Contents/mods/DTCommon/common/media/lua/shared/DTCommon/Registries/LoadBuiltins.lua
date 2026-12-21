-- Loads all canonical build-agnostic common/ registries and their built-in
-- self-registering definition packs. Safe and idempotent in both live PZ
-- (where PZ auto-discovers shared/ files) and headless Lua tests.

require "PsychopatzCore/Definitions/Archetypes/LoadBuiltins"

require "DTCommon/Registries/MarketProfileRegistry"
require "DTCommon/Definitions/MarketProfiles/CoreProfiles"

require "DTCommon/Registries/TraderArchetypeRegistry"
require "DTCommon/Definitions/TraderArchetypes/FieldMedic"
require "DTCommon/Definitions/TraderArchetypes/Provisioner"
require "DTCommon/Definitions/TraderArchetypes/ArmsDealer"
require "DTCommon/Definitions/TraderArchetypes/Quartermaster"
require "DTCommon/Definitions/TraderArchetypes/Mechanic"
require "DTCommon/Definitions/TraderArchetypes/Builder"
require "DTCommon/Definitions/TraderArchetypes/Outfitter"
require "DTCommon/Definitions/TraderArchetypes/Tech"
require "DTCommon/Definitions/TraderArchetypes/Scavenger"
require "DTCommon/Definitions/TraderArchetypes/GeneralMerchant"
require "DTCommon/Definitions/TraderArchetypes/Drifter"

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
    TraderArchetypes = DTCommon.TraderArchetypes,
    MarketEventRegistry = DTCommon.MarketEventRegistry,
    FluidCommerceRegistry = DTCommon.FluidCommerceRegistry,
}
