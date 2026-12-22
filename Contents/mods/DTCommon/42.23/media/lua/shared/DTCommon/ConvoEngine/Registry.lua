-- Dynamic Trading ConvoEngine runtime registry.
-- Spoken topics live in DTCommon/Conversation/Pack.lua (TopicRegistry slices)
-- and dialogue pools live in DTCommon/Dialogue/**/*.lua (self-registering).
DTCommon = DTCommon or {}
DTCommon.ConvoEngine = DTCommon.ConvoEngine or {}
local Registry = DTCommon.ConvoEngine.Registry or {}
DTCommon.ConvoEngine.Registry = Registry
Registry.OWNER = "DTCommon"
Registry.REGISTRY_NAMESPACE = "DTCommon.ConvoEngine.Registry"
Registry.REGISTRY_MODULE = "DTCommon/ConvoEngine/Registry"
Registry.VERSION = 1
Registry.PHRASE_FAMILIES = {}
Registry.PLAYER_CHOICES = {}
Registry.PATTERNS = {}
Registry.RESPONSE_POOLS = {}
Registry.FLOWS = {}
Registry.BEHAVIORS = {}
Registry.BEATS = {}
Registry.DIRECTOR_INDEX = {}
Registry.PACKS = {}
Registry.CONVO_PLANS = {}
Registry.CONVO_RESPONSE_TEMPLATES = {}
Registry.CONVO_REPLY_INDEX = {}
Registry.UI = {}
function Registry.FamilyFor(templateID, style)
    local family = Registry.PHRASE_FAMILIES[tostring(templateID or "")]
    if type(family) ~= "table" then return nil end
    local selectedStyle = tostring(style or "neutral")
    local phrases = family.styles and family.styles[selectedStyle]
    if type(phrases) ~= "table" then
        selectedStyle = "neutral"
        phrases = family.styles and family.styles[selectedStyle]
    end
    return family, type(phrases) == "table" and phrases or nil, selectedStyle
end
function Registry.PlayerChoice(contentID)
    return Registry.PLAYER_CHOICES[tostring(contentID or "")]
end
function Registry.ConvoPlan(planID)
    return Registry.CONVO_PLANS[tostring(planID or "")]
end
function Registry.ConvoOutcome(templateID)
    return Registry.CONVO_REPLY_INDEX[tostring(templateID or "")]
end
return Registry
