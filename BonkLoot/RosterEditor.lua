-- BonkLoot roster window: edit the roster's names, classes, specs and roles. Opened from the options window.
local ADDON, BL = ...

local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}

local ROW_H = 24
local MAXROWS, MINROWS, DEFROWS = 40, 5, 14
local TOP, BOTTOM = 52, 72 -- space above the first row (headers) and below the last (hint + buttons)
local vis = DEFROWS            -- rows that fit the window right now
local W = 552
local COL = {
  name  = { x = 14,  w = 150, label = "Name" },
  class = { x = 170, w = 86,  label = "Class" },
  spec  = { x = 262, w = 108, label = "Spec" },
  role  = { x = 376, w = 56,  label = "Role" },
  sim   = { x = 438, w = 32,  label = "Sim" },
  total = { x = 476, w = 40,  label = "Loot" },
}
local FIELDS = { "name", "class", "spec", "role" }

local win, rows, offset = nil, {}, 0

local function button(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(text)
  return b
end

local function rosterList()
  return (BL.db and BL.db.roster) or (BL.Data and BL.Data.roster) or {}
end

local function classColor(class)
  local token = tostring(class or ""):upper()
  local c = RAID_CLASS_COLORS and RAID_CLASS_COLORS[token]
  if c then return c.r, c.g, c.b end
  return 1, 1, 1
end

function BL:RefreshRosterEditor()
  if not win then return end
  local list = rosterList()
  local maxOff = math.max(0, #list - vis)
  if offset > maxOff then offset = maxOff end
  for i = 1, MAXROWS do
    local r = rows[i]
    local idx = i + offset
    local p = (i <= vis) and list[idx] or nil
    if p then
      r.index = idx
      local vals = { name = p.name, class = p.class, spec = p.spec, role = p.role }
      for _, f in ipairs(FIELDS) do
        local eb = r[f]
        if not eb:HasFocus() then eb:SetText(tostring(vals[f] or "")) end
        eb:SetCursorPosition(0)
      end
      local cr, cg, cb = classColor(p.class)
      r.name:SetTextColor(cr, cg, cb)
      local found = BL:FindPlayer(p.name)
      local n = found and found.builds and #found.builds or 0
      r.sim:SetText(n > 0 and ("|cff40ff40" .. n .. "|r") or "|cff999999-|r")
      local good, tier = BL:Counts(p.name)
      local tot = (good or 0) + (tier or 0)
      r.total:SetText(tot > 0 and ("|cffffd100" .. tot .. "|r") or "|cff9999990|r")
      r:Show()
    else
      r.index = nil
      r:Hide()
    end
  end
  win.count:SetText(#list .. " players" .. (#list > vis and "  (scroll with the mouse wheel)" or ""))
end

local function commit(row, field)
  if not row.index then return end
  local eb = row[field]
  local list = rosterList()
  local p = list[row.index]
  local current = p and tostring(p[field] or "") or ""
  local text = eb:GetText() or ""
  if text == current then return end
  BL:Try(function()
    local ok, err = BL:RosterSetField(row.index, field, text)
    if not ok then
      BL.print("Roster: " .. tostring(err))
      eb:SetText(current)
    end
  end)
  BL:RefreshRosterEditor()
end

local function build()
  win = CreateFrame("Frame", "BonkLootRoster", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  local h = (BL.db and tonumber(BL.db.rosterWinH)) or (TOP + DEFROWS * ROW_H + BOTTOM)
  win:SetSize(W, h)
  win:SetPoint("CENTER", UIParent, "CENTER", 40, 0)
  win:SetFrameStrata("DIALOG")
  win:SetMovable(true)
  win:SetClampedToScreen(true)
  win:EnableMouse(true)
  win:RegisterForDrag("LeftButton")
  win:SetScript("OnDragStart", win.StartMoving)
  win:SetScript("OnDragStop", win.StopMovingOrSizing)
  if win.SetBackdrop then
    win:SetBackdrop(BACKDROP)
    win:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
    win:SetBackdropBorderColor(0.7, 0.7, 0.7, 1)
  end
  local title = win:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  title:SetPoint("TOPLEFT", 14, -12)
  title:SetText("Roster")
  local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)

  for _, key in ipairs({ "name", "class", "spec", "role", "sim", "total" }) do
    local c = COL[key]
    local h = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("TOPLEFT", c.x + ((key == "sim" or key == "total") and 0 or 4), -38)
    h:SetText(c.label)
  end

  for i = 1, MAXROWS do
    local r = CreateFrame("Frame", nil, win)
    r:SetSize(W - 20, ROW_H)
    r:SetPoint("TOPLEFT", 4, -TOP - (i - 1) * ROW_H)
    for _, f in ipairs(FIELDS) do
      local c = COL[f]
      local eb = CreateFrame("EditBox", nil, r, "InputBoxTemplate")
      eb:SetSize(c.w - 8, 20)
      eb:SetPoint("LEFT", c.x + 4, 0)
      eb:SetAutoFocus(false)
      eb:SetMaxLetters(40)
      eb:SetScript("OnEnterPressed", function(self) commit(r, f); self:ClearFocus() end)
      eb:SetScript("OnEditFocusLost", function(self)
        if self.HighlightText then self:HighlightText(0, 0) end -- drop the selection highlight
        if self.SetCursorPosition then self:SetCursorPosition(0) end
        commit(r, f)
      end)
      eb:SetScript("OnEscapePressed", function(self) self:ClearFocus(); BL:RefreshRosterEditor() end)
      r[f] = eb
    end
    -- Tab / Shift+Tab: Name -> Class -> Spec -> Role, then on to the next row
    for k, f in ipairs(FIELDS) do
      r[f]:SetScript("OnTabPressed", function(self)
        local back = IsShiftKeyDown and IsShiftKeyDown()
        local nr, nk = r, k + (back and -1 or 1)
        if nk > #FIELDS then nr, nk = rows[i + 1], 1
        elseif nk < 1 then nr, nk = rows[i - 1], #FIELDS end
        if nr and nr:IsShown() and nr[FIELDS[nk]] then
          self:ClearFocus() -- commits this field
          nr[FIELDS[nk]]:SetFocus()
          if nr[FIELDS[nk]].HighlightText then nr[FIELDS[nk]]:HighlightText() end
        end
      end)
    end
    r.sim = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.sim:SetPoint("LEFT", COL.sim.x + 4, 0)
    r.sim:SetWidth(COL.sim.w)
    r.sim:SetJustifyH("LEFT")
    r.total = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    r.total:SetPoint("LEFT", COL.total.x + 4, 0)
    r.total:SetWidth(COL.total.w)
    r.total:SetJustifyH("LEFT")
    r.del = button(r, "X", 22, 20)
    r.del:SetPoint("LEFT", 518, 0)
    r.del:SetScript("OnClick", function()
      local p = r.index and rosterList()[r.index]
      if p then StaticPopup_Show("BONKLOOT_ROSTERDEL", p.name, nil, { index = r.index, name = p.name }) end
    end)
    r.del:SetScript("OnEnter", function(self)
      GameTooltip:SetOwner(self, "ANCHOR_TOP")
      GameTooltip:SetText("Remove from the roster", 1, 0.4, 0.4)
      GameTooltip:AddLine("Their loot history is kept.", 0.8, 0.8, 0.8, true)
      GameTooltip:Show()
    end)
    r.del:SetScript("OnLeave", function() GameTooltip:Hide() end)
    r:Hide()
    rows[i] = r
  end

  win:EnableMouseWheel(true)
  win:SetScript("OnMouseWheel", function(_, delta)
    offset = math.max(0, offset - delta * 3)
    BL:RefreshRosterEditor()
  end)

  win.count = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.count:SetPoint("BOTTOMRIGHT", -14, 16)

  local add = button(win, "Add player", 110, 22)
  add:SetPoint("BOTTOMLEFT", 14, 12)
  add:SetScript("OnClick", function()
    local idx = BL:RosterAddBlank()
    offset = math.max(0, idx - vis)
    BL:RefreshRosterEditor()
    local r = rows[idx - offset]
    if r and r.name then r.name:SetFocus(); r.name:HighlightText() end
  end)

  win.hint = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  win.hint:SetPoint("BOTTOMLEFT", 14, 40)
  win.hint:SetWidth(W - 44)
  win.hint:SetJustifyH("LEFT")
  win.hint:SetText("Type to change a field, then press Enter or click away. Sim shows how many sim builds the spec matched (- means none).")

  -- drag the grip in the lower right corner to make the window taller or shorter; it remembers its size
  win:SetResizable(true)
  local minH, maxH = TOP + MINROWS * ROW_H + BOTTOM, TOP + MAXROWS * ROW_H + BOTTOM
  if win.SetResizeBounds then pcall(win.SetResizeBounds, win, W, minH, W, maxH)
  else
    if win.SetMinResize then pcall(win.SetMinResize, win, W, minH) end
    if win.SetMaxResize then pcall(win.SetMaxResize, win, W, maxH) end
  end
  local grip = CreateFrame("Button", nil, win)
  grip:SetSize(16, 16)
  grip:SetPoint("BOTTOMRIGHT", -3, 3)
  grip:SetNormalTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Up")
  grip:SetHighlightTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Highlight")
  grip:SetPushedTexture("Interface\\ChatFrame\\UI-ChatIM-SizeGrabber-Down")
  grip:SetScript("OnMouseDown", function() win:StartSizing("BOTTOMRIGHT") end)
  grip:SetScript("OnMouseUp", function()
    win:StopMovingOrSizing()
    if BL.db then BL.db.rosterWinH = win:GetHeight() end
  end)
  local function fit()
    local h2 = tonumber(win:GetHeight()) or (TOP + DEFROWS * ROW_H + BOTTOM)
    vis = math.max(MINROWS, math.min(MAXROWS, math.floor((h2 - TOP - BOTTOM) / ROW_H)))
    BL:RefreshRosterEditor()
  end
  win:SetScript("OnSizeChanged", fit)
  win.fit = fit

  StaticPopupDialogs["BONKLOOT_ROSTERDEL"] = {
    text = "Remove %s from the roster?\nTheir loot history is kept.",
    button1 = "Remove",
    button2 = CANCEL or "Cancel",
    OnAccept = function(self, data)
      data = data or self.data
      if data and data.index then BL:Try(function() BL:RosterRemove(data.index) end) end
    end,
    timeout = 0, whileDead = true, hideOnEscape = true, preferredIndex = 3,
  }
  win:Hide()
end

function BL:ToggleRosterEditor()
  if not win then build() end
  if win:IsShown() then win:Hide() else win:Show(); if win.Raise then win:Raise() end; if win.fit then win.fit() else self:RefreshRosterEditor() end end
end
