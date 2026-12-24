-- Dynamic Trading's provider-neutral trader and guard member builder.
-- Reads canonical actor archetypes directly from PsychopatzCore.Actors.Archetypes
-- (no duplicate DEFINITIONS tables or wrapper preset IDs).

DTCommon = DTCommon or {}
DTCommon.TraderPresets = DTCommon.TraderPresets or {}

local Presets = DTCommon.TraderPresets
local ACTOR_IDENTITY_EXTENSION = "PsychopatzCore.ActorIdentity"
local EXT_TRADE = "dt.trade"

Presets.SCHEMA_VERSION = 2
Presets.MIN_MEMBER_COUNT = 1
Presets.MAX_MEMBER_COUNT = 24
Presets.DEFAULT_MEMBER_COUNT = 3
Presets.DEFAULT_TRADER_ARCHETYPE = "general"
Presets.GUARD_ARCHETYPES = { "guard.shotgun", "guard.sidearm" }

local function _sortByID(a, b)
    return tostring(a.id) < tostring(b.id)
end

local function safeSort(list, cmp)
    local sorter = PsychopatzCore and PsychopatzCore.Util and PsychopatzCore.Util.sort
    if type(sorter) == "function" then
        sorter(list, cmp)
    else
        table.sort(list, cmp)
    end
    return list
end

local function coreArchetypes()
    local actors = PsychopatzCore and PsychopatzCore.Actors or nil
    if not actors then
        local ok, loaded = pcall(require, "PsychopatzCore/Actors/PsychopatzActors")
        if ok then actors = loaded end
    end
    return actors and actors.Archetypes or nil
end

local function ensureCoreBuiltins()
    return coreArchetypes()
end

local function safePrefix(value)
    value = tostring(value or "dynamic_trading")
    value = string.gsub(value, "[^%w_:%-%.]", "_")
    if #value > 44 then value = string.sub(value, 1, 44) end
    return value
end

local function resolveTraderArchetypeID(archetypeOverride, seed, settlementProfileID)
    if type(archetypeOverride) == "table" and archetypeOverride.id then
        return string.lower(tostring(archetypeOverride.id))
    end
    if type(archetypeOverride) == "string" and archetypeOverride ~= "" then
        return string.lower(archetypeOverride)
    end
    local dtArch = rawget(DTCommon, "TraderArchetypes")
    if dtArch and type(dtArch.PickForSeed) == "function" and seed then
        local picked = dtArch.PickForSeed(seed, settlementProfileID)
        if picked and picked.id then return tostring(picked.id) end
    end
    return Presets.DEFAULT_TRADER_ARCHETYPE
end

function Presets.Get(archetypeID)
    local reg = ensureCoreBuiltins()
    if not reg or type(reg.Get) ~= "function" then return nil end
    return reg:Get(string.lower(tostring(archetypeID or "")))
end

function Presets.List()
    local reg = ensureCoreBuiltins()
    local output = {}
    if not reg or type(reg.ListByExtension) ~= "function" then return output end
    local seen = {}
    local traders = reg:ListByExtension(EXT_TRADE)
    for i = 1, #traders do
        local def = traders[i]
        seen[def.id] = true
        output[#output + 1] = {
            id = def.id,
            role = def.role or "trader",
            visualProfile = def.visualProfile,
        }
    end
    for i = 1, #Presets.GUARD_ARCHETYPES do
        local gid = Presets.GUARD_ARCHETYPES[i]
        if not seen[gid] then
            local gdef = reg:Get(gid)
            if gdef then
                seen[gid] = true
                output[#output + 1] = {
                    id = gdef.id,
                    role = gdef.role or "guard",
                    visualProfile = gdef.visualProfile,
                }
            end
        end
    end
    return safeSort(output, _sortByID)
end

function Presets.ArchetypeIDForMember(memberIndex, traderArchetypeID)
    memberIndex = math.max(1, math.floor(tonumber(memberIndex) or 1))
    if memberIndex == 1 then
        return string.lower(tostring(traderArchetypeID or Presets.DEFAULT_TRADER_ARCHETYPE))
    end
    if memberIndex % 2 == 0 then return "guard.shotgun" end
    return "guard.sidearm"
end

local FALLBACK_FEMALE = {
    "Clara", "Elena", "Hannah", "Maya", "Nora", "Rachel", "Tessa", "Valerie",
}
local FALLBACK_MALE = {
    "Arthur", "Caleb", "Evan", "Gideon", "Jonah", "Marcus", "Owen", "Victor",
}
local FALLBACK_SURNAMES = {
    "Bennett", "Brooks", "Carter", "Dawson", "Ellis", "Foster",
    "Grant", "Hayes", "Keller", "Mercer", "Parker", "Sutton",
}

local function hashText(value)
    local h = 2166136261
    local text = tostring(value or "")
    for i = 1, #text do
        h = ((h * 16777619) + string.byte(text, i)) % 2147483647
    end
    return h
end

local function generateIdentity(archetypeID, identitySeed, actorID)
    local seedKey = tostring(identitySeed or "") .. "|" .. tostring(actorID or "")
    local gender = (hashText(seedKey .. ":gender") % 2 == 0) and "female" or "male"
    local isFemale = gender == "female"
    local fullName
    local content = PsychopatzCore and PsychopatzCore.Content or nil
    if not (content and type(content.GenerateName) == "function") then
        local ok, loaded = pcall(require, "PsychopatzCore/Content/PsychopatzDeterministicContent")
        if ok and type(loaded) == "table" and type(loaded.GenerateName) == "function" then
            content = loaded
        end
    end
    if content and type(content.GenerateName) == "function" then
        fullName = content.GenerateName({
            saveSeed = tostring(identitySeed or archetypeID),
            identitySeed = tostring(actorID or identitySeed or archetypeID),
            isFemale = isFemale,
            gender = gender,
            archetypeID = tostring(archetypeID or "general"),
            namespace = "dt.trader",
        })
    else
        local firstPool = isFemale and FALLBACK_FEMALE or FALLBACK_MALE
        local first = firstPool[(hashText(seedKey .. ":first") % #firstPool) + 1]
        local last = FALLBACK_SURNAMES[(hashText(seedKey .. ":last") % #FALLBACK_SURNAMES) + 1]
        fullName = first .. " " .. last
    end
    local forename, surname = string.match(tostring(fullName or ""), "^(%S+)%s+(.+)$")
    forename = forename or "Alex"
    surname = surname or "Reed"
    return {
        schemaVersion = 1,
        identitySeed = identitySeed,
        archetypeID = tostring(archetypeID or "general"),
        forename = forename,
        surname = surname,
        displayName = forename .. " " .. surname,
        gender = gender,
    }
end

function Presets.Resolve(archetypeID, memberIndex, identitySeed, actorID, archetypeOverride, settlementProfileID, options)
    local reg = ensureCoreBuiltins()
    if not reg or type(reg.ResolvePlan) ~= "function" then
        return nil, "core_archetype_registry_unavailable"
    end
    options = type(options) == "table" and options or {}
    memberIndex = math.max(1, math.floor(tonumber(memberIndex) or 1))
    local resolvedID = string.lower(tostring(archetypeID or ""))
    if memberIndex == 1 and (resolvedID == "" or resolvedID == "trader") then
        resolvedID = resolveTraderArchetypeID(archetypeOverride, actorID or identitySeed, settlementProfileID)
    elseif resolvedID == "" then
        resolvedID = Presets.ArchetypeIDForMember(memberIndex, nil)
    end
    local generatedIdentity = generateIdentity(resolvedID, identitySeed, actorID)
    local rolledTraits = nil
    pcall(require, "DTCommon/DTCommon_TradeTraits")
    local coreTraits = PsychopatzCore and PsychopatzCore.ActorTraits or nil
    if not coreTraits then
        local okT, loadedT = pcall(require, "PsychopatzCore/Actors/PsychopatzActorTraits")
        if okT and type(loadedT) == "table" then coreTraits = loadedT end
    end
    if coreTraits and type(coreTraits.Generate) == "function" then
        rolledTraits = coreTraits.Generate(identitySeed, {
            groups = { "trade_style", "trade_temperament", "trade_focus" },
        })
    end
    local roleHint = (memberIndex == 1) and "trader" or "guard"
    local corePlan, planErr = reg:ResolvePlan(resolvedID, {
        actorId = actorID,
        identitySeed = identitySeed,
        identity = generatedIdentity,
        factionType = options.factionType or DTCommon.TRADER_PROFILE_ID or "DT.trader",
        factionRole = roleHint,
        traits = rolledTraits,
        worldAgeHours = options.worldAgeHours,
        groupUsed = options.groupUsed,
    })
    if not corePlan then
        return nil, planErr or "archetype_not_found"
    end
    local coreDef = corePlan.definition or {}
    local role = (memberIndex == 1) and "trader" or (coreDef.role or "guard")
    local identity = corePlan.identity or {}
    return {
        schemaVersion = Presets.SCHEMA_VERSION,
        role = role,
        actorID = tostring(actorID or ""),
        identitySeed = identitySeed,
        identity = identity,
        isFemale = tostring(identity.gender or ""):lower() == "female",
        archetypeID = corePlan.archetypeID,
        coreArchetypeID = corePlan.archetypeID,
        tacticalClass = "neutral",
        visualProfile = coreDef.visualProfile,
        appearance = corePlan.appearance,
        traits = rolledTraits,
        startingItems = corePlan.starterItems,
        inventoryAuthority = "canonical",
        equipment = corePlan.equipment,
        weaponMode = corePlan.weaponMode,
        source = {
            ownerMod = "DynamicTrading",
            archetypeID = corePlan.archetypeID,
            presetVersion = Presets.SCHEMA_VERSION,
        },
    }
end

function Presets.BuildMembers(spec)
    spec = type(spec) == "table" and spec or {}
    local count = math.max(
        Presets.MIN_MEMBER_COUNT,
        math.min(
            Presets.MAX_MEMBER_COUNT,
            math.floor(tonumber(spec.memberCount) or Presets.DEFAULT_MEMBER_COUNT)
        )
    )
    local seed = spec.seed or (spec.generation and spec.generation.seed)
        or spec.actorPrefix or "dynamic_trading"
    local prefix = safePrefix(spec.actorPrefix or spec.requestID or "dt:trader")
    local memberSpecs = {}
    local actorIDs = {}
    local traderArchID = resolveTraderArchetypeID(
        spec.archetype or spec.specialty,
        seed,
        spec.settlementProfileID
    )
    local groupUsed = { outfits = {}, weapons = {}, bags = {} }
    for index = 1, count do
        local actorID = type(spec.actorIDs) == "table" and spec.actorIDs[index] or nil
        actorID = tostring(actorID or (prefix .. ":member:" .. tostring(index)))
        local archID = Presets.ArchetypeIDForMember(index, traderArchID)
        local memberSeed = tostring(seed) .. ":" .. archID .. ":" .. tostring(index)
        local member, reason = Presets.Resolve(
            archID, index, memberSeed, actorID,
            (index == 1) and traderArchID or nil,
            spec.settlementProfileID,
            {
                worldAgeHours = spec.worldAgeHours,
                groupUsed = groupUsed,
            }
        )
        if not member then return nil, reason end
        member.extensions = member.extensions or {}
        local provider = tostring(spec.providerID or spec.provider or "")
        member.extensions[ACTOR_IDENTITY_EXTENSION] = {
            canonicalActorID = actorID,
            providerID = provider ~= "" and provider or nil,
            presenceState = provider == "DTAbstract" and "abstract" or nil,
            project = true,
            capabilities = {
                conversation = true,
                [DTCommon.TRADE_CAPABILITY or "DT.trade"] = true,
            },
        }
        actorIDs[index] = actorID
        memberSpecs[index] = member
    end
    return {
        schemaVersion = Presets.SCHEMA_VERSION,
        seed = seed,
        actorIDs = actorIDs,
        memberSpecs = memberSpecs,
    }
end

return Presets
