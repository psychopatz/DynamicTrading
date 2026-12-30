-- Living-world social commerce primitives for DynamicTrading (RAM-only, 0 ModData save bytes):
--   1. Named live trader referrals & vouch redemption ("Zoe sent me" -> +5 approval once).
--   2. Ad-special response discount tracking (replying to live radio ad -> +10 haggle leverage).
--   3. Player Want Ads on RadioOS (broadcast wanted item -> matching caravan rings back via RadioIncomingCall).
-- Full SP + MP + DT_STANDALONE + DT_EXPANDED parity; Kahlua2-safe Lua 5.1; <= 320 LOC.

DTCommon = DTCommon or {}
DTCommon.TraderSocialCommerce = DTCommon.TraderSocialCommerce or {}

local M = DTCommon.TraderSocialCommerce

M.VOUCH_APPROVAL_BONUS = 5
M.AD_SPECIAL_TTL_HOURS = 2.5
M.AD_SPECIAL_LEVERAGE_BONUS = 10

M._vouches = M._vouches or {}
M._redeemedVouches = M._redeemedVouches or {}
M._adResponses = M._adResponses or {}

local function worldAgeHours(override)
    if tonumber(override) ~= nil then return math.max(0, tonumber(override)) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return math.max(0, tonumber(sig.GetWorldAgeHours()) or 0)
    end
    local gt = type(getGameTime) == "function" and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) then return math.max(0, tonumber(h)) end
    end
    return 0
end

local function allTraderRecords()
    local out = {}
    local storage = DTCommon and DTCommon.Storage or nil
    if storage and type(storage.ListTraders) == "function" then
        local ok, list = pcall(storage.ListTraders)
        if ok and type(list) == "table" and #list > 0 then return list end
    end
    if storage and type(storage.GetData) == "function" then
        local ok, data = pcall(storage.GetData)
        local map = ok and type(data) == "table" and (data.t or data.traders or data) or nil
        if type(map) == "table" then
            for tid, rec in pairs(map) do
                if type(rec) == "table" and (rec.id or rec.n or rec.name or rec.sp or rec.ca) then
                    if not rec.id then rec.id = tostring(tid) end
                    out[#out + 1] = rec
                end
            end
        end
    end
    return out
end

local function traderDisplayName(rec)
    if type(rec) ~= "table" then return "" end
    local n = rec.n or rec.name or (rec.ca and rec.ca.name) or nil
    if type(n) == "string" and n ~= "" then return n end
    local ctxMod = DTCommon and DTCommon.TraderConvoContext or nil
    if ctxMod and type(ctxMod.ResolveActorReference) == "function" and rec.ca and rec.ca.actorID then
        local actor = ctxMod.ResolveActorReference(rec.ca.actorID)
        if type(actor) == "table" and type(actor.name) == "string" and actor.name ~= "" then
            return actor.name
        end
    end
    return ""
end

local function rowFullType(row)
    if type(row) ~= "table" then return nil end
    if type(row.fullType) == "string" and row.fullType ~= "" then return row.fullType end
    local invMod = PsychopatzCore and PsychopatzCore.Inventory or nil
    if tonumber(row[1]) and invMod and type(invMod.getItemFullType) == "function" then
        return invMod.getItemFullType(row[1])
    end
    return nil
end

local function isActiveTrader(rec)
    if type(rec) ~= "table" then return false end
    local st = tostring(rec.s or DTCommon.STATUS_READY or "READY")
    if st == tostring(DTCommon.STATUS_RETIRED or "RETIRED") then return false end
    local ca = type(rec.ca) == "table" and rec.ca or {}
    return tostring(ca.lifecycleState or "") ~= "retired" and ca.fedUp ~= true
end

local function formatFreq(rec)
    local khz = tonumber(rec and (rec.fr or rec.freqKhz or (rec.ca and rec.ca.freqKhz))) or nil
    if not khz or khz <= 0 then return nil end
    return khz >= 10000 and string.format("%.1f MHz", khz / 1000.0) or string.format("%.1f MHz", khz)
end

local function placeLabelFor(rec)
    local ca = type(rec) == "table" and type(rec.ca) == "table" and rec.ca or {}
    local sid = ca.currentSettlementID or ca.homeSettlementID or ca.lastSettlementID
    local dir = rawget(DTCommon, "SettlementDirectory")
    if sid and dir and type(dir.Get) == "function" then
        local e = dir.Get(sid)
        if type(e) == "table" and type(e.name) == "string" and e.name ~= "" then return e.name end
    end
    return nil
end

function M.ResetForTests()
    M._vouches, M._redeemedVouches, M._adResponses = {}, {}, {}
end

function M.RecordVouch(referrerID, referrerName, targetTraderID, playerKey)
    local pKey = tostring(playerKey or "player:local")
    local tgt = tostring(targetTraderID or "")
    local refName = tostring(referrerName or "")
    if tgt == "" or refName == "" then return nil end
    local key = pKey .. "|" .. tgt .. "|" .. string.lower(refName)
    M._vouches[key] = {
        referrerID = tostring(referrerID or ""), referrerName = refName,
        targetTraderID = tgt, playerKey = pKey, atHours = worldAgeHours(),
    }
    return M._vouches[key]
end

function M.FindLiveTraderReferral(categoryName, tagName, excludeTraderID, excludeArchID, ctx)
    ctx = type(ctx) == "table" and ctx or {}
    local rel = type(ctx.relationship) == "table" and ctx.relationship or {}
    local approval = tonumber(ctx.approval or rel.approval) or 0
    local bond = tostring(ctx.bondClass or "")
    if approval < 10 and bond ~= "friend" and bond ~= "family" and bond ~= "lover" then return nil end

    local archReg = rawget(DTCommon, "TraderArchetypes")
    local storage = DTCommon and DTCommon.Storage or nil
    local gw = rawget(DTCommon, "MarketSenseGateway")
    local best = nil
    for _, rec in ipairs(allTraderRecords()) do
        local rid = tostring(rec.id or "")
        local rName = traderDisplayName(rec)
        if rid ~= "" and rid ~= tostring(excludeTraderID or "") and rName ~= "" and isActiveTrader(rec) then
            local score = 0
            if storage and type(storage.LoadInventory) == "function" and gw and type(gw.Get) == "function" then
                local okS, store = pcall(storage.LoadInventory, rec)
                if okS and type(store) == "table" and type(store.iterate) == "function" then
                    local it = store:iterate()
                    local row = it()
                    while row do
                        local ft = rowFullType(row)
                        local fact = ft and gw.Get(ft) or nil
                        if type(fact) == "table" and categoryName and tostring(fact.category or "") == tostring(categoryName) then
                            score = 80; break
                        end
                        row = it()
                    end
                end
            end
            if score == 0 and archReg and type(archReg.Get) == "function" and rec.sp then
                local arch = archReg.Get(rec.sp)
                for _, c in ipairs((arch and arch.stockPolicy and arch.stockPolicy.categories) or {}) do
                    if categoryName and tostring(c) == tostring(categoryName) then score = 55; break end
                end
            end
            if score > 0 and (not best or score > best.score) then
                best = { score = score, traderID = rid, name = rName, freqLabel = formatFreq(rec), locationLabel = placeLabelFor(rec) }
            end
        end
    end
    if not best then return nil end

    local refName = tostring(ctx.speakerName or ctx.traderName or (ctx.actor and ctx.actor.name) or "")
    if refName == "" and excludeTraderID then
        local ctxMod = DTCommon and DTCommon.TraderConvoContext or nil
        local selfRec = ctxMod and type(ctxMod.RecordFor) == "function" and ctxMod.RecordFor(excludeTraderID) or nil
        refName = traderDisplayName(selfRec)
    end
    if refName ~= "" then M.RecordVouch(excludeTraderID, refName, best.traderID, ctx.playerKey) end
    local locPart = best.locationLabel and (" near " .. best.locationLabel) or " on the highway"
    local freqPart = best.freqLabel and (" - try " .. best.freqLabel) or ""
    local vouchPart = ""
    if refName ~= "" then
        vouchPart = (freqPart ~= "") and (" and tell them " .. refName .. " sent you")
            or (" - tell them " .. refName .. " sent you")
    end
    return string.format("%s was hauling that%s%s%s.", best.name, locPart, freqPart, vouchPart), best
end

function M.RedeemReferralVouch(targetTraderID, rawText, context)
    context = type(context) == "table" and context or {}
    local pKey = tostring(context.playerKey or "player:local")
    local tgt = tostring(targetTraderID or "")
    local low = string.lower(tostring(rawText or ""))
    local mentioned = string.match(low, "([%a][%a%s%-']*)%s+sent%s+me")
        or string.match(low, "referred%s+by%s+([%a][%a%s%-']*)")
        or string.match(low, "([%a][%a%s%-']*)%s+told%s+me%s+to")
        or string.match(low, "([%a][%a%s%-']*)%s+vouched%s+for%s+me")
    if mentioned then
        mentioned = mentioned:gsub("^%s+", ""):gsub("%s+$", ""):gsub("^tell%s+you%s+", ""):gsub("^hey%s+", "")
    end

    local matchedVouch = nil
    for _, v in pairs(M._vouches) do
        if v.playerKey == pKey and (tgt == "" or v.targetTraderID == tgt) then
            local rn = string.lower(v.referrerName)
            local first = string.match(rn, "^(%S+)") or rn
            if not mentioned or string.find(mentioned, first, 1, true) or string.find(rn, mentioned, 1, true) then
                matchedVouch = v; break
            end
        end
    end

    local matchedName = matchedVouch and matchedVouch.referrerName or nil
    if not matchedName and mentioned and #mentioned >= 3 then
        for _, rec in ipairs(allTraderRecords()) do
            local rName = traderDisplayName(rec)
            local rLow = string.lower(rName)
            local rFirst = string.match(rLow, "^(%S+)") or rLow
            if rName ~= "" and tostring(rec.id or "") ~= tgt
                and (rLow == mentioned or rFirst == mentioned or string.find(mentioned, rFirst, 1, true))
            then
                matchedName = rName; break
            end
        end
    end
    if not matchedName then
        return { text = "Don't think I know who that is, though if you trade square with me we'll get along fine.", branch = "REFERRAL_VOUCH_UNKNOWN", appliedBonus = 0 }
    end

    local redeemKey = pKey .. "|" .. tgt .. "|" .. string.lower(matchedName)
    if M._redeemedVouches[redeemKey] then
        return { text = "Yeah, I remember you came by on " .. matchedName .. "'s word - always glad to deal with a friend of theirs.", branch = "REFERRAL_VOUCH_ALREADY_USED", appliedBonus = 0, referrerName = matchedName }
    end
    M._redeemedVouches[redeemKey] = true

    local bonus = matchedVouch and M.VOUCH_APPROVAL_BONUS or 3
    if type(context.relationship) == "table" then
        context.relationship.approval = math.min(100, (tonumber(context.relationship.approval) or 0) + bonus)
    end
    local relMod = PsychopatzCore and PsychopatzCore.Relationships or nil
    if relMod and type(relMod.AdjustApproval) == "function" and context.actorID then
        pcall(relMod.AdjustApproval, context.actorID, pKey, bonus, "trader_referral_vouch")
    end
    return {
        text = string.format("Oh, %s sent you? Good folks - appreciate the word, I'll treat you right on this haul.", matchedName),
        branch = "REFERRAL_VOUCH_ACCEPTED", appliedBonus = bonus, referrerName = matchedName,
    }
end

function M.RecordAdResponse(traderID, playerKey, featuredItems, nowHours)
    local tid = tostring(traderID or "")
    if tid == "" then return nil end
    local key = tostring(playerKey or "player:local") .. "|" .. tid
    M._adResponses[key] = {
        traderID = tid, playerKey = tostring(playerKey or "player:local"),
        featuredItems = type(featuredItems) == "table" and featuredItems or {},
        expiresAtHours = worldAgeHours(nowHours) + M.AD_SPECIAL_TTL_HOURS,
        leverageBonus = M.AD_SPECIAL_LEVERAGE_BONUS,
    }
    return M._adResponses[key]
end

function M.GetAdSpecialBonus(traderID, playerKey, nowHours)
    local key = tostring(playerKey or "player:local") .. "|" .. tostring(traderID or "")
    local entry = M._adResponses[key]
    if not entry then return 0, nil end
    if worldAgeHours(nowHours) > (tonumber(entry.expiresAtHours) or 0) then
        M._adResponses[key] = nil
        return 0, nil
    end
    return tonumber(entry.leverageBonus) or M.AD_SPECIAL_LEVERAGE_BONUS, entry
end

function M.PostPlayerWantAd(playerKey, rawQuery, offerPrice, options)
    options = type(options) == "table" and options or {}
    local pKey = tostring(playerKey or "player:local")
    local now = worldAgeHours(options.nowHours)
    local okM, Match = pcall(require, "DTCommon/Conversation/DTCommon_TraderConvoStockQA_Match")
    local subject, words, parsedNum = nil, {}, nil
    if okM and type(Match) == "table" and type(Match.ExtractSubject) == "function" then
        subject, words, parsedNum = Match.ExtractSubject(rawQuery)
    end
    local cleanQuery = (subject and subject ~= "") and subject or tostring(rawQuery or "supplies")
    local offer = tonumber(offerPrice) or tonumber(string.match(tostring(rawQuery or ""), "%$(%d+)")) or parsedNum
    local slot = (okM and type(Match.ResolveCommerceSlot) == "function") and Match.ResolveCommerceSlot(words, rawQuery) or nil
    local gw = rawget(DTCommon, "MarketSenseGateway")

    local Ephemeral = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals
        or (pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals") and PsychopatzCore.RadioEphemeralSignals)
    local sigId = "dt:want_ad:" .. pKey .. ":" .. tostring(math.floor(now * 10))
    local summary = offer and string.format("WANTED: %s (paying ~$%d)", cleanQuery, offer) or ("WANTED: " .. cleanQuery)
    if Ephemeral and type(Ephemeral.Publish) == "function" then
        Ephemeral.Publish({
            id = sigId, ownerModID = "DynamicTrading", category = "player_want_ad",
            kind = "dt.player_want_ad", title = "Survivor Want Ad", summary = summary,
            lines = { summary }, global = true, ttlHours = 3.0, priority = 45,
            payload = { query = cleanQuery, offerPrice = offer, playerKey = pKey },
        }, now)
    end

    local storage = DTCommon and DTCommon.Storage or nil
    local matchedTrader, matchedItem = nil, nil
    for _, rec in ipairs(allTraderRecords()) do
        if isActiveTrader(rec) and storage and type(storage.LoadInventory) == "function" then
            local okS, store = pcall(storage.LoadInventory, rec)
            if okS and type(store) == "table" and type(store.iterate) == "function" then
                local it = store:iterate()
                local row = it()
                while row do
                    local ft = rowFullType(row)
                    if ft then
                        local fact = gw and type(gw.Get) == "function" and gw.Get(ft) or nil
                        local disp = (gw and type(gw.GetDisplayName) == "function" and gw.GetDisplayName(ft)) or ft
                        local hit = (slot and fact and okM and Match.MatchesFilter(fact, slot, ft, disp))
                            or (#words > 0 and okM and Match.MatchesSubjectWords(words, ft, disp, fact))
                        if hit then
                            matchedTrader = rec
                            matchedItem = { fullType = ft, displayName = okM and Match.HumanizeItemName(disp, ft) or disp }
                            break
                        end
                    end
                    row = it()
                end
            end
        end
        if matchedTrader then break end
    end

    local dispatchedCall = nil
    if matchedTrader and matchedItem then
        local tName = traderDisplayName(matchedTrader)
        if tName == "" then tName = "Caravan Trader" end
        local callSpec = {
            callType = "dt.want_ad_reply", ownerModID = "DynamicTrading",
            traderID = tostring(matchedTrader.id),
            actorID = tostring((matchedTrader.ca and matchedTrader.ca.actorID) or matchedTrader.id),
            callerName = tName, title = "Want Ad Reply: " .. tName,
            summary = "Got " .. matchedItem.displayName .. " matching your broadcast",
            payload = { traderID = tostring(matchedTrader.id), fullType = matchedItem.fullType, displayName = matchedItem.displayName, offerPrice = offer, query = cleanQuery },
        }
        local Incoming = PsychopatzCore and PsychopatzCore.RadioIncomingCall or nil
        if Incoming and type(Incoming.DispatchToPlayer) == "function" then
            pcall(Incoming.DispatchToPlayer, pKey, callSpec)
        end
        dispatchedCall = callSpec
    end
    return {
        signalId = sigId, summary = summary, query = cleanQuery, offerPrice = offer,
        matchedTraderID = matchedTrader and tostring(matchedTrader.id) or nil,
        matchedTraderName = matchedTrader and traderDisplayName(matchedTrader) or nil,
        matchedItem = matchedItem, dispatchedCall = dispatchedCall,
    }
end

return M
