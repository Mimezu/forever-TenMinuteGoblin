-- The window: one Legacy frame, side tabs (Today, Sell, Buy, Craft,
-- Favor, Money), one row widget for every list, fixed pages (no scrolling, so the
-- gamepad's smart navigation walks the rows), and the login briefing.
local G = TenMinuteGoblin
local L, P, M, S = G.Logic, G.Prices, G.MoneyLog, G.Skin
local UI = {}
G.UI = UI

local W, H = 700, 470          -- a page's area
local HEADER = 34
local ROW_H, ROWS = 38, 9
local ICONS = "Interface\\Icons\\"
-- panel: row heights at the top kept for the page's own panel (Today's Next
-- press, Money's chart); the list takes the rows under it
local PAGES = {
  { key = "today", name = "Today", icon = ICONS .. "INV_Misc_Coin_01", panel = 1 },
  { key = "sell", name = "Sell", icon = ICONS .. "INV_Misc_Bag_08" },
  { key = "buy", name = "Buy", icon = ICONS .. "INV_Misc_Bag_10_Blue" },
  { key = "craft", name = "Craft", icon = ICONS .. "Trade_BlackSmithing" },
  { key = "favor", name = "Favor", icon = ICONS .. "INV_Crate_01" },
  { key = "money", name = "Money", icon = ICONS .. "INV_Misc_Coin_02", panel = 4 },
}

local window, content, tabs, pages, current
UI.PAGES = PAGES
-- the page shown and its key (for the pad)
function UI.Current() return current and pages and pages[current], current end
local function Now() return time() end

---------------------------------------------------------------------------
-- The one row widget
---------------------------------------------------------------------------
-- A row shows: icon, name (+ grey sub text), a middle word, two right-hand
-- numbers, and either a primary click or three small call buttons
-- (Done / Later / Pass). row:Set(model) with model = { icon, name, sub,
-- word, wordColor, a, b, aLabel, bLabel, onClick, call, done, section }.

local SMALL = { done = "Interface\\RaidFrame\\ReadyCheck-Ready", later = "Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up", pass = "Interface\\RaidFrame\\ReadyCheck-NotReady" }

local SMALL_SIZE = 26 -- a pad-friendly target inside a 36 px row

local function SmallButton(row, kind, tip)
  local b = CreateFrame("Button", nil, row)
  b:SetSize(SMALL_SIZE, SMALL_SIZE)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetAllPoints()
  icon:SetTexture(SMALL[kind])
  icon:SetAlpha(0.75)
  b.icon = icon
  local hover = b:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetColorTexture(1, 0.7, 0.2, 0.2)
  S.Role(b, "icon", { textures = { hover } })
  S.Tooltip(b, tip)
  b:SetScript("OnEnter", S.ShowTooltip)
  b:SetScript("OnLeave", S.HideTooltip)
  return b
end

local function NewRow(parent, index, skip)
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row.slot = index
  row:SetSize(W - 20, ROW_H - 2)
  row:SetPoint("TOPLEFT", 10, -(HEADER + 6 + (index - 1 + (skip or 0)) * ROW_H))
  local fill = S.Surface(row, "BACKGROUND", -2, 0.9)
  fill:SetAllPoints()
  fill:SetAlpha(0.55)
  local line = row:CreateTexture(nil, "BORDER")
  line:SetPoint("BOTTOMLEFT", 6, 0); line:SetPoint("BOTTOMRIGHT", -6, 0)
  line:SetHeight(1)
  line:SetColorTexture(0.68, 0.5, 0.26, 0.2)
  local hover = row:CreateTexture(nil, "HIGHLIGHT")
  hover:SetAllPoints()
  hover:SetColorTexture(1, 0.7, 0.2, 0.1)
  S.Role(row, "row", { textures = { fill, line, hover } })
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 8, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.name = S.Text(row, "", nil, nil, 400, 14, S.GOLD)
  row.name:SetPoint("TOPLEFT", 42, -4)
  row.name:SetWordWrap(false)
  row.sub = S.Text(row, "", nil, nil, 400, 10, S.DIM)
  row.sub:SetPoint("TOPLEFT", 42, -21)
  row.sub:SetWordWrap(false)
  -- risk as a small colour dot before the sentence
  row.dot = row:CreateTexture(nil, "OVERLAY")
  row.dot:SetSize(7, 7)
  row.dot:SetPoint("TOPLEFT", 33, -9)
  row.dot:Hide()
  row.word = S.Text(row, "", nil, nil, 70, 12, S.GREY)
  row.word:SetPoint("LEFT", 338, 0)
  row.word:SetJustifyH("CENTER")
  row.a = S.Text(row, "", nil, nil, 104, 12, S.WHITE)
  row.a:SetPoint("RIGHT", -124, 4)
  row.a:SetJustifyH("RIGHT")
  row.aLabel = S.Text(row, "", nil, nil, 104, 9, S.DIM)
  row.aLabel:SetPoint("RIGHT", -124, -9)
  row.aLabel:SetJustifyH("RIGHT")
  row.b = S.Text(row, "", nil, nil, 104, 12, S.WHITE)
  row.b:SetPoint("RIGHT", -12, 4)
  row.b:SetJustifyH("RIGHT")
  row.bLabel = S.Text(row, "", nil, nil, 104, 9, S.DIM)
  row.bLabel:SetPoint("RIGHT", -12, -9)
  row.bLabel:SetJustifyH("RIGHT")
  row.done = SmallButton(row, "done", "Done")
  row.done:SetPoint("RIGHT", -8, 0)
  row.later = SmallButton(row, "later", "Later")
  row.later:SetPoint("RIGHT", row.done, "LEFT", -4, 0)
  row.pass = SmallButton(row, "pass", "Pass")
  row.pass:SetPoint("RIGHT", row.later, "LEFT", -4, 0)
  row.again = SmallButton(row, "later", "Show again")
  row.again:SetPoint("RIGHT", -8, 0)
  row.again.icon:SetTexCoord(1, 0, 0, 1)
  -- Keep: never sell this item (next to Pass on post / vendor / hold rows)
  row.keep = SmallButton(row, "keep", "Keep")
  row.keep.icon:SetTexture("Interface\\Buttons\\LockButton-Locked-Up")
  row.keep.icon:SetTexCoord(0.1, 0.9, 0.1, 0.9)
  row.keep:SetPoint("RIGHT", row.pass, "LEFT", -4, 0)
  -- Pin: a map waypoint on the seller
  row.pin = S.NewButton(row, "Pin", nil, nil, 46, nil, 11, SMALL_SIZE)
  row.pin:SetPoint("RIGHT", -8, 0)
  row.pin:Hide()
  row.tick = row:CreateTexture(nil, "OVERLAY")
  row.tick:SetSize(18, 18)
  row.tick:SetPoint("RIGHT", -10, 0)
  row.tick:SetTexture(SMALL.done)
  -- a section that opens a list says so: a small arrow at its right
  row.chevron = row:CreateTexture(nil, "OVERLAY")
  row.chevron:SetSize(14, 14)
  row.chevron:SetPoint("RIGHT", -12, 0)
  row.chevron:SetTexture("Interface\\ChatFrame\\ChatFrameExpandArrow")
  row.chevron:SetAlpha(0.6)
  row:SetScript("OnClick", function(self) if self.model and self.model.onClick then self.model.onClick(self.model) end end)
  row:SetScript("OnEnter", function(self)
    -- the pad's focus at the list's edge: the list follows
    local page = self:GetParent()
    if page and page.rows and self.model then
      if self == page.rows[#page.rows] then UI.Scroll(page, 1) elseif self == page.rows[1] then UI.Scroll(page, -1) end
    end
    self:ShowTip()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)

  -- the row's tooltip (the mouse's, and the pad's focus)
  function row:ShowTip()
    local m = self.model
    if not (m and (m.tip or (m.name and self.name:IsTruncated()))) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(m.name or "", 1, 0.82, 0)
    if m.tip then GameTooltip:AddLine(m.tip, 1, 1, 1, true) end
    GameTooltip:Show()
  end
  -- the pad's X: the row's Done
  row.padDone = function() row.done:Click() end

  function row:Set(m)
    self.model = m
    if not m then self:Hide() return end
    self:Show()
    self.icon:SetShown(m.icon ~= nil)
    if m.icon then self.icon:SetTexture(m.icon) end
    self.name:ClearAllPoints()
    self.name:SetPoint("TOPLEFT", m.icon and 42 or 12, m.sub and -5 or -11)
    self.sub:ClearAllPoints()
    self.sub:SetPoint("TOPLEFT", m.icon and 42 or 12, -20)
    self.name:SetText(m.name or "\226\128\166")
    S.Color(self.name, m.section and S.YELLOW or (m.done and S.DIM) or S.GOLD)
    self.sub:SetText(m.sub or "")
    self.word:SetText(m.word or "")
    S.Color(self.word, m.wordColor or S.GREY)
    self.a:SetText(m.a or ""); self.aLabel:SetText(m.a and m.aLabel or "")
    self.b:SetText(m.b or ""); self.bLabel:SetText(m.b and m.bLabel or "")
    if m.bColor then S.Color(self.b, m.bColor) else S.Color(self.b, S.WHITE) end
    local riskColor = m.risk and L.RiskColor(m.risk)
    self.dot:SetShown(riskColor ~= nil)
    if riskColor then self.dot:SetColorTexture(riskColor[1], riskColor[2], riskColor[3], 0.9) end
    local calls = m.call ~= nil and not m.done
    -- the pad: a label is never focused; X is Done on a call
    self.padSkip = (m.section and not m.onClick) or nil
    self.padX = calls and self.padDone or nil
    self.done:SetShown(calls); self.later:SetShown(calls); self.pass:SetShown(calls)
    -- a Sell-page row with no call still gets Keep, alone at the right
    local keepOnly = not calls and m.call == nil and m.keepable ~= nil
    self.keep:SetShown((calls or keepOnly) and m.keepable ~= nil)
    self.keep:ClearAllPoints()
    if keepOnly then self.keep:SetPoint("RIGHT", -8, 0) else self.keep:SetPoint("RIGHT", self.pass, "LEFT", -4, 0) end
    local pinShown = m.waypoint ~= nil and not calls
    local tickShown = m.done == true and m.again == nil
    self.again:SetShown(m.again ~= nil)
    self.pin:SetShown(pinShown)
    self.tick:SetShown(tickShown)
    -- (a done row with a Pin: the tick sits left of it)
    self.tick:ClearAllPoints()
    if tickShown and pinShown then self.tick:SetPoint("RIGHT", self.pin, "LEFT", -4, 0) else self.tick:SetPoint("RIGHT", -10, 0) end
    self.chevron:SetShown(m.section == true and m.onClick ~= nil and m.b == nil)
    -- what sits at the right edge pushes the numbers left of it
    local side = (calls and ((m.keepable and 4 or 3) * SMALL_SIZE + 2 * 4)) or (keepOnly and SMALL_SIZE)
      or (pinShown and (46 + (tickShown and (4 + 18) or 0))) or (m.again and SMALL_SIZE) or (tickShown and 18) or nil
    -- (the name and its line stop short of the word column)
    self.name:SetWidth(m.word and 290 or 400)
    self.sub:SetWidth(m.word and 290 or 400)
    if side then
      local shift = 8 + side + 10 -- past the buttons
      self.b:ClearAllPoints(); self.b:SetPoint("RIGHT", -shift, 4)
      self.bLabel:ClearAllPoints(); self.bLabel:SetPoint("RIGHT", -shift, -9)
      self.a:ClearAllPoints(); self.a:SetPoint("RIGHT", -(shift + 112), 4)
      self.aLabel:ClearAllPoints(); self.aLabel:SetPoint("RIGHT", -(shift + 112), -9)
    else
      self.b:ClearAllPoints(); self.b:SetPoint("RIGHT", -12, 4)
      self.bLabel:ClearAllPoints(); self.bLabel:SetPoint("RIGHT", -12, -9)
      self.a:ClearAllPoints(); self.a:SetPoint("RIGHT", -124, 4)
      self.aLabel:ClearAllPoints(); self.aLabel:SetPoint("RIGHT", -124, -9)
    end
    self:SetAlpha(m.done and 0.6 or 1)
  end
  row.done:SetScript("OnClick", function() if row.model and row.model.call then UI.CallState(row.model.call, "done") end end)
  row.later:SetScript("OnClick", function() if row.model and row.model.call then UI.CallState(row.model.call, "later") end end)
  row.pass:SetScript("OnClick", function() if row.model and row.model.call then UI.CallState(row.model.call, "pass") end end)
  row.again:SetScript("OnClick", function() if row.model and row.model.again then row.model.again() end end)
  row.keep:SetScript("OnClick", function()
    local m = row.model
    if m and m.keepable then
      G.Keep(m.keepable, true)
      if m.call then G.SetCallState(m.call.call, "pass", { id = m.keepable }) end
      UI.Refresh()
    end
  end)
  row.pin:SetScript("OnClick", function()
    local m = row.model
    if m and m.waypoint then G.Waypoint(m.waypoint, m.pinTitle or m.name) end
  end)
  return row
end

function UI.CallState(call, state)
  G.SetCallState(call.call, state, { id = call.id })
  UI.Refresh()
end

---------------------------------------------------------------------------
-- Pages: a header, the rows, Back / More
---------------------------------------------------------------------------

local function NewPage(def)
  local page = CreateFrame("Frame", nil, content)
  page:SetAllPoints(content)
  page:Hide()
  page.def = def
  page.offset = 0
  local panel = def.panel or 0
  page.panel = panel
  local top = HEADER + 6 + panel * ROW_H
  -- the wheel scrolls the list; the slider is a thin suite-coloured track
  page:EnableMouseWheel(true)
  page:SetScript("OnMouseWheel", function(self, delta) UI.Scroll(self, delta > 0 and -3 or 3) end)
  page.track = page:CreateTexture(nil, "ARTWORK")
  page.track:SetSize(3, (ROWS - panel) * ROW_H - 4)
  page.track:SetPoint("TOPRIGHT", -3, -(top + 2))
  page.track:SetColorTexture(0.68, 0.5, 0.26, 0.2)
  page.thumb = CreateFrame("Button", nil, page)
  page.thumb:SetSize(7, 40)
  page.thumb:SetPoint("TOP", page.track, "TOP", 0, 0)
  page.thumb.tex = page.thumb:CreateTexture(nil, "OVERLAY")
  page.thumb.tex:SetAllPoints()
  page.thumb.tex:SetColorTexture(0.94, 0.86, 0.69, 0.7)
  S.Role(page.thumb, "thumb", { textures = { page.thumb.tex } })
  -- (the drag runs every frame only while the thumb is held; hidden mid-drag, it lets go)
  local function Drag(self)
    local _, y = GetCursorPosition()
    local scale = page:GetEffectiveScale()
    local top = page.track:GetTop()
    local height = page.track:GetHeight()
    if not (top and height and height > 0) then return end
    local frac = math.max(0, math.min(1, (top - y / scale) / height))
    local total = page.view and #(page.view.rows or {}) or 0
    local newOffset = math.floor(frac * math.max(0, total - #page.rows) + 0.5)
    if newOffset ~= page.offset then page.offset = newOffset; UI.Draw(page) end
  end
  local function Release(self) self.dragging = false; self:SetScript("OnUpdate", nil) end
  page.thumb:SetScript("OnMouseDown", function(self) self.dragging = true; self:SetScript("OnUpdate", Drag) end)
  page.thumb:SetScript("OnMouseUp", Release)
  page.thumb:SetScript("OnHide", Release)
  page.showAllButton = S.NewButton(page, "Show all", nil, nil, 120, function()
    page.showAll = not page.showAll
    UI.Refresh()
  end, 11, 22)
  page.showAllButton:SetPoint("BOTTOM", 0, 8)
  page.showAllButton:SetAlpha(0.7)
  page.showAllButton:Hide()
  page.title = S.Heading(page, def.name, 10, -8, (def.key == "today" or def.key == "money") and (W - 350) or (W - 20))
  page.title.rule:SetWidth(W - 20)
  page.noteLine = S.Text(page, "", 14, -27, W - 28, 10, S.DIM)
  page.noteLine:SetWordWrap(false)
  page.right = S.Text(page, "", nil, nil, 300, 11, S.GREY)
  page.right:SetPoint("TOPRIGHT", -12, -8)
  page.right:SetJustifyH("RIGHT")
  page.right:SetWordWrap(false)
  page.rows = {}
  for i = 1, ROWS - panel do page.rows[i] = NewRow(page, i, panel) end
  page.empty = S.Note(page, 20, -(top + 24), W - 40, 2, 14, S.GREY)
  page.empty:SetJustifyH("CENTER")
  page.action = S.Primary(S.NewButton(page, "Scan", nil, nil, 120, nil, 13, 30))
  page.action:SetPoint("TOP", page.empty, "BOTTOM", 0, -10)
  page.action:Hide()
  page.back = S.NewButton(page, "Back", 10, -(H - 30), 90, function() UI.Back(page) end, 12, 26)
  -- (no paging: the wheel, the slider and the pad's focus move the list)
  -- the bottom line: ages and the day's gain, where a mode control leaves no room at the top
  page.status = S.Text(page, "", nil, nil, 320, 10, S.DIM)
  page.status:SetPoint("BOTTOMLEFT", 14, 12)
  page.status:SetWordWrap(false)
  page.stack = {}
  return page
end

-- A view: { title, rows = { models }, empty = "text", action = { label, fn },
-- right = "text" (top right), status = "text" (bottom left) }
-- Scroll the list by n rows; the position survives refreshes.
function UI.Scroll(page, n)
  local total = page.view and #(page.view.rows or {}) or 0
  local maxOffset = math.max(0, total - #page.rows)
  local offset = math.max(0, math.min(maxOffset, (page.offset or 0) + n))
  if offset ~= page.offset then
    page.offset = offset
    UI.Draw(page)
  end
end

-- The page fades in when the player moves (a tab, a sub-list, a page), not
-- when its numbers refresh behind him. A new view starts at the top; a
-- refresh of the same view keeps the scroll position.
function UI.Show(page, view, push, animate)
  if push and page.view then
    page.view.offset = page.offset
    table.insert(page.stack, page.view)
  end
  -- (Today's and Money's titles carry live numbers: their key names them)
  local same = page.view and view and (page.view.key or page.view.title) == (view.key or view.title) and not push
  page.view = view
  if not same then page.offset = view.offset or 0 end
  UI.Draw(page, animate or push)
  -- (a new view: the pad's focus starts on it)
  if UI.pad and not same then UI.pad:Rescope() end
end

function UI.Back(page)
  local previous = table.remove(page.stack)
  if previous then
    -- a view that rebuilds itself comes back with today's numbers
    if previous.rebuild then
      local offset = previous.offset
      previous = previous.rebuild()
      previous.offset = offset
    end
    page.view = previous
    page.offset = previous.offset or 0
    UI.Draw(page, true)
    if UI.pad then UI.pad:Rescope() end
  end
end

function UI.Draw(page, animate)
  local view = page.view or { rows = {} }
  page.title:SetText(view.title or page.def.name)
  page.right:SetText(view.right or "")
  page.noteLine:SetText(view.note or "")
  page.status:SetText(view.status or "")
  page.status:ClearAllPoints()
  page.status:SetPoint("BOTTOMLEFT", #page.stack > 0 and 110 or 14, 12)
  local all = view.rows or {}
  local total = #all
  local shown = #page.rows
  local maxOffset = math.max(0, total - shown)
  page.offset = math.max(0, math.min(page.offset or 0, maxOffset))
  for i, row in ipairs(page.rows) do row:Set(all[page.offset + i]) end
  local none = total == 0
  page.empty:SetShown(none)
  page.empty:SetText(none and (view.empty or "Nothing") or "")
  if none and view.action then
    page.action.label:SetText(view.action.label)
    page.action:SetScript("OnClick", view.action.fn)
    page.action:Show()
  else
    page.action:Hide()
  end
  page.back:SetShown(#page.stack > 0)
  local scrolls = total > shown
  page.track:SetShown(scrolls)
  page.thumb:SetShown(scrolls)
  if scrolls then
    local trackH = page.track:GetHeight()
    local thumbH = math.max(24, trackH * shown / total)
    page.thumb:SetHeight(thumbH)
    page.thumb:ClearAllPoints()
    page.thumb:SetPoint("TOP", page.track, "TOP", 0, -((trackH - thumbH) * (page.offset / maxOffset)))
  end
  -- the dim footer: what the rules hid, for when he is curious
  local hidden = page.hidden or 0
  if #page.stack == 0 and (hidden > 0 or page.showAll) then
    page.showAllButton.label:SetText(page.showAll and "Show less" or ("Show all (" .. hidden .. ")"))
    page.showAllButton:Show()
  else
    page.showAllButton:Hide()
  end
  -- (an extra its page put away, tmgOff, stays hidden)
  for _, extra in ipairs(page.extras or {}) do extra:SetShown(#page.stack == 0 and not extra.tmgOff) end
  if animate then S.FadeIn(page, 0.1) end
  if UI.pad then UI.pad:Refresh() end
end

---------------------------------------------------------------------------
-- Row models (the one place lists become rows)
---------------------------------------------------------------------------

local WORD_COLORS = { Sure = S.GREEN, Likely = { 0.94, 0.75, 0.38 }, Post = S.GREEN, Repost = S.GREEN, Hold = { 0.94, 0.75, 0.38 }, Vendor = S.GREY, Make = S.GREEN, Wait = { 0.94, 0.75, 0.38 }, Skip = S.DIM, DE = { 0.78, 0.61, 1 }, Fast = S.GREEN, Slow = { 0.94, 0.75, 0.38 }, ["?"] = S.DIM }

local function ItemIcon(itemID, fallback)
  return G.ItemIcon(itemID) or fallback or ICONS .. "INV_Misc_QuestionMark"
end

local function Open(name)
  return function() G.Search(name) end
end

local function SellsWord(level)
  local word = L.SellsWord(level)
  return word, WORD_COLORS[word]
end

-- What a call row's press does (0.15.0: the row acts, no detour): a post
-- posts that item at the house, a craft sends its batch's mats to
-- Mastercraft, a vendor call sells at the merchant, a hold needs no press;
-- the rest search the house or pin the seller. A buy row is Buy's
-- press-twice (UI.BuyRow).
local function CallAction(call)
  local act = call.act or L.ADVICE_ACTS[call.key] or "buy"
  if act == "hold" then return nil end
  if act == "post" and call.id then
    return function()
      if G.AHOpen() then
        G.Sell.PostPress(call.id)
        G.Sell.Refresh()
        UI.Refresh()
      elseif G.DoCall(call) == "ah" then
        G.Print("Open the auction house")
      end
    end
  end
  if act == "craft" and type(call.craft) == "table" then
    return function()
      local r = call.craft
      local n = (tonumber(call.qty) or 0) > 0 and call.qty or (r.signal == "Make" and r.crafts) or 1
      if not G.TrackCraft(r.recipe, n, r.picks) then G.DoCall(call) end
    end
  end
  if act == "vendor" and G.Sell.MerchantOpen() then
    return function() G.Sell.VendorPress(call.id); G.Sell.Refresh(); UI.Refresh() end
  end
  return function() if G.DoCall(call) == "ah" then G.Print("Open the auction house") end end
end

-- A call: "Buy 20 · Market thin" with the price in its own column and
-- Done / Later / Pass.
-- One sentence per call, one small grey line (where, else why), one gain.
-- Exact prices and the forecast's odds live in the tooltip. A flip's gain is
-- in its sentence ("Buy 10 Iron Bar ≤ 9s → sell ~14s by Fri · +40s").
local function CallModel(call)
  local itemName = call.id and G.ItemName(call.id) or nil
  local item = call.id and P.DataItem(call.id)
  local fc = L.Forecast(item)
  local name = L.Sentence(call, itemName or call.name or (call.recipe and tostring(call.recipe)), fc)
  local whereText, point = G.Where(call)
  local sub = whereText
  if sub and point then sub = sub .. "  \194\183  Pin" end
  if type(call.items) == "table" and #call.items > 1 then
    local names = {}
    for _, it in ipairs(call.items) do
      local n = it.remaining or it.qty
      if (n or 1) > 0 then
        table.insert(names, ((n and n > 1) and (n .. " ") or "") .. (it.name or (it.id and G.ItemName(it.id)) or "?") .. (it.price and (" " .. L.RoundMoney(it.price)) or "")
          .. (it.capped and (" (only " .. n .. " left)") or ""))
      end
    end
    call.itemList = table.concat(names, "\n")
  end
  if not sub then
    local note = call.note
    if note == "If you have" and (call.act == "post" or call.act == "hold") then note = nil end
    sub = call.why or note
  end
  local tipParts = {}
  if call.price then table.insert(tipParts, (call.act == "buy" and "Max " or "Price ") .. L.Money(call.price)) end
  if call.have then table.insert(tipParts, "Have " .. call.have) end
  if call.listed then table.insert(tipParts, call.listed .. " listed under the max" .. (call.tierUnit and (" \194\183 avg " .. L.Money(call.tierUnit)) or "")) end
  local flipNote = L.FlipNote(call, fc)
  if flipNote then table.insert(tipParts, flipNote) end
  if call.note and call.note ~= sub then table.insert(tipParts, call.note) end
  if call.why and call.why ~= sub then table.insert(tipParts, call.why) end
  if call.itemList then table.insert(tipParts, call.itemList) end
  -- a live-repriced row says so, small and dim
  if call.live then
    local live = G.LiveText(call.liveAt) or "live"
    sub = (sub and (sub .. "  ") or "") .. "|cff808080" .. live:lower() .. "|r"
    if call.analyserPrice then table.insert(tipParts, "Analyser " .. L.Money(call.analyserPrice)) end
  end
  local sellable = call.id and (call.act == "post" or call.act == "vendor" or call.act == "hold")
  local flip = L.IsFlip(call)
  return {
    icon = (call.key == "farm" and (not call.id or call.id == 0) and L.FarmIcon(call)) or (call.id and call.id ~= 0 and ItemIcon(call.id)) or (call.key == "farm" and L.FarmIcon(call)) or (call.act == "visit" and ICONS .. "INV_Misc_Coin_17") or ICONS .. "INV_Misc_Note_01",
    name = name, sub = sub, risk = call.risk or (item and item.risk),
    b = (call.gain and not flip) and L.RoundGain(call.gain) or nil, bLabel = call.key == "farm" and "Per hour" or "Gain", bColor = S.GREEN,
    call = call, done = call.done ~= nil, keepable = sellable and call.id or nil,
    word = call.done ~= nil and "Done" or nil, wordColor = S.DIM,
    waypoint = point, pinTitle = whereText,
    onClick = CallAction(call),
    tip = #tipParts > 0 and table.concat(tipParts, "  \194\183  ") or nil,
  }
end

local function DealModel(deal)
  local word, color = SellsWord(deal.sells)
  -- the name at render time: the scan ran before the client had it
  local name = G.ItemName(deal.id, deal.suffix) or deal.name
  deal.name = name
  return {
    icon = ItemIcon(deal.id), name = name,
    sub = math.floor(deal.off * 100 + 0.5) .. "% under usual  \194\183  " .. deal.units .. " listed  \194\183  " .. L.Gain(deal.gain) .. " each",
    word = word, wordColor = color,
    a = L.MoneyColor(deal.now), aLabel = "Now", b = L.MoneyColor(deal.usual), bLabel = "Usual",
    onClick = Open(deal.name),
  }
end

-- A bag item judged: its count, the craft word, the analyser's why. An item
-- under an open hold call carries the call, so it can be put off or passed.
local function BagModelKeepable(row) return (row.word == "Post" or row.word == "Vendor" or row.word == "Hold") and not row.keep and row.id or nil end
local function BagModel(row)
  local sub = row.count .. " in bags"
  if row.craft then sub = sub .. "  \194\183  " .. row.craft end
  if row.note then sub = sub .. "  \194\183  " .. row.note end
  local word, color = SellsWord(row.sells)
  return {
    keepable = BagModelKeepable(row),
    icon = row.icon, name = row.suffix and (row.name .. " " .. row.suffix) or row.name, sub = sub,
    word = row.held and "Flip" or row.word, wordColor = WORD_COLORS[row.word] or S.GREY,
    a = row.now and L.MoneyColor(row.now) or nil, aLabel = "Now", b = row.usual and L.MoneyColor(row.usual) or nil, bLabel = "Usual",
    onClick = Open(row.suffix and (row.name .. " " .. row.suffix) or row.name), tip = word ~= "?" and ("Sells " .. word:lower()) or nil,
    call = row.call, id = row.id,
  }
end

local TIMES = "\195\151" -- ×

-- The recipe's reagents in the tooltip: "Mithril Bar ×2 · buy below 9s".
local function MatLines(r)
  local lines = {}
  for _, m in ipairs(r and r.mats or {}) do
    local line = (G.ItemName(m.id) or "?") .. " " .. TIMES .. m.q
    if m.source == "vendor" then line = line .. " \194\183 vendor"
    elseif m.max then line = line .. " \194\183 buy below " .. (m.max > 0 and L.Money(m.max) or "never") end
    table.insert(lines, "|cff808080" .. line .. "|r")
  end
  return table.concat(lines, "\n")
end

-- "Craft Mithril Spurs ×3" (a Make: the batch the house takes) with the
-- reason as the word (Make, DE, Vendor, Slow seller...); the numbers explain
-- themselves in the tooltip: cost each (the batch's prices), sells for,
-- sells ~N/day, each reagent's buy-below.
local function RecipeModel(r)
  local crafts = (r.signal == "Make" and (r.crafts or 1) > 1) and (" " .. TIMES .. r.crafts) or ""
  local name = (r.signal == "Skill-up" and "Skill-up: " or "Craft ") .. (r.name or "?") .. crafts
  if r.who then name = name .. "  |cff808080" .. r.who .. "|r" end
  local word = r.reason or r.signal
  local color = WORD_COLORS[word] or WORD_COLORS[r.signal] or S.GREY
  if r.signal == "Skill-up" then color = { 0.6, 0.9, 0.7 } end
  local sub = G.LiveText(r.liveAt)
  if r.cd then sub = sub and (sub .. "  \194\183  " .. r.cd) or r.cd end
  local perDay = r.perDay and (r.perDay >= 1 and string.format("~%.0f/day", r.perDay) or string.format("~%.1f/day", r.perDay)) or nil
  local tip = "Cost " .. L.Money(r.cost) .. (r.liveAt and " (live)" or "") .. "\n"
    .. "Sells for " .. (r.sells and L.Money(r.sells) or "?") .. (r.unit and r.sellsLevel and " (realised)" or "") .. "\n"
    .. "Sells " .. (perDay or (r.sellsLevel and L.SellsWord(r.sellsLevel):lower() or "?"))
  if r.via == "vendor" or r.via == "de" then tip = tip .. "\n" .. (r.via == "de" and "DE " or "Vendor ") .. L.Money(r.net) end
  local mats = MatLines(r)
  if mats ~= "" then tip = tip .. "\n" .. mats end
  local batch = r.signal == "Make" and r.crafts or 1
  return {
    icon = r.icon or ItemIcon(r.out), name = name, sub = sub, word = word, wordColor = color,
    b = r.profit and L.RoundGain(r.profit) or nil, bLabel = "Profit", bColor = r.profit and (r.profit > 0 and S.GREEN or S.RED) or S.WHITE,
    -- a click puts its mats in Mastercraft's tracker (the batch, less what the
    -- account holds); at the house it still searches the item
    onClick = function()
      local tracked = G.TrackCraft(r.recipe, batch, r.picks)
      if G.AHOpen() or not tracked then G.Search(G.ItemName(r.out)) end
    end,
    tip = tip .. (_G.MastercraftDB and "\n|cff808080Click: track mats|r" or ""),
  }
end

-- Level Up: "Blacksmithing 212 · Mithril Spurs ×12" and the cost of a point
-- (the word "+profit" when the batch pays for itself). A click tracks the batch.
local LEVEL_WORDS = { [0] = "Orange", [1] = "Yellow", [2] = "Green" }
local LEVEL_COLORS = { [0] = { 1, 0.5, 0.25 }, [1] = { 1, 0.9, 0.2 }, [2] = { 0.25, 0.75, 0.25 } }
local function LevelModel(lv)
  local best = lv.best
  local recipe = best.recipe
  local tip = string.format("%.0f%% a point", best.chance * 100) .. "\n"
    .. "Batch " .. (best.profit >= 0 and L.RoundGain(best.profit) or L.RoundMoney(-best.profit)) .. "\n" .. MatLines(best.result)
  local second = lv.all[2]
  if second then
    tip = tip .. "\n|cff808080Next best: " .. (second.name or "?") .. " " .. (second.perPoint <= 0 and "+profit" or L.RoundMoney(second.perPoint)) .. "|r"
  end
  return {
    icon = recipe.icon or ItemIcon(recipe.out),
    name = lv.profession .. " " .. lv.skill .. "  \194\183  " .. (best.name or "?") .. " " .. TIMES .. best.n,
    sub = lv.max and ("Cap " .. lv.max) or nil,
    word = best.pays and "+profit" or LEVEL_WORDS[best.diff], wordColor = best.pays and S.GREEN or LEVEL_COLORS[best.diff] or S.GREY,
    b = best.pays and L.RoundGain(best.profit) or L.RoundMoney(best.perPoint), bLabel = best.pays and "Batch" or "Per point",
    bColor = best.pays and S.GREEN or S.WHITE,
    onClick = function()
      local tracked = G.TrackCraft(recipe, best.n, best.result.picks)
      if G.AHOpen() or not tracked then G.Search(G.ItemName(recipe.out)) end
    end,
    tip = tip .. (_G.MastercraftDB and "\n|cff808080Click: track mats|r" or ""),
  }
end

local function VisitModel(v)
  return {
    icon = ICONS .. "INV_Misc_Coin_17", name = "Visit " .. v.name, sub = v.zone .. "  \194\183  " .. v.why,
    b = L.RoundGain(v.gain), bLabel = "Gain", bColor = S.GREEN, done = v.done,
    word = v.done and "Visited" or nil, wordColor = S.DIM,
    waypoint = v.map and v.x and v.y and { map = v.map, x = v.x * 100, y = v.y * 100 } or nil, pinTitle = v.name,
    onClick = function()
      G.MarkVisited(v.npcID, not v.done)
      UI.Refresh()
    end,
    tip = v.x and string.format("%.0f, %.0f", v.x * 100, v.y * 100) or nil,
  }
end

local function Section(label, n, fn, sub)
  return { name = label .. (n and ("  " .. n) or ""), sub = sub, section = true, onClick = fn, icon = nil }
end

---------------------------------------------------------------------------
-- Today: the call sheet
---------------------------------------------------------------------------

-- "Best Iron Ore 7g 39s · Calls 3h · Prices 2h": the session's best sale,
-- the analyser's age, the price source's age (the day's gain is the line's
-- own name).
local function Right()
  local data = P.Data()
  local text = P.SourceText()
  if data then text = "Calls " .. L.AgeText(data.age) .. "  \194\183  " .. text end
  local best = G.BestSale()
  if best then
    local name = G.ItemName(best.item)
    if name then text = "Best " .. name .. " " .. L.RoundMoney(best.net) .. "  \194\183  " .. text end
  end
  return text
end

-- The empty line and its button when there are no prices yet: the one next
-- step is the auction house, then a scan.
local function ScanEmpty(withPrices)
  if P.Source() then return withPrices, nil end
  if G.AHOpen() then return "Scan first", { label = "Scan", fn = G.StartScan } end
  return "Open the auction house", nil
end

-- "2 open · 1 done · 1 passed": the day's calls by outcome, zeros left out.
local function DayCounts()
  local groups = G.DayCalls()
  local parts = {}
  for _, g in ipairs(L.GROUPS) do
    if #groups[g] > 0 then table.insert(parts, #groups[g] .. " " .. L.GROUP_LABELS[g]:lower()) end
  end
  return #parts > 0 and table.concat(parts, "  \194\183  ") or nil
end

-- A bought flip: "Iron Bar ×10 · Holding · sell Fri" until its sell call
-- arrives; the live status word when it is due (Sell now, Late, Below floor).
local function HoldingModel(h)
  local word, left, fc, live
  if h.id then word, left, fc, live = G.HoldStatus(h.id) end
  local name = (h.id and G.ItemName(h.id) or h.call) .. ((h.qty or 1) > 1 and (" " .. TIMES .. h.qty) or "")
  name = name .. "  \194\183  " .. L.HoldingText({ sellBy = h.sellBy or (fc and fc.by) })
  local target = h.sellAt or (fc and fc.target)
  local sub = "Paid " .. L.RoundMoney(h.paid)
  if target then sub = sub .. " \226\134\146 ~" .. L.RoundMoney(target * (h.qty or 1)) end
  if left then sub = sub .. "  \194\183  " .. (left >= 0 and (left .. " days left") or "past due") end
  local urgent = word == "Sell now" or word == "Late" or (word and word:find("floor", 1, true))
  return { icon = ItemIcon(h.id), name = name, sub = sub, word = urgent and word or nil, wordColor = S.GREEN,
    b = live and L.RoundMoney(live) or nil, bLabel = "Now", onClick = h.id and Open(G.ItemName(h.id)) or nil,
    tip = "Paid " .. L.Money(h.paid) .. (target and ("  \194\183  target " .. L.Money(target)) or "") }
end

---------------------------------------------------------------------------
-- Next: one press on top of Today that does the top call he can carry out
-- where he stands (Next.lua, L.NextPick); the presses are Sell's and Buy's
-- own, called from this button's OnClick (a hardware event), one action a press.
---------------------------------------------------------------------------

-- The pick and the press live in Next.lua (G.Next), so the press harness
-- can drive them; the button's OnClick is the press.
function UI.NextPick(plan, mine) return G.Next.Pick(plan, mine) end
function UI.NextPress()
  G.Next.Press()
  UI.Refresh()
end

-- The button's words and state; the pad starts on it while it can act.
local function NextBar(page, plan, mine)
  local button = page.next
  if not button then return end
  local pick = UI.NextPick(plan, mine)
  button.label:SetText(pick.label)
  -- (a press waiting on the house, "Checking…", stays enabled and dimmed, so
  -- the pad's focus never leaves it between two presses)
  local idle = pick.kind == "none" or pick.kind == "combat" or (pick.kind == "go" and not pick.ready)
  button:SetEnabled(not idle)
  button:SetAlpha(pick.ready and 1 or 0.6)
  page.bar = page.bar or {}
  page.bar.first = (not idle) and button or nil
  return pick
end

-- Today, the home, in the order he works: Next on top; Do now (posts, buys,
-- crafts: each row acts), one Sell line and one Buy line for the rest of
-- those pages; Flips (the calls as one line each, the bought ones held, the
-- skipped ones' proof); Hold; Later; one money line.
-- Kept items, each with Show again (a sub-list that follows its own presses).
local function KeptView()
  local list = {}
  for _, id in ipairs(G.KeptList()) do
    table.insert(list, { icon = ItemIcon(id), name = G.ItemName(id) or ("#" .. id),
      again = function() G.Keep(id, false); UI.Refresh() end })
  end
  return { title = "Kept", rows = list, empty = "Nothing kept", rebuild = KeptView }
end

function UI.TodayView(page)
  local rows = {}
  local data = P.Data()
  local advice = data and data.advice
  local mine, others = G.Calls()
  local groups = L.TodayGroups(mine)
  -- at the house: stock into gold first (posts), then buys, then the rest
  if G.AHOpen() then groups.now = L.AHOrder(groups.now) end
  local shadowLine = L.ShadowLine(type(advice) == "table" and advice.shadow or nil)
  local notes = {}
  for _, note in ipairs(L.Notes(advice)) do
    -- (the skipped-flips note is a row of its own under Flips)
    if (G.Mode() == 3 or not note:lower():match("g/h")) and not (shadowLine and L.IsShadowNote(note)) then table.insert(notes, note) end
  end
  if type(advice) == "table" and type(advice.events) == "table" and #notes < 3 then
    for _, ev in ipairs(advice.events) do
      if type(ev) == "table" and type(ev.days) == "number" and ev.days <= 5 and ev.calls and ev.calls > 0 then
        table.insert(notes, ev.name .. " in " .. ev.days .. "d \194\183 " .. ev.calls .. " plays")
        break
      end
    end
  end
  page.hidden = G.hiddenCrafts or 0
  local plan = G.Sell.Plan()
  NextBar(page, plan, mine)
  -- the rest of Sell and Buy (the bag's posts, deals) as one line each; the calls are rows here
  local sellN, sellGain = G.Sell.Summary(plan)
  local buyN, buyGain = G.Buy.Summary(true)
  -- the kinds he ignores (quiet) fold into one "N more" line at the end
  local quiet
  groups.now, quiet = L.SplitQuiet(groups.now)
  local quietHolding, quietLater
  groups.holding, quietHolding = L.SplitQuiet(groups.holding)
  groups.later, quietLater = L.SplitQuiet(groups.later)
  for _, list in ipairs({ quietHolding, quietLater }) do for _, call in ipairs(list) do table.insert(quiet, call) end end
  local now, flips = {}, {}
  for _, call in ipairs(groups.now) do
    if L.IsFlip(call) then
      -- a bought flip shows under Flips as held, not as a done call
      if call.done == nil then table.insert(flips, call) end
    else
      table.insert(now, call)
    end
  end
  local function CallRow(call)
    local m = CallModel(call)
    local act = call.act or L.ADVICE_ACTS[call.key]
    if act == "buy" and call.done == nil then
      local target = G.Buy.TargetFor(call)
      if target then m = UI.BuyRow(m, target) end
    end
    return m
  end
  if #now > 0 or sellN > 0 or buyN > 0 then
    table.insert(rows, Section("Do now", #now + (sellN > 0 and 1 or 0) + (buyN > 0 and 1 or 0)))
    local doneRows = {}
    for _, call in ipairs(now) do
      if call.done ~= nil then table.insert(doneRows, CallModel(call)) else table.insert(rows, CallRow(call)) end
    end
    for _, m in ipairs(doneRows) do table.insert(rows, m) end
    if sellN > 0 then
      table.insert(rows, Section("Sell " .. sellN .. "  \194\183  " .. L.RoundGain(sellGain), nil, function() UI.Select("sell") end))
    end
    if buyN > 0 then
      table.insert(rows, Section("Buy " .. buyN .. "  \194\183  " .. L.RoundGain(buyGain), nil, function() UI.Select("buy") end))
    end
  end
  -- Flips: the calls, the ones bought and held, the skipped ones on paper
  local holding = L.Holding(G.db.calls)
  if #flips > 0 or #holding > 0 or shadowLine then
    table.insert(rows, Section("Flips", #flips > 0 and #flips or nil))
    for _, call in ipairs(flips) do table.insert(rows, CallRow(call)) end
    if #flips == 0 then table.insert(rows, { name = "None now", section = true }) end
    for _, h in ipairs(holding) do table.insert(rows, HoldingModel(h)) end
    if shadowLine then
      local best = advice.shadow.best
      table.insert(rows, { icon = ICONS .. "INV_Misc_PocketWatch_01", name = shadowLine,
        sub = type(best) == "table" and best.name and ("Best " .. best.name .. " " .. L.RoundGain(tonumber(best.gold) or 0)) or nil,
        onClick = function() UI.Show(page, UI.DayView(page), true) end, tip = "Followed on paper, 7 days" })
    end
  end
  if #groups.holding > 0 then
    table.insert(rows, Section("Hold", #groups.holding))
    for _, call in ipairs(groups.holding) do table.insert(rows, CallModel(call)) end
  end
  if #groups.later > 0 then
    local nearCalls, farCalls = L.SplitByZone(groups.later, G.me.zone)
    table.insert(rows, Section("Later", #groups.later))
    for _, call in ipairs(nearCalls) do table.insert(rows, CallModel(call)) end
    if #farCalls > 0 then
      table.insert(rows, Section("Elsewhere", #farCalls, function()
        local list = {}
        for _, call in ipairs(farCalls) do table.insert(list, CallModel(call)) end
        UI.Show(page, { title = "Elsewhere", rows = list }, true)
      end))
    end
  end
  if #others > 0 then
    table.insert(rows, Section("Other chars", #others, function()
      local list = {}
      for _, call in ipairs(others) do
        local m = CallModel(call)
        m.sub = (call.who or "") .. (m.sub and ("  \194\183  " .. m.sub) or "")
        table.insert(list, m)
      end
      UI.Show(page, { title = "Other chars", rows = list }, true)
    end))
  end
  -- quiet calls that are no buy (those are on Buy's page)
  local folded = {}
  for _, call in ipairs(quiet) do
    if not (call.act == "buy" or call.key == "buy") then table.insert(folded, call) end
  end
  if #folded > 0 then
    table.insert(rows, Section(#folded .. " more", nil, function()
      local list = {}
      for _, call in ipairs(folded) do table.insert(list, CallModel(call)) end
      UI.Show(page, { title = #folded .. " more", rows = list }, true)
    end))
  end
  -- one money line + capital deployment
  local gain = L.SessionGain(G.session.startMoney, GetMoney())
  local moneyText = (gain and gain ~= 0) and (L.RoundGain(gain) .. " today") or "Money"
  local cap = L.CapitalWorking(GetMoney(), holding, G.AuctionsValue and G.AuctionsValue() or 0)
  table.insert(rows, Section(moneyText, nil, function() UI.Select("money") end, cap and cap.label or Right()))
  local kept = G.KeptList()
  if #kept > 0 then
    table.insert(rows, Section("Kept", #kept, function() UI.Show(page, KeptView(), true) end, "Never sold"))
  end
  table.insert(rows, Section("Today's calls", nil, function() UI.Show(page, UI.DayView(page), true) end))
  local empty, action = ScanEmpty("Nothing to do")
  return { key = "today", title = G.Brief() or "Today", rows = rows, empty = empty, action = action,
    note = #notes > 0 and table.concat(notes, "  \194\183  ") or nil,
    rebuild = function() return UI.TodayView(page) end }
end

---------------------------------------------------------------------------
-- Sell: what to do with his stuff. Post (the bag's posts at the live price),
-- Undercut (his auctions someone lists under), Vendor, Hold, Mail; one bar
-- of presses under the rows (Post, Skip, Repost, Collect, Sell), each one
-- action per press (Sell.lua).
---------------------------------------------------------------------------

local function PostModel(r)
  local parts = { r.qty .. " in bags" }
  if r.manual then table.insert(parts, "In the AH") elseif r.why then table.insert(parts, r.why) end
  if r.hours and r.word == "Post" then table.insert(parts, r.hours .. " h") end
  local tip = {}
  if r.low then table.insert(tip, "Lowest " .. L.Money(r.low)) end
  if r.floor then table.insert(tip, "Floor " .. L.Money(r.floor)) end
  if r.deposit and r.deposit > 0 then table.insert(tip, "Deposit ~" .. L.Money(r.deposit)) end
  return {
    icon = r.icon or ItemIcon(r.id), name = r.name, sub = table.concat(parts, "  \194\183  "),
    word = r.word, wordColor = WORD_COLORS[r.word] or S.DIM,
    a = r.price and L.MoneyColor(r.price) or nil, aLabel = "Each",
    b = r.gain and L.RoundGain(r.gain) or nil, bLabel = "Gain", bColor = S.GREEN,
    keepable = r.id and (r.word == "Post" or r.word == "Hold" or r.word == "Vendor") and not r.manual and r.id or nil,
    onClick = Open(r.name), tip = #tip > 0 and table.concat(tip, "\n") or nil,
  }
end

local function UndercutModel(u)
  local name = G.ItemName(u.item) or ("#" .. u.item)
  local cost = G.Sell.CancelCost(u.id)
  return {
    icon = ItemIcon(u.item), name = G.Sell.Lot(name, u.qty),
    sub = "Lowest " .. L.RoundMoney(u.low) .. (cost and ("  \194\183  fee " .. L.RoundMoney(cost)) or ""),
    word = u.word, wordColor = WORD_COLORS[u.word] or S.DIM,
    a = L.MoneyColor(u.unit), aLabel = "Yours", b = L.MoneyColor(u.low), bLabel = "Lowest",
    onClick = Open(name),
  }
end

local function VendorModel(v)
  return {
    icon = v.icon or ItemIcon(v.id), name = v.name, sub = v.qty .. " in bags" .. (v.why and ("  \194\183  " .. v.why) or ""),
    word = "Vendor", wordColor = WORD_COLORS.Vendor, b = L.MoneyColor(v.value), bLabel = "Vendor", onClick = Open(v.name),
    keepable = v.id,
  }
end

-- What waits in the mail: live at the mailbox; elsewhere the items seen
-- there and the sales heard since.
local function MailModel()
  local SL = G.Sell
  if SL.MailOpen() then
    local n, money, items = L.MailSummary(SL.Inbox())
    if n == 0 then return nil end
    return { icon = ICONS .. "INV_Letter_15", name = "Mail " .. n, sub = items .. (items == 1 and " item" or " items"),
      b = money > 0 and L.MoneyColor(money) or nil, bLabel = "Gold" }
  end
  local items = 0
  for _, n in pairs(G.me and G.me.inventory.mail or {}) do if type(n) == "number" then items = items + n end end
  local heardN, heardSum = SL.Heard()
  if items == 0 and heardN == 0 then return nil end
  return { icon = ICONS .. "INV_Letter_15", name = "Mail", sub = items .. (items == 1 and " item" or " items") .. (heardN > 0 and ("  \194\183  " .. heardN .. " sold") or ""),
    b = heardN > 0 and ("~" .. L.MoneyColor(heardSum)) or nil, bLabel = "Gold" }
end

-- The bar under the rows: the presses this place allows, centred.
local function SellBar(page, plan)
  local bar, SL = page.bar, G.Sell
  local st = SL.state
  local ah, fighting = G.AHOpen(), InCombatLockdown and InCombatLockdown()
  local shown = {}
  local queue = SL.Queue(plan)
  local label, ready
  if fighting then label, ready = "In combat", false
  elseif not ah then label, ready = "Open the AH", false
  elseif #queue == 0 then label, ready = SL.PostedCount() > 0 and ("Posted " .. SL.PostedCount()) or "Nothing to post", false
  elseif SL.note == "Wait" then label, ready = "Wait", true
  else
    local head = queue[1]
    local priced = G.FreshTier(head.id) and not head.est
    -- (posts the house acknowledged, and the ones in flight)
    local posted = SL.PostedCount()
    label = "Post " .. (posted + 1) .. "/" .. (posted + #queue) .. "  \194\183  " .. SL.Lot(head.name, head.postQty)
      .. "  \194\183  " .. (priced and L.RoundMoney(head.price) or "\226\128\166")
    ready = true
  end
  bar.post.label:SetText(label)
  bar.post:SetEnabled(ready)
  table.insert(shown, bar.post)
  if ah and #queue > 0 and not fighting then table.insert(shown, bar.skip) end
  local reposts = ah and SL.Reposts(plan) or {}
  if #reposts > 0 and not fighting then
    local u = reposts[1]
    local cost = SL.CancelCost(u.id)
    bar.repost.label:SetText("Repost " .. (st.reposted + 1) .. "/" .. (st.reposted + #reposts) .. "  \194\183  "
      .. SL.Lot(G.ItemName(u.item) or "?", u.qty) .. (cost and ("  \194\183  fee " .. L.RoundMoney(cost)) or ""))
    table.insert(shown, bar.repost)
  end
  if SL.MailOpen() and not fighting then
    local mailLabel, mailReady = SL.MailLabel()
    if mailLabel then
      bar.collect.label:SetText(mailLabel)
      bar.collect:SetEnabled(mailReady ~= false)
      table.insert(shown, bar.collect)
    end
  end
  if SL.MerchantOpen() and not fighting then
    local vendorLabel = SL.VendorLabel(plan)
    if vendorLabel then
      bar.vendor.label:SetText(vendorLabel)
      table.insert(shown, bar.vendor)
    end
  end
  for _, b in ipairs(bar.all) do b:Hide() end
  local width = -8
  for _, b in ipairs(shown) do width = width + b:GetWidth() + 8 end
  local x = math.floor((W - width) / 2)
  for _, b in ipairs(shown) do
    b:ClearAllPoints()
    b:SetPoint("TOPLEFT", x, -(HEADER + 6 + ROWS * ROW_H + 4))
    b:Show()
    x = x + b:GetWidth() + 8
  end
  -- the pad starts on the first press this place allows (A, A, A posts the queue)
  bar.first = nil
  for _, b in ipairs(shown) do if b:IsEnabled() then bar.first = b break end end
end

function UI.SellView(page)
  page = page or pages.sell
  local plan = G.Sell.Plan(page.showAll)
  page.hidden = plan.hidden
  local rows = {}
  if #plan.posts > 0 then
    table.insert(rows, Section("Post", #plan.posts))
    for _, r in ipairs(plan.posts) do table.insert(rows, PostModel(r)) end
  end
  if #plan.undercuts > 0 then
    table.insert(rows, Section("Undercut", #plan.undercuts))
    for _, u in ipairs(plan.undercuts) do table.insert(rows, UndercutModel(u)) end
  end
  if #plan.vendor > 0 then
    local total = 0
    for _, v in ipairs(plan.vendor) do total = total + v.value end
    table.insert(rows, Section("Vendor", #plan.vendor, nil, L.RoundMoney(total)))
    for _, v in ipairs(plan.vendor) do table.insert(rows, VendorModel(v)) end
  end
  if #plan.holds > 0 then
    table.insert(rows, Section("Hold", #plan.holds))
    for _, row in ipairs(plan.holds) do table.insert(rows, BagModel(row)) end
  end
  local mail = MailModel()
  if mail then table.insert(rows, mail) end
  SellBar(page, plan)
  local receipt = G.Sell.state.receipt
  local note = receipt and ((receipt.ok and "" or "|cffff7060") .. receipt.text .. (receipt.ok and "" or "|r")) or nil
  local empty, action = ScanEmpty("Nothing to sell")
  return { title = "Sell", rows = rows, right = P.SourceText(), note = note, empty = empty, action = action,
    rebuild = function() return UI.SellView(page) end }
end

-- A remembered call as a row: its words from the seen store, the outcome.
local function SeenModel(entry, state)
  local info, o = entry.info, entry.outcome
  local name = info.name or (info.id and G.ItemName(info.id)) or L.ACT_WORDS[info.act] or entry.call
  local sub = L.CallText({ act = info.act, key = info.key, qty = info.qty, price = info.price })
  if o and o.paid then sub = sub .. "  \194\183  paid " .. L.Money(o.paid) end
  if o and (o.net or o.got) then sub = sub .. "  \194\183  got " .. L.Money(o.net or L.Net(o.got)) end
  -- a buy he let go (passed, put off, expired) is skipped; the analyser's
  -- paper trade says what it would have made, when it sends it per call
  local word = L.GROUP_LABELS[state]
  if info.act == "buy" and (state == "pass" or state == "expired" or state == "later") then
    word = "Skipped"
    local data = P.Data()
    local proof = L.ShadowCall(data and type(data.advice) == "table" and data.advice.shadow or nil, entry.call)
    if proof then sub = sub .. "  \194\183  " .. proof end
  end
  local m = {
    icon = info.id and ItemIcon(info.id) or ICONS .. "INV_Misc_Note_01", name = name, sub = sub,
    b = info.gain and L.Gain(info.gain) or nil, bLabel = "Gain", bColor = S.GREEN,
    word = word, wordColor = state == "done" and S.GREEN or state == "open" and S.YELLOW or S.DIM,
  }
  if state == "pass" or state == "later" then
    m.again = function() G.ShowAgain(entry.call); UI.Refresh() end
  elseif state == "open" and entry.live then
    m.onClick = function() G.DoCall(entry.live) end
  end
  return m
end

-- Today's calls, grouped; the past week behind a section.
function UI.DayView(page)
  local groups, history = G.DayCalls()
  local rows = {}
  for _, g in ipairs(L.GROUPS) do
    local list = groups[g]
    if #list > 0 then
      table.insert(rows, Section(L.GROUP_LABELS[g], #list))
      for _, entry in ipairs(list) do table.insert(rows, SeenModel(entry, g)) end
    end
  end
  if #history > 0 then
    table.insert(rows, Section("History", #history, function()
      local list = {}
      for _, day in ipairs(history) do
        table.insert(list, { icon = ICONS .. "INV_Misc_PocketWatch_01", name = day.label,
          sub = day.seen .. " calls  \194\183  " .. day.done .. " done  \194\183  " .. day.pass .. " passed  \194\183  " .. day.later .. " later" })
      end
      UI.Show(page, { title = "Last 7 days", rows = list, empty = "Nothing yet" }, true)
    end, "Last 7 days"))
  end
  return { title = "Today's calls", rows = rows, empty = "No calls yet", rebuild = function() return UI.DayView(page) end }
end

---------------------------------------------------------------------------
-- Buy: what is worth buying now, one press to check, one to buy (Buy.lua).
-- The analyser's buy calls, the live deals, the auctions under the vendor's
-- price, then the vendors worth a trip. Each row carries the analyser's trust
-- word; a "?" item shows only under Show all.
---------------------------------------------------------------------------

local TRUST_TIP = { Sure = "Sure", Likely = "Likely", ["?"] = "Unsure" }

-- A buy row: its model, the trust word, the press (check, then buy).
local function BuyModel(m, target)
  if target.trust then
    m.word, m.wordColor = target.trust, WORD_COLORS[target.trust] or S.DIM
    local line = TRUST_TIP[target.trust] .. (target.trustWhy and (" \194\183 " .. target.trustWhy) or "")
    m.tip = m.tip and (line .. "\n" .. m.tip) or line
  end
  if target.max and target.ah then
    local maxLine = "Max " .. L.Money(target.max) .. (target.qty and (" \194\183 " .. target.qty) or "")
    m.tip = m.tip and (m.tip .. "\n" .. maxLine) or maxLine
  end
  -- the row pressed once: the bar's words under its name
  if G.Buy.ArmedKey() == target.key then
    m.sub = "|cff33dd55" .. (G.Buy.Label()) .. "|r"
  end
  m.onClick = function()
    G.Buy.Press(target)
    UI.Refresh()
  end
  return m
end
-- (Today's buy and flip rows press the same way)
UI.BuyRow = BuyModel

-- A flip between the houses: "Iron Bar ×5 · buy here → sell Blackwater".
local function HouseModel(target)
  local f = target.house.flip
  return {
    icon = ItemIcon(target.id), name = (target.name or "?") .. (f.qty > 1 and (" " .. TIMES .. f.qty) or "")
      .. "  \194\183  buy here \226\134\146 sell " .. (target.there or "?"),
    sub = "Here " .. L.RoundMoney(f.buy) .. "  \194\183  " .. (target.there or "?") .. " " .. L.RoundMoney(f.sellAt),
    b = L.RoundGain(f.gain), bLabel = "Gain", bColor = S.GREEN,
    tip = "Max " .. L.Money(f.max) .. "\nSells " .. L.Money(f.sellAt) .. ", " .. L.Money(f.net) .. " after cut and deposit",
  }
end

local function ResetModel(r)
  return {
    icon = ItemIcon(r.id), name = (r.name or G.ItemName(r.id) or ("#" .. r.id)) .. " \195\151" .. (r.units or 1),
    sub = "Wall " .. L.RoundMoney(r.wall) .. "  \194\183  " .. math.floor((r.roi or 0) * 100 + 0.5) .. "% ROI",
    a = L.MoneyColor(r.cost), aLabel = "Cost",
    b = L.RoundGain(r.gain), bLabel = "Gain", bColor = S.GREEN,
    tip = "Buy " .. (r.units or 1) .. " below " .. L.Money(r.max) .. ", repost at " .. L.Money(r.wall),
  }
end

local function DEModel(de)
  return {
    icon = ItemIcon(de.id), name = de.name or G.ItemName(de.id) or ("#" .. de.id),
    sub = "DE ~" .. L.RoundMoney(de.de) .. "  \194\183  " .. math.floor((de.roi or 0) * 100 + 0.5) .. "%",
    a = L.MoneyColor(de.now), aLabel = "Now",
    b = L.RoundGain(de.gain), bLabel = "DE", bColor = S.GREEN,
  }
end

local function FlipModel(flip)
  return {
    icon = ItemIcon(flip.id), name = flip.name,
    a = L.MoneyColor(flip.now), aLabel = "AH", b = L.MoneyColor(flip.vendor), bLabel = "Vendor",
    sub = L.Gain(flip.gain) .. " each", onClick = Open(flip.name),
  }
end

-- The bar under the rows: one button, its label moving on (Check, Buy, Pay, Gone).
local function BuyBar(page, targets)
  local bar = page.bar
  local label, ready = G.Buy.Label(targets)
  bar.buy.label:SetText(label)
  bar.buy:SetEnabled(ready)
  bar.buy:ClearAllPoints()
  bar.buy:SetPoint("TOPLEFT", math.floor((W - bar.buy:GetWidth()) / 2), -(HEADER + 6 + ROWS * ROW_H + 4))
  bar.buy:SetShown(G.AHOpen())
  -- the pad starts on the press at the house (A, A buys the top row)
  bar.first = (G.AHOpen() and ready) and bar.buy or nil
end

function UI.BuyView(page)
  page = page or pages.buy
  local t = G.Buy.Targets(page.showAll)
  page.hidden = t.hidden
  local rows = {}
  if #t.calls > 0 then
    table.insert(rows, Section("Calls", #t.calls))
    for _, target in ipairs(t.calls) do table.insert(rows, BuyModel(CallModel(target.call), target)) end
  end
  if #t.deals > 0 then
    table.insert(rows, Section("Deals", #t.deals))
    for _, target in ipairs(t.deals) do table.insert(rows, BuyModel(DealModel(target.deal), target)) end
  end
  if #(t.resets or {}) > 0 then
    table.insert(rows, Section("Resets", #t.resets))
    for i = 1, math.min(#t.resets, 4) do table.insert(rows, BuyModel(ResetModel(t.resets[i].reset), t.resets[i])) end
  end
  if #t.flips > 0 then
    table.insert(rows, Section("Below vendor", #t.flips))
    for i = 1, math.min(#t.flips, 6) do table.insert(rows, BuyModel(FlipModel(t.flips[i].flip), t.flips[i])) end
    if #t.flips > 6 then
      table.insert(rows, Section("All", #t.flips, function()
        local list = {}
        for _, target in ipairs(t.flips) do table.insert(list, BuyModel(FlipModel(target.flip), target)) end
        UI.Show(page, { title = "Below vendor", rows = list }, true)
      end))
    end
  end
  if #(t.de or {}) > 0 then
    table.insert(rows, Section("Disenchant", #t.de))
    for i = 1, math.min(#t.de, 4) do table.insert(rows, BuyModel(DEModel(t.de[i].de), t.de[i])) end
  end
  -- the other house (Blackwater or his faction's): buy here, sell there
  if #(t.houses or {}) > 0 then
    table.insert(rows, Section("Other house", #t.houses))
    for i = 1, math.min(#t.houses, 6) do table.insert(rows, BuyModel(HouseModel(t.houses[i]), t.houses[i])) end
  end
  -- the analyser's vendor calls by seller, his own zone first
  local groups = G.VisitGroups()
  if #groups > 0 then
    table.insert(rows, Section("Visit", #groups))
    for _, g in ipairs(groups) do
      local point = g.map and g.x and g.y and { map = g.map, x = g.x, y = g.y } or nil
      table.insert(rows, {
        icon = ICONS .. "INV_Misc_Coin_17", name = g.name .. (g.zone ~= "" and (" \194\183 " .. g.zone) or ""),
        sub = g.n .. (g.n == 1 and " item" or " items") .. (g.where and ("  \194\183  " .. g.where) or ""),
        b = L.RoundGain(g.gain), bLabel = "Gain", bColor = S.GREEN, waypoint = point, pinTitle = g.name,
        onClick = function()
          local list = {}
          for _, call in ipairs(g.calls) do table.insert(list, CallModel(call)) end
          UI.Show(page, { title = g.name, rows = list }, true)
        end,
      })
    end
  end
  local visits = G.VisitList()
  if #visits > 0 then
    table.insert(rows, Section("Worth a trip", #visits))
    for _, v in ipairs(visits) do table.insert(rows, VisitModel(v)) end
  end
  BuyBar(page, t)
  local right = P.SourceText()
  if t.budget then right = "Budget " .. L.Money(t.budget) .. "  \194\183  " .. right end
  -- the last receipt (red when the gold or the units differ from the press's plan)
  local receipt = G.Buy.state.receipt
  local note = receipt and ((receipt.ok and "" or "|cffff7060") .. receipt.text .. (receipt.ok and "" or "|r")) or G.Buy.state.note
  local empty, action = ScanEmpty(G.scan.running and "Looking\226\128\166" or (t.hidden > 0 and "No safe buy" or "Nothing to buy"))
  return { title = "Buy", rows = rows, right = right, note = note, empty = empty, action = action,
    rebuild = function() return UI.BuyView(page) end }
end

-- Craft: Level Up (each of his professions, the cheapest next point) on
-- top, then the chosen profession's recipes worth an action.
function UI.CraftView(page)
  local professions = G.Professions()
  local chosen = page.profession
  if chosen and not tContains(professions, chosen) then chosen = nil end
  page.profession = chosen or professions[1]
  local rows = {}
  local levels = G.LevelRows()
  if #levels > 0 then
    table.insert(rows, Section("Level up", #levels))
    for _, lv in ipairs(levels) do table.insert(rows, LevelModel(lv)) end
  end
  local all = G.LedgerRows(page.profession)
  local kept, hidden = L.LedgerAction(all)
  if page.showAll then kept, hidden = all, 0 end
  if #kept > 0 and #levels > 0 then table.insert(rows, Section(page.profession or "Recipes", #kept)) end
  for _, r in ipairs(kept) do table.insert(rows, RecipeModel(r)) end
  UI.ProfessionTabs(page, professions)
  page.hidden = hidden
  return { title = "Craft", rows = rows, right = P.SourceText(),
    empty = #professions == 0 and "Open a profession" or "Nothing worth making" }
end

function UI.ProfessionTabs(page, professions)
  page.extras = page.extras or {}
  for _, b in ipairs(page.extras) do b:Hide(); b.tmgOff = true end
  local x = 10
  for i, prof in ipairs(professions) do
    local b = page.extras[i]
    if not b then
      b = S.NewButton(page, prof, 0, 0, 110, nil, 11, 22)
      page.extras[i] = b
    end
    b.label:SetText(prof)
    b:ClearAllPoints()
    b:SetPoint("BOTTOMLEFT", x, 6)
    b:SetScript("OnClick", function() page.profession = prof; UI.Refresh() end)
    S.SetSelected(b, prof == page.profession)
    b.tmgOff = nil
    b:Show()
    x = x + 114
  end
  -- (Show all sits at the bottom's middle: the tabs reach it from three on, so it moves right)
  page.showAllButton:ClearAllPoints()
  if x > (W - 120) / 2 then page.showAllButton:SetPoint("BOTTOMRIGHT", -12, 8) else page.showAllButton:SetPoint("BOTTOM", 0, 8) end
end

local PERIOD_INDEX = { today = 1, week = 2, month = 3, all = 4 }

---------------------------------------------------------------------------
-- Money's panel (0.15.0): gold over time (all characters or the one shown,
-- over the period) as a line of plain textures, and where the money came
-- from (AH, vendor, loot, quests, other) as bars. MoneyLog keeps the
-- figures: hourly and end-of-day purse readings, else the days' nets.
---------------------------------------------------------------------------
local CHART_W, CHART_H = 400, 96
local SOURCE_BAR = 104
local MAX_POINTS = 60

local function BuildMoneyPanel(page)
  local panel = CreateFrame("Frame", nil, page)
  panel:SetPoint("TOPLEFT", 10, -(HEADER + 6))
  panel:SetSize(W - 20, page.panel * ROW_H - 6)
  local fill = S.Surface(panel, "BACKGROUND", -2, 0.9)
  fill:SetAllPoints()
  fill:SetAlpha(0.45)
  S.Role(panel, "well", { textures = { fill } })
  panel.title = S.Text(panel, "", 10, -6, CHART_W, 12, S.GOLD)
  panel.title:SetWordWrap(false)
  panel.box = CreateFrame("Frame", nil, panel)
  panel.box:SetPoint("TOPLEFT", 10, -28)
  panel.box:SetSize(CHART_W, CHART_H)
  local base = panel.box:CreateTexture(nil, "BORDER")
  base:SetPoint("BOTTOMLEFT"); base:SetPoint("BOTTOMRIGHT"); base:SetHeight(1)
  base:SetColorTexture(0.68, 0.5, 0.26, 0.35)
  panel.hi = S.Text(panel.box, "", nil, nil, 80, 9, S.DIM)
  panel.hi:SetPoint("TOPRIGHT", panel.box, "TOPRIGHT", 0, 10)
  panel.hi:SetJustifyH("RIGHT")
  panel.lo = S.Text(panel.box, "", nil, nil, 80, 9, S.DIM)
  panel.lo:SetPoint("BOTTOMRIGHT", panel.box, "BOTTOMRIGHT", 0, 2)
  panel.lo:SetJustifyH("RIGHT")
  panel.none = S.Text(panel.box, "Nothing yet", nil, nil, CHART_W, 11, S.DIM)
  panel.none:SetPoint("CENTER")
  panel.none:SetJustifyH("CENTER")
  panel.segments, panel.dots = {}, {}
  -- where it came from
  local x = CHART_W + 30
  panel.sourceTitle = S.Text(panel, "Where from", x, -6, 200, 12, S.GOLD)
  panel.sources = {}
  for i, def in ipairs(M.SOURCES) do
    local y = -26 - (i - 1) * 21
    local r = {}
    r.label = S.Text(panel, def.label, x, y - 2, 56, 11, S.GREY)
    r.bar = panel:CreateTexture(nil, "ARTWORK")
    r.bar:SetPoint("TOPLEFT", x + 58, y - 1)
    r.bar:SetHeight(12)
    r.bar:SetColorTexture(0.94, 0.75, 0.38, 0.8)
    r.amount = S.Text(panel, "", x + 58 + SOURCE_BAR + 6, y - 2, 74, 11, S.WHITE)
    panel.sources[i] = r
  end
  page.moneyPanel = panel
  return panel
end

-- The purse over the period: one line per character, summed for "All".
local function GoldPoints(page)
  local now = Now()
  local today = M.Day(now)
  local lines = {}
  for _, c in ipairs(G.Chars()) do
    if page.char == nil or c.key == page.char then
      local store = G.MoneyStore(c.key)
      local gold = c.mine and tonumber(G.Plain(GetMoney())) or tonumber(c.rec.gold)
      if store and gold then
        if page.period == "today" then
          table.insert(lines, M.HourLine(store, gold, now))
        else
          table.insert(lines, M.GoldLine(store, gold, M.From(page.period, today), today))
        end
      end
    end
  end
  local points = #lines == 1 and lines[1] or M.SumLines(lines)
  -- a long line keeps one point in k (and its last)
  if #points > MAX_POINTS then
    local k, thin = math.ceil(#points / MAX_POINTS), {}
    for i = 1, #points, k do thin[#thin + 1] = points[i] end
    if thin[#thin] ~= points[#points] then thin[#thin + 1] = points[#points] end
    points = thin
  end
  return points
end

local function Segment(panel, i)
  local seg = panel.segments[i]
  if seg == nil then
    if panel.box.CreateLine then
      seg = panel.box:CreateLine(nil, "ARTWORK")
      seg:SetThickness(2)
    else
      seg = false
    end
    panel.segments[i] = seg
  end
  return seg or nil
end

local function Dot(panel, i)
  local dot = panel.dots[i]
  if not dot then
    dot = panel.box:CreateTexture(nil, "OVERLAY")
    dot:SetSize(3, 3)
    panel.dots[i] = dot
  end
  return dot
end

function UI.MoneyPanel(page, sum)
  local panel = page.moneyPanel or BuildMoneyPanel(page)
  panel:SetShown(#page.stack == 0)
  local points = GoldPoints(page)
  local lo, hi = M.Range(points)
  for _, seg in pairs(panel.segments) do if seg then seg:Hide() end end
  for _, dot in ipairs(panel.dots) do dot:Hide() end
  local first, last = points[1], points[#points]
  if not (first and last and #points >= 2) then
    panel.title:SetText(last and ("Gold " .. L.RoundMoney(last.gold)) or "Gold")
    panel.none:Show(); panel.hi:SetText(""); panel.lo:SetText("")
  else
    panel.none:Hide()
    local change = last.gold - first.gold
    panel.title:SetText("Gold " .. L.RoundMoney(last.gold) .. "  \194\183  " .. L.RoundGain(change))
    panel.hi:SetText(L.RoundMoney(hi)); panel.lo:SetText(L.RoundMoney(lo))
    local span = math.max(1, hi - lo)
    local r, g, b = 0.45, 0.9, 0.5
    if change < 0 then r, g, b = 1, 0.45, 0.4 end
    local function XY(i, p)
      return (i - 1) * (CHART_W - 4) / (#points - 1) + 2, 2 + (p.gold - lo) * (CHART_H - 6) / span
    end
    for i = 1, #points do
      local x, y = XY(i, points[i])
      local dot = Dot(panel, i)
      dot:ClearAllPoints()
      dot:SetPoint("CENTER", panel.box, "BOTTOMLEFT", x, y)
      dot:SetColorTexture(r, g, b, 0.9)
      dot:Show()
      if i > 1 then
        local seg = Segment(panel, i - 1)
        if seg then
          local x0, y0 = XY(i - 1, points[i - 1])
          seg:SetStartPoint("BOTTOMLEFT", panel.box, x0, y0)
          seg:SetEndPoint("BOTTOMLEFT", panel.box, x, y)
          seg:SetColorTexture(r, g, b, 0.85)
          seg:Show()
        end
      end
    end
  end
  -- where it came from, over the same period
  local list, total = M.Sources(sum)
  local peak = 0
  for _, s in ipairs(list) do peak = math.max(peak, s.amount) end
  for i, s in ipairs(list) do
    local row = panel.sources[i]
    row.bar:SetWidth(math.max(1, SOURCE_BAR * (peak > 0 and s.amount / peak or 0)))
    row.bar:SetAlpha(s.amount > 0 and 1 or 0.25)
    row.amount:SetText(s.amount > 0 and L.RoundMoney(s.amount) or "")
  end
  panel.sourceTitle:SetText(total > 0 and ("Where from  \194\183  " .. L.RoundMoney(total)) or "Where from")
end


function UI.MoneyView(page)
  page.period = page.period or "today"
  local today = M.Day(Now())
  local store = page.char and G.MoneyStore(page.char) or G.MoneyAll()
  local sum = M.Sum(store, M.From(page.period, today), today)
  local rows = {}
  -- mail gold from before the ledger fix may hold sales already counted under AH
  local mailDoubt = M.MailDoubt(store, G.db.money.ledgerFix, M.From(page.period, today))
  if sum.inTotal > 0 then
    table.insert(rows, { name = "In", section = true, b = L.MoneyColor(sum.inTotal), bLabel = "Total", bColor = S.GREEN })
    for _, r in ipairs(M.Rows(sum, "in")) do
      local doubt = r.cat == "mail" and mailDoubt
      table.insert(rows, { name = r.label, icon = ICONS .. "INV_Misc_Coin_01", b = L.MoneyColor(r.amount), bLabel = "In",
        word = doubt and "?" or nil, wordColor = S.DIM, tip = doubt and "Before 0.7.0 this held AH sales too" or nil })
    end
  end
  if sum.outTotal > 0 then
    table.insert(rows, { name = "Out", section = true, b = L.MoneyColor(sum.outTotal), bLabel = "Total", bColor = S.RED })
    for _, r in ipairs(M.Rows(sum, "out")) do
      table.insert(rows, { name = r.label, icon = ICONS .. "INV_Misc_Coin_03", b = L.MoneyColor(r.amount), bLabel = "Out" })
    end
  end
  local flips, bought, sold = M.FlipTotal(G.db.money.flips)
  local callsProfit, callsN = L.CallsProfit(G.db.calls, Now() - 7 * L.DAY)
  if callsN > 0 then
    local streak = G.Streak()
    local sub = callsN .. " this week"
    if streak >= 2 then sub = sub .. "  \194\183  " .. streak .. " wins in a row" end
    table.insert(rows, { name = "Calls", sub = sub, icon = ICONS .. "INV_Misc_Note_01", b = L.Gain(callsProfit), bLabel = "Profit", bColor = callsProfit >= 0 and S.GREEN or S.RED })
  end
  local worth, worthN = G.StockWorth()
  if worth > 0 then
    table.insert(rows, { name = "Stock", sub = worthN .. (worthN == 1 and " item" or " items"), icon = ICONS .. "INV_Misc_Bag_08",
      b = "~" .. L.MoneyColor(worth), bLabel = "Worth", tip = "After the cut" })
  end
  if bought > 0 or sold > 0 then
    table.insert(rows, { name = "Flips", sub = "Bought " .. L.Money(bought) .. "  \194\183  Sold " .. L.Money(sold), icon = ICONS .. "INV_Misc_Bag_10_Blue", b = L.Gain(flips), bLabel = "Profit", bColor = flips >= 0 and S.GREEN or S.RED })
  end
  local posts = G.PostStats()
  if posts.posted > 0 then
    local sub = posts.sold .. " sold  \194\183  " .. posts.expired .. " expired  \194\183  " .. posts.cancelled .. " cancelled"
    if posts.bestDur then sub = sub .. "  \194\183  best " .. posts.bestDur .. "h" end
    table.insert(rows, { name = "Posts", sub = sub, icon = ICONS .. "INV_Scroll_03",
      b = posts.rate and (math.floor(posts.rate * 100 + 0.5) .. "%") or "?", bLabel = "Sell rate" })
  end
  UI.MoneyBars(page, sum, today)
  UI.MoneyPanel(page, sum)
  -- the title names whose money this is (with more than one character)
  local who = UI.CharFilter(page)
  local rate = G.SessionRate()
  local title = who or "Money"
  if #rows > 0 then
    title = title .. "  \194\183  Net " .. L.Gain(sum.net)
    if rate then title = title .. "  \194\183  " .. L.Gain(rate) .. "/h" end
  end
  page.periods:Select(PERIOD_INDEX[page.period])
  return { key = "money", title = title, rows = rows, empty = "Nothing yet" }
end

-- All characters / one, when there is more than one. Returns the name shown
-- (nil with one character).
function UI.CharFilter(page)
  local chars = G.Chars()
  if not page.charButton then
    page.charButton = S.NewButton(page, "All characters", nil, nil, 130, nil, 12, 26)
    page.charButton:SetPoint("LEFT", page.periods.buttons[#page.periods.buttons], "RIGHT", 8, 0)
    table.insert(page.extras, page.charButton)
  end
  page.charButton:SetShown(#chars > 1)
  page.charButton.tmgOff = #chars <= 1 or nil
  local label = "All characters"
  for _, c in ipairs(chars) do if c.key == page.char then label = c.name end end
  page.charButton.label:SetText(label)
  page.charButton:SetScript("OnClick", function()
    local index = 0
    for i, c in ipairs(chars) do if c.key == page.char then index = i end end
    local nextChar = chars[index + 1]
    page.char = nextChar and nextChar.key or nil
    UI.Refresh()
  end)
  return #chars > 1 and label or nil
end

-- A small bar per day under the list: green up, red down.
function UI.MoneyBars(page, sum, today)
  local n = page.period == "today" and 1 or page.period == "week" and 7 or 30
  local BARS_W = 300
  if not page.bars then
    page.bars = {}
    page.barFrame = CreateFrame("Frame", nil, page)
    page.barFrame:SetSize(BARS_W, 24)
    page.barFrame:SetPoint("TOPRIGHT", -12, -4)
  end
  local bars = M.Bars(sum, today, n)
  local peak = 1
  for _, v in ipairs(bars) do peak = math.max(peak, math.abs(v)) end
  local width = math.max(2, math.floor(BARS_W / n) - 2)
  for i = 1, math.max(n, #page.bars) do
    local bar = page.bars[i]
    if not bar then
      bar = page.barFrame:CreateTexture(nil, "ARTWORK")
      page.bars[i] = bar
    end
    local v = bars[i]
    if v then
      bar:ClearAllPoints()
      bar:SetPoint("BOTTOMLEFT", (i - 1) * (width + 2), 0)
      bar:SetSize(width, math.max(2, 22 * math.abs(v) / peak))
      if v >= 0 then bar:SetColorTexture(0.45, 0.9, 0.5, 0.8) else bar:SetColorTexture(1, 0.45, 0.4, 0.8) end
      bar:Show()
    else
      bar:Hide()
    end
  end
end

---------------------------------------------------------------------------
-- Crates: Waylaid Crates by cost per Merchant's Favor (the crate + its
-- cheapest bundle, today's prices), cheapest first; a crate opens its bundles.
---------------------------------------------------------------------------

local function CrateName(row) return "Waylaid Crate: " .. row.name end

local function BundleModel(row, b)
  local per = row.crate and b.cost and (row.crate + b.cost - row.coin) / row.favor or nil
  return {
    icon = ItemIcon(b.id), name = b.qty .. " " .. b.name,
    sub = b.unit and ("Each " .. L.Money(b.unit) .. (b.old and "  \194\183  old price" or "")) or "No price",
    a = b.cost and L.MoneyColor(b.cost) or nil, aLabel = "Bundle",
    b = per and L.MoneyColor(per) or nil, bLabel = "Per favor",
    onClick = function() G.SearchAll({ CrateName(row), b.name }) end,
    tip = row.crate and ("Crate " .. L.Money(row.crate) .. " + bundle " .. L.Money(b.cost) .. "\n" .. row.favor .. " favor") or "No crate listed",
  }
end

local function CrateModel(page, row)
  local best = row.best
  local sub
  if not row.crate then sub = "No crate listed"
  elseif not best then sub = "No bundle price"
  else sub = best.qty .. " " .. best.name .. "  \194\183  crate " .. L.RoundMoney(row.crate) .. (row.old and "  \194\183  old price" or "") end
  return {
    icon = ItemIcon(row.id, ICONS .. "INV_Crate_01"), name = row.name, sub = sub,
    word = row.favor .. " favor", wordColor = S.DIM,
    a = row.total and L.MoneyColor(row.total) or nil, aLabel = "Cost",
    b = row.per and L.MoneyColor(row.per) or nil, bLabel = "Per favor",
    onClick = function()
      UI.Show(page, UI.BundlesView(row.id), true)
      if G.AHOpen() and best then G.SearchAll({ CrateName(row), best.name }) end
    end,
    tip = row.total and ("Crate " .. L.Money(row.crate) .. "\n" .. best.qty .. " " .. best.name .. " " .. L.Money(best.cost)
      .. "\nHand-in -" .. L.Money(row.coin) .. "\n" .. L.Money(row.total) .. " for " .. row.favor .. " favor") or nil,
  }
end

-- Both lists rebuild from the prices on every refresh (a search's new price
-- shows at once, the open crate included).
function UI.CratesView(page)
  page = page or pages.favor
  local rows = {}
  for _, row in ipairs(G.CrateRows()) do table.insert(rows, CrateModel(page, row)) end
  local empty, action = ScanEmpty("No crate prices")
  return { title = "Crates", rows = rows, right = P.SourceText(), empty = empty, action = action,
    rebuild = function() return UI.CratesView(page) end }
end

function UI.BundlesView(crateID)
  local row
  for _, r in ipairs(G.CrateRows()) do if r.id == crateID then row = r end end
  local list = {}
  for _, b in ipairs(row and row.bundles or {}) do table.insert(list, BundleModel(row, b)) end
  return { title = row and row.name or "Crate", rows = list, right = row and (row.favor .. " favor") or nil,
    rebuild = function() return UI.BundlesView(crateID) end }
end

---------------------------------------------------------------------------
-- Writs: Craftsman's Writs by cost per reputation (the writ + the item it
-- asks for, less the coin pouch), cheapest first; the ones done today last.
-- The receipt road (crates + Forged Delivery Receipt, Friendly) on top to
-- beat. Rebuilt on every price update.
---------------------------------------------------------------------------

local function WritModel(w)
  local where = w.zone and (w.npc and (w.npc .. ", " .. w.zone) or w.zone) or "Hand-in ?"
  local item = (w.qty > 1 and (w.qty .. " ") or "") .. w.name
  local sub
  if w.done then sub = "Done today  \194\183  " .. where
  elseif not w.writPrice then sub = item .. "  \194\183  no writ listed"
  elseif not w.unit then sub = item .. "  \194\183  no item listed"
  else sub = item .. "  \194\183  " .. where .. (w.old and "  \194\183  old price" or "") end
  local tip = "Writ " .. L.Money(w.writPrice) .. "\n" .. item .. " " .. L.Money(w.itemCost)
    .. "\nPouch -" .. L.Money(w.pouch) .. " (up to " .. L.Money(G.Writs.POUCH_MAX[w.tier]) .. ")\n" .. (w.net and (L.Money(w.net) .. " for " .. w.rep .. " rep") or "")
    .. "\n" .. G.Writs.PROF[w.prof] .. "  \194\183  " .. where
  return {
    icon = ItemIcon(w.item, ICONS .. "INV_Misc_Note_01"), name = item, sub = sub,
    word = w.done and "Done" or ("+" .. w.rep), wordColor = w.done and S.DIM or S.GREEN,
    a = w.net and L.MoneyColor(w.net) or nil, aLabel = "Cost",
    b = w.per and L.MoneyColor(w.per) or nil, bLabel = "Per rep",
    onClick = function() G.SearchAll({ "Craftsman's Writ: " .. w.name, w.name }) end,
    tip = tip,
  }
end

-- The receipt road (crates + Forged Delivery Receipt, Friendly): the row
-- to beat, on top of Favor. Its press opens the crates.
local function ReceiptModel(page)
  local per, crate, cheapest = G.ReceiptPer()
  if not per then return nil end
  return {
    icon = ItemIcon(crate.id, ICONS .. "INV_Crate_01"), name = "Receipt: crates + 50 rep",
    sub = "15 favor via " .. crate.name .. "  \194\183  crate " .. L.RoundMoney(cheapest) .. "  \194\183  Friendly",
    word = "+50", wordColor = S.DIM, b = L.MoneyColor(per), bLabel = "Per rep",
    onClick = function() UI.Show(page, UI.CratesView(page), true) end,
    tip = "Forged Delivery Receipt: 15 favor + an empty crate\n15 x " .. L.Money(crate.per) .. " + " .. L.Money(cheapest),
  }
end

function UI.WritsView(page)
  page = page or pages.favor
  local rows = {}
  -- the writs you can buy today; the rest (no writ or item on the house) in
  -- one line that opens them
  local off = {}
  for _, w in ipairs(G.WritRows()) do
    if w.per or w.done then table.insert(rows, WritModel(w)) else table.insert(off, WritModel(w)) end
  end
  if #off > 0 then
    table.insert(rows, Section("Not on the AH", #off, function()
      UI.Show(page, { title = "Not on the AH", rows = off }, true)
    end))
  end
  local empty, action = ScanEmpty("No writ prices")
  return { title = "Writs", rows = rows, right = P.SourceText(), empty = empty, action = action,
    rebuild = function() return UI.WritsView(page) end }
end

-- Favor (0.15.0, the old Crates and Writs tabs): the receipt road on top,
-- then the cheapest crates per Merchant's Favor and the cheapest writs per
-- reputation, each section ending in a line that opens its whole list.
local FAVOR_TOP = 5
function UI.FavorView(page)
  page = page or pages.favor
  local rows = {}
  local receipt = ReceiptModel(page)
  if receipt then table.insert(rows, receipt) end
  local crates = G.CrateRows()
  if #crates > 0 then
    table.insert(rows, Section("Crates", #crates))
    for i = 1, math.min(#crates, FAVOR_TOP) do table.insert(rows, CrateModel(page, crates[i])) end
    if #crates > FAVOR_TOP then
      table.insert(rows, Section("All crates", #crates, function() UI.Show(page, UI.CratesView(page), true) end))
    end
  end
  local writs, off = {}, 0
  for _, w in ipairs(G.WritRows()) do
    if w.per and not w.done then table.insert(writs, w) else off = off + 1 end
  end
  if #writs > 0 or off > 0 then
    table.insert(rows, Section("Writs", #writs))
    for i = 1, math.min(#writs, FAVOR_TOP) do table.insert(rows, WritModel(writs[i])) end
    table.insert(rows, Section("All writs", #writs + off, function() UI.Show(page, UI.WritsView(page), true) end))
  end
  local empty, action = ScanEmpty("No favor prices")
  return { title = "Favor", rows = rows, right = P.SourceText(), empty = empty, action = action,
    rebuild = function() return UI.FavorView(page) end }
end

local VIEWS = { today = UI.TodayView, sell = UI.SellView, buy = UI.BuyView, craft = UI.CraftView, favor = UI.FavorView, money = UI.MoneyView }

function UI.Refresh()
  if not (window and window:IsShown() and current) then return end
  local page = pages[current]
  if #page.stack > 0 then
    -- a sub-list stays; one that rebuilds itself (Crates) follows the prices
    -- now, the others refresh their numbers on the next open
    if page.view and page.view.rebuild then UI.Show(page, page.view.rebuild()) else UI.Draw(page) end
    return
  end
  UI.Show(page, VIEWS[current](page))
end

-- (the old Deals and Vendor pages are sections of Buy now; Crates and Writs of Favor)
local ALIASES = { deals = "buy", vendor = "buy", ledger = "craft", crates = "favor", writs = "favor" }

function UI.Select(key)
  key = ALIASES[key] or key
  if not pages[key] then key = "today" end
  current = key
  for k, page in pairs(pages) do
    page:SetShown(k == key)
    tabs[k]:SetOn(k == key)
  end
  local page = pages[key]
  page.stack = {}
  -- at the house, Sell (and Today's Next) asks the live prices of its posts and his auctions
  if (key == "sell" or key == "today") and G.AHOpen() then G.FetchTiers() end
  if key == "buy" or key == "today" then
    G.Scan(function() if current == key then UI.Refresh() end end)
  end
  UI.Show(page, VIEWS[key](page), nil, true)
  if UI.pad then UI.pad:Rescope() end
end

local function ModeControl(parent)
  local group = S.Segments(parent, L.MODES, W - 322, -2, 312, 24, function(index)
    G.SetMode(index)
    UI.Refresh()
  end)
  group:Select(G.Mode())
  return group
end

local function Build()
  window = CreateFrame("Frame", "TenMinuteGoblinFrame", UIParent, "BackdropTemplate")
  window:SetPoint("CENTER")
  window:SetFrameStrata("HIGH")
  window:SetToplevel(true)
  local inset = S.INSET
  window:SetSize(W + inset.left + inset.right, H + inset.top + inset.bottom)
  window.chrome = S.Chrome(window, "Ten Minute Goblin")
  content = CreateFrame("Frame", nil, window)
  content:SetPoint("TOPLEFT", inset.left, -inset.top)
  content:SetSize(W, H)
  local back = S.Surface(content, "BACKGROUND", -3, 0.95)
  back:SetAllPoints()
  back:SetAlpha(0.9)
  S.Role(content, "card", { textures = { back }, inset = { 0, 0, 0, 2 } }) -- (the version line under it)

  pages, tabs = {}, {}
  local previous
  for _, def in ipairs(PAGES) do
    pages[def.key] = NewPage(def)
    local tab = S.SideTab(window, def.icon, def.name, function() UI.Select(def.key) end)
    if previous then tab:SetPoint("TOPLEFT", previous, "BOTTOMLEFT", 0, -2)
    else tab:SetPoint("TOPLEFT", window, "TOPRIGHT", -6 / S.TAB_SCALE, -52 / S.TAB_SCALE) end
    tabs[def.key] = tab
    previous = tab
  end
  -- Today: the Next press on top (the click is the press: a hardware event,
  -- one action each); the pad starts on it while it can act
  pages.today.next = S.Primary(S.NewButton(pages.today, "Next", 10, -(HEADER + 6), W - 20, function() UI.NextPress() end, 14, ROW_H - 4))
  pages.today.next.label:ClearAllPoints()
  pages.today.next.label:SetPoint("LEFT", 14, 0)
  pages.today.next.label:SetPoint("RIGHT", -14, 0)
  pages.today.next.label:SetJustifyH("LEFT")
  pages.today.next.label:SetWordWrap(false)
  pages.today.bar = {}
  -- Today: the goblin mode; Money: periods
  pages.today.mode = ModeControl(pages.today)
  pages.today.extras = {}
  for _, b in ipairs(pages.today.mode.buttons) do table.insert(pages.today.extras, b) end
  pages.money.periods = S.Segments(pages.money, { "Today", "Week", "Month", "All time" }, 10, -(H - 32), 320, 26, function(index)
    pages.money.period = M.PERIODS[index]
    UI.Refresh()
  end)
  pages.money.extras = {}
  for _, b in ipairs(pages.money.periods.buttons) do table.insert(pages.money.extras, b) end
  pages.money.back:Hide()
  pages.buy.unproven = S.NewButton(pages.buy, "Unproven", 10, -(H - 32), 110, function()
    G.db.settings.showUnproven = not G.db.settings.showUnproven
    S.SetSelected(pages.buy.unproven, G.db.settings.showUnproven)
    UI.Refresh()
  end, 12, 26)
  S.SetSelected(pages.buy.unproven, G.db.settings.showUnproven)
  pages.buy.extras = { pages.buy.unproven }
  -- Buy: one press button, its label moving on; the press is the click's own
  -- (a hardware event: the mouse or the pad's A), one protected call each
  pages.buy.bar = { buy = S.Primary(S.NewButton(pages.buy, "Check", nil, nil, 320, function()
    G.Buy.Press()
    UI.Refresh()
  end, 12, 30)) }
  pages.buy.bar.buy:Hide()
  -- Sell: the bar of presses (each one action, the button stays where it is)
  local sell = pages.sell
  local function Press(fn)
    return function()
      fn()
      G.Sell.Refresh()
      UI.Refresh()
    end
  end
  sell.bar = {
    post = S.NewButton(sell, "Post", nil, nil, 320, Press(G.Sell.PostPress), 12, 30),
    skip = S.NewButton(sell, "Skip", nil, nil, 70, Press(G.Sell.Skip), 12, 30),
    repost = S.NewButton(sell, "Repost", nil, nil, 250, Press(G.Sell.RepostPress), 12, 30),
    collect = S.NewButton(sell, "Collect", nil, nil, 200, Press(G.Sell.MailPress), 12, 30),
    vendor = S.NewButton(sell, "Sell", nil, nil, 200, Press(G.Sell.VendorPress), 12, 30),
  }
  sell.bar.all = { sell.bar.post, sell.bar.skip, sell.bar.repost, sell.bar.collect, sell.bar.vendor }
  for _, b in ipairs(sell.bar.all) do b:Hide() end
  for _, b in ipairs({ sell.bar.post, sell.bar.repost, sell.bar.collect, sell.bar.vendor }) do S.Primary(b) end

  window.version = S.Text(window, "", nil, nil, 120, 10, S.DIM)
  window.version:SetPoint("BOTTOMLEFT", inset.left + 6, 4)
  local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("TenMinuteGoblin", "Version")
  window.version:SetText(type(version) == "string" and ("v" .. version) or "")

  window:SetScript("OnShow", function()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
    pages.today.mode:Select(G.Mode())
    -- he uses the window at the house: it opens with the house next time
    if G.AHOpen() then G.db.settings.ahWindow = true end
  end)
  window:SetScript("OnHide", function()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
    -- shut while the house stays open: he does not want it there (closed
    -- together with the house, by Escape, it still opens next time)
    if G.AHOpen() then
      C_Timer.After(0.3, function() if G.AHOpen() then G.db.settings.ahWindow = false end end)
    end
  end)
  table.insert(UISpecialFrames, "TenMinuteGoblinFrame")
  S.RegisterWindow(window)
  window:Hide()
  -- (after the Hide: attached while shown, it would take the pad and hand it back)
  if UI.AttachPad then UI.AttachPad(window, pages, tabs) end
  G.OnChange(function(what)
    if what.mode and pages.today.mode then pages.today.mode:Select(G.Mode()) end
    if what.prices and window:IsShown() and (current == "buy" or current == "today") then
      G.Scan(function() UI.Refresh() end)
    end
    UI.Refresh()
  end)
end

---------------------------------------------------------------------------
-- The call tracker: the open calls on screen, quest-tracker style
---------------------------------------------------------------------------

local tracker
local TRACKER_W, LINE_H, MAX_LINES = 280, 18, 5

local function TrackerIgnoreNav(frame)
  -- the pad's smart navigation walks past it (out of combat; secure helper)
  if type(SmartNavigation_MarkFrameIgnored) == "function" and not (InCombatLockdown and InCombatLockdown()) then
    pcall(SmartNavigation_MarkFrameIgnored, frame)
  end
end

local function BuildTracker()
  tracker = CreateFrame("Frame", "TenMinuteGoblinTracker", UIParent, "BackdropTemplate")
  tracker:SetSize(TRACKER_W, 40)
  local point = G.db.settings.trackerPoint
  if type(point) == "table" and point[1] then
    tracker:SetPoint(point[1], UIParent, point[3] or point[1], point[4] or 0, point[5] or 0)
  else
    tracker:SetPoint("TOPRIGHT", UIParent, "TOPRIGHT", -40, -260)
  end
  tracker:SetFrameStrata("LOW")
  tracker:SetMovable(true)
  tracker:SetClampedToScreen(true)
  tracker:EnableMouse(false)
  local back = tracker:CreateTexture(nil, "BACKGROUND")
  back:SetAllPoints()
  S.Gradient(back, "HORIZONTAL", { 0, 0, 0, 0 }, { 0, 0, 0, 0.35 })
  -- header: a plate button; drag to move, click to open Today
  local header = S.NewButton(tracker, "Goblin", 0, 0, TRACKER_W, nil, 12, 24)
  header.label:SetJustifyH("LEFT")
  header.label:ClearAllPoints(); header.label:SetPoint("LEFT", 10, 0); header.label:SetPoint("RIGHT", -30, 0)
  header:RegisterForDrag("LeftButton")
  header:SetScript("OnDragStart", function() tracker:StartMoving() end)
  header:SetScript("OnDragStop", function()
    tracker:StopMovingOrSizing()
    local p, _, rel, x, y = tracker:GetPoint()
    G.db.settings.trackerPoint = { p, nil, rel, x, y }
  end)
  header:SetScript("OnClick", function() UI.Open("today") end)
  tracker.header = header
  local fold = CreateFrame("Button", nil, header)
  fold:SetSize(22, 22)
  fold:SetPoint("RIGHT", -4, 0)
  fold.icon = fold:CreateTexture(nil, "ARTWORK")
  fold.icon:SetAllPoints()
  fold.icon:SetTexture("Interface\\Buttons\\UI-SpellbookIcon-NextPage-Up")
  fold.icon:SetAlpha(0.7)
  fold:SetScript("OnClick", function()
    G.db.settings.trackerCollapsed = not G.db.settings.trackerCollapsed
    UI.Tracker()
  end)
  tracker.fold = fold
  tracker.lines = {}
  for i = 1, MAX_LINES do
    local line = CreateFrame("Button", nil, tracker)
    line:SetSize(TRACKER_W - 8, LINE_H)
    line:SetPoint("TOPLEFT", 4, -(26 + (i - 1) * LINE_H))
    line.text = S.Text(line, "", nil, nil, TRACKER_W - 36, 11, S.GOLD)
    line.text:SetPoint("LEFT", 20, 0)
    line.text:SetWordWrap(false)
    line.dot = line:CreateTexture(nil, "ARTWORK")
    line.dot:SetSize(6, 6)
    line.dot:SetPoint("LEFT", 8, 0)
    line.dot:SetColorTexture(1, 0.82, 0, 0.8)
    line.tick = line:CreateTexture(nil, "OVERLAY")
    line.tick:SetSize(16, 16)
    line.tick:SetPoint("LEFT", 3, 0)
    line.tick:SetTexture("Interface\\RaidFrame\\ReadyCheck-Ready")
    line.tick:Hide()
    local hover = line:CreateTexture(nil, "HIGHLIGHT")
    hover:SetAllPoints()
    hover:SetColorTexture(1, 0.7, 0.2, 0.1)
    line:SetScript("OnClick", function(self) if self.call then G.DoCall(self.call) else UI.Open("today") end end)
    tracker.lines[i] = line
  end
  tracker.known = {}
  TrackerIgnoreNav(tracker)
  TrackerIgnoreNav(header)
  TrackerIgnoreNav(fold)
  for _, line in ipairs(tracker.lines) do TrackerIgnoreNav(line) end
  local combat = CreateFrame("Frame")
  combat:RegisterEvent("PLAYER_REGEN_DISABLED")
  combat:RegisterEvent("PLAYER_REGEN_ENABLED")
  combat:SetScript("OnEvent", function() UI.Tracker() end)
end

-- A finished call: its line shows a tick, then fades, then the list redraws.
local function Celebrate(line, text)
  line.text:SetText(text)
  line.tick:Show(); line.dot:Hide()
  S.Color(line.text, S.GREEN)
  line:SetAlpha(1)
  line:Show()
  local ag = rawget(line, "tmgCelebrate")
  if type(ag) ~= "table" then
    ag = line:CreateAnimationGroup()
    local hold = ag:CreateAnimation("Alpha")
    hold:SetFromAlpha(1); hold:SetToAlpha(1); hold:SetDuration(1.2); hold:SetOrder(1)
    local fade = ag:CreateAnimation("Alpha")
    fade:SetFromAlpha(1); fade:SetToAlpha(0); fade:SetDuration(0.6); fade:SetOrder(2)
    ag:SetScript("OnFinished", function() line:SetAlpha(1); UI.Tracker(true) end)
    line.tmgCelebrate = ag
  end
  ag:Stop(); ag:Play()
end

-- (a redraw while a tick plays: the line holds a call again, so the fade stops)
local function StopCelebrate(line)
  local ag = rawget(line, "tmgCelebrate")
  if type(ag) == "table" and ag:IsPlaying() then ag:Stop(); line:SetAlpha(1) end
end

function UI.Tracker(afterCelebration)
  if not G.db then return end
  local settings = G.db.settings
  if not settings.tracker then
    if tracker then tracker:Hide() end
    return
  end
  if not tracker then BuildTracker() end
  if settings.trackerCombat and InCombatLockdown and InCombatLockdown() then
    tracker:Hide()
    return
  end
  local brief, mine, plan = G.Brief()
  local open, nPlan = L.PlanOrder(mine, plan)
  local known = tracker.known
  local anyDone = false
  for _, call in ipairs(mine) do if call.done ~= nil then anyDone = true break end end
  local flash = G.scan.flash
  if flash and (time() - flash.at) < 60 then
    tracker.header.label:SetText("Goblin \194\183 " .. flash.text)
  else
    tracker.header.label:SetText("Goblin \194\183 " .. (brief or (#open == 0 and anyDone and "Done") or (#open .. " open")))
  end
  tracker.fold.icon:SetTexCoord(settings.trackerCollapsed and 0 or 1, settings.trackerCollapsed and 1 or 0, 0, 1)
  if settings.trackerCollapsed then
    for _, line in ipairs(tracker.lines) do line:Hide() end
    tracker:SetHeight(26)
    tracker.known = {}
    for _, call in ipairs(open) do tracker.known[call.call] = true end
    tracker:SetShown(#open > 0 or anyDone)
    return
  end
  -- a call known open last time and done now gets its tick first
  local celebrating
  if not afterCelebration then
    for _, call in ipairs(mine) do
      if call.done ~= nil and known[call.call] then celebrating = call break end
    end
  end
  -- the plan's calls, then one "More n" line for the rest
  local limit = (nPlan > 0 and nPlan < #open) and math.min(nPlan, MAX_LINES - 1) or MAX_LINES
  local shown = 0
  for i, line in ipairs(tracker.lines) do
    local call = i <= limit and open[i] or nil
    local more = (not call) and i == limit + 1 and #open > limit and (#open - limit) or nil
    if celebrating and i == 1 then
      Celebrate(line, L.Sentence(celebrating, celebrating.id and G.ItemName(celebrating.id) or celebrating.name))
      line.call = nil
      shown = shown + 1
    elseif call then
      StopCelebrate(line)
      line.text:SetText(L.Sentence(call, call.id and G.ItemName(call.id) or call.name, L.Forecast(call.id and P.DataItem(call.id))))
      S.Color(line.text, call.live and S.GREEN or S.GOLD)
      line.tick:Hide(); line.dot:Show()
      line.call = call
      line:SetAlpha(1)
      line:Show()
      shown = shown + 1
    elseif more then
      StopCelebrate(line)
      line.text:SetText("More " .. more)
      S.Color(line.text, S.DIM)
      line.tick:Hide(); line.dot:Hide()
      line.call = nil
      line:SetAlpha(1)
      line:Show()
      shown = shown + 1
    else
      line:Hide()
      line.call = nil
    end
  end
  tracker.known = {}
  for _, call in ipairs(open) do tracker.known[call.call] = true end
  tracker:SetHeight(26 + shown * LINE_H + (shown > 0 and 4 or 0))
  -- nothing open and nothing done: no calls today, so no tracker on screen
  tracker:SetShown(#open > 0 or celebrating ~= nil or anyDone)
end

G.OnChange(function() UI.Tracker() end)
G.Tracker = UI.Tracker

---------------------------------------------------------------------------
-- The minimap button: a coin on the minimap's rim. Click opens the window,
-- right-click toggles the tracker; drag it round the edge (the angle is
-- saved); /goblin minimap hides it. The pad's navigation ignores it.
---------------------------------------------------------------------------

local minimapButton
local function PlaceMinimapButton(angle)
  if not (minimapButton and Minimap) then return end
  local rad = math.rad(angle or 200)
  local w, h = Minimap:GetWidth() / 2 + 5, Minimap:GetHeight() / 2 + 5
  minimapButton:ClearAllPoints()
  minimapButton:SetPoint("CENTER", Minimap, "CENTER", math.cos(rad) * w, math.sin(rad) * h)
end

local function BuildMinimapButton()
  if minimapButton or not Minimap then return end
  local b = CreateFrame("Button", "TenMinuteGoblinMinimapButton", Minimap)
  b:SetSize(31, 31)
  b:SetFrameStrata("MEDIUM")
  b:SetFrameLevel(8)
  b:RegisterForClicks("LeftButtonUp", "RightButtonUp")
  b:RegisterForDrag("LeftButton")
  b:SetHighlightTexture("Interface\\Minimap\\UI-Minimap-ZoomButton-Highlight")
  local background = b:CreateTexture(nil, "BACKGROUND")
  background:SetTexture("Interface\\Minimap\\UI-Minimap-Background")
  background:SetSize(24, 24)
  background:SetPoint("CENTER", 0, 1)
  local icon = b:CreateTexture(nil, "ARTWORK")
  icon:SetTexture(ICONS .. "INV_Misc_Coin_01")
  icon:SetSize(18, 18)
  icon:SetPoint("CENTER", 0, 1)
  icon:SetTexCoord(0.08, 0.92, 0.08, 0.92)
  local mask = b.CreateMaskTexture and icon.AddMaskTexture and b:CreateMaskTexture()
  if mask then
    mask:SetTexture("Interface\\CharacterFrame\\TempPortraitAlphaMask")
    mask:SetAllPoints(icon)
    icon:AddMaskTexture(mask)
  end
  local border = b:CreateTexture(nil, "OVERLAY")
  border:SetTexture("Interface\\Minimap\\MiniMap-TrackingBorder")
  border:SetSize(53, 53)
  border:SetPoint("TOPLEFT")
  b:SetScript("OnClick", function(_, button)
    if button == "RightButton" then
      G.ToggleTracker()
    else
      UI.Toggle()
    end
  end)
  b:SetScript("OnDragStart", function(self)
    self.dragging = true
    self:SetScript("OnUpdate", function(self)
      local mx, my = Minimap:GetCenter()
      local cx, cy = GetCursorPosition()
      local scale = Minimap:GetEffectiveScale()
      if not (mx and my) then return end
      local angle = math.deg(math.atan2(cy / scale - my, cx / scale - mx))
      G.db.settings.minimapAngle = angle
      PlaceMinimapButton(angle)
    end)
  end)
  b:SetScript("OnDragStop", function(self)
    self.dragging = false
    self:SetScript("OnUpdate", nil)
  end)
  b:SetScript("OnEnter", function(self)
    if not GameTooltip then return end
    GameTooltip:SetOwner(self, "ANCHOR_LEFT")
    GameTooltip:SetText("Ten Minute Goblin", 1, 0.82, 0)
    local brief = G.Brief()
    if brief then GameTooltip:AddLine(brief, 0.94, 0.86, 0.69) end
    GameTooltip:AddLine("Click \194\183 Open", 0.78, 0.78, 0.78)
    GameTooltip:AddLine("Right-click \194\183 Tracker", 0.78, 0.78, 0.78)
    GameTooltip:Show()
  end)
  b:SetScript("OnLeave", function() if GameTooltip then GameTooltip:Hide() end end)
  TrackerIgnoreNav(b)
  minimapButton = b
  PlaceMinimapButton(G.db.settings.minimapAngle)
end

function UI.MinimapButton()
  if not G.db then return end
  if G.db.settings.minimap == false then
    if minimapButton then minimapButton:Hide() end
    return
  end
  BuildMinimapButton()
  if minimapButton then minimapButton:Show() end
end
G.MinimapButton = UI.MinimapButton

-- The page with something to do right now: at the house, the mailbox or a
-- merchant, Today (its Next acts there); else the page he was on.
function UI.PageNow()
  if G.AHOpen() or G.Sell.MailOpen() or G.Sell.MerchantOpen() then
    local pick = UI.NextPick()
    if pick.ready and pick.kind ~= "go" then return "today" end
  end
  return current or "today"
end

function UI.Open(key)
  if not G.db then return end
  if not window then Build() end
  S.Fit(window, 0.95)
  if not window:IsShown() then window:Show() end
  window:Raise()
  UI.Select(key or UI.PageNow())
end

-- The house opens: the window too when he used it there last time, on the
-- page with something to do (Today, Next focused for the pad).
do
  local f = CreateFrame("Frame")
  f:RegisterEvent("AUCTION_HOUSE_SHOW")
  f:SetScript("OnEvent", function()
    -- (after Core has read the house and asked for his auctions)
    C_Timer.After(0.6, function()
      if not (G.db and G.AHOpen()) or (InCombatLockdown and InCombatLockdown()) then return end
      if UI.IsShown() then
        UI.Select(UI.PageNow())
      elseif G.db.settings.ahWindow then
        UI.Open()
      end
    end)
  end)
end

function UI.Toggle(key)
  key = ALIASES[key] or key
  if window and window:IsShown() and (key == nil or key == current) then window:Hide() return end
  UI.Open(key)
end

function UI.IsShown() return window ~= nil and window:IsShown() end

---------------------------------------------------------------------------
-- The briefing: a small card after login, when the data addon is there
---------------------------------------------------------------------------

local toast
function UI.Briefing()
  local data = P.Data()
  if not data then return end
  local brief = G.Brief()
  local notes = L.Notes(data.advice)
  if not brief and #notes == 0 then return end
  if not toast then
    toast = CreateFrame("Frame", "TenMinuteGoblinBriefing", UIParent, "BackdropTemplate")
    toast:SetSize(340, 120)
    toast:SetPoint("TOP", 0, -120)
    toast:SetFrameStrata("HIGH")
    S.Chrome(toast, "Goblin")
    local inset = S.INSET
    toast.body = CreateFrame("Frame", nil, toast)
    toast.body:SetPoint("TOPLEFT", inset.left, -inset.top)
    toast.body:SetPoint("BOTTOMRIGHT", -inset.right, inset.bottom)
    local back = S.Surface(toast.body, "BACKGROUND", -3, 0.95)
    back:SetAllPoints()
    back:SetAlpha(0.9)
    S.Role(toast.body, "card", { textures = { back } })
    toast.lines = {}
    for i = 1, 4 do
      toast.lines[i] = S.Text(toast.body, "", 10, -6 - (i - 1) * 16, 290, i == 1 and 13 or 11, i == 1 and S.YELLOW or S.GREY)
      toast.lines[i]:SetWordWrap(false)
    end
    toast.open = S.Primary(S.NewButton(toast.body, "Open", nil, nil, 90, function() toast:Hide(); UI.Open("today") end, 12, 24))
    toast.open:SetPoint("BOTTOMRIGHT", -6, 4)
    toast.age = S.Text(toast.body, "", nil, nil, 150, 10, S.DIM)
    toast.age:SetPoint("BOTTOMLEFT", 10, 10)
    table.insert(UISpecialFrames, "TenMinuteGoblinBriefing")
  end
  local lines = { brief or "Notes" }
  for _, note in ipairs(notes) do table.insert(lines, note) end
  for i, line in ipairs(toast.lines) do line:SetText(lines[i] or "") end
  toast:SetHeight(S.INSET.top + S.INSET.bottom + 16 * math.max(math.min(#lines, #toast.lines), 1) + 40)
  toast.age:SetText("Calls " .. L.AgeText(data.age))
  toast:Show()
  S.FadeIn(toast, 0.3)
  UI.Tracker()
end
