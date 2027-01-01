-- UI: the window. A big Buy button (spam it), the deals best first (with a search box and a
-- scrollbar), the settings, and the list of ignored items.
local ADDON, ns = ...
local floor, max, min = math.floor, math.max, math.min

local UI = { offset = 0, ignoredOffset = 0, terms = {}, filterKey = "" }
ns.UI = UI

local W, PAD = 380, 12
local IW = W - 2 * PAD
local ROWS, ROW_H = 8, 18
local LIST_TOP = -178 -- y of the first deal row
local SB_W = 8 -- the deals scrollbar
local LIST_W = IW - SB_W - 6 -- deal rows, left of the scrollbar
local IGNORED_ROWS = 15
local QUESTION = "Interface\\Icons\\INV_Misc_QuestionMark"
local COIN = "Interface\\Icons\\INV_Misc_Coin_02"
local QUALITY = { [0] = "9d9d9d", "ffffff", "1eff00", "0070dd", "a335ee", "ff8000", "e6cc80", "00ccff" }

local isDirty, lastRefresh = true, 0
local sayUntil

local BACKDROP = {
    bgFile = "Interface\\DialogFrame\\UI-DialogBox-Background-Dark",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = true,
    tileSize = 16,
    edgeSize = 16,
    insets = { left = 4, right = 4, top = 4, bottom = 4 },
}

local function font(parent, template, justify)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    if justify then
        fs:SetJustifyH(justify)
    end
    if fs.SetWordWrap then
        fs:SetWordWrap(false)
    end
    return fs
end

local function panelButton(parent, text, w)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(w, 22)
    b:SetText(text)
    return b
end

local function hideTip()
    GameTooltip:Hide()
end

local function setTip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText(title, 1, 1, 1)
        if text then
            GameTooltip:AddLine(text, nil, nil, nil, true)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", hideTip)
end

local function colorName(d)
    local hex = QUALITY[d.quality or 1] or "ffffff"
    local name = d.name or (d.link and d.link:match("%[(.-)%]")) or ("item " .. tostring(d.id))
    if d.link then
        name = d.link:match("%[(.-)%]") or name -- the link carries the ending ("of the Owl")
    end
    return "|cff" .. hex .. name .. "|r"
end

local function itemIcon(id, icon)
    if icon then
        return icon
    end
    if C_Item.GetItemIconByID then
        local ok, i = pcall(C_Item.GetItemIconByID, id)
        if ok and i then
            return i
        end
    end
    return QUESTION
end

local function makeMovable(f, onStop)
    f:SetMovable(true)
    f:EnableMouse(true)
    f:SetClampedToScreen(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", f.StartMoving)
    f:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if onStop then
            onStop()
        end
    end)
end

---------------------------------------------------------------------------------------------------
-- Main window
---------------------------------------------------------------------------------------------------
local STYLES = {
    ready = { 0.07, 0.30, 0.10, 0.95, 0.35, 0.90, 0.35 },
    arming = { 0.30, 0.24, 0.05, 0.95, 0.90, 0.75, 0.20 },
    busy = { 0.10, 0.16, 0.30, 0.95, 0.40, 0.60, 0.95 },
    none = { 0.12, 0.12, 0.12, 0.90, 0.40, 0.40, 0.40 },
}
local function paint(b, style)
    if b.style == style then
        return
    end
    b.style = style
    local s = STYLES[style]
    b:SetBackdropColor(s[1], s[2], s[3], s[4])
    b:SetBackdropBorderColor(s[5], s[6], s[7])
end

local function createBuyButton(f)
    local b = CreateFrame("Button", "VendorFlipBuyButton", f, "BackdropTemplate")
    b:SetSize(IW, 58)
    b:SetPoint("TOPLEFT", PAD, -46)
    b:SetBackdrop({
        bgFile = "Interface\\Buttons\\WHITE8X8",
        edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
        edgeSize = 12,
        insets = { left = 3, right = 3, top = 3, bottom = 3 },
    })
    -- On the press, not the release: spam-clicking feels instant.
    b:RegisterForClicks("LeftButtonDown")
    local hl = b:CreateTexture(nil, "HIGHLIGHT")
    hl:SetPoint("TOPLEFT", 3, -3)
    hl:SetPoint("BOTTOMRIGHT", -3, 3)
    hl:SetColorTexture(1, 1, 1, 0.08)
    b.icon = b:CreateTexture(nil, "ARTWORK")
    b.icon:SetSize(40, 40)
    b.icon:SetPoint("LEFT", 9, 0)
    b.title = font(b, "GameFontNormalLarge", "LEFT")
    b.title:SetPoint("TOPLEFT", b.icon, "TOPRIGHT", 8, -3)
    b.title:SetPoint("RIGHT", b, "RIGHT", -108, 0)
    b.sub = font(b, "GameFontHighlightSmall", "LEFT")
    b.sub:SetPoint("BOTTOMLEFT", b.icon, "BOTTOMRIGHT", 8, 3)
    b.sub:SetPoint("RIGHT", b, "RIGHT", -108, 0)
    b.profit = font(b, "GameFontNormal", "RIGHT")
    b.profit:SetPoint("RIGHT", -10, 7)
    b.profit:SetWidth(96)
    b.hint = font(b, "GameFontDisableSmall", "RIGHT")
    b.hint:SetPoint("TOPRIGHT", b.profit, "BOTTOMRIGHT", 0, -4)
    b.hint:SetWidth(96)
    b:SetScript("OnClick", function()
        UI.dropFocus()
        ns.Buy.press("click")
    end)
    b:SetScript("OnMouseDown", function(self)
        self.icon:SetPoint("LEFT", 10, -1)
    end)
    b:SetScript("OnMouseUp", function(self)
        self.icon:SetPoint("LEFT", 9, 0)
    end)
    -- The item's tooltip over the icon only. The area takes no mouse input, so every click still
    -- goes to the button; it is checked only while the pointer is on the button.
    b.iconArea = CreateFrame("Frame", nil, b)
    b.iconArea:SetAllPoints(b.icon)
    b:SetScript("OnEnter", function(self)
        self:SetScript("OnUpdate", UI.iconTip)
    end)
    b:SetScript("OnLeave", function(self)
        self:SetScript("OnUpdate", nil)
        UI.hideIconTip()
    end)
    paint(b, "none")
    return b
end

-- The item the Buy button shows (UI.shownItem), in GameTooltip while the pointer is on its icon.
function UI.iconTip(b)
    local item = UI.shownItem
    if not (item and b.iconArea:IsMouseOver()) then
        return UI.hideIconTip()
    end
    if UI.tipKey == item.key and GameTooltip:GetOwner() == b and GameTooltip:IsShown() then
        return -- already showing it
    end
    UI.tipKey = item.key
    GameTooltip:SetOwner(b, "ANCHOR_LEFT")
    if item.link then
        GameTooltip:SetHyperlink(item.link)
    else
        GameTooltip:SetItemByID(item.id)
    end
    GameTooltip:Show()
end

function UI.hideIconTip()
    if not UI.tipKey then
        return
    end
    UI.tipKey = nil
    if UI.frame and GameTooltip:GetOwner() == UI.frame.buy then
        GameTooltip:Hide()
    end
end

local function createRow(f, i)
    local r = CreateFrame("Button", nil, f)
    r:SetSize(LIST_W, ROW_H)
    r:SetPoint("TOPLEFT", PAD, LIST_TOP - (i - 1) * ROW_H)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r.sel = r:CreateTexture(nil, "BACKGROUND") -- the Buy button's deal
    r.sel:SetAllPoints()
    r.sel:SetColorTexture(0.2, 0.9, 0.2, 0.12)
    r.sel:Hide()
    r.want = r:CreateTexture(nil, "BACKGROUND") -- the deal you are double-clicking
    r.want:SetAllPoints()
    r.want:SetColorTexture(1, 0.82, 0, 0.16)
    r.want:Hide()
    local hl = r:CreateTexture(nil, "HIGHLIGHT")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.08)
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(16, 16)
    r.icon:SetPoint("LEFT", 0, 0)
    r.name = font(r, "GameFontHighlightSmall", "LEFT")
    r.name:SetPoint("LEFT", 20, 0)
    r.name:SetWidth(160)
    r.pay = font(r, "GameFontHighlightSmall", "RIGHT")
    r.pay:SetPoint("RIGHT", -86, 0)
    r.pay:SetWidth(84)
    r.profit = font(r, "GameFontHighlightSmall", "RIGHT")
    r.profit:SetPoint("RIGHT", 0, 0)
    r.profit:SetWidth(84)
    r:SetScript("OnClick", function(self, button)
        local e = self.entry
        if not e or e.gone then
            return
        end
        if button == "RightButton" then
            ns.ignore(e.d.id, e.d.name)
            UI.say("ignored", e.d)
        elseif IsShiftKeyDown() and e.d.link then
            local insert = (ChatFrameUtil and ChatFrameUtil.InsertLink) or ChatEdit_InsertLink
            if insert then
                insert(e.d.link)
            end
        end
    end)
    -- Double-click buys this deal; the Buy button keeps the best one. Gear can only be bought right
    -- after its search, so the first press already sends it: the second press usually finds it
    -- ready. If the answer is slower, the row turns gold and the next double-click buys it.
    r:SetScript("OnMouseDown", function(self, button)
        local e = self.entry
        UI.dropFocus()
        if button == "LeftButton" and e and not e.gone and not IsShiftKeyDown() then
            ns.Buy.prepareRow(e.d.key)
        end
    end)
    r:SetScript("OnDoubleClick", function(self, button)
        local e = self.entry
        if button ~= "LeftButton" or not e or IsShiftKeyDown() then
            return
        end
        if e.gone then
            return UI.say("gone", e.d)
        end
        ns.Buy.press("row", e.d.key)
    end)
    r:SetScript("OnEnter", function(self)
        local e = self.entry
        if not e then
            return
        end
        GameTooltip:SetOwner(self, "ANCHOR_LEFT")
        if e.d.link then
            GameTooltip:SetHyperlink(e.d.link)
        else
            GameTooltip:SetItemByID(e.d.id)
        end
        local p = e.plan
        GameTooltip:AddLine(" ")
        if e.gone then
            GameTooltip:AddLine("Gone: bought, sold or ignored.", 0.6, 0.6, 0.6)
        else
            GameTooltip:AddDoubleLine("One click buys", (p.qty > 1 and (p.qty .. " for ") or "") .. ns.money(p.cost), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("A merchant pays", ns.money(p.value), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddDoubleLine("Profit", ns.money(p.profit), 1, 0.82, 0, 1, 1, 1)
            GameTooltip:AddLine("Double-click: buy this one · Right-click: ignore it", 0.6, 0.6, 0.6)
        end
        GameTooltip:Show()
    end)
    r:SetScript("OnLeave", hideTip)
    r:EnableMouseWheel(true)
    r:SetScript("OnMouseWheel", function(_, delta)
        UI.scroll(delta)
    end)
    return r
end

local function checkbox(f, x, y, key, label, tip)
    local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    cb:SetPoint("TOPLEFT", x, y)
    cb.label = font(cb, "GameFontHighlightSmall", "LEFT")
    cb.label:SetPoint("LEFT", cb, "RIGHT", 1, 1)
    cb.label:SetText(label)
    cb:SetHitRectInsets(0, -140, 0, 0)
    cb.key = key
    cb:SetScript("OnClick", function(self)
        ns.S[key] = self:GetChecked() and true or false
        ns.Scan.settingsChanged(key == "grays")
        UI.dirty()
    end)
    setTip(cb, label, tip)
    return cb
end

local function moneyBox(f, x, y, key, allowZero)
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    e:SetSize(76, 20)
    e:SetPoint("TOPLEFT", x, y)
    e:SetAutoFocus(false)
    e:SetMaxLetters(16)
    function e.show()
        local v = ns.S[key]
        e:SetText((allowZero and v == 0) and "" or ns.money(v, true))
    end
    local function apply()
        local v = ns.parseMoney(e:GetText())
        if v and (v > 0 or allowZero) and v ~= ns.S[key] then
            ns.S[key] = v
            ns.Scan.settingsChanged()
            UI.dirty()
        end
        e.show()
    end
    e:SetScript("OnEnterPressed", function(self)
        self:ClearFocus()
    end)
    e:SetScript("OnEscapePressed", function(self)
        e.show()
        self:ClearFocus()
    end)
    e:SetScript("OnEditFocusLost", apply)
    return e
end

function UI.create()
    if UI.frame then
        return UI.frame
    end
    local f = CreateFrame("Frame", "VendorFlipFrame", UIParent, "BackdropTemplate")
    UI.frame = f
    f:SetSize(W, 482)
    f:SetFrameStrata("HIGH")
    f:SetBackdrop(BACKDROP)
    f:SetBackdropColor(0, 0, 0, 0.92)
    makeMovable(f, UI.savePosition)
    f:Hide()
    f:SetScript("OnShow", function()
        UI.refresh()
    end)

    local title = font(f, "GameFontNormal", "LEFT")
    title:SetPoint("TOPLEFT", PAD, -11)
    title:SetText("VendorFlip |cff888888" .. ns.VERSION .. "|r")
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        f:Hide()
    end)

    f.status = font(f, "GameFontHighlightSmall", "LEFT")
    f.status:SetPoint("TOPLEFT", PAD, -29)
    f.status:SetWidth(IW)
    f.status:SetTextColor(0.75, 0.75, 0.75)

    f.buy = createBuyButton(f)

    f.say = font(f, "GameFontHighlightSmall", "LEFT")
    f.say:SetPoint("TOPLEFT", PAD, -110)
    f.say:SetWidth(IW)

    f.ignoreBtn = panelButton(f, "Ignore item", 96)
    f.ignoreBtn:SetPoint("TOPLEFT", PAD - 2, -128)
    f.ignoreBtn:SetScript("OnClick", function()
        UI.ignoreCurrent()
    end)
    f.pauseBtn = panelButton(f, "Pause", 72)
    f.pauseBtn:SetPoint("LEFT", f.ignoreBtn, "RIGHT", 4, 0)
    f.pauseBtn:SetScript("OnClick", function()
        ns.Scan.togglePause()
    end)
    f.stats = CreateFrame("Frame", nil, f)
    f.stats:SetSize(170, 20)
    f.stats:SetPoint("TOPRIGHT", -PAD, -129)
    f.stats.text = font(f.stats, "GameFontHighlightSmall", "RIGHT")
    f.stats.text:SetAllPoints()
    f.stats:EnableMouse(true)
    f.stats:SetScript("OnEnter", function(self)
        local st, s = ns.db.stats, ns.session
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:SetText("Flips bought", 1, 1, 1)
        GameTooltip:AddDoubleLine("This session", s.bought .. " for " .. ns.money(s.spent), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("  merchants pay", ns.money(s.value) .. " (+" .. ns.money(s.value - s.spent) .. ")", 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("All time", st.bought .. " for " .. ns.money(st.spent), 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddDoubleLine("  merchants pay", ns.money(st.value) .. " (+" .. ns.money(st.value - st.spent) .. ")", 1, 0.82, 0, 1, 1, 1)
        GameTooltip:AddLine("Bought items arrive in your mailbox. Sell them to any merchant.", 0.6, 0.6, 0.6, true)
        GameTooltip:Show()
    end)
    f.stats:SetScript("OnLeave", hideTip)

    local head = CreateFrame("Frame", nil, f)
    head:SetSize(LIST_W, 16)
    head:SetPoint("TOPLEFT", PAD, -158)
    head:EnableMouseWheel(true)
    head:SetScript("OnMouseWheel", function(_, delta)
        UI.scroll(delta)
    end)
    local h1 = font(head, "GameFontNormalSmall", "LEFT")
    h1:SetPoint("LEFT", 0, 0)
    h1:SetText("Deals")
    local h2 = font(head, "GameFontNormalSmall", "RIGHT")
    h2:SetPoint("RIGHT", -86, 0)
    h2:SetWidth(84)
    h2:SetText("Pay")
    local h3 = font(head, "GameFontNormalSmall", "RIGHT")
    h3:SetPoint("RIGHT", 0, 0)
    h3:SetWidth(84)
    h3:SetText("Profit")
    f.more = font(head, "GameFontDisableSmall", "LEFT")
    f.more:SetPoint("LEFT", h1, "RIGHT", 5, 0)

    -- Search: shows only the deals whose name has every word typed ("murph", "ridge boar").
    local ok, box = pcall(CreateFrame, "EditBox", "VendorFlipSearchBox", f, "SearchBoxTemplate")
    if not ok or type(box) ~= "table" then
        box = CreateFrame("EditBox", nil, f, "InputBoxTemplate") -- a client without the template
    end
    f.search = box
    box:SetSize(128, 20)
    box:SetPoint("LEFT", head, "LEFT", 98, 0)
    box:SetAutoFocus(false)
    box:SetMaxLetters(40)
    if type(box.Instructions) == "table" then
        box.Instructions:SetText("Search deals")
    end
    box:HookScript("OnTextChanged", function(self)
        UI.setFilter(self:GetText())
    end)

    f.rows = {}
    for i = 1, ROWS do
        f.rows[i] = createRow(f, i)
    end
    -- The rows and the scrollbar: while the pointer is here the rows hold still.
    f.listArea = CreateFrame("Frame", nil, f)
    f.listArea:SetPoint("TOPLEFT", PAD, LIST_TOP)
    f.listArea:SetSize(IW, ROWS * ROW_H)
    f.scroll = UI.createScrollBar(f.listArea)
    f.empty = font(f, "GameFontDisableSmall", "CENTER")
    f.empty:SetPoint("TOP", f, "TOP", 0, LIST_TOP - 56)
    f.empty:SetWidth(IW)
    f.empty:SetWordWrap(true)
    f.empty:SetText("No deals yet. They show up here, most profitable first.")

    local y = LIST_TOP - ROWS * ROW_H - 8
    f.checks = {
        checkbox(
            f,
            PAD - 2,
            y,
            "ignoreUnique",
            "Ignore unique items",
            "Skip items you can carry only one of (tooltip: Unique), or only a few (Unique (N)). Extra copies would wait in the mailbox, one trip to a merchant per copy. Unique-Equipped items are still bought: that only limits wearing them."
        ),
        checkbox(
            f,
            PAD + 176,
            y,
            "commodities",
            "Trade goods (stacks)",
            "Buy stackable goods too (cloth, herbs, ore...). One click buys every unit listed below vendor price. The auction house quotes the price first: if it went up and the click would earn less than your minimum, nothing is bought."
        ),
        checkbox(f, PAD - 2, y - 24, "grays", "Gray (junk) items", "Include gray items: merchants buy them too."),
        checkbox(
            f,
            PAD + 176,
            y - 24,
            "sound",
            "Sound on new deals",
            "Play a sound when a new deal shows up (at most every 10 seconds, and not while you are clicking)."
        ),
    }

    local l1 = font(f, "GameFontHighlightSmall", "LEFT")
    l1:SetPoint("TOPLEFT", PAD, y - 58)
    l1:SetText("Min profit / click")
    f.minBox = moneyBox(f, PAD + 104, y - 54, "minProfit", false)
    setTip(f.minBox, "Min profit per click", "A click must earn at least this much (what a merchant pays minus the price). Type 20c, 1s 50c, 2g ...")
    local l2 = font(f, "GameFontHighlightSmall", "LEFT")
    l2:SetPoint("TOPLEFT", PAD + 190, y - 58)
    l2:SetText("Max spend")
    f.maxBox = moneyBox(f, PAD + 262, y - 54, "maxPrice", true)
    setTip(f.maxBox, "Max spend per click", "One click never spends more than this. Leave it empty for no limit.")

    f.ignoredBtn = panelButton(f, "Ignored items (0)", 150)
    f.ignoredBtn:SetPoint("TOPLEFT", PAD - 2, y - 86)
    f.ignoredBtn:SetScript("OnClick", function()
        UI.toggleIgnored()
    end)
    local hint = font(f, "GameFontDisableSmall", "LEFT")
    hint:SetPoint("TOPLEFT", PAD, y - 116)
    hint:SetWidth(IW)
    hint:SetWordWrap(true)
    hint:SetText("Spam Buy for the best deal, or double-click any deal to buy that one. Key: Options > Keybindings > VendorFlip.")

    UI.restorePosition()
    return f
end

-- A thin scrollbar right of the deal rows: drag it, click the track, or use the mouse wheel.
function UI.createScrollBar(parent)
    local sb = CreateFrame("Slider", "VendorFlipDealsScrollBar", parent)
    sb:SetOrientation("VERTICAL")
    sb:SetPoint("TOPRIGHT", parent, "TOPRIGHT", 0, 0)
    sb:SetSize(SB_W, ROWS * ROW_H)
    sb:EnableMouse(true)
    local track = sb:CreateTexture(nil, "BACKGROUND")
    track:SetAllPoints()
    track:SetColorTexture(1, 1, 1, 0.07)
    sb:SetThumbTexture("Interface\\Buttons\\WHITE8X8")
    sb.thumb = sb:GetThumbTexture()
    sb.thumb:SetSize(SB_W, 24)
    sb.thumb:SetVertexColor(0.85, 0.7, 0.3, 0.8)
    sb:SetMinMaxValues(0, 0)
    sb:SetValueStep(1)
    if sb.SetObeyStepOnDrag then
        sb:SetObeyStepOnDrag(true)
    end
    sb:SetValue(0)
    sb:SetScript("OnValueChanged", function(_, value)
        if UI.syncing then
            return
        end
        local o = floor(value + 0.5)
        if o ~= UI.offset then
            UI.offset = o
            UI.refresh()
        end
    end)
    sb:EnableMouseWheel(true)
    sb:SetScript("OnMouseWheel", function(_, delta)
        UI.scroll(delta)
    end)
    sb:SetScript("OnEnter", function(self)
        self.thumb:SetVertexColor(1, 0.85, 0.4, 1)
    end)
    sb:SetScript("OnLeave", function(self)
        self.thumb:SetVertexColor(0.85, 0.7, 0.3, 0.8)
    end)
    sb:Hide()
    return sb
end

-- The scrollbar follows the list (its length, the rows shown).
local function syncScrollBar(sb, n)
    local maxOff = max(0, n - ROWS)
    if maxOff == 0 then
        sb:Hide()
        return
    end
    UI.syncing = true
    sb:SetMinMaxValues(0, maxOff)
    if not (sb.IsDraggingThumb and sb:IsDraggingThumb()) then
        sb:SetValue(UI.offset)
    end
    UI.syncing = false
    sb.thumb:SetHeight(max(14, floor(ROWS * ROW_H * ROWS / n + 0.5)))
    sb:Show()
end

-- Typing in the search box: the list shows only deals whose name has every word typed.
function UI.setFilter(text)
    local terms = {}
    for w in tostring(text or ""):lower():gmatch("%S+") do
        terms[#terms + 1] = w
    end
    local key = table.concat(terms, " ")
    if key == UI.filterKey then
        return
    end
    UI.terms, UI.filterKey = terms, key
    UI.offset, UI.frozen = 0, nil
    UI.refresh()
end

-- The deal's name as shown, ending included ("of the Boar"), lower case.
local function searchName(d)
    local src = d.link or d.name or ""
    if d.searchFor ~= src then
        d.searchFor = src
        local name = (d.link and d.link:match("%[(.-)%]")) or d.name or ("item " .. tostring(d.id))
        d.searchName = name:lower()
    end
    return d.searchName
end

local function matches(d)
    local name = searchName(d)
    for _, w in ipairs(UI.terms) do
        if not name:find(w, 1, true) then
            return false
        end
    end
    return true
end

-- Typing goes to a box only while you type in it: a click on Buy or a deal hands the keys back
-- (your Buy key would type into the box otherwise).
function UI.dropFocus()
    local f = UI.frame
    if not f then
        return
    end
    for _, box in ipairs({ f.search, f.minBox, f.maxBox }) do
        if box and box:HasFocus() then
            box:ClearFocus()
        end
    end
end

function UI.savePosition()
    local p, _, rp, x, y = UI.frame:GetPoint(1)
    if p then
        ns.db.point = { p, rp, floor(x + 0.5), floor(y + 0.5) }
    end
end

function UI.restorePosition()
    local f = UI.frame
    f:ClearAllPoints()
    local p = ns.db and ns.db.point
    if type(p) == "table" and type(p[1]) == "string" and type(p[3]) == "number" then
        f:SetPoint(p[1], UIParent, p[2], p[3], p[4])
    else
        f:SetPoint("RIGHT", UIParent, "RIGHT", -60, 40)
    end
end

function UI.resetPosition()
    if ns.db then
        ns.db.point = nil
    end
    if UI.frame then
        UI.restorePosition()
    end
end

function UI.open()
    UI.create()
    UI.frame:Show()
    UI.dirty()
end

function UI.close()
    UI.hideIconTip()
    if UI.frame then
        UI.frame.search:SetText("") -- each visit starts with the whole list
        UI.frame.search:ClearFocus()
        UI.setFilter("")
        UI.frame:Hide()
    end
    if UI.ignoredFrame then
        UI.ignoredFrame:Hide()
    end
end

function UI.toggle()
    UI.create()
    if UI.frame:IsShown() then
        UI.frame:Hide()
    else
        UI.frame:Show()
    end
end

function UI.buyHovered()
    local b = UI.frame and UI.frame.buy
    return b ~= nil and b:IsVisible() and b:IsMouseOver() and GetTime() - ns.state.lastPressAt < 20
end

-- Whether the pointer is on the deals (rows or scrollbar), and since when.
function UI.trackList(t)
    local a = UI.frame and UI.frame.listArea
    local over = a ~= nil and a:IsVisible() and a:IsMouseOver() or false
    if over then
        UI.listEnterAt = UI.listEnterAt or t
    else
        UI.listEnterAt = nil
    end
    return over
end

-- The pointer is on the deals, aiming at one: true for LIST_HOLD seconds after it came there or
-- after your last press, so a pointer just left there does not stop the scan for good.
function UI.listHovered(t)
    if not UI.trackList(t) then
        return false
    end
    local hold = ns.Scan.LIST_HOLD
    return t - UI.listEnterAt < hold or t - ns.state.lastPressAt < hold
end

function UI.scroll(delta)
    local n = UI.list and #UI.list or 0
    UI.offset = max(0, min(max(0, n - ROWS), UI.offset - delta))
    UI.refresh()
end

function UI.ignoreCurrent()
    local d = UI.current
    if d then
        ns.ignore(d.id, d.name)
        UI.say("ignored", d)
    end
end

function UI.dirty()
    isDirty = true
    if UI.frame and not ns.state.open then
        UI.refresh() -- no frame loop while the auction house is closed
    end
end

function UI.tick(t)
    UI.trackList(t)
    if sayUntil and t > sayUntil and UI.frame then
        sayUntil = nil
        UI.frame.say:SetText("")
    end
    if (isDirty and t - lastRefresh >= 0.1) or t - lastRefresh >= 0.5 then
        UI.refresh(t)
    end
end

-- Feedback under the Buy button.
function UI.say(kind, o)
    local f = UI.frame
    if not f then
        return
    end
    local name = o and (o.link or o.name) or "it"
    local text, r, g, b = nil, 0.75, 0.75, 0.75
    if kind == "bought" or kind == "boughtLate" then
        local value = o.vendor * o.qty
        text = ("%s %s%s for %s, a merchant pays %s (|cff33ff33+|r%s)"):format(
            kind == "bought" and "Bought" or "It went through after all:",
            name,
            o.qty > 1 and (" x" .. o.qty) or "",
            ns.money(o.cost),
            ns.money(value),
            ns.money(value - o.cost)
        )
        r, g, b = 0.6, 1, 0.6
    elseif kind == "busy" then
        text = "Buying " .. name .. " ..."
    elseif kind == "arming" then
        text, r, g, b = "Getting " .. name .. " ready, click again.", 1, 0.82, 0
    elseif kind == "rowArming" then
        text, r, g, b = "Getting " .. name .. " ready: double-click it again.", 1, 0.82, 0
    elseif kind == "wait" then
        text = "The auction house is answering a request, click again."
    elseif kind == "rowWait" then
        text = "The auction house is answering a request: double-click " .. name .. " again."
    elseif kind == "none" then
        text = "No deals right now. VendorFlip keeps scanning."
    elseif kind == "money" then
        text = o and ("Not enough gold (or over your max spend) for " .. name .. ".")
            or "Not enough gold (or over your max spend) for the deals listed."
        r, g, b = 1, 0.35, 0.35
    elseif kind == "price" then
        text, r, g, b = name .. ": the price went up, nothing bought.", 1, 0.6, 0.2
    elseif kind == "gone" then
        text, r, g, b = (o and name or "That deal") .. " is gone.", 1, 0.6, 0.2
    elseif kind == "dropped" then
        text, r, g, b = "The auction house dropped that click, click again.", 1, 0.6, 0.2
    elseif kind == "noanswer" then
        text, r, g, b = "No answer for " .. name .. " yet. If it goes through, it is counted.", 1, 0.6, 0.2
    elseif kind == "noquote" then
        text, r, g, b = "No price came for " .. name .. ", nothing bought.", 1, 0.6, 0.2
    elseif kind == "ignored" then
        text = "Ignoring " .. name .. ". Undo in Ignored items."
    else
        text, r, g, b = name .. ": the auction house refused it (probably sold).", 1, 0.6, 0.2
    end
    f.say:SetText(text)
    f.say:SetTextColor(r, g, b)
    sayUntil = GetTime() + 4
end

-- The deals for the list, best first, only those the search matches. While the pointer is over the
-- list, rows keep their places, so a click or double-click lands on the deal it aimed at: a deal
-- that went away shows as gone, and new ones wait until the pointer leaves.
function UI.listEntries(t)
    local fresh = ns.Scan.sortedDeals(t)
    UI.total = #fresh
    if #UI.terms > 0 then
        local kept = {}
        for _, e in ipairs(fresh) do
            if matches(e.d) then
                kept[#kept + 1] = e
            end
        end
        fresh = kept
    end
    local area = UI.frame.listArea
    if not (UI.frozen and area and area:IsMouseOver()) then
        UI.frozen, UI.frozenLast = {}, {}
        for i, e in ipairs(fresh) do
            UI.frozen[i] = e.d.key
            UI.frozenLast[e.d.key] = e
        end
        return fresh
    end
    local byKey = {}
    for _, e in ipairs(fresh) do
        byKey[e.d.key] = e
    end
    local out = {}
    for i, key in ipairs(UI.frozen) do
        local e = byKey[key]
        if e then
            UI.frozenLast[key] = e
            out[i] = e
        else
            local last = UI.frozenLast[key]
            out[i] = { d = last.d, plan = last.plan, gone = true }
        end
    end
    return out
end

function UI.refresh(t)
    local f = UI.frame
    isDirty = false
    if not f or not f:IsShown() or not ns.db then
        return
    end
    t = t or GetTime()
    lastRefresh = t
    local Scan = ns.Scan
    f.status:SetText(Scan.status(t))

    -- The Buy button shows exactly what the next click does: always the most profitable deal.
    local b = f.buy
    local op = ns.Buy.current()
    local d, plan, ready
    if ns.state.open then
        d, plan, ready = Scan.target(t)
    end
    UI.current = d
    local hint = ""
    if op then
        paint(b, "busy")
        local dd = ns.state.deals[op.key]
        b.icon:SetTexture(itemIcon(op.id, dd and dd.icon))
        b.title:SetText("Buying " .. (op.name or "..."))
        b.sub:SetText(
            op.kind == "commodity" and (op.state == "quote" and "Asking for the price..." or "Price OK, buying...")
                or "Waiting for the auction house..."
        )
        b.profit:SetText("")
        UI.shownItem = { key = op.key, id = op.id, link = op.link or (dd and dd.link) }
    elseif d then
        paint(b, ready and "ready" or "arming")
        b.icon:SetTexture(itemIcon(d.id, d.icon))
        b.title:SetText(colorName(d) .. (plan.qty > 1 and (" |cffffffffx" .. plan.qty .. "|r") or ""))
        b.sub:SetText(("Pay %s  ·  vendor %s"):format(ns.money(plan.cost), ns.money(plan.value)))
        b.profit:SetText("|cff33ff33+|r" .. ns.money(plan.profit))
        if not ready then
            hint = "getting ready"
        end
        UI.shownItem = { key = d.key, id = d.id, link = d.link }
    else
        paint(b, "none")
        b.icon:SetTexture(COIN)
        b.title:SetText(Scan.anyDeal() and "Deals need more gold" or "No deals yet")
        b.sub:SetText(ns.state.open and "The most profitable deal shows up here." or "Open the auction house.")
        b.profit:SetText("")
        UI.shownItem = nil
    end
    b.hint:SetText(hint)
    b.sub:SetPoint("RIGHT", b, "RIGHT", hint == "" and -10 or -108, 0)

    local list = ns.state.open and UI.listEntries(t) or {}
    UI.list = list
    UI.offset = max(0, min(UI.offset, #list - ROWS))
    syncScrollBar(f.scroll, #list)
    local want = ns.state.rowWant and ns.state.rowWant.key
    for i, row in ipairs(f.rows) do
        local e = list[i + UI.offset]
        row.entry = e
        if e then
            local dd, p = e.d, e.plan
            row.icon:SetTexture(itemIcon(dd.id, dd.icon))
            row.icon:SetDesaturated(e.gone == true)
            local wanted = not e.gone and dd.key == want
            row.want:SetShown(wanted)
            row.sel:SetShown(not e.gone and not wanted and dd == UI.current)
            if e.gone then
                row.name:SetText("|cff808080" .. (colorName(dd):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "")) .. "|r")
                row.pay:SetText("")
                row.profit:SetText("|cff808080gone|r")
            else
                local extra = ""
                if p.qty > 1 then
                    extra = " |cffffffffx" .. p.qty .. "|r"
                else
                    local n = Scan.clicksLeft(dd)
                    if n > 1 then
                        extra = " |cff888888(" .. n .. ")|r"
                    end
                end
                row.name:SetText(colorName(dd) .. extra)
                row.pay:SetText(ns.money(p.cost))
                if e.why then
                    row.profit:SetText(e.why == "cap" and "|cffff5555over max|r" or "|cffff5555need gold|r")
                else
                    row.profit:SetText("|cff33ff33+|r" .. ns.money(p.profit))
                end
            end
            row:Show()
        else
            row:Hide()
        end
    end
    local searching = #UI.terms > 0
    if searching and (UI.total or 0) > 0 then
        f.empty:SetText(('No deals match "%s".'):format((UI.filterKey:gsub("|", "||"))))
    else
        f.empty:SetText("No deals yet. They show up here, most profitable first.")
    end
    f.empty:SetShown(#list == 0)
    if searching then
        f.more:SetText(("(%d/%d)"):format(#list, UI.total or 0))
    else
        f.more:SetText(#list > 0 and ("(%d)"):format(#list) or "")
    end

    local s = ns.session
    f.stats.text:SetText(("Session: %d bought · |cff33ff33+|r%s"):format(s.bought, ns.money(s.value - s.spent)))
    f.pauseBtn:SetText(ns.state.paused and "Resume" or "Pause")
    f.ignoreBtn:SetEnabled(UI.current ~= nil)
    f.ignoredBtn:SetText(("Ignored items (%d)"):format(ns.ignoredCount()))
    for _, cb in ipairs(f.checks) do
        cb:SetChecked(ns.S[cb.key] and true or false)
    end
    if not f.minBox:HasFocus() then
        f.minBox.show()
    end
    if not f.maxBox:HasFocus() then
        f.maxBox.show()
    end
    if UI.ignoredFrame and UI.ignoredFrame:IsShown() then
        UI.refreshIgnored()
    end
end

---------------------------------------------------------------------------------------------------
-- Ignored items
---------------------------------------------------------------------------------------------------
local function createIgnored()
    local g = CreateFrame("Frame", "VendorFlipIgnoredFrame", UIParent, "BackdropTemplate")
    UI.ignoredFrame = g
    g:SetSize(290, 400)
    g:SetFrameStrata("HIGH")
    g:SetBackdrop(BACKDROP)
    g:SetBackdropColor(0, 0, 0, 0.94)
    makeMovable(g)
    g:Hide()
    g:SetScript("OnShow", function()
        UI.refreshIgnored()
    end)
    local title = font(g, "GameFontNormal", "LEFT")
    title:SetPoint("TOPLEFT", PAD, -11)
    title:SetText("VendorFlip: ignored items")
    g.more = font(g, "GameFontDisableSmall", "LEFT")
    g.more:SetPoint("LEFT", title, "RIGHT", 6, 0)
    local close = CreateFrame("Button", nil, g, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function()
        g:Hide()
    end)
    g.rows = {}
    for i = 1, IGNORED_ROWS do
        local r = CreateFrame("Frame", nil, g)
        r:SetSize(290 - 2 * PAD, 20)
        r:SetPoint("TOPLEFT", PAD, -34 - (i - 1) * 20)
        r:EnableMouse(true)
        r:EnableMouseWheel(true)
        r:SetScript("OnMouseWheel", function(_, delta)
            UI.scrollIgnored(delta)
        end)
        r.icon = r:CreateTexture(nil, "ARTWORK")
        r.icon:SetSize(16, 16)
        r.icon:SetPoint("LEFT", 0, 0)
        r.name = font(r, "GameFontHighlightSmall", "LEFT")
        r.name:SetPoint("LEFT", 20, 0)
        r.name:SetWidth(170)
        r.header = font(r, "GameFontNormalSmall", "LEFT")
        r.header:SetPoint("LEFT", 0, -2)
        r.header:SetWidth(290 - 2 * PAD)
        r.remove = panelButton(r, "Remove", 70)
        r.remove:SetHeight(18)
        r.remove:SetPoint("RIGHT", 0, 0)
        r.remove:SetScript("OnClick", function()
            if r.id then
                ns.unignore(r.id)
                UI.refreshIgnored()
            end
        end)
        r:SetScript("OnEnter", function(self)
            if self.id then
                GameTooltip:SetOwner(self, "ANCHOR_LEFT")
                GameTooltip:SetItemByID(self.id)
                if self.refused then
                    GameTooltip:AddLine(" ")
                    GameTooltip:AddLine("Merchants won't buy this, so VendorFlip never buys it. Remove it only if a merchant does buy it.", 1, 0.6, 0.2, true)
                end
                GameTooltip:Show()
            end
        end)
        r:SetScript("OnLeave", hideTip)
        g.rows[i] = r
    end
    g.empty = font(g, "GameFontDisableSmall", "CENTER")
    g.empty:SetPoint("TOP", g, "TOP", 0, -60)
    g.empty:SetWidth(290 - 2 * PAD)
    g.empty:SetText("Nothing ignored.")
    g.clear = panelButton(g, "Clear mine", 90)
    g.clear:SetPoint("BOTTOMLEFT", PAD - 2, 12)
    g.clear:SetScript("OnClick", function(self)
        if self.armed and GetTime() - self.armed < 3 then
            self.armed = nil
            wipe(ns.db.ignored)
            ns.Scan.settingsChanged()
            UI.refreshIgnored()
            UI.dirty()
        else
            self.armed = GetTime()
            self:SetText("Sure? Click")
            C_Timer.After(3, function()
                self.armed = nil
                self:SetText("Clear mine")
            end)
        end
    end)
    setTip(g.clear, "Clear mine", "Removes every item you ignored (click twice). Items merchants won't buy stay on the list.")
    g.hint = font(g, "GameFontDisableSmall", "LEFT")
    g.hint:SetPoint("BOTTOMLEFT", PAD + 96, 18)
    g.hint:SetWidth(290 - 2 * PAD - 96)
    g.hint:SetText("Add: right-click a deal, or Ignore item.")
    return g
end

function UI.toggleIgnored()
    if UI.ignoredFrame and UI.ignoredFrame:IsShown() then
        UI.ignoredFrame:Hide()
    else
        UI.showIgnored()
    end
end

function UI.showIgnored()
    UI.create()
    local g = UI.ignoredFrame or createIgnored()
    g:ClearAllPoints()
    if UI.frame:IsShown() then
        g:SetPoint("TOPRIGHT", UI.frame, "TOPLEFT", -4, 0)
    else
        g:SetPoint("CENTER", UIParent, "CENTER", 0, 0)
    end
    UI.ignoredOffset = 0
    g:Show()
    UI.refreshIgnored()
end

function UI.scrollIgnored(delta)
    local n = UI.ignoredList and #UI.ignoredList or 0
    UI.ignoredOffset = max(0, min(max(0, n - IGNORED_ROWS), UI.ignoredOffset - delta))
    UI.refreshIgnored()
end

function UI.refreshIgnored()
    local g = UI.ignoredFrame
    if not g or not ns.db then
        return
    end
    local function entry(id, saved, refused)
        local c = ns.info(id)
        local name = (c and c.name) or (type(saved) == "string" and saved) or ns.MERCHANT_REFUSES[id]
        return {
            id = id,
            name = name or ("item " .. tostring(id)),
            icon = c and c.icon,
            quality = c and c.quality,
            refused = refused,
        }
    end
    local function byName(a, b)
        return a.name:lower() < b.name:lower()
    end
    local mine, refused = {}, {}
    for id, name in pairs(ns.db.ignored) do
        mine[#mine + 1] = entry(id, name, false)
    end
    for id in pairs(ns.db.refused) do
        if not ns.db.ignored[id] then
            refused[#refused + 1] = entry(id, nil, true)
        end
    end
    table.sort(mine, byName)
    table.sort(refused, byName)
    local list = {}
    if #mine > 0 then
        list[#list + 1] = { header = ("Ignored by you (%d)"):format(#mine) }
        for _, e in ipairs(mine) do
            list[#list + 1] = e
        end
    end
    if #refused > 0 then
        list[#list + 1] = { header = ("Merchants won't buy (%d)"):format(#refused) }
        for _, e in ipairs(refused) do
            list[#list + 1] = e
        end
    end
    UI.ignoredList = list
    UI.ignoredOffset = max(0, min(UI.ignoredOffset, #list - IGNORED_ROWS))
    for i, r in ipairs(g.rows) do
        local e = list[i + UI.ignoredOffset]
        r.id, r.refused = nil, nil
        if e and e.header then
            r.header:SetText(e.header)
            r.header:Show()
            r.icon:Hide()
            r.name:Hide()
            r.remove:Hide()
            r:Show()
        elseif e then
            r.id, r.refused = e.id, e.refused
            r.header:Hide()
            r.icon:SetTexture(itemIcon(e.id, e.icon))
            r.icon:Show()
            r.name:SetText("|cff" .. (QUALITY[e.quality or 1] or "ffffff") .. e.name .. "|r")
            r.name:Show()
            r.remove:Show()
            r:Show()
        else
            r:Hide()
        end
    end
    g.empty:SetShown(#list == 0)
    g.more:SetText(#list > IGNORED_ROWS and "(scroll)" or "")
end
