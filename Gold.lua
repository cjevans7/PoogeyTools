-- PoogeyTools: Gold
-- Records the current character's money and prints an all-alts report.

local _, ns = ...

local GOLD   = "|cffffd700g|r"
local SILVER = "|cffc7c7cfs|r"
local COPPER = "|cffeda55fc|r"

-- Formats copper as "1,234g 56s 78c", skipping leading zero units.
function ns.FormatMoney(copper)
    copper = copper or 0
    local g = math.floor(copper / 10000)
    local s = math.floor((copper % 10000) / 100)
    local c = copper % 100
    local parts = {}
    if g > 0 then
        local gs = tostring(g):reverse():gsub("(%d%d%d)", "%1,"):reverse():gsub("^,", "")
        table.insert(parts, gs .. GOLD)
    end
    if g > 0 or s > 0 then table.insert(parts, s .. SILVER) end
    table.insert(parts, c .. COPPER)
    return table.concat(parts, " ")
end

-- Signed, colored, compact change: "+1,234g" / "-56s 78c". Whole gold only
-- once the change is at least 1g, so the column stays narrow.
function ns.FormatMoneyDelta(copper)
    if not copper then return "|cff888888-|r" end
    if copper == 0 then return "|cff8888880|r" end
    local abs = math.abs(copper)
    local text
    if abs >= 10000 then
        text = ns.FormatMoney(abs - abs % 10000):gsub(" .*$", "")
    else
        text = ns.FormatMoney(abs)
    end
    if copper > 0 then return "|cff40ff40+|r" .. text end
    return "|cffff4040-|r" .. text
end

---------------------------------------------------------------------------
-- Daily history: c.goldHistory[YYYYMMDD] = last gold seen on that day.
---------------------------------------------------------------------------
local HISTORY_DAYS = 40

local function DayKey(t)
    return tonumber(date("%Y%m%d", t))
end

-- Records a character's gold for the day containing time t (default now).
function ns.RecordGold(c, gold, t)
    if type(gold) ~= "number" then return end
    t = t or time()
    c.goldHistory = type(c.goldHistory) == "table" and c.goldHistory or {}
    c.goldHistory[DayKey(t)] = gold
    local cutoff = DayKey(t - HISTORY_DAYS * 86400)
    for day in pairs(c.goldHistory) do
        if day < cutoff then c.goldHistory[day] = nil end
    end
end

-- Gold change over a period, or nil if there's no earlier snapshot to
-- compare against. days = 1: since the end of yesterday (i.e. today's
-- change). days = 7: since the end of the day a week ago.
function ns.GoldDelta(c, days)
    local h = c.goldHistory
    if type(h) ~= "table" then return nil end
    local before = DayKey(time() - (days - 1) * 86400)
    local best
    for day in pairs(h) do
        if day < before and (not best or day > best) then best = day end
    end
    if not best then return nil end
    return (c.gold or 0) - h[best]
end

-- Characters saved before gold history existed get one starting snapshot:
-- the gold they had when last seen. Gold can't change while logged out, so
-- that's their real balance at the end of that day. If that was today, it
-- goes on yesterday instead, so "Today" works right away (counting from
-- the last logout rather than midnight). Runs once per load, after Core's
-- ADDON_LOADED handler has set up ns.db and before PLAYER_LOGIN updates
-- lastSeen and gold for the current character.
local seeded = false
ns.On("ADDON_LOADED", function()
    if seeded or not ns.db then return end
    seeded = true
    local today = DayKey(time())
    local yesterday = time() - 86400
    for _, c in pairs(ns.db.chars) do
        if type(c) == "table" and type(c.gold) == "number" and type(c.lastSeen) == "number" then
            local hasEarlier = false
            if type(c.goldHistory) == "table" then
                for day in pairs(c.goldHistory) do
                    if type(day) == "number" and day < today then hasEarlier = true end
                end
            end
            if not hasEarlier then
                ns.RecordGold(c, c.gold, math.min(c.lastSeen, yesterday))
            end
        end
    end
end)

local function SaveMoney()
    local c = ns.CurrentChar()
    c.gold = GetMoney()
    c.lastSeen = time()
    ns.RecordGold(c, c.gold, c.lastSeen)
end

ns.On("PLAYER_LOGIN", SaveMoney)
ns.On("PLAYER_MONEY", SaveMoney)

local function GoldReport()
    -- Group characters by realm (one group where the "realm" is a surname).
    local surnames = ns.RealmIsSurname()
    local realms, realmNames = {}, {}
    for key, c in pairs(ns.db.chars) do
        if ns.IsVisible(key, c) then
            local realm = surnames and "All characters" or (c.realm or "?")
            if not realms[realm] then
                realms[realm] = {}
                table.insert(realmNames, realm)
            end
            table.insert(realms[realm], { key = key, c = c })
        end
    end
    table.sort(realmNames)

    local grand = 0
    local current = ns.CharKey()
    for _, realm in ipairs(realmNames) do
        local list = realms[realm]
        table.sort(list, function(a, b) return (a.c.gold or 0) > (b.c.gold or 0) end)

        local subtotal = 0
        DEFAULT_CHAT_FRAME:AddMessage("|cffffff00" .. realm .. "|r")
        for _, e in ipairs(list) do
            local c = e.c
            subtotal = subtotal + (c.gold or 0)
            local seen = (e.key == current) and "|cff00ff00online|r" or ns.TimeAgo(c.lastSeen)
            local day = ns.GoldDelta(c, 1)
            DEFAULT_CHAT_FRAME:AddMessage(string.format("  %s (%s) - %s%s  |cff888888%s|r",
                ns.ClassColored(ns.CharFullName(c, e.key), c.class),
                tostring(c.level or "?"),
                ns.FormatMoney(c.gold),
                (day and day ~= 0) and (" (" .. ns.FormatMoneyDelta(day) .. " today)") or "",
                seen))
        end
        DEFAULT_CHAT_FRAME:AddMessage((surnames and "  Total: " or "  Realm total: ") .. ns.FormatMoney(subtotal))
        grand = grand + subtotal
    end

    if #realmNames > 1 then
        ns.Print("Account total: " .. ns.FormatMoney(grand))
    end
end

ns.AddCommand("gold", "print gold on every character to chat", GoldReport)

---------------------------------------------------------------------------
-- Gold tab (main window): stat tiles on top, one row per character below.
---------------------------------------------------------------------------
local ROW_H = ns.Skin.ROW_H
local TILE_W, TILE_GAP = ns.Skin.TILE_W, ns.Skin.TILE_GAP
local panel
local drawnSig

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    ns.Skin.Font(fs)
    return fs
end

-- Hover text: a gold title line, then white lines (a table or a function
-- returning one).
local function Tip(frame, lines)
    frame:SetScript("OnEnter", function(self)
        local l = lines
        if type(l) == "function" then l = l(self) end
        if type(l) ~= "table" or not l[1] then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(l[1], 1, 0.82, 0)
        for i = 2, #l do GameTooltip:AddLine(l[i], 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- "473g 25s" for a tile: no copper once there's a gold or more.
local function ShortMoney(copper)
    copper = copper or 0
    if copper >= 1000000 then   -- 100g and up: whole gold, so it fits the tile
        return (ns.FormatMoney(copper - copper % 10000):gsub(" .*$", ""))
    end
    if copper >= 10000 then
        return (ns.FormatMoney(copper - copper % 100):gsub(" [^ ]*$", ""))
    end
    return ns.FormatMoney(copper)
end

-- Columns: id, title, width, right-aligned, header tooltip. Realm and 7 days
-- show only when they'd say something.
local COLUMNS = {
    { "name", "Character", 170, false, "Every character on this account and your other account or PC. "
        .. "Hover a row for details." },
    { "realm", "Realm", 100, false, "The realm the character is on." },
    { "lvl", "Lvl", 34, true, "Character level." },
    { "gold", "Gold", 130, true, "Gold the character had when last seen. The faint bar shows its share of the total." },
    { "day", "Today", 80, true, "Change since midnight (green = gained, red = lost)." },
    { "week", "7 days", 80, true, "Change over the last 7 days. Shows once the addon has a week of history." },
    { "seen", "Seen", 80, false, "When you last played it (on any PC). \"online\" = you're on it, or your linked account is." },
}
local PAD = 12   -- gap before the Seen column, after the right-aligned numbers

local TILES = {
    { "total", "total gold" },
    { "day", "today" },
    { "week", "7 days" },
    { "chars", "characters" },
}

local function MakeTile(i, id, label)
    local t = ns.Skin.Tile(panel, label)
    t:SetPoint("TOPLEFT", 4 + (i - 1) * (TILE_W + TILE_GAP), -2)
    t.id = id
    Tip(t, function(self) return panel.tileTips and panel.tileTips[self.id] end)
    return t
end

local function SetupRow(i)
    local row = CreateFrame("Frame", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    row:EnableMouse(true)
    row.bar = row:CreateTexture(nil, "BACKGROUND")
    row.bar:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.bar:SetVertexColor(1, 0.82, 0, 0.10)
    row.bar:SetPoint("TOPLEFT", 0, -1)
    row.bar:SetPoint("BOTTOMLEFT", 0, 1)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.cells = {}
    for c = 1, #COLUMNS do
        local fs = Text(row)
        if COLUMNS[c][4] then fs:SetJustifyH("RIGHT") end
        row.cells[c] = fs
    end
    Tip(row, function(self) return self.tip end)
    local onEnter = row:GetScript("OnEnter")
    row:SetScript("OnEnter", function(self) self.hl:Show(); onEnter(self) end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    ns.Skin.Fonts(row, 1)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)

    -- Solid dark background, so the game world doesn't show through.
    panel.bg = panel:CreateTexture(nil, "BACKGROUND")
    panel.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    panel.bg:SetVertexColor(ns.Skin.Color("window"))
    panel.bg:SetAllPoints()

    panel.tiles = {}
    for i, t in ipairs(TILES) do panel.tiles[t[1]] = MakeTile(i, t[1], t[2]) end

    panel.heads = {}
    for c, col in ipairs(COLUMNS) do
        local h = CreateFrame("Frame", nil, panel)
        h:SetSize(col[3], 14)
        h:EnableMouse(true)
        h.text = Text(h, ns.Skin.HEAD_SMALL)
        h.text:SetAllPoints()
        h.text:SetText(col[2])
        if col[4] then h.text:SetJustifyH("RIGHT") end
        Tip(h, { col[2], col[5] })
        panel.heads[c] = h
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsGoldScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -54)
    scroll:SetPoint("BOTTOMRIGHT", -26, 28)   -- room for the Total row
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}

    -- Total row, pinned under the list: a thin gold line, then the sum of
    -- the Gold, Today and 7 days columns. Placed in RefreshGoldPanel.
    local foot = CreateFrame("Frame", nil, panel)
    foot:SetPoint("BOTTOMLEFT", 4, 4)
    foot:SetPoint("BOTTOMRIGHT", -26, 4)
    foot:SetHeight(22)
    foot:EnableMouse(true)
    foot.line = foot:CreateTexture(nil, "BORDER")
    foot.line:SetTexture("Interface\\Buttons\\WHITE8x8")
    foot.line:SetVertexColor(ns.Skin.Color("popEdge"))
    foot.line:SetHeight(1)
    foot.line:SetPoint("TOPLEFT")
    foot.line:SetPoint("TOPRIGHT")
    foot.cells = {}
    for c = 1, #COLUMNS do
        local fs = Text(foot, ns.Skin.HEAD)
        if COLUMNS[c][4] then fs:SetJustifyH("RIGHT") end
        foot.cells[c] = fs
    end
    Tip(foot, function() return panel.tileTips and panel.tileTips.total end)
    panel.foot = foot

    panel.empty = Text(list)
    panel.empty:SetPoint("TOPLEFT", 4, -4)
    panel.empty:SetText("|cff888888No characters yet. Log in on each character once.|r")
    return panel
end

local function IsOnline(e, current, surnames, realm)
    if e.key == current then return true end
    local c = e.c
    -- The linked account's character: matched by first name, since that's
    -- how addon whispers name it.
    return ns.SyncOnline ~= nil and c.account ~= ns.db.accountId and type(c.name) == "string"
        and ns.SyncOnline[c.name] ~= nil and (surnames or c.realm == realm)
end

function ns.CreateGoldPanel(parent)
    if not panel then Build(parent) end
    ns.Skin.Fonts(panel, 3)
    -- Keep the tile numbers big when the theme font is applied.
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    return panel
end

function ns.RefreshGoldPanel()
    if not panel or not panel:IsShown() or not ns.db then return end
    local surnames = ns.RealmIsSurname()
    local current, realm = ns.CharKey(), ns.RealmName()

    -- Gather everything shown; the window refreshes every second, so the
    -- rows are only redrawn when this text changes.
    local list = {}
    local total, own, linked, realms, realmCount = 0, 0, 0, {}, 0
    local dayTotal, weekTotal
    for key, c in pairs(ns.db.chars) do
        if type(c) == "table" and ns.IsVisible(key, c) then
            local gold = type(c.gold) == "number" and c.gold or 0
            local day, week = ns.GoldDelta(c, 1), ns.GoldDelta(c, 7)
            total = total + gold
            if day then dayTotal = (dayTotal or 0) + day end
            if week then weekTotal = (weekTotal or 0) + week end
            if c.account == ns.db.accountId then own = own + 1 else linked = linked + 1 end
            local r = c.realm
            if type(r) == "string" and r ~= "" and not realms[r] then
                realms[r] = true
                realmCount = realmCount + 1
            end
            list[#list + 1] = { key = key, c = c, gold = gold, day = day, week = week,
                name = ns.CharFullName(c, key) }
        end
    end
    table.sort(list, function(a, b)
        if a.gold ~= b.gold then return a.gold > b.gold end
        if a.name ~= b.name then return a.name < b.name end
        return a.key < b.key
    end)

    local showRealm = not surnames and realmCount > 1
    local showWeek = weekTotal ~= nil
    local sigParts = { math.floor(panel:GetWidth() + 0.5), tostring(showRealm), tostring(showWeek),
        total, tostring(dayTotal), tostring(weekTotal), own, linked }
    for _, e in ipairs(list) do
        e.online = IsOnline(e, current, surnames, realm)
        local seenAt = type(e.c.lastSeen) == "number" and e.c.lastSeen > 0 and e.c.lastSeen or nil
        e.seen = e.online and "|cff00ff00online|r" or ns.TimeAgo(seenAt)
        sigParts[#sigParts + 1] = table.concat({ e.key, e.name, tostring(e.c.level), e.gold,
            tostring(e.day), tostring(e.week), e.seen, tostring(e.c.class) }, "~")
    end
    local sig = table.concat(sigParts, "|")
    if sig == drawnSig then return end
    drawnSig = sig

    -- Tiles.
    local tiles = panel.tiles
    tiles.total.num:SetText(ShortMoney(total))
    tiles.day.num:SetText(ns.FormatMoneyDelta(dayTotal))
    tiles.week.num:SetText(ns.FormatMoneyDelta(weekTotal))
    tiles.week:SetShown(showWeek)
    tiles.chars:ClearAllPoints()
    tiles.chars:SetPoint("TOPLEFT", 4 + (showWeek and 3 or 2) * (TILE_W + TILE_GAP), -2)
    tiles.chars.num:SetText(tostring(#list))
    local charTip = { "Characters", own .. " on this account." }
    if linked > 0 then charTip[#charTip + 1] = linked .. " from your other account or PC (updated when the accounts sync)." end
    charTip[#charTip + 1] = "Hidden characters aren't counted (Settings > Characters)."
    panel.tileTips = {
        total = { "Total gold", ns.FormatMoney(total), "All characters shown below, from every account and PC." },
        day = dayTotal and { "Today", "Gold gained or lost since midnight, all characters together." }
            or { "Today", "Shows once a character has gold history from before today." },
        week = { "Last 7 days", "Gold gained or lost over the last 7 days, all characters together." },
        chars = charTip,
    }

    -- Columns that show, and where.
    local active, widths, x = {}, {}, 6
    for c, col in ipairs(COLUMNS) do
        local id = col[1]
        local shown = (id ~= "realm" or showRealm) and (id ~= "week" or showWeek)
        local w = col[3]
        if showRealm and (id == "name" or id == "gold") then w = w - 20 end
        if showRealm and id == "realm" then w = 70 end
        widths[c] = w
        local h = panel.heads[c]
        if shown then
            if id == "seen" then x = x + PAD end
            active[c] = x
            h:ClearAllPoints()
            h:SetPoint("TOPLEFT", x, -38)
            h:SetWidth(widths[c])
            h:Show()
            x = x + widths[c]
        else
            h:Hide()
        end
    end

    -- Total row: same columns as the rows (which sit 4px further in,
    -- inside the scroll frame, so the footer, at 4px, uses cx - 4 too).
    local foot = panel.foot
    local footTexts = {
        name = string.format("Total  |cff999999(%d character%s)|r", #list, #list == 1 and "" or "s"),
        gold = ns.FormatMoney(total),
        day = ns.FormatMoneyDelta(dayTotal),
        week = ns.FormatMoneyDelta(weekTotal),
    }
    for ci, fs in ipairs(foot.cells) do
        local col = COLUMNS[ci]
        local cx, txt = active[ci], footTexts[col[1]]
        if cx and txt then
            fs:ClearAllPoints()
            fs:SetPoint("LEFT", foot, "LEFT", cx - 4, -1)
            fs:SetWidth(widths[ci] - (col[4] and 0 or 4) + (col[1] == "name" and 40 or 0))
            fs:SetText(txt)
            fs:Show()
        else
            fs:Hide()
        end
    end
    foot:SetShown(#list > 0)

    -- Rows.
    local rows = panel.rows
    local barMax = math.max(60, (active[4] or 0) + widths[4] - 6)
    for i, e in ipairs(list) do
        local row = rows[i] or SetupRow(i)
        rows[i] = row
        local c = e.c
        local texts = {
            name = ns.ClassColored(e.name, c.class),
            realm = type(c.realm) == "string" and c.realm or "?",
            lvl = tostring(c.level or "?"),
            gold = ns.FormatMoney(e.gold),
            day = ns.FormatMoneyDelta(e.day),
            week = ns.FormatMoneyDelta(e.week),
            seen = e.seen,
        }
        for ci, fs in ipairs(row.cells) do
            local col = COLUMNS[ci]
            local cx = active[ci]
            if cx then
                fs:ClearAllPoints()
                -- The list sits 4px in from the headers' edge.
                fs:SetPoint("LEFT", row, "LEFT", cx - 4, 0)
                fs:SetWidth(widths[ci] - (col[4] and 0 or 4))
                fs:SetText(texts[col[1]])
                fs:Show()
            else
                fs:Hide()
            end
        end
        local share = total > 0 and e.gold / total or 0
        if share > 0 then
            row.bar:SetWidth(math.max(1, barMax * share))
            row.bar:Show()
        else
            row.bar:Hide()
        end
        local tip = { ns.ClassColored(e.name, c.class),
            "Level " .. tostring(c.level or "?") .. ", " .. (c.account == ns.db.accountId
                and "this account" or "another account or PC"),
            "Gold: " .. ns.FormatMoney(e.gold) .. string.format("  (%d%% of the total)", math.floor(share * 100 + 0.5)),
            "Today: " .. ns.FormatMoneyDelta(e.day) .. "    7 days: " .. ns.FormatMoneyDelta(e.week),
        }
        if e.online then
            tip[#tip + 1] = "Online now"
        elseif type(c.lastSeen) == "number" and c.lastSeen > 0 then
            tip[#tip + 1] = "Last seen " .. date("%a %b %d, %H:%M", c.lastSeen)
        end
        row.tip = tip
        row:Show()
    end
    for i = #list + 1, #rows do rows[i]:Hide() end
    panel.empty:SetShown(#list == 0)
    panel.list:SetWidth(math.max(1, panel.scroll:GetWidth()))
    panel.list:SetHeight(math.max(1, #list * ROW_H))
end
