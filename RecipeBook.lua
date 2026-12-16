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
-- Settings: recipeItems = { [normalized name] = formula item id } (learned
-- from the game, see LearnedItems), recipeFilter ("have",
-- "all", "hidden"; nil = missing), recipeHidden = { [normalized name] = true }.

local _, ns = ...
local api = ns.API

local ROW_H = ns.Skin.ROW_H
local MAX_ROWS = 400

local panel
local dataVer = 0        -- bumped when known recipes or skill change (redraw)
local drawnSig
local query = ""
local pickedKey          -- character picked with the buttons (this session only)
local moreIdx            -- which enchanter the last button shows, when there are more than fit
local viewSig            -- filter/search/character last drawn (a change scrolls back to the top)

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
local formulaIDs = {}    -- [item id] = true for every formula in the list
local noItem = {}        -- [item id] = true: the game had nothing for it (asked once a session)
local lookVer = 0        -- goes up when the game loads an item (a by-name lookup may now answer)
for _, d in ipairs(ns.RECIPE_DATA or {}) do
    if type(d[1]) == "string" and type(d[2]) == "number" then
        local e = { name = d[1], skill = d[2], type = TYPES[d[3]] and d[3] or "U", detail = d[4], key = Norm(d[1]) }
        -- Optional: the formula's item id, and whether it binds when picked up
        -- (true), can be traded and auctioned (false) or isn't known (nil).
        if type(d[5]) == "number" then e.item = d[5]; formulaIDs[d[5]] = true end
        if type(d[6]) == "boolean" then e.bop = d[6] end
        e.dkey = type(e.detail) == "string" and Norm(e.detail) or nil
        e.tkey = TYPES[e.type][1]:lower()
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
-- The game just loaded an item's details (a formula's binding, perhaps):
-- redraw the view if it's open, at most once a second.
local itemRedraw
ns.On("GET_ITEM_INFO_RECEIVED", function(_, id, ok)
    id = tonumber(id)
    if not id or ok == false or not ns.db or noItem[id] or not GetItemInfo then return end
    -- Only items the game really has now. One it doesn't is never asked
    -- about again this session (asking again would fire this event again).
    local okName, name = pcall(GetItemInfo, id)
    if not okName or type(name) ~= "string" then
        noItem[id] = true
        return
    end
    lookVer = lookVer + 1
    -- A formula the list has no (confirmed) item id for yet: remember it (see LearnedItems).
    if not formulaIDs[id] then
        local recipe = name:match("^Formula: (.+)$")
        local e = recipe and byKey[Norm(recipe)]
        if e and not e.itemOK then
            local s = ns.db.settings
            if type(s.recipeItems) ~= "table" then s.recipeItems = {} end
            s.recipeItems[e.key] = id
            formulaIDs[id] = true
            dataVer = dataVer + 1
        end
    end
    -- Redraw only for a formula from the list.
    if itemRedraw or not panel or not panel:IsShown() or not formulaIDs[id] then return end
    itemRedraw = true
    C_Timer.After(1, ns.Safe(function()
        itemRedraw = nil
        if ns.RefreshRecipeBookPanel then ns.RefreshRecipeBookPanel(true) end
    end))
end)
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

-- Have this character's recipes been read from its Enchanting window?
local function HasRecipes(c)
    if type(c) ~= "table" then return false end
    for i = 1, 2 do
        local t = (i == 1) and c.enchants or c.enchCrafts
        if type(t) == "table" and next(t) ~= nil then return true end
    end
    return false
end

local function HasAny(c)
    if type(c) ~= "table" then return false end
    if type(c.enchSkill) == "number" then return true end
    return HasRecipes(c)
end

-- Characters to pick from: the one you're on first (always, also when it's
-- hidden from the other tabs), then the others with Enchanting saved.
-- { { key = , c = }, ... }
local function Characters()
    local cur = ns.CharKey()
    local list = { { key = cur, c = ns.CurrentChar() } }
    for _, e in ipairs(ns.SortedChars and ns.SortedChars() or {}) do
        if e.key ~= cur and HasAny(e.c) then list[#list + 1] = e end
    end
    return list
end

-- The character shown: the one picked this session, else the one you're on.
local function PickedChar(chars)
    for _, e in ipairs(chars) do
        if e.key == pickedKey then return e end
    end
    return chars[1]
end

-- "12g 50s" for a price in copper.
local function Money(c)
    c = math.floor(c + 0.5)
    local g, s = math.floor(c / 10000), math.floor((c % 10000) / 100)
    if g > 0 then return g .. "|cffffd100g|r" .. (s > 0 and (" " .. s .. "|cffc0c0c0s|r") or "") end
    if s > 0 then return s .. "|cffc0c0c0s|r" end
    return (c % 100) .. "|cffb87333c|r"
end

-- Formula item ids the game told us (settings.recipeItems = { [recipe key] =
-- item id }, account-wide, optional): for recipes RecipeData.lua has no id
-- for. Learned whenever the game loads a "Formula: <recipe name>" item, for
-- example while you browse the auction house or a vendor, or hover a link.
local function LearnedItems()
    local s = Settings()
    if type(s.recipeItems) ~= "table" then s.recipeItems = {} end
    return s.recipeItems
end

-- The item that teaches a recipe, or nil. Trainer recipes have none. An id
-- from RecipeData.lua only counts once the game confirms that item really
-- is "Formula: <this recipe>" (ids can differ on this server); until the
-- game has loaded it, nil.
local function FormulaItem(e)
    if e.item and not e.itemOK and GetItemInfo and not noItem[e.item] and e.asked ~= lookVer then
        e.asked = lookVer   -- once, then again only after the game loaded something
        local ok, name = pcall(GetItemInfo, e.item)   -- also asks the game to load it
        if ok and type(name) == "string" then
            local recipe = name:match("^Formula: (.+)$")
            if recipe and Norm(recipe) == e.key then e.itemOK = true else e.item = nil end
        end
    end
    if e.item and e.itemOK then return e.item end
    if e.type == "T" or e.type == "A" or not ns.db then return nil end
    local learned = LearnedItems()
    local id = tonumber(learned[e.key])
    if not id and GetItemInfo and e.tried ~= lookVer then
        e.tried = lookVer   -- once, then again only after the game loaded something
        -- By name: only answers for an item the game has already seen.
        local ok, _, link = pcall(GetItemInfo, "Formula: " .. e.name)
        id = ok and type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
        if id then learned[e.key] = id end
    end
    if id then formulaIDs[id] = true end
    return id
end

-- Does the formula bind when picked up? true / false (tradeable) / nil (not
-- known). The game's own answer for the item wins when it has one (this
-- server can differ from the list); else what RecipeData.lua says.
local function Bop(e)
    local item = FormulaItem(e)
    if item and GetItemInfo then
        local ok, bind = pcall(function() return (select(14, GetItemInfo(item))) end)
        bind = ok and tonumber(bind) or nil
        if bind == 1 then return true end
        if bind == 0 or bind == 2 or bind == 3 then return false end
    end
    return e.bop
end

-- The formula's auction price from your last Auctionator scan, or nil.
local function FormulaPrice(e)
    local item = FormulaItem(e)
    if Bop(e) ~= false or not item or not ns.AHPrice then return nil end
    return ns.AHPrice(nil, item)
end

---------------------------------------------------------------------------
-- What a customer is asking for, out of EVERY recipe in the list (also the
-- ones this character doesn't have), forgiving typos: "spell blsting" is
-- Spellblasting. For the Recipe sender (RecipeBasket.lua), which then says
-- "you don't have that one" and where it comes from. Looser than the Board's
-- tags on purpose, so it's only used on whispers from the person picked.
---------------------------------------------------------------------------
do
    local SLOT_WORDS = {
        ["weapon"] = { "weapon", "wep", "weap", "wpn", "1h", "mh" },
        ["2h weapon"] = { "2h", "2hand", "2hander", "twohand", "twohander", "staff" },
        ["boots"] = { "boots", "boot", "feet" },
        ["bracer"] = { "bracer", "bracers", "wrist", "wrists" },
        ["gloves"] = { "gloves", "glove", "hands" },
        ["chest"] = { "chest", "robe" },
        ["cloak"] = { "cloak", "cape", "back" },
        ["shield"] = { "shield" },
        ["necklace"] = { "necklace", "neck", "amulet" },
        ["off-hand"] = { "offhand", "oh" },
    }
    -- One entry per "Enchant <slot> - <effect>" recipe.
    local asks, perEffect = {}, {}
    for _, e in ipairs(recipes) do
        local slot, effect = e.name:match("^Enchant (.-) %- (.+)$")
        if slot then
            local a = { e = e, slot = slot:lower(), effect = effect:lower(), words = {} }
            for w in a.effect:gmatch("%w+") do a.words[#a.words + 1] = w end
            if #a.words > 0 then
                asks[#asks + 1] = a
                perEffect[a.effect] = (perEffect[a.effect] or 0) + 1
            end
        end
    end

    -- Is what they typed (a) the recipe's word (b)? The same word, a cut-off
    -- one of 6+ letters ("lifesteal"), or one letter off (missing, extra or
    -- wrong) in a word of 5+ letters that starts with the same letter.
    local function Near(a, b)
        if a == b then return true end
        local la, lb = #a, #b
        if a:sub(1, 1) ~= b:sub(1, 1) then return false end
        if la >= 6 and la < lb and b:sub(1, la) == a then return true end
        if math.min(la, lb) < 4 or math.max(la, lb) < 5 or math.abs(la - lb) > 1 then return false end
        if la > lb then a, b, la, lb = b, a, lb, la end
        local i, j, edits = 1, 1, 0
        while i <= la and j <= lb do
            if a:sub(i, i) == b:sub(j, j) then
                i, j = i + 1, j + 1
            else
                edits = edits + 1
                if edits > 1 then return false end
                if la == lb then i = i + 1 end
                j = j + 1
            end
        end
        return edits + (lb - j + 1) + (la - i + 1) <= 1
    end

    local function Source(e)
        local t = TYPES[e.type]
        local text = t[1] .. (e.detail and (": " .. e.detail) or "")
        local bop = Bop(e)
        if bop == false then
            text = text .. ". Tradeable, so check the auction house"
        elseif bop == true then
            text = text .. ". Binds when picked up"
        end
        return text
    end

    -- `plain`: one lowercased chat line. Returns up to 4 of
    -- { name, have (true/false, nil = this character's recipes not read yet),
    --   slot, source }.
    function ns.RecipesAskedFor(plain)
        if type(plain) ~= "string" or not ns.db then return {} end
        local tokens, set = {}, {}
        for w in plain:gsub("%b[]", " "):gmatch("%w+") do
            tokens[#tokens + 1] = w
            set[w] = true
        end
        if #tokens == 0 or #tokens > 60 then return {} end
        -- Two words written apart ("spell blasting") also count as one.
        local n = #tokens
        for i = 1, n - 1 do tokens[#tokens + 1] = tokens[i] .. tokens[i + 1] end
        local function HasNear(word)
            for _, t in ipairs(tokens) do
                if Near(t, word) then return true end
            end
            return false
        end
        local function SlotNamed(slot)
            for _, w in ipairs(SLOT_WORDS[slot] or {}) do
                if set[w] then return true end
            end
            return false
        end
        local hits = {}
        for _, a in ipairs(asks) do
            local all = true
            for _, w in ipairs(a.words) do
                if not HasNear(w) then all = false; break end
            end
            if all then
                -- An effect only one recipe has, in a long word or several
                -- words, is enough by itself ("crusader", "icy chill").
                -- Anything else needs its slot named ("agility gloves").
                local alone = perEffect[a.effect] == 1 and (#a.words > 1 or #a.words[1] >= 8)
                local ok = alone or SlotNamed(a.slot)
                if ok and a.slot == "weapon" and SlotNamed("2h weapon") and not set["weapon"] then ok = alone end
                if ok then hits[#hits + 1] = a end
            end
        end
        -- "greater stats chest" is Greater Stats, not also Stats.
        local c = ns.CurrentChar()
        local known = HasRecipes(c) and Known(c) or nil
        local out = {}
        for i, h in ipairs(hits) do
            local covered = false
            for j, o in ipairs(hits) do
                if i ~= j and o.slot == h.slot and #o.words > #h.words then
                    local inside = true
                    for _, w in ipairs(h.words) do
                        local found = false
                        for _, ow in ipairs(o.words) do if ow == w then found = true; break end end
                        if not found then inside = false; break end
                    end
                    if inside then covered = true; break end
                end
            end
            if not covered and #out < 4 then
                local have
                if known then have = known[h.e.key] == true end
                -- For a recipe you have: the name as your Enchanting window spells it.
                local name = h.e.name
                if have and type(c.enchants) == "table" and not c.enchants[name] then
                    for own in pairs(c.enchants) do
                        if type(own) == "string" and Norm(own) == h.e.key then name = own; break end
                    end
                end
                out[#out + 1] = { name = name, have = have, slot = h.slot, source = Source(h.e) }
            end
        end
        return out
    end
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
    -- In front, so it shows however long the details are: can it be bought?
    local tag, bop = "", Bop(e)
    if bop == false then
        local p = FormulaPrice(e)
        tag = "|cff66bbffAH" .. (p and (" " .. Money(p)) or "") .. "|r  "
    elseif bop == true then
        tag = "|cffff8040BoP|r  "
    end
    if e.type == "U" then return tag .. "|cff888888" .. t[1] .. "|r" end
    if e.detail then return tag .. t[1] .. ": |cffcccccc" .. e.detail .. "|r" end
    return tag .. t[1]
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
    local who = r.who or "You"
    if r.have then
        GameTooltip:AddLine(who == "You" and "You have it." or (who .. " has it."), 0.25, 1, 0.25)
    else
        GameTooltip:AddLine(who == "You" and "You don't have it yet." or (who .. " doesn't have it yet."), 1, 1, 1)
    end
    local skillLine = "Needs Enchanting " .. e.skill
    if r.mySkill then skillLine = skillLine .. " (" .. who:lower() .. ": " .. r.mySkill .. ")" end
    GameTooltip:AddLine(skillLine, 1, 1, 1)
    GameTooltip:AddLine(" ")
    local t = TYPES[e.type]
    GameTooltip:AddLine("Where: " .. t[1], 1, 0.82, 0)
    if e.detail then GameTooltip:AddLine(e.detail, 1, 1, 1, true) end
    GameTooltip:AddLine(t[2], 0.8, 0.8, 0.8, true)
    local bop = Bop(e)
    if bop == false then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Tradeable", 0.4, 0.73, 1)
        GameTooltip:AddLine("The formula can be traded, so look for it on the auction house or ask someone to get it for you.", 1, 1, 1, true)
        local p = FormulaPrice(e)
        if p then
            GameTooltip:AddLine("Auction price: " .. Money(p) .. " (your last Auctionator scan).", 1, 1, 1, true)
        elseif ns.AHPrice and FormulaItem(e) then
            GameTooltip:AddLine("No auction price: none seen in your last Auctionator scan (or Auctionator isn't loaded).", 0.8, 0.8, 0.8, true)
        end
    elseif bop == true then
        GameTooltip:AddLine(" ")
        GameTooltip:AddLine("Binds when picked up", 1, 0.5, 0.25)
        GameTooltip:AddLine("Never on the auction house: this character has to get it from the source above.", 1, 1, 1, true)
    end
    GameTooltip:AddLine(" ")
    GameTooltip:AddLine("Shift-click: put the recipe's name in the chat box you're typing in.", 0.5, 0.5, 0.5, true)
    if r.hidden then
        GameTooltip:AddLine("Right-click: show this recipe again.", 0.5, 0.5, 0.5, true)
    else
        GameTooltip:AddLine("Right-click: hide this recipe (if it doesn't exist on your server, or you don't want it). Bring it back from Hidden.", 0.5, 0.5, 0.5, true)
    end
    GameTooltip:Show()
end

local function RowClick(self, button)
    local r = self.data
    if not r then return end
    if button ~= "RightButton" then
        if IsShiftKeyDown() and not (ChatEdit_InsertLink and ChatEdit_InsertLink(r.name)) then
            ns.Print("open a chat box first, then Shift-click the recipe to put its name in.")
        end
        return
    end
    if r.extra then return end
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
        "\"tradeable\" or \"ah\" finds the ones you can buy from other players, \"bop\" the ones that bind when picked up.",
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
            -- The last button, clicked while it's already picked: the next
            -- enchanter that didn't fit.
            if self.more and pickedKey == self.key then moreIdx = (moreIdx or MAX_CHARS) + 1 end
            pickedKey = self.nextKey and pickedKey == self.key and self.nextKey or self.key
            ns.RefreshRecipeBookPanel(true)
        end)
        Tip(b, function(self)
            return { self.fullName or "Character", "Show this character's Enchanting recipes.",
                self.more and ("Click again for the next one: " .. self.more .. " more enchanter(s) don't fit here.") or nil }
        end)
        ns.Skin.Button(b)
        b:Hide()
        panel.charButtons[i] = b
    end

    panel.heads = {}
    for i, h in ipairs({ { "Recipe", "The recipe. Green: you have it. Grey: your skill is too low for it yet." },
        { "Skill", "Enchanting skill it needs." },
        { "Where to get it", "Trainer, vendor, reputation, drop or quest, with who and where when known. A blue AH in front: the formula can be traded, so it can be on the auction house (with its price from your last Auctionator scan). An orange BoP: it binds when picked up. Hover a row for more." } }) do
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
        tostring(c and c.enchSkill), nKnown, tostring(moreIdx) }, "|")
    for k, b in pairs(panel.filters) do ns.Skin.SetSelected(b, k == filter) end
    if sig == drawnSig then return end
    drawnSig = sig

    -- A new filter, search or character starts at the top of the list.
    local view = filter .. "|" .. (pick and pick.key or "") .. "|" .. query
    if view ~= viewSig then
        viewSig = view
        if panel.scroll.SetVerticalScroll then panel.scroll:SetVerticalScroll(0) end
    end

    -- Character buttons (only when there's a choice). More enchanters than
    -- buttons: the last button shows one of the rest, and clicking it again
    -- moves on to the next.
    local showChars = #chars > 1
    local overflow = #chars > MAX_CHARS
    if overflow then
        for i = MAX_CHARS, #chars do
            if chars[i] == pick then moreIdx = i end
        end
        if not moreIdx or moreIdx < MAX_CHARS or moreIdx > #chars then moreIdx = MAX_CHARS end
    else
        moreIdx = nil
    end
    for i, b in ipairs(panel.charButtons) do
        local e = showChars and chars[(overflow and i == MAX_CHARS) and moreIdx or i]
        b.more, b.nextKey = nil, nil
        if e then
            if overflow and i == MAX_CHARS then
                b.more = #chars - MAX_CHARS
                local nxt = chars[moreIdx + 1] or chars[MAX_CHARS]
                b.nextKey = nxt and nxt.key
            end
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
    local unread = not HasRecipes(c)   -- Enchanting window never opened on this character
    local who = (pick and pick.key ~= ns.CharKey() and type(c.name) == "string") and c.name or "You"

    -- Rows and counts.
    local list = {}
    local have, total, missing, atTrainer = 0, 0, 0, 0
    local q = query ~= "" and Norm(query) or ""
    local function Matches(name, e)
        if q == "" then return true end
        if (e and e.key or Norm(name)):find(q, 1, true) then return true end
        if e then
            if e.dkey and e.dkey:find(q, 1, true) then return true end
            if e.tkey:find(q, 1, true) then return true end
            local bop = Bop(e)
            if bop == false and ("tradeable auction house ah boe"):find(q, 1, true) then return true end
            if bop == true and ("binds when picked up bop"):find(q, 1, true) then return true end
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
            list[#list + 1] = { e = e, name = e.name, have = isKnown, hidden = isHidden, mySkill = mySkill, who = who }
        end
    end
    if filter == "have" or filter == "all" then
        table.sort(extras)
        for _, name in ipairs(extras) do
            if Matches(name) then list[#list + 1] = { name = name, have = true, extra = true } end
        end
    end

    -- Nothing read yet: every recipe would show as missing, which isn't
    -- true. Show the "open your Enchanting window" text alone instead.
    if unread and filter ~= "hidden" then list = {} end

    -- Tiles.
    local tiles = panel.tiles
    tiles.have.num:SetText(unread and "-" or (have .. "/" .. total))
    tiles.missing.num:SetText(unread and "-" or tostring(missing))
    tiles.trainer.num:SetText((mySkill and not unread) and tostring(atTrainer) or "-")
    local whoFull = c and ns.CharFullName(c, pick.key) or "This character"
    panel.tileTips = unread and {
        have = { "Have", "Not read yet: open your Enchanting window once on " .. whoFull .. "." },
        missing = { "Missing", "Not read yet: open your Enchanting window once on " .. whoFull .. "." },
        trainer = { "At a trainer now", "Not read yet: open your Enchanting window once on " .. whoFull .. "." },
    } or {
        have = { "Have", whoFull .. " knows " .. have .. " of the " .. total .. " recipes in the list"
            .. (nHidden > 0 and (" (" .. nHidden .. " hidden)") or "") .. ".",
            #extras > 0 and (#extras .. " more known recipes aren't in the addon's list.") or nil },
        missing = { "Missing", "Recipes in the list " .. whoFull .. " doesn't have yet. Hidden ones don't count." },
        trainer = mySkill and { "At a trainer now", "Missing recipes a trainer teaches (or that come with the profession) that your skill (" .. mySkill .. ") is already high enough for. Visit an Enchanting trainer." }
            or { "At a trainer now", "Skill not known yet: open your Enchanting window once on this character." },
    }

    -- Hint next to the search box.
    if unread then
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
    local nameW = math.max(60, math.floor((width - skillW - 16) * 0.5))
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
    if unread and filter ~= "hidden" then
        emptyText = (mySkill and ("Enchanting " .. mySkill .. ", but the recipes haven't been read yet. ") or "No Enchanting saved for this character yet. ")
            .. "Open your Enchanting window once on this character, and the recipes it knows are read from it."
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

ns.AddCommand("book", "[search] open the Recipes view (Characters tab): Enchanting recipes you have and are missing, where to get them and whether they can be bought", function(arg)
    if ns.ShowTab then ns.ShowTab("recipes") end
    ns.SetRecipeBookSearch(arg or "")   -- no search word: show everything again
end)
