-- DynamicTrading trader advertising & hawker callout pure-data Dialogue pool.
-- Powers live scannable radio spots, proximity street barks, ad-intercept
-- callbacks, and "got any specials?" pitches in 1993 Knox Country voice.
-- Pure ASCII '-', max 3 {lex.*} tokens per line; Tier 0 High-Frequency compliant.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.advertise"] = {
            {
                id = "dt_ad_radio_general_pos",
                when = { topic = "radio_broadcast", feelingFamily = "positive", requiresTokens = { "ad.items", "ad.place" } },
                lines = {
                    "Knox Highway band, open packs near {ad.place} - hauling {ad.items}. Hail this channel if you need a swap.",
                    "Caravan passing near {ad.place} with fresh stock: {ad.items}. Fair trades, straight barter welcome.",
                },
            },
            {
                id = "dt_ad_radio_general_default",
                when = { topic = "radio_broadcast", requiresTokens = { "ad.items", "ad.place" } },
                lines = {
                    "Open trade channel near {ad.place} - packing {ad.items}. Key up if you're buying or swapping.",
                    "Rolling near {ad.place} with {ad.items} ready to move. Catch me on this band while supplies last.",
                },
            },
            {
                id = "dt_ad_radio_clearance",
                when = { topic = "radio_clearance", requiresTokens = { "ad.items", "ad.place" } },
                lines = {
                    "Clearing pack weight near {ad.place} - marked-down {ad.items} moving cheap today. Hail if you want a bargain.",
                    "Surplus run near {ad.place}: letting {ad.items} go for easy numbers before we roll out.",
                },
            },
            {
                id = "dt_ad_radio_shortage",
                when = { topic = "radio_shortage", requiresTokens = { "ad.items", "ad.place" } },
                lines = {
                    "Heard posts near {ad.place} are running dry - I've got {ad.items} in my pack right now. Key up to deal.",
                    "Hard-to-find gear on hand near {ad.place}: {ad.items}. First honest buyer takes the pick.",
                },
            },
            {
                id = "dt_ad_radio_wanted",
                when = { topic = "radio_wanted", requiresTokens = { "ad.items", "ad.wanted", "ad.place" } },
                lines = {
                    "Trading near {ad.place} with {ad.items} - also paying strong for {ad.wanted}. Hail if you've got stock to move.",
                    "Packs open near {ad.place}: hauling {ad.items}, and looking to buy {ad.wanted} at top rate.",
                },
            },
            {
                id = "dt_ad_bark_pos",
                when = { topic = "street_bark", feelingFamily = "positive", requiresTokens = { "ad.items" } },
                lines = {
                    "Step right up, friend - got {ad.items} fresh on the rack if you're trading!",
                    "Packs are open! Hauling {ad.items} today - come take a look before we pack up!",
                },
            },
            {
                id = "dt_ad_bark_neg",
                when = { topic = "street_bark", feelingFamily = "aversive", requiresTokens = { "ad.items" } },
                lines = {
                    "Got {ad.items} if you've got cash or decent salvage - don't hold up the line.",
                    "Packs open for {ad.items}. Serious buyers only.",
                },
            },
            {
                id = "dt_ad_bark_default",
                when = { topic = "street_bark", requiresTokens = { "ad.items" } },
                lines = {
                    "Fresh stock on the table: {ad.items} - step over if you want to deal!",
                    "Trading post's open! Got {ad.items} ready to swap right here.",
                },
            },
            {
                id = "dt_ad_callback_kin",
                when = { topic = "ad_callback", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "ad.items" } },
                lines = {
                    "Good to hear your voice on my ad channel - still holding {ad.items} right here if you want first pick.",
                    "Knew you might catch that broadcast - got {ad.items} ready for you, friend.",
                },
            },
            {
                id = "dt_ad_callback_default",
                when = { topic = "ad_callback", requiresTokens = { "ad.items" } },
                lines = {
                    "Copy that - caught my broadcast on the band? Still got {ad.items} packed and ready to move.",
                    "Loud and clear - calling about the ad? I've got {ad.items} on hand right now. What catches your eye?",
                },
            },
            {
                id = "dt_ad_deals_pos",
                when = { topic = "deals_pitch", feelingFamily = "positive", requiresTokens = { "ad.items" } },
                lines = {
                    "Best picks in my pack right now are {ad.items} - happy to work out a clean swap on any of it.",
                    "If you're hunting today's standouts, look at {ad.items} - moving quick along this stretch.",
                },
            },
            {
                id = "dt_ad_deals_neg",
                when = { topic = "deals_pitch", feelingFamily = "aversive", requiresTokens = { "ad.items" } },
                lines = {
                    "Top stock on the ledger is {ad.items}. Prices are fair, take what you need.",
                    "Best I'm moving today is {ad.items}. Speak up if you want any of it.",
                },
            },
            {
                id = "dt_ad_deals_default",
                tier = "fallback",
                when = { requiresTokens = { "ad.items" } },
                lines = {
                    "Featured gear in my pack right now: {ad.items}.",
                    "Main wares I'm hawking on this run are {ad.items}.",
                },
            },
        },
    },
})
