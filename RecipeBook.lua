-- PoogeyTools: Recipe book
-- The Recipes view (Characters tab): which Enchanting recipes a character
-- has and which it's missing, with the skill each needs and where to get
-- it. The recipe list itself is plain data in RecipeData.lua.
--
-- What a character knows comes from its Enchanting window (read when you
-- open it, TradeAds.lua scan):
--   c.enchants   = { [recipe name] = true }  "Enchant ..." recipes (TradeAds)
--   c.enchCrafts = { [recipe name] = true }  rods, oils, wands and the like
--                  that are in RecipeData.lua (saved here)
--   c.enchSkill  = number                     Enchanting skill, when the
--                  game told us (never cleared by a failed read)
-- All three are optional, only ever added to, and cleared together by
-- /poogey adforget. They stay on this install: Sync doesn't send them, so
-- only characters played on this PC/account show here.
--
-- Settings: recipeChar (picked character key), recipeFilter ("have",
-- "all", "hidden"; nil = missing), recipeHidden = { [normalized name] = true }.

local _, ns = ...
local api = ns.API

local ROW_H = ns.Skin.ROW_H
local MAX_ROWS = 400

local panel
local dataVer = 0        -- bumped when known recipes or skill change (redraw)
local drawnSig
local query = ""

---------------------------------------------------------------------------
-- The recipe list
---------------------------------------------------------------------------
-- Matching key for a recipe name: lower case, en dashes as "-", one space
-- around dashes, no doubled spaces. Also the key for hidden recipes.
local function Norm(s)
    s = s:lower():gsub("\226\128\147", "-"):gsub("%s*%-%s*", " - "):gsub("%s+", " ")
    return strtrim(s)
end

local TYPES = {
    T = { "Trainer", "Any Enchanting trainer, once your skill is high enough." },
    A = { "Learned with Enchanting", "Comes with the profession (or a new rank of it) from the trainer." },
    V = { "Vendor", "Sold by a vendor." },
    R = { "Reputation", "Sold by a faction's vendor once your reputation is high enough." },
    D = { "Drop", "Drops from monsters." },
    Q = { "Quest", "A quest reward." },
    C = { "Campfire", "Part of the Campfire system." },
    E = { "World event", "From a seasonal world event." },
    U = { "Not known yet", "Where this one comes from isn't in the addon's list yet. Try Wowhead or ask in chat." },
}

local recipes, byKey = {}, {}
for _, d in ipairs(ns.RECIPE_DATA or {}) do
    if type(d[1]) == "string" and type(d[2]) == "number" then
        local e = { name = d[1], skill = d[2], type = TYPES[d[3]] and d[3] or "U", detail = d[4], key = Norm(d[1]) }
        if not byKey[e.key] then
            byKey[e.key] = e
            recipes[#recipes + 1] = e
        end
    end
end
ns.RECIPE_DATA = nil   -- the copy above is all that's needed

local function EnchantingName() return api.SpellName(7411) or "Enchanting" end

local function Settings() return ns.db.settings end

local function Hidden()
    local s = Settings()
    if type(s.recipeHidden) ~= "table" then s.recipeHidden = {} end
    return s.recipeHidden
end

local function Filter()
    local f = Settings().recipeFilter
    if f == "have" or f == "all" or f == "hidden" then return f end
    return "missing"
end

local function Changed()
    dataVer = dataVer + 1
    if ns.RefreshRecipeBookPanel then ns.RefreshRecipeBookPanel() end
end

---------------------------------------------------------------------------
-- Saving what this character knows
---------------------------------------------------------------------------
local function ReadSkill()
    if not ns.db or not UnitName("player") then return end
    local rank = api.ProfessionRank(EnchantingName())
    if not rank then return end   -- not found (collapsed header, no window): keep the old value
    local c = ns.CurrentChar()
    if c.enchSkill ~= rank then
        c.enchSkill = rank
        Changed()
    end
end

-- Called by TradeAds.lua's scan with the open window's recipe names.
function ns.RecipeBookSave(names)
    if type(names) ~= "table" or not ns.db then return end
    local c = ns.CurrentChar()
    local added = false
    for _, n in ipairs(names) do
        if type(n) == "string" and not n:find("^Enchant ") then
            local e = byKey[Norm(n)]
            if e then
                if type(c.enchCrafts) ~= "table" then c.enchCrafts = {} end
                if not c.enchCrafts[e.name] then
                    c.enchCrafts[e.name] = true
                    added = true
                end
            end
        end
    end
    if added then Changed() end
    ReadSkill()   -- only matches when the window (or skill list) is Enchanting
end

ns.On("PLAYER_ENTERING_WORLD", function() ReadSkill() end)
ns.On("SKILL_LINES_CHANGED", function() ReadSkill() end)

-- { [key] = true } of every recipe a character knows, plus the known
-- names that aren't in the list: { name, ... }.
local function Known(c)
    local known, extras = {}, {}
    for i = 1, 2 do
        local t = c and ((i == 1) and c.enchants or c.enchCrafts)
        if type(t) == "table" then
            for name, v in pairs(t) do
                if v and type(name) == "string" then
                    local k = Norm(name)
                    if byKey[k] then
                        known[k] = true
                    elseif not known[k] then
                        known[k] = true
                        extras[#extras + 1] = name
                    end
                end
            end
        end
    end
    return known, extras
end

local function HasAny(c)
    if type(c) ~= "table" then return false end
    if type(c.enchSkill) == "number" then return true end
    for i = 1, 2 do
        local t = (i == 1) and c.enchants or c.enchCrafts
        if type(t) == "table" and next(t) ~= nil then return true end
    end
    return false
end

-- Characters to pick from: the one you're on first, then the others
-- with Enchanting saved. { { key, c }, ... }
local function Characters()
    local list, cur = {}, ns.CharKey()
    for _, e in ipairs(ns.SortedChars and ns.SortedChars() or {}) do
        if e.key == cur then
            table.insert(list, 1, e)
        elseif HasAny(e.c) then
            list[#list + 1] = e
        end
    end
    return list
end

local function PickedChar(chars)
    local want = Settings().recipeChar
    local cur
    for _, e in ipairs(chars) do
        if e.key == want then return e end
        if e.key == ns.CharKey() then cur = e end
    end
    return cur or chars[1]
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local FILTERS = {
    { "missing", "Missing", "Recipes this character doesn't have yet, and where to get them." },
    { "have", "Have", "Recipes this character already knows." },
    { "all", "All", "Every recipe, known and missing." },
    { "hidden", "Hidden", "Recipes you've hidden with a right-click. Right-click one here to show it again." },
}
local MAX_CHARS = 4

local function Text(parent, template)
    local fs = parent:CreateFontString(nil, "OVERLAY", template or "GameFontHighlightSmall")
    ns.Skin.Font(fs)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    return fs
end

local function Tip(f, src)
    f:EnableMouse(true)
    f:SetScript("OnEnter", function(self)
        local l = src
        if type(src) == "function" then l = src(self) end
        if type(l) ~= "table" then return end
        GameTooltip:SetOwner(self, "ANCHOR_TOP")
        GameTooltip:AddLine(l[1], 1, 0.82, 0)
        for n = 2, #l do GameTooltip:AddLine(l[n], 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    f:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function SourceText(e)
    local t = TYPES[e.type]
    if e.type == "U" then return "|cff888888" .. t[1] .. "|r" end
    if e.detail then return t[1] .. ": |cffcccccc" .. e.detail .. "|r" end
    return t[1]
end

local function RowEnter(self)
    local r = self.data
    if not r then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:AddLine(r.name, 1, 0.82, 0)
    if r.extra then
        GameTooltip:AddLine("Known, but not in the addon's recipe list (so no source is shown).", 1, 1, 1, true)
        GameTooltip:Show()
        return
    end
    local e = r.e
    if r.have then
        GameTooltip:AddLine("You have it.", 0.25, 1, 0.25)
    else
        GameTooltip:AddLine("You don't have it yet.", 1, 1, 1)
    end
    local skillLine = "Needs Enchanting " .. e.skill
    if r.mySkill then skillLine = skillLine .. " (you: " .. r.mySkill .. ")" end
    GameTooltip:AddLine(skillLine, 1, 1, 1)
    GameTooltip:AddLine(" ")
    local t = TYPES[e.type]
    GameTooltip:AddLine("Where: " .. t[1], 1, 0.82, 0)
    if e.detail then GameTooltip:AddLine(e.detail, 1, 1, 1, true) end
    GameTooltip:AddLine(t[2], 0.8, 0.8, 0.8, true)
    GameTooltip:AddLine(" ")
    if r.hidden then
        GameTooltip:AddLine("Right-click: show this recipe again.", 0.5, 0.5, 0.5, true)
    else
        GameTooltip:AddLine("Right-click: hide this recipe (if it doesn't exist on your server, or you don't want it). Bring it back from Hidden.", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:Show()
end

local function RowClick(self, button)
    local r = self.data
    if button ~= "RightButton" or not r or r.extra then return end
    local hidden = Hidden()
    if hidden[r.e.key] then
        hidden[r.e.key] = nil
        ns.Print("showing " .. r.name .. " again.")
    else
        hidden[r.e.key] = true
        ns.Print("hid " .. r.name .. ". Find it under Hidden on the Recipes view to show it again.")
    end
    GameTooltip:Hide()
    Changed()
end

local function SetupRow(i)
    local row = CreateFrame("Button", nil, panel.list)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", 0, -(i - 1) * ROW_H)
    row:SetPoint("RIGHT", panel.list, "RIGHT", 0, 0)
    row.hl = row:CreateTexture(nil, "BORDER")
    row.hl:SetTexture("Interface\\Buttons\\WHITE8x8")
    row.hl:SetVertexColor(1, 1, 1, 0.06)
    row.hl:SetAllPoints()
    row.hl:Hide()
    row.name, row.skill, row.source = Text(row), Text(row), Text(row)
    row.skill:SetJustifyH("RIGHT")
    if row.RegisterForClicks then row:RegisterForClicks("LeftButtonUp", "RightButtonUp") end
    row:SetScript("OnEnter", function(self) self.hl:Show(); RowEnter(self) end)
    row:SetScript("OnLeave", function(self) self.hl:Hide(); GameTooltip:Hide() end)
    row:SetScript("OnClick", ns.Safe(RowClick))
    ns.Skin.Fonts(row, 1)
    return row
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(panel)
    local TW, TG = ns.Skin.TILE_W, ns.Skin.TILE_GAP

    panel.tiles = {}
    for i, t in ipairs({ { "have", "have" }, { "missing", "missing" }, { "trainer", "at a trainer now" } }) do
        local tile = ns.Skin.Tile(panel, t[2])
        tile:SetPoint("TOPLEFT", 4 + (i - 1) * (TW + TG), -2)
        tile.id = t[1]
        Tip(tile, function(self) return panel.tileTips and panel.tileTips[self.id] end)
        panel.tiles[t[1]] = tile
    end

    -- Missing / Have / All / Hidden, top right.
    panel.filters = {}
    for i, f in ipairs(FILTERS) do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(58, 22)
        b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4 - (#FILTERS - i) * 62, -5)
        b:SetText(f[2])
        b:SetScript("OnClick", function()
            Settings().recipeFilter = (f[1] ~= "missing") and f[1] or nil
            ns.RefreshRecipeBookPanel()
        end)
        Tip(b, { f[2], f[3] })
        ns.Skin.Button(b)
        panel.filters[f[1]] = b
    end

    -- Search box.
    local label = Text(panel, "GameFontNormalSmall")
    label:SetPoint("TOPLEFT", 8, -40)
    label:SetText("Search:")
    local box = CreateFrame("EditBox", nil, panel, "InputBoxTemplate")
    box:SetAutoFocus(false)
    box:SetSize(150, 20)
    box:SetPoint("LEFT", label, "RIGHT", 10, 0)
    box:SetMaxLetters(40)
    box:SetScript("OnTextChanged", function(self)
        query = strtrim(self:GetText() or ""):lower()
        ns.RefreshRecipeBookPanel()
    end)
    box:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
    box:SetScript("OnEscapePressed", function(self)
        self:SetText("")
        self:ClearFocus()
    end)
    Tip(box, { "Search", "Type part of a recipe's name (\"bracer\", \"crusader\", \"wand\") or of where it comes from (\"vendor\", \"Stratholme\", \"Timbermaw\").",
        "Escape clears it." })
    ns.Skin.Edit(box)
    panel.box = box
    panel.hint = Text(panel)
    panel.hint:SetPoint("LEFT", box, "RIGHT", 10, 0)
    panel.hint:SetTextColor(0.6, 0.6, 0.6)

    -- Character picker: one button per character with Enchanting saved,
    -- right end of the search row.
    panel.charButtons = {}
    for i = 1, MAX_CHARS do
        local b = CreateFrame("Button", nil, panel, "UIPanelButtonTemplate")
        b:SetSize(96, 22)
        b:SetPoint("TOPRIGHT", panel, "TOPRIGHT", -4 - (MAX_CHARS - i) * 100, -34)
        b:SetScript("OnClick", function(self)
            Settings().recipeChar = self.key
            ns.RefreshRecipeBookPanel()
        end)
        Tip(b, function(self)
            return { self.fullName or "Character", "Show this character's Enchanting recipes." }
        end)
        ns.Skin.Button(b)
        b:Hide()
        panel.charButtons[i] = b
    end

    panel.heads = {}
    for i, h in ipairs({ { "Recipe", "The recipe. Green: you have it. Grey: your skill is too low for it yet." },
        { "Skill", "Enchanting skill it needs." },
        { "Where to get it", "Trainer, vendor, reputation, drop or quest, with who and where when known. Hover a row for more." } }) do
        local f = CreateFrame("Frame", nil, panel)
        f:SetSize(10, 14)
        f.text = Text(f, "GameFontNormalSmall")
        f.text:SetAllPoints()
        f.text:SetText(h[1])
        if i == 2 then f.text:SetJustifyH("RIGHT") end
        Tip(f, { h[1], h[2] })
        panel.heads[i] = f
    end

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsRecipeScroll", panel, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -80)
    scroll:SetPoint("BOTTOMRIGHT", -26, 6)
    local list = CreateFrame("Frame", nil, scroll)
    list:SetSize(1, 1)
    scroll:SetScrollChild(list)
    ns.Skin.Scroll(scroll)
    panel.scroll, panel.list, panel.rows = scroll, list, {}

    panel.empty = Text(list)
    panel.empty:SetPoint("TOPLEFT", 4, -4)
    if panel.empty.SetWordWrap then panel.empty:SetWordWrap(true) end
    return panel
end

function ns.CreateRecipeBookPanel(parent)
    if not panel then
        Build(parent)
        if query ~= "" then panel.box:SetText(query) end
    end
    ns.Skin.Fonts(panel, 3)
    for _, t in pairs(panel.tiles) do ns.Skin.Font(t.num, 16) end
    return panel
end

-- Puts text in the search box (for /poogey book <search>).
function ns.SetRecipeBookSearch(text)
    query = strtrim(text or ""):lower()
    if panel then panel.box:SetText(text or "") end
end

function ns.RefreshRecipeBookPanel(force)
    if force then drawnSig = nil end
    if not panel or not panel:IsShown() or not ns.db then return end
    local filter = Filter()
    local chars = Characters()
    local pick = PickedChar(chars)
    local c = pick and pick.c
    local hidden = Hidden()
    local nHidden = 0
    for _ in pairs(hidden) do nHidden = nHidden + 1 end
    local width = math.floor(panel.scroll:GetWidth() + 0.5)
    local known, extras = Known(c)
    local nKnown = 0
    for _ in pairs(known) do nKnown = nKnown + 1 end
    local sig = table.concat({ dataVer, filter, pick and pick.key or "", #chars, query, width, nHidden,
        tostring(c and c.enchSkill), nKnown }, "|")
    for k, b in pairs(panel.filters) do ns.Skin.SetSelected(b, k == filter) end
    if sig == drawnSig then return end
    drawnSig = sig

    -- Character buttons (only when there's a choice).
    local showChars = #chars > 1
    for i, b in ipairs(panel.charButtons) do
        local e = showChars and chars[i]
        if e then
            b.key = e.key
            b.fullName = ns.CharFullName(e.c, e.key)
            b:SetText(ns.ClassColored(type(e.c.name) == "string" and e.c.name or e.key, e.c.class))
            ns.Skin.SetSelected(b, e == pick)
            b:Show()
        else
            b:Hide()
        end
    end
    local firstShown = showChars and math.min(#chars, MAX_CHARS) or 0
    panel.hint:SetPoint("RIGHT", panel, "TOPRIGHT", -8 - firstShown * 100, -46)
    -- Too squeezed by name buttons to read: the empty text and tile
    -- tooltips say the same.
    panel.hint:SetShown(panel:GetWidth() - 8 - firstShown * 100 - 230 >= 90)

    local mySkill = c and type(c.enchSkill) == "number" and c.enchSkill or nil

    -- Rows and counts.
    local list = {}
    local have, total, missing, atTrainer = 0, 0, 0, 0
    local function Matches(name, e)
        if query == "" then return true end
        if name:lower():find(query, 1, true) then return true end
        if e then
            if e.detail and e.detail:lower():find(query, 1, true) then return true end
            if TYPES[e.type][1]:lower():find(query, 1, true) then return true end
        end
        return false
    end
    for _, e in ipairs(recipes) do
        local isHidden = hidden[e.key] == true
        local isKnown = known[e.key] == true
        if not isHidden then
            total = total + 1
            if isKnown then
                have = have + 1
            else
                missing = missing + 1
                if mySkill and (e.type == "T" or e.type == "A") and e.skill <= mySkill then atTrainer = atTrainer + 1 end
            end
        end
        local show
        if filter == "hidden" then show = isHidden
        elseif filter == "have" then show = isKnown and not isHidden
        elseif filter == "all" then show = not isHidden
        else show = not isKnown and not isHidden end
        if show and Matches(e.name, e) then
            list[#list + 1] = { e = e, name = e.name, have = isKnown, hidden = isHidden, mySkill = mySkill }
        end
    end
    if filter == "have" or filter == "all" then
        table.sort(extras)
        for _, name in ipairs(extras) do
            if Matches(name) then list[#list + 1] = { name = name, have = true, extra = true } end
        end
    end

    -- Tiles.
    local tiles = panel.tiles
    tiles.have.num:SetText(have .. "/" .. total)
    tiles.missing.num:SetText(tostring(missing))
    tiles.trainer.num:SetText(mySkill and tostring(atTrainer) or "-")
    local who = c and ns.CharFullName(c, pick.key) or "This character"
    panel.tileTips = {
        have = { "Have", who .. " knows " .. have .. " of the " .. total .. " recipes in the list"
            .. (nHidden > 0 and (" (" .. nHidden .. " hidden)") or "") .. ".",
            #extras > 0 and (#extras .. " more known recipes aren't in the addon's list.") or nil },
        missing = { "Missing", "Recipes in the list " .. who .. " doesn't have yet. Hidden ones don't count." },
        trainer = mySkill and { "At a trainer now", "Missing recipes a trainer teaches (or that come with the profession) that your skill (" .. mySkill .. ") is already high enough for. Visit an Enchanting trainer." }
            or { "At a trainer now", "Skill not known yet: open your Enchanting window once on this character." },
    }

    -- Hint next to the search box.
    if not c or not HasAny(c) then
        panel.hint:SetText("Open your Enchanting window once on this character.")
    elseif not mySkill then
        panel.hint:SetText("Skill unknown: open Enchanting once.")
    elseif #list > MAX_ROWS then
        panel.hint:SetText("Showing " .. MAX_ROWS .. " of " .. #list .. ". Search to narrow it down.")
    else
        panel.hint:SetText(EnchantingName() .. " " .. mySkill)
    end

    -- Columns.
    local skillW = 40
    local nameW = math.floor((width - skillW - 16) * 0.5)
    local srcX = 6 + nameW + skillW + 10
    local srcW = math.max(60, width - srcX - 4)
    local heads = panel.heads
    heads[1]:ClearAllPoints(); heads[1]:SetPoint("TOPLEFT", 6, -64); heads[1]:SetWidth(nameW)
    heads[2]:ClearAllPoints(); heads[2]:SetPoint("TOPLEFT", 6 + nameW, -64); heads[2]:SetWidth(skillW)
    heads[3]:ClearAllPoints(); heads[3]:SetPoint("TOPLEFT", srcX, -64); heads[3]:SetWidth(srcW)

    local rows = panel.rows
    local n = math.min(#list, MAX_ROWS)
    for i = 1, n do
        local r = list[i]
        local row = rows[i] or SetupRow(i)
        rows[i] = row
        row.data = r
        local e = r.e
        local tooHigh = e and not r.have and mySkill and e.skill > mySkill
        local color = r.have and "|cff40ff40" or (tooHigh and "|cff888888" or "|cffffffff")
        row.name:ClearAllPoints()
        row.name:SetPoint("LEFT", row, "LEFT", 2, 0)
        row.name:SetWidth(nameW - 4)
        row.name:SetText(color .. r.name .. "|r")
        row.skill:ClearAllPoints()
        row.skill:SetPoint("LEFT", row, "LEFT", 2 + nameW, 0)
        row.skill:SetWidth(skillW)
        row.skill:SetText(e and ((tooHigh and "|cffff8040" or "") .. e.skill .. (tooHigh and "|r" or "")) or "|cff555555-|r")
        row.source:ClearAllPoints()
        row.source:SetPoint("LEFT", row, "LEFT", srcX - 4, 0)
        row.source:SetWidth(srcW)
        row.source:SetText(e and SourceText(e) or "|cff888888not in the addon's list|r")
        row:Show()
    end
    for i = n + 1, #rows do
        rows[i].data = nil
        rows[i]:Hide()
    end

    local emptyText
    if not c or not HasAny(c) then
        emptyText = "No Enchanting saved for this character yet. Open your Enchanting window once, and the recipes you know are read from it."
            .. " Only characters played on this PC/account show here."
    elseif #list == 0 and query ~= "" then
        emptyText = "No recipe matches \"" .. query .. "\"."
    elseif #list == 0 and filter == "hidden" then
        emptyText = "Nothing hidden. Right-click a recipe to hide it."
    elseif #list == 0 and filter == "missing" then
        emptyText = "Nothing missing. You have every recipe in the list!"
    elseif #list == 0 then
        emptyText = "No recipes."
    end
    panel.empty:SetText(emptyText and ("|cff888888" .. emptyText .. "|r") or "")
    panel.empty:SetWidth(math.max(100, width - 8))
    panel.empty:SetShown(emptyText ~= nil)
    panel.list:SetWidth(math.max(1, width))
    panel.list:SetHeight(math.max(1, n * ROW_H))
end

ns.AddCommand("book", "[search] open the Recipes view (Characters tab): Enchanting recipes you have and are missing, and where to get them", function(arg)
    if ns.ShowTab then ns.ShowTab("recipes") end
    if arg and arg ~= "" then ns.SetRecipeBookSearch(arg) end
end)
