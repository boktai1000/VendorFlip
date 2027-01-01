-- Scenarios for VendorFlip against the Forever model (mock.lua). Each runs in a fresh Lua state.
T = { list = {} }
local ns = M.ns

local function add(name, fn)
    T.list[#T.list + 1] = name
    T[name] = fn
end

local function check(cond, msg)
    if not cond then
        error("CHECK FAILED: " .. tostring(msg), 2)
    end
end

function T.run(name)
    local ok, err = pcall(T[name])
    if ok and #M.errors > 0 then
        ok, err = false, "Lua errors: " .. table.concat(M.errors, " | ")
    end
    return ok, err and tostring(err) or nil
end

-- lock globals: the addon may not create new ones at run time
setmetatable(_G, {
    __newindex = function(t, k, v)
        M.errors[#M.errors + 1] = "stray global: " .. tostring(k)
        rawset(t, k, v)
    end,
})

local function stdItems()
    M.addItem(2589, { name = "Linen Cloth", quality = 1, stack = 20, sell = 13, class = 7, commodity = true })
    M.addItem(2592, { name = "Wool Cloth", quality = 1, stack = 20, sell = 33, class = 7, commodity = true })
    M.addItem(1001, { name = "Ritual Belt", quality = 2, stack = 1, sell = 4500, class = 4 })
    M.addItem(1002, { name = "Broken Fang", quality = 0, stack = 1, sell = 120, class = 15 })
    M.addItem(1003, { name = "Signet Ring", quality = 2, stack = 1, sell = 2000, class = 4, unique = "Unique" })
    M.addItem(1004, { name = "Crippling Poison", quality = 1, stack = 1, sell = 500, class = 0 })
    M.addItem(1005, { name = "Heavy Mace", quality = 1, stack = 1, sell = 1500, class = 2 })
    M.addItem(1006, { name = "Pattern: Thing", quality = 2, stack = 1, sell = 200, class = 9 })
    M.addItem(1007, { name = "Band of Kings", quality = 3, stack = 1, sell = 3000, class = 4, unique = "Unique-Equipped" })
    M.addItem(1008, { name = "Charm (2)", quality = 2, stack = 1, sell = 3000, class = 4, unique = "Unique (2)" })
end

local function filler(n, base)
    base = base or 20000
    for i = 1, n do
        local id = base + i
        M.addItem(id, { name = "Filler " .. i, quality = 1, stack = 1, sell = 100, class = 15 })
        M.listItem(id, 150 + (i % 50))
    end
end

local function now()
    return GetTime()
end
-- The deal a click would buy right now (nil while it is still getting ready).
local function target()
    local d, plan, ready = ns.Scan.target(now())
    if ready then
        return d, plan
    end
end
local function click()
    VendorFlipBuyButton:Click("LeftButton")
end
local function settle()
    return M.waitFor(function()
        return not ns.Buy.busy()
    end, 15)
end
local function waitTarget(timeout)
    return M.waitFor(function()
        return target() ~= nil
    end, timeout or 30)
end
-- Click until `cond` or n clicks, `gap` seconds apart (spam).
local function spam(n, gap, cond)
    for _ = 1, n do
        if cond and cond() then
            return true
        end
        click()
        M.run(gap or 0.15)
    end
    return cond and cond() or false
end
local function noDrops()
    check(M.purchases.silentDropped == 0, "purchases silently dropped by the server: " .. M.purchases.silentDropped)
    check(M.purchases.dropped == 0, "purchases thrown away while busy: " .. M.purchases.dropped)
end
local function dealCount()
    local n = 0
    for _ in pairs(ns.state.deals) do
        n = n + 1
    end
    return n
end

---------------------------------------------------------------------------------------------------
add("item flip: found, armed, one click buys it", function()
    stdItems()
    filler(120)
    M.money = 100000
    local aid = M.listItem(1001, 3000)
    M.openAH()
    check(VendorFlipFrame:IsShown(), "window shown at the AH")
    check(waitTarget(30), "deal ready")
    local d, p = target()
    check(d.id == 1001 and p.cost == 3000 and p.profit == 1500, "plan " .. tostring(p and p.profit))
    ns.UI.refresh()
    check(VendorFlipBuyButton.title:GetText():find("Ritual Belt"), "button names the item: " .. VendorFlipBuyButton.title:GetText())
    check(VendorFlipBuyButton.sub:GetText():find("Pay"), "button sub line")
    check(VendorFlipBuyButton.style == "ready", "button style ready")
    click()
    check(settle(), "purchase answered")
    check(M.purchases.bought == 1 and M.money == 97000, "bought once, money " .. M.money)
    check(ns.session.bought == 1 and ns.session.value == 4500 and ns.session.spent == 3000, "session stats")
    check(ns.db.stats.bought == 1, "lifetime stats")
    check(M.server.auctions[aid].sold, "server sold it")
    M.run(1)
    ns.UI.refresh()
    check(target() == nil, "nothing left")
    check(VendorFlipBuyButton.title:GetText() == "No deals yet", "button back to no deals: " .. VendorFlipBuyButton.title:GetText())
    noDrops()
end)

add("bucket of identical auctions: spam buys them all (server sends updates)", function()
    stdItems()
    filler(60)
    M.money = 100000
    for _ = 1, 3 do
        M.listItem(1001, 3000)
    end
    M.listItem(1001, 3500)
    M.listItem(1001, 4600) -- above vendor: never
    M.openAH()
    check(waitTarget(30), "deal ready")
    spam(30, 0.15, function()
        return M.purchases.bought >= 4
    end)
    check(M.purchases.bought == 4, "bought 4, got " .. M.purchases.bought)
    check(M.money == 100000 - 3 * 3000 - 3500, "money " .. M.money)
    M.run(2)
    check(M.purchases.bought == 4, "never the one above vendor")
    noDrops()
end)

add("bucket of identical auctions: spam buys them all (no server updates)", function()
    M.cfg.autoUpdate = false
    stdItems()
    filler(60)
    M.money = 100000
    for _ = 1, 3 do
        M.listItem(1001, 3000)
    end
    M.openAH()
    check(waitTarget(30), "deal ready")
    spam(40, 0.15, function()
        return M.purchases.bought >= 3
    end)
    check(M.purchases.bought == 3, "bought 3, got " .. M.purchases.bought)
    noDrops()
end)

add("most profitable deal is on the button once the scan settles", function()
    stdItems()
    filler(80)
    M.money = 100000
    M.listItem(1005, 500) -- mace: +1000
    M.listItem(1001, 3000) -- belt: +1500
    M.listCommodity(2589, 10, 20) -- linen 20 x 3c = +60
    M.openAH()
    M.run(25)
    local d, p = target()
    check(d and d.id == 1001, "belt is the target, got " .. tostring(d and d.name))
    spam(30, 0.15, function()
        return M.purchases.bought >= 1 + 1 + 20
    end)
    check(M.boughtItems[1].id == 1001, "belt bought first")
    check(M.purchases.bought == 22, "all bought: " .. M.purchases.bought)
    noDrops()
end)

add("commodity: one click buys every profitable unit", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listCommodity(2589, 8, 40)
    M.listCommodity(2589, 10, 60)
    M.listCommodity(2589, 15, 100)
    M.openAH()
    check(waitTarget(30), "deal ready")
    local d, p = target()
    check(d.kind == "commodity" and p.qty == 100 and p.cost == 920 and p.profit == 380, "plan qty " .. p.qty .. " cost " .. p.cost)
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 100 and M.money == 100000 - 920, "bought 100 for 920, money " .. M.money)
    check(M.purchases.quotes == 1 and M.purchases.confirms == 1, "one quote, one confirm")
    check(ns.session.bought == 100 and ns.session.value == 1300, "stats " .. ns.session.bought)
    M.run(3)
    check(target() == nil, "no more profitable units")
    noDrops()
end)

add("commodity: price went up after the check -> cancelled, nothing bought", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listCommodity(2589, 8, 100)
    M.openAH()
    check(waitTarget(30), "deal ready")
    -- someone buys the cheap units; only expensive ones remain
    M.server.tiers[2589] = { { price = 14, qty = 200, own = 0 } }
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 0 and M.money == 100000, "nothing bought")
    check(M.cancels >= 1, "quote cancelled")
    M.run(5)
    check(ns.state.deals["2589:0:0:0"] == nil, "deal dropped after re-read")
end)

add("bid-only listing is checked once, not again while unchanged", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 6000, { bid = 1000 })
    M.openAH()
    M.run(40)
    check(dealCount() == 0, "no deal")
    local searches = M.searchesSent
    check(searches == 1, "searched once, " .. searches)
    check(ns.state.lastRound ~= nil, "rounds complete")
end)

add("unique items: Unique and Unique (N) skipped, Unique-Equipped bought; box off buys all", function()
    stdItems()
    M.addItem(1009, { name = "Mana Stone", quality = 2, stack = 1, sell = 3000, class = 15, unique = "Unique: Mana Stones (1)" })
    M.addItem(1010, { name = "Prism Gem", quality = 2, stack = 1, sell = 3000, class = 3, unique = "Unique-Equipped: Prisms (3)" })
    filler(40)
    M.money = 100000
    M.listItem(1003, 1000) -- Unique: skipped
    M.listItem(1008, 1000) -- Unique (2): skipped
    M.listItem(1009, 1000) -- Unique: Mana Stones (1): skipped
    M.listItem(1007, 1000) -- Unique-Equipped: bought
    M.listItem(1010, 1000) -- Unique-Equipped: Prisms (3): bought
    M.openAH()
    M.run(20)
    check(dealCount() == 2, "only the Unique-Equipped items are deals: " .. dealCount())
    check(ns.state.deals["1007:0:0:0"] and ns.state.deals["1010:0:0:0"], "Unique-Equipped deals")
    spam(20, 0.15, function()
        return M.purchases.bought >= 2
    end)
    check(M.purchases.bought == 2, "bought the two Unique-Equipped items: " .. M.purchases.bought)
    local cb = VendorFlipFrame.checks[1]
    check(cb.key == "ignoreUnique" and cb:GetChecked(), "checkbox on")
    cb:SetChecked(false)
    cb:Click()
    check(ns.S.ignoreUnique == false, "setting off")
    spam(60, 0.15, function()
        return M.purchases.bought >= 5
    end)
    check(M.purchases.bought == 5, "box off: the Unique ones too: " .. M.purchases.bought)
    noDrops()
end)

add("unique check: the tooltip decides; without one, the item data's flag", function()
    stdItems()
    -- the item data's flag says unique, the tooltip says Unique-Equipped: bought
    M.addItem(1011, { name = "Band of Flags", quality = 2, stack = 1, sell = 3000, class = 4, unique = "Unique-Equipped", uniqueApi = true })
    -- no tooltip to read: the flag decides (skipped)
    M.addItem(1012, { name = "Silent Ring", quality = 2, stack = 1, sell = 3000, class = 4, uniqueApi = true, noTooltip = true })
    -- no tooltip, no flag: bought
    M.addItem(1013, { name = "Plain Ring", quality = 2, stack = 1, sell = 3000, class = 4, noTooltip = true })
    check(ns.isUnique(1011) == false, "tooltip wins over the flag")
    check(ns.isUnique(1012) == true, "flag without a tooltip")
    check(ns.isUnique(1013) == false, "neither")
    check(ns.isUnique(1003) == true and ns.isUnique(1008) == true and ns.isUnique(1007) == false, "stdItems")
end)

add("ignore button, ignored-items window (two sections), remove, clear mine", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1005, 500)
    M.openAH()
    M.run(20)
    ns.UI.refresh()
    local first = ns.UI.current
    check(first and first.id == 1001, "belt on the button")
    VendorFlipFrame.ignoreBtn:Click()
    check(ns.db.ignored[1001], "belt ignored")
    check(ns.state.deals["1001:0:0:0"] == nil, "deal gone")
    ns.UI.refresh()
    check(ns.UI.current and ns.UI.current.id == 1005, "mace next")
    local builtIn = 0
    for _ in pairs(ns.MERCHANT_REFUSES) do
        builtIn = builtIn + 1
    end
    check(VendorFlipFrame.ignoredBtn:GetText() == ("Ignored items (%d)"):format(1 + builtIn), VendorFlipFrame.ignoredBtn:GetText())
    VendorFlipFrame.rows[1]:Click("RightButton") -- right-click a row ignores too
    check(ns.db.ignored[1005], "mace ignored by right-click")
    VendorFlipFrame.ignoredBtn:Click()
    local g = VendorFlipIgnoredFrame
    check(g and g:IsShown(), "ignored window open")
    check(g.rows[1].header:GetText() == "Ignored by you (2)", tostring(g.rows[1].header:GetText()))
    check(g.rows[2].name:GetText():find("Heavy Mace") and g.rows[3].name:GetText():find("Ritual Belt"), "mine, by name")
    check(g.rows[4].header:GetText() == ("Merchants won't buy (%d)"):format(builtIn), tostring(g.rows[4].header:GetText()))
    check(g.rows[5].refused and g.more:GetText() == "(scroll)", "refused rows follow; scroll hint")
    g.rows[3].remove:Click()
    check(not ns.db.ignored[1001], "belt removed from ignored")
    M.run(20)
    check(waitTarget(30) and target().id == 1001, "belt found again")
    g.clear:Click()
    check(ns.db.ignored[1005], "first click only arms")
    g.clear:Click()
    check(next(ns.db.ignored) == nil, "mine cleared")
    check(ns.db.refused[5530], "merchants won't buy kept")
end)

add("gray items box: off excludes junk from the scan", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1002, 50) -- gray, vendor 120 -> +70
    M.openAH()
    check(waitTarget(30), "gray deal found")
    local cb = VendorFlipFrame.checks[3]
    check(cb.key == "grays", "grays box")
    cb:SetChecked(false)
    cb:Click()
    check(dealCount() == 0, "gray deal removed")
    M.run(30)
    check(dealCount() == 0, "not found again")
    check(#M.lastQuery.filters == 6, "browse asks without Poor quality")
end)

add("spamming during a scan never sends a purchase into a busy line", function()
    stdItems()
    filler(400)
    M.money = 1000000
    for i = 1, 6 do
        M.listItem(1001, 2500 + i * 100)
        M.listItem(1005, 300 + i * 50)
    end
    M.listCommodity(2589, 9, 50)
    M.openAH()
    for _ = 1, 600 do
        click()
        M.run(0.05)
    end
    check(M.purchases.bought == 12 + 50, "everything bought: " .. M.purchases.bought)
    noDrops()
end)

add("sold to someone else before the click: one failed try, then gone", function()
    stdItems()
    filler(40)
    M.money = 100000
    local aid = M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    M.unlist(aid)
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 0 and M.purchases.failed == 1, "failed once")
    M.run(10)
    check(dealCount() == 0, "deal gone")
    spam(10, 0.2)
    check(M.purchases.sent == 1, "no more tries: " .. M.purchases.sent)
    check(M.money == 100000, "money untouched")
end)

add("another addon searches: armed deal is not bought blind, a click re-arms it", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1005, 1600) -- above vendor 1500: just something to search
    M.openAH()
    check(waitTarget(30), "ready")
    C_AuctionHouse.SendSearchQuery(M.key(1005), {}, true) -- not ours
    check(target() == nil, "no longer buyable")
    M.run(1)
    ns.UI.refresh()
    check(VendorFlipFrame.status:GetText():find("Waiting"), "status says waiting: " .. VendorFlipFrame.status:GetText())
    local sent = M.purchases.sent
    click()
    check(M.purchases.sent == sent, "first click sends nothing")
    spam(20, 0.15, function()
        return M.purchases.bought >= 1
    end)
    check(M.purchases.bought == 1, "bought after re-arming")
    noDrops()
end)

add("another addon browses mid-round: the round starts over and finishes", function()
    M.cfg.pageSize = 20
    stdItems()
    filler(300)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    M.run(3)
    local browses = M.browsesSent
    C_AuctionHouse.SendBrowseQuery({ searchString = "x", filters = {}, sorts = {}, itemClassFilters = {} })
    check(ns.state.round and ns.state.round.broken, "round marked broken")
    M.run(60)
    check(M.browsesSent >= browses + 2, "our round restarted")
    check(ns.state.lastRound and ns.state.lastRound.items >= 300, "a whole round finished: " .. tostring(ns.state.lastRound and ns.state.lastRound.items))
    check(dealCount() == 1, "deal found")
end)

add("AH closed while a quote is pending: cancelled, reopen works", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listCommodity(2589, 8, 50)
    M.openAH()
    check(waitTarget(30), "ready")
    click()
    check(ns.Buy.busy(), "quote pending")
    M.closeAH()
    check(not ns.Buy.busy(), "purchase cleared")
    check(M.cancels >= 1, "quote cancelled")
    check(not VendorFlipFrame:IsShown(), "window hidden")
    M.run(2) -- the quote answer arrives after close: ignored
    check(M.purchases.confirms == 0, "never confirmed")
    M.openAH()
    check(waitTarget(30), "ready again")
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 50, "bought after reopening")
end)

add("purchase event missing: booked by the money", function()
    M.cfg.purchaseEvent = false
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    click()
    check(settle(), "answered")
    check(ns.session.bought == 1, "booked")
end)

add("purchase event before the money: booked once", function()
    M.cfg.moneyFirst = false
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1001, 3100)
    M.openAH()
    check(waitTarget(30), "ready")
    spam(20, 0.15, function()
        return M.purchases.bought >= 2
    end)
    M.run(2)
    check(ns.session.bought == 2 and ns.session.spent == 6100, "booked twice exactly: " .. ns.session.bought)
end)

add("Internal auction error right before a purchase that went through: counted as bought", function()
    M.cfg.dbErrorBeforeSuccess = true
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    click()
    check(settle(), "answered")
    check(ns.session.bought == 1, "booked as bought")
    check(not VendorFlipFrame.say:GetText():find("refused"), "no refusal message: " .. VendorFlipFrame.say:GetText())
end)

add("click thrown away by the server: next click buys it", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    -- client says ready, server is busy with something: the purchase is thrown away
    M.cfg.lyingThrottle = true
    M.server.inflight = 1
    click()
    M.run(0.3)
    check(M.purchases.dropped == 1, "dropped")
    check(not ns.Buy.busy(), "op cleared")
    check(VendorFlipFrame.say:GetText():find("dropped"), "says dropped")
    M.server.inflight = 0
    M.cfg.lyingThrottle = false
    spam(10, 0.15, function()
        return M.purchases.bought >= 1
    end)
    check(M.purchases.bought == 1, "bought on a later click")
end)

add("no answer to a purchase: counted later when its money leaves", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    M.cfg.silentPurchase = true
    click()
    M.run(5)
    check(not ns.Buy.busy(), "gave up waiting")
    check(ns.session.bought == 0, "not counted yet")
    M.money = M.money - 3000
    M.fire("PLAYER_MONEY")
    check(ns.session.bought == 1, "counted late")
end)

add("not enough gold: listed, not bought", function()
    stdItems()
    filler(20)
    M.money = 1000
    M.listItem(1001, 3000)
    M.openAH()
    M.run(20)
    check(dealCount() == 1, "deal listed")
    check(target() == nil, "not a target")
    ns.UI.refresh()
    check(VendorFlipFrame.rows[1].profit:GetText():find("need gold"), "row says need gold")
    click()
    check(M.purchases.sent == 0, "nothing sent")
    check(VendorFlipFrame.say:GetText():find("Not enough gold"), VendorFlipFrame.say:GetText())
end)

add("max spend per click and min profit", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000) -- +1500
    M.listItem(1005, 500) -- +1000
    M.listCommodity(2589, 12, 30) -- +1c each: 30c
    ns.S.maxPrice = 2000
    ns.S.minProfit = 50
    M.openAH()
    M.run(30)
    check(ns.state.deals["1001:0:0:0"] == nil, "belt over max spend")
    check(ns.state.deals["2589:0:0:0"] == nil, "linen under min profit")
    check(ns.state.deals["1005:0:0:0"] ~= nil, "mace is a deal")
    -- typing a new min profit
    local box = VendorFlipFrame.minBox
    box:SetFocus()
    box:SetText("12s")
    box._scripts.OnEnterPressed(box)
    check(ns.S.minProfit == 1200, "min profit parsed: " .. ns.S.minProfit)
    check(box:GetText() == "12s", "box shows 12s: " .. box:GetText())
    check(dealCount() == 0, "mace (+10s) dropped")
    box:SetFocus()
    box:SetText("abc")
    box._scripts.OnEnterPressed(box)
    check(ns.S.minProfit == 1200, "garbage ignored")
    local mx = VendorFlipFrame.maxBox
    mx:SetFocus()
    mx:SetText("")
    mx._scripts.OnEnterPressed(mx)
    check(ns.S.maxPrice == 0, "empty max = no limit")
end)

add("merchant learning: a lower real price stops a false flip", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.buyback = { { id = 1006, price = 300, qty = 2 } } -- sold 2 for 3s: 1s 50c each, data says 2s
    M.fire("MERCHANT_SHOW")
    M.fire("MERCHANT_CLOSED")
    check(ns.db.vendorFix[1006] == 150, "learned 150: " .. tostring(ns.db.vendorFix[1006]))
    M.listItem(1006, 160)
    M.openAH()
    M.run(20)
    check(dealCount() == 0, "no deal at 160")
    -- gear is never learned (wear lowers the price)
    M.buyback = { { id = 1001, price = 100, qty = 1 } }
    M.fire("MERCHANT_SHOW")
    check(ns.db.vendorFix[1001] == nil, "gear not learned")
end)

add("merchant refusal with the error message: never bought", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.refuses[1004] = true
    M.refuseMessage = true
    M.bags["0:1"] = { id = 1004, count = 5 }
    M.merchant(true)
    C_Container.UseContainerItem(0, 1)
    M.run(0.5)
    M.merchant(false)
    check(ns.db.refused[1004], "refused")
    check(M.chat[#M.chat]:find("won't buy"), "told in chat")
    M.listItem(1004, 100)
    M.openAH()
    M.run(20)
    check(dealCount() == 0, "no deal")
end)

add("merchant refusal without a word: learned after two tries, a sold item is not", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.refuses[1004] = true
    M.bags["0:1"] = { id = 1004, count = 5 }
    M.bags["0:2"] = { id = 1005, count = 1 }
    M.merchant(true)
    C_Container.UseContainerItem(0, 1)
    C_Container.UseContainerItem(0, 1) -- a double click counts once
    M.run(2.5)
    check(not ns.db.refused[1004], "one try is not enough")
    C_Container.UseContainerItem(0, 1)
    M.run(2.5)
    check(ns.db.refused[1004], "two tries a second apart: refused")
    C_Container.UseContainerItem(0, 2) -- the mace sells
    M.run(2.5)
    C_Container.UseContainerItem(0, 2)
    M.run(2.5)
    check(not ns.db.refused[1005] and M.bags["0:2"] == nil, "a sold item is never refused")
    -- the game's own "no value" flag counts at once
    M.addItem(1014, { name = "Odd Trinket", quality = 1, stack = 1, sell = 400, class = 15 })
    M.bags["0:3"] = { id = 1014, count = 1, noValue = true }
    C_Container.UseContainerItem(0, 3)
    check(ns.db.refused[1014], "hasNoValue refused at once")
    M.merchant(false)
end)

add("built-in: Blinding Powder and the rogue poisons are never bought", function()
    stdItems()
    M.addItem(5530, { name = "Blinding Powder", quality = 1, stack = 20, sell = 125, class = 15, commodity = true })
    M.addItem(8928, { name = "Instant Poison VI", quality = 1, stack = 20, sell = 125, class = 0, commodity = true })
    filler(20)
    M.money = 1000000
    M.listCommodity(5530, 122, 355) -- the in-game listing: x355, 3c under vendor
    M.listCommodity(8928, 50, 20)
    M.listItem(1001, 3000)
    M.openAH()
    M.run(20)
    check(dealCount() == 1 and ns.state.deals["1001:0:0:0"], "only the belt")
    check(ns.vendorPrice(5530) == 0, "no vendor price for Blinding Powder")
    -- Remove puts it back, and a reload does not add it again
    ns.unignore(5530)
    M.run(20)
    check(ns.state.deals["5530:0:0:0"] ~= nil, "removed: a deal again")
    ns.init()
    check(not ns.db.refused[5530], "not added back after a reload")
end)

add("items not loaded yet: judged once their data arrives, prices saved", function()
    M.addItem(1001, { name = "Ritual Belt", quality = 2, stack = 1, sell = 4500, class = 4, cached = false })
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "deal after load")
    check(M.loadRequests >= 1, "item data asked for")
    check(ns.db.vendor[1001] == 4500, "vendor price saved")
end)

add("stuck request limit: one request every 5 seconds still goes", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.cfg.stuckThrottle = true
    M.openAH()
    M.run(30)
    check(M.browsesSent >= 1, "browse sent despite the stuck limit")
    check(dealCount() == 1, "deal found")
end)

add("big house: a whole round with 3000 items finds every deal", function()
    M.cfg.pageSize = 500
    stdItems()
    filler(3000)
    M.money = 1000000
    M.listItem(1001, 3000)
    M.listItem(1005, 500)
    M.listItem(1002, 50)
    M.listCommodity(2589, 9, 100)
    M.listCommodity(2592, 20, 100)
    M.openAH()
    M.run(30)
    check(ns.state.lastRound and ns.state.lastRound.items >= 3000, "round done")
    check(dealCount() == 5, "5 deals: " .. dealCount())
    spam(40, 0.15, function()
        return M.purchases.bought >= 3 + 200
    end)
    check(M.purchases.bought == 203, "all bought: " .. M.purchases.bought)
    noDrops()
end)

add("key binding buys like a click", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    M.hardware = true
    VendorFlip_Buy()
    M.hardware = false
    check(settle(), "answered")
    check(M.purchases.bought == 1, "bought with the key")
end)

add("gear endings: two versions of one item, both bought", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000, { suffix = 14320 })
    M.listItem(1001, 3200, { suffix = 14321 })
    M.openAH()
    M.run(20)
    check(dealCount() == 2, "two deals")
    spam(30, 0.15, function()
        return M.purchases.bought >= 2
    end)
    check(M.purchases.bought == 2, "both bought")
    noDrops()
end)

add("own auctions are never bought", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000, { own = true })
    M.openAH()
    M.run(20)
    spam(10, 0.2)
    check(M.purchases.sent == 0, "nothing sent")
end)

add("clicking with no deals does not stop the scan", function()
    M.cfg.pageSize = 20
    stdItems()
    filler(200)
    M.money = 100000
    M.openAH()
    for _ = 1, 200 do
        click()
        M.run(0.1)
    end
    check(ns.state.lastRound ~= nil, "rounds finish while clicking")
    check(M.purchases.sent == 0, "nothing bought")
end)

add("slash commands", function()
    stdItems()
    SlashCmdList.VENDORFLIP("ignore |cff1eff00|Hitem:1001::::::::::::|h[Ritual Belt]|h|r")
    check(ns.db.ignored[1001] == "Ritual Belt", "ignored by link")
    SlashCmdList.VENDORFLIP("unignore 1001")
    check(ns.db.ignored[1001] == nil, "unignored by id")
    SlashCmdList.VENDORFLIP("stats")
    check(M.chat[#M.chat]:find("all time"), "stats printed")
    SlashCmdList.VENDORFLIP("")
    check(VendorFlipFrame:IsShown(), "toggle shows the window")
    SlashCmdList.VENDORFLIP("status")
    check(M.chat[#M.chat]:find("open=false"), "status line")
end)

add("pause stops the scan, clicks still buy a ready deal", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    VendorFlipFrame.pauseBtn:Click()
    check(ns.state.paused, "paused")
    local b = M.browsesSent
    M.run(20)
    check(M.browsesSent == b, "no browse while paused")
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 1, "bought while paused")
end)

add("fresh saved data: defaults, built-in merchant refusals", function()
    VendorFlipDB = {}
    ns.init()
    check(ns.db.version == 2 and ns.S.minProfit == 20 and ns.S.ignoreUnique == true and ns.S.maxPrice == 0, "defaults")
    local n = 0
    for id in pairs(ns.MERCHANT_REFUSES) do
        check(ns.db.refused[id] and ns.db.seeded[id], "seeded " .. id)
        n = n + 1
    end
    check(n == 21, "21 built-in items: " .. n)
    check(next(ns.db.ignored) == nil, "nothing ignored by you")
end)

add("money text and parsing", function()
    check(ns.money(1234567, true) == "123g 45s 67c", ns.money(1234567, true))
    check(ns.money(12345678, true) == "1,234g 56s 78c", ns.money(12345678, true))
    check(ns.money(5, true) == "5c" and ns.money(0, true) == "0c" and ns.money(10000, true) == "1g", "small")
    check(ns.parseMoney("1g 2s 3c") == 10203, "1g2s3c")
    check(ns.parseMoney("1.5s") == 150, "1.5s")
    check(ns.parseMoney("250") == 250, "250")
    check(ns.parseMoney("") == 0, "empty")
    check(ns.parseMoney("abc") == nil and ns.parseMoney("1x") == nil, "garbage")
    local k = ns.uniqueKind
    check(k("Unique") == "carry" and k("Unique (3)") == "carry" and k("Unique: Mana Gem (1)") == "carry", "carry limits")
    check(k("Unique-Equipped") == "equip" and k("Unique-Equipped: Prisms (3)") == "equip", "equip limits")
    check(k("Uniquely Bad Sword") == nil and k("Unique Ring") == nil, "names are not unique lines")
end)

add("the game's own buy page is open: VendorFlip waits (not when aux parked it)", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    local ahf = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    ahf.alpha = 1
    function ahf:GetAlpha()
        return self.alpha
    end
    ahf.ItemBuyFrame = CreateFrame("Frame", nil, ahf)
    ahf.ItemBuyFrame:Show()
    M.openAH()
    M.run(20)
    check((M.browsesSent or 0) == 0, "nothing sent while the buy page is open")
    ns.UI.refresh()
    check(VendorFlipFrame.status:GetText():find("buying or selling"), VendorFlipFrame.status:GetText())
    ahf.alpha = 0 -- auxForever parks the game's window
    check(waitTarget(30), "scans once the window is parked")
    ahf.alpha = 1
    ahf.ItemBuyFrame:Hide()
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 1, "bought")
end)

add("AH closed during an item purchase: tried again later only if still listed", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.cfg.silentPurchase = true
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    click()
    M.closeAH()
    M.cfg.silentPurchase = false
    M.run(6)
    M.openAH()
    check(waitTarget(40), "deal found again")
    click()
    check(settle(), "answered")
    check(M.purchases.bought == 1, "bought on the second visit")
end)

add("hovering the Buy button after clicking keeps the line free", function()
    stdItems()
    filler(200)
    M.cfg.pageSize = 20
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1001, 3000)
    M.openAH()
    check(waitTarget(30), "ready")
    click()
    check(settle(), "answered")
    M.mouseOver = VendorFlipBuyButton
    local b, s = M.browsesSent + M.moreSent, M.searchesSent
    M.run(8)
    check(M.browsesSent + M.moreSent == b, "no browse while hovering after a click")
    M.mouseOver = nil
    M.run(25)
    check(M.browsesSent + M.moreSent > b, "scan resumes")
end)

add("a search typed in the game's Buy tab keeps its list for 30 s; the game's list paging ours is fine", function()
    M.cfg.pageSize = 20
    stdItems()
    filler(100)
    M.money = 100000
    M.listItem(1001, 3000)
    local ahf = CreateFrame("Frame", "AuctionHouseFrame", UIParent)
    function ahf:GetAlpha()
        return 1
    end
    M.openAH()
    M.run(3)
    -- the game's list asks for more pages of VendorFlip's browse (scrolling)
    M.ns.own = false
    C_AuctionHouse.RequestMoreBrowseResults()
    M.run(20)
    check(ns.state.lastRound and ns.state.lastRound.items >= 100, "round finished: " .. ns.Scan.debugLine())
    -- the player types a search in the Buy tab
    local b = M.browsesSent
    C_AuctionHouse.SendBrowseQuery({ searchString = "belt", filters = {}, sorts = {}, itemClassFilters = {} })
    M.run(25)
    check(M.browsesSent == b + 1, "no browse of ours for 30 s")
    ns.UI.refresh()
    check(VendorFlipFrame.status:GetText():find("another browse"), VendorFlipFrame.status:GetText())
    M.run(10)
    check(M.browsesSent > b + 1, "scanning again after 30 s")
end)

-- Randomized run: listings come and go, other players buy, other addons search, latency varies,
-- the player spams in bursts, the AH closes and reopens, settings change. Invariants: no Lua error,
-- nothing bought that a merchant pays less for (minus the min profit), no purchase sent blind.
local function fuzz(seed)
    math.randomseed(seed)
    local rnd = math.random
    stdItems()
    for i = 1, 80 do
        M.addItem(30000 + i, { name = "Gear " .. i, quality = rnd(0, 3), stack = 1, sell = rnd(50, 8000), class = rnd(1, 2) == 1 and 2 or 4, unique = rnd(1, 10) == 1 and "Unique" or nil, cached = rnd(1, 4) ~= 1 })
    end
    for i = 1, 15 do
        M.addItem(40000 + i, { name = "Goods " .. i, quality = 1, stack = 20, sell = rnd(5, 300), class = 7, commodity = true })
    end
    M.money = rnd(20000, 400000)
    M.cfg.pageSize = rnd(20, 120)
    M.cfg.latencyFn = function()
        return 0.1 + rnd() * 0.7
    end
    local function newListing()
        if rnd(1, 3) == 1 then
            local id = 40000 + rnd(1, 15)
            local sell = M.items[id].sell
            M.listCommodity(id, math.max(1, math.floor(sell * (0.5 + rnd() * 1.2))), rnd(1, 200))
        else
            local id = 30000 + rnd(1, 80)
            local sell = M.items[id].sell
            M.listItem(id, math.max(1, math.floor(sell * (0.4 + rnd() * 1.4))), { suffix = rnd(1, 4) == 1 and rnd(1, 3) or 0, bid = rnd(1, 6) == 1 and math.floor(sell * 0.3) or nil, own = rnd(1, 30) == 1 })
        end
    end
    for _ = 1, 150 do
        newListing()
    end
    M.openAH()
    local open = true
    local clicking = 0
    for step = 1, 2400 do -- 120 s at 0.05
        local r = rnd()
        if r < 0.01 then
            newListing()
        elseif r < 0.016 then -- another player buys something
            local ids = {}
            for aid, a in pairs(M.server.auctions) do
                if not a.sold then
                    ids[#ids + 1] = aid
                end
            end
            if #ids > 0 then
                M.unlist(ids[rnd(1, #ids)])
            end
            local tid = 40000 + rnd(1, 15)
            for _, tier in ipairs(M.server.tiers[tid] or {}) do
                tier.qty = math.max(0, tier.qty - rnd(0, 50))
            end
        elseif r < 0.019 then -- another addon searches or browses
            if rnd(1, 2) == 1 then
                C_AuctionHouse.SendSearchQuery(M.key(30000 + rnd(1, 80)), {}, true)
            else
                C_AuctionHouse.SendBrowseQuery({ searchString = "", filters = {}, sorts = {}, itemClassFilters = {} })
            end
        elseif r < 0.0205 then
            M.cfg.autoUpdate = rnd(1, 2) == 1
            M.cfg.purchaseEvent = rnd(1, 3) ~= 1
            M.cfg.moneyFirst = rnd(1, 2) == 1
            M.cfg.dbErrorBeforeSuccess = rnd(1, 5) == 1
        elseif r < 0.0215 then
            ns.S.minProfit = ({ 1, 20, 100, 500 })[rnd(1, 4)]
            ns.S.ignoreUnique = rnd(1, 2) == 1
            ns.S.grays = rnd(1, 2) == 1
            ns.S.commodities = rnd(1, 4) ~= 1
            ns.S.maxPrice = rnd(1, 3) == 1 and rnd(500, 5000) or 0
            ns.Scan.settingsChanged(true)
        elseif r < 0.0222 then
            if open then
                M.closeAH()
            else
                M.openAH()
            end
            open = not open
        elseif r < 0.03 then
            clicking = rnd(10, 80)
        elseif r < 0.033 then -- the pointer moves onto the deals, the Buy button, or away
            M.mouseOver = ({ VendorFlipFrame.listArea, VendorFlipBuyButton, false })[rnd(1, 3)] or nil
        elseif r < 0.0345 and open then -- a search
            M.type(VendorFlipFrame.search, ({ "", "gear 1", "goods", "zz", "GEAR" })[rnd(1, 5)])
        end
        if open and clicking > 0 then
            clicking = clicking - 1
            if rnd(1, 3) == 1 then
                local k = rnd(1, 8)
                if k == 1 then
                    M.hardware = true
                    VendorFlip_Buy()
                    M.hardware = false
                elseif k <= 3 then -- double-click a deal in the list
                    ns.UI.refresh()
                    local row = VendorFlipFrame.rows[rnd(1, 8)]
                    if row:IsShown() then
                        row:DoubleClick("LeftButton", rnd() * 0.4)
                    end
                else
                    click()
                end
            end
        end
        if open and step % 50 == 0 then -- the Buy button is always the top of the list
            local t = GetTime()
            local d = ns.Scan.target(t)
            local top = ns.Scan.sortedDeals(t)[1]
            check((d == nil) == (top == nil or top.why ~= nil), "target and list agree on nothing")
            check(d == nil or top.d == d, ("seed %d: Buy shows %s, list top %s"):format(seed, tostring(d and d.name), tostring(top and top.d.name)))
        end
        M.step(0.05)
        check(M.money >= 0, "money below zero")
    end
    -- invariants
    for _, a in ipairs(M.accepted or {}) do
        local vendor = M.items[a.id].sell
        check(a.qty * vendor - a.total >= (a.minProfit or 1) or a.qty * vendor - a.total >= 1, ("seed %d: bought %s x%d for %d, merchant pays %d"):format(seed, M.items[a.id].name, a.qty, a.total, a.qty * vendor))
        check(a.total <= a.qty * vendor, "never above vendor")
    end
    check(M.purchases.silentDropped == 0, ("seed %d: %d purchases sent blind"):format(seed, M.purchases.silentDropped))
    check(M.purchases.dropped == 0, ("seed %d: %d purchases sent into a busy line"):format(seed, M.purchases.dropped))
    return #(M.accepted or {})
end

for seed = 1, 40 do
    add("fuzz seed " .. seed, function()
        local n = fuzz(seed)
        M.chat[#M.chat + 1] = "accepted " .. n
    end)
end

add("click order: Buy always takes the most profitable deal, even when a lesser one is ready", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000) -- belt +15s (best)
    M.listItem(1005, 500) -- mace +10s
    M.listItem(1005, 500)
    M.openAH()
    M.run(25)
    local d, _, ready = ns.Scan.target(GetTime())
    check(d.id == 1001 and ready, "settled: the best is ready and on the button")
    -- the mace becomes the last search (as a candidate check can); paused, so nothing re-arms the belt
    ns.state.paused = true
    ns.Scan.search(ns.state.deals["1005:0:0:0"], "arm", GetTime())
    M.run(0.5)
    check(ns.Scan.buyable(ns.state.deals["1005:0:0:0"], GetTime()), "the mace is ready")
    d, _, ready = ns.Scan.target(GetTime())
    check(d.id == 1001 and not ready, "the belt stays on the button, getting ready")
    ns.UI.refresh()
    check(VendorFlipBuyButton.hint:GetText() == "getting ready", tostring(VendorFlipBuyButton.hint:GetText()))
    check(VendorFlipFrame.rows[1].entry.d.id == 1001, "top row = the button's deal")
    spam(30, 0.15, function()
        return M.purchases.bought >= 3
    end)
    check(M.boughtItems[1].id == 1001, "belt first")
    check(M.purchases.bought == 3, "then both maces: " .. M.purchases.bought)
    noDrops()
end)

add("equal profit: the deal ready now goes first, then the cheaper one; a lesser ready deal never does", function()
    -- the case of the screenshot: Murphstar and Ridge Cleaver +8c, Mercenary Blade +5c and ready
    M.addItem(3001, { name = "Murphstar", quality = 2, stack = 1, sell = 9892, class = 2 })
    M.addItem(3002, { name = "Ridge Cleaver", quality = 2, stack = 1, sell = 2755, class = 2 })
    M.addItem(3003, { name = "Mercenary Blade", quality = 2, stack = 1, sell = 8165, class = 2 })
    filler(40)
    M.money = 1000000
    ns.S.minProfit = 5
    M.listItem(3001, 9884) -- +8c for 98s 84c
    M.listItem(3002, 2747) -- +8c for 27s 47c
    M.listItem(3003, 8160) -- +5c
    M.openAH()
    M.run(25)
    ns.UI.refresh()
    local d, p, ready = ns.Scan.target(GetTime())
    check(d.id == 3002 and ready and p.profit == 8, "the cheaper +8c deal, ready: " .. tostring(d and d.name))
    check(VendorFlipFrame.rows[1].entry.d == d and VendorFlipFrame.rows[2].entry.d.id == 3001, "list in the same order")
    check(VendorFlipFrame.rows[3].entry.d.id == 3003, "the +5c blade last")
    -- another addon searches the blade: it is ready now, the +8c deals are not
    C_AuctionHouse.SendSearchQuery(M.key(3003), {}, true)
    M.run(0.5)
    check(ns.Scan.buyable(ns.state.deals["3003:0:0:0"], GetTime()), "blade ready")
    d, p, ready = ns.Scan.target(GetTime())
    check(d.id == 3002 and not ready, "a +8c deal stays on the button: " .. tostring(d and d.name))
    -- the Murphstar gets searched: equal profit, ready now, so it goes first (no search to wait for)
    ns.Scan.search(ns.state.deals["3001:0:0:0"], "arm", GetTime())
    M.run(0.3)
    d, p, ready = ns.Scan.target(GetTime())
    check(d.id == 3001 and ready, "the ready +8c deal goes first")
    ns.UI.refresh()
    check(VendorFlipFrame.rows[1].entry.d.id == 3001, "and tops the list")
    spam(40, 0.15, function()
        return M.purchases.bought >= 3
    end)
    check(M.boughtItems[1].id == 3001 and M.boughtItems[2].id == 3002 and M.boughtItems[3].id == 3003, "+8c, +8c, then +5c")
    noDrops()
end)

add("click order: a ready stack does not jump ahead of the best item", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000) -- belt +15s (best)
    M.listCommodity(2589, 9, 10) -- linen 10 x 4c = +40c, always ready
    M.openAH()
    M.run(25)
    -- the belt loses its search (another addon searched something)
    C_AuctionHouse.SendSearchQuery(M.key(1005), {}, true)
    local d, _, ready = ns.Scan.target(GetTime())
    check(d.id == 1001 and not ready, "the best stays on the button, getting ready")
    click()
    check(M.purchases.sent == 0, "the click did not buy the linen")
    spam(30, 0.15, function()
        return M.purchases.bought >= 11
    end)
    check(M.boughtItems[1].id == 1001, "belt first")
    check(M.purchases.bought == 11, "then the linen: " .. M.purchases.bought)
    noDrops()
end)

local function rowOf(id)
    for _, r in ipairs(VendorFlipFrame.rows) do
        if r.entry and not r.entry.gone and r.entry.d.id == id then
            return r
        end
    end
end

add("double-click buys that deal outright; the Buy button keeps the best", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.cfg.latency = 0.1
    M.listItem(1001, 3000) -- belt +15s (best)
    M.listItem(1005, 500) -- mace +10s
    M.listItem(1005, 500)
    M.listCommodity(2589, 9, 10) -- linen 10 x 4c
    M.openAH()
    M.run(25)
    ns.UI.refresh()
    local rows = VendorFlipFrame.rows
    check(rows[1].entry.d.id == 1001 and rows[2].entry.d.id == 1005 and rows[3].entry.d.id == 2589, "list order")
    M.mouseOver = VendorFlipFrame.listArea -- the pointer goes to the list
    M.run(0.5)
    -- a stack is always ready: the double-click buys it
    rows[3]:DoubleClick("LeftButton", 0.25)
    check(settle(), "answered")
    check(M.purchases.bought == 10 and M.boughtItems == nil, "linen bought by the double-click")
    ns.UI.refresh()
    check(ns.UI.current.id == 1001, "the Buy button still shows the belt")
    -- gear needs its search: the first press sends it, the second press buys
    M.run(0.5)
    ns.UI.refresh()
    local mace = rowOf(1005)
    mace:MouseDown("LeftButton")
    M.run(0.05)
    ns.UI.refresh()
    check(mace.want:IsShown(), "the row is marked while it gets ready")
    check(ns.UI.current.id == 1001, "the Buy button keeps the belt")
    check(rawget(ns.state, "picked") == nil, "no pick")
    M.run(0.2)
    mace:Click("LeftButton")
    mace:MouseDown("LeftButton")
    M.hardware = true -- the second press of the double-click
    mace._scripts.OnDoubleClick(mace, "LeftButton")
    M.hardware = false
    check(settle(), "answered")
    check(M.boughtItems[1].id == 1005, "mace bought by one double-click")
    -- back to Buy: the best deal, not the mace's second auction
    M.mouseOver = VendorFlipBuyButton
    spam(30, 0.15, function()
        return #M.boughtItems >= 3
    end)
    check(M.boughtItems[2].id == 1001 and M.boughtItems[3].id == 1005, "Buy took the belt, then the last mace")
    noDrops()
end)

add("double-click, slow answer: the row turns gold and the next double-click buys it", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1005, 500)
    M.openAH()
    M.run(25)
    M.cfg.latency = 0.6
    M.mouseOver = VendorFlipFrame.listArea
    M.run(1)
    ns.UI.refresh()
    local mace = rowOf(1005)
    mace:DoubleClick("LeftButton", 0.2)
    check(M.purchases.sent == 0, "not ready at the second press: nothing sent")
    check(VendorFlipFrame.say:GetText():find("double%-click it again"), VendorFlipFrame.say:GetText())
    M.run(1)
    ns.UI.refresh()
    check(ns.Scan.buyable(ns.state.deals["1005:0:0:0"], GetTime()), "ready now")
    check(mace.want:IsShown(), "row marked")
    check(ns.UI.current.id == 1001, "Buy still on the belt")
    M.run(2) -- kept ready for the double-click (the scan waits)
    check(ns.Scan.buyable(ns.state.deals["1005:0:0:0"], GetTime()), "still ready")
    mace:DoubleClick("LeftButton", 0.2)
    check(settle(), "answered")
    check(M.boughtItems[1].id == 1005, "bought")
    noDrops()
end)

add("double-click: the purchase never goes out blind or into a busy line", function()
    stdItems()
    filler(200)
    M.cfg.pageSize = 20
    M.money = 100000
    for i = 1, 4 do
        M.listItem(1001, 3000 + i)
        M.listItem(1005, 500 + i)
    end
    M.openAH()
    M.run(3) -- still scanning: requests under way
    ns.UI.refresh()
    for _ = 1, 40 do
        ns.UI.refresh()
        local r = VendorFlipFrame.rows[math.random(1, 2)]
        if r:IsShown() then
            r:DoubleClick("LeftButton", 0.05 + math.random() * 0.3)
        end
        M.run(0.3)
    end
    check(M.purchases.bought >= 1, "bought some: " .. M.purchases.bought)
    noDrops()
end)

add("pointer on the deals: the line stays free for a double-click, 10 s at most", function()
    M.cfg.pageSize = 20
    stdItems()
    filler(300)
    M.money = 100000
    M.listItem(1001, 3000)
    M.openAH()
    M.run(4) -- scanning
    M.mouseOver = VendorFlipFrame.listArea
    M.run(1) -- the request under way finishes
    local function sent()
        return M.browsesSent + M.moreSent + M.searchesSent
    end
    local n = sent()
    M.run(7)
    check(sent() == n, "nothing sent while aiming")
    M.run(4) -- 12 s on the list
    check(sent() > n, "the scan goes on after 10 s")
    M.mouseOver = nil
end)

add("rows hold still under the pointer: gone rows stay, new deals wait", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1005, 500)
    M.openAH()
    M.run(25)
    ns.UI.refresh()
    M.mouseOver = VendorFlipFrame.listArea
    ns.UI.refresh()
    local rows = VendorFlipFrame.rows
    check(rows[1].entry.d.id == 1001, "belt first")
    rows[1]:Click("RightButton") -- ignore the belt
    ns.UI.refresh()
    check(rows[1].entry.gone and rows[2].entry.d.id == 1005, "belt row stays, as gone; mace stays second")
    rows[1]:Click("RightButton") -- a second right-click on the gone row does nothing
    check(not ns.db.ignored[1005], "mace not ignored by accident")
    rows[1]:DoubleClick("LeftButton")
    check(M.purchases.sent == 0, "double-click on a gone row buys nothing")
    M.listItem(1001, 2000) -- not shown while the pointer is there (and it's ignored anyway)
    M.mouseOver = nil
    ns.UI.refresh()
    check(rows[1].entry.d.id == 1005 and not rows[2]:IsShown(), "pointer gone: the list settles")
end)

add("search box: the list shows only matching deals; Buy still takes the best overall", function()
    M.addItem(3001, { name = "Murphstar", quality = 2, stack = 1, sell = 9892, class = 2 })
    stdItems()
    filler(40)
    M.money = 1000000
    M.listItem(3001, 9000, { suffix = 1 }) -- Murphstar of Suffix1: +892
    M.listItem(3001, 9100, { suffix = 2 }) -- Murphstar of Suffix2: +792
    M.listItem(1001, 3000) -- belt +1500 (best)
    M.listItem(1005, 500) -- mace +1000
    M.openAH()
    M.run(30)
    ns.UI.refresh()
    local f = VendorFlipFrame
    check(f.more:GetText() == "(4)", f.more:GetText())
    M.type(f.search, "murph")
    local rows = f.rows
    check(rows[1].entry.d.id == 3001 and rows[2].entry.d.id == 3001 and not rows[3]:IsShown(), "only the two Murphstars")
    check(f.more:GetText() == "(2/4)", f.more:GetText())
    check(ns.UI.current.id == 1001 and VendorFlipBuyButton.title:GetText():find("Ritual Belt"), "Buy still on the belt")
    M.type(f.search, "  MURPH   suffix2 ")
    check(rows[1].entry.d.searchName:find("suffix2") and not rows[2]:IsShown(), "every word must match, any case")
    -- buy the filtered one by double-click
    M.mouseOver = f.listArea
    M.run(0.5)
    rows[1]:DoubleClick("LeftButton", 0.4)
    check(settle(), "answered")
    check(M.boughtItems and M.boughtItems[1].id == 3001, "Murphstar bought from the search")
    M.mouseOver = nil
    M.run(1)
    ns.UI.refresh()
    M.type(f.search, "zzz")
    check(f.empty:IsShown() and f.empty:GetText():find('No deals match "zzz"'), f.empty:GetText())
    check(f.more:GetText() == "(0/3)", f.more:GetText())
    -- clicking Buy hands the keys back to the game
    f.search:SetFocus()
    spam(20, 0.15, function()
        return #M.boughtItems >= 2
    end)
    check(not f.search:HasFocus(), "search box lost the focus on Buy")
    check(M.boughtItems[2].id == 1001, "Buy bought the belt while the search showed nothing")
    -- clear button (the template's: SetText "")
    f.search:SetText("")
    check(#ns.UI.terms == 0 and f.more:GetText() == "(2)", "cleared: " .. f.more:GetText())
    M.type(f.search, "belt")
    M.closeAH()
    check(f.search:GetText() == "" and #ns.UI.terms == 0, "cleared when the AH closes")
end)

add("scrollbar: shown past 8 deals, follows the wheel, dragging it scrolls", function()
    for i = 1, 20 do
        M.addItem(3100 + i, { name = ("Blade %02d"):format(i), quality = 2, stack = 1, sell = 2000, class = 2 })
        M.listItem(3100 + i, 1000 + i * 10) -- profit falls with i
    end
    filler(20)
    M.money = 1000000
    M.openAH()
    M.run(40)
    ns.UI.refresh()
    local sb, rows = VendorFlipDealsScrollBar, VendorFlipFrame.rows
    check(dealCount() == 20, "20 deals: " .. dealCount())
    local lo, hi = sb:GetMinMaxValues()
    check(sb:IsShown() and lo == 0 and hi == 12, "range 0-12: " .. tostring(hi))
    check(sb.thumb:GetHeight() == math.floor(144 * 8 / 20 + 0.5), "thumb height " .. sb.thumb:GetHeight())
    check(rows[1].entry.d.id == 3101 and VendorFlipFrame.more:GetText() == "(20)", "top deal, count")
    rows[1]._scripts.OnMouseWheel(rows[1], -1)
    check(ns.UI.offset == 1 and sb:GetValue() == 1 and rows[1].entry.d.id == 3102, "wheel down one")
    M.mouseOver = sb -- on the scrollbar: the rows hold still
    sb:Drag(5)
    check(ns.UI.offset == 5 and rows[1].entry.d.id == 3106, "dragged to 5: " .. ns.UI.offset)
    sb._scripts.OnMouseWheel(sb, 1)
    check(ns.UI.offset == 4 and sb:GetValue() == 4, "wheel on the scrollbar")
    sb:Drag(12)
    check(rows[8].entry.d.id == 3120, "the end")
    M.mouseOver = nil
    for i = 1, 15 do
        ns.ignore(3100 + i, "x")
    end
    ns.UI.refresh()
    check(not sb:IsShown() and ns.UI.offset == 0 and rows[1].entry.d.id == 3116, "5 deals: no scrollbar")
end)

add("Buy button icon: the item's tooltip on the icon only; clicks still buy", function()
    stdItems()
    filler(20)
    M.money = 100000
    M.listItem(1001, 3000)
    M.listItem(1005, 500)
    M.openAH()
    check(waitTarget(30), "ready")
    ns.UI.refresh()
    local b = VendorFlipBuyButton
    M.mouseOver = b
    b._scripts.OnEnter(b)
    M.run(0.2)
    check(not GameTooltip:IsShown(), "no tooltip on the rest of the button")
    M.mouseOver = b.iconArea
    M.run(0.1)
    check(GameTooltip:IsShown() and GameTooltip:GetOwner() == b, "tooltip on the icon")
    check(GameTooltip._link and GameTooltip._link:find("Ritual Belt"), "the belt's: " .. tostring(GameTooltip._link))
    local builds = M.tooltipBuilds
    M.run(1)
    check(M.tooltipBuilds == builds, "built once, not every frame")
    check(b.iconArea._scripts.OnClick == nil and b.iconArea._scripts.OnMouseDown == nil, "the icon area takes no clicks")
    b:Click("LeftButton") -- the click goes to the button
    check(settle(), "answered")
    check(M.boughtItems[1].id == 1001, "the click bought the belt")
    check(waitTarget(10), "mace ready")
    M.run(0.6)
    check(GameTooltip:IsShown() and GameTooltip._link:find("Heavy Mace"), "the tooltip follows the button: " .. tostring(GameTooltip._link))
    M.mouseOver = b
    M.run(0.1)
    check(not GameTooltip:IsShown(), "hidden off the icon")
    M.mouseOver = b.iconArea
    M.run(0.1)
    check(GameTooltip:IsShown(), "back on the icon")
    M.mouseOver = nil
    b._scripts.OnLeave(b)
    check(not GameTooltip:IsShown() and b._scripts.OnUpdate == nil, "gone, and no check once the pointer left")
    noDrops()
end)

add("pointer resting on the list: the Buy key still buys; a single click on a row lets go after 5 s", function()
    stdItems()
    filler(40)
    M.money = 100000
    M.listItem(1001, 3000) -- belt (best)
    M.listItem(1001, 3000)
    M.listItem(1005, 500) -- mace
    M.openAH()
    check(waitTarget(30), "ready")
    ns.UI.refresh()
    M.mouseOver = VendorFlipFrame.listArea
    -- a single click on the mace row: it gets ready, the belt is not re-armed meanwhile
    local mace = rowOf(1005)
    mace:MouseDown("LeftButton")
    mace:Click("LeftButton")
    M.run(1)
    check(ns.Scan.buyable(ns.state.deals["1005:0:0:0"], GetTime()), "mace ready for its double-click")
    local d, _, ready = ns.Scan.target(GetTime())
    check(d.id == 1001 and not ready, "Buy shows the belt, getting ready")
    M.mouseOver = nil
    M.run(5)
    d, _, ready = ns.Scan.target(GetTime())
    check(d.id == 1001 and ready, "after 5 s the belt is ready again")
    -- the Buy key with the pointer on the list
    M.mouseOver = VendorFlipFrame.listArea
    for _ = 1, 20 do
        M.hardware = true
        VendorFlip_Buy()
        M.hardware = false
        M.run(0.15)
        if M.purchases.bought >= 2 then
            break
        end
    end
    check(M.purchases.bought == 2 and M.boughtItems[1].id == 1001 and M.boughtItems[2].id == 1001, "both belts by key")
    noDrops()
end)

add("search while the rows hold still: the list follows the search", function()
    M.addItem(3001, { name = "Murphstar", quality = 2, stack = 1, sell = 9892, class = 2 })
    stdItems()
    filler(40)
    M.money = 1000000
    M.listItem(3001, 9000)
    M.listItem(1001, 3000)
    M.openAH()
    M.run(25)
    ns.UI.refresh()
    M.mouseOver = VendorFlipFrame.listArea
    ns.UI.refresh()
    M.type(VendorFlipFrame.search, "murph")
    local rows = VendorFlipFrame.rows
    check(rows[1].entry.d.id == 3001 and not rows[2]:IsShown(), "filtered even while hovering")
    M.type(VendorFlipFrame.search, "")
    check(rows[1].entry.d.id == 1001 and rows[2].entry.d.id == 3001, "whole list again")
end)
