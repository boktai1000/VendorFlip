-- Buy: one click (or key press) = one purchase of the most profitable deal; a double-click in the
-- list = one purchase of that row's deal.
--  * Items: PlaceBid(auctionID, buyout) buys one auction. The price is the auction's fixed buyout,
--    so it is exactly what the list showed.
--  * Stackable goods: the click asks for a price quote for every profitable unit; the quote is
--    confirmed on its own only if it still earns at least the minimum profit (auxForever confirms
--    the same way on Forever: the confirm needs no click), else it is cancelled.
-- A purchase is booked when the game says so, or when its price leaves your money (on Forever the
-- purchase event does not always come).
local ADDON, ns = ...
local AH = C_AuctionHouse

local Buy = {}
ns.Buy = Buy

Buy.ITEM_WAIT = 4 -- s for an item purchase's answer
Buy.QUOTE_WAIT = 5 -- s for a price quote
Buy.CONFIRM_WAIT = 6 -- s for a confirmed purchase's answer
Buy.ERROR_GRACE = 2 -- s an error waits: "Internal auction error" can come right before a purchase that went through
Buy.DROP_WINDOW = 3 -- s after sending: a "message dropped" is ours
Buy.LATE_WATCH = 30 -- s a purchase with no answer is still watched for its money

local op -- the purchase under way
local late -- { o, money, untilAt }: a purchase with no answer, still watched

function Buy.busy()
    return op ~= nil
end

function Buy.current()
    return op
end

local function book(o, qty, cost)
    local value = o.vendor * qty
    for _, t in ipairs({ ns.session, ns.db.stats }) do
        t.bought = t.bought + qty
        t.spent = t.spent + cost
        t.value = t.value + value
    end
    return value
end

local function finish(ok, why)
    local o = op
    op = nil
    if not o then
        return
    end
    if o.kind == "item" then
        local tr = ns.state.tried[o.auctionID]
        if tr then
            tr.result, tr.at = ok and "bought" or (why or "error"), GetTime()
            if why == "dropped" then
                tr.n = tr.n - 1 -- it never reached the server
            end
        end
    end
    local w = ns.state.rowWant
    if ok and w and w.key == o.key then
        ns.state.rowWant = nil -- bought from the list: done (its next press asks again)
    end
    if ok then
        book(o, o.qty, o.cost)
        ns.UI.say("bought", o)
    else
        ns.UI.say(why or "error", o)
    end
    ns.Scan.afterPurchase(o, ok, why)
    ns.UI.dirty()
end

-- The first press of a double-click on a deal in the list: the deal is made ready now (gear needs
-- its search first), so that the second press can buy it.
function Buy.prepareRow(key)
    local st = ns.state
    if not st.open or not ns.db then
        return
    end
    local t = GetTime()
    st.lastPressAt = t
    local d = st.deals[key]
    if d and ns.Scan.plan(d, GetMoney()) then
        ns.Scan.wantRow(key, t)
    end
end

-- The click. `source`: "click" or "key" buy the Buy button's deal, always the most profitable one;
-- "row" (a double-click in the list) buys that row's deal `key` and leaves the Buy button alone.
-- All are hardware events, which buying needs.
function Buy.press(source, key)
    local st = ns.state
    local Scan = ns.Scan
    local t = GetTime()
    st.lastPressAt = t
    if not key then
        st.lastBuyAt = t
        st.rowWant = nil -- Buy: back to the best deal
    end
    if not st.open or not ns.db then
        return
    end
    local d, plan, ready
    if key then
        d = st.deals[key]
        if not d then
            return ns.UI.say("gone")
        end
        plan = Scan.plan(d, GetMoney())
        if not plan then
            return ns.UI.say("money", d)
        end
        ready = Scan.buyable(d, t)
        if op or not ready then
            Scan.wantRow(key, t) -- made (or kept) ready: the next double-click buys it
        end
        if op then
            return ns.UI.say("busy", op)
        end
        if not ready then
            return ns.UI.say("rowArming", d)
        end
    else
        if op then
            return ns.UI.say("busy", op)
        end
        d, plan, ready = Scan.target(t)
        if not d then
            ns.UI.say(Scan.anyDeal() and "money" or "none")
            return
        end
        if not ready then
            ns.UI.dirty()
            return ns.UI.say("arming", d)
        end
    end
    -- A purchase sent while another request waits for its answer is often thrown away.
    if st.req or not ns.throttleReady(t) then
        if key then
            Scan.wantRow(key, t)
        end
        return ns.UI.say(key and "rowWait" or "wait", d)
    end
    late = nil -- a new purchase ends the watch of an unanswered one
    local vendor = plan.value / plan.qty
    if d.kind == "commodity" then
        op = {
            kind = "commodity",
            state = "quote",
            key = d.key,
            id = d.id,
            qty = plan.qty,
            cost = plan.cost,
            value = plan.value,
            vendor = vendor,
            name = d.name,
            link = d.link,
            money = GetMoney(),
            at = t,
        }
        local ok, err = pcall(AH.StartCommoditiesPurchase, d.id, plan.qty)
        if not ok then
            op = nil
            ns.report(err)
            return ns.UI.say("error", d)
        end
    else
        op = {
            kind = "item",
            key = d.key,
            id = d.id,
            auctionID = plan.auctionID,
            qty = 1,
            cost = plan.cost,
            value = plan.value,
            vendor = vendor,
            name = d.name,
            link = d.link,
            money = GetMoney(),
            at = t,
        }
        local tr = st.tried[plan.auctionID] or { n = 0 }
        tr.n, tr.at, tr.result = tr.n + 1, t, "pending"
        st.tried[plan.auctionID] = tr
        local ok, err = pcall(AH.PlaceBid, plan.auctionID, plan.cost)
        if not ok then
            tr.result, tr.n = "dropped", tr.n - 1
            op = nil
            ns.report(err)
            return ns.UI.say("error", d)
        end
    end
    ns.UI.dirty()
end

-- COMMODITY_PRICE_UPDATED: confirm only a quote that still pays.
function Buy.onQuote(_, total)
    if not op or op.kind ~= "commodity" or op.state ~= "quote" then
        return
    end
    local S = ns.S
    total = tonumber(total)
    local money = GetMoney()
    if
        total
        and total > 0
        and op.value - total >= S.minProfit
        and total <= money
        and (S.maxPrice <= 0 or total <= S.maxPrice)
    then
        op.state, op.cost, op.confirmAt, op.money = "confirm", total, GetTime(), money
        local ok, err = pcall(AH.ConfirmCommoditiesPurchase, op.id, op.qty)
        if not ok then
            pcall(AH.CancelCommoditiesPurchase)
            ns.report(err)
            finish(false, "error")
        end
    else
        pcall(AH.CancelCommoditiesPurchase)
        finish(false, "price")
    end
end

function Buy.tick(t)
    if late and t > late.untilAt then
        late = nil
    end
    if not op then
        return
    end
    if op.errorAt and t - op.errorAt >= Buy.ERROR_GRACE then
        if op.kind == "commodity" and op.state == "quote" then
            pcall(AH.CancelCommoditiesPurchase)
        end
        return finish(false, "error")
    end
    if op.kind == "item" then
        if t - op.at >= Buy.ITEM_WAIT then
            late = { o = op, money = op.money, untilAt = t + Buy.LATE_WATCH }
            return finish(false, "noanswer")
        end
    elseif op.state == "quote" then
        if t - op.at >= Buy.QUOTE_WAIT then
            pcall(AH.CancelCommoditiesPurchase)
            return finish(false, "noquote")
        end
    elseif t - op.confirmAt >= Buy.CONFIRM_WAIT then
        late = { o = op, money = op.money, untilAt = t + Buy.LATE_WATCH }
        return finish(false, "noanswer")
    end
end

-- The auction house closed.
function Buy.closed()
    if op and op.kind == "commodity" and op.state == "quote" then
        pcall(AH.CancelCommoditiesPurchase)
    end
    local tr = op and op.auctionID and ns.state.tried[op.auctionID]
    if tr and tr.result == "pending" then
        tr.result = "noanswer" -- if it is still listed later, it may be tried once more
    end
    op, late = nil, nil
end

ns.on("PLAYER_MONEY", function()
    local m = GetMoney()
    if op then
        local spent = op.money - m
        if spent >= op.cost and (op.kind == "item" or op.state == "confirm") then
            finish(true)
        end
        return
    end
    -- An unanswered purchase whose price left the money after all.
    if late and late.money - m == late.o.cost then
        local o = late.o
        late = nil
        local tr = o.auctionID and ns.state.tried[o.auctionID]
        if tr then
            tr.result = "bought"
        end
        book(o, o.qty, o.cost)
        ns.UI.say("boughtLate", o)
        ns.UI.dirty()
    end
end)

ns.on("AUCTION_HOUSE_PURCHASE_COMPLETED", function(auctionID)
    if op and op.kind == "item" and (auctionID == nil or auctionID == op.auctionID) then
        finish(true)
    end
end)

ns.on("ITEM_PURCHASED", function(itemID)
    if op and op.kind == "item" and itemID == op.id then
        finish(true)
    end
end)

ns.on("COMMODITY_PRICE_UPDATED", function(unit, total)
    Buy.onQuote(unit, total)
end)

ns.on("COMMODITY_PRICE_UNAVAILABLE", function()
    if op and op.kind == "commodity" and op.state == "quote" then
        pcall(AH.CancelCommoditiesPurchase)
        finish(false, "gone")
    end
end)

ns.on("COMMODITY_PURCHASE_SUCCEEDED", function()
    if op and op.kind == "commodity" and op.state == "confirm" then
        finish(true)
    end
end)

ns.on("COMMODITY_PURCHASED", function(itemID)
    if op and op.kind == "commodity" and op.state == "confirm" and itemID == op.id then
        finish(true)
    end
end)

ns.on("COMMODITY_PURCHASE_FAILED", function()
    if op and op.kind == "commodity" and op.state == "confirm" then
        finish(false, "error")
    end
end)

ns.on("AUCTION_HOUSE_SHOW_ERROR", function(err)
    if not op then
        return
    end
    local E = Enum and Enum.AuctionHouseError
    if E and err == E.NotEnoughMoney then
        if op.kind == "commodity" and op.state == "quote" then
            pcall(AH.CancelCommoditiesPurchase)
        end
        return finish(false, "money")
    end
    op.errorAt = op.errorAt or GetTime()
end)

ns.on("AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED", function()
    if op and GetTime() - (op.confirmAt or op.at) <= Buy.DROP_WINDOW then
        if op.kind == "commodity" then
            pcall(AH.CancelCommoditiesPurchase)
        end
        finish(false, "dropped")
    end
end)
