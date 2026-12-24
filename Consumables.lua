-- PoogeyTools: Consumables
-- The Consumables tab: what the guides recommend for your class, how many
-- you have (bags and bank, from Bank.lua), what each costs on the auction
-- house now against what it usually costs, and which are worth buying now.
--
-- Prices are read from Auctionator (ns.AHPrice / ns.AHHistory in
-- Disenchant.lua): it keeps the lowest price it saw on each day you
-- scanned, for 21 days. Nothing is recorded here. Nothing is ever bought
-- or sent: the call-out is a chat line only you see.
--
-- Settings (ns.db.settings, all optional):
--   consumeSpec  = { [class] = list key }   the list you picked (nil: first)
--   consumeChar  = character key            the character you last picked
--   consumeDeals = false                    call-outs off (nil = on)

local _, ns = ...

local ROW_H = ns.Skin.ROW_H
local PAD = 12

-- When a price is good. "Usual" is the middle value of the lowest prices on
-- the earlier days Auctionator has.
local MIN_DAYS = 4       -- earlier days with a price needed before judging
local GOOD, HIGH = 0.85, 1.15
local OLD_DAYS = 3       -- a price this many days old isn't judged

---------------------------------------------------------------------------
-- The lists. To add a class: LISTS[CLASS] = { { key, label, tooltip,
-- groups }, ... }. A group is { title, tooltip, items..., cheapest = true
-- when its items do the same job, so only the cheapest is worth buying }.
-- An item is { item id, name (until the game has loaded it), what it does,
-- "BoP" when it binds on pickup and can't be bought }.
--
-- Sources, Dec 2026: Method's Forever guides (Shadow, Holy, Discipline) and
-- RankedBoost's Forever priest page. Every id, name and effect was checked
-- against Wowhead's Forever item data. The five crit elixirs all carry the
-- same effect in the game's tables (+2% to every kind of crit, spells and
-- heals too); only the extra stat differs, and only one crit bonus counts.
---------------------------------------------------------------------------
local CRIT = { "Crit elixirs: buy the cheapest", "All five give the same +2% crit (spells and heals too) for 1 hour, and only one counts at a time. "
    .. "They differ in the extra stat. Intellect and Spirit help a Priest, but add nothing on top of Arcane Intellect or Divine Spirit.",
    cheapest = true,
    { 250337, "Elixir of the Owl", "+2% crit, +25 Intellect" },
    { 250338, "Elixir of Sages", "+2% crit, +25 Spirit" },
    { 250348, "Elixir of the Whale", "+2% crit, +25 Spirit" },
    { 13452, "Elixir of the Mongoose", "+2% crit (+25 Agility)" },
    { 250351, "Elixir of the Grizzly", "+2% crit (+25 Strength)" },
}
local FLASK_TIP = "Only one flask works at a time. Flasks last 2 hours, stay when you die, and stack with elixirs. "
    .. "The Natural flasks' bonus only works in Mount Hyjal, Hyjal Summit and the Barrow Deeps."

local LISTS = {
    PRIEST = {
        { "shadow", "Shadow", "Consumables for Shadow (damage).", {
            CRIT,
            { "Flasks: one at a time", FLASK_TIP,
                { 13512, "Flask of Supreme Power", "+150 spell damage" },
                { 274274, "Flask of Natural Aggression", "+30 Stamina, +2% crit in Hyjal and Barrow Deeps" },
                { 274273, "Flask of Natural Accuracy", "+30 Stamina, +2% hit in Hyjal and Barrow Deeps" },
                { 274276, "Flask of Natural Swiftness", "+30 Stamina, +2% haste in Hyjal and Barrow Deeps" },
            },
            { "Every raid", "What the guides bring to every raid. These all stack with each other.",
                { 13454, "Greater Arcane Elixir", "+35 spell damage" },
                { 9264, "Elixir of Shadow Power", "+40 Shadow damage" },
                { 250341, "Greater Mageblood Elixir", "20 mana every 5 sec" },
                { 250937, "Major Spellblasting Potion", "+47 spell damage for 30 sec" },
                { 13444, "Major Mana Potion", "1350 to 2250 mana" },
            },
            { "Weapon oil: one at a time", "Your weapon holds one oil. Brilliant is the stronger one.",
                { 20749, "Brilliant Wizard Oil", "+36 spell damage, +1% spell crit" },
                { 20750, "Wizard Oil", "+24 spell damage" },
            },
            { "Food: buy the cheapest", "Both give the same +28 spell damage for 15 minutes, so buy whichever is cheaper.", cheapest = true,
                { 13935, "Baked Salmon", "+28 spell damage" },
                { 13933, "Lobster Stew", "+28 spell damage" },
            },
            { "For some fights", "Bring these when the fight calls for them.",
                { 20520, "Dark Rune", "900 to 1500 mana, costs health" },
                { 12662, "Demonic Rune", "900 to 1500 mana, costs health", "BoP" },
                { 250954, "Potion of Elemental Purging", "+105 spell damage against elementals" },
                { 250953, "Dragonfire Potion", "Fire damage in a cone, for groups of enemies" },
                { 250329, "Elixir of the Phalanx", "+400 health, +500 armor" },
                { 250335, "Elixir of Greater Fortitude", "+400 health" },
                { 13445, "Elixir of Greater Defense", "+450 armor" },
                { 20004, "Major Troll's Blood Elixir", "20 health every 5 sec" },
                { 13457, "Greater Fire Protection Potion", "Absorbs fire damage" },
                { 13456, "Greater Frost Protection Potion", "Absorbs frost damage" },
                { 13458, "Greater Nature Protection Potion", "Absorbs nature damage" },
                { 13459, "Greater Shadow Protection Potion", "Absorbs shadow damage" },
                { 13461, "Greater Arcane Protection Potion", "Absorbs arcane damage" },
                { 5634, "Free Action Potion", "No stuns or slows for 30 sec" },
                { 3387, "Limited Invulnerability Potion", "No physical damage for 6 sec" },
                { 8423, "Cerebral Cortex Compound", "+25 Intellect for 1 hour", "BoP" },
            },
        } },
        { "healing", "Healing", "Consumables for Holy and Discipline (healing).", {
            CRIT,
            { "Flasks: one at a time", FLASK_TIP,
                { 13511, "Flask of Distilled Wisdom", "+2000 mana" },
                { 274276, "Flask of Natural Swiftness", "+30 Stamina, +2% haste in Hyjal and Barrow Deeps" },
                { 274274, "Flask of Natural Aggression", "+30 Stamina, +2% crit in Hyjal and Barrow Deeps" },
                { 13513, "Flask of Chromatic Resistance", "+25 to all resistances" },
            },
            { "Every raid", "What the guides bring to every raid. These all stack with each other.",
                { 250333, "Greater Cleric's Elixir", "+40 healing" },
                { 250341, "Greater Mageblood Elixir", "20 mana every 5 sec" },
                { 13444, "Major Mana Potion", "1350 to 2250 mana" },
                { 20748, "Brilliant Mana Oil", "15 mana every 5 sec, +30 healing" },
                { 249870, "Sage's Tea", "+44 healing (food buff)" },
            },
            { "Intellect food: buy the cheapest", "Instead of Sage's Tea. Both give the same +20 Intellect for 15 minutes.", cheapest = true,
                { 250066, "Soaring Pamplona", "+20 Intellect" },
                { 250067, "Bat Hachee", "+20 Intellect" },
            },
            { "For some fights", "Bring these when the fight calls for them.",
                { 20520, "Dark Rune", "900 to 1500 mana, costs health" },
                { 12662, "Demonic Rune", "900 to 1500 mana, costs health", "BoP" },
                { 250949, "Major Mender's Potion", "+88 healing for 30 sec" },
                { 249876, "Wicked Smoothie", "+20 Spirit (food buff)" },
                { 13457, "Greater Fire Protection Potion", "Absorbs fire damage" },
                { 13458, "Greater Nature Protection Potion", "Absorbs nature damage" },
                { 13459, "Greater Shadow Protection Potion", "Absorbs shadow damage" },
                { 9036, "Magic Resistance Potion", "+50 to all resistances for 3 min" },
                { 12455, "Juju Ember", "+15 fire resistance for 10 min", "BoP" },
                { 18284, "Kreeg's Stout Beatdown", "+25 Spirit, -5 Intellect", "BoP" },
                { 18269, "Gordok Green Grog", "+10 Stamina", "BoP" },
            },
        } },
    },
}

---------------------------------------------------------------------------
-- Whose list, and which one
---------------------------------------------------------------------------
local pickedKey          -- picked this session; wins over everything

local function HasList(key)
    local c = type(key) == "string" and ns.db.chars[key]
    if type(c) == "table" and type(c.class) == "string" and LISTS[c.class] and ns.IsVisible(key, c) then return c end
    return nil
end

-- Characters whose class has a list: { { key =, c = }, ... }, by name.
local function Characters()
    local list = {}
    for key in pairs(ns.db.chars) do
        local c = HasList(key)
        if c then list[#list + 1] = { key = key, c = c, name = ns.CharFullName(c, key) } end
    end
    table.sort(list, function(a, b)
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    return list
end

-- The character shown: this session's pick, else the one you're on, else
-- the last one picked, else the first with a list. nil when there is none.
local function Shown()
    for _, key in ipairs({ pickedKey or false, ns.CharKey() or false, ns.db.settings.consumeChar or false }) do
        local c = HasList(key)
        if c then return key, c end
    end
    local first = Characters()[1]
    if first then return first.key, first.c end
    return nil
end

local function SpecOf(class)
    local lists = LISTS[class]
    local saved = ns.db.settings.consumeSpec
    local want = type(saved) == "table" and saved[class]
    for _, l in ipairs(lists) do
        if l[1] == want then return l end
    end
    return lists[1]
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------
-- What's known about an item's price:
--   { price, age (days), usual, low, high, days (earlier days with a
--     price), listed (for sale on the newest day),
--     state = "none" | "old" | "few" | "good" | "high" | "normal" }
local function Judge(id)
    local r = { days = 0, state = "none" }
    local price = ns.AHPrice and tonumber(ns.AHPrice(nil, id))
    if not price then return r end
    local rows, age
    if ns.AHHistory then rows, age = ns.AHHistory(id) end
    r.price, r.age = price, age
    if not rows or #rows == 0 or not age then
        r.state = "few"
        return r
    end
    r.listed = rows[1].n
    r.low, r.high = price, price
    local lows = {}
    for i, d in ipairs(rows) do
        r.low, r.high = math.min(r.low, d.low), math.max(r.high, d.low)
        if i > 1 then lows[#lows + 1] = d.low end
    end
    r.days = #lows
    if r.days >= MIN_DAYS then
        table.sort(lows)
        local mid = math.floor(#lows / 2)
        r.usual = (#lows % 2 == 1) and lows[mid + 1] or (lows[mid] + lows[mid + 1]) / 2
    end
    if age >= OLD_DAYS then
        r.state = "old"
    elseif not r.usual then
        r.state = "few"
    elseif price <= r.usual * GOOD then
        r.state = "good"
    elseif price >= r.usual * HIGH then
        r.state = "high"
    else
        r.state = "normal"
    end
    return r
end

-- The list showing, with prices: worked out at most once a minute, or when
-- Auctionator has new prices or you pick another list or character.
--   { groups = { { title, tip, cheapest, items = { { id, name, what, bop,
--     p = Judge(), best } } } }, deals = { item, ... }, newest = age in days }
local cache, cacheAt, cacheSig
local ver = 0            -- bumped each time it's worked out again

local function Forget() cache = nil end

local function Data()
    local key, c = Shown()
    if not key then return nil end
    local spec = SpecOf(c.class)
    local sig = c.class .. spec[1]
    if cache and cacheSig == sig and GetTime() - cacheAt < 60 then return cache, key, c, spec end
    local out = { groups = {}, deals = {}, newest = nil }
    for _, g in ipairs(spec[4]) do
        local group = { title = g[1], tip = g[2], cheapest = g.cheapest, items = {} }
        for i = 3, #g do
            local it = { id = g[i][1], name = g[i][2], what = g[i][3], bop = g[i][4] == "BoP", order = i }
            it.p = it.bop and { days = 0, state = "bop" } or Judge(it.id)
            if it.p.age and (not out.newest or it.p.age < out.newest) then out.newest = it.p.age end
            group.items[#group.items + 1] = it
        end
        if g.cheapest then
            -- Cheapest first; prices that are too old go after current ones.
            local function Rank(it)
                if not it.p.price then return 3 end
                return (it.p.state == "old" or not it.p.age) and 2 or 1
            end
            table.sort(group.items, function(a, b)
                local ra, rb = Rank(a), Rank(b)
                if ra ~= rb then return ra < rb end
                if ra < 3 and a.p.price ~= b.p.price then return a.p.price < b.p.price end
                return a.order < b.order
            end)
            local first = group.items[1]
            if first and Rank(first) == 1 then first.best = true end
        end
        for _, it in ipairs(group.items) do
            -- Only the cheapest of a group that does the same job is a deal.
            it.deal = it.p.state == "good" and (it.best or not g.cheapest)
            if it.deal and it.p.age <= 1 then out.deals[#out.deals + 1] = it end
        end
        out.groups[#out.groups + 1] = group
    end
    cache, cacheAt, cacheSig = out, GetTime(), sig
    ver = ver + 1
    return out, key, c, spec
end

local function DealsOn() return ns.db.settings.consumeDeals ~= false end

-- For the tab's label (UI.lua, every second): something is worth buying.
function ns.AnyConsumableDeal()
    if not ns.db or not DealsOn() then return false end
    local d = Data()
    return d ~= nil and #d.deals > 0
end

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
-- A price, short: whole gold from 100g, no copper from 1g.
local function Short(v)
    v = math.floor(v + 0.5)
    if v >= 1000000 then return (ns.FormatMoney(v - v % 10000):gsub(" .*$", "")) end
    if v >= 10000 then return (ns.FormatMoney(v):gsub(" %S+$", "")) end
    return ns.FormatMoney(v)
end

local function AgeText(age)
    if not age then return "at an unknown time" end
    if age <= 0 then return "today" end
    if age == 1 then return "yesterday" end
    return age .. " days ago"
end

local function ItemName(it)
    local i = ns.BankItemInfo and ns.BankItemInfo(it.id) or {}
    return i.name or it.name, i.icon, i.link, i.name and i.q
end

local function Colored(name, q)
    local c = q and ITEM_QUALITY_COLORS and ITEM_QUALITY_COLORS[q]
    return (type(c) == "table" and type(c.hex) == "string" and c.hex or "|cffffffff") .. name .. "|r"
end

local function Verdict(it, group)
    local p = it.p
    if p.state == "bop" then return "|cff888888Can't be bought|r" end
    if p.state == "none" then return "|cff888888No price seen|r" end
    if p.state == "old" then return "|cff888888Old price, scan again|r" end
    if group.cheapest and not it.best then return "|cff888888Costs more|r" end
    local pre = it.best and "Cheapest, " or ""
    local text
    if p.state == "good" then
        text = "|cff40ff40" .. pre .. (it.best and "buy now|r" or "Buy now|r")
    elseif p.state == "high" then
        text = "|cffff8040" .. pre .. (it.best and "but pricey|r" or "Pricey, wait|r")
    elseif p.state == "normal" then
        text = pre .. (it.best and "usual price" or "Usual price")
    else
        text = (it.best and "Cheapest, " or "") .. "|cff888888" .. p.days .. " of " .. MIN_DAYS .. " days|r"
    end
    return text
end

---------------------------------------------------------------------------
-- The call-out: one chat line, only to you, naming what's cheap in a scan
-- from today. Each item once per session.
---------------------------------------------------------------------------
local said = {}
-- scanned: Auctionator just saved prices. It files a scan after midnight
-- under the day you logged in, so yesterday's date counts then too.
local function CallOut(scanned)
    if not ns.db or not DealsOn() then return end
    Forget()
    local d = Data()
    if not d then return end
    local parts, more = {}, 0
    for _, it in ipairs(d.deals) do
        if it.p.age <= (scanned and 1 or 0) and not said[it.id] then
            said[it.id] = true
            if #parts < 5 then
                parts[#parts + 1] = (ItemName(it)) .. " " .. Short(it.p.price) .. " (usually " .. Short(it.p.usual) .. ")"
            else
                more = more + 1
            end
        end
    end
    if #parts > 0 then
        ns.Print("good time to buy: " .. table.concat(parts, ", ") .. (more > 0 and (" and " .. more .. " more") or "")
            .. ". See /poogey consumables.")
    end
end

-- A scan can report several times while it saves: wait until 3 seconds
-- pass without a new report, so half-saved prices aren't called out.
local gen, fromScan = 0, false
local function CallOutSoon(scanned)
    Forget()
    fromScan = fromScan or scanned == true
    gen = gen + 1
    local mine = gen
    C_Timer.After(3, ns.Safe(function()
        if mine ~= gen then return end
        local s = fromScan
        fromScan = false
        CallOut(s)
        if ns.RefreshUI then ns.RefreshUI() end
    end))
end

ns.On("PLAYER_LOGIN", function()
    if ns.OnAHPrices then ns.OnAHPrices(ns.Safe(function() CallOutSoon(true) end)) end
end)
ns.On("AUCTION_HOUSE_SHOW", function() CallOutSoon() end)
ns.On("AUCTION_HOUSE_CLOSED", function() CallOutSoon() end)   -- in case Auctionator can't tell us about a scan

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local panel
local drawnSig

-- { id, title, width (0 = the rest), right-aligned, tooltip }
local COLUMNS = {
    { "item", "Item", 196, false, "Hover a row for the item and its prices. Shift-click puts its link in an open chat box." },
    { "what", "What it does", 0, false, "The part that matters for this list." },
    { "bags", "Bags", 40, true, "How many this character has in bags." },
    { "bank", "Bank", 40, true, "How many were in this character's bank when you last opened it. ? = open the bank once on this character." },
    { "now", "Price now", 66, true, "The cheapest one in your last Auctionator scan. Only a few may be that cheap: check before buying a lot." },
    { "usual", "Usual", 66, true, "The middle of the lowest prices on your earlier scan days (Auctionator keeps 21 days)." },
    { "verdict", "Buy?", 136, false, "Buy now: at least 15% under the usual price. Pricey: at least 15% over. Needs prices from "
        .. MIN_DAYS .. " earlier days, and a scan from the last " .. (OLD_DAYS - 1) .. " days." },
}

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Tip(f, src)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local l = src
        if type(src) == "function" then l = src(self) end
        if type(l) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(l[1], 1, 0.82, 0)
        for n = 2, #l do GameTooltip:AddLine(l[n], 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Counts(key, id)
    local e = ns.InvOf and ns.InvOf(key)
    local bags = type(e) == "table" and type(e.bags) == "table" and tonumber(e.bags[id]) or 0
    local bank = type(e) == "table" and type(e.bank) == "table" and (tonumber(e.bank[id]) or 0) or nil
    return bags, bank
end

local function RowEnter(self)
    local it, group = self.item, self.group
    if not group then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    if not it then
        GameTooltip:AddLine(group.title, 1, 0.82, 0)
        GameTooltip:AddLine(group.tip, 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    if not pcall(GameTooltip.SetHyperlink, GameTooltip, "item:" .. it.id) then
        GameTooltip:AddLine((ItemName(it)))
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(it.what, 1, 0.82, 0, true)
    local p = it.p
    if it.bop then
        GameTooltip:AddLine("Binds when picked up, so it's never on the auction house.", 0.8, 0.8, 0.8, true)
    elseif not p.price then
        GameTooltip:AddLine("Auctionator hasn't seen one for sale yet.", 0.8, 0.8, 0.8, true)
    else
        GameTooltip:AddLine("Cheapest: " .. ns.FormatMoney(p.price) .. ", seen " .. AgeText(p.age)
            .. (p.listed and (" (" .. p.listed .. " for sale at any price)") or ""), 1, 1, 1, true)
        if p.usual then
            local pct = math.floor((p.price / p.usual - 1) * 100 + 0.5)
            GameTooltip:AddLine("Usual: " .. ns.FormatMoney(math.floor(p.usual + 0.5)) .. ", from " .. p.days .. " earlier days. Now "
                .. (pct == 0 and "the same" or (math.abs(pct) .. "% " .. (pct < 0 and "less" or "more"))) .. ".", 1, 1, 1, true)
        elseif p.state ~= "old" then
            GameTooltip:AddLine("Not enough scans to know the usual price: " .. p.days .. " earlier days so far, needs "
                .. MIN_DAYS .. ".", 1, 0.5, 0.25, true)
        end
        if p.low and p.high and p.days > 0 then
            GameTooltip:AddLine("Lowest " .. ns.FormatMoney(p.low) .. ", highest " .. ns.FormatMoney(p.high) .. " in that time.", 0.7, 0.7, 0.7, true)
        end
    end
    -- Your other characters' stock.
    local shown = self.charKey
    local others = {}
    for key, c in pairs(ns.db.chars) do
        if key ~= shown and type(c) == "table" and ns.IsVisible(key, c) then
            local bags, bank = Counts(key, it.id)
            local n = bags + (bank or 0)
            if n > 0 then others[#others + 1] = { name = ns.ClassColored(ns.CharFullName(c, key), c.class), n = n } end
        end
    end
    table.sort(others, function(a, b)
        if a.n ~= b.n then return a.n > b.n end
        return a.name < b.name
    end)
    for i = 1, math.min(#others, 6) do
        GameTooltip:AddDoubleLine(others[i].name, tostring(others[i].n), 1, 1, 1, 1, 1, 1)
    end
    GameTooltip:Show()
end

local function RowClick(self)
    if not self.item then return end
    local _, _, link = ItemName(self.item)
    if link and HandleModifiedItemClick then pcall(HandleModifiedItemClick, link) end
end

local function SetupRow(i)
    local row = CreateFrame("Button", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetPoint("LEFT", 2, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.head = Text(row, ns.Skin.HEAD_SMALL)
    row.head:SetPoint("LEFT", 2, -2)
    row.head:SetPoint("RIGHT", -4, -2)
    row.cells = {}
    for c, col in ipairs(COLUMNS) do
        local fs = Text(row)
        if col[4] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", function(self) self.hl:Show(); RowEnter(self) end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", RowClick)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)
    local TW, TG = ns.Skin.TILE_W, ns.Skin.TILE_GAP

    panel.tiles, panel.tileTips = {}, {}
    for i, t in ipairs({ { "deals", "good prices" }, { "scan", "last scan" } }) do
        local tile = ns.Skin.Tile(panel, t[2])
        tile:SetPoint("TOPLEFT", 4 + (i - 1) * (TW + TG), -2)
        tile.id = t[1]
        Tip(tile, function(self) return panel.tileTips[self.id] end)
        panel.tiles[t[1]] = tile
    end

    -- Shadow / Healing: the buttons are reused for whichever class shows.
    panel.specs = {}
    for i = 1, 3 do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(70, 22)
        b:SetScript("OnClick", ns.Safe(function(self)
            local s = ns.db.settings
            if type(s.consumeSpec) ~= "table" then s.consumeSpec = {} end
            s.consumeSpec[self.class] = self.spec[1]
            ns.RefreshUI()
        end))
        Tip(b, function(self) return self.spec and { self.spec[2], self.spec[3], "Buy call-outs follow the list you pick here." } end)
        if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
        ns.Skin.Button(b)
        panel.specs[i] = b
    end

    local pick = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    pick:SetSize(176, 22)
    pick:SetPoint("TOPLEFT", 4, -36)
    pick:SetScript("OnClick", ns.Safe(function(self)
        local shown = Shown()
        local choices = {}
        for i, e in ipairs(Characters()) do
            choices[i] = { ns.ClassColored(e.name, e.c.class), e.key, e.key == shown }
        end
        ns.Skin.Choose(self, choices, function(key)
            pickedKey = key
            ns.db.settings.consumeChar = key
            ns.RefreshUI()
        end)
    end))
    Tip(pick, function(self)
        return { self.fullName or "Character", "Choose whose bags and bank to count. Only Priests have a list so far." }
    end)
    ns.Skin.Button(pick)
    ns.Skin.ChoiceButton(pick)
    panel.pick = pick
    panel.hint = Text(panel)
    panel.hint:SetPoint("LEFT", pick, "RIGHT", 10, 0)
    panel.hint:SetPoint("RIGHT", panel, "TOPRIGHT", -8, -47)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    panel.heads = {}
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
        h:SetSize(math.max(col[3], 10), 14)
        h.text = Text(h, ns.Skin.HEAD_SMALL)
        h.text:SetAllPoints()
        h.text:SetText(col[2])
        if col[4] then h.text:SetJustifyH("RIGHT") end
        Tip(h, { col[2], col[5] })
        panel.heads[c] = h
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsConsumablesScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -80)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}

    panel.empty = Text(list)
    panel.empty:SetPoint("TOPLEFT", 4, -4)
    if panel.empty.SetWordWrap then panel.empty:SetWordWrap(true) end
    return panel
end

function ns.CreateConsumablesPanel(parent)
    return panel or Build(parent)
end

local function Hint(d, key)
    if not (ns.HasAHPrices and ns.HasAHPrices()) then
        return "|cffff8040Prices need the Auctionator addon.|r"
    end
    if not d.newest then return "|cffff8040No prices yet: do a full Auctionator scan at the auction house.|r" end
    local e = ns.InvOf and ns.InvOf(key)
    if not (type(e) == "table" and type(e.bank) == "table") then
        return "|cffff8040Open the bank once on this character to count what's in it.|r"
    end
    if d.newest >= OLD_DAYS then return "|cffff8040Prices are from " .. AgeText(d.newest) .. ". Scan again to see what's cheap.|r" end
    return "Bank seen " .. ns.TimeAgo(tonumber(e.bankAt)) .. ". Bags are up to date for the character you're on."
end

function ns.RefreshConsumablesPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    local d, key, c, spec = Data()
    local width = math.floor(panel.scroll:GetWidth() + 0.5)
    local _, invVer = nil, 0
    if ns.InvOf and key then _, invVer = ns.InvOf(key) end
    local sig = table.concat({ tostring(key), spec and spec[1] or "", ver, invVer or 0, width,
        math.floor(time() / 60) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    panel.pick:SetShown(d ~= nil)
    for i, b in ipairs(panel.specs) do
        local l = c and LISTS[c.class][i]
        b:SetShown(l ~= nil)
        if l then
            b.class, b.spec = c.class, l
            b:SetText(l[2])
            b:ClearAllPoints()
            b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4 - (#LISTS[c.class] - i) * 74, -5)
            ns.Skin.SetSelected(b, l == spec)
        end
    end
    for _, t in pairs(panel.tiles) do t:SetShown(d ~= nil) end
    for _, h in ipairs(panel.heads) do h:SetShown(d ~= nil) end
    panel.list:SetWidth(math.max(1, width))
    if not d then
        for _, r in ipairs(panel.rows) do r:Hide() end
        panel.hint:SetText("")
        panel.empty:SetText("|cff888888Only Priests have a list so far. Log in on your Priest once and it shows here.|r")
        panel.empty:SetWidth(math.max(100, width - 8))
        panel.empty:Show()
        panel.list:SetHeight(ROW_H * 2)
        return
    end
    panel.empty:Hide()

    local full = ns.CharFullName(c, key)
    panel.pick.fullName = full
    panel.pick:SetText(ns.ClassColored(full, c.class))
    panel.hint:SetText(Hint(d, key))

    panel.tiles.deals.num:SetText(#d.deals > 0 and ("|cff40ff40" .. #d.deals .. "|r") or "0")
    panel.tiles.scan.num:SetText(d.newest and (d.newest <= 0 and "Today" or (d.newest .. "d")) or "-")
    panel.tileTips.deals = { "Good prices", "Consumables on this list at least 15% under their usual price, in a scan from today or yesterday. "
        .. "Where several do the same job, only the cheapest counts." }
    panel.tileTips.scan = { "Last scan", d.newest and ("The newest price on this list was seen " .. AgeText(d.newest) .. ".")
        or "No prices yet.", "Prices come from Auctionator on this account. Scan on most days and the usual price gets more reliable." }

    -- Columns: "What it does" takes what's left.
    local rest = 6 + PAD
    for _, col in ipairs(COLUMNS) do rest = rest + col[3] end
    local x, at, widths = 6, {}, {}
    for i, col in ipairs(COLUMNS) do
        if col[1] == "verdict" then x = x + PAD end
        local w = col[3] > 0 and col[3] or math.max(60, width - rest - 4)
        at[i], widths[i] = x, w
        panel.heads[i]:ClearAllPoints()
        panel.heads[i]:SetPoint("TOPLEFT", x, -64)
        panel.heads[i]:SetWidth(w)
        x = x + w
    end

    local n = 0
    local function Row()
        n = n + 1
        local row = panel.rows[n] or SetupRow(n)
        panel.rows[n] = row
        row.charKey = key
        row:Show()
        return row
    end
    for _, g in ipairs(d.groups) do
        local head = Row()
        head.item, head.group = nil, g
        head.icon:Hide()
        for _, fs in ipairs(head.cells) do fs:Hide() end
        local have = 0
        local items = {}
        for i, it in ipairs(g.items) do
            local bags, bank = Counts(key, it.id)
            have = have + bags + (bank or 0)
            items[i] = { it, bags, bank }
        end
        head.head:SetText(g.title .. (g.cheapest and ("  |cff999999you have " .. have .. " in all|r") or ""))
        head.head:Show()
        for _, e in ipairs(items) do
            local it, bags, bank = e[1], e[2], e[3]
            local row = Row()
            row.item, row.group = it, g
            row.head:Hide()
            local name, icon, _, q = ItemName(it)
            row.icon:SetTexture(icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            row.icon:Show()
            local p = it.p
            local grey = "|cff555555-|r"
            local texts = {
                item = Colored(name, q),
                what = "|cffbbbbbb" .. it.what .. "|r",
                bags = bags > 0 and tostring(bags) or grey,
                bank = bank and (bank > 0 and tostring(bank) or grey) or "|cffff8040?|r",
                now = p.price and ((p.state == "old" and "|cff888888" or "") .. Short(p.price) .. (p.state == "old" and "|r" or "")) or grey,
                usual = p.usual and Short(p.usual) or grey,
                verdict = Verdict(it, g),
            }
            for ci, fs in ipairs(row.cells) do
                local col = COLUMNS[ci]
                local indent = col[1] == "item" and ROW_H or 0
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", row, "LEFT", at[ci] - 4 + indent, 0)
                fs:SetWidth(widths[ci] - indent - (col[4] and 0 or 4))
                fs:SetText(texts[col[1]])
                fs:Show()
            end
        end
    end
    for i = n + 1, #panel.rows do
        panel.rows[i].item, panel.rows[i].group = nil, nil
        panel.rows[i]:Hide()
    end
    panel.list:SetHeight(math.max(1, n * ROW_H))
end

ns.AddCommand("consumables", "open the Consumables tab: what to bring, how many you have, and what's cheap now", function()
    if ns.ShowTab then ns.ShowTab("consumables") end
end)
