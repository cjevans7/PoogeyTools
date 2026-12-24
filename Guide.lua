-- PoogeyTools: Guide
-- The Guide tab: a short walk-through, one topic at a time.
--
-- KEEP THIS TRUE, AND KEEP IT SHORT: when a feature, command, key binding
-- or setting is added or changes, fix the matching topic in SECTIONS below
-- in the same change (and README.md). The budget per topic: at most six
-- `steps` of one sentence or two, and the rest in `more` (folded away until
-- the player clicks "More details"). Don't add a topic for a feature that
-- fits an existing one. Exact detail belongs in the button's tooltip and
-- the README, not here.
--
-- How to write a section (plain data, no code needed):
--   id       short key, used by "/poogey guide <id>" and saved as the last topic
--   title    shown in the list on the left; keep it under ~18 letters
--   summary  one line: what it's for
--   steps    "How to use": at most six short lines, in the order a player does them
--   more     optional extra lines (limits, shortcuts, edge cases), folded away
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
            "Type `/poogey` (or `/pt`) to open this window. Tabs: *Characters*, *Sales*, *Consumables*, *Raid Builder*, *Guide* and *Settings*.",
            "Log in each character once. An addon only sees the character you're playing, so alts fill in as you play them.",
            "Selling enchants? Type `/poogey in`. That clocks you in and opens *Conversations*, your trade window. `/poogey out` clocks out.",
            "In *Settings* (`/poogey config`), use *Jump to section* for messages, automatic actions or privacy.",
            "Every button has a tooltip. Hover it to see exactly what it does.",
        },
        more = {
            "Drag the title to move a window, drag the bottom-right corner to resize it, press Escape to close it.",
            "Two WoW accounts? Link them once (see *Other PCs & accounts*) and both see every character.",
            "Windows are near-black like atrocityUI. With atrocityEssentials installed, the buttons and font match it too.",
        },
    },
    {
        id = "chars", title = "Your characters", tab = "gold",
        summary = "Gold, reputation, cooldowns, bank and recipes for every character on both accounts.",
        steps = {
            "Open the *Characters* tab and pick a view at the top right: *Gold*, *Rep*, *Cooldowns*, *Bank* or *Recipes*.",
            "*Gold* lists every character, richest first. *Rep* shows the big grinds; tick *All factions* for every faction anyone has met.",
            "*Cooldowns*: open each crafter's profession window once. After that you get an alert, and a *Cooldowns ready* box, when one is up.",
            "*Bank*: open the bank once on each character. Then search every bank and bag from anywhere.",
            "*Recipes*: open Enchanting once, then click the name to choose a character. *Missing* shows where to get recipes.",
            "*Consumables* (its own tab): what a Priest should bring, how many you have, and a green *buy now* when the price is good. *Raid mode* there puts potion and rune cooldowns and missing buffs on screen.",
        },
        more = {
            "Hide or delete a character under *Settings* > Characters.",
            "*Rep*: add a faction with `/poogey watch <faction>`, remove one with `/poogey unwatch <faction>`.",
            "*Cooldowns ready* box: drag it anywhere, close it with its X, right-click a line to stop showing that cooldown. `/poogey cdbox` brings it back.",
            "*Bank*: click *Space* for free slots per character. *AH value* needs Auctionator. Mail, keyring and worn gear aren't counted.",
            "*Consumables*: pick *Shadow* or *Healing*. Under *buy the cheapest*, every item does the same job. The usual price comes from your Auctionator scans of the last 21 days and needs 5 days with a price, so scan often. Turn the chat line off in *Settings* > Alerts and sounds.",
            "*Raid mode* (or `/poogey raidmode`): potion and rune icons, dark with a countdown while on cooldown. A line under them means a buff is missing or has under 10 minutes left. Hover an icon for all buffs, drag to move, Shift-right-click to close. The game hides buffs in combat, so there times count on from before the fight.",
            "*Recipes*: a blue *AH* means the formula can be bought, an orange *BoP* means you must get it yourself. Right-click a recipe to hide it.",
            "Characters from your other account update whenever the accounts sync.",
        },
    },
    {
        id = "selling", title = "Selling enchants",
        button = { "Open Conversations", "trade" },
        summary = "A selling session from start to finish.",
        steps = {
            "*Clock in* (`/poogey in`). Gold per hour starts and the Board starts catching buyers in chat.",
            "Press *Post ad* to post your ad to Trade. One click, one post; the button counts down until the next.",
            "A buyer shows on the *Board* or whispers you. Click *Got you* or *Ask*, or click their name to chat.",
            "Open Enchanting, then trade. When they put in their item, the *enchant popup* lists your enchants for it: click one, then *Accept trade*. When it goes through, your party *shout-out* posts (\"you gave X to them! ...TIP <3\").",
            "Click *Thanks*. It whispers your thank-you, marks them done and files them in the *Archive*.",
            "Stepping away? Press *Break*. Finished? *Clock out* (`/poogey out`).",
        },
        more = {
            "*Break*: click for a short break (tells your group, sets /afk, pauses work), Shift-click for a long one (pauses work, sets /dnd). It then says *Back*: press it when you return.",
            "While clocked in, a whisper of just \"inv\" gets an invite, and group invites are declined for you. A break stops both. Anyone who invites you while you're clocked in goes in Conversations either way. Switch them off in *Settings* > Automatic.",
            "*Your ad*: press *Edit ad*. `{loc}` becomes where you are, `{enchants}` your ticked enchants. Shift-click *Post ad* posts early.",
            "*Enchant popup* colours: green = you have the mats, blue = needs the mats they put in, red = missing mats. Already enchanted? Click the same row again to replace it.",
            "*Tip?* on the popup whispers a polite nudge when they've put in no gold. *Poor* is the no-tip goodbye instead of Thanks. *Shout* above the chat posts the shout-out again any time. It picks one of up to five lines at random: word them, or switch it off, in *Settings*.",
            "Tags on a buyer show what they asked for: green = you can make it now, gold = short of mats, red = you don't know it. Wrist/bracer, hands/gloves, back/cloak and neck/necklace all count as the same slot. No number or \"superior\" said? It's the best one you know (gloves: the usual +10).",
            "Regulars get a gold star from their 2nd visit and your regulars thank-you.",
            "The star marker: addons can't place it. Bind a key under Key Bindings > AddOns > Poogey Tools, or see `/poogey star`.",
            "Drag the game's trade window or Enchanting window by its top edge to move it. `/poogey resetwindows` puts them back.",
            "Change every message under *Settings* > Your messages.",
        },
        commands = {
            { "/poogey in", "clock in and open Conversations" },
            { "/poogey out", "clock out and close it" },
            { "/poogey break", "short break, or back (`break long` for a long one)" },
            { "/poogey ad", "post your ad" },
            { "/poogey thanks", "thank the person picked" },
        },
    },
    {
        id = "window", title = "The trade window",
        button = { "Open Conversations", "trade" },
        summary = "Conversations is your trade window. What each part of it is for.",
        steps = {
            "*Clock in*, *Break* and *Post ad* are at the top. The numbers beside them are the stitchings, holy water and Blood of Heroes left in your bags; hover one for your bank.",
            "*List* (left): everyone you're talking to, coloured by status. Green = new, orange = mats in, blue = in trade. The buttons above it filter: *All*, *Waiting*, *Board*, *Party*, *Archive*.",
            "*Board* (top right): buyers from chat, newest first, each with *Got you* and *Ask* (Ctrl-click a post to invite).",
            "*Chat*: check their name and status before replying. For one known enchant, *Ready* or *Missing mats* checks your bags.",
            "The four big buttons are the steps: *Got you*, *Trade* (stand close), *Shout*, *Thanks*. The gold one usually comes next. Other whispers sit above the reply box; *Poor* finishes someone who didn't tip.",
            "Under the Board: *Recipes* (search and send), *Trades* (your history with them) and *Group*. *Compact* hides the right side, *Full* brings it back.",
        },
        more = {
            "Hover *Auto on* at the top to see what runs by itself.",
            "On any name: *Ctrl-click* invites, *Shift-click* whispers your Enchanting link, *Alt-click* removes them. Right-click for the rest: send recipes, Enchanting link, Reopen, Block, Remove.",
            "The *_* button by the X shrinks the window to a small bar that shows new whispers and posts. Click the bar to bring it back.",
            "Escape closes the window. While you're clocked in it shrinks to the bar instead; its X closes it.",
            "*Archive*: everyone you finished with, with their trades. Search by name, something they said, or an item. A new whisper brings them back.",
            "*Recipe sender*: search part of a name (\"crus\", \"+9 bracer\"), then *Send*. Pick *Party* on the left to send to your group. It shows you what the mats cost (from your Crafter's Journal or Auctionator scan).",
            "The reply box runs /commands too (`/p hi`, `/invite`, emotes), but not casting or targeting.",
            "*Group* tab: *Heads-up* tells a group of 4+ to get mats ready, *Book* posts your Enchanting link, *Leave* asks first.",
            "Turning history off in *Settings* > Conversations stops saving account-wide and clears this character's chats. Check *Raid crew* separately.",
            "Choose which chat posts reach the Board under *Settings* > Board.",
        },
        commands = {
            { "/ptrade [name]", "bring it up from anywhere (also /poogey trade)" },
            { "/poogey chats [name]", "open or close it (on a player, if you name one)" },
            { "/poogey chats min", "shrink it to the bar, or bring it back" },
            { "/poogey cru [name]", "whisper your Crusader price" },
            { "/poogey recipe [name]", "open it on them, ready to send recipes" },
            { "/poogey block [name]", "hide a player from the Board" },
        },
    },
    {
        id = "sales", title = "Sales & demand", tab = "sales",
        summary = "When you worked, what you made, and which enchants people ask for.",
        steps = {
            "Just work clocked in. Every minute worked and every paid trade is logged by itself.",
            "Open the *Sales* tab. Pick the weeks on the bar: *This wk*, *Last wk*, *4 wk*, *12 wk* or *All*.",
            "The tiles show hours, trade gold, gold per hour and trades.",
            "*Best times* is a grid of weekdays and hours: brighter = more gold per hour. Work the bright squares.",
            "*Top sellers* lists every enchant: how many sold, the gold, and how often they paid nothing.",
            "Click *Demand* (top right) for what buyers asked for and what you gave them, week by week.",
        },
        more = {
            "Only gold a buyer puts in a completed trade counts. Loot, vendor, mail and your own alts don't.",
            "*Sessions* lists each time you worked. *Characters* adds up every character on both accounts. *Customers* lists your repeat customers.",
            "Choose a character or service from the lists after the weeks. *Characters* shows everyone. Session rows show whole sessions.",
            "*Demand* counts whispers that name an enchant, and enchants you really put on an item. Board posts don't count.",
            "Click a column title to sort a table; click again to flip it.",
            "Weeks start Tuesday at midnight, your computer's time. Linked accounts share Sales and Demand.",
            "Untick *Record* to keep history and stop logging. *Reset* on Sales asks before erasing all weeks on this account.",
        },
        commands = {
            { "/poogey sales", "open the Sales view (`sales reset` twice erases it)" },
            { "/poogey demand", "open the Demand view (`demand reset` twice erases it)" },
        },
    },
    {
        id = "group", title = "Raid Builder", tab = "group",
        summary = "Find a dungeon group or build a raid with your crew, from the first whisper to the last drop.",
        steps = {
            "Type `/poogey raid` to open *Raid Builder* on *Whispers*: who was asked on the left, the conversation in the middle, new posts on the right in a wide window. *Find people* has every post.",
            "For a raid, click *Start a raid plan*. For a dungeon, open *Find people*, pick a size and type its name under *For*.",
            "Click *Whisper* on a post to send your offer. Anyone your crew already asked is left out of the short list; *See all* shows every post.",
            "Click a name to read and reply, then mark them *Coming*, *Maybe* or *Can't*. Your crew sees it. *Waiting* shows who has no answer yet.",
            "*Copy names* lists everyone coming, already selected: press Ctrl+C and paste it into Discord. *Done, copied* remembers them, so next time you get only the new ones.",
            "Try `/poogey loot test`. Click *Start roll*, *Simulate*, then *Award*. Leave with `/poogey loot test off`.",
        },
        more = {
            "Posts come from the LookingForGroup channel (join it) and the game's Group Finder. They drop off after 20 minutes; *Refresh* runs your last Group Finder search again.",
            "On *Find people*, choose your role with *Me*; green rows fill open slots. *Players* shows people looking for a group, *Groups* shows groups looking for more. *18/20 2T 3H 13D* is 18 of 20, with 2 tanks, 3 healers and 13 DPS.",
            "On *Find people*, *Whispers* and *Raid groups*: click opens the conversation, Ctrl-click invites, Alt-click archives. Right-click has the rest: status, role, *Came with*, *Set class*, *Note*, and links to copy for their armory and Warcraft Logs (also the *Armory* button under their name).",
            "A short yes to your offer triggers one invite. Turn that off in *Settings* > Raid crew.",
            "*Raid crew*: group members with the addon share the plan and loot while grouped. Add others with `/poogey crew add First Last`.",
            "The *asked* column on *Find people* shows who already whispered a player and what they said. For 15 minutes after that, *Whisper* asks twice.",
            "Friends without Poogey Tools use the *Poogey Raid* addon (`/praid`). Your saved crew reads your recruiting whispers, never other chats: `/poogey crew text off` stops it.",
            "*Raid groups* shows who sits where. Click a role letter to correct it for everyone; type numbers under *Want*, and click a class under *Classes* to ask for it in the ad (right-click for a spec). Drag a player to another group, or onto someone to swap; if they're in the raid and you lead or assist, they really move.",
            "*Fill groups* places people by role and class, *Move raid* moves the real raid to match, *Invite all* invites everyone marked *Coming*.",
            "*Classes* counts who is in or *Coming*. The icons under it are raid buffs, lit when someone brings them.",
            "*Messages* on *Raid groups* holds the ad and the Whisper wording. *Edit* changes the words; *Just me* keeps your own version of the ad.",
            "In *Whispers*, type a first and last name above the list to message anyone. *Add their group* adds the players they speak for.",
            "Pick *1 SR* to *3 SR* or *MS>OS* on *Raid groups*. Then on *Loot*, *Announce* asks for *!sr* whispers and *Lock* closes reserves.",
            "The tiles on *Loot* count who has reserved, drops waiting and drops awarded. The *Next:* line on *Drops & rolls* says what to click.",
            "*Award* only writes down the winner: hand over the item yourself. Saved it wrong? *Reopen* it on *History*.",
            "Try the screens with made-up players: `/poogey raid test`, then `/poogey raid test off`. Loot has its own practice, `/poogey loot test`.",
            "*Raid website* (forever.poogeyspalace.com/raids): double-click *RaidSync.bat* in the addon folder once and say yes to syncing by itself. Then /reload sends who you whispered and your marks, and a /reload a few minutes later brings the website's raids and answers in.",
            "With no plan, *Raid groups* offers tonight's website raid: click *Use it* (or pick it at the top of *Start a raid plan*). It brings in the time, roster and *Came with* links, and keeps taking the website's answers at each login until the raid is over.",
        },
        commands = {
            { "/poogey raid", "open Raid Builder. Use `/poogey raid status` for the plan in chat." },
            { "/poogey crew", "your raid crew (`add`, `remove`, `share`, `text on|off`, `group`, `msg <name> = <text>`, `name <name>`, `clear`)" },
            { "/poogey raid hyjal 9pm", "start a plan. Other raid options include `bd`, `ony`, `coming|maybe|no <name>`, `slots 3 5 12`, `need shaman`, `groups`, `post`, `end` and `test`." },
            { "/poogey group clear", "empty the Find people list" },
            { "/poogey loot", "open Raid Builder > Loot (`loot test` starts a practice raid, `loot test off` leaves it)" },
            { "/poogey web", "raids from the raid website (`web <number>` shows one, `web use <number>` makes it your plan, from the day before)" },
        },
    },
    {
        id = "de", title = "Disenchanting",
        button = { "Open Disenchant", "de" },
        summary = "Disenchant your bags one click per item, and see what the mats were worth.",
        steps = {
            "Type `/poogey de`. The window lists every green and blue armor or weapon in your bags.",
            "Click *Disenchant next* (or press its key) for the top item. Click again for the next.",
            "Rows tagged *(Shift)* are protected: epics, enchanted gear, blue gear you've worn, items worth more than their mats. Hold Shift and click with the mouse for those.",
            "The bottom tiles add up the run: items done, what the mats are worth, and your profit.",
            "Click *New run* to print the totals and start again from zero.",
        },
        more = {
            "The game allows one disenchant per click or key press. The key only works while the window is open.",
            "Left-click a row to skip that item for now. Shift + left-click to do it next. Right-click to never disenchant it, on any character.",
            "Items in an equipment set are left out.",
            "Prices come from your last Auctionator scan; without it you get vendor prices.",
            "Hover any green or blue item anywhere to see what it disenchants into. Turn that off under *Settings* > Windows.",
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
            "*Link accounts*: log in on both, same realm and faction. On one, type `/poogey link <character on the other>` and accept the popup on the other.",
            "From then on they find each other after login. Characters, banks, Sales, Demand and regulars are shared.",
            "*Second PC*: link once from that PC too.",
            "*Updating*: a gold *Update!* note appears in this window when a newer version is out. Double-click *Update-PoogeyTools.bat* in the addon folder, then `/reload`.",
            "*Automatic updates*: double-click *Set-Up-Auto-Update.bat* once on each PC and pick 1.",
        },
        more = {
            "The character you're logged in to is never overwritten by the other account.",
            "Keep both accounts on the same version: some sharing needs both updated.",
            "*Keybinds*: on the account whose keys you like, type `/poogey kb send` and accept on the other. `/poogey kb undo` puts the old keys back.",
            "*PC sync*: PCs never in game at the same time? Double-click *Set-Up-PC-Sync.bat* on each and pick 1. All your Poogey Tools data then follows you through a shared folder (OneDrive, or one on a computer at home), sent when you quit WoW and taken when you start it, from Battle.net too (wait a few seconds on the character screen). `/poogey pcsync` shows its status.",
            "If the updater says *restart WoW*, quit the game fully and start it again.",
            "The .bat files need the addon folder to be a git checkout, which yours are.",
        },
        commands = {
            { "/poogey link [character]", "link accounts (no name: show links)" },
            { "/poogey update", "your version, the newest seen, and how to update" },
        },
    },
    {
        id = "help", title = "Help & commands",
        button = { "Show Lua errors", "errors" },
        summary = "Report a bug, and every command and key binding. Commands also work with /pt.",
        steps = {
            "Something broke? Type `/poogey errors`, click *Select all*, press Ctrl+C, and paste it to Poogey.",
            "A trade listed the wrong items? Right after it, type `/poogey tradelog` and send that along.",
            "`/poogey help` lists the everyday commands in chat.",
        },
        more = {
            "With BugSack installed the error list also shows errors from before your last /reload.",
            "`/poogey debug` prints other details that help with a bug report.",
        },
        keys = true,        -- adds the key bindings, with the keys you've set
        allCommands = true, -- adds the commands from the addon's own list (so it can't go stale)
    },
}

-- Topics from before the Guide was shortened: `/poogey guide board` and a
-- saved last topic still land on the topic that covers them now.
local OLD_IDS = {
    ["group finder"] = "group", raidbuilder = "group",
    gold = "chars", rep = "chars", cd = "chars", bank = "chars", recipes = "chars", consumables = "chars",
    work = "selling", tags = "selling", popup = "selling", invite = "selling", ad = "selling", regulars = "selling",
    board = "window", chats = "window",
    demand = "sales",
    accounts = "sync", pcsync = "sync", update = "sync",
    bugs = "help", commands = "help",
}

-- Key bindings shown in "Commands & keys": { binding command, description }.
local BINDINGS = {
    { "POOGEYTOOLS_POSTAD", "Post trade ad" },
    { "POOGEYTOOLS_POSTAD_NOW", "Post trade ad now (skips the timer)" },
    { "POOGEYTOOLS_BRB", "Break / back (short break)" },
    { "POOGEYTOOLS_CHATSMIN", "Minimize / restore Conversations" },
    { "POOGEYTOOLS_THANKS", "Thanks (the person picked in Conversations)" },
    { "CLICK PoogeyToolsStarButton:LeftButton", "Put the star marker on yourself" },
    { "CLICK PoogeyToolsDisenchantButton:LeftButton", "Disenchant next item" },
}

local TAB_NAMES = { gold = "Characters", sales = "Sales", group = "Raid Builder", settings = "Settings" }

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
    return BLUE .. "/poogey " .. tostring(c.name) .. "|r  " .. GREY .. "-|r  " .. help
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
