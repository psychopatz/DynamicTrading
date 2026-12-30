-- Living trader progression, deterministic Commerce Grade 1..4, player-sold
-- stock retention, cold-storage perishable protection, and codec persistence.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.trader_progression_lifecycle", function()
    local function resetModules()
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
            "DTCommon/DTCommon_StockCuration",
            "DTCommon/DTCommon_CommerceGrade",
            "DTCommon/DTCommon_TraderProgression",
            "DTCommon/DTCommon_TraderCapacity",
            "DTCommon/DTCommon_TraderAppetite",
            "DTCommon/DTCommon_StockGenerator",
            "DTCommon/DTCommon_TraderRestock",
            "DTCommon/DTCommon_TraderCodec",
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

    local function makeItem(ft, cat, sub, price, weight, tags, rarity)
        local exp = {}
        for i = 1, #(tags or {}) do exp[i] = tags[i] end
        exp[#exp + 1] = cat
        if rarity then exp[#exp + 1] = "Rarity." .. rarity end
        return {
            fullType = ft,
            displayName = ft,
            category = cat,
            subcategory = sub,
            price = price,
            weight = weight or 0.5,
            tags = tags or {},
            expandedTags = exp,
            rarity = rarity or "Common",
            stock = { min = 1, max = 4 },
            sourceModId = "Vanilla",
            availability = { obtainable = true },
            blacklisted = false,
        }
    end

    local function installCatalog(items, globalPricePercent)
        local byType = {}
        for i = 1, #items do byType[items[i].fullType] = items[i] end
        local function sample(req)
            req = req or {}
            local out = {}
            for i = 1, #items do
                local r = items[i]
                local ok = true
                if req.category and r.category ~= req.category then ok = false end
                if req.subcategory then
                    local sk = r.category .. "." .. r.subcategory
                    if r.subcategory ~= req.subcategory and sk ~= req.subcategory then ok = false end
                end
                if req.tag then
                    local hit = false
                    for j = 1, #r.expandedTags do
                        if r.expandedTags[j] == req.tag then hit = true; break end
                    end
                    if not hit then ok = false end
                end
                if req.rarity and r.rarity ~= req.rarity then ok = false end
                if ok then
                    out[#out + 1] = r
                    if req.limit and #out >= req.limit then break end
                end
            end
            return out
        end
        _G.MarketSense = {
            IsCatalogReady = function() return true end,
            GetActivePolicy = function()
                return { global = { globalPricePercent = globalPricePercent or 100 } }
            end,
            GetCatalogItem = function(ft) return byType[ft] end,
            GetItemMeta = function(ft) return byType[ft] end,
            GetPriceDetails = function(ft) return byType[ft] and { price = byType[ft].price } or nil end,
            GetTags = function(ft) return byType[ft] and { tags = byType[ft].tags, expandedTags = byType[ft].expandedTags } or nil end,
            QueryItems = sample,
            SampleItems = sample,
        }
        return byType
    end

    T.test("deterministic_commerce_grade_and_price_scale_invariance", function()
        resetModules()
        local items = {
            makeItem("Base.Bandage", "Medical", "FirstAid", 6, 0.1, { "FirstAid", "Trade.Staple", "Tier.1" }, "Common"),
            makeItem("Base.SutureNeedle", "Medical", "FirstAid", 22, 0.1, { "FirstAid", "Tier.2" }, "Uncommon"),
            makeItem("Base.TraumaKit", "Medical", "FirstAid", 65, 0.6, { "FirstAid", "Trade.Specialty", "Tier.3" }, "Rare"),
            makeItem("Base.AntibioticsBox", "Medical", "FirstAid", 690, 0.3, { "FirstAid", "Trade.Specialty", "Tier.4" }, "UltraRare"),
            makeItem("Base.CrudeShortSword", "Weapon", "Melee", 27, 1.2, { "WeaponMelee", "Craft.Improvised", "Tier.5" }, "Common"),
            makeItem("Base.Katana", "Weapon", "Melee", 1068, 2.0, { "WeaponMelee", "Trade.Specialty", "Tier.5" }, "UltraRare"),
        }
        installCatalog(items, 100)
        local Grade = require("DTCommon/DTCommon_CommerceGrade")
        Grade.ResetCache()

        T.equal(Grade.Evaluate(items[1]), 1, "cheap common bandage is Grade 1")
        T.equal(Grade.Evaluate(items[2]), 2, "uncommon suture needle is Grade 2")
        T.equal(Grade.Evaluate(items[3]), 3, "rare trauma kit is Grade 3")
        T.equal(Grade.Evaluate(items[4]), 4, "UltraRare antibiotics box is Grade 4")
        T.truthy(Grade.Evaluate(items[5]) <= 2, "cheap improvised Tier.5 CrudeShortSword stays Grade <= 2")
        T.equal(Grade.Evaluate(items[6]), 4, "Katana is Grade 4")

        -- Verify priceScale invariance: 3x sandbox price multiplier yields identical grades
        local scaledBandage = makeItem("Base.Bandage", "Medical", "FirstAid", 18, 0.1, { "FirstAid", "Trade.Staple", "Tier.1" }, "Common")
        T.equal(Grade.Evaluate(scaledBandage, { priceScale = 3.0 }), 1, "3x priceScale preserves Grade 1")

        -- Standing gates: Tier 1 blocks Grade 4, Tier 4 allows Grade 4
        T.falsy(Grade.IsAllowedForStanding(items[6], 1, "specialty"), "Tier 1 blocks Grade 4 Katana on specialty shelf")
        T.truthy(Grade.IsAllowedForStanding(items[6], 4, "rare"), "Tier 4 unlocks Grade 4 Katana on rare shelf")
        T.truthy(Grade.IsAllowedForStanding(items[6], 1, "guaranteed"), "guaranteed shelf always exempt")
    end)

    T.test("grounded_progression_anti_cheese_upgrades_and_codec_roundtrip", function()
        resetModules()
        local items = {
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.1, { "FirstAid", "Trade.Staple", "Tier.1" }, "Common"),
            makeItem("Base.TraumaKit", "Medical", "FirstAid", 90, 0.6, { "FirstAid", "Trade.Specialty", "Tier.3" }, "Rare"),
            makeItem("Base.Bag_ALICEpack", "Container", "Bag", 220, 1.5, { "ContainerBag", "ContainerBagBackpack", "Trade.Specialty" }, "Rare"),
            makeItem("Base.Cooler", "Container", "Cooler", 55, 2.0, { "ContainerCooler" }, "Common"),
            makeItem("Base.Apple", "Food", "Perishable", 10, 0.2, { "FoodPerishable", "Trade.Perishable" }, "Common"),
        }
        installCatalog(items, 100)
        require("DTCommon/DTCommon_MarketSenseGateway")
        local Progression = require("DTCommon/DTCommon_TraderProgression")
        local Capacity = require("DTCommon/DTCommon_TraderCapacity")
        local Curation = require("DTCommon/DTCommon_StockCuration")
        local Appetite = require("DTCommon/DTCommon_TraderAppetite")
        local Codec = require("DTCommon/DTCommon_TraderCodec")
        local Arch = DTCommon.TraderArchetypes

        local record = { id = "t:prog_medic", n = "Cami", sp = "medic", b = 800, tb = 800, ca = { worldRole = "roaming" } }
        local baseWeight = Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" })
        local baseSlots = Capacity.ResolveSlotLimit(record, Arch.Get("medic"), { worldRole = "roaming" })
        local emptyStore = { count = function() return 0 end }
        local baseApp = Appetite.Evaluate(record, emptyStore, "Base.Bandage", nil, {}, { strictness = "realistic" })

        -- Anti-cheese: massive single-cycle trade spam caps cycleXP so trader cannot jump straight to Tier 4
        Progression.Ensure(record)
        for _ = 1, 10 do
            Progression.RecordTrade(record, {}, {}, 5000, 0, {})
        end
        T.equal(Progression.GetTier(record), 1, "single-cycle turnover spam cannot jump past Tier 1")

        -- Grounded upgrades: Pack + Cooler + Grade 3 Specialty Keystone
        local rPack = Progression.RecordTrade(record, { { fullType = "Base.Bag_ALICEpack" } }, {}, 100, 150, {})
        local rCold = Progression.RecordTrade(record, { { fullType = "Base.Cooler" } }, {}, 100, 40, {})
        local rKey = Progression.RecordTrade(record, { { fullType = "Base.TraumaKit" } }, {}, 100, 70, { wantedTags = { "item:Base.TraumaKit" } })
        local p = Progression.Get(record)
        T.equal(p.upgrades.pack, 1, "selling ALICE pack upgrades pack level to 1")
        T.equal(p.upgrades.coldStorage, true, "selling Cooler unlocks coldStorage")
        T.equal(p.upgrades.supplyLine, true, "selling Grade 3 preferred TraumaKit unlocks supplyLine")
        T.truthy(rPack.xpAdded > 0 and rCold.xpAdded > 0 and rKey.xpAdded > 0, "all grounded upgrades award XP")
        T.truthy(Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" }) > baseWeight, "pack+tier raises maxWeight")
        T.truthy(Capacity.ResolveSlotLimit(record, Arch.Get("medic"), { worldRole = "roaming" }) > baseSlots, "pack+tier raises slot limit")

        -- Cold storage unlocks fresh perishables in StockCuration
        T.falsy(Curation.IsAllowedForStock(items[5], Arch.Get("medic")), "medic blocks fresh apple without cold storage")
        T.truthy(Curation.IsAllowedForStock(items[5], Arch.Get("medic"), { coldStorage = true }), "cold storage allows fresh apple")

        -- Multiple cycles of steady business + routes promote cleanly to Tier 4
        for c = 1, 6 do
            Progression.OnRestockCycle(record)
            Progression.RecordRouteVisit(record, "s_" .. tostring(c), { profileID = "military" })
            Progression.RecordTrade(record, { { fullType = "Base.Bandage" } }, {}, 800, 200, { wantedTags = { "item:Base.Bandage" } })
        end
        T.equal(Progression.GetTier(record), 4, "steady patronage + upgrades + routes reaches Tier 4 Broker")
        local t4App = Appetite.Evaluate(record, emptyStore, "Base.Bandage", nil, {}, { strictness = "realistic" })
        T.truthy(t4App.buybackMult > baseApp.buybackMult, "Tier 4 improves specialty affinity buyback")

        -- TraderCodec split/merge preserves ca.prog faithfully
        local cold, hot = Codec.splitTrader(record.id, record)
        local merged = Codec.mergeTrader(cold, hot)
        T.truthy(merged.ca and merged.ca.prog ~= nil, "TraderCodec persists ca.prog in hot shard")
        T.equal(merged.ca.prog.tier, 4, "merged tier preserved")
        T.equal(merged.ca.prog.upgrades.coldStorage, true, "merged coldStorage preserved")
        T.equal(merged.ca.prog.lastRouteProfile, "military", "merged lastRouteProfile preserved")
    end)

    T.test("restock_preserves_player_sold_items_and_cold_storage_perishables", function()
        resetModules()
        local items = {
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.1, { "FirstAid", "Trade.Staple", "Tier.1" }, "Common"),
            makeItem("Base.Shotgun", "Weapon", "Firearm", 320, 3.0, { "Firearm", "Trade.Specialty", "Tier.3" }, "Rare"),
            makeItem("Base.Apple", "Food", "Perishable", 10, 0.2, { "FoodPerishable", "Trade.Perishable", "Tier.1" }, "Common"),
        }
        installCatalog(items, 100)
        require("DTCommon/DTCommon_MarketSenseGateway")
        local Progression = require("DTCommon/DTCommon_TraderProgression")
        local Restock = require("DTCommon/DTCommon_TraderRestock")

        local record = { id = "t:restock_life", n = "Doc", sp = "medic", b = 900, tb = 900, ca = { worldRole = "roaming" } }
        local p = Progression.Ensure(record)
        p.upgrades.coldStorage = true
        Progression.MarkPlayerSold(record, "Base.Shotgun")

        -- Lightweight fake stock with 1 player-sold Shotgun, 1 spoiled Apple, and 4 filler Bandages
        local recs = {
            { fullType = "Base.Shotgun", [3] = 0, [5] = {} },
            { fullType = "Base.Apple", [3] = 32, [5] = { rotten = true } },
            { fullType = "Base.Bandage", [3] = 0, [5] = {} },
            { fullType = "Base.Bandage", [3] = 0, [5] = {} },
            { fullType = "Base.Bandage", [3] = 0, [5] = {} },
            { fullType = "Base.Bandage", [3] = 0, [5] = {} },
        }
        local fakeStock = {
            iterate = function()
                local i = 0
                return function()
                    i = i + 1
                    return recs[i]
                end
            end,
            resolveFullType = function(_, r) return r.fullType end,
            removeRecord = function(_, target)
                for idx = 1, #recs do
                    if recs[idx] == target then
                        table.remove(recs, idx)
                        return true
                    end
                end
                return false
            end,
            count = function(_, ft)
                local c = 0
                for idx = 1, #recs do
                    if recs[idx].fullType == ft then c = c + 1 end
                end
                return c
            end,
            getWeight = function() return 5.0 end,
            add = function() return true end,
        }

        -- Restock 1: Shotgun (index 1!) MUST survive stale trim; spoiled Apple shielded by coldStorage
        local r1 = Restock.Run(record, fakeStock, { authority = "server", force = true, now = 48 })
        T.equal(r1.protectedSold, 1, "player-sold Shotgun protected on restock 1")
        T.equal(r1.removedSpoiled, 0, "coldStorage prevented perishable expiration")
        T.equal(fakeStock:count("Base.Shotgun"), 1, "player-sold Shotgun still on shelf after restock 1")
        T.truthy(Progression.IsPlayerSoldProtected(record, "Base.Shotgun"), "Shotgun still has 1 protected restock remaining")

        -- Restock 2: Shotgun survives 2nd restock, then TTL reaches 0 for future natural turnover
        Restock.Run(record, fakeStock, { authority = "server", force = true, now = 96 })
        T.equal(fakeStock:count("Base.Shotgun"), 1, "player-sold Shotgun still on shelf after restock 2")
        T.falsy(Progression.IsPlayerSoldProtected(record, "Base.Shotgun"), "Shotgun ages out to normal turnover after 2 restocks")
    end)

    T.test("physical_bag_equip_and_wealth_driven_crew_recruitment", function()
        resetModules()
        local items = {
            makeItem("Base.Bag_DuffelBag", "Container", "Bag", 60, 1.0, { "ContainerBag", "ContainerBagDuffel" }, "Common"),
            makeItem("Base.Bag_ALICEpack", "Container", "Bag", 220, 1.5, { "ContainerBag", "ContainerBagBackpack", "Trade.Specialty" }, "Rare"),
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.1, { "FirstAid", "Trade.Staple", "Tier.1" }, "Common"),
        }
        installCatalog(items, 100)
        require("DTCommon/DTCommon_MarketSenseGateway")
        local Progression = require("DTCommon/DTCommon_TraderProgression")
        local Capacity = require("DTCommon/DTCommon_TraderCapacity")
        local Codec = require("DTCommon/DTCommon_TraderCodec")

        local record = { id = "t:caravan_crew", n = "Hollis", sp = "medic", b = 800, tb = 800, ca = { worldRole = "roaming" } }
        Progression.Ensure(record)
        local cap0 = Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" })

        -- Selling a duffel bag equips it onto the solo trader immediately
        local t1 = Progression.RecordTrade(record, { { fullType = "Base.Bag_DuffelBag" } }, {}, 50, 60, {})
        T.truthy(t1.equippedBags and #t1.equippedBags == 1, "sold duffel bag physically equipped")
        local carry1 = Progression.CarryBreakdown(record)
        T.equal(carry1.crewCount, 1, "starts as solo caravan")
        T.equal(#carry1.wornBags, 1, "1 bag worn")
        T.equal(carry1.wornBagWeight, 18, "duffel bag adds 18 wt")

        -- Selling a bigger ALICE pack replaces the smaller duffel bag (solo trader = 1 back slot)
        local t2 = Progression.RecordTrade(record, { { fullType = "Base.Bag_ALICEpack" } }, {}, 50, 220, {})
        T.truthy(t2.equippedBags and #t2.equippedBags == 1 and t2.equippedBags[1].replaced == 18, "ALICE pack swaps out smaller duffel")
        local carry2 = Progression.CarryBreakdown(record)
        T.equal(carry2.wornBagWeight, 28, "ALICE pack upgrades worn bag weight to 28")
        local capAfterBag = Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" })
        T.truthy(capAfterBag > cap0, "physical bag increases roaming carry capacity")

        -- Becoming wealthy recruits extra pack-guards up to 5
        record.b = 3500
        Progression.Ensure(record).turnover = 9000
        for _ = 1, 4 do
            Progression.EvaluateCrewRecruitment(record, { source = "test" })
            record.b = 3500
        end
        local carryRich = Progression.CarryBreakdown(record)
        T.equal(carryRich.crewCount, 5, "wealthy caravan recruits up to cap of 5 members")
        T.truthy(Capacity.ResolveMaxWeight(record, nil, { worldRole = "roaming" }) > capAfterBag, "larger crew raises carry capacity")

        -- Now that crew has 5 members, another duffel bag fits on a 2nd crew member!
        Progression.RecordTrade(record, { { fullType = "Base.Bag_DuffelBag" } }, {}, 50, 60, {})
        T.equal(#Progression.CarryBreakdown(record).wornBags, 2, "extra crew member wears 2nd sold bag")

        -- Codec round-trip preserves crewCount and wornBags
        local cold, hot = Codec.splitTrader(record.id, record)
        local merged = Codec.mergeTrader(cold, hot)
        T.equal(merged.ca.prog.crewCount, 5, "codec preserves crewCount")
        T.equal(#merged.ca.prog.wornBags, 2, "codec preserves wornBags")
    end)

    T.test("settlement_organic_growth_maturity_and_always_on_gossip_and_diegetic_dialogue", function()
        resetModules()
        local items = {
            makeItem("Base.Apple", "Food", "Perishable", 10, 0.2, { "FoodPerishable", "Trade.Staple" }, "Common"),
            makeItem("Base.Bandage", "Medical", "FirstAid", 15, 0.1, { "FirstAid", "Trade.Staple" }, "Common"),
            makeItem("Base.Bag_ALICEpack", "Container", "Bag", 220, 1.5, { "ContainerBag", "ContainerBagBackpack", "Trade.Specialty" }, "Rare"),
        }
        installCatalog(items, 100)
        require("DTCommon/DTCommon_MarketSenseGateway")
        require("DTCommon/Registries/MarketProfileRegistry")
        require("DTCommon/Definitions/MarketProfiles/CoreProfiles")
        local Storage = require("DTCommon/DTCommon_Storage")
        Storage.ResetForTests()
        require("DTCommon/DTCommon_ItemFlow")
        local Schema = require("DTCommon/DTCommon_MarketSchema")
        local Market = require("DTCommon/DTCommon_SettlementMarket")
        local Cap = require("DTCommon/DTCommon_TraderCapacity")
        local Config = require("DTCommon/DTCommon_Config")
        local Producer = require("DTCommon/DTCommon_MarketEventProducer")
        local Events = require("DTCommon/DTCommon_MarketEvents")
        require("DTCommon/Registries/MarketEventRegistry")
        require("DTCommon/Definitions/MarketEvents/ItemGlut")
        require("DTCommon/Definitions/MarketEvents/ItemShortage")

        -- 1. Refugee camp starts poor (camp maturity, small resident carry capacity)
        local camp = Market.GetOrCreate("camp_dixie", { profileID = "refugee" })
        T.truthy(camp and camp.wealth < 0.35, "refugee profile starts poor")
        T.equal(Market.ResolveMaturity(camp).id, "camp", "poor refugee settlement classified as camp")
        local campWeight = Cap.ResolveMaxWeight({ id = "t:camp", sp = "scavenger", ca = { worldRole = "resident", homeSettlementID = "camp_dixie" } }, nil, { worldRole = "resident", wealth = camp.wealth })
        T.truthy(campWeight >= 140 and campWeight <= 300, "camp resident capacity is compact scrappy stall: " .. tostring(campWeight))

        -- 2. Scavenge hauls + resident trade runs grow camp -> post -> hub
        for step = 1, 6 do
            Market.ApplyCommunityGrowth("camp_dixie", {
                source = "ph_scavenge",
                wealthDelta = 0.08,
                treasuryDelta = 500,
                yields = { food = 10, medical = 5, materials = 8 },
                now = step * 12,
            })
        end
        local grown = Market.Get("camp_dixie")
        T.equal(Market.ResolveMaturity(grown).id, "hub", "sustained scavenging & trading grows camp into hub")
        local hubWeight = Cap.ResolveMaxWeight({ id = "t:camp", sp = "scavenger", ca = { worldRole = "resident", homeSettlementID = "camp_dixie" } }, nil, { worldRole = "resident", wealth = grown.wealth })
        T.truthy(hubWeight >= 550, "hub resident capacity scales up to wholesale depot: " .. tostring(hubWeight))

        -- 3. Always-on player market gossip (even without sandbox toggle, and fallback to 'some traveler')
        T.equal(Config.ShouldBroadcastPlayerNamesInMarketNews(), true, "player market gossip always enabled")
        Market.ApplyTradeFlow("camp_dixie", {}, { { fullType = "Base.Apple", quantity = 35 } }, { now = 100 })
        Producer.EvaluateSettlement("camp_dixie", { now = 100 })
        local ev = Events.Get(Producer.EventID("camp_dixie", "item_glut", "Base.Apple"))
        T.truthy(ev and ev.params and ev.params.actorHint == "some traveler", "anonymous glut gossip attributes 'some traveler'")

        -- 4. Diegetic operations dialogue contains zero 'Tier' or 'XP' meta-labels
        local Dialogue = require("PsychopatzCore/ConvoEngine/Dialogue")
        require("DTCommon/Dialogue/Social/trader_operations")
        for _, topic in ipairs({ "settlement_camp", "settlement_post", "settlement_hub", "caravan_needs_pack", "caravan_growing_crew", "caravan_large_crew" }) do
            local line = Dialogue.Select("dt.trader.operations", { topic = topic })
            T.truthy(type(line) == "string" and #line > 10, "operations line exists for " .. topic)
            T.falsy(string.find(string.lower(line), "tier", 1, true), "no immersion-breaking 'tier' in " .. topic)
            T.falsy(string.find(string.lower(line), " xp", 1, true), "no immersion-breaking 'xp' in " .. topic)
        end

        -- 5. Apocalypse survival sanity: EVERY merchant accepts fresh edible food (Apple)
        local App = require("DTCommon/DTCommon_TraderAppetite")
        local emptyStore = { count = function() return 0 end }
        for _, archID in ipairs({ "arms", "mechanic", "builder", "tech", "outfitter", "blacksmith", "archivist", "bartender" }) do
            local verdict = App.Evaluate({ id = "t:" .. archID, sp = archID, ca = { quirk = "none" } }, emptyStore, "Base.Apple", nil, {}, { strictness = "realistic" })
            T.truthy(verdict.accepted == true and verdict.tier == "ACCEPTED", archID .. " accepts fresh Apple as survival staple")
        end

        -- 6. Two-sided spoken trade protocol covers cash buy, no-cash refusal, trader budget shortfall, and bag equip
        local Lines = require("DTCommon/DTCommon_TraderDialogueLines")
        local bNoCash = Lines.FormatTradeBeat(
            { buyRows = { { fullType = "Base.Apple", displayName = "Apple", quantity = 1 } }, buyTotal = 12, playerMoney = 0 },
            { accepted = false, reason = "insufficient_money" },
            {}, { traderID = "t:test" }
        )
        T.truthy(bNoCash.playerLine and bNoCash.npcLine and bNoCash.topic == "insufficient_funds", "insufficient_money speaks natural cash refusal")
        T.truthy(string.find(bNoCash.npcLine, "$12", 1, true), "insufficient_funds names exact shortfall")

        local bShort = Lines.FormatTradeBeat(
            { sellRows = { { fullType = "Base.Bandage", displayName = "Bandage", quantity = 10 } }, sellTotal = 200, traderCash = 50 },
            { accepted = false, reason = "trader_budget_exhausted", availableBudget = 50, shortfall = 150 },
            {}, { traderID = "t:test" }
        )
        T.equal(bShort.topic, "trader_insufficient_funds", "trader_budget_exhausted maps to natural speech")
        T.truthy(bShort.followUps and #bShort.followUps == 1 and bShort.followUps[1].id == "gift_shortfall_deal", "trader_budget_exhausted surfaces gift-shortfall convo choice")

        local bBag = Lines.FormatTradeBeat(
            { sellRows = { { fullType = "Base.Bag_ALICEpack", displayName = "Large Backpack", quantity = 1 } }, sellTotal = 200 },
            { accepted = true, totalValue = -200, progression = { equippedBags = { { capacity = 28 } } } },
            {}, { traderID = "t:test" }
        )
        T.equal(bBag.topic, "trader_bag_equipped", "sold bag triggers bag-equip spoken reaction")

        -- 7. Demeanor derivation, escalating insult -> cutoff lockout -> apology/gift repair, & rotten backfire
        local Actors = require("PsychopatzCore/Actors/PsychopatzActors")
        local Dem = require("DTCommon/DTCommon_TraderDemeanor")
        local Gifts = require("DTCommon/DTCommon_TraderGifts")
        Actors.Ensure({ id = "t:dem_actor", actorID = "t:dem_actor", displayName = "Eddie", role = "Merchant", ownerMod = "DynamicTrading" })
        local recDem = { id = "t:dem_actor", n = "Eddie", sp = "outfitter", b = 600, ca = { actorID = "t:dem_actor", worldRole = "roaming" } }
        local bagItems = {
            {
                _ft = "Base.Apple", _rot = true,
                getFullType = function(self) return self._ft end,
                isRotten = function(self) return self._rot end,
            },
            {
                _ft = "Base.Bag_ALICEpack", _rot = false,
                getFullType = function(self) return self._ft end,
                isRotten = function(self) return false end,
            },
        }
        local fakePlayer = {
            getUsername = function() return "tester" end,
            getInventory = function()
                return {
                    getItems = function()
                        return {
                            size = function() return #bagItems end,
                            get = function(_, idx) return bagItems[idx + 1] end,
                        }
                    end,
                    DoRemoveItem = function(_, target)
                        for i = 1, #bagItems do
                            if bagItems[i] == target then table.remove(bagItems, i); return true end
                        end
                        return false
                    end,
                }
            end,
        }
        local Feeling = require("PsychopatzCore/Actors/PsychopatzFeeling")
        local demInfo = Dem.Resolve(recDem, fakePlayer)
        T.truthy(demInfo and Feeling.IsValid(demInfo.feeling), "canonical Core feeling derived from PsychopatzCore.Feeling")
        T.truthy(demInfo.voiceRegister ~= nil, "voiceRegister derived from Core ActorPersonality")

        local ins1 = Dem.ApplySocialAct(recDem, fakePlayer, "insult")
        T.truthy(ins1.after.approval < 0, "1st insult reduces approval via Core SocialActRegistry")
        local ins2 = Dem.ApplySocialAct(recDem, fakePlayer, "insult")
        local ins3 = Dem.ApplySocialAct(recDem, fakePlayer, "insult")
        T.equal(ins3.outcome, "insult_fed_up", "repeated insults trigger Core escalation & DT fedUp lockout")
        T.equal(Dem.IsTradeLockedOut(recDem, fakePlayer), true, "fedUp trader is locked out of trading")
        T.equal(ins3.feeling, "angry", "fedUp trader resolves canonical angry feeling")

        -- Rotten gift backfires, triggers disgust feeling, and is NOT consumed
        local gRot = Gifts.GiveGift(recDem, fakePlayer, "Base.Apple")
        T.equal(gRot.outcome, "gift_rotten_backfire", "rotten apple gift backfires")
        T.equal(gRot.accepted, false, "trader refuses to keep rotten gift")
        T.equal(gRot.feeling, "disgust", "rotten gift transitions trader feeling to disgust")

        -- ALICE pack gift equips onto trader, boosts approval, and transitions to grateful
        local gBag = Gifts.GiveGift(recDem, fakePlayer, "Base.Bag_ALICEpack")
        T.equal(gBag.outcome, "gift_bag_upgrade", "gifting ALICE pack triggers bag upgrade")
        T.truthy(gBag.after.approval > gRot.after.approval, "bag gift boosts approval")
        T.equal(gBag.feeling, "grateful", "high-value bag gift transitions trader feeling to grateful")

        -- New emotional social acts (FLIRT / COMFORT / JOKE) route cleanly through Core SocialActRegistry
        local jokeRes = Dem.ApplySocialAct(recDem, fakePlayer, "joke")
        T.equal(jokeRes.actType, "JOKE", "joke routes to canonical Core JOKE act")
        T.truthy(Feeling.IsValid(jokeRes.feeling), "joke resolves canonical Core feeling")
    end)
end)

return T.finish("market_economy.trader_progression_lifecycle")
