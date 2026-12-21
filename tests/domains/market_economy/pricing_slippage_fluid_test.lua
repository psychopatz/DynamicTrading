-- DynamicTrading domain test: two-tier pricing, marginal slippage, no-arbitrage,
-- used-item resale scaling, selector matching, and FluidService primitive.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.pricing_slippage_fluid", function()
    local function loadEconomyStack(catalogRows)
        T.addPackagePaths()
        local stub = require("tests.support.market_sense_stub")
        _G.MarketSense = stub.New(catalogRows)
        _G.DTCommon = {
            MONEY_FULL_TYPE = "Base.Money",
            OP_BUY = "BUY",
            OP_SELL = "SELL",
        }
        package.loaded["DTCommon/DTCommon_Config"] = nil
        package.loaded["DTCommon/Registries/FluidCommerceRegistry"] = nil
        package.loaded["DTCommon/Definitions/Fluids/CoreFluids"] = nil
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
        package.loaded["DTCommon/DTCommon_MarketSenseGateway"] = nil
        package.loaded["DTCommon/DTCommon_ItemFlow"] = nil
        package.loaded["DTCommon/DTCommon_MarketPricing"] = nil
        package.loaded["DTCommon/DTCommon_StockGenerator"] = nil
        package.loaded["DTCommon/DTCommon_TraderStock"] = nil
        package.loaded["DTCommon/DTCommon_FluidService"] = nil

        local ItemFlow = require("DTCommon/DTCommon_ItemFlow")
        require("DTCommon/DTCommon_Config")
        require("DTCommon/Registries/FluidCommerceRegistry")
        require("DTCommon/Definitions/Fluids/CoreFluids")
        require("DTCommon/DTCommon_MarketSenseGateway")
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
        local Pricing = require("DTCommon/DTCommon_MarketPricing")
        require("DTCommon/DTCommon_StockGenerator")
        local Stock = require("DTCommon/DTCommon_TraderStock")
        local FluidService = require("DTCommon/DTCommon_FluidService")
        return ItemFlow, Specialties, Pricing, Stock, FluidService
    end

    local catalog = {
        ["Base.Cabbage"] = {
            fullType = "Base.Cabbage",
            category = "Food",
            subcategory = "Perishable",
            price = 20,
            stock = { min = 4, max = 10 },
            tags = { "Food" },
            expandedTags = { "Food", "Theme.Farm" },
        },
        ["Base.Axe"] = {
            fullType = "Base.Axe",
            category = "Weapon",
            subcategory = "Melee",
            price = 300,
            stock = { min = 1, max = 2 },
            tags = { "Weapon" },
            expandedTags = { "Weapon", "Rarity.Uncommon" },
        },
        ["Base.PetrolCan"] = {
            fullType = "Base.PetrolCan",
            category = "Liquid",
            subcategory = "Fuel",
            price = 450,
            vesselFloor = 50,
            fluidCapacity = 10,
            stock = { min = 1, max = 3 },
            tags = { "Liquid" },
            expandedTags = { "Liquid", "Liquid.Fuel" },
        },
        ["Base.WaterBottle"] = {
            fullType = "Base.WaterBottle",
            category = "Beverage",
            subcategory = "Water",
            price = 20,
            vesselFloor = 8,
            fluidCapacity = 1,
            stock = { min = 2, max = 6 },
            tags = { "Beverage" },
            expandedTags = { "Beverage", "Beverage.Water" },
        },
    }

    T.test("marginal_batch_slippage_1x100_equals_10x10", function()
        local ItemFlow, Specialties, _, Stock = loadEconomyStack(catalog)
        local ctx = {
            settlementID = "town_a",
            marketAvailable = true,
            categories = { Food = { supply = 0.5, demand = 0.5 } },
            itemFlows = { ["Base.Cabbage"] = 0 },
            eventModifiers = {},
            specialty = Specialties.Get("provisioner"),
            relationshipModifier = 0,
        }

        local singleBatch = Stock.QuoteBatch("Base.Cabbage", "SELL", 100, nil, ctx)
        assert(singleBatch.ok, "1x100 sell quote ok")

        local splitTotal = 0
        local flow = 0
        for _ = 1, 10 do
            ctx.itemFlows["Base.Cabbage"] = flow
            local part = Stock.QuoteBatch("Base.Cabbage", "SELL", 10, nil, ctx)
            assert(part.ok, "10x10 sell quote ok")
            splitTotal = splitTotal + part.totalPrice
            flow = part.endItemFlow
        end
        assert(singleBatch.totalPrice == splitTotal,
            "1x100 must equal 10x10 exactly: " .. singleBatch.totalPrice .. " vs " .. splitTotal)

        -- Oversupply curve pushed unit price down toward 0.35 floor
        local crashed = ItemFlow.Multiplier(20)
        assert(crashed >= 0.35 and crashed < 0.40, "oversupply hyperbolic floor")
        local spiked = ItemFlow.Multiplier(-20)
        assert(spiked <= 2.40 and spiked > 2.0, "scarcity hyperbolic ceiling")
    end)

    T.test("exponential_decay_tick_independent", function()
        local ItemFlow = loadEconomyStack(catalog)
        local half = ItemFlow.DecayValue(10.0, 36, 36)
        assert(math.abs(half - 5.0) < 0.05, "half-life decays to 50%: got " .. tostring(half))

        -- 4 steps of 9h == 1 step of 36h
        local stepped = 10.0
        for _ = 1, 4 do
            stepped = ItemFlow.DecayValue(stepped, 9, 36)
        end
        assert(math.abs(stepped - half) < 0.001, "exponential decay must be tick-independent")

        -- Eviction below 0.05
        assert(ItemFlow.DecayValue(0.08, 72, 36) == 0, "tiny residual flow evicts to 0")
    end)

    T.test("no_arbitrage_under_max_trust_and_wanted", function()
        local _, Specialties, _, Stock = loadEconomyStack(catalog)
        for _, specID in ipairs({ "provisioner", "arms", "general", "mechanic_fuel" }) do
            local spec = Specialties.Get(specID)
            for ft in pairs(catalog) do
                local ctx = {
                    settlementID = "town_a",
                    marketAvailable = true,
                    categories = {
                        Food = { supply = 0.2, demand = 0.9 },
                        Weapon = { supply = 0.1, demand = 0.95 },
                        Liquid = { supply = 0.3, demand = 0.8 },
                        Beverage = { supply = 0.4, demand = 0.7 },
                    },
                    itemFlows = { [ft] = -3.0 },
                    wantedTags = { "item:" .. ft },
                    eventModifiers = { { marketTag = "item:" .. ft, priceMultiplier = 1.6 } },
                    specialty = spec,
                    relationshipModifier = 0.25,
                }
                local buy = Stock.Quote(ft, "BUY", nil, ctx)
                local sell = Stock.Quote(ft, "SELL", nil, ctx)
                assert(buy.ok and sell.ok, "quotes ok")
                local maxAllowedSell = math.max(1, math.floor(buy.unitPrice * 0.92))
                assert(sell.unitPrice <= maxAllowedSell,
                    "arbitrage leak for " .. specID .. " / " .. ft
                    .. ": sell=" .. sell.unitPrice .. " buy=" .. buy.unitPrice)
            end
        end
    end)

    T.test("degraded_and_partial_record_factor_scales_resale", function()
        local _, _, _, Stock = loadEconomyStack(catalog)
        local fresh = Stock.ComputeRecordFactor({ 1, 1, 0, 1, nil })
        assert(fresh == 1.0, "fresh record factor == 1.0")

        local worn = Stock.ComputeRecordFactor({ 1, 1, 1, 4, { condition = 2, conditionMax = 10 } })
        assert(math.abs(worn - 0.2) < 0.001, "worn axe scales to 20% condition")

        local halfFluid = Stock.ComputeRecordFactor({ 1, 1, 1024, 7, { fluidAmount = 5, fluidCapacity = 10 } })
        assert(math.abs(halfFluid - 0.5) < 0.001, "half-empty fuel scales to 50%")

        local taintedFluid = Stock.ComputeRecordFactor({ 1, 1, 1024, 7, { fluidAmount = 10, fluidCapacity = 10, tainted = true } })
        assert(taintedFluid <= 0.16, "tainted fluid heavily penalized")
    end)

    T.test("power_and_water_shutoff_selectors_match_fuel_and_water", function()
        local _, _, Pricing = loadEconomyStack(catalog)
        local ctx = {
            settlementID = "town_a",
            marketAvailable = true,
            categories = {
                Liquid = { supply = 0.5, demand = 0.5 },
                Beverage = { supply = 0.5, demand = 0.5 },
                Food = { supply = 0.5, demand = 0.5 },
            },
            eventModifiers = {
                { marketTag = "sub:Liquid.Fuel", supplyDelta = -0.25, demandDelta = 0.35, priceMultiplier = 1.30 },
                { marketTag = "sub:Beverage.Water", supplyDelta = -0.30, demandDelta = 0.40, priceMultiplier = 1.35 },
                { marketTag = "tag:Theme.Farm", supplyDelta = 0.20, demandDelta = -0.10, priceMultiplier = 0.85 },
            },
        }
        local fuelCtx = Pricing.GetItemContext("Base.PetrolCan", ctx)
        assert(fuelCtx.eventCount == 1 and fuelCtx.eventPriceMultiplier > 1.29, "sub:Liquid.Fuel matched PetrolCan")
        assert(fuelCtx.marketModifier > 0, "fuel supply/demand pressure widened")

        local waterCtx = Pricing.GetItemContext("Base.WaterBottle", ctx)
        assert(waterCtx.eventCount == 1 and waterCtx.eventPriceMultiplier > 1.34, "sub:Beverage.Water matched WaterBottle")

        local cabbageCtx = Pricing.GetItemContext("Base.Cabbage", ctx)
        assert(cabbageCtx.eventCount == 1 and cabbageCtx.eventPriceMultiplier < 0.86, "tag:Theme.Farm matched Cabbage")
        assert(cabbageCtx.marketModifier < 0, "farm tag depressed cabbage pressure")
    end)

    T.test("fluid_service_purity_vessel_strip_and_atomic_transfer", function()
        local _, _, _, _, FluidService = loadEconomyStack(catalog)
        local pricingCtx = {
            categories = { Liquid = { supply = 0.2, demand = 0.8 } },
            eventModifiers = { { marketTag = "sub:Liquid.Fuel", priceMultiplier = 1.30 } },
            relationshipModifier = 0,
        }

        local qBuy = FluidService.QuoteTransfer("Petrol", 5, "BUY", pricingCtx)
        local qSell = FluidService.QuoteTransfer("Petrol", 5, "SELL", pricingCtx)
        assert(qBuy.ok and qSell.ok, "fluid quotes ok")
        assert(qSell.totalPrice <= qBuy.totalPrice, "fluid no-arbitrage holds")
        assert(qBuy.selector == "sub:Liquid.Fuel", "petrol maps to sub:Liquid.Fuel")

        -- Purity validation rejections
        local tainted = { isTainted = function() return true end, isMixture = function() return false end, isEmpty = function() return false end, getAmount = function() return 2 end, getCapacity = function() return 10 end }
        local okT, rT = FluidService.ValidateContainer(tainted, "Water")
        assert(not okT and rT == "fluid_tainted", "tainted container rejected")

        local mix = { isTainted = function() return false end, isMixture = function() return true end, isEmpty = function() return false end, getAmount = function() return 2 end, getCapacity = function() return 10 end }
        local okM, rM = FluidService.ValidateContainer(mix, "Petrol")
        assert(not okM and rM == "fluid_mixture_rejected", "mixture rejected")

        -- Atomic reserve <-> FluidContainer transfer
        local trader = { fluidReserves = { Petrol = 20 } }
        local state = { amount = 2, capacity = 10, fluid = "Petrol" }
        local can = {
            isTainted = function() return false end,
            isPoison = function() return false end,
            isMixture = function() return false end,
            isEmpty = function() return state.amount <= 0 end,
            getAmount = function() return state.amount end,
            getCapacity = function() return state.capacity end,
            getFluidTypeString = function() return state.fluid end,
            addFluid = function(_, _, l) state.amount = state.amount + l end,
            removeFluid = function(_, l) state.amount = state.amount - l end,
        }
        local okOut = FluidService.TransferFromReserve(trader, can, "Petrol", 5)
        assert(okOut and trader.fluidReserves.Petrol == 15 and state.amount == 7, "reserve -> can atomic")

        local okIn = FluidService.TransferToReserve(trader, can, "Petrol", 3)
        assert(okIn and trader.fluidReserves.Petrol == 18 and state.amount == 4, "can -> reserve atomic")

        local okFull, rFull = FluidService.TransferFromReserve(trader, can, "Petrol", 10)
        assert(not okFull and rFull == "fluid_container_full" and trader.fluidReserves.Petrol == 18, "overflow rejected cleanly")
    end)
end)

T.finish("market_economy.pricing_slippage_fluid")
