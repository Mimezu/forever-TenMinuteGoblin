-- Pure helpers (no WoW API), tested with lua5.1 in tests\.
-- Money text, price statistics, the deal filter, flip math, recipe profit,
-- the sell word and readers for the hourly data addon.
TenMinuteGoblin = TenMinuteGoblin or {}
local L = {}
TenMinuteGoblin.Logic = L

L.AH_CUT = 0.95          -- the auction house keeps 5%
L.DEPOSIT_RATE = 0.15    -- one 12 h posting: 15% of the vendor sell price
L.DAY = 86400
L.FRESH = 3 * 3600       -- data addon counts as fresh under 3 h
L.RECENT_DAYS = 14       -- own sales inside this window count as evidence

-- Thresholds. All money in copper.
L.Rules = {
  discount = 0.35,       -- a deal is at least this far under usual
  minGain = 500,         -- 5s per unit after the cut
  minLot = 5000,         -- and 50s over a lot of up to 20 units
  lotSize = 20,
  minDays = 5,           -- seen on at least this many days
  minQty = 3,            -- median listed quantity: never a lone listing
  maxSpread = 0.5,       -- daily minimums swing less than half of usual
  maxAge = 1,            -- today's or yesterday's scan
  flipMinGain = 100,     -- AH below vendor: 1s per unit
  merchantMinGain = 2000,-- merchant item: 20s per unit after cut and deposit
  craftMinProfit = 1000, -- 10s per craft
  craftMargin = 0.15,    -- and 15% over the reagent cost
  craftMinBatchProfit = 5000, -- 50s+ batch profit unlocks high-volume stackables
  craftMinUnitProfit = 50,    -- 50c/unit floor for batch-qualified stackables
  craftBatchMax = 40,    -- max stackable craft batch
  resetMinMargin = 0.20, -- thin-wall reset requires 20%+ ROI
  resetMinGain = 5000,   -- and 50s+ net gain
  resetShare = 0.15,     -- spend at most 15% of gold on one reset
  deMinMargin = 0.25,    -- AH-to-DE flip requires 25%+ over buyout
  holdBelow = 0.75,      -- today under 75% of usual: hold
  postAbove = 0.90,      -- today at 90% of usual or more: post
  fastCoverage = 0.6,    -- seen on 60% of the window's days
  buyBelow = 0.8,        -- a live price under 80% of the forecast target: buy for the rise
  minConf = 0.6,         -- a forecast counts from 60% confidence
  flipMinConf = 0.6,     -- a live buy-to-flip needs this much (the analyser's minConf is only its forecast floor)
  flipMaxRise = 1.5,     -- a target over 1.5x the item's level is noise, never a live flip
  flipShare = 0.25,      -- one live flip spends at most a quarter of the budget
  maxExpiries = 2,       -- this many expiries of an item: never ask more than the live low; vendor when he pays as much
  skillCost = 200,       -- a skill-up craft may cost up to 2s after selling the product
  craftMinRate = 0.35,   -- the analyser's: no Make under this region sale rate
  craftMinSold = 2,      -- or under this many sold a day in the region
  -- a skill point's chance by the recipe's colour (the analyser's skillChance wins)
  skillChance = { orange = 1, yellow = 0.75, green = 0.25, grey = 0 },
}

-- The analyser owns the thresholds (TenMinuteGoblinData.rules); the table
-- above is only the fallback. Known names map onto ours; unknown ones ride
-- along. Returns a full rules table.
L.RULE_NAMES = { cut = "cut", minGain = "minGain", minLot = "minLot", lotSize = "lotSize", minDays = "minDays",
  minQty = "minQty", maxSpread = "maxSpread", maxAge = "maxAge", buyRatio = "discount", discount = "discount",
  vendorRatio = "merchantRatio", flipMinGain = "flipMinGain", merchantMinGain = "merchantMinGain",
  craftMinProfit = "craftMinProfit", craftMargin = "craftMargin", holdBelow = "holdBelow", postAbove = "postAbove",
  fastCoverage = "fastCoverage", buyBelow = "buyBelow", minConf = "minConf", flipMinConf = "flipMinConf" }
function L.RulesFrom(given)
  local rules = {}
  for k, v in pairs(L.Rules) do rules[k] = v end
  if type(given) == "table" then
    for k, v in pairs(given) do
      local ours = L.RULE_NAMES[k] or k
      if type(v) == "number" then
        if ours == "discount" and v > 0.5 and v <= 1 then v = 1 - v end -- buyRatio 0.65 = 35% under
        rules[ours] = v
      elseif (k == "deposit" or k == "depositRates") and type(v) == "table" then
        local rates = {}
        for h, r in pairs(v) do if tonumber(h) and tonumber(r) then rates[tonumber(h)] = tonumber(r) end end
        if next(rates) then rules.deposit = rates end
      elseif k == "skillChance" and type(v) == "table" then
        local chance = {}
        for colour, c in pairs(L.Rules.skillChance) do chance[colour] = tonumber(v[colour]) or c end
        rules.skillChance = chance
      elseif k == "itemVerdicts" and type(v) == "table" then
        rules.itemVerdicts = v           -- [itemID] = { nocraft, craftMinLow, sellMax, vendor, nobuy }
      end
    end
  end
  if rules.cut then L.AH_CUT = rules.cut end
  return rules
end

---------------------------------------------------------------------------
-- Money and time
---------------------------------------------------------------------------

local function round(n)
  return math.floor(n + 0.5)
end

-- 123456 -> "12g 34s"; 1234 -> "12s 34c"; 5 -> "5c"; two units at most.
function L.Money(copper)
  if type(copper) ~= "number" then
    return "?"
  end
  local sign = copper < 0 and "-" or ""
  copper = round(math.abs(copper))
  local g = math.floor(copper / 10000)
  local s = math.floor(copper / 100) % 100
  local c = copper % 100
  if g > 0 then
    return sign .. g .. "g" .. (s > 0 and (" " .. s .. "s") or "")
  elseif s > 0 then
    return sign .. s .. "s" .. (c > 0 and (" " .. c .. "c") or "")
  end
  return sign .. c .. "c"
end

-- Same with gold/silver/copper colour codes.
function L.MoneyColor(copper)
  if type(copper) ~= "number" then
    return "|cff808080?|r"
  end
  local colors = { g = "ffd700", s = "c7c7cf", c = "eda55f" }
  return (L.Money(copper):gsub("(%d+)([gsc])", function(n, unit)
    return "|cff" .. colors[unit] .. n .. unit .. "|r"
  end))
end

-- Money for a sentence: whole silver from 10s up ("54s 99c" -> "55s",
-- "1g 19s 80c" -> "1g 20s"), coppers only under 10s. Exact money stays in
-- tooltips and AH actions.
function L.RoundMoney(copper)
  if type(copper) ~= "number" then return "?" end
  local sign = copper < 0 and -1 or 1
  local c = math.abs(copper)
  if c >= 1000 then c = math.floor(c / 100 + 0.5) * 100 end
  return L.Money(sign * c)
end

-- Signed and rounded for a sentence.
function L.RoundGain(copper)
  if type(copper) ~= "number" then return "?" end
  return (copper >= 0 and "+" or "") .. L.RoundMoney(copper)
end

-- Signed: "+1g 20s" / "-3s".
function L.Gain(copper)
  if type(copper) ~= "number" then
    return "?"
  end
  if copper >= 0 then
    return "+" .. L.Money(copper)
  end
  return L.Money(copper)
end

-- 0 -> "now", 2400 -> "40m", 7200 -> "2h", 172800 -> "2d"
function L.AgeText(seconds)
  if type(seconds) ~= "number" or seconds < 0 then
    return "?"
  end
  if seconds < 60 then
    return "now"
  elseif seconds < 3600 then
    return math.floor(seconds / 60) .. "m"
  elseif seconds < L.DAY then
    return math.floor(seconds / 3600) .. "h"
  end
  return math.floor(seconds / L.DAY) .. "d"
end

---------------------------------------------------------------------------
-- Statistics over Auctionator's price history
---------------------------------------------------------------------------

-- Median of a list of numbers (copy, sorted). nil when empty.
function L.Median(list)
  local n = #list
  if n == 0 then
    return nil
  end
  local sorted = {}
  for i = 1, n do
    sorted[i] = list[i]
  end
  table.sort(sorted)
  if n % 2 == 1 then
    return sorted[(n + 1) / 2]
  end
  return (sorted[n / 2] + sorted[n / 2 + 1]) / 2
end

-- Value at fraction p (0..1) of a sorted list.
local function percentile(sorted, p)
  local n = #sorted
  if n == 0 then
    return nil
  end
  local index = math.max(1, math.min(n, math.ceil(p * n)))
  return sorted[index]
end

-- history: list of { day = n, min = copper, max = copper, qty = n|nil },
-- any order. today: current day number. Returns nil without history.
function L.Stats(history, today)
  if type(history) ~= "table" or #history == 0 then
    return nil
  end
  local rows = {}
  for _, row in ipairs(history) do
    if type(row.min) == "number" and row.min > 0 and type(row.day) == "number" then
      table.insert(rows, row)
    end
  end
  if #rows == 0 then
    return nil
  end
  table.sort(rows, function(a, b) return a.day < b.day end)

  local mins, qtys = {}, {}
  local low, high
  for _, row in ipairs(rows) do
    table.insert(mins, row.min)
    if type(row.qty) == "number" then
      table.insert(qtys, row.qty)
    end
    low = (low == nil or row.min < low) and row.min or low
    high = (high == nil or row.min > high) and row.min or high
  end
  local sortedMins = {}
  for i, v in ipairs(mins) do sortedMins[i] = v end
  table.sort(sortedMins)
  local usual = L.Median(mins)
  local spread = (percentile(sortedMins, 0.75) - percentile(sortedMins, 0.25)) / usual

  -- Turnover: listed quantity fell by a fifth from one seen day to the next
  -- while the minimum price held (not more than 10% lower). Expiry can do
  -- the same, so this is only "likely" evidence.
  local turnover = 0
  for i = 2, #rows do
    local prev, cur = rows[i - 1], rows[i]
    if type(prev.qty) == "number" and type(cur.qty) == "number" and prev.qty > 0
        and cur.qty <= prev.qty * 0.8 and cur.min >= prev.min * 0.9 then
      turnover = turnover + 1
    end
  end

  local last = rows[#rows]
  local maxQty = 0
  for _, q in ipairs(qtys) do
    if q > maxQty then maxQty = q end
  end
  return {
    days = #rows,
    usual = usual,
    low = low,
    high = high,
    qty = L.Median(qtys) or 0,
    maxQty = maxQty,
    lastDay = last.day,
    lastMin = last.min,
    lastQty = last.qty,
    age = type(today) == "number" and (today - last.day) or nil,
    spread = spread,
    stable = spread <= 0.6,
    turnover = turnover,
  }
end

---------------------------------------------------------------------------
-- Does it sell?
---------------------------------------------------------------------------

-- stats: from L.Stats (or nil). extra (all optional):
--   own = own sales in the recent window, sold = units sold in 7 days
--   (data addon), sells = "fast"|"slow" (data addon), rate = TSM sale rate
--   (0..1), windowDays = history window (default 21).
-- Returns level ("fast" | "slow" | nil) and confidence
-- ("known" | "likely" | "unknown").
function L.Sells(stats, extra)
  extra = extra or {}
  if type(extra.own) == "number" and extra.own > 0 then
    return (extra.own >= 2) and "fast" or "slow", "known"
  end
  if type(extra.sold) == "number" then
    if extra.sold >= 5 then return "fast", "known" end
    if extra.sold >= 1 then return "slow", "known" end
    return nil, "known"
  end
  if extra.sells == "fast" or extra.sells == "slow" then
    return extra.sells, "known"
  end
  if type(extra.rate) == "number" then
    if extra.rate >= 0.3 then return "fast", "known" end
    if extra.rate > 0.05 then return "slow", "known" end
    return nil, "known"
  end
  if type(stats) ~= "table" then
    return nil, "unknown"
  end
  -- windowDays: the days the database was actually scanned (at most the
  -- history window), so a gap in scanning is not read as a gap in sales.
  local window = math.max(1, extra.windowDays or 21)
  local coverage = stats.days / window
  if coverage >= L.Rules.fastCoverage and ((stats.turnover >= 2 and stats.qty >= 5) or stats.qty >= 50) then
    return "fast", "likely"
  end
  if stats.days >= 3 and stats.turnover >= 1 then
    return "slow", "likely"
  end
  return nil, "unknown"
end

function L.SellsWord(level)
  if level == "fast" then return "Fast" end
  if level == "slow" then return "Slow" end
  return "?"
end

function L.SellWeight(level)
  if level == "fast" then return 1 end
  if level == "slow" then return 0.5 end
  return 0.2
end

---------------------------------------------------------------------------
-- Deals: cheap now against usual, with steady supply
---------------------------------------------------------------------------

-- stats: L.Stats result. now: last seen minimum (copper). sells: level.
-- Returns nil, or { now, usual, gain, off, score, sells }.
function L.Deal(stats, now, sells, rules)
  rules = rules or L.Rules
  if type(stats) ~= "table" or type(now) ~= "number" or now <= 0 then
    return nil
  end
  if stats.days < rules.minDays or stats.qty < rules.minQty then
    return nil
  end
  if (stats.spread or 0) > rules.maxSpread then
    return nil -- the "usual" of a swinging price is not a usual
  end
  if stats.age ~= nil and stats.age > rules.maxAge then
    return nil
  end
  local usual = stats.usual
  if not usual or usual <= 0 or now > usual * (1 - rules.discount) then
    return nil
  end
  local gain = usual * L.AH_CUT - now
  local units = math.min(rules.lotSize, math.max(1, stats.lastQty or stats.qty or 1))
  local lot = gain * units
  if gain < rules.minGain or lot < rules.minLot then
    return nil
  end
  return {
    now = now,
    usual = usual,
    gain = gain,
    lot = lot,
    units = units,
    off = 1 - now / usual,
    sells = sells,
    score = lot * L.SellWeight(sells),
  }
end

-- Sort by score, best first. showUnproven=false drops rows without sell
-- evidence.
function L.RankDeals(list, showUnproven)
  local out = {}
  for _, row in ipairs(list) do
    if showUnproven or row.sells ~= nil then
      table.insert(out, row)
    end
  end
  table.sort(out, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return (a.name or "") < (b.name or "")
  end)
  return out
end

---------------------------------------------------------------------------
-- Vendor flips
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Forecasts: buy today, it is cheap, it will rise
---------------------------------------------------------------------------

-- items[id].fc = { target, days, by, conf, low, why } normalised: conf as a
-- fraction, by as given (a unix time or a weekday word). nil without a target.
function L.Forecast(item)
  local fc = type(item) == "table" and item.fc
  if type(fc) ~= "table" or type(fc.target) ~= "number" or fc.target <= 0 then return nil end
  local conf = tonumber(fc.conf)
  if conf and conf > 1 then conf = conf / 100 end
  return { target = fc.target, days = tonumber(fc.days), by = fc.by, conf = conf, low = tonumber(fc.low), why = fc.why,
    n = tonumber(fc.n or fc.samples) }
end

-- "Fri" from a unix time, the word itself when `by` is one; nil without.
function L.DayName(by, dateFn)
  if type(by) == "string" then return by ~= "" and by or nil end
  if type(by) ~= "number" then return nil end
  dateFn = dateFn or date or os.date
  return dateFn("%a", by)
end

-- Days until `by` (a unix time), rounded; nil when `by` is a word or missing.
function L.DaysLeft(by, now)
  if type(by) ~= "number" or type(now) ~= "number" then return nil end
  return math.floor((by - now) / L.DAY + 0.5)
end

-- The row's plan after the verb: a flip "→ sell ~45s · by Fri", a hold
-- "~14s by Thu". nil when the call carries no target.
function L.FlipText(call, fc)
  local target = tonumber(call.sellAt) or (fc and fc.target)
  if not target then return nil end
  local by = L.DayName(call.sellBy or call.by or (fc and fc.by))
  if call.act == "hold" then
    return "~" .. L.Money(target) .. (by and (" by " .. by) or "")
  end
  return "\226\134\146 sell ~" .. L.Money(target) .. (by and (" \194\183 by " .. by) or "")
end

-- "+1g 30s if it rises · conf 70%": the gain of the lot at the target.
function L.FlipNote(call, fc, qty)
  local target = tonumber(call.sellAt) or (fc and fc.target)
  local price = tonumber(call.price)
  if not (target and price) then return nil end
  qty = tonumber(qty or call.qty) or 1
  local gain = (target * L.AH_CUT - price) * qty
  local text = L.Gain(gain) .. " if it rises"
  local conf = fc and fc.conf
  if conf then text = text .. " \194\183 conf " .. math.floor(conf * 100 + 0.5) .. "%" end
  return text
end

-- A held lot against its forecast and the live price: "Sell now" (live at
-- the target), "Below floor · sell" (under the floor), "Late" (past by),
-- else "On track". Returns word, daysLeft.
function L.HoldStatus(fc, live, now)
  if not fc then return nil end
  local left = L.DaysLeft(fc.by, now)
  if type(live) == "number" and live >= fc.target then return "Sell now", left end
  if type(live) == "number" and fc.low and live < fc.low then return "Below floor \194\183 sell", left end
  if left ~= nil and left < 0 then return "Late", left end
  return "On track", left
end

-- A live price under the forecast target: a flip call made on the spot.
-- opts = { budget, verdict (L.ItemVerdict result), name }. nil unless the
-- forecast is confident (rules.flipMinConf: the analyser's minConf is only
-- the floor it forecasts from), the item passes and sells (fast / ok), the
-- target sits within flipMaxRise of the item's level (a wilder forecast is
-- noise), and the lot takes at most flipShare of the budget.
function L.LiveFlip(itemID, item, now, opts, rules)
  rules = rules or L.Rules
  opts = opts or {}
  local fc = L.Forecast(item)
  if not fc or type(now) ~= "number" or now <= 0 then return nil end
  if (fc.conf or 0) < (rules.flipMinConf or 0.6) then return nil end
  if opts.verdict == false or not L.ItemVerdict(item) then return nil end
  local speed = item.speed or item.sells
  if speed ~= "fast" and speed ~= "ok" then return nil end
  local level = tonumber(item.anchor or item.level or item.usual)
  if level and level > 0 and fc.target > level * (rules.flipMaxRise or 1.5) then return nil end
  if now > fc.target * (rules.buyBelow or 0.8) then return nil end
  local vc = L.VendorCost(item, opts.vcost)
  if vc and now >= vc then return nil end   -- a merchant sells it for less
  local stake = (type(opts.budget) == "number" and opts.budget > 0) and opts.budget * (rules.flipShare or 0.25) or nil
  if stake and now > stake then return nil end
  local qty = 1
  if stake then qty = math.max(1, math.min(rules.lotSize or 20, math.floor(stake / now))) end
  local gain = (fc.target * L.AH_CUT - now) * qty
  if gain < (rules.minGain or 0) then return nil end
  return {
    call = "live:buy:" .. tostring(itemID), key = "buy", act = "buy", id = itemID, name = opts.name,
    price = now, qty = qty, sellAt = fc.target, sellBy = fc.by, gain = gain, why = fc.why or "Forecast",
    minutes = L.ACT_MINUTES.buy, tier = 1, live = true, order = 0,
  }
end

-- The forecast in the tooltip: "Forecast ~14s by Thu · 37% · weak". Weak
-- under the flip confidence (never a buy on its own); the analyser's sample
-- (fc.n days) when it sends one.
function L.ForecastText(fc, rules)
  if type(fc) ~= "table" or type(fc.target) ~= "number" then return nil end
  rules = rules or L.Rules
  local by = L.DayName(fc.by)
  local text = "Forecast ~" .. L.Money(fc.target) .. (by and (" by " .. by) or "")
  if fc.conf then
    text = text .. " \194\183 " .. math.floor(fc.conf * 100 + 0.5) .. "%"
    if fc.conf < (rules.flipMinConf or 0.6) then text = text .. " \194\183 weak" end
  end
  local n = tonumber(fc.n)
  if n and n > 0 then text = text .. " \194\183 " .. n .. (n == 1 and " day" or " days") end
  return text
end

-- A hold whose target the live price reached: a sell call made on the spot.
function L.LiveSell(itemID, item, live, qty, opts)
  local fc = L.Forecast(item)
  if not fc or type(live) ~= "number" or live < fc.target then return nil end
  opts = opts or {}
  -- never above the most the analyser lets it ask
  local sellMax = tonumber(item and item.sellMax)
  if sellMax and sellMax > 0 and live > sellMax then live = sellMax end
  return {
    call = "live:sell:" .. tostring(itemID), key = "sell", act = "post", id = itemID, name = opts.name,
    price = live, qty = qty, gain = qty and (live * L.AH_CUT * qty) or nil, why = "Target hit",
    minutes = L.ACT_MINUTES.post, tier = 1, live = true, order = 0,
  }
end

-- The analyser's verdict on one item (TenMinuteGoblinData.items[id]):
-- speed "dead", band "crashing", poison, tiny, or no sells word = never a
-- deal. Returns false, reason when the item is out.
function L.ItemVerdict(item)
  if type(item) ~= "table" then return true end
  if item.speed == "dead" then return false, "dead" end
  if item.band == "crashing" then return false, "crashing" end
  if item.poison then return false, "poison" end
  if item.tiny then return false, "tiny" end
  if item.sells == nil then return false, "unproven" end
  return true
end

-- The Deals page's list: the analyser's rules over the live dips.
-- opts = { budget (copper, nil = none), showUnproven, showAll (lets a "?"
-- trust item through), item = fn(id) -> data item or nil, taken = { [id] =
-- true } (items already on the sheet as calls) }.
-- Per unit over the budget: out. The analyser's verdict: out. Its level /
-- anchor replaces the raw usual. Slow sellers only under Unproven or when
-- cheap against the budget (a quarter). Returns kept (ranked), hidden count.
-- The analyser's speed word as the sells level: "fast" | "slow" | nil (dead).
function L.SpeedLevel(item)
  if type(item) ~= "table" then return nil end
  if item.speed == "dead" then return nil end
  if item.speed == "fast" then return "fast" end
  if item.speed ~= nil then return "slow" end
  return item.sells
end

-- The least a merchant charges: the analyser's vcost (his captures and the
-- vendor database), his own newest capture; nil when no merchant sells it.
function L.VendorCost(item, captured)
  local a = type(item) == "table" and tonumber(item.vcost) or nil
  local b = tonumber(captured)
  if a and a <= 0 then a = nil end
  if b and b <= 0 then b = nil end
  if a and b then return math.min(a, b) end
  return a or b
end

function L.DealFilter(deals, opts, rules)
  opts = opts or {}
  rules = rules or L.Rules
  local kept, hidden = {}, 0
  for _, deal in ipairs(deals or {}) do
    local item = opts.item and opts.item(deal.id) or nil
    local ok = not (opts.taken and opts.taken[deal.id])
    -- the analyser's no-buy list: never, whatever the live dip says
    local nobuy = opts.nobuy and opts.nobuy(deal.id) or nil
    if ok and nobuy then ok = false; deal.nobuy = nobuy end
    -- the analyser's "?" trust: never a buy row (only under Show all)
    if ok and not opts.showAll and not L.TrustOK(item) then ok = false end
    if ok and item then
      ok = L.ItemVerdict(item)
      -- Fast / Slow is the analyser's word, never a live proxy
      deal.sells = L.SpeedLevel(item)
      -- "Usual" for buying = the realised sale price (anchor), else the level;
      -- never the raw listing price
      local level = tonumber(item.anchor or item.level)
      if ok and level and level > 0 then
        deal.usual, deal.rawUsual = level, deal.rawUsual or deal.usual
        deal.gain = level * L.AH_CUT - deal.now
        deal.off = 1 - deal.now / level
        deal.lot = deal.gain * (deal.units or 1)
        deal.score = deal.lot * L.SellWeight(deal.sells)
        if deal.gain < rules.minGain or deal.now > level * (1 - rules.discount) then ok = false end
      end
    elseif ok and opts.item then
      -- no verdict from the analyser: unproven, whatever Auctionator's proxy said
      deal.sells = nil
      deal.rawSells = deal.rawSells or deal.sells
    end
    if ok and type(opts.budget) == "number" and opts.budget > 0 and deal.now > opts.budget then ok = false end
    -- a merchant sells it for less: never an AH deal (Recipe: Mithril Head Trout, 24s vs Shankys 22s)
    local vc = L.VendorCost(item, opts.vcost and opts.vcost(deal.id) or nil)
    if ok and vc and type(deal.now) == "number" and deal.now >= vc then ok = false; deal.merchant = vc end
    if ok and deal.sells == nil and not opts.showUnproven then ok = false end
    if ok and deal.sells == "slow" and not opts.showUnproven then
      ok = type(opts.budget) == "number" and opts.budget > 0 and deal.now <= opts.budget * 0.25
    end
    if ok then table.insert(kept, deal) else hidden = hidden + 1 end
  end
  table.sort(kept, function(a, b)
    if a.score ~= b.score then return a.score > b.score end
    return (a.name or "") < (b.name or "")
  end)
  return kept, hidden
end

-- (a) AH buyout below the vendor sell price.
function L.VendorFlip(now, sellPrice, rules)
  rules = rules or L.Rules
  if type(now) ~= "number" or type(sellPrice) ~= "number" or now <= 0 or sellPrice <= 0 then
    return nil
  end
  local gain = sellPrice - now
  if gain < rules.flipMinGain then
    return nil
  end
  return { now = now, vendor = sellPrice, gain = gain, score = gain }
end

function L.Deposit(sellPrice)
  if type(sellPrice) ~= "number" or sellPrice <= 0 then
    return 0
  end
  return math.floor(sellPrice * L.DEPOSIT_RATE)
end

-- Deposit rates by duration, measured on this house (41 exact posts):
-- 5% of the vendor price at 2 h, 20% at 8 h; 60% at 24 h assumed. The
-- analyser may send its own as rules.deposit = { [2] = 0.05, ... }.
L.DEPOSIT_RATES = { [2] = 0.05, [8] = 0.20, [24] = 0.60 }
function L.DepositRate(hours, rules)
  local h = tonumber(hours) or 24
  local table_ = rules and type(rules.deposit) == "table" and rules.deposit or L.DEPOSIT_RATES
  local rate = table_[h] or table_[tostring(h)]
  if rate then return rate end
  -- an unknown duration: scale the nearest known
  local nearest, nearestH
  for kh, r in pairs(table_) do
    local n = tonumber(kh)
    if n and (nearestH == nil or math.abs(n - h) < math.abs(nearestH - h)) then nearest, nearestH = r, n end
  end
  if nearest and nearestH and nearestH > 0 then return nearest * h / nearestH end
  return L.DEPOSIT_RATE * h / 12
end

-- Estimated deposit of a post over the units posted.
function L.PostDeposit(sellPrice, qty, hours, rules)
  if type(sellPrice) ~= "number" or sellPrice <= 0 then return 0 end
  return math.floor(sellPrice * L.DepositRate(hours, rules) * math.max(1, tonumber(qty) or 1))
end

-- (b) Merchant item worth buying to resell. item = { cost, usual, sells,
-- stock (nil = unlimited), sellPrice (vendor sell, for the deposit) }.
function L.MerchantFlip(item, rules)
  rules = rules or L.Rules
  if type(item) ~= "table" or type(item.cost) ~= "number" or type(item.usual) ~= "number" then
    return nil
  end
  if item.cost <= 0 or item.usual <= 0 or item.sells == nil then
    return nil
  end
  if item.stock ~= nil and item.stock <= 0 then
    return nil
  end
  -- the analyser's word: dead or no-buy items never; nor what he already
  -- holds unsold (bags and the house)
  if item.speed == "dead" or item.nobuy then return nil end
  if (tonumber(item.held) or 0) > 0 then return nil end
  local gain = item.usual * L.AH_CUT - item.cost - L.Deposit(item.sellPrice)
  if gain < rules.merchantMinGain then
    return nil
  end
  return { gain = gain, cost = item.cost, usual = item.usual, sells = item.sells, score = gain * L.SellWeight(item.sells) }
end

-- A whole merchant: items = list of merchant items with a name. Returns nil
-- or { gain = sum per unit, items = n, why = "Name" or "Name +2" }.
function L.VendorMark(items, rules)
  if type(items) ~= "table" then
    return nil
  end
  local hits = {}
  for _, item in ipairs(items) do
    local flip = L.MerchantFlip(item, rules)
    if flip then
      flip.name = item.name
      table.insert(hits, flip)
    end
  end
  if #hits == 0 then
    return nil
  end
  table.sort(hits, function(a, b) return a.gain > b.gain end)
  local total = 0
  for _, hit in ipairs(hits) do
    total = total + hit.gain
  end
  local why = hits[1].name or "Items"
  if #hits > 1 then
    why = why .. " +" .. (#hits - 1)
  end
  return { gain = total, items = #hits, why = why, hits = hits }
end

---------------------------------------------------------------------------
-- Craft (the old Smith Ledger): recipe profit, batches, skill-ups
---------------------------------------------------------------------------

-- Depth: a batch bought without a fresh live tier pays the usual price plus
-- 10% for each whole "listing" it eats (units over the median listed
-- quantity), at most +30%; a thin item (3 listed) costs a batch of 6 +20%.
-- With a fresh tier the listings are walked unit by unit; units past the
-- listing cost the dearest seen +30%.
L.DEPTH_STEP, L.DEPTH_MAX = 0.10, 0.30
function L.DepthMarkup(units, listed)
  if type(listed) ~= "number" or listed <= 0 or type(units) ~= "number" or units <= 0 then return 1 end
  return 1 + math.min(L.DEPTH_MAX, L.DEPTH_STEP * units / listed)
end

-- Buying `units` of a reagent: total copper, source ("live" | "usual").
-- p = { now, ah, tiers = a fresh live tier list | nil, listed = median listed qty | nil }
function L.BatchCost(units, p)
  if type(units) ~= "number" or units <= 0 then return 0, nil end
  local market = p.now or p.ah
  if type(p.tiers) == "table" and #p.tiers > 0 then
    local got, cost, last = 0, 0, nil
    for _, t in ipairs(p.tiers) do
      local avail = (t.qty or 1) - (t.own or 0) -- his own units are not for sale to him
      if avail > 0 and type(t.unit) == "number" then
        local take = math.min(avail, units - got)
        got, cost, last = got + take, cost + take * t.unit, t.unit
        if got >= units then break end
      end
    end
    if got < units then
      cost = cost + (units - got) * math.max(last or 0, market or 0) * (1 + L.DEPTH_MAX)
    end
    return cost, "live"
  end
  if not market then return nil, nil end
  return units * market * L.DepthMarkup(units, p.listed), "usual"
end

-- The analyser's craft signals on a product priced at the house: why it is
-- no Make (nocraft, a low under craftMinLow, a region sale rate under
-- craftMinRate, under craftMinSold a day), or nil. p: P.Price's table.
function L.CraftBlock(p, value, rules)
  rules = rules or L.Rules
  if type(p) ~= "table" then return nil end
  if p.nocraft then return "No craft" end
  local low = p.now or value
  if type(p.craftMinLow) == "number" and type(low) == "number" and low < p.craftMinLow then return "Low today" end
  if type(p.regionSale) == "number" and p.regionSale < (rules.craftMinRate or L.Rules.craftMinRate) then return "Slow seller" end
  if type(p.regionSold) == "number" and p.regionSold < (rules.craftMinSold or L.Rules.craftMinSold) then return "Slow seller" end
  return nil
end

-- Units of a product the house takes in about three days: sold a day x 3,
-- else fast 10 / slow 2; nothing for a dead, unproven or blocked product
-- (it is worth its vendor price then).
L.SELL_DAYS, L.BATCH_MAX = 3, 10
function L.Sellable(p, rules)
  if type(p) ~= "table" or p.speed == "dead" or L.CraftBlock(p, nil, rules) then return 0 end
  if type(p.perDay) == "number" and p.perDay > 0 then return math.max(1, math.floor(p.perDay * L.SELL_DAYS)) end
  if p.sells == "fast" then return 10 elseif p.sells == "slow" then return 2 end
  return 0
end

-- Crafts in a batch for sale: what the house takes, 1 to maxBatch (default 10).
function L.CraftBatch(made, sellable, maxBatch)
  made = math.max(1, tonumber(made) or 1)
  local cap = tonumber(maxBatch) or L.BATCH_MAX
  return math.max(1, math.min(cap, math.floor((tonumber(sellable) or 0) / made)))
end

-- One reagent slot: the cheapest of its alternatives (KorwinEconomy's
-- CheapestReagent idea, MIT, Copyright (c) 2026 handmade0octopus) for
-- `units` units: a vendor reagent at the vendor, units he holds at what they
-- would fetch (market x cut), the rest at the batch price.
local function SlotCost(ids, units, price, stock)
  local best
  for _, id in ipairs(ids) do
    local p = price(id) or {}
    local market = p.now or p.ah
    local vendor = p.vendor
    -- Auctionator's rule: a vendor price far above the AH is not the real cost.
    if market and (vendor == nil or vendor > 5 * market) then vendor = nil end
    local c
    if vendor then
      c = { id = id, cost = vendor * units, held = 0, buy = units, unit = vendor, source = "vendor", p = p }
    elseif market then
      local held = stock and math.min(units, math.max(0, tonumber(stock(id)) or 0)) or 0
      local bought, source = L.BatchCost(units - held, p)
      c = { id = id, cost = held * market * L.AH_CUT + (bought or 0), held = held, buy = units - held,
        unit = (units - held) > 0 and bought / (units - held) or market, source = source or "held", p = p }
    end
    if c and (best == nil or c.cost < best.cost) then best = c end
  end
  return best
end

-- recipe = { out = itemID, n = made per craft, r = { { id, q, alt = { other ids } }, ... } }
-- price(id) -> { ah = usual, now = live minimum, level = the analyser's usual,
--   anchor, vendor = cost, sells, speed, perDay, sellPrice, liveAt, tiers,
--   listed, nocraft, craftMinLow, regionSale, regionSold }
-- stock(id) -> units he holds (optional).
-- opts (optional): n = crafts in the batch (1; batch = true: what the house
--   takes in three days, L.CraftBatch), sellable = units the house
--   takes (the rest go at the vendor or DE; nil = all), de(itemID) -> one
--   disenchanted, net (nil unless an enchanter on the account can).
-- Cost = what he would pay now for the batch, per craft. The product is
-- worth the best of the house after the cut (its realised price: anchor,
-- else min(live, level), else usual), the vendor and DE. Returns { cost
-- (per craft), sells (gross per craft at the house), unit, net (per craft),
-- via = "ah" | "vendor" | "de", profit (per craft), signal = "Make" |
-- "Skill-up" | "Wait" | "Skip", reason, incomplete, liveAt, crafts, mats = { {
-- id, q, need, held, buy, unit, source, max (buy below) } }, picks }.
function L.RecipeProfit(recipe, price, rules, stock, opts)
  rules = rules or L.Rules
  opts = opts or {}
  local out = price(recipe.out) or {}
  local made = recipe.n or 1
  local n = math.max(1, math.floor(tonumber(opts.n) or 1))
  if opts.batch then n = L.CraftBatch(made, L.Sellable(out, rules), opts.maxBatch) end
  local total, incomplete = 0, false
  local liveAt, anyLive = nil, false
  local function touch(p)
    if p and p.now and p.liveAt then
      anyLive = true
      if liveAt == nil or p.liveAt < liveAt then liveAt = p.liveAt end
    end
  end
  local mats, picks = {}, {}
  for i, reagent in ipairs(recipe.r or {}) do
    local q = reagent.q or 1
    local ids = { reagent.id }
    for _, alt in ipairs(type(reagent.alt) == "table" and reagent.alt or {}) do table.insert(ids, alt) end
    local c = SlotCost(ids, q * n, price, stock)
    if c then
      if c.source ~= "vendor" then touch(c.p) end
      total = total + c.cost
      picks[i] = c.id
      table.insert(mats, { id = c.id, q = q, need = q * n, held = c.held, buy = c.buy, unit = c.unit, source = c.source, cost = c.cost / n })
    else
      incomplete = true
      picks[i] = reagent.id
      table.insert(mats, { id = reagent.id, q = q, need = q * n })
    end
  end
  local cost = total / n
  local result = { cost = cost, incomplete = incomplete, sellsLevel = out.sells, perDay = out.perDay, crafts = n, mats = mats, picks = picks }
  -- the product sells for what it really fetches: the analyser's realised
  -- sale price (anchor), else the lower of live and its level, else usual
  local value = out.anchor
  if not value then
    value = out.now
    if out.level and (value == nil or out.level < value) then value = out.level end
    value = value or out.ah
  end
  -- the vendor's price is the floor, DE beats both when it pays more (KorwinEconomy's vendor revenue)
  local vendor = type(out.sellPrice) == "number" and out.sellPrice > 0 and out.sellPrice or nil
  local de = opts.de and opts.de(recipe.out) or nil
  local ahNet = value and value * L.AH_CUT or nil
  local unitNet, via = ahNet, "ah"
  if vendor and (unitNet == nil or vendor >= unitNet) then unitNet, via = vendor, "vendor" end
  if de and (unitNet == nil or de > unitNet) then unitNet, via = de, "de" end
  if not unitNet then
    result.signal, result.reason = "Skip", "No price"
    return result
  end
  if via == "ah" then touch(out) end
  result.liveAt = anyLive and liveAt or nil
  result.unit = value
  result.via = via
  result.sells = value and value * made or nil
  local units = made * n
  local net = units * unitNet
  if via == "ah" and type(opts.sellable) == "number" and units > opts.sellable then
    -- what the house will not take this week goes at the vendor (or DE)
    net = math.max(0, opts.sellable) * unitNet + (units - math.max(0, opts.sellable)) * math.max(vendor or 0, de or 0)
  end
  result.net = net / n
  result.profit = result.net - cost
  -- buy below: the most a reagent may cost (each, the others at theirs)
  -- while the craft still makes (craftMinProfit and craftMargin); after
  -- KorwinEconomy's break-even per reagent, at our own bar
  if not incomplete then
    for _, m in ipairs(mats) do
      if m.source ~= "vendor" then
        local others = cost - (m.cost or 0)
        local byProfit = (result.net - others - rules.craftMinProfit) / m.q
        local byMargin = (result.net / (1 + rules.craftMargin) - others) / m.q
        m.max = math.max(0, math.floor(math.min(byProfit, byMargin)))
      end
    end
  end
  -- the evidence it sells: the vendor and DE always buy; the house needs a word
  local sells = (via == "ah") and out.sells or "fast"
  local block = via == "ah" and L.CraftBlock(out, value, rules) or nil
  local unitOK = result.profit >= rules.craftMinProfit
    or (result.profit >= (rules.craftMinUnitProfit or 50) and result.profit * n >= (rules.craftMinBatchProfit or 5000))
  local makes = unitOK and result.profit >= cost * rules.craftMargin
  -- a skill-up: the recipe still teaches (optimal / medium) and the craft
  -- costs him about nothing after selling the product
  local skillUp = recipe.skill == true and not incomplete and result.profit >= -(rules.skillCost or 200)
  if incomplete then
    result.signal, result.reason = "Wait", "Cost ?"
  elseif skillUp and not (makes and sells ~= nil and not block) then
    result.signal, result.reason = "Skill-up", "Skill-up"
  elseif result.profit <= 0 then
    result.signal, result.reason = "Skip", "Loss"
  elseif via == "ah" and (out.sells == nil or out.speed == "dead") then
    result.signal, result.reason = "Wait", out.speed == "dead" and "Dead" or "Unproven"
  elseif not makes and sells == "slow" then
    result.signal, result.reason = "Wait", "Slow seller"
  elseif not unitOK then
    result.signal, result.reason = "Wait", "Small gain"
  elseif result.profit < cost * rules.craftMargin then
    result.signal, result.reason = "Wait", "Thin margin"
  elseif block then
    result.signal, result.reason = "Wait", block       -- the analyser says no: never more eager than it
  else
    result.signal = "Make"
    result.reason = (via == "vendor" and "Vendor") or (via == "de" and "DE") or (sells == "slow" and "Slow seller") or nil
  end
  return result
end

-- Skill-ups ------------------------------------------------------------------

L.COLOURS = { [0] = "orange", [1] = "yellow", [2] = "green", [3] = "grey" }

-- A skill point's chance: from the recipe's yellow and grey levels when known
-- (Classic: 1 under yellow, (grey - skill) / (grey - yellow) up to grey, 0
-- from grey), else by its colour (diff 0..3: rules.skillChance).
function L.SkillChance(diff, rules, skill, yellow, grey)
  if type(skill) == "number" and type(yellow) == "number" and type(grey) == "number" and grey > yellow then
    if skill >= grey then return 0 end
    if skill < yellow then return 1 end
    return (grey - skill) / (grey - yellow)
  end
  local colour = L.COLOURS[diff]
  if not colour then return nil end
  local given = rules and rules.skillChance
  return (type(given) == "table" and tonumber(given[colour])) or L.Rules.skillChance[colour]
end

-- Crafts up to the recipe's next colour (orange -> yellow -> green from
-- (yellow + grey) / 2 -> grey) when its levels are known, the expected
-- crafts summed point by point; else 5. At most 40.
L.LEVEL_CRAFTS, L.LEVEL_MAX = 5, 40
function L.SkillCrafts(diff, skill, yellow, grey, chance, rules)
  if type(skill) ~= "number" then return L.LEVEL_CRAFTS end
  local target
  if type(yellow) == "number" and type(grey) == "number" and grey > yellow then
    local green = math.floor((yellow + grey) / 2)
    target = (skill < yellow and yellow) or (skill < green and green) or grey
    local crafts = 0
    for s = skill, target - 1 do
      local c = L.SkillChance(nil, rules, s, yellow, grey)
      if not c or c <= 0 then break end
      crafts = crafts + 1 / c
    end
    return math.max(1, math.min(L.LEVEL_MAX, math.ceil(crafts - 1e-9)))
  end
  if diff == 2 and type(grey) == "number" and grey > skill and chance and chance > 0 then
    return math.max(1, math.min(L.LEVEL_MAX, math.ceil((grey - skill) / chance - 1e-9)))
  end
  return L.LEVEL_CRAFTS
end

-- A recipe with a cooldown: seen on one at capture, or known by name.
L.COOLDOWN_NAMES = { "^Transmute", "^Mooncloth$" }
function L.CooldownRecipe(recipe)
  if type(recipe) ~= "table" then return false end
  if recipe.cd or recipe.cdr then return true end
  for _, pattern in ipairs(L.COOLDOWN_NAMES) do
    if type(recipe.name) == "string" and recipe.name:find(pattern) then return true end
  end
  return false
end

-- Seconds of cooldown left now (from the capture), or nil.
function L.CooldownLeft(recipe, now)
  if type(recipe) ~= "table" or type(recipe.cd) ~= "number" or type(recipe.t) ~= "number" then return nil end
  local left = recipe.cd - ((now or recipe.t) - recipe.t)
  return left > 0 and left or nil
end

-- "CD" or "CD 12h" for a cooldown recipe, nil otherwise.
function L.CooldownTag(recipe, now)
  if not L.CooldownRecipe(recipe) then return nil end
  local left = L.CooldownLeft(recipe, now)
  return left and ("CD " .. L.AgeText(left)) or "CD"
end

-- The cheapest next skill point of one profession: every recipe of his that
-- still teaches (never a cooldown one), N crafts to its next colour (else 5),
-- the batch at batch prices less what the products fetch (the house takes
-- `sellable` units, the rest go at the vendor), over the chance. Returns the
-- rows cheapest first: { key, recipe, name, n, chance, diff, perPoint
-- (copper, < 0 = it pays), profit (whole batch), pays, result }.
-- book: { [key] = recipe }; opts: { now, de, sellable(price) }.
function L.LevelUp(book, skill, price, rules, stock, opts)
  rules = rules or L.Rules
  opts = opts or {}
  local rows = {}
  for key, recipe in pairs(book or {}) do
    if type(recipe) == "table" and recipe.out and not L.CooldownRecipe(recipe) then
      local chance = L.SkillChance(recipe.diff, rules, skill, recipe.yellow, recipe.grey)
      if chance and chance > 0 then
        local n = L.SkillCrafts(recipe.diff, skill, recipe.yellow, recipe.grey, chance, rules)
        local out = price(recipe.out) or {}
        local r = L.RecipeProfit(recipe, price, rules, stock, { n = n, de = opts.de, sellable = L.Sellable(out, rules) })
        -- a product with no price at all still levels: it is worth nothing
        local profit = r.profit or ((not r.incomplete and r.reason == "No price") and -r.cost or nil)
        if not r.incomplete and profit then
          table.insert(rows, { key = key, recipe = recipe, name = recipe.name, n = n, chance = chance, diff = recipe.diff,
            perPoint = -profit / chance, profit = profit * n, pays = profit >= 0, result = r })
        end
      end
    end
  end
  table.sort(rows, function(a, b)
    if a.perPoint ~= b.perPoint then return a.perPoint < b.perPoint end
    if a.chance ~= b.chance then return a.chance > b.chance end
    return (a.name or "") < (b.name or "")
  end)
  return rows
end

-- Mastercraft's tracker counts the bags itself: a batch wants each reagent
-- (the slot's chosen one) less what the rest of the account holds (bank,
-- mail, other characters). Returns { { id, want, per } } of what is left to
-- get; an empty list when the account holds it all.
function L.TrackWants(reagents, crafts, picks, elsewhere)
  local list = {}
  crafts = math.max(1, math.floor(tonumber(crafts) or 1))
  for i, m in ipairs(reagents or {}) do
    local id = (picks and picks[i]) or m.id
    if id and (m.q or 0) > 0 then
      local want = m.q * crafts - math.max(0, tonumber(elsewhere and elsewhere(id)) or 0)
      if want > 0 then table.insert(list, { id = id, want = want, per = m.q }) end
    end
  end
  return list
end

-- The reagent bought at the house whose price matters most (the biggest
-- share of the cost), for "buy below 9s": the mat, or nil.
function L.BuyBelowMat(result)
  local best
  for _, m in ipairs(result and result.mats or {}) do
    if m.max and m.source ~= "vendor" and (best == nil or (m.cost or 0) > (best.cost or 0)) then best = m end
  end
  return best
end

-- The profession window's line: "Make · +45s · buy below 9s" (few words).
function L.CraftLine(result, cdTag)
  if type(result) ~= "table" or not result.signal then return nil end
  local parts = { result.signal }
  if result.reason and result.reason ~= result.signal then table.insert(parts, result.reason) end
  if result.profit and not result.incomplete then table.insert(parts, L.RoundGain(result.profit)) end
  local mat = L.BuyBelowMat(result)
  if mat then table.insert(parts, mat.max > 0 and ("buy below " .. L.RoundMoney(mat.max)) or "buy: never") end
  if cdTag then table.insert(parts, cdTag) end
  return table.concat(parts, " \194\183 ")
end

-- The rows worth an action: Make and Skill-up. Returns kept, hidden count.
function L.LedgerAction(rows)
  local kept, hidden = {}, 0
  for _, r in ipairs(rows or {}) do
    if r.signal == "Make" or r.signal == "Skill-up" then table.insert(kept, r) else hidden = hidden + 1 end
  end
  return kept, hidden
end

-- Bag rows worth an action: Post / Vendor with a known seller (Post only
-- when the item sells), Hold only when the forecast says it rises or a flip
-- holds it. Returns kept, hidden count.
function L.BagAction(rows)
  local kept, hidden = {}, 0
  for _, r in ipairs(rows or {}) do
    local keep = false
    if r.word == "Vendor" then keep = (r.value or 0) > 0
    elseif r.word == "Post" then keep = r.sells ~= nil
    elseif r.word == "Hold" then keep = r.held == true or r.call ~= nil or r.fc ~= nil
    end
    if keep then table.insert(kept, r) else hidden = hidden + 1 end
  end
  return kept, hidden
end

local SIGNAL_ORDER = { Make = 1, ["Skill-up"] = 2, Wait = 3, Skip = 4 }

-- rows: { signal, profit, name, diff, cost }. Make first by profit; then
-- Skill-up by colour (orange 0 before yellow 1), the cheapest craft first.
function L.RankRecipes(rows)
  table.sort(rows, function(a, b)
    local sa, sb = SIGNAL_ORDER[a.signal] or 9, SIGNAL_ORDER[b.signal] or 9
    if sa ~= sb then return sa < sb end
    if a.signal == "Skill-up" then
      local da, dbb = tonumber(a.diff) or 9, tonumber(b.diff) or 9
      if da ~= dbb then return da < dbb end
      if (a.cost or 0) ~= (b.cost or 0) then return (a.cost or 0) < (b.cost or 0) end
    end
    if (a.profit or -math.huge) ~= (b.profit or -math.huge) then
      return (a.profit or -math.huge) > (b.profit or -math.huge)
    end
    return (a.name or "") < (b.name or "")
  end)
  return rows
end

---------------------------------------------------------------------------
-- Live tiers: the cheapest listings of one item, read at the house
---------------------------------------------------------------------------

-- results: list of { unit, qty, own } in any order -> tiers sorted by unit,
-- with a running total (cum). own: how many of the units are the player's.
function L.Tiers(results)
  local tiers = {}
  for _, r in ipairs(results or {}) do
    if type(r.unit) == "number" and r.unit > 0 and (r.qty or 1) > 0 then
      local qty = r.qty or 1
      local own = math.max(0, math.min(qty, tonumber(r.own) or 0))
      -- an item auction keeps its id and whole buyout (PlaceBid buys it whole)
      table.insert(tiers, { unit = r.unit, qty = qty, own = own > 0 and own or nil, auction = r.auction, buyout = r.buyout })
    end
  end
  table.sort(tiers, function(a, b) return a.unit < b.unit end)
  local cum = 0
  for _, t in ipairs(tiers) do
    cum = cum + t.qty
    t.cum = cum
  end
  return tiers
end

-- Buying `want` units at or under `maxUnit` by walking the tiers: units
-- (capped at what is listed), total cost, average unit. Nothing under the
-- max: 0 units.
function L.TierBuy(tiers, want, maxUnit)
  local units, cost = 0, 0
  for _, t in ipairs(tiers or {}) do
    if units >= want then break end
    if maxUnit and t.unit > maxUnit then break end
    local take = math.min(t.qty, want - units)
    units, cost = units + take, cost + take * t.unit
  end
  return units, cost, units > 0 and math.floor(cost / units) or nil
end

-- A bait-proof live basis: the mean of the five cheapest units, any unit
-- under half their median dropped (a single 1c listing is not the price).
function L.TierBasis(tiers)
  local units = {}
  for _, t in ipairs(tiers or {}) do
    for _ = 1, math.min(t.qty, 5 - #units) do table.insert(units, t.unit) end
    if #units >= 5 then break end
  end
  if #units == 0 then return nil end
  local median = L.Median(units)
  local sum, n = 0, 0
  for _, u in ipairs(units) do
    if u >= median / 2 then sum, n = sum + u, n + 1 end
  end
  return n > 0 and math.floor(sum / n) or nil
end

-- What he still needs after what he can reach (bags, bank, mail, alts).
function L.Need(qty, reachable)
  return math.max(0, (tonumber(qty) or 0) - (tonumber(reachable) or 0))
end

---------------------------------------------------------------------------
---------------------------------------------------------------------------
-- Never sell: his tools, poles, the hearthstone, quest and bound items,
-- and anything he marked Keep
---------------------------------------------------------------------------
L.NEVER_SELL = {
  [5956] = "tool",  -- Blacksmith Hammer
  [2901] = "tool",  -- Mining Pick
  [7005] = "tool",  -- Skinning Knife
  [6219] = "tool",  -- Arclight Spanner
  [10498] = "tool", -- Gyromatic Micro-Adjustor
  [9149] = "tool",  -- Philosopher's Stone
  [4471] = "tool",  -- Flint and Tinder
  [4470] = "tool",  -- Simple Wood
  [6948] = "hearth", -- Hearthstone
}
L.CLASS_WEAPON, L.SUBCLASS_FISHING_POLE, L.CLASS_QUEST = 2, 20, 12

-- Why an item is never sold, or nil. info = { classID, subClassID, bindType,
-- quality } from the client; keep = TenMinuteGoblinDB.keep.
function L.KeepReason(itemID, info, keep)
  if type(keep) == "table" and itemID ~= nil and keep[itemID] then return "kept" end
  local fixed = L.NEVER_SELL[itemID]
  if fixed then return fixed end
  if type(info) == "table" then
    if info.classID == L.CLASS_WEAPON and info.subClassID == L.SUBCLASS_FISHING_POLE then return "pole" end
    if info.classID == L.CLASS_QUEST then return "quest" end
    if info.bindType == 1 or info.bindType == 4 then return "bound" end
  end
  return nil
end

---------------------------------------------------------------------------
-- Never sell: his tools, poles, the hearthstone, quest and bound items,
-- and anything he marked Keep
---------------------------------------------------------------------------
L.NEVER_SELL = {
  [5956] = "tool",  -- Blacksmith Hammer
  [2901] = "tool",  -- Mining Pick
  [7005] = "tool",  -- Skinning Knife
  [6219] = "tool",  -- Arclight Spanner
  [10498] = "tool", -- Gyromatic Micro-Adjustor
  [9149] = "tool",  -- Philosopher's Stone
  [4471] = "tool",  -- Flint and Tinder
  [4470] = "tool",  -- Simple Wood
  [6948] = "hearth", -- Hearthstone
}
L.CLASS_WEAPON, L.SUBCLASS_FISHING_POLE, L.CLASS_QUEST = 2, 20, 12

-- Why an item is never sold, or nil. info = { classID, subClassID, bindType,
-- quality } from the client; keep = TenMinuteGoblinDB.keep.
function L.KeepReason(itemID, info, keep)
  if type(keep) == "table" and itemID ~= nil and keep[itemID] then return "kept" end
  local fixed = L.NEVER_SELL[itemID]
  if fixed then return fixed end
  if type(info) == "table" then
    if info.classID == L.CLASS_WEAPON and info.subClassID == L.SUBCLASS_FISHING_POLE then return "pole" end
    if info.classID == L.CLASS_QUEST then return "quest" end
    if info.bindType == 1 or info.bindType == 4 then return "bound" end
  end
  return nil
end

-- Sell helper
---------------------------------------------------------------------------

-- now: today's minimum (nil when nothing is listed), usual: median,
-- vendorSell: the vendor's buy price, sells: level, bound: soulbound.
-- Returns "Post" | "Hold" | "Vendor" | nil (no data).
function L.SellWord(now, usual, vendorSell, sells, bound, rules)
  rules = rules or L.Rules
  vendorSell = type(vendorSell) == "number" and vendorSell or 0
  if bound then
    return vendorSell > 0 and "Vendor" or nil
  end
  local ahNet = ((type(now) == "number" and now > 0) and now or usual or 0) * L.AH_CUT
  if vendorSell > 0 and vendorSell >= ahNet then
    return "Vendor"
  end
  if type(usual) ~= "number" or usual <= 0 then
    return nil
  end
  if type(now) ~= "number" or now <= 0 then
    return "Post" -- nothing listed: no competition
  end
  if now >= usual * rules.postAbove then
    return "Post"
  end
  if now < usual * rules.holdBelow then
    return "Hold"
  end
  return (sells == "fast") and "Post" or "Hold"
end

---------------------------------------------------------------------------
-- The hourly data addon (TenMinuteGoblinData), optional
---------------------------------------------------------------------------

-- Returns nil when absent or malformed, else { age, fresh, items, advice,
-- vendors, source, updated }.
function L.ReadData(data, now)
  if type(data) ~= "table" or data.version ~= 1 or type(data.updated) ~= "number" then
    return nil
  end
  if type(data.items) ~= "table" then
    return nil
  end
  local age = math.max(0, (now or data.updated) - data.updated)
  return {
    age = age,
    fresh = age < L.FRESH,
    items = data.items,
    advice = type(data.advice) == "table" and data.advice or {},
    vendors = type(data.vendors) == "table" and data.vendors or {},
    source = data.source,
    updated = data.updated,
  }
end

L.ADVICE_KEYS = { "sell", "hold", "buy", "vendor", "craft", "farm", "learn" }
L.ADVICE_LABELS = { sell = "Sell", hold = "Hold", buy = "Buy", vendor = "Vendor", craft = "Craft", farm = "Farm", learn = "Learn" }
-- The verb a list implies when a row has no act of its own.
L.ADVICE_ACTS = { sell = "post", hold = "hold", buy = "buy", vendor = "vendor", craft = "craft", farm = "farm", learn = "learn" }
L.ACT_WORDS = { buy = "Buy", post = "Post", hold = "Hold", craft = "Craft", visit = "Visit", farm = "Farm", vendor = "Vendor",
  learn = "Get", mail = "Send", test = "Try" }

-- Minutes a call takes, by act: the analyser's figures (`mins` is normally
-- on the row anyway).
L.ACT_MINUTES = { buy = 0.3, post = 0.2, hold = 0, craft = 1, visit = 3, farm = 10, vendor = 1, learn = 2, mail = 1 }

-- Goblin mode: 1 Adventure (a few calls on the way), 2 Detours, 3 Goblin
-- (everything). Calls carry tier 1..3 (missing = 1); a mode shows calls
-- with tier <= mode, and Adventure keeps the sheet short.
L.MODES = { "Adventure", "Detours", "Goblin" }
L.MODE_CAP = { 4, 8, nil }
function L.Mode(value)
  value = tonumber(value)
  if value == 2 or value == 3 then return value end
  return 1
end
function L.InMode(tier, mode)
  tier = tonumber(tier) or 1
  return tier <= L.Mode(mode)
end

-- The analyser's calls, one list: { id, call, act, qty, price, until, gain,
-- why, key (advice list), state, done }. Expired calls are dropped, passed
-- calls too, calls put off (state "later") since sessionStart, and calls
-- above the goblin mode (nil mode: all). keep(row, act) -> false drops a
-- call before the cap (the game side: a post or hold of an item the account
-- does not hold). Ordered by gain, then list order; done calls last.
-- Adventure and Detours cap the open calls.
function L.Calls(advice, now, outcomes, sessionStart, mode, keep)
  local calls = {}
  if type(advice) ~= "table" then
    return calls
  end
  outcomes = outcomes or {}
  for _, key in ipairs(L.ADVICE_KEYS) do
    local list = advice[key]
    if type(list) == "table" then
      for index, row in ipairs(list) do
        if type(row) == "table" and (row["until"] == nil or now == nil or row["until"] > now) then
          -- a niche probe: a normal act with test = true ("test" as an act is an alias)
          local act = row.act or L.ADVICE_ACTS[key]
          local test = row.test == true or act == "test"
          if act == "test" then act = (key == "sell") and "post" or "post" end
          local id = row.call or (key .. ":" .. tostring(row.id or row.recipe or index))
          local outcome = type(outcomes[id]) == "table" and outcomes[id] or nil
          local state = outcome and (outcome.state or (outcome.done and "done")) or nil
          -- a visit is a detour: never Adventure's, whatever the data says
          local tier = tonumber(row.tier) or 1
          if act == "visit" and tier < 2 then tier = 2 end
          local hidden = state == "pass"
            or (state == "later" and sessionStart ~= nil and (outcome.t or 0) >= sessionStart)
            or (mode ~= nil and not L.InMode(tier, mode))
            or (keep ~= nil and state ~= "done" and keep(row, act) == false)
          if not hidden then
          table.insert(calls, {
            id = row.id,
            recipe = row.recipe,
            call = id,
            key = key,
            act = act,
            test = test or nil,
            qty = row.qty,
            price = row.price,
            ["until"] = row["until"],
            gain = row.gain,
            why = row.why,
            note = row.note,
            risk = row.risk,
            name = row.name,
            from = row.from,
            sellAt = tonumber(row.sellAt),
            floor = tonumber(row.floor),
            sellBy = row.sellBy,
            by = row.by,
            npc = row.npc or (type(row.where) == "table" and row.where.npc) or nil,
            who = row.who,
            where = row.where,
            hold = row.hold,
            quiet = row.quiet == true or nil,
            tier = tier,
            items = type(row.items) == "table" and row.items or nil,
            minutes = tonumber(row.mins or row.minutes) or L.ACT_MINUTES[act] or 1,
            state = state,
            done = state == "done" and (outcome.done or outcome.t) or nil,
            order = index,
          })
          end
        end
      end
    end
  end
  -- Open calls first; holds after the actionable ones; farming (gain per
  -- hour) after the market calls.
  table.sort(calls, function(a, b)
    if (a.done ~= nil) ~= (b.done ~= nil) then return a.done == nil end
    if (a.act == "hold") ~= (b.act == "hold") then return a.act ~= "hold" end
    if (a.key == "farm") ~= (b.key == "farm") then return a.key ~= "farm" end
    local ga, gb = a.gain or 0, b.gain or 0
    if ga ~= gb then return ga > gb end
    if a.key ~= b.key then return a.key < b.key end
    return a.order < b.order
  end)
  -- The cap counts actionable calls; holds ride along (shown as one line), and
  -- so do quiet calls (kinds he ignores: Today folds them into one line).
  local cap = mode ~= nil and L.MODE_CAP[L.Mode(mode)] or nil
  if cap then
    local kept, open = {}, 0
    for _, call in ipairs(calls) do
      if call.done ~= nil or call.act == "hold" or call.quiet then
        table.insert(kept, call)
      elseif open < cap then
        open = open + 1
        table.insert(kept, call)
      end
    end
    calls = kept
  end
  return calls
end

-- Open holds apart from the rest: actionable, holds.
function L.SplitHolds(calls)
  local act, holds = {}, {}
  for _, call in ipairs(calls or {}) do
    if call.act == "hold" and call.done == nil then table.insert(holds, call) else table.insert(act, call) end
  end
  return act, holds
end

-- "Try" on a niche probe.
function L.CallTag(call)
  return call and call.test and "Try" or nil
end

-- The analyser's plan line for Goblin mode: "Plan · ~1g 20s/h" or nil.
function L.PlanText(advice, mode)
  local plan = L.Plan(advice, mode)
  if type(plan) ~= "table" then return nil end
  local gph = tonumber(plan.gph or plan.perHour or plan["g/h"])
  if not gph or gph <= 0 then return nil end
  return "Plan \194\183 ~" .. L.Money(gph) .. "/h"
end

-- Calls for this character first; calls for another (`who`) apart.
function L.SplitCalls(calls, me)
  local mine, others = {}, {}
  for _, call in ipairs(calls or {}) do
    if call.who == nil or me == nil or call.who == me then
      table.insert(mine, call)
    else
      table.insert(others, call)
    end
  end
  return mine, others
end

-- "Buy 20", "Post 12", "Craft 5", "Visit": the verb and the count, for a row
-- whose price has its own column.
function L.CallVerb(call)
  local word = L.ACT_WORDS[call.act] or L.ACT_WORDS[L.ADVICE_ACTS[call.key] or "buy"] or "Do"
  if type(call.qty) == "number" and call.qty > 0 then
    return word .. " " .. call.qty
  end
  return word
end

-- "Buy 20 · ≤ 9s", "Post 12 · 4s 50c", "Craft 5", "Visit", "Hold", "Get",
-- "Try 2 · post 45s" (a niche probe)
function L.CallText(call)
  local text = L.CallVerb(call)
  if type(call.price) == "number" and call.price > 0 then
    local sep = (call.act == "buy") and " \194\183 \226\137\164 " or (call.act == "test") and " \194\183 post " or " \194\183 "
    text = text .. sep .. L.Money(call.price)
  end
  return text
end

-- One sentence per call, in his words, the price in it:
--   "Buy 5 Basilisk Brain under 19s · sell ~45s Fri"
--   "Post 40 Mithril Head Trout at 53c"   "Hold Mithril Bar · ~14s Thu"
--   "Sell 55 Catfish to a vendor"          "Visit Kelsey Yance"
--   "Craft 5 Solid Grinding Stone"         "Farm Mithril Ore"
--   "Get Plans: Golden Scale Coif for 3g 50s"
-- A live sell: "Sell now: Post 5 Basilisk Brain at 46s".
function L.Sentence(call, name, fc)
  local act = call.act or L.ADVICE_ACTS[call.key] or "buy"
  name = name or call.name or (call.id and ("#" .. call.id)) or ""
  local qty = (type(call.qty) == "number" and call.qty > 0) and (call.qty .. " ") or ""
  local price = type(call.price) == "number" and call.price > 0 and L.RoundMoney(call.price) or nil
  local text
  if act == "buy" then
    local target = tonumber(call.sellAt) or (fc and fc.target)
    if target then
      -- a flip, the whole trade on one line: "Buy 10 Iron Bar ≤ 9s → sell ~14s by Fri · +40s"
      local by = L.DayName(call.sellBy or (fc and fc.by))
      text = "Buy " .. qty .. name .. (price and (" \226\137\164 " .. price) or "")
        .. " \226\134\146 sell ~" .. L.RoundMoney(target) .. (by and (" by " .. by) or "")
      if type(call.gain) == "number" and call.gain > 0 then text = text .. " \194\183 " .. L.RoundGain(call.gain) end
    else
      text = "Buy " .. qty .. name .. (price and (" under " .. price) or "")
    end
  elseif act == "post" then
    text = "Post " .. qty .. name .. (price and (" at " .. price) or "")
    if call.live then text = "Sell now: " .. text end
  elseif act == "hold" then
    text = "Hold " .. name
    local target = tonumber(call.sellAt) or (fc and fc.target)
    if target then
      local by = L.DayName(call.by or call.sellBy or (fc and fc.by))
      text = text .. " \194\183 sell ~" .. L.RoundMoney(target) .. (by and (" by " .. by) or "")
    end
  elseif act == "vendor" then
    text = "Sell " .. qty .. name .. " to a vendor"
  elseif act == "visit" then
    -- what to buy there, never the vendor alone: one item with its price, or
    -- "Buy 3 items at Hagrus" (the tooltip lists them)
    local who = type(call.where) == "table" and call.where.name or nil
    local items = type(call.items) == "table" and call.items or nil
    -- items still to buy (bought ones drop out); the merchant's stock caps it
    local open = {}
    for _, it in ipairs(items or {}) do
      if (it.remaining or it.qty or 1) > 0 then table.insert(open, it) end
    end
    if items and #open > 1 then
      text = "Buy " .. #open .. " items" .. (who and (" at " .. who) or "")
    else
      local one = open[1] or (items and items[1]) or nil
      local what = (one and (one.name or (one.id and ("#" .. one.id)))) or ((name ~= "" and not name:match("^#")) and name) or nil
      local n = (one and (one.remaining or one.qty)) or call.remaining or call.qty
      local p = (one and one.price) or call.price
      if what then
        text = "Buy " .. ((type(n) == "number" and n > 0) and (n .. " ") or "") .. what .. (p and (" \194\183 " .. L.RoundMoney(p)) or "")
        local capped = (one and one.capped) or call.capped
        if capped and type(n) == "number" then text = text .. " \194\183 only " .. n .. " left" end
      else
        text = "Buy at " .. (who or "the vendor")
      end
    end
  elseif act == "craft" then
    text = "Craft " .. qty .. name
  elseif act == "farm" then
    -- a route has no item: its words are the why, its gain per hour
    local route = (call.id == nil or call.id == 0 or name == "" or name:match("^#")) and call.why or name
    text = "Farm " .. (route or name)
    if type(call.gain) == "number" and call.gain > 0 then text = text .. " \194\183 ~" .. L.RoundMoney(call.gain) .. "/h" end
  elseif act == "learn" then
    text = "Get " .. name .. (price and (" for " .. price) or "")
  elseif act == "mail" then
    text = "Send " .. qty .. name .. (call.who and (" to " .. call.who) or "")
  else
    text = (L.ACT_WORDS[act] or "Do") .. " " .. qty .. name
  end
  if call.test then text = text .. " \194\183 try" end
  return text
end

-- The icon of a farm route by its words: a pole for fishing, a pick otherwise.
function L.FarmIcon(call)
  local words = ((call and call.why) or ""):lower() .. " " .. ((call and call.name) or ""):lower()
  if words:find("fish", 1, true) or words:find("pool", 1, true) or words:find("coast", 1, true) then
    return "Interface\\Icons\\INV_Fishingpole_02"
  end
  return "Interface\\Icons\\INV_Pick_02"
end

-- The analyser's craft calls pass the Craft page's live check: the recipe row
-- for the product (ledgerRows from the live recipe profit) must say Make or
-- Skill-up, and the analyser's own signal must not be Wait or Skip; the
-- call's gain becomes the live profit over its quantity.
-- Returns kept, hidden count. Calls that are not crafts pass untouched.
function L.CraftCheck(calls, ledgerRows)
  local byOut, byKey = {}, {}
  for _, r in ipairs(ledgerRows or {}) do
    if r.out then byOut[r.out] = byOut[r.out] or r end
    if r.key then byKey[r.key] = r end
  end
  local kept, hidden = {}, 0
  for _, call in ipairs(calls or {}) do
    if call.act == "craft" and call.done == nil then
      local row = (call.recipe and byKey[tostring(call.recipe)]) or (call.id and byOut[call.id])
      -- the analyser's own Wait / Skip stands (0.14.0): the live check only ever takes away
      local analyserNo = call.signal == "Wait" or call.signal == "Skip"
      if row and not analyserNo and (row.signal == "Make" or row.signal == "Skill-up") then
        call.gain = (row.profit or 0) * ((type(call.qty) == "number" and call.qty > 0) and call.qty or 1)
        call.verdict = row.signal
        call.craft = row   -- the row's press tracks its mats (0.15.0)
        table.insert(kept, call)
      else
        hidden = hidden + 1
      end
    else
      table.insert(kept, call)
    end
  end
  return kept, hidden
end

-- A post price just under a live lowest: 1c under.
function L.UnderPrice(live)
  if type(live) ~= "number" or live <= 1 then return nil end
  return live - 1
end

-- The live auction house re-derives a call when its minimum is newer than
-- the analyser's data (live = { now, source = "live" }):
--   post: price just under the live lowest, never under the floor; the live
--     lowest above the analyser's price lifts it; under the floor the row
--     becomes a hold ("low today") when he holds the item, else it hides
--   buy / flip: valid only while live <= the max price; qty capped by the
--     units available under it when known
--   vendor: hidden when the house now pays more than the vendor
--   post, after rules.maxExpiries expiries of the item (opts.expiries): never
--     above the live low (1c under, the analyser's higher ask dropped); the
--     vendor takes it when he pays about as much as the house would net
-- opts = { floor, held, sellPrice, available, expiries, rules }. Returns the
-- call (its price, gain, live, liveAt set) or nil, reason.
function L.Reprice(call, live, opts)
  if type(call) ~= "table" or call.done ~= nil then return call end
  if type(live) ~= "table" or live.source ~= "live" or type(live.now) ~= "number" or live.now <= 0 then return call end
  opts = opts or {}
  local rules = opts.rules or L.Rules
  local act = call.act or L.ADVICE_ACTS[call.key] or "buy"
  local qty = (type(call.qty) == "number" and call.qty > 0) and call.qty or 1
  if act == "post" then
    local under = L.UnderPrice(live.now)
    local floor = tonumber(call.floor) or tonumber(opts.floor)
    local expiries = tonumber(opts.expiries) or 0
    local tired = expiries >= (rules.maxExpiries or 2)
    if tired then
      call.expiries = expiries
      -- RULES: repeated expiries mean reprice, vendor or stop
      local vendor = tonumber(opts.sellPrice) or 0
      if vendor > 0 and under then
        local net = under * L.AH_CUT - L.PostDeposit(vendor, 1, opts.hours or 8, rules)
        if vendor >= net * 0.9 then
          call.act, call.price, call.why = "vendor", vendor, "Expired twice"
          call.gain = vendor * qty
          call.live, call.liveAt = true, live.at
          return call
        end
      end
    end
    if floor and live.now < floor then
      if (opts.held or 0) > 0 then
        call.act, call.why, call.price = "hold", "Low today", nil
        call.gain = nil
        call.live, call.liveAt = true, live.at
        return call
      end
      return nil, "low today"
    end
    local price = under or call.price
    if floor and price < floor then price = floor end
    if tired then
      -- the live low is the most it may ask; the floor is at most the live low here
      if under then price = math.min(price, under) end
      if floor and price < floor then price = floor end
      call.why = "Expired twice"
    elseif call.price and price < call.price and not (floor and live.now <= call.price) then
      -- the analyser asked more and the market still bears it: keep the higher
      if live.now > call.price then price = math.max(price, call.price) end
    end
    -- never above the most the analyser lets it ask (a spike or a bait low)
    local sellMax = tonumber(opts.sellMax)
    if sellMax and sellMax > 0 and price > sellMax then price = sellMax end
    if price ~= call.price then
      call.analyserPrice = call.analyserPrice or call.price
      call.price = price
    end
    call.gain = math.floor(price * qty * L.AH_CUT - L.PostDeposit(opts.sellPrice, qty, opts.hours or 8, rules))
    call.live, call.liveAt = true, live.at
    return call
  elseif act == "buy" then
    local max = tonumber(call.price)
    if max and live.now > max then return nil, "price moved" end
    if type(opts.available) == "number" and opts.available > 0 and opts.available < qty then call.qty = opts.available end
    call.live, call.liveAt = true, live.at
    return call
  elseif act == "vendor" then
    local vendor = tonumber(opts.sellPrice) or 0
    if vendor > 0 and live.now * L.AH_CUT > vendor then return nil, "the house pays more" end
    call.live, call.liveAt = true, live.at
    return call
  end
  return call
end

-- Every call through the live house. liveFn(id) -> now, source, at;
-- optsFn(call) -> opts for L.Reprice. Returns kept, hidden count.
function L.RepriceAll(calls, liveFn, optsFn)
  local kept, hidden = {}, 0
  for _, call in ipairs(calls or {}) do
    local out = call
    if call.id and call.done == nil then
      local now, source, at = liveFn(call.id)
      local reason
      out, reason = L.Reprice(call, { now = now, source = source, at = at }, optsFn and optsFn(call) or nil)
      if out == nil then hidden = hidden + 1 end
    end
    if out then table.insert(kept, out) end
  end
  return kept, hidden
end

-- Where to buy: "Kelsey Yance · Undercity 47, 61 · limited" and the map
-- point { map, x, y } (x, y in 0..100). A place he visited himself
-- (merchants[npc].map/x/y) wins over the analyser's database.
function L.Where(call, merchant, zoneName)
  if type(call) == "table" and type(call.where) == "string" and call.where ~= "" and call.where ~= "AH" then
    return call.where, nil
  end
  local w = type(call) == "table" and type(call.where) == "table" and call.where or nil
  local map, x, y, name, zone, limited
  if type(merchant) == "table" and merchant.map and merchant.x and merchant.y then
    map, x, y = merchant.map, merchant.x * 100, merchant.y * 100
    name, zone = merchant.name, zoneName and zoneName(merchant.map) or nil
  end
  if w then
    name = name or w.name
    zone = zone or w.zone
    limited = w.limited
    if not map and w.mapId and w.x and w.y then
      map, x, y = w.mapId, w.x, w.y
      if x <= 1 and y <= 1 then x, y = x * 100, y * 100 end
    end
  end
  if not (name or zone or map) then return nil end
  local text = name or ""
  if zone then text = text .. (text ~= "" and " \194\183 " or "") .. zone end
  if x and y then text = text .. string.format(" %.0f, %.0f", x, y) end
  if limited then text = text .. " \194\183 limited" end
  local point = map and x and y and { map = map, x = x, y = y } or nil
  return text, point
end

-- The risk word as a colour dot: green / amber / red.
L.RISK_COLORS = { low = { 0.45, 0.9, 0.5 }, mid = { 0.94, 0.75, 0.38 }, high = { 1, 0.45, 0.4 } }
function L.RiskColor(risk)
  return L.RISK_COLORS[risk]
end

-- The order to work the house in: what he holds first (posts and live
-- sells: stock into gold, 0.2 min each), then buys, then vendor sales and
-- the rest, each by gain; done calls last. The order of a "Do now" group
-- while the auction house is open.
L.AH_RANK = { post = 1, test = 1, buy = 2, vendor = 3 }
function L.AHOrder(calls)
  local out = {}
  for _, call in ipairs(calls or {}) do table.insert(out, call) end
  table.sort(out, function(a, b)
    if (a.done ~= nil) ~= (b.done ~= nil) then return a.done == nil end
    local ra = L.AH_RANK[a.act or L.ADVICE_ACTS[a.key] or ""] or 4
    local rb = L.AH_RANK[b.act or L.ADVICE_ACTS[b.key] or ""] or 4
    if ra ~= rb then return ra < rb end
    local ga, gb = a.gain or 0, b.gain or 0
    if ga ~= gb then return ga > gb end
    return (a.order or 0) < (b.order or 0)
  end)
  return out
end

-- Today's groups: now (AH and vendor calls), holding (holds), later
-- (farming, detours = tier above 1 among the rest). Done calls stay with
-- their group.
function L.TodayGroups(calls)
  local groups = { now = {}, holding = {}, later = {} }
  for _, call in ipairs(calls or {}) do
    if call.act == "hold" then
      table.insert(groups.holding, call)
    elseif call.key == "farm" or (call.tier or 1) > 1 then
      table.insert(groups.later, call)
    else
      table.insert(groups.now, call)
    end
  end
  return groups
end

-- Today hides the calls of kinds he ignores (advice.quiet; rows with quiet =
-- true): the open ones fold into one "N more" line. Returns shown, quiet.
function L.SplitQuiet(calls)
  local shown, quiet = {}, {}
  for _, call in ipairs(calls or {}) do
    if call.quiet and call.done == nil then table.insert(quiet, call) else table.insert(shown, call) end
  end
  return shown, quiet
end

-- Several visit calls at one seller become one call with `items` (the
-- row says "Buy 3 items at Hagrus", the tooltip lists them); the merged
-- call keeps the first one's id for Done / Pass, its gain is the sum.
function L.MergeVisits(calls)
  local out, byNpc = {}, {}
  for _, call in ipairs(calls or {}) do
    local act = call.act or L.ADVICE_ACTS[call.key] or ""
    local npc = act == "visit" and call.done == nil and (call.npc or (type(call.where) == "table" and call.where.npc)) or nil
    if npc then
      local head = byNpc[npc]
      if head then
        head.items = head.items or { { id = head.id, name = head.name, qty = head.qty, price = head.price, gain = head.gain, call = head.call } }
        table.insert(head.items, { id = call.id, name = call.name, qty = call.qty, price = call.price, gain = call.gain, call = call.call })
        head.gain = (head.gain or 0) + (call.gain or 0)
        head.merged = head.merged or { head.call }
        table.insert(head.merged, call.call)
      else
        byNpc[npc] = call
        table.insert(out, call)
      end
    else
      table.insert(out, call)
    end
  end
  return out
end

-- A purchase at a merchant counted on its call: bought units and the
-- money paid (the lot's cost basis). Done when every unit is bought.
-- Returns the outcome and whether the call is now complete.
function L.RecordVendorBuy(outcomes, callId, units, cost, qty, now, itemID)
  if type(outcomes) ~= "table" or type(callId) ~= "string" then return nil, false end
  units = (type(units) == "number" and units > 0) and units or 1
  local o = type(outcomes[callId]) == "table" and outcomes[callId] or {}
  o.bought = (o.bought or 0) + units
  o.paid = (o.paid or 0) + ((type(cost) == "number" and cost > 0) and cost or 0)
  o.id = o.id or itemID
  o.qty = o.bought
  o.t = now
  outcomes[callId] = o
  local complete = type(qty) == "number" and qty > 0 and o.bought >= qty
  if complete and o.state ~= "done" then
    o.state, o.done = "done", now
  end
  return o, complete
end

-- The visit's remaining count from its outcomes: call.remaining and each
-- item's remaining (bought units off); the merchant's stock (leftFn(id) ->
-- units left, nil = plenty) caps and is kept as `left`. Returns the total
-- remaining (0 = nothing left to buy).
function L.VisitProgress(call, outcomes, leftFn)
  if type(call) ~= "table" then return 0 end
  outcomes = outcomes or {}
  local function remainingOf(id, qty, callId)
    local o = outcomes[callId]
    local bought = type(o) == "table" and (o.bought or 0) or 0
    local want = (type(qty) == "number" and qty > 0) and qty or 1
    local remaining = math.max(0, want - bought)
    local left = leftFn and id and leftFn(id) or nil
    local capped = false
    if type(left) == "number" and left >= 0 and left < remaining then remaining, capped = left, true end
    return remaining, left, capped
  end
  if type(call.items) == "table" then
    local total = 0
    for _, it in ipairs(call.items) do
      it.remaining, it.left, it.capped = remainingOf(it.id, it.qty, it.call or call.call)
      total = total + it.remaining
    end
    call.remaining = total
    return total
  end
  call.remaining, call.left, call.capped = remainingOf(call.id, call.qty, call.call)
  return call.remaining
end

-- Calls near him (the seller's map is his) and the rest. A call without a
-- place counts as near.
function L.SplitByZone(calls, zone)
  local near, far = {}, {}
  for _, call in ipairs(calls or {}) do
    local map = type(call.where) == "table" and call.where.mapId or nil
    if zone ~= nil and map ~= nil and map ~= zone then table.insert(far, call) else table.insert(near, call) end
  end
  return near, far
end

-- Vendor calls grouped by seller: { npc, name, zone, map, x, y, n, gain,
-- calls }, the player's own zone first, then by gain. merchants: the saved
-- merchants by npc; playerZone: his map id (optional).
function L.VisitGroups(calls, merchants, playerZone, zoneName)
  local byNpc, order = {}, {}
  for _, call in ipairs(calls or {}) do
    local act = call.act or L.ADVICE_ACTS[call.key] or ""
    if (act == "visit" or act == "learn" or act == "vendor") and call.done == nil and (call.npc or type(call.where) == "table") then
      local npc = call.npc or (call.where and call.where.npc) or ("w:" .. tostring(call.where.name or ""))
      local group = byNpc[npc]
      if not group then
        local merchant = merchants and merchants[npc] or nil
        local text, point = L.Where(call, merchant, zoneName)
        group = { npc = npc, name = (merchant and merchant.name) or (call.where and call.where.name) or tostring(npc),
          zone = (merchant and zoneName and zoneName(merchant.map)) or (call.where and call.where.zone) or "",
          map = point and point.map, x = point and point.x, y = point and point.y, where = text,
          n = 0, gain = 0, calls = {} }
        byNpc[npc] = group
        table.insert(order, group)
      end
      group.n = group.n + 1
      group.gain = group.gain + (type(call.gain) == "number" and call.gain or 0)
      table.insert(group.calls, call)
    end
  end
  table.sort(order, function(a, b)
    local ha, hb = (playerZone ~= nil and a.map == playerZone), (playerZone ~= nil and b.map == playerZone)
    if ha ~= hb then return ha end
    if a.gain ~= b.gain then return a.gain > b.gain end
    return (a.name or "") < (b.name or "")
  end)
  return order
end

-- One tracker line: "Buy 20 Mithril Bar · ≤ 9s"
function L.TrackerLine(call, name)
  local word = L.ACT_WORDS[call.act] or L.ACT_WORDS[L.ADVICE_ACTS[call.key] or "buy"] or "Do"
  local text = word
  if type(call.qty) == "number" and call.qty > 0 then text = text .. " " .. call.qty end
  name = name or call.name
  if name then text = text .. " " .. name end
  if type(call.price) == "number" and call.price > 0 then
    text = text .. " \194\183 " .. ((call.act == "buy") and "\226\137\164 " or "") .. L.Money(call.price)
  end
  return text
end

-- Local midnight before `now`.
function L.DayStart(now, dateFn)
  dateFn = dateFn or date or os.date
  local t = dateFn("*t", now)
  return now - ((t.hour or 0) * 3600 + (t.min or 0) * 60 + (t.sec or 0))
end

-- The calls shown to the player, remembered: seen[callId] = { t = first
-- shown, name, act, key, qty, price, gain, id }. Returns how many are new.
function L.Seen(seen, calls, now)
  if type(seen) ~= "table" then return 0 end
  local new = 0
  for _, call in ipairs(calls or {}) do
    if call.call and not seen[call.call] then
      seen[call.call] = { t = now, name = call.name, act = call.act, key = call.key, qty = call.qty, price = call.price,
        gain = call.gain, id = call.id, who = call.who }
      new = new + 1
    end
  end
  return new
end

function L.PruneSeen(seen, now, days)
  if type(seen) ~= "table" then return seen end
  local cutoff = now - (days or 14) * L.DAY
  for id, s in pairs(seen) do
    if type(s) ~= "table" or (s.t or 0) < cutoff then seen[id] = nil end
  end
  return seen
end

-- Owner stamp (0.16.4): a per-character record (chars[key], money.chars[key])
-- keeps its character's GUID. A record stamped with another GUID was copied
-- over by another tool: its captured data goes (bags, posts, recipes...), so
-- nothing of another character is shown or counted twice, and it is stamped
-- anew. A record without a stamp takes this one. Returns true when emptied.
L.CHAR_DATA = { "inventory", "posts", "recipes", "professions", "trainers", "zones", "gold", "level", "zone" }
L.MONEY_DATA = { "days", "weeks", "flips", "hours", "eod" }
function L.OwnRecord(rec, guid, fields)
  if type(rec) ~= "table" or type(guid) ~= "string" or guid == "" then return false end
  if rec.guid == guid then return false end
  local copied = rec.guid ~= nil
  if copied then
    for _, k in ipairs(fields or L.CHAR_DATA) do rec[k] = nil end
  end
  rec.guid = guid
  return copied
end

-- His faction's house (houses.faction) and mailbox (houses.mailWhere) belong
-- to one side: Horde and Alliance prices never mix. houses.factionOf names
-- the side they hold; the other side's wait in houses.sides[side] = { house,
-- mailWhere } until a character of that side logs in. Readings from before
-- 0.16.4 belong to the side of the last auctioneer seen at his faction's
-- house, else Horde. Returns true when the sides were swapped.
function L.FactionHouses(houses, faction)
  if type(houses) ~= "table" or (faction ~= "Horde" and faction ~= "Alliance") then return false end
  local of = houses.factionOf
  if of ~= "Horde" and of ~= "Alliance" then
    local last = houses.last
    local seen = type(last) == "table" and last.kind == "faction" and last.npcFaction
    of = (seen == "Horde" or seen == "Alliance") and seen or "Horde"
    houses.factionOf = of
  end
  if of == faction then return false end
  houses.sides = type(houses.sides) == "table" and houses.sides or {}
  houses.sides[of] = { house = houses.faction, mailWhere = houses.mailWhere }
  local mine = type(houses.sides[faction]) == "table" and houses.sides[faction] or {}
  houses.sides[faction] = nil
  houses.faction = type(mine.house) == "table" and mine.house or { items = {} }
  houses.mailWhere = mine.mailWhere
  houses.factionOf = faction
  return true
end

L.GROUPS = { "open", "done", "later", "pass", "expired" }
L.GROUP_LABELS = { open = "Open", done = "Done", later = "Later", pass = "Passed", expired = "Expired" }

-- The day's calls, grouped. current = { [callId] = call } (every call the
-- analyser still issues, any tier). A call seen since dayStart is open while
-- the analyser still issues it and the player left it; done / later / pass
-- by its outcome; expired when it is gone or past `until`.
-- Returns { open = { entry }, ... } with entry = { call, info, outcome, state }.
function L.GroupCalls(seen, outcomes, current, now, dayStart)
  local groups = {}
  for _, g in ipairs(L.GROUPS) do groups[g] = {} end
  outcomes = outcomes or {}
  current = current or {}
  for callId, info in pairs(seen or {}) do
    if type(info) == "table" and (info.t or 0) >= (dayStart or 0) then
      local o = outcomes[callId]
      local state = type(o) == "table" and (o.state or (o.done and "done")) or nil
      local live = current[callId]
      local expired = live == nil or (live["until"] ~= nil and now ~= nil and live["until"] <= now)
      local group = state or (expired and "expired") or "open"
      table.insert(groups[group], { call = callId, info = info, outcome = type(o) == "table" and o or nil, state = group,
        live = live })
    end
  end
  for _, list in pairs(groups) do
    table.sort(list, function(a, b)
      local ga, gb = a.info.gain or 0, b.info.gain or 0
      if ga ~= gb then return ga > gb end
      return (a.info.name or a.call) < (b.info.name or b.call)
    end)
  end
  return groups
end

-- Past days, newest first: { { day = start, label = "Yesterday" | "3 days ago",
-- seen = n, done = n, pass = n, later = n } } over the last `days` (7).
function L.History(seen, outcomes, now, dayStart, days, labelFn)
  local out = {}
  outcomes = outcomes or {}
  for back = 1, days or 7 do
    local start = dayStart - back * L.DAY
    local row = { day = start, back = back, label = back == 1 and "Yesterday" or (back .. " days ago"), seen = 0, done = 0, pass = 0, later = 0 }
    for callId, info in pairs(seen or {}) do
      if type(info) == "table" and (info.t or 0) >= start and (info.t or 0) < start + L.DAY then
        row.seen = row.seen + 1
        local o = outcomes[callId]
        local state = type(o) == "table" and (o.state or (o.done and "done")) or nil
        if state and row[state] then row[state] = row[state] + 1 end
      end
    end
    if row.seen > 0 then table.insert(out, row) end
  end
  return out
end

-- Net after the auction house cut.
function L.Net(gross)
  if type(gross) ~= "number" then return nil end
  return math.floor(gross * L.AH_CUT)
end

-- The analyser's plan for a mode: advice.plans[mode] (one per mode, since
-- the slider changes the mode live), else advice.plan (the Goblin plan: only
-- in mode 3). { order = { callId, ... }, mins, gain, gph }; any field may be
-- missing, sums fall back to the ordered calls.
function L.Plan(advice, mode)
  if type(advice) ~= "table" then return nil end
  mode = L.Mode(mode)
  local plans = advice.plans
  if type(plans) == "table" then
    local plan = plans[mode] or plans[tostring(mode)]
    if type(plan) == "table" then return plan end
  end
  if mode == 3 and type(advice.plan) == "table" then return advice.plan end
  return nil
end

-- Open calls in the plan's order first, then the rest. Holds are reminders,
-- not calls to carry out: left out (the sheet lists them apart). Returns
-- the list and how many are the plan's.
function L.PlanOrder(calls, plan)
  local open = {}
  for _, call in ipairs(calls or {}) do
    if call.done == nil and call.act ~= "hold" then table.insert(open, call) end
  end
  local order = plan and type(plan.order) == "table" and plan.order or nil
  if not order then return open, 0 end
  local byId, out, used = {}, {}, {}
  for _, call in ipairs(open) do byId[call.call] = call end
  for _, id in ipairs(order) do
    local call = byId[id]
    if call and not used[id] then
      used[id] = true
      table.insert(out, call)
    end
  end
  local n = #out
  for _, call in ipairs(open) do
    if not used[call.call] then table.insert(out, call) end
  end
  return out, n
end

local function minsText(minutes)
  return " \194\183 ~" .. math.max(1, math.ceil(minutes)) .. " min"
end

-- "6 calls · ~12 min · +3g": open calls, holds and farming left out of the
-- count and the sums (optional activities, not calls). With a plan:
-- "Plan · ~N min · +Xg · ~Y/h" from the plan's figures while every call of
-- its order is open; once some are done or hidden, the sum of what is left
-- (so the line shrinks as he works). A plan with an order and nothing open
-- in it falls back to the plain count. nil without calls.
-- The analyser's rows by call id, over every advice list (the plan's rows
-- include farm, visit and merchant calls the sheet may not show).
function L.AdviceRows(advice)
  local rows = {}
  if type(advice) ~= "table" then return rows end
  for _, key in ipairs(L.ADVICE_KEYS) do
    local list = advice[key]
    if type(list) == "table" then
      for index, row in ipairs(list) do
        if type(row) == "table" then
          local id = row.call or (key .. ":" .. tostring(row.id or row.recipe or index))
          rows[id] = row
          rows[id].key = rows[id].key or key
        end
      end
    end
  end
  return rows
end

-- The plan's figures with the done calls taken out: minutes, gain, done,
-- total (of plan calls). Nothing done: the plan's own mins and gain. The
-- figures come from the plan's own rows, never from what the sheet shows.
function L.PlanLeft(plan, advice, outcomes)
  local order = type(plan.order) == "table" and plan.order or {}
  local rows = L.AdviceRows(advice)
  local minutes, gain = tonumber(plan.mins or plan.minutes), tonumber(plan.gain)
  local doneM, doneG, done, sumM, sumG = 0, 0, 0, 0, 0
  for _, id in ipairs(order) do
    local row = rows[id]
    -- an id the advice no longer carries counts nothing
    local m = row and (tonumber(row.mins or row.minutes) or L.ACT_MINUTES[row.act or L.ADVICE_ACTS[row.key or "buy"]] or 0) or 0
    local g = row and type(row.gain) == "number" and row.gain or 0
    sumM, sumG = sumM + m, sumG + g
    local o = type(outcomes) == "table" and outcomes[id]
    if type(o) == "table" and (o.state == "done" or (o.state == nil and o.done)) then
      done = done + 1
      doneM, doneG = doneM + m, doneG + g
    end
  end
  minutes = math.max(0, (minutes or sumM) - doneM)
  gain = math.max(0, (gain or sumG) - doneG)
  return minutes, gain, done, #order
end

-- "Plan · ~N min · +X · ~Y/h": the plan's figures less the done calls.
-- Without a plan: "6 calls · ~12 min · +3g" over the open calls shown, holds
-- and farming left out. nil when nothing is left.
function L.CallsBrief(calls, plan, mode, advice, outcomes)
  if plan then
    local minutes, gain, done, total = L.PlanLeft(plan, advice, outcomes)
    if total > 0 and done >= total then return nil end
    local text = "Plan"
    if minutes > 0 then text = text .. minsText(minutes) end
    if gain > 0 then text = text .. " \194\183 " .. L.Gain(gain) end
    local gph = tonumber(plan.gph or plan.perHour or plan["g/h"])
    if gph and gph > 0 then text = text .. " \194\183 ~" .. L.Money(gph) .. "/h" end
    return text
  end
  local n, gain, minutes = 0, 0, 0
  for _, call in ipairs(calls or {}) do
    if call.done == nil and call.key ~= "farm" and call.act ~= "hold" then
      n = n + 1
      minutes = minutes + (call.minutes or 0)
      gain = gain + (type(call.gain) == "number" and call.gain or 0)
    end
  end
  if n == 0 then
    return nil
  end
  local text = n .. (n == 1 and " call" or " calls")
  if minutes > 0 then text = text .. minsText(minutes) end
  if gain > 0 then text = text .. " \194\183 " .. L.Gain(gain) end
  return text
end

-- Record what the player did with a call: "done" | "pass" | "later".
function L.SetCallState(outcomes, callId, state, now, extra)
  if type(outcomes) ~= "table" or type(callId) ~= "string" then
    return nil
  end
  local o = type(outcomes[callId]) == "table" and outcomes[callId] or {}
  o.state = state
  o.t = now
  if state == "done" then
    o.done = now
  else
    o.done = nil
  end
  for k, v in pairs(extra or {}) do
    o[k] = v
  end
  outcomes[callId] = o
  return o
end

-- Profit of finished calls from `fromTime`: got - paid, summed. A sell call
-- with `from` closes its buy call: got minus what that buy paid. A buy
-- without a sale yet is still held and does not count.
function L.CallsProfit(outcomes, fromTime)
  local total, n = 0, 0
  for _, o in pairs(outcomes or {}) do
    if type(o) == "table" and (o.state == "done" or o.state == nil) and type(o.done) == "number" and (fromTime == nil or o.done >= fromTime) then
      local net = o.net or (o.got and L.Net(o.got)) or nil
      if type(o.from) == "string" then
        local buy = outcomes[o.from]
        total = total + (net or 0) - (type(buy) == "table" and buy.paid or 0)
        n = n + 1
      elseif net then
        total = total + net - (o.paid or 0)
        n = n + 1
      end
    end
  end
  return total, n
end

-- Wins in a row: finished calls with a sale (newest first) that made money,
-- counted until the first loss. A sell call with `from` closes its buy.
function L.Streak(outcomes)
  local list = {}
  for _, o in pairs(outcomes or {}) do
    if type(o) == "table" and (o.state == "done" or o.state == nil) and type(o.done) == "number" then
      local net = o.net or (o.got and L.Net(o.got)) or nil
      if net then
        local paid = (type(o.from) == "string" and type(outcomes[o.from]) == "table" and outcomes[o.from].paid) or o.paid or 0
        table.insert(list, { t = o.sold or o.done, profit = net - paid })
      end
    end
  end
  table.sort(list, function(a, b) return a.t > b.t end)
  local n = 0
  for _, e in ipairs(list) do
    if e.profit > 0 then n = n + 1 else break end
  end
  return n
end

-- What his stock would fetch: units x the item's sale value x the cut, over
-- items that sell. held = { [itemID] = units } (every place, every
-- character); price(id) -> { value = copper per unit, sells, keep }. Returns
-- the total and the number of items counted.
function L.StockWorth(held, price)
  local total, n = 0, 0
  for itemID, units in pairs(held or {}) do
    local p = type(units) == "number" and units > 0 and price(itemID) or nil
    if p and not p.keep and p.sells ~= nil and type(p.value) == "number" and p.value > 0 then
      total = total + units * p.value * L.AH_CUT
      n = n + 1
    end
  end
  return math.floor(total), n
end

-- Units bought for a call and not sold yet: { { call, id, qty, paid, sellAt,
-- sellBy } } (the flip's terms, kept when it was done), biggest first.
function L.Holding(outcomes)
  local list = {}
  for callId, o in pairs(outcomes or {}) do
    if type(o) == "table" and (o.state == "done" or (o.bought or 0) > 0) and type(o.paid) == "number" and o.paid > 0 and not o.sold and o.from == nil then
      table.insert(list, { call = callId, id = o.id, qty = o.qty or 1, paid = o.paid, sellAt = tonumber(o.sellAt), sellBy = o.sellBy })
    end
  end
  table.sort(list, function(a, b) return a.paid > b.paid end)
  return list
end

-- The buy call an item in the bags belongs to (held for a flip), or nil.
-- Several held buys of one item: the oldest first (a sale closes it first).
function L.HeldFor(outcomes, itemID)
  local bestId, best
  for callId, o in pairs(outcomes or {}) do
    if type(o) == "table" and o.state == "done" and o.id == itemID and type(o.paid) == "number" and not o.sold and o.from == nil then
      local t = o.done or o.t or 0
      if best == nil or t < (best.done or best.t or 0) then
        bestId, best = callId, o
      end
    end
  end
  return bestId, best
end

-- Outcomes older than `days` (90) go; the store stays small.
function L.PruneCalls(outcomes, now, days)
  if type(outcomes) ~= "table" or type(now) ~= "number" then
    return outcomes
  end
  local cutoff = now - (days or 90) * L.DAY
  for id, o in pairs(outcomes) do
    if type(o) ~= "table" then
      outcomes[id] = nil
    else
      local t = math.max(o.t or 0, o.done or 0, o.sold or 0)
      if t < cutoff then outcomes[id] = nil end
    end
  end
  return outcomes
end

-- Headline notes: at most 3 short strings.
function L.Notes(advice)
  local out = {}
  local notes = type(advice) == "table" and advice.notes
  if type(notes) == "table" then
    for _, note in ipairs(notes) do
      if type(note) == "string" and note ~= "" and #out < 3 then
        table.insert(out, note)
      end
    end
  end
  return out
end

-- The analyser's per-item extras worth a word: "Post 14s · Min 11s · Sell before Tuesday"
function L.ItemNote(item)
  if type(item) ~= "table" then
    return nil
  end
  local parts = {}
  if type(item.post) == "number" and item.post > 0 then
    table.insert(parts, "Post " .. L.Money(item.post))
  end
  if type(item.floor) == "number" and item.floor > 0 then
    table.insert(parts, "Min " .. L.Money(item.floor))
  end
  if type(item.note) == "string" and item.note ~= "" then
    table.insert(parts, item.note)
  end
  if #parts == 0 then
    return nil
  end
  return table.concat(parts, " \194\183 ")
end

function L.AdviceCounts(advice)
  local counts = {}
  for _, key in ipairs(L.ADVICE_KEYS) do
    local list = type(advice) == "table" and advice[key]
    counts[key] = type(list) == "table" and #list or 0
  end
  return counts
end

-- Rows for the briefing: { { key, label, n }, ... }, zeros skipped.
function L.BriefingRows(counts)
  local rows = {}
  for _, key in ipairs(L.ADVICE_KEYS) do
    local n = counts and counts[key] or 0
    if n > 0 then
      table.insert(rows, { key = key, label = L.ADVICE_LABELS[key], n = n })
    end
  end
  return rows
end

-- Which source wins: the one updated most recently. candidates = list of
-- { name, updated }. nil entries are skipped.
function L.Freshest(candidates)
  local best
  for _, c in pairs(candidates or {}) do
    if type(c) == "table" and type(c.updated) == "number" and (best == nil or c.updated > best.updated) then
      best = c
    end
  end
  return best
end

---------------------------------------------------------------------------
-- Inventory, sales and merchants (saved-variable helpers)
---------------------------------------------------------------------------

-- Total of one item over the snapshot's places.
function L.Holdings(inventory, itemID, noAuctions)
  if type(inventory) ~= "table" then
    return 0
  end
  local total = 0
  for _, place in ipairs({ "bags", "bank", "mail" }) do
    local map = inventory[place]
    if type(map) == "table" and type(map[itemID]) == "number" then
      total = total + map[itemID]
    end
  end
  -- his faction's house and the Blackwater house (0.15.0: kept apart)
  for _, place in ipairs({ "auctions", "bwAuctions" }) do
    local auctions = inventory[place]
    if not noAuctions and type(auctions) == "table" and type(auctions[itemID]) == "table" then
      total = total + (auctions[itemID].n or 0)
    end
  end
  return total
end

-- entry = { c = chat lines, m = mails, last = time, price = last unit price }
-- Returns count, recent (sold inside the recent window).
function L.SalesSummary(entry, now)
  if type(entry) ~= "table" then
    return 0, false
  end
  local count = math.max(entry.c or 0, entry.m or 0)
  local recent = type(entry.last) == "number" and now ~= nil and (now - entry.last) <= L.RECENT_DAYS * L.DAY
  return count, recent and count > 0
end

-- Lua pattern from a format string such as ERR_AUCTION_SOLD_S: %s -> a text
-- capture, %d -> a number capture ("Auction cancelled: %s (%d)").
function L.Pattern(format)
  if type(format) ~= "string" then
    return nil
  end
  local escaped = format:gsub("([%(%)%.%+%-%*%?%[%]%^%$%%])", "%%%1")
  escaped = escaped:gsub("%%%%s", "(.+)"):gsub("%%%%d", "(%%d+)")
  return "^" .. escaped .. "$"
end

-- Dedupe key for a seller invoice: the same sale read twice is one sale.
function L.MailKey(itemName, buyer, amount)
  return table.concat({ tostring(itemName), tostring(buyer), tostring(amount or 0) }, "|")
end

-- Has this mail been counted? The inbox is read again on every visit for up
-- to 30 days, so the key carries the hour the mail expires (now + days left),
-- which stays put from one visit to the next; a neighbouring hour counts as
-- the same mail. Marks it seen. seen = { [key] = t }.
function L.MailSeen(seen, base, expires, now)
  if type(seen) ~= "table" or type(base) ~= "string" then
    return true
  end
  local hour = math.floor((tonumber(expires) or 0) / 3600)
  for d = -1, 1 do
    if seen[base .. "|" .. (hour + d)] then return true end
  end
  seen[base .. "|" .. hour] = now
  return false
end

-- "Creature-0-4234-1-123-3344-000A1B2C3D" -> 3344
function L.NpcID(guid)
  if type(guid) ~= "string" then
    return nil
  end
  local kind, id = guid:match("^(%a+)%-%d+%-%d+%-%d+%-%d+%-(%d+)%-")
  if kind == "Creature" or kind == "Vehicle" or kind == "GameObject" then
    return tonumber(id)
  end
  return nil
end

-- Items of a saved merchant that can be judged: list for L.VendorMark.
-- merchant = { items = { [id] = { cost, stack, limited } } },
-- price(id) -> { ah, sells, sellPrice }, name(id) -> string|nil.
-- opts (optional): nobuy(id) -> reason, held(id) -> units he holds unsold.
-- The value is the analyser's realised anchor (else its level), never a
-- listing price.
function L.MerchantItems(merchant, price, name, opts)
  local list = {}
  if type(merchant) ~= "table" or type(merchant.items) ~= "table" then
    return list
  end
  opts = opts or {}
  for id, entry in pairs(merchant.items) do
    local p = price(id) or {}
    table.insert(list, {
      id = id,
      name = name and name(id) or tostring(id),
      cost = entry.cost,
      usual = p.anchor or p.level,
      sells = p.sells,
      speed = p.speed,
      sellPrice = p.sellPrice,
      stock = entry.limited,
      nobuy = opts.nobuy and opts.nobuy(id) or nil,
      held = opts.held and opts.held(id) or nil,
    })
  end
  table.sort(list, function(a, b) return (a.name or "") < (b.name or "") end)
  return list
end

-- The session's gold line: "+1g 20s" from the money at login.
function L.SessionGain(startMoney, money)
  if type(startMoney) ~= "number" or type(money) ~= "number" then
    return nil
  end
  return money - startMoney
end

-- Pages of a fixed size for a gamepad-friendly list.
function L.Page(list, page, size)
  size = size or 8
  local pages = math.max(1, math.ceil(#list / size))
  page = math.max(1, math.min(page or 1, pages))
  local rows = {}
  for i = (page - 1) * size + 1, math.min(#list, page * size) do
    table.insert(rows, list[i])
  end
  return rows, page, pages
end

---------------------------------------------------------------------------
-- The pad on a list of models drawn in `rows` frames from `offset` (the
-- window's 9-row list). A section with no click is a label: never focused.
-- Each returns the new offset and the model index to focus, or nil (nothing
-- that way).
---------------------------------------------------------------------------
local function PadFocusable(m) return m ~= nil and not (m.section and not m.onClick) end
L.PadFocusable = PadFocusable

local function PadClamp(offset, total, rows)
  return math.max(0, math.min(offset, math.max(0, total - rows)))
end

-- The d-pad up (-1) / down (1) from model `from`: the next focusable model,
-- the list scrolled just enough to show it (and its label, going up).
function L.PadStep(models, offset, rows, from, dir)
  local t = from + dir
  while models[t] and not PadFocusable(models[t]) do t = t + dir end
  if not models[t] then return nil end
  local newOffset = offset
  if t <= offset then
    newOffset = t - 1
    if t > 1 and not PadFocusable(models[t - 1]) then newOffset = t - 2 end
  elseif t > offset + rows then
    newOffset = t - rows
  end
  return PadClamp(newOffset, #models, rows), t
end

local function Sections(models)
  local out = {}
  for i, m in ipairs(models) do if m.section then out[#out + 1] = i end end
  return out
end

-- L2 / R2: the next / previous section, at the top, focus on its first
-- focusable row (back: the head of this group first, then the one before).
-- A list without sections steps a page of `rows`.
function L.PadGroup(models, offset, rows, from, dir)
  local total = #models
  local sections = Sections(models)
  if #sections == 0 then
    if total <= rows then return nil end
    local newOffset = PadClamp(offset + dir * rows, total, rows)
    local f = math.max(1, math.min(total, from + dir * rows))
    f = math.max(newOffset + 1, math.min(newOffset + rows, f))
    if newOffset == offset and f == from then return nil end
    return newOffset, f
  end
  local target
  if dir > 0 then
    for _, s in ipairs(sections) do if s > from then target = s break end end
  else
    for _, s in ipairs(sections) do if s <= from then target = s end end
    if target then
      local head = target
      while models[head] and not PadFocusable(models[head]) do head = head + 1 end
      if from <= head then
        local previous
        for _, s in ipairs(sections) do if s < target then previous = s end end
        target = previous
      end
    end
  end
  if not target then return nil end
  local f = target
  while models[f] and not PadFocusable(models[f]) do f = f + 1 end
  if not models[f] then return nil end
  return PadClamp(target - 1, total, rows), f
end

-- Whether L2 / R2 do anything on this list, and their word
function L.PadGroups(models, rows)
  if #Sections(models) > 0 then return true, "Groups" end
  return #models > rows, "Pages"
end

---------------------------------------------------------------------------
-- Sell: what the bags fetch at the house, the auctions undercut, the
-- vendor's batches and the mail. Every protected call is the player's press
-- (Sell.lua); these only decide.
---------------------------------------------------------------------------
L.SELL_FLOOR = 0.6     -- never post under 60% of the usual (a dump, a bait)
L.VENDOR_BATCH = 12    -- stacks per merchant press: the buyback tab holds 12
L.TIER_FRESH = 300     -- a live tier this young prices a post

-- The lowest a post may ask: 60% of the usual, what the vendor pays after the
-- house's cut, and the analyser's cost floor. nil without any of them.
function L.SellFloor(usual, vendor, costFloor, cut)
  cut = cut or L.AH_CUT
  local floor = 0
  if type(usual) == "number" and usual > 0 then floor = math.ceil(usual * L.SELL_FLOOR) end
  if type(vendor) == "number" and vendor > 0 and cut > 0 then floor = math.max(floor, math.ceil(vendor / cut)) end
  if type(costFloor) == "number" and costFloor > 0 then floor = math.max(floor, math.ceil(costFloor)) end
  return floor > 0 and floor or nil
end

-- The lowest unit others list, and the player's own lowest, in live tiers
-- ({ unit, qty, own }). A tier only his counts as his, never as theirs.
function L.TierLows(tiers)
  local others, own
  for _, t in ipairs(tiers or {}) do
    local mine = math.min(t.qty or 1, tonumber(t.own) or 0)
    if (t.qty or 1) - mine > 0 and (others == nil or t.unit < others) then others = t.unit end
    if mine > 0 and (own == nil or t.unit < own) then own = t.unit end
  end
  return others, own
end

-- The post price: match the live lowest; when the player's own auction is
-- the lowest, match his (never undercut himself). opts = { tiers (live, nil
-- when not asked yet), ownUnit (his cheapest auction from the owned list),
-- now (the last known minimum, for an estimate before the house answers),
-- usual, vendor (per unit), costFloor, cut, sellMax (the analyser's items[id].sellMax:
-- never asked above it) }.
-- Returns { word = "Post" | "Hold" | nil, price, floor, low (theirs),
-- mine (his own price matched), est (no live tier yet), why }.
-- Walk others' units in live tiers to find the first real wall (minUnits,
-- default 5) and detect 1-3 cheap bait units >= 15% below it.
function L.TierWall(tiers, minUnits)
  minUnits = tonumber(minUnits) or 5
  local totalOthers, othersLow = 0, nil
  local wallPrice, baitUnits, baitCost, cum = nil, 0, 0, 0
  for _, t in ipairs(tiers or {}) do
    local avail = (t.qty or 1) - math.min(t.qty or 1, tonumber(t.own) or 0)
    if avail > 0 and type(t.unit) == "number" and t.unit > 0 then
      if not othersLow then othersLow = t.unit end
      totalOthers = totalOthers + avail
      cum = cum + avail
      if not wallPrice and cum >= minUnits then
        wallPrice = t.unit
      end
    end
  end
  if not wallPrice then wallPrice = othersLow end
  if wallPrice and othersLow and othersLow < wallPrice * 0.85 then
    for _, t in ipairs(tiers or {}) do
      local avail = (t.qty or 1) - math.min(t.qty or 1, tonumber(t.own) or 0)
      if avail > 0 and type(t.unit) == "number" and t.unit < wallPrice * 0.85 then
        baitUnits = baitUnits + avail
        baitCost = baitCost + avail * t.unit
      end
    end
  end
  local bait = baitUnits > 0 and baitUnits <= 3 and wallPrice ~= nil and othersLow ~= nil and othersLow < wallPrice * 0.85
  return { wallPrice = wallPrice, othersLow = othersLow, baitUnits = baitUnits, baitCost = baitCost, totalOthers = totalOthers, bait = bait }
end

function L.PostPrice(opts)
  opts = opts or {}
  local floor = L.SellFloor(opts.usual, opts.vendor, opts.costFloor, opts.cut)
  local others, ownTier = L.TierLows(opts.tiers)
  local own = ownTier
  if type(opts.ownUnit) == "number" and opts.ownUnit > 0 and (own == nil or opts.ownUnit < own) then own = opts.ownUnit end
  local out = { floor = floor, low = others }
  local wall = opts.tiers and L.TierWall(opts.tiers, opts.wallUnits or 5) or nil
  local price
  if others and not (own and own <= others) then
    if wall and wall.bait and (opts.stack or 1) > 1 and wall.wallPrice then
      price, out.why = wall.wallPrice, "Skipped bait"
      out.bait = { units = wall.baitUnits, low = others, wall = wall.wallPrice }
    else
      price, out.why = others, "Lowest"
    end
  elseif own then
    price, out.mine, out.why = own, true, "Yours"
  elseif opts.tiers ~= nil then
    price, out.why = opts.usual, "None listed"
  else
    out.est = true
    price, out.why = opts.now or opts.usual, "Last scan"
  end
  if type(price) ~= "number" or price <= 0 then out.why = "No price" return out end
  local sellMax = tonumber(opts.sellMax)
  local deepActive = wall and (wall.totalOthers or 0) >= 15 and not opts.sellMaxHard
  if sellMax and sellMax > 0 and price > sellMax and not deepActive then price, out.capped = sellMax, true end
  out.price = math.floor(price)
  if floor and out.price < floor then
    out.word, out.why = "Hold", "Low today"
  else
    out.word = "Post"
  end
  return out
end

-- A post's money: units x price after the cut, less the deposit; worth it
-- only when it beats the vendor by more than the deposit at risk.
-- Returns gain (copper), worth (bool).
function L.PostGain(price, qty, deposit, vendor, cut)
  if type(price) ~= "number" then return nil, false end
  qty = math.max(1, tonumber(qty) or 1)
  local net = math.floor(price * qty * (cut or L.AH_CUT))
  deposit = tonumber(deposit) or 0
  local vendorTotal = (tonumber(vendor) or 0) * qty
  return net - deposit, (net - vendorTotal) > deposit
end

-- The duration a post asks: the analyser's hours when it sends them (the
-- nearest the client offers), else the middle one for a fast seller and the
-- longest otherwise (2 / 8 / 24 h here, so 8 h or 24 h). Returns index, hours.
function L.PostDuration(hours, sells, durations)
  durations = (type(durations) == "table" and #durations > 0) and durations or { 2, 8, 24 }
  hours = tonumber(hours)
  if hours and hours > 0 then
    local best
    for i, d in ipairs(durations) do
      if best == nil or math.abs(d - hours) < math.abs(durations[best] - hours) then best = i end
    end
    return best, durations[best]
  end
  local index = (sells == "fast" and #durations >= 2) and (#durations - 1) or #durations
  return index, durations[index]
end

-- The post queue: rows whose word is Post, not skipped, the biggest gain
-- first. Rows: { id, word, gain }.
function L.PostQueue(rows, skip)
  local queue = {}
  for _, r in ipairs(rows or {}) do
    if r.word == "Post" and not (skip and skip[r.id]) then table.insert(queue, r) end
  end
  table.sort(queue, function(a, b)
    if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end
    return (a.id or 0) < (b.id or 0)
  end)
  return queue
end

-- The player's auctions someone else lists under. owned = { { id, item,
-- unit, qty } }; lowFn(item) -> others' lowest unit (nil when unknown; his own
-- cheaper stack never counts: the tiers keep his units apart); floorFn(item)
-- -> the floor. A row: { id, item, unit, qty, low, word = "Repost" (the low
-- holds the floor) | "Hold" }, Repost first, the widest gap first.
function L.Undercuts(owned, lowFn, floorFn)
  local out = {}
  for _, a in ipairs(owned or {}) do
    local low = type(a.unit) == "number" and lowFn and lowFn(a.item) or nil
    if type(low) == "number" and low < a.unit then
      local floor = floorFn and floorFn(a.item) or nil
      table.insert(out, { id = a.id, item = a.item, unit = a.unit, qty = a.qty or 1, low = low,
        word = (floor and low < floor) and "Hold" or "Repost" })
    end
  end
  table.sort(out, function(a, b)
    if a.word ~= b.word then return a.word == "Repost" end
    local ga, gb = (a.unit - a.low) * a.qty, (b.unit - b.low) * b.qty
    if ga ~= gb then return ga > gb end
    return (a.id or 0) < (b.id or 0)
  end)
  return out
end

-- One merchant press: up to `limit` unlocked stacks of the items to sell, the
-- most valuable first. slots = { { bag, slot, id, count, locked, value } },
-- sell[id] = true. Returns picked, their copper, stacks left after.
-- Profession tools and keepers the merchant press never sells.
L.TOOLS = {
  [2901] = true,  -- Mining Pick
  [5956] = true,  -- Blacksmith Hammer
  [6219] = true,  -- Arclight Spanner
  [7005] = true,  -- Skinning Knife
  [4471] = true,  -- Flint and Tinder
  [6256] = true,  -- Fishing Pole
  [6365] = true,  -- Strong Fishing Pole
  [6366] = true,  -- Darkwood Fishing Pole
  [6367] = true,  -- Big Iron Fishing Pole
  [12225] = true, -- Blump Family Fishing Pole
  [19022] = true, -- Nat Pagle's Extreme Angler FC-5000
  [19970] = true, -- Arcanite Fishing Pole
  [6218] = true,  -- Runed Copper Rod
  [6339] = true,  -- Runed Silver Rod
  [11130] = true, -- Runed Golden Rod
  [11145] = true, -- Runed Truesilver Rod
  [16207] = true, -- Runed Arcanite Rod
  [9149] = true,  -- Philosopher's Stone
  [6948] = true,  -- Hearthstone
}

function L.VendorBatch(slots, sell, limit)
  limit = limit or L.VENDOR_BATCH
  local candidates = {}
  for _, s in ipairs(slots or {}) do
    if sell and sell[s.id] and not s.locked and (s.value or 0) > 0 then table.insert(candidates, s) end
  end
  table.sort(candidates, function(a, b)
    if a.value ~= b.value then return a.value > b.value end
    if a.bag ~= b.bag then return a.bag < b.bag end
    return a.slot < b.slot
  end)
  local picked, total = {}, 0
  for i = 1, math.min(limit, #candidates) do
    picked[i] = candidates[i]
    total = total + candidates[i].value
  end
  return picked, total, #candidates - #picked
end

-- The mail worth a press: mails = { { index, money, cod, items, gm } } as the
-- inbox lists them; free = empty bag slots. From the bottom up (the indices
-- above do not shift); never a COD or a GM letter. A mail with items takes
-- all (money too) when they fit; with full bags only its money. Returns
-- index, "all" | "money", or nil, "full" (items left, no room) | nil.
function L.MailPick(mails, free)
  free = tonumber(free) or 0
  local full = false
  for i = #(mails or {}), 1, -1 do
    local m = mails[i]
    if not ((m.cod or 0) > 0 or m.gm) then
      local items, money = m.items or 0, m.money or 0
      if items > 0 and free >= items then return m.index, "all" end
      if money > 0 then return m.index, "money" end
      if items > 0 then full = true end
    end
  end
  return nil, full and "full" or nil
end

-- What waits in the mail: mails worth a press, their gold, their items.
function L.MailSummary(mails)
  local n, money, items = 0, 0, 0
  for _, m in ipairs(mails or {}) do
    if not ((m.cod or 0) > 0 or m.gm) and ((m.money or 0) > 0 or (m.items or 0) > 0) then
      n, money, items = n + 1, money + (m.money or 0), items + (m.items or 0)
    end
  end
  return n, money, items
end

---------------------------------------------------------------------------
-- Buy: press once to check the live listings, again to buy (Buy.lua). These
-- only decide: what a press may buy, the words, the receipt. Never above the
-- max, never more than the qty, never more than a share of his gold.
---------------------------------------------------------------------------
L.BUY_WINDOW = 15      -- seconds a checked row stays ready for its second press
L.BUY_SHARE = 0.25     -- one buy spends at most a quarter of his gold (unless the call says `spend`)

-- The analyser's trust word for an item: "Sure" | "Likely" | "?" | nil, and
-- its reason. A vendor flip without a word is Sure: the vendor's price is fixed.
function L.TrustWord(item, vendor)
  local word = type(item) == "table" and item.trust or nil
  if word ~= "Sure" and word ~= "Likely" and word ~= "?" then word = nil end
  local why = word and type(item.trustWhy) == "string" and item.trustWhy or nil
  if not word and vendor then word = "Sure" end
  return word, why
end

-- A "?" item is never a buy row (only under Show all).
function L.TrustOK(item)
  return not (type(item) == "table" and item.trust == "?")
end

-- What one buy may spend: a quarter of his gold, else the call's own `spend`
-- (never more than he has).
function L.BuyCap(gold, spend, share)
  gold = tonumber(gold) or 0
  if gold <= 0 then return 0 end
  spend = tonumber(spend)
  if spend and spend > 0 then return math.min(gold, math.floor(spend)) end
  return math.floor(gold * (share or L.BUY_SHARE))
end

-- The most a deal row may pay a unit: what still counts as a deal (usual x
-- (1 - discount)), and never over the budget.
function L.DealMax(usual, rules, budget)
  rules = rules or L.Rules
  if type(usual) ~= "number" or usual <= 0 then return nil end
  local max = math.floor(usual * (1 - (rules.discount or 0.35)))
  if type(budget) == "number" and budget > 0 then max = math.min(max, budget) end
  return max > 0 and max or nil
end

-- What a press buys from live tiers ({ unit, qty, own, auction, buyout },
-- cheapest first; his own units are never his to buy). opts = { max (per
-- unit, required), qty (nil = all under the max), cap (copper), value (what a
-- unit sells for), vendor (value is the vendor's: no cut), cut, whole (item
-- auctions: an auction is bought whole or not at all), skip = { [auctionID] = true } }.
-- Returns { units, cost, top, avg, gain, lowest (others' cheapest at any
-- price), why = nil | "gone" | "gold" | "qty", auctions = { tier, ... } }.
function L.BuyPlan(tiers, opts)
  opts = opts or {}
  local max = tonumber(opts.max)
  local want = opts.qty and math.max(0, math.floor(tonumber(opts.qty) or 0)) or math.huge
  local cap = tonumber(opts.cap) or math.huge
  local cut = opts.vendor and 1 or (opts.cut or L.AH_CUT)
  local plan = { units = 0, cost = 0, auctions = {} }
  local blocked = false
  for _, t in ipairs(tiers or {}) do
    local own = math.min(t.qty or 1, tonumber(t.own) or 0)
    local free = (t.qty or 1) - own
    local skipped = opts.skip and t.auction and opts.skip[t.auction]
    if free > 0 and not skipped and type(t.unit) == "number" then
      if plan.lowest == nil or t.unit < plan.lowest then plan.lowest = t.unit end
      if max and t.unit <= max and plan.units < want then
        if opts.whole then
          -- an item auction: whole, never his own, never past the qty or the cap
          local price = tonumber(t.buyout) or t.unit * (t.qty or 1)
          if own == 0 and plan.units + t.qty <= want and plan.cost + price <= cap then
            plan.units, plan.cost = plan.units + t.qty, plan.cost + price
            plan.top = math.max(plan.top or 0, t.unit)
            table.insert(plan.auctions, t)
          else
            blocked = true
          end
        else
          local take = math.min(free, want - plan.units)
          local afford = math.floor((cap - plan.cost) / t.unit)
          if afford < take then take, blocked = math.max(0, afford), true end
          if take > 0 then
            plan.units, plan.cost = plan.units + take, plan.cost + take * t.unit
            plan.top = math.max(plan.top or 0, t.unit)
          end
        end
      end
    end
  end
  if plan.units > 0 then
    plan.avg = math.floor(plan.cost / plan.units)
    local value = tonumber(opts.value)
    if value and value > 0 then plan.gain = math.floor(value * cut * plan.units) - plan.cost end
  elseif want == 0 then
    plan.why = "qty"
  elseif blocked then
    plan.why = "gold"
  else
    plan.why = "gone"
  end
  return plan
end

-- The bar's words for a plan: "Buy 12 · ≤9s · +1g 40s", "Gone · now 12s",
-- "Gone", "Gold cap", "Have all".
function L.BuyLabel(plan)
  local dot = "  \194\183  "
  if type(plan) ~= "table" then return "Gone" end
  if (plan.units or 0) > 0 then
    return "Buy " .. plan.units .. dot .. "\226\137\164" .. L.RoundMoney(plan.top) .. (plan.gain and (dot .. L.RoundGain(plan.gain)) or "")
  end
  if plan.why == "gold" then return "Gold cap" end
  if plan.why == "qty" then return "Have all" end
  return plan.lowest and ("Gone" .. dot .. "now " .. L.RoundMoney(plan.lowest)) or "Gone"
end

-- The house's quote for a commodity purchase is good only when it costs no
-- more than the plan (every unit of which sat at or under the max) and fits
-- the cap.
function L.BuyQuoteOK(plan, total, cap)
  total = tonumber(total)
  if not (type(plan) == "table" and (plan.units or 0) > 0 and total and total > 0) then return false end
  if total > plan.cost then return false end
  if cap and total > cap then return false end
  return true
end

-- The receipt: what the gold and the bags (or the mail) say against what the
-- press expected. expect = { units, cost }, got = { units, spent }. Returns
-- text, ok ("Bought 12 · 1g 8s", "Bought 12 · 1g 12s · not 1g 8s", "Not bought").
function L.BuyReceipt(expect, got)
  local dot = "  \194\183  "
  local units, spent = tonumber(got and got.units) or 0, tonumber(got and got.spent) or 0
  if units <= 0 and spent <= 0 then return "Not bought", false end
  local eu, ec = tonumber(expect and expect.units) or 0, tonumber(expect and expect.cost) or 0
  local text = "Bought " .. units .. dot .. L.RoundMoney(spent)
  local money = math.abs(spent - ec) <= math.max(1, math.floor(ec * 0.01))
  local ok = money and units == eu
  if not money then text = text .. dot .. "not " .. L.RoundMoney(ec) end
  if money and units ~= eu then text = text .. dot .. eu .. " expected" end
  return text, ok
end

-- What he just bought leaves the live tiers at once (the next search says the
-- rest): `units` from the cheapest units not his, or the auctions bid on
-- (`auctions` = { [auctionID] = true }). Changes tiers in place, keeps `cum`.
function L.TierTake(tiers, units, auctions)
  units = tonumber(units) or 0
  for i = #(tiers or {}), 1, -1 do
    local t = tiers[i]
    if auctions and t.auction and auctions[t.auction] then table.remove(tiers, i) end
  end
  for _, t in ipairs(tiers or {}) do
    if units <= 0 then break end
    local free = (t.qty or 1) - math.min(t.qty or 1, tonumber(t.own) or 0)
    local take = math.min(free, units)
    t.qty, units = t.qty - take, units - take
  end
  local cum = 0
  for i = #(tiers or {}), 1, -1 do
    if (tiers[i].qty or 0) <= 0 then table.remove(tiers, i) end
  end
  for _, t in ipairs(tiers or {}) do cum = cum + t.qty; t.cum = cum end
  return tiers
end

-- A deal against the live listings: the others' lowest now (nil and soldOut
-- when nothing is listed). Returns the deal updated, or nil when it is no
-- deal any more.
function L.DealLive(deal, low, soldOut, rules)
  rules = rules or L.Rules
  if type(deal) ~= "table" then return nil end
  if soldOut then return nil end
  if type(low) ~= "number" or low <= 0 then return deal end
  deal.now = low
  local usual = deal.usual
  if type(usual) ~= "number" or usual <= 0 then return deal end
  if low > usual * (1 - rules.discount) then return nil end
  deal.gain = usual * L.AH_CUT - low
  deal.off = 1 - low / usual
  deal.lot = deal.gain * (deal.units or 1)
  if deal.gain < rules.minGain then return nil end
  return deal
end

-- A vendor flip against the live listings: the same, under the vendor's price.
function L.FlipLive(flip, low, soldOut, rules)
  rules = rules or L.Rules
  if type(flip) ~= "table" or soldOut then return nil end
  if type(low) ~= "number" or low <= 0 then return flip end
  local gain = (flip.vendor or 0) - low
  if gain < rules.flipMinGain then return nil end
  flip.now, flip.gain = low, gain
  return flip
end

-- Crafts: the open craft call for a product (calls = G.Calls()), or nil.
function L.CraftCall(calls, itemID)
  for _, call in ipairs(calls or {}) do
    if call.act == "craft" and call.done == nil and call.id == itemID then return call end
  end
  return nil
end

-- The recipe a cast made: the captured recipe books ({ [profession] = {
-- [recipeKey] = { name, out, n } } }) by the spell's id, else its name.
-- Returns the recipe or nil.
function L.RecipeBySpell(books, spellID, spellName)
  for _, book in pairs(books or {}) do
    if type(book) == "table" then
      local r = spellID and book[tostring(spellID)]
      if type(r) == "table" and r.out then return r end
    end
  end
  if type(spellName) ~= "string" or spellName == "" then return nil end
  for _, book in pairs(books or {}) do
    if type(book) == "table" then
      local r = book["n:" .. spellName]
      if type(r) == "table" and r.out then return r end
      for _, rec in pairs(book) do
        if type(rec) == "table" and rec.name == spellName and rec.out then return rec end
      end
    end
  end
  return nil
end

---------------------------------------------------------------------------
-- 0.15.0: act on calls (the Next press, flip lines, skipped flips), the
-- Blackwater house (its own prices, its cut, the flip between houses)
---------------------------------------------------------------------------

-- A flip: a buy call with a sell plan ("sell later", sellAt).
function L.IsFlip(call)
  if type(call) ~= "table" then return false end
  local act = call.act or L.ADVICE_ACTS[call.key]
  return act == "buy" and (call.hold == "sell later" or tonumber(call.sellAt) ~= nil)
end

-- A bought flip until its sell call arrives: "Holding · sell Fri".
function L.HoldingText(h, dateFn)
  local by = L.DayName(type(h) == "table" and h.sellBy or nil, dateFn)
  return "Holding" .. (by and (" \194\183 sell " .. by) or "")
end

-- The analyser's skipped flips on paper (advice.shadow = { n, wins, gold,
-- best = { name, gold } }): "Skipped 5 flips · 3 would win · +2g 10s"; nil
-- while none resolved.
function L.ShadowLine(shadow)
  if type(shadow) ~= "table" then return nil end
  local n = tonumber(shadow.n)
  if not n or n <= 0 then return nil end
  local gold = tonumber(shadow.gold)
  return "Skipped " .. n .. (n == 1 and " flip" or " flips") .. " \194\183 " .. (tonumber(shadow.wins) or 0) .. " would win"
    .. (gold and (" \194\183 " .. L.RoundGain(gold)) or "")
end

-- The same line in the analyser's notes (it writes one too): left out where
-- the page shows its own.
function L.IsShadowNote(note)
  return type(note) == "string" and note:match("^Skipped %d+ flip") ~= nil
end

-- One skipped flip's proof, when the analyser sends it per call
-- (advice.shadow.calls[callId] = gold | { gold, state }): "would +40s".
function L.ShadowCall(shadow, callId)
  local calls = type(shadow) == "table" and type(shadow.calls) == "table" and shadow.calls or nil
  local e = calls and callId and calls[callId]
  local gold, state
  if type(e) == "number" then gold = e elseif type(e) == "table" then gold, state = tonumber(e.gold), e.state end
  if state == "missed" or state == "open" or type(gold) ~= "number" then return nil end
  return gold >= 0 and ("would " .. L.RoundGain(gold)) or ("would lose " .. L.RoundMoney(-gold))
end

-- The errand nearest to him: one on his map by distance (coordinates 0..1
-- or 0..100), else the first. errands = { { kind, point = { map, x, y } } }.
local function Unit(v) v = tonumber(v); if v and v > 1 then v = v / 100 end; return v end
function L.NearestErrand(errands, here)
  local best, bestD
  local hx, hy = here and Unit(here.x), here and Unit(here.y)
  for _, e in ipairs(errands or {}) do
    local p = e.point
    if hx and hy and type(p) == "table" and p.map and here.map == p.map and Unit(p.x) and Unit(p.y) then
      local d = (Unit(p.x) - hx) ^ 2 + (Unit(p.y) - hy) ^ 2
      if bestD == nil or d < bestD then best, bestD = e, d end
    end
  end
  return best or (errands and errands[1]) or nil
end

-- The Next press: the top call he can carry out where he stands.
-- ctx = { combat, ah, mail, merchant,
--   post = { name, qty, price, priced } (the Sell queue's head),
--   buy = { name, qty, max, armed = label | nil, ready } (the Buy press's target),
--   repost = { name, qty }, collect = { label, ready } (at the mailbox),
--   vendor = { label } (at a merchant),
--   errands = { { kind = "ah" | "mail" | "vendor" | "visit", n, name, point } }, here = { map, x, y } }.
-- Returns { kind, label, ready, errand }. A buy pressed once goes on before a
-- post (its second press is due); at the house posts come first, then buys.
L.NEXT = "Next: "
function L.NextPick(ctx)
  ctx = ctx or {}
  local DOT, TIMES = " \194\183 ", "\195\151"
  if ctx.combat then return { kind = "combat", label = "In combat", ready = false } end
  local function Lot(name, qty) return (name or "?") .. ((tonumber(qty) or 1) > 1 and (" " .. TIMES .. qty) or "") end
  if ctx.ah then
    local buy = ctx.buy
    if buy and buy.armed then return { kind = "buy", label = L.NEXT .. buy.armed, ready = buy.ready ~= false } end
    local post = ctx.post
    if post then
      return { kind = "post", ready = true,
        label = L.NEXT .. "Post " .. Lot(post.name, post.qty) .. DOT .. ((post.priced and post.price) and L.RoundMoney(post.price) or "\226\128\166") }
    end
    if buy then
      return { kind = "buy", ready = true, label = L.NEXT .. "Buy " .. ((tonumber(buy.qty) or 0) > 0 and (buy.qty .. " ") or "") .. (buy.name or "?")
        .. (buy.max and (" \226\137\164 " .. L.RoundMoney(buy.max)) or "") }
    end
    if ctx.repost then return { kind = "repost", ready = true, label = L.NEXT .. "Repost " .. Lot(ctx.repost.name, ctx.repost.qty) } end
  end
  if ctx.mail and ctx.collect then return { kind = "collect", label = L.NEXT .. ctx.collect.label, ready = ctx.collect.ready ~= false } end
  if ctx.merchant and ctx.vendor then return { kind = "vendor", label = L.NEXT .. ctx.vendor.label, ready = true } end
  -- away (or nothing left here): the nearest errand worth a walk
  local list = {}
  for _, e in ipairs(ctx.errands or {}) do
    if not ((e.kind == "ah" and ctx.ah) or (e.kind == "mail" and ctx.mail) or (e.kind == "vendor" and ctx.merchant)) then list[#list + 1] = e end
  end
  local e = L.NearestErrand(list, ctx.here)
  if not e then return { kind = "none", label = "Nothing now", ready = false } end
  local n = tonumber(e.n) or 0
  local words = {
    ah = "AH" .. DOT .. n .. (n == 1 and " call" or " calls"),
    mail = "Mailbox" .. DOT .. (n > 0 and (n .. " sold") or "mail"),
    vendor = "Vendor" .. DOT .. n .. (n == 1 and " item" or " items"),
    visit = "Visit " .. (e.name or "?"),
  }
  return { kind = "go", errand = e, label = L.NEXT .. (words[e.kind] or (e.name or "?")), ready = e.point ~= nil }
end

-- The house he stands at: "blackwater" (the neutral house, 15% cut) or
-- "faction", and the signal that said so. s = { api = true | false | nil
-- (a client function that says neutral), cut (a cut the client reports,
-- 0.15 or 15), npcFaction (UnitFactionGroup of the auctioneer), zone,
-- subzone }. Conservative: without a signal it is his faction's house.
L.BLACKWATER_CUT = 0.85
L.NEUTRAL_PLACES = { "Booty Bay", "Gadgetzan", "Everlook", "Blackwater" }
function L.HouseKind(s)
  s = type(s) == "table" and s or {}
  if s.api == true then return "blackwater", "api" end
  if s.api == false then return "faction", "api" end
  local cut = tonumber(s.cut)
  if cut and cut > 1 then cut = cut / 100 end
  if cut and cut >= 0.1 and cut < 1 then return "blackwater", "cut" end
  if cut and cut > 0 and cut < 0.1 then return "faction", "cut" end
  local npc = s.npcFaction
  if npc == "Horde" or npc == "Alliance" then return "faction", "npc" end
  local place
  for _, text in ipairs({ s.subzone or false, s.zone or false }) do
    if type(text) == "string" then
      for _, p in ipairs(L.NEUTRAL_PLACES) do if text:find(p, 1, true) then place = p end end
    end
  end
  if npc == "Neutral" then return "blackwater", "npc" .. (place and (", " .. place) or "") end
  if place then return "blackwater", place end
  return "faction", "default"
end

-- One house reading from live tiers: { low = others' lowest (nil: sold
-- out), q = others' units listed, at, tiers = top 5 others' tiers { unit, avail } }.
function L.HouseRecord(store, itemID, tiers, now)
  if type(store) ~= "table" or type(itemID) ~= "number" then return nil end
  local low = L.TierLows(tiers)
  local q = 0
  local top = {}
  for _, t in ipairs(tiers or {}) do
    local avail = (t.qty or 1) - math.min(t.qty or 1, tonumber(t.own) or 0)
    q = q + avail
    if avail > 0 and #top < 5 and type(t.unit) == "number" and t.unit > 0 then
      table.insert(top, { unit = t.unit, avail = avail })
    end
  end
  local rec = { low = low, q = q, at = now, tiers = #top > 0 and top or nil }
  store[itemID] = rec
  return rec
end

-- Readings older than `days` (14) go.
function L.HousePrune(store, now, days)
  if type(store) ~= "table" or type(now) ~= "number" then return store end
  local cutoff = now - (days or 14) * L.DAY
  for id, rec in pairs(store) do
    if type(rec) ~= "table" or (tonumber(rec.at) or 0) < cutoff then store[id] = nil end
  end
  return store
end

function L.HouseFresh(rec, now, maxAge)
  return type(rec) == "table" and type(rec.at) == "number" and type(now) == "number" and (now - rec.at) <= (maxAge or L.DAY)
end

-- Buy here, sell at the other house. here / there = house readings (both
-- under 24 h). The sale matches there's lowest after its cut and the post
-- deposit; the buy may cost at most that net over 1 + margin (15%); a lot is
-- a quarter of what there lists (at most 20), never off a lone listing, and
-- worth minGain (20s). opts = { now, cut (there's), deposit (per unit there),
-- margin, minGain, minListed (3), lot (20), maxAge }. Returns nil or
-- { max, qty, buy, sellAt, net, gain }.
function L.HouseFlip(here, there, opts)
  opts = opts or {}
  local now = opts.now
  if not (L.HouseFresh(here, now, opts.maxAge) and L.HouseFresh(there, now, opts.maxAge)) then return nil end
  local buy, sell = tonumber(here.low), tonumber(there.low)
  if not (buy and sell and buy > 0 and sell > 0) then return nil end
  local listed = tonumber(there.q) or 0
  if listed < (opts.minListed or 3) then return nil end
  local net = math.floor(sell * (opts.cut or L.AH_CUT)) - math.ceil(tonumber(opts.deposit) or 0)
  local max = math.floor(net / (1 + (opts.margin or 0.15)))
  if max <= 0 or buy > max then return nil end
  local qty = math.min(opts.lot or 20, math.max(1, math.floor(listed / 4)))
  if tonumber(here.q) and here.q > 0 then qty = math.min(qty, here.q) end
  local gain = (net - buy) * qty
  if gain < (opts.minGain or 2000) then return nil end
  return { max = max, qty = qty, buy = buy, sellAt = sell, net = net, gain = gain }
end

-- The item tooltip's Blackwater line: "Blackwater 1g 20s · 1g 2s after 15% · 3h";
-- "Blackwater sold out · 3h". nil without a reading under maxAge (7 days).
function L.BlackwaterLine(rec, now, cut, maxAge)
  if not L.HouseFresh(rec, now, maxAge or 7 * L.DAY) then return nil end
  local age = L.AgeText(now - rec.at)
  if type(rec.low) ~= "number" then return "Blackwater sold out \194\183 " .. age end
  cut = cut or L.BLACKWATER_CUT
  return "Blackwater " .. L.Money(rec.low) .. " \194\183 " .. L.Money(math.floor(rec.low * cut)) .. " after "
    .. math.floor((1 - cut) * 100 + 0.5) .. "% \194\183 " .. age
end

---------------------------------------------------------------------------
-- 0.16.0: fills. Every buy and post is an order: what the press planned
-- against what the house did. The receipts are words for him; the fill log
-- (db.fills) is the audit trail the analyser reads.
---------------------------------------------------------------------------
L.FILL_KEEP = 200      -- fills kept, newest last
L.FILL_DAYS = 30       -- and no older than this
L.POST_WAIT = 5        -- seconds a post waits for the house's acknowledgement

-- The log kept to `keep` rows (the oldest go) and `days`.
function L.FillPrune(fills, now, keep, days)
  if type(fills) ~= "table" then return fills end
  local cutoff = (now or 0) - (days or L.FILL_DAYS) * L.DAY
  for i = #fills, 1, -1 do
    if type(fills[i]) ~= "table" or (fills[i].t or 0) < cutoff then table.remove(fills, i) end
  end
  while #fills > (keep or L.FILL_KEEP) do table.remove(fills, 1) end
  return fills
end

-- One fill appended: { kind = "buy" | "post", id, units, planUnits, planned,
-- paid, ok, call, key, t }. slip = paid - planned (copper; a post's is its
-- deposit). Prunes the log to `keep` rows and `days`. Returns the row.
function L.FillRecord(fills, fill, now, keep, days)
  if type(fills) ~= "table" or type(fill) ~= "table" then return nil end
  local row = {}
  for k, v in pairs(fill) do row[k] = v end
  row.t = now
  local planned, paid = tonumber(row.planned), tonumber(row.paid)
  if planned and paid then row.slip = paid - planned end
  table.insert(fills, row)
  L.FillPrune(fills, now, keep, days)
  return row
end

-- The fills since `fromTime`: how many, how many as planned, the slip summed.
function L.FillSummary(fills, fromTime)
  local s = { n = 0, ok = 0, slip = 0 }
  for _, f in ipairs(fills or {}) do
    if type(f) == "table" and (fromTime == nil or (f.t or 0) >= fromTime) then
      s.n = s.n + 1
      if f.ok then s.ok = s.ok + 1 end
      s.slip = s.slip + (tonumber(f.slip) or 0)
    end
  end
  return s
end

-- The post's receipt: the house's acknowledgement and the deposit the purse
-- paid against the plan. expect = { units, price, deposit }, got = { created
-- (the auction event came), deposit (the purse's drop) }. Returns text, ok:
-- "Posted 20 · 31s", "Posted 20 · 31s · deposit 5s not 4s", "Not posted".
function L.PostReceipt(expect, got)
  local dot = "  \194\183  "
  if not (got and got.created) then return "Not posted", false end
  local units, price = tonumber(expect and expect.units) or 1, tonumber(expect and expect.price)
  local text = "Posted " .. units .. (price and (dot .. L.RoundMoney(price)) or "")
  local planned, paid = tonumber(expect and expect.deposit), tonumber(got.deposit)
  local ok = true
  if planned and paid and math.abs(paid - planned) > math.max(1, math.floor(planned * 0.01)) then
    ok = false
    text = text .. dot .. "deposit " .. L.RoundMoney(paid) .. " not " .. L.RoundMoney(planned)
  end
  return text, ok
end

-- A post's end reaches its call: the newest done post call of the item
-- (act = "post", or an id the sell list made) not yet closed gets `state`
-- ("expired" | "cancelled") stamped with the time and the units back.
-- Returns the outcome or nil.
function L.LinkPostEnd(outcomes, itemID, state, now, qty)
  if type(outcomes) ~= "table" or type(itemID) ~= "number" then return nil end
  local best, bestT
  for callId, o in pairs(outcomes) do
    if type(o) == "table" and o.state == "done" and o.id == itemID and o.sold == nil and o.expired == nil and o.cancelled == nil
        and (o.act == "post" or (type(callId) == "string" and callId:match("^sell:") ~= nil)) then
      local t = o.done or o.t or 0
      if bestT == nil or t > bestT then best, bestT = o, t end
    end
  end
  if best then
    best[state] = now
    if qty then best.back = qty end
  end
  return best
end

-- Thin-cliff / commodity reset detector over live tiers.
-- opts = { level, dailySales, gold, cut, maxSpend, minMargin, minGain, maxWallRatio }.
function L.ResetPlay(tiers, opts)
  opts = opts or {}
  local list = {}
  for _, t in ipairs(tiers or {}) do
    local avail = (t.qty or 1) - math.min(t.qty or 1, tonumber(t.own) or 0)
    if avail > 0 and type(t.unit) == "number" and t.unit > 0 then
      table.insert(list, { unit = t.unit, avail = avail })
    end
  end
  if #list < 2 then return nil end
  local level = tonumber(opts.level)
  local maxWall = level and level > 0 and (level * (opts.maxWallRatio or 1.35)) or nil
  local cut = opts.cut or L.AH_CUT
  local maxUnits = math.max(5, math.floor((tonumber(opts.dailySales) or 10) * 0.5))
  local maxSpend = tonumber(opts.maxSpend) or ((tonumber(opts.gold) or 0) * (opts.resetShare or 0.15))
  local minMargin = opts.minMargin or 0.20
  local minGain = opts.minGain or 5000
  local best
  for i = 2, #list do
    local w = list[i]
    if not maxWall or w.unit <= maxWall then
      -- Wall depth: units at w.unit .. w.unit * 1.05
      local wallQty = 0
      for j = i, #list do
        if list[j].unit <= w.unit * 1.05 then wallQty = wallQty + list[j].avail else break end
      end
      if wallQty >= 5 then
        local buyUnits, buyCost, maxUnit = 0, 0, 0
        for j = 1, i - 1 do
          if list[j].unit < w.unit then
            buyUnits = buyUnits + list[j].avail
            buyCost = buyCost + list[j].avail * list[j].unit
            if list[j].unit > maxUnit then maxUnit = list[j].unit end
          end
        end
        if buyUnits >= 2 and buyUnits <= maxUnits and buyCost > 0 and (maxSpend <= 0 or buyCost <= maxSpend) then
          local net = math.floor(w.unit * cut * buyUnits) - buyCost
          local roi = net / buyCost
          if net >= minGain and roi >= minMargin and (best == nil or net > best.gain) then
            best = { units = buyUnits, cost = buyCost, max = maxUnit, wall = w.unit, gain = net, roi = roi }
          end
        end
      end
    end
  end
  return best
end

-- AH buyout below expected Disenchant value (net after AH cut).
function L.DEFlip(now, deValue, rules)
  rules = rules or L.Rules
  if type(now) ~= "number" or type(deValue) ~= "number" or now <= 0 or deValue <= 0 then return nil end
  local gain = deValue - now
  if gain < (rules.minGain or 500) or deValue < now * (1 + (rules.deMinMargin or 0.25)) then return nil end
  return { now = now, de = deValue, gain = gain, roi = gain / now, score = gain }
end

-- Capital working vs idle gold: { working, total, pct, label }.
function L.CapitalWorking(gold, heldFlips, auctionsValue)
  gold = math.max(0, tonumber(gold) or 0)
  local working = math.max(0, tonumber(auctionsValue) or 0)
  for _, h in ipairs(heldFlips or {}) do
    working = working + (tonumber(h.paid) or 0)
  end
  local total = gold + working
  local pct = total > 0 and math.floor(working / total * 100 + 0.5) or 0
  local label = working > 0 and ("Working " .. L.RoundMoney(working) .. " / " .. L.RoundMoney(total) .. " (" .. pct .. "%)")
    or ("Idle " .. L.RoundMoney(gold))
  return { working = working, total = total, pct = pct, label = label }
end

return L
