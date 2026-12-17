# BonkLoot 0.1.0

A master-looter helper for WoW Forever. You loot, the drops land in a side panel, one click announces
an item to the raid, one more click awards it, and every award is kept for a CSV export.

## Install
Copy the **BonkLoot** folder (the one containing BonkLoot.toc) into your Forever `Interface/AddOns` folder,
next to your other Forever addons, then `/reload`. Only you (the master looter) need it for the panel,
announce and history to work. Raiders just type MS or OS in raid chat.

## Using it
1. Loot a corpse as master looter. Anything rare+ lands in the panel (`/bl quality epic` to raise the bar).
   If Forever auto-loots straight to your bags, the "You receive loot" chat line adds it instead.
2. **Left-click an item**: sends a raid warning (raid chat if you are not leader/assist):
   `[BonkLoot] [item] - reply BiS | MS | Situational (S) | OS`
   plus a second line with the sim's BiS specs and `Roster fits: Boneless Horse (Feral cat, 0 good), ...`.
   Replies are case-insensitive; `s` or `situational` both work. BiS and MS awards count as good loot; S and OS do not.
   When you award: `[BonkLoot] [item] Awarded to Name. Open trade with YourName.` (the trade line is left out when the item was handed over by master loot).
   The candidate window opens and shows MS/OS replies as they arrive.
3. **Click a player's name** in that window, then confirm. If the loot window is open and they are in the
   master-loot list, the item is handed over; otherwise it is only recorded and the panel says "(trade it)".
4. Right-click an item to drop it from the panel, shift-click to link it in chat.
   **Fixing a mistake:** click an awarded item (or its Change button) to see who replied what. *Undo award* cancels it
   (history record and good-loot count are removed, raid is told); click a different name to move the award to them
   (raid sees a correction line); *Clear replies* wipes the replies before announcing again.
5. **Trading the item:** when you open a trade with an award winner, the addon puts their item(s) from your bags into
   the trade window. It never presses Accept; check the trade and accept it yourself. It does nothing in combat, with a
   busy cursor, with someone who has not won anything, or if the item is not in your bags. `/bl autotrade off` disables it.
   Once the trade completes and the item has left your bags, the panel stops saying "(trade it)".
6. `/bl export` shows the history as CSV. Ctrl+A, Ctrl+C, paste into your sheet.
   `/bl rosterexport` gives the roster with each player's total BiS/MS loot received.

### Candidate order
Sim BiS first (highest DPS gain), then near-BiS, then everyone else; ties go to whoever has received the **fewest
BiS / MS items** in total. Everyone starts at 0: totals come only from the loot history (the roster import ignores
any loot columns). Situational, OS, Alt and Disenchant awards never count.

## Connecting the artifact and the sheet
Addons cannot read the internet or Google Sheets while you play, so data goes in two ways:

* **Artifact data** (`ItemData.lua`): built from the artifact's `loot.json` (305 items, sims from WoWSims 1.0.69, Dec 16).
  When the artifact updates, run `python3 tools/build_data.py --loot path/to/new/loot.json`, then `/reload`.
* **Roster** (`Roster.lua`): built from `tools/roster.csv`. Either re-run the builder with
  `--sheet-url <your sheet link>` (sheet shared "anyone with the link can view") or `--roster downloaded.csv`,
  **or** do it in game: `/bl roster`, paste the sheet's cells or its CSV, click Import.
  Importing marks "now" as the baseline, so awards made afterwards count on top of the sheet's numbers.

## Commands
`/bl` panel - `/bl add [item]` - `/bl export` - `/bl rosterexport` - `/bl roster` - `/bl history [n]` - `/bl undo` -
`/bl test` (adds 4 random raid items to try it solo) - `/bl clear` - `/bl quality rare|epic` - `/bl rw on|off` -
`/bl minimap` (show/hide the minimap button).

**Options window:** `/bl opt` (also `/bl options`, `/bl o`), the cogwheel in the top right of the BonkLoot panel, or right-click the minimap button.
It has checkboxes for the settings and buttons for most commands (export history/roster, import roster, undo last award,
test items, and so on), plus a box to add an item by shift-click, name or ID.

**Loot History** (button on the panel, or `/bl h` or `/bl items`): the *All History* tab lists every award you recorded (the same data as Export history), and the *Current History* tab lists items you removed from the panel, which you can Restore with their replies and award intact. The *All History* tab is grouped by session (a raid night: a gap of more than 4 hours between awards starts a new one). Each session has a header with the date it started, how many items and which raids; click it to collapse or open it. The newest session starts open and older ones collapsed, and what you open or collapse is remembered. Both tabs have a Delete button per row (on a session header it deletes the whole session) (click asks first, shift-click deletes at once) and a Delete all button. Deleting only removes the record: the item itself is never touched, and a deleted award stops counting toward that player's loot.

**Import / export:** the options window pairs the buttons: Export history + Import history, Export roster + Import roster. Import history takes the same CSV Export history makes and adds any awards not already in the history (same date, player and item are skipped), so you can move your history between characters or back it up. `/bl import history` and `/bl import roster` open the same windows.

**Disenchant:** in an item's candidate window, press Disenchant when nobody wants it. It is recorded in the history (reply DE, never counted as loot for anyone) and announced in raid chat. Optionally set who disenchants (`/bl de set Name` or the options window): the item is then awarded to them and the trade window fills for them. Undo award reverses it.

**Auto-loot:** with "Auto-master-loot drops to me or the target below" on (options window, or `/bl autoloot on`), when you open a corpse as master looter every item at or above the minimum quality is given to you, so you can announce and trade it out. Stacking items that bind when picked up are left in the window (the game keeps a stack from being split to trade), as are items the client has not loaded yet and anything on the blacklist (`/bl blacklist add|remove|list`, or the "Blacklist Autoloot items" button in the options window). Stacks that do not bind on pickup are taken. By default the items go to you; pick another raid member in the options window ("Auto-loot goes to", or `/bl autoloot to Name`) and they receive the drops instead. They then have to trade the items to the winners, and the award message tells the raid to open trade with them.

Minimap button: left-click shows/hides the panel, right-click opens the options window, drag to reposition.

History is also saved to `WTF/Account/<name>/SavedVariables/BonkLoot.lua`.

## Honest status
* The logic (sim lookup, sorting, announce text, awards, counts, CSV, roster import, loot scan) is covered by
  `tools/test_addon.lua`: 47 checks against stubbed WoW functions, all passing.
* It has **not been run inside the Forever client**. The window layout and any Forever-specific API differences are untested.
  Use `/bl test` solo first, then a trash pull, before relying on it. If you hit a Lua error, send me the text.
* Not verified: whether Forever's master-loot auto-loot opens a normal loot window for `GiveMasterLoot`.
  If not, awards are recorded and you trade the item, which the panel flags.
* Tanks and healers have no sim data, so they show no fit; they still appear in the candidate list.
* "Delivered" is not tracked after a trade; it only records who you awarded to.
