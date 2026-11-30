-- Next: the one press on top of Today that does the top call he can carry
-- out where he stands (L.NextPick): the Sell queue's post, Buy's press-twice,
-- a repost, Collect at the mailbox, Sell at a merchant; away, the nearest
-- errand (its press pins it). The presses are Sell's and Buy's own, called
-- from the Next button's OnClick (a hardware event), one action a press.
-- Out of UI.lua since 0.16.0 so the press harness (tests/test_nextflow.lua)
-- can press it against a stand-in house.
local G = TenMinuteGoblin
local L = G.Logic
local Next = {}
G.Next = Next

-- The errands worth a walk: the house (open posts and buys), the mailbox
-- (sales heard), a seller to visit, a merchant (vendor stacks).
local function Errands(plan, mine)
  mine = mine or G.Calls()
  local list = {}
  local n = 0
  for _, call in ipairs(mine) do
    local act = call.act or L.ADVICE_ACTS[call.key]
    if call.done == nil and not call.quiet and (act == "post" or act == "buy") then n = n + 1 end
  end
  if n > 0 then
    local w = G.HouseWhere and G.HouseWhere("faction") or nil
    table.insert(list, { kind = "ah", n = n, point = w, name = "Auction house" })
  end
  local heard = G.Sell.Heard()
  if heard > 0 then table.insert(list, { kind = "mail", n = heard, point = G.db and G.db.houses and G.db.houses.mailWhere or nil, name = "Mailbox" }) end
  if G.me and G.db and G.ZoneName then
    for _, g in ipairs(L.VisitGroups(mine, G.db.merchants, G.me.zone, G.ZoneName)) do
      if g.map and g.x and g.y then
        table.insert(list, { kind = "visit", name = g.name, point = { map = g.map, x = g.x, y = g.y } })
        break
      end
    end
  end
  local vendor = plan and #plan.vendor or 0
  if vendor > 0 then table.insert(list, { kind = "vendor", n = vendor, name = "Vendor" }) end
  return list
end

-- The pick for the button now: { kind, label, ready, ctx, errand }.
-- (plan, mine: the Sell plan and his calls when the caller has them)
function Next.Pick(plan, mine)
  local SL, B = G.Sell, G.Buy
  local ah = G.AHOpen()
  local ctx = { combat = InCombatLockdown and InCombatLockdown() and true or false, ah = ah,
    mail = SL.MailOpen() and MailFrame ~= nil and MailFrame:IsShown(), merchant = SL.MerchantOpen() }
  plan = plan or SL.Plan()
  if ah then
    local head = SL.Queue(plan)[1]
    if head then
      ctx.post = { id = head.id, name = head.name, qty = head.postQty, price = head.price, priced = G.FreshTier(head.id) ~= nil and not head.est }
    end
    local reposts = SL.Reposts(plan)
    if reposts[1] then ctx.repost = { name = G.ItemName(reposts[1].item), qty = reposts[1].qty } end
    local targets = B.Targets(false)
    local armed = B.state.armed
    local target = (armed and armed.target) or B.First(targets)
    if target then
      ctx.buy = { target = target, name = target.name, qty = target.qty, max = target.max }
      if armed then ctx.buy.armed, ctx.buy.ready = B.Label(targets) end
    end
  end
  if ctx.mail then
    local label, ready = SL.MailLabel()
    if label then ctx.collect = { label = label, ready = ready } end
  end
  if ctx.merchant then
    local label = SL.VendorLabel(plan)
    if label then ctx.vendor = { label = label } end
  end
  ctx.errands = Errands(plan, mine)
  ctx.here = G.HerePoint and G.HerePoint() or nil
  local pick = L.NextPick(ctx)
  pick.ctx = ctx
  return pick
end

-- The press: the pick again (the state may have moved), then its one action.
-- Returns the pick it acted on (the harness counts them).
function Next.Press()
  local pick = Next.Pick()
  if not pick.ready then return pick end
  local SL, kind = G.Sell, pick.kind
  if kind == "post" then SL.PostPress(pick.ctx.post and pick.ctx.post.id)
  elseif kind == "buy" then G.Buy.Press(pick.ctx.buy and pick.ctx.buy.target)
  elseif kind == "repost" then SL.RepostPress()
  elseif kind == "collect" then SL.MailPress()
  elseif kind == "vendor" then SL.VendorPress()
  elseif kind == "go" and pick.errand and pick.errand.point then
    G.Waypoint(pick.errand.point, pick.errand.name)
  end
  SL.Refresh()
  return pick
end
