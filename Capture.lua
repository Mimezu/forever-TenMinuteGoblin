-- Pure captures for the analyser (no WoW API): the lot ledger (a cost basis
-- per item), farm sessions (what an outing gathered) and trade-chat demand
-- (WTB / WTS lines). Tested in tests\test_capture.lua.
TenMinuteGoblin = TenMinuteGoblin or {}
local C = {}
TenMinuteGoblin.Capture = C

C.LOT_MAX = 20          -- lots kept per item, newest first
C.LOT_MERGE = 300       -- buys within five minutes merge into one lot
C.FARM_IDLE = 300       -- a session ends after five minutes without a gain
C.FARM_MIN = 300        -- sessions shorter than five minutes are dropped
C.FARM_MAX = 30         -- sessions kept
C.DEMAND_KEEP = 48 * 3600

---------------------------------------------------------------------------
-- Lots: lots[itemID] = { { q, c, t, made, gathered }, ... } newest first.
-- q units, c = their total cost; made = crafted (the mats' basis), gathered
-- = free (flagged, cost 0).
---------------------------------------------------------------------------

function C.LotAdd(lots, itemID, q, c, now, flags)
  if type(lots) ~= "table" or type(itemID) ~= "number" or type(q) ~= "number" or q <= 0 then return nil end
  flags = flags or {}
  c = (type(c) == "number" and c >= 0) and math.floor(c) or 0
  local list = lots[itemID]
  if type(list) ~= "table" then
    list = {}
    lots[itemID] = list
  end
  local newest = list[1]
  if newest and not newest.made and not newest.gathered and not flags.made and not flags.gathered
      and type(now) == "number" and (now - (newest.t or 0)) <= C.LOT_MERGE then
    newest.q, newest.c, newest.t = newest.q + q, newest.c + c, now
    return newest
  end
  local lot = { q = q, c = c, t = now }
  if flags.made then lot.made = true end
  if flags.gathered then lot.gathered = true end
  table.insert(list, 1, lot)
  while #list > C.LOT_MAX do table.remove(list) end
  return lot
end

-- q units leave (a sale, a craft that used them): the oldest lots first.
-- Returns the cost of what left and how many units had a lot.
function C.LotConsume(lots, itemID, q)
  local list = type(lots) == "table" and lots[itemID] or nil
  if type(list) ~= "table" or type(q) ~= "number" or q <= 0 then return 0, 0 end
  local cost, taken = 0, 0
  for i = #list, 1, -1 do
    if taken >= q then break end
    local lot = list[i]
    local take = math.min(lot.q, q - taken)
    local unit = lot.q > 0 and lot.c / lot.q or 0
    cost = cost + unit * take
    lot.q, lot.c = lot.q - take, math.floor(lot.c - unit * take + 0.5)
    taken = taken + take
    if lot.q <= 0 then table.remove(list, i) end
  end
  if #list == 0 then lots[itemID] = nil end
  return math.floor(cost + 0.5), taken
end

-- The average unit cost of what he holds of an item, and the units; nil
-- without lots.
function C.LotBasis(lots, itemID)
  local list = type(lots) == "table" and lots[itemID] or nil
  if type(list) ~= "table" or #list == 0 then return nil, 0 end
  local q, c = 0, 0
  for _, lot in ipairs(list) do
    q, c = q + (lot.q or 0), c + (lot.c or 0)
  end
  if q <= 0 then return nil, 0 end
  return math.floor(c / q + 0.5), q
end

-- Break-even per unit: what a post must fetch after the cut.
function C.BreakEven(unitCost, cut)
  if type(unitCost) ~= "number" or unitCost <= 0 then return nil end
  return math.ceil(unitCost / (cut or 0.95))
end

---------------------------------------------------------------------------
-- Farm sessions: state = { zone, skill, start, last, active, items, money }
---------------------------------------------------------------------------

-- A gain (loot, a node, a catch) at `now` in `zone` with `skill`
-- ("Mining" | "Fishing" | "Herbalism" | "Skinning" | "Loot"). Opens a session
-- when none runs (or the last gain is older than the idle limit: the old
-- one is returned finished), else continues it. items = { [id] = qty }.
-- Returns the finished session, if one just ended.
function C.FarmGain(state, now, zone, skill, items, money)
  local finished
  if state.start and (now - (state.last or now)) > C.FARM_IDLE then
    finished = C.FarmEnd(state, now)
  elseif state.start and zone ~= nil and state.zone ~= nil and zone ~= state.zone then
    finished = C.FarmEnd(state, now)
  end
  if not state.start then
    state.start, state.last, state.active, state.zone = now, now, 0, zone
    state.items, state.money, state.skills = {}, 0, {}
  end
  state.active = state.active + math.min(C.FARM_IDLE, now - state.last)
  state.last = now
  if skill and skill ~= "Loot" then
    state.skills[skill] = (state.skills[skill] or 0) + 1
  end
  for id, qty in pairs(items or {}) do
    state.items[id] = (state.items[id] or 0) + (qty or 1)
  end
  state.money = (state.money or 0) + (money or 0)
  return finished
end

-- A tick (or a city, an instance): the session ends when idle past the
-- limit or when told to. Returns the finished session or nil.
function C.FarmTick(state, now, force)
  if not state.start then return nil end
  if force or (now - (state.last or now)) > C.FARM_IDLE then
    return C.FarmEnd(state, now)
  end
  return nil
end

-- Closes the running session: { zone, skill, seconds, items, money, t }, or
-- nil when it was too short. The state is cleared either way.
function C.FarmEnd(state, now)
  if not state.start then return nil end
  local session
  if (state.active or 0) >= C.FARM_MIN then
    local best, bestN = "Loot", 0
    for skill, n in pairs(state.skills or {}) do
      if n > bestN then best, bestN = skill, n end
    end
    session = { zone = state.zone, skill = best, seconds = math.floor(state.active), items = state.items,
      money = state.money or 0, t = state.start }
  end
  for k in pairs(state) do state[k] = nil end
  return session
end

-- Keeps the last FARM_MAX sessions.
function C.FarmPush(list, session)
  if type(list) ~= "table" or type(session) ~= "table" then return list end
  table.insert(list, session)
  while #list > C.FARM_MAX do table.remove(list, 1) end
  return list
end

---------------------------------------------------------------------------
-- Trade-chat demand: demand[itemID] = { asks, offers, lastPrice, seller, t }
---------------------------------------------------------------------------

-- "12g", "12g50s", "1.5g", "50s", "75c", "12g 50s each" -> copper; nil without.
function C.ParsePrice(text)
  if type(text) ~= "string" then return nil end
  local lower = text:lower()
  local g, s, c = lower:match("(%d+%.?%d*)%s*g%s*(%d+)%s*s%s*(%d+)%s*c"), nil, nil
  if g then
    local gg, ss, cc = lower:match("(%d+%.?%d*)%s*g%s*(%d+)%s*s%s*(%d+)%s*c")
    return math.floor(tonumber(gg) * 10000 + tonumber(ss) * 100 + tonumber(cc))
  end
  local gg, ss = lower:match("(%d+%.?%d*)%s*g%s*(%d+)%s*s")
  if gg then return math.floor(tonumber(gg) * 10000 + tonumber(ss) * 100) end
  local gOnly = lower:match("(%d+%.?%d*)%s*g%f[%A]") or lower:match("(%d+%.?%d*)%s*gold")
  if gOnly then return math.floor(tonumber(gOnly) * 10000) end
  local ss2, cc2 = lower:match("(%d+)%s*s%s*(%d+)%s*c")
  if ss2 then return tonumber(ss2) * 100 + tonumber(cc2) end
  local sOnly = lower:match("(%d+%.?%d*)%s*s%f[%A]") or lower:match("(%d+%.?%d*)%s*silver")
  if sOnly then return math.floor(tonumber(sOnly) * 100) end
  local cOnly = lower:match("(%d+)%s*c%f[%A]") or lower:match("(%d+)%s*copper")
  if cOnly then return tonumber(cOnly) end
  return nil
end

-- A chat line: kind ("ask" for WTB / buying, "offer" for WTS / selling),
-- the item ids linked in it, the price if stated. nil when it is neither.
function C.ParseTrade(text)
  if type(text) ~= "string" then return nil end
  local lower = text:lower()
  local kind
  if lower:match("%f[%a]wtb%f[%A]") or lower:match("%f[%a]buying%f[%A]") or lower:match("%f[%a]lf%f[%A].*%f[%a]seller") then kind = "ask"
  elseif lower:match("%f[%a]wts%f[%A]") or lower:match("%f[%a]selling%f[%A]") then kind = "offer" end
  if not kind then return nil end
  local ids, seen = {}, {}
  for id in text:gmatch("|Hitem:(%d+)") do
    local n = tonumber(id)
    if n and not seen[n] then seen[n] = true; table.insert(ids, n) end
  end
  if #ids == 0 then return nil end
  local plain = text:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|H.-|h", ""):gsub("|h", ""):gsub("|r", ""):gsub("%[.-%]", "")
  return { kind = kind, ids = ids, price = C.ParsePrice(plain) }
end

-- Records a parsed line. Returns how many items were touched.
function C.DemandAdd(demand, parsed, sender, now)
  if type(demand) ~= "table" or type(parsed) ~= "table" then return 0 end
  for _, id in ipairs(parsed.ids) do
    local d = type(demand[id]) == "table" and demand[id] or { asks = 0, offers = 0 }
    if parsed.kind == "ask" then d.asks = (d.asks or 0) + 1 else d.offers = (d.offers or 0) + 1 end
    if parsed.price then d.lastPrice = parsed.price end
    if parsed.kind == "offer" and sender then d.seller = sender end
    d.t = now
    demand[id] = d
  end
  return #parsed.ids
end

function C.DemandPrune(demand, now)
  if type(demand) ~= "table" then return demand end
  for id, d in pairs(demand) do
    if type(d) ~= "table" or (now - (d.t or 0)) > C.DEMAND_KEEP then demand[id] = nil end
  end
  return demand
end

return C
