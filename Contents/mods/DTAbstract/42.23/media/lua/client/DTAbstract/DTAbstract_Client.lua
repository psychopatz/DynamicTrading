if DTAbstract and DTAbstract.Enabled == false then return end
DTAbstract = DTAbstract or {}
DTAbstract.Client = DTAbstract.Client or {}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

local function hasRadio(player)
    if not DTAbstract.RequireRadio then return true end
    local radioState = PsychopatzCore and PsychopatzCore.RadioDeviceState
    if radioState and type(radioState.FindActivePlayerDevice) == "function"
        and radioState.FindActivePlayerDevice(player)
    then
        return true
    end
    local inventory = player and player.getInventory and player:getInventory() or nil
    if not inventory or type(inventory.containsTypeRecurse) ~= "function" then
        return false
    end
    return inventory:containsTypeRecurse("Base.WalkieTalkie")
        or inventory:containsTypeRecurse("Base.HamRadio1")
end

local function addRadioOption(playerNum, context)
    local player = getSpecificPlayer and getSpecificPlayer(playerNum) or nil
    local candidates = {}
    if not player or not hasRadio(player) then return end
    if not DTCommon or not DTCommon.TraderService
        or type(DTCommon.TraderService.ForEach) ~= "function"
    then
        return
    end
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    DTCommon.TraderService.ForEach(function(traderID, record)
        local status = record and record.s or DTCommon.STATUS_READY
        local hasIdentity = record and (
            (record.ca and tostring(record.ca.actorID or "") ~= "")
            or record.p or record.l
        )
        if record and record.a == 1
            and status ~= DTCommon.STATUS_AWAY
            and hasIdentity
        then
            local actorID = record.ca and record.ca.actorID or nil
            local publicName = (pres and type(pres.ResolvePublicName) == "function")
                and pres.ResolvePublicName(traderID, actorID, record, { fallback = "Unknown Trader" })
                or "Unknown Trader"
            candidates[#candidates + 1] = {
                id = traderID,
                actorID = actorID,
                name = tostring(publicName),
            }
        end
    end)
    PC_Util.sort(candidates, PC_Util.compareIdAsc)
    for _, candidate in ipairs(candidates) do
        context:addOption(
            DTCommon.T("DTAbstract_Radio_ContactCaravanTrader",
                "[Radio] Contact Caravan Trader")
                .. ": " .. candidate.name,
            nil,
            function()
                local Bridge = DTAbstract and DTAbstract.CoreConversation or nil
                if not Bridge then
                    local loaded = require "DTAbstract/DTAbstract_CoreConversation"
                    if type(loaded) == "table" then Bridge = loaded end
                end
                if Bridge and type(Bridge.Request) == "function" then
                    Bridge.Request(candidate.id, "radio", {
                        actorID = candidate.actorID,
                    })
                end
            end
        )
    end
end

local function onFillWorldObjectContextMenu(playerNum, context, _, test)
    if test or not DTAbstract.Enabled or not context then return end
    -- Radio trader contact lives strictly inside the Radio OS walkie-talkie
    -- interface (not the world right-click menu).
    -- Opt-in UI-only preview: no remote access, trading, or power bypass.
    -- Deliberately accessible as a development tool without a radio item.
    if DTAbstract.EnableRadioOSPreview == true
        and DTAbstract.RadioOS and DTAbstract.RadioOS.OpenPreview
    then
        context:addOption("[Radio OS] Preview (development)", nil,
            function()
                DTAbstract.RadioOS.OpenPreview(playerNum, "Base.WalkieTalkie5")
            end)
    end
end

local TickBusMod = require "PsychopatzCore/Events/PC_TickBus"
local lifecycleBus = (PsychopatzCore and PsychopatzCore.LifecycleBus)
    or (type(TickBusMod) == "table" and TickBusMod.LifecycleBus) or nil
if lifecycleBus and type(lifecycleBus.OnWorldContextMenu) == "function" then
    lifecycleBus.OnWorldContextMenu("dtabstract.client_context", onFillWorldObjectContextMenu, 70)
end

return DTAbstract.Client
