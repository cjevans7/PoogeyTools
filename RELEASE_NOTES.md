New in 2.10.0:

Main window
- 5 tabs instead of 8: Characters holds Gold, Rep, Cooldowns, the new Bank view and Recipes; Sales holds Sales and Demand.
- Bank view: every character's bank and bags, synced between accounts. Space shows free slots and bank bags per character.
- A Cooldowns ready box that stays on screen.

Trade work mode
- The work button is now Clock in / Clock out, and Pause is now Lunch break / Back to work. `/poogey in` clocks in straight to the popped-out Board; `/poogey out` clocks out and closes it.
- BRB button for a quick break: tells your group, goes /afk with its own reply, pauses work; Back undoes it. Lunch break sets /dnd with a lunch reply. {time} in a reply is your back-by time (server time).
- Lunch break also pauses auto-decline and auto-invite.
- Row buttons now sit on the left. New Recipe button on Board and Requests rows.
- Party panel: your group members show at the top of the Board with bigger buttons; party joiners land on the Board, and a Book button sits in party chat.
- Click a row to whisper again, through the addon's own quick chat bar. Shift-click on rows, party members and party-chat names whispers your Enchanting link.
- Right-click menu has Crusader price for anyone when the Cru button isn't showing.
- A ty/thanks whisper after Ty, Poor, Remove or Clear done no longer puts someone back on Requests.
- The enchant popup sits under the trade window again; beside the Working window is an opt-in switch. With that switch on, mats-only trades get an Accept button on it.

Recipes
- Recipe sender: gather every recipe a buyer asked for into a basket, search by name or number, pick or type who gets them, and send. It can dock to the Enchanting window or be dragged anywhere, keeps your basket across /reload, and empties once everything is sent. `/poogey recipe` opens it.
- Recipes view (`/poogey book`): your Enchanting recipe checklist, what you have, what you're missing and where to get it, with real sources for WoW Forever.

Sales & Demand
- Best times: weekly totals strip, colour key and clearer labels. Shared week picker for Sales and Demand, sortable Top sellers, a flat Demand ranking.

Other
- Drag the game's trade and Enchanting windows anywhere; they reopen there. `/poogey resetwindows` puts them back.
- Disenchant results with chances, prices and mat icons on item tooltips.
- `/poogey errors`: a copyable Lua error report.
- PC sync passes Demand and Sales between PCs that are never in game together.

Fixes
- Craft cooldowns no longer jump to ~50 days.
- Trade.lua loads again (it was over Lua's local limit).
- Got you does the whole job again instead of only opening a whisper.
- Find a recipe's search box no longer opens hidden behind the main window.
- Sales tab builds again, and its columns no longer overlap with the skinned font.
