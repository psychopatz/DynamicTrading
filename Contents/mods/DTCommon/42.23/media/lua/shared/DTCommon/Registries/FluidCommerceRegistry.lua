-- Canonical, build-agnostic B42 fluid commerce metadata registry (common/).
-- Backed by PsychopatzCore's PC_Registry: lazy-sorted, zero per-tick overhead,
-- supports Register, Define, and order-independent Extend for third-party mods.

DTCommon = DTCommon or {}
DTCommon.FluidCommerceRegistry = DTCommon.FluidCommerceRegistry or {}

local PC_Registry = require "PsychopatzCore/Collections/PC_Registry"
local Registry = DTCommon.FluidCommerceRegistry

Registry.VERSION = 1
Registry.DEFAULT_BASE_RATE_PER_LITER = 25

local function normalizeFluidType(fluidType)
    local text = tostring(fluidType or "")
    text = string.gsub(text, "^[^:]+:", "")
    return text
end

local REG = PC_Registry.GetOrCreate("DynamicTrading.Fluids", {
    onDuplicate = "replace",
    orderBy = "id_asc",
})
Registry.Registry = REG

function Registry.Register(fluidType, definition, opts)
    local key = normalizeFluidType(fluidType)
    if key == "" or type(definition) ~= "table" then
        return false, "fluid_definition_invalid"
    end
    local normalized = {
        id = key,
        baseRatePerLiter = math.max(1, tonumber(definition.baseRatePerLiter) or Registry.DEFAULT_BASE_RATE_PER_LITER),
        selector = tostring(definition.selector or "cat:Liquid"),
        referenceItem = definition.referenceItem and tostring(definition.referenceItem) or nil,
        fluidCapacity = tonumber(definition.fluidCapacity) or 1,
        category = tostring(definition.category or (string.find(tostring(definition.selector or ""), "Beverage", 1, true) and "Beverage" or "Liquid")),
    }
    local ok, err = REG:Register(key, normalized, opts)
    if not ok then return false, err end
    return true, key
end

function Registry.Extend(fluidType, patch, opts)
    local key = normalizeFluidType(fluidType)
    if key == "" then return false, "fluid_definition_invalid" end
    return REG:Extend(key, patch, opts)
end

function Registry.Get(fluidType)
    local key = normalizeFluidType(fluidType)
    return key ~= "" and REG:Get(key) or nil
end

function Registry.List()
    return REG:List()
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
