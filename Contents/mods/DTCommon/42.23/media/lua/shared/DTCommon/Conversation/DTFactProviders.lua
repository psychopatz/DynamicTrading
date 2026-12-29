-- DynamicTrading K3 live market/route fact provider & spoken trader action bridge.
-- Strictly respects IsTradeLockedOut cutoff gate and refreshes timed map tracking
-- pins (RadioTrackingDurationHours) on radio check-ins.
-- Kahlua2-safe Lua 5.1; pure tables, zero bare table.sort, zero closures.

local Facts = require "PsychopatzCore/ConvoEngine/Facts/ConvoFactsRegistry"
local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"

DTCommon = DTCommon or {}
DTCommon.Conversation = DTCommon.Conversation or {}

local Bridge = DTCommon.Conversation.SpokenActionBridge or {}
DTCommon.Conversation.SpokenActionBridge = Bridge

Bridge.VERSION = 1

-- Register live read-only market & route provider: dt.market_and_route
Facts.RegisterProvider("dt.market_and_route", {
    owner = "DynamicTrading",
    priority = 60,
    query = function(ctx)
        local market = type(ctx.market) == "table" and ctx.market or {}
        local caravan = type(ctx.caravan) == "table" and ctx.caravan or {}
        local locked = (ctx.isTradeLockedOut == true) or (market.lockedOut == true)
        return {
            available = (ctx.market ~= nil or ctx.caravan ~= nil),
            priceMultiplier = tonumber(market.priceMultiplier) or 1.0,
            scarceCategory = tostring(market.scarceCategory or "medical"),
            destination = tostring(caravan.destination or "unknown"),
            origin = tostring(caravan.origin or "unknown"),
            lockedOut = locked,
            provenance = "witnessed",
        }
    end,
})

function Bridge.ResolveSpokenAction(ir, ctx)
    if type(ir) ~= "table" then return nil end
    ctx = type(ctx) == "table" and ctx or {}
    local action = string.upper(tostring(ir.action or ""))
    local topic = string.lower(tostring(ir.topic or ""))

    if action == "TRADE_OPEN" or topic == "trade" then
        if ctx.isTradeLockedOut == true then
            return {
                allowed = false,
                action = "TRADE_OPEN",
                reason = "trade_locked_out",
                text = "Pack's already strapped down for departure - catch me at the next stop.",
            }
        end
        return {
            allowed = true,
            action = "TRADE_OPEN",
            dispatch = "open_trade_window",
        }
    end

    if action == "HAGGLE" or topic == "haggle" then
        if ctx.isTradeLockedOut == true then
            return {
                allowed = false,
                action = "HAGGLE",
                utilityOutcome = "GET_ANNOYED",
                reason = "trade_locked_out",
                text = "Not cutting deals while I'm locked down - catch me at the next stop.",
            }
        end
        local haggleMod = rawget(DTCommon, "Haggle")
        local uOut, uDiag = nil, nil
        if haggleMod and type(haggleMod.ResolveEmergentOutcome) == "function" then
            uOut, uDiag = haggleMod.ResolveEmergentOutcome(ctx, nil)
        end
        return {
            allowed = true,
            action = "HAGGLE",
            dispatch = "haggle",
            utilityOutcome = uOut,
            utilityDiag = uDiag,
        }
    end

    if action == "CANCEL_RENDEZVOUS" then
        return {
            allowed = true,
            action = "CANCEL_RENDEZVOUS",
            dispatch = "handleCancelRendezvous",
        }
    end

    if action == "RADIO_CHECKIN" then
        local hours = tonumber(ctx.radioTrackingDurationHours) or 6
        return {
            allowed = true,
            action = "RADIO_CHECKIN",
            dispatch = "refresh_tracking_pin",
            pinDurationHours = hours,
        }
    end

    return nil
end

if TurnPipeline and type(TurnPipeline.RegisterFactResponder) == "function" then
    TurnPipeline.RegisterFactResponder("dt.haggle_and_market", {
        owner = "DynamicTrading", priority = 64,
        matches = function(ir)
            local a = string.upper(tostring(ir.action or ""))
            local t = string.lower(tostring(ir.topic or ""))
            return a == "HAGGLE" or t == "haggle" or t == "market_rumors" or t == "destination"
        end,
        respond = function(ir, ctx)
            local mk = Facts.Query("dt.market_and_route", ctx, ir)
            if mk and mk.available then
                local topic = string.lower(tostring(ir.topic or ""))
                if topic == "destination" and mk.destination ~= "unknown" then
                    return "Heading toward " .. tostring(mk.destination) .. " next - roads are rough."
                elseif topic == "market_rumors" then
                    return tostring(mk.scarceCategory) .. " is running scarce right now, so prices are steep."
                end
            end
            return nil
        end,
    })
end

if TurnPipeline and type(TurnPipeline.RegisterSpokenActionBridge) == "function" then
    TurnPipeline.RegisterSpokenActionBridge("dt.spoken_actions", Bridge.ResolveSpokenAction, 60)
end
pcall(require, "DTCommon/Conversation/Packs/LoadPacks_EN")

return Bridge
