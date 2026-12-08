-- PoogeyTools: Trade demand
-- Counts what buyers ask for while you work trade, week by week, so you can
-- see which enchants are wanted and tune your ad. Shown on the Demand tab.
--   * Board posts (Trade.lua calls ns.DemandNote once a post has passed the
--     buyer / ignore / repeat / block filters) count every buyer, with or
--     without a recognised enchant.
--   * Whispers count only when they name an enchant, so "ty", guild chat
--     and your other characters don't count as demand.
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
local ROW_H = 16
local CHART_H = 70           -- bar area height

local tradeTarget            -- who the open trade window is with
local panel
local selWeek                -- week shown on the tab; nil = this week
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
-- Saved data: ns.db.askLog
--   weeks  = { [week] = { who = { [name] = person }, secs = n, rev = time } }
--   remote = { [accountId] = { [week] = same } }   -- from linked accounts
--   person = { a = true (asked), c = true (traded), e = { [recipe] = "w"/"b"/"wb" } }
-- Totals are worked out from the people, merged across accounts, so a
-- buyer both accounts saw counts once. Everything read is type-checked:
-- old or odd data is ignored, never trusted.
---------------------------------------------------------------------------
local function Num(v) return tonumber(v) or 0 end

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
    local links = ns.db and ns.db.links
    if type(log) ~= "table" or type(log.remote) ~= "table" or type(links) ~= "table" then return out end
    for id, weeks in pairs(log.remote) do
        if links[id] ~= nil and type(weeks) == "table" then out[#out + 1] = weeks end
    end
    return out
end

-- The week as shown: everyone on this account and linked accounts, merged.
-- { people, untagged, customers, secs, ownSecs, asks = { [recipe] = { n, w, b } } }
-- Cached until something changes (the tab and tooltips ask often).
local cache, cacheDirty = {}, nil
local function Week(key)
    if not ns.db or not key then return nil end
    -- Linking, unlinking or a newly synced character changes the totals too.
    local nLinks, nChars = 0, 0
    if type(ns.db.links) == "table" then for _ in pairs(ns.db.links) do nLinks = nLinks + 1 end end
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

    local merged = {}   -- name -> { a, c, e = { recipe -> { w, b } } }
    local view = { people = 0, untagged = 0, customers = 0, secs = 0,
        ownSecs = own and Num(own.secs) or 0, asks = {} }
    for _, w in ipairs(sources) do
        view.secs = view.secs + Num(w.secs)
        for name, p in pairs(w.who) do
            if type(name) == "string" and type(p) == "table" then
                local m = merged[name]
                if not m then m = { e = {} }; merged[name] = m end
                m.a = m.a or p.a == true
                m.c = m.c or p.c == true
                if type(p.e) == "table" then
                    for r, f in pairs(p.e) do
                        if type(r) == "string" and type(f) == "string" then
                            local me = m.e[r] or {}
                            m.e[r] = me
                            me.w = me.w or f:find("w", 1, true) ~= nil
                            me.b = me.b or f:find("b", 1, true) ~= nil
                        end
                    end
                end
            end
        end
    end
    for name, m in pairs(merged) do
        if not IsOwnChar(name) then
            local named = next(m.e) ~= nil
            if m.a or named then
                view.people = view.people + 1
                if not named then view.untagged = view.untagged + 1 end
            end
            if m.c then view.customers = view.customers + 1 end
            for r, me in pairs(m.e) do
                local a = view.asks[r] or { n = 0, w = 0, b = 0 }
                view.asks[r] = a
                a.n = a.n + 1
                if me.w then a.w = a.w + 1 end
                if me.b then a.b = a.b + 1 end
            end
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

-- Logs one ask. source: "b" (Board) or "w" (whisper). wants: recipe names.
function ns.DemandNote(name, source, wants)
    if not Recording() or type(name) ~= "string" or name == "" then return end
    if source ~= "b" and source ~= "w" then return end
    local tags = {}
    if type(wants) == "table" then
        for _, r in ipairs(wants) do
            if type(r) == "string" then tags[#tags + 1] = r end
        end
    end
    if source == "w" and #tags == 0 then return end
    if IsOwnChar(name) then return end

    local key = WeekKey()
    local w = OwnWeek(key, true)
    local p = Person(w, name)
    if not p then return end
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
        MarkPending(key, name)
        Changed()
    end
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
                        parts[#parts + 1] = index[rec] .. f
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
                        local idx, flags = part:match("^(%d+)([wb]+)$")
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

ns.On("CHAT_MSG_WHISPER", function(_, text, sender, ...)
    if not Recording() or not Working() or type(text) ~= "string" then return end
    if AnySecret(text, sender, (select(10, ...))) or not ns.EnchantsIn then return end
    local name = ShortName(sender)
    if not name then return end
    ns.DemandNote(name, "w", ns.EnchantsIn(Plain(text)))
end)

-- A finished trade with someone who asked this week (or is on your
-- Requests list) counts as one customer, once per person per week.
ns.On("TRADE_SHOW", function()
    local n = UnitName("NPC")
    tradeTarget = not AnySecret(n) and ShortName(n) or nil
end)

local function OnRequestsList(name)
    local c = ns.db.chars[ns.CharKey()]
    local reqs = type(c) == "table" and type(c.trade) == "table" and c.trade.requests
    return type(reqs) == "table" and reqs[name] ~= nil
end

ns.On("UI_INFO_MESSAGE", function(_, a, b)
    if AnySecret(a, b) then return end
    local msg = type(b) == "string" and b or a
    if msg ~= ERR_TRADE_COMPLETE then return end
    local name = tradeTarget
    tradeTarget = nil
    if not name or not Recording() or not Working() or IsOwnChar(name) then return end
    local key = WeekKey()
    local w = OwnWeek(key, true)
    local existing = type(w.who[name]) == "table" and w.who[name]
    if existing and existing.c then return end
    if not existing and not OnRequestsList(name) then return end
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

ns.On("PLAYER_LOGIN", function()
    C_Timer.NewTicker(TICK, ns.Safe(Tick))
end)

---------------------------------------------------------------------------
-- Demand tab
---------------------------------------------------------------------------
local function Hours(w)
    return Num(w and w.secs) / 3600
end

-- What a bar shows: people asking, or people per hour worked (nil when
-- under 10 minutes were worked, too little to divide by).
local function Value(w, perHour)
    local n = Count(w, selRecipe)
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

-- Table columns: title, width, right-aligned, header tooltip.
local COLUMNS = {
    { "Enchant", 150, false, "What buyers asked for. Click a row to chart it week by week." },
    { "Asks", 44, true, "Different people who asked for it this week (each person counts once)." },
    { "Last wk", 52, true, "The same, the week before." },
    { "Change", 52, true, "This week minus last week." },
    { "Whisper", 56, true, "People who named it in a whisper to you." },
    { "Board", 48, true, "People who asked for it in a chat post that reached your Board." },
}

local function SetupRow(parent, i)
    local row = CreateFrame("Button", nil, parent)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetAllPoints()
    row.sel:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.sel:SetVertexColor(1, 0.82, 0, 0.18)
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
        return { ns.EnchantLabel(self.recipe), self.recipe,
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
            local w = Week(self.key)
            local lines = { "Week of " .. KeyDate(self.key, "%a %b %d"),
                (selRecipe and (ns.EnchantLabel(selRecipe) .. ": ") or "People asking: ") .. Count(w, selRecipe) }
            local h = Hours(w)
            lines[#lines + 1] = string.format("Hours worked: %.1f", h)
            if w and w.secs > w.ownSecs then
                lines[#lines + 1] = string.format("  (this account %.1f, linked account %.1f)",
                    w.ownSecs / 3600, (w.secs - w.ownSecs) / 3600)
            end
            if h >= 1 / 6 then
                lines[#lines + 1] = "Per hour worked: " .. Fmt(math.floor(Count(w, selRecipe) / h * 10 + 0.5) / 10)
            end
            if not selRecipe and w then
                lines[#lines + 1] = "No specific enchant: " .. Num(w.untagged)
                lines[#lines + 1] = "Customers traded: " .. Num(w.customers)
            end
            lines[#lines + 1] = "Click to show this week in the table."
            return lines
        end)
        col:SetScript("OnMouseUp", function(self)
            selWeek = (self.key ~= WeekKey()) and self.key or nil
            Changed()
        end)
        chart.bars[i] = col
    end
end

local function Reset(btn)
    if btn.armed and GetTime() - btn.armed < 4 then
        ns.db.askLog = nil
        selWeek, selRecipe, btn.armed = nil, nil, nil
        ns.Print("demand history cleared.")
    else
        btn.armed = GetTime()
        C_Timer.After(4.1, ns.Safe(function() Changed() end))
    end
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)

    -- Top line: week picker, recording switch, reset.
    panel.prev = Button(panel, "<", 24, function()
        selWeek = ShiftKey(selWeek or WeekKey(), -1)
    end, "Show the week before.")
    panel.prev:SetPoint("TOPLEFT", 4, 0)
    panel.week = Text(panel, "GameFontNormal")
    panel.week:SetPoint("LEFT", panel.prev, "RIGHT", 6, 0)
    panel.week:SetWidth(150)
    panel.week:SetJustifyH("CENTER")
    panel.next = Button(panel, ">", 24, function()
        local nxt = ShiftKey(selWeek or WeekKey(), 1)
        selWeek = (nxt < WeekKey()) and nxt or nil
    end, "Show the week after (up to this week).")
    panel.next:SetPoint("LEFT", panel.week, "RIGHT", 6, 0)

    panel.reset = Button(panel, "Reset", 70, Reset,
        "Erase all demand history, every week, on this account. Click twice to confirm. "
        .. "A linked account keeps its own copy and sends it back when you next sync: reset there too to start over.")
    panel.reset:SetPoint("TOPRIGHT", -4, 0)

    local rec = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    rec:SetSize(22, 22)
    rec:SetPoint("TOPLEFT", panel.next, "TOPRIGHT", 12, 1)
    rec.text = Text(panel)
    rec.text:SetPoint("LEFT", rec, "RIGHT", 2, 0)
    rec.text:SetText("Record")
    rec:SetScript("OnClick", function(self)
        ns.db.settings.demandOff = (not self:GetChecked()) and true or nil
        Changed()
    end)
    Tip(rec, "Count what buyers ask for while you're working trade. Untick to stop recording (history is kept).")
    ns.Skin.Check(rec)
    panel.rec = rec

    local per = CreateFrame("CheckButton", nil, panel, "UICheckButtonTemplate")
    per:SetSize(22, 22)
    per:SetPoint("LEFT", rec.text, "RIGHT", 10, 0)
    per.text = Text(panel)
    per.text:SetPoint("LEFT", per, "RIGHT", 2, 0)
    per.text:SetText("Per hour")
    per:SetScript("OnClick", function(self)
        ns.db.settings.demandPerHour = self:GetChecked() and true or nil
        Changed()
    end)
    Tip(per, "Chart asks per hour worked instead of the total, so a week you worked less isn't mistaken for a quiet week.")
    ns.Skin.Check(per)
    panel.per = per

    -- Summary line.
    panel.summary = Text(panel)
    panel.summary:SetPoint("TOPLEFT", 6, -26)
    panel.summary:SetPoint("TOPRIGHT", -6, -26)
    local sumHover = CreateFrame("Frame", nil, panel)
    sumHover:SetPoint("TOPLEFT", panel.summary, "TOPLEFT", 0, 2)
    sumHover:SetPoint("BOTTOMRIGHT", panel.summary, "BOTTOMRIGHT", 0, -2)
    sumHover:EnableMouse(true)
    Tip(sumHover, { "This week at a glance",
        "Asked: different people who asked for an enchant (Board posts or whispers naming one).",
        "Vague: asked without naming an enchant.",
        "Hours worked: time spent working trade, not paused, on both linked accounts. Per hour = asked / hours.",
        "Includes what your linked account recorded (each buyer counts once).",
        "Traded: people who asked and then finished a trade with you." })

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
    chart.base:SetVertexColor(1, 1, 1, 0.25)
    chart.base:SetHeight(1)
    chart.base:SetPoint("BOTTOMLEFT", 0, 13)
    chart.base:SetPoint("BOTTOMRIGHT", 0, 13)
    CreateBars(chart)
    panel.chart = chart

    -- Table between the summary and the chart: headers, then a scroll list.
    panel.heads = {}
    local x = 6
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
        h:SetSize(col[2], 14)
        h:SetPoint("TOPLEFT", x, -42)
        h:EnableMouse(true)
        h.text = Text(h, "GameFontNormalSmall")
        h.text:SetAllPoints()
        h.text:SetText(col[1])
        if col[3] then h.text:SetJustifyH("RIGHT") end
        Tip(h, col[4])
        panel.heads[c] = h
        x = x + col[2]
    end
    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsDemandScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -58)
    scroll:SetPoint("BOTTOMRIGHT", chart, "TOPRIGHT", -22, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}
    return panel
end

local function SortedAsks(w)
    local out = {}
    for recipe, e in pairs(Asks(w) or {}) do
        if type(recipe) == "string" and type(e) == "table" and Num(e.n) > 0 then
            out[#out + 1] = recipe
        end
    end
    local labels = {}
    for _, r in ipairs(out) do labels[r] = ns.EnchantLabel(r) end
    table.sort(out, function(a, b)
        local na, nb = Count(w, a), Count(w, b)
        if na ~= nb then return na > nb end
        return labels[a] < labels[b]
    end)
    return out
end

local function Change(now, before)
    if before == 0 and now > 0 then return "|cff00ff00new|r" end
    local d = now - before
    if d > 0 then return "|cff00ff00+" .. d .. "|r" end
    if d < 0 then return "|cffff6060" .. d .. "|r" end
    return "|cff8888880|r"
end

local function DrawTable(key, w, last)
    local recipes = SortedAsks(w)
    -- Keep a charted enchant listed even in a week nobody asked for it.
    if selRecipe then
        local listed = false
        for _, r in ipairs(recipes) do if r == selRecipe then listed = true; break end end
        if not listed then recipes[#recipes + 1] = selRecipe end
    end
    local lines = {}
    for _, r in ipairs(recipes) do
        local e = Asks(w) and Asks(w)[r]
        e = type(e) == "table" and e or {}
        local n, before = Count(w, r), Count(last, r)
        lines[#lines + 1] = { recipe = r, ns.EnchantLabel(r), tostring(n), tostring(before),
            Change(n, before), tostring(Num(e.w)), tostring(Num(e.b)) }
    end
    if w and Num(w.untagged) > 0 then
        lines[#lines + 1] = { "|cff888888No specific enchant|r", tostring(Num(w.untagged)),
            tostring(Num(last and last.untagged)), Change(Num(w.untagged), Num(last and last.untagged)), "", "" }
    end
    if #lines == 0 then
        lines[1] = { (key == WeekKey())
            and "|cff888888Nothing yet. Board buyers and enchants named in whispers show here while you work.|r"
            or "|cff888888Nothing recorded this week.|r" }
    end

    local rows = panel.rows
    for i, line in ipairs(lines) do
        local row = rows[i] or SetupRow(panel.list, i)
        rows[i] = row
        row.recipe = line.recipe
        row.sel:SetShown(line.recipe ~= nil and line.recipe == selRecipe)
        local wide = #lines == 1 and not line.recipe and not line[2]
        for c, fs in ipairs(row.cells) do
            fs:SetText(line[c] or "")
            fs:SetShown(c == 1 or not wide)
        end
        row.cells[1]:SetWidth(wide and math.max(100, panel.scroll:GetWidth() - 8) or (COLUMNS[1][2] - 4))
        row:Show()
    end
    for i = #lines + 1, #rows do rows[i]:Hide() end
    panel.list:SetWidth(math.max(1, panel.scroll:GetWidth()))
    panel.list:SetHeight(math.max(1, #lines * ROW_H))
end

local function DrawChart(key)
    local chart = panel.chart
    local perHour = ns.db.settings.demandPerHour == true
    chart.title:SetText("|cffffd100" .. (selRecipe and ns.EnchantLabel(selRecipe) or "Everyone asking")
        .. (perHour and ", per hour worked" or "") .. "|r  |cff888888- last " .. CHART_WEEKS
        .. " weeks" .. (selRecipe and ". Click its row again for everyone." or ". Click an enchant above to chart it.") .. "|r")

    -- The 8 calendar weeks ending with the one shown (empty weeks are 0).
    local keys, values, top = {}, {}, 0
    for i = 1, CHART_WEEKS do
        keys[i] = ShiftKey(key, i - CHART_WEEKS)
        values[i] = Value(Week(keys[i]), perHour)
        if values[i] and values[i] > top then top = values[i] end
    end
    local width = chart:GetWidth()
    if not width or width < 50 then width = 400 end
    local slot = width / CHART_WEEKS
    local now = WeekKey()
    for i, col in ipairs(chart.bars) do
        col.key = keys[i]
        col:ClearAllPoints()
        col:SetPoint("BOTTOMLEFT", chart, "BOTTOMLEFT", (i - 1) * slot, 0)
        col:SetSize(slot, CHART_H + 16)
        local v = values[i]
        col.bar:SetWidth(math.max(4, slot - 12))
        local frac = (top > 0 and v) and (v / top) or 0
        col.bar:SetHeight(math.max(1, frac * (CHART_H - 14)))
        if keys[i] == key then
            col.bar:SetVertexColor(1, 0.82, 0, 0.9)
        else
            col.bar:SetVertexColor(0.35, 0.6, 1, 0.75)
        end
        local display = v and (perHour and Fmt(math.floor(v * 10 + 0.5) / 10) or Fmt(v)) or "-"
        col.value:SetText(display)
        col.label:SetText((keys[i] == now) and "this wk" or KeyDate(keys[i], "%b %d"))
    end
end

function ns.CreateDemandPanel(parent)
    if not panel then Build(parent) end
    ns.Skin.Fonts(panel, 3)
    return panel
end

function ns.RefreshDemandPanel()
    if not panel or not panel:IsShown() then return end
    local now = WeekKey()
    if selWeek and selWeek >= now then selWeek = nil end
    local key = selWeek or now
    -- The window refreshes every second; only redraw when something changed.
    local sig = table.concat({ dirty, key, now, selRecipe or "", tostring(ns.db.settings.demandPerHour),
        tostring(ns.db.settings.demandOff), math.floor(panel:GetWidth() + 0.5),
        tostring(panel.reset.armed) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    local w, last = Week(key), Week(ShiftKey(key, -1))
    panel.week:SetText(key == now and "This week" or ("Week of " .. KeyDate(key, "%b %d")))
    if key ~= now then panel.next:Enable() else panel.next:Disable() end
    panel.rec:SetChecked(Recording())
    panel.per:SetChecked(ns.db.settings.demandPerHour == true)
    if panel.reset.armed and GetTime() - panel.reset.armed < 4 then
        panel.reset:SetText("|cffff6060Sure?|r")
    else
        panel.reset.armed = nil
        panel.reset:SetText("Reset")
    end

    local h = Hours(w)
    local parts = { "|cffffd100" .. Count(w) .. "|r asked" }
    if w and Num(w.untagged) > 0 then parts[#parts + 1] = Num(w.untagged) .. " vague" end
    parts[#parts + 1] = string.format("%.1f h worked", h)
    if h >= 1 / 6 then parts[#parts + 1] = Fmt(math.floor(Count(w) / h * 10 + 0.5) / 10) .. " per hour" end
    parts[#parts + 1] = Num(w and w.customers) .. " traded"
    local text = table.concat(parts, "|cff888888,|r  ")
    if not Recording() then text = text .. "  |cffff6060(off)|r" end
    panel.summary:SetText(text)

    DrawTable(key, w, last)
    DrawChart(key)
end

local resetArmed
ns.AddCommand("demand", "open the Demand tab (what buyers ask for, week by week); 'reset' erases it", function(arg)
    if (arg or ""):lower() == "reset" then
        -- Typed twice within 10 seconds, so a stray command can't erase it.
        if resetArmed and GetTime() - resetArmed < 10 then
            ns.db.askLog = nil
            selWeek, selRecipe, resetArmed = nil, nil, nil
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
