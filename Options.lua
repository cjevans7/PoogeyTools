-- PoogeyTools: Options panel
-- Found under Interface Options > AddOns > Poogey Tools, or via /poogey config.

local _, ns = ...

local panel, charScroll, charContent
local charRows = {}
local checkboxes = {}
local realmCheck

---------------------------------------------------------------------------
-- Widgets
---------------------------------------------------------------------------
local function CreateCheck(parent, label, getter, setter)
    local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
    cb:SetSize(24, 24)
    local text = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    text:SetPoint("LEFT", cb, "RIGHT", 4, 0)
    text:SetText(label)
    cb.label = text
    cb.getter = getter
    cb:SetScript("OnClick", function(self)
        setter(self:GetChecked() and true or false)
        if ns.RefreshUI then ns.RefreshUI() end
    end)
    table.insert(checkboxes, cb)
    return cb
end

-- A setting that defaults to on (nil counts as on).
local function OnByDefault(key)
    return function() return ns.db.settings[key] ~= false end,
        function(v) ns.db.settings[key] = v end
end

---------------------------------------------------------------------------
-- Delete confirmation
---------------------------------------------------------------------------
StaticPopupDialogs["POOGEYTOOLS_DELETE_CHAR"] = {
    text = "Delete all Poogey Tools data for %s?\nIt comes back if you log that character in again.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, key)
        ns.DeleteChar(key)
        ns.Print("deleted " .. key .. ".")
        if ns.RefreshOptions then ns.RefreshOptions() end
        if ns.RefreshUI then ns.RefreshUI() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

---------------------------------------------------------------------------
-- Character list
---------------------------------------------------------------------------
local ROW_H = 24

local function GetCharRow(i)
    local row = charRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, charContent)
    row:SetSize(440, ROW_H)
    row:SetPoint("TOPLEFT", charContent, "TOPLEFT", 0, -(i - 1) * ROW_H)

    row.show = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.show:SetSize(22, 22)
    row.show:SetPoint("LEFT", 0, 0)

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.show, "RIGHT", 4, 0)
    row.name:SetWidth(260)
    row.name:SetJustifyH("LEFT")

    row.delete = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.delete:SetSize(70, 20)
    row.delete:SetPoint("RIGHT", row, "RIGHT", 0, 0)
    row.delete:SetText(DELETE or "Delete")

    charRows[i] = row
    return row
end

function ns.RefreshOptions()
    if not panel then return end
    for _, cb in ipairs(checkboxes) do cb:SetChecked(cb.getter()) end
    -- Where the "realm" is really a surname (WoW Forever), this setting would
    -- hide every other character, so it's switched off (its saved value is kept).
    if realmCheck then
        if ns.RealmIsSurname() then
            realmCheck:Disable()
            realmCheck.label:SetText("|cff888888Only show characters on the current realm (not used: this client has no realms)|r")
        else
            realmCheck:Enable()
            realmCheck.label:SetText("Only show characters on the current realm")
        end
    end

    local keys = {}
    for key in pairs(ns.db.chars) do table.insert(keys, key) end
    table.sort(keys)

    local hidden = ns.db.settings.hiddenChars or {}
    local current = ns.CharKey()
    for i, key in ipairs(keys) do
        local c = ns.db.chars[key]
        local row = GetCharRow(i)
        if ns.RealmIsSurname() then
            row.name:SetText(string.format("%s |cff888888level %s|r",
                ns.ClassColored(ns.CharFullName(c, key), c.class), tostring(c.level or "?")))
        else
            row.name:SetText(string.format("%s |cff888888%s, level %s|r",
                ns.ClassColored(c.name or key, c.class), c.realm or "?", tostring(c.level or "?")))
        end
        row.show:SetChecked(not hidden[key])
        row.show:SetScript("OnClick", function(self)
            ns.db.settings.hiddenChars = ns.db.settings.hiddenChars or {}
            ns.db.settings.hiddenChars[key] = (not self:GetChecked()) or nil
            if ns.RefreshUI then ns.RefreshUI() end
        end)
        if key == current then
            row.delete:Disable()
        else
            row.delete:Enable()
        end
        row.delete:SetScript("OnClick", function()
            StaticPopup_Show("POOGEYTOOLS_DELETE_CHAR", key, nil, key)
        end)
        row:Show()
    end
    for i = #keys + 1, #charRows do charRows[i]:Hide() end
    charContent:SetHeight(math.max(#keys * ROW_H, 1))
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local function CreatePanel()
    panel = CreateFrame("Frame")
    panel.name = ns.TITLE

    local title = panel:CreateFontString(nil, "ARTWORK", "GameFontNormalLarge")
    title:SetPoint("TOPLEFT", 16, -16)
    title:SetText(ns.TITLE)

    local y = -48
    local function AddCheck(label, getter, setter)
        local cb = CreateCheck(panel, label, getter, setter)
        cb:SetPoint("TOPLEFT", 16, y)
        y = y - 28
        return cb
    end

    AddCheck("List ready cooldowns in chat when you log in", OnByDefault("loginSummary"))
    AddCheck("Alert when a cooldown becomes ready while you're online", OnByDefault("readyAlert"))
    AddCheck("Play a sound with alerts", OnByDefault("alertSound"))
    do
        local get, set = OnByDefault("readyBox")
        AddCheck("Keep a \"Cooldowns ready\" box on screen until you close it", get, function(v)
            set(v)
            if ns.RefreshReadyBox then ns.RefreshReadyBox() end
        end)
    end
    do
        local get, set = OnByDefault("enchantPopup")
        AddCheck("Trade window: show clickable enchant buttons for their item", get, function(v)
            set(v)
            if ns.RefreshEnchantPopup then ns.RefreshEnchantPopup() end
        end)
    end
    do
        -- Indented under the popup switch: it only matters when that's on.
        -- Off by default (nil = off).
        local cb = AddCheck("...put it next to Conversations, your trade window (with Accept, even for mats-only trades)",
            function() return ns.db.settings.enchantPopupBeside == true end,
            function(v)
                ns.db.settings.enchantPopupBeside = v and true or false
                if ns.RefreshEnchantPopup then ns.RefreshEnchantPopup() end
            end)
        cb:SetPoint("TOPLEFT", 40, y + 28)
    end
    AddCheck("Item tooltips: show what an item disenchants into, and its value", OnByDefault("deTooltip"))
    do
        local get, set = OnByDefault("updateNotice")
        AddCheck("Tell me when a newer Poogey Tools is out (chat line + title bar note)", get, function(v)
            set(v)
            if ns.RefreshUI then ns.RefreshUI() end
        end)
    end
    AddCheck("Rep view: show every faction your characters have met",
        function() return ns.db.settings.repShowAll == true end,
        function(v) ns.db.settings.repShowAll = v end)
    realmCheck = AddCheck("Only show characters on the current realm",
        function() return ns.db.settings.currentRealmOnly == true end,
        function(v) ns.db.settings.currentRealmOnly = v end)

    local note = panel:CreateFontString(nil, "ARTWORK", "GameFontHighlightSmall")
    note:SetPoint("TOPLEFT", 20, y - 4)
    note:SetText("Rep view factions: |cffffd100/poogey watch <faction>|r and |cffffd100/poogey unwatch <faction>|r")
    y = y - 32

    local header = panel:CreateFontString(nil, "ARTWORK", "GameFontNormal")
    header:SetPoint("TOPLEFT", 16, y)
    header:SetText("Characters (untick to hide them)")
    y = y - 22

    charScroll = CreateFrame("ScrollFrame", "PoogeyToolsOptionsScroll", panel, "UIPanelScrollFrameTemplate")
    charScroll:SetPoint("TOPLEFT", 16, y)
    charScroll:SetPoint("BOTTOMRIGHT", -36, 16)
    charContent = CreateFrame("Frame", nil, charScroll)
    charContent:SetSize(440, 1)
    charScroll:SetScrollChild(charContent)

    panel:SetScript("OnShow", ns.RefreshOptions)

    if Settings and Settings.RegisterCanvasLayoutCategory then
        local category = Settings.RegisterCanvasLayoutCategory(panel, ns.TITLE)
        Settings.RegisterAddOnCategory(category)
        ns.optionsCategory = category
    elseif InterfaceOptions_AddCategory then
        InterfaceOptions_AddCategory(panel)
    end
end

ns.On("PLAYER_LOGIN", CreatePanel)

local function OpenOptions()
    if ns.optionsCategory and Settings and Settings.OpenToCategory then
        Settings.OpenToCategory(ns.optionsCategory:GetID())
    elseif InterfaceOptionsFrame_OpenToCategory then
        -- Called twice: the first call often lands on the wrong page.
        InterfaceOptionsFrame_OpenToCategory(panel)
        InterfaceOptionsFrame_OpenToCategory(panel)
    end
end

ns.AddCommand("config", "open the settings panel", OpenOptions)
