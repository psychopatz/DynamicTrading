-- Standalone/Abstract Dynamic Trading provider for PsychopatzCore.ConvoInspector.
-- Works in standalone DTAbstract mode (without ProjectHoomans) as well as expanded mode.
-- Kahlua2 / Lua 5.1 safe.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
require "PsychopatzCore/Conversation/PC_ConvoInspector"

DTCommon = DTCommon or {}
DTCommon.ConvoInspectorProvider = DTCommon.ConvoInspectorProvider or {}

local Inspector = PsychopatzCore and PsychopatzCore.ConvoInspector or nil
if not Inspector or type(Inspector.RegisterProvider) ~= "function" then return end

local function getCoreDialogue()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    if ce and type(ce.Dialogue) == "table" then
        return ce.Dialogue
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/Dialogue")
    return type(mod) == "table" and mod or nil
end

local function getCoreStories()
    local ce = PsychopatzCore and PsychopatzCore.ConvoEngine or nil
    if ce and type(ce.DialogueStories) == "table" then
        return ce.DialogueStories
    end
    local mod = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/DialogueStories")
    return type(mod) == "table" and mod or nil
end

local function collectTraders()
    local out = {}
    local mgr = DTCommon.TraderManager or (DynamicTrading and DynamicTrading.Manager) or nil
    if type(mgr) == "table" then
        local list = (type(mgr.ListTraders) == "function" and mgr.ListTraders())
            or (type(mgr.GetAllTraders) == "function" and mgr.GetAllTraders())
            or (type(mgr.Traders) == "table" and mgr.Traders)
            or nil
        if type(list) == "table" then
            for k, t in pairs(list) do
                if type(t) == "table" then
                    local id = tostring(t.id or t.actorID or k)
                    out[#out + 1] = {
                        id = id,
                        name = tostring(t.name or t.displayName or id),
                        archetype = tostring(t.archetype or "Trader"),
                        factionName = tostring(t.factionName or t.faction or (t.isCaravan and "Caravan" or "Independent Trader")),
                        status = t.isActive == false and "Inactive" or "Ready",
                        raw = t,
                    }
                    if #out >= 32 then break end
                end
            end
        end
    end
    return out
end

local function listDialogues(needle)
    local dlg = getCoreDialogue()
    local storiesMod = getCoreStories()
    if not dlg and not storiesMod then return {} end
    local out = {}
    local seen = {}

    -- Stories registered in DialogueStories
    local stories = (storiesMod and type(storiesMod._stories) == "table" and storiesMod._stories) or {}
    for storyID, story in pairs(stories) do
        local idStr = tostring(storyID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local preview = {}
            local opening = type(story) == "table" and story.opening or nil
            if type(opening) == "string" and opening ~= "" then
                preview[#preview + 1] = { id = "opening", text = opening }
            elseif type(opening) == "table" then
                for i = 1, math.min(#opening, 5) do
                    preview[#preview + 1] = { id = "opening#" .. tostring(i), text = tostring(opening[i]) }
                end
            end
            out[#out + 1] = {
                id = idStr,
                provider = "DynamicTrading",
                providerLabel = "Dynamic Trading",
                variantCount = #preview,
                hits = 0,
                variants = preview,
            }
        end
    end

    -- Dialogue pools registered in Dialogue
    local pools = (dlg and type(dlg._pools) == "table" and dlg._pools) or {}
    for poolID, pool in pairs(pools) do
        local idStr = tostring(poolID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local rawVariants = type(pool) == "table" and (pool.sortedAll or pool.variants) or {}
            local preview = {}
            if type(rawVariants) == "table" then
                for i = 1, math.min(#rawVariants, 24) do
                    local v = rawVariants[i]
                    local line = type(v) == "table" and type(v.lines) == "table" and v.lines[1]
                        or (type(v) == "table" and (v.fallback or v.text))
                        or v
                    preview[#preview + 1] = {
                        id = type(v) == "table" and tostring(v.id or ("line_" .. tostring(i))) or ("line_" .. tostring(i)),
                        text = tostring(line or ""),
                    }
                end
            end
            out[#out + 1] = {
                id = idStr,
                provider = "DynamicTrading",
                providerLabel = "Dynamic Trading",
                variantCount = #preview,
                hits = 0,
                variants = preview,
            }
        end
    end
    return out
end

local function listTestActors()
    local traders = collectTraders()
    local out = {}
    for i = 1, #traders do
        local t = traders[i]
        out[#out + 1] = {
            id = "dt:" .. t.id,
            name = t.name,
            role = t.archetype,
            isPlayer = false,
            raw = t.raw,
        }
    end
    return out
end

local function testDialogue(poolID, speakerActor, listenerActor, overrides)
    local dlg = getCoreDialogue()
    if not dlg then return { ok = false, reason = "Core Dialogue unavailable" } end
    local trader = type(speakerActor) == "table" and speakerActor.raw or nil
    local ctx = type(overrides) == "table" and overrides or { roleID = "trader" }
    if trader and not ctx.roleID then ctx.roleID = trader.archetype or "trader" end
    if type(dlg.HasPool) == "function" and dlg.HasPool(poolID) then
        local text = dlg.Select(poolID, ctx, ctx.tokens)
        if type(text) == "string" and text ~= "" then
            return { ok = true, text = text }
        end
    end
    local items = listDialogues(string.lower(tostring(poolID or "")))
    for i = 1, #items do
        if items[i].id == poolID and type(items[i].variants) == "table" and items[i].variants[1] then
            return { ok = true, text = tostring(items[i].variants[1].text or "") }
        end
    end
    return { ok = false, reason = "No matching trader line for current context." }
end

local function getBrainSnapshot()
    local traders = collectTraders()
    local dialogues = listDialogues("")
    local nearby = {}
    for i = 1, #traders do
        local t = traders[i]
        nearby[#nearby + 1] = {
            id = t.id,
            name = t.name,
            factionName = t.factionName,
            job = t.archetype,
            lastSpokeAgoMs = -1,
            blocker = t.status,
        }
    end
    return {
        settingsRows = {
            { label = "Dynamic Trading Mode", value = DTAbstract and "Standalone / Abstract" or "Active" },
            { label = "DT Loaded Dialogues", value = tostring(#dialogues) },
            { label = "DT Managed Traders", value = tostring(#traders) },
        },
        nearbyActors = nearby,
        topDrops = {},
    }
end

Inspector.RegisterProvider("DynamicTrading", {
    label = "Dynamic Trading",
    order = 20,
    listDialogues = listDialogues,
    listTestActors = listTestActors,
    testDialogue = testDialogue,
    getBrainSnapshot = getBrainSnapshot,
})

return DTCommon.ConvoInspectorProvider
