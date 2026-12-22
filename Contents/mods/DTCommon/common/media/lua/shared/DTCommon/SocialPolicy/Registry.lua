-- Owner: DTCommon  Package: dynamic_trading.social_policy

DTCommon = DTCommon or {}
DTCommon.SocialPolicy = DTCommon.SocialPolicy or {}

local Registry = {
    schema = "psychopatz.social-policy.runtime-plan.v1",
    version = 1,
    owner = "DTCommon",
    package = "dynamic_trading.social_policy",
    fingerprint = "0c293a750aff64850c2cb08c1f44ef953719a18364d47a89bacc2c9b6c6dc047",
    imports = {
        "psychopatz.core.social_policy",
    },
    extensions = {
        ["DynamicTrading"] = {
            ["fields"] = {
                "totalTrades",
                "lastTradeValue",
                "cumulativeTradeValue",
                "commercialReliability",
                "grievanceCount",
                "lastTradeAt",
            },
            ["scope"] = "relationship",
        },
    },
    aliases = {
        ["trade.completed"] = "commercial_trade",
    },
    sourceMap = {
        ["commercial_trade"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
        ["trade.betrayal_or_hostile"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
        ["trade.fair_high_value"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
        ["trade.gift_or_favor"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
        ["trade.help_scarce_supply"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
        ["trade.price_grievance"] = {
            ["contentHash"] = "91d43efed92d149196614adf1c534ee35ec46e7260a10397f9f66036a3fe835b",
            ["domain"] = "Commerce",
            ["owner"] = "DTCommon",
            ["package"] = "dynamic_trading.social_policy",
            ["sourceFile"] = "events/commerce.json",
        },
    },
    events = {},
}

for eventID, spec in pairs(require "DTCommon/SocialPolicy/Events/Commerce") do
    Registry.events[eventID] = spec
end

function Registry.Resolve(eventType)
    if type(eventType) ~= "string" then return nil end
    local canonical = Registry.aliases[eventType] or eventType
    return Registry.events[canonical]
end

DTCommon.SocialPolicy.Registry = Registry
if PsychopatzCore and PsychopatzCore.SocialPolicy
    and type(PsychopatzCore.SocialPolicy.RegisterRegistry) == "function"
then
    PsychopatzCore.SocialPolicy.RegisterRegistry(Registry)
end

return Registry
