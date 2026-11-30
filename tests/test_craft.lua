-- lua5.1 tests\test_craft.lua [addon folder]: the Craft page's pure logic
-- (Logic.lua: batches, depth, the vendor floor, DE, buy below, the
-- analyser's craft signals, Level Up, the Mastercraft wants, the profession
-- window's line; Disenchant.lua: the tables and the value).
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
dofile(folder .. "/Disenchant.lua")
local L = TenMinuteGoblin.Logic
local D = TenMinuteGoblin.Disenchant
local fails = 0

local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end
local function near(a, b, msg)
  if type(a) ~= "number" or math.abs(a - b) > 0.01 then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- Disenchant (Korwin's tables) ---------------------------------------------------
local armour = D.Outcomes(4, 2, 25)
eq(#armour, 3, "a green 21-25: dust, essence, shard")
eq(armour[1].id, 10940, "Strange Dust"); eq(armour[1].count, 5, "4-6 dust, 5 on average"); eq(armour[1].chance, 0.75, "75% dust on armour")
eq(armour[2].id, 10998, "armour: Lesser Astral Essence")
local weapon = D.Outcomes(2, 2, 25)
eq(weapon[2].id, 10939, "Forever: a green weapon 21-30 gives Greater Magic Essence"); eq(weapon[2].chance, 0.75, "75% essence on weapons")
eq(D.Outcomes(4, 1, 25), nil, "a white never disenchants"); eq(D.Outcomes(15, 2, 25), nil, "nor a trade good")
local blue = D.Outcomes(4, 3, 60)
eq(blue[1].id, 14344, "a blue 56+: Large Brilliant Shard"); eq(blue[2].id, 20725, "now and then a Nexus Crystal")
local mats = { [10940] = 100, [10998] = 1000, [10978] = 2000 }
eq(D.Value(armour, function(id) return mats[id] end, 0.95), 760, "chance x mean count x price x cut")
local partial, unpriced = D.Value(armour, function(id) return id == 10940 and 100 or nil end, 0.95)
eq(partial, 356, "unpriced materials count nothing"); eq(unpriced, 2, "and are counted")
eq(D.Value(armour, function() return nil end), nil, "nothing priced: no value")
eq(D.SkillNeeded(20), 1, "up to 20: skill 1"); eq(D.SkillNeeded(21), 25, "21-25: 25"); eq(D.SkillNeeded(26), 50, "26-30: 50")
eq(D.SkillNeeded(60), 200, "56-60: 200")

-- Depth and batches -------------------------------------------------------------
eq(L.DepthMarkup(6, 3), 1.2, "a thin item: a batch of 6 over 3 listed +20%")
eq(L.DepthMarkup(40, 3), 1.3, "at most +30%")
near(L.DepthMarkup(2, 400), 1.0005, "a deep item: almost nothing")
eq(L.DepthMarkup(5, nil), 1, "depth unknown: no markup")
local tiers = { { unit = 100, qty = 4, own = 1 }, { unit = 120, qty = 5 }, { unit = 150, qty = 50 } }
local cost, source = L.BatchCost(10, { tiers = tiers, now = 100 })
eq(cost, 3 * 100 + 5 * 120 + 2 * 150, "the live tiers walked, his own units skipped"); eq(source, "live", "a live batch")
eq(L.BatchCost(10, { tiers = { { unit = 100, qty = 4 } }, now = 100 }), 400 + 6 * 100 * 1.3, "past the listing: the dearest +30%")
eq(L.BatchCost(6, { ah = 100, listed = 3 }), 720, "no tier: usual x the depth markup")
eq(L.BatchCost(0, { ah = 100 }), 0, "nothing to buy")

-- Sellable and the batch for sale
eq(L.Sellable({ sells = "fast", perDay = 2 }), 6, "three days of sales")
eq(L.Sellable({ sells = "fast" }), 10, "fast, no count: 10"); eq(L.Sellable({ sells = "slow" }), 2, "slow: 2")
eq(L.Sellable({ ah = 100 }), 0, "unproven: none"); eq(L.Sellable({ sells = "fast", speed = "dead" }), 0, "dead: none")
eq(L.Sellable({ sells = "fast", nocraft = true }), 0, "the analyser's nocraft: none")
eq(L.CraftBatch(1, 6), 6, "six crafts"); eq(L.CraftBatch(5, 6), 1, "one craft makes five: one"); eq(L.CraftBatch(1, 0), 1, "at least one")
eq(L.CraftBatch(1, 99), 10, "at most ten")

-- The product: the vendor's price is the floor, DE beats both ------------------------
local prices = {
  [1] = { ah = 100, now = 100 },
  [2] = { ah = 50 },
  [3] = { vendor = 300 },
  [50] = { sellPrice = 300 },                                  -- vendor-only product
  [51] = { sellPrice = 5000 },
  [52] = { ah = 1000, sells = "fast", sellPrice = 1200 },      -- the vendor pays more than the house nets
  [53] = { ah = 1000, sells = "fast" },
  [54] = { anchor = 3000, sells = "fast" },
  [55] = { anchor = 3000, sells = "fast", nocraft = true },
  [56] = { anchor = 3000, now = 2000, craftMinLow = 2500, sells = "fast" },
  [57] = { anchor = 3000, sells = "fast", regionSale = 0.29 },
  [58] = { ah = 2000, sells = "fast", perDay = 2 },
  [4] = { ah = 100, listed = 3 },
}
local function price(id) return prices[id] end
local r = L.RecipeProfit({ out = 50, n = 1, r = { { id = 1, q = 2 } } }, price)
eq(r.signal ~= "Skip" or r.reason ~= "No price", true, "a vendor-only craft has a price now")
eq(r.via, "vendor", "the vendor buys it"); eq(r.profit, 100, "300 from the vendor less 200 of mats"); eq(r.reason, "Small gain", "too small to make")
r = L.RecipeProfit({ out = 51, n = 1, r = { { id = 1, q = 2 } } }, price)
eq(r.signal, "Make", "a vendor craft that pays makes"); eq(r.reason, "Vendor", "and says where it sells")
r = L.RecipeProfit({ out = 52, n = 1, r = { { id = 1, q = 1 } } }, price)
eq(r.via, "vendor", "the vendor beats the house after the cut"); eq(r.net, 1200, "worth the vendor's price")
r = L.RecipeProfit({ out = 53, n = 1, r = { { id = 1, q = 1 } } }, price, nil, nil, { de = function(id) return id == 53 and 3000 or nil end })
eq(r.via, "de", "DE beats both"); eq(r.reason, "DE", "the word is DE"); eq(r.net, 3000, "worth its DE value")

-- The batch: what the house takes in three days, its reagents with depth
r = L.RecipeProfit({ out = 58, n = 1, r = { { id = 4, q = 1 } } }, price, nil, nil, { batch = true })
eq(r.crafts, 6, "a batch of six (2 a day)"); eq(r.cost, 120, "each at the thin item's batch price (+20%)")
-- the cheapest alternative of a slot
r = L.RecipeProfit({ out = 53, n = 1, r = { { id = 1, q = 2, alt = { 2 } } } }, price)
eq(r.picks[1], 2, "the cheaper alternative"); eq(r.cost, 100, "priced at it")

-- Buy below: the most a reagent may cost while the craft still makes
r = L.RecipeProfit({ out = 54, n = 1, r = { { id = 1, q = 2 }, { id = 3, q = 1 } } }, price)
eq(r.signal, "Make", "a good craft"); eq(r.mats[1].max, 775, "(2850 - 300 - 10s) / 2: the profit bar binds")
eq(r.mats[2].max, nil, "a vendor reagent has no buy-below")
eq(L.BuyBelowMat(r).id, 1, "the reagent that matters")
eq(L.CraftLine(r), "Make \194\183 " .. L.RoundGain(r.profit) .. " \194\183 buy below " .. L.RoundMoney(775), "the profession window's line")
eq(L.CraftLine(r, "CD"), L.CraftLine(r) .. " \194\183 CD", "with its cooldown")

-- The analyser's craft signals: never more eager than it
r = L.RecipeProfit({ out = 55, n = 1, r = { { id = 1, q = 1 } } }, price)
eq(r.signal, "Wait", "nocraft: no Make"); eq(r.reason, "No craft", "says so")
r = L.RecipeProfit({ out = 56, n = 1, r = { { id = 1, q = 1 } } }, price)
eq(r.reason, "Low today", "the low under craftMinLow waits")
r = L.RecipeProfit({ out = 57, n = 1, r = { { id = 1, q = 1 } } }, price)
eq(r.signal, "Wait", "a region sale rate under 0.35 waits"); eq(r.reason, "Slow seller", "slow seller")
eq(L.CraftBlock({ regionSold = 0.9 }), "Slow seller", "under 2 sold a day in the region")
eq(L.CraftBlock({ regionSale = 0.5, regionSold = 3 }), nil, "a real seller passes")
-- an analyser craft call that says Wait stays hidden, whatever the live check
local kept, hidden = L.CraftCheck({ { act = "craft", call = "c1", id = 7966, signal = "Wait" }, { act = "craft", call = "c2", id = 7967 } },
  { { out = 7966, signal = "Make", profit = 500 }, { out = 7967, signal = "Make", profit = 500 } })
eq(#kept, 1, "the analyser's Wait stands"); eq(kept[1].call, "c2", "its Make passes"); eq(hidden, 1, "one hidden")

-- Rules from the analyser
local rules = L.RulesFrom({ skillChance = { yellow = 0.6 }, itemVerdicts = { [250534] = { nocraft = true } }, craftMinRate = 0.4 })
eq(rules.skillChance.yellow, 0.6, "the analyser's yellow chance"); eq(rules.skillChance.orange, 1, "the rest by default")
eq(rules.itemVerdicts[250534].nocraft, true, "item verdicts ride along"); eq(rules.craftMinRate, 0.4, "its sale-rate bar")
eq(L.RulesFrom(nil).skillChance.yellow, 0.75, "fallback yellow 0.75")

-- Skill points -------------------------------------------------------------------
eq(L.SkillChance(0), 1, "orange"); eq(L.SkillChance(1), 0.75, "yellow"); eq(L.SkillChance(2), 0.25, "green"); eq(L.SkillChance(3), 0, "grey")
eq(L.SkillChance(1, rules), 0.6, "the analyser's yellow"); eq(L.SkillChance(nil), nil, "no colour, no chance")
eq(L.SkillChance(1, nil, 100, 90, 110), 0.5, "known levels: (grey - skill) / (grey - yellow)")
eq(L.SkillChance(1, nil, 80, 90, 110), 1, "under yellow: sure"); eq(L.SkillChance(1, nil, 110, 90, 110), 0, "at grey: none")
eq(L.SkillCrafts(0, 85, 90, 110), 5, "orange to yellow: 5 points, 5 crafts")
eq(L.SkillCrafts(1, 95, 90, 110), 8, "yellow to green: the expected crafts summed")
eq(L.SkillCrafts(1, 95), 5, "levels unknown: five")
eq(L.SkillCrafts(2, 100, nil, 110, 0.25), 40, "green to a known grey: 10 points at 25%, capped 40")

-- Cooldowns
eq(L.CooldownRecipe({ name = "Mooncloth" }), true, "Mooncloth by name"); eq(L.CooldownRecipe({ name = "Transmute: Arcanite" }), true, "transmutes")
eq(L.CooldownRecipe({ name = "Mithril Spurs" }), false, "a plain recipe")
eq(L.CooldownTag({ name = "Mooncloth" }, 5000), "CD", "a cooldown recipe, ready")
eq(L.CooldownTag({ name = "x", cd = 7200, t = 1000 }, 1000 + 3600), "CD " .. L.AgeText(3600), "an hour left")
eq(L.CooldownTag({ name = "x" }), nil, "no tag")

-- Level Up -------------------------------------------------------------------------
local lp = {
  [1] = { ah = 100 },
  [60] = { sellPrice = 0 }, [61] = { sellPrice = 50 }, [62] = { sellPrice = 80 }, [63] = { sellPrice = 9999 },
  [64] = { sellPrice = 500 }, [65] = { ah = 10000, sellPrice = 10 },
}
local book = {
  a = { name = "Orange loss", diff = 0, out = 60, n = 1, r = { { id = 1, q = 1 } } },     -- 100 a point
  b = { name = "Yellow", diff = 1, out = 61, n = 1, r = { { id = 1, q = 1 } } },          -- 50 / 0.75
  c = { name = "Green", diff = 2, out = 62, n = 1, r = { { id = 1, q = 1 } } },           -- 20 / 0.25 = 80
  d = { name = "Grey", diff = 3, out = 63, n = 1, r = { { id = 1, q = 1 } } },
  e = { name = "Transmute: Gold", diff = 0, out = 63, n = 1, r = { { id = 1, q = 1 } } },
  f = { name = "Pays", diff = 0, out = 64, n = 1, r = { { id = 1, q = 1 } } },            -- +400 a craft
}
local rows = L.LevelUp(book, 100, function(id) return lp[id] end)
eq(#rows, 4, "grey and cooldown recipes never level")
eq(rows[1].name, "Pays", "the one that pays first"); eq(rows[1].pays, true, "+profit"); eq(rows[1].profit, 2000, "five crafts x 4s")
eq(rows[2].name, "Yellow", "then the cheapest point"); near(rows[2].perPoint, 50 / 0.75, "loss over the chance")
eq(rows[3].name, "Green", "green: 80 a point"); eq(rows[4].name, "Orange loss", "orange: 100 a point")
eq(rows[2].n, 5, "x5 when the levels are unknown")
-- a product the house does not take (no sell word) is worth its vendor price
local unproven = L.LevelUp({ g = { name = "Unproven", diff = 0, out = 65, n = 1, r = { { id = 1, q = 1 } } } }, 100, function(id) return lp[id] end)
eq(unproven[1].pays, false, "never counted at a house price it may not get"); eq(unproven[1].perPoint, 90, "100 of mats less 10 from the vendor")

-- Mastercraft: the batch less what the rest of the account holds ------------------------
local wants = L.TrackWants({ { id = 1, q = 2 }, { id = 2, q = 3, alt = { 9 } } }, 5, { [2] = 9 },
  function(id) return ({ [1] = 4, [9] = 20 })[id] or 0 end)
eq(#wants, 1, "a reagent the account holds is not wanted")
eq(wants[1].id, 1, "the other is"); eq(wants[1].want, 6, "10 for the batch less 4 elsewhere"); eq(wants[1].per, 2, "two a craft")
eq(#L.TrackWants({ { id = 1, q = 1 } }, 1, nil, function() return 0 end), 1, "nothing held: the craft's need")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
