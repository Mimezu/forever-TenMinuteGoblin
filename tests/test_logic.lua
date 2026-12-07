-- lua5.1 tests\test_logic.lua [addon folder]
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
local L = TenMinuteGoblin.Logic
local fails = 0

local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end
local function near(a, b, msg)
  if type(a) ~= "number" or math.abs(a - b) > 0.5 then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- Money ------------------------------------------------------------------
eq(L.Money(123456), "12g 34s", "gold and silver")
eq(L.Money(120000), "12g", "gold only")
eq(L.Money(1234), "12s 34c", "silver and copper")
eq(L.Money(1200), "12s", "silver only")
eq(L.Money(5), "5c", "copper")
eq(L.Money(0), "0c", "zero")
eq(L.Money(-350), "-3s 50c", "negative")
eq(L.Money(nil), "?", "nil money")
eq(L.Money(1395), "13s 95c", "mithril bar")
eq(L.Gain(2000), "+20s", "gain plus")
eq(L.Gain(-50), "-50c", "gain minus")
eq(L.MoneyColor(100):find("|cffc7c7cf1s|r", 1, true) ~= nil, true, "silver colour")
eq(L.AgeText(30), "now", "age now")
eq(L.AgeText(2400), "40m", "age minutes")
eq(L.AgeText(7300), "2h", "age hours")
eq(L.AgeText(2 * 86400 + 5), "2d", "age days")
eq(L.AgeText(nil), "?", "age nil")

-- Median / Stats -----------------------------------------------------------
eq(L.Median({ 3, 1, 2 }), 2, "median odd")
eq(L.Median({ 4, 1, 2, 3 }), 2.5, "median even")
eq(L.Median({}), nil, "median empty")

-- Mithril Bar from the real database (day:min/qty)
local mithril = {
  { day = 2503, min = 1500, qty = 2 }, { day = 2504, min = 2000, qty = 242 }, { day = 2507, min = 700, qty = 448 },
  { day = 2508, min = 699, qty = 305 }, { day = 2509, min = 1750, qty = 249 }, { day = 2510, min = 1499, qty = 963 },
  { day = 2511, min = 1370, qty = 1116 }, { day = 2514, min = 2300, qty = 1658 }, { day = 2515, min = 1300, qty = 1794 },
  { day = 2516, min = 1450, qty = 410 }, { day = 2517, min = 1199, qty = 589 }, { day = 2518, min = 1395, qty = 558 },
}
local s = L.Stats(mithril, 2518)
eq(s.days, 12, "stats days")
near(s.usual, 1422.5, "stats usual is the median of daily minimums")
eq(s.low, 699, "stats low"); eq(s.high, 2300, "stats high")
eq(s.age, 0, "stats age today")
eq(s.lastMin, 1395, "stats last min")
eq(s.qty >= 400, true, "stats median qty")
eq(s.turnover >= 2, true, "stats turnover seen (qty drops while price holds)")
eq(L.Stats({}, 1), nil, "stats empty")
eq(L.Stats({ { day = 1, min = 0 } }, 1), nil, "stats zero prices dropped")
eq(L.Stats(nil, 1), nil, "stats nil")

-- Sells -------------------------------------------------------------------
local level, conf = L.Sells(s, { windowDays = 12 })
eq(level, "fast", "mithril sells fast (likely)"); eq(conf, "likely", "proxy confidence")
level, conf = L.Sells(s, { windowDays = 21 })
eq(level, "slow", "same history over a longer scanned window: slow")
level, conf = L.Sells(nil, { own = 3 })
eq(level, "fast", "own sales fast"); eq(conf, "known", "own sales known")
level, conf = L.Sells(nil, { own = 1 })
eq(level, "slow", "one own sale slow")
level, conf = L.Sells(nil, { sold = 0 })
eq(level, nil, "known zero sales"); eq(conf, "known", "known zero confidence")
level = L.Sells(nil, { sold = 7 }); eq(level, "fast", "data sold fast")
level = L.Sells(nil, { sells = "slow" }); eq(level, "slow", "data sells word")
level = L.Sells(nil, { rate = 0.5 }); eq(level, "fast", "tsm rate fast")
level = L.Sells(nil, { rate = 0.1 }); eq(level, "slow", "tsm rate slow")
level, conf = L.Sells(nil, {}); eq(level, nil, "nothing known"); eq(conf, "unknown", "unknown confidence")
local thin = L.Stats({ { day = 1, min = 100, qty = 1 }, { day = 2, min = 100, qty = 1 } }, 2)
level, conf = L.Sells(thin, {}); eq(level, nil, "two quiet days: unknown"); eq(conf, "unknown", "two quiet days confidence")
eq(L.SellsWord("fast"), "Fast", "sells word fast"); eq(L.SellsWord(nil), "?", "sells word unknown")
eq(L.SellWeight("fast"), 1, "weight fast"); eq(L.SellWeight("slow"), 0.5, "weight slow"); eq(L.SellWeight(nil), 0.2, "weight unknown")

-- Deals -------------------------------------------------------------------
-- Noise: a lone listing with a one-off high usual price
local lone = L.Stats({ { day = 2510, min = 50000, qty = 1 }, { day = 2518, min = 5000, qty = 1 } }, 2518)
eq(L.Deal(lone, 5000, nil), nil, "lone listing is not a deal (days and qty)")
-- Noise: seen many days but always one listing
local single = {}
for d = 2510, 2518 do single[#single + 1] = { day = d, min = 10000, qty = 1 } end
eq(L.Deal(L.Stats(single, 2518), 3000, nil), nil, "single listings never count")
-- Noise: stale (last seen 3 days ago)
local stale = {}
for d = 2505, 2515 do stale[#stale + 1] = { day = d, min = 10000, qty = 20 } end
eq(L.Deal(L.Stats(stale, 2518), 3000, nil), nil, "stale price is not a deal")
-- Noise: small gain in copper
local cheap = {}
for d = 2510, 2518 do cheap[#cheap + 1] = { day = d, min = 300, qty = 50 } end
eq(L.Deal(L.Stats(cheap, 2518), 100, "fast"), nil, "tiny gain is not a deal")
-- Noise: 8s gain per unit but only 1-2 listed: the lot is too small
local few = {}
for d = 2510, 2518 do few[#few + 1] = { day = d, min = 2000, qty = 2 } end
eq(L.Deal(L.Stats(few, 2518), 1000, "fast"), nil, "small lot is not a deal")
-- Noise: only 20% under usual
eq(L.Deal(s, 1150, "fast"), nil, "20% off is not a deal")
-- Noise: a rare item whose few daily minimums swing wildly (28g today, 50g median)
local swing = L.Stats({ { day = 2510, min = 2000000, qty = 3 }, { day = 2511, min = 6000000, qty = 3 }, { day = 2513, min = 5043000, qty = 2 },
  { day = 2514, min = 9000000, qty = 4 }, { day = 2515, min = 3000000, qty = 3 }, { day = 2516, min = 8000000, qty = 3 }, { day = 2518, min = 2800000, qty = 3 } }, 2518)
eq(swing.spread > 0.5, true, "swinging price has a wide spread")
eq(L.Deal(swing, 2800000, "slow"), nil, "a swinging usual is not a usual")
-- A real one: Solid Grinding Stone usual ~15s, today 6s
local stone = {}
for d = 2507, 2518 do stone[#stone + 1] = { day = d, min = 1500, qty = 30 } end
stone[#stone].min = 600
local deal = L.Deal(L.Stats(stone, 2518), 600, "fast")
eq(deal ~= nil, true, "grinding stone deal")
near(deal.gain, 1500 * 0.95 - 600, "deal gain after the cut")
eq(deal.off > 0.5, true, "deal off")
eq(deal.units, 20, "lot capped at 20 units"); near(deal.lot, deal.gain * 20, "lot gain")
eq(deal.score, deal.lot, "fast score = lot gain")
local unproven = L.Deal(L.Stats(stone, 2518), 600, nil)
near(unproven.score, unproven.lot * 0.2, "unproven score weighted down")
-- Ranking hides unproven by default
local ranked = L.RankDeals({ unproven, deal }, false)
eq(#ranked, 1, "unproven hidden")
ranked = L.RankDeals({ unproven, deal }, true)
eq(#ranked, 2, "unproven shown"); eq(ranked[1], deal, "best first")
eq(L.Deal(nil, 100), nil, "deal without stats")
eq(L.Deal(s, nil), nil, "deal without now")

-- 0.4.1: craft calls pass the Ledger's live check; farm routes read from their why
local ledgerLive = { { out = 7966, key = "r1", signal = "Make", profit = 500 }, { out = 7922, key = "r2", signal = "Wait", reason = "Small gain", profit = 40 }, { out = 2844, key = "r3", signal = "Skill-up", profit = -100 } }
local craftCalls = { { act = "craft", id = 7966, qty = 3, gain = 5300, call = "c1" }, { act = "craft", id = 7922, qty = 1, gain = 5300, call = "c2" },
  { act = "craft", recipe = "r3", qty = 2, call = "c3" }, { act = "craft", id = 1, call = "c4" }, { act = "buy", id = 5, gain = 9, call = "b" } }
local craftKept, craftHidden = L.CraftCheck(craftCalls, ledgerLive)
eq(#craftKept, 3, "Make, Skill-up and the buy stay"); eq(craftHidden, 2, "the small gain and the unknown recipe are hidden")
eq(craftKept[1].gain, 1500, "the live profit over the quantity replaces the analyser's"); eq(craftKept[1].verdict, "Make", "verdict carried")
eq(craftKept[2].call, "c3", "a recipe key matches too"); eq(craftKept[2].gain, -200, "skill-up cost shown as it is")
eq(craftKept[3].gain, 9, "other calls untouched")
eq(L.Sentence({ key = "farm", act = "farm", id = 0, why = "STV coast chests", gain = 100000 }), "Farm STV coast chests \194\183 ~10g/h", "a route reads from its why")
eq(L.Sentence({ key = "farm", act = "farm", id = 2772, gain = 30000 }, "Iron Ore"), "Farm Iron Ore \194\183 ~3g/h", "a farmed item keeps its name")
eq(L.FarmIcon({ why = "STV coast chests" }), "Interface\\Icons\\INV_Fishingpole_02", "coast: a pole"); eq(L.FarmIcon({ why = "Badlands mithril" }), "Interface\\Icons\\INV_Pick_02", "ore: a pick")
eq(L.Where({ where = "Orgrimmar auction house" }), "Orgrimmar auction house", "a plain where shows as it is"); eq(L.Where({ where = "AH" }), nil, "AH is not a place")

do -- 0.4.x block (Lua 5.1: 200 locals per chunk)
-- 0.4.2: a visit says what to buy; visits are detours; one row per seller
local keena = { act = "visit", key = "vendor", id = 6330, qty = 5, price = 1600, gain = 6600, npc = 2810, where = { npc = 2810, name = "Keena", zone = "Arathi Highlands", mapId = 1417, x = 74, y = 33 } }
eq(L.Sentence(keena, "Recipe: Curiously Tasty Omelet"), "Buy 5 Recipe: Curiously Tasty Omelet \194\183 16s", "a visit names the item, count and price")
local hagrus = { act = "visit", npc = 3, where = { npc = 3, name = "Hagrus" }, items = { { id = 1, name = "Thread", qty = 10, price = 100 }, { id = 2, name = "Dye", qty = 5, price = 500 } } }
eq(L.Sentence(hagrus), "Buy 2 items at Hagrus", "several items at one seller")
eq(L.Sentence({ act = "visit", where = { name = "Keena" } }), "Buy at Keena", "never the vendor alone")
local tiered = L.Calls({ vendor = { { id = 6330, act = "visit", tier = 1, call = "k1", npc = 2810 } }, buy = { { id = 1, tier = 1, call = "b1" } } }, now, nil, nil, 1)
eq(#tiered, 1, "Adventure hides the visit even when the data tiers it 1"); eq(tiered[1].call, "b1", "the buy stays")
eq(#L.Calls({ vendor = { { id = 6330, act = "visit", tier = 1, call = "k1", npc = 2810 } } }, now, nil, nil, 2), 1, "Detours shows it")
local merged = L.MergeVisits({ { act = "visit", npc = 3, call = "h1", id = 1, name = "Thread", qty = 10, price = 100, gain = 500 },
  { act = "buy", call = "b" }, { act = "visit", npc = 3, call = "h2", id = 2, name = "Dye", qty = 5, price = 500, gain = 700 }, { act = "visit", npc = 9, call = "k" } })
eq(#merged, 3, "two Hagrus rows become one"); eq(#merged[1].items, 2, "both items listed"); eq(merged[1].gain, 1200, "gain summed"); eq(merged[1].merged[2], "h2", "the merged call ids kept")
eq(L.Sentence(merged[1], "Thread"), "Buy 2 items", "the merged row counts its items")

-- 0.5.2: merchant flips at the realised anchor, never dead / no-buy / already held; visits near first
local nerrist = { items = { [6330] = { cost = 1600 }, [4291] = { cost = 2000 }, [12228] = { cost = 12000 } } }
local mprice = function(id)
  if id == 6330 then return { ah = 4900, anchor = 2100, sells = "slow", speed = "slow", sellPrice = 400 } end   -- Omelet recipe: realised 21s
  if id == 4291 then return { ah = 2499, level = 2400, anchor = 2300, sells = "fast", speed = "fast", sellPrice = 50 } end -- Heavy Silken Thread
  if id == 12228 then return { ah = 19600, anchor = 15000, sells = "fast", speed = "dead", sellPrice = 300 } end  -- Spiced Chili Crab: dead
end
local mitems = L.MerchantItems(nerrist, mprice, function(id) return "i" .. id end, { nobuy = function(id) return id == 4291 and "thin" or nil end, held = function(id) return id == 6330 and 2 or 0 end })
eq(#mitems, 3, "three items judged")
local byId = {}
for _, it in ipairs(mitems) do byId[it.id] = it end
eq(byId[6330].usual, 2100, "valued at the realised anchor, not the 49s listing"); eq(byId[6330].held, 2, "he holds two unsold")
eq(L.MerchantFlip(byId[6330]), nil, "held unsold: no flip"); eq(L.MerchantFlip(byId[4291]), nil, "no-buy: no flip"); eq(L.MerchantFlip(byId[12228]), nil, "dead: no flip")
eq(L.VendorMark(mitems), nil, "Nerrist is not worth the walk")
eq(L.MerchantFlip({ cost = 1600, usual = 2100, sells = "slow", sellPrice = 400 }), nil, "21s realised against 16s: too thin")
eq(L.MerchantFlip({ cost = 1600, usual = 6000, sells = "fast", sellPrice = 400 }) ~= nil, true, "a real margin flips")
local nearCalls, farCalls = L.SplitByZone({ { call = "a", where = { mapId = 1 } }, { call = "b", where = { mapId = 2 } }, { call = "c" } }, 1)
eq(#nearCalls, 2, "his zone and the placeless"); eq(#farCalls, 1, "elsewhere"); eq(farCalls[1].call, "b", "the far one")
eq(#select(2, L.SplitByZone({ { call = "b", where = { mapId = 2 } } }, nil)), 0, "no zone known: nothing is far")

-- 0.5.0: live tiers, needs after reachable stock, skill-up ordering
local tiers = L.Tiers({ { unit = 1400, qty = 20 }, { unit = 1, qty = 1 }, { unit = 1350, qty = 5 }, { unit = 1500, qty = 100 } })
eq(tiers[1].unit, 1, "sorted by unit"); eq(tiers[3].cum, 26, "running total")
local units, cost, avg = L.TierBuy(tiers, 10, 1400)
eq(units, 10, "ten bought"); eq(cost, 1 + 5 * 1350 + 4 * 1400, "walking the tiers"); eq(avg, math.floor(cost / 10), "average unit")
eq(L.TierBuy(tiers, 200, 1400), 26, "capped at what is listed under the max")
eq(L.TierBuy(tiers, 5, 500), 1, "only the bait unit under 5s")
eq(L.TierBuy({}, 5, 500), 0, "nothing listed")
eq(L.TierBasis(tiers), 1350, "the five cheapest without the 1c bait (four at 13s50 remain)")
eq(L.TierBasis(L.Tiers({ { unit = 100, qty = 3 } })), 100, "a thin market: what there is"); eq(L.TierBasis({}), nil, "no listings")
eq(L.Need(20, 8), 12, "need after stock"); eq(L.Need(5, 9), 0, "nothing needed"); eq(L.Need(nil, 1), 0, "no quantity")
eq(L.Holdings({ bags = { [1] = 2 }, auctions = { [1] = { n = 5 } } }, 1), 7, "holdings with auctions"); eq(L.Holdings({ bags = { [1] = 2 }, auctions = { [1] = { n = 5 } } }, 1, true), 2, "reachable: auctions left out")
local ranked = L.RankRecipes({ { signal = "Skill-up", diff = 1, cost = 100, name = "yellow cheap" }, { signal = "Skill-up", diff = 0, cost = 900, name = "orange" },
  { signal = "Make", profit = 50, name = "make" }, { signal = "Skill-up", diff = 1, cost = 50, name = "yellow cheaper" } })
eq(ranked[1].name, "make", "Make first"); eq(ranked[2].name, "orange", "orange before yellow"); eq(ranked[3].name, "yellow cheaper", "the cheaper yellow first")

-- 0.4.3: bought units come off a visit's count
local now = 1700000000
local vo = {}
local o1, complete = L.RecordVendorBuy(vo, "k1", 2, 3200, 5, now, 6330)
eq(o1.bought, 2, "two bought"); eq(o1.paid, 3200, "paid summed"); eq(complete, false, "three to go"); eq(o1.state, nil, "not done yet")
local recipeCall = { act = "visit", key = "vendor", call = "k1", id = 6330, qty = 5, price = 1600, npc = 2810, where = { npc = 2810, name = "Keena" } }
eq(L.VisitProgress(recipeCall, vo), 3, "three remaining")
eq(L.Sentence(recipeCall, "Recipe: Curiously Tasty Omelet"), "Buy 3 Recipe: Curiously Tasty Omelet \194\183 16s", "the row shows what is left")
eq(L.VisitProgress(recipeCall, vo, function(id) return 2 end), 2, "limited stock caps it")
eq(L.Sentence(recipeCall, "Recipe: Curiously Tasty Omelet"), "Buy 2 Recipe: Curiously Tasty Omelet \194\183 16s \194\183 only 2 left", "only N left")
local o2, complete2 = L.RecordVendorBuy(vo, "k1", 3, 4800, 5, now + 1, 6330)
eq(complete2, true, "all five bought"); eq(o2.state, "done", "the call is done"); eq(o2.paid, 8000, "paid for the lot")
eq(L.VisitProgress(recipeCall, vo), 0, "nothing left")
eq(#L.Holding(vo), 1, "the bought lot is held for the flip"); eq(L.Holding(vo)[1].paid, 8000, "at the price paid")
local partial = {}
L.RecordVendorBuy(partial, "p", 1, 500, 4, now, 7)
eq(#L.Holding(partial), 1, "a partly bought lot already counts in Holding"); eq(L.Holding(partial)[1].qty, 1, "one unit so far")
local hag = L.MergeVisits({ { act = "visit", npc = 3, call = "h1", id = 1, name = "Thread", qty = 10, price = 100 }, { act = "visit", npc = 3, call = "h2", id = 2, name = "Dye", qty = 5, price = 500 } })[1]
local ho = {}
L.RecordVendorBuy(ho, "h1", 10, 1000, 10, now, 1)
eq(L.VisitProgress(hag, ho), 5, "thread bought: the dye remains")
eq(L.Sentence(hag), "Buy 5 Dye \194\183 5s", "the merged row names the one item left")
L.RecordVendorBuy(ho, "h2", 5, 2500, 5, now, 2)
eq(L.VisitProgress(hag, ho), 0, "the merged row is complete")

-- 0.4.1: the live house re-derives every call
local function post(price, floor) return { act = "post", key = "sell", id = 3860, qty = 20, price = price, floor = floor, gain = 1 } end
local rp = L.Reprice(post(1400, 1100), { now = 1450, source = "live", at = 5 }, { held = 20, sellPrice = 350 })
eq(rp.price, 1449, "just under the live lowest, above the analyser's price"); eq(rp.analyserPrice, 1400, "the analyser's price kept aside")
eq(rp.live, true, "marked live"); eq(rp.liveAt, 5, "stamped"); eq(rp.gain, math.floor(1449 * 20 * 0.95 - L.PostDeposit(350, 20, 8)), "gain live after cut and an 8 h deposit")
rp = L.Reprice(post(1400, 1100), { now = 1300, source = "live" }, { held = 20 })
eq(rp.price, 1299, "the market fell: just under the live lowest")
rp = L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 20 })
eq(rp.act, "hold", "under the floor and he holds it: a hold"); eq(rp.why, "Low today", "low today")
local gone, why = L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 0 })
eq(gone, nil, "under the floor and not held: hidden"); eq(why, "low today", "reason")
rp = L.Reprice(post(1400, 1100), { now = 1101, source = "live" }, { held = 20 })
eq(rp.price, 1100, "never under the floor")
eq(L.Reprice(post(1400), { now = 1300, source = "data" }).price, 1400, "data is not live: untouched")
eq(L.Reprice(post(1400), { now = 1300, source = "live" }, { held = 1 }).price, 1299, "no floor: just under")
local buy = { act = "buy", key = "buy", id = 7966, qty = 20, price = 900 }
eq(L.Reprice(buy, { now = 850, source = "live" }, { available = 12 }).qty, 12, "capped by the units under the max")
local moved, reason = L.Reprice({ act = "buy", key = "buy", id = 7966, qty = 20, price = 900 }, { now = 950, source = "live" })
eq(moved, nil, "live above the max: hidden"); eq(reason, "price moved", "price moved")
local vend = { act = "vendor", key = "vendor", id = 2589, qty = 50, gain = 1 }
eq(L.Reprice(vend, { now = 20, source = "live" }, { sellPrice = 25 }) ~= nil, true, "vendor pays more: still a vendor sale")
local flop, flopWhy = L.Reprice({ act = "vendor", key = "vendor", id = 2589, qty = 50 }, { now = 40, source = "live" }, { sellPrice = 25 })
eq(flop, nil, "the house pays more: the vendor call hides"); eq(flopWhy, "the house pays more", "reason")
local keptLive, hiddenLive = L.RepriceAll({ post(1400, 1100), { act = "buy", key = "buy", id = 7966, qty = 1, price = 900 }, { act = "craft", id = 1 } },
  function(id) if id == 3860 then return 1450, "live", 9 end if id == 7966 then return 950, "live", 9 end end,
  function(call) return { held = 20 } end)
eq(#keptLive, 2, "the moved buy is hidden"); eq(hiddenLive, 1, "one hidden"); eq(keptLive[1].price, 1449, "the post re-priced")
eq(L.Calls({ sell = { { id = 1, call = "f", floor = 1100 } } }, now)[1].floor, 1100, "floor read from the row")

-- 0.4.0: the Ledger says why, prices the product at the realised sale, knows a skill-up
local ledgerPrices = {
  [2840] = { ah = 100, now = 100, sells = "fast" },                                 -- Copper Bar
  [2880] = { vendor = 20 },                                                           -- Weak Flux
  [2844] = { ah = 1800, now = 1800, anchor = 1330, sells = "fast", speed = "fast", perDay = 2 }, -- Heavy Copper Maul: listed 18s, sells 13s30
  [3481] = { ah = 13400, anchor = 13400, sells = "slow", speed = "slow", perDay = 0.3 },        -- Hard Gold Boots
  [2862] = { ah = 50, now = 50, sells = nil },                                          -- Rough Sharpening Stone
  [2835] = { vendor = 10 },                                                            -- Rough Stone
  [9000] = { ah = 5000, anchor = 5000, sells = "fast" },
}
local function lp(id) return ledgerPrices[id] end
local maul = L.RecipeProfit({ out = 2844, n = 1, r = { { id = 2840, q = 6 }, { id = 2880, q = 2 } } }, lp)
eq(maul.unit, 1330, "the product is worth what it really sells for"); near(maul.profit, 1330 * 0.95 - 640, "profit against the realised price")
eq(maul.signal, "Wait", "6s on a 6s 40c craft is not worth his time"); eq(maul.reason, "Small gain", "and it says so")
local bigMaul = L.RecipeProfit({ out = 2844, n = 1, r = { { id = 2840, q = 1 } } }, lp)
eq(bigMaul.signal, "Make", "a real margin makes"); eq(bigMaul.reason, nil, "no excuse needed")
local boots = L.RecipeProfit({ out = 3481, n = 1, r = { { id = 9000, q = 1 } } }, lp)
eq(boots.signal, "Make", "slow but worth it"); eq(boots.reason, "Slow seller", "and it says so")
local sharpening = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2835, q = 1 } } }, lp)
eq(sharpening.signal, "Wait", "an unproven product waits"); eq(sharpening.reason, "Unproven", "with the reason")
local small = L.RecipeProfit({ out = 2840, n = 1, r = { { id = 2835, q = 1 } } }, lp)
eq(small.signal, "Wait", "a tiny gain waits"); eq(small.reason, "Small gain", "small gain reason")
local loss = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2840, q = 2 } } }, lp)
eq(loss.signal, "Skip", "a loss is skipped"); eq(loss.reason, "Loss", "loss reason")
local skill = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2840, q = 1 } }, skill = true }, lp)
eq(skill.signal, "Skill-up", "a teaching recipe that costs about nothing is a skill-up")
local costlySkill = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 9000, q = 1 } }, skill = true }, lp)
eq(costlySkill.signal, "Skip", "a skill-up that burns 50s is not one")
local dead = L.RecipeProfit({ out = 9000, n = 1, r = { { id = 2835, q = 1 } } }, function(id) if id == 9000 then return { anchor = 5000, sells = "fast", speed = "dead" } end return lp(id) end)
eq(dead.reason, "Dead", "dead product named")
local kept, hid = L.LedgerAction({ maul, bigMaul, boots, sharpening, small, loss, skill })
eq(#kept, 3, "Make and Skill-up only"); eq(hid, 4, "four hidden")
local bagKept, bagHid = L.BagAction({ { word = "Post", sells = "fast" }, { word = "Post", sells = nil }, { word = "Vendor", value = 50 }, { word = "Vendor", value = 0 }, { word = "Hold", held = true }, { word = "Hold" }, { word = "Keep" } })
eq(#bagKept, 3, "only rows with an action"); eq(bagHid, 4, "the rest hidden")

-- 0.4.0: never sell his tools
eq(L.KeepReason(5956), "tool", "blacksmith hammer is a tool"); eq(L.KeepReason(2901), "tool", "mining pick")
eq(L.KeepReason(6948), "hearth", "hearthstone"); eq(L.KeepReason(6256, { classID = 2, subClassID = 20 }), "pole", "a fishing pole")
eq(L.KeepReason(1, { classID = 12 }), "quest", "quest item"); eq(L.KeepReason(1, { classID = 7, bindType = 1 }), "bound", "soulbound")
eq(L.KeepReason(1, { classID = 7, bindType = 0 }), nil, "a plain trade good sells"); eq(L.KeepReason(1, nil, { [1] = true }), "kept", "marked Keep")
eq(L.KeepReason(nil, nil, {}), nil, "nothing")

-- 0.4.1: craft calls pass the Ledger's live check; farm routes read from their why
local ledgerLive = { { out = 7966, key = "r1", signal = "Make", profit = 500 }, { out = 7922, key = "r2", signal = "Wait", reason = "Small gain", profit = 40 }, { out = 2844, key = "r3", signal = "Skill-up", profit = -100 } }
local craftCalls = { { act = "craft", id = 7966, qty = 3, gain = 5300, call = "c1" }, { act = "craft", id = 7922, qty = 1, gain = 5300, call = "c2" },
  { act = "craft", recipe = "r3", qty = 2, call = "c3" }, { act = "craft", id = 1, call = "c4" }, { act = "buy", id = 5, gain = 9, call = "b" } }
local craftKept, craftHidden = L.CraftCheck(craftCalls, ledgerLive)
eq(#craftKept, 3, "Make, Skill-up and the buy stay"); eq(craftHidden, 2, "the small gain and the unknown recipe are hidden")
eq(craftKept[1].gain, 1500, "the live profit over the quantity replaces the analyser's"); eq(craftKept[1].verdict, "Make", "verdict carried")
eq(craftKept[2].call, "c3", "a recipe key matches too"); eq(craftKept[2].gain, -200, "skill-up cost shown as it is")
eq(craftKept[3].gain, 9, "other calls untouched")
eq(L.Sentence({ key = "farm", act = "farm", id = 0, why = "STV coast chests", gain = 100000 }), "Farm STV coast chests \194\183 ~10g/h", "a route reads from its why")
eq(L.Sentence({ key = "farm", act = "farm", id = 2772, gain = 30000 }, "Iron Ore"), "Farm Iron Ore \194\183 ~3g/h", "a farmed item keeps its name")
eq(L.FarmIcon({ why = "STV coast chests" }), "Interface\\Icons\\INV_Fishingpole_02", "coast: a pole"); eq(L.FarmIcon({ why = "Badlands mithril" }), "Interface\\Icons\\INV_Pick_02", "ore: a pick")
eq(L.Where({ where = "Orgrimmar auction house" }), "Orgrimmar auction house", "a plain where shows as it is"); eq(L.Where({ where = "AH" }), nil, "AH is not a place")

-- 0.4.2: a visit says what to buy; visits are detours; one row per seller
local keena = { act = "visit", key = "vendor", id = 6330, qty = 5, price = 1600, gain = 6600, npc = 2810, where = { npc = 2810, name = "Keena", zone = "Arathi Highlands", mapId = 1417, x = 74, y = 33 } }
eq(L.Sentence(keena, "Recipe: Curiously Tasty Omelet"), "Buy 5 Recipe: Curiously Tasty Omelet \194\183 16s", "a visit names the item, count and price")
local hagrus = { act = "visit", npc = 3, where = { npc = 3, name = "Hagrus" }, items = { { id = 1, name = "Thread", qty = 10, price = 100 }, { id = 2, name = "Dye", qty = 5, price = 500 } } }
eq(L.Sentence(hagrus), "Buy 2 items at Hagrus", "several items at one seller")
eq(L.Sentence({ act = "visit", where = { name = "Keena" } }), "Buy at Keena", "never the vendor alone")
local tiered = L.Calls({ vendor = { { id = 6330, act = "visit", tier = 1, call = "k1", npc = 2810 } }, buy = { { id = 1, tier = 1, call = "b1" } } }, now, nil, nil, 1)
eq(#tiered, 1, "Adventure hides the visit even when the data tiers it 1"); eq(tiered[1].call, "b1", "the buy stays")
eq(#L.Calls({ vendor = { { id = 6330, act = "visit", tier = 1, call = "k1", npc = 2810 } } }, now, nil, nil, 2), 1, "Detours shows it")
local merged = L.MergeVisits({ { act = "visit", npc = 3, call = "h1", id = 1, name = "Thread", qty = 10, price = 100, gain = 500 },
  { act = "buy", call = "b" }, { act = "visit", npc = 3, call = "h2", id = 2, name = "Dye", qty = 5, price = 500, gain = 700 }, { act = "visit", npc = 9, call = "k" } })
eq(#merged, 3, "two Hagrus rows become one"); eq(#merged[1].items, 2, "both items listed"); eq(merged[1].gain, 1200, "gain summed"); eq(merged[1].merged[2], "h2", "the merged call ids kept")
eq(L.Sentence(merged[1], "Thread"), "Buy 2 items", "the merged row counts its items")

-- 0.5.2: merchant flips at the realised anchor, never dead / no-buy / already held; visits near first
local nerrist = { items = { [6330] = { cost = 1600 }, [4291] = { cost = 2000 }, [12228] = { cost = 12000 } } }
local mprice = function(id)
  if id == 6330 then return { ah = 4900, anchor = 2100, sells = "slow", speed = "slow", sellPrice = 400 } end   -- Omelet recipe: realised 21s
  if id == 4291 then return { ah = 2499, level = 2400, anchor = 2300, sells = "fast", speed = "fast", sellPrice = 50 } end -- Heavy Silken Thread
  if id == 12228 then return { ah = 19600, anchor = 15000, sells = "fast", speed = "dead", sellPrice = 300 } end  -- Spiced Chili Crab: dead
end
local mitems = L.MerchantItems(nerrist, mprice, function(id) return "i" .. id end, { nobuy = function(id) return id == 4291 and "thin" or nil end, held = function(id) return id == 6330 and 2 or 0 end })
eq(#mitems, 3, "three items judged")
local byId = {}
for _, it in ipairs(mitems) do byId[it.id] = it end
eq(byId[6330].usual, 2100, "valued at the realised anchor, not the 49s listing"); eq(byId[6330].held, 2, "he holds two unsold")
eq(L.MerchantFlip(byId[6330]), nil, "held unsold: no flip"); eq(L.MerchantFlip(byId[4291]), nil, "no-buy: no flip"); eq(L.MerchantFlip(byId[12228]), nil, "dead: no flip")
eq(L.VendorMark(mitems), nil, "Nerrist is not worth the walk")
eq(L.MerchantFlip({ cost = 1600, usual = 2100, sells = "slow", sellPrice = 400 }), nil, "21s realised against 16s: too thin")
eq(L.MerchantFlip({ cost = 1600, usual = 6000, sells = "fast", sellPrice = 400 }) ~= nil, true, "a real margin flips")
local nearCalls, farCalls = L.SplitByZone({ { call = "a", where = { mapId = 1 } }, { call = "b", where = { mapId = 2 } }, { call = "c" } }, 1)
eq(#nearCalls, 2, "his zone and the placeless"); eq(#farCalls, 1, "elsewhere"); eq(farCalls[1].call, "b", "the far one")
eq(#select(2, L.SplitByZone({ { call = "b", where = { mapId = 2 } } }, nil)), 0, "no zone known: nothing is far")

-- 0.5.0: live tiers, needs after reachable stock, skill-up ordering
local tiers = L.Tiers({ { unit = 1400, qty = 20 }, { unit = 1, qty = 1 }, { unit = 1350, qty = 5 }, { unit = 1500, qty = 100 } })
eq(tiers[1].unit, 1, "sorted by unit"); eq(tiers[3].cum, 26, "running total")
local units, cost, avg = L.TierBuy(tiers, 10, 1400)
eq(units, 10, "ten bought"); eq(cost, 1 + 5 * 1350 + 4 * 1400, "walking the tiers"); eq(avg, math.floor(cost / 10), "average unit")
eq(L.TierBuy(tiers, 200, 1400), 26, "capped at what is listed under the max")
eq(L.TierBuy(tiers, 5, 500), 1, "only the bait unit under 5s")
eq(L.TierBuy({}, 5, 500), 0, "nothing listed")
eq(L.TierBasis(tiers), 1350, "the five cheapest without the 1c bait (four at 13s50 remain)")
eq(L.TierBasis(L.Tiers({ { unit = 100, qty = 3 } })), 100, "a thin market: what there is"); eq(L.TierBasis({}), nil, "no listings")
eq(L.Need(20, 8), 12, "need after stock"); eq(L.Need(5, 9), 0, "nothing needed"); eq(L.Need(nil, 1), 0, "no quantity")
eq(L.Holdings({ bags = { [1] = 2 }, auctions = { [1] = { n = 5 } } }, 1), 7, "holdings with auctions"); eq(L.Holdings({ bags = { [1] = 2 }, auctions = { [1] = { n = 5 } } }, 1, true), 2, "reachable: auctions left out")
local ranked = L.RankRecipes({ { signal = "Skill-up", diff = 1, cost = 100, name = "yellow cheap" }, { signal = "Skill-up", diff = 0, cost = 900, name = "orange" },
  { signal = "Make", profit = 50, name = "make" }, { signal = "Skill-up", diff = 1, cost = 50, name = "yellow cheaper" } })
eq(ranked[1].name, "make", "Make first"); eq(ranked[2].name, "orange", "orange before yellow"); eq(ranked[3].name, "yellow cheaper", "the cheaper yellow first")

-- 0.4.3: bought units come off a visit's count
local now = 1700000000
local vo = {}
local o1, complete = L.RecordVendorBuy(vo, "k1", 2, 3200, 5, now, 6330)
eq(o1.bought, 2, "two bought"); eq(o1.paid, 3200, "paid summed"); eq(complete, false, "three to go"); eq(o1.state, nil, "not done yet")
local recipeCall = { act = "visit", key = "vendor", call = "k1", id = 6330, qty = 5, price = 1600, npc = 2810, where = { npc = 2810, name = "Keena" } }
eq(L.VisitProgress(recipeCall, vo), 3, "three remaining")
eq(L.Sentence(recipeCall, "Recipe: Curiously Tasty Omelet"), "Buy 3 Recipe: Curiously Tasty Omelet \194\183 16s", "the row shows what is left")
eq(L.VisitProgress(recipeCall, vo, function(id) return 2 end), 2, "limited stock caps it")
eq(L.Sentence(recipeCall, "Recipe: Curiously Tasty Omelet"), "Buy 2 Recipe: Curiously Tasty Omelet \194\183 16s \194\183 only 2 left", "only N left")
local o2, complete2 = L.RecordVendorBuy(vo, "k1", 3, 4800, 5, now + 1, 6330)
eq(complete2, true, "all five bought"); eq(o2.state, "done", "the call is done"); eq(o2.paid, 8000, "paid for the lot")
eq(L.VisitProgress(recipeCall, vo), 0, "nothing left")
eq(#L.Holding(vo), 1, "the bought lot is held for the flip"); eq(L.Holding(vo)[1].paid, 8000, "at the price paid")
local partial = {}
L.RecordVendorBuy(partial, "p", 1, 500, 4, now, 7)
eq(#L.Holding(partial), 1, "a partly bought lot already counts in Holding"); eq(L.Holding(partial)[1].qty, 1, "one unit so far")
local hag = L.MergeVisits({ { act = "visit", npc = 3, call = "h1", id = 1, name = "Thread", qty = 10, price = 100 }, { act = "visit", npc = 3, call = "h2", id = 2, name = "Dye", qty = 5, price = 500 } })[1]
local ho = {}
L.RecordVendorBuy(ho, "h1", 10, 1000, 10, now, 1)
eq(L.VisitProgress(hag, ho), 5, "thread bought: the dye remains")
eq(L.Sentence(hag), "Buy 5 Dye \194\183 5s", "the merged row names the one item left")
L.RecordVendorBuy(ho, "h2", 5, 2500, 5, now, 2)
eq(L.VisitProgress(hag, ho), 0, "the merged row is complete")

-- 0.4.1: the live house re-derives every call
local function post(price, floor) return { act = "post", key = "sell", id = 3860, qty = 20, price = price, floor = floor, gain = 1 } end
local rp = L.Reprice(post(1400, 1100), { now = 1450, source = "live", at = 5 }, { held = 20, sellPrice = 350 })
eq(rp.price, 1449, "just under the live lowest, above the analyser's price"); eq(rp.analyserPrice, 1400, "the analyser's price kept aside")
eq(rp.live, true, "marked live"); eq(rp.liveAt, 5, "stamped"); eq(rp.gain, math.floor(1449 * 20 * 0.95 - L.PostDeposit(350, 20, 8)), "gain live after cut and an 8 h deposit")
rp = L.Reprice(post(1400, 1100), { now = 1300, source = "live" }, { held = 20 })
eq(rp.price, 1299, "the market fell: just under the live lowest")
rp = L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 20 })
eq(rp.act, "hold", "under the floor and he holds it: a hold"); eq(rp.why, "Low today", "low today")
local gone, why = L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 0 })
eq(gone, nil, "under the floor and not held: hidden"); eq(why, "low today", "reason")
rp = L.Reprice(post(1400, 1100), { now = 1101, source = "live" }, { held = 20 })
eq(rp.price, 1100, "never under the floor")
eq(L.Reprice(post(1400), { now = 1300, source = "data" }).price, 1400, "data is not live: untouched")
eq(L.Reprice(post(1400), { now = 1300, source = "live" }, { held = 1 }).price, 1299, "no floor: just under")
local buy = { act = "buy", key = "buy", id = 7966, qty = 20, price = 900 }
eq(L.Reprice(buy, { now = 850, source = "live" }, { available = 12 }).qty, 12, "capped by the units under the max")
local moved, reason = L.Reprice({ act = "buy", key = "buy", id = 7966, qty = 20, price = 900 }, { now = 950, source = "live" })
eq(moved, nil, "live above the max: hidden"); eq(reason, "price moved", "price moved")
local vend = { act = "vendor", key = "vendor", id = 2589, qty = 50, gain = 1 }
eq(L.Reprice(vend, { now = 20, source = "live" }, { sellPrice = 25 }) ~= nil, true, "vendor pays more: still a vendor sale")
local flop, flopWhy = L.Reprice({ act = "vendor", key = "vendor", id = 2589, qty = 50 }, { now = 40, source = "live" }, { sellPrice = 25 })
eq(flop, nil, "the house pays more: the vendor call hides"); eq(flopWhy, "the house pays more", "reason")
local keptLive, hiddenLive = L.RepriceAll({ post(1400, 1100), { act = "buy", key = "buy", id = 7966, qty = 1, price = 900 }, { act = "craft", id = 1 } },
  function(id) if id == 3860 then return 1450, "live", 9 end if id == 7966 then return 950, "live", 9 end end,
  function(call) return { held = 20 } end)
eq(#keptLive, 2, "the moved buy is hidden"); eq(hiddenLive, 1, "one hidden"); eq(keptLive[1].price, 1449, "the post re-priced")
eq(L.Calls({ sell = { { id = 1, call = "f", floor = 1100 } } }, now)[1].floor, 1100, "floor read from the row")

-- 0.4.0: the Ledger says why, prices the product at the realised sale, knows a skill-up
local ledgerPrices = {
  [2840] = { ah = 100, now = 100, sells = "fast" },                                 -- Copper Bar
  [2880] = { vendor = 20 },                                                           -- Weak Flux
  [2844] = { ah = 1800, now = 1800, anchor = 1330, sells = "fast", speed = "fast", perDay = 2 }, -- Heavy Copper Maul: listed 18s, sells 13s30
  [3481] = { ah = 13400, anchor = 13400, sells = "slow", speed = "slow", perDay = 0.3 },        -- Hard Gold Boots
  [2862] = { ah = 50, now = 50, sells = nil },                                          -- Rough Sharpening Stone
  [2835] = { vendor = 10 },                                                            -- Rough Stone
  [9000] = { ah = 5000, anchor = 5000, sells = "fast" },
}
local function lp(id) return ledgerPrices[id] end
local maul = L.RecipeProfit({ out = 2844, n = 1, r = { { id = 2840, q = 6 }, { id = 2880, q = 2 } } }, lp)
eq(maul.unit, 1330, "the product is worth what it really sells for"); near(maul.profit, 1330 * 0.95 - 640, "profit against the realised price")
eq(maul.signal, "Wait", "6s on a 6s 40c craft is not worth his time"); eq(maul.reason, "Small gain", "and it says so")
local bigMaul = L.RecipeProfit({ out = 2844, n = 1, r = { { id = 2840, q = 1 } } }, lp)
eq(bigMaul.signal, "Make", "a real margin makes"); eq(bigMaul.reason, nil, "no excuse needed")
local boots = L.RecipeProfit({ out = 3481, n = 1, r = { { id = 9000, q = 1 } } }, lp)
eq(boots.signal, "Make", "slow but worth it"); eq(boots.reason, "Slow seller", "and it says so")
local sharpening = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2835, q = 1 } } }, lp)
eq(sharpening.signal, "Wait", "an unproven product waits"); eq(sharpening.reason, "Unproven", "with the reason")
local small = L.RecipeProfit({ out = 2840, n = 1, r = { { id = 2835, q = 1 } } }, lp)
eq(small.signal, "Wait", "a tiny gain waits"); eq(small.reason, "Small gain", "small gain reason")
local loss = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2840, q = 2 } } }, lp)
eq(loss.signal, "Skip", "a loss is skipped"); eq(loss.reason, "Loss", "loss reason")
local skill = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 2840, q = 1 } }, skill = true }, lp)
eq(skill.signal, "Skill-up", "a teaching recipe that costs about nothing is a skill-up")
local costlySkill = L.RecipeProfit({ out = 2862, n = 1, r = { { id = 9000, q = 1 } }, skill = true }, lp)
eq(costlySkill.signal, "Skip", "a skill-up that burns 50s is not one")
local dead = L.RecipeProfit({ out = 9000, n = 1, r = { { id = 2835, q = 1 } } }, function(id) if id == 9000 then return { anchor = 5000, sells = "fast", speed = "dead" } end return lp(id) end)
eq(dead.reason, "Dead", "dead product named")
local kept, hid = L.LedgerAction({ maul, bigMaul, boots, sharpening, small, loss, skill })
eq(#kept, 3, "Make and Skill-up only"); eq(hid, 4, "four hidden")
local bagKept, bagHid = L.BagAction({ { word = "Post", sells = "fast" }, { word = "Post", sells = nil }, { word = "Vendor", value = 50 }, { word = "Vendor", value = 0 }, { word = "Hold", held = true }, { word = "Hold" }, { word = "Keep" } })
eq(#bagKept, 3, "only rows with an action"); eq(bagHid, 4, "the rest hidden")

-- 0.4.0: never sell his tools
eq(L.KeepReason(5956), "tool", "blacksmith hammer is a tool"); eq(L.KeepReason(2901), "tool", "mining pick")
eq(L.KeepReason(6948), "hearth", "hearthstone"); eq(L.KeepReason(6256, { classID = 2, subClassID = 20 }), "pole", "a fishing pole")
eq(L.KeepReason(1, { classID = 12 }), "quest", "quest item"); eq(L.KeepReason(1, { classID = 7, bindType = 1 }), "bound", "soulbound")
eq(L.KeepReason(1, { classID = 7, bindType = 0 }), nil, "a plain trade good sells"); eq(L.KeepReason(1, nil, { [1] = true }), "kept", "marked Keep")
eq(L.KeepReason(nil, nil, {}), nil, "nothing")

-- 0.4.0: one sentence per call, rounded money, where to buy, groups
eq(L.RoundMoney(5499), "55s", "copper rounds away in a sentence"); eq(L.RoundMoney(119880), "11g 99s", "gold rounds to silver")
eq(L.RoundMoney(53), "53c", "small coppers stay"); eq(L.RoundMoney(950), "9s 50c", "under 10s stays exact"); eq(L.RoundGain(5499), "+55s", "rounded gain")
local friday = os.time({ year = 2026, month = 11, day = 27, hour = 12 })
eq(L.Sentence({ act = "buy", qty = 5, price = 1900, sellAt = 4500, sellBy = friday }, "Basilisk Brain"), "Buy 5 Basilisk Brain \226\137\164 19s \226\134\146 sell ~45s by Fri", "a flip: the whole trade on one line")
eq(L.Sentence({ act = "buy", qty = 10, price = 900, sellAt = 1400, sellBy = "Fri", gain = 4000 }, "Iron Bar"), "Buy 10 Iron Bar \226\137\164 9s \226\134\146 sell ~14s by Fri \194\183 +40s", "a flip with its gain")
eq(L.Sentence({ act = "buy", qty = 3, price = 900 }, "Iron Bar"), "Buy 3 Iron Bar under 9s", "a buy without a sell plan")
eq(L.Sentence({ act = "post", qty = 40, price = 53 }, "Mithril Head Trout"), "Post 40 Mithril Head Trout at 53c", "post sentence")
eq(L.Sentence({ act = "hold", sellAt = 1400, by = "Thu" }, "Mithril Bar"), "Hold Mithril Bar \194\183 sell ~14s by Thu", "hold sentence")
eq(L.Sentence({ act = "vendor", qty = 55 }, "Catfish"), "Sell 55 Catfish to a vendor", "vendor sentence")
eq(L.Sentence({ act = "visit", where = { name = "Kelsey Yance" } }), "Buy at Kelsey Yance", "a visit without an item still says buy")
eq(L.Sentence({ act = "craft", qty = 5 }, "Solid Grinding Stone"), "Craft 5 Solid Grinding Stone", "craft sentence")
eq(L.Sentence({ key = "farm" }, "Mithril Ore"), "Farm Mithril Ore", "farm sentence")
eq(L.Sentence({ act = "learn", price = 35000 }, "Plans: Golden Scale Coif"), "Get Plans: Golden Scale Coif for 3g 50s", "learn sentence")
eq(L.Sentence({ act = "post", qty = 5, price = 4600, live = true }, "Basilisk Brain"), "Sell now: Post 5 Basilisk Brain at 46s", "live sell sentence")
eq(L.Sentence({ act = "buy", price = 1900, test = true }, "X"), "Buy X under 19s \194\183 try", "probe tag in the sentence")
local whereCall = { act = "visit", where = { npc = 5, name = "Kelsey Yance", zone = "Undercity", mapId = 1458, x = 47.2, y = 61.4, limited = true } }
local whereText, wherePoint = L.Where(whereCall)
eq(whereText, "Kelsey Yance \194\183 Undercity 47, 61 \194\183 limited", "where line"); eq(wherePoint.map, 1458, "map point")
local visited = { map = 1458, x = 0.5, y = 0.6, name = "Kelsey Yance" }
local vText, vPoint = L.Where(whereCall, visited, function() return "Undercity" end)
eq(vText, "Kelsey Yance \194\183 Undercity 50, 60 \194\183 limited", "his own visit wins over the database"); eq(vPoint.x, 50, "point from the visit")
eq(L.Where({ act = "buy" }), nil, "no where")
eq(L.Where({ where = { mapId = 1, x = 0.25, y = 0.75 } }) ~= nil, true, "fractions accepted")
eq(L.RiskColor("high")[1], 1, "risk red"); eq(L.RiskColor(nil), nil, "no risk no dot")
local grouped = L.TodayGroups({ { act = "buy", call = "a" }, { act = "hold", call = "h" }, { key = "farm", act = "farm", call = "f" }, { act = "visit", tier = 2, call = "v2" }, { act = "visit", tier = 1, call = "v1" } })
eq(#grouped.now, 2, "buy and the near visit now"); eq(#grouped.holding, 1, "the hold"); eq(#grouped.later, 2, "farm and the detour later")
local vcalls = {
  { act = "visit", call = "v1", gain = 5000, where = { npc = 5, name = "Kelsey Yance", zone = "Undercity", mapId = 1458, x = 47, y = 61 } },
  { act = "learn", call = "l1", gain = 7000, npc = 5, where = { npc = 5, name = "Kelsey Yance", zone = "Undercity", mapId = 1458, x = 47, y = 61 } },
  { act = "visit", call = "v2", gain = 20000, where = { npc = 9, name = "Far Seller", zone = "Thousand Needles", mapId = 1441, x = 10, y = 10 } },
  { act = "visit", call = "v3", gain = 100, done = 1, where = { npc = 9 } },
  { act = "buy", call = "b", gain = 999 },
}
local groups = L.VisitGroups(vcalls, {}, 1458)
eq(#groups, 2, "two sellers"); eq(groups[1].name, "Kelsey Yance", "his own zone first"); eq(groups[1].n, 2, "two items there"); eq(groups[1].gain, 12000, "gain summed")
eq(groups[2].name, "Far Seller", "the far one next"); eq(groups[2].n, 1, "done calls do not count")
eq(L.VisitGroups(vcalls, {}, nil)[1].name, "Far Seller", "no zone known: by gain")
eq(L.VisitGroups(vcalls, { [5] = { name = "Kelsey Yance", map = 1458, x = 0.47, y = 0.61 } }, 1458, function() return "Undercity" end)[1].x, 47, "his visit's point")

-- 0.4.0: forecasts, flips that read like a plan, holding status, live flips
local fri = os.time({ year = 2026, month = 11, day = 27, hour = 12 })
local fcItem = { sells = "fast", fc = { target = 4500, days = 3, by = fri, conf = 70, low = 1500, why = "Weekend demand" } }
local fc = L.Forecast(fcItem)
eq(fc.target, 4500, "forecast target"); eq(fc.conf, 0.7, "percent becomes a fraction"); eq(fc.low, 1500, "floor")
eq(L.Forecast({ fc = { conf = 0.5 } }), nil, "no target, no forecast"); eq(L.Forecast(nil), nil, "no item")
eq(L.Forecast({ fc = { target = 10, conf = 0.4 } }).conf, 0.4, "fraction kept")
eq(L.DayName(fri), "Fri", "weekday from a time"); eq(L.DayName("Thu"), "Thu", "weekday word kept"); eq(L.DayName(nil), nil, "no day")
eq(L.DaysLeft(fri, fri - 3 * 86400), 3, "three days left"); eq(L.DaysLeft("Fri", fri), nil, "a word has no count")
local flipCall = { act = "buy", key = "buy", id = 1, qty = 5, price = 1900, sellAt = 4500, sellBy = fri }
eq(L.FlipText(flipCall), "\226\134\146 sell ~45s \194\183 by Fri", "flip plan text")
eq(L.FlipText({ act = "hold", sellAt = 1400, by = "Thu" }), "~14s by Thu", "hold plan text")
eq(L.FlipText({ act = "buy", price = 10 }), nil, "no target, no plan")
eq(L.FlipText({ act = "buy", price = 10 }, fc), "\226\134\146 sell ~45s \194\183 by Fri", "the item's forecast fills in")
eq(L.FlipNote(flipCall, fc), "+1g 18s if it rises \194\183 conf 70%", "flip note with the lot's gain")
eq(L.FlipNote({ act = "buy", price = 1900 }, nil), nil, "no target, no note")
eq(select(1, L.HoldStatus(fc, 4600, fri - 86400)), "Sell now", "live at the target")
eq(select(1, L.HoldStatus(fc, 1400, fri - 86400)), "Below floor \194\183 sell", "live under the floor")
eq(select(1, L.HoldStatus(fc, 3000, fri + 86400)), "Late", "past by")
local word, left = L.HoldStatus(fc, 3000, fri - 2 * 86400)
eq(word, "On track", "on track"); eq(left, 2, "two days left")
eq(L.HoldStatus(nil, 100, fri), nil, "no forecast, no status")
local lf = L.LiveFlip(1, fcItem, 1900, { budget = 200000, name = "Basilisk Brain" })
eq(lf ~= nil, true, "a live price under 80% of the target is a flip")
eq(lf.call, "live:buy:1", "stable live id"); eq(lf.qty, 20, "lot capped at 20"); eq(lf.sellAt, 4500, "sell target carried"); eq(lf.live, true, "marked live")
eq(L.LiveFlip(1, fcItem, 3700, { budget = 200000 }), nil, "not cheap enough against the target")
eq(L.LiveFlip(1, fcItem, 1900, { budget = 1000 }), nil, "over the budget per unit")
eq(L.LiveFlip(1, { sells = "fast", fc = { target = 4500, conf = 0.4 } }, 1900, {}), nil, "a weak forecast is no flip")
eq(L.LiveFlip(1, { fc = { target = 4500, conf = 0.9 } }, 1900, {}), nil, "the verdict still applies (no sells word)")
eq(L.LiveFlip(1, { sells = "fast", speed = "dead", fc = { target = 4500, conf = 0.9 } }, 1900, {}), nil, "dead items never flip")
eq(L.LiveFlip(1, fcItem, 1900, { budget = 16000 }).qty, 2, "a quarter of the budget sizes the lot")
eq(L.LiveFlip(1, fcItem, 1900, { budget = 100300 }).qty, 13, "one flip spends at most a quarter of the budget")
eq(L.LiveFlip(1, fcItem, 1900, { budget = 7000 }), nil, "a unit over a quarter of the budget: no flip")
-- 0.7.0: the analyser's minConf is its forecast floor (0.3); a live buy needs flipMinConf
local loose = L.RulesFrom({ minConf = 0.3 })
eq(loose.minConf, 0.3, "the analyser's forecast floor read"); eq(loose.flipMinConf, 0.6, "the flip confidence keeps its fallback")
eq(L.LiveFlip(1, { sells = "fast", fc = { target = 4500, conf = 0.37 } }, 1900, { budget = 200000 }, loose), nil, "a 37% forecast never calls Buy")
eq(L.RulesFrom({ minConf = 0.3, flipMinConf = 0.7 }).flipMinConf, 0.7, "the analyser's flipMinConf read")
eq(L.LiveFlip(1, fcItem, 1900, { budget = 200000 }, L.RulesFrom({ minConf = 0.3, flipMinConf = 0.75 })), nil, "70% under a 75% bar: no flip")
eq(L.LiveFlip(1, { sells = "fast", level = 2000, fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }), nil, "a target over 1.5x the level is noise")
eq(L.LiveFlip(1, { sells = "fast", level = 2000, anchor = 3200, fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }) ~= nil, true, "the realised anchor is the level that counts")
eq(L.LiveFlip(1, { sells = "fast", level = 3100, fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }) ~= nil, true, "within 1.5x of the level: a flip")
eq(L.LiveFlip(1, { sells = "slow", fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }), nil, "a slow seller is no live flip")
eq(L.LiveFlip(1, { sells = "fast", speed = "slow", fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }), nil, "the analyser's slow speed wins over the sells word")
eq(L.LiveFlip(1, { sells = "slow", speed = "ok", fc = { target = 4500, conf = 0.9 } }, 1900, { budget = 200000 }) ~= nil, true, "ok speed sells")
eq(L.ForecastText(fc), "Forecast ~45s by Fri \194\183 70%", "forecast text")
eq(L.ForecastText(L.Forecast({ fc = { target = 1400, by = "Thu", conf = 0.37 } })), "Forecast ~14s by Thu \194\183 37% \194\183 weak", "a weak forecast says so")
eq(L.ForecastText(L.Forecast({ fc = { target = 1400, conf = 0.8, n = 2 } })), "Forecast ~14s \194\183 80% \194\183 2 days", "the sample when sent")
eq(L.ForecastText(nil), nil, "no forecast, no text")
local ls = L.LiveSell(1, fcItem, 4600, 5, { name = "Basilisk Brain" })
eq(ls.act, "post", "a hit target is a sell call"); eq(ls.price, 4600, "at the live price"); eq(ls.call, "live:sell:1", "stable id")
eq(L.LiveSell(1, fcItem, 4000, 5), nil, "under the target: keep holding")
local carried = L.Calls({ buy = { { id = 1, call = "f1", sellAt = 4500, sellBy = fri, price = 1900 } }, hold = { { id = 2, call = "h1", sellAt = 1400, by = "Thu" } } }, now)
eq(carried[1].sellAt, 4500, "sellAt read"); eq(carried[2].by, "Thu", "by read")
eq(L.RulesFrom({ buyBelow = 0.75 }).buyBelow, 0.75, "buyBelow rule read")

-- The Deals page filter: the analyser's verdicts, the budget, slow sellers
local function mkDeal(id, now, usual, sells, units)
  local gain = usual * 0.95 - now
  return { id = id, now = now, usual = usual, gain = gain, off = 1 - now / usual, units = units or 20, lot = gain * (units or 20), sells = sells, score = gain * (units or 20) * L.SellWeight(sells), name = "i" .. id }
end
local items = {
  [1] = { sells = "fast", level = 1500 },               -- fine; the analyser's level is the usual
  [2] = { sells = "slow", speed = "dead" },             -- dead
  [3] = { sells = "fast", band = "crashing" },          -- crashing
  [4] = { sells = "fast", poison = true },              -- poison
  [5] = { sells = "fast", tiny = true },                -- tiny
  [6] = {},                                             -- no sells word
}
local function item(id) return items[id] end
local pageDeals = {
  mkDeal(1, 600, 1400, "fast"),           -- kept; usual becomes 15s, gain grows
  mkDeal(2, 600, 1500, "slow"), mkDeal(3, 600, 1500, "fast"), mkDeal(4, 600, 1500, "fast"), mkDeal(5, 600, 1500, "fast"), mkDeal(6, 600, 1500, "fast"),
  mkDeal(7, 199900, 359000, "slow"),       -- 19g99: over the 10g budget
  mkDeal(8, 60000, 120000, "slow"),        -- 6g slow: over a quarter of the budget
  mkDeal(9, 2000, 5000, "slow"),           -- 20s slow: cheap against the budget, kept
  mkDeal(10, 3000, 7000, nil),             -- unproven: hidden unless asked
  mkDeal(11, 500, 1200, "fast"),           -- already a buy call on the sheet
}
local keptDeals, hiddenN = L.DealFilter(pageDeals, { budget = 100300, item = item, taken = { [11] = true } })
eq(#keptDeals, 1, "one deal survives: the one the analyser vouches for"); eq(hiddenN, 10, "ten hidden")
eq(#L.DealFilter({ mkDeal(9, 2000, 5000, "slow") }, { budget = 100300, item = function() return { speed = "slow", sells = "slow", anchor = 5000 } end }), 1, "a cheap slow one the analyser knows is shown")
eq(keptDeals[1].id, 1, "the fast one"); eq(keptDeals[1].usual, 1500, "the analyser's level is the usual"); eq(keptDeals[1].rawUsual, 1400, "the raw usual kept aside")
local keptAll = L.DealFilter(pageDeals, { budget = 100300, item = item, showUnproven = true })
eq(#keptAll, 5, "unproven: slow and unknown sellers shown, verdicts and budget still apply")
local noBudget = L.DealFilter(pageDeals, { item = item })
eq(#noBudget, 1, "without a budget slow sellers stay hidden; the vouched fast one stays"); eq(noBudget[1].id, 1, "the fast one")
local levelOut = L.DealFilter({ mkDeal(12, 1400, 2500, "fast") }, { item = function() return { sells = "fast", level = 1500 } end })
eq(#levelOut, 0, "the analyser's level says it is not cheap: out")
eq(L.ItemVerdict(nil), true, "no verdict: fine"); eq(select(2, L.ItemVerdict({ speed = "dead" })), "dead", "dead reason"); eq(select(2, L.ItemVerdict({ sells = "fast", tiny = true })), "tiny", "tiny reason")
-- Elixir of Holy Power: listed at 55s69 against a 1g40 "usual" built on listings; supply 3 -> 119,
-- the realised sale price is 38s. A crash, never a deal.
local elixir = mkDeal(3383, 5569, 14000, "fast", 20)
local crashed = L.DealFilter({ elixir }, { budget = 100300, item = function() return { anchor = 3800, level = 9000, speed = "fast", band = "crashing", sells = "fast" } end })
eq(#crashed, 0, "the crash is hidden")
local anchored = L.DealFilter({ mkDeal(3383, 2000, 14000, "fast", 20) }, { budget = 100300, item = function() return { anchor = 3800, level = 9000, speed = "fast", sells = "fast" } end })
eq(anchored[1].usual, 3800, "usual is the realised sale price, not the listing"); near(anchored[1].gain, 3800 * 0.95 - 2000, "gain against the anchor")
local noVerdict = L.DealFilter({ mkDeal(3383, 5569, 14000, "fast", 20) }, { budget = 100300, item = function() return nil end })
eq(#noVerdict, 0, "no verdict: unproven, hidden"); eq(noVerdict ~= nil and select(2, L.DealFilter({ mkDeal(3383, 5569, 14000, "fast", 20) }, { item = function() return nil end })), 1, "counted as hidden")
eq(#L.DealFilter({ mkDeal(3383, 5569, 14000, "fast", 20) }, { item = function() return nil end, showUnproven = true }), 1, "shown only under Unproven")
local nobought = L.DealFilter({ mkDeal(3383, 2000, 14000, "fast", 20) }, { item = function() return { anchor = 3800, speed = "fast", sells = "fast" } end, nobuy = function(id) return id == 3383 and "crash" or nil end })
eq(#nobought, 0, "the no-buy list wins")
local speedWord = L.DealFilter({ mkDeal(1, 600, 1400, "fast") }, { item = function() return { anchor = 1500, speed = "slow", sells = "fast" } end, budget = 100300 })
eq(speedWord[1].sells, "slow", "Fast / Slow comes from the analyser's speed")
eq(L.SpeedLevel({ speed = "dead" }), nil, "dead has no level"); eq(L.SpeedLevel({ sells = "fast" }), "fast", "no speed: the sells word")
eq(select(2, L.ItemVerdict({})), "unproven", "no sells word")

end -- 0.4.x block (Lua 5.1: 200 locals per chunk)
-- Vendor flips -------------------------------------------------------------
local flip = L.VendorFlip(50, 300)
eq(flip.gain, 250, "flip gain")
eq(L.VendorFlip(300, 300), nil, "no gain no flip")
eq(L.VendorFlip(250, 300), nil, "under 1s no flip")
eq(L.VendorFlip(nil, 300), nil, "flip without price")
eq(L.Deposit(1000), 150, "deposit 15%"); eq(L.Deposit(nil), 0, "deposit nil")
eq(L.PostDeposit(1000, 1, 2), 50, "2 h: 5% measured"); eq(L.PostDeposit(1000, 10, 8), 2000, "8 h: 20% over ten units"); eq(L.PostDeposit(1000, 1, 24), 600, "24 h: 60%")
eq(L.PostDeposit(1000, 1, 12), 300, "an unknown duration scales the nearest"); eq(L.PostDeposit(nil, 1, 2), 0, "no vendor price, no deposit")
local depRules = L.RulesFrom({ deposit = { ["2"] = 0.06, [8] = 0.22 } })
eq(L.PostDeposit(1000, 1, 2, depRules), 60, "the analyser's measured rate wins"); eq(L.DepositRate(8, depRules), 0.22, "8 h from the rules")
local plans = { name = "Plans: Golden Scale Coif", cost = 3500, usual = 30000, sells = "slow", stock = 1, sellPrice = 875 }
local mf = L.MerchantFlip(plans)
near(mf.gain, 30000 * 0.95 - 3500 - 131, "merchant gain after cut and deposit")
eq(L.MerchantFlip({ cost = 3500, usual = 30000, sells = nil }), nil, "merchant item must sell")
eq(L.MerchantFlip({ cost = 3500, usual = 30000, sells = "fast", stock = 0 }), nil, "out of stock does not count")
eq(L.MerchantFlip({ cost = 3500, usual = 4000, sells = "fast" }), nil, "small merchant gain")
eq(L.MerchantFlip({ cost = 100, usual = 1500, sells = "fast" }), nil, "19s is under the 20s floor")
local mark = L.VendorMark({ plans, { name = "Heavy Silken Thread", cost = 400, usual = 5000, sells = "fast" },
  { name = "Thread", cost = 400, usual = 500, sells = "fast" } })
eq(mark.items, 2, "mark counts two items")
eq(mark.why, "Plans: Golden Scale Coif +1", "mark why")
eq(mark.gain > 25000, true, "mark gain summed")
eq(L.VendorMark({ { name = "x", cost = 400, usual = 500, sells = "fast" } }), nil, "no mark without gain")
eq(L.VendorMark(nil), nil, "mark nil")

-- Ledger -----------------------------------------------------------------
local prices = {
  [3860] = { ah = 1400, sells = "fast" },            -- Mithril Bar
  [3466] = { ah = 2000, vendor = 400 },             -- Strong Flux
  [7912] = { ah = 300, sells = "slow" },             -- Solid Stone
  [7966] = { ah = 1500, sells = "fast" },            -- Solid Grinding Stone
  [7922] = { ah = 90000, sells = "slow" },           -- a plate chest
  [9999] = {},                                       -- unknown
}
local function price(id) return prices[id] end
local stoneRecipe = { out = 7966, n = 1, r = { { id = 7912, q = 1 } } }
local r = L.RecipeProfit(stoneRecipe, price)
eq(r.cost, 300, "recipe cost"); eq(r.sells, 1500, "recipe sells")
near(r.profit, 1500 * 0.95 - 300, "recipe profit after cut"); eq(r.signal, "Make", "recipe make")
local chest = { out = 7922, n = 1, r = { { id = 3860, q = 14 }, { id = 3466, q = 2 } } }
r = L.RecipeProfit(chest, price)
eq(r.cost, 14 * 1400 + 2 * 400, "vendor reagent at vendor cost"); eq(r.signal, "Make", "chest makes money")
r = L.RecipeProfit({ out = 7966, n = 1, r = { { id = 3860, q = 2 } } }, price)
eq(r.signal, "Skip", "loss is skip")
r = L.RecipeProfit({ out = 7966, n = 1, r = { { id = 9999, q = 1 } } }, price)
eq(r.incomplete, true, "unknown reagent flagged"); eq(r.signal, "Wait", "unknown reagent waits")
r = L.RecipeProfit({ out = 9999, n = 1, r = {} }, price)
eq(r.signal, "Skip", "no product price is skip")
r = L.RecipeProfit({ out = 7966, n = 1, r = { { id = 7912, q = 4 } } }, price)
eq(r.signal, "Wait", "small margin waits")
r = L.RecipeProfit({ out = 3466, n = 1, r = { { id = 7912, q = 1 } } }, price)
eq(r.signal, "Wait", "product without sell evidence waits")
-- 0.3.6: live prices and own stock in the recipe cost; the product at min(live, level)
local livePrices = {
  [2771] = { ah = 1400, now = 1370, liveAt = 1000, sells = "fast" },   -- Mithril Ore, live 13s70
  [3860] = { ah = 1280, now = 1450, level = 1400, liveAt = 2000, sells = "fast" }, -- Mithril Bar: live 14s50, level 14s
}
local function livePrice(id) return livePrices[id] end
local smelt = { out = 3860, n = 1, r = { { id = 2771, q = 1 } } }
local rs = L.RecipeProfit(smelt, livePrice)
eq(rs.cost, 1370, "reagent at the live minimum when he must buy it")
eq(rs.unit, 1400, "product at the lower of live and the analyser's level"); eq(rs.sells, 1400, "sells per craft")
near(rs.profit, 1400 * 0.95 - 1370, "profit from live figures"); eq(rs.liveAt, 1000, "the oldest live price used")
local rsStock = L.RecipeProfit(smelt, livePrice, nil, function(id) return id == 2771 and 20 or 0 end)
near(rsStock.cost, 1370 * 0.95, "own stock at what it would fetch")
eq(rsStock.profit > rs.profit, true, "smelting his own ore pays better than buying ore")
local partial = L.RecipeProfit({ out = 3860, n = 1, r = { { id = 2771, q = 4 } } }, livePrice, nil, function() return 1 end)
near(partial.cost, 1370 * 0.95 + 3 * 1370, "one held unit at its value, three bought")
local noLive = L.RecipeProfit(smelt, function(id) return { ah = livePrices[id].ah, sells = "fast" } end)
eq(noLive.cost, 1400, "no live price: the usual"); eq(noLive.liveAt, nil, "nothing live")
local levelOnly = L.RecipeProfit(smelt, function(id) if id == 3860 then return { level = 1200, sells = "fast" } end return livePrices[id] end)
eq(levelOnly.unit, 1200, "no live product price: the analyser's level")
-- vendor flips from live minimums
eq(L.VendorFlip(1450, 1200), nil, "live above the vendor: no flip")
eq(L.VendorFlip(900, 1200).gain, 300, "live under the vendor: a flip at once")
local rows = L.RankRecipes({ { signal = "Skip", profit = -5, name = "a" }, { signal = "Make", profit = 10, name = "b" },
  { signal = "Make", profit = 50, name = "c" }, { signal = "Wait", profit = 1, name = "d" } })
eq(rows[1].name, "c", "make first by profit"); eq(rows[2].name, "b", "then make"); eq(rows[4].name, "a", "skip last")

-- Sell word -----------------------------------------------------------------
eq(L.SellWord(1395, 1422, 10, "fast"), "Post", "at usual: post")
eq(L.SellWord(700, 1422, 10, "fast"), "Hold", "half of usual: hold")
eq(L.SellWord(1200, 1422, 10, "fast"), "Post", "84% and sells fast: post")
eq(L.SellWord(1200, 1422, 10, "slow"), "Hold", "84% and slow: hold")
eq(L.SellWord(1200, 1422, 10, nil), "Hold", "84% unknown: hold")
eq(L.SellWord(nil, 1422, 10, nil), "Post", "nothing listed: post")
eq(L.SellWord(100, 150, 200, "fast"), "Vendor", "vendor beats the AH")
eq(L.SellWord(nil, nil, 200), "Vendor", "no AH data, vendor price: vendor")
eq(L.SellWord(nil, nil, 0), nil, "no data at all")
eq(L.SellWord(5000, 5000, 100, "fast", true), "Vendor", "soulbound: vendor")
eq(L.SellWord(5000, 5000, 0, "fast", true), nil, "soulbound and worthless")

-- Data addon -----------------------------------------------------------------
local now = 1700000000
local data = {
  version = 1, updated = now - 2400, source = "auctionator",
  items = { [3860] = { usual = 1400, now = 1395, q = 558, days = 12, sold = 40, sells = "fast", trend = "flat", post = 1450, floor = 1100, note = "Sell before Tuesday" } },
  advice = {
    sell = { { id = 3860, why = "At usual", gain = 500, act = "post", qty = 12, price = 1450, call = "c1" } },
    buy = { { id = 7966, why = "Half price", gain = 900, act = "buy", qty = 20, price = 600, call = "c2" },
            { id = 2772, why = "Expired", gain = 100, ["until"] = now - 1, call = "c3" },
            { id = 2771, why = "Detour", gain = 50, tier = 2, call = "c4" },
            { id = 2770, why = "Full goblin", gain = 40, tier = 3, call = "c5" } },
    craft = { { recipe = "r1", why = "Make", gain = 300 } },
    farm = { { id = 3858, why = "Mithril up", gain = 20000 } },
    notes = { "Mithril up 20%", "Quiet Sunday", "Third", "Fourth" },
  },
  vendors = { [1234] = { gain = 30000, items = { 7995 } } },
  budget = 120000,
}
local d = L.ReadData(data, now)
eq(d.age, 2400, "data age"); eq(d.fresh, true, "data fresh")
eq(d.vendors[1234].gain, 30000, "vendors read")
eq(L.ReadData({ version = 2 }, now), nil, "wrong version")
eq(L.ReadData(nil, now), nil, "no data")
eq(L.ReadData({ version = 1, updated = now - 4 * 3600, items = {} }, now).fresh, false, "old data not fresh")
local counts = L.AdviceCounts(d.advice)
eq(counts.sell, 1, "count sell"); eq(counts.buy, 4, "count buy"); eq(counts.hold, 0, "count hold"); eq(counts.farm, 1, "count farm")
local brief = L.BriefingRows(counts)
eq(#brief, 4, "briefing rows skip zeros"); eq(brief[1].label, "Sell", "briefing first"); eq(brief[2].n, 4, "briefing buy count")
eq(L.Freshest({ { name = "a", updated = 10 }, nil, { name = "b", updated = 20 } }).name, "b", "freshest")
eq(L.Freshest({}), nil, "freshest none")
local notes = L.Notes(d.advice)
eq(#notes, 3, "three notes at most"); eq(notes[1], "Mithril up 20%", "first note")
eq(L.ItemNote(d.items[3860]), "Post 14s 50c \194\183 Min 11s \194\183 Sell before Tuesday", "item note")
eq(L.ItemNote({}), nil, "empty item note")

-- Calls -----------------------------------------------------------------------
local calls = L.Calls(d.advice, now, { c1 = { state = "done", done = now - 100, t = now - 100, paid = 0 } })
eq(#calls, 6, "expired call dropped, all tiers without a mode")
eq(#L.Calls(d.advice, now, nil, nil, 1), 4, "Adventure: tier 1 only")
eq(#L.Calls(d.advice, now, nil, nil, 2), 5, "Detours: tiers 1-2")
eq(#L.Calls(d.advice, now, nil, nil, 3), 6, "Goblin: everything")
eq(L.Mode(nil), 1, "mode default"); eq(L.Mode("3"), 3, "mode from string"); eq(L.Mode(7), 1, "bad mode is Adventure")
eq(L.InMode(nil, 1), true, "missing tier is 1"); eq(L.InMode(2, 1), false, "tier 2 hidden in Adventure")
local many = { buy = {} }
for i = 1, 10 do many.buy[i] = { id = i, gain = i, call = "m" .. i } end
eq(#L.Calls(many, now, nil, nil, 1), 4, "Adventure keeps four calls")
eq(L.Calls(many, now, nil, nil, 1)[1].call, "m10", "the best four")
eq(#L.Calls(many, now, nil, nil, 2), 8, "Detours keeps eight")
eq(#L.Calls(many, now, nil, nil, 3), 10, "Goblin keeps all")
calls = L.Calls(d.advice, now, { c1 = { state = "done", done = now - 100, t = now - 100, paid = 0 } }, nil, 1)
eq(calls[1].call, "c2", "best open call first"); eq(calls[#calls].call, "c1", "done last")
eq(calls[2].key, "craft", "craft call next by gain"); eq(calls[3].key, "farm", "farm after the market calls")
eq(L.CallText(calls[1]), "Buy 20 \194\183 \226\137\164 6s", "buy call text")
eq(L.CallText(calls[#calls]), "Post 12 \194\183 14s 50c", "post call text")
eq(L.CallText({ key = "craft", qty = 5 }), "Craft 5", "craft call text")
eq(L.CallText({ key = "vendor", act = "visit" }), "Visit", "visit call text")
local probe = L.Calls({ sell = { { id = 1, act = "post", test = true, qty = 2, price = 4500, call = "p1" }, { id = 2, act = "test", qty = 1, price = 100, call = "p2" } } }, now)
eq(probe[1].test, true, "test flag read"); eq(probe[2].act, "post", "act test is a post alias"); eq(probe[2].test, true, "alias flags the probe")
eq(L.CallText(probe[1]), "Post 2 \194\183 45s", "probe reads as a post"); eq(L.CallTag(probe[1]), "Try", "probe tag"); eq(L.CallTag(calls[1]), nil, "no tag on a plain call")
eq(L.PlanText({ plan = { gph = 12000 } }, 3), "Plan \194\183 ~1g 20s/h", "plan line"); eq(L.PlanText({}, 3), nil, "no plan")
eq(L.PlanText({ plan = { gph = 12000 } }, 1), nil, "the single plan is Goblin's only")
local heldCalls = L.Calls({ hold = { { id = 1, call = "h1" }, { id = 2, call = "h2" }, { id = 3, call = "h3" }, { id = 4, call = "h4" }, { id = 5, call = "h5" } },
  buy = { { id = 6, call = "b1", gain = 1 }, { id = 7, call = "b2", gain = 2 } } }, now, nil, nil, 1)
eq(#heldCalls, 7, "holds do not use Adventure's cap slots"); eq(heldCalls[1].call, "b2", "actionable before holds")
local actable, holds = L.SplitHolds(heldCalls)
eq(#actable, 2, "two actionable"); eq(#holds, 5, "five holds")
eq(L.TrackerLine({ key = "buy", act = "buy", qty = 20, price = 900 }, "Mithril Bar"), "Buy 20 Mithril Bar \194\183 \226\137\164 9s", "tracker line")
eq(L.TrackerLine({ key = "vendor", act = "visit", name = "Kazan" }), "Visit Kazan", "tracker visit line")
eq(L.CallsBrief(calls), "2 calls \194\183 ~2 min \194\183 +12s", "calls brief leaves farming out of the count and sums")
local planAdvice = { buy = { { id = 1, call = "a", gain = 100, mins = 1 }, { id = 2, call = "b", gain = 50, mins = 1 } },
  hold = { { id = 3, call = "h", gain = 900 } }, farm = { { id = 4, call = "f", gain = 50000, mins = 60 } },
  plan = { order = { "b", "zzz", "a" }, gph = 20000 } }
local planCalls = L.Calls(planAdvice, now, nil, nil, 3)
eq(L.CallsBrief(planCalls, nil, 3), "2 calls \194\183 ~2 min \194\183 +1s 50c", "no plan: holds and farm left out")
eq(L.CallsBrief(planCalls, L.Plan(planAdvice, 3), 3, planAdvice), "Plan \194\183 ~2 min \194\183 +1s 50c \194\183 ~2g/h", "plan brief from its own rows when it gives no figures")
eq(L.CallsBrief(planCalls, { mins = 12, gain = 30000 }, 3), "Plan \194\183 ~12 min \194\183 +3g", "plan brief from its own figures")
eq(L.CallsBrief(planCalls, L.Plan(planAdvice, 1), 1), "2 calls \194\183 ~2 min \194\183 +1s 50c", "plan ignored outside Goblin mode")
-- one plan per mode
local perMode = { plans = { [1] = { order = { "a" }, mins = 1, gain = 100 }, [2] = { order = { "a", "b" }, mins = 2, gain = 150 }, [3] = { mins = 30, gain = 50000, gph = 100000 } }, plan = { mins = 99 } }
eq(L.Plan(perMode, 1).mins, 1, "Adventure plan"); eq(L.Plan(perMode, 2).mins, 2, "Detours plan"); eq(L.Plan(perMode, 3).mins, 30, "Goblin plan over the old field")
eq(L.Plan({ plans = { ["2"] = { mins = 5 } } }, 2).mins, 5, "string keys read")
eq(L.Plan({ plans = {}, plan = { mins = 9 } }, 3).mins, 9, "fallback to plan in Goblin mode"); eq(L.Plan({ plans = {}, plan = { mins = 9 } }, 1), nil, "no fallback in Adventure")
eq(L.CallsBrief(planCalls, L.Plan(perMode, 1), 1, perMode), "Plan \194\183 ~1 min \194\183 +1s", "Adventure plan brief")
eq(select(2, L.PlanOrder(planCalls, L.Plan(perMode, 2))), 2, "Detours order")
local ordered, nPlan = L.PlanOrder(planCalls, L.Plan(planAdvice, 3))
eq(nPlan, 2, "two plan calls"); eq(ordered[1].call, "b", "plan order first"); eq(ordered[2].call, "a", "then the next"); eq(#ordered, 3, "the rest follow, the hold left out")
eq(select(2, L.PlanOrder(planCalls, nil)), 0, "no plan, no order")
eq(L.Plan({}, 3), nil, "no plan table"); eq(L.Plan(nil, 3), nil, "no advice")
calls = L.Calls(d.advice, now, { c1 = { state = "done", done = now - 100, t = now - 100, paid = 0 } })
eq(L.CallsBrief({}), nil, "no calls brief")
eq(L.CallsBrief({ { gain = 0 } }), "1 call", "one call no gain")
eq(L.Calls({ buy = { { id = 1, call = "n", note = "If you have", risk = "high" } } }, now)[1].risk, "high", "risk read")
eq(L.Calls({ buy = { { id = 1, call = "n", note = "If you have" } } }, now)[1].note, "If you have", "note read")
-- Pass and Later
local outcomes = {}
L.SetCallState(outcomes, "c2", "pass", now)
L.SetCallState(outcomes, "farm:3858", "later", now)
eq(outcomes.c2.state, "pass", "pass saved"); eq(outcomes.c2.done, nil, "pass is not done")
calls = L.Calls(d.advice, now, outcomes, now - 600, 1)
eq(#calls, 2, "passed and later calls hidden")
calls = L.Calls(d.advice, now, outcomes, now + 1, 1)
eq(#calls, 3, "later call back next session")
L.SetCallState(outcomes, "c2", "done", now, { paid = 12000, qty = 20 })
eq(outcomes.c2.done, now, "done time"); eq(outcomes.c2.paid, 12000, "done extra saved")
eq(L.SetCallState(nil, "x", "done", now), nil, "set state without store")
local profit2 = L.CallsProfit({ a = { state = "pass", t = now }, b = { state = "done", done = now, paid = 100, got = 300 } })
eq(profit2, 185, "passed calls do not count as profit")
-- A flip: buy call held, then a sell call linked with from
local flipOut = {}
L.SetCallState(flipOut, "b1", "done", now - 86400, { id = 7966, paid = 12000, qty = 20 })
local holding = L.Holding(flipOut)
eq(#holding, 1, "bought units are held"); eq(holding[1].qty, 20, "held qty"); eq(holding[1].paid, 12000, "held paid")
eq(L.HeldFor(flipOut, 7966), "b1", "bag item is held for its call"); eq(L.HeldFor(flipOut, 1), nil, "other item not held")
eq(L.CallsProfit(flipOut), 0, "a buy alone is not profit yet")
L.SetCallState(flipOut, "s1", "done", now, { from = "b1", got = 27000, qty = 20 })
flipOut.b1.sold = now
eq(#L.Holding(flipOut), 0, "sold: nothing held")
eq(L.CallsProfit(flipOut), 25650 - 12000, "flip profit = net - the buy's paid")
eq(L.HeldFor(flipOut, 7966), nil, "sold item no longer held")
local profit, n = L.CallsProfit({ a = { done = now, paid = 1000, got = 1500 }, b = { done = now - 10 * 86400, paid = 100, got = 50 }, c = { done = now } }, now - 7 * 86400)
eq(profit, 425, "calls profit this week is net of the cut"); eq(n, 1, "calls counted")
eq(L.CallsProfit({ a = { done = now, paid = 1000, gross = 1500, net = 1425 } }), 425, "stored net wins")
eq(L.Net(1500), 1425, "net"); eq(L.Net(nil), nil, "net nil")
eq(#L.Calls(nil, now), 0, "calls nil empty")

-- The day's calls: seen, grouped, history
local dayStart = L.DayStart(now, os.date)
eq(dayStart <= now and now - dayStart < 86400, true, "day start is today's midnight")
local seen = {}
local shown = L.Calls(d.advice, now, nil, nil, 3)
eq(L.Seen(seen, shown, now), 6, "six calls remembered"); eq(L.Seen(seen, shown, now), 0, "nothing new the second time")
eq(seen.c2.name == nil and seen.c2.act == "buy" and seen.c2.qty == 20, true, "seen keeps the call's words")
seen.old = { t = now - 20 * 86400, act = "buy" }
seen.yday = { t = dayStart - 3600, act = "buy", gain = 5 }
local dayOut = {}
L.SetCallState(dayOut, "c2", "done", now, { paid = 100 })
L.SetCallState(dayOut, "c4", "pass", now)
L.SetCallState(dayOut, "c5", "later", now)
L.SetCallState(dayOut, "yday", "done", dayStart - 1800)
local currentCalls = {}
for _, c in ipairs(L.Calls(d.advice, nil, nil, nil, 3)) do currentCalls[c.call] = c end
currentCalls["c1"] = nil -- the analyser dropped the sell call
local groups = L.GroupCalls(seen, dayOut, currentCalls, now, dayStart)
eq(#groups.done, 1, "one done today"); eq(groups.done[1].call, "c2", "the done one")
eq(#groups.pass, 1, "one passed"); eq(#groups.later, 1, "one later")
eq(#groups.expired, 1, "dropped call is expired"); eq(groups.expired[1].call, "c1", "the dropped one")
eq(#groups.open, 2, "farm and craft still open")
eq(groups.open[1].call, "farm:3858", "open sorted by gain")
local history = L.History(seen, dayOut, now, dayStart, 7)
eq(#history, 1, "one past day with calls"); eq(history[1].label, "Yesterday", "yesterday"); eq(history[1].seen, 1, "seen yesterday"); eq(history[1].done, 1, "done yesterday")
L.PruneSeen(seen, now, 14)
eq(seen.old, nil, "old seen pruned"); eq(seen.yday ~= nil, true, "yesterday kept")
eq(L.Seen(nil, shown, now), 0, "seen without a store")

-- Rules from the analyser
local rules = L.RulesFrom({ cut = 0.95, minGain = 700, buyRatio = 0.6, vendorRatio = 2.5, odd = 3, bad = "x" })
eq(rules.minGain, 700, "rule taken"); eq(rules.discount > 0.39 and rules.discount < 0.41, true, "buyRatio becomes a discount")
eq(rules.merchantRatio, 2.5, "vendorRatio mapped"); eq(rules.odd, 3, "unknown number kept"); eq(rules.bad, nil, "strings dropped")
eq(rules.minDays, L.Rules.minDays, "fallback for the rest"); eq(L.RulesFrom(nil).minLot, L.Rules.minLot, "no rules: fallback")
eq(L.Deal(L.Stats(stone, 2518), 600, "fast", rules) ~= nil, true, "deal with given rules")
-- Alts: who
local mine, others = L.SplitCalls({ { call = "a" }, { call = "b", who = "alberich-x" }, { call = "c", who = "alt-y" } }, "alberich-x")
eq(#mine, 2, "my calls"); eq(#others, 1, "other character's calls"); eq(others[1].call, "c", "the alt's call")
eq(L.CallText({ key = "buy", act = "learn", price = 5000 }), "Get \194\183 50s", "learn call text")
eq(L.Calls({ buy = { { id = 1, mins = 7, call = "m" } } }, now)[1].minutes, 7, "mins read")
eq(L.Calls({ craft = { { id = 1, act = "learn", where = "Orgrimmar", call = "l" } } }, now)[1].act, "learn", "learn call in craft")
eq(L.Calls({ learn = { { id = 1, call = "l2" } } }, now)[1].act, "learn", "learn list implies the act")

-- Inventory, sales, misc -------------------------------------------------------
local inv = { bags = { [3860] = 20 }, bank = { [3860] = 5 }, mail = {}, auctions = { [3860] = { n = 10, price = 1400 } } }
eq(L.Holdings(inv, 3860), 35, "holdings summed"); eq(L.Holdings(inv, 1), 0, "holdings none"); eq(L.Holdings(nil, 1), 0, "holdings nil")
local count, recent = L.SalesSummary({ c = 2, m = 3, last = now - 86400 }, now)
eq(count, 3, "sales count is the larger"); eq(recent, true, "sales recent")
count, recent = L.SalesSummary({ c = 1, last = now - 30 * 86400 }, now)
eq(recent, false, "old sale not recent")
eq(L.SalesSummary(nil, now), 0, "no sales")
local pattern = L.Pattern("A buyer has been found for your auction of %s.")
eq(("A buyer has been found for your auction of Mithril Bar."):match(pattern), "Mithril Bar", "sold line parsed")
eq(("Something else."):match(pattern), nil, "other line ignored")
eq(L.Pattern(nil), nil, "pattern nil")
local removed = L.Pattern("Auction cancelled: %s (%d)")
local rName, rCount = ("Auction cancelled: Mithril Bar (20)"):match(removed)
eq(rName, "Mithril Bar", "cancelled subject name"); eq(rCount, "20", "cancelled subject count")
eq(L.MailKey("Mithril Bar", "Buyer", 1400), "Mithril Bar|Buyer|1400", "mail key")
-- The same mail read on three visits over two days is one sale; another sale of the same kind a day later is new.
local seen = {}
local mailBase = L.MailKey("Mithril Bar", "Buyer", 1400)
local expires = now + 29.97 * 86400
eq(L.MailSeen(seen, mailBase, expires, now), false, "first read counts")
eq(L.MailSeen(seen, mailBase, expires - 600, now + 600), true, "read again minutes later: seen")
eq(L.MailSeen(seen, mailBase, expires + 1800, now + 86400), true, "read again a day later (an hour off): seen")
eq(L.MailSeen(seen, mailBase, expires + 86400, now + 86400), false, "a second identical sale a day later: new")
eq(L.MailSeen(nil, mailBase, expires, now), true, "no store: treated as seen")
-- Held buys: the oldest closes first; old outcomes are pruned, held or not.
local heldCalls = {
  ["buy:a"] = { state = "done", id = 3860, paid = 100, done = now - 300 },
  ["buy:b"] = { state = "done", id = 3860, paid = 100, done = now - 900 },
  ["buy:c"] = { state = "done", id = 3860, paid = 100, done = now - 100, sold = now },
  ["buy:old"] = { state = "pass", t = now - 100 * 86400 },
  ["buy:oldheld"] = { state = "done", id = 2840, paid = 50, done = now - 95 * 86400 },
  bad = 5,
}
eq((L.HeldFor(heldCalls, 3860)), "buy:b", "oldest held buy first")
L.PruneCalls(heldCalls, now, 90)
eq(heldCalls["buy:old"], nil, "old pass pruned"); eq(heldCalls["buy:oldheld"], nil, "old held pruned"); eq(heldCalls.bad, nil, "junk pruned")
eq(heldCalls["buy:a"] ~= nil and heldCalls["buy:c"] ~= nil, true, "recent calls kept")
eq(L.PostDeposit(100, 20, 24), 1200, "deposit: 60% of 100c x 20 units at 24 h")
eq(L.PostDeposit(100, 1, 2), 5, "deposit: 5% of 100c for 2 h (measured)")
eq(L.PostDeposit(nil, 5, 8), 0, "deposit: no vendor price")
eq(L.NpcID("Creature-0-4234-1-123-3344-000A1B2C3D"), 3344, "npc id")
eq(L.NpcID("Player-1234-0005ABCD"), nil, "player guid is not an npc")
eq(L.NpcID(nil), nil, "npc id nil")
local merchant = { items = { [7995] = { cost = 3500, stack = 1, limited = 1 }, [4291] = { cost = 400, stack = 1 } } }
local list = L.MerchantItems(merchant, function(id)
  if id == 7995 then return { ah = 30000, anchor = 30000, sells = "slow", sellPrice = 875 } end
  return { ah = 5000, level = 5000, sells = "fast" }
end, function(id) return id == 7995 and "Plans" or "Thread" end)
eq(#list, 2, "merchant items listed"); eq(list[1].name, "Plans", "merchant items sorted by name")
eq(list[1].stock, 1, "limited stock kept"); eq(list[2].stock, nil, "unlimited stock nil")
eq(L.VendorMark(list).items, 2, "saved merchant marks")
eq(L.SessionGain(1000, 1500), 500, "session gain"); eq(L.SessionGain(nil, 1), nil, "session gain nil")
local page, p, pages = L.Page({ 1, 2, 3, 4, 5 }, 2, 2)
eq(#page, 2, "page rows"); eq(page[1], 3, "page content"); eq(pages, 3, "page count")
page, p = L.Page({ 1, 2 }, 9, 8)
eq(p, 1, "page clamped"); eq(#page, 2, "page clamped rows")

-- 0.3.3: the row verb, holds out of the tracker, the keep predicate, the shrinking plan brief
eq(L.CallVerb({ act = "post", qty = 12, price = 1450 }), "Post 12", "verb and count, no price")
eq(L.CallVerb({ key = "vendor", act = "visit" }), "Visit", "verb alone")
eq(L.CallText({ act = "post", qty = 12, price = 1450 }), "Post 12 \194\183 14s 50c", "call text still carries the price")
local holdAdvice = { sell = { { id = 1, call = "s1", gain = 100, mins = 1 }, { id = 2, call = "s2", gain = 50, mins = 1 } },
  hold = { { id = 3, call = "h1", gain = 900 }, { id = 4, call = "h2" } },
  plans = { [1] = { order = { "s1", "s2" }, mins = 7, gain = 777 } } }
local held = { [1] = true, [3] = true }
local kept = L.Calls(holdAdvice, now, nil, nil, 1, function(row, act)
  if act == "post" or act == "hold" then return held[row.id] == true end
  return true
end)
eq(#kept, 2, "keep: posts and holds of items not held are dropped")
eq(kept[1].call, "s1", "kept post"); eq(kept[2].call, "h1", "kept hold")
local keptDone = L.Calls(holdAdvice, now, { s2 = { state = "done", done = now, t = now } }, nil, 1, function() return false end)
eq(#keptDone, 1, "a done call stays whatever keep says"); eq(keptDone[1].call, "s2", "the done one")
local openOrder, nOrder = L.PlanOrder(kept, L.Plan(holdAdvice, 1))
eq(#openOrder, 1, "holds are not tracker lines"); eq(nOrder, 1, "one plan call open")
eq(L.CallsBrief(kept, L.Plan(holdAdvice, 1), 1, holdAdvice, nil), "Plan \194\183 ~7 min \194\183 +7s 77c", "part of the plan hidden by keep: nothing done, the plan's own figures")
local allOpen = L.Calls(holdAdvice, now, nil, nil, 1)
eq(L.CallsBrief(allOpen, L.Plan(holdAdvice, 1), 1, holdAdvice), "Plan \194\183 ~7 min \194\183 +7s 77c", "whole plan open: the plan's own figures")
local bothDone = { s1 = { state = "done", done = now, t = now }, s2 = { state = "done", done = now, t = now } }
local noneOpen = L.Calls(holdAdvice, now, bothDone, nil, 1)
eq(L.CallsBrief(noneOpen, L.Plan(holdAdvice, 1), 1, holdAdvice, bothDone), nil, "plan all done: no brief")
eq(L.CallsBrief(allOpen, { mins = 12, gain = 30000 }, 1, holdAdvice), "Plan \194\183 ~12 min \194\183 +3g", "a plan without an order keeps its figures")
-- 0.3.4: the plan's figures minus the done calls, from the plan's own rows (farm, visit and
-- merchant rows the sheet does not show count too)
local realish = {
  buy = { { id = 10, call = "b1", gain = 10000, mins = 1 }, { id = 11, call = "b2", gain = 6000, mins = 1 } },
  farm = { { id = 2772, call = "f1", gain = 30000, mins = 40, why = "Iron" } },
  vendor = { { call = "v1", act = "visit", gain = 2600, mins = 8, npc = 5 } },
  sell = { { id = 10, call = "p1", gain = 0, mins = 1 } },
  plans = { [3] = { order = { "f1", "b1", "v1", "b2", "p1" }, mins = 55, gain = 48600, gph = 53800 },
            [2] = { order = { "f1", "b1", "v1", "b2" }, mins = 55, gain = 48600 } },
}
-- the sheet hides farm and the visit (keep-filter / held items): the brief must not shrink
local shownOnly = L.Calls(realish, now, nil, nil, 3, function(row, act) return act == "buy" end)
eq(#shownOnly, 2, "only the buys are on the sheet")
eq(L.CallsBrief(shownOnly, L.Plan(realish, 3), 3, realish, {}), "Plan \194\183 ~55 min \194\183 +4g 86s \194\183 ~5g 38s/h", "nothing done: the plan's own mins, gain and gph")
eq(L.CallsBrief(shownOnly, L.Plan(realish, 2), 2, realish, {}), "Plan \194\183 ~55 min \194\183 +4g 86s", "Detours too")
local oneDone = { b1 = { state = "done", done = now, t = now } }
eq(L.CallsBrief(shownOnly, L.Plan(realish, 3), 3, realish, oneDone), "Plan \194\183 ~54 min \194\183 +3g 86s \194\183 ~5g 38s/h", "one buy done: its mins and gain come off the plan's figures")
local farmDone = { f1 = { state = "done", done = now, t = now }, v1 = { state = "done", done = now, t = now } }
eq(L.CallsBrief(shownOnly, L.Plan(realish, 3), 3, realish, farmDone), "Plan \194\183 ~7 min \194\183 +1g 60s \194\183 ~5g 38s/h", "farm and visit done though never shown: taken off too")
local minutesLeft, gainLeft, doneN, totalN = L.PlanLeft(L.Plan(realish, 3), realish, farmDone)
eq(minutesLeft, 7, "plan minutes left"); eq(gainLeft, 16000, "plan gain left"); eq(doneN, 2, "two done"); eq(totalN, 5, "five in the plan")
eq(L.AdviceRows(realish).v1.act, "visit", "advice rows by call id"); eq(L.AdviceRows(realish)["sell:10"], nil, "rows with ids keep their ids")
eq(next(L.AdviceRows(nil)), nil, "no advice, no rows")

-- The pad on the 9-row list --------------------------------------------------
local function click() end
local function list(spec)
  -- "L" a label section, "S" a section with a click, "r" a row
  local out = {}
  for c in spec:gmatch(".") do
    out[#out + 1] = c == "L" and { section = true } or c == "S" and { section = true, onClick = click } or {}
  end
  return out
end
local o, t
local twelve = list("Lrrrrrrrrrrr")
o, t = L.PadStep(twelve, 0, 9, 5, 1); eq(o, 0, "step down inside: no scroll"); eq(t, 6, "step down inside: next row")
o, t = L.PadStep(twelve, 0, 9, 9, 1); eq(o, 1, "step down at the edge: scroll one"); eq(t, 10, "step down at the edge: row 10")
o, t = L.PadStep(twelve, 3, 9, 12, 1); eq(o, nil, "step down past the end: nothing")
o, t = L.PadStep(twelve, 0, 9, 2, -1); eq(o, nil, "step up over the top label: nothing")
o, t = L.PadStep(twelve, 3, 9, 4, -1); eq(t, 3, "step up at the edge: row 3"); eq(o, 2, "step up at the edge: scroll one")
o, t = L.PadStep(list("rrrrrrrrrrLrr"), 4, 9, 12, -1); eq(t, 10, "step up over a label"); eq(o, 4, "no scroll needed")
o, t = L.PadStep(list("rrrrLrrrrrrrr"), 6, 9, 7, -1); eq(t, 6, "up to a row under a label"); eq(o, 4, "its label shown too")
o, t = L.PadStep(list("rS"), 0, 9, 1, 1); eq(t, 2, "a section with a click is focused")

local today = list("LrrrLrrSrrLrrrrr")
o, t = L.PadGroup(today, 0, 9, 2, 1); eq(t, 6, "next group: its first row"); eq(o, 4, "next group at the top")
o, t = L.PadGroup(today, 4, 9, 6, 1); eq(t, 8, "next group: a clickable section itself"); eq(o, 7, "the clickable section at the top")
o, t = L.PadGroup(today, 7, 9, 13, -1); eq(t, 12, "back from inside: the group's head"); eq(o, 7, "the head shown")
o, t = L.PadGroup(today, 7, 9, 12, -1); eq(t, 8, "back at a head: the previous group"); eq(o, 7, "the previous group at the top")
o, t = L.PadGroup(today, 4, 9, 6, -1); eq(t, 2, "back over a label: the first group"); eq(o, 0, "back: the top")
o, t = L.PadGroup(today, 0, 9, 2, -1); eq(o, nil, "back from the first group: nothing")
o, t = L.PadGroup(today, 7, 9, 14, 1); eq(o, nil, "next from the last group: nothing")
local deals = list("rrrrrrrrrrrrrrrrrrrr")
o, t = L.PadGroup(deals, 0, 9, 3, 1); eq(o, 9, "page down"); eq(t, 12, "page down keeps the row's place")
o, t = L.PadGroup(deals, 9, 9, 12, 1); eq(o, 11, "page down at the end"); eq(t, 20, "the last row")
o, t = L.PadGroup(deals, 11, 9, 20, 1); eq(o, nil, "page down at the bottom: nothing")
o, t = L.PadGroup(deals, 11, 9, 14, -1); eq(o, 2, "page up"); eq(t, 5, "page up keeps the row's place")
o, t = L.PadGroup(list("rrr"), 0, 9, 1, 1); eq(o, nil, "a short list has no pages")
local on, word = L.PadGroups(today, 9); eq(on, true, "sections: groups"); eq(word, "Groups", "sections: the word")
on, word = L.PadGroups(deals, 9); eq(on, true, "a long list: pages"); eq(word, "Pages", "a long list: the word")
on = L.PadGroups(list("rrr"), 9); eq(on, false, "a short list: no L2 / R2")
eq(L.PadFocusable({ section = true }), false, "a label is never focused")

-- 0.7.0: after two expiries the post never asks more than the live low; the vendor takes it when he pays as much
local function post(price, floor) return { act = "post", key = "sell", id = 3860, qty = 20, price = price, floor = floor, gain = 1 } end
local rp = L.Reprice(post(1400, 1100), { now = 1450, source = "live", at = 5 }, { held = 20, sellPrice = 350, expiries = 2 })
eq(rp.price, 1449, "two expiries: just under the live low, never the analyser's higher ask"); eq(rp.why, "Expired twice", "the row says why")
rp = L.Reprice(post(1500, 1100), { now = 1450, source = "live" }, { held = 20, sellPrice = 350, expiries = 2 })
eq(rp.price, 1449, "the analyser asked 15s over a 14s50 low: capped under the low"); eq(rp.analyserPrice, 1500, "its ask kept aside")
local once = L.Reprice(post(1500, 1100), { now = 1450, source = "live" }, { held = 20, sellPrice = 350, expiries = 1 })
eq(once.price, 1449, "one expiry: priced like any post, 1c under the live low"); eq(once.why, nil, "and nothing to say about it")
rp = L.Reprice(post(1400, 1100), { now = 1300, source = "live" }, { held = 20, sellPrice = 1200, expiries = 3 })
eq(rp.act, "vendor", "the vendor pays about the net of 12s99: vendor it"); eq(rp.price, 1200, "at the vendor's price"); eq(rp.gain, 24000, "the lot's vendor gain"); eq(rp.expiries, 3, "the count carried")
eq(L.Reprice(post(1400, 1100), { now = 1300, source = "live" }, { held = 20, sellPrice = 1200, expiries = 1 }).act, "post", "one expiry: still a post")
eq(L.Reprice(post(1400, 1100), { now = 1300, source = "live" }, { held = 20, sellPrice = 900, expiries = 2 }).act, "post", "the vendor pays too little: reprice instead")
rp = L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 20, sellPrice = 200, expiries = 2 })
eq(rp.act, "hold", "under the floor, vendor pays little: stop (hold)")
eq(L.Reprice(post(1400, 1100), { now = 1050, source = "live" }, { held = 20, sellPrice = 950, expiries = 2 }).act, "vendor", "under the floor and the vendor pays as much: vendor")
eq(L.Reprice(post(1400, 1100), { now = 1100, source = "live" }, { held = 20, expiries = 2 }).price, 1100, "the live low at the floor: the floor, never above the low")

-- 0.7.0: the order at the house, wins in a row, what the stock is worth
local ahCalls = {
  { call = "b1", act = "buy", gain = 900, order = 1 }, { call = "v1", act = "vendor", gain = 5000, order = 2 },
  { call = "p1", act = "post", gain = 100, order = 3 }, { call = "p2", act = "post", gain = 400, order = 4 },
  { call = "d1", act = "post", gain = 9000, order = 5, done = 1 }, { call = "t1", key = "sell", test = true, act = "test", gain = 50, order = 6 },
}
local ordered = L.AHOrder(ahCalls)
eq(ordered[1].call, "p2", "posts first, the bigger gain first"); eq(ordered[2].call, "p1", "then the smaller post")
eq(ordered[3].call, "t1", "a probe posts too"); eq(ordered[4].call, "b1", "then buys"); eq(ordered[5].call, "v1", "vendor sales after")
eq(ordered[6].call, "d1", "done last"); eq(#ahCalls, 6, "the input list untouched"); eq(ahCalls[1].call, "b1", "and in its order")
eq(#L.AHOrder(nil), 0, "nothing: nothing")
local wins = {
  s1 = { state = "done", done = 10, sold = 10, net = 500, from = "b1" }, b1 = { state = "done", done = 5, paid = 300, sold = 10 },
  s2 = { state = "done", done = 20, sold = 20, net = 700, paid = 200 },
  s3 = { state = "done", done = 30, sold = 30, got = 1000, paid = 100 },
  open = { state = "done", done = 40, paid = 100 },
}
eq(L.Streak(wins), 3, "three sales in a row made money (the open buy does not count)")
wins.s2.net = 100
eq(L.Streak(wins), 1, "a loss in the middle: the streak counts from the newest")
wins.s3.got = 50
eq(L.Streak(wins), 0, "the newest lost: no streak"); eq(L.Streak(nil), 0, "no calls, no streak")
local heldStock = { [1] = 10, [2] = 5, [3] = 2, [4] = 1 }
local worth, worthN = L.StockWorth(heldStock, function(id)
  if id == 1 then return { value = 1000, sells = "fast" } end          -- 10 x 10s x 0.95 = 95s
  if id == 2 then return { value = 2000, sells = "slow" } end          -- 5 x 20s x 0.95 = 95s
  if id == 3 then return { value = 50000, sells = "fast", keep = true } end -- kept: never
  return { value = 300 }                                               -- no seller: not counted
end)
eq(worth, 19000, "stock worth: what sells, at its value, after the cut"); eq(worthN, 2, "two items counted")
eq(L.StockWorth(nil, function() end), 0, "nothing held")

-- Sell: floor, price, gain, duration, queue -------------------------------
eq(L.SellFloor(1000, 0, nil), 600, "floor: 60% of the usual")
eq(L.SellFloor(1000, 950, nil), 1000, "floor: the vendor after the cut beats it (950 / 0.95)")
eq(L.SellFloor(1000, 100, 1500), 1500, "floor: the analyser's cost floor beats both")
eq(L.SellFloor(nil, nil, nil), nil, "floor: nothing known, no floor")
local mixed = L.Tiers({ { unit = 900, qty = 20, own = 20 }, { unit = 1000, qty = 50, own = 5 }, { unit = 1200, qty = 10 } })
eq(mixed[1].own, 20, "tiers keep his own units"); eq(mixed[3].own, nil, "and none where there are none")
local theirs, his = L.TierLows(mixed)
eq(theirs, 1000, "others' low skips the tier that is only his"); eq(his, 900, "his own low")
local p = L.PostPrice({ tiers = L.Tiers({ { unit = 1100, qty = 5 }, { unit = 1300, qty = 9 } }), usual = 1200, vendor = 100 })
eq(p.word, "Post", "a live low over the floor posts"); eq(p.price, 1100, "matching the lowest, never 1c under"); eq(p.low, 1100, "the low")
p = L.PostPrice({ tiers = mixed, usual = 1200 })
eq(p.price, 900, "his own stack is the lowest: match his"); eq(p.mine, true, "and say so")
p = L.PostPrice({ tiers = L.Tiers({ { unit = 1000, qty = 3 } }), ownUnit = 950, usual = 1200 })
eq(p.price, 950, "his cheapest auction from the owned list counts too")
p = L.PostPrice({ tiers = L.Tiers({ { unit = 800, qty = 3 } }), ownUnit = 950, usual = 1200 })
eq(p.price, 800, "someone under him: match them"); eq(p.mine, nil, "not his price")
p = L.PostPrice({ tiers = L.Tiers({ { unit = 500, qty = 1 }, { unit = 1100, qty = 40 } }), usual = 1200 })
eq(p.word, "Hold", "a low under 60% of the usual: hold, never post under the floor"); eq(p.price, 500, "the low it saw")
p = L.PostPrice({ tiers = L.Tiers({ { unit = 1100, qty = 1 } }), usual = 1200, costFloor = 1150 })
eq(p.word, "Hold", "under the analyser's cost floor: hold")
p = L.PostPrice({ tiers = L.Tiers({ { unit = 110, qty = 1 } }), usual = 120, vendor = 110 })
eq(p.word, "Hold", "the vendor pays more after the cut: hold (116 floor)")
p = L.PostPrice({ tiers = {}, usual = 1200 })
eq(p.word, "Post", "nothing listed: post"); eq(p.price, 1200, "at the usual")
p = L.PostPrice({ now = 1000, usual = 1200 })
eq(p.est, true, "no live tier yet: an estimate"); eq(p.price, 1000, "from the last scan")
p = L.PostPrice({ tiers = {} })
eq(p.word, nil, "nothing listed and no usual: no price")
local gain, worth = L.PostGain(1000, 20, 400, 100)
eq(gain, 18600, "gain: 20 x 10s after the cut less the deposit"); eq(worth, true, "beats the vendor by more than the deposit")
gain, worth = L.PostGain(120, 1, 30, 100)
eq(gain, 84, "a small post's gain"); eq(worth, false, "14c over the vendor, a 30c deposit at risk: not worth it")
eq(select(2, L.PostGain(nil, 1, 0, 0)), false, "no price: not worth it")
local di, dh = L.PostDuration(nil, "fast", { 2, 8, 24 })
eq(di, 2, "fast seller: the middle duration"); eq(dh, 8, "8 h here")
di, dh = L.PostDuration(nil, "slow", { 2, 8, 24 })
eq(di, 3, "slow seller: the longest"); eq(dh, 24, "24 h")
eq(select(2, L.PostDuration(nil, "fast", { 12, 24, 48 })), 24, "on 12 / 24 / 48 a fast seller gets 24 h")
eq(select(2, L.PostDuration(nil, nil, { 12, 24, 48 })), 48, "and the rest 48 h")
di, dh = L.PostDuration(12, "fast", { 2, 8, 24 })
eq(di, 2, "the analyser's 12 h: the nearest offered"); eq(dh, 8, "8 h")
eq(select(2, L.PostDuration(24, "fast", { 2, 8, 24 })), 24, "the analyser's dur wins over the speed")
local queue = L.PostQueue({ { id = 1, word = "Post", gain = 100 }, { id = 2, word = "Hold", gain = 900 },
  { id = 3, word = "Post", gain = 500 }, { id = 4, word = "Post", gain = 700 } }, { [4] = true })
eq(#queue, 2, "queue: posts only, the skipped left out"); eq(queue[1].id, 3, "the biggest gain first")

-- Sell: undercuts, the vendor batch, the mail ----------------------------
local lows = { [10] = 900, [11] = 1000, [12] = 400 }
local under = L.Undercuts({
  { id = 1, item = 10, unit = 1000, qty = 20 }, -- someone at 9s: undercut
  { id = 2, item = 11, unit = 1000, qty = 5 },  -- the low is his own price: not undercut
  { id = 3, item = 12, unit = 1000, qty = 1 },  -- undercut, but under the floor
  { id = 4, item = 13, unit = 1000, qty = 1 },  -- no live price: unknown, never undercut
}, function(item) return lows[item] end, function(item) return item == 12 and 600 or 500 end)
eq(#under, 2, "two auctions undercut"); eq(under[1].id, 1, "the repost first"); eq(under[1].word, "Repost", "its low holds the floor")
eq(under[1].low, 900, "the price it reposts at"); eq(under[2].word, "Hold", "a low under the floor: keep it listed")
-- his own cheaper stack: tiers 800 (his) and 1000 (others); his 1000 stack is not undercut
local ownLow = L.TierLows(L.Tiers({ { unit = 800, qty = 10, own = 10 }, { unit = 1000, qty = 4, own = 2 } }))
eq(#L.Undercuts({ { id = 9, item = 1, unit = 1000, qty = 10 } }, function() return ownLow end), 0, "his own cheaper stack is never an undercut")
local slots = {}
for i = 1, 14 do slots[i] = { bag = 0, slot = i, id = 5, count = 1, value = 100 + i } end
slots[15] = { bag = 1, slot = 1, id = 6, count = 1, value = 5000 }
slots[16] = { bag = 1, slot = 2, id = 5, count = 1, value = 9000, locked = true }
local picked, total, left = L.VendorBatch(slots, { [5] = true })
eq(#picked, 12, "12 stacks a press (the buyback tab)"); eq(picked[1].value, 114, "the most valuable first")
eq(left, 2, "two stacks for the next press"); eq(total, 12 * 100 + (3 + 4 + 5 + 6 + 7 + 8 + 9 + 10 + 11 + 12 + 13 + 14), "their copper")
eq(#L.VendorBatch(slots, { [7] = true }), 0, "nothing of the vendor word: nothing sold")
eq(L.TOOLS[2901] and L.TOOLS[6256] and L.TOOLS[5956], true, "the Mining Pick, Fishing Pole and hammer are tools the press keeps")
local mails = { { index = 1, money = 500, items = 0 }, { index = 2, money = 0, items = 2 }, { index = 3, money = 900, cod = 100, items = 1 },
  { index = 4, items = 0, money = 0 } }
local mi, how = L.MailPick(mails, 5)
eq(mi, 2, "from the bottom up, skipping a COD and an empty letter"); eq(how, "all", "items that fit: all")
mi, how = L.MailPick(mails, 1)
eq(mi, 1, "bags too full for its two items: the next with gold"); eq(how, "money", "its gold")
mi, how = L.MailPick({ { index = 1, items = 3 } }, 0)
eq(mi, nil, "only items and no room: stop"); eq(how, "full", "bags full")
eq(L.MailPick({}, 4), nil, "empty inbox")
local mn, mm, mit = L.MailSummary(mails)
eq(mn, 2, "two mails worth a press"); eq(mm, 500, "their gold"); eq(mit, 2, "their items")

-- 0.17.0: order-book alpha (TierWall bait skip, ResetPlay, DEFlip, batch craft, HouseRecord tiers, CapitalWorking)
local baitTiers = L.Tiers({ { unit = 500, qty = 2, own = 0 }, { unit = 1000, qty = 20, own = 0 } })
local tw = L.TierWall(baitTiers, 5)
eq(tw.bait, true, "2 cheap units >=15% below wall detected as bait")
eq(tw.wallPrice, 1000, "wallPrice skips 2-unit bait")
local pp = L.PostPrice({ tiers = baitTiers, usual = 1000, stack = 20 })
eq(pp.price, 1000, "PostPrice skips 2-unit bait on stackables")
eq(pp.why, "Skipped bait", "PostPrice labels skipped bait")
local ppDeep = L.PostPrice({ tiers = L.Tiers({ { unit = 2000, qty = 20, own = 0 } }), usual = 1000, stack = 20, sellMax = 1300 })
eq(ppDeep.price, 2000, "soft sellMax does not slash deep active 20-unit wall")
local ppHard = L.PostPrice({ tiers = L.Tiers({ { unit = 2000, qty = 20, own = 0 } }), usual = 1000, stack = 20, sellMax = 1300, sellMaxHard = true })
eq(ppHard.price, 1300, "hard sellMax always caps")

local resetTiers = L.Tiers({ { unit = 1000, qty = 4, own = 0 }, { unit = 1200, qty = 2, own = 0 }, { unit = 2000, qty = 10, own = 0 } })
local rp = L.ResetPlay(resetTiers, { level = 1800, dailySales = 20, gold = 100000 })
eq(rp ~= nil, true, "ResetPlay finds profitable thin-wall reset")
eq(rp.units, 6, "ResetPlay buys 6 units below wall")
eq(rp.wall, 2000, "ResetPlay targets 20s wall")

local deflip = L.DEFlip(1000, 1500)
eq(deflip ~= nil and deflip.gain, 500, "DEFlip detects +5s DE margin")
eq(L.DEFlip(1000, 1100), nil, "DEFlip rejects thin margin")

local hrStore = {}
local hr = L.HouseRecord(hrStore, 3860, resetTiers, 1000)
eq(#hr.tiers, 3, "HouseRecord persists top 5 tiers")
eq(hr.tiers[1].unit, 1000, "HouseRecord first tier unit")

local capW = L.CapitalWorking(150000, { { paid = 30000 } }, 20000)
eq(capW.working, 50000, "CapitalWorking sums held flips + auctions")
eq(capW.pct, 25, "CapitalWorking computes %")

local batchRec = { out = 274971, n = 1, r = { { id = 6308, q = 1 } } }
local batchRes = L.RecipeProfit(batchRec, function(id)
  if id == 274971 then return { ah = 1500, now = 1500, level = 1500, anchor = 1500, sells = "fast", perDay = 15 } end
  return { ah = 1200, now = 1200, level = 1200, sells = "fast" }
end, nil, nil, { batch = true, maxBatch = 40 })
eq(batchRes.crafts, 40, "RecipeProfit scales stackables up to maxBatch 40")
eq(batchRes.signal, "Make", "RecipeProfit qualifies high-volume stackable on batch profit")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
