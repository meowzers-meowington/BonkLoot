-- BonkLoot options window: the settings and most of the slash commands, as clickable controls.
local ADDON, BL = ...

local BACKDROP = {
  bgFile = "Interface\\Tooltips\\UI-Tooltip-Background",
  edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
  tile = true, tileSize = 16, edgeSize = 14,
  insets = { left = 3, right = 3, top = 3, bottom = 3 },
}
local W = 410
local win
BL.optionControls = {}

local function slash(cmd) if SlashCmdList and SlashCmdList.BONKLOOT then SlashCmdList.BONKLOOT(cmd) end end

local function button(parent, text, w, h)
  local b = CreateFrame("Button", nil, parent, "UIPanelButtonTemplate")
  b:SetSize(w, h or 22)
  b:SetText(text)
  return b
end

local function section(parent, text, y)
  local f = parent:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  f:SetPoint("TOPLEFT", 16, y)
  f:SetText(text)
  return y - 22
end

-- a grey explanatory line (wraps); returns the y below it
local function note(parent, y, text, lines)
  local f = parent:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  f:SetPoint("TOPLEFT", 16, y)
  f:SetWidth(500)
  f:SetJustifyH("LEFT")
  f:SetText(text)
  return y - 6 - (lines or 1) * 13
end

local function tip(widget, text)
  if not text then return end
  widget:SetScript("OnEnter", function(self)
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(text, 1, 1, 1, 1, true)
    GameTooltip:Show()
  end)
  widget:SetScript("OnLeave", function() GameTooltip:Hide() end)
end

-- a labelled checkbox bound to a getter/setter
local function checkbox(parent, y, label, tooltip, get, set)
  local cb = CreateFrame("CheckButton", nil, parent, "UICheckButtonTemplate")
  cb:SetPoint("TOPLEFT", 14, y + 4)
  cb:SetSize(26, 26)
  local t = parent:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  t:SetPoint("LEFT", cb, "RIGHT", 2, 0)
  t:SetText(label)
  cb:SetScript("OnClick", function(self)
    set(self:GetChecked() and true or false)
    BL:RefreshOptions()
  end)
  tip(cb, tooltip)
  local c = { kind = "check", label = label, get = get, set = set, widget = cb }
  BL.optionControls[#BL.optionControls + 1] = c
  return y - 26
end

local function actionRow(parent, y, specs)
  local x = 16
  for _, a in ipairs(specs) do
    local b = button(parent, a.text, a.w or 118, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetScript("OnClick", function() BL:Try(a.fn) end)
    tip(b, a.tip)
    BL.optionControls[#BL.optionControls + 1] = { kind = "button", label = a.text, run = a.fn, widget = b }
    x = x + (a.w or 118) + 6
    BL.optionMaxX = math.max(BL.optionMaxX or 0, x - 6)
  end
  return y - 28
end

-- a dropdown listing your group (class coloured), defaulting to you. opts: label, tip, get(), set(name)
-- where name is "" when you pick yourself.
local function memberDropdown(win, y, opts)
  local used = 32
  if opts.caption then
    local cap = win:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
    cap:SetPoint("TOPLEFT", 16, y)
    cap:SetText(opts.caption)
    y = y - 16
    used = used + 16
  end
  local DE_ROWS, DE_ROW_H = 12, 20
  local deOffset, deList = 0, {}
  local deField = CreateFrame("Button", nil, win, BackdropTemplateMixin and "BackdropTemplate" or nil)
  deField:SetSize(230, 26)
  deField:SetPoint("TOPLEFT", 16, y)
  if deField.SetBackdrop then
    deField:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = false, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    deField:SetBackdropColor(0, 0, 0, 1)
    deField:SetBackdropBorderColor(0.85, 0.85, 0.85, 1)
  end
  deField.text = deField:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  deField.text:SetPoint("LEFT", 10, 0)
  deField.text:SetPoint("RIGHT", -28, 0)
  deField.text:SetJustifyH("LEFT")
  local deArrow = CreateFrame("Button", nil, deField)
  deArrow:SetSize(24, 24)
  deArrow:SetPoint("RIGHT", deField, "RIGHT", -1, 0)
  deArrow:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
  deArrow:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Down")
  deArrow:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  deField:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  local deMenu = CreateFrame("Frame", nil, win, BackdropTemplateMixin and "BackdropTemplate" or nil)
  deMenu:SetSize(230, 8 + DE_ROWS * DE_ROW_H)
  deMenu:SetPoint("TOPLEFT", deField, "BOTTOMLEFT", 0, 0)
  deMenu:SetFrameStrata("TOOLTIP")
  if deMenu.SetBackdrop then
    deMenu:SetBackdrop({ bgFile = "Interface\\Buttons\\WHITE8X8", edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
      tile = false, edgeSize = 12, insets = { left = 3, right = 3, top = 3, bottom = 3 } })
    deMenu:SetBackdropColor(0, 0, 0, 1)
    deMenu:SetBackdropBorderColor(0.85, 0.85, 0.85, 1)
  end
  deMenu:Hide()
  BL.memberMenus = BL.memberMenus or {}
  BL.memberMenus[#BL.memberMenus + 1] = deMenu
  local deRows = {}
  local function deLabel(m)
    return BL:ClassHex(m.class) .. m.name .. "|r"
  end
  local function refreshDeMenu()
    deList = BL:GroupMembers()
    local shown = math.min(#deList, DE_ROWS)
    deMenu:SetHeight(8 + math.max(1, shown) * DE_ROW_H)
    local maxOff = math.max(0, #deList - DE_ROWS)
    if deOffset > maxOff then deOffset = maxOff end
    for i = 1, DE_ROWS do
      local r, m = deRows[i], deList[i + deOffset]
      if m then
        r.member = m
        r.text:SetText(deLabel(m))
        r:Show()
      else
        r:Hide()
      end
    end
  end
  for i = 1, DE_ROWS do
    local it = CreateFrame("Button", nil, deMenu)
    it:SetSize(222, DE_ROW_H)
    it:SetPoint("TOPLEFT", 4, -4 - (i - 1) * DE_ROW_H)
    it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    it.text:SetPoint("LEFT", 8, 0)
    it:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    it:SetScript("OnClick", function(self)
      deMenu:Hide()
      -- picking yourself means "I keep it": stored as empty
      local pick = self.member
      opts.set((pick and not BL:SameName(pick.name, BL:MyName())) and pick.name or "")
    end)
    deRows[i] = it
  end
  deMenu:EnableMouseWheel(true)
  deMenu:SetScript("OnMouseWheel", function(_, d) deOffset = math.max(0, deOffset - d); refreshDeMenu() end)
  local function deToggle()
    if deMenu:IsShown() then deMenu:Hide() else
      for _, m in ipairs(BL.memberMenus) do m:Hide() end
      deOffset = 0; refreshDeMenu(); deMenu:Show()
    end
  end
  deField:SetScript("OnClick", deToggle)
  deArrow:SetScript("OnClick", deToggle)
  win:HookScript("OnHide", function() deMenu:Hide() end)
  tip(deField, opts.tip)
  BL.optionControls[#BL.optionControls + 1] = {
    kind = "dropdown", label = opts.label, widget = deField,
    get = opts.get,
    set = function(v) opts.set(v or "") end,
    refresh = function()
      local name = (opts.get() or "")
      if name == "" then deField.text:SetText(deLabel({ name = BL:MyName(), class = BL:MyClass() })); return end
      local class = ""
      local p = BL:FindPlayer(name)
      if p then class = p.class end
      for _, m in ipairs(BL:GroupMembers()) do if BL:SameName(m.name, name) then class = m.class end end
      deField.text:SetText(deLabel({ name = name, class = class }))
    end,
  }
  return used
end

local function secCollect(win, y)
  y = section(win, "Collecting loot", y)
  -- minimum quality: a dropdown that looks like the game's (dark field, gold arrow), built by hand so it
  -- works on any client
  local FIELD = {
    bgFile = "Interface\\Buttons\\WHITE8X8",
    edgeFile = "Interface\\Tooltips\\UI-Tooltip-Border",
    tile = false, edgeSize = 12,
    insets = { left = 3, right = 3, top = 3, bottom = 3 },
  }
  local lbl = win:CreateFontString(nil, "OVERLAY", "GameFontNormal")
  lbl:SetPoint("TOPLEFT", 16, y)
  lbl:SetText("Minimum quality")
  y = y - 18
  local qb = CreateFrame("Button", nil, win, BackdropTemplateMixin and "BackdropTemplate" or nil)
  qb:SetSize(230, 26)
  qb:SetPoint("TOPLEFT", 16, y)
  if qb.SetBackdrop then
    qb:SetBackdrop(FIELD)
    qb:SetBackdropColor(0, 0, 0, 1)
    qb:SetBackdropBorderColor(0.85, 0.85, 0.85, 1)
  end
  qb.text = qb:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  qb.text:SetPoint("LEFT", 10, 0)
  qb.text:SetPoint("RIGHT", -28, 0)
  qb.text:SetJustifyH("LEFT")
  local arrow = CreateFrame("Button", nil, qb)
  arrow:SetSize(24, 24)
  arrow:SetPoint("RIGHT", qb, "RIGHT", -1, 0)
  arrow:SetNormalTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Up")
  arrow:SetPushedTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Down")
  arrow:SetDisabledTexture("Interface\\Buttons\\UI-ScrollBar-ScrollDownButton-Disabled")
  arrow:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  local menu = CreateFrame("Frame", nil, win, BackdropTemplateMixin and "BackdropTemplate" or nil)
  menu:SetSize(230, 8 + #BL.QUALITIES * 22)
  menu:SetPoint("TOPLEFT", qb, "BOTTOMLEFT", 0, 0)
  menu:SetFrameStrata("TOOLTIP")
  if menu.SetBackdrop then
    menu:SetBackdrop(FIELD)
    menu:SetBackdropColor(0, 0, 0, 1)
    menu:SetBackdropBorderColor(0.85, 0.85, 0.85, 1)
  end
  menu:Hide()
  BL.qualityMenu = BL.qualityMenu or menu
  for i, o in ipairs(BL.QUALITIES) do
    local it = CreateFrame("Button", nil, menu)
    it:SetSize(222, 22)
    it:SetPoint("TOPLEFT", 4, -4 - (i - 1) * 22)
    it.text = it:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    it.text:SetPoint("LEFT", 8, 0)
    it.text:SetText(o.color .. o.name .. "|r")
    it:SetHighlightTexture("Interface\\QuestFrame\\UI-QuestTitleHighlight", "ADD")
    it:SetScript("OnClick", function()
      menu:Hide()
      BL:SetMinQuality(o.q)
    end)
    o.item = it
  end
  local function toggle() if menu:IsShown() then menu:Hide() else menu:Show() end end
  qb:SetScript("OnClick", toggle)
  arrow:SetScript("OnClick", toggle)
  qb:SetHighlightTexture("Interface\\Buttons\\UI-Common-MouseHilight", "ADD")
  win:HookScript("OnHide", function() menu:Hide() end)
  tip(qb, "Items below this quality are not added to the panel. Also sets the group loot threshold when you lead the group.")
  BL.optionControls[#BL.optionControls + 1] = {
    kind = "dropdown", label = "Minimum quality",
    get = function() return BL.db.minQuality end,
    set = function(v) BL:SetMinQuality(v) end, widget = qb,
    refresh = function()
      local o
      for _, x in ipairs(BL.QUALITIES) do if x.q == BL.db.minQuality then o = x end end
      qb.text:SetText(o and (o.color .. o.name .. "|r") or tostring(BL.db.minQuality))
    end,
  }
  y = y - 30
  y = checkbox(win, y, "Also set the group loot threshold to it (leader only)", "When you change the minimum quality and lead the group, the group's loot threshold is set to match.",
    function() return BL.db.syncThreshold end, function(v) BL.db.syncThreshold = v end)

  y = y - 6
  return y
end

local function secAnnounce(win, y)
  y = section(win, "Announcing", y)
  y = checkbox(win, y, "Use raid warning when I am leader / assist", "Off: announcements go to normal raid chat.",
    function() return BL.db.useRaidWarning end, function(v) BL.db.useRaidWarning = v end)
  y = checkbox(win, y, "Add a second line with sim BiS specs and roster fits", nil,
    function() return BL.db.announceRoster end, function(v) BL.db.announceRoster = v end)
  y = checkbox(win, y, "Announce the winner in chat", nil,
    function() return BL.db.announceWinner end, function(v) BL.db.announceWinner = v end)

  y = y - 6
  return y
end

local function secTrading(win, y)
  y = section(win, "Trading", y)
  y = checkbox(win, y, "Fill the trade window with the winner's item", "Never presses Accept. Only acts when you open a trade with someone who has an undelivered award.",
    function() return BL.db.autoTrade end, function(v) BL.db.autoTrade = v end)

  y = y - 6
  return y
end

local function secMinimap(win, y)
  y = section(win, "Minimap button", y)
  y = checkbox(win, y, "Show the minimap button", nil,
    function() return not BL.db.minimapHide end, function(v) if BL.SetMinimapShown then BL:SetMinimapShown(v) end end)
  y = actionRow(win, y, {
    { text = "Reset button position", w = 160, fn = function() slash("minimap reset") end, tip = "Puts the button back on the lower left of the minimap." },
  })

  y = y - 4
  return y
end

local function secAutoloot(win, y)
  y = section(win, "Auto-loot", y)
  y = checkbox(win, y, "Auto-master-loot drops to me or the target below", "Gives you (or the target you pick below) every item at or above the minimum quality, so you can announce and trade it out. Stacking items that bind when picked up, items the game has not loaded yet, and blacklisted items stay in the loot window.",
    function() return BL.db.autoLoot end, function(v) BL.db.autoLoot = v end)
  y = y - memberDropdown(win, y, {
    caption = "Auto-loot goes to:",
    label = "Auto-loot target",
    tip = "Who auto-loot gives the items to. Defaults to you. Pick another raid member and they receive the drops; they then have to trade them to the winners. Lists your group; scroll with the mouse wheel.",
    get = function() return BL.db.autoLootTarget end,
    set = function(v) slash("autoloot to " .. v) end,
  })
  y = actionRow(win, y, {
    { text = "Blacklist Autoloot items", w = 180, fn = function() BL:ToggleBlacklist() end, tip = "Items auto-loot should never take." },
  })

  return y
end

local function secDisenchant(win, y)
  y = section(win, "Disenchanter (optional)", y)
  y = y - memberDropdown(win, y, {
    label = "Disenchanter",
    tip = "Who disenchants. Defaults to you. Pick someone else and items you mark for Disenchant are awarded to them, so the trade window fills for them. Lists your group (or the roster when you are not in one); scroll with the mouse wheel.",
    get = function() return BL.db.deName end,
    set = function(v) slash("de set " .. v) end,
  })

  return y
end

local function secAddItem(win, y)
  y = section(win, "Add an item by hand", y)
  local eb = CreateFrame("EditBox", nil, win, "InputBoxTemplate")
  eb:SetSize(236, 22)
  eb:SetPoint("TOPLEFT", 23, y)
  eb:SetAutoFocus(false)
  local function doAdd()
    local text = eb:GetText() or ""
    if text:gsub("%s", "") ~= "" then slash("add " .. text); eb:SetText("") end
    eb:ClearFocus()
  end
  eb:SetScript("OnEnterPressed", doAdd)
  eb:SetScript("OnEscapePressed", function(s) s:ClearFocus() end)
  tip(eb, "Click here, then shift-click an item, or type an item name or ID. Press Enter.")
  local addBtn = button(win, "Add", 60, 22)
  addBtn:SetPoint("LEFT", eb, "RIGHT", 8, 0)
  addBtn:SetScript("OnClick", doAdd)
  BL.optionControls[#BL.optionControls + 1] = { kind = "edit", label = "Add item", widget = eb, run = doAdd }
  BL.optionEdit = BL.optionEdit or eb
  BL:RegisterLinkBox(eb)
  y = y - 32

  return y
end

local function secHistory(win, y)
  y = section(win, "Loot history", y)
  y = actionRow(win, y, {
    { text = "Open Loot History", w = 150, fn = function() slash("items") end, tip = "Same as the Loot History button on the panel." },
  })
  y = actionRow(win, y, {
    { text = "Export history", w = 150, fn = function() slash("export") end, tip = "Shows every award as CSV to copy." },
    { text = "Import history", w = 150, fn = function() slash("import history") end, tip = "Paste a history CSV (the format Export history makes) to add awards. Duplicates are skipped." },
  })
  return y
end

local function secRoster(win, y)
  y = section(win, "Roster", y)
  y = actionRow(win, y, {
    { text = "Edit roster", w = 150, fn = function() BL:ToggleRosterEditor() end, tip = "Change names, classes, specs and roles, add players or remove them." },
  })
  y = actionRow(win, y, {
    { text = "Export roster", w = 150, fn = function() slash("rosterexport") end, tip = "Roster with each player's total BiS / MS loot received." },
    { text = "Import roster", w = 150, fn = function() slash("import roster") end, tip = "Paste the roster sheet to refresh names, specs and counts." },
  })
  return y
end

local function secPanelTools(win, y)
  y = section(win, "Panel and troubleshooting", y)
  y = actionRow(win, y, {
    { text = "Add 4 test items", fn = function() slash("test") end, tip = "Fills the panel with random raid items so you can try everything solo." },
    { text = "Empty the panel", fn = function() slash("clear") end, tip = "Moves every item to Loot History; nothing is lost." },
    { text = "Loot History", fn = function() slash("items") end, tip = "Same as the Loot History button on the panel." },
  })
  y = actionRow(win, y, {
    { text = "Print status", fn = function() slash("debug") end, tip = "Writes addon status to chat. Useful when something seems to do nothing." },
  })

  y = y - 4
  return y
end

local function secDanger(win, y)
  y = section(win, "Danger zone", y)
  local function wipeButton(which, count)
    if IsShiftKeyDown and IsShiftKeyDown() then
      StaticPopup_Show(which, count())
    else
      BL.print("Hold Shift while you click to delete. You will still be asked to confirm.")
    end
  end
  y = actionRow(win, y, {
    { text = "Delete all history", w = 150, fn = function() wipeButton("BONKLOOT_DELALLAWARDS", function() return #BL.db.history end) end,
      tip = "Hold Shift and click. Deletes every award record (All History). Asks you to confirm." },
    { text = "Delete all current history", w = 170, fn = function() wipeButton("BONKLOOT_DELALLCLEARED", function() return BL:CurrentCount() end) end,
      tip = "Hold Shift and click. Deletes everything listed in Current History, awards included. Asks you to confirm." },
  })

  return y
end

local function build()
  win = CreateFrame("Frame", "BonkLootOptions", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  win:SetSize(W, 560)
  win:SetPoint("CENTER")
  win:SetFrameStrata("DIALOG")
  win:SetClampedToScreen(true)
  win:SetMovable(true)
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
  title:SetPoint("TOPLEFT", 16, -14)
  title:SetText("BonkLoot options")
  local close = CreateFrame("Button", nil, win, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  win:SetScript("OnKeyDown", nil)

  local y = -46
  y = secCollect(win, y)
  y = secAnnounce(win, y)
  y = secTrading(win, y)
  y = secMinimap(win, y)
  y = secAutoloot(win, y)
  y = secDisenchant(win, y)
  y = secAddItem(win, y)
  y = secHistory(win, y)
  y = secRoster(win, y)
  y = secPanelTools(win, y)
  y = secDanger(win, y)
  win:SetHeight(-y + 40) -- fit whatever was built, so buttons never spill out of the frame
  win.info = win:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  win.info:SetPoint("BOTTOMLEFT", 16, 12)
  win.info:SetWidth(W - 32)
  win.info:SetJustifyH("LEFT")
  win:Hide()
end

------------------------------------------------------------------------
-- pages in the game's Options > AddOns list (BonkLoot with sub-pages). Same controls as the options window.
------------------------------------------------------------------------
BL.settingsPages = {}
local function newPage(name, title, desc, build)
  local f = CreateFrame("Frame", "BonkLootPage" .. #BL.settingsPages, UIParent)
  f:Hide()
  local t = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge")
  t:SetPoint("TOPLEFT", 16, -16)
  t:SetText(title)
  local y = -44
  if desc then
    local d = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    d:SetPoint("TOPLEFT", 16, y)
    d:SetWidth(520)
    d:SetJustifyH("LEFT")
    d:SetText(desc)
    local dh = tonumber(d.GetStringHeight and d:GetStringHeight()) or 0
    if dh < 14 then dh = 28 end -- height not known yet: assume two lines
    y = y - dh - 12
  end
  build(f, y - 6)
  f:SetScript("OnShow", function() BL:RefreshOptions(); if f.onShow then f.onShow() end end)
  BL.settingsPages[#BL.settingsPages + 1] = { name = name, frame = f }
end

------------------------------------------------------------------------
-- sim data viewer (a page in Options > AddOns): what the BiS suggestions are based on
------------------------------------------------------------------------
BL.SIM_VERSION = "?" -- fallback only; the real value is BL.Data.simVersion, written by tools/update_data.py

local function simBuildName(b)
  local info = BL.Data.builds[b]
  if not info then return tostring(b) end
  return BL.SPEC_NAMES[b] or ((info.label or b) .. " " .. (info.class or ""))
end

-- rows for the sim page. mode: "items" | "builds" | "roster". Each row: c1, c2, c3 (display text), key
-- (lower-case text the filter searches) and tip (function(tooltip) that fills the hover tooltip).
function BL:SimRows(mode, filter)
  local D = self.Data
  local rows = {}
  filter = tostring(filter or ""):lower()
  local function add(r)
    if filter == "" or r.key:find(filter, 1, true) then rows[#rows + 1] = r end
  end
  if mode == "items" then
    local ids = {}
    for id in pairs(D.items or {}) do ids[#ids + 1] = id end
    table.sort(ids, function(a, b)
      local x, y = D.items[a], D.items[b]
      if (x.raid or "") ~= (y.raid or "") then return (x.raid or "") < (y.raid or "") end
      if (x.boss or "") ~= (y.boss or "") then return (x.boss or "") < (y.boss or "") end
      return (x.n or "") < (y.n or "")
    end)
    for _, id in ipairs(ids) do
      local it = D.items[id]
      local seen, names, plain = {}, {}, {}
      local keys = {}
      for b in pairs(it.w or {}) do keys[#keys + 1] = b end
      table.sort(keys)
      for _, b in ipairs(keys) do
        local nm = simBuildName(b)
        if not seen[nm] then
          seen[nm] = true
          names[#names + 1] = self:ClassHex(D.builds[b] and D.builds[b].class) .. nm .. "|r"
          plain[#plain + 1] = nm
        end
      end
      local bisText = #names > 0 and table.concat(names, ", ") or "|cff888888no sim spec|r"
      add({
        c1 = tostring(it.n or id), c2 = tostring(it.slot or ""), c3 = bisText,
        key = (tostring(it.n) .. " " .. tostring(it.boss) .. " " .. tostring(it.raid) .. " " .. tostring(it.slot) .. " " .. table.concat(plain, " ")):lower(),
        tip = function(tt)
          tt:SetText(tostring(it.n or id), 1, 1, 1)
          tt:AddLine(tostring(it.boss or "?") .. "  -  " .. tostring(it.raid or "?"), 0.8, 0.8, 0.8)
          tt:AddLine(tostring(it.slot or ""), 0.8, 0.8, 0.8)
          local any = false
          for _, b in ipairs(keys) do
            if not any then tt:AddLine(" "); tt:AddLine("BiS for:", 1, 0.82, 0); any = true end
            tt:AddLine(string.format("%s  +%s", simBuildName(b), tostring(it.w[b])), 0.4, 1, 0.4)
          end
          local dk = {}
          for b in pairs(it.d or {}) do dk[#dk + 1] = b end
          table.sort(dk)
          for i, b in ipairs(dk) do
            if i == 1 then tt:AddLine(" "); tt:AddLine("Close, but not BiS (sim change):", 1, 0.82, 0) end
            tt:AddLine(string.format("%s  %s", simBuildName(b), tostring(it.d[b])), 0.7, 0.7, 0.7)
          end
        end,
      })
    end
  elseif mode == "builds" then
    local keys = {}
    for b in pairs(D.builds or {}) do keys[#keys + 1] = b end
    table.sort(keys, function(a, b)
      local x, y = D.builds[a], D.builds[b]
      if (x.class or "") ~= (y.class or "") then return (x.class or "") < (y.class or "") end
      return a < b
    end)
    for _, b in ipairs(keys) do
      local info = D.builds[b]
      local nItems = 0
      for _, it in pairs(D.items or {}) do if it.w and it.w[b] ~= nil then nItems = nItems + 1 end end
      local users = {}
      for _, p in ipairs(self.roster or {}) do
        for _, pb in ipairs(p.builds or {}) do if pb == b then users[#users + 1] = p.name end end
      end
      add({
        c1 = self:ClassHex(info.class) .. simBuildName(b) .. "|r",
        c2 = info.dps and (tostring(info.dps) .. " dps") or "",
        c3 = string.format("%d BiS items  |  %s", nItems, #users > 0 and (#users .. " raider" .. (#users == 1 and "" or "s")) or "no raiders"),
        key = (simBuildName(b) .. " " .. tostring(info.label) .. " " .. tostring(info.class) .. " " .. table.concat(users, " ")):lower(),
        tip = function(tt)
          tt:SetText(simBuildName(b), 1, 1, 1)
          tt:AddLine(tostring(info.label or "") .. "  (" .. tostring(info.class or "") .. ")", 0.8, 0.8, 0.8)
          tt:AddLine("Sim key: " .. b, 0.6, 0.6, 0.6)
          tt:AddLine(" ")
          tt:AddLine(nItems .. " items are BiS for this build.", 1, 1, 1)
          if #users > 0 then tt:AddLine("Raiders on it: " .. table.concat(users, ", "), 0.4, 1, 0.4, true) end
        end,
      })
    end
  else
    for _, p in ipairs(self.roster or {}) do
      local labels = {}
      for _, b in ipairs(p.builds or {}) do labels[#labels + 1] = simBuildName(b) end
      add({
        c1 = self:ClassHex(p.class) .. tostring(p.name) .. "|r",
        c2 = tostring(p.spec or ""),
        c3 = #labels > 0 and table.concat(labels, ", ") or "|cff888888no sim build matched|r",
        key = (tostring(p.name) .. " " .. tostring(p.class) .. " " .. tostring(p.spec) .. " " .. table.concat(labels, " ")):lower(),
        tip = function(tt)
          tt:SetText(tostring(p.name), 1, 1, 1)
          tt:AddLine(tostring(p.class or "") .. " " .. tostring(p.spec or ""), 0.8, 0.8, 0.8)
          if #labels == 0 then
            tt:AddLine("No sim build matches this class and spec, so the addon cannot say which items are BiS for them. Check the spec in Edit roster.", 1, 0.5, 0.5, true)
          else
            tt:AddLine("Matched sim builds: " .. table.concat(labels, ", "), 0.4, 1, 0.4, true)
          end
        end,
      })
    end
  end
  return rows
end

function BL:SimSummary()
  local D = self.Data
  local nItems, bosses, nBuilds, matched, total = 0, {}, 0, 0, #(self.roster or {})
  for _, it in pairs(D.items or {}) do nItems = nItems + 1; if it.boss then bosses[it.boss] = true end end
  local nBosses = 0 for _ in pairs(bosses) do nBosses = nBosses + 1 end
  for _ in pairs(D.builds or {}) do nBuilds = nBuilds + 1 end
  for _, p in ipairs(self.roster or {}) do if #(p.builds or {}) > 0 then matched = matched + 1 end end
  return nItems, nBosses, nBuilds, matched, total
end

local function buildSimPanel(f, y)
  local ROWS, RH = 15, 20
  local mode, offset, filter = "items", 0, ""
  local info = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
  info:SetPoint("TOPLEFT", 16, y)
  info:SetWidth(520)
  info:SetJustifyH("LEFT")
  y = y - 34

  local btns = {}
  local function setMode(m) mode = m; offset = 0; if f.onShow then f.onShow() end end
  local x = 16
  for _, m in ipairs({ { "items", "Items" }, { "builds", "Builds" }, { "roster", "Raiders" } }) do
    local b = button(f, m[2], 80, 22)
    b:SetPoint("TOPLEFT", x, y)
    b:SetScript("OnClick", function() setMode(m[1]) end)
    btns[m[1]] = b
    x = x + 84
  end
  local flabel = f:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
  flabel:SetPoint("TOPLEFT", x + 14, y - 5)
  flabel:SetText("Filter:")
  local eb = CreateFrame("EditBox", nil, f, "InputBoxTemplate")
  eb:SetSize(150, 20)
  eb:SetPoint("TOPLEFT", x + 54, y - 1)
  eb:SetAutoFocus(false)
  eb:SetScript("OnEscapePressed", function(self) self:SetText(""); self:ClearFocus() end)
  eb:SetScript("OnEnterPressed", function(self) self:ClearFocus() end)
  eb:SetScript("OnTextChanged", function(self)
    filter = self:GetText() or ""
    offset = 0
    if f.onShow then f.onShow() end
  end)
  y = y - 34

  local heads = {}
  local COLX, COLW = { 0, 214, 316 }, { 208, 96, 232 }
  for i = 1, 3 do
    local h = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
    h:SetPoint("TOPLEFT", 20 + COLX[i], y)
    heads[i] = h
  end
  y = y - 16
  local rows = {}
  for i = 1, ROWS do
    local r = CreateFrame("Frame", nil, f)
    r:SetSize(556, RH)
    r:SetPoint("TOPLEFT", 16, y - (i - 1) * RH)
    r:EnableMouse(true)
    r.c = {}
    for k = 1, 3 do
      local t = r:CreateFontString(nil, "OVERLAY", "GameFontHighlightSmall")
      t:SetPoint("LEFT", 4 + COLX[k], 0)
      t:SetWidth(COLW[k])
      t:SetJustifyH("LEFT")
      if t.SetWordWrap then t:SetWordWrap(false) end
      r.c[k] = t
    end
    local hl = r:CreateTexture(nil, "BACKGROUND")
    hl:SetAllPoints()
    hl:SetColorTexture(1, 1, 1, 0.07)
    hl:Hide()
    r:SetScript("OnEnter", function(self)
      hl:Show()
      if self.row and self.row.tip then
        GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
        self.row.tip(GameTooltip)
        GameTooltip:Show()
      end
    end)
    r:SetScript("OnLeave", function() hl:Hide(); GameTooltip:Hide() end)
    r:Hide()
    rows[i] = r
  end
  local foot = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  foot:SetPoint("TOPLEFT", 20, y - ROWS * RH - 8)

  local HEADS = {
    items = { "Item", "Slot", "BiS for (sim)" },
    builds = { "Sim build", "Sim DPS", "Items and raiders" },
    roster = { "Raider", "Spec", "Matched sim builds" },
  }
  local list = {}
  local function refresh()
    local nItems, nBosses, nBuilds, matched, total = BL:SimSummary()
    info:SetText(string.format("Data from WoWSims %s: |cffffd100%d|r items, |cffffd100%d|r bosses, |cffffd100%d|r builds.  |cffffd100%d|r of |cffffd100%d|r raiders are matched to a build.",
      (BL.Data.simVersion ~= "" and BL.Data.simVersion or BL.SIM_VERSION) or "?", nItems, nBosses, nBuilds, matched, total))
    for m, b in pairs(btns) do if b.SetEnabled then b:SetEnabled(m ~= mode) end end
    for i = 1, 3 do heads[i]:SetText(HEADS[mode][i]) end
    list = BL:SimRows(mode, filter)
    local maxOff = math.max(0, #list - ROWS)
    if offset > maxOff then offset = maxOff end
    if offset < 0 then offset = 0 end
    for i = 1, ROWS do
      local r, row = rows[i], list[i + offset]
      if row then
        r.row = row
        r.c[1]:SetText(row.c1); r.c[2]:SetText(row.c2); r.c[3]:SetText(row.c3)
        r:Show()
      else
        r.row = nil
        r:Hide()
      end
    end
    foot:SetText(#list == 0 and "Nothing matches the filter." or
      string.format("Showing %d-%d of %d  (scroll with the mouse wheel, hover a row for details)", offset + 1, math.min(#list, offset + ROWS), #list))
  end
  f.onShow = refresh
  f:EnableMouseWheel(true)
  f:SetScript("OnMouseWheel", function(_, d)
    offset = math.max(0, math.min(math.max(0, #list - ROWS), offset - d * 3))
    refresh()
  end)
  return y - ROWS * RH - 24
end

local function buildPages()
  newPage("BonkLoot", "BonkLoot", "Loot master helper: announces drops, collects replies, awards, fills the trade window and keeps the loot history. Settings are in the pages on the left. The same settings are also in the BonkLoot options window (cogwheel on the panel, or right-click the minimap button).",
    function(f, y)
      y = section(f, "Open", y)
      y = actionRow(f, y, {
        { text = "Loot panel", w = 150, fn = function() BL:TogglePanel() end, tip = "Show or hide the loot panel." },
        { text = "Loot History", w = 150, fn = function() slash("items") end, tip = "Same as the Loot History button on the panel." },
      })
      y = actionRow(f, y, {
        { text = "Edit roster", w = 150, fn = function() BL:ToggleRosterEditor() end, tip = "Change names, classes, specs and roles, add players or remove them." },
        { text = "Options window", w = 150, fn = function() BL:ShowOptions() end, tip = "The BonkLoot options window with every setting on one page." },
      })
      local info = f:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
      info:SetPoint("TOPLEFT", 16, y - 10)
      info:SetText("BonkLoot " .. tostring(BL.version) .. "   |   /bl help for all commands")
    end)
  newPage("Collecting loot", "Collecting loot", nil, function(f, y)
    y = secCollect(f, y); y = secAutoloot(f, y); y = secDisenchant(f, y)
  end)
  newPage("Announcing and trading", "Announcing and trading", nil, function(f, y)
    y = secAnnounce(f, y); y = secTrading(f, y)
  end)
  newPage("Loot history", "Loot history", "Every award the addon has recorded. Open it to review, fix or save tonight's loot.", function(f, y)
    y = section(f, "Browse", y)
    y = actionRow(f, y, {
      { text = "Open Loot History", w = 170, fn = function() slash("items") end, tip = "Same as the Loot History button on the panel." },
    })
    y = note(f, y, "All History keeps saved raids; Current History holds tonight's awards until you save them.", 1)
    y = y - 10
    y = section(f, "Back up and share", y)
    y = actionRow(f, y, {
      { text = "Export history", w = 170, fn = function() slash("export") end, tip = "Shows every award as CSV to copy." },
      { text = "Import history", w = 170, fn = function() slash("import history") end, tip = "Paste a history CSV (the format Export history makes) to add awards. Duplicates are skipped." },
    })
    y = note(f, y, "Export shows every award as CSV to copy. Import adds awards from pasted CSV and skips duplicates.", 1)
    y = secDanger(f, y - 120) -- well away from the everyday buttons
  end)
  newPage("Roster", "Roster", "Who is in your raid and what they play. Loot totals come from the loot history, not from this list.", function(f, y)
    local count = f:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    count:SetPoint("TOPLEFT", 16, y)
    f.onShow = function()
      local n = #(BL.roster or {})
      local awards = #((BL.db and BL.db.history) or {})
      count:SetText(string.format("|cffffd100%d|r players on the roster   |   |cffffd100%d|r awards recorded", n, awards))
    end
    y = y - 30
    y = section(f, "Edit", y)
    y = actionRow(f, y, {
      { text = "Edit roster", w = 170, fn = function() BL:ToggleRosterEditor() end, tip = "Change names, classes, specs and roles, add players or remove them." },
    })
    y = note(f, y, "Change names, classes, specs and roles, add players or remove them. Players who win an item are added automatically.", 2)
    y = y - 10
    y = section(f, "Back up and share", y)
    y = actionRow(f, y, {
      { text = "Export roster", w = 170, fn = function() slash("rosterexport") end, tip = "Roster with each player's total BiS / MS loot received." },
      { text = "Import roster", w = 170, fn = function() slash("import roster") end, tip = "Paste the roster sheet to refresh names, specs and counts." },
    })
    y = note(f, y, "Export shows the roster as CSV to copy. Import refreshes names, classes, specs and roles from pasted rows.", 2)
  end)
  newPage("Sim data", "Sim data", "What the BiS suggestions are based on. Hover a row for details; use the filter to search by item, boss, spec or raider.", function(f, y)
    buildSimPanel(f, y)
  end)
  newPage("Panel", "Panel", nil, function(f, y)
    y = secMinimap(f, y); y = secAddItem(f, y); y = secPanelTools(f, y)
  end)

  pcall(function()
    local pages = BL.settingsPages
    if Settings and Settings.RegisterCanvasLayoutCategory then
      local main = Settings.RegisterCanvasLayoutCategory(pages[1].frame, "BonkLoot")
      for i = 2, #pages do Settings.RegisterCanvasLayoutSubcategory(main, pages[i].frame, pages[i].name) end
      Settings.RegisterAddOnCategory(main)
      BL.settingsCategory = main
    elseif InterfaceOptions_AddCategory then
      for i, pg in ipairs(pages) do
        pg.frame.name = (i == 1) and "BonkLoot" or pg.name
        if i > 1 then pg.frame.parent = "BonkLoot" end
        InterfaceOptions_AddCategory(pg.frame)
      end
    end
  end)
end

function BL:RefreshOptions()
  if not win then return end
  for _, c in ipairs(self.optionControls) do
    if c.kind == "check" then
      c.widget:SetChecked(c.get() and true or false)
    elseif c.refresh then
      c.refresh()
    end
  end
  win.info:SetText(string.format("BonkLoot %s   |   %d roster players   |   %d awards recorded   |   /bl help for all commands",
    self.version or "?", #(self.roster or {}), #(self.db and self.db.history or {})))
end

function BL:ToggleOptions()
  if not win then return end
  if win:IsShown() then win:Hide() else win:Show(); self:RefreshOptions() end
end

function BL:ShowOptions()
  if not win then return end
  win:Show()
  self:RefreshOptions()
end

------------------------------------------------------------------------
-- blacklist window
------------------------------------------------------------------------
local bwin, brows, bOffset = nil, {}, 0
local B_ROWS, B_ROW_H = 8, 24

function BL:RefreshBlacklist()
  if not bwin then return end
  local list = self:BlacklistList()
  local maxOff = math.max(0, #list - B_ROWS)
  if bOffset > maxOff then bOffset = maxOff end
  for i = 1, B_ROWS do
    local r, o = brows[i], list[i + bOffset]
    if o then
      r.entry = o
      r.text:SetText(o.name .. " |cff888888(" .. o.id .. ")|r")
      r:Show()
    else
      r.entry = nil
      r:Hide()
    end
  end
  bwin.empty:SetShown(#list == 0)
end

local function buildBlacklist()
  bwin = CreateFrame("Frame", "BonkLootBlacklist", UIParent, BackdropTemplateMixin and "BackdropTemplate" or nil)
  bwin:SetSize(360, 112 + B_ROWS * B_ROW_H)
  bwin:SetPoint("CENTER", UIParent, "CENTER", 60, 40)
  bwin:SetFrameStrata("DIALOG")
  bwin:SetClampedToScreen(true)
  bwin:SetMovable(true)
  bwin:EnableMouse(true)
  bwin:RegisterForDrag("LeftButton")
  bwin:SetScript("OnDragStart", bwin.StartMoving)
  bwin:SetScript("OnDragStop", bwin.StopMovingOrSizing)
  if bwin.SetBackdrop then
    bwin:SetBackdrop(BACKDROP)
    bwin:SetBackdropColor(0.05, 0.05, 0.08, 0.95)
    bwin:SetBackdropBorderColor(0.7, 0.7, 0.7, 1)
  end
  local t = bwin:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
  t:SetPoint("TOPLEFT", 16, -14)
  t:SetText("Auto-loot blacklist")
  local close = CreateFrame("Button", nil, bwin, "UIPanelCloseButton")
  close:SetPoint("TOPRIGHT", 2, 2)
  local hint = bwin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  hint:SetPoint("TOPLEFT", 16, -40)
  hint:SetWidth(328)
  hint:SetJustifyH("LEFT")
  hint:SetText("Items listed here are never auto-looted to you. Shift-click an item into the box, or type its name or ID.")
  local eb = CreateFrame("EditBox", nil, bwin, "InputBoxTemplate")
  eb:SetSize(240, 22)
  eb:SetPoint("TOPLEFT", 22, -72)
  eb:SetAutoFocus(false)
  local function doAdd()
    local text = eb:GetText() or ""
    if text:gsub("%s", "") ~= "" then
      local id, name = BL:BlacklistAdd(text)
      if id then eb:SetText("") else print("|cff40d0ffBonkLoot:|r " .. tostring(name)) end
    end
    eb:ClearFocus()
  end
  eb:SetScript("OnEnterPressed", doAdd)
  eb:SetScript("OnEscapePressed", function(s2) s2:ClearFocus() end)
  local add = button(bwin, "Add", 60, 22)
  add:SetPoint("LEFT", eb, "RIGHT", 8, 0)
  add:SetScript("OnClick", doAdd)
  BL.blacklistEdit = eb
  BL:RegisterLinkBox(eb)
  bwin.empty = bwin:CreateFontString(nil, "OVERLAY", "GameFontDisableSmall")
  bwin.empty:SetPoint("TOP", 0, -130)
  bwin.empty:SetText("Nothing blacklisted.")
  bwin:EnableMouseWheel(true)
  bwin:SetScript("OnMouseWheel", function(_, d) bOffset = math.max(0, bOffset - d); BL:RefreshBlacklist() end)
  for i = 1, B_ROWS do
    local r = CreateFrame("Frame", nil, bwin)
    r:SetSize(328, B_ROW_H)
    r:SetPoint("TOPLEFT", 16, -104 - (i - 1) * B_ROW_H)
    r.text = r:CreateFontString(nil, "OVERLAY", "GameFontHighlight")
    r.text:SetPoint("LEFT", 2, 0)
    r.text:SetPoint("RIGHT", r, "RIGHT", -72, 0)
    r.text:SetJustifyH("LEFT")
    if r.text.SetWordWrap then r.text:SetWordWrap(false) end
    r.rm = button(r, "Remove", 64, 20)
    r.rm:SetPoint("RIGHT", 0, 0)
    r.rm:SetScript("OnClick", function() if r.entry then BL:BlacklistRemove(r.entry.id) end end)
    r:Hide()
    brows[i] = r
  end
  bwin:Hide()
end

function BL:ToggleBlacklist()
  if not bwin then return end
  if bwin:IsShown() then bwin:Hide() else bwin:Show(); self:RefreshBlacklist() end
end

-- build once the saved variables are loaded (InitUI runs at ADDON_LOADED)
local init = BL.InitUI
function BL:InitUI()
  if init then init(self) end
  build()
  BL:Try(buildPages)
  buildBlacklist()
  self:RefreshOptions()
end
