-- DynamicTrading Conversation Pack manifest.
-- Single entry point loading all vertical-slice topic modules into
-- PsychopatzCore.ConvoEngine.TopicRegistry (zero monolithic alias lists).
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.ConversationPack = DTCommon.ConversationPack or {}

local Pack = DTCommon.ConversationPack
Pack.OWNER = "DynamicTrading"
Pack.MODULES = {
    "DTCommon/Conversation/Topics/Trade",
    "DTCommon/Conversation/Topics/Travel",
    "DTCommon/Conversation/Topics/Market",
    "DTCommon/Conversation/Topics/Social",
}

local function topicRegistry()
    local eng = PsychopatzCore and PsychopatzCore.ConvoEngine
    if eng and type(eng.TopicRegistry) == "table" then return eng.TopicRegistry end
    local ok, mod = pcall(require, "PsychopatzCore/ConvoEngine/TopicRegistry")
    return (ok and type(mod) == "table") and mod or nil
end

function Pack.Register(options)
    options = type(options) == "table" and options or {}
    local registry = topicRegistry()
    if not registry then return false, "topic_registry_unavailable" end
    if Pack._registered == true and options.force ~= true then
        return true, Pack.OWNER
    end
    if options.force == true and type(registry.UnregisterByOwner) == "function" then
        registry.UnregisterByOwner(Pack.OWNER)
    end
    for i = 1, #Pack.MODULES do
        local ok, loader = pcall(require, Pack.MODULES[i])
        if ok and type(loader) == "function" then
            loader(registry)
        elseif print then
            print("[DT][WARN] convo_topic_module_load_failed module=" .. tostring(Pack.MODULES[i]))
        end
    end
    Pack._registered = true
    return true, Pack.OWNER
end

function Pack.Unregister()
    local registry = topicRegistry()
    if not registry or type(registry.UnregisterByOwner) ~= "function" then
        return false, "topic_registry_unavailable"
    end
    local ok, removed = registry.UnregisterByOwner(Pack.OWNER)
    if ok then Pack._registered = false end
    return ok, removed
end

Pack.Register()

return Pack
