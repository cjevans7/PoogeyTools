# Poogey Raid

An addon for building raids with friends on WoW Forever. It is the raid
part of Poogey Tools on its own: the same screens, the same commands
(after `/praid` instead of `/poogey`), and it talks to friends who run
either addon.

## Install

Unzip `PoogeyRaid-<version>.zip` into `_forever_\Interface\AddOns`. You
should end up with an `Interface\AddOns\PoogeyRaid` folder. Log in (or
`/reload`).

If you also run Poogey Tools, you don't need this: Poogey Tools does the
same thing (its Raid Builder tab) and Poogey Raid stays off.

## Use it

1. Anyone in your party or raid running Poogey Raid or Poogey Tools is in
   your crew automatically while you're grouped. To share before you're
   grouped, add each friend once: `/praid add Kel Smith` (first and last name) (or **Crew settings**
   in the window). They add you too.
2. `/praid` opens the window on **Whispers** (before you have asked anyone, on **Find people**): everyone the crew asked or
   who whispered you, with their answer, and the conversation beside it.
   In a wide window the newest LFG posts show on the right. **Copy names**
   lists everyone coming, ready for Ctrl+C, and **Armory** gives links to
   a player's armory and Warcraft Logs pages. Along the top are also
   **Loot** (reserves, rolls and history; raiders whisper `!sr item name`
   or a link once someone clicks **Announce**, **Lock** closes reserves
   for the whole crew, **Post list** posts them), **Find people** (every
   post, with who in your crew already asked each player) and **Raid
   groups** (the raid plan: groups, who came with whom, the ad).
3. Whisper people from Find people or Whispers. Your crew sees who you
   asked and what they answered, so nobody asks the same person twice.
   Click a player for their conversation, Ctrl-click to invite, Alt-click
   to archive them for everyone. Anyone who whispers you while a raid plan
   is on shows in **Whispers** too (a green "new" count under the name, kept 2 hours, only on
   your screen unless they're a recruit). Type a first and last name above the list to
   whisper anyone. On **Raid groups**, the **Messages** card has the ad and
   whisper wording: **Edit** changes it, **Post ad** posts it, the **To**
   box sends it to one player (first and last name).
4. **Crew settings** (top right of the window) has your crew's names,
   what you share with them and whether someone you offered a spot is
   invited when they say yes, the same switches as Poogey Tools.
5. `/praid raid test` adds made-up players. Whisper **Fakeleader** under
   **Groups** and reply `DPS` to try a private practice conversation.
   Ads, real players and plan changes are still live. `/praid loot test`
   opens a sample drop. Click **Start roll**, then **Simulate**. Shift-click
   **Simulate** on a fresh round to force a tie, then **Reroll** and
   **Simulate**. Add `off` to each test command to leave it.

The top of **Loot** shows the rules picked on Raid groups (SR count or MS>OS, and HR).
Under **Drops & rolls** the **Next:** line at the top of the list says
what to click, and a greyed-out button says why in its tooltip.
In a real group **Start roll** and **Reroll** post the item and rules in
raid or party chat. **Remind** repeats the request. **Stop roll** then
**Start roll** rolls again, and **Reopen** on **History** takes a wrongly
saved result off so the drop can be rolled again, and **Delete** there removes a line for good. Enter missed rolls
before the **Timer** runs out (3 minutes unless you change it). **Last loot > Add all** adds a whole corpse, **Remove drop** takes off a misclick. **Lock** and **Unlock** announce reserve changes.
After unlocking, click **Take !sr** to collect picks again.

Group members and players marked Coming can whisper `!srs` for all soft
reserves, `!mysr` for their own or `!srs Kel` for Kel's, even while locked.
Click **Reply** in **Loot** > **Reserves** to answer privately, then **Next**
for additional pages. Replies include how long ago reserves last changed.

Your crew has to be in your guild or your group, or online with the addon,
to swap news. Who-whispered-whom is forgotten after 2 hours.

## Raid plan

Crew you added by name (add everyone, and have them add you) share one raid
plan. `/praid raid` opens the window; `/praid raid status` prints the plan
in chat.

- `/praid raid hyjal 9pm` (or `bd`, `ony`) starts or changes it. Anyone in
  the crew can adjust the numbers, time and note. Only the starter or
  saved crew can switch raids or end the plan for everyone. Guests can
  click **Leave plan** or use `/praid raid end` to leave just the plan.
- `/praid raid coming Kel` (or `maybe`, `no`, `clear`) marks a player for
  everyone. Coming counts a single role from their post. On **Raid groups**,
  click a role or **?** to set it for your crew. Scroll for the rest of
  the groups or older conversations in **Whispers**.
  `/praid raid with Kel Dee` notes they came together.
- `/praid raid post` posts the crew's LFG ad once (asks first if a crew mate
  just did). `/praid raid ad <text>` changes its wording for everyone;
  `/praid raid myad <text>` is your own version that only you post
  (`myad clear` drops it). The channel button beside **Post ad** can add up
  to two more channels to the same click.
- `/praid raid sr 0|1|2|3`: soft reserves each (0 = main spec over off spec).
  `/praid raid hr <text>`: hard reserves in your own words (`hr clear` = none).
  The ad made from the plan says both, like "2 SR, HR: Ashes". Or use the
  SR buttons and the **HR** box on Raid groups.
- `/praid raid slots 3 5 12`: how many tanks, healers and DPS the crew wants
  (`slots reset` = the raid size's numbers). Or the **Want** boxes on Raid groups
  (saved as you type).
- `/praid raid need shaman mage`: ask for classes; the ad adds "LF Shaman,
  Mage" until one of each is in the raid (`need off shaman`, `need clear`).
  A spec works too (`need resto shaman`); it counts as here when someone of
  that class in the raid has the matching role on Raid groups.
  Or the **Classes** buttons on Raid groups (right-click one for a spec), which also count each class (in the raid or marked Coming) in the
  raid; the icons under them light up for each raid buff whose class is there.
- **Raid groups** shows the planned groups as boxes like the
  game's raid page (drag a player to another group, or onto someone to
  swap; click the letter on a slot for their role, right-click for Set class or a /who class lookup; the small icons are the group-only buffs: Shadow Priest, Paladin aura, Mana Tide). **Fill
  groups** places people by role and class (melee with a Shaman, healers
  with a Shadow Priest). **Move raid** (leader or assistant) moves the real
  raid to match. `/praid raid groups`, `groups suggest`, `groups move`,
  `groups Kel 3`.
- `/praid raid archive Kel` hides a player from the crew's lists for everyone
  (`restore Kel` brings them back; so does a whisper from them).

## Commands

| Command | What it does |
|---|---|
| `/praid` | Open or close the window |
| `/praid loot` | Open Loot; `loot test` practises with a made-up raid, `loot test off` leaves it |
| `/praid add <name>` / `remove <name>` | Add or remove a crew mate (first and last name, like Kel Smith) |
| `/praid list` | List your crew and who's connected |
| `/praid group off` / `group on` | Stop or start counting group members with the addon as crew |
| `/praid share off` / `share on` | Stop or start sharing who you whisper (or Crew settings in the window) |
| `/praid text off` / `text on` | Stop or start sharing the words of recruiting whispers |
| `/praid msg <name> = <text>` | Share a copy-paste with your crew (`/praid msg` lists them) |
| `/praid name <name>` | Name your crew for everyone in it (`/praid name none` takes it off) |
| `/praid clear` | Forget who you whispered, here and on your crew's screens |

## Raid planner website

Double-click **RaidSync.bat** in the PoogeyRaid folder once: it asks your
name and the raid planner password, then offers to sync by itself (a hidden
Windows task every 3 minutes; `RaidSync.bat -Uninstall` stops it). It sends
who you whispered (never what was said) and your marks to
forever.poogeyspalace.com/raids and brings the upcoming raids into the game
at your next `/reload`. In game, `/praid web` lists the raids; from the day
before, `/praid web use 1` makes one your raid plan, and it keeps taking the
website's answers at each login until the raid is over.
