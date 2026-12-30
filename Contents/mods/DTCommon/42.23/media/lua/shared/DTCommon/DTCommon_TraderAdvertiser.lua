-- Authoritative DynamicTrading Trader Advertising System (Radio Broadcasts +
-- Proximity Hawker Barks + Live Deal Pitches).
-- Reuses PsychopatzCore.RadioEphemeralSignals + PC_Transport + Dialogue pools
-- (zero split systems, zero OnTick polling, zero ModData save bloat, SP + MP,
-- DT_STANDALONE + DT_EXPANDED). Pitch building lives in DTCommon_TraderAdvertiser_Pitch.lua.
-- Kahlua2-safe Lua 5.1; <= 250 LOC.

DTCommon = DTCommon or {}
DTCommon.TraderAdvertiser = DTCommon.TraderAdvertiser or {}

local Advertiser = DTCommon.TraderAdvertiser
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local Pitch = require "DTCommon/DTCommon_TraderAdvertiser_Pitch"

Advertiser.COOLDOWN_HOURS = 4.0
Advertiser.BARK_COOLDOWN_HOURS = 0.5
Advertiser.AD_TTL_HOURS = 2.5
Advertiser.MAX_CONCURRENT_ADS = 3
Advertiser.MAX_ADS_PER_TICK = 2
Advertiser.BARK_MIN_DIST_SQ = 3 * 3
Advertiser.BARK_MAX_DIST_SQ = 14 * 14

Advertiser.LatestAds = Advertiser.LatestAds or {}
Advertiser._lastAdAt = Advertiser._lastAdAt or {}
Advertiser._lastBarkAt = Advertiser._lastBarkAt or {}
Advertiser._seq = tonumber(Advertiser._seq) or 0

local function worldAgeHours(override)
    if tonumber(override) ~= nil then return math.max(0, tonumber(override)) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    if sig and type(sig.GetWorldAgeHours) == "function" then
        return math.max(0, tonumber(sig.GetWorldAgeHours()) or 0)
    end
    local gt = getGameTime and getGameTime() or nil
    if gt and type(gt.getWorldAgeHours) == "function" then
        local ok, h = pcall(gt.getWorldAgeHours, gt)
        if ok and tonumber(h) then return math.max(0, tonumber(h)) end
    end
    return 0
end

local function compareAdOldest(a, b)
    local ta, tb = tonumber(a.createdAtHours) or 0, tonumber(b.createdAtHours) or 0
    if ta ~= tb then return ta < tb end
    return tostring(a.id or "") < tostring(b.id or "")
end

local function isTraderEligibleForAd(record)
    if type(record) ~= "table" then return false end
    local status = tostring(record.s or DTCommon.STATUS_READY or "READY")
    if status == tostring(DTCommon.STATUS_AWAY or "AWAY") or status == tostring(DTCommon.STATUS_RETIRED or "RETIRED") then
        return false
    end
    local ca = type(record.ca) == "table" and record.ca or {}
    if tostring(ca.lifecycleState or "") == "retired" or ca.fedUp == true then return false end
    return true
end

function Advertiser.BuildAdPitch(traderID, record, options)
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    local svc = DTCommon and DTCommon.TraderService or nil
    record = record or (svc and type(svc.GetRecord) == "function" and svc.GetRecord(traderID)) or nil
    if not record then return nil, "trader_not_found" end
    Advertiser._seq = Advertiser._seq + 1
    return Pitch.Build(traderID, record, options, Advertiser._seq, worldAgeHours(options.nowHours))
end

function Advertiser.PublishRadioAd(traderID, record, nowHours, options)
    options = type(options) == "table" and options or {}
    traderID = tostring(traderID or "")
    local now = worldAgeHours(nowHours)
    if not isTraderEligibleForAd(record) then return nil, "trader_ineligible" end
    local lastAt = tonumber(Advertiser._lastAdAt[traderID]) or -999
    if options.force ~= true and (now - lastAt) < Advertiser.COOLDOWN_HOURS then
        return nil, "ad_cooldown"
    end
    local pitch, err = Advertiser.BuildAdPitch(traderID, record, { nowHours = now })
    if not pitch then return nil, err end

    local Ephemeral = PsychopatzCore and PsychopatzCore.RadioEphemeralSignals
        or (pcall(require, "PsychopatzCore/Radio/PsychopatzRadioEphemeralSignals") and PsychopatzCore.RadioEphemeralSignals)
    if not Ephemeral or type(Ephemeral.Publish) ~= "function" then
        Advertiser.LatestAds[traderID] = pitch
        Advertiser._lastAdAt[traderID] = now
        return pitch, "ephemeral_unavailable"
    end

    local activeAds = {}
    for _, sig in ipairs(Ephemeral.List(now) or {}) do
        if sig.category == "trader_ad" and sig.id ~= ("dt:ad:" .. traderID) then
            activeAds[#activeAds + 1] = sig
        end
    end
    if #activeAds >= Advertiser.MAX_CONCURRENT_ADS then
        PC_Util.sort(activeAds, compareAdOldest)
        for i = 1, (#activeAds - Advertiser.MAX_CONCURRENT_ADS + 1) do
            Ephemeral.Remove(activeAds[i].id)
        end
    end

    local x = tonumber(record.x) or (record.ca and tonumber(record.ca.x)) or nil
    local y = tonumber(record.y) or (record.ca and tonumber(record.ca.y)) or nil
    local sigEntry, pubErr = Ephemeral.Publish({
        id = "dt:ad:" .. traderID,
        ownerModID = "DynamicTrading",
        category = "trader_ad",
        kind = "dt.trader_ad",
        title = "Trader Broadcast (" .. pitch.locationLabel .. ")",
        summary = pitch.headline,
        lines = { pitch.radioLine },
        freqKhz = pitch.freqKhz,
        x = x, y = y, global = (x == nil or y == nil),
        ttlHours = Advertiser.AD_TTL_HOURS,
        priority = 48,
        speakerNPCID = pitch.actorID,
        payload = {
            kind = "dt.trader_ad",
            traderID = traderID, actorID = pitch.actorID,
            adKind = pitch.kind, headline = pitch.headline,
            radioLine = pitch.radioLine, itemsText = pitch.itemsText,
            featuredItem = pitch.featuredItem, featuredItems = pitch.featuredItems,
            wantedText = pitch.wantedText, locationLabel = pitch.locationLabel,
        },
    }, now)
    if not sigEntry then return nil, pubErr end
    Advertiser.LatestAds[traderID] = pitch
    Advertiser._lastAdAt[traderID] = now
    return sigEntry, pitch
end

local function onlinePlayersList()
    local pcPlayers = PsychopatzCore and PsychopatzCore.Players or nil
    if pcPlayers and type(pcPlayers.GetAll) == "function" then
        local ok, list = pcall(pcPlayers.GetAll)
        if ok and type(list) == "table" and #list > 0 then return list end
    end
    if type(getOnlinePlayers) == "function" then
        local ok, list = pcall(getOnlinePlayers)
        if ok and list and type(list.size) == "function" then
            local out = {}
            for i = 0, list:size() - 1 do out[#out + 1] = list:get(i) end
            if #out > 0 then return out end
        end
    end
    if type(getSpecificPlayer) == "function" then
        local p = getSpecificPlayer(0)
        if p then return { p } end
    end
    return {}
end

function Advertiser.TryProximityBark(traderID, record, nowHours, options)
    options = type(options) == "table" and options or {}
    if not isTraderEligibleForAd(record) then return false, "trader_ineligible" end
    local pncReg = PNC and PNC.Registry or nil
    if not pncReg or type(pncReg.GetLiveZombie) ~= "function" then return false, "standalone_no_body" end
    local now = worldAgeHours(nowHours)
    local lastBark = tonumber(Advertiser._lastBarkAt[traderID]) or -999
    if options.force ~= true and (now - lastBark) < Advertiser.BARK_COOLDOWN_HOURS then
        return false, "bark_cooldown"
    end
    local npcID = tostring(record.p or record.l or (record.ca and record.ca.actorID) or "")
    if npcID == "" then return false, "no_npc_id" end
    local okB, body = pcall(pncReg.GetLiveZombie, npcID)
    if not okB or not body then return false, "body_unloaded" end
    if type(body.isDead) == "function" and select(2, pcall(body.isDead, body)) == true then return false, "body_dead" end
    local okX, bx = pcall(body.getX, body)
    local okY, by = pcall(body.getY, body)
    if not okX or not okY or not tonumber(bx) or not tonumber(by) then return false, "no_coords" end

    local players = options.players or onlinePlayersList()
    local targets = {}
    for i = 1, #players do
        local p = players[i]
        if p and type(p.getX) == "function" and type(p.getY) == "function" then
            local okPX, px = pcall(p.getX, p)
            local okPY, py = pcall(p.getY, p)
            if okPX and okPY and tonumber(px) and tonumber(py) then
                local dx, dy = tonumber(px) - tonumber(bx), tonumber(py) - tonumber(by)
                local dSq = dx * dx + dy * dy
                if dSq >= Advertiser.BARK_MIN_DIST_SQ and dSq <= Advertiser.BARK_MAX_DIST_SQ then
                    targets[#targets + 1] = p
                end
            end
        end
    end
    if #targets == 0 then return false, "no_nearby_player" end

    local pitch = Advertiser.BuildAdPitch(traderID, record, { nowHours = now })
    if not pitch then return false, "no_pitch" end
    local transport = PsychopatzCore and PsychopatzCore.Transport or nil
    local sentCount = 0
    for i = 1, #targets do
        if transport and type(transport.SendToClient) == "function" then
            transport.SendToClient(targets[i], DTCommon.MOD_ID or "DTCommon", "TraderAdvertBark", {
                traderID = traderID, actorID = pitch.actorID, npcID = npcID,
                text = pitch.barkLine, headline = pitch.headline, featuredItem = pitch.featuredItem,
            }, { immediate = not transport.HasTickLoop() })
            sentCount = sentCount + 1
        elseif type(body.Say) == "function" then
            pcall(body.Say, body, pitch.barkLine)
            sentCount = sentCount + 1
        end
    end
    if sentCount > 0 then
        Advertiser._lastBarkAt[traderID] = now
        Advertiser.LatestAds[traderID] = pitch
        return true, pitch
    end
    return false, "bark_not_sent"
end

function Advertiser.Tick(nowHours, options)
    options = type(options) == "table" and options or {}
    local svc = DTCommon and DTCommon.TraderService or nil
    if not svc or type(svc.ForEach) ~= "function" then return { published = 0, barks = 0 } end
    local now = worldAgeHours(nowHours)
    local published, barks = 0, 0
    svc.ForEach(function(traderID, record)
        if published < Advertiser.MAX_ADS_PER_TICK then
            local sig = Advertiser.PublishRadioAd(traderID, record, now, options)
            if sig then published = published + 1 end
        end
        if barks < 2 then
            local okBark = Advertiser.TryProximityBark(traderID, record, now, options)
            if okBark then barks = barks + 1 end
        end
    end)
    return { published = published, barks = barks }
end

function Advertiser.ResetForTests()
    Advertiser.LatestAds = {}
    Advertiser._lastAdAt = {}
    Advertiser._lastBarkAt = {}
    Advertiser._seq = 0
    return true
end

return Advertiser
