-- PoogeyTools: Settings
-- The Settings tab of the main window: every switch and message in one
-- scrolling page, under headings (Your messages, Breaks, Board, Automatic,
-- Alerts and sounds, Windows, Conversations, Characters). /poogey config
-- and the Settings button in Conversations open it.
--
-- Nothing is stored here: each control reads and writes the setting where
-- it has always lived (Trade's settings table through ns.TradeSettings(),
-- or ns.db.settings), with the same "nil means on" defaults.
-- The tab's second view, Trade ad, hosts the ad editor (TradeAds.lua).

local _, ns = ...

local host, scroll, f            -- container, scroll frame, scrolled content
local boxes, checks = {}, {}
local charRows = {}
local charTop = 0                -- y of the first character row
local charSig                    -- what the character list last drew
local hiddenText, realmCheck, besideCheck
local adHost

local LABEL_W = 124              -- the name column in front of an edit box
local ROW_H = 24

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

---------------------------------------------------------------------------
-- Character list (last on the page, so it can grow)
---------------------------------------------------------------------------
local function GetCharRow(i)
    local row = charRows[i]
    if row then return row end
    row = CreateFrame("Frame", nil, f)
    row:SetHeight(ROW_H)
    row:SetPoint("TOPLEFT", f, "TOPLEFT", 4, charTop - (i - 1) * ROW_H)
    row:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, charTop - (i - 1) * ROW_H)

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
    f:SetHeight(-charTop + #keys * ROW_H + 12)
end

---------------------------------------------------------------------------
-- The page
---------------------------------------------------------------------------
local function Build(parent)
    host = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(host)
    scroll = CreateFrame("ScrollFrame", "PoogeyToolsSettingsScroll", host, "UIPanelScrollFrameTemplate")
    scroll:SetPoint("TOPLEFT", 4, -30)
    scroll:SetPoint("BOTTOMRIGHT", -24, 4)
    f = CreateFrame("Frame", nil, scroll)
    f:SetSize(600, 500)
    scroll:SetScrollChild(f)
    scroll:SetScript("OnSizeChanged", function(_, w) f:SetWidth(w) end)

    local sections = {}
    local jump = CreateFrame("Button", nil, host, "UIPanelButtonTemplate")
    jump:SetSize(148, 22)
    jump:SetPoint("TOPLEFT", 4, -3)
    jump:SetText("Jump to section")
    jump:SetScript("OnClick", ns.Safe(function(self)
        for _, eb in ipairs(boxes) do if eb:HasFocus() then eb:ClearFocus() end end
        ns.Skin.Choose(self, sections, function(offset)
            scroll:SetVerticalScroll(math.min(offset, math.max(0, f:GetHeight() - scroll:GetHeight())))
        end)
    end))
    TipOn(jump, "Jump to section", "Choose a heading to go straight to it. Any message you're editing will be saved.")
    ns.Skin.Button(jump)
    ns.Skin.ChoiceButton(jump)
    host.summary = host:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    host.summary:SetPoint("LEFT", jump, "RIGHT", 10, 0)
    ns.Skin.Font(host.summary)

    local y = -6

    local function Heading(text)
        y = y - 8
        sections[#sections + 1] = { text, -y - 4 }
        local fs = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
        fs:SetPoint("TOPLEFT", 4, y)
        fs:SetText(text)
        local line = f:CreateTexture(nil, "ARTWORK")
        line:SetTexture("Interface\\Buttons\\WHITE8x8")
        line:SetVertexColor(1, 0.82, 0, 0.35)
        line:SetHeight(1)
        line:SetPoint("TOPLEFT", 4, y - 18)
        line:SetPoint("TOPRIGHT", f, "TOPRIGHT", -12, y - 18)
        y = y - 26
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
        eb:SetScript("OnEnterPressed", function(self) Save(self); self:ClearFocus() end)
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
        name.text = name:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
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

    ---------------------------------------------------------------- messages
    Heading("Your messages")
    Note("What each button whispers. Press Enter to save. Hover a name for details.")
    Row("Got you", "Whispered straight away when you click Got you. Blank: Got you only opens a whisper to them.", "reply")
    Row("Ask", "Whispered when you click Ask, to find out what enchant they want. Blank = Ask sends nothing.", "ask")
    Row("Mats + tip", "Your price line, whispered by Mats+tip when they ask what it costs. Blank = none.", "price")
    Row("Cru", "Your Crusader price, whispered by Cru or /poogey cru. Blank = none.", "crusader")
    Row("Tip", "A friendly tip nudge, whispered by Tip in Conversations and Tip? on the enchant popup. Blank = none, and hides Tip?.", "tipAsk")
    Row("Thanks", "Your thank-you, whispered once per person when you click Thanks (or press its key). Blank = Thanks only marks them done.", "thanks")
    Row("Thanks (regulars)", "Whispered instead of Thanks from a customer's 2nd visit. {n} becomes their visit number. Blank = use Thanks.", "regThanks")
    Row("Poor", "Your no-tip line, whispered by Poor instead of the thank-you. Blank = none, and hides Poor.", "noTip")
    Row("Heads-up", "Posted to party or raid chat by Heads-up once your group has 4 or more (get your mats ready). Blank = none.", "partyReady")
    local shoutTip = "Posted to party or raid chat after you enchant someone in your group, a nudge if they forgot to tip. "
        .. "Each post picks one of the filled Shout-out lines at random. "
        .. "{me} = you, {name} = them, {enchant} = what you put on. Blank = not used."
    Row("Shout-out", shoutTip, "partyShout")
    for i = 2, 5 do Row("Shout-out " .. i, shoutTip, "partyShout" .. i) end
    Check("Post a shout-out after every trade where I put an enchant on someone in my group",
        function() return S().shoutOnTrade ~= false end, function(v) S().shoutOnTrade = v end,
        "Right after the trade goes through (the one you accepted), naming that trade's enchant. Off: only Shout, Thanks and Poor post it.")
    Check("Thanks and Poor also post the shout-out (if they're still in your group)",
        function() return S().shoutOnThanks ~= false end, function(v) S().shoutOnThanks = v end,
        "Only if none was posted for them in the last 15 minutes, and only when the trade list saw an enchant you gave them.")

    ------------------------------------------------------------------ breaks
    Heading("Breaks")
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

    ------------------------------------------------------------------- board
    Heading("Board")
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
    Heading("Automatic")
    Note("While working, Trade can invite buyers and decline incoming invites. Break pauses both.")
    do
        local get, set = TradeOn("autoInvite")
        Check("Invite anyone who whispers just \"inv\" or \"invite\"", get, set,
            "A short whisper like \"inv\", \"inv pls\" or \"invite me\" gets an invite right away.")
        get, set = TradeOn("autoDecline")
        Check("Decline group invites while I work", get, set,
            "Turns the invite down for you and brings their row up as New so you can Ask what they need. Your own characters still get through. With this off (or on a break) you get the game's normal popup, and the inviter is still put in Conversations.")
        get, set = TradeOn("starSelf")
        Check("Remind me to put the star marker on myself when a group forms", get, set,
            "A chat line when you invite someone or a group forms while you work. Addons can't place the star: see /poogey star.")
        get, set = TradeOn("regAlert")
        Check("Celebrate regulars: \"Back!\" on a returning customer, cheers at visit 3, 5, 10...", get, set,
            "Shown to you only. Nothing is sent to them.")
    end

    ------------------------------------------------------------------ alerts
    Heading("Alerts and sounds")
    Check("Sound for new Board posts and whispers while working",
        function() return S().sound end, function(v) S().sound = v end,
        "A short sound when someone new posts on the Board or whispers you.")
    do
        local get, set = TradeOn("partySound")
        Check("Sound for party chat from others while working", get, set,
            "A short ping when someone else talks in party or raid chat while you're clocked in.")
    end
    GCheck("List ready cooldowns in chat when I log in", "loginSummary", "One chat line per ready cooldown, a few seconds after you log in.")
    GCheck("Alert when a cooldown becomes ready while I'm online", "readyAlert", "An on-screen alert the moment a tracked cooldown finishes.")
    GCheck("Play a sound with cooldown alerts", "alertSound", "Off: cooldown alerts are silent.")
    GCheck("Keep a \"Cooldowns ready\" box on screen until I close it", "readyBox",
        "A small box listing every cooldown that's ready. /poogey cdbox brings it back after you close it.", function() if ns.RefreshReadyBox then ns.RefreshReadyBox() end end)
    GCheck("Tell me when a newer Poogey Tools is out", "updateNotice", "One chat line and a gold Update! note in this window when your other account or another player runs a newer version.")

    ----------------------------------------------------------------- windows
    Heading("Windows")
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
        "A small window with your time, net gold and gold per hour, plus Break and Post ad. Counting carries on either way.")
    GCheck("Item tooltips: what an item disenchants into, and its value", "deTooltip", "Adds lines to green, blue and purple armor and weapon tooltips: each mat, its chance and the average value.")

    ----------------------------------------------------------- conversations
    Heading("Conversations")
    Check("Compact Conversations", function() return G().chatsCompact == true end,
        function(v) if ns.ChatsSetCompact then ns.ChatsSetCompact(v) end end,
        "Hide the Recipe sender, trades and group tools. Show two Board posts. Press Full in Conversations to restore them.")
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
            .. "Trade requests can still keep recent lines. Raid crew sharing has its own switches below.")

    ---------------------------------------------------------------- raid crew
    Heading("Raid crew")
    Note("Group members with the addon share the raid plan, loot and who was asked. Recruiting text, and ending a plan someone else started, are for friends added below.")
    Row("Crew", "First names, separated by commas. Press Enter to save. Same as /poogey crew add <name>. "
            .. "Add each other to share plans before you're grouped, and recruiting text.", nil, nil, nil,
        function() return ns.CrewMembersText and ns.CrewMembersText() or "" end,
        function(v) if ns.CrewSetMembersText then ns.CrewSetMembersText(v) end end)
    Check("People in my group or raid who run the addon join my crew while we're grouped",
        function() return ns.CrewAutoGroup and ns.CrewAutoGroup() or false end,
        function(v) if ns.CrewSetAutoGroup then ns.CrewSetAutoGroup(v) end end,
        "On: no need to add them. Anyone in your party or raid running Poogey Tools or Poogey Raid shares the raid plan, loot and who-was-asked with you "
            .. "until one of you leaves the group. Off: only the names above.")
    Check("Share everyone I whisper with my crew (not just Group tab whispers)",
        function() return ns.CrewSharing and ns.CrewSharing() or false end,
        function(v) if ns.CrewSetSharing then ns.CrewSetSharing(v) end end,
        "On: your crew sees who you whispered in the last 2 hours and whether they said yes or no (the words only for recruiting chats, see the next box). "
            .. "Left out: your own characters, Trade customers, enchant whispers, and anything while you're clocked in.")
    Check("Share my whispers with players I'm recruiting (the words, not just who)",
        function() return ns.CrewTalkSharing and ns.CrewTalkSharing() or false end,
        function(v) if ns.CrewTalkSetSharing then ns.CrewTalkSetSharing(v) end end,
        "On: your saved crew reads your whispers with players from Group tab buttons, the raid plan's roster, and people "
            .. "answering the raid ad, and you read theirs. Other chats, guildmates, Trade customers and anything while "
            .. "you're clocked in are never shared. Off: also takes your lines off their screens.")
    Check("Use my crew's offer and ask-to-join wording while a raid plan is on",
        function() return ns.RaidUseShared and ns.RaidUseShared() or false end,
        function(v) if ns.RaidSetUseShared then ns.RaidSetUseShared(v) end end,
        "On: when someone in your crew sends new wording (/poogey raid offer <text>), your Group tab Whisper buttons use it "
            .. "until the raid plan ends. Your own Setup text is never changed. Off: always your own wording.")

    -------------------------------------------------------------- characters
    Heading("Characters")
    Check("Rep view: show every faction my characters have met",
        function() return G().repShowAll == true end,
        function(v) G().repShowAll = v end,
        "Off: only the watched factions. Add one with /poogey watch <faction>, remove one with /poogey unwatch <faction>.")
    -- Where the "realm" is really a surname (WoW Forever) this setting
    -- would hide every other character, so it isn't offered there (its
    -- saved value is kept).
    realmCheck = Check("Only show characters on the current realm",
        function() return G().currentRealmOnly == true end,
        function(v) G().currentRealmOnly = v end,
        "Hides characters from other realms on the Characters tab. Nothing is deleted.")
    Note("Untick a character to hide it. Delete removes its saved data (asks first).")
    charTop = y - 2

    ns.Skin.Scroll(scroll)
    ns.Skin.Fonts(f, 0)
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

-- Runs every second while the tab is showing: cheap, and never touches a
-- box you're typing in.
function ns.RefreshSettingsPanel()
    if not host or not host:IsVisible() or not ns.db then return end
    local function state(v) return v and "|cff87e5a5on|r" or "|cffbbbbbboff|r" end
    host.summary:SetText("History " .. state(ns.ChatsKeeping and ns.ChatsKeeping())
        .. "    Auto-join crew " .. state(ns.CrewAutoGroup and ns.CrewAutoGroup())
        .. "    Recruiting text " .. state(ns.CrewTalkSharing and ns.CrewTalkSharing()))
    for _, cb in ipairs(checks) do cb:SetChecked(cb.get() and true or false) end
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
        or ("Hidden this session: " .. table.concat(names, ", ")))
    DrawChars()
end

-- The second view of the Settings tab: the trade ad editor (TradeAds.lua).
function ns.CreateAdPanel(parent)
    if adHost then return adHost end
    adHost = CreateFrame("Frame", nil, parent)
    ns.Skin.DarkBg(adHost)
    if ns.CreateAdEditor then
        adHost.scroll, adHost.edit = ns.CreateAdEditor(adHost)
        adHost.scroll:SetPoint("TOPLEFT", 4, -4)
        adHost.scroll:SetPoint("BOTTOMRIGHT", -24, 4)
        ns.Skin.Scroll(adHost.scroll)
    end
    return adHost
end

function ns.RefreshAdPanel()
    if adHost and adHost.edit and adHost:IsVisible() then adHost.edit.Refresh() end
end

-- Older callers (the Rep view's "All factions" box).
function ns.RefreshOptions() ns.RefreshSettingsPanel() end
