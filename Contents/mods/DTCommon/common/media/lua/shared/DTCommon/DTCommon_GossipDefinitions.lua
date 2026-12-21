-- Self-registering DynamicTrading market gossip definitions on top of
-- PsychopatzCore.Gossip (inflation, deflation, and player market-crash rumors).
-- Kahlua2-safe Lua 5.1, zero bare table.sort.

local okGossip, Gossip = pcall(require, "PsychopatzCore/WorldKnowledge/PsychopatzGossip")
if not okGossip or type(Gossip) ~= "table" then
    Gossip = PsychopatzCore and PsychopatzCore.Gossip or nil
end

DTCommon = DTCommon or {}
DTCommon.Gossip = DTCommon.Gossip or {}

local DTGossip = DTCommon.Gossip

local EVENT_TO_GOSSIP_TOPIC = {
    item_glut = "dt.market.item_crash",
    item_shortage = "dt.market.item_inflation",
    category_surplus = "dt.market.category_crash",
    category_shortage = "dt.market.category_inflation",
}

local function hasCulprit(ctx)
    return type(ctx) == "table" and type(ctx.culprit) == "string" and ctx.culprit ~= ""
end

local function installDefinitions()
    if DTGossip._installed or not Gossip or type(Gossip.RegisterTemplate) ~= "function" then
        return DTGossip._installed == true
    end

    Gossip.RegisterTopic("dt.market.item_crash", {
        label = "Item Market Crash",
        domain = "commerce",
        defaultSentiment = "negative",
    })
    Gossip.RegisterTopic("dt.market.item_inflation", {
        label = "Item Price Spike",
        domain = "commerce",
        defaultSentiment = "mixed",
    })
    Gossip.RegisterTopic("dt.market.category_crash", {
        label = "Category Oversupply",
        domain = "commerce",
        defaultSentiment = "negative",
    })
    Gossip.RegisterTopic("dt.market.category_inflation", {
        label = "Category Shortage",
        domain = "commerce",
        defaultSentiment = "negative",
    })

    local TEMPLATES = {
        -- Item deflation / glut (player-blamed)
        {
            id = "dt_item_crash_culprit_1",
            event = "dt.market.item_crash",
            mod = "DynamicTrading",
            sentiment = "negative",
            tone = "annoyed",
            tags = { "inflation", "deflation", "crash", "player_blame" },
            arguments = { "item", "settlement", "culprit" },
            condition = hasCulprit,
            fallbackText = "Word is {culprit} dumped so many {item} in {settlement} that the price hit the floor.",
            weight = 40,
        },
        {
            id = "dt_item_crash_culprit_2",
            event = "dt.market.item_crash",
            mod = "DynamicTrading",
            sentiment = "negative",
            tone = "blunt",
            tags = { "deflation", "crash", "player_blame" },
            arguments = { "item", "settlement", "culprit" },
            condition = hasCulprit,
            fallbackText = "Don't bother hauling {item} to {settlement} - {culprit} flooded the whole market.",
            weight = 35,
        },
        {
            id = "dt_item_crash_anon_1",
            event = "dt.market.item_crash",
            mod = "DynamicTrading",
            sentiment = "negative",
            tone = "casual",
            tags = { "deflation", "crash" },
            arguments = { "item", "settlement" },
            fallbackText = "Market's drowned in {item} over in {settlement}. You can barely give 'em away.",
            weight = 25,
        },
        -- Item inflation / shortage (player-bought-out)
        {
            id = "dt_item_inflation_culprit_1",
            event = "dt.market.item_inflation",
            mod = "DynamicTrading",
            sentiment = "mixed",
            tone = "excited",
            tags = { "inflation", "shortage", "player_blame" },
            arguments = { "item", "settlement", "culprit" },
            condition = hasCulprit,
            fallbackText = "Folks in {settlement} are desperate for {item} - word says {culprit} bought the place clean.",
            weight = 40,
        },
        {
            id = "dt_item_inflation_culprit_2",
            event = "dt.market.item_inflation",
            mod = "DynamicTrading",
            sentiment = "mixed",
            tone = "shrewd",
            tags = { "inflation", "shortage", "player_blame" },
            arguments = { "item", "settlement", "culprit" },
            condition = hasCulprit,
            fallbackText = "{item} prices shot through the roof in {settlement} after {culprit} cleared out the shelves.",
            weight = 35,
        },
        {
            id = "dt_item_inflation_anon_1",
            event = "dt.market.item_inflation",
            mod = "DynamicTrading",
            sentiment = "mixed",
            tone = "casual",
            tags = { "inflation", "shortage" },
            arguments = { "item", "settlement" },
            fallbackText = "Shortage of {item} around {settlement} right now. Bring some in and you'll make a fair haul.",
            weight = 25,
        },
        -- Category crash / deflation
        {
            id = "dt_category_crash_1",
            event = "dt.market.category_crash",
            mod = "DynamicTrading",
            sentiment = "negative",
            tone = "casual",
            tags = { "deflation", "oversupply" },
            arguments = { "item", "settlement" },
            fallbackText = "{settlement} is stacked wall-to-wall with {item}. Prices are soft everywhere.",
            weight = 30,
        },
        -- Category inflation / shortage
        {
            id = "dt_category_inflation_1",
            event = "dt.market.category_inflation",
            mod = "DynamicTrading",
            sentiment = "negative",
            tone = "concerned",
            tags = { "inflation", "shortage" },
            arguments = { "item", "settlement" },
            fallbackText = "Word is {item} supplies are running dangerously thin around {settlement}.",
            weight = 30,
        },
    }

    for i = 1, #TEMPLATES do
        Gossip.RegisterTemplate(TEMPLATES[i], { override = true })
    end
    DTGossip._installed = true
    return true
end

local function resolveSettlementLabel(settlementID)
    local id = tostring(settlementID or "")
    local ctx = DTCommon and DTCommon.TraderConvoContext or nil
    if ctx and type(ctx.PlaceName) == "function" then
        local name = ctx.PlaceName(id)
        if name and name ~= "" then return tostring(name) end
    end
    local dir = DTCommon and DTCommon.SettlementDirectory or nil
    if dir and type(dir.Get) == "function" then
        local entry = dir.Get(id)
        if entry and entry.name and entry.name ~= "" then return tostring(entry.name) end
    end
    return id ~= "" and id or "town"
end

function DTGossip.EmitMarketEvent(ev, settlementID, extra, now)
    if not installDefinitions() or not Gossip or type(Gossip.Emit) ~= "function" then
        return nil
    end
    if type(ev) ~= "table" then return nil end
    local topic = EVENT_TO_GOSSIP_TOPIC[tostring(ev.type or "")]
    if not topic then return nil end
    extra = type(extra) == "table" and extra or {}
    local targetLabel = tostring(extra.targetLabel or (ev.params and ev.params.targetLabel) or (ev.params and ev.params.targetKey) or "goods")
    local settlementLabel = resolveSettlementLabel(settlementID)
    local culprit = (extra.actorHint and tostring(extra.actorHint) ~= "") and tostring(extra.actorHint) or nil
    return Gossip.Emit({
        event = topic,
        topic = topic,
        settlementID = tostring(settlementID or ""),
        factID = ev.eventID,
        timestamp = tonumber(now) or 0,
        seed = tostring(ev.eventID or settlementID or "") .. ":" .. tostring(math.floor(tonumber(now) or 0)),
        args = {
            item = targetLabel,
            settlement = settlementLabel,
            culprit = culprit,
        },
        context = {
            culprit = culprit,
            cause = extra.cause,
            eventType = ev.type,
        },
    })
end

function DTGossip.GetRecentMarketRumors(settlementID, limit)
    if not installDefinitions() or not Gossip or type(Gossip.GetRecent) ~= "function" then
        return {}
    end
    return Gossip.GetRecent({
        settlementID = settlementID and tostring(settlementID) or nil,
        limit = tonumber(limit) or 5,
    })
end

installDefinitions()

return DTGossip
