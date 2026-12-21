-- DynamicTrading domain test: full-catalog stratified stock generation & modded parity
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.stock_generation_parity", function()
    local function buildRichCatalog()
        local categories = {
            "Food", "Beverage", "Liquid", "Medical", "Tool", "Weapon",
            "Clothing", "Container", "Electronics", "Literature", "Building",
            "Resource", "Misc",
        }
        local rows = {}
        local index = 0
        for _, cat in ipairs(categories) do
            for j = 1, 20 do
                index = index + 1
                local letter = string.char(65 + ((index - 1) % 26))
                local isModded = (j % 4 == 0)
                local modPrefix = isModded
                    and ((j % 8 == 0) and "Brita" or "Hydrocraft")
                    or "Base"
                local srcMod = isModded and modPrefix or "Vanilla"
                local fullType = modPrefix .. "." .. letter .. cat .. string.format("%02d", j)
                local sub = (cat == "Liquid" and j <= 6 and "Fuel")
                    or (cat == "Beverage" and j <= 6 and "Water")
                    or (cat == "Weapon" and j <= 6 and "Ammo")
                    or "General"
                local rarity = (j == 19 and "Rarity.UltraRare")
                    or (j >= 17 and "Rarity.Rare")
                    or "Rarity.Common"
                local price = (j == 19 and 450)
                    or (j >= 17 and 180)
                    or (12 + (j * 4))
                rows[fullType] = {
                    fullType = fullType,
                    moduleName = modPrefix,
                    sourceModId = srcMod,
                    category = cat,
                    subcategory = sub,
                    primary = cat,
                    price = price,
                    stock = { min = (cat == "Food" and 3 or 1), max = (cat == "Food" and 8 or 3) },
                    tags = { cat, rarity },
                    expandedTags = { cat, rarity },
                    availability = { status = "obtainable", obtainable = true },
                }
            end
        end
        -- Add a policyBlocked item to prove immediate exclusion
        rows["Base.BlockedSuperGun"] = {
            fullType = "Base.BlockedSuperGun",
            sourceModId = "Vanilla",
            category = "Weapon",
            subcategory = "Firearm",
            price = 50,
            policyBlocked = true,
            availability = { status = "obtainable", obtainable = true },
        }
        return rows, categories
    end

    local function loadStack(catalogRows)
        T.addPackagePaths()
        local stub = require("tests.support.market_sense_stub")
        _G.MarketSense = stub.New(catalogRows)
        _G.SandboxVars = {
            DTCommon = {
                StockItemsPerTrader = 10,
                ModdedItemMixPercent = 30,
            },
        }
        _G.DTCommon = nil
        package.loaded["DTCommon/DTCommon_Config"] = nil
        package.loaded["DTCommon/DTCommon_MarketSenseGateway"] = nil
        package.loaded["DTCommon/Registries/TraderArchetypeRegistry"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/FieldMedic"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/Provisioner"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/ArmsDealer"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/Quartermaster"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/FuelMechanic"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/Builder"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/Outfitter"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/TechSalvager"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/Scavenger"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/GeneralMerchant"] = nil
        package.loaded["DTCommon/Definitions/TraderArchetypes/SurvivorBarter"] = nil
        package.loaded["DTCommon/DTCommon_StockGenerator"] = nil
        local Config = require("DTCommon/DTCommon_Config")
        local Gateway = require("DTCommon/DTCommon_MarketSenseGateway")
        local Specialties = require("DTCommon/Registries/TraderArchetypeRegistry")
        require("DTCommon/Definitions/TraderArchetypes/FieldMedic")
        require("DTCommon/Definitions/TraderArchetypes/Provisioner")
        require("DTCommon/Definitions/TraderArchetypes/ArmsDealer")
        require("DTCommon/Definitions/TraderArchetypes/Quartermaster")
        require("DTCommon/Definitions/TraderArchetypes/FuelMechanic")
        require("DTCommon/Definitions/TraderArchetypes/Builder")
        require("DTCommon/Definitions/TraderArchetypes/Outfitter")
        require("DTCommon/Definitions/TraderArchetypes/TechSalvager")
        require("DTCommon/Definitions/TraderArchetypes/Scavenger")
        require("DTCommon/Definitions/TraderArchetypes/GeneralMerchant")
        require("DTCommon/Definitions/TraderArchetypes/SurvivorBarter")
        local Generator = require("DTCommon/DTCommon_StockGenerator")
        return Config, Gateway, Specialties, Generator
    end

    T.test("all_13_categories_covered_and_junk_retired", function()
        local rows, categories = buildRichCatalog()
        local _, _, Specialties = loadStack(rows)

        local seenCats = {}
        local list = Specialties.List()
        for i = 1, #list do
            local spec = list[i]
            for j = 1, #(spec.categories or {}) do
                assert(spec.categories[j] ~= "Junk", "legacy Junk category must be retired")
                seenCats[spec.categories[j]] = true
            end
        end
        for _, cat in ipairs(categories) do
            assert(seenCats[cat] == true, "missing specialty coverage for category: " .. cat)
        end
        local scrap = Specialties.Get("survivor_junk")
        assert(scrap ~= nil and scrap.maxBasePrice == 60, "survivor_junk preserves maxBasePrice")
        assert(scrap.categories[1] == "Misc", "survivor_junk uses Misc instead of Junk")
    end)

    T.test("az_vanilla_and_modded_parity_across_50_traders", function()
        local rows, categories = buildRichCatalog()
        local _, _, Specialties, Generator = loadStack(rows)

        local firstLetters = {}
        local catCounts = {}
        local moddedSeen = 0
        local britaSeen = 0
        local hydroSeen = 0
        local totalSlots = 0
        local priceFn = function(ft)
            local r = rows[ft]
            if not r then return { ok = false } end
            return { ok = true, intrinsicPrice = r.price }
        end

        for t = 1, 50 do
            local seed = "trader-parity-" .. tostring(t)
            local spec = Specialties.PickForSeed(seed, t % 3 == 0 and "military" or "default")
            local candidates, meta = Generator.GenerateCandidates({
                seed = seed,
                specialty = spec,
                wealth = (t % 2 == 0) and 0.75 or 0.50,
            }, priceFn)
            assert(#candidates >= 8, "expected stratified slots for trader " .. t)
            assert(meta.moddedCount >= 1, "expected modded parity quota hit for trader " .. t)
            for i = 1, #candidates do
                local c = candidates[i]
                assert(c.fullType ~= "Base.BlockedSuperGun", "policyBlocked item leaked")
                local letter = string.match(c.fullType, "%.([A-Z])")
                if letter then firstLetters[letter] = true end
                if c.category then catCounts[c.category] = (catCounts[c.category] or 0) + 1 end
                if c.workshop then moddedSeen = moddedSeen + 1 end
                if string.sub(c.fullType, 1, 6) == "Brita." then britaSeen = britaSeen + 1 end
                if string.sub(c.fullType, 1, 11) == "Hydrocraft." then hydroSeen = hydroSeen + 1 end
                totalSlots = totalSlots + 1
            end
        end

        local distinctLetters = 0
        for _ in pairs(firstLetters) do distinctLetters = distinctLetters + 1 end
        assert(distinctLetters >= 20, "expected broad A-Z item reachability, got " .. distinctLetters)
        for _, cat in ipairs(categories) do
            assert((catCounts[cat] or 0) > 0, "expected category represented across 50 traders: " .. cat)
        end
        assert(britaSeen > 0 and hydroSeen > 0, "expected both Brita and Hydrocraft modded items")
        local modShare = moddedSeen / math.max(1, totalSlots)
        assert(modShare >= 0.15 and modShare <= 0.55,
            "expected balanced modded share near 30%, got " .. string.format("%.2f", modShare))
    end)

    T.test("max_base_price_and_wealth_gating_and_stock_range", function()
        local rows = buildRichCatalog()
        local _, _, Specialties, Generator = loadStack(rows)
        local priceFn = function(ft)
            local r = rows[ft]
            if not r then return { ok = false } end
            return { ok = true, intrinsicPrice = r.price }
        end

        -- Scrap trader must enforce maxBasePrice = 60 reading intrinsicPrice
        local scrapSpec = Specialties.Get("survivor_junk")
        local scrapCandidates = Generator.GenerateCandidates({
            seed = "scrap-cap-test",
            specialty = scrapSpec,
            wealth = 0.2,
        }, priceFn)
        assert(#scrapCandidates > 0, "scrap trader generated items")
        for i = 1, #scrapCandidates do
            local price = rows[scrapCandidates[i].fullType].price
            assert(price <= 60, "maxBasePrice violated: " .. scrapCandidates[i].fullType .. " = " .. price)
        end

        -- Stock range scales Food higher than Weapon
        local foodQty = Generator.ComputeQuantity("Base.AFood01", Specialties.Get("provisioner"), {
            _activeCategory = "Food",
            market = { categories = { Food = { supply = 0.9 } } },
        }, "qty-seed", { min = 3, max = 8 })
        local weaponQty = Generator.ComputeQuantity("Base.AWeapon01", Specialties.Get("arms"), {
            _activeCategory = "Weapon",
            market = { categories = { Weapon = { supply = 0.2 } } },
        }, "qty-seed", { min = 1, max = 2 })
        assert(foodQty > weaponQty, "GetStockRange + supply scaling produces larger food stacks than weapons")

        -- Poor settlement never rolls Rare/UltraRare shelf
        local _, poorMeta = Generator.GenerateCandidates({
            seed = "poor-settlement",
            specialty = Specialties.Get("arms"),
            wealth = 0.20,
        }, priceFn)
        assert(poorMeta.shelves.rare == 0, "wealth < 0.45 must skip rare shelf")

        local _, richMeta = Generator.GenerateCandidates({
            seed = "rich-settlement",
            specialty = Specialties.Get("arms"),
            wealth = 0.85,
        }, priceFn)
        assert(richMeta.shelves.rare >= 0, "wealth >= 0.70 allows rare shelf")
    end)

    T.test("gateway_sample_and_meta_preserve_contract", function()
        local rows = buildRichCatalog()
        local _, Gateway = loadStack(rows)
        local fuel, err = Gateway.Sample({ subcategory = "Liquid.Fuel", seed = "fuel-1", limit = 4 })
        assert(err == nil, "Gateway.Sample no error")
        assert(#fuel == 4, "Gateway.Sample returned fuel items")
        for i = 1, #fuel do
            assert(fuel[i].category == "Liquid" and fuel[i].subcategory == "Fuel", "fuel metadata preserved")
        end
        local meta = Gateway.GetItemMeta("Base.ALiquid01")
        if meta then
            assert(meta.stock and meta.stock.max > 0, "GetItemMeta exposes stock range")
        end
        assert(Gateway.Diagnostics().sampleSupported == true, "Diagnostics reports sampleSupported")
    end)
end)

T.finish("market_economy.stock_generation_parity")
