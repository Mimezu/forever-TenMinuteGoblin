-- The stand-in house for the press harness (tests/test_sellflow.lua,
-- tests/test_nextflow.lua): bags, an inbox, a merchant and a C_AuctionHouse
-- that log every protected call, around the real Sell.lua, Buy.lua and
-- Next.lua. dofile(...)(folder) returns the world:
--   W.log       every protected call, in order: { name, ... }
--   W.gold, W.clock, W.fighting, W.ahOpen, W.merchantOpen, W.mailOpen
--   W.bags      { { bag, slot, id, count, locked, bound, quality } }
--   W.inbox     { { money, cod, items, gm } }
--   W.words     [itemID] = the bag row's word ("Post" by default), W.sells[itemID]
--   W.free      empty bag slots
--   W.Tier(id, kind, results), W.Fire(event, ...), W.Tick(seconds), W.RunTimers()
--   W.Press(fn, ...) runs a press and returns the protected calls it made
return function(folder)
  local W = { clock = 1000, gold = 1000000, fighting = false, ahOpen = true, merchantOpen = false, mailOpen = false,
    bags = {}, inbox = {}, words = {}, sells = {}, free = 10, log = {}, timers = {}, frames = {}, prints = {},
    waypoints = {}, refreshes = 0, sellPrice = {}, usual = {}, now = {}, deposits = {}, calls = {}, owned = {}, stack = {} }

  function GetTime() return W.clock end
  function time() return 5000000 + W.clock end
  function GetMoney() return W.gold end
  function InCombatLockdown() return W.fighting end
  -- timers keep their delay: Tick runs the ones due, RunTimers flushes them all in order
  C_Timer = { After = function(delay, fn) table.insert(W.timers, { at = W.clock + (tonumber(delay) or 0), fn = fn }) end }
  local function Due(all)
    while true do
      local best, at
      for i, t in ipairs(W.timers) do
        if (all or t.at <= W.clock) and (best == nil or t.at < best.at) then best, at = t, i end
      end
      if not best then return end
      table.remove(W.timers, at)
      if all and best.at > W.clock then W.clock = best.at end
      best.fn()
    end
  end
  function W.RunTimers() Due(true) end

  -- frames: scripts and events real, everything else a no-op that chains
  local Frame
  local frameMeta = { __index = function(self, k)
    local fn = function(this, ...) return this end
    rawset(self, k, fn)
    return fn
  end }
  Frame = function()
    local f = setmetatable({ scripts = {}, events = {}, shown = true, enabled = true, text = "" }, frameMeta)
    function f:SetScript(k, fn) self.scripts[k] = fn end
    function f:HookScript(k, fn) self.scripts[k] = fn end
    function f:GetScript(k) return self.scripts[k] end
    function f:RegisterEvent(e) self.events[e] = true end
    function f:Show() self.shown = true end
    function f:Hide() self.shown = false end
    function f:IsShown() return self.shown end
    function f:SetShown(on) self.shown = on and true or false end
    function f:SetEnabled(on) self.enabled = on and true or false end
    function f:IsEnabled() return self.enabled end
    function f:SetText(t) self.text = t end
    function f:GetText() return self.text end
    function f:GetWidth() return 100 end
    function f:CreateTexture() return Frame() end
    function f:CreateFontString() return Frame() end
    function f:CreateAnimationGroup() return Frame() end
    function f:CreateAnimation() return Frame() end
    function f:Click() local fn = self.scripts.OnClick; if fn then fn(self) end end
    table.insert(W.frames, f)
    return f
  end
  W.Frame = Frame
  function CreateFrame() return Frame() end
  function W.Fire(event, ...)
    for _, f in ipairs(W.frames) do
      if f.events[event] and f.scripts.OnEvent then f.scripts.OnEvent(f, event, ...) end
    end
  end
  function W.Tick(seconds)
    W.clock = W.clock + seconds
    for _, f in ipairs(W.frames) do
      if f.shown and f.scripts.OnUpdate then f.scripts.OnUpdate(f, seconds) end
    end
    Due(false)
  end

  -- Blizzard's windows: shown with the place he stands
  local function Window(open)
    local f = Frame()
    f.IsShown = open
    function f:GetRight() return 600 end
    function f:GetTop() return 500 end
    function f:GetLeft() return 100 end
    function f:GetBottom() return 100 end
    function f:GetEffectiveScale() return 1 end
    return f
  end
  UIParent = Window(function() return true end)
  MerchantFrame = Window(function() return W.merchantOpen end)
  MailFrame = Window(function() return W.mailOpen end)
  AuctionHouseFrame = Window(function() return W.ahOpen end)
  NUM_BAG_SLOTS, ATTACHMENTS_MAX_RECEIVE = 4, 16
  SOUNDKIT = {}
  function PlaySound() end

  -- bags
  local function Slot(bag, slot)
    for _, s in ipairs(W.bags) do if s.bag == bag and s.slot == slot then return s end end
    return nil
  end
  C_Container = {
    GetContainerNumSlots = function() return 16 end,
    GetContainerItemInfo = function(bag, slot)
      local s = Slot(bag, slot)
      if not s then return nil end
      return { itemID = s.id, stackCount = s.count, isLocked = s.locked, isBound = s.bound, quality = s.quality or 1 }
    end,
    GetContainerNumFreeSlots = function(bag) return bag == 0 and W.free or 0, 0 end,
    UseContainerItem = function(bag, slot)
      local s = Slot(bag, slot)
      table.insert(W.log, { "UseContainerItem", bag, slot, s and s.id })
      if s then
        W.gold = W.gold + (W.sellPrice[s.id] or 0) * s.count
        for i, b in ipairs(W.bags) do if b == s then table.remove(W.bags, i) break end end
      end
    end,
  }
  function W.Count(id)
    local n = 0
    for _, s in ipairs(W.bags) do if s.id == id then n = n + s.count end end
    return n
  end
  W.stackMax = {}
  C_Item = { GetItemCount = function(id) return W.Count(id) end, GetItemMaxStackSize = function(id) return W.stackMax[id] or 20 end }
  ItemLocation = { CreateFromBagAndSlot = function(_, bag, slot) return { bag = bag, slot = slot } end }
  Enum = { ItemCommodityStatus = { Commodity = 1, Item = 2, Unknown = 0 } }

  -- the inbox
  function GetInboxNumItems() return #W.inbox end
  function GetInboxHeaderInfo(i)
    local m = W.inbox[i]
    if not m then return nil end
    return nil, nil, "Auction House", "Subject", m.money or 0, m.cod or 0, nil, m.items or 0, nil, nil, nil, nil, m.gm or false
  end
  function GetInboxItem(i, j) local m = W.inbox[i]; if m and (m.items or 0) >= j then return "name", 1, nil, 1 end end
  local function TakeMail(i, how)
    local m = W.inbox[i]
    table.insert(W.log, { how, i })
    if m then
      if how == "AutoLootMailItem" then W.gold = W.gold + (m.money or 0); table.remove(W.inbox, i)
      else W.gold = W.gold + (m.money or 0); m.money = 0; if (m.items or 0) == 0 then table.remove(W.inbox, i) end end
    end
  end
  function AutoLootMailItem(i) TakeMail(i, "AutoLootMailItem") end
  function TakeInboxMoney(i) TakeMail(i, "TakeInboxMoney") end
  function TakeInboxItem(i) table.insert(W.log, { "TakeInboxItem", i }) end

  -- the house
  W.commodity = {} -- [itemID] = true (a commodity), false (an item auction)
  C_AuctionHouse = {
    IsThrottledMessageSystemReady = function() return W.throttled ~= true end,
    IsSellItemValid = function() return true end,
    GetItemCommodityStatus = function(location)
      local s = Slot(location.bag, location.slot)
      local c = s and W.commodity[s.id]
      if c == true then return 1 elseif c == false then return 2 end
      return 0
    end,
    GetAvailablePostCount = function(location) local s = Slot(location.bag, location.slot); return s and s.count or 0 end,
    PostCommodity = function(location, dur, qty, unit)
      local s = Slot(location.bag, location.slot)
      table.insert(W.log, { "PostCommodity", s and s.id, dur, qty, unit })
      W.gold = W.gold - (W.houseDeposit or 0)
    end,
    PostItem = function(location, dur, qty, bid, buyout)
      local s = Slot(location.bag, location.slot)
      table.insert(W.log, { "PostItem", s and s.id, dur, qty, buyout })
      W.gold = W.gold - (W.houseDeposit or 0)
    end,
    CancelAuction = function(id) table.insert(W.log, { "CancelAuction", id }) end,
    CanCancelAuction = function() return true end,
    GetCancelCost = function() return 0 end,
    PlaceBid = function(id, amount) table.insert(W.log, { "PlaceBid", id, amount }) end,
    StartCommoditiesPurchase = function(id, qty) table.insert(W.log, { "Start", id, qty }) end,
    ConfirmCommoditiesPurchase = function(id, qty) table.insert(W.log, { "Confirm", id, qty }) end,
    CancelCommoditiesPurchase = function() table.insert(W.log, { "CancelPurchase" }) end,
  }

  -- the addon around the files under test
  dofile(folder .. "/Logic.lua")
  dofile(folder .. "/MoneyLog.lua")
  local G = TenMinuteGoblin
  local L = G.Logic
  G.db = { settings = {}, houses = { faction = { items = {} }, blackwater = { items = {} }, cuts = {} }, calls = {}, merchants = {}, fills = {} }
  G.me = { posts = {}, inventory = { bags = {}, mail = {}, auctions = {} }, zone = 1 }
  G.tiers = {}
  G.scan = { results = { deals = {}, flips = {} } }
  G.session = { start = 0 }
  G.Prices = {
    env = { data = function() return nil end },
    DataItem = function() return nil end,
    Level = function(key) return W.usual[tonumber(key)] end,
    Usual = function(key) return W.usual[tonumber(key)] end,
    Now = function(key) return W.now[tonumber(key)] end,
  }
  local function NoopText(parent) local f = Frame(); f.shown = true; return f end
  G.Skin = { Surface = NoopText, Text = NoopText, GOLD = {}, GREEN = {}, DIM = {}, GREY = {},
    NewButton = function(parent, label, x, y, width, action)
      local b = Frame()
      b.parent = parent
      b.label = Frame()
      b.label.text = label
      if action then b:SetScript("OnClick", action) end
      return b
    end,
    Role = function() end, Primary = function(b) return b end } -- (Clean Forever: CleanSkin.lua)
  G.Safe = function(fn, ...) if type(fn) ~= "function" then return nil end; local r = { pcall(fn, ...) }; if r[1] then return unpack(r, 2) end end
  G.Plain = function(v) return v end
  G.Calls = function() return W.calls end
  G.Rules = function() return L.Rules end
  G.Cut = function() return L.AH_CUT end
  G.FreshTier = function(id) local t = G.tiers[id]; if t and time() - t.at <= L.TIER_FRESH then return t end end
  W.asked = {}
  G.TierAsk = function(id) table.insert(W.asked, id) end
  G.TierHold = function() end
  G.NoteBid = function(auction, id, qty) W.notes = W.notes or {}; W.notes[auction] = { id = id, qty = qty } end
  G.NoBuy = function() return nil end
  G.ItemName = function(id) return W.names and W.names[id] or ("Item " .. tostring(id)) end
  G.ItemIcon = function() return nil end
  G.AHOpen = function() return W.ahOpen end
  G.DoCall = function(call) W.didCall = call; return "search" end
  G.Search = function() end
  G.Print = function(text) table.insert(W.prints, text) end
  G.OnChange = function() end
  G.SellPrice = function(id) return W.sellPrice[id] end
  G.Durations = function() return { 2, 8, 24 } end
  -- the client's deposit: what the test says, else the estimate
  G.DepositFor = function(location, id, qty, index, hours, sellPrice)
    if W.deposits[id] then return W.deposits[id], nil end
    return L.PostDeposit(sellPrice, qty, hours, L.Rules), true
  end
  G.BagRows = function()
    local rows, seen = {}, {}
    for _, s in ipairs(W.bags) do
      if not seen[s.id] then
        seen[s.id] = true
        local word = W.words[s.id] or "Post"
        rows[#rows + 1] = { id = s.id, key = tostring(s.id), name = G.ItemName(s.id), count = W.Count(s.id), word = word,
          sells = W.sells[s.id] or "fast", value = (W.now[s.id] or W.usual[s.id] or 0) * W.Count(s.id), now = W.now[s.id], usual = W.usual[s.id] }
      end
    end
    return rows
  end
  G.owned = W.owned
  G.bagReadAt = 0
  G.Toggle = function() W.toggled = (W.toggled or 0) + 1 end
  G.HouseWhere = function() return W.houseWhere end
  G.HerePoint = function() return W.here end
  G.ZoneName = function() return "Zone" end
  G.Waypoint = function(point, title) table.insert(W.waypoints, { point = point, title = title }); return true end
  G.RecordFill = function(fill) return L.FillRecord(G.db.fills, fill, time()) end
  G.UI = { Refresh = function() W.refreshes = W.refreshes + 1 end }
  dofile(folder .. "/Sell.lua")
  dofile(folder .. "/Buy.lua")
  dofile(folder .. "/Next.lua")

  function W.Tier(id, kind, results) G.tiers[id] = { list = L.Tiers(results), at = time(), full = true, kind = kind } end
  function W.Press(fn, ...)
    local before = #W.log
    fn(...)
    local made = {}
    for i = before + 1, #W.log do made[#made + 1] = W.log[i] end
    return made
  end
  function W.Last() return W.log[#W.log] end
  function W.Bag(id, count, extra)
    local slot = { bag = 0, slot = #W.bags + 1, id = id, count = count or 1 }
    for k, v in pairs(extra or {}) do slot[k] = v end
    table.insert(W.bags, slot)
    return slot
  end
  W.G, W.L = G, L
  return W
end
