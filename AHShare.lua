-- PoogeyTools: shared auction prices
-- Auctionator keeps its prices per account, so characters on one account
-- share a scan already. This passes a full scan on to your linked accounts
-- (Sync.lua) when both are online, and puts it into their Auctionator, so
-- every price here and Auctionator's own tooltips use it.
--
-- ns.db.ahScans[<auction house>] = the newest full scan known there, ours or
-- a linked account's:
--   at = when it finished, day = Auctionator's day number for it,
--   by = who scanned, n = items, pages = { text, ... }.
--   A page is "<item id minus the one before>,<copper>,<how many>;" in base 36.
-- Our own copy is needed: Auctionator only saves its prices after a visit to
-- the auction house, so ones added from outside are gone at the next login.
--
-- On the wire the receiver asks, one page at a time, so a scan (a few
-- minutes) never holds up the rest of the sync:
--   AHOFFER  "I have this scan"   AHGET  "send page n"   AHPAGE  page n
-- Left out to keep it small: random-suffix greens ("of the Bear"), which are
-- most of a scan, and single searches.

local _, ns = ...

local DAY0 = 1577836800          -- Auctionator's day 0, if it doesn't say
local KEEP_DAYS = 21             -- Auctionator forgets prices after this
local PAGE = 5000                -- bytes in a page
local MAX_PAGES = 60
local MAX_ID, MAX_NUM = 10000000, 2000000000   -- base-36 reading tops out at 32 bits
local RETRY, TRIES, SLOW = 120, 4, 600   -- seconds before asking for a page again; after 4 tries, every 10 minutes
local pull                       -- the scan being received
local applying                   -- the record being put into Auctionator
local served = {}                -- "<name> <at> <page>" -> GetTime() we last sent it

---------------------------------------------------------------------------
-- Auctionator's price table. Not part of its public API, so all checked.
---------------------------------------------------------------------------
local function Day0()
    local a = _G["Auctionator"]
    return type(a) == "table" and type(a.Constants) == "table" and tonumber(a.Constants.SCAN_DAY_0) or DAY0
end

local function DayOf(t) return math.floor((t - Day0()) / 86400) end

-- Auctionator files everything under the day you logged in.
local loginDay = DayOf(time())

-- This auction house's name in Auctionator, its prices, and the last day
-- Auctionator has already forgotten; or nil.
local function Prices()
    local a = _G["Auctionator"]
    if type(a) ~= "table" or type(a.State) ~= "table" or type(a.Database) ~= "table" then return nil end
    local realm, db = a.State.CurrentRealm, a.Database.db
    if type(realm) ~= "string" or realm == "" or type(db) ~= "table" then return nil end
    return realm, db, tonumber(a.Database.cutoffDay) or DayOf(time()) - KEEP_DAYS
end

local function Scans()
    if type(ns.db.ahScans) ~= "table" then ns.db.ahScans = {} end
    return ns.db.ahScans
end

local function Record(realm)
    local r = realm and Scans()[realm]
    if type(r) == "table" and type(r.at) == "number" and type(r.day) == "number" and type(r.pages) == "table" and #r.pages > 0 then return r end
    return nil
end

-- For the age line (ns.AHPricesAge): when the newest full scan known here
-- finished, and who did it.
function ns.AHShareInfo()
    local r = Record((Prices()))
    if r then return r.at, type(r.by) == "string" and r.by or nil end
end

---------------------------------------------------------------------------
-- Pages
---------------------------------------------------------------------------
local DIGITS = "0123456789abcdefghijklmnopqrstuvwxyz"
local function B36(n)
    local s = ""
    repeat
        local d = n % 36
        s = DIGITS:sub(d + 1, d + 1) .. s
        n = (n - d) / 36
    until n == 0
    return s
end

-- Calls fn(id, price, count) for each item of a page. Returns how many, or
-- nil when the page isn't sound.
local function ReadPage(text, fn)
    local id, n, used = 0, 0, 0
    for whole, d, p, c in text:gmatch("(([0-9a-z]+),([0-9a-z]+),([0-9a-z]+);)") do
        if #d > 6 or #p > 6 or #c > 6 then return nil end
        id = id + tonumber(d, 36)
        p, c = tonumber(p, 36), tonumber(c, 36)
        if id < 1 or id > MAX_ID or p < 1 or p > MAX_NUM then return nil end
        used, n = used + #whole, n + 1
        if fn then fn(id, p, c) end
    end
    if used ~= #text or n == 0 then return nil end
    return n
end

-- The scan that just finished, as a record.
local function PackScan(db)
    local day, ids, rows = tostring(loginDay), {}, {}
    for key, e in pairs(db) do
        if type(key) == "string" and type(e) == "table" and type(e.h) == "table" and e.h[day] and key:find("^%d+$") then
            local id, price = tonumber(key), math.floor((tonumber(e.m) or 0) + 0.5)
            if id >= 1 and id <= MAX_ID and price >= 1 and price <= MAX_NUM then
                local count = type(e.a) == "table" and tonumber(e.a[day]) or 0
                ids[#ids + 1] = id
                rows[id] = B36(price) .. "," .. B36(math.min(MAX_NUM, math.max(0, math.floor(count)))) .. ";"
            end
        end
    end
    if #ids == 0 then return nil end
    table.sort(ids)
    local pages, page, size, last = {}, {}, 0, 0
    for _, id in ipairs(ids) do
        if size > PAGE then
            pages[#pages + 1] = table.concat(page)
            page, size, last = {}, 0, 0
        end
        local row = B36(id - last) .. "," .. rows[id]
        page[#page + 1], size, last = row, size + #row, id
    end
    pages[#pages + 1] = table.concat(page)
    if #pages > MAX_PAGES then return nil end
    return { at = time(), day = loginDay, by = UnitName("player"), n = #ids, pages = pages }
end

---------------------------------------------------------------------------
-- Into Auctionator. A newer day there always wins. On the same day a scan
-- that just came in wins. At login (again = true) a price that already fits
-- that day's range is left alone: Auctionator saved the scan itself, and
-- its last price may be from a later search of yours.
---------------------------------------------------------------------------
local function PutPrice(db, key, day, price, count, cutoff, again)
    local e = db[key]
    if e == nil then
        db[key] = { l = {}, h = { [tostring(day)] = price }, a = { [tostring(day)] = count }, m = price }
        return
    end
    if type(e) ~= "table" or type(e.h) ~= "table" or type(e.l) ~= "table" then return end
    if type(e.a) ~= "table" then e.a = {} end
    local newest = -1
    for d in pairs(e.h) do newest = math.max(newest, tonumber(d) or -1) end
    if newest > day then return end
    local d = tostring(day)
    local high = tonumber(e.h[d])
    local low = tonumber(e.l[d]) or high or price
    -- 1 copper of slack: Auctionator can hold fractions.
    if again and high and price >= low - 1 and price <= high + 1 then return end
    high, low = math.max(high or price, price), math.min(low, price)
    e.h[d] = high
    e.l[d] = low < high and low or nil
    e.a[d] = math.max(tonumber(e.a[d]) or 0, count)
    e.m = price
    -- Auctionator only drops old days when it writes a price itself.
    for _, days in ipairs({ e.h, e.l, e.a }) do
        for old in pairs(days) do
            if (tonumber(old) or day) <= cutoff then days[old] = nil end
        end
    end
end

local function Apply(rec, again)
    local realm, db, cutoff = Prices()
    if not realm or Record(realm) ~= rec then return end
    local day, page = rec.day, 0
    if day <= cutoff then return end
    applying = rec
    -- A page every other moment: no hitch.
    local function Step()
        if applying ~= rec then return end
        page = page + 1
        local text = rec.pages[page]
        if type(text) == "string" then
            ReadPage(text, function(id, price, count) PutPrice(db, tostring(id), day, price, count, cutoff, again) end)
            C_Timer.After(0.05, ns.Safe(Step))
            return
        end
        applying = nil
        if ns.AHPricesChanged then ns.AHPricesChanged(again) end
    end
    Step()
end

---------------------------------------------------------------------------
-- Sharing
---------------------------------------------------------------------------
-- Tells one linked character (or all online ones) which scan we have.
-- Sync.lua calls it when two accounts meet.
function ns.AHShareOffer(target)
    local realm = Prices()
    local rec = Record(realm)
    if not rec or not ns.SyncSend or DayOf(time()) - DayOf(rec.at) >= KEEP_DAYS then return end
    ns.SyncSend({ type = "AHOFFER", realm = realm, at = rec.at, by = rec.by, n = rec.n, of = #rec.pages }, target)
end

local function Ask()
    local p = pull
    if not p then return end
    p.asked = (p.asked or 0) + 1
    local ask = p.asked
    ns.SyncSend({ type = "AHGET", realm = p.realm, at = p.at, page = #p.pages + 1 }, p.from)
    C_Timer.After(p.tries < TRIES and RETRY or SLOW, ns.Safe(function()
        if pull ~= p or p.asked ~= ask then return end   -- it came, or a newer scan did
        p.tries = p.tries + 1
        -- They left: their next offer starts it again.
        if ns.SyncOnline and ns.SyncOnline[p.from] then Ask() else pull = nil end
    end))
end

local function OnOffer(from, m)
    local realm = Prices()
    local at, of = tonumber(m.at), tonumber(m.of)
    if not realm or m.realm ~= realm or not at or not of then return end
    if of < 1 or of > MAX_PAGES or of ~= math.floor(of) or at > time() + 600 or DayOf(time()) - DayOf(at) >= KEEP_DAYS then return end
    local rec = Record(realm)
    if rec and rec.at >= at then return end
    if pull and pull.at > at then return end
    if pull and pull.at == at and pull.of == of then
        pull.from, pull.tries = from, 0        -- same scan again (they relogged): carry on
    else
        pull = { from = from, realm = realm, at = at, of = of, pages = {}, n = 0, tries = 0,
            by = type(m.by) == "string" and #m.by <= 60 and m.by or from }
    end
    Ask()
end

local function OnGet(from, m)
    local rec = Record(type(m.realm) == "string" and m.realm or nil)
    if not rec then return end
    local page = tonumber(m.page)
    if rec.at ~= m.at then
        if rec.at > (tonumber(m.at) or 0) then ns.AHShareOffer(from) end   -- scanned again since
        return
    end
    if page and type(rec.pages[page]) == "string" then
        -- Asked again while it's still waiting to go out: once is enough.
        local id = from .. " " .. rec.at .. " " .. page
        if served[id] and GetTime() - served[id] < RETRY / 2 then return end
        served[id] = GetTime()
        ns.SyncSend({ type = "AHPAGE", realm = m.realm, at = rec.at, page = page, rows = rec.pages[page] }, from)
    end
end

local function OnPage(_, m)
    local p = pull
    if not p or m.realm ~= p.realm or m.at ~= p.at or m.page ~= #p.pages + 1 then return end
    local n = type(m.rows) == "string" and #m.rows <= PAGE * 2 and ReadPage(m.rows)
    if not n then pull = nil return end
    p.pages[#p.pages + 1], p.n, p.tries = m.rows, p.n + n, 0
    if #p.pages < p.of then Ask() return end
    pull = nil
    local held = Record(p.realm)
    if held and held.at >= p.at then return end   -- we scanned meanwhile
    local rec = { at = p.at, day = DayOf(p.at), by = p.by, n = p.n, pages = p.pages }
    Scans()[p.realm] = rec
    ns.Print("got " .. p.by .. "'s auction house scan (" .. p.n .. " prices).")
    Apply(rec)
    ns.AHShareOffer()   -- to any other linked account
end

if ns.SyncRegister then
    ns.SyncRegister("AHOFFER", OnOffer)
    ns.SyncRegister("AHGET", OnGet)
    ns.SyncRegister("AHPAGE", OnPage)
end

---------------------------------------------------------------------------
-- A full scan finished here / logging in
---------------------------------------------------------------------------
local function OnScan()
    local realm, db = Prices()
    local rec = realm and PackScan(db)
    if not rec then return end
    applying = nil
    if pull and pull.at <= rec.at then pull = nil end   -- ours is newer
    Scans()[realm] = rec
    ns.AHShareOffer()
end

ns.On("PLAYER_LOGIN", function()
    for realm, r in pairs(Scans()) do
        if type(r) ~= "table" or not tonumber(r.at) or DayOf(time()) - DayOf(r.at) >= KEEP_DAYS then ns.db.ahScans[realm] = nil end
    end
    local a = _G["Auctionator"]
    if type(a) == "table" and type(a.EventBus) == "table" and type(a.EventBus.Register) == "function" then
        local events = {}
        for _, scan in ipairs({ "FullScan", "IncrementalScan" }) do
            local e = type(a[scan]) == "table" and type(a[scan].Events) == "table" and a[scan].Events.ScanComplete
            if e then events[#events + 1] = e end
        end
        -- A moment later: Auctionator is still in the middle of its own work.
        pcall(a.EventBus.Register, a.EventBus, { ReceiveEvent = function() C_Timer.After(1, ns.Safe(OnScan)) end }, events)
    end
    -- Auctionator reads its prices at login too: give it a moment.
    C_Timer.After(5, ns.Safe(function()
        local rec = Record((Prices()))
        if rec then Apply(rec, true) end
    end))
end)
