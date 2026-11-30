-- lua5.1 tests\test_pad.lua [addon folder]: Pad.lua against stand-in frames
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
local G = TenMinuteGoblin
local L = G.Logic
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end

local function Frame(parent)
  local f = { parent = parent, shown = true }
  function f:GetParent() return self.parent end
  function f:IsShown() return self.shown end
  function f:SetShown(on) self.shown = on and true or false end
  function f:Click() self.clicks = (self.clicks or 0) + 1; if self.onClick then self.onClick() end end
  return f
end

local ROWS = 9
local UI = { ROWS = ROWS, PAGES = { { key = "today" }, { key = "deals" }, { key = "money" } } }
G.UI, G.Skin = UI, { INSET = { left = 26 }, ShowTooltip = function() end }
local pages, current = {}, "today"
local function Page(key, spec)
  local page = Frame(nil)
  page.key, page.offset, page.stack, page.thumb, page.action = key, 0, {}, Frame(), Frame()
  page.action.shown = false
  local models = {}
  for c in spec:gmatch(".") do
    models[#models + 1] = c == "L" and { section = true } or {}
  end
  page.view = { rows = models }
  page.rows = {}
  for i = 1, ROWS do
    local row = Frame(page)
    row.slot = i
    for _, kind in ipairs({ "done", "later", "pass", "keep", "again", "pin" }) do row[kind] = Frame(row) end
    page.rows[i] = row
  end
  pages[key] = page
  return page
end
function UI.Draw(page)
  for i, row in ipairs(page.rows) do
    local m = page.view.rows[page.offset + i]
    row.model = m
    row.shown = m ~= nil
    row.padSkip = (m and m.section and not m.onClick) or nil
  end
end
function UI.Current() return pages[current], current end
function UI.Select(key) current = key end
function UI.Back(page) table.remove(page.stack) end

local today = Page("today", "LrrrLrrrrrrrrrLrr")
local deals = Page("deals", "rrrrrrrrrrrrrrrrrrrr")
local money = Page("money", "rr")
money.periods = { buttons = {}, index = 1 }
local function Pick(buttons, i) for j, b in ipairs(buttons) do b.selected = j == i end end
for i = 1, 4 do money.periods.buttons[i] = Frame(money); money.periods.buttons[i].onClick = function() Pick(money.periods.buttons, i) end end
Pick(money.periods.buttons, 1)
local ledger = Page("craft", "rrrrrrrrrrrrrr")
ledger.extras = { Frame(ledger) }
UI.PAGES[#UI.PAGES + 1] = { key = "craft" }
UI.Draw(today); UI.Draw(deals); UI.Draw(money); UI.Draw(ledger)

local opts
local pad = { focus = nil }
function pad:Set(c) self.focus = c end
function pad:Refresh() end
MimezuPad = { Attach = function(_, o) opts = o; return pad end }
local window = Frame(nil)
window.version = Frame(window)
local tabs = { today = Frame(window), deals = Frame(window) }
dofile(folder .. "/Pad.lua")
UI.AttachPad(window, pages, tabs)
eq(tabs.today.padSkip, true, "tabs out of the ring")
eq(today.thumb.padSkip, true, "the thumb out of the ring")

-- first: the first row, past the label
eq(opts.first(), today.rows[2], "first: the first row under the label")
-- Sell at the house: its live press first (A, A, A posts the queue)
local press = Frame(today)
function press:IsEnabled() return self.enabled ~= false end
today.bar = { first = press }
eq(opts.first(), press, "first: the bar's live press")
press.enabled = false
eq(opts.first(), today.rows[2], "a press that can't act: the first row again")
today.bar = nil

-- down at the bottom row scrolls one
pad:Set(today.rows[9])
eq(today.rows[9].padEdge("down"), true, "down at the edge handled")
eq(today.offset, 1, "the list scrolled one")
eq(pad.focus, today.rows[9], "the focus on the bottom frame")
-- down from a Done button: the next row's Done
eq(today.rows[9].done.padEdge("down"), true, "down from Done handled")
eq(pad.focus, today.rows[9].done, "the focus on the next row's Done")
-- left / right: the library's
eq(today.rows[3].padEdge("left"), false, "left passes to the pick")
-- up at the top of the list: nothing (the header's)
today.offset = 0; UI.Draw(today)
eq(today.rows[2].padEdge("up"), false, "up over the top label: the pick")

-- L2 / R2 on Today: the next section's first row, at the top
pad:Set(today.rows[2])
eq(opts.hasGroups(), true, "Today has groups")
eq(opts.groups(1), true, "R2 handled")
eq(today.offset, 4, "the next section at the top")
eq(opts.first(), today.rows[2], "the focus on its first row")
eq(opts.words().PADTRIGGERS, "Groups", "the word: Groups")
eq(opts.words().PAD3, "Done", "X: Done")
pad:Set(today.rows[2]); today.offset = 0; UI.Draw(today)
eq(opts.groups(-1), false, "L2 from the first group: false, nothing stepped")
eq(today.offset, 0, "the list stays")

-- Deals: pages
current = "deals"
pad:Set(deals.rows[3])
eq(opts.words().PADTRIGGERS, "Pages", "the word: Pages")
opts.groups(1)
eq(deals.offset, 9, "a page down")
eq(opts.first(), deals.rows[3], "the row's place kept")

-- Money: the period
current = "money"
eq(opts.hasGroups(), true, "Money has periods")
opts.groups(-1)
eq(money.periods.buttons[4].selected, true, "the period wraps back")
eq(opts.words().PADTRIGGERS, "Groups", "Money: the periods are its groups")

-- Craft with one profession: its long list pages
current = "craft"
pad:Set(ledger.rows[1])
eq(opts.hasGroups(), true, "one profession, a long list: pages")
eq(opts.words().PADTRIGGERS, "Pages", "the word: Pages")
opts.groups(1)
eq(ledger.offset, 5, "a page down the recipes")
eq(ledger.extras[1].clicks, nil, "the one profession is not clicked")

-- a page with a panel on top (Today's Next): eight rows, the list scrolls at the eighth
local paneled = Page("paneled", "rrrrrrrrrrrrrrrrrrrr")
paneled.rows[9] = nil
UI.Draw(paneled)
dofile(folder .. "/Pad.lua")
UI.AttachPad(window, pages, tabs)
current = "paneled"
pad:Set(paneled.rows[8])
eq(paneled.rows[8].padEdge("down"), true, "down at the eighth row handled")
eq(paneled.offset, 1, "the shorter list scrolled one")
eq(pad.focus, paneled.rows[8], "the focus stays on the last frame")
paneled.offset = 0; UI.Draw(paneled)
opts.groups(1)
eq(paneled.offset, 8, "a page is eight rows")

-- B: a sub-list goes up, the top closes
today.stack = { {} }
current = "today"
eq(opts.back(), true, "B in a sub-list: up")
eq(opts.back(), false, "B at the top: close")

-- L1 / R1 wrap
current = "today"; opts.tabs(-1); eq(current, "craft", "L1 wraps to the last tab")

-- onActive: the version text steps aside
opts.onActive(true); eq(window.version.shown, false, "legend on: version hidden")
opts.onActive(false); eq(window.version.shown, true, "legend off: version back")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
