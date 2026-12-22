-- Canonical, build-agnostic B42 fluid commerce metadata registry (common/).
-- Allows third-party mods to register custom fluids (base rate, selector,
-- reference MarketSense item, and capacity) for DTCommon.FluidService.
-- Kahlua2-safe: zero inline sort closures, zero bare table.sort.

DTCommon = DTCommon or {}
DTCommon.FluidCommerceRegistry = DTCommon.FluidCommerceRegistry or {}

local Registry = DTCommon.FluidCommerceRegistry

Registry.VERSION = 1
Registry.DEFAULT_BASE_RATE_PER_LITER = 25

local FLUIDS = {}
local ORDERED_IDS = {}

local function _sortAsc(a, b)
    return tostring(a) < tostring(b)
end

local function normalizeFluidType(fluidType)
    local text = tostring(fluidType or "")
    text = string.gsub(text, "^[^:]+:", "")
    return text
end

function Registry.Register(fluidType, definition)
    local key = normalizeFluidType(fluidType)
    if key == "" or type(definition) ~= "table" then
        return false, "fluid_definition_invalid"
    end
    local isNew = FLUIDS[key] == nil
    FLUIDS[key] = {
        id = key,
        baseRatePerLiter = math.max(1, tonumber(definition.baseRatePerLiter) or Registry.DEFAULT_BASE_RATE_PER_LITER),
        selector = tostring(definition.selector or "cat:Liquid"),
        referenceItem = definition.referenceItem and tostring(definition.referenceItem) or nil,
        fluidCapacity = tonumber(definition.fluidCapacity) or 1,
        category = tostring(definition.category or (string.find(tostring(definition.selector or ""), "Beverage", 1, true) and "Beverage" or "Liquid")),
    }
    if isNew then
        ORDERED_IDS[#ORDERED_IDS + 1] = key
        local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
        if type(sorter) == "function" then
            sorter(ORDERED_IDS, _sortAsc)
        else
            table.sort(ORDERED_IDS, _sortAsc)
        end
    end
    return true, key
end

function Registry.Get(fluidType)
    local key = normalizeFluidType(fluidType)
    return key ~= "" and FLUIDS[key] or nil
end

function Registry.List()
    local out = {}
    for i = 1, #ORDERED_IDS do
        out[#out + 1] = FLUIDS[ORDERED_IDS[i]]
    end
    return out
end

function Registry.GetBaseRate(fluidType)
    local def = Registry.Get(fluidType)
    return def and def.baseRatePerLiter or Registry.DEFAULT_BASE_RATE_PER_LITER
end

function Registry.GetSelector(fluidType)
    local def = Registry.Get(fluidType)
    return def and def.selector or "cat:Liquid"
end

function Registry.GetReferenceItem(fluidType)
    local def = Registry.Get(fluidType)
    return def and def.referenceItem or nil
end

function Registry.GetCapacity(fluidType)
    local def = Registry.Get(fluidType)
    return def and def.fluidCapacity or 1
end

function Registry.GetCategory(fluidType)
    local def = Registry.Get(fluidType)
    return def and def.category or "Liquid"
end

DTCommon.RegisterFluidCommerce = Registry.Register

return Registry
