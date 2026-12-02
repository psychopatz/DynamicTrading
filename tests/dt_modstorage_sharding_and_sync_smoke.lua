-- Smoke test for DynamicTrading Phase 4 unified ModStorage binary sharding,
-- retired/settlement/event caps, and coalesced MP projection transport.

local T = require "tests/support/test"
T.addPackagePaths()

local serverFlag = true
local clientFlag = false
local nowMs = 1000
local worldHours = 20
local sentCommands = {}

isServer = function() return serverFlag end
isClient = function() return clientFlag end
getTimeInMillis = function() return nowMs end
getGameTime = function() return { getWorldAgeHours = function() return worldHours end } end
sendServerCommand = function(a, b, c, d)
    if type(a) == "string" then
        sentCommands[#sentCommands + 1] = { player = nil, module = a, command = b, args = c }
    else
        sentCommands[#sentCommands + 1] = { player = a, module = b, command = c, args = d }
    end
end
Events = {
    OnInitGlobalModData = { Add = function() end },
    OnSave = { Add = function() end },
    OnServerStartSaving = { Add = function() end },
    OnTick = { Add = function() end },
    OnServerCommand = { Add = function() end },
    OnCreatePlayer = { Add = function() end },
}
local modDataRoots = {}
ModData = {
    getOrCreate = function(key) modDataRoots[key] = modDataRoots[key] or {}; return modDataRoots[key] end,
    get = function(key) return modDataRoots[key] end,
    transmit = function() error("ModData.transmit must never be called in Phase 4") end,
}

local mem = T.installMemoryStorage()
require "DTCommon/00_DTCommon_Init"

local Storage = DTCommon.Storage
local Sync = DTCommon.StorageSync
local Policy = DTCommon.CoreActorPolicy
local TraderService = DTCommon.TraderService
local TraderStock = DTCommon.TraderStock
local SettlementMarket = DTCommon.SettlementMarket
local MarketEvents = DTCommon.MarketEvents
local Producer = DTCommon.MarketEventProducer

Storage.ResetForTests()

-- 1. Create traders with real virtual inventory + restock items + retiredAt preservation
local ItemRegistry = require "PsychopatzCore/Inventory/PsychopatzItemTypeRegistry"
local ItemRecord = require "PsychopatzCore/Inventory/PsychopatzItemRecord"
local beansTypeId = assert(ItemRegistry.getId("Base.CannedBeans", true))
for i = 1, 16 do
    local id = "trader:bin:" .. tostring(i)
    local _, rec = TraderService.Create({
        traderID = id,
        displayName = "Trader " .. tostring(i),
        budget = 400 + i,
        coreActor = {
            actorID = "actor:bin:" .. tostring(i),
            restockItems = { { fullType = "Base.Bandage", quantity = 3 } },
        },
    })
    local store = Storage.LoadInventory(rec)
    local item = assert(ItemRecord.new(beansTypeId, i, 0, 1, {}, 0.5))
    assert(store:add(item))
    assert(Storage.SaveInventory(rec, store))
end

-- Add 70 retired traders (cap is 64) + 1 retired with an active obligation (must survive)
for i = 1, 70 do
    local id = "trader:retired:" .. string.format("%03d", i)
    local _, rec = TraderService.Create({ traderID = id, displayName = "Retired " .. i })
    rec.ca.lifecycleState = "retired"
    rec.ca.availabilityReason = "actor_retired"
    rec.ca.retiredAt = i * 10
    if i == 1 then
        rec.obligations = { ob1 = { active = true, actorID = "actor:pinned" } }
    end
end
-- Verify Policy.Normalize preserves retiredAt
local normCa = Policy.Normalize(TraderService.GetRecord("trader:retired:050").ca)
T.equal(normCa.retiredAt, 500, "Policy.Normalize preserves retiredAt")

-- 2. Save traders to binary shards, reset memory, reload and verify
T.truthy(Storage.SaveTraders(), "SaveTraders succeeds")
local shardFiles = 0
for path in pairs(mem.files) do
    if string.find(path, "/trading/traders_", 1, true) then shardFiles = shardFiles + 1 end
end
T.truthy(shardFiles >= 8, "traders distributed across bucketed cold/hot binary shards")

Storage.ResetForTests()
T.truthy(Storage.LoadTraders(), "LoadTraders succeeds")
local reloadedTrader = assert(TraderService.GetRecord("trader:bin:5"))
T.equal(reloadedTrader.b, 405, "reloaded trader budget matches")
T.equal(reloadedTrader.ca.restock.items[1].fullType, "Base.Bandage", "WorldCatalog restock item restored")
local reloadedStore = Storage.LoadInventory(reloadedTrader)
T.equal(reloadedStore:count("Base.CannedBeans"), 5, "binary virtual inventory count survived reload")
T.truthy(TraderService.GetRecord("trader:retired:001") ~= nil, "retired trader with active obligation preserved")
T.equal(TraderService.GetRecord("trader:retired:002"), nil, "oldest unpinned retired trader pruned to cap 64")
T.truthy(TraderService.GetRecord("trader:retired:070") ~= nil, "newest retired trader kept within cap 64")

-- 2b. Bug 3c regression: mutating 1 trader's hot budget rewrites 0 cold buckets and only 1 hot bucket
local StoreManager = require "PsychopatzCore/Storage/PsychopatzStoreManager"
local commitsBefore = StoreManager.getDiagnostics().perStore[DTCommon.StorageIO.STORE_TRADERS].commits
reloadedTrader.b = 999
T.truthy(Storage.SaveTraders(), "SaveTraders after 1 hot mutation succeeds")
local commitsAfter = StoreManager.getDiagnostics().perStore[DTCommon.StorageIO.STORE_TRADERS].commits
T.equal(commitsAfter - commitsBefore, 1, "only 1 hot trader bucket committed; 0 cold buckets rewritten")
reloadedTrader.b = 405
T.truthy(Storage.SaveTraders(), "restore trader budget")

-- 2c. Dedicated Server checkpoint persists dirty traders via StoreManager.checkpoint without OnSave
reloadedTrader.b = 777
Storage.Touch()
local dsCommits = StoreManager.checkpoint("server_every_ten_minutes")
T.truthy(dsCommits >= 1, "Dedicated Server checkpoint persisted dirty trader without OnSave")
Storage.ResetForTests()
T.truthy(Storage.LoadTraders(), "LoadTraders after dedicated server checkpoint")
T.equal(TraderService.GetRecord("trader:bin:5").b, 777, "dedicated server checkpointed trader budget survived reload")
TraderService.GetRecord("trader:bin:5").b = 405
T.truthy(Storage.SaveTraders(), "restore trader budget after checkpoint test")

-- 3. Settlement markets binary persistence & PruneDestroyed
DTCommon.SettlementDirectory = {
    Get = function(id)
        if id == "set:alive" or id == "set:dead" then
            return { settlementID = id, enabled = true, regionID = "reg:1" }
        end
        return nil
    end,
}
assert(SettlementMarket.GetOrCreate("set:alive", "farm"))
assert(SettlementMarket.GetOrCreate("set:dead", "military"))
T.equal(SettlementMarket.PruneDestroyed({ ["set:alive"] = true }), 1, "pruned destroyed settlement market")
T.truthy(Storage.SaveMarketStore(), "SaveMarketStore succeeds")
Storage.ResetForTests()
T.truthy(Storage.LoadMarketStore(), "LoadMarketStore succeeds")
T.truthy(SettlementMarket.Get("set:alive") ~= nil, "alive market survived binary reload")
T.equal(SettlementMarket.Get("set:dead"), nil, "pruned market stayed deleted")

-- 4. Market events + separate conditionCooldowns (150 clear cycles do NOT saturate 128 cap!)
for i = 1, 150 do
    local sid = "set:cycle:" .. tostring(i)
    local eid = Producer.EventID(sid)
    assert(MarketEvents.RecordCooldown(eid, { type = "food_shortage", startsAt = 1, endsAt = i }))
end
T.equal(#MarketEvents.List(), 0, "cleared condition cooldowns do not occupy active events slots")
T.truthy(Storage.SaveEventStore(), "SaveEventStore succeeds")
Storage.ResetForTests()
T.truthy(Storage.LoadEventStore(), "LoadEventStore succeeds")
T.truthy(MarketEvents.GetCooldown(Producer.EventID("set:cycle:150")) ~= nil, "conditionCooldowns survived binary reload")

-- 5. Coalesced MP projection transport omits record.i and respects AntiCheatPacketRate window
sentCommands = {}
Sync.ResetForTests()
Storage.LoadTraders()
for _ = 1, 10 do Storage.Transmit() end
T.equal(#sentCommands, 0, "Transmit coalesces mutations without immediate broadcast burst")
T.equal(Sync.Flush(false), 1, "Flush emits exactly 1 coalesced packet")
T.equal(#sentCommands, 1, "1 broadcast sent for 10 mutations")
local pkt = sentCommands[1]
T.equal(pkt.command, Sync.COMMAND_PROJECTION, "uses StorageProjection command")
T.equal(pkt.args.t["trader:bin:5"].i, nil, "MP projection strictly omits raw record.i virtual inventory")
T.equal(pkt.args.t["trader:bin:5"].b, 405, "MP projection preserves trader metadata")

-- Pure MP client applies projection without touching ModData
serverFlag = false; clientFlag = true
Storage.ResetForTests()
T.truthy(Sync.OnServerCommand(DTCommon.MOD_ID, pkt.command, pkt.args), "client applied StorageProjection")
T.equal(TraderService.GetRecord("trader:bin:5").b, 405, "client reads projected trader metadata")

-- Verify ZERO DTCommon ModData keys created
for key in pairs(modDataRoots) do
    T.equal(key, "PsychopatzCore.WorldAnchor", "unexpected GlobalModData key: " .. tostring(key))
end

print("dt_modstorage_sharding_and_sync_smoke: PASS")
