-- DynamicTrading insult reactions (hand-converted from trader_social_extDialogue;
-- removed Fallout slang "caps" in favor of grounded 1993 Knox Country phrasing).

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["social.act.insult"] = {
            {
                id = "dt_insult_radio_fed_up",
                when = { channel = "radio", role = "trader", fed_up = true },
                lines = {
                    "Keep your cash and find another merchant. Channel closed. *click*",
                    "I've heard enough. Don't call this band again. *click*",
                    "Switching off your frequency - go bark at static. *click*",
                    "Done wasting battery on a loudmouth. Off the air. *click*",
                },
            },
            {
                id = "dt_insult_radio_warning",
                when = { channel = "radio", role = "trader", annoyed = true },
                lines = {
                    "One more crack like that and I'm pulling this frequency off my dial. Final warning.",
                    "Keep mouthing off on open air and I'll drop this call for good.",
                    "Last chance to talk civil before I click off and blacklist your signal.",
                },
            },
            {
                id = "dt_insult_radio",
                when = { channel = "radio", role = "trader" },
                lines = {
                    "Talk to a supplier like that and my prices go up. Keep the band civil.",
                    "Watch the mouth on open air if you ever want to trade again.",
                    "Brave talk over a walkie-talkie. Keep it up and my prices are climbing fast.",
                    "Didn't burn battery power just to listen to your mouth. Watch it or prices go up.",
                },
            },
            {
                id = "dt_insult_live",
                when = { channel = "in_person", role = "trader" },
                lines = {
                    "Keep talking like that and you're paying double - or leaving empty-handed.",
                    "You can take that attitude right back down the road.",
                    "Watch how you talk at my counter - I don't owe you my stock.",
                    "One way to turn a fair deal sour real fast. Watch your tone.",
                },
            },
        },
    },
})
