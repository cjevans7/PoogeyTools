-- PoogeyTools: QuickChat
-- A small whisper/party box of the addon's own, used on clients with secret
-- values (this one), where opening Blizzard's chat box from addon code breaks
-- it later in dungeons (see api.OpenWhisper in Compat.lua). Clicking a row
-- opens this box on that player instead: type, press Enter, it's sent.
-- Escape, Enter on an empty box, or clicking away closes it. Nothing is saved.

local _, ns = ...

local COLORS = {
    WHISPER = { 1, 0.5, 1 },
    PARTY   = { 0.67, 0.67, 1 },
    RAID    = { 1, 0.5, 0 },
}

local box          -- the frame, made on first use
local chatType, target

local function Short(name)
    return name:match("^[^%-]+") or name
end

-- Sits where the chat edit box normally sits (under the main chat window),
-- or just above Blizzard's box when that one is open.
local function Place(f)
    f:ClearAllPoints()
    local cf = DEFAULT_CHAT_FRAME
    local eb = cf and cf.editBox
    if eb and eb.IsShown and eb:IsShown() then
        f:SetPoint("BOTTOMLEFT", eb, "TOPLEFT", 0, 2)
        f:SetPoint("BOTTOMRIGHT", eb, "TOPRIGHT", 0, 2)
    elseif cf and cf.GetWidth then
        f:SetPoint("TOPLEFT", cf, "BOTTOMLEFT", -5, -4)
        f:SetPoint("TOPRIGHT", cf, "BOTTOMRIGHT", 5, -4)
    else
        f:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", 20, 180)
        f:SetWidth(420)
    end
end

local function Dim(focused)
    if not box then return end
    local c = COLORS[chatType] or COLORS.WHISPER
    local k = focused and 1 or 0.5
    box.label:SetTextColor(c[1] * k, c[2] * k, c[3] * k)
end

local function Send(self)
    local text = strtrim(self:GetText() or "")
    if text == "" then
        box:Hide()
        return
    end
    if text:sub(1, 1) == "/" then
        ns.Print("this box only sends plain messages, not /commands. Press Escape to close it.")
        return
    end
    local ok, err = pcall(ns.API.SendChat, text, chatType, nil, chatType == "WHISPER" and target or nil)
    if not ok then
        ns.Print("couldn't send that: " .. tostring(err))
        return
    end
    self:SetText("")
    box:Hide()
end

local function Make()
    local f = CreateFrame("Frame", nil, UIParent)
    f:SetHeight(26)
    f:SetFrameStrata("DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    ns.Skin.DarkBg(f)
    f:Hide()

    f.label = f:CreateFontString(nil, "OVERLAY")
    f.label:SetFontObject(ChatFontNormal)
    f.label:SetPoint("LEFT", 8, 0)

    local e = CreateFrame("EditBox", nil, f)
    f.edit = e
    e:SetAutoFocus(false)
    e:SetFontObject(ChatFontNormal)
    e:SetMaxLetters(255)
    if e.SetMaxBytes then e:SetMaxBytes(256) end   -- accented letters take two bytes; the game's limit is in bytes
    e:SetPoint("LEFT", f.label, "RIGHT", 4, 0)
    e:SetPoint("RIGHT", -8, 0)
    e:SetHeight(22)
    if e.SetAltArrowKeyMode then e:SetAltArrowKeyMode(false) end
    e:SetScript("OnEnterPressed", ns.Safe(Send))
    e:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        f:Hide()
    end)
    e:SetScript("OnEditFocusGained", function() Dim(true) end)
    -- Losing the keyboard closes it (what you typed stays for the same
    -- person), so it never sits over the game's own chat box or eats keys.
    e:SetScript("OnEditFocusLost", function() f:Hide() end)

    -- A click anywhere on the bar puts the keyboard back in it.
    f:SetScript("OnMouseDown", function() e:SetFocus() end)
    f:SetScript("OnHide", function() e:ClearFocus() end)
    f:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Poogey quick chat", 1, 0.82, 0)
        GameTooltip:AddLine("Type and press Enter to send it to the name on the left. "
            .. "Shift-click a recipe or item to link it. Escape closes it. No /commands.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
    return f
end

-- Shift-clicking a recipe, item or spell puts its link in whichever chat
-- box has the keyboard. The game only knows its own box, so this one asks
-- to be told too (a post-hook: the game's own handling is untouched).
-- Both the old global and the newer ChatFrameUtil one are hooked (older
-- game code calls the global); when one calls the other, the same link
-- arrives twice in the same frame and is only inserted once.
-- Other windows (the recipe basket) can ask to hear about shift-clicked
-- links too: ns.OnInsertLink(fn), fn(text) is called once per click.
local listeners = {}
function ns.OnInsertLink(fn)
    if type(fn) == "function" then listeners[#listeners + 1] = fn end
end

do
    local lastText, lastAt
    local InsertLink = ns.Safe(function(a, b)
        local text = (type(a) == "table") and b or a   -- called as a method or not
        if type(text) ~= "string" or ns.API.IsSecret(text) or text == "" then return end
        local now = GetTime()
        if text == lastText and now == lastAt then return end
        lastText, lastAt = text, now
        for _, fn in ipairs(listeners) do
            local ok, err = pcall(fn, text)
            if not ok then ns.ReportError("shift-click link: " .. tostring(err)) end
        end
        if not box or not box:IsShown() or not box.edit:HasFocus() then return end
        -- A recipe brings its mats cost (TradeMats.lua, not in Poogey Raid).
        if ns.InsertChatLink then ns.InsertChatLink(box.edit, text) else box.edit:Insert(text) end
    end)
    -- Even when the global is the same function, each name gets its own
    -- hook (callers of either name are caught, and neither fires twice).
    if ChatFrameUtil and ChatFrameUtil.InsertLink then
        pcall(hooksecurefunc, ChatFrameUtil, "InsertLink", InsertLink)
    end
    if ChatEdit_InsertLink then pcall(hooksecurefunc, "ChatEdit_InsertLink", InsertLink) end
end

-- Opens (or retargets) the box. chatType "WHISPER" needs a name; "PARTY"
-- and "RAID" don't. Returns true if the box opened.
function ns.QuickChat(kind, name)
    if not COLORS[kind] then return false end
    if kind == "WHISPER" then
        if type(name) ~= "string" or ns.API.IsSecret(name) or name == "" then return false end
    else
        name = nil
    end
    box = box or Make()
    if kind ~= chatType or name ~= target then box.edit:SetText("") end
    chatType, target = kind, name
    if kind == "WHISPER" then
        box.label:SetText("To " .. Short(name) .. ":")
    elseif kind == "PARTY" then
        box.label:SetText("Party:")
    else
        box.label:SetText("Raid:")
    end
    Place(box)
    box:Show()
    box.edit:SetFocus()
    Dim(true)
    return true
end
