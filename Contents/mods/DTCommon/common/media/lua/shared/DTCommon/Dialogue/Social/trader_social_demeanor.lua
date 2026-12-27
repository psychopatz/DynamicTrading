-- DynamicTrading feeling-aware trader social reactions & gift pools.
-- Unified onto PsychopatzCore.Feeling (12 canonical feelings) + Core social.act.*
-- pools (additive `role = "trader"` entries - zero split demeanor enum).
-- Pure ASCII (-), 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        -- Additive trader-specific lines directly in Core `social.act.*` pools
        ["social.act.insult"] = {
            {
                id = "dt_act_insult_fed_up",
                tier = "override",
                when = { role = "trader", fed_up = true },
                lines = {
                    "That's it - pack's closed to you. Apologize and mean it, or take your cash down the highway.",
                    "I've heard enough out of you. We're done trading until you learn some manners.",
                },
            },
            {
                id = "dt_act_insult_angry_rough",
                when = { role = "trader", feeling = "angry", voiceRegister = "rough" },
                lines = {
                    "Say that one more time and I'm zipping this pack shut for good. Prices just went up.",
                    "Wrong trader to mouth off to, pal. Keep it up and you're walking out with nothing.",
                },
            },
            {
                id = "dt_act_insult_mercantile",
                when = { role = "trader", feelingFamily = "aversive", voiceRegister = "mercantile" },
                lines = {
                    "Big mouth costs extra on my route - I'm tacking an attitude tax onto everything you touch.",
                    "Talk cheap all you want, it just makes my prices steeper.",
                },
            },
            {
                id = "dt_act_insult_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Hey - back off! I'm just trying to trade here. Keep talking like that and I'm packing up.",
                    "Don't start trouble with me. Watch your tone or I'm moving on.",
                },
            },
        },

        ["social.act.threaten"] = {
            {
                id = "dt_act_threat_angry",
                when = { role = "trader", feeling = "angry" },
                lines = {
                    "Try it and see what happens. Pack's closed - step back right now.",
                    "Not the first loudmouth to threaten me on the road. Get out of my face.",
                },
            },
            {
                id = "dt_act_threat_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Whoa - easy! Trade's over. Back off before my crew steps in.",
                    "You threaten me, we're done. Pack's closed - keep walking.",
                },
            },
        },

        ["social.act.apologize"] = {
            {
                id = "dt_act_apology_suspicious",
                when = { role = "trader", feeling = "suspicious" },
                lines = {
                    "Words are cheap out here. Bring me a real peace offering if you want me to open my pack again.",
                    "Not buying a quick 'sorry' after that mouth. Show me some goodwill first.",
                },
            },
            {
                id = "dt_act_apology_calm",
                when = { role = "trader", feeling = "calm" },
                lines = {
                    "Alright, alright - road wears everybody thin. Keep it civil and we can do business again.",
                    "Appreciate you owning up to it. Pack's open again - just watch the tone.",
                },
            },
        },

        ["social.act.compliment"] = {
            {
                id = "dt_act_compliment_proud",
                when = { role = "trader", feeling = "proud" },
                lines = {
                    "Takes real work keeping stock this clean in 1993 - glad someone notices.",
                    "Appreciate that. I don't haul junk, plain and simple.",
                },
            },
            {
                id = "dt_act_compliment_flirty",
                when = { role = "trader", feeling = "flirty" },
                lines = {
                    "Heh, sweet talk won't make everything free - though I might shave a few bucks off for you.",
                    "Careful flattering a trader like that - might start saving the good stock just for you.",
                },
            },
            {
                id = "dt_act_compliment_happy",
                when = { role = "trader", feeling = "happy" },
                lines = {
                    "Appreciate the kind words - keeps a long stretch of highway bearable.",
                    "Thanks, means a lot out here. Let me know if anything in the pack catches your eye.",
                },
            },
        },

        ["social.act.flirt"] = {
            {
                id = "dt_act_flirt_reciprocated",
                when = { role = "trader", feeling = "flirty" },
                lines = {
                    "Well now - best offer I've heard all week, and we haven't even opened the pack yet.",
                    "Heh, keep talking like that and I'll start giving you the regulars' discount early.",
                },
            },
            {
                id = "dt_act_flirt_suspicious",
                when = { role = "trader", feeling = "suspicious" },
                lines = {
                    "Charm's cute, friend, but my ledger still runs on cash and barter.",
                    "Nice try - sweet talk doesn't knock twenty percent off a rifle.",
                },
            },
        },

        ["social.act.joke"] = {
            {
                id = "dt_act_joke_happy",
                when = { role = "trader", feeling = "happy" },
                lines = {
                    "Hah! Needed that - hauling freight past dead towns gets grim fast.",
                    "Good one. Stick around, you're better company than half my route.",
                },
            },
        },

        ["social.act.comfort"] = {
            {
                id = "dt_act_comfort_grateful",
                when = { role = "trader", feeling = "grateful" },
                lines = {
                    "Thanks for saying that... long miles between settlements wear on your head.",
                    "Appreciate you checking in like a human being instead of just barking prices.",
                },
            },
        },

        -- Trader-specific favorite/standing greetings & road smalltalk (Core Feeling predicates)
        ["dt.trader.demeanor_social"] = {
            {
                id = "dt_dem_fav_kin",
                when = { topic = "favorite_greeting", bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "Well look who made it back in one piece, {listener.vocative}! Kept the good stuff aside for you.",
                    "Always a weight off my chest seeing you on the road, {listener.vocative}. Pack's wide open.",
                },
            },
            {
                id = "dt_dem_fav_flirty",
                when = { topic = "favorite_greeting", feeling = "flirty" },
                lines = {
                    "Well hey there - my favorite face on the whole route. Come see what I saved for you.",
                    "Always makes a long haul worth it when you walk up. Pack's wide open.",
                },
            },
            {
                id = "dt_dem_fav_grateful",
                when = { topic = "favorite_greeting", feeling = "grateful" },
                lines = {
                    "Still haven't forgotten how you came through for me - I'll cut you my best rate today.",
                    "Always glad to see you roll up. Saved the cleanest stock for my favorite regular.",
                },
            },
            {
                id = "dt_dem_fav_proud",
                when = { topic = "favorite_greeting", feeling = "proud" },
                lines = {
                    "Good to see someone who actually knows quality gear when they see it. Step right up.",
                    "Best buyer on my whole route. Come look over the top-shelf stock before anyone else sees it.",
                },
            },
            {
                id = "dt_dem_fav_happy",
                when = { topic = "favorite_greeting", feelingFamily = "positive" },
                lines = {
                    "Well look who it is - my favorite customer! Set aside a few good picks in case you rolled through.",
                    "Always brightens a long haul seeing you walk up. What can I grab for you today?",
                },
            },
            {
                id = "dt_dem_cutoff_angry",
                when = { topic = "insult_fed_up", feelingFamily = "aversive" },
                lines = {
                    "Pack's zipped shut. Don't bother asking to buy a thing until you make this right.",
                    "Told you we're done trading. Apologize and mean it, or move along.",
                },
            },
            {
                id = "dt_dem_smalltalk_sad",
                when = { topic = "smalltalk", feelingFamily = "vulnerable" },
                lines = {
                    "Hanging in there, barely - long week on the road. You staying safe out there?",
                    "Rough stretch lately, not gonna lie. Good to trade a few quiet words though.",
                },
            },
            {
                id = "dt_dem_smalltalk_aversive",
                when = { topic = "smalltalk", feelingFamily = "aversive" },
                lines = {
                    "Still breathing, still hauling. You buying something or just chatting?",
                    "Roads are lousy, dead are everywhere - same as yesterday. Need gear?",
                },
            },
            {
                id = "dt_dem_smalltalk_positive",
                when = { topic = "smalltalk", feelingFamily = "positive" },
                lines = {
                    "Doing alright considering the state of the county - keeping the boots moving and the stock turning.",
                    "Can't complain as long as the dead stay off the shoulder. How are you holding up out there?",
                },
            },
            {
                id = "dt_dem_neg_fallback",
                tier = "fallback",
                when = { feelingFamily = "aversive" },
                lines = {
                    "Keep it short - I'm not in the mood for chatter.",
                },
            },
            {
                id = "dt_dem_default",
                tier = "fallback",
                lines = {
                    "Stay sharp out there - let me know if you want to look over what I'm carrying.",
                },
            },
        },

        ["dt.trader.gift_reaction"] = {
            {
                id = "dt_gift_kin",
                when = { bondClass = { "family", "lover" }, isEstranged = false },
                lines = {
                    "You didn't have to give me that, {listener.vocative} - thank you. I'll keep it close.",
                },
            },
            {
                id = "dt_gift_bag_upgrade",
                when = { topic = "gift_bag_upgrade", feeling = "grateful" },
                lines = {
                    "Wait - you're just giving me this pack?! Strapping it on right now - you're officially my favorite customer.",
                    "A free bag this sturdy? That changes my whole haul. I won't forget this.",
                },
            },
            {
                id = "dt_gift_cooler_upgrade",
                when = { topic = "gift_cooler_upgrade", feeling = "grateful" },
                lines = {
                    "A working cooler, on the house?! Now I can haul fresh food down the highway - thank you!",
                },
            },
            {
                id = "dt_gift_quirk",
                when = { topic = "gift_quirk", feelingFamily = "positive" },
                lines = {
                    "Hold on - how'd you know I've been dying for one of these? You just made my whole week.",
                    "On the house? Damn, you've got a customer for life after that.",
                },
            },
            {
                id = "dt_gift_peace_accepted",
                when = { topic = "gift_peace_accepted" },
                lines = {
                    "Alright... that's a solid peace offering. We're square - pack's open again.",
                    "Fair enough - actions speak louder than words out here. Forget the earlier mess, let's trade.",
                },
            },
            {
                id = "dt_gift_peace_insufficient",
                when = { topic = "gift_peace_insufficient", feelingFamily = "aversive" },
                lines = {
                    "It's a start, I'll give you that - still going to take a bit more before I forget that mouth.",
                },
            },
            {
                id = "dt_gift_preferred",
                when = { topic = "gift_preferred", feeling = "grateful" },
                lines = {
                    "You're spoiling me out here - this is right up my alley. Next deal's getting my best rate.",
                    "Good gear like this on the house? I'll make sure you get treated right next time we deal.",
                },
            },
            {
                id = "dt_gift_useful",
                when = { topic = "gift_useful", feelingFamily = "positive" },
                lines = {
                    "Well hey, much obliged - always glad to meet someone decent on the road.",
                    "Appreciate the gesture - I'll put this to good use.",
                },
            },
            {
                id = "dt_gift_rotten_backfire",
                when = { topic = "gift_rotten_backfire", feeling = "disgust" },
                lines = {
                    "Are you seriously trying to hand me spoiled trash as a 'gift'? Keep it and get out of my face!",
                    "Rotten junk?! Don't insult me like that - take it back right now.",
                },
            },
            {
                id = "dt_gift_junk_backfire",
                when = { topic = "gift_junk_backfire", feeling = "disgust" },
                lines = {
                    "What am I supposed to do with broken junk? Keep your trash to yourself.",
                },
            },
            {
                id = "dt_gift_suspicious",
                when = { feeling = "suspicious" },
                lines = {
                    "Hmph. What's the catch? Doesn't erase everything, but I'll take it.",
                },
            },
            {
                id = "dt_gift_default",
                tier = "fallback",
                lines = {
                    "Appreciate it - rare to see someone give anything away in Knox Country.",
                },
            },
        },
    },
})
