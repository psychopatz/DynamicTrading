-- DynamicTrading trader & caravan-guard in-character out-of-scope deflections (E8B).
-- Pure-data Lua Dialogue pack extending `social.action.out_of_scope` across
-- radio vs. in_person x voiceRegister x feelingFamily.
-- Pure ASCII ('-'), 1993 Knox Country voice, zero forbidden RPG slang.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["social.action.out_of_scope"] = {
            -- Radio x trader/guard x voiceRegister x feelingFamily
            {
                id = "dt_oos_radio_trader_aversive",
                when = { channel = "radio", role = "trader", feelingFamily = "aversive" },
                lines = {
                    "You've got a supply runner on the airwaves, {listener.vocative}, not your house crew - buy something or clear the band.",
                    "I haul crates across Knox highways, not swing hammers through a radio signal. Save the orders.",
                },
            },
            {
                id = "dt_oos_radio_trader_positive",
                when = { channel = "radio", role = "trader", feelingFamily = "positive" },
                lines = {
                    "Ha, can't climb your stairs over a radio wave, {listener.vocative} - tell me what supplies you need and I'll pack them next run.",
                    "Bit far down the road for hands-on chores, {listener.vocative}, though I can trade you nails, planks, or shells if you need them.",
                },
            },
            {
                id = "dt_oos_radio_trader_vulnerable",
                when = { channel = "radio", role = "trader", feelingFamily = "vulnerable" },
                lines = {
                    "I'm miles out on a quiet highway with this handset, {listener.vocative} - can't clear rooms from here, just stay safe.",
                    "Wish I could jump through this radio to help, {listener.vocative}, but I'm too far out on the route right now.",
                },
            },
            {
                id = "dt_oos_radio_trader_mercantile",
                when = { channel = "radio", role = "trader", voiceRegister = "mercantile" },
                lines = {
                    "Wrong guy on the frequency for house work, {listener.vocative} - I run trade stock down the highway. Need gear instead?",
                    "Can't follow you or board windows over a walkie, {listener.vocative}. Call me when you want to barter or check my ledger.",
                },
            },
            {
                id = "dt_oos_radio_trader_rough",
                when = { channel = "radio", role = "trader", voiceRegister = "rough" },
                lines = {
                    "I'm a road trader on a handset miles away, {listener.vocative}, not your errand boy. Handle your own house.",
                    "Ain't marching through static to check your upstairs, {listener.vocative}. Tell me what you're buying or move on.",
                },
            },
            {
                id = "dt_oos_radio_guard_tactical",
                when = { channel = "radio", role = "guard", voiceRegister = "tactical" },
                lines = {
                    "Negative over comms, {listener.vocative} - I'm escorting this caravan, not running point inside your safehouse.",
                    "Can't run room clears over a radio channel, {listener.vocative}. My post is this convoy.",
                },
            },
            {
                id = "dt_oos_radio_trader_base",
                when = { channel = "radio", role = "trader" },
                lines = {
                    "Can't take field orders over the radio, {listener.vocative} - I'm miles down the road running trade stock.",
                    "You're talking to a trader over the airwaves. Keep this line for prices, stock, or setting a meet.",
                },
            },
            -- In-person x trader/guard x voiceRegister x feelingFamily
            {
                id = "dt_oos_inperson_trader_aversive",
                when = { channel = "in_person", role = "trader", feelingFamily = "aversive" },
                lines = {
                    "I trade supplies, {listener.vocative}, I don't take orders like a hired hand. Watch your tone.",
                    "Keep your chores to yourself - I watch my own pack and nobody else's hallways.",
                },
            },
            {
                id = "dt_oos_inperson_trader_positive",
                when = { channel = "in_person", role = "trader", feelingFamily = "positive" },
                lines = {
                    "Flattered you want me on your crew, {listener.vocative}, but I've got a trade route to run - happy to sell you tools for it.",
                    "I stick to the ledger and the wagon, {listener.vocative}. Grab a hammer and nails from my stock if you need to board up.",
                },
            },
            {
                id = "dt_oos_inperson_trader_vulnerable",
                when = { channel = "in_person", role = "trader", feelingFamily = "vulnerable" },
                lines = {
                    "I've got enough trouble keeping my own pack upright today, {listener.vocative} - can't follow you into dark rooms.",
                    "Sorry, {listener.vocative}, my hands are full just keeping this stock together right now.",
                },
            },
            {
                id = "dt_oos_inperson_trader_mercantile",
                when = { channel = "in_person", role = "trader", voiceRegister = "mercantile" },
                lines = {
                    "I'm a merchant, not your squadmate, {listener.vocative} - I move freight, you handle your own rooms.",
                    "Outside my trade, {listener.vocative}. Tell me what supplies you want to swap and I'll open the pack.",
                },
            },
            {
                id = "dt_oos_inperson_guard_tactical",
                when = { channel = "in_person", role = "guard", voiceRegister = "tactical" },
                lines = {
                    "No go, {listener.vocative} - I guard this caravan, not your safehouse. Clear your own corners.",
                    "My orders are to watch the merchant and the wagon, {listener.vocative}. I don't peel off for outsiders.",
                },
            },
            {
                id = "dt_oos_inperson_trader_base",
                when = { channel = "in_person", role = "trader" },
                lines = {
                    "I run trade goods, not house sweeps, {listener.vocative} - check my stock if you need gear for the job.",
                    "Not part of my trade route. I keep my eyes on the wagon and the ledger.",
                },
            },
        },
    },
})

return true
