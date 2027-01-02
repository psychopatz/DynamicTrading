-- Self-registering DynamicTrading Market & Reputation Gossip Definitions.
-- Plugs directly into PsychopatzCore.Gossip so both DynamicTrading caravans
-- and ProjectHoomans squads share real market crashes, shortages, and deals.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Gossip = PC_Util.optionalRequire("PsychopatzCore/WorldKnowledge/PC_Gossip")
if type(Gossip) ~= "table" or type(Gossip.RegisterTemplate) ~= "function" then
    return false
end

local function hasCulprit(ctx)
    return type(ctx) == "table" and type(ctx.culprit) == "string" and ctx.culprit ~= ""
end

Gossip.RegisterTopic("dt.market.item_crash", {
    label = "Item Market Crash",
    domain = "commerce",
    defaultSentiment = "negative",
})
Gossip.RegisterTopic("dt.market.item_inflation", {
    label = "Item Price Spike",
    domain = "commerce",
    defaultSentiment = "mixed",
})
Gossip.RegisterTopic("dt.market.category_crash", {
    label = "Category Oversupply",
    domain = "commerce",
    defaultSentiment = "negative",
})
Gossip.RegisterTopic("dt.market.category_inflation", {
    label = "Category Shortage",
    domain = "commerce",
    defaultSentiment = "negative",
})
Gossip.RegisterTopic("dt.player.greedy", {
    label = "Greedy Haggle Reputation",
    domain = "reputation",
    defaultSentiment = "negative",
})
Gossip.RegisterTopic("dt.player.fair_dealer", {
    label = "Fair Dealer Reputation",
    domain = "reputation",
    defaultSentiment = "positive",
})
Gossip.RegisterTopic("dt.player.time_waster", {
    label = "Wasted Caravan Detour Reputation",
    domain = "reputation",
    defaultSentiment = "negative",
})

local TEMPLATES = {
    {
        id = "dt_item_crash_culprit_1",
        event = "dt.market.item_crash",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "annoyed",
        tags = { "inflation", "deflation", "crash", "player_blame" },
        arguments = { "item", "settlement", "culprit" },
        condition = hasCulprit,
        fallbackText = "Word is {culprit} dumped so many {item} in {settlement} that the price hit the floor.",
        weight = 40,
    },
    {
        id = "dt_item_crash_culprit_2",
        event = "dt.market.item_crash",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "blunt",
        tags = { "deflation", "crash", "player_blame" },
        arguments = { "item", "settlement", "culprit" },
        condition = hasCulprit,
        fallbackText = "Don't bother hauling {item} to {settlement} - {culprit} flooded the whole market.",
        weight = 35,
    },
    {
        id = "dt_item_crash_anon_1",
        event = "dt.market.item_crash",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "casual",
        tags = { "deflation", "crash" },
        arguments = { "item", "settlement" },
        fallbackText = "Market's drowned in {item} over in {settlement}. You can barely give 'em away.",
        weight = 25,
    },
    {
        id = "dt_item_inflation_culprit_1",
        event = "dt.market.item_inflation",
        mod = "DynamicTrading",
        sentiment = "mixed",
        tone = "excited",
        tags = { "inflation", "shortage", "player_blame" },
        arguments = { "item", "settlement", "culprit" },
        condition = hasCulprit,
        fallbackText = "Folks in {settlement} are desperate for {item} - word says {culprit} bought the place clean.",
        weight = 40,
    },
    {
        id = "dt_item_inflation_culprit_2",
        event = "dt.market.item_inflation",
        mod = "DynamicTrading",
        sentiment = "mixed",
        tone = "shrewd",
        tags = { "inflation", "shortage", "player_blame" },
        arguments = { "item", "settlement", "culprit" },
        condition = hasCulprit,
        fallbackText = "{item} prices shot through the roof in {settlement} after {culprit} cleared out the shelves.",
        weight = 35,
    },
    {
        id = "dt_item_inflation_anon_1",
        event = "dt.market.item_inflation",
        mod = "DynamicTrading",
        sentiment = "mixed",
        tone = "casual",
        tags = { "inflation", "shortage" },
        arguments = { "item", "settlement" },
        fallbackText = "Shortage of {item} around {settlement} right now. Bring some in and you'll make a fair haul.",
        weight = 25,
    },
    {
        id = "dt_category_crash_1",
        event = "dt.market.category_crash",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "casual",
        tags = { "deflation", "oversupply" },
        arguments = { "item", "settlement" },
        fallbackText = "{settlement} is stacked wall-to-wall with {item}. Prices are soft everywhere.",
        weight = 30,
    },
    {
        id = "dt_category_inflation_1",
        event = "dt.market.category_inflation",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "concerned",
        tags = { "inflation", "shortage" },
        arguments = { "item", "settlement" },
        fallbackText = "Word is {item} supplies are running dangerously thin around {settlement}.",
        weight = 30,
    },
    {
        id = "dt_player_greedy_1",
        event = "dt.player.greedy",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "annoyed",
        tags = { "reputation", "greed", "haggle" },
        arguments = { "culprit", "settlement" },
        condition = hasCulprit,
        fallbackText = "Watch out for {culprit} near {settlement} - tries to rob you blind on every deal.",
        weight = 40,
    },
    {
        id = "dt_player_greedy_2",
        event = "dt.player.greedy",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "blunt",
        tags = { "reputation", "greed", "haggle" },
        arguments = { "culprit", "settlement" },
        condition = hasCulprit,
        fallbackText = "Heard {culprit} lowballed a caravan at {settlement} until they walked away.",
        weight = 35,
    },
    {
        id = "dt_player_fair_1",
        event = "dt.player.fair_dealer",
        mod = "DynamicTrading",
        sentiment = "positive",
        tone = "warm",
        tags = { "reputation", "fair", "haggle" },
        arguments = { "culprit", "settlement" },
        condition = hasCulprit,
        fallbackText = "{culprit} deals straight at {settlement}. Good customer if they roll by your camp.",
        weight = 35,
    },
    {
        id = "dt_player_time_waster_1",
        event = "dt.player.time_waster",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "annoyed",
        tags = { "reputation", "time_waster", "rendezvous" },
        arguments = { "culprit", "settlement" },
        condition = hasCulprit,
        fallbackText = "Word is {culprit} dragged a caravan off the highway near {settlement} for nothing - don't detour for them.",
        weight = 40,
    },
    {
        id = "dt_player_time_waster_2",
        event = "dt.player.time_waster",
        mod = "DynamicTrading",
        sentiment = "negative",
        tone = "blunt",
        tags = { "reputation", "time_waster", "rendezvous" },
        arguments = { "culprit", "settlement" },
        condition = hasCulprit,
        fallbackText = "Save your boots around {culprit} - called a trader out to {settlement} and barely bought a thing.",
        weight = 35,
    },
}

for i = 1, #TEMPLATES do
    Gossip.RegisterTemplate(TEMPLATES[i], { override = true })
end

return true
