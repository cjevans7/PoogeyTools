-- PoogeyTools: Guide
-- The Guide tab: a short walk-through of every feature, one topic at a time.
--
-- KEEP THIS UP TO DATE: when a feature, command, key binding or setting is
-- added or changes, edit SECTIONS below in the same change (and README.md).
--
-- How to write a section (plain data, no code needed):
--   id       short key, used by "/poogey guide <id>" and saved as the last topic
--   title    shown in the list on the left; keep it under ~16 letters
--   summary  one line: what it's for
--   steps    "How to use": short lines, in the order a player does them
--   tips     optional extra lines
--   commands optional { "/poogey x", "what it does" } pairs
--   tab      optional main-window tab to open from the bottom button
--   button   optional { "Label", "subcommand" }: the bottom button runs
--            "/poogey subcommand" instead (for topics without a tab)
-- In any text, `backticks` show as a blue command and *stars* as a gold
-- button or tab name. Keep every list free of gaps (no nil entries).

local _, ns = ...

local SECTIONS = {
    {
        id = "start", title = "Start here",
        summary = "Poogey's toolbox: gold, reputation and cooldowns across all your alts, plus a work mode for selling enchants.",
        steps = {
            "Type `/poogey` (or `/pt`) to open or close this window. Five tabs across the top: *Characters* (Gold, Rep, Cooldowns, Bank and Recipes, picked with the buttons at the top right), *Trade*, *Sales* (Sales and Demand), *Group* and *Guide*. Drag the title to move it, drag the bottom-right corner to resize it, press Escape to close it.",
            "Log in each character once. An addon can only read the character you're playing, so each alt fills in the first time you play it.",
            "Got two WoW accounts? Link them (see *Two accounts*) and both see every character.",
            "Settings are under `/poogey config`, or Interface Options > AddOns > Poogey Tools.",
        },
        tips = {
            "Pick a topic on the left. Every button in the addon has a tooltip: hover it to see exactly what it does.",
            "With atrocityEssentials installed the windows use its look; without it, the normal Blizzard look.",
            "Clicking a name on the Trade board opens your conversation with them (see *Conversations*). Anywhere else, or with that switched off, clicking a name opens a small chat bar of the addon's own under your chat window (the game's chat box breaks in dungeons if an addon opens it). Type, press Enter to send, Escape to close. Shift-click a recipe or item to link it, like the normal chat box. No /commands.",
        },
        commands = {
            { "/poogey", "open or close this window" },
            { "/poogey config", "open the settings" },
            { "/poogey help", "list every command in chat" },
        },
    },
    {
        id = "gold", title = "Gold", tab = "gold",
        summary = "Every character's gold on both accounts, and how much it went up or down today and this week.",
        steps = {
            "Open the *Characters* tab and click *Gold* at the top right. The tiles at the top show your *total gold*, *today*'s change, the last *7 days* and how many *characters* you have. Hover a tile for the full numbers.",
            "Below, one row per character, richest first: full name, level, gold, *Today*, *7 days* (green = gained, red = lost) and when you last played it.",
            "The *Total* row at the bottom adds up every character on both accounts: gold to the copper, plus *Today* and *7 days*.",
            "The faint gold bar behind a row is that character's share of your total. Hover a row for details: which account, share in %, when you last played it.",
            "\"online\" means you're on that character, or your linked account is.",
        },
        tips = {
            "The *7 days* tile and column appear once the addon has a week of history.",
            "Characters from your other account or PC update whenever the accounts sync, even ones you've never logged in to on this PC.",
            "Hide characters in `/poogey config`.",
        },
        commands = {
            { "/poogey gold", "print every character's gold in chat" },
        },
    },
    {
        id = "rep", title = "Reputation", tab = "rep",
        summary = "The big reputation grinds, for all your characters side by side.",
        steps = {
            "Open the *Characters* tab and click *Rep* at the top right. Tracked from the start: Argent Dawn, Timbermaw Hold, Cenarion Circle, Thorium Brotherhood, Zandalar Tribe, Brood of Nozdormu, Hydraxian Waterlords, Shen'dralar, Wintersaber Trainers and the battleground factions.",
            "A faction only shows once one of your characters has met it.",
            "Tick *All factions* (top right) to list every faction anyone has met, grouped like the reputation screen.",
            "The tiles at the top count your characters, the factions shown and how many character/faction pairs are Exalted.",
        },
        commands = {
            { "/poogey watch <faction>", "add a faction (part of the name is enough)" },
            { "/poogey unwatch <faction>", "remove one" },
            { "/poogey rep [faction]", "print it in chat" },
            { "/poogey rescan", "re-read this character's reputation now" },
        },
    },
    {
        id = "cd", title = "Cooldowns", tab = "cd",
        summary = "Mooncloth, transmutes, the Salt Shaker and other craft cooldowns: what's ready and when.",
        steps = {
            "Open each crafter's profession window once, so the addon learns their recipes.",
            "After that, crafting updates the timer straight away. The *Cooldowns* view (*Characters* tab, *Cooldowns* button) shows how long each one has left.",
            "At login, chat lists the cooldowns that are ready. An alert pops up on screen when one finishes while you play.",
            "A *Cooldowns ready* box stays at the top of the screen while any are ready: one line per cooldown and character. Click it to open the *Cooldowns* view.",
            "Close the box with its X: it comes back when another cooldown becomes ready, and at your next login. Using a cooldown takes its line away by itself.",
            "Don't do a cooldown any more? Right-click its line in the box to stop showing it there. The *Characters* tab name and its *Cooldowns* button turn green while any are ready.",
            "The tiles at the top show how many are *ready now*, when the *next* one is ready, and how many *crafters* have one.",
        },
        tips = {
            "Times use your computer's clock. If you change the clock, reopen each crafter's profession window.",
            "Drag the ready box anywhere; it hides during combat. Turn it or the alerts off in `/poogey config`.",
        },
        commands = {
            { "/poogey cd", "print every character's cooldowns" },
            { "/poogey cdclear <recipe>", "stop tracking one on this character" },
            { "/poogey cdbox", "show the ready box again after closing it" },
            { "/poogey cdbox reset", "move the ready box back to the top" },
            { "/poogey cdbox unhide", "show cooldowns you right-clicked away again" },
        },
    },
    {
        id = "work", title = "Working trade", tab = "trade",
        summary = "Sitting down to sell enchants? One button turns on gold per hour, chat watching and everything below.",
        steps = {
            "Open the *Trade* tab and press *Clock in* (or type `/poogey work`). Press *Clock out* when you're done.",
            "Quick start: `/poogey in` clocks in (or ends a lunch break) and opens the Conversations window, your main trade window with the Board inside it. `/poogey out` clocks out and closes it.",
            "Clocking out any way (button or command) closes Conversations. `/poogey chats` brings it back if you still need it.",
            "Gold per hour (time, net gold, gold per hour) shows in the window's title bar. A small floating window shows it too, but it steps aside while Trade or Conversations is on screen.",
            "Every money change counts (tips, mats you buy, repairs), so press *Lunch break* when you step away. *Back to work* starts it again.",
            "*Lunch break* also stops auto-decline and auto-invite: group invites get the normal popup, so you can join friends. Board and Requests keep filling. *Back to work* turns them back on.",
            "*Lunch break* also sets /dnd with your lunch auto-reply, so anyone who whispers gets an answer and the time you'll be back. *Back to work* or clocking out turns it off.",
            "Stepping away for a bio break or snack? Press *BRB*: in a group it tells party (or raid) chat, it sets /afk with your BRB auto-reply so the game answers whispers, and it takes a *Lunch break* if you're clocked in.",
            "Press *Back* (same button) when you return: it clears /afk, tells the group you're back and goes back to work. Edit the messages, auto-replies and minutes in *Setup*. {time} in a message becomes the server time you'll be back.",
            "One toolbar along the top: *Board*, *Ad*, *Setup* and (on the Board) *Recipes* on the left; *BRB*, *Clock in*, *Lunch break*, *Post ad* and *Pop out* on the right.",
            "*Pop out* moves Trade into its own window. *Dock* or its X puts it back.",
            "*Setup* (in the Trade tab) has every switch: quick reply, thank-you, tip nudge (*Tip?*) and no-tip (*Poor*) whispers, sounds, floating window and more. Only the enchant popup's switches are in `/poogey config`.",
        },
        tips = {
            "It keeps going through /reload and relogs, and never counts time you're offline.",
            "A sound plays and the tab shows a count when someone new posts or whispers.",
            "Each time you work is logged on the *Sales* tab, so you can see which days and hours sell best.",
        },
        commands = {
            { "/poogey in", "clock in and open Conversations (the Board is its Board filter)" },
            { "/poogey out", "clock out and close Conversations" },
            { "/poogey work", "clock in or out of working trade" },
            { "/poogey ready", "post your party heads-up (get your mats ready)" },
            { "/poogey trade", "open Trade" },
            { "/poogey gph pause", "lunch break or back to work (gold count, auto-decline, auto-invite)" },
            { "/poogey brb", "quick break: tell your group, go /afk, pause work (again: back)" },
            { "/poogey gph resume", "resume only" },
            { "/poogey gph reset", "start the gold count over" },
        },
    },
    {
        id = "board", title = "Board & Requests", tab = "trade",
        summary = "Who wants an enchant right now: buyers from chat on the Board, people you're talking to on Requests.",
        steps = {
            "*Board* (bottom) shows posts with your watch words from every chat channel you're in, plus /say and /yell. One line per player, newest first; hover for the full message.",
            "While you're clocked in, anyone who joins a party you lead also gets a Board row (\"joined your group\"), so you have their row buttons (Ask, Trade, Recipe). Skipped if they're already on the Board or Requests, or are your own character. The row stays while they're in the group and goes when they leave.",
            "*Requests* (top) shows everyone who whispers you, with the conversation in the tooltip.",
            "Whispering someone on the Board (by button or by typing) moves them to Requests.",
            "Each row's buttons sit on the left, right after the name and status, always in the same spots: *Got you* (whispers your quick reply right away; change it under *Setup*, or clear it so Got you just opens a whisper; on Board rows and open requests), then the main button for what fits right now, then a small scroll icon (*Recipe*, see below). The message is to their right, and the red X at the far right takes them off. On the Board it's *Ask* (or gold *Cru*). On Requests it moves along as you go: *Ask* until you've answered them, then *Invite*, then *Trade* once they're in your group, then *Done* once they're enchanted, then *Ty* to thank them.",
            "Right-click a row for everything else: *Trade*/*Invite*, *Ask*, *Cru* or *Crusader price*, *Got you* (your quick reply), *Send recipes* (right away), *Pick recipes to send...* (the basket), *Enchanting link*, *Done*/*Reopen*, *Ty*, *Poor*, *Block* (Board) and *Remove*. Only what applies to that person is listed; hover an item to see exactly what it whispers.",
            "*Done* marks a request finished and whispers your thank-you (once per person). A finished trade marks them done too. *Reopen* (right-click) undoes it.",
            "Each Requests row has a coloured status, sorted by what needs you first: *In trade* (blue, trading now), *New* (green, unanswered whisper), *Mats in* (orange, they gave you mats but their enchant isn't on yet), *Paid* (gold sent, no enchant yet), *1 left* (part done), *Replied*, *Done* (no enchant) and *Enchanted* (green tick). Hover a row for what it means and what their last trade had in it.",
            "Enchanted rows start with what you gave them, e.g. \"Gave: Crusader\". Anyone you trade who isn't on Requests yet is added, working or not.",
            "Someone who asked for enchants on several items (say Crusader and boots) stays open after the first trade: their status shows \"1 left\", and the done one is ticked in their tags. Trade them again for the next one. The enchant popup marks what they already got with (done).",
            "Someone asking for Crusader gets a gold *Cru* main button: it whispers your Crusader price (mats + a tip, customary 3-5g, whatever they like) and goes away once they've had it. For anyone else (or to send it again), right-click their row and pick *Crusader price*, or target them and type `/poogey cru`, or `/poogey cru Name`. Change or blank the message under *Setup*.",
            "Got stiffed? *Poor* (right-click menu) whispers your no-tip message instead of the thank-you, then takes them off Requests. It's there on finished rows too, so you can use it after the trade. Change or blank the message under *Setup*.",
            "On a finished (done) row, the green *Ty* button whispers your thank-you and takes them off Requests. If they whisper again later, they come back as a new request.",
            "Took someone off (*Ty*, *Poor*, the X or *Clear done*) and they whisper back just \"ty\", \"thanks\" or \"<3\" in the next 15 minutes? They stay off. Anything more (a question, an enchant, a link) puts them back on as usual. This resets when you /reload.",
            "Click a row to open your conversation with that player in the *Conversations* window (see *Conversations*), with the reply box ready to type in. Ctrl-click a row to invite them.",
            "Alt-click a row to take that player off the list (same as the X).",
            "To trade someone, use their *Trade* button or right-click > *Trade*. They must be in your group (or your target) and close by. Works on finished rows too.",
            "*Recipe* button: the small scroll icon right after the main button on every Board and Requests row. Click it to whisper the recipes they asked for straight away (one whisper). If they didn't name an enchant, it opens the Recipe sender (below) instead. Right-click it to open the basket any time.",
            "*Recipe sender* (the *Recipes* button on the toolbar, Board view): a window under the Trade window for sending recipes to anyone. Search and stack recipes first, then pick who gets them in *To:*: type part of a name and pick from people on Requests, the Board and in your party, or use the last row to send to the name exactly as typed (anyone, even someone not on your lists). It stays open (see below).",
            "While the Recipe sender is open, right-click > *Pick recipes to send...* on someone's row or party button makes them the one it sends to. Recipes you added yourself stay; the last person's guesses swap for the new person's, and *sent* marks clear, so a half-sent stack can go to the next buyer.",
            "Shift-click a row, party member or party chat name to whisper them your Enchanting link straight away (so they can browse all your recipes). From the Board this moves them to Requests.",
            "From a row: right-click > *Pick recipes to send...* (or right-click the Recipe icon) to open it for that buyer, with everything they asked for. It opens under the window (above it if the window is low on screen), never beside it, so your Enchanting book stays clear. Under *To:* is the last thing they wrote (hover it for all of it). The *Basket* below holds the recipes the addon spotted: click one to take it out. The window only grows as tall as what it shows.",
            "To add a missing recipe, type in the basket's search box: part of a name (\"crus\", \"boots agi\") or a number (\"+9\", \"+9 bracer\", \"+10 to bracers\"). Numbers match the recipe's effect (\"increase Strength by 9\"), read from your Enchanting window or the saved recipe link. Click a match, or press Enter to add the top one. While the search box has the cursor, you can also Shift-click a recipe in your Enchanting book to add it.",
            "*Send* whispers the basket: one whisper per click, with as many recipe links as fit (clicking a link shows its mats). If there's more, the button says *Send next (N left)*. Sent ones turn grey, and once everything has gone out the basket and To: empty themselves, ready for the next buyer. Enter on an empty search box sends too, once you've added or taken out a recipe. Orange recipes have no link saved, so they go as their mats in plain text. It stays open with the Board, even after /reload, until you close it (its X or *Recipes* again); Escape only lets go of the keyboard. Until they're all sent, the recipes you added yourself are kept, even after /reload (*Clear* empties the basket). Drag it by its background to move it anywhere; it remembers the spot. Drop it on (or right next to) your Enchanting window to dock it there: it then moves with that window while it's open (drag it off to undock). Right-click its background to put it back under the window.",
            "The basket learns: if you searched the buyer's own words (\"+10 bracers\") to add a recipe, Send remembers those words for it, so next time a post saying that is tagged by itself (it shows what it learned). Taking out a wrong guess forgets the name behind it. `/poogey aliases` lists what it learned.",
            "The *Party* panel (at the top of the Board view while you're in a group, above Requests, so it never moves) shows who's in your group as big buttons that stretch to fill the row: class icon, name in class colour and level, tinted by their Requests status (orange = mats in, and so on). Each has a *Trade* button. Click a name to open your conversation with them, Shift-click to whisper them your Enchanting link, right-click for *Trade*, *Got you*, *Send recipes*, *Pick recipes to send...*, *Enchanting link* and, if you lead, *Remove from group* (asks first).",
            "Once your group has 4 or more, a green *Heads-up* button shows next to the Party header: one click posts your heads-up to party chat (thanks for waiting, get your mats ready). It stays while the group is that big, so you can send it again when it's busy. While working, a chat line reminds you when the group fills up. Change or blank the message under *Setup*, or type `/poogey ready`.",
            "*Book* (right of the Party header, next to *Leave*) posts your Enchanting link to party chat (raid chat in a raid), so everyone can click it and browse all your enchants. Open your Enchanting window once on this character first so it's saved.",
            "*Leave* (far right of the Party header) leaves your group, after a Yes/No box. Members keep their spot in the order they joined, so nobody moves when a trade ends; a gap left by someone leaving closes once your mouse is off the members. In a raid the rest show as \"+N more\" (hover for names).",
            "*Party chat* (the box at the bottom of the Board view) repeats your party and raid chat, newest at the bottom, so you don't miss it when it's busy. Buyers on Requests show their status, e.g. \"(Mats in)\". Click a name to whisper them, Shift-click to whisper them your Enchanting link. Click empty space in the chat box to start typing in /p (/ra in a raid). Mouse wheel scrolls back. In a group the chat box stays at the bottom (it shows even before anyone talks), so nothing jumps as Requests and Board rows change.",
            "Each part only takes the room it needs, on a solid dark background.",
            "While you're working, a short ping plays for party chat from others. On another view, the *Board* button shows a blue \"+N\" for unread party lines. Turn the chat box or the ping off under *Setup* (the member list always shows).",
        },
        tips = {
            "Other enchanters are kept off: a post needs a buyer word (lf, wtb, need...) and is hidden by ignore words (wts, selling...). Edit both under *Setup*.",
            "Recipe links and your Enchanting link come from your Enchanting window: open it once (recipe links are shared by every character on the account; the Enchanting link is per character). They refresh every time you open it. A recipe with no link saved yet goes as its mats in plain text.",
            "*Block* hides a player for good. Anyone posting more than 4 times in 15 minutes is hidden until you /reload.",
            "Posts leave the Board after 15 minutes. On Requests, *Clear done* turns into *Clear all* when nothing is finished, and that needs a second click.",
            "Someone hidden for posting too often is listed under *Setup*, with an *Unhide* button to show them again.",
        },
        commands = {
            { "/poogey block [name]", "hide a player from the Board (no name: list)" },
            { "/poogey unblock <name>", "show them again" },
            { "/poogey cru [name]", "whisper your Crusader price (no name: your target)" },
            { "/poogey recipe [name]", "open the Recipe sender (no name: for your target, or just open it)" },
            { "/poogey aliases", "list the recipe names the basket learned ('clear' forgets all, 'clear <name>' one)" },
        },
    },
    {
        id = "chats", title = "Conversations",
        button = { "Open Conversations", "chats" },
        summary = "Every whisper conversation in one window, like a chat app: who's waiting, the whole chat, your party, and the trade buttons.",
        steps = {
            "Open it with the *Conversations* button on the Trade board (next to *Clear done* on the Requests line), by clicking a row or party member on the board, or with `/poogey chats`.",
            "Left side: everyone you've whispered with lately, newest first, plus anyone open on Requests. Each row is tinted by their status (green *New*, orange *Mats in*, blue *In trade*...) and shows their last line. A green (2) means lines you haven't read.",
            "*Party* sits at the top while you're in a group: your party and raid chat. Pick it and type to talk to your party.",
            "Someone who invites you or asks to join your group while you work jumps to the top of the list too, marked new. Anyone you invite (any button, the Board or /invite) also moves to the top, with a blue *Invited* tag (not marked new). New messages are hard to miss: the row glows red with \"2 NEW\" by their name, the *All*, *Waiting* and *Party* tabs show a red count, and the list says when someone with new messages is scrolled out of view.",
            "The buttons over the list filter it: *All*, *Waiting* (their last line is theirs, so they're waiting on you), *Board* (the trade-chat posts the Board caught, newest first: click one to start a chat, Alt-click to remove it) and *Party* (your group chat).",
            "The *Board* is always on, under the list: the newest trade-chat posts (green time = new), each with its own *Invite* (turns into *Trade* once they're in your group) and *Got you* button. Click a post to talk to them, right-click for the menu, Alt-click to take the post off. It holds still while your mouse is on it. *See all* shows every post in the list.",
            "*Trades with ...* (right side, under the Recipe sender): every trade with whoever you picked, newest at the top, item by item: what you *got* (gold, items) and what you *gave* (gold, items, the enchant), plus recipe links you sent them. The title shows the gold you got from them. Scroll it with the mouse wheel. Kept 30 days on this character.",
            "The *_* button by the close X minimizes it to a small, faint bar (also `/poogey chats min` or a key binding): you stay clocked in, whispers keep coming, and the bar shows unread and new Board posts. Click the bar to bring the window back; drag it to move it.",
            "Across the top: *Clock in* / *Clock out*, *Lunch break*, *BRB*, *Post ad*, and on the right *Setup* and *Edit ad*. Clocking in (or `/poogey in`) opens this window; clocking out closes it.",
            "*Your group* (bottom right, while you're in a group): who's in it, each with their status and a *Trade* button. Click a name to open their chat, right-click for the menu. People keep their spot, so nothing moves under your mouse.",
            "Click someone to see the whole conversation on the right, with times: their lines in pink, yours with a blue *You:* in pale blue, with a gap each time the speaker changes. Their Board post shows too, in grey.",
            "Type in the box at the bottom and press Enter (or *Send*) to whisper them. Shift-click an item or recipe to link it. After sending, your keys go back to the game; Escape does that too, and Escape again closes the window.",
            "The buttons above the chat always sit in the same spots, in two groups. First, talking to them: *Invite* (it turns into *Trade* once they're in your group), *Got you* and *Ask* (whispers your 'what enchant are you looking for?' message). Then the canned whispers: *Cru*, *Mats+tip* (your price message, 'Just your mats + a tip!'), *Tip* (a friendly tip reminder for mid-trade), *Done* (it turns into *Ty* after the trade) and *Poor* (the no-tip thank-you). Change the wording under Setup; recipes go through the Recipe sender on the right. Greyed out means it doesn't fit right now; hover any of them to see exactly what it whispers.",
            "The *Recipe sender* is built into the right side of the window and always sends to whoever you picked: it starts with the recipes they asked for, you can search and add more, then *Send*. Pick *Party* on the left and it sends to your party chat instead (raid chat in a raid); you can also pick *Your party* in its To: list. It moves back to its own window when you close Conversations.",
            "Right-click a name (in the list, or their name in the chat) for the same menu as on the Trade board: *Invite*, *Ask*, *Crusader price*, *Enchanting link*, *Pick recipes to send...*, *Done*, *Poor*, *Tip*, *Remove* and so on. Only what fits that person is listed.",
        },
        tips = {
            "*Keep history* (bottom left) saves your whispers on this character: the last 50 lines with up to 30 people, for 7 days, so they're still there after a /reload. Untick it (click twice) to stop saving and forget them.",
            "*Board click opens here*: untick it to have board clicks open the small quick chat bar again, as before.",
            "Party chat isn't saved: a /reload clears it.",
            "Same shortcuts as the Board on every name here (the list, Board posts, Your group and names in the chat): *Ctrl-click* invites, *Shift-click* whispers your Enchanting link, *Alt-click* removes them (forgets the conversation and takes them off Requests and the Board; on a Board post, just the post).",
            "Shift-click a link in the chat while you're typing a reply to put it in your reply.",
        },
        commands = {
            { "/poogey chats [name]", "open or close Conversations (on a player, if you name one)" },
            { "/poogey chats min", "shrink Conversations to a small bar, or bring it back" },
        },
    },
    {
        id = "tags", title = "Enchant tags", tab = "trade",
        summary = "See at a glance what each buyer wants and whether you can make it.",
        steps = {
            "Open Enchanting once with every header expanded. That teaches the addon your recipes and their mats.",
            "Board and Requests rows then show what the player asked for, e.g. \"Crusader, Boots Stam +1\".",
            "Green = you know it and have the mats. Gold = you know it but are short of mats (or the addon doesn't know its mats yet). Red = this character doesn't know it.",
            "Hover a row to see each enchant's mats, e.g. \"Large Brilliant Shard 3/4\".",
            "*Mats helper:* while working, trading with someone on your lists opens a small panel under the trade window (below the enchant popup when that's up): what's ready, what's ready after this trade, what's missing, and what their mats could make.",
        },
        tips = {
            "Mats are counted from your bags only, not the bank.",
            "Tags are guessed from English words, so a vague or odd request can be missed or tagged wrong.",
            "The mats helper only reads; it never casts or trades. Turn it off under *Setup*.",
        },
    },
    {
        id = "popup", title = "Enchant popup",
        summary = "Enchant a customer's item, and accept the trade, from a list next to your Working trade window.",
        steps = {
            "Open your Enchanting window, then trade. When they put an item in *Will not be traded*, a popup lists every enchant you know for that slot.",
            "Enchants they asked for are at the top, marked with a yellow asterisk.",
            "Click a green or yellow row to put it on their item. If the glowing hand stays on your cursor, click their item yourself.",
            "Already enchanted? The game asks to replace it: click the same row again (or double-click), or click Yes on its question.",
            "Once the enchant shows on their item, click the row again or *Accept trade*. They still accept on their side.",
            "No gold in the trade? *Tip?* (next to Accept) whispers them a polite tip nudge. It works once the enchant is on their item and they've put in no gold, and only once per person (again after 10 minutes). Change or blank the message under *Setup*.",
            "It hangs under the game's trade window. Drag the trade window anywhere (see below) and the popup comes with it.",
            "Rather have it beside the *Working trade* window? Tick that box in `/poogey config`. It then sits right beside that window while it's open, and also shows for mats-only trades with just *Accept trade* (check what they put in first).",
            "When the trade completes, the enchant that went on their item is saved: it shows on their Requests row and counts as *given* on the Demand view (*Sales* tab). Enchants cast by hand from your Enchanting window count too.",
        },
        tips = {
            "Colours: green = you have the mats, blue = needs the mats they put in (accept, then trade again), red = missing mats, yellow = mats unknown.",
            "Works in any trade, working or not. It hides during combat.",
            "The X hides it until the next trade. In `/poogey config` you can turn it off, or put it beside the Working window.",
            "*Move the game's windows:* drag the trade window or your Enchanting window by its top edge (out of combat) to put it anywhere, say trade window, Working board, then Enchanting side by side. It opens there from then on. `/poogey resetwindows` puts them back.",
        },
        commands = {
            { "/poogey resetwindows", "put the trade and Enchanting windows back in the game's spots" },
        },
    },
    {
        id = "invite", title = "Invites & star", tab = "trade",
        summary = "Invites handled for you while working, and a star on your head so buyers can find you.",
        steps = {
            "*Auto-invite:* while working (not paused), a short whisper like \"inv\", \"inv pls\" or \"invite me\" gets an invite right away. Their request says (auto-invited).",
            "*Auto-decline:* while working (not paused), group invites are turned down for you and the inviter goes onto Requests with an *Ask* button, back at the top as New even if you'd finished them before. Your own characters still get through.",
            "*Star marker:* addons can't place markers, so bind a key: Esc > Key Bindings > AddOns > Poogey Tools > \"Put the star marker on yourself\". Chat reminds you when to press it.",
        },
        tips = {
            "The star only works in a group; in a raid you need lead or assist.",
            "Rather use a macro? `/poogey star` shows the line to copy.",
            "Turn auto-invite, auto-decline and the star reminder off under *Setup*. *Lunch break* on the Trade toolbar stops both for a while.",
        },
        commands = {
            { "/poogey star", "how to set up the star key or macro" },
        },
    },
    {
        id = "ad", title = "Trade ad", tab = "trade",
        summary = "Write your enchanting ad once, then post it with one click.",
        steps = {
            "In the Trade tab, open the *Ad* view and write your ad. `{loc}` becomes where you are; `{enchants}` becomes your ticked enchants, most wanted first.",
            "*Post ad* (or the floating window's button) posts it to Trade: one click, one message.",
            "The button then counts down (3 minutes by default); while you're working, a sound plays when you can post again. Shift-click posts early.",
            "Hover *Post ad* to see exactly what will be sent.",
        },
        tips = {
            "Nothing is ever posted for you: the game only allows it from a click or key press.",
            "Tick *Also /yell it* to reach players around you, e.g. at the auction house.",
            "Trade happens in another channel on your server? Put its name or number in *Post in channel*.",
            "Bind a key: Key Bindings > AddOns > Poogey Tools > \"Post trade ad\".",
        },
        commands = {
            { "/poogey ad", "post your ad once" },
            { "/poogey ad now", "post it even if the timer isn't up" },
            { "/poogey adforget", "forget this character's enchants (and its Recipes checklist)" },
        },
    },
    {
        id = "regulars", title = "Regulars", tab = "sales",
        summary = "Spot and spoil your repeat customers: stars, \"Back!\" tags, milestone cheers and a special thank-you.",
        steps = {
            "Nothing to set up. Anyone who pays you, or gets an enchant or conjured food/water from you in a trade, becomes a customer (working or not). Free mats-only trades don't count.",
            "Trades with the same person within 2 hours are one visit. From their 2nd visit they're a *regular*.",
            "On *Board* and *Requests*, a regular's message starts with a gold star and what they pay per visit, e.g. \"12g/visit\". Anyone you clicked *Poor* on gets a red \"no tip x2\". Hover the row for visits, gold paid and when you last saw them.",
            "When a past customer posts on the Board or whispers you after 2+ hours away, their row says \"Back!\" for the rest of the session. Nothing goes to chat.",
            "Visits 3, 5, 10, 25, 50 and 100 get a cheer in your chat.",
            "From their 2nd visit, *Done* and *Ty* send your *thank-you for regulars* instead of the normal one. `{n}` in it becomes the visit number. Hover the button to see exactly what goes out.",
            "The *Customers* view on the *Sales* tab lists everyone: tiles for customers, how many came back, your top fan and gold per visit, then visits, paid, per visit, no tips (only when someone has one) and last seen. Click a name to whisper them; Alt-click or the red X takes someone off.",
        },
        tips = {
            "Change or blank the regular thank-you under *Setup* (blank = everyone gets the normal one). Untick *Celebrate regulars* there to stop the \"Back!\" tags and cheers; counting carries on.",
            "\"Back!\" is forgotten when you /reload or log out.",
            "Linked accounts share customers and no-tips, so visits on both accounts add up.",
            "Nothing is ever whispered on its own: the regular thank-you only goes out when you click *Done* or *Ty*.",
        },
        commands = {
            { "/poogey regulars", "open the Customers view on the Sales tab" },
        },
    },
    {
        id = "demand", title = "Demand", tab = "demand",
        summary = "What buyers ask for, week by week, so you know what sells.",
        steps = {
            "Open the *Sales* tab and click *Demand* at the top right (or type `/poogey demand`).",
            "While you're working, it counts every buyer post on your Board and every whisper that names an enchant. Each person counts once per enchant per week.",
            "Pick the weeks on the bar under the tiles: *This wk*, *Last wk*, *4 wk*, *12 wk* or *All*. *<* and *>* step one week at a time. The Sales view uses the same pick.",
            "The tiles: people who *asked*, enchants *given*, how many *traded*, and asks *per hour* worked, for the weeks picked. Over several weeks, people are added up week by week. Hover a tile for more.",
            "*Given* is real, not guessed: each enchant you actually put on someone's item in a completed trade (read from the trade window), working or not.",
            "The table lists every enchant asked for or given, with its slot (\"Weapon: Crusader\"), most asked first. Click a column title to sort by it; click again to flip it (least first).",
            "*Wk before* / *Prev 4 wk* and *Change* compare with the same number of weeks just before, once those have data. Hover a row for whispers vs Board posts.",
            "Plain speed asks (\"boots speed\", \"run speed\") count (and show on Board and Requests rows) as *Boots: Speed* if you know that recipe. Only asks saying \"minor\" count as *Minor Speed*.",
            "The chart shows the weeks with data out of the 8 ending with the last week picked; the weeks counted are bright. Click an enchant row to chart only that one; click a bar to show just that week.",
        },
        tips = {
            "Tick *Per hour* so a week you worked less doesn't look quiet.",
            "Tick *Given* to chart the enchants you gave instead of what people asked for.",
            "Enchants you give also push them up your ad's \"most wanted\" order.",
            "Untick *Record* to stop counting; the history stays.",
            "Weeks start Tuesday at midnight, your computer's time (Sales too). Linked accounts share demand.",
        },
        commands = {
            { "/poogey demand", "open this tab" },
            { "/poogey demand reset", "erase the history (type it twice)" },
        },
    },
    {
        id = "sales", title = "Sales & times", tab = "sales",
        summary = "When you worked and what you made, per character and service, so you can see which days and hours sell best.",
        steps = {
            "Just work as usual: *Clock in* on the Trade tab, on any character. Every minute you work (not paused) is logged in the hour it happened.",
            "Gold a buyer puts in the trade window counts as *trade gold* when the trade completes (minus any gold you put in). Loot, vendor, mail and your own alts don't count.",
            "Each trade gets a service: *Enchants* (an enchant went on their item), *Food & water* (you gave conjured food or water), *Portals* (you cast a mage portal 5 minutes before or 3 minutes after) or *Other* (tips and the rest).",
            "Open the *Sales* tab (the *Sales* button at the top right). Pick the weeks on the bar under the tiles: *This wk*, *Last wk*, *4 wk*, *12 wk* or *All*; *<* and *>* step one week at a time. Demand uses the same pick. The tiles show hours, trade gold, gold per hour and trades.",
            "The two buttons after the weeks (*All characters*, *All services*; click: next, right-click: back) pick whose time and which service's gold to count.",
            "*Best times*: one row per weekday, one square per hour. Brighter = more gold per hour worked; grey = worked but sold nothing; faint = never worked then. The key under the grid shows the colours, and a white outline marks right now. Hover a square for its numbers.",
            "The *Best gold per hour:* line names your top 3 hour slots (30+ minutes worked there). *Whole day* on the right shows each weekday's gold per hour, then hours worked.",
            "*Weekly totals* under the grid: your last 8 weeks (Tuesday to Monday), each with trade gold and hours, and a gold bar along the bottom for how it compares. The weeks you picked are lit; click a week to show just that week. Weeks from before you started logging are left out. The top line has this week so far, last week and (once two weeks are done) your average week.",
            "*Sessions* lists each time you worked: when, which character, how long, trade gold, trades, net gold and gold per hour. *Asks* and *Poor* only show when a session has some.",
            "*Characters* lists every character on both accounts: hours, gold from Enchants, Portals, Food and Other, total, trades and gold per hour. *Portals* and *Food* only show when someone sold one. *(other)* after a name means it's from your linked account.",
            "*Customers* lists your repeat customers (see *Regulars*).",
            "*Top sellers* puts every enchant, plus Portals, Food & water and Other, in one list: how many you *Sold*, the *Gold*, the *Avg* per job, how many *Asked* (from Demand) and how often they paid nothing (red at 25% or more). Most sold first.",
            "Click a column title in *Top sellers* to sort by it, and again to flip it: least sold, most gold, most asked... Enchants people asked for but you never sold show with *Sold 0* at the bottom. The top line has your overall average, no-pay share and best-paying enchant (3+ jobs).",
            "A buyer's trades within 15 minutes are one job: gold they send before or after the enchant counts toward it, split evenly if they got several enchants.",
            "Every *Poor* you click (the no-tip whisper on Requests) is counted: per session in *Sessions*, and in total on the *Top sellers* top line.",
            "*Sessions* also shows *Asks*: how many different people asked for an enchant while that session ran (Board posts and whispers naming one). Hover a session for which enchants they asked for.",
        },
        tips = {
            "Linked accounts share their sales logs, so everything adds up across both accounts.",
            "Click *Gold / hour* to switch the colours and Best line to trades per hour.",
            "Time isn't split by service: Portals gold per hour divides by all the hours that character worked.",
            "A short pick has few samples per square, so it swings a lot. Use *12 wk* once you have the history.",
            "*Weekly totals* always shows the last 8 weeks, whatever you pick. Make the window taller if you don't see it.",
            "*Asked* in Top sellers is hidden with one character picked (asks aren't per character) or with Portals, Food or Other picked. Demand keeps 26 weeks, so with *All* it only covers those.",
            "A single week picked with *<* *>* or a click is forgotten at /reload; the preset buttons are remembered.",
            "A session runs from Clock in to Clock out; *Reset* in the floating window starts a new one.",
            "Untick *Record* to stop logging; the history stays.",
        },
        commands = {
            { "/poogey sales", "open this tab" },
            { "/poogey sales reset", "erase the history (type it twice)" },
        },
    },
    {
        id = "de", title = "Disenchanting",
        summary = "Mass-disenchant your bags with one click per item, and see what the items and the mats were worth.",
        steps = {
            "Type `/poogey de` to open the *Disenchant* window. It lists every green and blue armor or weapon in your bags. The top one goes next.",
            "The top tiles show how many items there are, what they're worth (AH price if you could sell them there, else vendor) and what their mats should sell for on average.",
            "Hover any green, blue or purple armor or weapon (bags, links, the window's rows) to see what it disenchants into: each mat with its amount and chance, its AH price, and the average *Disenchant value*.",
            "Click *Disenchant next* (or press its key) to disenchant the top item. Click again for the next one.",
            "The bottom tiles add up the run: items done, what the *mats* you got are worth, and your *profit* or loss.",
            "Click *New run* to print the totals in chat and start again from zero.",
        },
        tips = {
            "The game allows one disenchant per click or key press. No addon may disenchant a whole bag from one click.",
            "Bind a key (Key Bindings > AddOns > Poogey Tools > Disenchant next item) and just tap it.",
            "Items in an equipment set (the game's, ItemRack or Outfitter) are left out. Hover \"left out\" to see which.",
            "Right-click a row to never disenchant that item. Tick *Show ignored* to see them and right-click again to undo.",
            "Prices come from your last Auctionator scan. Without Auctionator you get vendor prices. In the *Mats est.* column a green star means the mats beat selling the item, red means sell it instead. A grey ? means some mats had no AH price yet, so the value is a low guess.",
            "The chances are the classic disenchant tables by item level. Turn the tooltip lines off in Interface Options > Poogey Tools.",
            "Epics are left out unless you tick *Include epics*, and then you hold Shift to disenchant one.",
            "An item the game won't let you disenchant (skill too low) is skipped and greyed. Right-click it to try again.",
            "Turn on Auto Loot, or loot each time: the button waits while the loot window is open.",
        },
        commands = {
            { "/poogey de", "open or close the Disenchant window (also /poogey disenchant)" },
        },
    },
    {
        id = "group", title = "Group finder", tab = "group",
        summary = "Find players for a dungeon or raid from LFG chat, see who fits, and whisper or invite them in one click.",
        steps = {
            "Open the *Group* tab. Posts from LookingForGroup, General and Trade chat that say LFG, LFM or name a dungeon show up, newest first. Join the LookingForGroup channel to see the most.",
            "Whispers like \"can heal for brd, inv?\" show up too, marked *[W]*. So does whatever your last search in the game's Group Finder found, marked *[GF]*: search there again to refresh it.",
            "Pick a size on the top left (*Dungeon*, *Raid 10*, *Raid 20*, *Raid 40*) and type the dungeon after *For:* (brd, strat, mc...) then press Enter. Its posts go to the top.",
            "Set *Me:* to your own role. The tiles count tanks, healers and DPS in your group, you included. Green means that slot is full.",
            "Rows tinted green would fill an open slot. Letters show their role: blue *T* tank, green *H* healer, red *D* DPS. Grey letters are a guess from their class.",
            "Click *Whisper* to send your offer (\"Need a healer for Blackrock Depths, want an invite?\"), or *Invite* to invite them straight away.",
            "If they answer \"inv\", \"yes\" or \"sure\", they're invited for you, once.",
        },
        tips = {
            "*Players* shows people looking for a group, *Groups* shows groups looking for more (Whisper there asks to join), *Both* shows both.",
            "*[exp]* or *[new]* before a message: they said they're experienced, or that it's their first time.",
            "Hover a row for the whole post, the dungeon's level range, what they whispered back, and their GearScore if TacoTip or GearScoreLite already knows it.",
            "Right-click a row to ask about their experience, set the role they'll count as, or hide them. Alt-click hides, Ctrl-click invites, Shift-click Whisper opens a blank whisper.",
            "Click a group member next to the tiles to change the role they're counted as.",
            "Change all three whispers, and turn the auto-invite off, under *Setup*. Fill-ins: {role} {dungeon} {myrole} {class} {level}.",
            "Posts drop off after 20 minutes. The list is kept all session, even with the tab closed.",
            "While you work trade, people you whispered from here stay off Requests, and a group you asked to join can still invite you.",
        },
        commands = {
            { "/poogey group", "open the Group tab" },
            { "/poogey group clear", "empty its list" },
        },
    },
    {
        id = "bank", title = "Bank & bags", tab = "bank",
        summary = "What's in every character's bank and bags, on both accounts, in one searchable list.",
        steps = {
            "Open the *Characters* tab and click *Bank* at the top right. Bags are saved by themselves; a bank is saved when you open it, so open the bank once on each character.",
            "One row per item, most first: how many in *Bank* and *Bags*, the *AH value* and *Who has it*. Hover a row for each character's count and when its bank was last seen.",
            "Type in *Search* to find an item by name. Type the start of a character's name (3 letters or more) to list only what that character has.",
            "*All*, *Bank* and *Bags* at the top right pick what's counted.",
            "The *banks seen* tile says how many characters' banks are saved; hover it for each one's age.",
            "Click *Space* (right of the search box) for one row per character: bag and bank slots used, *Free* slots, and which bags are in the bank with their size. Hover a row for every bag. *Items* goes back to the item list.",
        },
        tips = {
            "*AH value* needs Auctionator and a scan. Soulbound items count too, even though they can't be sold.",
            "Shift-click a row to link the item in an open chat box.",
            "Your other account or PC shares its banks too once both run this version.",
            "*Space* fills in once you've logged in (bags) and opened the bank (bank) on each character with this version.",
            "Quivers, ammo pouches and soul bags aren't counted in *Free*; the row's tooltip shows them.",
            "Not counted: mail, keyring and what you're wearing. Items with random bonuses (\"of the Monkey\") count as one.",
        },
        commands = {
            { "/poogey bank [search]", "open the Bank view, optionally searching" },
        },
    },
    {
        id = "recipes", title = "Recipe checklist", tab = "recipes",
        summary = "Which Enchanting recipes you have, which you're missing, and where to get the missing ones.",
        steps = {
            "Open your Enchanting window once on each enchanter, so the addon reads what they know and their skill.",
            "Open the *Characters* tab and click *Recipes* at the top right (or type `/poogey book`).",
            "*Missing* (top right) lists what you don't have yet, lowest skill first. *Have* lists what you know, *All* both.",
            "Each row: the recipe, the *Skill* it needs, and *Where to get it*: trainer, vendor, reputation, drop or quest, with who and where when known. Hover a row for more.",
            "Green = you have it. Grey with an orange skill = your skill is too low for it yet.",
            "Type in *Search* to find a recipe or a place: \"bracer\", \"wand\", \"Stratholme\", \"Timbermaw\".",
            "The *at a trainer now* tile counts missing trainer recipes your skill is already high enough for.",
            "Got more than one enchanter? Their name buttons sit right of the search box.",
        },
        tips = {
            "Right-click a recipe to hide it (say it doesn't exist on your server, or you don't want it). *Hidden* shows them; right-click there to bring one back.",
            "Sources come from Wowhead's WoW Forever database (Dec 2026). Drops name the main mobs; a few say *Not known yet*.",
            "Only characters played on this PC and account show here; your other account's enchanters don't sync yet.",
            "Dropped Enchanting? `/poogey adforget` clears this character's recipes; reopen Enchanting to read them again.",
        },
        commands = {
            { "/poogey book [search]", "open the Recipes view, optionally searching" },
        },
    },
    {
        id = "accounts", title = "Two accounts",
        summary = "Link your two WoW accounts so each sees all your characters, and copy keybinds across.",
        steps = {
            "Log in on both accounts on the same realm and faction (no group needed).",
            "On one, type `/poogey link <character on the other account>`, then accept the popup on the other.",
            "From then on they find each other about 10 seconds after login and stay in sync. The first sync can take a minute.",
            "Characters, banks and bags, Demand and Sales history, and your regulars, are all shared.",
            "*Two PCs:* each PC keeps its own copy, so link once on the new PC too (`/poogey link` from it while your other account is online). The other account then passes on every character it knows, including alts you've never logged in to on this PC. PCs never in game at the same time? See *PC sync* for Demand and Sales.",
            "*Keybinds:* on the account whose keys you like, type `/poogey kb send`, then accept the popup on the other one.",
        },
        tips = {
            "Update both accounts to the same Poogey Tools version: characters sync across versions, but Sales, customers, keybind copying and passing alts between PCs need both updated.",
            "The character you're logged in to is never overwritten. An alt you've played on both PCs takes the stats from whichever PC played it last.",
            "Keybinds only copy when you type the command. `/poogey kb undo` puts the old keys back.",
        },
        commands = {
            { "/poogey link [character]", "link accounts (no name: show links)" },
            { "/poogey sync", "look for the other account now" },
            { "/poogey unlink", "stop syncing (synced characters stay)" },
            { "/poogey kb send", "copy your keybinds to the other account" },
            { "/poogey kb accept", "accept a copy" },
            { "/poogey kb undo", "put back your keys from before" },
        },
    },
    {
        id = "pcsync", title = "PC sync",
        summary = "Demand and Sales history passed between your PCs, even when they're never in game at the same time.",
        steps = {
            "On each PC, open the PoogeyTools addon folder, double-click *Set-Up-PC-Sync.bat* and pick *1*. It syncs every 5 minutes in the background, through a folder in your OneDrive.",
            "The first time, fully quit and restart WoW. After that a `/reload` is enough.",
            "Quit WoW, then leave that PC on for 5 minutes so its data gets sent (or run the .bat and pick *2* to send it now).",
            "On the other PC, log in or `/reload`. Chat says *PC sync: got ...* when new data came in. Its characters show with *(other)* on the Sales tab.",
        },
        tips = {
            "Needs the addon folder kept up to date with *Update-PoogeyTools.bat* (a git checkout): a zip or WowUp install doesn't have the .bat.",
            "Only Demand and Sales come across. Characters, banks and regulars still need the in-game link (*Two accounts*).",
            "It only reads your saved data, it never changes it.",
            "Not using OneDrive? In the .bat pick *3* and type a folder both PCs can reach. Pick *4* to turn it off.",
            "Copied the whole WTF folder to set up the second PC? Then both PCs look the same and PC sync can't tell them apart: `/poogey pcsync` says so.",
        },
        commands = {
            { "/poogey pcsync", "what came from your other PCs, and any problem" },
            { "/poogey pcsync forget", "hide the other PCs' Demand and Sales" },
        },
        button = { "Show status", "pcsync" },
    },
    {
        id = "update", title = "Updating",
        summary = "Poogey Tools tells you when a newer version is out, and one double-click updates it.",
        steps = {
            "When your other account (or another Poogey Tools user in your guild or group) runs a newer version, you get one line in chat and a gold *Update!* note in the top-left corner of this window.",
            "To update (the game can stay open), open the PoogeyTools addon folder (`_forever_\\Interface\\AddOns\\PoogeyTools`) and double-click *Update-PoogeyTools.bat*. It downloads the newest code and says what changed.",
            "Then type `/reload` in game. If the updater says *restart WoW*, quit the game fully and start it again instead (new files are only read at start-up).",
            "`/poogey update` shows your version and the newest one seen, and checks again.",
            "Easier: double-click *Set-Up-Auto-Update.bat* in the same folder once on each PC and pick 1. The PC then updates itself every 15 minutes, and a *Play WoW* desktop shortcut updates before opening Battle.net. New code loads at your next `/reload` or login.",
        },
        tips = {
            "Auto-update waits with an update that adds new files while WoW is open, and puts it in once you close the game. It writes what it did to *AutoUpdate.log* in the addon folder.",
            "The updater needs the folder to be a git checkout (your PCs are) and Git for Windows installed. If either is missing it opens the download page instead.",
            "It never overwrites changes you made by hand: if it can't update cleanly it stops and says so.",
            "From your other account any newer build counts, even unreleased test code. From other players only a higher version number counts.",
            "Your other account has to be on a version with this feature before it can tell you about the next one, so update it by hand once.",
            "Turn the notice off in `/poogey config` (\"Tell me when a newer Poogey Tools is out\").",
        },
        commands = {
            { "/poogey update", "show your version, the newest seen, and how to update" },
            { "/poogey version", "show your version and build" },
        },
    },
    {
        id = "bugs", title = "Reporting bugs",
        summary = "Something broke? Copy the Poogey Tools error text and paste it to Poogey.",
        button = { "Show Lua errors", "errors" },
        steps = {
            "When Poogey Tools hits a Lua error you get a red line in chat. Type `/poogey errors` (or click the button below) to open the error list.",
            "Trades list missing items? Right after a trade, type `/poogey tradelog`: it shows what it saw in the trade window and where it saved it. Send that along.",
            "Click *Select all*, press Ctrl+C, then paste it (Ctrl+V) into your message. It has the error, where it happened, your version and build.",
            "It only lists Poogey Tools errors, newest first, with how many times each happened (x3 = three times).",
        },
        tips = {
            "With BugSack installed the list comes from BugSack, and *Earlier sessions* also shows errors from before your last /reload. Without it, Poogey Tools catches them itself until you /reload.",
            "*Locals* (BugSack only) adds the values the code was working with. Handy for fixing, but it can hold player names and whispers.",
            "*Clear* hides the errors listed now so the next report only has new ones. It never deletes anything from BugSack.",
            "`/poogey debug` prints other details that help with a bug report.",
        },
        commands = {
            { "/poogey errors", "open the error list" },
            { "/poogey debug", "print diagnostic info in chat" },
        },
    },
    {
        id = "commands", title = "Commands & keys",
        summary = "Every command and key binding in one place. Commands also work with /pt.",
        keys = true,       -- adds the key bindings, with the keys you've set
        allCommands = true, -- adds every registered command (so it can't go stale)
    },
}

-- Key bindings shown in "Commands & keys": { binding command, description }.
local BINDINGS = {
    { "POOGEYTOOLS_POSTAD", "Post trade ad" },
    { "POOGEYTOOLS_POSTAD_NOW", "Post trade ad now (skips the timer)" },
    { "POOGEYTOOLS_BRB", "BRB / back (quick break)" },
    { "POOGEYTOOLS_CHATSMIN", "Minimize / restore Conversations" },
    { "CLICK PoogeyToolsStarButton:LeftButton", "Put the star marker on yourself" },
    { "CLICK PoogeyToolsDisenchantButton:LeftButton", "Disenchant next item" },
}

local TAB_NAMES = { gold = "Characters", rep = "Characters", cd = "Characters", bank = "Characters", trade = "Trade", demand = "Sales",
    sales = "Sales", group = "Group" }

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
    for i, s in ipairs(SECTIONS) do
        if s.id == id then return s, i end
    end
    return SECTIONS[1], 1
end

-- The blocks one section draws, top to bottom:
-- { text, kind } with kind "title", "summary", "head", "bullet" or "cmd".
local function Blocks(s)
    local out = {}
    local function add(text, kind) out[#out + 1] = { text, kind } end
    add(s.title, "title")
    if s.summary then add(Markup(s.summary), "summary") end
    if type(s.steps) == "table" and #s.steps > 0 then
        add("How to use", "head")
        for _, line in ipairs(s.steps) do add(Markup(line), "bullet") end
    end
    if type(s.tips) == "table" and #s.tips > 0 then
        add("Good to know", "head")
        for _, line in ipairs(s.tips) do add(Markup(line), "bullet") end
    end
    if s.keys then
        add("Key bindings", "head")
        add("Set them in Esc > Key Bindings > AddOns > Poogey Tools.", "bullet")
        for _, b in ipairs(BINDINGS) do add(BindingLine(b), "bullet") end
    end
    if type(s.commands) == "table" and #s.commands > 0 then
        add("Commands", "head")
        for _, c in ipairs(s.commands) do
            add(BLUE .. tostring(c[1]) .. "|r  " .. GREY .. "-|r  " .. tostring(c[2] or ""), "cmd")
        end
    end
    if s.allCommands and ns.CommandList then
        add("All commands", "head")
        for _, c in ipairs(ns.CommandList()) do
            -- Escape "|" so help like "[pause|reset]" isn't read as a colour code.
            local help = (tostring(c.help or ""):gsub("|", "||"))
            add(BLUE .. "/poogey " .. tostring(c.name) .. "|r  " .. GREY .. "-|r  " .. help, "cmd")
        end
    end
    return out
end

---------------------------------------------------------------------------
-- Panel
---------------------------------------------------------------------------
local NAV_W, NAV_H, NAV_STEP = 132, 20, 22
local panel, navScroll, navChild, navMore, detail, body, openBtn
local navButtons = {}
local pool = {}        -- reusable font strings for the detail pane
local dashes = {}      -- the "-" in front of bullet lines
local drawnSig

local FONTS = {
    title = "GameFontNormalLarge",
    summary = "GameFontHighlight",
    head = "GameFontNormal",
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
    if detail then detail:SetVerticalScroll(0) end
    drawnSig = nil
    ns.RefreshGuidePanel()
end

local function OpenTab(key)
    if key == "trade" then
        if ns.ShowTrade then ns.ShowTrade() end
    elseif ns.ShowTab then
        ns.ShowTab(key)
    end
end

local function Layout(s, width)
    local blocks = Blocks(s)
    local y, n, nd = 0, 0, 0
    local prevKind
    for _, b in ipairs(blocks) do
        local text, kind = b[1], b[2]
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
    local sig = s.id .. "|" .. width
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

ns.AddCommand("guide", "[topic] open the Guide tab: how every feature works", function(arg)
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
        drawnSig = nil
        if detail then detail:SetVerticalScroll(0) end
    end
    if ns.ShowTab then ns.ShowTab("guide") end
end)
