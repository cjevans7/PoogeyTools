-- PoogeyTools: Raid logs
-- The Raid logs view (Consumables tab): your boss pulls from the combat logs
-- on this PC, with Warcraft Logs percentiles when there's a key. Raids lists
-- every pull by night and opens one (players, then their abilities, or the
-- deaths); Bosses has a row per boss with your bests. An addon
-- can't read those itself: Get-Raid-Logs.bat (RaidLogs.ps1) does, outside
-- the game, and writes RaidLogData.lua, which the .toc loads just before
-- this file. So it changes at a /reload, never by itself.
--
-- Also gives the boss panel (RaidFight.lua) a best kill for bosses the
-- game's meter has none for yet: ns.RaidLogBoss. And the Group window
-- (RaidReview.lua) everyone's earlier kills: ns.RaidLogKills.
--
-- Nothing here is saved, synced or sent. ns.raidLogs = { made = epoch,
--   chars = { [char key] = { ["encounter-difficulty"] = {
--     name, raid, pulls, kills,
--     time, groupDps, at      your best kill: the one with the highest group DPS
--     dps, hps                your own bests, from any kill
--     parse, parseHps         your best Warcraft Logs percentiles, damage and healing
--     last = { at, kill, time, groupDps, players = {   the newest kill, else pull
--       { name, dps, hps, deaths, parse =, parseHps =, me = true } } } } } },
--   pulls = { { at, id, diff, name, raid, kill, time, char, full, data } },   oldest first;
--     data is one text with everything about the pull, only taken apart while
--     that pull is open (Read, below; written by Add-Pulls in RaidLogs.ps1)
--   spells = { ["id"] = name } }
-- Settings, all optional: raidLogPage ("raids", "bosses"), raidLogMetric.

local _, ns = ...

local ROW_H = 20
local MAX_NAMES = 25    -- players in a tooltip

local panel
local drawnSig

local function Num(v) return type(v) == "number" and v or nil end
local function Table(v) return type(v) == "table" and v or {} end

-- Every boss of the character you're on.
local function Bosses()
    return Table(Table(Table(ns.raidLogs).chars)[ns.CharKey()])
end

-- One boss of the character you're on, or nil.
function ns.RaidLogBoss(id, diff)
    local b = Bosses()[id .. "-" .. diff]
    return type(b) == "table" and b or nil
end

-- Warcraft Logs' own colours for a percentile.
local COLOURS = { { 100, "e5cc80" }, { 99, "e268a8" }, { 95, "ff8000" }, { 75, "a335ee" }, { 50, "0070ff" }, { 25, "1eff00" } }
function ns.ParseText(pct)
    for _, c in ipairs(COLOURS) do
        if pct >= c[1] then return "|cff" .. c[2] .. math.floor(pct) .. "|r" end
    end
    return "|cff9d9d9d" .. math.floor(pct) .. "|r"
end

local function Clock(sec) return string.format("%d:%02d", math.floor(sec / 60), sec % 60) end

local function Amount(v)
    if v >= 10000 then return string.format("%.1fK", v / 1000) end
    return tostring(math.floor(v + 0.5))
end

-- { id, title, width (0 = the rest), right-aligned, tooltip }
local COLUMNS = {
    { "boss", "Boss", 0, false, "Hover a row for everyone's numbers in your newest kill of that boss, click it to open that pull." },
    { "kills", "Kills", 64, true, "Kills / pulls in your logs." },
    { "last", "Last kill", 76, true, "When you last killed it." },
    { "time", "Best kill", 66, true, "How long your best kill took: the one with the highest group DPS." },
    { "group", "Group DPS", 78, true, "Everyone's damage per second in your best kill." },
    { "own", "Your best", 84, true, "Your own best DPS in a kill, or HPS while the Consumables list is on Healing." },
    { "parse", "Percentile", 74, true, "Your best Warcraft Logs percentile: 90 means better than 90% of kills by players like you. Needs a Warcraft Logs key and uploaded logs." },
}

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Healing() return ns.RaidHealing ~= nil and ns.RaidHealing() end

local function RowEnter(self)
    self.hl:Show()
    local b = self.boss
    local last = b and Table(b.last)
    if not last or type(last.players) ~= "table" then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(tostring(b.name), 1, 0.82, 0)
    GameTooltip:AddLine((last.kill and "Newest kill" or "Newest pull, not killed yet")
        .. (Num(last.at) and (", " .. ns.TimeAgo(last.at)) or "")
        .. (Num(last.time) and (": " .. Clock(last.time)) or "")
        .. (Num(last.groupDps) and (", group DPS " .. Amount(last.groupDps)) or ""), 1, 1, 1)
    local shown = 0
    for _, p in ipairs(last.players) do
        if type(p) == "table" and shown < MAX_NAMES then
            shown = shown + 1
            local dps, hps, deaths = Num(p[2]) or 0, Num(p[3]) or 0, Num(p[4]) or 0
            local heals = hps > dps
            local pct = Num(heals and p.parseHps or not heals and p.parse or nil)
            local name = tostring(p[1])
            if deaths > 0 then name = name .. "  |cffff5050" .. (deaths == 1 and "died" or ("died " .. deaths .. "x")) .. "|r" end
            local r, g, bl = 1, 1, 1
            if p.me then r, g, bl = 1, 0.82, 0 end
            GameTooltip:AddDoubleLine(name, Amount(heals and hps or dps) .. (heals and " hps" or " dps")
                .. (pct and ("   " .. ns.ParseText(pct)) or ""), r, g, bl, r, g, bl)
        end
    end
    if #last.players > shown then GameTooltip:AddLine("and " .. (#last.players - shown) .. " more", 0.6, 0.6, 0.6) end
    GameTooltip:Show()
end

---------------------------------------------------------------------------
-- Raids page: pick a pull on the left, look into it on the right
---------------------------------------------------------------------------
local LEFT_W = 232
local NIGHT = 4 * 3600      -- a longer break than this starts a new night
local ENV = "Interface\\Icons\\INV_Misc_QuestionMark"
local MELEE = "Interface\\Icons\\INV_Sword_04"

-- What you can look at: { id, button, width, field in the player line, per second, tooltip }
local METRICS = {
    { "d", "Damage", 68, "d", "DPS", "Damage everyone did. Click a player for their abilities." },
    { "h", "Healing", 68, "h", "HPS", "Healing everyone did, shields included, without overhealing. Click a player for their abilities." },
    { "t", "Damage taken", 100, "t", "per sec", "Damage everyone took, shielded damage included. Click a player for what hit them." },
    { "x", "Deaths", 60, "x", nil, "Who died, when and to what. Click one for the last ten seconds before it." },
}
local METRIC = {}
for _, m in ipairs(METRICS) do METRIC[m[1]] = m end

local browse                -- the page's frame
local picked                -- the pull that's open (a record of ns.raidLogs.pulls)
local pickedChar            -- the character that pull was picked on
local who, death            -- the player or the death that's open
local detail, detailOf      -- the open pull taken apart, and which one that is
local browseSig
local shownPull            -- the pull the left list was last scrolled to

local function Pulls()
    local key, list = ns.CharKey(), {}
    for _, p in ipairs(Table(Table(ns.raidLogs).pulls)) do
        if type(p) == "table" and p.char == key and Num(p.at) and type(p.data) == "string" then list[#list + 1] = p end
    end
    return list             -- oldest first, as written
end

local function Fields(line)
    local f = {}
    for v in (line .. "\t"):gmatch("([^\t]*)\t") do f[#f + 1] = v end
    return f
end

local function N(v) return tonumber(v) or 0 end

-- Takes a pull's text apart (the lines are described in RaidLogs.ps1).
local function Read(p)
    local d = { players = {}, byName = {}, abilities = {}, deaths = {} }
    local last
    for line in p.data:gmatch("[^\n]+") do
        local f = Fields(line)
        if f[1] == "P" and f[2] then
            local e = { name = f[2], class = f[3] ~= "" and f[3] or nil, d = N(f[4]), h = N(f[5]), t = N(f[6]), x = N(f[7]),
                pd = tonumber(f[8]), ph = tonumber(f[9]), me = f[10] == "1" }
            d.players[#d.players + 1] = e
            d.byName[e.name] = e
        elseif f[1] == "A" and f[5] then
            d.abilities[#d.abilities + 1] = { who = f[2], what = f[3], spell = f[4], from = f[5],
                total = N(f[6]), hits = N(f[7]), crits = N(f[8]), max = N(f[9]), over = N(f[10]) }
        elseif f[1] == "D" and f[2] then
            last = { who = f[2], at = N(f[3]) / 1000, events = {} }
            d.deaths[#d.deaths + 1] = last
        elseif f[1] == "E" and last and f[4] then
            last.events[#last.events + 1] = { at = N(f[2]) / 1000, heal = f[3] == "h", spell = f[4], from = f[5] or "",
                amount = N(f[6]), left = N(f[7]) }
        end
    end
    return d
end

local function Detail()
    if detailOf ~= picked then
        detailOf = picked
        local ok, d = pcall(Read, picked)
        detail = ok and d or nil
    end
    return detail
end

local function SpellText(key)
    if key == "0" then return "Melee" end
    return tostring(Table(Table(ns.raidLogs).spells)[key] or key)
end

local function SpellIcon(key)
    if key == "0" then return MELEE end
    local id = tonumber(key)
    return id and ns.API.SpellIcon and ns.API.SpellIcon(id) or ENV
end

local function Colored(d, name)
    local e = d.byName[name]
    return ns.ClassColored(name, e and e.class)
end

local function ClassRGB(class)
    local c = class and RAID_CLASS_COLORS and RAID_CLASS_COLORS[class]
    if c then return c.r, c.g, c.b end
    return 0.6, 0.6, 0.6
end

local function Pct(part, all)
    if all <= 0 then return "-" end
    return string.format("%.1f%%", part / all * 100)
end

-- The rows on the right for what's open. Each: { text, cells = { ... }, bar
-- (0 to 1), r, g, b, icon, tip = { ... }, open = fn }. Also the column names.
local function AbilityRows(d, m)
    local rows, all, top = {}, 0, 0
    -- Pets and ranks of one ability are one row.
    local seen, list = {}, {}
    for _, a in ipairs(d.abilities) do
        if a.who == who and a.what == m[1] then
            local label = SpellText(a.spell)
            if m[1] == "t" then
                if a.from ~= "" then label = label .. "  |cff999999" .. a.from .. "|r" end
            elseif a.from == "pet" then
                label = label .. "  |cff999999pet|r"
            end
            local e = seen[label]
            if not e then
                e = { label = label, spell = a.spell, total = 0, hits = 0, crits = 0, max = 0, over = 0 }
                seen[label] = e
                list[#list + 1] = e
            end
            e.total, e.hits, e.crits, e.over = e.total + a.total, e.hits + a.hits, e.crits + a.crits, e.over + a.over
            e.max = math.max(e.max, a.max)
            all = all + a.total
        end
    end
    table.sort(list, function(x, y)
        if x.total ~= y.total then return x.total > y.total end
        return x.label < y.label
    end)
    if list[1] then top = list[1].total end
    local class = d.byName[who] and d.byName[who].class
    for _, e in ipairs(list) do
        local r, g, b = ClassRGB(class)
        rows[#rows + 1] = { text = e.label, icon = SpellIcon(e.spell), bar = top > 0 and e.total / top or 0, r = r, g = g, b = b,
            cells = { Amount(e.total), tostring(e.hits), m[1] == "h" and Pct(e.over, e.total + e.over) or Pct(e.crits, e.hits), Pct(e.total, all) },
            tip = { SpellText(e.spell), "Hits: " .. e.hits .. ", crits: " .. e.crits,
                "Average: " .. Amount(e.hits > 0 and e.total / e.hits or 0) .. ", biggest: " .. Amount(e.max),
                e.over > 0 and ("Overhealing: " .. Amount(e.over)) or nil } }
    end
    return rows, { "Amount", "Hits", m[1] == "h" and "Overheal" or "Crit", "Share" }
end

local function PlayerRows(d, m, took, full)
    local list, all, rows = {}, 0, {}
    for _, e in ipairs(d.players) do
        if e[m[4]] > 0 then list[#list + 1] = e end
        all = all + e[m[4]]
    end
    table.sort(list, function(x, y)
        if x[m[4]] ~= y[m[4]] then return x[m[4]] > y[m[4]] end
        return x.name < y.name
    end)
    local parses = m[1] ~= "t"
    for i, e in ipairs(list) do
        local r, g, b = ClassRGB(e.class)
        local pct = m[1] == "d" and e.pd or m[1] == "h" and e.ph or nil
        rows[i] = { text = i .. ".  " .. ns.ClassColored(e.name, e.class) .. (e.me and "  |cffffd100you|r" or "")
                .. (e.x > 0 and "  |cffff5050died|r" or ""),
            bar = e[m[4]] / list[1][m[4]], r = r, g = g, b = b,
            cells = { Amount(e[m[4]]), Amount(e[m[4]] / took), Pct(e[m[4]], all), parses and (pct and ns.ParseText(pct) or "-") or "" },
            tip = { e.name, full and (m[1] == "t" and "Click for what hit them." or "Click for their abilities.")
                or "Only totals are kept for this older pull." },
            open = full and function() who = e.name end or nil }
    end
    return rows, { "Amount", m[5], "Share", parses and "Percentile" or "" }
end

local function DeathRows(d, full)
    local rows = {}
    for _, x in ipairs(d.deaths) do
        local hit
        for _, e in ipairs(x.events) do if not e.heal then hit = e end end
        rows[#rows + 1] = { text = Colored(d, x.who) .. "  |cff999999" .. (hit and (SpellText(hit.spell)
                .. (hit.from ~= "" and (", " .. hit.from) or "")) or "unknown") .. "|r",
            icon = hit and SpellIcon(hit.spell) or ENV, cells = { "", "", hit and Amount(hit.amount) or "-", Clock(x.at) },
            tip = { x.who, "Click for the last ten seconds before this death." }, open = function() death = x end }
    end
    if not full then
        for _, e in ipairs(d.players) do
            if e.x > 0 then rows[#rows + 1] = { text = Colored(d, e.name), cells = { "", "", "", e.x .. "x" },
                tip = { e.name, "Only totals are kept for this older pull." } } end
        end
    end
    return rows, { "", "", "Last hit", full and "Time" or "Deaths" }
end

local function DeathDetail(d)
    local rows = {}
    for _, e in ipairs(death.events) do
        local before = math.max(0, death.at - e.at)
        rows[#rows + 1] = { text = SpellText(e.spell) .. (e.from ~= "" and ("  |cff999999" .. e.from .. "|r") or ""), icon = SpellIcon(e.spell),
            cells = { string.format("-%.1fs", before), "", (e.heal and "|cff40ff40+" or "|cffff5050-") .. Amount(e.amount) .. "|r",
                e.left >= 0 and Amount(e.left) or "|cff888888shield|r" },
            tip = { SpellText(e.spell), e.heal and "A heal." or "A hit. What a shield took is counted in it.",
                "Health left is what the game logged right after it." } }
    end
    return rows, { "Before", "", "Amount", "Health left" }, Colored(d, death.who) .. " died at " .. Clock(death.at)
end

-- The kills of a boss in your logs before a moment, for the Group window
-- (RaidReview.lua): { time, players = { { name, d, h, x (deaths) } } }.
function ns.RaidLogKills(id, diff, before)
    local out = {}
    for _, p in ipairs(Table(Table(ns.raidLogs).pulls)) do
        if type(p) == "table" and p.kill and p.id == id and p.diff == diff and Num(p.at) and p.at < before
                and Num(p.time) and p.time > 0 and type(p.data) == "string" then
            local ok, d = pcall(Read, p)
            if ok then out[#out + 1] = { time = p.time, players = d.players } end
        end
    end
    return out
end

-- Opens a pull. Keeps the player when they're in it too.
local function Open(p)
    picked, pickedChar, death = p, ns.CharKey(), nil
    local d = Detail()
    if not (who and d and d.byName[who] and p.full) then who = nil end
    if browse then browse.right:SetVerticalScroll(0) end
end

local function Redraw()
    GameTooltip:Hide()
    browseSig = nil
    ns.RefreshRaidLogsPanel()
end

local function Metric()
    local m = METRIC[ns.db.settings.raidLogMetric]
    return m or METRIC[Healing() and "h" or "d"]
end

local function TipButton(b, title, text)
    b:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    b:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
end

local function Button(parent, label, width, title, text, click)
    local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
    b:SetSize(width, 20)
    b:SetText(label)
    b:SetScript("OnClick", ns.Safe(function(self) click(self); Redraw() end))
    TipButton(b, title, text)
    ns.Skin.Button(b)
    return b
end

local function Highlight(row)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
end

local function LeftRow(i)
    local row = CreateFrame("Button", nil, browse.leftList)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", browse.leftList, "RIGHT", 0, 0)
    Highlight(row)
    row.sel = row:CreateTexture(nil, "BACKGROUND")
    row.sel:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.sel:SetVertexColor(1, 1, 1, 0.12)
    row.sel:SetAllPoints()
    row.head = Text(row, ns.Skin.HEAD_SMALL)
    row.head:SetPoint("LEFT", 4, -2)
    row.head:SetPoint("RIGHT", -2, -2)
    row.text = Text(row)
    row.text:SetPoint("LEFT", 10, 0)
    row.text:SetPoint("RIGHT", -78, 0)
    row.right = Text(row)
    row.right:SetPoint("RIGHT", -4, 0)
    row.right:SetJustifyH("RIGHT")
    row:SetScript("OnEnter", function(self)
        if not self.pull then return end
        self.hl:Show()
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(tostring(self.pull.name), 1, 0.82, 0)
        GameTooltip:AddLine((self.pull.kill and "Kill, " or "Wipe, ") .. date("%a %b %d, %H:%M", self.pull.at), 1, 1, 1)
        GameTooltip:AddLine("Click to look into this pull.", 0.7, 0.7, 0.7)
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", ns.Safe(function(self)
        if not self.pull then return end
        Open(self.pull)
        Redraw()
    end))
    return row
end

local CELL_W = { 66, 62, 66, 74 }
local CELLS = 268

local function RightRow(i)
    local row = CreateFrame("Button", nil, browse.rightList)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", browse.rightList, "RIGHT", 0, 0)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.bar:SetPoint("TOPLEFT", 0, -1)
    row.bar:SetPoint("BOTTOMLEFT", 0, 1)
    Highlight(row)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(ROW_H - 4, ROW_H - 4)
    row.icon:SetPoint("LEFT", 3, 0)
    row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    row.text = Text(row)
    row.cells = {}
    local x = -4
    for c = 4, 1, -1 do
        local fs = Text(row)
        fs:SetJustifyH("RIGHT")
        fs:SetWidth(CELL_W[c] - 4)
        fs:SetPoint("RIGHT", x, 0)
        x = x - CELL_W[c]
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", function(self)
        self.hl:Show()
        local tip = self.data and self.data.tip
        if not tip then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(tip[1], 1, 0.82, 0)
        for n = 2, 4 do if tip[n] then GameTooltip:AddLine(tip[n], 1, 1, 1) end end
        GameTooltip:Show()
    end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", ns.Safe(function(self)
        if not (self.data and self.data.open) then return end
        self.data.open()
        browse.right:SetVerticalScroll(0)
        Redraw()
    end))
    return row
end

local function Scroll(parent, name)
    local s = CreateFrame("ScrollFrame", name, parent, "UIPanelScrollFrameTemplate")
    local list = CreateFrame("Frame", nil, s)
    list:SetSize(1, 1)
    s:SetScrollChild(list)
    ns.Skin.Scroll(s)
    return s, list
end

local function BuildBrowse(parent)
    browse = CreateFrame("Frame", nil, parent)
    browse.left, browse.leftList = Scroll(browse, "PoogeyToolsRaidPullsScroll")
    browse.left:SetPoint("TOPLEFT", 4, -2)
    browse.left:SetPoint("BOTTOMLEFT", 4, 6)
    browse.left:SetWidth(LEFT_W - 26)

    local x = LEFT_W + 8
    browse.title = Text(browse, ns.Skin.HEAD_SMALL)
    browse.title:SetPoint("TOPLEFT", x, -3)
    browse.title:SetPoint("RIGHT", browse, "TOPRIGHT", -62, -9)
    browse.next = Button(browse, ">", 24, "Next pull", "Opens the pull after this one.", function() if browse.newer then Open(browse.newer) end end)
    browse.next:SetPoint("TOPRIGHT", -6, 0)
    browse.prev = Button(browse, "<", 24, "Pull before", "Opens the pull before this one.", function() if browse.older then Open(browse.older) end end)
    browse.prev:SetPoint("RIGHT", browse.next, "LEFT", -3, 0)

    browse.metrics = {}
    local at = x
    for _, m in ipairs(METRICS) do
        local b = Button(browse, m[2], m[3], m[2], m[6], function()
            ns.db.settings.raidLogMetric = m[1]
            death = nil
            browse.right:SetVerticalScroll(0)
        end)
        b:SetPoint("TOPLEFT", at, -22)
        at = at + m[3] + 3
        browse.metrics[m[1]] = b
    end
    browse.back = Button(browse, "Back", 56, "Back", "Back to everyone in this pull.", function()
        who, death = nil, nil
        browse.right:SetVerticalScroll(0)
    end)
    browse.back:SetPoint("TOPLEFT", at + 8, -22)

    browse.what = Text(browse, ns.Skin.HEAD_SMALL)
    browse.what:SetPoint("TOPLEFT", x, -47)
    browse.what:SetPoint("RIGHT", browse, "TOPRIGHT", -CELLS - 30, -53)
    browse.heads = {}
    local hx = -30
    for c = 4, 1, -1 do
        local fs = Text(browse, ns.Skin.HEAD_SMALL)
        fs:SetJustifyH("RIGHT")
        fs:SetWidth(CELL_W[c] - 4)
        fs:SetPoint("TOPRIGHT", hx, -47)
        hx = hx - CELL_W[c]
        browse.heads[c] = fs
    end

    browse.right, browse.rightList = Scroll(browse, "PoogeyToolsRaidPullScroll")
    browse.right:SetPoint("TOPLEFT", x, -62)
    browse.right:SetPoint("BOTTOMRIGHT", -26, 6)
    browse.none = Text(browse)
    browse.none:SetPoint("TOPLEFT", x, -68)
    browse.none:SetPoint("TOPRIGHT", -30, -68)
    if browse.none.SetWordWrap then browse.none:SetWordWrap(true) end
    browse.leftRows, browse.rightRows = {}, {}
end

local function DrawLeft(list)
    browse.leftList:SetWidth(LEFT_W - 28)
    -- Nights in order, then newest night on top with its pulls from first to last.
    local nights = {}
    for i, p in ipairs(list) do
        local before = list[i - 1]
        local n = nights[#nights]
        if not n or p.raid ~= before.raid or p.at - before.at > NIGHT then
            n = { raid = p.raid, at = p.at }
            nights[#nights + 1] = n
        end
        n[#n + 1] = p
    end
    local n, pickedRow = 0, nil
    local function Row()
        n = n + 1
        local row = browse.leftRows[n] or LeftRow(n)
        browse.leftRows[n] = row
        row:Show()
        return row
    end
    for i = #nights, 1, -1 do
        local night = nights[i]
        local h = Row()
        h.pull = nil
        h:EnableMouse(false)
        h.sel:Hide()
        h.head:SetText(date("%b %d", night.at) .. "  " .. (night.raid ~= "" and tostring(night.raid) or "Raid"))
        h.head:Show()
        h.text:SetText("")
        h.right:SetText("")
        local tries = {}
        for _, p in ipairs(night) do
            local key = tostring(p.id) .. "-" .. tostring(p.diff)
            tries[key] = (tries[key] or 0) + 1
            local row = Row()
            row.pull = p
            row:EnableMouse(true)
            row.head:Hide()
            row.sel:SetShown(p == picked)
            if p == picked then pickedRow = n end
            row.text:SetText(tostring(p.name) .. (tries[key] > 1 and ("  |cff999999#" .. tries[key] .. "|r") or ""))
            row.right:SetText((p.kill and "|cff40ff40Kill " or "|cffff5050Wipe ") .. Clock(Num(p.time) or 0) .. "|r")
        end
    end
    for i = n + 1, #browse.leftRows do browse.leftRows[i]:Hide() end
    browse.leftList:SetHeight(math.max(1, n * ROW_H))
    -- A pull opened from elsewhere may be out of sight.
    if pickedRow and shownPull ~= picked then
        shownPull = picked
        local top, high, now = (pickedRow - 1) * ROW_H, browse.left:GetHeight(), browse.left:GetVerticalScroll()
        if top < now or top + ROW_H > now + high then
            browse.left:SetVerticalScroll(math.max(0, math.min(top - ROW_H, n * ROW_H - high)))
        end
    end
end

local function DrawRight(m)
    local d = Detail()
    local p = picked
    local took = math.max(1, Num(p.time) or 1)
    local rows, heads, what = {}, { "", "", "", "" }, nil
    local empty = "This pull can't be read. Run Get-Raid-Logs.bat again, then /reload."
    if d then
        empty = "Nothing here in this pull."
        if m[1] == "x" then
            if death then rows, heads, what = DeathDetail(d) else rows, heads = DeathRows(d, p.full) end
            if #rows == 0 then empty = death and "No hits were logged before this death." or "Nobody died." end
        elseif who then
            rows, heads = AbilityRows(d, m)
            what = Colored(d, who)
        else
            rows, heads = PlayerRows(d, m, took, p.full)
            if m[1] == "t" and not p.full then empty = "Damage taken wasn't kept for this older pull." end
        end
        local sum = 0
        for _, e in ipairs(d.players) do sum = sum + e.d end
        browse.title:SetText(tostring(p.name) .. (p.kill and "  |cff40ff40Kill " or "  |cffff5050Wipe ") .. Clock(took) .. "|r  |cff999999"
            .. date("%b %d, %H:%M", p.at) .. "  Group DPS " .. Amount(sum / took) .. "|r")
    else
        browse.title:SetText(tostring(p.name))
    end
    browse.back:SetShown(who ~= nil and m[1] ~= "x" or death ~= nil)
    browse.what:SetText(what or (m[1] == "x" and "Deaths" or "Everyone"))
    for c, fs in ipairs(browse.heads) do fs:SetText(heads[c]) end
    for key, b in pairs(browse.metrics) do ns.Skin.SetSelected(b, key == m[1]) end

    local width = math.max(1, math.floor(browse.right:GetWidth() + 0.5))
    browse.rightList:SetWidth(width)
    for i, e in ipairs(rows) do
        local row = browse.rightRows[i] or RightRow(i)
        browse.rightRows[i] = row
        row.data = e
        row.icon:SetShown(e.icon ~= nil)
        if e.icon then row.icon:SetTexture(e.icon) end
        row.text:ClearAllPoints()
        row.text:SetPoint("LEFT", e.icon and ROW_H + 4 or 4, 0)
        row.text:SetWidth(math.max(40, width - CELLS - (e.icon and ROW_H + 4 or 4) - 4))
        row.text:SetText(e.text)
        for c, fs in ipairs(row.cells) do fs:SetText(e.cells[c] or "") end
        row.bar:SetShown((e.bar or 0) > 0)
        if (e.bar or 0) > 0 then
            row.bar:SetWidth(math.max(1, width * math.min(1, e.bar)))
            row.bar:SetVertexColor(e.r, e.g, e.b, 0.22)
        end
        row:Show()
    end
    for i = #rows + 1, #browse.rightRows do browse.rightRows[i]:Hide() end
    browse.rightList:SetHeight(math.max(1, #rows * ROW_H))
    browse.none:SetText(#rows == 0 and empty or "")
end

local function RefreshBrowse(list)
    local key = ns.CharKey()
    -- After changing character: start on that one's newest pull.
    if not picked or pickedChar ~= key then
        who = nil
        Open(list[#list])
    end
    local m = Metric()
    local sig = table.concat({ key, m[1], tostring(who), tostring(death), tostring(picked), math.floor(browse:GetWidth() + 0.5) }, "|")
    if sig == browseSig then return end
    browseSig = sig
    browse.older, browse.newer = nil, nil
    for i, p in ipairs(list) do
        if p == picked then browse.older, browse.newer = list[i - 1], list[i + 1] end
    end
    browse.prev:SetEnabled(browse.older ~= nil)
    browse.next:SetEnabled(browse.newer ~= nil)
    DrawLeft(list)
    DrawRight(m)
end

-- A boss's row on the Bosses page opens the pull its tooltip is about.
local function OpenBoss(b)
    local at = b and Table(b.last).at
    if not at then return end
    for _, p in ipairs(Pulls()) do
        if p.at == at and p.name == b.name then
            who = nil
            Open(p)
            ns.db.settings.raidLogPage = "raids"
            Redraw()
            return
        end
    end
    ns.Print("that kill is too old to open. Its numbers are in the row's tooltip.")
end

---------------------------------------------------------------------------
-- Bosses page: one row per boss
---------------------------------------------------------------------------
local function SetupRow(i)
    local row = CreateFrame("Button", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    Highlight(row)
    row.head = Text(row, ns.Skin.HEAD_SMALL)
    row.head:SetPoint("LEFT", 6, -2)
    row.cells = {}
    for c, col in ipairs(COLUMNS) do
        local fs = Text(row)
        if col[4] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnClick", ns.Safe(function(self) OpenBoss(self.boss) end))
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)
    -- The two pages, and the switch between them.
    panel.pages = {}
    for i, e in ipairs({ { "raids", "Raids", "Every pull by night. Open one to see everyone's damage, healing, damage taken and deaths." },
        { "bosses", "Bosses", "One row per boss: kills, your best kill, your own best and your percentile. Click one to open its newest kill." } }) do
        local b = Button(panel, e[2], 64, e[2], e[3], function() ns.db.settings.raidLogPage = e[1] end)
        b:SetPoint("TOPLEFT", 4 + (i - 1) * 67, -3)
        panel.pages[e[1]] = b
    end
    panel.hint = Text(panel)
    panel.hint:SetPoint("TOPLEFT", 146, -7)
    panel.hint:SetPoint("RIGHT", panel, "TOPRIGHT", -8, -13)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    BuildBrowse(panel)
    browse:SetPoint("TOPLEFT", 0, -28)
    browse:SetPoint("BOTTOMRIGHT", 0, 0)
    local bosses = CreateFrame("Frame", nil, panel)
    bosses:SetPoint("TOPLEFT", 0, -28)
    bosses:SetPoint("BOTTOMRIGHT", 0, 0)
    panel.bosses = bosses

    panel.heads = {}
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, bosses)
        h:SetSize(math.max(col[3], 10), 14)
        h.text = Text(h, ns.Skin.HEAD_SMALL)
        h.text:SetAllPoints()
        h.text:SetText(col[2])
        if col[4] then h.text:SetJustifyH("RIGHT") end
        h:EnableMouse(true)
        h:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(col[2], 1, 0.82, 0)
            GameTooltip:AddLine(col[5], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        h:SetScript("OnLeave", function() GameTooltip:Hide() end)
        panel.heads[c] = h
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsRaidLogsScroll", bosses, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -18)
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

function ns.CreateRaidLogsPanel(parent)
    return panel or Build(parent)
end

-- The bosses to list, in the game's order, under their raid.
local function Rows()
    local list = {}
    for key, b in pairs(Bosses()) do
        local id, diff = tostring(key):match("^(%d+)%-(%d+)$")
        if id and type(b) == "table" then
            list[#list + 1] = { id = tonumber(id), diff = tonumber(diff), b = b, raid = tostring(b.raid or "") }
        end
    end
    table.sort(list, function(x, y)
        if x.diff ~= y.diff then return x.diff < y.diff end
        return x.id < y.id
    end)
    local rows, raid = {}, nil
    for _, e in ipairs(list) do
        if e.diff .. e.raid ~= raid then
            raid = e.diff .. e.raid
            rows[#rows + 1] = { head = e.raid ~= "" and e.raid or "Raid" }
        end
        rows[#rows + 1] = { b = e.b }
    end
    return rows
end

local HOW = "In Windows, open your PoogeyTools addon folder and double-click |cffffd100Get-Raid-Logs.bat|r after a raid, then type /reload. "
    .. "It reads the combat logs WoW saved on this PC, so /combatlog (or the Archon app) has to be on during the raid."

function ns.RefreshRaidLogsPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    -- Data from before the browser has no pulls: only the Bosses page then.
    local pulls = Pulls()
    local raids = #pulls > 0 and ns.db.settings.raidLogPage ~= "bosses"
    browse:SetShown(raids)
    panel.bosses:SetShown(not raids)
    for key, b in pairs(panel.pages) do
        b:SetShown(#pulls > 0)
        ns.Skin.SetSelected(b, (key == "raids") == raids)
    end
    local made = Num(Table(ns.raidLogs).made)
    if raids then
        panel.hint:SetText("Logs read " .. ns.TimeAgo(made) .. ". After a raid: Get-Raid-Logs.bat in the addon folder, then /reload.")
        drawnSig = nil
        return RefreshBrowse(pulls)
    end
    browseSig = nil
    local width = math.floor(panel.scroll:GetWidth() + 0.5)
    local healing = Healing()
    local sig = table.concat({ width, tostring(healing), math.floor(time() / 60) }, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    local rows = Rows()
    panel.list:SetWidth(math.max(1, width))
    for _, h in ipairs(panel.heads) do h:SetShown(#rows > 0) end
    panel.empty:SetShown(#rows == 0)
    if #rows == 0 then
        panel.hint:SetText(made and ("Logs last read " .. ns.TimeAgo(made) .. ".") or "")
        panel.empty:SetText((made and "No raid bosses by this character in your logs yet. " or "Your raid boss kills show here. ") .. HOW)
        panel.empty:SetWidth(math.max(100, width - 8))
        for _, r in ipairs(panel.rows) do r:Hide() end
        panel.list:SetHeight(ROW_H * 4)
        return
    end
    panel.hint:SetText(#pulls == 0 and "|cffff8040New: run Get-Raid-Logs.bat again, then /reload, to look into every pull.|r"
        or "Logs read " .. ns.TimeAgo(made) .. ". After a raid: Get-Raid-Logs.bat in the addon folder, then /reload.")

    -- The boss name takes what's left.
    local rest = 6
    for _, col in ipairs(COLUMNS) do rest = rest + col[3] end
    local x, at, widths = 6, {}, {}
    for i, col in ipairs(COLUMNS) do
        local w = col[3] > 0 and col[3] or math.max(80, width - rest - 6)
        at[i], widths[i] = x, w
        panel.heads[i]:ClearAllPoints()
        panel.heads[i]:SetPoint("TOPLEFT", x + 4, -2)
        panel.heads[i]:SetWidth(w)
        x = x + w
    end

    for n, e in ipairs(rows) do
        local row = panel.rows[n] or SetupRow(n)
        panel.rows[n] = row
        row.boss = e.b
        row.head:SetShown(e.head ~= nil)
        if e.head then row.head:SetText(e.head) end
        local b = e.b or {}
        local last = Table(b.last)
        local own = Num(healing and b.hps or not healing and b.dps or nil)
        local pct = Num(healing and b.parseHps or not healing and b.parse or nil)
        local texts = {
            tostring(b.name or "?"),
            (Num(b.kills) or 0) .. " / " .. (Num(b.pulls) or 0),
            last.kill and Num(last.at) and ns.TimeAgo(last.at) or "|cff888888not yet|r",
            Num(b.time) and Clock(b.time) or "-",
            Num(b.groupDps) and Amount(b.groupDps) or "-",
            own and (Amount(own) .. (healing and " hps" or " dps")) or "-",
            pct and ns.ParseText(pct) or "-",
        }
        for i, fs in ipairs(row.cells) do
            fs:SetShown(e.b ~= nil)
            if e.b then
                fs:ClearAllPoints()
                fs:SetPoint("LEFT", at[i], 0)
                fs:SetWidth(widths[i])
                fs:SetText(texts[i])
            end
        end
        row:Show()
    end
    for i = #rows + 1, #panel.rows do panel.rows[i]:Hide() end
    panel.list:SetHeight(#rows * ROW_H + 4)
end
