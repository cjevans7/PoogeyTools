-- PoogeyTools: Options
-- The entry under Interface Options > AddOns > Poogey Tools, and
-- /poogey settings. The settings themselves are on the main window's
-- Settings tab (Settings.lua); this only points there.

local _, ns = ...

local panel

local function OpenSettings()
    -- Close the game's options window first, or ours opens underneath it.
    for _, name in ipairs({ "SettingsPanel", "InterfaceOptionsFrame", "GameMenuFrame" }) do
        local fr = _G[name]
        if fr and fr.IsShown and fr:IsShown() and not (InCombatLockdown and InCombatLockdown()) then
            local hide = _G.HideUIPanel
            if hide then pcall(hide, fr) else pcall(fr.Hide, fr) end
        end
    end
    if ns.ShowTab then ns.ShowTab("settings") end
    local main = _G.PoogeyToolsFrame   -- in front of Conversations
    if main and main.Raise and main:IsShown() then main:Raise() end
end

local function CreatePanel()
    panel = CreateFrame("Frame")
    panel.name = ns.TITLE

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.TITLE)

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlight")
    note:SetPoint("TOPLEFT", 16, -48)
    note:SetText("Every setting is on the Settings tab of the Poogey Tools window.")

    local open = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
    open:SetSize(220, 24)
    open:SetPoint("TOPLEFT", 16, -76)
    open:SetText("Open Poogey Tools settings")
    open:SetScript("OnClick", ns.Safe(OpenSettings))
    open:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine("Closes this window and opens the Poogey Tools window on its Settings tab (same as /poogey settings).", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    open:SetScript("OnLeave", function() GameTooltip:Hide() end)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
        Settings.RegisterAddOnCategory(category)
        ns.optionsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

ns.On("PLAYER_LOGIN", CreatePanel)

ns.AddCommand("settings", "change anything: messages, sounds, windows, linked accounts and tools", OpenSettings)
