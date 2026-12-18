# Poogey Raid

A small addon for building raids with friends on WoW Forever. It shows who
anyone in your crew already whispered, and what they answered, so nobody
asks the same person twice. It talks to friends who run Poogey Raid or the
full Poogey Tools addon.

## Install

Unzip `PoogeyRaid-<version>.zip` into `_forever_\Interface\AddOns`. You
should end up with an `Interface\AddOns\PoogeyRaid` folder. Log in (or
`/reload`).

If you also run Poogey Tools, you don't need this: Poogey Tools does the
same thing (`/poogey crew`) and Poogey Raid stays off.

## Use it

1. Anyone in your party or raid running Poogey Raid or Poogey Tools is in
   your crew automatically while you're grouped (`/praid group off` turns
   that off). To share before you're grouped, add each friend once:
   `/praid add Kel`. They add you too (`/praid add YourName`, or `/poogey
   crew add YourName` in Poogey Tools).
2. Whisper people as usual while you build the raid. Your crew sees who
   you whispered and whether they answered, said yes, said no, were
   invited or joined. Crew you added by name also see the words of
   whispers with players on the raid plan or answering the raid ad
   (`/praid text off` stops it).
3. `/praid` opens the window: your crew (green = connected right now) and
   everyone the crew whispered in the last 2 hours, newest first.
4. If you whisper someone a crew mate asked in the last 15 minutes, or
   they whisper you, a "heads up" line in chat tells you who asked them.

Your crew has to be in your guild or your group, or online with the addon,
to swap news. Everything is forgotten after 2 hours.

## Raid plan

Crew you added by name (add everyone, and have them add you) share one raid
plan. Type `/praid raid` to see it.

- `/praid raid hyjal 9pm` (or `bd`, `ony`) starts or changes it. Anyone in
  the crew can change it; the newest change wins.
- `/praid raid coming Kel` (or `maybe`, `no`, `clear`) marks a player for
  everyone. `/praid raid with Kel Dee` notes they came together.
- `/praid raid post` posts the crew's LFG ad once (asks first if a crew mate
  just did). `/praid raid ad <text>` changes its wording for everyone.
- `/praid raid sr 0|1|2`: soft reserves each (0 = main spec over off spec).
- `/praid raid archive Kel` hides a player from the crew's lists for everyone
  (`restore Kel` brings them back; so does a whisper from them).

## Commands

| Command | What it does |
|---|---|
| `/praid` | Open or close the window |
| `/praid add <name>` / `remove <name>` | Add or remove a crew mate (first name) |
| `/praid list` | List your crew and who's connected |
| `/praid group off` / `group on` | Stop or start counting group members with the addon as crew |
| `/praid share off` / `share on` | Stop or start sharing who you whisper (or the tick box in the window) |
| `/praid text off` / `text on` | Stop or start sharing the words of recruiting whispers |
| `/praid msg <name> = <text>` | Share a copy-paste with your crew (`/praid msg` lists them) |
| `/praid name <name>` | Name your crew for everyone in it (`/praid name none` takes it off) |
| `/praid clear` | Forget who you whispered, here and on your crew's screens (or **Forget mine**) |
