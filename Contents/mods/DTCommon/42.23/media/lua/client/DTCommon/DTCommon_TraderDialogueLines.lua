-- Tone-, role-, and mode-aware natural dialogue pools for Dynamic Trading.
-- Shared by DTAbstract and DTHoomans via DTCommon.
-- Adopters with richer semantic catalogs (e.g. ProjectHoomans) may register
-- a provider via RegisterProvider(), mirroring PsychopatzCore SocialLines.
-- Kahlua2-safe Lua 5.1.

DTCommon = DTCommon or {}
DTCommon.TraderDialogueLines = DTCommon.TraderDialogueLines or {}

local Lines = DTCommon.TraderDialogueLines
Lines._provider = Lines._provider or nil

local function hashPick(list, seed)
    if type(list) ~= "table" or #list == 0 then return nil end
    local text = tostring(seed or "")
    local hash = 0
    for i = 1, #text do
        hash = (hash * 31 + string.byte(text, i)) % 2147483647
    end
    return list[(hash % #list) + 1]
end

function Lines.RegisterProvider(provider)
    if type(provider) == "table" then
        Lines._provider = provider
        return true
    end
    Lines._provider = nil
    return false
end

function Lines.ClassifyTone(relationship)
    local rel = type(relationship) == "table" and relationship or {}
    local approval = tonumber(rel.approval) or 0
    local trust = tonumber(rel.trust) or 0
    local state = tostring(rel.state or "")
    local commercial = type(rel.commercial) == "table" and rel.commercial or {}
    local totalTrades = tonumber(commercial.totalTrades) or 0
    if rel.hostile == true or state == "enemy" or approval <= -15 or trust <= -10 then
        return "hostile"
    end
    if approval >= 25 or trust >= 25 or totalTrades >= 3 then
        return "friendly"
    end
    if approval < 0 or trust < 0 then
        return "cautious"
    end
    return "neutral"
end

function Lines.CanRevealReferredName(relationship)
    local tone = Lines.ClassifyTone(relationship)
    return tone == "friendly" or tone == "neutral"
end

local TRADE_CHOICES_MERCHANT = {
    friendly = {
        "Mind showing me what you've got today?",
        "Got anything good for trade?",
    },
    neutral = {
        "I'd like to see what you're selling.",
        "Got anything to trade?",
    },
    cautious = {
        "Let me see what you have to trade.",
    },
    hostile = {
        "Show me what you're selling.",
    },
}

local TRADE_CHOICES_GUARD = {
    "I'm looking to buy something.",
    "You selling anything?",
}

local TRADE_REPLY_MERCHANT_NEARBY = {
    friendly = {
        "Always good doing business. Take a look at what I'm carrying.",
        "Sure thing - let's see what you need today.",
    },
    neutral = {
        "Sure, take a look at what I've got.",
        "Go ahead and browse what I'm carrying.",
    },
    cautious = {
        "Alright, make it quick. Here's what I've got.",
    },
    hostile = {
        "Keep it brief. I'm watching every coin and item.",
    },
}

local TRADE_REPLY_MERCHANT_RADIO = {
    friendly = {
        "Wish I could hand it over the airwaves! Want me to swing by your way?",
        "Can't pass goods through a radio - want me to head to your coordinates?",
    },
    neutral = {
        "Can't trade over the radio. Want me to swing your way?",
        "We'll have to meet up for that. I can head your way if you want.",
    },
    cautious = {
        "Not handing anything over the airwaves. Tell me where you are if you want to meet.",
    },
    hostile = {
        "Can't do business over static. Meet in person or stop clogging the channel.",
    },
}

local OCCUPATION_REPLY = {
    guard = {
        friendly = "I'm a guard - mostly keeping the road off everyone's back.",
        neutral = "I'm just a guard. I keep watch so nobody tries anything.",
        cautious = "Guard duty. I watch the perimeter.",
        hostile = "I'm the one keeping an eye on you. Back off.",
    },
    merchant = {
        friendly = "I'm the merchant - I keep the stock moving and try to make fair deals.",
        neutral = "I'm the merchant. I handle the buying and selling.",
        cautious = "I run the trades here.",
        hostile = "I'm the one with the supplies. Don't push your luck.",
    },
    survivor = {
        friendly = "Just surviving with my crew. We've got a few spare scraps if you want to barter.",
        neutral = "Just scraping by with the group. Not a real trader, just got a bit of junk to spare.",
        cautious = "Trying to stay alive, same as you. We don't carry much worth selling.",
        hostile = "Nobody's shopkeeper. Only got scraps - take it or leave.",
    },
}

local GUARD_TO_MERCHANT_NAMED = {
    friendly = {
        "Oh, I'm just keeping watch. %s is the merchant - go talk to them if you want to buy something.",
        "Not my department, friend - I'm just a guard. Our merchant %s handles all the trading.",
    },
    neutral = {
        "I'm just a guard. %s is the merchant selling stuff - you should talk to %s.",
        "I only keep watch here. Talk to %s, our merchant, if you want to buy or sell.",
    },
}

local GUARD_TO_MERCHANT_ANON = {
    cautious = {
        "I just watch the perimeter. Talk to the merchant over there if you want to deal.",
    },
    hostile = {
        "Do I look like a shopkeeper? Go bother the merchant over there.",
    },
}

local MERCHANT_TO_GUARD_NAMED = {
    friendly = {
        "That's %s - keeps watch and watches my back out on the road.",
    },
    neutral = {
        "%s is guarding the caravan for me.",
    },
}

local MERCHANT_TO_GUARD_ANON = {
    cautious = {
        "One of my guards handles security.",
    },
    hostile = {
        "My guard doesn't need to know you. Stick to trading.",
    },
}

function Lines.TradeChoice(role, mode, relationship, seed)
    local p = Lines._provider
    if p and type(p.TradeChoice) == "function" then
        local ok, text = pcall(p.TradeChoice, role, mode, relationship, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local r = string.lower(tostring(role or "merchant"))
    if r == "guard" or r == "caravan_guard" then
        return hashPick(TRADE_CHOICES_GUARD, seed) or "I'm looking to buy something."
    end
    local tone = Lines.ClassifyTone(relationship)
    return hashPick(TRADE_CHOICES_MERCHANT[tone] or TRADE_CHOICES_MERCHANT.neutral, seed)
        or "I'd like to see what you're selling."
end

function Lines.TradeReply(role, mode, relationship, personality, seed)
    local p = Lines._provider
    if p and type(p.TradeReply) == "function" then
        local ok, text = pcall(p.TradeReply, role, mode, relationship, personality, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    local greed = tonumber(type(personality) == "table" and personality.greed or 0.5) or 0.5
    if tostring(mode or "") == "radio" then
        return hashPick(TRADE_REPLY_MERCHANT_RADIO[tone] or TRADE_REPLY_MERCHANT_RADIO.neutral, seed)
            or "Can't trade over the radio. Want me to swing your way?"
    end
    if tone == "friendly" and greed >= 0.7 then
        return "Always good doing real business with a steady buyer. Take a look."
    elseif tone == "neutral" and greed >= 0.7 then
        return "Show me what you can pay and we'll talk terms."
    end
    return hashPick(TRADE_REPLY_MERCHANT_NEARBY[tone] or TRADE_REPLY_MERCHANT_NEARBY.neutral, seed)
        or "Sure, take a look at what I've got."
end

function Lines.OccupationReply(role, relationship, seed)
    local p = Lines._provider
    if p and type(p.OccupationReply) == "function" then
        local ok, text = pcall(p.OccupationReply, role, relationship, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    local r = string.lower(tostring(role or ""))
    local bucket = (r == "guard" or r == "caravan_guard") and OCCUPATION_REPLY.guard
        or (r == "merchant" or r == "trader" or r == "merchant_trader") and OCCUPATION_REPLY.merchant
        or (r == "survivor") and OCCUPATION_REPLY.survivor
        or nil
    if bucket then
        return bucket[tone] or bucket.neutral
    end
    return "Just pulling my weight out here, same as everyone else."
end

function Lines.GuardToMerchantReferral(relationship, merchantName, revealName, seed)
    local p = Lines._provider
    if p and type(p.GuardToMerchantReferral) == "function" then
        local ok, text = pcall(p.GuardToMerchantReferral, relationship, merchantName, revealName, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    if revealName and type(merchantName) == "string" and merchantName ~= "" then
        local template = hashPick(GUARD_TO_MERCHANT_NAMED[tone] or GUARD_TO_MERCHANT_NAMED.neutral, seed)
        if string.find(template, "%%s.-%%s") then
            return string.format(template, merchantName, merchantName)
        end
        return string.format(template, merchantName)
    end
    return hashPick(GUARD_TO_MERCHANT_ANON[tone] or GUARD_TO_MERCHANT_ANON.cautious, seed)
        or "I'm just a guard. Talk to the merchant over there if you want to deal."
end

function Lines.MerchantToGuardReferral(relationship, guardName, revealName, seed)
    local p = Lines._provider
    if p and type(p.MerchantToGuardReferral) == "function" then
        local ok, text = pcall(p.MerchantToGuardReferral, relationship, guardName, revealName, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    if revealName and type(guardName) == "string" and guardName ~= "" then
        local template = hashPick(MERCHANT_TO_GUARD_NAMED[tone] or MERCHANT_TO_GUARD_NAMED.neutral, seed)
        return string.format(template, guardName)
    end
    return hashPick(MERCHANT_TO_GUARD_ANON[tone] or MERCHANT_TO_GUARD_ANON.cautious, seed)
        or "One of my guards handles security."
end

function Lines.HandoffChoiceLabel(targetName, nameKnown, roleKnown, roleID)
    if nameKnown and type(targetName) == "string" and targetName ~= "" then
        return "Talk to " .. targetName
    end
    local r = string.lower(tostring(roleID or ""))
    if roleKnown and (r == "merchant" or r == "trader" or r == "merchant_trader") then
        return "Talk to the merchant"
    elseif roleKnown and (r == "guard" or r == "caravan_guard") then
        return "Talk to the guard"
    end
    return "Talk to them"
end

local POST_TRADE_DEAL = {
    friendly = {
        "Pleasure doing business with you. Anything else while I've got the pack open?",
        "Fair trade, friend. Need anything else?",
    },
    neutral = {
        "Good deal. Anything else while we're here?",
        "Pleasure doing business. Need anything else?",
    },
    cautious = {
        "Done. Anything else?",
    },
    hostile = {
        "There. Take your stuff. We done?",
    },
}

local POST_TRADE_NO_DEAL = {
    friendly = {
        "No worries - let me know if you change your mind.",
    },
    neutral = {
        "Changed your mind? Just let me know if you need something.",
    },
    cautious = {
        "Nothing you want? Alright.",
    },
    hostile = {
        "Don't waste my time if you aren't buying.",
    },
}

function Lines.PostTradeReaction(relationship, stats, seed)
    local p = Lines._provider
    if p and type(p.PostTradeReaction) == "function" then
        local ok, text = pcall(p.PostTradeReaction, relationship, stats, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    local trades = type(stats) == "table" and (tonumber(stats.trades) or 0) or 0
    local buys = type(stats) == "table" and (tonumber(stats.buys) or 0) or 0
    local sells = type(stats) == "table" and (tonumber(stats.sells) or 0) or 0
    if trades > 0 or buys > 0 or sells > 0 then
        return hashPick(POST_TRADE_DEAL[tone] or POST_TRADE_DEAL.neutral, tostring(seed) .. ":deal")
            or "Pleasure doing business. Anything else?"
    end
    return hashPick(POST_TRADE_NO_DEAL[tone] or POST_TRADE_NO_DEAL.neutral, tostring(seed) .. ":nodeal")
        or "Let me know if you change your mind."
end

local RADIO_PICKUP_NAMED = {
    friendly = {
        "Hold on, I'm on watch right now - I'll pass the radio to %s, our merchant.",
    },
    neutral = {
        "This is the guard on watch. Hang on, %s is the merchant - let me pass the mic.",
    },
}

local RADIO_PICKUP_ANON = {
    cautious = {
        "I'm watching the perimeter right now. Hold on, I'll get the merchant.",
    },
    hostile = {
        "What do you want? I'm not the merchant - wait a second.",
    },
}

function Lines.RadioGuardPickup(relationship, merchantName, revealName, seed)
    local p = Lines._provider
    if p and type(p.RadioGuardPickup) == "function" then
        local ok, text = pcall(p.RadioGuardPickup, relationship, merchantName, revealName, seed)
        if ok and type(text) == "string" and text ~= "" then return text end
    end
    local tone = Lines.ClassifyTone(relationship)
    if revealName and type(merchantName) == "string" and merchantName ~= "" then
        local tpl = hashPick(RADIO_PICKUP_NAMED[tone] or RADIO_PICKUP_NAMED.neutral, seed)
        return string.format(tpl, merchantName)
    end
    return hashPick(RADIO_PICKUP_ANON[tone] or RADIO_PICKUP_ANON.cautious, seed)
        or "Hold on, I'm on watch - I'll get the merchant."
end

function Lines.FormatRadioCallsign(freqKhz)
    local khz = tonumber(freqKhz)
    if khz and khz > 0 then
        return string.format("%.1f MHz", khz / 1000.0)
    end
    return nil
end

function Lines.SignalStrength(signalInfo)
    if type(signalInfo) ~= "table" then return 1.0 end
    local q = tonumber(signalInfo.quality) or tonumber(signalInfo.strength)
    if q ~= nil then
        if q > 1 then q = q / 100.0 end
        return math.max(0, math.min(1, q))
    end
    local state = string.lower(tostring(signalInfo.state or signalInfo.label or ""))
    if state == "weak" or state == "poor" or state == "static" then return 0.25 end
    if state == "fair" then return 0.55 end
    return 1.0
end

function Lines.ApplySignalFlavor(text, signalInfo, seed)
    if type(text) ~= "string" or text == "" then return text end
    local quality = Lines.SignalStrength(signalInfo)
    if quality >= 0.45 then return text end
    local suffixes = {
        " ...*kssht*... copy?",
        " *static* ...signal's breaking up.",
    }
    return text .. (hashPick(suffixes, seed) or " ...*kssht*")
end

return Lines
