# Poogey Tools

Poogey's toolbox for WoW Forever: every alt's gold, reputation, cooldowns, bank
and recipes in one window, a trade window for selling enchants, a log of what
you made, and tools for raid night. It syncs between two accounts and PCs.

An addon can only read the character you're logged in on, so each alt's data
is saved when you play it. Log in each character once after installing.

This is the short manual. In the game, the **Guide** tab walks you through each
part, and every button has a tooltip that says exactly what it does.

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

Type `/poogey` (or `/pt`). The window has five tabs. **Characters** and **Raid**
hold several views: pick one with the buttons at the right end of the tab row.
The **Conversations** button after the tabs opens your trade window.
Drag a window by its title, resize it by the bottom-right corner, close it with Escape.

### Characters

- **Gold:** every character on both accounts, richest first, with today's and
  this week's change and a total.
- **Rep:** the big reputation grinds. Tick **All factions** for every faction
  anyone has met. Choose the list in Settings > Characters.
- **Cooldowns:** open each crafter's profession window once. You get an alert
  and a **Cooldowns ready** box when one is up: click a line there to make it.
  Grey lines are on another character: log in there first.
  Below them: which raids each character is saved to.
- **Bank:** open the bank once on each character, then search every bank and
  bag from anywhere. **Space** shows free slots. **Disenchant** opens the
  Disenchant window.
- **Recipes:** the Enchanting recipes you have and are missing, and where to get them.
- **Leveling:** the cheapest way to raise a profession. Pick the profession and
  the skill to **Stop at**. The card says what to do now (learn, buy, train,
  craft), and **After that** is the rest of the route. **Show arrow** puts an
  arrow on your screen to the trainer, auction house, vendor or bank you need,
  and it moves on when that's done. The route stays put until you press **New
  route**. Can't get a recipe? **Can't get it**, or the **X** on its line, leaves it out.

### Selling enchants (Conversations)

1. `/poogey in` clocks you in and opens **Conversations**. The **Board** catches
   buyers in chat, and whispers land in the list on the left.
2. Click **Got you** or **Ask** on a post, or a name to chat. **Recipes** at
   the bottom right sends recipes, with what the mats cost, then
   your own price for mats that bind to you (like Skin of Shadow), then the total.
   Set those per enchant under **My BoP prices**: click the mat counts at the top, or
   right-click the recipe. Type `10`, `2g 50s` or `free`; until you set one, that
   recipe goes out without a price. Your group is
   always listed under the Board, with a **Trade** button each.
3. If **Enchanting closed** is red at the top, click it to open Enchanting (green means open). Then trade. The **enchant popup** lists your enchants for the
   item they put in: click one, then **Accept trade**. The **mats helper**
   shows what's still missing. **Missing**, under the chat, turns gold when they've put in too little:
   a click whispers them which mats they still owe and how many. If you're in a party or raid, its chat gets your shout-out once, whoever the buyer is,
   with first and last names and their item linked.
   They want something else after all? **Change** on the mats helper swaps the enchant for this trade.
4. Click **Thanks**: a thank-you whisper (once per person), done, into the **Archive**.
5. **Break** when you step away (Shift-click for a long one). `/poogey out` when you're finished.
   Changing layers? Click **Auto on** at the top to switch auto-invite and auto-decline
   off without a Break; click it again (amber **Auto off**) when you're done.
   Losing buyers to faster enchanters? Click **Inviter off** next to it, so it says
   **Inviter on**: anyone who clearly asks for an enchant you know, or for an
   enchanter, gets an invite the moment they post. Anyone who seems to want one-hand Spell or
   Healing Power gets none until you know both. Hover a Board post to see whether it
   counts and why not. The post they were invited for stays in their conversation.

On any name: click to whisper, Ctrl-click to invite, Shift-click for your
Enchanting link, Alt-click to finish them, right-click for the rest.
**Waiting** (green) means they want your answer; a red **NEW** counts messages you haven't read.

**Read as the wrong enchant?** Click the grey enchant behind their message (or **Asked for** at the top)
and pick the right one. It fixes that buyer at once. With **Remember** ticked, the same words are read
right next time, by the auto-inviter too. Settings > Accounts & tools > **Enchant corrections**
lists them all, ready to copy and send, so they can be fixed for everyone.

On any message button (**Got you**, **Ask**, **Mats + tip**, **Location**, **Missing**, **Thanks**...): a click sends it
straight away, Shift-click puts it in the reply box to edit first, right-click opens its wording in Settings.
With **Party** picked, the buttons under the chat post to party chat instead (raid chat in a raid; **Missing** only whispers). **Clear**, above your party chat, empties what's shown there (whispers and trades stay).

Change every message in Settings > Your messages, and what runs by itself in Settings > Automatic.

### Sales

Everything you do while clocked in is logged. Pick the weeks on the bar.

- **Best times:** weekdays and hours; brighter means more gold per hour.
- **Sessions** and **Characters:** each time you worked, and everyone added up.
- **Enchants:** one list of what you sold, the gold, the average, how many
  people **asked** for it, the **change** from the weeks before and how often
  they paid nothing. The chart below shows asks week by week; click an enchant
  to chart just that one. Untick **Count asks** to stop counting them.
- **Customers:** the people who keep coming back.

### Raid

- **Raid Builder** (`/poogey raid`) opens on **Whispers**: who you and your crew
  asked, the conversation, and new posts. Mark people **Coming**, **Maybe** or
  **Can't**; **Undecided** shows who's left. **Copy names** gives you a list to paste into Discord.
  - **Find people:** every LFG post and Group Finder listing.
  - **Raid groups:** who sits where, roles, buffs and the ad. **Fill groups**,
    **Move raid** and **Invite all** each do one pass per click.
  - **Loot:** soft and hard reserves, rolls and history. `/poogey loot test` is a practice raid.
- **Consumables:** what a Priest should bring, how many you have, and when the
  auction house price is good. The button turns green when something is cheap.
  - **Raid mode** puts your potion and rune cooldowns and missing buffs on
    screen, and on a boss how the group is doing against your best kill.
  - **Boss report** shows everyone on a boss: live, then against their own usual.
- **Raid logs:** every pull with damage, healing, damage taken and deaths.
  Type `/combatlog` before the raid. After it, double-click `Get-Raid-Logs.bat`
  in the PoogeyTools folder, then `/reload`. For Warcraft Logs percentiles,
  type K in its window and follow the steps.

**Your raid crew:** group members with the addon share the plan, loot and who
was asked while you're grouped. Add friends in Settings > Raid crew so they
also see your recruiting whispers (never other chats). Friends who don't want
all of Poogey Tools use the **Poogey Raid** addon (the `PoogeyRaid` zip on the
releases page, `/praid`).

### Disenchanting

`/poogey de` lists the green and blue gear in your bags. Click **Disenchant next** once per
item. Rows tagged *(Shift)* are protected: hold Shift and click with the mouse.
Right-click a row to never disenchant that item.

### Settings

Seven sections: **Your messages** (what each button says, breaks, whisper
history), **Board**, **Automatic** (invites, popups, floating windows,
tooltips, riding trinket), **Alerts and sounds**, **Raid crew**, **Characters** and
**Accounts & tools**.

**Carrot on a Stick:** keep it in your bags and it goes in your bottom trinket
slot when you mount. Your own trinket goes back when you get off. Turn it off in
Automatic.

**Playing with the sound off?** An addon can't be heard while WoW is muted in
Windows. Tick **Keep WoW quiet** in Alerts and sounds on both accounts, then
unmute WoW in the Windows volume mixer. The game stays silent, but you hear
invites, whispers and the other Poogey Tools sounds. You can choose the invite
and whisper sounds there too. Want no sound at all for a while? Press **Ctrl+S**,
and again to bring it back (each WoW window has its own), or tick **Mute
everything** there. To undo Keep WoW quiet, untick it on
both accounts. Do that before removing the addon, or turn Sound Effects back on in the game's Sound options.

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
offline. Banks and bags, Sales history (what people asked for included), your regulars and your newest full Auctionator scan are shared the same way; the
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

#### PC sync: the same data on every PC

The files for this only come with a git copy of the addon folder, not the zip or
WowUp. For PCs that are never in game at the same time. It keeps all your Poogey
Tools data the same through a shared folder (OneDrive by default).

1. On each PC, double-click `Set-Up-PC-Sync.bat` in the PoogeyTools folder and pick **1**.
2. The first time, fully restart WoW.

It sends your data when you quit WoW and takes the newest in when you start
it. Leave the PC on a minute after quitting, and wait a few seconds on the
login screen before picking a character. Pick **3** for another shared folder
and **4** to turn it off. Files it replaces are backed up in
`_forever_\PoogeyTools Backups`. It only touches Poogey Tools' own file.
`/poogey pcsync` shows how it's doing.

If you play on both PCs without a sync in between, the newer session wins. The
other's characters are merged back in at the next login, but its Sales and
regulars stay only in its backup.

### Same keybinds on both accounts

Log in on both. On the account whose keys you like, click **Copy to other
account** in Settings > Accounts & tools, and accept the popup on the other.
**Put old keybinds back** undoes the last copy.

## Updating

A gold **Update!** note appears in the window when your other account, or a
guild or group mate, runs a newer version. Double-click
**Update-PoogeyTools.bat** in the addon folder, then `/reload`, or fully
restart WoW if it says so. It never forces anything. The updater files
only come with a git copy of the addon folder: installs from WowUp or a zip
update the usual way.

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

Type `/poogey errors` (or click **Show Lua errors** in Settings > Accounts &
tools), then **Select all**, press Ctrl+C and paste it into your message.
**Locals** can hold player names and whispers, so check before posting that in public.

## Commands

These are the ones worth knowing. Nearly everything else has a button.

| Command | What it does |
|---|---|
| `/poogey` | Open or close the window |
| `/poogey in` | Clock in and open Conversations, your trade window |
| `/poogey out` | Clock out and close Conversations |
| `/ptrade [name]` (or `/poogey trade`) | Bring up Conversations (on that player, if you name one). Never closes it |
| `/poogey de` | Open or close the Disenchant window |
| `/poogey raid` | Open Raid Builder |
| `/poogey raidmode` | Turn raid mode on or off |
| `/poogey settings` | Open Settings |
| `/poogey help [all]` | List the everyday commands in chat (`all`: every command) |

### More commands

They still work when typed, in a macro or on a key. A few also answer to a
second name: `config` for `settings`, `ty` for `thanks`, `brb` for `break`,
`kb` for `keybinds`, `disenchant` for `de`.

| Command | What it does |
|---|---|
| `/poogey guide [topic]` | Open the Guide tab (how every feature works), optionally on a topic |
| `/poogey gold` | Print gold on every character |
| `/poogey book [search]` | Open the Recipes view on the Characters tab (Enchanting recipes you have, are missing, where to get them and whether they can be bought), optionally searching |
| `/poogey bank [search]` | Open the Bank view on the Characters tab (every character's bank and bags), optionally searching |
| `/poogey consumables` | Open Consumables on the Raid tab (what to bring, how many you have, and what's cheap now) |
| `/poogey work` | Clock in or out (same as the Clock in button) |
| `/poogey resetwindows` | Put the game's trade and Enchanting windows and the Leveling arrow back where they started (after you dragged them) |
| `/poogey star` | Show how to put the star raid marker on yourself (key binding or macro) |
| `/poogey adforget` | Forget this character's enchants and Recipes checklist (if you dropped Enchanting) |
| `/poogey demand [reset]` | Open Enchants on the Sales tab (`reset`, typed twice: erase what people asked for) |
| `/poogey sales [reset]` | Open the Sales tab (`reset`, typed twice: erase its history) |
| `/poogey regulars` | Open your repeat customers (the Customers view on the Sales tab) |
| `/poogey ready` | Post your party heads-up (get your mats ready) to party chat |
| `/poogey cru [name]` | Whisper your **Minimum tip** line (Crusader and +4 stats) to that player (no name: your target) |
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
| `/poogey pcsync [forget]` | PC sync status: what was merged in from backups (`forget`: hide the Sales history merged that way) |
| `/poogey version` | Show the addon version and build |
| `/poogey update` | Show your version, the newest one seen, and how to update |
| `/poogey debug` | Print diagnostic info for bug reports |
| `/poogey errors` | Show Poogey Tools Lua errors as text you can copy into a bug report |
| `/poogey tradelog` | Show what the Trades list captured on your last trade, and whether the shout-out posted (if either went wrong) |
| `/poogey raid ...` | Raid plan in chat, the same as the buttons: `status`, `bd\|hyjal\|ony [time]`, `time`, `note`, `end` (guests leave only), `coming\|maybe\|no\|clear <name>`, `with <names>`, `alone <name>`, `sr 0\|1\|2\|3`, `hr <text>\|clear`, `slots <tanks> <heals> <dps>\|reset`, `need <class> [class]\|off <class>\|clear`, `groups [suggest [all]\|move\|<name> <number>]`, `offer\|join <text>`, `shared on\|off`, `ad <text>`, `post [now]`, `channel <n>`, `archive\|restore <name>`, `names`, `name <first> <last>`, `setclass <name> <class>`, `lookup <name>` (one /who for their class), `test [off]` (made-up players). Poogey Raid: `/praid raid ...` |

## Known limits

- **English only:** recipes, enchants, posts and roles are read from English
  words. The green and red tags on a buyer are guesses and can be wrong: correct them in Conversations.
- **Prices** need the Auctionator addon and a recent scan. One full
  scan covers all your characters of that faction: linked accounts pass the newest one on when
  both are online (a few minutes, plain items only, not "of the Bear" greens).
- **Only what it saw:** banks are saved when you open them, whispers from when
  the addon is loaded. Mail, the keyring and worn gear aren't counted.
- **Addons can't** place the star marker, cast, or open the game's chat box
  safely. That's why whispers use the addon's own reply box.
- **Trade with someone outside your group** needs their full name, only works
  when they're near you, and not in combat.
- **Hours and asks** use your computer's clock. Weeks start Tuesday at
  midnight. Tips by mail don't count. Sessions log once a minute.
- **Asks** are kept per account, not per character, for 26 weeks. An enchant the
  trade window named differently shows as its own row.
- **Customers** are told apart by name only.
- **Disenchant** results come from classic tables, so this server may differ.
  Gear you wore before Dec 24, 2026 isn't known: right-click old swap gear once.
- **Carrot on a Stick:** the game doesn't allow gear swaps in combat, so if a fight
  starts while you ride, your trinket comes back when it ends. A trinket you click
  to use may need about 30 seconds after going back on.
- **Leveling** counts are averages: with bad luck you need a few more crafts. No Mining.
  The arrow points in a straight line and only knows classic trainers and
  vendors, not ones new in WoW Forever. It has none in dungeons.
- **Consumables** only has a Priest list so far (from December 2026 guides).
- **Raid mode:** the game hides buffs and meter numbers from addons in combat.
  Buff times count on from before the fight, and comparisons come after it.
  Bests come from earlier kills, and aren't shared with your other account.
- **Raid logs** only has pulls logged on this PC, and can differ a little from Warcraft Logs.
- **Raid crew and plan:** outside a group, only people who added each other
  share. Two players with the same first name can look like one person.
- **Loot:** everyone needs the same version. Rolls are read by whoever clicked
  Start roll; one made while they were loading has to be added by hand.
  Two hard reserves on one item block its rolls until one is removed.
- **Auto-invite** reads whole words in short whispers, so "can I inv you?" still gets an invite.
  From chat posts it skips anything unclear, helm, leg and shoulder enchants, anyone who
  names only Undercity or Thunder Bluff ("org or uc" is fine), and most posts not in English, invites someone
  once per half hour, and never while you're in a raid or dungeon. The people it invites
  didn't whisper you first, so a few may mind.
- **Mixed versions** still share characters, but newer features need both accounts updated.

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
