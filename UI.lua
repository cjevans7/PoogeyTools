-- PoogeyTools: UI
-- Main window with Gold / Reputation / Cooldowns / Trade / Demand tabs.
-- Opened with /poogey.

local _, ns = ...

local ROW_H = 16
local frame, scroll, content
local headerCells, rowCells = {}, {}
local activeTab = "gold"
local tabButtons = {}

---------------------------------------------------------------------------
-- Simple table renderer
-- columns: { { title, width }, ... }
-- rows:    { { cell1, cell2, ... }, ... }; a row with .span = true draws
--          only its first cell, across the full width (a group heading).
---------------------------------------------------------------------------
local function GetCell(r, c)
    rowCells[r] = rowCells[r] or {}
    local fs = rowCells[r][c]
    if not fs then
        fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        ns.Skin.Font(fs)
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        rowCells[r][c] = fs
    end
    return fs
end

local function Render(columns, rows, emptyText)
    -- Headers
    local x = 0
    for c, col in ipairs(columns) do
        local fs = headerCells[c]
        if not fs then
            fs = frame:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
            ns.Skin.Font(fs)
            fs:SetJustifyH("LEFT")
            headerCells[c] = fs
        end
        fs:ClearAllPoints()
        fs:SetPoint("TOPLEFT", scroll, "TOPLEFT", x, 16)
        fs:SetWidth(col[2])
        fs:SetText(col[1])
        fs:Show()
        x = x + col[2]
    end
    for c = #columns + 1, #headerCells do headerCells[c]:Hide() end
    local fullWidth = x

    if #rows == 0 and emptyText then
        rows = { { emptyText, span = true } }
    end

    -- Body
    for r, row in ipairs(rows) do
        local cx = 0
        for c, col in ipairs(columns) do
            local fs = GetCell(r, c)
            if row.span and c > 1 then
                fs:Hide()
            else
                fs:ClearAllPoints()
                fs:SetPoint("TOPLEFT", content, "TOPLEFT", cx, -(r - 1) * ROW_H)
                fs:SetWidth(row.span and fullWidth or col[2])
                fs:SetText(row[c] or "")
                fs:Show()
            end
            cx = cx + col[2]
        end
        for c = #columns + 1, #(rowCells[r]) do rowCells[r][c]:Hide() end
    end
    -- Hide leftover rows from a longer previous render.
    for r = #rows + 1, #rowCells do
        for _, fs in ipairs(rowCells[r]) do fs:Hide() end
    end

    content:SetHeight(math.max(#rows * ROW_H, 1))
end

---------------------------------------------------------------------------
-- Tab contents
---------------------------------------------------------------------------
local function CharLabel(e)
    return ns.ClassColored(e.c.name or e.key, e.c.class)
end

local function BuildGold()
    local list = ns.SortedChars()
    table.sort(list, function(a, b) return (a.c.gold or 0) > (b.c.gold or 0) end)
    local rows, total = {}, 0
    local dayTotal, weekTotal   -- stay nil until some character has history
    local current = ns.CharKey()
    local realm = ns.RealmName()
    for _, e in ipairs(list) do
        total = total + (e.c.gold or 0)
        local day, week = ns.GoldDelta(e.c, 1), ns.GoldDelta(e.c, 7)
        if day then dayTotal = (dayTotal or 0) + day end
        if week then weekTotal = (weekTotal or 0) + week end
        -- Online: this character, or the one your linked account is playing.
        local isOnline = e.key == current
            or (ns.SyncOnline and e.c.realm == realm and ns.SyncOnline[e.c.name])
        table.insert(rows, {
            CharLabel(e),
            tostring(e.c.level or "?"),
            e.c.realm or "?",
            ns.FormatMoney(e.c.gold),
            ns.FormatMoneyDelta(day),
            ns.FormatMoneyDelta(week),
            isOnline and "|cff00ff00online|r" or ns.TimeAgo(e.c.lastSeen),
        })
    end
    table.insert(rows, { "", "", "", "", "", "", "" })
    table.insert(rows, { "|cffffd100Total|r", "", "", ns.FormatMoney(total),
        ns.FormatMoneyDelta(dayTotal), ns.FormatMoneyDelta(weekTotal), "" })
    Render({ { "Character", 130 }, { "Lvl", 30 }, { "Realm", 95 }, { "Gold", 115 },
        { "Today", 75 }, { "7 days", 80 }, { "Seen", 60 } }, rows)
end

-- "Show all factions" mode: every faction any character has met, grouped by
-- reputation-screen section and in the same order. To keep it readable,
-- each faction lists only the characters that have met it.
local function BuildRepAll()
    local info = {}   -- faction -> { group, order }
    local chars = ns.SortedChars()
    for _, e in ipairs(chars) do
        for name, rep in pairs(e.c.reps or {}) do
            local f = info[name]
            if not f then
                f = { group = rep.group or "Other", order = rep.order or 9999 }
                info[name] = f
            elseif rep.order and rep.order < f.order then
                f.order = rep.order
                f.group = rep.group or f.group
            end
        end
    end

    -- Sections ordered by their first faction; factions by position.
    local groups, groupOrder = {}, {}
    for name, f in pairs(info) do
        if not groups[f.group] then
            groups[f.group] = {}
            groupOrder[f.group] = f.order
        end
        table.insert(groups[f.group], name)
        groupOrder[f.group] = math.min(groupOrder[f.group], f.order)
    end
    local groupNames = {}
    for g in pairs(groups) do table.insert(groupNames, g) end
    table.sort(groupNames, function(a, b)
        if groupOrder[a] ~= groupOrder[b] then return groupOrder[a] < groupOrder[b] end
        return a < b
    end)

    local rows = {}
    for _, g in ipairs(groupNames) do
        table.insert(rows, { "|cff66bbff" .. g .. "|r", span = true })
        local list = groups[g]
        table.sort(list, function(a, b)
            if info[a].order ~= info[b].order then return info[a].order < info[b].order end
            return a < b
        end)
        for _, faction in ipairs(list) do
            table.insert(rows, { "   |cffffd100" .. faction .. "|r", span = true })
            for _, e in ipairs(chars) do
                local rep = e.c.reps and e.c.reps[faction]
                if rep then
                    table.insert(rows, { "      " .. CharLabel(e), ns.StandingText(rep) })
                end
            end
        end
    end
    Render({ { "Character", 180 }, { "Standing", 280 } }, rows,
        "No reputation data yet. Log in each character once (or type /poogey rescan).")
end

local function BuildRep()
    if ns.db.settings.repShowAll then return BuildRepAll() end
    local factions = {}
    for name in pairs(ns.WatchedFactions()) do
        -- Skip factions nobody has met (e.g. the other side's battleground rep).
        if ns.AnyoneMetFaction(name) then table.insert(factions, name) end
    end
    table.sort(factions)

    local rows = {}
    for _, faction in ipairs(factions) do
        table.insert(rows, { "|cffffd100" .. faction .. "|r", span = true })
        for _, e in ipairs(ns.SortedChars()) do
            local rep = e.c.reps and e.c.reps[faction]
            local text
            if rep then
                text = ns.StandingText(rep)
            elseif not e.c.repsScanned then
                text = "|cff888888no data yet|r"
            else
                text = "|cff888888not met|r"
            end
            table.insert(rows, { "   " .. CharLabel(e), text })
        end
    end
    Render({ { "Character", 180 }, { "Standing", 280 } }, rows,
        "None of your characters have met a watched faction yet. Add more with /poogey watch <faction>.")
end

local function BuildCooldowns()
    local now = time()
    local rows = {}
    for _, e in ipairs(ns.SortedChars()) do
        local list = {}
        for _, cd in pairs(e.c.cooldowns or {}) do table.insert(list, cd) end
        table.sort(list, function(a, b)
            if a.readyAt ~= b.readyAt then return a.readyAt < b.readyAt end
            return a.name < b.name
        end)
        local first = true
        for _, cd in ipairs(list) do
            table.insert(rows, {
                first and CharLabel(e) or "",
                cd.name,
                ns.FormatRemaining(cd.readyAt - now),
            })
            first = false
        end
    end
    Render({ { "Character", 150 }, { "Cooldown", 200 }, { "Ready in", 110 } }, rows,
        "No cooldowns yet. Open a profession window on each crafter once.")
end

-- Table tabs are drawn by a builder into the shared scroll area. Panel tabs
-- (the Trade tab, see Trade.lua) bring their own frame instead.
local builders = { gold = BuildGold, rep = BuildRep, cd = BuildCooldowns }
local panelTabs = {
    trade = { create = function(parent) return ns.CreateTradePanel(parent) end,
              refresh = function() ns.RefreshTradePanel() end },
    demand = { create = function(parent) return ns.CreateDemandPanel(parent) end,
               refresh = function() ns.RefreshDemandPanel() end },
}
local panels = {}

local function TabLabel(key, label)
    if key == "trade" and ns.TradeBadge then
        local n = ns.TradeBadge()
        if n > 0 then return label .. " |cff00ff00(" .. n .. ")|r" end
    end
    return label
end

local TAB_LIST = { { "gold", "Gold" }, { "rep", "Reputation" }, { "cd", "Cooldowns" }, { "trade", "Trade" },
    { "demand", "Demand" } }

function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    for _, t in ipairs(TAB_LIST) do
        local btn = tabButtons[t[1]]
        btn:SetText(TabLabel(t[1], t[2]))
        ns.Skin.SetSelected(btn, t[1] == activeTab)
    end
    if activeTab == "rep" then frame.showAll:Show() else frame.showAll:Hide() end
    frame.showAll:SetChecked(ns.db.settings.repShowAll == true)

    local pt = panelTabs[activeTab]
    for key, p in pairs(panels) do
        if key ~= activeTab then p:Hide() end
    end
    if pt then
        scroll:Hide()
        for _, fs in ipairs(headerCells) do fs:Hide() end
        if not panels[activeTab] then
            panels[activeTab] = pt.create(frame)
            panels[activeTab]:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -56)
            panels[activeTab]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 18)
        end
        panels[activeTab]:Show()
        pt.refresh()
    else
        scroll:Show()
        builders[activeTab]()
    end
end

-- Open the window on a given tab (used by the floating trade window).
function ns.ShowTab(key)
    if not frame then ns.ToggleUI() end
    activeTab = key
    ns.db.settings.lastTab = key
    if frame:IsShown() then ns.RefreshUI() else frame:Show() end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateWindow()
    frame = CreateFrame("Frame", "PoogeyToolsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(640, 420)
    frame:SetFrameStrata("DIALOG")
    frame:SetClampedToScreen(true)
    frame:SetMovable(true)
    frame:EnableMouse(true)
    frame:RegisterForDrag("LeftButton")
    frame:SetScript("OnDragStart", frame.StartMoving)
    frame:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.window = { point, relPoint, x, y }
    end)

    local pos = ns.db.settings.window
    if pos then
        frame:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4])
    else
        frame:SetPoint("CENTER")
    end

    if frame.TitleText then
        frame.TitleText:SetText(ns.TITLE)
    end

    -- Close with Escape.
    table.insert(UISpecialFrames, "PoogeyToolsFrame")

    -- Tabs
    for i, t in ipairs(TAB_LIST) do
        local btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        btn:SetSize(84, 22)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", 12 + (i - 1) * 88, -30)
        btn:SetText(t[2])
        btn:SetScript("OnClick", function()
            activeTab = t[1]
            ns.db.settings.lastTab = activeTab
            ns.RefreshUI()
        end)
        tabButtons[t[1]] = btn
    end

    -- "Show all" toggle, only visible on the Reputation tab.
    local showAll = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    showAll:SetSize(22, 22)
    -- Anchored to the right so it clears the tabs at the smallest width.
    showAll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -84, -30)
    local showAllText = showAll:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    showAllText:SetPoint("LEFT", showAll, "RIGHT", 2, 0)
    showAllText:SetText("All factions")
    showAll:SetScript("OnClick", function(self)
        ns.db.settings.repShowAll = self:GetChecked() and true or false
        ns.RefreshUI()
        if ns.RefreshOptions then ns.RefreshOptions() end
    end)
    frame.showAll = showAll

    -- Scrollable body for the table tabs
    scroll = CreateFrame("ScrollFrame", "PoogeyToolsScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -80)
    scroll:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -34, 22)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(470, 1)
    scroll:SetScrollChild(content)

    -- Refresh once a second while open, so countdowns tick and new data shows.
    local elapsed = 0
    frame:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 1 then
            elapsed = 0
            ns.RefreshUI()
        end
    end)
    frame:SetScript("OnShow", ns.RefreshUI)

    -- atrocityEssentials look, when it's installed (see Skin.lua).
    ns.Skin.Frame(frame)
    for _, btn in pairs(tabButtons) do ns.Skin.Button(btn) end
    ns.Skin.Check(showAll)
    ns.Skin.Scroll(scroll)
    ns.Skin.Fonts(frame, 1)

    -- Drag the bottom-right corner to resize; size and position are saved.
    ns.Skin.MakeResizable(frame, 560, 300, "windowSize", function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.window = { point, relPoint, x, y }
    end)

    activeTab = ns.db.settings.lastTab or "gold"
    if activeTab == "gph" then activeTab = "trade" end   -- old Gold/Hour tab
    if not builders[activeTab] and not panelTabs[activeTab] then activeTab = "gold" end
    frame:Hide()
end

function ns.ToggleUI()
    if not frame then CreateWindow() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

ns.AddCommand("show", "open or close the Poogey Tools window (default)", ns.ToggleUI, true)

