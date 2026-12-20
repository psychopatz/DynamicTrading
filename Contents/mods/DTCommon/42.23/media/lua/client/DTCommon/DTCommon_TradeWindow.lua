require "ISUI/ISPanel"
require "ISUI/ISButton"
require "ISUI/ISScrollingListBox"

DTCommon = DTCommon or {}
DTCommon.TradeWindow = DTCommon.TradeWindow or {}

local Window = ISPanel:derive("DTCommonTradeWindow")

local function displayItemName(fullType)
    fullType = tostring(fullType or "")
    if fullType == "" then return "Unknown Item" end
    if type(getItemNameFromFullType) == "function" then
        local ok, name = pcall(getItemNameFromFullType, fullType)
        if ok and type(name) == "string" and name ~= "" and name ~= fullType then
            return name
        end
    end
    local dot = string.find(fullType, ".", 1, true)
    return dot and string.sub(fullType, dot + 1) or fullType
end

function Window:new(traderID, snapshot)
    local object = ISPanel:new(0, 0, 560, 420)
    setmetatable(object, self)
    self.__index = self
    object.traderID = traderID
    object.snapshot = snapshot or {}
    object.activeTab = "buy"
    object.statusText = ""
    object.moveWithMouse = true
    object.backgroundColor = { r = 0.08, g = 0.10, b = 0.12, a = 0.94 }
    object.borderColor = { r = 0.35, g = 0.42, b = 0.48, a = 1.0 }
    return object
end

function Window:initialise()
    ISPanel.initialise(self)

    self.buyTabButton = ISButton:new(16, 66, 130, 24,
        DTCommon.T("DTCommon_Trade_TabBuy", "Buy Stock"), self, Window.onSelectBuyTab)
    self.buyTabButton:initialise()
    self.buyTabButton:instantiate()
    self:addChild(self.buyTabButton)

    self.sellTabButton = ISButton:new(152, 66, 130, 24,
        DTCommon.T("DTCommon_Trade_TabSell", "Sell Items"), self, Window.onSelectSellTab)
    self.sellTabButton:initialise()
    self.sellTabButton:instantiate()
    self:addChild(self.sellTabButton)

    self.listBox = ISScrollingListBox:new(16, 98, self.width - 32, 244)
    self.listBox:initialise()
    self.listBox:instantiate()
    self.listBox.itemheight = 24
    self.listBox.font = UIFont.Small
    self.listBox.drawBorder = true
    self.listBox.doDrawItem = Window.drawTradeRow
    self:addChild(self.listBox)

    self.actionOneButton = ISButton:new(16, 378, 110, 26,
        DTCommon.T("DTCommon_Trade_BuyOne", "Buy 1"), self, Window.onActionOne)
    self.actionOneButton:initialise()
    self.actionOneButton:instantiate()
    self:addChild(self.actionOneButton)

    self.actionFiveButton = ISButton:new(134, 378, 110, 26,
        DTCommon.T("DTCommon_Trade_BuyFive", "Buy 5"), self, Window.onActionFive)
    self.actionFiveButton:initialise()
    self.actionFiveButton:instantiate()
    self:addChild(self.actionFiveButton)

    self.closeButton = ISButton:new(self.width - 116, 378, 100, 26,
        DTCommon.T("DTCommon_Trade_Close", "Close"), self, Window.onClose)
    self.closeButton:initialise()
    self.closeButton:instantiate()
    self:addChild(self.closeButton)

    self:rebuildList()
end

function Window.drawTradeRow(listBox, y, item, alt)
    local row = item and item.item or nil
    if listBox.selected == item.index then
        listBox:drawRect(0, y, listBox:getWidth(), listBox.itemheight - 1, 0.30, 0.28, 0.50, 0.36)
    elseif alt then
        listBox:drawRect(0, y, listBox:getWidth(), listBox.itemheight - 1, 0.14, 0.14, 0.18, 0.45)
    end
    if not row then return y + listBox.itemheight end

    local name = displayItemName(row.fullType)
    local qty = math.max(0, math.floor(tonumber(row.quantity) or 0))
    local price = math.max(0, math.floor(tonumber(row.unitPrice) or 0))
    listBox:drawText(name, 10, y + 4, 0.94, 0.96, 0.98, 1, listBox.font)
    listBox:drawText("x" .. tostring(qty), listBox:getWidth() - 150, y + 4, 0.78, 0.86, 0.92, 1, listBox.font)
    listBox:drawText("$" .. tostring(price), listBox:getWidth() - 80, y + 4, 0.56, 0.92, 0.62, 1, listBox.font)
    return y + listBox.itemheight
end

function Window:currentRows()
    if self.activeTab == "sell" then
        return self.snapshot and self.snapshot.sellRows or {}
    end
    return self.snapshot and self.snapshot.items or {}
end

function Window:selectedRow()
    if self.listBox and self.listBox.items and self.listBox.selected then
        local entry = self.listBox.items[self.listBox.selected]
        if entry and entry.item then return entry.item end
    end
    local rows = self:currentRows()
    return rows[1]
end

function Window:item()
    return self:selectedRow()
end

function Window:rebuildList()
    if not self.listBox then return end
    local prevSelected = self:selectedRow()
    local prevType = prevSelected and prevSelected.fullType or nil
    self.listBox:clear()

    local rows = self:currentRows()
    local nextSelectedIndex = 1
    for i = 1, #rows do
        local row = rows[i]
        if type(row) == "table" and row.fullType then
            self.listBox:addItem(displayItemName(row.fullType), row)
            if prevType and row.fullType == prevType then
                nextSelectedIndex = #self.listBox.items
            end
        end
    end
    if #self.listBox.items > 0 then
        self.listBox.selected = math.min(nextSelectedIndex, #self.listBox.items)
    else
        self.listBox.selected = 0
    end
    self:updateButtons()
end

function Window:updateButtons()
    local buyCount = #(self.snapshot and self.snapshot.items or {})
    local sellCount = #(self.snapshot and self.snapshot.sellRows or {})
    if self.buyTabButton then
        self.buyTabButton:setTitle(
            DTCommon.T("DTCommon_Trade_TabBuy", "Buy Stock") .. " (" .. tostring(buyCount) .. ")"
        )
    end
    if self.sellTabButton then
        self.sellTabButton:setTitle(
            DTCommon.T("DTCommon_Trade_TabSell", "Sell Items") .. " (" .. tostring(sellCount) .. ")"
        )
    end

    local row = self:selectedRow()
    local qty = row and math.floor(tonumber(row.quantity) or 0) or 0
    local isSell = self.activeTab == "sell"
    if self.actionOneButton then
        self.actionOneButton:setTitle(isSell
            and DTCommon.T("DTCommon_Trade_SellOne", "Sell 1")
            or DTCommon.T("DTCommon_Trade_BuyOne", "Buy 1"))
        self.actionOneButton:setEnable(qty >= 1)
    end
    if self.actionFiveButton then
        self.actionFiveButton:setTitle(isSell
            and DTCommon.T("DTCommon_Trade_SellFive", "Sell 5")
            or DTCommon.T("DTCommon_Trade_BuyFive", "Buy 5"))
        self.actionFiveButton:setEnable(qty >= 2)
    end
end

function Window:onSelectBuyTab()
    self.activeTab = "buy"
    self.statusText = ""
    self:rebuildList()
end

function Window:onSelectSellTab()
    self.activeTab = "sell"
    self.statusText = ""
    self:rebuildList()
end

function Window:prerender()
    ISPanel.prerender(self)
    local pres = DTCommon and DTCommon.TraderPresentation or nil
    local actorID = self.snapshot and (self.snapshot.actorID or self.snapshot.leaderNPCID) or nil
    local title = (pres and type(pres.ResolvePublicName) == "function")
        and pres.ResolvePublicName(self.traderID, actorID, nil, { fallback = "Unknown Trader" })
        or "Unknown Trader"
    local role = tostring(self.snapshot.traderRole or "")
    if role ~= "" and role ~= "trader" then
        title = title .. " - " .. role
    end
    self:drawText(title, 16, 14, 1, 1, 1, 1, UIFont.Medium)

    local budgetLine = DTCommon.T("DTCommon_Trade_Budget", "Budget: $%s")
        :format(tostring(self.snapshot.budget or 0))
    if self.snapshot.usedWeight ~= nil and self.snapshot.maxWeight ~= nil
        and tonumber(self.snapshot.maxWeight) > 0
    then
        budgetLine = budgetLine .. string.format(
            "   |   Load: %.1f / %.1f",
            tonumber(self.snapshot.usedWeight) or 0,
            tonumber(self.snapshot.maxWeight) or 0
        )
    end
    self:drawText(budgetLine, 16, 40, 0.78, 0.90, 0.80, 1, UIFont.Small)

    self:updateButtons()

    if self.listBox and #self.listBox.items == 0 then
        local emptyMsg = self.activeTab == "sell"
            and DTCommon.T("DTCommon_Trade_NoSellItems", "No tradeable items in your inventory")
            or DTCommon.T("DTCommon_Trade_NoStock", "No stock available")
        self:drawText(emptyMsg, 28, 120, 0.75, 0.75, 0.75, 1, UIFont.Small)
    end

    if self.statusText ~= "" then
        self:drawText(self.statusText, 16, 352, 1, 0.9, 0.65, 1, UIFont.Small)
    end
end

function Window:submitSelected(requestedQty)
    local row = self:selectedRow()
    if not row or not row.fullType or not DTCommon.Client then return end
    local maxQty = math.max(1, math.floor(tonumber(row.quantity) or 1))
    local qty = math.min(maxQty, math.max(1, math.floor(tonumber(requestedQty) or 1)))
    if self.activeTab == "sell" then
        DTCommon.Client.SubmitTrade(self.traderID, DTCommon.OP_SELL, row.fullType, qty)
        self.statusText = DTCommon.T("DTCommon_Trade_Selling", "Selling...")
    else
        DTCommon.Client.SubmitTrade(self.traderID, DTCommon.OP_BUY, row.fullType, qty)
        self.statusText = DTCommon.T("DTCommon_Trade_Buying", "Buying...")
    end
end

function Window:onActionOne()
    self:submitSelected(1)
end

function Window:onActionFive()
    self:submitSelected(5)
end

function Window:onBuy()
    self.activeTab = "buy"
    self:submitSelected(1)
end

function Window:onSell()
    self.activeTab = "sell"
    self:submitSelected(1)
end

function Window:onClose()
    self:setVisible(false)
    self:removeFromUIManager()
    DTCommon.TradeWindow.Active = nil
    local core = PsychopatzCore and PsychopatzCore.Conversation or nil
    if core and core.instance and core.instance.suspended == true
        and type(core.Resume) == "function"
    then
        core.Resume()
    end
end

function Window:SetSnapshot(snapshot)
    self.snapshot = snapshot or {}
    self.statusText = ""
    self:rebuildList()
end

function Window:SetResult(result)
    if result and result.accepted == true then
        self.statusText = DTCommon.T("DTCommon_Trade_Complete", "Trade complete.")
    else
        local reason = result and result.reason and (" (" .. tostring(result.reason) .. ")") or ""
        self.statusText = DTCommon.T("DTCommon_Trade_Rejected", "Trade rejected.") .. reason
    end
end

function DTCommon.TradeWindow.Open(traderID, snapshot)
    if DTCommon.TradeWindow.Active then
        DTCommon.TradeWindow.Active:onClose()
    end
    local core = getCore and getCore() or nil
    local window = Window:new(traderID, snapshot)
    window:initialise()
    if core then
        window:setX(math.floor((core:getScreenWidth() - window.width) / 2))
        window:setY(math.floor((core:getScreenHeight() - window.height) / 2))
    end
    window:addToUIManager()
    window:setVisible(true)
    DTCommon.TradeWindow.Active = window
    return window
end
