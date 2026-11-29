-- lua5.1 tests\test_writs.lua [addon folder]
local folder = arg[1] or "."
dofile(folder .. "/Writs.lua")
local W = TenMinuteGoblin.Writs
local fails = 0
local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- The list: 150 writs, 45 / 60 / 45 by tier, every line read
eq(#W.LIST, 150, "150 writs")
local tiers, seen, dup = {}, {}, 0
for _, w in ipairs(W.LIST) do
  tiers[w.tier] = (tiers[w.tier] or 0) + 1
  if seen[w.writ] then dup = dup + 1 end
  seen[w.writ] = true
end
eq(tiers.J, 45, "journeyman"); eq(tiers.E, 60, "expert"); eq(tiers.A, 45, "artisan"); eq(dup, 0, "no writ twice")
local shot, blade
for _, w in ipairs(W.LIST) do
  if w.name == "Crafted Solid Shot" then shot = w end
  if w.name == "Wicked Mithril Blade" then blade = w end
end
eq(shot.qty, 200, "Crafted Solid Shot x 200"); eq(shot.npc, "Kixxle", "its hand-in")
eq(blade.item, 7943, "the item to deliver"); eq(blade.zone, "Swamp of Sorrows", "its hand-in"); eq(W.Quest(blade.writ), 94276, "its daily quest")

-- Prices: Wicked Mithril Blade's writ 2s 49c, the blade 1g 20s; the expert pouch 36s
local prices = { [264076] = { 249, true }, [7943] = { 12000, true }, [264037] = { 1000, true }, [8069] = { 3, false } }
local function price(id) local p = prices[id]; if p then return p[1], p[2] end end
local row = W.Price(blade, price)
eq(row.rep, 125, "expert 125"); eq(row.net, 249 + 12000 - 5000, "writ + item - pouch (the lowest reported, 50s)"); eq(row.per, (249 + 12000 - 5000) / 125, "per reputation")
eq(blade.npc, "Mukomonji", "a hand-in filled from WaylaidCost"); eq(W.Quest(264011), 94004, "the one quest off the pattern")
local unknown = 0
for _, w in ipairs(W.LIST) do if not w.zone then unknown = unknown + 1 end end
eq(unknown, 4, "four hand-ins still unknown")
eq(row.old, false, "today's prices")
local s = W.Price(shot, price)
eq(s.itemCost, 600, "200 shots at 3c"); eq(s.net, 1000 + 600 - 2196, "journeyman pouch 21s 96c"); eq(s.old, true, "an old price says so")

-- Rank: cheapest per reputation first; unpriced next; done today last
local ranked = W.Rank(price)
eq(ranked[1].name, "Crafted Solid Shot", "cheapest per rep first"); eq(ranked[2].name, "Wicked Mithril Blade", "then the blade")
eq(ranked[3].per, nil, "then the unpriced"); eq(#ranked, 150, "every writ listed")
local doneRank = W.Rank(price, function(writ) return writ == 264037 end)
eq(doneRank[1].name, "Wicked Mithril Blade", "done today leaves the top"); eq(doneRank[150].name, "Crafted Solid Shot", "and goes last")
eq(doneRank[150].done, true, "marked done")

-- Receipt: 15 favor at 2s each + a 1s crate, for 50 reputation
eq(W.ReceiptPer(200, 100), (15 * 200 + 100) / 50, "receipt per reputation")
eq(W.ReceiptPer(nil, 100), nil, "no crate price, no receipt")

if fails > 0 then print(fails .. " failed"); os.exit(1) end
print("ok")
