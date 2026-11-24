-- The window: one Legacy frame, side tabs (Today, Deals, Vendor, Ledger,
-- Money), one row widget for every list, fixed pages (no scrolling, so the
-- gamepad's smart navigation walks the rows), and the login briefing.
local G = TenMinuteGoblin
local L, P, M, S = G.Logic, G.Prices, G.MoneyLog, G.Skin
local UI = {}
G.UI = UI

local W, H = 700, 470          -- a page's area
local HEADER = 34
local ROW_H, ROWS = 38, 9
local ICONS = "Interface\\Icons\\"
local PAGES = {
  { key = "today", name = "Today", icon = ICONS .. "INV_Misc_Coin_01" },
  { key = "deals", name = "Deals", icon = ICONS .. "INV_Misc_Bag_10_Blue" },
  { key = "vendor", name = "Vendor", icon = ICONS .. "INV_Misc_Coin_17" },
  { key = "ledger", name = "Ledger", icon = ICONS .. "Trade_BlackSmithing" },
  { key = "money", name = "Money", icon = ICONS .. "INV_Misc_Coin_02" },
}

local window, content, tabs, pages, current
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
  S.Tooltip(b, tip)
  b:SetScript("OnEnter", S.ShowTooltip)
  b:SetScript("OnLeave", S.HideTooltip)
  return b
end

local function NewRow(parent, index)
  local row = CreateFrame("Button", nil, parent, "BackdropTemplate")
  row:SetSize(W - 20, ROW_H - 2)
  row:SetPoint("TOPLEFT", 10, -(HEADER + 6 + (index - 1) * ROW_H))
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
  row.icon = row:CreateTexture(nil, "ARTWORK")
  row.icon:SetSize(26, 26)
  row.icon:SetPoint("LEFT", 8, 0)
  row.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  row.name = S.Text(row, "", nil, nil, 290, 13, S.GOLD)
  row.name:SetPoint("TOPLEFT", 42, -5)
  row.name:SetWordWrap(false)
  row.sub = S.Text(row, "", nil, nil, 290, 10, S.GREY)
  row.sub:SetPoint("TOPLEFT", 42, -20)
  row.sub:SetWordWrap(false)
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
    local m = self.model
    if not (m and (m.tip or (m.name and self.name:IsTruncated()))) then return end
    GameTooltip:SetOwner(self, "ANCHOR_RIGHT")
    GameTooltip:SetText(m.name or "", 1, 0.82, 0)
    if m.tip then GameTooltip:AddLine(m.tip, 1, 1, 1, true) end
    GameTooltip:Show()
  end)
  row:SetScript("OnLeave", function() GameTooltip:Hide() end)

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
    local calls = m.call ~= nil and not m.done
    self.done:SetShown(calls); self.later:SetShown(calls); self.pass:SetShown(calls)
    self.again:SetShown(m.again ~= nil)
    self.tick:SetShown(m.done == true and m.again == nil)
    self.chevron:SetShown(m.section == true and m.onClick ~= nil and m.b == nil)
    if calls then
      local shift = 8 + 3 * SMALL_SIZE + 2 * 4 + 10 -- past the three buttons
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
  page.title = S.Heading(page, def.name, 10, -8, (def.key == "today" or def.key == "money") and (W - 350) or (W - 20))
  page.title.rule:SetWidth(W - 20)
  page.right = S.Text(page, "", nil, nil, 300, 11, S.GREY)
  page.right:SetPoint("TOPRIGHT", -12, -8)
  page.right:SetJustifyH("RIGHT")
  page.right:SetWordWrap(false)
  page.rows = {}
  for i = 1, ROWS do page.rows[i] = NewRow(page, i) end
  page.empty = S.Note(page, 20, -(HEADER + 30), W - 40, 2, 14, S.GREY)
  page.empty:SetJustifyH("CENTER")
  page.action = S.NewButton(page, "Scan", nil, nil, 120, nil, 13, 30)
  page.action:SetPoint("TOP", page.empty, "BOTTOM", 0, -10)
  page.action:Hide()
  page.back = S.NewButton(page, "Back", 10, -(H - 30), 90, function() UI.Back(page) end, 12, 26)
  page.more = S.NewButton(page, "More", nil, nil, 90, function() page.pageIndex = (page.pageIndex or 1) + 1; UI.Draw(page, true) end, 12, 26)
  page.more:SetPoint("BOTTOMRIGHT", -10, 4)
  page.prev = S.NewButton(page, "Previous", nil, nil, 90, function() page.pageIndex = math.max(1, (page.pageIndex or 1) - 1); UI.Draw(page, true) end, 12, 26)
  page.prev:SetPoint("RIGHT", page.more, "LEFT", -6, 0)
  page.count = S.Text(page, "", nil, nil, 60, 11, S.DIM)
  page.count:SetPoint("RIGHT", page.prev, "LEFT", -8, 0)
  page.count:SetJustifyH("RIGHT")
  -- the bottom line: ages and the day's gain, where a mode control leaves no room at the top
  page.status = S.Text(page, "", nil, nil, 320, 10, S.DIM)
  page.status:SetPoint("BOTTOMLEFT", 14, 12)
  page.status:SetWordWrap(false)
  page.stack = {}
  return page
end

-- A view: { title, rows = { models }, empty = "text", action = { label, fn },
-- right = "text" (top right), status = "text" (bottom left) }
-- The page fades in when the player moves (a tab, a sub-list, a page), not
-- when its numbers refresh behind him.
function UI.Show(page, view, push, animate)
  if push and page.view then table.insert(page.stack, page.view) end
  page.view = view
  page.pageIndex = 1
  UI.Draw(page, animate or push)
end

function UI.Back(page)
  local previous = table.remove(page.stack)
  if previous then
    page.view = previous
    page.pageIndex = 1
    UI.Draw(page, true)
  end
end

function UI.Draw(page, animate)
  local view = page.view or { rows = {} }
  page.title:SetText(view.title or page.def.name)
  page.right:SetText(view.right or "")
  page.status:SetText(view.status or "")
  page.status:ClearAllPoints()
  page.status:SetPoint("BOTTOMLEFT", #page.stack > 0 and 110 or 14, 12)
  local rows, index, pageCount = L.Page(view.rows or {}, page.pageIndex or 1, ROWS)
  page.pageIndex = index
  for i, row in ipairs(page.rows) do row:Set(rows[i]) end
  local none = #(view.rows or {}) == 0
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
  page.more:SetShown(pageCount > 1 and index < pageCount)
  page.prev:SetShown(pageCount > 1 and index > 1)
  page.count:SetText(pageCount > 1 and (index .. " / " .. pageCount) or "")
  for _, extra in ipairs(page.extras or {}) do extra:SetShown(#page.stack == 0) end
  if animate then S.FadeIn(page, 0.1) end
end

---------------------------------------------------------------------------
-- Row models (the one place lists become rows)
---------------------------------------------------------------------------

local WORD_COLORS = { Post = S.GREEN, Hold = { 0.94, 0.75, 0.38 }, Vendor = S.GREY, Make = S.GREEN, Wait = { 0.94, 0.75, 0.38 }, Skip = S.DIM, Fast = S.GREEN, Slow = { 0.94, 0.75, 0.38 }, ["?"] = S.DIM }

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

-- A call: "Buy 20 · Market thin" with the price in its own column and
-- Done / Later / Pass.
local function CallModel(call)
  local name = call.name or (call.id and G.ItemName(call.id)) or (call.recipe and tostring(call.recipe)) or L.ACT_WORDS[call.act] or ""
  local sub = L.CallVerb(call)
  local tag = L.CallTag(call)
  if tag then sub = "|cff9ad7ff" .. tag .. "|r  \194\183  " .. sub end
  if call.why then sub = sub .. "  \194\183  " .. call.why end
  if call.where and call.act ~= "buy" then sub = sub .. "  \194\183  " .. call.where end
  local item = call.id and P.DataItem(call.id)
  -- "If you have" is the analyser's hedge; a post or hold is only shown when he has it
  local note = call.note
  if note == "If you have" and (call.act == "post" or call.act == "hold") then note = nil end
  if note then sub = sub .. "  \194\183  " .. note end
  local risk = call.risk or (item and item.risk)
  if risk == "mid" or risk == "high" then sub = sub .. "  |cff808080risk " .. risk .. "|r" end
  local word, color
  if item and item.sells then word, color = SellsWord(item.sells) elseif call.id then word, color = SellsWord((P.Sells(call.id))) end
  return {
    icon = call.id and ItemIcon(call.id) or (call.key == "farm" and ICONS .. "INV_Pick_02") or (call.act == "visit" and ICONS .. "INV_Misc_Coin_17") or ICONS .. "INV_Misc_Note_01",
    name = name, sub = sub, word = word, wordColor = color,
    a = call.price and L.MoneyColor(call.price) or nil, aLabel = (call.act == "buy") and "Max" or "Price",
    b = call.gain and L.Gain(call.gain) or nil, bLabel = call.key == "farm" and "Per hour" or "Gain", bColor = S.GREEN,
    call = call, done = call.done ~= nil,
    onClick = function() if G.DoCall(call) == "ah" then G.Print("Open the auction house") end end,
    tip = note,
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

local function FlipModel(flip)
  return {
    icon = ItemIcon(flip.id), name = flip.name,
    a = L.MoneyColor(flip.now), aLabel = "AH", b = L.MoneyColor(flip.vendor), bLabel = "Vendor",
    word = L.Gain(flip.gain), wordColor = S.GREEN, onClick = Open(flip.name),
  }
end

-- A bag item judged: its count, the craft word, the analyser's why. An item
-- under an open hold call carries the call, so it can be put off or passed.
local function BagModel(row)
  local sub = row.count .. " in bags"
  if row.craft then sub = sub .. "  \194\183  " .. row.craft end
  if row.note then sub = sub .. "  \194\183  " .. row.note end
  local word, color = SellsWord(row.sells)
  return {
    icon = row.icon, name = row.suffix and (row.name .. " " .. row.suffix) or row.name, sub = sub,
    word = row.held and "Flip" or row.word, wordColor = WORD_COLORS[row.word] or S.GREY,
    a = row.now and L.MoneyColor(row.now) or nil, aLabel = "Now", b = row.usual and L.MoneyColor(row.usual) or nil, bLabel = "Usual",
    onClick = Open(row.suffix and (row.name .. " " .. row.suffix) or row.name), tip = "Sells " .. word,
    call = row.call, id = row.id,
  }
end

local function RecipeModel(r)
  local name = r.name or "?"
  if r.who then name = name .. "  |cff808080" .. r.who .. "|r" end
  local word, color = r.signal, WORD_COLORS[r.signal]
  local sub = (r.sellsLevel and ("Sells " .. L.SellsWord(r.sellsLevel)) or "Sells ?") .. (r.incomplete and "  \194\183  cost ?" or "")
  local live = G.LiveText(r.liveAt)
  if live then sub = sub .. "  |cff808080" .. live .. "|r" end
  return {
    icon = r.icon or ItemIcon(r.out), name = name, sub = sub, word = word, wordColor = color,
    a = L.MoneyColor(r.cost), aLabel = "Cost", b = r.profit and L.Gain(r.profit) or (r.sells and L.MoneyColor(r.sells)) or nil,
    bLabel = r.profit and "Profit" or "Sells", bColor = r.profit and (r.profit > 0 and S.GREEN or S.RED) or S.WHITE,
    onClick = Open(G.ItemName(r.out)), tip = "Sells for " .. L.Money(r.sells),
  }
end

local function VisitModel(v)
  return {
    icon = ICONS .. "INV_Misc_Coin_17", name = v.name, sub = v.zone .. "  \194\183  " .. v.why,
    b = L.Gain(v.gain), bLabel = "Gain", bColor = S.GREEN, done = v.done,
    word = v.done and "Visited" or nil, wordColor = S.DIM,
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

-- "+12s today · Calls 3h · Prices 2h": the day's gain, the analyser's age,
-- the price source's age.
local function Right()
  local data = P.Data()
  local text = P.SourceText()
  if data then text = "Calls " .. L.AgeText(data.age) .. "  \194\183  " .. text end
  local gain = L.SessionGain(G.session.startMoney, GetMoney())
  if gain and gain ~= 0 then text = L.Gain(gain) .. " today  \194\183  " .. text end
  return text
end

-- The empty line and its button when there are no prices yet: the one next
-- step is the auction house, then a scan.
local function ScanEmpty(withPrices)
  if P.Source() then return withPrices, nil end
  if G.AHOpen() then return "Scan first", { label = "Scan", fn = G.StartScan } end
  return "Open the auction house", nil
end

local function BagLists()
  local lists = { Post = {}, Hold = {}, Vendor = {} }
  for _, row in ipairs(G.BagRows()) do
    local list = lists[row.word]
    if list then table.insert(list, BagModel(row)) end
  end
  return lists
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

-- The call sheet, in the order he works: the plan line, the calls, then the
-- lists (Hold, Post, Vendor, Deals, Vendor flips, Craft, Visit), then the
-- notes and the day's log.
function UI.TodayView(page)
  local rows = {}
  local data = P.Data()
  local mine, others = G.Calls()
  local plan = L.PlanText(data and data.advice, G.Mode())
  if plan then table.insert(rows, { name = plan, section = true, icon = ICONS .. "INV_Misc_Map_01" }) end
  local actable, holds = L.SplitHolds(mine)
  for _, call in ipairs(actable) do table.insert(rows, CallModel(call)) end
  -- One Hold list: bag items judged Hold (the analyser's holds among them,
  -- with their why) plus held items that sit in the bank, mail or auctions.
  local lists = BagLists()
  local holdRows = lists.Hold
  local inBags = G.me.inventory.bags
  for _, call in ipairs(holds) do
    if not (call.id and inBags[call.id]) then table.insert(holdRows, CallModel(call)) end
  end
  if #holdRows > 0 then
    table.insert(rows, Section("Hold", #holdRows, function()
      UI.Show(page, { title = "Hold", rows = holdRows, right = Right() }, true)
    end))
  end
  for _, entry in ipairs({ { "Post", "Post" }, { "Vendor", "Vendor" } }) do
    local label, key = entry[1], entry[2]
    if #lists[key] > 0 then
      table.insert(rows, Section(label, #lists[key], function()
        UI.Show(page, { title = label, rows = lists[key], right = Right() }, true)
      end))
    end
  end
  local holding = L.Holding(G.db.calls)
  if #holding > 0 then
    table.insert(rows, Section("Holding", #holding, function()
      local list = {}
      for _, h in ipairs(holding) do
        table.insert(list, { icon = ItemIcon(h.id), name = h.id and G.ItemName(h.id) or h.call, sub = h.qty .. " held for a flip",
          a = L.MoneyColor(h.paid), aLabel = "Paid", word = "Flip", wordColor = { 0.6, 0.84, 1 } })
      end
      UI.Show(page, { title = "Holding", rows = list }, true)
    end))
  end
  local results = G.scan.results
  if results then
    local proven = L.RankDeals(results.deals, G.db.settings.showUnproven)
    if #proven > 0 then table.insert(rows, Section("Deals", #proven, function() UI.Select("deals") end)) end
    if #results.flips > 0 then table.insert(rows, Section("Vendor flips", #results.flips, function() UI.Select("vendor") end)) end
  end
  local makes = 0
  for _, r in ipairs(G.LedgerRows()) do if r.signal == "Make" then makes = makes + 1 end end
  if makes > 0 then table.insert(rows, Section("Craft", makes, function() UI.Select("ledger") end)) end
  local visits = 0
  for _, v in ipairs(G.VisitList()) do if not v.done then visits = visits + 1 end end
  if visits > 0 then table.insert(rows, Section("Visit", visits, function() UI.Select("vendor") end)) end
  if #others > 0 then
    table.insert(rows, Section("Other chars", #others, function()
      local list = {}
      for _, call in ipairs(others) do
        local m = CallModel(call)
        m.sub = (call.who or "") .. "  \194\183  " .. (m.sub or "")
        table.insert(list, m)
      end
      UI.Show(page, { title = "Other chars", rows = list }, true)
    end))
  end
  for _, note in ipairs(L.Notes(data and data.advice)) do
    table.insert(rows, { name = note, section = true, icon = ICONS .. "INV_Misc_Note_02" })
  end
  local counts = DayCounts()
  if counts then table.insert(rows, Section("Today's calls", nil, function() UI.Show(page, UI.DayView(page), true) end, counts)) end
  local empty, action = ScanEmpty("Nothing to do")
  return { title = G.Brief() or "Today", status = Right(),
    rows = rows, empty = empty, action = action }
end

-- A remembered call as a row: its words from the seen store, the outcome.
local function SeenModel(entry, state)
  local info, o = entry.info, entry.outcome
  local name = info.name or (info.id and G.ItemName(info.id)) or L.ACT_WORDS[info.act] or entry.call
  local sub = L.CallText({ act = info.act, key = info.key, qty = info.qty, price = info.price })
  if o and o.paid then sub = sub .. "  \194\183  paid " .. L.Money(o.paid) end
  if o and (o.net or o.got) then sub = sub .. "  \194\183  got " .. L.Money(o.net or L.Net(o.got)) end
  local m = {
    icon = info.id and ItemIcon(info.id) or ICONS .. "INV_Misc_Note_01", name = name, sub = sub,
    b = info.gain and L.Gain(info.gain) or nil, bLabel = "Gain", bColor = S.GREEN,
    word = L.GROUP_LABELS[state], wordColor = state == "done" and S.GREEN or state == "open" and S.YELLOW or S.DIM,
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
  return { title = "Today's calls", rows = rows, empty = "No calls yet" }
end

---------------------------------------------------------------------------
-- Deals, Vendor, Ledger, Money
---------------------------------------------------------------------------

-- The analyser's buy calls first, then the live dips that pass its rules.
function UI.DealsView(page)
  local results = G.scan.results
  local rows = {}
  local raw = P.env.data()
  local budget = type(raw) == "table" and tonumber(raw.budget) or nil
  local taken = {}
  local mine = G.Calls()
  for _, call in ipairs(mine) do
    if call.key == "buy" and call.done == nil and call.id then
      taken[call.id] = true
      table.insert(rows, CallModel(call))
    end
  end
  local deals, hidden = L.DealFilter(results and results.deals or {}, {
    budget = budget, showUnproven = G.db.settings.showUnproven, taken = taken,
    item = function(id) return (P.DataItem(id)) end,
  }, G.Rules())
  for _, deal in ipairs(deals) do table.insert(rows, DealModel(deal)) end
  local right = P.SourceText()
  if budget then right = "Budget " .. L.Money(budget) .. "  \194\183  " .. right end
  local status = hidden > 0 and (hidden .. " hidden") or nil
  local empty, action = ScanEmpty(G.scan.running and "Looking\226\128\166" or (hidden > 0 and "No safe buy" or "No deals today"))
  return { title = "Deals", rows = rows, right = right, status = status, empty = empty, action = action }
end

function UI.VendorView(page)
  local rows = {}
  local results = G.scan.results
  local flips = results and results.flips or {}
  if #flips > 0 then
    table.insert(rows, Section("Below vendor price", #flips))
    for i = 1, math.min(#flips, 6) do table.insert(rows, FlipModel(flips[i])) end
    if #flips > 6 then
      table.insert(rows, Section("All", #flips, function()
        local list = {}
        for _, f in ipairs(flips) do table.insert(list, FlipModel(f)) end
        UI.Show(page, { title = "Below vendor price", rows = list }, true)
      end))
    end
  end
  local visits = G.VisitList()
  if #visits > 0 then
    table.insert(rows, Section("Visit", #visits))
    for _, v in ipairs(visits) do table.insert(rows, VisitModel(v)) end
  end
  local empty, action = ScanEmpty("Nothing today")
  return { title = "Vendor", rows = rows, right = P.SourceText(), empty = empty, action = action }
end

function UI.LedgerView(page)
  local professions = G.Professions()
  local chosen = page.profession
  if chosen and not tContains(professions, chosen) then chosen = nil end
  page.profession = chosen or professions[1]
  local rows = {}
  for _, r in ipairs(G.LedgerRows(page.profession)) do table.insert(rows, RecipeModel(r)) end
  UI.ProfessionTabs(page, professions)
  return { title = page.profession or "Ledger", rows = rows, right = P.SourceText(),
    empty = #professions == 0 and "Open a profession" or "No recipes" }
end

function UI.ProfessionTabs(page, professions)
  page.extras = page.extras or {}
  for _, b in ipairs(page.extras) do b:Hide() end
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
    b:Show()
    x = x + 114
  end
end

local PERIOD_INDEX = { today = 1, week = 2, month = 3, all = 4 }

function UI.MoneyView(page)
  page.period = page.period or "today"
  local today = M.Day(Now())
  local store = page.char and G.MoneyStore(page.char) or G.MoneyAll()
  local sum = M.Sum(store, M.From(page.period, today), today)
  local rows = {}
  if sum.inTotal > 0 then
    table.insert(rows, { name = "In", section = true, b = L.MoneyColor(sum.inTotal), bLabel = "Total", bColor = S.GREEN })
    for _, r in ipairs(M.Rows(sum, "in")) do
      table.insert(rows, { name = r.label, icon = ICONS .. "INV_Misc_Coin_01", b = L.MoneyColor(r.amount), bLabel = "In" })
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
    table.insert(rows, { name = "Calls", sub = callsN .. " this week", icon = ICONS .. "INV_Misc_Note_01", b = L.Gain(callsProfit), bLabel = "Profit", bColor = callsProfit >= 0 and S.GREEN or S.RED })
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
  UI.CharFilter(page)
  local rate = G.SessionRate()
  local title = "Money"
  if #rows > 0 then
    title = title .. "  \194\183  Net " .. L.Gain(sum.net)
    if rate then title = title .. "  \194\183  " .. L.Gain(rate) .. "/h" end
  end
  page.periods:Select(PERIOD_INDEX[page.period])
  return { title = title, rows = rows, empty = "Nothing yet" }
end

-- All / one character, when there is more than one.
function UI.CharFilter(page)
  local chars = G.Chars()
  if not page.charButton then
    page.charButton = S.NewButton(page, "All", nil, nil, 120, nil, 12, 26)
    page.charButton:SetPoint("LEFT", page.periods.buttons[#page.periods.buttons], "RIGHT", 8, 0)
    table.insert(page.extras, page.charButton)
  end
  page.charButton:SetShown(#chars > 1)
  local label = "All"
  for _, c in ipairs(chars) do if c.key == page.char then label = c.name end end
  page.charButton.label:SetText(label)
  page.charButton:SetScript("OnClick", function()
    local index = 0
    for i, c in ipairs(chars) do if c.key == page.char then index = i end end
    local nextChar = chars[index + 1]
    page.char = nextChar and nextChar.key or nil
    UI.Refresh()
  end)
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
-- The window
---------------------------------------------------------------------------

local VIEWS = { today = UI.TodayView, deals = UI.DealsView, vendor = UI.VendorView, ledger = UI.LedgerView, money = UI.MoneyView }

function UI.Refresh()
  if not (window and window:IsShown() and current) then return end
  local page = pages[current]
  if #page.stack > 0 then
    -- a sub-list stays; only its numbers refresh on the next open
    UI.Draw(page)
    return
  end
  UI.Show(page, VIEWS[current](page))
end

function UI.Select(key)
  if not pages[key] then key = "today" end
  current = key
  for k, page in pairs(pages) do
    page:SetShown(k == key)
    tabs[k]:SetOn(k == key)
  end
  local page = pages[key]
  page.stack = {}
  if key == "deals" or key == "vendor" or key == "today" then
    G.Scan(function() if current == key then UI.Refresh() end end)
  end
  UI.Show(page, VIEWS[key](page), nil, true)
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
  S.Chrome(window, "Ten Minute Goblin")
  content = CreateFrame("Frame", nil, window)
  content:SetPoint("TOPLEFT", inset.left, -inset.top)
  content:SetSize(W, H)
  local back = S.Surface(content, "BACKGROUND", -3, 0.95)
  back:SetAllPoints()
  back:SetAlpha(0.9)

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
  -- Today: the goblin mode; Money: periods
  pages.today.mode = ModeControl(pages.today)
  pages.today.extras = {}
  for _, b in ipairs(pages.today.mode.buttons) do table.insert(pages.today.extras, b) end
  pages.money.periods = S.Segments(pages.money, { "Today", "Week", "Month", "All" }, 10, -(H - 32), 320, 26, function(index)
    pages.money.period = M.PERIODS[index]
    UI.Refresh()
  end)
  pages.money.extras = {}
  for _, b in ipairs(pages.money.periods.buttons) do table.insert(pages.money.extras, b) end
  pages.money.back:Hide()
  pages.deals.unproven = S.NewButton(pages.deals, "Unproven", 10, -(H - 32), 110, function()
    G.db.settings.showUnproven = not G.db.settings.showUnproven
    S.SetSelected(pages.deals.unproven, G.db.settings.showUnproven)
    UI.Refresh()
  end, 12, 26)
  S.SetSelected(pages.deals.unproven, G.db.settings.showUnproven)
  pages.deals.extras = { pages.deals.unproven }

  window.version = S.Text(window, "", nil, nil, 120, 10, S.DIM)
  window.version:SetPoint("BOTTOMLEFT", inset.left + 6, 4)
  local version = C_AddOns and C_AddOns.GetAddOnMetadata and C_AddOns.GetAddOnMetadata("TenMinuteGoblin", "Version")
  window.version:SetText(type(version) == "string" and ("v" .. version) or "")

  window:SetScript("OnShow", function()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_OPEN) end
    pages.today.mode:Select(G.Mode())
  end)
  window:SetScript("OnHide", function()
    if PlaySound and SOUNDKIT then PlaySound(SOUNDKIT.IG_CHARACTER_INFO_CLOSE) end
  end)
  table.insert(UISpecialFrames, "TenMinuteGoblinFrame")
  S.RegisterWindow(window)
  window:Hide()
  G.OnChange(function(what)
    if what.mode and pages.today.mode then pages.today.mode:Select(G.Mode()) end
    if what.prices and window:IsShown() and (current == "deals" or current == "vendor" or current == "today") then
      G.Scan(function() UI.Refresh() end)
    end
    UI.Refresh()
  end)
end

---------------------------------------------------------------------------
-- The call tracker: the open calls on screen, quest-tracker style
---------------------------------------------------------------------------

local tracker
local TRACKER_W, LINE_H, MAX_LINES = 260, 18, 6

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
      Celebrate(line, L.TrackerLine(celebrating, celebrating.id and G.ItemName(celebrating.id)))
      line.call = nil
      shown = shown + 1
    elseif call then
      line.text:SetText(L.TrackerLine(call, call.id and G.ItemName(call.id)))
      S.Color(line.text, S.GOLD)
      line.tick:Hide(); line.dot:Show()
      line.call = call
      line:SetAlpha(1)
      line:Show()
      shown = shown + 1
    elseif more then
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

function UI.Open(key)
  if not G.db then return end
  if not window then Build() end
  S.Fit(window, 0.95)
  if not window:IsShown() then window:Show() end
  window:Raise()
  UI.Select(key or current or "today")
end

function UI.Toggle(key)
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
    toast.lines = {}
    for i = 1, 4 do
      toast.lines[i] = S.Text(toast.body, "", 10, -6 - (i - 1) * 16, 290, i == 1 and 13 or 11, i == 1 and S.YELLOW or S.GREY)
      toast.lines[i]:SetWordWrap(false)
    end
    toast.open = S.NewButton(toast.body, "Open", nil, nil, 90, function() toast:Hide(); UI.Open("today") end, 12, 24)
    toast.open:SetPoint("BOTTOMRIGHT", -6, 4)
    toast.age = S.Text(toast.body, "", nil, nil, 150, 10, S.DIM)
    toast.age:SetPoint("BOTTOMLEFT", 10, 10)
    table.insert(UISpecialFrames, "TenMinuteGoblinBriefing")
  end
  local lines = { brief or "Notes" }
  for _, note in ipairs(notes) do table.insert(lines, note) end
  for i, line in ipairs(toast.lines) do line:SetText(lines[i] or "") end
  toast:SetHeight(S.INSET.top + S.INSET.bottom + 16 * math.max(#lines, 1) + 40)
  toast.age:SetText("Calls " .. L.AgeText(data.age))
  toast:Show()
  S.FadeIn(toast, 0.3)
  UI.Tracker()
end
