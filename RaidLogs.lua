-- PoogeyTools: Raid logs
-- The Raid logs view (Consumables tab): your boss kills from the combat logs
-- on this PC, with Warcraft Logs percentiles when there's a key. An addon
-- can't read those itself: Get-Raid-Logs.bat (RaidLogs.ps1) does, outside
-- the game, and writes RaidLogData.lua, which the .toc loads just before
-- this file. So it changes at a /reload, never by itself.
--
-- Also gives the boss panel (RaidFight.lua) a best kill for bosses the
-- game's meter has none for yet: ns.RaidLogBoss.
--
-- Nothing here is saved, synced or sent. ns.raidLogs = { made = epoch,
--   chars = { [char key] = { ["encounter-difficulty"] = {
--     name, raid, pulls, kills,
--     time, groupDps, at      your best kill: the one with the highest group DPS
--     dps, hps                your own bests, from any kill
--     parse, parseHps         your best Warcraft Logs percentiles, damage and healing
--     last = { at, kill, time, groupDps, players = {   the newest kill, else pull
--       { name, dps, hps, deaths, parse =, parseHps =, me = true } } } } } } }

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
    { "boss", "Boss", 0, false, "Hover a row for everyone's numbers in your newest kill of that boss." },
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

local function SetupRow(i)
    local row = CreateFrame("Frame", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    row:EnableMouse(true)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.head = Text(row, ns.Skin.HEAD_SMALL)
    row.head:SetPoint("LEFT", 6, -2)
    row.cells = {}
    for c, col in ipairs(COLUMNS) do
        local fs = Text(row)
        if col[4] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
    end
    row:SetScript("OnEnter", RowEnter)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)
    panel.hint = Text(panel)
    panel.hint:SetPoint("TOPLEFT", 8, -8)
    panel.hint:SetPoint("RIGHT", -8, 0)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    panel.heads = {}
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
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

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsRaidLogsScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -46)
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
        local made = Num(Table(ns.raidLogs).made)
        panel.hint:SetText(made and ("Logs last read " .. ns.TimeAgo(made) .. ".") or "")
        panel.empty:SetText((made and "No raid bosses by this character in your logs yet. " or "Your raid boss kills show here. ") .. HOW)
        panel.empty:SetWidth(math.max(100, width - 8))
        for _, r in ipairs(panel.rows) do r:Hide() end
        panel.list:SetHeight(ROW_H * 4)
        return
    end
    panel.hint:SetText("Logs read " .. ns.TimeAgo(Num(Table(ns.raidLogs).made))
        .. ". After a raid: double-click Get-Raid-Logs.bat in the addon folder, then /reload.")

    -- The boss name takes what's left.
    local rest = 6
    for _, col in ipairs(COLUMNS) do rest = rest + col[3] end
    local x, at, widths = 6, {}, {}
    for i, col in ipairs(COLUMNS) do
        local w = col[3] > 0 and col[3] or math.max(80, width - rest - 6)
        at[i], widths[i] = x, w
        panel.heads[i]:ClearAllPoints()
        panel.heads[i]:SetPoint("TOPLEFT", x + 4, -30)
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
