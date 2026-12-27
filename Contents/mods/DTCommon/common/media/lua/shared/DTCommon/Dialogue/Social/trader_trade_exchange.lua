-- DynamicTrading two-sided spoken trade exchange and refusal pools.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice).
-- Covers every trade outcome (cash buy/sell, barter, gift shortfall, physical
-- bag/cooler/crew upgrades, walk-away) and every refusal reason naturally.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.trade_exchange"] = {
            -- Player spoken pitches (1st-person natural trade speech)
            {
                id = "dt_ex_player_buy",
                when = { topic = "player_buy", requiresTokens = { "trade.buy_summary", "trade.net_abs" } },
                lines = {
                    "I'll take {trade.buy_summary} - here's ${trade.net_abs}.",
                    "Let me grab {trade.buy_summary}. Got ${trade.net_abs} right here.",
                    "I need {trade.buy_summary} - counting out ${trade.net_abs} for you.",
                },
            },
            {
                id = "dt_ex_player_sell",
                when = { topic = "player_sell", requiresTokens = { "trade.sell_summary" } },
                lines = {
                    "Got {trade.sell_summary} if you're buying.",
                    "Looking to offload {trade.sell_summary} - what can you give me?",
                    "Picked up {trade.sell_summary} out there. Interested?",
                },
            },
            {
                id = "dt_ex_player_barter_even",
                when = { topic = "player_barter_even", requiresTokens = { "trade.sell_summary", "trade.buy_summary" } },
                lines = {
                    "Swap you {trade.sell_summary} straight across for {trade.buy_summary}?",
                    "How about {trade.sell_summary} for {trade.buy_summary}, even trade?",
                },
            },
            {
                id = "dt_ex_player_barter_pay",
                when = { topic = "player_barter_pay", requiresTokens = { "trade.sell_summary", "trade.buy_summary", "trade.net_abs" } },
                lines = {
                    "How about {trade.sell_summary} plus ${trade.net_abs} for {trade.buy_summary}?",
                    "I'll put in {trade.sell_summary} and ${trade.net_abs} cash for {trade.buy_summary}.",
                },
            },
            {
                id = "dt_ex_player_barter_receive",
                when = { topic = "player_barter_receive", requiresTokens = { "trade.sell_summary", "trade.buy_summary", "trade.net_abs" } },
                lines = {
                    "I'll trade {trade.sell_summary} for {trade.buy_summary}, and you cover the ${trade.net_abs} difference.",
                    "Take {trade.sell_summary} - I'll grab {trade.buy_summary} plus ${trade.net_abs} on top.",
                },
            },
            {
                id = "dt_ex_player_gift_shortfall",
                when = { topic = "player_gift_shortfall", requiresTokens = { "trade.sell_summary", "trade.gift_amount" } },
                lines = {
                    "Take {trade.sell_summary} and keep the ${trade.gift_amount} difference - call it a favor for the road.",
                    "Don't sweat the ${trade.gift_amount} you're short - take {trade.sell_summary} anyway.",
                },
            },
            {
                id = "dt_ex_player_walk_away",
                when = { topic = "player_walk_away" },
                lines = {
                    "Nothing I need right now.",
                    "I'll pass for now - maybe next time.",
                },
            },

            -- Trader spoken reactions (stance, bond, and physical-upgrade aware)
            {
                id = "dt_ex_trader_bag_equipped",
                when = { topic = "trader_bag_equipped" },
                lines = {
                    "Now that's a sturdy pack - strapping it on right now. Should let me haul a lot more.",
                    "Good timing on that bag. Putting it straight to work on my shoulders.",
                    "Solid pack like this makes every haul easier - I'm switching into it now.",
                },
            },
            {
                id = "dt_ex_trader_cooler",
                when = { topic = "trader_cooler" },
                lines = {
                    "A working cooler? Now I can actually move fresh food without it spoiling on the highway.",
                    "Been hunting for a decent cooler - I'll strap this in and start hauling perishables.",
                },
            },
            {
                id = "dt_ex_trader_crew_recruited",
                when = { topic = "trader_crew_recruited" },
                lines = {
                    "Business is moving fast enough now - I'm hiring on an extra hand to help watch the road and haul weight.",
                    "Deal like that lets me bring another pair of boots onto the crew. We can carry real freight now.",
                },
            },
            {
                id = "dt_ex_trader_supply_line",
                when = { topic = "trader_supply_line" },
                lines = {
                    "Quality stock like this opens doors down the highway - I can start bringing back rarer gear.",
                    "That's top-shelf salvage. Folks at the bigger posts will trade real goods for this.",
                },
            },
            {
                id = "dt_ex_trader_sell_preferred",
                when = { topic = "trader_sell_preferred", requiresTokens = { "trade.net_abs" } },
                lines = {
                    "Now that's exactly what I've been looking for - here's ${trade.net_abs}, fair and square.",
                    "Good eye bringing that to me. Counting out ${trade.net_abs} for the lot.",
                },
            },
            {
                id = "dt_ex_trader_gift_shortfall",
                when = { topic = "trader_gift_shortfall" },
                lines = {
                    "You're letting me keep the difference? I won't forget that out here.",
                    "Appreciate you cutting me slack on the cash - I'll remember who helped when times were tight.",
                },
            },
            {
                id = "dt_ex_trader_barter_even",
                when = { topic = "trader_barter_even" },
                lines = {
                    "Even swap, no cash needed. Deal.",
                    "Fair trade straight across - pleasure doing business.",
                },
            },
            {
                id = "dt_ex_trader_barter_mixed",
                when = { topic = "trader_barter_mixed" },
                lines = {
                    "Math checks out. Shake on it.",
                    "Works for both of us - pack it up.",
                },
            },
            {
                id = "dt_ex_trader_buy_kin",
                when = { topic = "trader_buy_ok", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "All yours, {listener.vocative} - made sure you got the best of the bunch.",
                    "Take good care of it, {listener.vocative}. Always glad to keep you supplied.",
                },
            },
            {
                id = "dt_ex_trader_buy_warm",
                when = { topic = "trader_buy_ok", feelingFamily = "positive" },
                lines = {
                    "All yours. Always good doing business with someone reliable.",
                    "Packed and ready - come find me first next time you need gear.",
                },
            },
            {
                id = "dt_ex_trader_buy_grateful",
                when = { topic = "trader_buy_ok", feeling = "grateful" },
                lines = {
                    "All yours - glad I could keep you supplied after how you helped me out.",
                    "Wrapped up tight. Always happy to look out for a friend on this road.",
                },
            },
            {
                id = "dt_ex_trader_buy_neg",
                when = { topic = "trader_buy_ok", feelingFamily = "aversive" },
                lines = {
                    "Cash is good. Take your gear and move along.",
                    "Counted. Don't come crying back if you break it.",
                },
            },
            {
                id = "dt_ex_trader_buy_ok",
                when = { topic = "trader_buy_ok" },
                lines = {
                    "All yours. Pleasure doing business.",
                    "Cash checks out - take it easy out there.",
                    "Solid pick. Anything else catch your eye?",
                },
            },
            {
                id = "dt_ex_trader_sell_warm",
                when = { topic = "trader_sell_ok", stance = "positive", requiresTokens = { "trade.net_abs" } },
                lines = {
                    "Always happy to buy off you - here's ${trade.net_abs}.",
                    "I can put that to good use. Counting out ${trade.net_abs} for you.",
                },
            },
            {
                id = "dt_ex_trader_sell_neg",
                when = { topic = "trader_sell_ok", stance = "negative", requiresTokens = { "trade.net_abs" } },
                lines = {
                    "Fine, I'll take it. Here's ${trade.net_abs} - don't spend it all in one town.",
                    "Here's ${trade.net_abs}. We're square.",
                },
            },
            {
                id = "dt_ex_trader_sell_ok",
                when = { topic = "trader_sell_ok", requiresTokens = { "trade.net_abs" } },
                lines = {
                    "I can move that - here's ${trade.net_abs}.",
                    "Fair enough. Counting out ${trade.net_abs} for you.",
                    "I'll find a buyer for it - here's your ${trade.net_abs}.",
                },
            },
            {
                id = "dt_ex_trader_walk_away",
                when = { topic = "trader_walk_away" },
                lines = {
                    "Fair enough - catch me on the next run if that changes.",
                    "No harm looking. Stay safe out there.",
                },
            },
            {
                id = "dt_ex_default",
                tier = "fallback",
                lines = {
                    "Deal's done. Anything else while my pack's open?",
                    "We're square. Let me know if you need anything else.",
                },
            },
        },

        ["dt.trader.trade_refusal"] = {
            {
                id = "dt_ref_player_no_cash_kin",
                when = { topic = "insufficient_funds", bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "trade.shortfall" } },
                lines = {
                    "You're about ${trade.shortfall} short, {listener.vocative} - throw something in to swap and we'll make it work.",
                },
            },
            {
                id = "dt_ref_player_no_cash_warm",
                when = { topic = "insufficient_funds", stance = "positive", requiresTokens = { "trade.shortfall" } },
                lines = {
                    "Looks like you're ${trade.shortfall} short on cash - got anything in your pack you want to barter instead?",
                },
            },
            {
                id = "dt_ref_player_no_cash_neg",
                when = { topic = "insufficient_funds", stance = "negative", requiresTokens = { "trade.shortfall" } },
                lines = {
                    "No charity out here. Come back with ${trade.shortfall} more or something worth trading.",
                },
            },
            {
                id = "dt_ref_player_no_cash",
                when = { topic = "insufficient_funds", requiresTokens = { "trade.shortfall" } },
                lines = {
                    "You're short on cash for that - need ${trade.shortfall} more, or throw something in to barter.",
                    "Not enough bills for the full tab - you're ${trade.shortfall} short. Want to swap goods instead?",
                },
            },
            {
                id = "dt_ref_trader_no_cash",
                when = { topic = "trader_insufficient_funds", requiresTokens = { "trade.trader_cash" } },
                lines = {
                    "I'd buy that off you, but I've only got ${trade.trader_cash} on me. Swap for something from my pack, or cut me slack on the rest?",
                    "My pockets only hold ${trade.trader_cash} right now - grab something from my stock to even it out, or let the difference slide.",
                },
            },
            {
                id = "dt_ref_trader_overweight",
                when = { topic = "trader_capacity_exceeded" },
                lines = {
                    "My pack's already busting at the seams - buy something off me or sell me a bigger bag before I can haul more.",
                    "Can't fit another pound in my pack right now. Take something off my hands or bring me a sturdier bag.",
                },
            },
            {
                id = "dt_ref_player_overweight",
                when = { topic = "player_capacity_exceeded" },
                lines = {
                    "You're already loaded down - drop some weight before trying to carry all that.",
                    "Your pack won't hold that much. Lighten your load first.",
                },
            },
            {
                id = "dt_ref_spoiled",
                when = { topic = "appetite_spoiled" },
                lines = {
                    "Get that rotten stuff away from my stock - I'm not poisoning my customers.",
                    "That's gone bad. Toss it before it ruins the rest of your pack.",
                },
            },
            {
                id = "dt_ref_tainted",
                when = { topic = "appetite_tainted" },
                lines = {
                    "That's tainted - boil it or dump it, I'm not putting it on my shelves.",
                },
            },
            {
                id = "dt_ref_poisoned",
                when = { topic = "appetite_poisoned" },
                lines = {
                    "Keep poisoned goods off my table. Not touching that.",
                },
            },
            {
                id = "dt_ref_damaged",
                when = { topic = "appetite_damaged" },
                lines = {
                    "That's too beat up to resell. Try a mechanic or scrapper if you want salvage value.",
                    "Way too busted for my customers - I need gear that still holds together.",
                },
            },
            {
                id = "dt_ref_overstocked",
                when = { topic = "appetite_overstocked" },
                lines = {
                    "I'm already stacked to the rafters with those - can't carry any more right now.",
                    "Got plenty of that sitting on my pack already. Try another trader or come back after I move some.",
                },
            },
            {
                id = "dt_ref_market_glut",
                when = { topic = "appetite_market_glut" },
                lines = {
                    "Market's flooded with those right now - folks have been dumping them all week. Try another town.",
                    "Can't give those away around here lately. Nobody's buying more until supply clears out.",
                },
            },
            {
                id = "dt_ref_quirk",
                when = { topic = "appetite_quirk_refused" },
                lines = {
                    "Keep the booze to yourself - I don't touch the stuff.",
                    "Not carrying liquor on my pack. Try a tavernkeeper or someone else.",
                },
            },
            {
                id = "dt_ref_suggest_specialist",
                when = { topic = "appetite_refused_suggest", requiresTokens = { "trade.suggested_specialist" } },
                lines = {
                    "Not really my line of work - try a {trade.suggested_specialist} instead.",
                    "I don't deal in that, but a {trade.suggested_specialist} would probably take it off your hands.",
                },
            },
            {
                id = "dt_ref_not_my_line",
                when = { topic = "appetite_refused" },
                lines = {
                    "Not really my line of work - try a general merchant or someone who deals in that.",
                    "Can't move that kind of gear on my route.",
                },
            },
            {
                id = "dt_ref_novelty",
                when = { topic = "appetite_novelty_refused" },
                lines = {
                    "Got no room for novelties on the road - maybe a pawnbroker or curio dealer wants it.",
                },
            },
            {
                id = "dt_ref_junk",
                when = { topic = "appetite_junk_refused" },
                lines = {
                    "I'm not paying good money for junk like that.",
                },
            },
            {
                id = "dt_ref_hostile_cutoff",
                when = { topic = "trader_hostile_cutoff", feelingFamily = "aversive" },
                lines = {
                    "Pack's closed to you after that mouth. Apologize or bring a peace offering before asking to trade.",
                    "Told you we're done. Make it right first, then maybe I'll open my pack again.",
                },
            },
            {
                id = "dt_ref_rotten_disgust",
                when = { topic = "appetite_rotten", feeling = "disgust" },
                lines = {
                    "Ugh - get that spoiled mess off my table before it stinks up the whole pack!",
                },
            },
            {
                id = "dt_ref_stock_shifted",
                when = { topic = "stock_shifted" },
                lines = {
                    "Hold on, my stock just shifted - take another look at what I've got.",
                },
            },
            {
                id = "dt_ref_default",
                tier = "fallback",
                lines = {
                    "Can't close that deal as it stands - let's adjust the offer and try again.",
                    "Something's off with that swap - check what we're both putting on the table.",
                },
            },
        },
    },
})
