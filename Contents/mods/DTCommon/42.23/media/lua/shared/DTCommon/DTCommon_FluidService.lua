-- Server-authoritative primitive fluid commerce layer.
-- Metadata is driven by canonical common/ FluidCommerceRegistry (modder-extensible).
-- Reusable by traders now and settlement depots / generator refueling later.

DTCommon = DTCommon or {}
DTCommon.FluidService = DTCommon.FluidService or {}

local FluidService = DTCommon.FluidService

FluidService.VERSION = 2
FluidService.DEFAULT_BASE_RATE_PER_LITER = 25
FluidService.NO_ARBITRAGE_RATIO = 0.92

local function fluidRegistry()
    local reg = rawget(DTCommon, "FluidCommerceRegistry")
    if reg then return reg end
    local ok, loaded = pcall(require, "DTCommon/Registries/FluidCommerceRegistry")
    if ok and type(loaded) == "table" then return loaded end
    return nil
end

local function safeCall(obj, method, ...)
    if obj == nil then return nil end
    local fn = obj[method]
    if type(fn) ~= "function" then return nil end
    local ok, value = pcall(fn, obj, ...)
    if not ok then return nil end
    return value
end

local function normalizeFluidType(fluidType)
    local text = tostring(fluidType or "")
    text = string.gsub(text, "^[^:]+:", "")
    return text
end

local function finitePositive(value)
    local num = tonumber(value)
    if not num or num ~= num or num == math.huge or num == -math.huge or num <= 0 then
        return nil
    end
    return num
end

local function resolveBaseRatePerLiter(fluidType)
    local key = normalizeFluidType(fluidType)
    local reg = fluidRegistry()
    local refItem = reg and reg.GetReferenceItem and reg.GetReferenceItem(key) or nil
    local defCap = reg and reg.GetCapacity and reg.GetCapacity(key) or 1
    local ms = rawget(_G, "MarketSense")
    if ms and refItem and type(ms.GetPriceDetails) == "function" then
        local ok, details = pcall(ms.GetPriceDetails, refItem, false)
        if ok and type(details) == "table" and tonumber(details.price) then
            local fullPrice = tonumber(details.price)
            local vesselFloor = tonumber(details.vesselFloor)
                or (type(details.vesselPricing) == "table" and tonumber(details.vesselPricing.value))
                or 0
            local cap = tonumber(details.fluidCapacity) or defCap
            local contentValue = math.max(1, fullPrice - vesselFloor)
            if cap > 0 then
                return math.max(1, contentValue / cap)
            end
        end
    end
    if reg and type(reg.GetBaseRate) == "function" then
        return reg.GetBaseRate(key)
    end
    return FluidService.DEFAULT_BASE_RATE_PER_LITER
end

local function resolveSelectorMultiplier(fluidType, pricingContext)
    local key = normalizeFluidType(fluidType)
    local reg = fluidRegistry()
    local selector = reg and reg.GetSelector and reg.GetSelector(key) or "cat:Liquid"
    local catName = reg and reg.GetCategory and reg.GetCategory(key) or "Liquid"
    if type(pricingContext) ~= "table" then return 1.0, 0, 1.0, selector end
    local marketMod = 0
    local eventMult = 1.0

    local mods = pricingContext.eventModifiers or {}
    for i = 1, #mods do
        local m = mods[i]
        if type(m) == "table" then
            local tag = tostring(m.marketTag or "")
            if tag == selector
                or (selector == "sub:Liquid.Fuel" and (tag == "cat:Liquid" or tag == "Liquid"))
                or (selector == "sub:Beverage.Water" and (tag == "cat:Beverage" or tag == "Beverage"))
                or tag == ("cat:" .. catName)
                or tag == catName
            then
                eventMult = eventMult * (tonumber(m.priceMultiplier) or 1.0)
            end
        end
    end
    eventMult = math.max(0.25, math.min(4.0, eventMult))

    local catState = pricingContext.categories and pricingContext.categories[catName] or nil
    if type(catState) == "table" then
        local supply = tonumber(catState.supply) or 0.5
        local demand = tonumber(catState.demand) or 0.5
        local pressure = demand - supply
        marketMod = math.max(-0.35, math.min(0.55, pressure * 0.55))
    end
    return 1.0 + marketMod, marketMod, eventMult, selector
end

function FluidService.ValidateContainer(fluidContainer, expectedFluidType, options)
    options = type(options) == "table" and options or {}
    if fluidContainer == nil then
        return false, "fluid_container_unavailable"
    end
    local allowTainted = options.allowTainted == true
    local allowMixture = options.allowMixture == true
    local requireNonEmpty = options.requireNonEmpty == true

    if not allowMixture and safeCall(fluidContainer, "isMixture") == true then
        return false, "fluid_mixture_rejected"
    end
    if not allowTainted then
        if safeCall(fluidContainer, "isTainted") == true then
            return false, "fluid_tainted"
        end
        if safeCall(fluidContainer, "isPoison") == true then
            return false, "fluid_poisoned"
        end
    end

    local isEmpty = safeCall(fluidContainer, "isEmpty") == true
    local amount = tonumber(safeCall(fluidContainer, "getAmount")) or 0
    if amount <= 0.0001 then isEmpty = true end
    if requireNonEmpty and isEmpty then
        return false, "fluid_container_empty"
    end

    local expected = normalizeFluidType(expectedFluidType)
    if expected ~= "" and not isEmpty then
        local primary = safeCall(fluidContainer, "getPrimaryFluid")
        local actualRaw = primary and safeCall(primary, "getFluidTypeString") or nil
        if not actualRaw then
            actualRaw = safeCall(fluidContainer, "getFluidTypeString")
        end
        local actual = normalizeFluidType(actualRaw)
        if actual ~= "" and actual ~= expected then
            return false, "fluid_type_mismatch"
        end
    end

    local capacity = tonumber(safeCall(fluidContainer, "getCapacity")) or 0
    return true, nil, {
        amount = amount,
        capacity = capacity,
        freeCapacity = math.max(0, capacity - amount),
        isEmpty = isEmpty,
    }
end

function FluidService.QuoteTransfer(fluidType, liters, operation, pricingContext)
    local qty = finitePositive(liters)
    local key = normalizeFluidType(fluidType)
    if key == "" then return { ok = false, reason = "fluid_type_required" } end
    if not qty then return { ok = false, reason = "fluid_liters_invalid" } end
    local op = string.upper(tostring(operation or "BUY"))
    if op ~= "BUY" and op ~= "SELL" then
        return { ok = false, reason = "operation_not_supported" }
    end

    local baseRate = resolveBaseRatePerLiter(key)
    local marketFactor, marketMod, eventMult, selector = resolveSelectorMultiplier(key, pricingContext)
    local relMod = type(pricingContext) == "table" and tonumber(pricingContext.relationshipModifier) or 0
    relMod = math.max(-0.25, math.min(0.25, relMod or 0))

    local buyUnit = math.max(0.1, baseRate * marketFactor * eventMult * (1.0 - relMod))
    local sellUnit = math.max(0.05, (baseRate * 0.58) * marketFactor * eventMult * (1.0 + relMod))
    local maxSell = buyUnit * FluidService.NO_ARBITRAGE_RATIO
    if sellUnit > maxSell then sellUnit = maxSell end

    local activeUnit = (op == "BUY") and buyUnit or sellUnit
    local total = math.max(1, math.floor((activeUnit * qty) + 0.5))

    return {
        ok = true,
        fluidType = key,
        liters = qty,
        operation = op,
        baseRatePerLiter = baseRate,
        unitPricePerLiter = activeUnit,
        marketModifier = marketMod,
        eventPriceMultiplier = eventMult,
        totalPrice = total,
        selector = selector,
    }
end

local function ensureReserveMap(traderRecord)
    if type(traderRecord) ~= "table" then return nil end
    if type(traderRecord.fluidReserves) ~= "table" then
        traderRecord.fluidReserves = {}
    end
    return traderRecord.fluidReserves
end

function FluidService.TransferFromReserve(traderRecord, targetFluidContainer, fluidType, liters, options)
    local key = normalizeFluidType(fluidType)
    local qty = finitePositive(liters)
    if key == "" or not qty then return false, "fluid_invalid_request" end
    local reserves = ensureReserveMap(traderRecord)
    if not reserves then return false, "trader_record_required" end
    local available = tonumber(reserves[key]) or 0
    if available + 0.0001 < qty then
        return false, "fluid_reserve_insufficient"
    end

    local valid, reason, info = FluidService.ValidateContainer(targetFluidContainer, key, options)
    if not valid then return false, reason end
    if info.capacity > 0 and info.freeCapacity + 0.0001 < qty then
        return false, "fluid_container_full"
    end

    local addFn = targetFluidContainer.addFluid
    if type(addFn) ~= "function" then
        return false, "fluid_container_readonly"
    end
    local prevReserve = available
    reserves[key] = math.max(0, available - qty)
    local ok, err = pcall(addFn, targetFluidContainer, key, qty)
    if not ok then
        reserves[key] = prevReserve
        return false, err or "fluid_transfer_failed"
    end
    return true, nil, {
        fluidType = key,
        liters = qty,
        remainingReserve = reserves[key],
    }
end

function FluidService.TransferToReserve(traderRecord, sourceFluidContainer, fluidType, liters, options)
    local key = normalizeFluidType(fluidType)
    local qty = finitePositive(liters)
    if key == "" or not qty then return false, "fluid_invalid_request" end
    local reserves = ensureReserveMap(traderRecord)
    if not reserves then return false, "trader_record_required" end

    local checkOpts = {}
    if type(options) == "table" then
        for k, v in pairs(options) do checkOpts[k] = v end
    end
    checkOpts.requireNonEmpty = true
    local valid, reason, info = FluidService.ValidateContainer(sourceFluidContainer, key, checkOpts)
    if not valid then return false, reason end
    if info.amount + 0.0001 < qty then
        return false, "fluid_container_insufficient"
    end

    local removeFn = sourceFluidContainer.removeFluid
    if type(removeFn) ~= "function" then
        return false, "fluid_container_readonly"
    end
    local prevReserve = tonumber(reserves[key]) or 0
    local ok, err = pcall(removeFn, sourceFluidContainer, qty)
    if not ok then
        return false, err or "fluid_transfer_failed"
    end
    reserves[key] = prevReserve + qty
    return true, nil, {
        fluidType = key,
        liters = qty,
        newReserve = reserves[key],
    }
end

return FluidService
