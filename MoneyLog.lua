-- Money ledger, pure (no WoW API): daily buckets per category, periods,
-- the attribution of a gold change to its context, flips. Tested in tests\.
TenMinuteGoblin = TenMinuteGoblin or {}
local M = {}
TenMinuteGoblin.MoneyLog = M

M.DAY = 86400
M.KEEP_DAYS = 90 -- daily buckets this long, then weekly

M.IN = { "ah", "vendor", "loot", "quest", "mail", "other" }
M.OUT = { "ahbuy", "deposit", "depositlost", "vendor", "repair", "flight", "training", "postage", "cod", "other" }
M.LABELS = {
  ah = "AH", ahbuy = "AH buys", deposit = "Deposits", depositlost = "Deposits lost", vendor = "Vendor", repair = "Repairs",
  flight = "Flights", training = "Training", postage = "Postage", cod = "COD", loot = "Loot", quest = "Quests",
  mail = "Mail", other = "Other",
}
M.PERIODS = { "today", "week", "month", "all" }
M.PERIOD_LABELS = { today = "Today", week = "Week", month = "Month", all = "All" }
M.PERIOD_DAYS = { today = 1, week = 7, month = 30 }

function M.Day(t)
  return math.floor((t or 0) / M.DAY)
end

function M.Week(day)
  return math.floor(day / 7)
end

function M.Fresh(store)
  if type(store) ~= "table" then store = {} end
  if type(store.days) ~= "table" then store.days = {} end
  if type(store.weeks) ~= "table" then store.weeks = {} end
  if type(store.flips) ~= "table" then store.flips = {} end
  return store
end

local function key(dir, cat)
  return dir .. ":" .. cat
end

-- One gold change: dir "in" | "out", amount positive copper.
function M.Record(store, day, dir, cat, amount)
  if type(amount) ~= "number" or amount <= 0 or (dir ~= "in" and dir ~= "out") then
    return false
  end
  store = M.Fresh(store)
  local bucket = store.days[day]
  if type(bucket) ~= "table" then
    bucket = {}
    store.days[day] = bucket
  end
  local k = key(dir, cat or "other")
  bucket[k] = (bucket[k] or 0) + math.floor(amount)
  return true
end

-- Days older than KEEP_DAYS fold into their week.
function M.Compact(store, today)
  store = M.Fresh(store)
  local cutoff = today - M.KEEP_DAYS
  for day, bucket in pairs(store.days) do
    if type(day) == "number" and day < cutoff then
      local w = M.Week(day)
      local week = store.weeks[w]
      if type(week) ~= "table" then
        week = {}
        store.weeks[w] = week
      end
      for k, v in pairs(bucket) do
        week[k] = (week[k] or 0) + v
      end
      store.days[day] = nil
    end
  end
  return store
end

-- First day of a period, nil for all.
function M.From(period, today)
  local days = M.PERIOD_DAYS[period]
  if not days then
    return nil
  end
  return today - days + 1
end

local function add(sum, bucket, dayNet)
  local net = 0
  for k, v in pairs(bucket) do
    sum.cats[k] = (sum.cats[k] or 0) + v
    if k:sub(1, 3) == "in:" then
      sum.inTotal = sum.inTotal + v
      net = net + v
    else
      sum.outTotal = sum.outTotal + v
      net = net - v
    end
  end
  return net
end

-- Totals from fromDay (nil = everything) to today.
-- Returns { inTotal, outTotal, net, cats = { ["in:ah"] = c, ... }, perDay = { [day] = net } }.
function M.Sum(store, fromDay, today)
  store = M.Fresh(store)
  local sum = { inTotal = 0, outTotal = 0, net = 0, cats = {}, perDay = {} }
  for day, bucket in pairs(store.days) do
    if type(day) == "number" and (fromDay == nil or day >= fromDay) and (today == nil or day <= today) then
      sum.perDay[day] = add(sum, bucket)
    end
  end
  if fromDay == nil then
    for _, bucket in pairs(store.weeks) do
      add(sum, bucket)
    end
  end
  sum.net = sum.inTotal - sum.outTotal
  return sum
end

-- Rows for the page: { { cat, label, amount }, ... } for one direction,
-- zero rows skipped, biggest first.
function M.Rows(sum, dir)
  local rows = {}
  for _, cat in ipairs(dir == "in" and M.IN or M.OUT) do
    local amount = sum.cats[key(dir, cat)] or 0
    if amount > 0 then
      table.insert(rows, { cat = cat, label = M.LABELS[cat], amount = amount })
    end
  end
  table.sort(rows, function(a, b)
    if a.amount ~= b.amount then return a.amount > b.amount end
    return a.label < b.label
  end)
  return rows
end

-- Net per day for the last n days, oldest first (zeros where nothing happened).
function M.Bars(sum, today, n)
  local bars = {}
  for day = today - n + 1, today do
    table.insert(bars, sum.perDay[day] or 0)
  end
  return bars
end

-- Copper per hour; nil under a minute.
function M.PerHour(net, seconds)
  if type(net) ~= "number" or type(seconds) ~= "number" or seconds < 60 then
    return nil
  end
  return net * 3600 / seconds
end

---------------------------------------------------------------------------
-- Attribution
---------------------------------------------------------------------------

-- delta: the money change. ctx (all optional booleans unless noted):
--   loot (copper parsed from the loot line), quest, mail, mailAuction,
--   merchant, ah, ahEvent ("buy" | "post"), repair (copper), taxi, trainer,
--   postage.
-- Returns dir, cat.
function M.Classify(delta, ctx)
  ctx = ctx or {}
  if type(delta) ~= "number" or delta == 0 then
    return nil
  end
  if delta > 0 then
    if ctx.loot then return "in", "loot" end
    if ctx.quest then return "in", "quest" end
    if ctx.mail then return "in", ctx.mailAuction and "ah" or "mail" end
    if ctx.merchant then return "in", "vendor" end
    if ctx.ah then return "in", "ah" end
    return "in", "other"
  end
  if ctx.repair then return "out", "repair" end
  if ctx.cod then return "out", "cod" end
  if ctx.taxi then return "out", "flight" end
  if ctx.trainer then return "out", "training" end
  if ctx.postage then return "out", "postage" end
  if ctx.merchant then return "out", "vendor" end
  if ctx.ah then return "out", (ctx.ahEvent == "post") and "deposit" or "ahbuy" end
  return "out", "other"
end

-- "You loot 12 Silver, 5 Copper" -> 1205. words = { gold, silver, copper }
-- (the client's GOLD_AMOUNT style words without the %d).
function M.ParseMoney(text, words)
  if type(text) ~= "string" then
    return nil
  end
  words = words or { gold = "Gold", silver = "Silver", copper = "Copper" }
  local total, found = 0, false
  for amount, unit in text:gmatch("(%d+)%s+(%a+)") do
    unit = unit:lower()
    if unit == words.gold:lower() then total = total + tonumber(amount) * 10000; found = true
    elseif unit == words.silver:lower() then total = total + tonumber(amount) * 100; found = true
    elseif unit == words.copper:lower() then total = total + tonumber(amount); found = true
    end
  end
  return found and total or nil
end

---------------------------------------------------------------------------
-- Flips: items bought through Deals, then sold
---------------------------------------------------------------------------

function M.FlipBought(flips, itemID, copper)
  if type(itemID) ~= "number" or type(copper) ~= "number" or copper <= 0 then
    return
  end
  local f = flips[itemID]
  if type(f) ~= "table" then
    f = { bought = 0, sold = 0, buys = 0, sales = 0 }
    flips[itemID] = f
  end
  f.bought = f.bought + copper
  f.buys = f.buys + 1
end

-- A sale of an item that was bought as a flip counts toward it; others are ignored.
function M.FlipSold(flips, itemID, copper)
  local f = type(itemID) == "number" and flips[itemID]
  if type(f) ~= "table" or type(copper) ~= "number" or copper <= 0 then
    return false
  end
  f.sold = f.sold + copper
  f.sales = f.sales + 1
  return true
end

-- Returns sold - bought, bought, sold.
function M.FlipTotal(flips)
  local bought, sold = 0, 0
  for _, f in pairs(flips or {}) do
    bought = bought + (f.bought or 0)
    sold = sold + (f.sold or 0)
  end
  return sold - bought, bought, sold
end

---------------------------------------------------------------------------
-- Posts: every auction posted, and what became of it
---------------------------------------------------------------------------
-- post = { id = auctionID, item, key ("gr:" for greens), qty, stack, unit,
--          bid, buyout, dur (hours), dep (deposit, est = true when
--          estimated), t (posted), state = nil | "sold" | "expired" |
--          "cancelled", e (ended), got (copper) }
M.POST_DAYS = 90

function M.PostRecord(posts, post)
  if type(posts) ~= "table" or type(post) ~= "table" or type(post.item) ~= "number" then
    return nil
  end
  if post.id then
    for _, p in ipairs(posts) do
      if p.id == post.id then return p end
    end
  end
  if post.mailSold == nil then post.mailSold = 0 end
  table.insert(posts, post)
  return post
end

-- The oldest open post of an item (nearest unit price when given) gets the
-- outcome. Returns the post or nil.
function M.PostMatch(posts, itemID, state, now, extra)
  local best
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and p.state == nil then
      if best == nil or (extra and extra.unit and p.unit and math.abs(p.unit - extra.unit) < math.abs((best.unit or 0) - extra.unit))
          or (not (extra and extra.unit) and (p.t or 0) < (best.t or 0)) then
        best = p
      end
    end
  end
  if best then
    best.state = state
    best.e = now
    for k, v in pairs(extra or {}) do best[k] = v end
  end
  return best
end

-- A post's room counts the units sale mails took (mailSold), not soldQty:
-- the owned list raises soldQty first (M.PostRemaining) and those units'
-- mails come later. (A post saved before mailSold: its soldQty, as counted then.)
local function Room(p)
  if p.mailSold == nil then p.mailSold = p.soldQty or 0 end
  return (p.qty or 1) - p.mailSold
end

-- A sale of `count` units of an item: the post it fits (open or gone, with
-- units left, the unit price nearest the sale's) takes them (got, net, dep
-- and basis summed by share); it closes when every unit is gone and never
-- over-fills: units beyond its quantity flow to the next post, and the rest
-- are dropped. Returns the first post and whether it closed.
function M.PostSale(posts, itemID, count, now, extra)
  count = (type(count) == "number" and count > 0) and count or 1
  local unit = extra and extra.unit
  local candidates = {}
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and M.PostOpen(p) and Room(p) > 0 then
      table.insert(candidates, p)
    end
  end
  if #candidates == 0 then return nil, false end
  -- the post priced like the sale first (within 2%), then one with room for
  -- the whole count, then the nearest price, then the oldest
  local function same(p)
    return unit and p.unit and math.abs(p.unit - unit) <= math.max(1, unit * 0.02)
  end
  table.sort(candidates, function(a, b)
    local sameA, sameB = same(a) or false, same(b) or false
    if sameA ~= sameB then return sameA end
    local fitA, fitB = Room(a) >= count, Room(b) >= count
    if fitA ~= fitB then return fitA end
    if unit and a.unit and b.unit and a.unit ~= b.unit then return math.abs(a.unit - unit) < math.abs(b.unit - unit) end
    return (a.t or 0) < (b.t or 0)
  end)
  local first, firstClosed, left = nil, false, count
  for _, p in ipairs(candidates) do
    if left <= 0 then break end
    local take = math.min(Room(p), left)
    local share = take / count
    p.mailSold = p.mailSold + take
    p.soldQty = math.max(p.soldQty or 0, p.mailSold)
    for k, v in pairs(extra or {}) do
      if k == "got" or k == "net" or k == "dep" or k == "basis" then p[k] = (p[k] or 0) + math.floor(v * share + 0.5)
      elseif k ~= "unit" then p[k] = v end
    end
    p.unit = p.unit or unit
    local closed = p.mailSold >= (p.qty or 1)
    if closed then p.state, p.e = "sold", now end
    if not first then first, firstClosed = p, closed end
    left = left - take
  end
  return first, firstClosed
end

-- A post still waiting for its outcome: open, or gone from the owned list
-- without a word yet (this client fires AUCTION_CANCELED for any auction
-- leaving the list: sales and expiries too).
function M.PostOpen(p)
  return type(p) == "table" and (p.state == nil or p.state == "gone")
end

-- The auction left the owned list: nothing is known yet; the sale or expiry
-- mail will say. Returns the post or nil.
function M.PostGone(posts, auctionID, now)
  for _, p in ipairs(posts or {}) do
    if p.id == auctionID and p.state == nil then
      p.state, p.gone = "gone", now
      return p
    end
  end
  return nil
end

-- The player cancelled it (the CancelAuction call): a real cancel.
function M.PostCancelled(posts, auctionID, now)
  for _, p in ipairs(posts or {}) do
    if p.id == auctionID and M.PostOpen(p) then
      p.state, p.e = "cancelled", now
      return p
    end
  end
  return nil
end

-- An expiry mail matches the post whose duration ended nearest the mail's
-- time (start + hours), the quantity returned breaking ties.
function M.PostExpire(posts, itemID, now, qty)
  local best, bestGap
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and M.PostOpen(p) then
      local ends = (p.t or 0) + (tonumber(p.dur) or 24) * 3600
      local gap = math.abs(now - ends)
      if qty and (p.qty or 1) ~= qty then gap = gap + 6 * 3600 end
      if best == nil or gap < bestGap then best, bestGap = p, gap end
    end
  end
  if best then
    best.state, best.e, best.back = "expired", now, qty
  end
  return best
end

-- The owned list shows fewer units than were posted: the rest sold.
function M.PostRemaining(post, remaining)
  if type(post) ~= "table" or type(remaining) ~= "number" then return 0 end
  local sold = math.max(0, (post.qty or 1) - remaining)
  if sold > (post.soldQty or 0) then post.soldQty = sold end
  return post.soldQty or 0
end

-- The cancelled mail of an auction AUCTION_CANCELED already closed: that
-- post (cancelled, nothing back yet) gets its units back. Only when no such
-- post exists (the event was missed) does an open post get cancelled.
function M.CancelMailMatch(posts, itemID, now, qty)
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and p.state == "cancelled" and p.back == nil then
      p.back = qty
      return p
    end
  end
  -- a gone post of the item with that quantity: it was the cancel
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and M.PostOpen(p) and (qty == nil or (p.qty or 1) == qty) then
      p.state, p.e, p.back = "cancelled", now, qty
      return p
    end
  end
  return nil
end

-- An expiry: the deposit, spent when posted, is lost. What the ledger holds
-- under deposits moves to deposits lost (nothing is spent twice). Returns
-- the amount moved.
function M.DepositLost(store, today, amount)
  if type(amount) ~= "number" or amount <= 0 then return 0 end
  local left = M.Refund(store, today, "deposit", amount)
  local moved = amount - left
  if moved > 0 then M.Record(store, today, "out", "depositlost", moved) end
  return moved
end

function M.PostsPrune(posts, now, days)
  local cutoff = now - (days or M.POST_DAYS) * M.DAY
  for i = #posts, 1, -1 do
    local p = posts[i]
    if (p.e or p.t or 0) < cutoff then table.remove(posts, i) end
  end
  return posts
end

-- Expiries of one item in the last `days` (14): the count RULES calls
-- "repeated" (reprice, vendor or stop).
function M.Expiries(posts, itemID, now, days)
  local cutoff = (now or 0) - (days or 14) * M.DAY
  local n = 0
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and p.state == "expired" and (p.e or p.t or 0) >= cutoff then n = n + 1 end
  end
  return n
end

-- The best sale since `fromTime`: the post that netted the most (a part sale
-- counts what it got so far). nil without one.
function M.BestSale(posts, fromTime)
  local best
  for _, p in ipairs(posts or {}) do
    local when = p.e or p.gone or p.t or 0
    local net = p.net or (p.got and math.floor(p.got * 0.95)) or 0
    if (p.soldQty or 0) > 0 and net > 0 and when >= (fromTime or 0) and (best == nil or net > best.net) then
      best = { item = p.item, net = net, qty = p.soldQty, unit = p.unit, t = when }
    end
  end
  return best
end

-- Did the period's mail income come from before the ledger fix (fixDay)?
-- Until 0.7.0 a sale's gold could be booked twice, as AH and as mail; old
-- days cannot be rewritten, so the Mail row says "?" over them.
function M.MailDoubt(store, fixDay, fromDay)
  if type(store) ~= "table" or type(fixDay) ~= "number" then return false end
  for day, bucket in pairs(store.days or {}) do
    if type(day) == "number" and day < fixDay and (fromDay == nil or day >= fromDay) and (bucket["in:mail"] or 0) > 0 then
      return true
    end
  end
  if fromDay == nil then
    for _, bucket in pairs(store.weeks or {}) do
      if (bucket["in:mail"] or 0) > 0 then return true end
    end
  end
  return false
end

-- { posted, sold, expired, cancelled, open, rate (sold / decided), bestDur (hours) }
function M.PostStats(posts)
  local s = { posted = 0, sold = 0, expired = 0, cancelled = 0, open = 0, byDur = {} }
  for _, p in ipairs(posts or {}) do
    s.posted = s.posted + 1
    if p.state == "sold" then s.sold = s.sold + 1
    elseif p.state == "expired" then s.expired = s.expired + 1
    elseif p.state == "cancelled" then s.cancelled = s.cancelled + 1
    else s.open = s.open + 1 end -- open, or gone and not yet explained
    if p.dur and (p.state == "sold" or p.state == "expired") then
      local d = s.byDur[p.dur] or { sold = 0, n = 0 }
      d.n = d.n + 1
      if p.state == "sold" then d.sold = d.sold + 1 end
      s.byDur[p.dur] = d
    end
  end
  local decided = s.sold + s.expired
  s.rate = decided > 0 and s.sold / decided or nil
  local bestRate
  for dur, d in pairs(s.byDur) do
    local rate = d.sold / d.n
    if d.n >= 3 and (bestRate == nil or rate > bestRate) then s.bestDur, bestRate = dur, rate end
  end
  return s
end

-- A seller invoice (GetInboxInvoiceInfo: bid = the sale price as Blizzard's
-- mail shows it, buyout = the price it was listed at, deposit refunded,
-- consignment = the house's cut, count sold) -> what came in.
-- gross = the sale; net = gross - cut (income); refund = the deposit back;
-- moneyIn = what the mail pays out (the header's money when given: bid +
-- deposit - consignment); unit = gross per unit.
function M.SaleFromInvoice(bid, buyout, deposit, consignment, count, money)
  local gross = (type(bid) == "number" and bid > 0) and bid or ((type(buyout) == "number" and buyout > 0) and buyout or 0)
  local cut = type(consignment) == "number" and consignment or 0
  local refund = type(deposit) == "number" and deposit or 0
  count = (type(count) == "number" and count > 0) and count or 1
  local moneyIn = (type(money) == "number" and money > 0) and money or math.max(0, gross + refund - cut)
  return {
    gross = gross, cut = cut, net = math.max(0, gross - cut), refund = refund,
    moneyIn = moneyIn, count = count, unit = math.floor(gross / count),
  }
end

-- A buyer invoice: what was paid (bid: a buyout is a bid at the buyout), per unit.
function M.BuyFromInvoice(bid, buyout, count)
  local cost = (type(bid) == "number" and bid > 0) and bid or ((type(buyout) == "number" and buyout > 0) and buyout or 0)
  count = (type(count) == "number" and count > 0) and count or 1
  return { cost = cost, count = count, unit = math.floor(cost / count) }
end

-- Takes an amount back out of a bucket (a purse delta written before its
-- exact figure arrived). Returns what was removed.
function M.Unrecord(store, day, dir, cat, amount)
  if type(amount) ~= "number" or amount <= 0 then return 0 end
  store = M.Fresh(store)
  local bucket = store.days[day]
  local k = key(dir, cat or "other")
  if type(bucket) ~= "table" or (bucket[k] or 0) <= 0 then return 0 end
  local take = math.min(amount, bucket[k])
  bucket[k] = bucket[k] - take
  if bucket[k] <= 0 then bucket[k] = nil end
  return take
end

---------------------------------------------------------------------------
-- Meeting ledgers: an exact figure and its purse delta arrive in either
-- order, seconds apart. Whichever comes first waits here for the other.
---------------------------------------------------------------------------
-- ledger = list of { amount, t, window, ... }; entries older than the window
-- (their own, else the take's) are dropped on the next take (a counterpart
-- that never came). Mail money waits longer: the sale mail's close can trail
-- its purse change by many seconds when a whole inbox is opened at once.
M.MEET_WINDOW = 10
M.MAIL_WINDOW = 120

function M.LedgerAdd(ledger, amount, now, extra)
  if type(ledger) ~= "table" or type(amount) ~= "number" or amount <= 0 then return nil end
  local entry = { amount = amount, t = now or 0 }
  for k, v in pairs(extra or {}) do entry[k] = v end
  table.insert(ledger, entry)
  return entry
end

-- Takes up to `amount` from the live entries, oldest first. Returns the
-- amount taken and the parts: { { amount = taken from it, ...its fields } }.
function M.LedgerTake(ledger, amount, now, window)
  local taken, parts = 0, {}
  if type(ledger) ~= "table" or type(amount) ~= "number" or amount <= 0 then return 0, parts end
  window = window or M.MEET_WINDOW
  local i = 1
  while i <= #ledger do
    local e = ledger[i]
    if now ~= nil and (now - (e.t or 0)) > (e.window or window) then
      table.remove(ledger, i)
    else
      local left = amount - taken
      if left > 0 and e.amount > 0 then
        local take = math.min(left, e.amount)
        local part = { amount = take }
        for k, v in pairs(e) do if k ~= "amount" and k ~= "t" then part[k] = v end end
        table.insert(parts, part)
        taken = taken + take
        e.amount = e.amount - take
      end
      if e.amount <= 0 then table.remove(ledger, i) else i = i + 1 end
    end
  end
  return taken, parts
end

-- A refund of something spent (a deposit back): taken off the newest "out"
-- buckets of that category within 30 days, so the spend is not overstated.
-- Returns what could not be matched (nothing recorded to refund).
function M.Refund(store, today, cat, amount)
  if type(amount) ~= "number" or amount <= 0 then return 0 end
  store = M.Fresh(store)
  local k = key("out", cat or "other")
  local left = amount
  for day = today, today - 30, -1 do
    local bucket = store.days[day]
    if type(bucket) == "table" and (bucket[k] or 0) > 0 then
      local take = math.min(left, bucket[k])
      bucket[k] = bucket[k] - take
      if bucket[k] == 0 then bucket[k] = nil end
      left = left - take
      if left <= 0 then return 0 end
    end
  end
  return left
end

-- When an auction seen for the first time was posted: now less the time
-- it has already run.
function M.BackDate(now, durHours, secondsLeft)
  if type(durHours) ~= "number" or type(secondsLeft) ~= "number" then return now end
  return math.floor(now - math.max(0, durHours * 3600 - secondsLeft))
end

-- Duration index (1..3 as the post call gives it) -> hours.
function M.DurationHours(index, durations)
  durations = durations or { 2, 8, 24 }
  return durations[tonumber(index) or 0] or durations[#durations]
end

-- A post seen on the owned list matches a hooked post (same item and
-- quantity, nearest unit price) not yet given an auction id.
function M.PendingMatch(pending, itemID, qty, unit)
  local best, bestAt
  for i, p in ipairs(pending or {}) do
    if p.item == itemID and (p.qty or 1) == (qty or 1) and p.id == nil then
      local d = math.abs((p.unit or 0) - (unit or 0))
      if best == nil or d < math.abs((best.unit or 0) - (unit or 0)) then best, bestAt = p, i end
    end
  end
  return best, bestAt
end

-- Hours left -> the duration it was posted with (2 / 8 / 24 on this client).
function M.DurationFrom(secondsLeft, durations)
  durations = durations or { 2, 8, 24 }
  local hours = (tonumber(secondsLeft) or 0) / 3600
  for _, d in ipairs(durations) do
    if hours <= d then return d end
  end
  return durations[#durations]
end

-- What a "buyer found" line is worth: the item's post that just left the
-- owned list (gone within `window` seconds, the newest), else its cheapest
-- open post (the cheapest sells first). Its units still unsold x its unit,
-- after the cut. Returns { post, qty, gross, net, exact } or nil. exact: the
-- auction left the list, so all of its units sold.
function M.SaleGuess(posts, itemID, now, cut, window)
  cut, window = cut or 0.95, window or 600
  local gone, open
  for _, p in ipairs(posts or {}) do
    if p.item == itemID and type(p.unit) == "number" and p.unit > 0 and ((p.qty or 1) - (p.soldQty or 0)) > 0 then
      if p.state == "gone" and (now or 0) - (p.gone or 0) <= window then
        if gone == nil or (p.gone or 0) > (gone.gone or 0) then gone = p end
      elseif p.state == nil then
        if open == nil or p.unit < open.unit or (p.unit == open.unit and (p.t or 0) < (open.t or 0)) then open = p end
      end
    end
  end
  local p = gone or open
  if not p then return nil end
  local qty = (p.qty or 1) - (p.soldQty or 0)
  local gross = p.unit * qty
  return { post = p, qty = qty, gross = gross, net = math.floor(gross * cut), exact = gone ~= nil }
end

---------------------------------------------------------------------------
-- 0.15.0: gold over time and where it came from
---------------------------------------------------------------------------

M.KEEP_HOURS = 48    -- hourly gold readings this long (Today's line)
M.KEEP_EOD = 400     -- a day's last gold reading this long

-- A purse reading: the hour's last value and the day's last value.
function M.GoldSample(store, t, gold)
  if type(gold) ~= "number" or type(t) ~= "number" then return false end
  store = M.Fresh(store)
  if type(store.hours) ~= "table" then store.hours = {} end
  if type(store.eod) ~= "table" then store.eod = {} end
  local hour, day = math.floor(t / 3600), M.Day(t)
  store.hours[hour] = gold
  store.eod[day] = gold
  for h in pairs(store.hours) do if type(h) ~= "number" or h < hour - M.KEEP_HOURS then store.hours[h] = nil end end
  for d in pairs(store.eod) do if type(d) ~= "number" or d < day - M.KEEP_EOD then store.eod[d] = nil end end
  return true
end

-- A day's net (in minus out), 0 without a bucket.
function M.DayNet(store, day)
  local bucket = type(store) == "table" and type(store.days) == "table" and store.days[day] or nil
  local net = 0
  for k, v in pairs(type(bucket) == "table" and bucket or {}) do
    if type(v) == "number" then net = net + (k:sub(1, 3) == "in:" and v or -v) end
  end
  return net
end

-- Gold at the end of each day from fromDay (nil: the oldest day known) to
-- today, oldest first: { { key = day, gold } }. Today's is the purse now;
-- a day without a reading is the next day's less that day's net.
function M.GoldLine(store, gold, fromDay, today)
  store = M.Fresh(store)
  local eod = type(store.eod) == "table" and store.eod or {}
  local g = type(gold) == "number" and gold or eod[today]
  if type(g) ~= "number" or type(today) ~= "number" then return {} end
  if fromDay == nil then
    fromDay = today
    for d in pairs(store.days) do if type(d) == "number" and d < fromDay then fromDay = d end end
    for d in pairs(eod) do if type(d) == "number" and d < fromDay then fromDay = d end end
    fromDay = math.max(fromDay, today - M.KEEP_EOD)
  end
  local points = { { key = today, gold = g } }
  for day = today - 1, fromDay, -1 do
    g = eod[day] or (g - M.DayNet(store, day + 1))
    table.insert(points, 1, { key = day, gold = g })
  end
  return points
end

-- Today hour by hour: the day's opening gold, then each hour's last reading
-- (the one before where none), the purse now last. now = time().
function M.HourLine(store, gold, now)
  store = M.Fresh(store)
  if type(gold) ~= "number" or type(now) ~= "number" then return {} end
  local hours = type(store.hours) == "table" and store.hours or {}
  local eod = type(store.eod) == "table" and store.eod or {}
  local today = M.Day(now)
  local h0, h1 = today * 24, math.floor(now / 3600)
  local open = eod[today - 1] or (gold - M.DayNet(store, today))
  local points = { { key = h0 - 1, gold = open } }
  local prev = open
  for h = h0, h1 do
    prev = hours[h] or prev
    points[#points + 1] = { key = h, gold = prev }
  end
  points[#points].gold = gold
  return points
end

-- Several characters' lines as one: summed by key, each line carrying its
-- last value forward (and its first value back) where it has no point.
function M.SumLines(lines)
  local keys, seen = {}, {}
  for _, line in ipairs(lines or {}) do
    for _, p in ipairs(line) do if not seen[p.key] then seen[p.key] = true; keys[#keys + 1] = p.key end end
  end
  table.sort(keys)
  local out = {}
  for _, k in ipairs(keys) do
    local total = 0
    for _, line in ipairs(lines) do
      local v = line[1] and line[1].gold or 0
      for _, p in ipairs(line) do if p.key <= k then v = p.gold else break end end
      total = total + v
    end
    out[#out + 1] = { key = k, gold = total }
  end
  return out
end

-- Where the money came from: AH, vendor, loot, quests, other (mail and the
-- rest), every source even at zero. Returns the list { key, label, amount,
-- share } and the total.
M.SOURCES = {
  { key = "ah", label = "AH", cats = { "ah" } },
  { key = "vendor", label = "Vendor", cats = { "vendor" } },
  { key = "loot", label = "Loot", cats = { "loot" } },
  { key = "quest", label = "Quests", cats = { "quest" } },
  { key = "other", label = "Other", cats = { "mail", "other" } },
}
function M.Sources(sum)
  local cats = type(sum) == "table" and sum.cats or {}
  local list, total = {}, 0
  for _, s in ipairs(M.SOURCES) do
    local amount = 0
    for _, c in ipairs(s.cats) do amount = amount + (cats["in:" .. c] or 0) end
    total = total + amount
    list[#list + 1] = { key = s.key, label = s.label, amount = amount }
  end
  for _, s in ipairs(list) do s.share = total > 0 and s.amount / total or 0 end
  return list, total
end

-- A line's low and high (for the chart's scale); nil, nil when empty.
function M.Range(points)
  local lo, hi
  for _, p in ipairs(points or {}) do
    if lo == nil or p.gold < lo then lo = p.gold end
    if hi == nil or p.gold > hi then hi = p.gold end
  end
  return lo, hi
end

return M
