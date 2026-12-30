-- Modifier, target-resolution, and validation helpers for CoreWorldEventProjection.
-- Kahlua2-safe Lua 5.1: zero next(), zero SettlementDirectory scans.
DTCommon = DTCommon or {}
DTCommon.CoreWorldEventProjection = DTCommon.CoreWorldEventProjection or {}
local Projection = DTCommon.CoreWorldEventProjection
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

function M.finite(value, fallback)
    local num = tonumber(value)
    if num == nil or num ~= num or num == math.huge or num == -math.huge then
        return fallback
    end
    return num
end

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

local function makeLocalProjectedID(coreID, settlementID)
    local candidate = Projection.EVENT_PREFIX .. coreID .. ":" .. settlementID
    if #candidate <= Projection.MAX_ID_LENGTH then
        return candidate
    end
    local digest = hashText(coreID .. "|" .. settlementID)
    local head = string.sub(Projection.EVENT_PREFIX .. coreID, 1, 130)
    local tail = string.sub(settlementID, 1, 32)
    return M.boundedText(head .. ":" .. digest .. ":" .. tail, Projection.MAX_ID_LENGTH)
end

function M.projectedTargets(event)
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
                    eventID = makeLocalProjectedID(coreID, settlementID),
                    scope = { kind = "settlement", id = settlementID },
                }
            end
        end
        if #targets == 0 then
            local loc = type(event.location) == "table" and event.location or nil
            local payload = type(event.payload) == "table" and event.payload or nil
            local resolvedSettlement = M.boundedText(
                (loc and loc.settlementID) or (payload and payload.settlementID), 128
            )
            if resolvedSettlement then
                targets[1] = {
                    eventID = makeLocalProjectedID(coreID, resolvedSettlement),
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
        eventID = M.boundedText(Projection.EVENT_PREFIX .. coreID, Projection.MAX_ID_LENGTH),
        scope = { kind = scope, id = scopeID },
    }
    return targets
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

    local foodPressure = M.finite(effects.foodAvailabilityPressure, 0)
        + 0.5 * M.finite(effects.tradeScarcity, 0)
        + 0.35 * (1 - M.finite(effects.scavengingYieldMultiplier, 1))
    if foodPressure > 0.001 then
        pushModifier(modifiers, "Food", -foodPressure * 0.4, foodPressure * 0.35, 1 - foodPressure * 0.45, 1 + foodPressure * 0.35)
    elseif foodPressure < -0.001 then
        local surplus = -foodPressure
        pushModifier(modifiers, "Food", surplus * 0.4, -surplus * 0.3, 1 + surplus * 0.45, 1 - surplus * 0.25)
    end

    local caravanRisk = M.finite(effects.caravanRisk, 0)
    local travelRisk = M.finite(effects.travelRisk, 0)
    local hostilityDelta = math.max(0, M.finite(effects.hostileActivityMultiplier, 1) - 1)
    local tradeScarcity = M.finite(effects.tradeScarcity, 0)
    local medicalDemand = M.finite(effects.medicalDemand, 0)
    local routeRisk = math.max(caravanRisk, travelRisk) + hostilityDelta * 0.5
    if routeRisk > 0.001 or hostilityDelta > 0.001 then
        local weaponPressure = M.clamp(math.max(0, routeRisk) * 0.6 + hostilityDelta * 0.4, 0.05, 1.5, 0.25)
        pushModifier(modifiers, "Weapon", -weaponPressure * 0.25, weaponPressure * 0.35, 1 - weaponPressure * 0.25, 1 + weaponPressure * 0.3)
    end
    local medPressure = M.clamp(medicalDemand + math.max(0, routeRisk) * 0.4 + hostilityDelta * 0.3, -1, 2, 0)
    if medPressure > 0.001 then
        pushModifier(modifiers, "Medical", -medPressure * 0.2, medPressure * 0.35, 1 - medPressure * 0.2, 1 + medPressure * 0.25)
    elseif medPressure < -0.001 then
        local medRelief = -medPressure
        pushModifier(modifiers, "Medical", medRelief * 0.2, -medRelief * 0.3, 1 + medRelief * 0.2, 1 - medRelief * 0.2)
    end
    if tradeScarcity > 0.001 and #modifiers < Projection.MAX_MODIFIERS - 2 then
        pushModifier(modifiers, "Tool", -tradeScarcity * 0.25, tradeScarcity * 0.2, 1 - tradeScarcity * 0.3, 1 + tradeScarcity * 0.25)
        pushModifier(modifiers, "Resource", -tradeScarcity * 0.25, tradeScarcity * 0.2, 1 - tradeScarcity * 0.3, 1 + tradeScarcity * 0.25)
    end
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
    if routeRisk ~= 0 or caravanRisk ~= 0 or travelRisk ~= 0 or hostilityDelta > 0.001 then
        pushModifier(modifiers, "CaravanRisk", -routeRisk, routeRisk, 1 - routeRisk * 0.35, 1 + math.max(0, routeRisk))
    end
    return modifiers
end

function M.buildPresentation(event)
    local eventType = M.boundedText(event.eventType or event.type or "generic", 64) or "generic"
    local severity = M.clamp(event.severity, 0, 1, 0.5)
    local importance = math.max(1, math.min(5, math.floor(severity * 4 + 1)))
    return {
        headlineKey = M.boundedText("DTCommon_WorldEvent_" .. eventType .. "_Headline", Projection.MAX_KEY_LENGTH),
        descriptionKey = M.boundedText("DTCommon_WorldEvent_" .. eventType .. "_Description", Projection.MAX_KEY_LENGTH),
        importance = importance,
    }
end

Projection.Internal = M
return M
