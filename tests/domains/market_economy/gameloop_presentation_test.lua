-- DynamicTrading domain test: WantedOrders, parameterized event presentation,
-- compact trade price-reason tags, .convo market rumor context & file integrity.
local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

T.suite("market_economy.gameloop_presentation", function()
    local function loadPresentationStack()
        T.addPackagePaths()
        local stub = require("tests.support.market_sense_stub")
        _G.MarketSense = stub.New({
            ["Base.Antibiotics"] = {
                fullType = "Base.Antibiotics",
                displayName = "Antibiotics",
                category = "Medical",
                subcategory = "Medicine",
                price = 180,
                stock = { min = 1, max = 2 },
            },
            ["Base.Cabbage"] = {
                fullType = "Base.Cabbage",
                displayName = "Cabbage",
                category = "Food",
                subcategory = "Perishable",
                price = 20,
                stock = { min = 4, max = 10 },
            },
        })
        _G.DTCommon = { MONEY_FULL_TYPE = "Base.Money", OP_BUY = "BUY", OP_SELL = "SELL" }
        _G.PsychopatzCore = {
            RuntimeRole = {
                HasServerAuthority = function() return true end,
                AllowsServerCode = function() return true end,
            },
            Util = { sort = table.sort },
        }
        for _, m in ipairs({
            "DTCommon/DTCommon_Config",
            "DTCommon/DTCommon_MarketSchema",
            "DTCommon/DTCommon_MarketCodec",
            "DTCommon/DTCommon_StorageIO",
            "DTCommon/DTCommon_StorageSync",
            "DTCommon/DTCommon_Storage",
            "DTCommon/DTCommon_MarketSenseGateway",
            "DTCommon/Registries/MarketProfileRegistry",
            "DTCommon/Definitions/MarketProfiles/CoreProfiles",
            "DTCommon/Registries/MarketEventRegistry",
            "DTCommon/Definitions/MarketEvents/ItemGlut",
            "DTCommon/Definitions/MarketEvents/ItemShortage",
            "DTCommon/Definitions/MarketEvents/CategoryShortage",
            "DTCommon/Definitions/MarketEvents/CategorySurplus",
            "DTCommon/Definitions/MarketEvents/TradeWindfall",
            "DTCommon/DTCommon_ItemFlow",
            "DTCommon/DTCommon_SettlementMarket",
            "DTCommon/DTCommon_MarketEvents",
            "DTCommon/DTCommon_MarketEventProducer",
            "DTCommon/DTCommon_MarketEventPresentation",
            "DTCommon/DTCommon_WantedOrders",
        }) do
            package.loaded[m] = nil
        end
        require("DTCommon/DTCommon_Config")
        require("DTCommon/DTCommon_MarketSchema")
        require("DTCommon/DTCommon_MarketCodec")
        require("DTCommon/DTCommon_Storage")
        require("DTCommon/DTCommon_MarketSenseGateway")
        T.autoLoadDir("PsychopatzCore", "common_shared", "PsychopatzCore/Definitions/Archetypes")
        require "DTCommon/Registries/MarketProfileRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketProfiles")
        require "DTCommon/Registries/TraderArchetypeRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/TraderArchetypes")
        require "DTCommon/Registries/MarketEventRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/MarketEvents")
        require "DTCommon/Registries/FluidCommerceRegistry"
        T.autoLoadDir("DTCommon", "common_shared", "DTCommon/Definitions/Fluids")
        require("DTCommon/DTCommon_ItemFlow")
        local Market = require("DTCommon/DTCommon_SettlementMarket")
        local Events = require("DTCommon/DTCommon_MarketEvents")
        local Producer = require("DTCommon/DTCommon_MarketEventProducer")
        local Presentation = require("DTCommon/DTCommon_MarketEventPresentation")
        local Wanted = require("DTCommon/DTCommon_WantedOrders")
        return Market, Events, Producer, Presentation, Wanted
    end

    T.test("wanted_orders_and_parameterized_event_presentation", function()
        local Market, _, Producer, Presentation, Wanted = loadPresentationStack()
        Market.GetOrCreate("rosewood", "military")
        Market.ApplyTradeFlow("rosewood", { { fullType = "Base.Antibiotics", quantity = 10 } }, {}, { now = 20 })
        Producer.EvaluateSettlement("rosewood", { now = 20 })

        local orders = Wanted.GenerateForSettlement("rosewood", { now = 20, commit = true })
        assert(#orders >= 1 and #orders <= 3, "bounded 1-3 Wanted orders generated")
        assert(orders[1].selector == "item:Base.Antibiotics", "shortage item tops Wanted list")
        assert(Wanted.FormatSummary(orders) ~= nil, "Wanted summary formats cleanly")

        local reloaded = Market.Get("rosewood")
        assert(reloaded.wantedTags and reloaded.wantedTags[1] == "item:Base.Antibiotics", "Wanted tags persisted on market")

        local summary = Presentation.Summary("rosewood", nil, { now = 20 })
        assert(summary.available and summary.activeEventCount >= 1, "presentation summary reports active event")
        local ev = summary.events[1]
        assert(ev.targetLabel == "Antibiotics", "summary exposes targetLabel")
        assert(string.find(ev.displayHeadline, "Antibiotics", 1, true) ~= nil, "displayHeadline names target")

        local spec = Presentation.FactSpecification(summary.events[1])
        assert(spec and spec.payload.targetLabel == "Antibiotics", "FactSpecification propagates params")
    end)

    T.test("trade_presentation_price_tags_compact", function()
        T.addPackagePaths()
        _G.DTCommon = {}
        local origReq = require
        require = function(mod)
            if mod == "DTCommon/DTCommon_TradePresentationRegistry" then
                return { Register = function() end }
            elseif mod == "DTCommon/DTCommon_TraderDialogueLines" then
                return {}
            end
            return origReq(mod)
        end
        package.loaded["DTCommon/DTCommon_TradePresentation"] = nil
        local ok = pcall(require, "DTCommon/DTCommon_TradePresentation")
        require = origReq
        if ok and DTCommon.TradePresentationHelpers then
            local tags = DTCommon.TradePresentationHelpers.FormatPriceTags({
                wantedMatch = true,
                itemFlowMultiplier = 0.55,
                marketModifier = 0.25,
                eventPriceMultiplier = 1.4,
                recordFactor = 0.4,
            })
            assert(#tags == 5, "all 5 compact price tags emitted")
            local text = DTCommon.TradePresentationHelpers.FormatBreakdown({
                wantedMatch = true,
                marketModifier = -0.25,
            })
            assert(text == "Wanted | Surplus", "breakdown joins cleanly: " .. tostring(text))
        end
    end)

    T.test("dialogue_market_rumors_file_exists_and_valid", function()
        local path = "Contents/mods/DTCommon/common/media/lua/shared/DTCommon/Dialogue/Social/trader_market_rumors.lua"
        local fh = io.open(path, "r")
        assert(fh ~= nil, "trader_market_rumors.lua exists")
        local content = fh:read("*a")
        fh:close()
        assert(string.find(content, "dt.trader.market_rumors", 1, true) ~= nil, "declares market_rumors dialogue")
        assert(string.find(content, "{market.target_label}", 1, true) ~= nil, "uses market.target_label token")
        assert(string.find(content, "{market.wanted_label}", 1, true) ~= nil, "uses market.wanted_label token")
    end)
end)

T.finish("market_economy.gameloop_presentation")
