-- PoogeyTools: Skin
-- Borrows atrocityEssentials' skinning API (when it's installed) so our
-- windows match the rest of the UI: flat dark panels, 1px borders, the
-- theme font and accent colour. Without it everything keeps the standard
-- Blizzard look. Every call is wrapped so a change on their side can't
-- break our windows; the worst case is an unskinned widget.

local _, ns = ...

local Skin = {}
ns.Skin = Skin

local function API()
    local ae = _G.atrocityEssentials
    return ae and ae.NS and ae.NS.Skins
end

function Skin.Active()
    return API() ~= nil
end

local function Call(fnName, ...)
    local S = API()
    local fn = S and S[fnName]
    if not fn then return end
    local ok, err = pcall(fn, ...)
    if not ok and ns.ReportError then ns.ReportError("skin " .. fnName .. ": " .. tostring(err)) end
end

function Skin.Frame(frame) Call("Frame", frame) end
function Skin.Button(button) Call("Button", button) end
function Skin.Close(button) Call("CloseButton", button) end
function Skin.Check(check) Call("CheckBox", check) end
function Skin.Edit(editbox) Call("EditBox", editbox) end
function Skin.Font(fs, size) Call("SetFont", fs, size) end
function Skin.Row(row) Call("RowHover", row) end
function Skin.Fonts(frame, depth) Call("FontStringsDeep", frame, nil, nil, depth or 3) end

-- A flat panel (the floating window): drops the tooltip-style border.
function Skin.Panel(frame)
    if not API() then return end
    if frame.SetBackdrop then pcall(frame.SetBackdrop, frame, nil) end
    Call("Template", frame, "Window")
end

-- UIPanelScrollFrameTemplate scroll bars live at <name>ScrollBar.
function Skin.Scroll(scrollFrame)
    local name = scrollFrame and scrollFrame:GetName()
    local bar = scrollFrame and (scrollFrame.ScrollBar or (name and _G[name .. "ScrollBar"]))
    if bar then Call("ScrollBar", bar) end
end

-- Drag-to-resize grip in the bottom-right corner. The size is saved in
-- settings[sizeKey]; onDone runs after each resize (to save position too,
-- since sizing can re-anchor the frame).
function Skin.ResizeMode(frame, minW, minH, sizeKey, defaultW, defaultH)
    frame.poogeySizeKey = sizeKey
    local maxW, maxH = 1600, 1200
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    elseif frame.SetMinResize then
        frame:SetMinResize(minW, minH)
        if frame.SetMaxResize then frame:SetMaxResize(maxW, maxH) end
    end

    local saved = ns.db.settings[sizeKey]
    local w = type(saved) == "table" and tonumber(saved[1]) or defaultW
    local h = type(saved) == "table" and tonumber(saved[2]) or defaultH
    if w and h then
        frame:SetSize(math.min(maxW, math.max(minW, w)), math.min(maxH, math.max(minH, h)))
    end
end

function Skin.MakeResizable(frame, minW, minH, sizeKey, onDone)
    frame:SetResizable(true)
    Skin.ResizeMode(frame, minW, minH, sizeKey)
    local grip = CreateFrame("Button", nil, frame)
    grip:SetSize(16, 16)
    grip:SetPoint("BOTTOMRIGHT", -3, 3)
    grip:SetFrameLevel(frame:GetFrameLevel() + 20)
    grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
    grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
    grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
    grip:SetScript("OnMouseDown", function() frame:StartSizing("BOTTOMRIGHT") end)
    grip:SetScript("OnMouseUp", function()
        frame:StopMovingOrSizing()
        ns.db.settings[frame.poogeySizeKey] = { math.floor(frame:GetWidth() + 0.5), math.floor(frame:GetHeight() + 0.5) }
        if onDone then onDone(frame) end
    end)
    frame.resizeGrip = grip
    return grip
end

-- Selected state for tab-style buttons. Skinned: an accent wash and the
-- button stays clickable. Unskinned: the old disabled look.
function Skin.SetSelected(button, selected)
    local S = API()
    if not S then
        if selected then button:Disable() else button:Enable() end
        return
    end
    button:Enable()
    local tex = button.poogeySel
    if not tex then
        tex = button:CreateTexture(nil, "ARTWORK")
        tex:SetTexture("Interface\\Buttons\\WHITE8x8")
        local anchor = (S.GetBackdrop and S.GetBackdrop(button)) or button
        tex:SetPoint("TOPLEFT", anchor, "TOPLEFT", 1, -1)
        tex:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -1, 1)
        button.poogeySel = tex
    end
    local brand = (S.palette and S.palette.brand) or { 0.451, 0.506, 1.0 }
    local alpha = (S.palette and S.palette.selectedA) or 0.35
    tex:SetVertexColor(brand[1], brand[2], brand[3], alpha)
    tex:SetShown(selected)
end

-- Shared sizes, so every tab's tiles and list rows match.
Skin.ROW_H = 20                       -- list rows (Trade's button rows are taller)
Skin.TILE_W, Skin.TILE_H, Skin.TILE_GAP = 130, 28, 6

-- A stat tile: a faint box with a coloured edge, a big number and a grey
-- label after it. Set the number with tile.num:SetText(). accent = edge
-- colour {r, g, b} (default gold). The caller places it (SetPoint) and
-- adds a tooltip if it wants one.
function Skin.Tile(parent, label, accent)
    local a = accent or { 0.9, 0.75, 0.3 }
    local t = CreateFrame("Frame", nil, parent)
    t:SetSize(Skin.TILE_W, Skin.TILE_H)
    t:EnableMouse(true)
    t.bg = t:CreateTexture(nil, "BACKGROUND")
    t.bg:SetAllPoints()
    t.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    t.bg:SetVertexColor(1, 1, 1, 0.06)
    t.line = t:CreateTexture(nil, "BORDER")
    t.line:SetTexture("Interface\\Buttons\\WHITE8x8")
    t.line:SetVertexColor(a[1], a[2], a[3], 0.7)
    t.line:SetWidth(2)
    t.line:SetPoint("TOPLEFT")
    t.line:SetPoint("BOTTOMLEFT")
    t.num = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightLarge")
    t.num:SetPoint("LEFT", 8, 0)
    t.num:SetJustifyH("LEFT")
    if t.num.SetWordWrap then t.num:SetWordWrap(false) end
    t.label = t:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    t.label:SetPoint("LEFT", t.num, "RIGHT", 5, -1)
    t.label:SetPoint("RIGHT", t, "RIGHT", -4, -1)
    t.label:SetJustifyH("LEFT")
    if t.label.SetWordWrap then t.label:SetWordWrap(false) end
    t.label:SetTextColor(0.6, 0.6, 0.6)
    t.label:SetText(label or "")
    Skin.Font(t.label)
    Skin.Font(t.num, 16)
    return t
end

-- A small down arrow drawn after skinning, independent of font coverage.
function Skin.ChoiceButton(button)
    local label = button:GetFontString()
    if label then
        label:SetWidth(button:GetWidth() - 22)
        if label.SetWordWrap then label:SetWordWrap(false) end
    end
    for i = 0, 3 do
        local line = button:CreateTexture(nil, "OVERLAY")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetVertexColor(1, 0.82, 0.35, 1)
        line:SetSize(7 - 2 * i, 1)
        line:SetPoint("CENTER", button, "RIGHT", -9, 1 - i)
    end
end

-- One shared picker. Rows are { label, value, selected }; values may be nil
-- for "All". The owner and any open menu go away together on tab changes.
local picker
local PAGE = 9
local function DrawChoices(offset)
    GameTooltip:Hide()
    local p = picker
    if type(p.items) ~= "table" then p.items = {} end
    p.offset = math.max(0, math.min(offset, #p.items - PAGE))
    for i, row in ipairs(p.rows) do
        local item = p.items[p.offset + i]
        row:SetShown(item ~= nil)
        if item then
            row:SetText((item[3] and "|cffffd100> |r" or "") .. item[1])
        end
    end
    p.range:SetText((p.offset + 1) .. " - " .. math.min(#p.items, p.offset + PAGE) .. " / " .. #p.items)
end

local function MakePicker()
    local p = CreateFrame("Frame", "PoogeyToolsChoices", UIParent)
    p:Hide()
    p:SetFrameStrata("FULLSCREEN_DIALOG")
    p:SetAllPoints(UIParent)
    p:EnableMouse(true)
    p:SetScript("OnMouseDown", function(self) self:Hide() end)
    table.insert(UISpecialFrames, "PoogeyToolsChoices")
    local box = CreateFrame("Frame", nil, p)
    p.box, p.rows = box, {}
    box:SetClampedToScreen(true)
    box:EnableMouse(true)
    box:EnableMouseWheel(true)
    box:SetScript("OnMouseWheel", ns.Safe(function(_, delta) DrawChoices(p.offset - delta) end))
    Skin.DarkBg(box):SetVertexColor(0.05, 0.05, 0.07, 1)
    local function Button(x, y, width, label, tip, click)
        local b = CreateFrame("Button", nil, box, "UIPanelButtonTemplate")
        b:SetSize(width, 22)
        b:SetPoint("TOPLEFT", x, y)
        b:SetText(label)
        b:SetScript("OnClick", ns.Safe(click))
        b:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(tip or ("Choose " .. self:GetText()))
            GameTooltip:Show()
        end)
        b:SetScript("OnLeave", function() GameTooltip:Hide() end)
        Skin.Button(b)
        return b
    end
    for i = 1, PAGE do
        p.rows[i] = Button(4, -4 - (i - 1) * 24, 212, "", nil, function()
            local item, choose = p.items and p.items[p.offset + i], p.choose
            p:Hide()
            if item then choose(item[2]) end
        end)
        -- A long line (a full name and more) is cut inside its button.
        local fs = p.rows[i]:GetFontString()
        if fs then
            fs:SetWidth(202)
            if fs.SetWordWrap then fs:SetWordWrap(false) end
        end
    end
    local y = -4 - PAGE * 24
    p.prev = Button(4, y, 54, "Prev", "Previous choices", function() DrawChoices(p.offset - PAGE) end)
    p.next = Button(162, y, 54, "Next", "More choices", function() DrawChoices(p.offset + PAGE) end)
    p.range = box:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    p.range:SetPoint("TOP", 0, y - 5)
    Skin.Font(p.range)
    p:SetScript("OnHide", function()
        GameTooltip:Hide()
        p.owner, p.items, p.choose = nil, nil, nil
        if p:IsShown() then p:Hide() end   -- UIParent was hidden (Alt+Z)
    end)
    return p
end

function Skin.Choose(owner, items, choose)
    if #items == 0 then return end
    picker = picker or MakePicker()
    local p = picker
    GameTooltip:Hide()
    if not owner.poogeyChoiceHook then
        owner.poogeyChoiceHook = true
        owner:HookScript("OnHide", function(self) if p.owner == self then p:Hide() end end)
    end
    p.owner, p.items, p.choose = owner, items, choose
    local pages = #items > PAGE
    p.prev:SetShown(pages)
    p.next:SetShown(pages)
    p.range:SetShown(pages)
    local h = 6 + math.min(#items, PAGE) * 24 + (pages and 24 or 0)
    p.box:SetSize(220, h)
    p.box:ClearAllPoints()
    if (owner:GetBottom() or 0) >= h then
        p.box:SetPoint("TOPLEFT", owner, "BOTTOMLEFT")
    else
        p.box:SetPoint("BOTTOMLEFT", owner, "TOPLEFT")
    end
    local first = 1
    for i, item in ipairs(items) do if item[3] then first = i end end
    DrawChoices(math.floor((first - 1) / PAGE) * PAGE)
    p:Show()
end

-- The solid dark panel background used on every tab.
function Skin.DarkBg(frame)
    local bg = frame:CreateTexture(nil, "BACKGROUND")
    bg:SetTexture("Interface\\Buttons\\WHITE8x8")
    bg:SetVertexColor(0.05, 0.05, 0.07, 0.92)
    bg:SetAllPoints()
    return bg
end
