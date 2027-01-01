-- Scan: finds vendor flips and keeps the best one ready for the next click.
--
-- How WoW Forever's auction house works (Blizzard's Forever API, and seen in game by the authors of
-- auxForever and ForeverFlip):
--  * A browse (SendBrowseQuery, then RequestMoreBrowseResults page by page) lists every item of the
--    house with its lowest price. That price may be a bid, so an item that looks cheap is checked
--    with an exact search (SendSearchQuery) before it counts as a deal.
--  * The server sells an item auction (gear, bags, recipes...) only from the LAST item search: once
--    another item was searched, a purchase of the earlier one is dropped without an answer. So the
--    deal the next click will buy is the last one searched ("armed"). Stackable goods (commodities)
--    are bought by item ID with a price quote and need no arming.
--  * A purchase sent while another request waits for its answer is often thrown away, so VendorFlip
--    sends one request at a time and keeps the line free while you are clicking Buy.
--  * A search of an item nobody sells is never answered: no answer means the listing is gone.
local ADDON, ns = ...
local AH = C_AuctionHouse
local floor, max, min = math.floor, math.max, math.min
local pairs, ipairs, type, tostring = pairs, ipairs, type, tostring

local Scan = {}
ns.Scan = Scan

Scan.ROUND_PAUSE = 1 -- s between two rounds of the whole house
Scan.START_DELAY = 1.5 -- s after the AH opens (the game's own first requests go first)
Scan.BROWSE_WAIT = 10 -- s without an answer to a browse page: sent again (twice), then a new round
Scan.SEARCH_WAIT = 5 -- s without an answer to a search: nobody sells it any more
Scan.CACHED_AFTER = 2 -- s: a check may take results the client already holds (it may not announce them)
Scan.ACTIVE = 3 -- s after a Buy press during which you count as clicking
Scan.FRESH = 90 -- s a read of an item's listings is trusted for buying
Scan.EXPIRE = 300 -- s a deal or candidate not read again is dropped (the next round finds it again)
Scan.REJUDGE = 600 -- s an item that was checked and was no deal is skipped while its price is unchanged
Scan.GONE_REJUDGE = 60 -- the same for an item whose search got no answer
Scan.REREAD_GRACE = 0.4 -- s after buying one auction of a bucket: the server may send the next on its own
Scan.FOREIGN_QUIET = 8 -- s without another browse before VendorFlip starts a round of its own
Scan.PLAYER_BROWSE_HOLD = 30 -- the same after a search typed in the game's own Buy tab (its list stays)
Scan.FOREIGN_HOLD = 10 -- s VendorFlip sends nothing after a search it did not send (the Buy tab, another addon)
Scan.ROW_HOLD = 5 -- s a deal pressed in the list is kept ready for its double-click
Scan.LIST_HOLD = 10 -- s the line stays free while the pointer is on the deals (aiming at one)
Scan.BUDGET = 3 -- ms of browse rows judged per frame
Scan.STUCK = 5 -- s of "not ready" from the game's request limit before one request is sent anyway

local state = {
    open = false,
    paused = false,
    req = nil, -- the request waiting for its answer
    round = nil, -- the browse round: { phase = "first"|"more"|"done"|"restart", items, pages, tries, broken }
    lastRound = nil,
    nextRoundAt = 0,
    browseRead = 0, -- rows of the current browse results already judged
    foreignAt = nil, -- last browse somebody else sent
    foreignSearchAt = nil, -- last item search somebody else sent
    candidates = {}, -- key -> item whose lowest price looks like a deal, waiting for its check
    deals = {}, -- key -> checked deal { kind, lots, readAt, ... }
    judged = {}, -- key -> { price, at, ttl }: checked, no deal at this price
    tried = {}, -- auctionID -> { at, n, result }: purchases sent ("pending", "bought", "error", ...)
    lastSearchKey = nil, -- the item search the server will sell from (whoever sent it)
    lastSearchAt = 0,
    lastPressAt = -100, -- last press of Buy, its key, or a deal in the list
    lastBuyAt = -100, -- last press of Buy or its key
    rowWant = nil, -- { key, at }: the deal you are double-clicking in the list
}
ns.state = state
Scan.state = state

local SORTS
local function sorts()
    SORTS = SORTS or { { sortOrder = Enum.AuctionHouseSortOrder.Price, reverseSort = false } }
    return SORTS
end

local function send(fn, ...)
    ns.own = true
    local ok, err = pcall(fn, ...)
    ns.own = false
    return ok, err
end

local function count(t)
    local n = 0
    for _ in pairs(t) do
        n = n + 1
    end
    return n
end

local function dirty()
    if ns.UI then
        ns.UI.dirty()
    end
end

---------------------------------------------------------------------------------------------------
-- The game's request limit
---------------------------------------------------------------------------------------------------
local notReadySince
-- The game's throttle can stay "not ready" for good after a message the server never answered
-- (seen on Forever): after STUCK seconds one request goes through anyway.
function ns.throttleReady(t, peek)
    local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
    if not ok or ready then
        notReadySince = nil
        return true
    end
    notReadySince = notReadySince or t
    if t - notReadySince >= Scan.STUCK then
        if not peek then
            notReadySince = t
        end
        return true
    end
    return false
end

ns.on("AUCTION_HOUSE_THROTTLED_SYSTEM_READY", function()
    notReadySince = nil
end)

-- You are at it: you pressed Buy, its key or a deal lately, or the pointer is on Buy (after a
-- press) or on the deals list.
function ns.playerActive(t)
    if t - state.lastPressAt < Scan.ACTIVE then
        return true
    end
    local UI = ns.UI
    return UI ~= nil and (UI.buyHovered() or UI.listHovered(t)) or false
end

-- You are buying or posting in the game's own auction house window: a request of VendorFlip's now
-- would replace that page's item (and an item auction sells only from the last search). Not when
-- auxForever has parked that window out of sight.
local BLIZZARD_PAGES = { "ItemBuyFrame", "CommoditiesBuyFrame", "BuyDialog", "ItemSellFrame", "CommoditiesSellFrame" }
function Scan.blizzardVisible()
    local f = AuctionHouseFrame
    if type(f) ~= "table" or not f.IsVisible or not f:IsVisible() then
        return false
    end
    return not (f.GetAlpha and (f:GetAlpha() or 1) < 0.05)
end
function Scan.blizzardBusy()
    local f = AuctionHouseFrame
    if not Scan.blizzardVisible() then
        return false
    end
    for _, name in ipairs(BLIZZARD_PAGES) do
        local p = rawget(f, name)
        if type(p) == "table" and p.IsVisible and p:IsVisible() then
            return true
        end
    end
    return false
end

---------------------------------------------------------------------------------------------------
-- Judging browse rows
---------------------------------------------------------------------------------------------------
local backlog, bHead, bTail = {}, 1, 0

local function push(rows, from)
    local n = 0
    for i = from or 1, #rows do
        bTail = bTail + 1
        backlog[bTail] = rows[i]
        n = n + 1
    end
    return n
end

local function judgeBacklog()
    if bHead > bTail then
        return
    end
    local t0 = debugprofilestop()
    local i = 0
    while bHead <= bTail do
        local r = backlog[bHead]
        backlog[bHead] = nil
        bHead = bHead + 1
        Scan.judge(r)
        i = i + 1
        if i % 25 == 0 and debugprofilestop() - t0 > Scan.BUDGET then
            break
        end
    end
    if bHead > bTail then
        backlog, bHead, bTail = {}, 1, 0
    end
end

-- Whether the settings and lists allow buying this item at all.
function Scan.allowed(id, commodity)
    local db, S = ns.db, ns.S
    if db.ignored[id] or db.refused[id] then
        return false
    end
    local info = ns.info(id)
    if info and info.quality == 0 and not S.grays then
        return false
    end
    if commodity and not S.commodities then
        return false
    end
    if S.ignoreUnique and ns.isUnique(id) then
        return false
    end
    return true
end

-- One browse row: { itemKey, minPrice, totalQuantity, containsOwnerItem }. `loaded`: judged again
-- after its item data arrived (it is not queued for loading a second time).
function Scan.judge(r, loaded)
    local k = type(r) == "table" and r.itemKey
    if type(k) ~= "table" then
        return
    end
    local id = k.itemID
    if type(id) ~= "number" or (k.battlePetSpeciesID or 0) ~= 0 then
        return
    end
    local price = r.minPrice
    if type(price) ~= "number" or price <= 0 then
        return
    end
    local db, S = ns.db, ns.S
    if db.ignored[id] or db.refused[id] then
        return
    end
    local vendor = ns.vendorPrice(id)
    if vendor == nil then
        if not loaded then
            ns.waitItem(id, r)
        end
        return
    end
    if price >= vendor then
        return -- most rows end here
    end
    local info = ns.info(id)
    if not info then
        if not loaded then
            ns.waitItem(id, r)
        end
        return
    end
    vendor = ns.vendorPrice(id)
    if price >= vendor then
        return
    end
    if info.quality == 0 and not S.grays then
        return
    end
    local commodity
    local ok, keyInfo = pcall(AH.GetItemKeyInfo, k)
    if ok and type(keyInfo) == "table" then
        commodity = keyInfo.isCommodity == true
    else
        commodity = (info.stack or 1) > 1
    end
    if commodity and not S.commodities then
        return
    end
    local units = commodity and max(1, r.totalQuantity or 1) or 1
    local est = (vendor - price) * units
    if est < S.minProfit then
        return
    end
    if S.maxPrice > 0 and price > S.maxPrice then
        return
    end
    if S.ignoreUnique then
        local u = ns.isUnique(id)
        if u == nil then
            if not loaded then
                ns.waitItem(id, r)
            end
            return
        end
        if u then
            return
        end
    end
    local key = ns.keyOf(k)
    local t = GetTime()
    local d = state.deals[key]
    if d then
        local low = Scan.lowest(d)
        if not low or price < low then
            d.needsRead, d.readAfter = true, t -- a cheaper listing than the deal knows of
        end
        return
    end
    local j = state.judged[key]
    if j then
        if t - j.at < j.ttl and price >= j.price then
            return
        end
        state.judged[key] = nil
    end
    local c = state.candidates[key]
    if c then
        c.price = min(c.price, price)
        c.est = max(c.est, est)
        c.at = t
        return
    end
    state.candidates[key] = {
        key = key,
        itemKey = ns.copyKey(k),
        id = id,
        price = price,
        est = est,
        at = t,
    }
    dirty()
end

---------------------------------------------------------------------------------------------------
-- Reading an item's listings
---------------------------------------------------------------------------------------------------
-- Item rows are buckets of identical auctions, priced per item; PlaceBid buys one auction.
local function readItem(d)
    local key = d.itemKey
    local lots = {}
    local ok, n = pcall(AH.GetNumItemSearchResults, key)
    n = ok and type(n) == "number" and n or 0
    local link
    for i = 1, n do
        local ok2, r = pcall(AH.GetItemSearchResultInfo, key, i)
        if ok2 and type(r) == "table" then
            local price = r.buyoutAmount
            if
                type(price) == "number"
                and price > 0
                and (r.quantity or 0) > 0
                and r.auctionID
                and not r.containsOwnerItem
                and not r.containsAccountItem
            then
                lots[#lots + 1] = { auctionID = r.auctionID, price = price, qty = r.quantity }
                link = link or r.itemLink
            end
        end
    end
    table.sort(lots, function(a, b)
        return a.price < b.price
    end)
    if link then
        d.link = link
    end
    return lots
end

-- Commodity rows are price tiers; the player's own units are left out (the server skips them).
local function readCommodity(id)
    local tiers = {}
    local ok, n = pcall(AH.GetNumCommoditySearchResults, id)
    n = ok and type(n) == "number" and n or 0
    for i = 1, n do
        local ok2, r = pcall(AH.GetCommoditySearchResultInfo, id, i)
        if ok2 and type(r) == "table" then
            local q = (r.quantity or 0) - (r.numOwnerItems or 0)
            if q > 0 and type(r.unitPrice) == "number" and r.unitPrice > 0 then
                tiers[#tiers + 1] = { price = r.unitPrice, qty = q }
            end
        end
    end
    table.sort(tiers, function(a, b)
        return a.price < b.price
    end)
    return tiers
end

-- Whether a purchase of this auction may be sent. One already bought, under way or refused is not
-- tried again; one the server threw away (never reached it) is; one with no answer is tried once
-- more after a while if a later read still lists it.
local function usable(aid, t)
    local tr = state.tried[aid]
    if not tr then
        return true
    end
    local r = tr.result
    if r == "dropped" or r == "money" then
        return true
    end
    return r == "noanswer" and t - tr.at > 5 and tr.n < 2
end
Scan.usable = usable

-- Auctions of an item lot that a click could still buy: a row is a bucket of identical auctions
-- shown by one of them; when that one was tried, the others are there but need a new read.
local function others(lot, t)
    if usable(lot.auctionID, t) then
        return lot.qty, true
    end
    return lot.qty - 1, false
end

-- Cheapest listing still there.
function Scan.lowest(d)
    local t = GetTime()
    for _, lot in ipairs(d.lots or {}) do
        if lot.qty > 0 and (d.kind == "commodity" or others(lot, t) > 0) then
            return lot.price
        end
    end
end

-- What one click buys of deal d now: { qty, cost, value, profit, auctionID }, or nil and why
-- ("money": not enough gold, "cap": over the max price per click).
function Scan.plan(d, money)
    local S = ns.S
    local vendor = ns.vendorPrice(d.id)
    if not vendor or vendor <= 0 or not d.lots then
        return nil
    end
    money = money or GetMoney()
    local cap = S.maxPrice > 0 and S.maxPrice or math.huge
    if d.kind == "commodity" then
        local qty, cost, why = 0, 0, nil
        for _, tier in ipairs(d.lots) do
            if tier.price >= vendor or tier.qty <= 0 then
                break
            end
            local room = min(money, cap) - cost
            local take = min(tier.qty, floor(room / tier.price))
            if take < tier.qty then
                why = money <= cap and "money" or "cap"
            end
            if take <= 0 then
                break
            end
            qty, cost = qty + take, cost + take * tier.price
            if take < tier.qty then
                break
            end
        end
        local value = qty * vendor
        if qty == 0 or value - cost < S.minProfit then
            return nil, why
        end
        return { qty = qty, cost = cost, value = value, profit = value - cost }
    end
    local t = GetTime()
    for _, lot in ipairs(d.lots) do
        if lot.qty > 0 and usable(lot.auctionID, t) then
            local profit = vendor - lot.price
            if profit < S.minProfit then
                return nil -- sorted by price: the rest earn less
            end
            if lot.price > cap then
                return nil, "cap"
            end
            if lot.price > money then
                return nil, "money"
            end
            return { qty = 1, cost = lot.price, value = vendor, profit = profit, auctionID = lot.auctionID }
        end
    end
    return nil
end

-- Clicks of deal d left at the current prices (items: auctions; commodities: 1).
function Scan.clicksLeft(d)
    if d.kind == "commodity" then
        return 1
    end
    local vendor = ns.vendorPrice(d.id) or 0
    local t = GetTime()
    local n = 0
    for _, lot in ipairs(d.lots or {}) do
        if vendor - lot.price < ns.S.minProfit then
            break
        end
        n = n + max(0, (others(lot, t)))
    end
    return n
end

-- A bucket whose next auction is not known yet (the one it was shown by was just tried).
local function hiddenLots(d)
    if d.kind == "commodity" then
        return false
    end
    local vendor = ns.vendorPrice(d.id) or 0
    local t = GetTime()
    for _, lot in ipairs(d.lots or {}) do
        local n, shown = others(lot, t)
        if not shown and n > 0 and vendor - lot.price >= ns.S.minProfit then
            return true
        end
    end
    return false
end

-- A deal the next click can buy: its listings were read lately and, for an item, by the last
-- item search (the server sells only from that one).
function Scan.buyable(d, t)
    if d.needsRead or not d.readAt or t - d.readAt > Scan.FRESH then
        return false
    end
    if d.kind == "commodity" then
        return true
    end
    return state.lastSearchKey == d.key and d.readAt >= state.lastSearchAt
end

-- The order of the list, which is the order Buy takes: more profit first; at equal profit the one
-- a click can buy right now (no search to wait for), then the cheaper one.
local function ahead(pa, ra, da, pb, rb, db)
    if pa.profit ~= pb.profit then
        return pa.profit > pb.profit
    end
    if ra ~= rb then
        return ra
    end
    if pa.cost ~= pb.cost then
        return pa.cost < pb.cost
    end
    return da.key < db.key
end

-- The deal the Buy button buys: the top of the list, the most profitable deal you can afford.
-- Returns d, plan, ready (false: its search is under way, so the click gets it ready instead).
function Scan.target(t)
    local money = GetMoney()
    local bd, bp, br
    for _, d in pairs(state.deals) do
        local p = Scan.plan(d, money)
        if p then
            local r = Scan.buyable(d, t)
            if not bd or ahead(p, r, d, bp, br, bd) then
                bd, bp, br = d, p, r
            end
        end
    end
    return bd, bp, br == true
end

function Scan.anyDeal()
    return next(state.deals) ~= nil
end

-- Deals for the list, in Buy's order: { d, plan, why, ready } (deals you can't afford last, with
-- why = "money" or "cap").
function Scan.sortedDeals(t)
    t = t or GetTime()
    local money = GetMoney()
    local out = {}
    for _, d in pairs(state.deals) do
        local p, why = Scan.plan(d, money)
        local short
        if not p then
            p = Scan.plan(d, math.huge)
            short = why or "money"
        end
        if p then
            out[#out + 1] = { d = d, plan = p, why = short, ready = Scan.buyable(d, t) }
        end
    end
    table.sort(out, function(a, b)
        if (a.why == nil) ~= (b.why == nil) then
            return a.why == nil
        end
        return ahead(a.plan, a.ready, a.d, b.plan, b.ready, b.d)
    end)
    return out
end

-- A deal pressed in the list (the first press of a double-click): it is made ready now, and kept
-- ready, for the press that buys it. The Buy button keeps its own deal.
function Scan.wantRow(key, t)
    state.rowWant = { key = key, at = t }
    dirty()
end

function Scan.rowWanted(t)
    local w = state.rowWant
    if not w then
        return nil
    end
    local d = state.deals[w.key]
    if not d or t - w.at > Scan.ROW_HOLD or not Scan.plan(d, GetMoney()) then
        state.rowWant = nil
        dirty()
        return nil
    end
    return d
end

-- Listings arrived for x (a request of ours, or an answer nobody here asked for).
function Scan.read(x, kind)
    local t = GetTime()
    local key = x.key
    local d = state.deals[key]
    local isNew = d == nil
    if not d then
        d = { key = key, itemKey = x.itemKey, id = x.id, price = x.price, found = t }
    end
    d.kind = kind
    d.lots = kind == "commodity" and readCommodity(d.id) or readItem(d)
    d.readAt = t
    d.needsRead, d.readAfter = nil, nil
    local info = ns.info(d.id)
    if info then
        d.name, d.icon, d.quality = info.name, info.icon, info.quality
        d.link = d.link or info.link
    end
    state.candidates[key] = nil
    local allowed = Scan.allowed(d.id, kind == "commodity")
    if allowed and Scan.plan(d, math.huge) then
        d.hiddenReads = 0
        state.deals[key] = d
        if isNew then
            ns.alert(d)
        end
    elseif allowed and hiddenLots(d) then
        -- Only auctions behind one just tried (its purchase is under way, or the server's list is
        -- not updated yet): read again in a moment, a few times at most.
        d.hiddenReads = (d.hiddenReads or 0) + 1
        if d.hiddenReads <= 6 then
            d.needsRead, d.readAfter = true, t + Scan.REREAD_GRACE
            state.deals[key] = d
        else
            state.deals[key] = nil
        end
    else
        state.deals[key] = nil
        local low = Scan.lowest(d)
        local p = low and x.price and min(low, x.price) or low or x.price
        if p then
            state.judged[key] = { price = p, at = t, ttl = Scan.REJUDGE }
        end
    end
    dirty()
end

-- No answer: nobody sells it any more.
function Scan.gone(x, t)
    state.candidates[x.key] = nil
    state.deals[x.key] = nil
    local p = x.price
    if p then
        state.judged[x.key] = { price = p, at = t, ttl = Scan.GONE_REJUDGE }
    end
    dirty()
end

-- After a purchase (Buy.lua): what is left of the deal.
function Scan.afterPurchase(o, ok, why)
    local d = state.deals[o.key]
    if not d then
        return
    end
    local t = GetTime()
    if o.kind == "item" then
        if why == "dropped" then
            return -- never reached the server: the auction is still there, the next click buys it
        end
        if not ok then
            d.needsRead, d.readAfter = true, t
        end
    elseif ok then
        local left = o.qty
        local kept = {}
        for _, tier in ipairs(d.lots) do
            local take = min(left, tier.qty)
            tier.qty, left = tier.qty - take, left - take
            if tier.qty > 0 then
                kept[#kept + 1] = tier
            end
        end
        d.lots = kept
    else
        d.needsRead, d.readAfter = true, t
    end
    if d.needsRead or Scan.plan(d, math.huge) then
        return -- read again first, or the next click buys more of it right away
    end
    if hiddenLots(d) then
        d.needsRead, d.readAfter = true, t + Scan.REREAD_GRACE
        return
    end
    state.deals[o.key] = nil
    local low = Scan.lowest(d)
    if low then
        state.judged[o.key] = { price = low, at = t, ttl = Scan.REJUDGE }
    end
    dirty()
end

---------------------------------------------------------------------------------------------------
-- Requests
---------------------------------------------------------------------------------------------------
function Scan.query()
    local filters = {}
    if not ns.S.grays then
        local F = Enum.AuctionHouseFilter
        for _, name in ipairs({
            "CommonQuality",
            "UncommonQuality",
            "RareQuality",
            "EpicQuality",
            "LegendaryQuality",
            "ArtifactQuality",
        }) do
            if F[name] then
                filters[#filters + 1] = F[name]
            end
        end
    end
    return { searchString = "", sorts = sorts(), filters = filters, itemClassFilters = {} }
end

local function sendBrowse(first, t)
    local r = state.round
    state.req = { kind = first and "browse" or "more", at = t }
    local ok, err
    if first then
        r.phase, r.items, r.pages, r.started, r.broken = "first", 0, 0, t, nil
        state.browseRead = 0
        ok, err = send(AH.SendBrowseQuery, Scan.query())
    else
        ok, err = send(AH.RequestMoreBrowseResults)
    end
    if not ok then
        state.req = nil
        state.round = nil
        state.nextRoundAt = t + 10
        ns.report(err)
    end
end

function Scan.search(x, purpose, t)
    state.req = {
        kind = "search",
        key = x.key,
        itemKey = x.itemKey,
        id = x.id,
        price = x.price,
        purpose = purpose,
        at = t,
    }
    state.lastSearchKey, state.lastSearchAt = x.key, t
    local ok, err = send(AH.SendSearchQuery, x.itemKey, sorts(), true)
    if not ok then
        state.req = nil
        Scan.gone(x, t)
        ns.report(err)
    end
end

local function bestCandidate()
    local best
    for _, c in pairs(state.candidates) do
        if not best or c.est > best.est then
            best = c
        end
    end
    return best
end

local function dealToReread(t)
    local best, bestAt
    for _, d in pairs(state.deals) do
        if d.needsRead and (d.readAfter or 0) <= t then
            local low = Scan.lowest(d) or 0
            local score = (ns.vendorPrice(d.id) or 0) - low
            if not best or score > bestAt then
                best, bestAt = d, score
            end
        end
    end
    return best
end

-- Choose the next request (none waits for an answer, and the game's limit allows one).
function Scan.next(t)
    -- A deal you are double-clicking in the list goes first: made ready, then kept ready.
    local row = Scan.rowWanted(t)
    if row then
        if Scan.buyable(row, t) or (row.needsRead and (row.readAfter or 0) > t) then
            return
        end
        return Scan.search(row, row.needsRead and "reread" or "arm", t)
    end
    local UI = ns.UI
    if UI and UI.listHovered(t) and t - state.lastBuyAt >= Scan.ACTIVE then
        return -- the pointer is on the deals: the line stays free for a double-click
    end
    local active = t - state.lastPressAt < Scan.ACTIVE or (UI ~= nil and UI.buyHovered())
    local d, _, ready = Scan.target(t)
    local reread = dealToReread(t)
    if active and (d or reread) then
        -- You are clicking Buy: only what makes the next click buy goes out.
        if d and not ready then
            return Scan.search(d, "arm", t)
        end
        if not d and reread then
            return Scan.search(reread, "reread", t)
        end
        return
    end
    if state.foreignSearchAt and t - state.foreignSearchAt < Scan.FOREIGN_HOLD then
        return -- somebody else is buying in the Buy tab or another addon: don't change their search
    end
    if state.paused or Scan.blizzardBusy() then
        return
    end
    local c = bestCandidate()
    if c then
        return Scan.search(c, "check", t)
    end
    if reread then
        return Scan.search(reread, "reread", t)
    end
    -- Have the deal ready that the next click buys.
    if d and not ready then
        return Scan.search(d, "arm", t)
    end
    if state.browseHoldUntil and t < state.browseHoldUntil then
        return
    end
    local r = state.round
    if not r then
        if t >= state.nextRoundAt then
            state.round = {}
            sendBrowse(true, t)
        end
    elseif r.phase == "done" then
        if t >= state.nextRoundAt then
            sendBrowse(true, t)
        end
    elseif r.phase == "restart" or r.broken or r.phase == "first" then
        sendBrowse(true, t)
    elseif AH.HasFullBrowseResults() then
        -- The game's own list asked for the last pages meanwhile (it does when scrolled).
        r.phase, r.ended = "done", t
        state.lastRound = { items = r.items, seconds = t - r.started, at = t }
        state.nextRoundAt = t + Scan.ROUND_PAUSE
    else
        sendBrowse(false, t)
    end
end

-- Results the client already holds for a search (it may not announce an unchanged answer).
local function cachedKind(req)
    local ok, has = pcall(AH.HasSearchResults, req.itemKey)
    if not (ok and has) then
        return nil
    end
    local ok2, info = pcall(AH.GetItemKeyInfo, req.itemKey)
    if ok2 and type(info) == "table" and info.isCommodity then
        local ok3, q = pcall(AH.GetCommoditySearchResultsQuantity, req.id)
        return ok3 and type(q) == "number" and q > 0 and "commodity" or nil
    end
    local ok3, q = pcall(AH.GetItemSearchResultsQuantity, req.itemKey)
    return ok3 and type(q) == "number" and q > 0 and "item" or nil
end

local function browseFailed(t)
    local r = state.round
    if not r then
        return
    end
    r.tries = (r.tries or 0) + 1
    if r.tries > 2 then
        state.round = nil
        state.nextRoundAt = t + 5
    end
end

local function checkReq(req, t)
    local age = t - req.at
    if req.kind == "search" then
        -- After a purchase the client's old results would still show the auction just bought.
        if req.purpose ~= "reread" and age >= Scan.CACHED_AFTER then
            local kind = cachedKind(req)
            if kind then
                state.req = nil
                return Scan.read(req, kind)
            end
        end
        if age >= Scan.SEARCH_WAIT then
            state.req = nil
            Scan.gone(req, t)
        end
    elseif age >= Scan.BROWSE_WAIT then
        state.req = nil
        browseFailed(t)
    end
end

---------------------------------------------------------------------------------------------------
-- Answers
---------------------------------------------------------------------------------------------------
local function browseAnswered(t, n)
    local req = state.req
    local r = state.round
    if not req or (req.kind ~= "browse" and req.kind ~= "more") or not r then
        return
    end
    state.req = nil
    r.items = r.items + (n or 0)
    r.pages = r.pages + 1
    r.tries = 0
    if r.broken then
        r.phase = "restart"
    elseif AH.HasFullBrowseResults() then
        r.phase, r.ended = "done", t
        state.lastRound = { items = r.items, seconds = t - r.started, at = t }
        state.nextRoundAt = t + Scan.ROUND_PAUSE
    else
        r.phase = "more"
    end
    dirty()
end

ns.on("AUCTION_HOUSE_BROWSE_RESULTS_UPDATED", function()
    local ok, results = pcall(AH.GetBrowseResults)
    results = ok and type(results) == "table" and results or {}
    local n = push(results, 1)
    state.browseRead = #results
    browseAnswered(GetTime(), n)
end)

ns.on("AUCTION_HOUSE_BROWSE_RESULTS_ADDED", function(added)
    local n
    if type(added) == "table" then
        n = push(added, 1)
        state.browseRead = state.browseRead + #added
    else
        local ok, results = pcall(AH.GetBrowseResults)
        results = ok and type(results) == "table" and results or {}
        n = push(results, state.browseRead + 1)
        state.browseRead = #results
    end
    browseAnswered(GetTime(), n)
end)

ns.on("AUCTION_HOUSE_BROWSE_FAILURE", function()
    local req = state.req
    if req and (req.kind == "browse" or req.kind == "more") then
        state.req = nil
        browseFailed(GetTime())
    end
end)

local function onItemResults(itemKey)
    if type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" then
        return
    end
    local key = ns.keyOf(itemKey)
    local req = state.req
    if req and req.kind == "search" and req.key == key then
        state.req = nil
        return Scan.read(req, "item")
    end
    local d = state.deals[key]
    if d and d.kind == "item" then
        Scan.read(d, "item") -- after a purchase, or somebody else's search of it
    end
end
ns.on("ITEM_SEARCH_RESULTS_UPDATED", onItemResults)
ns.on("ITEM_SEARCH_RESULTS_ADDED", onItemResults)

local function onCommodityResults(itemID)
    if type(itemID) ~= "number" then
        return
    end
    local req = state.req
    if req and req.kind == "search" and req.id == itemID then
        state.req = nil
        return Scan.read(req, "commodity")
    end
    for _, d in pairs(state.deals) do
        if d.kind == "commodity" and d.id == itemID then
            return Scan.read(d, "commodity")
        end
    end
end
ns.on("COMMODITY_SEARCH_RESULTS_UPDATED", onCommodityResults)
ns.on("COMMODITY_SEARCH_RESULTS_ADDED", onCommodityResults)

-- The server threw a request away: it is sent again.
ns.on("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    local req = state.req
    local t = GetTime()
    if req and t - req.at <= 3 then
        state.req = nil
        if req.kind ~= "search" then
            browseFailed(t)
        end
    end
end)

---------------------------------------------------------------------------------------------------
-- Other senders (the game's Buy tab, other addons)
---------------------------------------------------------------------------------------------------
-- `typed`: a search of the game's own Buy tab (its list should stay a while), not an addon's.
function Scan.onForeignBrowse(typed)
    local t = GetTime()
    state.foreignAt = t
    local hold = t + ((typed and Scan.blizzardVisible()) and Scan.PLAYER_BROWSE_HOLD or Scan.FOREIGN_QUIET)
    state.browseHoldUntil = max(state.browseHoldUntil or 0, hold)
    state.browseRead = 0
    local r = state.round
    if r and r.phase ~= "done" then
        r.broken = true
    end
end

function Scan.installHooks()
    if Scan.hooked or not hooksecurefunc or type(AH) ~= "table" then
        return
    end
    Scan.hooked = true
    local function hook(name, fn)
        if type(AH[name]) == "function" then
            hooksecurefunc(AH, name, fn)
        end
    end
    -- Every item search moves the server's "last item search" (what an item auction sells from).
    local function searched(itemKey)
        if ns.own or type(itemKey) ~= "table" or type(itemKey.itemID) ~= "number" then
            return
        end
        local t = GetTime()
        state.lastSearchKey = ns.keyOf(itemKey)
        state.lastSearchAt = t
        state.foreignSearchAt = t
    end
    hook("SendSearchQuery", searched)
    hook("SendSellSearchQuery", searched)
    hook("RefreshItemSearchResults", searched)
    hook("RefreshCommoditySearchResults", function(itemID)
        if type(itemID) == "number" then
            searched({ itemID = itemID })
        end
    end)
    -- Every browse replaces the browse results VendorFlip's round was reading. (Paging them with
    -- RequestMoreBrowseResults, as the game's list does when scrolled, does not.)
    hook("SendBrowseQuery", function()
        if not ns.own then
            Scan.onForeignBrowse(true)
        end
    end)
    local function browsed()
        if not ns.own then
            Scan.onForeignBrowse(false)
        end
    end
    hook("SearchForFavorites", browsed)
    hook("SearchForItemKeys", browsed)
end

---------------------------------------------------------------------------------------------------
-- Settings, ignore, pause
---------------------------------------------------------------------------------------------------
function Scan.forgetItem(id)
    for key, d in pairs(state.deals) do
        if d.id == id then
            state.deals[key] = nil
        end
    end
    for key, c in pairs(state.candidates) do
        if c.id == id then
            state.candidates[key] = nil
        end
    end
end

-- Settings changed: deals that no longer qualify go, and every item may be checked again.
function Scan.settingsChanged(queryChanged)
    for key, d in pairs(state.deals) do
        if not Scan.allowed(d.id, d.kind == "commodity") or not Scan.plan(d, math.huge) then
            state.deals[key] = nil
        end
    end
    state.candidates = {}
    state.judged = {}
    if queryChanged and state.round and state.round.phase ~= "done" then
        state.round.broken = true
    end
    if state.round and state.round.phase == "done" then
        state.nextRoundAt = 0
    end
    dirty()
end

function Scan.togglePause()
    state.paused = not state.paused
    dirty()
end

---------------------------------------------------------------------------------------------------
-- Status text
---------------------------------------------------------------------------------------------------
local function thousands(n)
    local s = tostring(floor(n))
    return (s:reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", ""))
end

function Scan.status(t)
    if not state.open then
        return "Open the auction house to scan for flips."
    end
    local parts = {}
    local r = state.round
    local active = ns.playerActive(t)
    if state.paused then
        parts[1] = "|cffffd100Paused|r"
    elseif not active and state.foreignSearchAt and t - state.foreignSearchAt < Scan.FOREIGN_HOLD then
        parts[1] = "Waiting: another search is using the AH"
    elseif not active and Scan.blizzardBusy() then
        parts[1] = "Waiting: you are buying or selling in the AH window"
    elseif state.browseHoldUntil and t < state.browseHoldUntil then
        parts[1] = "Waiting: another browse is using the AH"
    elseif r and r.phase ~= "done" and r.items then
        parts[1] = ("Scanning: %s items"):format(thousands(r.items))
    elseif state.lastRound then
        parts[1] = ("Last round: %s items in %ds"):format(thousands(state.lastRound.items), floor(state.lastRound.seconds + 0.5))
    else
        parts[1] = "Starting..."
    end
    local nc = count(state.candidates)
    if nc > 0 then
        parts[#parts + 1] = ("checking %d"):format(nc)
    end
    local nd = count(state.deals)
    parts[#parts + 1] = nd == 1 and "1 deal" or (nd .. " deals")
    return table.concat(parts, " · ")
end

function Scan.debugLine()
    local req = state.req
    local r = state.round
    local ok, ready = pcall(AH.IsThrottledMessageSystemReady)
    return ("open=%s paused=%s req=%s round=%s items=%s cands=%d deals=%d judged=%d lastSearch=%s throttle=%s busy=%s"):format(
        tostring(state.open),
        tostring(state.paused),
        req and (req.kind .. (req.key and (":" .. req.key) or "")) or "-",
        r and tostring(r.phase) or "-",
        r and tostring(r.items) or "-",
        count(state.candidates),
        count(state.deals),
        count(state.judged),
        tostring(state.lastSearchKey),
        tostring(ok and ready),
        tostring(ns.Buy and ns.Buy.busy())
    )
end

---------------------------------------------------------------------------------------------------
-- Auction house open / closed, and the frame loop
---------------------------------------------------------------------------------------------------
local AH_EVENTS = {
    "AUCTION_HOUSE_BROWSE_RESULTS_UPDATED",
    "AUCTION_HOUSE_BROWSE_RESULTS_ADDED",
    "AUCTION_HOUSE_BROWSE_FAILURE",
    "ITEM_SEARCH_RESULTS_UPDATED",
    "ITEM_SEARCH_RESULTS_ADDED",
    "COMMODITY_SEARCH_RESULTS_UPDATED",
    "COMMODITY_SEARCH_RESULTS_ADDED",
    "AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED",
    "AUCTION_HOUSE_THROTTLED_SYSTEM_READY",
    "ITEM_DATA_LOAD_RESULT",
    "PLAYER_MONEY",
    "AUCTION_HOUSE_PURCHASE_COMPLETED",
    "ITEM_PURCHASED",
    "AUCTION_HOUSE_SHOW_ERROR",
    "COMMODITY_PRICE_UPDATED",
    "COMMODITY_PRICE_UNAVAILABLE",
    "COMMODITY_PURCHASE_SUCCEEDED",
    "COMMODITY_PURCHASE_FAILED",
    "COMMODITY_PURCHASED",
}

local lastPrune = 0
local function prune(t)
    for key, d in pairs(state.deals) do
        if d.readAt and t - d.readAt > Scan.EXPIRE then
            state.deals[key] = nil
        end
    end
    for key, c in pairs(state.candidates) do
        if t - c.at > Scan.EXPIRE then
            state.candidates[key] = nil
        end
    end
    for key, j in pairs(state.judged) do
        if t - j.at > j.ttl then
            state.judged[key] = nil
        end
    end
end

function Scan.onUpdate()
    local t = GetTime()
    ns.pumpLoads(t)
    judgeBacklog()
    ns.Buy.tick(t)
    if t - lastPrune >= 1 then
        lastPrune = t
        prune(t)
    end
    if not ns.Buy.busy() then
        local req = state.req
        if req then
            checkReq(req, t)
        elseif ns.throttleReady(t) then
            Scan.next(t)
        end
    end
    if ns.UI then
        ns.UI.tick(t)
    end
end

ns.on("AUCTION_HOUSE_SHOW", function()
    if not ns.db then
        return
    end
    local t = GetTime()
    state.open = true
    state.paused = false
    state.req, state.round = nil, nil
    state.nextRoundAt = t + Scan.START_DELAY
    state.browseRead = 0
    state.lastSearchKey, state.lastSearchAt = nil, 0
    state.foreignAt, state.foreignSearchAt, state.browseHoldUntil = nil, nil, nil
    state.rowWant = nil
    notReadySince = nil
    ns.listen(AH_EVENTS)
    ns.frame:SetScript("OnUpdate", Scan.onUpdate)
    if ns.UI then
        ns.UI.open()
    end
end)

ns.on("AUCTION_HOUSE_CLOSED", function()
    if not state.open then
        return
    end
    state.open = false
    if ns.Buy then
        ns.Buy.closed()
    end
    state.req, state.round = nil, nil
    state.candidates, state.deals, state.rowWant = {}, {}, nil
    backlog, bHead, bTail = {}, 1, 0
    ns.clearLoads()
    ns.unlisten(AH_EVENTS)
    ns.frame:SetScript("OnUpdate", nil)
    if ns.UI then
        ns.UI.close()
    end
end)

-- New deal: one sound for a burst, and only while you are not already clicking.
local lastAlert = -100
function ns.alert()
    local t = GetTime()
    if not ns.S.sound or t - lastAlert < 10 or t - state.lastPressAt < 10 then
        return
    end
    lastAlert = t
    pcall(PlaySound, SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959, "Master")
    if FlashClientIcon then
        pcall(FlashClientIcon)
    end
end
