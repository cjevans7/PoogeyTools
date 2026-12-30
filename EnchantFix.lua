-- PoogeyTools: Enchant corrections
-- When a message was read as the wrong enchant, or they want another one now:
--   * a small window (ns.EnchantFixOpen) from the grey tag behind a message
--     or the "Asked for" line in Conversations, or Change under the trade
--     window. Click the enchant that's wrong, then the right one.
--   * It fixes that person straight away (ns.TradeFixWant, Trade.lua) and,
--     with Remember ticked, how that wording is read from now on
--     (ns.EnchantFixLearn, TradeAds.lua), for the auto-inviter too. A change
--     of mind isn't a misread: Remember starts off then.
--   * ns.ShowEnchantFixes: every correction as text to copy and send, so the
--     word lists themselves can be fixed (Settings > Accounts & tools).
-- Nothing here sends a message, invites anyone or casts anything.

local _, ns = ...

---------------------------------------------------------------------------
-- Reading
---------------------------------------------------------------------------
-- The enchants read in a chat line, remembered so a conversation can be
-- redrawn cheaply. Starts over when messages may read differently.
local cache, cacheRev, cacheN = {}, nil, 0
function ns.EnchantsRead(text)
    if type(text) ~= "string" or not ns.db then return {} end
    if cacheRev ~= ns.enchantReadRev or cacheN > 300 then
        cache, cacheRev, cacheN = {}, ns.enchantReadRev, 0
    end
    local names = cache[text]
    if not names then
        names = ns.EnchantsIn(ns.TradePlain(text))
        cache[text] = names
        cacheN = cacheN + 1
    end
    return names
end

-- Could an enchant have been missed in this line? Not in a bare "ty" or "omw".
function ns.EnchantFixCanAdd(text)
    if type(text) ~= "string" then return false end
    local key = ns.EnchantFixKeys(ns.TradePlain(text))[1]
    return key ~= nil and key:find(" ", 1, true) ~= nil
end

local function Label(r) return ns.EnchantLabel and ns.EnchantLabel(r) or r end
local function Short(name) return name:match("^[^%-]+") or name end
local function SlotOf(r) return r:match("^Enchant (.-) %- ") or r end
local function SameKind(a, b)
    a, b = SlotOf(a), SlotOf(b)
    return a == b or (a:find("Weapon", 1, true) ~= nil and b:find("Weapon", 1, true) ~= nil)
end

-- Recipes to pick from: every one there is that has the typed words; with
-- nothing typed, the ones you know for the same kind of item as `pick`.
-- Yours first. Returns at most `max` and how many there were.
local LITTLE = { to = true, ["for"] = true, on = true, the = true, a = true, an = true, of = true, ["in"] = true }
local function Search(query, pick, max)
    local words, numbers = {}, {}
    for w in ns.EnchantSlotWords(query):gmatch("%S+") do
        local n = w:match("^%+?(%d+)%%?$")
        if n then numbers[#numbers + 1] = tostring(tonumber(n))
        elseif not LITTLE[w] then words[#words + 1] = w end
    end
    local typed = #words + #numbers > 0
    if not typed and not pick then return {}, 0 end
    local effects = type(ns.db.enchantEffects) == "table" and ns.db.enchantEffects or {}
    local found, seen = {}, {}
    local function Consider(name)
        if type(name) ~= "string" or seen[name] or name == pick or not name:find("^Enchant ") then return end
        seen[name] = true
        local known = ns.EnchantKnown(name)
        local label = Label(name):lower()
        if typed then
            local effect = type(effects[name]) == "string" and effects[name] or ""
            local hay = (name .. " " .. label .. " " .. ns.EnchantSearchWords(name) .. " " .. effect):lower()
            for _, w in ipairs(words) do
                if not hay:find(w, 1, true) and not (#w > 3 and w:sub(-1) == "s" and hay:find(w:sub(1, -2), 1, true)) then return end
            end
            local have = {}
            for d in hay:gmatch("%d+") do have[tostring(tonumber(d))] = true end
            for _, n in ipairs(numbers) do if not have[n] then return end end
        elseif known == false or not SameKind(name, pick) then
            return
        end
        found[#found + 1] = { r = name, label = label, known = known ~= false,
            starts = words[1] ~= nil and label:sub(1, #words[1]) == words[1],
            skill = ns.EnchantSkillNeeded and ns.EnchantSkillNeeded(name) or 0 }
    end
    local mine = ns.CurrentChar().enchants
    for name in pairs(type(mine) == "table" and mine or {}) do Consider(name) end
    for _, name in ipairs(ns.AllEnchantNames and ns.AllEnchantNames() or {}) do Consider(name) end
    table.sort(found, function(a, b)
        if a.known ~= b.known then return a.known end
        if a.starts ~= b.starts then return a.starts end
        if a.skill ~= b.skill then return a.skill > b.skill end
        return a.r < b.r
    end)
    local total = #found
    for i = total, max + 1, -1 do found[i] = nil end
    return found, total
end

---------------------------------------------------------------------------
-- The window
---------------------------------------------------------------------------
local W, PAD, ROW_H = 300, 10, 18
local READ_ROWS, RESULT_ROWS = 7, 8   -- six enchants and "something else"
local f
-- Who and what it's about: { name, trading, line = the message clicked, lines =
-- their messages, reads = { recipes }, pick = the wrong one (nil: add one) }.
local st
local remember   -- the tick, once you've clicked it (nil: as it starts)

-- The message `wrong` was read in: the one clicked, else their newest.
local function Source(wrong)
    if st.line then return st.line end
    for i = #st.lines, 1, -1 do
        local l = st.lines[i]
        for _, r in ipairs(wrong and ns.EnchantsRead(l.text) or {}) do
            if r == wrong then return l end
        end
    end
end

-- What there is to remember, the message it's from, and whether the tick
-- starts on: not while you trade, nor when they simply typed that name.
-- Last: whether you're trading with them now.
local function Lesson()
    local src = Source(st.pick)
    local keys = src and ns.EnchantFixKeys(ns.TradePlain(src.text), st.pick) or {}
    local open = ns.TradeOpenWith and ns.TradeOpenWith()
    local trading = st.trading or (open and ns.SamePerson(open, st.name)) or false
    if #keys == 0 then return nil, src, false, trading end
    local on = not trading
    if st.pick and ns.EnchantFixPlainName(keys[1], st.pick) then on = false end
    return keys, src, on, trading
end

local function Apply(right)
    if not st then return end
    local wrong, name = st.pick, st.name
    if not wrong and not right then return end
    local keys, src, on, trading = Lesson()
    if remember ~= nil then on = remember end
    local learn = keys ~= nil and on
    -- Read wrong, rather than a change of mind: what's counted as asked for
    -- is put right too.
    local misread = learn or (keys == nil and not trading)
    f:Hide()
    if learn then ns.EnchantFixLearn(keys, wrong, right, src.text) end
    local changed, why = ns.TradeFixWant(name, wrong, right, st.trading)
    if misread and ns.DemandFix then
        if wrong then
            ns.DemandFix(name, wrong, right, src and src.t)
        elseif src and not src.board and time() - (tonumber(src.t) or 0) < 86400 then
            ns.DemandNote(name, "w", { right })
        end
    end
    local said = {}
    if changed then
        said[1] = Short(name) .. (right and (" wants " .. Label(right) .. (wrong and (", not " .. Label(wrong)) or " too"))
            or (" isn't asking for " .. Label(wrong))) .. "."
    elseif why then
        said[1] = Short(name) .. ": " .. why .. "."
    end
    if learn then
        said[#said + 1] = "Remembered: \"" .. keys[1] .. "\" " .. (right and ("means " .. Label(right)) or ("doesn't mean " .. Label(wrong)))
            .. ". Correct it again to change that."
    end
    ns.Print(#said > 0 and table.concat(said, " ") or (Short(name) .. " isn't on your list any more, so nothing changed."))
    if ns.RecipeSenderReread then ns.RecipeSenderReread(name, wrong, right) end
    if ns.TradeMatsRedraw then ns.TradeMatsRedraw() end
    if ns.ChatsRefresh then ns.ChatsRefresh() end
end

local function Draw()
    if not f or not st then return end
    f.title:SetText((st.trading and "Change enchant: " or "Fix enchant: ") .. Short(st.name))
    local keys, src, on = Lesson()
    if remember ~= nil then on = remember end
    local y = -28
    local function Put(region, h, gap)
        region:ClearAllPoints()
        region:SetPoint("TOPLEFT", PAD, y)
        region:SetPoint("TOPRIGHT", -PAD, y)
        region:Show()
        y = y - h - (gap or 0)
    end
    if src then
        f.said:SetText("\"" .. ns.TradePlain(src.text) .. "\"")
        Put(f.said, 26, 4)
    else
        f.said:Hide()
    end
    f.readHead:SetText(#st.reads > 0 and "Asked for (click the one that's wrong)" or "No enchant read")
    Put(f.readHead, 14, 2)
    for i, row in ipairs(f.reads) do
        local r = st.reads[i]
        local add = i == #st.reads + 1 and #st.reads > 0
        row.recipe = r
        if r or add then
            local sel = st.pick == r
            row.text:SetText((sel and "|cffffd100" or "|cffcccccc") .. (r and Label(r) or "Add another one") .. "|r")
            row.bg:SetShown(sel)
            Put(row, ROW_H)
        else
            row:Hide()
        end
    end
    y = y - 6
    f.pickHead:SetText(st.pick and ("Instead of " .. Label(st.pick) .. ":") or "What do they want?")
    Put(f.pickHead, 14, 4)
    f.edit:ClearAllPoints()
    f.edit:SetPoint("TOPLEFT", PAD + 5, y)
    f.edit:SetPoint("TOPRIGHT", -PAD, y)
    y = y - 24
    local query = strtrim(f.edit:GetText() or "")
    local found, total = Search(query, st.pick, RESULT_ROWS)
    f.first = query ~= "" and found[1] and found[1].r or nil
    for i, row in ipairs(f.results) do
        local e = found[i]
        row.recipe = e and e.r
        if e then
            local right
            if not e.known then
                right = "|cffff7070not yours|r"
            else
                local cost = ns.EnchantCost and ns.EnchantCost({ e.r })
                right = cost and cost.total > 0 and ("|cff999999" .. ns.ShortMoney(cost.total)
                    .. ((cost.missing > 0 or cost.unknown > 0 or cost.atLeast) and "+" or "") .. "|r") or ""
            end
            row.right:SetText(right)
            row.text:SetText(Label(e.r))
            Put(row, ROW_H)
        else
            row:Hide()
        end
    end
    f.hint:SetText(total > #found and ((total - #found) .. " more: type part of a name")
        or #found > 0 and "" or query ~= "" and "No enchant has those words."
        or "Type part of a name: \"crus\", \"+9 bracer\".")
    if f.hint:GetText() ~= "" and f.hint:GetText() ~= nil then Put(f.hint, 14) else f.hint:Hide() end
    y = y - 4
    f.keep:SetShown(keys ~= nil)
    if keys then
        f.keep:ClearAllPoints()
        f.keep:SetPoint("TOPLEFT", PAD - 3, y)
        f.keep:SetChecked(on)
        f.keep.label:SetText("Remember \"" .. keys[1] .. "\" for next time")
        y = y - 24
    end
    f.off:SetShown(st.pick ~= nil)
    if st.pick then
        f.off:ClearAllPoints()
        f.off:SetPoint("TOPLEFT", PAD, y)
        f.off:SetPoint("TOPRIGHT", -PAD, y)
        f.off:SetText("Take " .. Label(st.pick) .. " off")
        y = y - 24
    end
    f:SetHeight(-y + 6)
end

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

local function Build()
    f = CreateFrame("Frame", "PoogeyToolsEnchantFix", UIParent)
    f:SetSize(W, 300)
    f:SetFrameStrata("FULLSCREEN_DIALOG")
    f:SetClampedToScreen(true)
    f:EnableMouse(true)
    f:Hide()
    ns.Skin.DarkBg(f):SetVertexColor(ns.Skin.Color("window"))
    ns.Skin.Edge(f, "popEdge")
    table.insert(UISpecialFrames, "PoogeyToolsEnchantFix")   -- Escape closes it

    local function Text(font, parent)
        local fs = (parent or f):CreateFontString(nil, "OVERLAY", font or "GameFontHighlightSmall")
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        return fs
    end
    f.title = Text(ns.Skin.HEAD)
    f.title:SetPoint("TOPLEFT", PAD, -8)
    f.title:SetPoint("TOPRIGHT", -28, -8)
    local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
    close:SetSize(20, 20)
    close:SetPoint("TOPRIGHT", -3, -3)
    close:SetScript("OnClick", function() f:Hide() end)
    Tip(close, "Close without changing anything.")
    ns.Skin.Close(close)

    f.said = Text()
    if f.said.SetWordWrap then f.said:SetWordWrap(true) end
    f.said:SetHeight(26)
    f.said:SetJustifyV("TOP")
    f.said:SetTextColor(0.7, 0.7, 0.7)
    f.readHead = Text("GameFontDisableSmall")
    f.pickHead = Text("GameFontDisableSmall")
    f.hint = Text("GameFontDisableSmall")

    local function Row(onClick, tip)
        local b = CreateFrame("Button", nil, f)
        b:SetHeight(ROW_H)
        b:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
        b.bg = b:CreateTexture(nil, "BACKGROUND")
        b.bg:SetTexture("Interface\\Buttons\\WHITE8x8")
        b.bg:SetVertexColor(1, 1, 1, 0.12)
        b.bg:SetAllPoints()
        b.bg:Hide()
        b.right = Text(nil, b)
        b.right:SetPoint("RIGHT", -4, 0)
        b.right:SetJustifyH("RIGHT")
        b.text = Text(nil, b)
        b.text:SetPoint("LEFT", 6, 0)
        b.text:SetPoint("RIGHT", b.right, "LEFT", -6, 0)
        b:SetScript("OnClick", ns.Safe(onClick))
        Tip(b, tip)
        b:Hide()
        return b
    end
    f.reads, f.results = {}, {}
    for i = 1, READ_ROWS do
        f.reads[i] = Row(function(self)
            if not st then return end
            st.pick, remember = self.recipe, nil
            GameTooltip:Hide()
            Draw()
        end, function(self)
            return self.recipe and (self.recipe .. "\nClick if this is the one that's wrong, then pick the right one below.")
                or "Everything above is right, but they want one more: pick it below."
        end)
    end
    for i = 1, RESULT_ROWS do
        f.results[i] = Row(function(self) if self.recipe then Apply(self.recipe) end end, function(self)
            if not self.recipe or not st then return nil end
            local effect = type(ns.db.enchantEffects) == "table" and ns.db.enchantEffects[self.recipe]
            return self.recipe .. (type(effect) == "string" and ("\n" .. effect) or "")
                .. "\nClick: " .. Short(st.name) .. " wants this" .. (st.pick and (" instead of " .. Label(st.pick)) or "")
                .. ". Nothing is sent to them."
        end)
    end

    local e = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
    f.edit = e
    e:SetAutoFocus(false)
    e:SetHeight(20)
    e:SetMaxLetters(40)
    e:SetScript("OnTextChanged", ns.Safe(function(_, user) if user then Draw() end end))
    e:SetScript("OnEnterPressed", ns.Safe(function(self)
        self:ClearFocus()
        if f.first then Apply(f.first) end
    end))
    e:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    Tip(e, "Search every enchant by name, slot or number. Enter picks the top one.")
    ns.Skin.Edit(e)

    f.keep = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
    f.keep:SetSize(22, 22)
    f.keep.label = Text(nil, f.keep)
    f.keep.label:SetPoint("LEFT", f.keep, "RIGHT", 2, 0)
    f.keep.label:SetWidth(W - 2 * PAD - 24)
    f.keep:SetScript("OnClick", function(self) remember = self:GetChecked() and true or false end)
    Tip(f.keep, "Tick it when the message was read wrong: the same words are read right from now on, for everyone and for the auto-inviter, "
        .. "and it goes on your list of corrections (Settings > Accounts & tools). Leave it off when they only changed their mind.")
    ns.Skin.Check(f.keep)

    f.off = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
    f.off:SetHeight(20)
    f.off:SetScript("OnClick", ns.Safe(function() Apply(nil) end))
    Tip(f.off, function()
        return st and st.pick and ("They don't want " .. Label(st.pick) .. ", or anything in its place. Nothing is sent to them.") or nil
    end)
    ns.Skin.Button(f.off)

    f:SetScript("OnHide", function()
        f.edit:ClearFocus()
        GameTooltip:Hide()
    end)
    ns.Skin.Fonts(f, 3)
end

-- Opens it at the cursor. opts: line = the message that was clicked, lines =
-- their messages ({ text, t, out, note, board }, oldest first), trading =
-- true from under the trade window.
function ns.EnchantFixOpen(name, opts)
    if type(name) ~= "string" or name == "" or ns.API.IsSecret(name) or not ns.db then return end
    if not f then Build() end
    opts = opts or {}
    st = { name = name, trading = opts.trading, line = opts.line, lines = {}, reads = {} }
    remember = nil
    if opts.lines then
        for _, l in ipairs(opts.lines) do
            if type(l.text) == "string" and not l.out and not l.note and not l.trade then st.lines[#st.lines + 1] = l end
        end
    else
        local _, said = ns.TradeBuyer(name)
        for _, text in ipairs(said) do st.lines[#st.lines + 1] = { text = text } end
    end
    for _, r in ipairs(st.line and ns.EnchantsRead(st.line.text) or ns.TradeWantsFor(name)) do
        if #st.reads < READ_ROWS - 1 then st.reads[#st.reads + 1] = r end
    end
    if #st.reads == 1 then st.pick = st.reads[1] end
    f.edit:SetText("")
    Draw()
    local scale = UIParent:GetEffectiveScale()
    local x, y = GetCursorPosition()
    f:ClearAllPoints()
    f:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / scale - 20, y / scale + 10)
    GameTooltip:Hide()
    f:Show()
end

-- It was about the trade that just closed.
ns.On("TRADE_CLOSED", function()
    if f and f:IsShown() and st and st.trading then f:Hide() end
end)

---------------------------------------------------------------------------
-- The list, as text to copy
---------------------------------------------------------------------------
local win

local function Names(list)
    local out = {}
    for i, r in ipairs(list) do out[i] = r end
    return #out > 0 and table.concat(out, ", ") or "nothing"
end

local function RefreshList()
    if not win then return end
    local list = ns.EnchantFixList()
    local lines = { "Poogey Tools " .. ns.AddonVersion() .. ", build " .. tostring(ns.BUILD) .. ": " .. #list .. " enchant correction"
        .. (#list == 1 and "" or "s"), "" }
    if #list == 0 then
        lines[#lines + 1] = "None yet. In Conversations, click the grey enchant behind a message that was read wrong."
    end
    for _, c in ipairs(list) do
        lines[#lines + 1] = "\"" .. c.text .. "\""
        lines[#lines + 1] = "   words: " .. c.key
        lines[#lines + 1] = "   read as: " .. Names(c.was)
        if #c.n > 0 then lines[#lines + 1] = "   isn't: " .. Names(c.n) end
        if #c.y > 0 then lines[#lines + 1] = "   is: " .. Names(c.y) end
    end
    win.text = table.concat(lines, "\n"):gsub("|", "||")
    win.box:SetText(win.text)
    win.box:SetCursorPosition(0)
    if #list > 0 then win.forget:Enable() else win.forget:Disable() end
end

StaticPopupDialogs["POOGEYTOOLS_FORGETFIXES"] = {
    text = "Forget every enchant correction?\n\nThose messages are read the old way again. This can't be undone.",
    button1 = "Forget all", button2 = "Cancel",
    OnAccept = function()
        ns.EnchantFixForget()
        RefreshList()
        if ns.ChatsRefresh then ns.ChatsRefresh() end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
}

local function BuildList()
    win = CreateFrame("Frame", "PoogeyToolsEnchantFixes", UIParent)
    win:SetSize(520, 360)
    local p = ns.db.settings.enchantFixesPos
    if not (type(p) == "table" and pcall(win.SetPoint, win, p[1], UIParent, p[2], p[3], p[4])) then win:SetPoint("CENTER") end
    win:SetFrameStrata("DIALOG")
    if win.SetToplevel then win:SetToplevel(true) end
    win:SetClampedToScreen(true)
    win:SetMovable(true)
    win:EnableMouse(true)
    win:RegisterForDrag("LeftButton")
    win:SetScript("OnDragStart", win.StartMoving)
    win:SetScript("OnDragStop", function(self)
        self:StopMovingOrSizing()
        if self.SetUserPlaced then self:SetUserPlaced(false) end
        local point, _, rel, x, y = self:GetPoint()
        ns.db.settings.enchantFixesPos = { point, rel, x, y }
    end)
    ns.Skin.DarkBg(win):SetVertexColor(ns.Skin.Color("window"))
    ns.Skin.Edge(win, "popEdge")
    win:Hide()
    table.insert(UISpecialFrames, "PoogeyToolsEnchantFixes")

    local title = win:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD)
    title:SetPoint("TOPLEFT", 12, -10)
    title:SetText("Enchant corrections")
    local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
    close:SetSize(22, 22)
    close:SetPoint("TOPRIGHT", -2, -2)
    close:SetScript("OnClick", function() win:Hide() end)
    Tip(close, "Close.")
    ns.Skin.Close(close)

    local scroll = CreateFrame("ScrollFrame", "PoogeyToolsEnchantFixesScroll", win, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 12, -34)
    scroll:SetPoint("BOTTOMRIGHT", -32, 42)
    ns.Skin.Scroll(scroll)
    local box = CreateFrame("EditBox", nil, scroll)
    box:SetMultiLine(true)
    box:SetAutoFocus(false)
    box:SetFontObject(ChatFontNormal or "GameFontHighlightSmall")
    box:SetMaxLetters(0)
    box:SetWidth(470)
    box:SetScript("OnEscapePressed", function(self) self:ClearFocus() end)
    -- Read-only: anything typed is put back the way it was.
    box:SetScript("OnTextChanged", function(self, user)
        if user and win.text and self:GetText() ~= win.text then
            self:SetText(win.text)
            self:SetCursorPosition(0)
        end
    end)
    scroll:SetScrollChild(box)
    win.box = box

    local function Button(text, w, tip, onClick)
        local b = CreateFrame("Button", nil, win, "UIPanelButtonTemplate")
        b:SetSize(w, 22)
        b:SetText(text)
        b:SetScript("OnClick", ns.Safe(onClick))
        Tip(b, tip)
        ns.Skin.Button(b)
        return b
    end
    local all = Button("Select all", 90, "Selects the whole list. Then press Ctrl+C, and paste it with Ctrl+V where you want to send it. "
        .. "It has what people wrote, never who wrote it.", function()
        box:SetFocus()
        box:HighlightText()
    end)
    all:SetPoint("BOTTOMLEFT", 10, 10)
    win.forget = Button("Forget all", 90, "Empties the list, and those messages are read the old way again. For when an update has fixed them. Asks first.",
        function() StaticPopup_Show("POOGEYTOOLS_FORGETFIXES") end)
    win.forget:SetPoint("LEFT", all, "RIGHT", 6, 0)
    ns.Skin.Fonts(win, 2)
end

function ns.ShowEnchantFixes()
    if not ns.db then return end
    if not win then BuildList() end
    RefreshList()
    win:Show()
end
