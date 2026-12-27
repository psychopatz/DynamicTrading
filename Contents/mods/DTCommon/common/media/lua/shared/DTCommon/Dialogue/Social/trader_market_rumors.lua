-- DynamicTrading market rumors & buying policy pools.
-- Self-registering Lua Dialogue pack.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.market_rumors"] = {
            {
                id = "dt_rumor_item_glut",
                when = { topic = "item_glut", requiresTokens = { "market.target_label" } },
                lines = {
                    "Market's drowned in {market.target_label} right now. You can barely give 'em away over in {market.settlement}.",
                    "Too much {market.target_label} hitting the table lately - prices hit the floor.",
                    "Don't bother hauling {market.target_label} to {market.settlement} - the whole market crashed.",
                },
            },
            {
                id = "dt_rumor_item_shortage",
                when = { topic = "item_shortage", requiresTokens = { "market.target_label" } },
                lines = {
                    "Folks over in {market.settlement} are desperate for {market.target_label}. Paying well if you've got any.",
                    "Haven't seen decent {market.target_label} in days. Bring some in and you'll make a fair haul.",
                    "{market.target_label} prices shot through the roof in {market.settlement} lately.",
                },
            },
            {
                id = "dt_rumor_category_shortage",
                when = { topic = "category_shortage", requiresTokens = { "market.target_label" } },
                lines = {
                    "Word is {market.target_label} supplies are running thin around {market.settlement}.",
                    "Getting harder to find decent {market.target_label} lately - demand's climbing.",
                },
            },
            {
                id = "dt_rumor_category_surplus",
                when = { topic = "category_surplus", requiresTokens = { "market.target_label" } },
                lines = {
                    "We're stacked up on {market.target_label} for now, so prices are soft.",
                    "Everybody's been hauling {market.target_label} in - market's soaked with it.",
                },
            },
            {
                id = "dt_rumor_trade_windfall",
                when = { topic = "trade_windfall" },
                lines = {
                    "A fresh run just rolled through {market.settlement}. Rare gear's actually on the shelf for once.",
                    "Good haul landed in {market.settlement} - worth checking stock while it lasts.",
                },
            },
            {
                id = "dt_rumor_wanted",
                when = { topic = "wanted", requiresTokens = { "market.wanted_label" } },
                lines = {
                    "If you're heading out, keep an eye out for {market.wanted_label}. Good payout waiting.",
                    "Got buyers asking for {market.wanted_label} right now if you run across any.",
                },
            },
            {
                id = "dt_rumor_buying_policy",
                when = { topic = "buying_policy", requiresTokens = { "market.buying_summary", "market.refusing_summary" } },
                lines = {
                    "As a {market.archetype_label}, I'm mostly buying {market.buying_summary}. Don't bother bringing me {market.refusing_summary}.",
                    "Looking mainly for {market.buying_summary} right now. You can keep the {market.refusing_summary}.",
                },
            },
            {
                id = "dt_rumor_kin_quiet",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Nothing wild moving prices today, {listener.vocative} - I'll tip you off first if anything spikes.",
                    "Markets are calm right now, {listener.vocative}. Save your best stock for a shortage.",
                },
            },
            {
                id = "dt_rumor_proud_quiet",
                when = { feeling = "proud" },
                lines = {
                    "No big shortages today - mostly because outfits like mine have been keeping shelves stocked.",
                    "Market's holding steady right now, and my stock's still beating the town posts on quality.",
                },
            },
            {
                id = "dt_rumor_suspicious_quiet",
                when = { feeling = "suspicious" },
                lines = {
                    "Prices are steady - why, you looking to dump something sketchy on me?",
                    "Quiet week on the books. Keep your offers honest and we'll stay square.",
                },
            },
            {
                id = "dt_rumor_warm_quiet",
                when = { feelingFamily = "positive" },
                lines = {
                    "Steady week on the roads - good time to trade fair before the next shortage hits.",
                    "Prices are holding even today. Stick with me and I'll keep you posted when demand jumps.",
                },
            },
            {
                id = "dt_rumor_neg_quiet",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Market tips aren't free. Buy something or figure out prices yourself.",
                    "Prices are whatever I say they are. Trade or move along.",
                },
            },
            {
                id = "dt_rumor_quiet",
                tier = "fallback",
                lines = {
                    "Prices are steady enough for now. Just depends on what rolls in off the road.",
                    "Nothing wild shifting the market today - quiet stretch for traders.",
                },
            },
        },
    },
})
