-- Unified DynamicTrading Radio OS SignalProvider & ContactProvider.
--
-- Single source of truth for BOTH DTAbstract and DTLive (live + abstract,
-- READY + AWAY + EN ROUTE + WAITING). Registers ONE Core ActorChannelSource
-- (`dynamictrading:traders`) via PsychopatzCore.RadioOS.RegisterActorChannelSource
-- so traders appear cleanly in the unified Radio OS CONTACTS directory and FM
-- dial (no redundant dedicated TRD app on the home faceplate).
-- Routes all hails straight through PsychopatzCore.ActorInteraction.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort).

local loaded, OS = pcall(require,
    "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOS")
if not loaded or type(OS) ~= "table" then
    return nil
end

pcall(require, "PsychopatzCore/UI/Radio/OS/PsychopatzRadioOSActorBridge")

DTCommon = DTCommon or {}
DTCommon.RadioOS = DTCommon.RadioOS or {}

local LEGACY_APP_ID = "dynamictrading:traders"
local SOURCE_ID = "dynamictrading:traders"
local TALK_ACTION_ID = "dynamictrading:talk"
local TRADE_ACTION_ID = "dynamictrading:trade"
local PHYSICAL_NEARBY_RADIUS_SQ = 36
local NEARBY_LIVE_CONFUSION_RADIUS_SQ = 18 * 18

if type(OS.UnregisterApp) == "function" then
    OS.UnregisterApp(LEGACY_APP_ID)
end

local coreLoaded, CoreClient = pcall(require,
    "PsychopatzCore/World/SurvivorWorld/PsychopatzSurvivorWorldClient")
if not coreLoaded or type(CoreClient) ~= "table" then
    CoreClient = nil
end

local function T(key, fallback)
    if DTCommon.T then return DTCommon.T(key, fallback) end
    return fallback or key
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

local function liveDistanceSq(player, x, y, liveBody)
    if not player or not liveBody or x == nil or y == nil then return nil end
    if type(player.getX) ~= "function" or type(player.getY) ~= "function" then return nil end
    local okX, px = pcall(player.getX, player)
    local okY, py = pcall(player.getY, player)
    if not okX or not okY or not tonumber(px) or not tonumber(py) then return nil end
    local pz = type(player.getZ) == "function" and tonumber(select(2, pcall(player.getZ, player))) or 0
    local nz = type(liveBody.getZ) == "function" and tonumber(select(2, pcall(liveBody.getZ, liveBody))) or 0
    if math.abs((pz or 0) - (nz or 0)) >= 1 then return nil end
    local dx, dy = tonumber(px) - x, tonumber(py) - y
    return dx * dx + dy * dy, tonumber(px), tonumber(py)
end

local function canExchangeTraderContact(record, actorID, player)
    local rv = PsychopatzCore and PsychopatzCore.ActorRendezvous or nil
    if not rv or type(rv.EvaluateContactExchange) ~= "function" then
        return true, "accepted"
    end
    local policy = DTCommon and DTCommon.CoreActorPolicy or nil
    local rel = (policy and type(policy.QuerySocialProjection) == "function" and record and player)
        and policy.QuerySocialProjection(record, player) or {}
    local commercial = type(rel) == "table" and type(rel.commercial) == "table" and rel.commercial or {}
    local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
    local know = (akClient and type(akClient.Get) == "function" and actorID) and akClient.Get(actorID) or nil
    local extraBonus = 0
    local traits = record and (record.traits or (record.ca and record.ca.traits)) or nil
    if type(traits) == "table" then
        if traits["dt_suspicious"] == true then extraBonus = extraBonus - 6 end
        if traits["dt_generous"] == true then extraBonus = extraBonus + 5 end
    end
    local eval = rv.EvaluateContactExchange({
        relationship = rel,
        completedTrades = tonumber(commercial.totalTrades) or 0,
        nameKnown = type(know) == "table" and know.nameKnown == true,
        extraBonus = extraBonus,
    })
    return eval and eval.accepted == true, eval and eval.reason or "low_trust"
end

local function listUnifiedTraders(context, opts)
    local service = DTCommon and DTCommon.TraderService or nil
    if not service or type(service.ForEach) ~= "function" then return {} end
    if CoreClient and type(CoreClient.RequestActorsIfDue) == "function" then
        pcall(CoreClient.RequestActorsIfDue, 5000)
    end

    local purpose = type(opts) == "table" and tostring(opts.purpose or "") or ""
    local Signals = OS and OS.Signals or nil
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

        local routeTag = traderRouteStatus(key)
        local sigID = "dt:trader:" .. key
        -- Relationship & contact-directory gating: FM dial (`signals`) stays alive for
        -- scanning, while the CONTACTS directory only lists earned/saved traders or active
        -- rendezvous (prevents cold-calling strangers you never met or saved).
        if purpose == "contacts" and player and Signals then
            local freqKhz = DTCommon.RadioOS.GetFrequencyKhz(key)
            local earned = type(Signals.IsContactEarned) == "function" and Signals.IsContactEarned(player, sigID) == true
            local saved = type(Signals.HasSavedContact) == "function" and Signals.HasSavedContact(context, sigID, freqKhz) == true
            local activeRv = (routeTag == "WAITING" or routeTag == "EN ROUTE")
            if not (earned or saved or activeRv) then
                return
            end
        end

        local npcID = tostring(record.p or record.l or actorID)
        local x, y, liveBody = resolveUnifiedTraderCoords(record)
        local dSq = liveDistanceSq(player, x, y, liveBody)
        local physicalNearby = dSq ~= nil and dSq <= PHYSICAL_NEARBY_RADIUS_SQ
        local nearbyLive = dSq ~= nil and dSq <= NEARBY_LIVE_CONFUSION_RADIUS_SQ
        local title = "Unknown Trader"
        if pres and type(pres.ResolvePublicName) == "function" then
            title = pres.ResolvePublicName(key, actorID, record, { fallback = "Unknown Trader" })
        elseif type(record.n) == "string" and record.n ~= "" then
            title = record.n
        end

        local actions = {
            {
                id = TALK_ACTION_ID,
                label = T("DTCommon_Radio_Talk", "Hail"),
            },
        }
        if physicalNearby then
            actions[#actions + 1] = {
                id = TRADE_ACTION_ID,
                label = T("DTLive_Trade", "Trade"),
            }
        end

        local wealthMod = rawget(DTCommon, "CaravanWealth")
        local poolMod = rawget(DTCommon, "CaravanPool")
        local wSnap = wealthMod and type(wealthMod.Evaluate) == "function" and wealthMod.Evaluate(record) or nil
        local pSnap = poolMod and type(poolMod.Resolve) == "function" and poolMod.Resolve(record) or nil
        local advMod = rawget(DTCommon, "TraderAdvertiser")
        local liveAd = advMod and type(advMod.LatestAds) == "table" and advMod.LatestAds[key] or nil
        local radioSubtitle = nil
        if type(liveAd) == "table" and type(liveAd.headline) == "string" and liveAd.headline ~= "" then
            radioSubtitle = "AD: " .. liveAd.headline
        elseif wSnap and pSnap then
            radioSubtitle = "Wealth: " .. tostring(wSnap.bandLabel or "Modest")
                .. " | Crew (" .. tostring(pSnap.livingCount or 1) .. "): " .. tostring(pSnap.crewSummary or "")
        end

        entries[#entries + 1] = {
            id = key,
            targetID = key,
            traderID = key,
            actorID = actorID,
            npcID = npcID,
            title = title,
            subtitle = radioSubtitle,
            adHeadline = type(liveAd) == "table" and liveAd.headline or nil,
            adFeatured = type(liveAd) == "table" and liveAd.featuredItem or nil,
            wealthBandLabel = wSnap and wSnap.bandLabel or nil,
            crewCount = pSnap and pSnap.livingCount or 1,
            crewSummary = pSnap and pSnap.crewSummary or nil,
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
                nearbyLive = nearbyLive,
                nearbyDistance = dSq and math.sqrt(dSq) or nil,
                talk = true,
                actorID = actorID,
                npcID = npcID,
            },
            _liveBody = liveBody,
            onSaveCheck = function(saveCtx)
                local p = (saveCtx and saveCtx.player) or player
                if Signals and type(Signals.IsContactEarned) == "function" and Signals.IsContactEarned(p, sigID) then
                    return true
                end
                local okEx, exReason = canExchangeTraderContact(record, actorID, p)
                if okEx then
                    if Signals and type(Signals.MarkContactEarned) == "function" then
                        Signals.MarkContactEarned(p, sigID)
                    end
                    return true
                end
                if exReason == "hostile" or exReason == "negative_approval" then
                    return false, "HOSTILE - REFUSED"
                end
                return false, "EARN TRUST FIRST"
            end,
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

local function hailTrader(entry, freqKhz, sigMeta, context)
    local coreIX = PsychopatzCore and PsychopatzCore.ActorInteraction
        or (pcall(require, "PsychopatzCore/Actors/PsychopatzActorInteraction")
            and PsychopatzCore and PsychopatzCore.ActorInteraction)
    if not coreIX or type(coreIX.Request) ~= "function" then
        return false, "actor_interaction_unavailable"
    end
    local caps = type(entry.capabilities) == "table" and entry.capabilities or {}
    local nearbyLive = caps.nearbyLive == true
    local nearbyDistance = tonumber(caps.nearbyDistance)
    -- If the live trader is standing right next to us (<= 18 tiles), turn their
    -- body toward us when their belt radio crackles!
    if nearbyLive and entry._liveBody then
        local p = currentPlayer(context)
        if p and type(p.getX) == "function" and type(p.getY) == "function" then
            local okP, px, py = pcall(function() return tonumber(p:getX()), tonumber(p:getY()) end)
            if okP and px and py then
                if type(entry._liveBody.faceLocationF) == "function" then
                    pcall(entry._liveBody.faceLocationF, entry._liveBody, px, py)
                elseif type(entry._liveBody.faceLocation) == "function" then
                    pcall(entry._liveBody.faceLocation, entry._liveBody, px, py)
                end
            end
        end
    end
    return coreIX.Request({
        domain = "dtcommon:trader",
        targetID = entry.traderID or entry.id,
        traderID = entry.traderID or entry.id,
        actorID = entry.actorID,
        npcID = entry.npcID or entry.actorID,
        action = "talk",
        medium = "radio",
        mode = "radio",
        displayName = entry.title,
        channelFreqKhz = freqKhz,
        signalInfo = sigMeta,
        options = {
            nearbyLive = nearbyLive,
            nearbyDistance = nearbyDistance,
            physicalNearby = caps.physical == true,
        },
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
        hailActionLabel = T("DTCommon_Radio_Talk", "Hail"),
        isAvailable = function(context)
            return context == nil or context.active ~= false
        end,
        listActors = listUnifiedTraders,
        onHail = hailTrader,
        onInvoke = function(entry, actionID, freqKhz, sigMeta, _snapshot, context)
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
                return hailTrader(entry, freqKhz, sigMeta, context)
            end
            return false, "action_unsupported"
        end,
    })
end

DTCommon.RadioOS.ListUnifiedTraders = listUnifiedTraders
DTCommon.RadioOS.HailTrader = hailTrader

if type(OS.RegisterDebugCategoryResolver) == "function" then
    OS.RegisterDebugCategoryResolver("trader", function(_sig, stripped)
        local rec = DTCommon and DTCommon.TraderService
            and type(DTCommon.TraderService.GetRecord) == "function"
            and DTCommon.TraderService.GetRecord(stripped) or nil
        return {
            actorID = (rec and rec.ca and rec.ca.actorID) or stripped,
            callType = "dt.rendezvous_arrived",
        }
    end)
end

return DTCommon.RadioOS
