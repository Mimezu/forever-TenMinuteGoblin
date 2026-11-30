-- lua5.1 tests\test_helperrow.lua [addon folder]
-- The goblin row's pure parts: bits, CRC, encode/decode, the fixture vectors WoW Helper
-- writes (tests\fixtures\helperlink-goblin-vectors.txt), the call index.
local folder = arg[1] or "."
dofile(folder .. "/HelperRow.lua")
local R = TenMinuteGoblin.HelperRow
local fails = 0

local function eq(a, b, msg)
  if a ~= b then
    fails = fails + 1
    print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b))
  end
end

-- CRC-8, poly 0x07, init 0: the check value of "123456789" is 0xF4 (PROTOCOL-V2)
local bytes = {}
for i = 1, 9 do bytes[i] = string.byte("123456789", i) end
eq(R.Crc8(bytes), 0xF4, "crc check value")
eq(R.Crc8({}), 0, "crc of nothing")

-- round trip
local s = { seq = 5, event = R.EVENT.merchant, mode = 2, combat = true, instance = false, dead = false, ah = false, merchant = true, resting = true, index = 12, id = 1286, value = 66 }
local cells = R.Encode(s)
eq(#cells, 24, "24 cells")
eq(cells[1][2], 1, "green marker")
local d, why = R.Decode(cells)
eq(why, nil, "decodes")
for k, v in pairs(s) do eq(d[k], v, "field " .. k) end

-- caps
d = R.Decode(R.Encode({ seq = 17, event = 1, mode = 9, id = 5000000, value = 99999, index = 999 }))
eq(d.seq, 1, "seq wraps")
eq(d.mode, 3, "mode capped")
eq(d.id, 1048575, "id capped at 20 bits")
eq(d.value, 65535, "value capped")
eq(d.index, 255, "index capped")

-- one flipped bit never passes
local bad = R.Encode(s)
bad[7][2] = 1 - bad[7][2]
local _, err = R.Decode(bad)
eq(err, "crc", "a flipped bit")
bad = R.Encode(s)
bad[1] = { 1, 0, 0 }
_, err = R.Decode(bad)
eq(err, "marker", "another row's marker")
_, err = R.Decode({})
eq(err, "length", "too short")

-- WoW Helper reads the row: its data addon's word (1 or true), nothing else
eq(R.HelperReads({ goblinRow = 1 }), true, "helper reads (1)")
eq(R.HelperReads({ goblinRow = true }), true, "helper reads (true)")
eq(R.HelperReads({ goblinRow = 2 }), false, "another version is not this row")
eq(R.HelperReads({}), false, "no word")
eq(R.HelperReads(nil), false, "no data addon")
-- the game part (R.Fields) is not loaded under lua5.1; Gamepad Companion's hook (R.Changed) is
-- nil until it sets it; R.Carried is gone (the line always carries the row)
eq(R.Fields, nil, "no game part here")
eq(R.Changed, nil, "no carrier")
eq(R.Carried, nil, "no carrier")

-- WoW Helper's vectors: "seq event mode flags index id value : cells as r*4+g*2+b"
local f = io.open(folder .. "/tests/fixtures/helperlink-goblin-vectors.txt", "r")
if not f then
  fails = fails + 1
  print("FAIL no fixture file")
else
  local lines = 0
  for line in f:lines() do
    local head, tail = line:match("^(.-)%s*:%s*(.-)%s*$")
    if head then
      lines = lines + 1
      local seq, event, mode, flags, index, id, value = head:match("^(%d+) (%d+) (%d+) (%d+) (%d+) (%d+) (%d+)$")
      local st = { seq = tonumber(seq), event = tonumber(event), mode = tonumber(mode), index = tonumber(index), id = tonumber(id), value = tonumber(value) }
      local names = { "combat", "instance", "dead", "ah", "merchant", "resting" }
      for k, name in ipairs(names) do st[name] = flags:sub(k, k) == "1" end
      local want = {}
      for n in tail:gmatch("%d+") do
        n = tonumber(n)
        want[#want + 1] = { math.floor(n / 4) % 2, math.floor(n / 2) % 2, n % 2 }
      end
      local got = R.Encode(st)
      local same = #got == #want
      for i = 1, #want do
        if same and (got[i][1] ~= want[i][1] or got[i][2] ~= want[i][2] or got[i][3] ~= want[i][3]) then same = false end
      end
      eq(same, true, "vector " .. lines .. " encodes as the helper's")
      local back = R.Decode(want)
      eq(back and back.id, st.id, "vector " .. lines .. " decodes (id)")
      eq(back and back.value, st.value, "vector " .. lines .. " decodes (value)")
      eq(back and back.combat, st.combat, "vector " .. lines .. " decodes (combat)")
    end
  end
  f:close()
  eq(lines >= 30, true, "fixture lines")
end

-- the call index: ADVICE_KEYS order (sell, hold, buy, vendor, craft, farm, learn), then list order
local advice = {
  sell = { { call = "post:1:1" }, { call = "post:2:1" } },
  hold = { { call = "hold:3" } },
  buy = { { call = "buy:4:1" } },
  farm = { { call = "farm:0:1" } },
  gap = { { call = "gap:9:1" } },
}
eq(R.CallIndex(advice, "post:1:1"), 1, "first sell")
eq(R.CallIndex(advice, "hold:3"), 3, "the hold after the sells")
eq(R.CallIndex(advice, "buy:4:1"), 4, "buy")
eq(R.CallIndex(advice, "farm:0:1"), 5, "farm")
eq(R.CallIndex(advice, "gap:9:1"), 0, "gap is not advice")
eq(R.CallIndex(advice, "nope"), 0, "unknown")
eq(R.CallIndex(nil, "post:1:1"), 0, "no data")

-- helpers
eq(R.Silver(6612), 66, "silver")
eq(R.Silver(-5), 0, "no negative silver")
eq(R.Silver(99999999), 65535, "silver capped")
eq(R.NpcID("Creature-0-4234-0-11-1286-0000123456"), 1286, "npc id from a guid")
eq(R.NpcID("Player-1-00001234"), nil, "a player is no vendor")
eq(R.NpcID(nil), nil, "no guid")
-- 0.5.2: secret GUIDs are nothing; what is worth a card
issecretvalue = function(v) return type(v) == "table" and v.secret == true end
eq(R.NpcID({ secret = true }), nil, "a secret guid is skipped without string work")
eq(R.NpcID("Creature-0-4234-1-123-3344-000A1B2C3D"), 3344, "a plain guid still reads")
issecretvalue = nil
eq(R.Worth({ act = "craft", gain = 1800 }), false, "an 18s craft is no card")
eq(R.Worth({ act = "visit", gain = 4000 }), false, "a small visit is no card")
eq(R.Worth({ act = "buy", gain = 20000 }), true, "a 2g deal is")
eq(R.Worth({ act = "buy", gain = 9000 }, { bigDeal = 8000 }), true, "the rules set the bar")
eq(R.Worth({ act = "post", gain = 300, tier = 1 }), true, "his own tier-1 post is")
eq(R.Worth({ act = "post", gain = 300, tier = 2 }), false, "a tier-2 post is not")
eq(R.Worth({ act = "post", gain = 300, tier = 1, live = true }), false, "a live sell under the bar is not")
eq(R.Worth(nil), false, "no call")

if fails == 0 then
  print("test_helperrow: ok")
else
  print("test_helperrow: " .. fails .. " failed")
  os.exit(1)
end
