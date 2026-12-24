-- PoogeyTools: Raid mode
-- A small on-screen window you switch on for raids: which consumable buffs
-- you have up and for how long, which are missing, and whether a potion and
-- a rune are ready. The buffs come from the list picked on the Consumables
-- tab (ns.ConsumableList). It only shows things: nothing is used or sent.
--
--   /poogey raidmode     turn on / off (also the button on the Consumables tab)
--
-- In combat this client hides buffs from addons. So the end time of each
-- buff is remembered while it can be read and counted down from there, and
-- one you drink in a fight is noticed from your own cast. Item cooldowns
-- stay readable.
--
-- Saved: chars[key].raidMode = true while on (nil = off, never synced), and
-- settings.raidModeWindow = { point, relative point, x, y }.

local _, ns = ...
local api = ns.API

local WIDTH, ROW_H, TOP = 236, 20, 28
local LOW = 300             -- under this many seconds left shows yellow
local USE_CD = 120          -- potions and runes: only used when the game won't say
local GCD = 2               -- cooldowns this short are the global one
local WELL_FED = 19705      -- any spell named "Well Fed"; food is matched by that name

-- What each item on the lists is, by item id:
--   { row, buff spell (also the spell you cast by using it), seconds, label }
-- Items with the same row share one line, and any one of them fills it.
-- An item missing here is named in /poogey debug.
local ITEMS = {
    [13512]  = { "flask", 17628, 7200 },      -- Supreme Power
    [13511]  = { "flask", 17627, 7200 },      -- Distilled Wisdom
    [250337] = { "crit", 1250940, 3600 },     -- Owl
    [250338] = { "crit", 1250941, 3600 },     -- Sages
    [250348] = { "crit", 1250981, 3600 },     -- Whale
    [13452]  = { "crit", 17538, 3600 },       -- Mongoose
    [250351] = { "crit", 1250986, 3600 },     -- Grizzly
    [13454]  = { "arcane", 17539, 3600, "Greater Arcane" },
    [9264]   = { "shadow", 11474, 3600, "Shadow Power" },
    [250341] = { "mageblood", 1250948, 3600, "Mageblood" },
    [250333] = { "cleric", 1250926, 3600, "Cleric's Elixir" },
    [13935]  = { "food" },
    [13933]  = { "food" },
    [250066] = { "food" },
    [250067] = { "food" },
    [249870] = { "food" },
    [20750]  = { "oil", 25121, 1800 },
    [20748]  = { "oil", 25123, 1800 },
    [13444]  = { "potion", 17531 },
    [250937] = { "potion", 1251932 },
    [20520]  = { "rune", 27869 },
    [12662]  = { "rune", 16666 },
}
-- Only one flask works at a time, so any of them fills the flask line.
local OTHER_FLASKS = { 17626, 17629, 1293740, 1293741, 1293742, 1293743 }

-- Other potions on the same cooldown (healing, mana, rage, protection, Free
-- Action, Limited Invulnerability): asked about too, because the game only
-- reports the shared cooldown on potions you own or just used.
local OTHER_POTIONS = { 13446, 3928, 1710, 929, 858, 118, 13443, 6149, 3827, 3385, 2455, 13442, 5633, 5631,
    13457, 13456, 13458, 13459, 13461, 5634, 3387 }

-- Shared rows: order, label and what the tooltip says about them.
local ROWS = {
    flask = { 1, "Flask", "Any flask counts: only one works at a time. It stays when you die." },
    crit = { 2, "Crit elixir", "Any of the five crit elixirs counts: only one crit bonus works at a time." },
    food = { 80, "Food", "Any food that leaves you Well Fed counts." },
    oil = { 81, "Weapon oil", "Any oil or stone on your main hand counts." },
    potion = { 90, "Potion", "Potions share one cooldown. The count is the potions on your list." },
    rune = { 91, "Rune", "Dark Rune and Demonic Rune share this cooldown." },
}

local win
local rows, rowsFor           -- the lines showing, and the list they came from
local unmapped = {}           -- list items ITEMS doesn't know, for /poogey debug
local memory = {}             -- [row] = { up = bool, ends = GetTime() or nil }
local usedAt = {}             -- [row] = GetTime() of the last potion / rune use seen
local countedAt = {}          -- [row] = the usedAt whose cooldown was seen running
local fightAt = 0             -- when this fight started
local settleAt = 0            -- until then a buff not found is "?", not Missing (login)

local CAST_ROW, CAST_TIME = {}, {}
for _, e in pairs(ITEMS) do
    if e[2] then CAST_ROW[e[2]], CAST_TIME[e[2]] = e[1], e[3] end
end
for _, id in ipairs(OTHER_FLASKS) do CAST_ROW[id], CAST_TIME[id] = "flask", 7200 end

local function On()
    return ns.db ~= nil and ns.CurrentChar().raidMode == true
end

---------------------------------------------------------------------------
-- The lines
---------------------------------------------------------------------------
local function BuildRows(list)
    local byKey, out = {}, {}
    wipe(unmapped)
    local function Add(id, name)
        local e = ITEMS[id]
        if not e then unmapped[#unmapped + 1] = name or id; return end
        local key, shared = e[1], ROWS[e[1]]
        local r = byKey[key]
        if not r then
            r = { key = key, items = {}, buffs = {}, label = shared and shared[2] or e[4],
                tip = shared and shared[3], order = shared and shared[1] or 10 + #out }
            r.timer = key == "potion" or key == "rune"
            byKey[key] = r
            out[#out + 1] = r
        end
        r.items[#r.items + 1] = { id = id, name = name }
        if e[2] and not r.timer and key ~= "oil" then r.buffs[#r.buffs + 1] = e[2] end
    end
    for _, group in ipairs(list and list[4] or {}) do
        for i = 3, #group do Add(group[i][1], group[i][2]) end
    end
    if not list then
        -- No list for this class yet: just the two cooldowns.
        Add(13444, "Major Mana Potion")
        Add(20520, "Dark Rune")
        Add(12662, "Demonic Rune")
    end
    if byKey.flask then
        for _, id in ipairs(OTHER_FLASKS) do byKey.flask.buffs[#byKey.flask.buffs + 1] = id end
    end
    table.sort(out, function(a, b) return a.order < b.order end)
    return out
end

-- What the game says right now: "up" and its end time (nil = no time
-- limit), "missing", or nil when it can't be read.
local function ReadBuff(r)
    if r.key == "oil" then
        local left = api.WeaponEnchantLeft()
        if left == nil then return nil end
        if left == false then return "missing" end
        return "up", GetTime() + left
    end
    if r.key == "food" then
        local name = api.SpellName(WELL_FED) or "Well Fed"
        return api.PlayerBuff(name)
    end
    local unknown
    for _, id in ipairs(r.buffs) do
        local state, ends = api.PlayerBuff(id)
        if state == "up" then return "up", ends end
        if state == nil then unknown = true end
    end
    if unknown then return nil end
    return "missing"
end

-- state ("up" / "missing" / nil = can't tell), seconds left (nil = no
-- limit), true when it's counted from memory instead of read.
local function BuffState(r)
    local now = GetTime()
    local state, ends = ReadBuff(r)
    if state == "missing" and now < settleAt then return nil end
    if state then
        local m = memory[r.key] or {}
        memory[r.key] = m
        m.up, m.ends = state == "up", ends
        return state, ends and math.max(0, ends - now)
    end
    local m = memory[r.key]
    if not m then return nil end
    if not m.up or (m.ends and m.ends <= now) then return "missing", nil, true end
    return "up", m.ends and (m.ends - now), true
end

-- "ready", "after" (starts counting when the fight ends), "wait" and the
-- seconds left, or nil when it can't be told.
local function TimerState(r)
    local now = GetTime()
    local readable, left, after = false, 0, false
    if api.ItemCooldown then
        local usedNow = (usedAt[r.key] or -1) >= fightAt and countedAt[r.key] ~= usedAt[r.key]
        local function Ask(id, listed)
            local start, duration, enable = api.ItemCooldown(id)
            if not start then return end
            readable = true
            if enable == 0 or enable == false then
                -- On hold until the fight ends; also 0 for an item the
                -- game knows nothing about, so it needs a sign of use.
                if api.InCombat() and (duration > GCD or (listed and usedNow)) then after = true end
            elseif duration > GCD then
                left = math.max(left, start + duration - now)
            end
        end
        for _, it in ipairs(r.items) do Ask(it.id, true) end
        if r.key == "potion" then
            for _, id in ipairs(OTHER_POTIONS) do Ask(id) end
        end
    end
    if left > 0 then
        countedAt[r.key] = usedAt[r.key]
        return "wait", left
    end
    if after then return "after" end
    if readable then return "ready" end
    local used = usedAt[r.key]
    if not used then return nil end
    left = used + USE_CD - now
    if left > 0 then return "wait", left end
    return "ready"
end

local function InBags(r)
    if not api.ItemCount then return nil end
    local n = 0
    for _, it in ipairs(r.items) do
        local ok, c = pcall(api.ItemCount, it.id)
        if not ok or api.IsSecret(c) or type(c) ~= "number" then return nil end
        n = n + c
        it.count = c
    end
    return n
end

---------------------------------------------------------------------------
-- Window
---------------------------------------------------------------------------
local function Clock(sec)
    sec = math.floor(sec + 0.5)
    if sec >= 3600 then return string.format("%dh %02dm", math.floor(sec / 3600), math.floor(sec % 3600 / 60)) end
    if sec >= 600 then return math.floor(sec / 60) .. "m" end
    return string.format("%d:%02d", math.floor(sec / 60), sec % 60)
end

local function Set(fs, text)
    if fs.shown ~= text then
        fs.shown = text
        fs:SetText(text)
    end
end

local function StatusText(r)
    if r.timer then
        local state, left = TimerState(r)
        if state == "ready" then return "|cff40ff40Ready|r" end
        if state == "wait" then return Clock(left) end
        if state == "after" then return "|cffffd100After fight|r" end
        return "|cff888888?|r"
    end
    local state, left = BuffState(r)
    if state == "missing" then return "|cffff5050Missing|r" end
    if state == "up" then
        if not left then return "Up" end
        return (left < LOW and "|cffffd100" or "|cffffffff") .. Clock(left) .. "|r"
    end
    return "|cff888888?|r"
end

local function RowTip(self)
    local r = self.row
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.label, 1, 0.82, 0)
    if r.tip then GameTooltip:AddLine(r.tip, 1, 1, 1, true) end
    if InBags(r) then
        for _, it in ipairs(r.items) do
            GameTooltip:AddDoubleLine(it.name, it.count .. " in bags", 1, 1, 1, 0.7, 0.7, 0.7)
        end
    end
    if r.timer then
        if TimerState(r) == "after" then
            GameTooltip:AddLine("Used this fight: the cooldown starts when you leave combat.", 0.7, 0.7, 0.7, true)
        end
    else
        local state, _, remembered = BuffState(r)
        if not state then
            GameTooltip:AddLine("The game hides buffs from addons in combat, and this one wasn't seen before the fight. It fills in after.", 0.7, 0.7, 0.7, true)
        elseif remembered then
            GameTooltip:AddLine("The game hides buffs in combat, so this counts on from what was seen before the fight or what you've used since.", 0.7, 0.7, 0.7, true)
        end
    end
    GameTooltip:Show()
end

local function SavePosition()
    win:StopMovingOrSizing()
    local point, _, relPoint, x, y = win:GetPoint()
    ns.db.settings.raidModeWindow = { point, relPoint, x, y }
end

local function Label(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function SetupLine(i)
    local f = CreateFrame("Frame", nil, win)
    f:SetSize(WIDTH - 12, ROW_H)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(ROW_H - 4, ROW_H - 4)
    f.icon:SetPoint("LEFT", 2, 0)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.status = Label(f)
    f.status:SetPoint("RIGHT", -2, 0)
    f.status:SetWidth(68)
    f.status:SetJustifyH("RIGHT")
    f.count = Label(f)
    f.count:SetPoint("RIGHT", f.status, "LEFT", -2, 0)
    f.count:SetWidth(28)
    f.count:SetJustifyH("RIGHT")
    f.name = Label(f)
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
    f.name:SetPoint("RIGHT", f.count, "LEFT", -2, 0)
    f.name:SetJustifyH("LEFT")
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function() win:StartMoving() end)
    f:SetScript("OnDragStop", ns.Safe(SavePosition))
    f:SetScript("OnEnter", ns.Safe(RowTip))
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    win.lines[i] = f
    return f
end

local function Refresh()
    if not win or not win:IsShown() then return end
    local _, class = UnitClass("player")
    local list = ns.ConsumableList and ns.ConsumableList(class) or nil
    if not rows or rowsFor ~= list then
        rows, rowsFor = BuildRows(list), list
        local y = -TOP
        win.line:Hide()
        for i, r in ipairs(rows) do
            local f = win.lines[i] or SetupLine(i)
            if r.timer and i > 1 and not rows[i - 1].timer then
                win.line:SetPoint("TOPLEFT", 8, y - 3)
                win.line:SetPoint("TOPRIGHT", -8, y - 3)
                win.line:Show()
                y = y - 7
            end
            f.row = r
            f:ClearAllPoints()
            f:SetPoint("TOPLEFT", 6, y)
            f.name:SetText(r.label)
            f:Show()
            y = y - ROW_H
        end
        for i = #rows + 1, #win.lines do
            win.lines[i].row = nil
            win.lines[i]:Hide()
        end
        win.hint:SetShown(list == nil)
        if not list then
            win.hint:SetPoint("TOPLEFT", 8, y - 2)
            y = y - 16
        end
        win:SetHeight(-y + 6)
    end
    for i, r in ipairs(rows) do
        local f = win.lines[i]
        Set(f.status, StatusText(r))
        local n = InBags(r)
        Set(f.count, n and (n > 0 and ("|cffaaaaaax" .. n .. "|r") or "|cffff8040x0|r") or "")
        if not f.icon.id or f.icon.id ~= r.items[1].id then
            local info = ns.BankItemInfo and ns.BankItemInfo(r.items[1].id) or {}
            f.icon:SetTexture(info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
            f.icon.id = info.icon and r.items[1].id or nil   -- not loaded yet: ask again
        end
    end
end

local function Build()
    win = CreateFrame("Frame", "PoogeyToolsRaidModeFrame", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
    win:SetSize(WIDTH, 200)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", ns.Safe(SavePosition))
    if win.SetBackdrop then
        win:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        win:SetBackdropColor(ns.Skin.Color("window"))
    end
    local pos = ns.db.settings.raidModeWindow
    if not (type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
            and type(pos[3]) == "number" and type(pos[4]) == "number"
            and pcall(win.SetPoint, win, pos[1], UIParent, pos[2], pos[3], pos[4])) then
        win:ClearAllPoints()
        win:SetPoint("CENTER", UIParent, "CENTER", -320, 0)
    end

    local title = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("Raid mode")

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", ns.Safe(function() ns.SetRaidMode(false) end))
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:SetText("Turns raid mode off. /poogey raidmode or the button on the Consumables tab brings it back.", 1, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)

    win.lines = {}
    win.line = win:CreateTexture(nil, "ARTWORK")
    win.line:SetTexture("Interface\\Buttons\\WHITE8x8")
    win.line:SetVertexColor(ns.Skin.Color("popEdge"))
    win.line:SetHeight(1)
    win.hint = Label(win)
    win.hint:SetText("|cff888888No buff list for this class yet.|r")

    ns.Skin.Panel(win)
    ns.Skin.Close(close)
    ns.Skin.Fonts(win, 0)

    local elapsed = 0
    local Tick = ns.Safe(Refresh)
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 0.5 then
            elapsed = 0
            Tick()
        end
    end)
end

local function Apply()
    if On() then
        if not win then Build() end
        win:Show()
        Refresh()
    elseif win then
        win:Hide()
    end
    if ns.RefreshRaidModeButton then ns.RefreshRaidModeButton() end   -- Consumables.lua
end

---------------------------------------------------------------------------
-- On / off
---------------------------------------------------------------------------
function ns.RaidModeOn() return On() end

function ns.SetRaidMode(on)
    if not ns.db then return end
    ns.CurrentChar().raidMode = on and true or nil
    -- Something not up when last seen may have been used while this was off.
    for key, m in pairs(memory) do
        if on and not m.up then memory[key] = nil end
    end
    Apply()
end

ns.On("PLAYER_LOGIN", function()
    settleAt = GetTime() + 4
    Apply()
end)

-- Your own casts: a buff used while buffs are hidden, and when a potion or
-- rune was used in case its cooldown can't be read.
ns.On("UNIT_SPELLCAST_SUCCEEDED", function(_, unit, _, spellID)
    if unit ~= "player" or type(spellID) ~= "number" or api.IsSecret(spellID) then return end
    local key = CAST_ROW[spellID]
    if not key then return end
    if key == "potion" or key == "rune" then
        usedAt[key] = GetTime()
    else
        memory[key] = { up = true, ends = GetTime() + CAST_TIME[spellID] }
    end
end)

ns.On("PLAYER_REGEN_DISABLED", function() fightAt = GetTime() end)

-- Dying takes elixirs and food with it. Flasks and weapon oils stay.
ns.On("PLAYER_DEAD", function()
    for key, m in pairs(memory) do
        if key ~= "flask" and key ~= "oil" then m.up, m.ends = false, nil end
    end
end)

-- For /poogey debug (Compat.lua).
function ns.RaidModeDebugInfo()
    local start, duration, enable
    if api.ItemCooldown then start, duration, enable = api.ItemCooldown(13444) end
    return (On() and "on" or "off") .. "  buffs hidden now: " .. tostring(api.BuffsHidden())
        .. "  main hand: " .. tostring(api.WeaponEnchantLeft())
        .. "  mana potion cooldown: " .. tostring(start) .. " / " .. tostring(duration) .. " / " .. tostring(enable)
        .. (#unmapped > 0 and ("  not shown: " .. table.concat(unmapped, ", ")) or "")
end

ns.AddCommand("raidmode", "turn raid mode on or off: your elixirs, flask, food and oil with time left, and potion and rune cooldowns", function(arg)
    arg = strtrim(arg or ""):lower()
    local on
    if arg == "on" then on = true elseif arg == "off" then on = false else on = not On() end
    ns.SetRaidMode(on)
    ns.Print(on and "raid mode is on. Drag the window where you want it; /poogey raidmode turns it off." or "raid mode is off.")
end)
