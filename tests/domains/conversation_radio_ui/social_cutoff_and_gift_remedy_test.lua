local T = require("tools.test_kernel.lua.kernel").forMod("DTCommon")

local function makeList(items)
    return {
        size = function() return #items end,
        get = function(_, idx) return items[idx + 1] end,
        _items = items,
    }
end

local function makeContainer(items)
    local c = { _items = items }
    function c:getItems() return makeList(self._items) end
    function c:Remove(item)
        for i = #self._items, 1, -1 do
            if self._items[i] == item then
                table.remove(self._items, i)
                return true
            end
        end
        return false
    end
    function c:DoRemoveItem(item) return self:Remove(item) end
    return c
end

local function makeItem(spec)
    local fc = nil
    if spec.fluid then
        fc = {
            getAmount = function() return 1.0 end,
            getPrimaryFluid = function()
                return { getFluidTypeString = function() return spec.fluid end }
            end,
        }
    end
    return {
        getID = function() return spec.id end,
        getFullType = function() return spec.fullType end,
        getDisplayName = function() return spec.displayName or "Item" end,
        getName = function() return spec.displayName or "Item" end,
        getFluidContainer = function() return fc end,
        getInventory = function() return nil end,
        isFavorite = function() return spec.favorite == true end,
        isEquipped = function() return spec.equipped == true end,
        isRotten = function() return spec.rotten == true end,
        isTaintedWater = function() return spec.tainted == true end,
        getPoisonPower = function() return spec.poison and 10 or 0 end,
        isBroken = function() return spec.broken == true end,
        getDisplayCategory = function() return "Food" end,
        getType = function() return "Normal" end,
        hasTag = function() return false end,
    }
end

local function makePlayer(items)
    local inv = makeContainer(items)
    return {
        getInventory = function() return inv end,
        getUsername = function() return "DTPlayer" end,
        getOnlineID = function() return 7 end,
        isEquipped = function() return false end,
        isEquippedClothing = function() return false end,
    }, inv
end

local function setupEnv()
    T.addPackagePaths()
    _G.isServer = function() return false end
    _G.isClient = function() return false end
    _G.getText = function(s) return s end
    _G.getGameTime = function()
        return { getWorldAgeHours = function() return 48.0 end }
    end
    _G.Events = _G.Events or setmetatable({}, {
        __index = function(t, k)
            local h = { Add = function() end, Remove = function() end }
            rawset(t, k, h)
            return h
        end,
    })
end

T.suite("conversation_radio_ui.social_cutoff_and_gift_remedy", function()
    T.test("snapshot_blocks_cutoff_and_choices_gate_gifts_face_to_face_only", function()
        setupEnv()
        require "PsychopatzCore/00_PsychopatzCore_Init"
        require "DTCommon/00_DTCommon_Init"
        local Demeanor = require "DTCommon/DTCommon_TraderDemeanor"
        local Service = require "DTCommon/DTCommon_TraderService"
        local Choices = require "DTCommon/Conversation/DTCommon_TraderConvoChoices"
        local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"

        local created = Service.Create({
            traderID = "trader:cutoff_1",
            displayName = "Marge",
            actorID = "actor:marge_1",
            provider = "DTAbstract",
            providerState = "abstract",
            abstractAccessEnabled = true,
        })
        T.truthy(created ~= nil, "created real trader record in DTCommon.Storage")
        local rec = Service.GetRecord("trader:cutoff_1")
        rec.ca = rec.ca or {}
        rec.ca.fedUp = true

        local player = makePlayer({})
        local snap, err = Service.Snapshot("trader:cutoff_1", player, { mode = "abstract" })
        T.equal(snap, nil, "Service.Snapshot returns nil for cut-off trader")
        T.equal(err, "trader_hostile_cutoff", "Service.Snapshot rejects with trader_hostile_cutoff")

        -- Conversation choices lock [Trade] when cut off
        local tradeChoice = Choices.BuildActionChoice({ id = "DT.trade" }, {
            traderID = "trader:cutoff_1",
            actorID = "actor:marge_1",
            role = "merchant",
            mode = "in_person",
            relationship = { approval = -25 },
            record = rec,
        })
        T.equal(tradeChoice.disabled, true, "cut-off trader disables [Trade] choice")

        -- Landing choices include [Offer a peace offering] (physicalGift-gated) + grievance [Apologize]
        local landingChoices = Choices.BuildLandingChoices({
            actor = {
                social = {
                    relationships = {
                        ["player:local"] = {
                            approval = -25,
                            hostilityCount = 2,
                            memories = { { type = "social_insult", createdAt = 5 } },
                        },
                    },
                },
            },
        }, {
            traderID = "trader:cutoff_1",
            actorID = "actor:marge_1",
            role = "merchant",
            mode = "in_person",
            relationship = { approval = -25, hostilityCount = 2 },
            record = rec,
            context = {},
        })
        local foundPeace, foundApology = nil, nil
        for i = 1, #landingChoices do
            local ch = landingChoices[i]
            if ch.id == "core_peace_offering" then foundPeace = ch end
            if ch.id == "core_apologize" then foundApology = ch end
        end
        T.truthy(foundPeace ~= nil, "cut-off trader surfaces [Offer a peace offering]")
        T.truthy(foundApology ~= nil, "grievance-grounded [Apologize] appears when grievance exists")

        -- Capability gate hides peace offering on radio, shows face-to-face
        local radioChan = Channel.Resolve({ mode = "radio" })
        local liveChan = Channel.Resolve({ mode = "in_person" })
        T.equal(Channel.MatchesWhen(foundPeace.when, radioChan, {}), false, "radio hides peace offering")
        T.equal(Channel.MatchesWhen(foundPeace.when, liveChan, {}), true, "face-to-face shows peace offering")
        T.truthy(Demeanor.IsTradeLockedOut(rec, player) == true, "Demeanor.IsTradeLockedOut agrees with cutoff")
    end)

    T.test("spoken_gift_exact_item_reconciles_and_rotten_backfires", function()
        setupEnv()
        require "PsychopatzCore/00_PsychopatzCore_Init"
        require "DTCommon/00_DTCommon_Init"
        local Demeanor = require "DTCommon/DTCommon_TraderDemeanor"
        local Gifts = require "DTCommon/DTCommon_TraderGifts"
        local Policy = require "DTCommon/Conversation/DTCommon_TraderConvoPolicy"
        local Semantic = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local SocialNLU = require "PsychopatzCore/ConvoEngine/NLU/Social/PsychopatzSocialNLU"
        SocialNLU.Register(true)

        local cran = makeItem({ id = 801, fullType = "Base.WaterBottleFull", displayName = "Bottle", fluid = "CranberryJuice" })
        local milk = makeItem({ id = 802, fullType = "Base.WaterBottleFull", displayName = "Bottle", fluid = "Milk" })
        local rotten = makeItem({ id = 803, fullType = "Base.Apple", displayName = "Rotten Apple", rotten = true })
        local player, inv = makePlayer({ milk, cran, rotten })

        -- Spoken gift rejected cleanly over radio
        local ir = Semantic.Parser.Parse("here have some cranberry juice")
        local radioResp = Policy.ResponseFor("trader:g1", ir, {
            actorID = "actor:g1",
            conversationMode = "radio",
            player = player,
        })
        T.equal(radioResp.branch, "GIFT_RADIO_BLOCKED", "spoken gift blocked on radio")

        -- Direct TraderGifts.GiveGift with rotten item backfires and does NOT clear fedUp
        local rec = {
            id = "trader:g1",
            n = "Hank",
            ca = { actorID = "actor:g1", fedUp = true, refuseTradeUntil = 999 },
        }
        local rotRes = Gifts.GiveGift(rec, player, "Base.Apple", { itemID = 803, isPeaceOffering = true })
        T.equal(rotRes.accepted, false, "rotten gift rejected")
        T.equal(rotRes.reconciled, false, "rotten gift never reconciles")
        T.equal(rec.ca.fedUp, true, "fedUp stays true after rotten gift")

        -- Exact itemID 801 (Cranberry Juice) reconciles & clears fedUp + refuseTradeUntil
        local goodRes = Gifts.GiveGift(rec, player, "Base.WaterBottleFull", { itemID = 801, isPeaceOffering = true })
        T.equal(goodRes.accepted, true, "cranberry juice peace offering accepted")
        T.equal(goodRes.reconciled, true, "peace offering reconciles cut-off trader")
        T.equal(rec.ca.fedUp, false, "fedUp cleared")
        T.equal(rec.ca.refuseTradeUntil, nil, "refuseTradeUntil cleared")
        local hasMilk, hasCran = false, false
        for i = 1, #inv._items do
            if inv._items[i]:getID() == 802 then hasMilk = true end
            if inv._items[i]:getID() == 801 then hasCran = true end
        end
        T.equal(hasCran, false, "exact itemID 801 removed")
        T.equal(hasMilk, true, "other WaterBottleFull (802 Milk) preserved")
    end)

    T.test("dtlive_aggro_source_has_zero_global_hostile_any_player", function()
        -- Verify DTLive_TraderWorldProvider no longer uses global hostile_any_player
        -- and routes aggro through directed per-player personal enemy state.
        setupEnv()
        local checked = 0
        for tpl in string.gmatch(package.path, "[^;]+") do
            if string.find(tpl, "DTLive", 1, true) or string.find(tpl, "DTCommon", 1, true) then
                local candidate = string.gsub(tpl, "%?", "DTLive/DTLive_TraderWorldProvider")
                local fh = io.open(candidate, "r")
                if fh then
                    local src = fh:read("*a")
                    fh:close()
                    checked = checked + 1
                    T.equal(string.find(src, '= "hostile_any_player"', 1, true), nil,
                        "zero global hostile_any_player assignment in " .. candidate)
                    T.equal(string.find(src, 'tacticalClass = "hostile"', 1, true), nil,
                        "zero global tacticalClass hostile assignment in " .. candidate)
                    T.truthy(string.find(src, "ApplyEventMutation", 1, true) ~= nil,
                        "uses directed per-player relationship mutation in " .. candidate)
                end
            end
        end
        T.truthy(checked >= 1, "verified DTLive_TraderWorldProvider source")
    end)
end)

return T.finish("conversation_radio_ui.social_cutoff_and_gift_remedy")
