-- PoogeyTools: Recipe basket
-- Gathers every recipe a buyer asked for, then whispers their links.
--   * Opens from a Board/Requests row or party member (Shift-click, the
--     Recipe icon's right-click, the row menu's "Pick recipes to send...")
--     and /poogey recipe. It sits under the window you opened it from (above
--     it only when there's no room), never beside it, so it doesn't cover
--     your Enchanting book.
--   * Shows what they wrote, and starts filled with the enchants the addon
--     spotted in it. Click a recipe to take it out; search (names or
--     numbers, "+9 bracer") or Shift-click a recipe in your Enchanting book
--     to add one.
--   * Send whispers ONE message per click, packed with as many links as fit
--     (255 characters); the button then says how many are left.
--   * When you added a recipe by searching for words the buyer used ("+10
--     bracers"), Send remembers those words for that recipe, so next time
--     it's spotted by itself (TradeAds.lua, /poogey aliases).
-- Nothing is sent except from your click or Enter.

local _, ns = ...

local W, H = 300, 426
local MAX_ITEMS = 10            -- recipes in the basket (2 columns x 5)
local RESULT_ROWS, ROW_H = 6, 18
local SAID_LINES = 3
local SEND_GUARD = 1.5          -- seconds between two sends (double-click)

local f                         -- the window, made on first use
local items = {}                -- { r = recipe, guess = true|nil, query = "..."|nil, sent = true|nil }
local target, plain = nil, ""   -- who it's for; their words, lowercased
local saidLines = {}
local armed = false             -- Enter on an empty box may send (you changed the basket)
local lastSend = 0

local function Label(r) return ns.EnchantLabel and ns.EnchantLabel(r) or r end
local function Short(name) return name:match("^[^%-]+") or name end

-- Message text as it reads in chat: colour and link codes out.
local function Visible(text)
    return (text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|[hr]", ""))
end

local function Has(r)
    for _, it in ipairs(items) do if it.r == r then return it end end
end

local function Unsent()
    local out = {}
    for _, it in ipairs(items) do if not it.sent then out[#out + 1] = it.r end end
    return out
end

local function SetStatus(text, r, g, b)
    f.status:SetText(text or "")
    f.status:SetTextColor(r or 1, g or 1, b or 1)
end

local Draw   -- below

---------------------------------------------------------------------------
-- Basket contents
---------------------------------------------------------------------------
local function Add(r, query)
    if type(r) ~= "string" then return end
    local it = Has(r)
    if it then
        if it.sent then it.sent = nil; armed = true; Draw() end
        SetStatus(Label(r) .. " is already in the basket.", 0.8, 0.8, 0.8)
        return
    end
    if #items >= MAX_ITEMS then
        SetStatus("The basket is full (" .. MAX_ITEMS .. "): send these first, or take one out.", 1, 0.44, 0.44)
        return
    end
    items[#items + 1] = { r = r, query = query }
    armed = true
    SetStatus("Added " .. Label(r) .. ".", 0.25, 1, 0.25)
    Draw()
end

local function Remove(i)
    local it = items[i]
    if not it then return end
    table.remove(items, i)
    armed = true
    local msg = "Took out " .. Label(it.r) .. "."
    -- A wrong guess: forget any learned name that caused it.
    if it.guess and ns.RecipeAliasForget then
        local n = ns.RecipeAliasForget(it.r, plain)
        if n > 0 then msg = msg .. " Forgot " .. n .. " learned name" .. (n > 1 and "s" or "") .. " for it." end
    end
    SetStatus(msg, 0.8, 0.8, 0.8)
    Draw()
end

-- Words from your search that the buyer also used, saved as a name for
-- that recipe ("+10 bracers"). Returns the saved name, or nil.
local FILLER = { to = true, ["for"] = true, on = true, the = true, a = true, an = true, of = true, ["in"] = true }
local function Learn(it)
    if it.guess or type(it.query) ~= "string" or not ns.RecipeAliasAdd or plain == "" then return nil end
    local words = {}
    for w in it.query:lower():gmatch("%S+") do
        if not FILLER[w] then
            if not plain:find(ns.TradeWordPattern(w)) then return nil end
            words[#words + 1] = w
        end
    end
    -- Already spotted from their words: nothing to learn.
    if ns.EnchantsIn then
        for _, r in ipairs(ns.EnchantsIn(plain)) do if r == it.r then return nil end end
    end
    local key = table.concat(words, " ")
    if ns.RecipeAliasAdd(key, it.r) then return key end
end

local function Send()
    if not target then return end
    local now = GetTime()
    if now - lastSend < SEND_GUARD then return end
    local names = Unsent()
    if #names == 0 then
        SetStatus("Nothing left to send.", 0.8, 0.8, 0.8)
        return
    end
    local msg, sent
    if ns.EnchantRecipeMessage then msg, sent = ns.EnchantRecipeMessage(names) end
    if not msg then
        local labels = {}
        for _, r in ipairs(names) do labels[#labels + 1] = Label(r) end
        SetStatus("Nothing saved for " .. table.concat(labels, ", ") .. ": open your Enchanting window once.",
            1, 0.44, 0.44)
        return
    end
    lastSend = now
    if not (ns.TradeWhisper and ns.TradeWhisper(msg, target)) then
        SetStatus("Couldn't send that whisper (see chat).", 1, 0.44, 0.44)
        return
    end
    local labels, learned = {}, {}
    for _, r in ipairs(sent or {}) do
        local it = Has(r)
        if it then
            it.sent = true
            local key = Learn(it)
            if key then learned[#learned + 1] = "\"" .. key .. "\" = " .. Label(r) end
        end
        labels[#labels + 1] = Label(r)
    end
    -- After a send, Enter on an empty box does nothing until you change
    -- the basket again (a stray Enter mustn't send the rest).
    armed = false
    local text = "Sent " .. table.concat(labels, ", ") .. "."
    local rest = Unsent()
    if #rest > 0 then
        local canMore = ns.EnchantRecipeMessage and ns.EnchantRecipeMessage(rest)
        text = text .. (canMore and (" " .. #rest .. " left: click Send next.")
            or (" " .. #rest .. " not saved (open Enchanting once)."))
    end
    if #learned > 0 then text = text .. "\nLearned " .. table.concat(learned, ", ") .. "." end
    SetStatus(text, 0.25, 1, 0.25)
    Draw()
end

---------------------------------------------------------------------------
-- Drawing
---------------------------------------------------------------------------
local function FillResults()
    local query = strtrim(f.edit:GetText() or "")
    local names = {}
    if query ~= "" and ns.EnchantRecipeSearch then names = ns.EnchantRecipeSearch(query, RESULT_ROWS) end
    if query == "" then
        f.hint:SetText("Type a name or number: crus, boots agi, +9 bracer")
    elseif #names == 0 then
        f.hint:SetText("No saved recipe matches that.")
    else
        f.hint:SetText("Click one, or Enter adds the first:")
    end
    f.results = names
    for i, b in ipairs(f.rows) do
        local r = names[i]
        b.recipe = r
        if r then
            local mark = Has(r) and "  |cff40ff40(in basket)|r" or ""
            b.text:SetText((i == 1 and "|cffffd100" or "|cffffffff") .. Label(r) .. "|r  |cff999999"
                .. r:gsub("^Enchant ", "") .. "|r" .. mark)
            b:Show()
        else
            b:Hide()
        end
    end
end

function Draw()
    if not f then return end
    for i, c in ipairs(f.chips) do
        local it = items[i]
        c.index = i
        if it then
            local r, g, b = 1, 1, 1
            if it.sent then
                r, g, b = 0.5, 0.5, 0.5
            elseif ns.EnchantHasLink and not ns.EnchantHasLink(it.r) then
                r, g, b = 1, 0.6, 0.2    -- goes as mats text
            end
            c.text:SetText(Label(it.r))
            c.text:SetTextColor(r, g, b)
            c.mark:SetText(it.sent and "|cff40ff40sent|r" or "|cffff5050x|r")
            c:Show()
        else
            c:Hide()
        end
    end
    if #items == 0 then f.empty:Show() else f.empty:Hide() end
    local rest = #Unsent()
    local anySent = false
    for _, it in ipairs(items) do if it.sent then anySent = true end end
    if rest == 0 then
        f.send:SetText(anySent and "All sent" or "Send")
        f.send:Disable()
    else
        f.send:SetText(anySent and ("Send next (" .. rest .. " left)") or ("Send " .. rest .. " recipe" .. (rest > 1 and "s" or "")))
        f.send:Enable()
    end
    for i = 1, SAID_LINES do
        local line = saidLines[#saidLines - SAID_LINES + i]
        f.said[i]:SetText(line and Visible(line) or (i == 1 and #saidLines == 0 and "|cff999999(nothing they wrote is saved)|r" or ""))
    end
    FillResults()
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local function Tip(frame, text)
    frame:SetScript("OnEnter", function(self)
        local t = type(text) == "function" and text(self) or text
        if not t then return end
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(t, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

local function Small(text, x, y, grey)
    local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    fs:SetPoint("TOPLEFT", x, y)
    fs:SetPoint("TOPRIGHT", -8, y)
    fs:SetJustifyH("LEFT")
    if fs.SetWordWrap then fs:SetWordWrap(false) end
    if grey then fs:SetTextColor(0.6, 0.6, 0.6) end
    fs:SetText(text or "")
    ns.Skin.Font(fs)
    return fs
end

local function Build()
    f = CreateFrame("Frame", "PoogeyToolsRecipeBasket", UIParent)
    f:SetSize(W, H)
    -- Above the main window (DIALOG) so it never opens hidden behind it;
    -- the row menu sits one strata higher still.
    f:SetFrameStrata("FULLSCREEN")
    if f.SetToplevel then f:SetToplevel(true) end
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    ns.Skin.DarkBg(f)
    f:Hide()
    table.insert(UISpecialFrames, "PoogeyToolsRecipeBasket")

    f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    f.title:SetPoint("TOPLEFT", 8, -6)
    f.title:SetPoint("TOPRIGHT", -24, -6)
    f.title:SetJustifyH("LEFT")
    ns.Skin.Font(f.title)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", 0, 0)
    Tip(close, "Close the recipe basket (Escape does the same). Nothing is sent.")
    ns.Skin.Close(close)

    -- What they wrote: the last few lines, newest at the bottom.
    Small("They said:", 8, -24, true)
    f.said = {}
    for i = 1, SAID_LINES do f.said[i] = Small("", 12, -24 - i * 13) end
    local saidHit = CreateFrame("Frame", nil, f)
    saidHit:SetPoint("TOPLEFT", 4, -22)
    saidHit:SetPoint("TOPRIGHT", -4, -22)
    saidHit:SetHeight(SAID_LINES * 13 + 16)
    saidHit:EnableMouse(true)
    saidHit:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine("What " .. tostring(target) .. " wrote", 1, 0.82, 0)
        if #saidLines == 0 then GameTooltip:AddLine("Nothing saved.", 0.8, 0.8, 0.8) end
        for _, line in ipairs(saidLines) do GameTooltip:AddLine(Visible(line), 1, 1, 1, true) end
        GameTooltip:Show()
    end)
    saidHit:SetScript("OnLeave", function() GameTooltip:Hide() end)

    -- The basket: fixed spots, 2 columns x 5 rows.
    Small("Sending (click one to take it out):", 8, -82, true)
    f.empty = Small("Empty: search below, or Shift-click a recipe in your Enchanting book.", 12, -100, true)
    f.chips = {}
    local colW = (W - 16) / 2
    for i = 1, MAX_ITEMS do
        local col, row = (i - 1) % 2, math.floor((i - 1) / 2)
        local c = CreateFrame("Button", nil, f)
        c:SetSize(colW - 4, 18)
        c:SetPoint("TOPLEFT", 8 + col * colW, -96 - row * 20)
        local bg = c:CreateTexture(nil, "BACKGROUND")
        bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        bg:SetVertexColor(1, 1, 1, 0.06)
        bg:SetAllPoints()
        c:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        c.mark = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.mark:SetPoint("RIGHT", -4, 0)
        c.text = c:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        c.text:SetPoint("LEFT", 4, 0)
        c.text:SetPoint("RIGHT", c.mark, "LEFT", -2, 0)
        c.text:SetJustifyH("LEFT")
        if c.text.SetWordWrap then c.text:SetWordWrap(false) end
        ns.Skin.Font(c.text)
        ns.Skin.Font(c.mark)
        c:SetScript("OnClick", ns.Safe(function(self) Remove(self.index) end))
        Tip(c, function(self)
            local it = items[self.index]
            if not it then return nil end
            local t = it.r
            if it.sent then t = t .. "\n|cff40ff40Already sent.|r" end
            if ns.EnchantHasLink and not ns.EnchantHasLink(it.r) then
                t = t .. "\n|cffff9933No link saved: goes as its mats in plain text.|r"
            end
            if it.guess then t = t .. "\n|cff999999Spotted in what they wrote.|r" end
            return t .. "\nClick to take it out of the basket (sends nothing)."
        end)
        c:Hide()
        f.chips[i] = c
    end

    -- Search
    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.edit = e
    e:SetAutoFocus(false)
    e:SetHeight(20)
    e:SetPoint("TOPLEFT", 14, -202)
    e:SetPoint("TOPRIGHT", -8, -202)
    e:SetScript("OnTextChanged", ns.Safe(function() FillResults() end))
    e:SetScript("OnEnterPressed", ns.Safe(function()
        local query = strtrim(e:GetText() or "")
        if query ~= "" then
            if f.results and f.results[1] then
                Add(f.results[1], query)
                e:SetText("")
            end
            return
        end
        -- Empty box: sends, but only once you've changed the basket since
        -- it opened or since the last send (a stray Enter sends nothing).
        if armed then Send() else SetStatus("Click Send to whisper them (Enter sends once you've added or taken one out).", 0.8, 0.8, 0.8) end
    end))
    e:SetScript("OnEscapePressed", function() f:Hide() end)
    Tip(e, "Search your saved recipes by name or number (\"crus\", \"boots agi\", \"+9 bracer\"). "
        .. "Enter adds the top match to the basket; Enter again on an empty box sends. "
        .. "While this box has the cursor, Shift-clicking a recipe in your Enchanting book adds it too.")
    ns.Skin.Edit(e)

    f.hint = Small("", 8, -226, true)
    f.rows = {}
    for i = 1, RESULT_ROWS do
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(ROW_H)
        b:SetPoint("TOPLEFT", 4, -238 - (i - 1) * ROW_H)
        b:SetPoint("TOPRIGHT", -4, -238 - (i - 1) * ROW_H)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        b.text:SetPoint("LEFT", 6, 0)
        b.text:SetPoint("RIGHT", -6, 0)
        b.text:SetJustifyH("LEFT")
        if b.text.SetWordWrap then b.text:SetWordWrap(false) end
        ns.Skin.Font(b.text)
        b:SetScript("OnClick", ns.Safe(function(self)
            Add(self.recipe, strtrim(e:GetText() or ""))
            e:SetText("")
            e:SetFocus()
        end))
        Tip(b, function(self)
            if not self.recipe then return nil end
            return self.recipe .. "\nClick to add it to the basket (sends nothing yet)."
        end)
        b:Hide()
        f.rows[i] = b
    end

    -- Send
    local send = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    send:SetSize(160, 22)
    send:SetPoint("TOPLEFT", 8, -352)
    send:SetScript("OnClick", ns.Safe(function() Send() end))
    Tip(send, function()
        return "Whisper " .. tostring(target) .. " the recipes in the basket right now: one whisper per click, "
            .. "with as many links as fit (clicking a link shows its mats). Grey ones are already sent."
    end)
    ns.Skin.Button(send)
    f.send = send

    f.status = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    f.status:SetPoint("TOPLEFT", 8, -378)
    f.status:SetPoint("TOPRIGHT", -8, -378)
    f.status:SetJustifyH("LEFT")
    f.status:SetJustifyV("TOP")
    ns.Skin.Font(f.status)

    f:SetScript("OnHide", function() e:ClearFocus() end)
    f:SetScript("OnMouseDown", function() e:SetFocus() end)
end

-- Shift-clicking a recipe in your Enchanting book while the search box has
-- the cursor adds it (QuickChat.lua tells us about the click).
local function OnLink(text)
    if not f or not f:IsShown() or not f.edit:HasFocus() then return end
    local inner = text:match("%[(.-)%]")
    if not inner then return end
    local want = inner:gsub("^[%a ]+:%s*", ""):lower()
    local found
    local function Look(tbl)
        if found or type(tbl) ~= "table" then return end
        for name in pairs(tbl) do
            if type(name) == "string" and name:lower() == want and name:find("^Enchant ") then found = name; return end
        end
    end
    Look(ns.db and ns.db.enchantLinks)
    Look(ns.db and ns.db.enchantMats)
    Look(ns.CurrentChar and ns.CurrentChar().enchants)
    if found then
        Add(found)
    else
        SetStatus("That isn't one of your saved enchants.", 1, 0.44, 0.44)
    end
end
if ns.OnInsertLink then ns.OnInsertLink(OnLink) end

-- Opens the basket for `name` under `top` (the window it was opened from).
function ns.OpenRecipeBasket(name, top)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) then return end
    if not f then Build() end
    local same = target == name and f:IsShown()
    if not same then
        target = name
        items, armed, lastSend = {}, false, 0
        local wants, lines = {}, {}
        if ns.TradeBuyer then wants, lines = ns.TradeBuyer(name) end
        saidLines = lines or {}
        local words = {}
        for _, line in ipairs(saidLines) do
            words[#words + 1] = ns.TradePlain and ns.TradePlain(line) or line:lower()
        end
        plain = table.concat(words, " \n ")
        -- Their tags, then anything spotted again in what they wrote (with
        -- names learned since).
        local function Guess(r)
            if type(r) == "string" and not Has(r) and #items < MAX_ITEMS then
                items[#items + 1] = { r = r, guess = true }
            end
        end
        for _, r in ipairs(wants or {}) do Guess(r) end
        if ns.EnchantsIn then
            for _, w in ipairs(words) do
                for _, r in ipairs(ns.EnchantsIn(w)) do Guess(r) end
            end
        end
        f.title:SetText("Send recipes to " .. Short(name))
        f.edit:SetText("")
        SetStatus(#items > 0 and "Check the guesses, add what's missing, then Send." or "", 0.8, 0.8, 0.8)
    end
    f:ClearAllPoints()
    if top and top.IsShown and top:IsShown() then
        -- Under the window; above it when there's no room underneath.
        local need = (H + 8) * (f:GetEffectiveScale() or 1)
        local bottom = top:GetBottom()
        if bottom and bottom * (top:GetEffectiveScale() or 1) < need then
            f:SetPoint("BOTTOMLEFT", top, "TOPLEFT", 0, 4)
        else
            f:SetPoint("TOPLEFT", top, "BOTTOMLEFT", 0, -4)
        end
    else
        f:SetPoint("TOP", UIParent, "CENTER", 0, 150)
    end
    Draw()
    f:Show()
    f.edit:SetFocus()
end

ns.AddCommand("aliases", "list the names the recipe basket learned; 'clear' forgets all, 'clear <name>' one", function(arg)
    arg = strtrim(arg or "")
    if not ns.RecipeAliasList then return end
    if arg:lower() == "clear" then
        ns.RecipeAliasList(true)
        ns.Print("forgot every learned recipe name.")
        return
    end
    local one = arg:match("^[Cc][Ll][Ee][Aa][Rr]%s+(.+)$")
    if one then
        if ns.RecipeAliasDrop(one) then ns.Print("forgot \"" .. one:lower() .. "\".")
        else ns.Print("no learned name \"" .. one .. "\" (type /poogey aliases to list them).") end
        return
    end
    local list = ns.RecipeAliasList()
    if #list == 0 then
        ns.Print("no learned recipe names yet. The recipe basket learns them when you search a buyer's own words and send.")
        return
    end
    ns.Print(#list .. " learned recipe name" .. (#list > 1 and "s" or "") .. ":")
    for _, a in ipairs(list) do ns.Print("  \"" .. a[1] .. "\" = " .. Label(a[2])) end
end)
