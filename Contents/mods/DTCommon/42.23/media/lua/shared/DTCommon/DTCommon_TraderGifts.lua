-- DynamicTrading direct physical item gifting & Core ActorSocialServer
-- gift handler registration (split out of DTCommon_TraderDemeanor.lua).
-- All spoken gift reactions resolve from DTCommon/Dialogue/Social/trader_social_demeanor.lua.
-- Kahlua2-safe Lua 5.1; zero bare table.sort; zero next().

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderGifts = DTCommon.TraderGifts or {}

local Gifts = DTCommon.TraderGifts
local Demeanor = DTCommon.TraderDemeanor or require "DTCommon/DTCommon_TraderDemeanor"
PC_Util.optionalRequire("DTCommon/Dialogue/Social/trader_social_demeanor")

local function findGiftItemRecursive(player, itemID, fullType)
    if not player or type(player.getInventory) ~= "function" then return nil, nil end
    local rootInv = player:getInventory()
    if not rootInv then return nil, nil end
    local queue = { { c = rootInv, d = 0 } }
    local visited = {}
    local head = 1
    local fallbackItem, fallbackCont = nil, nil
    while head <= #queue do
        local node = queue[head]
        head = head + 1
        local c = node.c
        if c and not visited[c] then
            visited[c] = true
            local list = type(c.getItems) == "function" and c:getItems() or nil
            local sz = list and type(list.size) == "function" and tonumber(list:size()) or 0
            for i = 0, sz - 1 do
                local cand = list:get(i)
                if cand then
                    local sub = type(cand.getInventory) == "function" and cand:getInventory() or nil
                    if sub and node.d < 4 then
                        queue[#queue + 1] = { c = sub, d = node.d + 1 }
                    end
                    local isEq = (type(cand.isEquipped) == "function" and cand:isEquipped() == true)
                        or (type(player.isEquipped) == "function" and player:isEquipped(cand) == true)
                    local isFav = type(cand.isFavorite) == "function" and cand:isFavorite() == true
                    if not isEq and not isFav then
                        local cid = type(cand.getID) == "function" and cand:getID() or nil
                        local cft = type(cand.getFullType) == "function" and tostring(cand:getFullType()) or ""
                        if itemID ~= nil and cid ~= nil and tostring(cid) == tostring(itemID) then
                            return cand, c
                        end
                        if not fallbackItem and fullType ~= "" and cft == fullType then
                            fallbackItem = cand
                            fallbackCont = c
                        end
                    end
                end
            end
        end
    end
    return fallbackItem, fallbackCont
end

-- Authoritative direct item gift: physically transfers item from player to
-- trader (exact B42 itemID preferred), evaluates quirk/upgrade/peace/rotten
-- outcome, updates SocialAuthority, clears fedUp/refuseTradeUntil on recovery,
-- and records a canonical Core Feeling stimulus.
function Gifts.GiveGift(record, player, fullType, options)
    if type(record) ~= "table" or not player then return nil, "invalid_gift_args" end
    options = type(options) == "table" and options or {}
    local ft = tostring(fullType or "")
    local targetItemID = options.itemID
    if ft == "" and targetItemID == nil then return nil, "item_required" end

    local itemObj, itemCont = findGiftItemRecursive(player, targetItemID, ft)
    if not itemObj then return nil, "item_not_in_bag" end
    if ft == "" and type(itemObj.getFullType) == "function" then
        ft = tostring(itemObj:getFullType() or "")
    end

    local cond = type(itemObj.getCondition) == "function" and tonumber(itemObj:getCondition()) or nil
    local condMax = type(itemObj.getConditionMax) == "function" and tonumber(itemObj:getConditionMax()) or nil
    local isSpoiled = (type(itemObj.isRotten) == "function" and itemObj:isRotten() == true)
        or (type(itemObj.isTaintedWater) == "function" and itemObj:isTaintedWater() == true)
        or (type(itemObj.isTainted) == "function" and itemObj:isTainted() == true)
        or (type(itemObj.getPoisonPower) == "function" and (tonumber(itemObj:getPoisonPower()) or 0) > 0)
        or (type(itemObj.isPoison) == "function" and itemObj:isPoison() == true)
        or (type(itemObj.isBroken) == "function" and itemObj:isBroken() == true)
        or (cond ~= nil and condMax ~= nil and condMax > 0 and cond <= 0)

    local internal = Demeanor._Internal or {}
    local gw = rawget(DTCommon, "MarketSenseGateway")
    local meta = gw and type(gw.GetItemMeta) == "function" and gw.GetItemMeta(ft) or { fullType = ft }
    meta.fullType = meta.fullType or ft
    local Curation = DTCommon.StockCuration or require "DTCommon/DTCommon_StockCuration"
    local tagSet = Curation.CollectTagSet(meta)
    local App = rawget(DTCommon, "TraderAppetite")
    local dem = Demeanor.Resolve(record, player)
    local before = Demeanor.ResolveStanding(record, player)
    local actorID = tostring((record.ca and record.ca.actorID) or record.id or "")
    local targetKey = internal.playerPrimaryKey(player)

    local outcome = "gift_useful"
    local dApp, dRes, dFam = 7, 3, 2
    local consumeItem = true
    local equippedBag = nil
    local highValue = false
    local repulsive = false

    if isSpoiled then
        outcome = "gift_rotten_backfire"
        dApp, dRes, dFam = -12, -6, 0
        consumeItem = false
        repulsive = true
    elseif tagSet["Trade.Unsellable"] == true or tagSet["Hazard.Broken"] == true
        or tagSet["GardeningCompost"] == true or tagSet["LiquidHairDye"] == true
    then
        outcome = "gift_junk_backfire"
        dApp, dRes, dFam = -6, -3, 0
        consumeItem = false
        repulsive = true
    else
        local isQuirkHit = (dem.quirk == "smoker" and (tagSet["Smoking"] == true or tagSet["Theme.Smoking"] == true))
            or (dem.quirk == "bookworm" and tostring(meta.category or "") == "Literature")
        local isBag = tostring(meta.category or "") == "Container" and tostring(meta.subcategory or "") == "Bag"
        local isCooler = (tostring(meta.category or "") == "Container" and tostring(meta.subcategory or "") == "Cooler")
            or tagSet["ContainerCooler"] == true
        local verdict = (App and type(App.Evaluate) == "function")
            and App.Evaluate(record, nil, ft, itemObj, {}, { strictness = "realistic" }) or nil

        if isBag then
            local Wealth = rawget(DTCommon, "CaravanWealth")
            if Wealth and type(Wealth.EquipBag) == "function" then
                equippedBag = Wealth.EquipBag(record, meta, tagSet)
            end
            outcome = "gift_bag_upgrade"
            dApp, dRes, dFam = 22, 12, 5
            highValue = true
        elseif isCooler then
            local Wealth = rawget(DTCommon, "CaravanWealth")
            if Wealth and type(Wealth.Ensure) == "function" then
                local w = Wealth.Ensure(record)
                if w then w.coldStorage = true end
            end
            outcome = "gift_cooler_upgrade"
            dApp, dRes, dFam = 20, 10, 5
            highValue = true
        elseif isQuirkHit then
            outcome = "gift_quirk"
            dApp, dRes, dFam = 18, 8, 4
            highValue = true
        elseif before.lockedOut or before.id == "irritated" or options.isPeaceOffering == true then
            local price = tonumber(meta.price) or 0
            local forgiving = (dem.axes.forgiveness or 50) >= 50
            if price >= 25 or (verdict and verdict.tier == "PREFERRED") or forgiving or options.isPeaceOffering == true then
                outcome = "gift_peace_accepted"
                dApp = math.max(18, (Demeanor.CUTOFF_APPROVAL + 5) - (before.approval or 0))
                dRes, dFam = 8, 2
                record.ca = record.ca or {}
                record.ca.fedUp = false
                record.ca.refuseTradeUntil = nil
                highValue = true
            else
                outcome = "gift_peace_insufficient"
                dApp, dRes, dFam = 5, 2, 1
            end
        elseif verdict and (verdict.tier == "PREFERRED" or verdict.tier == "WANTED") then
            outcome = "gift_preferred"
            dApp, dRes, dFam = 14, 6, 3
            highValue = true
        end
    end

    if consumeItem and itemCont then
        if type(itemCont.DoRemoveItem) == "function" then
            itemCont:DoRemoveItem(itemObj)
        elseif type(itemCont.Remove) == "function" then
            itemCont:Remove(itemObj)
        end
        if type(sendRemoveItemFromContainer) == "function" then
            pcall(sendRemoveItemFromContainer, itemCont, itemObj)
        end
        if not equippedBag and DTCommon.Storage and DTCommon.TraderStock then
            local store = DTCommon.Storage.LoadInventory(record)
            local enc = DTCommon.TraderStock.EncodeItem(ft, 1)
            if store and enc and type(store.add) == "function" then
                pcall(store.add, store, enc)
                DTCommon.Storage.SaveInventory(record, store)
            end
        end
    end

    internal.recordSocialDeltaForActor(actorID, targetKey, "trade." .. outcome, dApp, dRes, dFam, {
        dynamic_trading = true,
        gift = true,
        outcome = outcome,
    })
    local rippled = internal.rippleToCaravanCrew(record, actorID, targetKey, "trade." .. outcome, dApp, dRes, dFam)
    local after = Demeanor.ResolveStanding(record, player)
    if consumeItem and not repulsive and after.approval > Demeanor.CUTOFF_APPROVAL then
        record.ca = record.ca or {}
        record.ca.fedUp = false
        record.ca.refuseTradeUntil = nil
        after = Demeanor.ResolveStanding(record, player)
    end
    local reconciled = consumeItem and (not repulsive) and before.lockedOut == true and after.lockedOut ~= true

    local fMod = internal.getFeelingMod()
    if fMod then
        local seedObj = internal.resolveActorSeed(record)
        fMod.RecordStimulus(seedObj, targetKey, {
            actID = "GIFT",
            spoiled = isSpoiled,
            repulsive = repulsive,
            highValue = highValue,
            giftDisposition = consumeItem and "accepted" or "rejected",
            approval = after.approval,
            respect = after.respect,
            familiarity = after.familiarity,
            worldAgeHours = internal.worldAge(),
        })
    end
    local resolvedAfter = Demeanor.Resolve(record, player)

    local responseText = nil
    local Dialogue = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.Dialogue or nil
    if Dialogue and type(Dialogue.HasPool) == "function" and Dialogue.HasPool("dt.trader.gift_reaction") then
        responseText = Dialogue.Select("dt.trader.gift_reaction", {
            actorID = actorID,
            topic = outcome,
            feeling = resolvedAfter.feeling,
            feelingFamily = resolvedAfter.feelingFamily,
            reconciled = reconciled,
        })
    end

    return {
        ok = true,
        accepted = consumeItem,
        fullType = ft,
        itemID = type(itemObj.getID) == "function" and itemObj:getID() or targetItemID,
        outcome = outcome,
        reconciled = reconciled,
        responseText = responseText or "",
        feeling = resolvedAfter.feeling,
        feelingFamily = resolvedAfter.feelingFamily,
        feelingIntensity = resolvedAfter.feelingIntensity,
        feelingTrace = resolvedAfter.trace,
        demeanor = resolvedAfter,
        equippedBag = equippedBag,
        before = before,
        after = after,
        dApproval = dApp,
        dRespect = dRes,
        dFamiliarity = dFam,
        crewRippled = rippled,
    }
end

-- Plug TraderGifts.GiveGift into Core's ActorSocialServer gift handler registry
-- (priority = 100, above ProjectHoomans priority = 80).
local function ensureCoreGiftHandlerRegistered(allowRequire)
    local internal = Demeanor._Internal or {}
    local Srv = internal.getSocialServer and internal.getSocialServer(allowRequire) or nil
    if Srv and type(Srv.RegisterGiftHandler) == "function" then
        Srv.RegisterGiftHandler("dynamictrading.trader_gift", {
            priority = 100,
            matches = function(actorID)
                return internal.findTraderRecordByActorID(actorID) ~= nil
            end,
            execute = function(actorID, player, args)
                local rec = internal.findTraderRecordByActorID(actorID)
                if not rec then return nil end
                local res, err = Gifts.GiveGift(rec, player, args.itemType, {
                    itemID = args.itemID,
                    isPeaceOffering = args.isPeaceOffering == true,
                    apologyTopic = args.apologyTopic,
                })
                if not res then
                    return false, tostring(err or "gift_failed")
                end
                local after = type(res.after) == "table" and res.after or {}
                return res.accepted == true, {
                    accepted = res.accepted == true,
                    status = res.accepted and "applied" or "backfire",
                    disposition = res.outcome,
                    itemType = res.fullType,
                    itemID = res.itemID,
                    approval = after.approval,
                    respect = after.respect,
                    familiarity = after.familiarity,
                    state = after.lockedOut and "enemy" or "neutral",
                    fedUp = after.lockedOut == true,
                    annoyed = after.id == "irritated",
                    reconciled = res.reconciled == true,
                    feeling = res.feeling,
                    feelingFamily = res.feelingFamily,
                    feelingIntensity = res.feelingIntensity,
                    responseText = res.responseText,
                }
            end,
        })
        return true
    end
    return false
end

Gifts.EnsureCoreGiftHandlerRegistered = ensureCoreGiftHandlerRegistered
-- Only bind immediately during shared load if ActorSocialServer is already loaded;
-- server bootstrap (00_DTCommon_Server_Init.lua) registers it once server/ loads.
ensureCoreGiftHandlerRegistered(false)

return Gifts
