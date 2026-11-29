-- Waylaid Crates, pure (no WoW API): every crate, the bundles that fill it,
-- the Merchant's Favor it gives, and the ranking by cost per favor (the
-- crate's price + its cheapest bundle, over its favor). Tested in tests\.
-- The bundles are the crates' tooltips (wowhead, 1.60.1, 2026-11-29); in the
-- game the crate's own tooltip is read and wins (C.FromTooltip).
TenMinuteGoblin = TenMinuteGoblin or {}
local C = {}
TenMinuteGoblin.Crates = C

-- { crate item, name, favor, bundles { qty, item, name } }
C.LIST = {
  -- white: herbs, ore, textiles, curiosities
  { 248682, "Apprentice Herbs", 5, { { 20, 2447, "Peacebloom" }, { 20, 765, "Silverleaf" }, { 10, 2449, "Earthroot" }, { 10, 785, "Mageroyal" }, { 10, 2450, "Briarthorn" } } },
  { 248683, "Apprentice Ore", 5, { { 20, 2770, "Copper Ore" }, { 20, 2771, "Tin Ore" } } },
  { 248684, "Apprentice Textiles", 5, { { 40, 2589, "Linen Cloth" }, { 20, 2318, "Light Leather" } } },
  { 248685, "Apprentice Curiosities", 5, { { 20, 10940, "Strange Dust" }, { 4, 10939, "Greater Magic Essence" }, { 6, 10978, "Small Glimmering Shard" }, { 2, 11084, "Large Glimmering Shard" } } },
  { 248686, "Journeyman Herbs", 10, { { 10, 3820, "Stranglekelp" }, { 10, 2453, "Bruiseweed" }, { 10, 3355, "Wild Steelbloom" }, { 10, 3369, "Grave Moss" }, { 10, 3356, "Kingsblood" } } },
  { 248687, "Journeyman Ore", 10, { { 10, 2775, "Silver Ore" }, { 20, 2772, "Iron Ore" } } },
  { 248688, "Journeyman Textiles", 10, { { 20, 2592, "Wool Cloth" }, { 40, 4306, "Silk Cloth" }, { 20, 2319, "Medium Leather" } } },
  { 248689, "Journeyman Curiosities", 10, { { 20, 11083, "Soul Dust" }, { 4, 11082, "Greater Astral Essence" }, { 6, 11138, "Small Glowing Shard" }, { 2, 11139, "Large Glowing Shard" } } },
  { 248690, "Earthly Expert Herbs", 15, { { 20, 3357, "Liferoot" }, { 10, 3818, "Fadeleaf" }, { 10, 3821, "Goldthorn" }, { 10, 3358, "Khadgar's Whisker" } } },
  { 248691, "Flowering Expert Herbs", 15, { { 10, 3819, "Wintersbite" }, { 10, 4625, "Firebloom" }, { 20, 8831, "Purple Lotus" }, { 10, 8836, "Arthas' Tears" } } },
  { 248692, "Expert Ore", 15, { { 10, 2776, "Gold Ore" }, { 20, 3858, "Mithril Ore" } } },
  { 248693, "Expert Textiles", 15, { { 40, 4338, "Mageweave Cloth" }, { 20, 4234, "Heavy Leather" } } },
  { 248694, "Expert Curiosities", 15, { { 20, 11137, "Vision Dust" }, { 4, 11135, "Greater Mystic Essence" }, { 6, 11177, "Small Radiant Shard" }, { 2, 11178, "Large Radiant Shard" } } },
  { 248695, "Earthly Artisan Herbs", 20, { { 10, 13464, "Golden Sansam" }, { 20, 8838, "Sungrass" }, { 10, 8839, "Blindweed" }, { 10, 8845, "Ghost Mushroom" }, { 10, 8846, "Gromsblood" } } },
  { 248696, "Flowering Artisan Herbs", 20, { { 20, 13463, "Dreamfoil" }, { 20, 13465, "Mountain Silversage" }, { 20, 13466, "Plaguebloom" }, { 20, 13467, "Icecap" } } },
  { 248697, "Artisan Ore", 20, { { 10, 7911, "Truesilver Ore" }, { 20, 10620, "Thorium Ore" }, { 20, 11370, "Dark Iron Ore" } } },
  { 248698, "Artisan Textiles", 20, { { 40, 14047, "Runecloth" }, { 20, 4304, "Thick Leather" }, { 20, 8170, "Rugged Leather" } } },
  { 248699, "Artisan Curiosities", 20, { { 20, 11176, "Dream Dust" }, { 4, 11175, "Greater Nether Essence" }, { 6, 14343, "Small Brilliant Shard" }, { 2, 14344, "Large Brilliant Shard" } } },
  -- green: fabrics, ingots, parts
  { 248702, "Apprentice Fabrics", 10, { { 2, 4231, "Cured Light Hide" }, { 20, 2996, "Bolt of Linen Cloth" } } },
  { 248703, "Apprentice Ingots", 10, { { 20, 2840, "Copper Bar" }, { 20, 3576, "Tin Bar" }, { 10, 2841, "Bronze Bar" } } },
  { 248704, "Apprentice Parts", 10, { { 16, 4359, "Handful of Copper Bolts" }, { 16, 4361, "Copper Tube" }, { 4, 4363, "Copper Modulator" } } },
  { 248705, "Journeyman Fabrics", 20, { { 6, 2997, "Bolt of Woolen Cloth" }, { 10, 4305, "Bolt of Silk Cloth" }, { 2, 4233, "Cured Medium Hide" } } },
  { 248706, "Journeyman Ingots", 20, { { 10, 2842, "Silver Bar" }, { 20, 3575, "Iron Bar" } } },
  { 248707, "Journeyman Parts", 20, { { 8, 4371, "Bronze Tube" }, { 7, 4375, "Whirring Bronze Gizmo" }, { 4, 4382, "Bronze Framework" }, { 45, 10558, "Gold Power Core" } } },
  { 248708, "Expert Fabrics", 30, { { 8, 4339, "Bolt of Mageweave" }, { 2, 4236, "Cured Heavy Hide" } } },
  { 248709, "Expert Ingots", 30, { { 20, 3860, "Mithril Bar" }, { 15, 3859, "Steel Bar" }, { 10, 3577, "Gold Bar" } } },
  { 248710, "Expert Parts", 30, { { 8, 4387, "Iron Strut" }, { 5, 10559, "Mithril Tube" }, { 12, 10560, "Unstable Trigger" }, { 5, 10561, "Mithril Casing" } } },
  { 248711, "Artisan Fabrics", 40, { { 8, 14048, "Bolt of Runecloth" }, { 2, 8172, "Cured Thick Hide" } } },
  { 248712, "Artisan Ingots", 40, { { 2, 11371, "Dark Iron Bar" }, { 10, 6037, "Truesilver Bar" }, { 20, 12359, "Thorium Bar" } } },
  { 248713, "Artisan Parts", 40, { { 5, 15994, "Thorium Widget" }, { 5, 18631, "Truesilver Transformer" }, { 2, 16000, "Thorium Tube" } } },
}

-- every material by name (the tooltip names them, the price wants the item)
C.MAT = {}
for _, crate in ipairs(C.LIST) do
  for _, b in ipairs(crate[4]) do C.MAT[b[3]] = b[2] end
end
C.BY_ID = {}
for _, crate in ipairs(C.LIST) do C.BY_ID[crate[1]] = crate end

-- The bundles a crate's tooltip lists ("- 20 Peacebloom"), when every one is
-- a known material; nil otherwise (keep the list's).
function C.FromTooltip(lines)
  local out = {}
  for _, line in ipairs(lines or {}) do
    local qty, name = tostring(line):match("^%s*%-%s*(%d+)%s+(.-)%s*$")
    if qty then
      local id = C.MAT[name]
      if not id then return nil end
      table.insert(out, { tonumber(qty), id, name })
    end
  end
  return #out > 0 and out or nil
end

-- One crate against today's prices. price(item) -> copper per unit (nil:
-- no price), and whether it is today's (false: only the usual). bundles
-- overrides the list's (the tooltip's). Returns { id, name, favor, crate,
-- bundles = { { qty, id, name, unit, cost } cheapest first }, best, coin,
-- total, per, old } - total (crate + bundle - the hand-in's coin) / per nil
-- when the crate or every bundle has no price.
-- The hand-in pays coin too: 50c per favor (2s 50c for 5 favor .. 20s for
-- 40; the hand-in quests' money, as WaylaidCost lists them, 2026-11-29).
C.COIN_PER_FAVOR = 50

function C.Price(crate, price, bundles)
  local id, name, favor = crate[1], crate[2], crate[3]
  local row = { id = id, name = name, favor = favor, bundles = {}, coin = favor * C.COIN_PER_FAVOR }
  local cp, cfresh = price(id)
  row.crate = cp
  row.old = cp ~= nil and cfresh == false
  for _, b in ipairs(bundles or crate[4]) do
    local unit, fresh = price(b[2])
    local item = { qty = b[1], id = b[2], name = b[3], unit = unit, cost = unit and unit * b[1] or nil, old = unit ~= nil and fresh == false }
    table.insert(row.bundles, item)
  end
  table.sort(row.bundles, function(a, b)
    if (a.cost ~= nil) ~= (b.cost ~= nil) then return a.cost ~= nil end
    if a.cost and a.cost ~= b.cost then return a.cost < b.cost end
    return a.name < b.name
  end)
  local best = row.bundles[1]
  if best and best.cost then
    row.best = best
    if cp then
      row.total = cp + best.cost - row.coin
      row.per = row.total / favor
      row.old = row.old or best.old
    end
  end
  return row
end

-- Every crate, cheapest per favor first; crates with no price at the end
-- (by name). tooltip(item) -> bundles or nil.
function C.Rank(price, tooltip)
  local rows = {}
  for _, crate in ipairs(C.LIST) do
    table.insert(rows, C.Price(crate, price, tooltip and tooltip(crate[1]) or nil))
  end
  table.sort(rows, function(a, b)
    if (a.per ~= nil) ~= (b.per ~= nil) then return a.per ~= nil end
    if a.per and a.per ~= b.per then return a.per < b.per end
    return a.name < b.name
  end)
  return rows
end
