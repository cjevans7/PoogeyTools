-- Poogey Tools: one-click Trade for someone outside your group.
-- Opening a trade needs a unit, and addon code can't target a player. So
-- while your mouse is on the Trade button above the chat, one invisible
-- secure button lies exactly over it: YOUR left click runs the game's own
-- /targetexact on them, then a trade is opened with that target (only if
-- it really is that player).
-- It is parented to UIParent and placed by numbers, never anchored to our
-- windows, so Conversations doesn't become protected. Everything it does
-- is out of combat; in combat the plain button underneath takes the click.
local _, ns = ...

local BUTTON_NAME = "PoogeyToolsTradeClickButton"
local CLICK_GAP = 1      -- seconds: a double-click asks once
local cover              -- the secure button
local owner, armed       -- the Trade button it lies over, and who for
local full               -- their "First-Last"
local atX, atY           -- where the owner was when it was armed
local lastClick, lastName = 0, nil
local ran                -- this click ran the /targetexact lines

local function InCombat() return ns.API.InCombat() and true or false end

-- See the star button in Trade.lua: listen for one of up/down, never both.
local function KeyDown()
    if not GetCVarBool then return false end
    local ok, v = pcall(GetCVarBool, "ActionButtonUseKeyDown")
    return ok and v and true or false
end

local function Norm(s) return (s:lower():gsub("[%s%-]", "")) end

-- "First-Last" for a macro line, or nil when only the first name is known
-- (two people can share one) or it holds anything a macro would read as
-- more than a name.
local function MacroName(name)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) then return nil end
    local f = ns.API.WhisperName(name)
    if type(f) ~= "string" or ns.API.IsSecret(f) or #f > 60 then return nil end
    if f:find("[%c;,%[%]|/@#]") or not f:find("^[^%-%s]+%-.") then return nil end
    return f
end

-- True if your target is the player called `f` ("First-Last"). loose: a
-- target the game shows without any last name may match by first name; only
-- for one /targetexact has just found by full name.
local function TargetIs(f, loose)
    if not (UnitName and UnitIsPlayer) then return false end
    local okP, isP = pcall(UnitIsPlayer, "target")
    if not okP or ns.API.IsSecret(isP) or not isP then return false end
    local ok, n, realm = pcall(UnitName, "target")
    if not ok or ns.API.IsSecret(n) or ns.API.IsSecret(realm) or type(n) ~= "string" or n == "" then return false end
    if type(realm) ~= "string" then realm = "" end
    if Norm(n .. realm) == Norm(f) or Norm(n) == Norm(f) then return true end
    return loose and realm == "" and not n:find("[%s%-]") and n:lower() == f:match("^[^%-]+"):lower()
end

local function Disarm()
    if not cover or InCombat() then return end
    local b = owner
    owner, armed, full = nil, nil, nil
    cover:SetAttribute("type", nil)
    cover:Hide()
    if b and b.UnlockHighlight then b:UnlockHighlight() end
end

-- Right before the game acts on the click: target them, unless they
-- already are your target or a trade is open. /cleartarget first, so
-- whoever is targeted afterwards was found by their full name.
local function PreClick(self)
    ran = nil
    if InCombat() then return end
    self:SetAttribute("type", nil)
    if not full or not owner or owner.tradeName() ~= armed then return end
    if (TradeFrame and TradeFrame:IsShown()) or TargetIs(full) then return end
    if GetTime() - lastClick < CLICK_GAP then return end
    self:SetAttribute("macrotext", "/cleartarget\n/targetexact " .. full
        .. "\n/targetexact " .. full:gsub("%-", " ", 1))
    self:SetAttribute("type", "macro")
    ran = true
end

local function PostClick()
    local name, f = armed, full
    if not name or not f or not owner or owner.tradeName() ~= name then return end
    local now = GetTime()
    if now - lastClick < CLICK_GAP then return end
    lastClick = now
    if (TradeFrame and TradeFrame:IsShown()) or InCombat() then
        ns.TradeWithPlayer(name)   -- says why not
    elseif TargetIs(f, ran) then
        ns.TradeWithPlayer(name, "target")
    else
        ns.Print("couldn't find " .. name .. " nearby: get closer, then click Trade again.")
    end
end

local function Create()
    if cover or InCombat() then return end
    local b = CreateFrame("Button", BUTTON_NAME, UIParent, "SecureActionButtonTemplate")
    b:Hide()
    b:SetFrameStrata("FULLSCREEN")   -- over Conversations, under its right-click menu
    b:SetScript("PreClick", ns.Safe(PreClick))
    b:SetScript("PostClick", ns.Safe(PostClick))
    -- It takes the mouse from the button below, so it shows that one's tooltip.
    b:SetScript("OnEnter", ns.Safe(function()
        local show = owner and owner:GetScript("OnEnter")
        if show then show(owner) end
    end))
    b:SetScript("OnLeave", ns.Safe(function()
        GameTooltip:Hide()
        Disarm()
    end))
    -- The window closed, moved or shows someone else: out of the way (the
    -- button below then arms it again if the mouse is still there).
    b:SetScript("OnUpdate", ns.Safe(function()
        if InCombat() then return end
        if not owner or not owner:IsVisible() or not owner:IsEnabled() or owner.tradeName() ~= armed
                or owner:GetLeft() ~= atX or owner:GetBottom() ~= atY then
            Disarm()
        end
    end))
    cover = b
end

local function Arm(b)
    if InCombat() or (owner == b and cover and cover:IsShown()) then return end
    local name = b.tradeName()
    local f = MacroName(name)
    if not f or not b:IsEnabled() or ns.API.InGroupWith(name) then return end
    Create()
    if not cover then return end
    local x, y, w, h = b:GetLeft(), b:GetBottom(), b:GetWidth(), b:GetHeight()
    if not (x and y and w and h) then return end
    if lastName ~= name then lastClick, lastName = 0, name end   -- the double-click guard is per person
    local scale = b:GetEffectiveScale() / UIParent:GetEffectiveScale()
    owner, armed, full, atX, atY = b, name, f, x, y
    cover:RegisterForClicks(KeyDown() and "LeftButtonDown" or "LeftButtonUp")
    cover:SetAttribute("type", nil)
    cover:ClearAllPoints()
    cover:SetPoint("BOTTOMLEFT", UIParent, "BOTTOMLEFT", x * scale, y * scale)
    cover:SetSize(w * scale, h * scale)
    cover:Show()
    if b.LockHighlight then b:LockHighlight() end
end

-- For Conversations' Trade button: getName() says who it's for right now.
-- Call after the button's own OnEnter is set.
function ns.TradeClickAttach(b, getName)
    b.tradeName = getName
    b:HookScript("OnEnter", ns.Safe(Arm))
end

-- Fires just before the game locks secure buttons for the fight.
ns.On("PLAYER_REGEN_DISABLED", Disarm)
