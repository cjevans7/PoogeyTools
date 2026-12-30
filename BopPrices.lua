-- PoogeyTools: My BoP prices
-- A small window with one price per enchant for its mats that bind when
-- picked up (buyers can't bring those, so they pay you for yours). Opens
-- from the four mat counts at the top of Conversations, from a right-click
-- on such a recipe in the Recipe sender, or from Settings > Your messages.
-- The list and the prices themselves are in TradeMats.lua (ns.BopEnchants,
-- ns.BopPriceText, ns.SetBopPrice); they go into what buyers are told.

local _, ns = ...

local W, ROW_H, MAX_ROWS = 520, 24, 12   -- more rows than that scroll
local TOP = 62                           -- the title and the two lines under it

local f                 -- the window, made on first use
local rows = {}
local shown = 0         -- how many rows are in use
local sig               -- what the list last drew
local owner             -- the window it was opened from: it closes with that one
local hooked = {}

local function Paint(row)
    local set = ns.BopPriceText(row.recipe) ~= ""
    row.name:SetText(set and row.title or ("|cffff9933" .. row.title .. "|r"))
end

-- Lets go of the box you're typing in, which saves it.
local function SaveOpen()
    for _, row in ipairs(rows) do if row.box:HasFocus() then row.box:ClearFocus() end end
end

function ns.HideBopPrices()
    if not f or not f:IsShown() then return end
    SaveOpen()
    f:Hide()
end

-- Puts the cursor in row i, scrolled into view.
local function FocusRow(i)
    local row = rows[i]
    if not row then return end
    local top, view = (i - 1) * ROW_H, math.min(shown, MAX_ROWS) * ROW_H
    local at = f.scroll:GetVerticalScroll() or 0
    if top < at then
        f.scroll:SetVerticalScroll(top)
    elseif top + ROW_H > at + view then
        f.scroll:SetVerticalScroll(top + ROW_H - view)
    end
    row.box:SetFocus()
    row.box:HighlightText()
end

local function GetRow(i)
    local row = rows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, f.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", 0, -(i - 1) * ROW_H)
    row:EnableMouse(true)
    row.icon = row:CreateTexture(nil, "ARTWORK")
    row.icon:SetSize(18, 18)
    row.icon:SetPoint("LEFT")
    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    row.name:SetPoint("LEFT", row.icon, "RIGHT", 6, 0)
    row.name:SetWidth(170)
    row.name:SetJustifyH("LEFT")
    if row.name.SetWordWrap then row.name:SetWordWrap(false) end

    local eb = CreateFrame("EditBox", nil, row, "InputBoxTemplate")
    row.box = eb
    eb:SetSize(64, 20)
    eb:SetPoint("LEFT", row.name, "RIGHT", 10, 0)
    eb:SetAutoFocus(false)
    eb:SetMaxLetters(20)
    eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)   -- losing focus saves
    eb:SetScript("OnTabPressed", ns.Safe(function()
        local step = IsShiftKeyDown() and -1 or 1
        FocusRow((i - 1 + step) % shown + 1)
    end))
    eb:SetScript("OnEscapePressed", ns.Safe(function(self)   -- leaves the price as it was
        self:SetText(ns.BopPriceText(row.recipe))
        self:ClearFocus()
        ns.HideBopPrices()
    end))
    eb:SetScript("OnEditFocusLost", ns.Safe(function(self)
        self:HighlightText(0, 0)
        local text = self:GetText() or ""
        if not row.recipe or text == ns.BopPriceText(row.recipe) then return end
        if not ns.SetBopPrice(row.recipe, text) then
            ns.Print("can't read \"" .. text .. "\" as a price, so nothing changed. Type gold (10 or 2.5), or like 2g 50s, or free.")
        end
        self:SetText(ns.BopPriceText(row.recipe))
        Paint(row)
    end))

    row.has = row:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    row.has:SetPoint("LEFT", eb, "RIGHT", 10, 0)
    row.has:SetPoint("RIGHT")
    row.has:SetJustifyH("LEFT")
    if row.has.SetWordWrap then row.has:SetWordWrap(false) end

    for _, fr in ipairs({ row, eb }) do
        fr:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_BOTTOMRIGHT")
            GameTooltip:AddLine(row.title or "", 1, 0.82, 0)
            GameTooltip:AddLine("Your mats in it: " .. (row.mats or "") .. ".\n\nWhat you ask for all of those together, on top of the mats "
                .. "from the auction house. Type gold (10 or 2.5), or like 2g 50s. free = no charge. Blank = not set: this recipe goes out "
                .. "without a price.", 1, 1, 1, true)
            GameTooltip:Show()
        end)
        fr:SetScript("OnLeave", function() GameTooltip:Hide() end)
    end
    ns.Skin.Edit(eb)
    ns.Skin.Font(row.name)
    ns.Skin.Font(row.has)
    rows[i] = row
    return row
end

local function Draw()
    -- Never while you type a price: the rows could move under it.
    for _, row in ipairs(rows) do if row.box:HasFocus() then return end end
    local list = ns.BopEnchants()
    local now = {}
    for i, m in ipairs(list) do
        m.icon = ns.BankItemInfo and ns.BankItemInfo(m.id).icon
        now[i] = m.recipe .. ":" .. ns.BopPriceText(m.recipe) .. ":" .. tostring(m.icon) .. ":" .. m.mats
    end
    now = table.concat(now, "|")
    if now == sig then return end
    sig = now
    shown = #list
    for i, m in ipairs(list) do
        local row = GetRow(i)
        row.recipe, row.title, row.mats = m.recipe, m.name, m.mats
        row.icon:SetTexture(m.icon or "Interface\\Icons\\INV_Misc_QuestionMark")
        row.box:SetText(ns.BopPriceText(m.recipe))
        row.has:SetText(m.mats)
        Paint(row)
        row:Show()
    end
    for i = shown + 1, #rows do
        rows[i].recipe = nil
        rows[i]:Hide()
    end
    f.none:SetShown(shown == 0)
    local view = math.max(1, math.min(shown, MAX_ROWS)) * ROW_H
    f.list:SetHeight(math.max(shown, 1) * ROW_H)
    f:SetHeight(TOP + view + 10)
    -- The scroll bar takes room only when there's something to scroll.
    local scrolls = shown > MAX_ROWS
    f.scroll:SetPoint("BOTTOMRIGHT", scrolls and -30 or -10, 10)
    f.list:SetWidth(W - 10 - (scrolls and 30 or 10))
    local bar = _G.PoogeyToolsBopPricesScrollScrollBar
    if bar then bar:SetShown(scrolls) end
    if not scrolls then f.scroll:SetVerticalScroll(0) end
end

local function Build()
    f = CreateFrame("Frame", "PoogeyToolsBopPrices", UIParent)
    f:SetSize(W, 120)
    f:SetFrameStrata("FULLSCREEN")   -- over Conversations and the Recipe sender in it
    if f.SetToplevel then f:SetToplevel(true) end
    f:EnableMouse(true)
    ns.Skin.DarkBg(f):SetVertexColor(ns.Skin.Color("window"))
    ns.Skin.Edge(f, "popEdge")
    f:Hide()
    table.insert(UISpecialFrames, "PoogeyToolsBopPrices")

    local title = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 10, -8)
    title:SetText("My BoP prices")
    ns.Skin.Font(title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", ns.Safe(ns.HideBopPrices))
    close:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Close. Prices you typed are saved.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    close:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Close(close)
    for i, text in ipairs({
        "What you ask for your own mats, per enchant. Enter saves, Tab goes to the next. Orange = no price yet.",
        "Buyers read: (mats ~34g on AH, plus 10g for my Skin of Shadow, for a total of ~44g)",
    }) do
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", 10, -12 - i * 15)
        fs:SetText(text)
        ns.Skin.Font(fs)
    end

    f.scroll = CreateFrame("ScrollFrame", "PoogeyToolsBopPricesScroll", f, "UIPanelScrollFrameTemplate")
    f.scroll:SetPoint("TOPLEFT", 10, -TOP)
    f.scroll:SetPoint("BOTTOMRIGHT", -10, 10)
    f.list = CreateFrame("Frame", nil, f.scroll)
    f.list:SetSize(W - 20, ROW_H)
    f.scroll:SetScrollChild(f.list)
    ns.Skin.Scroll(f.scroll)
    f.none = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.none:SetPoint("TOPLEFT", 10, -TOP - 5)
    f.none:SetText("None found yet: open your Enchanting window once.")
    ns.Skin.Font(f.none)

    f:SetScript("OnHide", ns.Safe(SaveOpen))
    -- Names, icons and newly read recipes turn up a moment later.
    local wait = 0
    f:SetScript("OnUpdate", function(_, dt)
        wait = wait + dt
        if wait < 1 then return end
        wait = 0
        ns.Safe(Draw)()
    end)
end

-- Opens it, or closes it when it's open. from: what you clicked. recipe
-- (optional): opens it with the cursor in that enchant's price instead.
function ns.ToggleBopPrices(from, recipe)
    if not ns.db then return end
    GameTooltip:Hide()
    if f and f:IsShown() and not recipe then ns.HideBopPrices() return end
    if not f then Build() end
    SaveOpen()

    -- Right under the mat counts in Conversations; opened from another
    -- window, over that one (never in the middle of the screen, where it
    -- could cover the Enchanting book).
    local top = from
    while top:GetParent() and top:GetParent() ~= UIParent do top = top:GetParent() end
    owner = top
    f:ClearAllPoints()
    local counts = ns.bopCounts
    local under = counts and counts:IsVisible() and top == counts:GetParent()
    if under then
        f:SetPoint("TOPLEFT", counts, "BOTTOMLEFT", 0, -3)
    else
        f:SetPoint("CENTER", top, "CENTER")
    end
    f:SetClampedToScreen(not under)
    if not hooked[top] then
        hooked[top] = true
        top:HookScript("OnHide", ns.Safe(function(self) if owner == self then ns.HideBopPrices() end end))
    end
    sig = nil
    Draw()
    f:Show()
    f:Raise()
    if not recipe then return end
    for i = 1, shown do
        if rows[i].recipe == recipe then FocusRow(i) return end
    end
end
