-- Consolidated DynamicTrading domain test suite: settlement_logistics/settlement_markets_recovery (15 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("settlement_logistics.settlement_markets_recovery", function()
    local function loadMarketProfiles()
        T.addPackagePaths()
        package.loaded["DTCommon/Registries/MarketProfileRegistry"] = nil
        package.loaded["DTCommon/Definitions/MarketProfiles/CoreProfiles"] = nil
        local Profiles = require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        return Profiles
    end

    local function loadMarketEventRegistry()
        T.addPackagePaths()
        for _, m in ipairs({
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
        }) do
            package.loaded[m] = nil
        end
        local Reg = require("DTCommon/Registries/MarketEventRegistry")
        require("DTCommon/Definitions/MarketEvents/ItemGlut")
        require("DTCommon/Definitions/MarketEvents/ItemShortage")
        require("DTCommon/Definitions/MarketEvents/CategoryShortage")
        require("DTCommon/Definitions/MarketEvents/CategorySurplus")
        require("DTCommon/Definitions/MarketEvents/TradeWindfall")
        return Reg
    end

    T.test("abstract_settlement_directory", function()
        -- uses shared kernel T
        T.addPackagePaths()

        local coreRepository = os.getenv("PZ_TEST_CORE_REPOSITORY")
            or "../psychopatzCore"
        package.path = coreRepository
            .. "/Contents/mods/PsychopatzCore/" .. T.runtime("PsychopatzCore") .. "/media/lua/shared/?.lua;" .. "/Contents/mods/PsychopatzCore/common/media/lua/shared/?.lua;"
            .. package.path

        local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
        local World = Actors.World
        local Journey = require "PsychopatzCore/Actors/PsychopatzActorJourney"

        DTCommon = DTCommon or {}

        -- ---------------------------------------------------------------------------
        -- 1. Load SettlementDirectory module
        -- ---------------------------------------------------------------------------
        local ok, err = pcall(function()
            return T.load("DTCommon", "shared", "DTCommon/DTCommon_SettlementDirectory.lua")
        end)
        if not ok then
            error("P0/P1 Fail-First: DTCommon.SettlementDirectory not implemented: " .. tostring(err), 2)
        end

        local Directory = DTCommon.SettlementDirectory
        T.truthy(Directory, "SettlementDirectory loaded")

        -- ---------------------------------------------------------------------------
        -- 2. Settlement Registration and Lookup
        -- ---------------------------------------------------------------------------
        local registered, regReason = Directory.Register({
            settlementID = "settlement:muldraugh",
            name = "Muldraugh",
            position = { x = 10630, y = 9980, z = 0 },
            provider = "DTAbstract",
            profileID = "default",
            enabled = true,
        })
        T.truthy(registered, regReason)

        local muldraugh, getReason = Directory.Get("settlement:muldraugh")
        T.truthy(muldraugh, getReason)
        T.equal(muldraugh.settlementID, "settlement:muldraugh", "settlement ID matches")
        T.equal(muldraugh.name, "Muldraugh", "settlement name matches")
        T.equal(muldraugh.position.x, 10630, "settlement X matches")
        T.equal(muldraugh.position.y, 9980, "settlement Y matches")
        T.equal(muldraugh.position.z, 0, "settlement Z matches")

        -- ResolvePosition helper
        local pos, posReason = Directory.ResolvePosition("settlement:muldraugh")
        T.truthy(pos, posReason)
        T.equal(pos.x, 10630, "ResolvePosition X")
        T.equal(pos.y, 9980, "ResolvePosition Y")

        -- Second distinct settlement
        local registered2 = Directory.Register({
            settlementID = "settlement:westpoint",
            name = "West Point",
            position = { x = 11900, y = 6900, z = 0 },
            provider = "DTAbstract",
            profileID = "default",
            enabled = true,
        })
        T.truthy(registered2, "West Point registered")

        local list = Directory.List()
        T.truthy(#list >= 2, "at least two settlements listed")

        -- ---------------------------------------------------------------------------
        -- 3. Coordinate validation
        -- ---------------------------------------------------------------------------
        local invalidPos, invReason = Directory.Register({
            settlementID = "settlement:invalid",
            name = "Invalid",
            position = { x = "not-a-number", y = 9980, z = 0 },
        })
        T.falsy(invalidPos, "invalid position rejected")

        -- ---------------------------------------------------------------------------
        -- 4. Canonical Core Actor Projected Journey Position
        -- ---------------------------------------------------------------------------
        T.truthy(type(World.ProjectPosition) == "function" or type(Journey.ProjectPosition) == "function",
            "P0/P1 Fail-First: Canonical projected journey position function must exist in PsychopatzCore")

        local ProjectFn = World.ProjectPosition or function(w, now)
            return Journey.ProjectPosition(w and w.journey, now)
        end

        local registry = Actors.NewRegistry()
        local actor, actorReason = registry:Create({
            actorId = "trader:abstract:test1",
            identitySeed = "abstract-trader-seed-1",
            world = {
                position = { x = 10630, y = 9980, z = 0 },
            },
        })
        T.truthy(actor, actorReason)

        local worldState, startReason = World.StartJourney(actor.world, actor.actorId, {
            journeyID = "journey:test1",
            origin = { x = 10630, y = 9980, z = 0 },
            destination = { x = 11900, y = 6900, z = 0 },
            speed = 100,
            startAt = 0,
        }, 0)
        T.truthy(worldState, startReason)

        -- At start: projected position is origin
        local projStart = ProjectFn(worldState, 0)
        T.truthy(projStart, "projected position at start")
        T.equal(projStart.x, 10630, "start X")
        T.equal(projStart.y, 9980, "start Y")

        -- At midpoint: advance to half distance
        local totalDist = worldState.journey.distanceTotal
        local midTime = (totalDist / 100) * 0.5
        local advancedWorld = World.AdvanceJourney(worldState, midTime)
        local projMid = ProjectFn(advancedWorld, midTime)
        T.truthy(projMid, "projected position at midpoint")
        local expectedMidX = 10630 + (11900 - 10630) * 0.5
        local expectedMidY = 9980 + (6900 - 9980) * 0.5
        T.truthy(math.abs(projMid.x - expectedMidX) < 1, "midpoint X within 1 tile")
        T.truthy(math.abs(projMid.y - expectedMidY) < 1, "midpoint Y within 1 tile")

        -- At arrival:
        local finishTime = (totalDist / 100) + 1
        local arrivedWorld = World.AdvanceJourney(advancedWorld, finishTime)
        T.equal(arrivedWorld.journey.state, "arrived", "journey arrived")
        local projArrival = ProjectFn(arrivedWorld, finishTime)
        T.equal(projArrival.x, 11900, "arrival projected X matches destination")
        T.equal(projArrival.y, 6900, "arrival projected Y matches destination")
        T.equal(arrivedWorld.location.position.x, 11900, "stored location agrees with projected position")

        -- ---------------------------------------------------------------------------
        -- 5. Canonical Core Actor Binding and Persistence Reload
        -- ---------------------------------------------------------------------------
        DTAbstract = DTAbstract or {}
        local coreProvider = dofile(T.repository
            .. "/Contents/mods/DTAbstract/" .. T.runtime("DTAbstract") .. "/media/lua/shared/DTAbstract/"
            .. "DTAbstract_CoreProvider.lua")

        local acquiredActor, acqReason = coreProvider.Acquire(actor, { Actors = Actors }, {
            owner = "abstract:lifecycle",
            now = 0,
        })
        T.truthy(acquiredActor, acqReason)
        T.equal(acquiredActor.providerLease.provider, "DTAbstract", "actor lease is DTAbstract")
        T.equal(acquiredActor.providerLease.state, "abstract", "actor state is abstract")

        local committedActor, comReason = registry:Commit(actor.actorId, acquiredActor, actor.revision)
        T.truthy(committedActor, comReason)

        -- Bind with DT trader record
        local Policy = dofile(T.repository
            .. "/Contents/mods/DTCommon/" .. T.runtime("DTCommon") .. "/media/lua/shared/DTCommon/"
            .. "DTCommon_CoreActorPolicy.lua")
        local traderRecord = {
            n = "Trader Test1",
            s = "READY",
            b = 500,
            v = 1,
            ca = Policy.New({
                actorID = actor.actorId,
                provider = "DTAbstract",
                providerState = "abstract",
                homeSettlementID = "settlement:muldraugh",
                currentSettlementID = "settlement:muldraugh",
            }),
        }

        T.equal(traderRecord.ca.actorID, actor.actorId, "canonical binding trader -> actor")
        T.equal(traderRecord.ca.provider, "DTAbstract", "canonical provider")

        -- Persistence reload test: save Core registry and reload into fresh registry
        local savedCore = registry:Save()
        local freshRegistry = Actors.NewRegistry()
        T.truthy(freshRegistry:Load(savedCore), "registry reloaded from saved payload")
        local reloadedActor = freshRegistry:Get(actor.actorId)
        T.truthy(reloadedActor, "reloaded actor exists")
        T.equal(reloadedActor.actorId, actor.actorId, "actor ID preserved across reload")
        T.equal(reloadedActor.providerLease.provider, "DTAbstract", "lease provider preserved")
        T.equal(reloadedActor.providerLease.state, "abstract", "lease state preserved")
    end)

    T.test("hoomans_canonical_settlement_routing", function()
        -- uses shared kernel T
        T.addPackagePaths()

        DTCommon = {
            Storage = {
                IsAuthority = function() return true end,
            },
        }
        local Directory = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_SettlementDirectory.lua"
        )
        Directory.Reset()

        local canonical = {
            settlementID = "community:test",
            name = "Test Haven",
            position = { x = 1500, y = 2600, z = 0 },
            provider = "PsychopatzCore",
            enabled = true,
        }
        Directory.RegisterProvider("PsychopatzCore", {
            Get = function(id)
                if id == canonical.settlementID then return canonical end
            end,
            List = function() return { canonical } end,
        })

        local faction = {
            id = "faction:test",
            status = "active",
        }
        PNC = {
            Factions = {
                Get = function(id)
                    return id == faction.id and faction or nil
                end,
            },
            MobileGroupDirectorInternal = {
                ResolveSettlementDepartureTargets = function()
                    return {
                        {
                            communityID = "community:test",
                            x = 1500,
                            y = 2600,
                            z = 0,
                        },
                    }
                end,
            },
            MobileSettlementVisitService = {
                IsSettlementVisitEligible = function()
                    return true
                end,
            },
        }
        DTLive = {}

        local Providers = T.load(
            "DTCommon",
            "shared",
            "DTCommon/DTCommon_TraderProviderRegistry.lua"
        )
        DTCommon.TraderProviders = Providers
        DTCommon.SettlementDirectory = Directory
        DTCommon.TraderService = {}

        local Provider = T.load(
            "DTLive",
            "server",
            "DTLive/DTLive_TraderWorldProvider.lua"
        )
        T.truthy(Provider, "Hoomans trader provider did not load")

        local item = Directory.Get("community:test")
        T.truthy(item, "Core settlement did not resolve")
        T.equal(
            item.provider,
            "PsychopatzCore",
            "DTLive must not replace canonical settlement provider identity"
        )
        T.equal(item.position.x, 1500, "community X mismatch")
        T.equal(item.position.y, 2600, "community Y mismatch")

        T.truthy(
            Provider.canTravelTo(
                "trader:test",
                { g = faction.id },
                item,
                10
            ),
            "DTLive travel must accept canonical Core community identity"
        )

        local initSource = T.read(
            "DTLive",
            "server",
            "DTLive/00_DTLive_Server_Init.lua"
        )
        T.falsy(
            string.find(
                initSource,
                "DTLive_SettlementDirectoryProvider",
                1,
                true
            ),
            "DTLive must not load a second settlement directory authority"
        )
    end)

    T.test("m9a_runtime_activation", function()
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

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            local index
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end

            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local record = self.rows[cursor]
                    return record and cloneRecord(record) or nil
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

            function store:remove(fullType, quantity)
                local typeID = ID_BY_TYPE[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                local record
                local take
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end

            return store
        end

        local authority = true
        local modData = {}
        local transmissions = {}
        local travelStarts = 0
        local sourceFaction
        local targetFaction
        local community
        local npcRecord

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
                end
                return { rows = rows }
            end,
            deserialize = function(payload)
                return newStore(payload and payload.rows or {})
            end,
        }
        Inventory.createVirtualInventory = function() return newStore() end

        local function copy(value)
            if type(value) ~= "table" then return value end
            local output = {}
            for key, item in pairs(value) do output[key] = copy(item) end
            return output
        end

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
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }

        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        })


        community = {
            id = "community_m9a_farm",
            factionID = "faction_m9a_target",
            name = "M9A Farm",
            mode = "settled",
            status = "active",
            siteID = "site_m9a_farm",
            capacity = { population = 12 },
            memberIDs = {},
        }
        targetFaction = {
            id = "faction_m9a_target",
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            playerMemberKeys = { player_one = true },
            memberIDs = {},
        }
        sourceFaction = {
            id = "faction_m9a_caravan",
            status = "active",
            archetypeID = "trader",
            tags = { dynamicTrading = true, mobileGroup = true },
            mobile = { active = true },
            memberIDs = { npc_m9a_merchant = true },
        }
        npcRecord = {
            id = "npc_m9a_merchant",
            alive = true,
            hostility = { attackPlayers = false },
            affiliation = {
                factionID = sourceFaction.id,
                role = "trader",
                rank = "member",
                membershipStatus = "member",
            },
        }

        PNC = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
            },
            DirectorConfig = {
                MOBILE_SETTLEMENT_VISIT_HOURS = 12,
                MOBILE_SETTLEMENT_AI_JOIN_CHANCE = 0,
            },
            Registry = {
                Get = function(id)
                    return tostring(id) == npcRecord.id and npcRecord or nil
                end,
            },
            Communities = {
                Get = function(id)
                    return tostring(id) == community.id and copy(community) or nil
                end,
                GetForFaction = function(id)
                    if tostring(id) == targetFaction.id then
                        return { copy(community) }
                    end
                    return {}
                end,
            },
            Factions = {
                Get = function(id)
                    if tostring(id) == sourceFaction.id then return sourceFaction end
                    if tostring(id) == targetFaction.id then return targetFaction end
                    return nil
                end,
                GetRelation = function() return nil end,
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
                UpdateMobileGroup = function(id, patch)
                    local faction = id == sourceFaction.id and sourceFaction or nil
                    if not faction then return false, "faction_not_found" end
                    for key, value in pairs(patch or {}) do
                        faction.mobile[key] = copy(value)
                    end
                    return true, "updated", copy(faction.mobile)
                end,
            },
            HoomansWorldView = { Registry = { encounters = {} } },
            API = {
                Travel = {
                    RegisterArrivalHandler = function() return true end,
                    Start = function()
                        travelStarts = travelStarts + 1
                        return nil, "not_used_by_normal_arrival"
                    end,
                },
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return 10 end }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()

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
            error("unexpected dependency while loading stock: " .. tostring(moduleName))
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            if not typeID then return nil, "item_type_unavailable" end
            return { [1] = typeID, [2] = quantity }
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. tostring(moduleName))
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
            error("unexpected dependency while loading service: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected dependency while loading exchange: " .. tostring(moduleName))
        end
        DTCommon.SettlementExchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire

        local traderID, record = DTCommon.TraderService.Create({
            traderID = "dt_" .. sourceFaction.id,
            caravanID = "caravan_m9a",
            budget = 200,
            abstractAccessEnabled = false,
        })
        T.truthy(traderID, "bound trader fixture exists")
        T.truthy(DTCommon.TraderService.BindFaction(
            traderID,
            sourceFaction.id,
            npcRecord.id,
            { npcRecord.id }
        ), "bound trader fixture uses the Hoomans faction")
        local stock = DTCommon.Storage.LoadInventory(record)
        T.truthy(stock:add({ [1] = 2, [2] = 3 }), "unrelated carried stock is seeded")
        T.truthy(DTCommon.Storage.SaveInventory(record, stock),
            "carried stock persists before arrival")
        local startingVersion = record.v

        -- Load the real Hoomans mobile-settlement service. The test only supplies
        -- deterministic world/faction records; the admission/arrival implementation
        -- is the production module used by the game.
        local hoomansServerPath = T.path("ProjectHoomans", "server", "?.lua")
        local hoomansSharedPath = T.path("ProjectHoomans", "shared", "?.lua")
        package.path = hoomansServerPath .. ";" .. hoomansSharedPath
            .. ";" .. package.path
        local MobileSettlement = loadSource(
            "ProjectHoomans", "server",
            "PNC/Director/PNC_MobileSettlementVisitService.lua")
        T.truthy(type(MobileSettlement.RegisterArrivalListener) == "function",
            "real Hoomans service exposes the arrival observer")

        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        T.truthy(Settlement.HoomansArrivalListenerRegistered,
            "DTLive observes the real Hoomans arrival service")
        T.falsy(DTCommon.SettlementMarket.Get(community.id),
            "acceptance starts without a DT market")
        T.equal(#DTCommon.SettlementMarket.List(16), 0,
            "no market fixture exists before normal arrival")
        T.equal(Settlement.MarketProfileForCommunity(community), "farm",
            "bounded Hoomans faction tag selects the farm profile")
        T.equal(Settlement.MarketProfileForCommunity({
            id = "community_unknown",
            factionID = "faction_unknown",
            mode = "settled",
        }), "default", "unsupported Hoomans metadata falls back to default")

        local target = {
            kind = "player_colony",
            factionID = targetFaction.id,
            communityID = community.id,
            locationID = "location_m9a_farm",
        }
        local travel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 17,
        }
        local group = { memberIds = { npcRecord.id } }
        local arrived, arrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction,
            target,
            travel,
            10,
            group,
            {}
        )
        T.truthy(arrived, arrivalReason)
        T.equal(travelStarts, 0,
            "normal Hoomans arrival does not start a DT-owned journey")

        local market = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(market, "normal Hoomans arrival provisions the market")
        T.equal(market.settlementID, community.id,
            "market key is the Hoomans community id")
        T.equal(market.profileID, "farm",
            "market profile is resolved from Hoomans metadata")
        T.equal(#DTCommon.SettlementMarket.List(16), 1,
            "one market is provisioned")
        T.equal(record.ca.lastSettlementID, community.id,
            "arrival forwards canonical settlement context")
        T.equal(record.ca.visitCount, 1,
            "one normal arrival records one DT visit")
        T.equal(record.v, startingVersion + 1,
            "arrival performs one bounded exchange")
        local afterArrival = DTCommon.Storage.LoadInventory(record)
        T.equal(afterArrival:count("Base.Unrelated"), 3,
            "settlement exchange preserves unrelated exact stock")
        T.truthy(afterArrival:count("Base.CannedBeans") > 0,
            "settlement exchange acquires a MarketSense-backed food item")
        local afterMarket = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(afterMarket.revision > market.revision - 1,
            "arrival exchange advances local market state")

        -- Replay the same Hoomans travel revision. The observer may be notified again,
        -- but DT's existing visit ledger makes the economic operation idempotent.
        local replayed, replayReason = MobileSettlement.OnSettlementArrival(
            sourceFaction,
            target,
            travel,
            10,
            group,
            {}
        )
        T.truthy(replayed, replayReason)
        T.equal(record.ca.visitCount, 1,
            "replayed Hoomans arrival does not increment DT visits")
        T.equal(record.v, startingVersion + 1,
            "replayed Hoomans arrival does not repeat exchange")
        T.equal(#DTCommon.SettlementMarket.List(16), 1,
            "replayed arrival does not duplicate the market")
    end)

    T.test("m9b_recovery_runtime", function()
        -- uses shared kernel T
        local authority = true
        local modData = {}
        local marketKey = "DTCommon.SettlementMarkets"
        local traderKey = "DTCommon.Traders"

        isServer = function() return authority end
        isClient = function() return not authority end

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            MODDATA_KEY = traderKey,
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if tostring(id) == "community_m9b" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }
        modData[traderKey] = {
            t = {
                ["trader:m9b"] = {
                    s = "AWAY",
                    v = 1,
                    b = 100,
                    ca = {},
                },
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Runtime/PC_RuntimeRole" then
                return savedRequire(moduleName)
            end
            error("unexpected storage dependency: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()
        DTCommon.Storage.GetData().t["trader:m9b"] = modData[traderKey].t["trader:m9b"]

        DTCommon.TraderSupport = {
            Bounded = function(value, maximum)
                value = tostring(value or "")
                return #value > maximum and string.sub(value, 1, maximum) or value
            end,
        }
        DTCommon.CoreActorPolicy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.TraderStock = {
            SaveAndTransmit = function() return true end,
        }
        DTCommon.SettlementMarket = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected trader-registry dependency: " .. tostring(moduleName))
        end
        DTCommon.TraderService = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return {}
            end
            if moduleName == "PsychopatzCore/Economy/PsychopatzCurrency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected trader-service dependency: " .. tostring(moduleName))
        end
        DTCommon.TraderService = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        local registry = DTCommon.SettlementMarket
        local service = DTCommon.TraderService
        local created = registry.GetOrCreate("community_m9b", "farm")
        T.truthy(created, "recovery runtime market fixture exists")
        local shifted = registry.ApplyDelta("community_m9b", {
            categories = {
                Food = { supplyDelta = -0.5, demandDelta = 0.4 },
            },
        }, { expectedRevision = 0, now = 10 })
        T.truthy(shifted, "normal market mutation moves pressure away from baseline")
        T.equal(shifted.categories.Food.supply, 0.35,
            "pressure starts below the farm baseline")

        local before = registry.Get("community_m9b")
        local visit, visitReason = service.MarkSettlementVisit("trader:m9b", {
            authority = "server",
            atSettlement = true,
            settlementID = "community_m9b",
            visitID = "visit:m9b:runtime",
            now = 30,
        })
        T.truthy(visit, visitReason)
        local after = registry.Get("community_m9b")
        T.truthy(after.revision > before.revision,
            "authoritative visit advances the market through production recovery")
        T.equal(after.lastUpdateAt, 30,
            "production recovery records the authoritative world time")
        T.truthy(after.categories.Food.supply > shifted.categories.Food.supply
            and after.categories.Food.supply < 0.85,
            "exponential recovery moves supply partially toward the farm baseline")
        T.truthy(after.categories.Food.demand < shifted.categories.Food.demand
            and after.categories.Food.demand > 0.25,
            "exponential recovery moves demand partially toward the farm baseline")

        local revision = after.revision
        authority = false
        local denied, deniedReason = service.MarkSettlementVisit("trader:m9b", {
            authority = "server",
            atSettlement = true,
            settlementID = "community_m9b",
            visitID = "visit:m9b:client",
            now = 40,
        })
        T.equal(denied, nil, "client cannot use the authoritative visit seam")
        T.equal(deniedReason, "server_authority_required",
            "client recovery attempt is rejected")
        T.equal(registry.Get("community_m9b").revision, revision,
            "client/read-only path does not mutate market recovery")
    end)

    T.test("m9c_event_producer_runtime", function()
        -- uses shared kernel T
        local authority = true
        local modData = {}
        local marketKey = "DTCommon.SettlementMarkets"
        local eventKey = "DTCommon.MarketEvents"
        local traderKey = "DTCommon.Traders"

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            EVENT_MODDATA_KEY = eventKey,
            MODDATA_KEY = traderKey,
            STATUS_READY = "READY",
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if tostring(id) == "community_m9c" then
                        return { id = id, status = "active", regionID = "region_m9c" }
                    end
                    return nil
                end,
            },
        }
        modData[traderKey] = {
            t = {
                ["trader:m9c"] = {
                    s = "AWAY",
                    v = 1,
                    b = 100,
                    ca = {},
                    stockSentinel = "persistent",
                },
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Runtime/PC_RuntimeRole" then
                return savedRequire(moduleName)
            end
            error("unexpected storage dependency: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()
        DTCommon.Storage.GetData().t["trader:m9c"] = modData[traderKey].t["trader:m9c"]

        DTCommon.MarketEvents = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEventRegistry = loadMarketEventRegistry()
        DTCommon.SettlementMarket = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEventProducer = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventProducer.lua")
        DTCommon.MarketEventPresentation = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")

        DTCommon.TraderSupport = {
            Bounded = function(value, maximum)
                value = tostring(value or "")
                return #value > maximum and string.sub(value, 1, maximum) or value
            end,
        }
        DTCommon.CoreActorPolicy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.TraderStock = {
            SaveAndTransmit = function() return true end,
        }

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected trader-registry dependency: " .. tostring(moduleName))
        end
        DTCommon.TraderService = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return {}
            end
            if moduleName == "PsychopatzCore/Economy/PsychopatzCurrency" then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected trader-service dependency: " .. tostring(moduleName))
        end
        DTCommon.TraderService = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        DTCommon.MarketSenseGateway = {
            Get = function(fullType)
                if fullType == "Base.CannedBeans" then
                    return { fullType = fullType, category = "Food" }
                end
                return nil
            end,
        }
        local Pricing = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")

        local market = DTCommon.SettlementMarket
        local events = DTCommon.MarketEvents
        local producer = DTCommon.MarketEventProducer
        local service = DTCommon.TraderService
        local settlementID = "community_m9c"
        local traderID = "trader:m9c"

        T.truthy(market.GetOrCreate(settlementID, "default"),
            "producer market fixture exists")
        local shifted = market.ApplyDelta(settlementID, {
            categories = {
                Food = { supplyDelta = -0.3, demandDelta = 0.3 },
            },
        }, { now = 10 })
        T.truthy(shifted, "normal market mutation creates shortage conditions")
        T.equal(shifted.categories.Food.supply, 0.2,
            "shortage producer reads persisted low supply")
        T.equal(shifted.categories.Food.demand, 0.8,
            "shortage producer reads persisted high demand")

        local firstVisit, firstReason = service.MarkSettlementVisit(traderID, {
            authority = "server",
            atSettlement = true,
            settlementID = settlementID,
            visitID = "visit:m9c:one",
            now = 10,
        })
        T.truthy(firstVisit, firstReason)
        local eventID = producer.EventID(settlementID)
        local shortage, shortageReason = events.Get(eventID)
        T.truthy(shortage, shortageReason)
        T.equal(shortage.type, "category_shortage",
            "ordinary visit runtime registers the canonical category_shortage definition")
        T.equal(shortage.startsAt, 10, "producer event starts at the visit time")
        T.equal(shortage.endsAt, 22, "producer event has a bounded duration")

        local record = service.GetRecord(traderID)
        T.equal(record.stockSentinel, "persistent",
            "event start does not mutate exact trader stock")
        local context = Pricing.BuildContext(record, nil, {
            settlementID = settlementID,
            now = 10,
        })
        local quote = Pricing.GetItemContext("Base.CannedBeans", context)
        T.equal(quote.eventCount, 1, "quote sees the production event modifier")
        T.equal(quote.eventPriceMultiplier, 1.25,
            "quote price presentation reacts to the shortage event")
        T.equal(quote.availabilityMultiplier, 0.65,
            "quote availability reacts to the shortage event")

        local presentation = DTCommon.MarketEventPresentation.Summary(
            settlementID, record, { now = 10 })
        T.equal(presentation.activeEventCount, 1,
            "shared event presentation exposes the production event")
        T.equal(presentation.events[1].eventType, "category_shortage",
            "presentation carries the data-driven event type")

        local revisionBeforeReplay = DTCommon.Storage.GetEventData().revision
        local replay, replayReason = service.MarkSettlementVisit(traderID, {
            authority = "server",
            atSettlement = true,
            settlementID = settlementID,
            visitID = "visit:m9c:two",
            now = 11,
        })
        T.truthy(replay, replayReason)
        T.equal(DTCommon.Storage.GetEventData().revision, revisionBeforeReplay,
            "sustained conditions do not recreate the event on every visit")

        local neutral = market.ApplyDelta(settlementID, {
            categories = {
                Food = { supplyDelta = 0.35, demandDelta = -0.35 },
            },
        }, { now = 12 })
        T.truthy(neutral, "normal market mutation clears shortage conditions")
        local cleared, clearedReason = service.MarkSettlementVisit(traderID, {
            authority = "server",
            atSettlement = true,
            settlementID = settlementID,
            visitID = "visit:m9c:three",
            now = 12,
        })
        T.truthy(cleared, clearedReason)
        local activeCleared = events.Get(eventID)
        T.equal(activeCleared, nil,
            "cleared condition event is removed from active events to prevent 128-cap saturation")
        local cooldownRec = events.GetCooldown(eventID)
        T.truthy(cooldownRec, "cleared condition records cooldown entry")
        T.equal(cooldownRec.endsAt, 12,
            "producer clears the active event through the normal visit runtime")
        T.equal(#events.List({ activeOnly = true, now = 12 }), 0,
            "cleared event is absent from active presentation")

        local reentered = market.ApplyDelta(settlementID, {
            categories = {
                Food = { supplyDelta = -0.35, demandDelta = 0.35 },
            },
        }, { now = 13 })
        T.truthy(reentered, "normal market mutation re-enters shortage conditions")
        local cooldown, cooldownReason = service.MarkSettlementVisit(traderID, {
            authority = "server",
            atSettlement = true,
            settlementID = settlementID,
            visitID = "visit:m9c:four",
            now = 13,
        })
        T.truthy(cooldown, cooldownReason)
        T.equal(#events.List({ activeOnly = true, now = 13 }), 0,
            "cooldown prevents immediate event recreation")

        local advanced = market.ApplyDelta(settlementID, {
            categories = {},
        }, { now = 25 })
        T.truthy(advanced, "normal market access advances the persisted timestamp")
        local restarted, restartedReason = service.MarkSettlementVisit(traderID, {
            authority = "server",
            atSettlement = true,
            settlementID = settlementID,
            visitID = "visit:m9c:five",
            now = 25,
        })
        T.truthy(restarted, restartedReason)
        local newShortage, newShortageReason = events.Get(eventID)
        T.truthy(newShortage, newShortageReason)
        T.equal(newShortage.startsAt, 25,
            "producer can re-enter after the persisted cooldown")
    end)

    T.test("m9d_no_fixture_lifecycle", function()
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

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            local index
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end

            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local record = self.rows[cursor]
                    return record and cloneRecord(record) or nil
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

            function store:remove(fullType, quantity)
                local typeID = ID_BY_TYPE[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                local record
                local take
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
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
        local travelStarts = 0
        local sourceFaction
        local targetFaction
        local community
        local npcRecord
        local radioProvider

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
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
            T = function(_, fallback) return fallback end,
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }

        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        })


        community = {
            id = "community_m9d_farm",
            factionID = "faction_m9d_target",
            name = "M9D Farm",
            mode = "settled",
            status = "active",
            siteID = "site_m9d_farm",
            capacity = { population = 12 },
            memberIDs = {},
        }
        targetFaction = {
            id = "faction_m9d_target",
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            playerMemberKeys = { player_one = true },
            memberIDs = {},
        }
        sourceFaction = {
            id = "faction_m9d_caravan",
            status = "active",
            archetypeID = "trader",
            tags = { dynamicTrading = true, mobileGroup = true },
            mobile = { active = true },
            memberIDs = { npc_m9d_merchant = true },
        }
        npcRecord = {
            id = "npc_m9d_merchant",
            alive = true,
            getX = function() return 0 end,
            getY = function() return 0 end,
            isDead = function() return false end,
            hostility = { attackPlayers = false },
            affiliation = {
                factionID = sourceFaction.id,
                role = "trader",
                rank = "member",
                membershipStatus = "member",
            },
        }

        PNC = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
            },
            DirectorConfig = {
                MOBILE_SETTLEMENT_VISIT_HOURS = 12,
                MOBILE_SETTLEMENT_AI_JOIN_CHANCE = 0,
            },
            Registry = {
                Get = function(id)
                    return tostring(id) == npcRecord.id and npcRecord or nil
                end,
                GetLiveZombie = function(id)
                    return tostring(id) == npcRecord.id and npcRecord or nil
                end,
            },
            Communities = {
                Get = function(id)
                    return tostring(id) == community.id and copy(community) or nil
                end,
                GetForFaction = function(id)
                    if tostring(id) == targetFaction.id then
                        return { copy(community) }
                    end
                    return {}
                end,
            },
            Factions = {
                Get = function(id)
                    if tostring(id) == sourceFaction.id then return sourceFaction end
                    if tostring(id) == targetFaction.id then return targetFaction end
                    return nil
                end,
                GetRelation = function() return nil end,
                GetFactionID = function(record)
                    return record and record.affiliation
                        and record.affiliation.factionID or nil
                end,
                GetNPCAffiliation = function(id)
                    return tostring(id) == npcRecord.id
                        and npcRecord.affiliation or nil
                end,
                UpdateMobileGroup = function(id, patch)
                    local faction = id == sourceFaction.id and sourceFaction or nil
                    if not faction then return false, "faction_not_found" end
                    for key, value in pairs(patch or {}) do
                        faction.mobile[key] = copy(value)
                    end
                    return true, "updated", copy(faction.mobile)
                end,
            },
            HoomansWorldView = { Registry = { encounters = {} } },
            Travel = { Arrivals = { StrictActionTypes = {} } },
            API = {
                Travel = {
                    RegisterArrivalHandler = function() return true end,
                    Start = function()
                        travelStarts = travelStarts + 1
                        return nil, "not_used_by_normal_arrival"
                    end,
                },
            },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return currentTime end }
        end
        function getSpecificPlayer()
            return {
                getX = function() return 0 end,
                getY = function() return 0 end,
            }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()

        DTCommon.TraderSupport = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.CoreActorPolicy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.MarketSenseGateway = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEvents = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.MarketEventRegistry = loadMarketEventRegistry()
        DTCommon.MarketEventProducer = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventProducer.lua")
        DTCommon.MarketEventPresentation = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")
        DTCommon.MarketPricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected dependency while loading stock: " .. tostring(moduleName))
        end
        DTCommon.TraderStock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            if not typeID then return nil, "item_type_unavailable" end
            return { [1] = typeID, [2] = quantity }
        end
        DTCommon.TraderStock.SaveAndTransmit = function() return true end

        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return DTCommon.CoreActorPolicy
            end
            error("unexpected dependency while loading registry: " .. tostring(moduleName))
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
            error("unexpected dependency while loading service: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected dependency while loading exchange: " .. tostring(moduleName))
        end
        DTCommon.SettlementExchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire

        local traderID, record = DTCommon.TraderService.Create({
            traderID = "dt_" .. sourceFaction.id,
            caravanID = "caravan_m9d",
            budget = 200,
            abstractAccessEnabled = false,
        })
        T.truthy(traderID, "bound trader fixture exists")
        T.truthy(DTCommon.TraderService.BindFaction(
            traderID,
            sourceFaction.id,
            npcRecord.id,
            { npcRecord.id }
        ), "bound trader fixture uses the Hoomans faction")
        DTCommon.CoreActorPolicy.Bind(record, "actor_m9d", {
            provider = "DTLive",
            providerState = "materialized",
            providerBodyID = npcRecord.id,
            providerLeaseID = "lease_m9d",
            providerRevision = 1,
        })
        local stock = DTCommon.Storage.LoadInventory(record)
        T.truthy(stock:add({ [1] = 2, [2] = 3 }),
            "unrelated carried stock is seeded")
        T.truthy(DTCommon.Storage.SaveInventory(record, stock),
            "carried stock persists before arrival")
        DTCommon.Storage.Touch()
        DTCommon.Storage.Transmit()
        local startingVersion = record.v

        local hoomansServerPath = T.path("ProjectHoomans", "server", "?.lua")
        local hoomansSharedPath = T.path("ProjectHoomans", "shared", "?.lua")
        package.path = hoomansServerPath .. ";" .. hoomansSharedPath
            .. ";" .. package.path
        local MobileSettlement = loadSource(
            "ProjectHoomans", "server",
            "PNC/Director/PNC_MobileSettlementVisitService.lua")
        T.truthy(type(MobileSettlement.RegisterArrivalListener) == "function",
            "real Hoomans service exposes the arrival observer")

        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        T.truthy(Settlement.HoomansArrivalListenerRegistered,
            "DT observes the real Hoomans arrival service")
        T.falsy(DTCommon.SettlementMarket.Get(community.id),
            "flagship starts without a DT market")
        T.equal(#DTCommon.MarketEvents.List({ activeOnly = true, now = currentTime }), 0,
            "flagship starts without a pre-registered proof event")

        local target = {
            kind = "player_colony",
            factionID = targetFaction.id,
            communityID = community.id,
            locationID = "location_m9d_farm",
        }
        local group = { memberIds = { npcRecord.id } }
        local travel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 17,
        }
        local arrived, arrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, travel, 10, group, {})
        T.truthy(arrived, arrivalReason)
        T.equal(travelStarts, 0,
            "normal Hoomans arrival does not start DT-owned travel")

        local market = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(market, "normal Hoomans arrival provisions the market")
        T.equal(market.settlementID, community.id,
            "market identity is the active Hoomans community id")
        T.equal(market.profileID, "farm",
            "initial profile resolves from bounded Hoomans faction metadata")
        T.equal(#DTCommon.SettlementMarket.List(16), 1,
            "automatic provisioning creates exactly one market")
        T.equal(record.ca.lastSettlementID, community.id,
            "arrival forwards the canonical settlement context")
        T.equal(record.ca.visitCount, 1,
            "normal arrival records one DT visit")
        T.equal(record.v, startingVersion + 1,
            "normal arrival performs one bounded exchange")
        local afterArrival = DTCommon.Storage.LoadInventory(record)
        T.equal(afterArrival:count("Base.Unrelated"), 3,
            "exchange preserves unrelated exact stock")
        T.truthy(afterArrival:count("Base.CannedBeans") > 0,
            "exchange acquires a MarketSense-backed food item")

        local producer = DTCommon.MarketEventProducer
        local eventID = producer.EventID(community.id, "category_surplus", "Food")
        local firstEvent, firstEventReason = DTCommon.MarketEvents.Get(eventID)
        T.truthy(firstEvent, firstEventReason)
        T.equal(firstEvent.type, "category_surplus",
            "arrival conditions trigger a canonical category_surplus event")
        T.equal(firstEvent.startsAt, 10,
            "production event starts from the authoritative arrival time")
        T.equal(firstEvent.endsAt, 22,
            "production event has bounded duration")

        local firstRecord = DTCommon.TraderService.GetRecord(traderID)
        local firstContext = DTCommon.MarketPricing.BuildContext(firstRecord, nil, {
            settlementID = community.id,
            now = 10,
        })
        local firstQuote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", firstContext)
        T.equal(firstQuote.eventCount, 1,
            "quote reacts immediately to the production event")
        T.equal(firstQuote.eventPriceMultiplier, 0.80,
            "surplus event changes the commercial quote")
        T.equal(firstQuote.availabilityMultiplier, 1.35,
            "surplus event changes bounded availability")
        local firstPresentation = DTCommon.MarketEventPresentation.Summary(
            community.id, firstRecord, { now = 10 })
        T.equal(firstPresentation.activeEventCount, 1,
            "presentation exposes the active arrival event")

        -- Move pressure away from the farm baseline through the normal market
        -- mutation API, then let a later Hoomans arrival drive lazy recovery.
        local beforeRecovery = DTCommon.SettlementMarket.ApplyDelta(community.id, {
            categories = {
                Food = { supplyDelta = -0.4, demandDelta = 0.4 },
            },
        }, { now = 12 })
        T.truthy(beforeRecovery, "normal market action moves pressure away from baseline")
        local recoverySupply = beforeRecovery.categories.Food.supply
        local recoveryDemand = beforeRecovery.categories.Food.demand
        currentTime = 24
        local secondTravel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 18,
        }
        local secondArrival, secondArrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, secondTravel, currentTime, group, {})
        T.truthy(secondArrival, secondArrivalReason)
        local afterRecovery = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(afterRecovery.categories.Food.supply > recoverySupply,
            "later normal arrival recovers supply toward the farm baseline")
        T.truthy(afterRecovery.categories.Food.demand < recoveryDemand,
            "later normal arrival recovers demand toward the farm baseline")
        T.equal(afterRecovery.lastUpdateAt, currentTime,
            "lazy recovery records authoritative world time")
        T.equal(record.ca.visitCount, 2,
            "a new Hoomans travel revision records one new visit")
        T.equal(#DTCommon.MarketEventPresentation.Summary(
            community.id, record, { now = currentTime }).events, 0,
            "the first event expires through normal runtime time resolution")

        -- Persist a new severe condition, then let the next normal Hoomans arrival
        -- register the shortage after the prior event's cooldown has elapsed.
        local shortageFixture = DTCommon.SettlementMarket.ApplyDelta(community.id, {
            categories = {
                Food = { supplyDelta = -0.7, demandDelta = 0.68 },
            },
        }, { now = 36 })
        T.truthy(shortageFixture, "normal market action creates shortage conditions")
        currentTime = 37
        local thirdTravel = {
            kind = "settlement",
            purpose = "settlement_admission",
            revision = 19,
        }
        local thirdArrival, thirdArrivalReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, thirdTravel, currentTime, group, {})
        T.truthy(thirdArrival, thirdArrivalReason)
        local shortageEventID = producer.EventID(community.id, "category_shortage", "Food")
        local shortage, shortageReason = DTCommon.MarketEvents.Get(shortageEventID)
        T.truthy(shortage, shortageReason)
        T.equal(shortage.type, "category_shortage",
            "normal Hoomans arrival registers the later shortage event")
        T.equal(shortage.startsAt, 37,
            "shortage starts through production runtime rather than test registration")

        local stockAfterEvent = DTCommon.Storage.LoadInventory(record)
        local stockVersionAfterEvent = record.v
        local replayed, replayReason = MobileSettlement.OnSettlementArrival(
            sourceFaction, target, thirdTravel, currentTime, group, {})
        T.truthy(replayed, replayReason)
        local stockAfterReplay = DTCommon.Storage.LoadInventory(record)
        T.equal(stockAfterReplay:count("Base.CannedBeans"),
            stockAfterEvent:count("Base.CannedBeans"),
            "replayed arrival keeps exact stock unchanged")
        T.equal(record.v, stockVersionAfterEvent,
            "replayed arrival does not apply a second exchange")
        T.equal(record.ca.visitCount, 3,
            "replayed arrival does not increment the visit ledger")

        local shortageContext = DTCommon.MarketPricing.BuildContext(record, nil, {
            settlementID = community.id,
            now = currentTime,
        })
        local shortageQuote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", shortageContext)
        T.equal(shortageQuote.eventPriceMultiplier, 1.25,
            "later shortage immediately changes the quote presentation")
        T.equal(shortageQuote.availabilityMultiplier, 0.65,
            "later shortage immediately changes availability presentation")
        local shortagePresentation = DTCommon.MarketEventPresentation.Summary(
            community.id, record, { now = currentTime })
        T.equal(shortagePresentation.activeEventCount, 1,
            "later shortage is visible in the common event presentation")
        T.equal(shortagePresentation.events[1].eventType, "category_shortage",
            "common presentation exposes the later typed event")

        -- Exercise the existing WorldKnowledge adapter with a deterministic Core
        -- ledger double; the adapter remains the production presentation boundary.
        local publishedFacts = {}
        package.preload["PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge"] =
            function()
                return {
                    Publish = function(specification)
                        publishedFacts[specification.factID] = specification
                        return { factID = specification.factID }
                    end,
                    Acquire = function(actorID, factID)
                        return { actorID = actorID, factID = factID }
                    end,
                    Context = function() return { references = {} } end,
                    Reset = function() return true end,
                }
            end
        local WorldKnowledge = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_WorldKnowledge.lua")
        local synced, syncReason = WorldKnowledge.SyncMarketEvents(traderID, {
            settlementID = community.id,
            now = currentTime,
        })
        T.truthy(synced, syncReason)
        T.equal(synced.activeEventCount, 1,
            "WorldKnowledge receives the active production event")
        T.equal(#synced.facts, 1,
            "WorldKnowledge publishes one bounded market-event fact")

        -- Exercise the unified Radio OS trader source, which consumes the same bounded
        -- MarketEventPresentation projection as the WorldKnowledge path.
        local radioSource = nil
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS"] = function()
            return {
                RegisterApp = function() return true end,
                UnregisterApp = function() return true end,
                RegisterActorChannelSource = function(id, spec)
                    if id == "dynamictrading:traders" then radioSource = spec end
                    return true
                end,
            }
        end
        package.preload["PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge"] = function()
            return {}
        end
        local radioDefinition = loadSource(
            "DTCommon", "client", "DTCommon/DTCommon_RadioOS.lua")
        T.truthy(radioDefinition and radioSource,
            "unified radio registers its single production trader channel source")
        local radioRows = radioSource.listActors({ player = player, active = true })
        T.equal(#radioRows, 1,
            "unified radio lists the bound Hoomans trader")
        T.equal(radioRows[1].marketEvents[1].eventType,
            "category_shortage",
            "unified radio presents the active production event")

        -- Reload the authoritative DT persistence readers over ModStorage binary shards
        -- and prove that market, event, and exact stock state survive.
        T.installMemoryStorage()
        T.truthy(DTCommon.Storage.SaveAll(true), "save DT binary shards before reload")
        local savedRequireForReload = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while reloading DTCommon: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequireForReload
        DTCommon.Storage = reloadedStorage
        T.truthy(reloadedStorage.LoadAll(), "load DT binary shards after reload")
        DTCommon.MarketEvents = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEvents.lua")
        DTCommon.SettlementMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.MarketEventPresentation = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketEventPresentation.lua")
        local reloadedMarket = DTCommon.SettlementMarket.Get(community.id)
        local reloadedEvent, reloadedEventReason = DTCommon.MarketEvents.Get(shortageEventID)
        T.truthy(reloadedMarket, "reloaded market remains persisted")
        T.truthy(reloadedEvent, reloadedEventReason)
        T.equal(reloadedMarket.profileID, "farm",
            "reloaded market preserves its bounded profile")
        T.equal(reloadedEvent.type, "category_shortage",
            "reloaded event preserves its typed definition")
        T.equal(reloadedEvent.startsAt, shortage.startsAt,
            "reloaded event preserves its timing")
        local reloadedStock = reloadedStorage.LoadInventory(record)
        T.equal(reloadedStock:count("Base.Unrelated"),
            stockAfterReplay:count("Base.Unrelated"),
            "reloaded stock preserves unrelated inventory")
    end)

    T.test("m9e_resident_market_context", function()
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

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end
            function store:iterate()
                local cursor = 0
                return function()
                    cursor = cursor + 1
                    local record = self.rows[cursor]
                    return record and cloneRecord(record) or nil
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
            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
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
        local modData = {}
        local community = {
            id = "community_m9e_farm",
            factionID = "faction_m9e_settlement",
            name = "M9E Farm",
            mode = "settled",
            status = "active",
            siteID = "site_m9e_farm",
            capacity = { population = 12 },
            memberIDs = { npc_m9e_trader = true },
        }
        local faction = {
            id = community.factionID,
            status = "active",
            archetypeID = "settler",
            tags = { settlementType = "farm" },
            memberIDs = { npc_m9e_trader = true, npc_m9e_worker = true },
        }
        local members = {
            { npcID = "npc_m9e_trader", affiliation = { role = "trader" } },
            { npcID = "npc_m9e_worker", affiliation = { role = "worker" } },
        }

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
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
        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                if fullType == "Base.Unrelated" then return { price = 25 } end
                return nil
            end,
        })


        PNC = {
            Core = { DeepCopy = copy, IsAuthority = function() return authority end },
            FactionConstants = {
                MOBILE_TRAVEL_SETTLEMENT = "settlement",
                MOBILE_TRAVEL_PURPOSE_ADMISSION = "settlement_admission",
                MOBILE_TRAVEL_PURPOSE_HOSTILE_CONTACT = "hostile_contact",
            },
            DirectorConfig = { MOBILE_SETTLEMENT_VISIT_HOURS = 12 },
            Communities = {
                Get = function(id)
                    return tostring(id) == community.id and copy(community) or nil
                end,
                GetForFaction = function(id)
                    return tostring(id) == faction.id and { copy(community) } or {}
                end,
            },
            Factions = {
                Get = function(id)
                    return tostring(id) == faction.id and faction or nil
                end,
                GetMembers = function(id)
                    return tostring(id) == faction.id and members or {}
                end,
                GetRelation = function() return nil end,
                IsMobileGroup = function() return false end,
            },
            SettlementTraderStaffing = {
                TraderMember = function(id)
                    return tostring(id) == faction.id and "npc_m9e_trader" or nil
                end,
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
            API = {
                Travel = {
                    RegisterArrivalHandler = function() return true end,
                },
            },
        }

        function isServer() return true end
        function isClient() return false end
        function getGameTime()
            return { getWorldAgeHours = function() return 10 end }
        end

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected dependency while loading DTCommon: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        DTCommon.Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()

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
            error("unexpected dependency while loading stock: " .. tostring(moduleName))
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
            error("unexpected dependency while loading registry: " .. tostring(moduleName))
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
            error("unexpected dependency while loading service: " .. tostring(moduleName))
        end
        DTCommon.TraderService = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire

        -- Load the same Hoomans-owned community/arrival bridge used by production.
        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        local TraderBinding = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementTrader.lua")
        T.truthy(Settlement.ProvisionMarket, "market provisioning seam is available")

        T.falsy(DTCommon.SettlementMarket.Get(community.id),
            "resident acceptance starts with no pre-created DT market")
        local bound, bindReason = TraderBinding.EnsureTraderForFaction(faction.id)
        T.truthy(bound, bindReason)
        T.equal(bindReason, "bound", "newly staffed resident binds once")

        local traderID = TraderBinding.TraderIDFor(faction.id)
        local record = DTCommon.TraderService.GetRecord(traderID)
        local market = DTCommon.SettlementMarket.Get(community.id)
        T.truthy(market, "resident binding provisions the canonical community market")
        T.equal(market.settlementID, community.id, "market uses community.id")
        T.equal(market.profileID, "farm", "market profile uses bounded Hoomans tags")
        T.equal(record.ca.homeSettlementID, community.id,
            "home context stores the canonical community identity")
        T.equal(record.ca.currentSettlementID, community.id,
            "first pricing context is the resident home market")
        T.falsy(record.ca.lastSettlementID,
            "home binding does not fabricate a commercial visit")
        T.equal(record.ca.visitCount, 0,
            "home binding does not increment commercial visit count")
        T.falsy(record.ca.lastVisitID,
            "home binding does not fabricate a visit id")

        local beforeStock = DTCommon.Storage.LoadInventory(record)
        local beforeUnrelated = beforeStock:count("Base.Unrelated")
        local beforeVersion = record.v
        local beforeBudget = record.b
        local beforePressure = market.categories.Food.supply
        local context = DTCommon.MarketPricing.BuildContext(record, nil, { now = 10 })
        local quote = DTCommon.MarketPricing.GetItemContext(
            "Base.CannedBeans", context)
        T.equal(context.settlementID, community.id,
            "pricing resolves the local market without an explicit visit")
        T.equal(quote.marketSupply, 0.85,
            "quote uses the resident farm market supply")
        T.equal(quote.marketDemand, 0.25,
            "quote uses the resident farm market demand")
        local snapshot = DTCommon.TraderService.Snapshot(traderID)
        T.truthy(snapshot, "resident snapshot is available")
        T.equal(snapshot.settlementID, community.id,
            "snapshot exposes the resident local market")

        local repeated, repeatedReason = TraderBinding.EnsureTraderForFaction(faction.id)
        T.truthy(repeated, repeatedReason)
        T.equal(repeatedReason, "already_bound", "resident binding is idempotent")
        local afterMarket = DTCommon.SettlementMarket.Get(community.id)
        local afterRecord = DTCommon.TraderService.GetRecord(traderID)
        local afterStock = DTCommon.Storage.LoadInventory(afterRecord)
        T.equal(afterRecord.v, beforeVersion, "context refresh does not reroll stock")
        T.equal(afterRecord.b, beforeBudget, "context refresh does not change budget")
        T.equal(afterStock:count("Base.Unrelated"), beforeUnrelated,
            "context refresh preserves exact stock")
        T.equal(afterMarket.categories.Food.supply, beforePressure,
            "context refresh does not mutate market pressure")
        T.equal(afterRecord.ca.lastSettlementID, nil,
            "repeat resident binding still has no commercial history")
        T.equal(afterRecord.ca.visitCount, 0,
            "repeat resident binding still has no visit count")
    end)

    T.test("settlement_baseline_contract", function()
        -- uses shared kernel T
        local persistentStore = {
            records = {
                { fullType = "Base.Bandage", quantity = 4 },
                { fullType = "Base.CannedBeans", quantity = 2 },
            },
        }
        local record = {
            s = "READY",
            v = 7,
            b = 500,
            i = { version = 1, rows = 2 },
            ca = {},
        }
        local seedCalls = 0
        local snapshotCalls = 0
        local authority = true

        DTCommon = {
            STATUS_READY = "READY",
            STATUS_AWAY = "AWAY",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            Storage = {
                IsAuthority = function() return authority end,
                LoadInventory = function() return persistentStore end,
            },
            TraderSupport = {},
            TraderStock = {
                New = function()
                    seedCalls = seedCalls + 1
                    error("snapshot must not seed stock")
                end,
                SnapshotItems = function(_, store)
                    snapshotCalls = snapshotCalls + 1
                    return store.records
                end,
            },
            TraderService = {},
            DEFAULT_STOCK = {},
        }
        DTCommon.TraderSupport.Bounded = function(value, maximum)
            value = tostring(value or "")
            return #value > maximum and string.sub(value, 1, maximum) or value
        end

        local Policy = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        local savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return Policy
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory"
                or moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants"
                or moduleName == "PsychopatzCore/Economy/PsychopatzCurrency"
            then
                return {}
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected module in settlement baseline: " .. tostring(moduleName))
        end
        local Service = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire
        Service.GetRecord = function() return record end
        Service.Get = function(traderID)
            return {
                traderID = traderID,
                stockVersion = record.v,
                items = {},
            }
        end

        local first, firstReason = Service.Snapshot("trader:persistent")
        T.truthy(first, firstReason)
        T.equal(#first.items, 2, "first snapshot exposes persisted stock")
        local second, secondReason = Service.Snapshot("trader:persistent")
        T.truthy(second, secondReason)
        T.equal(#second.items, 2, "reopening exposes the same stock")
        T.equal(seedCalls, 0, "opening a trader never rerolls stock")
        T.equal(snapshotCalls, 2, "snapshots load the existing inventory each time")
        T.equal(record.i.rows, 2, "serialized stock envelope remains untouched")

        local missingContext, missingContextReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            visitID = "visit:missing-context",
        })
        T.equal(missingContext, nil, "visit without a settlement identity is rejected")
        T.equal(missingContextReason, "settlement_required",
            "missing settlement identity has an explicit reason")

        local visit, visitReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            settlementID = "community_alpha",
            visitID = "visit:alpha:1",
            now = 12,
        })
        T.truthy(visit, visitReason)
        T.equal(visit.lastSettlementID, "community_alpha",
            "visit stores the supplied settlement context")
        local duplicate, duplicateReason = Policy.MarkVisit(record, {
            authority = "server",
            atSettlement = true,
            settlementID = "community_alpha",
            visitID = "visit:alpha:1",
            now = 12,
        })
        T.equal(duplicate, nil, "duplicate visit is rejected")
        T.equal(duplicateReason, "duplicate_visit", "duplicate visit reason is stable")

        authority = false
        local rejected = Service.ExecuteTradeBasket(nil, {
            traderID = "trader:persistent",
            requestID = "trade:client",
            observedStockVersion = record.v,
            buyRows = { { fullType = "Base.Bandage", quantity = 1 } },
            sellRows = {},
        })
        T.equal(rejected.accepted, false, "client-side trade execution is rejected")
        T.equal(rejected.reason, "server_authority_required",
            "trade authority rejection is explicit")
    end)

    T.test("settlement_exchange", function()
        -- uses shared kernel T
        local loadSource = T.load

        local TYPE_BY_ID = {
            [1] = "Base.Bandage",
            [2] = "Base.CannedBeans",
            [3] = "Base.Unrelated",
        }
        local ID_BY_TYPE = {
            ["Base.Bandage"] = 1,
            ["Base.CannedBeans"] = 2,
            ["Base.Unrelated"] = 3,
        }

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore()
            local store = {
                rows = {
                    { [1] = 1, [2] = 2 },
                    { [1] = 3, [2] = 3 },
                },
            }

            function store:iterate()
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
                    return record and cloneRecord(record) or nil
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

            function store:remove(fullType, quantity)
                local typeID = ID_BY_TYPE[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                if type(record) ~= "table" or not record[1] or not record[2] then
                    return false, "invalid_record"
                end
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end

            return store
        end

        local function quantities(store)
            local output = {}
            for index = 1, #store.rows do
                local fullType = TYPE_BY_ID[store.rows[index][1]]
                output[fullType] = store.rows[index][2]
            end
            return output
        end

        local authority = true
        local record = { v = 4, b = 5, i = { serialized = "old" } }
        local currentStore = newStore()
        local saveShouldFail = false
        local saveCalls = 0
        local stockTransmissions = 0
        local marketApplyCalls = 0
        local marketGets = 0
        local marketRevisionRace = false
        local stockVersionRace = false
        local recordGets = 0
        local market = {
            revision = 11,
            categories = {
                Food = { supply = 0.8, demand = 0.2 },
                Medical = { supply = 0.2, demand = 0.8 },
            },
        }

        local function copyMarket()
            return {
                revision = market.revision,
                categories = {
                    Food = {
                        supply = market.categories.Food.supply,
                        demand = market.categories.Food.demand,
                    },
                    Medical = {
                        supply = market.categories.Medical.supply,
                        demand = market.categories.Medical.demand,
                    },
                },
            }
        end

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        local Constants = { TYPE_ID = 1, QUANTITY = 2 }

        DTCommon = {
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            Storage = {
                IsAuthority = function() return authority end,
                LoadInventory = function() return currentStore end,
                SaveInventory = function(target)
                    saveCalls = saveCalls + 1
                    if saveShouldFail then return false, "save_failed" end
                    target.i = { serialized = "saved", rows = #currentStore.rows }
                    return true
                end,
            },
            TraderStock = {
                Quote = function(fullType, operation)
                    if not ID_BY_TYPE[fullType] then
                        return { ok = false, reason = "unknown_item" }
                    end
                    return {
                        ok = true,
                        fullType = fullType,
                        unitPrice = operation == "SELL" and 5 or 10,
                    }
                end,
                EncodeItem = function(fullType, quantity)
                    local typeID = ID_BY_TYPE[fullType]
                    return typeID and { [1] = typeID, [2] = quantity } or nil,
                        typeID and nil or "item_type_unavailable"
                end,
                SaveAndTransmit = function() stockTransmissions = stockTransmissions + 1 end,
            },
            TraderSupport = {},
            CoreActorPolicy = {
                PriceContext = function() return { relationshipModifier = 0 } end,
            },
            SettlementMarket = {
                Get = function()
                    marketGets = marketGets + 1
                    local value = copyMarket()
                    if marketRevisionRace and marketGets >= 2 then
                        value.revision = 12
                    end
                    return value
                end,
                ApplyDelta = function(_, delta, options)
                    marketApplyCalls = marketApplyCalls + 1
                    if options.expectedRevision ~= market.revision then
                        return nil, "market_revision_conflict"
                    end
                    T.truthy(delta.categories.Food, "food pressure delta is present")
                    T.truthy(delta.categories.Medical, "medical pressure delta is present")
                    return { revision = market.revision + 1 }, true
                end,
            },
            MarketSenseGateway = {
                Get = function(fullType)
                    if fullType == "Base.Bandage" then
                        return { fullType = fullType, category = "Medical" }
                    end
                    if fullType == "Base.CannedBeans" then
                        return { fullType = fullType, category = "Food" }
                    end
                    return nil
                end,
                GetCandidates = function(category)
                    if category == "Food" then return { "Base.CannedBeans" } end
                    return {}
                end,
            },
            TraderService = {
                GetRecord = function()
                    recordGets = recordGets + 1
                    if stockVersionRace and recordGets >= 2 then record.v = 5 end
                    return record
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return Constants
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in settlement exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire

        local plan, planReason = Exchange.Plan("trader:exchange", "community_farm", {
            maxOperations = 4,
            maxUnits = 4,
        })
        T.truthy(plan, planReason)
        T.equal(#plan.operations, 2, "planner stays within the bounded exchange")
        T.equal(plan.operations[1].direction, "dispose", "shortage stock is disposed first")
        T.equal(plan.operations[1].fullType, "Base.Bandage",
            "disposal follows the MarketSense category")
        T.equal(plan.operations[2].direction, "acquire", "surplus stock is acquired")
        T.equal(plan.operations[2].fullType, "Base.CannedBeans",
            "acquisition follows the bounded category candidates")
        T.equal(plan.budgetAfter, 0, "planned budget never goes negative")
        T.equal(plan.deltas.Food.supplyDelta, -0.05,
            "acquisition records only its actual supply delta")
        T.equal(plan.deltas.Medical.supplyDelta, 0.05,
            "disposal records only its actual supply delta")

        marketGets = 0
        recordGets = 0
        saveCalls = 0
        stockTransmissions = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local executed, executeReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 24 })
        T.truthy(executed, executeReason)
        T.equal(executed.changed, true, "exchange commits actual operations")
        T.equal(executed.stockVersion, 5, "exchange increments stock version once")
        T.equal(executed.marketRevision, 12, "exchange returns the new market revision")
        T.equal(record.v, 5, "persistent stock version increments once")
        T.equal(record.b, 0, "persistent trader budget remains non-negative")
        T.equal(saveCalls, 1, "exchange serializes stock once")
        T.equal(stockTransmissions, 1, "exchange transmits stock once")
        T.equal(marketApplyCalls, 1, "exchange applies market pressure once")
        local afterExchange = quantities(currentStore)
        T.equal(afterExchange["Base.Bandage"], 1,
            "exchange changes only one unit of shortage stock")
        T.equal(afterExchange["Base.CannedBeans"], 1,
            "exchange acquires one bounded candidate")
        T.equal(afterExchange["Base.Unrelated"], 3,
            "unrelated existing stock is preserved")

        saveShouldFail = true
        marketRevisionRace = false
        stockVersionRace = false
        marketGets = 0
        recordGets = 0
        saveCalls = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local failed, failedReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 25 })
        T.equal(failed, nil, "save failure rejects the exchange")
        T.equal(failedReason, "save_failed", "save failure reason is preserved")
        T.equal(record.v, 4, "save failure restores stock version")
        T.equal(record.b, 5, "save failure restores budget")
        local afterSaveFailure = quantities(currentStore)
        T.equal(afterSaveFailure["Base.Bandage"], 2,
            "save failure restores disposed stock")
        T.equal(afterSaveFailure["Base.CannedBeans"], nil,
            "save failure removes acquired stock")
        T.equal(marketApplyCalls, 0, "save failure never mutates market pressure")

        saveShouldFail = false
        marketRevisionRace = true
        marketGets = 0
        recordGets = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local staleMarket, staleMarketReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 26 })
        T.equal(staleMarket, nil, "stale market plan is rejected before mutation")
        T.equal(staleMarketReason, "market_revision_conflict",
            "stale market plan has an explicit reason")
        T.equal(quantities(currentStore)["Base.Bandage"], 2,
            "stale market plan preserves stock")

        marketRevisionRace = false
        stockVersionRace = true
        marketGets = 0
        recordGets = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local staleStock, staleStockReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 27 })
        T.equal(staleStock, nil, "stale stock plan is rejected before mutation")
        T.equal(staleStockReason, "stock_version_conflict",
            "stale stock plan has an explicit reason")
        T.equal(quantities(currentStore)["Base.Bandage"], 2,
            "stale stock plan preserves exact stock")

        stockVersionRace = false
        market.categories.Food.supply = 0.5
        market.categories.Food.demand = 0.5
        market.categories.Medical.supply = 0.5
        market.categories.Medical.demand = 0.5
        marketGets = 0
        recordGets = 0
        saveCalls = 0
        marketApplyCalls = 0
        currentStore = newStore()
        record = { v = 4, b = 5, i = { serialized = "old" } }
        local unchanged, unchangedReason = Exchange.Execute(
            "trader:exchange", "community_farm", { now = 28 })
        T.truthy(unchanged, unchangedReason)
        T.equal(unchanged.changed, false, "balanced pressure produces no exchange")
        T.equal(saveCalls, 0, "no-op exchange does not save stock")
        T.equal(marketApplyCalls, 0, "no-op exchange does not mutate pressure")

        authority = false
        local denied, deniedReason = Exchange.Execute(
            "trader:exchange", "community_farm", {})
        T.equal(denied, nil, "client cannot execute settlement exchange")
        T.equal(deniedReason, "server_authority_required",
            "exchange authority rejection is explicit")
    end)

    T.test("settlement_logistics", function()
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

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end

            function store:iterate()
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
                    return record and cloneRecord(record) or nil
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

            function store:remove(fullType, quantity)
                local typeID = ID_BY_TYPE[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end

            return store
        end

        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local authority = true
        local modData = {}
        local transmissions = {}
        local travelStarts = {}
        local registered = {}
        local traderID = "trader:two-settlement-lifecycle"
        local npcID = "npc:two-settlement-lifecycle"
        local record = {
            v = 0,
            b = 200,
            s = "AWAY",
            p = npcID,
            g = "faction:caravan",
            i = { rows = { { [1] = 2, [2] = 3 } } },
        }

        local Inventory = {
            getItemFullType = function(typeID) return TYPE_BY_ID[typeID] end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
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
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        modData[DTCommon.MODDATA_KEY] = {
            t = { [traderID] = record },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }

        PNC = {
            Communities = {
                Get = function(id)
                    if id == "settlement_a" then
                        return { id = id, status = "active", siteID = "site:a" }
                    end
                    if id == "settlement_b" then
                        return { id = id, status = "active", siteID = "site:b" }
                    end
                    return nil
                end,
                GetForFaction = function(id)
                    if id == "faction:caravan" then
                        return {
                            { id = "settlement_a", status = "active" },
                        }
                    end
                    return {}
                end,
            },
            API = {
                Travel = {
                    RegisterArrivalHandler = function(actionType, handler)
                        registered[actionType] = handler
                        return true
                    end,
                    Start = function(physicalNPC, request)
                        travelStarts[#travelStarts + 1] = {
                            npcID = physicalNPC,
                            request = request,
                        }
                        return { journeyId = "journey:started" }, "started"
                    end,
                },
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
        }

        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                return nil
            end,
        })

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected module in logistics storage: " .. tostring(moduleName))
        end
        DTCommon.MarketSchema = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua")
        local Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.MarketProfiles = loadMarketProfiles()
        DTCommon.Storage = Storage
        Storage.GetData().t[traderID] = record

        DTCommon.TraderSupport = {}
        local Support = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Constants.lua").TraderSupport
        DTCommon.TraderSupport = Support
        local Policy = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_CoreActorPolicy.lua")
        DTCommon.CoreActorPolicy = Policy

        local Catalog = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.MarketSenseGateway = Catalog
        local Registry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.SettlementMarket = Registry
        local Pricing = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketPricing.lua")
        DTCommon.MarketPricing = Pricing

        DTCommon.TraderStock = {}
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_TraderStock_Quote" or moduleName == "DTCommon/DTCommon_TraderStock_Snapshot" then return savedRequire(moduleName) end
            error("unexpected module in logistics stock: " .. tostring(moduleName))
        end
        local Stock = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderStock.lua")
        require = savedRequire
        DTCommon.TraderStock = Stock
        Stock.EncodeItem = function(fullType, quantity)
            local typeID = ID_BY_TYPE[fullType]
            if not typeID then return nil, "item_type_unavailable" end
            return { [1] = typeID, [2] = quantity }
        end
        Stock.SaveAndTransmit = function() end

        DTCommon.TraderService = {}
        savedRequire = require
        require = function(moduleName)
            if moduleName == "DTCommon/DTCommon_CoreActorPolicy" then
                return Policy
            end
            error("unexpected module in logistics registry: " .. tostring(moduleName))
        end
        local TraderRegistry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderRegistry.lua")
        require = savedRequire
        DTCommon.TraderService = TraderRegistry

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
                return Policy
            end
            if moduleName == "DTCommon/DTCommon_TraderService_Access" or moduleName == "DTCommon/DTCommon_TraderService_Basket" or moduleName == "DTCommon/DTCommon_TraderService_Settlement" or moduleName == "DTCommon/DTCommon_TraderService_Execution" then return savedRequire(moduleName) end
            error("unexpected module in logistics service: " .. tostring(moduleName))
        end
        local Service = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_TraderService.lua")
        require = savedRequire
        DTCommon.TraderService = Service

        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in logistics exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedRequire
        DTCommon.SettlementExchange = Exchange

        local farm, farmCreated = Registry.GetOrCreate("settlement_a", "farm")
        local military, militaryCreated = Registry.GetOrCreate(
            "settlement_b", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm market creation is persisted")
        T.equal(militaryCreated, true, "military market creation is persisted")
        T.truthy(Catalog.IsReady(),
            "logistics uses the canonical MarketSense gateway")
        T.falsy(Catalog.Diagnostics().persistentUniverseState,
            "logistics gateway owns no shadow catalog")

        local farmBefore = Registry.Get("settlement_a")
        local farmBeforeQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(record, nil, { settlementID = "settlement_a" }))
        local militaryBefore = Registry.Get("settlement_b")
        local militaryBeforeQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(record, nil, { settlementID = "settlement_b" }))
        T.truthy(farmBeforeQuote.ok, "farm quote resolves from intrinsic value")
        T.truthy(militaryBeforeQuote.ok, "military quote resolves from intrinsic value")
        T.truthy(militaryBeforeQuote.unitPrice > farmBeforeQuote.unitPrice,
            "shortage settlement quote is locally higher before logistics")

        DTLive = {}
        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        local handler = registered[Settlement.ARRIVAL_ACTION]
        T.truthy(handler, "Hoomans registers the settlement arrival action")
        T.truthy(PNC.Travel.Arrivals.StrictActionTypes[Settlement.ARRIVAL_ACTION],
            "settlement arrival remains strict")

        local startedA, startedAReason = Settlement.StartTraderTravel(
            traderID, "settlement_a", {
                destination = { x = 10, y = 20, z = 0 },
                arrivalAction = { visitID = "arrival:a" },
            })
        T.truthy(startedA, startedAReason)
        T.equal(travelStarts[1].npcID, npcID,
            "farm travel delegates the physical Hoomans NPC")
        T.equal(travelStarts[1].request.arrivalAction.settlementID, "settlement_a",
            "farm travel carries the canonical settlement ID")
        T.equal(travelStarts[1].request.arrivalAction.exchange, true,
            "farm travel enables partial exchange")

        local handledA, handledAReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:a", arrivedWorldHour = 10 },
            travelStarts[1].request.arrivalAction)
        T.truthy(handledA, handledAReason)
        T.equal(handledAReason, "settlement_visit",
            "farm arrival reaches the DT settlement visit seam")
        local afterFarmRecord = Service.GetRecord(traderID)
        local afterFarmStock = Storage.LoadInventory(afterFarmRecord)
        local farmAfter = Registry.Get("settlement_a")
        T.equal(afterFarmRecord.v, 1, "farm arrival commits exactly one stock version")
        T.equal(afterFarmStock:count("Base.CannedBeans"), 1,
            "farm surplus adds one carried food unit")
        T.equal(afterFarmStock:count("Base.Unrelated"), 3,
            "farm exchange preserves unrelated persistent stock")
        T.equal(afterFarmRecord.ca.lastSettlementID, "settlement_a",
            "farm arrival persists the canonical settlement identity")
        T.equal(afterFarmRecord.ca.visitCount, 1,
            "farm arrival records one lifecycle visit")
        T.truthy(farmAfter.categories.Food.supply
            < farmBefore.categories.Food.supply,
            "farm acquisition lowers local food supply")
        T.truthy(farmAfter.categories.Food.demand
            > farmBefore.categories.Food.demand,
            "farm acquisition raises local food demand")
        T.truthy(farmAfter.revision > farmBefore.revision,
            "farm acquisition commits a market revision")
        local farmAfterQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(afterFarmRecord, nil,
                { settlementID = "settlement_a" }))
        T.truthy(farmAfterQuote.unitPrice > farmBeforeQuote.unitPrice,
            "later farm quote reflects local acquisition pressure")

        local activeStorage = DTCommon.Storage
        local activeMarket = DTCommon.SettlementMarket
        T.installMemoryStorage()
        T.truthy(activeStorage.SaveAll(true), "save logistics stores before reload")
        savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected module during logistics reload: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = reloadedStorage
        T.truthy(reloadedStorage.LoadAll(), "load logistics stores after reload")
        DTCommon.SettlementMarket = nil
        local reloadedMarket = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local reloadedRecord = reloadedStorage.GetData().t[traderID]
        local reloadedStock = reloadedStorage.LoadInventory(reloadedRecord)
        local reloadedFarm = reloadedMarket.Get("settlement_a")
        T.equal(reloadedStock:count("Base.CannedBeans"), 1,
            "reloaded stock keeps the farm acquisition")
        T.equal(reloadedStock:count("Base.Unrelated"), 3,
            "reloaded stock keeps unrelated goods")
        near(reloadedFarm.categories.Food.supply,
            farmAfter.categories.Food.supply,
            "reloaded farm pressure is exact")
        T.equal(reloadedRecord.v, afterFarmRecord.v,
            "reloaded stock version is exact")
        DTCommon.Storage = activeStorage
        DTCommon.SettlementMarket = activeMarket

        local militaryAfterReload = Registry.Get("settlement_b")
        local militaryBeforeQuoteAgain = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(Service.GetRecord(traderID), nil,
                { settlementID = "settlement_b" }))
        T.equal(militaryAfterReload.revision, militaryBefore.revision,
            "military market remains unchanged before logistics")
        T.equal(militaryBeforeQuoteAgain.unitPrice, militaryBeforeQuote.unitPrice,
            "military quote remains local and unchanged before disposal")

        local startedB, startedBReason = Settlement.StartTraderTravel(
            traderID, "settlement_b", {
                destination = { x = 30, y = 40, z = 0 },
                arrivalAction = { visitID = "arrival:b" },
            })
        T.truthy(startedB, startedBReason)
        T.equal(travelStarts[2].npcID, npcID,
            "military travel keeps the same physical trader identity")
        T.equal(travelStarts[2].request.arrivalAction.settlementID, "settlement_b",
            "military travel carries the canonical settlement ID")

        local handledB, handledBReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:b", arrivedWorldHour = 20 },
            travelStarts[2].request.arrivalAction)
        T.truthy(handledB, handledBReason)
        T.equal(handledBReason, "settlement_visit",
            "military arrival reaches the same DT visit seam")
        local afterMilitaryRecord = Service.GetRecord(traderID)
        local afterMilitaryStock = Storage.LoadInventory(afterMilitaryRecord)
        local militaryAfter = Registry.Get("settlement_b")
        T.equal(afterMilitaryRecord.v, 2,
            "military arrival commits one additional stock version")
        T.equal(afterMilitaryStock:count("Base.CannedBeans"), 0,
            "military shortage disposes the carried food")
        T.equal(afterMilitaryStock:count("Base.Unrelated"), 3,
            "military disposal preserves unrelated persistent stock")
        T.equal(afterMilitaryRecord.ca.lastSettlementID, "settlement_b",
            "military arrival updates the canonical settlement identity")
        T.equal(afterMilitaryRecord.ca.visitCount, 2,
            "two distinct arrival IDs record two visits")
        T.truthy(militaryAfter.categories.Food.supply
            > militaryBefore.categories.Food.supply,
            "military disposal raises local food supply")
        T.truthy(militaryAfter.categories.Food.demand
            < militaryBefore.categories.Food.demand,
            "military disposal lowers local food demand")
        T.truthy(militaryAfter.revision > militaryBefore.revision,
            "military disposal commits a market revision")
        local militaryAfterQuote = Stock.Quote(
            "Base.CannedBeans", DTCommon.OP_BUY, nil,
            Pricing.BuildContext(afterMilitaryRecord, nil,
                { settlementID = "settlement_b" }))
        T.truthy(militaryAfterQuote.unitPrice < militaryBeforeQuote.unitPrice,
            "later military quote reflects local disposal pressure")

        local duplicateVersion = afterMilitaryRecord.v
        local duplicateBudget = afterMilitaryRecord.b
        local duplicateRevision = militaryAfter.revision
        local duplicate, duplicateReason = handler(
            { id = npcID },
            { state = "arrived", journeyId = "journey:b", arrivedWorldHour = 20 },
            travelStarts[2].request.arrivalAction)
        T.truthy(duplicate, "replayed arrival is handled idempotently")
        T.equal(duplicateReason, "duplicate_visit",
            "replayed arrival returns the duplicate visit reason")
        T.equal(Service.GetRecord(traderID).v, duplicateVersion,
            "duplicate arrival does not increment stock version")
        T.equal(Service.GetRecord(traderID).b, duplicateBudget,
            "duplicate arrival does not repeat the transaction")
        T.equal(Registry.Get("settlement_b").revision, duplicateRevision,
            "duplicate arrival does not increment market revision")
        local finalStock = Storage.LoadInventory(Service.GetRecord(traderID))
        T.equal(finalStock:count("Base.CannedBeans"), 0,
            "duplicate arrival does not recreate disposed food")
        T.equal(finalStock:count("Base.Unrelated"), 3,
            "duplicate arrival keeps exact persistent stock")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "logistics persistence scheduled coalesced sync")
    end)

    T.test("settlement_market_pressure", function()
        -- uses shared kernel T
        local authority = true
        local marketKey = "DTCommon.SettlementMarkets"
        local modData = {}

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            MarketSchema = T.load(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
        }
        DTCommon.MarketProfiles = loadMarketProfiles()
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function() return true end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if id and id ~= "" then return { id = id, status = "active" } end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            error("unexpected module in market pressure: " .. tostring(moduleName))
        end
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local farm, farmCreated = Registry.GetOrCreate("community_farm", "farm")
        local military, militaryCreated = Registry.GetOrCreate(
            "community_military", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm creation is reported")
        T.equal(militaryCreated, true, "military creation is reported")
        T.equal(farm.categories.Food.supply, 0.85,
            "farm profile has high food supply")
        T.equal(military.categories.Food.supply, 0.35,
            "military profile has low food supply")
        T.equal(farm.categories.Food.demand, 0.25,
            "farm profile has low food demand")
        T.equal(military.categories.Food.demand, 0.75,
            "military profile has high food demand")

        local pressured, pressureChanged = Registry.ApplyDelta("community_farm", {
            categories = {
                Food = { supplyDelta = -0.5, demandDelta = 0.4 },
            },
            wealthDelta = 0.2,
        }, {
            expectedRevision = 0,
            now = 10,
        })
        T.truthy(pressured, "market pressure mutation succeeds")
        T.equal(pressureChanged, true, "market pressure reports a change")
        T.equal(pressured.revision, 1, "pressure mutation advances market revision")
        T.equal(pressured.lastUpdateAt, 10, "pressure mutation records its time")
        T.equal(pressured.categories.Food.supply, 0.35,
            "pressure mutation lowers food supply")
        T.equal(pressured.categories.Food.demand, 0.65,
            "pressure mutation raises food demand")
        T.equal(pressured.wealth, 0.8, "pressure mutation clamps wealth")
        T.equal(Storage.GetMarketData().markets.community_farm.revision, 1,
            "pressure mutation persists market revision")
        T.equal(modData["DTCommon.Traders"], nil,
            "market pressure does not create trader stock state")

        local stale, staleReason = Registry.ApplyDelta("community_farm", {
            Food = { supplyDelta = 0.1 },
        }, { expectedRevision = 0, now = 11 })
        T.equal(stale, nil, "stale pressure mutation is rejected")
        T.equal(staleReason, "market_revision_conflict",
            "stale pressure rejection is explicit")

        local recovered, recoveryChanged = Registry.Recover("community_farm", 1, {
            now = 11,
        })
        T.truthy(recovered, "market recovery succeeds")
        T.equal(recoveryChanged, true, "market recovery reports a change")
        T.equal(recovered.revision, 2, "recovery advances market revision")
        T.truthy(recovered.categories.Food.supply > 0.35
            and recovered.categories.Food.supply < 0.85,
            "recovery moves supply toward the profile baseline")
        T.truthy(recovered.categories.Food.demand < 0.65
            and recovered.categories.Food.demand > 0.25,
            "recovery moves demand toward the profile baseline")
        T.equal(recovered.lastUpdateAt, 11, "recovery records its time")

        local clone = Registry.GetOrCreate("community_farm_clone", "farm")
        Registry.ApplyDelta("community_farm_clone", {
            Food = { supplyDelta = -0.5, demandDelta = 0.4 },
        }, { expectedRevision = 0, now = 10 })
        local recoveredClone = Registry.Recover("community_farm_clone", 1, {
            now = 11,
        })
        near(recoveredClone.categories.Food.supply,
            recovered.categories.Food.supply,
            "identical recovery inputs are deterministic")
        near(recoveredClone.categories.Food.demand,
            recovered.categories.Food.demand,
            "identical recovery demand is deterministic")

        local fullyRecovered = Registry.Recover("community_farm", 100, { now = 111 })
        T.truthy(fullyRecovered.categories.Food.supply > 0.70
            and fullyRecovered.categories.Food.supply <= 0.85,
            "long recovery asymptotically approaches the farm supply baseline")
        T.truthy(fullyRecovered.categories.Food.demand < 0.35
            and fullyRecovered.categories.Food.demand >= 0.25,
            "long recovery asymptotically approaches the farm demand baseline")

        local custom = Registry.GetOrCreate("community_custom", {
            profileID = "farm",
            categories = { Food = { supply = 0.2 } },
        })
        T.equal(custom.categories.Food.supply, 0.2,
            "profile overrides can change one baseline field")
        T.equal(custom.categories.Food.demand, 0.25,
            "profile overrides preserve the other baseline field")
        local unknown = Registry.GetOrCreate("community_unknown", "not_a_profile")
        T.equal(unknown.profileID, "default", "unknown profiles use a safe default")

        local savedAllows = PsychopatzCore.RuntimeRole.AllowsServerCode
        T.installMemoryStorage()
        T.truthy(Storage.SaveAll(true), "save market pressure store before reload")
        local reloadRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            error("unexpected module during market reload: " .. tostring(moduleName))
        end
        local ReloadedStorage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = reloadRequire
        DTCommon.Storage = ReloadedStorage
        T.truthy(ReloadedStorage.LoadAll(), "load market pressure store after reload")
        PsychopatzCore.RuntimeRole.AllowsServerCode = savedAllows
        local ReloadedRegistry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        local reloadedFarm = ReloadedRegistry.Get("community_farm")
        T.truthy(reloadedFarm, "market state survives a storage reload")
        T.truthy(math.abs(reloadedFarm.categories.Food.supply
            - fullyRecovered.categories.Food.supply) < 0.001,
            "reloaded market keeps recovered supply")
        T.equal(reloadedFarm.profileID, "farm",
            "reloaded market keeps its profile identity")

        local profileDiagnostics = DTCommon.MarketProfiles.Diagnostics()
        T.equal(profileDiagnostics.profileCount, 6,
            "profile diagnostics expose the bounded profile set")
        T.truthy(profileDiagnostics.categoryCount > 0,
            "profile diagnostics expose category coverage")

        authority = false
        local denied, deniedReason = Registry.ApplyDelta("community_farm", {
            Food = { supplyDelta = 0.1 },
        })
        T.equal(denied, nil, "client pressure mutation is rejected")
        T.equal(deniedReason, "server_authority_required",
            "client pressure rejection is explicit")
    end)

    T.test("settlement_market_registry", function()
        -- uses shared kernel T
        local authority = true
        local marketKey = "DTCommon.SettlementMarkets"
        local modData = {
            [marketKey] = {
                schemaVersion = 0,
                revision = -2,
                markets = {
                    community_seed = {
                        profileID = "farm",
                        ignoredField = true,
                    },
                },
                ignoredField = true,
            },
        }
        local transmissions = {}

        DTCommon = {
            MARKET_MODDATA_KEY = marketKey,
            MarketSchema = T.load(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
        }
        DTCommon.SettlementDirectory = {
            Get = function(id)
                if id == "community_alpha" or id == "community_beta"
                    or id == "community_seed"
                then
                    return { settlementID = id, enabled = true }
                end
                if id == "community_closed" then
                    return nil, "settlement_not_found"
                end
                if id and id ~= "" then
                    return { settlementID = id, enabled = true }
                end
                return nil, "settlement_not_found"
            end,
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if id == "community_alpha" or id == "community_beta"
                        or id == "community_seed"
                    then
                        return { id = id, status = "active" }
                    end
                    if id == "community_closed" then
                        return { id = id, status = "closed" }
                    end
                    if id and id ~= "" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return {}
            end
            error("unexpected module in market registry: " .. tostring(moduleName))
        end
        local Storage = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = T.load(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")

        local data, dataReason = Storage.GetMarketData()
        T.truthy(data, dataReason)
        T.equal(data.schemaVersion, 2, "storage initializes canonical market envelope")
        T.equal(data.revision, 0, "storage starts at market revision 0")
        T.equal(data.ignoredField, nil, "storage drops unknown envelope fields")
        local normalizedSeed = DTCommon.MarketSchema.NormalizeMarketStore(modData[marketKey])
        T.equal(normalizedSeed.markets.community_seed.profileID, "farm",
            "schema keeps partial market defaults")
        T.equal(normalizedSeed.markets.community_seed.ignoredField, nil,
            "schema drops unknown market fields")
        data.markets.community_seed = normalizedSeed.markets.community_seed

        local alpha, created = Registry.GetOrCreate("community_alpha", {
            profileID = "farm",
            wealth = 0.75,
        })
        T.truthy(alpha, "active canonical settlement creates a market")
        T.equal(created, true, "new market reports creation")
        T.equal(alpha.settlementID, "community_alpha",
            "market stores the canonical settlement ID")
        T.equal(alpha.profileID, "farm", "market stores its profile")
        T.equal(Storage.GetMarketData().revision, 1,
            "market creation advances the persistent envelope revision")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "market creation schedules coalesced market projection sync")

        local sameAlpha, createdAgain = Registry.GetOrCreate("community_alpha", {
            profileID = "military",
        })
        T.equal(createdAgain, false, "existing market is not recreated")
        T.equal(sameAlpha.profileID, "farm", "existing profile is preserved")
        T.equal(Storage.GetMarketData().revision, 1,
            "reading an existing market does not write")

        sameAlpha.categories.food = { supply = 0, demand = 1 }
        local persistedAlpha = Registry.Get("community_alpha")
        T.equal(persistedAlpha.categories.food, nil,
            "market reads return a protected normalized copy")

        local beta, betaCreated = Registry.GetOrCreate("community_beta", "military")
        T.truthy(beta, "second active settlement creates a market")
        T.equal(betaCreated, true, "second market reports creation")
        T.equal(beta.profileID, "military", "second profile persists")

        local listed = Registry.List()
        T.equal(#listed, 3, "bounded registry lists all current markets")
        T.equal(listed[1].settlementID, "community_alpha",
            "registry list is deterministic")
        T.equal(listed[2].settlementID, "community_beta",
            "registry list remains sorted")
        T.equal(listed[3].settlementID, "community_seed",
            "migrated market remains registered")

        local committed, commitReason = Registry.Commit("community_alpha", {
            profileID = "farm",
            categories = { Food = { supply = 0.9, demand = 0.2 } },
        }, 0)
        T.truthy(committed, commitReason)
        T.equal(committed.revision, 1, "market commit advances its own revision")
        T.equal(committed.categories.Food.supply, 0.9,
            "market commit stores bounded category pressure")
        local stale, staleReason = Registry.Commit("community_alpha", {
            profileID = "farm",
        }, 0)
        T.equal(stale, nil, "stale market commits are rejected")
        T.equal(staleReason, "market_revision_conflict",
            "stale market commits have a stable reason")

        local diagnostics, diagnosticReason = Registry.Diagnostics()
        T.truthy(diagnostics, diagnosticReason)
        T.equal(diagnostics.marketCount, 3, "market diagnostics count records")
        T.equal(diagnostics.categoryCount, 1,
            "market diagnostics count compact categories")

        local closed, closedReason = Registry.GetOrCreate("community_closed", "farm")
        T.equal(closed, nil, "inactive settlement cannot create market state")
        T.equal(closedReason, "settlement_not_found",
            "inactive settlement rejection is explicit")

        authority = false
        local denied, deniedReason = Registry.GetOrCreate("community_beta", "farm")
        T.truthy(denied, "existing market remains readable on a client")
        T.equal(deniedReason, false, "client read does not attempt creation")
        local missing, missingReason = Registry.GetOrCreate("community_alpha_new", "farm")
        T.equal(missing, nil, "client cannot create a market")
        T.equal(missingReason, "server_authority_required",
            "client market creation is server-authoritative")
    end)

    T.test("settlement_visit_contract", function()
        -- uses shared kernel T
        local loadSource = T.load

        local registered = {}
        local calls = {}
        local seen = {}
        local travelStarts = {}

        DTCommon = {
            Storage = { IsAuthority = function() return true end },
            SettlementMarket = {
                GetOrCreate = function(settlementID, options)
                    return { id = settlementID, options = options }, true
                end,
            },
            TraderService = {
                GetRecord = function(traderID)
                    if traderID == "dt_caravan_1" then
                        return { p = "npc_trader_1", g = "faction_caravan_1" }
                    end
                    return nil
                end,
                ForEach = function(callback)
                    callback("dt_caravan_1", {
                        p = "npc_trader_1",
                        g = "faction_caravan_1",
                        m = { "npc_trader_1", "npc_guard_1" },
                    })
                end,
                MarkSettlementVisit = function(traderID, options)
                    calls[#calls + 1] = { traderID = traderID, options = options }
                    if seen[options.visitID] then return nil, "duplicate_visit" end
                    seen[options.visitID] = true
                    return {
                        traderID = traderID,
                        visitCount = #calls,
                    }
                end,
            },
        }

        PNC = {
            Communities = {
                Get = function(id)
                    if id == "community_target" then
                        return { id = id, status = "active", siteID = "community_site_target" }
                    end
                    return nil
                end,
                GetForFaction = function(id)
                    if id == "faction_target" then
                        return {
                            { id = "community_target", status = "active", siteID = "community_site_target" },
                        }
                    end
                    return {}
                end,
            },
            API = {
                Travel = {
                    RegisterArrivalHandler = function(id, handler)
                        registered[id] = handler
                        return true
                    end,
                    Start = function(npcID, request)
                        travelStarts[#travelStarts + 1] = {
                            npcID = npcID,
                            request = request,
                        }
                        return { journeyId = "journey:started" }, "started"
                    end,
                },
            },
            Travel = { Arrivals = { StrictActionTypes = {} } },
        }
        DTLive = {}

        local Settlement = loadSource(
            "DTLive", "server", "DTLive/DTLive_SettlementVisit.lua")
        T.truthy(registered[Settlement.ARRIVAL_ACTION],
            "Hoomans arrival handler is registered")
        T.truthy(PNC.Travel.Arrivals.StrictActionTypes[Settlement.ARRIVAL_ACTION],
            "settlement arrival action is strict")
        T.equal(Settlement.SettlementIDForFaction("faction_target"),
            "community_target", "active Hoomans community is canonical settlement ID")

        local started, startedReason = Settlement.StartTraderTravel(
            "dt_caravan_1", "community_target", {
                destination = { x = 100, y = 200, z = 0 },
                metadata = { route = "test" },
            })
        T.truthy(started, startedReason)
        T.equal(#travelStarts, 1, "settlement travel delegates to Hoomans once")
        T.equal(travelStarts[1].npcID, "npc_trader_1",
            "settlement travel uses the physical Hoomans NPC identity")
        T.equal(travelStarts[1].request.ownerMod, "DynamicTrading",
            "travel action identifies DynamicTrading as the owner")
        T.equal(travelStarts[1].request.ownerRef, "dt_caravan_1",
            "travel action keeps the DT trader reference")
        T.equal(travelStarts[1].request.arrivalAction.type,
            Settlement.ARRIVAL_ACTION, "travel action uses the strict DT type")
        T.equal(travelStarts[1].request.arrivalAction.settlementID,
            "community_target", "travel action uses canonical settlement identity")
        T.equal(travelStarts[1].request.arrivalAction.exchange, true,
            "travel action defaults to partial exchange")
        local noExchange = Settlement.StartTraderTravel(
            "dt_caravan_1", "community_target", {
                destination = { x = 300, y = 400, z = 0 },
                exchange = false,
            })
        T.truthy(noExchange, "travel action can explicitly disable exchange")
        T.equal(travelStarts[2].request.arrivalAction.exchange, false,
            "travel action preserves explicit exchange opt-out")

        local handler = registered[Settlement.ARRIVAL_ACTION]
        local handled, handledReason = handler(
            { id = "npc_trader_1" },
            {
                state = "arrived",
                journeyId = "journey:one",
                arrivedWorldHour = 42,
            },
            {
                type = Settlement.ARRIVAL_ACTION,
                settlementID = "community_target",
                exchange = true,
            },
            "route_complete"
        )
        T.truthy(handled, handledReason)
        T.equal(handledReason, "settlement_visit", "arrival forwards one visit")
        T.equal(#calls, 1, "one DT visit call is made")
        T.equal(calls[1].traderID, "dt_caravan_1", "arrival resolves trader by NPC")
        T.equal(calls[1].options.authority, "server", "arrival is server-authoritative")
        T.equal(calls[1].options.atSettlement, true, "arrival carries settlement context")
        T.equal(calls[1].options.settlementID, "community_target",
            "arrival uses canonical community identity")
        T.equal(calls[1].options.exchange, true,
            "arrival forwards bounded exchange intent")
        T.contains(calls[1].options.visitID, "journey:one",
            "arrival visit ID is derived from the journey")

        local duplicate, duplicateReason = handler(
            { id = "npc_trader_1" },
            {
                state = "arrived",
                journeyId = "journey:one",
                arrivedWorldHour = 42,
            },
            {
                type = Settlement.ARRIVAL_ACTION,
                settlementID = "community_target",
            },
            "arrival_recovery"
        )
        T.truthy(duplicate, "duplicate arrival is treated as handled")
        T.equal(duplicateReason, "duplicate_visit",
            "duplicate arrival preserves the DT idempotency reason")

        local invalid, invalidReason = handler(
            { id = "npc_trader_1" },
            { state = "arrived", journeyId = "journey:two" },
            { type = Settlement.ARRIVAL_ACTION },
            "route_complete"
        )
        T.equal(invalid, false, "arrival without settlement context is rejected")
        T.equal(invalidReason, "settlement_required",
            "arrival context failure is explicit")
    end)

    T.test("two_settlement_exchange", function()
        -- uses shared kernel T
        local loadSource = T.load

        local function cloneRecord(record, quantity)
            return {
                [1] = record[1],
                [2] = quantity == nil and record[2] or quantity,
            }
        end

        local function newStore(rows)
            local store = { rows = {} }
            for index = 1, #(rows or {}) do
                store.rows[#store.rows + 1] = cloneRecord(rows[index])
            end

            function store:iterate()
                local index = 0
                return function()
                    index = index + 1
                    local record = self.rows[index]
                    return record and cloneRecord(record) or nil
                end
            end

            function store:count(fullType)
                local typeID = ({
                    ["Base.CannedBeans"] = 1,
                    ["Base.Unrelated"] = 2,
                })[fullType]
                local total = 0
                for index = 1, #self.rows do
                    if self.rows[index][1] == typeID then
                        total = total + self.rows[index][2]
                    end
                end
                return total
            end

            function store:remove(fullType, quantity)
                local typeID = ({
                    ["Base.CannedBeans"] = 1,
                    ["Base.Unrelated"] = 2,
                })[fullType]
                local remaining = math.floor(tonumber(quantity) or 0)
                local removed = {}
                if self:count(fullType) < remaining then
                    return false, "insufficient_quantity"
                end
                for index = #self.rows, 1, -1 do
                    local record = self.rows[index]
                    if record[1] == typeID and remaining > 0 then
                        local take = math.min(remaining, record[2])
                        removed[#removed + 1] = cloneRecord(record, take)
                        record[2] = record[2] - take
                        remaining = remaining - take
                        if record[2] <= 0 then table.remove(self.rows, index) end
                    end
                end
                return true, removed
            end

            function store:add(record)
                for index = 1, #self.rows do
                    if self.rows[index][1] == record[1] then
                        self.rows[index][2] = self.rows[index][2] + record[2]
                        return true
                    end
                end
                self.rows[#self.rows + 1] = cloneRecord(record)
                return true
            end

            return store
        end

        local function near(actual, expected, label)
            T.truthy(math.abs(actual - expected) < 0.000001, label)
        end

        local modData = {}
        local transmissions = {}
        local authority = true
        local record = {
            v = 0,
            b = 20,
            i = { rows = { { [1] = 2, [2] = 3 } } },
        }

        local Inventory = {
            getItemFullType = function(typeID)
                if typeID == 1 then return "Base.CannedBeans" end
                if typeID == 2 then return "Base.Unrelated" end
                return nil
            end,
        }
        Inventory.Serializer = {
            serialize = function(store)
                local rows = {}
                local iterator = store:iterate()
                local item = iterator()
                while item do
                    rows[#rows + 1] = cloneRecord(item)
                    item = iterator()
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
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            MONEY_FULL_TYPE = "Base.Money",
            MarketSchema = loadSource(
                "DTCommon", "shared", "DTCommon/DTCommon_MarketSchema.lua"),
            MarketProfiles = loadMarketProfiles(),
        }
        PsychopatzCore = {
            RuntimeRole = { AllowsServerCode = function() return authority end },
        }
        ModData = {
            getOrCreate = function(key)
                modData[key] = modData[key] or {}
                return modData[key]
            end,
            transmit = function(key) transmissions[#transmissions + 1] = key end,
        }
        PNC = {
            Communities = {
                Get = function(id)
                    if id == "settlement_a" or id == "settlement_b" then
                        return { id = id, status = "active" }
                    end
                    return nil
                end,
            },
        }

        local savedRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            error("unexpected module in two-settlement storage: " .. tostring(moduleName))
        end
        local Storage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        require = savedRequire
        DTCommon.Storage = Storage
        local Registry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        DTCommon.SettlementMarket = Registry

        local MarketSenseStub = require "tests/support/market_sense_stub"
        MarketSense = MarketSenseStub.New({
            ["Base.CannedBeans"] = {
                fullType = "Base.CannedBeans",
                category = "Food",
                primary = "Food",
                availability = { status = "obtainable", obtainable = true },
                price = 100,
            },
        }, {
            getPriceDetails = function(fullType)
                if fullType == "Base.CannedBeans" then return { price = 100 } end
                return nil
            end,
        })
        local Catalog = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_MarketSenseGateway.lua")
        DTCommon.MarketSenseGateway = Catalog
        DTCommon.TraderSupport = {}
        DTCommon.CoreActorPolicy = {
            PriceContext = function() return { relationshipModifier = 0 } end,
        }
        DTCommon.TraderStock = {
            Quote = function(_, operation)
                return { ok = true, unitPrice = operation == "BUY" and 10 or 5 }
            end,
            EncodeItem = function(fullType, quantity)
                if fullType == "Base.CannedBeans" then
                    return { [1] = 1, [2] = quantity }
                end
                return nil, "item_type_unavailable"
            end,
            SaveAndTransmit = function() end,
        }
        DTCommon.TraderService = {
            GetRecord = function() return record end,
        }

        local savedExchangeRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangePlan" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangePlan.lua")
            end
            if moduleName == "DTCommon/DTCommon_SettlementExchangeCandidates" then
                return loadSource(
                    "DTCommon", "shared",
                    "DTCommon/DTCommon_SettlementExchangeCandidates.lua")
            end
            error("unexpected module in two-settlement exchange: " .. tostring(moduleName))
        end
        local Exchange = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementExchange.lua")
        require = savedExchangeRequire

        local farm, farmCreated = Registry.GetOrCreate("settlement_a", "farm")
        local military, militaryCreated = Registry.GetOrCreate("settlement_b", "military")
        T.truthy(farm, "farm market is created")
        T.truthy(military, "military market is created")
        T.equal(farmCreated, true, "farm market creation is persisted")
        T.equal(militaryCreated, true, "military market creation is persisted")
        T.truthy(Catalog.IsReady(),
            "exchange uses the canonical MarketSense gateway")
        T.falsy(Catalog.Diagnostics().persistentUniverseState,
            "exchange gateway owns no shadow catalog")

        local arrivedFarm, farmReason = Exchange.Execute(
            "trader:two-settlement", "settlement_a", { now = 10 })
        T.truthy(arrivedFarm, farmReason)
        T.equal(arrivedFarm.changed, true, "farm visit acquires food")
        T.equal(record.v, 1, "farm visit increments stock once")
        T.equal(record.b, 10, "farm acquisition uses the trader budget")
        local afterFarm = Storage.LoadInventory(record)
        T.equal(afterFarm:count("Base.CannedBeans"), 1,
            "farm visit adds one food unit")
        T.equal(afterFarm:count("Base.Unrelated"), 3,
            "farm visit preserves unrelated stock")
        local farmAfter = Registry.Get("settlement_a")
        near(farmAfter.categories.Food.supply, 0.8,
            "farm visit lowers local food surplus")
        near(farmAfter.categories.Food.demand, 0.27,
            "farm visit raises local food demand")

        local arrivedMilitary, militaryReason = Exchange.Execute(
            "trader:two-settlement", "settlement_b", { now = 20 })
        T.truthy(arrivedMilitary, militaryReason)
        T.equal(arrivedMilitary.changed, true, "military visit disposes carried food")
        T.equal(record.v, 2, "military visit increments stock once")
        T.equal(record.b, 15, "military disposal credits the trader")
        local afterMilitary = Storage.LoadInventory(record)
        T.equal(afterMilitary:count("Base.CannedBeans"), 0,
            "military visit disposes the carried food")
        T.equal(afterMilitary:count("Base.Unrelated"), 3,
            "military visit preserves unrelated stock")
        local militaryAfter = Registry.Get("settlement_b")
        near(militaryAfter.categories.Food.supply, 0.4,
            "military visit raises local food supply")
        near(militaryAfter.categories.Food.demand, 0.73,
            "military visit lowers local food demand")

        T.installMemoryStorage()
        T.truthy(Storage.SaveAll(true), "save two-settlement stores before reload")
        local savedReloadRequire = require
        require = function(moduleName)
            if moduleName == "PsychopatzCore/Inventory/PsychopatzInventory" then
                return Inventory
            end
            if moduleName == "DTCommon/DTCommon_SettlementMarket_GrowthAndFlow" then
                return savedReloadRequire(moduleName)
            end
            error("unexpected module during two-settlement reload: " .. tostring(moduleName))
        end
        local reloadedStorage = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_Storage.lua")
        DTCommon.Storage = reloadedStorage
        local reloadedRegistry = loadSource(
            "DTCommon", "shared", "DTCommon/DTCommon_SettlementMarket.lua")
        require = savedReloadRequire
        T.truthy(reloadedStorage.LoadAll(), "load two-settlement stores after reload")
        DTCommon.SettlementMarket = reloadedRegistry
        local reloadedFarm = reloadedRegistry.Get("settlement_a")
        local reloadedMilitary = reloadedRegistry.Get("settlement_b")
        T.truthy(reloadedFarm, "farm market survives a storage reload")
        T.truthy(reloadedMilitary, "military market survives a storage reload")
        near(reloadedFarm.categories.Food.supply, farmAfter.categories.Food.supply,
            "reloaded farm pressure remains exact")
        near(reloadedMilitary.categories.Food.supply,
            militaryAfter.categories.Food.supply,
            "reloaded military pressure remains exact")
        local reloadedStock = reloadedStorage.LoadInventory(record)
        T.equal(reloadedStock:count("Base.CannedBeans"), 0,
            "reloaded trader stock keeps the exchanged result")
        T.equal(reloadedStock:count("Base.Unrelated"), 3,
            "reloaded trader stock keeps unrelated goods")
        T.equal(DTCommon.StorageSync._pending.markets, true,
            "market persistence scheduled coalesced sync")
    end)

    T.test("pnc_settlement_trader_staffing", function()
        -- uses shared kernel T
        T.addPackagePaths()
        T.addPackagePaths({
            { "ProjectHoomans", "shared" },
            { "ProjectHoomans", "server" },
        })

        local SHARED =
            T.path("ProjectHoomans", "shared", "PNC/Core/")
        local SERVER =
            T.path("ProjectHoomans", "server", "PNC/")
        local DTLIVE =
            T.path("DTLive", "server", "DTLive/")

        local worldHour = 420
        local globalData = {}

        function isClient() return false end
        function isServer() return true end
        function getTimeInMillis() return worldHour * 3600000 end
        function ZombRand() return 11 end
        function getGameTime()
            return {
                getWorldAgeHours = function() return worldHour end,
            }
        end

        Events = {
            OnInitGlobalModData = { Add = function() end },
            OnGameStart = { Add = function() end },
            OnSave = { Add = function() end },
        }

        ModData = {
            getOrCreate = function(key)
                globalData[key] = globalData[key] or {}
                return globalData[key]
            end,
        }

        PNC = {}
        T.load(SHARED .. "Base/PNC_Core.lua")
        T.load(SHARED .. "Relationships/PNC_EntityRef.lua")
        T.load(SHARED .. "Factions/PNC_FactionConstants.lua")
        T.load(SHARED .. "Factions/PNC_FactionArchetypes.lua")
        require "PsychopatzCore/Actors/PsychopatzFactionBanners"
        T.load(SHARED .. "Factions/PNC_FactionDiplomacyMath.lua")
        T.load(SHARED .. "Factions/PNC_FactionIncidentDefinitions.lua")
        T.load(SHARED .. "Factions/PNC_FactionTypes.lua")
        T.load(SHARED .. "Communities/PNC_CommunityConstants.lua")

        local Types = PNC.FactionTypes
        local Archetypes = PNC.FactionArchetypes
        local Constants = PNC.FactionConstants
        local CommunityConstants = PNC.CommunityConstants

        local dirty = {}
        PNC.Registry = {
            Data = {},
            DirtyByID = dirty,
        }
        function PNC.Registry.Get(id)
            return PNC.Registry.Data[tostring(id)]
        end
        function PNC.Registry.EnsureLoaded() return true end
        function PNC.Registry.MarkDirty(record, _domain)
            record.recordRevision = (tonumber(record.recordRevision) or 0) + 1
            return true
        end

        local function newNPC(id)
            local record = {
                id = id,
                name = id,
                alive = true,
                tacticalClass = "neutral",
                affiliation = Types.NewAffiliation(),
                recordRevision = 0,
                presenceRevision = 1,
            }
            PNC.Registry.Data[id] = record
            return record
        end

        T.load(SERVER .. "Factions/PNC_FactionService.lua")

        local factionIndex = 0
        PNC.Factions.IDGenerator = function()
            factionIndex = factionIndex + 1
            return "faction_staffing_" .. tostring(factionIndex)
        end

        -- The settlement roster helpers live with the director they belong to.
        PNC.CommunityDirector = PNC.CommunityDirector or { Internal = {} }
        PNC.Communities = PNC.Communities or {}
        T.load(SERVER .. "Communities/CommunityDirector/PNC_CommunityDirector_Core.lua")
        T.load(DTLIVE .. "DTLive_SettlementTraderStaffing.lua")

        local H = PNC.CommunityDirector.Internal
        local Factions = PNC.Factions
        local Staffing = PNC.SettlementTraderStaffing

        -- 1. Role model: a settlement may hold a trader, and a member with no job is a
        --    civilian, while unrelated archetypes keep their own defaults.
        T.truthy(Constants.VALID_ROLES.trader, "trader is a valid faction role")
        T.equal(Constants.VALID_ROLES.worker, nil, "worker is not a faction role")
        T.equal(Archetypes.Get("settler").defaultRole, "civilian",
            "settler default role is a civilian")
        T.truthy(Archetypes.Get("settler").allowedRoles.trader,
            "settler allows a trader")
        T.equal(Archetypes.Get("settler").allowedRoles.worker, nil,
            "settler has no worker role")
        T.equal(Archetypes.Get("refugee").defaultRole, "civilian",
            "refugee default role is a civilian")
        T.truthy(Archetypes.Get("refugee").allowedRoles.trader,
            "refugee allows a trader")
        T.equal(Archetypes.Get("looter").defaultRole, "civilian",
            "looter roster unchanged")
        T.falsy(Archetypes.Get("looter").allowedRoles.trader,
            "looter camps stay coercion-only")
        T.falsy(Archetypes.Get("trader"),
            "Hoomans does not own the Dynamic Trading profile")

        -- 2. Settlement roster: leader, trader, guard, then specialists, then civilians.
        T.equal(H.FactionRole("settler", 1), "leader", "settlement leader slot")
        T.equal(H.FactionRole("settler", 2), "trader", "settlement trader slot")
        T.equal(H.FactionRole("settler", 3), "guard", "settlement guard slot")
        T.equal(H.FactionRole("settler", 4), "medic", "settlement medic slot")
        T.equal(H.FactionRole("settler", 10), "civilian",
            "a member with no job is a civilian")
        T.equal(H.FactionRole("refugee", 1), "leader", "refugee leader slot")
        T.equal(H.FactionRole("refugee", 2), "trader", "refugee trader slot")
        T.equal(H.FactionRole("refugee", 7), "civilian",
            "refugee member with no job is a civilian")
        T.equal(H.FactionRole("looter", 2), "raider", "looter roster unchanged")

        -- 3. Community roles derive from the faction role instead of a second table.
        T.equal(H.CommunityRole("leader"), "resident", "leader community role")
        T.equal(H.CommunityRole("guard"), "guard", "guard community role")
        T.equal(H.CommunityRole("medic"), "medic", "medic community role")
        T.equal(H.CommunityRole("trader"), "resident", "trader community role")
        T.equal(H.CommunityRole("farmer"), "resident", "farmer community role")
        T.equal(H.CommunityRole("worker"), "resident",
            "unknown faction role falls back to resident")
        T.equal(H.CommunityRole("civilian"), "resident", "civilian community role")
        T.truthy(CommunityConstants.VALID_ROLES[H.CommunityRole("trader")],
            "derived community role is valid")
        T.truthy(CommunityConstants.VALID_ROLES[H.CommunityRole("leader")],
            "derived leader community role is valid")

        -- 4. The role service now accepts a settlement trader and still rejects junk.
        local function createSettlement(archetypeID, roles, name)
            local ok, reason, faction = Factions.Create({
                name = name or ("Roster " .. tostring(archetypeID)),
                archetypeID = archetypeID,
                createdAt = worldHour,
            })
            T.truthy(ok, "create faction " .. tostring(archetypeID)
                .. " reason=" .. tostring(reason))
            local ids = {}
            for index = 1, #roles do
                local record = newNPC(
                    "npc_" .. tostring(faction.id)
                        .. "_" .. tostring(#ids + 1)
                )
                local added, addReason = Factions.AddNPC(
                    faction.id, record.id, { role = roles[index] })
                T.truthy(added, "add " .. tostring(roles[index])
                    .. " reason=" .. tostring(addReason))
                ids[#ids + 1] = record.id
            end
            return faction, ids
        end

        local legacy, legacyIDs = createSettlement(
            "settler", { "leader", "guard", "civilian" }, "Legacy Settlement")
        T.equal(
            Factions.GetNPCAffiliation(legacyIDs[3]).role,
            "civilian",
            "legacy member keeps its civilian role"
        )
        local promoted, promoteReason = Factions.SetNPCRole(legacyIDs[3], "trader")
        T.truthy(promoted, "settler accepts a trader role: "
            .. tostring(promoteReason))
        T.equal(Factions.GetNPCAffiliation(legacyIDs[3]).role, "trader",
            "trader role stored")
        local rejected, rejectReason = Factions.SetNPCRole(legacyIDs[1], "not_a_role")
        T.falsy(rejected, "unknown role rejected")
        T.equal(rejectReason, "role_not_allowed", "unknown role reason")

        -- 5. EnsureTrader reconciles a legacy settlement through the staffed path.
        local staffed, staffedReason = Staffing.EnsureTrader(legacy.id, worldHour)
        T.truthy(staffed, "legacy settlement staffed: " .. tostring(staffedReason))
        T.equal(staffedReason, "already_staffed",
            "an existing trader is not replaced")
        T.equal(Staffing.TraderMember(legacy.id), legacyIDs[3], "trader member lookup")

        local fresh, freshIDs = createSettlement(
            "settler", { "leader", "guard", "civilian" }, "Fresh Settlement")
        T.falsy(Staffing.TraderMember(fresh.id), "fresh settlement has no trader yet")
        local assigned, assignedReason = Staffing.EnsureTrader(fresh.id, worldHour)
        T.truthy(assigned, "civilian promoted: " .. tostring(assignedReason))
        T.equal(assignedReason, "trader_assigned", "assignment reason")
        T.equal(Staffing.TraderMember(fresh.id), freshIDs[3],
            "the member with no job became the trader")

        local small = createSettlement(
            "settler", { "leader", "guard" }, "Small Settlement")
        local smallOK, smallReason = Staffing.EnsureTrader(small.id, worldHour)
        T.falsy(smallOK, "a two member settlement is left alone")
        T.equal(smallReason, "too_small", "too small reason")

        local camp = createSettlement(
            "looter", { "leader", "raider", "civilian" }, "Looter Camp")
        local campOK, campReason = Staffing.EnsureTrader(camp.id, worldHour)
        T.falsy(campOK, "looter camps do not trade")
        T.equal(campReason, "archetype_not_eligible", "looter reason")

        local mobileFaction = createSettlement(
            "settler", { "leader", "trader", "guard" }, "Mobile Group")
        Factions.Registry.byID[mobileFaction.id].mobile = { active = true }
        local mobileOK, mobileReason = Staffing.EnsureTrader(mobileFaction.id, worldHour)
        T.falsy(mobileOK, "mobile groups are not settlements")
        T.equal(mobileReason, "mobile_group", "mobile reason")

        local ready = createSettlement(
            "settler", { "leader", "trader", "civilian" }, "Ready Settlement")
        local readyOK, readyReason = Staffing.EnsureTrader(ready.id, worldHour)
        T.truthy(readyOK, "already staffed settlement accepted")
        T.equal(readyReason, "already_staffed", "already staffed reason")

        -- 6. The bounded pass reports exactly what it did.
        local pending, pendingIDs = createSettlement(
            "settler", { "leader", "guard", "civilian", "civilian" }, "Pending Settlement")
        local summary = Staffing.Reconcile(worldHour)
        T.equal(summary.scanned, 7, "reconcile scanned every faction")
        T.equal(summary.staffed, 1, "reconcile staffed the pending settlement")
        T.equal(summary.alreadyStaffed, 3, "reconcile skipped staffed settlements")
        T.equal(summary.tooSmall, 1, "reconcile skipped the small settlement")
        T.equal(summary.skipped, 2, "reconcile skipped camp and mobile group")
        T.equal(summary.failed, 0, "reconcile had no failures")
        T.equal(summary.truncated, false, "reconcile stayed inside its budget")
        T.equal(Staffing.TraderMember(pending.id), pendingIDs[3],
            "reconcile promoted a member with no job")
        T.equal(Staffing.MINIMUM_MEMBERS, 3, "minimum roster documented")

        -- 7. A second pass changes nothing.
        local second = Staffing.Reconcile(worldHour)
        T.equal(second.staffed, 0, "second pass is a no-op")
        T.equal(second.failed, 0, "second pass has no failures")
        T.truthy(Staffing.StartHookRegistered, "world start hook registered")
    end)
end)

return T.finish("settlement_logistics.settlement_markets_recovery")
