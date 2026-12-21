-- PoogeyTools: Raid Sync with the raid planner website
-- (forever.poogeyspalace.com/raids). Addons can't reach the internet, so a
-- small helper outside the game (RaidSync.ps1, "Raid Sync.bat") trades
-- files with the site:
--   down: it writes PoogeyWebData.lua (loaded by the .toc just before this
--     file) as ns.WebDataText = the site's tab-separated lines. This file
--     parses that text; it never runs anything from the site.
--   up: at logout and /reload this file writes ns.db.webOut, one string of
--     "~"-separated lines with "^"-separated fields, that the helper reads
--     from the saved file and sends. Only your own whisper results, marks and
--     "came with" links; never whisper text.
--
-- THIS FILE SHIPS IN TWO ADDONS (like Crew.lua and RaidPlan.lua): Poogey
-- Tools and Poogey Raid both load it after RaidTest.lua.
--
-- Saved (ns.db.web, every field optional): { seen = the site time of the
-- data last announced, pick = { raid = site raid id, plan = in-game plan id },
-- importAt = time() of the last "web use", groups = { [in-game link id] =
-- site group id } from that import, echo / echoL = { [playerKey] = at } of
-- marks and links the site itself set (not sent back up), queue = { [playerKey] = { n, s, k, by,
-- at, raid } } your raid whisper results not yet older than QUEUE_KEEP }.
-- ns.db.webOut: the upload text (rebuilt at every logout).

local _, ns = ...

local QUEUE_MAX = 300
local QUEUE_KEEP = 24 * 60 * 60
local USE_BEFORE = 24 * 60 * 60     -- "web use" from a day before the start
local USE_AFTER = 6 * 60 * 60       -- ...until 6 hours after it
local RESTAMP = 8 * 60 * 60         -- marks older than this are set again (crew sync drops marks after 12 h)
local REFRESH_EVERY = 2 * 60 * 60
local OUT_MAX = 30000               -- bytes of webOut
local MAX_RAIDS, MAX_CANDS, MAX_NOTES = 10, 60, 10

local RAID_KEYS = { bd = true, hyjal = true, ony = true }
local SITE_STATUS = { idea = true, asked = true, yes = true, maybe = true, no = true, invited = true, inraid = true }
-- Site status -> in-game plan mark (idea / asked aren't marks). The site's
-- newer words come in a 12th field (added|asked|coming|maybe|cant) and win.
local TO_MARK = { yes = "coming", invited = "coming", inraid = "coming", maybe = "maybe", no = "declined" }
local WORD_MARK = { coming = "coming", maybe = "maybe", cant = "declined" }
local WORDS = { added = true, asked = true, coming = true, maybe = true, cant = true }
local function MarkOf(c)
    if c.word then return WORD_MARK[c.word] end
    return TO_MARK[c.status]
end
-- In-game plan mark -> site status.
local FROM_MARK = { coming = "yes", maybe = "maybe", declined = "no", none = "none" }
-- Crew log status (your own whispers) -> site status.
local FROM_CREW = { whispered = "asked", replied = "asked", yes = "yes", no = "no", invited = "invited", joined = "inraid" }
local CREW_RANK = { whispered = 1, replied = 2, no = 3, yes = 3, invited = 4, joined = 5 }
local RAID_KINDS = { offer = true, join = true, ask = true }   -- Group tab buttons: raid recruiting
local ROLES = { tank = true, heal = true, dps = true }
local ME = "@me"

local Refresh         -- defined further down (login + every 2 hours)
local site            -- the parsed data file: { now, raids = { ... } }, or nil

local function IsSecret(v) return ns.API and ns.API.IsSecret and ns.API.IsSecret(v) or false end

local function Short(name)
    if type(name) ~= "string" then return nil end
    return name:match("^[^%-%s]+") or name
end
local function Key(name)
    local s = Short(name)
    s = s and strtrim(s)
    if not s or s == "" then return nil end
    return s:lower()
end
local function ValidName(name)
    return type(name) == "string" and name ~= "" and #name <= 24 and not name:find("[%s,;|~%^\"\\]")
end
-- Site text, safe to print: no chat codes, no control characters, capped.
local function Text(s, max)
    s = tostring(s or ""):gsub("[|%c]", "")
    s = strtrim(s)
    if #s > max then
        while max > 0 and s:byte(max + 1) >= 128 and s:byte(max + 1) < 192 do max = max - 1 end
        s = s:sub(1, max)
    end
    return s
end
-- One upload field: never the separators, quotes, backslashes or control characters.
local function Field(s)
    return (tostring(s or ""):gsub("[~%^\"\\|%c]", ""))
end

local function Web()
    if type(ns.db) ~= "table" then return nil end
    if type(ns.db.web) ~= "table" then ns.db.web = {} end
    return ns.db.web
end

local function Me()
    local me = UnitName("player")
    if type(me) ~= "string" or IsSecret(me) then return nil end
    return Short(me)
end

---------------------------------------------------------------------------
-- Down: the site's raids
---------------------------------------------------------------------------
local function Fields(line)
    local out = {}
    for f in (line .. "\t"):gmatch("([^\t]*)\t") do out[#out + 1] = f end
    return out
end

local function Parse(text)
    if type(text) ~= "string" or text == "" then return nil end
    local data = { raids = {} }
    local byId = {}
    for line in text:gmatch("[^\r\n]+") do
        local f = Fields(line)
        local kind = f[1]
        if kind == "V" then
            data.now = tonumber(f[3])
        elseif kind == "R" and #data.raids < MAX_RAIDS then
            local id, key, start = Text(f[2], 40), f[3], tonumber(f[4])
            if id ~= "" and RAID_KEYS[key] and start and not byId[id] then
                local t, h, d = tostring(f[6] or ""):match("^(%d+)/(%d+)/(%d+)$")
                local r = { id = id, key = key, start = start, leader = f[5] == "-" and "" or Text(f[5], 24),
                    slots = t and { tank = tonumber(t), heal = tonumber(h), dps = tonumber(d) } or nil,
                    sr = tonumber(f[7]), ended = f[8] == "ended", note = Text(f[9], 200),
                    cands = {}, notes = {} }
                if r.sr and (r.sr < 0 or r.sr > 3) then r.sr = nil end
                byId[id] = r
                data.raids[#data.raids + 1] = r
            end
        elseif kind == "C" then
            local r = byId[Text(f[2], 40)]
            local name = Short(Text(f[3], 40))
            if r and #r.cands < MAX_CANDS and ValidName(name) and SITE_STATUS[f[6]] then
                r.cands[#r.cands + 1] = { name = name, class = f[4] ~= "-" and Text(f[4], 12) or nil,
                    role = ROLES[f[5]] and f[5] or nil, status = f[6], addedBy = Text(f[7], 24),
                    claimBy = f[8] ~= "-" and Text(f[8], 24) or nil, claimUntil = tonumber(f[9]) or 0,
                    group = (f[10] and f[10] ~= "-" and f[10] ~= "") and Text(f[10], 40) or nil,
                    at = tonumber(f[11]) or 0, word = WORDS[f[12]] and f[12] or nil }
            end
        elseif kind == "N" then
            local r = byId[Text(f[2], 40)]
            if r and #r.notes < MAX_NOTES then
                r.notes[#r.notes + 1] = { by = Text(f[3], 24), at = tonumber(f[4]) or 0, text = Text(f[5], 200) }
            end
        end
    end
    if not data.now then return nil end
    table.sort(data.raids, function(a, b) return a.start < b.start end)
    return data
end

local RAID_NAMES = { bd = "Barrow Deeps", hyjal = "Hyjal Summit", ony = "Onyxia's Lair" }
local function RaidName(r)
    local info = ns.RaidInfo and ns.RaidInfo(r.key)
    return info and info.name or RAID_NAMES[r.key] or r.key
end
local function When(t)
    return date("%a %b %d, %I:%M %p", t):gsub(" 0(%d)", " %1")
end
local function Ago(t)
    local d = math.max(0, time() - (t or 0))
    if d < 3600 then return math.floor(d / 60) .. "m ago" end
    if d < 86400 then return math.floor(d / 3600) .. "h ago" end
    return math.floor(d / 86400) .. "d ago"
end

local function Counts(r)
    local n = { yes = 0, maybe = 0, no = 0, other = 0 }
    for _, c in ipairs(r.cands) do
        local m = MarkOf(c)
        if m == "coming" then n.yes = n.yes + 1
        elseif m == "maybe" then n.maybe = n.maybe + 1
        elseif m == "declined" then n.no = n.no + 1
        else n.other = n.other + 1 end
    end
    return n
end

local function Upcoming()
    local out = {}
    if not site then return out end
    for _, r in ipairs(site.raids) do
        if not r.ended then out[#out + 1] = r end
    end
    return out
end

local function Cmd() return (ns.CREW_CMD == "/praid" and "/praid" or "/poogey") .. " web" end

---------------------------------------------------------------------------
-- Up: your whisper results (kept as they happen, since the crew log forgets
-- after 2 hours), plus your own marks and links on the plan you took from
-- the site.
---------------------------------------------------------------------------
-- The site raid your in-game plan is: the one you took with "web use", or
-- the site raid with the same raid and start (a crew mate took it).
local function PickedRaid(w)
    local p = ns.RaidPlan and ns.RaidPlan()
    if not p then return nil end
    local pick = type(w.pick) == "table" and w.pick
    if pick and type(pick.raid) == "string" and pick.plan == p.id then return pick.raid end
    if site and p.start then
        for _, r in ipairs(site.raids) do
            if r.key == p.raid and r.start == p.start then return r.id end
        end
    end
    return nil
end

-- The site raid a whisper right now is for: your plan's, else the only site
-- raid starting within a day. nil = it isn't for a website raid.
local function RaidNow(w)
    local id = PickedRaid(w)
    if id or not site then return id end
    local now, found = time(), nil
    for _, r in ipairs(site.raids) do
        if not r.ended and r.start > now - 6 * 3600 and r.start < now + USE_BEFORE then
            if found then return nil end
            found = r.id
        end
    end
    return found
end

-- Called by Crew.lua whenever your own contact with someone changes. Only
-- raid recruiting counts: a whisper from a Group tab button (offer, join,
-- ask), and later answers from the same person. Never lowers the status.
function ns.WebNoteContact(name, status, kind)
    local w = Web()
    local k = Key(name)
    if not w or not k or not FROM_CREW[status] or (ns.IsTestPlayer and ns.IsTestPlayer(name)) then return end
    if type(w.queue) ~= "table" then w.queue = {} end
    local old = type(w.queue[k]) == "table" and w.queue[k] or nil
    if not old and not RAID_KINDS[kind] then return end
    local raid = old and old.raid or RaidNow(w)
    if not raid then return end
    if old and (CREW_RANK[old.s] or 0) > (CREW_RANK[status] or 0) and not (old.s == "yes" and status == "no")
        and not (old.s == "no" and status == "yes") then
        status = old.s
    end
    w.queue[k] = { n = Short(name), s = status, k = RAID_KINDS[kind] and kind or (old and old.k) or "ask",
        by = Me(), at = time(), raid = raid }
end

local function PruneQueue(w)
    if type(w.queue) ~= "table" then w.queue = {} return {} end
    local list, cut = {}, time() - QUEUE_KEEP
    for k, e in pairs(w.queue) do
        if type(e) ~= "table" or type(e.at) ~= "number" or e.at < cut or not FROM_CREW[e.s] or type(e.raid) ~= "string" then
            w.queue[k] = nil
        else
            list[#list + 1] = e
        end
    end
    table.sort(list, function(a, b) return a.at > b.at end)
    for i = QUEUE_MAX + 1, #list do
        local k = Key(list[i].n)
        if k then w.queue[k] = nil end
        list[i] = nil
    end
    return list
end

-- When the site last changed this player on that raid (from the download),
-- so the site can skip a game change made on stale data.
local function SeenAt(raid, name)
    if not site then return "0" end
    for _, r in ipairs(site.raids) do
        if r.id == raid then
            local k = Key(name)
            for _, c in ipairs(r.cands) do
                if Key(c.name) == k then return tostring(c.at or 0) end
            end
        end
    end
    return "0"
end

local function BuildOut()
    local w = Web()
    if not w then return end
    local lines = {}
    local size = 0
    local function Add(line)
        if size + #line + 1 > OUT_MAX then return false end
        lines[#lines + 1] = line
        size = size + #line + 1
        return true
    end
    local raid = PickedRaid(w)
    local st = ns.CrewStore and ns.CrewStore()
    local cut = tonumber(w.importAt) or 0
    -- Marks and links you made on the site's raid since you took it (the
    -- import's own marks are the site's anyway).
    if raid and type(st) == "table" then
        for pk, row in pairs(type(st.roster) == "table" and st.roster or {}) do
            local e = type(row) == "table" and row[ME]
            if type(e) == "table" and type(e.at) == "number" and e.at > cut + 5 and FROM_MARK[e.st]
                and not (type(w.echo) == "table" and w.echo[pk] == e.at)
                and ValidName(e.n) and not (ns.IsTestPlayer and ns.IsTestPlayer(pk)) then
                Add(table.concat({ "M", Field(raid), Field(e.n), FROM_MARK[e.st], ROLES[e.role] and e.role or "-",
                    Field(e.by or Me()), tostring(e.at), SeenAt(raid, e.n) }, "^"))
            end
        end
        for pk, row in pairs(type(st.links) == "table" and st.links or {}) do
            local e = type(row) == "table" and row[ME]
            if type(e) == "table" and type(e.at) == "number" and e.at > cut + 5 and ValidName(e.n)
                and not (type(w.echoL) == "table" and w.echoL[pk] == e.at)
                and not (ns.IsTestPlayer and ns.IsTestPlayer(pk)) then
                local g = type(w.groups) == "table" and w.groups[e.g] or e.g
                Add(table.concat({ "L", Field(raid), Field(e.n), Field(g), Field(Me()), tostring(e.at), SeenAt(raid, e.n) }, "^"))
            end
        end
    end
    for _, e in ipairs(PruneQueue(w)) do
        if ValidName(e.n) then
            if not Add(table.concat({ "A", Field(e.raid), Field(e.n), Field(e.by or Me()), FROM_CREW[e.s],
                Field(e.k), tostring(e.at) }, "^")) then break end
        end
    end
    ns.db.webOut = table.concat(lines, "~")
end

ns.On("PLAYER_LOGOUT", function()
    local ok, err = pcall(BuildOut)
    if not ok and ns.ReportError then ns.ReportError(err) end
end)

---------------------------------------------------------------------------
-- Login: read the data file once
---------------------------------------------------------------------------
ns.On("PLAYER_LOGIN", function()
    local text = ns.WebDataText
    ns.WebDataText = nil
    site = Parse(text)
    local w = Web()
    if not site or not w then return end
    if C_Timer and C_Timer.After then
        C_Timer.After(8, ns.Safe(Refresh))
        if C_Timer.NewTicker then C_Timer.NewTicker(REFRESH_EVERY, ns.Safe(Refresh)) end
    end
    if (tonumber(w.seen) or 0) >= site.now then return end
    w.seen = site.now
    local list = Upcoming()
    if #list == 0 then
        ns.Print("raid website: no upcoming raids (synced " .. Ago(site.now) .. ").")
        return
    end
    local r = list[1]
    local n = Counts(r)
    local slots = r.slots and (r.slots.tank + r.slots.heal + r.slots.dps) or nil
    ns.Print("raid website: " .. #list .. " raid" .. (#list == 1 and "" or "s") .. ", next " .. RaidName(r) .. " "
        .. When(r.start) .. " (" .. n.yes .. (slots and (" / " .. slots) or "") .. " coming). " .. Cmd() .. " for more.")
end)

---------------------------------------------------------------------------
-- Taking a site raid as the in-game plan
---------------------------------------------------------------------------
local function NewestMark(st, pk)
    local row = type(st) == "table" and type(st.roster) == "table" and st.roster[pk]
    local best
    if type(row) == "table" then
        for _, e in pairs(row) do
            if type(e) == "table" and type(e.at) == "number" and (not best or e.at > best.at) then best = e end
        end
    end
    return best
end

local function HasMarks(st)
    if type(st) ~= "table" or type(st.roster) ~= "table" then return false end
    for _, row in pairs(st.roster) do
        if type(row) == "table" and next(row) then return true end
    end
    return false
end

-- Brings site raid r into the in-game plan (made or kept): raid, time, note,
-- soft reserves and slots, then each player's site status where it's newer
-- than the plan's, and "came with" groups. Marks set here are remembered in
-- w.echo so they aren't sent back to the site as your own changes. Returns
-- marked, linked, or nil and a reason. keep = a refresh of a plan that's
-- still there: only raid details the website changed since they were last
-- applied are set, so time, note or slots changed in game stay.
local function SlotsText(sl)
    return type(sl) == "table" and ((sl.tank or 0) .. "/" .. (sl.heal or 0) .. "/" .. (sl.dps or 0)) or ""
end
local function Apply(r, keep)
    local w = Web()
    local note = r.note ~= "" and r.note or nil
    local fields = { raid = r.key, start = r.start, note = note, sr = r.sr, slots = r.slots }
    local last = type(w.applied) == "table" and w.applied or nil
    if keep and last then
        fields = {}
        if last.start ~= r.start then fields.start = r.start end
        if last.note ~= (r.note or "") and note then fields.note = note end
        if last.sr ~= r.sr then fields.sr = r.sr end
        if last.slots ~= SlotsText(r.slots) and r.slots then fields.slots = r.slots end
    end
    local plan, err
    local live = keep and ns.RaidPlan()
    if keep and not next(fields) and live and time() - (tonumber(live.at) or 0) < 6 * 60 * 60 then
        -- Nothing new and the plan isn't getting old: don't send it out again
        -- (an old copy stamped "now" would undo a crew mate's newer change).
        plan = live
    else
        plan, err = ns.RaidPlanSet(fields)    -- {} just keeps the plan alive
    end
    if not plan and fields.slots then
        -- Slots the game won't take: keep the raid size's own numbers.
        fields.slots = nil
        plan, err = ns.RaidPlanSet(fields)
    end
    if not plan then return nil, err end
    w.applied = { start = r.start, note = r.note or "", sr = r.sr, slots = SlotsText(r.slots) }
    local st = ns.CrewStore()
    if type(w.echo) ~= "table" then w.echo = {} end
    if type(w.echoL) ~= "table" then w.echoL = {} end
    local now = time()
    -- One redraw at the end instead of one per player.
    local redraw = ns.RaidPlanChanged
    ns.RaidPlanChanged = nil
    local marked, groups = 0, {}
    local ok, e2 = pcall(function()
        for _, c in ipairs(r.cands) do
            local mark = MarkOf(c)
            local pk = Key(c.name)
            if pk and not (ns.IsTestPlayer and ns.IsTestPlayer(c.name)) then
                local old = NewestMark(st, pk)
                local row = type(st) == "table" and type(st.roster) == "table" and st.roster[pk]
                local mine = type(row) == "table" and row[ME]
                -- A crew mate's newer in-game mark wins over the site's. A
                -- mark that's the same but getting old is set again, so the
                -- crew keeps getting it through raid night.
                local stale = old and old.st == mark and type(mine) == "table" and mine.st == mark
                    and now - (tonumber(mine.at) or now) > RESTAMP
                if mark and (stale or not (old and (old.at >= c.at or old.st == mark))) then
                    -- Setting it again keeps the role you gave them in game.
                    if ns.RaidMark(c.name, mark, stale and mine.role or c.role) then
                        -- Setting an old mark again isn't news.
                        if not stale then marked = marked + 1 end
                        local e = st.roster[pk] and st.roster[pk][ME]
                        if type(e) == "table" then w.echo[pk] = e.at end
                    end
                end
                if c.group then
                    groups[c.group] = groups[c.group] or {}
                    table.insert(groups[c.group], c.name)
                end
            end
        end
    end)
    local linked, gmap = 0, type(w.groups) == "table" and w.groups or {}
    if ok and ns.RaidLink then
        ok, e2 = pcall(function()
            for siteGroup, names in pairs(groups) do
                -- Only when they aren't already together in game.
                local first, apart = nil, false
                for _, n in ipairs(names) do
                    local lrow = type(st.links) == "table" and st.links[Key(n)]
                    local g
                    for _, e in pairs(type(lrow) == "table" and lrow or {}) do
                        if type(e) == "table" and type(e.at) == "number" and (not g or e.at > g.at) then g = e end
                    end
                    g = g and g.g ~= "" and g.g or nil
                    if first == nil then first = g or false elseif g ~= first or not g then apart = true end
                end
                if #names >= 2 and (apart or not first) and ns.RaidLink(unpack(names)) then
                    linked = linked + 1
                    for _, n in ipairs(names) do
                        local e = st.links[Key(n)] and st.links[Key(n)][ME]
                        if type(e) == "table" then
                            w.echoL[Key(n)] = e.at
                            -- Which in-game group is which site group, so a player
                            -- linked to it later joins the same group there.
                            if type(e.g) == "string" and e.g ~= "" then gmap[e.g] = siteGroup end
                        end
                    end
                end
            end
        end)
    end
    ns.RaidPlanChanged = redraw
    if redraw then pcall(redraw) end
    if not ok and ns.ReportError then ns.ReportError(e2) end
    local cur = ns.RaidPlan()
    w.pick = cur and { raid = r.id, plan = cur.id } or nil
    w.groups = gmap
    return marked, linked
end

local function Use(r, fresh)
    local w = Web()
    if not w then return end
    local now = time()
    ns.Print("website raid: " .. RaidName(r) .. ", " .. When(r.start) .. (r.leader ~= "" and (", led by " .. r.leader) or "") .. ".")
    if r.start > now + USE_BEFORE or r.start < now - USE_AFTER then
        ns.Print("that raid is more than a day away. Take it into the game on the day before or the day of the raid.")
        return
    end
    if not (ns.RaidPlanSet and ns.RaidMark and ns.CrewStore) then
        ns.Print("the raid plan isn't ready yet. Try again in a moment.")
        return
    end
    local p = ns.RaidPlan()
    if p and ns.RaidGuest and ns.RaidGuest(p) then
        ns.Print("you're in someone else's plan. Leave it first (" .. (ns.RAID_CMD or "/poogey raid") .. " end).")
        return
    end
    local st = ns.CrewStore()
    if p and (p.raid ~= r.key or p.start ~= r.start) and HasMarks(st) and not fresh then
        ns.Print("you already have a " .. RaidName({ key = p.raid }) .. " plan with people on it. To replace it: "
            .. Cmd() .. " use <number> new")
        return
    end
    if p and fresh then ns.RaidPlanEnd() end
    w.groups, w.echo, w.echoL, w.applied = {}, {}, {}, nil
    local marked, linked = Apply(r)
    w.importAt = time()
    if not marked then
        ns.Print("couldn't set the plan: " .. tostring(linked))
        return
    end
    ns.Print("plan set from the website: " .. marked .. " marked, " .. linked .. " came-with group"
        .. (linked == 1 and "" or "s") .. ". It updates from the website at each login while the raid is on.")
end

-- At login and every 2 hours: a plan you took from the website takes the
-- site's newer statuses, and stays alive until 6 hours after the start. If
-- the plan ran out while you were offline, the site raid you picked comes
-- back, unless you've started another plan since.
Refresh = function()
    local w = Web()
    if not w or not site or type(w.pick) ~= "table" or not (ns.RaidPlanSet and ns.RaidMark and ns.CrewStore) then return end
    local r
    for _, x in ipairs(site.raids) do
        if x.id == w.pick.raid then r = x end
    end
    local now = time()
    if not r or r.ended or r.start < now - USE_AFTER then
        w.pick, w.groups, w.echo, w.echoL, w.applied = nil, nil, nil, nil, nil
        return
    end
    local p = ns.RaidPlan()
    if p and p.id ~= w.pick.plan then return end            -- you've moved on to another plan
    if p and ns.RaidGuest and ns.RaidGuest(p) then return end
    if not p then
        -- An ended plan is still in the store (one that ran out isn't): you
        -- ended it, so it stays ended.
        local st = ns.CrewStore()
        if type(st) == "table" and type(st.plan) == "table" then
            w.pick, w.groups, w.echo, w.echoL, w.applied = nil, nil, nil, nil, nil
            return
        end
        if r.start > now + USE_BEFORE then return end
        w.applied = nil                                      -- a new plan takes everything
    end
    local marked = Apply(r, p ~= nil)
    if marked and marked > 0 then
        ns.Print("raid plan updated from the website: " .. marked .. " player" .. (marked == 1 and "" or "s") .. ".")
    end
end

-- RaidPlan.lua calls this when you end your plan: a website plan you ended
-- stays ended, even after the ended plan has gone from the store.
function ns.WebPlanEnded(id)
    local w = Web()
    if w and type(w.pick) == "table" and w.pick.plan == id then
        w.pick, w.groups, w.echo, w.echoL, w.applied = nil, nil, nil, nil, nil
    end
end

-- Tonight's website raid for Raid Builder's "Use it" button: the soonest
-- site raid you can take now, when you have no plan. nil otherwise.
function ns.WebTonight()
    if not site or (ns.RaidPlan and ns.RaidPlan()) then return nil end
    local now = time()
    for _, r in ipairs(Upcoming()) do
        if r.start <= now + USE_BEFORE and r.start >= now - USE_AFTER then
            local n = Counts(r)
            local info = ns.RaidInfo and ns.RaidInfo(r.key)
            local day = date("%Y%m%d", r.start) == date("%Y%m%d", now) and "Tonight" or date("%a", r.start)
            return r.id, day .. " from the website: " .. (info and info.short or RaidName(r)) .. " "
                .. date("%I:%M %p", r.start):gsub("^0", "") .. ", " .. n.yes .. " coming (synced " .. Ago(site.now) .. ")"
        end
    end
    return nil
end

-- For Raid Builder's "Start a raid plan" list: { label, "web:<id>" } per
-- upcoming site raid, soonest first. Ones more than a day away are greyed.
function ns.WebChoices()
    local out, now = {}, time()
    for _, r in ipairs(Upcoming()) do
        local info = ns.RaidInfo and ns.RaidInfo(r.key)
        local n = Counts(r)
        local label = "Website: " .. (info and info.short or RaidName(r)) .. " "
            .. date("%a %I:%M %p", r.start):gsub(" 0(%d)", " %1") .. " (" .. n.yes .. ")"
        if r.start > now + USE_BEFORE or r.start < now - USE_AFTER then label = "|cff888888" .. label .. "|r" end
        out[#out + 1] = { label, "web:" .. r.id }
    end
    return out
end

-- Take the site raid with this id as your plan (from that list).
function ns.WebUseId(id, fresh)
    for _, r in ipairs(Upcoming()) do
        if r.id == id then return Use(r, fresh) end
    end
    ns.Print("that website raid is gone. Run Raid Sync and /reload for the latest.")
end

-- "from the website, synced 2h ago" for the raid strip, when your plan is a site raid.
function ns.WebPlanNote()
    local w = Web()
    if not w or not site or not PickedRaid(w) then return nil end
    return "from the website, synced " .. Ago(site.now)
end

local function ShowRaid(r, i)
    local n = Counts(r)
    ns.Print(i .. ". " .. RaidName(r) .. ", " .. When(r.start) .. (r.leader ~= "" and (", led by " .. r.leader) or "")
        .. ": " .. n.yes .. " coming, " .. n.maybe .. " maybe, " .. n.no .. " no, " .. n.other .. " still asking.")
    local byRole = { tank = {}, heal = {}, dps = {}, other = {} }
    for _, c in ipairs(r.cands) do
        if MarkOf(c) == "coming" then
            local list = byRole[c.role or "other"] or byRole.other
            list[#list + 1] = (ns.ClassColored and c.class) and ns.ClassColored(c.name, c.class) or c.name
        end
    end
    for _, role in ipairs({ "tank", "heal", "dps", "other" }) do
        if #byRole[role] > 0 then
            local label = ({ tank = "Tanks", heal = "Healers", dps = "DPS", other = "No role" })[role]
            ns.Print("   " .. label .. ": " .. table.concat(byRole[role], ", "))
        end
    end
    for j = 1, math.min(3, #r.notes) do
        local note = r.notes[j]
        ns.Print("   " .. note.by .. " (" .. Ago(note.at) .. "): " .. note.text)
    end
end

ns.AddCommand("web", "raids from the raid planner website (Raid Sync): web, web <number>, web use <number> [new]", function(arg)
    arg = strtrim(arg or ""):lower()
    if not site then
        ns.Print("no website data yet. Double-click \"Raid Sync\" in the addon folder, then /reload.")
        return
    end
    local list = Upcoming()
    local use, num, fresh = arg:match("^(use)%s+(%d+)%s*(%a*)$")
    num = tonumber(num or arg:match("^(%d+)$"))
    if num then
        local r = list[num]
        if not r then
            ns.Print("no raid number " .. num .. ". " .. Cmd() .. " lists them.")
            return
        end
        if use then Use(r, fresh == "new") else ShowRaid(r, num) end
        return
    end
    if #list == 0 then
        ns.Print("raid website: no upcoming raids (synced " .. Ago(site.now) .. ").")
        return
    end
    ns.Print("raid website (synced " .. Ago(site.now) .. "):")
    for i, r in ipairs(list) do
        local n = Counts(r)
        ns.Print("  " .. i .. ". " .. RaidName(r) .. ", " .. When(r.start) .. ": " .. n.yes .. " coming, " .. n.maybe .. " maybe")
    end
    ns.Print("  " .. Cmd() .. " <number> shows one; " .. Cmd() .. " use <number> makes it tonight's plan.")
end)
