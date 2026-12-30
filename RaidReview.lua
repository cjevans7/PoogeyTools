-- PoogeyTools: Raid mode, the Boss report
-- Part of raid mode (RaidMode.lua): how everyone in the group is doing.
--   During a boss: everyone in the game's own order, by damage or healing,
--   and who has died. Those numbers and names are secret in combat: they
--   are only handed to widgets, never compared, joined or kept.
--   After the pull: everyone against their own usual on that boss, damage
--   taken, interrupts, dispels and deaths. < and > go through the night.
--
-- "Usual" is the average of a player's earlier kills of that boss, in the
-- same role and without dying: from the pulls saved here, or, when they're
-- in none of those, from your combat logs (RaidLogs.lua). The two are never
-- mixed, they count a little differently.
--
-- RaidFight.lua says what's going on (ns.RaidFightNow) and calls
-- ns.RaidReviewStart at a pull and ns.RaidReviewPull once its numbers can
-- be read. Raid mode's half-second tick calls ns.RaidReviewRefresh.
-- Escape doesn't close it on purpose: it's pressed all the time in a raid.
-- Nothing is sent to anyone.
--
-- Saved: chars[key].raidPulls = { { at (epoch), id, diff, name, kill, time,
--   groupDps, data } }, oldest first, never synced. data is one text:
--     P name class guid damage healing taken kicks dispels me
--     D name class ms spell from amount            a death; ms -1 = unknown
--     E ms(before the death) h|d spell from amount what led to it, oldest first
--   with a tab between the fields and an empty field for "not known".
-- Settings: raidGroup (nil = on), raidGroupLive ("d", "h", "x"),
--   raidGroupWindow = { point, relative point, x, y }, raidGroupSize.

local _, ns = ...
local api = ns.API

local ROW_H = 17
local MIN_W, MIN_H = 280, 170
local WIDE = 420            -- from this width taken, kicks and dispels have a column
local NIGHT = 12 * 3600     -- pulls this close to the newest one are the same night
local MAX_NIGHT = 40        -- pulls kept from a night
local MAX_KILLS = 5         -- older kills kept per boss, to compare with
local LAST_HITS = 6         -- kept per death
local SHOWN = 300           -- seconds a pull that ended counts as going on
local CLEAR = 10            -- percent from their usual before it gets a colour
local WELL_UNDER = -15      -- and before someone is named on top

local win
local hand                  -- opened by hand: stays until you close it
local closed                -- closed by hand: stays away until the next pull
local viewing               -- an earlier pull that's open; nil = what's going on now
local page = "all"          -- after a pull: "all" or "x"
local offset = 0
local drawnSig, drawnAt
local parsed = setmetatable({}, { __mode = "k" })   -- records taken apart

local function Num(v) return type(v) == "number" and v or nil end

local function Clock(sec)
    sec = math.floor(sec + 0.5)
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function Amount(v)
    if v >= 10000 then return string.format("%.1fK", v / 1000) end
    return tostring(math.floor(v + 0.5))
end

---------------------------------------------------------------------------
-- Saved pulls
---------------------------------------------------------------------------
-- The usable records, newest nights whole and otherwise only kills.
local function Prune(list)
    local keep, kills, tonight, now = {}, {}, 0, time()
    for i = #list, 1, -1 do
        local r = list[i]
        if type(r) == "table" and Num(r.at) and Num(r.id) and Num(r.diff) and Num(r.time) and type(r.data) == "string" then
            local key, ok = r.id .. "-" .. r.diff, false
            if now - r.at < NIGHT and tonight < MAX_NIGHT then
                tonight, ok = tonight + 1, true
            end
            if r.kill then
                kills[key] = (kills[key] or 0) + 1
                ok = ok or kills[key] <= MAX_KILLS
            end
            if ok then table.insert(keep, 1, r) end
        end
    end
    return keep
end

local function Saved()
    local list = ns.CurrentChar().raidPulls
    return type(list) == "table" and list or {}
end

-- The pulls of the newest night, oldest first.
local function Night()
    local list, out = Saved(), {}
    local newest = list[#list]
    for _, r in ipairs(list) do
        if newest.at - r.at < NIGHT then out[#out + 1] = r end
    end
    return out
end

ns.On("PLAYER_LOGIN", function()
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and type(c.raidPulls) == "table" then
            c.raidPulls = Prune(c.raidPulls)
            if #c.raidPulls == 0 then c.raidPulls = nil end
        end
    end
end)

local function Field(v)
    if v == nil then return "" end
    if type(v) == "number" then return tostring(math.floor(v + 0.5)) end
    return (tostring(v):gsub("[\t\r\n]", " "))
end

local function Line(...)
    local f = {}
    for i = 1, select("#", ...) do f[i] = Field((select(i, ...))) end
    return table.concat(f, "\t")
end

local function Parse(r)
    if parsed[r] then return parsed[r] end
    local d = { players = {}, deaths = {} }
    local by, last = {}, nil
    for line in r.data:gmatch("[^\n]+") do
        local f = {}
        for v in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
        if f[1] == "P" and f[2] then
            local e = { name = f[2], class = f[3], guid = f[4] ~= "" and f[4] or nil, d = tonumber(f[5]) or 0, h = tonumber(f[6]) or 0,
                t = tonumber(f[7] or ""), k = tonumber(f[8] or ""), c = tonumber(f[9] or ""), me = f[10] == "1", x = 0 }
            d.players[#d.players + 1] = e
            by[e.name] = e
        elseif f[1] == "D" and f[2] then
            local ms = tonumber(f[4]) or -1
            last = { name = f[2], class = f[3], at = ms >= 0 and ms / 1000 or nil, spell = f[5] or "", from = f[6] or "",
                amount = tonumber(f[7] or ""), hits = {} }
            d.deaths[#d.deaths + 1] = last
        elseif f[1] == "E" and last then
            last.hits[#last.hits + 1] = { before = (tonumber(f[2]) or 0) / 1000, heal = f[3] == "h", spell = f[4] or "", from = f[5] or "",
                amount = tonumber(f[6] or "") }
        end
    end
    for _, x in ipairs(d.deaths) do
        local e = by[x.name]
        if e then
            e.x = e.x + 1
            e.death = e.death or x
        end
    end
    parsed[r] = d
    return d
end

---------------------------------------------------------------------------
-- Reading a finished pull
---------------------------------------------------------------------------
-- The meter writes a last name where other clients have the realm.
local function PlayerName(name)
    if ns.RealmIsSurname() then return (name:gsub("%-", " ", 1)) end
    return name:match("^[^%-]+") or name
end

-- { meter list, field, needed }: kicks and the like may be missing.
local KINDS = {
    { "DamageDone", "d", true }, { "HealingDone", "h", true },
    { "DamageTaken", "t" }, { "Interrupts", "k" }, { "Dispels", "c" },
}

-- Copies everything out of the meter: its ids stop working when it's reset.
-- False while something needed is still secret, unless it's the last try.
function ns.RaidReviewPull(p, id, last)
    local list, by, have = {}, {}, {}
    -- The player a meter row is about, nil when it's a pet or can't be read.
    local function Player(src)
        local class, name, guid, me = src.classFilename, src.name, src.sourceGUID, src.isLocalPlayer
        if api.IsSecret(class) or api.IsSecret(name) then return nil, true end
        if type(class) ~= "string" or class == "" or type(name) ~= "string" or name == "" then return nil end
        if api.IsSecret(guid) or type(guid) ~= "string" then guid = nil end
        me = not api.IsSecret(me) and me == true
        local e = by[guid or name]
        if not e then
            e = { name = me and ns.CharFullName(ns.CurrentChar()) or PlayerName(name), class = class, guid = guid, me = me }
            by[guid or name] = e
            list[#list + 1] = e
        end
        return e
    end
    for _, k in ipairs(KINDS) do
        local s = api.MeterSession(k[1], id)
        if s then
            local readable = true
            for _, src in ipairs(s.combatSources) do
                local e, hidden = Player(src)
                local v = src.totalAmount
                if hidden or api.IsSecret(v) then
                    readable = false
                elseif e and type(v) == "number" then
                    e[k[2]] = (e[k[2]] or 0) + v
                end
            end
            if not readable and not last then return false end
            have[k[2]] = readable
        end
    end
    if #list == 0 then return true end

    local deaths = {}
    local s = api.MeterSession("Deaths", id)
    for _, src in ipairs(s and s.combatSources or {}) do
        if ns.RaidIsDeath(src, p) then
            local e, hidden = Player(src)
            if hidden and not last then return false end
            if e then
                local at = p.stamps[src.deathRecapID]
                if not at then
                    at = src.deathTimeSeconds
                    if api.IsSecret(at) or type(at) ~= "number" then at = nil end
                end
                deaths[#deaths + 1] = { e = e, at = at, recap = api.DeathRecap(src.deathRecapID) or {} }
            end
        end
    end
    table.sort(deaths, function(a, b) return (a.at or math.huge) < (b.at or math.huge) end)

    local out = {}
    for _, e in ipairs(list) do
        -- Not in a list that could be read = none.
        out[#out + 1] = Line("P", e.name, e.class, e.guid, e.d or 0, e.h or 0, have.t and (e.t or 0) or nil,
            have.k and (e.k or 0) or nil, have.c and (e.c or 0) or nil, e.me and 1 or nil)
    end
    for _, x in ipairs(deaths) do
        local hit
        for _, ev in ipairs(x.recap) do if not ev.heal then hit = ev; break end end   -- newest first
        out[#out + 1] = Line("D", x.e.name, x.e.class, x.at and math.max(0, x.at * 1000) or -1,
            hit and hit.spell, hit and hit.from, hit and hit.amount)
        for i = math.min(#x.recap, LAST_HITS), 1, -1 do
            local ev = x.recap[i]
            out[#out + 1] = Line("E", ev.before * 1000, ev.heal and "h" or "d", ev.spell, ev.from, ev.amount)
        end
    end

    local c = ns.CurrentChar()
    local rec = { at = time(), id = p.id, diff = p.diff, name = p.name, kill = p.kill or nil,
        time = p.took, groupDps = p.groupDps, data = table.concat(out, "\n") }
    if type(c.raidPulls) ~= "table" then c.raidPulls = {} end
    c.raidPulls[#c.raidPulls + 1] = rec
    c.raidPulls = Prune(c.raidPulls)
    p.rec = rec
    return true
end

---------------------------------------------------------------------------
-- Against their usual
---------------------------------------------------------------------------
local function Healer(e) return e.h > e.d end

-- The average per second of e over some kills, and of how many.
local function Average(kills, e, same)
    local heals, sum, n = Healer(e), 0, 0
    for _, k in ipairs(kills) do
        for _, o in ipairs(k.players) do
            if same(o, e) then
                if (o.x or 0) == 0 and Healer(o) == heals then
                    sum, n = sum + (heals and o.h or o.d) / k.time, n + 1
                end
                break
            end
        end
    end
    if n > 0 and sum > 0 then return sum / n, n end
end

local function SamePlayer(o, e)
    if o.guid and e.guid then return o.guid == e.guid end
    return o.name == e.name
end
local function SameName(o, e) return o.name:lower() == e.name:lower() end

-- Adds usual, count, fromLog and pct to every player of a kill. Once.
local function Compare(r, d)
    if d.compared or not r.kill then return end
    d.compared = true
    local own = {}
    for _, o in ipairs(Saved()) do
        if o ~= r and o.kill and o.id == r.id and o.diff == r.diff and o.at < r.at and o.time > 0 then
            own[#own + 1] = { time = o.time, players = Parse(o).players }
        end
    end
    local logs
    for _, e in ipairs(d.players) do
        e.usual, e.count = Average(own, e, SamePlayer)
        if not e.usual then
            logs = logs or ns.RaidLogKills and ns.RaidLogKills(r.id, r.diff, r.at - r.time - 600) or {}
            e.usual, e.count = Average(logs, e, SameName)
            e.fromLog = e.usual ~= nil
        end
        if e.usual then
            e.pct = math.floor(((Healer(e) and e.h or e.d) / math.max(1, r.time) / e.usual - 1) * 100 + 0.5)
        end
    end
end

local function PctText(e)
    if not e.pct then return "|cff666666-|r" end
    local text = (e.pct > 0 and "+" or "") .. e.pct .. "%"
    -- Dying early says nothing about how well they played before it.
    if e.x > 0 or math.abs(e.pct) < CLEAR then return "|cff999999" .. text .. "|r" end
    return (e.pct > 0 and "|cff40ff40" or "|cffff5050") .. text .. "|r"
end

---------------------------------------------------------------------------
-- What the list shows after a pull. A row: { head = true for a section,
-- text, cells = {}, bar (0 to 1), class, tip = { lines } }
---------------------------------------------------------------------------
local function HitText(spell, from)
    if spell == "" then spell = "something unknown" end
    return spell .. (from ~= "" and (" (" .. from .. ")") or "")
end

local function DeathLine(x)
    return "Died" .. (x.at and (" at " .. Clock(x.at)) or "") .. ": " .. HitText(x.spell, x.from)
        .. (x.amount and (", " .. Amount(x.amount)) or "")
end

local function PlayerTip(r, e, took)
    local tip = { e.name, "DPS " .. Amount(e.d / took) .. ", HPS " .. Amount(e.h / took) }
    if e.usual then
        tip[#tip + 1] = "Usually " .. Amount(e.usual) .. " on this boss, from " .. e.count .. " earlier "
            .. (e.count == 1 and "kill" or "kills") .. (e.fromLog and " in your combat logs." or ".")
    elseif r.kill then
        tip[#tip + 1] = "No earlier kill of this boss to compare with."
    end
    if e.t then tip[#tip + 1] = "Damage taken: " .. Amount(e.t) end
    if e.k or e.c then
        tip[#tip + 1] = "Interrupts: " .. (e.k or "?") .. ", dispels: " .. (e.c or "?")
    end
    if e.death then tip[#tip + 1] = "|cffff5050" .. DeathLine(e.death) .. "|r" end
    return tip
end

local function EveryoneRows(r, d)
    local rows, took = {}, math.max(1, r.time)
    for _, part in ipairs({ { "d", "Damage", "DPS" }, { "h", "Healing", "HPS" } }) do
        local key, list = part[1], {}
        for _, e in ipairs(d.players) do
            if (key == "h") == Healer(e) and (e[key] > 0 or e.x > 0) then list[#list + 1] = e end
        end
        table.sort(list, function(a, b)
            if a[key] ~= b[key] then return a[key] > b[key] end
            return a.name < b.name
        end)
        if #list > 0 then
            rows[#rows + 1] = { head = true, text = part[2], cells = { part[3], "Usual", "Taken", "Kicks", "Dispels" } }
        end
        for i, e in ipairs(list) do
            rows[#rows + 1] = { class = e.class, bar = list[1][key] > 0 and e[key] / list[1][key] or 0,
                text = i .. ".  " .. ns.ClassColored(e.name, e.class) .. (e.x > 0 and "  |cffff5050died|r" or ""),
                cells = { Amount(e[key] / took), PctText(e), e.t and Amount(e.t) or "-", e.k and tostring(e.k) or "-", e.c and tostring(e.c) or "-" },
                tip = PlayerTip(r, e, took) }
        end
    end
    return rows
end

local function DeathRows(d)
    local rows = {}
    for _, x in ipairs(d.deaths) do
        local tip = { x.name, DeathLine(x) }
        if #x.hits > 0 then tip[#tip + 1] = " " end
        for _, h in ipairs(x.hits) do
            tip[#tip + 1] = string.format("-%.1fs  ", h.before) .. (h.heal and "|cff40ff40+" or "|cffff5050-")
                .. (h.amount and Amount(h.amount) or "?") .. "|r  " .. HitText(h.spell, h.from)
        end
        rows[#rows + 1] = { class = x.class, text = ns.ClassColored(x.name, x.class) .. "  |cff999999" .. HitText(x.spell, x.from) .. "|r",
            cells = { x.at and Clock(x.at) or "?", x.amount and Amount(x.amount) or "-" }, tip = tip }
    end
    return rows
end

-- The two lines on top.
local function Summary(r, d)
    local first = d.deaths[1]
    local top = first and ("First death: " .. ns.ClassColored(first.name, first.class) .. (first.at and (" at " .. Clock(first.at)) or "")
        .. ", " .. HitText(first.spell, first.from)) or "Nobody died."
    if not r.kill then return top, "|cff999999Players are compared with their usual on kills only.|r" end
    local under, any = {}, false
    for _, e in ipairs(d.players) do
        any = any or e.pct ~= nil
        if e.pct and e.pct <= WELL_UNDER and e.x == 0 then under[#under + 1] = e end
    end
    if not any then return top, "|cff999999No earlier kill to compare anyone with yet.|r" end
    if #under == 0 then return top, "|cff40ff40Nobody was well under their usual.|r" end
    table.sort(under, function(a, b) return a.pct < b.pct end)
    local names = {}
    for i = 1, math.min(3, #under) do
        names[i] = ns.ClassColored(under[i].name, under[i].class) .. " |cffff5050" .. under[i].pct .. "%|r"
    end
    return top, "Under their usual: " .. table.concat(names, ", ") .. (#under > 3 and (" and " .. #under - 3 .. " more") or "")
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local Refresh

-- { page, label, width, tooltip, live, after a pull }
local PAGES = {
    { "d", "Damage", 62, "Everyone's damage, live.", true, false },
    { "h", "Healing", 62, "Everyone's healing, live.", true, false },
    { "all", "Everyone", 70, "Everyone's DPS or HPS, how that compares with their usual on this boss, damage taken, interrupts and dispels. Hover a player for more.", false, true },
    { "x", "Deaths", 58, "Who died, in order, and to what. After the pull, hover one for the last hits before it.", true, true },
}
local CELLS = { 54, 50, 54, 40, 50 }

local function Text(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Button(label, width, title, text, click)
    local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    b:SetSize(width, 18)
    b:SetText(label)
    b:SetScript("OnClick", ns.Safe(function()
        GameTooltip:Hide()
        hand = true          -- you're using it: don't take it away
        offset = 0
        click()
        Refresh(true)
    end))
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
    ns.Skin.Button(b)
    return b
end

local function RowEnter(self)
    if not self.tip then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(self.tip[1], 1, 0.82, 0)
    for i = 2, #self.tip do GameTooltip:AddLine(self.tip[i], 1, 1, 1) end
    GameTooltip:Show()
end

local function SavePosition()
    win:StopMovingOrSizing()
    local point, _, relPoint, x, y = win:GetPoint()
    ns.db.settings.raidGroupWindow = { point, relPoint, x, y }
end

local function Draggable(f)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function()
        GameTooltip:Hide()
        win:StartMoving()
    end)
    f:SetScript("OnDragStop", ns.Safe(SavePosition))
end

local function SetupRow(i)
    local row = CreateFrame("Frame", nil, win.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", win.list, "RIGHT", 0, 0)
    row.bar = CreateFrame("StatusBar", nil, row)
    row.bar:SetPoint("TOPLEFT", 0, -1)
    row.bar:SetPoint("BOTTOMRIGHT", 0, 0)
    row.bar:SetStatusBarTexture("Interface\\Buttons\\WHITE8x8")
    row.bar:EnableMouse(false)
    -- The texts sit on a frame of their own, above the bar.
    local over = CreateFrame("Frame", nil, row)
    over:SetAllPoints()
    over:EnableMouse(false)
    over:SetFrameLevel(row.bar:GetFrameLevel() + 1)
    row.head = Text(over, ns.Skin.HEAD_SMALL)
    row.head:SetPoint("LEFT", 3, 0)
    row.text = Text(over)
    row.text:SetPoint("LEFT", 5, 0)
    row.cells = {}
    for c = 1, #CELLS do
        row.cells[c] = Text(over)
        row.cells[c]:SetJustifyH("RIGHT")
    end
    Draggable(row)
    row:SetScript("OnEnter", ns.Safe(RowEnter))
    row:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.rows[i] = row
    return row
end

-- Gives a row its first `count` columns. Widths are fixed: text that may be
-- secret must not size anything.
local function Layout(row, count, width)
    if row.count == count and row.wide == width then return end
    row.count, row.wide = count, width
    local x = -4
    for c = #CELLS, 1, -1 do
        local fs = row.cells[c]
        fs:SetShown(c <= count)
        if c <= count then
            fs:ClearAllPoints()
            fs:SetPoint("RIGHT", x, 0)
            fs:SetWidth(CELLS[c] - 4)
            x = x - CELLS[c]
        end
    end
    row.text:SetWidth(math.max(40, width + x - 8))
end

local function ClassRGB(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6
end

-- How many rows fit, and the first one, for a list of this many.
local function Window(total)
    local fit = math.max(1, math.floor(win.list:GetHeight() / ROW_H))
    offset = math.max(0, math.min(offset, total - fit))
    win.more:SetText(total > fit and ((offset + 1) .. "-" .. math.min(total, offset + fit) .. " of " .. total .. ", scroll for more") or "")
    return fit
end

local function HideFrom(n)
    for i = n, #win.rows do
        win.rows[i].tip = nil
        win.rows[i]:Hide()
    end
end

local function DrawRows(rows, count)
    local width = math.floor(win.list:GetWidth() + 0.5)
    local fit, shown = Window(#rows), 0
    for i = 1, fit do
        local e = rows[offset + i]
        if not e then break end
        shown = i
        local row = win.rows[i] or SetupRow(i)
        Layout(row, count, width)
        row.tip = e.tip
        row:EnableMouse(e.tip ~= nil)
        row.head:SetText(e.head and e.text or "")
        row.text:SetTextColor(1, 1, 1)
        row.text:SetText(e.head and "" or e.text)
        local grey = e.head and 0.6 or 1
        for c, fs in ipairs(row.cells) do
            fs:SetTextColor(grey, grey, grey)
            fs:SetText(e.cells[c] or "")
        end
        row.bar:SetShown((e.bar or 0) > 0)
        if (e.bar or 0) > 0 then
            local r, g, b = ClassRGB(e.class)
            row.bar:SetStatusBarColor(r, g, b, 0.22)
            row.bar:SetMinMaxValues(0, 1)
            row.bar:SetValue(e.bar)
        end
        row:Show()
    end
    HideFrom(shown + 1)
end

-- The list in a fight. Names and amounts go straight to the widgets.
local function DrawLive(f, metric, elapsed)
    local s = ns.RaidMeterFits(elapsed) and api.MeterSession(metric == "h" and "HealingDone" or metric == "x" and "Deaths" or "DamageDone")
    local list = {}
    for _, src in ipairs(s and s.combatSources or {}) do
        local class = src.classFilename
        if not api.IsSecret(class) and type(class) == "string" and class ~= "" and (metric ~= "x" or ns.RaidIsDeath(src, f)) then
            list[#list + 1] = src
        end
    end
    local width = math.floor(win.list:GetWidth() + 0.5)
    local fit, shown = Window(#list), 0
    for i = 1, fit do
        local src = list[offset + i]
        if not src then break end
        shown = i
        local row = win.rows[i] or SetupRow(i)
        Layout(row, 1, width)
        row.tip = nil
        row:EnableMouse(false)
        row.head:SetText("")
        local r, g, b = ClassRGB(src.classFilename)
        row.text:SetTextColor(r, g, b)
        if not pcall(row.text.SetFormattedText, row.text, "%d.  %s", offset + i, src.name) then row.text:SetText("?") end
        local cell = row.cells[1]
        cell:SetTextColor(1, 1, 1)
        row.bar:Hide()
        if metric == "x" then
            local at = f.stamps[src.deathRecapID]
            cell:SetText(at and Clock(at) or "")
        else
            local ok, text = pcall(ns.RaidPerSecond, src.totalAmount, math.max(1, math.floor(elapsed)))
            if not (ok and pcall(cell.SetText, cell, text)) then cell:SetText("?") end
            row.bar:SetStatusBarColor(r, g, b, 0.22)
            if pcall(function()
                row.bar:SetMinMaxValues(0, list[1].totalAmount)
                row.bar:SetValue(src.totalAmount)
            end) then row.bar:Show() end
        end
        row:Show()
    end
    HideFrom(shown + 1)
    win.none:SetText(#list > 0 and "" or (metric == "x" and s and "Nobody has died.") or "Waiting for the first numbers.")
end

local function Close()
    hand, closed, viewing = nil, true, nil
    GameTooltip:Hide()
    win:Hide()
end

local function Step(by)
    local list = Night()
    local at = #list + 1        -- past the end = what's going on now
    for i, r in ipairs(list) do if r == win.rec then at = i end end
    viewing = list[at + by]
end

local function Build()
    win = CreateFrame("Frame", "PoogeyToolsRaidGroupFrame", UIParent)
    win:Hide()
    win:SetSize(440, 330)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    Draggable(win)
    local pos = ns.db.settings.raidGroupWindow
    if not (type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
            and type(pos[3]) == "number" and type(pos[4]) == "number"
            and pcall(win.SetPoint, win, pos[1], UIParent, pos[2], pos[3], pos[4])) then
        win:ClearAllPoints()
        win:SetPoint("RIGHT", UIParent, "RIGHT", -40, 0)
    end
    ns.Skin.DarkBg(win)
    ns.Skin.Edge(win, "popEdge")

    win.title = Text(win, ns.Skin.HEAD_SMALL)
    win.title:SetPoint("TOPLEFT", 8, -8)
    win.title:SetPoint("RIGHT", win, "TOPRIGHT", -78, -14)
    win.close = Button("X", 20, "Close", "Closes this window until the next boss pull. Boss report on the Raid tab (Consumables), or a click on a raid mode icon, brings it back.", function() end)
    win.close:SetPoint("TOPRIGHT", -5, -5)
    win.close:SetScript("OnClick", ns.Safe(Close))
    win.next = Button(">", 20, "Next pull", "Shows the pull after this one, and in the end what's going on now.", function() Step(1) end)
    win.next:SetPoint("RIGHT", win.close, "LEFT", -3, 0)
    win.prev = Button("<", 20, "Pull before", "Shows the pull before this one. Tonight's pulls stay here, also after a /reload.", function() Step(-1) end)
    win.prev:SetPoint("RIGHT", win.next, "LEFT", -3, 0)
    win.pages = {}
    for _, e in ipairs(PAGES) do
        local b = Button(e[2], e[3], e[2], e[4], function()
            if win.live then ns.db.settings.raidGroupLive = e[1] else page = e[1] end
        end)
        win.pages[e[1]] = b
    end
    win.top = Text(win)
    win.top:SetPoint("TOPLEFT", 8, -49)
    win.top:SetPoint("RIGHT", win, "TOPRIGHT", -8, -55)
    win.second = Text(win)
    win.second:SetPoint("TOPLEFT", 8, -64)
    win.second:SetPoint("RIGHT", win, "TOPRIGHT", -8, -70)

    win.list = CreateFrame("Frame", nil, win)
    win.list:SetPoint("BOTTOMRIGHT", -6, 20)
    win.rows = {}
    win.none = Text(win)
    win.none:SetPoint("TOPLEFT", win.list, "TOPLEFT", 4, -4)
    win.none:SetPoint("RIGHT", win.list, "RIGHT", -4, 0)
    if win.none.SetWordWrap then win.none:SetWordWrap(true) end
    win.more = Text(win)
    win.more:SetPoint("BOTTOMLEFT", 8, 5)
    win.more:SetTextColor(0.6, 0.6, 0.6)

    win:EnableMouseWheel(true)
    win:SetScript("OnMouseWheel", ns.Safe(function(_, delta)
        offset = math.max(0, offset - delta * 3)
        GameTooltip:Hide()
        Refresh(true)
    end))
    ns.Skin.MakeResizable(win, MIN_W, MIN_H, "raidGroupSize", SavePosition)
    win:SetScript("OnSizeChanged", ns.Safe(function() if win:IsShown() then Refresh(true) end end))
end

-- Whether it belongs on screen now.
local function Wanted(f, p)
    if hand then return true end
    if closed or ns.db.settings.raidGroup == false or not ns.RaidModeOn() then return false end
    return f ~= nil or p ~= nil
end

local function DrawFrame(live, summary, current)
    win.live = live
    local x = 6
    for _, e in ipairs(PAGES) do
        local b, on = win.pages[e[1]], e[live and 5 or 6]
        b:SetShown(on)
        if on then
            b:ClearAllPoints()
            b:SetPoint("TOPLEFT", x, -26)
            x = x + e[3] + 3
            ns.Skin.SetSelected(b, e[1] == current)
        end
    end
    win.top:SetShown(summary)
    win.second:SetShown(summary)
    win.list:SetPoint("TOPLEFT", 6, summary and -82 or -49)
end

Refresh = function(force)
    if not ns.db then return end
    local f, p, elapsed = ns.RaidFightNow()
    -- Without raid mode nothing reads a pull's numbers or clears it later.
    if p and (GetTime() - p.ended > SHOWN or not p.rec and not ns.RaidModeOn()) then p = nil end
    if not Wanted(f, p) then
        if win and win:IsShown() then
            GameTooltip:Hide()
            win:Hide()
        end
        return
    end
    if not win then Build() end
    if not win:IsShown() then
        force = true
        win:Show()
    end

    if f and not viewing then
        if not force and drawnAt and GetTime() - drawnAt < 0.9 then return end
        drawnAt, drawnSig, win.rec = GetTime(), nil, nil
        local metric = ns.db.settings.raidGroupLive
        if metric ~= "h" and metric ~= "x" then metric = "d" end
        if force or not win.live then DrawFrame(true, false, metric) end
        win.title:SetText(f.name .. (ns.RaidModeOn() and ("  |cff999999" .. Clock(elapsed) .. "|r") or ""))
        win.prev:SetEnabled(#Saved() > 0)
        win.next:SetEnabled(false)
        if ns.RaidModeOn() then
            DrawLive(f, metric, elapsed)
        else
            Window(0)
            HideFrom(1)
            win.none:SetText("Turn raid mode on to see the group live.")
        end
        return
    end

    -- The pull that just ended, or one from earlier tonight.
    local night = Night()
    local r = viewing or not p and night[#night] or p and p.rec
    local sig = table.concat({ tostring(r), tostring(p), p and p.state or "", page, offset, #night, tostring(f) }, "|")
    if sig == drawnSig and not force then return end
    drawnSig, win.rec = sig, r
    local at = #night + 1
    for i, o in ipairs(night) do if o == r then at = i end end
    win.prev:SetEnabled(at > 1 and #night > 0)
    win.next:SetEnabled(at < #night or viewing ~= nil and (f ~= nil or p ~= nil and not p.rec))
    DrawFrame(false, r ~= nil, page)
    if not r then
        win.title:SetText(p and p.name or "Boss report")
        Window(0)
        HideFrom(1)
        win.none:SetText(p and (p.state == "wait" and "The numbers come when combat ends." or "No numbers for this pull.")
            or "No boss pulls yet. With raid mode on, this lists everyone during a boss and compares them after it.")
        return
    end
    local d = Parse(r)
    Compare(r, d)
    win.title:SetText(tostring(r.name) .. (r.kill and "  |cff40ff40Kill " or "  |cffff5050Wipe ") .. Clock(r.time) .. "|r  |cff999999"
        .. (time() - r.at > NIGHT and ns.TimeAgo(r.at) or ("pull " .. at .. " of " .. #night)) .. "|r")
    local top, second = Summary(r, d)
    win.top:SetText(top)
    win.second:SetText(second)
    if page == "x" then
        DrawRows(DeathRows(d), 2)
        win.none:SetText(#d.deaths == 0 and "Nobody died." or "")
    else
        DrawRows(EveryoneRows(r, d), win.list:GetWidth() >= WIDE - 12 and 5 or 2)
        win.none:SetText("")
    end
end

function ns.RaidReviewRefresh() Refresh() end

-- A boss was pulled: back to what's going on now.
function ns.RaidReviewStart()
    viewing, closed, offset = nil, nil, 0
    drawnAt = nil
end

-- A pull ended.
function ns.RaidReviewEnd()
    offset, page = 0, "all"
end

function ns.RaidReviewClose()
    if win then Close() end
end

-- The Boss report button and a click on raid mode's icons.
function ns.RaidReviewToggle()
    if win and win:IsShown() then return Close() end
    hand, closed, viewing, offset = true, nil, nil, 0
    Refresh(true)
end

-- For /poogey debug (through RaidMode.lua): which lists the meter has, and
-- whether names and death details can be read now. Never the values.
function ns.RaidReviewDebugInfo()
    local parts = {}
    for _, kind in ipairs({ "DamageDone", "HealingDone", "DamageTaken", "Interrupts", "Dispels", "Deaths" }) do
        local s = api.MeterSession(kind)
        local src = s and s.combatSources[1]
        parts[#parts + 1] = kind .. " " .. (not s and "no" or not src and "empty"
            or ((api.IsSecret(src.name) or api.IsSecret(src.totalAmount)) and "hidden" or "yes"))
        if kind == "Deaths" and src and not api.IsSecret(src.deathRecapID) then
            local recap = api.DeathRecap(src.deathRecapID)
            parts[#parts + 1] = "recap " .. (recap and (#recap .. " hits") or "no")
        end
    end
    return "group: " .. table.concat(parts, ", ") .. ", pulls saved " .. #Saved()
end
