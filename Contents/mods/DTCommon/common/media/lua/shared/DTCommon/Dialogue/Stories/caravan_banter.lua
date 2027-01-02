-- DynamicTrading shared caravan ambient banter stories & interrupted-meal lines.
-- Registered via PsychopatzCore.ConvoEngine.AmbientCircleRunner so BOTH live
-- DTLive world circles and abstract DTAbstract SquadStage play the exact same
-- stories with 100% DT_STANDALONE (PNC == nil) compatibility.
-- Pure ASCII '-', 1993 Knox Country voice, depth 2-3, >= 3 choices, Kahlua2-safe Lua 5.1.

local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
local Stories = require "PsychopatzCore/ConvoEngine/DialogueStories"
local AmbientCircle = require "PsychopatzCore/ConvoEngine/AmbientCircleRunner"
require "PsychopatzCore/Dialogue/Stories/social_core_stories"

-- ============================================================================
-- 1. CARAVAN WATCH SHIFT BANTER
-- ============================================================================
Stories.Define({
    id = "dt.caravan.watch_shift",
    owner = "DynamicTrading",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "CARAVAN_WATCH" },
    cooldownMs = 150000,

    opening = {
        {
            id = "dt_cb_watch_night",
            when = { isNightOrDusk = true },
            lines = {
                "Shadows stretch long past the treeline once dusk hits. You holding steady on the left flank?",
                "Night shift always drags twice as slow. Hearing anything out past the shoulder?",
            },
        },
        {
            id = "dt_cb_watch_rain",
            when = { raining = true },
            lines = {
                "Rain's drowning out footsteps out there. Keep your sling tight and watch the ditch.",
                "Hate pulling watch in a downpour - walkers slip right up to the packs if you blink.",
            },
        },
        {
            id = "dt_cb_watch_fallback",
            tier = "fallback",
            lines = {
                "Treeline's been quiet for twenty minutes. Almost makes me want to double-check the road behind us.",
                "Eyes up on the lane - I'll cover the back axle while you catch your breath.",
            },
        },
    },

    choices = {
        {
            id = "watch_steady",
            label = "Quiet lane is fine by me - I've got the far flank.",
            say = {
                "Quiet lane is fine by me. I've got eyes on the far flank.",
                "All clear from my angle - keep the packs cinched and we're good.",
            },
            aiBias = { tactical = 3, caution = 2, loyalty = 2, friend = 2 },
            replies = {
                {
                    id = "dt_cb_watch_r_steady_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Good knowing you've got my back out here. Want to hold tight or sweep the edge?",
                        "Steady as ever. What's the call if anything stirs down the road?",
                    },
                    effects = { respect = 2, familiarity = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                {
                    id = "dt_cb_watch_r_steady",
                    tier = "fallback",
                    lines = {
                        "Copy that. Give a low whistle if anything crosses the asphalt.",
                        "Good. I'll swap shifts with you after the next hour.",
                    },
                    effects = { respect = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
            },
        },
        {
            id = "watch_rotate",
            label = "Go grab a bite - I can hold perimeter for a few.",
            say = {
                "Go grab a quick bite - I can hold the lane while you sit five.",
                "Sit down a minute and rest your boots. I'll keep an eye on the brush.",
            },
            aiBias = { compassion = 3, loyalty = 2, family = 2, friend = 2 },
            replies = {
                {
                    id = "dt_cb_watch_r_rot",
                    tier = "fallback",
                    lines = {
                        "Appreciate that. Five minutes off my feet and I'm right back up.",
                        "You're a lifesaver - shouting if I spot anything moving.",
                    },
                    effects = { approval = 2, morale = 1 },
                    done = true,
                },
            },
        },
        {
            id = "watch_tense",
            label = "Don't get comfortable - we shouldn't linger here long.",
            say = {
                "Don't get comfortable. Lingering on open highway gets caravans boxed in.",
                "Every extra hour parked here is another straggler smelling our fire.",
            },
            aiBias = { caution = 3, aggression = 1, guarded = 2 },
            replies = {
                {
                    id = "dt_cb_watch_r_tense",
                    tier = "fallback",
                    lines = {
                        "Fair point. Soon as the trade wrap is done, we roll out.",
                        "Heard you. Packs stay buckled and ready to lift.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
    },
})

-- ============================================================================
-- 2. CARAVAN MEAL & RATION BREAK BANTER
-- ============================================================================
Stories.Define({
    id = "dt.caravan.meal_break",
    owner = "DynamicTrading",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "CARAVAN_MEAL" },
    cooldownMs = 150000,

    opening = {
        {
            id = "dt_cb_meal_cold",
            when = { cold = true },
            lines = {
                "Cold beans straight from the tin again - my fingers are too stiff to care anymore.",
                "Would trade half our spare nails for one hot skillet right about now.",
            },
        },
        {
            id = "dt_cb_meal_fallback",
            tier = "fallback",
            lines = {
                "Rations are holding up decent this run, long as nobody raids the peaches before Friday.",
                "Grab a drink while we're parked - next stretch of highway is bone dry.",
            },
        },
    },

    choices = {
        {
            id = "meal_share",
            label = "Beats going hungry - pass a tin if anyone's short.",
            say = {
                "Beats going hungry. Pass a spare tin if anyone's running light.",
                "Still better than foraging roadside weeds. Grab what you need.",
            },
            aiBias = { compassion = 3, friend = 2, family = 2, loyalty = 2 },
            replies = {
                {
                    id = "dt_cb_meal_r_share_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Always looking out for the crew. Think we ought to split a few spares now?",
                        "Good heart on you. Want to sort out the ration packs before we move?",
                    },
                    effects = { approval = 2, trust = 1 },
                    choicesRef = "core.sub.supply_followup",
                },
                {
                    id = "dt_cb_meal_r_share",
                    tier = "fallback",
                    lines = {
                        "Much obliged. Keeping the crew fed keeps everybody sharp.",
                        "Appreciate it - next decent find goes straight into the pot.",
                    },
                    effects = { approval = 1, morale = 1 },
                    choicesRef = "core.sub.supply_followup",
                },
            },
        },
        {
            id = "meal_ledger",
            label = "Don't eat into the trade stock - stick to crew rations.",
            say = {
                "Keep your hands out of the trade stock - stick to crew rations.",
                "Every tin we eat is one less tin we barter for ammo at the next stop.",
            },
            aiBias = { materialism = 3, tactical = 2, caution = 1 },
            replies = {
                {
                    id = "dt_cb_meal_r_ledger",
                    tier = "fallback",
                    lines = {
                        "Relax - I'm eating out of my own pack, not the ledger.",
                        "Fair enough. Trade crate stays locked tight.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
        {
            id = "meal_quick",
            label = "Eat quick so we're not caught with our hands full.",
            say = {
                "Eat quick - I don't want half the crew chewing if trouble wanders up.",
                "Keep your sling close while you eat. Five minutes, tops.",
            },
            aiBias = { caution = 3, bravery = 1, guarded = 2 },
            replies = {
                {
                    id = "dt_cb_meal_r_quick",
                    tier = "fallback",
                    lines = {
                        "Already halfway done. Rifle's right against my knee.",
                        "Copy that. Two more bites and I'm back on my feet.",
                    },
                    effects = { respect = 1 },
                    done = true,
                },
            },
        },
    },
})

-- ============================================================================
-- 3. CARAVAN ROAD & PACKING UP BANTER
-- ============================================================================
Stories.Define({
    id = "dt.caravan.road_packing",
    owner = "DynamicTrading",
    maxDepth = 3,
    trigger = { intent = "AMBIENT_BANTER", subject = "CARAVAN_ROAD" },
    cooldownMs = 150000,

    opening = {
        {
            id = "dt_cb_road_pack",
            when = { activity = "packing_up" },
            lines = {
                "Straps checked and bedrolls tied - we're nearly ready to roll out.",
                "Count the crates one more time before we hit the blacktop.",
            },
        },
        {
            id = "dt_cb_road_fallback",
            tier = "fallback",
            lines = {
                "Next town stop ought to have folks itching for batteries and clean bandages.",
                "Road south's getting chewed up with wrecks - going to add an hour to the haul.",
            },
        },
    },

    choices = {
        {
            id = "road_pace",
            label = "Keep the pace steady and watch the choke points.",
            say = {
                "Keep the pace steady and give the wrecks a wide berth.",
                "Slow and clean beats sprinting into a pileup around a blind bend.",
            },
            aiBias = { tactical = 3, caution = 2, loyalty = 2 },
            replies = {
                {
                    id = "dt_cb_road_r_pace_bond",
                    when = { relBond = { "friend", "family", "lover", "spouse" } },
                    lines = {
                        "Same page as always. Want to double-check the flanks before we pull out?",
                        "Good rhythm out here with you on point. Ready for the next call?",
                    },
                    effects = { respect = 2, familiarity = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
                {
                    id = "dt_cb_road_r_pace",
                    tier = "fallback",
                    lines = {
                        "Copy that. Taking point on the bends.",
                        "Sounds right. Packs are balanced and ready.",
                    },
                    effects = { respect = 1 },
                    choicesRef = "core.sub.squad_next_move",
                },
            },
        },
        {
            id = "road_profit",
            label = "Long as the trade pays for the shoe leather, I'm in.",
            say = {
                "Long as the next stop pays for the miles, I won't complain.",
                "Folks out past the strip are paying top barter for medicine right now.",
            },
            aiBias = { materialism = 3, bravery = 1, forthcoming = 2 },
            replies = {
                {
                    id = "dt_cb_road_r_profit",
                    tier = "fallback",
                    lines = {
                        "Here's hoping they've got dry socks and clean ammo to trade.",
                        "Ledger's looking healthier every stop we survive.",
                    },
                    effects = { morale = 1, familiarity = 1 },
                    done = true,
                },
            },
        },
        {
            id = "road_pushback",
            label = "You're pushing the crew too hard on bad roads.",
            say = {
                "We've been marching nonstop since dawn - folks are going to drop a pack.",
                "Ease off the whip a bit. Tired guards miss things in the grass.",
            },
            aiBias = { aggression = 2, compassion = 2, rival = 2, guarded = 1 },
            replies = {
                {
                    id = "dt_cb_road_r_push",
                    tier = "fallback",
                    lines = {
                        "Easy - nobody's trying to run anybody into the ground.",
                        "Alright, take a breather before we lift packs. Don't snap at me.",
                    },
                    effects = { approval = -1 },
                    choicesRef = "core.sub.deescalate_conflict",
                },
            },
        },
    },
})

-- ============================================================================
-- 4. DYNAMICTRADING INTERRUPTED-ACTIVITY GREETING VARIANTS
-- ============================================================================
Dialogue.Define({
    owner = "DynamicTrading",
    pools = {
        ["core.social.interrupted_activity"] = {
            {
                id = "dt_int_trader_eating",
                when = { role = "trader", interruptedActivity = "eating" },
                lines = {
                    "Hold on - let me set this tin down before we talk prices.",
                    "Caught me mid-bite by the packs. Go ahead, what are you looking to trade?",
                },
            },
            {
                id = "dt_int_guard_eating",
                when = { role = "guard", interruptedActivity = "eating" },
                lines = {
                    "Give me two seconds to finish this bite - keep your hands where I can see them.",
                    "Just grabbing rations off-shift. What do you need from the caravan?",
                },
            },
            {
                id = "dt_int_guard_watch",
                when = { role = "guard", activity = "watch_standing" },
                lines = {
                    "I'm pulling perimeter watch for the caravan - talk fast so I can keep eyes on the lane.",
                    "Still on watch here. Talk to the merchant if you're buying, otherwise keep it brief.",
                },
            },
            {
                id = "dt_int_trader_packing",
                when = { role = "trader", activity = "packing_up" },
                lines = {
                    "We're strapping down the crates to roll out - make your deal quick.",
                    "Half the packs are already tied. Say what you need before we hit the road.",
                },
            },
        },
    },
})

-- ============================================================================
-- 5. REGISTER SHARED STORY PROVIDER INTO CORE AMBIENT CIRCLE RUNNER
-- ============================================================================
if AmbientCircle and type(AmbientCircle.RegisterStoryProvider) == "function" then
    local function isCaravanParticipant(p)
        if type(p) ~= "table" then return false end
        local role = string.lower(tostring(p.role or p.internalRole or (p.actor and (p.actor.internalRole or p.actor.role)) or ""))
        if role == "merchant" or role == "trader" or role == "caravan_guard" or role == "guard" then
            return true
        end
        local aid = tostring(p.id or p.actorID or "")
        if string.find(aid, "trader", 1, true) or string.find(aid, "caravan", 1, true) then
            return true
        end
        return false
    end

    AmbientCircle.RegisterStoryProvider("dt.caravan_banter", {
        priority = 80,
        select = function(participants, ctx)
            ctx = type(ctx) == "table" and ctx or {}
            local isCaravan = ctx.surface == "squad_stage" or ctx.isCaravan == true
            if not isCaravan then
                for i = 1, #(participants or {}) do
                    if isCaravanParticipant(participants[i]) then
                        isCaravan = true
                        break
                    end
                end
            end
            if not isCaravan then return nil end

            local dep = tostring(ctx.departureStage or "")
            if dep == "packing_up" or dep == "rolling_out" or ctx.travelState == "en_route" then
                return {
                    storyID = "dt.caravan.road_packing",
                    kind = "caravan_road",
                    topic = "caravan_packing",
                    subject = "CARAVAN_ROAD",
                    context = { activity = dep ~= "" and dep or "traveling" },
                }
            end
            if ctx.activity == "eating" or ctx.activity == "drinking" or ctx.mealWindow == true then
                return {
                    storyID = "dt.caravan.meal_break",
                    kind = "caravan_meal",
                    topic = "caravan_meal",
                    subject = "CARAVAN_MEAL",
                }
            end
            return {
                storyID = "dt.caravan.watch_shift",
                kind = "caravan_watch",
                topic = "caravan_watch",
                subject = "CARAVAN_WATCH",
            }
        end,
    })
end

return true
