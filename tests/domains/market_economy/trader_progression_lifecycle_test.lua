-- Comprehensive lifecycle tests for Unified World Economy, CaravanPool,
-- CaravanWealth, DTCommon.TraderWealth (1..5), CommerceGrade 13-category &
-- MarketSense Economy Studio invariance (50%/100%/200% + mid-game blacklist),
-- cash-paradox immunity, auto-liquidation, recruitment/departure, and leader succession.

local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function bootEconomy(items, globalPricePercent, pricingRev)
    T.addPackagePaths({ "PsychopatzCore", "DynamicTrading", "DTCommon", "DTAbstract", "DTLive" })
    local byType = {}
    for i = 1, #(items or {}) do byType[items[i].fullType] = items[i] end
    local state = {
        pricePct = globalPricePercent or 100,
        catalogRev = 1,
        pricingRev = pricingRev or 1,
        blacklisted = {},
    }
    _G.MarketSense = {
        IsCatalogReady = function() return true end,
        GetCatalogRevision = function() return state.catalogRev end,
        GetPricingRevision = function() return state.pricingRev end,
        GetActivePolicy = function()
            return { global = { globalPricePercent = state.pricePct } }
        end,
        GetCatalogItem = function(ft)
            if state.blacklisted[ft] then return nil end
            local row = byType[ft]
            if not row then return nil end
            local copy = {}
            for k, v in pairs(row) do copy[k] = v end
            copy.price = math.max(1, math.floor((tonumber(row.price) or 10) * (state.pricePct / 100) + 0.5))
            return copy
        end,
        SampleItems = function(req)
            req = req or {}
            local out = {}
            for i = 1, #(items or {}) do
                local row = items[i]
                if not state.blacklisted[row.fullType] then
                    local ok = true
                    if req.category and row.category ~= req.category then ok = false end
                    if req.subcategory and row.subcategory ~= req.subcategory then ok = false end
                    if ok then
                        local copy = {}
                        for k, v in pairs(row) do copy[k] = v end
                        copy.price = math.max(1, math.floor((tonumber(row.price) or 10) * (state.pricePct / 100) + 0.5))
                        out[#out + 1] = copy
                    end
                end
            end
            return out
        end,
        QueryItems = function(req) return _G.MarketSense.SampleItems(req) end,
    }

    local Actors = require "PsychopatzCore/Actors/PsychopatzActors"
    local LoadoutBuiltins = require "PsychopatzCore/Actors/PsychopatzLoadoutBuiltins"
    LoadoutBuiltins.EnsureAll()
    require "DTCommon/00_DTCommon_Init"
    T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
    return Actors, state
end

T.suite("market_economy.trader_progression_lifecycle", function()
    T.test("TraderWealth 1..5 sandbox profiles derive targets, crew, WP, and settlement scaling", function()
        bootEconomy({}, 100, 1)
        local Config = DTCommon.Config
        _G.SandboxVars = { DTCommon = { TraderWealth = 1 } }
        T.equal(Config.GetWorldCaravanTarget(), 4, "Destitute targets 4 world caravans")
        T.equal(Config.GetMaxCaravansPerSector(), 1, "Destitute maxPerSector 1")
        local lo1, hi1 = Config.GetStartingCrewRange()
        T.equal(lo1, 1, "Destitute min crew 1")
        T.equal(hi1, 2, "Destitute max crew 2")
        T.near(Config.GetSettlementWealthShift(), -0.15, 0.001, "Destitute settlement wealth shift")

        _G.SandboxVars = { DTCommon = { TraderWealth = 3 } }
        T.equal(Config.GetWorldCaravanTarget(), 9, "Standard targets 9 world caravans")

        _G.SandboxVars = { DTCommon = { TraderWealth = 5 } }
        T.equal(Config.GetWorldCaravanTarget(), 18, "Opulent targets 18 world caravans")
        T.equal(Config.GetMaxCaravansPerSector(), 2, "Opulent maxPerSector 2")
        local lo5, hi5 = Config.GetStartingCrewRange()
        T.equal(lo5, 4, "Opulent min crew 4")
        T.equal(hi5, 7, "Opulent max crew 7")
        T.near(Config.GetSettlementTreasuryMultiplier(), 2.25, 0.001, "Opulent treasury mult")
    end)

    T.test("CommerceGrade 13 categories (incl Beverage), 7-axis filters, and Economy Studio invariance (50%/100%/200% + blacklist)", function()
        local items = {
            { fullType = "Base.WaterBottle", category = "Beverage", subcategory = "Liquid.Water", price = 8, rarity = "Common", tags = { "Tier.1", "Craft.Manufactured", "Trade.Staple" }, availability = { obtainable = true } },
            { fullType = "Base.WhiskeyFull", category = "Beverage", subcategory = "Liquid.Alcohol", price = 38, rarity = "Rare", tags = { "Tier.3", "Craft.Manufactured", "Trade.Luxury" }, availability = { obtainable = true } },
            { fullType = "Base.TraumaKit", category = "Medical", subcategory = "Medical.FirstAid", price = 65, rarity = "Rare", tags = { "Tier.4", "Craft.Military", "Trade.Specialty" }, availability = { obtainable = true } },
            { fullType = "Base.Bandage", category = "Medical", subcategory = "Medical.FirstAid", price = 6, rarity = "Common", tags = { "Tier.1", "Craft.Manufactured", "Trade.Staple" }, availability = { obtainable = true } },
        }
        local _, msState = bootEconomy(items, 100, 1)
        local Grade = DTCommon.CommerceGrade
        local Gateway = DTCommon.MarketSenseGateway
        local Wealth = DTCommon.CaravanWealth

        -- Beverage is in ALL_CATEGORIES and DEFAULT_ANCHORS and classifies as water bucket
        local hasBev = false
        for _, cat in ipairs(DTCommon.TraderArchetypes.ALL_CATEGORIES) do
            if cat == "Beverage" then hasBev = true end
        end
        T.truthy(hasBev, "Beverage restored in ALL_CATEGORIES")
        T.truthy(Grade.DEFAULT_ANCHORS.Beverage ~= nil, "Beverage anchor present")
        T.equal(Gateway.ClassifyResourceBucket(items[1]), "water", "Beverage classifies to water bucket")

        -- Rank I/II/III grade gates and 7-axis filter generation
        T.equal(Grade.MaxGradeForArchetypeRank(1, "modest", "specialty"), 2, "Rank I modest caps at Grade 2")
        T.equal(Grade.MaxGradeForArchetypeRank(2, "established", "specialty"), 3, "Rank II established caps at Grade 3")
        T.equal(Grade.MaxGradeForArchetypeRank(3, "prosperous", "rare"), 4, "Rank III unlocks Grade 4")
        local f1 = Grade.BuildAxisFiltersForRank(1, "destitute", {})
        T.equal(f1.maxTier, 2, "Rank I destitute maxTier 2")
        local f3 = Grade.BuildAxisFiltersForRank(3, "opulent", {})
        T.equal(f3.maxTier, 5, "Rank III opulent maxTier 5")

        -- Economy Studio invariance across 50% Abundant / 100% Standard / 200% Harsh
        local fakeStore = {
            iterate = function()
                local list = {
                    { fullType = "Base.TraumaKit", quantity = 10 },
                    { fullType = "Base.Bandage", quantity = 20 },
                }
                local idx = 0
                return function() idx = idx + 1; return list[idx] end
            end,
        }
        local function sampleWPAt(pct, rev)
            msState.pricePct = pct
            msState.pricingRev = rev
            Grade.ResetCache()
            local gTrauma = Grade.Evaluate(Gateway.Get("Base.TraumaKit"))
            local rec = { id = "inv_" .. tostring(pct), b = math.floor(1000 * (pct / 100)), m = { "m1", "m2" }, ca = {} }
            local snap = Wealth.Evaluate(rec, { store = fakeStore })
            return gTrauma, snap.totalWP, snap.band
        end
        local g50, wp50, b50 = sampleWPAt(50, 2)
        local g100, wp100, b100 = sampleWPAt(100, 3)
        local g200, wp200, b200 = sampleWPAt(200, 4)
        T.equal(g50, g100, "CommerceGrade invariant between 50% and 100%")
        T.equal(g100, g200, "CommerceGrade invariant between 100% and 200%")
        T.truthy(math.abs(wp50 - wp100) <= 20 and math.abs(wp100 - wp200) <= 20,
            "Caravan WP invariant across 50%/100%/200%: " .. tostring(wp50) .. "/" .. tostring(wp100) .. "/" .. tostring(wp200))
        T.equal(b50, b100, "Wealth band invariant between 50% and 100%")
        T.equal(b100, b200, "Wealth band invariant between 100% and 200%")

        -- Mid-game blacklist honored immediately
        msState.blacklisted["Base.TraumaKit"] = true
        msState.catalogRev = msState.catalogRev + 1
        T.equal(Gateway.Get("Base.TraumaKit"), nil, "mid-game blacklisted item excluded from Gateway.Get")
    end)

    T.test("CaravanPool multi-archetype stacking, positive-interest buyPolicy, and death rank drop", function()
        local Actors = bootEconomy({}, 100, 1)
        local Pool = DTCommon.CaravanPool
        Pool.ClearCache()

        local function makeActor(id, arch)
            local a = assert(Actors.Factory.Generate({
                actorId = id, ownerMod = "DynamicTrading", archetypeID = arch, source = { archetypeID = arch },
            }))
            assert(Actors.DefaultRegistry:Register(a))
        end
        makeActor("c_med_1", "medic")
        makeActor("c_farm_1", "farmer")
        makeActor("c_farm_2", "farmer")
        makeActor("c_mech_1", "mechanic")

        local rec = { id = "t_pool_1", sp = "medic", l = "c_med_1", p = "c_med_1", m = { "c_med_1", "c_farm_1", "c_farm_2", "c_mech_1" }, ca = {} }
        local p1 = Pool.Resolve(rec)
        T.equal(p1.livingCount, 4, "4 living crew members")
        T.equal(p1.byArchetype.farmer.rank, 2, "2 farmers -> Rank II")
        T.equal(p1.byArchetype.medic.rank, 1, "1 medic -> Rank I")
        T.equal(p1.stockPolicy.allowFreshPerishables, true, "farmer member unlocks fresh perishables for caravan")
        T.equal(p1.buyPolicy.salvageBroken, true, "mechanic member unlocks salvageBroken for caravan")
        T.truthy(string.find(p1.crewSummary, "II", 1, true) ~= nil, "crewSummary shows Rank II expertise")

        -- Retire one farmer -> farmer drops from Rank II to Rank I immediately
        Actors.DefaultRegistry:Retire("c_farm_2", { authority = "server", reason = "death" })
        Pool.ClearCache()
        local p2 = Pool.Resolve(rec)
        T.equal(p2.livingCount, 3, "living count drops to 3")
        T.equal(p2.byArchetype.farmer.rank, 1, "farmer rank drops to I after death")
    end)

    T.test("CaravanWealth cash-paradox immunity, bags/cooler, codec roundtrip, auto-liquidation, recruitment, and leader succession", function()
        local items = {
            { fullType = "Base.Bag_ALICEpack", category = "Container", subcategory = "Bag", price = 140, availability = { obtainable = true } },
            { fullType = "Base.Cooler", category = "Container", subcategory = "Cooler", price = 90, tags = { "ContainerCooler" }, availability = { obtainable = true } },
        }
        local Actors = bootEconomy(items, 100, 1)
        local Wealth = DTCommon.CaravanWealth
        local Codec = DTCommon.TraderCodec
        local Lifecycle = DTCommon.ActorLifecycle

        local function makeActor(id, arch, name)
            local a = assert(Actors.Factory.Generate({
                actorId = id, ownerMod = "DynamicTrading", archetypeID = arch,
                identity = { displayName = name, archetypeID = arch },
                source = { archetypeID = arch },
            }))
            assert(Actors.DefaultRegistry:Register(a))
        end
        makeActor("car_lead_1", "medic", "Dr. Maya Ellis")
        makeActor("car_guard_2", "police", "Officer Grant")

        local rec = {
            id = "car_wealth_1", n = "Dr. Maya Ellis", r = "trader", sp = "medic",
            b = 1200, l = "car_lead_1", p = "car_lead_1", m = { "car_lead_1", "car_guard_2" },
            ca = { actorID = "car_lead_1", specialtyID = "medic", worldRole = "roaming" },
        }
        local w = Wealth.Ensure(rec)
        w.stockWP = 1000
        local snapBefore = Wealth.Evaluate(rec)
        T.equal(snapBefore.totalWP, 2200, "initial WP = 1200 cash + 1000 stock")

        -- Cash-paradox immunity: player sells $900 of goods to caravan (cash drops 1200->300, stock rises 1000->1900)
        rec.b = 300
        local tradeRes = Wealth.RecordTrade(rec, {
            { fullType = "Base.Bag_ALICEpack", quantity = 1 },
            { fullType = "Base.Cooler", quantity = 1 },
        }, {}, 0, 900, {})
        T.truthy(tradeRes.wealth.totalWP >= snapBefore.totalWP,
            "WP never drops when cash turns into stock (+ bag/cooler assets): " .. tostring(tradeRes.wealth.totalWP))
        T.equal(w.coldStorage, true, "sold cooler enables coldStorage")
        T.equal(#w.wornBags, 1, "sold ALICE pack equipped on crew")
        T.equal(Wealth.IsPlayerSoldProtected(rec, "Base.Bag_ALICEpack"), true, "playerSold TTL protects sold item")

        -- Auto-liquidation signal triggers when cash is very low while cargo is rich
        rec.b = 50
        local needsLiq = Wealth.NeedsLiquidity(rec)
        T.equal(needsLiq, true, "cash-low cargo-rich caravan flags NeedsLiquidity")

        -- TraderCodec round-trip persists wealth without retired prog
        local cold, hot = Codec.splitTrader(rec.id, rec)
        local merged = Codec.mergeTrader(cold, hot)
        T.truthy(type(merged.ca.wealth) == "table", "ca.wealth persists through TraderCodec")
        T.equal(merged.ca.wealth.coldStorage, true, "coldStorage persists")
        T.equal(merged.ca.prog, nil, "retired ca.prog absent")

        -- Organic recruitment when WP >= RecruitThresholdWP(3) = 3019
        rec.b = 2000
        w.stockWP = 1500
        local recEvent = Wealth.EvaluateCrewChange(rec, { now = 50 })
        T.truthy(recEvent and recEvent.recruited == true, "prosperous caravan organically recruits 3rd member")
        T.equal(#rec.m, 3, "crew grew to 3 members")

        -- 2-cycle distress departure when broke
        rec.b = 0
        w.stockWP = 100
        local d1 = Wealth.EvaluateCrewChange(rec, { now = 60 })
        T.equal(d1, nil, "first distress cycle warns without immediate layoff")
        T.equal(w.shortageCycles, 1, "shortageCycles=1 after first warning")
        local d2 = Wealth.EvaluateCrewChange(rec, { now = 72 })
        T.truthy(d2 and d2.departed == true, "second distress cycle departs lowest-seniority guard")
        T.equal(#rec.m, 2, "crew contracted back to 2 members")

        -- Leader succession: killing car_lead_1 promotes surviving car_guard_2 instead of dissolving caravan!
        T.installMemoryStorage({ mount = true })
        local data = assert(DTCommon.Storage.GetData())
        data.t = data.t or {}
        data.t[rec.id] = rec
        local okRet, retInfo = Lifecycle.OnActorRetired("car_lead_1", { now = 80 })
        T.equal(okRet, true, "leader retirement handled cleanly")
        T.equal(retInfo.promoted, 1, "surviving member promoted to leader")
        T.equal(rec.l, "car_guard_2", "caravan leader rebound to surviving officer")
        T.equal(rec.sp, "police", "caravan specialty updated to successor archetype")
        T.notEqual(rec.s, DTCommon.STATUS_RETIRED, "caravan remains active after succession")
    end)
end)

return T.finish("market_economy.trader_progression_lifecycle")
