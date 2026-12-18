-- Poogey Raid: window (/praid)
-- One small window: who's in your crew (and connected), the share switch,
-- and every player someone in the crew whispered in the last 2 hours with
-- how they answered. Plain frames only: nothing here opens the chat box.

local _, ns = ...

local ROWS = 18
local ROW_H = 16
local win

local function Tip(frame, title, text)
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local STATUS_COLOR = { ["said yes"] = "40ff40", ["said no"] = "ff6060", joined = "40ff40", invited = "66ccff",
    answered = "ffd100", whispered = "aaaaaa" }

local function Ago(t)
    local d = math.max(0, time() - (t or 0))
    if d < 60 then return "now" end
    if d < 3600 then return math.floor(d / 60) .. "m" end
    return math.floor(d / 3600) .. "h"
end

local function SavePosition()
    local db = ns.DB and ns.DB()
    if not db or not win then return end
    local point, _, rel, x, y = win:GetPoint(1)
    db.win = { point = point, rel = rel, x = x, y = y }
end

local function Refresh()
    if not win or not win:IsShown() then return end
    local members = ns.CrewMembers and ns.CrewMembers() or {}
    if #members == 0 then
        win.crew:SetText("|cff999999No crew yet. Type /praid add <name> for each friend (they add you too).|r")
    else
        local parts = {}
        for _, m in ipairs(members) do
            parts[#parts + 1] = (m.online and "|cff40ff40" or "|cff999999") .. m.name .. "|r"
        end
        local crewName = ns.CrewName and ns.CrewName()
        win.crew:SetText((crewName and ("|cffffd100" .. crewName .. "|r") or "Crew") .. ": " .. table.concat(parts, ", "))
    end
    win.share:SetChecked(ns.CrewSharing and ns.CrewSharing() or false)
    local list = ns.CrewList and ns.CrewList() or {}
    for i = 1, ROWS do
        local row, e = win.rows[i], list[i]
        if e then
            row.name:SetText(e.name)
            row.by:SetText(e.mine and "|cff66ccffyou|r" or e.by)
            row.ago:SetText(Ago(e.at))
            row.status:SetText("|cff" .. (STATUS_COLOR[e.status] or "ffffff") .. e.status .. "|r")
            row:Show()
        else
            row:Hide()
        end
    end
    win.empty:SetShown(#list == 0)
    win.more:SetText(#list > ROWS and ("+" .. (#list - ROWS) .. " more") or "")
end

local function Build()
    win = CreateFrame("Frame", "PoogeyRaidWindow", UIParent)
    win:SetSize(360, 120 + ROWS * ROW_H)
    win:SetFrameStrata("MEDIUM")
    win:SetMovable(true)
    win:EnableMouse(true)
    win:SetClampedToScreen(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        SavePosition()
    end)
    local db = ns.DB and ns.DB()
    local pos = db and type(db.win) == "table" and db.win
    if pos and type(pos.point) == "string" then
        win:SetPoint(pos.point, UIParent, pos.rel or pos.point, tonumber(pos.x) or 0, tonumber(pos.y) or 0)
    else
        win:SetPoint("CENTER")
    end
    local bg = win:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(0.06, 0.06, 0.08, 0.95)
    bg:SetAllPoints()
    local top = win:CreateTexture(nil, "BORDER")
    top:SetTexture("Interface\\Buttons\\WHITE8x8")
    top:SetVertexColor(1, 0.82, 0, 0.5)
    top:SetHeight(1)
    top:SetPoint("TOPLEFT", 0, -26)
    top:SetPoint("TOPRIGHT", 0, -26)

    local title = Text(win, "GameFontNormal")
    title:SetPoint("TOPLEFT", 8, -8)
    title:SetText("Poogey Raid: who's been asked")
    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetPoint("TOPRIGHT", 2, 2)
    Tip(close, "Close", "Closes this window (Escape works too). /praid opens it again.")

    win.crew = Text(win)
    win.crew:SetPoint("TOPLEFT", 8, -32)
    win.crew:SetPoint("TOPRIGHT", -8, -32)

    win.share = CreateFrame("CheckButton", nil, win, "UICheckButtonTemplate")
    win.share:SetSize(22, 22)
    win.share:SetPoint("TOPLEFT", 4, -46)
    local shareText = Text(win)
    shareText:SetPoint("LEFT", win.share, "RIGHT", 2, 0)
    shareText:SetText("Share who I whisper with my crew")
    win.share:SetScript("OnClick", ns.Safe(function(self)
        if ns.CrewSetSharing then ns.CrewSetSharing(self:GetChecked() and true or false) end
        Refresh()
    end))
    Tip(win.share, "Share who I whisper",
        "On: your crew sees who you whispered in the last 2 hours and whether they said yes or no. What you said is never shared. "
            .. "Whispers to your crew aren't counted.")

    local clear = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
    clear:SetSize(90, 20)
    clear:SetPoint("TOPRIGHT", -8, -47)
    clear:SetText("Forget mine")
    clear:SetScript("OnClick", ns.Safe(function()
        if ns.CrewClearMine then ns.CrewClearMine() end
        Refresh()
    end))
    Tip(clear, "Forget mine", "Removes the players YOU whispered from this list, here and on your crew's screens.")

    local header = Text(win, "GameFontNormalSmall")
    header:SetPoint("TOPLEFT", 8, -74)
    header:SetText("Player                     Asked by        When   Answer")

    win.rows = {}
    for i = 1, ROWS do
        local row = CreateFrame("Frame", nil, win)
        row:SetHeight(ROW_H)
        row:SetPoint("TOPLEFT", 6, -88 - (i - 1) * ROW_H)
        row:SetPoint("TOPRIGHT", -6, -88 - (i - 1) * ROW_H)
        row.name = Text(row)
        row.name:SetPoint("LEFT", 2, 0)
        row.name:SetWidth(120)
        row.by = Text(row)
        row.by:SetPoint("LEFT", row.name, "RIGHT", 4, 0)
        row.by:SetWidth(90)
        row.ago = Text(row)
        row.ago:SetPoint("LEFT", row.by, "RIGHT", 4, 0)
        row.ago:SetWidth(40)
        row.status = Text(row)
        row.status:SetPoint("LEFT", row.ago, "RIGHT", 4, 0)
        row.status:SetPoint("RIGHT", -2, 0)
        win.rows[i] = row
    end
    win.empty = Text(win)
    win.empty:SetPoint("TOPLEFT", 8, -92)
    win.empty:SetPoint("TOPRIGHT", -8, -92)
    win.empty:SetText("|cff999999Nobody yet. When you or your crew whisper someone, they show up here for 2 hours.|r")
    if win.empty.SetWordWrap then win.empty:SetWordWrap(true) end
    win.more = Text(win)
    win.more:SetPoint("BOTTOMLEFT", 8, 8)

    win:SetScript("OnShow", ns.Safe(Refresh))
    local elapsed = 0
    win:SetScript("OnUpdate", ns.Safe(function(_, dt)
        elapsed = elapsed + dt
        if elapsed >= 20 then   -- ages tick
            elapsed = 0
            Refresh()
        end
    end))
    table.insert(UISpecialFrames, "PoogeyRaidWindow")
    win:Hide()
end

function ns.ToggleWindow()
    if not win then Build() end
    if win:IsShown() then win:Hide() else win:Show() end
end

function ns.CrewChanged()
    Refresh()
end
