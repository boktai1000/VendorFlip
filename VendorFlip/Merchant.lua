-- Merchant: learns what merchants really pay, so a flip is never judged on a wrong price.
--  * The buyback list shows what a merchant paid for each item you sold. Of 115 items checked by
--    ForeverFlip's author on Forever, 113 paid exactly the item data's Sell Price; the other two
--    were worn gear (wear lowers the price, so gear is not learned). A different price is kept and
--    used from then on.
--  * Some items have a Sell Price in the item data but merchants won't buy them (rogue poisons,
--    Blinding Powder; the known ones are built in, Core.lua). The game has no way to tell before a
--    sale, so a new one is learned when you try to sell it: from "The merchant doesn't want that
--    item", or when the stack is still in your bags after two tries a second or more apart (the
--    server may refuse without a word). VendorFlip never buys such an item again.
local ADDON, ns = ...

local M = {}
ns.Merchant = M

M.CHECK_AFTER = 2 -- s after a sale click: is the stack still there?
M.STRIKES = 2 -- tries (a second or more apart) a merchant has to ignore before it counts as refused

local EVENTS = { "MERCHANT_UPDATE", "UI_ERROR_MESSAGE" }
local strikes = {} -- itemID -> { n, last }: sale tries the merchant ignored (this merchant visit)

local function slotInfo(bag, slot)
    if not (C_Container and C_Container.GetContainerItemInfo) then
        return nil
    end
    local ok, info = pcall(C_Container.GetContainerItemInfo, bag, slot)
    if ok and type(info) == "table" and not ns.secret(info.itemID) then
        return info
    end
end

local function refused(id)
    if ns.refuse(id) then
        local c = ns.info(id)
        local name = c and c.link or ns.MERCHANT_REFUSES[id] or ("item " .. id)
        ns.print(name .. ": merchants won't buy it, so VendorFlip won't buy it either (see Ignored items).")
    end
end

-- Worth learning: an item the item data says a merchant pays for (else VendorFlip never buys it
-- anyway), and not a bag (a bag with items in it can't be sold, which is no refusal).
local function learnable(id)
    local c = ns.info(id)
    return c ~= nil and (c.sell or 0) > 0 and c.classID ~= 1
end

local function onUse(bag, slot)
    if not M.open or not ns.db then
        return
    end
    local info = slotInfo(bag, slot)
    local id = info and info.itemID
    if type(id) ~= "number" then
        return
    end
    M.lastUse = { id = id, at = GetTime() }
    if not learnable(id) then
        return
    end
    if info.hasNoValue then
        return refused(id) -- the game itself says it has no value
    end
    local count = info.stackCount
    local at = GetTime()
    C_Timer.After(M.CHECK_AFTER, function()
        if not M.open then
            return
        end
        local now = slotInfo(bag, slot)
        if not now or now.itemID ~= id or now.stackCount ~= count or now.isLocked then
            strikes[id] = nil -- sold (or moved): the merchant took it
            return
        end
        local s = strikes[id] or { n = 0, last = -100 }
        if at - s.last >= 1 then
            s.n, s.last = s.n + 1, at
        end
        strikes[id] = s
        if s.n >= M.STRIKES then
            strikes[id] = nil
            refused(id)
        end
    end)
end

function M.install()
    if C_Container and type(C_Container.UseContainerItem) == "function" and hooksecurefunc then
        hooksecurefunc(C_Container, "UseContainerItem", function(bag, slot)
            local ok, err = pcall(onUse, bag, slot)
            if not ok then
                ns.report(err)
            end
        end)
    end
end

function M.learn()
    if not ns.db or not GetNumBuybackItems or not GetBuybackItemLink or not GetBuybackItemInfo then
        return
    end
    for i = 1, (GetNumBuybackItems() or 0) do
        local link = GetBuybackItemLink(i)
        local id = type(link) == "string" and tonumber(link:match("item:(%d+)"))
        local _, _, price, quantity = GetBuybackItemInfo(i)
        if id and type(price) == "number" and type(quantity) == "number" and quantity > 0 then
            local c = ns.info(id)
            if c and c.classID ~= 2 and c.classID ~= 4 then
                local each = math.floor(price / quantity)
                if each ~= c.sell then
                    ns.db.vendorFix[id] = each
                else
                    ns.db.vendorFix[id] = nil
                end
            end
        end
    end
end

ns.on("MERCHANT_SHOW", function()
    M.open = true
    strikes = {}
    ns.listen(EVENTS)
    M.learn()
end)

ns.on("MERCHANT_CLOSED", function()
    M.open = false
    M.lastUse = nil
    strikes = {}
    ns.unlisten(EVENTS)
end)

ns.on("MERCHANT_UPDATE", function()
    M.learn()
end)

ns.on("UI_ERROR_MESSAGE", function(_, message)
    if not M.open or ns.secret(message) or type(message) ~= "string" then
        return
    end
    if message ~= ERR_VENDOR_NOT_INTERESTED and message ~= ERR_VENDOR_DOESNT_BUY then
        return
    end
    local u = M.lastUse
    if not u or GetTime() - u.at > 2 or not ns.db then
        return
    end
    M.lastUse = nil
    if learnable(u.id) then
        refused(u.id)
    end
end)
