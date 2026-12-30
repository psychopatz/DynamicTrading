-- DynamicTrading voice-conditioned StockQA, Radio Hold, Sourcing, and Finance pools.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice, pure ASCII '-').
-- Max 3 {lex.*} tokens per line; satisfies Tier 0 High-Frequency pool floors.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.stock_qa"] = {
            {
                id = "dt_sqa_in_stock_kin",
                when = { topic = "in_stock", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.in_stock} {market.items} - kept the good stuff handy for you.",
                    "{lex.trade.in_stock} {market.items}. Say the word and we'll work out a fair swap.",
                },
            },
            {
                id = "dt_sqa_in_stock_pos",
                when = { topic = "in_stock", feelingFamily = "positive", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.in_stock} {market.items}. Take a look whenever you're ready.",
                    "{lex.trade.in_stock} {market.items} - solid shape, too.",
                },
            },
            {
                id = "dt_sqa_in_stock_neg",
                when = { topic = "in_stock", feelingFamily = "aversive", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.in_stock} {market.items}. Take it or leave it.",
                    "Got {market.items}. Don't waste my time window-shopping.",
                },
            },
            {
                id = "dt_sqa_in_stock_default",
                when = { topic = "in_stock", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.in_stock} {market.items}.",
                    "Packing {market.items} right now.",
                },
            },
            {
                id = "dt_sqa_out_kin",
                when = { topic = "out_of_stock", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "market.query", "market.referral" } },
                lines = {
                    "{lex.trade.out_of_stock_referral} {market.query} is all gone - {market.referral}",
                    "Wish I had {market.query} packed for you - {market.referral}",
                },
            },
            {
                id = "dt_sqa_out_neg",
                when = { topic = "out_of_stock", feelingFamily = "aversive", requiresTokens = { "market.query", "market.referral" } },
                lines = {
                    "Fresh out of {market.query}. {market.referral}",
                    "No {market.query} on me. {market.referral}",
                },
            },
            {
                id = "dt_sqa_out_default",
                when = { topic = "out_of_stock", requiresTokens = { "market.query", "market.referral" } },
                lines = {
                    "{lex.trade.out_of_stock_referral} out of {market.query} today - {market.referral}",
                    "Fresh out of {market.query} right now - {market.referral}",
                },
            },
            {
                id = "dt_sqa_close_match_pos",
                when = { topic = "close_match", feelingFamily = "positive", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "Fresh out of {market.query} right now, though closest {market.group} I've got is {market.items} if that'll work.",
                    "No {market.query} left in this haul - nearest {market.group} I'm packing is {market.items}.",
                },
            },
            {
                id = "dt_sqa_close_match_neg",
                when = { topic = "close_match", feelingFamily = "aversive", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "Out of {market.query}. Closest {market.group} I've got is {market.items}.",
                    "No {market.query} on me - nearest {market.group} in the pack is {market.items}.",
                },
            },
            {
                id = "dt_sqa_close_match",
                when = { topic = "close_match", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "No {market.query} on me right now - closest {market.group} I've got is {market.items}.",
                    "Fresh out of {market.query} - nearest {market.group} in my pack is {market.items}.",
                },
            },
            {
                id = "dt_sqa_broad_pitch_kin",
                when = { topic = "broad_pitch", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "Fresh out of {market.query} on this run, friend - {lex.trade.out_of_stock_broad_pitch} {market.group}, I've got {market.items}.",
                    "No {market.query} left for you today - if you just want other {market.group}, I'm hauling {market.items}.",
                },
            },
            {
                id = "dt_sqa_broad_pitch_pos",
                when = { topic = "broad_pitch", feelingFamily = "positive", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "No {market.query} in this haul - {lex.trade.out_of_stock_broad_pitch} {market.group}, I've got {market.items}.",
                    "Fresh out of {market.query} today, though if other {market.group} will do, I've got {market.items}.",
                },
            },
            {
                id = "dt_sqa_broad_pitch_neg",
                when = { topic = "broad_pitch", feelingFamily = "aversive", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "No {market.query} on me. {lex.trade.out_of_stock_broad_pitch} {market.group}, I've got {market.items}.",
                    "Out of {market.query}. Got {market.items} if you just need other {market.group}.",
                },
            },
            {
                id = "dt_sqa_broad_pitch_default",
                when = { topic = "broad_pitch", requiresTokens = { "market.query", "market.group", "market.items" } },
                lines = {
                    "No {market.query} on me right now - {lex.trade.out_of_stock_broad_pitch} {market.group}, I've got {market.items}.",
                    "Fresh out of {market.query} today. If you're after other {market.group}, I'm hauling {market.items}.",
                },
            },
            {
                id = "dt_sqa_list_more_pos",
                when = { topic = "list_more", feelingFamily = "positive", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.list_more} {market.items} - plenty more where that came from.",
                    "Still got solid stock left - {market.items}.",
                },
            },
            {
                id = "dt_sqa_list_more_neg",
                when = { topic = "list_more", feelingFamily = "aversive", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.list_more} {market.items}. Pick quick.",
                    "Next batch: {market.items}.",
                },
            },
            {
                id = "dt_sqa_list_more_default",
                when = { topic = "list_more", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.list_more} {market.items}.",
                    "Further down the pack I've got {market.items}.",
                },
            },
            {
                id = "dt_sqa_list_end_default",
                when = { topic = "list_end", requiresTokens = { "market.items" } },
                lines = {
                    "{lex.trade.list_end} {market.items}.",
                    "Last of what I'm hauling: {market.items}.",
                },
            },
            {
                id = "dt_sqa_list_exhausted",
                when = { topic = "list_exhausted" },
                lines = {
                    "{lex.trade.list_exhausted}",
                    "That's everything in the pack right now - nothing else tucked away.",
                },
            },
            {
                id = "dt_sqa_recommend_decline",
                when = { topic = "recommend_decline", requiresTokens = { "market.query", "market.referral" } },
                lines = {
                    "{lex.trade.recommend_decline} {market.referral} Want me to keep an eye out for {market.query} on my next run?",
                    "Fair enough - sticking strictly to {market.query}. {market.referral}",
                },
            },
            {
                id = "dt_sqa_browse_pos",
                when = { topic = "browse", feelingFamily = "positive", requiresTokens = { "market.items" } },
                lines = {
                    "Hauling a solid spread today: {market.items}.",
                    "Got my packs loaded with {market.items}.",
                },
            },
            {
                id = "dt_sqa_browse_neg",
                when = { topic = "browse", feelingFamily = "aversive", requiresTokens = { "market.items" } },
                lines = {
                    "Quick rundown: {market.items}. Pick something or move along.",
                    "Carrying {market.items}. That's what's on the table.",
                },
            },
            {
                id = "dt_sqa_browse_default",
                tier = "fallback",
                when = { requiresTokens = { "market.items" } },
                lines = {
                    "Right now I'm hauling {market.items}.",
                    "Pack's got {market.items} ready to move.",
                },
            },
        },

        ["dt.trader.hold_and_source"] = {
            {
                id = "dt_hs_hold_ok_friend",
                when = { topic = "hold_accepted", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.hold_accepted} Tagged {market.item} with your name on it.",
                    "Got {market.item} tucked aside for you - nobody else touches it before we meet.",
                },
            },
            {
                id = "dt_hs_hold_ok_pos",
                when = { topic = "hold_accepted", feelingFamily = "positive", requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.hold_accepted} Holding {market.item} in the side pack until we link up.",
                    "Done - {market.item} stays off the shelf until we meet up.",
                },
            },
            {
                id = "dt_hs_hold_ok_default",
                when = { topic = "hold_accepted", requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.hold_accepted} Setting {market.item} aside in my pack while I check my route.",
                    "Copy - keeping {market.item} off the shelf until we meet up.",
                },
            },
            {
                id = "dt_hs_hold_denied_neg",
                when = { topic = "hold_denied", feelingFamily = "aversive" },
                lines = {
                    "{lex.trade.hold_denied}",
                    "No chance I'm tying up stock for you. Show up in person or forget it.",
                },
            },
            {
                id = "dt_hs_source_ok_pos",
                when = { topic = "sourcing_taken", feelingFamily = "positive", requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.sourcing_taken} Got {market.item} on my watch list.",
                    "I'll keep my eyes peeled for {market.item} on my next run and ring your walkie if I score one.",
                },
            },
            {
                id = "dt_hs_source_ok_default",
                when = { topic = "sourcing_taken", requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.sourcing_taken} Put {market.item} down on my run list - I'll ring you if I spot one.",
                    "Got it - watching for {market.item} at my next stop and I'll hail your radio if I find it.",
                },
            },
            {
                id = "dt_hs_source_found",
                when = { topic = "sourcing_found", requiresTokens = { "market.item" } },
                lines = {
                    "{lex.trade.sourcing_found} Picked up {market.item} at my last stop - want me to hold it or swing your way?",
                    "Good news over the airwaves - managed to source {market.item} for you. Ready to deal?",
                },
            },
            {
                id = "dt_hs_source_denied_neg",
                when = { topic = "sourcing_declined", feelingFamily = "aversive" },
                lines = {
                    "{lex.trade.sourcing_declined}",
                    "Find it yourself - I'm not chasing special requests for you.",
                },
            },
            {
                id = "dt_hs_default",
                tier = "fallback",
                lines = {
                    "Let me know what gear you want me to set aside or keep an eye out for.",
                    "Give me a straight item name and I'll check what I can hold or track down.",
                },
            },
        },

        ["dt.trader.finances_opsec"] = {
            {
                id = "dt_fin_opsec_neg",
                when = { topic = "opsec_deflect", feelingFamily = "aversive" },
                lines = {
                    "{lex.trade.opsec_deflect} Don't push your luck.",
                    "Asking a stranger's bankroll on open radio? Keep dreaming.",
                },
            },
            {
                id = "dt_fin_opsec_default",
                when = { topic = "opsec_deflect" },
                lines = {
                    "{lex.trade.opsec_deflect} Let's talk numbers face to face.",
                    "Too many scanners listening on this band - ask me face to face once we know each other.",
                },
            },
            {
                id = "dt_fin_open_kin",
                when = { topic = "open_books", bondClass = { "family", "lover", "friend" }, isEstranged = false, requiresTokens = { "market.cash", "market.room" } },
                lines = {
                    "Between us, I'm holding about ${market.cash} in cash and room for roughly {market.room} more weight in the packs.",
                    "Got around ${market.cash} on hand for you and about {market.room} units of spare carry room.",
                },
            },
            {
                id = "dt_fin_open_pos",
                when = { topic = "open_books", feelingFamily = "positive", requiresTokens = { "market.cash", "market.room" } },
                lines = {
                    "Sitting on about ${market.cash} cash right now, with roughly {market.room} units of room left in the packs.",
                    "Got around ${market.cash} in the lockbox and about {market.room} units of carry space left.",
                },
            },
            {
                id = "dt_fin_open_default",
                when = { topic = "open_books", requiresTokens = { "market.cash", "market.room" } },
                lines = {
                    "Carrying roughly ${market.cash} cash on hand, with about {market.room} units of spare pack space.",
                    "Ledger shows around ${market.cash} cash and roughly {market.room} units of open weight room.",
                },
            },
            {
                id = "dt_fin_low_cash",
                when = { topic = "low_cash", requiresTokens = { "market.cash", "market.room" } },
                lines = {
                    "Only got about ${market.cash} cash left and {market.room} units of room - {lex.trade.cash_low_barter_hint}",
                    "Wallet's down to ${market.cash} with {market.room} units of pack space - {lex.trade.cash_low_barter_hint}",
                },
            },
            {
                id = "dt_fin_default",
                tier = "fallback",
                lines = {
                    "Got enough cash and pack space for steady trading, and barter always stretches further.",
                    "Ledger's balanced enough for honest swaps - bring what you've got to the counter.",
                },
            },
        },
    },
})
