-- DynamicTrading Conversation Pack manifest.
-- Single entry point loading all vertical-slice topic modules into
-- PsychopatzCore.ConvoEngine.TopicRegistry (zero monolithic alias lists).
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}
DTCommon.ConversationPack = DTCommon.ConversationPack or {}

local Pack = DTCommon.ConversationPack
Pack.OWNER = "DynamicTrading"
Pack.MODULES = {
    "DTCommon/Conversation/Topics/Trade",
    "DTCommon/Conversation/Topics/CommerceIntel",
    "DTCommon/Conversation/Topics/Travel",
    "DTCommon/Conversation/Topics/Market",
    "DTCommon/Conversation/Topics/Social",
}

local function topicRegistry()
    local eng = PsychopatzCore and PsychopatzCore.ConvoEngine
    if eng and type(eng.TopicRegistry) == "table" then return eng.TopicRegistry end
    local mod = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/TopicRegistry")
    return (type(mod) == "table") and mod or nil
end

function Pack.Register(options)
    options = type(options) == "table" and options or {}
    local registry = topicRegistry()
    if not registry then
        if print then
            PC_Log.Raw("[DT][ERROR] convo_pack_register_failed owner=" .. Pack.OWNER .. " reason=topic_registry_unavailable")
        end
        return false, "topic_registry_unavailable"
    end
    if Pack._registered == true and options.force ~= true then
        return true, Pack.OWNER
    end
    if options.force == true and type(registry.UnregisterByOwner) == "function" then
        registry.UnregisterByOwner(Pack.OWNER)
    end
    local loaded, failed = {}, {}
    for i = 1, #Pack.MODULES do
        local modPath = Pack.MODULES[i]
        local loader = PC_Util.optionalRequire(modPath)
        if not loader then
            failed[#failed + 1] = { module = modPath, reason = tostring(loader) }
            if print then
                PC_Log.Raw("[DT][ERROR] convo_topic_module_require_failed owner=" .. Pack.OWNER
                    .. " module=" .. tostring(modPath) .. " err=" .. tostring(loader))
            end
        elseif type(loader) ~= "function" then
            failed[#failed + 1] = { module = modPath, reason = "expected_function_got_" .. type(loader) }
            if print then
                PC_Log.Raw("[DT][ERROR] convo_topic_module_invalid owner=" .. Pack.OWNER
                    .. " module=" .. tostring(modPath) .. " type=" .. type(loader))
            end
        else
            local okRun, runErr = pcall(loader, registry)
            if not okRun then
                failed[#failed + 1] = { module = modPath, reason = tostring(runErr) }
                if print then
                    PC_Log.Raw("[DT][ERROR] convo_topic_module_exec_failed owner=" .. Pack.OWNER
                        .. " module=" .. tostring(modPath) .. " err=" .. tostring(runErr))
                end
            else
                loaded[#loaded + 1] = modPath
            end
        end
    end
    Pack.LoadReport = { loaded = loaded, failed = failed }
    if #failed > 0 then
        if print then
            PC_Log.Raw("[DT][WARN] convo_pack_degraded owner=" .. Pack.OWNER
                .. " loaded=" .. tostring(#loaded) .. "/" .. tostring(#Pack.MODULES)
                .. " failed=" .. tostring(#failed))
        end
    elseif options.quiet ~= true and print and type(registry.LogReport) == "function" then
        registry.LogReport(Pack.OWNER)
    end
    Pack._registered = (#loaded > 0)
    return #failed == 0, #failed == 0 and Pack.OWNER or "convo_pack_partial_failure"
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
