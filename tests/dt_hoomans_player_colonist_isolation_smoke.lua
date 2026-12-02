local T = require "tests/support/test"

local DTHOOMANS_ROOT = "Contents/mods/DTHoomans/42.23/media/lua/"
local removedTraders = {}
local roleChanges = {}
local existingTraders = {
    ["dt_faction_player_1"] = {
        p = "npc_colonist_1",
        l = "npc_colonist_1",
        m = { "npc_colonist_1", "npc_colonist_2", "npc_colonist_3" },
    },
}

DTCommon = {
    Storage = {
        IsAuthority = function() return true end,
    },
    TraderService = {
        Create = function() return nil, "should_not_create" end,
        BindFaction = function() return false, "should_not_bind" end,
        GetRecord = function(id) return existingTraders[id] end,
        Remove = function(id)
            removedTraders[id] = true
            existingTraders[id] = nil
            return true
        end,
        ForEach = function(cb)
            for id, rec in pairs(existingTraders) do cb(id, rec) end
        end,
    },
    TraderWorld = {},
    T = function(_, fallback) return fallback end,
}

local playerFaction = {
    id = "faction_player_1",
    archetypeID = "settler",
    status = "active",
    ownerPlayerKey = "player:alice",
    memberIDs = {
        npc_colonist_1 = true,
        npc_colonist_2 = true,
        npc_colonist_3 = true,
    },
}

local npcRecords = {
    npc_colonist_1 = { id = "npc_colonist_1", recruited = true, colonyOwned = true },
    npc_colonist_2 = { id = "npc_colonist_2", recruited = true, colonyOwned = true },
    npc_colonist_3 = { id = "npc_colonist_3", recruited = true, colonyOwned = true },
}

PNC = {
    Core = { IsAuthority = function() return true end },
    Registry = {
        Get = function(id) return npcRecords[id] end,
        GetLiveZombie = function() return { isDead = function() return false end } end,
    },
    Factions = {
        Get = function(id)
            if id == "faction_player_1" then return playerFaction end
            return nil
        end,
        List = function() return { playerFaction } end,
        GetMembers = function(id)
            if id ~= "faction_player_1" then return {} end
            return {
                { npcID = "npc_colonist_1", affiliation = { role = "trader" } },
                { npcID = "npc_colonist_2", affiliation = { role = "civilian" } },
                { npcID = "npc_colonist_3", affiliation = { role = "civilian" } },
            }
        end,
        GetNPCAffiliation = function(npcID)
            if npcID == "npc_colonist_1" then
                return { factionID = "faction_player_1", role = "trader" }
            end
            return nil
        end,
        SetNPCRole = function(npcID, role)
            roleChanges[npcID] = role
            return true
        end,
    },
}

package.preload["DTCommon/DTCommon_TraderWorld"] = function() return DTCommon.TraderWorld end
package.preload["PsychopatzCore/Conversation/PsychopatzConversationTextCatalog"] = function()
    return { Source = function(spec) return spec end }
end

T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_SettlementTraderStaffing.lua")
T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_SettlementTrader.lua")
T.load(DTHOOMANS_ROOT .. "server/DTHoomans/DTHoomans_Server.lua")
local Provider = T.load(DTHOOMANS_ROOT .. "client/DTHoomans/DTHoomans_Context.lua")
T.load(DTHOOMANS_ROOT .. "shared/DTHoomans/DTHoomans_Conversation.lua")

-- 1. SettlementTraderStaffing must skip player-owned settler factions.
local staffOk, staffReason = PNC.SettlementTraderStaffing.EnsureTrader("faction_player_1", 10)
T.falsy(staffOk, "player faction must not be staffed with a DT trader")
T.equal(staffReason, "player_faction", "explicit player_faction skip reason")

-- 2. SettlementTrader.EnsureTraderForFaction must skip AND clean up stale bindings + role.
local bindOk, bindReason = DTHoomans.Settlement.EnsureTraderForFaction("faction_player_1")
T.falsy(bindOk, "player faction must not be bound as a DT settlement trader")
T.equal(bindReason, "player_faction", "explicit player_faction bind skip reason")
T.truthy(removedTraders["dt_faction_player_1"], "stale DT trader record for player faction is removed")
T.equal(roleChanges["npc_colonist_1"], "civilian", "wrongly promoted colonist trader role is reset to civilian")

-- 3. Context menu must not expose Trade on a recruited colonist even if stale cache exists.
DTHoomans.Client.BindTrader("dt_stale", "npc_colonist_1", { "npc_colonist_2" })
T.falsy(Provider.isEnabled({ id = "npc_colonist_1", recruited = true }),
    "recruited colonist must not show Trade context option")

-- 4. Conversation role must not classify a recruited colonist as trader or caravan guard.
T.equal(DTHoomans.Conversation.RoleForNPC("npc_colonist_1"), nil,
    "recruited colonist must not have DT merchant/guard conversation role")

-- 5. Server ValidateTraderAccess must reject trade requests targeting a recruited colonist.
local accessOk, accessReason = DTHoomans.ValidateTraderAccess(
    { getX = function() return 0 end, getY = function() return 0 end },
    { p = "npc_colonist_1" },
    "trade",
    "npc_colonist_1"
)
T.falsy(accessOk, "server must reject trade access on recruited colonist")
T.equal(accessReason, "merchant_is_colonist", "explicit merchant_is_colonist rejection reason")

T.finish("dt_hoomans_player_colonist_isolation_smoke")
