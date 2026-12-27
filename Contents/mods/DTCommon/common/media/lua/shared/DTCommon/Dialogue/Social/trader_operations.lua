-- DynamicTrading grounded business / caravan status dialogue pack.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice).
-- Zero meta-labels ("Tier", "XP", "orders filled", "coins", "caps").

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.operations"] = {
            -- Settlement resident trader voices (driven by settlement maturity)
            {
                id = "dt_ops_settlement_camp",
                when = { topic = "settlement_camp" },
                lines = {
                    "We're mostly scraping by on barter right now - food, clean water, or meds go a long way here.",
                    "Not much cash moving through this camp yet, just swapping essentials to keep folks fed.",
                    "Still getting our footing out here. Bring us staples or tools and we'll remember who helped.",
                },
            },
            {
                id = "dt_ops_settlement_post",
                when = { topic = "settlement_post" },
                lines = {
                    "Folks here are settling in alright - our runners have been bringing back enough to keep the shelves turning.",
                    "Business is steady at the post. Keep the supplies moving and we'll keep expanding what we stock.",
                    "We've got a proper trading corner going now. Always room for good tools, meds, or spare staples.",
                },
            },
            {
                id = "dt_ops_settlement_hub",
                when = { topic = "settlement_hub" },
                lines = {
                    "This place has turned into a real crossroads - caravans stop in all week and the storerooms stay busy.",
                    "We're moving serious volume out of here now. If it's worth hauling in Knox Country, it passes through our post.",
                    "Good trade keeps the walls standing and the pantry full. We've got deep shelves if you've got the gear.",
                },
            },
            -- Mobile caravan voices (driven by physical crew, worn packs, coolers, and supply reach)
            {
                id = "dt_ops_caravan_large_crew",
                when = { topic = "caravan_large_crew" },
                lines = {
                    "Business has been good - picked up extra hands to watch the road and haul heavier loads.",
                    "Got a solid crew walking with me now. Means I can carry real freight and reach better stock.",
                    "Started out carrying everything on my own back - now I've got enough help to run a proper convoy.",
                },
            },
            {
                id = "dt_ops_caravan_growing_crew",
                when = { topic = "caravan_growing_crew" },
                lines = {
                    "Doing alright - hired on an extra hand to share the load, and word's getting around about our runs.",
                    "Steady work on the roads. With another pack beside me, I can move more gear between stops.",
                    "Things are picking up. Extra hands mean we don't have to leave good salvage behind anymore.",
                },
            },
            {
                id = "dt_ops_caravan_equipped_solo",
                when = { topic = "caravan_equipped_solo" },
                lines = {
                    "Still running solo, but this gear you traded me lets me haul twice what I used to.",
                    "Good pack makes all the difference on a long stretch of highway. Once cash builds up, I'm hiring extra muscle.",
                    "Getting by fine on my own two feet for now - bring me decent haul or another sturdy pack and we'll keep growing.",
                },
            },
            {
                id = "dt_ops_caravan_needs_pack",
                when = { topic = "caravan_needs_pack" },
                lines = {
                    "Just me and what fits on my back right now. If you've got a sturdy duffel or backpack to spare, I'll put it to work.",
                    "Starting lean out here - mostly trading what I can carry by hand. A proper pack or a cooler would really open things up.",
                    "Road's rough when you're hauling everything yourself. Sell me a decent pack or steady trade goods and I can expand.",
                },
            },
            {
                id = "dt_ops_caravan_needs_cooler",
                when = { topic = "caravan_needs_cooler" },
                lines = {
                    "Carry capacity is looking better, though perishables still spoil fast on the road - a good cooler would let me haul fresh food.",
                    "Packs are holding up fine, just wish I had a cooler so I could move fresh rations without losing half of them.",
                },
            },
            {
                id = "dt_ops_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "You know I've always got room on the wagon for you, {listener.vocative} - business is holding steady.",
                    "Hanging in there, {listener.vocative}. Keep bringing me good salvage and we'll keep our heads above water.",
                },
            },
            {
                id = "dt_ops_grateful",
                when = { feeling = "grateful" },
                lines = {
                    "Doing a whole lot better thanks to folks like you keeping trade alive out here.",
                    "Business is holding up great - and I haven't forgotten who helped get my pack rolling.",
                },
            },
            {
                id = "dt_ops_vulnerable",
                when = { feelingFamily = "vulnerable" },
                lines = {
                    "Rough stretch on the highway lately... just trying to keep the pack together and stay breathing.",
                    "Harder every week out here, honestly. Any steady trade helps keep us moving.",
                },
            },
            {
                id = "dt_ops_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Been a lot smoother since we started doing business together. Bring me a good pack or steady stock and I can keep growing.",
                    "Can't complain when folks like you keep trade honest. Always got room for quality gear or extra haul.",
                },
            },
            {
                id = "dt_ops_neg",
                when = { feelingFamily = "aversive" },
                lines = {
                    "My ledger's none of your business. Either trade or keep moving.",
                    "Not looking for advice from you. Show me what you're selling or step aside.",
                },
            },
            {
                id = "dt_ops_default",
                tier = "fallback",
                lines = {
                    "Keeping the shelves turning one stop at a time. Good gear and steady trades keep us on the road.",
                    "Getting by alright - always looking for sturdy packs, coolers, or quality stock worth hauling.",
                },
            },
        },
    },
})
