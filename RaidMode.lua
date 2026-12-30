-- PoogeyTools: Raid mode
-- Two icons you switch on for raids: whether a potion and a rune are ready.
-- Under them a line for each consumable buff that's missing or runs out
-- within 10 minutes; hover an icon for all of them. The icons never move
-- when lines come and go. The buffs come from the list picked on the Consumables
-- tab (ns.ConsumableList). It only shows things: nothing is used or sent.
--
-- RaidFight.lua adds the boss fight panel, drawn on this file's tick and
-- placed between the icons and the lines. RaidReview.lua adds the Boss
-- report, a separate window with everyone in it.
--
--   /poogey raidmode     turn on / off (also the button on the Raid tab (Consumables))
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

local ICON, GAP = 40, 4      -- the potion and rune icons
local WIDTH, ROW_H = 214, 20 -- the buff lines
local SHOW = 600            -- a buff line shows under this many seconds left
local LOW = 300             -- and turns yellow under this many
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

-- Shared rows: order, label and what an icon's tooltip says about it. Any
-- flask, any of the five crit elixirs, any food that leaves you Well Fed
-- and any oil or stone on the main hand fills its line.
local ROWS = {
    flask = { 1, "Flask" },
    crit = { 2, "Crit elixir" },
    food = { 80, "Food" },
    oil = { 81, "Weapon oil" },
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

-- The two icons' countdown: 1:23, then just the seconds.
local function Short(sec)
    if sec >= 60 then return Clock(sec) end
    return tostring(math.max(1, math.floor(sec + 0.5)))
end

local function BuffText(state, left)
    if state == "missing" then return "|cffff5050Missing|r" end
    if state == "up" then
        if not left then return "Up" end
        return (left < LOW and "|cffffd100" or "|cffffffff") .. Clock(left) .. "|r"
    end
    return "|cff888888?|r"
end

local HIDDEN_NOTE = "The game hides buffs from addons in combat, so in a fight times count on from what was seen before it or what you've used since."

local function ItemLines(r)
    if not InBags(r) then return end
    for _, it in ipairs(r.items) do
        GameTooltip:AddDoubleLine(it.name, it.count .. " in bags", 1, 1, 1, 0.7, 0.7, 0.7)
    end
end

local STATE_TEXT = {
    ready = "|cff40ff40Ready|r",
    none = "|cffff5050None in your bags|r",
    after = "|cffffd100Used this fight: the cooldown starts when you leave combat.|r",
}

local function IconTip(self)
    local r = self.row
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.label, 1, 0.82, 0)
    local state, left = TimerState(r)
    if state == "ready" and rowsFor and InBags(r) == 0 then state = "none" end
    GameTooltip:AddLine(state == "wait" and ("Ready in " .. Clock(left)) or STATE_TEXT[state]
        or "The game isn't saying right now.", 1, 1, 1, true)
    if r.tip then GameTooltip:AddLine(r.tip, 1, 1, 1, true) end
    if rowsFor then ItemLines(r) end
    GameTooltip:AddLine(" ")
    local any, hidden
    for _, b in ipairs(rows or {}) do
        if not b.timer then
            any = true
            local bs, bl, remembered = BuffState(b)
            hidden = hidden or remembered or not bs
            GameTooltip:AddDoubleLine(b.label, BuffText(bs, bl), 1, 1, 1, 1, 1, 1)
        end
    end
    if not any then
        GameTooltip:AddLine("No buff list for this class yet.", 0.7, 0.7, 0.7, true)
    elseif hidden and api.InCombat() then
        GameTooltip:AddLine(HIDDEN_NOTE, 0.7, 0.7, 0.7, true)
    end
    local locks = ns.Lockouts and ns.Lockouts(ns.CurrentChar()) or {}
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine(#locks > 0 and "Saved to" or "Not saved to any raid", 1, 0.82, 0)
    for _, l in ipairs(locks) do
        GameTooltip:AddDoubleLine(l.title .. (l.bosses and ("  " .. l.bosses) or ""),
            "resets in " .. ns.FormatRemaining(l.left), 1, 1, 1, 0.7, 0.7, 0.7)
    end
    GameTooltip:AddLine("Click to open or close the Boss report. Drag to move. Shift-right-click to turn raid mode off.", 0.5, 0.8, 1, true)
    GameTooltip:Show()
end

local function Label(parent, font)
    local fs = parent:CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

-- The boss fight panel and then the lines hang under the icons, or above
-- them low on the screen, and line up with their right side when they'd run
-- off the right edge. The fight panel is next to the icons, so lines coming
-- and going don't move it.
local FIGHT_ROOM = 160   -- the fight panel's tallest, so it never changes sides in a fight
local function PlaceLines()
    local bottom, left, edge = win:GetBottom(), win:GetLeft(), UIParent:GetRight()
    local up = bottom ~= nil and bottom < 8 * ROW_H + 16 + (ns.RaidFightRefresh and FIGHT_ROOM or 0)
    local right = left ~= nil and edge ~= nil and left + WIDTH > edge
    local side = right and "RIGHT" or "LEFT"
    local near = win
    local function Hang(f)
        f:ClearAllPoints()
        if up then
            f:SetPoint("BOTTOM" .. side, near, "TOP" .. side, 0, GAP)
        else
            f:SetPoint("TOP" .. side, near, "BOTTOM" .. side, 0, -GAP)
        end
        near = f
    end
    local fight = ns.RaidFightPanel and ns.RaidFightPanel()
    if fight then Hang(fight) end
    Hang(win.panel)
end

local function SavePosition()
    win:StopMovingOrSizing()
    win.moving = nil
    local point, _, relPoint, x, y = win:GetPoint()
    ns.db.settings.raidModeWindow = { point, relPoint, x, y }
    PlaceLines()
end

local function SetIcon(f, id)
    if f.iconID == id then return end
    local info = ns.BankItemInfo and ns.BankItemInfo(id) or {}
    f.icon:SetTexture(info.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
    f.iconID = info.icon and id or nil   -- not loaded yet: ask again next time
end

local function SetupLine(i)
    local f = CreateFrame("Frame", nil, win.panel)
    f:SetSize(WIDTH - 8, ROW_H)
    f:SetPoint("TOPLEFT", 4, -3 - (i - 1) * ROW_H)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetSize(ROW_H - 4, ROW_H - 4)
    f.icon:SetPoint("LEFT", 2, 0)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    f.status = Label(f)
    f.status:SetPoint("RIGHT", -2, 0)
    f.status:SetWidth(54)
    f.status:SetJustifyH("RIGHT")
    f.count = Label(f)
    f.count:SetPoint("RIGHT", f.status, "LEFT", -2, 0)
    f.count:SetWidth(28)
    f.count:SetJustifyH("RIGHT")
    f.name = Label(f)
    f.name:SetPoint("LEFT", f.icon, "RIGHT", 5, 0)
    f.name:SetPoint("RIGHT", f.count, "LEFT", -2, 0)
    f.name:SetJustifyH("LEFT")
    f:EnableMouse(false)   -- clicks and camera drags go through to the game
    win.lines[i] = f
    return f
end

local function SetupIcon(i)
    local f = CreateFrame("Frame", nil, win)
    f:SetSize(ICON, ICON)
    f:SetPoint("TOPLEFT", (i - 1) * (ICON + GAP), 0)
    f.icon = f:CreateTexture(nil, "ARTWORK")
    f.icon:SetPoint("TOPLEFT", 1, -1)
    f.icon:SetPoint("BOTTOMRIGHT", -1, 1)
    f.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
    ns.Skin.Edge(f, "window")
    f.time = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalLarge")
    f.time:SetPoint("CENTER", 0, 0)
    f.note = Label(f)            -- "After fight" and "?"
    f.note:SetPoint("CENTER", 0, 0)
    if f.note.SetWordWrap then f.note:SetWordWrap(true) end   -- two lines
    f.count = f:CreateFontString(nil, "OVERLAY", "NumberFontNormalSmall")
    f.count:SetPoint("BOTTOMRIGHT", -2, 2)
    f:EnableMouse(true)
    f:RegisterForDrag("LeftButton")
    f:SetScript("OnDragStart", function()
        win.moving, f.dragged = true, true
        win:StartMoving()
    end)
    f:SetScript("OnDragStop", ns.Safe(SavePosition))
    f:SetScript("OnMouseDown", function() f.dragged = nil end)   -- so the end of a drag isn't a click
    f:SetScript("OnEnter", ns.Safe(IconTip))
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- With Shift, and only when let go on the icon: a plain right-drag
    -- turns the camera and may start here.
    f:SetScript("OnMouseUp", ns.Safe(function(self, button)
        if not self:IsMouseOver() or f.dragged then return end
        if button == "LeftButton" and ns.RaidReviewToggle then
            GameTooltip:Hide()
            return ns.RaidReviewToggle()
        end
        if button ~= "RightButton" or not IsShiftKeyDown() then return end
        GameTooltip:Hide()
        ns.SetRaidMode(false)
        ns.Print("raid mode is off. /poogey raidmode or the button on the Raid tab (Consumables) brings it back.")
    end))
    win.icons[i] = f
    return f
end

local function DrawIcon(f, r)
    f.row = r
    SetIcon(f, r.items[1].id)
    local state, left = TimerState(r)
    local n = InBags(r)
    -- Without a list the item is only a stand-in: its count says nothing.
    if not rowsFor then n = nil end
    -- Bright only when you can use one now.
    local bright = state == "ready" and n ~= 0
    if f.bright ~= bright then
        f.bright = bright
        if f.icon.SetDesaturated then f.icon:SetDesaturated(not bright) end
        local c = bright and 1 or 0.4
        f.icon:SetVertexColor(c, c, c)
    end
    Set(f.time, state == "wait" and Short(left) or "")
    Set(f.note, state == "after" and "|cffffd100After\nfight|r" or (state == nil and "?" or ""))
    -- The two-line note needs the whole icon.
    Set(f.count, (n == nil or state == "after") and "" or (n > 0 and tostring(n) or "|cffff50500|r"))
end

local function DrawLine(n, r, state, left)
    local f = win.lines[n] or SetupLine(n)
    f.row = r
    if r then
        SetIcon(f, r.items[1].id)
        Set(f.name, r.label)
        Set(f.status, BuffText(state, left))
        local have = InBags(r)
        Set(f.count, have and (have > 0 and ("|cffaaaaaax" .. have .. "|r") or "|cffff8040x0|r") or "")
    end
    f:Show()
end

local function Refresh()
    if not win or not win:IsShown() then return end
    local _, class = UnitClass("player")
    local list = ns.ConsumableList and ns.ConsumableList(class) or nil
    if not rows or rowsFor ~= list then rows, rowsFor = BuildRows(list), list end

    local icons, n, unseen = 0, 0, false
    for _, r in ipairs(rows) do
        if r.timer then
            icons = icons + 1
            DrawIcon(win.icons[icons] or SetupIcon(icons), r)
        else
            local state, left = BuffState(r)
            if state == "missing" or (left and left < SHOW) then
                n = n + 1
                DrawLine(n, r, state, left)
            elseif not state then
                unseen = true
            end
        end
    end
    for i = n + 1, #win.lines do
        win.lines[i].row = nil
        win.lines[i]:Hide()
    end
    -- Nothing said for the first seconds after login: buffs load late.
    unseen = unseen and GetTime() >= settleAt
    win.unseen:SetShown(unseen)
    if unseen then
        win.unseen:SetPoint("TOPLEFT", 6, -7 - n * ROW_H)
        Set(win.unseen, api.InCombat() and "|cff888888Other buffs: hidden in combat|r" or "|cff888888Other buffs: can't be read now|r")
    end
    local lines = n + (unseen and 1 or 0)
    if lines ~= win.lineCount then
        win.lineCount = lines
        win.panel:SetHeight(lines * ROW_H + 6)
        win.panel:SetShown(lines > 0)
    end
    if ns.RaidFightRefresh and ns.RaidFightRefresh(win) then PlaceLines() end
    if ns.RaidReviewRefresh then ns.RaidReviewRefresh() end
end
-- RaidFight.lua, when a pull starts or ends. The Boss report can be open
-- without raid mode.
function ns.RaidModeRefresh()
    Refresh()
    if not (win and win:IsShown()) and ns.RaidReviewRefresh then ns.RaidReviewRefresh() end
end

local function Build()
    -- The size is fixed, so the icons stay put when lines come and go.
    win = CreateFrame("Frame", "PoogeyToolsRaidModeFrame", UIParent)
    win:SetSize(2 * ICON + GAP, ICON)
    win:SetFrameStrata("MEDIUM")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    local pos = ns.db.settings.raidModeWindow
    if not (type(pos) == "table" and type(pos[1]) == "string" and type(pos[2]) == "string"
            and type(pos[3]) == "number" and type(pos[4]) == "number"
            and pcall(win.SetPoint, win, pos[1], UIParent, pos[2], pos[3], pos[4])) then
        win:ClearAllPoints()
        win:SetPoint("CENTER", UIParent, "CENTER", -320, 0)
    end

    win.icons, win.lines = {}, {}
    win.panel = CreateFrame("Frame", nil, win)
    win.panel:SetSize(WIDTH, ROW_H)
    ns.Skin.DarkBg(win.panel)
    ns.Skin.Edge(win.panel)
    win.panel:Hide()
    win.unseen = Label(win.panel)
    win.unseen:Hide()
    PlaceLines()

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
        PlaceLines()
        Refresh()
    elseif win then
        if win.moving then SavePosition() end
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
    if on and not (ns.RaidFightRefresh and ns.RaidReviewRefresh) then
        -- A new file only loads when the game starts, not on /reload.
        ns.Print("part of raid mode is new: close the game and start it again once to load it.")
    end
    ns.CurrentChar().raidMode = on and true or nil
    if not on and ns.RaidReviewClose then ns.RaidReviewClose() end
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

for _, ev in ipairs({ "UI_SCALE_CHANGED", "DISPLAY_SIZE_CHANGED" }) do
    ns.On(ev, function() if win then PlaceLines() end end)
end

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
        .. "  " .. (ns.RaidFightDebugInfo and ns.RaidFightDebugInfo() or "boss fight panel not loaded")
        .. "  " .. (ns.RaidReviewDebugInfo and ns.RaidReviewDebugInfo() or "boss report not loaded")
        .. ", lockouts " .. #ns.Lockouts(ns.CurrentChar())
        .. (#unmapped > 0 and ("  not shown: " .. table.concat(unmapped, ", ")) or "")
end

ns.AddCommand("raidmode", "turn raid mode on or off: potion and rune cooldowns, missing buffs, and how the group is doing on a boss", function(arg)
    arg = strtrim(arg or ""):lower()
    local on
    if arg == "on" then on = true elseif arg == "off" then on = false else on = not On() end
    ns.SetRaidMode(on)
    ns.Print(on and "raid mode is on. Drag the icons where you want them; /poogey raidmode turns it off." or "raid mode is off.")
end)
