-- lua5.1 tests\test_crates.lua [addon folder]
local folder = arg[1] or "."
dofile(folder .. "/Crates.lua")
local C = TenMinuteGoblin.Crates
local fails = 0
local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- The list: 30 crates, favor by tier and colour, every material known once
eq(#C.LIST, 30, "thirty crates")
local favor = {}
for _, c in ipairs(C.LIST) do favor[c[2]] = c[3] end
eq(favor["Apprentice Herbs"], 5, "white apprentice 5"); eq(favor["Artisan Curiosities"], 20, "white artisan 20")
eq(favor["Apprentice Parts"], 10, "green apprentice 10"); eq(favor["Artisan Ingots"], 40, "green artisan 40")
eq(C.MAT["Mithril Bar"], 3860, "materials by name"); eq(C.BY_ID[248709][2], "Expert Ingots", "crates by item")
local mats = 0
for _ in pairs(C.MAT) do mats = mats + 1 end
eq(mats, 96, "96 materials")

-- Prices: Expert Ingots 20s 8c; Mithril Bar 30s, Steel Bar 50s, Gold Bar none today (usual 40s)
local prices = { [248709] = { 2008, true }, [3860] = { 3000, true }, [3859] = { 5000, true }, [3577] = { 4000, false } }
local function price(id) local p = prices[id]; if p then return p[1], p[2] end end
local row = C.Price(C.BY_ID[248709], price)
eq(row.best.name, "Gold Bar", "cheapest bundle: 10 Gold Bar at 40s = 4g"); eq(row.best.cost, 40000, "bundle cost")
eq(row.coin, 1500, "the hand-in pays 15s for 30 favor")
eq(row.total, 42008 - 1500, "crate + bundle - coin"); eq(row.per, (42008 - 1500) / 30, "per favor"); eq(row.old, true, "an old price says so")
eq(row.bundles[2].name, "Mithril Bar", "then 20 Mithril Bar 6g"); eq(row.bundles[3].name, "Steel Bar", "then 15 Steel Bar 7g 50s")

-- no crate price: no total, but the bundles still rank
local noCrate = C.Price(C.BY_ID[248706], function(id) if id == 3575 then return 1000, true end end)
eq(noCrate.per, nil, "no crate on the house, no rank"); eq(noCrate.best.name, "Iron Bar", "the priced bundle first")
eq(noCrate.bundles[2].cost, nil, "an unpriced bundle last")

-- Rank: cheapest per favor first, unpriced at the end
prices[248703] = { 1088, true }; prices[2840] = { 25, true }        -- Apprentice Ingots + 20 Copper Bar = 15s 88c / 10
local ranked = C.Rank(price)
eq(ranked[1].name, "Apprentice Ingots", "cheapest per favor first"); eq(ranked[1].per, (1088 + 500 - 500) / 10, "its per favor")
eq(ranked[2].name, "Expert Ingots", "then the next")
eq(ranked[3].per, nil, "then the unpriced"); eq(#ranked, 30, "every crate listed")

-- The tooltip: its bundles win when every name is known
local tip = C.FromTooltip({ "Waylaid Crate: Journeyman Parts", "Use: Fill the crate with any bundle from the following list:", "- 8 Bronze Tube", "- 4 Gold Power Core", "Crafting Reagent" })
eq(#tip, 2, "two bundles read"); eq(tip[2][1], 4, "the tooltip's quantity"); eq(tip[2][2], 10558, "the material's item")
eq(C.FromTooltip({ "- 3 Mystery Thing" }), nil, "an unknown material: keep the list")
eq(C.FromTooltip({ "Max Stack: 5" }), nil, "no bundle lines: keep the list")
local over = C.Rank(price, function(id) if id == 248709 then return { { 1, 3860, "Mithril Bar" } } end end)
for _, r in ipairs(over) do if r.id == 248709 then eq(r.best.cost, 3000, "the tooltip's bundles are used") end end

-- Cross-check: WaylaidCost (Shakam) has the same crates, bundles and counts
local ok = pcall(dofile, folder .. "/../WaylaidCost/Data.lua")
if ok and WaylaidCostCrates then
  local same = 0
  for _, t in ipairs(WaylaidCostCrates) do
    local c = C.BY_ID[t.itemID]
    if c and #c[4] == #t.bundles then
      local all = true
      for i, b in ipairs(t.bundles) do
        local found = false
        for _, m in ipairs(c[4]) do if m[1] == b[1] and m[2] == b[3] then found = true end end
        all = all and found
      end
      if all then same = same + 1 end
    end
  end
  eq(same, 30, "WaylaidCost agrees on all 30 crates")
end

if fails > 0 then print(fails .. " failed"); os.exit(1) end
print("ok")
