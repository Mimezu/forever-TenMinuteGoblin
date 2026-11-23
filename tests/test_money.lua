-- lua5.1 tests\test_money.lua [addon folder]
local folder = arg[1] or "."
dofile(folder .. "/MoneyLog.lua")
local M = TenMinuteGoblin.MoneyLog
local fails = 0

local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- Days and weeks
eq(M.Day(86400 * 10 + 5), 10, "day number")
eq(M.Week(70), 10, "week number")

-- Record and sum
local store = M.Fresh(nil)
local today = 1000
eq(M.Record(store, today, "in", "ah", 5000), true, "record in")
eq(M.Record(store, today, "in", "ah", 2500), true, "record in again")
eq(M.Record(store, today, "out", "repair", 300), true, "record out")
eq(M.Record(store, today - 1, "in", "loot", 100), true, "record yesterday")
eq(M.Record(store, today - 10, "out", "flight", 900), true, "record ten days ago")
eq(M.Record(store, today - 100, "in", "quest", 7000), true, "record long ago")
eq(M.Record(store, today, "in", "ah", 0), false, "zero not recorded")
eq(M.Record(store, today, "in", "ah", -5), false, "negative not recorded")
eq(M.Record(store, today, "sideways", "ah", 5), false, "bad direction")
eq(store.days[today]["in:ah"], 7500, "bucket sums")

local sum = M.Sum(store, M.From("today", today), today)
eq(sum.inTotal, 7500, "today in"); eq(sum.outTotal, 300, "today out"); eq(sum.net, 7200, "today net")
sum = M.Sum(store, M.From("week", today), today)
eq(sum.inTotal, 7600, "week in"); eq(sum.outTotal, 300, "week out")
sum = M.Sum(store, M.From("month", today), today)
eq(sum.outTotal, 1200, "month out includes the flight")
sum = M.Sum(store, M.From("all", today), today)
eq(sum.inTotal, 14600, "all in includes the old quest")
eq(M.From("all", today), nil, "all has no start")

-- Rows and bars
local rows = M.Rows(sum, "in")
eq(rows[1].label, "AH", "biggest in first"); eq(rows[1].amount, 7500, "row amount")
eq(#rows, 3, "three in rows")
rows = M.Rows(sum, "out")
eq(rows[1].label, "Flights", "biggest out first"); eq(#rows, 2, "two out rows")
local bars = M.Bars(sum, today, 3)
eq(#bars, 3, "three bars"); eq(bars[3], 7200, "today bar"); eq(bars[2], 100, "yesterday bar"); eq(bars[1], 0, "quiet day bar")

-- Compact: old days fold into weeks
M.Compact(store, today)
eq(store.days[today - 100], nil, "old day folded")
eq(store.weeks[M.Week(today - 100)]["in:quest"], 7000, "week holds it")
eq(store.days[today - 10] ~= nil, true, "recent day kept")
sum = M.Sum(store, nil, today)
eq(sum.inTotal, 14600, "all still complete after compaction")
sum = M.Sum(store, M.From("month", today), today)
eq(sum.inTotal, 7600, "month ignores weeks")

-- Per hour
eq(M.PerHour(3600, 3600), 3600, "per hour")
eq(M.PerHour(100, 30), nil, "too short")
eq(M.PerHour(nil, 3600), nil, "per hour nil")

-- Classify
local function cls(delta, ctx) local d, c = M.Classify(delta, ctx); return (d or "?") .. ":" .. (c or "?") end
eq(cls(500, { loot = 500 }), "in:loot", "loot")
eq(cls(500, { quest = true }), "in:quest", "quest")
eq(cls(500, { mail = true, mailAuction = true }), "in:ah", "auction mail")
eq(cls(500, { mail = true }), "in:mail", "other mail")
eq(cls(500, { merchant = true }), "in:vendor", "vendor sale")
eq(cls(500, { ah = true }), "in:ah", "money at the ah")
eq(cls(500, {}), "in:other", "unknown in")
eq(cls(-500, { repair = 500 }), "out:repair", "repair")
eq(cls(-500, { taxi = true }), "out:flight", "flight")
eq(cls(-500, { trainer = true }), "out:training", "training")
eq(cls(-500, { postage = true }), "out:postage", "postage")
eq(cls(-500, { merchant = true }), "out:vendor", "vendor buy")
eq(cls(-500, { ah = true, ahEvent = "post" }), "out:deposit", "deposit")
eq(cls(-500, { ah = true, ahEvent = "buy" }), "out:ahbuy", "ah buy")
eq(cls(-500, { ah = true }), "out:ahbuy", "ah outflow defaults to a buy")
eq(cls(-500, {}), "out:other", "unknown out")
eq(cls(-500, { merchant = true, repair = 500 }), "out:repair", "repair wins over vendor")
eq(M.Classify(0, {}), nil, "no change")

-- Parse money
eq(M.ParseMoney("You loot 12 Silver, 5 Copper"), 1205, "loot line")
eq(M.ParseMoney("Your share of the loot is 1 Gold, 2 Silver, 3 Copper."), 10203, "share line")
eq(M.ParseMoney("You loot 7 Copper"), 7, "copper only")
eq(M.ParseMoney("Hello there"), nil, "no money")
eq(M.ParseMoney("Vous recevez 3 Or, 4 Argent", { gold = "Or", silver = "Argent", copper = "Cuivre" }), 30400, "other words")
eq(M.ParseMoney(nil), nil, "parse nil")

-- Flips
local flips = {}
M.FlipBought(flips, 7966, 600)
M.FlipBought(flips, 7966, 600)
eq(flips[7966].bought, 1200, "flip bought"); eq(flips[7966].buys, 2, "flip buys")
eq(M.FlipSold(flips, 7966, 1425), true, "flip sold")
eq(M.FlipSold(flips, 3860, 1000), false, "sale of a non-flip ignored")
local net, bought, sold = M.FlipTotal(flips)
eq(net, 225, "flip net"); eq(bought, 1200, "flip bought total"); eq(sold, 1425, "flip sold total")
M.FlipBought(flips, 1, nil)
eq(flips[1], nil, "bad buy ignored")

-- Posts
local posts = {}
local t0 = 1700000000
eq(M.PostRecord(posts, { id = 1, item = 3860, qty = 20, unit = 1400, buyout = 28000, dur = 24, dep = 300, t = t0 }) ~= nil, true, "post recorded")
M.PostRecord(posts, { id = 2, item = 3860, qty = 20, unit = 1500, buyout = 30000, dur = 8, dep = 100, t = t0 + 10 })
M.PostRecord(posts, { id = 3, item = 7966, qty = 1, unit = 600, buyout = 600, dur = 8, dep = 10, t = t0 + 20 })
M.PostRecord(posts, { id = 1, item = 3860, qty = 20, unit = 1400, t = t0 })
eq(#posts, 3, "same auction id once")
eq(M.PostRecord(posts, { qty = 1 }), nil, "post needs an item")
local sold = M.PostMatch(posts, 3860, "sold", t0 + 3600, { got = 30000, unit = 1500 })
eq(sold.id, 2, "sale matched to the nearest price"); eq(sold.state, "sold", "state sold"); eq(sold.got, 30000, "got saved")
local expired = M.PostMatch(posts, 3860, "expired", t0 + 90000)
eq(expired.id, 1, "oldest open post expires"); eq(expired.e, t0 + 90000, "ended time")
eq(M.PostMatch(posts, 3860, "sold", t0), nil, "no open post left")
local cancelled = M.PostMatch(posts, 7966, "cancelled", t0 + 100)
eq(cancelled.id, 3, "cancel matched")
local stats = M.PostStats(posts)
eq(stats.posted, 3, "posted"); eq(stats.sold, 1, "sold count"); eq(stats.expired, 1, "expired count"); eq(stats.cancelled, 1, "cancelled count")
eq(stats.rate, 0.5, "sell rate over decided posts"); eq(stats.bestDur, nil, "no best duration under three posts")
for i = 1, 3 do M.PostRecord(posts, { id = 10 + i, item = 2840, qty = 1, unit = 100, dur = 8, t = t0 }); M.PostMatch(posts, 2840, "sold", t0 + 1) end
eq(M.PostStats(posts).bestDur, 8, "best duration with three posts")
M.PostsPrune(posts, t0 + 100 * 86400, 90)
eq(#posts, 0, "old posts pruned")
eq(M.DurationFrom(3600), 2, "2 h band"); eq(M.DurationFrom(5 * 3600), 8, "8 h band"); eq(M.DurationFrom(20 * 3600), 24, "24 h band")
eq(M.DurationFrom(30 * 3600, { 12, 24, 48 }), 48, "classic bands")
eq(M.Rows({ cats = { ["out:depositlost"] = 50 } }, "out")[1].label, "Deposits lost", "lost deposits labelled")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
