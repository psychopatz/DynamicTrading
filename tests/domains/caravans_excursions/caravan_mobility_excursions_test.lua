-- Consolidated DynamicTrading domain test suite: caravans_excursions/caravan_mobility_excursions (6 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("caravans_excursions.caravan_mobility_excursions", function()
    T.test("caravan_contract", function()
        -- uses shared kernel T
        local source = table.concat({
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Spec.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Finalize.lua"),
        }, "\n")
        T.contains(source, "MaterializeCoreGroup",
            "caravan delegates physical representation to Hoomans")
        T.contains(source, "TraderGeneration.GenerateForFaction",
            "caravan routes commercial requests through the shared facade")
        T.contains(source, "groupSize = GROUP_SIZE",
            "caravan requests a multi-NPC group")
        T.contains(source, "mobileControlMode = constants.MOBILE_CONTROL_STRATEGIC",
            "debug spawn preserves the requested site")
        T.contains(source, "caravan_processing",
            "caravan processing remains observable")
        T.contains(source, "caravan_ready",
            "caravan completion remains observable")
        T.contains(source, "memberSpecs",
            "caravan transports the shared authored member presets")
        T.contains(source, "GenerateCanonicalGroup",
            "caravan creates its canonical group through Core")
        T.falsy(string.find(source, "CreateCanonicalActors", 1, true),
            "caravan does not create a parallel actor roster")
        T.falsy(string.find(source, "GUARD_WEAPONS", 1, true),
            "provider does not retain a duplicate guard loadout")
        T.falsy(string.find(source, "PNC.API.SetLoadout", 1, true),
            "caravan does not replace the native appearance loadout")
        T.contains(source, "PendingSpawns[requestID] = state",
            "active transaction diagnostics retain the request identity")
        T.falsy(string.find(source, "ProcessPendingNow", 1, true),
            "fragile deferred queue processor is not reintroduced")
        T.falsy(string.find(source, "DebugProcessTraderQueue", 1, true),
            "obsolete debug queue command stays removed")

        local authoritySource = T.read(
            "ProjectHoomans", "server",
            "PNC/Conversation/PNC_ConversationAuthority.lua")
        T.contains(authoritySource, "function PNC.Conversation.Authority.ValidateLease",
            "Hoomans exposes the validated integration seam")
        local knowledgeAPI = T.read(
            "ProjectHoomans", "server",
            "PNC/Knowledge/PNC_NPCKnowledgeAPI.lua")
            .. T.read(
                "ProjectHoomans", "server",
                "PNC/Knowledge/NPCKnowledgeAPI/PNC_NPCKnowledgeAPI_Mutations.lua")
        T.contains(knowledgeAPI, "function API.DiscloseRelatedForPlayer",
            "Hoomans exposes the related identity disclosure API")

        local required = {
            "PNC/Conversation/PNC_ConversationHistory",
            "PsychopatzCore/Conversation/PsychopatzConversationTextCatalog",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Context",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_BuildContext",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Validation",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Category",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Recruit",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_SettlementAdmission",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_AmbientVisit",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Departure",
            "PNC/Conversation/ConversationAuthority/PNC_ConversationAuthority_Choice",
        }
        PNC = {
            Conversation = {
                Authority = {
                    Internal = {
                        ValidateLease = function(player, record, token)
                            return player, record, token
                        end,
                    },
                },
            },
        }
        for _, moduleName in ipairs(required) do
            package.preload[moduleName] = function() return true end
        end
        T.load(
            "ProjectHoomans", "server",
            "PNC/Conversation/PNC_ConversationAuthority.lua")
        local player, record, token =
            PNC.Conversation.Authority.ValidateLease("p", "r", "t")
        T.equal(player, "p", "public Hoomans lease wrapper forwards player")
        T.equal(record, "r", "public Hoomans lease wrapper forwards record")
        T.equal(token, "t", "public Hoomans lease wrapper forwards token")
    end)

    T.test("caravan_storage_and_mobility", function()
        -- Smoke test for optimized caravan travel scoring (DTCommon_CaravanStorage retired in Phase 4).
        local dtCommon = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTCommon/" .. T.runtime("DTCommon") .. "/media/lua/shared/?.lua"
        local dtLive = "/home/psychopatz/Zomboid/Workshop/DynamicTrading/Contents/mods/DTLive/" .. T.runtime("DTLive") .. "/media/lua/server/?.lua"
        package.path = dtCommon .. ";" .. dtLive .. ";" .. package.path

        local function assertEqual(actual, expected, msg)
            if actual ~= expected then
                error(string.format("%s: expected=%s actual=%s", msg, tostring(expected), tostring(actual)), 2)
            end
        end
        local function assertTruthy(v, msg)
            if not v then error(msg .. ": expected truthy", 2) end
        end

        DTCommon = DTCommon or {}
        -- Optimized DTLive_CommercialMobility travel scoring (distance decay, revisit cooldown, low-stock restock bias, cache)
        local listCalls = 0
        DTCommon.SettlementMarket = {
            Get = function()
                return { categories = { Food = { demand = 0.7, supply = 0.3 } } }
            end,
        }
        DTCommon.MarketEvents = {
            ListActive = function()
                listCalls = listCalls + 1
                return {}, { activeEventCount = 1 }
            end,
        }
        local Mobility = require "DTLive/DTLive_CommercialMobility"
        local faction = { id = "f1", mobile = { x = 0, y = 0, recentSettlements = { "town_recent" } } }
        local ctx = { at = 50, stockRatio = 0.2 }

        local scoreNearNPC = Mobility.OpportunityScore(faction, { communityID = "town_near", x = 100, y = 0, playerOwned = false }, ctx)
        local scoreFarNPC = Mobility.OpportunityScore(faction, { communityID = "town_far", x = 5000, y = 0, playerOwned = false }, ctx)
        local scoreRecentNPC = Mobility.OpportunityScore(faction, { communityID = "town_recent", x = 100, y = 0, playerOwned = false }, ctx)
        local scoreNearPlayer = Mobility.OpportunityScore(faction, { communityID = "player_base", x = 100, y = 0, playerOwned = true }, ctx)

        assertTruthy(scoreNearNPC > scoreFarNPC, "distance decay favors nearby settlements over distant ones")
        assertTruthy(scoreNearNPC > scoreRecentNPC, "revisit cooldown penalizes recently visited settlement")
        assertTruthy(scoreNearNPC > scoreNearPlayer, "low-stock caravan prefers non-player NPC settlement to restock")

        -- Cache hit on repeated score in same pump
        local callsBefore = listCalls
        Mobility.OpportunityScore(faction, { communityID = "town_near", x = 100, y = 0, playerOwned = false }, ctx)
        assertEqual(listCalls, callsBefore, "per-pump cache avoids redundant MarketEvents lookups")

        print("dt_caravan_storage_and_mobility_smoke: ok")
    end)

    T.test("group_journey_representation_handoff", function()
        -- uses shared kernel T
        T.addPackagePaths()

        DTCommon = {}
        local Providers = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderProviderRegistry.lua"
        )
        DTCommon.TraderProviders = Providers

        local traderID = "trader:group:handoff"
        local record = {
            ca = {
                actorID = "actor:group:leader",
                provider = "AbstractGroup",
                providerState = "abstract",
                returnProviderID = nil,
            },
        }
        DTCommon.TraderService = {
            GetRecord = function(id)
                return id == traderID and record or nil
            end,
            ForEach = function(callback)
                callback(traderID, record)
            end,
        }

        local materializePosition
        local rebasedPosition
        Providers.Register("AbstractGroup", {
            kind = "abstract",
            priority = 100,
            getPosition = function()
                return { x = 150, y = 200, z = 0 }
            end,
            rebaseMovement = function(_, _, options)
                rebasedPosition = options.position
                return {
                    id = "agroup:handoff",
                    journey = {
                        journeyID = "group_journey:handoff",
                        state = "en_route",
                    },
                }
            end,
        })

        Providers.Register("PhysicalFixture", {
            kind = "physical",
            priority = 200,
            materializeTraderPriority = 300,
            materializeTrader = function(_, options)
                materializePosition = options.position
                record.ca.provider = "PhysicalFixture"
                record.ca.providerState = "materialized"
                record.ca.returnProviderID = options.returnProviderID
                return { actorId = record.ca.actorID }, {
                    bodyID = "body:handoff",
                }
            end,
            dematerializeTrader = function(_, options)
                T.equal(
                    options.returnProviderID,
                    "AbstractGroup",
                    "return provider was not preserved"
                )
                record.ca.provider = "AbstractGroup"
                record.ca.providerState = "abstract"
                record.ca.returnProviderID = nil
                return { actorId = record.ca.actorID }, {
                    position = { x = 175, y = 210, z = 0 },
                }
            end,
        })

        local Runtime = T.load(
            "DTCommon",
            "server",
            "DTCommon/DTCommon_TraderRepresentationRuntime.lua"
        )

        local actor, result = Runtime.MaterializeTrader(
            traderID,
            { now = 5 }
        )
        T.truthy(actor, result)
        T.truthy(materializePosition,
            "source-provider position was not passed to materialization")
        T.equal(materializePosition.x, 150,
            "materialization did not use group projection X")
        T.equal(materializePosition.y, 200,
            "materialization did not use group projection Y")
        T.equal(
            record.ca.returnProviderID,
            "AbstractGroup",
            "materialization lost return provider"
        )

        local resumed, dematResult = Runtime.DematerializeTrader(
            traderID,
            { now = 6 }
        )
        T.truthy(resumed, dematResult)
        T.truthy(rebasedPosition,
            "return provider did not receive physical final position")
        T.equal(rebasedPosition.x, 175,
            "group rebase did not receive final body X")
        T.equal(rebasedPosition.y, 210,
            "group rebase did not receive final body Y")
        T.equal(record.ca.provider, "AbstractGroup",
            "provider did not return to abstract group")
    end)

    T.test("m10c_caravan_mobility", function()
        -- uses shared kernel T
        local caravanSource = table.concat({
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Spec.lua"),
            T.read("DTLive", "server", "DTLive/DTLive_CaravanService_Finalize.lua"),
        }, "\n")
        local lifecyclePath = T.repository
            .. "/Contents/mods/DTLive/" .. T.runtime("DTLive") .. "/media/lua/server/DTLive/"
            .. "DTLive_CaravanLifecycle.lua"
        local lifecycleFile = io.open(lifecyclePath, "r")
        T.falsy(lifecycleFile,
            "parallel DTLive caravan lifecycle file has been removed")
        if lifecycleFile then lifecycleFile:close() end
        local initSource = T.read(
            "DTLive", "server",
            "DTLive/00_DTLive_Server_Init.lua")
        local scorerSource = T.read(
            "DTLive", "server",
            "DTLive/DTLive_CommercialMobility.lua")

        T.contains(caravanSource,
            'mobilityIntent = state.mobilityIntent',
            "production caravans accept DTCommon-managed mobility ownership")
        T.contains(caravanSource,
            '"dynamic_trading_managed"',
            "production caravans default to the DT-managed mobility intent")
        T.falsy(string.find(caravanSource,
            "mobilityIntent = constants.MOBILE_MOBILITY_INTENT_COMMERCIAL",
            1, true),
            "production caravans must not re-enable Hoomans autonomous commercial routing")
        T.contains(caravanSource,
            "mobileControlMode = constants.MOBILE_CONTROL_STRATEGIC",
            "production caravans remain under strategic Hoomans control")
        T.falsy(string.find(caravanSource, "leader stays at the base", 1, true),
            "base-less caravan source has no hidden leader/base contract")
        T.falsy(string.find(initSource, "DTLive_CaravanLifecycle", 1, true),
            "server composition does not load a parallel caravan lifecycle")
        T.contains(initSource, "DTLive/DTLive_CommercialMobility",
            "production server composition loads the economic scorer")
        T.contains(scorerSource, "RegisterOpportunityScorer",
            "economic scorer uses the generic Hoomans registration seam")

        local registrations = {}
        local marketReads = 0
        PNC = {
            CommercialMobilityService = {
                RegisterOpportunityScorer = function(name, scorer)
                    registrations[#registrations + 1] = {
                        name = name,
                        scorer = scorer,
                    }
                    return true, "scorer_registered"
                end,
            },
            Factions = {
                Registry = {
                    byID = {
                        old_caravan = {
                            id = "old_caravan",
                            status = "active",
                            tags = { dynamicTrading = true },
                            mobile = { active = true },
                        },
                    },
                },
                UpdateMobileGroup = function(id, patch)
                    local faction = PNC.Factions.Registry.byID[id]
                    for key, value in pairs(patch or {}) do
                        faction.mobile[key] = value
                    end
                    return true, "updated"
                end,
            },
        }
        DTCommon = {
            SettlementMarket = {
                Get = function(id)
                    marketReads = marketReads + 1
                    T.equal(id, "community_market",
                        "scorer reads the candidate canonical community market")
                    return {
                        categories = {
                            Food = { supply = 0.2, demand = 0.9 },
                            Medical = { supply = 0.5, demand = 0.6 },
                        },
                    }
                end,
            },
            MarketEvents = {
                ListActive = function()
                    return {}, { activeEventCount = 1 }
                end,
            },
        }
        DTLive = {}
        T.load(
            "DTLive", "server",
            "DTLive/DTLive_CommercialMobility.lua")
        T.equal(DTLive.CommercialMobility.MigrateExistingCaravans(), 1,
            "existing DT caravans receive the intent lazily and idempotently")
        T.equal(PNC.Factions.Registry.byID.old_caravan.mobile.mobilityIntent,
            "dynamic_trading_managed",
            "lazy migration transfers route authority without recreating the caravan")

        T.equal(#registrations, 1,
            "production scorer registers exactly once")
        T.equal(registrations[1].name, "dynamic_trading",
            "scorer registration is bounded and named by its consumer")
        local score = registrations[1].scorer(
            { archetypeID = "trader" },
            { communityID = "community_market" },
            { at = 10 }
        )
        T.truthy(score > 0,
            "bounded market scarcity produces a positive commercial opportunity")
        T.truthy(score <= 25, "economic opportunity score is bounded")
        T.equal(marketReads, 1,
            "scorer performs one compact market read without registry scanning")
    end)

    T.test("m10d_resident_excursion", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.CannedBeans",
            [2] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.CannedBeans"] = 1,
            ["Base.Unrelated"] = 2,
        }

        local function cloneRow(row, quantity)
            return {
                [1] = row[1],
                [2] = quantity == nil and row[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRow(rows[index])
            end
            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local row = self.rows[cursor]
                    return row and cloneRow(row) or nil
                end
            end
            function store:count(fullType)
                local typeID = ID_BY_TYPE[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end
            function store:add(row)
                for index = 1, #self.rows do
                    if self.rows[index][1] == row[1] then
                        self.rows[index][2] = self.rows[index][2] + row[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRow(row)
                return true
            end
            return store
        end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local authority = true
        local currentTime = 10
        local modData = {}
        local genericHandlers = {}
        local legacyHandlers = {}
        local outboundRequest
        local returnRequest
        local exchangeCalls = 0
        local followOwned = false

        local communityHome = {
            id = "community_m10d_home",
            factionID = "faction_m10d_resident",
            name = "M10D Home",
            mode = "settled",
            status = "active",
            siteID = "site_m10d_home",
            home = { x = 10, y = 10, z = 0, radius = 12 },
            memberIDs = { npc_m10d_trader = true },
        }
        local communityMarket = {
            id = "community_m10d_market",
            factionID = "faction_m10d_market",
            name = "M10D Market",
            mode = "settled",
            status = "active",
            siteID = "site_m10d_market",
            home = { x = 110, y = 110, z = 0, radius = 12 },
            memberIDs = {},
        }
        local communityAltMarket = {
            id = "community_m10d_market_alt",
            factionID = "faction_m10d_market_alt",
            name = "M10D Market Alt",
            mode = "settled",
            status = "active",
            siteID = "site_m10d_market_alt",
            home = { x = 200, y = 200, z = 0, radius = 12 },
            memberIDs = {},
        }
        local residentFaction = {
            id = communityHome.factionID,
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            memberIDs = { npc_m10d_trader = true },
        }
        local marketFaction = {
            id = communityMarket.factionID,
            status = "active",
            archetypeID = "settler",
            memberIDs = {},
        }
        local traderNPC = {
            id = "npc_m10d_trader",
            alive = true,
            x = 10,
            y = 10,
            affiliation = {
                factionID = residentFaction.id,
                communityID = communityHome.id,
                role = "trader",
                rank = "member",
                membershipStatus = "member",
            },
            runtime = {},
        }
        local factions = {
            [residentFaction.id] = residentFaction,
            [marketFaction.id] = marketFaction,
        }

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local row = iterator()
                while row do
                    rows[#rows + 1] = cloneRow(row)
                    row = iterator()
                end
                return { rows = rows }
            end,
            deserialize = function(payload)
                return newStore(payload and payload.rows or {})
            end,
        }
        Inventory.createVirtualInventory = function() return newStore() end

        DTCommon = {
            MODDATA_KEY = "DTCommon.Traders",
            MARKET_MODDATA_KEY = "DTCommon.SettlementMarkets",
            EVENT_MODDATA_KEY = "DTCommon.MarketEvents",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {},
            DEFAULT_TRADER_NAME = "Settlement Trader",
            DEFAULT_TRADER_ROLE = "trader",
            DEFAULT_CARAVAN_ID = "debug_caravan",
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() end,
        }
        MarketSense = {
            GetAllKnownItems = function()
                return {
                    ["Base.CannedBeans"] = {
                        fullType = "Base.CannedBeans",
                        category = "Food",
                        availability = { status = "obtainable" },
                    },
                }
            end,
            GetTags = function(fullType)
                return fullType == "Base.CannedBeans"
                    and { category = "Food", tags = { "food" } } or nil
            end,
            GetItemAvailability = function()
                return { status = "obtainable" }
            end,
            GetPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        }

        PNC = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                ID_MAX_LENGTH = 192,
                TAG_VALUE_MAX_LENGTH = 192,
                EXCURSION_SCHEMA_VERSION = 1,
                EXCURSION_STATE_AT_HOME = "AT_HOME",
                EXCURSION_STATE_PREPARING = "PREPARING",
                EXCURSION_STATE_OUTBOUND = "OUTBOUND",
                EXCURSION_STATE_VISITING = "VISITING",
                EXCURSION_STATE_RETURNING_HOME = "RETURNING_HOME",
                EXCURSION_STATE_FAILED = "FAILED",
                EXCURSION_STATES = {
                    AT_HOME = true,
                    PREPARING = true,
                    OUTBOUND = true,
                    VISITING = true,
                    RETURNING_HOME = true,
                    FAILED = true,
                },
                EXCURSION_MAX_PARTICIPANTS = 24,
                EXCURSION_MAX_ITINERARY = 16,
                EXCURSION_MAX_PURPOSE_LENGTH = 96,
                EXCURSION_MAX_REASON_LENGTH = 128,
                EXCURSION_MAX_INTENT_LENGTH = 96,
                MOBILE_SETTLEMENT_VISIT_INTENT_GENERAL = "general",
                MOBILE_SETTLEMENT_VISIT_INTENT_COMMERCIAL = "commercial",
                MOBILE_SETTLEMENT_VISIT_INTENT_MAX_LENGTH = 96,
            },
            FactionTypes = {},
        }
        PNC.FactionTypes.Internal = {}
        PNC.FactionTypes.IsValidNPCID = function(value)
            return type(value) == "string" and value ~= ""
        end
        PNC.FactionTypes.Internal.NormalizeTargetPoint = function(value)
            if type(value) ~= "table" or tonumber(value.x) == nil
                or tonumber(value.y) == nil
            then
                return nil
            end
            local output = copy(value)
            output.kind = output.kind or "location"
            output.x = tonumber(output.x)
            output.y = tonumber(output.y)
            output.z = tonumber(output.z) or 0
            output.locationID = output.locationID or output.communityID
            return output
        end
        PNC.FactionTypes.Internal.NormalizeExcursion = function(value)
            if type(value) ~= "table" then return nil end
            local output = copy(value)
            output.schemaVersion = 1
            output.state = output.state or "AT_HOME"
            output.purpose = output.purpose or "general"
            output.visitIntent = output.visitIntent or output.intent or "general"
            output.participants = output.participants or {}
            output.itinerary = output.itinerary or {}
            output.currentLeg = tonumber(output.currentLeg) or 0
            output.destination = output.destination
                and PNC.FactionTypes.Internal.NormalizeTargetPoint(output.destination)
                or nil
            output.createdAt = tonumber(output.createdAt) or 0
            output.stateAt = tonumber(output.stateAt) or 0
            output.preparedAt = tonumber(output.preparedAt) or 0
            output.departedAt = tonumber(output.departedAt) or 0
            output.visitedAt = tonumber(output.visitedAt) or 0
            output.returnStartedAt = tonumber(output.returnStartedAt) or 0
            output.expectedReturnAt = tonumber(output.expectedReturnAt) or 0
            output.completedAt = tonumber(output.completedAt) or 0
            output.revision = tonumber(output.revision) or 0
            return output
        end

        PNC.Factions = {
            Registry = { byID = factions },
            EnsureLoaded = function() end,
            Get = function(id) return factions[id] end,
            IsMember = function(factionID, npcID)
                return factions[factionID]
                    and factions[factionID].memberIDs[npcID] == true
            end,
            GetMembers = function(id)
                if id ~= residentFaction.id then return {} end
                return { { npcID = traderNPC.id, affiliation = traderNPC.affiliation } }
            end,
            GetRelation = function() return nil end,
            IsMobileGroup = function() return false end,
            Internal = {
                registryRecord = function(id) return factions[id] end,
                touchFaction = function(record)
                    record.revision = (tonumber(record.revision) or 0) + 1
                end,
                touchRegistry = function() end,
            },
        }
        PNC.Communities = {
            Get = function(id)
                if id == communityHome.id then return communityHome end
                if id == communityMarket.id then return communityMarket end
                if id == communityAltMarket.id then return communityAltMarket end
                return nil
            end,
            GetForFaction = function(id)
                return id == residentFaction.id and { communityHome } or {}
            end,
        }
        PNC.Registry = {
            Get = function(id)
                return tostring(id) == traderNPC.id and traderNPC or nil
            end,
        }
        PNC.SettlementTraderStaffing = {
            TraderMember = function(id)
                return id == residentFaction.id and traderNPC.id or nil
            end,
        }
        PNC.MobileSettlementVisitService = {
            IsSettlementVisitEligible = function(_, target)
                return target and target.communityID == communityMarket.id,
                    target and target.communityID == communityMarket.id
                        and "eligible" or "target_not_eligible"
            end,
            RegisterArrivalListener = function() return true end,
        }
        PNC.CommercialMobilityService = {
            SelectDestination = function(_, _, options)
                return {
                    kind = "settlement",
                    communityID = communityMarket.id,
                    locationID = "location_m10d_market",
                    siteID = communityMarket.siteID,
                    x = communityMarket.home.x,
                    y = communityMarket.home.y,
                    z = communityMarket.home.z,
                    score = 8,
                    options = options,
                }, "bounded_test_opportunity"
            end,
        }
        PNC.Travel = {
            Arrivals = {
                StrictActionTypes = {},
                RegisterHandler = function(id, handler)
                    genericHandlers[id] = handler
                    return true
                end,
            },
            Service = {
                IsFollowOwned = function() return followOwned end,
            },
        }
        PNC.API = {
            Travel = {
                RegisterArrivalHandler = function(id, handler)
                    legacyHandlers[id] = handler
                    return true
                end,
                Start = function(npcID, request)
                    traderNPC.travel = {
                        state = "planned",
                        request = copy(request),
                    }
                    if request.arrivalAction
                        and request.arrivalAction.type == "community_excursion_settlement"
                    then
                        outboundRequest = copy(request)
                    elseif request.arrivalAction
                        and request.arrivalAction.type == "community_excursion_home"
                    then
                        returnRequest = copy(request)
                    end
                    return {
                        journeyId = "journey_m10d_" .. tostring(npcID),
                        destination = copy(request.destination),
                        arrivalAction = copy(request.arrivalAction),
                        arrivedWorldHour = currentTime,
                    }, "travel_started"
                end,
            },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return currentTime end }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. moduleName)
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketProfileRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketProfiles/CoreProfiles"] = nil
        DTCommon.MarketProfiles = require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        DTCommon.TraderSupport = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.CoreActorPolicy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSenseGateway = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketPricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected dependency while loading stock: " .. moduleName)
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            return typeID and { [1] = typeID, [2] = quantity } or nil
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. moduleName)
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "PsychopatzCore/Economy/PsychopatzCurrency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected dependency while loading service: " .. moduleName)
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire
        DTCommon.SettlementExchange = {
            Execute = function(traderID, settlementID)
                local exchangeRecord = DTCommon.TraderService.GetRecord(traderID)
                exchangeCalls = exchangeCalls + 1
                exchangeRecord.v = (tonumber(exchangeRecord.v) or 0) + 1
                return {
                    traderID = traderID,
                    settlementID = settlementID,
                    bounded = true,
                }, "exchange"
            end,
        }

        DTCommon.SettlementDirectory = {
            List = function()
                return {
                    {
                        settlementID = communityHome.id,
                        name = communityHome.name or communityHome.id,
                        position = copy(communityHome.home),
                        provider = "DTLive",
                        enabled = true,
                    },
                    {
                        settlementID = communityMarket.id,
                        name = communityMarket.name or communityMarket.id,
                        position = copy(communityMarket.home),
                        provider = "DTLive",
                        enabled = true,
                    },
                    {
                        settlementID = communityAltMarket.id,
                        name = communityAltMarket.name or communityAltMarket.id,
                        position = copy(communityAltMarket.home),
                        provider = "DTLive",
                        enabled = true,
                    },
                }
            end,
            Get = function(id)
                for _, item in ipairs(DTCommon.SettlementDirectory.List()) do
                    if item.settlementID == id then return item end
                end
                return nil, "settlement_not_found"
            end,
        }

        -- A real Hoomans generic excursion service owns the policy pump and both
        -- arrival handlers. The market visit itself is the only DT economic seam.
        local Excursions = loadSource(
            "ProjectHoomans", "server",
            "PNC/Communities/PNC_CommunityExcursionService.lua")
        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        DTCommon.TraderProviders.Register("DTLive", {
            priority = 200,
            canTravelTo = function(_, _, settlement)
                return settlement
                    and settlement.provider == "DTLive"
                    and settlement.settlementID ~= communityHome.id
            end,
            scoreDestination = function(_, _, settlement)
                return settlement and settlement.settlementID == communityMarket.id
                    and 8 or 0
            end,
        })
        DTLive.TraderWorldProvider = {
            ResolveSettlementTarget = function(_, settlementID)
                if settlementID == communityMarket.id then
                    return {
                        kind = "settlement",
                        communityID = communityMarket.id,
                        locationID = "location_m10d_market",
                        siteID = communityMarket.siteID,
                        x = communityMarket.home.x,
                        y = communityMarket.home.y,
                        z = communityMarket.home.z,
                        score = 8,
                    }
                end
                if settlementID == communityAltMarket.id then
                    return {
                        kind = "settlement",
                        communityID = communityAltMarket.id,
                        locationID = "location_m10d_alt",
                        siteID = communityAltMarket.siteID,
                        x = communityAltMarket.home.x,
                        y = communityAltMarket.home.y,
                        z = communityAltMarket.home.z,
                        score = 0,
                    }
                end
                return nil, "settlement_target_unreachable"
            end,
        }
        loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementTrader.lua")
        local Resident = loadSource(
            "DTLive", "server", "DTLive/DTLive_ResidentExcursion.lua")
        T.truthy(Resident.Registered, "resident policy registers with Hoomans")
        T.truthy(genericHandlers.community_excursion_settlement,
            "Hoomans owns the resident settlement arrival handler")
        T.truthy(genericHandlers.community_excursion_home,
            "Hoomans owns the exact-home arrival handler")

        T.falsy(residentFaction.mobile,
            "resident faction starts without mobile conversion")
        local bound, boundReason = Settlement.EnsureTraderForFaction(
            residentFaction.id)
        T.truthy(bound, boundReason)
        local traderID = Settlement.TraderIDFor(residentFaction.id)
        local record = DTCommon.TraderService.GetRecord(traderID)
        T.truthy(record, "resident trader is bound by normal staffing")
        local stock = DTCommon.Storage.LoadInventory(record)
        T.truthy(stock:add({ [1] = 1, [2] = 2 }), "seed exact merchant stock")
        T.truthy(stock:add({ [1] = 2, [2] = 3 }), "seed unrelated merchant stock")
        T.truthy(DTCommon.Storage.SaveInventory(record, stock),
            "persist exact merchant stock")
        local startingVersion = record.v
        local startingBudget = record.b
        local startingBeans = stock:count("Base.CannedBeans")
        local startingUnrelated = stock:count("Base.Unrelated")

        -- The production policy pump, rather than a DT travel helper, starts the
        -- purposeful excursion.
        local started = Excursions.PumpPolicies(currentTime, 2)
        T.equal(started, 1, "resident policy starts one bounded excursion")
        local prepared = Excursions.Get(residentFaction.id)
        T.equal(prepared.state, "OUTBOUND", "policy reaches outbound through Hoomans")
        T.equal(prepared.purpose, "commercial_run", "purpose is generic commercial data")
        T.equal(prepared.visitIntent, "commercial", "visit intent is extensible data")
        T.equal(prepared.publicReason, "trading run", "public reason is social metadata")
        T.falsy(residentFaction.mobile, "resident faction remains non-mobile")
        T.equal(traderNPC.affiliation.factionID, residentFaction.id,
            "resident stays in original faction on departure")
        T.equal(traderNPC.affiliation.communityID, communityHome.id,
            "resident stays in original community on departure")
        T.equal(record.ca.homeSettlementID, communityHome.id,
            "home identity remains exact")
        T.falsy(record.ca.currentSettlementID,
            "away resident has no fabricated current market context")
        T.equal(record.ca.lastVisitAt, 0,
            "departure does not fabricate a commercial visit")
        T.equal(record.v, startingVersion, "departure does not change stock version")
        T.equal(record.b, startingBudget, "departure does not change budget")
        T.equal(record.s, DTCommon.STATUS_AWAY,
            "resident is unavailable at home while outbound")
        T.truthy(outboundRequest, "generic Hoomans travel request was started")
        T.equal(outboundRequest.arrivalAction.intent, "commercial",
            "generic arrival carries the commercial intent")
        T.equal(outboundRequest.arrivalAction.destinationCommunityID,
            communityMarket.id, "outbound target is bounded by Hoomans")
        residentFaction.excursion = copy(residentFaction.excursion)
        T.equal(Excursions.ReconcileAll(currentTime, 2), 1,
            "save/reload reconciliation sees the outbound resident excursion")
        T.equal(Excursions.Get(residentFaction.id).state, "OUTBOUND",
            "outbound reload does not duplicate active travel")

        -- Complete the normal Hoomans-owned arrival lifecycle. Clearing the durable
        -- journey mirrors the travel service's arrival finalization.
        traderNPC.travel = nil
        local arrivalHandler = genericHandlers.community_excursion_settlement
        local arrived, arrivalReason = arrivalHandler(
            traderNPC,
            {
                destination = copy(outboundRequest.destination),
                arrivedWorldHour = currentTime + 12,
            },
            copy(outboundRequest.arrivalAction)
        )
        T.truthy(arrived, arrivalReason)
        local visiting = Excursions.Get(residentFaction.id)
        T.equal(visiting.state, "VISITING", "arrival enters temporary visit state")
        T.equal(record.ca.lastSettlementID, communityMarket.id,
            "one commercial arrival records the actual destination")
        T.equal(record.ca.visitCount, 1,
            "one commercial arrival records exactly one DT visit")
        T.equal(exchangeCalls, 1,
            "one commercial arrival triggers exactly one DT exchange")
        T.equal(record.v, startingVersion + 1,
            "the one exchange advances the merchant version once")
        T.equal(record.s, DTCommon.STATUS_AWAY,
            "resident remains unavailable while visiting")
        T.equal(record.ca.homeSettlementID, communityHome.id,
            "commercial visit does not replace exact home identity")
        residentFaction.excursion = copy(residentFaction.excursion)
        T.equal(Excursions.Get(residentFaction.id).state, "VISITING",
            "save/reload preserves the visiting resident phase")
        local afterVisitStock = DTCommon.Storage.LoadInventory(record)
        T.equal(afterVisitStock:count("Base.CannedBeans"), startingBeans,
            "exchange keeps exact seeded stock in this bounded fixture")
        T.equal(afterVisitStock:count("Base.Unrelated"), startingUnrelated,
            "exchange keeps unrelated exact stock")

        -- Replaying the same authoritative arrival action is idempotent.
        local duplicate, duplicateReason = arrivalHandler(
            traderNPC,
            {
                destination = copy(outboundRequest.destination),
                arrivedWorldHour = currentTime + 12,
            },
            copy(outboundRequest.arrivalAction)
        )
        T.truthy(duplicate, duplicateReason)
        T.equal(exchangeCalls, 1, "duplicate arrival does not exchange twice")
        T.equal(record.ca.visitCount, 1, "duplicate arrival does not increment visits")

        -- Reconciliation starts the exact-home leg from persisted VISITING state.
        currentTime = currentTime + 24
        local reconciled = Excursions.ReconcileAll(currentTime, 1)
        T.equal(reconciled, 1, "reconciliation processes the persisted excursion")
        local returning = Excursions.Get(residentFaction.id)
        T.equal(returning.state, "RETURNING_HOME", "expiry starts exact-home return")
        T.falsy(returning.destination, "returning state has no fuzzy destination")
        T.truthy(returnRequest, "Hoomans starts the return travel")
        T.equal(returnRequest.arrivalAction.destinationCommunityID,
            communityHome.id, "return action targets the exact original community")
        residentFaction.excursion = copy(residentFaction.excursion)
        T.equal(Excursions.ReconcileAll(currentTime, 2), 1,
            "save/reload reconciliation sees the returning resident excursion")
        T.equal(Excursions.Get(residentFaction.id).state, "RETURNING_HOME",
            "returning reload does not choose an alternate settlement")
        T.equal(record.s, DTCommon.STATUS_AWAY,
            "resident remains unavailable during return")

        traderNPC.travel = nil
        local returned, returnReason = genericHandlers.community_excursion_home(
            traderNPC,
            {
                destination = copy(returnRequest.destination),
                arrivedWorldHour = currentTime + 1,
            },
            copy(returnRequest.arrivalAction)
        )
        T.truthy(returned, returnReason)
        local homeAgain = Excursions.Get(residentFaction.id)
        T.equal(homeAgain.state, "AT_HOME", "exact-home arrival restores home state")
        T.equal(record.ca.currentSettlementID, communityHome.id,
            "home context is restored after return")
        T.equal(record.ca.homeSettlementID, communityHome.id,
            "home identity remains exact after return")
        T.equal(record.ca.lastSettlementID, communityMarket.id,
            "last commercial visit remains distinct from home")
        T.equal(record.ca.visitCount, 1, "return does not count as a market visit")
        T.equal(record.s, DTCommon.STATUS_READY,
            "home availability is restored after return")
        T.equal(DTCommon.Storage.LoadInventory(record):count("Base.CannedBeans"),
            startingBeans, "returned stock keeps the seeded food row")
        T.equal(DTCommon.Storage.LoadInventory(record):count("Base.Unrelated"),
            startingUnrelated, "returned stock keeps the seeded unrelated row")

        -- Hoomans' guard is consulted before policy creation: Follow Player prevents
        -- a new departure after the commercial cooldown has elapsed.
        local cooldownStart = Excursions.PumpPolicies(currentTime + 1, 2)
        T.equal(cooldownStart, 0,
            "resident cooldown prevents an immediate repeat departure")
        T.equal(Excursions.Get(residentFaction.id).state, "AT_HOME",
            "cooldown does not leave a PREPARING ghost")
        followOwned = true
        currentTime = currentTime + 60
        local blockedStart = Excursions.PumpPolicies(currentTime, 2)
        T.equal(blockedStart, 0, "Follow Player blocks resident policy departure")
        T.equal(Excursions.Get(residentFaction.id).state, "AT_HOME",
            "blocked policy does not leave a PREPARING ghost")
        followOwned = false
        traderNPC.orderSpec = { kind = "work" }
        local protectedStart = Excursions.PumpPolicies(currentTime + 1, 2)
        T.equal(protectedStart, 0,
            "protected work blocks resident policy departure")
        T.equal(Excursions.Get(residentFaction.id).state, "AT_HOME",
            "protected work does not leave a PREPARING ghost")
        traderNPC.orderSpec = nil

        -- =========================================================================
        -- P20A: FAILED Excursion Semantics and Lifecycle Regressions
        -- =========================================================================

        local targetMarket = {
            kind = "settlement",
            locationID = "location_m10d_market",
            communityID = communityMarket.id,
            siteID = communityMarket.siteID,
            x = communityMarket.home.x,
            y = communityMarket.home.y,
            z = communityMarket.home.z,
        }
        local targetAltMarket = {
            kind = "settlement",
            locationID = "location_m10d_market_alt",
            communityID = communityAltMarket.id,
            siteID = communityAltMarket.siteID,
            x = communityAltMarket.home.x,
            y = communityAltMarket.home.y,
            z = communityAltMarket.home.z,
        }

        -- Case 1: FAILED before departure (PREPARING -> FAILED)
        local prepOK = Excursions.SetPhase(residentFaction.id, "PREPARING", {
            destination = copy(targetMarket),
        }, currentTime)
        T.truthy(prepOK, "transition to PREPARING succeeds")
        T.equal(record.ca.currentSettlementID, communityHome.id, "preparing current is home")
        T.equal(record.ca.originSettlementID, communityHome.id, "preparing origin is home")
        T.equal(record.ca.destinationSettlementID, communityMarket.id, "preparing destination is set")

        local failBeforeDepartOK = Excursions.Fail(residentFaction.id, "road_blocked_early", currentTime)
        T.truthy(failBeforeDepartOK, "fail before departure succeeds")
        local excFail1 = Excursions.Get(residentFaction.id)
        T.equal(excFail1.state, "FAILED", "excursion is FAILED")
        T.equal(excFail1.departedAt, 0, "excursion did not depart")
        T.equal(excFail1.completedAt, 0, "excursion did not complete")
        T.equal(record.ca.currentSettlementID, communityHome.id, "failure before departure keeps trader home")
        T.equal(record.ca.originSettlementID, communityHome.id, "failure before departure keeps origin home")
        T.falsy(record.ca.destinationSettlementID, "failure before departure clears destination")
        T.equal(record.ca.homeSettlementID, communityHome.id, "home identity preserved")
        T.equal(record.s, DTCommon.STATUS_READY, "trader remains available at home after pre-departure failure")

        -- Case 2: FAILED after departure (OUTBOUND -> FAILED with departedAt > 0, completedAt = 0)
        local prep2OK = Excursions.SetPhase(residentFaction.id, "PREPARING", {
            destination = copy(targetMarket),
        }, currentTime)
        T.truthy(prep2OK, "transition to PREPARING succeeds")
        local outOK = Excursions.StartOutbound(residentFaction.id, copy(targetMarket), currentTime + 2, currentTime + 14)
        T.truthy(outOK, "transition to OUTBOUND succeeds")
        T.falsy(record.ca.currentSettlementID, "outbound trader has no current settlement")
        T.equal(record.ca.destinationSettlementID, communityMarket.id, "outbound destination is set")
        T.equal(record.ca.originSettlementID, communityHome.id, "outbound origin is home")
        T.equal(record.s, DTCommon.STATUS_AWAY, "outbound trader is away")

        local failAfterDepartOK = Excursions.Fail(residentFaction.id, "ambush_on_road", currentTime + 4)
        T.truthy(failAfterDepartOK, "fail after departure succeeds")
        local excFail2 = Excursions.Get(residentFaction.id)
        T.equal(excFail2.state, "FAILED", "excursion is FAILED")
        T.truthy(excFail2.departedAt > 0, "departedAt > 0 verified")
        T.equal(excFail2.completedAt, 0, "completedAt == 0 verified")
        -- Mandatory assertion: trader is NOT fabricated as home!
        T.falsy(record.ca.currentSettlementID, "FAILED after departure must NOT fabricate current settlement as home")
        T.falsy(record.ca.destinationSettlementID, "stale destination cleared after departure failure")
        T.equal(record.ca.originSettlementID, communityHome.id, "origin remains home community")
        T.equal(record.s, DTCommon.STATUS_AWAY, "failed away trader is NOT available at home")

        -- Direct production-handler reproduction of fifth-audit defect:
        -- Explicit payload with departedAt = 12, completedAt = 0 must not fabricate home
        record.ca.currentSettlementID = nil
        record.ca.originSettlementID = communityHome.id
        record.ca.destinationSettlementID = communityMarket.id
        record.s = DTCommon.STATUS_AWAY

        local directResult, directReason = Resident.OnExcursion({
            factionID = residentFaction.id,
            purpose = "commercial_run",
            state = "FAILED",
            homeCommunityID = communityHome.id,
            departedAt = 12,
            completedAt = 0,
        })
        T.truthy(directResult, directReason)
        T.falsy(record.ca.currentSettlementID, "audit reproduction: departedAt=12, completedAt=0 does not set current to home")
        T.falsy(record.ca.destinationSettlementID, "audit reproduction: destination is cleared")
        T.equal(record.s, DTCommon.STATUS_AWAY, "audit reproduction: availability remains away")

        -- Case 3: FAILED while visiting (VISITING -> FAILED)
        local prep3OK = Excursions.SetPhase(residentFaction.id, "PREPARING", {
            destination = copy(targetMarket),
        }, currentTime)
        T.truthy(prep3OK)
        Excursions.StartOutbound(residentFaction.id, copy(targetMarket), currentTime + 6, currentTime + 18)
        Excursions.StartVisiting(residentFaction.id, currentTime + 8, {
            destination = copy(targetMarket),
        })
        T.equal(record.ca.currentSettlementID, communityMarket.id, "visiting sets current to market")
        T.equal(record.s, DTCommon.STATUS_AWAY, "visiting is away")

        local failVisitingOK = Excursions.Fail(residentFaction.id, "market_emergency", currentTime + 10)
        T.truthy(failVisitingOK)
        local excFail3 = Excursions.Get(residentFaction.id)
        T.equal(excFail3.state, "FAILED")
        T.truthy(excFail3.visitedAt > 0, "visitedAt > 0")
        T.equal(excFail3.completedAt, 0, "completedAt == 0")
        T.equal(record.ca.currentSettlementID, communityMarket.id, "FAILED while visiting reflects last authoritative location")
        T.falsy(record.ca.destinationSettlementID, "FAILED while visiting clears destination")
        T.equal(record.s, DTCommon.STATUS_AWAY, "trader failed while visiting is not available at home")

        -- Case 4: FAILED while returning home (RETURNING_HOME -> FAILED before exact-home completion)
        local retryForRetOK = Excursions.Retry(residentFaction.id, currentTime + 11, {
            destination = copy(targetMarket),
        })
        T.truthy(retryForRetOK)
        Excursions.StartOutbound(residentFaction.id, copy(targetMarket), currentTime + 12, currentTime + 24)
        Excursions.StartVisiting(residentFaction.id, currentTime + 14, {
            destination = copy(targetMarket),
        })
        local retOK = Excursions.StartReturningHome(residentFaction.id, currentTime + 16)
        T.truthy(retOK)
        T.falsy(record.ca.currentSettlementID, "returning trader is en route (not home)")
        T.equal(record.ca.originSettlementID, communityMarket.id, "returning origin is visited community")
        T.equal(record.ca.destinationSettlementID, communityHome.id, "returning destination is home")
        T.equal(record.s, DTCommon.STATUS_AWAY, "returning trader is away")

        local failReturningOK = Excursions.Fail(residentFaction.id, "breakdown_on_return", currentTime + 18)
        T.truthy(failReturningOK)
        local excFail4 = Excursions.Get(residentFaction.id)
        T.equal(excFail4.state, "FAILED")
        T.truthy(excFail4.returnStartedAt > 0, "returnStartedAt > 0")
        T.equal(excFail4.completedAt, 0, "completedAt == 0")
        T.falsy(record.ca.currentSettlementID, "FAILED while returning does NOT mark home")
        T.equal(record.ca.originSettlementID, communityMarket.id, "origin remains visited community")
        T.falsy(record.ca.destinationSettlementID, "stale return destination cleared on failure")
        T.equal(record.s, DTCommon.STATUS_AWAY, "failed returning trader is NOT available at home")

        -- Case 5: Retry after FAILED (FAILED -> new PREPARING)
        local retryOK, retryReason = Excursions.Retry(residentFaction.id, currentTime + 20, {
            destination = copy(targetAltMarket),
        })
        T.truthy(retryOK, retryReason)
        local excRetry = Excursions.Get(residentFaction.id)
        T.equal(excRetry.state, "PREPARING", "excursion retried into PREPARING")
        T.equal(record.ca.currentSettlementID, communityHome.id, "retry PREPARING resets current to home")
        T.equal(record.ca.originSettlementID, communityHome.id, "retry PREPARING resets origin to home")
        T.equal(record.ca.destinationSettlementID, communityAltMarket.id, "new trip gets fresh destination")
        T.truthy(record.ca.destinationSettlementID ~= communityMarket.id, "previous failed destination does not leak")

        -- Case 6: Happy path regression after retry (PREPARING -> OUTBOUND -> VISITING -> RETURNING_HOME -> AT_HOME)
        local happyOut = Excursions.StartOutbound(residentFaction.id, copy(targetAltMarket), currentTime + 22, currentTime + 34)
        T.truthy(happyOut)
        T.falsy(record.ca.currentSettlementID, "happy path outbound current is nil")
        T.equal(record.ca.destinationSettlementID, communityAltMarket.id, "happy path outbound destination")

        local happyVisit = Excursions.StartVisiting(residentFaction.id, currentTime + 24, {
            destination = copy(targetAltMarket),
        })
        T.truthy(happyVisit)
        T.equal(record.ca.currentSettlementID, communityAltMarket.id, "happy path visiting current is alt market")

        local happyRet = Excursions.StartReturningHome(residentFaction.id, currentTime + 26)
        T.truthy(happyRet)
        T.falsy(record.ca.currentSettlementID, "happy path returning current is nil")
        T.equal(record.ca.originSettlementID, communityAltMarket.id, "happy path returning origin is alt market")

        local happyHome = Excursions.SetPhase(residentFaction.id, "AT_HOME", nil, currentTime + 28)
        T.truthy(happyHome)
        local excHappy = Excursions.Get(residentFaction.id)
        T.equal(excHappy.state, "AT_HOME", "excursion is AT_HOME")
        T.truthy(excHappy.completedAt > 0, "completedAt > 0 on home arrival")
        T.equal(record.ca.currentSettlementID, communityHome.id, "home context restored after happy path return")
        T.falsy(record.ca.destinationSettlementID, "destination cleared on home arrival")
        T.equal(record.s, DTCommon.STATUS_READY, "availability restored on home arrival")
    end)

    T.test("m10f_caravan_flagship", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.CannedBeans",
            [2] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.CannedBeans"] = 1,
            ["Base.Unrelated"] = 2,
        }

        local function cloneRow(row, quantity)
            return {
                [1] = row[1],
                [2] = quantity == nil and row[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRow(rows[index])
            end
            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local row = self.rows[cursor]
                    return row and cloneRow(row) or nil
                end
            end
            function store:count(fullType)
                local typeID = ID_BY_TYPE[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end
            function store:add(row)
                for index = 1, #self.rows do
                    if self.rows[index][1] == row[1] then
                        self.rows[index][2] = self.rows[index][2] + row[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRow(row)
                return true
            end
            return store
        end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

        local authority = true
        local currentTime = 10
        local modData = {}
        local locations = {}
        local communities = {}
        local factions = {}
        local registry = {}
        local group
        local traversalStarts = 0
        local exchangeCalls = 0
        local arrivalRevisions = {}

        local function addCommunity(id, factionID, x, y, tags)
            communities[id] = {
                id = id,
                factionID = factionID,
                status = "active",
                mode = "settled",
                siteID = "site_" .. id,
                home = { x = x, y = y, z = 0, radius = 12 },
                tags = tags,
            }
            factions[factionID] = {
                id = factionID,
                status = "active",
                archetypeID = "settler",
                memberIDs = {},
            }
        end

        addCommunity("community_m10f_a", "faction_m10f_a", 100, 100)
        addCommunity("community_m10f_b", "faction_m10f_b", 200, 200)
        addCommunity("community_m10f_c", "faction_m10f_c", 300, 300)
        addCommunity("community_m10f_hostile", "faction_m10f_hostile", 50, 50)

        local caravanFaction = {
            id = "faction_m10f_caravan",
            status = "active",
            archetypeID = "trader",
            tags = { dynamicTrading = true, mobileGroup = true },
            memberIDs = { npc_m10f_caravan = true },
            playerMemberKeys = {},
            mobile = {
                active = true,
                pathMode = "random",
                controlMode = "strategic",
                mobilityIntent = "commercial",
                activity = "street_roaming",
                site = {
                    id = "site_m10f_origin",
                    home = { x = 0, y = 0, z = 0, radius = 12 },
                },
                settlementHistory = {},
            },
        }
        factions[caravanFaction.id] = caravanFaction
        local caravanNPC = {
            id = "npc_m10f_caravan",
            alive = true,
            x = 0,
            y = 0,
            affiliation = {
                factionID = caravanFaction.id,
                role = "trader",
                membershipStatus = "member",
            },
        }
        registry[caravanNPC.id] = caravanNPC

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local row = iterator()
                while row do
                    rows[#rows + 1] = cloneRow(row)
                    row = iterator()
                end
                return { rows = rows }
            end,
            deserialize = function(payload)
                return newStore(payload and payload.rows or {})
            end,
        }
        Inventory.createVirtualInventory = function() return newStore() end

        DTCommon = {
            MODDATA_KEY = "DTCommon.Traders",
            MARKET_MODDATA_KEY = "DTCommon.SettlementMarkets",
            EVENT_MODDATA_KEY = "DTCommon.MarketEvents",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            DEFAULT_STOCK = {},
            DEFAULT_TRADER_NAME = "Caravan Trader",
            DEFAULT_TRADER_ROLE = "trader",
            DEFAULT_CARAVAN_ID = "debug_caravan",
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        MarketSense = {
            GetAllKnownItems = function()
                return {
                    ["Base.CannedBeans"] = {
                        fullType = "Base.CannedBeans",
                        category = "Food",
                        availability = { status = "obtainable" },
                    },
                }
            end,
            GetTags = function(fullType)
                return fullType == "Base.CannedBeans"
                    and { category = "Food", tags = { "food" } } or nil
            end,
            GetItemAvailability = function()
                return { status = "obtainable" }
            end,
            GetPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() end,
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return currentTime end }
        end

        -- Load the real Hoomans movement, destination, and settlement-visit services.
        -- The fixture supplies only their documented world/faction stores.
        PNC = {}
        T.addPackagePaths({
            { "ProjectHoomans", "server" },
            { "ProjectHoomans", "shared" },
            { "DTLive", "server" },
            { "DTLive", "shared" },
            { "DTCommon", "shared" },
        })
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Core.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Base/PNC_Constants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Relationships/PNC_EntityRef.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Factions/PNC_FactionConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityConstants.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityMath.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Communities/PNC_CommunityTypes.lua")
        T.load("ProjectHoomans", "shared", "PNC/Core/Director/PNC_DirectorConfig.lua")
        PNC.DirectorConfig.MOBILE_SETTLEMENT_VISIT_HOURS = 12
        PNC.Factions = {
            Registry = { byID = factions },
            Get = function(id) return factions[id] end,
            IsMobileGroup = function(faction)
                return faction and faction.mobile
                    and faction.mobile.active == true
            end,
            GetFactionID = function(record)
                return record and record.affiliation
                    and record.affiliation.factionID or nil
            end,
            GetRelation = function(sourceID, targetID)
                if targetID == "faction_m10f_hostile"
                    or sourceID == "faction_m10f_hostile"
                then
                    return { state = "war" }
                end
                return nil
            end,
            UpdateMobileGroup = function(id, patch)
                local faction = factions[id]
                if not faction then return false, "faction_not_found" end
                for key, value in pairs(patch or {}) do
                    faction.mobile[key] = copy(value)
                end
                return true, "updated", copy(faction.mobile)
            end,
            GetMobileGroup = function(id)
                return factions[id] and factions[id].mobile or nil
            end,
            SetMobileGroup = function(id, mobile)
                if not factions[id] then return false, "faction_not_found" end
                factions[id].mobile = copy(mobile)
                return true, "updated", copy(factions[id].mobile)
            end,
        }
        PNC.Communities = {
            ListSites = function()
                local output = {}
                for id, community in pairs(communities) do
                    if id ~= "community_m10f_hostile"
                        or true
                    then
                        output[#output + 1] = {
                            id = community.siteID,
                            home = copy(community.home),
                            occupantCommunityID = id,
                            tags = id == "community_m10f_hostile"
                                and { HOSTILE = true } or nil,
                        }
                    end
                end
                table.sort(output, function(left, right)
                    return left.id < right.id
                end)
                return output
            end,
            Get = function(id) return communities[id] end,
        }
        PNC.Registry = {
            Get = function(id) return registry[id] end,
        }
        PNC.AbstractLocations = {
            RegisterSite = function(site)
                local location = {
                    id = "aloc_" .. tostring(site.id),
                    type = "SETTLEMENT",
                    x = site.home.x,
                    y = site.home.y,
                    z = site.home.z,
                    tags = site.tags,
                    sourceSite = site,
                }
                locations[location.id] = location
                return location, "registered"
            end,
            Get = function(id) return locations[id] end,
        }
        group = {
            id = "group_m10f_caravan",
            location = { id = "aloc_site_m10f_origin", x = 0, y = 0, z = 0 },
            state = "ARRIVED",
            memberIds = { caravanNPC.id },
        }
        PNC.AbstractGroups = {
            FindByFactionID = function() return group end,
            HasLiveMembers = function() return false end,
            SetState = function(value, state) value.state = state end,
            RefreshLOD = function() end,
        }
        PNC.AbstractGroupManagerInternal = { Touch = function() end }
        PNC.Presence = { Abstract = function() end }
        PNC.AbstractTraversal = {
            Begin = function(value, location)
                traversalStarts = traversalStarts + 1
                group.location = copy(location)
                group.state = "ARRIVED"
                return true, "travel_started"
            end,
        }
        PNC.HoomansWorldView = {
            Registry = { encounters = {} },
            Emit = function() end,
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. moduleName)
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketProfileRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketProfiles/CoreProfiles"] = nil
        DTCommon.MarketProfiles = require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        DTCommon.TraderSupport = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.CoreActorPolicy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSenseGateway = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEvents = {
            ListActive = function() return {}, { activeEventCount = 0 } end,
        }
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected dependency while loading stock: " .. moduleName)
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            return typeID and { [1] = typeID, [2] = quantity } or nil
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end
        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. moduleName)
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "PsychopatzCore/Economy/PsychopatzCurrency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected dependency while loading service: " .. moduleName)
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        DTCommon.SettlementExchange = {
            Execute = function(traderID, settlementID)
                local record = DTCommon.TraderService.GetRecord(traderID)
                local market = DTCommon.SettlementMarket.Get(settlementID)
                exchangeCalls = exchangeCalls + 1
                record.v = (tonumber(record.v) or 0) + 1
                if market then
                    DTCommon.SettlementMarket.ApplyDelta(settlementID, {
                        categories = {
                            Food = { supplyDelta = -0.05, demandDelta = 0.05 },
                        },
                    }, { now = currentTime })
                end
                return { traderID = traderID, settlementID = settlementID }, "exchange"
            end,
        }

        -- The real Hoomans production services are now loaded. Arrival dispatch is
        -- public Hoomans OnSettlementArrival; no DT private arrival handler is used.
        T.load("ProjectHoomans", "server",
            "PNC/Director/MobileGroupDirector/PNC_MobileGroupDirector_Core.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Director/MobileGroupDirector/PNC_MobileGroupDirector_DepartureTargets.lua")
        T.load("ProjectHoomans", "server",
            "PNC/Director/MobileGroupDirector/PNC_MobileGroupDirector_Departures.lua")
        local MobileVisit = loadSource(
            "ProjectHoomans", "server",
            "PNC/Director/PNC_MobileSettlementVisitService.lua")
        local Commercial = loadSource(
            "ProjectHoomans", "server",
            "PNC/Director/PNC_CommercialMobilityService.lua")
        PNC.API = {
            Travel = {
                RegisterArrivalHandler = function() return true end,
            },
        }
        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        local Mobility = loadSource(
            "DTLive", "server", "DTLive/DTLive_CommercialMobility.lua")
        T.truthy(Mobility.Registered,
            "Dynamic Trading registers only its bounded economic scorer")

        local traderID, record = DTCommon.TraderService.Create({
            traderID = "dt_" .. caravanFaction.id,
            caravanID = "caravan_m10f",
            budget = 200,
            abstractAccessEnabled = true,
        })
        T.truthy(traderID, "base-less caravan merchant record exists")
        T.truthy(DTCommon.TraderService.BindFaction(
            traderID,
            caravanFaction.id,
            caravanNPC.id,
            { caravanNPC.id }
        ), "caravan record preserves the Hoomans faction binding")
        local stock = DTCommon.Storage.LoadInventory(record)
        T.truthy(stock:add({ [1] = 1, [2] = 4 }), "seed caravan food stock")
        T.truthy(stock:add({ [1] = 2, [2] = 2 }), "seed caravan unrelated stock")
        T.truthy(DTCommon.Storage.SaveInventory(record, stock),
            "persist caravan stock before production travel")
        local startingFood = stock:count("Base.CannedBeans")
        local startingUnrelated = stock:count("Base.Unrelated")
        local startingVersion = record.v

        local function finishArrival(expectedCommunityID, now)
            local travel = copy(caravanFaction.mobile.travel)
            local target = copy(travel.destination)
            local arrived, reason = MobileVisit.OnSettlementArrival(
                caravanFaction,
                target,
                travel,
                now,
                group,
                {}
            )
            T.truthy(arrived, reason)
            T.equal(caravanFaction.mobile.visit.communityID, expectedCommunityID,
                "Hoomans records the temporary destination visit")
            local exchangeBeforeReplay = exchangeCalls
            local replayed, replayReason = MobileVisit.OnSettlementArrival(
                caravanFaction,
                target,
                travel,
                now,
                group,
                {}
            )
            T.truthy(replayed, replayReason)
            T.equal(exchangeCalls, exchangeBeforeReplay,
                "duplicate active arrival does not exchange twice")
            caravanFaction.mobile.travel = nil
            caravanFaction.mobile.activity =
                PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING
            local expired, expireReason = MobileVisit.ExpireFaction(
                caravanFaction, now + 13)
            T.truthy(expired, expireReason)
            caravanFaction.mobile = copy(caravanFaction.mobile)
            return travel, target
        end

        local moved = Commercial.Pump(currentTime, 1)
        T.equal(moved, 1, "production pump starts the base-less caravan")
        T.equal(traversalStarts, 1, "Hoomans owns abstract caravan travel")
        T.falsy(caravanFaction.homeCommunityID,
            "base-less caravan has no hidden home community")
        T.falsy(caravanFaction.baseID,
            "base-less caravan has no hidden base")
        T.equal(caravanFaction.mobile.travel.purpose,
            PNC.FactionConstants.MOBILE_TRAVEL_PURPOSE_SETTLEMENT_VISIT,
            "caravan uses generic temporary settlement visit purpose")
        T.equal(caravanFaction.mobile.travel.intent,
            PNC.FactionConstants.MOBILE_SETTLEMENT_VISIT_INTENT_COMMERCIAL,
            "caravan persists the commercial visit intent")
        local travelA, targetA = finishArrival("community_m10f_a", currentTime + 1)
        T.equal(travelA.revision, 1,
            "first abstract travel receives a durable visit revision")
        T.equal(record.ca.lastSettlementID, "community_m10f_a",
            "first commercial stop updates actual visit history")
        T.equal(record.ca.visitCount, 1, "first stop has one authoritative exchange")
        T.equal(exchangeCalls, 1, "first stop exchanges once")

        currentTime = 24
        T.equal(Commercial.Pump(currentTime, 1), 1,
            "production pump selects a different safe destination after A")
        local travelB, targetB = finishArrival("community_m10f_b", currentTime + 1)
        T.equal(travelB.revision, 2,
            "second abstract travel revision survives cleared travel state")
        T.equal(record.ca.visitCount, 2, "second stop has one additional exchange")
        T.equal(exchangeCalls, 2, "second stop exchanges once")
        T.equal(caravanFaction.mobile.settlementHistory[1].communityID,
            "community_m10f_b", "recent visit ledger records the latest stop")
        T.equal(caravanFaction.mobile.settlementHistory[2].communityID,
            "community_m10f_a", "recent visit ledger remains bounded and ordered")

        currentTime = 38
        T.equal(Commercial.Pump(currentTime, 1), 1,
            "production pump selects C instead of ping-ponging to A")
        local travelC, targetC = finishArrival("community_m10f_c", currentTime + 1)
        T.equal(travelC.revision, 3,
            "third abstract travel revision remains monotonic")
        T.equal(record.ca.visitCount, 3, "third stop has one additional exchange")
        T.equal(exchangeCalls, 3, "third stop exchanges once")
        T.equal(caravanFaction.mobile.lastTravelRevision, 3,
            "travel revision ledger persists through save/reload copies")
        T.truthy(DTCommon.SettlementMarket.Get("community_m10f_a"),
            "A market is provisioned through the real visit path")
        T.truthy(DTCommon.SettlementMarket.Get("community_m10f_b"),
            "B market is provisioned through the real visit path")
        T.truthy(DTCommon.SettlementMarket.Get("community_m10f_c"),
            "C market is provisioned through the real visit path")
        T.equal(record.ca.homeSettlementID, nil,
            "base-less caravan never acquires resident home identity")
        T.equal(DTCommon.Storage.LoadInventory(record):count("Base.CannedBeans"),
            startingFood, "caravan stock survives all three commercial legs")
        T.equal(DTCommon.Storage.LoadInventory(record):count("Base.Unrelated"),
            startingUnrelated, "unrelated caravan stock survives all three legs")
        T.equal(record.v, startingVersion + 3,
            "only the three authoritative destination exchanges advance stock version")
        local firstMarket = DTCommon.SettlementMarket.Get("community_m10f_a")
        local firstBaseline = DTCommon.MarketProfiles.Baseline(
            firstMarket.profileID, "Food")
        T.truthy(DTCommon.SettlementMarket.Get("community_m10f_a").categories.Food.supply
            < firstBaseline.supply,
            "market pressure follows the first logistics exchange")

        -- A hostile destination is rejected by the Hoomans safety contract before
        -- DT receives an arrival notification.
        local hostileTarget = {
            kind = "ai_settlement",
            communityID = "community_m10f_hostile",
            locationID = "aloc_site_community_m10f_hostile",
            x = 50,
            y = 50,
        }
        local hostileTravel = {
            kind = PNC.FactionConstants.MOBILE_TRAVEL_SETTLEMENT,
            purpose = PNC.FactionConstants.MOBILE_TRAVEL_PURPOSE_SETTLEMENT_VISIT,
            intent = "commercial",
            destination = hostileTarget,
            revision = 99,
        }
        local hostileOK, hostileReason = MobileVisit.OnSettlementArrival(
            caravanFaction, hostileTarget, hostileTravel, currentTime + 2, group, {})
        T.falsy(hostileOK, "hostile destination is rejected by Hoomans")
        T.equal(hostileReason, "hostile_settlement_relationship",
            "hostile rejection keeps a bounded reason")
        T.equal(exchangeCalls, 3,
            "hostile destination cannot trigger a DT exchange")

        -- Encounter-delayed arrival uses the same pending Hoomans handoff and then
        -- forwards exactly one exchange once the encounter is resolved.
        currentTime = 100
        T.equal(Commercial.Pump(currentTime, 1), 1,
            "production pump can resume after the bounded route cooldown")
        local delayedTravel = copy(caravanFaction.mobile.travel)
        local delayedTarget = copy(delayedTravel.destination)
        local encounterID = "encounter_m10f_delayed"
        PNC.HoomansWorldView.Registry.encounters = {
            { id = encounterID, outcome = "QUEUED" },
        }
        local delayed, delayedReason = MobileVisit.OnSettlementArrival(
            caravanFaction,
            delayedTarget,
            delayedTravel,
            currentTime + 1,
            group,
            { { id = encounterID } }
        )
        T.falsy(delayed, "encounter delays the Hoomans arrival")
        T.equal(delayedReason, "encounter_pending",
            "encounter delay keeps the public pending-arrival reason")
        T.truthy(caravanFaction.mobile.pendingSettlementArrival,
            "pending arrival is persisted by Hoomans")
        PNC.HoomansWorldView.Registry.encounters[1].outcome = "RESOLVED"
        local resumed = MobileVisit.PumpPendingArrivals(currentTime + 2, 1)
        T.equal(resumed, 1, "resolved encounter resumes the pending arrival")
        T.equal(exchangeCalls, 4,
            "resolved delayed arrival performs one bounded exchange")
        T.equal(record.ca.visitCount, 4,
            "delayed arrival increments the visit ledger once")

        -- Replay after the Hoomans visit expires still reaches DT but the persistent
        -- visit ledger rejects the duplicate exchange.
        caravanFaction.mobile.travel = nil
        caravanFaction.mobile.activity =
            PNC.FactionConstants.MOBILE_ACTIVITY_STREET_ROAMING
        MobileVisit.ExpireFaction(caravanFaction, currentTime + 20)
        local beforeReplay = exchangeCalls
        local replayAfterExpiry, replayAfterExpiryReason = MobileVisit.OnSettlementArrival(
            caravanFaction,
            delayedTarget,
            delayedTravel,
            currentTime + 21,
            group,
            {}
        )
        T.truthy(replayAfterExpiry, replayAfterExpiryReason)
        T.equal(exchangeCalls, beforeReplay,
            "replay after visit expiry remains DT-idempotent")
    end)
end)

return T.finish("caravans_excursions.caravan_mobility_excursions")
