local _, ns = ...

---------------------------------------------------------------------------
-- Trade ledger: what each player gave you and what you gave them, one
-- entry per finished trade (gold, items, the enchant you put on), plus the
-- recipe links you sent them. Conversations shows it in their chat.
--
-- Saved per character in chars[key].ledger = { [name] = { entries } }, each
-- entry { t = time, got = { gold, items = { "2x Name", ... } },
-- gave = { gold, items, enchant }, recipes = "Crusader, ..." }.
-- New optional data: no migration, not synced.
---------------------------------------------------------------------------
local MAX_PEOPLE = 120
local MAX_ENTRIES = 20
local KEEP_DAYS = 30   -- the Archive in Conversations keeps 30 days too
local SLOTS = 6                 -- slot 7 is "will not be traded"

local open, frozen, seen, full = false, nil, nil, nil   -- full: the last non-empty read
local accepted   -- the contents at the latest accept (kept even if the game resets the accepts as it completes)
local reads, last = 0, nil   -- for /poogey tradelog: what the last trade captured

local function Ledger(create)
    local c = ns.CurrentChar and ns.CurrentChar()
    if type(c) ~= "table" then return nil end
    if type(c.ledger) ~= "table" then
        if not create then return nil end
        c.ledger = {}
    end
    return c.ledger
end

local function Num(v) return tonumber(v) or 0 end

-- What's on the trade window right now.
local function Read()
    local s = { got = { gold = 0, items = {} }, gave = { gold = 0, items = {} } }
    local api = ns.API
    if api.TradeMoney then
        local t, p = api.TradeMoney()
        s.got.gold, s.gave.gold = Num(t), Num(p)
    end
    for slot = 1, SLOTS do
        if api.TradeTargetItem then
            local id, name, qty, link = api.TradeTargetItem(slot)
            if type(name) == "string" then
                s.got.items[#s.got.items + 1] = (Num(qty) > 1 and (qty .. "x ") or "") .. (type(link) == "string" and link or name)
            elseif id == "loading" and type(link) == "string" then
                s.got.items[#s.got.items + 1] = (Num(qty) > 1 and (qty .. "x ") or "") .. link
            elseif id == "loading" then
                s.got.items[#s.got.items + 1] = "an item"
            end
        end
        if api.TradePlayerItem then
            local _, name = api.TradePlayerItem(slot)
            if type(name) == "string" then
                local qty
                if GetTradePlayerItemInfo then
                    local ok, _, _, q = pcall(GetTradePlayerItemInfo, slot)
                    if ok and not api.IsSecret(q) then qty = tonumber(q) end
                end
                s.gave.items[#s.gave.items + 1] = ((qty or 1) > 1 and (qty .. "x ") or "") .. name
            end
        end
    end
    -- Their item in "will not be traded" (the one you enchant).
    if api.TradeTargetItem then
        local _, n7, _, l7 = api.TradeTargetItem(SLOTS + 1)
        local on = type(l7) == "string" and l7 or (type(n7) == "string" and n7) or nil
        if on then s.gave.on = on end
    end
    if ns.TradeGivenEnchant then
        local _, shown = ns.TradeGivenEnchant()
        if type(shown) == "string" and shown ~= "" then s.gave.enchant = shown end
    end
    s.name = ns.TradePartnerName and ns.TradePartnerName() or nil
    return s
end

local function Empty(s)
    return not s or (s.got.gold == 0 and s.gave.gold == 0 and #s.got.items == 0 and #s.gave.items == 0
        and not s.gave.enchant)
end

local function Note()
    if not open then return end
    local s = Read()
    reads = reads + 1
    seen = s   -- an emptied trade reads empty too
    if not Empty(s) and not frozen then full = s end   -- not while it empties out
end

local function Prune(led)
    local cutoff = time() - KEEP_DAYS * 86400
    local names = {}
    for name, list in pairs(led) do
        if type(name) ~= "string" or type(list) ~= "table" then
            led[name] = nil
        else
            for i = #list, 1, -1 do
                if type(list[i]) ~= "table" or Num(list[i].t) < cutoff then table.remove(list, i) end
            end
            while #list > MAX_ENTRIES do table.remove(list, 1) end
            if #list == 0 then led[name] = nil else names[#names + 1] = name end
        end
    end
    if #names > MAX_PEOPLE then
        local function Last(n) local l = led[n]; return Num(l[#l].t) end
        table.sort(names, function(a, b) return Last(a) > Last(b) end)
        for i = MAX_PEOPLE + 1, #names do led[names[i]] = nil end
    end
end

local function Add(name, entry)
    local led = Ledger(true)
    if not led or type(name) ~= "string" or name == "" then return end
    local list = type(led[name]) == "table" and led[name] or {}
    led[name] = list
    entry.t = time()
    list[#list + 1] = entry
    if ns.ChatsUnarchive and not (ns.TradeClosedRecently and ns.TradeClosedRecently(name)) then
        ns.ChatsUnarchive(name)   -- trading again: back from the Archive
    end
    Prune(led)
    if ns.ChatsRefresh then ns.ChatsRefresh() end
end

ns.On("TRADE_SHOW", function()
    open, frozen, seen, full, accepted = true, nil, nil, nil, nil
    reads = 0
    Note()
end)
for _, ev in ipairs({ "TRADE_MONEY_CHANGED", "TRADE_UPDATE", "TRADE_TARGET_ITEM_CHANGED",
        "TRADE_PLAYER_ITEM_CHANGED" }) do
    ns.On(ev, Note)
end
ns.On("TRADE_ACCEPT_UPDATE", function(_, p, t)
    if not open then return end
    Note()
    if p == 1 or t == 1 or p == true or t == true then
        -- The slots can empty out as it goes through: never swap a real
        -- snapshot for an empty one.
        if not frozen and not Empty(seen) then frozen, accepted = seen, seen end   -- the first accept: final contents
    else
        if frozen then full = frozen end   -- accepts reset: the contents may still change
        frozen = nil
    end
end)
ns.On("TRADE_CLOSED", function() open = false end)

ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if ns.API.IsSecret(a) or ns.API.IsSecret(b) or not ns.db then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE then return end
    -- The window may read empty as it goes through: use what was there at
    -- the accept.
    local s = frozen or accepted or seen
    local from = (frozen or accepted) and "accept" or "last read"
    if Empty(s) then s, from = full, "fullest read" end
    last = { at = time(), reads = reads, from = from, snap = s,
        frozen = (frozen or accepted) and true or false, full = full and true or false }
    frozen, seen, full, accepted = nil, nil, nil, nil
    if Empty(s) then last.result = "nothing captured: the trade window read empty every time"; return end
    local name = s.name or (ns.TradePartnerName and ns.TradePartnerName())
    if type(name) ~= "string" then last.result = "no trade partner name"; return end
    Add(name, { got = s.got, gave = s.gave })
    last.result = "saved under " .. name
end)

ns.AddCommand("tradelog", "show what the trade list captured on your last trade (for bug reports)", function()
    if not last then
        ns.Print("Trade list: no trade finished since your last /reload. Do a trade, then try again.")
        return
    end
    ns.Print("Trade list, last trade at " .. date("%H:%M:%S", last.at) .. ": " .. tostring(last.result))
    ns.Print(string.format("  window reads %d; used the %s (accept snapshot %s, fullest %s)", last.reads, last.from,
        tostring(last.frozen), tostring(last.full)))
    local s = last.snap
    if type(s) == "table" then
        local function List(side)
            local t = {}
            if Num(side.gold) > 0 then t[#t + 1] = (ns.LedgerGold and ns.LedgerGold(side.gold)) or tostring(side.gold) end
            for _, it in ipairs(side.items or {}) do t[#t + 1] = tostring(it) end
            if side.enchant then t[#t + 1] = "enchant " .. tostring(side.enchant) end
            return #t > 0 and table.concat(t, ", ") or "nothing"
        end
        ns.Print("  got: " .. List(s.got))
        ns.Print("  gave: " .. List(s.gave))
    end
end)

-- RecipeBasket.lua: recipe links whispered to someone.
function ns.LedgerRecipes(name, labels)
    if not ns.db or type(name) ~= "string" or type(labels) ~= "table" or #labels == 0 then return end
    Add(name, { recipes = table.concat(labels, ", ") })
end

-- Gold, easy to spot: "5g" (not "5g 0s 0c"), "5g 30s", "75s", in coin colours.
local function Gold(c)
    c = math.floor(tonumber(c) or 0)
    local g, s, cp = math.floor(c / 10000), math.floor((c % 10000) / 100), c % 100
    local parts = {}
    if g > 0 then parts[#parts + 1] = "|cffffd100" .. g .. "g|r" end
    if s > 0 then parts[#parts + 1] = "|cffd8d8d8" .. s .. "s|r" end
    if cp > 0 or #parts == 0 then parts[#parts + 1] = "|cffeda55f" .. cp .. "c|r" end
    return table.concat(parts, " ")
end
ns.LedgerGold = Gold

-- One side as text: "4g 50s, 2x Large Brilliant Shard, enchant Crusader".
local function Side(side, sign)
    if type(side) ~= "table" then return nil end
    local bits = {}
    if Num(side.gold) > 0 then bits[#bits + 1] = (sign or "") .. Gold(Num(side.gold)) end
    for _, it in ipairs(type(side.items) == "table" and side.items or {}) do
        if type(it) == "string" then bits[#bits + 1] = it end
    end
    if type(side.enchant) == "string" then
        bits[#bits + 1] = "enchant " .. side.enchant .. (type(side.on) == "string" and (" on " .. side.on) or "")
    end
    return #bits > 0 and table.concat(bits, ", ") or nil, bits
end

-- For Chats.lua: { { t, text } } in time order, for `name`'s chat, and a
-- one-line total ("2 trades: they gave 9g, you gave 2 enchants"), or nil.
function ns.LedgerFor(name)
    local led = Ledger(false)
    if not led or type(name) ~= "string" then return {}, nil end
    -- Same person however the name came: "Name", "Name-Realm", "Name Realm" (any case).
    local function Norm(n) return (n:lower():gsub("[%s%-]", "")) end
    local base, whole = (name:match("^[^%-]+") or name), Norm(name)
    local list = {}
    for key, l in pairs(led) do
        if type(key) == "string" and type(l) == "table"
                and ((key:match("^[^%-]+") or key) == base or Norm(key) == whole) then
            for _, e in ipairs(l) do
                if type(e) == "table" then list[#list + 1] = e end
            end
        end
    end
    if #list == 0 then return {}, nil end
    table.sort(list, function(a, b) return Num(a.t) < Num(b.t) end)
    local out, trades, gotGold, gaveGold, enchants, items, recipes = {}, 0, 0, 0, 0, 0, 0
    for _, e in ipairs(list) do
        if type(e) == "table" then
            if e.recipes then
                recipes = recipes + 1
                out[#out + 1] = { t = Num(e.t), text = "You sent recipes: " .. tostring(e.recipes), recipes = tostring(e.recipes) }
            else
                trades = trades + 1
                local got, gotList = Side(e.got, "|cff40ff40+|r")   -- money in: green +
                local gave, gaveList = Side(e.gave, "|cffff5050-|r")   -- money out: red -
                if type(e.got) == "table" then
                    gotGold = gotGold + Num(e.got.gold)
                    items = items + (type(e.got.items) == "table" and #e.got.items or 0)
                end
                if type(e.gave) == "table" then
                    gaveGold = gaveGold + Num(e.gave.gold)
                    if e.gave.enchant then enchants = enchants + 1 end
                end
                out[#out + 1] = { t = Num(e.t), text = "Trade: they gave " .. (got or "nothing")
                    .. ";  you gave " .. (gave or "nothing"), got = got, gave = gave,
                    gotList = gotList, gaveList = gaveList }
            end
        end
    end
    local bits = {}
    if trades > 0 then
        local they = {}
        if gotGold > 0 then they[#they + 1] = Gold(gotGold) end
        if items > 0 then they[#they + 1] = items .. " item" .. (items > 1 and "s" or "") end
        local you = {}
        if enchants > 0 then you[#you + 1] = enchants .. " enchant" .. (enchants > 1 and "s" or "") end
        if gaveGold > 0 then you[#you + 1] = Gold(gaveGold) end
        bits[#bits + 1] = trades .. " trade" .. (trades > 1 and "s" or "")
            .. (#they > 0 and (": they gave " .. table.concat(they, " + ")) or "")
            .. (#you > 0 and (", you gave " .. table.concat(you, " + ")) or "")
    end
    if recipes > 0 then bits[#bits + 1] = "recipes sent " .. recipes .. "x" end
    return out, #bits > 0 and table.concat(bits, "; ") or nil, gotGold, gaveGold
end
