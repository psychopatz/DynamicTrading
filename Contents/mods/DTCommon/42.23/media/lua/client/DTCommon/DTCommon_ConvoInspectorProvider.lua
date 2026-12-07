-- Standalone/Abstract Dynamic Trading provider for PsychopatzCore.ConvoInspector.
-- Works in standalone DTAbstract mode (without ProjectHoomans) as well as expanded mode.
-- Kahlua2 / Lua 5.1 safe.

require "PsychopatzCore/Conversation/PsychopatzConvoInspector"

DTCommon = DTCommon or {}
DTCommon.ConvoInspectorProvider = DTCommon.ConvoInspectorProvider or {}

local Inspector = PsychopatzCore and PsychopatzCore.ConvoInspector or nil
if not Inspector or type(Inspector.RegisterProvider) ~= "function" then return end

local function getCoreDSL()
    if DTCommon.ConvoDSL and type(DTCommon.ConvoDSL.CoreDSL) == "table" then
        return DTCommon.ConvoDSL.CoreDSL
    end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/ConvoDSL/ConvoDSL")
    return ok and type(mod) == "table" and mod or nil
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
    local dsl = getCoreDSL()
    if not dsl then return {} end
    local out = {}
    local seen = {}

    -- Stories registered in CoreDSL (e.g. story_trader_social.convo)
    local stories = (type(dsl.GetStories) == "function" and dsl.GetStories())
        or (type(dsl.Stories) == "table" and dsl.Stories)
        or {}
    for storyID, story in pairs(stories) do
        local idStr = tostring(storyID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local preview = {}
            local nodes = type(story) == "table" and type(story.nodes) == "table" and story.nodes or {}
            for nodeID, node in pairs(nodes) do
                if type(node) == "table" then
                    local lines = node.lines or node.say or {}
                    if type(lines) == "table" then
                        for i = 1, math.min(#lines, 5) do
                            local l = lines[i]
                            preview[#preview + 1] = {
                                id = tostring(nodeID) .. "#" .. tostring(i),
                                text = type(l) == "table" and tostring(l.text or l.fallback or "") or tostring(l),
                            }
                        end
                    end
                end
                if #preview >= 24 then break end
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

    -- Dialogue pools registered in CoreDSL (e.g. trader_trading.convo, trader_small_talk.convo)
    local pools = (type(dsl.GetPools) == "function" and dsl.GetPools())
        or (type(dsl.Pools) == "table" and dsl.Pools)
        or {}
    for poolID, pool in pairs(pools) do
        local idStr = tostring(poolID)
        if not seen[idStr] and (needle == "" or string.find(string.lower(idStr), needle, 1, true)) then
            seen[idStr] = true
            local rawVariants = type(pool) == "table" and (pool.variants or pool) or {}
            local preview = {}
            if type(rawVariants) == "table" then
                for i = 1, math.min(#rawVariants, 24) do
                    local v = rawVariants[i]
                    preview[#preview + 1] = {
                        id = type(v) == "table" and tostring(v.id or ("line_" .. tostring(i))) or ("line_" .. tostring(i)),
                        text = type(v) == "table" and tostring(v.fallback or v.text or "") or tostring(v),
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
    local dsl = getCoreDSL()
    if not dsl then return { ok = false, reason = "Core ConvoDSL unavailable" } end
    local trader = type(speakerActor) == "table" and speakerActor.raw or nil
    local ctx = (DTCommon.ConvoDSL and type(DTCommon.ConvoDSL.ProjectTraderContext) == "function")
        and DTCommon.ConvoDSL.ProjectTraderContext(trader, overrides)
        or (type(overrides) == "table" and overrides or { actorRole = "trader" })
    if type(dsl.ResolveReaction) == "function" then
        local reaction = dsl.ResolveReaction(poolID, nil, ctx, {})
        if type(reaction) == "table" and (reaction.text or reaction.fallback) then
            return { ok = true, text = tostring(reaction.text or reaction.fallback) }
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
