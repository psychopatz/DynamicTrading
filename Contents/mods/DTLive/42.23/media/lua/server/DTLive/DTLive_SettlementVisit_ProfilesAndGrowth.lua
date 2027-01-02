if DTLive and DTLive.Enabled == false then return end
if PsychopatzCore and PsychopatzCore.RuntimeRole
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

-- Owner: DTLive.Settlement
-- Responsibility: Community market profile mapping, organic treasury seeding, community pulse shocks, and scavenge yield sync.
-- Public API: Attach(Settlement, I) attaches MarketProfileForCommunity, SeedOverridesForCommunity, ProvisionMarket, SettlementIDForFaction, SyncCommunityPulse, OnScavengeCompleted, RegisterScavengeListener, IsPlayerOwnedSettlement.

local Module = {}

local FARM_PROFILE_TAGS = { "farm", "farming", "agriculture", "agricultural" }
local MILITARY_PROFILE_TAGS = { "military", "armed", "security", "ammunition", "weapons" }
local INDUSTRIAL_PROFILE_TAGS = { "industrial", "factory", "warehouse", "workshop", "mechanic", "lumber" }
local COMMERCIAL_PROFILE_TAGS = { "commercial", "market", "trading", "trade", "hub", "merchant", "downtown" }
local REFUGEE_PROFILE_TAGS = { "refugee", "camp", "displaced", "scrap", "struggling" }

function Module.Attach(Settlement, I)
    local text = I.text
    local bounded = I.bounded
    local lowerText = I.lowerText
    local worldAge = I.worldAge
    local activeCommunity = I.activeCommunity

    local function hasProfileTag(tags, candidates)
        if type(tags) ~= "table" then return false end
        for _, candidate in ipairs(candidates) do
            local value = tags[candidate]
            if value == true then return true end
            if lowerText(value) == candidate then return true end
        end
        for key, value in pairs(tags) do
            local normalizedKey = lowerText(key)
            local normalizedValue = lowerText(value)
            for _, candidate in ipairs(candidates) do
                if normalizedKey == candidate or normalizedValue == candidate then
                    return true
                end
            end
        end
        return false
    end

    -- Resolve only bounded, already-persisted Hoomans metadata into DT market profiles.
    local function marketProfileForCommunity(community)
        if type(community) ~= "table" then return "default" end
        local factions = PNC and PNC.Factions or nil
        local faction = factions and type(factions.Get) == "function"
            and factions.Get(community.factionID) or nil
        local tags = faction and faction.tags or nil
        local archetype = lowerText(faction and faction.archetypeID)
        local mode = lowerText(community.mode)
        if hasProfileTag(tags, MILITARY_PROFILE_TAGS) or archetype == "military" then
            return "military"
        end
        if hasProfileTag(tags, FARM_PROFILE_TAGS)
            or archetype == "farm" or archetype == "agricultural" or mode == "farm"
        then
            return "farm"
        end
        if hasProfileTag(tags, INDUSTRIAL_PROFILE_TAGS) or archetype == "industrial" then
            return "industrial"
        end
        if hasProfileTag(tags, COMMERCIAL_PROFILE_TAGS)
            or archetype == "trader" or archetype == "commercial"
        then
            return "commercial"
        end
        if hasProfileTag(tags, REFUGEE_PROFILE_TAGS)
            or archetype == "refugee" or mode == "camped" or mode == "staging"
        then
            return "refugee"
        end
        return "default"
    end

    local function communityMemberCount(community)
        if type(community) ~= "table" then return 0 end
        if type(community.memberIds) == "table" and #community.memberIds > 0 then
            return #community.memberIds
        end
        if type(community.roster) == "table" and #community.roster > 0 then
            return #community.roster
        end
        local factions = PNC and PNC.Factions or nil
        local faction = community.factionID and factions and type(factions.Get) == "function"
            and factions.Get(community.factionID) or nil
        if type(faction) == "table" and type(faction.memberIDs) == "table" then
            local c = 0
            for _, present in pairs(faction.memberIDs) do
                if present == true then c = c + 1 end
            end
            if c > 0 then return c end
        end
        return math.max(0, math.floor(tonumber(community.population or community.residentCount) or 0))
    end

    -- Derive initial settlement wealth/treasury organically from real PH state
    -- without duplicating any PH fields into DT save data.
    local function seedOverridesForCommunity(community, profileID)
        if type(community) ~= "table" then return { profileID = profileID } end
        local profiles = DTCommon and DTCommon.MarketProfiles or nil
        local baseProf = profiles and type(profiles.Get) == "function" and profiles.Get(profileID) or nil
        local wealth = tonumber(baseProf and baseProf.wealth) or 0.50
        local mode = lowerText(community.mode)
        local pop = communityMemberCount(community)
        local sec = tonumber(community.security) or 20
        local res = type(community.resources) == "table" and community.resources or nil

        if mode == "camped" or mode == "staging" then
            wealth = math.min(wealth, 0.30)
        elseif mode == "settled" then
            if pop >= 9 and sec >= 35 then
                wealth = math.max(wealth, 0.68)
            elseif pop >= 6 then
                wealth = wealth + 0.06
            elseif pop > 0 and pop <= 3 then
                wealth = wealth - 0.08
            end
        end
        if res and (tonumber(res.food) or 40) < 12 then
            wealth = wealth - 0.06
        end
        wealth = math.max(0.18, math.min(0.88, wealth))
        local treasury = math.max(350, math.floor(wealth * 7500 + 0.5))
        return { profileID = profileID, wealth = wealth, treasury = treasury }
    end

    -- The canonical market identity is Project Hoomans' active community.id.
    function Settlement.SettlementIDForFaction(factionID)
        local communities = PNC and PNC.Communities or nil
        if not communities or type(communities.GetForFaction) ~= "function" then
            return nil, "settlement_identity_unavailable"
        end
        local values = communities.GetForFaction(factionID)
        for _, community in ipairs(type(values) == "table" and values or {}) do
            if type(community) == "table" and community.status == "active" and text(community.id) then
                return bounded(community.id), nil
            end
        end
        return nil, "settlement_not_found"
    end

    local function provisionMarket(community)
        local markets = DTCommon and DTCommon.SettlementMarket or nil
        if type(community) ~= "table" or not text(community.id) then
            return nil, "settlement_required"
        end
        if not markets or type(markets.GetOrCreate) ~= "function" then
            return nil, "settlement_market_unavailable"
        end
        local profileID = marketProfileForCommunity(community)
        local seedDef = seedOverridesForCommunity(community, profileID)
        local market, createdOrReason = markets.GetOrCreate(bounded(community.id), seedDef)
        if not market then return nil, createdOrReason end
        return market, createdOrReason
    end

    Settlement.MarketProfileForCommunity = marketProfileForCommunity
    Settlement.SeedOverridesForCommunity = seedOverridesForCommunity
    Settlement.ProvisionMarket = provisionMarket
    I.provisionMarket = provisionMarket

    -- Sync starvation / raid shocks from canonical PH community state into DT's settlement market.
    function Settlement.SyncCommunityPulse(communityID, now)
        local markets = DTCommon and DTCommon.SettlementMarket or nil
        if not markets or type(markets.ApplyCommunityGrowth) ~= "function" then
            return nil, "settlement_market_unavailable"
        end
        local community, reason = activeCommunity(communityID)
        if not community then return nil, reason end
        local market = provisionMarket(community)
        if not market then return nil, "market_provision_failed" end
        local at = tonumber(now) or worldAge()
        local starvingHrs = tonumber(community.starvationHours) or 0
        local raidAt = tonumber(community.lastRaidedAt) or 0
        local raidOutcome = tostring(community.lastRaidOutcome or "")
        local wealthDelta = 0
        local categories = {}
        local hasCatDelta = false

        if starvingHrs >= 12 then
            wealthDelta = wealthDelta - 0.03
            categories.Food = { supplyDelta = -0.10, demandDelta = 0.14 }
            categories.Liquid = { supplyDelta = -0.08, demandDelta = 0.12 }
            hasCatDelta = true
        end
        if raidAt > 0 and (at - raidAt) <= 24 and raidAt > (tonumber(market.lastUpdateAt) or 0) then
            if raidOutcome == "DECISIVE_RAID" then
                wealthDelta = wealthDelta - 0.08
                categories.Food = { supplyDelta = -0.15, demandDelta = 0.18 }
                categories.Medical = { supplyDelta = -0.12, demandDelta = 0.18 }
                categories.Weapon = { supplyDelta = -0.10, demandDelta = 0.15 }
                hasCatDelta = true
            elseif raidOutcome == "CONTESTED_SKIRMISH" or raidOutcome == "TRIBUTE" then
                wealthDelta = wealthDelta - 0.03
                categories.Medical = { supplyDelta = -0.06, demandDelta = 0.10 }
                hasCatDelta = true
            end
        end
        if wealthDelta == 0 and not hasCatDelta then
            return market, false
        end
        return markets.ApplyCommunityGrowth(community.id, {
            source = "community_pulse",
            wealthDelta = wealthDelta,
            treasuryDelta = wealthDelta < 0 and math.floor(wealthDelta * 2000) or 0,
            categories = categories,
            now = at,
        })
    end

    local function onScavengeCompleted(payload)
        if type(payload) ~= "table" then return false, "scavenge_payload_missing" end
        local result = type(payload.result) == "table" and payload.result or nil
        local yields = result and type(result.yields) == "table" and result.yields or nil
        local totalYield = tonumber(result and result.totalYield) or 0
        if not yields or totalYield <= 0 then return false, "empty_scavenge_yield" end

        local communityID = text(payload.communityID or payload.homeCommunityID)
        if not communityID and payload.groupId and PNC and PNC.AbstractGroups
            and type(PNC.AbstractGroups.Get) == "function"
        then
            local group = PNC.AbstractGroups.Get(payload.groupId)
            if type(group) == "table" then
                communityID = text(group.homeCommunityId or group.homeCommunityID)
                if not communityID and group.factionId then
                    communityID = Settlement.SettlementIDForFaction(group.factionId)
                end
            end
        end
        if not communityID then return false, "home_community_not_found" end

        local community = activeCommunity(communityID)
        if not community then return false, "settlement_not_found" end
        local markets = DTCommon and DTCommon.SettlementMarket or nil
        if not markets or type(markets.ApplyCommunityGrowth) ~= "function" then
            return false, "settlement_market_unavailable"
        end
        local market = provisionMarket(community)
        if not market then return false, "market_provision_failed" end

        local wGain = math.min(0.03, math.max(0.005, totalYield * 0.0012))
        local tGain = math.floor(math.min(350, totalYield * 12))
        return markets.ApplyCommunityGrowth(community.id, {
            source = "ph_scavenge",
            yields = yields,
            wealthDelta = wGain,
            treasuryDelta = tGain,
            now = worldAge(),
        })
    end

    Settlement.OnScavengeCompleted = onScavengeCompleted

    function Settlement.RegisterScavengeListener()
        local store = PNC and PNC.HoomansWorldView or nil
        if not store or type(store.RegisterListener) ~= "function" then
            return false, "hoomans_world_view_unavailable"
        end
        if Settlement.ScavengeListenerRegistered then return true end
        local ok = store.RegisterListener("ABSTRACT_SCAVENGE_COMPLETED", onScavengeCompleted)
        Settlement.ScavengeListenerRegistered = ok == true
        return ok == true
    end

    local function isPlayerOwnedSettlement(community)
        if type(community) ~= "table" then return false end
        if community.playerOwned == true or community.ownerType == "player" then
            return true
        end
        local factions = PNC and PNC.Factions or nil
        if factions and community.factionID then
            local faction = type(factions.Get) == "function"
                and factions.Get(community.factionID) or nil
            if type(factions.IsPlayerFaction) == "function" and faction
                and factions.IsPlayerFaction(faction) == true
            then
                return true
            end
            if type(faction) == "table" and (
                faction.isPlayerFaction == true
                or (type(faction.tags) == "table" and faction.tags.playerOwned == true)
            ) then
                return true
            end
        end
        return false
    end

    Settlement.IsPlayerOwnedSettlement = isPlayerOwnedSettlement
    I.isPlayerOwnedSettlement = isPlayerOwnedSettlement
end

return Module
