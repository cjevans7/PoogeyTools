# Poogey Tools

Poogey's toolbox for WoW Forever: gold across your alts, reputation, craft
cooldowns (Mooncloth, alchemy transmutes, the Salt Shaker), a work mode for
selling enchants in trade chat (Board, Requests, ad, enchant popup, repeat
customers), weekly buyer demand, a sales log of when you worked and what you
made, and syncing between two accounts. Formerly called AltLedger.

An addon can only read the character you're logged in on, so each alt's data
is saved when you play it. Log in each character once after installing.

## Install (any PC)

1. Close WoW.
2. Download the latest `PoogeyTools-<version>.zip` from
   https://github.com/cjevans7/PoogeyTools/releases and unzip it into
   `World of Warcraft\_forever_\Interface\AddOns\` so you end up with
   `AddOns\PoogeyTools\PoogeyTools.toc` (not `AddOns\PoogeyTools\PoogeyTools\...`).
3. **If that PC had the old AltLedger addon**, run the migration once so you
   keep its characters and account link, and so the old addon is removed:
   `powershell -ExecutionPolicy Bypass -File "<AddOns>\PoogeyTools\migrate-from-altledger.ps1"`
4. Start WoW, check **Poogey Tools** is ticked in the AddOns list, and type `/poogey`.

Saved data is per PC: a fresh install starts empty and fills in as you log
characters in, or straight away from your other account once linked.

## Using it

- **Window:** `/poogey` (or `/pt`; the old `/alts` still works).
  Six tabs: **Characters** (Gold, Rep, Cooldowns, Bank, Recipes and Leveling),
  **Sales** (Sales and Demand), **Consumables**, **Raid Builder**, **Guide** and **Settings**.
  Selling enchants happens in its own window,
  **Conversations** (`/poogey in`). A tab that holds
  several views has a row of buttons at the right end of the tab row to
  switch between them, and remembers which one you used last.
  A coloured line marks the current tab. Its views sit to the right of the
  divider. Hover a tab or tile for details. In a long choice list, scroll
  or use **Prev** and **Next**. Click outside to close the list. Drag the title to move,
  the bottom-right corner to resize (both remembered); Escape closes it.
- **Guide tab:** a short walk-through in nine topics: pick a topic on the
  left for what it's for and at most six steps. **More details** under the
  steps unfolds the shortcuts, limits and less common bits. "Help &
  commands" lists the everyday commands and your key bindings; More details
  there lists every command. `/poogey guide <topic>` (e.g.
  `/poogey guide selling`) opens it on a topic; the old topic names still
  work.
- **Characters tab:** the **Gold** / **Rep** / **Cooldowns** / **Bank** / **Recipes** / **Leveling** buttons at
  the top right (in the tab row) switch between its six views, and the window remembers
  which you used last.
- **Gold view:** tiles at the top show your **total gold**, how much it went
  up or down **today** (since midnight) and over the last **7 days**, and
  how many **characters** you have. Below, one row per character on both
  accounts, richest first: full name (first and last name), level, gold,
  Today, 7 days and when you last played it. The faint gold bar behind a
  row is its share of your total; hover a row for details (which account,
  share in %, the exact time you last played it). Gains are green, losses
  red. A **Total** row pinned under the list adds up every character on
  both accounts (the same total as the tile, but to the copper), plus
  Today and 7 days. The 7-day tile and column only appear once the addon has a week of
  history. Characters from a linked account or your other PC only update
  when a sync comes in.
- **Leveling view** (Characters tab, **Leveling** button): the cheapest
  recipes to craft to take a profession from your skill now to 300, for the
  character you're playing. Do a full Auctionator scan first, then pick the
  profession at the top left (the ones you have come first).
  - **Craft** (left) is the route: from which skill to which, the recipe,
    about how many crafts, and what it costs. The step you're on is
    highlighted, and steps you've passed drop off. A tag shows a recipe you
    don't know yet: **Trainer**, **AH** (buy the recipe at the auction
    house) or **Vendor**. **Rod** means you're missing the Enchanting rod it
    needs. Gold lines say when to train the next rank. Hover a step for its
    mats, chance of a point and where to learn it.
  - Can't get a recipe? The **X** at the end of its line skips it and works
    out the rest of the route without it; the steps before it stay. Only
    recipes you don't know yet have one. Skipped ones are remembered per
    character, also for **New route**. The **Skipped** line at the end of
    the list brings them back, and a recipe you learn after all counts
    again by itself.
  - **Get** (right) is what you need for **Next step** or the **Whole
    route**: what to craft first (bolts, bars, when that's cheaper than
    buying them), what to buy and what you have in bags and bank.
    **Auctionator list** puts what's left to buy in an Auctionator shopping
    list called "Poogey Tools"; at the auction house Auctionator starts
    searching for it right away.
  - The route never changes by itself, so mats you bought stay useful. When
    today's prices make another one clearly cheaper, it says so: press
    **New route** to switch.
- **Recipes view** (Characters tab, **Recipes** button): an Enchanting
  recipe checklist. Open your Enchanting window once on each enchanter and
  the addon reads what they know (rods, oils and wands too) and their skill.
  **Missing** / **Have** / **All** / **Hidden** (top right) pick what's listed,
  lowest skill first: the recipe, the skill it needs, and where to get it
  (trainer, vendor, reputation, drop, quest, world event), with the vendor or mob and
  the zone or dungeon. A blue **AH** in front means the formula can be traded,
  so it can be on the auction house (with Auctionator: its price from your
  last scan); an orange **BoP** means it binds when picked up. The tags come
  from the game itself: the addon learns each formula the first time the
  game loads it (browsing Formula at the auction house, an Auctionator scan,
  a vendor, a link), so a recipe with neither tag just hasn't been seen yet. Hover a row for the details. Green = you have it; grey with an
  orange skill = your skill is too low yet. **Search** matches recipe names
  and sources ("bracer", "Stratholme"; "ah" or "tradeable" for the ones you
  can buy, "bop" for the ones you can't). Tiles: have, missing, and missing
  trainer recipes your skill already allows. Click the name beside Search to choose
  from this character and all your saved enchanters. Your choice lasts until
  you log out or reload.
  Shift-click a recipe to put its name in the chat box you're typing in.
  Right-click a recipe to hide it
  (one that doesn't exist on your server, or you don't want); **Hidden** lists
  them, right-click there to bring one back. `/poogey book [search]` opens it
  (without a search word it clears the search).
- **Bank view** (Characters tab, **Bank** button): what's in every character's bank and bags, on both
  accounts, in one list. Bags are saved by themselves; a bank is saved
  when you open it, so open the bank once on each character. One row per
  item, most first: Bank, Bags, AH value (from your last Auctionator scan,
  when it's installed) and who has it; hover a row for each character's
  count and when that bank was last seen. **Search** finds items by name;
  typing the start of a character's name (3+ letters) lists only what that
  character has. **All** / **Bank** / **Bags** (top right) pick what's
  counted. Tiles: how many items, their AH value, and how many banks are
  saved (hover for each one's age). Shift-click a row to link the item in
  an open chat box. `/poogey bank [search]` opens it.
  **Space** (right of the search box) switches to one row per character:
  bag and bank slots used, free slots, and which bags are in the bank with
  their size (then empty and not-yet-bought bank bag slots). Hover a row
  for every bag. Quivers, ammo pouches and soul bags are listed in the
  tooltip but not counted as free slots. **Items** goes back to the list.
- **Consumables tab** (`/poogey consumables`): what the guides say a Priest
  should bring, how many you have, and when to buy. **Shadow** / **Healing**
  (top right) pick the list; the name button picks which Priest's bags and
  bank are counted (the bank as it was when you last opened it). For each
  item: what it does, Bags, Bank, **Price now** (the cheapest in your last
  Auctionator scan), **Usual** (the middle of the lowest prices on your
  earlier scan days; Auctionator keeps 21 days) and **Buy?**. A green
  **Buy now** means at least 15% under usual; **Pricey** means at least 15%
  over. Hover a row for the lowest and highest price, how many are for sale
  and what your other characters have.
  - **Crit elixirs** (Owl, Sages, Whale, Mongoose, Grizzly) all give the same
    +2% crit, spells and heals too, and only one counts at a time. They're
    listed cheapest first and only the cheapest can say Buy now. Foods with
    the same buff work the same way.
  - When something is cheap, the tab turns green, and a scan prints one chat
    line only you see (each item once until you log out or reload). Turn both off in
    **Settings** > Alerts and sounds.
- **Raid mode** (`/poogey raidmode`, or the button on the Consumables tab): two
  icons you switch on for raids and off again: **Potion** and **Rune**.
  - A bright icon means ready, with how many you have in the corner. On
    cooldown it's dark with the time left. Dark with a red 0 means you have
    none in your bags. **After fight** means the cooldown
    only starts once you leave combat; `?` means the game isn't saying.
  - Under the icons, a line shows only for a flask, elixir, food or weapon
    oil that's **Missing** or has under 10 minutes left (yellow under 5).
    Nothing there means you're set. It follows the list picked on the
    Consumables tab.
    Any flask, crit elixir, food or weapon oil counts, not only the listed one.
  - Hover either icon to see every buff with its time left. Clicks go
    straight through the lines.
  - Drag the icons anywhere; they stay there and don't move when lines come
    and go. Low on the screen the lines go above them. Shift-right-click
    an icon to turn raid mode off. It's remembered per character, so it comes back after
    a /reload until you turn it off. Classes without a list yet only get the
    two icons and the boss panel.
  - **On a boss** a panel appears by the icons: the fight clock, the boss's
    health, **Group DPS**, your place in the damage list (healing if you
    picked the Healing list) and deaths. The bar under Group DPS is full when
    the group keeps up with your best kill of that boss; there's no bar until
    you have one.
  - **After the pull** it shows for 5 minutes how it went against your best
    kill: time, group DPS and your own DPS or HPS (green is better, red is
    worse), plus the lockout after a kill. Your best kill is the one with the
    highest group DPS; your own best can come from another kill. Bests are
    kept per character, start with the first kill while raid mode is on, and
    a wipe never counts. For a boss without one yet, your **Raid logs** are
    used.
  - Hover either icon for the raids this character is saved to.
  - **Group window:** how everyone is doing. It opens by itself on a boss,
    and a click on either icon or **Group** on the Consumables tab opens and
    closes it.
    - **During the fight:** everyone in order, by **Damage** or **Healing**,
      and **Deaths**.
    - **When combat ends:** everyone's DPS or HPS and how it compares with
      **their usual** on that boss (green is 10% or more above, red 10% or
      more below), damage taken, interrupts (Kicks) and dispels. On top: the
      first death, and after a kill who was 15% or more under their usual.
      Hover a player for the details. **Deaths** lists who died, when and to
      what; hover one for the last hits before it.
    - Their usual is the average of that player's earlier kills of the boss,
      not counting ones they died in. It uses pulls this window saw, or your
      **Raid logs** for players it hasn't seen kill that boss yet. Wipes
      aren't compared, and someone who died shows in grey.
    - **<** and **>** go through tonight's pulls, also after a /reload. Drag
      it to move it, drag the corner for the size (narrow hides the last
      three columns, hover still has them), and scroll if the list is long.
      It goes away 5 minutes after the pull unless you clicked something in
      it. Its X closes it until the next pull. To never have it open by
      itself, untick it under **Settings** > Windows.
- **Raid logs** (Consumables tab, **Raid logs** button): look through your
  raids in game, much like on Warcraft Logs. Two pages, top left:
  - **Raids:** every pull by night, wipes too. Pick one on the left, then
    **Damage**, **Healing**, **Damage taken** or **Deaths**. Everyone is
    listed with amount, per second, share and percentile. Click a player for
    their abilities (hits, crits or overhealing), or what hit them. Click a
    death for the last ten seconds before it, with the health left after each
    hit. **Back** returns to everyone; **<** and **>** go to the pull before
    and after.
  - **Bosses:** a row per boss with kills, last kill, the time and group DPS
    of your best kill, your own best and your percentile. Hover one for
    everyone's numbers in the newest kill, click it to open that pull.
  - **To fill it:** after a raid, double-click `Get-Raid-Logs.bat` in the
    `PoogeyTools` addon folder, then `/reload`. It runs only when you start
    it. It reads the logs the game saved on this PC, so type `/combatlog`
    before the raid (or let the Archon app turn it on).
  - **Percentiles (optional)** need your own free Warcraft Logs key and logs
    uploaded as public. In that window type `K`, press Enter and follow the
    steps: make a client at <https://www.warcraftlogs.com/api/clients/>, copy
    its ID and secret into the window, and opt in to the new API rate limits
    at <https://forever.warcraftlogs.com/profile>. A kill gets its percentile
    once Warcraft Logs has ranked it, so run it again later if some are missing.
  - The key is stored encrypted for your Windows user, outside the addon
    folder. It's never in the addon, its saved data, PC sync or GitHub. Never
    paste it into a chat. `K` also lets you change or remove it.
- **Cooldowns:** open each crafter's profession window once so the addon can
  see their recipes. After that, crafting updates the timer immediately.
  Tiles on the Cooldowns view (Characters tab) show how many are **ready now**, when the **next** one is
  ready, and how many **crafters** have one.
  Below them, **Raid lockouts** lists what every character on this account is
  saved to: bosses killed and when it resets. Log in each one once to fill it in.
- **Rep view** (Characters tab, **Rep** button): tracks the main rep grinds out of the box: Argent Dawn,
  Timbermaw Hold, Cenarion Circle, Thorium Brotherhood, Zandalar Tribe,
  Brood of Nozdormu, Hydraxian Waterlords, Shen'dralar, Wintersaber Trainers,
  and the battleground factions. A faction only shows once at least one of
  your characters has met it. Add others with **Watched factions** in Settings > Characters (part of
  the name is enough), and take any out there.
  Tick **All factions** at the top right (or in settings) to instead list
  every faction any character has met, grouped like the reputation screen.
  Tiles on the tab count your characters, the factions shown and how many
  character/faction pairs are Exalted.
- **Alerts:** a chat summary of ready cooldowns at login, plus an on-screen
  alert when one finishes while you play.
- **Cooldowns ready box:** while any cooldown on any of your characters
  (linked account included) is ready, a small box at the top of the screen
  lists them, one line per cooldown and character. Click it to open the
  Cooldowns view, drag it to move it (`/poogey cdbox reset` puts it back).
  Its X hides it until another cooldown becomes ready or you log in again;
  using a cooldown removes its line by itself. Right-click a line to stop
  showing a cooldown you don't do any more (`/poogey cdbox unhide` undoes
  that). It hides during combat. The Characters tab name and its Cooldowns button turn green while
  anything is ready. Turn the box off on the Settings tab.
- **Selling enchants (working trade):** type `/poogey in` (or press
  **Clock in** in Conversations) when you sit down to sell enchants. It
  clocks you in and opens the **Conversations** window (see below), your
  trade window; `/poogey out` clocks out and closes it. Clocking out any
  way closes Conversations (`/poogey chats` brings it back).
  Until you clock out:
  - **Gold per hour** runs for the character you're playing: time, net and
    gold per hour in the Conversations title bar, plus a small floating
    window (which steps aside while Conversations is on screen). Every money
    change counts (tips, mats bought, repairs), so take a **Break** for errands. It
    survives `/reload` and relogs without counting offline time.
  - **Break** is one button (in Conversations and on the floating window)
    for stepping away:
    - **Click = short break**, for a bio break or snack run. In a group it
      posts your short-break message to party (or raid) chat; it goes /afk
      with your auto-reply, so the game itself answers anyone who whispers
      you; and if you're clocked in it pauses work.
    - **Shift-click = long break** (clocked in only), for errands or a
      dungeon with friends. It pauses work and sets /dnd with your
      long-break auto-reply ("On lunch break from enchanting, back around
      3:45 server time..."). Nothing is posted to your group.
    - Either way the button then says **Back**: press it when you return.
      One press clears /afk or /dnd, posts your back message (after a short
      break) and goes back to work.
    - While work is paused the gold count stops, and so do auto-decline and
      auto-invite (below): group invites get the game's normal popup and
      "inv" whispers aren't auto-invited. The Board and your list keep
      filling. Chat says what paused or came back.
    - The messages, auto-replies, minutes and the /afk switch are on the
      Settings tab under **Breaks** (blank message = nothing posted).
      `{time}` in a message becomes the server time you'll be back. Nothing
      is ever posted by itself, only from the button, `/poogey break`
      (`/poogey break long`) or its key binding.
  - **Conversations is the trade window.** Requests, Board posts, statuses,
    buttons and the right-click menu described here all live there.
    `/poogey trade` opens it too. There is no Trade tab: the settings are on
    the **Settings** tab (the **Settings** button in Conversations opens it).
  - **Compact** hides the right side (Recipes, Trades and Group), leaving
    two quick-reply Board posts under the list. **See all** still opens the full list.
    **Full** restores the right side with the whole posts. Each layout remembers
    its size. **Pick recipes to send...** and `/poogey recipe` bring back Full.
  - The top bar has one short status: **Auto on** (or just Auto-invite or
    Auto-decline), **On break**, **Off the clock**, or a warning if the game
    blocked auto-invites. **Crew text on** shows while recruiting whispers are
    being shared (in Compact it takes the place of **Off the clock**). Hover
    it for all of it, whisper history included.
  - Under that, **AH prices: 3h old** says how long ago your last full
    Auctionator scan was, in Full and Compact. It turns orange when it's time to
    scan again: prices more than 3 days old aren't sent to buyers. Hover it for the day and time.
  - Next to **Break** are four icons with a number: how many **Frayed
    Abomination Stitching**, **Stratholme Holy Water**, **Blood of Heroes** and
    **Skin of Shadow** this character has left in its bags. They bind when
    picked up, so nobody can trade you more. Red 0 means you're out, 99+ means a hundred or more.
    Hover one for the exact number and how many were in your bank the last
    time you opened it.
  - **Board** (top right of Conversations) lists posts from any chat channel you're in (Trade,
    LFG, World...) and /say or /yell that contain your watch words, one line
    per player, newest first. Hover for the full message. Posts are forgotten
    after 15 minutes. While you're clocked in, anyone
    who joins a party you lead also gets a Board row ("joined your group"),
    unless they're already on the Board or Requests or are one of your own
    characters; it stays while they're in the group and goes when they
    leave.
  - **Requests** (in the Conversations list) lists everyone who whispers you, and anyone you
    whisper from the Board, with the conversation in the tooltip.
    **Whispering someone who's on the Board** (Ask, Got you, or just typing
    a /w to them) takes their post off the Board and moves them to Requests,
    with their post as the first line of the conversation (when you're not
    working the post just goes away). If they keep reposting within 15
    minutes of your last whisper to them, the reposts stay on Requests
    instead of coming back to the Board. A new post
    from someone you already finished reopens them once you whisper them. They go new → replied
    → done; a finished trade with them marks them done, and **Thanks**
    finishes them and whispers your thank-you ("Thanks king and GL!" by
    default; change or blank it on the Settings tab). The thank-you goes out once per
    person. **Reopen** (right-click menu) puts a finished request back, silently. Someone already done who
    whispers again stays done: the message is just added to the conversation.
  - **Conversations** (clocking in, `/poogey chats` or `/poogey trade`,
    or a click on a name in chat):
    a chat-app style window. On the left, everyone you've whispered with
    lately plus anyone open on Requests, newest first, tinted by their
    status (New, Mats in, In trade...) with their last line. Someone with new
    messages glows red with "N NEW" by their name (so does anyone who invites
    you or asks to join while you work; anyone you invite moves up with a blue
    "Invited" tag), and the All, Waiting and Party
    tabs show red unread counts; **Party** (your party/raid chat) sits on top while you're
    in a group. Filters: **All**, **Waiting** (their last line is theirs),
    **Board** (the trade-chat posts the Board caught, newest first: click one
    to start a chat, Alt-click to remove it), **Party** and **Archive**
    (everyone you finished with: Thanks, Alt-click, taken off Requests,
    or a week quiet; kept with their trades, up to 2000 people, and after 30 days with
    their last 5 chat lines. A **search box** on top finds people by name,
    something they said, an item or enchant you traded, or a recipe you
    sent. **Restore** brings
    someone back, and so does a new whisper or trade from them; Alt-click
    someone already archived twice to forget them for good, chat and trades
    list; a "ty" back after your
    thanks doesn't bring them back). Across the top:
    **Clock in**/**Clock out**, **Break**, your bind-on-pickup
    crafting materials (above), and on the right
    **Compact** or **Full**, and **Settings**. Clocking in opens this window and clocking
    out closes it, so it is your main trade window. The **Group** tab
    (bottom right) lists your party with their status and a
    **Trade** button each. The middle shows the conversation with times
    and their Board post in grey. Four big buttons over it are the steps of
    a sale: **Got you**, **Trade**, **Shout** and **Thanks**. The one that
    usually comes next is lit gold; none of them ever move. Over the reply
    box are your other whispers: **Ask**, **Crusader price**, **Mats + tip**
    and **Tip reminder**.
    **Trade** works on anyone standing near you, in your group or not: for
    someone outside it, your click also targets them, once their
    full name is known (otherwise target them first). Not in combat.
    **Shout** says where it goes: party or raid.
    **Thanks** finishes a customer. Hover for details. Type a reply and press Enter. /commands
    work in it too (`/pt ty`, `/p hi`, `/w Name hi`, `/invite`, `/reload`, emotes),
    except ones the game blocks for addons (casting, targeting, using items).
    In Full view, check **To** on the **Recipes** tab on the right.
    Selecting a conversation sets the recipient. **Party** sends to your group
    (or **Your party** in its To: list; raid chat in a raid). The **Board** is always shown at the top right: the newest
    posts, up to two lines of each (as many as fit), with their own **Got you** and **Ask** button (someone who
    joined your group gets **Trade** instead of Ask; Ctrl-click or
    right-click a post to invite them). A
    **Trades** tab under the Board lists your trades with whoever you
    picked, one card per job, newest first: trades less than 10 minutes
    apart (mats, the enchant, the tip) count as one. A card shows when it
    was and the gold (**+5g** you got, **-1g** you paid), each enchant with
    the item it went on, then what **They gave**, each mat once with its
    icon. The word beside **They gave** is the short answer: **all used**,
    **3 left over** (theirs: not used by your enchants, not handed back) or
    **nothing left over** (you gave the spares back). A mat only gets a note
    of its own when it matters: **2 left over**, **1 of yours** (the
    enchant needed more than they gave) or **2 given back**. Mats that were
    all yours are under **Your mats** (or theirs from more than 10 minutes
    earlier: that's another card), other things you handed over under
    **You gave**, and recipes you sent are a small grey note. Hover any item
    for its tooltip and the numbers. What was used comes from the recipes
    you cast (only once your Enchanting window has been opened on this PC,
    so the addon knows them); when an enchant didn't record its mats it says
    it can't tell what's left. With several paid jobs the gold **in all** is
    at the top. Scroll with the mouse wheel. Kept per character (the
    last 24 trades each; past a year, the last 5).
    It shows that exact person only: two customers who share a first name stay apart.
    While you're clocked in, Escape minimizes the window to its small bar
    instead of closing it (the X closes it).
    Click a post to chat, right-click for the menu, Alt-click
    to remove; it holds still while your mouse is on it, **See all** opens
    the Board filter. Right-click a name, in the list or in the chat, for
    the same right-click menu as everywhere else (Invite, Send recipes, Thanks...).
    Your whispers are saved per character (50 lines with up to 30 people;
    after a quiet week they move to the Archive). **Keep whisper history**
    under Settings > Conversations stops recording across the account when
    unticked. Confirming also erases this character's saved Conversations and
    Archive. Other characters keep their past chats. Trade requests can still
    store recent messages. Raid crew sharing has separate switches.
    Ctrl-click (invite), Shift-click (whisper your Enchanting link) and
    Alt-click (remove: takes them off Requests and the Board and moves the
    conversation to the Archive) work on every name: the list, Board posts, Your group and
    names in the chat (on a Board post, Alt-click takes off just the post).
    Shift-click a link in the chat while typing to put it in your reply.
  - **Status pill:** every Requests row has a coloured status, and the
    list is sorted by it, what needs you first:
    **In trade** (blue: the trade window is open with them now),
    **New** (green: they whispered, you haven't answered),
    **Mats in** (orange: they traded you mats but their enchant isn't on
    yet, so trade again and put it on), **Paid** (gold: they sent gold,
    no enchant yet), **1 left** (gold: part of what they asked for is done),
    **Replied** (grey-white: you've answered, no trade yet),
    **Done** (grey: finished without an enchant) and **Enchanted** (green
    with a tick: their enchant is done; their name turns green too).
    Hover the row for what the status means and what their last trade had
    in it ("3 stacks of items, 2g"). Any completed trade counts, even with
    someone not on Requests yet (they're added: with mats, as Mats in).
    The row starts with what you gave them ("Gave: Crusader"), the
    conversation gets a "(trade completed: gave Crusader, got 2 stacks)"
    line.
    A trade with no enchant no longer marks someone done (older builds
    did), and people marked done in older builds without an enchant
    recorded now show as Done rather than traded.
  - **Several enchants for one buyer:** only one enchant fits in a trade,
    so someone who asked for enchants on more than one item (say Crusader
    and Boots Stamina) stays open after the first trade instead of being
    marked done. Their status shows how many are **left** ("1
    left"), the enchant already done is ticked and greyed in their tags,
    and the tooltip lists what's still to do. Once the last one goes on,
    they're marked traded as usual. Asking for alternatives for the same
    item ("crusader or fiery") counts as one job. The enchant popup and mats
    panel mark what you already gave them with **(done)**.
  - **Right-click** any name (the list, a Board post, Your group, the
    chat) for what the buttons around the chat don't cover: Trade, Invite,
    Send recipes (right away), Pick recipes to send... (the Recipe sender),
    Enchanting link, Thanks, Reopen (a finished request), Block
    (Board posts), Remove, and Remove from group when you lead. Only what
    applies to that person is listed; hover an item to see exactly what it
    does. Escape or a click anywhere else closes the menu.
  - **Thanks** (button above the chat in Conversations, the right-click
    menu, `/poogey thanks` or its key binding under Esc > Key Bindings >
    AddOns > Poogey Tools) finishes someone in one go: whispers your
    thank-you (only if they haven't had one), marks them done, takes them
    off Requests and moves them to the **Archive**. The key works on whoever
    is picked in Conversations, so you don't have to aim mid-trade; it
    only ever whispers on your key press. Thanks also
    covers people a finished trade already marked done. To finish someone
    without a message, Alt-click their name in the list.
  - **Party shout-out:** right after each trade where you put an enchant on
    someone in your group, party chat (raid in a raid) gets
    "Poogey gave Crusader to Bob!". It only follows a trade you accepted,
    once per trade. **Shout** (button above the chat, or "Party shout-out" in
    the right-click menu) posts it again with every enchant the trade list
    saw you put on their items in the last 3 hours. Change the line ({me},
    {enchant}, {name}; blank = never posted) or switch off the automatic one
    under Settings > Your messages.
  - **Tidy up:** someone marked done who already got a thank-you and has
    been quiet for 10 minutes moves to the Archive by itself. Nothing is
    sent. A new whisper brings them back.
  - Once you take someone off Requests (Thanks or Alt-click), a
    whisper back that's only a thank-you or goodbye ("ty", "thanks so
    much", "<3", "gl") within 15 minutes doesn't put them back on, so you
    don't have to remove them twice (or thank them twice). Anything more,
    like a question, an enchant or an item link, brings them back as a new
    request as usual. If you whisper them again yourself, their next reply
    counts again too.
  - **Got you** (button on each open row, and in the right-click menu) whispers your quick reply right away
    ("Got you! I'll be with you in just a moment :)" by default; change it on the Settings tab, or blank it to have Got you just open a whisper). **Ask**
    whispers your ask message right away ("Hey! What
    enchant are you looking for?" by default; change it on the Settings tab) for
    vague posts like "LF enchanter", and moves them onto Requests. Requests
    rows offer Ask too until you whisper that player (and again after they
    invite you, if you haven't whispered them since).
  - **Cru** (gold) is the main button on rows asking for Crusader (Board rows and
    open Requests): it whispers your Crusader price right away ("Crusader is
    just your mats + a tip! Customary is 3-5g, but I'll happily take
    whatever you feel like :)" by default; change it on the Settings tab, or blank
    it to hide it). It goes away once that player has had the
    message. For anyone else (a post that doesn't name Crusader, a party
    member, or to send it again), right-click their row and pick **Crusader
    price**, or target the player and type `/poogey cru`, or type
    `/poogey cru Name`. Hover any
    button to see exactly what it does. Clicking the row itself opens a blank
    whisper to that player (you type and press Enter); **Ctrl-click** the row
    to invite them; **Shift-click** the row to whisper them your Enchanting link (the one they click to browse all your recipes); right-click > **Send recipes** whispers the recipes they
    asked for straight away, in one whisper, with what the mats cost; **Alt-click** the row to
    take them off the list, same as the X; **right-click** the row for the
    menu. Trading (on finished rows too) needs them close by. The **Trade**
    button above the chat targets someone outside your group for you; the
    menu item needs them in your group or targeted. If it can't, chat says
    why. Open your Enchanting window
    once on each character first so the addon can grab your Enchanting
    link and the recipe links (recipe links are shared across the
    account); they refresh every time you open it. A recipe with no link
    saved yet is sent as its mats in plain text.
  - **Recipe sender** (the **Recipes** tab in Conversations): a panel
    for sending recipes to anyone. Search and stack
    the recipes first, then pick who gets them in **To:**: type part of a
    name and pick from people on Requests, the Board and in your party, or
    use the last row to send to the name exactly as typed (anyone, even
    someone not on your lists). While it's open, right-click > **Pick recipes to send...** on someone's
    row or party button makes them the one it sends to. Changing who it's
    for keeps the recipes you added yourself, swaps the last person's
    guesses for the new person's and clears the "sent" marks, so the same
    stack, if only half sent, can go to the next buyer. It stays open with the Board, also
    after /reload, until you close it (its X, or **Recipes** again); Escape
    only lets go of the keyboard. Until they're all sent, the recipes you
    added yourself are kept, also after /reload; **Clear** empties the basket. Drag it by its
    background to move it anywhere (it remembers the spot). Drop it on (or
    right next to) your Enchanting window to dock it there: it then moves
    with that window while it's open (drag it away to undock).
    Right-click its background to put it back under the window. It's also how you send several
    recipes to one buyer from their row: right-click it > **Pick recipes
    to send...** (or right-click its Recipe icon, or `/poogey recipe Name`). It opens under the window (above it when the window is low on
    screen), never beside it, so your Enchanting book stays clear. Under **To:**
    is the last thing they wrote (hover for all of it), then the **Basket**
    with the recipes the addon spotted (typos and split words are fine:
    "spell blsting" is Spellblasting): click one to take it out. If they
    ask for a recipe this character doesn't have, the status line says so
    in orange with where it comes from and whether it can be bought (also
    once in chat; hover what they wrote for all of them). It is
    only as tall as what it shows. Add a missing one with the search
    box: part of a name ("crus", "boots agi") or a number ("+9", "+9
    bracer", "+10 to bracers"; numbers match the recipe's effect text,
    read when you open Enchanting). Click a match or press Enter for the
    top one. While the search box has the cursor, Shift-clicking a recipe
    in your Enchanting book adds it too. **Ctrl-click** a recipe, in the
    matches or in the basket, to send just that one right away. Who it's for,
    your search and the basket stay as they are, so you can Ctrl-click
    several in a row. **Mats + tip**, beside Clear, sends your price line
    (Settings > Your messages) to whoever is in To:, or to party chat.
    **Send** whispers them one message
    per click, packed with as many links as fit; with more left it becomes
    **Send next (N left)**, and sent ones turn grey. Once everything has
    gone out, the basket and the To: name clear themselves for the next
    buyer. Enter on an empty
    search box sends too, once you've added or taken one out. Orange means
    no link is saved, so that recipe goes as its mats in plain text.
    It learns: if the words you searched are words the buyer used ("+10
    bracers"), Send remembers them for that recipe (it says so), and later
    posts with those words are tagged by themselves. Taking a wrong guess
    out forgets the name behind it. `/poogey aliases` lists the learned
    names; `/poogey aliases clear` forgets them (or `clear <name>` one).
    **Mats cost:** every recipe in the search list and the basket shows what
    its mats cost to buy (as of the last scan), and the basket's header shows the total.
    Hover one for each mat's price and how old the scan is. Prices come from
    your last auction house scan with the Auctionator addon (or a vendor, for the few mats
    one sells for less). "12g+" means it costs more than that: a mat has
    no price, a recipe's mats aren't known yet, or a mat is far cheaper than usual right now,
    so buying several will cost more.
    **They see it too:** a recipe you send says what its mats cost, for
    example "[Enchant Weapon - Crusader] (mats ~34g on AH)". It's the price of
    the mats, not your fee. When several links leave no room for that, they get one price
    for all of them, or as many prices as fit. It goes along with the Recipe sender (also to
    party chat), **Send recipes**, your Enchanting link (Shift-click a name:
    the enchants they asked for), and a recipe you Shift-click into the
    reply box in Conversations or the small chat bar, where you can still change it. Hover **Send** to
    read the message first. A price stays out when a mat has none, when fewer
    are for sale than the recipe needs, or when it's more than 3 days old; the
    Recipe sender and Send recipes tell you why. To keep prices to yourself, untick
    **Say what the mats cost when I send recipes** in Settings > Your messages.
  - **Enchant tags:** rows show what the player asked for, e.g.
    `Crusader, Boots Stam +1` (hover for the full list). Tags come from
    their Board post and from every whisper they send you (never from yours),
    and stay on their request after you start talking, so the ask doesn't
    get lost. Someone can have several (up to 6). A linked formula is
    matched exactly. Shorthand like "+15 agi", "+9 str", "+100 hp" works.
    Slot names are interchangeable, here and in the recipe search: wrist or
    bracer, hands or gloves, back or cape or cloak, neck or necklace.
    The slot they name decides ("spell power to neck" is the necklace one;
    "spell power" alone is the weapon one). A tier word ("superior") or a
    number ("9 agi") picks that recipe; with neither it's the best one you
    know, except agility and strength on gloves, which mean the usual +10.
    One effect can cover several slots ("7 str to gloves and bracer").
    For one known enchant, the chat header can say **Ready** or **Missing mats**
    based on your bags. The mats helper also checks what the buyer offers.
    Tag colours:
    - **Green:** you know it and have the mats in your bags right now.
    - **Gold:** you know it but are short of mats, or the addon doesn't
      know its mats yet.
    - **Red:** it isn't in this character's enchant list yet.

    Open Enchanting once with every header expanded: that teaches the addon
    your recipes and what each one costs (shared by all your characters).
    Hover a row to see each enchant's mats, e.g. "Large Brilliant Shard
    3/4". When someone you've marked Done whispers again, their tags start
    over.
  - **Mats helper:** while you're working, a trade with someone on your
    lists (or who puts mats in) opens a small panel under the trade
    window (below the enchant popup when that's showing), so it stays clear
    of your Enchanting window. It shows the item they want enchanted and each enchant they asked
    for: **ready**, **ready after this trade** (their mats are needed), or
    what's still missing. It also lists up to 5 of your enchants that their
    mats could make, for their item's slot when it can tell. Mats in the
    trade window can't be used until the trade is done, so for those you
    accept, then trade again to enchant. The panel only reads; it never
    casts or trades. Turn it off on the Settings tab.
  - **Enchant popup:** in any trade (working or not), when the other player
    puts an item in the **Will not be traded** slot, a popup lists every enchant you know for that item's slot (boots,
    bracer, weapon...). Ones they asked for come first with a yellow `*`,
    then the best recipes (highest skill needed), with ones nobody has
    mats for last. It shows up to 8.
    **Green** = you have the mats, **blue** = needs the mats they put in
    (accept, then trade again), **red** = missing mats, **yellow** = mats
    unknown (open Enchanting once). Your Enchanting window must be open
    when you click: click a green or yellow row to cast that enchant; it
    then aims it at their item for you. If the glowing hand stays on your cursor, click their item in
    the Will not be traded slot yourself. If their item already has an
    enchant, the game asks whether to replace it: click the same row again
    (a double-click does it) to answer Yes, or click Yes on the game's
    question yourself. Once the enchant shows on their
    item, clicking that same row again accepts the trade on your side. Chat stays quiet when it works; it
    only speaks up when something needs you (once, not on every click).
    The enchant goes on when you both click Trade. Once the enchant shows on
    their item, the popup's **Accept trade** button accepts on your side
    (same as the Trade button); they still accept on theirs. Next to it,
    **Tip?** whispers them your tip nudge ("No pressure, but tips are
    appreciated if you can spare a little :)" by default; change it on the
    Settings tab, or blank it to hide the button). It only works once the enchant
    is on their item and they've put no gold in, and only once per person
    (again after 10 minutes); it's never sent without your click. It's on
    the popup, so it only shows in trades where they put in an item to
    enchant. Nothing is ever cast
    without your click. The X hides it until the next trade; turn it off on
    the Settings tab (Windows). It hides during combat and comes
    back after.
    **Where it shows:** under the game's trade window. Drag the trade
    window anywhere (see below) and the popup comes with it. Or tick the
    switch under it on the Settings tab (off by default) to put it beside the
    **Conversations** window (your trade window) while that's open:
    on its right, or on its left if there's no room or the right would
    cover your Enchanting window; if neither side works it stays under the
    trade window.
    **Mats-only trades:** with that switch on, beside Conversations the popup also shows
    when there's nothing to enchant (no item in Will not be traded, or one
    you know no enchant for), with just **Accept trade**, so you can accept
    without reaching for the game's Trade button. It accepts the trade as
    it is, so check what they put in first.
  - **Move the game's trade and Enchanting windows:** drag either one by
    its top edge (out of combat) and drop it anywhere, for example trade
    window on the left, Conversations next to it and Enchanting on the
    right. It opens in that spot from then on. `/poogey resetwindows` puts
    both back where the game normally puts them.
  - **Enchants given are recorded:** when a trade completes, the enchant
    that was waiting on their item (as the trade window showed it) is saved
    on their Requests row and counted as **given** on the Demand view. It
    doesn't matter whether you cast it from the popup or from your
    Enchanting window. Nothing is recorded for a trade without an enchant.
  - **Star marker:** the game doesn't let addons put raid markers on anyone,
    so you set the **star** yourself with one key: Esc > Key Bindings >
    AddOns > Poogey Tools > "Put the star marker on yourself" (or a macro:
    type `/poogey star` and copy the exact `/click` line it shows; if you
    later change the game's "cast on key down" option, `/reload` once). It puts the star on you, so customers can spot
    you. It only works in a group, and in a raid it needs leader or assist.
    To remind you, chat says when to press it: when you invite someone
    (Ctrl-click, `/invite` or the right-click menu) and they
    accept within 2 minutes (or you're already in a group), and, while
    you're working, when any group forms (unless auto-decline turned their
    invite down). Once per group. Turn the reminder off on the Settings tab.
  - **Auto-invite:** while you're working (not paused), anyone who whispers you a short
    "inv", "inv pls" or "invite me" is invited straight away (at most once a
    minute per player), and their request shows "(auto-invited)". If your
    group is full or you aren't the leader, the request says so instead.
    Turn it off on the Settings tab.
  - **Auto-decline:** while you're working (not paused), a group invite is turned down
    for you and the inviter goes onto Requests with "(invited you to a
    group: declined)", so you can whisper or invite them yourself. Invites
    from your own characters (this account or the linked one) still come
    through. Their row's button goes back to **Ask**. Someone you already
    finished (Done) comes back to the top as New, since an invite means a
    new job. The same goes for join requests. Turn it off on the Settings tab.
    With it off, or on a break, you get the game's normal popup, but the
    inviter still goes into Conversations (top of the list, marked new)
    with "(invited you to a group)"; a finished customer stays finished.
    Off the clock, invites are left alone.
  - **Join requests:** while you're working, someone who asks to join your
    group (or whom a party member suggests) goes onto Requests with "(asked
    to join your group)", a sound and an **Ask** button on their row. You still accept
    or decline in the game's own popup; nothing is answered for you.
  - A sound plays for new posts and whispers, and the tab and floating
    window show how many are new.
  - **Your group** (the **Group** tab in Conversations; the tab shows how
    many you are, green when Heads-up is on offer): everyone in your group with class icon, name, level, their
    Requests status and a **Trade** button each; offline members are greyed
    out. Click a name to open their chat, right-click for the menu (Remove
    from group when you lead, asks first). Members keep their spot in the
    order they joined. The header has **Heads-up** (once your group has 4 or
    more: one click posts your get-your-mats-ready message to party chat;
    change it on the Settings tab, blank hides it; `/poogey ready` does the same),
    **Book** (posts your saved Enchanting link to party chat, raid chat in a
    raid; open your Enchanting window once first) and **Leave** (after a
    Yes/No box, not in combat). Nothing is posted without your click.
  - **Party chat:** pick **Party** at the top of the Conversations list for
    your party and raid chat, and type to talk to your group. While you're
    working, a short ping plays when someone else says something (turn it
    off on the Settings tab). Unread party lines count on the Party tab and the
    minimized bar.
  - **Keeping other enchanters off the Board:**
    - **Buyer words:** by default a post only shows if it also has a buyer
      word (`lf`, `wtb`, `need`, `anyone`, `who can`, `please`...). Sellers
      almost never write those. Buyer and ignore words match whole words, so
      `lf` doesn't catch `LFW`.
    - **Ignore words:** `wts`, `lfw`, `selling`, `your mats`, `tips`, group
      and guild spam and so on. A buyer phrase that contains an ignore word
      wins over it, so "anyone selling fiery?" still shows (the buyer words
      include `anyone selling`, `who's selling` and similar). If you edited
      your buyer words before, add those phrases yourself or press
      **Default word lists** on the Settings tab.
    - **Block** on a Board row hides that player for good (`/poogey block`,
      `/poogey unblock`, or edit the list on the Settings tab). Their whispers still
      reach Requests.
    - **Repeat posters:** anyone posting more than 4 times in 15 minutes is
      hidden for the session (the same post in several channels at once
      counts once). the Settings tab shows who and has an Unhide button; turn it off or
      change the number there.
  - Every switch and message above is on the **Settings** tab (see
    Settings below).
- **Regulars (repeat customers):** the addon remembers everyone who buys
  from you, so you can make a fuss of the ones who come back. Nothing to set up.
  - **Who counts:** anyone who, in a completed trade, pays you gold, gets an
    enchant on their item, or gets conjured food or water from you, working
    or not. Free mats-only trades don't count on their own. Trades with the
    same person within 2 hours are one visit. From their 2nd visit they're a
    **regular**.
  - **On their row:** on Board and Requests, a regular's message starts with
    a gold star and what they pay per visit ("12g/visit"). Anyone you
    noted as no tip with the old Poor button keeps a red "no tip x2". Hover the row for their
    visits, gold paid in all, and when you last (and first) saw them.
  - **Back!:** when a past customer posts on your Board or whispers you
    after 2+ hours away, their row says "Back!" for the rest of the session
    (nothing goes to chat).
  - **Cheers:** visits 3, 5, 10, 25, 50 and 100 get a cheer in your chat.
  - **Customers list:** the **Customers** view on the Sales tab (or
    `/poogey regulars`): tiles for how many customers you have, how many
    came back, your top fan and gold per visit, then every customer with
    visits, gold paid, gold per visit, no tips (only shown when someone has
    one) and last seen, most visits first. Click a name to open a whisper;
    Alt-click it, or its red X, to take them off the list.
  - Untick **Celebrate regulars** on the Settings tab to turn off the "Back!" tags
    and cheers; the counting and stars carry on. Linked accounts share
    their customers and no-tips, so visits on both accounts add up.
- **Demand view (Sales tab, Demand button; what buyers ask for, week by week):** the addon counts
  what people really asked you for and what you gave them, so you can see which enchants
  sell. Open it with the **Demand** button on the Sales tab or `/poogey demand`.
  - **What counts:** only what really happened between you and a buyer:
    every whisper to you that names an enchant (working or not), and every
    enchant you put on someone's item in a completed trade (that counts as
    them asking for it too). Your **Conversations** log, Archive included,
    is read back a couple of seconds after you log in, so whispers from
    before still count (only what Conversations still keeps, and nothing
    with **Keep whisper history** off). Board posts in trade chat are guesses,
    so they don't count (they're still saved, just not counted).
    Whispers that don't name one ("ty", guild chat) don't count, and neither
    do your own characters. Each person counts **once per enchant per week**,
    however often they ask.
  - **Which weeks:** the bar under the tiles picks them, the same bar
    as on the Sales view (one pick for both): **This wk**, **Last wk**,
    **4 wk** (the default), **12 wk** or **All** (26 weeks are kept).
    **<** and **>** step one week at a time, and clicking a bar on the
    chart shows just that week. A single week picked that way is forgotten
    at /reload; the preset buttons are remembered.
  - Four tiles sum up the weeks picked: **Asks** (people who asked, added
    up week by week), **Given** (enchants you actually put on someone's item in a
    completed trade), **Traded** (people who asked or got an enchant, then
    finished a trade with you while working) and **Per hour** (asks per
    hour worked, or given per hour when **Given** is ticked; "-" until
    10 minutes are worked). Hover a tile for more:
    the Per hour tile shows **hours worked** (time working trade, not paused).
    Whispers count whenever they came, so Per hour is a rough guide.
  - **Given** is real, not guessed: it's read from the trade window when a
    trade completes, working or not (as long as **Record** is ticked). Each
    enchant counts, so Crusader on two weapons is 2 (before this build it
    counted people, so older weeks may look a little lower). Someone you enchanted counts
    as asking for that enchant.
  - The table lists **every** enchant asked for or given in the weeks
    picked, in one list, named with their slot ("Weapon: Crusader",
    "Necklace: Deflection"): **Asks** and **Given** (green), most asked
    first. **Click a column title** to sort by it; click it again to flip
    the order (least asked first, most given, and so on). Once the same
    number of weeks just before has data, **Wk before** (or **Prev 4 wk**)
    and **Change** (green up, red down, "new") appear too. With **This wk**
    the week isn't over, so it usually looks lower than the week before.
    Hover a row to see how many asked by whisper vs on the Board. You can
    click a box's words as well as the box.
  - Speed to boots: a plain ask ("boots speed", "run speed") counts (and is
    tagged on Board and Requests rows) as
    **Boots: Speed** when the character you're on knows "Enchant Boots -
    Speed", and as Minor Speed otherwise. Asks that say "minor" are always
    Minor Speed. Asks already recorded before this change stay as they were.
  - The chart shows the weeks with data out of the 8 ending with the last
    week picked (the weeks counted are bright blue; empty weeks are left
    out). By default it's everyone asking; **click an enchant row** to
    chart just that enchant (click it again to go back). Hover a bar for
    its numbers; click a bar to show just that week.
  - Tick **Per hour** to chart asks per hour worked, so a week you worked
    less doesn't look like a quiet week.
  - Tick **Given** to chart the enchants you gave instead of the asks.
  - Untick **Record** to stop counting (the history is kept; whispers that
    come while it's off never count, even after you tick it again). **Reset**
    erases every week (click twice), as does `/poogey demand reset` typed
    twice. Up to 26 weeks are kept.
  - **Two accounts:** linked accounts (see below) share their demand
    history, so the tab shows both. A buyer both accounts saw counts once,
    and hours worked add up (hover a bar to see each account's hours). Reset
    only clears the account you're on; the other account sends its copy
    back at the next sync, so reset on both to start over.
- **Sales view (Sales tab, Sales button; when you worked and what you made):** every time you work
  trade, on any character, the addon logs how long you worked and how much
  gold buyers paid you, per character and per service, so you can see which
  days and hours sell best. Open it with the **Sales** tab or `/poogey sales`.
  - **What counts:** time working trade (not paused), split by the hour it
    happened in (your computer's clock), and **trade gold**: the gold a
    buyer puts in the trade window in a completed trade while you're
    working, minus any gold you put in. Loot, vendor sales, mail and gold
    traded to your own characters don't count as trade gold.
  - **Services:** each trade is sorted into **Enchants** (an enchant went on
    their item), **Food & water** (you gave them conjured food or water),
    **Portals** (you cast a mage portal in the 5 minutes before the trade,
    or within 3 minutes after it) or **Other** (tips and everything else).
  - Pick the weeks on the bar under the tiles (the same pick as the
    Demand view): **This wk**, **Last wk**, **4 wk** (the default),
    **12 wk** or **All** (up to a year is kept). **<** and **>** step one
    week at a time; clicking a week in **Weekly totals** shows just that
    week. Weeks run Tuesday to Monday. Four tiles sum it up: hours worked,
    trade gold, trade gold per hour, and trades.
  - The **All characters** and **All services** buttons after the weeks
    open lists. Pick a name or service, or select All to clear that filter.
    Session rows always show whole sessions. The Characters view ignores both
    filters, including in its totals. Time isn't split by
    service, so Portals gold per hour divides Portals gold by all the hours
    those characters worked.
  - **Best times** shows a grid, one row per weekday and one square per
    hour. Brighter squares made more per hour worked; grey means you worked
    but sold nothing (or worked under 10 minutes there); faint means you
    never worked then. A colour key sits under the grid and a white outline
    marks the current hour. Hover a square for its hours, gold, trades and
    rates. **Whole day** at the right shows each weekday's gold per hour and
    hours worked ("91g/h  7.1h"). The **Best gold per hour:** line names
    your top 3 hour slots (only slots with 30+ minutes worked).
    The **Gold / hour** button (top line) switches it all to trades per hour.
  - **Weekly totals**, under the grid, shows the last 8 weeks (Tuesday to
    Monday) with trade gold, hours and a bar comparing them, plus this week
    so far, last week and your average finished week (once there are two).
    The weeks picked on the bar are lit; click a week to show just that
    week. Weeks from before you started logging are left out. Hover a week
    for its numbers and the change from the week before. It always covers
    8 weeks, whatever is picked, and follows the character and service
    buttons. It hides when the window is too short.
  - **Sessions** lists each time you worked, newest first: day, start and
    end time, character, time worked, trade gold, trades, **Net** (all
    gold in minus out during the session, loot and vendor included) and
    trade gold per hour. A session runs from **Clock in** to **Clock
    out** (or **Reset** in the floating window, which starts a new
    one). A session that ended with the game closing (or is still running
    on your other account) shows its end as "?".
  - **Characters** lists every character that worked in the weeks picked, on both
    accounts: hours, trade gold from Enchants, Portals, Food and Other, the
    total, trades and gold per hour ("(other)" after a name marks one from
    your linked account). Portals and Food only show when one of
    them sold some; Sessions' Asks and Poor columns only show when a
    session has some.
  - **Customers** lists your repeat customers (see Regulars above).
  - **Top sellers** puts every enchant, plus Portals, Food & water and
    Other, in **one list**: **Sold** (jobs), **Gold**, **Avg** per job,
    **Asked** (people who whispered you for it or got it from you, from
    the Demand view, in the same weeks) and **No pay** (the share of jobs where they paid nothing; red
    at 25% or more). Most sold first; **click a column title** to sort by
    it and again to flip it, so least sold, best average or most asked are
    one click away. Enchants people asked for but you never sold show with
    **Sold 0**, the most asked of them first. **Asked** is hidden with one
    character picked (asks are counted for the whole account), with a
    service other than Enchants picked, and when there are no asks; Demand keeps 26 weeks, so with **All** it covers
    those. Asks are matched to sales by the recipe name. The line above sums it up: your average per job, overall no-pay share
    and best-paying enchant (with at least 3 jobs). A buyer's trades within
    15 minutes count as one job: gold they send before the enchant (say,
    mats and gold up front) or after it counts toward that enchant, split
    evenly when they got several. A trade with no gold and no enchant,
    portal or food (handing over mats) isn't counted as a job. The
    Character and Service buttons apply. The line also shows **Poor**: how
    many times you clicked the old Poor button in the weeks picked, on the
    character picked, and Sessions a **Poor** column, but only where there
    are some.
  - **Demand per session:** Sessions has an **Asks** column: how many
    different people whispered you naming an enchant, or got one from
    you, while that session was running (sessions from before 16 Dec 2026
    also counted Board posts). Hover a session to see which enchants they asked for and
    how many people asked for each (top 10; up to 15 enchants are kept per
    session). It counts even with the Demand view's Record unticked, as
    long as the Sales tab's Record is on. Sessions from before this
    update show 0.
  - Untick **Record** to stop logging (the history is kept). **Reset**
    asks before erasing every week, character and service on this account,
    including hidden rows. Choose **Cancel** to keep everything.
    The command `/poogey sales reset` still requires typing it twice.
  - **Two accounts:** linked accounts share their sales logs, so every
    view adds up both. Updates go across every 5 minutes while you work
    and when you stop. Reset only clears the account you're on; the other
    account sends its days back at the next sync.
- **Disenchanting** (`/poogey de`): a window for mass disenchanting.
  - It lists every green and blue armor or weapon in your bags (epics only
    if you tick **Include epics**). The top one is next.
  - Tiles show how many there are, what they're **worth** (the AH price for
    items you could sell there, else the vendor price) and **est. mats**
    (what the mats should sell for on average).
  - **On every item tooltip** (bags, chat links, the window's rows), green,
    blue and purple armor and weapons show what they disenchant into: each
    mat with its amount and chance (e.g. "Illusion Dust 1-2x 75%"), its AH
    price from your last Auctionator scan, and the average **Disenchant
    value**. Greyed "(low guess)" means a main mat had no AH price, so the
    value is too low. Turn it off on the Settings tab (Windows).
  - Click **Disenchant next** to disenchant the top item. Click again for the
    next. The game allows one disenchant per click or key press, so no addon
    can do a whole bag from one click. Bind a key under Key Bindings >
    AddOns > Poogey Tools > **Disenchant next item** and just tap it. The key
    only works while the window is open.
  - **Protected items** (tagged **(Shift)**, listed under the others): epics,
    enchanted gear, blue or better gear this character has worn, and items
    worth more than the mats they should give (or worth 1g or more on the AH
    when the mats have no auction price to compare). Untick **Protect value**
    to drop the ones about price. Protected items never go on a plain click or
    a key press: hold Shift and click the button with the mouse. While Shift
    is held the button names the item it would take. The top tiles leave them
    out and show them as a grey **+2**.
  - The lower tiles add up the run: items done, what the **mats** you got are
    worth (AH price, else vendor) and your **profit** or loss. Hover them for
    the full list. **New run** prints the totals in chat and starts again.
  - Items in an equipment set are left out automatically: the game's own
    sets, ItemRack and Outfitter. Hover "left out" to see which.
  - Left-click a row to skip that item for now (until New run or a reload;
    left-click again to put it back). Shift + left-click a row to do that item
    next, protected or not (a protected one still needs Shift on the button).
    Right-click a row to never disenchant
    that item: every copy of it, on all your characters (Show ignored to undo).
    An item the game refuses (skill too low, or the same refusal twice) is
    skipped and greyed; left-click it to try again. One the game says can't
    be disenchanted at all goes on the never list by itself.
  - In the **Mats est.** column a green star means the mats are worth more
    than the item, red means sell the item instead. A grey ? means some mats
    had no AH price, so there's no fair comparison yet.
- **Raid Builder tab** (`/poogey raid`): find a dungeon group or put a raid
  together with your crew. **Find people** scrolls through all matching
  posts, up to 80 at a time.
  - Posts from LookingForGroup, General and Trade chat that say LFG, LFM or
    name a dungeon or raid show up as rows, one per player, newest first.
    So do whispers that look like an LFG offer or ask ("can heal for brd,
    inv?", "need a tank for strat?"), marked **[W]**. Enchant whispers
    aren't, and while you're working they still go to Requests as before.
  - The game's own **Group Finder**: search in its window once, then **Refresh** on Find people repeats that search (one per click, at most every 10 seconds); what it finds
    shows here too, marked **[GF]**. A group shows how many are in it and
    their roles beside the name: **18/20  2T 3H 13D** is 18 of 20 with 2
    tanks, 3 healers and 13 DPS (hover the row for it in words, and for the
    roles a 5-player group is still missing). Someone listed alone shows
    the roles they picked. In a narrow window the raid's name is left out
    when every row is for the same raid. Search again to refresh.
    The addon only reads the results; signing up stays in the game's window.
    Posts are collected all session (even with the tab closed) and drop off
    after 20 minutes; Group Finder listings stay while the game lists them.
  - Each row shows the player (class colour), their role (blue **T** tank,
    green **H** healer, red **D** DPS; grey means guessed from their class),
    the dungeon, a status or age, and their message. **[exp]** or **[new]**
    in front of the message means they said they're experienced or new.
    Hover a row for the whole post, the dungeon's level range, and their
    GearScore when TacoTip or GearScoreLite already knows it.
  - Top line: the group size (**Dungeon** 1 tank / 1 healer / 3 DPS, **Raid
    10**, **Raid 20**, **Raid 40**; click to change), **For:** the dungeon
    you're building for (type brd, strat, mc... and press Enter; its posts
    go to the top, tick **Only these** to hide the rest), and **Me:** your
    own role. Choose the size or role from a list. A **?** after a role
    means it was guessed. Click your role or a group member to correct it.
  - The tiles count tanks, healers and DPS in your group (you included):
    green when full. Your group members are next to them; click one to
    change the role they're counted as. Rows that would fill an open slot
    are tinted green and sorted first.
  - **Players** shows people looking for a group, **Groups** shows groups
    looking for more, **Both** shows both. The role buttons filter by role.
    If the list is empty because a filter hides everything, it says which
    one (and how many posts) and gives a button that turns it off.
  - **Whisper** sends your offer ("Hey! Need a healer for Blackrock Depths,
    want an invite?") on a player's row, or your ask-to-join line on a
    group's row. Shift-click opens a blank whisper instead. **Invite**
    invites them (Ctrl-click the row does the same). Right-click a row for
    the raid lists' one menu: whisper your line, ask about experience,
    open a whisper, invite or hide on top, then their role, class and
    note, and with a raid plan on also their status and **Came with...**.
    Hide lasts until you /reload; Alt-click archives them for your crew.
  - When someone you sent your offer to answers with a short yes ("inv",
    "yes pls", "sure"), they're invited once. Switch it off on the Settings tab
    under **Raid crew**: **Invite people I offered a spot when they say
    yes**. Without a raid plan the whispers use the standard wording; with
    one, change them on the **Messages** card on Raid groups. Fill-ins there: {role},
    {dungeon}, {myrole}, {class}, {level}.
  - While you're working trade, people you whispered from the Raid Builder tab
    don't land on Requests, and a group you asked to join can invite you
    (auto-decline lets them through).
- **Raid crew:** friends building a raid with you can see who each of you
  already whispered, so nobody asks the same person twice. New, not yet
  tested in game.
  - Anyone in your party or raid who runs the addon is in your crew
    automatically while you're grouped (`/poogey crew group off`, or the
    tick box under **Raid crew** on the Settings tab, turns that off).
    They share the raid plan, its roster marks and the loot list with
    you, and can change them, until one of you leaves the group. A few
    things stay with friends you added by name: switching raids or ending the plan (the
    player who started it can always do both), the shared ad and whisper
    wording, the archive and recruiting whisper text. If you join a
    group that has a plan while you have none going, you get theirs (it stays
    until it ends, you leave it, or your own crew sends theirs); if you have your own plan going, you keep
    yours and chat says so once.
    On a guest plan, click **Leave plan** twice to close it for you alone.
    You stay in the group. Use it before starting your own raid.
    `/poogey raid end` also leaves a guest plan on your screen only.
  - To share before you're grouped, add each friend once: `/poogey crew
    add Kel Smith` with their first and last name (or type the names under **Raid crew** on the Settings tab).
    They add you too; nothing is shared until you both have. Friends who don't use Poogey Tools install the
    **Poogey Raid** addon instead (the `PoogeyRaid` zip on the
    releases page, `/praid` opens its window): it has the same Find people,
    Raid groups, Whispers and Loot screens, test mode and crew switches.
  - On the Raid Builder tab, a player a crew mate whispered in the last 2 hours
    shows who asked, when and what they said in an extra column (orange in
    the first 15 minutes). The **Whisper** button turns orange too: the first
    click only tells you who asked them, a second click sends. Hover the
    row for every crew contact with them.
  - Whisper someone a crew mate asked in the last 15 minutes, or get a
    whisper from them, and a "heads up" line in chat says who asked and
    what they answered.
  - Shared: who you whispered, when, and whether they answered, said yes,
    said no, were invited or joined. The words go only with Crew conversations (below). Whispers from
    the Raid Builder tab are always shared; your other whispers are too unless you
    untick **Share everyone I whisper** (Settings, Raid crew) or type
    `/poogey crew share off`. Never shared: whispers to your own
    characters, your linked account, Trade customers, enchant whispers,
    and anything while you're clocked in.
  - `/poogey crew` lists your crew (green = connected right now),
    `/poogey crew clear` forgets who you whispered, here and on your
    crew's screens. Everything is forgotten after 2 hours.
  - Your crew has to be in your guild or your group, or online with the
    addon, to swap news. Crew mates are matched by first name.
- **Crew conversations:** your saved crew (people you added by name, not
  automatic group members) also sees the words of your recruiting
  whispers, and you see theirs: players you whispered from a Raid Builder tab
  button, players on the raid plan, and people who whisper you within 30
  minutes of you posting the raid ad; while a raid plan is on, also any
  other whisper your crew already sees you're "talking to". Other chats, guildmates, Trade
  customers and anything while you're clocked in are never shared. Links
  show as plain [names]. Lines are kept 2 hours. `/poogey crew text off`
  (or the tick box under **Raid crew** in Settings) stops it and takes
  your lines off their screens; **Forget mine** (`/poogey crew clear`)
  also clears them. Read them on the Raid Builder tab's **Whispers** view.
- **Crew messages:** shared copy-pastes. `/poogey crew msg Raid rules =
  1 SR, MS > OS` sends it to your crew (`msg Raid rules =` deletes it for
  everyone); `/poogey crew msg` lists them. Nothing is whispered to anyone
  by itself.
- **Crew name:** `/poogey crew name the boys` names your crew for everyone
  in it (the newest name wins; `name none` takes it off). It shows in
  gold before the crew list at the top of the Raid Builder tab.
- **Raid plan** (`/poogey raid`): one plan your crew shares (friends you
  added, and group members running the addon while you're grouped). On the Raid Builder tab, **Start a
  raid plan** picks the raid. While a plan is on:
  - A strip at the top shows the raid, start time and leader, how many
    are in (and coming), tanks/healers/DPS against what the raid needs,
    and when the ad was last posted and by whom, with **Post ad** (asks before
    posting again if a crew mate just did). Hover the raid's name for how many
    are in, coming, maybe and declined, and the plan's note. It replaces the size button,
    the For box and the tiles.
  - It opens on **Whispers** (with no plan, nobody asked yet and a narrow
    window, on **Find people**). On the left is everyone you or your crew
    asked, and everyone who whispered you: their answer (**Coming**,
    **Maybe**, **Can't**, **Wrote back**, **No answer**), their last words
    and who asked them, how long ago. **Everyone**, **Coming** and
    **Waiting** (no answer yet) filter it. Click a name to read the whole
    conversation and reply; nothing opens, or counts as read, by itself.
    In a wide window the newest posts show on the right, without anyone your
    crew already asked; **See all** opens the full list.
  - **Copy names** (under the list) gives you everyone who is coming or in
    the raid as a list, already selected: press Ctrl+C, then paste it into
    Discord. **With role and class** adds those after each name. **Done,
    copied** remembers them for this raid, so next time **New** has only
    who said yes since; the button is gold while there are names you haven't
    copied. The addon can't copy for you: the game doesn't allow it.
  - **Armory** (beside Role and Class in a conversation, or **Armory /
    Warcraft Logs...** when you right-click a player on any raid list)
    gives two links for that player: Blizzard's armory and Warcraft Logs.
    The game can't open a website, so the link is already selected: press
    Ctrl+C and paste it into your browser. It needs their first and last
    name; if the last name isn't known, chat says how to add it. The region
    and ruleset (Normal, PvP, Roleplay) are yours, read from the game.
  - Rows never move while your mouse is over a list. New ones wait at the
    bottom and someone who dropped off leaves a gap until you move away.
  - The other screens: **Loot** (described below), **Find people** (every
    post; the **Need** filter shows only
    roles the raid is short of, and once someone on the list was asked, a column shows which crew
    mate asked them and what they said) and **Raid groups** (the raid groups as
    boxes, with **No group yet** and **Can't** under them; right-click
    a player for status and **Came with...**; the plan and Messages cards
    on the right). You're always on it, and whoever started the plan counts
    as coming until someone marks them otherwise. Scroll down for all
    the groups of a 40-player raid. In a short window
    you can also scroll the plan and Messages on the right.
  - Click the **T**, **H**, **D** or **?** beside a name on Raid groups to
    choose Tank, Healer or DPS for this raid. Your crew sees the change.
    A player you mark Coming counts toward their chosen role or the
    single role in their post. A **?** leaves the slot open until you pick.
    Dim letters are guesses for group members. Once someone joins, they
    count just once. The **+** beside the group size shows how many more
    are coming.
  - **Whispers** also lists anyone who whispers you while a raid plan is
    on, and anyone you whispered from Raid Builder, even with no crew.
    New ones show a green "2 new" under the name and the tab shows a
    count, like **Whispers (2)**. Names are in class colour when the
    class is known (group members and players with a Find people post).
    Type a first and last name (the game needs both) in the box above the
    list and press Enter to start a conversation with anyone. The buttons over the reply box send the
    **Ad**, **Offer a spot** or **Ask to join** in one click (Shift-click
    puts it in the box to edit first, right-click changes the wording). When
    they don't all fit, the last button is **More**: pick a message and it
    goes in the box, to send yourself.
    The line under the name says **Only you see this** or **Your crew
    reads this**: only recruiting conversations are shared. These whispers
    are kept for 2 hours on the character that had them. While a raid
    plan is on, anyone who whispers you shows here, also while you're
    clocked in; only customers who asked for an enchant and whispers that
    name one are left out. Players show with their first and last
    name once they've whispered you. The name is in class colour: the class is
    read from the whisper itself. Under the name are the
    role (read from words like "healer" or "tank" in their whisper, or
    DPS for a class that can only be DPS) and the class; click **Role?** or
    **Class?** to set one yourself. A role you set reaches your crew once
    the player is marked Coming or Maybe; the class stays on your screen. The Role button's **Also:** choices add
    a second role they can play (off-spec), shown small like **H/d**; it's
    picked up by itself when a whisper names two roles ("heal or dps"). It
    is a note on your screen only: the raid counts them in their first role.
    **Offer a spot** is made from the plan like the ad while a plan is on:
    "Hey! Need a healer for Hyjal Summit (8/20), 2 SR, HR: ..., starting
    9pm. Want an invite?" It names the player's role when the raid needs
    it, otherwise everything still needed. Crew wording you saved, or
    `shared off`, replaces it.
  - The **Messages** card on Raid groups holds the **Ad**, **Offer** and **Ask
    to join** wording. **Edit** (or a click on the words) opens the box
    with the current words in it; **Save** or Enter keeps them for the
    crew for this raid, **Reset** goes back to the automatic ad or
    the standard wording. While editing the ad, **Just me** keeps the
    words as your own version instead: only you post it, the crew's ad is
    unchanged and nothing is sent to anyone. In your own version `{raid}`,
    `{count}`, `{need}`, `{lf}`, `{sr}`, `{hr}` and `{time}` are filled in
    from the plan each time you post; **Reset** drops it. It lasts for
    this raid plan. **Post ad** posts in the channel you pick beside it;
    **Also post in** in that list adds up to two more channels to the same
    click. The **To** box sends the message on that tab to the player you
    type (first and last name), once.
  - **Add their group** in Whispers is for one player who speaks for
    several: type each name (first and last, so invites reach them),
    pick role and class, and **Add**. Each goes on the raid plan as
    Coming for your whole crew, noted as coming with the player you're
    talking to. Nothing is whispered and nobody is invited by it.
  - On every list: click opens the conversation, Ctrl-click invites,
    Alt-click archives for the whole crew.
  - Group members who run the addon but aren't in your crew show as amber
    "Name +" buttons on the crew line: click to add them.
  - `/poogey raid hyjal 9pm` (or `bd`, `ony`; times like `21:00`, `in 30`)
    starts or changes the plan: the raid, its size (Barrow Deeps 10, Hyjal
    Summit 20, Onyxia 40) and start time. It also points the Raid Builder tab at
    that raid. `time <when>`, `note <text>` and `end` change it. Anyone in
    the crew can update the numbers, note and time. Only the starter or
    saved crew can switch raids or end the plan for everyone.
  - `/poogey raid` opens Raid Builder. Use `/poogey raid status` to see
    attendance and missing roles in chat.
  - `coming|maybe|no|clear <name>` marks a player for everyone. Anyone a
    crew mate got a yes from (or invited) counts as coming. **Remove
    from the plan** or `clear` keeps that earlier yes from putting them
    straight back. Mark them Coming again to restore their place.
  - The box at the bottom of Raid groups adds someone by name: type it and press
    Enter for Coming, or click **Coming**, **Maybe** or **Can't**. After
    an invite, **Invite** on their slot says **Sent** for half a minute.
  - **Starts**, **HR** and **Note** on Raid groups save when you press Enter or
    leave the box; Escape keeps the old words. An empty Starts means no time.
  - `with <name> <name>` notes players who came together (invites are one
    at a time here, so it's by hand); `alone <name>` undoes it.
  - `sr 0|1|2|3`: soft reserves each for loot (0 = plain main spec over off
    spec). On the Raid groups screen these are the 1 SR / 2 SR / 3 SR / MS>OS
    buttons. The ad made from the plan says "2 SR", or "MS>OS" once you
    pick that. Every PC in the crew
    needs this version before 3 works on Loot.
  - `hr <text>`: hard reserves for the ad, in your own words (`hr clear`
    = none). The ad made from the plan says "HR: " and your words. On the
    Raid groups view: the **HR** box. Only the starter and saved
    crew can set it, and it's words for the ad only: to hold an item for
    someone, use **Hard reserve** on Loot. A crew ad you typed yourself
    doesn't get SR or HR added; type them in.
    For the starter and saved crew, End plan asks first ("End for everyone?"); click it again within
    5 seconds to end it for the whole crew.
  - `slots 3 5 12`: how many tanks, healers and DPS the crew wants (each
    0-40; `slots reset` goes back to the raid size's 2/3/5, 3/5/12 or
    5/10/25). Shared with the plan; the strip, the Need filter, the ad,
    Find people's green "fits an open slot" rows and the Whisper's role
    all use it. On the Raid groups screen: the **Want** T / H / D boxes (saved as
    you type; Tab goes to the next box).
  - `need shaman mage`: ask for classes. The ad made from the plan adds
    "LF Shaman, Mage" until one of each is in the raid (a custom ad
    wording is left alone). `need off shaman` stops asking for one, `need
    clear` for all, `need` alone lists them. Shared with the plan. A spec
    works too: `need resto shaman` puts "LF Resto Shaman" in the ad (up to
    8 asks). The game doesn't show anyone's spec, so a spec counts as here
    when someone of that class in the raid has the role it plays set on
    Raid groups (a healer Shaman for Resto); for a class that only does
    damage, any of the class counts. On the
    Raid groups view: the **Classes** buttons show how many of each class are in
    the raid or coming; click one to ask for it (gold = asked), right-click it
    to choose a spec. The icons under
    them are the raid buffs, lit when the class is in the raid, grey when not (hover for which): Fortitude
    (Priest), Intellect (Mage), Mark of the Wild (Druid), Blessings
    (Paladin, with a count such as 2/4: one blessing per Paladin), Totems (Shaman), Battle Shout (Warrior), Healthstones and
    summons (Warlock). It goes by class only, not by the buffs people have
    on them, and counts people marked Coming once their class is known.
  - **Raid groups.** While a plan is on, the Raid groups screen is the planned
    raid groups (as many as the raid has) as a grid of boxes, like the
    game's raid page. Everyone already in the raid shows in the group
    they're really in, so it matches the game; people not in yet show in
    their planned group. After **Fill groups**, the amber dots and the
    count on **Move raid** show who still has to move: drag a player to another group, onto someone in a
    full group to swap places, or to **No group yet**. Click the letter on
    a slot for their role; **Invite** shows on someone coming who isn't in
    your group; click, Ctrl-click, Alt-click and right-click work as on
    the other raid lists. The dot on a slot is green in the raid, amber in
    the raid but in another group, gold coming, grey maybe. **Can't**
    sits under the groups (red dot). Archived players are off the plan
    (unless already in your group); restore them from Whispers > Archived. **Invite
    all** invites everyone marked Coming who isn't in your group yet, one
    invite each per click; a party holds 5, so make it a raid and click
    again for the rest. Dragging changes the plan, and when the player is already in the raid and you are its leader or an assistant (out of combat) their real group follows right away; **Move raid** still does everyone at once. **Recruited** at the top right totals who invited the people coming or in the raid: each one counts for the crew mate who sent the group invite (any invite while a plan is on). Whispering or marking someone doesn't count. Right-click a player and pick **Note...** to write a short note on them: it shows in grey after their name and in the tooltip, on this PC only (kept two weeks). People who came together have the same coloured bar on the left of their slots and "+ names" after their name; hovering one lights up the others. Names show first and last name when the addon has seen it (the raid, a whisper, a saved conversation, /who); `/poogey raid names` fills them in again and `/poogey raid name Kick Puncherr` types one in. Right-click a player for **Set class** (works for someone offline) or **Look up class (/who)**, one search per click for someone online; the role is the letter on their slot. Both the class and the full name are on your screen only. Each box has three small icons for the buffs that only reach their own group on WoW Forever: Shadow Priest (Vampiric Embrace and their Spirit buff), Paladin (Devotion, Retribution or Concentration Aura) and Resto Shaman (Mana Tide Totem), lit when the group has one (a Shaman with tanks or
    melee no longer needs to share a group: totems reach the raid), grey when it
    doesn't. **Fill groups** places everyone in the raid or coming who
    has no group: tanks and melee together with a Shaman, healers together
    with a Shadow Priest, Hunters in the melee groups' gaps, casters in
    the rest (Shift-click starts over). It goes by the roles on
    Raid groups, so a Priest only counts as a Shadow Priest once their role is
    DPS, and someone whose class isn't known yet goes by role alone.
    **Move raid** moves the real raid into the planned groups in one
    click, swapping people where a group is full; you must be the raid
    leader or an assistant and out of combat, and it does one pass per
    click. If this client refuses addon moves it says so once and stops
    trying; the amber numbers still show who to drag where. The starter,
    saved crew, and the raid's leader and assistants can plan the groups.
    From chat: `groups` lists them, `groups suggest` (`suggest all` starts
    over), `groups move`, `groups Kel 3` (0 = no group).
  - `ad <text>` sets the crew's LFG ad (blank = made from the plan);
    `myad <text>` sets your own version that only you post (`myad clear`
    drops it, `myad` alone shows it);
    `post` posts it once in LookingForGroup (or World, or General; pick
    another with `channel <number>`). If a crew mate posted it in the last
    2 minutes you're asked first (`post now` sends anyway).
  - `offer <text>` / `join <text>` send your crew new wording for the
    Raid Builder tab's Whisper buttons (fill-ins work). Their buttons use it
    while the plan is on, and nothing is
    whispered to anyone. Untick **Use my crew's offer...** under Raid crew
    on the Settings tab to always use the standard wording.
  - `archive <name>` / `restore <name>` hides a player from the crew's raid
    lists and takes them off the plan, for everyone (`archive` alone lists them). A whisper from them
    brings them back.
  - `test` fills the Raid Builder tab with made-up players to try the screens
    with nobody online: [TEST] posts on Find people, two made-up crew mates
    (Fakekel, Fakedupp) who "asked" some of them, their conversations on
    Whispers and, if a plan is on, roster marks. Click **Whisper** on a
    [TEST] post for a scripted reply. Try **Groups** > **Fakeleader**,
    then type `DPS` in Whispers. Fakeheals declines and Fakedruid asks
    about the time. Your practice messages stay on this PC until a reload,
    another test or `test off`. No whispers or invites go to fake players.
    `test off` removes the samples. Real players still appear alongside them.
    **Post ad** and changes to the raid plan itself are still real.
  - A plan is forgotten 12 hours after its last change.
- **Raid loot** (Raid Builder tab > **Loot**, or `/poogey loot`): reserves, drops
  and rolls for the raid plan. **Everyone in your crew** (friends you added, and anyone in your group
  running Poogey Tools) can change
  it: add reserves and drops, run a roll and save who won. Changes reach
  the others a few seconds later, and when two people change the same
  thing the newest change wins. It only writes things down: it never gives, rolls for or disenchants an
  item, so hand the item over yourself.
  - **How the pages read:** buttons with a small arrow open a list.
    A greyed-out button can't be used right now, and its tooltip says
    why. The line at the top shows the rules picked on Raid groups: **2 SR
    each** or **MS>OS**, and the **HR** text, which **Announce** also
    posts when it fits (in an MS>OS raid Announce posts the roll rules and HR instead; chat tells you when the HR text was too long for the line). HR is plain words, so it is a reminder only: to
    keep an item off the rolls, **Hard reserve** it for a player. Once a raid is MS>OS, has locked reserves or a drop, Loot opens on
    **Drops & rolls**. Tiles above the buttons of Reserves and Drops & rolls
    count the players who have all their reserves (**12/15 reserved**),
    the drops waiting for a result and the drops awarded; hover one for who
    still has to pick. A very short window leaves the tiles out.
  - **Reserves:** the left of the button row adds one reserve by hand,
    the right (**Whole raid**) runs it for everyone, in the order of the
    night: **Announce**, **Take !sr**, **Post list**, **Lock**. The list
    is sorted by player. By hand: pick a boss and an item (**Boss**
    opens that boss's **Items** list straight away; or click
    the item box and Shift-click an item, or type part of the item's
    name in the box), pick a **Player**, then
    **Reserve** (soft reserve; how many each player gets is the 1 SR /
    2 SR / 3 SR / MS>OS choice on Raid groups) or **Hard reserve** (that player only,
    nobody rolls). Items show by name in their quality colour; point at
    a line for the item's tooltip.
    - **Take !sr** lets players in your group or marked Coming whisper
      you `!sr` and an item to add their own, one item per whisper:
      `!sr [item link]`, or plain text like `!sr sapphiron drape` or
      just `!sr drape`. Typed names are matched against the raid's loot
      list (the whole name, or every word typed somewhere in it; typos
      are not guessed). Nothing is whispered back: your chat says what
      was added. A name that fits several items adds nothing and chat
      lists them, so you can ask which one.
    - **Ask about soft reserves.** Group members and players marked Coming
      can whisper `!srs` for all soft reserves, `!mysr` for their own or
      `!srs Kel` for Kel's. These work even when locked or **Take !sr** is
      off. In **Loot** > **Reserves**, click **Reply** to whisper the
      answer to the sender. Click **Next** for each extra page. Requests
      expire after ten minutes. Replies show how long ago the list or
      that player's reserves last changed, including removals.
    - **Typed items:** a name that isn't on the raid's loot list (the
      list is behind, or it's something like Onyxia's scales) can still
      be reserved or hard reserved: type it in the item box (3 to 40
      letters) and the line beside it says it will be used as typed. It
      shows in grey with "typed", has no tooltip, and can be added as a
      drop the same way. A whispered `!sr` that fits nothing is not
      added by itself: it waits at the top of Reserves with an **Add as
      typed** button for ten minutes, in case it was a typo. A typed
      hard reserve also holds when the real item is later added as a
      drop under the same name.
    - **Announce** posts one line in raid or party chat: that soft
      reserves are open, how many each, and to whisper you `!sr` and the
      item (it also turns on Take !sr); or, once locked, that reserves
      are locked. **Post list** posts every reserve, each item with who
      reserved it, in up to 8 lines. Anyone in the crew can click either,
      whenever they like; nothing is posted by itself.
    - **Remove** on a line, or Alt-click anywhere on it, takes that reserve
      off.
    - **Lock** stops adding, removing or importing reserves for the whole
      crew. **Lock** and **Unlock** announce the change in raid or party
      chat. These posts, **Announce** and **Post list** show how long ago
      reserves last changed. Rolls still work while locked. After unlocking,
      click **Take !sr** to collect picks by whisper again.
    The list shows who still has to pick and items more than one player
    wants.
  - **Drops & rolls:** the **Next:** line at the top of the list says
    what to click. The first button row is the drop and its roll, the
    second is who gets it. **Last loot > Add all** puts everything from the last corpse on the list in one click (safe to click again: a copy already added from that loot is not added twice and one you removed stays out; anything whose boss it can't tell is left for you to add). **Remove drop** takes a drop added by mistake off the list for the whole crew; History then says how many were removed, and **Show** there lets you **Reopen** one. **Timer** (30 seconds to 5 minutes, 3 minutes unless you change it, yours only: crew mates set their own) sets how long players can roll, and the roll announcement says it. **Last loot** lists the rare and better items from
    the last corpse you looted; pick one (or a boss and item) and click
    **Add drop**, once per copy. A single waiting drop is selected by
    itself; with several, click **Select** or anywhere on the drop's
    line. **Start roll** announces the item and
    roll rules in raid or party chat, then watches chat until the
    Timer runs out: `/roll 100` is main spec, `/roll 99` is off spec, main spec
    beats off spec, a player's first roll counts. On a reserved item only
    the players who soft reserved it can roll. **Remind** repeats the
    request. A tie turns the button into **Reroll**, which announces a
    new round for the tied players. When the Timer's time
    is up no more rolls are taken, but the ones made stay until you
    click **Award** (highest roll), **Reroll** or **Stop roll**. Type a
    roll chat missed in the box next to **Add roll** (pick the **Player** first) before the time is up. Outside a roll, pick a
    **Player** and click **Award** to give it without a roll (a hard reserved drop fills in its player by itself);
    **Disenchant** and **Unclaimed** close a drop nobody won. Each asks
    first. A wrong saved result can be taken off again with **Reopen** on History. If a crew mate saves a
    result for the drop you are rolling on, your roll stops and chat says
    so. If a crew mate already added the same drop, Add drop tells you
    once; click it again if a second one really dropped.
  - **History:** every drop and result for the last ten raids, with a
    search box and who saved each result. **Delete** on a line takes that drop out of History for good, after asking: for the raid plan you hold your whole crew gets it (a crew mate on an older version still sees it as "Deleted" and can reopen it), for an older raid it is deleted on this PC only. Player names on the Loot page are in class colour when the class is known. For the raid that is running, **Reopen** on a line takes its saved result off again for the whole crew (it asks first, stop any running roll before): the drop goes back to **Drops & rolls** to roll or give again, and each crew mate gets a note in their own chat window saying who reopened it and what the result was (nothing is posted in raid or party chat). It doesn't take the item back, and an ended raid can't be reopened. **Select** on a line with no result jumps to that drop. A crew mate who was offline
    catches up by themselves when they come back; **Sync with crew**
    compares lists right away if one looks behind.
  - **Import / Export:** paste soft reserves from a sheet, one per line
    as `ItemId,Name` (a first line naming the columns is fine), or copy
    yours out. If one line is wrong nothing is added. Typed items have
    no number, so they are left out of the copy.
  - `/poogey loot test` opens **Drops & rolls** with a sample drop.
    Click **Start roll** and **Simulate** to roll for eligible fake
    players. You can use **Add roll** first to give someone a specific
    roll. To force a tie, Shift-click **Simulate** on a fresh round,
    then click **Reroll** and **Simulate**. Click **Award** and **Save**
    to see the result in **History**. Practice ignores chat and previews
    roll and lock announcements privately. `/poogey loot test off`
    discards practice results. The raid and loot tests end separately.
- **Settings:** the **Settings** tab of the main window (`/poogey settings`,
  the **Settings** button in Conversations, or Interface Options > AddOns >
  Poogey Tools, which has a button that opens it). Pick a section on the
  left; it opens on the one you used last. You can click checkbox labels
  too. The top line shows the settings for history, automatic crew
  membership and sharing recruiting text.
  - **Your messages:** what each button whispers, one row per button in the
    this order (Got you, Ask, Mats + tip, Crusader price, Tip,
    Thanks, Heads-up, Shout-out). Hover a name for what it
    does and what a blank box means. Press Enter (or click away) to save;
    Escape puts back what was saved. A tick box switches the automatic
    shout-out off.
  - **Breaks:** the short and long break messages, auto-replies and minutes.
  - **Board:** watch, buyer and ignore words, the repeat-poster filter
    (with who's hidden and **Unhide**), blocked players, how long posts
    stay, and **Default word lists**.
  - **Automatic:** auto-invite, auto-decline, the star reminder and the
    regulars cheers.
  - **Alerts and sounds:** sounds while working, cooldown alerts, the
    Cooldowns ready box (with buttons to show it again and to bring back
    cooldowns you hid), cheap consumables and the update notice.
  - **Windows:** the enchant popup and where it sits, the mats helper, the
    floating gold-per-hour window and the disenchant tooltip lines. Also
    Conversations: Compact layout and account-wide whisper history.
  - **Raid crew:** your crew's names, whether group members with the addon
    join by themselves, whether to share everyone you whisper, whether to
    use your crew's whisper wording during a raid plan, and whether
    someone you offered a spot is invited when they say yes.
  - **Characters:** the **Watched factions** the Rep view shows, **All
    factions**, and hide or delete characters.
  - **Accounts & tools:** a button for each odd job. Link, sync or unlink
    your other account; PC sync status; check for updates; copy keybinds,
    accept them or put the old ones back; reset the game windows you
    dragged; list or forget the names the Recipe sender learned; read your
    enchants again; and the bug-report buttons (Lua errors, debug info,
    last trade). Answers show in chat, and anything that erases or replaces
    something asks first.

## Look

The windows are near-black and solid, with thin edges and white headings, to
sit next to an atrocityUI setup. Yellow, green and red are kept for things that
mean something (waiting, new, on break). If atrocityEssentials is installed,
Poogey Tools also uses its flat buttons, font and accent colour; without it,
buttons and window borders keep the standard Blizzard look.

## Two WoW accounts

WoW saves addon data per account, so each account only sees its own
characters until you link them. Linking works when both accounts are logged
in on the **same realm and faction** — no party needed.

1. Log in on both accounts.
2. On one of them, type `/poogey link <name of the character on the other account>`.
3. Accept the popup on the other account.

The first sync sends every character and can take up to a minute. After
that, whenever both accounts are online they find each other automatically
(about 10 seconds after login), swap anything new, and keep each other
updated live. Data synced earlier stays visible when the other account is
offline. Banks and bags (Bank view), the Demand and Sales views' history and your regulars are shared the same way; the
first time, sending all of it can take a few minutes in the background
(Sales sends the newest 30 days at a time; older days follow at the next
sync).

Mixed versions still sync characters, but newer features (Sales history,
regular customers, keybind copying) are only shared once both accounts run
the same version, so update both. AltLedger and Poogey Tools don't talk to
each other.

### Two PCs

Each PC keeps its own copy of the addon's saved data, so a new PC starts
with no characters and no link. Link once from the new PC: log in there,
have your other account online, and type `/poogey link <character on the
other account>`. The other account then passes on every character it
knows about, including alts you've never logged in to on the new PC
(and they pass yours along the other way). Each pairing of account and PC
needs one link, so with two accounts on two PCs you may link up to four
times; each is a one-time step.

The character you're logged in to is never overwritten. An alt you've
played on both PCs takes its gold, level, reputations and cooldowns from
whichever PC played it last; its gold history stays per PC. Passing
characters along this way needs this version on the installs involved;
older ones still sync their own characters.

#### PC sync: all your data on every PC, even when they're never on together

The in-game sync needs both installs online at once. PC sync keeps **all**
your Poogey Tools saved data (characters, bags and bank, Demand, Sales,
chats, the ledger, regulars, settings) the same on your PCs through a
shared folder instead (your OneDrive, by default:
`OneDrive\PoogeyTools PC Sync`). It works outside the game and needs this
folder to be a git checkout updated with `Update-PoogeyTools.bat` (or at
least to have `PCSync.ps1`, `PCSync.vbs` and `Set-Up-PC-Sync.bat` in it).

1. On each PC, double-click `Set-Up-PC-Sync.bat` in the PoogeyTools folder
   and pick **1**. It turns on a hidden background job that syncs the moment
   WoW starts (however you start it, Battle.net included) and as soon as it
   closes, plus every 5 minutes. It also starts OneDrive if it isn't running.
2. Also run `Set-Up-Auto-Update.bat` and pick **1** on each PC, so the addon
   itself stays on the newest build too (it also updates when WoW starts).
3. The first time, fully restart WoW (a /reload can't load the new files).

How it works, for each WoW account folder, only while WoW is closed or has
just started (WoW reads the file when you enter the world with a character,
not before):

- After you quit WoW, the job sends that PC's saved data to the shared
  folder right away. Leave the PC on a minute so OneDrive can upload it.
- On the other PC, starting WoW takes the newest data in first, as long as
  OneDrive there has downloaded it (give OneDrive a moment after the PC wakes
  up). Wait on the login screen a few seconds before picking a character.
- The first sync on a PC takes the shared data (from the PC that synced
  first), and the addon merges that PC's older data in when you next log in
  there (within 14 days): its own characters come back whole (chats, ledger, gold history,
  recipes), plus bags, Demand and Sales (shown like a linked account's).
  Its regulars and settings are not merged. Chat says "PC sync: got ...".
- Played on both PCs without a sync in between? The newer session's file
  wins. The other's characters are merged back in at the next login on the
  PC that noticed (newer gold, level, reputations, cooldowns and bags; a
  character only it had comes back whole, and new conversations are added).
  That session's Demand, Sales and regulars, and new lines in conversations
  both had, stay only in its backup.
- Nothing is deleted: a file that gets replaced is backed up in
  `_forever_\PoogeyTools Backups\<account>` first. Everyday updates keep
  the last 30; first-sync and clash backups stay in `Kept` for good.
- It only ever touches Poogey Tools' own file (`SavedVariables\PoogeyTools.lua`).
- Not OneDrive? Pick **3** and type a folder both PCs can reach: a shared
  folder on another computer at home (such as `\\10.0.0.192\PoogeyTools Sync`
  on a Mac mini; open it once in File Explorer and tick *Remember my
  credentials*), Dropbox or Google Drive. Use the same folder on both PCs.
  When that computer is asleep or off, syncing waits and tries again later.
  Pick **4** to turn the background job off.
- `/poogey pcsync` shows what was merged in and any problem.

### Same keybinds on both accounts

To copy your keybinds from one account to the other, log in on both (linked,
same realm and faction) and type `/poogey keybinds send` on the account whose
keys are set up the way you like. The other account gets a popup asking
whether to copy them; nothing changes until you accept it there (or type
`/poogey keybinds accept`). If you're in combat it waits until you're out.

Every bound key is copied: Key Bindings screen commands, action bar keys,
and keys bound to spells, macros or an action bar addon. They replace the
keybinds that character uses now: the account-wide ones, or its own if it
has "Character Specific Key Bindings" ticked. Other characters on that
account that use the account-wide keybinds get them too.

Changed your mind? `/poogey keybinds undo` puts back the keybinds from
before the copy (type it again to swap back). It only remembers one step.
Copying only happens when you type the command, never by itself.

## Updating

Poogey Tools tells you when a newer version is out: one line in chat, and
a gold **Update!** note in the top-left corner of the main window
(click it for the details). It finds out from your linked account, which
sends its version every time the accounts sync, and from other Poogey
Tools users in your guild or group (hidden addon messages, nothing shows
in chat). From your linked account any newer build counts, even untested
code from the `live` branch; from other players only a higher version
number does. Your linked account needs this version or newer before it can
tell you about the next one, so update it by hand once. Turn the notice
off on the Settings tab.

To update a PC whose PoogeyTools folder is a git checkout (yours are),
double-click **Update-PoogeyTools.bat** in the addon folder
(`_forever_\Interface\AddOns\PoogeyTools`). The game can stay open. It
pulls the newest code, lists what changed, and tells you to `/reload`, or
to fully restart WoW when the update adds new files (the game only reads
those at start-up). It never forces anything: if files in the folder were
edited by hand it stops and says so, changing nothing. Without Git for
Windows (`winget install --id Git.Git -e`), or in a folder that isn't a
git checkout, it opens the download page instead. Installs from WowUp or a
zip update the usual way.

### Automatic updates

To stop updating by hand, double-click **Set-Up-Auto-Update.bat** in the
addon folder once on each PC and pick **1**. From then on:

- The PC pulls the newest build from GitHub every 15 minutes and when you
  sign in to Windows, silently in the background. The new code loads at
  your next `/reload` or login; the in-game **Update!** note is a handy
  reminder when your other account is already ahead.
- A **Play WoW** shortcut on your desktop updates Poogey Tools first (it
  gives up within a minute without internet), then opens
  Battle.net to play. If you already have your own "Play WoW" shortcut, it
  is called "Play WoW (Poogey Tools)" instead.
- It skips updating while files in the folder have uncommitted changes
  (work in progress), and picks up again once they're committed.
- While WoW is open it still updates the code, but an update that adds new
  files waits until you close the game, since those need a full restart.
- Like the updater, it never forces anything and only touches the addon
  folder, never your saved data (WTF). If it can't update cleanly it
  changes nothing. What it did is in **AutoUpdate.log** in the addon folder.

Pick **2** to update right now, or **3** to turn it off and remove the
shortcut.

## Reporting bugs

When Poogey Tools hits a Lua error you get a red line in chat. Type
`/poogey errors` (or click **Show Lua errors** in the Guide's *Reporting
bugs* topic) to open a window with every Poogey Tools error as plain
text: the error, where it happened (stack), how many times, when, and
your version, build and client. Click **Select all**, press Ctrl+C and
paste it into your message. Only Poogey Tools errors are listed, newest
first.

With BugSack (!BugGrabber) installed the list comes from BugSack, and
**Earlier sessions** also shows errors from before your last `/reload`.
Without it, Poogey Tools catches its own errors, kept until you
`/reload`. **Locals** (BugSack only) adds the values the code was working
with; it can hold player names and whispers, so it's off by default.
**Clear** hides the errors listed now so the next report only
has new ones; it never deletes anything from BugSack.

## Commands

These are the ones worth knowing. Nearly everything else has a button.

| Command | What it does |
|---|---|
| `/poogey` | Open or close the window |
| `/poogey in` | Clock in and open Conversations, your trade window |
| `/poogey out` | Clock out and close the Conversations window |
| `/ptrade [name]` (or `/poogey trade`) | Bring up Conversations, your trade window (on that player, if you name one). Never closes it |
| `/poogey de` (or `/poogey disenchant`) | Open or close the Disenchant window |
| `/poogey raid` | Open Raid Builder. Use `/poogey raid status` for a summary in chat. Plan commands include `bd\|hyjal\|ony [time]`, `time`, `note`, `end` (guests leave only), `coming\|maybe\|no\|clear <name>`, `with <names>`, `alone <name>`, `sr 0\|1\|2\|3`, `hr <text>\|clear`, `slots <tanks> <heals> <dps>\|reset`, `need <class> [class]\|off <class>\|clear`, `groups [suggest [all]\|move\|<name> <number>]`, `offer\|join <text>`, `shared on\|off`, `ad <text>`, `post [now]`, `channel <n>`, `archive\|restore <name>`, `names`, `name <first> <last>`, `setclass <name> <class>`, `lookup <name>` (one /who for their class), `test [off]` (made-up players to try the screens). Poogey Raid: `/praid raid ...` |
| `/poogey raidmode` | Turn raid mode on or off (potion and rune cooldowns, missing consumable buffs, and how the group is doing on a boss) |
| `/poogey settings` | Open Settings: everything you can change, and a button for each odd job |
| `/poogey help [all]` | List the everyday commands in chat (`all`: every command) |

### More commands

You rarely need these: nearly all do something a tab or a button also does
(many are in **Settings > Accounts & tools**). They still work when typed, in a
macro or on a key, and `/poogey help all` lists them. A few also answer to a
second name: `config` for `settings`, `ty` for `thanks`, `brb` for `break`,
`kb` for `keybinds`, `disenchant` for `de`.

| Command | What it does |
|---|---|
| `/poogey guide [topic]` | Open the Guide tab (how every feature works), optionally on a topic |
| `/poogey gold` | Print gold on every character |
| `/poogey book [search]` | Open the Recipes view on the Characters tab (Enchanting recipes you have, are missing, where to get them and whether they can be bought), optionally searching |
| `/poogey bank [search]` | Open the Bank view on the Characters tab (every character's bank and bags), optionally searching |
| `/poogey consumables` | Open the Consumables tab (what to bring, how many you have, and what's cheap now) |
| `/poogey work` | Clock in or out (same as the Clock in button) |
| `/poogey resetwindows` | Put the game's trade and Enchanting windows back where the game normally puts them (after you dragged them) |
| `/poogey star` | Show how to put the star raid marker on yourself (key binding or macro) |
| `/poogey adforget` | Forget this character's enchants and Recipes checklist (if you dropped Enchanting) |
| `/poogey demand [reset]` | Open the Demand view on the Sales tab (`reset`, typed twice: erase its history) |
| `/poogey sales [reset]` | Open the Sales tab (`reset`, typed twice: erase its history) |
| `/poogey regulars` | Open your repeat customers (the Customers view on the Sales tab) |
| `/poogey ready` | Post your party heads-up (get your mats ready) to party chat |
| `/poogey cru [name]` | Whisper your Crusader price message to that player (no name: your target) |
| `/poogey chats [name]` | Open or close the Conversations window (on that player, if you name one) |
| `/poogey chats min` | Shrink Conversations to a small faint bar (still clocked in), or bring it back; also a key binding |
| `/poogey thanks [name]` (or `ty`) | Thanks for the person picked in Conversations (or named): thank-you whisper (once per person), done, into the Archive; also a key binding |
| `/poogey recipe [name]` | Open Conversations on that player (no name: your target), with the Recipe sender built in |
| `/poogey aliases [clear [name]]` | List the recipe names the Recipe sender learned; `clear` forgets all, `clear <name>` one |
| `/poogey block [name]` / `unblock <name>` | Hide a player from the Board (no name: list) |
| `/poogey group [clear]` | Older shortcut for `/poogey raid`. Use `/poogey group clear` to empty Find people. |
| `/poogey loot [test\|test off]` | Open Loot for reserves, drops, rolls and history. Use `test` to simulate rolls and `test off` to leave practice. |
| `!srs`, `!mysr`, `!srs Name` (whisper) | Ask for all soft reserves, your own or another player's. The recipient clicks Reply in Loot. |
| `/poogey crew` | Your raid crew: `add <first last>` (use their last name too: the server only finds players by full name), `remove <name>`, `share on\|off`, `text on\|off` (share the words of recruiting whispers), `group on\|off` (group members with the addon join by themselves), `msg <name> = <text>` (crew messages), `name <name>` (name the crew for everyone), `clear` (forget who you whispered). Poogey Raid: same words after `/praid` |
| `/poogey gph pause` / `resume` / `reset` | Long break / back to work (also pauses auto-decline and auto-invite), resume only, or restart the gold count (stays paused if it was) |
| `/poogey break [long]` (or `brb`) | The Break button (also a key binding): a short break (tell your group, go /afk, pause work), or with `long` a long one (pause work, /dnd); again when you're back |
| `/poogey rep [faction]` | Print a faction (or all watched ones) across alts |
| `/poogey watch <faction>` / `unwatch <faction>` | Choose Rep view factions |
| `/poogey cd` | Print every character's craft cooldowns |
| `/poogey cdclear <recipe>` | Stop tracking a cooldown on this character |
| `/poogey cdbox [reset\|unhide]` | Show the Cooldowns ready box again; `reset` moves it back to the top, `unhide` brings back lines you right-clicked away |
| `/poogey rescan` | Re-read this character's reputation now |
| `/poogey delete <Realm-Name>` | Remove a character's saved data |
| `/poogey link [character]` | Link with your other account (no name: show links) |
| `/poogey sync` | Look for your linked account now |
| `/poogey keybinds send` / `accept` / `undo` (or `/poogey kb ...`) | Copy your keybinds to your linked account, accept a copy, or undo the last one |
| `/poogey unlink` | Stop syncing (already-synced characters stay) |
| `/poogey pcsync [forget]` | PC sync status: what was merged in from backups (`forget`: hide Demand and Sales merged that way) |
| `/poogey version` | Show the addon version and build |
| `/poogey update` | Show your version, the newest one seen, and how to update |
| `/poogey debug` | Print diagnostic info for bug reports |
| `/poogey errors` | Show Poogey Tools Lua errors as text you can copy into a bug report |
| `/poogey tradelog` | Show what the Trades list captured on your last trade (if items are missing from it) |

## Known limits

- Trade with someone outside your group finds them by their full name and
  only when they're near you. If they aren't found, your target is cleared.
  Trade doesn't work in combat.
- Raid plan spec asks ("LF Resto Shaman") need every crew mate on a build
  that has them. A crew mate on an older build sees it as any Shaman, and
  while anyone in the crew is on an older build a spec ask can turn back
  into any Shaman for everyone.
- Raid loot: if a roll starts too soon after another post, it still
  takes rolls. Wait four seconds between posts and click **Remind**
  to retry. **Lock** or **Unlock** clicked within four seconds of
  another post still changes the lock but isn't announced. A saved result can only be changed by reopening it on History while the plan is running. Changes travel only
  between crew mates who are online (in your group with the addon, or added by each other); someone your
  friend saved but you didn't gets your changes through that friend, the next time that friend's list syncs.
  When the plan is ended or switched to another raid, the loot screen
  stops taking changes for that raid (History keeps it). Two crew mates
  can reserve clashing things at the same moment (two hard reserves on
  one item): the Reserves list marks it and rolls on that item wait until
  one is removed.
  The boss loot lists cover the Phase 1 raids; any other item can be
  Shift-clicked in or typed by name. Typed names (in the item box and in
  `!sr` whispers) are matched in your own game language, against the
  raid's loot list only, and for a few seconds after you first open the
  list the names are still loading: a whisper then gets "ask them to
  whisper again". A typed item is plain text: two different spellings
  are two different items. A crew mate on an older build doesn't get
  typed items or the lock, and an older build on your other PC drops
  typed items from the saved list: update every PC before using them. Rolls are read from chat by whoever clicked
  Start roll, so a roll made while they were loading is missed: add it
  by hand before the timer ends. Drop numbers ("Drop 3") are each player's own and can
  differ between crew mates; the boss and item are the same. Everyone
  needs the same Poogey Tools version for loot to sync.
- Raid crew: crew mates are matched by first name ("Kel", "Kel-Surname"
  and "Kel Surname" are the same person), so two players with the
  same first name and different surnames look like one person. Outside a
  group, each character a friend plays has to be added.
- Raid plan: outside a group, only crew you added by name see and change
  it, and changes go only between people who added each other. So everyone
  in the crew should add everyone else, or some won't see a change. Group
  members running the addon share it only while you're grouped.

- PC sync: if you play on both PCs without a sync in between, the older
  session's Demand, Sales, regulars and chats on shared characters stay only
  in its backup (`_forever_\PoogeyTools Backups`). Settings and window
  positions are the same on both PCs.
- The "thank-you whisper doesn't re-add them" check is forgotten on
  /reload: a "ty" right after a reload puts them back on Requests.
- Leveling view: the number of crafts is an average, worked out from when a
  recipe turns yellow and grey, so with bad luck you need more. Costs use
  the cheapest auction price for every item (or the usual one when today's
  is a lone bargain), so a big purchase costs more. What you could sell the
  results for isn't counted. Recipes that need a price it hasn't seen are
  left out, and so are long-cooldown ones. Specialization recipes and other
  special ones only count if you know them. Trainer prices and vendor
  recipes are from Wowhead's WoW Forever lists (Dec 2026); it doesn't say
  which vendor. No Mining: its skill comes from ore veins. Only the
  character you're playing, and routes aren't synced.
- Recipes view: the recipe list is a snapshot of Wowhead's WoW Forever
  database from Dec 2026 (names, skill and where each comes from). A few
  sources weren't known there yet (they show "Not known yet"), drops name
  only the main mobs, and Blizzard can move things in later patches. A
  recipe whose name differs in game shows as missing (right-click to hide it).
  English recipe names only. Only characters played on this PC/account
  show. Your other account's enchanters aren't synced. The AH price needs Auctionator and is from your last scan. It only ever adds
  recipes it reads; `/poogey adforget` clears a character that dropped
  Enchanting.
- Consumables tab: only Priests have a list so far, taken from guides in
  December 2026. Prices need Auctionator, and a price is only judged with
  one from the last 2 days plus 4 earlier days with a price. Each of your
  accounts has its own scans. Price now is the single cheapest listing, so
  check how many there are at that price. Mail isn't counted.
- Raid logs: only pulls logged on this PC, by a character of yours, and they
  aren't shared with your other PC or account. No graphs, buffs, casts, gear
  or other people's reports: use the website for those. The last 10 nights
  (and every boss's best and newest kill) keep all abilities, older pulls
  only everyone's totals. Results stay after you delete old log files. Updating from a release zip empties the view until you run
  `Get-Raid-Logs.bat` again. Numbers can differ a little from the game's own meter and
  from Warcraft Logs.
- Bank view: a bank is only saved when you open it on that character, so
  it shows what was there then. Mail, the keyring and equipped items
  aren't counted. Items with random bonuses ("of the Monkey", "of the
  Bear") count as one item. AH value counts soulbound items too. Your
  other account or PC only shares its banks once it runs this version.
  Items your PC hasn't seen yet show as "item #1234" for a moment while
  the game loads their names (searching by name finds them after that).

- Error report (`/poogey errors`): only Poogey Tools errors are listed.
  Without BugSack they're forgotten on `/reload`, and errors from before
  the addon finished loading can be missed. *Locals* can contain player
  names and whispers: check before pasting them somewhere public.
- Opening your chat box: on this client an addon that opens the game's chat
  box (to start a whisper, or /p) breaks it later in dungeons, with "Secret
  values" errors. So clicking a name outside Conversations opens the
  Conversations window, which has its own reply box, and clicking a name
  elsewhere (or the Party chat box for /p) opens a small chat bar of the
  addon's own under your chat window
  instead: type, press Enter to send, Escape to close. It has no /commands,
  name autocomplete or chat history; shift-clicked recipe and item links do
  work.
- Conversations: only whispers from when the addon is loaded are recorded
  (and only on the character that got them, not your other account).
  Battle.net whispers aren't included. Party chat in it isn't saved: a
  /reload clears it. Saved whispers end up in your SavedVariables file
  (and in OneDrive if you use PC sync); untick **Keep whisper history** (Settings tab) if you'd
  rather not keep them.
- Raid Builder tab: it reads English chat only, and its roles and dungeons are
  guesses from words like "tank", "heals", "brd". Kill history can't be
  read on this client (no achievements). Group Finder listings only show
  if your client has the game's Group Finder (`/poogey debug` says). GearScore only shows when TacoTip
  or GearScoreLite has already inspected that player; the addon doesn't
  inspect anyone itself. While you're working trade with auto-decline on,
  only the player you whispered from the Raid Builder tab gets through: an invite
  from someone else in their group is still declined.
- Disenchant results on tooltips come from the classic-era disenchant tables
  (warcraft.wiki.gg, by item level), not from what this server really drops.
  Items far above classic item levels show nothing. A few armor and weapons
  can't be disenchanted at all and the tooltip can't tell. Mat names show in
  English until the game has loaded that mat. Auctionator's own "Disenchant"
  tooltip line, if you turned it on, is separate.
- Disenchanting: gear you've worn is only known since the Dec 24, 2026 update, so
  right-click older swap gear to never disenchant it, or put it on once.
- Disenchanting: only your bags are scanned (not the bank). The run is kept
  in memory, so a `/reload` starts a new one. Only disenchants made with the
  button count toward the items side; the mats count from any disenchant.
  If the game can't say where loot came from, looting a mob within a few
  seconds of a disenchant may be counted as mats.
  The window closes in combat and comes back after. Outfitter sets are read
  from its saved data on a best-effort basis; tell me if an item in a set
  still shows up.

- Update notice: an addon can't update its own files, so the notice only
  tells you; the updater runs outside the game. It only knows what your
  linked account or Poogey Tools users in your guild or group run, and a
  sighting is forgotten after two weeks. After updating, the version number
  shown in game only changes once WoW is fully restarted (the build stamp
  changes on /reload).

- Two PCs: characters are passed along between PCs through your linked
  account. Demand and Sales history only crosses between PCs when both are
  online together, or through PC sync (see Two PCs); Regulars history only
  comes from the install that recorded it. Gold history isn't sent, so a
  character new to this PC shows blank Today / 7 days until it builds up.
  "Played last" goes by each PC's clock, so keep both clocks right.

- Regulars: customers are told apart by name only, so a new character who
  takes an old customer's name inherits their visits (Alt-click them in
  the Customers list to remove them). A customer served by both your
  accounts within 2 hours counts as a visit on each. "Back!" is forgotten
  after a `/reload`. Taking someone off the list on one account doesn't
  remove them on the other. If your other account still runs 2.7.0 or
  older, Sales history, regular customers and keybind copying aren't shared
  until both are updated (characters still sync).

- Party chat (the **Party** entry in Conversations) isn't saved: it keeps the last 50 lines and a
  `/reload` or logout clears it.

- Shift-click to send your Enchanting link only works if this game client
  can make profession links. If it can't, Shift-click says so in chat and
  sends nothing (`/poogey debug` shows "profession link API").
- Recipe names are matched in English, so cooldown tracking and the ad's
  `{enchants}` list assume an English client (elsewhere the ad says
  "all enchants").
- Recipes inside a collapsed section of the profession window aren't read.
- Recipe links are saved when you open Enchanting and are shared by every
  character on the account, so an alt can send a link for a recipe it
  doesn't know. If this client can't make recipe links, the recipe goes
  as its mats in plain text (`/poogey debug` > mats line shows which
  link calls exist). Send recipes sends one whisper; recipes that don't
  fit in it are named in chat so you can send them from the Recipe sender.
- A recipe you Shift-click into the game's own chat box doesn't get its mats
  cost added; the addon stays out of that box because touching it can break it in dungeons.
- The age of your AH prices in Conversations counts from when Auctionator started its last full scan,
  so a scan you cancelled counts too. It's for this PC and WoW account. If the
  last scan was clearly at another auction house, it shows how many days old
  this one's prices are (Auctionator keeps only the day of each price).
- Mats costs in the Recipe sender need the Auctionator addon and an auction
  house scan, and your Enchanting window opened once. They don't count mats
  you or the buyer already have. Auctionator keeps only the cheapest price of each item, so
  needing many of one mat can cost a bit more than shown.
- Number search in the Recipe sender reads each recipe's effect text from your
  Enchanting window, or from its saved recipe link when the window gives
  none (the first search of a session does that). Common enchants
  also match the numbers buyers use for them ("9 str") without it.
- Enchant tags are guessed from English words, so they can be wrong ("no
  fiery, just crusader" tags both) or missing (a vague "can u do my
  weapon?"). They can't be edited; they go when the request is removed.
  On non-English clients nothing is ever shown red.
  The **Cru** button follows the same tags, so it only shows when the
  post or whisper says "crusader"; for anyone else right-click the row
  and pick **Crusader price**, or use `/poogey cru`.
- A buyer who wants the same enchant twice (Crusader on two weapons) is
  marked done after the first trade, because their tags can't say "two".
  Click **Reopen** to keep them open; the Demand view still counts both.
- Demand counts whispers and enchants given any time, but hours only while
  you're working trade. Given enchants are matched to enchant recipe names in English
  ("Enchant Boots - ..."); only ones that match count on the Demand view,
  anything else is just shown on the Requests row. Ad ranking learns from
  given enchants even with Record unticked. An older version on your other account
  ignores the given counts it receives (it still gets the asks). A week starts at
  midnight on Tuesday, your computer's time (not the server's reset hour);
  the Sales view's weeks start the same way.
  Buyers are stored by name without their realm, so two buyers with the
  same name on different realms count as one. Demand uses
  the same English enchant guesses as the tags, so a vague or unusual
  request can be missed or land on the wrong enchant.
- Sales counts time and trade gold only while you're working trade and
  not paused. Time is logged once a minute, so the last minute before a
  crash can be missed. Hours use your computer's clock. Trade gold is read
  from the trade window, so a tip sent by mail doesn't count. Services are
  guessed: a trade counts as Portals only if you cast a mage portal within
  5 minutes before or 3 minutes after it (a /reload in between forgets the
  "after" link), and only the classic city portals (or spells named
  "Portal: ..." in English) are recognised. Food & water knows the classic
  conjured foods and waters (or anything named "Conjured ..." in English).
  Top sellers groups a buyer's trades into one job only within 15 minutes, and a
  /reload in the middle of a job splits it. Free food or water counts as a
  job that paid nothing. Top sellers matches asks to sales by recipe name,
  so an enchant the trade window named differently shows as two rows.
- The mats panel hangs below the trade window (or below the enchant popup,
  wherever that is), so on a small screen with a tall popup its bottom can
  run off the screen.
- Beside Conversations, the popup only steers clear of your
  Enchanting window, so it can cover other windows there (such as a docked
  Recipe sender). Drag Conversations, or switch the popup back under
  the trade window on the Settings tab.
- The enchant popup matches recipe names in English ("Enchant Boots -
  ..."), shows at most 8 enchants, and only works for boots, bracers,
  gloves, chest, cloak, shield, weapons, necklaces and held-in-off-hand
  items. Under the trade window it's placed when the trade
  changes, so if another window pushes the trade window aside, the popup
  catches up at the next change. Beside Conversations it jumps back
  next to it when you let go after moving or resizing that window.
- On the **Recipes** tab, a long search list or a full basket hangs a bit below
  the Conversations window while it's open. Low on the screen it lists fewer matches.
- Mats counts are your bags only, not the bank. An item the game hasn't
  loaded yet may be counted by name (marked `*`) and can read 0. Mats and
  the helper's suggestions rely on English recipe names too.
- Cooldown times use your computer's clock. If you change the clock,
  reopen each crafter's profession window to correct them.
- Raid mode: the game hides your buffs from addons during combat. There it
  counts on from what it saw before the fight, and adds an elixir, flask or
  oil when you use one. A buff that's removed early in a fight still shows
  until the fight ends, and after a /reload in combat it can't show buffs
  until then (a grey line says so).
- Raid mode on a boss: the numbers are the game's own damage meter. During
  combat addons may show them but not calculate with them, so the exact
  comparison only comes when combat ends. If you go straight on into other
  mobs, a pull can end without numbers; then only the time counts. After a
  /reload in a fight the panel waits for the next pull. A hunter's Feign
  Death is left out of the deaths, but one can slip
  through, and a hunter who really dies within a few seconds of feigning can
  be missed. Bests and raid lockouts aren't shared with
  your other account yet.
- Group window: who's under their usual only shows once combat ends, because
  the game keeps the numbers secret until then. It needs an earlier kill of
  that boss with the player in it. It only follows bosses, not trash, and
  Escape doesn't close it. It can't see consumables or gear of others.
- Addons can't set raid markers on this client, so the star is never put
  on automatically: the addon only reminds you, and the key binding or
  the `/click` macro from `/poogey star` sets it (not during a `/reload` in
  combat until the fight ends).
- Auto-invite looks at whole words in short whispers (30 letters or less),
  so "inv?" works but "can you send me an invite to your guild" doesn't.
  It skips whispers with "no" or "don't" in them, but it can't read
  meaning: "can I inv you?" still gets an invite.
  If the game ever refuses an addon invite, you'll see its "addon blocked"
  message once and auto-invite stays off until you /reload; Ctrl-click
  a name still invites.
- Join requests are read one at a time, the way the game's popup shows
  them: if several people ask at once, the next one reaches Requests after
  you answer the popup in front of it.
- Realm transfers create a new record. Delete the old one in settings.
- WoW Forever gives the character's last name where other clients give the
  realm, so the addon shows "First Last" and has no realm column. Saved
  data still files characters as "Last-First" (you'll see that in
  `/poogey delete` and the "rename detected" message), and the "only show
  the current realm" setting is greyed out because it would hide every
  other character. `/poogey debug` shows what the game reports ("names").
  The addon spots this once you have characters with two different last
  names; until then (one character, or all sharing a last name) it shows
  first names only.
- Keybind copying: keys bound to an addon or macro that the other account
  doesn't have are skipped (you're told how many). Characters with their own
  "Character Specific" keybinds only change when you accept on that
  character. Close the Key Bindings window before accepting. Mac and PC
  modifier keys differ, and only common keys are checked (letters, numbers,
  F1-F24, numpad, mouse buttons 1-31 and the wheel, with Shift/Ctrl/Alt), plus
  any key the Key Bindings screen lists. Undo remembers one step, so
  accepting a second copy replaces the backup of your original keys.

## Development

- Saved data lives in `WTF\Account\<ACCOUNT>\SavedVariables\PoogeyTools.lua`.
- Changing the saved data layout: bump `ns.DB_VERSION` in `Core.lua` and add
  a `migrations[n]` function that upgrades version n-1 data.
- **Between releases**, every finished change goes to the `live` branch on
  GitHub, so any PC can get it: in the AddOns\PoogeyTools folder (a git
  checkout) run `git pull` on `live`, or download `live` as a zip from
  GitHub. It may hold changes that haven't been tested in game yet.
- **Releases publish themselves.** To share a new version: bump
  `## Version:` in the .toc, write what changed in `RELEASE_NOTES.md` (it
  must mention the new version number), and merge to `main`. GitHub then
  builds `PoogeyTools-<version>.zip` and `release.json`, tags `v<version>`
  and publishes the release (`.github/workflows/release.yml`). A version
  that's already released is skipped. `package.ps1` still builds the same
  zip on your PC if you want one by hand. Updating an install means
  closing WoW and unzipping over the old folder (saved data isn't in the
  zip, so nothing is lost); WowUp users just click Update.
