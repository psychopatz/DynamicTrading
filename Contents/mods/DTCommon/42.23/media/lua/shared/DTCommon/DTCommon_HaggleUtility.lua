-- Emergent utility-weighted haggle outcome resolver for DynamicTrading (E6).
-- Delegates to PsychopatzCore.ConvoEngine.DialogueFlow.ResolveHaggleOutcome
-- (ACCEPT_DISCOUNT | COUNTER_OFFER | HOLD_FIRM | GET_ANNOYED) while preserving
-- hard non-probabilistic IsTradeLockedOut safety.
-- Works cleanly in both DT_STANDALONE (PH == nil) and DT_EXPANDED.
-- Kahlua2-safe Lua 5.1 (zero bare table.sort, zero hot-path closures).

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.Haggle = DTCommon.Haggle or {}
local Haggle = DTCommon.Haggle

local _flowMod = nil
local function getDialogueFlow()
    if _flowMod ~= nil then return _flowMod or nil end
    local mod = PsychopatzCore and PsychopatzCore.ConvoEngine and PsychopatzCore.ConvoEngine.DialogueFlow or nil
    if not mod then
        local loaded = PC_Util.optionalRequire("PsychopatzCore/ConvoEngine/DialogueFlow")
        mod = (type(loaded) == "table") and loaded or false
    end
    _flowMod = mod
    return mod or nil
end

function Haggle.ResolveEmergentOutcome(spec, session)
    spec = type(spec) == "table" and spec or {}
    local lockedOut = (spec.isTradeLockedOut == true)
        or (type(session) == "table" and (session.lockedOut == true or (tonumber(session.patience) or 1) <= 0))
    if lockedOut then
        return "GET_ANNOYED", { chosenID = "GET_ANNOYED", hardLocked = true, reason = "trade_locked_out" }
    end

    local flow = getDialogueFlow()
    if flow and type(flow.ResolveHaggleOutcome) == "function" then
        local rel = type(spec.relationship) == "table" and spec.relationship or {}
        local uCtx = {
            actor = spec.actor or spec.trader,
            axes = spec.axes,
            personality = spec.personality or (type(spec.trader) == "table" and spec.trader.personality or nil),
            traits = spec.traderTraits or (type(spec.trader) == "table" and spec.trader.traits or nil),
            role = spec.role or "trader",
            relationship = rel,
            approval = spec.approval ~= nil and spec.approval or rel.approval,
            respect = spec.respect ~= nil and spec.respect or rel.respect,
            familiarity = spec.familiarity ~= nil and spec.familiarity or rel.familiarity,
            bond = spec.bond or rel.bond,
            bondClass = spec.bondClass,
            isEstranged = spec.isEstranged == true,
            pad = spec.pad,
            padV = spec.padV,
            padA = spec.padA,
            padD = spec.padD,
            requestedDiscount = tonumber(spec.requestedDiscount) or 0.12,
            patience = (type(session) == "table" and tonumber(session.patience)) or tonumber(spec.patience),
            isTradeLockedOut = false,
            lockedOut = false,
            injured = spec.injured == true,
            hungry = spec.hungry == true,
            busy = spec.busy == true,
            tired = spec.tired == true,
            deterministicMax = spec.deterministicMax == true,
        }
        local picked, diag = flow.ResolveHaggleOutcome(uCtx, spec.seed)
        if type(picked) == "table" then
            return picked.id, diag
        end
    end
    return "HOLD_FIRM", { chosenID = "HOLD_FIRM", fallback = true }
end

return Haggle
