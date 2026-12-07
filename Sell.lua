-- The Sell page's game side: what the bags fetch (the post queue), the
-- auctions undercut (cancel, then repost), the merchant's batches, the mail
-- and the sale card. Every protected call (PostItem, PostCommodity,
-- CancelAuction, UseContainerItem, the mail takes) runs inside the player's
-- own press, one action per press: never on a timer, never in a loop over
-- presses. Our buttons sit on UIParent beside Blizzard's windows, never
-- inside them (taint with the gamepad UI). The decisions are pure: Logic.lua.
local G = TenMinuteGoblin
local L, P, M, S = G.Logic, G.Prices, G.MoneyLog, G.Skin
local Sell = {}
G.Sell = Sell

local Safe, Plain = G.Safe, G.Plain
local function Fighting() return type(InCombatLockdown) == "function" and InCombatLockdown() and true or false end
local function Now() return time() end

-- This session's queue: posts made this AH visit, items skipped, items just
-- posted (out of the queue until the bags say so), auctions cancelled and the
-- items to repost when they come back.
local state = { posted = 0, skip = {}, justPosted = {}, cancelled = {}, noCancel = {}, reposts = {}, reposted = 0,
  heard = {}, merchant = false, mail = false,
  pending = {},    -- posts sent, waiting for the house: { id, name, qty, price, deposit, gold, at, created, overlap }
  receipt = nil }  -- the last post's receipt: { text, ok, at }
Sell.state = state

---------------------------------------------------------------------------
-- Bags
---------------------------------------------------------------------------
local containerSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local containerItem = C_Container and C_Container.GetContainerItemInfo
local useItem = C_Container and C_Container.UseContainerItem or UseContainerItem
local containerFree = C_Container and C_Container.GetContainerNumFreeSlots or GetContainerNumFreeSlots

-- Every filled bag slot, read now: { bag, slot, id, count, locked, bound,
-- quality }. bound: soulbound now (a worn BoE too; the item's info only
-- knows how it binds).
local function Slots()
  local out = {}
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    for slot = 1, (Safe(containerSlots, bag) or 0) do
      local info = containerItem and Safe(containerItem, bag, slot)
      if type(info) == "table" and info.itemID then
        local bound = info.isBound
        if bound == nil and C_Item and C_Item.IsBound and ItemLocation and ItemLocation.CreateFromBagAndSlot then
          bound = Safe(C_Item.IsBound, ItemLocation:CreateFromBagAndSlot(bag, slot))
        end
        out[#out + 1] = { bag = bag, slot = slot, id = info.itemID, count = info.stackCount or 1, locked = info.isLocked and true or false,
          bound = bound and true or false, quality = info.quality }
      end
    end
  end
  return out
end

-- Empty slots in the plain bags (a profession bag takes only its own kind).
local function FreeSlots()
  local free = 0
  for bag = 0, (NUM_BAG_SLOTS or 4) do
    local n, family = Safe(containerFree, bag)
    if type(n) == "number" and (family == nil or family == 0) then free = free + n end
  end
  return free
end

local function MaxStack(itemID)
  if C_Item and C_Item.GetItemMaxStackSize then
    local n = Safe(C_Item.GetItemMaxStackSize, itemID)
    if type(n) == "number" then return n end
  end
  local n = select(8, Safe(C_Item and C_Item.GetItemInfo or GetItemInfo, itemID))
  return type(n) == "number" and n or 1
end

---------------------------------------------------------------------------
-- The plan: posts, holds, vendor, undercuts
---------------------------------------------------------------------------

-- The robust usual: the analyser's level (or anchor), else Auctionator's.
local function Usual(key) return P.Level(key) or P.Usual(key) end

-- The analyser's cost floor for an item: its post call's, its item's.
local function CostFloor(itemID, call)
  local item = P.DataItem(itemID)
  local floor = math.max(tonumber(call and call.floor) or 0, tonumber(item and item.floor) or 0)
  return floor > 0 and floor or nil
end

-- His cheapest live auction of the item (the owned list), the cancelled left out.
local function OwnCheapest(itemID)
  local best
  for _, a in ipairs(G.owned or {}) do
    if a.item == itemID and not state.cancelled[a.id] and type(a.unit) == "number" and (best == nil or a.unit < best) then best = a.unit end
  end
  return best
end

local function PostCalls()
  local map = {}
  for _, call in ipairs((G.Calls())) do
    if call.act == "post" and call.done == nil and call.id then map[call.id] = call end
  end
  return map
end

local function JustPosted(itemID)
  local t = state.justPosted[itemID]
  if not t then return false end
  if GetTime() - t < 5 or t >= (G.bagReadAt or 0) then return true end
  state.justPosted[itemID] = nil
  return false
end

-- One post row: the price rule over the live tier (else the last scan), the
-- duration, the deposit estimate, the gain; a deposit bigger than what the
-- house adds over the vendor sends it to the vendor.
local function Cut() return G.Cut and G.Cut() or L.AH_CUT end

local function PostRow(row, call)
  local id, key = row.id, row.key
  local cut = Cut()
  local sellPrice = G.SellPrice(id)
  local tier = G.FreshTier(id)
  local item = P.DataItem(id)
  local stack = MaxStack(id)
  local price = L.PostPrice({ tiers = tier and tier.list or nil, ownUnit = OwnCheapest(id), now = (P.Now(key)),
    usual = Usual(key), vendor = sellPrice, costFloor = CostFloor(id, call), cut = cut, stack = stack,
    sellMax = item and tonumber(item.sellMax) or nil, sellMaxHard = item and item.sellMaxHard == true })
  local durIndex, hours = L.PostDuration(call and call.dur, row.sells, G.Durations())
  local qty = row.count or 1
  local r = { id = id, key = key, name = row.suffix and (row.name .. " " .. row.suffix) or row.name, icon = row.icon,
    qty = qty, price = price.price, floor = price.floor, low = price.low, est = price.est, mine = price.mine,
    why = price.why, word = price.word, dur = durIndex, hours = hours, call = call, sellPrice = sellPrice,
    stack = MaxStack(id), manual = row.suffix ~= nil }
  if r.price then
    -- a press posts one stack of an item that does not stack, the whole lot of one that does
    local postQty = r.stack > 1 and qty or 1
    r.postQty = postQty
    r.deposit = L.PostDeposit(sellPrice, postQty, hours, G.Rules())
    local gain, worth = L.PostGain(r.price, postQty, r.deposit, sellPrice, cut)
    r.gain = gain and math.floor(gain * qty / postQty) or nil
    if r.word == "Post" and not worth then
      r.word, r.why = (sellPrice or 0) > 0 and "Vendor" or "Hold", "Deposit"
    end
  end
  if r.word == "Post" and state.skip[id] then r.word = "Skip" end
  return r
end

-- plan = { posts, holds (bag rows), vendor, undercuts, hidden }
function Sell.Plan(showAll)
  local plan = { posts = {}, holds = {}, vendor = {}, undercuts = {}, hidden = 0 }
  if not G.db then return plan end
  local calls = PostCalls()
  local rows = G.BagRows()
  local kept, hidden = L.BagAction(rows)
  if showAll then kept, hidden = rows, 0 end
  plan.hidden = hidden
  local shown = {}
  for _, row in ipairs(kept) do shown[row] = true end
  for _, row in ipairs(rows) do
    local id = row.id
    local posting = row.word ~= "Keep" and (calls[id] or state.reposts[id] or (shown[row] and row.word == "Post"))
    if posting and not JustPosted(id) then
      local r = PostRow(row, calls[id])
      if r.word == "Vendor" then
        table.insert(plan.vendor, { id = id, name = r.name, icon = r.icon, qty = row.count, value = (r.sellPrice or 0) * row.count, why = r.why })
      else
        table.insert(plan.posts, r)
      end
    elseif shown[row] and row.word == "Vendor" then
      local sellPrice = G.SellPrice(id) or 0
      table.insert(plan.vendor, { id = id, name = row.name, icon = row.icon, qty = row.count, value = sellPrice * row.count })
    elseif shown[row] and row.word == "Hold" and not row.call then
      table.insert(plan.holds, row)
    end
  end
  local order = { Post = 1, Skip = 2, Hold = 3 }
  table.sort(plan.posts, function(a, b)
    local oa, ob = order[a.word] or 4, order[b.word] or 4
    if oa ~= ob then return oa < ob end
    if (a.gain or 0) ~= (b.gain or 0) then return (a.gain or 0) > (b.gain or 0) end
    return a.id < b.id
  end)
  table.sort(plan.vendor, function(a, b) return a.value > b.value end)
  -- his auctions undercut by someone else: only while the house is open (live tiers)
  if G.AHOpen() then
    local owned = {}
    for _, a in ipairs(G.owned or {}) do
      if not (state.cancelled[a.id] or state.noCancel[a.id]) then owned[#owned + 1] = a end
    end
    plan.undercuts = L.Undercuts(owned, function(item)
      local tier = G.FreshTier(item)
      return tier and (L.TierLows(tier.list)) or nil
    end, function(item)
      local key = tostring(item)
      return L.SellFloor(Usual(key), G.SellPrice(item), CostFloor(item, calls[item]), Cut())
    end)
  end
  return plan
end

-- The post queue (biggest gain first), the reposts ready to cancel.
function Sell.Queue(plan)
  local queue = {}
  for _, r in ipairs(L.PostQueue(plan.posts, state.skip)) do
    if not r.manual then queue[#queue + 1] = r end
  end
  return queue
end

local function Reposts(plan)
  local list = {}
  for _, u in ipairs(plan.undercuts) do if u.word == "Repost" then list[#list + 1] = u end end
  return list
end
Sell.Reposts = Reposts

-- Today's line: things to sell (posts + vendor stacks) and what they bring.
function Sell.Summary(plan)
  plan = plan or Sell.Plan()
  local n, gain = 0, 0
  for _, r in ipairs(Sell.Queue(plan)) do n, gain = n + 1, gain + (r.gain or 0) end
  for _, v in ipairs(plan.vendor) do n, gain = n + 1, gain + (v.value or 0) end
  return n, gain
end

-- Items whose live tier the Sell page needs (Core's tier queue asks them).
function G.SellTierWants()
  local wants, seen = {}, {}
  local plan = Sell.Plan()
  for _, r in ipairs(plan.posts) do
    if not seen[r.id] then seen[r.id] = true; wants[#wants + 1] = r.id end
  end
  for _, a in ipairs(G.owned or {}) do
    if not seen[a.item] then seen[a.item] = true; wants[#wants + 1] = a.item end
  end
  return wants
end

local TIMES = "\195\151" -- ×
local function Lot(name, qty) return (name or "?") .. ((qty or 1) > 1 and (" " .. TIMES .. qty) or "") end
Sell.Lot = Lot

---------------------------------------------------------------------------
-- The presses. Each: guard, one protected call, then the label moves on.
---------------------------------------------------------------------------

-- An unlocked bag slot holding the item.
local function FindSlot(itemID)
  local best
  for _, s in ipairs(Slots()) do
    if s.id == itemID and not s.locked and not s.bound and (best == nil or s.count > best.count) then best = s end
  end
  return best
end

local function Commodity(location, itemID)
  if C_AuctionHouse.GetItemCommodityStatus and Enum and Enum.ItemCommodityStatus then
    local status = Safe(C_AuctionHouse.GetItemCommodityStatus, location)
    if status == Enum.ItemCommodityStatus.Commodity then return true end
    if status == Enum.ItemCommodityStatus.Item then return false end
  end
  return MaxStack(itemID) > 1
end

local function ThrottleReady()
  if C_AuctionHouse.IsThrottledMessageSystemReady then return Safe(C_AuctionHouse.IsThrottledMessageSystemReady) ~= false end
  return true
end

-- Post: the queue's head (or the item a call row names), one post. No fresh
-- tier: ask the house first (the next press posts). Never under the floor;
-- never when the client's deposit beats what the house adds over the vendor.
function Sell.PostPress(itemID)
  Sell.note = nil
  if Fighting() or not (G.AHOpen() and C_AuctionHouse) then return end
  local head
  for _, r in ipairs(Sell.Queue(Sell.Plan())) do
    if itemID == nil or r.id == itemID then head = r break end
  end
  if not head then return end
  if not G.FreshTier(head.id) then
    G.TierAsk(head.id)
    Sell.note = "Pricing"
    return
  end
  if head.word ~= "Post" or type(head.price) ~= "number" or head.price <= 0 or head.est then return end
  if head.floor and head.price < head.floor then return end
  if not ThrottleReady() then Sell.note = "Wait" return end
  local spot = FindSlot(head.id)
  if not spot or not (ItemLocation and ItemLocation.CreateFromBagAndSlot) then
    state.justPosted[head.id] = GetTime()
    return
  end
  local location = ItemLocation:CreateFromBagAndSlot(spot.bag, spot.slot)
  if C_AuctionHouse.IsSellItemValid and Safe(C_AuctionHouse.IsSellItemValid, location, false) == false then
    state.skip[head.id] = "invalid"
    return
  end
  local commodity = Commodity(location, head.id)
  local qty = 1
  if commodity then
    qty = tonumber(Plain(C_AuctionHouse.GetAvailablePostCount and Safe(C_AuctionHouse.GetAvailablePostCount, location))) or spot.count
    qty = math.max(1, math.min(qty, head.qty or qty))
  elseif spot.count > 1 then
    -- a stack that is not a commodity: the lot's price is unclear, the house's own window posts it
    state.skip[head.id] = "stack"
    return
  end
  local deposit = G.DepositFor(location, head.id, qty, head.dur, head.hours, head.sellPrice)
  local _, worth = L.PostGain(head.price, qty, deposit, head.sellPrice, Cut())
  if not worth then
    state.skip[head.id] = "deposit"
    Sell.note = "Deposit"
    return
  end
  -- the order, before the call: the house's acknowledgement settles it (Sell.Posted).
  -- Orders still in flight overlap this one: their deposit can no longer be read off the purse.
  for _, p in ipairs(state.pending) do p.overlap = true end
  local order = { id = head.id, name = head.name, qty = qty, price = head.price, deposit = deposit, call = head.call,
    gold = tonumber(Plain(GetMoney())) or 0, at = GetTime() }
  table.insert(state.pending, order)
  if commodity then
    C_AuctionHouse.PostCommodity(location, head.dur, qty, head.price)
  else
    C_AuctionHouse.PostItem(location, head.dur, 1, nil, head.price)
  end
  state.justPosted[head.id] = GetTime()
  state.reposts[head.id] = nil
  -- no word from the house in time: not posted
  C_Timer.After(L.POST_WAIT, function() if not order.created then Sell.PostSettle(order, false) end end)
end

local function Unsettled(created)
  for _, p in ipairs(state.pending) do
    if (p.created == true) == created then return p end
  end
  return nil
end

-- The post's receipt: the house acknowledged it (AUCTION_HOUSE_AUCTION_CREATED)
-- or not (an error, or nothing in L.POST_WAIT seconds). Counts the post only
-- then; a refused post rejoins the queue. One fill row either way. The deposit
-- paid is read off the purse only when no other post was in flight meanwhile.
function Sell.PostSettle(p, created)
  local at
  for i, q in ipairs(state.pending) do if q == p then at = i end end
  if not at then return end
  table.remove(state.pending, at)
  local paid = (created and not p.overlap) and (p.gold - (tonumber(Plain(GetMoney())) or p.gold)) or nil
  local text, ok = L.PostReceipt({ units = p.qty, price = p.price, deposit = p.deposit }, { created = created, deposit = paid })
  state.receipt = { text = (p.name or "?") .. "  \194\183  " .. text, ok = ok, at = GetTime() }
  if created then
    state.posted = state.posted + 1
  else
    state.justPosted[p.id] = nil
  end
  if G.RecordFill then
    G.RecordFill({ kind = "post", id = p.id, units = created and p.qty or 0, planUnits = p.qty, price = p.price,
      planned = p.deposit, paid = paid, ok = ok, call = p.call and p.call.call or nil })
  end
  if not created then G.Print((p.name or "?") .. ": " .. text) end
  if G.UI and G.UI.Refresh then G.UI.Refresh() end
end

-- The house acknowledged a post (the oldest in flight): the purse moves a
-- moment around the event, so the receipt reads it half a second later.
function Sell.Posted()
  local p = Unsettled(false)
  if not p then return end
  p.created = true
  C_Timer.After(0.5, function() Sell.PostSettle(p, true) end)
end

-- The house refused one (AUCTION_HOUSE_SHOW_ERROR while a post is in flight).
function Sell.PostFailed()
  local p = Unsettled(false)
  if p then Sell.PostSettle(p, false) end
end

-- Posts this visit, the ones in flight counted (the bar's "Post 2/6").
function Sell.PostedCount() return state.posted + #state.pending end

function Sell.Skip()
  local head = Sell.Queue(Sell.Plan())[1]
  if head then state.skip[head.id] = "skip" end
end

-- Repost: cancel one undercut auction (the item comes back and joins the
-- post queue at the new price).
function Sell.RepostPress()
  Sell.note = nil
  if Fighting() or not (G.AHOpen() and C_AuctionHouse and C_AuctionHouse.CancelAuction) then return end
  local head = Reposts(Sell.Plan())[1]
  if not head then return end
  if C_AuctionHouse.CanCancelAuction and Safe(C_AuctionHouse.CanCancelAuction, head.id) == false then
    state.noCancel[head.id] = true
    return
  end
  if not ThrottleReady() then Sell.note = "Wait" return end
  C_AuctionHouse.CancelAuction(head.id)
  state.cancelled[head.id] = true
  state.reposts[head.item] = true
  state.reposted = state.reposted + 1
end

function Sell.CancelCost(auctionID)
  if not (C_AuctionHouse and C_AuctionHouse.GetCancelCost) then return nil end
  local cost = tonumber(Plain(Safe(C_AuctionHouse.GetCancelCost, auctionID)))
  return (cost and cost > 0) and cost or nil
end

-- The merchant: up to 12 stacks of the Vendor word a press.
local function MerchantOpen() return state.merchant and MerchantFrame ~= nil and MerchantFrame:IsShown() end
Sell.MerchantOpen = MerchantOpen

-- (itemID: a row's own item, only that one; nil: the whole Vendor list)
function Sell.VendorPick(plan, itemID)
  plan = plan or Sell.Plan()
  local sell = {}
  for _, v in ipairs(plan.vendor) do
    if itemID == nil or v.id == itemID then sell[v.id] = true end
  end
  local slots = Slots()
  for _, s in ipairs(slots) do
    s.value = (G.SellPrice(s.id) or 0) * s.count
    -- never his soulbound gear, an epic or a profession tool: those are his to sell by hand
    if s.bound or (tonumber(s.quality) or 0) >= 4 or L.TOOLS[s.id] then s.locked = true end
    -- the press sells only what the house prices under the vendor: no house price, no sale
    if not (P.Now(tostring(s.id)) or P.Usual(tostring(s.id))) then s.locked = true end
  end
  return L.VendorBatch(slots, sell)
end

function Sell.VendorPress(itemID)
  if Fighting() or not MerchantOpen() or not useItem then return end
  local picked = Sell.VendorPick(nil, type(itemID) == "number" and itemID or nil)
  for _, s in ipairs(picked) do
    -- (the merchant may close between two; a closed one would use the item)
    if not MerchantOpen() then break end
    useItem(s.bag, s.slot)
  end
end

-- The mail: one mail a press (all of it, or its gold when the bags are full).
local function MailOpen() return state.mail end
Sell.MailOpen = MailOpen

function Sell.Inbox()
  local mails = {}
  for i = 1, (Safe(GetInboxNumItems) or 0) do
    local _, _, _, _, money, cod, _, itemCount, _, _, _, _, isGM = Safe(GetInboxHeaderInfo, i)
    mails[#mails + 1] = { index = i, money = tonumber(Plain(money)) or 0, cod = tonumber(Plain(cod)) or 0,
      items = tonumber(Plain(itemCount)) or 0, gm = Plain(isGM) and true or false }
  end
  return mails
end

function Sell.MailPress()
  if Fighting() or not MailOpen() then return end
  local mails = Sell.Inbox()
  local index, how = L.MailPick(mails, FreeSlots())
  if not index then return end
  local m = mails[index]
  if how == "all" and type(AutoLootMailItem) == "function" then
    AutoLootMailItem(index)
  elseif (m.money or 0) > 0 and type(TakeInboxMoney) == "function" then
    TakeInboxMoney(index)
  elseif type(TakeInboxItem) == "function" then
    for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
      if Safe(GetInboxItem, index, j) then TakeInboxItem(index, j) break end
    end
  end
end

---------------------------------------------------------------------------
-- The sale card: "Sold Mithril Bar ×20 · +6g 20s" from the post it stands for
---------------------------------------------------------------------------
local toast = CreateFrame("Frame", "TenMinuteGoblinSaleCard", UIParent)
toast:SetSize(320, 48)
toast:SetPoint("TOP", 0, -150)
toast:SetFrameStrata("HIGH")
toast:EnableMouse(false)
toast:Hide()
do
  local back = S.Surface(toast, "BACKGROUND", -3, 0.95)
  back:SetAllPoints()
  back:SetAlpha(0.9)
  local rim = toast:CreateTexture(nil, "BORDER")
  rim:SetPoint("BOTTOMLEFT", 6, 0); rim:SetPoint("BOTTOMRIGHT", -6, 0); rim:SetHeight(1)
  rim:SetColorTexture(0.68, 0.5, 0.26, 0.5)
  S.Role(toast, "card", { textures = { back, rim }, float = true })
  toast.icon = toast:CreateTexture(nil, "ARTWORK")
  toast.icon:SetSize(32, 32)
  toast.icon:SetPoint("LEFT", 8, 0)
  toast.icon:SetTexCoord(0.07, 0.93, 0.07, 0.93)
  toast.name = S.Text(toast, "", nil, nil, 260, 13, S.GOLD)
  toast.name:SetPoint("TOPLEFT", 48, -8)
  toast.name:SetWordWrap(false)
  toast.money = S.Text(toast, "", nil, nil, 260, 12, S.GREEN)
  toast.money:SetPoint("TOPLEFT", 48, -26)
  local fade = toast:CreateAnimationGroup()
  local hold = fade:CreateAnimation("Alpha")
  hold:SetFromAlpha(1); hold:SetToAlpha(1); hold:SetDuration(6); hold:SetOrder(1)
  local out = fade:CreateAnimation("Alpha")
  out:SetFromAlpha(1); out:SetToAlpha(0); out:SetDuration(1); out:SetOrder(2)
  fade:SetScript("OnFinished", function() toast:Hide(); toast:SetAlpha(1) end)
  toast.fade = fade
end
if type(SmartNavigation_MarkFrameIgnored) == "function" then pcall(SmartNavigation_MarkFrameIgnored, toast) end

-- Core calls this on "A buyer has been found for your auction of X".
function G.OnSale(itemID, name)
  local me = G.me
  local guess = me and M.SaleGuess(me.posts, itemID, Now(), L.AH_CUT) or nil
  toast.icon:SetTexture(G.ItemIcon(itemID) or "Interface\\Icons\\INV_Misc_Coin_01")
  toast.name:SetText("Sold " .. Lot(G.ItemName(itemID) or name, guess and guess.qty))
  toast.money:SetText(guess and ((guess.exact and "" or "~") .. L.RoundGain(guess.net)) or "")
  if guess then table.insert(state.heard, guess.net) end
  toast.fade:Stop()
  toast:SetAlpha(1)
  toast:Show()
  toast.fade:Play()
  if PlaySound and SOUNDKIT and SOUNDKIT.LOOT_WINDOW_COIN_SOUND then pcall(PlaySound, SOUNDKIT.LOOT_WINDOW_COIN_SOUND, "SFX") end
end

-- Gold heard sold since the mailbox was last open (the Sell page's mail line).
function Sell.Heard()
  local n, sum = 0, 0
  for _, v in ipairs(state.heard) do n, sum = n + 1, sum + v end
  return n, sum
end

---------------------------------------------------------------------------
-- Beside the merchant and the mailbox: one button each, on UIParent
---------------------------------------------------------------------------
local function SideButton(onClick, width)
  local b = S.Primary(S.NewButton(UIParent, "", nil, nil, width or 220, nil, 12, 30))
  b:SetFrameStrata("HIGH")
  b:Hide()
  b:SetScript("OnClick", function()
    onClick()
    Sell.Refresh()
    if G.UI and G.UI.Refresh then G.UI.Refresh() end
  end)
  return b
end

-- beside a Blizzard window, in UIParent's coordinates (never anchored to it)
local function Place(button, frame)
  local right, top = frame:GetRight(), frame:GetTop()
  if not (right and top) then return false end
  local scale = frame:GetEffectiveScale() / UIParent:GetEffectiveScale()
  button:ClearAllPoints()
  button:SetPoint("TOPLEFT", UIParent, "BOTTOMLEFT", right * scale + 4, top * scale - 60)
  return true
end

local vendorButton = SideButton(function() Sell.VendorPress() end)
local mailButton = SideButton(Sell.MailPress)
-- the Goblin button beside the house (0.16.0: on UIParent, never a child of
-- AuctionHouseFrame: an addon frame among Blizzard's children is what the
-- gamepad navigation reads)
local ahButton = SideButton(function() if G.Toggle then G.Toggle() end end, 90)
ahButton.label:SetText("Goblin")
Sell.vendorButton, Sell.mailButton, Sell.ahButton = vendorButton, mailButton, ahButton

-- "Sell 5 · 32s" (stacks this press, their copper); nil with nothing to sell.
function Sell.VendorLabel(plan)
  local picked, total = Sell.VendorPick(plan)
  if #picked == 0 then return nil end
  return "Sell " .. #picked .. "  \194\183  " .. L.RoundMoney(total)
end

-- "Collect 4 · 2g 10s"; "Bags full"; nil with nothing to take.
function Sell.MailLabel()
  local mails = Sell.Inbox()
  local n, money = L.MailSummary(mails)
  if n == 0 then return nil end
  local index, why = L.MailPick(mails, FreeSlots())
  if not index then return why == "full" and "Bags full" or nil, false end
  return "Collect " .. n .. (money > 0 and ("  \194\183  " .. L.RoundMoney(money)) or ""), true
end

function Sell.Refresh()
  if not G.db then return end
  if G.AHOpen() and AuctionHouseFrame and AuctionHouseFrame:IsShown() and not Fighting() and Place(ahButton, AuctionHouseFrame) then
    ahButton:Show()
  else
    ahButton:Hide()
  end
  if MerchantOpen() and not Fighting() then
    local label = Sell.VendorLabel()
    if label and Place(vendorButton, MerchantFrame) then
      vendorButton.label:SetText(label)
      vendorButton:Show()
    else
      vendorButton:Hide()
    end
  else
    vendorButton:Hide()
  end
  if MailOpen() and MailFrame and MailFrame:IsShown() and not Fighting() then
    local label, ready = Sell.MailLabel()
    if label and Place(mailButton, MailFrame) then
      mailButton.label:SetText(label)
      mailButton:SetEnabled(ready ~= false)
      mailButton:Show()
    else
      mailButton:Hide()
    end
  else
    mailButton:Hide()
  end
end

-- (a Blizzard window gone without its event, or moved: follow it)
local watch = CreateFrame("Frame")
watch:Hide()
local since = 0
watch:SetScript("OnUpdate", function(self, elapsed)
  since = since + elapsed
  if since < 0.5 then return end
  since = 0
  if vendorButton:IsShown() and not (MerchantFrame and MerchantFrame:IsShown()) then vendorButton:Hide() end
  if mailButton:IsShown() and not (MailFrame and MailFrame:IsShown()) then mailButton:Hide() end
  if ahButton:IsShown() and not G.AHOpen() then ahButton:Hide() end
  if vendorButton:IsShown() then Place(vendorButton, MerchantFrame) end
  if mailButton:IsShown() then Place(mailButton, MailFrame) end
  if ahButton:IsShown() then Place(ahButton, AuctionHouseFrame)
  -- (the house's frame had no place yet when it opened: try again)
  elseif G.AHOpen() and not Fighting() and Place(ahButton, AuctionHouseFrame) then ahButton:Show() end
  if not (vendorButton:IsShown() or mailButton:IsShown() or ahButton:IsShown() or G.AHOpen()) then self:Hide() end
end)

local function Soon()
  C_Timer.After(0.3, function()
    Sell.Refresh()
    if vendorButton:IsShown() or mailButton:IsShown() or ahButton:IsShown() or G.AHOpen() then watch:Show() end
  end)
end

local events = CreateFrame("Frame")
local handlers = {}
function handlers.MERCHANT_SHOW() state.merchant = true; Soon() end
function handlers.MERCHANT_CLOSED() state.merchant = false; vendorButton:Hide() end
function handlers.MAIL_SHOW() state.mail = true; state.heard = {}; Soon() end
function handlers.MAIL_CLOSED() state.mail = false; mailButton:Hide() end
function handlers.MAIL_INBOX_UPDATE() if state.mail then Soon() end end
function handlers.BAG_UPDATE_DELAYED() if state.merchant or state.mail then Soon() end end
function handlers.PLAYER_REGEN_DISABLED() vendorButton:Hide(); mailButton:Hide(); ahButton:Hide() end
function handlers.PLAYER_REGEN_ENABLED() if state.merchant or state.mail or G.AHOpen() then Soon() end end
function handlers.AUCTION_HOUSE_SHOW()
  state.posted, state.reposted, state.skip, state.noCancel, state.cancelled = 0, 0, {}, {}, {}
  state.pending, state.receipt = {}, nil
  Soon()
end
function handlers.AUCTION_HOUSE_CLOSED() state.pending = {}; ahButton:Hide() end
-- the house's word on a post in flight: created, or an error
function handlers.AUCTION_HOUSE_AUCTION_CREATED() Sell.Posted() end
function handlers.AUCTION_HOUSE_SHOW_ERROR() Sell.PostFailed() end
events:SetScript("OnEvent", function(_, event, ...)
  local handler = handlers[event]
  if handler then Safe(handler, ...) end
end)
for event in pairs(handlers) do pcall(events.RegisterEvent, events, event) end
G.OnChange(function() if state.merchant or state.mail then Sell.Refresh() end end)
