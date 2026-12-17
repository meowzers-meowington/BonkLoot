# BonkLoot project notes (current: v0.15.5)

## What it is
WoW "Forever" client addon for a guild loot master who decides loot alone (not a council). Announces drops, collects replies,
awards, fills the trade window (never presses Accept), keeps loot history. Roster sheet: "Bonk Roster".

## User preferences / rules
- Always master looter. No "collect loot if not master looter" option, no `/bl any`.
- Announce: `[BonkLoot] [Item] - reply BiS | MS | Situational (S) | OS`. Replies BiS/MS/S/OS only (Pass and Alt removed v0.14.34).
- Award line: `[BonkLoot] [Item] Awarded to Winner. Open trade with Loot Master.`
- Group chat must be PLAIN TEXT: Forever drops colour codes. Colours only in addon windows/tooltips.
- Roster loot columns ignored on import; totals (BiS/MS + tier) come only from history. OS/S/DE do not count.
- Delete in history removes only the record, never the item. Awards must be undoable/reassignable.
- Old options window keeps ALL functionality; AddOns pages (Options > AddOns > BonkLoot) are an addition.
- No rank/trial concepts. Players awarded an item who are not on the roster are added automatically.

## Architecture
- Files (TOC order): ItemData, Roster, Core, UI, Options, RosterEditor. Namespace `local ADDON, BL = ...`. SavedVariables `BonkLootDB`.
- History: db.history = records (source of truth; new ones `pending`); db.cleared; Current History = pending+cleared not on panel;
  All History = saved records grouped in sessions (batch id or 4h gap). Queue saved on logout (savedQueue).
- Options.lua: section builders `secCollect/Announce/Trading/Minimap/Autoloot/Disenchant/AddItem/History/Roster/PanelTools/Danger`
  reused by the old window and the 7 AddOns pages (BonkLoot, Collecting loot, Announcing and trading, Loot history, Roster, Sim data, Panel).
  Sim data page: `BL:SimRows(mode, filter)`, `BL:SimSummary()`, `BL.SIM_VERSION = "1.0.69"` (hand-set; update when loot data is refreshed).
- Tooltips: `BL:AddSimLines(tt, itemId)` (BiS list with sim gains, close list) used on panel and history item tooltips.
- Roster window (RosterEditor.lua): editable Name/Class/Spec/Role, Sim, Loot columns; Tab moves between fields; resizable grip (db.rosterWinH).
- Data: tools/build_data.py builds ItemData.lua from tools/loot.json (316 items, 29 bosses, 31 builds, WoWSims 1.0.69).

## Dev / deploy
- Edit `/home/claude/BonkLoot/BonkLoot/`; tests: `cd /home/claude/BonkLoot && /tmp/claude-0/s/737088074770/scratchpad/luarun/runlua tools/test_addon.lua 2>&1 | grep -E "FAIL|passed|LUA ERROR"` (313 passing).
- Bump version in BonkLoot.toc and `BL.version` in Core.lua each release.
- Install: copy to /mnt/user-data/outputs/BonkLoot/, device_stage_files (mtimeMs), device_commit_files with expectedMtimeMs.
  Target `C:\Program Files (x86)\World of Warcraft\_forever_\Interface\AddOns\BonkLoot`. User then types /reload (restart if a file was added).
- Bash has no network (no installs). Saved variables only written on reload/logout (crash loses unsaved data).

## Unbuilt ideas
Loot-weight/attendance/consumable/enchant priority plan (unconfirmed by user); optional auto-move for master-loot items; crash-safety reminder.

## Client gotchas (learned the hard way)
- Forever client: `UnitName` / trade partner names return only the FIRST word of two-part names ("Khamira Dragonslayer" -> "Khamira").
  Use `BL:Key`, `FindPlayer` (exact key, else unique first-word match), `SameName`; never compare raw names.
- A literal `|` in chat must be sent as `||`. Colour escapes in group chat are silently dropped, so chat is plain text. When stripping
  escapes use exact patterns (`|c%x%x%x%x%x%x%x%x`, `|cn[%w_]+:`), never greedy `|c[%w:_]+` (it swallowed the next word).
- Saved variables are written only on /reload or logout; a client crash loses the session. Queue is saved on PLAYER_LOGOUT and relinked on load.
- `GetEffectiveScale` and CreateFrame are stubs in the offline harness: tests check logic only, never frame layout. Layout bugs (overlaps,
  spacing) only show in game, so ask the user for a screenshot and verify fixes that way.
- Settings pages use the retail `Settings.RegisterCanvasLayoutCategory` API with an `InterfaceOptions_AddCategory` fallback, wrapped in pcall.
  Page descriptions need measured height (`GetStringHeight`) or they overlap the controls below.
- A NEW file needs a full game restart; edits to existing files only need /reload.

## Verified in game vs not yet
Verified by user screenshots: spec-name line, class-coloured names in windows, reply menu + rarity colours, Already received tooltip,
plain-text announce, Current/All History tabs, roster window, AddOns pages (BonkLoot / Collecting loot / Loot history / Roster).
NOT verified in game: Sim data page, new sim tooltip block, roster Loot column and Tab navigation, resize grip, auto-move after a real trade,
auto-add to roster on award, reload persistence of the panel.

## How the user works with me
Short requests with screenshots; wants each change installed straight into the game folder, then told to /reload. Prefers plain wording,
no code talk. Iterates on UI looks (alignment, overlap, colours). Always keep the old features when adding new UI.
The BiS source is a claude.ai artifact I cannot read; the user supplies a zip export (extract to scratchpad) and tools/loot.json
is regenerated with `build_data.build_items('tools/loot.json')` only (leave Roster.lua alone).
