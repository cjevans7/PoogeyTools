# Poogey Tools: project notes for any AI model

This is the hand-over file for any assistant (Claude, Codex, ChatGPT, Gemini...)
picking up work on this addon. Read it together with:

- **`CLAUDE.md`**: the rules. They apply to every model, not only Claude.
  (`AGENTS.md` just points there.)
- **`README.md`**: the player's manual. Short on
  purpose (Dec 25): what each part is for, in plain language, and accurate.
- **`Guide.lua`** (`SECTIONS` at the top): the short in-game Guide tab.

Everything about the addon lives in this GitHub repository
(`cjevans7/poogeytools`). Nothing important lives only on a PC or in a
chat, except each player's saved data (see "Saved data" below).

## What it is

A World of Warcraft addon for the **WoW Forever** classic client
(`## Interface: 16001`, Lua 5.1). The owner (in-game "Poogey") is a
player, not a programmer, and runs two WoW accounts on two PCs. He mostly
sells Enchanting in Trade chat, so the trade tools get the most work.

Main areas (one line each):

- **Characters tab**: gold, reputation, cooldowns, bank contents, Enchanting
  recipe checklist (`/poogey book`) for every character on both accounts.
  A click on a line of the Cooldowns ready box crafts it (Dec 27, he asked;
  `CooldownCraft.lua`); a click must never only open a window.
- **Conversations window** (no tab of its own): work mode for selling enchants.
  Layout since Dec 22 ("Tidy", his pick): people list left; four step
  buttons, chat and canned whispers in the middle; Board top right, his
  group under it (always visible since Dec 25, he asked; half the Board's old
  space, sized by the window only), then Recipes / Trades tabs
  (`settings.chatsTab`). Compact hides
  the right column and puts two slim Board posts under the list.
  The toolbar counts four bind-on-pickup crafting mats in the bags (Dec 24;
  the item list is `ns.BOP_MATS`, TradeMats.lua); clicking them opens My
  BoP prices (BopPrices.lua; Dec 27: he sets one price per enchant, and
  changes it often, so it lives here and not in Settings). Beside them, a button
  shows whether the game's Enchanting window is open and opens it; closed is solid
  red because he found the plain one too easy to miss (Dec 25). The Board collects buyers from chat.
  Conversations is a whisper client
  with Trade buttons, canned whispers, the recipe sender, the mats helper
  next to the trade window, a ledger of every trade, Regulars, Break
  (short/long AFK), and Thanks when you finish a customer.
  **Inviter** (`AutoInvite.lua`, Dec 28; its on/off button is beside Auto, he asked): invites
  buyers the moment they post. He loses customers to faster inviters, but finds inviting
  the wrong people worse, so unclear posts get none. A plain "LF enchanter" does (he said yes).
  Nobody asking for one-hand Spell or Healing Power gets one, not even beside an enchant he has (his final word, Dec 28);
  a "30sp" or "healing" with no slot counts as one until he knows both.
  **Enchant corrections** (`EnchantFix.lua`, Dec 28): he fixes a misread message in game; the same
  words read right from then on, and he sends the list so the word lists in `TradeAds.lua` can be fixed.
  A change of mind at the trade isn't a misread, so it isn't remembered. A one-hand Spell or Healing Power
  ask he can't do still gets no invite after a correction, unless their words name another slot.
  Names show first and last (Dec 28, picked for him; `ns.PlayerFullName`, for show only: keys stay as they
  were). Message buttons work as on the Raid tab: Shift-click edits first, right-click opens Settings.
  With Party picked, the five under the chat post to party or raid chat instead (Dec 28, he asked; click only).
- **Sounds** (`Notify.lua`, Dec 28): he plays with WoW muted and asked to hear invites, and maybe
  whispers (he wasn't sure, so each has a switch). Keep WoW quiet replaces the Windows mute.
  He picks the invite and whisper sounds from a short list (he asked for that the same day).
  Ctrl+S mutes everything while it's on (Dec 30: he needs one easy way to full silence, and login must not undo it).
- **Sales tab**: hours worked, gold per hour/day per service, and Enchants
  (sold, asked for and the change, in one table with a week-by-week chart;
  the separate Demand view went into it on Dec 25).
- **Raid tab** (Dec 25): Raid Builder, Consumables and Raid logs as views.
  The tab's key is `group` and its pick is `settings.raidView`.
- **Consumables view** (`Consumables.lua`, Dec 23): recommended consumables per
  class (Priest only so far; add a class to `LISTS`), stock from Bank.lua, and
  buy call-outs from Auctionator's own 21 days of daily low prices. Nothing
  extra is saved. The crit elixirs share one game effect, so only the
  cheapest counts as a buy.
- **Leveling view** (`Leveling.lua`, `LevelData.lua`, Dec 24, on the Characters
  tab): replaces the part of the Crafter's Journal addon the owner used, the
  cheapest route to level a profession. Own code and data: that addon has no
  license, so never copy from it. `LevelData.lua` was generated from the
  client's tables (wago.tools: SkillLineAbility, SpellReagents, SpellEffect,
  ItemSparse, ItemEffect) plus trainer and vendor facts from Wowhead's Forever
  profession lists. `ns.Leveling` is the maths without frames, so
  it can be run in any Lua 5.1+ for checking. Redone Dec 25 because he found
  the first page a spreadsheet: one "do this now" card, the rest quiet below,
  a skill to stop at, and an arrow (`LevelArrow.lua`) that follows the current
  task. Its places come from pfQuest (MIT), so NPCs new in Forever have none;
  Wowhead blocks bulk lookups.
- **Raid mode** (`RaidMode.lua`, Dec 23): two icons (potion and rune
  cooldowns) the owner toggles for raids, with a line under them only for
  consumable buffs that are missing or under 10 minutes (his pick: no title,
  no full list on screen; the icons never move). This client hides buffs from addons in combat
  (`C_Secrets`), so end times are remembered from before the fight and own
  casts fill the rest; item cooldowns stay readable.
  On a boss, `RaidFight.lua` (Dec 24) adds a panel with the group's live
  numbers from the client's own meter (`C_DamageMeter`): those are secret in
  combat (show, don't calculate), so comparisons with the best kill come
  after it. The Boss report (`RaidReview.lua`, Dec 24, called Group until Dec 25) is his "evaluate the
  entire grp as we're playing", with nothing to run outside the game (he
  finds the log program confusing). The view after the pull matters most to
  him; he's fine with comparisons coming then. Raid lockouts (`Cooldowns.lua`) are on Characters > Cooldowns
  and in the icons' tooltip.
- **Raid logs** (`RaidLogs.lua`, `RaidLogs.ps1`, Dec 24): the owner asked for
  "log performance" that arrives on a /reload, like a guildmate's own tool.
  Addons can't read files, so `Get-Raid-Logs.bat` reads the combat logs and
  writes `RaidLogData.lua`. Run by hand on purpose: he had an earlier
  background helper removed. Percentiles come from the Warcraft Logs v2 API
  (`forever.warcraftlogs.com/api/v2/client`) with his own key, which must be
  opted in on his profile page there (new keys are automatically). Works with
  his key since Dec 24. The token must come from the Forever address too: with
  one from www, Forever answers 404. `serverSlug` is the ruleset ("pvp"), and
  encounter ids are the game's. A free key gets 1,000 points an hour and a
  report costs about 14, so only reports that can add something are read.
  Same day he asked to browse it "like i can via warcraftlogs": the Raids page
  (pull, player, ability, deaths). Each pull is one packed text in the data
  file, taken apart only when opened. Not there yet: damage by target,
  buffs, casts, graphs.
- **Raid Builder view**: a group finder built from LFG chat, plus the raid crew
  screens (shared whispers and raid plan with friends who run Poogey Tools
  or the separate `PoogeyRaid` addon in the `PoogeyRaid/` folder).
  It opens on **Whispers** (Dec 22, the owner's pick: the Raid Builder is
  for sharing whispers and copying names; the planning screen is tucked
  behind **Raid groups**, "roster" in the code).
  `/poogey raid` opens the tab and `/poogey raid status` prints the plan.
  The tab and Guide keep the `group` key and `/poogey group` still works. Roles
  travel in the existing R1 marks and feed the counts on Raid groups, Need
  and the ad. Guests can leave a plan locally. Only saved crew get the
  ad wording and offer/join text, including in login snapshots.
  Poogey Raid has full parity: it loads the SAME files (its .toc lists
  them; the release copies them from the root) and only adds RaidCore.lua
  (a Core.lua-lite shim, `ns.POOGEY_RAID`, `ns.db = PoogeyRaidDB`, /praid
  routing) and RaidUI.lua (a window hosting `ns.CreateGroupPanel` plus
  Crew settings from `ns.CrewSettingsList`). Shared files must use
  `ns.CREW_CMD`/`RAID_CMD`/`LOOT_CMD`/`CREW_SETTINGS_HINT`, never a
  hard-coded `/poogey`. Its Loot view keeps reserves, drops, rolls and a
  ten-raid history in `ns.db.raidLoot`. A saved result can be reopened (`L.Reopen`: the same D2 record with no result and one more `rev`, so older builds take it). A drop added by mistake gets the result `Removed` (hidden on History until Show; it does not count toward the 80-drop limit). Delete on History (`L.Delete`) keeps the record as a tombstone with result `Deleted` that nothing lists (no wire change; an older build shows it as a closed result). `L.AddSeen` adds everything from the last looted corpse on a click, skipping copies changed since that loot was first seen. The roll time is each player's own `settings.lootRollTime` (seconds, nil = 180). Every crew mate can edit (saved,
  or a group member running the addon: Crew.lua passes `saved` and `peer`
  to handlers; RaidPlan.lua guards what a peer may do to the plan);
  records travel as crew messages S2 (reserves), D2 (drops) and D0 (a
  digest that triggers catch-up), and the record with more changes
  (`rev`, then `at`, then `by`) wins on every PC.
  An item is its number or, for something not on the loot list, plain
  typed text (`L.ItemVal`: lowercase, no punctuation, 3 to 40 letters)
  in the same record field. K2 carries the reserve lock (`run.lock`,
  newest wins, sent beside each digest, not part of it). Chat posts
  for roll starts, rerolls, locks and unlocks come from the initiating
  click only. Crew sync never repeats them. `!sr` submits a pick.
  `!srs`, `!mysr` and `!srs Name` queue local requests for a manual
  reply, one page per click. Last reserve change uses picks and removals.
  RaidTest.lua keeps interactive replies in memory. Loot practice uses
  the normal roll checks and previews announcements locally.
- **Carrot on a Stick** (`Carrot.lua`, Dec 31, he asked): worn while riding, his
  own trinket back after. On by default; it does nothing without a carrot in the bags.
- **Guide tab** and **Settings tab** (sections down the left, one showing at a
  time; Accounts & tools has buttons for the odd jobs that used to need typed
  commands).
- Removed Dec 24 at the owner's request: Post ad (his Trade ad button and its
  editor; the raid ad on Raid groups stays) and Raid Sync (the link to the
  raid planner website). `TradeAds.lua` keeps the enchant names and the
  reading of buyers' words. Old saved fields (`trade.ad`..., `web`,
  `webOut`) stay in the saved file, unused.
- Background helpers: account-to-account sync, PC-to-PC sync, update
  notices, auto-update, error reports (`/poogey errors`), movable game
  windows, Disenchant helper, key-binding copy.

## Architecture in one page

- No build step. The game loads the files listed in `PoogeyTools.toc` in
  that order. A new `.lua` file must be added there, after anything it uses
  at load time. `Bindings.xml` is loaded by name.
- Every file starts with `local _, ns = ...` and shares through `ns`. No new
  globals except the few listed in CLAUDE.md.
- `Core.lua` has the shared helpers: `ns.On` (events), `ns.Safe` /
  `ns.Call` (error isolation), `ns.AddCommand` (slash commands under
  `/poogey`), `ns.Print`, `ns.ReportError`, saved-data setup and migrations.
- `Compat.lua` wraps Blizzard APIs (`ns.API`), because this client is
  neither retail nor original classic. Some APIs only exist under `C_`
  names (for example `C_Item.ReplaceTradeskillEnchant`, not the global).
- `Skin.lua` optionally skins widgets with atrocityEssentials. Both looks
  must work.
- `Trade.lua` is close to Lua's 200-locals-per-function limit at its top
  level; new helpers go in `do ... end` blocks or their own file.
- The CLAUDE.md file table describes the main files. Files it doesn't list
  say what they do in their first comment lines (Bank, Brb = Break, Crew,
  CrewTalk, RaidInbox, Disenchant, Errors, Group, GroupRaid, Keybinds, RaidLoot,
  RaidLootData, RaidLootUI, RaidPlan, RaidTest, RecipeBasket = recipe sender, RecipeBook, RecipeData, Regulars,
  TradeAds, TradeDemand, TradeMats).

## Saved data

- One saved variable, `PoogeyToolsDB`, in
  `WTF\Account\<ACCOUNT>\SavedVariables\PoogeyTools.lua` on each PC. It is
  not in git. Losing a player's characters is the worst possible bug.
- Layout changes need `ns.DB_VERSION` bumped in `Core.lua` plus a
  `migrations[n]` function. New optional fields need nothing.
- Settings are in `ns.db.settings`; "default on" settings treat nil as on.
  The Conversations history switch is account-wide. Turning it off clears
  only the current character's chat log. Compact uses `chatsCompact` and
  `chatsCompactSize`. Full keeps `chatsSize`.

## Two accounts, two PCs

- **Account sync** (`Sync.lua`): the two accounts talk over addon whispers
  while both are online. The wire format must stay backward compatible
  (append fields, tolerate missing ones, 255-byte messages).
- **PC sync** (`PCSync.ps1` + `PCSync.lua`): a hidden scheduled task copies
  each account's whole saved file through a OneDrive folder, only while WoW
  is closed, with backups in `_forever_\PoogeyTools Backups`. Clashes are
  merged in game at login from `PCSyncData.lua` (made per PC, gitignored).
  Never write the saved file while WoW is running.
- **Auto-update** (`AutoUpdate.ps1`): each PC's addon folder is a git
  checkout of the `live` branch, fast-forwarded every 15 minutes and by the
  "Play WoW" desktop shortcut. It skips when the checkout has uncommitted
  tracked changes, so don't leave edits uncommitted there. An addon manager
  once wiped the folder; if it is ever empty, re-clone `live`.

## Branches, builds and releases

- **`live`**: every finished, reviewed change is committed and pushed here
  right away, even before it is tested in game. Both PCs pull it.
- **`main`**: releases only. Merge `live` into `main` once the owner confirms
  the change works in game.
- In every `live` commit that changes a `.lua` or `.toc` file, set
  `ns.BUILD` in `Core.lua` to the UTC time as a plain number, no quotes
  (`ns.BUILD = 202612171742`). `Update.lua` compares it across PCs and
  accounts to show "Update available".
- **Releasing**: bump `## Version:` in the .toc, write the notes in
  `RELEASE_NOTES.md` (must contain the version number), merge to `main`.
  `.github/workflows/release.yml` builds the zip, tags `v<version>` and
  publishes the GitHub release by itself.
- `claude/...` branches are old per-task working branches. Their work was
  folded into `live` or replaced by later rewrites; don't merge them.

## How a change gets done

Follow "How to work on a feature" in `CLAUDE.md` step by step (it is the
master copy; this file doesn't repeat it). In short: design review, small
edits, `luacheck .` at 0/0, QA review, README and Guide updated, commit to
`live`, then tell the owner how to test it after `/reload`. There is no
test suite and no way to run the code outside the game.

The design and QA reviewer checklists live in `.claude/agents/*.md` (the
master copy) and `.codex/agents/*.toml` (the same text for Codex). Edit the
`.md` first and copy the change into the `.toml`. Any model can follow them
by hand.

## Current state (as of 2026-12-18)

- Auto-update and PC sync are set up on the main PC only. The second PC
  still has to run `Set-Up-Auto-Update.bat` and `Set-Up-PC-Sync.bat`, so
  the two PCs may behave differently until then.
- The recipe checklist (`/poogey book`) is not synced between accounts yet;
  it would need a new Sync field. The same goes for raid lockouts and
  boss bests.
- Most of the raid crew, raid plan and Raid Builder > Loot work (Dec 17-18) is
  on `live` but not yet tested in game, and not in a release.

## What the owner likes (design preferences)

- Plain player language everywhere: no code words in the UI, README or
  Guide. Keep replies to him short and non-technical.
- Big, visible buttons in fixed spots that don't move, on the left of rows.
  Often-used actions stay as buttons, not hidden in menus. Right-click menus
  are for the full list. Popups must not cover his Enchanting book.
- Put new views inside existing tabs; there are five tabs (Characters,
  Sales, Raid, Guide, Settings; he picked that on Dec 25); trade work lives in Conversations. Every new setting goes on the
  Settings page under its section.
- Few commands: he asked to "seriously consolidate" them (Dec 24). Nine are
  shown (`EVERYDAY` in `Core.lua`); the old ones still work but aren't
  advertised. New features get a button, not a command.
- Every button has a tooltip that says exactly what it does.
- One name per thing: the trade window is **Conversations**, finishing a
  customer is **Thanks**, stepping away is **Break**, the settings page is
  **Settings**.
- Nothing is sent to chat automatically (risk of a mute). The one exception
  the owner asked for is the party shout-out after an enchant trade, one plain
  line without tip jokes, which has a Settings switch.
- Move raid (RaidGroups.lua) moves many raid members between raid groups in
  one click because the owner asked for it; it never runs by itself.
- He wants all of his data synced between accounts and PCs (see "Current
  state" for what is not synced yet).

## Reporting bugs

The owner runs BugSack. `/poogey errors` opens a copyable report of Poogey
Tools errors (version, build, stack); ask him to paste that.

## Data sources

- Enchanting recipe list (`RecipeData.lua`) comes from Wowhead's Forever
  database (wowhead.com/forever, Enchanting spells and recipe items). Fix
  wrong names or sources there and only in `RecipeData.lua`.
