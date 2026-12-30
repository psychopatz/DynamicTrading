-- DynamicTrading feeling-aware trader social reactions & multi-tier escalation pools.
-- Unified onto PsychopatzCore.Feeling (12 canonical feelings) + Core social.act.*
-- pools (additive `role = "trader"` entries - zero split demeanor enum).
-- Covers 4 distinct escalation tiers (Bristled -> Final Warning -> Cut Off -> Aggro)
-- across voice registers so consecutive interactions never repeat the same line.
-- Pure ASCII (-), 1993 Knox Country voice.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"

Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["social.act.insult"] = {
            -- Tier 4: Aggro (armed / rough / high-aggression traders snap into combat)
            {
                id = "dt_act_insult_aggro",
                tier = "override",
                when = { role = "trader", topic = "aggro" },
                lines = {
                    "You just talked yourself into a fight. Draw or run - your choice!",
                    "That's the last mouthful you ever throw at my crew. Boys, teach 'em some manners!",
                    "Enough talk! Step off my road or I'm putting you in the dirt right here!",
                    "Keep running that mouth and you'll leave without your boots. Let's go!",
                },
            },
            -- Tier 3: Fed Up (pack closes, trader walks away / refuses trade)
            {
                id = "dt_act_insult_fed_up",
                tier = "override",
                when = { role = "trader", fed_up = true },
                lines = {
                    "That's it - pack's closed to you. Take your cash and your attitude down the highway.",
                    "I've heard enough out of you. We're done trading until you learn some manners.",
                    "Closing the ledger right now. Find somebody else dumb enough to put up with your mouth.",
                    "Save your breath - I'm strapping the packs shut. Catch another caravan if they'll have you.",
                    "Three strikes, pal. Pack's zipped and I'm moving on.",
                },
            },
            -- Tier 2: Final Warning (annoyed = true, one step before cutoff)
            {
                id = "dt_act_insult_warning_rough",
                when = { role = "trader", annoyed = true, voiceRegister = "rough" },
                lines = {
                    "One more word like that and the pack zips shut - maybe worse. Watch yourself.",
                    "You're standing on my very last nerve. Keep testing me and see how fast we pack up.",
                    "Last warning before I shut this whole deal down and tell my guards to step forward.",
                    "Push me one more time and you're walking away empty-handed. Final warning.",
                },
            },
            {
                id = "dt_act_insult_warning_afraid",
                when = { role = "trader", annoyed = true, feeling = "afraid" },
                lines = {
                    "Hey - stop it! One more crack like that and I'm grabbing my pack and leaving!",
                    "I'm warning you, knock it off or I'm out of here right now!",
                    "Don't push me - I don't need your cash bad enough to stand here and take abuse!",
                },
            },
            {
                id = "dt_act_insult_warning_mercantile",
                when = { role = "trader", annoyed = true },
                lines = {
                    "You're one smart remark away from me locking this pack shut for the day. Cool it.",
                    "Final warning - keep running your mouth and my prices won't matter because I won't sell to you.",
                    "My patience is razor thin right now. Apologize, buy your gear, or take a hike.",
                    "Last chance to act like a civilized customer before I call this stop off.",
                },
            },
            -- Tier 1: Bristled (first insult / irritated pushback)
            {
                id = "dt_act_insult_angry_rough",
                when = { role = "trader", feeling = "angry", voiceRegister = "rough" },
                lines = {
                    "Wrong trader to mouth off to, pal. Keep it up and you're paying double.",
                    "Bold talk from somebody shopping out of my pack. Watch your tone.",
                    "Careful - my guards don't have half my patience for loudmouths.",
                    "You always greet the people hauling your supplies like that? Prices just went up.",
                },
            },
            {
                id = "dt_act_insult_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Hey - back off! I'm just trying to trade here. Keep talking like that and I'm packing up.",
                    "Don't start trouble with me. Watch your tone or I'm moving on.",
                    "Easy! No need to get nasty - just tell me what you want and keep it civil.",
                    "Look, I'm not looking for a fight, alright? Dial it back.",
                },
            },
            {
                id = "dt_act_insult_mercantile",
                when = { channel = "in_person", role = "trader", feelingFamily = "aversive", voiceRegister = "mercantile" },
                lines = {
                    "Big mouth costs extra on my route - I'm tacking an attitude tax onto everything you touch.",
                    "Talk cheap all you want, it just makes my prices steeper.",
                    "Every insult adds five percent to the ledger. Keep talking if your wallet's that heavy.",
                    "Funny way to ask for a fair price. Keep it civil or shop somewhere else.",
                    "I haul freight through dead towns for a living - I don't take lip for free.",
                },
            },
            {
                id = "dt_act_insult_default",
                tier = "fallback",
                when = { role = "trader" },
                lines = {
                    "Watch the mouth if you want to keep browsing my pack.",
                    "Keep talking like that and prices are climbing fast.",
                    "Nobody forces you to trade with me - drop the attitude or move along.",
                    "Cute. That little remark just cost you any goodwill you had left.",
                    "Check your tone, friend - polite customers get the good deals.",
                },
            },
        },

        ["social.act.hostile_remark"] = {
            {
                id = "dt_act_hostile_aggro",
                tier = "override",
                when = { role = "trader", topic = "aggro" },
                lines = {
                    "Alright, that's enough out of you - weapons up!",
                    "You wanted trouble on this road? You just found it!",
                    "Pack's off the table. Stand back or fight!",
                },
            },
            {
                id = "dt_act_hostile_fed_up",
                tier = "override",
                when = { role = "trader", fed_up = true },
                lines = {
                    "Done with your attitude. Pack's closed - move along.",
                    "Not wasting another minute on a hostile loudmouth. We're packing up.",
                    "Trade's off. Come back when you've cooled your head.",
                },
            },
            {
                id = "dt_act_hostile_warning",
                when = { role = "trader", annoyed = true },
                lines = {
                    "Careful - one more crack like that and this counter's closed for good.",
                    "You're pushing straight toward a closed pack. Ease up.",
                    "Last warning. Keep it civil or find another merchant.",
                },
            },
            {
                id = "dt_act_hostile_default",
                tier = "fallback",
                when = { role = "trader" },
                lines = {
                    "Easy there. Snapping at the guy holding the supplies isn't bright.",
                    "Keep the hostility down or the prices go up.",
                    "Bad mood? Don't take it out on my ledger.",
                    "Watch your tone - I've walked away from bigger wallets than yours.",
                },
            },
        },

        ["social.act.mock"] = {
            {
                id = "dt_act_mock_fed_up",
                tier = "override",
                when = { role = "trader", fed_up = true },
                lines = {
                    "Laugh all the way down the highway - my pack's closed to you.",
                    "Done being your punchline. Find another trader.",
                    "Real hilarious. Now buy your gear somewhere else.",
                },
            },
            {
                id = "dt_act_mock_default",
                tier = "fallback",
                when = { role = "trader" },
                lines = {
                    "Keep cracking wise and see what happens to my prices.",
                    "Everybody's a comedian until they need bandages and ammo.",
                    "Mock the stock all you want - nobody's making you buy it.",
                    "Cute. Let's see how funny you feel when I bump the sticker price.",
                },
            },
        },

        ["social.act.threaten"] = {
            {
                id = "dt_act_threat_aggro",
                tier = "override",
                when = { role = "trader", topic = "aggro" },
                lines = {
                    "Try it! Crew, draw weapons - this one thinks they can rob us!",
                    "You just threatened the wrong caravan! Drop 'em!",
                    "Big mistake pulling that on an armed outfit. Let's see what you've got!",
                    "Threaten my crew and you don't walk away! Weapons up!",
                },
            },
            {
                id = "dt_act_threat_angry",
                when = { role = "trader", feeling = "angry" },
                lines = {
                    "Try it and see what happens. Pack's closed - step back right now.",
                    "Not the first loudmouth to threaten me on the road. Get out of my face.",
                    "You threaten me, business is dead. Back off before my crew steps in.",
                    "Keep your hands where I can see them and walk away. We're done.",
                },
            },
            {
                id = "dt_act_threat_afraid",
                when = { role = "trader", feeling = "afraid" },
                lines = {
                    "Whoa - easy! Trade's over. Back off, I'm packing up right now!",
                    "You threaten me, we're done. Pack's closed - I'm leaving!",
                    "Alright, alright, don't do anything crazy - I'm moving on!",
                },
            },
            {
                id = "dt_act_threat_default",
                tier = "fallback",
                when = { role = "trader" },
                lines = {
                    "Threaten a trader and the deal dies on the spot. Step back.",
                    "We're done here. Pull that again and my guards won't just talk.",
                    "Pack's shut. Walk away before somebody gets hurt.",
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
                    "Talk's easy once the pack closes. Prove you mean it next time we cross paths.",
                },
            },
            {
                id = "dt_act_apology_calm",
                when = { role = "trader", feeling = "calm" },
                lines = {
                    "Alright, alright - road wears everybody thin. Keep it civil and we can do business again.",
                    "Appreciate you owning up to it. Pack's open again - just watch the tone.",
                    "Fair enough, water under the bridge. Let's stick to honest trading.",
                },
            },
            {
                id = "dt_act_apology_default",
                tier = "fallback",
                when = { role = "trader" },
                lines = {
                    "Alright, I hear you. Keep a civil tongue and we'll call it even.",
                    "Everyone loses their temper out here once in a while. Let's reset.",
                    "Fair enough. Just keep it respectful at the counter.",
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
                    "Built this route on quality gear and straight numbers. Good to hear it shows.",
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
                    "Nice to meet somebody with manners left in Knox County.",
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
                    "Alright, you got a laugh out of me - maybe I'll go easy on your next deal.",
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

        ["social.act.thank"] = {
            {
                id = "dt_act_thank_warm",
                when = { role = "trader", feelingFamily = "positive" },
                lines = {
                    "Anytime, friend. Good doing business with somebody polite.",
                    "You're welcome - stay sharp out there on the road.",
                    "Don't mention it. Always happy to supply a steady customer.",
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
                id = "dt_gift_bag_upgrade_fallback",
                when = { topic = "gift_bag_upgrade" },
                lines = {
                    "Now that's a proper pack - I can haul a lot more stock with this. Thanks!",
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
                id = "dt_gift_cooler_upgrade_fallback",
                when = { topic = "gift_cooler_upgrade" },
                lines = {
                    "A cooler? That'll keep perishables fresh on the road. Much appreciated!",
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
                id = "dt_gift_quirk_fallback",
                when = { topic = "gift_quirk" },
                lines = {
                    "Hey, how'd you know I was looking for one of these? Really appreciate it.",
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
                id = "dt_gift_peace_insufficient_fallback",
                when = { topic = "gift_peace_insufficient" },
                lines = {
                    "That's a start, but it's going to take more than that to square things.",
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
                id = "dt_gift_preferred_fallback",
                when = { topic = "gift_preferred" },
                lines = {
                    "Good eye - this is actually useful out here. Thanks!",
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
                id = "dt_gift_useful_fallback",
                when = { topic = "gift_useful" },
                lines = {
                    "Hey, appreciate the gesture. I'll put this to good use.",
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
                id = "dt_gift_rotten_backfire_fallback",
                when = { topic = "gift_rotten_backfire" },
                lines = {
                    "Are you kidding me? Trying to hand me spoiled junk? Get out of here.",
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
                id = "dt_gift_junk_backfire_fallback",
                when = { topic = "gift_junk_backfire" },
                lines = {
                    "What am I supposed to do with garbage like that? Keep it.",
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

return true
