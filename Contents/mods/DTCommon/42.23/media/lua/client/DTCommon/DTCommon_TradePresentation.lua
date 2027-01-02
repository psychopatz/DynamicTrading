-- Unified Dynamic Trading client trade presentation.
-- Uses PsychopatzCore.UI.TradeWindow for ALL providers (DTAbstract and
-- DTLive) so there is zero split trade UI.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}

local Presentations = DTCommon.TradePresentations
    or require "DTCommon/DTCommon_TradePresentationRegistry"
local DialogueLines = require "DTCommon/DTCommon_TraderDialogueLines"
local ConvoContext = require "DTCommon/Conversation/DTCommon_TraderConvoContext"

local function buildTradeMeta(branch, feelingSpec, ctx, fallbackAnim)
    local pipe = PsychopatzCore and PsychopatzCore.Performance
        and PsychopatzCore.Performance.Pipeline or nil
    if pipe and type(pipe.BuildMessageMeta) == "function" then
        return pipe.BuildMessageMeta({
            branch = branch,
            portraitAnimation = fallbackAnim,
            feeling = feelingSpec and feelingSpec.feeling,
            feelingIntensity = feelingSpec and feelingSpec.feelingIntensity,
            feelingFamily = feelingSpec and feelingSpec.feelingFamily,
        }, ctx)
    end
    return {
        portraitAnimation = fallbackAnim,
        performance = { branch = branch },
        feeling = feelingSpec and feelingSpec.feeling,
        feelingIntensity = feelingSpec and feelingSpec.feelingIntensity,
        feelingFamily = feelingSpec and feelingSpec.feelingFamily,
    }
end

DTCommon.TradePresentationHelpers = DTCommon.TradePresentationHelpers or {}
local Helpers = DTCommon.TradePresentationHelpers

function Helpers.FormatPriceTags(row)
    local tags = {}
    if type(row) ~= "table" then return tags end
    local tFn = DTCommon.T
    local function tr(key, fb)
        return type(tFn) == "function" and tFn(key, fb) or fb
    end
    if row.wantedMatch == true or row.appetiteTier == "WANTED" then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Wanted", "Wanted")
    elseif row.appetiteTier == "PREFERRED" then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Specialty", "Specialty")
    elseif row.appetiteTier == "RELUCTANT" then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_LowInterest", "Low Interest")
    end
    local flowMult = tonumber(row.itemFlowMultiplier) or 1.0
    if flowMult <= 0.78 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Glut", "Glut")
    elseif flowMult >= 1.25 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Shortage", "Shortage")
    end
    local marketMod = tonumber(row.marketModifier) or 0
    if marketMod >= 0.15 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_HighDemand", "High Demand")
    elseif marketMod <= -0.15 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Surplus", "Surplus")
    end
    local eventMult = tonumber(row.eventPriceMultiplier) or 1.0
    if math.abs(eventMult - 1.0) >= 0.10 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Event", "Event")
    end
    local rf = tonumber(row.recordFactor)
    if rf and rf < 0.95 then
        tags[#tags + 1] = tr("UI_DTCommon_PriceTag_Used", "Used")
    end
    return tags
end

function Helpers.FormatBreakdown(row)
    local tags = Helpers.FormatPriceTags(row)
    if #tags == 0 then return nil end
    return table.concat(tags, " | ")
end

local function findSnapshotRow(snap, side, row)
    if type(snap) ~= "table" or type(row) ~= "table" then return nil end
    local ft = tostring(row.fullType or "")
    if ft == "" then return nil end
    local unit = tonumber(row.unitPrice)
    local list = (side == "sell") and snap.sellRows or snap.items
    if type(list) ~= "table" then return nil end
    local firstTypeMatch = nil
    for i = 1, #list do
        local entry = list[i]
        if type(entry) == "table" and tostring(entry.fullType or "") == ft then
            if unit ~= nil and tonumber(entry.unitPrice) == unit then
                return entry
            end
            if firstTypeMatch == nil then
                firstTypeMatch = entry
            end
        end
    end
    return firstTypeMatch
end

function Helpers.QuoteRowTotal(side, row, quantity, endpoint, fallbackSnapshot)
    local qty = math.max(0, math.floor(tonumber(quantity) or 0))
    if qty <= 0 or type(row) ~= "table" then return 0 end
    local unit = math.max(0, math.floor(tonumber(row.unitPrice) or 0))
    local stockMod = rawget(DTCommon, "TraderStock")
    local snap = (type(endpoint) == "table" and endpoint.snapshot) or fallbackSnapshot
    local metaRow = findSnapshotRow(snap, side, row)
    if stockMod and type(stockMod.EstimateBatchTotalFromSnapshotRow) == "function"
        and metaRow and tonumber(metaRow.quoteBaseUnit)
    then
        return stockMod.EstimateBatchTotalFromSnapshotRow(metaRow, side, qty)
    end
    local pricingCtx = type(snap) == "table" and snap.pricingContext or nil
    if stockMod and type(stockMod.QuoteBatch) == "function" and pricingCtx then
        local op = (side == "sell") and (DTCommon.OP_SELL or "SELL") or (DTCommon.OP_BUY or "BUY")
        local q = stockMod.QuoteBatch(row.fullType, op, qty, nil, pricingCtx)
        if type(q) == "table" and q.ok and tonumber(q.totalPrice) then
            return math.max(0, math.floor(tonumber(q.totalPrice)))
        end
    end
    return qty * unit
end

function Helpers.DecorateRow(side, row, endpoint, fallbackSnapshot)
    if type(row) ~= "table" then return row end
    local snap = (type(endpoint) == "table" and endpoint.snapshot) or fallbackSnapshot
    local metaRow = findSnapshotRow(snap, side, row) or row
    if side == "sell" and metaRow then
        if metaRow.refused == true then
            row.refused = true
            row.refusedReason = metaRow.refusedReason or "Refused"
            row.maxAcceptQty = 0
            row.appetiteTier = "REFUSED"
            return row
        end
        if metaRow.maxAcceptQty ~= nil then
            row.maxAcceptQty = metaRow.maxAcceptQty
        end
        if metaRow.appetiteTier ~= nil then
            row.appetiteTier = metaRow.appetiteTier
        end
    end
    local tags = Helpers.FormatPriceTags(metaRow)
    if #tags > 0 then
        row.priceTagText = table.concat(tags, ", ")
        row.priceTooltip = Helpers.FormatBreakdown(metaRow)
    end
    return row
end

local function tradeWindowAPI()
    local core = PsychopatzCore
    local ui = core and core.UI
    if ui and ui.TradeWindow then return ui.TradeWindow end
    local mod = PC_Util.optionalRequire("PsychopatzCore/UI/Trading/PC_TradeWindow")
    if type(mod) == "table" then return mod end
    return nil
end

local function activeFor(traderID)
    local api = tradeWindowAPI()
    local window = api and api.instance or nil
    return window
        and window.tradeMode
        and window.transferEndpoint
        and tostring(window.transferEndpoint.id or "") == tostring(traderID or "")
        and window or nil
end

local function resolvePublicTitle(traderID, snapshot, options)
    options = type(options) == "table" and options or {}
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    if pres and type(pres.ResolvePublicName) == "function" then
        local service = DTCommon and DTCommon.TraderService or nil
        local record = service and type(service.GetRecord) == "function"
            and service.GetRecord(tostring(traderID or "")) or nil
        local ca = type(record) == "table" and record.ca or nil
        local actorID = options.actorID
            or (snapshot and (snapshot.leaderActorID or snapshot.actorID or snapshot.physicalNpcID or snapshot.leaderNPCID))
            or (ca and ca.actorID)
            or (record and record.l)
            or nil
        local archLabel = snapshot and snapshot.archetypeLabel or nil
        local ok, name = pcall(pres.ResolvePublicName, traderID, actorID, record, {
            fallback = "Stranger",
            includeRole = true,
            archetypeLabel = archLabel,
            provider = options.provider or (ca and ca.provider) or nil,
        })
        if ok and name and tostring(name) ~= "" then
            return tostring(name)
        end
    end
    return tostring(snapshot and (snapshot.publicName or snapshot.roleLabel) or "Stranger")
end

Presentations.Register("DTCommon", {
    priority = 100,
    canHandle = function(context)
        local api = tradeWindowAPI()
        return context
            and context.pending
            and context.pending.mode == "trade"
            and api ~= nil
            and type(api.Open) == "function"
    end,
    open = function(context)
        local api = tradeWindowAPI()
        if not api or type(api.Open) ~= "function" then
            return false, "core_trade_window_unavailable"
        end
        local traderID = tostring(context.traderID or "")
        local snapshot = context.snapshot
        local pending = context.pending or {}
        local client = context.client
        local npcID = pending.npcID
            or (snapshot and (snapshot.physicalNpcID or snapshot.leaderNPCID))
        local titleName = resolvePublicTitle(traderID, snapshot, {
            actorID = pending.actorID,
            provider = pending.provider,
        })
        local function quoteRowTotal(side, row, quantity, endpoint)
            return Helpers.QuoteRowTotal(side, row, quantity, endpoint, snapshot)
        end

        local function decorateRow(side, row, endpoint)
            return Helpers.DecorateRow(side, row, endpoint, snapshot)
        end

        local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
        local convoView = convo and convo.instance or nil
        local convoHost = (convoView and convoView.host)
            or (convo and type(convo.GetActiveHost) == "function"
                and (convo.GetActiveHost(pending.actorID or npcID) or convo.GetActiveHost()))
            or nil
        local portraitSpec = convoView and convoView.spec and convoView.spec.portrait or nil
        local character = convoView and convoView.spec and convoView.spec.character or nil
        if not portraitSpec then
            local swClient = PsychopatzCore and PsychopatzCore.SurvivorWorldClient or nil
            local actorRef = pending.actorID or npcID
            if swClient and actorRef and type(swClient.GetActor) == "function"
                and type(swClient.GetPortraitSpec) == "function"
            then
                local okA, proj = pcall(swClient.GetActor, actorRef)
                if okA and type(proj) == "table" then
                    local okP, spec = pcall(swClient.GetPortraitSpec, proj)
                    if okP and type(spec) == "table" then portraitSpec = spec end
                end
            end
        end

        local haggleHandler = {
            submitOffer = function(win, offer)
                local host = win and win.conversationHost or convoHost
                local session = host and host.session or nil
                local pct = math.floor((tonumber(offer and offer.requestedDiscount) or 0.10) * 100 + 0.5)
                local playerLine
                if (tonumber(offer and offer.netTotal) or 0) > 0 then
                    playerLine = string.format("How about %d percent off on this deal?", pct)
                elseif (tonumber(offer and offer.netTotal) or 0) < 0 then
                    playerLine = string.format("Can you bump my payout by %d percent on this lot?", pct)
                else
                    playerLine = string.format("Throw in a little extra (%d percent) and we call it even?", pct)
                end
                if session and type(session.append) == "function" then
                    session:append("player", { text = playerLine, fallback = playerLine })
                end
                local haggleSvc = rawget(DTCommon, "Haggle")
                if not haggleSvc then
                    local loadedH = require "DTCommon/DTCommon_HaggleService"
                    if type(loadedH) == "table" then haggleSvc = loadedH end
                end
                local lev = (haggleSvc and type(haggleSvc.CollectBasketLeverage) == "function")
                    and haggleSvc.CollectBasketLeverage(win) or {}
                local payload = {
                    requestedDiscount = offer and offer.requestedDiscount or 0.10,
                    buyTotal = offer and offer.buyTotal or 0,
                    sellTotal = offer and offer.sellTotal or 0,
                    netTotal = offer and offer.netTotal or 0,
                    grossTotal = offer and offer.grossTotal or 0,
                    wantedSellCount = lev.wantedSellCount or 0,
                    specialtySellCount = lev.specialtySellCount or 0,
                    wantedItemName = lev.wantedItemName,
                    marketPressure = lev.marketPressure,
                }
                return client.SubmitHaggleOffer(traderID, payload)
            end,
            acceptCounter = function(win, counterPct)
                local host = win and win.conversationHost or convoHost
                local session = host and host.session or nil
                local pct = math.floor((tonumber(counterPct) or 0) * 100 + 0.5)
                local playerLine = string.format("Fair enough - I'll take %d percent.", pct)
                if session and type(session.append) == "function" then
                    session:append("player", { text = playerLine, fallback = playerLine })
                end
                return client.AcceptHaggleCounter(traderID)
            end,
        }

        local subtitleLabel = snapshot and snapshot.archetypeLabel or nil
        local needsLiq = (snapshot and snapshot.needsLiquidity == true)
            or (snapshot and type(snapshot.caravanWealth) == "table" and snapshot.caravanWealth.needsLiquidity == true)
        if snapshot and (snapshot.wealthBandLabel or needsLiq) then
            local parts = {}
            if subtitleLabel and subtitleLabel ~= "" then parts[#parts + 1] = tostring(subtitleLabel) end
            if snapshot.wealthBandLabel then
                parts[#parts + 1] = "Wealth: " .. tostring(snapshot.wealthBandLabel)
            end
            if snapshot.crewSummary and snapshot.crewSummary ~= "" then
                parts[#parts + 1] = "Crew (" .. tostring(snapshot.crewCount or 1) .. "): " .. tostring(snapshot.crewSummary)
            end
            if needsLiq then
                parts[#parts + 1] = "Light on cash - open to barter"
            end
            subtitleLabel = table.concat(parts, " | ")
        end
        local window = api.Open(traderID, snapshot, {
            npcID = npcID,
            titleName = titleName,
            titleResolver = resolvePublicTitle,
            archetypeLabel = subtitleLabel,
            wealthBandLabel = snapshot and snapshot.wealthBandLabel or nil,
            crewCount = snapshot and snapshot.crewCount or nil,
            crewSummary = snapshot and snapshot.crewSummary or nil,
            portraitSpec = portraitSpec,
            character = character,
            conversationHost = convoHost,
            haggle = haggleHandler,
            haggleState = snapshot and snapshot.haggle or nil,
            quoteRowTotal = quoteRowTotal,
            decorateRow = decorateRow,
            requestSnapshot = function()
                return client.RequestSnapshot(traderID, {
                    accessMode = pending.accessMode,
                    npcID = pending.npcID,
                    actorID = pending.actorID,
                    provider = pending.provider,
                })
            end,
            allowShortfallGift = true,
            commit = function(win, buyRows, sellRows, commitOpts)
                local targetWin = win or activeFor(traderID)
                if type(targetWin) == "table" then
                    targetWin._lastTradeRequest = {
                        buyRows = buyRows,
                        sellRows = sellRows,
                        buyTotal = commitOpts and commitOpts.buyTotal or nil,
                        sellTotal = commitOpts and commitOpts.sellTotal or nil,
                        giftedShortfall = commitOpts and commitOpts.acceptShortfallAsGift and commitOpts.shortfall or 0,
                        traderCash = snapshot and snapshot.budget or 0,
                    }
                end
                return client.SubmitTradeBasket(traderID, buyRows, sellRows, commitOpts)
            end,
            onClose = function(tradeStats, closeOpts)
                if type(closeOpts) == "table" and closeOpts.suppressResume == true then
                    return
                end
                local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
                if convo and type(convo.Resume) == "function" and convo.instance then
                    convo.Resume()
                    local view = convo.instance
                    local session = view and view.session or nil
                    if session then
                        local ctx = view.spec and view.spec.context or nil
                        local rel = ctx and ctx.relationship or nil
                        local trades = type(tradeStats) == "table" and (tonumber(tradeStats.trades) or 0) or 0
                        if trades == 0 and type(DialogueLines.FormatTradeBeat) == "function" then
                            local beat = DialogueLines.FormatTradeBeat({}, { walkAway = true }, rel, { traderID = traderID })
                            if beat and beat.playerLine and type(session.append) == "function" then
                                session:append("player", { text = beat.playerLine, fallback = beat.playerLine })
                            end
                            if beat and beat.npcLine then
                                local meta = {
                                    portraitAnimation = "shrug",
                                    performance = { branch = "TRADE_WALKAWAY" },
                                }
                                if type(session.queueMessage) == "function" then
                                    session:queueMessage("npc", { text = beat.npcLine, fallback = beat.npcLine }, meta)
                                elseif type(session.append) == "function" then
                                    session:append("npc", { text = beat.npcLine, fallback = beat.npcLine }, meta)
                                end
                            end
                        elseif not (type(tradeStats) == "table" and tradeStats._spokeLastBeat == true) then
                            local line = (type(tradeStats) == "table" and type(tradeStats.lastGiftThankYouLine) == "string"
                                and tradeStats.lastGiftThankYouLine ~= "" and tradeStats.lastGiftThankYouLine)
                                or DialogueLines.PostTradeReaction(
                                    rel,
                                    tradeStats,
                                    tostring(traderID) .. ":" .. tostring(trades)
                                )
                            if line and line ~= "" then
                                local gifted = type(tradeStats) == "table" and (tonumber(tradeStats.giftedShortfall) or 0) > 0
                                local dealFeeling = gifted
                                    and { feeling = "grateful", feelingIntensity = "moderate", feelingFamily = "positive" }
                                    or { feeling = "happy", feelingIntensity = "moderate", feelingFamily = "positive" }
                                ConvoContext.ApplyTraderFeeling(view, dealFeeling)
                                local meta = buildTradeMeta(
                                    gifted and "TRADE_GIFT" or "TRADE_DEAL",
                                    dealFeeling,
                                    ctx,
                                    gifted and "thankyou" or "thumbsup"
                                )
                                if type(session.queueMessage) == "function" then
                                    session:queueMessage("npc", { text = line, fallback = line }, meta)
                                elseif type(session.append) == "function" then
                                    session:append("npc", { text = line, fallback = line }, meta)
                                end
                            end
                        end
                    end
                end
            end,
        })
        return window ~= nil,
            window and "core_trade_window_opened" or "core_trade_window_failed"
    end,
    updateSnapshot = function(context)
        local window = activeFor(context and context.traderID)
        if not window or not window.transferEndpoint
            or type(window.transferEndpoint.setSnapshot) ~= "function"
        then
            return false
        end
        window.transferEndpoint:setSnapshot(context.snapshot)
        if type(window.refreshInventory) == "function" then
            window:refreshInventory(true)
        end
        return true
    end,
    handleResult = function(context)
        local api = tradeWindowAPI()
        local window = activeFor(context and context.traderID)
        if not window or not api or type(api.OnTradeResult) ~= "function" then
            return false
        end
        -- Emit two-sided spoken trade exchange (or natural refusal) into the
        -- live PsychopatzCore.Conversation session so there is zero silent magic.
        local convo = PsychopatzCore and PsychopatzCore.Conversation or nil
        local view = convo and convo.instance or nil
        local session = view and view.session or nil
        if session and type(DialogueLines.FormatTradeBeat) == "function" and type(context.result) == "table" then
            local ctx = view.spec and view.spec.context or nil
            local rel = ctx and ctx.relationship or nil
            local beat = DialogueLines.FormatTradeBeat(window._lastTradeRequest or {}, context.result, rel, {
                traderID = context.traderID,
                archetypeID = ctx and ctx.archetypeID or nil,
            })
            if beat then
                if beat.playerLine and type(session.append) == "function" then
                    session:append("player", { text = beat.playerLine, fallback = beat.playerLine })
                end
                if beat.npcLine then
                    local okDeal = context.result.accepted == true
                    local gifted = (tonumber(context.result.giftedShortfall) or 0) > 0
                    local dealFeeling = okDeal
                        and (gifted
                            and { feeling = "grateful", feelingIntensity = "moderate", feelingFamily = "positive" }
                            or { feeling = "happy", feelingIntensity = "moderate", feelingFamily = "positive" })
                        or { feeling = "annoyed", feelingIntensity = "moderate", feelingFamily = "aversive" }
                    ConvoContext.ApplyTraderFeeling(view, dealFeeling)
                    local meta = buildTradeMeta(
                        okDeal and (gifted and "TRADE_GIFT" or "TRADE_DEAL") or "TRADE_REJECT",
                        dealFeeling,
                        ctx,
                        okDeal and (gifted and "thankyou" or "thumbsup") or "thumbsdown"
                    )
                    if type(session.queueMessage) == "function" then
                        session:queueMessage("npc", { text = beat.npcLine, fallback = beat.npcLine }, meta)
                    elseif type(session.append) == "function" then
                        session:append("npc", { text = beat.npcLine, fallback = beat.npcLine }, meta)
                    end
                end
                if type(window.tradeStats) == "table" then
                    window.tradeStats._spokeLastBeat = true
                end
            end
            local rv = type(context.result.rendezvous) == "table" and context.result.rendezvous or nil
            if rv and (rv.status == "generous" or rv.status == "fulfilled" or rv.status == "partial")
                and type(DialogueLines.RendezvousProgress) == "function"
            then
                local rvLine = DialogueLines.RendezvousProgress(rv, rel, tostring(context.traderID) .. ":" .. tostring(rv.status))
                if type(rvLine) == "string" and rvLine ~= "" then
                    if type(session.queueMessage) == "function" then
                        session:queueMessage("npc", { text = rvLine, fallback = rvLine })
                    elseif type(session.append) == "function" then
                        session:append("npc", { text = rvLine, fallback = rvLine })
                    end
                end
            end
        end
        return api.OnTradeResult(context.result)
    end,
})

return DTCommon.TradePresentations
