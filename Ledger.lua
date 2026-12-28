local _, ns = ...

---------------------------------------------------------------------------
-- Trade ledger: what each player gave you and what you gave them, one
-- entry per finished trade (gold, items, the enchant you put on), plus the
-- recipe links you sent them. Conversations shows it in their chat.
--
-- Saved per character in chars[key].ledger = { [name] = { entries } }, each
-- entry { t = time, got = { gold, items = { "2x Name", ... } },
-- gave = { gold, items, enchant, on, spent = { "4x Illusion Dust", ... } },
-- recipes = "Crusader, ..." }.
-- New optional data: no migration, not synced.
---------------------------------------------------------------------------
local MAX_PEOPLE = 2000   -- the Archive in Conversations keeps everyone; trades are small
local MAX_ENTRIES = 24   -- per person, newest kept: a job is often 3-4 trades (keeps the saved file small)
local MAX_ENTRIES_OLD = 5   -- past a year: only their last 5 trades
local SLOTS = 6                 -- slot 7 is "will not be traded"

local open, frozen, seen, full = false, nil, nil, nil   -- full: the last non-empty read
local accepted   -- the contents at the latest accept (kept even if the game resets the accepts as it completes)
local reads, last = 0, nil   -- for /poogey tradelog: what the last trade captured
local revision = 0   -- goes up with every trade or recipe saved (ns.LedgerCount)
function ns.LedgerCount() return revision end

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
    local yearAgo = time() - 365 * 86400   -- kept for good; older than a year, fewer
    local names = {}
    for name, list in pairs(led) do
        if type(name) ~= "string" or type(list) ~= "table" then
            led[name] = nil
        else
            for i = #list, 1, -1 do
                if type(list[i]) ~= "table" then table.remove(list, i) end
            end
            while #list > MAX_ENTRIES do table.remove(list, 1) end
            if #list > MAX_ENTRIES_OLD and Num(list[#list].t) < yearAgo then
                while #list > MAX_ENTRIES_OLD do table.remove(list, 1) end
            end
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
    revision = revision + 1   -- the Archive search looks again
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
    -- The mats your enchant used: only for the enchant you cast this trade.
    if type(s.gave) == "table" and s.gave.enchant and not s.gave.spent and ns.TradeGivenEnchant
            and ns.EnchantReagents then
        local recipe, _, cast = ns.TradeGivenEnchant()
        if cast and recipe then s.gave.spent = ns.EnchantReagents(recipe) end
    end
    Add(name, { got = s.got, gave = s.gave })
    last.result = "saved under " .. name
    -- Trade.lua: the party shout-out for the enchant you just put on.
    -- Only with their item still in the slot (gave.on), so an enchant they
    -- took back out is never announced.
    if type(s.gave) == "table" and type(s.gave.enchant) == "string" and s.gave.on and ns.TradeShoutTrade then
        last.shout = ns.TradeShoutTrade(name, s.gave.enchant, s.gave.on)
    end
end)

ns.AddCommand("tradelog", "show what the trade list captured on your last trade (for bug reports)", function()
    if not last then
        ns.Print("Trade list: no trade finished since your last /reload. Do a trade, then try again.")
        return
    end
    ns.Print("Trade list, last trade at " .. date("%H:%M:%S", last.at) .. ": " .. tostring(last.result))
    ns.Print(string.format("  window reads %d; used the %s (accept snapshot %s, fullest %s)", last.reads, last.from,
        tostring(last.frozen), tostring(last.full)))
    ns.Print("  shout-out: " .. tostring(type(last.shout) == "table" and last.shout.result or "no enchant seen on their item"))
    local s = last.snap
    if type(s) == "table" then
        local function List(side)
            local t = {}
            if Num(side.gold) > 0 then t[#t + 1] = (ns.LedgerGold and ns.LedgerGold(side.gold)) or tostring(side.gold) end
            for _, it in ipairs(side.items or {}) do t[#t + 1] = tostring(it) end
            if side.enchant then t[#t + 1] = "enchant " .. tostring(side.enchant) end
            if type(side.spent) == "table" then
                for _, it in ipairs(side.spent) do t[#t + 1] = "used " .. tostring(it) end
            end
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

-- Is this the same person, however the name came: "Name", "Name-Last",
-- "Name Last" (any case)? Two different last names are two people; a name
-- without one matches on the first name alone.
local function NameParts(n)
    n = n:lower()
    return (n:gsub("[%s%-]", "")), (n:match("^[^%s%-]+") or n), n:find("[%s%-]") ~= nil
end
function ns.SamePerson(a, b)
    if type(a) ~= "string" or type(b) ~= "string" then return false end
    local wa, fa, la = NameParts(a)
    local wb, fb, lb = NameParts(b)
    if wa == wb then return true end
    return fa == fb and not (la and lb)
end

-- "Forget for good" in Conversations: that exact person's trades and
-- recipes go too (never someone who only shares the first name).
function ns.LedgerForget(name)
    local led = Ledger(false)
    if not led or type(name) ~= "string" then return end
    local whole = NameParts(name)
    for key in pairs(led) do
        if type(key) == "string" and NameParts(key) == whole then
            led[key] = nil
            revision = revision + 1
        end
    end
end

-- For the Trades tab (Chats.lua): everything with `name`, oldest first, each
-- { t = time, recipes = "Crusader, ..." } or { t = time, raw = the entry }.
function ns.LedgerFor(name)
    local out = {}
    local led = Ledger(false)
    if not led or type(name) ~= "string" then return out end
    for key, l in pairs(led) do
        if type(key) == "string" and type(l) == "table" and ns.SamePerson(key, name) then
            for _, e in ipairs(l) do
                if type(e) == "table" then
                    out[#out + 1] = e.recipes and { t = Num(e.t), recipes = tostring(e.recipes) }
                        or { t = Num(e.t), raw = e }
                end
            end
        end
    end
    table.sort(out, function(a, b) return a.t < b.t end)
    return out
end

-- For the Missing button (ns.BuyerMissing, TradeMats.lua): what's left of
-- the mats `name` handed you in trades since `since` (a time()), as
-- { [item name] = how many }. Second result: false when that isn't certain
-- (an item that never loaded, or an enchant whose mats weren't noted).
local handedFor = {}   -- { name, rev, list }: Conversations asks every second
function ns.LedgerHanded(name, since)
    if handedFor.name ~= name or handedFor.rev ~= revision then
        handedFor.name, handedFor.rev, handedFor.list = name, revision, ns.LedgerFor(name)
    end
    local left, sure = {}, true
    local function Each(list, fn)
        for _, s in ipairs(type(list) == "table" and list or {}) do
            if type(s) == "string" then
                local n, rest = s:match("^(%d+)x (.+)$")
                rest = rest or s
                local link = rest:match("|H(item:[^|]+)|h")
                local item
                if link then item = rest:match("|h%[(.-)%]|h")
                else item = rest:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") end
                if link and (not item or item == "") then item = ns.API.ItemDetails(link).name end
                fn(item, tonumber(n) or 1)
            end
        end
    end
    local function Off(item, n)
        if item then left[item] = math.max(0, (left[item] or 0) - n) end
    end
    for _, e in ipairs(handedFor.list) do   -- oldest first
        if type(e.raw) == "table" and e.t >= Num(since) then
            local got = type(e.raw.got) == "table" and e.raw.got or {}
            local gave = type(e.raw.gave) == "table" and e.raw.gave or {}
            if gave.enchant and type(gave.spent) ~= "table" then sure = false end
            -- What came in first: they may pay you back in the same trade
            -- for an enchant done with your own mats.
            Each(got.items, function(item, n)
                if not item or item == "" or item == "an item" then sure = false return end
                left[item] = (left[item] or 0) + n
            end)
            Each(gave.spent, Off)
            Each(gave.items, Off)
        end
    end
    return left, sure
end

-- For the party shout-out (Trade.lua): the enchants you put on `name`'s
-- items in trades since `since` (a time()), oldest first, each named once.
-- Second result: those items (links), each once.
function ns.LedgerEnchantsSince(name, since)
    local out, items, seenLabel = {}, {}, {}
    local led = Ledger(false)
    if not led or type(name) ~= "string" then return out, items end
    local list = {}
    for key, l in pairs(led) do
        if type(key) == "string" and type(l) == "table" and ns.SamePerson(key, name) then
            for _, e in ipairs(l) do
                if type(e) == "table" and Num(e.t) >= Num(since) and type(e.gave) == "table"
                        and type(e.gave.enchant) == "string" and e.gave.enchant ~= "" then
                    list[#list + 1] = e
                end
            end
        end
    end
    table.sort(list, function(a, b) return Num(a.t) < Num(b.t) end)
    for _, e in ipairs(list) do
        if not seenLabel[e.gave.enchant] then
            seenLabel[e.gave.enchant] = true
            out[#out + 1] = e.gave.enchant
        end
        local on = e.gave.on
        if type(on) == "string" and on ~= "" and not seenLabel["item:" .. on] then
            seenLabel["item:" .. on] = true
            items[#items + 1] = on
        end
    end
    return out, items
end

-- For the Archive search (Chats.lua): the people with a trade or recipe
-- whose text has `query` in it. Keys: the whole name (lowercased, spaces and
-- dashes removed); for a name without a last name also "first:<name>" (it
-- matches anyone with that first name); for one with a last name also
-- "only:<first>" (it matches a conversation saved under the first name alone).
function ns.LedgerSearch(query)
    local found = {}
    local led = Ledger(false)
    if not led or type(query) ~= "string" or query == "" then return found end
    query = query:lower()
    local function Has(s)
        if type(s) ~= "string" then return false end
        s = s:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
        return s:lower():find(query, 1, true) ~= nil
    end
    local function SideHas(side)
        if type(side) ~= "table" then return false end
        if Has(side.enchant) or Has(side.on) then return true end
        for _, it in ipairs(type(side.items) == "table" and side.items or {}) do
            if Has(it) then return true end
        end
        return false
    end
    for name, list in pairs(led) do
        if type(name) == "string" and type(list) == "table" then
            for _, e in ipairs(list) do
                if type(e) == "table" and (Has(e.recipes) or SideHas(e.got) or SideHas(e.gave)) then
                    local whole, first, hasLast = NameParts(name)
                    found[whole] = true
                    found[(hasLast and "only:" or "first:") .. first] = true
                    break
                end
            end
        end
    end
    return found
end
