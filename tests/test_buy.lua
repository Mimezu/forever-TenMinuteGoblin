-- lua5.1 tests\test_buy.lua [addon folder]: the Buy press's pure logic
-- (Logic.lua: trust, the plan, the words, the quote, the receipt, live
-- deals and flips, craft calls done).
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

-- Trust ---------------------------------------------------------------------
eq(L.TrustWord({ trust = "Sure", trustWhy = "Steady seller" }), "Sure", "the analyser's word")
eq(select(2, L.TrustWord({ trust = "Likely", trustWhy = "Few sales" })), "Few sales", "its reason")
eq(L.TrustWord({ trust = "maybe" }), nil, "an unknown word is no word")
eq(L.TrustWord(nil, true), "Sure", "a vendor flip without a word: the vendor's price is fixed")
eq(L.TrustWord({ trust = "?" }, true), "?", "but the analyser's ? stands")
eq(L.TrustOK({ trust = "?" }), false, "? never buys")
eq(L.TrustOK({ trust = "Likely" }), true, "Likely buys")
eq(L.TrustOK(nil), true, "no analyser item: the other rules decide")

-- The deal list drops "?" unless Show all
local function item(id)
  if id == 1 then return { trust = "?", sells = "fast", speed = "fast", level = 10000 } end
  if id == 2 then return { trust = "Sure", sells = "fast", speed = "fast", level = 10000 } end
end
local deals = { { id = 1, now = 3000, usual = 10000, units = 5, gain = 6500, score = 1 }, { id = 2, now = 3000, usual = 10000, units = 5, gain = 6500, score = 1 } }
local kept, hidden = L.DealFilter(deals, { item = item })
eq(#kept, 1, "the ? deal hidden"); eq(kept[1].id, 2, "the Sure one kept"); eq(hidden, 1, "and counted")
kept = L.DealFilter(deals, { item = item, showUnproven = true })
eq(#kept, 1, "Unproven does not show a ?")
kept = L.DealFilter(deals, { item = item, showAll = true })
eq(#kept, 2, "Show all does")

-- A merchant sells it for less: never a deal (Recipe: Mithril Head Trout, 24s vs 22s)
local function recipe(id) return { trust = "Sure", sells = "fast", speed = "fast", level = 6000, vcost = id == 3 and 2200 or nil } end
local trout = { { id = 3, now = 2400, usual = 6000, units = 5, gain = 3300, score = 1 } }
eq(#L.DealFilter(trout, { item = recipe }), 0, "over the analyser's merchant price")
eq(trout[1].merchant, 2200, "and why")
eq(#L.DealFilter({ { id = 4, now = 2400, usual = 6000, units = 5, gain = 3300, score = 1 } }, { item = recipe, vcost = function() return 2300 end }), 0, "over his own capture")
eq(#L.DealFilter({ { id = 3, now = 2000, usual = 6000, units = 5, gain = 3700, score = 1 } }, { item = recipe }), 1, "under the merchant: a deal")
eq(L.VendorCost({ vcost = 2200 }, 2100), 2100, "the lower of the two"); eq(L.VendorCost(nil, nil), nil, "no merchant")

-- The cap -------------------------------------------------------------------
eq(L.BuyCap(100000), 25000, "a quarter of his gold")
eq(L.BuyCap(100000, 60000), 60000, "the call's own spend")
eq(L.BuyCap(100000, 500000), 100000, "never more than he has")
eq(L.BuyCap(0), 0, "broke")
eq(L.BuyCap(nil), 0, "no gold known")
eq(L.DealMax(10000), 6500, "still a deal at 35% under")
eq(L.DealMax(10000, nil, 5000), 5000, "never over the budget")
eq(L.DealMax(nil), nil, "no usual, no max")

-- The plan: commodities -----------------------------------------------------
local tiers = L.Tiers({ { unit = 800, qty = 5 }, { unit = 900, qty = 10, own = 3 }, { unit = 1200, qty = 50 } })
local plan = L.BuyPlan(tiers, { max = 900, qty = 12, cap = 100000, value = 2000 })
eq(plan.units, 12, "5 at 8s, 7 of the 9s (his own 3 left out)")
eq(plan.cost, 5 * 800 + 7 * 900, "their cost")
eq(plan.top, 900, "never above the max")
eq(plan.gain, math.floor(2000 * 0.95 * 12) - plan.cost, "the gain after the 5% cut")
eq(plan.lowest, 800, "others' cheapest")
eq(L.BuyLabel(plan), "Buy 12  \194\183  \226\137\1649s  \194\183  +" .. L.RoundMoney(plan.gain), "the bar's words")
plan = L.BuyPlan(tiers, { max = 900, qty = 50, cap = 100000 })
eq(plan.units, 12, "only what sits under the max, whatever the qty")
eq(plan.gain, nil, "no sale value, no gain")
plan = L.BuyPlan(tiers, { max = 900, cap = 100000 })
eq(plan.units, 12, "no qty: all under the max")
plan = L.BuyPlan(tiers, { max = 900, qty = 12, cap = 6000 })
eq(plan.units, 7, "the cap: 5 at 8s + 2 at 9s fit 6000")
eq(plan.cost <= 6000, true, "never past the cap")
plan = L.BuyPlan(tiers, { max = 700, qty = 12, cap = 100000 })
eq(plan.units, 0, "the price moved over the max"); eq(plan.why, "gone", "gone")
eq(L.BuyLabel(plan), "Gone  \194\183  now 8s", "Gone · now 8s")
plan = L.BuyPlan(tiers, { max = 900, qty = 12, cap = 500 })
eq(plan.why, "gold", "too dear for the cap"); eq(L.BuyLabel(plan), "Gold cap", "Gold cap")
plan = L.BuyPlan({}, { max = 900, qty = 12, cap = 100000 })
eq(plan.why, "gone", "nothing listed"); eq(L.BuyLabel(plan), "Gone", "Gone")
plan = L.BuyPlan(tiers, { max = 900, qty = 0, cap = 100000 })
eq(plan.why, "qty", "nothing left to buy"); eq(L.BuyLabel(plan), "Have all", "Have all")
plan = L.BuyPlan(L.Tiers({ { unit = 900, qty = 4, own = 4 } }), { max = 900, qty = 2, cap = 100000 })
eq(plan.units, 0, "his own units are never his to buy"); eq(plan.lowest, nil, "and are no one's lowest")
plan = L.BuyPlan(tiers, { max = 1000, qty = 3, cap = 100000, value = 1000, vendor = true })
eq(plan.gain, 3 * 1000 - 3 * 800, "a vendor flip: no cut")

-- The plan: item auctions (whole) -------------------------------------------
local auctions = L.Tiers({
  { unit = 500, qty = 1, auction = 11, buyout = 500 },
  { unit = 600, qty = 5, auction = 12, buyout = 3000 },
  { unit = 650, qty = 1, auction = 13, buyout = 650, own = 1 },
  { unit = 700, qty = 1, auction = 14, buyout = 700 },
  { unit = 2000, qty = 1, auction = 15, buyout = 2000 },
})
eq(auctions[1].auction, 11, "a tier keeps its auction id"); eq(auctions[2].buyout, 3000, "and its whole buyout")
plan = L.BuyPlan(auctions, { max = 800, qty = 3, cap = 100000, whole = true })
eq(plan.units, 2, "the 5-stack would pass the qty: skipped, the next single taken")
eq(plan.auctions[1].auction, 11, "the cheapest first"); eq(plan.auctions[2].auction, 14, "his own auction skipped")
eq(plan.cost, 1200, "whole buyouts")
plan = L.BuyPlan(auctions, { max = 800, qty = 10, cap = 100000, whole = true, skip = { [11] = true } })
eq(plan.auctions[1].auction, 12, "an auction already bid is skipped")
eq(plan.units, 6, "the stack fits a qty of 10")
plan = L.BuyPlan(auctions, { max = 800, qty = 10, cap = 1000, whole = true })
eq(plan.units, 1, "the cap skips the stack and the next single"); eq(plan.cost, 500, "only what fits")

-- What he bought leaves the tiers ---------------------------------------------
local tk = L.Tiers({ { unit = 800, qty = 5 }, { unit = 900, qty = 10, own = 3 }, { unit = 1200, qty = 50 } })
L.TierTake(tk, 8)
eq(tk[1].unit, 900, "the 8s tier bought out"); eq(tk[1].qty, 7, "3 of the 9s taken, his own 3 left"); eq(tk[#tk].cum, 57, "cum kept")
local ta = L.Tiers({ { unit = 500, qty = 1, auction = 11, buyout = 500 }, { unit = 700, qty = 1, auction = 14, buyout = 700 } })
L.TierTake(ta, 0, { [11] = true })
eq(#ta, 1, "the auction bid on is gone"); eq(ta[1].auction, 14, "the next one stays")

-- The quote ------------------------------------------------------------------
local p = L.BuyPlan(tiers, { max = 900, qty = 12, cap = 100000 })
eq(L.BuyQuoteOK(p, p.cost, 100000), true, "the quote as planned")
eq(L.BuyQuoteOK(p, p.cost - 50, 100000), true, "cheaper is fine")
eq(L.BuyQuoteOK(p, p.cost + 1, 100000), false, "a copper over the plan: a unit over the max")
eq(L.BuyQuoteOK(p, p.cost, p.cost - 1), false, "over the cap")
eq(L.BuyQuoteOK(p, nil), false, "no quote")
eq(L.BuyQuoteOK({ units = 0, cost = 0 }, 100), false, "nothing planned")

-- The receipt ----------------------------------------------------------------
local text, ok = L.BuyReceipt({ units = 12, cost = 10300 }, { units = 12, spent = 10300 })
eq(text, "Bought 12  \194\183  1g 3s", "as expected"); eq(ok, true, "checked")
text, ok = L.BuyReceipt({ units = 12, cost = 10300 }, { units = 12, spent = 11000 })
eq(text, "Bought 12  \194\183  1g 10s  \194\183  not 1g 3s", "paid more"); eq(ok, false, "flagged")
text, ok = L.BuyReceipt({ units = 12, cost = 10300 }, { units = 10, spent = 10300 })
eq(text, "Bought 10  \194\183  1g 3s  \194\183  12 expected", "fewer units"); eq(ok, false, "flagged")
text, ok = L.BuyReceipt({ units = 1, cost = 500 }, { units = 0, spent = 0 })
eq(text, "Not bought", "nothing moved"); eq(ok, false, "not ok")

-- Live deals and flips --------------------------------------------------------
local d = { now = 3000, usual = 10000, units = 5, gain = 6500 }
eq(L.DealLive(d, nil, true), nil, "sold out: gone at once")
eq(L.DealLive({ now = 3000, usual = 10000 }, 8000, false), nil, "the live low is no deal")
local live = L.DealLive({ now = 3000, usual = 10000, units = 5 }, 4000, false)
eq(live.now, 4000, "the live low"); eq(live.gain, 10000 * 0.95 - 4000, "its gain"); eq(live.lot, (10000 * 0.95 - 4000) * 5, "its lot")
eq(L.DealLive({ now = 3000, usual = 10000 }, nil, false).now, 3000, "no live tier: as scanned")
eq(L.FlipLive({ now = 50, vendor = 500, gain = 450 }, nil, true), nil, "a flip sold out")
eq(L.FlipLive({ now = 50, vendor = 500, gain = 450 }, 450, false), nil, "a flip no longer under the vendor")
eq(L.FlipLive({ now = 50, vendor = 500, gain = 450 }, 200, false).gain, 300, "a flip at the live low")

-- Crafts (R7) ------------------------------------------------------------------
local calls = { { act = "buy", id = 5 }, { act = "craft", id = 7, done = 123 }, { act = "craft", id = 7, call = "craft:7" }, { act = "craft", id = 8, call = "craft:8" } }
eq(L.CraftCall(calls, 7).call, "craft:7", "the open craft call for the product")
eq(L.CraftCall(calls, 5), nil, "a buy is no craft")
eq(L.CraftCall(calls, 9), nil, "no call")
local books = { Blacksmithing = { ["9957"] = { name = "Orcish War Leggings", out = 7929, n = 1 } },
  Cooking = { ["n:Smoked Bear Meat"] = { name = "Smoked Bear Meat", out = 6890, n = 1 } } }
eq(L.RecipeBySpell(books, 9957).out, 7929, "by the recipe id")
eq(L.RecipeBySpell(books, 1, "Smoked Bear Meat").out, 6890, "by the classic name")
eq(L.RecipeBySpell(books, 1, "Orcish War Leggings").out, 7929, "by a recipe's name")
eq(L.RecipeBySpell(books, 1, "Mining"), nil, "a gather spell is no recipe")
eq(L.RecipeBySpell(nil, 9957), nil, "no books")

-- sellMax: no sell or post asks above it ----------------------------------------
local pp = L.PostPrice({ tiers = L.Tiers({ { unit = 3000, qty = 5 } }), usual = 1500, sellMax = 1950 })
eq(pp.price, 1950, "a spiked live low posts at sellMax"); eq(pp.word, "Post", "still a post")
pp = L.PostPrice({ tiers = L.Tiers({ { unit = 1400, qty = 5 } }), usual = 1500, sellMax = 1950 })
eq(pp.price, 1400, "under sellMax: the live low")
pp = L.PostPrice({ tiers = {}, usual = 2500, sellMax = 1950 })
eq(pp.price, 1950, "nothing listed: the usual, capped")
pp = L.PostPrice({ now = 2600, usual = 2500, sellMax = 1950 })
eq(pp.price, 1950, "the estimate capped too")
local rp = L.Reprice({ act = "post", key = "sell", id = 1, qty = 2, price = 1500 }, { now = 4000, source = "live" }, { held = 2, sellMax = 1950 })
eq(rp.price, 1950, "a live repriced post never above sellMax")
rp = L.Reprice({ act = "post", key = "sell", id = 1, qty = 2, price = 1500 }, { now = 1800, source = "live" }, { held = 2, sellMax = 1950 })
eq(rp.price, 1799, "under sellMax: 1c under the live low")
local ls = L.LiveSell(1, { fc = { target = 1000, conf = 0.7 }, sellMax = 1300 }, 2600, 3)
eq(ls.price, 1300, "a live sell at a spike asks sellMax"); eq(ls.gain, 1300 * 0.95 * 3, "its gain at sellMax")
eq(L.LiveSell(1, { fc = { target = 1000, conf = 0.7 } }, 2600, 3).price, 2600, "no sellMax: the live price")

-- quiet: Today folds the kinds he ignores ------------------------------------------
local qc = L.Calls({ vendor = { { id = 5, act = "visit", call = "visit:5", quiet = true, gain = 900 }, { id = 6, act = "visit", call = "visit:6", gain = 100 } },
  buy = { { id = 7, call = "buy:7", quiet = true, gain = 50, price = 10, qty = 1 } } }, 1)
local quietN = 0
for _, c in ipairs(qc) do if c.quiet then quietN = quietN + 1 end end
eq(quietN, 2, "quiet copied from the rows")
local shown, quiet = L.SplitQuiet(qc)
eq(#shown, 1, "one shown"); eq(shown[1].id, 6, "the one he does"); eq(#quiet, 2, "two folded")
eq(#select(2, L.SplitQuiet({ { quiet = true, done = 5 } })), 0, "a done quiet call stays with its group")
local capped = L.Calls({ buy = { { id = 1, call = "b1", quiet = true, gain = 900, price = 1 }, { id = 2, call = "b2", quiet = true, gain = 800, price = 1 },
  { id = 3, call = "b3", gain = 700, price = 1 }, { id = 4, call = "b4", gain = 600, price = 1 }, { id = 5, call = "b5", gain = 500, price = 1 },
  { id = 6, call = "b6", gain = 400, price = 1 }, { id = 8, call = "b8", gain = 300, price = 1 } } }, 1, nil, nil, 1)
local open = 0
for _, c in ipairs(capped) do if not c.quiet then open = open + 1 end end
eq(open, 4, "quiet calls never take Adventure's four slots"); eq(#capped, 6, "they ride along")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
