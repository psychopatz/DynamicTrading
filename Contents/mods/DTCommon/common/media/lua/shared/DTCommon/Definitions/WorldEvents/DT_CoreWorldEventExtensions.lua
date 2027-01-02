-- Dynamic Trading World Event Extensions & Caravan Affinity Routing Factor.
-- Extends all 10 Core starter archetypes with `extensions["dt.market"]`
-- (market modifiers, wanted categories, wantedBonus, caravanRoutingBias)
-- and registers an affinity routing factor so matching specialist caravans
-- converge on active settlement crises. Works in dt_standalone and dt_expanded.
-- Kahlua2-safe Lua 5.1.

local CoreArchetypes = require "PsychopatzCore/WorldEvents/PsychopatzEventArchetypeRegistry"

DTCommon = DTCommon or {}
DTCommon.CoreWorldEventExtensions = DTCommon.CoreWorldEventExtensions or {}
local Ext = DTCommon.CoreWorldEventExtensions

local function mod(tag, sup, dem, avail, price)
    return {
        marketTag = tag,
        supplyDelta = sup,
        demandDelta = dem,
        availabilityMultiplier = avail,
        priceMultiplier = price,
    }
end

local DT_CORE_EXTENSIONS = {
    food_crisis = {
        modifiers = {
            mod("Food", -0.32, 0.35, 0.65, 1.38),
            mod("Beverage", -0.10, 0.15, 0.88, 1.12),
        },
        wanted = { "Food" },
        wantedBonus = 1.38,
        caravanRoutingBias = { preferArchetypes = { "farmer", "butcher", "bartender", "outdoorsman" }, bonus = 4.5 },
    },
    agricultural_surplus = {
        modifiers = {
            mod("Food", 0.35, -0.25, 1.35, 0.78),
            mod("Beverage", 0.15, -0.10, 1.15, 0.90),
        },
        wanted = { "Tool", "Resource" },
        wantedBonus = 1.15,
        caravanRoutingBias = { preferArchetypes = { "merchant", "farmer", "bartender" }, bonus = 3.0 },
    },
    water_crisis = {
        modifiers = {
            mod("Beverage", -0.38, 0.42, 0.60, 1.42),
            mod("Liquid", -0.30, 0.35, 0.68, 1.32),
            mod("Medical", -0.05, 0.15, 0.92, 1.12),
        },
        wanted = { "Beverage", "Liquid" },
        wantedBonus = 1.42,
        caravanRoutingBias = { preferArchetypes = { "bartender", "farmer", "outdoorsman" }, bonus = 4.5 },
    },
    medical_outbreak = {
        modifiers = {
            mod("Medical", -0.35, 0.45, 0.62, 1.45),
            mod("Beverage", -0.10, 0.15, 0.88, 1.14),
        },
        wanted = { "Medical" },
        wantedBonus = 1.45,
        caravanRoutingBias = { preferArchetypes = { "doctor", "medic", "chemist" }, bonus = 5.0 },
    },
    post_raid_strain = {
        modifiers = {
            mod("Weapon", -0.25, 0.40, 0.75, 1.35),
            mod("Medical", -0.22, 0.35, 0.78, 1.30),
            mod("Building", -0.18, 0.28, 0.82, 1.22),
            mod("CaravanRisk", -0.30, 0.30, 0.88, 1.30),
        },
        wanted = { "Weapon", "Medical", "Building" },
        wantedBonus = 1.35,
        caravanRoutingBias = { preferArchetypes = { "gunsmith", "doctor", "blacksmith", "police", "guard" }, bonus = 4.0 },
    },
    bandit_targeting = {
        modifiers = {
            mod("Weapon", -0.22, 0.35, 0.78, 1.30),
            mod("Building", -0.18, 0.30, 0.82, 1.25),
            mod("CaravanRisk", -0.60, 0.60, 0.78, 1.55),
        },
        wanted = { "Weapon", "Building" },
        wantedBonus = 1.30,
        caravanRoutingBias = { preferArchetypes = { "gunsmith", "police", "guard", "blacksmith" }, bonus = 3.5 },
    },
    trade_disruption = {
        modifiers = {
            mod("Tool", -0.22, 0.25, 0.78, 1.24),
            mod("Resource", -0.22, 0.25, 0.78, 1.24),
            mod("Liquid", -0.18, 0.28, 0.82, 1.26),
            mod("CaravanRisk", -0.50, 0.50, 0.82, 1.45),
        },
        wanted = { "Liquid", "Tool", "Resource" },
        wantedBonus = 1.25,
        caravanRoutingBias = { preferArchetypes = { "mechanic", "outdoorsman", "merchant" }, bonus = 3.0 },
    },
    winter_freeze = {
        modifiers = {
            mod("Food", -0.22, 0.28, 0.78, 1.25),
            mod("Clothing", -0.20, 0.35, 0.75, 1.32),
            mod("Liquid", -0.20, 0.30, 0.80, 1.28),
            mod("CaravanRisk", -0.35, 0.35, 0.86, 1.35),
        },
        wanted = { "Food", "Clothing", "Liquid" },
        wantedBonus = 1.30,
        caravanRoutingBias = { preferArchetypes = { "outdoorsman", "tailor", "farmer" }, bonus = 3.5 },
    },
    trade_boom = {
        modifiers = {
            mod("Food", 0.15, -0.10, 1.20, 0.92),
            mod("Tool", 0.18, -0.12, 1.22, 0.90),
            mod("Resource", 0.18, -0.12, 1.22, 0.90),
            mod("CaravanRisk", 0.20, -0.20, 1.10, 0.90),
        },
        wanted = { "Electronics", "Literature" },
        wantedBonus = 1.20,
        caravanRoutingBias = { preferArchetypes = { "merchant", "pawnbroker", "archivist", "homegoods" }, bonus = 4.0 },
    },
    relief_recovery = {
        modifiers = {
            mod("Food", 0.15, -0.15, 1.15, 0.92),
            mod("Medical", 0.12, -0.12, 1.12, 0.94),
        },
        wanted = { "Building", "Tool" },
        wantedBonus = 1.15,
        caravanRoutingBias = { preferArchetypes = { "carpenter", "blacksmith", "homegoods" }, bonus = 2.5 },
    },
}

local BUCKET_INFERENCE = {
    food      = { wanted = { "Food" },                archetypes = { "farmer", "butcher", "bartender", "outdoorsman" } },
    water     = { wanted = { "Beverage", "Liquid" },  archetypes = { "bartender", "farmer", "outdoorsman" } },
    medical   = { wanted = { "Medical" },             archetypes = { "doctor", "medic", "chemist" } },
    ammo      = { wanted = { "Weapon" },              archetypes = { "gunsmith", "police", "guard" } },
    weapons   = { wanted = { "Weapon" },              archetypes = { "gunsmith", "blacksmith", "police" } },
    materials = { wanted = { "Building", "Resource" }, archetypes = { "carpenter", "blacksmith", "homegoods" } },
    fuel      = { wanted = { "Liquid" },              archetypes = { "mechanic", "outdoorsman", "merchant" } },
}

-- Zero-boilerplate inference so any 1-file Core/addon event without an explicit
-- extensions["dt.market"] block still gets Wanted categories & caravan affinity!
function Ext.InferForArchetype(def)
    if type(def) ~= "table" then return nil end
    local explicit = type(def.extensions) == "table" and def.extensions["dt.market"] or nil
    if type(explicit) == "table" then return explicit end
    local goals = type(def.resolution) == "table" and type(def.resolution.progressGoals) == "table"
        and def.resolution.progressGoals or {}
    local wanted, wantedSeen, archs, archSeen = {}, {}, {}, {}
    for i = 1, #goals do
        local mk = tostring(goals[i].metric or "")
        if string.sub(mk, 1, 8) == "deliver:" then
            local info = BUCKET_INFERENCE[string.sub(mk, 9)]
            if info then
                for j = 1, #info.wanted do
                    if not wantedSeen[info.wanted[j]] then wantedSeen[info.wanted[j]] = true; wanted[#wanted + 1] = info.wanted[j] end
                end
                for j = 1, #info.archetypes do
                    if not archSeen[info.archetypes[j]] then archSeen[info.archetypes[j]] = true; archs[#archs + 1] = info.archetypes[j] end
                end
            end
        end
    end
    if #wanted == 0 and #archs == 0 then return nil end
    local rewards = type(def.resolution) == "table" and type(def.resolution.rewards) == "table" and def.resolution.rewards or nil
    return {
        wanted = wanted,
        wantedBonus = (rewards and tonumber(rewards.bountyMultiplier)) or 1.30,
        caravanRoutingBias = #archs > 0 and { preferArchetypes = archs, bonus = 3.5 } or nil,
        inferred = true,
    }
end

local function installRoutingFactor()
    local routing = rawget(DTCommon, "CommercialRouting")
    if not routing or type(routing.RegisterFactor) ~= "function" then return end
    routing.RegisterFactor("world_event_archetype_affinity", function(ctx)
        local sid = tostring(ctx and ctx.settlementID or "")
        if sid == "" then return 0 end
        local scoped = PsychopatzCore and PsychopatzCore.ScopedWorldEvents or nil
        if not scoped or type(scoped.QueryActive) ~= "function" then return 0 end
        local active = scoped.QueryActive({ settlementID = sid, includeGlobal = false }, ctx.now) or {}
        if #active == 0 then return 0 end

        local poolMod = rawget(DTCommon, "CaravanPool")
        local pool = (poolMod and type(poolMod.Resolve) == "function" and ctx.record)
            and poolMod.Resolve(ctx.record) or nil
        local memberArchs = {}
        if type(pool) == "table" then
            if type(pool.byArchetype) == "table" then
                for a in pairs(pool.byArchetype) do memberArchs[string.lower(tostring(a))] = true end
            end
            if type(pool.leaderArchetypeID) == "string" and pool.leaderArchetypeID ~= "" then
                memberArchs[string.lower(pool.leaderArchetypeID)] = true
            end
        end
        if type(ctx.record) == "table" then
            local sp = ctx.record.sp or (type(ctx.record.ca) == "table" and ctx.record.ca.specialtyID) or ctx.record.a
            if type(sp) == "string" and sp ~= "" then memberArchs[string.lower(sp)] = true end
        end

        local totalBonus = 0
        for i = 1, #active do
            local ev = active[i]
            local archID = (type(ev.metadata) == "table" and ev.metadata.archetypeID) or ev.eventType
            local def = CoreArchetypes.Get(archID)
            local dtExt = Ext.InferForArchetype(def)
            local bias = type(dtExt) == "table" and type(dtExt.caravanRoutingBias) == "table" and dtExt.caravanRoutingBias or nil
            if bias and type(bias.preferArchetypes) == "table" then
                for j = 1, #bias.preferArchetypes do
                    if memberArchs[string.lower(tostring(bias.preferArchetypes[j]))] then
                        totalBonus = totalBonus + (tonumber(bias.bonus) or 3.0)
                        break
                    end
                end
            end
        end
        return math.min(8.0, totalBonus)
    end)
end

function Ext.Apply()
    CoreArchetypes.EnsureBuiltins()
    for id, dtSpec in pairs(DT_CORE_EXTENSIONS) do
        CoreArchetypes.Extend(id, { extensions = { ["dt.market"] = dtSpec } })
    end
    installRoutingFactor()
    Ext.applied = true
    return true
end

Ext.Apply()

return Ext
