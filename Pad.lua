-- The pad in the window (MimezuPad, docs/PAD.md): out of combat, navigation
-- only. The list is 9 row frames (fewer under a page's panel: Today's Next,
-- Money's chart) over a longer list, so up / down at its edge
-- scroll it (padEdge), and L2 / R2 step its sections, a page, the profession
-- or the period. X is a call's Done.
local G = TenMinuteGoblin
local L, S, UI = G.Logic, G.Skin, G.UI

local SMALL = { "done", "later", "pass", "keep", "again", "pin" }
local DIR = { up = -1, down = 1 }

function UI.AttachPad(window, pages, tabs)
  if type(MimezuPad) ~= "table" or type(MimezuPad.Attach) ~= "function" then return end
  -- the rows a page shows (a page with a panel on top shows fewer)
  local function Rows(page) return #page.rows end
  local pad
  local pending -- the control the next Rescope starts on (after L2 / R2)

  -- (decorations and the buttons the pad has its own way to: tabs L1 / R1, close B)
  for _, tab in pairs(tabs) do tab.padSkip = true end
  if window.chrome and window.chrome.close then window.chrome.close.padSkip = true end

  local function Models(page) return page.view and page.view.rows or {} end

  -- The list row the control is (or sits on), on this page
  local function RowOf(control, page)
    local f = control
    while type(f) == "table" do
      if rawget(f, "slot") and f:GetParent() == page then return f end
      f = type(f.GetParent) == "function" and f:GetParent() or nil
    end
    return nil
  end

  -- The first focusable row on the page shown
  local function FirstRow(page)
    for _, row in ipairs(page.rows) do
      if row:IsShown() and not rawget(row, "padSkip") then return row end
    end
    return nil
  end

  -- Up / down from a row (or one of its small buttons: the same one on the next row)
  local function Edge(row, kind)
    return function(dir)
      local step = DIR[dir]
      local page = row:GetParent()
      if not (step and row.model and page.view) then return false end
      local offset, t = L.PadStep(Models(page), page.offset or 0, Rows(page), page.offset + row.slot, step)
      if not offset then return false end
      if offset ~= page.offset then page.offset = offset; UI.Draw(page) end
      local target = page.rows[t - page.offset]
      if not target then return false end
      local button = kind and target[kind]
      pad:Set((button and button:IsShown()) and button or target)
      return true
    end
  end

  for _, page in pairs(pages) do
    page.thumb.padSkip = true
    for _, row in ipairs(page.rows) do
      row.padEdge = Edge(row, nil)
      for _, kind in ipairs(SMALL) do row[kind].padEdge = Edge(row, kind) end
    end
  end

  -- L2 / R2 on the page shown: the profession, the period (two or more of
  -- them), else the list's sections or pages
  local function Buttons(page, key)
    if #page.stack > 0 then return nil end
    local shown, index = {}, nil
    local list = key == "money" and page.periods and page.periods.buttons or key == "craft" and page.extras or {}
    for _, b in ipairs(list) do
      if b:IsShown() then
        shown[#shown + 1] = b
        if b.selected then index = #shown end
      end
    end
    if #shown < 2 then return nil end
    return shown, index
  end

  local function HasGroups()
    local page, key = UI.Current()
    if not page then return false end
    local buttons = Buttons(page, key)
    if buttons then return true end
    return (L.PadGroups(Models(page), Rows(page)))
  end

  local function Groups(dir)
    local page, key = UI.Current()
    if not page then return false end
    local buttons, index = Buttons(page, key)
    if buttons then
      local b = buttons[((index or 1) - 1 + dir) % #buttons + 1]
      b:Click()
      return true
    end
    local row = RowOf(pad.focus, page)
    local from = row and (page.offset + row.slot) or ((page.offset or 0) + 1)
    local offset, t = L.PadGroup(Models(page), page.offset or 0, Rows(page), from, dir)
    -- (nothing that way: false, the focus stays where it is)
    if not offset then return false end
    page.offset = offset
    UI.Draw(page)
    pending = page.rows[t - offset]
    return true
  end

  local function Tabs(dir)
    local _, key = UI.Current()
    local index = 1
    for i, def in ipairs(UI.PAGES) do if def.key == key then index = i end end
    UI.Select(UI.PAGES[(index - 1 + dir) % #UI.PAGES + 1].key)
  end

  local function Back()
    local page = UI.Current()
    if page and #page.stack > 0 then UI.Back(page); return true end
    return false
  end

  local function First()
    local c = pending
    pending = nil
    if c and c:IsShown() then return c end
    local page = UI.Current()
    if not page then return nil end
    -- Today's Next, Sell at the house, the mailbox or a merchant: its first press (A, A, A)
    local bar = rawget(page, "bar")
    local press = bar and bar.first
    if press and press:IsShown() and press:IsEnabled() then return press end
    return FirstRow(page) or (page.action:IsShown() and page.action or nil)
  end

  local function Words()
    local page, key = UI.Current()
    local word = "Groups"
    if page and not Buttons(page, key) then
      local _, w = L.PadGroups(Models(page), Rows(page))
      word = w
    end
    return { PAD3 = "Done", PADTRIGGERS = word }
  end

  -- The focused control shows the tooltip the mouse would (a row its own)
  window.padTip = function(control, shown)
    if not GameTooltip then return end
    if not shown then
      if GameTooltip.GetOwner and GameTooltip:GetOwner() == control then GameTooltip:Hide() end
      return
    end
    if type(rawget(control, "ShowTip")) == "function" then control:ShowTip()
    else S.ShowTooltip(control) end
  end

  pad = MimezuPad.Attach(window, {
    tabs = Tabs,
    groups = Groups,
    hasGroups = HasGroups,
    back = Back,
    first = First,
    footer = { window, "BOTTOMLEFT", S.INSET.left + 6, 4 },
    words = Words,
    onActive = function(on) if window.version then window.version:SetShown(not on) end end,
  })
  UI.pad = pad
end
