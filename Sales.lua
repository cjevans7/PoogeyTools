-- PoogeyTools: Sales (work log)
-- Remembers when you worked and what you made, per character and per
-- service, so you can see which days and hours sell best. Sales tab.
--   * Time counts while you're working trade and not paused (the session in
--     GoldPerHour.lua), per character, in the local hour it happened.
--   * Trade gold is the gold a buyer puts in the trade window in a completed
--     trade (minus any gold you put in), while working. Each trade is sorted
--     into a service:
--       Enchants  an enchant went on their item (TradeMats.lua)
--       Food      you gave them conjured food or water
--       Portals   you cast a mage portal in the 5 minutes before, or within
--                 3 minutes after (then the trade is moved over)
--       Other     anything else (tips, mats sold ...)
--   * Tips: what each enchant (and each other service) earned per job. A
--     buyer's trades within 15 minutes are one job: gold sent before or
--     after the enchant counts toward it, split evenly over the enchants.
--   * Every Clock in .. Clock out (or Reset) is one session.
-- Saved account-wide in ns.db.salesLog, one page per day:
--   own    = { [day] = page }             this account
--   remote = { [accountId] = { [day] = page } }   copies from linked accounts
--   page   = { rev = time of last change,
--              c = { [charKey] = { [hour 0-23] = { secs, enchGold, enchTrades,
--                    portalGold, portalTrades, otherGold, otherTrades,
--                    foodGold, foodTrades } } },   (old cells have 7: nil = 0)
--              v = { [charKey] = { [key] = { n = jobs, g = gold, z = paid nothing } } },
--                    key = "e:<enchant>", "port", "food" or "other"
--              x = { [sessionId] = { c = charKey, st = start, sc = secs,
--                    g = trade gold, t = trades, n = net gold, o = open } } }
-- Linked accounts swap pages through Sync.lua (HELLO's sHave, SALES
-- messages); a copy never touches this account's own pages. Everything
-- read is type-checked. Nothing here sends a chat message.

local _, ns = ...

local KEEP_DAYS = 366
local TICK = 60
local MIN_RATE_SECS = 600     -- a cell needs 10 minutes worked to show a rate
local MIN_BEST_SECS = 1800    -- and 30 minutes to be a "best time"
local MAX_STEP = 120          -- seconds a single tick may add (skips jumps)
local LIVE_EVERY = 300        -- seconds between live pushes to a linked account
local MAX_FULL = 30           -- pages sent per sync exchange (newest first)
local MAX_CHARS = 24          -- per page, received
local MAX_SESS = 40           -- per page, received
local PORTAL_BEFORE, PORTAL_AFTER = 300, 180
local ROW_H = ns.Skin.ROW_H
local CELL_W, CELL_H = 20, 15
local DAY_NAMES = { "Mon", "Tue", "Wed", "Thu", "Fri", "Sat", "Sun" }
-- Service -> index of its gold in a cell (trades are the next index).
local SVC = { ench = 2, port = 4, other = 6, food = 8 }
local CELL_N = 9
local SVC_LIST = { { nil, "All services" }, { "ench", "Enchants" }, { "port", "Portals" }, { "food", "Food & water" },
    { "other", "Other" } }
local SVC_NAME = { ench = "Enchants", port = "Portals", food = "Food & water", other = "Other" }
local JOB_TIME = 900          -- a buyer's trades this close together are one job
local MAX_KEYS = 80           -- tip-stat entries per character per day
local MAX_ASKED = 300         -- people remembered as asked, per work session
local MAX_ASK_KEYS = 15       -- enchants counted per session
-- Conjured food and water (classic item IDs), plus an English-name fallback.
local FOOD = { [5350] = true, [2288] = true, [2136] = true, [3772] = true, [8077] = true, [8078] = true,
    [8079] = true, [5349] = true, [1113] = true, [1114] = true, [1487] = true, [8075] = true, [8076] = true }
-- Mage portal spells (classic), plus an English-name fallback below.
local PORTALS = { [10059] = true, [11416] = true, [11417] = true, [11418] = true, [11419] = true, [11420] = true }

local panel
local dirty = 0
local drawnSig
local tradeOpen, tradeName, seenTarget, seenPlayer, seenFood, accepted
local frozen                  -- { t, p, food } read when someone last accepted
local jobs = {}               -- buyer name -> job (see Rebalance)
local lastPortalAt, lastOther
local pushed, lastPushAt, pushNow = {}, 0, false

local function Num(v)
    v = tonumber(v)
    if not v or v ~= v or v == math.huge or v == -math.huge then return 0 end
    return v
end

local function Changed()
    dirty = dirty + 1
end

---------------------------------------------------------------------------
-- Saved data
---------------------------------------------------------------------------
local function Log()
    local db = ns.db
    if type(db.salesLog) ~= "table" then db.salesLog = {} end
    local log = db.salesLog
    if type(log.own) ~= "table" then log.own = {} end
    if type(log.remote) ~= "table" then log.remote = {} end
    return log
end

local function Recording()
    return ns.db and ns.db.settings.salesOff ~= true
end

local function DayKey(when)
    return date("%Y-%m-%d", when)
end

local function ValidDay(key)
    return type(key) == "string" and key:match("^%d%d%d%d%-%d%d%-%d%d$") ~= nil
end

local function FixPage(p)
    if type(p.c) ~= "table" then p.c = {} end
    if type(p.x) ~= "table" then p.x = {} end
    if type(p.v) ~= "table" then p.v = {} end
    return p
end

local function OwnPage(day)
    local own = Log().own
    local p = own[day]
    if type(p) ~= "table" then
        p = { rev = 0, c = {}, x = {} }
        own[day] = p
    end
    return FixPage(p)
end

local function Touch(p)
    p.rev = math.max(time(), Num(p.rev) + 1)
    Changed()
end

-- This character's cell for the hour `when` falls in.
local function Cell(when, charKey)
    local p = OwnPage(DayKey(when))
    local hours = p.c[charKey]
    if type(hours) ~= "table" then
        hours = {}
        p.c[charKey] = hours
    end
    local h = tonumber(date("%H", when)) or 0
    local cell = hours[h]
    if type(cell) ~= "table" then
        cell = { 0, 0, 0, 0, 0, 0, 0, 0, 0 }
        hours[h] = cell
    end
    for i = 1, CELL_N do cell[i] = Num(cell[i]) end
    return cell, p
end

local function DropOld()
    local log = Log()
    local cutoff = DayKey(time() - KEEP_DAYS * 86400)
    local function Trim(days)
        for k in pairs(days) do
            if type(k) ~= "string" or k < cutoff then days[k] = nil end
        end
    end
    Trim(log.own)
    for id, days in pairs(log.remote) do
        if type(days) == "table" then Trim(days) else log.remote[id] = nil end
    end
end

---------------------------------------------------------------------------
-- Sessions: one per Clock in .. Clock out (or Reset)
---------------------------------------------------------------------------
local function Gph()
    local c = ns.db and ns.db.chars[ns.CharKey()]
    local g = type(c) == "table" and c.gph
    return type(g) == "table" and g or nil
end

local function GphElapsed(g)
    local seg = tonumber(g.segStart)
    return Num(g.accum) + (seg and math.max(0, time() - seg) or 0)
end

-- The session with this id: looked up on its day when known, else searched.
local function FindSession(id, day)
    if type(id) ~= "string" then return nil end
    local own = Log().own
    local p = ValidDay(day) and own[day]
    if type(p) == "table" and type(p.x) == "table" and type(p.x[id]) == "table" then
        return p.x[id], p, day
    end
    for k, q in pairs(own) do
        if type(q) == "table" and type(q.x) == "table" and type(q.x[id]) == "table" then
            return q.x[id], q, k
        end
    end
end

-- The session behind the running work session, created when missing.
local function Session(g)
    local sess, p, day = FindSession(g.logId, g.logDay)
    if sess then
        g.logDay = day
        return sess, p
    end
    local now = time()
    local key = ns.CharKey()
    -- secs starts at what the work session already has, so time worked
    -- before this log existed isn't poured into the current hour.
    local secs = GphElapsed(g)
    local start = now - secs
    local id = now .. "-" .. key
    day = DayKey(start)
    p = OwnPage(day)
    local n = 1
    while p.x[id] do   -- two sessions started in the same second
        n = n + 1
        id = now .. "-" .. key .. "-" .. n
    end
    sess = { c = key, st = start, sc = secs, g = 0, t = 0, n = 0, o = true }
    p.x[id] = sess
    g.logId, g.logDay = id, day
    Touch(p)
    return sess, p
end

-- Copies the work session's numbers in, and puts new worked time into the
-- current hour (only while recording).
local function Update(g)
    if not Recording() then return end
    local sess, p = Session(g)
    local elapsed = GphElapsed(g)
    local step = elapsed - Num(sess.sc)
    if step > 0 and step <= MAX_STEP then
        local cell, cp = Cell(time(), ns.CharKey())
        cell[1] = cell[1] + step
        Touch(cp)
    end
    sess.sc = math.max(Num(sess.sc), elapsed)
    sess.n = Num(g.earned) - Num(g.spent)
    Touch(p)
end

-- Called by GoldPerHour.lua just before a work session stops or resets.
function ns.SalesSessionEnd(g)
    if not ns.db or type(g) ~= "table" then return end
    local ok, err = pcall(function()
        Update(g)
        local sess, p = FindSession(g.logId, g.logDay)
        if sess then
            sess.o = nil
            sess.e = time()   -- real end (start + worked time is earlier if you paused)
            -- Started and stopped within a minute with nothing sold: not kept.
            if Num(sess.sc) < 60 and Num(sess.t) == 0 then p.x[g.logId] = nil end
            Touch(p)
        end
        g.logId, g.logDay, g.asked = nil, nil, nil
        pushNow = true
    end)
    if not ok then ns.ReportError(err) end
end

local function Tick()
    if not ns.db then return end
    local g = Gph()
    if g then Update(g) end
end

ns.On("PLAYER_LOGIN", function()
    DropOld()
    -- Sessions this character left open (the game closed mid-session and the
    -- work session is gone or new) are finished now.
    local g = Gph()
    local key = ns.CharKey()
    for _, p in pairs(Log().own) do
        if type(p) == "table" and type(p.x) == "table" then
            for id, sess in pairs(p.x) do
                if type(sess) == "table" and sess.o and sess.c == key and not (g and g.logId == id) then
                    sess.o = nil
                end
            end
        end
    end
    for day, p in pairs(Log().own) do
        if type(p) == "table" then pushed[day] = Num(p.rev) end
    end
    lastPushAt = GetTime()
    C_Timer.NewTicker(TICK, ns.Safe(Tick))
end)

-- The last minute before logging out or /reload.
ns.On("PLAYER_LOGOUT", function()
    if not ns.db or not Recording() then return end
    local g = Gph()
    local sess = g and FindSession(g.logId, g.logDay)
    if not sess then return end
    -- GoldPerHour.lua has already banked the time (it loads first).
    local step = GphElapsed(g) - Num(sess.sc)
    if step > 0 and step <= MAX_STEP then
        local cell = Cell(time(), ns.CharKey())
        cell[1] = cell[1] + step
    end
    sess.sc = math.max(Num(sess.sc), GphElapsed(g))
    sess.n = Num(g.earned) - Num(g.spent)
end)

---------------------------------------------------------------------------
-- Trade gold. The game closes the trade window before it says "Trade
-- complete", and the amounts read 0 after that, so they're remembered
-- while the window is open. Changing anything in a trade clears both
-- Accept buttons, so what's seen while nobody has accepted is final once
-- someone does (and is then kept, as the slots may empty out).
---------------------------------------------------------------------------
local function GaveFood()
    for slot = 1, 6 do
        local id, name = ns.API.TradePlayerItem(slot)
        if (type(id) == "number" and FOOD[id]) or (type(name) == "string" and name:find("^Conjured ")) then
            return true
        end
    end
    return false
end

local function ReadTrade()
    if not tradeOpen then return end
    if ns.TradePartnerName then tradeName = ns.TradePartnerName() or tradeName end
    if accepted then return end   -- frozen: someone accepted
    local t, p = ns.API.TradeMoney()
    if t then seenTarget = t end
    if p then seenPlayer = p end
    seenFood = GaveFood()
end

ns.On("TRADE_SHOW", function()
    tradeOpen, tradeName, accepted, frozen = true, nil, false, nil
    seenTarget, seenPlayer, seenFood = 0, 0, false
    ReadTrade()
end)
for _, ev in ipairs({ "TRADE_MONEY_CHANGED", "TRADE_UPDATE", "TRADE_TARGET_ITEM_CHANGED",
        "TRADE_PLAYER_ITEM_CHANGED" }) do
    ns.On(ev, ReadTrade)
end
ns.On("TRADE_ACCEPT_UPDATE", function(_, playerAccepted, targetAccepted)
    if not tradeOpen then return end
    local any = playerAccepted == 1 or targetAccepted == 1 or playerAccepted == true or targetAccepted == true
    if not any then
        accepted = false   -- a change cleared the accepts: read again
        ReadTrade()
    elseif not accepted then
        ReadTrade()        -- last read before freezing
        accepted = true
        frozen = { t = seenTarget, p = seenPlayer, food = seenFood }
    end
end)
ns.On("TRADE_CLOSED", function()
    tradeOpen = false
end)

local function IsOwnChar(name)
    local bare = name:gsub("%-.*$", "")
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and (c.name == name or c.name == bare) then return true end
    end
    return false
end

-- A place in the log: { day, char, hour } of one trade.
local function Here(now)
    return { day = DayKey(now), char = ns.CharKey(), hour = tonumber(date("%H", now)) or 0 }
end

-- The cell at a place (nil if it's gone, e.g. after a Reset).
local function CellAt(at)
    local p = Log().own[at.day]
    local hours = type(p) == "table" and type(p.c) == "table" and p.c[at.char]
    local cell = type(hours) == "table" and hours[at.hour]
    if type(cell) ~= "table" then return nil end
    for i = 1, CELL_N do cell[i] = Num(cell[i]) end
    return cell, p
end

-- Adds gold and trades to a service in the cell at a place.
local function CellAdd(at, svc, gold, trades)
    local cell, p = CellAt(at)
    if not cell then return end
    local i = SVC[svc]
    cell[i] = math.max(0, cell[i] + gold)
    cell[i + 1] = math.max(0, cell[i + 1] + trades)
    Touch(p)
end

-- Tip stats at a place: page.v[char][key] = { n jobs, g gold, z paid nothing }.
local function StatAdd(at, key, n, gold, zero)
    local p = Log().own[at.day]
    if type(p) ~= "table" then return end
    FixPage(p)
    local byKey = p.v[at.char]
    if type(byKey) ~= "table" then
        byKey = {}
        p.v[at.char] = byKey
    end
    local s = byKey[key]
    if type(s) ~= "table" then
        local count = 0
        for _ in pairs(byKey) do count = count + 1 end
        if count >= MAX_KEYS then return end
        s = { n = 0, g = 0, z = 0 }
        byKey[key] = s
    end
    s.n = math.max(0, Num(s.n) + n)
    s.g = math.max(0, Num(s.g) + gold)
    s.z = math.max(0, Num(s.z) + zero)
    Touch(p)
end

-- Someone asked (TradeDemand.lua: a whisper naming an enchant, or an
-- enchant you gave them in a trade; Board posts no longer). Counted on the running
-- work session: each person once (sess.a), and once per enchant (sess.d).
-- Who was counted is kept on the character's work session (g.asked, never
-- synced) so a /reload doesn't count them twice.
function ns.SalesNoteAsk(name, tags)
    if not ns.db or not Recording() or type(name) ~= "string" then return end
    local g = Gph()
    if not g or not g.segStart then return end   -- working, not paused
    local ok, err = pcall(function()
        local sess, p = Session(g)
        if type(g.asked) ~= "table" then g.asked = {} end
        local seen = g.asked
        local count = 0
        for _ in pairs(seen) do count = count + 1 end
        local changed = false
        if not seen[name] then
            if count >= MAX_ASKED then return end
            seen[name] = {}
            sess.a = Num(sess.a) + 1
            changed = true
        end
        local mine = type(seen[name]) == "table" and seen[name] or {}
        seen[name] = mine
        if type(sess.d) ~= "table" then sess.d = {} end
        for _, r in ipairs(type(tags) == "table" and tags or {}) do
            if type(r) == "string" then
                local key = r:sub(1, 60)
                if not mine[key] then
                    local nd = 0
                    for _ in pairs(sess.d) do nd = nd + 1 end
                    if sess.d[key] or nd < MAX_ASK_KEYS then
                        mine[key] = true
                        sess.d[key] = Num(sess.d[key]) + 1
                        changed = true
                    end
                end
            end
        end
        if changed then Touch(p) end
    end)
    if not ok then ns.ReportError(err) end
end

-- You corrected what someone asked for (EnchantFix.lua): the running work
-- session counts the right one instead. right: nil when it was none.
function ns.SalesFixAsk(name, wrong, right)
    local g = ns.db and Recording() and Gph()
    local asked = g and g.segStart and type(g.asked) == "table" and g.asked
    if not asked or type(name) ~= "string" then return end
    if not asked[name] then   -- "Bob-Smith" and "Bob Smith" are one person
        for n in pairs(asked) do
            if type(n) == "string" and n:gsub("[%s%-]", ""):lower() == name:gsub("[%s%-]", ""):lower() then name = n; break end
        end
    end
    local mine = asked[name]
    local key = type(wrong) == "string" and wrong:sub(1, 60)
    if type(mine) ~= "table" or not key or not mine[key] then return end
    local sess, p = Session(g)
    mine[key] = nil
    if type(sess.d) == "table" and sess.d[key] then
        local n = Num(sess.d[key]) - 1
        sess.d[key] = n > 0 and n or nil
    end
    Touch(p)
    if right then ns.SalesNoteAsk(name, { right }) end
end

-- Jobs: everything one buyer pays within JOB_TIME of their last trade
-- counts toward the enchants they got, split evenly between them. Gold
-- they sent before the enchant went on moves from Other to Enchants;
-- gold sent after it is added to it. Kept in memory only.
local function Rebalance(job)
    local nE = #job.ench
    if nE == 0 then return end
    local share = math.floor(job.gold / nE)
    for _, e in ipairs(job.ench) do
        local old = e.applied or 0
        if e.applied then
            StatAdd(e.at, e.key, 0, -old, old == 0 and -1 or 0)
        end
        StatAdd(e.at, e.key, 0, share, share == 0 and 1 or 0)
        e.applied = share
    end
end

local function JobFor(name, now)
    local job = jobs[name]
    if not job or now - job.at > JOB_TIME then
        job = { gold = 0, ench = {}, pre = {} }
        jobs[name] = job
    end
    job.at = now
    return job
end

ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if ns.API.IsSecret(a) or ns.API.IsSecret(b) then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE then return end
    local name, food = tradeName, seenFood
    local t, pl = Num(seenTarget), Num(seenPlayer)
    -- The game may clear both accepts as the trade goes through, and a read
    -- then sees an empty window: fall back to what was seen at the accept.
    if frozen and t == 0 and pl == 0 and not food then
        t, pl, food = Num(frozen.t), Num(frozen.p), frozen.food
    end
    local gold = t - pl
    -- Counted once: a repeated message finds nothing left.
    tradeName, seenTarget, seenPlayer, seenFood, accepted, frozen = nil, 0, 0, false, false, nil
    if type(name) ~= "string" or IsOwnChar(name) then return end
    -- Repeat customers (Regulars.lua) count whether or not you're working.
    if ns.RegularsNoteTrade then
        local _, given
        if ns.TradeGivenEnchant then _, given = ns.TradeGivenEnchant() end
        ns.RegularsNoteTrade(name, math.max(0, gold), given ~= nil, food)
    end
    if not Recording() then return end
    local g = Gph()
    if not g or not g.segStart then return end   -- only while working, not paused
    gold = math.max(0, gold)
    -- Which service: an enchant on their item, food/water you gave, a
    -- portal just cast, or other.
    local recipe, shown
    if ns.TradeGivenEnchant then recipe, shown = ns.TradeGivenEnchant() end
    local now = time()
    local portalRecent = lastPortalAt and now - lastPortalAt <= PORTAL_BEFORE
    local svc = "other"
    if shown then
        svc = "ench"
    elseif food then
        svc = "food"
    elseif portalRecent then
        svc = "port"
    end
    local at = Here(now)
    Cell(now, at.char)   -- make sure the cell exists
    local job = JobFor(name, now)
    lastOther = nil
    if svc == "ench" then
        CellAdd(at, "ench", gold, 1)
        -- Gold they sent before this enchant goes with it.
        for _, pre in ipairs(job.pre) do
            CellAdd(pre.at, "other", -pre.gold, 0)
            CellAdd(pre.at, "ench", pre.gold, 0)
            StatAdd(pre.at, "other", -1, -pre.gold, 0)
            job.gold = job.gold + pre.gold
        end
        job.pre = {}
        local key = "e:" .. tostring(recipe or shown):sub(1, 60)
        local e = { at = at, key = key }
        job.ench[#job.ench + 1] = e
        StatAdd(at, key, 1, 0, 0)
        job.gold = job.gold + gold
        Rebalance(job)
    elseif svc == "other" and gold > 0 and #job.ench > 0 and not portalRecent then
        -- Paid after the enchant went on.
        CellAdd(at, "ench", gold, 1)
        job.gold = job.gold + gold
        Rebalance(job)
    else
        CellAdd(at, svc, gold, 1)
        -- A free "other" trade (say, handing over mats) isn't a job.
        if svc ~= "other" or gold > 0 then StatAdd(at, svc, 1, gold, gold == 0 and 1 or 0) end
        if svc == "other" then
            local rec = { at = at, gold = gold, when = now, job = job }
            if gold > 0 then job.pre[#job.pre + 1] = rec end
            lastOther = rec
        end
    end
    local sess, p = Session(g)
    sess.g = Num(sess.g) + gold
    sess.t = Num(sess.t) + 1
    Touch(p)
end)

-- A portal cast right after an "other" trade: they paid first, so that
-- trade was for the portal.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
    if unit ~= "player" or not spellID or ns.API.IsSecret(spellID) then return end
    local portal = PORTALS[tonumber(spellID) or 0]
    if not portal then
        local n = ns.API.SpellName(spellID)
        portal = type(n) == "string" and not ns.API.IsSecret(n) and n:find("^Portal: ") ~= nil
    end
    if not portal then return end
    local now = time()
    lastPortalAt = now
    local o = lastOther
    lastOther = nil
    if not o or now - o.when > PORTAL_AFTER or not ns.db then return end
    -- Not if it has since gone toward an enchant.
    local list = o.job.pre
    local idx
    for i, r in ipairs(list) do if r == o then idx = i end end
    if o.gold > 0 and not idx then return end
    if idx then table.remove(list, idx) end
    CellAdd(o.at, "other", -o.gold, -1)
    CellAdd(o.at, "port", o.gold, 1)
    if o.gold > 0 then StatAdd(o.at, "other", -1, -o.gold, 0) end
    StatAdd(o.at, "port", 1, o.gold, o.gold == 0 and 1 or 0)
end)

---------------------------------------------------------------------------
-- Sync (called by Sync.lua; it checks the link first)
---------------------------------------------------------------------------
-- A page made safe to keep: only known fields, sane sizes and numbers.
local function CleanPage(src)
    if type(src) ~= "table" then return nil end
    local out = { c = {}, x = {} }
    local nChars = 0
    if type(src.c) == "table" then
        for key, hours in pairs(src.c) do
            if type(key) == "string" and #key <= 64 and type(hours) == "table" then
                nChars = nChars + 1
                if nChars > MAX_CHARS then break end
                local cells = {}
                for h, cell in pairs(hours) do
                    h = tonumber(h)
                    if h and h >= 0 and h <= 23 and h == math.floor(h) and type(cell) == "table" then
                        local c = {}
                        for i = 1, CELL_N do c[i] = math.max(0, Num(cell[i])) end
                        c[1] = math.min(c[1], 3600 * 2)
                        cells[h] = c
                    end
                end
                out.c[key] = cells
            end
        end
    end
    out.v = {}
    local nStat = 0
    if type(src.v) == "table" then
        for key, byKey in pairs(src.v) do
            if type(key) == "string" and #key <= 64 and type(byKey) == "table" then
                nStat = nStat + 1
                if nStat > MAX_CHARS then break end
                local clean, n = {}, 0
                for k, st in pairs(byKey) do
                    if type(k) == "string" and #k <= 64 and type(st) == "table" then
                        n = n + 1
                        if n > MAX_KEYS + 1 then break end   -- +1: "poor" isn't capped
                        clean[k] = { n = math.max(0, Num(st.n)), g = math.max(0, Num(st.g)), z = math.max(0, Num(st.z)) }
                    end
                end
                out.v[key] = clean
            end
        end
    end
    local nSess = 0
    if type(src.x) == "table" then
        for id, s in pairs(src.x) do
            if type(id) == "string" and #id <= 90 and type(s) == "table" and type(s.c) == "string" and #s.c <= 64 then
                nSess = nSess + 1
                if nSess > MAX_SESS then break end
                out.x[id] = { c = s.c, st = Num(s.st), sc = math.max(0, Num(s.sc)), g = math.max(0, Num(s.g)),
                    t = math.max(0, Num(s.t)), n = Num(s.n), o = s.o == true or nil,
                    p = math.max(0, Num(s.p)), a = math.max(0, Num(s.a)),
                    e = tonumber(s.e) and Num(s.e) or nil }
                if type(s.d) == "table" then
                    local d, nd = {}, 0
                    for k, v in pairs(s.d) do
                        if type(k) == "string" and #k <= 64 then
                            nd = nd + 1
                            if nd > MAX_ASK_KEYS then break end
                            d[k] = math.max(0, Num(v))
                        end
                    end
                    out.x[id].d = d
                end
            end
        end
    end
    return out
end

-- Days we hold from `account`: { [day] = rev }, sent in HELLO.
function ns.SalesHave(account)
    local have = {}
    local log = ns.db and ns.db.salesLog
    local days = type(log) == "table" and type(log.remote) == "table" and log.remote[account]
    if type(days) == "table" then
        for k, p in pairs(days) do
            if ValidDay(k) and type(p) == "table" then have[k] = Num(p.rev) end
        end
    end
    return have
end

-- Our pages the other side lacks (newest first, at most MAX_FULL; the rest
-- go at the next exchange): { { day, rev, c, x, v }, ... }
function ns.SalesFull(theirHave)
    local out = {}
    local log = ns.db and ns.db.salesLog
    if type(log) ~= "table" or type(log.own) ~= "table" then return out end
    theirHave = type(theirHave) == "table" and theirHave or {}
    local keys = {}
    for k, p in pairs(log.own) do
        if ValidDay(k) and type(p) == "table" and Num(p.rev) > (tonumber(theirHave[k]) or -1) then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys, function(a, b) return a > b end)
    for i = 1, math.min(MAX_FULL, #keys) do
        local p = FixPage(log.own[keys[i]])
        out[#out + 1] = { day = keys[i], rev = Num(p.rev), c = p.c, x = p.x, v = p.v }
    end
    return out
end

-- Pages changed since the last push, every LIVE_EVERY seconds or right
-- after a session ends; nil when there's nothing to send.
function ns.SalesLive()
    if not ns.db or type(ns.db.salesLog) ~= "table" then return nil end
    if not pushNow and GetTime() - lastPushAt < LIVE_EVERY then return nil end
    pushNow, lastPushAt = false, GetTime()
    local out = {}
    for k, p in pairs(Log().own) do
        if ValidDay(k) and type(p) == "table" and Num(p.rev) > Num(pushed[k]) then
            pushed[k] = Num(p.rev)
            FixPage(p)
            out[#out + 1] = { day = k, rev = Num(p.rev), c = p.c, x = p.x, v = p.v }
        end
    end
    return #out > 0 and out or nil
end

-- A SALES message: one whole day page from a linked account.
function ns.SalesMerge(account, msg)
    if not ns.db or type(account) ~= "string" or account == ns.db.accountId or type(msg) ~= "table" then return end
    local day, rev = msg.day, tonumber(msg.rev)
    if not ValidDay(day) or not rev then return end
    if day < DayKey(time() - KEEP_DAYS * 86400) or day > DayKey(time() + 2 * 86400) then return end
    local page = CleanPage(msg)
    if not page then return end
    local log = Log()
    if type(log.remote[account]) ~= "table" then log.remote[account] = {} end
    local held = log.remote[account][day]
    if type(held) == "table" and Num(held.rev) >= rev then return end
    page.rev = rev
    log.remote[account][day] = page
    Changed()
end

---------------------------------------------------------------------------
-- Totals for the tab
---------------------------------------------------------------------------
-- Every page shown: this account's, then linked accounts' (an unlinked
-- account's old copy isn't shown). fn(day, page, accountId or nil).
-- Counts the days of the period picked on the shared bar (ns.Period, in
-- TradeDemand.lua), unless from and/or to (day keys, inclusive) are given:
-- then only those bounds apply (Weekly totals).
local function EachPage(fn, from, to)
    if from == nil and to == nil then
        local p = ns.Period.Get()
        from, to = p.fromDay, p.toDay
    end
    local function In(day)
        return ValidDay(day) and (not from or day >= from) and (not to or day <= to)
    end
    local log = Log()
    for day, p in pairs(log.own) do
        if type(p) == "table" and In(day) then fn(day, FixPage(p), nil) end
    end
    for id, days in pairs(log.remote) do
        if ns.IsLinkedAccount(id) and type(days) == "table" then
            for day, p in pairs(days) do
                if type(p) == "table" and In(day) then fn(day, FixPage(p), id) end
            end
        end
    end
end

-- Monday = 1 .. Sunday = 7 for a day key (worked out at noon so daylight
-- saving can't shift the day).
local rowCache = {}
local function RowOf(key)
    local hit = rowCache[key]
    if hit then return hit end
    local y, m, d = key:match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return nil end
    local ok, t = pcall(time, { year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12 })
    if not ok or not t then return nil end
    local wday = tonumber(date("%w", t))   -- 0 = Sunday
    if not wday then return nil end
    rowCache[key] = (wday + 6) % 7 + 1
    return rowCache[key]
end

local function CharFilter() return type(ns.db.settings.salesChar) == "string" and ns.db.settings.salesChar or nil end
local function SvcFilter()
    local s = ns.db.settings.salesSvc
    return SVC[s] and s or nil
end

-- Gold and trades of a cell for the service filter.
local function CellSales(cell, svc)
    if svc then
        local i = SVC[svc]
        return math.max(0, Num(cell[i])), math.max(0, Num(cell[i + 1]))
    end
    local g, t = 0, 0
    for _, i in pairs(SVC) do
        g, t = g + math.max(0, Num(cell[i])), t + math.max(0, Num(cell[i + 1]))
    end
    return g, t
end

-- Grid, weekday totals and grand total for the filters, plus a per-character
-- table and the characters that have data in the weeks picked.
local function Totals()
    local grid, rows, all = {}, {}, { s = 0, g = 0, t = 0 }
    for r = 1, 7 do
        grid[r] = {}
        rows[r] = { s = 0, g = 0, t = 0 }
        for h = 0, 23 do grid[r][h] = { s = 0, g = 0, t = 0 } end
    end
    local chars = {}   -- charKey -> { s, gold = { ench, port, other }, t, remote }
    local charF, svcF = CharFilter(), SvcFilter()
    if ns.db.settings.salesView == "chars" then charF, svcF = nil, nil end
    EachPage(function(day, p, account)
        local r = RowOf(day)
        if not r then return end
        for key, hours in pairs(p.c) do
            if type(key) == "string" and type(hours) == "table" then
                local ch = chars[key]
                if not ch then
                    ch = { s = 0, t = 0, gold = { ench = 0, port = 0, other = 0, food = 0 }, remote = account ~= nil }
                    chars[key] = ch
                end
                for h, cell in pairs(hours) do
                    h = tonumber(h)
                    if h and h >= 0 and h <= 23 and type(cell) == "table" then
                        local s = math.max(0, Num(cell[1]))
                        ch.s = ch.s + s
                        for svc, i in pairs(SVC) do
                            ch.gold[svc] = ch.gold[svc] + math.max(0, Num(cell[i]))
                            ch.t = ch.t + math.max(0, Num(cell[i + 1]))
                        end
                        if not charF or charF == key then
                            local gold, t = CellSales(cell, svcF)
                            for _, into in ipairs({ grid[r][h], rows[r], all }) do
                                into.s, into.g, into.t = into.s + s, into.g + gold, into.t + t
                            end
                        end
                    end
                end
            end
        end
    end)
    return grid, rows, all, chars
end

local function MetricTrades()
    return ns.db.settings.salesMetric == "trades"
end

-- Gold (copper) or trades per hour worked; nil under minSecs.
local function Rate(x, minSecs)
    if x.s < (minSecs or MIN_RATE_SECS) then return nil end
    local n = MetricTrades() and x.t or x.g
    return n / (x.s / 3600)
end

-- "1,234g", "56s" or "78c": the biggest unit only, so columns stay narrow.
local function Short(copper)
    copper = math.floor(Num(copper))
    if copper >= 10000 then return (ns.FormatMoney(copper - copper % 10000):gsub(" .*$", "")) end
    if copper >= 100 then return (ns.FormatMoney(copper - copper % 100):gsub(" .*$", "")) end
    return ns.FormatMoney(copper)
end

local function RateText(v)
    if not v then return "-" end
    if MetricTrades() then return string.format("%.1f", v) end
    return Short(v)
end

local function HourName(h)
    local suffix = h < 12 and "am" or "pm"
    local n = h % 12
    if n == 0 then n = 12 end
    return n .. suffix
end

local function Duration(secs)
    secs = math.floor(Num(secs))
    local h = math.floor(secs / 3600)
    local m = math.floor((secs % 3600) / 60)
    return string.format("%d:%02d", h, m)
end

-- A character's name (class coloured when known) from its "Realm-Name" key.
local function CharName(key)
    if key == "?" then return "|cff888888(earlier)|r" end
    local c = ns.db.chars[key]
    local name = type(c) == "table" and type(c.name) == "string" and c.name
        or (type(key) == "string" and key:match("%-([^%-]+)$")) or tostring(key)
    if type(c) == "table" and ns.CharFullName then name = ns.CharFullName(c, name) end
    return ns.ClassColored(name, type(c) == "table" and c.class or nil)
end

---------------------------------------------------------------------------
-- Sales tab
---------------------------------------------------------------------------
local function Tip(frame, lines)
    frame:SetScript("OnEnter", function(self)
        local l = lines
        if type(l) == "function" then l = l(self) end
        if not l then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if type(l) == "table" then
            GameTooltip:AddLine(l[1], 1, 0.82, 0)
            for i = 2, #l do GameTooltip:AddLine(l[i], 1, 1, 1, true) end
        else
            GameTooltip:AddLine(l, 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Button(parent, text, width, onClick, tip)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(text)
    b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    b:SetScript("OnClick", ns.Safe(function(self, mouse)
        onClick(self, mouse)
        Changed()
        ns.RefreshSalesPanel()
    end))
    Tip(b, tip)
    ns.Skin.Button(b)
    return b
end

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    ns.Skin.Font(fs)
    return fs
end

local function ClearLog()
    ns.db.salesLog = nil
    pushed = {}
    local g = Gph()
    if g then g.logId, g.logDay, g.asked = nil, nil, nil end
    lastOther = nil
    jobs = {}
    Changed()
end

StaticPopupDialogs["POOGEYTOOLS_RESET_SALES"] = {
    text = "Erase all Sales history on this account for every character, service and week?\n\nThis also clears the copy from your linked account. Its own history stays there and can sync back.",
    button1 = "Erase Sales",
    button2 = "Cancel",
    OnAccept = ns.Safe(function()
        ClearLog()
        ns.Print("sales history cleared on this account.")
        ns.RefreshSalesPanel()
    end),
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

local SVC_NOTE = "With a service picked, gold per hour still divides by all hours worked (time isn't split by service)."
local TILES = { { "hours", "hours" }, { "gold", "trade gold" }, { "rate", "/ hour" }, { "trades", "trades" } }
local TILE_TIPS = {
    hours = { "Hours worked", "Time spent working trade (not paused) in the weeks picked, by the characters picked, on both accounts." },
    gold = { "Trade gold", "Gold buyers put in the trade window in completed trades while you were working "
        .. "(minus any gold you put in), for the service picked. Loot, vendor sales and mail don't count." },
    rate = { "Trade gold per hour worked", "Shows - until 10 minutes have been worked.", SVC_NOTE },
    trades = { "Trades", "Completed trades with other players while you were working, for the service picked." },
}

local function MakeTile(i, id, label)
    local t = ns.Skin.Tile(panel, label)
    t:SetPoint("TOPLEFT", 4 + (i - 1) * (ns.Skin.TILE_W + ns.Skin.TILE_GAP), -26)
    Tip(t, TILE_TIPS[id])
    return t
end

local function CellTip(self)
    local x = self.data
    if not x then return nil end
    local title = self.row and (DAY_NAMES[self.row] .. (self.hour and (" " .. HourName(self.hour) .. " - "
        .. HourName((self.hour + 1) % 24)) or " (whole day)")) or "?"
    local lines = { title }
    if x.s <= 0 then
        lines[#lines + 1] = "You haven't worked at this time in the weeks picked."
        return lines
    end
    lines[#lines + 1] = string.format("Worked: %s (h:mm)", Duration(x.s))
    lines[#lines + 1] = "Trade gold: " .. ns.FormatMoney(math.floor(x.g))
    lines[#lines + 1] = "Trades: " .. x.t
    local gph = x.s >= MIN_RATE_SECS and (x.g / (x.s / 3600)) or nil
    lines[#lines + 1] = "Trade gold per hour: " .. (gph and ns.FormatMoney(math.floor(gph)) or "- (needs 10 minutes)")
    if x.s >= MIN_RATE_SECS then
        lines[#lines + 1] = string.format("Trades per hour: %.1f", x.t / (x.s / 3600))
    end
    if x.s < 2 * 3600 then
        lines[#lines + 1] = "|cffaaaaaaNot much time here yet, so this can swing a lot.|r"
    end
    if SvcFilter() then lines[#lines + 1] = "|cffaaaaaa" .. SVC_NOTE .. "|r" end
    return lines
end

-- Square colour for a rate f of the best rate (0 .. 1): dim green to yellow.
local function HeatColor(f)
    return 0.15 + 0.75 * f, 0.55 + 0.35 * f, 0.15, 0.35 + 0.6 * f
end

local function BuildGrid()
    local grid = CreateFrame("Frame", nil, panel)
    grid:SetPoint("TOPLEFT", 4, -96)
    grid:SetSize(36 + 24 * CELL_W + 100, 14 + 7 * (CELL_H + 1))
    grid.cells, grid.totals, grid.labels = {}, {}, {}
    for h = 0, 23, 3 do
        local fs = Text(grid)
        fs:SetPoint("TOPLEFT", 36 + h * CELL_W, 0)
        fs:SetText(HourName(h))
        fs:SetTextColor(0.6, 0.6, 0.6)
    end
    local headBox = CreateFrame("Frame", nil, grid)
    headBox:SetSize(92, 14)
    headBox:SetPoint("TOPLEFT", 36 + 24 * CELL_W + 8, 0)
    headBox:EnableMouse(true)
    Tip(headBox, function()
        return { "Whole day", (MetricTrades() and "Trades" or "Trade gold") .. " per hour worked on that weekday, "
            .. "then the time worked (in hours). Hover a day for its full numbers." }
    end)
    local head = Text(headBox)
    head:SetPoint("LEFT", 0, 0)
    head:SetText("Whole day")
    head:SetTextColor(0.6, 0.6, 0.6)
    for r = 1, 7 do
        local y = -14 - (r - 1) * (CELL_H + 1)
        local label = Text(grid)
        label:SetPoint("TOPLEFT", 0, y - 2)
        label:SetText(DAY_NAMES[r])
        grid.labels[r] = label
        grid.cells[r] = {}
        for h = 0, 23 do
            local c = CreateFrame("Frame", nil, grid)
            c:SetSize(CELL_W - 1, CELL_H)
            c:SetPoint("TOPLEFT", 36 + h * CELL_W, y)
            c:EnableMouse(true)
            c.tex = c:CreateTexture(nil, "ARTWORK")
            c.tex:SetAllPoints()
            c.tex:SetTexture("Interface\\Buttons\\WHITE8x8")
            c.row, c.hour = r, h
            Tip(c, CellTip)
            grid.cells[r][h] = c
        end
        local t = CreateFrame("Frame", nil, grid)
        t:SetSize(92, CELL_H)
        t:SetPoint("TOPLEFT", 36 + 24 * CELL_W + 8, y)
        t:EnableMouse(true)
        t.text = Text(t)
        t.text:SetPoint("LEFT", 0, 0)
        t.row = r
        Tip(t, CellTip)
        grid.totals[r] = t
    end
    -- A thin white outline on the square for right now.
    local now = CreateFrame("Frame", nil, grid)
    now:SetSize(CELL_W + 1, CELL_H + 2)
    now:SetFrameLevel(grid:GetFrameLevel() + 5)
    for i, e in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
        { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local line = now:CreateTexture(nil, "OVERLAY")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetVertexColor(1, 1, 1, 0.9)
        line:SetPoint(e[1])
        line:SetPoint(e[2])
        if i <= 2 then line:SetHeight(1) else line:SetWidth(1) end
    end
    grid.now = now
    return grid
end

-- Colour key under the grid, and Weekly totals: the last 8 weeks (Tuesday to
-- Monday, like the period bar) for the Character and Service picked. Always
-- 8 weeks: the weeks the period bar counts are lit, and clicking a week
-- picks just that week.
local BuildWeeks, DrawWeeks
do
    local WEEKS = 8
    local WEEK_W, WEEK_H = 76, 48
    local KEY_Y = -96 - (14 + 7 * (CELL_H + 1)) - 6   -- just under the grid

    -- "12/07": numbers, so it reads the same on every client language.
    local function DayLabel(key)
        return ns.Period.KeyDate(key)
    end

    local function BuildKey()
        local key = CreateFrame("Frame", nil, panel)
        key:SetPoint("TOPLEFT", 40, KEY_Y)
        key:SetSize(560, 12)
        local prev
        local function Add(obj, gap)
            if prev then obj:SetPoint("LEFT", prev, "RIGHT", gap, 0) else obj:SetPoint("LEFT", 0, 0) end
            prev = obj
        end
        local function Label(text)
            local fs = Text(key)
            fs:SetText(text)
            fs:SetTextColor(0.6, 0.6, 0.6)
            Add(fs, 4)
            return fs
        end
        local function Swatch(r, g, b, a, gap)
            local t = key:CreateTexture(nil, "ARTWORK")
            t:SetTexture("Interface\\Buttons\\WHITE8x8")
            t:SetVertexColor(r, g, b, a)
            t:SetSize(12, 10)
            Add(t, gap or 2)
        end
        Label("Less")
        for i, f in ipairs({ 0.1, 0.4, 0.7, 1 }) do
            -- HeatColor's 4 values, spelled out: a call in the middle of an
            -- argument list only passes its first value.
            local r, g, b, a = HeatColor(f)
            Swatch(r, g, b, a, i == 1 and 4 or 2)
        end
        key.more = Label("More gold per hour")
        Swatch(0.45, 0.45, 0.5, 0.35, 16)
        Label("worked, no sales")
        Swatch(1, 1, 1, 0.05, 16)
        Label("not worked")
        Label("   outline = now")
        return key
    end

    local function WeekTip(self)
        local w = self.data
        if not w then return nil end
        local lines = { w.title }
        if w.s <= 0 and w.g <= 0 then
            lines[#lines + 1] = "You didn't work this week (for the character and service picked)."
            return lines
        end
        lines[#lines + 1] = string.format("Worked: %.1f hours", w.s / 3600)
        lines[#lines + 1] = "Trade gold: " .. ns.FormatMoney(math.floor(w.g))
        lines[#lines + 1] = "Trades: " .. math.floor(w.t)
        if w.s >= MIN_RATE_SECS then
            lines[#lines + 1] = "Trade gold per hour: " .. ns.FormatMoney(math.floor(w.g / (w.s / 3600)))
            lines[#lines + 1] = string.format("Trades per hour: %.1f", w.t / (w.s / 3600))
        end
        local before = w.prev
        if before and before.g > 0 then
            local pct = math.floor((w.g - before.g) / before.g * 100 + 0.5)
            local col = pct >= 0 and "|cff40ff40+" or "|cffff6060"
            lines[#lines + 1] = "Trade gold vs the week before: " .. col .. pct .. "%|r"
        elseif before and w.g > 0 then
            lines[#lines + 1] = "No trade gold the week before."
        end
        if w.current then lines[#lines + 1] = "|cffaaaaaaThis week isn't over yet.|r" end
        lines[#lines + 1] = "|cffaaaaaaClick to show just this week.|r"
        lines[#lines + 1] = "|cffaaaaaaThe bar shows trade gold, next to the best of these 8 weeks.|r"
        if SvcFilter() then lines[#lines + 1] = "|cffaaaaaa" .. SVC_NOTE .. "|r" end
        return lines
    end

    local function SumTip()
        return { "Weekly totals", "Trade gold for each week (Tuesday to Monday), for the character and service "
            .. "picked, on both accounts. Always the last 8 weeks: the weeks counted above are lit. "
            .. "Click a week to show just that week.",
            "Average week: the finished weeks since you started logging (this week isn't counted)." }
    end

    BuildWeeks = function()
        panel.key = BuildKey()
        local box = CreateFrame("Frame", nil, panel)
        box:SetPoint("TOPLEFT", 4, KEY_Y - 20)
        box:SetSize(WEEKS * WEEK_W, 16 + WEEK_H)
        local headBox = CreateFrame("Frame", nil, box)
        headBox:SetPoint("TOPLEFT", 0, 0)
        headBox:SetSize(WEEKS * WEEK_W, 14)
        headBox:EnableMouse(true)
        Tip(headBox, SumTip)
        box.head = Text(headBox, ns.Skin.HEAD_SMALL)
        box.head:SetPoint("LEFT", 0, 0)
        box.head:SetText("Weekly totals")
        box.sum = Text(headBox)
        box.sum:SetPoint("LEFT", box.head, "RIGHT", 12, 0)
        box.cells = {}
        for i = 1, WEEKS do
            local c = CreateFrame("Frame", nil, box)
            c:SetSize(WEEK_W - 4, WEEK_H)
            c:SetPoint("TOPLEFT", (i - 1) * WEEK_W, -16)
            c:EnableMouse(true)
            c.bg = c:CreateTexture(nil, "BACKGROUND")
            c.bg:SetAllPoints()
            c.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
            c.bg:SetVertexColor(1, 1, 1, 0.06)
            c.fill = c:CreateTexture(nil, "ARTWORK")
            c.fill:SetTexture("Interface\\Buttons\\WHITE8x8")
            c.fill:SetVertexColor(0.9, 0.75, 0.3, 0.8)
            c.fill:SetHeight(3)
            c.fill:SetPoint("BOTTOMLEFT")
            c.edge = c:CreateTexture(nil, "ARTWORK")
            c.edge:SetTexture("Interface\\Buttons\\WHITE8x8")
            c.edge:SetVertexColor(0.9, 0.75, 0.3, 0.9)
            c.edge:SetWidth(2)
            c.edge:SetPoint("TOPLEFT")
            c.edge:SetPoint("BOTTOMLEFT")
            -- Three short lines, so each fits the larger skinned font:
            -- the week, its trade gold, its hours.
            c.top = Text(c)
            c.top:SetPoint("TOPLEFT", 6, -4)
            c.gold = Text(c)
            c.gold:SetPoint("TOPLEFT", 6, -18)
            c.hours = Text(c)
            c.hours:SetPoint("TOPLEFT", 6, -30)
            Tip(c, WeekTip)
            c:SetScript("OnMouseUp", ns.Safe(function(self)
                if self.key then ns.Period.Set(self.key) end
            end))
            box.cells[i] = c
        end
        return box
    end

    -- The first day (a Tuesday) and last day of each week, newest first.
    -- One extra week for "vs the week before".
    local function WeekStarts()
        local now = ns.Period.WeekKey()
        local starts = {}
        for i = 1, WEEKS + 1 do
            local key = ns.Period.ShiftKey(now, 1 - i)
            starts[i] = { key = key, last = ns.Period.ShiftDays(key, 6) }
        end
        return starts
    end

    DrawWeeks = function()
        local box = panel.weeks
        local period = ns.Period.Get()
        local starts = WeekStarts()
        local weeks = {}
        for i = 1, WEEKS + 1 do weeks[i] = { s = 0, g = 0, t = 0 } end
        local first   -- the first day with any work logged (for the average)
        local charF, svcF = CharFilter(), SvcFilter()
        EachPage(function(day, p)
            local i
            for j = 1, WEEKS + 1 do
                if day >= starts[j].key then
                    i = j
                    break
                end
            end
            if not i then return end
            local w = weeks[i]
            for key, hours in pairs(p.c) do
                if type(key) == "string" and type(hours) == "table" and (not charF or charF == key) then
                    for h, cell in pairs(hours) do
                        h = tonumber(h)
                        if h and h >= 0 and h <= 23 and type(cell) == "table" then
                            local s = math.max(0, Num(cell[1]))
                            local gold, t = CellSales(cell, svcF)
                            w.s, w.g, w.t = w.s + s, w.g + gold, w.t + t
                            if s > 0 and (not first or day < first) then first = day end
                        end
                    end
                end
            end
        end, starts[WEEKS + 1].key)
        -- Also look before the strip for the first logged day, so an older
        -- history counts every finished week in the average.
        if first then
            EachPage(function(day, p)
                if day >= first then return end
                for key, hours in pairs(p.c) do
                    if type(key) == "string" and type(hours) == "table" and (not charF or charF == key) then
                        for _, cell in pairs(hours) do
                            if type(cell) == "table" and Num(cell[1]) > 0 then
                                first = day
                                return
                            end
                        end
                    end
                end
            end, "0000-00-00")
        end
        local top = 0
        for i = 1, WEEKS do top = math.max(top, weeks[i].g) end
        -- Only weeks since you started logging: an empty week from before
        -- that is noise. This week always shows.
        local shown = 1
        for i = 2, WEEKS do
            if first and first <= starts[i].last then shown = i end
        end
        for slot = 1, WEEKS do box.cells[slot]:SetShown(slot <= shown) end
        for i = 1, shown do
            local w = weeks[i]
            local c = box.cells[shown - i + 1]   -- oldest on the left
            w.current = i == 1
            w.prev = (i < shown) and weeks[i + 1] or nil   -- none before logging began
            w.title = (i == 1 and "This week" or (i == 2 and "Last week" or "Week")) .. ": "
                .. DayLabel(starts[i].key) .. " - " .. DayLabel(starts[i].last)
            c.data, c.key = w, starts[i].key
            c.top:SetText(i == 1 and "This week" or (i == 2 and "Last week" or DayLabel(starts[i].key)))
            if i == 1 then c.top:SetTextColor(1, 0.82, 0) else c.top:SetTextColor(0.6, 0.6, 0.6) end
            -- Weeks the period bar counts: edge and a brighter box.
            local counted = ns.Period.Contains(starts[i].key, period)
            c.edge:SetShown(counted)
            c.bg:SetVertexColor(1, 1, 1, counted and 0.12 or 0.04)
            if w.s > 0 or w.g > 0 then
                c.gold:SetText(Short(w.g))
                c.hours:SetText("|cff999999" .. string.format("%.1f h", w.s / 3600) .. "|r")
            else
                c.gold:SetText("|cff555555-|r")
                c.hours:SetText("")
            end
            if top > 0 and w.g > 0 then
                c.fill:SetWidth(math.max(1, (WEEK_W - 4) * w.g / top))
                c.fill:Show()
            else
                c.fill:Hide()
            end
        end
        -- Summary: this week so far, last week, the average finished week.
        local sum, n = 0, 0
        for i = 2, WEEKS do
            -- A week counts once logging had started by its Sunday.
            if first and first <= starts[i].last then
                sum, n = sum + weeks[i].g, n + 1
            end
        end
        if not first then
            box.sum:SetText("|cff888888Nothing worked in the last 8 weeks.|r")
            return
        end
        local parts = { "This week: " .. Short(weeks[1].g) .. " so far" }
        if shown >= 2 then parts[#parts + 1] = "Last week: " .. Short(weeks[2].g) end
        -- With one finished week the average is just last week again.
        if n > 1 then parts[#parts + 1] = "Average week: " .. Short(sum / n) end
        box.sum:SetText(table.concat(parts, "     "))
    end
end

-- Enchants view sorting: the column picked (settings.salesSort) and its
-- direction (salesSortAsc; names A-Z first, numbers biggest first).
local SELL_SORTS = { name = true, sold = true, gold = true, avg = true, asked = true, change = true, nopay = true }
local function SellSort()
    local s = ns.db.settings.salesSort
    return SELL_SORTS[s] and s or "sold"
end
local function SellAsc()
    local a = ns.db.settings.salesSortAsc
    if a == nil then return SellSort() == "name" end
    return a == true
end
local function SellSortBy(key)
    local s = ns.db.settings
    if SellSort() == key then
        s.salesSortAsc = not SellAsc()
    else
        s.salesSort, s.salesSortAsc = key, nil
    end
    Changed()
    ns.RefreshSalesPanel()
end
local SORT_HINT = "Click to sort by this; click again to reverse."

-- A scrolling table (Sessions, Characters, Enchants).
-- cols: { { title, width, tip, sort key (clickable header) }, ... }
local function BuildList(cols, emptyText, scrollName, top)
    local box = CreateFrame("Frame", nil, panel)
    box:SetPoint("TOPLEFT", 4, top or -80)
    box:SetPoint("BOTTOMRIGHT", -4, 0)
    box.cols = cols
    box.heads = {}
    local x = 0
    for c, col in ipairs(cols) do
        local h = CreateFrame("Frame", nil, box)
        box.heads[c] = h
        h:SetSize(col[2], 14)
        h:SetPoint("TOPLEFT", x, 0)
        local fs = Text(h, ns.Skin.HEAD_SMALL)
        fs:SetPoint("LEFT", 0, 0)
        fs:SetText(col[1])
        h.fs = fs
        if col[4] then
            h.sortKey = col[4]
            h:EnableMouse(true)
            h:SetScript("OnMouseUp", ns.Safe(function(self) SellSortBy(self.sortKey) end))
            Tip(h, { col[1], col[3] or "", SORT_HINT })
        elseif col[3] then
            h:EnableMouse(true)
            Tip(h, col[3])
        end
        x = x + col[2]
    end
    -- Named: some versions of this template look up "<name>ScrollBar".
    box.scroll = CreateFrame("ScrollFrame", scrollName, box, "UIPanelScrollFrameTemplate")
    box.scroll:SetPoint("TOPLEFT", 0, -16)
    box.scroll:SetPoint("BOTTOMRIGHT", -22, 0)
    box.content = CreateFrame("Frame", nil, box.scroll)
    box.content:SetSize(x, 1)
    box.scroll:SetScrollChild(box.content)
    ns.Skin.Scroll(box.scroll)
    box.rows = {}
    box.empty = Text(box)
    box.empty:SetPoint("TOPLEFT", 0, -20)
    box.empty:SetText("|cff888888" .. emptyText .. "|r")
    return box
end

local function ListRow(box, i)
    local row = box.rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, box.content)
    row:SetSize(box.content:GetWidth(), ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row.cells = {}
    local x = 0
    for c, col in ipairs(box.cols) do
        local fs = Text(row)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(col[2] - 4)
        row.cells[c] = fs
        x = x + col[2]
    end
    box.rows[i] = row
    return row
end

-- Places the header and the cells of every row, leaving out the columns in
-- `hide` ({ [column number] = true }), so a column that's all zeros takes
-- no room. Only re-anchors when the hidden set or the row count changed.
local function LayoutCols(box, hide)
    local key = #box.rows .. ":"
    for c in ipairs(box.cols) do key = key .. (hide[c] and "0" or "1") end
    if box.layoutKey == key then return end
    box.layoutKey = key
    local x = 0
    for c, col in ipairs(box.cols) do
        local show = not hide[c]
        local h = box.heads[c]
        h:SetShown(show)
        if show then
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", x, 0)
        end
        for _, row in ipairs(box.rows) do
            local fs = row.cells[c]
            fs:SetShown(show)
            if show then
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", x, 0)
            end
        end
        if show then x = x + col[2] end
    end
end

local function FinishList(box, n, hide)
    LayoutCols(box, hide or {})
    for i = n + 1, #box.rows do box.rows[i]:Hide() end
    box.content:SetHeight(math.max(1, n * ROW_H))
    box.empty:SetShown(n == 0)
end

-- "Enchant Weapon - Crusader" -> "Weapon: Crusader".
local function EnchantName(text)
    local slot, effect = text:match("^Enchant (.-) %- (.+)$")
    if slot then return slot .. ": " .. effect end
    return (text:gsub("^Enchant ", ""))
end

local SESSION_COLS = { { "Day", 66 }, { "Time", 100 }, { "Character", 78 },
    { "Worked", 50, "Time worked (hours:minutes), not counting pauses. The Time column shows when "
        .. "the session started and stopped, pauses included." },
    { "Asks", 40, "Different people who whispered you naming an enchant, or got one from you, during the "
        .. "session. Hover a row to see which enchants. Sessions from before 16 Dec 2026 also counted Board posts." },
    { "Trade gold", 70, "All services together (sessions aren't split by service)." }, { "Trades", 46 },
    { "Poor", 40, "How many times you clicked Poor (the old no-tip whisper) during the session." },
    { "Net", 72, "All gold in minus gold out during the session: loot, vendor, repairs and trades." },
    { "Gold / h", 66, "Trade gold per hour worked in the session." } }
-- Widths sized for the larger skinned font. The Account column stays in the
-- list (so cell numbers don't move) but is always hidden: a character from
-- the linked account gets an "(other)" tag after its name instead.
local CHAR_COLS = { { "Character", 130 }, { "Account", 4 }, { "Hours", 54, "Hours worked (not paused) in the weeks picked." },
    { "Enchants", 72 }, { "Portals", 64 }, { "Food", 54, "Conjured food and water you traded." },
    { "Other", 60, "Trades with no enchant, portal or food: tips, mats and so on." },
    { "Total", 70, "All trade gold." }, { "Trades", 58 },
    { "Gold / h", 66, "All trade gold per hour worked on that character." } }
-- Enchants: one flat list, sorted by the header clicked.
local SELL_COLS = { { "Enchant / service", 200, "Every enchant you sold or were asked for, plus Portals, "
        .. "Food & water and Other, in one list.", "name" },
    { "Sold", 50, "Jobs done: each enchant counts once (a buyer's trades within 15 minutes are one job); "
        .. "each portal, food or other trade counts once.", "sold" },
    { "Gold", 66, "All gold paid for it.", "gold" },
    { "Avg", 62, "Average gold per job.", "avg" },
    { "Asked", 54, "People who whispered you for it or got it from you, added up week by week (each person counts "
        .. "once a week; Board posts don't count). Asks are kept for "
        .. "26 weeks, so with All this covers those. Hidden when a character is picked (asks aren't per character).",
        "asked" },
    { "Change", 62, "Asked now minus asked in the same number of weeks just before. A week that isn't over yet "
        .. "usually looks lower. Hidden when there's nothing before to compare with.", "change" },
    { "No pay", 58, "Share of jobs where they paid nothing.", "nopay" } }

local VIEWS = { grid = true, sessions = true, chars = true, tips = true, customers = true }
local function View()
    local v = ns.db.settings.salesView
    return VIEWS[v] and v or "grid"
end

-- The characters to cycle through: those with data in the weeks picked, sorted.
local function CharList(chars)
    local list = {}
    for key in pairs(chars) do list[#list + 1] = key end
    table.sort(list)
    return list
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    panel.bg = panel:CreateTexture(nil, "BACKGROUND")
    panel.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    panel.bg:SetVertexColor(ns.Skin.Color("window"))
    panel.bg:SetAllPoints()

    -- Top line: views, Gold / hour (Best times only), Record, Reset.
    panel.viewGrid = Button(panel, "Best times", 76, function()
        ns.db.settings.salesView = nil
    end, "Show which days and hours you made the most per hour worked.")
    panel.viewGrid:SetPoint("TOPLEFT", 4, 0)
    panel.viewList = Button(panel, "Sessions", 66, function()
        ns.db.settings.salesView = "sessions"
    end, "Show each time you worked: when, on which character, how long and what you made.")
    panel.viewList:SetPoint("LEFT", panel.viewGrid, "RIGHT", 2, 0)
    panel.viewChars = Button(panel, "Characters", 76, function()
        ns.db.settings.salesView = "chars"
    end, "Show each character on both accounts: hours worked and trade gold per service.")
    panel.viewChars:SetPoint("LEFT", panel.viewList, "RIGHT", 2, 0)
    panel.viewTips = Button(panel, "Enchants", 76, function()
        ns.db.settings.salesView = "tips"
    end, "Show every enchant (and portals, food and other trades) in one list: how many you sold, gold, "
        .. "average per job, how many asked and how often they paid nothing, with what buyers ask for week by week below.")
    panel.viewTips:SetPoint("LEFT", panel.viewChars, "RIGHT", 2, 0)
    panel.viewCust = Button(panel, "Customers", 74, function()
        ns.db.settings.salesView = "customers"
    end, "Show your repeat customers on both accounts: visits, gold paid, gold per visit, no-tips and last seen.")
    panel.viewCust:SetPoint("LEFT", panel.viewTips, "RIGHT", 2, 0)

    panel.metric = Button(panel, "Gold / hour", 96, function()
        ns.db.settings.salesMetric = (not MetricTrades()) and "trades" or nil
    end, "Switch the colours and Best times between trade gold per hour and trades per hour.")
    panel.metric:SetPoint("LEFT", panel.viewCust, "RIGHT", 8, 0)

    local rec = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    rec:SetSize(22, 22)
    rec:SetPoint("LEFT", panel.viewCust, "RIGHT", 112, 0)
    rec.text = Text(panel)
    rec.text:SetPoint("LEFT", rec, "RIGHT", 2, 0)
    rec.text:SetText("Record")
    rec:SetScript("OnClick", ns.Safe(function(self)
        ns.db.settings.salesOff = (not self:GetChecked()) and true or nil
        Changed()
        ns.RefreshSalesPanel()
    end))
    Tip(rec, "Log your working time and trade gold on this account. Untick to stop logging (history is kept).")
    ns.Skin.Check(rec)
    panel.rec = rec

    panel.reset = Button(panel, "Reset...", 66, function()
        StaticPopup_Show("POOGEYTOOLS_RESET_SALES")
    end, "Review and confirm before erasing all Sales history on this account, including weeks outside these filters.")
    panel.reset:SetPoint("TOPRIGHT", -4, 0)

    panel.tiles = {}
    for i, t in ipairs(TILES) do panel.tiles[t[1]] = MakeTile(i, t[1], t[2]) end
    panel.off = Text(panel)
    panel.off:SetPoint("LEFT", panel.tiles.trades, "RIGHT", 10, 0)
    panel.off:SetText("|cffff6060Recording is off|r")

    -- The weeks counted (ns.Period, TradeDemand.lua), then the filters:
    -- character and service.
    panel.period = ns.Period.Bar(panel)
    panel.period:SetPoint("TOPLEFT", 4, -58)
    local function PickFilter(button, choices, setting)
        ns.Skin.Choose(button, choices, function(value)
            ns.db.settings[setting] = value
            Changed()
            ns.RefreshSalesPanel()
        end)
    end
    panel.charBtn = Button(panel, "All characters", 140, function(self)
        local cur = CharFilter()
        local choices = { { "All characters", nil, not cur } }
        for _, k in ipairs(panel.charList or {}) do
            choices[#choices + 1] = { CharName(k), k, k == cur }
        end
        PickFilter(self, choices, "salesChar")
    end, "Choose a character from either account with data in these weeks, or show everyone.")
    panel.charBtn:SetPoint("TOPLEFT", 4 + panel.period.width + 4, -58)
    panel.svcBtn = Button(panel, "All services", 116, function(self)
        local choices = {}
        for i, s in ipairs(SVC_LIST) do choices[i] = { s[2], s[1], s[1] == SvcFilter() } end
        PickFilter(self, choices, "salesSvc")
    end, { "Choose a service", SVC_NOTE, "Session rows show whole sessions. The totals above follow the service filter." })
    panel.svcBtn:SetPoint("LEFT", panel.charBtn, "RIGHT", 4, 0)
    ns.Skin.ChoiceButton(panel.charBtn)
    ns.Skin.ChoiceButton(panel.svcBtn)

    -- Best times view.
    panel.best = Text(panel)
    panel.best:SetPoint("TOPLEFT", 4, -82)
    panel.best:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
    panel.grid = BuildGrid()
    panel.weeks = BuildWeeks()

    panel.list = BuildList(SESSION_COLS,
        "No sessions in these weeks. Click Clock in in Conversations (/poogey in) to begin one.",
        "PoogeyToolsSalesSessionScroll")
    panel.chars = BuildList(CHAR_COLS, "No characters worked in these weeks.", "PoogeyToolsSalesCharScroll")
    panel.tips = BuildList(SELL_COLS, "Nothing sold or asked for in these weeks.", "PoogeyToolsSalesTipScroll", -98)
    panel.tipLine = Text(panel)
    panel.tipLine:SetPoint("TOPLEFT", 4, -82)
    panel.tipLine:SetPoint("RIGHT", panel, "RIGHT", -4, 0)
    -- What people ask for, week by week (TradeDemand.lua), under the table.
    if ns.CreateDemandChart then
        panel.asks = ns.CreateDemandChart(panel)
        panel.asks:SetPoint("BOTTOMLEFT", 0, 0)
        panel.asks:SetPoint("BOTTOMRIGHT", 0, 0)
        panel.asks:Hide()
    end

    -- Customers view: your repeat customers (Regulars.lua).
    if ns.CreateRegularsList then
        panel.regs = ns.CreateRegularsList(panel)
        panel.regs:SetPoint("TOPLEFT", 4, -26)
        panel.regs:SetPoint("BOTTOMRIGHT", -4, 0)
    end

    ns.Skin.Fonts(panel, 2)
    rec:SetHitRectInsets(0, -(rec.text:GetStringWidth() + 4), 0, 0)
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    if panel.regs then
        for _, t in pairs(panel.regs.tiles) do ns.Skin.Font(t.num, 16) end
    end
end

local function DrawGrid(grid, rows)
    local best, top = {}, 0
    for r = 1, 7 do
        for h = 0, 23 do
            local x = grid[r][h]
            local v = Rate(x)
            if v and v > top then top = v end
            if x.s >= MIN_BEST_SECS then best[#best + 1] = { r = r, h = h, v = Rate(x, MIN_BEST_SECS) } end
        end
    end
    for r = 1, 7 do
        for h = 0, 23 do
            local c = panel.grid.cells[r][h]
            local x = grid[r][h]
            c.data = x
            local v = Rate(x)
            if v and top > 0 and v > 0 then
                c.tex:SetVertexColor(HeatColor(v / top))
            elseif x.s > 0 then
                c.tex:SetVertexColor(0.45, 0.45, 0.5, 0.35)   -- worked, nothing sold / too little time
            else
                c.tex:SetVertexColor(1, 1, 1, 0.05)           -- never worked here
            end
        end
        local t = panel.grid.totals[r]
        t.data = rows[r]
        local secs = rows[r].s
        if secs <= 0 then
            t.text:SetText("|cff555555-|r")
        elseif secs < MIN_RATE_SECS then
            t.text:SetText("|cff888888under 10 min|r")
        else
            t.text:SetText(RateText(Rate(rows[r])) .. "/h  |cff999999" .. string.format("%.1fh", secs / 3600) .. "|r")
        end
        -- Weekdays you never worked (in the weeks picked) are dimmed.
        local shade = secs > 0 and 1 or 0.45
        panel.grid.labels[r]:SetTextColor(shade, shade, shade)
    end
    -- Outline the square for right now.
    local nowRow, nowHour = RowOf(DayKey(time())), tonumber(date("%H"))
    local nowCell = nowRow and nowHour and panel.grid.cells[nowRow][nowHour]
    if nowCell then
        panel.grid.now:ClearAllPoints()
        panel.grid.now:SetPoint("CENTER", nowCell, "CENTER")
        panel.grid.now:Show()
    else
        panel.grid.now:Hide()
    end
    if panel.key then panel.key.more:SetText(MetricTrades() and "More trades per hour" or "More gold per hour") end
    local unit = MetricTrades() and "trades" or "gold"
    table.sort(best, function(a, b)
        if a.v ~= b.v then return a.v > b.v end
        if a.r ~= b.r then return a.r < b.r end
        return a.h < b.h
    end)
    local parts = {}
    for i = 1, math.min(3, #best) do
        local b = best[i]
        if b.v <= 0 then break end
        parts[#parts + 1] = "|cffffffff" .. DAY_NAMES[b.r] .. " " .. HourName(b.h) .. "|r " .. RateText(b.v) .. "/h"
    end
    local label = "|cffffffffBest " .. unit .. " per hour:|r "
    if #parts > 0 then
        panel.best:SetText(label .. table.concat(parts, "   "))
    else
        panel.best:SetText(label .. "|cff888888needs 30 minutes worked in an hour slot with a sale|r")
    end
end

-- Hovering a session: who asked for what during it.
local function SessionTip(row)
    local s = row.sess
    if type(s) ~= "table" then return nil end
    local lines = { "Asked during this session" }
    local asked = math.floor(Num(s.a))
    if asked == 0 then
        lines[#lines + 1] = "Nobody asked for an enchant (or this session is from before asks were counted)."
        return lines
    end
    lines[#lines + 1] = asked .. (asked == 1 and " person" or " people") .. " asked."
    local list = {}
    if type(s.d) == "table" then
        for k, v in pairs(s.d) do
            if type(k) == "string" and Num(v) > 0 then list[#list + 1] = { k = k, n = Num(v) } end
        end
    end
    table.sort(list, function(x, y)
        if x.n ~= y.n then return x.n > y.n end
        return x.k < y.k
    end)
    for i = 1, math.min(10, #list) do
        lines[#lines + 1] = EnchantName(list[i].k) .. ": " .. math.floor(list[i].n)
    end
    if #list == 0 then lines[#lines + 1] = "None of them named an enchant (a Board post, before 16 Dec 2026)." end
    return lines
end

local function DrawSessions()
    local box = panel.list
    local cur = Gph()
    local curId = cur and cur.logId
    local charF = CharFilter()
    local list = {}
    EachPage(function(_, p, account)
        for id, s in pairs(p.x) do
            if type(s) == "table" and type(s.c) == "string" and tonumber(s.st) and (not charF or s.c == charF) then
                list[#list + 1] = { id = id, s = s, remote = account ~= nil }
            end
        end
    end)
    table.sort(list, function(a, b) return Num(a.s.st) > Num(b.s.st) end)
    local n, anyAsk, anyPoor = 0, false, false
    for _, e in ipairs(list) do
        if n >= 200 then break end
        n = n + 1
        local s = e.s
        local row = ListRow(box, n)
        local c = row.cells
        local start = Num(s.st)
        local secs = Num(s.sc)
        local running = s.o and not e.remote and e.id == curId
        c[1]:SetText(date("%a %m/%d", start))
        -- The real end when known; older sessions only have start + worked time.
        local stop = (tonumber(s.e) and Num(s.e) >= start and Num(s.e) <= start + 2 * 86400) and Num(s.e)
            or (start + secs)
        local endText = running and "|cff00ff00now|r"
            or (s.o and "|cffaaaaaa?|r" or date("%H:%M", stop))
        c[2]:SetText(date("%H:%M", start) .. " - " .. endText)
        c[3]:SetText(CharName(s.c))
        c[4]:SetText(Duration(secs))
        c[5]:SetText(tostring(math.floor(Num(s.a))))
        if Num(s.a) >= 1 then anyAsk = true end
        c[6]:SetText(Short(s.g))
        c[7]:SetText(tostring(math.floor(Num(s.t))))
        local poorN = math.floor(Num(s.p))
        if poorN > 0 then anyPoor = true end
        c[8]:SetText(poorN > 0 and ("|cffff6060" .. poorN .. "|r") or "0")
        local net = Num(s.n)
        c[9]:SetText(net < 0 and ("|cffff6060-|r" .. Short(-net)) or Short(net))
        c[10]:SetText(secs >= MIN_RATE_SECS and Short(Num(s.g) / (secs / 3600)) or "-")
        row.sess = s
        if not row.hasTip then
            row.hasTip = true
            row:EnableMouse(true)
            Tip(row, SessionTip)
        end
        row:Show()
    end
    -- Asks and Poor only show when some session in the list has one.
    FinishList(box, n, { [5] = not anyAsk, [8] = not anyPoor })
end

local function DrawChars(chars)
    local box = panel.chars
    local list = CharList(chars)
    table.sort(list, function(a, b)
        local ga = chars[a].gold.ench + chars[a].gold.port + chars[a].gold.other + chars[a].gold.food
        local gb = chars[b].gold.ench + chars[b].gold.port + chars[b].gold.other + chars[b].gold.food
        if ga ~= gb then return ga > gb end
        return a < b
    end)
    local anyPort, anyFood = false, false
    for n, key in ipairs(list) do
        local ch = chars[key]
        if ch.gold.port > 0 then anyPort = true end
        if ch.gold.food > 0 then anyFood = true end
        local row = ListRow(box, n)
        local c = row.cells
        local total = ch.gold.ench + ch.gold.port + ch.gold.other + ch.gold.food
        c[1]:SetText(CharName(key) .. (ch.remote and " |cff66bbff(other)|r" or ""))
        c[2]:SetText("")
        c[3]:SetText(string.format("%.1f", ch.s / 3600))
        c[4]:SetText(Short(ch.gold.ench))
        c[5]:SetText(Short(ch.gold.port))
        c[6]:SetText(Short(ch.gold.food))
        c[7]:SetText(Short(ch.gold.other))
        c[8]:SetText("|cffffffff" .. Short(total) .. "|r")
        c[9]:SetText(tostring(math.floor(ch.t)))
        c[10]:SetText(ch.s >= MIN_RATE_SECS and Short(total / (ch.s / 3600)) or "-")
        row:Show()
    end
    -- Portals and Food only show when some character in the list sold one.
    FinishList(box, #list, { [2] = true, [5] = not anyPort, [6] = not anyFood })
end

-- Tip stats for the filters: { [key] = { n, g, z } } and the overall sums.
local function TipStats()
    local out, all = {}, { n = 0, g = 0, z = 0, poor = 0 }
    local charF, svcF = CharFilter(), SvcFilter()
    EachPage(function(_, p)
        for charKey, byKey in pairs(p.v) do
            if type(byKey) == "table" and (not charF or charKey == charF) then
                if type(byKey.poor) == "table" then all.poor = all.poor + math.max(0, Num(byKey.poor.n)) end
                for key, st in pairs(byKey) do
                    local svc = type(key) == "string" and (key:find("^e:") and "ench" or (SVC[key] and key))
                    if svc and type(st) == "table" and (not svcF or svcF == svc) then
                        local o = out[key]
                        if not o then
                            o = { n = 0, g = 0, z = 0, svc = svc }
                            out[key] = o
                        end
                        local n, g, z = math.max(0, Num(st.n)), math.max(0, Num(st.g)), math.max(0, Num(st.z))
                        o.n, o.g, o.z = o.n + n, o.g + g, o.z + z
                        all.n, all.g, all.z = all.n + n, all.g + g, all.z + z
                    end
                end
            end
        end
    end)
    return out, all
end

-- Asked now against the weeks before.
local function ChangeText(o)
    if (o.before or 0) == 0 and o.asked > 0 then return "|cff60c060new|r" end
    if o.change > 0 then return "|cff60c060+" .. math.floor(o.change) .. "|r" end
    if o.change < 0 then return "|cffe07070" .. math.floor(o.change) .. "|r" end
    return "|cff8888880|r"
end

-- Rows on Enchants can be clicked: an enchant's row charts it below.
local function EnchantRow(box, n)
    local row = ListRow(box, n)
    if row.sel then return row end
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.sel:SetVertexColor(0.45, 0.6, 0.9, 0.25)
    row.hl = row:CreateTexture(nil, "BACKGROUND")
    row.hl:SetAllPoints()
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:Hide()
    row:EnableMouse(true)
    row:SetScript("OnMouseUp", ns.Safe(function(self)
        if not self.recipe or not ns.DemandChart then return end
        ns.DemandChart(ns.DemandCharted() ~= self.recipe and self.recipe or nil)
    end))
    Tip(row, function(self) return self.tip end)
    row:HookScript("OnEnter", function(self) self.hl:Show() end)
    row:HookScript("OnLeave", function(self) self.hl:Hide() end)
    return row
end

-- Enchants: every enchant and service in one list, sorted by the column
-- picked (SellSort). Enchants people asked for (TradeDemand.lua, same weeks)
-- but you never sold show with Sold 0, so the bottom of the list means
-- something. Asks are joined on the recipe name only; an enchant the trade
-- window named differently just shows as its own row.
local function DrawTips()
    local box = panel.tips
    local stats, all = TipStats()
    local charF, svcF = CharFilter(), SvcFilter()
    -- Asks are counted for the whole account, so not with a character picked.
    local asked, before
    if not charF and (not svcF or svcF == "ench") and ns.DemandTotals then
        local p = ns.Period.Get()
        asked = ns.DemandTotals(p.from, p.to)
        before = asked and ns.DemandBefore and ns.DemandBefore(p) or nil
    end
    local list, byKey = {}, {}
    for key, o in pairs(stats) do
        if o.n > 0 then
            o.key = key
            list[#list + 1] = o
            byKey[key] = o
        end
    end
    if type(asked) == "table" then
        for recipe, e in pairs(asked) do
            local n = type(e) == "table" and Num(e.n) or 0
            if type(recipe) == "string" and n > 0 then
                local key = "e:" .. recipe:sub(1, 60)
                local o = byKey[key]
                if not o and (not svcF or svcF == "ench") then
                    o = { n = 0, g = 0, z = 0, svc = "ench", key = key }
                    byKey[key] = o
                    list[#list + 1] = o
                end
                if o then
                    o.asked, o.given = (o.asked or 0) + n, (o.given or 0) + Num(e.g)
                    o.recipe = recipe
                    local b = before and before[recipe]
                    o.before = (o.before or 0) + (type(b) == "table" and Num(b.n) or 0)
                end
            end
        end
    else
        asked = nil
    end
    -- Sort values: a missing one (no jobs, or a service with no asks) is -1.
    for _, o in ipairs(list) do
        o.label = o.svc == "ench" and EnchantName(o.key:sub(3)) or (SVC_NAME[o.svc] or o.key)
        o.name = o.label:lower()
        o.sold, o.gold = o.n, o.g
        o.avg = o.n > 0 and o.g / o.n or -1
        o.nopay = o.n > 0 and o.z / o.n or -1
        if asked and o.svc == "ench" then o.asked = o.asked or 0 end
        o.askedV = o.asked or -1
        o.change = (o.asked or 0) - (o.before or 0)
        if o.svc == "ench" and not o.recipe then o.recipe = o.key:sub(3) end
    end
    local key, asc = SellSort(), SellAsc()
    if (key == "asked" and not asked) or (key == "change" and not before) then key, asc = "sold", false end
    local field = key == "asked" and "askedV" or key
    table.sort(list, function(a, b)
        local va, vb = a[field], b[field]
        if va ~= vb then
            if asc then return va < vb end
            return va > vb
        end
        -- Same number sold: the more asked-for first.
        if key == "sold" and a.askedV ~= b.askedV then return a.askedV > b.askedV end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)
    -- Headers: the sort column gets v (biggest first) or ^ (smallest first).
    for c, h in ipairs(box.heads) do
        local title = SELL_COLS[c][1]
        if h.sortKey == key then title = title .. (asc and " ^" or " v") end
        h.fs:SetText(title)
    end
    for n, o in ipairs(list) do
        local row = EnchantRow(box, n)
        local c = row.cells
        row.recipe = panel.asksBars and o.recipe or nil   -- nothing to chart it on otherwise
        row.sel:SetShown(row.recipe ~= nil and row.recipe == ns.DemandCharted())
        row.tip = nil
        if o.svc == "ench" then
            row.tip = { o.label }
            if o.asked then
                row.tip[2] = "Asked: " .. math.floor(o.asked) .. (before and (", the weeks before: " .. math.floor(o.before or 0)) or "")
                row.tip[3] = "Put on someone's item: " .. math.floor(o.given or 0)
            end
            if row.recipe then
                row.tip[#row.tip + 1] = row.recipe == ns.DemandCharted() and "Click to chart everyone asking again."
                    or "Click to chart it week by week below."
            end
        end
        c[1]:SetText(o.svc == "ench" and o.label or ("|cffffd100" .. o.label .. "|r"))
        c[2]:SetText(o.n > 0 and tostring(math.floor(o.n)) or "|cff8888880|r")
        c[3]:SetText(o.n > 0 and Short(o.g) or "|cff555555-|r")
        c[4]:SetText(o.n > 0 and ("|cffffffff" .. Short(o.g / o.n) .. "|r") or "|cff555555-|r")
        c[5]:SetText(o.asked and tostring(math.floor(o.asked)) or "|cff555555-|r")
        c[6]:SetText((before and o.asked) and ChangeText(o) or "|cff555555-|r")
        if o.n > 0 then
            local pct = math.floor(o.z / o.n * 100 + 0.5)
            c[7]:SetText(pct > 0 and ((pct >= 25 and "|cffff6060" or "") .. pct .. "%" .. (pct >= 25 and "|r" or "")) or "0%")
        else
            c[7]:SetText("|cff555555-|r")
        end
        row:Show()
    end
    -- Asked and Change only show when there's something to show.
    FinishList(box, #list, { [5] = not asked, [6] = not before })
    -- Summary: average, no-pay share, best enchant with 3+ jobs.
    local poor = all.poor >= 1 and ("   Poor: |cffff6060" .. math.floor(all.poor) .. "|r") or ""
    if all.n == 0 then
        panel.tipLine:SetText("|cff888888Nothing paid in these weeks.|r" .. poor)
        return
    end
    local best
    for _, o in ipairs(list) do
        if o.svc == "ench" and o.n >= 3 and (not best or o.avg > best.avg) then best = o end
    end
    local parts = { "Average: " .. Short(all.g / all.n) .. " a job",
        "No pay: " .. math.floor(all.z / all.n * 100 + 0.5) .. "%" }
    if best then
        parts[#parts + 1] = "Best payer: " .. best.label .. " (" .. Short(best.avg) .. ")"
    end
    panel.tipLine:SetText(table.concat(parts, "   ") .. poor)
end

function ns.CreateSalesPanel(parent)
    if not panel then Build(parent) end
    return panel
end

-- Customers view: only the view buttons and the customer list show.
local SALES_ONLY = { "rec", "reset", "off", "best", "metric", "grid", "list", "chars", "tips", "tipLine",
    "charBtn", "svcBtn", "key", "weeks", "period", "asks" }
local function ShowCustomers(on)
    for _, k in ipairs(SALES_ONLY) do
        if panel[k] and on then panel[k]:Hide() end
    end
    if on then panel.rec.text:Hide() else panel.rec.text:Show(); panel.rec:Show(); panel.reset:Show() end
    for _, t in pairs(panel.tiles) do t:SetShown(not on) end
    if panel.regs then panel.regs:SetShown(on) end
end

function ns.RefreshSalesPanel()
    if not panel or not panel:IsVisible() then return end
    local view = View()
    if view == "customers" and not panel.regs then view = "grid" end
    ShowCustomers(view == "customers")
    ns.Skin.SetSelected(panel.viewCust, view == "customers")
    if view == "customers" then
        ns.Skin.SetSelected(panel.viewGrid, false)
        ns.Skin.SetSelected(panel.viewList, false)
        ns.Skin.SetSelected(panel.viewChars, false)
        ns.Skin.SetSelected(panel.viewTips, false)
        drawnSig = nil
        panel.regs.Refresh()
        return
    end
    -- Redrawn only when something changed (the window refreshes every second).
    local period = ns.Period.Get()
    local sig = table.concat({ dirty, view, period.value, period.to, SellSort(), tostring(SellAsc()),
        ns.DemandStamp and ns.DemandStamp() or 0, tostring(MetricTrades()), tostring(Recording()),
        tostring(CharFilter()), tostring(SvcFilter()), date("%Y-%m-%d %H"),
        math.floor((panel:GetHeight() or 0) / 10) }, "|")
    if panel.asks and panel.asks:IsShown() and sig == drawnSig then ns.RefreshDemandChart(panel.asksBars) end
    if sig == drawnSig then return end
    drawnSig = sig

    ns.Skin.SetSelected(panel.viewGrid, view == "grid")
    ns.Skin.SetSelected(panel.viewList, view == "sessions")
    ns.Skin.SetSelected(panel.viewChars, view == "chars")
    ns.Skin.SetSelected(panel.viewTips, view == "tips")
    panel.period:Show()
    panel.period.Update()
    panel.rec:SetChecked(Recording())
    panel.off:SetShown(not Recording())

    local grid, rows, all, chars = Totals()
    panel.charList = CharList(chars)
    local charF, svcF = CharFilter(), SvcFilter()
    panel.charBtn:SetText(charF and CharName(charF) or "All characters")
    local svcName = "All services"
    for _, s in ipairs(SVC_LIST) do if s[1] == svcF then svcName = s[2] end end
    panel.svcBtn:SetText(svcName)
    panel.list.empty:SetText(charF and "No sessions for this character in these weeks. Try All characters or a longer period."
        or "No sessions in these weeks. Clock in with /poogey in to start one.")
    panel.tips.empty:SetText((charF or svcF) and "No matches in these weeks. Try All characters and All services."
        or "Nothing sold or asked for in these weeks.")
    panel.metric:SetText(MetricTrades() and "Trades / hour" or "Gold / hour")

    local tiles = panel.tiles
    tiles.hours.num:SetText(string.format("%.1f", all.s / 3600))
    tiles.gold.num:SetText(Short(all.g))
    tiles.rate.num:SetText(all.s >= MIN_RATE_SECS and Short(all.g / (all.s / 3600)) or "-")
    tiles.trades.num:SetText(tostring(all.t))

    local onGrid = view == "grid"
    panel.best:SetShown(onGrid)
    panel.metric:SetShown(onGrid)
    panel.grid:SetShown(onGrid)
    -- The key and the weeks strip only show when the window is tall enough.
    local height = panel:GetHeight() or 0
    if panel.key then panel.key:SetShown(onGrid and height >= 244) end
    if panel.weeks then panel.weeks:SetShown(onGrid and height >= 318) end
    panel.list:SetShown(view == "sessions")
    panel.chars:SetShown(view == "chars")
    panel.tips:SetShown(view == "tips")
    panel.tipLine:SetShown(view == "tips")
    if panel.asks then
        panel.asks:SetShown(view == "tips")
        if view == "tips" then
            -- The chart needs room, and asks aren't per character or for
            -- anything but enchants: then only its line of switches shows.
            local bars = height >= 310 and not charF and (not svcF or svcF == "ench")
            local h = bars and ns.DEMAND_CHART_H or ns.DEMAND_LINE_H
            panel.asks:SetHeight(h)
            panel.tips:SetPoint("BOTTOMRIGHT", -4, h + 6)
            panel.asksBars = bars
        end
    end
    -- The Characters view lists everyone; the filters don't apply there.
    panel.charBtn:SetShown(view ~= "chars")
    panel.svcBtn:SetShown(view ~= "chars")
    if onGrid then
        DrawGrid(grid, rows)
        if all.t == 0 and (charF or svcF) then
            panel.best:SetText("No matching trades in these weeks. Try All characters and All services.")
        end
        if panel.weeks then DrawWeeks() end
    elseif view == "sessions" then
        DrawSessions()
    elseif view == "tips" then
        DrawTips()
        if panel.asks then ns.RefreshDemandChart(panel.asksBars) end
    else
        DrawChars(chars)
    end
end

local resetArmed
ns.AddCommand("sales", "open the Sales tab (when you worked, what you made, and what buyers ask for); 'reset' erases it", function(arg)
    if (arg or ""):lower() == "reset" then
        -- Typed twice within 10 seconds, so a stray command can't erase it.
        if resetArmed and GetTime() - resetArmed < 10 then
            resetArmed = nil
            ClearLog()
            ns.Print("sales history cleared on this account.")
        else
            resetArmed = GetTime()
            ns.Print("this erases all sales history on this account. Type /poogey sales reset again within 10 seconds to confirm.")
        end
        return
    end
    if ns.ShowTab then ns.ShowTab("sales") end
end)

-- Opens the Sales tab on one view (e.g. "customers" for /poogey regulars).
function ns.ShowSalesView(v)
    if not ns.db then return end
    ns.db.settings.salesView = (v ~= "grid" and VIEWS[v]) and v or nil
    drawnSig = nil
    if ns.ShowTab then ns.ShowTab("sales") end
    ns.RefreshSalesPanel()
end
