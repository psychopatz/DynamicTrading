DTCommon = DTCommon or {}

if PsychopatzCore and PsychopatzCore.RequirePack then
    PsychopatzCore.RequirePack("pack.trading_common", "DTCommon")
else
    require "PsychopatzCore/Inventory/PsychopatzInventory"
end
require "DTCommon/DTCommon_Translation"
require "DTCommon/DTCommon_Constants"
require "DTCommon/DTCommon_Config"
require "DTCommon/Registries/MarketProfileRegistry"
require "DTCommon/Registries/TraderArchetypeRegistry"
require "DTCommon/Registries/MarketEventRegistry"
require "DTCommon/Registries/FluidCommerceRegistry"
require "DTCommon/DTCommon_ModActivationPolicy"
require "DTCommon/DTCommon_TraderFactionProfile"
pcall(require, "DTCommon/Definitions/Population/CaravanEntry")
local TradingFactionNames = require "DTCommon/Definitions/Factions/Trader"
DTCommon.TradingFactionNames = TradingFactionNames
local okProfiles, coreProfiles = pcall(
    require,
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzSurvivorWorldGenerationProfiles"
)
if okProfiles and type(coreProfiles) == "table"
    and type(coreProfiles.RegisterNamePool) == "function"
then
    coreProfiles.RegisterNamePool(
        TradingFactionNames.id or DTCommon.TRADER_PROFILE_ID or "DT.trader",
        TradingFactionNames
    )
end
require "DTCommon/DTCommon_MarketSchema"
require "DTCommon/DTCommon_TraderCodec"
require "DTCommon/DTCommon_MarketCodec"
require "DTCommon/DTCommon_StorageIO"
require "DTCommon/DTCommon_StorageSync"
require "DTCommon/DTCommon_Storage"
require "DTCommon/DTCommon_MarketSenseGateway"
require "DTCommon/DTCommon_SettlementDirectory"
require "DTCommon/DTCommon_IntegrationRegistry"
require "DTCommon/DTCommon_SettlementMarket"
require "DTCommon/DTCommon_TraderProviderRegistry"
require "DTCommon/DTCommon_TraderPresets"
require "DTCommon/DTCommon_TraderGeneration"
require "DTCommon/DTCommon_CoreActorPolicy"
require "DTCommon/DTCommon_TraderDemeanor"
require "DTCommon/DTCommon_TraderGifts"
require "DTCommon/DTCommon_MarketEvents"
require "DTCommon/DTCommon_MarketEventProducer"
require "DTCommon/DTCommon_MarketEventPresentation"
require "DTCommon/DTCommon_CoreWorldEventProjection"
require "DTCommon/DTCommon_CommercialRouting"
require "DTCommon/Definitions/WorldEvents/DT_CoreWorldEventExtensions"
require "DTCommon/DTCommon_WorldEventsUIProvider"
require "DTCommon/DTCommon_ItemFlow"
require "DTCommon/DTCommon_MarketPricing"
require "DTCommon/DTCommon_StockCuration"
require "DTCommon/DTCommon_CommerceGrade"
require "DTCommon/DTCommon_CaravanPool"
require "DTCommon/DTCommon_CaravanWealth"
require "DTCommon/DTCommon_TraderCapacity"
require "DTCommon/DTCommon_TraderAppetite"
require "DTCommon/DTCommon_StockGenerator"
require "DTCommon/DTCommon_ArchetypeInspector"
require "DTCommon/DTCommon_TraderStock"
require "DTCommon/DTCommon_TraderRestock"
require "DTCommon/DTCommon_WantedOrders"
require "DTCommon/DTCommon_FluidService"
require "DTCommon/DTCommon_TraderRegistry"
require "DTCommon/DTCommon_TraderService"
require "DTCommon/DTCommon_TraderWorld"
require "DTCommon/DTCommon_SettlementExchange"
require "DTCommon/DTCommon_WorldKnowledge"
require "DTCommon/DTCommon_ActorLifecycle"
require "DTCommon/DTCommon_PlacePresentation"
require "DTCommon/DTCommon_RendezvousTerms"
require "DTCommon/DTCommon_SemanticPack"
require "DTCommon/DTCommon_TradeAudit"
require "DTCommon/DTCommon_TradeAuditPrice"
require "DTCommon/DTCommon_TradeAuditProfiler"

-- Register DynamicTrading capabilities & actor provider kinds with PsychopatzCore
-- so Core stays completely decoupled from adopter names.
do
    local okCh, Channel = pcall(require, "PsychopatzCore/Conversation/PsychopatzConversationChannel")
    if okCh and type(Channel) == "table" and type(Channel.RegisterAdopter) == "function" then
        Channel.RegisterAdopter("DynamicTrading", { commerce = true })
    end
    local okProv, Provider = pcall(require, "PsychopatzCore/Actors/PsychopatzActorProvider")
    if okProv and type(Provider) == "table" and type(Provider.RegisterProvider) == "function" then
        Provider.RegisterProvider("DTAbstract", { defaultActorKind = "trader" })
        Provider.RegisterProvider("DTLive", { defaultActorKind = "trader" })
        Provider.RegisterProvider("DynamicTrading", { defaultActorKind = "trader" })
        Provider.RegisterProvider("DTCommon", { defaultActorKind = "trader" })
    end
end

return DTCommon
