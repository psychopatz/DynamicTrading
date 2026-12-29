-- Non-mocked DynamicTrading tests for emergent utility-weighted HAGGLE outcomes
-- (greedy materialism=88 vs generous trader) and strict non-probabilistic IsTradeLockedOut.
-- Runs cleanly under both dt_standalone (PNC == nil) and dt_expanded.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

T.suite("conversation_radio_ui.haggle_emergent_utility", function()
    T.test("greedy_vs_generous_haggle_divergence_and_hard_trade_lockout", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" },
            { "PsychopatzCore", "shared" },
            { "DTCommon", "common" },
            { "DTCommon", "shared" },
        })
        local Haggle = require("DTCommon/DTCommon_HaggleService")
        T.truthy(type(Haggle.ResolveEmergentOutcome) == "function", "ResolveEmergentOutcome attached to DTCommon.Haggle")

        -- 1. Greedy trader (materialism=88) holds firm/counters strongly while retaining
        --    real emergent warm/friendly chance to cave across seeds.
        local greedyCounts = { HOLD_FIRM = 0, COUNTER_OFFER = 0, ACCEPT_DISCOUNT = 0, GET_ANNOYED = 0 }
        for i = 1, 100 do
            local out = Haggle.ResolveEmergentOutcome({
                axes = { materialism = 88, compassion = 35, aggression = 45, sociability = 50, forgiveness = 50 },
                approval = 28, padV = 18, requestedDiscount = 0.14, patience = 3,
                seed = "dt_hag_greedy:" .. tostring(i),
            })
            greedyCounts[out] = (greedyCounts[out] or 0) + 1
        end
        T.truthy(greedyCounts.HOLD_FIRM >= 35, "greedy trader predominantly holds firm (got " .. tostring(greedyCounts.HOLD_FIRM) .. ")")
        T.truthy((greedyCounts.HOLD_FIRM + greedyCounts.COUNTER_OFFER) >= 70, "greedy trader resists direct discount strongly")
        T.truthy((greedyCounts.ACCEPT_DISCOUNT + greedyCounts.COUNTER_OFFER) >= 5, "warm greedy trader retains real emergent chance to cave/counter")

        -- 2. Generous compassionate trader predominantly accepts discount.
        local genAccept = 0
        for i = 1, 60 do
            local out = Haggle.ResolveEmergentOutcome({
                axes = { materialism = 15, compassion = 88, aggression = 15, sociability = 75, forgiveness = 80 },
                approval = 45, padV = 25, requestedDiscount = 0.12, patience = 3,
                seed = "dt_hag_gen:" .. tostring(i),
            })
            if out == "ACCEPT_DISCOUNT" then genAccept = genAccept + 1 end
        end
        T.truthy(genAccept >= 36, "generous trader predominantly accepts discount (got " .. tostring(genAccept) .. "/60)")

        -- 3. Hard non-probabilistic IsTradeLockedOut & zero-patience safety lock.
        for i = 1, 20 do
            local outLock, diagLock = Haggle.ResolveEmergentOutcome({
                axes = { materialism = 5, compassion = 99 },
                approval = 100, padV = 80, isTradeLockedOut = true,
                seed = "dt_hag_lock:" .. tostring(i),
            })
            T.equal(outLock, "GET_ANNOYED", "IsTradeLockedOut strictly hard-locks GET_ANNOYED")
            T.equal(diagLock.hardLocked, true, "lockout reports hardLocked=true")

            local outPat = Haggle.ResolveEmergentOutcome({
                axes = { materialism = 5, compassion = 99 },
                approval = 100, seed = "dt_hag_pat:" .. tostring(i),
            }, { patience = 0, lockedOut = false })
            T.equal(outPat, "GET_ANNOYED", "exhausted session patience strictly hard-locks GET_ANNOYED")
        end
    end)
end)

T.finish("conversation_radio_ui.haggle_emergent_utility")
