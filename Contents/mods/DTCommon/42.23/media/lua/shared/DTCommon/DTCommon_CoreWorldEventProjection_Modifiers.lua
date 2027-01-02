-- Modifier, target-resolution, and validation helpers for CoreWorldEventProjection.
-- Kahlua2-safe Lua 5.1: zero next(), zero SettlementDirectory scans.
DTCommon = DTCommon or {}
DTCommon.CoreWorldEventProjection = DTCommon.CoreWorldEventProjection or {}
local Projection = DTCommon.CoreWorldEventProjection
Projection.VERSION = Projection.VERSION or 1
Projection.EVENT_PREFIX = Projection.EVENT_PREFIX or "core-world-event:"
Projection.DT_NATIVE_PREFIX = Projection.DT_NATIVE_PREFIX or "dt-market:"
Projection.HOOMANS_PREFIX = Projection.HOOMANS_PREFIX or "hoomans-world-event:"
Projection.EXCLUDE_SOURCE = Projection.EXCLUDE_SOURCE or "dt-market"
Projection.MAX_AFFECTED_SETTLEMENTS = Projection.MAX_AFFECTED_SETTLEMENTS or 32
Projection.MAX_ACTIVE_SYNC = Projection.MAX_ACTIVE_SYNC or 32
Projection.MAX_ID_LENGTH = Projection.MAX_ID_LENGTH or 192
Projection.MAX_MODIFIERS = Projection.MAX_MODIFIERS or 16
Projection.MAX_KEY_LENGTH = Projection.MAX_KEY_LENGTH or 128
local M = {}

local NON_ECONOMIC_TYPES = {
    ambient_dog_bark = true,
    ["ambient.dog_bark"] = true,
    ambient_wildlife_owl = true,
    ["ambient.wildlife_owl"] = true,
    ambient_wildlife_wolf = true,
    ["ambient.wildlife_wolf"] = true,
    weather_thunder_clap = true,
    ["weather.thunder_clap"] = true,
    discovery_zone_story_campsite = true,
    ["discovery.zone_story.campsite"] = true,
    discovery_zone_story_recreation_scene = true,
    ["discovery.zone_story.recreation_scene"] = true,
    discovery_zone_story_grave_site = true,
    ["discovery.zone_story.grave_site"] = true,
    discovery_zone_story_hermit_camp = true,
    ["discovery.zone_story.hermit_camp"] = true,
    discovery_zone_story_gathering_site = true,
    ["discovery.zone_story.gathering_site"] = true,
    discovery_vehicle_story_roadkill = true,
    ["discovery.vehicle_story.roadkill"] = true,
}

local PC_Util = require "PsychopatzCore/Collections/PC_Util"

M.finite = PC_Util.finite

function M.clamp(value, low, high, fallback)
    local num = M.finite(value, fallback)
    if num == nil then return nil end
    return math.max(low, math.min(high, num))
end

function M.boundedText(value, maximum)
    if value == nil then return nil end
    local text = tostring(value)
    if text == "" then return nil end
    local limit = maximum or Projection.MAX_ID_LENGTH
    if #text > limit then
        return string.sub(text, 1, limit)
    end
    return text
end

local function hashText(value)
    local result = 17
    local text = tostring(value or "")
    for index = 1, #text do
        result = (result * 31 + string.byte(text, index)) % 2147483647
    end
    return tostring(result)
end

function M.allowsServerCode()
    local runtime = PsychopatzCore and PsychopatzCore.RuntimeRole or nil
    if runtime and type(runtime.HasServerAuthority) == "function" then
        return runtime.HasServerAuthority() == true
    end
    if runtime and type(runtime.AllowsServerCode) == "function" then
        return runtime.AllowsServerCode() == true
    end
    local storage = DTCommon and DTCommon.Storage or nil
    if storage and type(storage.IsAuthority) == "function" then
        return storage.IsAuthority() == true
    end
    local ok, coreRole = pcall(require, "PsychopatzCore/Runtime/PC_RuntimeRole")
    if ok and type(coreRole) == "table" and type(coreRole.HasServerAuthority) == "function" then
        return coreRole.HasServerAuthority() == true
    end
    return true
end

local function canonicalType(event)
    local raw = tostring(event and (event.eventType or event.type) or "")
    local meta = type(event and event.metadata) == "table" and event.metadata or {}
    local payload = type(event and event.payload) == "table" and event.payload or {}
    local sem = tostring(meta.semanticType or payload.semanticType or "")
    if sem ~= "" then return string.lower(sem), string.lower(raw) end
    return string.lower(raw), string.lower(raw)
end

function M.hoomansProjectionOwns(event)
    if type(event) ~= "table" then return false end
    if tostring(event.source or "") ~= "hoomans-world-event" then
        return false
    end
    local ho = DTLive and DTLive.WorldEventProjection or nil
    return type(ho) == "table" and type(ho.IsSubscribed) == "function" and ho.IsSubscribed() == true
end

function M.isIgnoredEvent(event)
    if type(event) ~= "table" then return true end
    local eventID = tostring(event.eventID or event.id or "")
    if eventID == "" then return true end
    if string.sub(eventID, 1, #Projection.DT_NATIVE_PREFIX) == Projection.DT_NATIVE_PREFIX then
        return true
    end
    if string.sub(eventID, 1, #Projection.HOOMANS_PREFIX) == Projection.HOOMANS_PREFIX then
        return true
    end
    if string.sub(eventID, 1, #Projection.EVENT_PREFIX) == Projection.EVENT_PREFIX then
        return true
    end
    local source = tostring(event.source or "")
    if source == Projection.EXCLUDE_SOURCE
        or source == "dynamictrading:market-events"
        or string.sub(source, 1, 3) == "dt-"
    then
        return true
    end
    return false
end

local function makeLocalProjectedID(prefix, coreID, settlementID)
    local candidate = prefix .. coreID .. ":" .. settlementID
    if #candidate <= Projection.MAX_ID_LENGTH then
        return candidate
    end
    local digest = hashText(coreID .. "|" .. settlementID)
    local head = string.sub(prefix .. coreID, 1, 130)
    local tail = string.sub(settlementID, 1, 32)
    return M.boundedText(head .. ":" .. digest .. ":" .. tail, Projection.MAX_ID_LENGTH)
end

function M.projectedTargetsFor(event, prefix, allowLocationFallback)
    prefix = prefix or Projection.EVENT_PREFIX
    local coreID = M.boundedText(event.eventID or event.id, Projection.MAX_ID_LENGTH)
    if not coreID then return {} end
    local scope = tostring(event.scope or "")
    local targets = {}
    if scope == "local_area" then
        local seen = {}
        local affected = type(event.affectedSettlements) == "table"
            and event.affectedSettlements or {}
        local count = math.min(#affected, Projection.MAX_AFFECTED_SETTLEMENTS)
        for index = 1, count do
            local settlementID = M.boundedText(affected[index], 128)
            if settlementID and not seen[settlementID] then
                seen[settlementID] = true
                targets[#targets + 1] = {
                    eventID = makeLocalProjectedID(prefix, coreID, settlementID),
                    scope = { kind = "settlement", id = settlementID },
                }
            end
        end
        if #targets == 0 and allowLocationFallback == true then
            local loc = type(event.location) == "table" and event.location or nil
            local payload = type(event.payload) == "table" and event.payload or nil
            local resolvedSettlement = M.boundedText(
                (loc and loc.settlementID) or (payload and payload.settlementID), 128
            )
            if resolvedSettlement then
                targets[1] = {
                    eventID = makeLocalProjectedID(prefix, coreID, resolvedSettlement),
                    scope = { kind = "settlement", id = resolvedSettlement },
                }
            end
        end
        return targets
    end
    if scope ~= "global" and scope ~= "region" and scope ~= "faction" and scope ~= "settlement" then
        return {}
    end
    local scopeID = scope ~= "global" and M.boundedText(event.scopeID or event.scopeId, Projection.MAX_ID_LENGTH) or nil
    if scope ~= "global" and not scopeID then
        return {}
    end
    targets[1] = {
        eventID = M.boundedText(prefix .. coreID, Projection.MAX_ID_LENGTH),
        scope = { kind = scope, id = scopeID },
    }
    return targets
end

function M.projectedTargets(event)
    return M.projectedTargetsFor(event, Projection.EVENT_PREFIX, true)
end

local function pushModifier(modifiers, tag, supplyDelta, demandDelta, availMult, priceMult)
    if #modifiers >= Projection.MAX_MODIFIERS then return end
    modifiers[#modifiers + 1] = {
        marketTag = tag,
        supplyDelta = M.clamp(supplyDelta, -1, 1, 0),
        demandDelta = M.clamp(demandDelta, -1, 1, 0),
        availabilityMultiplier = M.clamp(availMult, 0.1, 4, 1),
        priceMultiplier = M.clamp(priceMult, 0.1, 4, 1),
    }
end

local function addTypedVanillaModifiers(modifiers, semType, rawType, _effects)
    local match = semType ~= "" and semType or rawType
    match = string.gsub(match, "%.", "_")

    if match == "utility_electricity_cutoff" then
        pushModifier(modifiers, "sub:Liquid.Fuel", -0.25, 0.35, 0.75, 1.30)
        pushModifier(modifiers, "cat:Electronics", -0.15, 0.25, 0.85, 1.18)
        pushModifier(modifiers, "Tool", -0.10, 0.20, 0.85, 1.15)
        pushModifier(modifiers, "Food", -0.10, 0.15, 0.90, 1.12)
        return true
    elseif match == "utility_water_cutoff" then
        pushModifier(modifiers, "sub:Beverage.Water", -0.30, 0.40, 0.70, 1.35)
        pushModifier(modifiers, "Food", -0.05, 0.20, 0.88, 1.15)
        pushModifier(modifiers, "Medical", 0, 0.15, 0.92, 1.12)
        return true
    elseif match == "world_helicopter_overflight" then
        pushModifier(modifiers, "Weapon", -0.10, 0.20, 0.88, 1.16)
        pushModifier(modifiers, "Medical", -0.05, 0.15, 0.92, 1.12)
        pushModifier(modifiers, "CaravanRisk", -0.45, 0.45, 0.84, 1.45)
        return true
    elseif match == "ambient_gunfire" then
        pushModifier(modifiers, "Weapon", -0.10, 0.22, 0.88, 1.18)
        pushModifier(modifiers, "CaravanRisk", -0.35, 0.35, 0.88, 1.35)
        return true
    elseif match == "world_house_alarm" or match == "world_fire_outbreak" or match == "weather_severe_storm" then
        local risk = match == "weather_severe_storm" and 0.40 or 0.30
        pushModifier(modifiers, "Tool", -0.10, 0.15, 0.90, 1.10)
        pushModifier(modifiers, "CaravanRisk", -risk, risk, 1 - risk * 0.35, 1 + risk)
        return true
    elseif match == "discovery_vehicle_story_ambulance_crash" or match == "discovery_building_scene_clinic_medical" then
        pushModifier(modifiers, "Medical", 0.20, 0.10, 1.20, 0.90)
        pushModifier(modifiers, "CaravanRisk", -0.20, 0.20, 0.93, 1.20)
        return true
    elseif match == "discovery_vehicle_story_bandit_road"
        or match == "discovery_vehicle_story_police_blockade"
        or match == "discovery_vehicle_story_crash_horde"
        or match == "discovery_dead_survivor_bandit_raid"
        or match == "discovery_building_scene_gunstore_siege"
        or match == "discovery_building_scene_police_siege"
    then
        local risk = (match == "discovery_vehicle_story_bandit_road" or match == "discovery_dead_survivor_bandit_raid") and 0.55 or 0.40
        pushModifier(modifiers, "Weapon", -0.15, 0.25, 0.85, 1.22)
        pushModifier(modifiers, "CaravanRisk", -risk, risk, 1 - risk * 0.35, 1 + risk)
        return true
    elseif match == "discovery_ranch_livestock"
        or match == "discovery_vehicle_story_road_livestock"
        or match == "discovery_zone_story_animal_site"
    then
        pushModifier(modifiers, "Food", 0.25, -0.15, 1.25, 0.88)
        return true
    elseif match == "discovery_building_scene_looted_structure" then
        pushModifier(modifiers, "Tool", -0.15, 0.15, 0.85, 1.15)
        return true
    end
    return false
end

local function buildExtensionModifiers(event)
    local archReg = PsychopatzCore and PsychopatzCore.EventArchetypes or nil
    if not archReg or type(archReg.Get) ~= "function" then return nil end
    local meta = type(event and event.metadata) == "table" and event.metadata or nil
    local archID = (meta and meta.archetypeID) or (event and (event.eventType or event.type)) or nil
    if not archID then return nil end
    local def = archReg.Get(archID)
    local dtExt = type(def) == "table" and type(def.extensions) == "table" and def.extensions["dt.market"] or nil
    local extMods = type(dtExt) == "table" and type(dtExt.modifiers) == "table" and dtExt.modifiers or nil
    if not extMods or #extMods == 0 then return nil end
    local stage = math.max(1, math.floor(tonumber(meta and meta.stage) or 1))
    local stageScale = 1.0 + (stage - 1) * 0.25
    local out = {}
    for i = 1, math.min(#extMods, Projection.MAX_MODIFIERS) do
        local m = extMods[i]
        if type(m) == "table" and m.marketTag then
            local pm = tonumber(m.priceMultiplier) or 1.0
            local am = tonumber(m.availabilityMultiplier) or 1.0
            pushModifier(
                out,
                tostring(m.marketTag),
                (tonumber(m.supplyDelta) or 0) * stageScale,
                (tonumber(m.demandDelta) or 0) * stageScale,
                1.0 + (am - 1.0) * stageScale,
                1.0 + (pm - 1.0) * stageScale
            )
        end
    end
    return #out > 0 and out or nil
end

function M.buildEffectModifiers(event, opts)
    opts = type(opts) == "table" and opts or {}
    local effects = type(event.effects) == "table" and event.effects or {}
    local eventType = tostring(event.eventType or event.type or "generic")
    local modifiers = {}

    local foodPressure = M.finite(effects.foodAvailabilityPressure, 0)
        + 0.5 * M.finite(effects.tradeScarcity, 0)
        + 0.35 * (1 - M.finite(effects.scavengingYieldMultiplier, 1))
    if opts.useTypeDefaults == true and math.abs(foodPressure) <= 0.001 then
        if eventType == "food_crisis" then
            foodPressure = 0.5
        elseif eventType == "agricultural_surplus" then
            foodPressure = -0.5
        end
    end
    if foodPressure > 0.001 then
        pushModifier(modifiers, "Food",
            M.clamp(-foodPressure * 0.4, -0.8, -0.05, -0.1),
            M.clamp(foodPressure * 0.35, 0.05, 0.8, 0.1),
            M.clamp(1 - foodPressure * 0.45, 0.25, 0.95, 0.75),
            M.clamp(1 + foodPressure * 0.35, 1.05, 2.5, 1.15))
    elseif foodPressure < -0.001 then
        local surplus = -foodPressure
        pushModifier(modifiers, "Food",
            M.clamp(surplus * 0.4, 0.05, 0.8, 0.1),
            M.clamp(-surplus * 0.3, -0.8, -0.05, -0.1),
            M.clamp(1 + surplus * 0.45, 1.05, 2.5, 1.25),
            M.clamp(1 - surplus * 0.25, 0.4, 0.95, 0.85))
    end

    local caravanRisk = M.finite(effects.caravanRisk, 0)
    local travelRisk = M.finite(effects.travelRisk, 0)
    local hostilityDelta = math.max(0, M.finite(effects.hostileActivityMultiplier, 1) - 1)
    local tradeScarcity = M.finite(effects.tradeScarcity, 0)
    local medicalDemand = M.finite(effects.medicalDemand, 0)
    local routeRisk = math.max(caravanRisk, travelRisk) + hostilityDelta * 0.5
    if opts.useTypeDefaults == true and routeRisk == 0
        and (eventType == "bandit_bonanza" or eventType == "trade_disruption")
    then
        routeRisk = 0.5
    end
    if routeRisk > 0.001 or hostilityDelta > 0.001 then
        local weaponPressure = M.clamp(math.max(0, routeRisk) * 0.6 + hostilityDelta * 0.4, 0.05, 1.5, 0.25)
        pushModifier(modifiers, "Weapon",
            M.clamp(-weaponPressure * 0.25, -0.6, -0.02, -0.1),
            M.clamp(weaponPressure * 0.35, 0.05, 0.8, 0.15),
            M.clamp(1 - weaponPressure * 0.25, 0.4, 0.98, 0.85),
            M.clamp(1 + weaponPressure * 0.3, 1.02, 2.2, 1.15))
    end
    local medPressure = M.clamp(medicalDemand + math.max(0, routeRisk) * 0.4 + hostilityDelta * 0.3, -1, 2, 0)
    if medPressure > 0.001 then
        pushModifier(modifiers, "Medical",
            M.clamp(-medPressure * 0.2, -0.5, -0.02, -0.05),
            M.clamp(medPressure * 0.35, 0.05, 0.8, 0.15),
            M.clamp(1 - medPressure * 0.2, 0.4, 0.98, 0.85),
            M.clamp(1 + medPressure * 0.25, 1.02, 2.2, 1.1))
    elseif medPressure < -0.001 then
        local medRelief = -medPressure
        pushModifier(modifiers, "Medical",
            M.clamp(medRelief * 0.2, 0.02, 0.5, 0.05),
            M.clamp(-medRelief * 0.3, -0.6, -0.05, -0.1),
            M.clamp(1 + medRelief * 0.2, 1.02, 1.8, 1.1),
            M.clamp(1 - medRelief * 0.2, 0.5, 0.98, 0.9))
    end
    if tradeScarcity > 0.001 and #modifiers < Projection.MAX_MODIFIERS - 2 then
        pushModifier(modifiers, "Tool",
            M.clamp(-tradeScarcity * 0.25, -0.6, -0.02, -0.1),
            M.clamp(tradeScarcity * 0.2, 0.02, 0.6, 0.1),
            M.clamp(1 - tradeScarcity * 0.3, 0.35, 0.98, 0.85),
            M.clamp(1 + tradeScarcity * 0.25, 1.02, 2.0, 1.1))
        pushModifier(modifiers, "Resource",
            M.clamp(-tradeScarcity * 0.25, -0.6, -0.02, -0.1),
            M.clamp(tradeScarcity * 0.2, 0.02, 0.6, 0.1),
            M.clamp(1 - tradeScarcity * 0.3, 0.35, 0.98, 0.85),
            M.clamp(1 + tradeScarcity * 0.25, 1.02, 2.0, 1.1))
    end
    if opts.includeExtendedPressures ~= false then
        local waterPressure = M.finite(effects.waterAvailabilityPressure, 0)
        if math.abs(waterPressure) > 0.001 then
            if waterPressure > 0 then
                pushModifier(modifiers, "Beverage", -waterPressure * 0.4, waterPressure * 0.4, 1 - waterPressure * 0.4, 1 + waterPressure * 0.35)
                pushModifier(modifiers, "Liquid", -waterPressure * 0.35, waterPressure * 0.35, 1 - waterPressure * 0.35, 1 + waterPressure * 0.30)
            else
                local relief = -waterPressure
                pushModifier(modifiers, "Beverage", relief * 0.35, -relief * 0.25, 1 + relief * 0.35, 1 - relief * 0.20)
            end
        end
        local ammoDemand = M.finite(effects.ammoDemand, 0)
        if ammoDemand > 0.001 then
            pushModifier(modifiers, "Weapon", -ammoDemand * 0.25, ammoDemand * 0.40, 1 - ammoDemand * 0.25, 1 + ammoDemand * 0.35)
        end
        local materialsPressure = M.finite(effects.materialsDecayPressure, 0)
        if materialsPressure > 0.001 then
            pushModifier(modifiers, "Building", -materialsPressure * 0.25, materialsPressure * 0.35, 1 - materialsPressure * 0.25, 1 + materialsPressure * 0.30)
            pushModifier(modifiers, "Resource", -materialsPressure * 0.20, materialsPressure * 0.30, 1 - materialsPressure * 0.20, 1 + materialsPressure * 0.25)
        end
    end
    if routeRisk ~= 0 or caravanRisk ~= 0 or travelRisk ~= 0 or hostilityDelta > 0.001 then
        pushModifier(modifiers, "CaravanRisk", -routeRisk, routeRisk, 1 - routeRisk * 0.35, 1 + math.max(0, routeRisk))
    end
    return modifiers
end

function M.buildModifiers(event)
    local semType, rawType = canonicalType(event)
    if NON_ECONOMIC_TYPES[semType] or NON_ECONOMIC_TYPES[rawType] then
        return {}
    end

    local effects = type(event.effects) == "table" and event.effects or {}
    local modifiers = {}
    addTypedVanillaModifiers(modifiers, semType, rawType, effects)
    if #modifiers > 0 then
        return modifiers
    end

    local fromExt = buildExtensionModifiers(event)
    if fromExt then
        return fromExt
    end

    return M.buildEffectModifiers(event, { includeExtendedPressures = true })
end

function M.buildPresentationFor(event, keyPrefix)
    local eventType = M.boundedText(event.eventType or event.type or "generic", 64) or "generic"
    local severity = M.clamp(event.severity, 0, 1, 0.5)
    local importance = math.max(1, math.min(5, math.floor(severity * 4 + 1)))
    local prefix = keyPrefix or "DTCommon_WorldEvent_"
    return {
        headlineKey = M.boundedText(prefix .. eventType .. "_Headline", Projection.MAX_KEY_LENGTH),
        descriptionKey = M.boundedText(prefix .. eventType .. "_Description", Projection.MAX_KEY_LENGTH),
        importance = importance,
    }
end

function M.buildPresentation(event)
    return M.buildPresentationFor(event, "DTCommon_WorldEvent_")
end

function M.registerProjectedTargets(events, trackedMap, coreID, targets, eventType, startsAt, endsAt, modifiers, presentation)
    local nextIDSet = {}
    for index = 1, #targets do
        nextIDSet[targets[index].eventID] = true
    end
    local previousIDs = trackedMap[coreID]
    if type(previousIDs) == "table" and type(events.Remove) == "function" then
        for index = 1, #previousIDs do
            local prevID = previousIDs[index]
            if not nextIDSet[prevID] then
                events.Remove(prevID)
            end
        end
    end
    local projectedIDs = {}
    for index = 1, #targets do
        local target = targets[index]
        local registered = events.Register(target.eventID, {
            schemaVersion = 1,
            eventID = target.eventID,
            type = eventType,
            startsAt = startsAt,
            endsAt = endsAt,
            scope = target.scope,
            modifiers = modifiers,
            presentation = presentation,
        })
        if registered then
            projectedIDs[#projectedIDs + 1] = target.eventID
        end
    end
    trackedMap[coreID] = projectedIDs
    return #projectedIDs > 0, projectedIDs
end

function M.expireProjectedTargets(events, trackedMap, coreID, targets)
    local toRemove = {}
    local seen = {}
    local tracked = trackedMap[coreID]
    if type(tracked) == "table" then
        for index = 1, #tracked do
            local id = tracked[index]
            if id and not seen[id] then
                seen[id] = true
                toRemove[#toRemove + 1] = id
            end
        end
    end
    for index = 1, #targets do
        local id = targets[index].eventID
        if id and not seen[id] then
            seen[id] = true
            toRemove[#toRemove + 1] = id
        end
    end
    local removed = 0
    for index = 1, #toRemove do
        if events.Remove(toRemove[index]) == true then
            removed = removed + 1
        end
    end
    trackedMap[coreID] = nil
    return true, removed
end

Projection.Internal = M
return M
