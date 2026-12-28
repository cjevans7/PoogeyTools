-- PoogeyTools: Notifications
-- A chat summary of ready cooldowns at login, and an on-screen alert (with
-- optional sound) when a cooldown on any alt becomes ready while you play,
-- and a small "Cooldowns ready" box that stays up until you close it.

local _, ns = ...

local CHECK_INTERVAL = 30   -- seconds between ready checks
local alerted = {}          -- cooldowns already announced this session

-- Settings default to on; only an explicit false turns them off.
local function Enabled(setting)
    return ns.db.settings[setting] ~= false
end

-- Identity for one cooldown occurrence. Transmutes ready at the same minute
-- count as one, since they may share a cooldown.
local function CdId(key, cdKey, cd)
    if cd.name:find("^Transmute") then
        return key .. "|transmute|" .. math.floor(cd.readyAt / 60)
    end
    return key .. "|" .. cdKey .. "|" .. cd.readyAt
end

local function DisplayName(cd)
    return cd.name:find("^Transmute") and "Transmute" or cd.name
end

-- Every ready cooldown on visible characters: { id, key, c, name }.
local function ReadyCooldowns()
    local now, list, seen = time(), {}, {}
    for _, e in ipairs(ns.SortedChars()) do
        for cdKey, cd in pairs(e.c.cooldowns or {}) do
            if cd.readyAt <= now and not (ns.IsFreeTransmute and ns.IsFreeTransmute(cd)) then
                local id = CdId(e.key, cdKey, cd)
                if not seen[id] then
                    seen[id] = true
                    table.insert(list, { id = id, key = e.key, c = e.c, name = DisplayName(cd),
                        readyAt = cd.readyAt })
                end
            end
        end
    end
    return list
end

local function LoginSummary()
    local ready = ReadyCooldowns()
    -- Anything already ready at login is covered by the summary, not alerts.
    for _, r in ipairs(ready) do alerted[r.id] = true end
    if not Enabled("loginSummary") or #ready == 0 then return end

    -- Group by character: "Alice (Mooncloth, Transmute), Bob (Salt Shaker)".
    local order, byChar = {}, {}
    for _, r in ipairs(ready) do
        if not byChar[r.key] then
            byChar[r.key] = { c = r.c, names = {} }
            table.insert(order, r.key)
        end
        table.insert(byChar[r.key].names, r.name)
    end
    local parts = {}
    for _, key in ipairs(order) do
        local g = byChar[key]
        table.insert(parts, string.format("%s (%s)",
            ns.ClassColored(ns.CharFullName(g.c, key), g.c.class), table.concat(g.names, ", ")))
    end
    ns.Print("|cff00ff00ready:|r " .. table.concat(parts, ", "))
end

local function Alert(r)
    local msg = string.format("%s is ready on %s", r.name, ns.CharFullName(r.c, r.key))
    if RaidNotice_AddMessage and RaidWarningFrame then
        RaidNotice_AddMessage(RaidWarningFrame, msg, ChatTypeInfo["RAID_WARNING"])
    end
    ns.Print(msg .. ".")
    if Enabled("alertSound") then
        PlaySound(SOUNDKIT and SOUNDKIT.RAID_WARNING or 8959)
    end
end

local function CheckReady()
    for _, r in ipairs(ReadyCooldowns()) do
        if not alerted[r.id] then
            alerted[r.id] = true
            -- readyAt 0 means "first seen already ready" (e.g. opening a
            -- profession for the first time): nothing actually just finished.
            if r.readyAt > 0 and Enabled("readyAlert") then Alert(r) end
        end
    end
    -- Also picks up cooldowns that arrived from the linked account.
    if ns.RefreshReadyBox then ns.RefreshReadyBox() end
end

---------------------------------------------------------------------------
-- "Cooldowns ready" box: stays on screen while any cooldown is ready, until
-- you close it. It comes back when a cooldown that wasn't in it becomes
-- ready, and at every login. Lines go away once the cooldown is used.
-- A left click on a line makes the thing (CooldownCraft.lua; guarded, as a
-- /reload right after an update doesn't load a new file yet).
---------------------------------------------------------------------------
local MAX_LINES = 6
local LINE_H = 16
local box                 -- the frame, made the first time it's needed
local boxDismissed = {}   -- line keys that were in the box when it was closed
local inCombat = false
local started = false     -- set once the login checks have run
local lastSig             -- the ready set last time, to refresh the tab label

-- Ready cooldowns as box lines: one per character and cooldown name (so
-- several transmutes count once), minus the ones hidden with a right-click.
local function BoxLines()
    local ignore = ns.db.settings.cdReadyIgnore
    if type(ignore) ~= "table" then ignore = nil end
    local list, seen = {}, {}
    for _, r in ipairs(ReadyCooldowns()) do
        local lk = r.key .. "|" .. r.name
        if not seen[lk] and not (ignore and ignore[lk]) then
            seen[lk] = true
            table.insert(list, { lk = lk, key = r.key, c = r.c, name = r.name })
        end
    end
    return list
end

-- For the Characters tab and Cooldowns button label (UI.lua).
function ns.AnyCooldownReady()
    return ns.db ~= nil and #BoxLines() > 0
end

local function CharLabel(l)
    return ns.ClassColored(ns.CharFullName(l.c, l.key), l.c.class)
end

local function SavePosition(self)
    local cx, top = self:GetCenter(), self:GetTop()
    if not cx or not top then return end
    -- Always anchored by its top, so a new line grows it downward and the
    -- box never shifts under the mouse.
    self:ClearAllPoints()
    self:SetPoint("TOP", UIParent, "BOTTOMLEFT", cx, top)
    ns.db.settings.cdReadyBox = { x = cx, y = top }
end

local function PlaceBox()
    box:ClearAllPoints()
    local pos = ns.db.settings.cdReadyBox
    if type(pos) == "table" and type(pos.x) == "number" and type(pos.y) == "number" then
        box:SetPoint("TOP", UIParent, "BOTTOMLEFT", pos.x, pos.y)
    else
        box:SetPoint("TOP", UIParent, "TOP", 0, -140)
    end
end

local function OpenCooldowns()
    if ns.ShowTab then ns.ShowTab("cd") end
end

local function Dismiss()
    for _, l in ipairs(BoxLines()) do boxDismissed[l.lk] = true end
    if box then box:Hide() end
end

local function LineTooltip(self)
    local l = self.line
    if not l then return end
    GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
    if l.more then
        GameTooltip:AddLine(#l.more .. " more ready")
        for _, m in ipairs(l.more) do
            GameTooltip:AddLine(m.name .. "  " .. CharLabel(m), 1, 1, 1)
        end
        GameTooltip:AddLine("Click: open the Cooldowns view (Characters tab).", 0.7, 0.7, 0.7)
    else
        GameTooltip:AddLine(l.name .. " is ready on " .. CharLabel(l))
        local does, uses = "Click: open the Cooldowns view (Characters tab).", nil
        if ns.CraftCooldownTip then does, uses = ns.CraftCooldownTip(l) end
        GameTooltip:AddLine(does, 1, 1, 1, true)
        if uses then GameTooltip:AddLine(uses, 0.8, 0.8, 0.8, true) end
        GameTooltip:AddLine("Right-click: stop showing " .. l.name .. " for this character here"
            .. " (/poogey cdbox unhide brings it back).", 1, 1, 1, true)
    end
    GameTooltip:AddLine("Drag to move the box.", 0.7, 0.7, 0.7)
    GameTooltip:Show()
end

local function LineClick(self, button)
    if box.dragged then return end
    local l = self.line
    if button == "RightButton" and l and not l.more then
        if type(ns.db.settings.cdReadyIgnore) ~= "table" then ns.db.settings.cdReadyIgnore = {} end
        ns.db.settings.cdReadyIgnore[l.lk] = true
        ns.Print(string.format("%s on %s won't show in the ready box any more. /poogey cdbox unhide brings it back.",
            l.name, CharLabel(l)))
        GameTooltip:Hide()
        ns.RefreshReadyBox()
        return
    end
    if not l or l.more or not ns.CraftCooldown then
        OpenCooldowns()
    elseif button == "LeftButton" and not ns.CooldownRowFresh(self) then
        ns.CraftCooldown(l)
    end
end

local function CreateBox()
    box = CreateFrame("Frame", "PoogeyToolsCdReadyFrame", UIParent,
        BackdropTemplateMixin and "BackdropTemplate" or nil)
    box:SetWidth(230)
    -- LOW keeps it under profession and trade windows if they ever overlap.
    box:SetFrameStrata("LOW")
    box:SetClampedToScreen(true)
    box:SetMovable(true)
    box:EnableMouse(true)
    box:RegisterForDrag("LeftButton")
    local function DragStart()
        box.dragged = true
        box:StartMoving()
    end
    local function DragStop()
        box:StopMovingOrSizing()
        SavePosition(box)
    end
    box:SetScript("OnDragStart", DragStart)
    box:SetScript("OnDragStop", DragStop)
    box:SetScript("OnMouseDown", function() box.dragged = false end)
    box:SetScript("OnMouseUp", function(_, button)
        if not box.dragged and button == "LeftButton" then OpenCooldowns() end
    end)
    box:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Cooldowns ready")
        GameTooltip:AddLine("Click a bright line below to make it; grey ones are on another character. Click here: open the Cooldowns view (Characters tab).", 1, 1, 1, true)
        GameTooltip:AddLine("Drag to move. /poogey cdbox reset puts it back at the top.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    box:SetScript("OnLeave", function() GameTooltip:Hide() end)
    if box.SetBackdrop then
        box:SetBackdrop({
            bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
            edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
            tile = true, tileSize = 16, edgeSize = 16,
            insets = { left = 4, right = 4, top = 4, bottom = 4 },
        })
        box:SetBackdropColor(ns.Skin.Color("window"))
    end

    local title = box:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 10, -9)
    title:SetText("|cff00ff00Cooldowns ready|r")

    local close = CreateFrame("Button", nil, box, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", Dismiss)
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_BOTTOM")
        GameTooltip:AddLine("Close")
        GameTooltip:AddLine("Hide the box until another cooldown becomes ready"
            .. " (or your next login). /poogey cdbox shows it again.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)

    box.rows = {}
    for i = 1, MAX_LINES do
        local b = CreateFrame("Button", nil, box)
        b:SetSize(210, LINE_H)
        b:SetPoint("TOPLEFT", 10, -28 - (i - 1) * LINE_H)
        b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
        b:RegisterForDrag("LeftButton")
        b:SetScript("OnDragStart", DragStart)
        b:SetScript("OnDragStop", DragStop)
        b:SetScript("OnMouseDown", function() box.dragged = false end)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", 2, 0)
        b.text:SetPoint("RIGHT", -2, 0)
        b.text:SetJustifyH("LEFT")
        if b.text.SetWordWrap then b.text:SetWordWrap(false) end   -- one line each; the tooltip has it in full
        b:SetScript("OnClick", LineClick)
        b:SetScript("OnEnter", ns.Safe(function(self)
            LineTooltip(self)
            if ns.CooldownRowEnter then ns.CooldownRowEnter(self) end   -- Salt Shaker only
        end))
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        box.rows[i] = b
    end

    ns.Skin.Panel(box)
    ns.Skin.Close(close)
    ns.Skin.Fonts(box, 1)   -- 1: also the line buttons' text
    PlaceBox()
    box:Hide()
end

local function FillBox(lines)
    local slots = {}
    if #lines > MAX_LINES then
        for i = 1, MAX_LINES - 1 do slots[i] = lines[i] end
        local more = {}
        for i = MAX_LINES, #lines do table.insert(more, lines[i]) end
        slots[MAX_LINES] = { more = more }
    else
        slots = lines
    end
    for i, b in ipairs(box.rows) do
        local l = slots[i]
        -- A line that wasn't here a moment ago ignores clicks briefly, so one
        -- meant for something else doesn't craft.
        if not box:IsShown() or (l and l.lk) ~= (b.line and b.line.lk) then b.freshAt = GetTime() end
        b.line = l
        if l and l.more then
            b.text:SetText("|cffaaaaaa+" .. #l.more .. " more|r")
            b:Show()
        elseif l and l.key ~= ns.CharKey() then
            -- Another character's: a click can't make it from here.
            b.text:SetText("|cff777777" .. l.name .. "  -  " .. ns.CharFullName(l.c, l.key) .. " (log in)|r")
            b:Show()
        elseif l then
            b.text:SetText(l.name .. "  |cffaaaaaa-|r  " .. CharLabel(l))
            b:Show()
        else
            b:Hide()
        end
    end
    box:SetHeight(36 + math.min(#lines, MAX_LINES) * LINE_H)
end

-- Re-reads saved cooldowns and shows, updates or hides the box.
-- force: show it even if it was closed (the /poogey cdbox command).
function ns.RefreshReadyBox(force)
    if not started or not ns.db then return end
    local lines = BoxLines()

    -- Forget closed lines that aren't ready any more, so one that's used and
    -- comes ready again counts as new.
    local current, keys = {}, {}
    for _, l in ipairs(lines) do
        current[l.lk] = true
        table.insert(keys, l.lk)
    end
    for lk in pairs(boxDismissed) do
        if not current[lk] then boxDismissed[lk] = nil end
    end
    if force then wipe(boxDismissed) end

    table.sort(keys)
    local sig = table.concat(keys, ";")
    if sig ~= lastSig then
        lastSig = sig
        if ns.RefreshUI then ns.RefreshUI() end   -- Characters tab / Cooldowns button colour
    end

    local anyNew = false
    for _, l in ipairs(lines) do
        if not boxDismissed[l.lk] then anyNew = true end
    end
    if #lines == 0 or not anyNew or inCombat or not Enabled("readyBox") then
        if box then box:Hide() end
        return
    end
    if not box then CreateBox() end
    FillBox(lines)
    box:Show()
end

-- Refresh shortly after anything that can store a cooldown, so it runs after
-- Cooldowns.lua's own handler. Batched: SPELL_UPDATE_COOLDOWN fires a lot.
local refreshPending = false
local function QueueRefresh()
    if refreshPending or not started then return end
    refreshPending = true
    C_Timer.After(1, ns.Safe(function()
        refreshPending = false
        ns.RefreshReadyBox()
    end))
end
for _, ev in ipairs({ "TRADE_SKILL_UPDATE", "TRADE_SKILL_LIST_UPDATE", "UNIT_SPELLCAST_SUCCEEDED",
    "SPELL_UPDATE_COOLDOWN", "BAG_UPDATE_COOLDOWN" }) do
    ns.On(ev, QueueRefresh)
end

-- Out of the way during fights.
ns.On("PLAYER_REGEN_DISABLED", function()
    inCombat = true
    if box then box:Hide() end
end)
ns.On("PLAYER_REGEN_ENABLED", function()
    inCombat = false
    ns.RefreshReadyBox()
end)

ns.AddCommand("cdbox", "[reset|unhide] show the cooldowns-ready box again", function(arg)
    arg = (arg or ""):lower()
    if arg == "reset" then
        ns.db.settings.cdReadyBox = nil
        if box then PlaceBox() end
        ns.Print("ready box moved back to the top of the screen.")
    elseif arg == "unhide" then
        ns.db.settings.cdReadyIgnore = nil
        ns.Print("every ready cooldown shows in the ready box again.")
    end
    if not Enabled("readyBox") then
        ns.Print("the ready box is turned off in Settings > Alerts and sounds.")
        return
    end
    started = true
    ns.RefreshReadyBox(true)
    if not (box and box:IsShown()) and arg == "" then
        ns.Print(inCombat and "the ready box shows again after combat." or "no cooldowns are ready right now.")
    end
end)

ns.On("PLAYER_LOGIN", function()
    -- Wait for the chat frame and the first cooldown scans to settle.
    C_Timer.After(6, ns.Safe(function()
        -- Start the checks first, so a problem in the box can't stop alerts.
        C_Timer.NewTicker(CHECK_INTERVAL, ns.Safe(CheckReady))
        LoginSummary()
        started = true
        inCombat = InCombatLockdown and InCombatLockdown() or false
        ns.RefreshReadyBox()
    end))
end)
