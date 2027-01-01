-- A model of the WoW Forever client and auction house server, with the behaviour seen in game
-- (auxForever docs/forever-auction-house.md, ForeverFlip AH.lua/Trade.lua comments):
--  * PlaceBid / StartCommoditiesPurchase need a hardware event; ConfirmCommoditiesPurchase does not.
--  * An item auction is sold only from the server's last item search; otherwise the purchase is
--    dropped without any answer.
--  * A purchase sent while another message is in flight is thrown away (THROTTLED_MESSAGE_DROPPED).
--  * A search of an item nobody sells is never answered.
--  * Browse answers come page by page: UPDATED for the first, ADDED(rows) for the rest.
M = {
    time = 1000,
    money = 0,
    errors = {},
    chat = {},
    sounds = 0,
    hardware = false,
    cfg = {},
    log = {},
}

function M.reset_cfg()
    M.cfg = {
        latency = 0.25,
        pageSize = 50,
        purchaseEvent = true, -- AUCTION_HOUSE_PURCHASE_COMPLETED after an item buyout
        itemPurchasedEvent = false,
        autoUpdate = true, -- the server sends the item's new results after a buyout
        dbErrorBeforeSuccess = false, -- AUCTION_HOUSE_SHOW_ERROR(DatabaseError) right before a success
        moneyFirst = true, -- PLAYER_MONEY before the purchase event
        silentPurchase = false, -- the server never answers purchases
        stuckThrottle = false, -- IsThrottledMessageSystemReady stays false
        loadDelay = 0.1,
    }
end
M.reset_cfg()

---------------------------------------------------------------------------------------------------
-- Clock, scheduler, events
---------------------------------------------------------------------------------------------------
local queue = {}
local seq = 0
function M.schedule(delay, fn)
    seq = seq + 1
    queue[#queue + 1] = { at = M.time + delay, seq = seq, fn = fn }
end

function GetTime()
    return M.time
end
local prof = 0
function debugprofilestop()
    prof = prof + 0.004
    return prof
end
function GetTimePreciseSec()
    return M.time
end
function time()
    return math.floor(M.time)
end

local frames = {}
local eventFrames = {}

function M.fire(event, ...)
    M.log[#M.log + 1] = event
    for _, f in ipairs(frames) do
        if f._events and f._events[event] and f._scripts.OnEvent then
            f._scripts.OnEvent(f, event, ...)
        end
    end
end

function M.step(dt)
    M.time = M.time + dt
    -- deliver due server events in order
    while true do
        local best, bi
        for i, e in ipairs(queue) do
            if e.at <= M.time and (not best or e.at < best.at or (e.at == best.at and e.seq < best.seq)) then
                best, bi = e, i
            end
        end
        if not best then
            break
        end
        table.remove(queue, bi)
        best.fn()
    end
    for _, f in ipairs(frames) do
        if f._scripts.OnUpdate and f:IsVisible() then
            f._scripts.OnUpdate(f, dt)
        end
    end
end

function M.run(seconds, dt)
    dt = dt or 0.05
    local n = math.floor(seconds / dt + 0.5)
    for _ = 1, n do
        M.step(dt)
    end
end

-- run until cond() or timeout; returns true if cond met
function M.waitFor(cond, timeout, dt)
    dt = dt or 0.05
    local t0 = M.time
    while M.time - t0 < (timeout or 60) do
        if cond() then
            return true
        end
        M.step(dt)
    end
    return cond()
end

---------------------------------------------------------------------------------------------------
-- Frames
---------------------------------------------------------------------------------------------------
local Frame = {}
local FrameMT = {
    __index = function(self, k)
        local m = Frame[k]
        if m ~= nil then
            return m
        end
        if type(k) == "string" and (k:sub(1, 1) == "_" or k:sub(1, 1):lower() == k:sub(1, 1)) then
            return nil -- fields (lower case) are not methods
        end
        return function()
            return nil
        end
    end,
}

local function newObject(kind, name, parent)
    local f = setmetatable({
        _type = kind,
        _name = name,
        _parent = parent,
        _shown = true,
        _scripts = {},
        _events = {},
        _text = "",
        _enabled = true,
        _checked = false,
        _points = {},
    }, FrameMT)
    return f
end

function CreateFrame(kind, name, parent, template)
    local f = newObject(kind, name, parent)
    f._template = template
    frames[#frames + 1] = f
    if name then
        rawset(_G, name, f)
    end
    return f
end

function Frame:SetScript(name, fn)
    self._scripts[name] = fn
end
function Frame:GetScript(name)
    return self._scripts[name]
end
function Frame:HookScript(name, fn)
    local old = self._scripts[name]
    self._scripts[name] = function(...)
        if old then
            old(...)
        end
        fn(...)
    end
end
function Frame:RegisterEvent(e)
    self._events[e] = true
end
function Frame:UnregisterEvent(e)
    self._events[e] = nil
end
function Frame:IsEventRegistered(e)
    return self._events[e] == true
end
function Frame:Show()
    if not self._shown then
        self._shown = true
        if self._scripts.OnShow then
            self._scripts.OnShow(self)
        end
    end
end
function Frame:Hide()
    if self._shown then
        self._shown = false
        if self._scripts.OnHide then
            self._scripts.OnHide(self)
        end
    end
end
function Frame:SetShown(v)
    if v then
        self:Show()
    else
        self:Hide()
    end
end
function Frame:IsShown()
    return self._shown
end
function Frame:IsVisible()
    local f = self
    while f do
        if not f._shown then
            return false
        end
        f = f._parent
    end
    return true
end
function Frame:SetText(t)
    local old = self._text
    self._text = t == nil and "" or tostring(t)
    -- an edit box tells its OnTextChanged (from code: userInput false)
    if self._type == "EditBox" and old ~= self._text and self._scripts.OnTextChanged then
        self._scripts.OnTextChanged(self, false)
    end
end
-- typing into an edit box
function M.type(box, text)
    box._text = text
    if box._scripts.OnTextChanged then
        box._scripts.OnTextChanged(box, true)
    end
end
function Frame:SetSize(w, h)
    self._w, self._h = w, h
end
function Frame:SetWidth(w)
    self._w = w
end
function Frame:SetHeight(h)
    self._h = h
end
function Frame:GetWidth()
    return self._w or 0
end
function Frame:GetHeight()
    return self._h or 0
end
-- Slider
function Frame:SetMinMaxValues(a, b)
    self._min, self._max = a, b
    local v = self._value or 0
    if v < a or v > b then
        self:SetValue(math.max(a, math.min(b, v)))
    end
end
function Frame:GetMinMaxValues()
    return self._min or 0, self._max or 0
end
function Frame:SetValue(v, mouse)
    v = math.max(self._min or 0, math.min(self._max or 0, v))
    if v ~= self._value then
        self._value = v
        if self._scripts.OnValueChanged then
            self._scripts.OnValueChanged(self, v, mouse == true)
        end
    end
end
function Frame:GetValue()
    return self._value or 0
end
function Frame:SetThumbTexture()
    self._thumb = self._thumb or newObject("Texture", nil, self)
end
function Frame:GetThumbTexture()
    return self._thumb
end
-- dragging the thumb
function Frame:Drag(v)
    self._dragging = true
    self:SetValue(v, true)
    self._dragging = false
end
function Frame:IsDraggingThumb()
    return self._dragging == true
end
function Frame:GetText()
    return self._text
end
function Frame:SetChecked(v)
    self._checked = v and true or false
end
function Frame:GetChecked()
    return self._checked
end
function Frame:HasFocus()
    return self._focus == true
end
function Frame:SetFocus()
    self._focus = true
end
function Frame:ClearFocus()
    if self._focus then
        self._focus = false
        if self._scripts.OnEditFocusLost then
            self._scripts.OnEditFocusLost(self)
        end
    end
end
function Frame:SetEnabled(v)
    self._enabled = v and true or false
end
function Frame:Enable()
    self._enabled = true
end
function Frame:Disable()
    self._enabled = false
end
function Frame:IsEnabled()
    return self._enabled
end
-- The pointer is on M.mouseOver: that frame and the frames it lies in.
function Frame:IsMouseOver()
    local f = M.mouseOver
    while f do
        if f == self then
            return true
        end
        f = f._parent
    end
    return false
end
function Frame:SetPoint(...)
    self._points[1] = { ... }
end
function Frame:ClearAllPoints()
    self._points = {}
end
function Frame:GetPoint(i)
    local p = self._points[i or 1]
    if not p then
        return nil
    end
    local a, b, c, d, e = p[1], p[2], p[3], p[4], p[5]
    if type(b) == "string" then -- SetPoint(point, relPoint?) forms
        return a, UIParent, b, c or 0, d or 0
    elseif type(b) == "number" then
        return a, UIParent, a, b, c or 0
    end
    return a, b, c, d or 0, e or 0
end
function Frame:GetName()
    return self._name
end
function Frame:GetParent()
    return self._parent
end
function Frame:CreateTexture()
    return newObject("Texture", nil, self)
end
function Frame:CreateFontString()
    return newObject("FontString", nil, self)
end
function Frame:SetTexture(t)
    self._texture = t
end
function Frame:SetTextColor(r, g, b)
    self._color = { r, g, b }
end
function Frame:Click(button)
    if self._scripts.OnClick then
        M.hardware = true
        local ok, err = pcall(self._scripts.OnClick, self, button or "LeftButton", true)
        M.hardware = false
        if not ok then
            M.errors[#M.errors + 1] = err
        end
    end
end
function Frame:MouseDown(button)
    if self._scripts.OnMouseDown then
        M.hardware = true
        local ok, err = pcall(self._scripts.OnMouseDown, self, button or "LeftButton")
        M.hardware = false
        if not ok then
            M.errors[#M.errors + 1] = err
        end
    end
end
-- A double-click as the game sends it: press, release (OnClick), press, release (OnDoubleClick).
-- `gap`: seconds between the two presses (the world runs meanwhile); 0 by default.
function Frame:DoubleClick(button, gap)
    self:MouseDown(button)
    if self._scripts.OnClick then
        self:Click(button)
    end
    if gap and gap > 0 then
        M.run(gap, math.min(gap, 0.01))
    end
    self:MouseDown(button)
    if self._scripts.OnDoubleClick then
        M.hardware = true
        local ok, err = pcall(self._scripts.OnDoubleClick, self, button or "LeftButton")
        M.hardware = false
        if not ok then
            M.errors[#M.errors + 1] = err
        end
    end
end
function Frame:StartMoving() end
function Frame:StopMovingOrSizing() end

UIParent = CreateFrame("Frame", "UIParent")
GameTooltip = CreateFrame("GameTooltip", "GameTooltip", UIParent)
GameTooltip._shown = false
M.tooltipBuilds = 0
function GameTooltip:SetOwner(owner)
    self._owner = owner
    self._link, self._itemID = nil, nil
end
function GameTooltip:GetOwner()
    return self._owner
end
function GameTooltip:SetHyperlink(link)
    self._link = link
    M.tooltipBuilds = M.tooltipBuilds + 1
end
function GameTooltip:SetItemByID(id)
    self._itemID = id
    M.tooltipBuilds = M.tooltipBuilds + 1
end
function GameTooltip_Hide()
    GameTooltip:Hide()
end

---------------------------------------------------------------------------------------------------
-- Globals of the client
---------------------------------------------------------------------------------------------------
function hooksecurefunc(t, name, fn)
    if type(t) == "string" then
        t, name, fn = _G, t, name
    end
    local orig = t[name]
    t[name] = function(...)
        local r = { orig(...) }
        fn(...)
        return unpack(r)
    end
end
function geterrorhandler()
    return function(err)
        M.errors[#M.errors + 1] = tostring(err)
    end
end
function issecretvalue()
    return false
end
function print(...)
    local parts = {}
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring((select(i, ...)))
    end
    M.chat[#M.chat + 1] = table.concat(parts, " ")
end
function wipe(t)
    for k in pairs(t) do
        t[k] = nil
    end
    return t
end
function PlaySound()
    M.sounds = M.sounds + 1
end
function FlashClientIcon() end
function IsShiftKeyDown()
    return M.shift == true
end
C_Timer = {
    After = function(s, fn)
        M.schedule(s, fn)
    end,
}
C_AddOns = {
    GetAddOnMetadata = function()
        return "2.0.0"
    end,
}
ChatFrameUtil = {
    InsertLink = function(link)
        M.inserted = link
    end,
}
SlashCmdList = {}
SOUNDKIT = { RAID_WARNING = 8959 }
function GetMoney()
    return M.money
end

ITEM_UNIQUE = "Unique"
ITEM_UNIQUE_EQUIPPABLE = "Unique-Equipped"
ITEM_UNIQUE_MULTIPLE = "Unique (%d)"
ITEM_LIMIT_CATEGORY = "Unique: %s (%d)"
ITEM_LIMIT_CATEGORY_MULTIPLE = "Unique-Equipped: %s (%d)"
ERR_VENDOR_NOT_INTERESTED = "The merchant doesn't want that item."
ERR_VENDOR_DOESNT_BUY = "You cannot sell items to this merchant"

Enum = {
    AuctionHouseSortOrder = { Price = 0, Name = 1, Level = 2, Bid = 3, Buyout = 4, TimeRemaining = 5 },
    AuctionHouseFilter = {
        None = 0,
        UncollectedOnly = 1,
        UsableOnly = 2,
        CurrentExpansionOnly = 3,
        UpgradesOnly = 4,
        ExactMatch = 5,
        PoorQuality = 6,
        CommonQuality = 7,
        UncommonQuality = 8,
        RareQuality = 9,
        EpicQuality = 10,
        LegendaryQuality = 11,
        ArtifactQuality = 12,
        LegendaryCraftedItemOnly = 13,
    },
    AuctionHouseError = { NotEnoughMoney = 0, HigherBid = 1, ItemNotFound = 4, IsBusy = 7, DatabaseError = 10 },
}

---------------------------------------------------------------------------------------------------
-- Items
---------------------------------------------------------------------------------------------------
M.items = {} -- id -> { name, quality, stack, sell, class, commodity, unique }
M.cached = {}

function M.addItem(id, t)
    M.items[id] = t
    if t.cached ~= false then
        M.cached[id] = true
    end
end

C_Item = {}
function C_Item.IsItemDataCachedByID(id)
    return M.cached[id] == true
end
function C_Item.GetItemInfo(id)
    local it = M.items[id]
    if not it or not M.cached[id] then
        return nil
    end
    local link = "|cffffffff|Hitem:" .. id .. "::::::::::::|h[" .. it.name .. "]|h|r"
    return it.name, link, it.quality, 10, 1, "Type", "Sub", it.stack or 1, "", 134400 + id, it.sell, it.class or 15
end
function C_Item.RequestLoadItemDataByID(id)
    M.loadRequests = (M.loadRequests or 0) + 1
    M.schedule(M.cfg.loadDelay, function()
        if M.items[id] then
            M.cached[id] = true
            M.fire("ITEM_DATA_LOAD_RESULT", id, true)
        else
            M.fire("ITEM_DATA_LOAD_RESULT", id, false)
        end
    end)
end
function C_Item.GetItemUniquenessByID(id)
    local it = M.items[id]
    if it and it.uniqueApi then
        return true, nil, nil, nil
    end
    return false
end
function C_Item.GetItemIconByID(id)
    return 134400 + id
end
C_TooltipInfo = {}
function C_TooltipInfo.GetItemByID(id)
    local it = M.items[id]
    if not it or not M.cached[id] or it.noTooltip then
        return nil
    end
    local lines = { { leftText = it.name } }
    if it.unique then
        lines[#lines + 1] = { leftText = it.unique }
    end
    lines[#lines + 1] = { leftText = "Sell Price:" }
    return { lines = lines }
end

---------------------------------------------------------------------------------------------------
-- The auction house server
---------------------------------------------------------------------------------------------------
local S = {
    auctions = {}, -- auctionID -> { id, key = {...}, keyStr, buyout, bid, own, sold }
    tiers = {}, -- itemID -> list of { price, qty, own }
    nextID = 5000,
    inflight = 0,
    lastSearchKey = nil,
    browse = nil, -- snapshot rows
    cursor = 0,
    quote = nil,
}
M.server = S
M.client = { browse = {}, items = {}, commodities = {} }
M.searchesSent, M.browsesSent, M.moreSent, M.cancels, M.loadRequests = 0, 0, 0, 0, 0
M.purchases = { sent = 0, silentDropped = 0, dropped = 0, bought = 0, failed = 0, quotes = 0, confirms = 0 }

local function keyStr(k)
    return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0)
end
M.keyStr = keyStr

function M.key(id, level, suffix)
    return { itemID = id, itemLevel = level or 0, itemSuffix = suffix or 0, battlePetSpeciesID = 0 }
end

-- list one item auction
function M.listItem(id, buyout, opts)
    opts = opts or {}
    S.nextID = S.nextID + 1
    local key = M.key(id, opts.level, opts.suffix)
    S.auctions[S.nextID] = {
        aid = S.nextID,
        id = id,
        key = key,
        keyStr = keyStr(key),
        buyout = buyout,
        bid = opts.bid,
        own = opts.own,
    }
    return S.nextID
end

function M.listCommodity(id, price, qty, own)
    S.tiers[id] = S.tiers[id] or {}
    table.insert(S.tiers[id], { price = price, qty = qty, own = own and qty or 0 })
    table.sort(S.tiers[id], function(a, b)
        return a.price < b.price
    end)
end

function M.unlist(aid)
    if S.auctions[aid] then
        S.auctions[aid].sold = true
    end
end

local function busy()
    return S.inflight > 0
end

local function request(delay, fn)
    S.inflight = S.inflight + 1
    M.schedule(delay or (M.cfg.latencyFn and M.cfg.latencyFn()) or M.cfg.latency, function()
        S.inflight = S.inflight - 1
        fn()
    end)
end

local function bucketsFor(ks)
    local groups, order = {}, {}
    for aid, a in pairs(S.auctions) do
        if not a.sold and a.keyStr == ks and a.buyout then
            local g = groups[a.buyout .. (a.own and "o" or "")]
            if not g then
                g = { price = a.buyout, ids = {}, own = a.own }
                groups[a.buyout .. (a.own and "o" or "")] = g
                order[#order + 1] = g
            end
            table.insert(g.ids, aid)
        end
    end
    for _, g in ipairs(order) do
        table.sort(g.ids)
    end
    table.sort(order, function(a, b)
        return a.price < b.price
    end)
    local rows = {}
    for _, g in ipairs(order) do
        local a = S.auctions[g.ids[1]]
        rows[#rows + 1] = {
            itemKey = M.key(a.key.itemID, a.key.itemLevel, a.key.itemSuffix),
            auctionID = g.ids[1],
            quantity = #g.ids,
            buyoutAmount = g.price,
            containsOwnerItem = g.own and true or false,
            containsAccountItem = false,
            itemLink = "|cff1eff00|Hitem:" .. a.id .. "::::::::::::|h[" .. M.items[a.id].name .. (a.key.itemSuffix > 0 and (" of Suffix" .. a.key.itemSuffix) or "") .. "]|h|r",
        }
    end
    return rows
end

local function anyListing(ks)
    for _, a in pairs(S.auctions) do
        if not a.sold and a.keyStr == ks then
            return true
        end
    end
    return false
end

local function snapshot(query)
    local qualityAllowed
    if query and type(query.filters) == "table" and #query.filters > 0 then
        qualityAllowed = {}
        for _, f in ipairs(query.filters) do
            if f >= 6 and f <= 12 then
                qualityAllowed[f - 6] = true
            end
        end
        if not next(qualityAllowed) then
            qualityAllowed = nil
        end
    end
    local byKey = {}
    for _, a in pairs(S.auctions) do
        if not a.sold then
            local r = byKey[a.keyStr]
            local p = a.buyout or a.bid
            if a.bid and a.buyout then
                p = math.min(a.bid, a.buyout)
            end
            if not r then
                r = { itemKey = M.key(a.key.itemID, a.key.itemLevel, a.key.itemSuffix), minPrice = p, totalQuantity = 0, containsOwnerItem = false }
                byKey[a.keyStr] = r
            end
            r.minPrice = math.min(r.minPrice, p)
            r.totalQuantity = r.totalQuantity + 1
            if a.own then
                r.containsOwnerItem = true
            end
        end
    end
    for id, tiers in pairs(S.tiers) do
        local total, low = 0, nil
        for _, t in ipairs(tiers) do
            if t.qty > 0 then
                total = total + t.qty
                low = low and math.min(low, t.price) or t.price
            end
        end
        if total > 0 then
            byKey[keyStr(M.key(id))] = { itemKey = M.key(id), minPrice = low, totalQuantity = total, containsOwnerItem = false }
        end
    end
    local rows = {}
    for _, r in pairs(byKey) do
        local it = M.items[r.itemKey.itemID]
        if not qualityAllowed or qualityAllowed[it.quality] then
            rows[#rows + 1] = r
        end
    end
    table.sort(rows, function(a, b)
        if a.minPrice ~= b.minPrice then
            return a.minPrice < b.minPrice
        end
        return keyStr(a.itemKey) < keyStr(b.itemKey)
    end)
    return rows
end

local function copyRow(r)
    return {
        itemKey = M.key(r.itemKey.itemID, r.itemKey.itemLevel, r.itemKey.itemSuffix),
        minPrice = r.minPrice,
        totalQuantity = r.totalQuantity,
        containsOwnerItem = r.containsOwnerItem,
    }
end

local AH = {}
C_AuctionHouse = AH

function AH.IsThrottledMessageSystemReady()
    if M.cfg.stuckThrottle then
        return false
    end
    if M.cfg.lyingThrottle then
        return true
    end
    return not busy()
end

function AH.SendBrowseQuery(query)
    M.browsesSent = (M.browsesSent or 0) + 1
    M.lastQuery = query
    local snap = snapshot(query)
    request(nil, function()
        S.browse, S.cursor = snap, 0
        M.client.browse = {}
        local n = math.min(M.cfg.pageSize, #snap)
        for i = 1, n do
            M.client.browse[#M.client.browse + 1] = copyRow(snap[i])
        end
        S.cursor = n
        M.fire("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED")
    end)
end
function AH.SearchForFavorites()
    AH.SendBrowseQuery({ searchString = "", filters = {}, sorts = {}, itemClassFilters = {} })
end
function AH.RequestMoreBrowseResults()
    M.moreSent = (M.moreSent or 0) + 1
    request(nil, function()
        if not S.browse then
            return M.fire("AUCTION_HOUSE_BROWSE_FAILURE")
        end
        local added = {}
        local n = math.min(S.cursor + M.cfg.pageSize, #S.browse)
        for i = S.cursor + 1, n do
            local r = copyRow(S.browse[i])
            M.client.browse[#M.client.browse + 1] = r
            added[#added + 1] = copyRow(S.browse[i])
        end
        S.cursor = n
        M.fire("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", added)
    end)
end
function AH.HasFullBrowseResults()
    return S.browse ~= nil and S.cursor >= #S.browse
end
function AH.GetBrowseResults()
    local out = {}
    for i, r in ipairs(M.client.browse) do
        out[i] = copyRow(r)
    end
    return out
end

local function isCommodity(id)
    return M.items[id] and M.items[id].commodity == true
end

function AH.GetItemKeyInfo(key)
    local it = M.items[key.itemID]
    if not it or not M.cached[key.itemID] or M.noKeyInfo then
        return nil
    end
    return { itemID = key.itemID, itemName = it.name, quality = it.quality, isCommodity = it.commodity == true, isEquipment = it.class == 2 or it.class == 4 }
end

function AH.SendSearchQuery(key, sorts, separate)
    M.searchesSent = (M.searchesSent or 0) + 1
    local ks = keyStr(key)
    S.lastSearchKey = ks
    local id = key.itemID
    request(nil, function()
        if isCommodity(id) then
            local tiers = S.tiers[id] or {}
            local total = 0
            for _, t in ipairs(tiers) do
                total = total + t.qty
            end
            if total == 0 then
                return -- nobody sells it: no answer (Forever)
            end
            local rows = {}
            for _, t in ipairs(tiers) do
                if t.qty > 0 then
                    rows[#rows + 1] = { itemID = id, quantity = t.qty, unitPrice = t.price, auctionID = 0, numOwnerItems = t.own or 0, containsOwnerItem = (t.own or 0) > 0 }
                end
            end
            M.client.commodities[id] = rows
            M.fire("COMMODITY_SEARCH_RESULTS_UPDATED", id)
        else
            if not anyListing(ks) then
                return -- no answer
            end
            M.client.items[ks] = bucketsFor(ks)
            M.fire("ITEM_SEARCH_RESULTS_UPDATED", M.key(key.itemID, key.itemLevel, key.itemSuffix))
        end
    end)
end
function AH.SendSellSearchQuery(key)
    S.lastSearchKey = keyStr(key)
end
function AH.RefreshItemSearchResults(key)
    S.lastSearchKey = keyStr(key)
end
function AH.RefreshCommoditySearchResults(id) end
function AH.SearchForItemKeys() end
function AH.ReplicateItems() end

function AH.HasSearchResults(key)
    return M.client.items[keyStr(key)] ~= nil or M.client.commodities[key.itemID] ~= nil
end
function AH.GetNumItemSearchResults(key)
    local rows = M.client.items[keyStr(key)]
    return rows and #rows or 0
end
function AH.GetItemSearchResultInfo(key, i)
    local rows = M.client.items[keyStr(key)]
    return rows and rows[i]
end
function AH.HasFullItemSearchResults(key)
    return true
end
function AH.GetItemSearchResultsQuantity(key)
    local rows = M.client.items[keyStr(key)] or {}
    local n = 0
    for _, r in ipairs(rows) do
        n = n + r.quantity
    end
    return n
end
function AH.GetNumCommoditySearchResults(id)
    local rows = M.client.commodities[id]
    return rows and #rows or 0
end
function AH.GetCommoditySearchResultInfo(id, i)
    local rows = M.client.commodities[id]
    return rows and rows[i]
end
function AH.HasFullCommoditySearchResults()
    return true
end
function AH.GetCommoditySearchResultsQuantity(id)
    local n = 0
    for _, r in ipairs(M.client.commodities[id] or {}) do
        n = n + r.quantity
    end
    return n
end

local function needHardware(name)
    if not M.hardware then
        error(name .. ": hardware event required", 2)
    end
end

function AH.PlaceBid(aid, amount)
    needHardware("PlaceBid")
    M.purchases.sent = M.purchases.sent + 1
    if busy() then
        M.purchases.dropped = M.purchases.dropped + 1
        M.schedule(0.05, function()
            M.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
        end)
        return
    end
    local lastAtSend = S.lastSearchKey
    local silent = M.cfg.silentPurchase
    request(nil, function()
        if silent then
            return
        end
        local a = S.auctions[aid]
        if not a or a.sold then
            M.purchases.failed = M.purchases.failed + 1
            return M.fire("AUCTION_HOUSE_SHOW_ERROR", Enum.AuctionHouseError.ItemNotFound)
        end
        if a.keyStr ~= lastAtSend then
            M.purchases.silentDropped = M.purchases.silentDropped + 1
            return -- Forever: only from the last item search; no answer at all
        end
        if amount < a.buyout then
            M.purchases.failed = M.purchases.failed + 1
            return M.fire("AUCTION_HOUSE_SHOW_ERROR", Enum.AuctionHouseError.HigherBid)
        end
        if M.money < amount then
            M.purchases.failed = M.purchases.failed + 1
            return M.fire("AUCTION_HOUSE_SHOW_ERROR", Enum.AuctionHouseError.NotEnoughMoney)
        end
        a.sold = true
        M.purchases.bought = M.purchases.bought + 1
        M.accepted = M.accepted or {}
        table.insert(M.accepted, { kind = "item", id = a.id, qty = 1, total = amount, minProfit = M.ns.S and M.ns.S.minProfit })
        M.boughtItems = M.boughtItems or {}
        table.insert(M.boughtItems, { id = a.id, price = amount })
        if M.cfg.dbErrorBeforeSuccess then
            M.fire("AUCTION_HOUSE_SHOW_ERROR", Enum.AuctionHouseError.DatabaseError)
        end
        local function money()
            M.money = M.money - amount
            M.fire("PLAYER_MONEY")
        end
        local function event()
            if M.cfg.purchaseEvent then
                M.fire("AUCTION_HOUSE_PURCHASE_COMPLETED", aid)
            end
            if M.cfg.itemPurchasedEvent then
                M.fire("ITEM_PURCHASED", a.id)
            end
        end
        if M.cfg.moneyFirst then
            money()
            event()
        else
            event()
            money()
        end
        if M.cfg.autoUpdate and S.lastSearchKey == a.keyStr then
            M.schedule(0.1, function()
                M.client.items[a.keyStr] = bucketsFor(a.keyStr)
                M.fire("ITEM_SEARCH_RESULTS_UPDATED", M.key(a.key.itemID, a.key.itemLevel, a.key.itemSuffix))
            end)
        end
    end)
end

local function takeUnits(id, qty, commit)
    local total, left = 0, qty
    for _, t in ipairs(S.tiers[id] or {}) do
        local avail = t.qty - (t.own or 0)
        local take = math.min(avail, left)
        if take > 0 then
            total = total + take * t.price
            left = left - take
            if commit then
                t.qty = t.qty - take
            end
        end
        if left == 0 then
            break
        end
    end
    if left > 0 then
        return nil
    end
    return total
end

function AH.StartCommoditiesPurchase(id, qty)
    needHardware("StartCommoditiesPurchase")
    M.purchases.sent = M.purchases.sent + 1
    M.purchases.quotes = M.purchases.quotes + 1
    if busy() then
        M.purchases.dropped = M.purchases.dropped + 1
        M.schedule(0.05, function()
            M.fire("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED")
        end)
        return
    end
    local silent = M.cfg.silentPurchase
    request(nil, function()
        if silent then
            return
        end
        local total = takeUnits(id, qty, false)
        if not total then
            return M.fire("COMMODITY_PRICE_UNAVAILABLE")
        end
        S.quote = { id = id, qty = qty, total = total }
        M.fire("COMMODITY_PRICE_UPDATED", math.ceil(total / qty), total)
    end)
end

function AH.ConfirmCommoditiesPurchase(id, qty)
    M.purchases.confirms = M.purchases.confirms + 1
    local q = S.quote
    request(nil, function()
        if not q or q.id ~= id or q.qty ~= qty or S.quote ~= q then
            M.purchases.failed = M.purchases.failed + 1
            return M.fire("COMMODITY_PURCHASE_FAILED")
        end
        S.quote = nil
        local total = takeUnits(id, qty, true)
        if not total or M.money < q.total then
            M.purchases.failed = M.purchases.failed + 1
            return M.fire("COMMODITY_PURCHASE_FAILED")
        end
        M.money = M.money - q.total
        M.purchases.bought = M.purchases.bought + qty
        M.accepted = M.accepted or {}
        table.insert(M.accepted, { kind = "commodity", id = id, qty = qty, total = q.total, minProfit = M.ns.S and M.ns.S.minProfit })
        M.fire("PLAYER_MONEY")
        M.fire("COMMODITY_PURCHASED", id, qty)
        M.fire("COMMODITY_PURCHASE_SUCCEEDED")
    end)
end

function AH.CancelCommoditiesPurchase()
    M.cancels = (M.cancels or 0) + 1
    S.quote = nil
end

function AH.CloseAuctionHouse() end

function M.openAH()
    M.fire("AUCTION_HOUSE_SHOW")
end
function M.closeAH()
    M.fire("AUCTION_HOUSE_CLOSED")
end

---------------------------------------------------------------------------------------------------
-- Merchant
---------------------------------------------------------------------------------------------------
M.buyback = {}
M.bags = {}
function GetNumBuybackItems()
    return #M.buyback
end
function GetBuybackItemLink(i)
    local b = M.buyback[i]
    return b and ("|Hitem:" .. b.id .. "::::|h[x]|h")
end
function GetBuybackItemInfo(i)
    local b = M.buyback[i]
    if b then
        return "x", 1, b.price, b.qty
    end
end
-- Bags: M.bags["bag:slot"] = { id, count, noValue }. At an open merchant (M.merchantOpen), using
-- an item sells it after 0.3 s unless the merchant refuses it (M.refuses[id]); a refusal may come
-- with the error message (M.refuseMessage) or without a word.
M.refuses = {}
C_Container = {}
function C_Container.UseContainerItem(bag, slot)
    local key = bag .. ":" .. slot
    local b = M.bags[key]
    M.usedItem = b and b.id
    if not b or not M.merchantOpen then
        return
    end
    if M.refuses[b.id] then
        if M.refuseMessage then
            M.schedule(0.2, function()
                M.fire("UI_ERROR_MESSAGE", 1, ERR_VENDOR_NOT_INTERESTED)
            end)
        end
        return
    end
    M.schedule(M.sellDelay or 0.3, function()
        if M.bags[key] == b then
            M.bags[key] = nil
            table.insert(M.buyback, { id = b.id, price = M.items[b.id].sell * b.count, qty = b.count })
            M.money = M.money + M.items[b.id].sell * b.count
            M.fire("MERCHANT_UPDATE")
        end
    end)
end
function C_Container.GetContainerItemID(bag, slot)
    local b = M.bags[bag .. ":" .. slot]
    return b and b.id
end
function C_Container.GetContainerItemInfo(bag, slot)
    local b = M.bags[bag .. ":" .. slot]
    if b then
        return { itemID = b.id, stackCount = b.count, hasNoValue = b.noValue == true, isLocked = false }
    end
end
function M.merchant(open)
    M.merchantOpen = open
    M.fire(open and "MERCHANT_SHOW" or "MERCHANT_CLOSED")
end

---------------------------------------------------------------------------------------------------
-- Loading the addon
---------------------------------------------------------------------------------------------------
M.ns = {}
function M.load(name, src)
    local chunk, err = loadstring(src, "@" .. name)
    if not chunk then
        error(err)
    end
    chunk(M.addonName or "VendorFlip", M.ns)
end

function M.resetServer()
    S.auctions, S.tiers, S.inflight, S.lastSearchKey, S.browse, S.cursor, S.quote = {}, {}, 0, nil, nil, 0, nil
    M.client = { browse = {}, items = {}, commodities = {} }
    queue = {}
    M.purchases = { sent = 0, silentDropped = 0, dropped = 0, bought = 0, failed = 0, quotes = 0, confirms = 0 }
    M.searchesSent, M.browsesSent, M.moreSent, M.cancels = 0, 0, 0, 0
end
