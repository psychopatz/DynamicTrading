-- DynamicTrading contextual, leverage-grounded haggling dialogue pack.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice, pure ASCII).
-- Zero raw system counters like "(Patience 2/3)" in spoken NPC dialogue.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.haggle_empty_counter"] = {
            {
                id = "dt_haggle_empty_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Show me what you're picking out first, {listener.vocative}, then we'll square up the price.",
                    "Put the gear on the table first, {listener.vocative} - I'll treat you right once I see the pile.",
                },
            },
            {
                id = "dt_haggle_empty_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Put what you're eyeing on the table first, then we can talk numbers.",
                    "Let's see what you're buying or trading before we start shaving prices.",
                },
            },
            {
                id = "dt_haggle_empty_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Discount on what? Put something on the counter first.",
                    "You haven't picked a single thing yet. Show me the deal first.",
                },
            },
            {
                id = "dt_haggle_empty_default",
                tier = "fallback",
                lines = {
                    "Put something on the table first, then we'll talk numbers.",
                    "Pick out what you want or what you're trading - I don't haggle over thin air.",
                    "Line up the goods on the counter and make me an offer.",
                },
            },
        },

        ["dt.trader.haggle_radio_blocked"] = {
            {
                id = "dt_haggle_radio_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Hold off on bargaining till I'm standing in front of you, {listener.vocative}.",
                    "We can work out a fair deal in person, {listener.vocative} - not over walkie static.",
                },
            },
            {
                id = "dt_haggle_radio_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Happy to talk deals once we're face to face - hard to judge gear over the radio.",
                    "Catch me in person and we can work the numbers out properly.",
                },
            },
            {
                id = "dt_haggle_radio_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Don't waste my battery trying to haggle over the airwaves.",
                    "Not talking discounts over static. Show up in person or clear the channel.",
                },
            },
            {
                id = "dt_haggle_radio_default",
                tier = "fallback",
                lines = {
                    "Wait till we're face to face before trying to talk me down.",
                    "I don't haggle over static. Meet me on the road and we'll look over the packs.",
                },
            },
        },

        ["dt.trader.haggle_accepted"] = {
            {
                id = "dt_haggle_acc_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "pct" } },
                lines = {
                    "For you, {listener.vocative}? Consider it {pct}% better on this lot.",
                    "Always got room to bend for you, {listener.vocative} - {pct}% in your favor.",
                },
            },
            {
                id = "dt_haggle_acc_wanted_item",
                when = { topic = "wanted", requiresTokens = { "pct", "wanted_item" } },
                lines = {
                    "Bringing me {wanted_item}? Fair enough - I'll give you {pct}% better on this deal.",
                    "Been hunting {wanted_item} all week. Tell you what, {pct}% in your favor on this lot.",
                },
            },
            {
                id = "dt_haggle_acc_wanted",
                when = { topic = "wanted", requiresTokens = { "pct" } },
                lines = {
                    "You're bringing gear I actually need - alright, {pct}% better on this lot.",
                    "Hard to say no when you're filling a real gap in my pack. {pct}% in your favor.",
                },
            },
            {
                id = "dt_haggle_acc_specialty",
                when = { topic = "specialty", requiresTokens = { "pct" } },
                lines = {
                    "That's right in my wheelhouse. Alright, I can bend {pct}% on this deal.",
                    "Good stock for my line of work - {pct}% better, you've got a deal.",
                },
            },
            {
                id = "dt_haggle_acc_bulk",
                when = { topic = "bulk", requiresTokens = { "pct" } },
                lines = {
                    "You're moving serious weight off my hands - alright, {pct}% better on the whole lot.",
                    "Big order like that saves me miles of hauling. {pct}% in your favor, deal.",
                },
            },
            {
                id = "dt_haggle_acc_surplus",
                when = { topic = "surplus", requiresTokens = { "pct" } },
                lines = {
                    "Got plenty of that sitting in my pack anyway - alright, {pct}% better.",
                    "Rather move the extra stock now than carry it another county. {pct}% it is.",
                },
            },
            {
                id = "dt_haggle_acc_cash",
                when = { topic = "cash_needed", requiresTokens = { "pct" } },
                lines = {
                    "Could use the cash on hand right now. Alright, {pct}% off - you caught me at a good time.",
                    "Hard bills talk out here. Give me cash on the barrel and I'll shave {pct}% off.",
                },
            },
            {
                id = "dt_haggle_acc_warm",
                when = { feelingFamily = "positive", requiresTokens = { "pct" } },
                lines = {
                    "You've been good business - {pct}% better for you, just keep it between us.",
                    "For a steady customer? Alright, {pct}% in your favor.",
                },
            },
            {
                id = "dt_haggle_acc_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "pct" } },
                lines = {
                    "Fine - {pct}% better just to finish this and move on.",
                    "Take your {pct}% cut and let's wrap this up.",
                },
            },
            {
                id = "dt_haggle_acc_default",
                tier = "fallback",
                when = { requiresTokens = { "pct" } },
                lines = {
                    "Alright, {pct}% better on this deal - you drive a hard bargain.",
                    "Fair enough, I can live with {pct}% on this counter.",
                    "You win - {pct}% in your favor on this lot.",
                },
            },
        },

        ["dt.trader.haggle_counter"] = {
            {
                id = "dt_haggle_cnt_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "counter_pct" } },
                lines = {
                    "Even for you, {listener.vocative}, that's a bit steep - meet me at {counter_pct}%?",
                    "I've got road costs to cover too, {listener.vocative}. Best I can stretch is {counter_pct}%.",
                },
            },
            {
                id = "dt_haggle_cnt_shortage",
                when = { topic = "shortage", requiresTokens = { "counter_pct" } },
                lines = {
                    "Supplies like that are scarce right now. Best I can bend is {counter_pct}%.",
                    "Everyone up the highway is paying top dollar for this. Meet me at {counter_pct}% or no deal.",
                },
            },
            {
                id = "dt_haggle_cnt_tight_cash",
                when = { topic = "tight_cash", requiresTokens = { "counter_pct" } },
                lines = {
                    "My cash box is already thin today. I can stretch {counter_pct}%, not a dime more.",
                    "Can't bleed my wallet dry out here - meet me at {counter_pct}%.",
                },
            },
            {
                id = "dt_haggle_cnt_shrewd",
                when = { topic = "shrewd", requiresTokens = { "counter_pct" } },
                lines = {
                    "Nice try, but I know what this stuff moves for. {counter_pct}% - take it or leave it.",
                    "Too rich for my blood. Split the difference at {counter_pct}% and we shake on it.",
                },
            },
            {
                id = "dt_haggle_cnt_warm",
                when = { feelingFamily = "positive", requiresTokens = { "counter_pct" } },
                lines = {
                    "Can't quite swing that much, friend, but I can meet you at {counter_pct}%.",
                    "Meet me halfway at {counter_pct}% and we'll call it square.",
                },
            },
            {
                id = "dt_haggle_cnt_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "counter_pct" } },
                lines = {
                    "Don't push it. {counter_pct}% is my ceiling - take it or pay the tag.",
                    "I'll give you {counter_pct}% and not a fraction more.",
                },
            },
            {
                id = "dt_haggle_cnt_default",
                tier = "fallback",
                when = { requiresTokens = { "counter_pct" } },
                lines = {
                    "Too steep. Meet me at {counter_pct}% and we've got a deal.",
                    "Can't go that far, but I'll meet you halfway at {counter_pct}%.",
                    "Push it down to {counter_pct}% and I'll shake on it.",
                },
            },
        },

        ["dt.trader.haggle_counter_accepted"] = {
            {
                id = "dt_haggle_cnt_acc_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false, requiresTokens = { "pct" } },
                lines = {
                    "Good deal, {listener.vocative} - {pct}% locked in on this counter.",
                    "Knew we'd land on something fair, {listener.vocative}. {pct}% it is.",
                },
            },
            {
                id = "dt_haggle_cnt_acc_warm",
                when = { feelingFamily = "positive", requiresTokens = { "pct" } },
                lines = {
                    "Always a pleasure working with you - {pct}% is on the board.",
                    "Glad we met in the middle, friend. {pct}% locked in.",
                },
            },
            {
                id = "dt_haggle_cnt_acc_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "pct" } },
                lines = {
                    "Smart choice. {pct}% is locked - finish the trade.",
                    "About time. {pct}% on the board, now let's move.",
                },
            },
            {
                id = "dt_haggle_cnt_acc_default",
                tier = "fallback",
                when = { requiresTokens = { "pct" } },
                lines = {
                    "Glad we could meet in the middle - {pct}% locked in on this counter.",
                    "Pleasure doing business. {pct}% it is - finish up whenever you're ready.",
                    "Fair compromise. {pct}% is on the board.",
                },
            },
        },

        ["dt.trader.haggle_rejected"] = {
            {
                id = "dt_haggle_rej_warn_greedy",
                when = { topic = "greedy_warning" },
                lines = {
                    "That's an insult, not an offer. One more lowball like that and prices stay nailed down.",
                    "You're pushing your luck hard. Try that again and we're done talking discounts.",
                },
            },
            {
                id = "dt_haggle_rej_warn_any",
                when = { topic = "last_warning" },
                lines = {
                    "You're wearing my patience thin - one more push and sticker price stands.",
                    "I'm about done haggling. Make a serious offer or pay what's on the tag.",
                },
            },
            {
                id = "dt_haggle_rej_shortage",
                when = { topic = "shortage" },
                lines = {
                    "Stuff like that's in short supply all over Knox. Price stays where it is.",
                    "Not cutting my margin on scarce goods - next town over will pay full sticker.",
                },
            },
            {
                id = "dt_haggle_rej_tight_cash",
                when = { topic = "tight_cash" },
                lines = {
                    "Can't afford to give away extra cash right now. Numbers stay put.",
                    "My cash box is too light for favors today.",
                },
            },
            {
                id = "dt_haggle_rej_low_trust",
                when = { topic = "low_trust" },
                lines = {
                    "Barely know you yet. Build some steady business with me first, then we'll talk breaks.",
                    "Discounts are for folks I actually trust on this road. Full price for now.",
                },
            },
            {
                id = "dt_haggle_rej_shrewd",
                when = { topic = "shrewd" },
                lines = {
                    "I didn't survive out here by giving away my margin. Try bringing something I actually need.",
                    "Not a chance at that number. Sweeten the pile or pay the tag.",
                },
            },
            {
                id = "dt_haggle_rej_greedy",
                when = { topic = "greedy" },
                lines = {
                    "You're practically asking me to rob myself. Not happening.",
                    "Way out of line. Bring a real offer to the counter.",
                },
            },
            {
                id = "dt_haggle_rej_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Can't go that low even for you, {listener.vocative} - my margins are razor thin.",
                    "Easy there, {listener.vocative} - I still have to restock this pack down the road.",
                },
            },
            {
                id = "dt_haggle_rej_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Sorry, friend - that cut's too deep for this run. Try a smaller ask.",
                    "Wish I could help you there, but I'd lose money on that number.",
                },
            },
            {
                id = "dt_haggle_rej_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Not a chance. Pay what's on the tag or walk.",
                    "Save your breath - I'm not cutting prices for you.",
                },
            },
            {
                id = "dt_haggle_rej_default",
                tier = "fallback",
                lines = {
                    "Can't budge on that. Try a fairer ask or throw in something I'm looking for.",
                    "No deal at that cut - margins are already tight on the road.",
                    "Too steep for me. Sticker price holds unless you sweeten the pot.",
                },
            },
        },

        ["dt.trader.haggle_walkaway"] = {
            {
                id = "dt_haggle_walk_greedy",
                when = { topic = "greedy" },
                lines = {
                    "Enough of the lowballing. Sticker price stands - take it or leave it.",
                    "I'm done wasting breath with a chiseler. Full price only from here on.",
                },
            },
            {
                id = "dt_haggle_walk_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Alright, {listener.vocative}, that's enough bargaining for one day - tag price stands.",
                    "No more haggling today, {listener.vocative}. Buy what you need at regular price.",
                },
            },
            {
                id = "dt_haggle_walk_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Alright, friend, I'm calling time on the haggling. Numbers stay as marked today.",
                    "We're going in circles - let's just stick to tag price for this stop.",
                },
            },
            {
                id = "dt_haggle_walk_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Done listening to you. Full sticker price or get away from my pack.",
                    "That's it - not another word about discounts. Pay full price or leave.",
                },
            },
            {
                id = "dt_haggle_walk_default",
                tier = "fallback",
                lines = {
                    "Enough. Prices are final for today - buy at the tag or move along.",
                    "We're done haggling. Numbers are locked for the rest of this stop.",
                },
            },
        },

        ["dt.trader.haggle_locked"] = {
            {
                id = "dt_haggle_locked_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Done negotiating for today, {listener.vocative} - prices stay where they are.",
                    "Already called it on discounts today, {listener.vocative}.",
                },
            },
            {
                id = "dt_haggle_locked_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Prices are firm for the rest of this visit, friend - maybe next stop.",
                    "No more wiggle room left today, sorry.",
                },
            },
            {
                id = "dt_haggle_locked_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "I already told you: full price or walk.",
                    "Quit asking. Numbers aren't moving.",
                },
            },
            {
                id = "dt_haggle_locked_default",
                tier = "fallback",
                lines = {
                    "Already gave you my final word on prices today.",
                    "No more haggling today - the numbers on the counter are final.",
                },
            },
        },
    },
})
