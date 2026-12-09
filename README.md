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
  Tabs for Gold, Reputation, Cooldowns, Trade and Demand. Drag the title to move,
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
- **Demand tab (what buyers ask for, week by week):** while you're working
  trade, the addon counts what people want, so you can see which enchants
  sell and tune your ad. Open it with the **Demand** tab or `/poogey demand`.
  - **What counts:** every buyer post that reaches your Board (with or
    without a named enchant), and every whisper that names an enchant.
    Whispers that don't name one ("ty", guild chat) don't count, and neither
    do your own characters. Each person counts **once per enchant per week**,
    however often they ask or repost.
  - The top line shows the week: **asked** (different people), **vague**
    (asked on the Board without naming an enchant), **hours worked** (time
    working trade, not paused), asks **per hour**, and **traded** (people who
    asked, then finished a trade with you). Hover it for the explanation.
  - The table lists each enchant asked for that week, most wanted first:
    **Asks**, **Last wk**, **Change** (green up, red down, "new"), and how
    many asked by **Whisper** or on the **Board**.
  - The chart shows the last 8 weeks, this week in gold. By default it's
    everyone asking; **click an enchant row** to chart just that enchant
    (click it again to go back). Hover a bar for its numbers; click a bar to
    show that week in the table. **<** and **>** step through weeks.
  - Tick **Per hour** to chart asks per hour worked, so a week you worked
    less doesn't look like a quiet week.
  - Untick **Record** to stop counting (the history is kept). **Reset**
    erases every week (click twice), as does `/poogey demand reset` typed
    twice. Up to 26 weeks are kept.
  - **Two accounts:** linked accounts (see below) share their demand
    history, so the tab shows both. A buyer both accounts saw counts once,
    and hours worked add up (hover a bar to see each account's hours). Reset
    only clears the account you're on; the other account sends its copy
    back at the next sync, so reset on both to start over.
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
offline. The Demand tab's history is shared the same way; the first time,
sending every week of it can take a few minutes in the background.

Both accounts need the same Poogey Tools version to sync: AltLedger and
Poogey Tools don't talk to each other.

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

## Commands

| Command | What it does |
|---|---|
| `/poogey` | Open or close the window |
| `/poogey gold` | Print gold on every character |
| `/poogey work` | Start or stop working trade (gold per hour + chat watching) |
| `/poogey trade` | Open Trade (its own window if popped out) |
| `/poogey ad [now]` | Post your trade ad once (`now`: even if the timer isn't up) |
| `/poogey adforget` | Forget this character's enchants (if you dropped Enchanting) |
| `/poogey demand [reset]` | Open the Demand tab (`reset`, typed twice: erase its history) |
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
| `/poogey keybinds send` / `accept` / `undo` (or `/poogey kb ...`) | Copy your keybinds to your linked account, accept a copy, or undo the last one |
| `/poogey unlink` | Stop syncing (already-synced characters stay) |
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
- Demand only counts while you're working trade. A week starts at
  midnight on Tuesday, your computer's time (not the server's reset hour).
  Buyers are stored by name without their realm, so two buyers with the
  same name on different realms count as one. Demand uses
  the same English enchant guesses as the tags, so a vague or unusual
  request can be missed or land on the wrong enchant.
- Mats counts are your bags only, not the bank. An item the game hasn't
  loaded yet may be counted by name (marked `*`) and can read 0. Mats and
  the helper's suggestions rely on English recipe names too.
- Cooldown times use your computer's clock. If you change the clock,
  reopen each crafter's profession window to correct them.
- Realm transfers create a new record. Delete the old one in settings.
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
- `package.ps1` builds a release zip (see the comments at the top of it).
  To share a new version, run it, copy the zip to the other PC, close WoW
  there and unzip over the old folder (saved data isn't in the zip, so
  nothing is lost).
