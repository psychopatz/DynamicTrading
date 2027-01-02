-- DynamicTrading trade traits (both NPCs and Players, gated on DTCommon).
-- Follows the Project Hoomans icon naming scheme:
--   media/ui/Traits/trait_dt_<name>.png
-- Future addon mods can register extra variants using the exact same API:
--   PsychopatzCore.ActorTraits.RegisterCatalog("<owner>", defs, exclusions)
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local ActorTraits = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorTraits")
if type(ActorTraits) ~= "table" then
    ActorTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
end

DTCommon = DTCommon or {}
DTCommon.TradeTraits = DTCommon.TradeTraits or {}

local TradeTraits = DTCommon.TradeTraits

TradeTraits.GROUPS = {
    { id = "trade_style", noneWeight = 20, priority = 70 },
    { id = "trade_temperament", noneWeight = 30, priority = 80 },
    { id = "trade_focus", noneWeight = 45, priority = 90 },
}

TradeTraits.DEFINITIONS = {
    {
        id = "dt_shrewd",
        resource = "dt:dt_shrewd",
        labelKey = "UI_trait_dt_shrewd",
        label = "Shrewd",
        descriptionKey = "UI_trait_dt_shrewd_desc",
        description = "Drives a hard bargain. Higher sell prices, lower buy offers, and stronger haggling.",
        iconPath = "media/ui/Traits/trait_dt_shrewd.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc", "player" },
        cost = 2,
        aliases = { "core_shrewd", "shrewd", "hard_bargainer" },
        excludes = { "dt_generous" },
        generation = { group = "trade_style", weight = 28 },
        effects = {
            commerce = {
                sellPriceMult = 1.12,
                buyPriceMult = 0.90,
                haggleBonus = 0.12,
                playerSellMult = 1.06,
                playerBuyMult = 0.94,
                patienceDelta = -1,
            },
            personality = { greed = 0.12 },
        },
    },
    {
        id = "dt_generous",
        resource = "dt:dt_generous",
        labelKey = "UI_trait_dt_generous",
        label = "Generous",
        descriptionKey = "UI_trait_dt_generous_desc",
        description = "Offers fairer prices and softens penalties during hard times.",
        iconPath = "media/ui/Traits/trait_dt_generous.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc", "player" },
        cost = -2,
        aliases = { "core_generous", "generous", "fair_dealer" },
        excludes = { "dt_shrewd" },
        generation = { group = "trade_style", weight = 22 },
        effects = {
            commerce = {
                sellPriceMult = 0.92,
                buyPriceMult = 1.08,
                haggleBonus = 0.10,
                playerSellMult = 0.95,
                playerBuyMult = 1.05,
                patienceDelta = 1,
            },
            personality = { forgiveness = 0.12, sociability = 0.06 },
        },
    },
    {
        id = "dt_thrifty",
        resource = "dt:dt_thrifty",
        labelKey = "UI_trait_dt_thrifty",
        label = "Thrifty",
        descriptionKey = "UI_trait_dt_thrifty_desc",
        description = "Watches every dollar closely and dislikes overpaying for stock.",
        iconPath = "media/ui/Traits/trait_dt_thrifty.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc", "player" },
        cost = 2,
        aliases = { "core_thrifty", "thrifty" },
        generation = { group = "trade_style", weight = 20 },
        effects = {
            commerce = {
                buyPriceMult = 0.88,
                sellPriceMult = 1.05,
                playerBuyMult = 0.93,
            },
            personality = { greed = 0.08 },
        },
    },
    {
        id = "dt_suspicious",
        resource = "dt:dt_suspicious",
        labelKey = "UI_trait_dt_suspicious",
        label = "Suspicious",
        descriptionKey = "UI_trait_dt_suspicious_desc",
        description = "Slow to trust strangers; harder to haggle with until proven reliable.",
        iconPath = "media/ui/Traits/trait_dt_suspicious.png",
        source = "social",
        requiresMod = "DTCommon",
        appliesTo = { "npc" },
        cost = -2,
        aliases = { "core_suspicious", "suspicious" },
        excludes = { "dt_trusting" },
        generation = { group = "trade_temperament", weight = 22 },
        effects = {
            commerce = { haggleBonus = -0.15, trustGainMult = 0.80, patienceDelta = -1 },
            personality = { sociability = -0.08 },
            disclosure = { familiarityBonus = -10, gossipOpenness = -15 },
        },
    },
    {
        id = "dt_trusting",
        resource = "dt:dt_trusting",
        labelKey = "UI_trait_dt_trusting",
        label = "Forthcoming",
        descriptionKey = "UI_trait_dt_trusting_desc",
        description = "Open with newcomers; warms up quickly and shares personal details more readily.",
        iconPath = "media/ui/Traits/trait_dt_trusting.png",
        source = "social",
        requiresMod = "DTCommon",
        appliesTo = { "npc" },
        cost = 2,
        aliases = { "core_trusting", "trusting", "forthcoming", "core_forthcoming" },
        excludes = { "dt_suspicious" },
        generation = { group = "trade_temperament", weight = 20 },
        effects = {
            commerce = { haggleBonus = 0.12, trustGainMult = 1.25, patienceDelta = 1 },
            personality = { sociability = 0.10, forgiveness = 0.06 },
            disclosure = { familiarityBonus = 20, gossipOpenness = 10 },
        },
    },
    {
        id = "dt_chatty",
        resource = "dt:dt_chatty",
        labelKey = "UI_trait_dt_chatty",
        label = "Chatty",
        descriptionKey = "UI_trait_dt_chatty_desc",
        description = "Loves sharing rumors, road warnings, and market gossip.",
        iconPath = "media/ui/Traits/trait_dt_chatty.png",
        source = "social",
        requiresMod = "DTCommon",
        appliesTo = { "npc" },
        cost = 0,
        aliases = { "core_chatty", "chatty", "rumor_monger" },
        generation = { group = "trade_temperament", weight = 18 },
        effects = {
            commerce = { gossipShareMult = 1.40 },
            personality = { sociability = 0.12 },
            disclosure = { gossipOpenness = 12 },
        },
    },
    {
        id = "dt_collector",
        resource = "dt:dt_collector",
        labelKey = "UI_trait_dt_collector",
        label = "Collector",
        descriptionKey = "UI_trait_dt_collector_desc",
        description = "Values rare finds and unusual salvage above ordinary goods.",
        iconPath = "media/ui/Traits/trait_dt_collector.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc" },
        cost = 0,
        aliases = { "core_collector", "collector" },
        excludes = { "dt_pragmatic" },
        generation = { group = "trade_focus", weight = 18 },
        effects = {
            commerce = { rareValueMult = 1.18, buyPriceMult = 1.04 },
        },
    },
    {
        id = "dt_silver_tongue",
        resource = "dt:dt_silver_tongue",
        labelKey = "UI_trait_dt_silver_tongue",
        label = "Silver Tongue",
        descriptionKey = "UI_trait_dt_silver_tongue_desc",
        description = "Natural smooth-talker at the trade counter. Stronger haggle odds and extra trader patience.",
        iconPath = "media/ui/Traits/trait_dt_silver_tongue.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc", "player" },
        cost = 4,
        aliases = { "core_silver_tongue", "silver_tongue", "smooth_talker", "haggler" },
        excludes = { "dt_bad_haggler" },
        generation = { group = "trade_style", weight = 14 },
        effects = {
            commerce = {
                haggleBonus = 0.18,
                traderHaggleResist = 0.10,
                patienceDelta = 1,
                playerSellMult = 1.04,
                playerBuyMult = 0.96,
            },
            personality = { sociability = 0.12 },
        },
    },
    {
        id = "dt_bad_haggler",
        resource = "dt:dt_bad_haggler",
        labelKey = "UI_trait_dt_bad_haggler",
        label = "Awkward Haggler",
        descriptionKey = "UI_trait_dt_bad_haggler_desc",
        description = "Fumbles negotiations and wears traders' patience thin faster. Harder to win haggle discounts.",
        iconPath = "media/ui/Traits/trait_dt_bad_haggler.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc", "player" },
        cost = -3,
        aliases = { "core_bad_haggler", "bad_haggler", "pushover", "awkward_bargainer" },
        excludes = { "dt_silver_tongue", "dt_shrewd" },
        generation = { group = "trade_style", weight = 14 },
        effects = {
            commerce = {
                haggleBonus = -0.18,
                traderHaggleResist = -0.16,
                patienceDelta = -1,
                playerSellMult = 0.96,
                playerBuyMult = 1.04,
            },
            personality = { sociability = -0.08 },
        },
    },
    {
        id = "dt_pragmatic",
        resource = "dt:dt_pragmatic",
        labelKey = "UI_trait_dt_pragmatic",
        label = "Pragmatic",
        descriptionKey = "UI_trait_dt_pragmatic_desc",
        description = "Values practical survival gear over trinkets or luxury goods.",
        iconPath = "media/ui/Traits/trait_dt_pragmatic.png",
        source = "commerce",
        requiresMod = "DTCommon",
        appliesTo = { "npc" },
        cost = 0,
        aliases = { "core_pragmatic", "pragmatic" },
        excludes = { "dt_collector" },
        generation = { group = "trade_focus", weight = 22 },
        effects = {
            commerce = { utilityValueMult = 1.12, rareValueMult = 0.92 },
        },
    },
}

TradeTraits.EXCLUSIONS = {
    { "dt_shrewd", "dt_generous" },
    { "dt_silver_tongue", "dt_bad_haggler" },
    { "dt_shrewd", "dt_bad_haggler" },
    { "dt_suspicious", "dt_trusting" },
    { "dt_collector", "dt_pragmatic" },
}

function TradeTraits.Install()
    if TradeTraits._installed or not ActorTraits or type(ActorTraits.RegisterCatalog) ~= "function" then
        return TradeTraits._installed == true
    end
    for i = 1, #TradeTraits.GROUPS do
        ActorTraits.RegisterGenerationGroup(TradeTraits.GROUPS[i])
    end
    ActorTraits.RegisterCatalog("DynamicTrading", TradeTraits.DEFINITIONS, TradeTraits.EXCLUSIONS, {
        requiresMod = "DTCommon",
        override = true,
    })
    TradeTraits._installed = true
    return true
end

function TradeTraits.GetCommerceModifiers(traitIDs)
    if not ActorTraits or type(ActorTraits.AggregateModifiers) ~= "function" then
        return {}
    end
    return ActorTraits.AggregateModifiers(traitIDs, "commerce")
end

function TradeTraits.GetPlayerCommerceModifiers(player)
    if not ActorTraits or type(ActorTraits.GetPlayerTraits) ~= "function" then
        return {}
    end
    return TradeTraits.GetCommerceModifiers(ActorTraits.GetPlayerTraits(player))
end

TradeTraits.Install()

return TradeTraits
