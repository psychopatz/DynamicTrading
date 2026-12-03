local T = require "tests/support/test"
T.addPackagePaths()

local handlers = {}
Events = {
    OnClientCommand = {
        Add = function(callback)
            handlers[#handlers + 1] = callback
        end,
    },
}

local player = {}
getSpecificPlayer = function() return player end
getPlayer = function() return player end
triggerEvent = function(...)
    _G.loopback = { ... }
end
sendServerCommand = nil

DTCommon = {
    TraderWorld = {
        Tick = function() return {} end,
    },
    TraderService = {
        GetRecord = function(id)
            if id ~= "trader:abstract:loopback" then return nil end
            return {
                ca = {
                    actorID = "actor:abstract:loopback",
                },
                m = {
                    "actor:abstract:loopback",
                    "actor:abstract:guard",
                },
            }
        end,
        ValidateTalkAccess = function(_, _, _, actorID)
            T.equal(actorID, "actor:abstract:guard",
                "abstract access validation lost the selected guard")
            return true, "radio_access_granted"
        end,
    },
}

DTAbstract = {
    TraderWorldProvider = {
        releaseTrader = function() return true end,
    },
    SurvivorWorldRuntime = {
        FindGroupForActor = function() return nil end,
    },
}

local Server = T.load(
    "DTAbstract",
    "server",
    "DTAbstract/DTAbstract_Server.lua"
)
T.truthy(Server, "server module loaded")
T.truthy(#handlers >= 1, "server command hook registered")

for i = 1, #handlers do
    handlers[i](
        "DTAbstract",
        "ConversationAccessRequest",
        player,
        {
            traderID = "trader:abstract:loopback",
            mode = "nearby",
            actorID = "actor:abstract:guard",
        }
    )
end

T.truthy(loopback, "single-player conversation response looped back")
T.equal(loopback[1], "OnServerCommand", "loopback event")
T.equal(loopback[2], "DTAbstract", "loopback module")
T.equal(loopback[3], "ConversationAccessResult", "loopback command")
T.equal(loopback[4].accepted, true, "conversation access accepted")
T.equal(loopback[4].actorID, "actor:abstract:guard",
    "selected canonical actor returned")

T.finish("dt_abstract_server_conversation_loopback_smoke")
