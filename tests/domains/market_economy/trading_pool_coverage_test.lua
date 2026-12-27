-- Full trading pool coverage & curation regression suite.
-- Verifies that every tradable item across all MarketSense taxonomy classes
-- has a dedicated merchant specialist that sells it AND a merchant that buys
-- it in Realistic mode, while Trade.Unsellable / Hazard.Broken items stay
-- strictly quarantined.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.trading_pool_coverage", function()
    local function resetAndLoadBuiltins()
        T.addPackagePaths()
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
            "DTCommon/DTCommon_TraderCapacity",
            "DTCommon/DTCommon_StockCuration",
            "DTCommon/DTCommon_StockGenerator",
            "DTCommon/DTCommon_TraderAppetite",
            "DTCommon/DTCommon_TraderPresets",
            "DTCommon/DTCommon_ArchetypeInspector",
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Registries/TraderArchetypeRegistry",
        }) do
            package.loaded[m] = nil
        end
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require("DTCommon/Registries/MarketProfileRegistry")
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require("DTCommon/Registries/TraderArchetypeRegistry")
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
    end

    local function makeItem(ft, cat, sub, price, weight, tags, opts)
        opts = opts or {}
        local exp = {}
        local seen = {}
        local function addTag(t)
            if t and t ~= "" and not seen[t] then
                seen[t] = true
                exp[#exp + 1] = t
            end
        end
        for i = 1, #(tags or {}) do addTag(tags[i]) end
        addTag(cat)
        if opts.rarity then addTag("Rarity." .. opts.rarity) end
        return {
            fullType = ft,
            displayName = opts.displayName or ft,
            category = cat,
            subcategory = sub,
            price = price,
            weight = weight or 0.5,
            tags = tags or {},
            expandedTags = exp,
            rarity = opts.rarity or "Common",
            stock = opts.stock or { min = 1, max = 4 },
            sourceModId = opts.sourceModId or "Vanilla",
            availability = { obtainable = opts.obtainable ~= false },
            blacklisted = opts.blacklisted == true,
        }
    end

    local function subcategoryKey(row)
        local c = tostring(row.category or "")
        local s = tostring(row.subcategory or "")
        if c == "" or s == "" then return "" end
        if string.find(s, ".", 1, true) then return s end
        return c .. "." .. s
    end

    local function installCatalogMock(items)
        local byType = {}
        for i = 1, #items do byType[items[i].fullType] = items[i] end
        local function sample(req)
            req = req or {}
            local out = {}
            local wantSub = req.subcategory
            if wantSub and req.category and not string.find(wantSub, ".", 1, true) then
                wantSub = req.category .. "." .. wantSub
            end
            for i = 1, #items do
                local r = items[i]
                local ok = (not r.blacklisted) and (r.availability and r.availability.obtainable ~= false)
                if ok and req.category and r.category ~= req.category then ok = false end
                if ok and wantSub and subcategoryKey(r) ~= wantSub then ok = false end
                if ok and req.tag then
                    local hit = false
                    for j = 1, #(r.expandedTags or {}) do
                        if r.expandedTags[j] == req.tag then hit = true; break end
                    end
                    if not hit then ok = false end
                end
                if ok and req.rarity and r.rarity ~= req.rarity then ok = false end
                if ok and req.maxPrice and r.price > req.maxPrice then ok = false end
                if ok then
                    out[#out + 1] = r
                    if req.limit and #out >= req.limit then break end
                end
            end
            return out
        end
        _G.MarketSense = {
            IsCatalogReady = function() return true end,
            GetCatalogRevision = function() return 1 end,
            GetPricingRevision = function() return 1 end,
            GetActivePolicy = function() return { global = { globalPricePercent = 100 } } end,
            GetCatalogItem = function(ft) return byType[ft] end,
            GetItemMeta = function(ft) return byType[ft] end,
            GetPriceDetails = function(ft)
                local r = byType[ft]
                return r and { price = r.price } or nil
            end,
            GetTags = function(ft)
                local r = byType[ft]
                return r and { tags = r.tags, expandedTags = r.expandedTags } or nil
            end,
            QueryItems = sample,
            SampleItems = sample,
        }
        return byType
    end

    local function listContains(list, needle)
        if type(list) ~= "table" then return false end
        for i = 1, #list do
            if list[i] == needle then return true end
        end
        return false
    end

    local function canArchetypeSell(arch, row, Curation)
        local tagSet = Curation.CollectTagSet(row)
        local allowed = Curation.IsAllowedForStock(row, arch)
        if not allowed then return false end
        local subKey = subcategoryKey(row)
        local sp = arch.stockPolicy or {}
        if subKey ~= "" and listContains(sp.subcategories, subKey) then return true end
        for i = 1, #(sp.tags or {}) do
            if Curation.MatchesSelector(sp.tags[i], row, tagSet) then return true end
        end
        if row.category ~= "" and listContains(sp.categories, row.category) then return true end
        if subKey ~= "" and listContains(sp.secondarySubcategories, subKey) then return true end
        for i = 1, #(sp.secondaryTags or {}) do
            if Curation.MatchesSelector(sp.secondaryTags[i], row, tagSet) then return true end
        end
        if row.category ~= "" and listContains(sp.secondaryCategories, row.category) then return true end
        return false
    end

    -- Taxonomy-complete representative fixture covering every MarketSense category,
    -- edge-case subcategory, and Trade.*/curation tag (no giant fixture files needed;
    -- full 4,250-item save-fixture audits live in tools/trading_sandbox/).
    local function buildTaxonomyMatrix()
        return {
            -- Food & Perishables & Pet Food
            makeItem("Base.CannedBeans", "Food", "NonPerishable", 18, 0.8, { "FoodNonPerishable", "FoodNonPerishableCanned", "Trade.Staple" }),
            makeItem("Base.Apple", "Food", "Perishable", 10, 0.2, { "FoodPerishable", "Trade.Perishable", "Trade.Staple" }),
            makeItem("Base.Steak", "Food", "Perishable", 28, 0.4, { "FoodPerishable", "FoodPerishableMeat", "FoodMeat", "Trade.Perishable" }),
            makeItem("Base.Guacamole", "Food", "Preserved", 14, 0.3, { "FoodPerishable", "Trade.Perishable" }),
            makeItem("Base.DogFood", "Food", "NonPerishable", 9, 0.4, { "FoodNonPerishable", "FoodPetFood" }),
            makeItem("Base.BeerPack", "Food", "Beverage", 34, 1.5, { "FoodBeverage", "Theme.Alcohol" }),
            -- Liquids (Water, Fuel, Medical, Alcohol, Soda, Juice, Dairy, Industrial/HairDye)
            makeItem("Base.WaterBottle", "Liquid", "Water", 12, 0.8, { "LiquidWater", "Trade.Staple" }),
            makeItem("Base.PetrolCan", "Liquid", "Fuel", 45, 2.0, { "LiquidFuel", "Trade.Staple" }),
            makeItem("Base.Disinfectant", "Liquid", "Medical", 35, 0.5, { "LiquidMedical", "FirstAid", "Trade.Staple" }),
            makeItem("Base.Whiskey", "Liquid", "Alcohol", 48, 0.7, { "LiquidAlcohol", "Theme.Alcohol", "Trade.Luxury" }),
            makeItem("Base.Pop", "Liquid", "Soda", 10, 0.4, { "LiquidSoda", "Trade.Staple" }),
            makeItem("Base.JuiceBox", "Liquid", "Juice", 10, 0.3, { "LiquidJuice", "Trade.Staple" }),
            makeItem("Base.Milk", "Liquid", "Dairy", 12, 0.6, { "LiquidMilk", "Trade.Staple" }),
            makeItem("Base.SimpleSyrup", "Liquid", "Beverage", 14, 0.4, { "LiquidBeverage" }),
            makeItem("Base.Bleach", "Liquid", "Industrial", 16, 0.8, { "LiquidIndustrial" }),
            makeItem("Base.HairDyeRare", "Liquid", "Industrial", 15, 0.2, { "LiquidIndustrial", "LiquidHairDye", "Trade.Novelty" }),
            -- Medical
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.1, { "FirstAid", "Bandage", "Trade.Staple" }),
            makeItem("Base.AntibioticsBox", "Medical", "FirstAid", 690, 0.3, { "FirstAid", "Trade.Specialty" }, { rarity = "UltraRare" }),
            -- Weapons & Firearms & Melee & Scrap
            makeItem("Base.Shotgun", "Weapon", "Firearm", 320, 3.0, { "Firearm", "Trade.Specialty" }, { rarity = "Rare" }),
            makeItem("Base.ShotgunShellsBox", "Weapon", "Ammo", 60, 0.5, { "Ammo", "AmmoBox", "Trade.Staple" }),
            makeItem("Base.Katana", "Weapon", "Melee", 1068, 2.0, { "WeaponMelee", "Trade.Specialty" }, { rarity = "UltraRare" }),
            makeItem("Base.PipeBomb", "Weapon", "Explosive", 90, 1.0, { "WeaponExplosive", "Explosive" }),
            makeItem("Base.RedDot", "Weapon", "Part", 110, 0.2, { "WeaponPart", "Trade.Specialty" }),
            makeItem("Base.ShortSword_Scrap", "Weapon", "BrokenWeapon", 298, 1.8, { "BrokenWeapon" }, { rarity = "Rare" }),
            makeItem("Base.Revolver_CapGun", "Weapon", "Firearm", 8, 0.2, { "Trade.Novelty" }),
            -- Tools & Smoking
            makeItem("Base.Hammer", "Tool", "Craft", 36, 1.0, { "ToolCarpentry", "ToolCraft", "Trade.Staple" }),
            makeItem("Base.Wrench", "Tool", "Mechanics", 42, 1.2, { "ToolMechanics", "Trade.Staple" }),
            makeItem("Base.SmithingHammer", "Tool", "Craft", 65, 1.5, { "ToolBlacksmith", "Craft.Forged", "Trade.Staple" }),
            makeItem("Base.HandShovel", "Tool", "Farming", 24, 0.8, { "ToolFarming", "Trade.Staple" }),
            makeItem("Base.Needle", "Tool", "Craft", 12, 0.05, { "ToolTailoring", "Trade.Staple" }),
            makeItem("Base.Pan", "Tool", "Cooking", 22, 1.0, { "Cooking", "Trade.Staple" }),
            makeItem("Base.Cigar", "Tool", "Smoking", 25, 0.1, { "Smoking", "Theme.Smoking", "Trade.Luxury" }),
            -- Building & Gardening & Decor
            makeItem("Base.CampingTentKit2", "Building", "Survival", 180, 3.0, { "BuildingSurvival", "Theme.Survival" }),
            makeItem("Base.TomatoBagSeed", "Building", "Gardening", 14, 0.1, { "Gardening", "GardeningSeedPacket" }),
            makeItem("Base.CompostBag", "Building", "Gardening", 18, 2.0, { "Gardening", "GardeningCompost" }),
            makeItem("Base.Fertilizer", "Building", "Gardening", 22, 2.0, { "Gardening", "GardeningFertilizer" }),
            makeItem("Base.AnimalFeedBag", "Building", "Agriculture", 26, 2.5, { "BuildingAgriculture" }),
            makeItem("Base.Mov_PaintingBetty", "Building", "Furniture", 45, 2.0, { "BuildingFurniture", "Trade.Novelty" }),
            makeItem("Base.Mov_GardenGnome", "Building", "Garden", 16, 1.5, { "Trade.Novelty" }),
            makeItem("Base.Mov_FlatCoffin", "Building", "Funeral", 80, 6.0, { "BuildingFuneral" }),
            -- Clothing, Containers, Electronics, Literature, Resource
            makeItem("Base.Jacket_ArmyCamoGreen", "Clothing", "Outerwear", 95, 1.2, { "ClothingOuterwear", "ProtectiveGear" }),
            makeItem("Base.Hat_SantaHat", "Clothing", "Head", 12, 0.2, { "Trade.Novelty" }),
            makeItem("Base.Necklace_GoldDiamond", "Clothing", "Accessory", 420, 0.1, { "Accessory", "AccessoryJewelry", "Trade.Luxury" }, { rarity = "Rare" }),
            makeItem("Base.Bag_DuffelBag", "Container", "Bag", 85, 1.0, { "ContainerBag", "Trade.Specialty" }),
            makeItem("Base.Cooler", "Container", "Cooler", 55, 2.0, { "ContainerCooler" }),
            makeItem("Base.PhotoAlbum", "Container", "General", 14, 0.4, { "Trade.Novelty" }),
            makeItem("Base.Battery", "Electronics", "Battery", 15, 0.2, { "ElectronicsBattery", "Trade.Staple" }),
            makeItem("Base.HamRadio1", "Electronics", "Radio", 210, 3.0, { "ElectronicsRadio", "Trade.Specialty" }, { rarity = "Rare" }),
            makeItem("Base.VideoGame", "Electronics", "Entertainment", 35, 0.2, { "Trade.Novelty" }),
            makeItem("Base.BookCarpentry1", "Literature", "SkillBook", 30, 0.5, { "SkillBook", "Trade.Specialty" }),
            makeItem("Base.BusinessCard", "Literature", "OrJunk", 4, 0.05, { "LiteratureOrJunk", "Trade.Novelty" }),
            makeItem("Base.NailsBox", "Resource", "Material", 28, 0.4, { "MaterialHardware", "Trade.Staple" }),
            makeItem("Base.IronIngot", "Resource", "Material", 55, 2.0, { "MaterialMetalworking" }),
            makeItem("Base.Wallpaper_BeigeStripe", "Resource", "Material", 18, 0.8, { "Trade.Novelty" }),
            -- Misc (every previously-dangling subcategory)
            makeItem("Base.ModernTire1", "Misc", "Utility", 90, 5.0, { "MiscUtility" }),
            makeItem("Base.FishingHook", "Misc", "Fishing", 8, 0.05, { "MiscFishing" }),
            makeItem("Base.TrapCage", "Misc", "Trapping", 35, 1.5, { "MiscTrapping" }),
            makeItem("Base.Candle", "Misc", "Fire", 6, 0.1, { "MiscFire" }),
            makeItem("Base.Extinguisher", "Misc", "Safety", 55, 2.5, { "MiscSafety" }),
            makeItem("Base.CombinationPadlock", "Misc", "Security", 24, 0.3, { "MiscSecurity" }),
            makeItem("Base.CompassDirectional", "Misc", "Navigation", 32, 0.1, { "MiscNavigation" }),
            makeItem("Base.Baseball", "Misc", "Recreation", 10, 0.2, { "MiscRecreation" }),
            makeItem("Base.VHS_Retail", "Misc", "Entertainment", 18, 0.2, { "MiscEntertainment" }),
            makeItem("Base.BathTowel", "Misc", "Household", 12, 0.4, { "MiscHousehold" }),
            makeItem("Base.Spiffo", "Misc", "Memento", 25, 0.3, { "Memento", "Trade.Novelty" }),
            makeItem("Base.CardDeck", "Misc", "Junk", 8, 0.1, { "Junk" }),
            makeItem("Base.Leash", "Misc", "Animal", 10, 0.2, { "MiscAnimal", "Trade.Novelty" }),
            -- Quarantined unsellables (MUST NEVER be sold by any merchant)
            makeItem("Base.PumpkinSmashed", "Food", "NonPerishable", 5, 0.5, { "FoodNonPerishable", "Hazard.Broken", "Trade.Unsellable" }),
            makeItem("Base.BaseballBat_Broken", "Weapon", "BrokenWeapon", 8, 1.0, { "WeaponMelee", "BrokenWeapon", "Hazard.Broken", "Trade.Unsellable" }),
            makeItem("Base.UnusableMetal", "Misc", "Junk", 4, 0.5, { "Junk", "Trade.Unsellable" }),
        }
    end

    T.test("dedicated_specialists_cover_100pct_tradable_and_quarantine_unsellables", function()
        resetAndLoadBuiltins()
        local items = buildTaxonomyMatrix()
        local byType = installCatalogMock(items)
        local Arch = DTCommon.TraderArchetypes
        local Curation = require("DTCommon/DTCommon_StockCuration")
        local Appetite = require("DTCommon/DTCommon_TraderAppetite")
        local Generator = require("DTCommon/DTCommon_StockGenerator")
        local Presets = require("DTCommon/DTCommon_TraderPresets")

        -- Verify sub:Cat.Sub matching fix
        T.truthy(
            Curation.MatchesSelector("sub:Liquid.Fuel", byType["Base.PetrolCan"]),
            "sub:Liquid.Fuel matches row with category=Liquid, subcategory=Fuel"
        )

        local all = Arch.List()
        local merchants, specialists = {}, {}
        for i = 1, #all do
            local a = all[i]
            if a.excludeFromMerchantPool ~= true then
                merchants[#merchants + 1] = a
                if a.id ~= "general" and a.id ~= "scavenger" then
                    specialists[#specialists + 1] = a
                end
            end
        end
        T.truthy(#specialists >= 15, "expanded specialist roster present: " .. tostring(#specialists))

        local emptyStore = { count = function() return 0 end }
        for i = 1, #items do
            local row = items[i]
            local ts = Curation.CollectTagSet(row)
            local quarantined = (ts["Trade.Unsellable"] == true or ts["Hazard.Broken"] == true)
            if quarantined then
                for m = 1, #merchants do
                    T.falsy(
                        canArchetypeSell(merchants[m], row, Curation),
                        "quarantined item never sellable: " .. row.fullType .. " on " .. merchants[m].id
                    )
                end
            else
                local specHit = false
                for s = 1, #specialists do
                    if canArchetypeSell(specialists[s], row, Curation) then
                        specHit = true
                        break
                    end
                end
                T.truthy(specHit, "tradable item must have >=1 dedicated specialist seller: " .. row.fullType)

                local buyHit = false
                for m = 1, #merchants do
                    local rec = { id = "cov:" .. merchants[m].id, sp = merchants[m].id, ca = { quirk = "none" } }
                    local v = Appetite.Evaluate(rec, emptyStore, row.fullType, nil, {}, {
                        strictness = "realistic", metaRow = row,
                    })
                    if v and v.accepted and (v.tier == "PREFERRED" or v.tier == "ACCEPTED" or v.tier == "WANTED") then
                        buyHit = true
                        break
                    end
                end
                T.truthy(buyHit, "tradable item must be PREFERRED/ACCEPTED by >=1 merchant in Realistic mode: " .. row.fullType)
            end
        end

        -- Verify StockGenerator never leaks unsellables via guaranteedStock selectors & rolls cleanly for all 18 merchants
        local function priceCheck(ft)
            local r = byType[ft]
            return r and { ok = true, intrinsicPrice = r.price } or { ok = false }
        end
        for m = 1, #merchants do
            local a = merchants[m]
            local cands = Generator.GenerateCandidates({
                seed = "cov-roll:" .. a.id,
                specialty = a.id,
                worldRole = "resident",
                wealth = 0.85,
                maxWeight = 500,
                itemCount = 18,
            }, priceCheck)
            T.truthy(#cands > 0, "merchant rolls non-empty stock: " .. a.id)
            for j = 1, #cands do
                local r = byType[cands[j].fullType]
                local ts = Curation.CollectTagSet(r)
                T.falsy(
                    ts["Trade.Unsellable"] == true or ts["Hazard.Broken"] == true,
                    "StockGenerator never rolls unsellable item: " .. tostring(cands[j].fullType) .. " for " .. a.id
                )
            end
            -- Verify every self-registered merchant resolves a valid Core actor/outfit plan
            local built, err = Presets.BuildMembers({
                seed = "preset:" .. a.id,
                memberCount = 1,
                archetype = a.id,
            })
            T.truthy(built and built.memberSpecs and #built.memberSpecs == 1,
                "Presets.BuildMembers succeeds for " .. a.id .. ": " .. tostring(err))
            T.equal(built.memberSpecs[1].archetypeID, a.id, "canonical archetypeID preserved for " .. a.id)
        end
    end)
end)

return T.finish("market_economy.trading_pool_coverage")
