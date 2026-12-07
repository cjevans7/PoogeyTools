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
function Skin.MakeResizable(frame, minW, minH, sizeKey, onDone)
    frame:SetResizable(true)
    local maxW, maxH = 1600, 1200
    if frame.SetResizeBounds then
        frame:SetResizeBounds(minW, minH, maxW, maxH)
    elseif frame.SetMinResize then
        frame:SetMinResize(minW, minH)
        if frame.SetMaxResize then frame:SetMaxResize(maxW, maxH) end
    end

    local saved = ns.db.settings[sizeKey]
    if type(saved) == "table" and saved[1] and saved[2] then
        frame:SetSize(math.max(minW, saved[1]), math.max(minH, saved[2]))
    end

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
        ns.db.settings[sizeKey] = { math.floor(frame:GetWidth() + 0.5), math.floor(frame:GetHeight() + 0.5) }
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
