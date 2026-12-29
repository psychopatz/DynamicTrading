-- K3 DynamicTrading live market/route fact provider & spoken action bridge tests.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_radio_ui.k3_dt_actions", function()
    T.test("market_route_provider_and_trade_lockout_gate", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
        })
        local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
        local Bridge = require "DTCommon/Conversation/DTFactProviders"

        local f = Facts.Query("dt.market_and_route", {
            market = { priceMultiplier = 1.35, scarceCategory = "ammo" },
            caravan = { origin = "Rosewood", destination = "Muldraugh" },
            isTradeLockedOut = false,
        })
        T.equal(f.scarceCategory, "ammo", "scarce category surfaced")
        T.equal(f.destination, "Muldraugh", "destination surfaced")

        local blocked = Bridge.ResolveSpokenAction({ action = "TRADE_OPEN" }, { isTradeLockedOut = true })
        T.truthy(blocked and blocked.allowed == false and blocked.reason == "trade_locked_out", "honors IsTradeLockedOut")

        local ok = Bridge.ResolveSpokenAction({ action = "TRADE_OPEN" }, { isTradeLockedOut = false })
        T.truthy(ok and ok.allowed == true and ok.dispatch == "open_trade_window", "opens trade window when unlocked")

        local cancel = Bridge.ResolveSpokenAction({ action = "CANCEL_RENDEZVOUS" }, {})
        T.truthy(cancel and cancel.dispatch == "handleCancelRendezvous", "cancels rendezvous")

        local pin = Bridge.ResolveSpokenAction({ action = "RADIO_CHECKIN" }, { radioTrackingDurationHours = 8 })
        T.truthy(pin and pin.dispatch == "refresh_tracking_pin" and pin.pinDurationHours == 8, "refreshes tracking pin")
    end)
end)

T.finish()
