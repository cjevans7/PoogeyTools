# Poogey Tools — rules for Claude

A World of Warcraft addon for the WoW Forever classic client (`## Interface: 16001`).
Lua 5.1, no build step: the game loads the files listed in `PoogeyTools.toc`, in
that order. There is no test suite and nothing runs the code until the user
reloads the game. A single syntax error stops the whole file from loading, and
a runtime error in load order can take later files down with it. Be careful in
proportion.

**luacheck** (static checker) is installed: run `luacheck .` from this folder
after every change (full path if it's not on PATH:
`$env:LOCALAPPDATA\Programs\luacheck\luacheck.exe`). It catches syntax errors,
typos in variable names, accidental globals and unused variables, but not
runtime nil errors or logic bugs. The baseline is **0 warnings / 0 errors**;
keep it there. If it flags a new Blizzard global, confirm the API exists on
this classic client before adding it to `read_globals` in `.luacheckrc`.
Never silence a warning just to get a clean run.

The user is a player, not a Lua developer. README.md is their manual: it is
written in plain language and must stay accurate.

These rules apply to every AI model working here (`AGENTS.md` points to
this file). Project context for a newcomer, including the user's design
preferences, is in `docs/PROJECT_NOTES.md`; keep it true when something
it describes changes.

## How to work on a feature

0. **Start from a clean commit.** The folder is a git repo. If `git status`
   shows uncommitted changes, ask the user whether to commit them first, so a
   bad change can always be rolled back. Finished, reviewed work goes to the
   `live` branch right away (rule 9), even before it's tested in game; it
   only reaches `main` (a release) once the user confirms it works in game.
1. **Read before you write.** Read every file you'll touch, plus `Core.lua`
   (shared helpers) and `Compat.lua` (API wrappers). Reuse what's there.
2. **Design check for anything bigger than a small fix** (new feature, new
   setting, new saved data, new window/tab, anything touching Sync): before
   writing code, run the `poogey-design` agent with what you plan to do, and
   settle its concerns with the user if they're real choices.
3. **Make the change** in small, focused edits. Don't refactor or restyle code
   you weren't asked to touch.
4. **Run `luacheck .`** and fix everything it reports.
5. **QA review every change before saying it's done:** run the `poogey-qa`
   agent on the files you changed. Fix what it finds that is real, then re-run
   it if the fixes were non-trivial.
6. **Tell the user how to test it in game:** the exact `/reload`, slash
   commands, clicks and what they should see. Say plainly that it hasn't been
   run in game yet.
7. Update README.md when behaviour changes, and keep it a short manual
   (about 400 lines): fix the line that became wrong. It says what each part
   is for, not every click; exact detail goes in the button's tooltip.
8. **Keep the in-game Guide true, and short** (`SECTIONS` at the top of
   `Guide.lua`) in the same change whenever a feature, command, key binding
   or setting is added, changed or removed. It's plain data, and it has a
   budget: nine topics, at most six short `steps` each, and at most six
   lines in that topic's `more` list (folded behind "More details"). Fix the line
   that became wrong; don't append a new one for every change, and don't
   add a topic for a feature that fits an existing one. Exact detail goes
   in the button's tooltip. New key bindings also go in its
   `BINDINGS` list; a renamed topic gets a line in `OLD_IDS`. New settings
   go on the Settings page (`Settings.lua`) under the section they belong
   to, never on a tab of their own. Use one name per thing: the trade
   window is **Conversations**, finishing a customer is **Thanks**,
   stepping away is **Break**, the settings page is **Settings**,
   raid mode's per-player window is the **Boss report**. Bump
   `## Version:` in the .toc when the user is about to share a build.
9. **Push every finished change to the `live` branch** as soon as it's ready
   (luacheck clean, reviewed), so the user's PCs can pull it even between
   releases. `live` may hold work not yet tested in game; `main` stays
   release-only. In every such commit that changes a `.lua` or `.toc` file,
   set `ns.BUILD` in `Core.lua` to the current UTC time (`YYYYMMDDHHMM`):
   it's how the user's other PC learns an update is waiting (`Update.lua`).
   On a merge conflict there, keep the later stamp.
10. **Releasing** = bump `## Version:` in the .toc, put the notes for that
   version in `RELEASE_NOTES.md` (it must contain the version number), and
   merge to `main`. `.github/workflows/release.yml` then builds the zip,
   tags `v<version>` and publishes the GitHub release by itself; it skips a
   version that already exists.

## Rules that keep it from breaking

### Load order and namespace
- Every file starts with `local _, ns = ...` (Core uses `ADDON_NAME, ns`).
  Share things through `ns`, never new globals. The only globals are
  `PoogeyToolsDB`, the `SLASH_POOGEYTOOLS*` / `SlashCmdList` entries, the
  `BINDING_HEADER_`/`BINDING_NAME_POOGEYTOOLS*` strings for `Bindings.xml`,
  the `PoogeyToolsHead*` heading fonts (Skin.lua; the game needs them named),
  and named frames that Blizzard templates require.
- `Bindings.xml` (key bindings) is loaded by the game by name, not via the
  .toc; `package.ps1` lists it explicitly. Its bindings call the slash
  command (`SlashCmdList.POOGEYTOOLS(...)`) rather than adding globals.
- A new .lua file must be added to `PoogeyTools.toc` in the right place
  (after anything it uses at load time). `package.ps1` ships only what the .toc
  lists, and fails if a listed file is missing.
- At file load time, `ns.db` does **not** exist yet (it's set in
  `ADDON_LOADED`). Only touch `ns.db` inside event handlers, commands, UI
  callbacks or later.
- Functions from a later file in the .toc aren't defined yet at load time of
  an earlier file. Call across modules only at runtime, and guard optional
  ones (`if ns.RecordGold then ... end`), as the existing code does.

### Errors must stay contained
- Subscribe to events with `ns.On("EVENT", fn)`, never your own
  `RegisterEvent` frame. It survives unknown event names and isolates errors.
- Wrap timer callbacks and script handlers that can fail in `ns.Safe(fn)`.
- Register commands with `ns.AddCommand(name, help, fn)`. The owner wants
  few commands: give a new feature a button, not a command. `EVERYDAY` in
  `Core.lua` is the short list help and the Guide show (nine, keep it that
  way); second names go in `ALIASES` there. Any command you do add goes in
  the README table under More commands.
- Use `ns.Print` for chat output and `ns.ReportError` for errors.

### Client API differences
- Use the `ns.API` wrappers in `Compat.lua` for reputation, spells, profession
  and item calls. If you need a new Blizzard API, add a wrapper there that
  checks both the classic global and the `C_` namespace version, and that
  returns safely when neither exists. Never assume a retail-only API exists.
- Don't add libraries (Ace3 etc.) without asking the user first.

### Saved data (`PoogeyToolsDB`) — the riskiest part
- Losing or mangling a user's saved characters is the worst bug possible.
- Reading: always tolerate missing fields and wrong types (old data, data from
  the other account). `x = x or {}`, `type(v) == "table"` checks.
- New optional fields with a nil default need no migration. **Renaming,
  moving, re-typing or removing** a saved field does: bump `ns.DB_VERSION` in
  `Core.lua` and add `migrations[n]` that upgrades version n-1 data in place.
  Never delete user data in a migration unless it's clearly corrupt.
- Settings live in `ns.db.settings`. "Default on" settings treat nil as on
  (see `Settings.lua`); keep that convention so existing users aren't flipped.
- The character you're logged in to is never overwritten by sync data. An
  alt played on two PCs takes the newer stats (Sync.lua), by design.

### Sync (`Sync.lua`) — two installs talking to each other
- The two accounts may run **different versions** for a while. Any change to
  the wire format (`Pack`/`Unpack`, message types, payload fields) must be
  backward compatible: append new positional fields at the end, treat every
  received field as untrusted and optional, and never error on unknown or
  missing data. Old clients must ignore new data; new clients must accept old.
- Keep messages under the 255-byte limit (`CHUNK`) and respect `SEND_INTERVAL`.
- If compatibility truly can't be kept, stop and tell the user before doing it:
  README says both accounts need the same version, and they'd have to update
  both PCs at once.

### Anything that acts in the game on the user's behalf
- Whispers (`SendChatMessage`), invites, trades etc. must only happen from a
  direct click or command by the user, never automatically from an event,
  and never in a loop. Sending messages from events can get the account
  muted or flagged. One exception the user asked for (Dec 2026): the
  party shout-out (Trade.lua) posts once when a trade you accepted
  completes with your enchant on anyone's item, to party or raid chat (never
  /say or a whisper); it has a Settings switch. Keep the "thank-you
  goes out once per person" style guards.
  A second one (Dec 2026): **Move raid** (RaidGroups.lua) moves many raid
  members between raid groups in one click, to match the planned groups.
  Still only from a click or typed command, one pass per click, never from
  an event or timer, and it stops for the session if the game blocks it.
  Dragging someone on Raid groups who is already in the raid also moves that
  one player (`ns.RaidMoveNow`): one move per drag, same guards.
  A third (Dec 2026): **Invite all** (GroupRaid.lua) invites everyone
  marked Coming who isn't grouped yet: one invite each, one pass per
  click, only as many as the group has room for, never from an event.
  A fourth (Dec 2026): **buyers' chat posts** (AutoInvite.lua) invites
  someone whose post clearly asks for an enchant, straight from the chat
  event. Off until switched on (Inviter in Conversations, or Settings); clocked in only; once per person in
  30 minutes and not again after a decline; only as many as the party has
  room for; never in a raid or dungeon; never a whisper. Unclear posts get
  no invite: he cares more about not bothering people than about missing one.
- Gear: **Carrot on a Stick** (Carrot.lua, Dec 2026, he asked) swaps one
  trinket by itself on mounting and back on dismounting. Out of combat only,
  the old trinket is saved before the swap, a few tries at most, and it stops
  for the session if the game blocks it. Nothing else may swap gear.
- No protected/secure functions from addon code (casting, targeting, moving,
  using items); they're blocked in combat and taint the UI.

### UI
- Follow `UI.lua` / `Trade.lua` patterns. Skin new widgets through `ns.Skin.*`
  (it no-ops without atrocityEssentials, so both looks must work).
- Colours come from `ns.Skin.Color(kind)` (window, panel, control, edge, text)
  and headings use `ns.Skin.HEAD` / `HEAD_SMALL` / `HEAD_LARGE`: near-black,
  solid, neutral. Yellow, green and red are only for things that mean something.
- Resizable/movable windows remember size and position in settings.
- Every button gets a tooltip that says exactly what it does.
- Refresh through the existing `ns.Refresh*` functions instead of rebuilding
  frames; don't create frames on every refresh (memory leak).
- Escape should close new top-level windows (`UISpecialFrames`).

### Lua 5.1 gotchas
- No `goto`, no `//`, no bit operators, no `table.unpack` (use `unpack`),
  no integer division. `#t` is unreliable on tables with holes.
- Every `function`/`if`/`for`/`while`/`do` needs its `end` (luacheck catches
  a missing one, but not one closed in the wrong place).
- `local` functions must be defined above the code that calls them.
- At most 200 locals active at once per function, **including a file's top
  level**, and 60 upvalues per function. Going over makes the whole file fail
  to load, and luacheck does not catch it. `Trade.lua` was near the limit
  (about 187 top-level locals before the old board was removed in Dec 2026; fewer now): put new self-contained helpers
  inside a `do ... end` block (see the recipe picker and star marker there;
  their locals are freed at the block's `end`), or split a section into its
  own file like `TradeAds.lua`, instead of adding more top-level locals.
- String patterns are Lua patterns, not regex: escape `-`, `.`, `%`, `(` with `%`.

## Files

| File | What it does |
|---|---|
| `Core.lua` | event dispatch, saved data + migrations, character records, slash commands, shared helpers |
| `Compat.lua` | API wrappers for different clients, `/poogey debug` |
| `Skin.lua` | optional atrocityEssentials skinning, resize grip |
| `QuickChat.lua` | the addon's own small whisper/party chat bar, used where opening the game's chat box would taint it |
| `Gold.lua`, `Reputation.lua`, `Cooldowns.lua` | per-character tracking |
| `CooldownCraft.lua` | a click on a Cooldowns ready line crafts it (your click only, one at a time); secure cover button for the Salt Shaker |
| `UI.lua` | main window and tabs |
| `Notify.lua` | cooldown alerts, and every sound: `ns.PlaySound`, the invite and whisper sounds, Keep WoW quiet (game sound settings off, ours on the Master channel; set only from its tick box and again at login while on), and Ctrl+S / Mute everything (the game's Enable Sound; never turned on without a click or key) |
| `GoldPerHour.lua` | gold-per-hour session and floating window |
| `Trade.lua` | trade/enchanting work mode behind Conversations: Board posts, requests, canned whispers, right-click menu (no window of its own) |
| `Chats.lua` | Conversations window: every whisper conversation (saved per character in `chars[key].chats`), party chat, reply box and Trade buttons; Board row clicks open it |
| `AutoInvite.lua` | auto-invite from chat posts: `ns.BuyerAsk` (the strict criteria, agreed with the owner) and the invite; Trade.lua calls it as a post reaches the Board |
| `EnchantFix.lua` | corrections when a message is read as the wrong enchant: the picker (from Conversations, or Change under the trade window) and the list to copy. The reading side is `ns.EnchantFix*` in `TradeAds.lua` (saved in `settings.trade.enchantFixes`), the person's side is `ns.TradeFixWant` in `Trade.lua` |
| `TradeClick.lua` | one-click Trade above the chat for someone outside your group: a secure button laid over it (by numbers, out of combat) runs `/targetexact` from your own click, then the trade opens |
| `RaidInbox.lua` | Raid Builder's private whisper inbox (crew store `inbox`, 2 hours, per character): feeds the Whispers view; never sent to anyone |
| `AHShare.lua` | passes the newest full Auctionator scan (plain items) to linked accounts and writes it into their Auctionator's live prices; our own copy in `ns.db.ahScans` is put back at login, because Auctionator only saves after an auction house visit |
| `Consumables.lua` | Consumables view (Raid tab): guide lists per class (`LISTS`, Priest so far), stock from `Bank.lua`, price now against usual from Auctionator's history (`ns.AHHistory` in `Disenchant.lua`), the local "good time to buy" line |
| `Leveling.lua`, `LevelPage.lua`, `LevelData.lua` | Leveling view (Characters tab). `Leveling.lua` finds the cheapest route of recipes from your skill to where you stop (`levelStop`, else 300) and the tasks for a step; `LevelPage.lua` draws them. The route is kept in `chars[key].levelRoute` until New route is pressed. `LevelData.lua` is plain data (8 professions, field list at the top); vendor mat prices are in `VENDOR` in `TradeMats.lua` |
| `LevelArrow.lua`, `LevelPlaces.lua`, `LevelArrow.tga` | The on-screen arrow to the trainer, auction house, vendor or bank for the current Leveling task. `LevelPlaces.lua` is plain data from pfQuest (MIT, keep its notice): classic NPCs only. The .tga is listed in `package.ps1` and `release.yml` by name |
| `RaidMode.lua` | Raid mode: potion and rune cooldown icons on screen, and lines for consumable buffs missing or under 10 minutes (`/poogey raidmode`). Rows come from the Consumables list; a new list item needs a line in its `ITEMS` table |
| `RaidFight.lua` | Raid mode's boss panel: clock, boss health, group DPS, rank and deaths from the game's own damage meter, then the pull against your best kill (`chars[key].raidBests`). Amounts are secret in combat: display only |
| `RaidReview.lua` | Raid mode's Boss report window: everyone live on a boss, and after the pull against their own usual, with kicks, dispels and deaths. Pulls are saved in `chars[key].raidPulls` (packed text, pruned) |
| `RaidLogs.lua` | Raid logs view (Raid tab): browse every boss pull (players, abilities, deaths) from `RaidLogData.lua` (made per PC, gitignored; packagers and updaters add an empty stub). Also gives `RaidFight.lua` a best kill for bosses the meter has none for |
| `RaidLogs.ps1`, `Get-Raid-Logs.bat` | run by hand after a raid: reads the game's combat logs, and Warcraft Logs percentiles if the user set up a key, and writes `RaidLogData.lua`. Its cache and the encrypted key are in `%LOCALAPPDATA%\PoogeyTools`; the key must never reach the repo, the addon folder, saved data or any output |
| `BopPrices.lua` | My BoP prices: one price per enchant for its mats that bind to you (`settings.trade.bopPrice`), opened from the mat counts in Conversations |
| `Ledger.lua` | trade ledger per character and player (`chars[key].ledger`): what each trade swapped and recipes sent; shown in Conversations |
| `Sales.lua` | Sales tab: work log per character and service (hours, trade gold per day/hour, sessions) and the Enchants table, shared with linked accounts |
| `TradeDemand.lua` | what buyers ask for, week by week (`askLog`: counting, sync), the chart under Sales > Enchants, and the shared weeks bar (`ns.Period`) |
| `RaidGroups.lua` | planned raid groups 1-8 on the raid plan (also ships in Poogey Raid): Fill groups by role and class, Move raid into them (click only), `/poogey raid groups`; the data and sync are in `RaidPlan.lua` |
| `Sync.lua` | cross-account sync over addon whispers |
| `PCSync.lua` | merges Demand and Sales from other PCs' saved data at login (from `PCSyncData.lua`, made per PC and gitignored; packagers ship an empty stub) |
| `PCSync.ps1`, `PCSync.vbs`, `Set-Up-PC-Sync.bat` | out-of-game PC sync: keeps each account's `SavedVariables\PoogeyTools.lua` the same on every PC through a shared folder (OneDrive), only while WoW is closed; backs up before replacing (`_forever_\PoogeyTools Backups`), puts first-sync and clash copies in `PCSyncData.lua` for `PCSync.lua` to merge. Runs as a hidden scheduled task. Touches no other WTF file |
| `Update.lua` | "Update available" notice: compares `ns.BUILD`/version with the linked account and guild/group users |
| `Update-PoogeyTools.bat` | double-click updater for git checkouts (`git pull --ff-only`, then /reload) |
| `AutoUpdate.ps1`, `AutoUpdate.vbs`, `Set-Up-Auto-Update.bat` | automatic updates for git checkouts: hidden scheduled task pulls `live` every 15 min (and adds an empty `PCSyncData.lua` or `RaidLogData.lua` if missing, as the .bat does, so the game doesn't report a load error), "Play WoW" desktop shortcut updates then opens Battle.net. Only touches the addon folder |
| `MoveFrames.lua` | lets you drag the game's trade and Enchanting windows; remembers the spot (`/poogey resetwindows`) |
| `Carrot.lua` | wears the Carrot on a Stick (bottom trinket slot) while riding and puts the old trinket back (`chars[key].carrotSwap`); switch in Settings > Automatic |
| `Options.lua` | Interface Options entry and `/poogey settings` (`config` still works): both just open the Settings tab |
| `Settings.lua` | Settings tab: every switch and message, one section at a time from the list on the left; Accounts & tools has a button for each command that isn't everyday |
| `Guide.lua` | Guide tab: nine short topics with a folded "More details" (data at the top; keep it true and within its budget) |
| `package.ps1` | builds the release zip from the .toc file list (by hand) |
| `.github/workflows/release.yml` | publishes the GitHub release when a new .toc version lands on main |
| `RELEASE_NOTES.md` | what's new in the current version (used by the release) |
