-- lua5.1 tests\test_nextflow.lua [addon folder]: the Next press (Next.lua)
-- against the stand-in house (tests/fixtures/house.lua): presses counted to
-- the outcome at the house (posts, then the buy's check, Start, Pay), at the
-- mailbox, at a merchant, away; at most one protected call a press.
local folder = arg[1] or "."
local W = dofile(folder .. "/tests/fixtures/house.lua")(folder)
local G, L = W.G, W.L
local Next, Sell, Buy = G.Next, G.Sell, G.Buy
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end
local DOT = "  \194\183  "

-- A press of Next: the calls it made, the pick it acted on.
local presses, callsMade = 0, 0
-- (batch: the merchant's press sells up to 12 stacks, by design)
local function A(batch)
  presses = presses + 1
  local pick
  local made = W.Press(function() pick = Next.Press() end)
  callsMade = callsMade + #made
  if #made > 1 and not batch then fails = fails + 1; print("FAIL press " .. presses .. " made " .. #made .. " protected calls") end
  return pick, made
end

-- At the house: two posts and a buy call, every tier fresh ----------------------------------
W.names = { [2840] = "Copper Bar", [2841] = "Tin Bar", [3860] = "Mithril Bar" }
W.Bag(2840, 20); W.Bag(2841, 10)
W.commodity[2840], W.commodity[2841], W.commodity[3860] = true, true, true
W.usual[2840], W.sellPrice[2840], W.deposits[2840] = 100, 10, 40
W.usual[2841], W.sellPrice[2841], W.deposits[2841] = 200, 20, 60
W.houseDeposit = 0
W.Tier(2840, "commodity", { { unit = 120, qty = 30 } })
W.Tier(2841, "commodity", { { unit = 220, qty = 30 } })
W.calls = { { call = "buy:3860", act = "buy", key = "buy", id = 3860, price = 900, qty = 12, sellAt = 2000, name = "Mithril Bar" } }
W.Tier(3860, "commodity", { { unit = 800, qty = 5 }, { unit = 900, qty = 10 }, { unit = 1200, qty = 50 } })

local pick = Next.Pick()
eq(pick.kind, "post", "at the house: the post first")
eq(pick.label, "Next: Post Copper Bar \195\151" .. "20 \194\183 1s 20c", "the bigger gain first (2240 over 2030), priced")
eq(pick.ready, true, "ready")

local made
pick, made = A()                                      -- 1: post Copper Bar
eq(pick.kind, "post", "press 1: the post"); eq(made[1][1], "PostCommodity", "PostCommodity"); eq(made[1][2], 2840, "Copper Bar"); eq(made[1][5], 120, "at 1s 20c")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 601); W.Tick(0.6)
eq(Next.Pick().label, "Next: Post Tin Bar \195\151" .. "10 \194\183 2s 20c", "then the next post")
pick, made = A()                                      -- 2: post Tin Bar
eq(made[1][2], 2841, "Tin Bar posted")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 602); W.Tick(0.6)
eq(Sell.state.posted, 2, "two posts acknowledged")
eq(Next.Pick().label, "Next: Buy 12 Mithril Bar \226\137\164 9s", "then the buy call")
pick, made = A()                                      -- 3: check (a fresh tier: no call)
eq(pick.kind, "buy", "press 3: the check"); eq(#made, 0, "no protected call on a check")
eq(Buy.state.armed and Buy.state.armed.stage, "ready", "armed and ready")
pick = Next.Pick()
eq(pick.label:sub(1, 13), "Next: Buy 12 ", "its second press is due"); eq(pick.ready, true, "ready")
pick, made = A()                                      -- 4: Start
eq(made[1][1], "Start", "Start"); eq(made[1][3], 12, "12 units")
eq(Next.Pick().label, "Next: Quoting\226\128\166", "waiting for the quote"); eq(Next.Pick().ready, false, "a press now waits")
pick, made = A()
eq(#made, 0, "nothing while quoting")
local cost = 5 * 800 + 7 * 900
W.Fire("COMMODITY_PRICE_UPDATED", math.floor(cost / 12), cost)
eq(Next.Pick().label, "Next: Pay 12" .. DOT .. L.RoundMoney(cost), "Next: Pay 12 · the quote")
pick, made = A()                                      -- 5: Pay
eq(made[1][1], "Confirm", "Confirm"); eq(made[1][3], 12, "12")
W.gold = W.gold - cost
Buy.Purchased(3860, 12) -- (Core relays COMMODITY_PURCHASED here)
W.Tick(1.1)
eq(Buy.state.receipt and Buy.state.receipt.ok, true, "the buy's receipt checks out")
eq(Buy.state.armed, nil, "released")
local fills = G.db.fills
eq(#fills, 3, "three fills: two posts, one buy"); eq(fills[3].kind, "buy", "the buy"); eq(fills[3].slip, 0, "no slip"); eq(fills[3].call, "buy:3860", "its call")
eq(presses, 6, "six presses (one waited on the quote)"); eq(callsMade, 4, "four protected calls")
-- the buy call is still open in this stand-in (no CompleteBuy): the house's work is done
W.calls = {}
eq(Next.Pick().label, "Nothing now", "Nothing now"); eq(Next.Pick().ready, false, "not ready")
eq(#A(), 0, "a press on Nothing does nothing")

-- a buy pressed once goes on before a post -----------------------------------------------------
W.calls = { { call = "buy:3860", act = "buy", key = "buy", id = 3860, price = 900, qty = 3, sellAt = 2000 } }
W.Tier(3860, "commodity", { { unit = 800, qty = 5 } })
W.bags = {}
W.Bag(2845, 20); W.commodity[2845] = true
W.usual[2845], W.sellPrice[2845], W.deposits[2845] = 100, 10, 40
W.Tier(2845, "commodity", { { unit = 120, qty = 30 } })
eq(Next.Pick().kind, "post", "the post first")
Buy.Press(Buy.Targets(false).calls[1])
eq(Next.Pick().kind, "buy", "a buy pressed once goes first"); eq(Next.Pick().label:sub(1, 12), "Next: Buy 3 ", "its second press")
Buy.Release()
eq(Next.Pick().kind, "post", "let go: the post again")
W.calls = {}

-- combat: nothing ----------------------------------------------------------------------------------
W.fighting = true
pick = Next.Pick()
eq(pick.kind, "combat", "In combat"); eq(pick.ready, false, "not ready")
eq(#A(), 0, "no press in combat")
W.fighting = false

-- the mailbox: Collect, one mail a press --------------------------------------------------------------
W.ahOpen = false
W.bags = {}
W.mailOpen = true
W.Fire("MAIL_SHOW")
W.inbox = { { money = 500, items = 0 }, { money = 300, items = 0 } }
pick = Next.Pick()
eq(pick.kind, "collect", "at the mailbox"); eq(pick.label, "Next: Collect 2" .. DOT .. "8s", "Next: Collect 2 · 8s")
pick, made = A()
eq(made[1][1], "TakeInboxMoney", "one mail"); eq(made[1][2], 2, "the bottom one")
pick, made = A()
eq(made[1][2], 1, "then the other")
eq(Next.Pick().kind, "none", "the inbox empty: nothing here")
W.inbox = {}
W.mailOpen = false
W.Fire("MAIL_CLOSED")

-- a merchant: Sell -------------------------------------------------------------------------------------
W.merchantOpen = true
W.Fire("MERCHANT_SHOW")
W.Bag(3001, 5); W.Bag(3002, 5)
for _, id in ipairs({ 3001, 3002 }) do W.words[id], W.sellPrice[id], W.usual[id] = "Vendor", 10, 1 end
pick = Next.Pick()
eq(pick.kind, "vendor", "at the merchant"); eq(pick.label, "Next: Sell 2" .. DOT .. "1s", "Next: Sell 2 · 1s")
presses, callsMade = 0, 0
local before = #W.log
A(true)
eq(#W.log - before, 2, "the two stacks in one press (the merchant's batch)")
eq(Next.Pick().kind, "none", "sold: nothing here")
W.merchantOpen = false
W.Fire("MERCHANT_CLOSED")

-- away: the nearest errand, its press pins it --------------------------------------------------------
W.calls = { { call = "sell:2840", act = "post", key = "sell", id = 2840, price = 120, qty = 20 } }
W.houseWhere = { map = 1454, x = 54, y = 66 }
W.here = { map = 1454, x = 40, y = 40 }
pick = Next.Pick()
eq(pick.kind, "go", "away: an errand"); eq(pick.label, "Next: AH \194\183 1 call", "Next: AH · 1 call"); eq(pick.ready, true, "its press pins")
pick, made = A()
eq(#made, 0, "no protected call away"); eq(#W.waypoints, 1, "pinned"); eq(W.waypoints[1].point, W.houseWhere, "the house")
W.houseWhere = nil
eq(Next.Pick().ready, false, "the house's place unknown: nothing to pin")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
