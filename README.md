# Poogey Tools

Poogey's toolbox for WoW Forever: gold across your alts, reputation, craft
cooldowns (Mooncloth, alchemy transmutes, the Salt Shaker), a gold-per-hour
tracker, and syncing between two accounts. Formerly called AltLedger.

An addon can only read the character you're logged in on, so each alt's data
is saved when you play it. Log in each character once after installing.

## Install (any PC)

1. Close WoW.
2. Unzip `PoogeyTools-<version>.zip` into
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
  Tabs for Gold, Reputation, Cooldowns and Trade. Drag the title to move,
  the bottom-right corner to resize (both remembered); Escape closes it.
- **Gold tab:** each character's gold, plus how much it changed **Today**
  (since the end of yesterday) and over the last **7 days**, in green for
  gains and red for losses. The day you install this version, "Today" counts
  from each character's last logout; "7 days" fills in once a character has a
  week of history (or was last seen over a week ago). Characters from a
  linked account only update when a sync comes in.
- **Cooldowns:** open each crafter's profession window once so the addon can
  see their recipes. After that, crafting updates the timer immediately.
- **Reputation tab:** tracks the main rep grinds out of the box: Argent Dawn,
  Timbermaw Hold, Cenarion Circle, Thorium Brotherhood, Zandalar Tribe,
  Brood of Nozdormu, Hydraxian Waterlords, Shen'dralar, Wintersaber Trainers,
  and the battleground factions. A faction only shows once at least one of
  your characters has met it. Add others with `/poogey watch <faction>` (part of
  the name is enough) and remove any with `/poogey unwatch <faction>`.
  Tick **All factions** on the tab (or in settings) to instead list
  every faction any character has met, grouped like the reputation screen.
- **Alerts:** a chat summary of ready cooldowns at login, plus an on-screen
  alert when one finishes while you play.
- **Trade tab (working trade / enchanting):** press **Start working** (or
  `/poogey work`) when you sit down to sell enchants. Until you stop:
  - **Gold per hour** runs for the character you're playing: time, net and
    gold per hour at the top, plus a small floating window. Every money
    change counts (tips, mats bought, repairs), so **Pause** for errands. It
    survives `/reload` and relogs without counting offline time.
  - The **Board** view shows two lists at once, so you never switch tabs:
    **Requests** on top and the chat **Board** below. Requests takes up to
    half the space (shrinking to one line when nobody has whispered), and
    each list has its own count and **Clear** button. Anything under a
    minute old shows its age in green.
  - **Board** (bottom) lists posts from any chat channel you're in (Trade,
    LFG, World...) and /say or /yell that contain your watch words, one line
    per player, newest first. Hover for the full message. Posts are forgotten
    after 15 minutes. **Clear** empties it.
  - **Requests** (top) lists everyone who whispers you, and anyone you
    whisper from the Board, with the conversation in the tooltip. **Clear
    done** removes finished ones; when none are finished it becomes **Clear
    all**, which needs a second click within a few seconds. They go new → replied
    → done; a finished trade with them marks them done, or click **Done**,
    which also whispers them your thank-you ("Thanks king and GL!" by
    default; change or blank it under Setup). The thank-you goes out once per
    person. **Reopen** undoes Done, silently. Someone already done who
    whispers again stays done: the message is just added to the conversation.
  - Each row has **Got you**, which whispers your quick reply right away
    (set it under Setup; with none set it just opens a whisper), **Invite**
    and **Remove**. Board rows also
    have **Ask**, which whispers your ask message right away ("Hey! What
    enchant are you looking for?" by default; change it under Setup) for
    vague posts like "LF enchanter", and moves them onto Requests. Hover any
    button to see exactly what it does. Clicking the row itself opens a blank
    whisper to that player (you type and press Enter); **Ctrl-click** the row
    to invite them.
  - **Enchant tags:** rows show what the player asked for, e.g.
    `Crusader, Boots Stam +1` (hover for the full list). Tags come from
    their Board post and from every whisper they send you (never from yours),
    and stay on their request after you start talking, so the ask doesn't
    get lost. Someone can have several (up to 6). A linked formula is
    matched exactly. Shorthand like "+15 agi", "+9 str", "+100 hp" works.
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
    lists (or who puts mats in) opens a small panel next to the trade
    window. It shows the item they want enchanted and each enchant they asked
    for: **ready**, **ready after this trade** (their mats are needed), or
    what's still missing. It also lists up to 5 of your enchants that their
    mats could make, for their item's slot when it can tell. Mats in the
    trade window can't be used until the trade is done, so for those you
    accept, then trade again to enchant. The panel only reads; it never
    casts or trades. Turn it off under Setup.
  - When a group forms while you're working, you get the **star** raid
    marker so customers can spot you. It only happens when you go from solo
    to grouped (once per group), and in a raid it needs leader or assist.
    Only one player can wear the star, so if someone else has it, it moves
    to you. Turn it off under Setup.
  - A sound plays for new posts and whispers, and the tab and floating
    window show how many are new.
  - **Pop out** (top right of the tab) moves Trade into its own resizable
    "Working trade" window with the Board and Ad views; Setup moves to the
    main window's Trade tab meanwhile. Press **Dock** or close the window (X)
    to put it back in the main window.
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
      **Default word lists** under Setup.
    - **Block** on a Board row hides that player for good (`/poogey block`,
      `/poogey unblock`, or edit the list under Setup). Their whispers still
      reach Requests.
    - **Repeat posters:** anyone posting more than 4 times in 15 minutes is
      hidden for the session (the same post in several channels at once
      counts once). Setup shows who and has an Unhide button; turn it off or
      change the number there.
  - **Post ad** (right end of the Board / Ad / Setup row, and on the floating window) posts your ad to
    the Trade channel: **one click, one message**. Nothing is ever posted for
    you; the game only allows Trade posts from a click or key press, and
    automating it breaks Blizzard's rules. After posting, the button counts
    down (3 minutes by default) and, while you're working, a sound plays
    when you can post again (switch it off in the Ad view).
    Shift-click posts early. Hover it to see exactly what will be sent.
    - **Ad** view (next to Board) is where you write it: a big
      text box, buttons to insert `{loc}` and `{enchants}`, a live preview
      with the length (Trade allows 255), the timer and place settings, and
      a list of your enchants to tick or untick.
    - Tick **Also /yell it** in the Ad view to yell the same message to
      players around you (e.g. at the AH) with each click.
    - The ad goes to the Trade channel. If your server trades somewhere
      else, put that channel's name or number (e.g. `World` or `4`) in the
      Ad view's **Post in channel** box. `/poogey debug` lists your channels.
    - `{loc}` in the ad becomes where you are, set in the Ad view as
      `Orgrimmar = Org AH, Undercity = UC AH, ...`. Other zones use the zone name.
    - `{enchants}` becomes your ticked enchants, most requested first, as
      many as fit (8 at most by default). Open your Enchanting window once so
      the addon can read your recipes. The order starts from the usual
      favourites (Crusader, +4 Stats Chest, Minor Speed...) and learns from
      what buyers ask for on the Board ("asked 5x" in the list).
    - Enchants that aren't on the popular list (rare ones like
      Spellblasting) are hidden in the Ad view until you press
      **Show all**. Tick one to add it; ticked rare ones go first.
    - **Hotkey:** Esc > Key Bindings > AddOns > Poogey Tools has
      "Post trade ad" and "Post trade ad now" (skips the timer). Pressing the
      key posts exactly like clicking the button. Or use `/poogey ad` in a
      macro on your action bar.
  - **Setup** holds all of the above (except the ad) plus the quick reply,
    the thank-you whisper, how long posts stay, and the sound and floating
    window switches.
- **Settings:** `/poogey config`, or Interface Options > AddOns > Poogey Tools.
  Toggle alerts, current-realm-only view, and hide or
  delete characters.

## Look

If atrocityEssentials is installed, Poogey Tools uses its skinning (flat dark
windows, its font and accent colour) so it matches the rest of an atrocityUI
setup. Without it, the standard Blizzard look is used.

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
offline.

Both accounts need the same Poogey Tools version to sync: AltLedger and
Poogey Tools don't talk to each other.

### Same key bindings on both accounts

Poogey Tools can keep the Key Bindings screen (which key does what) the
same on both linked accounts. It's off until you turn it on.

1. On **both** accounts: tick "Sync key bindings with my linked account" in
   `/poogey config`, or type `/poogey keys on`.
2. On the account whose bindings you want to keep, type `/poogey keys push`.
   The other account copies them within about 20 seconds (you get a chat
   line). Until the first push, nothing is copied either way.
3. From then on, change a key on either account and the other copies it
   while both are online, or next time both are online. If you changed
   keys on both while apart, the most recent change wins for the whole set.

- Logging in never counts as a change. Only key changes you make while
  it's on (after the first push), a push, or an undo get copied. Turning it
  on can bring in a newer set from the other account straight away.
- Keys you change while it's off count as the newest when you turn it back on.
- Nothing is changed in combat or while the Key Bindings screen (or the
  game's Options) is open. It waits until you're out of combat and the
  screen is closed.
- `/poogey keys undo` puts back the bindings you had before the last
  update from the other account, and sends them to the other account too
  (if it's on). Type it again to switch back.
- `/poogey keys` shows whether it's on, the newest change and whether the
  other account has it on.
- Only key bindings are copied, not which spells are on your action bars.

## Commands

| Command | What it does |
|---|---|
| `/poogey` | Open or close the window |
| `/poogey gold` | Print gold on every character |
| `/poogey work` | Start or stop working trade (gold per hour + chat watching) |
| `/poogey trade` | Open Trade (its own window if popped out) |
| `/poogey ad [now]` | Post your trade ad once (`now`: even if the timer isn't up) |
| `/poogey adforget` | Forget this character's enchants (if you dropped Enchanting) |
| `/poogey block [name]` / `unblock <name>` | Hide a player from the Trade board (no name: list) |
| `/poogey gph pause` / `reset` | Pause/resume or restart the gold count |
| `/poogey rep [faction]` | Print a faction (or all watched ones) across alts |
| `/poogey watch <faction>` / `unwatch <faction>` | Choose Reputation tab factions |
| `/poogey cd` | Print every character's craft cooldowns |
| `/poogey cdclear <recipe>` | Stop tracking a cooldown on this character |
| `/poogey rescan` | Re-read this character's reputation now |
| `/poogey delete <Realm-Name>` | Remove a character's saved data |
| `/poogey link [character]` | Link with your other account (no name: show links) |
| `/poogey sync` | Look for your linked account now |
| `/poogey unlink` | Stop syncing (already-synced characters stay) |
| `/poogey keys` | Key binding sync: show status |
| `/poogey keys on` / `off` | Turn key binding sync on or off for this account |
| `/poogey keys push` | Send this account's key bindings to your other account |
| `/poogey keys undo` | Put back your key bindings from before the last sync update |
| `/poogey config` | Open the settings panel |
| `/poogey version` | Show the addon version |
| `/poogey debug` | Print diagnostic info for bug reports |
| `/poogey help` | List commands |

## Known limits

- Recipe names are matched in English, so cooldown tracking and the ad's
  `{enchants}` list assume an English client (elsewhere the ad says
  "all enchants").
- Recipes inside a collapsed section of the profession window aren't read.
- Enchant tags are guessed from English words, so they can be wrong ("no
  fiery, just crusader" tags both) or missing (a vague "can u do my
  weapon?"). They can't be edited; they go when the request is removed.
  On non-English clients nothing is ever shown red.
- Mats counts are your bags only, not the bank. An item the game hasn't
  loaded yet may be counted by name (marked `*`) and can read 0. Mats and
  the helper's suggestions rely on English recipe names too.
- Cooldown times use your computer's clock. If you change the clock,
  reopen each crafter's profession window to correct them.
- Realm transfers create a new record. Delete the old one in settings.
- Key binding sync:
  - Both accounts need a Poogey Tools version with key sync, turned on,
    and they're only linked when both are online on the same realm and faction.
  - A character that uses "Character Specific Key Bindings" is skipped: its
    own bindings are never sent or changed.
  - Click, spell and macro bindings from addons like Clique or BindPad
    aren't copied.
  - A key bound to an addon that only one account has stays bound on that
    account. The other account remembers it and sends it back, so it isn't lost.
    If both accounts use the same key for two different such addons, each
    account keeps its own.
  - Key changes made in the first 15 seconds after logging in aren't synced.
  - The first time, a key bound on the receiving account to something the
    other account has never bound stays bound. Unbind it yourself if you
    don't want it.
  - It uses each PC's clock to decide which change is newest. Two changes on
    both accounts within a minute or so of each other may go either way.

## Development

- Saved data lives in `WTF\Account\<ACCOUNT>\SavedVariables\PoogeyTools.lua`.
- Changing the saved data layout: bump `ns.DB_VERSION` in `Core.lua` and add
  a `migrations[n]` function that upgrades version n-1 data.
- `package.ps1` builds a release zip (see the comments at the top of it).
  To share a new version, run it, copy the zip to the other PC, close WoW
  there and unzip over the old folder (saved data isn't in the zip, so
  nothing is lost).
