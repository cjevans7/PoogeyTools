-- PoogeyTools: UI
-- Main window with Gold & Rep / Cooldowns / Trade / Demand / Sales / Group / Bank / Guide tabs.
-- Opened with /poogey.

local _, ns = ...

local ROW_H = ns.Skin.ROW_H
local frame, scroll, content
local area                     -- dark backdrop + stat tiles behind the table tabs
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
            -- On the backdrop frame, so the dark background doesn't cover them.
            fs = area:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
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

-- The table tabs' stat tiles: { { number, label, tooltip lines }, ... }.
-- Tiles past the list are hidden.
local function SetTiles(list)
    for i, t in ipairs(area.tiles) do
        local v = list[i]
        t:SetShown(v ~= nil)
        if v then
            t.num:SetText(v[1])
            t.label:SetText(v[2])
            t.tip = v[3]
        end
    end
end

---------------------------------------------------------------------------
-- Tab contents
---------------------------------------------------------------------------
local function CharLabel(e)
    return ns.ClassColored(ns.CharFullName(e.c, e.key), e.c.class)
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

    local rows, exalted, nFactions = {}, 0, 0
    for _, g in ipairs(groupNames) do
        table.insert(rows, { "|cff66bbff" .. g .. "|r", span = true })
        local list = groups[g]
        table.sort(list, function(a, b)
            if info[a].order ~= info[b].order then return info[a].order < info[b].order end
            return a < b
        end)
        for _, faction in ipairs(list) do
            nFactions = nFactions + 1
            table.insert(rows, { "   |cffffd100" .. faction .. "|r", span = true })
            for _, e in ipairs(chars) do
                local rep = e.c.reps and e.c.reps[faction]
                if rep then
                    if rep.standing == 8 then exalted = exalted + 1 end
                    table.insert(rows, { "      " .. CharLabel(e), ns.StandingText(rep) })
                end
            end
        end
    end
    SetTiles({
        { #chars, "characters", { "Characters", "Every character on this account and your linked account." } },
        { nFactions, "factions", { "Factions", "Every faction any of your characters has met." } },
        { exalted, "exalted", { "Exalted", "Character and faction pairs at Exalted." } },
    })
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

    local rows, exalted = {}, 0
    local chars = ns.SortedChars()
    for _, faction in ipairs(factions) do
        table.insert(rows, { "|cffffd100" .. faction .. "|r", span = true })
        for _, e in ipairs(chars) do
            local rep = e.c.reps and e.c.reps[faction]
            local text
            if rep then
                if rep.standing == 8 then exalted = exalted + 1 end
                text = ns.StandingText(rep)
            elseif not e.c.repsScanned then
                text = "|cff888888no data yet|r"
            else
                text = "|cff888888not met|r"
            end
            table.insert(rows, { "   " .. CharLabel(e), text })
        end
    end
    SetTiles({
        { #chars, "characters", { "Characters", "Every character on this account and your linked account." } },
        { #factions, "watched", { "Watched factions", "Add more with /poogey watch <faction>, or tick All factions." } },
        { exalted, "exalted", { "Exalted", "Character and faction pairs at Exalted, among the watched factions." } },
    })
    Render({ { "Character", 180 }, { "Standing", 280 } }, rows,
        "None of your characters have met a watched faction yet. Add more with /poogey watch <faction>.")
end

local function BuildCooldowns()
    local now = time()
    local rows = {}
    local ready, nextAt, crafters = 0, nil, 0
    for _, e in ipairs(ns.SortedChars()) do
        local list = {}
        for _, cd in pairs(e.c.cooldowns or {}) do
            if type(cd) == "table" and type(cd.readyAt) == "number" and type(cd.name) == "string" then
                table.insert(list, cd)
                if cd.readyAt <= now then
                    ready = ready + 1
                elseif not nextAt or cd.readyAt < nextAt then
                    nextAt = cd.readyAt
                end
            end
        end
        if #list > 0 then crafters = crafters + 1 end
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
    SetTiles({
        { ready, "ready now", { "Ready now", "Cooldowns you can use right now, on every character." } },
        { nextAt and ns.FormatRemaining(nextAt - now) or "-", "next ready",
            { "Next ready", "Time until the next cooldown that's still running comes up." } },
        { crafters, "crafters", { "Crafters", "Characters with a tracked cooldown." } },
    })
    Render({ { "Character", 150 }, { "Cooldown", 200 }, { "Ready in", 110 } }, rows,
        "No cooldowns yet. Open a profession window on each crafter once.")
end

-- Table tabs are drawn by a builder into the shared scroll area. Panel tabs
-- (the Trade tab, see Trade.lua) bring their own frame instead.
local builders = { rep = BuildRep, cd = BuildCooldowns }
local panelTabs = {
    gold = { create = function(parent) return ns.CreateGoldPanel(parent) end,
             refresh = function() ns.RefreshGoldPanel() end },
    trade = { create = function(parent) return ns.CreateTradePanel(parent) end,
              refresh = function() ns.RefreshTradePanel() end },
    demand = { create = function(parent) return ns.CreateDemandPanel(parent) end,
               refresh = function() ns.RefreshDemandPanel() end },
    sales = { create = function(parent) return ns.CreateSalesPanel(parent) end,
              refresh = function() ns.RefreshSalesPanel() end },
    group = { create = function(parent) return ns.CreateGroupPanel(parent) end,
              refresh = function() ns.RefreshGroupPanel() end },
    bank = { create = function(parent) return ns.CreateBankPanel(parent) end,
             refresh = function() ns.RefreshBankPanel() end },
    guide = { create = function(parent) return ns.CreateGuidePanel(parent) end,
              refresh = function() ns.RefreshGuidePanel() end },
}
local panels = {}

local function TabLabel(key, label)
    if key == "trade" and ns.TradeBadge then
        local n = ns.TradeBadge()
        if n > 0 then return label .. " |cff00ff00(" .. n .. ")|r" end
    end
    -- Green while any cooldown is ready (Notify.lua); no count, so the
    -- button keeps its width.
    if key == "cd" and ns.AnyCooldownReady and ns.AnyCooldownReady() then
        return "|cff00ff00" .. label .. "|r"
    end
    return label
end

-- Optional third field: button width (default 84). Short labels get
-- narrower buttons so the tabs still clear the Rep view's "All factions"
-- box at minimum width (the box starts at ~574). Trade stays wide enough
-- for its "(12)" badge. Gold and Reputation share one tab: a Gold / Rep
-- switch inside it picks the view (ns.db.settings.goldView).
-- With Bank the row ends at ~542, so there's no room left for another
-- tab: the next one needs a switch inside an existing tab, or a wider window.
local TAB_LIST = { { "gold", "Gold & Rep", 78 }, { "cd", "Cooldowns", 76 },
    { "trade", "Trade", 80 }, { "demand", "Demand", 62 }, { "sales", "Sales", 54 }, { "group", "Group", 54 },
    { "bank", "Bank", 48 }, { "guide", "Guide", 50 } }
local TAB_GAP = 4

-- What's drawn: the active tab, except the Gold & Rep tab draws "rep"
-- when its switch is on Rep.
local function CurrentView()
    if activeTab == "gold" and ns.db.settings.goldView == "rep" then return "rep" end
    return activeTab
end

function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    for _, t in ipairs(TAB_LIST) do
        local btn = tabButtons[t[1]]
        btn:SetText(TabLabel(t[1], t[2]))
        ns.Skin.SetSelected(btn, t[1] == activeTab)
    end
    local view = CurrentView()
    frame.viewGold:SetShown(activeTab == "gold")
    frame.viewRep:SetShown(activeTab == "gold")
    ns.Skin.SetSelected(frame.viewGold, view == "gold")
    ns.Skin.SetSelected(frame.viewRep, view == "rep")
    if view == "rep" then frame.showAll:Show() else frame.showAll:Hide() end
    frame.showAll:SetChecked(ns.db.settings.repShowAll == true)
    -- On the Trade tab (docked) the title carries the working timer.
    if frame.TitleText then
        local t = activeTab == "trade" and not ns.db.settings.tradePopped and ns.TradeTitle and ns.TradeTitle()
        frame.TitleText:SetText(t and (ns.TITLE .. "   " .. t) or ns.TITLE)
    end
    frame.updateBanner:SetShown(ns.UpdateAvailable and ns.UpdateAvailable() or false)

    local pt = panelTabs[view]
    for key, p in pairs(panels) do
        if key ~= view then p:Hide() end
    end
    area:SetShown(not pt)
    if pt then
        scroll:Hide()
        for _, fs in ipairs(headerCells) do fs:Hide() end
        if not panels[view] then
            panels[view] = pt.create(frame)
            panels[view]:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -56)
            panels[view]:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 18)
        end
        panels[view]:Show()
        pt.refresh()
    else
        scroll:Show()
        builders[view]()
    end
end

-- Open the window on a given tab (used by the floating trade window and
-- the Guide). "rep" and "gold" open the Gold & Rep tab on that view.
function ns.ShowTab(key)
    if not frame then ns.ToggleUI() end
    if key == "rep" or key == "gold" then
        ns.db.settings.goldView = key
        key = "gold"
    end
    activeTab = key
    ns.db.settings.lastTab = key
    if frame:IsShown() then ns.RefreshUI() else frame:Show() end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateWindow()
    frame = CreateFrame("Frame", "PoogeyToolsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(680, 420)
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

    -- "Update available" in the title bar's left corner, shown only when a
    -- newer Poogey Tools has been seen (Update.lua). Click: how to update.
    local upd = CreateFrame("Button", nil, frame)
    upd:SetPoint("TOPLEFT", frame, "TOPLEFT", 8, -4)
    upd:SetHeight(16)
    upd.text = upd:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    upd.text:SetPoint("LEFT")
    upd.text:SetText("|cffffd100Update!|r")
    upd:SetScript("OnClick", function()
        SlashCmdList.POOGEYTOOLS("update")
    end)
    upd:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
        GameTooltip:SetText("Update available")
        GameTooltip:AddLine("A newer Poogey Tools is running on your other account or on another player's game.", 1, 1, 1, true)
        GameTooltip:AddLine("Click to print the version and how to update in chat (Update-PoogeyTools.bat in the addon folder, then /reload).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    upd:SetScript("OnLeave", function() GameTooltip:Hide() end)
    upd:Hide()
    ns.Skin.Font(upd.text)
    upd:SetWidth(upd.text:GetStringWidth() + 4)
    frame.updateBanner = upd

    -- Close with Escape.
    table.insert(UISpecialFrames, "PoogeyToolsFrame")

    -- Tabs
    local tabX = 12
    for _, t in ipairs(TAB_LIST) do
        local btn = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        btn:SetSize(t[3] or 84, 22)
        btn:SetPoint("TOPLEFT", frame, "TOPLEFT", tabX, -30)
        tabX = tabX + (t[3] or 84) + TAB_GAP
        btn:SetText(t[2])
        btn:SetScript("OnClick", function()
            activeTab = t[1]
            ns.db.settings.lastTab = activeTab
            ns.RefreshUI()
        end)
        tabButtons[t[1]] = btn
    end

    -- Gold / Rep switch for the Gold & Rep tab, at the right end of the
    -- tile row. Above the tab panels, which are created later at the
    -- same level with a solid background.
    local function ViewButton(key, label, x, tip)
        local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
        b:SetSize(44, 20)
        b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", x, -62)
        b:SetFrameLevel(frame:GetFrameLevel() + 10)
        b:SetText(label)
        b:SetScript("OnClick", function()
            ns.db.settings.goldView = key
            ns.RefreshUI()
        end)
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(label, 1, 0.82, 0)
            GameTooltip:AddLine(tip, 1, 1, 1, true)
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        return b
    end
    frame.viewGold = ViewButton("gold", "Gold", -64,
        "Show every character's gold, with the total across both accounts.")
    frame.viewRep = ViewButton("rep", "Rep", -16,
        "Show every character's reputation with the watched factions.")

    -- "Show all" toggle, only visible on the Rep view.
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

    -- Table tabs (Rep view, Cooldowns): the same dark backdrop and stat
    -- tiles as the other tabs, with the table below.
    area = CreateFrame("Frame", nil, frame)
    area:SetPoint("TOPLEFT", frame, "TOPLEFT", 12, -56)
    area:SetPoint("BOTTOMRIGHT", frame, "BOTTOMRIGHT", -10, 18)
    ns.Skin.DarkBg(area)
    area.tiles = {}
    for i = 1, 3 do
        local t = ns.Skin.Tile(area, "")
        t:SetPoint("TOPLEFT", 4 + (i - 1) * (ns.Skin.TILE_W + ns.Skin.TILE_GAP), -2)
        t:SetScript("OnEnter", function(self)
            local l = self.tip
            if type(l) ~= "table" then return end
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(l[1], 1, 0.82, 0)
            for n = 2, #l do GameTooltip:AddLine(l[n], 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        t:SetScript("OnLeave", function() GameTooltip:Hide() end)
        area.tiles[i] = t
    end

    -- Scrollable body for the table tabs
    scroll = CreateFrame("ScrollFrame", "PoogeyToolsScroll", frame, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", frame, "TOPLEFT", 16, -110)
    scroll:SetFrameLevel(area:GetFrameLevel() + 2)   -- above the dark backdrop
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
    ns.Skin.Button(frame.viewGold)
    ns.Skin.Button(frame.viewRep)
    ns.Skin.Check(showAll)
    ns.Skin.Scroll(scroll)
    ns.Skin.Fonts(frame, 1)

    -- Drag the bottom-right corner to resize; size and position are saved.
    ns.Skin.MakeResizable(frame, 680, 300, "windowSize", function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.window = { point, relPoint, x, y }
    end)

    activeTab = ns.db.settings.lastTab or "gold"
    if activeTab == "gph" then activeTab = "trade" end   -- old Gold/Hour tab
    if activeTab == "rep" then                            -- old Reputation tab
        activeTab = "gold"
        ns.db.settings.goldView = "rep"
        ns.db.settings.lastTab = "gold"
    end
    if not builders[activeTab] and not panelTabs[activeTab] then activeTab = "gold" end
    frame:Hide()
end

function ns.ToggleUI()
    if not frame then CreateWindow() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

ns.AddCommand("show", "open or close the Poogey Tools window (default)", ns.ToggleUI, true)

