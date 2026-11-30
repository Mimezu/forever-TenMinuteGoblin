-- lua5.1 tests\test_gold.lua [addon folder]: Money's panel (0.15.0): the
-- purse readings, gold over time, several characters summed, where the
-- money came from.
local folder = arg[1] or "."
dofile(folder .. "/MoneyLog.lua")
local M = TenMinuteGoblin.MoneyLog
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end

-- Readings -------------------------------------------------------------------------
local DAY, HOUR = 86400, 3600
local today = 20000
local t0 = today * DAY                      -- today's midnight
local store = M.Fresh(nil)
eq(M.GoldSample(store, t0 + 2 * HOUR + 10, 50000), true, "a reading")
M.GoldSample(store, t0 + 2 * HOUR + 900, 52000)
eq(store.hours[today * 24 + 2], 52000, "the hour keeps its last reading")
eq(store.eod[today], 52000, "the day too")
M.GoldSample(store, t0 - 100 * HOUR, 1)
M.GoldSample(store, t0 + 2 * HOUR + 950, 52000)
eq(store.hours[today * 24 - 100], nil, "older than 48 h: gone")
eq(M.GoldSample(store, t0, nil), false, "no gold, no reading")

-- Gold at each day's end ---------------------------------------------------------------
store = M.Fresh(nil)
M.Record(store, today, "in", "ah", 3000)        -- today +30s
M.Record(store, today - 1, "out", "repair", 1000) -- yesterday -10s
M.Record(store, today - 2, "in", "loot", 500)
local line = M.GoldLine(store, 100000, today - 6, today)
eq(#line, 7, "a week: seven days")
eq(line[7].gold, 100000, "today: the purse now")
eq(line[6].gold, 97000, "yesterday's end: less today's net")
eq(line[5].gold, 98000, "the day before: plus yesterday's spending")
eq(line[1].key, today - 6, "oldest first")
store.eod = { [today - 1] = 96500 }
line = M.GoldLine(store, 100000, today - 2, today)
eq(line[2].gold, 96500, "a real reading wins over the sum")
eq(line[1].gold, 97500, "and the days before follow from it")
eq(#M.GoldLine(store, nil, today - 2, today), 0, "no purse: no line")
line = M.GoldLine(store, 100000, nil, today)
eq(line[1].key, today - 2, "All time starts at the oldest day known")

-- Today by the hour -------------------------------------------------------------------
store = M.Fresh(nil)
M.Record(store, today, "in", "ah", 2000)
store.hours = { [today * 24 + 1] = 99000 }
line = M.HourLine(store, 100000, t0 + 3 * HOUR + 5)
eq(line[1].gold, 98000, "the day opens at the purse less today's net")
eq(line[1].key, today * 24 - 1, "the opening point")
eq(line[2].gold, 98000, "midnight's hour: the opening")
eq(line[3].gold, 99000, "1 am: its reading")
eq(line[4].gold, 99000, "2 am: carried")
eq(line[#line].gold, 100000, "now: the purse")
store.eod = { [today - 1] = 97000 }
eq(M.HourLine(store, 100000, t0 + 5)[1].gold, 97000, "yesterday's last reading opens the day")

-- Several characters --------------------------------------------------------------------
local sum = M.SumLines({ { { key = 1, gold = 10 }, { key = 2, gold = 20 }, { key = 3, gold = 30 } },
  { { key = 2, gold = 5 }, { key = 3, gold = 7 } } })
eq(#sum, 3, "every key"); eq(sum[1].gold, 15, "a line before its start counts its first value")
eq(sum[2].gold, 25, "summed"); eq(sum[3].gold, 37, "summed")
eq(#M.SumLines({}), 0, "nothing")

-- Where it came from ----------------------------------------------------------------------
local list, total = M.Sources({ cats = { ["in:ah"] = 600, ["in:loot"] = 200, ["in:mail"] = 100, ["in:other"] = 100, ["out:repair"] = 999 } })
eq(total, 1000, "income only")
eq(list[1].label, "AH", "AH first"); eq(list[1].amount, 600, "AH"); eq(list[1].share, 0.6, "its share")
eq(list[2].amount, 0, "vendor at zero, still listed"); eq(list[3].amount, 200, "loot")
eq(list[5].label, "Other", "other last"); eq(list[5].amount, 200, "mail and other")
local lo, hi = M.Range({ { gold = 5 }, { gold = 2 }, { gold = 9 } })
eq(lo, 2, "low"); eq(hi, 9, "high")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
