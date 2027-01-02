-- Physical SquadStage roster, portrait, and guard preview-weapon builder.
-- Loaded ONLY for in-person/full SquadStage conversations (never on radio calls).
-- Kahlua2-safe Lua 5.1.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
local PC_Log = require "PsychopatzCore/Runtime/PC_Log"
DTCommon = DTCommon or {}
DTCommon.TraderConvoSquad = DTCommon.TraderConvoSquad or {}

local Squad = DTCommon.TraderConvoSquad
local CoreClient = require "PsychopatzCore/World/SurvivorWorld/PC_SurvivorWorldClient"
local TraderReferral = require "DTCommon/DTCommon_TraderReferral"
local Context = require "DTCommon/Conversation/DTCommon_TraderConvoContext"
local SquadLifecycle = require "DTCommon/Conversation/DTCommon_TraderConvoSquad_Lifecycle"

local MAX_SQUAD_STAGE_MEMBERS = 12
local GUARD_WEAPON_POOL = {
    { fullType = "Base.HuntingRifle", pose = "firearm" },
    { fullType = "Base.Shotgun", pose = "firearm" },
    { fullType = "Base.Pistol", pose = "handgun" },
    { fullType = "Base.AssaultRifle", pose = "firearm" },
    { fullType = "Base.BaseballBat", pose = "2handed" },
}
local GUARD_WEAPON_CACHE = {}
local GUARD_WEAPON_WARNED = {}
local DescriptorSupport = nil

local function presentationModule()
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    if pres then return pres end
    local loaded = require "DTCommon/DTCommon_TraderPresentation"
    return (type(loaded) == "table") and loaded or nil
end

function Squad.ResolveMemberName(traderID, memberID, record, isLeader, provider)
    local pres = presentationModule()
    if pres and type(pres.FormatPublicLabel) == "function" then
        return pres.FormatPublicLabel(traderID, memberID, record, {
            fallback = "Stranger",
            provider = provider,
        })
    end
    local knowledge = TraderReferral.GetKnowledge(memberID)
    return TraderReferral.FormatPublicLabel(nil, false, knowledge, { fallback = "Stranger" }), false
end

local function createItemViaCore(fullType)
    if DescriptorSupport == nil then
        local mod = PC_Util.optionalRequire("PsychopatzCore/UI/Components/PC_PortraitPanel_DescriptorSupport")
        DescriptorSupport = (type(mod) == "table") and mod or false
    end
    if DescriptorSupport and type(DescriptorSupport.CreateItem) == "function" then
        local ok, item = pcall(DescriptorSupport.CreateItem, fullType)
        if ok and item then return item end
    end
    if type(instanceItem) == "function" then
        local ok, item = pcall(instanceItem, fullType)
        if ok and item then return item end
    end
    if InventoryItemFactory and type(InventoryItemFactory.CreateItem) == "function" then
        local ok, item = pcall(InventoryItemFactory.CreateItem, fullType)
        if ok and item then return item end
    end
    return nil
end

local function deterministicHash(value)
    local text = tostring(value or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return hash
end

local function createGuardPreviewWeapon(actorKey)
    local idx = (deterministicHash(actorKey) % #GUARD_WEAPON_POOL) + 1
    local entry = GUARD_WEAPON_POOL[idx]
    local item = GUARD_WEAPON_CACHE[entry.fullType]
    if item == nil then
        item = createItemViaCore(entry.fullType) or false
        GUARD_WEAPON_CACHE[entry.fullType] = item
        if item == false and not GUARD_WEAPON_WARNED[entry.fullType] then
            GUARD_WEAPON_WARNED[entry.fullType] = true
            PC_Log.Raw("[DT][WARN] guard_preview_weapon_unavailable type=" .. tostring(entry.fullType))
        end
    end
    if item == false then return nil, nil end
    return item, entry.pose
end

function Squad.BuildMembers(traderID, record, roster, activeActorID, options)
    local ca = record and record.ca or {}
    local leaderID = tostring(ca.actorID or record and record.l or activeActorID or "")
    local provider = options and options.provider or ca.provider or "Core"
    local ordered, seen = {}, {}
    local function push(id)
        local key = tostring(id or "")
        if key == "" or seen[key] or #ordered >= MAX_SQUAD_STAGE_MEMBERS then return end
        local proj = Context.ResolveActorReference(key)
        local portraitSpec = proj and CoreClient and CoreClient.GetPortraitSpec
            and CoreClient.GetPortraitSpec(proj) or nil
        if not portraitSpec then return end
        seen[key] = true
        local isLeader = (leaderID ~= "" and key == leaderID)
        local internalRole = isLeader and "merchant" or tostring(proj and proj.role or "guard")
        local memberKnowledge = TraderReferral.GetKnowledge(key)
        local akClient = PsychopatzCore and PsychopatzCore.ActorKnowledgeClient or nil
        if not memberKnowledge and (not options or options.skipKnowledgeRequest ~= true)
            and akClient and type(akClient.Request) == "function"
        then
            pcall(akClient.Request, key)
        end
        local name = Squad.ResolveMemberName(traderID, key, record, isLeader, provider)
        local plateRole = ""
        if memberKnowledge and memberKnowledge.roleKnown == true then
            local rawLabel = memberKnowledge.knownRoleLabel
            if rawLabel and rawLabel ~= "" then
                plateRole = tostring(rawLabel)
            elseif internalRole == "guard" or internalRole == "caravan_guard" then
                plateRole = "Guard"
            elseif internalRole == "merchant" or internalRole == "trader" then
                plateRole = "Merchant"
            end
        end
        local baseName = (memberKnowledge and memberKnowledge.nameKnown == true
            and memberKnowledge.knownName) or "Stranger"
        if not (memberKnowledge and memberKnowledge.nameKnown == true)
            and memberKnowledge and memberKnowledge.nicknameKnown == true
            and memberKnowledge.knownNickname
        then
            baseName = memberKnowledge.knownNickname
        end
        local rel = Context.ResolveRelationshipFrom(proj, record, options)
        local memberPortrait = {}
        for k, v in pairs(portraitSpec) do memberPortrait[k] = v end
        if not isLeader and not memberPortrait.previewHandItems then
            local weaponItem, weaponPose = createGuardPreviewWeapon(key)
            if weaponItem and weaponPose then
                memberPortrait.previewHandItems = { primary = weaponItem }
                memberPortrait.previewWeaponPose = weaponPose
                local approval = tonumber(rel and rel.approval) or 0
                local trust = tonumber(rel and rel.trust) or 0
                memberPortrait.previewWeaponStance = (approval <= -15 or trust <= -10 or (rel and rel.hostile == true))
                    and "aim" or "idle"
            end
        end
        local memberRow = {
            actorID = key,
            role = plateRole,
            internalRole = internalRole,
            isLeader = isLeader,
            displayName = baseName,
            publicLabel = name,
            relationship = rel,
            portraitSpec = memberPortrait,
        }
        ordered[#ordered + 1] = SquadLifecycle.HydrateMember(memberRow, traderID, record, proj)
    end
    if leaderID ~= "" then push(leaderID) end
    if activeActorID and tostring(activeActorID) ~= leaderID then push(activeActorID) end
    for i = 1, #(roster or {}) do push(roster[i]) end
    return ordered
end

function Squad.BuildSceneTitle(traderID, record, ca, knowledge, faction, provider)
    local leaderID = tostring(ca.actorID or record and record.l or "")
    local leaderName, leaderKnown = nil, false
    local pres = presentationModule()
    if pres and type(pres.ResolvePublicName) == "function" then
        leaderName, leaderKnown = pres.ResolvePublicName(traderID, leaderID, record, {
            fallback = "Stranger",
            includeRole = false,
            provider = provider,
        })
    end
    if knowledge and knowledge.factionKnown == true
        and type(faction and faction.factionName) == "string" and faction.factionName ~= ""
    then
        return string.upper(faction.factionName)
    elseif leaderKnown and leaderName and leaderName ~= "" then
        return string.upper(leaderName) .. " - CARAVAN"
    end
    return "ENCOUNTER"
end

return Squad
