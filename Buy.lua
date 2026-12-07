-- The Buy page's game side: what is worth buying now (the analyser's buy
-- calls, the live deals, the vendor flips) and the press that buys it.
-- Press once: a live check of the row's item (its live tier; a fresh one asks
-- nothing), and the button says "Buy 12 · ≤9s · +1g 40s". Press again within
-- 15 s: one protected call. An item auction is one PlaceBid a press; a
-- commodity is StartCommoditiesPurchase on one press and, once the house has
-- quoted no more than the plan, ConfirmCommoditiesPurchase on the next (the
-- quote needs the server, so the two never share a press). Never on a timer,
-- never above the max, never more than the qty, never more than a quarter of
-- his gold unless the call says `spend`. A receipt then checks the gold and
-- the bags (or the mail) against what the press expected. Pure rules:
-- Logic.lua (L.BuyPlan, L.BuyLabel, L.BuyQuoteOK, L.BuyReceipt).
local G = TenMinuteGoblin
local L, P = G.Logic, G.Prices
local Buy = {}
G.Buy = Buy

local Safe, Plain = G.Safe, G.Plain
local function Fighting() return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false end
local DOT = "  \194\183  "

-- armed: the row pressed once { key, target, at, stage, cap, spent, got, bid,
-- plan, quote, before, expect }. stage: check (asking the house) | ready |
-- gone | quote (Start sent) | pay (quoted) | buying (waiting for the house).
local state = { armed = nil, receipt = nil, note = nil }
Buy.state = state

local function Refresh()
  if G.UI and G.UI.Refresh then G.UI.Refresh() end
end

---------------------------------------------------------------------------
-- What to buy: calls, deals, vendor flips (one target shape for the press)
---------------------------------------------------------------------------

local function Budget()
  local raw = P.env.data()
  return type(raw) == "table" and tonumber(raw.budget) or nil
end

-- The live tier's word on an item: others' lowest, sold out.
local function Live(itemID)
  local tier = G.FreshTier(itemID)
  if not tier then return nil, false end
  local low = L.TierLows(tier.list)
  return low, low == nil and tier.full == true
end

-- What a unit sells for: the call's sell price, the forecast, the analyser's
-- level, Auctionator's usual.
local function Value(itemID, call)
  local fc = L.Forecast(P.DataItem(itemID))
  return tonumber(call and call.sellAt) or (fc and fc.target) or P.Level(itemID) or P.Usual(tostring(itemID))
end

-- his own newest merchant capture (Core); nil in the test harness
local function Merchant(id) return G.MerchantCost and G.MerchantCost(id) or nil end

local function CallTarget(call, item)
  local rules = G.Rules()
  local max = tonumber(call.price)
  -- a live flip may pay up to its own rule: under the target x buyBelow
  if call.live and tonumber(call.sellAt) then max = math.max(max or 0, math.floor(call.sellAt * (rules.buyBelow or 0.8))) end
  -- never pay the AH what a merchant asks less for
  local vc = L.VendorCost(item, Merchant(call.id))
  if max and vc and max >= vc then max = vc - 1 end
  local trust, why = L.TrustWord(item)
  local where = call.where
  return { key = "call:" .. tostring(call.call), kind = "call", id = call.id, call = call,
    name = G.ItemName(call.id) or call.name, max = max, qty = tonumber(call.qty), value = Value(call.id, call),
    spend = tonumber(call.spend), trust = trust, trustWhy = why, gain = call.gain,
    ah = max ~= nil and (where == nil or where == "AH") and not call.suffix }
end

local function DealTarget(deal, item, budget)
  local trust, why = L.TrustWord(item)
  local max = L.DealMax(deal.usual, G.Rules(), budget)
  local vc = L.VendorCost(item, Merchant(deal.id))
  if max and vc and max >= vc then max = vc - 1 end   -- the press never pays over a merchant's price
  return { key = "deal:" .. tostring(deal.key or deal.id), kind = "deal", id = deal.id, deal = deal,
    name = deal.name or G.ItemName(deal.id), max = max, qty = deal.units,
    value = deal.usual, trust = trust, trustWhy = why, gain = deal.lot or deal.gain,
    ah = max ~= nil and deal.suffix == nil }
end

local function FlipTarget(flip, item)
  local trust, why = L.TrustWord(item, true)
  local max = (flip.vendor or 0) - (G.Rules().flipMinGain or 100)
  return { key = "flip:" .. tostring(flip.key or flip.id), kind = "flip", id = flip.id, flip = flip,
    name = flip.name or G.ItemName(flip.id), max = max > 0 and max or nil, qty = nil, value = flip.vendor, vendor = true,
    trust = trust, trustWhy = why, gain = flip.gain, ah = flip.suffix == nil and max > 0 }
end

-- A call's target (Today's rows press the same way as Buy's).
function Buy.TargetFor(call)
  if type(call) ~= "table" or not call.id then return nil end
  return CallTarget(call, P.DataItem(call.id))
end

-- A flip between the houses (G.HouseFlips): buy here, sell at the other
-- house. Its value is the other house's net after its cut and deposit.
local HOUSE_NAMES = { blackwater = "Blackwater", faction = "home" }
local function HouseTarget(h)
  local f = h.flip
  return { key = "house:" .. tostring(h.id), kind = "house", id = h.id, house = h,
    name = h.name or G.ItemName(h.id), max = f.max, qty = f.qty, value = f.net, cut = 1,
    gain = f.gain, ah = true, there = HOUSE_NAMES[h.there] or h.there }
end

local function ResetTarget(r)
  return { key = "reset:" .. tostring(r.id), kind = "reset", id = r.id, reset = r,
    name = r.name or G.ItemName(r.id), max = r.max, qty = r.units, value = r.wall,
    trust = "Sure", trustWhy = "Thin wall reset", gain = r.gain, ah = true }
end

local function DETarget(de, item)
  local trust, why = L.TrustWord(item, true)
  local max = math.floor((de.de or 0) / (1 + (G.Rules().deMinMargin or 0.25)))
  return { key = "de:" .. tostring(de.key or de.id), kind = "de", id = de.id, de = de,
    name = de.name or G.ItemName(de.id), max = max > 0 and max or nil, qty = 1, value = de.de, cut = 1,
    trust = trust, trustWhy = why or "Disenchant", gain = de.gain, ah = max > 0 }
end

-- { calls, deals, flips, resets, de, houses, hidden (counted for Show all), budget }
function Buy.Targets(showAll)
  local out = { calls = {}, deals = {}, flips = {}, resets = {}, de = {}, houses = {}, hidden = 0, budget = Budget() }
  if not G.db then return out end
  local armedKey = state.armed and state.armed.key
  local taken = {}
  for _, call in ipairs((G.Calls())) do
    if (call.act == "buy" or call.key == "buy") and call.id then
      local key = "call:" .. tostring(call.call)
      if call.done == nil or key == armedKey then
        taken[call.id] = true
        local item = P.DataItem(call.id)
        if showAll or L.TrustOK(item) then table.insert(out.calls, CallTarget(call, item))
        else out.hidden = out.hidden + 1 end
      end
    end
  end
  local results = G.scan.results
  -- the live dips: each against its live tier first (a sold-out one drops at once)
  local live = {}
  for _, deal in ipairs(results and results.deals or {}) do
    local low, soldOut = Live(deal.id)
    local kept = L.DealLive(deal, low, soldOut, G.Rules())
    if kept then live[#live + 1] = kept elseif "deal:" .. tostring(deal.key or deal.id) == armedKey then live[#live + 1] = deal end
  end
  local deals, hidden = L.DealFilter(live, {
    budget = out.budget, showUnproven = showAll or G.db.settings.showUnproven, showAll = showAll, taken = taken,
    item = function(id) return (P.DataItem(id)) end, nobuy = G.NoBuy, vcost = Merchant,
  }, G.Rules())
  out.hidden = out.hidden + hidden
  for _, deal in ipairs(deals) do
    taken[deal.id] = true
    table.insert(out.deals, DealTarget(deal, P.DataItem(deal.id), out.budget))
  end
  for _, flip in ipairs(results and results.flips or {}) do
    if not taken[flip.id] then
      local low, soldOut = Live(flip.id)
      local kept = L.FlipLive(flip, low, soldOut, G.Rules())
      local item = P.DataItem(flip.id)
      if kept and (showAll or L.TrustOK(item)) and not G.NoBuy(flip.id) then
        table.insert(out.flips, FlipTarget(kept, item))
      elseif kept then
        out.hidden = out.hidden + 1
      end
    end
  end
  for _, r in ipairs(G.ResetPlays and G.ResetPlays() or {}) do
    if not taken[r.id] then table.insert(out.resets, ResetTarget(r)) end
  end
  for _, de in ipairs(results and results.deFlips or {}) do
    if not taken[de.id] then
      local low, soldOut = Live(de.id)
      local cur = not soldOut and (low or de.now) or nil
      if cur and de.de > cur then
        local kept = L.DEFlip(cur, de.de, G.Rules())
        local item = P.DataItem(de.id)
        if kept and (showAll or L.TrustOK(item)) and not G.NoBuy(de.id) then
          kept.id, kept.key, kept.name = de.id, de.key, de.name
          table.insert(out.de, DETarget(kept, item))
        end
      end
    end
  end
  for _, h in ipairs(G.HouseFlips and G.HouseFlips() or {}) do
    if not taken[h.id] then table.insert(out.houses, HouseTarget(h)) end
  end
  return out
end

-- The first target the bar presses when no row is armed: a buy call, a deal,
-- a reset, a flip, a DE flip, buyable at the house.
local function First(t)
  for _, list in ipairs({ t.calls, t.deals, t.resets or {}, t.flips, t.de or {}, t.houses or {} }) do
    for _, target in ipairs(list) do if target.ah then return target end end
  end
  return nil
end
Buy.First = First

-- Today's line: "Buy 3 · +2g" (open calls, deals, flips, resets, DE and their gain).
-- noCalls: Today lists the calls as rows of their own, the line the rest.
function Buy.Summary(noCalls)
  local t = Buy.Targets(false)
  local n, gain = 0, 0
  for _, list in ipairs({ noCalls and {} or t.calls, t.deals, t.resets or {}, t.flips, t.de or {}, t.houses }) do
    for _, target in ipairs(list) do
      -- (a quiet call, of a kind he ignores, is on this page but not on Today's line)
      if not (target.call and (target.call.done ~= nil or target.call.quiet)) then n, gain = n + 1, gain + (tonumber(target.gain) or 0) end
    end
  end
  return n, gain
end

---------------------------------------------------------------------------
-- The press
---------------------------------------------------------------------------

local function ThrottleReady()
  if C_AuctionHouse.IsThrottledMessageSystemReady then return Safe(C_AuctionHouse.IsThrottledMessageSystemReady) ~= false end
  return true
end

local function ItemCount(itemID)
  local fn = C_Item and C_Item.GetItemCount or GetItemCount
  return tonumber(Plain(Safe(fn, itemID))) or 0
end

local function Plan(a)
  local t = a.target
  local tier = G.tiers[t.id]
  local plan = L.BuyPlan(tier and tier.list, { max = t.max, qty = t.qty and math.max(0, t.qty - a.got) or nil,
    cap = math.max(0, a.cap - a.spent), value = t.value, vendor = t.vendor, cut = t.cut, whole = tier and tier.kind == "item", skip = a.bid })
  plan.whole = tier and tier.kind == "item"
  return plan
end

local function Ready(a)
  a.plan = Plan(a)
  a.stage = (a.plan.units or 0) > 0 and "ready" or "gone"
  a.at = GetTime()
  -- our own queries wait while the row waits for its second press
  G.TierHold(L.BUY_WINDOW)
end

-- Let go of the armed row (a quote waiting is cancelled: the house holds it otherwise).
function Buy.Release()
  local a = state.armed
  if a and (a.stage == "quote" or a.stage == "pay") and C_AuctionHouse and C_AuctionHouse.CancelCommoditiesPurchase then
    Safe(C_AuctionHouse.CancelCommoditiesPurchase)
  end
  state.armed = nil
  G.TierHold(0)
end

-- First press: the live check (the tier, asked only when not fresh).
local function Arm(target)
  Buy.Release()
  local gold = tonumber(Plain(GetMoney())) or 0
  local a = { key = target.key, target = target, at = GetTime(), stage = "check", gold = gold, spent = 0, got = 0, bid = {} }
  a.cap = L.BuyCap(gold, target.spend)
  state.armed, state.receipt, state.note = a, nil, nil
  if G.FreshTier(target.id) then
    Ready(a)
  else
    a.asked = time()
    G.TierAsk(target.id)
  end
end

-- The receipt: the gold and the bags (or the units the house reported for
-- the mail) against what the press expected.
local function Receipt(a)
  if not (a and a.before and a.expect) or a.receipted then return end
  a.receipted = true
  local spent = (a.before.gold or 0) - (tonumber(Plain(GetMoney())) or 0)
  local units = math.max(ItemCount(a.target.id) - (a.before.count or 0), a.heard or 0)
  local text, ok = L.BuyReceipt(a.expect, { units = units, spent = spent })
  state.receipt = { text = (a.target.name or "?") .. DOT .. text, ok = ok, at = GetTime() }
  G.Print((a.target.name or "?") .. ": " .. text)
  -- the fill, for the analyser: what the press planned against what the house did
  if G.RecordFill then
    G.RecordFill({ kind = "buy", id = a.target.id, units = units, planUnits = a.expect.units, planned = a.expect.cost, paid = spent,
      ok = ok, key = a.target.kind, call = a.target.call and a.target.call.call or nil })
  end
  if not ok and units <= 0 then a.got = math.max(0, a.got - (a.expect.units or 0)); a.spent = math.max(0, a.spent - (a.expect.cost or 0)) end
  -- more to buy on this row (item auctions): ready for the next press
  if state.armed == a then
    if a.plan and a.plan.whole and (a.target.qty == nil or a.got < a.target.qty) then Ready(a) else Buy.Release() end
  end
  Refresh()
end

local function Bought(a, units, cost)
  a.before = { gold = tonumber(Plain(GetMoney())) or 0, count = ItemCount(a.target.id) }
  a.expect, a.heard, a.receipted = { units = units, cost = cost }, 0, false
  a.spent, a.got = a.spent + cost, a.got + units
  a.stage, a.at = "buying", GetTime()
  -- the receipt waits for the house; 5 s at most
  C_Timer.After(5, function() Receipt(a) end)
end

-- Second press: buy. An item auction: one PlaceBid. A commodity: Start (the
-- house quotes; the next press pays).
local function Go(a)
  local t = a.target
  local plan = Plan(a)
  a.plan = plan
  if (plan.units or 0) <= 0 then a.stage = "gone" return end
  if not ThrottleReady() then state.note = "Wait" return end
  G.TierHold(L.BUY_WINDOW + 5)
  if plan.whole then
    local auction = plan.auctions[1]
    if not (auction and auction.auction and type(C_AuctionHouse.PlaceBid) == "function") then a.stage = "gone" return end
    -- the guards again, on this one auction
    if auction.unit > t.max or auction.buyout > a.cap - a.spent or (t.qty and a.got + auction.qty > t.qty) then a.stage = "gone" return end
    G.NoteBid(auction.auction, t.id, auction.qty)
    a.bid[auction.auction] = true
    C_AuctionHouse.PlaceBid(auction.auction, auction.buyout)
    local tier = G.tiers[t.id]
    if tier then L.TierTake(tier.list, 0, { [auction.auction] = true }) end
    Bought(a, auction.qty, auction.buyout)
  else
    if type(C_AuctionHouse.StartCommoditiesPurchase) ~= "function" then return end
    a.stage, a.at, a.quote = "quote", GetTime(), nil
    C_AuctionHouse.StartCommoditiesPurchase(t.id, plan.units)
  end
end

-- Third press for a commodity: pay what the house quoted (checked on arrival).
local function Pay(a)
  local t = a.target
  if not (a.quote and a.plan and type(C_AuctionHouse.ConfirmCommoditiesPurchase) == "function") then return end
  if not L.BuyQuoteOK(a.plan, a.quote.total, math.max(0, a.cap - a.spent)) then Buy.Release() return end
  C_AuctionHouse.ConfirmCommoditiesPurchase(t.id, a.plan.units)
  local tier = G.tiers[t.id]
  if tier then L.TierTake(tier.list, a.plan.units) end
  Bought(a, a.plan.units, a.quote.total)
end

-- Every press: a row's (the target) or the bar's (nil: the armed row, else
-- the first). Guarded: combat, the house shut, a target off the house.
function Buy.Press(target)
  state.note = nil
  local a = state.armed
  target = target or (a and a.target) or First(Buy.Targets(false))
  if not target then return end
  if Fighting() then state.note = "In combat" return end
  if not (G.AHOpen() and C_AuctionHouse and target.ah) then
    -- off the house, or not an AH buy: what the row always did (search, where to go)
    if target.call then
      if G.DoCall(target.call) == "ah" then G.Print("Open the auction house") end
    else
      G.Search(target.name)
    end
    return
  end
  if a and a.key == target.key and (GetTime() - a.at) <= L.BUY_WINDOW then
    if a.stage == "ready" then return Go(a) end
    if a.stage == "pay" then return Pay(a) end
    if a.stage == "check" or a.stage == "quote" or a.stage == "buying" then return end
  end
  Arm(target)
end

-- The bar's words and whether it can be pressed now.
function Buy.Label(targets)
  if Fighting() then return "In combat", false end
  if not G.AHOpen() then return "Open the AH", false end
  if state.note == "Wait" then return "Wait", true end
  local a = state.armed
  if a then
    if a.stage == "check" then return "Checking\226\128\166", false end
    if a.stage == "quote" then return "Quoting\226\128\166", false end
    if a.stage == "buying" then return "Buying\226\128\166", false end
    if a.stage == "pay" and a.quote then return "Pay " .. a.plan.units .. DOT .. L.RoundMoney(a.quote.total), true end
    if a.plan then return L.BuyLabel(a.plan), true end
  end
  local first = First(targets or Buy.Targets(false))
  if not first then return "Nothing to buy", false end
  return "Check" .. DOT .. (first.name or "?"), true
end

-- The armed row's key (the page marks it).
function Buy.ArmedKey() return state.armed and state.armed.key or nil end

---------------------------------------------------------------------------
-- The house's answers
---------------------------------------------------------------------------

-- Core: a purchase completed (COMMODITY_PURCHASED, AUCTION_HOUSE_PURCHASE_COMPLETED).
function Buy.Purchased(itemID, qty)
  local a = state.armed
  if not (a and a.stage == "buying" and (itemID == nil or itemID == a.target.id)) then return end
  a.heard = (a.heard or 0) + ((tonumber(qty) or 1))
  -- the purse moves a moment later
  C_Timer.After(1, function() Receipt(a) end)
end

-- Twice a second while a row is armed: the check's answer, the 15 s window.
local ticker = CreateFrame("Frame")
local since = 0
ticker:SetScript("OnUpdate", function(_, elapsed)
  since = since + elapsed
  if since < 0.5 then return end
  since = 0
  local a = state.armed
  if not a then return end
  local age = GetTime() - a.at
  if a.stage == "check" then
    local tier = G.FreshTier(a.target.id)
    if tier and tier.at >= (a.asked or 0) then Ready(a); Refresh()
    elseif age > 10 then Buy.Release(); state.note = "No answer"; Refresh() end
  elseif a.stage == "quote" then
    if age > 10 then Buy.Release(); state.note = "No quote"; Refresh() end
  elseif a.stage == "ready" or a.stage == "gone" or a.stage == "pay" then
    if age > L.BUY_WINDOW then Buy.Release(); Refresh() end
  end
end)

local events = CreateFrame("Frame")
local handlers = {}
-- the house's quote for the Start: good only at or under the plan (each unit at or under the max)
function handlers.COMMODITY_PRICE_UPDATED(unitPrice, totalPrice)
  local a = state.armed
  if not (a and a.stage == "quote") then return end
  local unit, total = tonumber(Plain(unitPrice)), tonumber(Plain(totalPrice))
  if L.BuyQuoteOK(a.plan, total, math.max(0, a.cap - a.spent)) then
    a.quote, a.stage, a.at = { unit = unit, total = total }, "pay", GetTime()
  else
    Safe(C_AuctionHouse.CancelCommoditiesPurchase)
    a.plan = { units = 0, cost = 0, lowest = unit, why = "gone" }
    a.stage, a.at = "gone", GetTime()
  end
  Refresh()
end
function handlers.COMMODITY_PRICE_UNAVAILABLE()
  local a = state.armed
  if a and a.stage == "quote" then
    Safe(C_AuctionHouse.CancelCommoditiesPurchase)
    a.plan = { units = 0, cost = 0, why = "gone" }
    a.stage, a.at = "gone", GetTime()
    Refresh()
  end
end
function handlers.COMMODITY_PURCHASE_FAILED()
  local a = state.armed
  if a and a.stage == "buying" then Receipt(a) end
end
function handlers.AUCTION_HOUSE_SHOW_ERROR()
  local a = state.armed
  if a and a.stage == "buying" then C_Timer.After(0.5, function() Receipt(a) end) end
end
function handlers.AUCTION_HOUSE_CLOSED() Buy.Release(); state.note = nil end
function handlers.PLAYER_REGEN_DISABLED() if state.armed then Buy.Release(); Refresh() end end
events:SetScript("OnEvent", function(_, event, ...)
  local handler = handlers[event]
  if handler then Safe(handler, ...) end
end)
for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end
