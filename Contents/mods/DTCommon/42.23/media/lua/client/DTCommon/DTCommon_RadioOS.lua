-- Unified DynamicTrading Radio OS App, SignalProvider & ContactProvider.
--
-- Single source of truth for BOTH DTAbstract and DTLive (live + abstract,
-- READY + AWAY + EN ROUTE + WAITING). Registers ONE Core ActorChannelSource
-- (`dynamictrading:traders`) via PsychopatzCore.RadioOS.RegisterActorChannelSource
-- and routes all hails straight through PsychopatzCore.ActorInteraction.
-- Zero split contact providers, zero hardcoded provider forks.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table"
    or type(OS.RegisterApp) ~= "function"
then
    return nil
end

pcall(require, "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge")

DTCommon = DTCommon or {}
DTCommon.RadioOS = DTCommon.RadioOS or {}

local APP_ID = "dynamictrading:traders"
local SOURCE_ID = "dynamictrading:traders"
local TALK_ACTION_ID = "dynamictrading:talk"
local TRADE_ACTION_ID = "dynamictrading:trade"
local MAX_ROWS = 64
local VISIBLE_ROWS = 5
local PAGE_SIZE = 12
local MAX_PROVIDER_PAGES = math.ceil(MAX_ROWS / PAGE_SIZE) + 1
local PHYSICAL_NEARBY_RADIUS_SQ = 36

local coreLoaded, CoreClient = pcall(require,
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
if not coreLoaded or type(CoreClient) ~= "table" then
    CoreClient = nil
end

local function T(key, fallback)
    if DTCommon.T then return DTCommon.T(key, fallback) end
    return fallback or key
end

local function sortList(list, cmp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(list, cmp)
    else
        table.sort(list, cmp)
    end
end

local function _sortTraderRow(left, right)
    local leftTitle = string.lower(tostring(left.title or left.id))
    local rightTitle = string.lower(tostring(right.title or right.id))
    if leftTitle == rightTitle then
        return tostring(left.providerID) .. ":" .. tostring(left.id)
            < tostring(right.providerID) .. ":" .. tostring(right.id)
    end
    return leftTitle < rightTitle
end

function DTCommon.RadioOS.GetFrequencyKhz(traderID)
    local bridge = OS and OS.ActorBridge or nil
    if bridge and type(bridge.GetFrequencyKhz) == "function" then
        return bridge.GetFrequencyKhz(SOURCE_ID, tostring(traderID or ""))
    end
    return nil
end

local function traderSignalSummary(context, traderID)
    local freqKhz = DTCommon.RadioOS.GetFrequencyKhz(traderID)
    if not freqKhz then return nil end
    local signals = OS and OS.Signals
    if not signals or type(signals.EvaluateFrequency) ~= "function" then
        return { freqKhz = freqKhz }
    end
    local ok, ev = pcall(signals.EvaluateFrequency, context, freqKhz)
    local sig = ok and ev and ev.signal or nil
    if not sig then return { freqKhz = freqKhz } end
    local condRatio = context and tonumber(context.conditionRatio) or nil
    return {
        freqKhz = freqKhz,
        bars = sig.bars,
        bearing = sig.bearing,
        distBand = sig.distBand,
        quality = signals.QualityLabel and signals.QualityLabel(sig.bars, condRatio) or nil,
    }
end

local function traderRouteStatus(traderID)
    local service = DTCommon and DTCommon.TraderService or nil
    local rec = service and type(service.GetRecord) == "function"
        and service.GetRecord(tostring(traderID or "")) or nil
    if type(rec) ~= "table" then return nil end
    local ca = type(rec.ca) == "table" and rec.ca or nil
    local route = ca and ca.route or nil
    if type(route) == "table" then
        if route.waiting == true then return "WAITING" end
        if route.target or route.destination or route.active == true then
            return "EN ROUTE"
        end
    end
    if ca and tostring(ca.lifecycleState or "") == "waiting" then
        return "WAITING"
    end
    if ca and tostring(ca.lifecycleState or "") == "traveling" then
        return "EN ROUTE"
    end
    if tostring(rec.s or "") == tostring(DTCommon.STATUS_AWAY or "AWAY") then
        return "AWAY"
    end
    return nil
end

function DTCommon.RadioOS.BuildMarketAlertSummary(settlementID, record)
    local pres = rawget(DTCommon, "MarketEventPresentation")
    local wanted = rawget(DTCommon, "WantedOrders")
    local lines = {}
    if pres and type(pres.Summary) == "function" then
        local summary = pres.Summary(settlementID, record)
        if summary and type(summary.events) == "table" then
            for i = 1, math.min(2, #summary.events) do
                local ev = summary.events[i]
                if ev and ev.displayHeadline then
                    lines[#lines + 1] = ev.displayHeadline
                end
            end
        end
    end
    if wanted and type(wanted.GenerateForSettlement) == "function" then
        local orders = wanted.GenerateForSettlement(settlementID)
        local wText = wanted.FormatSummary(orders)
        if wText then
            lines[#lines + 1] = "WANTED: " .. wText
        end
    end
    return lines
end

function DTCommon.RadioOS.GetSignalInfo(context, traderID)
    return traderSignalSummary(context, traderID)
end

function DTCommon.RadioOS.TuneToTrader(window, traderID)
    local freqKhz = DTCommon.RadioOS.GetFrequencyKhz(traderID)
    if not window or not freqKhz or type(window.tuneToFrequency) ~= "function" then
        return false
    end
    local tuned = window:tuneToFrequency(freqKhz, string.format("TUNED %.1f", freqKhz / 1000))
    if tuned and type(window.setPage) == "function" then
        window:setPage("home")
    end
    return tuned
end

local function isTraderProvider(provider)
    return provider and string.sub(tostring(provider.id or ""), 1, 15)
        == "dynamictrading:"
end

local function rowKey(row)
    return tostring(row and row.providerID or "") .. ":"
        .. tostring(row and row.id or "")
end

local function refresh(window, context)
    local state = window.customState
    local previous = state.traderRows
        and state.traderRows[state.traderIndex or 1] or nil
    local previousKey = previous and rowKey(previous) or nil
    local rows = {}
    local seen = {}
    for _, provider in ipairs(OS.ListContactProviders(context)) do
        if isTraderProvider(provider) then
            local offset = 0
            for _ = 1, MAX_PROVIDER_PAGES do
                if #rows >= MAX_ROWS then break end
                local ok, page = OS.ListContacts(provider.id, context, {
                    offset = offset,
                    limit = PAGE_SIZE,
                    sort = "title",
                })
                if not ok or not page then break end
                local entries = page.contacts or {}
                for _, entry in ipairs(entries) do
                    if #rows >= MAX_ROWS then break end
                    local key = rowKey(entry)
                    if not seen[key] then
                        seen[key] = true
                        rows[#rows + 1] = entry
                    end
                end
                local nextOffset = tonumber(page.nextOffset)
                if #entries == 0 or not nextOffset or nextOffset <= offset then
                    break
                end
                offset = math.floor(nextOffset)
            end
        end
        if #rows >= MAX_ROWS then break end
    end
    sortList(rows, _sortTraderRow)
    state.traderRows = rows
    state.traderRevision = OS.GetRegistryRevision()
    local selectedIndex
    if previousKey then
        for index, row in ipairs(rows) do
            if rowKey(row) == previousKey then
                selectedIndex = index
                break
            end
        end
    end
    state.traderIndex = selectedIndex or math.max(1, math.min(#rows,
        tonumber(state.traderIndex) or 1))
end

local function ensureRows(context, window)
    local state = window.customState
    if state.traderRows == nil
        or state.traderRevision ~= OS.GetRegistryRevision()
    then
        refresh(window, context)
    end
    return state.traderRows
end

local function formatDenied(reason)
    local template = T("DTCommon_Radio_TradeDenied", "TRADE DENIED: %s")
    local ok, value = pcall(string.format, template, tostring(reason))
    return ok and value or template
end

local function marketStatus(row)
    local events = row and row.marketEvents
    local event = type(events) == "table" and events[1] or nil
    local headline
    local template
    local ok
    local value
    if not event then
        local sid = row and (row.settlementID or row.currentSettlementID or row.homeSettlementID) or nil
        if sid and type(DTCommon.RadioOS.BuildMarketAlertSummary) == "function" then
            local lines = DTCommon.RadioOS.BuildMarketAlertSummary(sid)
            if type(lines) == "table" and lines[1] then
                return tostring(lines[1])
            end
        end
        return T("DTCommon_Radio_NoMarketNews", "NO MARKET NEWS")
    end
    headline = event.displayHeadline
        or (event.headlineKey and T(event.headlineKey, event.eventType or "MARKET EVENT"))
        or event.eventType or "MARKET EVENT"
    template = T("DTCommon_Radio_MarketEvent", "MARKET NEWS: %s")
    ok, value = pcall(string.format, template, tostring(headline))
    return ok and value or template
end

local function headerSubtitle(state, selected)
    return state.statusText or (selected and marketStatus(selected)
        or T("DTCommon_Radio_Ready", "TRADER SCANNER"))
end

local function render(context, window, screen)
    local state = window.customState
    local rows = ensureRows(context, window)
    local color = window:screenColors()
    local selected = rows[state.traderIndex or 1]
    local header = window:drawScreenHeader(
        T("DTCommon_Radio_TraderScanner", "TRADERS"),
        headerSubtitle(state, selected))
    if #rows == 0 then
        window:drawTextClipped(T("DTCommon_Radio_NoTraders", "NO TRADERS"),
            header.metrics.x, header.contentY, header.metrics.width, color)
        return
    end
    local index = math.max(1, math.min(#rows, state.traderIndex or 1))
    state.traderIndex = index
    local layout = window:screenListLayout(#rows, VISIBLE_ROWS, index, header)
    local first = layout.first
    for offset = 0, layout.visible - 1 do
        local row = rows[first + offset]
        local rect = window:screenRowRect(layout, offset)
        if not row or not rect then break end
        local isSelected = (first + offset == index)
        local title = tostring(row.title or row.id)
        local freqKhz = DTCommon.RadioOS.GetFrequencyKhz(row.id)
        local mhz = freqKhz and (freqKhz / 1000) or nil
        local routeTag = traderRouteStatus(row.id)
        local sig = traderSignalSummary(context, row.id)
        local suffix = ""
        if routeTag then
            suffix = "  " .. routeTag
        elseif mhz then
            suffix = string.format("  %.1f", mhz)
            if sig and sig.bearing and sig.bearing ~= "HERE" then
                suffix = suffix .. " " .. tostring(sig.bearing)
            end
        end
        local displayLabel = title .. suffix
        if type(window.drawListRow) == "function" then
            window:drawListRow(rect, displayLabel, "icon_trader", isSelected, layout.metrics)
        else
            if isSelected then
                window:drawRect(rect.x, rect.y, rect.w, rect.h, 0.24,
                    color.r * 0.45, color.g * 0.55, color.b * 0.45)
            end
            local rowColor = isSelected and color
                or { r = color.r * 0.68, g = color.g * 0.68,
                    b = color.b * 0.68, a = 1 }
            window:drawTextClipped(displayLabel,
                rect.x + math.max(2, math.floor(layout.metrics.scale)), rect.y,
                rect.w - math.max(2, math.floor(layout.metrics.scale)) * 2,
                rowColor)
        end
    end
end

local function onMove(context, window, delta)
    local rows = ensureRows(context, window)
    if #rows == 0 then return false end
    local state = window.customState
    state.traderIndex = ((state.traderIndex - 1 + delta) % #rows) + 1
    return true
end

local function preferredRadioAction(entry)
    local actions = entry and entry.actions or nil
    if type(actions) ~= "table" or #actions == 0 then return nil end
    for _, act in ipairs(actions) do
        local id = act and tostring(act.id or "") or ""
        if id == TALK_ACTION_ID then return act end
    end
    return actions[1]
end

local function onSelect(context, window)
    local rows = ensureRows(context, window)
    local entry = rows[window.customState.traderIndex]
    local action = preferredRadioAction(entry)
    if not entry or not action then
        window.customState.statusText = T(
            "DTCommon_Radio_Unavailable", "TRADING UNAVAILABLE")
        return false
    end
    local signals = OS and OS.Signals
    if signals and type(signals.EmitRadioNoise) == "function" then
        signals.EmitRadioNoise(context, "hail")
    end
    if signals and type(signals.DrainBattery) == "function" then
        signals.DrainBattery(context, 0.008)
    end
    local accepted, reason = OS.InvokeContact(entry.providerID, context,
        entry.id, action.id, entry)
    window.customState.statusText = accepted
        and T("DTCommon_Radio_RequestSent", "HAILING TRADER...")
        or formatDenied(reason)
    return accepted
end

local function hitTest(context, window, x, y)
    local rows = ensureRows(context, window)
    if #rows == 0 or type(window.screenListLayout) ~= "function" then
        return nil
    end
    local state = window.customState
    local selected = rows[state.traderIndex or 1]
    local header = window:headerLayout(headerSubtitle(state, selected))
    local layout = window:screenListLayout(#rows, VISIBLE_ROWS,
        state.traderIndex or 1, header)
    for offset = 0, layout.visible - 1 do
        local rect = window:screenRowRect(layout, offset)
        if window:isInside(rect, x, y) then
            local tuneOnly = x >= (rect.x + rect.w * 0.75)
            return { index = layout.first + offset, tuneOnly = tuneOnly }
        end
    end
    return nil
end

local function onScreenClick(context, window, value)
    local index = type(value) == "table" and tonumber(value.index) or nil
    if index then window.customState.traderIndex = index end
    if type(value) == "table" and value.tuneOnly == true then
        local rows = ensureRows(context, window)
        local entry = rows[window.customState.traderIndex]
        if entry then
            return DTCommon.RadioOS.TuneToTrader(window, entry.id)
        end
    end
    return onSelect(context, window)
end

local appDefinition = {
    id = APP_ID,
    ownerModID = "DTCommon",
    label = T("DTCommon_Radio_TraderScanner", "TRADERS"),
    icon = "icon_trader",
    order = 40,
    open = function(context, window)
        window.customState.traderRows = nil
        window.customState.traderIndex = 1
        window.customState.statusText = nil
        refresh(window, context)
        return "custom"
    end,
    render = render,
    hitTest = hitTest,
    onScreenClick = onScreenClick,
    onMove = onMove,
    onSelect = onSelect,
    isAvailable = function(context)
        return context and context.active == true
    end,
}

if OS.UnregisterApp then OS.UnregisterApp(APP_ID) end
OS.RegisterApp(appDefinition)

-- ============================================================================
-- Single Unified Core Radio OS ActorChannelSource (DTAbstract + DTLive)
-- ============================================================================
local function currentPlayer(context)
    if context and context.player then return context.player end
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return p end
    end
    if type(getPlayer) == "function" then return getPlayer() end
    return nil
end

local function resolveUnifiedTraderCoords(record)
    local ca = record and record.ca or nil
    local npcID = record and (record.p or record.l or record.npcID)
        or (ca and ca.npcID) or nil
    -- 1. Live physical body or unloaded record in PNC.Registry (when expanded)
    local pncReg = PNC and PNC.Registry or nil
    local liveBody = nil
    if npcID and pncReg then
        if type(pncReg.GetLiveZombie) == "function" then
            local ok, body = pcall(pncReg.GetLiveZombie, npcID)
            if ok and body then
                local dead = type(body.isDead) == "function" and select(2, pcall(body.isDead, body)) == true
                if not dead then
                    liveBody = body
                    if type(body.getX) == "function" and type(body.getY) == "function" then
                        local okX, bx = pcall(body.getX, body)
                        local okY, by = pcall(body.getY, body)
                        if okX and okY and tonumber(bx) ~= nil and tonumber(by) ~= nil then
                            return tonumber(bx), tonumber(by), liveBody
                        end
                    end
                end
            end
        end
        if type(pncReg.Get) == "function" then
            local ok, pncRec = pcall(pncReg.Get, npcID)
            if ok and type(pncRec) == "table" and tonumber(pncRec.x) ~= nil and tonumber(pncRec.y) ~= nil then
                return tonumber(pncRec.x), tonumber(pncRec.y), liveBody
            end
        end
    end
    -- 2. Mobile caravan group coordinates (when traveling abstractly)
    local factionID = record and record.g or nil
    local absGroups = PNC and PNC.AbstractGroups or nil
    if factionID and absGroups and type(absGroups.FindByFactionID) == "function" then
        local ok, grp = pcall(absGroups.FindByFactionID, factionID)
        local loc = ok and type(grp) == "table" and grp.location or nil
        if type(loc) == "table" and tonumber(loc.x) ~= nil and tonumber(loc.y) ~= nil then
            return tonumber(loc.x), tonumber(loc.y), liveBody
        end
    end
    -- 3. Replicated PNC client snapshots (Dedicated MP)
    local snaps = PNC and PNC.Network and PNC.Network.ClientState
        and (PNC.Network.ClientState.npcSnapshots or PNC.Network.ClientState.snapshots) or nil
    if npcID and type(snaps) == "table" and type(snaps[tostring(npcID)]) == "table" then
        local snap = snaps[tostring(npcID)]
        if tonumber(snap.x) ~= nil and tonumber(snap.y) ~= nil then
            return tonumber(snap.x), tonumber(snap.y), liveBody
        end
    end
    -- 4. Canonical SurvivorWorld actor position (DTAbstract & unloaded caravans)
    local actorID = ca and ca.actorID or nil
    if actorID and CoreClient and type(CoreClient.GetActor) == "function" then
        local ok, actor = pcall(CoreClient.GetActor, actorID)
        local pos = ok and actor and actor.position or nil
        if pos and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
            return tonumber(pos.x), tonumber(pos.y), liveBody
        end
    end
    -- 5. Projected record coordinates (DTCommon_StorageSync)
    if record and tonumber(record.x) ~= nil and tonumber(record.y) ~= nil then
        return tonumber(record.x), tonumber(record.y), liveBody
    end
    if type(ca) == "table" and tonumber(ca.x) ~= nil and tonumber(ca.y) ~= nil then
        return tonumber(ca.x), tonumber(ca.y), liveBody
    end
    return nil, nil, liveBody
end

local function marketEventsFor(record)
    local pres = DTCommon and DTCommon.MarketEventPresentation
    if not pres or type(pres.Summary) ~= "function" then return {} end
    local ca = type(record) == "table" and record.ca or nil
    local sid = ca and (ca.currentSettlementID or ca.lastSettlementID or ca.homeSettlementID) or nil
    local ok, summary = pcall(pres.Summary, sid, record, {})
    return ok and summary and summary.events or {}
end

local function resolveLivePortrait(npcID)
    if not npcID then return nil end
    local shared = PNC and PNC.CharacterWindowShared or nil
    local reg = PNC and PNC.Registry or nil
    if not shared or type(shared.BuildPortraitSpec) ~= "function"
        or not reg or type(reg.Get) ~= "function"
    then
        return nil
    end
    local okRec, rec = pcall(reg.Get, npcID)
    if not okRec or type(rec) ~= "table" then return nil end
    local okSpec, spec = pcall(shared.BuildPortraitSpec, npcID, rec, nil)
    return okSpec and type(spec) == "table" and spec or nil
end

local function isPhysicallyNearby(player, x, y, liveBody)
    if not player or not liveBody or x == nil or y == nil then return false end
    if type(player.getX) ~= "function" or type(player.getY) ~= "function" then return false end
    local okX, px = pcall(player.getX, player)
    local okY, py = pcall(player.getY, player)
    if not okX or not okY or not tonumber(px) or not tonumber(py) then return false end
    local dx, dy = tonumber(px) - x, tonumber(py) - y
    return (dx * dx + dy * dy) <= PHYSICAL_NEARBY_RADIUS_SQ
end

local function listUnifiedTraders(context)
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then return {} end
    if CoreClient and type(CoreClient.RequestActorsIfDue) == "function" then
        pcall(CoreClient.RequestActorsIfDue, 5000)
    end

    local readyStatus = tostring(DTCommon.STATUS_READY or "READY")
    local retiredStatus = tostring(DTCommon.STATUS_RETIRED or "RETIRED")
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    local player = currentPlayer(context)
    local entries = {}

    service.ForEach(function(traderID, record)
        if type(record) ~= "table" then return end
        local status = tostring(record.s or readyStatus)
        local ca = type(record.ca) == "table" and record.ca or nil
        local isRetired = status == retiredStatus
            or (ca and (tostring(ca.lifecycleState or "") == "retired"
                or tostring(ca.availabilityReason or "") == "actor_retired"))
        if isRetired then return end

        local key = tostring(traderID)
        local actorID = (ca and ca.actorID and tostring(ca.actorID) ~= "" and tostring(ca.actorID))
            or (record.p and tostring(record.p))
            or (record.l and tostring(record.l))
            or nil
        if not actorID or actorID == "" then return end

        local npcID = tostring(record.p or record.l or actorID)
        local x, y, liveBody = resolveUnifiedTraderCoords(record)
        local physicalNearby = isPhysicallyNearby(player, x, y, liveBody)
        local title = "Unknown Trader"
        if pres and type(pres.ResolvePublicName) == "function" then
            title = pres.ResolvePublicName(key, actorID, record, { fallback = "Unknown Trader" })
        elseif type(record.n) == "string" and record.n ~= "" then
            title = record.n
        end

        local routeTag = traderRouteStatus(key)
        local actions = {
            {
                id = TALK_ACTION_ID,
                label = T("DTCommon_Radio_Talk", "Talk"),
            },
        }
        if physicalNearby then
            actions[#actions + 1] = {
                id = TRADE_ACTION_ID,
                label = T("DTLive_Trade", "Trade"),
            }
        end

        entries[#entries + 1] = {
            id = key,
            targetID = key,
            traderID = key,
            actorID = actorID,
            npcID = npcID,
            title = title,
            status = routeTag or status,
            x = x,
            y = y,
            global = (x == nil or y == nil),
            category = "trader",
            priority = 100,
            marketEvents = marketEventsFor(record),
            portraitDescriptor = physicalNearby and resolveLivePortrait(npcID) or nil,
            actions = actions,
            capabilities = {
                remote = true,
                physical = physicalNearby,
                talk = true,
                actorID = actorID,
                npcID = npcID,
            },
            onLock = function()
                local disc = DTAbstract and DTAbstract.NearbyDiscovery
                if disc and type(disc.MarkDiscovered) == "function" then
                    pcall(disc.MarkDiscovered, key)
                end
            end,
        }
    end)

    return entries
end

local function hailTrader(entry, freqKhz, sigMeta)
    local coreIX = PsychopatzCore and PsychopatzCore.ActorInteraction
        or (pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")
            and PsychopatzCore and PsychopatzCore.ActorInteraction)
    if not coreIX or type(coreIX.Request) ~= "function" then
        return false, "actor_interaction_unavailable"
    end
    local isPhysical = entry.capabilities and entry.capabilities.physical == true
    local mode = isPhysical and "physical" or "radio"
    return coreIX.Request({
        domain = "dtcommon:trader",
        targetID = entry.traderID or entry.id,
        traderID = entry.traderID or entry.id,
        actorID = entry.actorID,
        npcID = entry.npcID or entry.actorID,
        action = "talk",
        medium = mode,
        mode = mode,
        displayName = entry.title,
        channelFreqKhz = freqKhz,
        signalInfo = sigMeta,
    })
end

if type(OS.RegisterActorChannelSource) == "function" then
    OS.RegisterActorChannelSource(SOURCE_ID, {
        ownerModID = "DTCommon",
        domain = "dtcommon:trader",
        order = 25,
        signalOrder = 30,
        contactOrder = 25,
        signalPrefix = "dt:trader:",
        freqNamespace = "dynamictrading:traders",
        hailActionID = TALK_ACTION_ID,
        hailActionLabel = T("DTCommon_Radio_Talk", "Talk"),
        isAvailable = function(context)
            return context == nil or context.active ~= false
        end,
        listActors = listUnifiedTraders,
        onHail = hailTrader,
        onInvoke = function(entry, actionID, freqKhz, sigMeta)
            actionID = tostring(actionID or "")
            if actionID == TRADE_ACTION_ID then
                local client = DTCommon and DTCommon.Client or nil
                if not client or type(client.OpenTrader) ~= "function" then
                    return false, "trade_service_unavailable"
                end
                local opened, reason = client.OpenTrader(entry.id, {
                    mode = "trade",
                    npcID = entry.npcID,
                    actorID = entry.actorID,
                })
                return opened == true, reason
            end
            if actionID == TALK_ACTION_ID then
                return hailTrader(entry, freqKhz, sigMeta)
            end
            return false, "action_unsupported"
        end,
    })
end

DTCommon.RadioOS.ListUnifiedTraders = listUnifiedTraders
DTCommon.RadioOS.HailTrader = hailTrader

return appDefinition
