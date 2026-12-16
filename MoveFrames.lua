local _, ns = ...

---------------------------------------------------------------------------
-- Movable game windows: drag the game's trade window or your Enchanting
-- window by its top edge to put it anywhere; it opens there from then on.
-- `/poogey resetwindows` puts them back where the game wants them.
--
-- The game lays these windows out itself (left, then the next slot), so a
-- saved spot is put back after it does: when the window shows and when the
-- game re-lays its windows out. Only ever out of combat, and only by
-- numbers on UIParent. Saved as settings.movedFrames =
-- { [window name] = { x, y } } (its top-left corner, UIParent units).
---------------------------------------------------------------------------
local FRAMES = { "TradeFrame", "TradeSkillFrame", "CraftFrame", "ProfessionsFrame" }
local LABEL = { TradeFrame = "trade window", TradeSkillFrame = "Enchanting window",
    CraftFrame = "Enchanting window", ProfessionsFrame = "Enchanting window" }
local HANDLE_H = 24                 -- the draggable strip along the top
local set = {}                      -- [frame] = true once it has a handle
local moving
local origStrata = {}               -- [frame] = its strata before Conversations raised it

local function InCombat()
    return InCombatLockdown and InCombatLockdown() and true or false
end

local function Saved()
    if not (ns.db and type(ns.db.settings) == "table") then return nil end
    local s = ns.db.settings
    if type(s.movedFrames) ~= "table" then s.movedFrames = {} end
    return s.movedFrames
end

-- Puts a window back at its saved spot, if it has one. Out of combat only.
-- While Conversations is open, the trade window goes into its right column
-- instead (ns.ChatsTradeSpot), raised above it; back to normal after.
local function Apply(fr, name)
    if InCombat() or moving == fr or not fr:IsShown() then return end
    local saved = Saved()
    local p = saved and saved[name]
    local x, y = type(p) == "table" and tonumber(p[1]), type(p) == "table" and tonumber(p[2])
    local dockLevel
    if name == "TradeFrame" and ns.ChatsTradeSpot then
        local dx, dy, lvl = ns.ChatsTradeSpot()
        if dx and dy then x, y, dockLevel = dx, dy, lvl end
    end
    if name == "TradeFrame" then
        if dockLevel then
            origStrata[fr] = origStrata[fr] or fr:GetFrameStrata()
            pcall(fr.SetFrameStrata, fr, "FULLSCREEN_DIALOG")   -- clicks on Conversations can't bury it
            pcall(fr.SetFrameLevel, fr, dockLevel + 20)
        elseif origStrata[fr] then
            pcall(fr.SetFrameStrata, fr, origStrata[fr])
            origStrata[fr] = nil
        end
    end
    if not (x and y) then return end
    -- Saved in UIParent units; offsets are in the window's own scale.
    local s = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    if not s or s <= 0 then s = 1 end
    local ok = pcall(function()
        fr:ClearAllPoints()
        fr:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / s, y / s)
    end)
    -- The enchant popup and mats panel follow the trade window's spot.
    if ok and name == "TradeFrame" and ns.RefreshEnchantPopup then ns.RefreshEnchantPopup() end
    if not ok then
        -- Never leave it with no position (it would vanish): forget the
        -- spot and let the game place it again.
        if not dockLevel then saved[name] = nil end
        if type(UpdateUIPanelPositions) == "function" then pcall(UpdateUIPanelPositions, fr) end
        ns.Print("the game wouldn't let me move your " .. (LABEL[name] or name)
            .. ", so it's back in its normal spot.")
    end
end

local function ApplyAll()
    for _, name in ipairs(FRAMES) do
        local fr = _G[name]
        if set[fr] then Apply(fr, name) end
    end
end

-- Saves the window's top-left corner in UIParent units.
local function Save(fr, name)
    local l, t = fr:GetLeft(), fr:GetTop()
    local saved = Saved()
    if not (l and t and saved) then return end
    local s = fr:GetEffectiveScale() / UIParent:GetEffectiveScale()
    saved[name] = { l * s, t * s }
end

-- A see-through strip over the window's top edge (left of its close
-- button). Dragging it moves the window; it's the only thing it does.
local function Setup(name)
    local fr = _G[name]
    if type(fr) ~= "table" or set[fr] or not fr.GetObjectType then return end
    if InCombat() then return end
    set[fr] = true
    local ok = pcall(function()
        fr:SetMovable(true)
        if fr.SetClampedToScreen then fr:SetClampedToScreen(true) end
    end)
    if not ok then return end
    local h = CreateFrame("Frame", nil, fr)
    h:SetPoint("TOPLEFT", fr, "TOPLEFT", 60, 0)
    h:SetPoint("TOPRIGHT", fr, "TOPRIGHT", -40, 0)
    h:SetHeight(HANDLE_H)
    h:SetFrameLevel(fr:GetFrameLevel() + 20)
    h:EnableMouse(true)
    h:SetScript("OnMouseDown", ns.Safe(function(_, button)
        if button ~= "LeftButton" or InCombat() then return end
        if name == "TradeFrame" and ns.ChatsTradeSpot and ns.ChatsTradeSpot() then return end   -- docked in Conversations
        if pcall(fr.StartMoving, fr) then moving = fr end
    end))
    h:SetScript("OnMouseUp", ns.Safe(function()
        if moving ~= fr then return end
        moving = nil
        pcall(fr.StopMovingOrSizing, fr)
        pcall(fr.SetUserPlaced, fr, false)  -- the addon keeps the spot, not the game
        Save(fr, name)
        Apply(fr, name)     -- pinned to UIParent by numbers, like when it opens
    end))
    h:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Drag to move the " .. (LABEL[name] or name)
            .. ". It opens there from now on (Poogey Tools).", 1, 1, 1, true)
        GameTooltip:AddLine("/poogey resetwindows puts it back.", 0.5, 0.8, 1, true)
        GameTooltip:Show()
    end)
    h:SetScript("OnLeave", function() GameTooltip:Hide() end)
    -- Closed mid-drag (they cancelled the trade): stop moving, keep the old spot.
    fr:HookScript("OnHide", ns.Safe(function()
        if moving == fr then
            moving = nil
            pcall(fr.StopMovingOrSizing, fr)
            pcall(fr.SetUserPlaced, fr, false)
        end
    end))
    -- The game places it as it shows: put it back right after.
    fr:HookScript("OnShow", ns.Safe(function()
        C_Timer.After(0, ns.Safe(function() Apply(fr, name) end))
    end))
end

local hooked
local function SetupAll()
    for _, name in ipairs(FRAMES) do Setup(name) end
    -- The game re-lays its windows out when another opens or closes.
    if not hooked and type(UpdateUIPanelPositions) == "function" and hooksecurefunc then
        hooked = true
        hooksecurefunc("UpdateUIPanelPositions", function()
            if not InCombat() then ns.Call(ApplyAll) end
        end)
    end
    ApplyAll()
end

-- The trade window exists from the start; the Enchanting window only once
-- you've opened a profession.
for _, ev in ipairs({ "PLAYER_LOGIN", "TRADE_SHOW", "TRADE_SKILL_SHOW", "CRAFT_SHOW", "ADDON_LOADED" }) do
    ns.On(ev, SetupAll)
end
ns.On("PLAYER_REGEN_ENABLED", ApplyAll)

-- What the mover sees, for bug reports: /poogey windows
ns.AddCommand("windows", "show which game windows can be dragged (for bug reports)", function()
    SetupAll()
    local saved = Saved() or {}
    for _, name in ipairs(FRAMES) do
        local fr = _G[name]
        if type(fr) ~= "table" or not fr.GetObjectType then
            ns.Print(name .. ": not loaded")
        else
            local function B(f)
                local ok, v = pcall(f, fr)
                return ok and tostring(v) or "?"
            end
            ns.Print(string.format("%s: shown=%s protected=%s movable=%s handle=%s saved=%s",
                name, B(fr.IsShown), B(fr.IsProtected), B(fr.IsMovable), tostring(set[fr] == true),
                tostring(saved[name] ~= nil)))
        end
    end
end)

ns.AddCommand("resetwindows", "put the trade and Enchanting windows back where the game puts them", function()
    if ns.db and type(ns.db.settings) == "table" then ns.db.settings.movedFrames = nil end
    ns.Print("trade and Enchanting windows go back to the game's spots the next time they open.")
end)
