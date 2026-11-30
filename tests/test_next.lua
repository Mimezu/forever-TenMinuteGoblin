-- lua5.1 tests\test_next.lua [addon folder]: 0.15.0's pure logic: the Next
-- press, flip lines, bought flips, skipped flips on paper, the Blackwater
-- house (which house, its readings, the flip between houses, the tooltip).
local folder = arg[1] or "."
dofile(folder .. "/Logic.lua")
local L = TenMinuteGoblin.Logic
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end
local DOT = " \194\183 "

-- Flips -------------------------------------------------------------------------
eq(L.IsFlip({ act = "buy", sellAt = 1400 }), true, "a buy with a sell price is a flip")
eq(L.IsFlip({ key = "buy", hold = "sell later" }), true, "a buy to sell later is a flip")
eq(L.IsFlip({ act = "buy", price = 900 }), false, "a plain buy is no flip")
eq(L.IsFlip({ act = "post", sellAt = 1400 }), false, "a post is no flip")
eq(L.IsFlip(nil), false, "nil")
eq(L.HoldingText({ sellBy = "Fri" }), "Holding" .. DOT .. "sell Fri", "a bought flip: Holding · sell Fri")
eq(L.HoldingText({}), "Holding", "no date: Holding")
eq(L.HoldingText({ sellBy = 0 }, function() return "Thu" end), "Holding" .. DOT .. "sell Thu", "a unix date reads as a weekday")

-- Bought flips keep their sell plan ------------------------------------------------
local outcomes = { ["buy:1"] = { state = "done", id = 3575, qty = 10, paid = 9000, sellAt = 1400, sellBy = "Fri", done = 100 } }
local held = L.Holding(outcomes)
eq(#held, 1, "one held"); eq(held[1].sellAt, 1400, "its target"); eq(held[1].sellBy, "Fri", "its date")

-- Skipped flips on paper -----------------------------------------------------------
local shadow = { n = 4, wins = 4, gold = 12107, best = { name = "Blackmaw Pouch", gold = 5218 } }
eq(L.ShadowLine(shadow), "Skipped 4 flips" .. DOT .. "4 would win" .. DOT .. "+1g 21s", "the line from advice.shadow")
eq(L.ShadowLine({ n = 1, wins = 0, gold = -300 }), "Skipped 1 flip" .. DOT .. "0 would win" .. DOT .. "-3s", "one, a loss")
eq(L.ShadowLine({ n = 0 }), nil, "none resolved: no line")
eq(L.ShadowLine(nil), nil, "no shadow: no line")
eq(L.IsShadowNote("Skipped 4 flips · 4 would win · +1g21s"), true, "the analyser's note is the same line")
eq(L.IsShadowNote("Mine to 245"), false, "another note")
eq(L.ShadowCall({ calls = { ["buy:1"] = 4000 } }, "buy:1"), "would +40s", "a skipped flip's proof")
eq(L.ShadowCall({ calls = { ["buy:1"] = { gold = -1200, state = "lost" } } }, "buy:1"), "would lose 12s", "a loss")
eq(L.ShadowCall({ calls = { ["buy:1"] = { gold = 0, state = "missed" } } }, "buy:1"), nil, "never at the max: nothing")
eq(L.ShadowCall(shadow, "buy:1"), nil, "no per-call proof: nothing")

-- The Next press -------------------------------------------------------------------
local pick = L.NextPick({ combat = true, ah = true, post = { name = "Mithril Bar", qty = 20, price = 3100, priced = true } })
eq(pick.kind, "combat", "combat first"); eq(pick.ready, false, "nothing in combat")
pick = L.NextPick({ ah = true, post = { name = "Mithril Bar", qty = 20, price = 3100, priced = true }, buy = { name = "Iron Bar", qty = 10, max = 900 } })
eq(pick.kind, "post", "at the house: the post first")
eq(pick.label, "Next: Post Mithril Bar \195\151" .. "20" .. DOT .. "31s", "Next: Post Mithril Bar ×20 · 31s")
pick = L.NextPick({ ah = true, post = { name = "Mithril Bar", qty = 1, price = 3100 } })
eq(pick.label, "Next: Post Mithril Bar" .. DOT .. "\226\128\166", "not priced yet: the press asks the house")
pick = L.NextPick({ ah = true, buy = { name = "Iron Bar", qty = 10, max = 900 } })
eq(pick.kind, "buy", "then the buy"); eq(pick.label, "Next: Buy 10 Iron Bar \226\137\164 9s", "Next: Buy 10 Iron Bar ≤ 9s")
pick = L.NextPick({ ah = true, post = { name = "Mithril Bar", qty = 20, price = 3100, priced = true },
  buy = { name = "Iron Bar", armed = "Buy 12  \194\183  \226\137\1649s", ready = true } })
eq(pick.kind, "buy", "a buy pressed once goes on before the post"); eq(pick.label, "Next: Buy 12  \194\183  \226\137\1649s", "its second press")
pick = L.NextPick({ ah = true, buy = { name = "Iron Bar", armed = "Checking\226\128\166", ready = false } })
eq(pick.ready, false, "checking: wait")
pick = L.NextPick({ ah = true, repost = { name = "Mithril Bar", qty = 20 } })
eq(pick.kind, "repost", "a repost when nothing else"); eq(pick.label, "Next: Repost Mithril Bar \195\151" .. "20", "its words")
pick = L.NextPick({ mail = true, collect = { label = "Collect 4", ready = true } })
eq(pick.label, "Next: Collect 4", "at the mailbox"); eq(pick.ready, true, "ready")
pick = L.NextPick({ mail = true, collect = { label = "Bags full", ready = false } })
eq(pick.ready, false, "bags full")
pick = L.NextPick({ merchant = true, vendor = { label = "Sell 5  \194\183  32s" } })
eq(pick.label, "Next: Sell 5  \194\183  32s", "at the merchant")
local errands = {
  { kind = "ah", n = 3, point = { map = 1454, x = 54, y = 66 } },
  { kind = "visit", name = "Hagrus", point = { map = 1454, x = 46, y = 46 } },
  { kind = "vendor", n = 5 },
}
pick = L.NextPick({ errands = errands })
eq(pick.kind, "go", "away: an errand"); eq(pick.label, "Next: AH" .. DOT .. "3 calls", "Next: AH · 3 calls"); eq(pick.ready, true, "its press pins")
pick = L.NextPick({ errands = errands, here = { map = 1454, x = 45, y = 47 } })
eq(pick.label, "Next: Visit Hagrus", "the nearest on his map")
pick = L.NextPick({ errands = errands, here = { map = 1454, x = 0.55, y = 0.65 } })
eq(pick.label, "Next: AH" .. DOT .. "3 calls", "coordinates 0..1 read too")
pick = L.NextPick({ errands = { { kind = "vendor", n = 1 } } })
eq(pick.label, "Next: Vendor" .. DOT .. "1 item", "a vendor errand"); eq(pick.ready, false, "no place to pin")
pick = L.NextPick({ errands = { { kind = "mail", n = 2 } } })
eq(pick.label, "Next: Mailbox" .. DOT .. "2 sold", "sales waiting")
pick = L.NextPick({ ah = true, errands = { { kind = "ah", n = 3 } } })
eq(pick.kind, "none", "at the house with nothing: no walk to the house"); eq(pick.label, "Nothing now", "Nothing now")
eq(L.NextPick({}).ready, false, "nothing at all")

-- Which house ------------------------------------------------------------------------
eq((L.HouseKind({ npcFaction = "Horde", subzone = "The Drag", zone = "Orgrimmar" })), "faction", "Orgrimmar: his faction's")
eq((L.HouseKind({ subzone = "Booty Bay", zone = "Stranglethorn Vale" })), "blackwater", "Booty Bay: Blackwater")
eq((L.HouseKind({ npcFaction = "Neutral", zone = "Somewhere" })), "blackwater", "a neutral auctioneer")
eq((L.HouseKind({ npcFaction = "Horde", subzone = "Booty Bay" })), "faction", "a Horde auctioneer wins over the place")
eq((L.HouseKind({ zone = "Tanaris", subzone = "Gadgetzan" })), "blackwater", "Gadgetzan")
eq((L.HouseKind({ cut = 0.15 })), "blackwater", "a 15% cut"); eq((L.HouseKind({ cut = 15 })), "blackwater", "15 as percent")
eq((L.HouseKind({ cut = 0.05, subzone = "Booty Bay" })), "faction", "a 5% cut wins")
eq((L.HouseKind({ api = true })), "blackwater", "the client says neutral")
eq((L.HouseKind({ api = false, subzone = "Booty Bay" })), "faction", "the client says not")
local kind, why = L.HouseKind({})
eq(kind, "faction", "no signal: his faction's"); eq(why, "default", "said why")
eq((L.HouseKind(nil)), "faction", "nil")

-- House readings ----------------------------------------------------------------------
local store = {}
local rec = L.HouseRecord(store, 3575, L.Tiers({ { unit = 900, qty = 5, own = 5 }, { unit = 1000, qty = 8 }, { unit = 1200, qty = 4, own = 1 } }), 5000)
eq(rec.low, 1000, "the others' lowest"); eq(rec.q, 11, "the others' units"); eq(store[3575], rec, "stored by item")
rec = L.HouseRecord(store, 2, {}, 5000)
eq(rec.low, nil, "sold out: no low"); eq(rec.q, 0, "nothing listed")
store[7] = { low = 1, at = 5000 - 15 * L.DAY }
L.HousePrune(store, 5000, 14)
eq(store[7], nil, "older than 14 days: gone"); eq(store[3575] ~= nil, true, "fresh kept")
eq(L.HouseFresh({ at = 0 }, L.DAY + 1), false, "a day and a second: stale")
eq(L.HouseFresh({ at = 0 }, L.DAY), true, "a day: fresh")

-- The flip between houses ------------------------------------------------------------
local now = 100000
local here = { low = 1000, q = 30, at = now - 60 }
local there = { low = 2000, q = 40, at = now - 3600 }
local f = L.HouseFlip(here, there, { now = now, cut = L.BLACKWATER_CUT, deposit = 50, minGain = 2000 })
eq(f ~= nil, true, "10s here, 20s at Blackwater: a flip")
eq(f.net, 1650, "20s x 0.85 - 50c deposit"); eq(f.max, math.floor(1650 / 1.15), "the max keeps 15%")
eq(f.qty, 10, "a quarter of what Blackwater lists"); eq(f.gain, 6500, "the lot's gain")
eq(L.HouseFlip(here, { low = 1150, q = 40, at = now }, { now = now, cut = L.BLACKWATER_CUT }), nil, "the 15% cut eats it")
eq(L.HouseFlip(here, { low = 2000, q = 40, at = now - L.DAY - 1 }, { now = now, cut = L.BLACKWATER_CUT }), nil, "a day-old price: no flip")
eq(L.HouseFlip(here, { low = 2000, q = 2, at = now }, { now = now, cut = L.BLACKWATER_CUT }), nil, "a lone listing there: no flip")
eq(L.HouseFlip({ low = nil, q = 0, at = now }, there, { now = now }), nil, "sold out here: no flip")
eq(L.HouseFlip({ low = 1000, q = 2, at = now }, there, { now = now, cut = L.BLACKWATER_CUT, minGain = 1000 }).qty, 2, "never more than here lists")
eq(L.HouseFlip({ low = 1400, q = 1, at = now }, there, { now = now, cut = L.BLACKWATER_CUT, minGain = 2000 }), nil, "a small lot under the minimum gain")

-- The tooltip line ---------------------------------------------------------------------
eq(L.BlackwaterLine({ low = 12000, q = 5, at = now - 3 * 3600 }, now), "Blackwater 1g 20s" .. DOT .. "1g 2s after 15%" .. DOT .. "3h", "price, net, age")
eq(L.BlackwaterLine({ q = 0, at = now - 60 }, now), "Blackwater sold out" .. DOT .. "1m", "sold out")
eq(L.BlackwaterLine({ low = 100, at = now - 8 * L.DAY }, now), nil, "a week old: no line")
eq(L.BlackwaterLine(nil, now), nil, "no reading")

-- Stock on either house counts -----------------------------------------------------------
eq(L.Holdings({ bags = { [5] = 2 }, auctions = { [5] = { n = 3 } }, bwAuctions = { [5] = { n = 4 } } }, 5), 9, "bags + his house + Blackwater")
eq(L.Holdings({ bwAuctions = { [5] = { n = 4 } } }, 5, true), 0, "no auctions asked")

-- A craft call keeps its Craft row (its press tracks the batch's mats) -----------------
local row = { key = "r1", out = 900, signal = "Make", profit = 100, recipe = { name = "X" } }
local kept = L.CraftCheck({ { act = "craft", id = 900, qty = 2 } }, { row })
eq(kept[1].craft, row, "the row rides on the call")

-- 0.16.0: fills (planned against paid) -----------------------------------------------------
local fills = {}
local f = L.FillRecord(fills, { kind = "buy", id = 3860, units = 12, planUnits = 12, planned = 10300, paid = 10300, ok = true, call = "buy:1" }, 1000)
eq(#fills, 1, "one row"); eq(f.t, 1000, "stamped"); eq(f.slip, 0, "no slip")
f = L.FillRecord(fills, { kind = "post", id = 2840, units = 20, planned = 40, paid = 55, ok = false }, 1001)
eq(f.slip, 15, "15c more than planned")
f = L.FillRecord(fills, { kind = "post", id = 2841, units = 0, planned = 60, ok = false }, 1002)
eq(f.slip, nil, "nothing paid: no slip")
eq(fills[1].kind, "buy", "oldest first")
for i = 1, 5 do L.FillRecord(fills, { kind = "buy", id = i }, 2000 + i, 4) end
eq(#fills, 4, "kept to four"); eq(fills[1].id, 2, "the oldest went")
L.FillRecord(fills, { kind = "buy", id = 9 }, 2005 + 31 * L.DAY)
eq(#fills, 1, "a month later only the new one stays")
eq(L.FillRecord(nil, { kind = "buy" }, 1), nil, "no log, nothing")
eq(L.FillRecord(fills, nil, 1), nil, "no fill, nothing")
fills = { { t = 1, ok = true, slip = 0 }, { t = 2, ok = false, slip = 15 }, "junk", { t = 3, ok = true } }
L.FillPrune(fills, 10, 10, 1)
eq(#fills, 3, "junk pruned, the rows kept")
local s = L.FillSummary(fills)
eq(s.n, 3, "three fills"); eq(s.ok, 2, "two as planned"); eq(s.slip, 15, "15c slipped")
eq(L.FillSummary(fills, 2).n, 2, "since t = 2")

-- The post's receipt ----------------------------------------------------------------------------
local text, ok = L.PostReceipt({ units = 20, price = 3100, deposit = 40 }, { created = true, deposit = 40 })
eq(text, "Posted 20" .. "  \194\183  " .. "31s", "Posted 20 · 31s"); eq(ok, true, "as planned")
text, ok = L.PostReceipt({ units = 20, price = 3100, deposit = 400 }, { created = true, deposit = 500 })
eq(text, "Posted 20  \194\183  31s  \194\183  deposit 5s not 4s", "the deposit differs"); eq(ok, false, "not ok")
text, ok = L.PostReceipt({ units = 20, price = 3100, deposit = 400 }, { created = true, deposit = 403 })
eq(ok, true, "within 1%")
text, ok = L.PostReceipt({ units = 20, price = 3100, deposit = 40 }, { created = true })
eq(ok, true, "the deposit unread (posts overlapped): the acknowledgement is enough")
text, ok = L.PostReceipt({ units = 20, price = 3100 }, { created = false })
eq(text, "Not posted", "Not posted"); eq(ok, false, "not ok")
eq((L.PostReceipt(nil, nil)), "Not posted", "nothing known: not posted")

-- A post's end reaches its call -------------------------------------------------------------------
local outcomes = {
  ["sell:2840"] = { state = "done", id = 2840, qty = 20, done = 100 },
  ["x1"] = { state = "done", id = 2840, qty = 20, done = 200, act = "post" },
  ["buy:2840"] = { state = "done", id = 2840, qty = 20, done = 300, paid = 100 },
  ["sell:7"] = { state = "done", id = 7, done = 50 },
}
local o = L.LinkPostEnd(outcomes, 2840, "expired", 1000, 20)
eq(o, outcomes["x1"], "the newest done post call of the item (a buy never)"); eq(o.expired, 1000, "stamped"); eq(o.back, 20, "the units back")
o = L.LinkPostEnd(outcomes, 2840, "cancelled", 1001)
eq(o, outcomes["sell:2840"], "then the older one (an id the sell list made)"); eq(o.cancelled, 1001, "cancelled")
eq(L.LinkPostEnd(outcomes, 2840, "expired", 1002), nil, "none left")
outcomes["sell:7"].sold = 60
eq(L.LinkPostEnd(outcomes, 7, "expired", 1003), nil, "a sold one never")
eq(L.LinkPostEnd(nil, 7, "expired", 1), nil, "nil")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
