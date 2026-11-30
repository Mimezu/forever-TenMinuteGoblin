-- lua5.1 tests\test_sellflow.lua [addon folder]: Sell.lua's presses against
-- the stand-in house (tests/fixtures/house.lua). One protected call a press
-- at most; a post counts only when the house acknowledges it (the receipt,
-- the fill row); a refused post rejoins the queue; the merchant and the mail
-- presses; the Goblin button on UIParent.
local folder = arg[1] or "."
local W = dofile(folder .. "/tests/fixtures/house.lua")(folder)
local G, L = W.G, W.L
local Sell = G.Sell
local st = Sell.state
local fails = 0
local function eq(a, b, msg)
  if a ~= b then fails = fails + 1; print("FAIL " .. msg .. ": " .. tostring(a) .. " ~= " .. tostring(b)) end
end
local DOT = "  \194\183  "

-- Copper Bar ×20: a commodity, fresh tier, exact deposit --------------------------
W.Bag(2840, 20); W.commodity[2840] = true
W.usual[2840], W.sellPrice[2840], W.deposits[2840], W.houseDeposit = 100, 10, 40, 40
W.Tier(2840, "commodity", { { unit = 120, qty = 30 } })
local queue = Sell.Queue(Sell.Plan())
eq(#queue, 1, "one post in the queue"); eq(queue[1].price, 120, "matched to the lowest"); eq(queue[1].postQty, 20, "the whole lot")
local made = W.Press(Sell.PostPress)
eq(#made, 1, "one protected call"); eq(made[1][1], "PostCommodity", "a commodity post"); eq(made[1][4], 20, "20 units"); eq(made[1][5], 120, "at the plan's price")
eq(st.posted, 0, "not counted before the house's word"); eq(Sell.PostedCount(), 1, "but in flight for the bar")
eq(#Sell.Queue(Sell.Plan()), 0, "out of the queue meanwhile")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 501)
W.Tick(0.6)
eq(st.posted, 1, "acknowledged: counted"); eq(Sell.PostedCount(), 1, "one")
eq(st.receipt.ok, true, "the receipt checks out"); eq(st.receipt.text, "Item 2840" .. DOT .. "Posted 20" .. DOT .. "1s 20c", "its words")
eq(#G.db.fills, 1, "one fill row"); eq(G.db.fills[1].kind, "post", "a post"); eq(G.db.fills[1].slip, 0, "no slip"); eq(G.db.fills[1].units, 20, "20 units")
W.Tick(5)
eq(st.posted, 1, "the timeout finds nothing left to settle")
eq(W.Count(2840), 20, "(the stand-in leaves the bag; the queue hides it by justPosted)")

-- no word from the house: Not posted, back in the queue --------------------------------
W.bags = {}
W.Bag(2841, 10); W.commodity[2841] = true
W.usual[2841], W.sellPrice[2841], W.deposits[2841], W.houseDeposit = 200, 20, 60, 0
W.Tier(2841, "commodity", { { unit = 220, qty = 5 } })
made = W.Press(Sell.PostPress)
eq(#made, 1, "posted"); eq(Sell.PostedCount(), 2, "in flight")
W.Tick(L.POST_WAIT + 0.1)
eq(st.posted, 1, "not counted"); eq(Sell.PostedCount(), 1, "no longer in flight")
eq(st.receipt.ok, false, "the receipt says so"); eq(st.receipt.text, "Item 2841" .. DOT .. "Not posted", "Not posted")
eq(Sell.Queue(Sell.Plan())[1] and Sell.Queue(Sell.Plan())[1].id, 2841, "back in the queue")
eq(G.db.fills[2].units, 0, "the fill: nothing"); eq(G.db.fills[2].ok, false, "not ok"); eq(G.db.fills[2].paid, nil, "no deposit read")
eq(W.prints[#W.prints], "Item 2841: Not posted", "said in chat")

-- the house's error: Not posted at once ---------------------------------------------------
made = W.Press(Sell.PostPress)
eq(#made, 1, "posted again")
W.Fire("AUCTION_HOUSE_SHOW_ERROR")
eq(Sell.PostedCount(), 1, "settled"); eq(st.receipt.ok, false, "not posted")

-- the deposit slipped: the house took more than the plan --------------------------------------
W.houseDeposit = 75
made = W.Press(Sell.PostPress)
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 502)
W.Tick(0.6)
eq(st.posted, 2, "posted"); eq(st.receipt.ok, false, "but the deposit differs")
eq(st.receipt.text, "Item 2841" .. DOT .. "Posted 10" .. DOT .. "2s 20c" .. DOT .. "deposit 75c not 60c", "deposit 75c not 60c")
eq(G.db.fills[#G.db.fills].slip, 15, "15c slip recorded")

-- two posts in flight: both acknowledged, the deposit left unread -----------------------------
W.bags = {}
W.Bag(2842, 5); W.Bag(2843, 5); W.commodity[2842], W.commodity[2843] = true, true
for _, id in ipairs({ 2842, 2843 }) do
  W.usual[id], W.sellPrice[id], W.deposits[id] = 300, 30, 50
  W.Tier(id, "commodity", { { unit = 330, qty = 9 } })
end
W.houseDeposit = 50
W.Press(Sell.PostPress); W.Press(Sell.PostPress)
eq(#st.pending, 2, "two in flight"); eq(st.pending[1].overlap, true, "the first overlapped")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 503); W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 504)
W.Tick(0.6)
eq(st.posted, 4, "both counted"); eq(#st.pending, 0, "none left")
eq(G.db.fills[#G.db.fills - 1].ok, true, "the first ok"); eq(G.db.fills[#G.db.fills - 1].paid, nil, "its deposit not read off the purse")
eq(G.db.fills[#G.db.fills].paid, 50, "the last one, nothing after it: read"); eq(G.db.fills[#G.db.fills].slip, 0, "and right")

-- no fresh tier: the press asks the house, posts nothing ---------------------------------------
W.bags = {}
W.Bag(2844, 3); W.commodity[2844] = true
W.usual[2844], W.sellPrice[2844] = 100, 10
made = W.Press(Sell.PostPress)
eq(#made, 0, "nothing posted"); eq(W.asked[#W.asked], 2844, "the tier asked"); eq(Sell.note, "Pricing", "Pricing")
W.Tier(2844, "commodity", {})
eq(Sell.Queue(Sell.Plan())[1].price, 100, "nothing listed: the usual")
made = W.Press(Sell.PostPress)
eq(#made, 1, "then it posts")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 505); W.Tick(0.6)

-- under the floor: Hold, no press -------------------------------------------------------------------
W.bags = {}
W.Bag(2845, 10); W.commodity[2845] = true
W.usual[2845], W.sellPrice[2845] = 1000, 10
W.Tier(2845, "commodity", { { unit = 500, qty = 40 } })
eq(Sell.Plan().posts[1].word, "Hold", "60% of the usual is the floor")
made = W.Press(Sell.PostPress)
eq(#made, 0, "a Hold is never posted")

-- the deposit beats what the house adds: the plan sends it to the vendor; the client's exact
-- deposit at the press, when it does, skips it
W.bags = {}
W.Bag(2846, 1); W.commodity[2846] = true
W.usual[2846], W.sellPrice[2846] = 100, 95
W.Tier(2846, "commodity", { { unit = 100, qty = 4 } })
eq(#Sell.Plan().vendor, 1, "the estimate says vendor"); eq(#Sell.Queue(Sell.Plan()), 0, "no post")
W.bags = {}
W.Bag(2849, 1); W.commodity[2849] = true
W.usual[2849], W.sellPrice[2849], W.deposits[2849] = 1000, 10, 2000
W.Tier(2849, "commodity", { { unit = 1000, qty = 4 } })
eq(#Sell.Queue(Sell.Plan()), 1, "the estimate says post")
made = W.Press(Sell.PostPress)
eq(#made, 0, "the client's deposit says no: nothing"); eq(st.skip[2849], "deposit", "skipped"); eq(Sell.note, "Deposit", "Deposit")

-- an item auction: one unit, PostItem with the buyout; a stack of them: the house's own window --
W.bags = {}
W.Bag(2847, 1); W.commodity[2847] = false; W.stackMax[2847] = 1
W.usual[2847], W.sellPrice[2847], W.deposits[2847] = 5000, 500, 100
W.Tier(2847, "item", { { unit = 6000, qty = 1, auction = 9, buyout = 6000 } })
made = W.Press(Sell.PostPress)
eq(made[1] and made[1][1], "PostItem", "PostItem"); eq(made[1][4], 1, "one"); eq(made[1][5], 6000, "the buyout")
W.Fire("AUCTION_HOUSE_AUCTION_CREATED", 506); W.Tick(0.6)
W.bags = {}
W.Bag(2848, 3); W.commodity[2848] = false; W.stackMax[2848] = 5
W.usual[2848], W.sellPrice[2848] = 5000, 500
W.Tier(2848, "item", { { unit = 6000, qty = 1, auction = 10, buyout = 6000 } })
made = W.Press(Sell.PostPress)
eq(#made, 0, "a stack that is no commodity: not ours to price"); eq(st.skip[2848], "stack", "skipped as a stack")

-- Skip moves the queue on ---------------------------------------------------------------------------
W.bags = {}
W.Bag(2850, 10); W.Bag(2851, 10); W.commodity[2850], W.commodity[2851] = true, true
W.usual[2850], W.sellPrice[2850], W.usual[2851], W.sellPrice[2851] = 1000, 10, 100, 10
W.Tier(2850, "commodity", { { unit = 1000, qty = 9 } }); W.Tier(2851, "commodity", { { unit = 100, qty = 9 } })
eq(Sell.Queue(Sell.Plan())[1].id, 2850, "the bigger gain first")
Sell.Skip()
eq(Sell.Queue(Sell.Plan())[1].id, 2851, "skipped: the next")

-- combat, the house shut ------------------------------------------------------------------------------
W.fighting = true
eq(#W.Press(Sell.PostPress), 0, "in combat: nothing")
W.fighting = false
W.ahOpen = false
eq(#W.Press(Sell.PostPress), 0, "the house shut: nothing")
W.ahOpen = true

-- Repost: one CancelAuction a press, never the same twice ---------------------------------------------
W.bags = {}
W.owned[1] = { id = 77, item = 2840, unit = 150, qty = 20 }
W.owned[2] = { id = 78, item = 2840, unit = 150, qty = 20 }
W.Tier(2840, "commodity", { { unit = 120, qty = 30 } })
local plan = Sell.Plan()
eq(#plan.undercuts, 2, "two undercut"); eq(plan.undercuts[1].word, "Repost", "the low holds the floor")
made = W.Press(Sell.RepostPress)
eq(#made, 1, "one cancel"); eq(made[1][1], "CancelAuction", "CancelAuction"); eq(made[1][2], 77, "the first")
made = W.Press(Sell.RepostPress)
eq(made[1][2], 78, "then the other, never the first again")
eq(#W.Press(Sell.RepostPress), 0, "nothing left")
eq(st.reposts[2840], true, "the item rejoins the queue when it is back")
W.owned[1], W.owned[2] = nil, nil

-- the merchant: up to 12 stacks a press, the Vendor word only, never a tool or bound gear ----------
W.bags = {}
W.merchantOpen = true
W.Fire("MERCHANT_SHOW")
for i = 1, 14 do W.Bag(3000 + i, 5) end
for i = 1, 14 do W.words[3000 + i], W.sellPrice[3000 + i], W.usual[3000 + i] = "Vendor", 10 + i, 1 end
W.Bag(2901, 1); W.words[2901], W.sellPrice[2901], W.usual[2901] = "Vendor", 100, 1           -- Mining Pick: a tool
W.Bag(3100, 1, { bound = true }); W.words[3100], W.sellPrice[3100], W.usual[3100] = "Vendor", 100, 1 -- soulbound
local _, total = Sell.VendorPick()
eq(Sell.VendorLabel(), "Sell 12" .. DOT .. L.RoundMoney(total), "Sell 12 · the copper")
made = W.Press(Sell.VendorPress)
eq(#made, 12, "12 stacks a press")
local soldTool = false
for _, m in ipairs(made) do if m[4] == 2901 or m[4] == 3100 then soldTool = true end end
eq(soldTool, false, "never the pick or the bound item")
made = W.Press(Sell.VendorPress)
eq(#made, 2, "the two left")
eq(#W.Press(Sell.VendorPress), 0, "nothing more")
-- a row's own item: only its stacks (0.16.0)
W.Bag(3201, 5); W.Bag(3201, 5); W.Bag(3202, 5)
for _, id in ipairs({ 3201, 3202 }) do W.words[id], W.sellPrice[id], W.usual[id] = "Vendor", 20, 1 end
made = W.Press(Sell.VendorPress, 3201)
eq(#made, 2, "its two stacks"); eq(made[1][4], 3201, "that item"); eq(made[2][4], 3201, "and no other")
eq(W.Count(3202), 5, "the other stays")
W.merchantOpen = false
W.Fire("MERCHANT_CLOSED")
eq(#W.Press(Sell.VendorPress), 0, "the merchant shut: nothing")

-- the mail: one mail a press, from the bottom, never a COD; bags full: the gold only -----------------
W.mailOpen = true
W.Fire("MAIL_SHOW")
W.inbox = { { money = 500, items = 0 }, { money = 0, items = 2 }, { money = 300, items = 1, cod = 100 } }
local label, ready = Sell.MailLabel()
eq(label, "Collect 2" .. DOT .. "5s", "Collect 2 · 5s (the COD left out)"); eq(ready, true, "ready")
made = W.Press(Sell.MailPress)
eq(#made, 1, "one mail"); eq(made[1][1], "AutoLootMailItem", "all of it"); eq(made[1][2], 2, "the bottom one that is no COD")
made = W.Press(Sell.MailPress)
eq(made[1][1], "TakeInboxMoney", "gold only"); eq(made[1][2], 1, "the first")
eq(#W.Press(Sell.MailPress), 0, "the COD stays")
W.inbox = { { money = 0, items = 3 } }
W.free = 0
label, ready = Sell.MailLabel()
eq(label, "Bags full", "no room"); eq(ready, false, "not ready")
eq(#W.Press(Sell.MailPress), 0, "nothing taken")
W.free = 10
W.mailOpen = false
W.Fire("MAIL_CLOSED")

-- the Goblin button: on UIParent, beside the house, never a child of its frame --------------------------
eq(Sell.ahButton.parent, UIParent, "UIParent")
Sell.Refresh()
eq(Sell.ahButton:IsShown(), true, "shown at the house")
Sell.ahButton:Click()
eq(W.toggled, 1, "its click opens the window")
W.ahOpen = false
Sell.Refresh()
eq(Sell.ahButton:IsShown(), false, "gone with the house")
W.ahOpen = true

-- the house reopens: the visit's counts start over ------------------------------------------------------
W.Fire("AUCTION_HOUSE_SHOW")
eq(st.posted, 0, "posted 0"); eq(#st.pending, 0, "nothing in flight"); eq(st.receipt, nil, "no receipt")

if fails == 0 then print("ok") else print(fails .. " failures"); os.exit(1) end
