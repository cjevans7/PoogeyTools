-- PoogeyTools: Trade demand
-- Counts what buyers ask for while you work trade, week by week, so you can
-- see which enchants are wanted and tune your ad. Shown on the Demand view (Sales tab).
-- Only what really happened between you and a buyer counts:
--   * Whispers to you naming an enchant ("w"), working or not, so "ty",
--     guild chat and your other characters don't count as demand. Your
--     Conversations log (Chats.lua, Archive included) is read back at
--     login, so whispers from before this existed count too (ScanChats).
--   * Enchants you actually gave (put on their item in a completed trade,
--     TradeMats.lua ns.TradeGivenEnchant) count as "given", and as an ask
--     for that enchant: they evidently wanted it.
--   * Board posts (Trade.lua ns.DemandNote "b": guesses read from trade
--     chat) are still saved and synced as before, but don't count.
--   * Each person counts once per enchant per week, however often they ask.
--   * Hours worked are counted too, so a week you worked less doesn't look
--     like a week with less demand ("per hour" on the chart).
-- Saved account-wide in ns.db.askLog. Linked accounts share it through
-- Sync.lua (hidden addon messages, merged so nobody counts twice). Nothing
-- here ever sends a chat message. Unrelated to settings.trade.demand (the ad's enchant ranking
-- in TradeAds.lua).

local _, ns = ...

local KEEP_WEEKS = 26        -- weeks of history kept
local CHART_WEEKS = 8        -- bars on the chart
local WEEK_START = 3         -- os.date wday: 1 = Sunday, so 3 = Tuesday (local midnight)
local TICK = 60              -- seconds between "hours worked" ticks
local ROW_H = ns.Skin.ROW_H
local CHART_H = 48           -- bar area height

local tradeTarget            -- who the open trade window is with
local panel
local selRecipe              -- enchant charted; nil = everyone asking
local dirty = 0              -- bumped on every change; the tab redraws when it moves
local drawnSig

---------------------------------------------------------------------------
-- Weeks. Keys are the start date "YYYY-MM-DD", worked out at noon so a
-- daylight-saving change can never shift the date by a day.
---------------------------------------------------------------------------
local function KeyOf(t)
    return date("%Y-%m-%d", time(t))
end

local function WeekKey(when)
    local t = date("*t", when or time())
    t.hour, t.min, t.sec, t.isdst = 12, 0, 0, nil
    t.day = t.day - ((t.wday - WEEK_START) % 7)
    return KeyOf(t)
end

local function KeyTable(key)
    local y, m, d = (key or ""):match("^(%d+)%-(%d+)%-(%d+)$")
    if not y then return nil end
    return { year = tonumber(y), month = tonumber(m), day = tonumber(d), hour = 12, min = 0, sec = 0 }
end

-- The week `n` weeks after `key` (negative = before).
local function ShiftKey(key, n)
    local t = KeyTable(key)
    if not t then return key end
    t.day = t.day + 7 * n
    return KeyOf(t)
end

local function KeyDate(key, fmt)
    local t = KeyTable(key)
    if not t then return key or "?" end
    return date(fmt, time(t))
end

---------------------------------------------------------------------------
-- The period: which weeks the Demand and Sales views count, picked with one
-- shared bar (ns.Period.Bar, the same on both views):
--   [<] [This wk] [Last wk] [4 wk] [12 wk] [All] [>]   12/09 - 12/15
-- The presets are saved in ns.db.settings.period ("week", "last", "4",
-- "12", "all"; nil = "4"). One week picked with < > or by clicking a week
-- on a chart is kept only until /reload. Uses the same weeks as the demand
-- log above (Tuesday to Monday). Nothing here touches saved history.
---------------------------------------------------------------------------
do
    local DEFAULT = "4"
    local MAX_BACK = 52   -- weeks < can step back
    local SPAN = { week = 1, last = 1, ["4"] = 4, ["12"] = 12 }
    local PRESETS = {
        { "week", "This wk", 56, "Count only this week (since Tuesday)." },
        { "last", "Last wk", 56, "Count only last week (Tuesday to Monday)." },
        { "4", "4 wk", 40, "Count the last 4 weeks, this one included." },
        { "12", "12 wk", 44, "Count the last 12 weeks, this one included." },
        { "all", "All", 34, "Count everything kept (Sales keeps a year, Demand 26 weeks)." },
    }
    local picked   -- a single week picked this session (not saved)

    local P = {}
    ns.Period = P
    P.WeekKey, P.ShiftKey = WeekKey, ShiftKey

    function P.ShiftDays(key, n)
        local t = KeyTable(key)
        if not t then return key end
        t.day = t.day + n
        return KeyOf(t)
    end

    function P.KeyDate(key, fmt)
        return KeyDate(key, fmt or "%m/%d")
    end

    -- A real week start ("YYYY-MM-DD", a Tuesday).
    local function ValidWeek(v)
        local t = KeyTable(v)
        return t ~= nil and KeyOf(t) == v and WeekKey(time(t)) == v
    end
    P.ValidWeek = ValidWeek

    -- What's picked: a preset, or a past week (as its key).
    function P.Value()
        local now = WeekKey()
        if picked and ValidWeek(picked) then
            if picked >= now then return "week" end
            if picked == ShiftKey(now, -1) then return "last" end
            if picked >= ShiftKey(now, -MAX_BACK) then return picked end
        end
        local v = ns.db and ns.db.settings.period
        if type(v) == "string" and (SPAN[v] or v == "all") then return v end
        return DEFAULT
    end

    -- { value, from (week key; nil = everything), to (week key), fromDay,
    --   toDay (inclusive day keys), weeks (nil for All), single }
    function P.Get()
        local v = P.Value()
        local now = WeekKey()
        local from, to
        if v == "all" then
            to = now
        elseif v == "last" then
            from = ShiftKey(now, -1)
            to = from
        elseif SPAN[v] then
            to = now
            from = ShiftKey(now, 1 - SPAN[v])
        else
            from, to = v, v
        end
        local p = { value = v, from = from, to = to, fromDay = from, toDay = P.ShiftDays(to, 6) }
        p.weeks = from and (v == "4" and 4 or (v == "12" and 12 or 1)) or nil
        p.single = from ~= nil and from == to
        return p
    end

    -- Is the week starting `key` inside the period?
    function P.Contains(key, p)
        p = p or P.Get()
        return type(key) == "string" and (not p.from or key >= p.from) and key <= p.to
    end

    -- The same number of weeks just before the period; nil for All.
    function P.Before(p)
        p = p or P.Get()
        if not p.from then return nil end
        local to = ShiftKey(p.from, -1)
        local from = ShiftKey(p.from, -p.weeks)
        return { from = from, to = to, fromDay = from, toDay = P.ShiftDays(to, 6), weeks = p.weeks,
            single = from == to }
    end

    -- "12/09 - 12/15" (ending today at most); "Everything kept" for All.
    function P.Label(p)
        p = p or P.Get()
        if not p.from then return "Everything kept" end
        local today = date("%Y-%m-%d")
        local last = p.toDay < today and p.toDay or today
        return P.KeyDate(p.from) .. " - " .. P.KeyDate(last)
    end

    -- Picks a preset or one week, and redraws.
    function P.Set(v)
        if not ns.db then return end
        if ValidWeek(v) then
            local now = WeekKey()
            if v >= now then
                picked, ns.db.settings.period = nil, "week"
            elseif v == ShiftKey(now, -1) then
                picked, ns.db.settings.period = nil, "last"
            else
                picked = v
            end
        else
            picked = nil
            ns.db.settings.period = (SPAN[v] or v == "all") and v or nil
        end
        if ns.RefreshUI then ns.RefreshUI() end
    end

    -- One week back (-1) or forward (1) from the last week shown. From
    -- 4 wk, 12 wk or All (which end this week) < lands on last week.
    function P.Step(dir)
        local now = WeekKey()
        local k = ShiftKey(P.Get().to, dir)
        if k > now or k < ShiftKey(now, -MAX_BACK) then return end
        P.Set(k)
    end

    local SHARED = " Sales and Demand use the same pick."

    local function BarTip(frame, title, text)
        frame:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(title, 1, 0.82, 0)
            GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end

    local function BarButton(bar, text, width, onClick, title, tip)
        local b = CreateFrame("Button", nil, bar, "UIPanelButtonTemplate")
        b:SetSize(width, 20)
        b:SetText(text)
        b:SetScript("OnClick", ns.Safe(onClick))
        BarTip(b, title, tip)
        ns.Skin.Button(b)
        return b
    end

    -- The bar; the panel calls bar.Update() when it redraws. bar.width is
    -- its full width, date included.
    function P.Bar(parent)
        local bar = CreateFrame("Frame", nil, parent)
        bar:SetSize(10, 20)
        bar.prev = BarButton(bar, "<", 20, function() P.Step(-1) end, "Week before",
            "Show one week: the week before the last week shown." .. SHARED)
        bar.prev:SetPoint("LEFT", 0, 0)
        local x = bar.prev
        bar.presets = {}
        for _, pr in ipairs(PRESETS) do
            local b = BarButton(bar, pr[2], pr[3], function() P.Set(pr[1]) end, pr[2], pr[4] .. SHARED)
            b:SetPoint("LEFT", x, "RIGHT", 2, 0)
            b.value = pr[1]
            bar.presets[#bar.presets + 1] = b
            x = b
        end
        bar.next = BarButton(bar, ">", 20, function() P.Step(1) end, "Week after",
            "Show one week: the week after the one shown (up to this week)." .. SHARED)
        bar.next:SetPoint("LEFT", x, "RIGHT", 2, 0)
        local box = CreateFrame("Frame", nil, bar)
        box:SetSize(96, 20)
        box:SetPoint("LEFT", bar.next, "RIGHT", 6, 0)
        box:EnableMouse(true)
        bar.label = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        bar.label:SetPoint("LEFT", 0, 0)
        bar.label:SetJustifyH("LEFT")
        if bar.label.SetWordWrap then bar.label:SetWordWrap(false) end
        ns.Skin.Font(bar.label)
        BarTip(box, "Days counted", function()
            return P.Label() .. ". Weeks run Tuesday to Monday (your computer's clock). Click a week on "
                .. "Weekly totals or the Demand chart to show just that week." .. SHARED
        end)
        bar.width = 20 + 58 + 58 + 42 + 46 + 36 + 22 + 6 + 96

        function bar.Update()
            local p = P.Get()
            for _, b in ipairs(bar.presets) do ns.Skin.SetSelected(b, b.value == p.value) end
            if p.to < WeekKey() then bar.next:Enable() else bar.next:Disable() end
            if ShiftKey(p.to, -1) >= ShiftKey(WeekKey(), -MAX_BACK) then bar.prev:Enable() else bar.prev:Disable() end
            -- One week picked with < >: "Week of 11/25" in gold.
            if p.single and p.value ~= "week" and p.value ~= "last" then
                bar.label:SetText("|cffffd100Week of " .. P.KeyDate(p.from) .. "|r")
            else
                bar.label:SetText("|cffaaaaaa" .. P.Label(p) .. "|r")
            end
        end
        return bar
    end
end

---------------------------------------------------------------------------
-- Saved data: ns.db.askLog
--   weeks  = { [week] = { who = { [name] = person }, secs = n, rev = time } }
--   remote = { [accountId] = { [week] = same } }   -- from linked accounts
--   person = { a = true (asked), c = true (traded), e = { [recipe] = flags } }
--   flags: letters in any order: w (whispered), b (Board), g (given: you
--   put it on their item in a completed trade).
--   gn = { [recipe] = times given } (optional; a "g" without it is once).
-- Totals are worked out from the people, merged across accounts, so a
-- buyer both accounts saw counts once. Everything read is type-checked:
-- old or odd data is ignored, never trusted.
---------------------------------------------------------------------------
local function Num(v) return tonumber(v) or 0 end

-- How many times `p` (a stored person) was given `recipe`: gn, else 1 for
-- a "g" flag (saved before gn existed), else 0. Clamped to 1..99.
local MAX_GIVES = 99
local function GiveCount(p, recipe, f)
    if type(f) ~= "string" or not f:find("g", 1, true) then return 0 end
    local n = type(p.gn) == "table" and tonumber(p.gn[recipe]) or nil
    if not n or n < 1 then return 1 end
    return math.min(math.floor(n), MAX_GIVES)
end

local function Log()
    local db = ns.db
    if type(db.askLog) ~= "table" then db.askLog = {} end
    local log = db.askLog
    if type(log.weeks) ~= "table" then log.weeks = {} end
    if type(log.remote) ~= "table" then log.remote = {} end
    log.seen, log.seenWeek = nil, nil   -- early test builds
    return log
end

local function DropOldWeeks(weeks)
    local keys = {}
    for k in pairs(weeks) do keys[#keys + 1] = k end
    if #keys <= KEEP_WEEKS then return end
    table.sort(keys)   -- "YYYY-MM-DD" sorts by date
    for i = 1, #keys - KEEP_WEEKS do weeks[keys[i]] = nil end
end

-- A stored week table, made usable (a week without people is empty).
local function Fix(w)
    if type(w.who) ~= "table" then w.who = {} end
    w.people, w.asks, w.untagged, w.customers = nil, nil, nil, nil   -- early test builds
    return w
end

-- This account's record for a week, created when `create` is set.
local function OwnWeek(key, create)
    local log = create and Log() or (ns.db and type(ns.db.askLog) == "table" and ns.db.askLog)
    local w = log and type(log.weeks) == "table" and log.weeks[key]
    if type(w) == "table" then return Fix(w) end
    if not create then return nil end
    w = { who = {}, secs = 0, rev = 0 }
    log.weeks[key] = w
    DropOldWeeks(log.weeks)
    return w
end

local function Recording()
    return ns.db and ns.db.settings.demandOff ~= true
end

-- Your own characters (this account or a linked one) aren't buyers.
local function IsOwnChar(name)
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and c.name == name then return true end
    end
    return false
end

-- Linked accounts whose copies count (an old copy from an account that
-- was reinstalled or unlinked would add its hours twice).
local function LinkedRemotes()
    local out = {}
    local log = ns.db and ns.db.askLog
    if type(log) ~= "table" or type(log.remote) ~= "table" then return out end
    for id, weeks in pairs(log.remote) do
        if ns.IsLinkedAccount(id) and type(weeks) == "table" then out[#out + 1] = weeks end
    end
    return out
end

-- The week as shown: everyone on this account and linked accounts, merged.
-- { people, customers, given, secs, ownSecs, asks = { [recipe] = { n, w, g } } }
-- n counts people who asked: whispered for it (w) or got it from you (g);
-- g counts times given. Board flags (b) and the bare "asked" flag (a, set
-- by Board posts too) are ignored.
-- Cached until something changes (the tab and tooltips ask often).
local cache, cacheDirty = {}, nil
local function Week(key)
    if not ns.db or not key then return nil end
    -- Linking, unlinking or a newly synced character changes the totals too.
    local nLinks, nChars = 0, 0
    if type(ns.db.links) == "table" then for _ in pairs(ns.db.links) do nLinks = nLinks + 1 end end
    if type(ns.db.pcLinks) == "table" then for _ in pairs(ns.db.pcLinks) do nLinks = nLinks + 1 end end
    for _ in pairs(ns.db.chars) do nChars = nChars + 1 end
    local stamp = dirty .. "|" .. nLinks .. "|" .. nChars
    if cacheDirty ~= stamp then cache, cacheDirty = {}, stamp end
    if cache[key] ~= nil then return cache[key] or nil end

    local sources = {}
    local own = OwnWeek(key)
    if own then sources[1] = own end
    for _, weeks in ipairs(LinkedRemotes()) do
        local w = weeks[key]
        if type(w) == "table" and type(w.who) == "table" then sources[#sources + 1] = w end
    end
    if #sources == 0 then cache[key] = false; return nil end

    local merged = {}   -- name -> { c, e = { recipe -> { w, g } } }
    local view = { people = 0, customers = 0, given = 0, secs = 0,
        ownSecs = own and Num(own.secs) or 0, asks = {} }
    for _, w in ipairs(sources) do
        view.secs = view.secs + Num(w.secs)
        for name, p in pairs(w.who) do
            if type(name) == "string" and type(p) == "table" then
                local m = merged[name]
                if not m then m = { e = {} }; merged[name] = m end
                m.c = m.c or p.c == true
                if type(p.e) == "table" then
                    for r, f in pairs(p.e) do
                        if type(r) == "string" and type(f) == "string" then
                            local now = ns.EnchantNameNow and ns.EnchantNameNow(r) or r
                            local me = m.e[now] or {}
                            m.e[now] = me
                            me.w = me.w or f:find("w", 1, true) ~= nil
                            -- Each account records its own trades: add them up.
                            me.g = (me.g or 0) + GiveCount(p, r, f)
                        end
                    end
                end
            end
        end
    end
    for name, m in pairs(merged) do
        if not IsOwnChar(name) then
            local asked = false
            for r, me in pairs(m.e) do
                local gave = (me.g or 0) > 0
                if me.w or gave then
                    asked = true
                    local a = view.asks[r] or { n = 0, w = 0, g = 0 }
                    view.asks[r] = a
                    a.n = a.n + 1
                    if me.w then a.w = a.w + 1 end
                    if gave then
                        a.g = a.g + me.g
                        view.given = view.given + me.g
                    end
                end
            end
            if asked then view.people = view.people + 1 end
            if m.c then view.customers = view.customers + 1 end
        end
    end
    cache[key] = view
    return view
end

local function Asks(w)
    return w and w.asks or nil
end

-- How many different people asked for `recipe` (nil: anything) that week.
local function Count(w, recipe)
    if not w then return 0 end
    if not recipe then return w.people end
    local e = w.asks[recipe]
    return e and e.n or 0
end

-- How many people you gave `recipe` to (nil: all enchants given) that week.
local function Given(w, recipe)
    if not w then return 0 end
    if not recipe then return w.given end
    local e = w.asks[recipe]
    return e and e.g or 0
end

-- The oldest week kept (so "All" and comparisons stay inside the history).
local function OldestKept()
    return ShiftKey(WeekKey(), 1 - KEEP_WEEKS)
end

-- Weeks from..to (week keys; from nil = the oldest kept) added together, in
-- the same shape as Week(). People are added up week by week: someone who
-- asked in 3 weeks counts 3. nil when none of the weeks has anything.
local function Span(from, to)
    local oldest = OldestKept()
    if not from or from < oldest then from = oldest end
    if not to or to < from then return nil end
    local out = { people = 0, customers = 0, given = 0, secs = 0, ownSecs = 0, asks = {} }
    local any, k, n = false, from, 0
    while k <= to and n < 60 do
        local w = Week(k)
        if w then
            any = true
            for _, f in ipairs({ "people", "customers", "given", "secs", "ownSecs" }) do
                out[f] = out[f] + Num(w[f])
            end
            for r, e in pairs(w.asks) do
                local a = out.asks[r] or { n = 0, w = 0, g = 0 }
                out.asks[r] = a
                a.n, a.w, a.g = a.n + e.n, a.w + e.w, a.g + e.g
            end
        end
        k, n = ShiftKey(k, 1), n + 1
    end
    return any and out or nil
end

-- For the Sales tab's Top sellers: { [recipe] = { n = asked, g = given } }
-- for weeks from..to, or nil when nothing was recorded then.
function ns.DemandTotals(from, to)
    if not ns.db then return nil end
    local s = Span(from, to)
    if not s or s.people == 0 then return nil end
    return s.asks
end

-- Changes whenever demand data changes (the Sales tab redraws on it).
function ns.DemandStamp()
    return dirty
end

-- People changed this week, for live sync (Sync.lua ns.DemandLive).
local pending = { week = nil, names = {}, secs = false }
local function MarkPending(key, name)
    if pending.week ~= key then pending.week, pending.names, pending.secs = key, {}, false end
    if name then pending.names[name] = true else pending.secs = true end
end

local function Changed()
    dirty = dirty + 1
    if ns.RefreshUI then ns.RefreshUI() end
end

local MAX_RECIPES = 12    -- per person per week
local MAX_PEOPLE = 1000   -- per week (keeps saved data and sync sane)

local function CountKeys(t)
    local n = 0
    for _ in pairs(t) do n = n + 1 end
    return n
end

-- This week's entry for `name`, created if there's room.
local function Person(w, name)
    local p = w.who[name]
    if type(p) ~= "table" then
        if CountKeys(w.who) >= MAX_PEOPLE then return nil end
        p = {}
        w.who[name] = p
    end
    if type(p.e) ~= "table" then p.e = {} end
    return p
end

-- Adds `source` ("w" or "b") for each recipe in `tags` to `name` in the
-- week `key`. True when something changed (the week's rev is bumped then;
-- the caller redraws).
local function AddFlags(key, name, source, tags)
    local w = OwnWeek(key, true)
    local p = Person(w, name)
    if not p then return false end
    local changed = false
    if not p.a then p.a, changed = true, true end
    for _, r in ipairs(tags) do
        local f = p.e[r]
        if type(f) ~= "string" then
            if CountKeys(p.e) < MAX_RECIPES then p.e[r], changed = source, true end
        elseif not f:find(source, 1, true) then
            p.e[r], changed = f .. source, true
        end
    end
    if changed then
        w.rev = math.max(time(), Num(w.rev) + 1)
        -- Live sync covers this week only; older weeks go out with their
        -- rev at the next sync hello (a login on either side).
        if key == WeekKey() then MarkPending(key, name) end
    end
    return changed
end

-- Logs one ask. source: "b" (Board, saved but not counted) or "w"
-- (whisper). wants: recipe names.
function ns.DemandNote(name, source, wants)
    if type(name) ~= "string" or name == "" then return end
    if source ~= "b" and source ~= "w" then return end
    local tags = {}
    if type(wants) == "table" then
        for _, r in ipairs(wants) do
            if type(r) == "string" then tags[#tags + 1] = r end
        end
    end
    if source == "w" and #tags == 0 then return end
    if IsOwnChar(name) then return end
    -- The Sales tab counts asks per work session, even with Record off
    -- here; only real ones (whispers), not Board guesses.
    if source == "w" and ns.SalesNoteAsk then ns.SalesNoteAsk(name, tags) end
    if not Recording() then return end
    if AddFlags(WeekKey(), name, source, tags) then Changed() end
end

---------------------------------------------------------------------------
-- Sync (Sync.lua does the sending; these build and read the messages).
-- On the wire a week is split into pages of PAGE people, each a message:
--   { wk, rev, page, pages, secs, r = { recipe, ... }, who = { [name] = "ac;1wb;3b" } }
-- ("a" asked, "c" traded, then recipe index + w/b). Merging is a union, so
-- pages, repeats and live updates can arrive in any order. Live updates
-- have no rev; a week counts as received only once all its pages came.
---------------------------------------------------------------------------
local PAGE = 60

local function EncodeWeek(key, w, names)
    local list = {}
    for name in pairs(names or w.who) do
        local p = w.who[name]
        if type(name) == "string" and type(p) == "table" then list[#list + 1] = name end
    end
    table.sort(list)
    local pages = {}
    local count = math.max(1, math.ceil(#list / PAGE))
    for pg = 1, count do
        local r, index, who = {}, {}, {}
        for i = (pg - 1) * PAGE + 1, math.min(#list, pg * PAGE) do
            local name = list[i]
            local p = w.who[name]
            local parts = { (p.a and "a" or "") .. (p.c and "c" or "") }
            if type(p.e) == "table" then
                for rec, f in pairs(p.e) do
                    if type(rec) == "string" and type(f) == "string" then
                        if not index[rec] then r[#r + 1] = rec; index[rec] = #r end
                        -- "g" goes as its own part ("1wb;1g"): older
                        -- versions read only w/b parts and skip it.
                        local wb = (f:find("w", 1, true) and "w" or "") .. (f:find("b", 1, true) and "b" or "")
                        if wb ~= "" then parts[#parts + 1] = index[rec] .. wb end
                        if f:find("g", 1, true) then
                            parts[#parts + 1] = index[rec] .. "g"
                            -- Given more than once: "1x2" (older versions skip it).
                            local n = GiveCount(p, rec, f)
                            if n > 1 then parts[#parts + 1] = index[rec] .. "x" .. n end
                        end
                    end
                end
            end
            who[name] = table.concat(parts, ";")
        end
        pages[pg] = { wk = key, secs = Num(w.secs), page = pg, pages = count, r = r, who = who }
    end
    return pages
end

-- What we hold from `account`: { [week] = rev }, sent in HELLO.
function ns.DemandHave(account)
    local have = {}
    local log = ns.db and ns.db.askLog
    local weeks = type(log) == "table" and type(log.remote) == "table" and log.remote[account]
    if type(weeks) == "table" then
        for k, w in pairs(weeks) do
            if type(k) == "string" and type(w) == "table" and type(w.rev) == "number" then have[k] = w.rev end
        end
    end
    return have
end

-- Full pages for every week of ours the other side lacks, newest first.
function ns.DemandFull(theirHave)
    local out = {}
    local log = ns.db and ns.db.askLog
    if type(log) ~= "table" or type(log.weeks) ~= "table" then return out end
    theirHave = type(theirHave) == "table" and theirHave or {}
    local keys = {}
    for k, w in pairs(log.weeks) do
        if type(k) == "string" and type(w) == "table" and Num(w.rev) > (tonumber(theirHave[k]) or -1) then
            keys[#keys + 1] = k
        end
    end
    table.sort(keys, function(a, b) return a > b end)
    for _, k in ipairs(keys) do
        local w = Fix(log.weeks[k])
        for _, pg in ipairs(EncodeWeek(k, w)) do
            pg.rev = Num(w.rev)
            out[#out + 1] = pg
        end
    end
    return out
end

-- This week's changes since the last call, as pages (no rev); nil if none.
function ns.DemandLive()
    local key = WeekKey()
    if pending.week ~= key or (not next(pending.names) and not pending.secs) then return nil end
    local w = OwnWeek(key)
    local names = pending.names
    pending.names, pending.secs = {}, false
    if not w then return nil end
    return EncodeWeek(key, w, names)
end

function ns.DemandClearLive()
    pending.names, pending.secs = {}, false
end

local gotPages = {}   -- "account|week|rev" -> { [page] = true, n = count }

-- A DEMAND message from a linked account (Sync.lua checks the link).
function ns.DemandMerge(account, p)
    if type(account) ~= "string" or type(p) ~= "table" or type(p.wk) ~= "string" then return end
    local t = KeyTable(p.wk)
    if not t or KeyOf(t) ~= p.wk or p.wk > WeekKey() then return end
    local log = Log()
    if type(log.remote[account]) ~= "table" then log.remote[account] = {} end
    local weeks = log.remote[account]
    local w = weeks[p.wk]
    if type(w) ~= "table" then
        w = { who = {}, secs = 0 }
        weeks[p.wk] = w
        DropOldWeeks(weeks)
        if weeks[p.wk] ~= w then return end   -- older than anything we keep
    end
    Fix(w)
    w.secs = math.max(Num(w.secs), Num(p.secs))
    local r = type(p.r) == "table" and p.r or {}
    if type(p.who) == "table" then
        for name, code in pairs(p.who) do
            if type(name) == "string" and #name <= 40 and type(code) == "string" then
                local q = w.who[name]
                if type(q) ~= "table" then
                    if CountKeys(w.who) >= MAX_PEOPLE then break end
                    q = {}
                    w.who[name] = q
                end
                if type(q.e) ~= "table" then q.e = {} end
                local first = true
                for part in (code .. ";"):gmatch("([^;]*);") do
                    if first then
                        if part:find("a", 1, true) then q.a = true end
                        if part:find("c", 1, true) then q.c = true end
                        first = false
                    else
                        local idx, flags = part:match("^(%d+)([wbg]+)$")
                        local xIdx, xN = part:match("^(%d+)x(%d+)$")
                        local xRec = xIdx and r[tonumber(xIdx)]
                        if type(xRec) == "string" and type(q.e[xRec]) == "string" then
                            -- Times given: pages hold the full count, so keep the larger.
                            local n = math.min(math.max(tonumber(xN) or 1, 1), MAX_GIVES)
                            if type(q.gn) ~= "table" then q.gn = {} end
                            q.gn[xRec] = math.max(tonumber(q.gn[xRec]) or 1, n)
                        end
                        local rec = idx and r[tonumber(idx)]
                        if type(rec) == "string" and #rec <= 80 then
                            local f = type(q.e[rec]) == "string" and q.e[rec] or ""
                            if f == "" and CountKeys(q.e) >= MAX_RECIPES then break end
                            for ch in flags:gmatch(".") do
                                if not f:find(ch, 1, true) then f = f .. ch end
                            end
                            q.e[rec] = f
                        end
                    end
                end
            end
        end
    end
    -- A full week (all pages of one rev) is now what we hold.
    local rev, page, pages = tonumber(p.rev), tonumber(p.page), tonumber(p.pages)
    if rev and page and pages and pages >= 1 and pages <= 100 then
        local gk = account .. "|" .. p.wk .. "|" .. rev
        local g = gotPages[gk] or { n = 0 }
        gotPages[gk] = g
        if not g[page] then g[page] = true; g.n = g.n + 1 end
        if g.n >= pages then
            w.rev = math.max(Num(w.rev), rev)
            gotPages[gk] = nil
        end
    end
    Changed()
end

-- Weeks read from another PC's saved data (PCSync.lua): each week newer
-- than the copy we hold goes through DemandMerge, page by page, exactly
-- as if the linked account had sent it. Returns how many weeks were new.
function ns.DemandImport(account, weeks)
    if not ns.db or type(account) ~= "string" or account == ns.db.accountId or type(weeks) ~= "table" then return 0 end
    local held = Log().remote[account]
    held = type(held) == "table" and held or {}
    local n = 0
    for key, w in pairs(weeks) do
        local rev = type(w) == "table" and tonumber(w.rev)
        local have = type(held[key]) == "table" and Num(held[key].rev) or -1
        if type(key) == "string" and rev and rev > have then
            if type(w.who) ~= "table" then w.who = {} end
            for _, pg in ipairs(EncodeWeek(key, w)) do
                pg.rev = rev
                ns.DemandMerge(account, pg)
            end
            -- Counted only if it took (a week too old or in the future doesn't).
            local now = Log().remote[account]
            if type(now) == "table" and type(now[key]) == "table" and Num(now[key].rev) >= rev then n = n + 1 end
        end
    end
    return n
end

---------------------------------------------------------------------------
-- Watching: whispers, completed trades and time worked
---------------------------------------------------------------------------
local function Working()
    return ns.TradeWorking and ns.TradeWorking()
end

local function ShortName(name)
    if type(name) ~= "string" or name == "" then return nil end
    if Ambiguate then return Ambiguate(name, "none") end
    return (name:gsub("%-.*$", ""))
end

-- Same as Trade.lua: lowercase, links and colours reduced to their words.
local function Plain(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", ""):lower())
end

local function AnySecret(...)
    local IsSecret = ns.API.IsSecret
    for i = 1, select("#", ...) do
        if IsSecret((select(i, ...))) then return true end
    end
    return false
end

-- Working or not: a whisper naming an enchant is a real ask (the login
-- scan of Conversations would count it anyway). DemandNote checks Record
-- itself, and the Sales tab only counts it during a work session.
ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if not ns.db or type(text) ~= "string" then return end
    if AnySecret(text, sender, (select(10, ...))) or not ns.EnchantsIn then return end
    local name = ShortName(sender)
    if not name then return end
    ns.DemandNote(name, "w", ns.EnchantsIn(Plain(text)))
end)

-- A finished trade with someone who asked this week (or is on your
-- Requests list) counts as one customer, once per person per week.
-- Named like whispers name them ("Name-Realm" for another realm), so a
-- buyer's asks and what you gave them land on the same person.
local function TradeName()
    if ns.TradePartnerName then return ns.TradePartnerName() end
    local n = UnitName("NPC")
    return not AnySecret(n) and ShortName(n) or nil
end
ns.On("TRADE_SHOW", function()
    tradeTarget = TradeName()
end)
for _, ev in ipairs({ "TRADE_UPDATE", "TRADE_ACCEPT_UPDATE" }) do
    ns.On(ev, function() tradeTarget = TradeName() or tradeTarget end)
end

local function OnRequestsList(name)
    local c = ns.db.chars[ns.CharKey()]
    local reqs = type(c) == "table" and type(c.trade) == "table" and c.trade.requests
    local r = type(reqs) == "table" and reqs[name]
    -- A row the trade itself added (Trade.lua fromTrade) isn't a request.
    return type(r) == "table" and r.fromTrade ~= true
end

-- The enchant you put on their item counts as given (every time; per
-- enchant per week), working or not, as long as recording is on. It also
-- nudges the trade ad's ranking (TradeAds.lua). Only enchants matched to a
-- known recipe count; anything else just shows on their Requests row.
local function NoteGiven(name, recipe)
    if type(recipe) ~= "string" or #recipe > 80 then return end
    local key = WeekKey()
    local w = OwnWeek(key, true)
    local p = Person(w, name)
    if not p then return end
    local f = p.e[recipe]
    if type(f) ~= "string" then
        if CountKeys(p.e) >= MAX_RECIPES then return end
        f = ""
    end
    if f:find("g", 1, true) then
        -- Again (a second weapon, say): count it.
        local n = GiveCount(p, recipe, f)
        if n >= MAX_GIVES then return end
        if type(p.gn) ~= "table" then p.gn = {} end
        p.gn[recipe] = n + 1
    else
        p.e[recipe] = f .. "g"
    end
    w.rev = math.max(time(), Num(w.rev) + 1)
    MarkPending(key, name)
    Changed()
end

ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if AnySecret(a, b) then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE then return end
    local name = tradeTarget
    tradeTarget = nil
    if not name or IsOwnChar(name) then return end
    local recipe = ns.TradeGivenEnchant and (ns.TradeGivenEnchant()) or nil
    -- The ad's ranking learns from it even with Record unticked.
    if type(recipe) == "string" and ns.AdNoteGiven then ns.AdNoteGiven(recipe) end
    -- Getting an enchant counts as asking for it on the Sales tab's work
    -- session too (it only counts while you're working, and once a person).
    if type(recipe) == "string" and #recipe <= 80 and ns.SalesNoteAsk then ns.SalesNoteAsk(name, { recipe }) end
    if not Recording() then return end
    NoteGiven(name, recipe)
    -- Customers: only while working, so "per hour" stays meaningful.
    if not Working() then return end
    local key = WeekKey()
    local w = OwnWeek(key, true)
    local existing = type(w.who[name]) == "table" and w.who[name]
    if existing and existing.c then return end
    -- Someone who really asked (a whisper naming an enchant, or just got
    -- one), not only a Board post; or is on Requests.
    local real = false
    if existing and type(existing.e) == "table" then
        for _, f in pairs(existing.e) do
            if type(f) == "string" and (f:find("w", 1, true) or f:find("g", 1, true)) then real = true; break end
        end
    end
    if not real and not OnRequestsList(name) then return end
    local p = Person(w, name)
    if not p then return end
    p.c = true
    w.rev = math.max(time(), Num(w.rev) + 1)
    MarkPending(key, name)
    Changed()
end)

-- Time worked: a minute is added every minute you're working and not paused.
local function Tick()
    if not ns.db or not Recording() or not Working() then return end
    local st = ns.GphState and ns.GphState()
    if not st or not st.running then return end
    local key = WeekKey()
    local w = OwnWeek(key, true)
    w.secs = Num(w.secs) + TICK
    w.rev = math.max(time(), Num(w.rev) + 1)
    MarkPending(key)
    dirty = dirty + 1
end

---------------------------------------------------------------------------
-- Reading back Conversations (Chats.lua chars[key].chats, Archive
-- included): every whisper a buyer sent you that names an enchant counts as
-- a "w" in the week it was sent, so the archive, not trade-chat guesses,
-- is what Demand is built from. Runs a few seconds after login, a few lines
-- at a time (no hitch, paused in combat). askLog.scan[charKey] = the newest
-- line already read on that character, so later logins only read new lines;
-- it moves only once a character is finished (a /reload mid-way reads it
-- again, which changes nothing: flags only ever get added). Only this
-- account's characters are read. Never sends anything.
---------------------------------------------------------------------------
local scanGen = 0             -- bumped by Reset: a running scan stops
local SCAN_BATCH = 40         -- lines read per step
local SCAN_STEP = 0.05        -- seconds between steps

local function ScanMarks()
    local log = Log()
    if type(log.scan) ~= "table" then log.scan = {} end
    return log.scan
end

local function OwnChats(c)
    return type(c) == "table" and type(c.chats) == "table"
        and (c.account == nil or c.account == ns.db.accountId)
end

-- Everything said so far counts as read: after a Reset, or when Record is
-- switched (so unticking it really stops counting, and ticking it again
-- doesn't fill in the gap).
local function MarkAllScanned()
    if not ns.db then return end
    scanGen = scanGen + 1
    local marks, now = ScanMarks(), time()
    for key, c in pairs(ns.db.chars) do
        if OwnChats(c) then marks[key] = now end
    end
end

-- A character's lines not read yet: { { name, week, text } }, and the
-- newest line time among them (the next mark).
local function PendingLines(key, from, oldest, now)
    local c = ns.db.chars[key]
    local out, newest = {}, from
    if not OwnChats(c) then return out, newest end
    for name, convo in pairs(c.chats) do
        if type(name) == "string" and (name:byte(1) or 0) > 32 and type(convo) == "table"
                and type(convo.msgs) == "table" and (tonumber(convo.t) or now) >= from
                and not IsOwnChar(name) then
            for _, m in ipairs(convo.msgs) do
                local t = type(m) == "table" and tonumber(m[1])
                -- Theirs (m[3] marks yours), and never from the future.
                if t and t >= from and t <= now and not m[3] and type(m[2]) == "string" then
                    if t > newest then newest = t end
                    local wk = WeekKey(t)
                    if wk >= oldest then out[#out + 1] = { name, wk, m[2] } end
                end
            end
        end
    end
    return out, newest
end

local function ScanChats()
    if not ns.db or not ns.EnchantsIn then return end
    local marks = ScanMarks()
    for key in pairs(marks) do   -- characters that are gone
        if type(ns.db.chars[key]) ~= "table" then marks[key] = nil end
    end
    if not Recording() then MarkAllScanned(); return end
    scanGen = scanGen + 1
    local gen = scanGen
    local chars = {}
    for key, c in pairs(ns.db.chars) do
        if type(key) == "string" and OwnChats(c) then chars[#chars + 1] = key end
    end
    table.sort(chars)
    local ci, lines, li, newest = 0, nil, 0, 0
    local ticker
    local function Stop()
        if ticker then ticker:Cancel() end
        ticker = nil
    end
    local function Step()
        if gen ~= scanGen or not ns.db or not Recording() then Stop(); return end
        if InCombatLockdown and InCombatLockdown() then return end
        local now, budget, changed = time(), SCAN_BATCH, false
        while budget > 0 do
            if lines and li < #lines then
                li = li + 1
                budget = budget - 1
                local l = lines[li]
                local tags = ns.EnchantsIn(Plain(l[3]))
                if type(tags) == "table" and #tags > 0 and AddFlags(l[2], l[1], "w", tags) then changed = true end
            else
                -- This character is done (or none started yet): next one.
                if lines then ScanMarks()[chars[ci]] = newest end
                ci = ci + 1
                local key = chars[ci]
                if not key then
                    Stop()
                    Changed()   -- one redraw at the end
                    break
                end
                lines, newest = PendingLines(key, tonumber(ScanMarks()[key]) or 0, OldestKept(), now)
                li = 0
                budget = budget - 5
            end
        end
        -- Cached totals must see the new data; the screen redraws at the end.
        if changed then dirty = dirty + 1 end
    end
    -- An error stops the scan (reported once, not every step).
    ticker = C_Timer.NewTicker(SCAN_STEP, function()
        local ok, err, stack = ns.Call(Step)
        if not ok then
            Stop()
            ns.ReportError(err, stack)
        end
    end)
end

ns.On("PLAYER_LOGIN", function()
    C_Timer.NewTicker(TICK, ns.Safe(Tick))
    -- Early, so most of it is done by Sync's first hello (10 s); weeks it
    -- changes after that reach a linked account at its next sync hello.
    C_Timer.After(2, ns.Safe(ScanChats))
end)

---------------------------------------------------------------------------
-- Demand tab
---------------------------------------------------------------------------
-- Everything counts over the period picked on the shared bar (ns.Period,
-- top of this file). The table is one flat list, sorted by the column
-- header clicked (settings.demandSort / demandSortAsc).
---------------------------------------------------------------------------
local function Hours(w)
    return Num(w and w.secs) / 3600
end

-- The chart shows asks, or enchants you gave (the "Given" box).
local function ChartGiven()
    return ns.db.settings.demandGiven == true
end

local function ChartCount(w)
    if ChartGiven() then return Given(w, selRecipe) end
    return Count(w, selRecipe)
end

-- What a bar shows: the count, or the count per hour worked (nil when
-- under 10 minutes were worked, too little to divide by).
local function Value(w, perHour)
    local n = ChartCount(w)
    if not perHour then return n end
    local h = Hours(w)
    if h < 1 / 6 then return nil end
    return n / h
end

local function Fmt(v)
    if not v then return "-" end
    if v == math.floor(v) then return tostring(v) end
    return string.format("%.1f", v)
end

local function Tip(frame, lines)
    frame:SetScript("OnEnter", function(self)
        local l = lines
        if type(l) == "function" then l = l(self) end
        if not l then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        if type(l) == "table" then
            GameTooltip:AddLine(l[1], 1, 0.82, 0)
            -- l.nowrap: short fact lines, kept whole instead of wrapped to
            -- the (short) title's width.
            for i = 2, #l do GameTooltip:AddLine(l[i], 1, 1, 1, not l.nowrap) end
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
    b:SetScript("OnClick", function(self) onClick(self); Changed() end)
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

-- Names on this tab say the slot: "Enchant Weapon - Crusader" shows as
-- "Weapon: Crusader". (The ad keeps its short names, ns.EnchantLabel.)
local SLOT_RANK = {}
for i, s in ipairs({ "Weapon", "2H Weapon", "Off-Hand", "Shield", "Chest", "Cloak", "Bracer",
    "Gloves", "Boots", "Necklace" }) do SLOT_RANK[s] = i end

-- Slot and effect of a recipe name; slot is nil when it can't be told.
local slotCache = {}
local function SlotOf(recipe)
    local hit = slotCache[recipe]
    if hit then return hit[1], hit[2] end
    local slot, effect = recipe:match("^Enchant (.-) %- (.+)$")
    if not slot then
        -- Names without " - " ("Enchant Necklace Deflection"): the first
        -- word, when it's a slot.
        local rest = recipe:gsub("^Enchant ", "")
        local first, more = rest:match("^(%S+) (.+)$")
        if first and SLOT_RANK[first] then
            slot, effect = first, more
        else
            effect = rest
        end
    end
    if effect == nil or effect == "" then effect = recipe end
    slotCache[recipe] = { slot, effect }
    return slot, effect
end

local function Label(recipe)
    local slot, effect = SlotOf(recipe)
    return slot and (slot .. ": " .. effect) or effect
end

-- Sorting: the column picked, its direction (names A-Z first, numbers
-- biggest first, until clicked again).
local SORTS = { name = true, asks = true, given = true, prev = true, change = true }
local function SortKey()
    local s = ns.db.settings.demandSort
    return SORTS[s] and s or "asks"
end
local function SortAsc()
    local a = ns.db.settings.demandSortAsc
    if a == nil then return SortKey() == "name" end
    return a == true
end
local function SortBy(key)
    local s = ns.db.settings
    if SortKey() == key then
        s.demandSortAsc = not SortAsc()
    else
        s.demandSort, s.demandSortAsc = key, nil
    end
    Changed()
end

local SORT_HINT = "Click to sort by this; click again to reverse."

-- Table columns: title, width, right-aligned, header tooltip, sort key.
-- The before pair shows only when the weeks before have something to
-- compare with.
local COLUMNS = {
    { "Enchant", 230, false, { "Enchant", "What buyers whispered you for or got from you, with its slot. "
        .. "Click a row to chart it week by week. Hover a row for whispers vs enchants given.", SORT_HINT }, "name" },
    { "Asks", 56, true, { "Asks", "People who whispered you for it, or got it from you in a trade, in the "
        .. "weeks picked, added up week by week (each person counts once a week).", SORT_HINT }, "asks" },
    { "Given", 56, true, { "Given", "How many times you actually put it on someone's item in a completed "
        .. "trade (read from the trade window; two weapons = 2).", SORT_HINT }, "given" },
    { "Before", 74, true, nil, "prev" },
    { "Change", 60, true, { "Change", "Asks now minus asks in the weeks before.", SORT_HINT }, "change" },
}
local OPTIONAL_FROM = 4   -- columns from here on are the comparison pair

local function BeforeTip()
    local p = ns.Period.Get()
    local lines = { "Asks before", p.weeks == 1 and "People who asked for it the week before."
        or ("People who asked for it in the " .. Num(p.weeks) .. " weeks before.") }
    if p.to == WeekKey() then
        lines[#lines + 1] = "This week isn't over yet, so it usually looks lower than the weeks before."
    end
    lines[#lines + 1] = SORT_HINT
    return lines
end

local function SetupRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.sel:SetVertexColor(0.45, 0.6, 0.9, 0.25)
    row.cells = {}
    local x = 2
    for c, col in ipairs(COLUMNS) do
        local fs = Text(row)
        fs:SetPoint("LEFT", x, 0)
        fs:SetWidth(col[2] - 4)
        if col[3] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
        x = x + col[2]
    end
    row:SetScript("OnClick", function(self)
        if not self.recipe then return end
        selRecipe = (selRecipe ~= self.recipe) and self.recipe or nil
        Changed()
    end)
    Tip(row, function(self)
        if not self.recipe then return nil end
        local e = self.counts or {}
        return { nowrap = true, Label(self.recipe),
            "Whispered you for it: " .. Num(e.w),
            "Given: " .. Num(e.g),
            "Recipe: " .. self.recipe,
            "In your ad as: " .. ns.EnchantLabel(self.recipe),
            selRecipe == self.recipe and "Click to chart everyone asking again."
                or "Click to show this enchant on the chart." }
    end)
    return row
end

local function CreateBars(chart)
    chart.bars = {}
    for i = 1, CHART_WEEKS do
        local col = CreateFrame("Frame", nil, chart)
        col:EnableMouse(true)
        col.bar = col:CreateTexture(nil, "ARTWORK")
        col.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
        col.bar:SetPoint("BOTTOM", col, "BOTTOM", 0, 14)
        col.value = Text(col)
        col.value:SetJustifyH("CENTER")
        col.value:SetPoint("BOTTOM", col.bar, "TOP", 0, 1)
        col.label = Text(col)
        col.label:SetJustifyH("CENTER")
        col.label:SetPoint("BOTTOM", col, "BOTTOM", 0, 0)
        Tip(col, function(self)
            if not self.key then return nil end
            local w = Week(self.key)
            local lines = { "Week of " .. KeyDate(self.key, "%a %b %d"),
                (selRecipe and (Label(selRecipe) .. " asked: ") or "People asking: ") .. Count(w, selRecipe),
                (selRecipe and (Label(selRecipe) .. " given: ") or "Enchants given: ") .. Given(w, selRecipe) }
            local h = Hours(w)
            lines[#lines + 1] = string.format("Hours worked: %.1f", h)
            if w and w.secs > w.ownSecs then
                lines[#lines + 1] = string.format("  (this account %.1f, linked account %.1f)",
                    w.ownSecs / 3600, (w.secs - w.ownSecs) / 3600)
            end
            if h >= 1 / 6 then
                lines[#lines + 1] = "Per hour worked: " .. Fmt(math.floor(ChartCount(w) / h * 10 + 0.5) / 10)
                    .. (ChartGiven() and " given" or " asked")
            end
            if not selRecipe and w then
                lines[#lines + 1] = "Customers traded: " .. Num(w.customers)
            end
            lines[#lines + 1] = "Click to show just this week (here and on Sales)."
            return lines
        end)
        col:SetScript("OnMouseUp", ns.Safe(function(self)
            if self.key then ns.Period.Set(self.key) end
        end))
        chart.bars[i] = col
    end
end

local function Reset(btn)
    if btn.armed and GetTime() - btn.armed < 4 then
        ns.db.askLog = nil
        MarkAllScanned()   -- or the login scan would read Conversations back in
        selRecipe, btn.armed = nil, nil
        ns.Print("demand history cleared.")
    else
        btn.armed = GetTime()
        C_Timer.After(4.1, ns.Safe(function() Changed() end))
    end
end

-- Stat tiles under the top line: big number, small label, a tooltip.
local TILES = {
    { "asks", "Asks" }, { "given", "Given" }, { "traded", "Traded" }, { "perhour", "Per hour" },
}
local TILE_TIPS = {
    asks = function()
        return { "Asks",
            "People who whispered you naming an enchant, or got one from you in a trade, in the weeks "
                .. "picked, added up week by week. Read from your Conversations (Archive included) and "
                .. "your trades; Board posts in trade chat don't count.",
            "Includes what your linked account recorded; each buyer counts once a week." }
    end,
    given = function()
        return { "Given",
            "Enchants you actually put on someone's item in a completed trade in the weeks picked "
                .. "(read from the trade window). Every enchant counts: two weapons = 2." }
    end,
    traded = function()
        return { "Traded",
            "People who asked (or got an enchant) and finished a trade with you while you were working, "
                .. "added up week by week." }
    end,
    perhour = function(w)
        local lines = { ChartGiven() and "Enchants given per hour worked" or "Asks per hour worked",
            string.format("Hours worked: %.1f (working trade, not paused)", Hours(w)) }
        if w and w.secs > w.ownSecs then
            lines[#lines + 1] = string.format("This account %.1f h, linked account %.1f h.",
                w.ownSecs / 3600, (w.secs - w.ownSecs) / 3600)
        end
        lines[#lines + 1] = "Shows - until 10 minutes have been worked."
        return lines
    end,
}

local function MakeTile(i, id, label)
    local t = ns.Skin.Tile(panel, label, { 0.45, 0.6, 0.9 })
    t:SetPoint("TOPLEFT", 4 + (i - 1) * (ns.Skin.TILE_W + ns.Skin.TILE_GAP), -26)
    Tip(t, function() return TILE_TIPS[id](panel.shown) end)
    return t
end

local function Check(anchor, label, onClick, tip)
    local cb = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    cb:SetSize(22, 22)
    if anchor then cb:SetPoint("LEFT", anchor, "RIGHT", 10, 0) else cb:SetPoint("TOPLEFT", 4, 1) end
    cb.text = Text(panel)
    cb.text:SetPoint("LEFT", cb, "RIGHT", 2, 0)
    cb.text:SetText(label)
    cb:SetScript("OnClick", function(self)
        onClick(self:GetChecked() and true or nil)
        Changed()
    end)
    Tip(cb, tip)
    ns.Skin.Check(cb)
    return cb
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)

    -- Solid dark background, so the game world doesn't show through.
    panel.bg = panel:CreateTexture(nil, "BACKGROUND")
    panel.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    panel.bg:SetVertexColor(0.05, 0.05, 0.07, 0.92)
    panel.bg:SetAllPoints()

    -- Top line: recording switch, chart options, reset.
    panel.rec = Check(nil, "Record", function(on)
        ns.db.settings.demandOff = (not on) and true or nil
        -- Turned off: whispers from now on stay uncounted (the login scan
        -- skips them too). Turning it on leaves unread history alone.
        if not on then MarkAllScanned() end
    end, "Count what buyers whisper you for and the enchants you give them. Untick to stop recording "
        .. "(history is kept; whispers while it's off never count).")
    panel.per = Check(panel.rec.text, "Per hour", function(on)
        ns.db.settings.demandPerHour = on
    end, "Chart asks per hour worked instead of the total, so a week you worked less isn't mistaken for a quiet week. "
        .. "Whispers count whenever they came, so this is a rough guide.")
    panel.giv = Check(panel.per.text, "Given", function(on)
        ns.db.settings.demandGiven = on
    end, "Chart the enchants you actually gave (put on their item in a completed trade) "
        .. "instead of what people asked for.")

    panel.reset = Button(panel, "Reset", 70, Reset,
        "Erase all demand history, every week, on this account. Click twice to confirm. "
        .. "A linked account keeps its own copy and sends it back when you next sync: reset there too to start over.")
    panel.reset:SetPoint("TOPRIGHT", -4, 0)

    -- Stat tiles.
    panel.tiles = {}
    for i, t in ipairs(TILES) do panel.tiles[t[1]] = MakeTile(i, t[1], t[2]) end
    panel.off = Text(panel)
    panel.off:SetPoint("LEFT", panel.tiles.perhour, "RIGHT", 10, 0)
    panel.off:SetText("|cffff6060Recording is off|r")

    -- The weeks counted (shared with the Sales view).
    panel.period = ns.Period.Bar(panel)
    panel.period:SetPoint("TOPLEFT", 4, -58)

    -- Chart at the bottom.
    local chart = CreateFrame("Frame", nil, panel)
    chart:SetPoint("BOTTOMLEFT", 4, 0)
    chart:SetPoint("BOTTOMRIGHT", -4, 0)
    chart:SetHeight(CHART_H + 30)
    chart.title = Text(chart)
    chart.title:SetPoint("TOPLEFT", 2, 0)
    chart.title:SetPoint("TOPRIGHT", -2, 0)
    chart.base = chart:CreateTexture(nil, "BORDER")
    chart.base:SetTexture("Interface\\Buttons\\WHITE8x8")
    chart.base:SetVertexColor(1, 1, 1, 0.15)
    chart.base:SetHeight(1)
    chart.base:SetPoint("BOTTOMLEFT", 0, 13)
    chart.base:SetPoint("BOTTOMRIGHT", 0, 13)
    CreateBars(chart)
    panel.chart = chart

    -- Table between the bar and the chart: headers (click to sort), then a
    -- scroll list.
    panel.heads = {}
    local x = 6
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
        h:SetSize(col[2], 14)
        h:SetPoint("TOPLEFT", x, -84)
        h:EnableMouse(true)
        h.text = Text(h, "GameFontNormalSmall")
        h.text:SetAllPoints()
        if col[3] then h.text:SetJustifyH("RIGHT") end
        h.sortKey = col[5]
        h:SetScript("OnMouseUp", ns.Safe(function(self) SortBy(self.sortKey) end))
        Tip(h, col[4] or BeforeTip)
        panel.heads[c] = h
        x = x + col[2]
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsDemandScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -100)
    scroll:SetPoint("BOTTOMRIGHT", chart, "TOPRIGHT", -22, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}
    return panel
end

local function Change(now, before)
    if before == 0 and now > 0 then return "|cff60c060new|r" end
    local d = now - before
    if d > 0 then return "|cff60c060+" .. d .. "|r" end
    if d < 0 then return "|cffe07070" .. d .. "|r" end
    return "|cff8888880|r"
end

-- Every enchant asked for or given in the period, one flat list, sorted by
-- the column picked. Ties go by name, so the order is always the same.
local function Lines(w, last, compare)
    local recipes, seen = {}, {}
    for recipe, e in pairs(Asks(w) or {}) do
        if type(recipe) == "string" and type(e) == "table" and (Num(e.n) > 0 or Num(e.g) > 0) then
            recipes[#recipes + 1] = recipe
            seen[recipe] = true
        end
    end
    -- Keep a charted enchant listed even when nobody asked for it.
    if selRecipe and not seen[selRecipe] then recipes[#recipes + 1] = selRecipe end
    local lines = {}
    for _, r in ipairs(recipes) do
        local e = Asks(w) and Asks(w)[r]
        local n, g = Count(w, r), Given(w, r)
        local before = compare and Count(last, r) or 0
        lines[#lines + 1] = { recipe = r, counts = type(e) == "table" and e or {}, name = Label(r):lower(),
            asks = n, given = g, prev = before, change = n - before,
            Label(r), tostring(n), g > 0 and ("|cff60c060" .. g .. "|r") or "0",
            tostring(before), Change(n, before) }
    end
    local key, asc = SortKey(), SortAsc()
    if not compare and (key == "prev" or key == "change") then key, asc = "asks", false end
    table.sort(lines, function(a, b)
        local va, vb = a[key], b[key]
        if va ~= vb then
            if asc then return va < vb end
            return va > vb
        end
        if a.name ~= b.name then return a.name < b.name end
        return a.recipe < b.recipe
    end)
    return lines
end

local function DrawTable(p, w, last, compare)
    local lines = Lines(w, last, compare)
    if #lines == 0 then
        lines[1] = { note = true, (p.to == WeekKey())
            and "|cff888888Nothing yet. Enchants buyers whisper you for, and ones you give, show here.|r"
            or "|cff888888Nothing recorded in these weeks.|r" }
    end

    -- Headers: the sort column gets v (biggest first) or ^ (smallest first).
    local key, asc = SortKey(), SortAsc()
    if not compare and (key == "prev" or key == "change") then key, asc = "asks", false end
    for c, h in ipairs(panel.heads) do
        local title = COLUMNS[c][1]
        if c == OPTIONAL_FROM then title = p.weeks == 1 and "Wk before" or ("Prev " .. Num(p.weeks) .. " wk") end
        if h.sortKey == key then title = title .. (asc and " ^" or " v") end
        h.text:SetText(title)
        h:SetShown(c < OPTIONAL_FROM or compare)
    end
    local full = math.max(100, panel.scroll:GetWidth() - 8)
    local rows = panel.rows
    for i, line in ipairs(lines) do
        local row = rows[i] or SetupRow(panel.list, i)
        rows[i] = row
        local isRecipe = not line.note
        row.recipe = isRecipe and line.recipe or nil
        row.counts = isRecipe and line.counts or nil
        row:EnableMouse(isRecipe)
        row.sel:SetShown(isRecipe and line.recipe == selRecipe)
        for c, fs in ipairs(row.cells) do
            fs:SetText(line[c] or "")
            fs:SetShown(c == 1 or (isRecipe and (c < OPTIONAL_FROM or compare)))
        end
        row.cells[1]:SetWidth(isRecipe and (COLUMNS[1][2] - 4) or full)
        row:Show()
    end
    for i = #lines + 1, #rows do
        rows[i].recipe, rows[i].counts = nil, nil
        rows[i]:Hide()
    end
    panel.list:SetWidth(math.max(1, panel.scroll:GetWidth()))
    panel.list:SetHeight(math.max(1, #lines * ROW_H))
end

local function HasData(w)
    return w ~= nil and (Num(w.people) > 0 or Num(w.given) > 0 or Num(w.secs) > 0)
end

local function DrawChart(p)
    local chart = panel.chart
    local perHour = ns.db.settings.demandPerHour == true
    local what = ChartGiven() and (selRecipe and (Label(selRecipe) .. " given") or "Enchants given")
        or (selRecipe and Label(selRecipe) or "Everyone asking")
    chart.title:SetText("|cffd0d0d0" .. what
        .. (perHour and ", per hour worked" or "") .. "|r  |cff888888- bright = weeks counted. "
        .. (selRecipe and "Click its row again for everyone." or "Click an enchant to chart it.") .. "|r")

    -- Of the 8 weeks ending with the last one counted, only those with
    -- something recorded (that last week always).
    local keys, values, top = {}, {}, 0
    for i = 1, CHART_WEEKS do
        local k = ShiftKey(p.to, i - CHART_WEEKS)
        local w = Week(k)
        if k == p.to or HasData(w) then
            keys[#keys + 1] = k
            local v = Value(w, perHour)
            values[#keys] = v
            if v and v > top then top = v end
        end
    end
    local width = chart:GetWidth()
    if not width or width < 50 then width = 400 end
    local slot = width / CHART_WEEKS
    local now = WeekKey()
    for i, col in ipairs(chart.bars) do
        local k = keys[i]
        col.key = k
        if not k then
            col:Hide()
        else
            col:ClearAllPoints()
            col:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (i - 1) * slot, 0)
            col:SetSize(slot, CHART_H + 16)
            local v = values[i]
            col.bar:SetWidth(math.min(40, math.max(4, slot - 12)))
            local frac = (top > 0 and v) and (v / top) or 0
            col.bar:SetHeight(math.max(1, frac * (CHART_H - 14)))
            if ns.Period.Contains(k, p) then
                col.bar:SetVertexColor(0.45, 0.6, 0.9, 0.9)
            else
                col.bar:SetVertexColor(0.45, 0.5, 0.6, 0.45)
            end
            local display = v and (perHour and Fmt(math.floor(v * 10 + 0.5) / 10) or Fmt(v)) or "-"
            col.value:SetText(display)
            col.label:SetText((k == now) and "this wk" or KeyDate(k, "%b %d"))
            col:Show()
        end
    end
end

function ns.CreateDemandPanel(parent)
    if not panel then Build(parent) end
    ns.Skin.Fonts(panel, 3)
    -- Keep the tile numbers big when the theme font is applied.
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    -- Clicking a box's words ticks it too: stretch each box's click area
    -- over its label (measured now, after the theme font is applied).
    for _, cb in ipairs({ panel.rec, panel.per, panel.giv }) do
        local w = cb.text and cb.text:GetStringWidth() or 0
        if not w or w <= 0 then w = 30 end
        cb:SetHitRectInsets(0, -(w + 4), 0, 0)
    end
    return panel
end

function ns.RefreshDemandPanel()
    if not panel or not panel:IsShown() then return end
    local p = ns.Period.Get()
    -- The window refreshes every second; only redraw when something changed.
    local sig = table.concat({ dirty, p.value, p.to, selRecipe or "", tostring(ns.db.settings.demandPerHour),
        tostring(ns.db.settings.demandGiven), SortKey(), tostring(SortAsc()),
        tostring(ns.db.settings.demandOff), math.floor(panel:GetWidth() + 0.5),
        tostring(panel.reset.armed), date("%Y-%m-%d") }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    local w = Span(p.from, p.to)
    -- The weeks before, when they're all still kept.
    local b = ns.Period.Before(p)
    local last = b and b.from >= OldestKept() and Span(b.from, b.to) or nil
    local compare = last ~= nil and (Num(last.people) > 0 or Num(last.given) > 0)
    panel.shown = w
    panel.period.Update()
    panel.rec:SetChecked(Recording())
    panel.per:SetChecked(ns.db.settings.demandPerHour == true)
    panel.giv:SetChecked(ChartGiven())
    if panel.reset.armed and GetTime() - panel.reset.armed < 4 then
        panel.reset:SetText("|cffff6060Sure?|r")
    else
        panel.reset.armed = nil
        panel.reset:SetText("Reset")
    end

    local h = Hours(w)
    local tiles = panel.tiles
    tiles.asks.num:SetText(tostring(Count(w)))
    tiles.given.num:SetText("|cff60c060" .. Num(w and w.given) .. "|r")
    tiles.traded.num:SetText(tostring(Num(w and w.customers)))
    local perN = ChartGiven() and Num(w and w.given) or Count(w)
    tiles.perhour.num:SetText(h >= 1 / 6 and Fmt(math.floor(perN / h * 10 + 0.5) / 10) or "-")
    panel.off:SetShown(not Recording())

    DrawTable(p, w, last, compare)
    DrawChart(p)
end

local resetArmed
ns.AddCommand("demand", "open the Demand view on the Sales tab (what buyers ask for, week by week); 'reset' erases it", function(arg)
    if (arg or ""):lower() == "reset" then
        -- Typed twice within 10 seconds, so a stray command can't erase it.
        if resetArmed and GetTime() - resetArmed < 10 then
            ns.db.askLog = nil
            MarkAllScanned()
            selRecipe, resetArmed = nil, nil
            dirty = dirty + 1
            ns.Print("demand history cleared.")
        else
            resetArmed = GetTime()
            ns.Print("this erases every week of demand history. Type /poogey demand reset again within 10 seconds to confirm.")
        end
        return
    end
    if ns.ShowTab then ns.ShowTab("demand") end
end)
