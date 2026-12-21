-- Parameterized modular market event archetype registry.
-- Preserves legacy FOOD_SHORTAGE / AGRICULTURAL_SURPLUS fixtures while enabling
-- item_glut, item_shortage, category_shortage, category_surplus, trade_windfall,
-- and mod-registered archetypes via DTCommon.RegisterMarketEventArchetype.

DTCommon = DTCommon or {}

local Definitions = DTCommon.MarketEventDefinitions or {}
DTCommon.MarketEventDefinitions = Definitions

Definitions.VERSION = 2

local ARCHETYPES = {}

function Definitions.RegisterArchetype(id, definition)
    local key = tostring(id or "")
    if key == "" or type(definition) ~= "table" then return false, "archetype_invalid" end
    ARCHETYPES[key] = definition
    return true, key
end

function Definitions.GetArchetype(id)
    local key = tostring(id or "")
    return key ~= "" and ARCHETYPES[key] or nil
end

function Definitions.ListArchetypes()
    local out = {}
    for k in pairs(ARCHETYPES) do out[#out + 1] = k end
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    local cmp = function(a, b) return tostring(a) < tostring(b) end
    if type(sorter) == "function" then sorter(out, cmp) else table.sort(out, cmp) end
    return out
end

-- Legacy fixed fixtures (backward-compatible)
Definitions.FOOD_SHORTAGE = {
    schemaVersion = 2,
    type = "food_shortage",
    presentation = {
        headlineKey = "DTCommon_MarketEvent_FoodShortage_Headline",
        descriptionKey = "DTCommon_MarketEvent_FoodShortage_Description",
        importance = 2,
    },
    modifiers = {
        {
            marketTag = "Food",
            supplyDelta = -0.25,
            demandDelta = 0.20,
            availabilityMultiplier = 0.65,
            priceMultiplier = 1.20,
        },
    },
}

Definitions.AGRICULTURAL_SURPLUS = {
    schemaVersion = 2,
    type = "agricultural_surplus",
    presentation = {
        headlineKey = "DTCommon_MarketEvent_AgriculturalSurplus_Headline",
        descriptionKey = "DTCommon_MarketEvent_AgriculturalSurplus_Description",
        importance = 1,
    },
    modifiers = {
        {
            marketTag = "Food",
            supplyDelta = 0.25,
            demandDelta = -0.20,
            availabilityMultiplier = 1.35,
            priceMultiplier = 0.85,
        },
    },
}

-- Core parameterized archetypes
Definitions.RegisterArchetype("item_glut", {
    type = "item_glut",
    importance = 2,
    headlineKey = "DTCommon_MarketEvent_ItemGlut_Headline",
    descriptionKey = "DTCommon_MarketEvent_ItemGlut_Description",
    defaultCause = "oversupply",
    buildModifiers = function(targetKey, extra)
        local mods = {
            {
                marketTag = "item:" .. tostring(targetKey),
                supplyDelta = 0.30,
                demandDelta = -0.20,
                availabilityMultiplier = 1.45,
                priceMultiplier = 0.55,
            },
        }
        if type(extra) == "table" and extra.subcategory and extra.subcategory ~= "" then
            mods[2] = {
                marketTag = "sub:" .. tostring(extra.subcategory),
                supplyDelta = 0.10,
                demandDelta = -0.05,
                availabilityMultiplier = 1.15,
                priceMultiplier = 0.90,
            }
        end
        return mods
    end,
})

Definitions.RegisterArchetype("item_shortage", {
    type = "item_shortage",
    importance = 3,
    headlineKey = "DTCommon_MarketEvent_ItemShortage_Headline",
    descriptionKey = "DTCommon_MarketEvent_ItemShortage_Description",
    defaultCause = "overbuy",
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "item:" .. tostring(targetKey),
                supplyDelta = -0.30,
                demandDelta = 0.25,
                availabilityMultiplier = 0.55,
                priceMultiplier = 1.55,
            },
        }
    end,
})

Definitions.RegisterArchetype("category_shortage", {
    type = "category_shortage",
    importance = 2,
    headlineKey = "DTCommon_MarketEvent_CategoryShortage_Headline",
    descriptionKey = "DTCommon_MarketEvent_CategoryShortage_Description",
    defaultCause = "shortage",
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "cat:" .. tostring(targetKey),
                supplyDelta = -0.25,
                demandDelta = 0.20,
                availabilityMultiplier = 0.65,
                priceMultiplier = 1.25,
            },
        }
    end,
})

Definitions.RegisterArchetype("category_surplus", {
    type = "category_surplus",
    importance = 1,
    headlineKey = "DTCommon_MarketEvent_CategorySurplus_Headline",
    descriptionKey = "DTCommon_MarketEvent_CategorySurplus_Description",
    defaultCause = "surplus",
    buildModifiers = function(targetKey)
        return {
            {
                marketTag = "cat:" .. tostring(targetKey),
                supplyDelta = 0.25,
                demandDelta = -0.20,
                availabilityMultiplier = 1.35,
                priceMultiplier = 0.80,
            },
        }
    end,
})

Definitions.RegisterArchetype("trade_windfall", {
    type = "trade_windfall",
    importance = 2,
    headlineKey = "DTCommon_MarketEvent_TradeWindfall_Headline",
    descriptionKey = "DTCommon_MarketEvent_TradeWindfall_Description",
    defaultCause = "convoy_arrival",
    buildModifiers = function()
        return {
            {
                marketTag = "tag:Rarity.Rare",
                supplyDelta = 0.25,
                demandDelta = -0.10,
                availabilityMultiplier = 1.60,
                priceMultiplier = 0.85,
            },
        }
    end,
})

function Definitions.BuildArchetypeEvent(archetypeID, targetKey, eventID, scope, startsAt, endsAt, extra)
    local arch = ARCHETYPES[tostring(archetypeID or "")]
    if not arch then return nil, "market_event_archetype_unknown" end
    extra = type(extra) == "table" and extra or {}
    local keyStr = tostring(targetKey or "")
    local label = tostring(extra.targetLabel or keyStr)
    if string.find(label, ".", 1, true) and not extra.targetLabel then
        label = string.gsub(label, "^[^%.]+%.", "")
        label = string.gsub(label, "_", " ")
    end
    local modifiers = type(arch.buildModifiers) == "function"
        and arch.buildModifiers(keyStr, extra)
        or {}
    return {
        schemaVersion = 2,
        eventID = eventID,
        type = arch.type or tostring(archetypeID),
        startsAt = startsAt,
        endsAt = endsAt,
        scope = scope,
        modifiers = modifiers,
        presentation = {
            headlineKey = arch.headlineKey,
            descriptionKey = arch.descriptionKey,
            importance = arch.importance or 1,
        },
        params = {
            targetKey = keyStr ~= "" and keyStr or nil,
            targetLabel = label ~= "" and label or nil,
            cause = tostring(extra.cause or arch.defaultCause or "market"),
            actorHint = extra.actorHint and tostring(extra.actorHint) or nil,
        },
    }
end

function Definitions.Instantiate(definition, eventID, scope, startsAt, endsAt, params)
    local output = {}
    for key, value in pairs(type(definition) == "table" and definition or {}) do
        output[key] = value
    end
    output.schemaVersion = output.schemaVersion or 2
    output.eventID = eventID
    output.scope = scope
    output.startsAt = startsAt
    output.endsAt = endsAt
    if type(params) == "table" then output.params = params end
    return output
end

DTCommon.RegisterMarketEventArchetype = Definitions.RegisterArchetype

return Definitions
