-- Intent phrase dataset for ConvoEngine / PsychopatzCore.ConvoEngine.NLU.IntentClassifier.
-- Synced from companion_intents.json via compile_intent_dataset.py (no pre-exploded weight bloat).

local dataset = {
    packID = "dt_trader_en",
    intents = {
        {
            id = "dt_stock_browse",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "stock_query",
            examples = {
                "got any meds or ammo",
                "got any medicine or ammo",
                "got any food or water",
                "got any supplies to trade",
                "what ya selling",
                "what are you selling today",
                "what do you have for sale",
                "what do you got for sale",
                "show me what you got",
                "any ammo or bandages",
                "got spare gear to barter",
                "what kind of stock you hauling",
            },
        },
        {
            id = "dt_destination_query",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "destination",
            examples = {
                "where are you heading next",
                "where you headed next",
                "where is the caravan headed",
                "what is your next stop",
                "which town are you heading to",
                "where are you hauling to next",
                "headed anywhere nearby",
            },
        },
        {
            id = "dt_origin_query",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "origin",
            examples = {
                "where did you haul in from",
                "which town did you come from",
                "where was your last stop",
                "where did this caravan start",
            },
        },
        {
            id = "dt_market_prices",
            intent = "QUESTION",
            speechAct = "QUESTION",
            topic = "market_rumors",
            examples = {
                "how are prices looking out there",
                "anything scarce on the roads",
                "what is selling high lately",
                "how is the barter market",
                "prices spiking anywhere",
            },
        },
        {
            id = "dt_radio_summon",
            intent = "REQUEST",
            speechAct = "REQUEST",
            topic = "rendezvous",
            examples = {
                "can you swing by my spot",
                "head over here to trade",
                "route over to my coordinates",
                "bring the caravan over here",
                "come meet me to barter",
            },
        },
    },
}

if PsychopatzCore and PsychopatzCore.ConvoEngine.NLU and PsychopatzCore.ConvoEngine.NLU.IntentClassifier then
    PsychopatzCore.ConvoEngine.NLU.IntentClassifier.RegisterDataset("dt_trader_en", dataset)
end

return dataset
