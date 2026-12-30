-- Consolidated acceptance suite for Trader Archetypes, Logistics & Appetite Pipeline.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.archetype_logistics_appetite", function()
    local function loadDTBuiltins()
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        return {
            MarketProfiles = DTCommon.MarketProfiles,
            TraderArchetypes = DTCommon.TraderArchetypes,
            MarketEventRegistry = DTCommon.MarketEventRegistry,
            FluidCommerceRegistry = DTCommon.FluidCommerceRegistry,
        }
    end
    local function resetCommonModules()
        _G.DTCommon = {
            MONEY_FULL_TYPE = "Base.Money",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
            STATUS_READY = "ready",
            DEFAULT_TRADER_NAME = "Trader",
            DEFAULT_TRADER_ROLE = "Merchant",
            DEFAULT_CARAVAN_ID = "caravan",
        }
        for _, m in ipairs({
            "DTCommon/DTCommon_Config",
            "DTCommon/DTCommon_MarketSenseGateway",
            "DTCommon/DTCommon_MarketSchema",
            "DTCommon/DTCommon_TraderCapacity",
            "DTCommon/DTCommon_StockCuration",
            "DTCommon/DTCommon_StockGenerator",
            "DTCommon/DTCommon_TraderAppetite",
            "DTCommon/DTCommon_TraderRestock",
            "DTCommon/DTCommon_TraderPresets",
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Definitions/MarketProfiles/CoreProfiles",
            "DTCommon/Registries/TraderArchetypeRegistry",
            "DTCommon/Definitions/TraderArchetypes/FieldMedic",
            "DTCommon/Definitions/TraderArchetypes/Provisioner",
            "DTCommon/Definitions/TraderArchetypes/ArmsDealer",
            "DTCommon/Definitions/TraderArchetypes/Quartermaster",
            "DTCommon/Definitions/TraderArchetypes/Mechanic",
            "DTCommon/Definitions/TraderArchetypes/Builder",
            "DTCommon/Definitions/TraderArchetypes/Outfitter",
            "DTCommon/Definitions/TraderArchetypes/Tech",
            "DTCommon/Definitions/TraderArchetypes/Scavenger",
            "DTCommon/Definitions/TraderArchetypes/GeneralMerchant",
            "DTCommon/Definitions/TraderArchetypes/Drifter",
            "DTCommon/Definitions/TraderArchetypes/Farmer",
            "DTCommon/Definitions/TraderArchetypes/Butcher",
            "DTCommon/Definitions/TraderArchetypes/Outdoorsman",
            "DTCommon/Definitions/TraderArchetypes/Bartender",
            "DTCommon/Definitions/TraderArchetypes/Blacksmith",
            "DTCommon/Definitions/TraderArchetypes/Archivist",
            "DTCommon/Definitions/TraderArchetypes/Pawnbroker",
            "DTCommon/Definitions/TraderArchetypes/HomeGoods",
            "DTCommon/Definitions/TraderArchetypes/Police",
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
            "DTCommon/Registries/FluidCommerceRegistry",
            "DTCommon/Definitions/Fluids/CoreFluids",
        }) do
            package.loaded[m] = nil
        end
    end

    local function installCatalogMock(items, globalPricePercent)
        local byType = {}
        for i = 1, #items do byType[items[i].fullType] = items[i] end
        _G.MarketSense = {
            IsCatalogReady = function() return true end,
            QueryItems = function(req) return _G.MarketSense.SampleItems(req) end,
            GetActivePolicy = function()
                return { global = { globalPricePercent = globalPricePercent or 100 } }
            end,
            GetCatalogItem = function(ft)
                local row = byType[ft]
                if not row or row.blacklisted then return nil, "market_item_unavailable" end
                return row
            end,
            GetItemMeta = function(ft)
                local row = byType[ft]
                if not row or row.blacklisted then return nil, "market_item_unavailable" end
                return row
            end,
            GetTags = function(ft)
                local row = byType[ft]
                if not row then return nil end
                return { tags = row.tags, expandedTags = row.expandedTags }
            end,
            SampleItems = function(req)
                req = req or {}
                local out = {}
                for i = 1, #items do
                    local r = items[i]
                    local ok = (not r.blacklisted) and (r.availability and r.availability.obtainable ~= false)
                    if ok and req.category and r.category ~= req.category then ok = false end
                    if ok and req.subcategory and r.subcategory ~= req.subcategory then ok = false end
                    if ok and req.tag then
                        local hit = false
                        local lists = { r.expandedTags, r.tags }
                        for l = 1, #lists do
                            local arr = lists[l]
                            if type(arr) == "table" then
                                for j = 1, #arr do
                                    if arr[j] == req.tag then hit = true; break end
                                end
                            end
                        end
                        if not hit then ok = false end
                    end
                    if ok and req.rarity and r.rarity ~= req.rarity then ok = false end
                    if ok then out[#out + 1] = r end
                    if req.limit and #out >= req.limit then break end
                end
                return out
            end,
        }
    end

    local function makeItem(ft, cat, sub, price, weight, tags, opts)
        opts = opts or {}
        return {
            fullType = ft,
            category = cat,
            subcategory = sub,
            price = price,
            weight = weight,
            tags = tags or {},
            expandedTags = tags or {},
            rarity = opts.rarity,
            stock = opts.stock,
            sourceModId = opts.sourceModId or "Vanilla",
            availability = { obtainable = opts.obtainable ~= false },
            blacklisted = opts.blacklisted == true,
        }
    end

    T.test("archetypes_self_register_on_core_extension", function()
        T.addPackagePaths()
        resetCommonModules()
        installCatalogMock({}, 100)
        local Builtins = loadDTBuiltins()
        local Arch = Builtins.TraderArchetypes
        local list = Arch.List()
        T.equal(#list, 20, "all 20 dt.trade archetypes self-registered (incl. police)")
        T.truthy(Arch.Get("police"), "police self-registered")
        T.truthy(Arch.Get("medic"), "medic registered")
        T.truthy(Arch.Get("mechanic"), "mechanic registered")
        T.truthy(Arch.Get("arms"), "arms registered")
        T.truthy(Arch.Get("builder"), "builder registered")
        T.truthy(Arch.Get("tech"), "tech registered")
        T.truthy(Arch.Get("farmer"), "farmer self-registered")
        T.truthy(Arch.Get("butcher"), "butcher self-registered")
        T.truthy(Arch.Get("outdoorsman"), "outdoorsman self-registered")
        T.truthy(Arch.Get("bartender"), "bartender self-registered")
        T.truthy(Arch.Get("blacksmith"), "blacksmith self-registered")
        T.truthy(Arch.Get("archivist"), "archivist self-registered")
        T.truthy(Arch.Get("pawnbroker"), "pawnbroker self-registered")
        T.truthy(Arch.Get("homegoods"), "homegoods self-registered")
        local scrap = Arch.Get("drifter")
        T.truthy(scrap and scrap.excludeFromMerchantPool == true, "drifter excluded from pool")
        for i = 1, 20 do
            local p = Arch.PickForSeed("merchant_" .. i, "default")
            T.truthy(p and p.id ~= "drifter", "merchant pool never picks drifter")
        end
    end)

    T.test("marketsense_price_scale_indexes_budgets_and_treasury", function()
        T.addPackagePaths()
        resetCommonModules()
        local Builtins = loadDTBuiltins()
        local Arch = Builtins.TraderArchetypes
        local Gateway = require("DTCommon/DTCommon_MarketSenseGateway")
        local Schema = require("DTCommon/DTCommon_MarketSchema")
        local medic = Arch.Get("medic")

        installCatalogMock({}, 50)
        T.equal(Gateway.GetPriceScaleFactor(), 0.5, "0.5x scale")
        local bLow = Arch.DeriveBudget("seed_budget_1", medic, "commercial")
        local mLow = Schema.NormalizeMarket({ settlementID = "s1", wealth = 0.5 }, "s1")

        installCatalogMock({}, 100)
        T.equal(Gateway.GetPriceScaleFactor(), 1.0, "1.0x scale")
        local bMid = Arch.DeriveBudget("seed_budget_1", medic, "commercial")
        local mMid = Schema.NormalizeMarket({ settlementID = "s1", wealth = 0.5 }, "s1")

        installCatalogMock({}, 500)
        T.equal(Gateway.GetPriceScaleFactor(), 5.0, "5.0x scale")
        local bHigh = Arch.DeriveBudget("seed_budget_1", medic, "commercial")
        local mHigh = Schema.NormalizeMarket({ settlementID = "s1", wealth = 0.5 }, "s1")

        T.truthy(bLow < bMid and bMid < bHigh, "budgets strictly scale with MarketSense price index")
        T.truthy(mLow.treasury < mMid.treasury and mMid.treasury < mHigh.treasury, "treasuries strictly scale")
        T.truthy(bHigh >= bMid * 4 and bHigh <= bMid * 6, "5x scale budget proportional")
    end)

    T.test("trader_capacity_tiers_and_hoomans_used_weight_truth", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()
        local Cap = require("DTCommon/DTCommon_TraderCapacity")
        local store = { _w = 24.5, getWeight = function(self) return self._w end }

        local scrapMax = Cap.ResolveMaxWeight({ id = "t:scrap", sp = "drifter" }, store)
        local roamMax = Cap.ResolveMaxWeight({ id = "t:roam", sp = "medic" }, store)
        local resMax = Cap.ResolveMaxWeight({ id = "t:res", sp = "general", ca = { worldRole = "resident" } }, store, { wealth = 0.5 })
        T.truthy(scrapMax >= 20 and scrapMax <= 45, "scrap maxWeight in tier: " .. tostring(scrapMax))
        T.truthy(roamMax >= 65 and roamMax <= 160, "roaming maxWeight in tier: " .. tostring(roamMax))
        T.truthy(resMax >= 400 and resMax <= 1000, "resident maxWeight in tier: " .. tostring(resMax))
        T.equal(Cap.ResolveUsedWeight(store), 24.5, "usedWeight always store:getWeight()")

        -- Verify DTLive_CaravanService_Spec uses store:getWeight() and no (1+red) bag inflation
        _G.PNC = {
            Factions = {
                Get = function() return { memberIDs = { n1 = true, n2 = true }, tags = { mobileGroup = true } } end,
                IsMobileGroup = function() return true end,
            },
            Registry = {
                Get = function(id)
                    return {
                        id = id, alive = true,
                        inventory = {
                            items = {
                                bag = { wornSlot = "Back", bagContainer = {}, maxWeight = 20, weightReduction = 80 },
                            },
                        },
                    }
                end,
            },
            Inventory = {
                GetWeightState = function() return { usedWeight = 999, maxWeight = 999 } end,
            },
        }
        package.loaded["DTCommon/DTCommon_TraderGeneration"] = { RegisterProvider = function() end }
        package.loaded["PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldGeneration"] = {}
        local Spec = T.load("DTLive", "server", "DTLive/DTLive_CaravanService_Spec.lua")
        local used, maxW = Spec.GetCapacity({ g = "f1", sp = "general" }, store)
        T.equal(used, 24.5, "DTLive usedWeight must be store:getWeight(), not personal NPC gear")
        -- 2 members * 20 + 2 bags * 20 = 80, * 1.05 (general) = 84 (NOT 20*(1+0.8)*2!)
        T.equal(maxW, 84, "DTLive bag maxWeight must not apply (1+red) volume inflation")
        _G.PNC = nil
    end)

    T.test("curated_stock_guarantees_filters_caps_and_restock", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()
        local catalog = {
            makeItem("Base.Bandage", "Medical", "Medical.FirstAid", 15, 0.2, { "FirstAid", "Bandage" }, { stock = { min = 2, max = 50 } }),
            makeItem("Base.Disinfectant", "Medical", "Liquid.Medical", 45, 0.5, { "FirstAid", "LiquidMedical" }, { blacklisted = true }),
            makeItem("Base.Pills", "Medical", "Medical.FirstAid", 30, 0.2, { "FirstAid" }),
            makeItem("Base.Splint", "Medical", "Medical.FirstAid", 25, 0.4, { "FirstAid" }),
            makeItem("Base.WaterBottleFull", "Beverage", "Beverage.Water", 12, 1.0, { "BeverageWater" }),
            makeItem("Base.HairDyeBlack", "Misc", "Cosmetics", 10, 0.1, { "LiquidHairDye" }, { stock = { min = 5, max = 30 } }),
            makeItem("Base.DogFood", "Food", "Pet", 8, 0.3, { "FoodPetFood" }),
            makeItem("Base.CakeSlice", "Food", "Perishable", 6, 0.2, { "FoodPerishable", "FoodPerishableBaking" }),
            makeItem("Base.Hammer", "Tool", "Carpentry", 40, 1.0, { "Tool", "ToolCarpentry" }, { stock = { min = 1, max = 20 } }),
            makeItem("Base.Katana", "Weapon", "LongBlade", 500, 2.0, { "Weapon", "WeaponMelee", "Rarity.UltraRare" }, { rarity = "UltraRare", stock = { min = 1, max = 10 } }),
        }
        installCatalogMock(catalog, 100)
        local Gen = require("DTCommon/DTCommon_StockGenerator")
        local Curation = require("DTCommon/DTCommon_StockCuration")
        local candidates = Gen.GenerateCandidates({
            seed = "medic-curated-1",
            specialty = "medic",
            itemCount = 12,
            maxWeight = 80,
            wealth = 0.85,
        }, function(ft)
            for i = 1, #catalog do
                if catalog[i].fullType == ft then
                    if catalog[i].blacklisted then return { ok = false } end
                    return { ok = true, intrinsicPrice = catalog[i].price }
                end
            end
            return { ok = false }
        end)

        local seen = {}
        for i = 1, #candidates do seen[candidates[i].fullType] = candidates[i] end
        T.truthy(seen["Base.Bandage"] ~= nil, "Field Medic guaranteed Base.Bandage")
        T.falsy(seen["Base.Disinfectant"] ~= nil, "blacklisted guaranteed item skipped cleanly")
        T.falsy(seen["Base.HairDyeBlack"] ~= nil, "Hair Dye filtered out on Field Medic")
        T.falsy(seen["Base.DogFood"] ~= nil, "Dog Food filtered out on Field Medic")
        T.falsy(seen["Base.CakeSlice"] ~= nil, "Fresh perishable filtered out on roaming Field Medic")
        if seen["Base.Hammer"] then
            T.truthy(seen["Base.Hammer"].quantity <= 3, "Tool stack capped <= 3")
        end
        if seen["Base.Katana"] then
            T.equal(seen["Base.Katana"].quantity, 1, "Legendary always capped at 1")
        end
        T.truthy(seen["Base.Bandage"].quantity <= 15, "Bandage stack capped <= 15")

        local lo, hi = Curation.RoleStackCap(catalog[9], "Base.Hammer")
        T.equal(lo, 1, "tool cap min 1")
        T.equal(hi, 3, "tool cap max 3")
    end)

    T.test("appetite_5_stages_strictness_quirks_and_override", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()
        local catalog = {
            makeItem("Base.CompostBag", "Resource", "Gardening", 15, 2.0, { "GardeningCompost" }),
            makeItem("Base.HairDye", "Misc", "Cosmetics", 10, 0.2, { "LiquidHairDye" }),
            makeItem("Base.Cigarettes", "Misc", "Smoking", 8, 0.1, { "Smoking" }),
            makeItem("Base.Apple", "Food", "Fruit", 6, 0.2, { "Food", "FoodPerishableFruits" }),
            makeItem("Base.RustyPipe", "Weapon", "Blunt", 20, 1.5, { "Weapon", "WeaponMelee", "BrokenWeapon" }),
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.2, { "FirstAid", "Bandage" }),
            makeItem("Base.CannedBeans", "Food", "Canned", 18, 0.8, { "Food", "FoodNonPerishableCanned" }),
            makeItem("Base.Whiskey", "Beverage", "Alcohol", 30, 0.7, { "BeverageAlcohol" }),
        }
        installCatalogMock(catalog, 100)
        require("DTCommon/DTCommon_MarketSenseGateway")
        local App = require("DTCommon/DTCommon_TraderAppetite")
        local medic = { id = "t:medic", sp = "medic", ca = { quirk = "none" } }
        local smokerMedic = { id = "t:medic:s", sp = "medic", ca = { quirk = "smoker" } }
        local starvingArms = { id = "t:arms", sp = "arms", ca = { quirk = "none", urgentFood = true } }
        local salvageMech = { id = "t:mech", sp = "mechanic", ca = { quirk = "none" } }
        local emptyStore = { count = function() return 0 end }
        local fullAppleStore = { count = function(_, ft) return ft == "Base.Apple" and 99 or 0 end }
        local almostFullAppleStore = { count = function(_, ft) return ft == "Base.Apple" and 2 or 0 end }
        local rottenItem = { isRotten = function() return true end }

        -- Stage 1: Hygiene blocks rotten even in Open mode
        local vRot = App.Evaluate(medic, emptyStore, "Base.Apple", rottenItem, {}, { strictness = "open" })
        T.truthy(vRot.refused == true and vRot.reason == "Spoiled", "Rotten refused even in Open mode")

        -- Stage 1 salvage exception: Mechanic accepts BrokenWeapon as salvage
        local vSalvage = App.Evaluate(salvageMech, emptyStore, "Base.RustyPipe", nil, {}, { strictness = "realistic" })
        T.truthy(vSalvage.accepted == true and vSalvage.buybackMult == 0.30, "Mechanic accepts broken weapon at salvage rate")

        -- Stage 2: Field Medic refuses Compost, Hair Dye, and Cigarettes
        T.truthy(App.Evaluate(medic, emptyStore, "Base.CompostBag", nil, {}, {}).refused == true, "Medic refuses Compost")
        T.truthy(App.Evaluate(medic, emptyStore, "Base.HairDye", nil, {}, {}).refused == true, "Medic refuses Hair Dye")
        T.truthy(App.Evaluate(medic, emptyStore, "Base.Cigarettes", nil, {}, {}).refused == true, "Medic refuses Cigarettes")

        -- Stage 2 quirk override: Smoker Medic prefers Cigarettes
        local vSmoke = App.Evaluate(smokerMedic, emptyStore, "Base.Cigarettes", nil, {}, {})
        T.truthy(vSmoke.accepted == true and vSmoke.tier == "PREFERRED", "Smoker quirk accepts Cigarettes as PREFERRED")

        -- Stage 3: Overstock clamp & refusal
        local vPartial = App.Evaluate(medic, almostFullAppleStore, "Base.Apple", nil, {}, {})
        T.truthy(vPartial.accepted == true and vPartial.maxAcceptQty == 2, "Apples clamped to holdCap-held (4-2=2)")
        local vFull = App.Evaluate(medic, fullAppleStore, "Base.Apple", nil, {}, {})
        T.truthy(vFull.refused == true and vFull.reason == "Overstocked", "Full apple stock refused")

        -- Stage 4: Strictness modes (Realistic vs Lenient vs Open)
        local vLenient = App.Evaluate(medic, emptyStore, "Base.Whiskey", nil, {}, { strictness = "lenient" })
        T.truthy(vLenient.accepted == true and vLenient.tier == "RELUCTANT", "Lenient downgrades off-trade to RELUCTANT")
        local vRealistic = App.Evaluate(medic, emptyStore, "Base.Whiskey", nil, {}, { strictness = "realistic" })
        T.truthy(vRealistic.refused == true and vRealistic.reason == "Not my line", "Realistic refuses off-trade")

        -- Stage 5: Urgent food pressure overrides Arms Dealer refusal
        local vUrgent = App.Evaluate(starvingArms, emptyStore, "Base.CannedBeans", nil, {}, { strictness = "realistic" })
        T.truthy(vUrgent.accepted == true and vUrgent.tier == "WANTED", "Urgent food overrides Stage 4 refusal")
        T.equal(App.ClampNoArbitrage(99, 100), 92, "No-arbitrage clamps sell <= floor(buy * 0.92)")
    end)

    T.test("archetype_visuals_applied_to_caravan_presets", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()
        local Presets = require("DTCommon/DTCommon_TraderPresets")
        local built = Presets.BuildMembers({
            seed = "visual-test-1",
            memberCount = 2,
            archetype = "medic",
        })
        T.truthy(built and built.memberSpecs and #built.memberSpecs == 2, "BuildMembers succeeded")
        local merchant = built.memberSpecs[1]
        T.equal(merchant.visualProfile, "core_medic", "medic visualProfile comes from Core")
        T.equal(merchant.archetypeID, "medic", "canonical archetypeID attached")
        local hasMedicalGarb = false
        local items = (merchant.appearance and merchant.appearance.resolved and merchant.appearance.resolved.outfitItemSpecs) or {}
        for i = 1, #items do
            local itemType = type(items[i]) == "table" and (items[i].type or items[i].fullType) or tostring(items[i])
            if itemType == "Base.JacketLong_Doctor"
                or itemType == "Base.Shirt_Scrubs"
                or itemType == "Base.Tshirt_Scrubs"
            then
                hasMedicalGarb = true
            end
        end
        T.truthy(hasMedicalGarb, "medic clothing applied from Core appearance variants")
    end)

    T.test("regression_fixes_slippage_forwarding_fields_runtime_config_init", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()

        -- Bug #4: MarketSense.ItemRuntimeConfig.pricing.baseMultiplier takes priority
        _G.MarketSense = {
            IsCatalogReady = function() return true end,
            QueryItems = function() return {} end,
            GetCatalogItem = function(ft)
                if ft == "Base.CannedBeans" then
                    return {
                        fullType = ft, category = "Food", subcategory = "Canned",
                        price = 100, weight = 0.8, tags = { "Food", "FoodNonPerishableCanned" },
                        expandedTags = { "Food", "FoodNonPerishableCanned" },
                        availability = { obtainable = true },
                    }
                end
                return nil
            end,
            GetItemMeta = function(ft) return _G.MarketSense.GetCatalogItem(ft) end,
            GetPriceDetails = function(ft)
                local row = _G.MarketSense.GetCatalogItem(ft)
                return row and { price = row.price } or nil
            end,
            GetPriceDetailsForInstance = function(ft)
                local row = _G.MarketSense.GetCatalogItem(ft)
                return row and { price = row.price } or nil
            end,
            GetTags = function() return { tags = { "Food", "FoodNonPerishableCanned" }, expandedTags = { "Food", "FoodNonPerishableCanned" } } end,
            GetActivePolicy = function() return { global = { globalPricePercent = 100 } } end,
            ItemRuntimeConfig = { pricing = { baseMultiplier = 2.5, globalPricePercent = 250 } },
        }
        local Gateway = require("DTCommon/DTCommon_MarketSenseGateway")
        T.equal(Gateway.GetPriceScaleFactor(), 2.5, "ItemRuntimeConfig.pricing.baseMultiplier overrides default active policy")

        -- Bug #3: wantedTags, traderResourcePressure, and flat itemFlows lookups
        local App = require("DTCommon/DTCommon_TraderAppetite")
        local arms = { id = "t:arms", sp = "arms", ca = { quirk = "none" } }
        local emptyStore = { count = function() return 0 end }
        local vWanted = App.Evaluate(arms, emptyStore, "Base.CannedBeans", nil, {
            wantedTags = { "item:Base.CannedBeans" },
        }, {})
        T.truthy(vWanted.accepted == true and vWanted.tier == "WANTED", "wantedTags promotes item to WANTED")

        local vPressure = App.Evaluate(arms, emptyStore, "Base.CannedBeans", nil, {
            traderResourcePressure = { foodDemandBonus = 0.35 },
        }, {})
        T.truthy(vPressure.accepted == true and vPressure.tier == "WANTED", "traderResourcePressure.foodDemandBonus promotes Food to WANTED")

        local medic = { id = "t:medic", sp = "medic", ca = { quirk = "none" } }
        local vGlut = App.Evaluate(medic, emptyStore, "Base.CannedBeans", nil, {
            itemFlows = { ["Base.CannedBeans"] = 5.0 },
        }, {})
        T.truthy(vGlut.refused == true and vGlut.reason == "Market's flooded", "flat pricingContext.itemFlows triggers glut refusal")

        -- Same-Trader Anti-Flip Guard: buying specialty Cranberry Juice from tavernkeeper
        -- blocks immediate resale back to the SAME trader, while allowing sale to ANOTHER trader
        -- or after the 24h cooldown expires.
        local tavernA = { id = "t:anna", sp = "tavernkeeper", ca = { quirk = "none" } }
        local tavernB = { id = "t:ben", sp = "tavernkeeper", ca = { quirk = "none" } }
        local boughtJuice = {
            getFullType = function() return "Base.CannedBeans" end,
            getModData = function() return { dtBoughtFrom = { t = "t:anna", at = 100.0 } } end,
        }
        local vSame = App.Evaluate(tavernA, emptyStore, "Base.CannedBeans", boughtJuice, { nowHours = 100.5 }, {})
        T.equal(vSame.refused, true, "same trader refuses immediately reselling just-bought item")
        T.equal(vSame.reasonCode, "appetite_just_bought", "same-trader flip reports appetite_just_bought")
        local vOther = App.Evaluate(tavernB, emptyStore, "Base.CannedBeans", boughtJuice, { nowHours = 100.5 }, {})
        T.equal(vOther.refused, false, "different trader still accepts the bought item cleanly")
        local vExpired = App.Evaluate(tavernA, emptyStore, "Base.CannedBeans", boughtJuice, { nowHours = 125.0 }, {})
        T.equal(vExpired.refused, false, "same trader accepts item again after 24h cooldown")

        -- Bug #1: SnapshotSellRows preserves marketModifier, eventPriceMultiplier, relationship & slippage
        package.loaded["DTCommon/DTCommon_ItemFlow"] = nil
        package.loaded["DTCommon/DTCommon_MarketPricing"] = nil
        package.loaded["DTCommon/DTCommon_TraderStock"] = nil
        local ItemFlow = require("DTCommon/DTCommon_ItemFlow")
        DTCommon.ItemFlow = ItemFlow
        DTCommon.MarketPricing = require("DTCommon/DTCommon_MarketPricing")
        DTCommon.TraderStock = require("DTCommon/DTCommon_TraderStock")
        local Stock = DTCommon.TraderStock
        local fakeItem = {
            getFullType = function() return "Base.CannedBeans" end,
            getID = function() return "item-1" end,
            getCount = function() return 1 end,
        }
        local physical = {
            iterate = function()
                local done = false
                return function()
                    if done then return nil end
                    done = true
                    return fakeItem
                end
            end,
        }
        local ctx = {
            traderRecord = medic,
            traderStore = emptyStore,
            specialty = "medic",
            marketAvailable = true,
            categories = { Food = { supply = 0.2, demand = 0.8 } },
            eventModifiers = { { marketTag = "cat:Food", priceMultiplier = 1.20 } },
            relationshipModifier = 0.10,
            itemFlows = { ["Base.CannedBeans"] = 0 },
        }
        local rows = Stock.SnapshotSellRows(physical, ctx)
        T.equal(#rows, 1, "one sell row produced")
        -- Expected unit uses _buybackMarginOverride = 0.48 WITH market/event/trust (NOT raw 100 * 0.48 = 48!)
        T.truthy(rows[1].unitPrice > 48, "appetite sell price preserves market/event/trust multipliers: " .. tostring(rows[1].unitPrice))
        local prevOverride = ctx._buybackMarginOverride
        ctx._buybackMarginOverride = 0.48
        local expectedFresh = Stock.Quote("Base.CannedBeans", "SELL", fakeItem, ctx)
        ctx._flowOffset = 2.0
        local expectedSlipped = Stock.Quote("Base.CannedBeans", "SELL", fakeItem, ctx)
        ctx._flowOffset = nil
        ctx._buybackMarginOverride = prevOverride
        T.equal(rows[1].unitPrice, expectedFresh.unitPrice, "SnapshotSellRows unitPrice matches Stock.Quote with _buybackMarginOverride")
        T.equal(rows[1].quoteBaseUnit, expectedFresh.baseWithoutFlow, "quoteBaseUnit matches recomputed baseWithoutFlow")
        T.truthy(expectedSlipped.unitPrice < expectedFresh.unitPrice, "marginal batch slippage lowers unit price with flow offset")

        -- Bug #2: DTLive_CommonIntegration forwards store argument to caravan.GetCapacity
        local capturedStore = nil
        local sentinelStore = { getWeight = function() return 33.5 end }
        local registeredAdapter = nil
        package.loaded["DTCommon/DTCommon_IntegrationRegistry"] = {
            RegisterTraderAdapter = function(_, adapter) registeredAdapter = adapter end,
        }
        _G.DTLive = {
            Caravan = {
                GetCapacity = function(_, st)
                    capturedStore = st
                    return st and st:getWeight() or 0, 90
                end,
            },
        }
        T.load("DTLive", "server", "DTLive/DTLive_CommonIntegration.lua")
        local gotUsed, gotMax = registeredAdapter.getCapacity({ g = "f1" }, sentinelStore)
        T.equal(capturedStore, sentinelStore, "DTLive_CommonIntegration forwarded store")
        T.equal(gotUsed, 33.5, "DTLive adapter returned store:getWeight()")
        T.equal(gotMax, 90, "DTLive adapter returned maxWeight")

        -- Bug #5: 00_DTCommon_Init.lua explicitly requires all 3 new modules before StockGenerator
        local initPath = T.layerRoot("runtime_shared") .. "DTCommon/00_DTCommon_Init.lua"
        local f = io.open(initPath, "r")
        local initSrc = f and f:read("*a") or ""
        if f then f:close() end
        local pCap = string.find(initSrc, 'DTCommon/DTCommon_TraderCapacity', 1, true)
        local pCur = string.find(initSrc, 'DTCommon/DTCommon_StockCuration', 1, true)
        local pApp = string.find(initSrc, 'DTCommon/DTCommon_TraderAppetite', 1, true)
        local pGen = string.find(initSrc, 'DTCommon/DTCommon_StockGenerator', 1, true)
        T.truthy(pCap and pCur and pApp and pGen, "all requires present in 00_DTCommon_Init.lua")
        T.truthy(pCap < pGen and pCur < pGen and pApp < pGen, "all 3 loaded before DTCommon_StockGenerator")
    end)

    T.test("archetype_inspector_dynamic_list_reroll_and_possible_sellables", function()
        T.addPackagePaths()
        resetCommonModules()
        package.loaded["DTCommon/DTCommon_ArchetypeInspector"] = nil
        package.loaded["DTCommon/DTCommon_ArchetypeDebugUI"] = nil
        loadDTBuiltins()
        local Arch = DTCommon.TraderArchetypes

        -- Dynamically register a custom archetype and verify Inspector picks it up
        Arch.Register("apothecary_dbg", {
            label = "Apothecary Test",
            tier = "merchant",
            guaranteedStock = {
                { fullType = "Base.Bandage", minQty = 2, maxQty = 4, chance = 1.0, restock = true },
                { fullType = "Base.MissingItem", minQty = 1, maxQty = 1, chance = 1.0, restock = true },
            },
            stockPolicy = {
                categories = { "Medical" },
                secondaryCategories = { "Beverage" },
                includeSurvivalStaples = true,
                allowFreshPerishables = false,
                allowNoveltyJunk = false,
            },
            buyPolicy = { prefers = { "cat:Medical" }, refuses = { "tag:Trade.Unsellable" } },
            budgetMultiplier = 1.2,
        })

        local catalog = {
            makeItem("Base.Bandage", "Medical", "Medical.FirstAid", 15, 0.2, { "FirstAid", "Bandage" }),
            makeItem("Base.Pills", "Medical", "Medical.FirstAid", 30, 0.2, { "FirstAid" }),
            makeItem("Base.WaterBottleFull", "Beverage", "Beverage.Water", 12, 1.0, { "BeverageWater" }),
            makeItem("Base.HairDyeBlack", "Medical", "Cosmetics", 10, 0.1, { "LiquidHairDye" }),
            makeItem("Base.CannedBeans", "Food", "Canned", 18, 0.8, { "Food", "FoodNonPerishableCanned", "FoodNonPerishable" }),
        }
        installCatalogMock(catalog, 100)
        local Inspector = require("DTCommon/DTCommon_ArchetypeInspector")
        local list = Inspector.ListArchetypes()
        local foundCustom = false
        for i = 1, #list do
            if list[i].id == "apothecary_dbg" then foundCustom = true end
        end
        T.truthy(foundCustom, "Inspector dynamically lists custom registered archetype")

        local r1 = Inspector.Roll("apothecary_dbg", { worldRole = "roaming", wealth = 0.5, seed = "dbg:1" })
        local rRes = Inspector.Roll("apothecary_dbg", { worldRole = "resident", wealth = 0.8, seed = "dbg:2" })
        T.truthy(r1 and #r1.items > 0, "Inspector.Roll returns stock items via live pipeline")
        T.truthy(r1.maxWeight >= 65 and r1.maxWeight <= 160, "roaming weight tier applied")
        T.truthy(rRes.maxWeight >= 400 and rRes.maxWeight <= 1000, "resident weight tier applied")
        T.truthy(rRes.budget > r1.budget, "resident wealthier trader gets larger budget")
        local sawBandage = false
        for i = 1, #r1.items do
            if r1.items[i].fullType == "Base.Bandage" then sawBandage = true end
        end
        T.truthy(sawBandage, "guaranteed Base.Bandage rolled via live StockGenerator")

        local pool = Inspector.ListPossibleSellables("apothecary_dbg", { seed = "dbg:pool" })
        T.truthy(pool and pool.totalEligible >= 3, "eligible sellables listed")
        local byFT = {}
        for i = 1, #pool.items do byFT[pool.items[i].fullType] = pool.items[i] end
        T.equal(byFT["Base.Bandage"].pool, "guaranteed", "Bandage classified as guaranteed")
        T.equal(byFT["Base.MissingItem"].pool, "excluded", "missing guaranteed item flagged excluded")
        T.equal(byFT["Base.MissingItem"].excludedReason, "missing_or_blacklisted", "missing reason preserved")
        T.equal(byFT["Base.HairDyeBlack"].pool, "excluded", "novelty junk flagged excluded")
        T.equal(byFT["Base.HairDyeBlack"].excludedReason, "novelty_junk", "curation reason preserved")
        T.equal(byFT["Base.Pills"].pool, "core", "Medical item classified as core")

        -- Verify DebugHub tool registration works cleanly
        local registeredTool = nil
        local savedCore = _G.PsychopatzCore
        _G.PsychopatzCore = {
            DebugHub = {
                RegisterTool = function(def) registeredTool = def end,
            },
        }
        T.load("DTCommon", "client", "DTCommon/DTCommon_ArchetypeDebugUI.lua")
        _G.PsychopatzCore = savedCore
        T.truthy(registeredTool and registeredTool.id == "dtcommon.archetypeInspector", "DebugHub tool registered")
        T.equal(registeredTool.category, "dynamictrading", "tool registered under dynamictrading category")
    end)

    T.test("provider_hotswap_and_outfit_archetype_parity", function()
        T.addPackagePaths()
        resetCommonModules()
        loadDTBuiltins()

        -- 1. Orphan DTLive trader is seamlessly adopted by DTAbstract with zero data loss
        local reconciled = {}
        local fakeRecord = {
            id = "dt_fac_1",
            sp = "medic",
            b = 1450,
            tb = 1500,
            i = { items = { { fullType = "Base.Bandage", qty = 6 } } },
            ca = {
                actorID = "npc_trader_1",
                provider = "DTLive",
                providerState = "materialized",
                homeSettlementID = "community_1",
                currentSettlementID = "community_1",
                worldManaged = true,
                worldRole = "roaming",
                lifecycleState = "traveling",
                journeyID = "j_old",
            },
        }
        package.loaded["DTCommon/DTCommon_TraderProviderRegistry"] = nil
        package.loaded["DTCommon/DTCommon_Storage"] = nil
        package.loaded["DTCommon/DTCommon_TraderRegistry"] = nil
        package.loaded["DTCommon/DTCommon_TraderWorld"] = nil
        local Providers = require("DTCommon/DTCommon_TraderProviderRegistry")
        local Storage = require("DTCommon/DTCommon_Storage")
        require("DTCommon/DTCommon_TraderSupport")
        local Service = require("DTCommon/DTCommon_TraderRegistry")
        Storage.ResetForTests()
        local beforeRev = Storage.GetData().r
        Storage.GetData().t["dt_fac_1"] = fakeRecord
        Providers.Register("DTAbstract", {
            kind = "abstract",
            priority = 100,
            isAvailable = function() return true end,
            ownsRecord = function(_, rec) return rec and rec.ca and rec.ca.provider == "DTAbstract" end,
            reconcileRecord = function(tid)
                reconciled[#reconciled + 1] = tid
                return true, "unchanged"
            end,
        })
        local World = require("DTCommon/DTCommon_TraderWorld")
        local summary = World.ReconcileProviders()
        T.equal(summary.rebound, 1, "orphaned DTLive trader rebound to DTAbstract")
        T.equal(fakeRecord.ca.provider, "DTAbstract", "provider switched to DTAbstract")
        T.equal(fakeRecord.ca.previousProvider, "DTLive", "previousProvider preserved")
        T.equal(fakeRecord.ca.providerState, "abstract", "providerState set to abstract")
        T.equal(fakeRecord.ca.lifecycleState, "idle", "stale traveling state reset to idle")
        T.equal(fakeRecord.sp, "medic", "archetype preserved")
        T.equal(fakeRecord.b, 1450, "budget preserved")
        T.equal(fakeRecord.tb, 1500, "targetBudget preserved")
        T.equal(fakeRecord.ca.homeSettlementID, "community_1", "home settlement preserved")
        T.truthy(Storage.GetData().r > beforeRev, "rebind bumped storage revision")
        T.equal(#reconciled, 1, "DTAbstract reconcileRecord invoked immediately")
        T.truthy(Service.GetRecord("dt_fac_1") == fakeRecord, "record remains addressable via TraderService")

        -- 2. When DTLive IS loaded, DTLive records stay owned by DTLive
        fakeRecord.ca.provider = "DTLive"
        fakeRecord.ca.providerState = "materialized"
        Providers.Register("DTLive", {
            kind = "physical",
            priority = 200,
            isAvailable = function() return true end,
            ownsRecord = function(_, rec) return rec and rec.ca and rec.ca.provider == "DTLive" end,
            reconcileRecord = function() return true, "unchanged" end,
        })
        local summaryLoaded = World.ReconcileProviders()
        T.equal(summaryLoaded.rebound, 0, "no rebind when DTLive is loaded")
        T.equal(fakeRecord.ca.provider, "DTLive", "DTLive retains ownership when loaded")

        -- 3. Presets.BuildMembers forwards settlementProfileID & produces matching Core archetypeID
        local Presets = require("DTCommon/DTCommon_TraderPresets")
        local built = Presets.BuildMembers({
            seed = "parity-seed-1",
            memberCount = 2,
            settlementProfileID = "military",
        })
        T.truthy(built and built.memberSpecs[1] and built.memberSpecs[1].archetypeID ~= nil,
            "BuildMembers resolves canonical archetypeID")
        local expectedArch = DTCommon.TraderArchetypes.Get(built.memberSpecs[1].archetypeID)
        T.truthy(expectedArch ~= nil, "resolved archetype exists in registry")
        if expectedArch.visualProfile then
            T.equal(built.memberSpecs[1].visualProfile, expectedArch.visualProfile,
                "visualProfile matches resolved Core archetype")
        end
    end)
end)

return T.finish("market_economy.archetype_logistics_appetite")
