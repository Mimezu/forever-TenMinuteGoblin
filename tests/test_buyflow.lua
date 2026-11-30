-- lua5.1 tests\test_buyflow.lua [addon folder]: Buy.lua's presses against a
-- stand-in house. One protected call a press, never above the max, never
-- past the qty or the cap, the 15 s window, the quote check, the receipt.
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
local G = TenMinuteGoblin
local L = G.Logic
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end

-- the world --------------------------------------------------------------------
local clock, gold, fighting, ahOpen = 1000, 1000000, false, true
local bags = {}
local timers = {}
function GetTime() return clock end
function time() return 5000000 + clock end
function GetMoney() return gold end
function InCombatLockdown() return fighting end
C_Timer = { After = function(_, fn) table.insert(timers, fn) end }
local function RunTimers() local t = timers; timers = {}; for _, fn in ipairs(t) do fn() end end
C_Item = { GetItemCount = function(id) return bags[id] or 0 end }
local frames = {}
function CreateFrame()
  local f = { scripts = {}, events = {} }
  function f:SetScript(k, fn) self.scripts[k] = fn end
  function f:RegisterEvent(e) self.events[e] = true end
  table.insert(frames, f)
  return f
end
local function Fire(event, ...)
  for _, f in ipairs(frames) do if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end end
end
local function Tick(seconds)
  clock = clock + seconds
  for _, f in ipairs(frames) do if f.scripts.OnUpdate then f.scripts.OnUpdate(f, 1) end end
end

-- the house: every protected call is logged
local log = {}
C_AuctionHouse = {
  IsThrottledMessageSystemReady = function() return true end,
  PlaceBid = function(id, amount) table.insert(log, { "PlaceBid", id, amount }) end,
  StartCommoditiesPurchase = function(id, qty) table.insert(log, { "Start", id, qty }) end,
  ConfirmCommoditiesPurchase = function(id, qty) table.insert(log, { "Confirm", id, qty }) end,
  CancelCommoditiesPurchase = function() table.insert(log, { "Cancel" }) end,
}

-- the addon around Buy.lua
local calls = {}
G.db = { settings = {} }
G.tiers = {}
G.scan = { results = { deals = {}, flips = {} } }
G.Prices = { env = { data = function() return nil end }, DataItem = function() return nil end,
  Level = function() return nil end, Usual = function() return nil end }
G.Safe = function(fn, ...) if type(fn) ~= "function" then return nil end; local r = { pcall(fn, ...) }; if r[1] then return unpack(r, 2) end end
G.Plain = function(v) return v end
G.Calls = function() return calls end
G.Rules = function() return L.Rules end
G.FreshTier = function(id) local t = G.tiers[id]; if t and time() - t.at <= L.TIER_FRESH then return t end end
local asked = {}
G.TierAsk = function(id) table.insert(asked, id) end
G.TierHold = function() end
local notes = {}
G.NoteBid = function(auction, id, qty) notes[auction] = { id = id, qty = qty } end
G.NoBuy = function() return nil end
G.ItemName = function(id) return "Item " .. id end
G.AHOpen = function() return ahOpen end
local didCall
G.DoCall = function(call) didCall = call; return "search" end
G.Search = function() end
G.Print = function() end
dofile(folder .. "/Buy.lua")
local Buy = G.Buy

local function Last() return log[#log] end
local function Tier(id, kind, results) G.tiers[id] = { list = L.Tiers(results), at = time(), full = true, kind = kind } end

-- a commodity call: check, Start, the quote, Confirm ------------------------------
calls = { { call = "buy:3860", act = "buy", key = "buy", id = 3860, price = 900, qty = 12, sellAt = 2000 } }
Tier(3860, "commodity", { { unit = 800, qty = 5 }, { unit = 900, qty = 10, own = 3 }, { unit = 1200, qty = 50 } })
local target = Buy.Targets(false).calls[1]
eq(target.ah, true, "an AH buy call")
Buy.Press(target)
eq(#log, 0, "first press: a check, no protected call")
eq(#asked, 0, "a fresh tier asks nothing")
eq(Buy.state.armed.stage, "ready", "ready")
eq(Buy.Label():sub(1, 7), "Buy 12 ", "the bar: Buy 12 ...")
Buy.Press(target)
eq(Last()[1], "Start", "second press: Start"); eq(Last()[3], 12, "12 units"); eq(#log, 1, "one call")
eq(Buy.Label(), "Quoting\226\128\166", "waiting for the quote")
Buy.Press(target)
eq(#log, 1, "a press while quoting does nothing")
local cost = 5 * 800 + 7 * 900
Fire("COMMODITY_PRICE_UPDATED", math.floor(cost / 12), cost)
eq(Buy.state.armed.stage, "pay", "quoted at the plan")
Buy.Press(target)
eq(Last()[1], "Confirm", "third press: Confirm"); eq(#log, 2, "one call a press")
gold, bags[3860] = gold - cost, 12
Buy.Purchased(3860, 12)
RunTimers()
eq(Buy.state.receipt and Buy.state.receipt.ok, true, "the receipt checks out")
eq(Buy.state.armed, nil, "done: released")

-- the quote over the plan: cancelled, Gone ----------------------------------------
log = {}
Tier(3860, "commodity", { { unit = 800, qty = 5 }, { unit = 900, qty = 10 } })
Buy.Press(target); Buy.Press(target)
eq(Last()[1], "Start", "Start")
Fire("COMMODITY_PRICE_UPDATED", 1000, 12000)
eq(Last()[1], "Cancel", "a dearer quote is cancelled")
eq(Buy.Label(), "Gone  \194\183  now 10s", "Gone · now 10s")
Buy.Press(target)
eq(#log, 2, "a press on Gone only checks again")

-- the price moved over the max: Gone, nothing bought -----------------------------
log = {}
Buy.Release()
Tier(3860, "commodity", { { unit = 1200, qty = 50 } })
Buy.Press(target)
eq(Buy.Label(), "Gone  \194\183  now 12s", "Gone · now 12s")
Buy.Press(target)
eq(#log, 0, "nothing bought over the max")

-- the 15 s window --------------------------------------------------------------------
Buy.Release()
Tier(3860, "commodity", { { unit = 800, qty = 5 } })
Buy.Press(target)
Tick(16)
eq(Buy.state.armed, nil, "16 s later: no longer ready")
Tier(3860, "commodity", { { unit = 800, qty = 5 } })
Buy.Press(target)
eq(#log, 0, "a press after the window checks again")
Buy.Release()

-- item auctions: one PlaceBid a press, whole, never his own -------------------------
log = {}
calls = { { call = "buy:7", act = "buy", key = "buy", id = 7, price = 800, qty = 3 } }
Tier(7, "item", { { unit = 500, qty = 1, auction = 11, buyout = 500 }, { unit = 650, qty = 1, auction = 13, buyout = 650, own = 1 },
  { unit = 700, qty = 1, auction = 14, buyout = 700 }, { unit = 900, qty = 1, auction = 15, buyout = 900 } })
target = Buy.Targets(false).calls[1]
Buy.Press(target)
eq(Buy.Label():sub(1, 6), "Buy 2 ", "two auctions under the max (his own left out)")
Buy.Press(target)
eq(Last()[1], "PlaceBid", "PlaceBid"); eq(Last()[2], 11, "the cheapest"); eq(Last()[3], 500, "its buyout"); eq(notes[11].id, 7, "named for the purchase")
Buy.Press(target)
eq(#log, 1, "no second bid before the house answers")
gold, bags[7] = gold - 500, 1
Buy.Purchased(7, 1)
RunTimers()
eq(Buy.state.receipt.ok, true, "receipt")
eq(Buy.state.armed.stage, "ready", "ready for the next auction")
Buy.Press(target)
eq(Last()[2], 14, "the next auction, not his own"); eq(#log, 2, "one bid a press")
gold, bags[7] = gold - 700, 2
Buy.Purchased(7, 1)
RunTimers()
eq(Buy.state.armed and Buy.state.armed.plan.units, 0, "nothing more under the max")

-- the gold cap: a quarter of his gold ---------------------------------------------------
Buy.Release()
log = {}
gold = 2000
Tier(7, "item", { { unit = 400, qty = 1, auction = 21, buyout = 400 }, { unit = 450, qty = 1, auction = 22, buyout = 450 } })
Buy.Press(target)
eq(Buy.Label():sub(1, 6), "Buy 1 ", "500 of 2000 gold: one auction")
Buy.Press(target)
eq(Last()[2], 21, "the one that fits")
Buy.Release()

-- combat and the house shut --------------------------------------------------------------
log = {}
gold = 1000000
fighting = true
Buy.Press(target)
eq(Buy.state.armed, nil, "in combat: nothing"); eq(#log, 0, "no call in combat")
fighting = false
ahOpen = false
Buy.Press(target)
eq(didCall, target.call, "off the house: the row's old click"); eq(#log, 0, "no call off the house")
eq(Buy.Label(), "Open the AH", "the bar says so")
ahOpen = true

-- trust: a "?" item is no buy row unless Show all ----------------------------------------
G.Prices.DataItem = function(id) if id == 7 then return { trust = "?", trustWhy = "Bait listing" } end end
local t = Buy.Targets(false)
eq(#t.calls, 0, "? hidden"); eq(t.hidden, 1, "counted")
eq(#Buy.Targets(true).calls, 1, "Show all")
G.Prices.DataItem = function() return nil end

-- Today's rows press the same way (0.15.0) ---------------------------------------------
log = {}
Buy.Release()
calls = { { call = "buy:3860", act = "buy", key = "buy", id = 3860, price = 900, qty = 5, sellAt = 2000, gain = 4000 } }
Tier(3860, "commodity", { { unit = 800, qty = 5 } })
local rowTarget = Buy.TargetFor(calls[1])
eq(rowTarget.key, Buy.Targets(false).calls[1].key, "a Today row is the Buy page's target")
Buy.Press(rowTarget)
eq(Buy.ArmedKey(), "call:buy:3860", "Today's first press arms the same row")
Buy.Press(Buy.Targets(false).calls[1])
eq(Last()[1], "Start", "the Buy page's second press goes on from it")
Buy.Release()
eq(Buy.TargetFor(nil), nil, "no call, no target")
local n = Buy.Summary(true)
eq(n, 0, "Today's Buy line leaves out the calls (rows of their own)")
eq((Buy.Summary()), 1, "the Buy page's count keeps them")

-- a flip between the houses: never over its max ----------------------------------------
calls = {}
log = {}
G.HouseFlips = function()
  return { { id = 2772, name = "Iron Ore", here = "faction", there = "blackwater",
    flip = { max = 1000, qty = 4, buy = 900, sellAt = 2000, net = 1650, gain = 3000 } } }
end
Tier(2772, "commodity", { { unit = 900, qty = 2 }, { unit = 1100, qty = 10 } })
local houses = Buy.Targets(false).houses
eq(#houses, 1, "one flip to Blackwater"); eq(houses[1].there, "Blackwater", "named")
eq(Buy.First(Buy.Targets(false)).key, "house:2772", "the bar's target when nothing else")
Buy.Press(houses[1])
eq(Buy.Label():sub(1, 6), "Buy 2 ", "only the units under the max")
Buy.Press(houses[1])
eq(Last()[3], 2, "two units started")
Buy.Release()
G.HouseFlips = nil

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
