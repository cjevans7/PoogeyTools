-- PoogeyTools: Guide
-- The Guide tab: a short walk-through, one topic at a time.
--
-- KEEP THIS TRUE, AND KEEP IT SHORT: when a feature, command, key binding
-- or setting is added or changes, fix the matching topic in SECTIONS below
-- in the same change (and README.md). The budget per topic: at most six
-- `steps` of one sentence or two, and the rest in `more` (folded away until
-- the player clicks "More details"): at most six short lines there too. Don't add a topic for a feature that
-- fits an existing one. Exact detail belongs in the button's tooltip,
-- not here (and not in the README).
--
-- How to write a section (plain data, no code needed):
--   id       short key, used by "/poogey guide <id>" and saved as the last topic
--   title    shown in the list on the left; keep it under ~18 letters
--   summary  one line: what it's for
--   steps    "How to use": at most six short lines, in the order a player does them
--   more     at most six extra lines (limits, shortcuts, edge cases), folded away
--   commands optional { "/poogey x", "what it does" } pairs: the everyday ones only
--   tab      optional main-window tab or view to open from the bottom button
--   button   optional { "Label", "subcommand" }: the bottom button runs
--            "/poogey subcommand" instead (for topics without a tab)
-- In any text, `backticks` show as a blue command and *stars* as a gold
-- button or tab name. Keep every list free of gaps (no nil entries).
-- A topic that is renamed or merged gets a line in OLD_IDS.

local _, ns = ...

local SECTIONS = {
    {
        id = "start", title = "Start here",
        summary = "Poogey's toolbox: every alt's gold, rep and cooldowns in one window, plus a trade window for selling enchants.",
        steps = {
            "Type `/poogey` (or `/pt`) to open this window. Tabs: *Characters*, *Sales*, *Raid*, *Guide* and *Settings*. The *Conversations* button beside them opens your trade window.",
            "Log in each character once. An addon only sees the character you're playing, so alts fill in as you play them.",
            "Selling enchants? Type `/poogey in`. That clocks you in and opens *Conversations*, your trade window. `/poogey out` clocks out.",
            "*Settings* (`/poogey settings`) has everything you can change: pick a section on the left. *Accounts & tools* there has a button for the odd jobs.",
            "Every button has a tooltip. Hover it to see exactly what it does.",
        },
        more = {
            "Drag the title to move a window, drag the bottom-right corner to resize it, press Escape to close it.",
            "Two WoW accounts? Link them once (see *Other PCs & accounts*) and both see every character.",
            "Play with the sound off? Tick *Keep WoW quiet* in *Settings* > Alerts and sounds, then unmute WoW in the Windows volume mixer: you'll hear invites and whispers, but not the game. `Ctrl+S` then mutes and unmutes everything. Pick each sound on the same page.",
            "*Carrot on a Stick* in your bags? It goes on when you mount and your own trinket comes back when you get off (after the fight, if you're in one). Turn it off in *Settings* > Automatic.",
            "Windows are near-black like atrocityUI. With atrocityEssentials installed, the buttons and font match it too.",
        },
    },
    {
        id = "chars", title = "Your characters", tab = "gold",
        summary = "Gold, reputation, cooldowns, bank and recipes for every character on both accounts.",
        steps = {
            "Open the *Characters* tab and pick a view at the top right: *Gold*, *Rep*, *Cooldowns*, *Bank*, *Recipes* or *Leveling*.",
            "*Gold* lists every character, richest first. *Rep* shows the big grinds; tick *All factions* for every faction anyone has met.",
            "*Cooldowns*: open each crafter's profession window once. After that you get an alert, and a *Cooldowns ready* box, when one is up. Below them: which raids each character is saved to.",
            "*Bank*: open the bank once on each character. Then search every bank and bag from anywhere.",
            "*Recipes*: open Enchanting once. *Missing* shows where to get the recipes you don't have.",
            "*Leveling*: pick a profession and the skill to stop at. The card says what to do now, and *Show arrow* points the way.",
        },
        more = {
            "Hide or delete a character, or choose the *Rep* factions, in *Settings* > Characters.",
            "*Cooldowns ready* box: click a line to make it; grey lines are on another character, so log in there. Drag the box anywhere, right-click a line to stop showing that cooldown. *Settings* > Alerts and sounds brings it back.",
            "*Bank*: *Space* shows free slots per character. *AH value* needs Auctionator. Mail, keyring and worn gear aren't counted. *Disenchant* there opens the Disenchant window.",
            "*Recipes*: a blue *AH* means the formula can be bought, an orange *BoP* means you must get it yourself. Right-click a recipe to hide it.",
            "*Leveling*: scan with Auctionator first. The route stays put until you press *New route*. *Can't get it* (or the *X* on a line) skips a recipe, and *Auctionator list* makes a shopping list.",
            "Characters from your other account update whenever the accounts sync.",
        },
    },
    {
        id = "selling", title = "Selling enchants",
        button = { "Open Conversations", "trade" },
        summary = "A selling session from start to finish.",
        steps = {
            "*Clock in* (`/poogey in`). Gold per hour starts and the Board starts catching buyers in chat.",
            "A buyer shows on the *Board* or whispers you. Click *Got you* or *Ask*, or click their name to chat.",
            "If *Enchanting closed* is red at the top, click it. Then trade: when they put in their item, click an enchant on the *popup*, then *Accept trade*. Changed their mind? *Change* on the mats panel.",
            "Click *Thanks*. It whispers your thank-you, marks them done and files them in the *Archive*.",
            "Stepping away? Press *Break*. Finished? *Clock out* (`/poogey out`).",
        },
        more = {
            "*Break*: click for a short break (tells your group, sets /afk), Shift-click for a long one (sets /dnd). Both pause work. Press *Back* when you return.",
            "While clocked in, a whisper of just \"inv\" gets an invite, and group invites to you are declined. At the top, *Inviter off* turns on inviting clear buyers the moment they post (not for helm, leg or shoulder, or if they only say UC or TB), and *Auto on* switches all of it off for now.",
            "*Enchant popup* and tag colours: green = you have the mats, blue = needs the mats they put in, gold = short of mats, red = missing mats, or an enchant you don't know. Already enchanted? Click the same row again to replace it.",
            "In a group, each enchant posts a shout-out: \"Poogey Smith enchanted Bob Stone's [item] with Crusader!\". *Shout* posts it again. *Tip?* on the popup whispers a polite nudge when they've put in no gold.",
            "Regulars get a gold star from their 2nd visit.",
            "The star marker: addons can't place it. Bind a key under Key Bindings > AddOns > Poogey Tools, or see `/poogey star`.",
        },
        commands = {
            { "/poogey in", "clock in and open Conversations" },
            { "/poogey out", "clock out and close it" },
        },
    },
    {
        id = "window", title = "The trade window",
        button = { "Open Conversations", "trade" },
        summary = "Conversations is your trade window. What each part of it is for.",
        steps = {
            "*Clock in* and *Break* are at the top. Beside them: the mats only you can supply (click for *My BoP prices*), your Enchanting window (red = closed) and the automatic switches.",
            "*List* (left): everyone you're talking to, coloured by status. A green *Waiting* wants your answer, a red *NEW* is unread; the buttons above filter the list.",
            "*Board* (top right): buyers from chat, newest first, each with *Got you* and *Ask* (Ctrl-click a post to invite).",
            "*Chat*: check their name and status before replying. For one known enchant, *Ready* or *Missing mats* checks your bags. Read as the wrong enchant? Click the grey enchant behind their message, or *Asked for* at the top, and pick the right one.",
            "The four big buttons are the steps: *Got you*, *Trade* (stand close), *Shout*, *Thanks*. The gold one usually comes next. *Location*, under the chat, whispers where you're standing. *Missing* turns gold when they're short on mats, and whispers which and how many. With *Party* picked, the buttons under the chat post to your party (*Missing* only whispers). On any message button, *Shift-click* edits it before sending and *right-click* changes the wording for good.",
            "Under the Board: your *group*, with a *Trade* button each. Below it: *Recipes* (search and send) and *Trades* (your history with them). *Compact* hides the right side.",
        },
        more = {
            "On any name: *Ctrl-click* invites, *Shift-click* whispers your Enchanting link, *Alt-click* finishes them. Right-click for the rest.",
            "The *_* button shrinks the window to a small bar that shows new whispers; click the bar to bring it back. Escape does the same while you're clocked in. The X closes it.",
            "*Archive*: everyone you finished with. Search by name, something they said, or an item. A new whisper brings them back.",
            "*Recipe sender*: search part of a name (\"crus\", \"+9 bracer\"), then *Send*. *Ctrl-click* a recipe sends just that one right away. *Mats + tip* sends your price line; *Minimum tip*, in Conversations, is the one for Crusader and +4 stats. *Right-click* one with mats that bind to you to change your price.",
            "The reply box runs /commands too (`/p hi`, `/invite`, emotes), but not casting or targeting.",
            "Your enchant corrections are remembered. *Settings* > Accounts & tools > *Enchant corrections* lists them to copy and send. Choose what reaches the Board in *Settings* > Board. Stop saving whispers in *Settings* > Your messages.",
        },
        commands = {
            { "/ptrade [name]", "bring it up from anywhere (also /poogey trade)" },
        },
    },
    {
        id = "sales", title = "Sales", tab = "sales",
        summary = "When you worked, what you made, and which enchants people ask for.",
        steps = {
            "Just work clocked in. Every minute worked and every paid trade is logged by itself.",
            "Open the *Sales* tab. Pick the weeks on the bar: *This wk*, *Last wk*, *4 wk*, *12 wk* or *All*.",
            "The tiles show hours, trade gold, gold per hour and trades.",
            "*Best times* is a grid of weekdays and hours: brighter = more gold per hour. Work the bright squares.",
            "*Enchants* lists what you sold, for how much, and how many people asked for it, with the change from the weeks before.",
            "Click an enchant there to chart it week by week. *Customers* lists the people who keep coming back.",
        },
        more = {
            "Only gold a buyer puts in a completed trade counts. Loot, vendor, mail and your own alts don't.",
            "*Asked* counts whispers that name an enchant, and enchants you put on an item. Each person counts once a week; Board posts don't count.",
            "*Sessions* lists each time you worked. *Characters* adds up every character on both accounts.",
            "Choose a character or service from the lists after the weeks. Asks aren't kept per character, so they hide when you pick one.",
            "Weeks start Tuesday at midnight, your computer's time. Click a column title to sort by it.",
            "Untick *Record* to stop logging hours and gold, or *Count asks* to stop counting asks. History stays until you press a *Reset* button.",
        },
    },
    {
        id = "group", title = "Raids", tab = "group",
        summary = "Find people, bring the right consumables, and see how the pulls went.",
        steps = {
            "Pick a view at the top right: *Raid Builder* (find people), *Consumables* (what to bring) or *Raid logs* (look back at your pulls).",
            "*Raid Builder* opens on *Whispers*: who was asked on the left, the conversation in the middle. For a raid click *Start a raid plan*; for a dungeon open *Find people* and pick a size.",
            "Click *Whisper* on a post to send your offer. Read the answer on *Whispers* and mark them *Coming*, *Maybe* or *Can't*: your crew sees it. *Undecided* shows who's left.",
            "*Copy names* lists everyone coming, already selected: press Ctrl+C and paste it into Discord.",
            "*Consumables*: what a Priest should bring, how many you have, and a green *buy now* when the price is good.",
            "Before the raid, turn on *Raid mode* there: potion and rune cooldowns, missing buffs, and how the group does on a boss. *Boss report* shows everyone against their usual after the pull.",
        },
        more = {
            "On any raider's name: click opens the conversation, Ctrl-click invites, Alt-click archives. Right-click has role, class, note, and armory and Warcraft Logs links.",
            "A short yes to your offer gets one invite. Group members with the addon share the plan and loot; add friends with `/poogey crew add First Last`. Friends without Poogey Tools use *Poogey Raid* (`/praid`).",
            "*Raid groups*: drag players between groups, *Fill groups* places them by role and class, *Move raid* moves the real raid to match, *Invite all* invites everyone marked *Coming*.",
            "*Loot*: *Announce* asks for *!sr* whispers, *Lock* closes reserves, and the *Next:* line says what to click. *Award* only writes down the winner. Practise with `/poogey loot test`.",
            "*Raid mode* icons: hover for all buffs and saved raids, drag to move, click for the *Boss report*, Shift-right-click to close. The game hides buffs in combat, so times count on from before the fight.",
            "*Raid logs*: type `/combatlog` before the raid. After it, double-click `Get-Raid-Logs.bat` in the addon folder, then `/reload`.",
        },
        commands = {
            { "/poogey raid", "open Raid Builder. Use `/poogey raid status` for the plan in chat." },
            { "/poogey raidmode", "turn raid mode on or off" },
            { "/poogey raid test", "try the screens with made-up players; `/poogey raid test off` leaves" },
        },
    },
    {
        id = "de", title = "Disenchanting",
        button = { "Open Disenchant", "de" },
        summary = "Disenchant your bags one click per item, and see what the mats were worth.",
        steps = {
            "Type `/poogey de`, or click *Disenchant* on Characters > Bank. The window lists every green and blue armor or weapon in your bags.",
            "Click *Disenchant next* (or press its key) for the top item. Click again for the next.",
            "Rows tagged *(Shift)* are protected: epics, enchanted gear, blue gear you've worn, items worth more than their mats. Hold Shift and click with the mouse for those.",
            "The bottom tiles add up the run: items done, what the mats are worth, and your profit.",
            "Click *New run* to print the totals and start again from zero.",
        },
        more = {
            "The game allows one disenchant per click or key press. The key only works while the window is open.",
            "Left-click a row to skip that item for now. Shift + left-click to do it next. Right-click to never disenchant it, on any character.",
            "Items in an equipment set, and the trinkets swapped for riding, are left out.",
            "Prices come from your last Auctionator scan; without it you get vendor prices.",
            "Hover any green or blue item anywhere to see what it disenchants into. Turn that off under *Settings* > Automatic.",
            "Turn on Auto Loot: the button waits while the loot window is open.",
        },
        commands = {
            { "/poogey de", "open or close the Disenchant window" },
        },
    },
    {
        id = "sync", title = "Other PCs & accounts",
        summary = "Share characters and sales between your two accounts and your PCs, and keep the addon up to date.",
        steps = {
            "*Link accounts*: log in on both, same realm and faction. On one, open *Settings* > Accounts & tools, type the other character's name, click *Link*, and accept the popup on the other.",
            "From then on they find each other after login. Characters, banks, Sales, regulars and your newest full Auctionator scan are shared.",
            "*Second PC*: link once from that PC too.",
            "*Updating*: a gold *Update!* note appears in this window when a newer version is out. Double-click *Update-PoogeyTools.bat* in the addon folder, then `/reload`.",
            "*Automatic updates*: double-click *Set-Up-Auto-Update.bat* once on each PC and pick 1.",
        },
        more = {
            "The character you're logged in to is never overwritten by the other account.",
            "Keep both accounts on the same version: some sharing needs both updated.",
            "*Keybinds*: on the account whose keys you like, click *Copy to other account* in *Settings* > Accounts & tools and accept on the other. *Put old keybinds back* undoes it.",
            "*PC sync*: PCs never in game at the same time? Double-click *Set-Up-PC-Sync.bat* on each and pick 1. All your Poogey Tools data then follows you through a shared folder (OneDrive, or one on a computer at home), sent when you quit WoW and taken when you start it, from Battle.net too (wait a few seconds on the character screen). *PC sync status* in *Settings* > Accounts & tools shows how it's doing.",
            "If the updater says *restart WoW*, quit the game fully and start it again.",
            "The PC sync and update .bat files only come with a git copy of the addon. With WowUp or the zip, update the usual way.",
        },
    },
    {
        id = "help", title = "Help & commands",
        button = { "Show Lua errors", "errors" },
        summary = "Report a bug, the few commands worth knowing, and key bindings. Commands also work with /pt.",
        steps = {
            "Something broke? Click *Show Lua errors* below, then *Select all*, press Ctrl+C, and paste it to Poogey.",
            "A trade listed the wrong items? Right after it, click *Last trade* in *Settings* > Accounts & tools and send that along.",
            "You only need the everyday commands below: nearly everything else has a button. Older commands still work, and *More details* lists them.",
        },
        more = {
            "With BugSack installed the error list also shows errors from before your last /reload.",
            "*Debug info* in *Settings* > Accounts & tools prints other details that help with a bug report.",
        },
        keys = true,        -- adds the key bindings, with the keys you've set
        allCommands = true, -- adds the commands from the addon's own list (so it can't go stale)
    },
}

-- Topics from before the Guide was shortened: `/poogey guide board` and a
-- saved last topic still land on the topic that covers them now.
local OLD_IDS = {
    ["group finder"] = "group", raidbuilder = "group",
    gold = "chars", rep = "chars", cd = "chars", bank = "chars", recipes = "chars",
    consumables = "group", raidmode = "group", raidlogs = "group", raid = "group",
    work = "selling", tags = "selling", popup = "selling", invite = "selling", ad = "selling", regulars = "selling",
    board = "window", chats = "window",
    demand = "sales", enchants = "sales",
    accounts = "sync", pcsync = "sync", update = "sync",
    bugs = "help", commands = "help",
}

-- Key bindings shown in "Commands & keys": { binding command, description }.
local BINDINGS = {
    { "POOGEYTOOLS_BRB", "Break / back (short break)" },
    { "POOGEYTOOLS_CHATSMIN", "Minimize / restore Conversations" },
    { "POOGEYTOOLS_THANKS", "Thanks (the person picked in Conversations)" },
    { "CLICK PoogeyToolsStarButton:LeftButton", "Put the star marker on yourself" },
    { "CLICK PoogeyToolsDisenchantButton:LeftButton", "Disenchant next item" },
}

local TAB_NAMES = { gold = "Characters", sales = "Sales", group = "Raid", settings = "Settings" }

---------------------------------------------------------------------------
-- Text helpers
---------------------------------------------------------------------------
local BLUE, GOLD, GREY = "|cff66bbff", "|cffffd100", "|cff999999"

-- `command` -> blue, *Name* -> gold.
local function Markup(text)
    text = tostring(text or "")
    text = text:gsub("`([^`]+)`", BLUE .. "%1|r")
    text = text:gsub("%*([^%*]+)%*", GOLD .. "%1|r")
    return text
end

local function BindingLine(b)
    local key = GetBindingKey and GetBindingKey(b[1])
    if key then
        key = GetBindingText and GetBindingText(key) or key
        return b[2] .. ": |cff00ff00" .. key .. "|r"
    end
    return b[2] .. ": " .. GREY .. "not bound|r"
end

local function SectionById(id)
    id = OLD_IDS[id] or id
    for i, s in ipairs(SECTIONS) do
        if s.id == id then return s, i end
    end
    return SECTIONS[1], 1
end

local expanded = false   -- "More details" open on the topic showing (this session only)

local function CommandLine(c)
    -- Escape "|" so help like "[pause|reset]" isn't read as a colour code.
    local help = (tostring(c.help or ""):gsub("|", "||"))
    return BLUE .. tostring(c.typed) .. "|r  " .. GREY .. "-|r  " .. help
end

-- The blocks one section draws, top to bottom: { text, kind } with kind
-- "title", "summary", "head", "bullet", "cmd" or "more" (where the More
-- details button goes; what's under it only shows once it's clicked).
local function Blocks(s)
    local out = {}
    local function add(text, kind) out[#out + 1] = { text, kind } end
    add(s.title, "title")
    if s.summary then add(Markup(s.summary), "summary") end
    if type(s.steps) == "table" and #s.steps > 0 then
        add("How to use", "head")
        for _, line in ipairs(s.steps) do add(Markup(line), "bullet") end
    end
    if s.keys then
        add("Key bindings", "head")
        add("Set them in Esc > Key Bindings > AddOns > Poogey Tools.", "bullet")
        for _, b in ipairs(BINDINGS) do add(BindingLine(b), "bullet") end
    end
    if type(s.commands) == "table" and #s.commands > 0 then
        add("Commands", "head")
        for _, c in ipairs(s.commands) do
            add(BLUE .. tostring(c[1]) .. "|r  " .. GREY .. "-|r  " .. Markup(c[2] or ""), "cmd")
        end
    end
    local list = s.allCommands and ns.CommandList and ns.CommandList() or nil
    if list then
        add("Everyday commands", "head")
        for _, c in ipairs(list) do
            if not c.hidden then add(CommandLine(c), "cmd") end
        end
    end
    local hasMore = type(s.more) == "table" and #s.more > 0
    if hasMore or list then
        add("", "more")
        if expanded then
            if hasMore then
                add("Good to know", "head")
                for _, line in ipairs(s.more) do add(Markup(line), "bullet") end
            end
            if list then
                add("Every command", "head")
                for _, c in ipairs(list) do add(CommandLine(c), "cmd") end
            end
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local NAV_W, NAV_H, NAV_STEP = 132, 20, 22
local panel, navScroll, navChild, navMore, detail, body, openBtn, moreBtn
local navButtons = {}
local pool = {}        -- reusable font strings for the detail pane
local dashes = {}      -- the "-" in front of bullet lines
local drawnSig

local FONTS = {
    title = ns.Skin.HEAD_LARGE,
    summary = "GameFontHighlight",
    head = ns.Skin.HEAD,
    bullet = "GameFontHighlight",
    cmd = "GameFontHighlight",
}

local function Current()
    return SectionById(ns.db.settings.guideSection)
end

local function GetString(list, i, kind)
    local fs = list[i]
    if not fs then
        fs = body:CreateFontString(nil, "OVERLAY", FONTS[kind] or "GameFontHighlight")
        ns.Skin.Font(fs)
        fs:SetJustifyH("LEFT")
        fs:SetJustifyV("TOP")
        if fs.SetWordWrap then fs:SetWordWrap(true) end
        list[i] = fs
    end
    if FONTS[kind] and fs.SetFontObject and _G[FONTS[kind]] then
        fs:SetFontObject(_G[FONTS[kind]])
        ns.Skin.Font(fs)
    end
    return fs
end

local function Select(id)
    ns.db.settings.guideSection = id
    expanded = false
    if detail then detail:SetVerticalScroll(0) end
    drawnSig = nil
    ns.RefreshGuidePanel()
end

local function OpenTab(key)
    if ns.ShowTab then ns.ShowTab(key) end
end

local function Layout(s, width)
    local blocks = Blocks(s)
    local y, n, nd = 0, 0, 0
    local prevKind
    moreBtn:Hide()
    for _, b in ipairs(blocks) do
        local text, kind = b[1], b[2]
        if kind == "more" then
            -- The More details button sits in the flow, under the short part.
            moreBtn:ClearAllPoints()
            moreBtn:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(y + 12))
            moreBtn:SetText(expanded and "Fewer details" or "More details")
            moreBtn:Show()
            y = y + 12 + 22
            text = nil
        end
        if text then
            local gap = 4
            if kind == "summary" then gap = 6
            elseif kind == "head" then gap = 12
            elseif prevKind == "title" then gap = 6
            end
            if n == 0 then gap = 0 end
            y = y + gap

            local indent = (kind == "bullet" or kind == "cmd") and 14 or 0
            n = n + 1
            local fs = GetString(pool, n, kind)
            fs:ClearAllPoints()
            fs:SetPoint("TOPLEFT", body, "TOPLEFT", indent, -y)
            fs:SetWidth(width - indent)        -- width before text, so wrapping is measured
            fs:SetText(text)
            fs:Show()
            if kind == "bullet" then
                nd = nd + 1
                local d = GetString(dashes, nd, "head")
                d:ClearAllPoints()
                d:SetPoint("TOPLEFT", body, "TOPLEFT", 2, -y)
                d:SetWidth(10)
                d:SetText("-")
                d:Show()
            end
            local h = fs:GetStringHeight() or 0
            if h < 10 then h = 12 end
            y = y + h
            prevKind = kind
        end
    end
    for i = n + 1, #pool do pool[i]:Hide() end
    for i = nd + 1, #dashes do dashes[i]:Hide() end

    local tab = s.tab and TAB_NAMES[s.tab]
    local cmd = type(s.button) == "table" and s.button[2] or nil
    if tab or cmd then
        openBtn:ClearAllPoints()
        openBtn:SetPoint("TOPLEFT", body, "TOPLEFT", 0, -(y + 14))
        openBtn:SetText(tab and ("Open the " .. tab .. " tab") or tostring(s.button[1] or cmd))
        openBtn.tab = tab and s.tab or nil
        openBtn.tabName = tab
        openBtn.cmd = (not tab) and cmd or nil
        openBtn:Show()
        y = y + 14 + 22
    else
        openBtn:Hide()
    end
    body:SetHeight(math.max(y + 8, 1))
end

local function Build(parent)
    panel = CreateFrame("Frame", nil, parent)

    -- Topic list on the left. Scrolls with the mouse wheel when the window
    -- is too short to show every topic.
    navScroll = CreateFrame("ScrollFrame", nil, panel)
    navScroll:SetPoint("TOPLEFT", panel, "TOPLEFT", 0, 0)
    navScroll:SetPoint("BOTTOMLEFT", panel, "BOTTOMLEFT", 0, 12)
    navScroll:SetWidth(NAV_W)
    navChild = CreateFrame("Frame", nil, navScroll)
    navChild:SetSize(NAV_W, #SECTIONS * NAV_STEP)
    navScroll:SetScrollChild(navChild)
    navScroll:EnableMouseWheel(true)
    navScroll:SetScript("OnMouseWheel", ns.Safe(function(self, delta)
        self:SetVerticalScroll(self:GetVerticalScroll() - delta * NAV_STEP * 2)
        if ns.RefreshGuidePanel then ns.RefreshGuidePanel() end
    end))
    -- Shown under the list when some topics are out of sight.
    navMore = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    ns.Skin.Font(navMore)
    navMore:SetPoint("TOP", navScroll, "BOTTOM", 0, 2)
    navMore:SetText("scroll for more")
    navMore:Hide()

    for i, s in ipairs(SECTIONS) do
        local btn = CreateFrame("Button", nil, navChild, "UIPanelButtonTemplate")
        btn:SetSize(NAV_W - 4, NAV_H)
        btn:SetPoint("TOPLEFT", navChild, "TOPLEFT", 0, -(i - 1) * NAV_STEP)
        btn:SetText(s.title)
        btn.id = s.id
        btn:SetScript("OnClick", ns.Safe(function() Select(s.id) end))
        btn:SetScript("OnEnter", function(self)
            GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
            GameTooltip:SetText(s.title)
            if s.summary then GameTooltip:AddLine("Show this topic: " .. s.summary, 1, 1, 1, true) end
            GameTooltip:Show()
        end)
        btn:SetScript("OnLeave", function() GameTooltip:Hide() end)
        ns.Skin.Button(btn)
        navButtons[i] = btn
    end

    -- The selected topic, on the right.
    detail = CreateFrame("ScrollFrame", "PoogeyToolsGuideScroll", panel, "UIPanelScrollFrameTemplate")
    detail:SetPoint("TOPLEFT", navScroll, "TOPRIGHT", 14, 0)
    detail:SetPoint("BOTTOMRIGHT", panel, "BOTTOMRIGHT", -24, 0)
    body = CreateFrame("Frame", nil, detail)
    body:SetSize(300, 1)
    detail:SetScrollChild(body)
    detail:HookScript("OnSizeChanged", ns.Safe(function()
        if ns.RefreshGuidePanel then ns.RefreshGuidePanel() end
    end))
    ns.Skin.Scroll(detail)

    openBtn = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    openBtn:SetSize(170, 22)
    openBtn:SetScript("OnClick", ns.Safe(function(self)
        if self.tab then
            OpenTab(self.tab)
        elseif self.cmd and SlashCmdList.POOGEYTOOLS then
            SlashCmdList.POOGEYTOOLS(self.cmd)
        end
    end))
    openBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        -- This client's SetText takes (text, color, alpha, wrap), not r, g, b.
        if self.cmd then
            GameTooltip:SetText(self:GetText() or "")
            GameTooltip:AddLine("Opens it, same as typing /poogey " .. self.cmd .. ".", 1, 1, 1, true)
        else
            GameTooltip:SetText("Open the " .. tostring(self.tabName or "") .. " tab")
            GameTooltip:AddLine("Switches the window to that tab.", 1, 1, 1, true)
        end
        GameTooltip:Show()
    end)
    openBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(openBtn)
    openBtn:Hide()

    moreBtn = CreateFrame("Button", nil, body, "UIPanelButtonTemplate")
    moreBtn:SetSize(120, 20)
    moreBtn:SetScript("OnClick", ns.Safe(function()
        expanded = not expanded
        drawnSig = nil
        ns.RefreshGuidePanel()
    end))
    moreBtn:SetScript("OnEnter", function(self)
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        GameTooltip:AddLine(expanded and "Fold the extra details away again." or "Show the rest of this topic: shortcuts, limits and the less common bits.", 1, 1, 1, true)
        GameTooltip:Show()
    end)
    moreBtn:SetScript("OnLeave", function() GameTooltip:Hide() end)
    ns.Skin.Button(moreBtn)
    moreBtn:Hide()
end

function ns.CreateGuidePanel(parent)
    if not panel then Build(parent) end
    ns.Skin.Fonts(panel, 3)
    return panel
end

-- Keeps the topic list's scroll in range (the window can grow) and shows
-- "scroll for more" while topics are hidden below.
local function ClampNav()
    local max = math.max(0, navChild:GetHeight() - navScroll:GetHeight())
    local v = math.min(max, math.max(0, navScroll:GetVerticalScroll()))
    if v ~= navScroll:GetVerticalScroll() then navScroll:SetVerticalScroll(v) end
    if v < max - 1 then navMore:Show() else navMore:Hide() end
end

function ns.RefreshGuidePanel()
    if not panel or not panel:IsShown() then return end
    ClampNav()
    local s = Current()
    local width = math.floor((detail:GetWidth() or 0) + 0.5)
    if width < 60 then return end   -- not laid out yet; the next refresh tries again

    -- The window refreshes every second; only redraw when something changed.
    -- Key bindings can change while the Guide is open, so they're part of it.
    local sig = s.id .. "|" .. width .. (expanded and "|more" or "")
    if s.keys then
        for _, b in ipairs(BINDINGS) do sig = sig .. "|" .. BindingLine(b) end
    end
    if sig == drawnSig then return end
    drawnSig = sig

    for _, btn in ipairs(navButtons) do ns.Skin.SetSelected(btn, btn.id == s.id) end
    body:SetWidth(width)
    Layout(s, width)
end

---------------------------------------------------------------------------
-- Command
---------------------------------------------------------------------------
local function FindSection(arg)
    arg = (arg or ""):lower()
    if arg == "" then return nil end
    arg = OLD_IDS[arg] or arg
    for _, s in ipairs(SECTIONS) do
        if s.id == arg then return s end
    end
    for _, s in ipairs(SECTIONS) do
        if s.id:sub(1, #arg) == arg or s.title:lower():sub(1, #arg) == arg then return s end
    end
    for _, s in ipairs(SECTIONS) do
        if s.title:lower():find(arg, 1, true) then return s end
    end
end

ns.AddCommand("guide", "[topic] open the Guide tab: how everything works", function(arg)
    arg = strtrim(arg or "")
    if arg ~= "" then
        local s = FindSection(arg)
        if not s then
            local ids = {}
            for _, x in ipairs(SECTIONS) do ids[#ids + 1] = x.id end
            ns.Print("no guide topic '" .. arg .. "'. Topics: " .. table.concat(ids, ", ") .. ".")
            return
        end
        ns.db.settings.guideSection = s.id
        expanded = false
        drawnSig = nil
        if detail then detail:SetVerticalScroll(0) end
    end
    if ns.ShowTab then ns.ShowTab("guide") end
end)
