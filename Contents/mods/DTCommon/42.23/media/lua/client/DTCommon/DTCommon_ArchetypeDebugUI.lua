-- Dedicated debug UI for inspecting & rerolling registered Trader Archetypes.
-- Uses DTCommon.ArchetypeInspector (exact production StockGenerator/Capacity/Price pipeline).
-- Dynamically lists every registered archetype from DTCommon.TraderArchetypes.List().
-- Kahlua2-safe Lua 5.1: zero bare table.sort, zero inline sort closures.

local PC_Util = require "PsychopatzCore/Collections/PC_Util"
DTCommon = DTCommon or {}
DTCommon.ArchetypeDebugUI = DTCommon.ArchetypeDebugUI or {}

local UI = DTCommon.ArchetypeDebugUI
local Inspector = DTCommon.ArchetypeInspector
    or require "DTCommon/DTCommon_ArchetypeInspector"

UI.instance = UI.instance or nil

local ROLES = { "roaming", "resident", "scrap" }
local WEALTH_STEPS = { 0.25, 0.50, 0.75, 0.90 }

local function localPlayer()
    return getSpecificPlayer and getSpecificPlayer(0)
        or (getPlayer and getPlayer() or nil)
end

function UI.CanUse()
    local current = localPlayer()
    if not current then return true end
    local debugSettings = PsychopatzCore and PsychopatzCore.Debug
    if debugSettings and type(debugSettings.CanUse) == "function" then
        return debugSettings.CanUse(current) == true
    end
    return false
end

local function badgeColor(tag)
    if tag == "guaranteed" or tag == "GUAR" then return 0.35, 0.92, 0.55 end
    if tag == "specialty" or tag == "core" or tag == "SPEC" or tag == "CORE" then return 0.35, 0.80, 1.00 end
    if tag == "secondary" or tag == "SEC" then return 0.70, 0.78, 0.96 end
    if tag == "staples" or tag == "survival" or tag == "STAP" or tag == "SURV" then return 0.92, 0.85, 0.45 end
    if tag == "rare" or tag == "RARE" then return 0.96, 0.62, 0.22 end
    if tag == "excluded" or tag == "EXCL" then return 0.72, 0.42, 0.42 end
    return 0.76, 0.76, 0.80
end

local function shortShelf(shelf)
    if shelf == "guaranteed" then return "GUAR" end
    if shelf == "specialty" or shelf == "core" then return "CORE" end
    if shelf == "secondary" then return "SEC" end
    if shelf == "staples" or shelf == "survival" then return "SURV" end
    if shelf == "rare" then return "RARE" end
    if shelf == "excluded" then return "EXCL" end
    return "WILD"
end

local function summarizePolicyList(list)
    if type(list) ~= "table" or #list == 0 then return "-" end
    local cap = math.min(#list, 5)
    local out = {}
    for i = 1, cap do out[#out + 1] = tostring(list[i]) end
    if #list > cap then out[#out + 1] = "+" .. tostring(#list - cap) end
    return table.concat(out, ", ")
end

local function addButton(panel, id, title, x, y, width, height)
    local button = ISButton:new(x, y, width, height or 24, title, panel, panel.onButton)
    button.internal = id
    button:initialise()
    button:instantiate()
    button.borderColor = { r = 0.35, g = 0.55, b = 0.72, a = 0.85 }
    panel:addChild(button)
    return button
end

local function ensureWindowType()
    if UI.Window then return UI.Window end
    if not ISPanel or not ISScrollingListBox or not ISButton then return nil end

    local Window = ISPanel:derive("DTCommonArchetypeDebugWindow")

    function Window:createChildren()
        ISPanel.createChildren(self)
        local rightX = self.width - 10
        self.closeButton = addButton(self, "CLOSE", "Close", rightX - 66, 10, 66)
        self.rerollButton = addButton(self, "REROLL", "Reroll Stock", rightX - 180, 10, 106)
        self.roleButton = addButton(self, "ROLE", "Role: roaming", rightX - 310, 10, 122)
        self.wealthButton = addButton(self, "WEALTH", "Wealth: 50%", rightX - 420, 10, 102)

        self.tabRolledButton = addButton(self, "TAB_ROLLED", "Rolled Stock", 230, 74, 130, 22)
        self.tabAllButton = addButton(self, "TAB_ALL", "All Possible Items", 368, 74, 155, 22)
        self.excludedButton = addButton(self, "TOGGLE_EXCLUDED", "Excluded: Hide", 532, 74, 126, 22)

        -- Left: dynamically populated archetype list
        self.archList = ISScrollingListBox:new(10, 74, 210, self.height - 134)
        self.archList:initialise()
        self.archList:instantiate()
        self.archList.itemheight = 28
        self.archList.font = UIFont.Small
        self.archList.drawBorder = true
        self.archList.backgroundColor = { r = 0.05, g = 0.06, b = 0.08, a = 0.92 }
        self.archList.borderColor = { r = 0.28, g = 0.42, b = 0.56, a = 0.85 }
        self.archList.doDrawItem = function(list, y, item, alt)
            local entry = item.item
            if list.selected == item.index then
                list:drawRect(0, y, list.width, list.itemheight, 0.45, 0.22, 0.42, 0.62)
            elseif alt then
                list:drawRect(0, y, list.width, list.itemheight, 0.16, 0.14, 0.16, 0.22)
            end
            local label = tostring(entry.label or entry.id)
            if entry.tier == "scrap" then label = label .. " [scrap]" end
            list:drawText(label, 6, y + 3, 0.94, 0.94, 0.96, 1, UIFont.Small)
            list:drawText(tostring(entry.id), 6, y + 14, 0.58, 0.68, 0.78, 1, UIFont.Small)
            return y + list.itemheight
        end
        self.archList:setOnMouseDownFunction(self, Window.onSelectArchetype)
        self:addChild(self.archList)

        -- Right: rolled stock OR all possible sellable items list
        self.itemList = ISScrollingListBox:new(230, 102, self.width - 240, self.height - 162)
        self.itemList:initialise()
        self.itemList:instantiate()
        self.itemList.itemheight = 26
        self.itemList.font = UIFont.Small
        self.itemList.drawBorder = true
        self.itemList.backgroundColor = { r = 0.04, g = 0.05, b = 0.07, a = 0.94 }
        self.itemList.borderColor = { r = 0.28, g = 0.42, b = 0.56, a = 0.85 }
        self.itemList.doDrawItem = function(list, y, item, alt)
            local row = item.item
            if alt then
                list:drawRect(0, y, list.width, list.itemheight, 0.14, 0.12, 0.14, 0.20)
            end
            local tag = shortShelf(row.pool or row.shelf)
            local r, g, b = badgeColor(tag)
            local dimmed = row.pool == "excluded"
            list:drawText("[" .. tag .. "]", 6, y + 6, r, g, b, 1, UIFont.Small)
            local nameText = tostring(row.displayName or row.fullType)
            if row.workshop then nameText = nameText .. " [MOD]" end
            if dimmed and row.excludedReason then
                nameText = nameText .. " (" .. tostring(row.excludedReason) .. ")"
            end
            local nameR = dimmed and 0.56 or 0.92
            list:drawText(nameText, 58, y + 6, nameR, nameR, dimmed and 0.58 or 0.94, 1, UIFont.Small)

            local colX = list.width - 420
            list:drawText(tostring(row.fullType or ""), colX - 180, y + 6, 0.55, 0.62, 0.72, 1, UIFont.Small)
            if self.activeTab == "rolled" then
                list:drawText("x" .. tostring(row.quantity or 1), colX + 70, y + 6, 0.90, 0.92, 0.70, 1, UIFont.Small)
                list:drawText(string.format("%.1f wt", tonumber(row.totalWeight) or 0), colX + 125, y + 6, 0.72, 0.82, 0.92, 1, UIFont.Small)
                list:drawText("$" .. tostring(row.unitPrice or 0), colX + 205, y + 6, 0.45, 0.90, 0.55, 1, UIFont.Small)
                list:drawText(tostring(row.category or ""), colX + 275, y + 6, 0.66, 0.70, 0.78, 1, UIFont.Small)
            else
                local capText = "cap " .. tostring(row.capLo or 1) .. "-" .. tostring(row.capHi or 3)
                if row.minQty and row.maxQty then
                    capText = "G:" .. tostring(row.minQty) .. "-" .. tostring(row.maxQty)
                end
                list:drawText(capText, colX + 60, y + 6, 0.88, 0.86, 0.62, 1, UIFont.Small)
                list:drawText(string.format("%.1f wt", tonumber(row.unitWeight) or 0), colX + 135, y + 6, 0.72, 0.82, 0.92, 1, UIFont.Small)
                list:drawText("$" .. tostring(row.unitPrice or 0), colX + 205, y + 6, dimmed and 0.52 or 0.45, dimmed and 0.52 or 0.90, dimmed and 0.55 or 0.55, 1, UIFont.Small)
                list:drawText(tostring(row.category or ""), colX + 275, y + 6, 0.66, 0.70, 0.78, 1, UIFont.Small)
            end
            return y + list.itemheight
        end
        self:addChild(self.itemList)

        self:loadArchetypes()
    end

    function Window:loadArchetypes()
        local list = Inspector.ListArchetypes()
        self.archetypes = list
        self.archList:clear()
        for i = 1, #list do
            self.archList:addItem(list[i].label or list[i].id, list[i])
        end
        if #list > 0 then
            self.archList.selected = 1
            self.selectedID = list[1].id
            self:runRoll()
        end
    end

    function Window:onSelectArchetype(entry)
        if type(entry) ~= "table" or not entry.id then return end
        self.selectedID = entry.id
        self:runRoll()
    end

    function Window:runRoll()
        if not self.selectedID then return end
        self.seedCounter = (tonumber(self.seedCounter) or 0) + 1
        local seed = "dbg:" .. tostring(self.selectedID) .. ":" .. tostring(self.seedCounter)
        local role = ROLES[self.roleIndex] or "roaming"
        local wealth = WEALTH_STEPS[self.wealthIndex] or 0.50
        self.rollResult = Inspector.Roll(self.selectedID, {
            worldRole = role,
            wealth = wealth,
            seed = seed,
        })
        self.possibleResult = Inspector.ListPossibleSellables(self.selectedID, {
            seed = seed,
        })
        self.roleButton:setTitle("Role: " .. tostring(self.rollResult and self.rollResult.worldRole or role))
        self.wealthButton:setTitle("Wealth: " .. tostring(math.floor(wealth * 100 + 0.5)) .. "%")
        self:populateItemList()
    end

    function Window:populateItemList()
        self.itemList:clear()
        self.excludedButton:setVisible(self.activeTab == "all")
        self.excludedButton:setTitle(self.showExcluded and "Excluded: Show" or "Excluded: Hide")
        if self.activeTab == "rolled" then
            local items = self.rollResult and self.rollResult.items or {}
            for i = 1, #items do
                self.itemList:addItem(items[i].displayName or items[i].fullType, items[i])
            end
        else
            local items = self.possibleResult and self.possibleResult.items or {}
            for i = 1, #items do
                if self.showExcluded or items[i].pool ~= "excluded" then
                    self.itemList:addItem(items[i].displayName or items[i].fullType, items[i])
                end
            end
        end
    end

    function Window:onButton(button)
        local id = button and button.internal or ""
        if id == "CLOSE" then
            self:close()
            return true
        end
        if id == "REROLL" then
            self:runRoll()
            return true
        end
        if id == "ROLE" then
            self.roleIndex = (self.roleIndex % #ROLES) + 1
            self:runRoll()
            return true
        end
        if id == "WEALTH" then
            self.wealthIndex = (self.wealthIndex % #WEALTH_STEPS) + 1
            self:runRoll()
            return true
        end
        if id == "TAB_ROLLED" then
            self.activeTab = "rolled"
            self:populateItemList()
            return true
        end
        if id == "TAB_ALL" then
            self.activeTab = "all"
            self:populateItemList()
            return true
        end
        if id == "TOGGLE_EXCLUDED" then
            self.showExcluded = not self.showExcluded
            self:populateItemList()
            return true
        end
        return false
    end

    function Window:prerender()
        ISPanel.prerender(self)
        self:drawRect(0, 0, self.width, self.height, 0.96, 0.025, 0.03, 0.04)
        self:drawRectBorder(0, 0, self.width, self.height, 0.95, 0.30, 0.65, 0.90)
        self:drawText(
            "Dynamic Trading - Archetype Inspector (" .. tostring(#(self.archetypes or {})) .. " registered)",
            12, 13, 0.95, 0.96, 0.98, 1, UIFont.Medium
        )
        local r = self.rollResult
        local p = self.possibleResult
        if r then
            local summary = string.format(
                "Archetype: %s (%s)  |  Scale: %.2fx  |  Budget: $%d  |  Cap: %.1f / %.1f (%d%%)  |  Slots: %d / %d  |  Mod: %d/%d  |  Seed: %s",
                tostring(r.label), tostring(r.archetypeID),
                tonumber(r.priceScale) or 1,
                tonumber(r.budget) or 0,
                tonumber(r.usedWeight) or 0, tonumber(r.maxWeight) or 0, tonumber(r.fillPct) or 0,
                #(r.items or {}), tonumber(r.slotLimit) or 0,
                tonumber(r.moddedCount) or 0, tonumber(r.moddedTarget) or 0,
                tostring(r.seed)
            )
            self:drawText(summary, 12, 44, 0.72, 0.88, 0.98, 1, UIFont.Small)

            local arch = r.archetype
            local bp = arch and arch.buyPolicy or {}
            local policyText = string.format(
                "BuyPolicy - Prefers: %s  |  Refuses: %s  |  OffTrade: %s  |  Salvage: %s",
                summarizePolicyList(bp.prefers),
                summarizePolicyList(bp.refuses),
                tostring(bp.acceptOffTrade == true),
                tostring(bp.salvageBroken == true)
            )
            self:drawText(policyText, 12, self.height - 46, 0.78, 0.82, 0.72, 1, UIFont.Small)
        end
        if p and p.counts then
            local countsText = string.format(
                "Sellable Pool - Eligible: %d (Guar:%d  Core:%d  Sec:%d  Surv:%d  Excl:%d)",
                tonumber(p.totalEligible) or 0,
                tonumber(p.counts.guaranteed) or 0,
                tonumber(p.counts.core) or 0,
                tonumber(p.counts.secondary) or 0,
                tonumber(p.counts.survival) or 0,
                tonumber(p.counts.excluded) or 0
            )
            self:drawText(countsText, 12, self.height - 26, 0.62, 0.74, 0.84, 1, UIFont.Small)
        end
    end

    function Window:close()
        self:setVisible(false)
        self:removeFromUIManager()
        if UI.instance == self then UI.instance = nil end
    end

    function Window:new(x, y, width, height)
        local o = ISPanel:new(x, y, width, height)
        setmetatable(o, self)
        self.__index = self
        o.backgroundColor = { r = 0, g = 0, b = 0, a = 0 }
        o.borderColor = { r = 0, g = 0, b = 0, a = 0 }
        o.moveWithMouse = true
        o.roleIndex = 1
        o.wealthIndex = 2
        o.seedCounter = 0
        o.activeTab = "rolled"
        o.showExcluded = false
        o.archetypes = {}
        return o
    end

    UI.Window = Window
    return Window
end

function UI.Open()
    if UI.instance then
        UI.instance:setVisible(true)
        UI.instance:bringToTop()
        UI.instance:loadArchetypes()
        return UI.instance
    end
    local Window = ensureWindowType()
    if not Window then return nil, "ui_unavailable" end
    local width, height = 1180, 680
    local screenW = getCore and getCore():getScreenWidth() or 1280
    local screenH = getCore and getCore():getScreenHeight() or 720
    local win = Window:new(
        math.max(10, math.floor((screenW - width) / 2)),
        math.max(10, math.floor((screenH - height) / 2)),
        math.min(width, screenW - 20),
        math.min(height, screenH - 20)
    )
    win:initialise()
    win:instantiate()
    win:addToUIManager()
    win:bringToTop()
    UI.instance = win
    return win
end

if not (PsychopatzCore and PsychopatzCore.DebugHub) then
    if PsychopatzCore and PsychopatzCore.Require then
        PsychopatzCore.Require("core.debug_hub", "DTCommon")
    else
        PC_Util.optionalRequire("PsychopatzCore/UI/PC_DebugHubWindow")
    end
end

local CoreDebugHub = PsychopatzCore and PsychopatzCore.DebugHub
if CoreDebugHub
    and type(CoreDebugHub.RegisterTool) == "function"
    and not UI._hubToolRegistered
then
    UI._hubToolRegistered = true
    CoreDebugHub.RegisterTool({
        id = "dtcommon.archetypeInspector",
        source = "Dynamic Trading",
        order = 225,
        category = "dynamictrading",
        title = (type(DTCommon.T) == "function")
            and DTCommon.T("DTCommon_Debug_ArchetypeInspector_Title", "Trader Archetype Inspector")
            or "Trader Archetype Inspector",
        description = (type(DTCommon.T) == "function")
            and DTCommon.T(
                "DTCommon_Debug_ArchetypeInspector_Description",
                "Dynamically browse registered trader archetypes, reroll stock via the live pipeline, and view all possible sellable items."
            )
            or "Dynamically browse registered trader archetypes, reroll stock via the live pipeline, and view all possible sellable items.",
        available = UI.CanUse,
        action = UI.Open,
    })
end

return UI
