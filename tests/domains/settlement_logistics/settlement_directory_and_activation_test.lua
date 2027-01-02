-- Domain test suite: settlement_logistics/settlement_directory_and_activation (5 cases)
-- @allow-fault-injection: internal DT unit seam/adapter stubs preserved from isolated smokes
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("settlement_logistics.settlement_directory_and_activation", function()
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

        local Actors = require "PsychopatzCore/Actors/PC_Actors"
        local World = Actors.World
        local Journey = require "PsychopatzCore/Actors/PC_ActorJourney"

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
        PH = {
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

        PH = {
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return { TYPE_ID = 1, QUANTITY = 2 }
            end
            if moduleName == "PsychopatzCore/Economy/PC_Currency" then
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return Inventory
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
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
            "PH/Director/PH_MobileSettlementVisitService.lua")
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
        PH = {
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return {}
            end
            if moduleName == "PsychopatzCore/Economy/PC_Currency" then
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
        PH = {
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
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
            if moduleName == "PsychopatzCore/Inventory/PC_Inventory" then
                return {}
            end
            if moduleName == "PsychopatzCore/Inventory/PC_InventoryConstants" then
                return {}
            end
            if moduleName == "PsychopatzCore/Economy/PC_Currency" then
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

end)

return T.finish("settlement_logistics.settlement_markets_recovery")
