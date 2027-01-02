-- DynamicTrading adopter bridge into PsychopatzCore's unified Actor UI shells.
-- Works identically in DT_STANDALONE (PH == nil, with PH disclaimer tabs) and
-- DT_EXPANDED (ProjectHoomans overrides those tabs automatically).
-- Character Sheet receives clean player-facing labels ONLY; raw internal IDs
-- stay inside the debug Relationship / Monitor windows.
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.CoreActorUIBridge = DTCommon.CoreActorUIBridge or {}

local Bridge = DTCommon.CoreActorUIBridge

local function humanize(value, fallback)
    local text = tostring(value or "")
    if text == "" then return tostring(fallback or "") end
    text = string.gsub(text, "_", " ")
    local words = {}
    for w in string.gmatch(text, "%S+") do
        words[#words + 1] = string.upper(string.sub(w, 1, 1)) .. string.lower(string.sub(w, 2))
    end
    return #words > 0 and table.concat(words, " ") or tostring(fallback or "")
end

local function resolveSettlementName(settlementID)
    local id = tostring(settlementID or "")
    if id == "" then return nil end
    local ctx = DTCommon and DTCommon.TraderConvoContext or nil
    if ctx and type(ctx.PlaceName) == "function" then
        local name = ctx.PlaceName(id)
        if name and name ~= "" and name ~= id then
            return tostring(name)
        end
    end
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if dir and type(dir.Get) == "function" then
        local entry = dir.Get(id)
        if entry and entry.name and entry.name ~= "" then
            return tostring(entry.name)
        end
    end
    -- Hide raw generated IDs (e.g. cm_gen_a3bfc) from player-facing Character Sheet.
    if string.match(id, "^cm_gen_") or string.match(id, "^tr_gen_") or string.match(id, "^n_gen_") then
        return nil
    end
    return humanize(id, nil)
end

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

-- Developer-only rows for RelationshipDebugUI (raw IDs stay strictly in debug).
local function traderDebugRows(traderID, rec)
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

-- Player-facing rows for CharacterWindow Info tab (zero raw IDs or dev jargon).
local function traderPlayerInfoRows(rec)
    local rows = {}
    if type(rec) ~= "table" then return rows end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    local destName = resolveSettlementName(ca.destinationSettlementID)
    if destName then
        rows[#rows + 1] = { label = "Destination", value = destName }
    end
    if type(ca.recentSettlements) == "table" and #ca.recentSettlements > 0 then
        local names = {}
        for i = 1, #ca.recentSettlements do
            local resolved = resolveSettlementName(ca.recentSettlements[i])
            if resolved then names[#names + 1] = resolved end
        end
        if #names > 0 then
            rows[#rows + 1] = { label = "Recent Towns", value = table.concat(names, ", ") }
        end
    end
    local fb = rec.socialFeedback and rec.socialFeedback["player:local"] or nil
    if type(fb) == "table" and fb.priceModifier then
        rows[#rows + 1] = { label = "Trade Rate", value = string.format("%.2fx", tonumber(fb.priceModifier) or 1) }
    end
    return rows
end

local function normalizeTraits(raw, seed)
    require "DTCommon/DTCommon_TradeTraits"
    local coreTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if not coreTraits then
        local loadedT = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorTraits")
        if type(loadedT) == "table" then coreTraits = loadedT end
    end
    if type(raw) ~= "table" and coreTraits and type(coreTraits.Generate) == "function" and seed and seed ~= "" then
        -- Deterministically unfold traits for older saved abstract traders.
        raw = coreTraits.Generate(seed, { groups = { "trade_style", "trade_temperament", "trade_focus" } })
    end
    if coreTraits and type(coreTraits.ResolvePresentationList) == "function" and type(raw) == "table" then
        return coreTraits.ResolvePresentationList(raw)
    end
    if type(raw) ~= "table" then return nil end
    local out = {}
    for i = 1, #raw do
        local item = raw[i]
        if type(item) == "table" then
            out[#out + 1] = {
                id = tostring(item.id or item.label or i),
                label = humanize(item.label or item.id or "", "Trait"),
                description = tostring(item.description or item.label or ""),
                iconPath = item.iconPath,
            }
        elseif type(item) == "string" and item ~= "" then
            out[#out + 1] = {
                id = item,
                label = humanize(item, item),
                description = humanize(item, item),
                iconPath = "media/ui/Traits/trait_" .. string.lower(item) .. ".png",
            }
        end
    end
    return out
end

local function buildMarketGossipSections(rec)
    local dtGossip = DTCommon and DTCommon.Gossip or nil
    if not dtGossip then
        local loadedG = require "DTCommon/DTCommon_GossipDefinitions"
        if type(loadedG) == "table" then dtGossip = loadedG end
    end
    if not dtGossip or type(dtGossip.GetRecentMarketRumors) ~= "function" then return nil end
    local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or {}
    local settlementID = ca.currentSettlementID or ca.destinationSettlementID or nil
    local rumors = dtGossip.GetRecentMarketRumors(settlementID, 4)
    if #rumors == 0 then
        rumors = dtGossip.GetRecentMarketRumors(nil, 3)
    end
    if #rumors == 0 then return nil end
    local rows = {}
    for i = 1, #rumors do
        local r = rumors[i]
        if r and r.text and r.text ~= "" then
            local label = (r.event == "dt.market.item_crash" or r.event == "dt.market.category_crash")
                and "Crash" or "Spike"
            rows[#rows + 1] = { label = label, value = tostring(r.text) }
        end
    end
    if #rows == 0 then return nil end
    return { { title = "MARKET RUMORS", rows = rows } }
end

function Bridge.OpenCharacter(actorID, seedContext)
    local cw = PsychopatzCore and PsychopatzCore.CharacterWindow or nil
    if not cw then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/CharacterWindow/PC_CharacterWindow")
        if loaded then cw = loaded end
    end
    if cw and type(cw.Open) == "function" then
        return cw.Open(actorID, "Info", seedContext)
    end
    return nil, "character_window_unavailable"
end

function Bridge.OpenRelationships(actorID)
    local rui = PsychopatzCore and PsychopatzCore.RelationshipDebugUI or nil
    if not rui then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/Relationships/PC_RelationshipDebugWindow")
        if loaded then rui = loaded end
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
        local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/CharacterWindow/PC_CharacterWindow")
        if loaded then cw = loaded end
    end
    if cw and type(cw.RegisterDataProvider) == "function" then
        cw.RegisterDataProvider("DynamicTrading", function(actorID)
            local tid, rec = findTraderForActor(actorID)
            if not tid or not rec then return nil end
            local ca = type(rec.ca) == "table" and rec.ca or {}
            local portraitSpec = nil
            local coreClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            if not coreClient then
                local loaded = PC_Util.optionalRequire("PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient")
                if loaded then coreClient = loaded end
            end
            if coreClient and type(coreClient.GetActor) == "function" and type(coreClient.GetPortraitSpec) == "function" then
                local proj = coreClient.GetActor(actorID)
                if proj then portraitSpec = coreClient.GetPortraitSpec(proj) end
            end
            local roleRaw = rec.role or ca.worldRole or rec.archetype or "Trader"
            local statusRaw = ca.lifecycleState or "Idle"
            local factionName = rec.factionName or rec.faction or ca.factionName or nil
            local traits = normalizeTraits(rec.traits or ca.traits, actorID)
            local gossipSections = buildMarketGossipSections(rec)
            local socialClient = PsychopatzCore and PsychopatzCore.ActorSocialClient or nil
            local socialState = socialClient and type(socialClient.GetState) == "function"
                and socialClient.GetState(actorID) or nil
            if not socialState and socialClient and type(socialClient.RequestSnapshot) == "function" then
                pcall(socialClient.RequestSnapshot, actorID)
                socialState = type(socialClient.GetState) == "function" and socialClient.GetState(actorID) or nil
            end
            return {
                displayName = tostring(rec.n or rec.displayName or "Trader"),
                archetype = humanize(roleRaw, "Trader"),
                role = humanize(roleRaw, "Trader"),
                provider = tostring(ca.provider or "DTAbstract"),
                presenceState = tostring(ca.providerState or "abstract"),
                factionName = (factionName and tostring(factionName) ~= "") and tostring(factionName) or nil,
                traits = traits,
                dossierSections = gossipSections,
                statusLabel = humanize(statusRaw, "Idle"),
                portraitSpec = portraitSpec,
                socialState = socialState,
                extraInfoRows = traderPlayerInfoRows(rec),
            }
        end)
    end

    local rui = core.RelationshipDebugUI
    if not rui then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/Relationships/PC_RelationshipDebugWindow")
        if loaded then rui = loaded end
    end
    if rui and type(rui.RegisterSection) == "function" then
        rui.RegisterSection("dt.trader", "Dynamic Trading", 40, function(snapshot)
            local actorID = snapshot and snapshot.actorID or nil
            local tid, rec = findTraderForActor(actorID)
            if not tid then return nil end
            return traderDebugRows(tid, rec)
        end)
    end

    local debugClient = core.ActorDebugClient
    if not debugClient then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/Actors/PC_ActorDebugClient")
        if loaded then debugClient = loaded end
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
                        role = humanize(rec.role or ca.worldRole or "trader", "Trader"),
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
