-- VendorFlip (formerly FlipMog): vendor flips. Core: saved settings, events, item data, money text,
-- slash commands.
local ADDON, ns = ...
_G.VendorFlip = ns

local floor, max, min = math.floor, math.max, math.min
local tonumber, tostring, type, pairs, ipairs = tonumber, tostring, type, pairs, ipairs

ns.VERSION = "2.2.0"
ns.own = false -- true while VendorFlip itself calls the auction house (the hooks ignore those calls)

ns.DEFAULTS = {
    ignoreUnique = true, -- skip items you can carry only one (or a few) of; Unique-Equipped is bought
    commodities = true, -- buy stackable trade goods too (one click buys every profitable unit)
    grays = true, -- gray (junk) items count
    sound = true, -- a sound when a new deal shows up
    minProfit = 20, -- copper one click must earn
    maxPrice = 0, -- copper one click may spend at most; 0 = no limit
}

---------------------------------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------------------------------
local frame = CreateFrame("Frame")
ns.frame = frame
local handlers = {}

function ns.on(event, fn)
    local list = handlers[event]
    if not list then
        list = {}
        handlers[event] = list
    end
    list[#list + 1] = fn
end

-- Auction house and merchant events are only registered while those windows are open.
function ns.listen(events)
    for _, e in ipairs(events) do
        frame:RegisterEvent(e)
    end
end
function ns.unlisten(events)
    for _, e in ipairs(events) do
        frame:UnregisterEvent(e)
    end
end

local function report(err)
    local h = geterrorhandler and geterrorhandler()
    if h then
        h(err)
    end
end
ns.report = report

frame:SetScript("OnEvent", function(_, event, ...)
    local list = handlers[event]
    if not list then
        return
    end
    for i = 1, #list do
        local ok, err = pcall(list[i], ...)
        if not ok then
            report(err)
        end
    end
end)

function ns.print(...)
    local parts = { "|cff33ff99VendorFlip|r:" }
    for i = 1, select("#", ...) do
        parts[#parts + 1] = tostring((select(i, ...)))
    end
    print(table.concat(parts, " "))
end

function ns.secret(v)
    return issecretvalue ~= nil and issecretvalue(v) == true
end

---------------------------------------------------------------------------------------------------
-- Item keys and money
---------------------------------------------------------------------------------------------------
function ns.keyOf(k)
    return k.itemID .. ":" .. (k.itemLevel or 0) .. ":" .. (k.itemSuffix or 0) .. ":" .. (k.battlePetSpeciesID or 0)
end

function ns.copyKey(k)
    return {
        itemID = k.itemID,
        itemLevel = k.itemLevel or 0,
        itemSuffix = k.itemSuffix or 0,
        battlePetSpeciesID = k.battlePetSpeciesID or 0,
    }
end

local function thousands(n)
    local s = tostring(n)
    local out = s:reverse():gsub("(%d%d%d)", "%1,"):reverse()
    return (out:gsub("^,", ""))
end

local COLORS = { g = "|cffffd100", s = "|cffd8d8e0", c = "|cffe0985a" }
-- 12345 -> "1g 23s 45c" (colored); plain = no colors, for edit boxes.
function ns.money(c, plain)
    c = floor((tonumber(c) or 0) + 0.5)
    local sign = ""
    if c < 0 then
        sign, c = "-", -c
    end
    local g, s, cp = floor(c / 10000), floor(c / 100) % 100, c % 100
    local out = {}
    local function add(n, unit)
        local text = (unit == "g" and thousands(n) or tostring(n)) .. unit
        out[#out + 1] = plain and text or (COLORS[unit] .. text .. "|r")
    end
    if g > 0 then
        add(g, "g")
    end
    if s > 0 then
        add(s, "s")
    end
    if cp > 0 or #out == 0 then
        add(cp, "c")
    end
    return sign .. table.concat(out, " ")
end

-- "1g 2s 3c", "1.5s", "250" (copper) -> copper; nil when it is not money.
function ns.parseMoney(text)
    text = tostring(text or ""):lower():gsub("[%s,]", "")
    if text == "" then
        return 0
    end
    local total, seen = 0, false
    local rest = text:gsub("(%d*%.?%d+)([gsc]?)", function(num, unit)
        local n = tonumber(num)
        if n then
            seen = true
            total = total + n * (unit == "g" and 10000 or unit == "s" and 100 or 1)
        end
        return ""
    end)
    if not seen or rest ~= "" then
        return nil
    end
    return floor(total + 0.5)
end

---------------------------------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------------------------------
-- Items Forever's merchants refuse although the item data gives them a sell price, so they look like
-- sure flips: Blinding Powder (seen in game, Dec 2026) and the rogue poisons (seen by ForeverFlip's
-- author). They start on the "merchants won't buy" list; Remove in Ignored items takes one off for good.
ns.MERCHANT_REFUSES = {
    [5530] = "Blinding Powder",
    [6947] = "Instant Poison",
    [6949] = "Instant Poison II",
    [6950] = "Instant Poison III",
    [8926] = "Instant Poison IV",
    [8927] = "Instant Poison V",
    [8928] = "Instant Poison VI",
    [2892] = "Deadly Poison",
    [2893] = "Deadly Poison II",
    [8984] = "Deadly Poison III",
    [8985] = "Deadly Poison IV",
    [20844] = "Deadly Poison V",
    [3775] = "Crippling Poison",
    [3776] = "Crippling Poison II",
    [5237] = "Mind-numbing Poison",
    [6951] = "Mind-numbing Poison II",
    [9186] = "Mind-numbing Poison III",
    [10918] = "Wound Poison",
    [10920] = "Wound Poison II",
    [10921] = "Wound Poison III",
    [10922] = "Wound Poison IV",
}

-- VendorFlipDB has the same layout as FlipMog 2.0.0's FlipMogDB (version 2). The game keeps saved
-- data under the addon's name, so FlipMog's is not read: VendorFlip starts with fresh settings.
function ns.init()
    local db = VendorFlipDB
    if type(db) ~= "table" or db.version ~= 2 then
        db = { version = 2 }
    end
    local function tbl(k)
        if type(db[k]) ~= "table" then
            db[k] = {}
        end
        return db[k]
    end
    local s = tbl("settings")
    for k, v in pairs(ns.DEFAULTS) do
        if type(s[k]) ~= type(v) then
            s[k] = v
        end
    end
    s.minProfit = max(1, floor(s.minProfit))
    s.maxPrice = max(0, floor(s.maxPrice))
    tbl("ignored") -- itemID -> item name (or true): ignored by you
    tbl("vendorFix") -- itemID -> what a merchant really pays, learned from the buyback list
    local refused = tbl("refused") -- itemID -> true: merchants won't buy it (built in, or learned)
    local seeded = tbl("seeded") -- itemID -> true: the built-in entry was added once (Remove sticks)
    for id in pairs(ns.MERCHANT_REFUSES) do
        if not seeded[id] then
            seeded[id] = true
            refused[id] = true
        end
    end
    tbl("vendor") -- itemID -> sell price from the item data (so a new session needs no item loads)
    local st = tbl("stats")
    for _, k in ipairs({ "bought", "spent", "value" }) do
        if type(st[k]) ~= "number" then
            st[k] = 0
        end
    end
    VendorFlipDB = db
    ns.db, ns.S = db, s
    ns.session = { bought = 0, spent = 0, value = 0 }
end

---------------------------------------------------------------------------------------------------
-- Item data
---------------------------------------------------------------------------------------------------
local infoCache = {}

-- Name, link, quality, stack size, icon, sell price, class of a loaded item; nil if not loaded.
function ns.info(id)
    local c = infoCache[id]
    if c then
        return c
    end
    if not C_Item.IsItemDataCachedByID(id) then
        return nil
    end
    local name, link, quality, _, _, _, _, stack, _, icon, sell, classID = C_Item.GetItemInfo(id)
    if not name then
        return nil
    end
    c = {
        name = name,
        link = link,
        quality = quality or 1,
        stack = stack or 1,
        icon = icon,
        sell = sell or 0,
        classID = classID,
    }
    infoCache[id] = c
    if ns.db then
        ns.db.vendor[id] = c.sell
    end
    return c
end

-- What a merchant pays for one: the price a merchant was seen paying, else the item data's (from
-- the client, or saved from an earlier session). 0 when no merchant buys it, nil when not known yet.
function ns.vendorPrice(id)
    local db = ns.db
    if db.refused[id] then
        return 0
    end
    local fix = db.vendorFix[id]
    if fix then
        return fix
    end
    local c = infoCache[id] or ns.info(id)
    if c then
        return c.sell
    end
    return db.vendor[id]
end

-- Item data requests, a few at a time: the first scan can meet thousands of unloaded items.
local queue, qHead, qTail = {}, 1, 0
local queued, loading = {}, {}
local loadingCount = 0
local MAX_LOADING = 40
local waiting = {} -- itemID -> list of browse rows to judge again once the item has loaded

function ns.waitItem(id, row)
    local list = waiting[id]
    if not list then
        list = {}
        waiting[id] = list
    end
    if #list < 8 then
        list[#list + 1] = row
    end
    if not loading[id] and not queued[id] then
        queued[id] = true
        qTail = qTail + 1
        queue[qTail] = id
    end
end

function ns.pumpLoads(t)
    for id, at in pairs(loading) do
        if t - at > 10 then -- never answered: forget it
            loading[id] = nil
            loadingCount = loadingCount - 1
            waiting[id] = nil
        end
    end
    while loadingCount < MAX_LOADING and qHead <= qTail do
        local id = queue[qHead]
        queue[qHead] = nil
        qHead = qHead + 1
        queued[id] = nil
        if C_Item.IsItemDataCachedByID(id) then
            ns.itemLoaded(id, true)
        else
            loading[id] = t
            loadingCount = loadingCount + 1
            C_Item.RequestLoadItemDataByID(id)
        end
    end
    if qHead > qTail then
        queue, qHead, qTail = {}, 1, 0
    end
end

function ns.itemLoaded(id, ok)
    if loading[id] then
        loading[id] = nil
        loadingCount = loadingCount - 1
    end
    local rows = waiting[id]
    waiting[id] = nil
    if ok and rows and ns.Scan then
        for _, r in ipairs(rows) do
            ns.Scan.judge(r, true)
        end
    end
end

function ns.clearLoads()
    queue, qHead, qTail = {}, 1, 0
    queued, loading, waiting = {}, {}, {}
    loadingCount = 0
end

-- Registered only while the auction house is open (Scan.lua).
ns.on("ITEM_DATA_LOAD_RESULT", function(id, ok)
    if not ns.secret(id) and type(id) == "number" and (loading[id] or waiting[id]) then
        ns.itemLoaded(id, ok)
    end
end)

-- Unique items, as far as buying goes: the ones you can CARRY only one (or a few) of. Their extra
-- copies wait in the mailbox, one merchant trip each. Tooltip lines: "Unique", "Unique (N)",
-- "Unique: <category> (N)". "Unique-Equipped" (and "Unique-Equipped: <category> (N)") only limits
-- wearing the item: you can carry any number, so those are not unique here.
local uniqueCache = {}
local carryPatterns, equipPatterns
local function toPattern(fmt)
    if type(fmt) ~= "string" or fmt == "" then
        return nil
    end
    local p = fmt:gsub("([%(%)%.%+%-%*%?%[%]%^%$])", "%%%1")
    p = p:gsub("%%%d?%$?s", ".+"):gsub("%%%d?%$?d", "%%d+")
    return "^" .. p .. "$"
end
local function matchAny(text, patterns)
    for _, p in ipairs(patterns) do
        if text:find(p) then
            return true
        end
    end
    return false
end
-- "carry" (you can hold only a few), "equip" (only wearing is limited), or nil (not a unique line).
local function uniqueKind(text)
    if not carryPatterns then
        carryPatterns, equipPatterns = {}, {}
        for _, fmt in ipairs({
            ITEM_UNIQUE or "Unique",
            ITEM_UNIQUE_MULTIPLE or "Unique (%d)",
            ITEM_LIMIT_CATEGORY or "Unique: %s (%d)",
        }) do
            carryPatterns[#carryPatterns + 1] = toPattern(fmt)
        end
        for _, fmt in ipairs({
            ITEM_UNIQUE_EQUIPPABLE or "Unique-Equipped",
            ITEM_LIMIT_CATEGORY_MULTIPLE or "Unique-Equipped: %s (%d)",
        }) do
            equipPatterns[#equipPatterns + 1] = toPattern(fmt)
        end
    end
    if matchAny(text, equipPatterns) then
        return "equip"
    end
    if matchAny(text, carryPatterns) then
        return "carry"
    end
    return nil
end
ns.uniqueKind = uniqueKind

-- true: you can carry only one (or a few) of it; false otherwise; nil while its data is not loaded.
-- The tooltip decides: it tells "Unique" from "Unique-Equipped" exactly as you see it. Only without
-- a tooltip does the item data's own flag count (it can't tell the two apart, so it errs on skipping).
function ns.isUnique(id)
    local u = uniqueCache[id]
    if u ~= nil then
        return u
    end
    if not C_Item.IsItemDataCachedByID(id) then
        return nil
    end
    local seen -- what the tooltip says: "carry", "equip", false (no unique line); nil: no tooltip
    if C_TooltipInfo and C_TooltipInfo.GetItemByID then
        local ok, data = pcall(C_TooltipInfo.GetItemByID, id)
        if ok and type(data) == "table" and type(data.lines) == "table" and #data.lines > 0 then
            seen = false
            for _, line in ipairs(data.lines) do
                local text = type(line) == "table" and line.leftText
                if type(text) == "string" and not ns.secret(text) then
                    local kind = uniqueKind(text)
                    if kind then
                        seen = kind
                        break
                    end
                end
            end
        end
    end
    if seen == nil then
        local ok, isUnique = pcall(C_Item.GetItemUniquenessByID, id)
        u = ok and isUnique == true
    else
        u = seen == "carry"
    end
    uniqueCache[id] = u
    return u
end

---------------------------------------------------------------------------------------------------
-- Ignore list
---------------------------------------------------------------------------------------------------
function ns.ignore(id, name)
    if type(id) ~= "number" then
        return
    end
    local c = ns.info(id)
    ns.db.ignored[id] = name or (c and c.name) or true
    if ns.Scan then
        ns.Scan.forgetItem(id)
    end
    if ns.UI then
        ns.UI.dirty()
    end
end

-- Merchants won't buy it: never bought again (learned at a merchant, Merchant.lua).
function ns.refuse(id)
    if type(id) ~= "number" or ns.db.refused[id] then
        return false
    end
    ns.db.refused[id] = true
    if ns.Scan then
        ns.Scan.forgetItem(id)
    end
    if ns.UI then
        ns.UI.dirty()
    end
    return true
end

-- Remove from the ignored items (yours, and "merchants won't buy").
function ns.unignore(id)
    ns.db.ignored[id] = nil
    ns.db.refused[id] = nil
    if ns.Scan then
        ns.Scan.settingsChanged()
    end
    if ns.UI then
        ns.UI.dirty()
    end
end

-- Items on the ignored list: yours and the ones merchants won't buy.
function ns.ignoredCount()
    local n = 0
    for _ in pairs(ns.db.ignored) do
        n = n + 1
    end
    for id in pairs(ns.db.refused) do
        if not ns.db.ignored[id] then
            n = n + 1
        end
    end
    return n
end

---------------------------------------------------------------------------------------------------
-- Key bindings (Bindings.xml) and slash commands
---------------------------------------------------------------------------------------------------
BINDING_HEADER_VENDORFLIP = "VendorFlip"
BINDING_NAME_VENDORFLIP_BUY = "Buy the best deal (spam it)"
BINDING_NAME_VENDORFLIP_IGNORE = "Ignore the item on the Buy button"
BINDING_NAME_VENDORFLIP_PAUSE = "Pause / resume scanning"
BINDING_NAME_VENDORFLIP_TOGGLE = "Show / hide VendorFlip"

function VendorFlip_Buy()
    if ns.Buy then
        ns.Buy.press("key")
    end
end
function VendorFlip_IgnoreCurrent()
    if ns.UI then
        ns.UI.ignoreCurrent()
    end
end
function VendorFlip_TogglePause()
    if ns.Scan then
        ns.Scan.togglePause()
    end
end
function VendorFlip_Toggle()
    if ns.UI then
        ns.UI.toggle()
    end
end

SLASH_VENDORFLIP1 = "/vendorflip"
SLASH_VENDORFLIP2 = "/vflip"
SlashCmdList.VENDORFLIP = function(msg)
    msg = tostring(msg or "")
    local cmd, rest = msg:match("^%s*(%S*)%s*(.-)%s*$")
    cmd = (cmd or ""):lower()
    if cmd == "" or cmd == "show" then
        ns.UI.toggle()
    elseif cmd == "ignore" then
        local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)$"))
        if id then
            local name = rest:match("%[(.-)%]")
            ns.ignore(id, name)
            ns.print("ignoring", name or ("item " .. id))
        else
            ns.UI.showIgnored()
        end
    elseif cmd == "unignore" then
        local id = tonumber(rest:match("item:(%d+)") or rest:match("^(%d+)$"))
        if id then
            ns.unignore(id)
            ns.print("no longer ignoring", rest)
        end
    elseif cmd == "pause" then
        ns.Scan.togglePause()
    elseif cmd == "reset" then
        ns.UI.resetPosition()
        ns.print("window position reset")
    elseif cmd == "stats" then
        local st = ns.db.stats
        ns.print(
            ("all time: %d bought for %s, vendor value %s, profit %s"):format(
                st.bought,
                ns.money(st.spent),
                ns.money(st.value),
                ns.money(st.value - st.spent)
            )
        )
    elseif cmd == "status" then
        ns.print(ns.Scan.debugLine())
    else
        ns.print("/vendorflip (or /vflip): show/hide · ignore <item link> · unignore <item link> · pause · reset · stats · status")
    end
end

---------------------------------------------------------------------------------------------------
-- Start
---------------------------------------------------------------------------------------------------
ns.on("ADDON_LOADED", function(name)
    if name ~= ADDON then
        return
    end
    frame:UnregisterEvent("ADDON_LOADED")
    ns.init()
    ns.Scan.installHooks()
    ns.Merchant.install()
end)
frame:RegisterEvent("ADDON_LOADED")
frame:RegisterEvent("AUCTION_HOUSE_SHOW")
frame:RegisterEvent("AUCTION_HOUSE_CLOSED")
frame:RegisterEvent("MERCHANT_SHOW")
frame:RegisterEvent("MERCHANT_CLOSED")
