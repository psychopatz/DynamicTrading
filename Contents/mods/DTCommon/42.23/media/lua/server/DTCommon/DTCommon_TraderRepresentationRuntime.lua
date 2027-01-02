-- Owner: DTCommon.TraderRepresentationRuntime
-- Responsibility: Bounded representation switching for non-native-physical trader actors.
-- Public API: MaterializeTrader, DematerializeTrader, Tick, HasSwitchableTraders

if PsychopatzCore and PsychopatzCore.RuntimeRole
    and type(PsychopatzCore.RuntimeRole.AllowsServerCode) == "function"
    and not PsychopatzCore.RuntimeRole.AllowsServerCode()
then return end

DTCommon = DTCommon or {}
DTCommon.TraderRepresentationRuntime = DTCommon.TraderRepresentationRuntime or {}

local Runtime = DTCommon.TraderRepresentationRuntime
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local RuntimeRole = (PsychopatzCore and PsychopatzCore.RuntimeRole) or require "PsychopatzCore/Runtime/PC_RuntimeRole"
local Players = (PsychopatzCore and PsychopatzCore.Players) or require "PsychopatzCore/Runtime/PC_Players"
local Providers = DTCommon.TraderProviders or require "DTCommon/DTCommon_TraderProviderRegistry"
local Service = DTCommon.TraderService
local World = DTCommon.TraderWorld or require "DTCommon/DTCommon_TraderWorld"

Runtime.MATERIALIZE_RADIUS = 60
Runtime.DEMATERIALIZE_RADIUS = 90
Runtime.CHECK_INTERVAL_MS = 2000

local _playerX, _playerY, _playerCount = {}, {}, 0
local _cachedProvRev, _cachedHasProv = -1, false
local _cachedTraderRev, _cachedTraderProvRev, _cachedHasTrader = -1, -1, false
local _tickNow, _tickSummary, _tickMatSq, _tickDematSq = 0, nil, 3600, 8100

local function worldAge(value)
    value = tonumber(value)
    if value ~= nil then return math.max(0, value) end
    local sig = PsychopatzCore and PsychopatzCore.EngineSignals or nil
    return (sig and type(sig.GetWorldAgeHours) == "function") and sig.GetWorldAgeHours() or PC_Util.worldAgeHours()
end

local function allowsServerCode()
    local role = (PsychopatzCore and PsychopatzCore.RuntimeRole) or RuntimeRole
    if role and type(role.HasServerAuthority) == "function" then return role.HasServerAuthority() == true end
    return not (role and type(role.AllowsServerCode) == "function") or role.AllowsServerCode() == true
end

local function collectPlayerCoord(player)
    local px = player and player.getX and tonumber(player:getX()) or nil
    local py = player and player.getY and tonumber(player:getY()) or nil
    if px and py then
        _playerCount = _playerCount + 1
        _playerX[_playerCount], _playerY[_playerCount] = px, py
    end
end

local function nearestDistSq(position)
    if type(position) ~= "table" or _playerCount == 0 then return math.huge end
    local tx, ty = tonumber(position.x), tonumber(position.y)
    if not tx or not ty then return math.huge end
    local best = math.huge
    for i = 1, _playerCount do
        local dx, dy = _playerX[i] - tx, _playerY[i] - ty
        local dSq = dx * dx + dy * dy
        if dSq < best then best = dSq end
    end
    return best
end

local function recordFor(traderID)
    local svc = DTCommon.TraderService or Service
    return svc and svc.GetRecord and svc.GetRecord(tostring(traderID or "")) or nil
end

local function providerFor(record)
    local policy = record and record.ca or nil
    local id = policy and policy.provider or nil
    return id and Providers.Get(id) or nil, id, policy
end

local function hasSwitchableProvider()
    local rev = tonumber(Providers.Revision) or 0
    if rev == _cachedProvRev then return _cachedHasProv end
    local found = false
    local list = type(Providers.ListReadOnly) == "function" and Providers.ListReadOnly() or Providers.List()
    for i = 1, #list do
        local def = list[i]
        if def and def.enabled ~= false
            and (type(def.materializeTrader) == "function"
                or type(def.dematerializeTrader) == "function"
                or type(def.recoverMissingBody) == "function")
        then found = true; break end
    end
    _cachedProvRev, _cachedHasProv = rev, found
    return found
end

function Runtime.HasSwitchableTraders()
    if not hasSwitchableProvider() then return false end
    local storage = DTCommon and DTCommon.Storage or nil
    local data = storage and type(storage.GetData) == "function" and storage.GetData() or nil
    if type(data) ~= "table" or type(data.t) ~= "table" then return false end
    local tRev, pRev = tonumber(data.r) or 0, tonumber(Providers.Revision) or 0
    if tRev == _cachedTraderRev and pRev == _cachedTraderProvRev then return _cachedHasTrader end
    local found = false
    for _, record in pairs(data.t) do
        local prov, _, pol = providerFor(record)
        if prov and pol and (prov.kind ~= "physical" or tostring(pol.returnProviderID or "") ~= "") then
            found = true; break
        end
    end
    _cachedTraderRev, _cachedTraderProvRev, _cachedHasTrader = tRev, pRev, found
    return found
end

local function positionFor(provider, traderID, record, now)
    if not provider or type(provider.getPosition) ~= "function" then return nil, "provider_position_unavailable" end
    local ok, position, reason = pcall(provider.getPosition, traderID, record, now)
    if not ok then return nil, tostring(position) end
    return position, reason
end

function Runtime.MaterializeTrader(traderID, options)
    options = type(options) == "table" and options or {}
    local record = recordFor(traderID)
    if not record then return nil, "trader_not_found" end
    local current, currentID = providerFor(record)
    if not current then return nil, "current_provider_unavailable" end
    if current.kind == "physical" then return nil, "already_physical" end

    local target = Providers.Select("materializeTrader", {
        traderID = traderID, record = record, fromProvider = currentID,
    })
    if not target or target.id == currentID then return nil, "physical_provider_unavailable" end

    local request = {}
    for key, value in pairs(options) do request[key] = value end
    request.returnProviderID = currentID
    if request.position == nil then
        local position = positionFor(current, traderID, record, request.now)
        if position then request.position = position end
    end
    _cachedTraderRev = -1
    return target.materializeTrader(traderID, request)
end

function Runtime.DematerializeTrader(traderID, options)
    options = type(options) == "table" and options or {}
    local record = recordFor(traderID)
    if not record then return nil, "trader_not_found" end
    local current, _, policy = providerFor(record)
    if not current or current.kind ~= "physical" then return nil, "trader_not_physical" end
    local returnProviderID = tostring(options.returnProviderID or policy.returnProviderID or "")
    if returnProviderID == "" then return nil, "native_physical_representation" end
    if type(current.dematerializeTrader) ~= "function" then return nil, "dematerialize_capability_unavailable" end

    local request = {}
    for key, value in pairs(options) do request[key] = value end
    request.returnProviderID = returnProviderID
    local actor, result = current.dematerializeTrader(traderID, request)
    if actor then
        local returnProvider = Providers.Get(returnProviderID)
        local position = type(result) == "table" and (result.position or result.finalPosition) or nil
        if returnProvider and type(returnProvider.rebaseMovement) == "function" and type(position) == "table" then
            local ok, rebased, rebaseReason = pcall(returnProvider.rebaseMovement, traderID, record, {
                position = position, now = request.now, reason = request.reason,
            })
            if not ok or rebased == false or rebased == nil then
                return nil, ok and (rebaseReason or "return_provider_rebase_failed") or tostring(rebased)
            end
        end
    end
    _cachedTraderRev = -1
    return actor, result
end

local function visitTraderRepresentation(traderID, record)
    local provider, _, policy = providerFor(record)
    if not provider or not policy then return end
    local returnID = tostring(policy.returnProviderID or "")
    if provider.kind == "physical" and returnID == "" then return end

    if provider.kind == "physical" and returnID ~= "" and type(provider.recoverMissingBody) == "function" then
        local recovered, reason = provider.recoverMissingBody(traderID, { now = _tickNow, returnProviderID = returnID })
        if recovered and reason == "recovered_missing_body" then
            _tickSummary.recovered = _tickSummary.recovered + 1
            provider, _, policy = providerFor(record)
            returnID = tostring(policy and policy.returnProviderID or "")
        end
    end

    local distSq = nearestDistSq(positionFor(provider, traderID, record, _tickNow))
    _tickSummary.checked = _tickSummary.checked + 1
    if provider and provider.kind ~= "physical" and distSq <= _tickMatSq then
        if Runtime.MaterializeTrader(traderID, { now = _tickNow, reason = "dt_nearby_materialize" }) then
            _tickSummary.materialized = _tickSummary.materialized + 1
        end
    elseif provider and provider.kind == "physical" and returnID ~= "" and distSq > _tickDematSq then
        if Runtime.DematerializeTrader(traderID, { now = _tickNow, reason = "dt_out_of_range_dematerialize" }) then
            _tickSummary.dematerialized = _tickSummary.dematerialized + 1
        end
    end
end

function Runtime.Tick(now)
    local summary = { checked = 0, materialized = 0, dematerialized = 0, recovered = 0 }
    local svc = DTCommon.TraderService or Service
    if not svc or type(svc.ForEach) ~= "function" then summary.skipped = "trader_service_unavailable"; return summary end
    if not hasSwitchableProvider() then summary.skipped = "no_switchable_provider"; return summary end
    _playerCount = 0
    local corePlayers = (PsychopatzCore and PsychopatzCore.Players) or Players
    if corePlayers and type(corePlayers.ForEachAuthorityPlayer) == "function" then
        corePlayers.ForEachAuthorityPlayer(collectPlayerCoord)
    end
    PC_Util.clearArray(_playerX, _playerCount + 1)
    PC_Util.clearArray(_playerY, _playerCount + 1)
    local matR, dematR = tonumber(Runtime.MATERIALIZE_RADIUS) or 60, tonumber(Runtime.DEMATERIALIZE_RADIUS) or 90
    _tickNow, _tickSummary, _tickMatSq, _tickDematSq = worldAge(now), summary, matR * matR, dematR * dematR
    svc.ForEach(visitTraderRepresentation)
    _tickSummary = nil
    return summary
end

local function isRepresentationActive() return allowsServerCode() and Runtime.HasSwitchableTraders() end
local function onTick() if allowsServerCode() then Runtime.Tick(worldAge()) end end

if allowsServerCode() and not Runtime.TickHookRegistered then
    local tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (require "PsychopatzCore/Events/PC_TickBus").TickBus
    if tickBus and type(tickBus.Subscribe) == "function" then
        Runtime.TickHookRegistered = true
        tickBus.Subscribe("dtcommon.trader_representation", onTick, {
            priority = 152, intervalMs = Runtime.CHECK_INTERVAL_MS, isActive = isRepresentationActive,
        })
    end
end

return Runtime
