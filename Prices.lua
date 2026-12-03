-- The one price source layer. Everything else asks here: Usual, Now,
-- History, Sells, Vendor. Sources, freshest wins per value:
--   Auctionator (always; the only one needed), the hourly data addon
--   TenMinuteGoblinData (optional, under 3 h old), TSM (optional, sale rate).
-- Loads in plain lua5.1 with fake globals: tests\test_prices.lua.
TenMinuteGoblin = TenMinuteGoblin or {}
local L = TenMinuteGoblin.Logic
local P = {}
TenMinuteGoblin.Prices = P

P.ID = "TenMinuteGoblin" -- Auctionator API callerID
local timeFn = time or os.time
local SCAN_DAY_0 -- Auctionator's day zero (2020-01-01 local)

-- Hooks the game side fills in; defaults work without the game.
P.env = {
  time = function() return timeFn() end,
  auctionator = function() return rawget(_G, "Auctionator") end,
  data = function() return rawget(_G, "TenMinuteGoblinData") end,
  tsm = function() return rawget(_G, "TSM_API") end,
  savedVars = function() return rawget(_G, "AUCTIONATOR_SAVEDVARS") end,
  ahOpen = function() return false end,
  sales = function() return nil end,        -- own sales: { [itemID] = { c, m, last, price } }
  sellPrice = function() return nil end,    -- vendor sell price of an item (GetItemInfo)
  vendorCost = function() return nil end,   -- a merchant's real unit price he saw (captures)
  -- the live listings read at the house (any search: his, Auctionator's, ours):
  -- tier(itemID) -> nil (no reading) or { low = lowest unit (nil when sold out), at = when }
  tier = function() return nil end,
  -- a fresh live tier list (the Craft page walks it for a batch), or nil
  freshTiers = function() return nil end,
}

local function call(fn, ...)
  if type(fn) ~= "function" then return nil end
  local ok, a, b = pcall(fn, ...)
  if ok then return a, b end
  return nil
end

---------------------------------------------------------------------------
-- Days
---------------------------------------------------------------------------

function P.DayZero()
  if SCAN_DAY_0 == nil then
    local A = P.env.auctionator()
    SCAN_DAY_0 = A and A.Constants and A.Constants.SCAN_DAY_0
      or timeFn({ year = 2020, month = 1, day = 1, hour = 0 })
  end
  return SCAN_DAY_0
end

-- Auctionator's day number for a time (today by default).
function P.Day(t)
  return math.floor(((t or P.env.time()) - P.DayZero()) / L.DAY)
end

---------------------------------------------------------------------------
-- Auctionator
---------------------------------------------------------------------------

-- The realm's raw table: { [key] = { l = {}, h = {}, a = {}, m = n } }.
function P.DB()
  local A = P.env.auctionator()
  local db = A and A.Database and A.Database.db
  return type(db) == "table" and db or nil
end

function P.Key(itemID)
  if type(itemID) == "string" then return itemID end
  if type(itemID) == "number" then return tostring(itemID) end
  return nil
end

-- itemID of a key: "3860" -> 3860, "gr:3860:of the Monkey" -> 3860, "p:1" -> nil
function P.KeyItem(key)
  if type(key) == "number" then return key end
  if type(key) ~= "string" then return nil end
  local gr = key:match("^gr:(%d+):")
  if gr then return tonumber(gr) end
  if key:match("^%d+$") then return tonumber(key) end
  return nil
end

-- The suffix label of a random-suffix key: "of the Monkey" or nil.
function P.KeySuffix(key)
  return type(key) == "string" and key:match("^gr:%d+:(.+)$") or nil
end

-- Price history rows for L.Stats, from the raw entry.
function P.History(key)
  local db = P.DB()
  local entry = db and db[P.Key(key)]
  if type(entry) ~= "table" or type(entry.h) ~= "table" then
    return nil
  end
  local rows = {}
  for day, high in pairs(entry.h) do
    local d = tonumber(day)
    if d and type(high) == "number" then
      local low = entry.l and entry.l[day]
      table.insert(rows, { day = d, min = (type(low) == "number") and low or high, max = high,
        qty = entry.a and entry.a[day] })
    end
  end
  return rows
end

-- Cache of stats per key. When prices change (P.Invalidate) an entry is
-- checked, not dropped: a search writes a handful of items, and rebuilding
-- all 30 000 cost ~0.7 s and 70 MB of garbage on every Auctionator update.
-- The check sums what P.History reads (every day's high, low and quantity),
-- so any write to the item's history recomputes it.
local statsCache, statsSig, statsAt, statsDay = {}, {}, {}, nil
local statsEpoch = 0
local walk -- the whole-database walk (days seen per item count, newest day), until prices change

function P.Invalidate()
  statsEpoch = statsEpoch + 1
  walk = nil
  P.scanDays = nil
  P.lastScan = nil
end

-- The item's history in five numbers (no garbage): days, then the sums of
-- day numbers, highs, lows and quantities. -1 with no history.
local function HistorySig(key)
  local db = P.DB()
  local entry = db and db[key]
  if type(entry) ~= "table" or type(entry.h) ~= "table" then return -1, 0, 0, 0, 0 end
  local l, a = type(entry.l) == "table" and entry.l or nil, type(entry.a) == "table" and entry.a or nil
  local n, sd, sh, sl, sa = 0, 0, 0, 0, 0
  for day, high in pairs(entry.h) do
    n = n + 1
    sd = sd + (tonumber(day) or 0)
    if type(high) == "number" then sh = sh + high end
    local low = l and l[day]
    if type(low) == "number" then sl = sl + low end
    local qty = a and a[day]
    if type(qty) == "number" then sa = sa + qty end
  end
  return n, sd, sh, sl, sa
end

function P.Stats(key)
  key = P.Key(key)
  if key == nil then return nil end
  local today = P.Day()
  if statsDay ~= today then
    statsCache, statsSig, statsAt, statsDay = {}, {}, {}, today
  end
  local cached = statsCache[key]
  if cached ~= nil then
    if statsAt[key] == statsEpoch then return cached or nil end
    -- prices were written since: still good unless this item's history moved
    local sig = statsSig[key]
    local n, sd, sh, sl, sa = HistorySig(key)
    if sig and sig[1] == n and sig[2] == sd and sig[3] == sh and sig[4] == sl and sig[5] == sa then
      statsAt[key] = statsEpoch
      return cached or nil
    end
  end
  local stats = L.Stats(P.History(key), today)
  statsCache[key] = stats or false
  statsSig[key] = { HistorySig(key) }
  statsAt[key] = statsEpoch
  return stats
end

-- One walk over the database for P.ScanDays and P.LastScan (each walked it
-- alone, ~75 ms apiece after every price update): items seen per day, the
-- newest day. nil without a database.
local function Walk()
  if walk then return walk end
  local db = P.DB()
  if not db then return nil end
  local counts, newest = {}, nil
  for _, entry in pairs(db) do
    if type(entry) == "table" and type(entry.h) == "table" then
      for day in pairs(entry.h) do
        counts[day] = (counts[day] or 0) + 1
      end
    end
  end
  for day in pairs(counts) do
    local d = tonumber(day)
    if d and (newest == nil or d > newest) then newest = d end
  end
  walk = { counts = counts, newest = newest }
  return walk
end

-- Days inside the history window on which the auction house was really
-- scanned (at least 500 items seen): the window for "does it sell".
P.SCAN_DAY_ITEMS = 500
function P.ScanDays()
  if P.scanDays then return P.scanDays end
  local w = Walk()
  if not w then return 0 end
  local today = P.Day()
  local n = 0
  for day, count in pairs(w.counts) do
    local d = tonumber(day)
    if d and count >= P.SCAN_DAY_ITEMS and d > today - 21 then
      n = n + 1
    end
  end
  P.scanDays = n
  return n
end

-- Auctionator wrote prices just now (its DB update callback, after a full
-- scan or any Shopping search): live is this fresh from here on. Every item
-- whose minimum moved since the last look gets a live stamp of its own, so a
-- single search makes that one item "now" without touching the rest.
local seenMin = {}   -- key -> the minimum last seen
local liveStamp = {} -- key -> when its minimum last moved
local primed = false
function P.Touch(t)
  t = t or P.env.time()
  P.liveAt = t
  P.lastScan = nil
  walk = nil
  local db = P.DB()
  if not db then return 0 end
  local moved = 0
  for key, entry in pairs(db) do
    if type(entry) == "table" and type(entry.m) == "number" then
      if primed and seenMin[key] ~= entry.m then
        liveStamp[key] = t
        moved = moved + 1
      end
      seenMin[key] = entry.m
    end
  end
  primed = true
  return moved
end

-- When this item's live minimum was last written: its own stamp, else the
-- scan time when it was seen today, else nil.
function P.LiveAt(key)
  key = P.Key(key)
  if liveStamp[key] then return liveStamp[key] end
  local stats = P.Stats(key)
  if stats and stats.age == 0 then return P.LastScan() end
  return nil
end

-- Test and reset hook.
function P.ResetLive()
  seenMin, liveStamp, primed = {}, {}, false
  P.liveAt = nil
end

-- When Auctionator last scanned: the newest of the replicate scan time, a
-- price update seen this session and the newest day in the database
-- (midnight). nil when it never did.
function P.LastScan()
  if P.lastScan ~= nil then return P.lastScan or nil end
  local saved = P.env.savedVars()
  local t = type(saved) == "table" and saved.TimeOfLastReplicateScan
  t = type(t) == "number" and t or nil
  local w = Walk()
  local newest = w and w.newest
  if newest then
    local midnight = newest * L.DAY + P.DayZero()
    if t == nil or midnight > t then t = midnight end
  end
  if type(P.liveAt) == "number" and (t == nil or P.liveAt > t) then t = P.liveAt end
  P.lastScan = t or false
  return t
end

function P.VendorCost(itemID)
  local seen = P.env.vendorCost(itemID)
  if type(seen) == "number" and seen > 0 then return seen end
  local A = P.env.auctionator()
  local api = A and A.API and A.API.v1
  if type(itemID) ~= "number" or not api then return nil end
  local price = call(api.GetVendorPriceByItemID, P.ID, itemID)
  return type(price) == "number" and price > 0 and price or nil
end

---------------------------------------------------------------------------
-- The data addon and TSM
---------------------------------------------------------------------------

-- Read once per data table (the scan asks thousands of times); only the age
-- moves.
local dataCache, dataRaw, dataItems
function P.Data()
  local raw = P.env.data()
  if type(raw) ~= "table" then
    dataCache = nil
    return nil
  end
  local now = P.env.time()
  if not dataCache or dataRaw ~= raw or dataItems ~= raw.items or dataCache.updated ~= raw.updated then
    dataCache, dataRaw, dataItems = L.ReadData(raw, now), raw, raw.items
    if not dataCache then return nil end
  end
  local age = math.max(0, now - dataCache.updated)
  dataCache.age, dataCache.fresh = age, age < L.FRESH
  return dataCache
end

function P.DataItem(itemID)
  local data = P.Data()
  local items = data and data.items
  local item = items and (items[itemID] or (type(itemID) == "number" and items[tostring(itemID)]))
  return type(item) == "table" and item or nil, data
end

-- TSM market value and sale rate (fraction), or nils. Unverified against a
-- running TSM: guarded, never relied on.
function P.TSM(itemID)
  local api = P.env.tsm()
  if type(api) ~= "table" or type(itemID) ~= "number" then return nil, nil end
  local key = "i:" .. itemID
  local market = call(api.GetCustomPriceValue, "dbmarket", key)
  local rate = call(api.GetCustomPriceValue, "dbregionsalerate", key)
  if type(rate) == "number" and rate > 1 then rate = rate / 1000 end
  return type(market) == "number" and market > 0 and market or nil, type(rate) == "number" and rate or nil
end

---------------------------------------------------------------------------
-- Which source wins
---------------------------------------------------------------------------

-- "auctionator" | "data" | nil, with the winner's age in seconds. Live wins
-- while the auction house is open or when its scan is newer; the data
-- addon wins when fresher.
function P.Source()
  local now = P.env.time()
  local live = P.LastScan()
  local data = P.Data()
  local candidates = {}
  if live then table.insert(candidates, { name = "auctionator", updated = live }) end
  if data and data.fresh then table.insert(candidates, { name = "data", updated = data.updated }) end
  if P.env.ahOpen() and live then
    return "auctionator", now - live
  end
  local best = L.Freshest(candidates)
  if not best then
    return nil, nil
  end
  return best.name, math.max(0, now - best.updated)
end

-- "Prices 1h" | "Scan first"
function P.SourceText()
  local source, age = P.Source()
  if not source then
    return "Scan first"
  end
  return "Prices " .. L.AgeText(age)
end

---------------------------------------------------------------------------
-- Prices
---------------------------------------------------------------------------

function P.Usual(key)
  local source = P.Source()
  local stats = P.Stats(key)
  local item = P.DataItem(P.KeyItem(key) or key)
  if source == "data" and item and type(item.usual) == "number" then
    return item.usual
  end
  if stats then return stats.usual end
  if item and type(item.usual) == "number" then return item.usual end
  local market = P.TSM(P.KeyItem(key))
  return market
end

-- Today's minimum: the newer of Auctionator's live minimum (stamped per
-- item) and the data addon's now. Returns now, source ("live" | "data"),
-- when it was written. A minimum from days ago is not "now" (nil, old).
function P.Now(key)
  local item, data = P.DataItem(P.KeyItem(key) or key)
  local dataNow = item and type(item.now) == "number" and item.now or nil
  local dataAt = dataNow and data and data.updated or nil
  -- the live listings read at the house beat both when newer (a plain item
  -- key only: a suffixed green is its own market); sold out is no price
  local plain = P.Key(key)
  local plainID = plain and plain:match("^%d+$") and tonumber(plain) or nil
  if plainID then
    local reading = call(P.env.tier, plainID)
    local at = type(reading) == "table" and reading.at or nil
    if type(at) == "number" and at >= (dataAt or 0) and at >= (P.LiveAt(plain) or 0) then
      local low = reading.low
      if type(low) == "number" and low > 0 then return low, "live", at end
      return nil
    end
  end
  local db = P.DB()
  local entry = db and db[P.Key(key)]
  local liveNow, liveAt
  if type(entry) == "table" and type(entry.m) == "number" then
    local stats = P.Stats(key)
    if stats and stats.age ~= nil and stats.age > L.Rules.maxAge then
      if dataNow then return dataNow, "data", dataAt end
      return nil, entry.m
    end
    liveNow, liveAt = entry.m, P.LiveAt(key) or 0
  end
  if liveNow and (not dataNow or P.env.ahOpen() or (liveAt or 0) >= (dataAt or 0)) then
    return liveNow, "live", liveAt
  end
  if dataNow then return dataNow, "data", dataAt end
  return nil
end

-- The analyser's level (or anchor) for an item: its robust usual.
function P.Level(key)
  local item = P.DataItem(P.KeyItem(key) or key)
  local level = item and tonumber(item.level or item.anchor)
  return level and level > 0 and level or nil
end

-- Own sales evidence for L.Sells.
function P.Own(itemID)
  local sales = P.env.sales()
  local entry = type(sales) == "table" and type(itemID) == "number" and sales[itemID]
  local count, recent = L.SalesSummary(entry, P.env.time())
  return recent and count or 0
end

-- level ("fast" | "slow" | nil), confidence ("known" | "likely" | "unknown")
-- (one evidence table, refilled: the deal scan asks for 30 000 items; L.Sells keeps none of it)
local sellsExtra = {}
function P.Sells(key)
  local itemID = P.KeyItem(key)
  local item = P.DataItem(itemID or key)
  local _, rate = P.TSM(itemID)
  local extra = sellsExtra
  extra.own = P.Own(itemID)
  extra.sold = item and item.sold or nil
  extra.sells = item and item.sells or nil
  extra.rate = rate
  extra.windowDays = P.ScanDays()
  return L.Sells(P.Stats(key), extra)
end

-- Everything L.RecipeProfit and the merchant rules ask about one item.
function P.Price(itemID)
  local key = P.Key(itemID)
  if not key then return nil end
  local level = P.Sells(key)
  local now, source, at = P.Now(key)
  local id = P.KeyItem(key)
  local item = P.DataItem(id or key)
  local raw = P.env.data()
  local verdicts = type(raw) == "table" and type(raw.rules) == "table" and type(raw.rules.itemVerdicts) == "table" and raw.rules.itemVerdicts or nil
  local verdict = verdicts and (verdicts[id] or verdicts[tostring(id)]) or nil
  verdict = type(verdict) == "table" and verdict or {}
  local tsm = item and type(item.tsm) == "table" and item.tsm or {}
  local stats = P.Stats(key)
  return {
    -- the analyser's craft signals (rules.itemVerdicts, the item, its region figures)
    nocraft = (verdict.nocraft or (item and item.nocraft)) and true or nil,
    craftMinLow = tonumber(verdict.craftMinLow or (item and item.craftMinLow)),
    regionSale = tonumber(item and item.regionSale or tsm.regionSale),
    regionSold = tonumber(item and item.regionSold or tsm.regionSold),
    -- how deep the house is: the median listed quantity, and a fresh live tier
    listed = stats and stats.qty and stats.qty > 0 and stats.qty or nil,
    tiers = call(P.env.freshTiers, id),
    ah = P.Usual(key),
    now = now,
    nowSource = source,
    liveAt = source == "live" and at or nil,
    at = at,
    level = P.Level(key),
    anchor = item and tonumber(item.anchor) or nil,
    speed = item and item.speed or nil,
    perDay = item and (tonumber(item.perDay) or (tonumber(item.sold) and item.sold / 7)) or nil,
    vendor = P.VendorCost(P.KeyItem(key)),
    sells = level,
    sellPrice = P.env.sellPrice(P.KeyItem(key)),
  }
end

-- Every key with data, for the deal scan: Auctionator's keys, then data
-- addon items Auctionator never saw.
function P.Keys()
  local keys, seen = {}, {}
  local db = P.DB()
  if db then
    for key, entry in pairs(db) do
      if type(entry) == "table" and type(entry.h) == "table" and type(key) == "string" and not key:match("^p:") then
        table.insert(keys, key)
        seen[key] = true
      end
    end
  end
  local data = P.Data()
  if data then
    for id in pairs(data.items) do
      local key = P.Key(id)
      if key and not seen[key] then table.insert(keys, key) end
    end
  end
  return keys
end

return P
