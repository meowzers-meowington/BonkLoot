-- BonkLoot UI: side panel, award window, export / import windows.
local ADDON, BL = ...
local D = BL.Data

local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
-- reply colours follow the item rarities: BiS orange (legendary), MS purple (epic), Situational blue (rare),
-- OS green (uncommon), everything else grey (poor)
local function respColor(r)
  r = tostring(r or ""):upper()
  if r == "BIS" then return "|cffff8000"
  elseif r == "MS" then return "|cffa335ee"
  elseif r == "S" then return "|cff0070dd"
  elseif r == "OS" then return "|cff1eff00" end
  return "|cff9d9d9d"
end
local function respText(r)
  if not r or r == "" then return "" end
  return respColor(r) .. r .. "|r"
end

-- who to show for a history record: a disenchant says "Disenchanted", never the disenchanter's name
local DE_TEXT = "|cffc080ffDisenchanted|r"
local function whoText(rec, name)
  if rec and rec.resp == "DE" then return DE_TEXT end
  return BL:ClassHex(rec and rec.class) .. tostring(name or (rec and rec.player) or "?") .. "|r"
end

local ROW_H, PANEL_W = 38, 390
local QMARK = "Interface\\Icons\\INV_Misc_QuestionMark"

local function makeFrame(name, w, h)
  local f = CreateFrame("Frame", name, UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  f:SetSize(w, h)
  if f.SetBackdrop then
    f:SetBackdrop(BACKDROP)
    f:SetBackdropColor(0.05, 0.05, 0.08, 0.92)
    f:SetBackdropBorderColor(0.7, 0.7, 0.7, 1)
  end
  f:SetClampedToScreen(true)
  f:SetMovable(true)
  f:EnableMouse(true)
  f:RegisterForDrag("LeftButton")
  f:SetScript("OnDragStart", f.StartMoving)
  return f
end

local function button(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(text)
  return b
end

-- A tab like the game's own options tabs: the active one is a little taller and brighter with white text,
-- the others sit lower, darker, in gold. anchor = { point, relativeTo, relativePoint, x, y }.
local TAB_BACKDROP = {
  bgFile = "Interface\\Buttons\\WHITE8X8",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = false, edgeSize = 10,
  insets = { left = 2, right = 2, top = 2, bottom = 2 },
}
local function makeTab(parent, text, w, anchor, raise)
  local t = CreateFrame("Button", nil, parent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  t:SetSize(w, 22)
  if t.SetBackdrop then t:SetBackdrop(TAB_BACKDROP) end
  t.label = t:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  t.label:SetPoint("CENTER", 0, 0)
  t.label:SetText(text)
  t:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  function t:SetLabel(x) self.label:SetText(x) end
  function t:SetActive(on)
    self.active = on and true or false
    local a = anchor
    self:ClearAllPoints()
    self:SetPoint(a[1], a[2], a[3], a[4], a[5] + ((on and raise) and 3 or 0))
    self:SetHeight((on and raise) and 26 or 22)
    if self.SetBackdropColor then
      if on then
        self:SetBackdropColor(0.2, 0.17, 0.1, 1)
        self:SetBackdropBorderColor(0.95, 0.85, 0.55, 1)
      else
        self:SetBackdropColor(0.04, 0.04, 0.05, 1)
        self:SetBackdropBorderColor(0.4, 0.4, 0.4, 1)
      end
    end
    self.label:SetFontObject(on and GameFontHighlight or GameFontNormal)
  end
  t:SetActive(false)
  return t
end

local function classColor(cf)
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[cf or ""]
  if c then return c.r, c.g, c.b end
  return 0.9, 0.9, 0.9
end
local function hex(r, g, b)
  local function c(v) return math.floor(math.min(1, math.max(0, v)) * 255 + 0.5) end
  return string.format("|cff%02x%02x%02x", c(r), c(g), c(b))
end

local function iconFor(entry)
  if entry.icon then return entry.icon end
  local tex
  if C_Item and C_Item.GetItemIconByID then tex = C_Item.GetItemIconByID(entry.id) end
  if not tex and GetItemIcon then tex = GetItemIcon(entry.id) end
  return tex or QMARK
end

------------------------------------------------------------------------
-- side panel
------------------------------------------------------------------------
local panel, rows = nil, {}

local function rowText(entry)
  if entry.de then
    local who = (BL.db.deName or "") ~= "" and (" -> " .. entry.winner) or ""
    return "|cffc080ffDisenchant|r" .. who .. ((entry.delivered or (BL.db.deName or "") == "") and "" or "  |cffffd100(trade it)|r")
  end
  if entry.winner then
    local tail = entry.delivered and "" or (entry.holder and ("  |cffffd100(" .. entry.holder .. " trades it)|r") or "  |cffffd100(trade it)|r")
    return hex(0.4, 1, 0.4) .. "-> " .. entry.winner .. "|r" .. tail
  end
  local names, n = {}, 0
  for _, c in ipairs(BL:Candidates(entry)) do
    if c.kind == "bis" then
      n = n + 1
      if #names < 2 then names[#names + 1] = c.name end
    end
  end
  local replies = 0
  for _ in pairs(entry.resp) do replies = replies + 1 end
  local s
  if n > 0 then s = "BiS: " .. table.concat(names, ", ") .. (n > 2 and (" +" .. (n - 2)) or "")
  elseif D.items[entry.id] then s = "no BiS fit on roster"
  else s = "no sim data" end
  if entry.announced then s = "|cffa0a0ff[" .. replies .. "]|r " .. s end
  if entry.holder then s = "|cffffd100held by " .. entry.holder .. "|r  " .. s end
  return s
end

local function makeRow(i)
  local r = CreateFrame("Button", nil, panel)
  r:SetSize(PANEL_W - 16, ROW_H)
  r:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -(60 + (i - 1) * ROW_H)) -- RefreshPanel repositions it
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r.icon = r:CreateTexture(nil, "ARTWORK")
  r.icon:SetSize(30, 30)
  r.icon:SetPoint("LEFT", 2, 0) -- vertically centred in the row
  -- two single-line texts, stacked, stopping well short of the buttons so nothing runs underneath them
  r.l1 = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.l1:SetPoint("TOPLEFT", r, "TOPLEFT", 38, -4)
  r.l1:SetPoint("TOPRIGHT", r, "TOPRIGHT", -128, -4)
  r.l1:SetHeight(14)
  r.l1:SetJustifyH("LEFT")
  if r.l1.SetWordWrap then r.l1:SetWordWrap(false) end
  r.l2 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.l2:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 38, 4)
  r.l2:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -128, 4)
  r.l2:SetHeight(14)
  r.l2:SetJustifyH("LEFT")
  if r.l2.SetWordWrap then r.l2:SetWordWrap(false) end
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.12)
  r.award = button(r, "Award", 48, 20)
  r.award:SetPoint("RIGHT", r, "RIGHT", -1, 0)
  r.award:SetScript("OnClick", function() BL:Try(function() if r.entry then BL:OpenAward(r.entry) end end) end)
  r.change = button(r, "Change", 60, 20)
  r.change:SetPoint("RIGHT", r, "RIGHT", -1, 0)
  r.change:SetScript("OnClick", function() BL:Try(function() if r.entry then BL:OpenAward(r.entry) end end) end)
  r.say = button(r, "Announce", 62, 20)
  r.say:SetPoint("RIGHT", r.award, "LEFT", -3, 0)
  r.say:SetScript("OnClick", function()
    BL:Try(function()
      if r.entry then BL:Announce(r.entry); BL:OpenAward(r.entry) end
    end)
  end)

  r:SetScript("OnClick", function(self, btn)
    BL:Try(function()
      local e = self.entry
      if not e then return end
      if btn == "RightButton" then
        BL:Remove(e)
      elseif IsShiftKeyDown() and ChatEdit_InsertLink then
        ChatEdit_InsertLink(e.link)
      elseif e.winner then
        BL:OpenAward(e) -- awarded: show who replied what, and let the award be changed
      else
        BL:Announce(e)
        BL:OpenAward(e)
      end
    end)
  end)
  r:SetScript("OnEnter", function(self)
    local e = self.entry
    if not e then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetHyperlink(e.link)
    GameTooltip:AddLine(" ")
    BL:AddSimLines(GameTooltip, e.id)
    GameTooltip:AddLine(" ")
    local got = BL:ReceivedList(e.id)
    if #got > 0 then
      GameTooltip:AddLine("Already received (" .. #got .. "):", 1, 0.82, 0)
      for i, r in ipairs(got) do
        if i > 8 then GameTooltip:AddLine("   +" .. (#got - 8) .. " more in Loot History", 0.6, 0.6, 0.6) break end
        local resp = (r.resp and r.resp ~= "" and r.resp ~= "DE") and (respText(r.resp) .. "  ") or ""
        GameTooltip:AddLine("   " .. whoText(r) .. "  " ..
          resp .. "|cff999999" .. tostring(r.date or ""):sub(1, 10) .. "|r")
      end
    end
    if e.boss and e.boss ~= "" then GameTooltip:AddLine("From: " .. e.boss .. ((e.raid and e.raid ~= "") and (" (" .. e.raid .. ")") or ""), 0.8, 0.8, 0.8, true) end
    GameTooltip:AddLine(e.winner and "Click: show replies / change or undo the award" or "Click: announce + open candidates", 0.5, 1, 0.5)
    GameTooltip:AddLine("Shift-click: link to chat   Right-click: remove", 0.5, 1, 0.5)
    GameTooltip:Show()
  end)
  r:SetScript("OnLeave", function() GameTooltip:Hide() end)
  return r
end

local HEAD_H = 20
local headers = {}
local function makeHeader()
  local h = CreateFrame("Frame", nil, panel)
  h:SetSize(PANEL_W - 16, HEAD_H)
  h.text = h:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  h.text:SetPoint("LEFT", 4, -2)
  h.line = h:CreateTexture(nil, "ARTWORK")
  h.line:SetColorTexture(1, 0.82, 0, 0.35)
  h.line:SetHeight(1)
  h.line:SetPoint("BOTTOMLEFT", h, "BOTTOMLEFT", 2, 1)
  h.line:SetPoint("BOTTOMRIGHT", h, "BOTTOMRIGHT", -2, 1)
  return h
end

function BL:RefreshPanel()
  if not panel then return end
  local q = self.queue
  local display = self:GroupedQueue()
  local y, ri, hi = 60, 0, 0
  for _, d in ipairs(display) do
    if d.header then
      hi = hi + 1
      if not headers[hi] then headers[hi] = makeHeader() end
      local h = headers[hi]
      h.text:SetText(d.header .. "  |cff999999(" .. d.count .. ")|r")
      h:ClearAllPoints()
      h:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -y)
      h:Show()
      y = y + HEAD_H
    else
      ri = ri + 1
      if not rows[ri] then rows[ri] = makeRow(ri) end
      local r, e = rows[ri], d.entry
      r:ClearAllPoints()
      r:SetPoint("TOPLEFT", panel, "TOPLEFT", 8, -y)
      y = y + ROW_H
      r.entry = e
      r.icon:SetTexture(iconFor(e))
      r.l1:SetText(e.link)
      r.l2:SetText(rowText(e))
      r.award:SetShown(not e.winner)
      r.say:SetShown(not e.winner)
      r.change:SetShown(e.winner ~= nil)
      local right = e.winner and -68 or -128
      r.l1:SetPoint("TOPRIGHT", r, "TOPRIGHT", right, -4)
      r.l2:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", right, 4)
      r.icon:SetAlpha(e.winner and 0.55 or 1)
      r:Show()
    end
  end
  for i = ri + 1, #rows do rows[i].entry = nil; rows[i]:Hide() end
  for i = hi + 1, #headers do headers[i]:Hide() end
  panel.empty:SetShown(#q == 0)
  panel:SetHeight(12 + math.max(60 + ROW_H, y))
end

function BL:ShowPanel() if panel then panel:Show(); self:RefreshPanel() end end
function BL:TogglePanel()
  if not panel then return end
  if panel:IsShown() then panel:Hide() else self:ShowPanel() end
end

local function buildPanel()
  panel = makeFrame("BonkLootPanel", PANEL_W, 110)
  local pos = BL.db.panelPos
  if pos then panel:SetPoint(pos[1], UIParent, pos[2], pos[3], pos[4]) else panel:SetPoint("RIGHT", UIParent, "RIGHT", -20, 0) end
  panel:SetScript("OnDragStop", function(self)
    self:StopMovingOrSizing()
    local p, _, rp, x, y = self:GetPoint()
    BL.db.panelPos = { p, rp, x, y }
  end)
  local title = panel:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText("BonkLoot")
  local close = CreateFrame("Button", nil, panel, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  -- cogwheel: same red frame as the X, right next to it
  local cog = CreateFrame("Button", "BonkLootCog", panel)
  cog:SetSize(32, 32)
  cog:SetPoint("RIGHT", close, "LEFT", 6, 0)
  cog:SetNormalTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Up")
  cog:SetPushedTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Down")
  cog:SetHighlightTexture("Interface\\Buttons\\UI-Panel-MinimizeButton-Highlight", "ADD")
  local cogTex = cog:CreateTexture(nil, "OVERLAY")
  cogTex:SetSize(14, 14)
  cogTex:SetPoint("CENTER", cog, "CENTER", -1, 1)
  cogTex:SetTexture("Interface\\Icons\\Trade_Engineering")
  cogTex:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  cog:SetScript("OnClick", function() BL:Try(function() BL:ToggleOptions() end) end)
  cog:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("BonkLoot options", 1, 1, 1)
    GameTooltip:AddLine("Also: /bl opt", 0.7, 0.7, 0.7)
    GameTooltip:Show()
  end)
  cog:SetScript("OnLeave", function() GameTooltip:Hide() end)
  BL.cog = cog
  local bHist = button(panel, "Loot History", 100, 20)
  bHist:SetPoint("TOPLEFT", 10, -30)
  bHist:SetScript("OnClick", function() BL:Try(function() BL:ToggleCleared() end) end)
  bHist:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText("Loot History", 1, 1, 1)
    GameTooltip:AddLine("Items you removed from this list. Put any back with its replies and award.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  bHist:SetScript("OnLeave", function() GameTooltip:Hide() end)
  panel.empty = panel:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  panel.empty:SetPoint("TOP", 0, -70)
  panel.empty:SetText("Loot a corpse as master looter\nand the drops show up here.")
  panel:Hide()
end

------------------------------------------------------------------------
-- cleared items window: everything removed from the panel, with a Restore button
------------------------------------------------------------------------
local cleared, crows, cOffset = nil, {}, 0
local ctab = "awards" -- "awards" = every award you made; "cleared" = items removed from the panel
local C_ROWS, C_ROW_H = 10, 38
local C_W = 420

-- Current History: awards not saved to All History yet (newest first), then items removed from the panel
local function clearedList()
  local out = {}
  if not BL.db then return out end
  local src = BL.db.cleared or {}
  local tied = {}
  for _, e in ipairs(src) do if e.rec then tied[e.rec] = true end end
  for _, rec in ipairs(BL:PendingAwards()) do
    if not tied[rec] then out[#out + 1] = { rec = rec } end
  end
  for i = #src, 1, -1 do out[#out + 1] = { entry = src[i] } end
  return out
end

-- history as session headers (newest first) with their awards under them when the session is open
local function awardList()
  local out = {}
  if not BL.db then return out end
  for i, sess in ipairs(BL:Sessions()) do
    local open = BL:SessionOpen(sess, i == 1)
    out[#out + 1] = { session = sess, open = open, newest = (i == 1) }
    if open then
      for _, rec in ipairs(sess.recs) do out[#out + 1] = { rec = rec } end
    end
  end
  return out
end

local function sessionTitle(sess)
  local when
  if (sess.t or 0) > 0 and date then
    local ok, v = pcall(date, "%a %b %d, %Y  %I:%M %p", sess.t)
    when = ok and v or tostring(sess.date or "")
  else
    when = tostring(sess.date or "")
  end
  return when
end

local function replyCounts(e)
  local n = 0
  for _ in pairs(e.resp or {}) do n = n + 1 end
  return n
end

local function setTab(which)
  ctab = which
  cOffset = 0
  BL:RefreshCleared()
end

function BL:RefreshCleared()
  if not cleared then return end
  local awards, clist = awardList(), clearedList()
  local list = (ctab == "awards") and awards or clist
  local savedCount = 0
  for _, rec in ipairs(BL.db.history or {}) do if not rec.pending then savedCount = savedCount + 1 end end
  cleared.tabAwards:SetLabel("All History (" .. savedCount .. ")")
  cleared.export:SetShown(ctab == "awards")
  cleared.import:SetShown(ctab == "awards")
  cleared.save:SetShown(ctab ~= "awards")
  cleared.save:SetEnabled(#BL:PendingAwards() > 0)
  cleared.tabCleared:SetLabel("Current History (" .. #clist .. ")")
  cleared.tabAwards:SetActive(ctab == "awards")
  cleared.tabCleared:SetActive(ctab == "cleared")
  local maxOff = math.max(0, #list - C_ROWS)
  if cOffset > maxOff then cOffset = maxOff end
  for i = 1, C_ROWS do
    local r = crows[i]
    local it = list[i + cOffset]
    r.entry, r.rec, r.session = nil, nil, nil
    r.bg:Hide()
    if it and it.session then
      -- a session header: click to collapse / open
      local sess = it.session
      r.session, r.newest = sess, it.newest
      r.bg:Show()
      r.icon:SetSize(18, 18)
      r.icon:SetTexture(it.open and "Interface\\Buttons\\UI-MinusButton-Up" or "Interface\\Buttons\\UI-PlusButton-Up")
      r.l1:SetText("|cffffd100" .. sessionTitle(sess) .. "|r")
      local raids, seen = {}, {}
      for _, rec in ipairs(sess.recs) do
        if rec.raid and rec.raid ~= "" and not seen[rec.raid] then seen[rec.raid] = true raids[#raids + 1] = rec.raid end
      end
      r.l2:SetText("|cff999999" .. #sess.recs .. (#sess.recs == 1 and " item" or " items") ..
        (#raids > 0 and ("  -  " .. table.concat(raids, ", ")) or "") .. "|r")
      r.restore:Hide()
      r.del:Show()
      r:Show()
    elseif it and it.rec then
      r.rec = it.rec
      r.icon:SetSize(30, 30)
      r.icon:SetTexture(iconFor({ id = it.rec.itemId }))
      r.l1:SetText(it.rec.link or it.rec.item or "?")
      local who = whoText(it.rec)
      local bits = { who }
      if it.rec.resp and it.rec.resp ~= "" and it.rec.resp ~= "DE" then bits[#bits + 1] = respText(it.rec.resp) end
      bits[#bits + 1] = tostring(it.rec.date or ""):sub(12, 16)
      r.l2:SetText(table.concat(bits, "  |cff777777-|r  "))
      r.restore:Hide()
      r.del:Show()
      r:Show()
    elseif it and it.entry then
      local e = it.entry
      r.entry = e
      r.icon:SetSize(30, 30)
      r.icon:SetTexture(iconFor(e))
      r.l1:SetText(e.link)
      -- same look as the awards: who got it, their reply, when. Items nobody got say so.
      local bits = {}
      if e.winner then
        local rec = e.rec
        bits[#bits + 1] = e.de and DE_TEXT or whoText(rec, e.winner)
        if rec and rec.resp and rec.resp ~= "" and rec.resp ~= "DE" and not e.de then bits[#bits + 1] = respText(rec.resp) end
        if rec and rec.date then bits[#bits + 1] = tostring(rec.date):sub(12, 16) end
      else
        local n = replyCounts(e)
        bits[#bits + 1] = "|cff999999not awarded|r"
        if n > 0 then bits[#bits + 1] = "|cff999999" .. n .. (n == 1 and " reply" or " replies") .. "|r" end
      end
      r.l2:SetText(table.concat(bits, "  |cff777777-|r  "))
      r.restore:Show()
      r.del:Show()
      r:Show()
    else
      r:Hide()
    end
  end
  cleared.empty:SetText(ctab == "awards" and "No saved history yet.\nOpen Current History and press Save to All History\nto keep tonight's awards here." or "Nothing here yet.\nItems you award or remove from the panel land here.")
  cleared.empty:SetShown(#list == 0)
  cleared.count:SetText(#list > C_ROWS and ((cOffset + 1) .. "-" .. math.min(#list, cOffset + C_ROWS) .. " of " .. #list .. " (scroll)") or "")
end

local function buildCleared()
  cleared = makeFrame("BonkLootCleared", C_W, 104 + C_ROWS * C_ROW_H)
  cleared:SetPoint("CENTER", UIParent, "CENTER", -120, 0)
  cleared:SetFrameStrata("DIALOG")
  cleared:SetScript("OnDragStop", function(self) self:StopMovingOrSizing() end)
  local title = cleared:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  title:SetPoint("TOPLEFT", 12, -10)
  title:SetText("Loot History")
  local close = CreateFrame("Button", nil, cleared, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  cleared.tabAwards = makeTab(cleared, "All History", 120, { "TOPLEFT", cleared, "TOPLEFT", 12, -30 }, true)
  cleared.tabAwards:SetScript("OnClick", function() setTab("awards") end)
  cleared.tabCleared = makeTab(cleared, "Current History", 140, { "TOPLEFT", cleared, "TOPLEFT", 136, -30 }, true)
  cleared.tabCleared:SetScript("OnClick", function() setTab("cleared") end)
  cleared.count = cleared:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  cleared.count:SetPoint("TOPRIGHT", -12, -36)
  cleared.empty = cleared:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  cleared.empty:SetPoint("TOP", 0, -110)
  cleared:EnableMouseWheel(true)
  cleared:SetScript("OnMouseWheel", function(_, delta)
    cOffset = math.max(0, cOffset - delta)
    BL:RefreshCleared()
  end)
  cleared.save = button(cleared, "Save to All History", 180, 22)
  cleared.save:SetPoint("BOTTOMLEFT", 12, 10)
  cleared.save:SetScript("OnClick", function()
    local n = #BL:PendingAwards()
    if n > 0 then StaticPopup_Show("BONKLOOT_SAVECURRENT", n) end
  end)
  cleared.save:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Save to All History", 1, 1, 1)
    GameTooltip:AddLine("Moves the awards listed here into All History as a new section.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  cleared.save:SetScript("OnLeave", function() GameTooltip:Hide() end)
  cleared.export = button(cleared, "Export", 96, 22)
  cleared.export:SetPoint("BOTTOMLEFT", 12, 10)
  cleared.export:SetScript("OnClick", function() BL:ShowExport("history") end)
  cleared.export:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Export history", 1, 1, 1)
    GameTooltip:AddLine("All awards as CSV, to copy out and keep or move to another computer.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  cleared.export:SetScript("OnLeave", function() GameTooltip:Hide() end)
  cleared.import = button(cleared, "Import", 96, 22)
  cleared.import:SetPoint("LEFT", cleared.export, "RIGHT", 6, 0)
  cleared.import:SetScript("OnClick", function() BL:ShowImport("history") end)
  cleared.import:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Import history", 1, 1, 1)
    GameTooltip:AddLine("Paste awards from an export. Ones already in the history are skipped.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  cleared.import:SetScript("OnLeave", function() GameTooltip:Hide() end)
  for i = 1, C_ROWS do
    local r = CreateFrame("Button", nil, cleared)
    r:SetSize(C_W - 20, C_ROW_H)
    r:SetPoint("TOPLEFT", 10, -60 - (i - 1) * C_ROW_H)
    r.bg = r:CreateTexture(nil, "BACKGROUND")
    r.bg:SetAllPoints()
    r.bg:SetColorTexture(0.3, 0.24, 0.06, 0.35)
    r.bg:Hide()
    r.icon = r:CreateTexture(nil, "ARTWORK")
    r.icon:SetSize(30, 30)
    r.icon:SetPoint("LEFT", 6, 0)
    r.l1 = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.l1:SetPoint("TOPLEFT", r, "TOPLEFT", 44, -3)
    r.l1:SetPoint("TOPRIGHT", r, "TOPRIGHT", -140, -3)
    r.l1:SetHeight(16)
    r.l1:SetJustifyH("LEFT")
    if r.l1.SetWordWrap then r.l1:SetWordWrap(false) end
    r.l2 = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    r.l2:SetPoint("BOTTOMLEFT", r, "BOTTOMLEFT", 44, 3)
    r.l2:SetPoint("BOTTOMRIGHT", r, "BOTTOMRIGHT", -140, 3)
    r.l2:SetHeight(14)
    r.l2:SetJustifyH("LEFT")
    if r.l2.SetWordWrap then r.l2:SetWordWrap(false) end
    r.hl = r:CreateTexture(nil, "HIGHLIGHT")
    r.hl:SetAllPoints()
    r.hl:SetColorTexture(1, 1, 1, 0.12)
    r.restore = button(r, "Restore", 62, 20)
    r.restore:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.restore:SetScript("OnClick", function()
      BL:Try(function() if r.entry then BL:Restore(r.entry) end end)
    end)
    r.del = button(r, "Delete", 54, 20)
    r.del:SetPoint("RIGHT", r, "RIGHT", -2, 0)
    r.restore:ClearAllPoints()
    r.restore:SetPoint("RIGHT", r.del, "LEFT", -4, 0)
    r.del:SetScript("OnClick", function()
      BL:Try(function()
        if r.session then
          if IsShiftKeyDown() then
            BL:DeleteSession(r.session)
          else
            StaticPopup_Show("BONKLOOT_DELSESSION", #r.session.recs, sessionTitle(r.session), { session = r.session })
          end
        elseif r.rec then
          if IsShiftKeyDown() then
            BL:DeleteAward(r.rec) -- shift-click: no questions asked
          else
            StaticPopup_Show("BONKLOOT_DELAWARD", r.rec.link or r.rec.item, (r.rec.resp == "DE") and "Disenchanted" or tostring(r.rec.player or "?"), { rec = r.rec })
          end
        elseif r.entry then
          if IsShiftKeyDown() then
            BL:DeleteCleared(r.entry)
          else
            StaticPopup_Show("BONKLOOT_DELCLEARED", r.entry.link, nil, { entry = r.entry })
          end
        end
      end)
    end)
    r.del:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText("Delete from history", 1, 0.4, 0.4)
      GameTooltip:AddLine("Click: asks first.  Shift-click: deletes straight away. Only the record is removed; the item itself is not touched.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    r.del:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:SetScript("OnEnter", function(self)
      local link = (self.rec and self.rec.link) or (self.entry and self.entry.link)
      if not link then return end
      GameTooltip:SetOwner(self, "ANCHOR_LEFT")
      pcall(GameTooltip.SetHyperlink, GameTooltip, link)
      local iid = (self.rec and self.rec.itemId) or (self.entry and self.entry.id)
      if iid then GameTooltip:AddLine(" "); BL:AddSimLines(GameTooltip, iid) end
      if self.entry then GameTooltip:AddLine("Right-click: open replies / change or undo the award", 0.5, 1, 0.5) end
      GameTooltip:Show()
    end)
    r:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    r:SetScript("OnClick", function(self, button)
      if self.session then BL:ToggleSession(self.session, self.newest) return end
      -- right-click an item that is still in Current History: open its replies / award window again
      if button == "RightButton" then
        if self.entry then BL:OpenAward(self.entry) else BL.print("Nothing to reopen: that award is already saved.") end
        return
      end
      local link = (self.rec and self.rec.link) or (self.entry and self.entry.link)
      if IsShiftKeyDown() and ChatEdit_InsertLink and link then ChatEdit_InsertLink(link) end
    end)
    r:Hide()
    crows[i] = r
  end
  cleared:Hide()
end

function BL:ToggleCleared()
  if not cleared then return end
  if cleared:IsShown() then cleared:Hide() else cleared:Show(); self:RefreshCleared() end
end

------------------------------------------------------------------------
-- award window
------------------------------------------------------------------------
local award, arows = nil, {}
local AROW_H = 20
local COL = {
  name = { x = 4,   w = 136 },
  fit  = { x = 144, w = 118 },
  tonight = { x = 266, w = 44 },
  total = { x = 312, w = 36 },
  resp = { x = 352, w = 40 },
}
local AWARD_W = 440

local function makeARow(i)
  local r = CreateFrame("Button", nil, award.child)
  r:SetSize(AWARD_W - 44, AROW_H)
  r:SetPoint("TOPLEFT", 0, -(i - 1) * AROW_H)
  r.hl = r:CreateTexture(nil, "HIGHLIGHT")
  r.hl:SetAllPoints()
  r.hl:SetColorTexture(1, 1, 1, 0.15)
  r.head = r:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  r.head:SetPoint("LEFT", 2, 0)
  r.head:SetWidth(AWARD_W - 60)
  r.head:SetJustifyH("LEFT")
  if r.head.SetWordWrap then r.head:SetWordWrap(false) end
  r.name = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.name:SetPoint("LEFT", COL.name.x, 0)
  r.name:SetWidth(COL.name.w)
  if r.name.SetWordWrap then r.name:SetWordWrap(false) end
  r.name:SetJustifyH("LEFT")
  r.fit = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.fit:SetPoint("LEFT", COL.fit.x, 0)
  r.fit:SetWidth(COL.fit.w)
  if r.fit.SetWordWrap then r.fit:SetWordWrap(false) end
  r.fit:SetJustifyH("LEFT")
  r.tonight = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.tonight:SetPoint("LEFT", COL.tonight.x, 0)
  r.tonight:SetWidth(COL.tonight.w)
  r.tonight:SetJustifyH("CENTER")
  r.total = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  r.total:SetPoint("LEFT", COL.total.x, 0)
  r.total:SetWidth(COL.total.w)
  r.total:SetJustifyH("CENTER")
  r.resp = r:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  r.resp:SetPoint("LEFT", COL.resp.x, 0)
  r.resp:SetWidth(COL.resp.w)
  if r.resp.SetWordWrap then r.resp:SetWordWrap(false) end
  r.resp:SetJustifyH("LEFT")
  r:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  r:SetScript("OnClick", function(self, button)
    local e, c = award.entry, self.cand
    if not (e and c) then return end
    if button == "RightButton" then BL:ShowReplyMenu(self, e, c.name) return end
    if e.winner then
      if BL:Key(e.winner) == BL:Key(c.name) then BL.print(c.name .. " already has this item.") return end
      StaticPopup_Show("BONKLOOT_REASSIGN", c.name, e.winner, { entry = e, player = c.name })
      return
    end
    StaticPopup_Show("BONKLOOT_AWARD", e.link, c.name, { entry = e, player = c.name })
  end)
  return r
end

-- right-click a name in the award window: pick the reply to record for them (or clear it)
local replyMenu
function BL:ShowReplyMenu(anchor, entry, name)
  if not replyMenu then
    replyMenu = makeFrame("BonkLootReplyMenu", 150, 10)
    replyMenu:SetFrameStrata("FULLSCREEN_DIALOG")
    replyMenu:EnableMouse(true)
    replyMenu:Hide()
    replyMenu.title = replyMenu:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    replyMenu.title:SetPoint("TOPLEFT", 10, -8)
    replyMenu.title:SetWidth(130)
    replyMenu.title:SetJustifyH("LEFT")
    if replyMenu.title.SetWordWrap then replyMenu.title:SetWordWrap(false) end
    replyMenu.items = {}
    -- a click anywhere else closes it
    replyMenu.catcher = CreateFrame("Button", nil, UIParent)
    replyMenu.catcher:SetAllPoints(UIParent)
    replyMenu.catcher:SetFrameStrata("FULLSCREEN")
    replyMenu.catcher:RegisterForClicks("LeftButtonUp", "RightButtonUp")
    replyMenu.catcher:SetScript("OnClick", function() replyMenu:Hide() end)
    replyMenu.catcher:Hide()
    replyMenu:SetScript("OnShow", function() replyMenu.catcher:Show() end)
    replyMenu:SetScript("OnHide", function() replyMenu.catcher:Hide() end)
    local choices = {}
    for _, c in ipairs(BL.REPLY_CHOICES) do choices[#choices + 1] = c end
    choices[#choices + 1] = { key = "NONE", label = "No reply (clear)" }
    for i, c in ipairs(choices) do
      local b = CreateFrame("Button", nil, replyMenu)
      b:SetSize(138, 18)
      b:SetPoint("TOPLEFT", 6, -24 - (i - 1) * 18)
      b.hl = b:CreateTexture(nil, "HIGHLIGHT")
      b.hl:SetAllPoints()
      b.hl:SetColorTexture(1, 1, 1, 0.18)
      b.text = b:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      b.text:SetPoint("LEFT", 6, 0)
      b.text:SetText((c.key ~= "NONE" and respColor(c.key) or "|cff999999") .. c.label .. "|r")
      b.key = c.key
      b:SetScript("OnClick", function(self)
        if replyMenu.entry and replyMenu.name then BL:SetReply(replyMenu.entry, replyMenu.name, self.key) end
        replyMenu:Hide()
      end)
      replyMenu.items[i] = b
    end
    replyMenu:SetHeight(24 + #choices * 18 + 8)
  end
  replyMenu.entry, replyMenu.name = entry, name
  replyMenu.title:SetText("Reply for " .. tostring(name):gsub("%-.*$", ""))
  replyMenu:ClearAllPoints()
  local x, y = GetCursorPosition()
  x, y = tonumber(x) or 0, tonumber(y) or 0
  local sc = tonumber(UIParent:GetEffectiveScale()) or 1
  if sc <= 0 then sc = 1 end
  replyMenu:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", x / sc + 4, y / sc + 4)
  replyMenu:Show()
end

function BL:RefreshAward()
  if not (award and award:IsShown() and award.entry) then return end
  local e = award.entry
  award.icon:SetTexture(iconFor(e))
  award.link:SetText(e.link)
  local specs = self:BisSpecs(e, true)
  local it = D.items[e.id]
  local sub = ""
  if it then
    sub = (e.boss ~= "" and (e.boss .. "  ") or "") .. ((#specs > 0) and ("|cff99ccffSim BiS: |r" .. table.concat(specs, "|cff99ccff, |r")) or "|cff999999not BiS for any sim spec|r")
  else
    sub = "|cff999999No sim data for this item (not in the artifact).|r"
  end
  award.sub:SetText(sub)
  local groups = self:GroupedCandidates(e, award.showAll)
  local idx = 0
  local function nextRow()
    idx = idx + 1
    if not arows[idx] then arows[idx] = makeARow(idx) end
    return arows[idx]
  end
  for _, g in ipairs(groups) do
    local h = nextRow()
    h.cand = nil
    h.hl:SetShown(false)
    h.name:SetText(""); h.fit:SetText(""); h.tonight:SetText(""); h.total:SetText(""); h.resp:SetText("")
    h.head:SetText(respColor(g.key) .. g.label .. "|r |cff888888(" .. #g.rows .. ")|r")
    h:Show()
    for _, c in ipairs(g.rows) do
      local r = nextRow()
      r.cand = c
      r.hl:SetShown(true)
      r.head:SetText("")
      local cr, cg, cb = classColor(c.p.classFile)
      local holder = e.winner and BL:Key(e.winner) == BL:Key(c.name)
      r.name:SetText((holder and "|cff40ff40>|r " or "  ") .. hex(cr, cg, cb) .. c.name .. "|r")
      local fit
      if c.kind == "bis" then fit = string.format("|cff40ff40Yes|r |cff999999+%.1f dps|r", c.value or 0)
      elseif c.kind == "near" then fit = string.format("|cffffd100Close|r |cff999999%.1f dps|r", c.value or 0)
      elseif c.classFit and #c.classFit > 0 then fit = "|cff66b3ffMaybe:|r |cff999999" .. c.classFit[1] .. "|r"
      else fit = "|cff666666No|r" end
      r.fit:SetText(fit)
      r.tonight:SetText(tostring(c.tonight or 0))
      r.total:SetText(tostring(c.total or 0))
      r.resp:SetText(c.resp and (respColor(c.resp) .. c.resp .. "|r") or "")
      r:Show()
    end
  end
  for i = idx + 1, #arows do arows[i].cand = nil; arows[i]:Hide() end
  award.child:SetHeight(math.max(1, idx) * AROW_H)
  award.empty:SetShown(idx == 0)
  award.toggle:SetText(award.showAll and "Replies only" or "Show everyone")
  award.status:SetText(e.winner and (hex(0.4, 1, 0.4) .. "Awarded to " .. e.winner .. "|r") or "")
  award.undo:SetShown(e.winner ~= nil)
  award.de:SetShown(e.winner == nil)
  award.hint:SetText((e.winner and "Click a name to give it to them instead." or "Click a name to award it.") .. "\nRight-click a name to set their reply.")
end

local function buildAward()
  award = makeFrame("BonkLootAward", AWARD_W, 430)
  award:SetPoint("RIGHT", panel, "LEFT", -8, 0)
  award:SetFrameStrata("DIALOG")
  award:SetScript("OnDragStop", award.StopMovingOrSizing)
  award.icon = award:CreateTexture(nil, "ARTWORK")
  award.icon:SetSize(34, 34)
  award.icon:SetPoint("TOPLEFT", 12, -12)
  award.link = award:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  award.link:SetPoint("TOPLEFT", award.icon, "TOPRIGHT", 8, -2)
  award.link:SetPoint("RIGHT", award, "RIGHT", -30, 0)
  award.link:SetJustifyH("LEFT")
  award.sub = award:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  award.sub:SetPoint("TOPLEFT", award.icon, "BOTTOMLEFT", 0, -4)
  award.sub:SetPoint("RIGHT", award, "RIGHT", -12, 0)
  award.sub:SetJustifyH("LEFT")
  award.sub:SetHeight(30)
  local close = CreateFrame("Button", nil, award, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  -- column headers sit at exactly the same x offsets as the row columns (scroll area starts at x = 12)
  local function header(text, x, w, just)
    local h = award:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("TOPLEFT", award, "TOPLEFT", 12 + x, -90)
    h:SetWidth(w)
    h:SetJustifyH(just or "LEFT")
    h:SetText(text)
  end
  header("Player", COL.name.x, COL.name.w)
  header("BiS for spec?", COL.fit.x, COL.fit.w)
  header("Tonight", COL.tonight.x, COL.tonight.w, "CENTER")
  header("Total", COL.total.x, COL.total.w, "CENTER")
  header("Reply", COL.resp.x, COL.resp.w)
  local sf = CreateFrame("ScrollFrame", "BonkLootAwardScroll", award, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 12, -104)
  sf:SetPoint("BOTTOMRIGHT", -32, 76)
  award.child = CreateFrame("Frame", nil, sf)
  award.child:SetSize(AWARD_W - 44, 10)
  sf:SetScrollChild(award.child)
  award.status = award:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  award.status:SetPoint("BOTTOMLEFT", 14, 16)
  award.status:SetWidth(182)
  award.status:SetJustifyH("LEFT")
  if award.status.SetWordWrap then award.status:SetWordWrap(false) end
  award.empty = award:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  award.empty:SetPoint("TOP", award, "TOP", 0, -150)
  award.empty:SetWidth(AWARD_W - 60)
  award.empty:SetText("No replies yet.\nClick Announce and wait for BiS / MS / S / OS replies,\nor press Show everyone to pick someone who has not replied.")
  award.showAll = false
  award.hint = award:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  award.hint:SetPoint("BOTTOMLEFT", 14, 42)
  award.hint:SetWidth(182) -- stops short of the Clear replies / Show everyone buttons
  if award.hint.SetWordWrap then award.hint:SetWordWrap(true) end
  award.hint:SetJustifyH("LEFT")
  award.undo = button(award, "Undo award", 110, 22)
  award.undo:SetPoint("BOTTOMRIGHT", -12, 38)
  award.undo:SetScript("OnClick", function()
    if award.entry and award.entry.winner then
      StaticPopup_Show("BONKLOOT_UNDO", award.entry.winner, nil, { entry = award.entry })
    end
  end)
  award.de = button(award, "Disenchant", 110, 22)
  award.de:SetPoint("BOTTOMRIGHT", -12, 38)
  award.de:SetScript("OnClick", function()
    if award.entry and not award.entry.winner then
      StaticPopup_Show("BONKLOOT_DE", award.entry.link, nil, { entry = award.entry })
    end
  end)
  award.de:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_TOP")
    GameTooltip:SetText("Nobody wants it", 1, 1, 1)
    GameTooltip:AddLine("Marks the item for disenchant and says so in raid chat. Undo award reverses it.", 0.7, 0.7, 0.7, true)
    GameTooltip:Show()
  end)
  award.de:SetScript("OnLeave", function() GameTooltip:Hide() end)
  -- two rows of two equal buttons: top row Clear replies | Undo award (or Disenchant), bottom Show everyone | Announce again
  award.clear = button(award, "Clear replies", 110, 22)
  award.clear:SetPoint("BOTTOMRIGHT", -128, 38)
  award.clear:SetScript("OnClick", function() if award.entry then BL:ClearReplies(award.entry) end end)
  award.toggle = button(award, "Show everyone", 110, 22)
  award.toggle:SetPoint("BOTTOMRIGHT", -128, 10)
  award.toggle:SetScript("OnClick", function()
    award.showAll = not award.showAll
    BL:RefreshAward()
  end)
  local again = button(award, "Announce again", 110, 22)
  again:SetPoint("BOTTOMRIGHT", -12, 10)
  again:SetScript("OnClick", function() if award.entry then BL:Announce(award.entry) end end)
  award:Hide()
end

function BL:award_entry() return award and award:IsShown() and award.entry or nil end

function BL:OpenAward(entry)
  if not award then return end
  if award.entry ~= entry then award.showAll = false end
  award.entry = entry
  award:Show()
  if award.Raise then award:Raise() end
  self:RefreshAward()
end

-- an item that is deleted or saved to All History no longer has replies to show
function BL:CloseAwardAll()
  if award and award.entry then
    local onPanel = false
    for _, e in ipairs(BL.queue) do if e == award.entry then onPanel = true end end
    if not onPanel then award.entry = nil; award:Hide() end
  end
end

function BL:CloseAwardFor(set)
  if award and award.entry and set and set[award.entry] then
    award.entry = nil
    award:Hide()
  end
end

------------------------------------------------------------------------
-- export / import windows
------------------------------------------------------------------------
local function textWindow(name, title)
  local f = makeFrame(name, 540, 400)
  f:SetPoint("CENTER")
  f:SetFrameStrata("DIALOG")
  f:SetScript("OnDragStop", f.StopMovingOrSizing)
  f.title = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  f.title:SetPoint("TOPLEFT", 14, -12)
  f.title:SetText(title)
  local close = CreateFrame("Button", nil, f, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  f.hint = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  f.hint:SetPoint("TOPLEFT", 14, -34)
  f.hint:SetPoint("RIGHT", f, "RIGHT", -14, 0)
  f.hint:SetJustifyH("LEFT")
  local sf = CreateFrame("ScrollFrame", name .. "Scroll", f, "UIPanelScrollFrameTemplate")
  sf:SetPoint("TOPLEFT", 14, -62)
  sf:SetPoint("BOTTOMRIGHT", -34, 46)
  local eb = CreateFrame("EditBox", nil, sf)
  eb:SetMultiLine(true)
  eb:SetAutoFocus(false)
  eb:SetFontObject(ChatFontNormal or GameFontHighlight)
  eb:SetWidth(480)
  eb:SetHeight(300)
  eb:SetMaxLetters(0)
  eb:SetScript("OnEscapePressed", function(s) s:ClearFocus(); f:Hide() end)
  eb:SetScript("OnTextChanged", function(s)
    local _, lines = s:GetText():gsub("\n", "\n")
    s:SetHeight(math.max(300, (lines + 2) * 14))
  end)
  sf:SetScrollChild(eb)
  f.edit = eb
  f:Hide()
  return f
end

local exportWin, importWin

local function buildTextWindows()
  exportWin = textWindow("BonkLootExport", "BonkLoot export")
  exportWin.hint:SetText("Ctrl+A then Ctrl+C to copy, then paste into a spreadsheet or save as .csv.")
  exportWin.bHist = makeTab(exportWin, "Loot history", 100, { "BOTTOMLEFT", exportWin, "BOTTOMLEFT", 14, 12 }, false)
  exportWin.bHist:SetScript("OnClick", function() BL:ShowExport("history") end)
  exportWin.bRost = makeTab(exportWin, "Roster counts", 110, { "BOTTOMLEFT", exportWin, "BOTTOMLEFT", 120, 12 }, false)
  exportWin.bRost:SetScript("OnClick", function() BL:ShowExport("roster") end)
  exportWin.bAll = button(exportWin, "Select all", 90, 22)
  exportWin.bAll:SetPoint("BOTTOMRIGHT", -14, 12)
  exportWin.bAll:SetScript("OnClick", function() exportWin.edit:SetFocus(); exportWin.edit:HighlightText() end)

  importWin = textWindow("BonkLootImport", "Import roster")
  importWin.hint:SetHeight(26)
  importWin.mode = "roster"
  importWin.bHist = makeTab(importWin, "Loot history", 100, { "BOTTOMLEFT", importWin, "BOTTOMLEFT", 14, 12 }, false)
  importWin.bHist:SetScript("OnClick", function() BL:ShowImport("history") end)
  importWin.bRost = makeTab(importWin, "Roster", 80, { "BOTTOMLEFT", importWin, "BOTTOMLEFT", 120, 12 }, false)
  importWin.bRost:SetScript("OnClick", function() BL:ShowImport("roster") end)
  importWin.bGo = button(importWin, "Import", 100, 22)
  importWin.bGo:SetPoint("BOTTOMRIGHT", -14, 12)
  importWin.bGo:SetScript("OnClick", function()
    local ok
    if importWin.mode == "history" then ok = BL:ImportHistory(importWin.edit:GetText())
    else ok = BL:ImportRoster(importWin.edit:GetText()) end
    if ok then importWin:Hide() end
  end)
end

function BL:ShowExport(mode)
  if not exportWin then return end
  local text = (mode == "roster") and self:RosterCSV() or self:HistoryCSV()
  exportWin.title:SetText(mode == "roster" and "Roster with live counts" or "Loot history")
  exportWin.bHist:SetActive(mode ~= "roster")
  exportWin.bRost:SetActive(mode == "roster")
  exportWin:Show()
  exportWin:Raise()
  exportWin.edit:SetText(text)
  exportWin.edit:SetFocus()
  exportWin.edit:HighlightText()
end

function BL:ShowImport(mode)
  if not importWin then return end
  mode = (mode == "history") and "history" or "roster"
  importWin.mode = mode
  importWin.bHist:SetActive(mode == "history")
  importWin.bRost:SetActive(mode ~= "history")
  if mode == "history" then
    importWin.title:SetText("Import loot history")
    importWin.hint:SetText("Paste loot history CSV here, the same format Export history makes (header row with at least Player and Item or ItemID). Awards already in the history are skipped.")
  else
    importWin.title:SetText("Import roster")
    importWin.hint:SetText("Paste the roster here (File > Download > CSV from the sheet, or select the cells and copy). Needs a header row with Name and Class; Role and Spec are used if present. Loot columns are ignored: everyone starts at 0 and totals come from the loot history.")
  end
  importWin:Show()
  importWin:Raise()
  importWin.edit:SetText("")
  importWin.edit:SetFocus()
end


------------------------------------------------------------------------
-- minimap button (no library needed): drag to move, left = panel, right = export
------------------------------------------------------------------------
local mmButton
local atan2 = math.atan2 or math.atan

local function placeMinimap()
  local a = math.rad(BL.db.minimapAngle or 215)
  local w = Minimap:GetWidth()
  local radius = ((type(w) == "number" and w > 20) and (w / 2) or 80) + 5
  mmButton:ClearAllPoints()
  mmButton:SetPoint("CENTER", Minimap, "CENTER", radius * math.cos(a), radius * math.sin(a))
end

local function buildMinimap()
  if mmButton or not Minimap then return end
  local b = CreateFrame("Button", "BonkLootMinimapButton", Minimap)
  mmButton = b
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  local bg = b:CreateTexture(nil, "BACKGROUND")
  bg:SetSize(20, 20)
  bg:SetPoint("CENTER", 0, 1)
  bg:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER", 0, 1)
  icon:SetTexture("Interface\\Icons\\INV_Misc_Bag_10")
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  b:SetScript("OnClick", function(_, btn)
    BL:Try(function()
      if btn == "RightButton" then BL:ToggleOptions() else BL:TogglePanel() end
    end)
  end)
  b:SetScript("OnDragStart", function(self)
    self:SetScript("OnUpdate", function()
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local sc = Minimap:GetEffectiveScale()
      BL.db.minimapAngle = math.deg(atan2(cy / sc - my, cx / sc - mx))
      placeMinimap()
    end)
  end)
  b:SetScript("OnDragStop", function(self) self:SetScript("OnUpdate", nil) end)
  b:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:AddLine("BonkLoot")
    GameTooltip:AddLine("Left-click: show / hide loot panel", 1, 1, 1)
    GameTooltip:AddLine("Right-click: options", 1, 1, 1)
    GameTooltip:AddLine("Drag: move this button", 0.6, 0.6, 0.6)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() GameTooltip:Hide() end)
  placeMinimap()
  b:SetShown(not BL.db.minimapHide)
end

function BL:SetMinimapShown(show)
  self.db.minimapHide = not show
  buildMinimap()
  if mmButton then mmButton:SetShown(show) end
end

function BL:ResetMinimap()
  self.db.minimapAngle, self.db.minimapHide = 215, false
  buildMinimap()
  if mmButton then placeMinimap(); mmButton:Show() end
  BL.print("minimap button reset to the lower-left of the minimap rim")
end

function BL:ToggleMinimap()
  self.db.minimapHide = not self.db.minimapHide
  buildMinimap()
  if mmButton then mmButton:SetShown(not self.db.minimapHide) end
  BL.print("minimap button " .. (self.db.minimapHide and "hidden (/bl minimap to bring it back)" or "shown"))
end

------------------------------------------------------------------------
-- glue
------------------------------------------------------------------------
function BL:RefreshUI()
  self:RefreshPanel()
  self:RefreshAward()
  self:RefreshCleared()
end

function BL:InitUI()
  buildPanel()
  buildCleared()
  buildAward()
  buildTextWindows()
  buildMinimap()
  StaticPopupDialogs["BONKLOOT_DE"] = {
    text = "Mark %s for Disenchant? (nobody wants it)",
    button1 = "Disenchant",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data) if data and data.entry then BL:Try(function() BL:MarkDisenchant(data.entry) end) end end,
    timeout = 0, whileDead = true, hideOnEscape = true,
  }
  StaticPopupDialogs["BONKLOOT_AWARD"] = {
    text = "Award %s to %s?",
    button1 = "Award",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data then BL:Award(data.entry, data.player) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_REASSIGN"] = {
    text = "Change the award to %s?\n(currently awarded to %s)",
    button1 = "Change",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data then BL:Reassign(data.entry, data.player) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_DELAWARD"] = {
    text = "Delete this award from the history?\n%s -> %s\nIt stops counting toward that player's loot and leaves the CSV export. The item itself is not touched.",
    button1 = "Delete",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data and data.rec then BL:Try(function() BL:DeleteAward(data.rec) end) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_DELSESSION"] = {
    text = "Delete this whole session (%d awards, %s) from the history?\nThey stop counting toward loot counts. Items themselves are not touched.",
    button1 = "Delete session",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data and data.session then BL:Try(function() BL:DeleteSession(data.session) end) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_SAVECURRENT"] = {
    text = "Save %d awards from Current History to All History as a new section?",
    button1 = "Save", button2 = CANCEL or "Cancel",
    OnAccept = function() BL:Try(function() BL:SaveCurrent() end) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_DELALLAWARDS"] = {
    text = "Delete ALL %d award records from the history?\nEvery player's loot totals go back to 0. This cannot be undone. Items themselves are not touched.",
    button1 = "Delete all",
    button2 = CANCEL or "Cancel",
    OnAccept = function() BL:Try(function() BL:DeleteAllAwards() end) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_DELALLCLEARED"] = {
    text = "Delete everything in Current History (%d items), with their awards and replies?\nThis cannot be undone. The items themselves are not touched.",
    button1 = "Delete all",
    button2 = CANCEL or "Cancel",
    OnAccept = function() BL:Try(function() BL:DeleteAllCleared() end) end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_DELCLEARED"] = {
    text = "Delete %s from Current History?\nIts award record and collected replies are removed and this cannot be undone. The item itself is not touched.",
    button1 = "Delete",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data and data.entry then BL:Try(function() BL:DeleteCleared(data.entry) end) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  StaticPopupDialogs["BONKLOOT_UNDO"] = {
    text = "Cancel the award to %s and put the item back up for grabs?",
    button1 = "Undo award",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data then BL:UndoAward(data.entry) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  self:RefreshPanel()
end
