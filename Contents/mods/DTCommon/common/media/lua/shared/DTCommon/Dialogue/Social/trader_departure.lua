-- DynamicTrading trader-flavored departure cadence, schedule Q&A,
-- hold extension, polite release, force-leave, storm-out, and incoming
-- departing-soon radio call Dialogue pools. Pure ASCII, 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

if Dialogue and type(Dialogue.RegisterKnownWhenKeys) == "function" then
    Dialogue.RegisterKnownWhenKeys({
        "scheduleKind",
        "scheduleStage",
        "scheduleStatus",
        "hasDestination",
        "hazardKind",
    })
end

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["dt.trader.departure.winding_down"] = {
            {
                id = "dt_dep_wind_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Starting to tally the ledger, friend - still got a little while if you want to barter.",
                    "Going to be cinching the cargo straps before too long, so look through the pack while it's open.",
                },
            },
            {
                id = "dt_dep_wind_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Checking inventory before we break down the stand - plenty of time left to trade.",
                    "Won't be parked at this curb forever, though my packs are still wide open for you.",
                },
            },
            {
                id = "dt_dep_wind_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Closing up my ledger soon - buy what you need or move along.",
                    "Not staying parked here all day. Packs get strapped soon.",
                },
            },
            {
                id = "dt_dep_wind_default",
                tier = "fallback",
                lines = {
                    "Starting to sort the crates for the road - still open for business a bit longer.",
                    "Tallying what's left in the packs before we get back on the highway.",
                },
            },
        },
        ["dt.trader.departure.packing_up"] = {
            {
                id = "dt_dep_pack_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Last call, friend - buckling down the packs and rolling out shortly.",
                    "Strapping the cargo tight now - grab whatever you need before we hit the blacktop.",
                },
            },
            {
                id = "dt_dep_pack_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Almost all packed up - speak up quick if you want one more swap.",
                    "Latching the supply cases down now - heading out in just a few minutes.",
                },
            },
            {
                id = "dt_dep_pack_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Packs are going shut right now. Last chance to spend or walk.",
                    "Buckling up cargo - we're out of here in minutes.",
                },
            },
            {
                id = "dt_dep_pack_default",
                tier = "fallback",
                lines = {
                    "Strapping the packs down now - rolling back onto the highway shortly.",
                    "Last call at the counter before this caravan pulls out.",
                },
            },
        },
        ["dt.trader.departure.rolling_out"] = {
            {
                id = "dt_dep_roll_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Packs are strapped and the highway's calling - good trading with you, friend.",
                    "Caravan's rolling out now. Keep your walkie charged and stay safe.",
                },
            },
            {
                id = "dt_dep_roll_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Moving on to the next stop - catch us on the highway band when you need gear.",
                    "That's our window - hitting the road before dark. Fair trades to you.",
                },
            },
            {
                id = "dt_dep_roll_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Shop's closed. Caravan's moving out.",
                    "Packs are latched - we're rolling down the road.",
                },
            },
            {
                id = "dt_dep_roll_default",
                tier = "fallback",
                lines = {
                    "Time to push on to the next settlement - caravan's moving out.",
                    "Cargo's secured, boots on blacktop - see you on the next circuit.",
                },
            },
        },
        ["dt.trader.departure.ask_reply"] = {
            {
                id = "dt_dep_ask_dest_friend",
                tier = "normal",
                when = { bondClass = "friend", hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Keeping the packs open {slot.time_phrase}, friend - then we're hauling on toward {slot.destination}.",
                    "Staying put {slot.time_phrase} before running this cargo over to {slot.destination}.",
                },
            },
            {
                id = "dt_dep_ask_dest_pos",
                tier = "normal",
                when = { stance = "positive", hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Got about {slot.time_phrase} before we strap the packs and head for {slot.destination}.",
                    "Planning to roll out in {slot.time_phrase} - next trading stop is {slot.destination}.",
                },
            },
            {
                id = "dt_dep_ask_dest_neu",
                tier = "normal",
                when = { hasDestination = true },
                requiresTokens = { "slot.time_phrase", "slot.destination" },
                lines = {
                    "Staying parked {slot.time_phrase}, then hauling down the road to {slot.destination}.",
                    "Packs stay open {slot.time_phrase} before we push on to {slot.destination}.",
                },
            },
            {
                id = "dt_dep_ask_neg",
                tier = "normal",
                when = { stance = "negative" },
                requiresTokens = { "slot.time_phrase" },
                lines = {
                    "Rolling out in {slot.time_phrase}. My route ledger isn't for your eyes.",
                    "About {slot.time_phrase} left - and I don't advertise my next stop to folks I don't trust.",
                },
            },
            {
                id = "dt_dep_ask_resident",
                tier = "override",
                when = { scheduleStatus = "resident" },
                lines = {
                    "I run the permanent trading post right here - not rolling anywhere.",
                    "This counter stays open right in town; no caravan route to chase.",
                },
            },
            {
                id = "dt_dep_ask_time",
                tier = "normal",
                requiresTokens = { "slot.time_phrase" },
                lines = {
                    "Keeping the packs open {slot.time_phrase} before we roll back onto the highway.",
                    "Got {slot.time_phrase} left at this stop before we pack up and move on.",
                },
            },
            {
                id = "dt_dep_ask_default",
                tier = "fallback",
                lines = {
                    "Packs are open right now - staying put a little while before we work the next stretch of highway.",
                    "Hanging around long enough to move some stock, then back on the road.",
                },
            },
        },
        ["dt.trader.departure.extend_accept"] = {
            {
                id = "dt_dep_ext_ok_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "For a good customer like you? Sure - I'll hold the caravan an extra hour.",
                    "Alright, friend, I'll leave the packs unstrapped a little longer for you.",
                },
            },
            {
                id = "dt_dep_ext_ok_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Deal - I can stall departure an extra hour if you're bringing business.",
                    "Fair enough - holding at this spot a bit longer before we roll out.",
                },
            },
            {
                id = "dt_dep_ext_ok_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "One extra hour, no more. Make it worth the delay.",
                    "Fine - I'll hold the packs open a bit longer, once.",
                },
            },
            {
                id = "dt_dep_ext_ok_default",
                tier = "fallback",
                lines = {
                    "Copy that - I can give you an extra hour before this caravan moves on.",
                    "Alright, holding off departure a little longer - don't leave us waiting empty-handed.",
                },
            },
        },
        ["dt.trader.departure.extend_refuse"] = {
            {
                id = "dt_dep_ext_no_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Sorry, friend - already stretched my route clock as far as it goes.",
                    "Got another settlement expecting cargo before dark - can't delay again.",
                },
            },
            {
                id = "dt_dep_ext_no_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Can't hold the caravan any longer - have to make the next town before dusk.",
                    "Already pushed back our departure once - we've got miles to cover.",
                },
            },
            {
                id = "dt_dep_ext_no_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "My caravan doesn't run on your clock. We're leaving on schedule.",
                    "Not burning more daylight waiting on you.",
                },
            },
            {
                id = "dt_dep_ext_no_default",
                tier = "fallback",
                lines = {
                    "Can't push the schedule back any further - cargo has to move.",
                    "No more delays - we're strapping down and rolling out on time.",
                },
            },
        },
        ["dt.trader.departure.bad_mood"] = {
            {
                id = "dt_dep_bad_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Never figured you'd talk to me like that. Strapping the packs - we're rolling out!",
                    "Shop's closed and we're done talking. Crew, pack it up - we're moving!",
                },
            },
            {
                id = "dt_dep_bad_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "That's the last straw - closing the ledger and pulling out.",
                    "Don't need your money bad enough to take that mouth. Caravan's leaving.",
                },
            },
            {
                id = "dt_dep_bad_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Packs shut! Crew, saddle up - we're done dealing with this loudmouth!",
                    "Trade's over and so is this stop. Moving out before I lose my temper!",
                },
            },
            {
                id = "dt_dep_bad_default",
                tier = "fallback",
                lines = {
                    "Ledger's closed - grab the crates, crew, we're getting out of here!",
                    "Had enough of this. Packs are strapped and this caravan is rolling!",
                },
            },
        },
        ["dt.trader.departure.opening_urgent"] = {
            {
                id = "dt_dep_open_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Caught me buckling the last strap, friend - need a quick swap before we roll?",
                    "Just about to pull out onto the highway, though I've got a minute for you.",
                },
            },
            {
                id = "dt_dep_open_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Good timing - packs are almost locked down for departure. What are you buying?",
                    "Rolling out in a few minutes - talk fast if you want to look through my stock.",
                },
            },
            {
                id = "dt_dep_open_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Packs are half-strapped and I'm leaving. Make it quick.",
                    "Literally pulling out - buy something fast or step aside.",
                },
            },
            {
                id = "dt_dep_open_default",
                tier = "fallback",
                lines = {
                    "Just about to strap the packs and roll out - what do you need?",
                    "Caught us right before departure - got a quick minute before we hit the road.",
                },
            },
        },
        ["dt.trader.rv_call_departing_soon"] = {
            {
                id = "dt_rv_dep_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Hey friend, just a heads-up on the walkie - we're strapping the packs down soon if you're still coming out.",
                    "Still waiting at your coordinates, friend, though we're about ready to roll out if you got tied up.",
                },
            },
            {
                id = "dt_rv_dep_pos",
                tier = "normal",
                when = { stance = "positive" },
                lines = {
                    "Radio check - we're starting to pack up at our meet spot. You still headed out to trade?",
                    "Almost out of waiting window at your pin - let me know if you're on your way.",
                },
            },
            {
                id = "dt_rv_dep_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Final call on this band - packs go on our backs in a few minutes and we're gone.",
                    "Not sitting in the open much longer. Speak up or we're rolling out.",
                },
            },
            {
                id = "dt_rv_dep_default",
                tier = "fallback",
                lines = {
                    "Heads-up over the air - we're packing up at the rendezvous spot soon. Still coming out?",
                    "Wrapping up our wait at your coordinates shortly - copy back if you need us to hold.",
                },
            },
        },
        ["dt.trader.rv_call_on_my_way_dep"] = {
            {
                id = "dt_rv_dep_omw_friend",
                tier = "normal",
                when = { bondClass = "friend" },
                lines = {
                    "Copy that, friend - hustle on over, keeping one pack unstrapped for you.",
                    "Good copy - keeping the radio live right here while you head out.",
                },
            },
            {
                id = "dt_rv_dep_omw_neg",
                tier = "normal",
                when = { stance = "negative" },
                lines = {
                    "Better move fast - packs are halfway strapped already.",
                    "Make it quick. Not standing out here in the open much longer.",
                },
            },
            {
                id = "dt_rv_dep_omw_default",
                tier = "fallback",
                lines = {
                    "Copy that - hustle up, packs are already halfway strapped.",
                    "Good copy - keeping the channel open while you make your way over.",
                },
            },
        },
    },
})

return Dialogue
