-- DynamicTrading adopter bridge into PsychopatzCore's unified Actor UI shells.
-- Works identically in DT_STANDALONE (PNC == nil, with PH disclaimer tabs) and
-- DT_EXPANDED (ProjectHoomans overrides those tabs automatically).
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.CoreActorUIBridge = DTCommon.CoreActorUIBridge or {}

local Bridge = DTCommon.CoreActorUIBridge

local function findTraderForActor(actorID)
    actorID = tostring(actorID or "")
    if actorID == "" then return nil, nil end
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then return nil, nil end
    local foundID, foundRec = nil, nil
    service.ForEach(function(tid, rec)
        if foundID then return end
        local ca = rec and rec.ca or nil
        if ca and tostring(ca.actorID or "") == actorID then
            foundID, foundRec = tid, rec
            return
        end
        if type(rec and rec.m) == "table" then
            for i = 1, #rec.m do
                if tostring(rec.m[i] or "") == actorID then
                    foundID, foundRec = tid, rec
                    return
                end
            end
        end
    end)
    return foundID, foundRec
end

local function traderInfoRows(traderID, rec)
    local rows = {}
    if not traderID or type(rec) ~= "table" then return rows end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    rows[#rows + 1] = { label = "Trader ID", value = tostring(traderID) }
    rows[#rows + 1] = { label = "Lifecycle", value = tostring(ca.lifecycleState or "idle") }
    if ca.journeyKind then
        rows[#rows + 1] = { label = "Journey Kind", value = tostring(ca.journeyKind) }
    end
    if ca.destinationSettlementID then
        rows[#rows + 1] = { label = "Destination", value = tostring(ca.destinationSettlementID) }
    end
    if type(ca.recentSettlements) == "table" and #ca.recentSettlements > 0 then
        rows[#rows + 1] = { label = "Recent Towns", value = table.concat(ca.recentSettlements, ", ") }
    end
    local fb = rec.socialFeedback and rec.socialFeedback["player:local"] or nil
    if type(fb) == "table" and fb.priceModifier then
        rows[#rows + 1] = { label = "Price Mod", value = string.format("%.2fx", tonumber(fb.priceModifier) or 1) }
    end
    return rows
end

function Bridge.OpenCharacter(actorID, seedContext)
    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    if not cw then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        if ok then cw = loaded end
    end
    if cw and type(cw.Open) == "function" then
        return cw.Open(actorID, "Info", seedContext)
    end
    return nil, "character_window_unavailable"
end

function Bridge.OpenRelationships(actorID)
    local rui = PsychopatzCore and PsychopatzCore.RelationshipDebugUI or nil
    if not rui then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        if ok then rui = loaded end
    end
    if rui and type(rui.Open) == "function" then
        return rui.Open(actorID)
    end
    return nil, "relationship_ui_unavailable"
end

function Bridge.Install()
    if Bridge._installed then return true end
    local core = PsychopatzCore
    if not core then return false end

    local cw = core.CharacterWindow
    if not cw then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/CharacterWindow/PsychopatzCharacterWindow")
        if ok then cw = loaded end
    end
    if cw and type(cw.RegisterDataProvider) == "function" then
        cw.RegisterDataProvider("DynamicTrading", function(actorID)
            local tid, rec = findTraderForActor(actorID)
            if not tid or not rec then return nil end
            local ca = type(rec.ca) == "table" and rec.ca or {}
            local portraitSpec = nil
            local coreClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if not coreClient then
                local ok, loaded = pcall(require, "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
                if ok then coreClient = loaded end
            end
            if coreClient and type(coreClient.GetActor) == "function" and type(coreClient.GetPortraitSpec) == "function" then
                local proj = coreClient.GetActor(actorID)
                if proj then portraitSpec = coreClient.GetPortraitSpec(proj) end
            end
            return {
                displayName = tostring(rec.n or rec.displayName or tid),
                role = tostring(rec.role or ca.worldRole or "trader"),
                provider = tostring(ca.provider or "DTAbstract"),
                presenceState = tostring(ca.providerState or "abstract"),
                portraitSpec = portraitSpec,
                extraInfoRows = traderInfoRows(tid, rec),
            }
        end)
    end

    local rui = core.RelationshipDebugUI
    if not rui then
        local ok, loaded = pcall(require, "PsychopatzCore/UI/Relationships/PsychopatzRelationshipDebugWindow")
        if ok then rui = loaded end
    end
    if rui and type(rui.RegisterSection) == "function" then
        rui.RegisterSection("dt.trader", "Dynamic Trading", 40, function(snapshot)
            local actorID = snapshot and snapshot.actorID or nil
            local tid, rec = findTraderForActor(actorID)
            if not tid then return nil end
            return traderInfoRows(tid, rec)
        end)
    end

    local debugClient = core.ActorDebugClient
    if not debugClient then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActorDebugClient")
        if ok then debugClient = loaded end
    end
    if debugClient and type(debugClient.RegisterRosterProvider) == "function" then
        debugClient.RegisterRosterProvider("DynamicTrading", function()
            local service = DTCommon and DTCommon.TraderService or nil
            if not service or type(service.ForEach) ~= "function" then return {} end
            local out = {}
            service.ForEach(function(tid, rec)
                local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or {}
                local actorID = ca.actorID
                if actorID and tostring(actorID) ~= "" then
                    local fb = rec.socialFeedback and rec.socialFeedback["player:local"] or nil
                    out[#out + 1] = {
                        id = tostring(actorID),
                        name = tostring(rec.n or rec.displayName or tid),
                        role = tostring(rec.role or ca.worldRole or "trader"),
                        provider = tostring(ca.provider or "DTAbstract"),
                        presenceState = tostring(ca.providerState or "abstract"),
                        approval = fb and (tonumber(fb.approval) or 0) or 0,
                        respect = fb and (tonumber(fb.respect) or 0) or 0,
                        hostilityCount = fb and (tonumber(fb.hostilityCount) or 0) or 0,
                    }
                end
            end)
            return out
        end)
    end

    Bridge._installed = true
    return true
end

Bridge.Install()

return Bridge
