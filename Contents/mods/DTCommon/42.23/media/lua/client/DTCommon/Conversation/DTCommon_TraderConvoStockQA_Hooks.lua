-- Core NLU Autocomplete (`dtcommon.trader_stock`) and MixedInitiative proactive
-- commerce hook (`dt.commerce_proactive`) registrations for DTCommon.TraderConvoStockQA.
-- Kahlua2-safe Lua 5.1; <= 100 LOC.

DTCommon = DTCommon or {}

local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local Match = require "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match"

-- 1. Live trader stock into Core's reusable NLU Autocomplete provider
do
    local ac = PsychopatzCore and PsychopatzCore.ConvoEngine
        and PsychopatzCore.ConvoEngine.NLU
        and PsychopatzCore.ConvoEngine.NLU.Autocomplete or nil
    if ac and type(ac.RegisterNpcInventoryProvider) == "function" then
        ac.RegisterNpcInventoryProvider("dtcommon.trader_stock", function(options)
            local ctx = type(options) == "table" and options.context or nil
            local traderID = (type(ctx) == "table" and (ctx.traderID or ctx.targetID))
                or (type(options) == "table" and options.traderID) or nil
            if not traderID or tostring(traderID) == "" then return nil end
            local rows = Match.CollectStockRows(tostring(traderID), ctx)
            if type(rows) ~= "table" or #rows == 0 then return nil end
            local out = {}
            for i = 1, #rows do
                local r = rows[i]
                local name = r and r.name
                if name and tostring(name) ~= "" then
                    out[#out + 1] = {
                        label = tostring(name),
                        fullType = r.fullType,
                        iconFullType = r.fullType,
                        category = r.category,
                        qty = r.qty,
                        unitPrice = r.unitPrice,
                    }
                end
            end
            return out
        end)
    end
end

-- 2. Trader proactive commerce hooks (CaravanWealth + WantedOrders) into Core MixedInitiative
do
    local MI = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.MixedInitiative or nil
    if MI and type(MI.RegisterProvider) == "function" then
        MI.RegisterProvider("dt.commerce_proactive", {
            owner = "DynamicTrading",
            priority = 62,
            evaluate = function(wm, _, ctx)
                if type(ctx) ~= "table" or ctx.isTrader ~= true or not ctx.traderID then return nil end
                if wm.lastProactiveCommerceTag then return nil end
                local rec = Context.RecordFor(ctx.traderID)
                local wealthMod = rawget(DTCommon, "CaravanWealth")
                if rec and wealthMod and type(wealthMod.CarryBreakdown) == "function" then
                    local carry = wealthMod.CarryBreakdown(rec)
                    if carry and #(carry.wornBags or {}) == 0 then
                        wm.lastProactiveCommerceTag = "needs_bag"
                        return {
                            question = "By the way - if you've got a spare backpack or duffel, I'll pay strong for it to haul more stock.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    elseif carry and carry.coldStorage ~= true then
                        wm.lastProactiveCommerceTag = "needs_cooler"
                        return {
                            question = "Side note - if you ever run across a cooler, bring it my way so I can haul fresh food.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    end
                end
                local sid = ctx.settlementID or (rec and rec.ca and (rec.ca.currentSettlementID or rec.ca.homeSettlementID))
                local wanted = sid and rawget(DTCommon, "WantedOrders") or nil
                if wanted and type(wanted.GenerateForSettlement) == "function" and type(wanted.FormatSummary) == "function" then
                    local wText = wanted.FormatSummary(wanted.GenerateForSettlement(sid, { limit = 1 }))
                    if type(wText) == "string" and wText ~= "" then
                        wm.lastProactiveCommerceTag = "wanted"
                        return {
                            question = "Heads up - folks here are paying extra for " .. wText .. " if you've got any to offload.",
                            qud = { kind = "YES_NO", topic = "buying_policy", ttlTurns = 2 },
                        }
                    end
                end
                return nil
            end,
        })
    end
end

return true
