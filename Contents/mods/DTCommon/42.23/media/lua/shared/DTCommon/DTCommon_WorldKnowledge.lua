-- Thin DynamicTrading adapter over PsychopatzCore's reusable World Knowledge
-- and BroadcastDigest mechanisms (DT_STANDALONE + DT_EXPANDED parity).
-- Uses PC_RingCache for Adapter.Trace (zero table.remove shifts) and delegates
-- fact rendering to DTCommon_WorldKnowledge_Render.lua (<= 290 LOC).
DTCommon = DTCommon or {}

local Adapter = DTCommon.WorldKnowledge or {}
DTCommon.WorldKnowledge = Adapter

local loaded, Core = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzWorldKnowledge")
if not loaded or type(Core) ~= "table" then Core = nil end
local loadedRing, RingCache = pcall(require, "PsychopatzCore/Collections/PC_RingCache")
if not loadedRing or type(RingCache) ~= "table" then RingCache = nil end
local loadedDigest, CoreDigest = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzBroadcastDigest")
if not loadedDigest or type(CoreDigest) ~= "table" then CoreDigest = nil end
local Render = require "DTCommon/DTCommon_WorldKnowledge_Render"

local TraderService = DTCommon.TraderService
local Policy = DTCommon.CoreActorPolicy
local Storage = setmetatable({}, {
    __index = function(_, k)
        local s = DTCommon and DTCommon.Storage
        return s and s[k]
    end,
    __newindex = function(_, k, v)
        if DTCommon and DTCommon.Storage then DTCommon.Storage[k] = v end
    end,
})
local EventPresentation = DTCommon.MarketEventPresentation
local MAX_CONTEXT = 4
local MAX_TRACE = 64
local MAX_TEXT = 240

Adapter.VERSION = 1
Adapter.MODDATA_FIELD = "worldKnowledge"
Adapter._traceRing = Adapter._traceRing or (RingCache and RingCache.NewList(MAX_TRACE)) or nil
Adapter.Trace = Adapter.Trace or {}

local function text(value, fallback, maximum)
    if value == nil then return fallback end
    value = tostring(value)
    if value == "" then return fallback end
    maximum = tonumber(maximum) or MAX_TEXT
    return #value > maximum and string.sub(value, 1, maximum) or value
end

local function copy(value, depth)
    depth = depth or 0
    if type(value) ~= "table" or depth >= 3 then return value end
    local output = {}
    for key, item in pairs(value) do
        output[key] = copy(item, depth + 1)
    end
    return output
end

local function recordFor(value)
    if type(value) == "table" then return value end
    if not TraderService or type(TraderService.GetRecord) ~= "function" then
        return nil, "trader_service_unavailable"
    end
    local id = text(value, nil, 128)
    if not id then return nil, "trader_required" end
    local record = TraderService.GetRecord(id)
    if not record then return nil, "trader_not_found" end
    return record
end

local function traderID(value, record)
    if type(value) == "string" or type(value) == "number" then return text(value, nil, 128) end
    if type(record) == "table" then return text(record.traderID or record.id or record.t, nil, 128) end
    return nil
end

local function actorID(record)
    if not Policy or type(Policy.Get) ~= "function" then
        return nil, "core_actor_policy_unavailable"
    end
    local policy = Policy.Get(record)
    local id = text(policy and (policy.actorID or policy.actorId), nil, 128)
    if not id then return nil, "core_actor_required" end
    return id
end

local function core()
    if not Core or type(Core.Context) ~= "function" then
        return nil, "core_world_knowledge_unavailable"
    end
    return Core
end

local function addTrace(entry)
    local item = copy(entry)
    if Adapter._traceRing then
        Adapter._traceRing:Push(item)
        Adapter._traceRing:ToArray(Adapter.Trace)
    else
        Adapter.Trace[#Adapter.Trace + 1] = item
    end
end

function Adapter.Reset(options)
    if Adapter._traceRing then Adapter._traceRing:Clear() end
    Adapter.Trace = {}
    if not Core or type(Core.Reset) ~= "function" then
        return nil, "core_world_knowledge_unavailable"
    end
    return Core.Reset(options)
end

function Adapter.Publish(specification, options)
    local world = core()
    if not world then return nil, "core_world_knowledge_unavailable" end
    specification = copy(type(specification) == "table" and specification or {})
    specification.producer = specification.producer or "dynamictrading"
    return world.Publish(specification, options)
end

-- Direct DT_STANDALONE / DT_EXPANDED actor hook for Core BroadcastDigest.
function Adapter.ApplyBroadcastToTrader(trader, digestOrFact, opts)
    if not CoreDigest or type(CoreDigest.ApplyListeningReaction) ~= "function" then
        return nil, "core_broadcast_digest_unavailable"
    end
    local record, reason = recordFor(trader)
    if not record then return nil, reason end
    local id, idErr = actorID(record)
    if not id then
        id = text(record.actorID or record.actorId or record.traderID or record.id, nil, 128)
    end
    if not id then return nil, idErr or "actor_id_required" end
    local digest = type(digestOrFact) == "table" and digestOrFact or nil
    if not digest and Core and type(Core.PeekLastBroadcast) == "function" then
        local lastF = Core.PeekLastBroadcast()
        if type(lastF) == "table" then
            local p = type(lastF.payload) == "table" and lastF.payload or {}
            digest = {
                factID = lastF.factID, fact = lastF, theme = p.theme or lastF.kind,
                channel = p.channel, place = p.place, claim = p.claim, excerpt = p.excerpt,
                valence = p.valence, emotion = p.emotion, worldAgeHours = lastF.observedAt,
            }
        end
    end
    if not digest then return nil, "broadcast_fact_unavailable" end
    opts = type(opts) == "table" and copy(opts) or {}
    opts.actorID = id
    return CoreDigest.ApplyListeningReaction(record, digest, opts)
end

function Adapter.SyncMarketEvents(trader, options)
    local world = core()
    options = copy(type(options) == "table" and options or {})
    if not world then return nil, "core_world_knowledge_unavailable" end
    if not EventPresentation
        or type(EventPresentation.Summary) ~= "function"
        or type(EventPresentation.FactSpecification) ~= "function"
    then return nil, "market_event_presentation_unavailable" end
    if Storage and type(Storage.IsAuthority) == "function"
        and Storage.IsAuthority() ~= true
    then return nil, "server_authority_required" end
    local record, reason = recordFor(trader)
    if not record then return nil, reason end
    local actor, aErr = actorID(record)
    if not actor then return nil, aErr end
    local policy = Policy and type(Policy.Get) == "function" and Policy.Get(record) or {}
    local settlementID = options.settlementID or policy.currentSettlementID
        or policy.lastSettlementID or policy.homeSettlementID
    local summary, sErr = EventPresentation.Summary(settlementID, record, options)
    if not summary then return nil, sErr end
    local synced, failures = {}, {}
    for index = 1, #(summary.events or {}) do
        local event = summary.events[index]
        local specification, factReason = EventPresentation.FactSpecification(event)
        local fact, reference
        if specification then
            fact, factReason = world.Publish(specification, { now = summary.now })
        end
        if fact then
            reference, factReason = world.Acquire(actor, fact.factID, {
                authorized = true, provenance = "public",
                source = "dynamictrading:market-events", acquisitionPath = "market-events",
                confidence = 1, learnedAt = summary.now,
            })
        end
        if reference then
            synced[#synced + 1] = { factID = fact.factID, eventID = event.eventID }
        else
            failures[#failures + 1] = { eventID = event.eventID, reason = factReason or "market_event_fact_failed" }
        end
    end
    return {
        settlementID = summary.settlementID, revision = summary.revision,
        now = summary.now, activeEventCount = summary.activeEventCount,
        noNews = summary.activeEventCount == 0, facts = synced, failures = failures,
    }
end

function Adapter.Acquire(trader, factID, specification)
    local world = core()
    local record, reason = recordFor(trader)
    if not world then return nil, "core_world_knowledge_unavailable" end
    if not record then return nil, reason end
    local id, idErr = actorID(record)
    if not id then return nil, idErr end
    specification = copy(type(specification) == "table" and specification or {})
    if specification.authorized ~= true then return nil, "knowledge_authorization_required" end
    return world.Acquire(id, factID, specification)
end

function Adapter.BuildConversationContext(trader, options)
    local world = core()
    local record, reason = recordFor(trader)
    if not world then return nil, "core_world_knowledge_unavailable" end
    if not record then return nil, reason end
    local id, idErr = actorID(record)
    if not id then return nil, idErr end
    options = copy(type(options) == "table" and options or {})
    Adapter.SyncMarketEvents(trader, options)
    options.max = math.max(1, math.min(MAX_CONTEXT, math.floor(tonumber(options.max) or MAX_CONTEXT)))
    if type(options.renderFact) ~= "function" then options.renderFact = Render.Default end
    local result = world.Context(id, options)
    result.traderID = traderID(trader, record)
    result.actorID = id
    return result
end

function Adapter.Explain(trader, factID, now)
    local world = core()
    local record, reason = recordFor(trader)
    if not world then return nil, "core_world_knowledge_unavailable" end
    if not record then return nil, reason end
    local id, idErr = actorID(record)
    if not id then return nil, idErr end
    local explanation, expErr = world.Explain(id, factID, now)
    if not explanation then return nil, expErr end
    local fact = (world.Ledger and type(world.Ledger.Peek) == "function")
        and world.Ledger.Peek(world.LedgerState, factID)
        or (world.Ledger and type(world.Ledger.Get) == "function" and world.Ledger.Get(world.LedgerState, factID))
        or nil
    if fact then
        explanation.subject = copy(fact.subject)
        explanation.location = copy(fact.location)
        explanation.expiresAt = fact.expiresAt
        explanation.payload = copy(fact.payload)
    end
    return explanation
end

function Adapter.Propagate(fromTrader, toTrader, options)
    local world = core()
    local source, reason = recordFor(fromTrader)
    if not world then return nil, "core_world_knowledge_unavailable" end
    if not source then return nil, reason end
    local target, tErr = recordFor(toTrader)
    if not target then return nil, tErr end
    local fromID, fErr = actorID(source)
    if not fromID then return nil, fErr end
    local toID, toErr = actorID(target)
    if not toID then return nil, toErr end
    options = copy(type(options) == "table" and options or {})
    if options.authorized ~= true then
        addTrace({ accepted = false, reason = "propagation_authorization_required",
            fromTraderID = traderID(fromTrader, source), toTraderID = traderID(toTrader, target) })
        return nil, "propagation_authorization_required"
    end
    if options.channel ~= "conversation" and options.channel ~= "radio" then
        addTrace({ accepted = false, reason = "propagation_channel_invalid",
            fromTraderID = traderID(fromTrader, source), toTraderID = traderID(toTrader, target) })
        return nil, "propagation_channel_invalid"
    end
    options.max = math.max(1, math.min(3, math.floor(tonumber(options.max) or 3)))
    options.source = options.source or ("dynamictrading:" .. options.channel)
    options.acquisitionPath = options.acquisitionPath or options.channel
    options.provenance = options.provenance or (options.channel == "radio" and "radio" or "told")
    local transferred, shareReason = world.Share(fromID, toID, options)
    addTrace({ accepted = transferred ~= nil, reason = shareReason,
        fromTraderID = traderID(fromTrader, source), toTraderID = traderID(toTrader, target),
        fromActorID = fromID, toActorID = toID, factIDs = transferred and copy(transferred) or {} })
    return transferred, shareReason
end

function Adapter.Save(options)
    local world = core()
    if not world then return nil, "core_world_knowledge_unavailable" end
    if Storage and type(Storage.IsAuthority) == "function" and Storage.IsAuthority() ~= true then
        return nil, "server_authority_required"
    end
    if type(world.Save) ~= "function" then return nil, "core_world_knowledge_save_unavailable" end
    return world.Save(options)
end

function Adapter.Load(options)
    local world = core()
    if not world then return nil, "core_world_knowledge_unavailable" end
    if type(world.Load) ~= "function" then return false, "core_world_knowledge_load_unavailable" end
    return world.Load(options)
end

return Adapter
