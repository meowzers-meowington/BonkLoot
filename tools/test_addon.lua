-- Offline test: stubs the WoW API and exercises the addon logic under plain Lua.
-- Run:  runlua tools/test_addon.lua   (from the BonkLoot folder)
unpack = unpack or table.unpack
local failures, passes = 0, 0
local realprint = print
local function check(cond, msg) if cond then passes = passes + 1 else failures = failures + 1; realprint("FAIL: " .. msg) end end

-- ---------- WoW stubs ----------
local sent, printed = {}, {}
local realprint = print
print = function(...) local t = {} for i = 1, select("#", ...) do t[#t+1] = tostring((select(i, ...))) end printed[#printed+1] = table.concat(t, " ") end
function time() return os.time() end
function date(f) return os.date(f) end
local function dummy()
  local state, t = { shown = false }, {}
  setmetatable(t, { __index = function(self, k)
    if k == "IsShown" then return function() return state.shown end end
    if k == "Show" then return function() state.shown = true end end
    if k == "Hide" then return function() state.shown = false end end
    if k == "SetShown" then return function(_, v) state.shown = v end end
    if k == "GetText" then return function() return rawget(self, "_text") or "" end end
    if k == "SetText" then return function(_, v) rawset(self, "_text", v) end end
    if k == "SetScript" then return function(_, ev, fn) local s = rawget(self, "_scripts") or {} rawset(self, "_scripts", s) s[ev] = fn end end
    if k == "GetPoint" then return function() return "CENTER", nil, "CENTER", 0, 0 end end
    if k:find("^Create") then return function() return dummy() end end
    return function(s) return s end
  end })
  return t
end
CreateFrame = function() return dummy() end
UIParent = dummy(); GameTooltip = dummy(); Minimap = dummy(); GetCursorPosition = function() return 100, 100 end
BackdropTemplateMixin = true
RAID_CLASS_COLORS = { WARRIOR = { r = .78, g = .61, b = .43 } }
StaticPopupDialogs = {}; SlashCmdList = {}
CANCEL = "Cancel"
LOOT_ITEM_SELF = "You receive loot: %s."; LOOT_ITEM_PUSHED_SELF = "You receive item: %s."
ChatEdit_InsertLink = function() end; IsShiftKeyDown = function() return false end
local popup
StaticPopup_Show = function(which, a1, a2, data) popup = { which = which, data = data } end
local blockMode = "none"   -- none | all | links
local echoFn
local timers = {}
C_Timer = { After = function(_, fn) timers[#timers + 1] = fn end }
local function flushTimers() local n = 0 while #timers > 0 and n < 50 do local f = table.remove(timers, 1) f() n = n + 1 end end
local opened
ChatFrame_OpenChat = function(text) opened = text end
local function validEscapes(m)
  local t = m:gsub("||", "")
  t = t:gsub("|c[%w:_]+", "")
  t = t:gsub("|r", "")
  t = t:gsub("|H", "")
  t = t:gsub("|h", "")
  return not t:find("|", 1, true)
end
SendChatMessage = function(msg, ch)
  if not validEscapes(msg) then error("SendChatMessage(): Invalid escape code in chat message") end
  sent[#sent + 1] = { msg = msg, ch = ch }
  local blocked = blockMode == "all" or (blockMode == "links" and msg:find("|H"))
  if not blocked and echoFn then echoFn(ch == "RAID_WARNING" and "CHAT_MSG_RAID_WARNING" or "CHAT_MSG_RAID", msg) end
end
local tradeNPC = nil
UnitName = function(u) if u == "NPC" then return tradeNPC end return "Bonk Leader" end
UnitClass = function() return "Warrior", "WARRIOR" end
UnitExists = function() return false end
UnitIsGroupLeader = function() return true end
UnitIsGroupAssistant = function() return false end

local raidNames = {}
local classOf = { Paladin = "PALADIN", Warrior = "WARRIOR", Shaman = "SHAMAN", Druid = "DRUID", Hunter = "HUNTER", Warlock = "WARLOCK", Mage = "MAGE", Priest = "PRIEST" }
local inRaid = false
GetNumGroupMembers = function() return inRaid and #raidNames or 0 end
IsInRaid = function() return inRaid end
IsInGroup = function() return inRaid end
GetRaidRosterInfo = function(i) local r = raidNames[i] return r.name, 0, 1, 60, r.class, classOf[r.class] end
local lootSlots, given = {}, {}
GetNumLootItems = function() return #lootSlots end
GetLootSlotLink = function(i) return lootSlots[i] end
LootSlotHasItem = function(i) return lootSlots[i] ~= nil end
GetLootSlotInfo = function(i) return "Interface\\Icons\\X" end
GetLootMethod = function() return "master", 0 end
GetMasterLootCandidate = function(slot, i) return raidNames[i] and (raidNames[i].name .. "-Realm") or nil end
GiveMasterLoot = function(slot, i) given[#given + 1] = { slot = slot, who = raidNames[i].name }; table.remove(lootSlots, slot) end

-- ---------- load addon ----------
local BL = {}
local base = "BonkLoot/"
for _, f in ipairs({ "ItemData.lua", "Roster.lua", "Core.lua", "UI.lua", "Options.lua", "RosterEditor.lua" }) do
  local chunk, err = loadfile(base .. f)
  if not chunk then realprint("SYNTAX ERROR in " .. f .. ": " .. tostring(err)); os.exit(1) end
  chunk("BonkLoot", BL)
end
local onEvent = rawget(BL.frame, "_scripts").OnEvent
echoFn = function(ev, msg) onEvent(BL.frame, ev, msg, "Bonk Leader") end
onEvent(BL.frame, "ADDON_LOADED", "BonkLoot")
check(BL.db ~= nil, "db initialised")
check(#BL.roster == 21, "roster loaded: " .. #BL.roster)
local nitems = 0 for _ in pairs(BL.Data.items) do nitems = nitems + 1 end
check(nitems > 300, "items loaded: " .. nitems)

local function byName(n) return BL.rosterIndex[BL.norm(n)] end
check(#byName("Tj Reej").builds == 1 and byName("Tj Reej").builds[1] == "warrior_dps__pre_bis_fury", "Fury resolves to fury build")
check(#byName("Chexmiss Blast").builds == 1 and byName("Chexmiss Blast").builds[1] == "hunter_dps__mm", "Marksman -> MM")
check(#byName("Lavan Demon").builds == 3, "Survival -> 3 SV builds")
check(#byName("Krisos Vox").builds == 1, "Arcane/Fire -> 1 build")
check(#byName("Tanner Unit").builds == 2, "Fire -> fire + ffb")
check(#byName("Lay St").builds == 2, "Ret -> 2 builds")
check(#byName("Pure Faith").builds == 0 and #byName("Matt Matt").builds == 0, "tank/healer get no DPS builds")
check(byName("Lavan Demon").trial == nil, "rank / trial no longer tracked")

local function idOf(name) for id, it in pairs(BL.Data.items) do if it.n == name then return id end end end
local function linkOf(id) return string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", id, BL.Data.items[id].n) end

-- ---------- solo (not grouped): whole roster is candidate pool ----------
local crown = idOf("Thaloruun, Crown of the Wild King")
local e = BL:AddEntry(linkOf(crown), nil, "test")
local cands = BL:Candidates(e)
check(cands[1].name == "Boneless Horse", "Crown goes first to Feral (got " .. cands[1].name .. ")")
check(cands[1].kind == "bis" and math.abs(cands[1].value - BL.Data.items[crown].w.druid_feralcat__defaults) < 0.01, "Feral value comes from the sim data")
local last = cands[#cands]
check(last ~= nil, "candidates listed")

-- fairness tie-break: four identical Fury; Tony War has 0 good, others 1 -> Tony first among Fury
local pelt = idOf("Eskhandar's Pelt")
local ep = BL:AddEntry(linkOf(pelt), nil, "test")
local c2 = BL:Candidates(ep)
local firstFury
for _, c in ipairs(c2) do if c.p.spec == "Fury" then firstFury = c.name break end end
check(firstFury ~= nil and BL:Counts(firstFury) == 0, "a Fury with the fewest items comes first (got " .. tostring(firstFury) .. ")")

-- ---------- grouped raid ----------
for _, p in ipairs(BL.roster) do raidNames[#raidNames + 1] = { name = p.name, class = p.class } end
raidNames[#raidNames + 1] = { name = "Random Pug", class = "Mage" }
inRaid = true
local present = BL:Present()
check(#present == 22, "present = raid members incl. pug (" .. #present .. ")")
local pug
for _, p in ipairs(present) do if p.name == "Random Pug" then pug = p end end
check(pug and pug.unknown, "unknown pug handled")

-- announce
BL:Announce(e)
check(#sent >= 1 and sent[1].ch == "RAID_WARNING", "first line is RAID_WARNING for leader")
check(sent[1].msg:find("^%[BonkLoot%] ") and sent[1].msg:find("reply BiS || MS || Situational (S) || OS", 1, true), "announce text uses escaped pipes")
check(validEscapes(sent[1].msg) and (not sent[2] or validEscapes(sent[2].msg)), "announce lines have no invalid escape codes")
check(#sent[1].msg <= 255, "line 1 length " .. #sent[1].msg)
check(sent[2] and sent[2].ch == "RAID" and #sent[2].msg <= 255, "roster line in RAID, len " .. (sent[2] and #sent[2].msg or -1))
realprint("  announce 1: " .. sent[1].msg)
realprint("  announce 2: " .. (sent[2] and sent[2].msg or "-"))

-- replies
BL:OnChat("MS", "Boneless Horse-Realm")
BL:OnChat("  os ", "Spin City")
BL:OnChat("hello", "Tj Reej")
BL:OnChat("[BonkLoot] stuff", "Bonk Leader")
check(e.resp["boneless horse"] == "MS" and e.resp["spin city"] == "OS" and not e.resp["tj reej"], "responses captured")

-- replies: bis / ms / s / situational / os, any case
do
  local t = BL:AddEntry(linkOf(crown), nil, "test")
  BL.active = t
  for word, want in pairs({ BiS = "BIS", MS = "MS", s = "S", S = "S", Situational = "S", SITUATIONAL = "S", sItUaTiOnAl = "S", Os = "OS", ["  ms  "] = "MS" }) do
    t.resp = {}
    BL:OnChat(word, "Tony War")
    check(t.resp["tony war"] == want, "reply '" .. word .. "' -> " .. want .. " (got " .. tostring(t.resp["tony war"]) .. ")")
  end
  t.resp = {}
  BL:OnChat("situational please", "Tony War")
  check(next(t.resp) == nil, "extra words are not a reply")
  BL.queue[#BL.queue] = nil
  BL.active = nil
end

-- grouping: BiS -> MS -> Situational -> OS, non-responders hidden unless asked
do
  local g = BL:AddEntry(linkOf(crown), nil, "test")
  g.resp = { ["tj reej"] = "OS", ["lay st"] = "S", ["boneless horse"] = "MS", ["spin city"] = "BIS", ["tony war"] = "MS" }
  local groups = BL:GroupedCandidates(g, false)
  local order = {}
  for _, gr in ipairs(groups) do order[#order + 1] = gr.key end
  check(table.concat(order, ",") == "BIS,MS,S,OS", "group order BiS,MS,S,OS (got " .. table.concat(order, ",") .. ")")
  local total = 0 for _, gr in ipairs(groups) do total = total + #gr.rows end
  check(total == 5, "only responders listed (" .. total .. ")")
  check(groups[2].rows[1].name == "Boneless Horse", "inside MS the better sim fit comes first")
  local all = BL:GroupedCandidates(g, true)
  local last = all[#all]
  check(last.key == "NONE" and #last.rows > 5, "show everyone adds the non-responders")
  local none = BL:AddEntry(linkOf(crown), nil, "test")
  check(#BL:GroupedCandidates(none, false) == 0, "nobody listed before anyone replies")
  BL:OpenAward(g); BL:RefreshUI()
  BL:OpenAward(none); BL:RefreshUI()
  BL.queue[#BL.queue] = nil; BL.queue[#BL.queue] = nil
end

-- options window
do
  do
    local ri = BL:SimRows("items", "")
    check(#ri == nitems, "sim page lists every item (" .. #ri .. ")")
    check(#BL:SimRows("items", "feral") > 0, "sim item filter by spec works")
    check(#BL:SimRows("items", "zzzz-nothing") == 0, "sim filter with no match is empty")
    local nb = 0 for _ in pairs(BL.Data.builds) do nb = nb + 1 end
    check(#BL:SimRows("builds", "") == nb, "sim page lists every build")
    check(#BL:SimRows("roster", "") == #BL.roster, "sim page lists every raider")
    local n, b, bl, m, tot = BL:SimSummary()
    check(n == nitems and bl == nb and tot == #BL.roster and m <= tot, "sim summary numbers")
    local tt = { lines = 0, SetText = function() end, AddLine = function(self) self.lines = self.lines + 1 end }
    for _, mode in ipairs({ "items", "builds", "roster" }) do BL:SimRows(mode, "")[1].tip(tt) end
    check(tt.lines > 0, "sim row tooltips build")
  end
  do
    local tt = { n = 0, SetText = function() end, AddLine = function(self, s) self.n = self.n + 1; self.last = s end }
    local anyId; for id, it in pairs(BL.Data.items) do if next(it.w) then anyId = id break end end
    check(BL:AddSimLines(tt, anyId) and tt.n >= 2, "item tooltip gets the sim detail lines")
    check(BL:AddSimLines(tt, 999999999) == false, "unknown item adds nothing")
  end
  do
    -- grouped panel order
    local function firstWith(pred) local ids = {} for id, it in pairs(BL.Data.items) do if pred(it) then ids[#ids + 1] = id end end table.sort(ids) return ids[1] end
    local savedQ = BL.queue
    BL.queue = {}
    local function add(id) return BL:AddEntry(linkOf(id), nil, "test") end
    local ids = {
      tokC = firstWith(function(it) return it.slot:find("token for hunter") and it.slot:find("head") end),
      tokA = firstWith(function(it) return it.slot:find("token for paladin") and it.slot:find("feet") end),
      tokB = firstWith(function(it) return it.slot:find("token for warrior") and it.slot:find("head") end),
      two = firstWith(function(it) return it.slot:find("^Two%-hand") end),
      one = firstWith(function(it) return it.slot:find("^One%-hand") or it.slot:find("^Main hand") end),
      ring = firstWith(function(it) return it.slot == "Ring" end),
      head = firstWith(function(it) return it.slot == "Head" end),
      feet = firstWith(function(it) return it.slot == "Feet" end),
    }
    for _, k in ipairs({ "tokC", "ring", "two", "tokA", "feet", "one", "tokB", "head" }) do add(ids[k]) end
    local disp = BL:GroupedQueue()
    local heads, seq = {}, {}
    for _, d in ipairs(disp) do
      if d.header then heads[#heads + 1] = d.header else seq[#seq + 1] = d.entry.id end
    end
    check(heads[1] == "Weapons", "weapons come first (" .. tostring(heads[1]) .. ")")
    local posOf = {}
    for i, id in ipairs(seq) do posOf[id] = i end
    check(posOf[ids.one] < posOf[ids.two], "one-hands before two-hands")
    check(posOf[ids.ring] < posOf[ids.tokA], "accessories before tier tokens")
    check(posOf[ids.tokA] < posOf[ids.tokB] and posOf[ids.tokB] < posOf[ids.tokC], "tokens: paladin/rogue/priest, then warrior/shaman/warlock, then hunter/mage/druid")
    local hasTokHeads = 0 for _, h in ipairs(heads) do if h:find("^Tier tokens") then hasTokHeads = hasTokHeads + 1 end end
    check(hasTokHeads == 3, "three token groups (" .. hasTokHeads .. ")")
    check(posOf[ids.head] < posOf[ids.feet] or BL:TypeGroup(BL.queue[5]) ~= BL:TypeGroup(BL.queue[8]), "head before feet inside an armor group")
    do -- a token the data does not know yet is placed by its name
      local g1 = BL:TypeGroup({ id = 999000001, name = "Corrupted Gauntlets of the Harbinger", link = "" })
      local g2 = BL:TypeGroup({ id = 999000002, name = "Corrupted Helm of the Sentinel", link = "" })
      local g3 = BL:TypeGroup({ id = 999000003, name = "Corrupted Legguards of the Warden", link = "" })
      check(g1 == "tokenB" and g2 == "tokenA" and g3 == "tokenC", "unknown corrupted tokens grouped by name")
    end
    check(#BL.queue == 8 and BL.queue[1].id == ids.tokC, "queue order itself is untouched")
    BL.queue = savedQ
  end
  check(BL.settingsPages and #BL.settingsPages == 7, "AddOns settings pages built (" .. tostring(BL.settingsPages and #BL.settingsPages) .. ")")
  check(BL.optionControls and #BL.optionControls >= 14, "options controls built (" .. tostring(BL.optionControls and #BL.optionControls) .. ")")
  for _, word in ipairs({ "opt", "options", "o" }) do
    BL.optionsFrame = nil
    SlashCmdList.BONKLOOT(word)
    SlashCmdList.BONKLOOT(word)
  end
  check(true, "/bl opt, /bl options, /bl o all run")
  -- every checkbox writes the setting it claims to
  local byLabel = {}
  for _, c in ipairs(BL.optionControls) do byLabel[c.label] = c end
  local function flip(label, key, invert)
    local c = byLabel[label]
    check(c ~= nil, "control exists: " .. label)
    if not c then return end
    local before = c.get()
    c.set(not before)
    check(c.get() == (not before), "checkbox '" .. label .. "' changes its setting")
    c.set(before)
  end
  flip("Use raid warning when I am leader / assist")
  flip("Add a second line with sim BiS specs and roster fits")
  flip("Announce the winner in chat")
  flip("Fill the trade window with the winner's item")
  flip("Show the minimap button")
  check((BL.optionMaxX or 999) <= 410 - 16, "option buttons fit inside the window (right edge " .. tostring(BL.optionMaxX) .. ")")
  -- quality cycle
  local q = byLabel["Minimum quality"]
  BL.db.minQuality = 3; q.set(4); check(BL.db.minQuality == 4, "quality dropdown sets epic")
  q.set(2); check(BL.db.minQuality == 2, "quality dropdown sets uncommon")
  q.set(99); check(BL.db.minQuality == 5, "quality is clamped to legendary")
  q.set(0); check(BL.db.minQuality == 0, "quality dropdown sets poor")
  check(#BL.QUALITIES == 6, "dropdown lists every quality")
  -- group loot threshold follows the setting, only for the leader
  do
    local applied
    local sv = { IsInGroup, UnitIsGroupLeader, SetLootThreshold }
    IsInGroup = function() return true end
    UnitIsGroupLeader = function() return true end
    SetLootThreshold = function(n) applied = n end
    BL.db.syncThreshold = true
    BL:SetMinQuality(3); check(applied == 3, "leader: loot threshold set to rare")
    applied = nil; UnitIsGroupLeader = function() return false end
    BL:SetMinQuality(4); check(applied == nil, "not leader: threshold left alone")
    UnitIsGroupLeader = function() return true end
    BL.db.syncThreshold = false; BL:SetMinQuality(2); check(applied == nil, "sync off: threshold left alone")
    BL.db.syncThreshold = true
    IsInGroup, UnitIsGroupLeader, SetLootThreshold = sv[1], sv[2], sv[3]
  end
  BL.db.minQuality = 3
  -- buttons run the matching commands
  BL.queue = {}
  byLabel["Add 4 test items"].run()
  check(#BL.queue == 4, "Add 4 test items button works")
  byLabel["Empty the panel"].run()
  check(#BL.queue == 0, "Empty the panel button works")
  check(byLabel["Reset chat method"] == nil and byLabel["Test chat line"] == nil, "chat method / test line buttons removed")
  BL.db.history = {}
  byLabel["Print status"].run()
  byLabel["Export history"].run(); byLabel["Export roster"].run(); byLabel["Import roster"].run()
  check(byLabel["Show history in chat"] == nil and byLabel["Undo last award"] == nil, "undo-last and history-in-chat buttons removed from options")
  BL:RefreshOptions()
  check(true, "all option buttons ran without error")
  -- add-by-hand box
  local box = byLabel["Add item"].widget
  box:SetText("Eskhandar's Pelt")
  byLabel["Add item"].run()
  check(#BL.queue == 1, "Add item box adds by name")
  BL.queue = {}
end

-- disenchanter dropdown: group members, class coloured
do
  local saveNames, saveRaid = raidNames, inRaid
  raidNames = { { name = "Zed Mage", class = "Mage" }, { name = "Amy Warrior", class = "Warrior" } }
  inRaid = true
  local m = BL:GroupMembers()
  check(#m == 2 and m[1].name == "Amy Warrior" and m[2].name == "Zed Mage", "group members listed, sorted")
  check(BL:ClassHex("WARRIOR") == "|cffc79b6e" or BL:ClassHex("WARRIOR"):find("^|cff%x%x%x%x%x%x$") ~= nil, "class colour escape")
  check(BL:ClassHex("Nonsense") == "|cffffffff", "unknown class is white")
  inRaid = false
  local r = BL:GroupMembers()
  check(#r == #BL.roster + 1, "not grouped: you plus the roster listed (" .. #r .. ")")
  local d = nil
  for _, c in ipairs(BL.optionControls) do if c.label == "Disenchanter" then d = c end end
  check(d ~= nil, "disenchanter dropdown exists")
  d.set("Tj Reej"); check(BL.db.deName == "Tj Reej", "dropdown sets the disenchanter")
  d.refresh()
  d.set(""); check(BL.db.deName == "", "picking yourself clears the disenchanter")
  d.set("Bonk Leader"); check(BL.db.deName == "", "/bl de set <my own name> means keep it")
  -- party: my own class is read correctly (this used to come back empty)
  local saveUC = UnitClass
  UnitClass = function() return "Mage", "MAGE" end
  inRaid = false
  local sg, sr = GetNumGroupMembers, IsInRaid
  GetNumGroupMembers = function() return 2 end; IsInRaid = function() return false end
  local pm = BL:GroupMembers()
  local mine
  for _, x in ipairs(pm) do if x.class == "MAGE" then mine = x end end
  check(mine ~= nil, "party: own class comes through for colouring")
  GetNumGroupMembers, IsInRaid, UnitClass = sg, sr, saveUC
  raidNames, inRaid = saveNames, saveRaid
end

-- auto-loot target
do
  local saveNames, saveRaid, saveGI = raidNames, inRaid, GetItemInfo
  raidNames = { { name = "Bonk Leader", class = "Paladin" }, { name = "Shep Felfoot", class = "Warrior" } }
  inRaid = true
  GetItemInfo = function(l) return "x", l, 4, 60, 0, "Misc", "Junk", 1, "", 0, 0, 0, 0, 1 end
  local function lk(id, n) return "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[" .. n .. "]|h|r" end
  BL.queue = {}; BL.lootOpen = false; given = {}
  BL.db.autoLoot = true
  SlashCmdList.BONKLOOT("autoloot to Shep Felfoot")
  check(BL.db.autoLootTarget == "Shep Felfoot", "/bl autoloot to sets the target")
  lootSlots = { lk(8001, "Sword") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 1 and given[1].who == "Shep Felfoot", "auto-loot gave the item to the target")
  check(BL.queue[1] and BL.queue[1].holder == "Shep Felfoot", "entry remembers who holds it")
  onEvent(BL.frame, "LOOT_CLOSED")
  BL:Award(BL.queue[1], "Bonk Leader")
  local msg = sent[#sent].msg
  check(msg:find("Open trade with Shep Felfoot", 1, true) ~= nil, "award says to trade with the holder")
  check(BL.queue[1].delivered == false or BL.queue[1].delivered == nil, "not delivered yet")
  -- target not in the master-loot list: item stays in the window
  BL.queue = {}; given = {}
  SlashCmdList.BONKLOOT("autoloot to Nobody Here")
  lootSlots = { lk(8002, "Shield") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 0 and #lootSlots == 1, "missing target: item left in the window")
  onEvent(BL.frame, "LOOT_CLOSED")
  -- picking yourself resets to you
  SlashCmdList.BONKLOOT("autoloot to Bonk Leader")
  check(BL.db.autoLootTarget == "", "target = me stored as empty")
  BL.queue = {}; given = {}
  lootSlots = { lk(8003, "Ring") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 1 and given[1].who == "Bonk Leader" and not BL.queue[1].holder, "default target is you")
  onEvent(BL.frame, "LOOT_CLOSED")
  local found = false
  for _, c in ipairs(BL.optionControls) do if c.label == "Auto-loot target" then found = true end end
  check(found, "auto-loot target dropdown exists")
  BL.db.autoLoot = false; BL.db.autoLootTarget = ""; BL.queue = {}; lootSlots = {}; given = {}
  raidNames, inRaid, GetItemInfo = saveNames, saveRaid, saveGI
end

-- history sessions
do
  local saveH, saveS = BL.db.history, BL.db.sessionState
  local H = 3600
  local base = 1700000000
  BL.db.sessionState = {}
  BL.db.history = {
    { t = base, date = "2026-12-14 19:00:00", player = "A", item = "one", itemId = 1, raid = "Hyjal Summit" },
    { t = base + H, date = "2026-12-14 20:00:00", player = "B", item = "two", itemId = 2, raid = "Hyjal Summit" },
    { t = base + 10 * H, date = "2026-12-15 05:00:00", player = "C", item = "three", itemId = 3, raid = "Onyxia's Lair" },
    { t = base + 11 * H, date = "2026-12-15 06:00:00", player = "D", item = "four", itemId = 4, raid = "Onyxia's Lair" },
    { t = base + 12 * H, date = "2026-12-15 07:00:00", player = "E", item = "five", itemId = 5, raid = "Onyxia's Lair" },
  }
  local ss = BL:Sessions()
  check(#ss == 2, "5 awards split into 2 sessions by the 4 hour gap (" .. #ss .. ")")
  check(ss[1].first.player == "C" and #ss[1].recs == 3 and ss[2].first.player == "A" and #ss[2].recs == 2, "newest session first, awards in order within it")
  check(BL:SessionOpen(ss[1], true) == true and BL:SessionOpen(ss[2], false) == false, "newest open, older collapsed by default")
  BL:ToggleSession(ss[2], false)
  check(BL:SessionOpen(ss[2], false) == true, "clicking an older session opens it")
  BL:ToggleSession(ss[2], false)
  check(BL:SessionOpen(ss[2], false) == false, "and collapses it again")
  BL:ToggleCleared(); BL:RefreshCleared()
  check(BL:DeleteSession(ss[2]) == 2 and #BL.db.history == 3, "delete a session removes only its awards")
  -- records with no timestamp group by calendar day
  BL.db.history = {
    { date = "2026-12-01 10:00:00", player = "A", item = "x" }, { date = "2026-12-01 11:00:00", player = "B", item = "y" },
    { date = "2026-12-02 10:00:00", player = "C", item = "z" },
  }
  check(#BL:Sessions() == 2, "records without a time group by day")
  BL.db.history, BL.db.sessionState = saveH, saveS
end

-- history import / export round trip
do
  BL.queue = {}
  BL.db.history = {}
  local e1 = BL:AddEntry("|cffa335ee|Hitem:19023::::::::60:::::|h[Round Trip, Ring]|h|r", nil, "test")
  BL:Award(e1, "Tj Reej")
  local e2 = BL:AddEntry("|cffa335ee|Hitem:19024::::::::60:::::|h[Second Thing]|h|r", nil, "test")
  BL:Award(e2, "Khamira Dragonslayer")
  local csv = BL:HistoryCSV()
  local n = #BL.db.history
  check(BL:DeleteAllAwards() == n and #BL.db.history == 0, "history emptied before import")
  check(BL:ImportHistory(csv) and #BL.db.history == n, "history import restores every award (" .. #BL.db.history .. ")")
  check(BL.db.history[1].player and BL.db.history[1].itemId == 19023 and BL.db.history[1].link:find("Hitem:19023", 1, true), "imported record has player, item id and a link")
  check(BL:ImportHistory(csv) and #BL.db.history == n, "importing the same file again adds nothing")
  local ok, why = BL:ImportHistory("hello world")
  check(ok == false, "garbage history text is rejected")
  check(BL:ImportHistory("Player,Item\nSome One,Thing") and #BL.db.history == n + 1, "minimal header (Player, Item) works")
  SlashCmdList.BONKLOOT("h"); SlashCmdList.BONKLOOT("h")
  SlashCmdList.BONKLOOT("import history"); SlashCmdList.BONKLOOT("import roster"); SlashCmdList.BONKLOOT("importhistory"); SlashCmdList.BONKLOOT("roster")
  BL.db.history = {}; BL.queue = {}
end

-- loot history window: awards tab
do
  BL.queue = {}
  local before = #BL.db.history
  local ha = BL:AddEntry("|cffa335ee|Hitem:19022::::::::60:::::|h[HistoryTest]|h|r", nil, "test")
  BL:Award(ha, "Tj Reej")
  local rec = BL.db.history[#BL.db.history]
  BL:ToggleCleared(); BL:RefreshCleared()
  check(BL:DeleteAward(rec) and #BL.db.history == before, "delete one award record")
  check(BL:DeleteAward(rec) == false, "deleting an award twice is harmless")
  BL:Award(ha, "Tj Reej") -- already has a winner: ignored
  BL:UndoAward(ha, true)
  local keep = BL.db.history
  BL.db.history = { { player = "A", item = "x", t = 1 }, { player = "B", item = "y", t = 2 } }
  check(BL:DeleteAllAwards() == 2 and #BL.db.history == 0, "delete all awards")
  BL.db.history = keep
  BL.db.cleared = { { link = "x" }, { link = "y" } }
  check(BL:DeleteAllCleared() == 2 and #BL.db.cleared == 0, "delete all cleared")
  BL.queue = {}
end

-- cleared items: archive + restore keep replies and awards
do
  BL.queue = {}; BL.db.cleared = {}
  local e = BL:AddEntry("|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r", nil, "test")
  e.resp["Bonk"] = { tag = "MS" }
  e.winner = "Bonk"
  BL:Remove(e)
  check(#BL.queue == 0 and #BL.db.cleared == 1, "remove moves item to cleared list")
  local f = BL:AddEntry("|cffa335ee|Hitem:19020::::::::60:::::|h[Other]|h|r", nil, "test")
  BL:ClearDone()
  check(#BL.queue == 1 and #BL.db.cleared == 1, "clear done keeps unawarded item")
  BL:ClearAll()
  check(#BL.queue == 0 and #BL.db.cleared == 2, "clear all archives everything")
  BL:ToggleCleared(); BL:RefreshCleared()
  BL:Restore(e)
  check(#BL.queue == 1 and #BL.db.cleared == 1 and BL.queue[1] == e, "restore puts item back")
  check(e.winner == "Bonk" and e.resp["Bonk"] and e.resp["Bonk"].tag == "MS", "restore keeps replies and award")
  local keepE = BL:AddEntry("|cffa335ee|Hitem:19021::::::::60:::::|h[ToDelete]|h|r", nil, "test")
  BL:Remove(keepE)
  local nBefore = #BL.db.cleared
  check(BL:DeleteCleared(keepE) and #BL.db.cleared == nBefore - 1, "delete removes an item from the cleared list for good")
  check(BL:DeleteCleared(keepE) == false, "deleting twice is harmless")
  SlashCmdList.BONKLOOT("clear"); SlashCmdList.BONKLOOT("items")
  check(#BL.db.cleared == 2, "/bl clear archives, /bl items runs")
  for i = 1, 120 do local x = BL:AddEntry("|cffa335ee|Hitem:" .. (30000 + i) .. "::::::::60:::::|h[X" .. i .. "]|h|r", nil, "test"); BL:Remove(x) end
  check(#BL.db.cleared == 100, "cleared list capped at 100")
  BL.queue = {}; BL.db.cleared = {}
end

-- disenchant
do
  BL.queue = {}; BL.db.deName = ""
  local before = #BL.db.history
  local d1 = BL:AddEntry(linkOf(crown), nil, "manual")
  BL:MarkDisenchant(d1)
  check(d1.de and d1.winner == "Disenchant" and d1.delivered, "no disenchanter: kept by me, nothing to trade")
  local rec = BL.db.history[#BL.db.history]
  check(#BL.db.history == before + 1 and rec.resp == "DE" and rec.counts == false, "history records DE, not counted")
  local g0 = BL:Counts("Tj Reej")
  check(BL.db.history[#BL.db.history].player == "Disenchant", "DE record is not attributed to a player")
  BL:UndoAward(d1)
  check(not d1.de and d1.winner == nil and #BL.db.history == before, "undo removes the disenchant mark")
  SlashCmdList.BONKLOOT("de set Tj Reej")
  check(BL.db.deName == "Tj Reej", "/bl de set stores the name")
  BL:MarkDisenchant(d1)
  check(d1.winner == "Tj Reej" and d1.delivered == false, "disenchanter set: awarded to them, trade pending")
  check(BL:Counts("Tj Reej") == g0, "disenchant does not add to their loot count")
  SlashCmdList.BONKLOOT("de set")
  check(BL.db.deName == "", "/bl de set with no name clears it")
  BL.queue = {}
end

-- shift-click into our edit boxes
do
  local box = BL.optionEdit
  local inserted = {}
  box.HasFocus = function() return true end
  box.Insert = function(_, t) inserted[#inserted + 1] = t end
  local l = "|cffa335ee|Hitem:19019::::::::60:::::|h[Thunderfury]|h|r"
  BL:OnLinkClicked(l)
  check(#inserted == 1 and inserted[1] == l, "shift-clicked link is inserted into the focused box")
  BL:OnLinkClicked("just some text"); check(#inserted == 1, "non-link text is ignored")
  box.HasFocus = function() return false end
  BL:OnLinkClicked(l); check(#inserted == 1, "unfocused box gets nothing")
  box.HasFocus = nil; box.Insert = nil
end

-- trade window auto-fill
do
  -- /bl trade explains itself and the double trigger (event + frame hook) only fills once
  local _t = 100
  GetTime = function() _t = _t + 10 return _t end
  local bags = { [0] = { 111, 278488, 222 }, [1] = { 278488, 333 } }  -- itemIDs per slot
  local tradeSlots, picked, accepted = {}, nil, false
  local cursor = false
  local combat = false
  C_Container = {
    GetContainerNumSlots = function(b) return bags[b] and #bags[b] or 0 end,
    GetContainerItemID = function(b, sl) return bags[b] and bags[b][sl] end,
    PickupContainerItem = function(b, sl) picked = { b, sl }; cursor = true end,
    GetContainerItemInfo = function() return { isLocked = false } end,
  }
  GetTradePlayerItemInfo = function(i) return tradeSlots[i] end
  ClickTradeButton = function(i)
    if cursor and picked then tradeSlots[i] = "item"; bags[picked[1]][picked[2]] = 0; cursor = false; picked = nil end
  end
  CursorHasItem = function() return cursor end
  ClearCursor = function() cursor = false; picked = nil end
  InCombatLockdown = function() return combat end
  AcceptTrade = function() accepted = true end
  TradeFrame = dummy()
  TradeFrame:Show()

  local function reset() tradeSlots = {}; cursor = false; picked = nil; combat = false; bags = { [0] = { 111, 278488, 222 }, [1] = { 278488, 333 } } end
  BL.queue = {}
  local t = BL:AddEntry(linkOf(crown), nil, "manual")
  BL:Award(t, "Tj Reej")
  check(t.winner == "Tj Reej" and not t.delivered, "award waiting for a trade")

  -- wrong partner: nothing happens
  reset(); tradeNPC = "Lay St"
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "trade with someone else is left alone")

  -- cursor busy: nothing happens
  reset(); tradeNPC = "Tj Reej"; cursor = true
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "busy cursor is left alone")

  -- in combat: nothing happens
  reset(); tradeNPC = "Tj Reej"; combat = true
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "combat is left alone")

  -- autotrade off: nothing happens
  reset(); tradeNPC = "Tj Reej"; BL.db.autoTrade = false
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "autotrade off is respected")
  BL.db.autoTrade = true

  -- trade window not actually open: nothing happens
  reset(); tradeNPC = "Tj Reej"; TradeFrame:Hide()
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "closed trade window is left alone")
  TradeFrame:Show()

  -- the real thing
  reset(); tradeNPC = "Tj Reej"
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(tradeSlots[1] == "item", "winner's item placed in trade slot 1")
  check(accepted == false, "Accept is never pressed")
  check(t.tradePlaced ~= nil, "placement remembered")

  -- trade closes with the item gone from bags -> delivered
  onEvent(BL.frame, "TRADE_CLOSED"); flushTimers()
  check(t.delivered == true, "marked delivered once the item left the bags")
  local onPanel = false
  for _, q in ipairs(BL.queue) do if q == t then onPanel = true end end
  local inCleared = false
  for _, q in ipairs(BL.db.cleared) do if q == t then inCleared = true end end
  check(not onPanel and inCleared, "a traded item leaves the panel and lands in Current History")

  -- stackable item: only ONE is traded out of a stack, and delivery is still noticed
  do
    local saveC, saveClick, saveQ = {}, ClickTradeButton, BL.queue
    for k, v in pairs(C_Container) do saveC[k] = v end
    local stack = { [0] = { 5555 } }
    local counts = { [0] = { 5 } }
    local splitCalled, picked2 = nil, false
    C_Container.GetContainerNumSlots = function(b) return stack[b] and #stack[b] or 0 end
    C_Container.GetContainerItemID = function(b, sl) return stack[b] and stack[b][sl] end
    C_Container.GetContainerItemInfo = function(b, sl) return { isLocked = false, stackCount = counts[b] and counts[b][sl] or 1 } end
    C_Container.PickupContainerItem = function() picked2 = true; cursor = true end
    C_Container.SplitContainerItem = function(b, sl, n) splitCalled = n; cursor = true; picked = { b, sl }
      counts[b][sl] = counts[b][sl] - n end
    ClickTradeButton = function(i) if cursor then tradeSlots[i] = "item"; cursor = false; picked = nil end end
    BL.queue = {}
    local oil = BL:AddEntry("|cffffffff|Hitem:5555::::::::60:::::|h[Wizard Oil]|h|r", nil, "manual")
    BL:Award(oil, "Tj Reej")
    tradeSlots = {}; cursor = false; tradeNPC = "Tj Reej"
    onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    check(splitCalled == 1 and picked2 == false, "stack: only one item split off, whole stack not picked up")
    check(tradeSlots[1] == "item", "stack: item placed in trade")
    onEvent(BL.frame, "TRADE_CLOSED"); flushTimers()
    check(oil.delivered == true, "stack: delivery detected from item count (4 < 5)")
    for k in pairs(C_Container) do C_Container[k] = nil end
    for k, v in pairs(saveC) do C_Container[k] = v end
    ClickTradeButton, BL.queue = saveClick, saveQ
  end

  -- /bl trade explains what it sees; event + frame hook firing together only fills once
  do
    local saveQ3 = BL.queue
    BL.queue = {}
    local x = BL:AddEntry(linkOf(crown), nil, "manual")
    BL:Award(x, "Tj Reej")
    reset(); tradeNPC = "Tj Reej"
    local b = #printed
    SlashCmdList.BONKLOOT("trade"); flushTimers()
    local said = false
    for i = b + 1, #printed do if printed[i]:find("trade check", 1, true) then said = true end end
    check(said, "/bl trade prints what it sees")
    check(tradeSlots[1] == "item", "/bl trade fills the window")
    x.tradePlaced = nil; x.delivered = nil; reset()
    local n = 0
    local oldClick = ClickTradeButton
    ClickTradeButton = function(i) n = n + 1; return oldClick(i) end
    GetTime = (function() local c = 5000 return function() c = c + 0.1 return c end end)()
    onEvent(BL.frame, "TRADE_SHOW"); onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    ClickTradeButton = oldClick
    check(n == 1, "double trigger fills the trade only once (" .. n .. ")")
    _t = 20000
    GetTime = function() _t = _t + 10 return _t end
    BL:UndoAward(x)
    BL.queue = saveQ3
  end

  -- the trade window shows only the first word of a two-word name
  do
    local saveQ4 = BL.queue
    BL.queue = {}
    local y = BL:AddEntry(linkOf(crown), nil, "manual")
    BL:Award(y, "Khamira Dragonslayer")
    reset(); tradeNPC = "Khamira"
    onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    check(tradeSlots[1] == "item", "one-word trade name matches 'Khamira Dragonslayer'")
    reset(); tradeNPC = "Khamiraa"; y.tradePlaced = nil
    onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    check(next(tradeSlots) == nil, "different one-word name does not match")
    BL:UndoAward(y)
    BL.queue = saveQ4
  end

  -- trade opens with a person who has no award: says so instead of staying silent
  do
    local saveQ2 = BL.queue
    BL.queue = {}
    local lone = BL:AddEntry(linkOf(crown), nil, "manual")
    BL:Award(lone, "Tj Reej")
    tradeNPC = "Somebody Else"
    local before = #printed
    onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    check(#printed > before, "wrong-partner trade prints which winner is awaited")
    BL:UndoAward(lone)
    BL.queue = saveQ2
  end
  check(BL.db.history[#BL.db.history].how == nil, "trade does not add a method to history")

  -- a second trade with the same person does not add it again
  reset(); tradeNPC = "Tj Reej"
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil, "delivered item is not offered again")

  -- trade cancelled: not marked delivered, can try again
  local t2 = BL:AddEntry(linkOf(crown), nil, "manual")
  BL:Award(t2, "Lay St")
  reset(); tradeNPC = "Lay St"
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(tradeSlots[1] == "item", "second winner's item placed")
  -- cancel: item returns to bags
  bags[0][2] = 278488
  onEvent(BL.frame, "TRADE_CLOSED"); flushTimers()
  check(not t2.delivered and t2.tradePlaced == nil, "cancelled trade is not counted as delivered")

  -- item not in bags (someone else looted it)
  local t3 = BL:AddEntry(linkOf(idOf("Moonsplitter Cord")), nil, "manual")
  BL:Award(t3, "Spin City")
  reset(); tradeNPC = "Spin City"
  onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
  check(next(tradeSlots) == nil and not t3.tradePlaced, "item missing from bags: nothing placed")

  -- two awards to the same player: the game confirms a slot late, so they must go into different slots
  do
    local clicks, held = {}, nil
    reset(); tradeNPC = "Tj Reej"
    BL.queue = {}
    local d1 = BL:AddEntry(linkOf(278488), nil, "manual")
    local d2 = BL:AddEntry(linkOf(278488), nil, "manual")
    BL:Award(d1, "Tj Reej"); BL:Award(d2, "Tj Reej")
    local oldGet, oldClick = GetTradePlayerItemInfo, ClickTradeButton
    GetTradePlayerItemInfo = function() return nil end -- the slot never shows as filled in time
    ClickTradeButton = function(i) clicks[#clicks + 1] = i; if cursor then cursor = false; picked = nil end end
    onEvent(BL.frame, "TRADE_SHOW"); flushTimers()
    check(#clicks == 2 and clicks[1] == 1 and clicks[2] == 2, "two awards go into slots 1 and 2 (" .. table.concat(clicks, ",") .. ")")
    check(d1.tradePlaced and d2.tradePlaced, "both placements remembered")
    GetTradePlayerItemInfo, ClickTradeButton = oldGet, oldClick
    d1.tradePlaced, d2.tradePlaced = nil, nil
  end

  tradeNPC = nil
  C_Container = nil; GetTradePlayerItemInfo = nil; ClickTradeButton = nil
  BL.queue = {}; BL.db.history = {}
end

-- undo / reassign / re-announce
do
  BL.db.history = {}
  BL.queue = {}
  local u = BL:AddEntry(linkOf(crown), nil, "manual")
  u.resp["tj reej"] = "MS"; u.resp["tony war"] = "MS"; u.resp["lay st"] = "BIS"
  local g0 = BL:Counts("Tj Reej")
  BL:Award(u, "Tj Reej")
  check(#BL.db.history == 1 and BL:Counts("Tj Reej") == g0 + 1, "award recorded and counted")
  -- awarded item is still listed with the holder marked and replies intact
  local gs = BL:GroupedCandidates(u, false)
  check(#gs >= 2 and u.resp["lay st"] == "BIS", "replies still visible after award")
  sent = {}
  local ok = BL:UndoAward(u)
  check(ok and u.winner == nil and #BL.db.history == 0, "undo removes the history record")
  check(BL:Counts("Tj Reej") == g0, "undo takes the good-loot count back down")
  check(u.resp["tony war"] == "MS", "replies kept after undo")
  local cancelled = false
  for _, m in ipairs(sent) do if m.msg:find("Award to Tj Reej cancelled") then cancelled = true end end
  check(cancelled, "cancellation announced in chat")
  -- re-announce works again, people change their vote
  BL:Announce(u); BL.active = u
  BL:OnChat("os", "Tj Reej")
  check(u.resp["tj reej"] == "OS", "reply can be changed after undo")
  -- reassign
  BL:Award(u, "Tony War")
  sent = {}
  BL:Reassign(u, "Lay St")
  check(u.winner == "Lay St" and #BL.db.history == 1 and BL.db.history[1].player == "Lay St", "reassign swaps the record")
  check(BL:Counts("Tony War") == 0 + (byName("Tony War").good) , "previous winner's count restored")
  local corr = false
  for _, m in ipairs(sent) do if m.msg:find("Correction: awarded to Lay St instead of Tony War") and validEscapes(m.msg) then corr = true end end
  check(corr, "correction line sent")
  -- announcing an awarded item is refused with a hint
  sent = {}
  BL:Announce(u)
  check(#sent == 0, "cannot re-announce while awarded")
  -- the holder stays listed even if they never replied
  u.resp = {}
  local held = BL:GroupedCandidates(u, false)
  local sawHolder = false
  for _, gr in ipairs(held) do for _, c in ipairs(gr.rows) do if c.name == "Lay St" then sawHolder = true end end end
  check(sawHolder, "holder listed even without a reply")
  BL:ClearReplies(u)
  check(next(u.resp) == nil, "clear replies")
  BL:OpenAward(u); BL:RefreshUI()
  BL.db.history = {}
  BL.queue = {}
end

-- award (manual / trade)
local g0, t0 = BL:Counts("Boneless Horse")
BL:Award(e, "Boneless Horse")
local g1 = BL:Counts("Boneless Horse")
check(e.winner == "Boneless Horse" and #BL.db.history == 1, "award recorded")
check(g1 == g0 + 1, "MS award counts as good")
check(sent[#sent].msg:find("Awarded to Boneless Horse%."), "winner announced")
check(sent[#sent].msg:find("Open trade with"), "trade instruction when not handed over")

-- OS award does not count
local ring = idOf("Ring of Violet Diamonds")
local e3 = BL:AddEntry(linkOf(ring), nil, "test")
e3.resp["spin city"] = "OS"
local sg = BL:Counts("Spin City")
BL:Award(e3, "Spin City")
check(BL:Counts("Spin City") == sg, "OS award does not count as good")

do
  local sit = BL:AddEntry(linkOf(idOf("Moonsplitter Cord")), nil, "test")
  sit.resp["tj reej"] = "S"
  local gb = BL:Counts("Tj Reej")
  BL:Award(sit, "Tj Reej")
  check(BL:Counts("Tj Reej") == gb, "Situational award does not count as good loot")
end

-- tier token counts as tier
local tok = idOf("Corrupted Chestguard of the Harbinger")
local e4 = BL:AddEntry(linkOf(tok), nil, "test")
local _, st = BL:Counts("Spin City")
BL:Award(e4, "Spin City")
local _, st2 = BL:Counts("Spin City")
check(st2 == st + 1, "tier token counts as tier")

-- ---------- loot window scan + dedupe + master loot ----------
BL.queue = {}
BL.lootOpen = false
local boots = idOf("Shriekstep Slippers")
lootSlots = { linkOf(boots), "|cff9d9d9d|Hitem:1234::::::::60:::::|h[Gray Junk]|h|r", nil }
onEvent(BL.frame, "LOOT_OPENED")
check(#BL.queue == 1 and BL.queue[1].id == boots, "loot scan queued the epic only")
onEvent(BL.frame, "LOOT_CLOSED")
onEvent(BL.frame, "LOOT_OPENED")
check(#BL.queue == 1, "reopening same corpse does not duplicate")
BL:Award(BL.queue[1], "Shep Felfoot")
check(#given == 1 and given[1].who == "Shep Felfoot", "GiveMasterLoot used while loot window open")
check(BL.queue[1].delivered == true, "marked delivered")
check(sent[#sent].msg:find("Awarded to Shep Felfoot%.") and not sent[#sent].msg:find("Open trade"), "no trade instruction after master-loot hand-over")
check(BL.db.history[#BL.db.history].how == nil, "history no longer records method")

-- auto-loot: non-stacking items go to me, stacks and blacklisted items stay
do
  local saveNames, saveRaid, saveGI = raidNames, inRaid, GetItemInfo
  raidNames = { { name = "Bonk Leader", class = "Paladin" }, { name = "Shep Felfoot", class = "Warrior" } }
  inRaid = true
  local stackOf = { [1111] = 1, [2222] = 20, [3333] = 1, [6666] = 20, [7777] = 20 }
  local bindOf = { [1111] = 1, [2222] = 1, [3333] = 1, [6666] = 0, [7777] = 2 }
  GetItemInfo = function(l)
    local id = tonumber(tostring(l):match("item:(%d+)"))
    if not stackOf[id] then return nil end
    return "x", l, 4, 60, 0, "Misc", "Junk", stackOf[id], "", 0, 0, 0, 0, bindOf[id]
  end
  local function lk(id, n) return "|cffa335ee|Hitem:" .. id .. "::::::::60:::::|h[" .. n .. "]|h|r" end
  BL.queue = {}; BL.lootOpen = false; given = {}
  BL.db.autoLoot = false
  lootSlots = { lk(1111, "Sword"), lk(2222, "Stack Thing"), lk(3333, "Banned Thing") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 0, "auto-loot off: nothing taken")
  onEvent(BL.frame, "LOOT_CLOSED")
  BL.db.autoLoot = true; BL.queue = {}
  BL:BlacklistAdd("3333"); check(BL:Blacklisted(3333), "blacklist add by id")
  lootSlots = { lk(1111, "Sword"), lk(2222, "Stack Thing"), lk(3333, "Banned Thing") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 1 and given[1].who == "Bonk Leader", "auto-loot gave the sword to me (" .. #given .. ")")
  check(#lootSlots == 2, "bind-on-pickup stack and blacklisted item left in the window")
  onEvent(BL.frame, "LOOT_CLOSED")
  -- stackable items that do not bind on pickup are taken
  BL.queue = {}; given = {}
  lootSlots = { lk(6666, "Stack No Bind"), lk(7777, "Stack BoE") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 2 and #lootSlots == 0, "stacks that do not bind on pickup are auto-looted (" .. #given .. ")")
  onEvent(BL.frame, "LOOT_CLOSED")
  -- blacklist by link, remove, list
  local id, nm = BL:BlacklistAdd(lk(4444, "Other Thing")); check(id == 4444 and nm == "Other Thing", "blacklist add by link")
  check(#BL:BlacklistList() == 2, "blacklist lists both")
  check(BL:BlacklistRemove(4444) and not BL:Blacklisted(4444), "blacklist remove")
  SlashCmdList.BONKLOOT("blacklist add 5555"); check(BL:Blacklisted(5555), "/bl blacklist add")
  SlashCmdList.BONKLOOT("blacklist remove 5555"); check(not BL:Blacklisted(5555), "/bl blacklist remove")
  SlashCmdList.BONKLOOT("blacklist list"); SlashCmdList.BONKLOOT("blacklist")
  SlashCmdList.BONKLOOT("autoloot off"); check(BL.db.autoLoot == false, "/bl autoloot off")
  -- unknown stack size: leave it alone
  BL.db.autoLoot = true; BL.queue = {}; given = {}
  lootSlots = { lk(9999, "Mystery") }
  onEvent(BL.frame, "LOOT_OPENED")
  check(#given == 0, "item with unknown stack size is left in the window")
  onEvent(BL.frame, "LOOT_CLOSED")
  BL.db.autoLoot = false; BL.db.blacklist = {}
  raidNames, inRaid, GetItemInfo = saveNames, saveRaid, saveGI
  BL.queue = { BL.queue[1] and nil }
  lootSlots = {}
end

-- auto-looted into bags
BL.queue = {}
onEvent(BL.frame, "CHAT_MSG_LOOT", "You receive loot: " .. linkOf(crown) .. ".", nil, nil, nil, "")
check(#BL.queue == 1 and BL.queue[1].inBags, "bag loot queued from chat line")
onEvent(BL.frame, "CHAT_MSG_LOOT", "You receive loot: " .. linkOf(crown) .. ".", nil, nil, nil, "")
check(#BL.queue == 1, "bag loot not duplicated")

-- ---------- UI refresh ----------
BL:TestItems()
BL:RefreshUI()
check(#BL.queue >= 4, "test items queued")
BL:OpenAward(BL.queue[1]); BL:RefreshUI()
check(true, "UI refresh ran without error")

-- ---------- CSV ----------
local csv = BL:HistoryCSV()
local lines = 0 for _ in csv:gmatch("[^\n]+") do lines = lines + 1 end
check(lines == #BL.db.history + 1, "csv rows = history + header")
check(csv:find("Date,Player,Class") == 1, "csv header")
check(csv:find('"Thaloruun, Crown of the Wild King"'), "csv quotes commas")
realprint("  history csv:\n" .. csv:gsub("\n", "\n  "))
local rcsv = BL:RosterCSV()
check(rcsv:find("Name,Role,Class,Spec,Total Loot", 1, true) == 1 and rcsv:find("Boneless Horse,DPS,Druid,Feral,%d+"), "roster csv has a total loot column")

-- ---------- roster import ----------
local sheet = table.concat({
  "Name\tRole\tClass\tSpec\tRank\tArmoury Link\t\tReceived Good Loot\tReceived Tier In 20 man\tTier pieces they have",
  "Pure Faith\tTank\tPaladin\tProtection\tRaider\thttps://x\t\tN/A gets what they Need\t\t",
  "Lay St\tDPS\tPaladin\tRetribution\tRaider\thttps://x\t\t1\t\t",
  "",
  "Echo Lion\tDPS\tWarlock\tAffliction\tRaider\thttps://x\t\t\t1\t(shoulders)",
  "Matt Matt\tHealer\tPriest\tHoly\tRaider\thttps://x\t\t\t\t(helm)",
}, "\n")
local ok = BL:ImportRoster(sheet)
check(ok and #BL.roster == 4, "tab-separated roster import (" .. #BL.roster .. ")")
check(byName("Echo Lion").tier == 0 and byName("Echo Lion").good == 0, "sheet loot columns are ignored (tier)")
check(byName("Pure Faith").good == 0, "'N/A gets what they Need' -> 0")
check(byName("Lay St").good == 0, "sheet loot columns are ignored (good)")
local ok2, err = BL:ParseRosterText("foo,bar\n1,2")
check(ok2 == nil and err, "bad header rejected")
local csvr = BL:ParseRosterText('Name,Class,Spec\n"Last, First",Mage,Fire\n')
check(csvr and csvr[1].name == "Last, First", "quoted CSV field")

-- error handler + debug + preview
check(BL:Try(function() error("boom") end) == false, "Try catches errors")
SlashCmdList.BONKLOOT("debug")
inRaid = false
local before = #sent
BL:Announce(BL.queue[1])
check(#sent == before, "solo announce sends nothing")
inRaid = true

-- chat blocked: fallback chain and manual last resort
do
  BL.db.sendStage = 1
  local real = BL:AddEntry(linkOf(crown), nil, "manual")
  local fake = BL:AddEntry(linkOf(crown), nil, "test")
  blockMode = "links"; sent = {}; opened = nil
  BL:Announce(real); flushTimers()
  local okPlain = false
  for _, m in ipairs(sent) do if m.ch == "RAID_WARNING" and not m.msg:find("|H") then okPlain = true end end
  check(okPlain, "real link rejected -> plain-text raid warning")
  check(BL.db.sendStage == 4, "remembers the method that worked (" .. tostring(BL.db.sendStage) .. ")")
  -- test items: straight to plain text, no wasted attempts, and nothing remembered
  BL.db.sendStage = 1; sent = {}
  BL:Announce(fake); flushTimers()
  check(#sent == 2 and not sent[1].msg:find("|H") and sent[1].ch == "RAID_WARNING", "test item goes straight to plain text (" .. #sent .. " sends)")
  check(BL.db.sendStage == 1, "test item does not change the remembered method")
  blockMode = "all"; BL.db.sendStage = 1; sent = {}; opened = nil
  BL:Announce(real); flushTimers()
  check(opened and opened:find("^/raid") or (opened and opened:find("^/rw")), "everything blocked -> chat box prefilled (" .. tostring(opened) .. ")")
  blockMode = "none"; BL.db.sendStage = 1; sent = {}
  real.winner = nil
  BL:Announce(real); flushTimers()
  check(#sent == 2 and sent[1].ch == "RAID_WARNING", "healthy chat: exactly two lines, no retries (" .. #sent .. ")")
  BL.db.sendStage = 1
end

-- Forever gives first names only / "First-Last": must still match the roster
do
  BL:ImportRoster("Name,Role,Class,Spec,Rank,Good Loot\nMeowzers Meowington,Healer,Druid,Restoration,Raider,2\nAh Checkers,DPS,Hunter,Marksman,Raider,0\nTj Reej,DPS,Warrior,Fury,Raider,1\nTj Smith,DPS,Warrior,Fury,Raider,0")
  check(BL:FindPlayer("Meowzers") and BL:FindPlayer("Meowzers").name == "Meowzers Meowington", "first name alone matches unique roster player")
  check(BL:FindPlayer("Meowzers-Meowington").name == "Meowzers Meowington", "hyphenated full name matches")
  check(BL:FindPlayer("Tj") == nil, "ambiguous first name does not guess")
  check(BL:FindPlayer("Tj Reej").name == "Tj Reej", "exact match wins")
  BL.db.history[#BL.db.history + 1] = { itemId = 1, player = "Meowzers Meowington", resp = "BiS", counts = true, t = 1 }
  check(BL:Counts("Meowzers") == 1, "counts resolve through first-name match")
  BL.db.history[#BL.db.history] = nil
  BL.queue = {}
  local pg = BL:AddEntry(linkOf(crown), nil, "test")
  BL.active = pg
  BL:OnChat("ms", "Ah")
  check(pg.resp[BL:Key("Ah Checkers")] == "MS", "reply from first-name sender lands on the right player")
end

-- /bl add by id, by name, by link, and bad input
do
  BL.queue = {}
  SlashCmdList.BONKLOOT("add " .. crown)
  check(#BL.queue == 1 and BL.queue[1].id == crown, "/bl add <id>")
  SlashCmdList.BONKLOOT("add [Eskhandar's Pelt]")
  check(#BL.queue == 2 and BL.queue[2].id == pelt, "/bl add [name] without a link")
  SlashCmdList.BONKLOOT("add eskhandar's pel")
  check(#BL.queue == 3, "/bl add partial unique name")
  SlashCmdList.BONKLOOT("add " .. linkOf(ring))
  check(#BL.queue == 4 and BL.queue[4].source == "manual", "/bl add with a real link")
  SlashCmdList.BONKLOOT("add [item]")
  check(#BL.queue == 4, "/bl add [item] adds nothing and does not crash")
  check(BL.queue[1].source == "test", "uncached id falls back to plain-text announce")
end

-- modern |cnIQ4: link format
do
  BL.queue = {}
  local modern = "|cnIQ4:|Hitem:278488::::::::60:::::|h[Thaloruun, Crown of the Wild King]|h|r"
  SlashCmdList.BONKLOOT("add " .. modern)
  check(#BL.queue == 1 and BL.queue[1].link == modern and BL.queue[1].source == "manual", "/bl add accepts |cnIQ4: links")
  local bare = "|Hitem:278488::::::::60:::::|h[Thaloruun]|h"
  SlashCmdList.BONKLOOT("add " .. bare)
  check(#BL.queue == 2, "/bl add accepts colourless links")
  -- loot window with modern links
  BL.queue = {}
  lootSlots = { "|cnIQ4:|Hitem:278463::::::::60:::::|h[Shriekstep Slippers]|h|r", "|cnIQ0:|Hitem:1234::::::::60:::::|h[Junk]|h|r", "|cnIQ2:|Hitem:1235::::::::60:::::|h[Green]|h|r" }
  onEvent(BL.frame, "LOOT_OPENED"); onEvent(BL.frame, "LOOT_CLOSED")
  check(#BL.queue == 1 and BL.queue[1].quality == 4, "loot scan reads |cnIQ| quality (queued " .. #BL.queue .. ")")
  -- self-loot chat line with a modern link
  BL.queue = {}
  onEvent(BL.frame, "CHAT_MSG_LOOT", "You receive loot: " .. modern .. ".")
  check(#BL.queue == 1, "bag loot with modern link queued")
  -- plain-text fallback strips modern colour tokens
  blockMode = "links"; BL.db.sendStage = 1; sent = {}
  local e = BL:AddEntry(modern, nil, "manual")
  BL:Announce(e); flushTimers()
  local plainOk = false
  for _, m in ipairs(sent) do if not m.msg:find("|H", 1, true) and not m.msg:find("|c", 1, true) and m.msg:find("%[Thaloruun") then plainOk = true end end
  check(plainOk, "modern link reduced to [Name] for the plain-text fallback")
  blockMode = "none"; BL.db.sendStage = 1
end

-- minimap button
check(true, "minimap section")
check(BL.db.minimapHide ~= true, "minimap shown by default")
SlashCmdList.BONKLOOT("minimap reset"); check(BL.db.minimapAngle == 215, "minimap reset")
SlashCmdList.BONKLOOT("minimap"); check(BL.db.minimapHide == true, "minimap toggles off")
SlashCmdList.BONKLOOT("minimap"); check(BL.db.minimapHide == false, "minimap toggles on")

-- slash
SlashCmdList.BONKLOOT("help"); SlashCmdList.BONKLOOT("quality epic"); check(BL.db.minQuality == 4, "slash quality")
SlashCmdList.BONKLOOT("quality green"); check(BL.db.minQuality == 2, "slash quality green")
SlashCmdList.BONKLOOT("quality epic")
SlashCmdList.BONKLOOT("undo")
SlashCmdList.BONKLOOT("history 3")

do -- class-coloured spec names (UI only); chat text stays plain
  local e = { id = 280883 }
  local plain, col = BL:BisSpecs(e), BL:BisSpecs(e, true)
  check(#plain == #col and #plain > 0, "colored specs same count")
  check(not plain[1]:find("|c", 1, true), "plain specs have no colour codes")
  check(col[1]:find("^|cff%x%x%x%x%x%x") and col[1]:find("|r$"), "coloured spec wrapped in class colour")
end

do -- who already received an item (tooltip data)
  local n0 = #BL.db.history
  BL.db.history[#BL.db.history + 1] = { itemId = 280883, player = "Tester", class = "WARRIOR", resp = "BiS", date = "2026-11-03 20:00:00", t = 4e9 }
  BL.db.history[#BL.db.history + 1] = { itemId = 280883, player = "Newer", class = "WARRIOR", resp = "MS", date = "2026-11-10 20:00:00", t = 4e9 + 9 }
  local l = BL:ReceivedList(280883)
  check(#l >= 2 and l[1].player == "Newer" and l[2].player == "Tester", "received list newest first")
  check(#BL:ReceivedList(999999999) == 0, "received list empty for unknown item")
  BL.db.history[#BL.db.history] = nil; BL.db.history[#BL.db.history] = nil
  check(#BL.db.history == n0, "received test cleaned up")
end

do -- method column gone from the CSV; old CSVs that still have it import fine
  local csv = BL:HistoryCSV()
  check(not csv:find("Method", 1, true), "CSV has no Method column")
  local old = "Date,Player,Class,Spec,Item,ItemID,Boss,Raid,Response,CountsAsGood,Tier,Method,AwardedBy\n2026-01-02 20:00:00,OldGuy,Warrior,Fury,Thing,280883,Boss,Raid,BiS,yes,no,manual,Me"
  local recs = BL:ParseHistoryText(old)
  check(recs and #recs == 1 and recs[1].player == "OldGuy" and recs[1].by == "Me" and recs[1].how == nil, "old CSV with Method column still imports")
end

do -- panel survives /reload: saved on logout, restored on load, award record relinked to the real history
  local function deep(v, seen)
    if type(v) ~= "table" then return v end
    local c = {}
    for k, x in pairs(v) do c[k] = deep(x) end   -- no shared references, like a saved-variables file
    return c
  end
  local saveQ, saveDb, saveActive = BL.queue, BL.db, BL.active
  BL.queue = {}
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "Thaloruun, Crown of the Wild King"), nil, "test")
  e.resp["Shep Felfoot"] = { resp = "BiS" }
  BL:Award(e, "Shep Felfoot", {})
  local hn = #BL.db.history
  BL:SaveQueue()
  local copy = deep(BL.db)
  BL.queue, BL.db = nil, nil
  BonkLootDB = copy
  BL:InitDB()
  check(#BL.queue == 1 and BL.queue[1].winner == "Shep Felfoot", "panel entry restored after reload")
  check(BL.queue[1].rec == BL.db.history[hn], "award record relinked to the real history record")
  check(BL.db.savedQueue == nil, "saved queue consumed on load")
  BL.queue, BL.db, BL.active = saveQ, saveDb, saveActive
  BonkLootDB = saveDb
end

do -- Tonight | Total counts BiS / MS only
  local saveH = BL.db.history
  local saveAsOf = BL.db.rosterAsOf
  local now = time()
  BL.db.history = {
    { itemId = 1, player = "Shep Felfoot", resp = "BiS", counts = true, t = now - 600 },
    { itemId = 2, player = "Shep Felfoot", resp = "MS", counts = true, t = now - 300 },
    { itemId = 3, player = "Shep Felfoot", resp = "OS", counts = false, t = now - 200 },
    { itemId = 4, player = "Shep Felfoot", resp = "S", counts = false, t = now - 100 },
    { itemId = 5, player = "Shep Felfoot", resp = "BiS", counts = true, t = now - 86400 * 3 },
  }
  BL.db.rosterAsOf = 0
  local since = BL:TonightStart()
  check(since == now - 600, "tonight starts at the first award of the current session")
  local g, t, tn = BL:Counts("Shep Felfoot", since)
  check(tn == 2, "tonight counts BiS and MS only (" .. tostring(tn) .. ")")
  local base = BL:FindPlayer("Shep Felfoot")
  check(g == ((base and base.good) or 0) + 3, "total ignores Situational / OS (" .. tostring(g) .. ")")
  BL.db.history = { { itemId = 5, player = "Shep Felfoot", resp = "BiS", counts = true, t = now - 86400 } }
  check(BL:TonightStart() == nil, "no tonight when the last award was a day ago")
  BL.db.history, BL.db.rosterAsOf = saveH, saveAsOf
end

do -- class-level fit for people who are not on the roster
  local cf = BL:ClassFit(278509, "DRUID")
  check(#cf == 1 and cf[1] == "Feral cat", "class fit lists the class specs the sim names (" .. table.concat(cf, "/") .. ")")
  check(#BL:ClassFit(278509, "PRIEST") == 0, "class fit empty when the item is not BiS for that class")
end

do -- set / change / clear a reply by hand
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "Thaloruun, Crown of the Wild King"), nil, "test")
  check(BL:SetReply(e, "Shep Felfoot", "MS") and e.resp[BL:Key("Shep Felfoot")] == "MS", "reply set by hand")
  BL:SetReply(e, "Shep Felfoot", "OS")
  check(e.resp[BL:Key("Shep Felfoot")] == "OS", "reply changed by hand")
  BL:SetReply(e, "Shep Felfoot", "NONE")
  check(e.resp[BL:Key("Shep Felfoot")] == nil, "reply cleared by hand")
  BL:SetReply(e, "Shep Felfoot", "MS")
  BL:Award(e, "Shep Felfoot", {})
  local rec = e.rec
  check(rec.resp == "MS" and rec.counts == true, "award record has the reply")
  BL:SetReply(e, "Shep Felfoot", "OS")
  check(rec.resp == "OS" and rec.counts == false, "changing the winner's reply updates the history record")
  BL:SetReply(e, "Shep Felfoot", "BIS")
  check(rec.resp == "BIS" and rec.counts == true, "and counts again when changed back to BiS")
  local before = #BL.db.history
  BL:UndoAward(e, true)
  check(#BL.db.history == before - 1, "award cleanup")
  BL:Remove(e)
  if BL.ShowReplyMenu then
    BL:OpenAward(BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "x"), nil, "test"))
    local ok, perr = pcall(function() BL:ShowReplyMenu(UIParent, BL.queue[#BL.queue], "Shep Felfoot") end)
    check(ok, "reply menu opens: " .. tostring(perr))
  end
end

do -- chat lines carry class-coloured spec names, stay under the length limit and never cut a colour code
  local best, bestN = nil, 0
  for id, it in pairs(BL.Data.items) do
    local n = 0 for _ in pairs(it.w) do n = n + 1 end
    if n > bestN then best, bestN = id, n end
  end
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", best, "Many Specs"), nil, "test")
  local ls = BL:BuildAnnounce(e)
  local ok = true
  for i, l in ipairs(ls) do
    if i > 1 then
      local opens, closes = 0, 0
      for _ in l:gmatch("|c%x%x%x%x%x%x%x%x") do opens = opens + 1 end
      for _ in l:gmatch("|r") do closes = closes + 1 end
      if #l > 250 or opens ~= closes then ok = false end
    end
  end
  check(ok and #ls >= 2, "follow-up chat lines fit and have matched colour codes (" .. #ls .. " lines)")
  check(ls[2]:find("|c", 1, true) == nil, "spec names are plain text in chat")
  BL:Remove(e)
end

do -- colour codes never touch the next word; echo matching ignores colour codes without eating words
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 278509, "Vest"), nil, "test")
  local l2 = BL:BuildAnnounce(e)[2]
  check(l2 == "Sim BiS: Feral Druid" or l2:find("^Sim BiS: Feral Druid"), "spec line reads Sim BiS: Feral Druid (" .. tostring(l2) .. ")")
  check(not l2:find("|c", 1, true), "no colour codes in what is sent to chat")
  BL:Remove(e)
end

do -- delete-all lives in the options window, needs Shift, and still asks to confirm
  local byLabel = {}
  for _, c in ipairs(BL.optionControls) do byLabel[c.label] = c end
  check(byLabel["Delete all history"] and byLabel["Delete all current history"], "options window has the delete-all buttons")
  popup = nil
  byLabel["Delete all history"].run()
  check(popup == nil, "plain click does not delete or even ask")
  IsShiftKeyDown = function() return true end
  byLabel["Delete all history"].run()
  check(popup and popup.which == "BONKLOOT_DELALLAWARDS", "shift-click asks to confirm")
  IsShiftKeyDown = function() return false end
  popup = nil
end

do -- awards wait in Current History until saved to All History as their own section
  local saveH, saveC, saveQ = BL.db.history, BL.db.cleared, BL.queue
  BL.db.history, BL.db.cleared, BL.queue = {}, {}, {}
  local function mk(id, who) return BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", id, "Item" .. id), nil, "test") end
  local e1 = mk(280883); BL:SetReply(e1, "Shep Felfoot", "BIS"); BL:Award(e1, "Shep Felfoot", {})
  check(#BL.db.history == 1 and BL.db.history[1].pending == true, "a new award is pending")
  check(#BL:Sessions() == 0, "pending awards are not in All History")
  check(#BL:PendingAwards() == 0, "an award stays out of Current History while its item is on the panel")
  local g, t, tn = BL:Counts("Shep Felfoot", BL:TonightStart())
  check(g + t == 1 and tn == 1, "pending awards still count for totals and tonight")
  check(#BL:ReceivedList(280883) == 1, "pending awards still show as already received")
  -- remove the entry from the panel: its award is not listed twice
  BL:Remove(e1)
  check(#BL.db.cleared == 1, "removed entry is in Current History")
  check(#BL:PendingAwards() == 1, "once the item is removed its award is listed in Current History")
  local n = BL:SaveCurrent()
  check(n == 1 and BL.db.history[1].pending == nil, "save moves the award to All History")
  check(#BL:Sessions() == 1 and #BL.db.cleared == 0, "saved award is a section; its cleared copy is gone")
  -- a second save within the same night is its own section
  local e2 = mk(278509); BL:Award(e2, "Tj Reej", {})
  BL.db.history[#BL.db.history].t = BL.db.history[1].t + 60
  BL:SaveCurrent()
  check(#BL:Sessions() == 1, "an award still on the panel is not saved")
  BL:Remove(e2)
  BL:SaveCurrent()
  local ss = BL:Sessions()
  check(#ss == 2, "second save creates a second section (" .. #ss .. ")")
  BL.db.history, BL.db.cleared, BL.queue = saveH, saveC, saveQ
end

do -- reopening a Current History item, and dropping its data once saved
  local saveH, saveC, saveQ = BL.db.history, BL.db.cleared, BL.queue
  BL.db.history, BL.db.cleared, BL.queue = {}, {}, {}
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "Reopen"), nil, "test")
  BL:SetReply(e, "Shep Felfoot", "MS"); BL:Award(e, "Shep Felfoot", {}); BL:Remove(e)
  BL:OpenAward(BL.db.cleared[1])
  -- reassign from Current History: the item goes back to the panel until the new winner has it
  local ce = BL.db.cleared[1]
  BL:Reassign(ce, "Tj Reej")
  check(ce.winner == "Tj Reej" and #BL.db.history == 1 and BL.db.history[1].player == "Tj Reej" and #BL.queue == 1, "reassign works from Current History")
  BL:Remove(ce)
  check(#BL:PendingAwards() == 1, "reassigned award is listed once")
  local n = BL:SaveCurrent()
  check(n == 1 and #BL.db.cleared == 0, "saved: the item's replies are no longer kept")
  BL.db.history, BL.db.cleared, BL.queue = saveH, saveC, saveQ
end

do -- undoing an award on an item in Current History puts it back on the BonkLoot window
  local saveH, saveC, saveQ = BL.db.history, BL.db.cleared, BL.queue
  BL.db.history, BL.db.cleared, BL.queue = {}, {}, {}
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "Undo me"), nil, "test")
  BL:SetReply(e, "Shep Felfoot", "MS"); BL:Award(e, "Shep Felfoot", {}); BL:Remove(e)
  check(#BL.queue == 0 and #BL.db.cleared == 1, "item is in Current History")
  BL:UndoAward(e, true)
  check(#BL.queue == 1 and BL.queue[1] == e and #BL.db.cleared == 0, "undo puts it back on the panel")
  check(e.winner == nil and #BL.db.history == 0 and e.resp[BL:Key("Shep Felfoot")] == "MS", "award gone, replies kept")
  -- reassign from Current History: the new award waits for its trade on the panel
  BL:Award(e, "Shep Felfoot", {}); BL:Remove(e)
  BL:Reassign(e, "Tj Reej")
  check(#BL.queue == 1 and e.winner == "Tj Reej" and #BL.db.cleared == 0, "reassign leaves the item on the panel for the new trade")
  BL.db.history, BL.db.cleared, BL.queue = saveH, saveC, saveQ
end

do -- deleting from Current History really removes the item (and its award), nothing reappears
  local saveH, saveC, saveQ = BL.db.history, BL.db.cleared, BL.queue
  BL.db.history, BL.db.cleared, BL.queue = {}, {}, {}
  local function mk(id) return BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", id, "Item" .. id), nil, "test") end
  local e1 = mk(280883); BL:Award(e1, "Shep Felfoot", {}); BL:Remove(e1)
  check(BL:CurrentCount() == 1, "one item in Current History")
  BL:DeleteCleared(e1)
  check(BL:CurrentCount() == 0 and #BL.db.history == 0, "deleting an item also removes its award; nothing reappears")
  -- an award whose entry is gone (only the record is left) and a normal one, then delete all
  local e2 = mk(278509); BL:Award(e2, "Tj Reej", {}); BL:Remove(e2)
  local e3 = mk(278488); BL:Award(e3, "Lay St", {}); BL:Remove(e3)
  BL.db.cleared = { BL.db.cleared[1] } -- the second entry is gone, its record stays
  check(BL:CurrentCount() == 2, "orphan award record is counted (" .. BL:CurrentCount() .. ")")
  local kept = mk(278463); BL:Award(kept, "Echo Lion", {})
  local n = BL:DeleteAllCleared()
  check(n == 2 and BL:CurrentCount() == 0, "delete all current history empties it (" .. tostring(n) .. ")")
  check(#BL.db.history == 1 and BL.db.history[1].player == "Echo Lion", "awards for items still on the panel are untouched")
  BL.db.history, BL.db.cleared, BL.queue = saveH, saveC, saveQ
end

do -- awarding to someone who is not on the roster adds them
  local saveH, saveQ, saveR, saveRoster = BL.db.history, BL.queue, BL.db.roster, BL.roster
  BL.db.history, BL.queue = {}, {}
  local before = #BL.roster
  check(BL:FindPlayer("Brand Newguy") == nil, "starts off the roster")
  local e = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 280883, "Newbie loot"), nil, "test")
  BL:Award(e, "Brand Newguy", {})
  local p = BL:FindPlayer("Brand Newguy")
  check(p and #BL.roster == before + 1 and p.rank == nil, "awarded stranger is now on the roster")
  check(BL.db.history[1].player == "Brand Newguy", "award recorded under their name")
  local e2 = BL:AddEntry(string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", 278509, "More loot"), nil, "test")
  BL:Award(e2, "Brand Newguy", {})
  check(#BL.roster == before + 1, "second award does not add them twice")
  BL.db.history, BL.queue, BL.db.roster = saveH, saveQ, saveR
  BL:BuildRoster()
end

do -- roster editing
  local saveRoster = BL.db.roster
  BL.db.roster = nil
  BL:BuildRoster()
  local n0 = #BL.roster
  local idx
  for i, r in ipairs(BL:EditableRoster()) do if r.name == "Tj Reej" then idx = i end end
  check(idx ~= nil, "editable roster starts from the built-in one")
  check(BL.Data.roster[idx].name == "Tj Reej" and BL.Data.roster[idx] ~= BL.db.roster[idx], "built-in roster is copied, not changed")
  -- awards under the old name follow a rename
  BL.db.history[#BL.db.history + 1] = { itemId = 1, player = "Tj Reej", resp = "BiS", counts = true, t = 7 }
  local g0 = BL:Counts("Tj Reej")
  local ok = BL:RosterSetField(idx, "name", "Tj Reejay")
  check(ok and BL:FindPlayer("Tj Reejay") and BL.rosterIndex[BL.norm("Tj Reej")] == nil, "rename works")
  check(BL:Counts("Tj Reejay") == g0, "loot totals follow a rename")
  BL.db.history[#BL.db.history] = nil
  check(select(1, BL:RosterSetField(idx, "name", "Lay St")) == false, "duplicate names are refused")
  check(select(1, BL:RosterSetField(idx, "name", "  ")) == false, "empty name refused")
  check(BL:RosterSetField(idx, "class", "pally") and BL:FindPlayer("Tj Reejay").class == "Paladin", "class shortcut accepted")
  check(select(1, BL:RosterSetField(idx, "class", "banana")) == false, "unknown class refused")
  check(BL:RosterSetField(idx, "role", "heal") and BL:FindPlayer("Tj Reejay").role == "Healer", "role shortcut accepted")
  check(select(1, BL:RosterSetField(idx, "role", "wizard")) == false, "unknown role refused")
  BL:RosterSetField(idx, "class", "Warrior"); BL:RosterSetField(idx, "role", "DPS")
  BL:RosterSetField(idx, "spec", "Fury")
  check(#BL:FindPlayer("Tj Reejay").builds >= 1, "spec change re-resolves the sim builds")
  local i2 = BL:RosterAddBlank()
  check(#BL.roster == n0 + 1 and BL.db.roster[i2].name == "New Player", "add player")
  BL:RosterAddBlank()
  check(BL.db.roster[#BL.db.roster].name == "New Player 2", "second blank gets its own name")
  check(BL:RosterRemove(i2) and BL.rosterIndex[BL.norm("New Player")] == nil, "remove player")
  BL:ToggleRosterEditor()
  local okW = pcall(function() BL:RefreshRosterEditor() end)
  check(okW, "roster window opens and refreshes")
  BL:ToggleRosterEditor()
  BL.db.roster = saveRoster
  BL:BuildRoster()
end

print = realprint
print(string.format("\n%d passed, %d failed", passes, failures))
os.exit(failures == 0 and 0 or 1)
