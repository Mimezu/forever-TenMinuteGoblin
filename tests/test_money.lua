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

-- Invoices
local sale = M.SaleFromInvoice(0, 28000, 300, 1400, 20)
eq(sale.gross, 28000, "gross from buyout"); eq(sale.net, 26600, "net after the cut"); eq(sale.refund, 300, "deposit back")
eq(sale.moneyIn, 26900, "money the mail pays"); eq(sale.unit, 1400, "unit price"); eq(sale.count, 20, "units sold")
eq(M.SaleFromInvoice(500, 0, nil, nil, nil).gross, 500, "bid when no buyout"); eq(M.SaleFromInvoice(500, 0).count, 1, "count defaults")
local buy = M.BuyFromInvoice(0, 12000, 20)
eq(buy.cost, 12000, "buyer cost"); eq(buy.unit, 600, "buyer unit")
-- Refund of a deposit comes off the deposit spend
local rs = M.Fresh(nil)
M.Record(rs, 100, "out", "deposit", 200); M.Record(rs, 98, "out", "deposit", 500)
eq(M.Refund(rs, 100, "deposit", 300), 0, "refund matched")
eq(rs.days[100]["out:deposit"], nil, "today's deposit cleared"); eq(rs.days[98]["out:deposit"], 400, "older deposit reduced")
eq(M.Refund(rs, 100, "deposit", 1000), 600, "unmatched remainder told")
eq(M.Refund(rs, 100, "deposit", 0), 0, "zero refund")
-- Back-dating and durations
eq(M.BackDate(1000000, 24, 20 * 3600), 1000000 - 4 * 3600, "posted four hours ago")
eq(M.BackDate(1000000, nil, 5), 1000000, "unknown duration: now")
eq(M.DurationHours(2), 8, "index 2 is 8 h"); eq(M.DurationHours(3, { 12, 24, 48 }), 48, "classic index 3"); eq(M.DurationHours(9), 24, "bad index: longest")
local pending = { { item = 3860, qty = 20, unit = 1400 }, { item = 3860, qty = 20, unit = 1500 }, { item = 7966, qty = 1, unit = 600, id = 5 } }
local hit, at = M.PendingMatch(pending, 3860, 20, 1490)
eq(hit.unit, 1500, "nearest price matched"); eq(at, 2, "its index")
eq(M.PendingMatch(pending, 7966, 1, 600), nil, "already given an id")
eq(M.PendingMatch(pending, 3860, 5, 1400), nil, "quantity must match")

-- The sale price is the bid (Blizzard's mail: received = bid + deposit - consignment)
local won = M.SaleFromInvoice(20000, 28000, 300, 1000, 1)
eq(won.gross, 20000, "bid-won sale uses the bid"); eq(won.moneyIn, 19300, "money the bid-won mail pays")
eq(M.SaleFromInvoice(20000, 28000, 300, 1000, 1, 19300).moneyIn, 19300, "header money agrees")
eq(M.SaleFromInvoice(0, 28000, 300, 1400, 20).gross, 28000, "buyout when no bid")
eq(M.BuyFromInvoice(20000, 28000, 1).cost, 20000, "bid-won buy cost is the bid")
-- Unrecord
local us = M.Fresh(nil)
M.Record(us, 50, "in", "ah", 700)
eq(M.Unrecord(us, 50, "in", "ah", 300), 300, "unrecord part"); eq(us.days[50]["in:ah"], 400, "bucket reduced")
eq(M.Unrecord(us, 50, "in", "ah", 900), 400, "unrecord capped"); eq(us.days[50]["in:ah"], nil, "bucket emptied")
eq(M.Unrecord(us, 51, "in", "ah", 1), 0, "nothing to unrecord")
-- Meeting ledgers: an exact figure and its purse delta, in either order
local ledger = {}
M.LedgerAdd(ledger, 500, 100)
M.LedgerAdd(ledger, 300, 102, { day = 7, cat = "ah" })
local taken, parts = M.LedgerTake(ledger, 600, 103)
eq(taken, 600, "takes across entries, oldest first"); eq(#parts, 2, "two parts")
eq(parts[1].amount, 500, "first part"); eq(parts[2].amount, 100, "second part"); eq(parts[2].day, 7, "part carries its fields")
eq(#ledger, 1, "spent entry gone"); eq(ledger[1].amount, 200, "rest waits")
eq(M.LedgerTake(ledger, 50, 113), 0, "an entry past the window is dropped"); eq(#ledger, 0, "ledger pruned")
-- thirty mails over nine seconds: each skip waits for its own money (no blanket reset)
local total = 0
for i = 1, 30 do
  M.LedgerAdd(ledger, 100, i * 0.3)
  if i >= 2 then total = total + M.LedgerTake(ledger, 100, i * 0.3) end
end
total = total + M.LedgerTake(ledger, 100, 9.4)
eq(total, 3000, "thirty mails all skipped"); eq(#ledger, 0, "nothing left waiting")
eq(M.LedgerTake(ledger, 0, 1), 0, "zero take"); eq(M.LedgerAdd(ledger, 0, 1), nil, "zero add")
-- Cancel: the event closed the post; its mail only fills in what came back
local cp = {}
M.PostRecord(cp, { id = 1, item = 2589, qty = 20, unit = 10, t = t0 })
M.PostRecord(cp, { id = 2, item = 2589, qty = 20, unit = 11, t = t0 + 1 })
cp[1].state, cp[1].e = "cancelled", t0 + 5
eq(M.CancelMailMatch(cp, 2589, t0 + 9, 20).id, 1, "cancelled mail lands on the cancelled post"); eq(cp[1].back, 20, "units back")
eq(cp[2].state, nil, "the other post stays open")
eq(M.CancelMailMatch(cp, 2589, t0 + 20, 20).id, 2, "no cancelled post waiting: the open one is cancelled")
eq(M.CancelMailMatch(cp, 2589, t0 + 30, 20), nil, "nothing left")
-- Expiry: the deposit moves from deposits to deposits lost
local es = M.Fresh(nil)
M.Record(es, 200, "out", "deposit", 150)
eq(M.DepositLost(es, 201, 100), 100, "moved"); eq(es.days[200]["out:deposit"], 50, "deposit reduced"); eq(es.days[201]["out:depositlost"], 100, "lost recorded")
eq(M.DepositLost(es, 201, 100), 50, "only what the ledger held moves"); eq(es.days[201]["out:depositlost"], 150, "lost summed")
eq(M.Sum(es, nil, 201).outTotal, 150, "nothing spent twice")

-- Partial commodity sales
local ps = {}
M.PostRecord(ps, { id = 1, item = 3860, qty = 20, unit = 1400, t = t0 })
local p1, closed = M.PostSale(ps, 3860, 5, t0 + 10, { got = 7000, net = 6650, unit = 1400 })
eq(p1.soldQty, 5, "five sold"); eq(closed, false, "still open"); eq(p1.state, nil, "not closed"); eq(p1.got, 7000, "got summed")
eq(M.PostRemaining(p1, 12), 8, "owned list shows 12 left: 8 sold"); eq(M.PostRemaining(p1, 15), 8, "a larger remainder never lowers it")
-- the three the owned list saw: their mail still finds its room
p1, closed = M.PostSale(ps, 3860, 3, t0 + 15, { got = 4200, net = 3990, unit = 1400 })
eq(p1.soldQty, 8, "the owned list's three, now mailed"); eq(p1.mailSold, 8, "eight mailed"); eq(closed, false, "still open")
p1, closed = M.PostSale(ps, 3860, 12, t0 + 20, { got = 16800, net = 15960, unit = 1400 })
eq(p1.soldQty, 20, "all sold"); eq(closed, true, "closed"); eq(p1.state, "sold", "sold state"); eq(p1.net, 26600, "net summed: every mail")
-- the basis (the lots' cost) is summed like the money
local bs = {}
M.PostRecord(bs, { id = 7, item = 2772, qty = 10, unit = 500, t = t0 })
M.PostSale(bs, 2772, 4, t0 + 1, { got = 2000, net = 1900, unit = 500, basis = 400 })
M.PostSale(bs, 2772, 6, t0 + 2, { got = 3000, net = 2850, unit = 500, basis = 600 })
eq(bs[1].basis, 1000, "basis of both sales"); eq(bs[1].state, "sold", "sold")
-- a post saved before mailSold: counted by its soldQty, as then
local old = { { id = 8, item = 2840, qty = 10, soldQty = 6, unit = 100, t = t0 } }
M.PostSale(old, 2840, 4, t0 + 3, { got = 400, net = 380, unit = 100 })
eq(old[1].state, "sold", "an old post closes on its last four")
eq(M.PostSale(ps, 3860, 1, t0), nil, "no open post left")
eq(M.PostRemaining(nil, 1), 0, "remaining nil post")
-- COD
eq(cls(-500, { mail = true, cod = 500 }), "out:cod", "cod payment")
eq(M.Rows({ cats = { ["out:cod"] = 5 } }, "out")[1].label, "COD", "cod labelled")

-- 0.5.2: the sale lands on the post priced like it
local fang = {}
M.PostRecord(fang, { id = 23, item = 5637, qty = 1, unit = 299, t = t0 })        -- Large Fang 2s99
M.PostRecord(fang, { id = 36, item = 5637, qty = 1, unit = 150, t = t0 + 100 })  -- Large Fang 1s50
eq(M.PostSale(fang, 5637, 1, t0 + 500, { got = 150, unit = 150 }).id, 36, "the 1s50 sale lands on the 1s50 post")
local eggs = {}
M.PostRecord(eggs, { id = 1, item = 11166, qty = 3, unit = 100, t = t0 })
M.PostRecord(eggs, { id = 2, item = 11166, qty = 4, unit = 124, t = t0 + 10 })
eq(M.PostSale(eggs, 11166, 4, t0 + 500, { got = 496, unit = 124 }).id, 2, "4 x 1s24 lands on the 4 x 1s24 post")

-- 0.4.4: gone is not cancelled; expiries match the post that ended; sales never over-fill
local gp = {}
M.PostRecord(gp, { id = 1, item = 3860, qty = 20, unit = 1364, dur = 2, t = t0 })
M.PostRecord(gp, { id = 2, item = 3860, qty = 20, unit = 1364, dur = 8, t = t0 + 60 })
M.PostRecord(gp, { id = 3, item = 11166, qty = 3, unit = 124, dur = 2, t = t0 })  -- Raptor Egg
M.PostRecord(gp, { id = 4, item = 11166, qty = 3, unit = 130, dur = 2, t = t0 + 10 })
eq(M.PostGone(gp, 1, t0 + 120).state, "gone", "an auction leaving the list is gone, not cancelled")
eq(M.PostOpen(gp[1]), true, "a gone post still waits for its mail"); eq(M.PostStats(gp).cancelled, 0, "no cancel counted")
eq(M.PostCancelled(gp, 2, t0 + 200).state, "cancelled", "the cancel call is a real cancel")
eq(M.PostGone(gp, 2, t0 + 201), nil, "a cancelled post does not go back to gone")
-- the sale mail of the gone post
local soldP = M.PostSale(gp, 3860, 20, t0 + 300, { got = 27280, net = 25916, unit = 1364 })
eq(soldP.id, 1, "the gone post took its sale"); eq(soldP.state, "sold", "and is sold")
-- Raptor Egg: 4 sold, two posts of 3: the first fills, the fourth egg flows on, nothing over-fills
local egg = M.PostSale(gp, 11166, 4, t0 + 400, { got = 496, net = 471, unit = 124 })
eq(egg.id, 3, "nearest unit price first"); eq(egg.soldQty, 3, "never over its quantity"); eq(egg.state, "sold", "closed")
eq(gp[4].soldQty, 1, "the fourth egg went to the next post"); eq(gp[4].state, nil, "which stays open"); eq(gp[4].got, 124, "its share of the money")
eq(M.PostSale(gp, 11166, 9, t0 + 500, { got = 1, unit = 130 }).soldQty, 3, "a sale bigger than what is left fills what is left")
-- expiry: the post whose duration ended nearest the mail
local ep = {}
M.PostRecord(ep, { id = 10, item = 2772, qty = 16, unit = 398, dur = 2, t = t0 })
M.PostRecord(ep, { id = 11, item = 2772, qty = 16, unit = 398, dur = 8, t = t0 + 30 })
M.PostRecord(ep, { id = 12, item = 2772, qty = 5, unit = 398, dur = 2, t = t0 + 60 })
local ex = M.PostExpire(ep, 2772, t0 + 2 * 3600 + 120, 16)
eq(ex.id, 10, "the 2 h post that just ended, with the right quantity"); eq(ex.state, "expired", "expired"); eq(ex.back, 16, "units back")
eq(M.PostExpire(ep, 2772, t0 + 8 * 3600 + 60, 16).id, 11, "later the 8 h post")
eq(M.PostExpire(ep, 2772, t0 + 2 * 3600, 5).id, 12, "the quantity breaks ties")
eq(M.PostExpire(ep, 2772, t0, 5), nil, "nothing left to expire")
-- the cancelled mail finds a gone post of that quantity
local cp = {}
M.PostRecord(cp, { id = 20, item = 7966, qty = 2, unit = 600, dur = 2, t = t0 })
M.PostGone(cp, 20, t0 + 5)
eq(M.CancelMailMatch(cp, 7966, t0 + 10, 2).state, "cancelled", "the mail explains the gone post")

-- 0.7.0: mail money keeps its own, longer window; a note names its category
local ml = {}
M.LedgerAdd(ml, 1000, 0, { auction = true, window = M.MAIL_WINDOW })
M.LedgerAdd(ml, 500, 0, { auction = false })
local mt, mparts = M.LedgerTake(ml, 1500, 30)
eq(mt, 1000, "after 30 s only the mail entry (120 s window) is still waiting; the plain one (10 s) is gone")
eq(mparts[1].auction, true, "the note names the money a sale"); eq(#ml, 0, "spent")
M.LedgerAdd(ml, 1000, 0, { window = M.MAIL_WINDOW })
eq(M.LedgerTake(ml, 1000, 121), 0, "past its window: dropped")
-- Expiries of an item in the last 14 days
local xp = {}
M.PostRecord(xp, { id = 1, item = 2870, qty = 1, state = "expired", t = t0 - 20 * 86400, e = t0 - 19 * 86400 })
M.PostRecord(xp, { id = 2, item = 2870, qty = 1, state = "expired", t = t0 - 3 * 86400, e = t0 - 2 * 86400 })
M.PostRecord(xp, { id = 3, item = 2870, qty = 1, state = "expired", t = t0 - 86400, e = t0 })
M.PostRecord(xp, { id = 4, item = 2870, qty = 1, state = "sold", t = t0 - 86400, e = t0 })
M.PostRecord(xp, { id = 5, item = 3858, qty = 1, state = "expired", t = t0 - 86400, e = t0 })
eq(M.Expiries(xp, 2870, t0, 14), 2, "two expiries in the window (the old one and the sale do not count)")
eq(M.Expiries(xp, 2870, t0, 30), 3, "a wider window finds the old one"); eq(M.Expiries(xp, 3858, t0), 1, "another item"); eq(M.Expiries(nil, 1, t0), 0, "no posts")
-- The best sale since a time
local bs = {}
M.PostRecord(bs, { id = 1, item = 2772, qty = 20, soldQty = 20, state = "sold", net = 7000, t = t0 - 3600, e = t0 + 100 })
M.PostRecord(bs, { id = 2, item = 3860, qty = 5, soldQty = 5, state = "sold", got = 20000, t = t0 - 3600, e = t0 + 200 })
M.PostRecord(bs, { id = 3, item = 2589, qty = 10, soldQty = 10, state = "sold", net = 90000, t = t0 - 86400, e = t0 - 50000 })
M.PostRecord(bs, { id = 4, item = 2589, qty = 10, state = "expired", t = t0 - 3600, e = t0 + 300 })
local best = M.BestSale(bs, t0)
eq(best.item, 3860, "the biggest net since the start (got x 0.95 when net is missing)"); eq(best.net, 19000, "its net")
eq(M.BestSale(bs, t0 - 86400).item, 2589, "a wider span: the old big one"); eq(M.BestSale(bs, t0 + 1000), nil, "nothing since: nil")
-- Old mail days: the "?" marker
local md = M.Fresh(nil)
M.Record(md, 100, "in", "mail", 500); M.Record(md, 105, "in", "ah", 500)
eq(M.MailDoubt(md, 103, nil), true, "a mail day before the fix: doubt")
eq(M.MailDoubt(md, 103, 101), false, "the period starts after that day: no doubt")
eq(M.MailDoubt(md, 100, nil), false, "the fix came before every mail day: no doubt")
eq(M.MailDoubt(md, nil, nil), false, "no fix day recorded: no marker")
md.weeks[10] = { ["in:mail"] = 5 }
eq(M.MailDoubt(md, 100, nil), true, "an old week with mail gold: doubt over All"); eq(M.MailDoubt(md, 100, 99), false, "but not over a period")

-- The sale toast: the post a "buyer found" line stands for
local sp = {
  { item = 7, qty = 20, unit = 1000, t = 10 },                               -- open, 10s each
  { item = 7, qty = 5, unit = 800, t = 20, soldQty = 2 },                     -- open, cheaper, 3 left
  { item = 7, qty = 10, unit = 1200, t = 5, state = "gone", gone = 990 },     -- just left the list
  { item = 8, qty = 1, unit = 50000, t = 1, state = "sold" },                 -- sold already
}
local guess = M.SaleGuess(sp, 7, 1000)
eq(guess.qty, 10, "the auction that just left the list: its units"); eq(guess.gross, 12000, "at its unit")
eq(guess.net, 11400, "after the cut"); eq(guess.exact, true, "exact: it left the list")
guess = M.SaleGuess(sp, 7, 2000)
eq(guess.qty, 3, "gone too long ago: the cheapest open post, its units left"); eq(guess.gross, 2400, "3 x 8s")
eq(guess.exact, false, "a guess")
eq(M.SaleGuess(sp, 8, 1000), nil, "a sold post is not sold twice")
eq(M.SaleGuess(sp, 9, 1000), nil, "no post: nothing to show")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
