-- Poogey Raid: window (/praid)
-- Hosts the very same raid screens as Poogey Tools' Group tab (Group.lua,
-- GroupRaid.lua, RaidLootUI.lua): Find people, Whispers, Roster and Loot,
-- the raid strip and test mode. This file only makes the window around
-- them, plus a Crew settings panel with the same switches as Poogey Tools'
-- Settings > Raid crew (ns.CrewSettingsList). Plain frames only: nothing
-- here opens the chat box. Nothing is built while Poogey Tools runs the crew.

local _, ns = ...

local MIN_W, MIN_H = 680, 420
local win, settingsPanel

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        if text then GameTooltip:AddLine(text, 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Settings() return ns.db and ns.db.settings end

local function SavePosition()
    local s = Settings()
    if not s or not win then return end
    local point, _, rel, x, y = win:GetPoint()
    s.raidWindowPos = { point = point, rel = rel, x = x, y = y }
end

---------------------------------------------------------------------------
-- Crew settings: the same rows as Poogey Tools' Settings > Raid crew.
---------------------------------------------------------------------------
local function BuildSettings()
    local p = CreateFrame("Frame", nil, win)
    p:SetPoint("TOPLEFT", 10, -34)
    p:SetPoint("BOTTOMRIGHT", -10, 22)   -- clear of the resize grip
    p:SetFrameStrata("DIALOG")   -- over every screen of the panel below
    p:EnableMouse(true)
    local bg = p:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(0.05, 0.05, 0.07, 0.98)
    bg:SetAllPoints()
    local title = p:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 10, -10)
    title:SetText("Crew settings")
    p.items = {}
    local y = -40
    for _, it in ipairs(ns.CrewSettingsList and ns.CrewSettingsList() or {}) do
        if it.kind == "note" then
            local fs = p:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
            fs:SetPoint("TOPLEFT", 12, y)
            fs:SetPoint("RIGHT", -12, 0)
            fs:SetJustifyH("LEFT")
            fs:SetText(it.label)
            y = y - 34
        elseif it.kind == "row" then
            local label = p:CreateFontString(nil, "OVERLAY", "GameFontNormal")
            label:SetPoint("TOPLEFT", 12, y - 4)
            label:SetText(it.label)
            local box = CreateFrame("EditBox", nil, p, "InputBoxTemplate")
            box:SetAutoFocus(false)
            box:SetSize(360, 20)
            box:SetPoint("TOPLEFT", 70, y)
            box:SetScript("OnEnterPressed", ns.Safe(function(self)
                it.set(self:GetText() or "")
                self:ClearFocus()
                self:SetText(it.get() or "")
            end))
            box:SetScript("OnEscapePressed", function(self)
                self:ClearFocus()
                self:SetText(it.get() or "")
            end)
            Tip(box, it.label, it.tip)
            ns.Skin.Edit(box)
            p.items[#p.items + 1] = function() if not box:HasFocus() then box:SetText(it.get() or "") end end
            y = y - 32
        else
            local c = CreateFrame("CheckButton", nil, p, "UICheckButtonTemplate")
            c:SetSize(24, 24)
            c:SetPoint("TOPLEFT", 8, y)
            local fs = c:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
            fs:SetPoint("LEFT", c, "RIGHT", 4, 0)
            fs:SetPoint("RIGHT", p, "RIGHT", -12, 0)
            fs:SetJustifyH("LEFT")
            fs:SetText(it.label)
            c:SetScript("OnClick", ns.Safe(function(self) it.set(self:GetChecked() and true or false) end))
            Tip(c, it.label, it.tip)
            ns.Skin.Check(c)
            p.items[#p.items + 1] = function() c:SetChecked(it.get() and true or false) end
            y = y - 30
        end
    end
    local done = CreateFrame("Button", nil, p, "UIPanelButtonTemplate")
    done:SetSize(90, 24)
    done:SetPoint("TOPLEFT", 12, y - 8)
    done:SetText("Done")
    done:SetScript("OnClick", function() p:Hide() end)
    Tip(done, "Done", "Back to the raid screens. Changes are saved as you make them.")
    ns.Skin.Button(done)
    p:SetScript("OnShow", function(self) for _, fn in ipairs(self.items) do pcall(fn) end end)
    ns.Skin.Fonts(p, 2)
    p:Hide()
    return p
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Build()
    win = CreateFrame("Frame", "PoogeyRaidWindow", UIParent)
    win:SetSize(760, 540)
    win:SetFrameStrata("HIGH")
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    local s = Settings() or {}
    -- Where it was; the old small window's spot (PoogeyRaidDB.win) the first time.
    local pos = type(s.raidWindowPos) == "table" and s.raidWindowPos
        or (ns.db and type(ns.db.win) == "table" and ns.db.win)
    if pos and type(pos.point) == "string" then
        win:SetPoint(pos.point, UIParent, type(pos.rel) == "string" and pos.rel or pos.point, tonumber(pos.x) or 0, tonumber(pos.y) or 0)
    else
        win:SetPoint("CENTER")
    end
    ns.Skin.DarkBg(win)
    ns.Skin.MakeResizable(win, MIN_W, MIN_H, "raidWindowSize", function() SavePosition() end)
    table.insert(UISpecialFrames, "PoogeyRaidWindow")

    local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 12, -9)
    title:SetText("Poogey Raid")

    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    close:SetScript("OnClick", function() win:Hide() end)
    ns.Skin.Close(close)

    local gear = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    gear:SetSize(110, 22)
    gear:SetPoint("RIGHT", close, "LEFT", -4, 0)
    gear:SetText("Crew settings")
    gear:SetScript("OnClick", ns.Safe(function()
        settingsPanel = settingsPanel or BuildSettings()
        settingsPanel:SetShown(not settingsPanel:IsShown())
    end))
    Tip(gear, "Crew settings", "Your crew's names and what you share with them: the same switches as Poogey Tools' Settings > Raid crew.")
    ns.Skin.Button(gear)

    local content = CreateFrame("Frame", nil, win)
    content:SetPoint("TOPLEFT", 10, -34)
    content:SetPoint("BOTTOMRIGHT", -10, 14)
    if ns.CreateGroupPanel then
        local panel = ns.CreateGroupPanel(content)
        panel:SetPoint("TOPLEFT", content, "TOPLEFT", 0, 0)
        panel:SetPoint("BOTTOMRIGHT", content, "BOTTOMRIGHT", 0, 0)
        panel:Show()
    else
        local fs = content:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
        fs:SetPoint("CENTER")
        fs:SetText("Some files are missing from the PoogeyRaid folder: install it from the PoogeyRaid release zip.")
    end

    -- Redraw once a second while open (ages tick, loot roll countdowns).
    local elapsed = 1
    win:SetScript("OnUpdate", function(_, dt)
        elapsed = elapsed + dt
        if elapsed < 1 then return end
        elapsed = 0
        if ns.RefreshGroupPanel then
            local ok, err = pcall(ns.RefreshGroupPanel)
            if not ok then ns.ReportError(err) end
        end
    end)
    win:SetScript("OnShow", function() elapsed = 1 end)
    ns.Skin.Frame(win)
    ns.Skin.Fonts(win, 1)
    win:Hide()
end

function ns.ToggleWindow()
    if ns.standDown or not ns.db then return end
    if not win then Build() end
    win:SetShown(not win:IsShown())
end

function ns.HideWindow()
    if win then win:Hide() end
end

-- The shared screens ask for "the Group tab": here that's this window.
function ns.ShowTab()
    if ns.standDown or not ns.db then return end
    if not win then Build() end
    win:Show()
end
