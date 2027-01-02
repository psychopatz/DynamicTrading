-- Transport registration, pending open queue, and entry routing for TraderConversation.
-- Kahlua2-safe Lua 5.1.
local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.TraderConversation = DTCommon.TraderConversation or {}
local Conversation = DTCommon.TraderConversation
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"

Conversation.EXTERNAL_OPENER_ID = DTCommon.TRADER_NAMESPACE or "DT.trader"
Conversation.ProviderTransports = Conversation.ProviderTransports or {}
Conversation.PendingOpens = Conversation.PendingOpens or {}

local PENDING_OPEN_MAX_ATTEMPTS = 120
local PENDING_OPEN_TICK_HOOK = false
local NON_TRADER_ROLES = {
    colonist = true, companion = true, survivor = true, looter = true,
    bandit = true, raider = true, hostile = true, family = true,
}

local function processPendingOpens()
    for key, pending in pairs(Conversation.PendingOpens) do
        pending.attempts = (tonumber(pending.attempts) or 0) + 1
        if pending.attempts > PENDING_OPEN_MAX_ATTEMPTS then
            Conversation.PendingOpens[key] = nil
        else
            local options = Context.CopyOptions(pending.options)
            options._pendingRetry = true
            if tostring(options.mode or "") == "radio" and pending.attempts >= 10 then
                options._allowRadioRecordFallback = true
            end
            local opened, reason = Conversation.Open(pending.traderID, pending.actorID, options)
            if opened ~= nil or reason ~= "core_actor_projection_pending" then
                Conversation.PendingOpens[key] = nil
            end
        end
    end
end

local function hasPendingOpens()
    for _ in pairs(Conversation.PendingOpens) do
        return true
    end
    return false
end

local function queuePendingOpen(traderID, actorID, options)
    local key = tostring(traderID) .. "|" .. tostring(actorID)
    Conversation.PendingOpens[key] = {
        traderID = tostring(traderID),
        actorID = tostring(actorID),
        options = Context.CopyOptions(options),
        attempts = 0,
    }
    if not PENDING_OPEN_TICK_HOOK then
        local tickBus = PsychopatzCore and PsychopatzCore.TickBus or nil
        if not tickBus then
            local mod = require "PsychopatzCore/Events/PC_TickBus"
            tickBus = (PsychopatzCore and PsychopatzCore.TickBus) or (type(mod) == "table" and mod.TickBus) or nil
        end
        if tickBus and type(tickBus.Subscribe) == "function" then
            tickBus.Subscribe("dtcommon.trader_conversation_open", processPendingOpens, {
                priority = 110,
                isActive = hasPendingOpens,
            })
            PENDING_OPEN_TICK_HOOK = true
        end
    end
end

function Conversation.RegisterProviderTransport(providerID, transport)
    providerID = tostring(providerID or "")
    if providerID == "" or type(transport) ~= "function" then
        return false, "conversation_transport_invalid"
    end
    Conversation.ProviderTransports[providerID] = transport
    return true, providerID
end

function Conversation.OpenForNPC(entry, player)
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = Context.TraderForNPC(npcID)
    if not traderID then return false, "trader_not_found" end
    local ca = record and record.ca or {}
    local transport = Conversation.ProviderTransports[tostring(ca.provider or "")]
    if type(transport) ~= "function" then
        return false, "physical_trader_transport_unavailable"
    end
    return transport(traderID, entry, player, {
        mode = "physical", npcID = npcID, actorID = npcID, displayName = entry and entry.name,
    })
end

local function isNonTraderEntry(entry)
    if type(entry) ~= "table" then return false end
    if entry.isCompanion == true or entry.isPlayerCompanion == true or entry.colonist == true then return true end
    if (entry.ownerKey ~= nil and tostring(entry.ownerKey) ~= "")
        or (entry.playerOwner ~= nil and tostring(entry.playerOwner) ~= "") then return true end
    local snap = type(entry.snapshot) == "table" and entry.snapshot or nil
    if snap and (snap.isCompanion == true or snap.colonist == true or snap.isPlayerCompanion == true) then return true end
    local role = string.lower(tostring(entry.npcType or entry.role or (snap and (snap.npcType or snap.role)) or ""))
    if role ~= "" and NON_TRADER_ROLES[role] == true then return true end
    return entry.isPlayerFaction == true or (snap and snap.isPlayerFaction == true) or false
end

function Conversation.CanOpenNPC(entry)
    if isNonTraderEntry(entry) then return false end
    local npcID = tostring(entry and entry.id or "")
    local traderID, record = Context.TraderForNPC(npcID)
    if not traderID then return false end
    local ca = record and record.ca or {}
    return type(Conversation.ProviderTransports[tostring(ca.provider or "")]) == "function"
end

-- Synchronous headless "/" (InlineChat) spec builder for live DTLive NPCs.
-- NEVER opens SquadStage: strictly forces sceneMode="single", fullView=false,
-- and binds the live IsoZombie body so PH InlineChat pauses & faces the NPC.
function Conversation.BuildHeadlessSpecForNPC(entry, player, opts)
    local npcID = tostring(entry and entry.id or "")
    if npcID == "" then return nil, "npc_id_required" end
    local traderID, record = Context.TraderForNPC(npcID)
    if not traderID then return nil, "trader_not_found" end
    local ca = record and record.ca or {}
    local buildOpts = {
        mode = "physical",
        headless = true,
        _allowLiveEntryFallback = true,
        entry = entry,
        character = entry and entry.zombie or nil,
        player = player,
        displayName = entry and entry.name or nil,
        provider = ca.provider or "DynamicTrading",
        providerState = ca.providerState or "live",
        sceneMode = "single",
        fullView = false,
        inline = true,
        surface = (type(opts) == "table" and opts.surface) or "inline_world",
    }
    local spec, reason = Conversation.BuildSpec(traderID, npcID, buildOpts)
    if not spec then return nil, reason end
    spec.sceneMode = "single"
    spec.fullView = false
    spec.squadMembers = nil
    spec.character = spec.character or (entry and entry.zombie or nil)
    return spec
end

function Conversation.RegisterExternalOpener(openers)
    if not openers or type(openers.Register) ~= "function" then
        return false, "conversation_opener_registry_unavailable"
    end
    return openers.Register({
        id = Conversation.EXTERNAL_OPENER_ID,
        priority = 100,
        canOpen = Conversation.CanOpenNPC,
        open = function(entry, player) return Conversation.OpenForNPC(entry, player) end,
        buildHeadlessSpec = function(entry, player, opts)
            return Conversation.BuildHeadlessSpecForNPC(entry, player, opts)
        end,
    })
end

function Conversation.SetExternalTalkMemberHandler(fn)
    Conversation._externalTalkMemberHandler = type(fn) == "function" and fn or nil
    return true
end

function Conversation.Open(traderID, actorID, options)
    options = type(options) == "table" and options or {}
    if tostring(options.mode or "") == "radio" and options.allowRadioPickup ~= false and options.radioGuardPickup ~= true then
        local rec = Context.RecordFor(traderID)
        local ca = rec and rec.ca or nil
        local leaderID = tostring((ca and ca.actorID) or (rec and rec.l) or "")
        local rosterList = type(options.roster) == "table" and options.roster or (rec and rec.m) or {}
        if leaderID ~= "" and tostring(actorID or "") == leaderID and #rosterList > 1 then
            local guardID = TraderReferral.PickRadioGuardPickup(traderID, leaderID, rosterList, options)
            if guardID and guardID ~= "" then
                local pickupOpts = Context.CopyOptions(options)
                pickupOpts.radioGuardPickup = true
                pickupOpts.allowRadioPickup = false
                pickupOpts.role = "guard"
                pickupOpts.roster = rosterList
                actorID = guardID
                options = pickupOpts
            end
        end
    end
    local spec, reason = Conversation.BuildSpec(traderID, actorID, options)
    if not spec then
        if reason == "core_actor_projection_pending" and options._pendingRetry ~= true then
            queuePendingOpen(traderID, actorID, options)
        end
        return nil, reason
    end
    local core = PsychopatzCore and PsychopatzCore.Conversation or nil
    if not core or type(core.Open) ~= "function" then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/UI/Conversation/PC_Conversation")
        core = loaded or (PsychopatzCore and PsychopatzCore.Conversation or nil)
    end
    if not core or (type(core.Open) ~= "function" and type(core.OpenInline) ~= "function") then
        return nil, "core_conversation_unavailable"
    end
    local useInline = (tostring(options.mode or "") == "radio" or options.inline == true)
        and options.fullView ~= true and type(core.OpenInline) == "function"
    if useInline then
        return core.OpenInline(spec)
    end
    if type(core.Open) ~= "function" then
        return nil, "core_conversation_unavailable"
    end
    return core.Open(spec)
end

return Conversation
