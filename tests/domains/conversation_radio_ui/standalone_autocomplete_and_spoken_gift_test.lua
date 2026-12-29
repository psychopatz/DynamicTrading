-- DT_STANDALONE (PNC == nil) autocomplete capability isolation, prefix-first autocorrect,
-- self-registered DT fact responder, and unified spoken gift parity tests.
local T = require("tools.test_kernel.lua.kernel").forMod("DynamicTrading")

local function mockInvPlayer(entries)
    local items = {}
    for i = 1, #entries do
        local e = entries[i]
        local id = e.id or (200 + i)
        items[i] = {
            getID = function() return id end,
            getDisplayName = function() return e.name end,
            getName = function() return e.name end,
            getFullType = function() return e.fullType or ("Base." .. e.name:gsub("%s+", "")) end,
            getType = function() return e.name:gsub("%s+", "") end,
            getCategory = function() return e.category or "Item" end,
            getDisplayCategory = function() return e.category or "Item" end,
            IsFood = function() return e.isFood == true or e.category == "Food" end,
            isRotten = function() return e.isRotten == true end,
            isFresh = function() return e.isRotten ~= true end,
            isPoison = function() return e.isPoison == true end,
            isTaintedWater = function() return e.isTainted == true end,
        }
    end
    local list = { size = function() return #items end, get = function(_, idx) return items[idx + 1] end }
    return { getInventory = function() return { getItems = function() return list end } end }
end

T.suite("conversation_radio_ui.standalone_autocomplete_and_spoken_gift", function()
    T.test("dt_standalone_autocomplete_zero_ph_leaks_and_prefix_first", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "DTCommon", "common" }, { "DTCommon", "shared" },
        })
        -- Guarantee DT_STANDALONE isolation (PNC == nil)
        _G.PNC = nil
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "PsychopatzCore/Definitions/Intents/SocialIntents_EN"
        require "PsychopatzCore/Definitions/Intents/Packs/LoadPacks_EN"
        require "DTCommon/Conversation/IntentDataset_EN"
        require "DTCommon/Conversation/Packs/NegotiationAndSettlements_EN"
        require "DTCommon/Conversation/Topics/Trade"

        local Channel = require "PsychopatzCore/Conversation/PsychopatzConversationChannel"
        local AC = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemanticAutocomplete"
        if type(AC.InvalidateIndex) == "function" then AC.InvalidateIndex() end

        local capSet = Channel.ResolveForContext({
            channelMedium = "radio",
            capabilities = { "core.social", "dt.trade", "dt.haggle", "dt.market_intel" },
        })
        T.equal(capSet["dt.trade"], true, "dt.trade active")
        T.equal(capSet["hoomans.companion_orders"], nil, "no PH companion_orders in DT_STANDALONE")

        local dtCtx = { channelMedium = "radio", capabilities = capSet, isTrader = true, isCompanion = false }
        local leakProbes = { "head up", "check ", "watch the", "crouch", "stay by", "pile ", "wait " }
        local forbidSub = { "head up", "check the", "watch the", "crouch", "stay by", "pile ", "wait by", "follow me", "guard ", "sit down", "scavenge", "loot " }
        for i = 1, #leakProbes do
            local items = AC.Suggest(leakProbes[i], {
                limit = 6, capabilities = capSet, context = dtCtx, channelMedium = "radio",
            })
            for j = 1, #(items or {}) do
                local it = items[j]
                if it.kind ~= "word" and it.kind ~= "autocorrect" then
                    local txt = string.lower(tostring(it.replacement or it.label or ""))
                    for k = 1, #forbidSub do
                        T.falsy(string.find(txt, forbidSub[k], 1, true) ~= nil,
                            "DT_STANDALONE probe '" .. leakProbes[i] .. "' leaked PH command: " .. txt)
                    end
                end
            end
        end

        -- Prefix-first autocorrect gate: 'sor' -> 'sorry', 'hag' -> 'haggle', 0 ~for/~fog/~hug spam
        local sorItems = AC.Suggest("sor", { limit = 6, capabilities = capSet, context = dtCtx, channelMedium = "radio" })
        local sawSorry = false
        for i = 1, #(sorItems or {}) do
            local lbl = string.lower(tostring(sorItems[i].label or sorItems[i].replacement or ""))
            if string.find(lbl, "sorry", 1, true) then sawSorry = true end
            T.falsy(lbl == "~for" or lbl == "~fog" or lbl == "~hug", "no spurious autocorrect on 'sor': " .. lbl)
        end
        T.truthy(sawSorry, "'sor' suggests 'sorry' prefix")

        local hagItems = AC.Suggest("hag", { limit = 6, capabilities = capSet, context = dtCtx, channelMedium = "radio" })
        local sawHaggle = false
        for i = 1, #(hagItems or {}) do
            local lbl = string.lower(tostring(hagItems[i].label or hagItems[i].replacement or ""))
            if string.find(lbl, "haggle", 1, true) then sawHaggle = true end
            T.falsy(lbl == "~hug" or lbl == "~for" or lbl == "~fog", "no spurious autocorrect on 'hag': " .. lbl)
        end
        T.truthy(sawHaggle, "'hag' suggests 'haggle' prefix")
    end)

    T.test("dt_standalone_spoken_gift_parity_and_fact_responder", function()
        T.addPackagePaths({
            { "PsychopatzCore", "common" }, { "PsychopatzCore", "shared" },
            { "DTCommon", "common" }, { "DTCommon", "shared" },
        })
        _G.PNC = nil
        require "PsychopatzCore/Definitions/Lexicons/LoadBuiltins"
        require "DTCommon/Conversation/DTFactProviders"
        local Sem = require "PsychopatzCore/ConvoEngine/NLU/PsychopatzSemantic"
        local GiftOffer = require "PsychopatzCore/Actors/PsychopatzGiftOffer"
        local TurnPipeline = require "PsychopatzCore/ConvoEngine/TurnPipeline"

        local trader = { id = "dt_hank", name = "Hank Mercer", role = "trader", personality = { materialism = 70 } }
        local p = mockInvPlayer({
            { id = 1, name = "Apple", category = "Food", isFood = true },
            { id = 2, name = "Apple", category = "Food", isFood = true },
        })
        local eRadio = GiftOffer.EvaluateTurn("Here are 2 apples for you", Sem.Parser.Parse("Here are 2 apples for you", {}), p, "radio", { parser = Sem.Parser, actor = trader, bypassCache = true })
        T.equal(eRadio.status, "radio_blocked", "DTAbstract radio trader deflects physical gift")

        local eInPerson = GiftOffer.EvaluateTurn("Here are 2 apples for you", Sem.Parser.Parse("Here are 2 apples for you", {}), p, "in_person", { parser = Sem.Parser, actor = trader, bypassCache = true })
        T.equal(eInPerson.status, "exact", "DTLive in-person trader accepts spoken gift")
        T.equal(eInPerson.acceptedQty, 2, "acceptedQty 2")

        local responders = TurnPipeline.ListFactResponders()
        local foundDT = false
        for i = 1, #responders do
            if responders[i].id == "dt.haggle_and_market" then foundDT = true; break end
        end
        T.truthy(foundDT, "DT self-registered dt.haggle_and_market fact responder on TurnPipeline")
    end)
end)

T.finish()
