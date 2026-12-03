-- lua5.1 tests\test_prices.lua [addon folder]
-- The price layer with fake Auctionator, data addon and TSM globals.
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
dofile(folder .. "/Prices.lua")
local L, P = TenMinuteGoblin.Logic, TenMinuteGoblin.Prices
local fails = 0
local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- A fake world -------------------------------------------------------------
local dayZero = os.time({ year = 2020, month = 1, day = 1, hour = 0 })
local today = 2518
local now = dayZero + today * 86400 + 3600 * 10 -- 10:00 on day 2518
local db = {}
local function entry(key, rows, m)
  local e = { l = {}, h = {}, a = {}, m = m }
  for _, r in ipairs(rows) do
    e.h[tostring(r[1])] = r[3] or r[2]
    if r[3] and r[3] ~= r[2] then e.l[tostring(r[1])] = r[2] end
    e.a[tostring(r[1])] = r[4]
  end
  db[key] = e
end
-- Mithril Bar: steady, many listed
entry("3860", { { 2507, 700, 900, 448 }, { 2508, 699, 749, 305 }, { 2509, 1750, 1750, 249 }, { 2510, 1499, 1650, 963 },
  { 2511, 1370, 1370, 1116 }, { 2514, 2300, 2300, 1658 }, { 2515, 1300, 1300, 1794 }, { 2516, 1450, 1450, 410 },
  { 2517, 1199, 1699, 589 }, { 2518, 1395, 1395, 558 } }, 1395)
-- Stale: last seen 3 days ago
entry("7966", { { 2510, 1500, 1500, 30 }, { 2515, 1500, 1500, 30 } }, 600)
-- A green with a suffix
entry("gr:15417:of the Monkey", { { 2517, 6297, 6297, 3 }, { 2518, 6297, 6297, 3 } }, 6297)
-- 600 filler items so the two scan days count
for i = 1, 600 do entry("f" .. i, { { 2517, 100, 100, 1 }, { 2518, 100, 100, 1 } }, 100) end
db.version = 2

Auctionator = {
  Constants = { SCAN_DAY_0 = dayZero },
  Database = { db = db },
  API = { v1 = { GetVendorPriceByItemID = function(caller, id)
    eq(caller, "TenMinuteGoblin", "caller id passed")
    if id == 3466 then return 400 end
  end } },
}
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = now - 3600 }
local sales = { [3860] = { c = 3, m = 2, last = now - 86400, price = 1400 } }
local ahOpen = false
P.env.time = function() return now end
P.env.ahOpen = function() return ahOpen end
P.env.sales = function() return sales end
P.env.sellPrice = function(id) if id == 3860 then return 350 end end

-- Days and keys
eq(P.Day(), today, "today's day number")
eq(P.Key(3860), "3860", "numeric key"); eq(P.Key("gr:1:x"), "gr:1:x", "string key"); eq(P.Key(nil), nil, "nil key")
eq(P.KeyItem("3860"), 3860, "item of a key"); eq(P.KeyItem("gr:15417:of the Monkey"), 15417, "item of a green key")
eq(P.KeyItem("p:12"), nil, "pet key has no item"); eq(P.KeyItem(3860), 3860, "number stays"); eq(P.KeySuffix("gr:15417:of the Monkey"), "of the Monkey", "suffix label")

-- Auctionator alone
eq(P.Source(), "auctionator", "auctionator is the source")
eq(P.SourceText(), "Prices 1h", "source text")
local stats = P.Stats(3860)
eq(stats.days, 10, "history read"); eq(stats.lastQty, 558, "quantity read"); eq(stats.low, 699, "low from l")
eq(P.Usual(3860), 1382.5, "usual is the median of daily minimums")
eq(P.Now(3860), 1395, "now from m")
local n, old = P.Now(7966)
eq(n, nil, "stale now is nil"); eq(old, 600, "stale old price still told")
eq(P.Usual("gr:15417:of the Monkey"), 6297, "green usual")
eq(P.ScanDays(), 2, "two real scan days (filler threshold)")
eq(P.LastScan(), now - 3600, "last scan from saved vars")
local level, conf = P.Sells(3860)
eq(level, "fast", "own sales make it fast"); eq(conf, "known", "own sales are known")
level, conf = P.Sells(7966)
eq(level, nil, "no evidence"); eq(conf, "unknown", "unknown")
eq(P.VendorCost(3466), 400, "vendor cost from the cache"); eq(P.VendorCost(1), nil, "no vendor cost")
local price = P.Price(3860)
eq(price.ah, 1382.5, "price ah"); eq(price.now, 1395, "price now"); eq(price.sells, "fast", "price sells"); eq(price.sellPrice, 350, "price sell price")
eq(P.Price(nil), nil, "price nil")
local keys = P.Keys()
eq(#keys, 603, "keys: items, no version row")

-- No scan at all
Auctionator.Database.db = {}
AUCTIONATOR_SAVEDVARS = {}
P.Invalidate()
eq(P.Source(), nil, "no source")
eq(P.SourceText(), "Scan first", "scan first")
eq(P.LastScan(), nil, "never scanned")
Auctionator.Database.db = db
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = now - 3600 }
P.Invalidate()

-- Last scan from the database when the saved time is missing
AUCTIONATOR_SAVEDVARS = {}
P.Invalidate()
eq(P.LastScan(), dayZero + 2518 * 86400, "newest day as the scan time")
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = now - 3600 }
P.Invalidate()

-- The data addon, fresher than the scan
TenMinuteGoblinData = {
  version = 1, updated = now - 600, source = "api",
  items = { [3860] = { usual = 1500, now = 1300, sold = 40, sells = "fast" }, [2772] = { usual = 335, now = 300, sold = 0 } },
  advice = { buy = { { id = 3860, why = "Cheap", gain = 100 } } },
}
P.Invalidate()
eq(P.Source(), "data", "fresher data wins")
eq(P.SourceText(), "Prices 10m", "data age shown")
eq(P.Usual(3860), 1500, "usual from data"); eq(P.Now(3860), 1300, "now from data")
eq(P.Usual(2772), 335, "data-only item usual"); eq(P.Now(2772), 300, "data-only item now")
level, conf = P.Sells(2772)
eq(level, nil, "data says it does not sell"); eq(conf, "known", "known from data")
eq(#P.Keys(), 604, "data-only key added")
ahOpen = true
eq(P.Source(), "auctionator", "AH open: live wins")
eq(P.Usual(3860), 1382.5, "AH open: live usual"); eq(P.Now(3860), 1395, "AH open: live now")
ahOpen = false
-- A scan this session beats data from before it, even without a replicate scan time
TenMinuteGoblinData.updated = now - 600
AUCTIONATOR_SAVEDVARS = {}
P.Invalidate()
eq(P.Source(), "data", "data beats a midnight-old database")
P.Touch(now - 60)
eq(P.LastScan(), now - 60, "a live update is the scan time")
eq(P.Source(), "auctionator", "live update beats older data")
eq(P.SourceText(), "Prices 1m", "live age shown")
P.liveAt = nil
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = now - 3600 }
P.Invalidate()
-- Old data loses
TenMinuteGoblinData.updated = now - 4 * 3600
P.Invalidate()
eq(P.Source(), "auctionator", "old data loses")
eq(P.Usual(3860), 1382.5, "old data: live usual")
-- The data read is cached per table, the age moves
local d1 = P.Data()
eq(P.Data(), d1, "data read cached")
eq(d1.age, 4 * 3600, "data age")
TenMinuteGoblinData.updated = now - 300
eq(P.Data() ~= d1, true, "a new stamp is read again")
eq(P.Data().fresh, true, "fresh again")
TenMinuteGoblinData = nil
P.Invalidate()
eq(P.Data(), nil, "no data addon")

-- TSM, when nothing else knows the item
TSM_API = { GetCustomPriceValue = function(kind, key)
  if key == "i:5000" and kind == "dbmarket" then return 9000 end
  if key == "i:5000" and kind == "dbregionsalerate" then return 420 end -- 0.42 scaled
end }
eq(P.Usual(5000), 9000, "tsm market as the last resort")
level, conf = P.Sells(5000)
eq(level, "fast", "tsm sale rate"); eq(conf, "known", "tsm is known")
TSM_API = nil
eq(P.Usual(5000), nil, "nothing known")

-- 0.3.6: live minimums per item beat the data addon's now once they move
TenMinuteGoblinData = {
  version = 1, updated = now - 600, source = "api",
  items = { [3860] = { usual = 1500, now = 1300, sells = "fast", level = 1450 }, [2772] = { usual = 335, now = 300, sold = 3 } },
  advice = {},
}
P.Invalidate(); P.ResetLive()
ahOpen = false
AUCTIONATOR_SAVEDVARS = { TimeOfLastReplicateScan = now - 3600 }
local n1, s1 = P.Now(3860)
eq(n1, 1300, "data's now is newer than the hour-old scan"); eq(s1, "data", "data source")
eq(P.Touch(now - 3000), 0, "the first look only primes the minimums")
-- a Shopping search writes Mithril Bar at 14s50 a minute later
db["3860"].m = 1450
local moved = P.Touch(now - 60)
eq(moved, 1, "one item moved")
P.Invalidate()
local n2, s2, at2 = P.Now(3860)
eq(n2, 1450, "the live minimum wins"); eq(s2, "live", "live source"); eq(at2, now - 60, "stamped when it moved")
eq(P.LiveAt(3860), now - 60, "live stamp per item")
eq(P.Now(2772), 300, "an item that did not move keeps the data's newer now")
eq(P.Level(3860), 1450, "the analyser's level"); eq(P.Level(2772), nil, "no level")
local price = P.Price(3860)
eq(price.now, 1450, "price now live"); eq(price.liveAt, now - 60, "price live stamp"); eq(price.level, 1450, "price level")
TenMinuteGoblinData.updated = now - 30 -- the hourly file is newer than the search
P.Invalidate()
eq(P.Now(3860), 1300, "AH closed: the newer data now wins")
ahOpen = true
eq(P.Now(3860), 1450, "AH open: live even when the data's now is newer")
ahOpen = false
TenMinuteGoblinData = nil
P.Invalidate(); P.ResetLive()
db["3860"].m = 1395

-- The live listings read at the house (any search) beat Auctionator when newer
local readings = {}
P.env.tier = function(id) return readings[id] end
eq(P.Now(3860), 1395, "no reading: Auctionator")
readings[3860] = { low = 1200, at = now }
local tn, ts, tat = P.Now(3860)
eq(tn, 1200, "a reading's lowest"); eq(ts, "live", "is live"); eq(tat, now, "stamped")
eq(P.Now("3860"), 1200, "by its key too")
readings[3860] = { at = now }
eq(P.Now(3860), nil, "sold out: no price now")
readings[3860] = { low = 1200, at = now - 10 * 86400 }
eq(P.Now(3860), 1395, "an older reading loses to the scan")
P.env.tier = function() return nil end

-- 0.14.0: the Craft page reads the analyser's craft signals and the house's depth
TenMinuteGoblinData = { version = 1, updated = now - 600, rules = { itemVerdicts = { [250534] = { nocraft = true }, [2870] = { craftMinLow = 14500 } } },
  items = { [250534] = { level = 28966, tsm = { regionSale = 0.29, regionSold = 0.9 } } }, advice = {} }
local boots = P.Price(250534)
eq(boots.nocraft, true, "itemVerdicts nocraft"); eq(boots.regionSale, 0.29, "the region sale rate from tsm"); eq(boots.regionSold, 0.9, "region sold a day")
eq(P.Price(2870).craftMinLow, 14500, "craftMinLow"); eq(P.Price(3860).nocraft, nil, "no verdict, no block")
eq(P.Price(3860).listed, P.Stats(3860).qty, "the median listed quantity for the depth markup")
P.env.freshTiers = function(id) if id == 3860 then return { { unit = 1300, qty = 5 } } end end
eq(P.Price(3860).tiers[1].unit, 1300, "a fresh live tier rides along"); eq(P.Price(2870).tiers, nil, "none for the rest")
P.env.freshTiers = function() return nil end
TenMinuteGoblinData = nil

-- Stats survive a price update unless the item's own history moved
P.Invalidate()
local mithril, stale = P.Stats(3860), P.Stats(7966)
P.Invalidate()
eq(P.Stats(3860), mithril, "untouched history: the same stats")
db["3860"].h["2518"] = 1500; db["3860"].a["2518"] = 300 -- a search today: a new high and quantity
eq(P.Stats(3860), mithril, "no update yet: cached")
P.Invalidate()
local fresh = P.Stats(3860)
eq(fresh ~= mithril, true, "a written high: recomputed"); eq(fresh.lastQty, 300, "the new quantity read")
eq(P.Stats(7966), stale, "the other item kept")
db["7966"].l["2515"] = 1400; P.Invalidate()
eq(P.Stats(7966).low, 1400, "a written low: recomputed")
eq(P.Stats("new"), nil, "no history")
entry("new", { { 2518, 900, 900, 2 } }, 900); P.Invalidate()
eq(P.Stats("new").usual, 900, "an item new to the database: read")
db["new"] = nil; P.Invalidate()
eq(P.Stats("new"), nil, "an item gone: nil again")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
