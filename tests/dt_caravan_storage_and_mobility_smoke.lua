-- Smoke test for optimized caravan travel scoring (DTCommon_CaravanStorage retired in Phase 4).
local dtCommon = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/42.23/media/lua/shared/?.lua"
local dtHoomans = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTHoomans/42.23/media/lua/server/?.lua"
package.path = dtCommon .. ";" .. dtHoomans .. ";" .. package.path

local function assertEqual(actual, expected, msg)
    if actual ~= expected then
        error(string.format("%s: expected=%s actual=%s", msg, tostring(expected), tostring(actual)), 2)
    end
end
local function assertTruthy(v, msg)
    if not v then error(msg .. ": expected truthy", 2) end
end

DTCommon = DTCommon or {}
-- Optimized DTHoomans_CommercialMobility travel scoring (distance decay, revisit cooldown, low-stock restock bias, cache)
local listCalls = 0
DTCommon.SettlementMarket = {
    Get = function()
        return { categories = { Food = { demand = 0.7, supply = 0.3 } } }
    end,
}
DTCommon.MarketEvents = {
    ListActive = function()
        listCalls = listCalls + 1
        return {}, { activeEventCount = 1 }
    end,
}
local Mobility = require "DTHoomans/DTHoomans_CommercialMobility"
local faction = { id = "f1", mobile = { x = 0, y = 0, recentSettlements = { "town_recent" } } }
local ctx = { at = 50, stockRatio = 0.2 }

local scoreNearNPC = Mobility.OpportunityScore(faction, { communityID = "town_near", x = 100, y = 0, playerOwned = false }, ctx)
local scoreFarNPC = Mobility.OpportunityScore(faction, { communityID = "town_far", x = 5000, y = 0, playerOwned = false }, ctx)
local scoreRecentNPC = Mobility.OpportunityScore(faction, { communityID = "town_recent", x = 100, y = 0, playerOwned = false }, ctx)
local scoreNearPlayer = Mobility.OpportunityScore(faction, { communityID = "player_base", x = 100, y = 0, playerOwned = true }, ctx)

assertTruthy(scoreNearNPC > scoreFarNPC, "distance decay favors nearby settlements over distant ones")
assertTruthy(scoreNearNPC > scoreRecentNPC, "revisit cooldown penalizes recently visited settlement")
assertTruthy(scoreNearNPC > scoreNearPlayer, "low-stock caravan prefers non-player NPC settlement to restock")

-- Cache hit on repeated score in same pump
local callsBefore = listCalls
Mobility.OpportunityScore(faction, { communityID = "town_near", x = 100, y = 0, playerOwned = false }, ctx)
assertEqual(listCalls, callsBefore, "per-pump cache avoids redundant MarketEvents lookups")

print("dt_caravan_storage_and_mobility_smoke: ok")
