local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table"
    or type(OS.RegisterApp) ~= "function"
then
    return nil
end

DTCommon = DTCommon or {}
DTCommon.RadioOS = DTCommon.RadioOS or {}
local APP_ID = "dynamictrading:traders"
local MAX_ROWS = 64
local VISIBLE_ROWS = 5
local PAGE_SIZE = 12
local MAX_PROVIDER_PAGES = math.ceil(MAX_ROWS / PAGE_SIZE) + 1
local traderFreqCache = {}

function DTCommon.RadioOS.GetFrequencyKhz(traderID)
    local mhz = tonumber(traderFreqCache[tostring(traderID or "")])
    if not mhz then return nil end
    return math.floor(mhz * 1000 + 0.5)
end

local function traderSignalSummary(context, traderID)
    local mhz = tonumber(traderFreqCache[tostring(traderID or "")])
    if not mhz then return nil end
    local freqKhz = math.floor(mhz * 1000 + 0.5)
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

local function _sortTraderRow(left, right)
    local leftTitle = string.lower(tostring(left.title or left.id))
    local rightTitle = string.lower(tostring(right.title or right.id))
    if leftTitle == rightTitle then
        return tostring(left.providerID) .. ":" .. tostring(left.id)
            < tostring(right.providerID) .. ":" .. tostring(right.id)
    end
    return leftTitle < rightTitle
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

local function sortList(list, cmp)
    local util = PsychopatzCore and PsychopatzCore.Util or nil
    if util and type(util.sort) == "function" then
        util.sort(list, cmp)
    else
        table.sort(list, cmp)
    end
end

local function T(key, fallback)
    if DTCommon.T then return DTCommon.T(key, fallback) end
    return fallback or key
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
        local mhz = tonumber(traderFreqCache[tostring(row.id or "")])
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
    -- Prefer conversational talk (abstract or physical) over radio so players
    -- converse via the unified Core inline comms surface before trading.
    for _, act in ipairs(actions) do
        local id = act and tostring(act.id or "") or ""
        if id == "dynamictrading:talk" or id == "dynamictrading:physical_talk" then
            return act
        end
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
            -- Clicking the right quarter of a trader row quick-tunes the dial
            -- straight to their frequency; clicking the rest hails them.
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

local definition = {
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
OS.RegisterApp(definition)

-- Unified Radio OS SignalProvider shared by both DTAbstract and DTLive.
-- Every ready trader in DTCommon.TraderService gets one deterministic 200 kHz
-- frequency that persists even as the trader transitions between abstract and
-- physical representations.
local SIGNAL_PROVIDER_ID = "dynamictrading:traders"
local freqLoaded, Frequencies = pcall(require,
    "PsychopatzCore/Radio/RadioFrequencies/PsychopatzRadioFrequencies")
if not freqLoaded or type(Frequencies) ~= "table" then
    Frequencies = PsychopatzCore and PsychopatzCore.RadioFrequencies or nil
end
local coreLoaded, CoreClient = pcall(require,
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
if not coreLoaded or type(CoreClient) ~= "table" then
    CoreClient = nil
end

local function resolveUnifiedTraderCoords(record)
    local ca = record and record.ca or nil
    local npcID = record and (record.p or record.l or record.npcID)
        or (ca and ca.npcID) or nil
    -- 1. Live physical DTLive body (most accurate when spawned nearby)
    local pncReg = PNC and PNC.Registry or nil
    if npcID and pncReg and type(pncReg.GetLiveZombie) == "function" then
        local ok, body = pcall(pncReg.GetLiveZombie, npcID)
        if ok and body and type(body.getX) == "function" and type(body.getY) == "function" then
            local okX, bx = pcall(body.getX, body)
            local okY, by = pcall(body.getY, body)
            if okX and okY and tonumber(bx) ~= nil and tonumber(by) ~= nil then
                return tonumber(bx), tonumber(by)
            end
        end
    end
    -- 2. Canonical SurvivorWorld actor position (DTAbstract & unloaded DTLive)
    local actorID = ca and ca.actorID or nil
    if actorID and CoreClient and type(CoreClient.GetActor) == "function" then
        local ok, actor = pcall(CoreClient.GetActor, actorID)
        local pos = ok and actor and actor.position or nil
        if pos and tonumber(pos.x) ~= nil and tonumber(pos.y) ~= nil then
            return tonumber(pos.x), tonumber(pos.y)
        end
    end
    -- 3. Direct record coordinates fallback
    if record and tonumber(record.x) ~= nil and tonumber(record.y) ~= nil then
        return tonumber(record.x), tonumber(record.y)
    end
    return nil, nil
end

local traderSignalCache = { at = 0, list = nil }
local TRADER_SIGNAL_CACHE_MS = 1500

local function listUnifiedTraderSignals()
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then return {} end
    local now = getTimeInMillis and tonumber(getTimeInMillis()) or 0
    if now > 0 and traderSignalCache.list
        and (now - (traderSignalCache.at or 0)) < TRADER_SIGNAL_CACHE_MS
    then
        return traderSignalCache.list
    end
    if CoreClient and type(CoreClient.RequestActorsIfDue) == "function" then
        pcall(CoreClient.RequestActorsIfDue, 5000)
    end

    local readyStatus = tostring(DTCommon.STATUS_READY or "READY")
    local retiredStatus = tostring(DTCommon.STATUS_RETIRED or "RETIRED")
    local ids = {}
    local byID = {}
    service.ForEach(function(traderID, record)
        if type(record) == "table" then
            local status = tostring(record.s or readyStatus)
            local ca = type(record.ca) == "table" and record.ca or nil
            local isRetired = status == retiredStatus
                or (ca and (tostring(ca.lifecycleState or "") == "retired"
                    or tostring(ca.availabilityReason or "") == "actor_retired"))
            -- Expose BOTH READY and AWAY (en route / traveling) traders on Radio OS;
            -- exclude only permanently RETIRED / dead actors.
            if not isRetired then
                local key = tostring(traderID)
                ids[#ids + 1] = key
                byID[key] = record
            end
        end
    end)
    if #ids == 0 then return {} end

    local allocated = Frequencies and type(Frequencies.AllocateUnique) == "function"
        and Frequencies.AllocateUnique(ids, {
            minimum = 88.4,
            maximum = 107.8,
            step = 0.2,
            namespace = "dynamictrading:traders",
            existing = traderFreqCache,
        }) or {}

    local signals = {}
    for _, key in ipairs(ids) do
        local mhz = tonumber(allocated[key])
        if mhz then
            traderFreqCache[key] = mhz
            local record = byID[key]
            local x, y = resolveUnifiedTraderCoords(record)
            local freqKhz = math.floor(mhz * 1000 + 0.5)
            local ca = record and record.ca or nil
            local actorID = ca and ca.actorID or nil
            local pres = DTCommon and DTCommon.TraderPresentation or nil
            local fallbackLabel = string.format("TRADER %.1f", mhz)
            local title = fallbackLabel
            if pres and type(pres.ResolvePublicName) == "function" then
                title = pres.ResolvePublicName(key, actorID, record, {
                    fallback = fallbackLabel,
                })
            end
            signals[#signals + 1] = {
                id = "dt:trader:" .. key,
                freqKhz = freqKhz,
                persistence = "persistent",
                priority = 100,
                category = "trader",
                title = title,
                x = x,
                y = y,
                global = (x == nil or y == nil),
                canSave = true,
                onLock = function()
                    local disc = DTAbstract and DTAbstract.NearbyDiscovery
                    if disc and type(disc.MarkDiscovered) == "function" then
                        pcall(disc.MarkDiscovered, key)
                    end
                end,
                onContact = function()
                    local ca = record and record.ca or nil
                    local actorID = ca and ca.actorID or nil
                    local npcID = record and (record.p or record.l) or actorID
                    -- Unified Core ActorInteraction dispatch (identical for
                    -- DTAbstract & DTLive, READY & AWAY, abstract & live).
                    local coreIX = PsychopatzCore and PsychopatzCore.ActorInteraction or nil
                    if coreIX and type(coreIX.Request) == "function"
                        and type(coreIX._openers) == "table"
                        and coreIX._openers["dtcommon:trader"] ~= nil
                    then
                        return coreIX.Request({
                            domain = "dtcommon:trader",
                            targetID = key,
                            traderID = key,
                            actorID = actorID or npcID,
                            npcID = npcID or actorID,
                            action = "talk",
                            medium = "radio",
                            mode = "radio",
                            displayName = title,
                            channelFreqKhz = freqKhz,
                        })
                    end
                    if DTLive and DTLive.Client
                        and type(DTLive.Client.RequestTraderConversation) == "function"
                    then
                        return DTLive.Client.RequestTraderConversation(key, {
                            mode = "radio",
                            actorID = actorID,
                            npcID = npcID,
                            displayName = title,
                            channelFreqKhz = freqKhz,
                        })
                    end
                    if DTAbstract and DTAbstract.Enabled ~= false then
                        local bridge = DTAbstract.CoreConversation
                            or (pcall(require, "DTAbstract/DTAbstract_CoreConversation")
                                and DTAbstract.CoreConversation or nil)
                        if bridge and type(bridge.Request) == "function" then
                            return bridge.Request(key, "radio", {
                                actorID = actorID,
                                npcID = npcID,
                                displayName = title,
                                channelFreqKhz = freqKhz,
                            })
                        end
                    end
                    return false, "conversation_unavailable"
                end,
            }
        end
    end
    traderSignalCache.at = now
    traderSignalCache.list = signals
    return signals
end

if type(OS.RegisterSignalProvider) == "function" then
    if OS.UnregisterSignalProvider then
        OS.UnregisterSignalProvider(SIGNAL_PROVIDER_ID)
    end
    OS.RegisterSignalProvider({
        id = SIGNAL_PROVIDER_ID,
        ownerModID = "DTCommon",
        order = 30,
        list = listUnifiedTraderSignals,
    })
end

return definition
