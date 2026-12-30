-- Self-registering DynamicTrading population entry & commercial destination scorer.
-- Plugs DynamicTrading caravans cleanly into PsychopatzCore's single
-- PopulationRegistry and DestinationDirector (zero split spawners or loops).

local PopulationRegistry = require
    "PsychopatzCore/World/SurvivorWorld/Generation/PsychopatzPopulationRegistry"
local DestinationDirector = require
    "PsychopatzCore/World/SurvivorWorld/Traversal/PsychopatzDestinationDirector"

local function maxTraders()
    local cfg = DTCommon and DTCommon.Config or nil
    if cfg and type(cfg.GetWorldCaravanTarget) == "function" then
        return cfg.GetWorldCaravanTarget()
    end
    return 9
end

local function maxPerSector()
    local cfg = DTCommon and DTCommon.Config or nil
    if cfg and type(cfg.GetMaxCaravansPerSector) == "function" then
        return cfg.GetMaxCaravansPerSector()
    end
    return 1
end

local function startingCrewRange()
    local cfg = DTCommon and DTCommon.Config or nil
    if cfg and type(cfg.GetStartingCrewRange) == "function" then
        local lo, hi = cfg.GetStartingCrewRange()
        return { min = lo, max = hi }
    end
    return { min = 2, max = 4 }
end

PopulationRegistry.Register("dt.caravan", {
    label = "Trading Caravan",
    kind = "group",
    factionType = "DT.trader",
    groupType = "CARAVAN",
    shareBucket = "TRADER",
    requiresMod = "DTCommon",
    sourceMod = "DynamicTrading",
    weight = 20,
    memberCount = startingCrewRange,
    minPlayerDistance = 250,
    startPresence = "abstract",
    maxActiveGlobal = maxTraders,
    maxPerSector = maxPerSector,
    allowPassiveScavenge = false,
    initialMission = "TRADE",
    mobilityIntent = "commercial",
    ageCurve = "flat",
    hostile = false,
    mobilityProfile = {
        resourceWeight = 0.40,
        distanceWeight = 0.05,
        dangerWeight = 1.60,
        unvisitedBonus = 20,
        settlementPreference = 90,
        canAmbushCorridors = false,
        includePitStops = true,
        maxPitStops = 1,
        visitDurationHours = 6,
        cooldownHours = 12,
        speedTilesPerHour = 55,
    },
    onCommitted = function(canonicalGroup, plan, ctx)
        local tw = DTCommon and DTCommon.TraderWorld or nil
        if tw and type(tw.AdoptCanonicalCaravanGroup) == "function" then
            return tw.AdoptCanonicalCaravanGroup(canonicalGroup, plan, ctx)
        end
        return nil, "trader_world_unavailable"
    end,
})

-- Plug DynamicTrading's unified commercial opportunity scoring directly into
-- Core's single DestinationDirector for CARAVAN / TRADER groups.
DestinationDirector.RegisterScorer("dt.commercial_opportunity", {
    priority = 65,
    scope = {
        groupType = { "CARAVAN", "TRADER" },
        locationType = "SETTLEMENT",
    },
    score = function(ctx)
        local routing = DTCommon and DTCommon.CommercialRouting or nil
        if not routing or type(routing.ScoreDestination) ~= "function" then
            return 0
        end
        local loc = ctx.location
        local sid = loc.communityId or loc.communityID or loc.settlementID
            or (type(loc.sourceSite) == "table" and loc.sourceSite.occupantCommunityID)
        if not sid then return 0 end
        local val = routing.ScoreDestination(
            ctx.group and ctx.group.id or "caravan",
            ctx.record,
            {
                settlementID = sid,
                communityID = sid,
                x = loc.x,
                y = loc.y,
                playerOwned = loc.playerOwned == true,
            },
            {
                at = ctx.worldAgeHours,
                faction = ctx.faction,
                originX = ctx.group and ctx.group.location and ctx.group.location.x,
                originY = ctx.group and ctx.group.location and ctx.group.location.y,
                _mobilityCache = ctx.cache,
            }
        )
        return (tonumber(val) or 0) * 2.0
    end,
})

return true
