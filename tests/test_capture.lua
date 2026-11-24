-- lua5.1 tests\test_capture.lua [addon folder]
local folder = arg[1] or "."
dofile(folder .. "/Capture.lua")
local C = TenMinuteGoblin.Capture
local fails = 0
local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- Lots ---------------------------------------------------------------------
local lots = {}
local t0 = 1700000000
C.LotAdd(lots, 2772, 20, 8000, t0)                -- Iron Ore, 20 at 4s
C.LotAdd(lots, 2772, 10, 4500, t0 + 60)           -- another buy a minute later: merges
eq(#lots[2772], 1, "buys within five minutes merge"); eq(lots[2772][1].q, 30, "merged units"); eq(lots[2772][1].c, 12500, "merged cost")
C.LotAdd(lots, 2772, 5, 3000, t0 + 1000)          -- later: a new lot, newest first
eq(#lots[2772], 2, "a later buy is its own lot"); eq(lots[2772][1].q, 5, "newest first")
C.LotAdd(lots, 2772, 8, 0, t0 + 2000, { gathered = true })
eq(lots[2772][1].gathered, true, "gathered: free, flagged"); eq(lots[2772][1].c, 0, "zero cost")
local basis, units = C.LotBasis(lots, 2772)
eq(units, 43, "units held"); eq(basis, math.floor(15500 / 43 + 0.5), "average unit cost")
local cost, taken = C.LotConsume(lots, 2772, 32)   -- a sale: oldest first
eq(taken, 32, "units consumed"); eq(cost, math.floor(12500 + 2 * 600 + 0.5), "the oldest lot then two from the next")
eq(lots[2772][#lots[2772]].q, 3, "three left in the 4s-ish lot")
C.LotConsume(lots, 2772, 100)
eq(lots[2772], nil, "all gone: no lots left")
eq(C.LotConsume(lots, 1, 5), 0, "no lot, no cost")
local crafted = {}
C.LotAdd(crafted, 3860, 10, 13700, t0, { made = true })
C.LotAdd(crafted, 3860, 10, 13700, t0 + 10, { made = true })
eq(#crafted[3860], 2, "crafted lots never merge"); eq(crafted[3860][1].made, true, "flagged made")
for i = 1, 30 do C.LotAdd(crafted, 1, 1, 1, t0 + i * 1000) end
eq(#crafted[1], C.LOT_MAX, "at most twenty lots per item")
eq(C.BreakEven(1000), 1053, "break-even after the cut"); eq(C.BreakEven(nil), nil, "no basis no break-even")
eq(C.LotAdd(lots, nil, 1, 1, t0), nil, "no item, no lot")

-- Farm sessions ---------------------------------------------------------------
local state = {}
eq(C.FarmGain(state, t0, 1417, "Mining", { [2772] = 3 }), nil, "first gain opens a session")
eq(state.zone, 1417, "zone kept"); eq(state.active, 0, "no time yet")
C.FarmGain(state, t0 + 60, 1417, "Mining", { [2772] = 2 }, 0)
C.FarmGain(state, t0 + 120, 1417, "Mining", { [2771] = 1 }, 150)
eq(state.active, 120, "active seconds between gains"); eq(state.items[2772], 5, "items summed"); eq(state.money, 150, "money looted")
eq(C.FarmTick(state, t0 + 200), nil, "not idle yet")
C.FarmGain(state, t0 + 120 + 400, 1417, "Loot", { [100] = 1 })  -- a gap over the idle limit
eq(state.start, t0 + 520, "a gap over the limit starts a new session")
eq(state.items[2772], nil, "the old items are gone from the state")
-- a long outing
local st2 = {}
for i = 0, 10 do C.FarmGain(st2, t0 + i * 60, 1417, i % 3 == 0 and "Fishing" or "Mining", { [2772] = 1 }, 10) end
local done = C.FarmTick(st2, t0 + 600 + 301)
eq(done ~= nil, true, "idle past the limit ends it"); eq(done.seconds, 600, "ten minutes active"); eq(done.skill, "Mining", "the skill most used")
eq(done.items[2772], 11, "items"); eq(done.money, 110, "money"); eq(done.zone, 1417, "zone"); eq(next(st2), nil, "state cleared")
local short = {}
C.FarmGain(short, t0, 1, "Mining", { [1] = 1 })
C.FarmGain(short, t0 + 100, 1, "Mining", { [1] = 1 })
eq(C.FarmTick(short, t0 + 1000), nil, "a session under five minutes is dropped"); eq(next(short), nil, "and cleared")
local moved = {}
C.FarmGain(moved, t0, 1, "Mining", { [1] = 1 })
for i = 1, 6 do C.FarmGain(moved, t0 + i * 60, 1, "Mining", { [1] = 1 }) end
local left = C.FarmGain(moved, t0 + 400, 2, "Mining", { [1] = 1 })
eq(left ~= nil and left.zone, 1, "a new zone closes the old session"); eq(moved.zone, 2, "and opens the new")
local list = {}
for i = 1, 35 do C.FarmPush(list, { t = i }) end
eq(#list, C.FARM_MAX, "thirty sessions kept"); eq(list[1].t, 6, "the oldest dropped")
eq(C.FarmTick({}, t0), nil, "no session, no tick")

-- Trade chat -------------------------------------------------------------------
eq(C.ParsePrice("WTS stuff 12g50s each"), 125000, "12g50s"); eq(C.ParsePrice("1.5g"), 15000, "1.5g")
eq(C.ParsePrice("50s"), 5000, "50s"); eq(C.ParsePrice("75c"), 75, "75c"); eq(C.ParsePrice("2g 30s 5c"), 23005, "g s c")
eq(C.ParsePrice("12 gold"), 120000, "gold word"); eq(C.ParsePrice("no price here"), nil, "no price")
eq(C.ParsePrice("lvl 60s"), 6000, "a bare \"60s\" reads as 60 silver (known limit)")
local link = "|cffffffff|Hitem:2772::::::::36:::::|h[Iron Ore]|h|r"
local parsed = C.ParseTrade("WTS " .. link .. " x40 4g each")
eq(parsed.kind, "offer", "WTS is an offer"); eq(parsed.ids[1], 2772, "the item"); eq(parsed.price, 40000, "4g")
parsed = C.ParseTrade("wtb " .. link .. " and |Hitem:3860::::::::36:::::|h[Mithril Bar]|h paying well")
eq(parsed.kind, "ask", "WTB is an ask"); eq(#parsed.ids, 2, "two items"); eq(parsed.price, nil, "no price stated")
eq(C.ParseTrade("WTS nothing linked"), nil, "no link, nothing"); eq(C.ParseTrade("LFG SM " .. link), nil, "no WTB/WTS, nothing")
eq(C.ParseTrade("buying " .. link .. " 3s50c").price, 350, "s c price")
local demand = {}
eq(C.DemandAdd(demand, C.ParseTrade("WTS " .. link .. " 4g"), "Seller", t0), 1, "one item touched")
C.DemandAdd(demand, C.ParseTrade("WTB " .. link), "Buyer", t0 + 10)
eq(demand[2772].offers, 1, "one offer"); eq(demand[2772].asks, 1, "one ask"); eq(demand[2772].lastPrice, 40000, "last price kept"); eq(demand[2772].seller, "Seller", "the seller")
C.DemandPrune(demand, t0 + 49 * 3600)
eq(demand[2772], nil, "pruned after 48 h")
eq(C.DemandAdd(demand, nil, "x", t0), 0, "nothing parsed, nothing added")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
