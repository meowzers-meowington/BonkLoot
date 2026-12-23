-- BonkLoot core: loot queue, sim-fit lookup, announce, award, history, CSV.
local ADDON, BL = ...
BL.version = "0.17.5"
BL.Data = BL.Data or {}
local D = BL.Data
D.items = D.items or {}
D.builds = D.builds or {}
D.roster = D.roster or {}

local PREFIX = "[BonkLoot] "
local floor, max = math.floor, math.max

------------------------------------------------------------------------
-- small helpers
------------------------------------------------------------------------
local function print_(msg)
  local text = "|cffffd100BonkLoot:|r " .. tostring(msg)
  local shown = false
  for i = 1, (NUM_CHAT_WINDOWS or 10) do
    local f = _G["ChatFrame" .. i]
    if f and i ~= 2 and f.AddMessage and f.IsShown and f:IsShown() then f:AddMessage(text); shown = true end
  end
  if not shown then
    local f = DEFAULT_CHAT_FRAME
    if f and f.AddMessage then f:AddMessage(text) else print(text) end
  end
end
BL.print = print_

-- run a click handler; if it errors, say so in chat instead of failing silently
function BL:Try(fn, ...)
  local ok, err = pcall(fn, ...)
  if not ok then print_("|cffff4040error:|r " .. tostring(err)) end
  return ok
end

-- big on-screen preview (used when you are not in a group, so nothing is really sent)
local function previewNotice(text)
  if RaidNotice_AddMessage and RaidWarningFrame and ChatTypeInfo and ChatTypeInfo["RAID_WARNING"] then
    pcall(RaidNotice_AddMessage, RaidWarningFrame, text, ChatTypeInfo["RAID_WARNING"])
  end
end

local function strip(name)
  if not name then return "" end
  return (tostring(name):gsub("%-[^%-]*$", ""))
end
-- lower-case, "-" and runs of spaces become one space ("Meowzers-Meowington" == "Meowzers Meowington")
local function norm(name)
  if not name then return "" end
  return (tostring(name):lower():gsub("%-", " "):gsub("%s+", " "):gsub("^ ", ""):gsub(" $", ""))
end
BL.norm = norm

-- the full "First Last" of a unit, if the client gives the last name as the realm
local function unitFull(unit)
  local n, r
  if UnitFullName then n, r = UnitFullName(unit) else n, r = UnitName(unit) end
  if not n then return nil end
  if r and r ~= "" then return n .. " " .. r end
  return n
end
BL.unitFull = unitFull

local QUALITY_BY_COLOR = {
  ff9d9d9d = 0, ffffffff = 1, ff1eff00 = 2, ff0070dd = 3, ffa335ee = 4, ffff8000 = 5,
}
local function itemIdOf(link)
  return link and tonumber(link:match("item:(%d+)"))
end
BL.itemIdOf = itemIdOf

local function getInfoFn() return (C_Item and C_Item.GetItemInfo) or GetItemInfo end

-- real, client-made link for an item id if the client has it loaded (asks it to load otherwise)
local function realLink(id)
  local f = getInfoFn()
  if f then
    local ok, _, link = pcall(f, id)
    if ok and type(link) == "string" and link:find("|Hitem:") then return link end
  end
  if C_Item and C_Item.RequestLoadItemDataByID then pcall(C_Item.RequestLoadItemDataByID, id) end
  return nil
end
BL.realLink = realLink

-- modern clients write |cnIQ4:...|r, older ones |cffa335ee...|r
local function qualityOf(link)
  if not link then return 1 end
  local q = link:match("|cnIQ(%d+):")
  if q then return tonumber(q) end
  local c = link:match("|c(%x%x%x%x%x%x%x%x)")
  if c and QUALITY_BY_COLOR[c:lower()] then return QUALITY_BY_COLOR[c:lower()] end
  local id = itemIdOf(link)
  local f = getInfoFn()
  if id and f then
    local ok, _, _, q2 = pcall(f, id)
    if ok and type(q2) == "number" then return q2 end
  end
  return 4 -- unknown: do not silently drop it
end

-- every item link in a string, in either colour style, or bare |H...|h links
local function extractLinks(text)
  local out = {}
  text = tostring(text or "")
  for link in text:gmatch("(|c[%w:_]+|Hitem:.-|h%[.-%]|h|r)") do out[#out + 1] = link end
  if #out == 0 then
    for link in text:gmatch("(|Hitem:.-|h%[.-%]|h)") do out[#out + 1] = link end
  end
  return out
end
BL.extractLinks = extractLinks

local function csvq(v)
  v = tostring(v == nil and "" or v)
  if v:find('[",\r\n]') then v = '"' .. (v:gsub('"', '""')) .. '"' end
  return v
end

local function classFile(class)
  return (tostring(class or ""):upper():gsub("%s", ""))
end

------------------------------------------------------------------------
-- saved variables
------------------------------------------------------------------------
local DEFAULTS = {
  minQuality = 3,        -- 0 poor .. 5 legendary (2 uncommon, 3 rare, 4 epic)
  autoLootTarget = "",  -- who auto-loot gives items to (empty = you)
  autoLoot = false,      -- as master looter, give yourself every non-stackable item that drops (you trade it out later)
  blacklist = {},        -- item IDs auto-loot must leave alone
  syncThreshold = true,  -- changing the minimum quality also sets the group loot threshold (leader only)
  useRaidWarning = true, -- RAID_WARNING when leader/assist, else RAID
  announceRoster = true, -- second line listing roster fits
  announceWinner = true, -- say the winner in raid chat
  autoTrade = true,      -- when you open a trade with an award winner, put their item(s) in the trade window
  history = {},
  deName = "",          -- optional: who disenchants (items marked for disenchant are traded to them)
  sessionState = {},     -- history sessions you opened or collapsed, by session key
  cleared = {},          -- items removed from the panel, kept with their replies so they can be put back
  rosterAsOf = 0,
}

-- saved variables keep two copies of one table, so after a reload an entry's award record is no longer the
-- history record itself; find the history record again so undo / reassign still edit the real history
function BL:RelinkRecords()
  local function find(rec)
    for _, h in ipairs(self.db.history or {}) do
      if h.itemId == rec.itemId and h.player == rec.player and h.t == rec.t then return h end
    end
  end
  for _, list in ipairs({ self.queue or {}, self.db.cleared or {} }) do
    for _, e in ipairs(list) do
      if e.rec then e.rec = find(e.rec) or e.rec end
    end
  end
end

-- called just before the game writes the saved variables (reload / logout / disconnect to login screen)
function BL:SaveQueue()
  if not self.db then return end
  self.db.savedQueue = self.queue
end

function BL:InitDB()
  BonkLootDB = BonkLootDB or {}
  self.db = BonkLootDB
  for k, v in pairs(DEFAULTS) do
    if self.db[k] == nil then
      if type(v) == "table" then self.db[k] = {} else self.db[k] = v end
    end
  end
  -- the panel survives /reload and logout: it was saved by SaveQueue() when the game wrote the saved variables
  if not self.queue then
    self.queue = {}
    for _, e in ipairs(self.db.savedQueue or {}) do
      if type(e) == "table" and e.id and e.link then
        e.tradePlaced = nil
        self.queue[#self.queue + 1] = e
      end
    end
    self.db.savedQueue = nil
    for _, e in ipairs(self.queue) do
      if (e.key or 0) > (self.serial or 0) then self.serial = e.key end
    end
  end
  self:RelinkRecords()
  -- the award method (master-loot / manual / trade) is no longer tracked: drop it from saved records
  for _, list in ipairs({ self.db.history, self.db.cleared }) do
    for _, r in ipairs(list) do r.how = nil end
  end
  self:BuildRoster()
end

------------------------------------------------------------------------
-- roster: sheet rows -> players with resolved sim builds
------------------------------------------------------------------------
-- class -> spec word -> list of exact (lowercase) build labels in the sim data
local SPEC_ALIAS = {
  WARRIOR = { fury = { "fury, dual wield" }, arms = { "arms" } },
  PALADIN = { retribution = { "holy shock", "unsealed wrath" }, ret = { "holy shock", "unsealed wrath" } },
  HUNTER = {
    marksman = { "marksmanship" }, marksmanship = { "marksmanship" }, mm = { "marksmanship" },
    ["beast mastery"] = { "beast mastery" }, bm = { "beast mastery" },
    survival = { "survival", "survival melee", "survival, melee weaving" }, sv = { "survival", "survival melee", "survival, melee weaving" },
  },
  MAGE = {
    ["arcane/fire"] = { "arcane/fire" }, arcane = { "arcane" }, fire = { "fire", "frostfire bolt" },
    frost = { "frost, incineration", "frost, meditation" },
  },
  DRUID = { feral = { "feral cat" }, balance = { "balance" } },
  SHAMAN = { enhancement = { "enhancement" }, elemental = { "elemental" } },
  WARLOCK = {
    affliction = { "affliction" }, destruction = { "destruction" },
    demonology = { "demonology, fire brand", "demonology, shadow brand" },
  },
  PRIEST = { shadow = { "shadow" } },
  ROGUE = {
    assassination = { "mutilate", "seal fate, hemorrhage" },
    combat = { "combat, backstab", "combat, sinister strike", "combat, venom" },
    subtlety = { "subtlety, death mark" },
  },
}

function BL:ResolveBuilds(player)
  local builds = {}
  local cf = classFile(player.class)
  local spec = tostring(player.spec or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  local wanted
  local alias = SPEC_ALIAS[cf]
  if alias and alias[spec] then
    wanted = alias[spec]
  end
  local role = tostring(player.role or "DPS"):lower()
  for key, b in pairs(D.builds) do
    if b.class == cf then
      local label = b.label:lower()
      local hit = false
      if wanted then
        for _, w in ipairs(wanted) do if w == label then hit = true end end
      elseif label == spec then
        hit = true
      elseif role == "dps" and spec == "" then
        hit = true
      end
      if hit then builds[#builds + 1] = key end
    end
  end
  table.sort(builds)
  return builds
end

function BL:BuildRoster()
  local src = (self.db and self.db.roster) or D.roster
  self.roster, self.rosterIndex = {}, {}
  for _, r in ipairs(src) do
    local p = {
      name = r.name, role = r.role or "DPS", class = r.class or "", spec = r.spec or "",
      good = 0, tier = 0, -- loot totals come only from the history
    }
    p.classFile = classFile(p.class)
    p.builds = self:ResolveBuilds(p)
    self.roster[#self.roster + 1] = p
    self.rosterIndex[norm(p.name)] = p
  end
end

-- find a roster player from whatever name the client gives: exact, else a unique first-word match
function BL:FindPlayer(name)
  local n = norm(name)
  if n == "" then return nil end
  if self.rosterIndex[n] then return self.rosterIndex[n] end
  local first = n:match("^(%S+)")
  local hit, count = nil, 0
  for _, r in ipairs(self.roster) do
    if (norm(r.name):match("^(%S+)")) == first then hit, count = r, count + 1 end
  end
  if count == 1 then return hit end
  return nil
end

-- one stable key per person
function BL:Key(name)
  local p = self:FindPlayer(name)
  return p and norm(p.name) or norm(name)
end

-- same person? The trade window (like UnitName) may show only the first word of a "First Last" name,
-- so a one-word name matches a two-word name that starts with it.
function BL:SameName(a, b)
  local ka, kb = self:Key(a), self:Key(b)
  if ka == "" or kb == "" then return false end
  if ka == kb then return true end
  local fa, fb = ka:match("^(%S+)"), kb:match("^(%S+)")
  if not ka:find(" ") and ka == fb then return true end
  if not kb:find(" ") and kb == fa then return true end
  return false
end

-- how many BiS / MS items someone has received, counted from the loot history only (everyone starts at 0)
-- also returns how many of those (BiS / MS, never Situational / OS / DE) were given since `since`
function BL:Counts(name, since)
  local n = self:Key(name)
  local p = self:FindPlayer(name)
  local good, tier = 0, 0
  local tonight = 0
  for _, h in ipairs(self.db.history) do
    if self:Key(h.player) == n and h.counts ~= false then
      if h.tier then tier = tier + 1 else good = good + 1 end
      if since and (h.t or 0) >= since then tonight = tonight + 1 end
    end
  end
  return good, tier, tonight
end

-- start time of tonight's raid (the newest history session), or nil if nothing was awarded in the last few hours
function BL:TonightStart()
  local ts = {}
  for _, r in ipairs(self.db.history or {}) do
    if (r.t or 0) > 0 then ts[#ts + 1] = r.t end
  end
  table.sort(ts)
  local last = ts[#ts]
  if not last or (time() - last) > (4 * 3600) then return nil end
  local start = last
  for i = #ts - 1, 1, -1 do
    if start - ts[i] > (4 * 3600) then break end
    start = ts[i]
  end
  return start
end

------------------------------------------------------------------------
-- sim fit: how good is this item for this player
------------------------------------------------------------------------
-- returns kind ("bis" | "near" | nil), value, label of the best build
function BL:Fit(itemId, player)
  local it = D.items[itemId]
  if not it or not player or not player.builds then return nil end
  local bestV, bestB
  for _, b in ipairs(player.builds) do
    local v = it.w[b]
    if v ~= nil and (bestV == nil or v > bestV) then bestV, bestB = v, b end
  end
  if bestV ~= nil then return "bis", bestV, D.builds[bestB] and D.builds[bestB].label end
  local nearV, nearB
  for _, b in ipairs(player.builds) do
    local v = it.d[b]
    if v ~= nil and (nearV == nil or v > nearV) then nearV, nearB = v, b end
  end
  if nearV ~= nil then return "near", nearV, D.builds[nearB] and D.builds[nearB].label end
  return nil
end

local function fitScore(kind, v)
  if kind == "bis" then return 2000 + (v or 0) end
  if kind == "near" then return 1000 + (v or 0) end
  return 0
end

-- who is actually here: raid/party members, or the whole roster when solo
function BL:Present()
  local list, seen = {}, {}
  local function add(name, cfile)
    local n = self:Key(name)
    if n == "" or seen[n] then return end
    seen[n] = true
    local p = self:FindPlayer(name)
    if not p then
      p = { name = strip(name), role = "?", class = cfile or "", classFile = cfile or "", spec = "", good = 0, tier = 0, builds = {}, unknown = true }
    end
    list[#list + 1] = p
  end
  local count = GetNumGroupMembers and GetNumGroupMembers() or 0
  if count > 0 and IsInRaid and IsInRaid() then
    for i = 1, count do
      local name, _, _, _, _, fileName = GetRaidRosterInfo(i)
      if name then add(name, fileName) end
    end
  elseif count > 0 then
    add(unitFull("player"), select(2, UnitClass("player")))
    for i = 1, count - 1 do
      local u = "party" .. i
      if UnitExists(u) then add(unitFull(u), select(2, UnitClass(u))) end
    end
  else
    for _, p in ipairs(self.roster) do add(p.name, p.classFile) end
  end
  return list
end

-- spec labels of this player's class that the sim lists this item for (used when the roster doesn't say
-- which spec someone plays, e.g. a player who isn't on the sheet)
function BL:ClassFit(itemId, classFile)
  local it = D.items[itemId]
  local out, seen = {}, {}
  if not it or not classFile or classFile == "" then return out end
  local cf = tostring(classFile):upper()
  local keys = {}
  for b in pairs(it.w) do keys[#keys + 1] = b end
  table.sort(keys)
  for _, b in ipairs(keys) do
    local info = D.builds[b]
    if info and info.class == cf then
      local l = info.label:gsub(", .*$", "")
      if not seen[l] then seen[l] = true; out[#out + 1] = l end
    end
  end
  return out
end

-- ranked candidates for an entry: sim fit first, then fewest good items
function BL:Candidates(entry)
  local list = self:Present()
  local rows = {}
  local since = self:TonightStart()
  for _, p in ipairs(list) do
    local kind, v, label = self:Fit(entry.id, p)
    local good, tier, tonight = self:Counts(p.name, since)
    rows[#rows + 1] = {
      p = p, name = p.name, kind = kind, value = v, label = label,
      good = good, tier = tier, tonight = tonight, total = good + tier, resp = entry.resp[self:Key(p.name)],
      score = fitScore(kind, v),
      classFit = (not kind) and (#(p.builds or {}) == 0) and self:ClassFit(entry.id, p.classFile or p.class) or nil,
    }
  end
  table.sort(rows, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    if a.total ~= b.total then return a.total < b.total end
    return a.name < b.name
  end)
  return rows
end

-- candidates grouped by what they replied: BiS, then MS, Situational, OS (then No reply
-- only when showAll). Inside a group the order is the usual one: sim fit, then fewest good items.
local REPLY_GROUPS = {
  { key = "BIS", label = "BiS" },
  { key = "MS", label = "Main spec" },
  { key = "S", label = "Situational" },
  { key = "OS", label = "Off spec" },
  { key = "NONE", label = "No reply" },
}
function BL:GroupedCandidates(entry, showAll)
  local by = {}
  for _, c in ipairs(self:Candidates(entry)) do
    local k = c.resp or "NONE"
    by[k] = by[k] or {}
    by[k][#by[k] + 1] = c
  end
  local out = {}
  for _, g in ipairs(REPLY_GROUPS) do
    local rows = by[g.key]
    local hiddenByDefault = (g.key == "NONE")
    if rows and not showAll and hiddenByDefault and entry.winner then
      -- keep the person who currently holds the award visible
      local wk, keep = self:Key(entry.winner), {}
      for _, c in ipairs(rows) do if self:Key(c.name) == wk then keep[#keep + 1] = c end end
      rows = (#keep > 0) and keep or nil
      if rows then out[#out + 1] = { key = g.key, label = g.label, rows = rows } end
    elseif rows and (showAll or not hiddenByDefault) then
      out[#out + 1] = { key = g.key, label = g.label, rows = rows }
    end
  end
  return out
end

------------------------------------------------------------------------
-- loot queue
------------------------------------------------------------------------
function BL:IsMasterLooter()
  if GetLootMethod then
    local method, partyID, raidID = GetLootMethod()
    if method ~= "master" then return false end
    if partyID == 0 then return true end
    if raidID and UnitIsUnit and UnitIsUnit("raid" .. raidID, "player") then return true end
    return false
  end
  if C_PartyInfo and C_PartyInfo.GetLootMethod and Enum and Enum.LootMethod then
    return C_PartyInfo.GetLootMethod() == Enum.LootMethod.Masterlooter
  end
  return true -- can't tell, so don't block
end

local function pendingCount(self, id)
  local n = 0
  for _, e in ipairs(self.queue) do
    if e.id == id and not e.winner then n = n + 1 end
  end
  return n
end

function BL:BossFor(id)
  local it = D.items[id]
  if it and it.boss and not it.boss:lower():find("not documented") and it.boss ~= "Trash" then return it.boss, it.raid end
  if self.lastBoss and (time() - (self.lastBossT or 0)) < 900 then return self.lastBoss, it and it.raid end
  return (it and it.boss) or "", it and it.raid or ""
end

function BL:AddEntry(link, icon, source)
  local id = itemIdOf(link)
  if not id then return nil end
  local name = link:match("%[(.-)%]") or ("item " .. id)
  local boss, raid = self:BossFor(id)
  self.serial = (self.serial or 0) + 1
  local entry = {
    key = self.serial, id = id, link = link, name = name, quality = qualityOf(link),
    icon = icon, boss = boss, raid = raid, resp = {}, source = source, t = time(),
  }
  self.queue[#self.queue + 1] = entry
  return entry
end

------------------------------------------------------------------------
-- panel order: items grouped by type (weapons, then plate / mail / leather / cloth, then cloaks-neck-rings-trinkets,
-- then tier tokens by class set, then anything else), and by slot inside each group.
------------------------------------------------------------------------
local ARMOR_SLOTS = { head = 1, shoulder = 2, chest = 3, wrist = 4, hands = 5, waist = 6, legs = 7, feet = 8 }
local ACC_SLOTS = { back = 1, neck = 2, ring = 3, trinket = 4 }
local EQUIP_SLOT = { -- equipLoc from the game, used for items the sim data does not know
  INVTYPE_HEAD = "head", INVTYPE_SHOULDER = "shoulder", INVTYPE_CHEST = "chest", INVTYPE_ROBE = "chest",
  INVTYPE_WRIST = "wrist", INVTYPE_HAND = "hands", INVTYPE_WAIST = "waist", INVTYPE_LEGS = "legs", INVTYPE_FEET = "feet",
  INVTYPE_CLOAK = "back", INVTYPE_NECK = "neck", INVTYPE_FINGER = "ring", INVTYPE_TRINKET = "trinket",
  INVTYPE_WEAPON = "one-hand", INVTYPE_WEAPONMAINHAND = "main hand", INVTYPE_WEAPONOFFHAND = "off hand",
  INVTYPE_2HWEAPON = "two-hand", INVTYPE_SHIELD = "off hand shield", INVTYPE_HOLDABLE = "held in off hand",
  INVTYPE_RANGED = "ranged", INVTYPE_RANGEDRIGHT = "ranged", INVTYPE_THROWN = "ranged", INVTYPE_RELIC = "ranged / relic",
}
local ARMOR_BY_CLASS = {
  WARRIOR = "plate", PALADIN = "plate", HUNTER = "mail", SHAMAN = "mail",
  ROGUE = "leather", DRUID = "leather", MAGE = "cloth", PRIEST = "cloth", WARLOCK = "cloth",
}
local ARMOR_SUB = { [1] = "cloth", [2] = "leather", [3] = "mail", [4] = "plate" }

-- groups in display order: key -> { order, label }
BL.TYPE_GROUPS = {
  weapons = { 1, "Weapons" },
  plate = { 2, "Plate" }, mail = { 3, "Mail" }, leather = { 4, "Leather" }, cloth = { 5, "Cloth" }, armor = { 6, "Armor (type unknown)" },
  acc = { 7, "Cloaks, necks, rings and trinkets" },
  tokenA = { 8, "Tier tokens: Paladin, Rogue, Priest" },
  tokenB = { 9, "Tier tokens: Warrior, Shaman, Warlock" },
  tokenC = { 10, "Tier tokens: Hunter, Mage, Druid" },
  other = { 11, "Other" },
}

local function slotWeaponRank(s)
  if s:find("ranged") or s:find("relic") then return 40 end
  if s:find("two%-hand") or s:find("two hand") then return 30 end
  if s:find("shield") or s:find("held in off") then return 20 end
  if s:find("^off hand") then return 12 end
  if s:find("^main hand") then return 11 end
  if s:find("one%-hand") or s:find("one hand") then return 10 end
  return nil
end

-- guess the armor type from the classes the sim says use the item (only when the game cannot tell us)
local function armorFromSim(id)
  local it = D.items[id]
  if not it then return nil end
  local votes = {}
  for _, tbl in ipairs({ it.w or {}, it.d or {} }) do
    for b in pairs(tbl) do
      local cls = D.builds[b] and D.builds[b].class
      local t = cls and ARMOR_BY_CLASS[cls]
      if t then votes[t] = (votes[t] or 0) + 1 end
    end
    if next(votes) then break end
  end
  local best, bv
  for _, t in ipairs({ "plate", "mail", "leather", "cloth" }) do
    if votes[t] and (not bv or votes[t] > bv) then best, bv = t, votes[t] end
  end
  return best
end

-- returns group key, rank inside the group, and a tie-break text
function BL:TypeGroup(entry)
  local id = entry.id
  local it = D.items[id]
  local slot = it and it.slot and tostring(it.slot):lower() or nil
  local sub, equip
  local info = (C_Item and C_Item.GetItemInfoInstant) or GetItemInfoInstant
  if info then
    local ok, _, _, _, loc, _, classId, subId = pcall(info, entry.link or id)
    if ok then equip = loc; if classId == 4 then sub = ARMOR_SUB[subId] end end
  end
  if not sub and GetItemInfo then -- looted items are cached, so the armor type word is usually there
    local ok, r = pcall(function() return select(7, GetItemInfo(entry.link or id)) end)
    if ok and type(r) == "string" then
      local l = r:lower()
      if l == "plate" or l == "mail" or l == "leather" or l == "cloth" then sub = l end
    end
  end
  if not slot and equip and EQUIP_SLOT[equip] then slot = EQUIP_SLOT[equip] end
  if not slot or not slot:find("token for", 1, true) then
    -- a token the sim data does not list yet (a newer tier): the "of the Sentinel / Harbinger / Warden" name gives the class set
    local nm = tostring(entry.name or ""):lower()
    local key = nm:find("corrupted", 1, true) and (nm:find("of the sentinel", 1, true) and "tokenA" or nm:find("of the harbinger", 1, true) and "tokenB"
      or nm:find("of the warden", 1, true) and "tokenC") or nil
    if key then
      local r = (nm:find("helm") or nm:find("crown")) and 1 or nm:find("pauldron") and 2 or (nm:find("chestguard") or nm:find("breastplate") or nm:find("robe")) and 3
        or (nm:find("bracer") or nm:find("wristguard")) and 4 or (nm:find("gauntlet") or nm:find("glove")) and 5 or nm:find("belt") and 6
        or (nm:find("legguard") or nm:find("legging") or nm:find("leg")) and 7 or nm:find("boot") and 8 or 50
      return key, 900 + r, nm
    end
  end
  if not slot then return "other", 0, "" end
  -- tier tokens: "Tier 1 head token for paladin, rogue, priest"
  local tier, tslot, classes = slot:match("^tier%s*(%d+)%s+(%a+)%s+token for%s+(.+)$")
  if tier then
    local key = classes:find("paladin") and "tokenA" or classes:find("warrior") and "tokenB" or classes:find("hunter") and "tokenC" or "other"
    return key, (tonumber(tier) or 0) * 100 + (ARMOR_SLOTS[tslot] or 50), slot
  end
  local wr = slotWeaponRank(slot)
  if wr then return "weapons", wr, slot end
  if ARMOR_SLOTS[slot] then
    local t = sub or armorFromSim(id) or "armor"
    return t, ARMOR_SLOTS[slot], slot
  end
  if ACC_SLOTS[slot] then return "acc", ACC_SLOTS[slot], slot end
  return "other", 0, slot
end

-- the queue in display order, with a header entry before each group: { header = label, count = n } or { entry = e }
function BL:GroupedQueue()
  local list = {}
  for _, e in ipairs(self.queue) do
    local g, rank, tie = self:TypeGroup(e)
    list[#list + 1] = { e = e, g = g, order = (self.TYPE_GROUPS[g] or self.TYPE_GROUPS.other)[1], rank = rank, tie = tie }
  end
  table.sort(list, function(a, b)
    if a.order ~= b.order then return a.order < b.order end
    if a.rank ~= b.rank then return a.rank < b.rank end
    if a.tie ~= b.tie then return a.tie < b.tie end
    return (a.e.key or 0) < (b.e.key or 0)
  end)
  local out, i = {}, 1
  while i <= #list do
    local j = i
    while j < #list and list[j + 1].g == list[i].g do j = j + 1 end
    out[#out + 1] = { header = (self.TYPE_GROUPS[list[i].g] or self.TYPE_GROUPS.other)[2], count = j - i + 1 }
    for k = i, j do out[#out + 1] = { entry = list[k].e } end
    i = j + 1
  end
  return out
end

------------------------------------------------------------------------
-- shift-click an item into one of our edit boxes. Which function the client calls for a shift-click differs
-- between versions, so hook every known route; a link only lands once even if several fire.
------------------------------------------------------------------------
BL.linkBoxes = {}
BL.hookedLinkFns = {}
function BL:RegisterLinkBox(eb) self.linkBoxes[#self.linkBoxes + 1] = eb end

function BL:OnLinkClicked(text)
  if type(text) ~= "string" then return end
  local link = extractLinks(text)[1]
  if not link then return end
  for _, eb in ipairs(self.linkBoxes) do
    if eb.HasFocus and eb:HasFocus() then
      local now = GetTime and GetTime() or 0
      if self.lastLinkT and self.lastLink == link and GetTime and now - self.lastLinkT < 0.3 then return end
      self.lastLinkT, self.lastLink = now, link
      eb:Insert(link)
      return
    end
  end
end

function BL:InstallLinkHooks()
  if self.linkHooksDone or not hooksecurefunc then return end
  self.linkHooksDone = true
  local function try(name, tbl, key)
    local ok = pcall(function()
      if type(tbl[key]) ~= "function" then error("none") end
      hooksecurefunc(tbl, key, function(text) BL:OnLinkClicked(text) end)
    end)
    if ok then self.hookedLinkFns[#self.hookedLinkFns + 1] = name end
  end
  try("ChatEdit_InsertLink", _G, "ChatEdit_InsertLink")
  try("HandleModifiedItemClick", _G, "HandleModifiedItemClick")
  if type(_G.ChatFrameUtil) == "table" then try("ChatFrameUtil.InsertLink", _G.ChatFrameUtil, "InsertLink") end
  if type(_G.ChatFrame_InsertLink) == "function" then try("ChatFrame_InsertLink", _G, "ChatFrame_InsertLink") end
end

------------------------------------------------------------------------
-- auto-loot to the master looter, with a blacklist
------------------------------------------------------------------------
function BL:Blacklisted(id) return id and self.db.blacklist[id] ~= nil end

-- add by item link, ID or name; returns id, name (or nil, reason)
function BL:BlacklistAdd(q)
  q = tostring(q or ""):gsub("^%s+", ""):gsub("%s+$", ""):gsub("^%[", ""):gsub("%]$", "")
  q = q:gsub("^%s+", ""):gsub("%s+$", "")
  if q == "" then return nil, "give an item link, ID or name" end
  local id, name
  local link = extractLinks(q)[1]
  if link then
    id, name = itemIdOf(link), link:match("%[(.-)%]")
  else
    id = tonumber(q:match("^(%d+)$"))
    if not id then
      local lq, exact, partial, pn = q:lower(), nil, nil, 0
      for iid, it in pairs(D.items) do
        local ln = it.n:lower()
        if ln == lq then exact = iid break end
        if ln:find(lq, 1, true) then partial, pn = iid, pn + 1 end
      end
      id = exact or (pn == 1 and partial or nil)
      if not id then
        if pn > 1 then return nil, "more than one item matches '" .. q .. "', type more of the name or use the item ID" end
        return nil, "no item called '" .. q .. "' in the sim data. Shift-click the real item instead"
      end
    end
    name = D.items[id] and D.items[id].n
  end
  if not id then return nil, "could not read that item" end
  name = name or ("item " .. id)
  self.db.blacklist[id] = name
  if self.RefreshBlacklist then self:RefreshBlacklist() end
  return id, name
end

function BL:BlacklistRemove(id)
  if id and self.db.blacklist[id] then
    self.db.blacklist[id] = nil
    if self.RefreshBlacklist then self:RefreshBlacklist() end
    return true
  end
  return false
end

function BL:BlacklistList()
  local out = {}
  for id, name in pairs(self.db.blacklist) do out[#out + 1] = { id = id, name = name } end
  table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
  return out
end

-- stack size and bind type of an item (bind: 1 = on pickup, 2 = on equip, 0 = none ...). Either is nil when
-- the client has not loaded the item; the bind type then falls back to reading the item tooltip.
local scanTip
local function bindFromTooltip(link)
  if not (CreateFrame and ITEM_BIND_ON_PICKUP) then return nil end
  if not scanTip then
    scanTip = CreateFrame("GameTooltip", "BonkLootScanTip", nil, "GameTooltipTemplate")
  end
  scanTip:SetOwner(UIParent, "ANCHOR_NONE")
  scanTip:ClearLines()
  if not pcall(scanTip.SetHyperlink, scanTip, link) then return nil end
  local lines = scanTip:NumLines()
  if type(lines) ~= "number" or lines == 0 then return nil end
  for i = 2, lines do
    local fs = _G["BonkLootScanTipTextLeft" .. i]
    local t = fs and fs.GetText and fs:GetText()
    if t == ITEM_BIND_ON_PICKUP then return 1 end
  end
  return 0 -- tooltip loaded and says nothing about binding on pickup
end

local function itemTraits(link)
  local fn = getInfoFn()
  if not fn then return nil, nil end
  local info = { fn(link) }
  if type(info[1]) == "table" then return info[1].stackCount, info[1].bindType end
  local stack, bind = tonumber(info[8]), tonumber(info[14])
  if stack and bind == nil then bind = bindFromTooltip(link) end
  return stack, bind
end

-- take every qualifying drop for yourself. Skips blacklisted items, anything the loot window has not told
-- us enough about, and stacking items that bind when picked up (a stack that does not bind is fine). Never touches the item afterwards: you still announce and trade it.
function BL:AutoLoot()
  if not self.db.autoLoot then return end
  if not (self.lootOpen and GiveMasterLoot and GetMasterLootCandidate) then return end
  local n = GetNumLootItems and GetNumLootItems() or 0
  local me = (UnitName and UnitName("player")) or ""
  local meFull = unitFull("player") or me
  local target = (self.db.autoLootTarget or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if target ~= "" and (self:SameName(target, me) or self:SameName(target, meFull)) then target = "" end
  local function isRecipient(cand)
    cand = strip(cand)
    if target ~= "" then return self:SameName(cand, target) end
    return self:SameName(cand, me) or self:SameName(cand, meFull)
  end
  local taken, skippedStack, skippedList, notFound = 0, 0, 0, 0
  local holderName
  for slot = n, 1, -1 do
    local isItem = (not LootSlotHasItem) or LootSlotHasItem(slot)
    local link = isItem and GetLootSlotLink and GetLootSlotLink(slot)
    if link and qualityOf(link) >= self.db.minQuality then
      local id = itemIdOf(link)
      local qty = GetLootSlotInfo and select(3, GetLootSlotInfo(slot)) or 1
      local stack, bind = itemTraits(link)
      local stacks = (tonumber(qty) or 1) > 1 or (stack or 0) > 1
      if self:Blacklisted(id) then
        skippedList = skippedList + 1
      elseif stack == nil or (stacks and bind == nil) or (stacks and bind == 1) then
        skippedStack = skippedStack + 1 -- stacks and binds on pickup, or we cannot tell: leave it in the window
      else
        local gave = false
        for i = 1, 40 do
          local cand = GetMasterLootCandidate(slot, i)
          if cand and isRecipient(cand) then
            GiveMasterLoot(slot, i)
            taken = taken + 1
            gave = true
            if target ~= "" then
              holderName = strip(cand)
              -- remember who has it, so the award says to trade with them and trade-fill leaves it alone
              for _, e in ipairs(self.queue) do
                if e.id == id and not e.winner and not e.holder and e.source == "loot" then e.holder = holderName break end
              end
            end
            break
          end
        end
        if not gave then notFound = notFound + 1 end
      end
    end
  end
  if taken > 0 then print_("auto-looted " .. taken .. (taken == 1 and " item" or " items") .. " to " .. (holderName or "you") .. ".") end
  if notFound > 0 then
    print_(notFound .. (notFound == 1 and " item" or " items") .. " left in the loot window: " .. (target ~= "" and target or "you") .. " is not in the master-loot list (out of range?).")
  end
  if skippedStack > 0 then print_(skippedStack .. " soulbound-stack or unknown item" .. (skippedStack == 1 and "" or "s") .. " left in the loot window.") end
  if skippedList > 0 then print_(skippedList .. " blacklisted item" .. (skippedList == 1 and "" or "s") .. " left in the loot window.") end
end

function BL:ScanLoot()
  if not self:IsMasterLooter() then return end
  local n = GetNumLootItems and GetNumLootItems() or 0
  local seen, added = {}, 0
  for slot = 1, n do
    local isItem = (not LootSlotHasItem) or LootSlotHasItem(slot)
    local link = isItem and GetLootSlotLink and GetLootSlotLink(slot)
    if link and qualityOf(link) >= self.db.minQuality then
      local id = itemIdOf(link)
      seen[id] = (seen[id] or 0) + 1
      if seen[id] > pendingCount(self, id) then
        local icon = GetLootSlotInfo and (GetLootSlotInfo(slot))
        if self:AddEntry(link, icon, "loot") then added = added + 1 end
      end
    end
  end
  if added > 0 then
    if self.ShowPanel then self:ShowPanel() end
    if self.RefreshUI then self:RefreshUI() end
  end
  self:AutoLoot()
end

-- items that went straight into the ML's bags (Forever auto-loot) still show up here
local selfLootPatterns
local function lootPatterns()
  if selfLootPatterns then return selfLootPatterns end
  selfLootPatterns = {}
  for _, g in ipairs({ "LOOT_ITEM_SELF", "LOOT_ITEM_PUSHED_SELF" }) do
    local s = _G[g]
    if type(s) == "string" then
      local p = s:gsub("([%^%$%(%)%.%[%]%*%+%-%?])", "%%%1"):gsub("%%s", "(.+)")
      selfLootPatterns[#selfLootPatterns + 1] = "^" .. p .. "$"
    end
  end
  return selfLootPatterns
end

function BL:OnSelfLoot(msg)
  if not self:IsMasterLooter() then return end
  if not (IsInGroup and IsInGroup()) then return end
  for _, pat in ipairs(lootPatterns()) do
    local link = msg:match(pat)
    if link and link:find("|Hitem:") then
      link = extractLinks(link)[1] or link
      if qualityOf(link) >= self.db.minQuality then
        local id = itemIdOf(link)
        local found
        for _, e in ipairs(self.queue) do
          if e.id == id and not e.winner then found = e break end
        end
        if found then
          found.inBags = true
        else
          local e = self:AddEntry(link, nil, "bags")
          if e then e.inBags = true end
          if self.ShowPanel then self:ShowPanel() end
        end
        if self.RefreshUI then self:RefreshUI() end
      end
      return
    end
  end
end

function BL:TryUpgrade(entry)
  if entry.source ~= "test" then return false end
  local real = realLink(entry.id)
  if real then
    entry.link, entry.source = real, "manual"
    entry.quality = qualityOf(real)
    return true
  end
  return false
end

function BL:UpgradeAll()
  local changed = false
  for _, e in ipairs(self.queue) do
    if self:TryUpgrade(e) then changed = true end
  end
  if changed and self.RefreshUI then self:RefreshUI() end
end

local MAX_CLEARED = 100

-- take an entry off the panel but keep everything collected about it (replies, winner, ...)
function BL:Archive(entry)
  local list = self.db.cleared
  entry.clearedAt = time()
  list[#list + 1] = entry
  while #list > MAX_CLEARED do table.remove(list, 1) end
end

function BL:Remove(entry)
  for i, e in ipairs(self.queue) do
    if e == entry then table.remove(self.queue, i) self:Archive(e) break end
  end
  if self.active == entry then self.active = nil end
  if self.RefreshUI then self:RefreshUI() end
end

-- put a cleared item back on the panel with all its replies and award intact
function BL:Restore(entry)
  local list = self.db.cleared
  for i, e in ipairs(list) do
    if e == entry then table.remove(list, i) break end
  end
  entry.clearedAt = nil
  self.queue[#self.queue + 1] = entry
  if self.RefreshUI then self:RefreshUI() end
end

-- permanently forget a cleared item (its replies and award note go with it; the history/CSV record stays)
function BL:DeleteCleared(entry)
  local list = self.db.cleared
  for i, e in ipairs(list) do
    if e == entry then
      table.remove(list, i)
      -- its award is part of Current History too, so it goes as well (otherwise it would reappear on its own)
      if entry.rec and entry.rec.pending then self:DeleteAward(entry.rec) end
      if self.CloseAwardFor then self:CloseAwardFor({ [entry] = true }) end
      if self.RefreshUI then self:RefreshUI() end
      return true
    end
  end
  return false
end

-- forget an award record: it stops counting toward that player's loot and leaves the CSV. The item itself
-- is untouched (nothing is taken back from anyone).
-- awards waiting to be saved to All History, newest first. An award only counts as waiting once its item is
-- finished with (removed from the panel or traded away); while the item is still on the panel it stays out.
function BL:PendingAwards()
  local out = {}
  local onPanel = {}
  for _, e in ipairs(self.queue or {}) do if e.rec then onPanel[e.rec] = true end end
  for _, r in ipairs(self.db.history or {}) do
    if r.pending and not onPanel[r] then out[#out + 1] = r end
  end
  table.sort(out, function(a, b) return (a.t or 0) > (b.t or 0) end)
  return out
end

-- move everything in Current History into All History as a new section of its own
function BL:SaveCurrent()
  local n = 0
  local batch = time()
  for _, r in ipairs(self.db.history or {}) do
    if r.batch and r.batch >= batch then batch = r.batch + 1 end -- every save is a new section
  end
  local saved = {}
  for _, r in ipairs(self:PendingAwards()) do
    r.pending = nil
    r.batch = batch
    saved[r] = true
    n = n + 1
  end
  -- removed-from-the-panel items whose award was just saved no longer need to wait in Current History
  local keep, gone = {}, {}
  for _, e in ipairs(self.db.cleared or {}) do
    if e.rec and saved[e.rec] then gone[e] = true else keep[#keep + 1] = e end
  end
  self.db.cleared = keep
  if self.CloseAwardFor then self:CloseAwardFor(gone) end -- the replies are not kept once it is in All History
  if self.RefreshUI then self:RefreshUI() end
  return n
end

function BL:DeleteAward(rec)
  local h = self.db.history
  for i, r in ipairs(h) do
    if r == rec then table.remove(h, i) if self.RefreshUI then self:RefreshUI() end return true end
  end
  return false
end

-- Loot history grouped into sessions (a raid night): a gap of more than 4 hours between awards starts a new
-- one. Newest session first; the awards inside a session are in the order they were given out.
local SESSION_GAP = 4 * 3600
-- All History only lists saved records; awards still waiting in Current History (rec.pending) are left out.
-- Records saved together (rec.batch) form a section of their own.
function BL:Sessions()
  local list = {}
  for i, r in ipairs(self.db.history) do
    if not r.pending then list[#list + 1] = { r = r, i = i } end
  end
  table.sort(list, function(a, b)
    local ta, tb = a.r.t or 0, b.r.t or 0
    if ta ~= tb then return ta < tb end
    return a.i < b.i
  end)
  local out, cur = {}, nil
  for _, x in ipairs(list) do
    local rec = x.r
    local tt = rec.t or 0
    local day = tostring(rec.date or ""):sub(1, 10)
    local new = not cur
    if cur then
      if rec.batch ~= cur.batch then new = true
      elseif tt > 0 and cur.lastT > 0 then new = (tt - cur.lastT) > SESSION_GAP
      else new = day ~= cur.day end
    end
    if new then
      cur = { t = tt, date = rec.date, day = day, first = rec, recs = {}, lastT = tt, batch = rec.batch }
      cur.key = (rec.batch and ("b" .. tostring(rec.batch) .. "-") or "") .. tostring(tt > 0 and tt or (rec.date or day))
      out[#out + 1] = cur
    end
    cur.recs[#cur.recs + 1] = rec
    if tt > 0 then cur.lastT = tt end
  end
  -- newest first
  local rev = {}
  for i = #out, 1, -1 do rev[#rev + 1] = out[i] end
  return rev
end

-- the newest session starts open, older ones collapsed, until you click them
function BL:SessionOpen(sess, isNewest)
  local v = self.db.sessionState[sess.key]
  if v == nil then return isNewest and true or false end
  return v
end

function BL:ToggleSession(sess, isNewest)
  self.db.sessionState[sess.key] = not self:SessionOpen(sess, isNewest)
  if self.RefreshUI then self:RefreshUI() end
end

function BL:DeleteSession(sess)
  local h, gone = self.db.history, {}
  for _, r in ipairs(sess.recs) do gone[r] = true end
  local keep, n = {}, 0
  for _, r in ipairs(h) do
    if gone[r] then n = n + 1 else keep[#keep + 1] = r end
  end
  self.db.history = keep
  if self.RefreshUI then self:RefreshUI() end
  return n
end

function BL:DeleteAllAwards()
  local n = #self.db.history
  self.db.history = {}
  if self.RefreshUI then self:RefreshUI() end
  return n
end

-- everything Current History lists: removed items plus awards whose item is gone from the panel
function BL:CurrentCount()
  local tied = {}
  for _, e in ipairs(self.db.cleared or {}) do if e.rec then tied[e.rec] = true end end
  local n = #(self.db.cleared or {})
  for _, r in ipairs(self:PendingAwards()) do if not tied[r] then n = n + 1 end end
  return n
end

function BL:DeleteAllCleared()
  local n = self:CurrentCount()
  for _, e in ipairs(self.db.cleared or {}) do
    if e.rec and e.rec.pending then self:DeleteAward(e.rec) end
  end
  for _, r in ipairs(self:PendingAwards()) do self:DeleteAward(r) end
  self.db.cleared = {}
  if self.CloseAwardFor then
    -- an open replies window for something that is now gone has nothing to show
    if self.CloseAwardAll then self:CloseAwardAll() end
  end
  if self.RefreshUI then self:RefreshUI() end
  return n
end

function BL:ClearDone()
  local keep = {}
  for _, e in ipairs(self.queue) do
    if e.winner then self:Archive(e) else keep[#keep + 1] = e end
  end
  self.queue = keep
  if self.RefreshUI then self:RefreshUI() end
end

function BL:ClearAll()
  for _, e in ipairs(self.queue) do self:Archive(e) end
  self.queue = {}
  self.active = nil
  if self.RefreshUI then self:RefreshUI() end
end

------------------------------------------------------------------------
-- announce
------------------------------------------------------------------------
-- The client can drop addon chat without any error. So after sending we wait for our own message to come
-- back as a chat event; if it does not, try the next route, and finally fill the chat box for a manual Enter.
local function simplify(t)
  t = tostring(t or "")
  t = t:gsub("||", "\1")
  t = t:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")
  t = t:gsub("\1", "|")
  return t
end
local function plainLinks(t) return (tostring(t):gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|cn[%w_]+:", ""):gsub("|r", ""):gsub("|H.-|h(.-)|h", "%1")) end

local sendGen = 0
local pending

local function slashFor(channel)
  if channel == "RAID_WARNING" then return "/rw " elseif channel == "RAID" then return "/raid " end
  return "/party "
end

local function sendChat(msg, channel, done, plainOnly, noRemember)
  local fallback = (channel == "RAID_WARNING") and "RAID" or channel
  local plan = {}
  local plain = plainLinks(msg)
  local hasLink = plain ~= msg
  if hasLink and plainOnly then
    -- fake/test links: skip straight to plain text, raid warning first
    if SendChatMessage then
      plan[#plan + 1] = { rank = 4, name = channel .. " with item name as plain text", fn = function() SendChatMessage(plain, channel) end, text = plain }
      if fallback ~= channel then
        plan[#plan + 1] = { rank = 5, name = fallback .. " with item name as plain text", fn = function() SendChatMessage(plain, fallback) end, text = plain }
      end
    end
  else
    if SendChatMessage then
      plan[#plan + 1] = { rank = 1, name = channel, fn = function() SendChatMessage(msg, channel) end, text = msg }
    end
    if C_ChatInfo and C_ChatInfo.SendChatMessage then
      plan[#plan + 1] = { rank = 2, name = channel .. " via C_ChatInfo", fn = function() C_ChatInfo.SendChatMessage(msg, channel) end, text = msg }
    end
    if fallback ~= channel and SendChatMessage then
      plan[#plan + 1] = { rank = 3, name = fallback .. " (raid warning not accepted)", fn = function() SendChatMessage(msg, fallback) end, text = msg }
    end
    if hasLink and SendChatMessage then
      plan[#plan + 1] = { rank = 4, name = channel .. " with item name as plain text (links not accepted)", fn = function() SendChatMessage(plain, channel) end, text = plain }
      if fallback ~= channel then
        plan[#plan + 1] = { rank = 5, name = fallback .. " with item name as plain text (links not accepted)", fn = function() SendChatMessage(plain, fallback) end, text = plain }
      end
    end
  end

  local function manual()
    local text = plainLinks(msg) == msg and msg or msg
    if ChatFrame_OpenChat then
      ChatFrame_OpenChat(slashFor(fallback) .. text)
      print_("|cffff4040Your client is not letting the addon post to chat.|r I put the message in your chat box. Press Enter to send it yourself.")
    else
      print_("|cffff4040Your client is not letting the addon post to chat.|r Send this yourself: " .. plain)
    end
    if done then done(false) end
  end

  local function try(i)
    local a = plan[i]
    if not a then return manual() end
    sendGen = sendGen + 1
    local my = sendGen
    pending = { gen = my, text = simplify(a.text), rank = a.rank, name = a.name, done = done, remember = not plainOnly and not noRemember }
    local ok, err = pcall(a.fn)
    if not ok then
      print_("|cffff4040could not send via " .. a.name .. ":|r " .. tostring(err))
      pending = nil
      return try(i + 1)
    end
    if C_Timer and C_Timer.After then
      C_Timer.After(1.5, function()
        if pending and pending.gen == my then
          pending = nil
          print_("not confirmed in chat via " .. a.name .. ", trying another way...")
          try(i + 1)
        end
      end)
    end
  end
  -- start at the first method at least as "far down" as the one that worked before
  local want = plainOnly and 1 or ((BL.db and BL.db.sendStage) or 1)
  local start = 1
  for i, a in ipairs(plan) do
    if a.rank >= want then start = i break end
  end
  try(start)
end

-- called for every incoming group chat line: is it our own pending message coming back?
function BL:OnEcho(text)
  if not pending then return end
  if simplify(text) == pending.text then
    local p = pending
    pending = nil
    if p.remember and p.rank > (self.db.sendStage or 1) then
      self.db.sendStage = p.rank
      print_("worked via: " .. p.name .. " (will use this first from now on; /bl sendreset to undo)")
    end
    if p.done then p.done(true) end
  end
end

BL.QUALITIES = {
  { q = 0, name = "Poor",      color = "|cff9d9d9d" },
  { q = 1, name = "Common",    color = "|cffffffff" },
  { q = 2, name = "Uncommon",  color = "|cff1eff00" },
  { q = 3, name = "Rare",      color = "|cff0070dd" },
  { q = 4, name = "Epic",      color = "|cffa335ee" },
  { q = 5, name = "Legendary", color = "|cffff8000" },
}
function BL:QualityName(q)
  for _, o in ipairs(self.QUALITIES) do if o.q == q then return o.name end end
  return tostring(q)
end

-- set the group's loot threshold to the minimum quality (only the party/raid leader can)
function BL:ApplyLootThreshold(quiet)
  if not self.db.syncThreshold then return false end
  local q = self.db.minQuality
  local inGroup = (IsInGroup and IsInGroup()) or (GetNumGroupMembers and GetNumGroupMembers() > 1)
  if not inGroup then
    if not quiet then print_("not in a group: the group loot threshold will be set next time you change this while leading one.") end
    return false
  end
  if not (UnitIsGroupLeader and UnitIsGroupLeader("player")) then
    if not quiet then print_("only the group leader can set the loot threshold. Ask the leader to set it to " .. self:QualityName(q) .. ".") end
    return false
  end
  local set = (C_PartyInfo and C_PartyInfo.SetLootThreshold) or SetLootThreshold
  if not set then
    if not quiet then print_("this client has no loot-threshold function; set it by hand in the group loot settings.") end
    return false
  end
  local ok = pcall(set, q)
  if not quiet then
    print_(ok and ("group loot threshold set to " .. self:QualityName(q) .. ".") or "the game refused to change the loot threshold; set it by hand.")
  end
  return ok
end

-- class colour escape for a class file token ("WARRIOR") or a class name ("Death Knight")
function BL:ClassHex(class)
  local token = tostring(class or ""):upper():gsub("%s+", "")
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
  if not c then return "|cffffffff" end
  local function b(v) return math.max(0, math.min(255, math.floor((v or 1) * 255 + 0.5))) end
  return string.format("|cff%02x%02x%02x", b(c.r), b(c.g), b(c.b))
end

function BL:MyName()
  return unitFull("player") or (UnitName and UnitName("player")) or ""
end
function BL:MyClass()
  if not UnitClass then return "" end
  local _, token = UnitClass("player")
  return token or ""
end

-- everyone in your group (you included) as { name, class }; the roster sheet when you are not grouped
function BL:GroupMembers()
  local out, seen = {}, {}
  local function add(name, class)
    if not name or name == "" then return end
    name = strip(name)
    local k = norm(name)
    if seen[k] then return end
    seen[k] = true
    out[#out + 1] = { name = name, class = class or "" }
  end
  local n = GetNumGroupMembers and GetNumGroupMembers() or 0
  if n > 0 then
    if IsInRaid and IsInRaid() and GetRaidRosterInfo then
      for i = 1, n do
        local name, _, _, _, _, classFile = GetRaidRosterInfo(i)
        add(name, classFile)
      end
    else
      add(self:MyName(), self:MyClass())
      for i = 1, n - 1 do
        local u = "party" .. i
        local cf = ""
        if UnitClass then local _, t = UnitClass(u) cf = t or "" end
        add(unitFull(u) or (UnitName and UnitName(u)), cf)
      end
    end
  else
    add(self:MyName(), self:MyClass())
    for _, p in ipairs(self.roster or {}) do add(p.name, p.class) end
  end
  table.sort(out, function(a, b) return a.name:lower() < b.name:lower() end)
  return out
end

function BL:SetMinQuality(q)
  q = tonumber(q)
  if not q then return end
  if q < 0 then q = 0 elseif q > 5 then q = 5 end
  self.db.minQuality = q
  self:ApplyLootThreshold()
  if self.RefreshOptions then self:RefreshOptions() end
end

function BL:Channel()
  if IsInRaid and IsInRaid() then
    local ok = (UnitIsGroupLeader and UnitIsGroupLeader("player")) or (UnitIsGroupAssistant and UnitIsGroupAssistant("player"))
    if self.db.useRaidWarning and ok then return "RAID_WARNING" end
    return "RAID"
  elseif IsInGroup and IsInGroup() then
    return "PARTY"
  end
  return nil
end

local function shortClass(cf)
  local t = { WARRIOR = "War", PALADIN = "Pal", HUNTER = "Hun", ROGUE = "Rog", PRIEST = "Pri", SHAMAN = "Sha", MAGE = "Mag", WARLOCK = "Lock", DRUID = "Dru" }
  return t[cf] or cf
end

-- everyone our history says already received this item, newest first
function BL:ReceivedList(itemId)
  local out = {}
  for _, r in ipairs(self.db.history or {}) do
    if tonumber(r.itemId) == tonumber(itemId) then out[#out + 1] = r end
  end
  table.sort(out, function(x, y) return (x.t or 0) > (y.t or 0) end)
  return out
end

-- readable names for the "Sim BiS:" line, by sim build key
BL.SPEC_NAMES = {
  druid_balance__default = "Balance Druid", druid_feralcat__defaults = "Feral Druid",
  hunter_dps__bm = "Beast Mastery Hunter", hunter_dps__mm = "Marksmanship Hunter",
  hunter_dps__sv = "Survival Hunter", hunter_dps__sv_melee = "Survival Hunter (melee)",
  hunter_dps__sv_weave = "Survival Hunter (melee weave)",
  mage_dps__arcane = "Arcane Mage", mage_dps__arcane_fire = "Arcane/Fire Mage", mage_dps__ffb = "Frostfire Mage",
  mage_dps__fire = "Fire Mage", mage_dps__frost_incin = "Frost Mage", mage_dps__frost_med = "Frost Mage",
  paladin_retribution__holy_shock = "Ret Pally", paladin_retribution__unsealed_wrath = "Ret Pally",
  priest_dps__shadow = "Shadow Priest",
  rogue_dps__asn_muti = "Assassination Rogue", rogue_dps__combat_bs = "Combat Rogue", rogue_dps__combat_ss = "Combat Rogue",
  rogue_dps__combat_venom = "Combat Rogue", rogue_dps__hemo_seal_fate = "Hemo Rogue", rogue_dps__subtlety_death_mark = "Subtlety Rogue",
  shaman_elemental__default = "Elemental Shaman", shaman_enhancement__default = "Enhance Shaman",
  warlock_dps__aff_wrack = "Affliction Warlock", warlock_dps__demo_fire_brand = "Demo Warlock", warlock_dps__demo_shadow_brand = "Demo Warlock",
  warlock_dps__destro = "Destro Warlock", warlock_dps__sm_ruin = "SM/Ruin Warlock",
  warrior_dps__pre_bis_arms = "Arms War", warrior_dps__pre_bis_fury = "Fury War",
}

-- adds the sim detail for an item to a tooltip: BiS specs with their sim gain, then the specs it is close for.
-- returns true when it added anything.
function BL:AddSimLines(tt, itemId)
  local it = D.items[tonumber(itemId)]
  if not it or not tt then return false end
  local function nm(b)
    local info = D.builds[b]
    if not info then return tostring(b) end
    return self:ClassHex(info.class) .. (BL.SPEC_NAMES[b] or ((info.label or b) .. " " .. (info.class or ""))) .. "|r"
  end
  local keys = {}
  for b in pairs(it.w or {}) do keys[#keys + 1] = b end
  table.sort(keys)
  local any = false
  for i, b in ipairs(keys) do
    if i == 1 then tt:AddLine("BiS for:", 1, 0.82, 0); any = true end
    tt:AddLine(string.format("%s  |cff66ff66+%s|r", nm(b), tostring(it.w[b])), 1, 1, 1)
  end
  local dk = {}
  for b in pairs(it.d or {}) do dk[#dk + 1] = b end
  table.sort(dk)
  for i, b in ipairs(dk) do
    if i == 1 then
      if any then tt:AddLine(" ") end
      tt:AddLine("Close, but not BiS (sim change):", 1, 0.82, 0); any = true
    end
    tt:AddLine(string.format("%s  |cffb3b3b3%s|r", nm(b), tostring(it.d[b])), 1, 1, 1)
  end
  if not any then tt:AddLine("Not BiS for any sim spec", 0.6, 0.6, 0.6) end
  return true
end

-- "Fury War, Feral Druid" - spec labels the sim says this item is BiS for, roster specs first
function BL:BisSpecs(entry, colored)
  local it = D.items[entry.id]
  if not it then return {} end
  local out, seen = {}, {}
  local function add(b)
    local info = D.builds[b]
    if info then
      local s = BL.SPEC_NAMES[b] or (info.label:gsub(", .*$", "") .. " " .. shortClass(info.class))
      if colored then s = BL:ClassHex(info.class) .. s .. "|r" end
      if not seen[s] then seen[s] = true; out[#out + 1] = s end
    end
  end
  local mine = {}
  for _, p in ipairs(self.roster) do
    for _, b in ipairs(p.builds) do mine[b] = true end
  end
  local keys = {}
  for b in pairs(it.w) do keys[#keys + 1] = b end
  table.sort(keys, function(a, b)
    if (mine[a] and 1 or 0) ~= (mine[b] and 1 or 0) then return mine[a] and true or false end
    return a < b
  end)
  for _, b in ipairs(keys) do if mine[b] then add(b) end end
  if #out == 0 then for _, b in ipairs(keys) do add(b) end end
  return out
end

function BL:BuildAnnounce(entry)
  local lines = {}
  -- a literal "|" in chat must be written "||" or the client rejects the message ("Invalid escape code")
  lines[1] = PREFIX .. entry.link .. " - reply BiS || MS || Situational (S) || OS"

  -- second line: what the sim says, and which roster players it fits
  -- plain text only: Forever silently drops group chat that carries colour codes (tested), so spec names are
  -- coloured in the BonkLoot windows but never in what is sent to the raid
  local specPart, rosterPart
  local specs = self:BisSpecs(entry)
  if #specs > 0 then
    local s = "Sim BiS: "
    for i, sp in ipairs(specs) do
      local nxt = s .. (i > 1 and ", " or "") .. sp
      if #nxt > 110 then s = s .. " +" .. (#specs - i + 1) .. " more" break end
      s = nxt
    end
    specPart = s
  end
  if self.db.announceRoster then
    local fits = {}
    for _, c in ipairs(self:Candidates(entry)) do
      if (c.kind == "bis" or c.kind == "near") then fits[#fits + 1] = c end
    end
    if #fits > 0 then
      local l = "Roster fits:"
      local first = true
      for i, c in ipairs(fits) do
        if i > 6 then break end
        local piece = string.format("%s %s (%s%s, %d received)", first and "" or ",", c.name, (c.label or ""):gsub(", .*$", ""),
          c.kind == "bis" and "" or " ~", c.total)
        if #l + #piece > 120 then break end
        l = l .. piece
        first = false
      end
      rosterPart = l
    end
  end
  -- one line when it fits (the game cuts messages at 255 characters, and a cut could land inside a colour
  -- code), otherwise the roster fits go on a line of their own
  if specPart and rosterPart then
    local joined = specPart .. ". " .. rosterPart
    if #joined <= 250 then lines[2] = joined else lines[2] = specPart; lines[3] = rosterPart end
  elseif specPart or rosterPart then
    lines[2] = specPart or rosterPart
  end
  return lines
end

function BL:SendTest(ch)
  sendChat("[BonkLoot] test message - ignore", ch, function(ok)
    if ok then print_("test message arrived in chat, so plain text works.") end
  end)
end

function BL:Announce(entry)
  if entry.winner then
    print_("That item is awarded to " .. entry.winner .. ". Use Undo award first, then announce again.")
    return
  end
  self:TryUpgrade(entry)
  self.active = entry
  local lines = self:BuildAnnounce(entry)
  local ch = self:Channel()
  if not ch then
    print_("PREVIEW only - you are not in a party/raid, so nothing was sent. This is what the raid would see:")
    for _, l in ipairs(lines) do print_(l) end
    previewNotice(lines[1])
  else
    local follow = ch == "RAID_WARNING" and "RAID" or ch
    sendChat(lines[1], ch, function(ok)
      if not ok or not lines[2] then return end
      -- the follow-up lines carry no links, so a colour problem must not change how the first line is sent
      sendChat(lines[2], follow, function(ok2)
        if ok2 and lines[3] then sendChat(lines[3], follow, nil, nil, true) end
      end, nil, true)
    end, entry.source == "test")
    print_("announcing " .. entry.link .. " to " .. ch .. "...")
  end
  entry.announced = true
  if self.RefreshUI then self:RefreshUI() end
end

------------------------------------------------------------------------
-- raider replies (MS / OS) while an item is active
------------------------------------------------------------------------
-- case-insensitive; "s" or the full word both mean Situational
local RESP = {
  bis = "BIS",
  ms = "MS", main = "MS", need = "MS",
  s = "S", sit = "S", situational = "S",
  os = "OS", off = "OS", greed = "OS",
}

function BL:OnChat(msg, sender)
  local e = self.active
  if not e or e.winner or not msg or not sender then return end
  if msg:sub(1, #PREFIX) == PREFIX then return end
  local word = msg:lower():match("^%s*(%a+)%s*$")
  local r = word and RESP[word]
  if not r then return end
  e.resp[self:Key(sender)] = r
  if self.RefreshUI then self:RefreshUI() end
end

------------------------------------------------------------------------
-- award + history
------------------------------------------------------------------------
local function isTier(id)
  local it = D.items[id]
  return it and it.slot and it.slot:lower():find("tier") and true or false
end

function BL:FindSlot(entry)
  if not (GetNumLootItems and GetLootSlotLink) then return nil end
  for slot = 1, GetNumLootItems() do
    local link = GetLootSlotLink(slot)
    if link and itemIdOf(link) == entry.id then return slot end
  end
end

function BL:TryMasterLoot(entry, playerName)
  if not (self.lootOpen and GiveMasterLoot and GetMasterLootCandidate) then return false end
  local slot = self:FindSlot(entry)
  if not slot then return false end
  for i = 1, 40 do
    local cand = GetMasterLootCandidate(slot, i)
    if cand and self:Key(cand) == self:Key(playerName) then
      GiveMasterLoot(slot, i)
      return true
    end
  end
  return false
end

------------------------------------------------------------------------
-- roster editing (used by the Roster window in the options)
------------------------------------------------------------------------
BL.CLASSES = { "Warrior", "Paladin", "Hunter", "Rogue", "Priest", "Shaman", "Mage", "Warlock", "Druid" }
local CLASS_ALIAS = { pally = "Paladin", lock = "Warlock", war = "Warrior", dru = "Druid", sham = "Shaman", hunt = "Hunter", ret = "Paladin" }
local ROLES = { "Tank", "Healer", "DPS" }

-- "pally", "WARLOCK", "dru" -> "Paladin", "Warlock", "Druid"; nil when it is not a class
function BL:NormalizeClass(text)
  local t = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if t == "" then return nil end
  if CLASS_ALIAS[t] then return CLASS_ALIAS[t] end
  local hit, n = nil, 0
  for _, c in ipairs(self.CLASSES) do
    if c:lower() == t then return c end
    if c:lower():sub(1, #t) == t then hit, n = c, n + 1 end
  end
  return n == 1 and hit or nil
end

function BL:NormalizeRole(text)
  local t = tostring(text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if t == "" then return nil end
  for _, r in ipairs(ROLES) do
    if r:lower():sub(1, #t) == t then return r end
  end
  if t == "heal" or t == "healing" or t == "dps" then return t == "dps" and "DPS" or "Healer" end
  return nil
end

-- the saved roster list, started from the built-in one the first time you change something
function BL:EditableRoster()
  if not self.db.roster then
    self.db.roster = {}
    for _, r in ipairs(D.roster or {}) do
      self.db.roster[#self.db.roster + 1] = { name = r.name, role = r.role, class = r.class, spec = r.spec, good = 0, tier = 0 }
    end
  end
  return self.db.roster
end

-- change one field of one roster row. Returns true, or false plus a message to show.
function BL:RosterSetField(index, field, value)
  local list = self:EditableRoster()
  local r = list[index]
  if not r then return false, "no such player" end
  value = tostring(value or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if field == "name" then
    if value == "" then return false, "a player needs a name" end
    for i, o in ipairs(list) do
      if i ~= index and norm(o.name) == norm(value) then return false, value .. " is already on the roster" end
    end
    local old = r.name
    if old ~= value then
      -- keep their loot totals: awards recorded under the old name move to the new one
      for _, h in ipairs(self.db.history or {}) do
        if self:Key(h.player) == norm(old) then h.player = value end
      end
      r.name = value
    end
  elseif field == "class" then
    local c = self:NormalizeClass(value)
    if not c then return false, "'" .. value .. "' is not a class (Warrior, Paladin, Hunter, Rogue, Priest, Shaman, Mage, Warlock, Druid)" end
    r.class = c
  elseif field == "role" then
    local ro = self:NormalizeRole(value)
    if not ro then return false, "role should be Tank, Healer or DPS" end
    r.role = ro
  elseif field == "spec" then
    r.spec = value
  else
    return false, "unknown field"
  end
  self:BuildRoster()
  if self.RefreshUI then self:RefreshUI() end
  if self.RefreshRosterEditor then self:RefreshRosterEditor() end
  return true
end

function BL:RosterAddBlank()
  local list = self:EditableRoster()
  local n, name = 1, "New Player"
  local function taken(nm) for _, o in ipairs(list) do if norm(o.name) == norm(nm) then return true end end end
  while taken(name) do n = n + 1; name = "New Player " .. n end
  list[#list + 1] = { name = name, role = "DPS", class = "", spec = "", good = 0, tier = 0 }
  self:BuildRoster()
  if self.RefreshRosterEditor then self:RefreshRosterEditor() end
  return #list
end

function BL:RosterRemove(index)
  local list = self:EditableRoster()
  if not list[index] then return false end
  table.remove(list, index)
  self:BuildRoster()
  if self.RefreshUI then self:RefreshUI() end
  if self.RefreshRosterEditor then self:RefreshRosterEditor() end
  return true
end

-- someone in the raid who is not on the roster has just been given loot: put them on it (spec unknown)
function BL:AddToRoster(name, classToken)
  name = strip(name)
  if name == "" or self:FindPlayer(name) then return false end
  if not classToken or classToken == "" then
    for _, m in ipairs(self:GroupMembers()) do
      if self:SameName(m.name, name) then classToken = m.class break end
    end
  end
  local class = tostring(classToken or ""):lower():gsub("^%l", string.upper)
  self:EditableRoster()
  self.db.roster[#self.db.roster + 1] = { name = name, role = "", class = class, spec = "", good = 0, tier = 0 }
  self:BuildRoster()
  print_(name .. (class ~= "" and (" (" .. class .. ")") or "") .. " was not on the roster, so they were added. Their spec is unknown; use Import roster to give them one.")
  return true
end

function BL:Award(entry, playerName, opts)
  if not entry or entry.winner then return end
  local p = self:FindPlayer(playerName)
  if not p and self:AddToRoster(playerName) then p = self:FindPlayer(playerName) end
  local resp = entry.resp[self:Key(playerName)]
  local given = self:TryMasterLoot(entry, playerName)
  playerName = p and p.name or strip(playerName)
  entry.winner = playerName
  entry.delivered = given
  local rec = {
    t = time(), date = date("%Y-%m-%d %H:%M:%S"),
    player = playerName, class = p and p.class or "", spec = p and p.spec or "",
    itemId = entry.id, item = entry.name, link = entry.link,
    boss = entry.boss or "", raid = entry.raid or "",
    resp = resp or "", counts = not (resp == "OS" or resp == "ALT" or resp == "S"),
    tier = isTier(entry.id), by = UnitName and UnitName("player") or "",
    pending = true, -- shows in Current History until you save it to All History
  }
  table.insert(self.db.history, rec)
  entry.rec = rec
  if self.db.announceWinner then
    local ch = self:Channel()
    local me = unitFull("player") or ""
    local mp = self:FindPlayer(me)
    local lootMaster = entry.holder or (mp and mp.name or me)
    local msg
    if opts and opts.from then
      msg = PREFIX .. entry.link .. " Correction: awarded to " .. rec.player .. " instead of " .. opts.from .. "."
    else
      msg = PREFIX .. entry.link .. " Awarded to " .. rec.player .. "."
    end
    if not given then msg = msg .. " Open trade with " .. lootMaster .. "." end
    if ch then
      sendChat(msg, ch == "RAID_WARNING" and "RAID" or ch, nil, entry.source == "test")
    else
      print_("(not in a group, so the award was not announced in chat)")
    end
  end
  if given then
    print_(entry.link .. " given to " .. rec.player .. " and recorded.")
  else
    print_(entry.link .. " recorded for " .. rec.player .. ". Trade it to them (loot window not open / not in master-loot list).")
  end
  if self.active == entry then self.active = nil end
  if self.RefreshUI then self:RefreshUI() end
end

-- nobody wants it: mark the item for disenchanting. Recorded in the history (resp "DE") but it never counts
-- as loot for anyone. If a disenchanter is set (/bl de set Name), the item is awarded to them so the trade
-- window fills for them like any other award.
function BL:MarkDisenchant(entry)
  if not entry or entry.winner then return end
  local who = (self.db.deName or ""):gsub("^%s+", ""):gsub("%s+$", "")
  if who ~= "" and self:SameName(who, self:MyName()) then who = "" end -- picking yourself means "keep it"
  local p = who ~= "" and self:FindPlayer(who) or nil
  local given = false
  if who ~= "" then given = self:TryMasterLoot(entry, who) end
  local name = who ~= "" and (p and p.name or strip(who)) or "Disenchant"
  entry.winner = name
  entry.de = true
  entry.delivered = (who == "") and true or given
  local rec = {
    t = time(), date = date("%Y-%m-%d %H:%M:%S"),
    player = name, class = p and p.class or "", spec = p and p.spec or "",
    itemId = entry.id, item = entry.name, link = entry.link,
    boss = entry.boss or "", raid = entry.raid or "",
    resp = "DE", counts = false, tier = false,
    by = UnitName and UnitName("player") or "",
    pending = true,
  }
  table.insert(self.db.history, rec)
  entry.rec = rec
  if self.db.announceWinner then
    local ch = self:Channel()
    local msg = PREFIX .. entry.link .. " - no takers, marked for Disenchant."
    if who ~= "" and not given then msg = msg .. " Trade it to " .. name .. "." end
    if ch then
      sendChat(msg, ch == "RAID_WARNING" and "RAID" or ch, nil, entry.source == "test")
    else
      print_("(not in a group, so this was not announced in chat)")
    end
  end
  print_(entry.link .. " marked for Disenchant" .. (who ~= "" and (" -> " .. name) or "") .. ".")
  if self.active == entry then self.active = nil end
  if self.RefreshUI then self:RefreshUI() end
end

-- take an award back: removes its history record (so counts go back down) and frees the item to be
-- announced / awarded again. Replies are kept so people can change them.
function BL:UndoAward(entry, silent)
  if not entry or not entry.winner then return false end
  local old, wasDelivered = entry.winner, entry.delivered
  local removed = false
  local h = self.db.history
  if entry.rec then
    for i = #h, 1, -1 do
      if h[i] == entry.rec then table.remove(h, i); removed = true break end
    end
  end
  if not removed then -- entry from before the record was linked: match by item and player
    for i = #h, 1, -1 do
      if h[i].itemId == entry.id and self:Key(h[i].player) == self:Key(old) then table.remove(h, i) break end
    end
  end
  local wasDE = entry.de
  entry.winner, entry.delivered, entry.rec, entry.de = nil, nil, nil, nil
  -- an item that was already in Current History is open business again: back onto the BonkLoot window
  local wasCleared = false
  for _, e in ipairs(self.db.cleared or {}) do if e == entry then wasCleared = true break end end
  if wasCleared then
    self:Restore(entry)
    if not silent then print_(entry.link .. " is back in the BonkLoot window.") end
  end
  if not silent then
    print_((wasDE and "Disenchant mark" or "Award") .. " of " .. entry.link .. (wasDE and "" or (" to " .. old)) .. " cancelled and removed from the history.")
    if wasDelivered and not wasDE then
      print_("|cffffd100" .. old .. " already received the item from the loot window. Ask them to trade it back.|r")
    end
    local ch = self:Channel()
    if ch then sendChat(PREFIX .. entry.link .. " Award to " .. old .. " cancelled.", ch == "RAID_WARNING" and "RAID" or ch, nil, entry.source == "test") end
  end
  if self.RefreshUI then self:RefreshUI() end
  return true, old, wasDelivered
end

-- move an award from the current holder to someone else
function BL:Reassign(entry, newName)
  if not entry or not entry.winner then return end
  local ok, old, wasDelivered = self:UndoAward(entry, true)
  if not ok then return end
  self:Award(entry, newName, { from = old })
  if wasDelivered then
    print_("|cffffd100" .. old .. " already received the item from the loot window. Ask them to trade it to " .. strip(newName) .. ".|r")
  end
end

-- set or change someone's reply by hand (resp = "BIS" | "MS" | "S" | "OS", or nil to clear it).
-- If they already hold the item, their history record follows the new reply.
BL.REPLY_CHOICES = {
  { key = "BIS", label = "BiS" }, { key = "MS", label = "Main spec" }, { key = "S", label = "Situational" },
  { key = "OS", label = "Off spec" },
}
function BL:SetReply(entry, name, resp)
  if not entry or not name or name == "" then return false end
  local k = self:Key(name)
  if resp == "" or resp == "NONE" then resp = nil end
  entry.resp[k] = resp
  if entry.rec and entry.winner and self:Key(entry.winner) == k then
    entry.rec.resp = resp or ""
    entry.rec.counts = not (resp == "OS" or resp == "ALT" or resp == "S")
  end
  if self.RefreshUI then self:RefreshUI() end
  return true
end

function BL:ClearReplies(entry)
  if not entry then return end
  entry.resp = {}
  if self.RefreshUI then self:RefreshUI() end
end

function BL:UndoLast()
  local h = table.remove(self.db.history)
  if not h then print_("History is empty.") return end
  print_("Removed last award: " .. tostring(h.item) .. " -> " .. tostring(h.player))
  if self.RefreshUI then self:RefreshUI() end
end


------------------------------------------------------------------------
-- auto-fill the trade window (never presses Accept)
------------------------------------------------------------------------
local function tradePartner()
  local n = UnitName and UnitName("NPC")
  if (not n or n == "") and UnitName then n = UnitName("npc") end
  if not n or n == "" then
    local fs = TradeFrameRecipientNameText or (TradeFrame and TradeFrame.RecipientNameText)
    if fs and fs.GetText then n = fs:GetText() end
  end
  return n
end

-- how many of the item sit in one bag slot (a stack counts as its size)
local function slotCount(bag, slot)
  if C_Container and C_Container.GetContainerItemInfo then
    local info = C_Container.GetContainerItemInfo(bag, slot)
    if type(info) == "table" and tonumber(info.stackCount) then return info.stackCount end
  elseif GetContainerItemInfo then
    local _, c = GetContainerItemInfo(bag, slot)
    if tonumber(c) then return c end
  end
  return 1
end

local function bagApi()
  local C = C_Container
  return (C and C.GetContainerNumSlots) or GetContainerNumSlots,
         (C and C.GetContainerItemID) or GetContainerItemID,
         (C and C.PickupContainerItem) or PickupContainerItem
end

local function lastBag() return (NUM_BAG_SLOTS or 4) + (NUM_REAGENTBAG_SLOTS or 0) end

-- first bag/slot holding itemId that is not locked
function BL:FindInBags(itemId)
  local numSlots, getID = bagApi()
  if not (numSlots and getID) then return nil end
  for bag = 0, lastBag() do
    for slot = 1, (numSlots(bag) or 0) do
      if getID(bag, slot) == itemId then
        local locked = false
        if C_Container and C_Container.GetContainerItemInfo then
          local info = C_Container.GetContainerItemInfo(bag, slot)
          if type(info) == "table" and info.isLocked then locked = true end
        end
        if not locked then return bag, slot end
      end
    end
  end
  return nil
end

function BL:CountInBags(itemId)
  local numSlots, getID = bagApi()
  local n = 0
  if not (numSlots and getID) then return 0 end
  for bag = 0, lastBag() do
    for slot = 1, (numSlots(bag) or 0) do
      if getID(bag, slot) == itemId then n = n + slotCount(bag, slot) end
    end
  end
  return n
end

local function firstFreeTradeSlot(from)
  for i = from or 1, 6 do
    local name = GetTradePlayerItemInfo(i)
    if not name or name == "" then return i end
  end
  return nil
end

-- manual = typed /bl trade: skip the duplicate guard and always explain what it sees
function BL:OnTradeShow(manual)
  if not manual and GetTime then
    -- the event and the frame hook can both fire for one trade
    local nowT = GetTime()
    if self.lastTradeT and nowT - self.lastTradeT < 1 then return end
    self.lastTradeT = nowT
  end
  if not self.db.autoTrade then
    if manual then print_("Fill the trade window is turned off in the options.") end
    return
  end
  local partner = tradePartner()
  local pending = {}
  for _, e in ipairs(self.queue) do
    if e.winner and not e.delivered and not e.tradePlaced then
      if e.holder then
        if partner and self:SameName(e.winner, partner) then
          print_(e.link .. " is held by " .. e.holder .. ", who has to trade it to " .. e.winner .. ".")
        end
      else
        pending[#pending + 1] = e
      end
    end
  end
  if manual then
    print_("trade check: window " .. ((TradeFrame and TradeFrame.IsShown and TradeFrame:IsShown()) and "open" or "NOT open")
      .. ", partner " .. tostring(partner) .. ", awards waiting for a trade: " .. #pending)
  end
  if #pending == 0 then return end -- nothing awarded and undelivered, so stay quiet
  if not partner or partner == "" then
    print_("Trade opened, but I could not read who you are trading with. Add the item by hand.")
    return
  end
  local wanted = {}
  for _, e in ipairs(pending) do
    if self:SameName(e.winner, partner) then wanted[#wanted + 1] = e end
  end
  if #wanted == 0 then
    local names, seen = {}, {}
    for _, e in ipairs(pending) do if not seen[e.winner] then seen[e.winner] = true names[#names + 1] = e.winner end end
    print_("Trade opened with " .. partner .. ", but no undelivered award is for them. Waiting on: " .. table.concat(names, ", ") .. ".")
    return
  end
  local function go() self:FillTrade(partner, wanted) end
  if C_Timer and C_Timer.After then C_Timer.After(0.3, go) else go() end
end

-- Puts each awarded item into a free trade slot. Does nothing unless every safety check passes.
-- It only ever picks up and drops; it never calls AcceptTrade, you press Accept yourself.
function BL:FillTrade(partner, wanted)
  if not (ClickTradeButton and GetTradePlayerItemInfo) then
    print_("This client has no trade-window functions the addon can use. Trade the item by hand.")
    return
  end
  if InCombatLockdown and InCombatLockdown() then
    print_("You are in combat, so I did not touch your bags or the trade window.")
    return
  end
  if TradeFrame and TradeFrame.IsShown and not TradeFrame:IsShown() then
    print_("The trade window was not open when I tried to fill it.")
    return
  end
  local now = tradePartner()
  if not now or not self:SameName(now, partner) then
    print_("The trade partner changed before I could fill the window, so I did nothing.")
    return
  end
  if CursorHasItem and CursorHasItem() then
    print_("Your cursor is holding something, so I did not touch the trade window. Put it down and reopen the trade.")
    return
  end
  local _, _, pickup = bagApi()
  if not pickup then
    print_("This client has no bag function the addon can use. Add the item by hand.")
    return
  end
  local split = (C_Container and C_Container.SplitContainerItem) or SplitContainerItem

  -- One item at a time with a short pause between them. The game confirms a trade slot a moment after the click,
  -- so asking for "the first empty slot" again straight away returned the same slot and the second item pushed the
  -- first one back out. We remember the slots we used and only go upward.
  local nextSlot = 1
  local function place(e)
    local slotIdx = firstFreeTradeSlot(nextSlot)
    if not slotIdx then
      print_("The trade window is full, so " .. e.link .. " was not added.")
      return
    end
    local bag, slot = self:FindInBags(e.id)
    if not bag then
      print_("I could not find " .. e.link .. " in your bags. If someone else looted it, they have to trade it to " .. e.winner .. ".")
      return
    end
    local before = self:CountInBags(e.id)
    local ok
    if split and slotCount(bag, slot) > 1 then
      ok = pcall(split, bag, slot, 1) -- stackable item: trade one, not the whole stack
    else
      ok = pcall(pickup, bag, slot)
    end
    if ok then ok = pcall(ClickTradeButton, slotIdx) end
    if CursorHasItem and CursorHasItem() then
      if ClearCursor then ClearCursor() end
      print_("The game would not put " .. e.link .. " in the trade (it may not be tradeable). Your cursor was cleared.")
    elseif ok then
      e.tradePlaced = { count = before, slot = slotIdx }
      nextSlot = slotIdx + 1
      print_("Put " .. e.link .. " in the trade with " .. e.winner .. ". Check it, then press Accept yourself.")
    end
  end

  local todo = {}
  for _, e in ipairs(wanted) do
    if e.winner and not e.delivered and not e.tradePlaced then todo[#todo + 1] = e end
  end
  local function step(i)
    local e = todo[i]
    if not e then return end
    if i > 1 then -- re-check before each further item
      if TradeFrame and TradeFrame.IsShown and not TradeFrame:IsShown() then return end
      local who = tradePartner()
      if not who or not self:SameName(who, partner) then return end
      if InCombatLockdown and InCombatLockdown() then return end
      if CursorHasItem and CursorHasItem() then
        print_("Your cursor is holding something, so I stopped filling the trade. Reopen the trade for the rest.")
        return
      end
    end
    place(e)
    if todo[i + 1] then
      if C_Timer and C_Timer.After then C_Timer.After(0.4, function() BL:Try(function() step(i + 1) end) end)
      else step(i + 1) end
    end
  end
  step(1)
end

-- the client may not send TRADE_SHOW the way we expect, so also watch the trade frame itself
function BL:HookTradeFrame()
  if self.tradeHooked or not (TradeFrame and TradeFrame.HookScript) then return end
  self.tradeHooked = true
  TradeFrame:HookScript("OnShow", function() BL:Try(function() BL:OnTradeShow() end) end)
end

-- after the trade window closes, see whether the item really left your bags
function BL:OnTradeClosed()
  local function check()
    local done = {}
    -- several copies of one item can be in the same trade: count how many really left the bags and
    -- mark that many of those awards (not all of them) as delivered
    local byId = {}
    for _, e in ipairs(self.queue) do
      if e.tradePlaced then
        local g = byId[e.id]
        if not g then g = { list = {}, before = e.tradePlaced.count } byId[e.id] = g end
        g.list[#g.list + 1] = e
        if e.tradePlaced.count > g.before then g.before = e.tradePlaced.count end
      end
    end
    for id, g in pairs(byId) do
      local left = math.max(0, g.before - self:CountInBags(id))
      for _, e in ipairs(g.list) do
        if left > 0 then
          left = left - 1
          e.delivered = true
          done[#done + 1] = e
          print_(e.link .. " was traded to " .. tostring(e.winner) .. ". Moved to Current History.")
        end
        e.tradePlaced = nil
      end
    end
    -- a traded item is finished: it leaves the panel and its award shows up in Current History
    for _, e in ipairs(done) do self:Remove(e) end
    if self.RefreshUI then self:RefreshUI() end
  end
  if C_Timer and C_Timer.After then C_Timer.After(0.6, check) else check() end
end

------------------------------------------------------------------------
-- CSV
------------------------------------------------------------------------
function BL:HistoryCSV()
  local rows = { "Date,Player,Class,Spec,Item,ItemID,Boss,Raid,Response,CountsAsGood,Tier,AwardedBy" }
  for _, h in ipairs(self.db.history) do
    rows[#rows + 1] = table.concat({
      csvq(h.date), csvq(h.player), csvq(h.class), csvq(h.spec), csvq(h.item), csvq(h.itemId),
      csvq(h.boss), csvq(h.raid), csvq(h.resp), csvq(h.counts == false and "no" or "yes"),
      csvq(h.tier and "yes" or "no"), csvq(h.by),
    }, ",")
  end
  return table.concat(rows, "\n")
end

-- roster with live counts, same headers the sheet uses, ready to paste back
function BL:RosterCSV()
  local rows = { "Name,Role,Class,Spec,Total Loot" }
  for _, p in ipairs(self.roster) do
    local g, t = self:Counts(p.name)
    rows[#rows + 1] = table.concat({ csvq(p.name), csvq(p.role), csvq(p.class), csvq(p.spec), g + t }, ",")
  end
  return table.concat(rows, "\n")
end

------------------------------------------------------------------------
-- roster import (paste from the sheet: tab- or comma-separated)
------------------------------------------------------------------------
local function splitLine(line, delim)
  local out, i, n = {}, 1, #line
  local cur, inq = {}, false
  while i <= n do
    local ch = line:sub(i, i)
    if inq then
      if ch == '"' then
        if line:sub(i + 1, i + 1) == '"' then cur[#cur + 1] = '"'; i = i + 1 else inq = false end
      else cur[#cur + 1] = ch end
    else
      if ch == '"' then inq = true
      elseif ch == delim then out[#out + 1] = table.concat(cur); cur = {}
      else cur[#cur + 1] = ch end
    end
    i = i + 1
  end
  out[#out + 1] = table.concat(cur)
  return out
end

local function trim(s) return (tostring(s or ""):gsub("^%s+", ""):gsub("%s+$", "")) end

function BL:ParseRosterText(text)
  local lines = {}
  for line in (text .. "\n"):gmatch("(.-)\r?\n") do
    if trim(line) ~= "" then lines[#lines + 1] = line end
  end
  if #lines < 2 then return nil, "need a header row and at least one player" end
  local delim = lines[1]:find("\t") and "\t" or ","
  local header = splitLine(lines[1], delim)
  local col = {}
  for i, h in ipairs(header) do
    local k = trim(h):lower()
    if k == "name" then col.name = i
    elseif k == "role" then col.role = i
    elseif k == "class" then col.class = i
    elseif k == "spec" then col.spec = i
    elseif k:find("good") then col.good = i
    elseif k:find("pieces") then col.tier = i end
  end
  if not (col.name and col.class) then return nil, "header needs at least Name and Class columns" end
  local roster = {}
  for li = 2, #lines do
    local f = splitLine(lines[li], delim)
    local name = trim(f[col.name])
    if name ~= "" then
      local goodTxt = col.good and trim(f[col.good]) or ""
      local tierTxt = col.tier and trim(f[col.tier]) or ""
      roster[#roster + 1] = {
        name = name,
        role = col.role and trim(f[col.role]) or "DPS",
        class = trim(f[col.class]),
        spec = col.spec and trim(f[col.spec]) or "",
        good = 0, tier = 0, -- any loot columns in the paste are ignored: totals come from the history
      }
    end
  end
  if #roster == 0 then return nil, "no players found" end
  return roster
end

-- loot history import: the same CSV Export history makes. Rows already in the history (same date, player
-- and item) are skipped, so importing the same file twice does nothing.
function BL:ParseHistoryText(text)
  local lines = {}
  for line in ((text or "") .. "\n"):gmatch("(.-)\r?\n") do
    if trim(line) ~= "" then lines[#lines + 1] = line end
  end
  if #lines < 2 then return nil, "need a header row and at least one award" end
  local delim = lines[1]:find("\t") and "\t" or ","
  local col = {}
  for i, h in ipairs(splitLine(lines[1], delim)) do
    col[trim(h):lower():gsub("[%s_]", "")] = i
  end
  if not (col.player and (col.itemid or col.item)) then
    return nil, "header needs at least Player and Item (or ItemID) columns"
  end
  local out = {}
  for li = 2, #lines do
    local f = splitLine(lines[li], delim)
    local function get(k) return col[k] and trim(f[col[k]] or "") or "" end
    local player = get("player")
    local itemId = tonumber(get("itemid"))
    local item = get("item")
    if player ~= "" and (itemId or item ~= "") then
      local date = get("date")
      local y, mo, d, h, mi, sec = date:match("(%d+)-(%d+)-(%d+)%s+(%d+):(%d+):?(%d*)")
      local t = 0
      if y then
        local ok, v = pcall(time, { year = tonumber(y), month = tonumber(mo), day = tonumber(d),
          hour = tonumber(h), min = tonumber(mi), sec = tonumber(sec) or 0 })
        if ok and v then t = v end
      end
      if item == "" and itemId and D.items[itemId] then item = D.items[itemId].n end
      if item == "" then item = "item " .. tostring(itemId) end
      local link = itemId and (realLink(itemId) or string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", itemId, item)) or nil
      out[#out + 1] = {
        t = t, date = date, player = player, class = get("class"), spec = get("spec"),
        itemId = itemId, item = item, link = link, boss = get("boss"), raid = get("raid"),
        resp = get("response"), counts = get("countsasgood"):lower() ~= "no",
        tier = get("tier"):lower() == "yes", by = get("awardedby"),
      }
    end
  end
  if #out == 0 then return nil, "no awards found" end
  return out
end

function BL:ImportHistory(text)
  local recs, err = self:ParseHistoryText(text)
  if not recs then print_("History import failed: " .. err) return false end
  local have = {}
  local function key(r) return tostring(r.date) .. "|" .. norm(r.player) .. "|" .. tostring(r.itemId or r.item) end
  for _, r in ipairs(self.db.history) do have[key(r)] = true end
  local added, skipped = 0, 0
  for _, r in ipairs(recs) do
    if have[key(r)] then skipped = skipped + 1
    else
      have[key(r)] = true
      self.db.history[#self.db.history + 1] = r
      added = added + 1
    end
  end
  table.sort(self.db.history, function(a, b) return (a.t or 0) < (b.t or 0) end)
  print_("Imported " .. added .. " awards" .. (skipped > 0 and (" (" .. skipped .. " already there, skipped)") or "") ..
    ".")
  if self.RefreshUI then self:RefreshUI() end
  return true
end

function BL:ImportRoster(text)
  local roster, err = self:ParseRosterText(text)
  if not roster then print_("Roster import failed: " .. err) return false end
  self.db.roster = roster
  self.db.rosterAsOf = time()
  self:BuildRoster()
  print_("Imported " .. #roster .. " players. Loot totals are counted from the loot history.")
  if self.RefreshUI then self:RefreshUI() end
  return true
end

------------------------------------------------------------------------
-- events + slash commands
------------------------------------------------------------------------
local frame = CreateFrame("Frame")
BL.frame = frame

local function reg(ev) pcall(frame.RegisterEvent, frame, ev) end
for _, ev in ipairs({
  "ADDON_LOADED", "LOOT_OPENED", "LOOT_CLOSED", "CHAT_MSG_LOOT", "ENCOUNTER_END",
  "CHAT_MSG_RAID", "CHAT_MSG_RAID_LEADER", "CHAT_MSG_RAID_WARNING",
  "CHAT_MSG_PARTY", "CHAT_MSG_PARTY_LEADER", "CHAT_MSG_WHISPER", "GROUP_ROSTER_UPDATE",
  "CHAT_MSG_INSTANCE_CHAT", "CHAT_MSG_INSTANCE_CHAT_LEADER", "GET_ITEM_INFO_RECEIVED",
  "TRADE_SHOW", "TRADE_CLOSED", "PLAYER_LOGOUT",
}) do reg(ev) end

frame:SetScript("OnEvent", function(_, event, a1, a2, a3, a4, a5)
  if event == "ADDON_LOADED" then
    if a1 == ADDON then
      BL:InitDB()
      if BL.InitUI then BL:InitUI() end
      BL:HookTradeFrame()
      BL:InstallLinkHooks()
      if C_Timer and C_Timer.After then C_Timer.After(3, function() BL:HookTradeFrame() end) end
      print_("loaded. /bl for the panel, /bl help for commands.")
    end
  elseif not BL.db then
    return
  elseif event == "PLAYER_LOGOUT" then
    BL:SaveQueue()
  elseif event == "LOOT_OPENED" then
    BL.lootOpen = true
    BL:ScanLoot()
  elseif event == "LOOT_CLOSED" then
    BL.lootOpen = false
  elseif event == "CHAT_MSG_LOOT" then
    BL:OnSelfLoot(a1)
  elseif event == "ENCOUNTER_END" then
    if a5 == 1 then BL.lastBoss, BL.lastBossT = a2, time() end
  elseif event == "TRADE_SHOW" then
    BL:HookTradeFrame()
    BL:OnTradeShow()
  elseif event == "TRADE_CLOSED" then
    BL:OnTradeClosed()
  elseif event == "GET_ITEM_INFO_RECEIVED" then
    BL:UpgradeAll()
  elseif event == "GROUP_ROSTER_UPDATE" then
    if BL.RefreshUI then BL:RefreshUI() end
  else
    BL:OnEcho(a1)
    BL:OnChat(a1, a2)
  end
end)

local function linksIn(text) return extractLinks(text) end

function BL:AddByQuery(q)
  q = trim(q):gsub("^%[", ""):gsub("%]$", "")
  q = trim(q)
  if q == "" then return nil end
  local id = tonumber(q:match("^(%d+)$"))
  local name
  if not id then
    local lq, exact, partial, pn = q:lower(), nil, nil, 0
    for iid, it in pairs(D.items) do
      local ln = it.n:lower()
      if ln == lq then exact = iid break end
      if ln:find(lq, 1, true) then partial, pn = iid, pn + 1 end
    end
    id = exact or (pn == 1 and partial or nil)
    if not id then
      if pn > 1 then return nil, "more than one item matches '" .. q .. "', type more of the name or use the item ID" end
      return nil, "no item called '" .. q .. "' in the sim data. Shift-click the real item into the box instead"
    end
  end
  name = D.items[id] and D.items[id].n or ("item " .. id)
  local real = realLink(id)
  if real then return self:AddEntry(real, nil, "manual") end
  local link = string.format("|cffa335ee|Hitem:%d::::::::60:::::|h[%s]|h|r", id, name)
  local e = self:AddEntry(link, nil, "test") -- placeholder until the client has loaded the item
  return e, "the game is still loading that item; it will turn into a real link in a moment (click Announce after that)"
end

function BL:TestItems()
  local ids = {}
  for id in pairs(D.items) do ids[#ids + 1] = id end
  table.sort(ids)
  local colors = { [4] = "ffa335ee", [3] = "ff0070dd" }
  for _ = 1, 4 do
    local id = ids[math.random(#ids)]
    local it = D.items[id]
    local real = realLink(id)
    local link = real or string.format("|c%s|Hitem:%d::::::::60:::::|h[%s]|h|r", colors[4], id, it.n)
    self:AddEntry(link, nil, real and "manual" or "test")
  end
  if self.ShowPanel then self:ShowPanel() end
  if self.RefreshUI then self:RefreshUI() end
end

local HELP = {
  "/bl - show / hide the loot panel",
  "/bl opt (or /bl options, /bl o) - open the options window with buttons for most of these commands",
  "/bl add <item> - queue an item by hand: shift-click an item after typing '/bl add ', or use its item ID or name",
  "/bl autoloot on|off|to <name> - as master looter, auto-loot drops (to you, or to <name>);  /bl blacklist add|remove|list <item> (or just /bl blacklist for the window)",
  "/bl de - mark the item in the open candidate window for disenchant;  /bl de set Name - who disenchants",
  "/bl trade - with a trade window open, fill it now and say what the addon sees",
  "/bl h (or /bl items) - Loot History: items cleared from the panel, to put back or delete",
  "/bl rl (or /bl reload) - same as /reload",
  "/bl autotrade on|off - fill the trade window with an award winner's item when you trade them (never presses Accept)",
  "/bl export - loot history as CSV (copy with Ctrl+C)",
  "/bl import history|roster - paste a history or roster CSV (the same format the exports make)",
  "/bl roster - paste the roster sheet (CSV or straight cell copy) to refresh names/specs/counts",
  "/bl rosterexport - roster with each player's total BiS/MS loot received",
  "/bl history [n] - print the last n awards (default 10)",
  "/bl undo - remove the most recent award record",
  "/bl test - add four random raid items so you can try the panel solo",
  "/bl clear - empty the panel",
  "/bl minimap - show / hide the minimap button (/bl minimap reset puts it back on the rim)",
  "/bl say - send a plain test line to your group to check that chat posting works",
  "/bl debug - print addon state (use this if something seems to do nothing)",
  "/bl quality rare|epic - minimum quality to queue",
  "/bl rw on|off - use raid warning when you can (otherwise raid chat)",
}

SLASH_BONKLOOT1 = "/bl"
SLASH_BONKLOOT2 = "/bonkloot"
SlashCmdList["BONKLOOT"] = function(input)
  if not BL.db then return end
  input = trim(input)
  local cmd, rest = input:match("^(%S*)%s*(.-)$")
  cmd = cmd:lower()
  if cmd == "" or cmd == "show" or cmd == "toggle" then
    if BL.TogglePanel then BL:TogglePanel() end
  elseif cmd == "opt" or cmd == "options" or cmd == "o" or cmd == "config" or cmd == "settings" then
    if BL.ToggleOptions then BL:ToggleOptions() end
  elseif cmd == "help" then
    for _, l in ipairs(HELP) do print_(l) end
  elseif cmd == "add" then
    local n = 0
    for _, link in ipairs(linksIn(rest)) do if BL:AddEntry(link, nil, "manual") then n = n + 1 end end
    if n == 0 then
      local e, note = BL:AddByQuery(rest)
      if e then
        n = 1
        if note then print_(note) end
      else
        print_(note or "type /bl add and then shift-click an item, or give an item ID or name, e.g. /bl add Eskhandar's Pelt")
      end
    end
    if BL.ShowPanel then BL:ShowPanel() end
    if BL.RefreshUI then BL:RefreshUI() end
  elseif cmd == "export" then
    if BL.ShowExport then BL:ShowExport("history") end
  elseif cmd == "rosterexport" then
    if BL.ShowExport then BL:ShowExport("roster") end
  elseif cmd == "roster" then
    if BL.ShowImport then BL:ShowImport("roster") end
  elseif cmd == "import" or cmd == "importhistory" then
    local which = (cmd == "importhistory") and "history" or rest:lower()
    if BL.ShowImport then BL:ShowImport(which == "history" and "history" or "roster") end
  elseif cmd == "history" then
    local n = tonumber(rest) or 10
    local h = BL.db.history
    for i = max(1, #h - n + 1), #h do
      print_(string.format("%s  %s -> %s%s", h[i].date or "", h[i].item or "?", h[i].player or "?", h[i].resp ~= "" and (" [" .. h[i].resp .. "]") or ""))
    end
    if #h == 0 then print_("No awards recorded yet.") end
  elseif cmd == "undo" then
    BL:UndoLast()
  elseif cmd == "test" then
    BL:TestItems()
  elseif cmd == "minimap" then
    if rest:lower() == "reset" then
      if BL.ResetMinimap then BL:ResetMinimap() end
    elseif BL.ToggleMinimap then BL:ToggleMinimap() end
  elseif cmd == "autotrade" then
    BL.db.autoTrade = rest:lower() ~= "off"
    print_("auto-fill trade window: " .. (BL.db.autoTrade and "on (never presses Accept)" or "off"))
  elseif cmd == "reload" or cmd == "rl" then
    if ReloadUI then ReloadUI() end
  elseif cmd == "say" then
    local ch = BL:Channel()
    if not ch then BL.print("join a party or raid first, then /bl say sends a test line") return end
    BL.print("sending a plain test line to " .. ch .. " ...")
    BL:SendTest(ch)
  elseif cmd == "sendreset" then
    BL.db.sendStage = 1
    BL.print("send method reset; it will try the normal way first again")
  elseif cmd == "debug" then
    print_("version " .. BL.version .. ", queue " .. #BL.queue .. ", roster " .. #BL.roster .. ", history " .. #BL.db.history)
    print_("in group: " .. tostring(IsInGroup and IsInGroup() or false) .. ", in raid: " .. tostring(IsInRaid and IsInRaid() or false) .. ", channel: " .. tostring(BL:Channel()))
    print_("auto-fill trade: " .. (BL.db.autoTrade and "on" or "off") .. ", trade API: " .. tostring(ClickTradeButton ~= nil and GetTradePlayerItemInfo ~= nil))
    print_("send method in use: step " .. tostring(BL.db.sendStage or 1) .. " (/bl sendreset to clear)")
    print_("master looter check: " .. tostring(BL:IsMasterLooter()) .. ", min quality: " .. BL.db.minQuality)
    local n1, r1 = UnitName("player")
    print_("UnitName(player) = " .. tostring(n1) .. " | realm/second value = " .. tostring(r1))
    if UnitFullName then print_("UnitFullName(player) = " .. tostring((UnitFullName("player"))) .. " | " .. tostring(select(2, UnitFullName("player")))) end
    if GetUnitName then print_("GetUnitName(player, true) = " .. tostring(GetUnitName("player", true))) end
    local mine = BL:FindPlayer(BL.unitFull("player") or "")
    print_("matched on roster as: " .. tostring(mine and mine.name or "nobody"))
    print_("group members: " .. tostring(GetNumGroupMembers and GetNumGroupMembers() or "?"))
    print_("shift-click hooks: " .. (#BL.hookedLinkFns > 0 and table.concat(BL.hookedLinkFns, ", ") or "none"))
    print_("panel exists: " .. tostring(_G.BonkLootPanel ~= nil) .. ", shown: " .. tostring(_G.BonkLootPanel and _G.BonkLootPanel:IsShown()))
  elseif cmd == "clear" then
    BL:ClearAll()
  elseif cmd == "autoloot" then
    local sub, who = rest:match("^(%S*)%s*(.-)%s*$")
    if sub:lower() == "to" then
      if who ~= "" and BL:SameName(who, BL:MyName()) then who = "" end
      BL.db.autoLootTarget = who
      print_(who ~= "" and ("auto-loot now gives items to " .. who .. ".") or "auto-loot gives items to you.")
    else
      BL.db.autoLoot = rest:lower() == "on"
      print_("auto-loot as master looter: " .. (BL.db.autoLoot and "on" or "off"))
    end
    if BL.RefreshOptions then BL:RefreshOptions() end
  elseif cmd == "blacklist" or cmd == "ban" then
    local sub, arg = rest:match("^(%S*)%s*(.-)%s*$")
    sub = sub:lower()
    if sub == "add" then
      local id, name = BL:BlacklistAdd(arg)
      print_(id and ("blacklisted " .. name .. " (" .. id .. "): auto-loot will leave it alone.") or name)
    elseif sub == "remove" or sub == "del" then
      local link = extractLinks(arg)[1]
      local id = tonumber(arg:match("^(%d+)$")) or (link and itemIdOf(link))
      if not id then
        local lq = arg:lower()
        for _, o in ipairs(BL:BlacklistList()) do if o.name:lower() == lq then id = o.id end end
      end
      print_(BL:BlacklistRemove(id) and "removed from the blacklist." or "that item is not on the blacklist.")
    elseif sub == "list" then
      local l = BL:BlacklistList()
      if #l == 0 then print_("blacklist is empty.") end
      for _, o in ipairs(l) do print_(o.name .. " (" .. o.id .. ")") end
    else
      if BL.ToggleBlacklist then BL:ToggleBlacklist() end
    end
  elseif cmd == "de" then
    local sub, who = rest:match("^(%S*)%s*(.-)%s*$")
    if sub:lower() == "set" then
      BL.db.deName = who
      if who ~= "" and BL:SameName(who, BL:MyName()) then who = "" BL.db.deName = "" end
      print_(who ~= "" and ("disenchanter set to " .. who .. ". Items marked for disenchant are awarded to them.") or "disenchanter is you: marked items stay with you.")
      if BL.RefreshOptions then BL:RefreshOptions() end
    else
      local e = BL.award_entry and BL:award_entry()
      if e and not e.winner then BL:MarkDisenchant(e)
      else print_("open an item's candidate window first, then /bl de. (/bl de set Name picks the disenchanter.)") end
    end
  elseif cmd == "trade" then
    BL:OnTradeShow(true)
  elseif cmd == "cleared" or cmd == "hist" or cmd == "items" or cmd == "h" then
    if BL.ToggleCleared then BL:ToggleCleared() end
  elseif cmd == "quality" then
    local q = rest:lower()
    local n
    for _, o in ipairs(BL.QUALITIES) do
      if q == o.name:lower() or q == tostring(o.q) then n = o.q end
    end
    n = n or ((q == "gray" or q == "grey") and 0) or (q == "white" and 1) or (q == "green" and 2)
      or (q == "blue" and 3) or (q == "purple" and 4) or (q == "orange" and 5) or nil
    if not n then
      print_("minimum quality is " .. BL:QualityName(BL.db.minQuality) .. ". Use /bl quality poor|common|uncommon|rare|epic|legendary")
    else
      BL:SetMinQuality(n)
      print_("minimum quality: " .. BL:QualityName(BL.db.minQuality))
    end
  elseif cmd == "rw" then
    BL.db.useRaidWarning = rest:lower() ~= "off"
    print_("raid warning: " .. (BL.db.useRaidWarning and "on" or "off"))
  else
    for _, l in ipairs(HELP) do print_(l) end
  end
end
