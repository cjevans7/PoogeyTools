-- PoogeyTools: Skin
-- Borrows atrocityEssentials' skinning API (when it's installed) so our
-- windows match the rest of the UI: flat dark panels, 1px borders, the
-- theme font and accent colour. Without it everything keeps the standard
-- Blizzard look. Every call is wrapped so a change on their side can't
-- break our windows; the worst case is an unskinned widget.

local _, ns = ...

local Skin = {}
ns.Skin = Skin

-- The addon's own colours, in one place: near-black neutral panels and
-- off-white text, so our windows sit next to an atrocityUI setup. Yellow,
-- green and red are kept for things that mean something.
local THEME = {
    window  = { 0.039, 0.039, 0.047 },   -- behind everything in a window
    panel   = { 0.020, 0.020, 0.024 },   -- lists, chat and boxes inside it
    control = { 0.075, 0.075, 0.082 },   -- tiles, menus and pickers
    edge    = { 0.125, 0.125, 0.137 },   -- 1px line around a panel
    popEdge = { 0.200, 0.200, 0.220 },   -- the same around menus on top of a window
    text    = { 0.914, 0.922, 0.945 },
}

-- r, g, b, a for SetVertexColor / SetBackdropColor / SetTextColor.
function Skin.Color(kind, alpha)
    local c = THEME[kind] or THEME.window
    return c[1], c[2], c[3], alpha or 1
end

-- Heading fonts: the game's own, in off-white instead of yellow. These are
-- font names, for CreateFontString; the plain game fonts if they can't be made.
local function HeadFont(name, base)
    if not CreateFont or not _G[base] then return base end
    local ok = pcall(function()
        local font = _G[name] or CreateFont(name)
        font:SetFontObject(_G[base])
        font:SetTextColor(Skin.Color("text"))
    end)
    return ok and _G[name] and name or base
end
Skin.HEAD = HeadFont("PoogeyToolsHead", "GameFontNormal")
Skin.HEAD_SMALL = HeadFont("PoogeyToolsHeadSmall", "GameFontNormalSmall")
Skin.HEAD_LARGE = HeadFont("PoogeyToolsHeadLarge", "GameFontNormalLarge")

-- A 1px line around a frame. Returns the four sides.
function Skin.Edge(frame, kind)
    local sides = {}
    for i, s in ipairs({ { "TOPLEFT", "TOPRIGHT" }, { "BOTTOMLEFT", "BOTTOMRIGHT" },
            { "TOPLEFT", "BOTTOMLEFT" }, { "TOPRIGHT", "BOTTOMRIGHT" } }) do
        local t = frame:CreateTexture(nil, "BORDER")
        t:SetTexture("Interface\\Buttons\\WHITE8x8")
        t:SetVertexColor(Skin.Color(kind or "edge"))
        t:SetPoint(s[1])
        t:SetPoint(s[2])
        if i <= 2 then t:SetHeight(1) else t:SetWidth(1) end
        sides[i] = t
    end
    return sides
end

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

-- Their window fill is see-through; ours stays solid. Made after skinning,
-- which strips the frame's own textures. The 1px gap leaves their border.
local function Solid(frame)
    if frame.poogeySolid then return end
    local t = frame:CreateTexture(nil, "BACKGROUND", nil, -8)
    t:SetTexture("Interface\\Buttons\\WHITE8x8")
    t:SetVertexColor(Skin.Color("window"))
    t:SetPoint("TOPLEFT", 1, -1)
    t:SetPoint("BOTTOMRIGHT", -1, 1)
    frame.poogeySolid = t
end

function Skin.Frame(frame)
    Call("Frame", frame)
    if not API() then return end
    Solid(frame)
    if type(frame.TitleText) == "table" then frame.TitleText:SetTextColor(Skin.Color("text")) end
end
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
    Solid(frame)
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

-- Selected state for tab-style buttons. Skinned: a light wash with an accent
-- line under it, and the button stays clickable. Unskinned: the old disabled look.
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
        tex:SetVertexColor(1, 1, 1, 0.12)
        button.poogeySel = tex
        local line = button:CreateTexture(nil, "OVERLAY")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetPoint("BOTTOMLEFT", anchor, "BOTTOMLEFT", 1, 1)
        line:SetPoint("BOTTOMRIGHT", anchor, "BOTTOMRIGHT", -1, 1)
        line:SetHeight(2)
        button.poogeySelLine = line
    end
    local brand = (S.palette and S.palette.brand) or { 0.451, 0.506, 1.0 }
    button.poogeySelLine:SetVertexColor(brand[1], brand[2], brand[3], 1)
    tex:SetShown(selected)
    button.poogeySelLine:SetShown(selected)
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
    t.bg:SetVertexColor(Skin.Color("control"))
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
    Skin.DarkBg(box):SetVertexColor(Skin.Color("control"))
    Skin.Edge(box, "popEdge")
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
    bg:SetVertexColor(Skin.Color("window"))
    bg:SetAllPoints()
    return bg
end
