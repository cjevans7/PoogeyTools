-- PoogeyTools: Settings
-- The Settings tab of the main window: a list of sections on the left, one
-- section showing at a time (Your messages, Board, Automatic, Alerts and
-- sounds, Raid crew, Characters, Accounts & tools). /poogey
-- settings and the Settings button in Conversations open it.
--
-- To add a setting, add its line under the Page(...) it belongs to in Build.
-- Nothing is stored here: each control reads and writes the setting where
-- it has always lived (Trade's settings table through ns.TradeSettings(),
-- or ns.db.settings), with the same "nil means on" defaults. Only the
-- section you were on is saved (settings.settingsPage).
-- Accounts & tools has a button for each command that used to need typing.

local _, ns = ...

local host, scroll, content      -- container, scroll frame, scrolled content
local f                          -- the section being built (Build only)
local charPage                   -- the Characters section, which grows with its list
local pages = {}                 -- the sections, in order: { id, title, frame, button }
local shownPage                  -- the section showing
local boxes, checks = {}, {}
local soundButtons = {}          -- the sound pickers: their text is redrawn on refresh
local charRows = {}
local charTop = 0                -- y of the first character row
local charSig                    -- what the character list last drew
local hiddenText, realmCheck, besideCheck

local LABEL_W = 124              -- the name column in front of an edit box
local ROW_H = 24
local NAV_W, NAV_H, NAV_STEP = 132, 20, 22   -- as in the Guide

local function S() return ns.TradeSettings() end
local function G() return ns.db.settings end

-- A setting in ns.db.settings that defaults to on (nil counts as on).
local function OnByDefault(key, after)
    return function() return G()[key] ~= false end,
        function(v)
            G()[key] = v
            if after then after() end
        end
end
-- The same, in the Trade settings table.
local function TradeOn(key)
    return function() return S()[key] ~= false end, function(v) S()[key] = v end
end

local function TipOn(frame, title, text)
    if not text then return end
    frame:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_TOPLEFT")
        GameTooltip:AddLine(title, 1, 0.82, 0)
        GameTooltip:AddLine(type(text) == "function" and text() or text, 1, 1, 1, true)
        GameTooltip:Show()
    end)
    frame:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

StaticPopupDialogs["POOGEYTOOLS_DELETE_CHAR"] = {
    text = "Delete all Poogey Tools data for %s?\nIt comes back if you log that character in again.",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, key)
        ns.DeleteChar(key)
        ns.Print("deleted " .. key .. ".")
        charSig = nil
        if ns.RefreshUI then ns.RefreshUI() end
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

StaticPopupDialogs["POOGEYTOOLS_FORGET_CHATS"] = {
    text = "Stop saving Conversations across this account?\n\nThis erases this character's saved whispers and Archive. Other characters keep their past chats. Trade records and crew sharing are separate.",
    button1 = YES,
    button2 = NO,
    OnAccept = function()
        if ns.ChatsSetKeep then ns.ChatsSetKeep(false) end
        if ns.RefreshUI then ns.RefreshUI() end
    end,
    OnCancel = function()
        if ns.RefreshUI then ns.RefreshUI() end   -- ticks the box again
    end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Runs a slash command, as if you typed it.
local function Run(cmd)
    if SlashCmdList.POOGEYTOOLS then SlashCmdList.POOGEYTOOLS(cmd) end
end

-- "Are you sure?" for the buttons on Accounts & tools: %s is the question,
-- data the command it runs.
StaticPopupDialogs["POOGEYTOOLS_CONFIRM"] = {
    text = "%s",
    button1 = YES,
    button2 = NO,
    OnAccept = function(_, cmd) if type(cmd) == "string" then Run(cmd) end end,
    timeout = 0,
    whileDead = true,
    hideOnEscape = true,
    preferredIndex = 3,
}

-- Shows one section (by id; an unknown one shows the first).
local function ShowPage(id)
    -- Leaving a box saves it, so do that while its section still shows.
    for _, eb in ipairs(boxes) do if eb:HasFocus() then eb:ClearFocus() end end
    if host.linkBox then host.linkBox:ClearFocus() end
    if id == "breaks" then id = "messages" elseif id == "windows" then id = "auto" end   -- merged Dec 2026
    local pick = pages[1]
    for _, p in ipairs(pages) do if p.id == id then pick = p end end
    shownPage = pick
    G().settingsPage = pick.id
    for _, p in ipairs(pages) do
        p.frame:SetShown(p == pick)
        ns.Skin.SetSelected(p.button, p == pick)
    end
    content:SetHeight(pick.frame:GetHeight())
    scroll:SetVerticalScroll(0)
end

---------------------------------------------------------------------------
-- Character list (last in its section, so it can grow)
---------------------------------------------------------------------------
local function GetCharRow(i)
    local row = charRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, charPage)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", charPage, "TOPLEFT", 4, charTop - (i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", charPage, "TOPRIGHT", -12, charTop - (i - 1) * ROW_H)

    row.show = CreateFrame("CheckButton", nil, row, "UICheckButtonTemplate")
    row.show:SetSize(22, 22)
    row.show:SetPoint("LEFT", 0, 0)
    row.show:SetScript("OnClick", function(self)
        if not row.key then return end
        G().hiddenChars = G().hiddenChars or {}
        G().hiddenChars[row.key] = (not self:GetChecked()) or nil
        charSig = nil
        if ns.RefreshUI then ns.RefreshUI() end
    end)
    TipOn(row.show, "Show this character", "Untick to hide this character from the Characters tab. Nothing is deleted.")

    row.name = row:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    row.name:SetPoint("LEFT", row.show, "RIGHT", 4, 0)
    row.name:SetWidth(300)
    row.name:SetJustifyH("LEFT")

    row.delete = CreateFrame("Button", nil, row, "UIPanelButtonTemplate")
    row.delete:SetSize(70, 20)
    row.delete:SetPoint("LEFT", row.name, "RIGHT", 8, 0)
    row.delete:SetText(DELETE or "Delete")
    row.delete:SetScript("OnClick", function()
        if row.key then StaticPopup_Show("POOGEYTOOLS_DELETE_CHAR", row.key, nil, row.key) end
    end)
    TipOn(row.delete, "Delete", "Delete everything Poogey Tools saved for this character (asks first). "
        .. "It comes back if you log that character in again. Not for the character you're on.")

    ns.Skin.Check(row.show)
    ns.Skin.Button(row.delete)
    ns.Skin.Font(row.name)
    charRows[i] = row
    return row
end

local function DrawChars()
    local keys = {}
    for key in pairs(ns.db.chars) do
        if type(key) == "string" then keys[#keys + 1] = key end
    end
    table.sort(keys)
    local hidden = type(G().hiddenChars) == "table" and G().hiddenChars or {}
    local current = ns.CharKey()
    local sig = { current }
    for _, key in ipairs(keys) do
        local c = ns.db.chars[key]
        sig[#sig + 1] = key .. (hidden[key] and "-" or "+") .. tostring(type(c) == "table" and c.level or "?")
    end
    sig = table.concat(sig, "|")
    if sig == charSig then return end
    charSig = sig

    local surname = ns.RealmIsSurname()
    for i, key in ipairs(keys) do
        local c = type(ns.db.chars[key]) == "table" and ns.db.chars[key] or {}
        local row = GetCharRow(i)
        row.key = key
        if surname then
            row.name:SetText(string.format("%s |cff888888level %s|r",
                ns.ClassColored(ns.CharFullName(c, key), c.class), tostring(c.level or "?")))
        else
            row.name:SetText(string.format("%s |cff888888%s, level %s|r",
                ns.ClassColored(c.name or key, c.class), tostring(c.realm or "?"), tostring(c.level or "?")))
        end
        row.show:SetChecked(not hidden[key])
        if key == current then row.delete:Disable() else row.delete:Enable() end
        row:Show()
    end
    for i = #keys + 1, #charRows do
        charRows[i].key = nil
        charRows[i]:Hide()
    end
    charPage:SetHeight(-charTop + #keys * ROW_H + 12)
    if shownPage and shownPage.frame == charPage then content:SetHeight(charPage:GetHeight()) end
end

---------------------------------------------------------------------------
-- The sections
---------------------------------------------------------------------------
local function Build(parent)
    host = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(host)
    scroll = CreateFrame("ScrollFrame", "PoogeyToolsSettingsScroll", host, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", NAV_W + 14, -24)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    content = CreateFrame("Frame", nil, scroll)
    content:SetSize(600, 1)
    scroll:SetScrollChild(content)
    scroll:SetScript("OnSizeChanged", function(_, w) content:SetWidth(w) end)

    -- What's shared and saved, whichever section shows.
    host.summary = host:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    host.summary:SetPoint("TOPLEFT", NAV_W + 20, -6)
    ns.Skin.Font(host.summary)

    local y = 0

    local function FinishPage()
        if f then f:SetHeight(-y + 12) end
    end
    local function SubHeading(text)
        y = y - 8
        local fs = f:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_LARGE)
        fs:SetPoint("TOPLEFT", 4, y)
        fs:SetText(text)
        local line = f:CreateTexture(nil, "ARTWORK")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetVertexColor(ns.Skin.Color("popEdge"))
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", 4, y - 18)
        line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y - 18)
        y = y - 26
    end
    -- Starts a section: a button on the left and an empty page. Everything
    -- below it, up to the next Page, goes on that page.
    local function Page(id, title, tip)
        FinishPage()
        f = CreateFrame("Frame", nil, content)
        f:SetPoint("TOPLEFT")
        f:SetPoint("TOPRIGHT")
        f:SetHeight(1)
        f:Hide()
        y = 0
        local b = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
        b:SetSize(NAV_W, NAV_H)
        b:SetPoint("TOPLEFT", 4, -4 - #pages * NAV_STEP)
        b:SetText(title)
        b:SetScript("OnClick", ns.Safe(function() ShowPage(id) end))
        TipOn(b, title, tip)
        ns.Skin.Button(b)
        pages[#pages + 1] = { id = id, title = title, frame = f, button = b }
        SubHeading(title)
    end
    local function Note(text, height)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        fs:SetPoint("TOPLEFT", 6, y)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y)
        fs:SetJustifyH("LEFT")
        fs:SetText(text)
        y = y - (height or 16)
        return fs
    end
    -- An edit box, not yet placed. get/set default to the Trade setting
    -- `key`. Saved when you press Enter or click away; Escape puts back
    -- what was saved.
    local function MakeBox(key, width, numeric, get, set)
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(width, 20)
        eb:SetAutoFocus(false)
        if numeric then eb:SetNumeric(true) end
        eb:SetMaxLetters(numeric and 3 or 2000)
        eb.Get = get or function() return tostring(S()[key] or "") end
        eb.Set = set or function(v) S()[key] = v end
        local function Save(self)
            local v = self:GetText()
            if v == self.Get() then return end   -- untouched: don't rewrite it
            if numeric then v = math.max(1, tonumber(v) or 1) end
            self.Set(v)
        end
        eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)   -- losing focus saves
        eb:SetScript("OnEditFocusLost", Save)
        eb:SetScript("OnEscapePressed", function(self) self:SetText(self.Get()); self:ClearFocus() end)
        boxes[#boxes + 1] = eb
        ns.Skin.Edit(eb)
        return eb
    end
    -- One row: a short name, then its box. The explanation is the tooltip
    -- (hover the name or the box). width nil = stretch with the window.
    local function Row(label, tip, key, width, numeric, get, set)
        local name = CreateFrame("Frame", nil, f)
        name:SetSize(LABEL_W, 20)
        name:SetPoint("TOPLEFT", 6, y)
        name:EnableMouse(true)
        name.text = name:CreateFontString(nil, "OVERLAY", ns.Skin.HEAD_SMALL)
        name.text:SetPoint("LEFT")
        name.text:SetPoint("RIGHT")
        name.text:SetJustifyH("LEFT")
        name.text:SetText(label)
        local eb = MakeBox(key, width or 200, numeric, get, set)
        eb:SetPoint("TOPLEFT", LABEL_W + 16, y)
        if not width then eb:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y) end
        TipOn(name, label, tip)
        TipOn(eb, label, tip)
        y = y - ROW_H
        return eb
    end
    local function Check(label, get, set, tip, indent)
        local cb = CreateFrame("CheckButton", nil, f, "UICheckButtonTemplate")
        cb:SetSize(22, 22)
        cb:SetPoint("TOPLEFT", 2 + (indent or 0), y + 2)
        cb.label = cb:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        cb.label:SetPoint("LEFT", cb, "RIGHT", 2, 0)
        cb.label:SetText(label)
        cb:SetScript("OnClick", function(self)
            set(self:GetChecked() and true or false)
            if ns.RefreshUI then ns.RefreshUI() end
        end)
        cb.get = get
        TipOn(cb, label, tip)
        checks[#checks + 1] = cb
        ns.Skin.Check(cb)
        y = y - 22
        return cb
    end

    -- A tick box for a default-on setting in ns.db.settings.
    local function GCheck(label, key, tip, after)
        local get, set = OnByDefault(key, after)
        return Check(label, get, set, tip)
    end

    -- A button that picks a sound, on the row of the tick box just made.
    -- The list opens again after a pick, so several can be tried in a row.
    local function SoundPick(which, tip)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(150, 20)
        b:SetPoint("TOPLEFT", 236, y + 23)
        b:SetText(ns.SoundName(which))
        local function Open()
            ns.Skin.Choose(b, ns.SoundChoices(which), ns.Safe(function(key)
                ns.PickSound(which, key)
                b:SetText(ns.SoundName(which))
                Open()
            end))
        end
        b:SetScript("OnClick", ns.Safe(Open))
        b.which = which
        TipOn(b, "Choose the sound", tip)
        ns.Skin.Button(b)
        ns.Skin.ChoiceButton(b)
        soundButtons[#soundButtons + 1] = b
    end

    -- A button with what it does written beside it. `run` is a function or
    -- a slash command; `ask` (a question) makes it ask first.
    local function Action(label, text, tip, run, ask)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(168, 20)
        b:SetPoint("TOPLEFT", 6, y)
        b:SetText(label)
        b:SetScript("OnClick", ns.Safe(function()
            if ask then
                StaticPopup_Show("POOGEYTOOLS_CONFIRM", ask, nil, run)
            elseif type(run) == "string" then
                Run(run)
            else
                run()
            end
        end))
        TipOn(b, label, tip)
        ns.Skin.Button(b)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("TOPLEFT", 184, y - 4)
        fs:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y - 4)
        fs:SetJustifyH("LEFT")
        if fs.SetWordWrap then fs:SetWordWrap(false) end
        fs:SetText(text)
        y = y - ROW_H
        return b, fs
    end

    ---------------------------------------------------------------- messages
    Page("messages", "Your messages", "What each button whispers or posts, what people are told while you're away, and whisper history.")
    Note("With Party picked in Conversations, the buttons under the chat post to your group (Missing only whispers). Press Enter to save.")
    Row("Got you", "Whispered straight away when you click Got you. Blank: Got you only opens a whisper to them.", "reply")
    Row("Ask", "Sent when you click Ask, to find out what enchant they want. Blank = Ask sends nothing.", "ask")
    Row("Mats + tip", "Your price line, sent by Mats + tip when they ask what it costs. Blank = none.", "price")
    Row("Minimum tip", "Your line for Crusader and +4 stats, sent by Minimum tip in Conversations, or /poogey cru. Blank = none.", "crusader")
    Row("Tip", "A friendly tip nudge, sent by Tip reminder in Conversations and Tip? on the enchant popup. Blank = none, and hides Tip?.", "tipAsk")
    Row("Location", "Where to find you, sent by Location in Conversations. Change it when you stand somewhere else. Blank = none.", "whereMsg")
    Row("Missing", "Whispered by Missing in Conversations when they're short on mats. {enchant} = what they asked for, {mats} = what's missing and how many. Blank = none.", "missMsg")
    Row("Thanks", "Your thank-you, whispered once per person when you click Thanks (or press its key). Blank = Thanks only marks them done.", "thanks")
    Row("Heads-up", "Posted to party or raid chat by Heads-up once your group has 4 or more (get your mats ready). Blank = none.", "partyReady")
    Row("Shout-out", "Posted to party or raid chat after each enchant you do, for anyone, and by Shout. Needs you in a party or raid. "
        .. "{me} = you, {name} = them (first and last names), {enchant} = what you put on, {item} = their item, linked. Blank = never posted.", "shoutLine")
    Check("Post the shout-out to my party or raid after every enchant",
        function() return S().shoutAuto ~= false end, function(v) S().shoutAuto = v end,
        "Once, right after the trade goes through (the one you accepted). Off: only the Shout button posts it.")
    Check("Say what the mats cost when I send recipes",
        function() return S().sendCost ~= false end, function(v) S().sendCost = v end,
        "Adds \"(mats ~34g on AH)\" behind each recipe, from your last auction house scan (Auctionator) and My BoP prices. "
            .. "Left out when a mat has no price, too few are for sale, or the scan is over 3 days old. Off: only you see the cost.")
    Action("My BoP prices", "What you ask for mats that bind to you, per enchant.",
        "Some enchants take mats that bind when picked up, so buyers pay you for yours. "
            .. "Also opens from the mat counts at the top of Conversations.",
        function() ns.ToggleBopPrices(host) end)

    ------------------------------------------------------------------ breaks
    y = y - 6
    SubHeading("Breaks")
    Note("The Break button: click for a short break, Shift-click for a long one. {time} becomes the server time you'll be back.")
    Row("Short: tell group", "Posted to your party or raid when you take a short break. Blank = the group isn't told.", "brbMsg")
    Row("Short: auto-reply", "What the game answers anyone who whispers you during a short break (/afk). Blank = the line above.", "brbReply")
    Row("Short: minutes", "How long a short break is, for {time}.", "brbMinutes", 40, true)
    Check("A short break also sets /afk, so the game answers whispers with the auto-reply",
        function() return S().brbAfk ~= false end, function(v) S().brbAfk = v end,
        "Off: a short break only tells your group and pauses work.")
    Row("Back: tell group", "Posted to your party or raid when you press Back after a short break. Blank = none.", "backMsg")
    Row("Long: auto-reply", "What the game answers anyone who whispers you during a long break (/dnd). Blank = no auto-reply.", "lunchReply")
    Row("Long: minutes", "How long a long break is, for {time}.", "lunchMinutes", 40, true)

    y = y - 6
    SubHeading("Whisper history")
    Note("History covers this account. Turning it off erases only this character's saved Conversations and Archive.")
    Check("Keep whisper history on this account",
        function() return ns.ChatsKeeping and ns.ChatsKeeping() or false end,
        function(v)
            if v then
                if ns.ChatsSetKeep then ns.ChatsSetKeep(true) end
            else
                StaticPopup_Show("POOGEYTOOLS_FORGET_CHATS")   -- asks first: it deletes saved chat
            end
        end,
        "Saves Conversations separately for each character. Turning this off asks first. "
            .. "Trade requests can still keep recent lines. Raid crew sharing has its own switches in the Raid crew section.")

    ------------------------------------------------------------------- board
    Page("board", "Board", "Which chat posts count as buyers.")
    Note("Which chat posts the Board catches, from every channel you're in plus /say and /yell, while you're clocked in.")
    Row("Watch words", "A post needs one of these to show on the Board. Comma separated; part of a word is enough.", "words")
    Check("Only show posts that also have a buyer word",
        function() return S().requireBuyer end, function(v) S().requireBuyer = v end,
        "Keeps other enchanters' adverts off the Board: a post must also have one of the buyer words below.")
    Row("Buyer words", "Words buyers use (lf, wtb, need...). Comma separated, whole words.", "buyers")
    Row("Ignore words", "A post with one of these is hidden (wts, selling...). Comma separated, whole words.", "ignore")
    do
        local rep = Check("Hide players who post more than",
            function() return S().repeatFilter end, function(v) S().repeatFilter = v end,
            "Hides someone who keeps posting (usually an advert) until you /reload or press Unhide.")
        local repBox = MakeBox("repeatMax", 30, true)
        TipOn(repBox, "Posts allowed", "How many posts in 15 minutes someone may make before they're hidden.")
        repBox:SetPoint("LEFT", rep.label, "RIGHT", 8, 0)
        local repText = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        repText:SetPoint("LEFT", repBox, "RIGHT", 4, 0)
        repText:SetText("times in 15 minutes")
        y = y - 4

        hiddenText = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
        hiddenText:SetPoint("TOPLEFT", 28, y)
        hiddenText:SetPoint("TOPRIGHT", f, "TOPRIGHT", -96, y)
        hiddenText:SetJustifyH("LEFT")
        if hiddenText.SetWordWrap then hiddenText:SetWordWrap(false) end   -- a long list ends in "..."
        local unhide = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        unhide:SetSize(76, 18)
        unhide:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y + 2)
        unhide:SetText("Unhide")
        unhide:SetScript("OnClick", ns.Safe(function()
            if ns.TradeUnhidePosters then ns.TradeUnhidePosters() end
        end))
        TipOn(unhide, "Unhide", "Show everyone hidden as a repeat poster this session again.")
        ns.Skin.Button(unhide)
        y = y - 24
    end
    Row("Blocked players", "Players whose posts never show on the Board. Comma separated; Block in the right-click menu adds one.",
        "blocked", nil, false,
        function() return ns.TradeBlockedText and ns.TradeBlockedText() or "" end,
        function(v) if ns.TradeSetBlockedText then ns.TradeSetBlockedText(v) end end)
    do
        local expire = Row("Keep posts (min)", "A post leaves the Board after this many minutes.", "expire", 40, true)
        local reset = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        reset:SetSize(150, 20)
        reset:SetPoint("LEFT", expire, "RIGHT", 16, 0)
        reset:SetText("Default word lists")
        reset:SetScript("OnClick", ns.Safe(function()
            if ns.TradeDefaultWords then ns.TradeDefaultWords() end
            if ns.RefreshUI then ns.RefreshUI() end
        end))
        TipOn(reset, "Default word lists", "Put the watch, buyer and ignore words back to the ones Poogey Tools came with.")
        ns.Skin.Button(reset)
    end

    --------------------------------------------------------------- automatic
    Page("auto", "Automatic", "What runs or shows up by itself: invites, popups, floating windows, item tooltips and your riding trinket.")
    Note("Inviting and declining run only while you're clocked in. A Break or the Auto button in Conversations pauses both.")
    do
        local get, set = TradeOn("autoInvite")
        Check("Invite anyone who whispers just \"inv\" or \"invite\"", get, set,
            "A short whisper like \"inv\", \"inv pls\" or \"invite me\" gets an invite right away.")
        Check("Inviter: invite buyers from their chat posts, right away",
            function() return S().autoInvitePosts == true end, function(v) S().autoInvitePosts = v and true or nil end,
            "For posts that clearly ask for an enchant you know, or for an enchanter (\"LF crusader\", \"LF enchanter\"). Adverts, group posts, "
                .. "item buyers, unclear posts and most non-English ones are left on the Board. Once per person in 30 minutes, not again after they decline, "
                .. "not when they mention a slot enchanters can't do (helm, legs, shoulders, belt, ring) or only name Undercity or Thunder Bluff, and never while you're in a raid or a dungeon. Hover a Board post to see what it would do. Sends no whisper. The same switch as Inviter at the top of Conversations.")
        get, set = TradeOn("autoDecline")
        Check("Decline group invites while I work", get, set,
            "Turns the invite down for you and brings their row up as Waiting so you can Ask what they need. Your own characters still get through. With this off (or on a break) you get the game's normal popup, and the inviter is still put in Conversations.")
        get, set = TradeOn("starSelf")
        Check("Remind me to put the star marker on myself when a group forms", get, set,
            "A chat line when you invite someone or a group forms while you work. Addons can't place the star: see /poogey star.")
        get, set = TradeOn("regAlert")
        Check("Cheer when a customer reaches visit 3, 5, 10, 25...", get, set,
            "A chat line and a sound, for you only. Nothing is sent to them.")
    end

    -------------------------------------------------------------- on screen
    y = y - 6
    SubHeading("On screen")
    do
        local function popup() if ns.RefreshEnchantPopup then ns.RefreshEnchantPopup() end end
        GCheck("Enchant popup: clickable enchants for their item during a trade", "enchantPopup",
            "When they put an item in Will not be traded, a list of your enchants for it: click one to put it on. Needs your Enchanting window open.", popup)
        besideCheck = Check("...beside Conversations instead of under the trade window",
            function() return G().enchantPopupBeside == true end,
            function(v) G().enchantPopupBeside = v and true or false; popup() end,
            "It then also shows for mats-only trades, with just Accept trade.", 24)
        local get, set = TradeOn("matsPanel")
        Check("Mats helper under the trade window while working", get, set,
            "What's ready, what's ready after this trade, and what's missing.")
    end
    Check("Floating gold-per-hour window while working (hidden while Conversations is open)",
        function() return G().gphShowWindow ~= false end,
        function(v) if ns.GphSetWindowShown then ns.GphSetWindowShown(v) end end,
        "A small window with your time, net gold and gold per hour, plus Break. Counting carries on either way.")
    GCheck("Raid mode: open the Boss report by itself on bosses", "raidGroup",
        "Everyone's damage or healing during the fight, and how they did after it. Off: open it with Boss report on the Raid tab (Consumables) or a click on a raid mode icon.",
        function() if ns.RaidReviewRefresh then ns.RaidReviewRefresh() end end)
    GCheck("Item tooltips: what an item disenchants into, and its value", "deTooltip", "Adds lines to green, blue and purple armor and weapon tooltips: each mat, its chance and the average value.")

    y = y - 6
    SubHeading("Riding")
    GCheck("Wear Carrot on a Stick while riding (bottom trinket slot)", "carrot",
        "Puts it on when you mount, if it's in your bags, and puts your own trinket back when you get off. "
            .. "Gear can't be swapped in combat: if a fight starts while you ride, your trinket comes back when the fight ends. "
            .. "A trinket you click to use may need about 30 seconds after going back on.",
        function() if ns.CarrotChanged then ns.CarrotChanged() end end)

    ------------------------------------------------------------------ alerts
    Page("alerts", "Alerts and sounds", "Sounds, cooldown alerts and chat notices.")
    Check("Mute everything",
        function() return ns.SoundMuted ~= nil and ns.SoundMuted() end, function(v) if ns.SetSoundMuted then ns.SetSoundMuted(v) end end,
        "Turns off all sound in this WoW window: the game, Poogey Tools and every other addon, boss warnings too. With Keep WoW quiet on, the game's sound key (normally Ctrl+S) does the same. "
            .. "Your other WoW window has its own. A /reload keeps it; after closing WoW, the window you closed last decides for both accounts.")
    Check("Keep WoW quiet: only play addon sounds",
        function() return ns.QuietGame ~= nil and ns.QuietGame() end, function(v) if ns.SetQuietGame then ns.SetQuietGame(v) end end,
        "For playing with the sound off. Turns off the game's own music, effects (combat, spells, whispers), ambience and voices, so you still hear Poogey Tools, also while WoW is in the background. "
            .. "Other addons' alerts, such as boss warnings, may still play. WoW must not be muted in the Windows volume mixer. "
            .. "Tick or untick it on both accounts. It's set again each time you log in, but a mute stays; untick it to get your old sound settings back. Still silent with this off? Untick Mute everything, or tick and untick this once.")
    GCheck("Sound when an invite goes out", "inviteSound",
        "Plays when you or the Inviter invite someone. Inviting several at once makes one sound.")
    SoundPick("invite", "Click a sound to hear it and keep it. The list stays open so you can try more: click outside it when you're done. Each account has its own choice.")
    Check("Sound when someone whispers me",
        function() return S().whisperSound end, function(v) S().whisperSound = v end,
        "Plays for every whisper while you're clocked in. With Keep WoW quiet on it plays off the clock too, as the game's own whisper sound is off then.")
    SoundPick("whisper", "Click a sound to hear it and keep it. The list stays open so you can try more: click outside it when you're done. Each account has its own choice. "
        .. "Without Keep WoW quiet, the game also plays its own whisper sound, and this can't change that one. New Board posts keep the standard whisper sound.")
    Check("Sound for new Board posts and group requests while working",
        function() return S().sound end, function(v) S().sound = v end,
        "A short sound when someone new posts on the Board, invites you, or asks to join your group.")
    do
        local get, set = TradeOn("partySound")
        Check("Sound for party chat from others while working", get, set,
            "A short ping when someone else talks in party or raid chat while you're clocked in.")
    end
    GCheck("List ready cooldowns in chat when I log in", "loginSummary", "One chat line per ready cooldown, a few seconds after you log in.")
    GCheck("Alert when a cooldown becomes ready while I'm online", "readyAlert", "An on-screen alert the moment a tracked cooldown finishes.")
    GCheck("Play a sound with cooldown alerts", "alertSound", "Off: cooldown alerts are silent.")
    GCheck("Keep a \"Cooldowns ready\" box on screen until I close it", "readyBox",
        "A small box listing every cooldown that's ready. The button below brings it back after you close it.", function() if ns.RefreshReadyBox then ns.RefreshReadyBox() end end)
    GCheck("Tell me when consumables are cheap", "consumeDeals",
        "A chat line only you see when an Auctionator scan finds something on your Consumables list at least 15% under its usual price, once per item each time you log in or reload. "
            .. "Consumables on the Raid tab also turns green. It follows the list picked there (Shadow or Healing).")
    GCheck("Tell me when a newer Poogey Tools is out", "updateNotice", "One chat line and a gold Update! note in this window when your other account or another player runs a newer version.")

    y = y - 6
    Action("Test the sounds", "Plays the invite sound, then the whisper sound.",
        "Plays both, even if they're switched off above, and says in chat what to check if you hear nothing.",
        function() if ns.TestSounds then ns.TestSounds() end end)
    Action("Show the box now", "Brings the Cooldowns ready box back after you closed it.",
        "Opens the Cooldowns ready box again, if a cooldown is ready.", "cdbox")
    Action("Show hidden cooldowns", "Undoes every right-click \"stop showing\" in that box.",
        "Every ready cooldown shows in the box again.", "cdbox unhide")

    ---------------------------------------------------------------- raid crew
    Page("crew", "Raid crew", "Who you share raids with, and what they see.")
    for _, it in ipairs(ns.CrewSettingsList and ns.CrewSettingsList() or {}) do
        if it.kind == "note" then
            Note(it.label, 32)   -- two lines
        elseif it.kind == "row" then
            Row(it.label, it.tip, nil, nil, nil, it.get, it.set)
        else
            Check(it.label, it.get, it.set, it.tip)
        end
    end

    -------------------------------------------------------------- characters
    Page("chars", "Characters", "Watched factions, and which characters show.")
    charPage = f
    Row("Watched factions", "The factions the Rep view shows (tick All factions there to see every one). Comma separated; part of a name is enough for one your characters have met. "
        .. "Take a name out to stop watching it. Press Enter to save.", "watchedFactions", nil, false,
        function() return ns.WatchedFactionsText and ns.WatchedFactionsText() or "" end,
        function(v) if ns.SetWatchedFactionsText then ns.SetWatchedFactionsText(v) end end)
    -- Where the "realm" is really a surname (WoW Forever) this setting
    -- would hide every other character, so it isn't offered there (its
    -- saved value is kept).
    realmCheck = Check("Only show characters on the current realm",
        function() return G().currentRealmOnly == true end,
        function(v) G().currentRealmOnly = v end,
        "Hides characters from other realms on the Characters tab. Nothing is deleted.")
    Note("Untick a character to hide it. Delete removes its saved data (asks first).")
    charTop = y - 2   -- the list goes here (DrawChars), last on its page

    -------------------------------------------------------- accounts & tools
    Page("tools", "Accounts & tools", "Link your accounts, copy keybinds, updates, and fixes for when something is off.")
    Note("Answers show in your chat window.")
    do
        -- Not one of `boxes`: clicking away must not send a link request.
        local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
        eb:SetSize(162, 20)
        eb:SetPoint("TOPLEFT", 12, y)
        eb:SetAutoFocus(false)
        eb:SetMaxLetters(60)
        ns.Skin.Edit(eb)
        host.linkBox = eb
        local function Link()
            local name = strtrim(eb:GetText() or "")
            eb:ClearFocus()
            if name == "" then ns.Print("type the name of the character on your other account first.") return end
            eb:SetText("")
            Run("link " .. name)
        end
        eb:SetScript("OnEnterPressed", ns.Safe(Link))
        eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
        local tip = "Type the character you're playing on your other account, then click Link and accept the popup over there. "
            .. "Both accounts then share characters, banks and Sales history."
        TipOn(eb, "Other account's character", tip)
        local b = CreateFrame("Button", nil, f, "UIPanelButtonTemplate")
        b:SetSize(60, 20)
        b:SetPoint("LEFT", eb, "RIGHT", 10, 0)
        b:SetText("Link")
        b:SetScript("OnClick", ns.Safe(Link))
        TipOn(b, "Link", tip)
        ns.Skin.Button(b)
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
        fs:SetPoint("LEFT", b, "RIGHT", 10, 0)
        fs:SetText("Link the character you're on in your other account.")
        y = y - ROW_H
    end
    Action("Show links", "Your linked accounts, and whether they're online.", "Lists them in chat.", "link")
    Action("Sync now", "Look for your other account right away.", "They find each other by themselves after login; this is for when they didn't.", "sync")
    Action("Unlink", "Stop sharing with every linked account.", "Asks first. Characters already shared stay listed.", "unlink",
        "Stop sharing with all your linked accounts?\n\nCharacters already shared stay listed.")
    Action("PC sync status", "Whether your other PC's data arrives.", "Shows in chat what PC sync last did.", "pcsync")
    Action("Check for updates", "Your version, and the newest one seen.", "Shows both in chat, and how to update.", "update")

    y = y - 6
    SubHeading("Keybinds")
    Action("Copy to other account", "Send this account's keybinds to your linked account.",
        "Your other account gets a popup and nothing changes there until you accept it.", "keybinds send")
    Action("Accept keybinds", "Use the keybinds your other account sent.", "The same as accepting the popup, for when you closed it. Asks first.", "keybinds accept",
        "Use the keybinds your other account sent?\n\nThis replaces every keybind you have now. Put old keybinds back undoes it.")
    Action("Put old keybinds back", "Undo the last copy on this account.", "Asks first. Click it again to swap back.", "keybinds undo",
        "Put back the keybinds from before the last copy?\n\nThis replaces every keybind you have now.")

    y = y - 6
    SubHeading("Fix something")
    Action("Reset game windows", "Put the trade and Enchanting windows and the Leveling arrow back where they started.",
        "For when you dragged one somewhere awkward.", "resetwindows")
    Action("Enchant corrections", "Messages you said were read as the wrong enchant.",
        "Opens them as text you can copy and send, so the reading itself can be fixed. You can also forget them all there.",
        function() if ns.ShowEnchantFixes then ns.ShowEnchantFixes() end end)
    Action("Learned recipe names", "List the names the Recipe sender picked up from buyers.", "Shows them in chat.", "aliases")
    Action("Forget learned names", "Start those over.", "Asks first.", "aliases clear",
        "Forget every recipe name the Recipe sender has learned?")
    Action("Forget my enchants", "Read this character's enchants again from scratch.",
        "For after dropping Enchanting. Asks first. Also clears this character's Recipes checklist.", "adforget",
        "Forget this character's known enchants and its Recipes checklist?\n\nOpening your Enchanting window reads them again.")

    y = y - 6
    SubHeading("Report a bug")
    Action("Show Lua errors", "Poogey Tools errors as text you can copy.", "Click Select all, press Ctrl+C, and paste it to Poogey.", "errors")
    Action("Debug info", "Details about your game that help find a bug.", "Prints them in chat.", "debug")
    Action("Last trade", "What the trade list saw on your last trade.", "Click it right after a trade that listed the wrong items or didn't post your shout-out. Shows in chat.", "tradelog")
    FinishPage()

    ns.Skin.Scroll(scroll)
    for _, p in ipairs(pages) do ns.Skin.Fonts(p.frame, 0) end
    ShowPage(G().settingsPage)
    for _, cb in ipairs(checks) do
        cb:SetHitRectInsets(0, -(cb.label:GetStringWidth() + 4), 0, 0)
    end
    return host
end

---------------------------------------------------------------------------
-- Tab hooks (UI.lua)
---------------------------------------------------------------------------
function ns.CreateSettingsPanel(parent)
    return host or Build(parent)
end

-- Picks a section; the tab itself is opened by the caller.
function ns.ShowSettingsPage(id)
    if host then ShowPage(id) else G().settingsPage = id end
end

-- Runs every second while the tab is showing: cheap, and never touches a
-- box you're typing in.
function ns.RefreshSettingsPanel()
    if not host or not host:IsVisible() or not ns.db then return end
    local function state(v) return v and "|cff87e5a5on|r" or "|cffbbbbbboff|r" end
    host.summary:SetText("History " .. state(ns.ChatsKeeping and ns.ChatsKeeping())
        .. "    Auto-join crew " .. state(ns.CrewAutoGroup and ns.CrewAutoGroup())
        .. "    Recruiting text " .. state(ns.CrewTalkSharing and ns.CrewTalkSharing()))
    for _, cb in ipairs(checks) do cb:SetChecked(cb.get() and true or false) end
    for _, b in ipairs(soundButtons) do b:SetText(ns.SoundName(b.which)) end
    for _, eb in ipairs(boxes) do
        if not eb:HasFocus() then
            local v = eb.Get()
            if eb:GetText() ~= v then eb:SetText(v) end
        end
    end
    if besideCheck then
        if G().enchantPopup ~= false then besideCheck:Enable() else besideCheck:Disable() end
    end
    if realmCheck then realmCheck:SetShown(not ns.RealmIsSurname()) end
    local names = ns.TradeHiddenPosters and ns.TradeHiddenPosters() or {}
    hiddenText:SetText(#names == 0 and "Nobody hidden as a repeat poster this session."
        or ("Hidden this session (" .. #names .. "): " .. table.concat(names, ", ")))
    DrawChars()
end
