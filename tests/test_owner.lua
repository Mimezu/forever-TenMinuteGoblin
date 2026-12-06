-- lua5.1 tests\test_owner.lua [addon folder]
-- Owner stamps on per-character records, and his faction's house kept per side.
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

-- Owner stamp ---------------------------------------------------------------
local his = { name = "Alberich", inventory = { bags = { [2772] = 20 } }, posts = { { id = 1 } }, recipes = { Mining = {} } }
eq(L.OwnRecord(his, "Player-1-A"), false, "an unstamped record is not reset")
eq(his.guid, "Player-1-A", "it takes the stamp")
eq(his.inventory.bags[2772], 20, "its data stays")
eq(L.OwnRecord(his, "Player-1-A"), false, "his own record again")
eq(#his.posts, 1, "posts kept")

-- Heirloom copied his record onto Mime
local copy = { name = "Alberich", guid = "Player-1-A", gold = 5000, level = 40, zone = 1458,
  inventory = { bags = { [2772] = 20 } }, posts = { { id = 1 } }, recipes = { Mining = {} },
  professions = { Mining = {} }, trainers = { [1] = {} }, zones = { [1458] = 1 }, class = "PALADIN" }
eq(L.OwnRecord(copy, "Player-1-B"), true, "a copied record is reset")
eq(copy.guid, "Player-1-B", "and stamped for her")
for _, k in ipairs({ "inventory", "posts", "recipes", "professions", "trainers", "zones", "gold", "level", "zone" }) do
  eq(copy[k], nil, "copied " .. k .. " gone")
end
eq(his.inventory.bags[2772], 20, "his record untouched")
eq(L.OwnRecord(copy, nil), false, "no GUID: nothing done")
eq(L.OwnRecord(copy, "Player-1-B"), false, "her record now")

local money = { guid = "Player-1-A", days = { [1] = { ["in:ah"] = 5 } }, weeks = {}, flips = {}, hours = {}, eod = {} }
eq(L.OwnRecord(money, "Player-1-B", L.MONEY_DATA), true, "copied money reset")
eq(money.days, nil, "copied days gone")

-- Houses per side ---------------------------------------------------------------
local houses = { faction = { items = { [2772] = { t = 1 } }, where = { map = 1458 } }, blackwater = { items = {} },
  mailWhere = { map = 1458 }, last = { kind = "faction", npcFaction = "Horde" } }
local horde = houses.faction
eq(L.FactionHouses(houses, "Horde"), false, "Horde: the old readings are his")
eq(houses.factionOf, "Horde", "marked Horde")
eq(houses.faction, horde, "same table")
eq(L.FactionHouses(houses, "Alliance"), true, "Alliance swaps")
eq(next(houses.faction.items), nil, "Alliance starts with no readings")
eq(houses.mailWhere, nil, "and no mailbox")
eq(houses.sides.Horde.house, horde, "Horde readings wait")
eq(houses.sides.Horde.mailWhere.map, 1458, "Horde mailbox waits")
houses.faction.items[1] = { t = 2 }
houses.mailWhere = { map = 1453 }
eq(L.FactionHouses(houses, "Horde"), true, "back to Horde")
eq(houses.faction, horde, "Horde readings back")
eq(houses.mailWhere.map, 1458, "Horde mailbox back")
eq(houses.sides.Alliance.house.items[1].t, 2, "Alliance readings kept apart")
eq(houses.sides.Horde, nil, "no copy left behind")
eq(houses.blackwater ~= nil, true, "Blackwater shared")
eq(L.FactionHouses(houses, nil), false, "no faction: nothing moves")

-- Old readings without a known side: Horde
local old = { faction = { items = { [1] = {} } }, last = { kind = "blackwater", npcFaction = "Neutral" } }
eq(L.FactionHouses(old, "Alliance"), true, "unknown side counts as Horde")
eq(old.sides.Horde.house.items[1] ~= nil, true, "under Horde")
local ally = { faction = { items = { [1] = {} } }, last = { kind = "faction", npcFaction = "Alliance" } }
eq(L.FactionHouses(ally, "Alliance"), false, "readings seen at an Alliance auctioneer stay Alliance")

if fails == 0 then print("test_owner: all passed") else print("test_owner: " .. fails .. " failed"); os.exit(1) end
