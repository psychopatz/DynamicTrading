-- DynamicTrading contextual, leverage-grounded haggling dialogue pack.
-- Self-registering pure-data Lua Dialogue pack (1993 Knox Country voice, pure ASCII).
-- Rich multi-variant pools spanning economic leverage, player/trader haggle traits
-- (Silver Tongue, Awkward Haggler, Shrewd, Generous), repeat streaks, and moods.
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
                    "Hard to cut you a break on thin air, {listener.vocative}. Line up what you need first.",
                },
            },
            {
                id = "dt_haggle_empty_warm",
                when = { feelingFamily = "positive" },
                lines = {
                    "Put what you're eyeing on the table first, then we can talk numbers.",
                    "Let's see what you're buying or trading before we start shaving prices.",
                    "Stack the goods up on the counter first, friend - then make me an offer.",
                },
            },
            {
                id = "dt_haggle_empty_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Discount on what? Put something on the counter first.",
                    "You haven't picked a single thing yet. Show me the deal first.",
                    "I don't bargain over empty hands. Pick your gear or move on.",
                },
            },
            {
                id = "dt_haggle_empty_default",
                tier = "fallback",
                lines = {
                    "Put something on the table first, then we'll talk numbers.",
                    "Pick out what you want or what you're trading - I don't haggle over thin air.",
                    "Line up the goods on the counter and make me an offer.",
                    "Show me what's actually moving across this table before asking for a cut.",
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
                    "Can't say no to family out here, {listener.vocative}. Take {pct}% better on the whole deal.",
                },
            },
            {
                id = "dt_haggle_acc_silver_tongue",
                when = { topic = "silver_tongue", requiresTokens = { "pct" } },
                lines = {
                    "Hell, you could talk a starving man out of his last can of beans. {pct}% better - take it before I change my mind.",
                    "Smooth talker, aren't you? Alright, {pct}% in your favor on this lot - you earned it.",
                    "You've got a way with words, I'll give you that. {pct}% better on the counter, deal.",
                    "Should've known better than to let you bend my ear. Fine, {pct}% in your favor.",
                    "Used to sell cars before all this, didn't you? Alright, {pct}% off - shake on it.",
                },
            },
            {
                id = "dt_haggle_acc_easy_mark",
                when = { topic = "easy_mark", requiresTokens = { "pct" } },
                lines = {
                    "Uh... yeah, alright, {pct}% sounds fair enough - I guess I wasn't using it anyway.",
                    "You really think it's worth {pct}% less? Fine, fine, take the deal before I overthink it.",
                    "I'm terrible at this part of the job. {pct}% better for you, let's just wrap it up.",
                    "Sure, {pct}% in your favor - just don't tell the rest of the crew I folded that fast.",
                },
            },
            {
                id = "dt_haggle_acc_generous",
                when = { topic = "generous", requiresTokens = { "pct" } },
                lines = {
                    "No sense squeezing folks when we're all surviving the same mess. {pct}% better for you.",
                    "Live and let live - I'll knock {pct}% your way on this lot.",
                    "You caught me in a generous mood. Take {pct}% in your favor and stay safe out there.",
                    "Sure thing - {pct}% better on the counter. Good karma's worth more than a few bills.",
                },
            },
            {
                id = "dt_haggle_acc_streak",
                when = { topic = "streak", requiresTokens = { "pct" } },
                lines = {
                    "You always deal straight with me - {pct}% better on the pile, no argument.",
                    "A fair customer every single stop. {pct}% in your favor, glad to keep your business.",
                    "You don't play games at my counter. Take {pct}% better - loyal folks get loyal prices.",
                },
            },
            {
                id = "dt_haggle_acc_wanted_item",
                when = { topic = "wanted", requiresTokens = { "pct", "wanted_item" } },
                lines = {
                    "Bringing me {wanted_item}? Fair enough - I'll give you {pct}% better on this deal.",
                    "Been hunting {wanted_item} all week. Tell you what, {pct}% in your favor on this lot.",
                    "You actually dug up {wanted_item}? Alright, {pct}% better across the board - you saved my run.",
                },
            },
            {
                id = "dt_haggle_acc_wanted",
                when = { topic = "wanted", requiresTokens = { "pct" } },
                lines = {
                    "You're bringing gear I actually need - alright, {pct}% better on this lot.",
                    "Hard to say no when you're filling a real gap in my pack. {pct}% in your favor.",
                    "That's the exact stuff folks up the highway are begging for. {pct}% better, deal.",
                },
            },
            {
                id = "dt_haggle_acc_specialty",
                when = { topic = "specialty", requiresTokens = { "pct" } },
                lines = {
                    "That's right in my wheelhouse. Alright, I can bend {pct}% on this deal.",
                    "Good stock for my line of work - {pct}% better, you've got a deal.",
                    "Quality goods in my specialty always buy a little wiggle room. {pct}% in your favor.",
                    "I can turn that around quick in the next town. Alright, {pct}% better on this counter.",
                },
            },
            {
                id = "dt_haggle_acc_bulk",
                when = { topic = "bulk", requiresTokens = { "pct" } },
                lines = {
                    "You're moving serious weight off my hands - alright, {pct}% better on the whole lot.",
                    "Big order like that saves me miles of hauling. {pct}% in your favor, deal.",
                    "Wholesale volume gets wholesale courtesy. Take {pct}% better on the pile.",
                    "Clearing that much shelf space in one stop? You earned {pct}% in your favor.",
                },
            },
            {
                id = "dt_haggle_acc_surplus",
                when = { topic = "surplus", requiresTokens = { "pct" } },
                lines = {
                    "Got plenty of that sitting in my pack anyway - alright, {pct}% better.",
                    "Rather move the extra stock now than carry it another county. {pct}% it is.",
                    "My pack's sagging with extra stock right now. Take {pct}% better and lighten my load.",
                    "Warehouse back home is overflowing with that stuff. {pct}% in your favor, easy.",
                },
            },
            {
                id = "dt_haggle_acc_cash",
                when = { topic = "cash_needed", requiresTokens = { "pct" } },
                lines = {
                    "Could use the cash on hand right now. Alright, {pct}% off - you caught me at a good time.",
                    "Hard bills talk out here. Give me cash on the barrel and I'll shave {pct}% off.",
                    "My cash box is light today and bills move faster than crates. {pct}% off, done.",
                },
            },
            {
                id = "dt_haggle_acc_warm",
                when = { feelingFamily = "positive", requiresTokens = { "pct" } },
                lines = {
                    "You've been good business - {pct}% better for you, just keep it between us.",
                    "For a steady customer? Alright, {pct}% in your favor.",
                    "Good doing business with somebody reliable. Take {pct}% better on this lot.",
                    "Can't turn down a friend over a few bucks. {pct}% better, consider it locked.",
                },
            },
            {
                id = "dt_haggle_acc_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "pct" } },
                lines = {
                    "Fine - {pct}% better just to finish this and move on.",
                    "Take your {pct}% cut and let's wrap this up.",
                    "Alright, {pct}% - grab your gear and get out of my hair.",
                    "Not worth arguing over. {pct}% better, now pay up and move along.",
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
                    "Tell you what, {pct}% better and we shake on it right now.",
                    "Margins still hold at {pct}% - you've got yourself a deal.",
                    "Can't fault a sharp offer. {pct}% in your favor, let's ring it up.",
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
                id = "dt_haggle_cnt_bad_haggler",
                when = { topic = "bad_haggler", requiresTokens = { "counter_pct" } },
                lines = {
                    "You're really not great at this, are you? Look, I'll throw you {counter_pct}% just to end the awkwardness.",
                    "That pitch needs work, friend. Best I can give you is {counter_pct}%.",
                    "Heh... alright, I'll take pity on that offer. Meet me at {counter_pct}%.",
                },
            },
            {
                id = "dt_haggle_cnt_shortage",
                when = { topic = "shortage", requiresTokens = { "counter_pct" } },
                lines = {
                    "Supplies like that are scarce right now. Best I can bend is {counter_pct}%.",
                    "Everyone up the highway is paying top dollar for this. Meet me at {counter_pct}% or no deal.",
                    "Try finding that cheaper anywhere in Knox right now. I'll go {counter_pct}%, tops.",
                },
            },
            {
                id = "dt_haggle_cnt_tight_cash",
                when = { topic = "tight_cash", requiresTokens = { "counter_pct" } },
                lines = {
                    "My cash box is already thin today. I can stretch {counter_pct}%, not a dime more.",
                    "Can't bleed my wallet dry out here - meet me at {counter_pct}%.",
                    "Still got three more stops before I restock bills. {counter_pct}% is my ceiling.",
                },
            },
            {
                id = "dt_haggle_cnt_shrewd",
                when = { topic = "shrewd", requiresTokens = { "counter_pct" } },
                lines = {
                    "Nice try, but I know what this stuff moves for. {counter_pct}% - take it or leave it.",
                    "Too rich for my blood. Split the difference at {counter_pct}% and we shake on it.",
                    "I wasn't born yesterday. {counter_pct}% is as far as my pencil bends.",
                    "You're aiming high - let's land somewhere real like {counter_pct}%.",
                },
            },
            {
                id = "dt_haggle_cnt_warm",
                when = { feelingFamily = "positive", requiresTokens = { "counter_pct" } },
                lines = {
                    "Can't quite swing that much, friend, but I can meet you at {counter_pct}%.",
                    "Meet me halfway at {counter_pct}% and we'll call it square.",
                    "Wish I could go all the way there - how about {counter_pct}% instead?",
                },
            },
            {
                id = "dt_haggle_cnt_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "counter_pct" } },
                lines = {
                    "Don't push it. {counter_pct}% is my ceiling - take it or pay the tag.",
                    "I'll give you {counter_pct}% and not a fraction more.",
                    "Quit pushing your luck. {counter_pct}% or we're done talking.",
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
                    "You're close, just a little greedy - call it {counter_pct}% and we're square.",
                    "I'll split the middle with you at {counter_pct}%. Sound fair?",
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
                    "See? Everybody walks away happy. {pct}% on the lot.",
                },
            },
            {
                id = "dt_haggle_cnt_acc_aversive",
                when = { feelingFamily = "aversive", requiresTokens = { "pct" } },
                lines = {
                    "Smart choice. {pct}% is locked - finish the trade.",
                    "About time. {pct}% on the board, now let's move.",
                    "Good. {pct}% it is - wrap it up.",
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
                    "Now that's sensible trading - {pct}% locked in.",
                    "Handshake deal at {pct}%. Let's move the goods.",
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
                    "Keep throwing numbers like that at me and I'll nail the price tag to the crate.",
                },
            },
            {
                id = "dt_haggle_rej_warn_any",
                when = { topic = "last_warning" },
                lines = {
                    "You're wearing my patience thin - one more push and sticker price stands.",
                    "I'm about done haggling. Make a serious offer or pay what's on the tag.",
                    "Last chance to be reasonable before I close the ledger on discounts.",
                },
            },
            {
                id = "dt_haggle_rej_bad_haggler",
                when = { topic = "bad_haggler" },
                lines = {
                    "That's... not really how bargaining works, friend. Sticker price stays put.",
                    "You're talking yourself into a worse deal here. No chance at that number.",
                    "Did you just try to haggle by insulting my stock? Yeah, full price stands.",
                    "Come back with a smoother pitch or a better pile - not budging on that.",
                },
            },
            {
                id = "dt_haggle_rej_shortage",
                when = { topic = "shortage" },
                lines = {
                    "Stuff like that's in short supply all over Knox. Price stays where it is.",
                    "Not cutting my margin on scarce goods - next town over will pay full sticker.",
                    "Half the county is hunting for this right now. No discounts today.",
                },
            },
            {
                id = "dt_haggle_rej_tight_cash",
                when = { topic = "tight_cash" },
                lines = {
                    "Can't afford to give away extra cash right now. Numbers stay put.",
                    "My cash box is too light for favors today.",
                    "I'm running too lean on bills to sweeten this payout.",
                },
            },
            {
                id = "dt_haggle_rej_low_trust",
                when = { topic = "low_trust" },
                lines = {
                    "Barely know you yet. Build some steady business with me first, then we'll talk breaks.",
                    "Discounts are for folks I actually trust on this road. Full price for now.",
                    "Strangers pay what's on the tag. Earn some goodwill first.",
                },
            },
            {
                id = "dt_haggle_rej_shrewd",
                when = { topic = "shrewd" },
                lines = {
                    "I didn't survive out here by giving away my margin. Try bringing something I actually need.",
                    "Not a chance at that number. Sweeten the pile or pay the tag.",
                    "You're going to have to do a lot better than that to get past me.",
                    "My numbers are already sharper than a butcher's knife. No deal.",
                },
            },
            {
                id = "dt_haggle_rej_greedy",
                when = { topic = "greedy" },
                lines = {
                    "You're practically asking me to rob myself. Not happening.",
                    "Way out of line. Bring a real offer to the counter.",
                    "You want me to haul this across zombie country for free? Forget it.",
                    "Laughable offer. Try something that doesn't bleed me dry.",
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
                    "Got to say no on that one, friend - try easing back a bit.",
                },
            },
            {
                id = "dt_haggle_rej_aversive",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Not a chance. Pay what's on the tag or walk.",
                    "Save your breath - I'm not cutting prices for you.",
                    "Full price. Take it or get lost.",
                },
            },
            {
                id = "dt_haggle_rej_default",
                tier = "fallback",
                lines = {
                    "Can't budge on that. Try a fairer ask or throw in something I'm looking for.",
                    "No deal at that cut - margins are already tight on the road.",
                    "Too steep for me. Sticker price holds unless you sweeten the pot.",
                    "Not moving on that number. Add some volume or bring me wanted gear.",
                    "No dice. You'll need a more reasonable ask than that.",
                },
            },
        },

        ["dt.trader.haggle_walkaway"] = {
            {
                id = "dt_haggle_walk_bad_haggler",
                when = { topic = "bad_haggler" },
                lines = {
                    "Alright, stop talking before you give me a headache. Sticker price only.",
                    "Clearly bargaining isn't your strong suit. Numbers are locked for today.",
                },
            },
            {
                id = "dt_haggle_walk_greedy",
                when = { topic = "greedy" },
                lines = {
                    "Enough of the lowballing. Sticker price stands - take it or leave it.",
                    "I'm done wasting breath with a chiseler. Full price only from here on.",
                    "Try robbing somebody else's margin. Prices are nailed shut today.",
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
                    "No hard feelings, friend, just done negotiating for this visit.",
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
                    "My patience is tapped out. Sticker price stands from here.",
                    "Closing the ledger on discounts today. Take the tag price or catch me next run.",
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
                    "Prices are locked for this stop. Try again next time we cross paths.",
                    "Ledger's closed on discounts for today.",
                },
            },
        },
    },
})

return true
