-- PoogeyTools: UI
-- Main window with Characters, Sales, Raid, Guide and Settings tabs.
-- Opened with /poogey.

local _, ns = ...

local ROW_H = ns.Skin.ROW_H
local frame, scroll, content
local area                     -- dark backdrop + stat tiles behind the table tabs
local headerCells, rowCells = {}, {}
local activeTab = "chars"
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
            fs = area:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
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
            table.insert(rows, { "   " .. faction, span = true })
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
        table.insert(rows, { faction, span = true })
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
        { #factions, "watched", { "Watched factions", "Choose them in Settings > Characters, or tick All factions." } },
        { exalted, "exalted", { "Exalted", "Character and faction pairs at Exalted, among the watched factions." } },
    })
    Render({ { "Character", 180 }, { "Standing", 280 } }, rows,
        "None of your characters have met a watched faction yet. Add more in Settings > Characters.")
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
    -- What each character is saved to (Cooldowns.lua).
    local locks, others = {}, false
    for _, e in ipairs(ns.SortedChars()) do
        if e.c.account ~= ns.db.accountId then others = true end
        for i, l in ipairs(ns.Lockouts(e.c)) do
            locks[#locks + 1] = {
                i == 1 and CharLabel(e) or "",
                l.title .. (l.bosses and ("  " .. l.bosses) or ""),
                ns.FormatRemaining(l.left),
            }
        end
    end
    if #locks > 0 then
        if #rows == 0 then
            rows[1] = { "No cooldowns yet. Open a profession window on each crafter once.", span = true }
        end
        rows[#rows + 1] = { "", span = true }
        rows[#rows + 1] = { "|cff66bbffRaid lockouts|r  (bosses killed, and when it resets)", span = true }
        for _, r in ipairs(locks) do rows[#rows + 1] = r end
        if others then
            rows[#rows + 1] = { "|cff888888Characters on your other account aren't listed here: log in there to see theirs.|r", span = true }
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
-- (Gold, Sales, Settings...) bring their own frame instead.
local builders = { rep = BuildRep, cd = BuildCooldowns }

-- Stands in for a new view: a new file only loads when the game starts, not
-- on /reload.
local function NeedsRestart(parent, what)
    local f = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(f)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    fs:SetPoint("CENTER")
    fs:SetText(what .. " is new: close the game and start it again once to load it.")
    ns.Skin.Font(fs)
    return f
end

local panelTabs = {
    gold = { create = function(parent) return ns.CreateGoldPanel(parent) end,
             refresh = function() ns.RefreshGoldPanel() end },
    settings = { create = function(parent) return ns.CreateSettingsPanel(parent) end,
                 refresh = function() ns.RefreshSettingsPanel() end },
    sales = { create = function(parent) return ns.CreateSalesPanel(parent) end,
              refresh = function() ns.RefreshSalesPanel() end },
    group = { create = function(parent) return ns.CreateGroupPanel(parent) end,
              refresh = function() ns.RefreshGroupPanel() end },
    bank = { create = function(parent) return ns.CreateBankPanel(parent) end,
             refresh = function() ns.RefreshBankPanel() end },
    consumables = { create = function(parent) return ns.CreateConsumablesPanel(parent) end,
                    refresh = function() ns.RefreshConsumablesPanel() end },
    raidlogs = { create = function(parent)
                     if ns.CreateRaidLogsPanel then return ns.CreateRaidLogsPanel(parent) end
                     return NeedsRestart(parent, "Raid logs")
                 end,
                 refresh = function() if ns.RefreshRaidLogsPanel then ns.RefreshRaidLogsPanel() end end },
    recipes = { create = function(parent) return ns.CreateRecipeBookPanel(parent) end,
                refresh = function() ns.RefreshRecipeBookPanel() end },
    level = { create = function(parent)
                  if ns.CreateLevelingPanel then return ns.CreateLevelingPanel(parent) end
                  return NeedsRestart(parent, "Leveling")
              end,
              refresh = function() if ns.RefreshLevelingPanel then ns.RefreshLevelingPanel() end end },
    guide = { create = function(parent) return ns.CreateGuidePanel(parent) end,
              refresh = function() ns.RefreshGuidePanel() end },
}
local panels = {}

-- A tab's (or view button's) label, with its badge.
local function TabLabel(key, label)
    -- Green while any cooldown is ready (Notify.lua); no count, so the
    -- button keeps its width.
    if (key == "chars" or key == "cd") and ns.AnyCooldownReady and ns.AnyCooldownReady() then
        return "|cff00ff00" .. label .. "|r"
    end
    -- The same while a consumable is at a good price (Consumables.lua). Only
    -- the view button, not the whole Raid tab: a cheap flask isn't raid news.
    if key == "consumables" and ns.AnyConsumableDeal and ns.AnyConsumableDeal() then
        return "|cff00ff00" .. label .. "|r"
    end
    return label
end

-- The tabs, left to right: { key, label, button width }. A tab with
-- `views` holds several views, picked with a row of small buttons at the
-- right end of the tab row ({ key, label, width, tooltip }); the pick is
-- saved in ns.db.settings[setting]. A view's key is the panel or table it
-- draws (panelTabs / builders), and the old tab keys (gold, rep, cd, bank,
-- consumables) still open the right tab and view (see PickTab). The Raid
-- tab's key is "group", from when it was only the group finder. There is no
-- Trade tab any more: Conversations (Chats.lua) is the trade window, opened
-- by the button after the tabs.
local TAB_LIST = {
    { "chars", "Characters", 84, setting = "charsView", views = {
        { "gold", "Gold", 44, "Every character's gold, with the total across both accounts." },
        { "rep", "Rep", 40, "Every character's reputation with the watched factions." },
        { "cd", "Cooldowns", 76, "Profession cooldowns on every character and when they're ready, and which raids each one is saved to." },
        { "bank", "Bank", 46, "Every character's bank and bags, with a search." },
        { "recipes", "Recipes", 60, "Enchanting recipes you have and are missing, and where to get the missing ones." },
        { "level", "Leveling", 64, "The cheapest recipes to craft to raise a profession, and what to buy for them." } } },
    { "sales", "Sales", 54 },
    { "group", "Raid", 50, setting = "raidView", views = {
        { "group", "Raid Builder", 88, "Find groups, recruit raiders, read crew whispers, plan raid groups and track loot." },
        { "consumables", "Consumables", 90, "What to bring for your class, how many you have, and when the auction house price is good." },
        { "raidlogs", "Raid logs", 64, "Look through your raids: every pull with everyone's damage, healing, damage taken and deaths, and Warcraft Logs percentiles." } } },
    { "guide", "Guide", 50 },
    { "settings", "Settings", 66 },
}
local TAB_TIPS = {
    chars = "Choose Gold, Rep, Cooldowns, Bank, Recipes or Leveling on the right.",
    sales = "When you worked, what you made, which enchants sell and get asked for, and your repeat customers.",
    group = "Choose Raid Builder, Consumables or Raid logs on the right: find people, see what to bring, and look back at your pulls.",
    guide = "Read short walkthroughs and look up commands and key bindings.",
    settings = "Change messages, automatic actions, windows and privacy, link accounts, and get help.",
}
local TAB_GAP = 3
local TAB_BY_KEY, TAB_OF = {}, {}   -- tab key -> tab; tab or view key -> tab key
for _, t in ipairs(TAB_LIST) do
    TAB_BY_KEY[t[1]] = t
    TAB_OF[t[1]] = t[1]
    for _, v in ipairs(t.views or {}) do TAB_OF[v[1]] = t[1] end
end
TAB_OF.demand = "sales"             -- the old Demand view: now Enchants on Sales (Sales.lua)
local viewButtons = {}              -- view key -> its button

-- The view a tab with views is on: its saved pick, else the first.
-- (Before the Characters tab, Gold & Rep saved its pick in goldView.)
local function TabView(t)
    local s = ns.db.settings
    local v = s[t.setting]
    if v == nil and t.setting == "charsView" and s.goldView == "rep" then v = "rep" end
    for _, x in ipairs(t.views) do
        if x[1] == v then return v end
    end
    return t.views[1][1]
end

-- What's drawn: the active tab, or the view its switch is on.
local function CurrentView()
    local t = TAB_BY_KEY[activeTab]
    if t and t.views then return TabView(t) end
    return activeTab
end

-- The tab that shows `key` (a tab or a view key, old tab keys included).
-- With pickView, a view key also becomes that tab's view.
local function PickTab(key, pickView)
    local tab = TAB_OF[key]
    if not tab then return nil end
    if key == "demand" then ns.db.settings.salesView = "tips" end
    local t = TAB_BY_KEY[tab]
    if pickView and t.views then
        for _, v in ipairs(t.views) do
            if v[1] == key then ns.db.settings[t.setting] = key end
        end
    end
    return tab
end

function ns.RefreshUI()
    if not frame or not frame:IsShown() then return end
    for _, t in ipairs(TAB_LIST) do
        local btn = tabButtons[t[1]]
        btn:SetText(TabLabel(t[1], t[2]))
        ns.Skin.SetSelected(btn, t[1] == activeTab)
        btn.activeLine:SetShown(t[1] == activeTab and not ns.Skin.Active())   -- the skin draws its own
        if t[1] == activeTab then frame.viewDivider:SetShown(t.views ~= nil) end
    end
    local view = CurrentView()
    for key, b in pairs(viewButtons) do
        local show = b.tab == activeTab
        b:SetShown(show)
        if show then
            b:SetText(TabLabel(key, b.label))
            ns.Skin.SetSelected(b, key == view)
        end
    end
    if view == "rep" then frame.showAll:Show() else frame.showAll:Hide() end
    frame.showAll:SetChecked(ns.db.settings.repShowAll == true)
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

-- Open the window on a given tab or view (used by the floating trade
-- window, commands and the Guide): "rep", "bank", "consumables" etc. open the
-- tab that holds that view, switched to it.
function ns.ShowTab(key)
    if not frame then ns.ToggleUI() end
    key = PickTab(key, true) or "chars"
    activeTab = key
    ns.db.settings.lastTab = key
    if frame:IsShown() then ns.RefreshUI() else frame:Show() end
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function CreateWindow()
    frame = CreateFrame("Frame", "PoogeyToolsFrame", UIParent, "BasicFrameTemplateWithInset")
    frame:SetSize(840, 420)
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
    upd.text = upd:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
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
        if btn.SetMotionScriptsWhileDisabled then btn:SetMotionScriptsWhileDisabled(true) end
        btn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_TOP")
            GameTooltip:AddLine(t[2], 1, 0.82, 0)
            GameTooltip:AddLine(TAB_TIPS[t[1]], 1, 1, 1, true)
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        tabButtons[t[1]] = btn
    end

    -- Conversations is its own window: a button after the tabs, set apart.
    local talk = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
    talk:SetSize(104, 22)
    talk:SetPoint("TOPLEFT", frame, "TOPLEFT", tabX + 14, -30)
    talk:SetText("Conversations")
    talk:SetScript("OnClick", ns.Safe(function()
        if ns.ShowTrade then ns.ShowTrade() end
    end))
    talk:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Conversations", 1, 0.82, 0)
        GameTooltip:AddLine("Opens your trade window: whispers, the Board and the Recipe sender. It doesn't clock you in. Also: /ptrade.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    talk:SetScript("OnLeave", function() GameTooltip:Hide() end)
    local talkEnd = tabX + 14 + 104

    -- View switches for tabs with views (Characters: Gold / Rep /
    -- Cooldowns / Bank / Recipes / Leveling; Raid: Raid Builder /
    -- Consumables / Raid logs), right-aligned in the tab row, shown only on
    -- their own tab. At the 840 minimum width the Conversations button ends
    -- at 449 and the longest switch starts at 488.
    for _, t in ipairs(TAB_LIST) do
        if t.views then
            local x = -12
            for i = #t.views, 1, -1 do
                local v = t.views[i]
                local b = CreateFrame("Button", nil, frame, "UIPanelButtonTemplate")
                b:SetSize(v[3], 20)
                b:SetPoint("TOPRIGHT", frame, "TOPRIGHT", x, -31)
                x = x - v[3] - 2
                if b.SetMotionScriptsWhileDisabled then b:SetMotionScriptsWhileDisabled(true) end
                b.tab, b.label = t[1], v[2]
                b:SetText(v[2])
                b:SetScript("OnClick", function()
                    ns.db.settings[t.setting] = v[1]
                    if v[1] == "gold" or v[1] == "rep" then ns.db.settings.goldView = v[1] end
                    ns.RefreshUI()
                end)
                b:SetScript("OnEnter", function(self)
                    GameTooltip:SetOwner(self, "ANCHOR_TOP")
                    GameTooltip:AddLine(v[2], 1, 0.82, 0)
                    GameTooltip:AddLine(v[4], 1, 1, 1, true)
                    GameTooltip:Show()
                end)
                b:SetScript("OnLeave", function() GameTooltip:Hide() end)
                b:Hide()
                viewButtons[v[1]] = b
            end
        end
    end

    -- "Show all" toggle, only visible on the Rep view: at the right end
    -- of the tile row (the Rep table's tiles end at ~420). Above the
    -- tab panels, which are created later with a solid background.
    local showAll = CreateFrame("CheckButton", nil, frame, "UICheckButtonTemplate")
    showAll:SetSize(22, 22)
    showAll:SetPoint("TOPRIGHT", frame, "TOPRIGHT", -84, -61)
    showAll:SetFrameLevel(frame:GetFrameLevel() + 10)
    local showAllText = showAll:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    showAllText:SetPoint("LEFT", showAll, "RIGHT", 2, 0)
    showAllText:SetText("All factions")
    showAll:SetScript("OnClick", function(self)
        ns.db.settings.repShowAll = self:GetChecked() and true or false
        ns.RefreshUI()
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
    for _, btn in pairs(tabButtons) do
        ns.Skin.Button(btn)
        local line = btn:CreateTexture(nil, "OVERLAY")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetVertexColor(1, 0.82, 0.2, 1)
        line:SetPoint("BOTTOMLEFT", 3, 0)
        line:SetPoint("BOTTOMRIGHT", -3, 0)
        line:SetHeight(2)
        btn.activeLine = line
    end
    frame.viewDivider = frame:CreateTexture(nil, "OVERLAY")
    frame.viewDivider:SetTexture("Interface\\Buttons\\WHITE8x8")
    frame.viewDivider:SetVertexColor(1, 1, 1, 0.2)
    frame.viewDivider:SetSize(1, 18)
    frame.viewDivider:SetPoint("TOPLEFT", talkEnd + 14, -32)
    for _, b in pairs(viewButtons) do ns.Skin.Button(b) end
    ns.Skin.Button(talk)
    ns.Skin.Check(showAll)
    ns.Skin.Scroll(scroll)
    ns.Skin.Fonts(frame, 1)

    -- Drag the bottom-right corner to resize; size and position are saved.
    ns.Skin.MakeResizable(frame, 840, 300, "windowSize", function(self)
        local point, _, relPoint, x, y = self:GetPoint()
        ns.db.settings.window = { point, relPoint, x, y }
    end)

    -- The tab you were on. Old saves name a tab that's now a view (gold,
    -- rep, cd, bank, demand): open the tab that holds it, on that view.
    local last = ns.db.settings.lastTab
    activeTab = "chars"
    if type(last) == "string" and TAB_OF[last] then
        activeTab = PickTab(last, TAB_OF[last] ~= last and last ~= "gold")   -- gold: keep goldView's pick
    end
    ns.db.settings.lastTab = activeTab
    frame:Hide()
end

function ns.ToggleUI()
    if not frame then CreateWindow() end
    if frame:IsShown() then frame:Hide() else frame:Show() end
end

ns.AddCommand("show", "open or close the Poogey Tools window", ns.ToggleUI, true)

