-- DynamicTrading Phase 2 test suite: unified actor departure cadence,
-- sandbox stop duration, plannedNextSettlementID, dt.rendezvous_departing_soon
-- radio call, codec/storage projection, DTLive conversation-hold & visit sync,
-- social walkaway routing, and EN/TL trader departure dialogue parity.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function setupWorldEnv()
    T.addPackagePaths({
        { "DTCommon", "common" },
        { "DTCommon", "shared" },
        { "DTCommon", "server" },
        { "DTCommon", "client" },
        { "DTLive", "shared" },
        { "DTLive", "server" },
        { "PsychopatzCore", "common" },
        { "PsychopatzCore", "shared" },
        { "PsychopatzCore", "server" },
        { "PsychopatzCore", "client" },
    })

    local worldHours = 20.0
    local nowMs = 10000
    _G.SandboxVars = {
        PsychopatzCore = {
            RendezvousWaitHours = 3.0,
            ActorStopDurationHours = 6.0,
        },
    }
    _G.getGameTime = function()
        return {
            getWorldAgeHours = function() return worldHours end,
            getTimeOfDay = function() return 14 end,
        }
    end
    _G.getTimeInMillis = function() nowMs = nowMs + 50; return nowMs end
    _G.getTimestampMs = _G.getTimeInMillis
    _G.Events = _G.Events or {}
    _G.Events.OnServerCommand = _G.Events.OnServerCommand or { Add = function() end }
    _G.Events.OnClientCommand = _G.Events.OnClientCommand or { Add = function() end }
    _G.Events.OnTick = _G.Events.OnTick or { Add = function() end }
    _G.Events.OnCreatePlayer = _G.Events.OnCreatePlayer or { Add = function() end }
    _G.Events.OnGameStart = _G.Events.OnGameStart or { Add = function() end }
    local stubPlayer = {
        getX = function() return 100 end,
        getY = function() return 200 end,
        getZ = function() return 0 end,
        getUsername = function() return "local" end,
        getDisplayName = function() return "Local Survivor" end,
    }
    _G.getPlayer = function() return stubPlayer end
    _G.getSpecificPlayer = function() return stubPlayer end

    local incomingDispatched = {}
    _G.sendServerCommand = function(_playerOrMod, modOrCmd, cmdOrArgs, maybeArgs)
        local cmd = type(maybeArgs) == "table" and cmdOrArgs or modOrCmd
        local args = type(maybeArgs) == "table" and maybeArgs or cmdOrArgs
        if cmd == "RadioIncomingCall" and type(args) == "table" then
            incomingDispatched[#incomingDispatched + 1] = { payload = args }
        end
    end

    require "PsychopatzCore/Actors/PsychopatzActors"
    local Departure = require "PsychopatzCore/Actors/PsychopatzActorDeparture"
    local Rendezvous = require "PsychopatzCore/Actors/PsychopatzActorRendezvous"
    local Dialogue = require "PsychopatzCore/ConvoEngine/Dialogue"
    local Incoming = require "PsychopatzCore/Radio/PsychopatzRadioIncomingCall"
    local Transport = require "PsychopatzCore/Runtime/PC_Transport"
    require "PsychopatzCore/Dialogue/Social/actor_departure"
    require "DTCommon/Dialogue/Social/trader_departure"
    require "PsychopatzCore/ConvoEngine/Topics/CoreDepartureTopics"

    require "DTCommon/00_DTCommon_Init"
    local Storage = require "DTCommon/DTCommon_Storage"
    local Directory = require "DTCommon/DTCommon_SettlementDirectory"
    pcall(require, "DTCommon/DTCommon_MarketSchema")
    local Market = require "DTCommon/DTCommon_SettlementMarket"
    local TraderService = require "DTCommon/DTCommon_TraderService"
    require "DTCommon/DTCommon_IncomingCalls"

    local data = Storage.GetData()
    data.t = {}
    local traderStore = data.t

    if type(Directory.Clear) == "function" then Directory.Clear() end
    Directory.Register({ settlementID = "muldraugh", name = "Muldraugh", enabled = true, position = { x = 1000, y = 1000, z = 0 } })
    Directory.Register({ settlementID = "rosewood", name = "Rosewood", enabled = true, position = { x = 2000, y = 2000, z = 0 } })
    Directory.Register({ settlementID = "player_camp", name = "Hilltop Base", enabled = true, playerOwned = true, position = { x = 1500, y = 1500, z = 0 } })
    Market.GetOrCreate("muldraugh")
    Market.GetOrCreate("rosewood")
    Market.GetOrCreate("player_camp")

    local startedJourneys = {}
    local convHeld = false
    DTCommon.TraderProviders = require "DTCommon/DTCommon_TraderProviderRegistry"
    DTCommon.TraderProviders.Register("stub_prov", {
        kind = "abstract",
        priority = 100,
        startMovement = function(traderID, _rec, req)
            startedJourneys[#startedJourneys + 1] = {
                traderID = traderID,
                dest = req.destinationSettlementID,
                reason = req.reason,
            }
            return { status = "en_route", journeyID = req.journeyID }
        end,
        isConversationHeld = function() return convHeld end,
        releaseRendezvous = function() return true end,
    })

    if type(Incoming.ResetForTests) == "function" then Incoming.ResetForTests() end
    Incoming.Subscribe("test_dt_dep_calls", function(evKind, call)
        if type(call) == "table" and call.callType == "dt.rendezvous_departing_soon" then
            incomingDispatched[#incomingDispatched + 1] = { eventKind = evKind, payload = call }
        end
    end)

    local World = require "DTCommon/DTCommon_TraderWorld"
    local Runtime = require "DTCommon/DTCommon_TraderWorldRuntime"
    local Provider = require "DTCommon/DTCommon_TraderDepartureProvider"
    local ConvoDep = require "DTCommon/Conversation/DTCommon_TraderConvoDeparture"
    local Codec = require "DTCommon/DTCommon_TraderCodec"
    local Sync = require "DTCommon/DTCommon_StorageSync"

    Departure.ResetRuntime()
    Rendezvous.ResetForTests()
    Provider.Register()

    return {
        setHours = function(h) worldHours = h end,
        getHours = function() return worldHours end,
        setConvHeld = function(v) convHeld = v == true end,
        traderStore = traderStore,
        startedJourneys = startedJourneys,
        incomingDispatched = incomingDispatched,
        Departure = Departure,
        Rendezvous = Rendezvous,
        Dialogue = Dialogue,
        Incoming = Incoming,
        Transport = Transport,
        TraderService = TraderService,
        World = World,
        Runtime = Runtime,
        ConvoDep = ConvoDep,
        Codec = Codec,
        Sync = Sync,
    }
end

T.suite("caravans_excursions.trader_departure_schedule", function()
    T.test("sandbox_stop_duration_planned_next_and_codec_projection", function()
        local env = setupWorldEnv()
        T.equal(env.World.GetCooldownHours(), 6.0, "cooldown honors PsychopatzCore.ActorStopDurationHours")

        env.traderStore.tr_1 = {
            id = "tr_1", n = "Marge", g = "fac_tr_1", s = "READY", b = 200, v = 1,
            ca = {
                actorID = "actor:tr_1", provider = "stub_prov", worldRole = "roaming",
                lifecycleState = "traveling", destinationSettlementID = "muldraugh",
                visitCount = 1,
            },
        }
        local arrived, arriveErr = env.World.Arrive("tr_1", "muldraugh", { now = 20.0, exchange = false })
        T.truthy(arrived, "trader arrival succeeds (" .. tostring(arriveErr) .. ")")
        T.equal(env.traderStore.tr_1.ca.cooldownUntil, 26.0, "cooldownUntil uses sandbox 6.0h duration")
        local planned = env.traderStore.tr_1.ca.plannedNextSettlementID
        T.truthy(planned ~= nil and planned ~= "muldraugh", "Arrive pre-selects plannedNextSettlementID")

        local snap = env.Departure.ResolveSchedule("actor:tr_1", nil, 21.0)
        T.truthy(snap, "dt.trader_schedule resolves parked trader")
        T.equal(snap.providerID, "dt.trader_schedule", "DT provider wins at priority 95")
        T.equal(snap.kind, "settlement_stop", "parked settlement stop kind")
        T.equal(snap.stage, "settled", "5h remaining is settled")
        T.truthy(snap.nextDestination ~= nil, "resolved schedule exposes planned nextDestination")

        -- Codec hot/cold roundtrip + StorageSync projection
        local cold, hot = env.Codec.splitTrader("tr_1", env.traderStore.tr_1)
        T.equal(hot.ca.plannedNextSettlementID, planned, "TraderCodec HOT_CA persists plannedNextSettlementID")
        local merged = env.Codec.mergeTrader(cold, hot)
        T.equal(merged.ca.plannedNextSettlementID, planned, "TraderCodec merge restores plannedNextSettlementID")

        env.Sync.ResetForTests()
        local proj = env.Sync.BuildProjection("traders")
        T.equal(proj.t.tr_1.ca.cooldownUntil, 26.0, "StorageSync projects cooldownUntil to MP clients")
        T.equal(proj.t.tr_1.ca.plannedNextSettlementID, planned, "StorageSync projects plannedNextSettlementID to MP clients")

        -- AdvanceTrader after cooldown honors exact plannedNextSettlementID and clears it
        local status = env.World.AdvanceTrader("tr_1", 26.5)
        T.equal(status, "departed", "AdvanceTrader departs after cooldown")
        T.equal(env.startedJourneys[#env.startedJourneys].dest, planned, "departed destination matches pre-selected plannedNextSettlementID")
        T.equal(env.traderStore.tr_1.ca.plannedNextSettlementID, nil, "BeginJourney clears plannedNextSettlementID")
    end)

    T.test("cadence_conversation_hold_and_rendezvous_departing_soon_call", function()
        local env = setupWorldEnv()
        local barks = {}
        env.Departure.RegisterBarkEmitter("test_dt_barks", function(aid, stage, line)
            barks[#barks + 1] = { actorID = aid, stage = stage, line = line }
            return true
        end, 200, "test")

        env.traderStore.tr_rv = {
            id = "tr_rv", n = "Caleb", s = "READY", b = 200, v = 1,
            ca = {
                actorID = "actor:tr_rv", provider = "stub_prov", worldRole = "roaming",
                lifecycleState = "waiting", currentSettlementID = "muldraugh",
                route = { active = true, waiting = true, kind = "rendezvous", destination = { x = 100, y = 200, z = 0 } },
            },
        }
        env.Rendezvous.StartContract({
            contractID = "rv:tr_rv", actorID = "actor:tr_rv", targetID = "tr_rv",
            playerKey = "player:local", domain = "dynamic_trading", nowHours = 20.0,
            waitDurationHours = 3.0, minExpectedValue = 80, force = true,
        })
        env.Rendezvous.MarkArrived("actor:tr_rv", 20.0)

        -- Enter winding_down (<= 1.0h left) then packing_up (<= 0.35h left)
        env.Runtime.NextDepartureTickAt = nil
        env.Runtime.EvaluateDepartureCadence(22.2)
        env.Runtime.NextDepartureTickAt = nil
        env.Runtime.EvaluateDepartureCadence(22.8)
        if env.Transport and type(env.Transport.FlushLoopback) == "function" then
            env.Transport.FlushLoopback()
        end
        T.truthy(env.Incoming._callTypes["dt.rendezvous_departing_soon"] ~= nil,
            "dt.rendezvous_departing_soon call type is registered")
        local dispatchedFound = (#env.incomingDispatched >= 1)
            or (#(env.Incoming._missedLog or {}) >= 1 and env.Incoming._missedLog[#env.Incoming._missedLog].callType == "dt.rendezvous_departing_soon")
            or (env.Incoming._active ~= nil and env.Incoming._active.callType == "dt.rendezvous_departing_soon")
        T.truthy(dispatchedFound, "packing_up dispatches dt.rendezvous_departing_soon call via RadioIncomingCall")

        -- Packing greeting + landing choices + incoming call quick replies
        env.setHours(22.8)
        local urgentGreet = env.ConvoDep.ResolvePackingGreeting("tr_rv", "actor:tr_rv", { worldAgeHours = 22.8 })
        T.truthy(type(urgentGreet) == "string" and urgentGreet ~= "", "packing_up trader gets urgent opening line")
        local choices = env.ConvoDep.AppendLandingChoices({}, {
            traderID = "tr_rv", actorID = "actor:tr_rv", role = "merchant", mode = "in_person",
            context = { worldAgeHours = 22.8 },
        })
        T.truthy(#choices >= 2, "packing_up promotes urgent departure and extend chips on landing")

        local fakeLanding = { nodes = { landing = { npc = "", choices = function() return {} end } } }
        env.ConvoDep.ApplyDepartingSoonCallOverride(fakeLanding, {
            traderID = "tr_rv", actorID = "actor:tr_rv",
            incMeta = { canExtend = true }, conversationContext = { worldAgeHours = 22.8 },
        })
        T.truthy(type(fakeLanding.nodes.landing.npc) == "string" and fakeLanding.nodes.landing.npc ~= "", "incoming call sets trader departing-soon prompt")
        local callChoices = fakeLanding.nodes.landing.choices({}, nil)
        T.equal(#callChoices, 3, "departing-soon call exposes on_my_way, extend_wait, call_it_off")
        local omwReply = callChoices[1].response()
        T.truthy(type(omwReply) == "string" and omwReply ~= "", "on_my_way response resolves from Dialogue pool")

        -- Conversation hold blocks expiry; releasing hold lets cadence roll out
        env.setConvHeld(true)
        env.Runtime.NextDepartureTickAt = nil
        env.Runtime.EvaluateDepartureCadence(23.5)
        T.equal(env.traderStore.tr_rv.ca.lifecycleState, "waiting", "active conversation hold pauses rendezvous departure")

        env.setConvHeld(false)
        env.Runtime.NextDepartureTickAt = nil
        env.Runtime.EvaluateDepartureCadence(23.6)
        T.equal(env.traderStore.tr_rv.ca.lifecycleState, "traveling", "releasing conversation hold allows immediate departure")
    end)

    T.test("player_turf_force_leave_social_walkaway_and_resident_guard", function()
        local env = setupWorldEnv()
        env.traderStore.tr_base = {
            id = "tr_base", n = "Jolene", g = "fac_base", s = "READY", b = 200, v = 1,
            ca = {
                actorID = "actor:tr_base", provider = "stub_prov", worldRole = "roaming",
                lifecycleState = "cooldown", currentSettlementID = "player_camp",
                cooldownUntil = 25.0, plannedNextSettlementID = "rosewood",
            },
        }
        env.traderStore.tr_res = {
            id = "tr_res", n = "Hank", s = "READY", b = 200, v = 1,
            ca = {
                actorID = "actor:tr_res", provider = "stub_prov", worldRole = "resident",
                lifecycleState = "idle", currentSettlementID = "muldraugh",
            },
        }

        -- Resident cannot be forced out
        local resDeny = env.Departure.ForceDepart("actor:tr_res", "forced_out", { approval = 0 }, 21.0)
        T.equal(resDeny.ok, false, "resident trader refuses force_leave")
        T.equal(resDeny.reason, "cannot_force_leave_resident", "resident reason reported")

        -- Roaming trader at player-owned settlement CAN be forced out and immediately departs
        local turfOut = env.Departure.ForceDepart("actor:tr_base", "forced_out", { approval = 0 }, 21.0)
        T.equal(turfOut.ok, true, "player_turf force_leave succeeds")
        T.equal(env.traderStore.tr_base.ca.lifecycleState, "traveling", "forced-out trader immediately begins journey")
        T.equal(env.startedJourneys[#env.startedJourneys].dest, "rosewood", "forced-out trader departs to planned destination")

        -- HandleSocialEscalation("walk_away") routes through ActorDeparture.ForceDepart
        env.traderStore.tr_walk = {
            id = "tr_walk", n = "Sal", s = "READY", b = 200, v = 1,
            ca = {
                actorID = "actor:tr_walk", provider = "stub_prov", worldRole = "roaming",
                lifecycleState = "cooldown", currentSettlementID = "muldraugh",
                cooldownUntil = 26.0, plannedNextSettlementID = "rosewood",
            },
        }
        local okEsc, outcome = env.World.HandleSocialEscalation("tr_walk", env.traderStore.tr_walk, nil, "walk_away")
        T.equal(okEsc, true, "HandleSocialEscalation walk_away succeeds")
        T.equal(outcome, "walk_away", "outcome stays walk_away")
        T.equal(env.traderStore.tr_walk.ca.lifecycleState, "traveling", "walk_away moves trader through unified departure")
    end)

    T.test("dtlive_conversation_hold_and_en_tl_dialogue_parity", function()
        local env = setupWorldEnv()
        -- Verify DTLive_TraderWorldProvider conversation hold & release API against real code
        local provSrc = T.read("DTLive", "server", "DTLive/DTLive_TraderWorldProvider.lua")
        local movSrc = T.read("DTLive", "server", "DTLive/DTLive_TraderWorldProvider_Movement.lua")
        T.contains(provSrc, "function Provider.isConversationHeld", "DTLive exposes isConversationHeld")
        T.contains(provSrc, "function Provider.ReleaseConversationHold", "DTLive exposes ReleaseConversationHold")
        T.contains(provSrc, "isConversationHeld = Provider.isConversationHeld", "DTLive registers isConversationHeld on Providers")
        T.contains(movSrc, "clearStaleMobileVisit", "DTLive clears stale mobile.visit on movement start")

        -- Verify all 10 DT trader departure pools exist in EN and resolve in TL
        local pools = {
            "dt.trader.departure.winding_down",
            "dt.trader.departure.packing_up",
            "dt.trader.departure.rolling_out",
            "dt.trader.departure.ask_reply",
            "dt.trader.departure.extend_accept",
            "dt.trader.departure.extend_refuse",
            "dt.trader.departure.bad_mood",
            "dt.trader.departure.opening_urgent",
            "dt.trader.rv_call_departing_soon",
            "dt.trader.rv_call_on_my_way_dep",
        }
        env.Dialogue.SetLanguage("TL")
        require "DTCommon/Dialogue/Text/TL/trader_departure_tl"
        for i = 1, #pools do
            T.truthy(env.Dialogue.HasPool(pools[i]), "EN pool exists: " .. pools[i])
            local tlLine = env.Dialogue.Select(pools[i], { stance = "neutral" }, { ["slot.time_phrase"] = "dalawang oras", ["slot.destination"] = "Rosewood" }, "tl_" .. tostring(i))
            T.truthy(type(tlLine) == "string" and tlLine ~= "", "TL overlay resolves: " .. pools[i])
        end
        env.Dialogue.SetLanguage("EN")
    end)
end)

T.finish("caravans_excursions.trader_departure_schedule")
