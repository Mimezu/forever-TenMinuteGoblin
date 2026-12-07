-- The game side: saved variables (per character and account-wide), captures
-- (bags, bank, mail, auctions, merchants, trainers, recipes, own sales,
-- money), the deal scan, the tooltip line, merchant badges, the one call
-- action, the public API and /goblin. The window is in UI.lua.
-- Field definitions: docs\CONTRACT.md.
local ADDON = ...
local G = TenMinuteGoblin
local L, P, M, CAP = G.Logic, G.Prices, G.MoneyLog, G.Capture

local db    -- TenMinuteGoblinDB (account)
local me    -- db.chars[myKey] (this character)
local myKey
local session = { start = 0, money = 0, loginTime = 0 }
G.session = session
-- What is open and what just happened: the money attribution's context.
local ctx = { ah = false, merchant = false, mail = false, trainer = false }

-- Every return passes (GetItemInfo's sell price is its 11th, a mail's GM flag its 13th).
local function Pass(ok, ...)
  if ok then return ... end
  return nil
end
local function Safe(fn, ...)
  if type(fn) ~= "function" then return nil end
  return Pass(pcall(fn, ...))
end
G.Safe = Safe

local function Now() return time() end

local function Print(text)
  print("|cffffd200Goblin:|r " .. tostring(text))
end
G.Print = Print

---------------------------------------------------------------------------
-- Saved variables
---------------------------------------------------------------------------

-- A stable key for this character: "name-lastname" (Forever gives the last
-- name where the realm goes; GetRealmName can be empty), else the GUID.
local function CharKey()
  local name, last = Safe(UnitFullName, "player")
  name = type(name) == "string" and name ~= "" and name or Safe(UnitName, "player")
  if type(last) == "string" and last ~= "" then
    return ((name .. "-" .. last):gsub("%s", ""):lower())
  end
  local realm = Safe(GetNormalizedRealmName) or Safe(GetRealmName)
  if type(realm) == "string" and realm ~= "" and type(name) == "string" then
    return ((name .. "-" .. realm):gsub("%s", ""):lower())
  end
  local guid = Safe(UnitGUID, "player")
  return type(guid) == "string" and guid or (name or "unknown")
end

-- A secret value (Forever) reads as nil.
local function Unsecret(v)
  if v ~= nil and type(issecretvalue) == "function" and issecretvalue(v) then return nil end
  return v
end

local function Ensure(t, ...)
  for _, k in ipairs({ ... }) do
    if type(t[k]) ~= "table" then t[k] = {} end
  end
end

local function InitDB()
  if type(TenMinuteGoblinDB) ~= "table" then TenMinuteGoblinDB = {} end
  db = TenMinuteGoblinDB
  db.version = 1
  db.mode = L.Mode(db.mode)
  Ensure(db, "settings", "chars", "merchants", "visited", "calls", "money", "sales", "salesByName", "seen", "keep", "lots", "farm", "demand", "houses", "fills", "buyLots")
  L.FillPrune(db.fills, Now())
  -- 0.16.4: his faction's house and mailbox kept per side (Horde and Alliance prices never mix)
  L.FactionHouses(db.houses, Unsecret(Safe(UnitFactionGroup, "player")))
  -- 0.15.0: live readings per house (his faction's, the neutral Blackwater house)
  Ensure(db.houses, "faction", "blackwater", "cuts")
  for _, kind in ipairs({ "faction", "blackwater" }) do
    Ensure(db.houses[kind], "items")
    L.HousePrune(db.houses[kind].items, Now(), 14)
  end
  CAP.DemandPrune(db.demand, Now())
  db.mailSeen = nil -- sales are counted when their mail is consumed (0.3.0)
  L.PruneSeen(db.seen, Now(), 14)
  Ensure(db.money, "chars", "flips")
  -- 0.7.0: mail gold from the house counts once; days before this are shown with a "?"
  if db.money.ledgerFix == nil then db.money.ledgerFix = M.Day(Now()) end
  if db.settings.showUnproven == nil then db.settings.showUnproven = false end
  if db.settings.briefing == nil then db.settings.briefing = true end
  if db.settings.tooltip == nil then db.settings.tooltip = true end
  if db.settings.tracker == nil then db.settings.tracker = true end
  if db.settings.trackerCombat == nil then db.settings.trackerCombat = true end
  myKey = CharKey()
  if type(db.chars[myKey]) ~= "table" then db.chars[myKey] = {} end
  me = db.chars[myKey]
  -- 0.16.4: owner stamp; a record copied from another character starts empty here
  local myGuid = Unsecret(Safe(UnitGUID, "player"))
  local copied = type(myGuid) == "string" and L.OwnRecord(me, myGuid)
  if copied then db.money.chars[myKey] = { guid = myGuid } end
  Ensure(me, "inventory", "recipes", "professions", "trainers", "zones", "posts")
  Ensure(me.inventory, "bags", "bank", "auctions", "mail", "greens", "updated")
  M.PostsPrune(me.posts, Now())
  L.PruneCalls(db.calls, Now(), 90)
  me.name = Safe(UnitName, "player") or me.name
  me.class = select(2, Safe(UnitClass, "player")) or me.class
  me.seen = Now()
  if type(myGuid) == "string" and L.OwnRecord(db.money.chars[myKey], myGuid, L.MONEY_DATA) then copied = true end
  db.money.chars[myKey] = M.Fresh(db.money.chars[myKey])
  M.Compact(db.money.chars[myKey], M.Day(Now()))
  if copied then Print("Copied records from another character: reset.") end
  G.db, G.me = db, me
end

function G.DB() return db end
function G.Me() return me, myKey end
function G.CharKey() return myKey end

-- Other characters' records (name -> record), for the Craft page and Money.
function G.Chars()
  local list = {}
  for key, rec in pairs(db.chars) do
    table.insert(list, { key = key, name = rec.name or key, rec = rec, mine = key == myKey })
  end
  table.sort(list, function(a, b)
    if a.mine ~= b.mine then return a.mine end
    return a.name < b.name
  end)
  return list
end

---------------------------------------------------------------------------
-- Change notices: the window and other addons listen
---------------------------------------------------------------------------

local listeners, marksListeners = {}, {}
local pendingChange
local markCache = {} -- npcID -> VendorMark result (false for none), until anything changes
-- While the listeners run, G.Calls is worked out once (the tracker, Today,
-- Sell and Buy each ask): { mine, others, hidden }, copies handed out.
local flushing, callsMemo = false, nil
local merchantCosts -- itemID -> the newest merchant capture's unit cost (G.MerchantCost)

-- what: prices | inventory | sales | merchants | recipes | money | calls | mode | items
-- Item names arriving in a storm (GET_ITEM_INFO_RECEIVED) wait a second.
function G.Changed(what)
  markCache = {}
  callsMemo, merchantCosts = nil, nil
  pendingChange = pendingChange or {}
  pendingChange[what or "all"] = true
  if pendingChange.timer then return end
  pendingChange.timer = true
  C_Timer.After(what == "items" and 1 or 0.2, function()
    local what = pendingChange
    pendingChange = nil
    flushing, callsMemo = true, nil
    for _, fn in ipairs(listeners) do Safe(fn, what) end
    if what.prices or what.merchants or what.mode or what.all then
      for _, fn in ipairs(marksListeners) do Safe(fn) end
    end
    flushing, callsMemo = false, nil
  end)
end

function G.OnChange(fn)
  if type(fn) == "function" then table.insert(listeners, fn) end
end

---------------------------------------------------------------------------
-- Rules: the analyser's, else the fallback
---------------------------------------------------------------------------

local rulesCache, rulesAt
function G.Rules()
  local data = P.Data()
  local stamp = data and data.updated or 0
  if not rulesCache or rulesAt ~= stamp then
    local raw = P.env.data()
    rulesCache = L.RulesFrom(type(raw) == "table" and raw.rules or nil)
    rulesAt = stamp
  end
  return rulesCache
end

---------------------------------------------------------------------------
-- Items (one place for names and prices of items)
---------------------------------------------------------------------------

local itemInfo = C_Item and C_Item.GetItemInfo or GetItemInfo
local itemInfoInstant = C_Item and C_Item.GetItemInfoInstant or GetItemInfoInstant

-- name, link, quality, icon, sellPrice, bindType, classID, subClassID (nil until cached)
function G.Item(itemID)
  if type(itemID) ~= "number" then return nil end
  local name, link, quality, _, _, _, _, _, _, icon, sellPrice, classID, subClassID, bindType = Safe(itemInfo, itemID)
  if not name then
    if C_Item and C_Item.RequestLoadItemDataByID then Safe(C_Item.RequestLoadItemDataByID, itemID) end
    local _, _, _, _, instantIcon = Safe(itemInfoInstant, itemID)
    return nil, nil, nil, instantIcon
  end
  return name, link, quality, icon, sellPrice, bindType, classID, subClassID
end

-- The item's name: the client's, else the analyser's (TenMinuteGoblinData
-- items[id].name), else nil while it loads.
function G.ItemName(itemID, suffix)
  local name = G.Item(itemID)
  if not name then
    local item = P.DataItem(itemID)
    name = item and type(item.name) == "string" and item.name or nil
  end
  if not name then return nil end
  return suffix and (name .. " " .. suffix) or name
end

-- The item's icon, even before its data is cached.
function G.ItemIcon(itemID)
  local _, _, _, icon = G.Item(itemID)
  if icon then return icon end
  if C_Item and C_Item.GetItemIconByID then
    local byID = Safe(C_Item.GetItemIconByID, itemID)
    if byID then return byID end
  end
  return nil
end

function G.SellPrice(itemID)
  local _, _, _, _, sellPrice = G.Item(itemID)
  return type(sellPrice) == "number" and sellPrice > 0 and sellPrice or nil
end

local function ItemIDFromLink(link)
  return type(link) == "string" and tonumber(link:match("item:(%d+)")) or nil
end
G.ItemIDFromLink = ItemIDFromLink

-- Auctionator's keys for a link: { "gr:ID:suffix", "ID" } or { "ID" }.
local function KeysFromLink(link)
  local A = Auctionator
  local id = ItemIDFromLink(link)
  if A and A.Utilities and A.Utilities.DBKeyFromLink then
    local result
    Safe(A.Utilities.DBKeyFromLink, link, function(keys) result = keys end)
    if type(result) == "table" and #result > 0 then return result end
  end
  return id and { tostring(id) } or nil
end
G.KeysFromLink = KeysFromLink

---------------------------------------------------------------------------
-- Price layer wiring and the goblin mode
---------------------------------------------------------------------------

local function AHOpen()
  return AuctionHouseFrame ~= nil and AuctionHouseFrame:IsShown()
end
G.AHOpen = AHOpen

-- (at the Blackwater house the live reads stay its own: never his faction's "now")
P.env.ahOpen = function() return AHOpen() and G.house ~= "blackwater" end
P.env.sales = function() return db and db.sales end
P.env.sellPrice = G.SellPrice

function G.Mode() return L.Mode(db and db.mode) end
function G.SetMode(value)
  if not db then return end
  db.mode = L.Mode(value)
  G.Changed("mode")
end

---------------------------------------------------------------------------
-- The deal scan: every key, in chunks, off the frame
---------------------------------------------------------------------------

local scan = { running = false, results = nil, at = 0 }
G.scan = scan
local CHUNK = 250

-- callback(results): results = { deals, flips, keys } when finished.
function G.Scan(callback)
  if scan.running then
    if callback then table.insert(scan.waiting, callback) end
    return
  end
  if scan.results and (Now() - scan.at) < 20 and not scan.dirty then
    if callback then callback(scan.results) end
    return
  end
  scan.running, scan.dirty = true, false
  scan.waiting = { callback }
  local keys = P.Keys()
  local rules = G.Rules()
  local index = 1
  local deals, flips, deFlips = {}, {}, {}
  local hasDE = G.EnchantSkill and G.EnchantSkill() ~= nil
  local function Finish()
    scan.running = false
    table.sort(flips, function(a, b) return a.score > b.score end)
    table.sort(deFlips, function(a, b) return a.score > b.score end)
    -- vendor flips new since the last pass: a word in the tracker
    local before = {}
    for _, f in ipairs(scan.results and scan.results.flips or {}) do before[f.key] = true end
    local fresh = {}
    for _, f in ipairs(flips) do if not before[f.key] and scan.results then table.insert(fresh, f) end end
    scan.results = { deals = L.RankDeals(deals, true), flips = flips, deFlips = deFlips, keys = #keys, fresh = fresh }
    if #fresh > 0 then
      scan.flash = { text = "Vendor flip \194\183 " .. (fresh[1].name or G.ItemName(fresh[1].id) or "?") .. (#fresh > 1 and (" +" .. (#fresh - 1)) or ""), at = Now() }
    end
    scan.at = Now()
    local waiting = scan.waiting
    scan.waiting = nil
    for _, fn in ipairs(waiting) do if fn then Safe(fn, scan.results) end end
  end
  local Step
  local function StepBody()
    local stop = math.min(#keys, index + CHUNK - 1)
    for i = index, stop do
      local key = keys[i]
      local itemID = P.KeyItem(key)
      if itemID then
        local now = P.Now(key)
        if now then
          local level, conf = P.Sells(key)
          local deal = L.Deal(P.Stats(key), now, level, rules)
          if deal then
            deal.key, deal.id, deal.suffix, deal.conf = key, itemID, P.KeySuffix(key), conf
            deal.name = G.ItemName(itemID, deal.suffix)
            table.insert(deals, deal)
          end
          local sellPrice = G.SellPrice(itemID)
          local flip = sellPrice and L.VendorFlip(now, sellPrice, rules)
          if flip then
            flip.key, flip.id, flip.suffix = key, itemID, P.KeySuffix(key)
            flip.name = G.ItemName(itemID, flip.suffix)
            table.insert(flips, flip)
          end
          if hasDE and not P.KeySuffix(key) then
            local deVal = G.DEValue(itemID)
            local deFlip = deVal and L.DEFlip(now, deVal, rules)
            if deFlip then
              deFlip.key, deFlip.id = key, itemID
              deFlip.name = G.ItemName(itemID)
              table.insert(deFlips, deFlip)
            end
          end
        end
      end
    end
    index = stop + 1
    if index > #keys then Finish() else C_Timer.After(0, Step) end
  end
  -- (a chunk runs from a timer: an error there must not leave the scan running for the session)
  Step = function()
    local ok, err = pcall(StepBody)
    if not ok then
      scan.running, scan.waiting = false, nil
      if db.settings.debug then Print("scan: " .. tostring(err)) end
    end
  end
  Step()
end

---------------------------------------------------------------------------
-- Auctionator: the one search helper, the scan
---------------------------------------------------------------------------

function G.Search(name)
  if type(name) ~= "string" or name == "" then return false end
  if not AHOpen() then
    Print("Open the auction house")
    return false
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.MultiSearchExact) then return false end
  return pcall(api.MultiSearchExact, P.ID, { name })
end

-- A craft into Mastercraft's item tracker, the way Mastercraft's own Track
-- adds a recipe: its materials as one group named after the recipe (per
-- craft and the number of crafts; the tracker's stepper sets more), the same
-- recipe again replacing its group. Mastercraft counts the bags itself, so
-- each material wants the batch less what the rest of the account holds
-- (bank, mail, other characters); a slot's cheapest alternative (picks).
-- Mastercraft's goals have no price field, so the buy-below max stays in our
-- tooltip. Mastercraft's saved table holds the list and its tracker window
-- (MastercraftGoals) reads it; nothing of Mastercraft is changed. Returns
-- true when it was added (or the account already holds every material).
local function GroupBase(name) return (name:gsub("^%d+x ", "")) end

function G.TrackCraft(recipe, crafts, picks)
  local mc, guid = _G.MastercraftDB, UnitGUID and UnitGUID("player")
  if type(mc) ~= "table" or not guid or type(recipe) ~= "table" or type(recipe.name) ~= "string" or type(recipe.r) ~= "table" then return false end
  crafts = math.max(1, math.floor(tonumber(crafts) or 1))
  local wants = L.TrackWants(recipe.r, crafts, picks, function(id)
    return math.max(0, G.Reachable(id) - (me.inventory.bags[id] or 0))
  end)
  mc.goals = mc.goals or {}
  mc.goals[guid] = mc.goals[guid] or {}
  local list, base = mc.goals[guid], GroupBase(recipe.name)
  for i = #list, 1, -1 do
    if type(list[i].group) == "string" and GroupBase(list[i].group) == base then table.remove(list, i) end
  end
  local win = _G.MastercraftGoals
  if #wants == 0 then
    if win and win:IsShown() and win.Refresh then win:Refresh() end
    Print("Mats on hand \194\183 " .. recipe.name)
    return true
  end
  for _, w in ipairs(wants) do table.insert(list, { id = w.id, want = w.want, group = recipe.name, per = w.per, crafts = crafts }) end
  if win and win:IsShown() and win.Refresh then
    win:Refresh()
  elseif SlashCmdList and SlashCmdList.MASTERCRAFT then
    SlashCmdList.MASTERCRAFT("track")                -- opens the tracker (shut, so the toggle opens it)
  end
  Print("Tracking " .. recipe.name .. (crafts > 1 and (" \195\151" .. crafts) or ""))
  return true
end

-- Several exact searches at once (a crate and its bundle).
function G.SearchAll(names)
  if not AHOpen() then
    Print("Open the auction house")
    return false
  end
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if not (api and api.MultiSearchExact) then return false end
  return pcall(api.MultiSearchExact, P.ID, names)
end

-- Waylaid Crates by cost per favor (Crates.lua) on today's prices: an item's
-- minimum from today's scan, else its usual (marked old).
local function CratePrice(itemID)
  local key = P.Key(itemID)
  if not key then return nil end
  local now = P.Now(key)
  if now then return now, true end
  local usual = P.Usual(key)
  if usual then return usual, false end
end

-- The crate's own tooltip, when the game has it: its bundle lines (colour
-- codes off, one line each). Read once per session.
local crateTips = {}
local function CrateTooltip(itemID)
  if crateTips[itemID] then return crateTips[itemID] end
  if not (C_TooltipInfo and C_TooltipInfo.GetItemByID) then return nil end
  local ok, info = pcall(C_TooltipInfo.GetItemByID, itemID)
  if not ok or type(info) ~= "table" or type(info.lines) ~= "table" then return nil end
  local lines = {}
  for _, l in ipairs(info.lines) do
    local text = type(l.leftText) == "string" and l.leftText:gsub("|c%x%x%x%x%x%x%x%x", ""):gsub("|r", "") or ""
    for part in (text .. "\n"):gmatch("(.-)\n") do table.insert(lines, part) end
  end
  crateTips[itemID] = G.Crates.FromTooltip(lines)
  return crateTips[itemID]
end

function G.CrateRows()
  return G.Crates.Rank(CratePrice, CrateTooltip)
end

-- Craftsman's Writs by cost per reputation (Writs.lua), the same prices; a
-- writ whose daily quest is done today goes last.
local function QuestDone(questID)
  local f = (C_QuestLog and C_QuestLog.IsQuestFlaggedCompleted) or IsQuestFlaggedCompleted
  if not f then return false end
  local ok, done = pcall(f, questID)
  return ok and done == true
end

function G.WritRows()
  return G.Writs.Rank(CratePrice, function(writ) return QuestDone(G.Writs.Quest(writ)) end)
end

-- The receipt road's cost per reputation: the crates' best cost per favor,
-- and the cheapest empty crate on the house.
function G.ReceiptPer()
  local rows = G.CrateRows()
  local cheapest
  for _, r in ipairs(rows) do
    if r.crate and (not cheapest or r.crate < cheapest) then cheapest = r.crate end
  end
  return G.Writs.ReceiptPer(rows[1] and rows[1].per, cheapest), rows[1], cheapest
end

function G.StartScan()
  if not AHOpen() then
    Print("Open the auction house")
    return false
  end
  local A = Auctionator
  if not (A and A.State) then return false end
  local replicate = A.Config and A.Config.Get and A.Config.Options and Safe(A.Config.Get, A.Config.Options.REPLICATE_SCAN)
  local frame = replicate and A.State.FullScanFrameRef or A.State.IncrementalScanFrameRef or A.State.FullScanFrameRef
  if frame and frame.InitiateScan then return pcall(frame.InitiateScan, frame) end
  return false
end

---------------------------------------------------------------------------
-- Live tiers: the cheapest listings of the few items on the buy sheet,
-- asked one by one with SendSearchQuery (throttle-aware, never while the
-- player's own search runs, re-sent when the house drops it). Never a
-- whole-house scan.
---------------------------------------------------------------------------
G.tiers = {}            -- itemID -> { list = tiers, at = time, basis }
local tierQueue, tierBusy, tierSentAt, ownSearch = {}, nil, 0, false
local playerSearchAt = 0
local TIER_MAX, TIER_GAP = 20, 1.2

local function TierItem(itemID)
  return C_AuctionHouse and C_AuctionHouse.MakeItemKey and Safe(C_AuctionHouse.MakeItemKey, itemID) or nil
end

local tierHoldUntil = 0
-- A buy waiting for its press holds our queries (a search of ours would make
-- the house drop the purchase); the player's own searches still count.
function G.TierHold(seconds)
  tierHoldUntil = (seconds and seconds > 0) and (GetTime() + seconds) or 0
end

local function TierNext()
  -- (an empty queue: no retry timers, each search result would start another)
  if tierBusy or not AHOpen() or #tierQueue == 0 then return end
  if GetTime() < tierHoldUntil then C_Timer.After(1, TierNext) return end
  if (GetTime() - playerSearchAt) < 8 then C_Timer.After(2, TierNext) return end
  if C_AuctionHouse.IsThrottledMessageSystemReady and Safe(C_AuctionHouse.IsThrottledMessageSystemReady) == false then
    C_Timer.After(1, TierNext) return
  end
  local itemID = table.remove(tierQueue, 1)
  if not itemID then return end
  local key = TierItem(itemID)
  if not (key and C_AuctionHouse.SendSearchQuery) then return TierNext() end
  tierBusy, tierSentAt = itemID, GetTime()
  ownSearch = true
  local ok = pcall(C_AuctionHouse.SendSearchQuery, key, {}, false)
  ownSearch = false
  if not ok then tierBusy = nil; C_Timer.After(TIER_GAP, TierNext) end
  -- a reply that never comes: move on
  C_Timer.After(6, function() if tierBusy == itemID and GetTime() - tierSentAt >= 6 then tierBusy = nil; TierNext() end end)
end

-- full: the client holds every listing (HasFull*); a partial list still has
-- the cheapest, but an empty partial one says nothing.
-- kind: "commodity" (bought by units) | "item" (auctions bought whole).
local function TierStore(itemID, results, full, kind)
  local tiers = L.Tiers(results)
  if #tiers == 0 and full == false then return end
  G.tiers[itemID] = { list = tiers, at = Now(), basis = L.TierBasis(tiers), full = full ~= false, kind = kind }
  -- the reading, kept per house (Blackwater's apart): tooltips, flips between houses
  if db and db.houses[G.house] then L.HouseRecord(db.houses[G.house].items, itemID, tiers, Now()) end
  if tierBusy == itemID then tierBusy = nil end
  G.Changed("prices")
  C_Timer.After(TIER_GAP, TierNext)
end

-- The reading Prices.lua's Now takes when it is newer than the scan: the
-- lowest listed unit (anyone's, as Auctionator records it), nil when sold out.
P.env.tier = function(itemID)
  if G.house == "blackwater" then return nil end
  local t = G.tiers[itemID]
  if type(t) ~= "table" then return nil end
  local others, own = L.TierLows(t.list)
  local low = others
  if own and (low == nil or own < low) then low = own end
  if low == nil and not t.full then return nil end
  return { low = low, at = t.at }
end

-- A value the client may hand out as a secret: nil then.
local function Plain(v)
  if v ~= nil and type(issecretvalue) == "function" and issecretvalue(v) then return nil end
  return v
end
G.Plain = Plain

-- His own units in a result (the Sell page never counts them as an undercut,
-- and matches his price instead of cutting under it).
local function OwnUnits(r, qty)
  local n = tonumber(Plain(r.numOwnerItems))
  if n then return n end
  return Plain(r.containsOwnerItem) == true and qty or 0
end

-- The listings the client holds for an item, after any search: ours (the tier
-- queue), the player's own or Auctionator's (read, never asked: the getters
-- send nothing). kind: "commodity" | "item" from the event, nil for our own
-- query (whichever the house answered). itemKey: the event's key (an item
-- search's own level), else the plain one. A suffixed green or a pet is its
-- own market: never stored under the item.
-- The passive read follows KorwinEconomy's Auction.CommodityResults /
-- ItemResults (MIT, Copyright (c) 2026 handmade0octopus), written our way.
local function CommodityResults(itemID)
  local results = {}
  local n = tonumber(Plain(Safe(C_AuctionHouse.GetNumCommoditySearchResults, itemID))) or 0
  for i = 1, n do
    local r = Safe(C_AuctionHouse.GetCommoditySearchResultInfo, itemID, i)
    local unit = type(r) == "table" and tonumber(Plain(r.unitPrice)) or nil
    if unit then
      local qty = tonumber(Plain(r.quantity)) or 1
      table.insert(results, { unit = unit, qty = qty, own = OwnUnits(r, qty) })
    end
  end
  local full = true
  if C_AuctionHouse.HasFullCommoditySearchResults then full = Plain(Safe(C_AuctionHouse.HasFullCommoditySearchResults, itemID)) ~= false end
  return results, full, n
end

-- An item that never stacks (recipes, gear): the house groups identical
-- auctions in one row, quantity = how many, buyoutAmount = one of them, and a
-- PlaceBid buys one (Recipe: Mithril Head Trout 2026-11-30: a row of 3 at
-- 24s85 read as 8s28 each, a false deal; each press paid 24s85 for one).
local function SingleItem(itemID)
  local stack = itemID and C_Item and C_Item.GetItemMaxStackSizeByID and tonumber(Plain(Safe(C_Item.GetItemMaxStackSizeByID, itemID)))
  if not stack and itemID and GetItemInfo then stack = tonumber(Plain(select(8, Safe(GetItemInfo, itemID)))) end
  return stack == 1
end

local function ItemResults(key)
  local results = {}
  local m = key and C_AuctionHouse.GetNumItemSearchResults and tonumber(Plain(Safe(C_AuctionHouse.GetNumItemSearchResults, key))) or 0
  local single = type(key) == "table" and SingleItem(tonumber(Plain(key.itemID)))
  for i = 1, m do
    local r = Safe(C_AuctionHouse.GetItemSearchResultInfo, key, i)
    local buyout = type(r) == "table" and tonumber(Plain(r.buyoutAmount)) or nil
    if buyout and buyout > 0 then
      local qty = math.max(1, tonumber(Plain(r.quantity)) or 1)
      if single then
        -- one listing per item at the row's price, his own first
        local own = math.min(qty, OwnUnits(r, qty) or 0)
        for k = 1, qty do
          table.insert(results, { unit = buyout, qty = 1, own = k <= own and 1 or 0,
            auction = tonumber(Plain(r.auctionID)), buyout = buyout })
        end
      else
        table.insert(results, { unit = math.floor(buyout / qty), qty = qty, own = OwnUnits(r, qty),
          auction = tonumber(Plain(r.auctionID)), buyout = buyout })
      end
    end
  end
  local full = true
  if key and C_AuctionHouse.HasFullItemSearchResults then full = Plain(Safe(C_AuctionHouse.HasFullItemSearchResults, key)) ~= false end
  return results, full, m
end

local function PlainKey(itemKey)
  if type(itemKey) ~= "table" then return false end
  local suffix, pet = tonumber(Plain(itemKey.itemSuffix)) or 0, tonumber(Plain(itemKey.battlePetSpeciesID)) or 0
  return suffix == 0 and pet == 0
end

function G.TierResults(itemID, itemKey, kind)
  if not (C_AuctionHouse and C_AuctionHouse.GetNumCommoditySearchResults) or type(itemID) ~= "number" then return end
  if kind == "commodity" then
    local results, full = CommodityResults(itemID)
    TierStore(itemID, results, full, "commodity")
    return
  end
  if kind == "item" then
    if not PlainKey(itemKey) then return end
    local results, full = ItemResults(itemKey)
    TierStore(itemID, results, full, "item")
    return
  end
  local results, full, n = CommodityResults(itemID)
  local kind = "commodity"
  if n == 0 then
    local m
    results, full, m = ItemResults(TierItem(itemID))
    kind = m > 0 and "item" or nil
  end
  TierStore(itemID, results, full, kind)
end

-- A live tier young enough to price a post (L.TIER_FRESH), or nil.
function G.FreshTier(itemID)
  local t = G.tiers[itemID]
  if t and (Now() - (t.at or 0)) <= L.TIER_FRESH then return t end
  return nil
end
-- (the Craft page walks a fresh tier for a batch's reagents)
P.env.freshTiers = function(itemID)
  if G.house == "blackwater" then return nil end
  local t = G.FreshTier(itemID)
  return t and t.list or nil
end

---------------------------------------------------------------------------
-- The house he stands at (0.15.0): his faction's or the neutral Blackwater
-- house (15% cut). Read at AUCTION_HOUSE_SHOW from whatever the client
-- tells: a C_AuctionHouse getter on the cut, the faction or "neutral" (none
-- known on Forever yet: every such getter's answer is recorded for
-- `/goblin house`), the auctioneer's faction (UnitFactionGroup("npc"): nil
-- or "Neutral" for a goblin), the zone (Booty Bay, Gadgetzan, Everlook).
-- Without a signal it is his faction's house. The cut each sale paid (the
-- seller invoice) is counted too, to check the guess afterwards.
---------------------------------------------------------------------------
G.house = "faction"

-- Where he stands: { map, x, y } (0..100, as waypoints take it), or nil.
function G.HerePoint()
  local map = C_Map and C_Map.GetBestMapForUnit and Plain(Safe(C_Map.GetBestMapForUnit, "player")) or nil
  if type(map) ~= "number" or not C_Map.GetPlayerMapPosition then return nil end
  local pos = Safe(C_Map.GetPlayerMapPosition, map, "player")
  local x, y
  if type(pos) == "table" and type(pos.GetXY) == "function" then x, y = Safe(pos.GetXY, pos) end
  x, y = tonumber(Plain(x)), tonumber(Plain(y))
  if not (x and y) or (x == 0 and y == 0) then return nil end
  return { map = map, x = x * 100, y = y * 100 }
end

local function ProbeValue(v)
  v = Plain(v)
  local t = type(v)
  if t == "number" or t == "boolean" then return v end
  if t == "string" then return v:sub(1, 40) end
  return nil
end

-- Every C_AuctionHouse getter whose name speaks of the cut, a faction or
-- neutral, asked with no argument (read-only, under pcall). Returns the
-- answers by name, and api (a neutral flag) and cut when one says so.
local function HouseProbe()
  local found, api, cut = {}, nil, nil
  if type(C_AuctionHouse) ~= "table" then return found end
  for name, fn in pairs(C_AuctionHouse) do
    local lower = type(name) == "string" and name:lower() or ""
    if type(fn) == "function" and (lower:match("^get") or lower:match("^is") or lower:match("^has"))
      and (lower:find("cut", 1, true) or lower:find("faction", 1, true) or lower:find("neutral", 1, true) or lower:find("consignment", 1, true)) then
      local v = Safe(fn)
      if type(v) == "table" then
        local parts = {}
        for k, x in pairs(v) do
          local pv = ProbeValue(x)
          if type(k) == "string" and pv ~= nil then
            parts[#parts + 1] = k .. "=" .. tostring(pv)
            local lk = k:lower()
            if type(pv) == "boolean" and lk:find("neutral", 1, true) then api = pv end
            if type(pv) == "number" and (lk:find("cut", 1, true) or lk:find("consignment", 1, true)) then cut = pv end
          end
        end
        found[name] = "{" .. table.concat(parts, ","):sub(1, 60) .. "}"
      else
        local pv = ProbeValue(v)
        found[name] = pv == nil and "nil" or pv
        if type(pv) == "boolean" and lower:find("neutral", 1, true) then api = pv end
        if type(pv) == "number" and (lower:find("cut", 1, true) or lower:find("consignment", 1, true)) then cut = pv end
      end
    end
  end
  return found, api, cut
end

function G.DetectHouse()
  local probe, api, cut = HouseProbe()
  local npcFaction = Plain(Safe(UnitFactionGroup, "npc"))
  local s = { api = api, cut = cut, npcFaction = type(npcFaction) == "string" and npcFaction or nil,
    zone = Plain(Safe(GetRealZoneText)) or Plain(Safe(GetZoneText)), subzone = Plain(Safe(GetSubZoneText)) }
  if type(s.zone) ~= "string" then s.zone = nil end
  if type(s.subzone) ~= "string" then s.subzone = nil end
  local kind, why = L.HouseKind(s)
  G.house = kind
  local here = G.HerePoint()
  local map = here and here.map
  local npcName = Plain(Safe(UnitName, "npc"))
  db.houses.last = { kind = kind, why = why, at = Now(), npc = L.NpcID(Plain(Safe(UnitGUID, "npc"))),
    npcName = type(npcName) == "string" and npcName or nil, npcFaction = s.npcFaction or Plain(npcFaction),
    zone = s.zone, subzone = s.subzone, map = map, probe = probe, cut = cut, api = api }
  -- where this house stands: the Next press's "AH" errand pins it
  if here then
    here.zone, here.t = s.zone, Now()
    db.houses[kind].where = here
  end
  if db.settings.debug then Print("House " .. kind .. " (" .. why .. ")") end
  return kind, why
end

-- The cut where he stands: 15% at Blackwater, else his faction's 5%.
function G.Cut()
  return (G.house == "blackwater" and AHOpen()) and L.BLACKWATER_CUT or L.AH_CUT
end

-- Where his faction's auction house stands (the last one he opened), or nil.
function G.HouseWhere(kind)
  local rec = db and db.houses[kind or "faction"]
  return rec and rec.where or nil
end

-- Flips between the houses, while he stands at one: buy here at the live
-- low, sell at the other house's low (both readings under 24 h) after its
-- cut and deposit (Blackwater's deposit taken as twice his faction's: not
-- measured yet). Never an item the analyser says no to or a "?" item.
-- Returns { { id, name, here, there, flip = L.HouseFlip(...) } }, best first.
function G.HouseFlips()
  local out = {}
  if not (db and AHOpen()) then return out end
  local hereKind = G.house
  local thereKind = hereKind == "blackwater" and "faction" or "blackwater"
  local here, there = db.houses[hereKind].items, db.houses[thereKind].items
  local rules = G.Rules()
  local now = Now()
  for id, rec in pairs(here) do
    local other = there[id]
    if type(id) == "number" and other and not G.NoBuy(id) and L.TrustOK(P.DataItem(id)) then
      local deposit = L.PostDeposit(G.SellPrice(id), 1, 24, rules) or 0
      if thereKind == "blackwater" then deposit = deposit * 2 end
      local flip = L.HouseFlip(rec, other, { now = now, cut = thereKind == "blackwater" and L.BLACKWATER_CUT or L.AH_CUT,
        deposit = deposit, minGain = rules.minLot or 2000 })
      if flip then
        table.insert(out, { id = id, name = G.ItemName(id), here = hereKind, there = thereKind, flip = flip })
      end
    end
  end
  table.sort(out, function(a, b) return a.flip.gain > b.flip.gain end)
  return out
end

-- Ask the house for one item now (the Sell page's press before a post):
-- first in the queue.
function G.TierAsk(itemID)
  if not (AHOpen() and type(itemID) == "number") then return end
  if tierBusy == itemID then return end
  for i = #tierQueue, 1, -1 do if tierQueue[i] == itemID then table.remove(tierQueue, i) end end
  table.insert(tierQueue, 1, itemID)
  TierNext()
end

-- The items worth live tiers: open buy calls (at most 20), oldest tiers first.
function G.FetchTiers()
  if not AHOpen() then return end
  local mine = G.Calls()
  local wanted = {}
  for _, call in ipairs(mine) do
    if call.act == "buy" and call.done == nil and call.id and #wanted < TIER_MAX then
      local have = G.tiers[call.id]
      if not have or (Now() - have.at) > 120 then table.insert(wanted, call.id) end
    end
  end
  -- then what the Sell page posts and his auctions (undercut or not)
  local seen = {}
  for _, id in ipairs(wanted) do seen[id] = true end
  local sellN = 0
  for _, id in ipairs(G.SellTierWants and G.SellTierWants() or {}) do
    if not seen[id] and sellN < TIER_MAX and not G.FreshTier(id) then
      seen[id] = true
      sellN = sellN + 1
      table.insert(wanted, id)
    end
  end
  tierQueue = wanted
  TierNext()
end

local function HookPlayerSearch()
  if not (C_AuctionHouse and hooksecurefunc) then return end
  for _, name in ipairs({ "SendBrowseQuery", "SendSearchQuery", "SearchForFavorites", "SearchForItemKeys", "ReplicateItems" }) do
    if type(C_AuctionHouse[name]) == "function" then
      hooksecurefunc(C_AuctionHouse, name, function() if not ownSearch then playerSearchAt = GetTime() end end)
    end
  end
end

local function HookAuctionator()
  local api = Auctionator and Auctionator.API and Auctionator.API.v1
  if api and api.RegisterForDBUpdate then
    Safe(api.RegisterForDBUpdate, P.ID, function()
      P.Invalidate()
      -- (a search at the Blackwater house is not his faction's price: no live stamp)
      if not (G.house == "blackwater" and AHOpen()) then P.Touch(Now()) end
      scan.dirty = true
      G.Changed("prices")
      -- the lists follow at once: a fresh scan, then the window and tracker
      G.Scan(function(results) G.Changed("scan") end)
    end)
  end
end

---------------------------------------------------------------------------
-- Inventory snapshot (this character)
---------------------------------------------------------------------------

local containerSlots = C_Container and C_Container.GetContainerNumSlots or GetContainerNumSlots
local containerItem = C_Container and C_Container.GetContainerItemInfo

-- bound (optional): soulbound units per item. They stay in map (crafts use
-- them) but never in greens, and the analyser never calls them to the AH.
local function ReadBags(first, last, map, greens, bound)
  for bag = first, last do
    for slot = 1, (Safe(containerSlots, bag) or 0) do
      local info = containerItem and Safe(containerItem, bag, slot)
      if type(info) == "table" and info.itemID then
        local count = info.stackCount or 1
        map[info.itemID] = (map[info.itemID] or 0) + count
        local isBound = G.Plain(info.isBound) == true
        if isBound and bound then bound[info.itemID] = (bound[info.itemID] or 0) + count end
        if greens and info.hyperlink and not isBound then
          local keys = KeysFromLink(info.hyperlink)
          if keys and keys[1] and keys[1]:match("^gr:") then
            greens[keys[1]] = (greens[keys[1]] or 0) + count
          end
        end
      end
    end
  end
end

local bagTimer
function G.SnapshotBags()
  bagTimer = nil
  local bags, greens, bound = {}, {}, {}
  ReadBags(0, NUM_BAG_SLOTS or 4, bags, greens, bound)
  local before = me.inventory.bags or {}
  me.inventory.bags, me.inventory.greens, me.inventory.bound = bags, greens, bound
  me.inventory.updated.bags = Now()
  G.bagReadAt = GetTime()
  if G.CraftBagGain then Safe(G.CraftBagGain, before, bags) end
  me.gold = GetMoney()
  G.Changed("inventory")
  G.CheckBuyCalls()
end

local function SnapshotBagsSoon()
  if bagTimer then return end
  bagTimer = true
  C_Timer.After(3, G.SnapshotBags)
end

-- Forever's bank is tabs: C_Bank.FetchPurchasedBankTabIDs (character 6..14,
-- account 15..23), the keyring at -1; the classic container ids as the
-- fallback when the call is missing.
local function BankTabs()
  local tabs = {}
  if C_Bank and C_Bank.FetchPurchasedBankTabIDs and Enum and Enum.BankType then
    for _, kind in ipairs({ Enum.BankType.Character, Enum.BankType.Account }) do
      if kind ~= nil then
        local ids = Safe(C_Bank.FetchPurchasedBankTabIDs, kind)
        for _, id in ipairs(type(ids) == "table" and ids or {}) do table.insert(tabs, id) end
      end
    end
  end
  if #tabs == 0 then
    local first = (NUM_BAG_SLOTS or 4) + 1
    table.insert(tabs, BANK_CONTAINER or -1)
    for bag = first, first + (NUM_BANKBAGSLOTS or 6) - 1 do table.insert(tabs, bag) end
    if Enum and Enum.BagIndex and Enum.BagIndex.Reagentbank then table.insert(tabs, Enum.BagIndex.Reagentbank) end
  end
  -- the keyring (-1 when the enum is missing, unless the bank's own -1 is listed already)
  local ring = (Enum and Enum.BagIndex and Enum.BagIndex.Keyring) or -1
  local listed = false
  for _, id in ipairs(tabs) do if id == ring then listed = true end end
  if not listed then table.insert(tabs, ring) end
  return tabs
end

function G.SnapshotBank()
  local bank = {}
  for _, bag in ipairs(BankTabs()) do ReadBags(bag, bag, bank) end
  me.inventory.bank = bank
  me.inventory.updated.bank = Now()
  G.Changed("inventory")
end

function G.SnapshotMailItems()
  local mail = {}
  for i = 1, (Safe(GetInboxNumItems) or 0) do
    for j = 1, (ATTACHMENTS_MAX_RECEIVE or 16) do
      local name, itemID, _, count = Safe(GetInboxItem, i, j)
      if name and itemID then mail[itemID] = (mail[itemID] or 0) + (count or 1) end
    end
  end
  me.inventory.mail = mail
  me.inventory.updated.mail = Now()
end

-- Bought at the house: it is his the moment he buys it, on its way by mail.
function G.MailBound(itemID, qty)
  if type(itemID) ~= "number" then return end
  me.inventory.mail[itemID] = (me.inventory.mail[itemID] or 0) + ((type(qty) == "number" and qty > 0) and qty or 1)
  G.Changed("inventory")
end

-- Durations this client offers (Auctionator's constants: 2 / 8 / 24 h here).
local function Durations()
  local D = Auctionator and Auctionator.Constants and Auctionator.Constants.Durations
  if type(D) == "table" and D.Short and D.Medium and D.Long then return { D.Short, D.Medium, D.Long } end
  return { 2, 8, 24 }
end

-- Posts the player made this visit, from the post hooks (exact duration,
-- deposit, link), waiting for their auction id on the owned list.
local pendingPosts = {}

-- Deposit: the client's own figure (item or commodity), else the estimate.
local function DepositFor(location, itemID, qty, index, dur, sellPrice)
  if C_AuctionHouse then
    if location and C_AuctionHouse.CalculateItemDeposit then
      local dep = Safe(C_AuctionHouse.CalculateItemDeposit, location, index, qty)
      if type(dep) == "number" and dep > 0 then return dep, nil end
    end
    if C_AuctionHouse.CalculateCommodityDeposit then
      local dep = Safe(C_AuctionHouse.CalculateCommodityDeposit, itemID, index, qty)
      if type(dep) == "number" and dep > 0 then return dep, nil end
    end
  end
  return L.PostDeposit(sellPrice, qty, dur, G.Rules()), true
end
G.Durations, G.DepositFor = Durations, DepositFor

-- C_AuctionHouse.PostItem(location, duration, quantity, bid, buyout) and
-- PostCommodity(location, duration, quantity, unitPrice), observed only.
local function OnPost(location, index, qty, a, b, commodity)
  -- the deposit leaves the purse next: a post, whatever lands first
  ctx.ahEvent, ctx.ahEventAt = "post", GetTime()
  qty = tonumber(qty) or 1
  local itemID = C_Item and C_Item.GetItemID and Safe(C_Item.GetItemID, location)
  local link = C_Item and C_Item.GetItemLink and Safe(C_Item.GetItemLink, location)
  itemID = itemID or ItemIDFromLink(link)
  if not itemID then return end
  local keys = link and KeysFromLink(link) or nil
  local dur = M.DurationHours(index, Durations())
  local bid, buyout, unit
  if commodity then
    unit = tonumber(a)
    buyout = unit and unit * qty or nil
  else
    bid, buyout = tonumber(a), tonumber(b)
    unit = (buyout and buyout > 0) and math.floor(buyout / qty) or nil
  end
  local dep, est = DepositFor(location, itemID, qty, index, dur, G.SellPrice(itemID))
  table.insert(pendingPosts, {
    item = itemID, key = (keys and keys[1]) or tostring(itemID), link = link, qty = qty, stack = qty,
    unit = unit, bid = bid, buyout = buyout, dur = dur, dep = dep, est = est, t = Now(),
    house = G.house == "blackwater" and "blackwater" or nil,
  })
  while #pendingPosts > 40 do table.remove(pendingPosts, 1) end
end

local function HookPosting()
  if not (C_AuctionHouse and hooksecurefunc) then return end
  if type(C_AuctionHouse.PostItem) == "function" then
    hooksecurefunc(C_AuctionHouse, "PostItem", function(location, duration, quantity, bid, buyout)
      Safe(OnPost, location, duration, quantity, bid, buyout, false)
    end)
  end
  if type(C_AuctionHouse.PostCommodity) == "function" then
    hooksecurefunc(C_AuctionHouse, "PostCommodity", function(location, duration, quantity, unitPrice)
      Safe(OnPost, location, duration, quantity, unitPrice, nil, true)
    end)
  end
  -- a real cancel is the player's call; AUCTION_CANCELED alone only says "gone"
  if type(C_AuctionHouse.CancelAuction) == "function" then
    hooksecurefunc(C_AuctionHouse, "CancelAuction", function(auctionID)
      if M.PostCancelled(me.posts, auctionID, Now()) then G.Changed("sales") end
    end)
  end
end

local function QueryOwned()
  if AHOpen() and C_AuctionHouse and C_AuctionHouse.QueryOwnedAuctions then
    Safe(C_AuctionHouse.QueryOwnedAuctions, {})
  end
end

-- The owned list: the stock of auctions, and every auction without a posts
-- row gets one (from its hooked post, else back-dated from its time left).
-- Cancels come from AUCTION_CANCELED and the cancelled mail, never from a
-- diff: a partial page or an expiry in the house would look the same.
function G.SnapshotAuctions()
  if not (C_AuctionHouse and C_AuctionHouse.GetNumOwnedAuctions) then return end
  if C_AuctionHouse.HasFullOwnedAuctionResults and Safe(C_AuctionHouse.HasFullOwnedAuctionResults) == false then
    if C_AuctionHouse.RequestMoreOwnedAuctions then Safe(C_AuctionHouse.RequestMoreOwnedAuctions) end
    return
  end
  local auctions = {}
  local owned = {} -- each live auction (the Sell page's undercuts), this session only
  local known = {}
  for _, p in ipairs(me.posts) do if p.id then known[p.id] = p end end
  local now = Now()
  for i = 1, (Safe(C_AuctionHouse.GetNumOwnedAuctions) or 0) do
    local info = Safe(C_AuctionHouse.GetOwnedAuctionInfo, i)
    if type(info) == "table" and info.itemKey and info.itemKey.itemID then
      local id = info.itemKey.itemID
      local qty = info.quantity or 1
      -- a commodity's buyout is already per unit; an item's is the lot
      local keyInfo = C_AuctionHouse.GetItemKeyInfo and Safe(C_AuctionHouse.GetItemKeyInfo, info.itemKey)
      local commodity = (keyInfo and keyInfo.isCommodity) or (keyInfo == nil and qty > 1)
      local unit = (info.buyoutAmount and info.buyoutAmount > 0) and (commodity and info.buyoutAmount or math.floor(info.buyoutAmount / qty)) or nil
      if info.status ~= 1 then
        local entry = auctions[id] or { n = 0 }
        entry.n = entry.n + qty
        if unit then entry.price = unit end
        auctions[id] = entry
        if info.auctionID then
          table.insert(owned, { id = info.auctionID, item = id, unit = unit, qty = qty, key = info.itemKey, left = info.timeLeftSeconds })
        end
      end
      if info.auctionID and known[info.auctionID] and info.status ~= 1 then
        M.PostRemaining(known[info.auctionID], qty) -- fewer than posted: the rest sold
      end
      if info.auctionID and not known[info.auctionID] then
        local pending, at = M.PendingMatch(pendingPosts, id, qty, unit)
        if pending then
          pending.id = info.auctionID
          table.remove(pendingPosts, at)
          M.PostRecord(me.posts, pending)
        elseif info.status ~= 1 then
          local dur = M.DurationFrom(info.timeLeftSeconds, Durations())
          local _, est = nil, true
          M.PostRecord(me.posts, {
            id = info.auctionID, item = id, key = tostring(id), qty = qty, stack = qty, unit = unit,
            bid = info.bidAmount, buyout = info.buyoutAmount, dur = dur,
            dep = L.PostDeposit(G.SellPrice(id), qty, dur, G.Rules()), est = est,
            t = M.BackDate(now, dur, info.timeLeftSeconds), approx = true,
          })
        end
      end
    end
  end
  -- (the Blackwater house's own list apart: his faction's auctions stay counted)
  if G.house == "blackwater" then
    me.inventory.bwAuctions = auctions
    me.inventory.updated.bwAuctions = now
  else
    me.inventory.auctions = auctions
    me.inventory.updated.auctions = now
  end
  G.owned = owned
  G.Changed("inventory")
  G.CheckPostCalls()
end

-- AUCTION_CANCELED(auctionID): on this client any auction leaving the
-- owned list (a sale, an expiry, a cancel). The post is "gone" until its
-- mail says what happened; a real cancel comes from the CancelAuction hook.
function G.AuctionCancelled(auctionID)
  local post = M.PostGone(me.posts, auctionID, Now())
  if post and post.item then
    -- its units leave the stock now (the house it was posted at); the owned list is asked again shortly
    local bw = post.house == "blackwater" or (post.house == nil and G.house == "blackwater")
    local inv = bw and me.inventory.bwAuctions or me.inventory.auctions
    local entry = inv and inv[post.item]
    if entry then
      entry.n = math.max(0, (entry.n or 0) - math.max(0, (post.qty or 1) - (post.soldQty or 0)))
      if entry.n == 0 then inv[post.item] = nil end
    end
    C_Timer.After(0.5, QueryOwned)
  end
  return post ~= nil
end

-- Units of an item held anywhere on the account (bags, bank, mail, auctions).
function G.Holdings(itemID)
  local total = 0
  for _, rec in pairs(db.chars) do
    total = total + L.Holdings(rec.inventory, itemID)
  end
  return total
end

-- What he can lay hands on: bags, bank and mail of every character (not
-- what sits on the house).
function G.Reachable(itemID)
  local total = 0
  for _, rec in pairs(db.chars) do
    total = total + L.Holdings(rec.inventory, itemID, true)
  end
  return total
end

-- A merchant's real unit price from his own visits (the newest capture).
-- (the Buy page asks per deal: every merchant is read once per change, G.Changed drops it)
function G.MerchantCost(itemID)
  if not merchantCosts then
    local costs, at = {}, {}
    for _, merchant in pairs(db.merchants) do
      for id, entry in pairs(merchant.items or {}) do
        if type(entry) == "table" and entry.cost and (at[id] == nil or (merchant.seen or 0) > at[id]) then
          costs[id], at[id] = entry.cost, merchant.seen or 0
        end
      end
    end
    merchantCosts = costs
  end
  return merchantCosts[itemID]
end
P.env.vendorCost = function(itemID) return G.MerchantCost(itemID) end

---------------------------------------------------------------------------
-- Professions, zones, trainers (this character)
---------------------------------------------------------------------------

function G.SnapshotCharacter()
  me.level = Safe(UnitLevel, "player") or me.level
  me.gold = GetMoney()
  if type(GetProfessions) == "function" and type(GetProfessionInfo) == "function" then
    -- five slots by position: two primaries, First Aid, fishing, cooking; a
    -- missing one leaves a nil gap (KorwinEconomy's reading, MIT)
    local slots = { Safe(GetProfessions) }
    for i = 1, 5 do
      local index = Plain(slots[i])
      if type(index) == "number" then
        local name, _, skill, max = Safe(GetProfessionInfo, index)
        if name then me.professions[name] = { skill = skill, max = max, t = Now() } end
      end
    end
  elseif type(GetNumSkillLines) == "function" and type(GetSkillLineInfo) == "function" then
    for i = 1, (Safe(GetNumSkillLines) or 0) do
      local name, isHeader, _, skill, _, _, max = Safe(GetSkillLineInfo, i)
      if name and not isHeader and type(max) == "number" and max > 0 and max <= 375 and me.recipes[name] then
        me.professions[name] = { skill = skill, max = max, t = Now() }
      end
    end
  end
  local map = C_Map and C_Map.GetBestMapForUnit and Safe(C_Map.GetBestMapForUnit, "player")
  if map then
    me.zone = map
    me.zones[map] = Now()
  end
end

-- Trainer services: what the player could learn, with cost and skill needed.
function G.CaptureTrainer()
  if not (GetNumTrainerServices and GetTrainerServiceInfo) then return end
  local npcID = L.NpcID(Safe(UnitGUID, "npc"))
  if not npcID then return end
  local services = {}
  for i = 1, (Safe(GetNumTrainerServices) or 0) do
    local name, kind = Safe(GetTrainerServiceInfo, i)
    if name and kind ~= "header" then
      local cost = Safe(GetTrainerServiceCost, i)
      local skillName, skillLevel = Safe(GetTrainerServiceSkillReq, i)
      local link = GetTrainerServiceItemLink and Safe(GetTrainerServiceItemLink, i)
      services[name] = { kind = kind, cost = cost, skill = skillName, level = skillLevel, item = ItemIDFromLink(link) }
    end
  end
  if next(services) then
    me.trainers[npcID] = { name = Safe(UnitName, "npc"), map = me.zone, seen = Now(), services = services }
    G.Changed("recipes")
  end
end

---------------------------------------------------------------------------
-- Own sales: the system line and the seller invoice in the mail
---------------------------------------------------------------------------

local soldPattern = L.Pattern(type(ERR_AUCTION_SOLD_S) == "string" and ERR_AUCTION_SOLD_S or "A buyer has been found for your auction of %s.")
local expiredPattern = L.Pattern(type(AUCTION_EXPIRED_MAIL_SUBJECT) == "string" and AUCTION_EXPIRED_MAIL_SUBJECT or "Auction expired: %s")
local removedPattern = L.Pattern(type(AUCTION_REMOVED_MAIL_SUBJECT) == "string" and AUCTION_REMOVED_MAIL_SUBJECT or "Auction cancelled: %s (%d)")
local outbidPattern = L.Pattern(type(AUCTION_OUTBID_MAIL_SUBJECT) == "string" and AUCTION_OUTBID_MAIL_SUBJECT or "Outbid on %s")
local soldMailPattern = L.Pattern(type(AUCTION_SOLD_MAIL_SUBJECT) == "string" and AUCTION_SOLD_MAIL_SUBJECT or "Auction successful: %s")

local function SaleEntry(itemID, name)
  local entry = db.sales[itemID]
  if type(entry) ~= "table" then
    entry = { c = 0, m = 0 }
    db.sales[itemID] = entry
  end
  entry.name = name or entry.name
  return entry
end

-- The item an auction name stands for: own auctions and bags first.
local function ResolveName(name)
  if type(name) ~= "string" then return nil end
  local id = db.salesByName[name]
  if id then return id end
  local function look(map)
    for itemID in pairs(map or {}) do
      if G.Item(itemID) == name then db.salesByName[name] = itemID; return itemID end
    end
  end
  for _, rec in pairs(db.chars) do
    local found = look(rec.inventory and rec.inventory.auctions) or look(rec.inventory and rec.inventory.bags)
    if found then return found end
  end
  for itemID, entry in pairs(db.sales) do
    if entry.name == name then db.salesByName[name] = itemID; return itemID end
  end
  return nil
end

local function OnSystemMessage(text)
  local name = soldPattern and type(text) == "string" and text:match(soldPattern)
  if not name then return end
  local itemID = ResolveName(name)
  if not itemID then return end
  local entry = SaleEntry(itemID, name)
  entry.c = (entry.c or 0) + 1
  entry.last = Now()
  if G.OnSale then Safe(G.OnSale, itemID, name) end
  G.Changed("sales")
end

-- The inbox, cached by index at MAIL_INBOX_UPDATE (header, invoice, first
-- item), skipping mails still loading, and read again the moment a take is
-- asked for (`taking`: the indices shift once it is gone). A mail is counted
-- once: when it is consumed (CLOSE_INBOX_ITEM). No dedupe keys.
local mailCache = {}
local taking -- { index, mail }: the mail a hooked take was called on
-- Exact incomes (auction mails, quest rewards) and their purse deltas meet
-- in either order: whichever comes first waits in its ledger (MoneyLog).
local skips = {}   -- exact income written; its purse delta is skipped
local settled = {} -- purse delta written at the mailbox; its exact figure replaces it
local takenMoney = {} -- money mails taken (amount, auction = a sale): names the purse delta's category
local lastClosed -- { index, at }: the last CLOSE_INBOX_ITEM, so a repeat for the same index is not a second mail
local function Invoice(index)
  local r = { pcall(GetInboxInvoiceInfo, index) }
  if not r[1] then return nil end
  -- invoiceType, itemName, playerName, bid, buyout, deposit, consignment, ..., count (11th)
  return r[2], r[3], r[4], r[5], r[6], r[7], r[8], r[12]
end

-- One mail as the ledger reads it, nil while it is still loading.
local function ReadMail(i)
  local _, _, sender, subject, money, cod = Safe(GetInboxHeaderInfo, i)
  if type(subject) ~= "string" or subject == (RETRIEVING_DATA or "Retrieving data") then return nil end
  local invoiceType, itemName, player, bid, buyout, deposit, consignment, count = Invoice(i)
  local _, itemID, _, itemCount = Safe(GetInboxItem, i, 1)
  return { sender = sender, subject = subject, money = money, cod = cod, invoiceType = invoiceType, itemName = itemName,
    player = player, bid = bid, buyout = buyout, deposit = deposit, consignment = consignment, count = count,
    itemID = itemID, itemCount = itemCount }
end

function G.CacheInbox()
  mailCache = {}
  for i = 1, (Safe(GetInboxNumItems) or 0) do
    mailCache[i] = ReadMail(i)
  end
end

-- TakeInboxMoney / TakeInboxItem / AutoLootMailItem(index): the mail as it
-- is now, before the take shifts the inbox.
local function OnTake(index)
  index = tonumber(index)
  if not index then return end
  local m = ReadMail(index) or mailCache[index]
  if m then
    taking = { index = index, mail = m }
    -- a COD: the item's price leaves the purse at the take
    if type(m.cod) == "number" and m.cod > 0 then ctx.cod, ctx.codAt = m.cod, GetTime() end
  end
end

-- One consumed mail: a sale, a purchase, an expiry or a cancel.
local function ConsumeMail(m)
  local now = Now()
  -- an invoice the client had not loaded yet: the subject still says it is a sale
  if m.invoiceType == nil and type(m.subject) == "string" and soldMailPattern and type(m.money) == "number" and m.money > 0 then
    local soldName = m.subject:match(soldMailPattern)
    if soldName then
      m.invoiceType, m.itemName, m.bid, m.buyout = "seller", soldName, m.money, 0
      m.deposit, m.consignment = 0, 0
    end
  end
  if m.invoiceType == "seller" and m.itemName then
    local sale = M.SaleFromInvoice(m.bid, m.buyout, m.deposit, m.consignment, m.count, m.money)
    local itemID = m.itemID or ResolveName(m.itemName)
    -- the cut the house took, in percent (5 at his faction's, 15 at Blackwater): which house sold it
    local cutPct = (sale.gross > 0 and sale.cut > 0) and math.floor(sale.cut * 100 / sale.gross + 0.5) or nil
    if cutPct then db.houses.cuts[cutPct] = (db.houses.cuts[cutPct] or 0) + 1 end
    if sale.moneyIn > 0 then
      local store, day = G.MoneyStore(), M.Day(now)
      -- its purse delta, when it settled first, comes back out
      local taken, parts = M.LedgerTake(settled, sale.moneyIn, GetTime())
      for _, part in ipairs(parts) do M.Unrecord(store, part.day, "in", part.cat, part.amount) end
      -- exact income: the net, the deposit back off the deposits spent
      M.Record(store, day, "in", "ah", sale.net)
      local left = M.Refund(store, day, "deposit", sale.refund)
      if left > 0 then M.Record(store, day, "in", "ah", left) end -- a deposit the ledger never saw spent
      if sale.moneyIn > taken then
        -- the purse delta is still to come: it skips this, and the take's note on it is spent
        M.LedgerAdd(skips, sale.moneyIn - taken, GetTime(), { window = M.MAIL_WINDOW })
        M.LedgerTake(takenMoney, sale.moneyIn - taken, GetTime())
      end
      G.Changed("money")
    end
    if itemID then
      local entry = SaleEntry(itemID, m.itemName)
      entry.m = (entry.m or 0) + 1
      entry.last = now
      if sale.gross > 0 then entry.price = sale.gross end
      M.FlipSold(db.money.flips, itemID, sale.gross)
      G.LinkSale(itemID, sale.gross, sale.count, sale.net)
      -- a commodity sells in parts: the post closes when every unit is gone
      local basis = CAP.LotConsume(db.lots, itemID, sale.count)
      M.PostSale(me.posts, itemID, sale.count, now, { got = sale.gross, net = sale.net, dep = sale.refund, est = nil, unit = sale.unit, basis = basis > 0 and basis or nil, cutPct = cutPct })
    end
    return true
  elseif m.invoiceType == "buyer" and m.itemName then
    -- a purchase by mail: the exact cost and units of the buy call
    local buy = M.BuyFromInvoice(m.bid, m.buyout, m.count)
    local itemID = m.itemID or ResolveName(m.itemName)
    if itemID and buy.cost > 0 then G.LinkBuy(itemID, buy.cost, buy.count) end
    return true
  elseif type(m.subject) == "string" and outbidPattern and m.subject:match(outbidPattern) then
    -- the bid back: it nets against the bid, never income
    if type(m.money) == "number" and m.money > 0 then
      local store, day = G.MoneyStore(), M.Day(now)
      local taken, parts = M.LedgerTake(settled, m.money, GetTime())
      for _, part in ipairs(parts) do M.Unrecord(store, part.day, "in", part.cat, part.amount) end
      local left = M.Refund(store, day, "ahbuy", m.money)
      if left > 0 then M.Record(store, day, "in", "mail", left) end
      if m.money > taken then
        M.LedgerAdd(skips, m.money - taken, GetTime(), { window = M.MAIL_WINDOW })
        M.LedgerTake(takenMoney, m.money - taken, GetTime())
      end
      G.Changed("money")
    end
    return true
  elseif type(m.subject) == "string" then
    local name = expiredPattern and m.subject:match(expiredPattern)
    if name then
      local itemID = m.itemID or ResolveName(name)
      local post = itemID and M.PostExpire(me.posts, itemID, now, m.itemCount)
      if post and type(post.dep) == "number" and post.dep > 0 then
        -- the deposit was spent at the post; it moves from deposits to deposits lost
        M.DepositLost(G.MoneyStore(), M.Day(now), post.dep)
        G.Changed("money")
      end
      if itemID then G.LinkPostEnd(itemID, "expired", m.itemCount) end
      return true
    end
    local cancelledName = removedPattern and m.subject:match(removedPattern)
    if cancelledName then
      local itemID = m.itemID or ResolveName(cancelledName)
      if itemID then
        M.CancelMailMatch(me.posts, itemID, now, m.itemCount)
        G.LinkPostEnd(itemID, "cancelled", m.itemCount)
      end
      return true
    end
  end
  return false
end

function G.MailClosed(index)
  local m
  if taking and taking.index == index then
    m = taking.mail
  elseif not (lastClosed and lastClosed.index == index and (GetTime() - lastClosed.at) < 1) then
    -- no take of our own: the cached mail, unless this index closed a moment
    -- ago (the client repeating itself; the cache may already hold the next mail)
    m = mailCache[index]
  end
  taking = nil
  lastClosed = { index = index, at = GetTime() }
  mailCache = {} -- indices shift; the next MAIL_INBOX_UPDATE refills
  if m and ConsumeMail(m) then G.Changed("sales") end
end

-- A buyer invoice: the exact cost of a buy call's units (replaces the
-- purse-drop estimate) and the flips' cost basis.
-- Units lotted at the purchase wait for their invoice (db.buyLots, two days):
-- the invoice then adds no second lot. Returns how many of qty were waiting.
local BUY_LOT_WAIT = 2 * 86400
local function LottedAtPurchase(itemID, qty)
  local w = db.buyLots[itemID]
  if type(w) ~= "table" or (Now() - (w.t or 0)) > BUY_LOT_WAIT then db.buyLots[itemID] = nil return 0 end
  local used = math.min(w.n or 0, qty)
  w.n = (w.n or 0) - used
  if w.n <= 0 then db.buyLots[itemID] = nil end
  return used
end

function G.LinkBuy(itemID, cost, qty)
  M.FlipBought(db.money.flips, itemID, cost)
  local newest, newestT
  for callId, o in pairs(db.calls) do
    -- (a call whose units all have their invoice is not this one's)
    if type(o) == "table" and o.state == "done" and o.id == itemID and o.from == nil and not o.sold and type(o.paid) == "number"
        and (o.qtyExact or 0) < (o.qty or 1) then
      local t = o.done or o.t or 0
      if newestT == nil or t > newestT then newest, newestT = o, t end
    end
  end
  if newest then
    newest.paidExact = (newest.paidExact or 0) + cost
    newest.paid = newest.paidExact
    newest.qtyExact = (newest.qtyExact or 0) + (qty or 1)
    if (newest.qty or 0) < newest.qtyExact then newest.qty = newest.qtyExact end
    LottedAtPurchase(itemID, qty or 1)
    G.Changed("calls")
  else
    G.CompleteBuy(itemID, qty, cost, true)
  end
end

-- A purchase of `qty` units for `paid`: the open buy call for the item is
-- done (or its figures grow). exact: from a buyer invoice.
function G.CompleteBuy(itemID, qty, paid, exact)
  if type(itemID) ~= "number" then return nil end
  qty = (type(qty) == "number" and qty > 0) and qty or 1
  -- the lot: at the purchase (then remembered), or from the invoice for what the purchase did not lot
  local function AddLot()
    if not (type(paid) == "number" and paid > 0) then return end
    if exact then
      local rest = qty - LottedAtPurchase(itemID, qty)
      if rest > 0 then CAP.LotAdd(db.lots, itemID, rest, math.floor(paid * rest / qty + 0.5), Now()) end
    else
      CAP.LotAdd(db.lots, itemID, qty, paid, Now())
      local w = type(db.buyLots[itemID]) == "table" and db.buyLots[itemID] or { n = 0 }
      w.n, w.t = (w.n or 0) + qty, Now()
      db.buyLots[itemID] = w
    end
  end
  local mine = G.Calls()
  for _, call in ipairs(mine) do
    if call.key == "buy" and call.id == itemID then
      local o = type(db.calls[call.call]) == "table" and db.calls[call.call] or {}
      local extra = { id = itemID, qty = (o.qty or 0) + qty }
      if type(paid) == "number" and paid > 0 then
        if exact then
          o.paidExact = (o.paidExact or 0) + paid
          extra.paidExact, extra.paid = o.paidExact, o.paidExact
        else
          extra.paid = o.paidExact or ((o.paid or 0) + paid)
        end
      end
      G.SetCallState(call.call, "done", extra)
      AddLot()
      return call
    end
  end
  AddLot()
  return nil
end

-- Sell-through over every character's posts.
function G.PostStats()
  local all = {}
  for _, rec in pairs(db.chars) do
    for _, p in ipairs(rec.posts or {}) do table.insert(all, p) end
  end
  return M.PostStats(all)
end

-- Expiries of an item over every character's posts, the last 14 days.
function G.Expiries(itemID)
  local n = 0
  for _, rec in pairs(db.chars) do n = n + M.Expiries(rec.posts, itemID, Now(), 14) end
  return n
end

-- The best sale since `fromTime` (the session's start by default), any character.
function G.BestSale(fromTime)
  local best
  for _, rec in pairs(db.chars) do
    local b = M.BestSale(rec.posts, fromTime or session.start)
    if b and (best == nil or b.net > best.net) then best = b end
  end
  return best
end

-- Wins in a row over the calls.
function G.Streak()
  return L.Streak(db.calls)
end

-- What the account's stock would fetch at the house: every item he holds
-- (bags, bank, mail, auctions, every character) that sells, at its realised
-- anchor, else its level, else the usual, after the cut. Kept items and his
-- tools never count. Returns copper, items.
function G.StockWorth()
  local held = {}
  for _, rec in pairs(db.chars) do
    local inv = rec.inventory
    if type(inv) == "table" then
      for _, place in ipairs({ "bags", "bank", "mail" }) do
        for itemID, n in pairs(inv[place] or {}) do
          if type(n) == "number" then held[itemID] = (held[itemID] or 0) + n end
        end
      end
      for itemID, a in pairs(inv.auctions or {}) do
        if type(a) == "table" and type(a.n) == "number" then held[itemID] = (held[itemID] or 0) + a.n end
      end
    end
  end
  return L.StockWorth(held, function(itemID)
    local p = P.Price(itemID)
    if not p then return nil end
    return { value = p.anchor or p.level or p.ah, sells = (p.speed ~= "dead") and p.sells or nil, keep = G.KeepReason(itemID) ~= nil }
  end)
end

---------------------------------------------------------------------------
-- Merchants: capture, badges, the vendor marks API
---------------------------------------------------------------------------

-- The 9th return: true for a slot he cannot buy with gold (not purchasable,
-- extended cost, a currency or a spell): never a cost, a flip or a badge
-- (KorwinEconomy's MerchantSlot filters, MIT, Copyright (c) 2026 handmade0octopus).
local function MerchantItemInfo(index)
  if C_MerchantFrame and C_MerchantFrame.GetItemInfo then
    local info = Safe(C_MerchantFrame.GetItemInfo, index)
    if type(info) == "table" then
      local unbuyable = Plain(info.isPurchasable) == false or Plain(info.hasExtendedCost) == true
        or Plain(info.currencyID) ~= nil or Plain(info.spellID) ~= nil
      return info.name, info.texture, info.price, info.stackCount, info.numAvailable, info.isPurchasable, info.isUsable, info.hasExtendedCost, unbuyable
    end
    return nil
  end
  local name, texture, price, stack, numAvailable, purchasable, usable, extended = Safe(GetMerchantItemInfo, index)
  return name, texture, price, stack, numAvailable, purchasable, usable, extended, purchasable == false or extended == true
end

local merchantTimer
function G.CaptureMerchant()
  merchantTimer = nil
  local npcID = L.NpcID(Safe(UnitGUID, "npc"))
  if not npcID then return end
  local entry = db.merchants[npcID]
  if type(entry) ~= "table" then
    entry = { items = {} }
    db.merchants[npcID] = entry
  end
  entry.name = Safe(UnitName, "npc") or entry.name
  entry.seen = Now()
  local map = C_Map and C_Map.GetBestMapForUnit and Safe(C_Map.GetBestMapForUnit, "player")
  if map then
    entry.map = map
    local pos = C_Map.GetPlayerMapPosition and Safe(C_Map.GetPlayerMapPosition, map, "player")
    if pos and pos.GetXY then
      local x, y = pos:GetXY()
      if x and y then entry.x, entry.y = math.floor(x * 1000) / 1000, math.floor(y * 1000) / 1000 end
    end
  end
  local items = {}
  for i = 1, (Safe(GetMerchantNumItems) or 0) do
    local itemID = Safe(GetMerchantItemID, i)
    local _, _, price, stack, numAvailable, _, _, extended, unbuyable = MerchantItemInfo(i)
    if itemID and type(price) == "number" and price > 0 and not extended and not unbuyable then
      stack = (type(stack) == "number" and stack > 0) and stack or 1
      items[itemID] = {
        cost = math.floor(price / stack), stack = stack,
        limited = (type(numAvailable) == "number" and numAvailable >= 0) and numAvailable or nil,
      }
    end
  end
  if next(items) then entry.items = items end
  db.visited[npcID] = Now()
  G.Changed("merchants")
  G.UpdateMerchantBadges()
end

local function CaptureMerchantSoon()
  if merchantTimer then return end
  merchantTimer = true
  C_Timer.After(0.3, G.CaptureMerchant)
end

local function LiveMark(npcID)
  local merchant = db.merchants[npcID]
  if type(merchant) ~= "table" then return nil end
  local items = L.MerchantItems(merchant, P.Price, function(id) return G.Item(id) end, {
    nobuy = G.NoBuy,
    held = function(id) return (me.inventory.bags[id] or 0) + ((me.inventory.auctions[id] and me.inventory.auctions[id].n) or 0) end,
  })
  return L.VendorMark(items, G.Rules())
end

-- Public: TenMinuteGoblin.VendorMark(npcID) -> nil | { gain, items, why }
function G.VendorMark(npcID)
  npcID = tonumber(npcID)
  if not npcID or not db then return nil end
  local visited = db.visited[npcID]
  if visited and (Now() - visited) < L.DAY then return nil end
  local cached = markCache[npcID]
  if cached ~= nil then return cached or nil end
  local mark = G.ComputeVendorMark(npcID)
  markCache[npcID] = mark or false
  return mark
end

function G.ComputeVendorMark(npcID)
  local data = P.Data()
  local source = P.Source()
  local vendors = data and data.vendors
  local given = vendors and (vendors[npcID] or vendors[tostring(npcID)])
  given = type(given) == "table" and given or nil
  local rules = G.Rules()
  local function FromData()
    if not given or not L.InMode(given.tier, G.Mode()) then return nil end
    if type(given.gain) ~= "number" or given.gain < rules.merchantMinGain then return nil end
    local n = type(given.items) == "table" and #given.items or 0
    local why = given.why
    if not why and n > 0 then
      why = G.Item(given.items[1]) or "Items"
      if n > 1 then why = why .. " +" .. (n - 1) end
    end
    return { gain = given.gain, items = n, why = why or "Resell" }
  end
  if source == "data" then
    return FromData() or LiveMark(npcID)
  end
  local live = LiveMark(npcID)
  if live then return { gain = live.gain, items = live.items, why = live.why } end
  return FromData()
end

function G.OnMarksChanged(fn)
  if type(fn) == "function" then table.insert(marksListeners, fn) end
end

function G.ZoneName(map)
  local info = map and C_Map and C_Map.GetMapInfo and Safe(C_Map.GetMapInfo, map)
  return info and info.name or ""
end

-- The Visit list: saved merchants worth a trip, those visited today last.
function G.VisitList()
  local list = {}
  for npcID, merchant in pairs(db.merchants) do
    local mark = G.VendorMark(npcID)
    if mark then
      local visited = db.visited[npcID]
      table.insert(list, {
        npcID = npcID, name = merchant.name or ("#" .. npcID), zone = G.ZoneName(merchant.map),
        gain = mark.gain, items = mark.items, why = mark.why, map = merchant.map, x = merchant.x, y = merchant.y,
        done = visited ~= nil and visited > Now() - L.DAY,
      })
    end
  end
  table.sort(list, function(a, b)
    if (a.done or false) ~= (b.done or false) then return not a.done end
    return a.gain > b.gain
  end)
  return list
end

function G.MarkVisited(npcID, done)
  db.visited[npcID] = done and Now() or nil
  G.Changed("merchants")
end

-- Badges: a coin and the gain on merchant item buttons worth buying.
local badges = {}
local function Badge(button)
  local badge = badges[button]
  if badge then return badge end
  badge = {}
  badge.icon = button:CreateTexture(nil, "OVERLAY", nil, 7)
  badge.icon:SetSize(16, 16)
  badge.icon:SetPoint("TOPRIGHT", 2, 2)
  badge.icon:SetTexture("Interface\\MoneyFrame\\UI-GoldIcon")
  badge.text = button:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
  badge.text:SetPoint("BOTTOMRIGHT", 0, 1)
  badge.text:SetTextColor(0.45, 0.9, 0.5)
  badges[button] = badge
  return badge
end

function G.UpdateMerchantBadges()
  if not (MerchantFrame and MerchantFrame:IsShown()) then return end
  local perPage = MERCHANT_ITEMS_PER_PAGE or 10
  local page = (MerchantFrame.page or 1) - 1
  local rules = G.Rules()
  for i = 1, perPage do
    local button = _G["MerchantItem" .. i .. "ItemButton"]
    if button then
      local index = page * perPage + i
      local itemID = MerchantFrame.selectedTab ~= 2 and Safe(GetMerchantItemID, index)
      local shown = false
      if itemID then
        local _, _, price, stack, numAvailable, _, _, extended, unbuyable = MerchantItemInfo(index)
        if type(price) == "number" and price > 0 and not extended and not unbuyable then
          stack = (type(stack) == "number" and stack > 0) and stack or 1
          local p = P.Price(itemID)
          local flip = p and L.MerchantFlip({
            cost = price / stack, usual = p.ah, sells = p.sells, sellPrice = p.sellPrice,
            stock = (type(numAvailable) == "number" and numAvailable >= 0) and numAvailable or nil,
          }, rules)
          if flip then
            local badge = Badge(button)
            badge.text:SetText(L.Gain(flip.gain))
            badge.icon:Show(); badge.text:Show()
            shown = true
          end
        end
      end
      if not shown and badges[button] then
        badges[button].icon:Hide(); badges[button].text:Hide()
      end
    end
  end
end

---------------------------------------------------------------------------
-- Recipes: the Craft page capture (modern C_TradeSkillUI, classic fallback)
---------------------------------------------------------------------------

local function Profession()
  if C_TradeSkillUI and C_TradeSkillUI.GetBaseProfessionInfo then
    local info = Safe(C_TradeSkillUI.GetBaseProfessionInfo)
    local name = type(info) == "table" and Plain(info.professionName) or nil
    if type(name) == "string" and name ~= "" then
      return name, Plain(info.skillLevel), Plain(info.maxSkillLevel)
    end
  end
  if GetTradeSkillLine then
    local name, skill, max = Safe(GetTradeSkillLine)
    if type(name) == "string" and name ~= "UNKNOWN" and name ~= "" then return name, skill, max end
  end
  return nil
end
G.TradeSkillName = Profession -- (the profession window's line, Craft.lua)

-- Someone else's list (a linked, guild or NPC profession): never stored as
-- his. A flag can come back as a secret value, which cannot even be tested
-- for truth, so the whole test runs under pcall and an unreadable flag
-- counts as someone else's (KorwinEconomy's IsOwnList, MIT, Copyright (c)
-- 2026 handmade0octopus).
local function OthersSkill()
  local T = C_TradeSkillUI
  if not T then return false end
  local ok, others = pcall(function()
    for _, name in ipairs({ "IsTradeSkillLinked", "IsTradeSkillGuild", "IsNPCCrafting" }) do
      if type(T[name]) == "function" then
        local okFlag, flag = pcall(T[name])
        if okFlag then
          if type(issecretvalue) == "function" and issecretvalue(flag) then return true end -- not provably his
          if flag then return true end
        end
      end
    end
    return false
  end)
  return (not ok) or others
end

-- The client rebuilds the open list in bursts.
local function ListChanging()
  local T = C_TradeSkillUI
  if not (T and T.IsDataSourceChanging) then return false end
  local ok, changing = pcall(T.IsDataSourceChanging)
  return ok and Plain(changing) == true
end

local function Num(v)
  v = Plain(v)
  return type(v) == "number" and v or nil
end

-- One learned recipe of the open list, or nil. Every alternative of a slot
-- is kept (alt), so the Craft page prices the cheapest.
local function ModernRecipe(T, recipeID, basic, skillNow)
  local info = T.GetRecipeInfo and Safe(T.GetRecipeInfo, recipeID)
  if type(info) ~= "table" or Plain(info.learned) ~= true then return nil end
  -- a gathering entry (Herbalism, Fishing) or a dummy is no craft
  if Plain(info.isDummyRecipe) == true or Plain(info.isGatheringRecipe) == true then return nil end
  local schematic = Safe(T.GetRecipeSchematic, recipeID, false)
  if type(schematic) ~= "table" or not Num(schematic.outputItemID) then return nil end
  local reagents = {}
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    if (basic == nil or slot.reagentType == basic) and type(slot.reagents) == "table" then
      local ids = {}
      for _, reagent in ipairs(slot.reagents) do
        local id = Num(reagent.itemID)
        if id then table.insert(ids, id) end
      end
      if ids[1] then
        local entry = { id = ids[1], q = Num(slot.quantityRequired) or 1 }
        if #ids > 1 then entry.alt = { unpack(ids, 2) } end
        table.insert(reagents, entry)
      end
    end
  end
  -- still teaching: orange or yellow in the list (Enum.TradeskillRelativeDifficulty Optimal 0 / Medium 1)
  local diff = Num(info.relativeDifficulty)
  local enum = Enum and Enum.TradeskillRelativeDifficulty
  local teaching = diff ~= nil and (diff == (enum and enum.Optimal or 0) or diff == (enum and enum.Medium or 1))
  local cooldown, isDay, _, maxCharges = nil, nil, nil, nil
  if T.GetRecipeCooldown then cooldown, isDay, _, maxCharges = Safe(T.GetRecipeCooldown, recipeID) end
  cooldown = Num(cooldown)
  return {
    name = Plain(info.name) or schematic.name, out = Num(schematic.outputItemID), icon = Plain(info.icon) or schematic.icon,
    n = Num(schematic.quantityMin) or 1, r = reagents, t = Now(), skill = teaching or nil,
    diff = diff, at = skillNow, cd = (cooldown and cooldown > 0) and cooldown or nil,
    cdr = (Plain(isDay) == true or (Num(maxCharges) or 0) > 0) or nil,
    -- the grey level, if this client tells (the retail field; none seen on Forever yet)
    grey = Num(info.maxTrivialLevel),
  }
end

local function CaptureModern(book, skillNow)
  local T = C_TradeSkillUI
  if not (T and T.GetAllRecipeIDs and T.GetRecipeSchematic) then return false end
  local ids = Safe(T.GetAllRecipeIDs)
  if type(ids) ~= "table" then return false end
  local basic = Enum and Enum.CraftingReagentType and Enum.CraftingReagentType.Basic
  local any = false
  for _, recipeID in ipairs(ids) do
    local recipe = Safe(ModernRecipe, T, recipeID, basic, skillNow) -- one odd recipe never stops the rest
    if recipe then
      book[tostring(recipeID)] = recipe
      any = true
    end
  end
  return any
end

local CLASSIC_DIFF = { optimal = 0, medium = 1, easy = 2, trivial = 3 }
local function CaptureClassic(book, skillNow)
  if not (GetNumTradeSkills and GetTradeSkillInfo and GetTradeSkillItemLink) then return false end
  local any = false
  for i = 1, (Safe(GetNumTradeSkills) or 0) do
    local name, kind = Safe(GetTradeSkillInfo, i)
    if name and kind ~= "header" and kind ~= "subheader" then
      local out = ItemIDFromLink(Safe(GetTradeSkillItemLink, i))
      if out then
        local reagents = {}
        for j = 1, (Safe(GetTradeSkillNumReagents, i) or 0) do
          local _, _, count = Safe(GetTradeSkillReagentInfo, i, j)
          local id = ItemIDFromLink(Safe(GetTradeSkillReagentItemLink, i, j))
          if id then table.insert(reagents, { id = id, q = count or 1 }) end
        end
        local cooldown = GetTradeSkillCooldown and Num(Safe(GetTradeSkillCooldown, i))
        book["n:" .. name] = { name = name, out = out, n = Safe(GetTradeSkillNumMade, i) or 1, r = reagents, t = Now(),
          icon = Safe(GetTradeSkillIcon, i), skill = (kind == "optimal" or kind == "medium") or nil,
          diff = CLASSIC_DIFF[kind], at = skillNow, cd = (cooldown and cooldown > 0) and cooldown or nil }
        any = true
      end
    end
  end
  return any
end

function G.CaptureRecipes()
  if OthersSkill() then return end
  local profession, skill, max = Profession()
  if not profession then return end
  local book = {}
  if not CaptureModern(book, skill) and not CaptureClassic(book, skill) then return end
  if next(book) then -- an empty list is never stored: the data has not come yet
    me.recipes[profession] = book
    me.professions[profession] = { skill = skill, max = max, t = Now() }
    G.Changed("recipes")
  end
end

-- Read once the list has settled: 0.8 s after the last event, then again
-- while the client says it is still rebuilding (10 tries); only the last
-- request reads (KorwinEconomy's ReadOpenProfessionSoon, MIT).
local readToken = 0
local function CaptureRecipesSoon()
  readToken = readToken + 1
  local token = readToken
  local function Read(attempt)
    if token ~= readToken then return end
    if ListChanging() and attempt < 10 then
      C_Timer.After(0.8, function() Read(attempt + 1) end)
      return
    end
    Safe(G.CaptureRecipes)
  end
  C_Timer.After(0.8, function() Read(1) end)
end

-- Disenchanting (Disenchant.lua): the best Enchanting skill on the account,
-- nil when nobody there enchants.
function G.EnchantSkill()
  local best
  for _, rec in pairs(db.chars) do
    local prof = rec.professions and rec.professions.Enchanting
    local skill = prof and tonumber(prof.skill) or ((rec.recipes and rec.recipes.Enchanting) and 1 or nil)
    if skill and (best == nil or skill > best) then best = skill end
  end
  return best
end

-- One item disenchanted, on average, its materials sold at their usual
-- after the cut; nil unless an enchanter on the account can break it.
local function DEPrice(id)
  local p = P.Price(id)
  return p and (p.anchor or p.level or p.ah) or nil
end
function G.DEValue(itemID)
  local skill = G.EnchantSkill()
  if not skill or type(itemID) ~= "number" then return nil end
  local name, _, quality, itemLevel, _, _, _, _, _, _, _, classID = Safe(itemInfo, itemID)
  if not name then return nil end
  local outcomes = G.Disenchant.Outcomes(classID, quality, itemLevel)
  if not outcomes then return nil end
  local need = G.Disenchant.SkillNeeded(itemLevel)
  if need and skill < need then return nil end
  return (G.Disenchant.Value(outcomes, DEPrice, L.AH_CUT))
end

-- Craft rows over every character's recipes: { profession, who, name, icon,
-- out, n, cost, sells, profit, signal, incomplete, sellsLevel, recipe, crafts
-- (the batch: what the house takes in three days), mats, picks, via, cd }.
function G.LedgerRows(profession)
  local rows = {}
  local rules = G.Rules()
  local now = Now()
  for key, rec in pairs(db.chars) do
    for prof, book in pairs(rec.recipes or {}) do
      if profession == nil or profession == prof then
        for recipeKey, recipe in pairs(book) do
          local stack = recipe.out and select(8, Safe(itemInfo, recipe.out))
          local maxBatch = (tonumber(stack) or 1) > 1 and (rules.craftBatchMax or 40) or 3
          local result = L.RecipeProfit(recipe, P.Price, rules, G.Holdings, { batch = true, maxBatch = maxBatch, de = G.DEValue })
          result.key, result.profession, result.who = recipeKey, prof, (key ~= myKey) and (rec.name or key) or nil
          result.name, result.icon, result.out, result.n, result.recipe, result.diff = recipe.name, recipe.icon, recipe.out, recipe.n, recipe, recipe.diff
          result.cd = L.CooldownTag(recipe, now)
          table.insert(rows, result)
        end
      end
    end
  end
  return L.RankRecipes(rows)
end

-- Level Up: each of his professions below its cap, the cheapest next point
-- (L.LevelUp): { profession, skill, max, best, all }, by name.
function G.LevelRows()
  local rows = {}
  local rules = G.Rules()
  for prof, book in pairs(me.recipes or {}) do
    local info = me.professions[prof]
    local skill, max = info and tonumber(info.skill), info and tonumber(info.max)
    if skill and (max == nil or skill < max) then
      local list = L.LevelUp(book, skill, P.Price, rules, G.Holdings, { de = G.DEValue })
      if list[1] then table.insert(rows, { profession = prof, skill = skill, max = max, best = list[1], all = list }) end
    end
  end
  table.sort(rows, function(a, b) return a.profession < b.profession end)
  return rows
end

-- The craft row of one of his recipes (the profession window's line), or nil.
function G.CraftRowFor(profession, recipeKey)
  local book = me.recipes[profession]
  local recipe = book and book[recipeKey]
  if not recipe then return nil end
  local rules = G.Rules()
  local stack = recipe.out and select(8, Safe(itemInfo, recipe.out))
  local maxBatch = (tonumber(stack) or 1) > 1 and (rules.craftBatchMax or 40) or 3
  local result = L.RecipeProfit(recipe, P.Price, rules, G.Holdings, { batch = true, maxBatch = maxBatch, de = G.DEValue })
  result.recipe, result.name, result.out = recipe, recipe.name, recipe.out
  result.cd = L.CooldownTag(recipe, Now())
  return result
end

function G.Professions()
  local set, list = {}, {}
  for _, rec in pairs(db.chars) do
    for prof in pairs(rec.recipes or {}) do set[prof] = true end
  end
  for prof in pairs(set) do table.insert(list, prof) end
  table.sort(list)
  return list
end

-- Cook, smelt or craft a raw item instead of selling it? The best known
-- recipe using it, when the product's net beats the raw price.
-- Returns word ("Cook" | "Smelt" | "Craft"), product itemID, net per raw unit.
local CRAFT_WORDS = { Cooking = "Cook", Mining = "Smelt", Smelting = "Smelt" }
function G.CraftWord(itemID, rawPrice)
  local best, bestNet, bestWord
  for _, rec in pairs(db.chars) do
    for prof, book in pairs(rec.recipes or {}) do
      for _, recipe in pairs(book) do
        for _, reagent in ipairs(recipe.r or {}) do
          if reagent.id == itemID and #recipe.r == 1 then
            local result = L.RecipeProfit(recipe, P.Price, G.Rules(), G.Holdings)
            if result.sells and result.profit and result.profit > 0 then
              local perUnit = (result.sells * L.AH_CUT) / math.max(1, reagent.q)
              if (bestNet == nil or perUnit > bestNet) and perUnit > (rawPrice or 0) * L.AH_CUT then
                best, bestNet, bestWord = recipe.out, perUnit, CRAFT_WORDS[prof] or "Craft"
              end
            end
          end
        end
      end
    end
  end
  return bestWord, best, bestNet
end

---------------------------------------------------------------------------
-- Sell / Hold / Vendor: what the bags hold, judged
---------------------------------------------------------------------------

-- rows: { id, key, name, icon, count, now, usual, word, sells, note, value, held, craft }
function G.BagRows()
  local rows = {}
  local rules = G.Rules()
  local holds = G.HoldCalls()
  for itemID, count in pairs(me.inventory.bags) do
    local name, _, quality, icon, sellPrice, bindType = G.Item(itemID)
    if name and (quality or 0) >= 1 then
      local bound = bindType == 1 or bindType == 4
      local key = tostring(itemID)
      for gkey in pairs(me.inventory.greens) do
        if P.KeyItem(gkey) == itemID and P.Stats(gkey) then key = gkey break end
      end
      local usual, now = P.Usual(key), P.Now(key)
      local level = P.Sells(key)
      local word = L.SellWord(now, usual, sellPrice, level, bound, rules)
      local held = L.HeldFor(db.calls, itemID)
      local holdCall = holds[itemID]
      if held or holdCall then word = "Hold" end
      local keep = G.KeepReason(itemID)
      if keep then word = "Keep" end
      -- a dead item is never a post at full price: the vendor, or nothing
      local dataItem = P.DataItem(itemID)
      if not keep and dataItem and dataItem.speed == "dead" and word ~= "Vendor" then
        word = (sellPrice or 0) > 0 and "Vendor" or nil
      end
      local craft = (not bound) and G.CraftWord(itemID, now or usual) or nil
      if word then
        local unit = word == "Vendor" and (sellPrice or 0) or (now or usual or 0)
        table.insert(rows, {
          id = itemID, key = key, name = name, icon = icon, count = count, now = now, usual = usual,
          word = word, sells = level, note = (holdCall and holdCall.why) or L.ItemNote(P.DataItem(itemID)), value = unit * count,
          held = held ~= nil, craft = craft, suffix = P.KeySuffix(key), call = holdCall, keep = keep,
        })
      end
    end
  end
  table.sort(rows, function(a, b) return a.value > b.value end)
  return rows
end

---------------------------------------------------------------------------
-- Calls: the analyser's orders, their outcomes (the one state store)
---------------------------------------------------------------------------

-- A post or hold of an item the account holds nowhere (bags, bank, mail,
-- auctions) is not a call he can carry out: the analyser writes those with
-- "If you have"; the addon knows the bags live, and the call appears the
-- moment the item does.
-- Why an item is never sold (his tools, poles, the hearthstone, quest and
-- bound items, anything marked Keep), or nil.
function G.KeepReason(itemID)
  if type(itemID) ~= "number" then return nil end
  local _, _, quality, _, _, bindType, classID, subClassID = G.Item(itemID)
  if classID == nil and C_Item and C_Item.GetItemInfoInstant then
    local _, _, _, _, _, cid, scid = Safe(C_Item.GetItemInfoInstant, itemID)
    classID, subClassID = cid, scid
  end
  return L.KeepReason(itemID, { classID = classID, subClassID = subClassID, bindType = bindType, quality = quality }, db.keep)
end

function G.Keep(itemID, on)
  if type(itemID) ~= "number" then return end
  db.keep[itemID] = on ~= false and true or nil
  G.Changed("calls")
end

function G.KeptList()
  local list = {}
  for itemID in pairs(db.keep) do table.insert(list, itemID) end
  table.sort(list)
  return list
end

-- The analyser's no-buy reason for an item, or nil.
function G.NoBuy(itemID)
  local raw = P.env.data()
  local nobuy = type(raw) == "table" and raw.nobuy
  if type(nobuy) ~= "table" then return nil end
  local reason = nobuy[itemID] or nobuy[tostring(itemID)]
  if reason == nil then return nil end
  return type(reason) == "string" and reason or (type(reason) == "table" and (reason.why or reason.reason)) or "no buy"
end

local function CanDo(row, act)
  if (act == "post" or act == "hold" or act == "vendor") and type(row.id) == "number" then
    if G.KeepReason(row.id) then return false end
    return G.Holdings(row.id) > 0
  end
  return true
end

-- Calls made on the spot from live prices and the analyser's forecasts: a
-- flip when the live price sits under the target, a sell when a held or
-- hold item reached it. Hidden like any call once passed or put off.
function G.AuctionsValue()
  local total = 0
  for _, rec in pairs(db and db.chars or {}) do
    local inv = rec.inventory
    if type(inv) == "table" then
      for _, place in ipairs({ "auctions", "bwAuctions" }) do
        for _, a in pairs(inv[place] or {}) do
          if type(a) == "table" and type(a.n) == "number" and type(a.price) == "number" then
            total = total + math.floor(a.n * a.price * (place == "bwAuctions" and L.BLACKWATER_CUT or L.AH_CUT))
          end
        end
      end
    end
  end
  return total
end

function G.ResetPlays()
  local out = {}
  if not (db and AHOpen()) then return out end
  local rules = G.Rules()
  local gold = tonumber(Plain(GetMoney())) or 0
  for itemID, tier in pairs(G.tiers or {}) do
    if type(itemID) == "number" and type(tier) == "table" and tier.kind == "commodity" and G.FreshTier(itemID) then
      local item = P.DataItem(itemID)
      if item and item.speed == "fast" and L.TrustOK(item) and not G.NoBuy(itemID) then
        local level = tonumber(item.anchor or item.level or item.usual)
        local daily = tonumber(item.perDay) or (tonumber(item.sold) and item.sold / 7) or 10
        local r = level and L.ResetPlay(tier.list, {
          level = level, dailySales = daily, gold = gold, cut = G.Cut(),
          minMargin = rules.resetMinMargin, minGain = rules.resetMinGain, resetShare = rules.resetShare,
        }) or nil
        if r then
          r.id, r.name = itemID, G.ItemName(itemID) or item.name
          table.insert(out, r)
        end
      end
    end
  end
  table.sort(out, function(a, b) return a.gain > b.gain end)
  return out
end

function G.LiveCalls(existing)
  local out = {}
  local data = P.Data()
  if not (data and type(data.items) == "table") then return out end
  local raw = P.env.data()
  local budget = type(raw) == "table" and tonumber(raw.budget) or nil
  local rules = G.Rules()
  local taken = {}
  for _, call in ipairs(existing or {}) do if call.id then taken[call.id .. ":" .. (call.act or "")] = true end end
  for id, item in pairs(data.items) do
    local itemID = tonumber(id)
    if itemID and type(item) == "table" then
      local live, source = P.Now(itemID)
      if live and source == "live" then
        local name = G.ItemName(itemID)
        local held = G.Holdings(itemID)
        local sell = (held > 0 and type(item.fc) == "table") and L.LiveSell(itemID, item, live, held, { name = name }) or nil
        local buy = (not sell and type(item.fc) == "table") and L.LiveFlip(itemID, item, live, { budget = budget, name = name }, rules) or nil
        if not sell and not buy and type(item.buyBelow) == "number" and live <= item.buyBelow and item.speed == "fast" and L.TrustOK(item) and not G.NoBuy(itemID) then
          local level = tonumber(item.anchor or item.level or item.usual)
          if level and level * L.AH_CUT > live then
            local stake = (budget and budget > 0) and (budget * (rules.flipShare or 0.25)) or (live * 10)
            local qty = math.max(1, math.min(rules.lotSize or 20, math.floor(stake / live)))
            local gain = math.floor((level * L.AH_CUT - live) * qty)
            if gain >= (rules.minGain or 500) then
              buy = { call = "live:buy:" .. tostring(itemID), key = "buy", act = "buy", id = itemID, name = name,
                price = live, qty = qty, sellAt = level, gain = gain, why = "Live watch", minutes = L.ACT_MINUTES.buy,
                tier = 1, live = true, order = 0 }
            end
          end
        end
        for _, call in ipairs({ sell, buy }) do
          if call and not taken[itemID .. ":" .. call.act] then
            local o = db.calls[call.call]
            local state = type(o) == "table" and o.state or nil
            if state ~= "pass" and not (state == "later" and (o.t or 0) >= session.start) then
              call.done = state == "done" and (o.done or o.t) or nil
              table.insert(out, call)
            end
          end
        end
      end
    end
  end
  table.sort(out, function(a, b) return (a.gain or 0) > (b.gain or 0) end)
  return out
end

local function CallsNow()
  local data = P.Data()
  local calls = L.Calls(data and data.advice, Now(), db.calls, session.start, G.Mode(), CanDo)
  local mine, others = L.SplitCalls(calls, myKey)
  for _, call in ipairs(G.LiveCalls(mine)) do table.insert(mine, call) end
  -- one brain for crafts: the Craft page's live verdict (Make / Skill-up) wins
  -- (the ledger costs most of this function: built only when a craft call needs it)
  local hiddenCrafts, anyCraft = 0, false
  for _, call in ipairs(mine) do
    if call.act == "craft" and call.done == nil then anyCraft = true break end
  end
  if anyCraft then mine, hiddenCrafts = L.CraftCheck(mine, G.LedgerRows()) end
  -- the live house re-derives the rest: post prices, buy validity, vendor flips
  local hiddenLive
  mine, hiddenLive = L.RepriceAll(mine, P.Now, function(call)
    local item = P.DataItem(call.id)
    local fc = L.Forecast(item)
    local floor = (item and tonumber(item.floor)) or (fc and fc.low) or nil
    if not floor then
      local level = P.Level(call.id)
      if level then floor = math.floor(level * (G.Rules().holdBelow or 0.75)) end
    end
    return { floor = floor, held = G.Holdings(call.id), sellPrice = G.SellPrice(call.id), rules = G.Rules(),
      expiries = G.Expiries(call.id), sellMax = item and tonumber(item.sellMax) or nil }
  end)
  -- no post asks above the analyser's sellMax (a spike or a bait low), live or not
  for _, call in ipairs(mine) do
    if call.act == "post" and call.done == nil and call.id and type(call.price) == "number" then
      local item = P.DataItem(call.id)
      local sellMax = item and tonumber(item.sellMax)
      if sellMax and sellMax > 0 and call.price > sellMax then
        call.analyserPrice = call.analyserPrice or call.price
        call.price = sellMax
      end
    end
  end
  G.hiddenCrafts = (hiddenCrafts or 0) + (hiddenLive or 0)
  -- never a post for soulbound units: a call stands for what is free to sell
  local bound = me and me.inventory and me.inventory.bound or {}
  if next(bound) then
    local free = {}
    for _, call in ipairs(mine) do
      local b = call.act == "post" and call.done == nil and call.id and bound[call.id] or nil
      if b then
        local left = (me.inventory.bags[call.id] or 0) - b
        if left <= 0 then call = nil; G.hiddenCrafts = G.hiddenCrafts + 1
        elseif type(call.qty) == "number" and call.qty > left then call.qty = left end
      end
      if call then free[#free + 1] = call end
    end
    mine = free
  end
  -- buy calls ask for what he still needs after the stock he can reach, and
  -- are priced by the live tiers when the house gave them
  local keptNeed = {}
  for _, call in ipairs(mine) do
    if call.act == "buy" and call.done == nil and call.id and not call.live then
      local have = G.Reachable(call.id)
      if have > 0 and type(call.qty) == "number" then
        call.have = have
        call.qty = L.Need(call.qty, have)
      end
      local tiers = G.tiers[call.id]
      if tiers and type(call.price) == "number" then
        local units, cost, avg = L.TierBuy(tiers.list, call.qty or 1, call.price)
        call.listed, call.tierCost, call.tierUnit = units, cost, avg
        if units > 0 and call.qty and units < call.qty then call.qty = units end
        -- a fresh reading with nothing under the max: gone (a sold-out deal drops at once)
        if units == 0 and G.FreshTier(call.id) and (tiers.full or #tiers.list > 0) and not (call.suffix or call.where == "Trade chat") then call.qty = 0 end
      end
    end
    if not (call.act == "buy" and call.done == nil and call.qty == 0) then table.insert(keptNeed, call) else G.hiddenCrafts = G.hiddenCrafts + 1 end
  end
  mine = keptNeed
  mine = L.MergeVisits(mine)
  -- what is still to buy at each seller, capped by the stock he saw there
  for _, call in ipairs(mine) do
    if (call.act or L.ADVICE_ACTS[call.key]) == "visit" and call.done == nil then
      local merchant = call.npc and db.merchants[call.npc]
      local remaining = L.VisitProgress(call, db.calls, function(id)
        local entry = merchant and merchant.items and merchant.items[id]
        return entry and entry.limited or nil
      end)
      if remaining == 0 then
        local o = db.calls[call.call]
        if not (type(o) == "table" and o.state == "done") then L.SetCallState(db.calls, call.call, "done", Now(), { id = call.id }) end
        call.done = Now()
      end
    end
  end
  L.Seen(db.seen, mine, Now())
  return mine, others
end

-- Each call a table of its own, as a fresh G.Calls gives (a caller may write to its calls).
local function CopyCalls(list)
  local out = {}
  for i, call in ipairs(list) do
    local c = {}
    for k, v in pairs(call) do c[k] = v end
    out[i] = c
  end
  return out
end

-- mine (his open and done calls, live ones included), others (the other characters').
function G.Calls()
  if flushing and callsMemo then
    G.hiddenCrafts = callsMemo[3]
    return CopyCalls(callsMemo[1]), CopyCalls(callsMemo[2])
  end
  local mine, others = CallsNow()
  if flushing then callsMemo = { CopyCalls(mine), CopyCalls(others), G.hiddenCrafts } end
  return mine, others
end

-- A purchase at a merchant: the open visit call naming this item (one of
-- a merged row's items too) counts the units and the money.
function G.VendorBought(itemID, units, cost)
  if type(itemID) ~= "number" then return end
  local mine = G.Calls()
  for _, call in ipairs(mine) do
    if (call.act or L.ADVICE_ACTS[call.key]) == "visit" then
      local items = call.items or { { id = call.id, qty = call.qty, call = call.call } }
      for _, it in ipairs(items) do
        if it.id == itemID then
          local _, complete = L.RecordVendorBuy(db.calls, it.call or call.call, units, cost, it.qty or call.qty, Now(), itemID)
          if complete and it.call and it.call ~= call.call then
            -- a merged row: the head call closes when every item is bought
          end
          G.Changed("calls")
          return true
        end
      end
    end
  end
  return false
end

-- A held lot against its forecast and the live price.
function G.HoldStatus(itemID)
  local item = P.DataItem(itemID)
  local fc = L.Forecast(item)
  if not fc then return nil end
  local live = P.Now(itemID)
  local word, left = L.HoldStatus(fc, live, Now())
  return word, left, fc, live
end

---------------------------------------------------------------------------
-- Farm sessions and gathered lots: what the loot window gives, out of town
-- and out of instances; a craft's product gets the mats' basis.
---------------------------------------------------------------------------
local farmState = {}
local lastGather -- { skill, at }
local GATHER_SPELLS = { ["Mining"] = "Mining", ["Herb Gathering"] = "Herbalism", ["Herbalism"] = "Herbalism",
  ["Skinning"] = "Skinning", ["Fishing"] = "Fishing" }

local function InTown()
  if IsInInstance and Safe(IsInInstance) then return true end
  if IsResting and Safe(IsResting) then return true end
  return false
end

local function FarmFinish(session)
  if session then
    CAP.FarmPush(db.farm, session)
    G.Changed("farm")
  end
end

function G.LootOpened()
  if not (GetNumLootItems and GetLootSlotLink) then return end
  local items, any = {}, false
  for i = 1, (Safe(GetNumLootItems) or 0) do
    local link = Safe(GetLootSlotLink, i)
    local _, _, count = Safe(GetLootSlotInfo, i)
    local id = ItemIDFromLink(link)
    if id then
      items[id] = (items[id] or 0) + (tonumber(count) or 1)
      any = true
    end
  end
  if not any then return end
  local skill = (lastGather and (GetTime() - lastGather.at) < 12) and lastGather.skill or "Loot"
  if skill ~= "Loot" then
    -- a node or a catch: free units, flagged
    for id, qty in pairs(items) do CAP.LotAdd(db.lots, id, qty, 0, Now(), { gathered = true }) end
  end
  if InTown() then
    FarmFinish(CAP.FarmTick(farmState, Now(), true))
    return
  end
  local map = C_Map and C_Map.GetBestMapForUnit and Safe(C_Map.GetBestMapForUnit, "player")
  FarmFinish(CAP.FarmGain(farmState, Now(), map, skill, items, 0))
end

function G.FarmMoney(copper)
  if farmState.start and not InTown() then
    farmState.money = (farmState.money or 0) + (copper or 0)
  end
end

-- Every minute: an idle session ends; so does one carried into town.
C_Timer.NewTicker(60, function()
  if not db then return end
  FarmFinish(CAP.FarmTick(farmState, Now(), InTown()))
end)

-- A craft: the product's lot costs what its mats' lots cost (else the live price).
function G.Crafted(spellID)
  if not (C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic) then return end
  local schematic = Safe(C_TradeSkillUI.GetRecipeSchematic, spellID, false)
  if type(schematic) ~= "table" or not schematic.outputItemID then return end
  local cost = 0
  for _, slot in ipairs(schematic.reagentSlotSchematics or {}) do
    local id = slot.reagents and slot.reagents[1] and slot.reagents[1].itemID
    local q = slot.quantityRequired or 1
    if id then
      local basis, taken = CAP.LotConsume(db.lots, id, q)
      cost = cost + basis
      if taken < q then
        local p = P.Price(id)
        cost = cost + (q - taken) * ((p and (p.vendor or p.now or p.ah)) or 0)
      end
    end
  end
  CAP.LotAdd(db.lots, schematic.outputItemID, schematic.quantityMin or 1, cost, Now(), { made = true })
  return schematic.outputItemID, schematic.quantityMin or 1, cost
end

-- R7: a craft call is done when he makes the item: the cast (the recipe by its
-- id, else its name), or the product arriving in the bags right after a
-- craft while the call is open. qty adds up; basis = the mats' cost when known.
local craftCast = 0      -- GetTime() of his last profession cast
local craftCredited = {} -- itemID -> GetTime() the cast counted it (the bag read then does not)
-- Every craft call the analyser issued, whatever the Craft page's live verdict or
-- the mode hides (he made it: it counts).
local function CraftCalls()
  local data = P.Data()
  local out = {}
  for _, call in ipairs(L.Calls(data and data.advice, Now(), db.calls)) do
    if call.act == "craft" and (call.who == nil or call.who == myKey) then out[#out + 1] = call end
  end
  return out
end

function G.CraftMade(itemID, qty, basis, viaCast)
  if type(itemID) ~= "number" then return nil end
  qty = (type(qty) == "number" and qty > 0) and qty or 1
  local mine = CraftCalls()
  local call = L.CraftCall(mine, itemID)
  if not call then
    -- a call already marked done keeps counting what he makes on it
    for _, c in ipairs(mine) do
      if c.act == "craft" and c.id == itemID and c.done ~= nil and (Now() - (tonumber(c.done) or 0)) < 3600 then call = c break end
    end
  end
  if not call then return nil end
  if viaCast then craftCredited[itemID] = GetTime() end
  local o = type(db.calls[call.call]) == "table" and db.calls[call.call] or {}
  local extra = { id = itemID, qty = (o.qty or 0) + qty }
  if type(basis) == "number" and basis > 0 then extra.basis = (o.basis or 0) + math.floor(basis) end
  G.SetCallState(call.call, "done", extra)
  return call
end

local function OnCraftCast(spellID, recipe)
  local out, n, cost
  if C_TradeSkillUI and C_TradeSkillUI.GetRecipeSchematic then out, n, cost = G.Crafted(spellID) end
  if not out then
    local name = C_Spell and C_Spell.GetSpellName and Safe(C_Spell.GetSpellName, spellID) or (GetSpellInfo and Safe(GetSpellInfo, spellID))
    local known = L.RecipeBySpell(me.recipes, spellID, Plain(name))
    if known then out, n = known.out, known.n end
  end
  -- (only a recipe's cast opens the bag check: a mount in the window is none)
  if out or recipe then craftCast = GetTime() end
  if out then G.CraftMade(out, n, cost, true) end
end
G.OnCraftCast = OnCraftCast

-- The bags gained a called product: made, when a profession cast came just before
-- (the bag read trails the cast by 3 s) and the cast did not count it already.
local function CraftBagGain(before, after)
  if (GetTime() - craftCast) > 30 or ctx.ah or ctx.mail or ctx.merchant then return end
  for _, call in ipairs(CraftCalls()) do
    local id = call.done == nil and call.id or nil
    if id and (after[id] or 0) > (before[id] or 0) and not (craftCredited[id] and GetTime() - craftCredited[id] < 30) then
      G.CraftMade(id, after[id] - (before[id] or 0))
    end
  end
end
G.CraftBagGain = CraftBagGain

-- Trade chat: WTB / WTS lines with item links, data only.
function G.TradeLine(text, sender, zoneChannelID)
  if zoneChannelID ~= 2 and zoneChannelID ~= 1 and zoneChannelID ~= 26 then return end
  local parsed = CAP.ParseTrade(text)
  if parsed and CAP.DemandAdd(db.demand, parsed, sender, Now()) > 0 then
    G.Changed("demand")
  end
end

-- Where a call's seller stands: text and map point (his own visit first).
function G.Where(call)
  local merchant = call.npc and db.merchants[call.npc] or nil
  return L.Where(call, merchant, G.ZoneName)
end

-- A map pin on a seller (never movement): the client's user waypoint, else
-- TomTom's, else the coordinates in chat.
function G.Waypoint(point, title)
  if not (point and point.map and point.x and point.y) then return false end
  local x, y = point.x / 100, point.y / 100
  if C_Map and C_Map.SetUserWaypoint and UiMapPoint and UiMapPoint.CreateFromCoordinates then
    local can = not (C_Map.CanSetUserWaypointOnMap and Safe(C_Map.CanSetUserWaypointOnMap, point.map) == false)
    if can then
      local ok = pcall(C_Map.SetUserWaypoint, UiMapPoint.CreateFromCoordinates(point.map, x, y))
      if ok then
        if C_SuperTrack and C_SuperTrack.SetSuperTrackedUserWaypoint then pcall(C_SuperTrack.SetSuperTrackedUserWaypoint, true) end
        return true
      end
    end
  end
  local tomtom = rawget(_G, "TomTom")
  if tomtom and type(tomtom.AddWaypoint) == "function" then
    local ok = pcall(tomtom.AddWaypoint, tomtom, point.map, x, y, { title = title or "Goblin" })
    if ok then return true end
  end
  Print((title or "Vendor") .. string.format(" \194\183 %.0f, %.0f", point.x, point.y))
  return false
end

-- Vendor calls grouped by seller, his own zone first.
function G.VisitGroups()
  local mine = G.Calls()
  return L.VisitGroups(mine, db.merchants, me.zone, G.ZoneName)
end

-- Open hold calls by item: the analyser's word beats the live sell word.
function G.HoldCalls()
  local map = {}
  for _, call in ipairs((G.Calls())) do
    if call.act == "hold" and call.done == nil and call.id then map[call.id] = call end
  end
  return map
end

-- The one brief (Today's title, the tracker's header, the login card):
-- "Plan · ~N min · +X · ~Y/h" or "n calls · ...". Returns brief, mine, plan.
function G.Brief()
  local mine = G.Calls()
  local data = P.Data()
  local plan = L.Plan(data and data.advice, G.Mode())
  return L.CallsBrief(mine, plan, G.Mode(), data and data.advice, db.calls), mine, plan, data
end

-- "Live" within a quarter hour of the price, else its age; nil without a live price.
function G.LiveText(liveAt)
  if type(liveAt) ~= "number" or liveAt <= 0 then return nil end
  local age = Now() - liveAt
  return age < 900 and "Live" or L.AgeText(age)
end

-- Every call the analyser issues now, any tier, keyed by id (the day list).
function G.CurrentCalls()
  local data = P.Data()
  local map = {}
  for _, call in ipairs(L.Calls(data and data.advice, nil, nil)) do map[call.call] = call end
  return map
end

-- The day's calls grouped, and the past week.
function G.DayCalls()
  local now = Now()
  local dayStart = L.DayStart(now)
  return L.GroupCalls(db.seen, db.calls, G.CurrentCalls(), now, dayStart), L.History(db.seen, db.calls, now, dayStart, 7)
end

-- A passed or delayed call back on the sheet.
function G.ShowAgain(callId)
  if type(db.calls[callId]) == "table" then
    db.calls[callId] = nil
    G.Changed("calls")
  end
end

-- Mode by key binding: +1 / -1, wrapping.
function G.ModeStep(delta)
  local mode = G.Mode() + (delta or 1)
  if mode > 3 then mode = 1 elseif mode < 1 then mode = 3 end
  G.SetMode(mode)
  Print(L.MODES[G.Mode()])
end

local active -- the buy call whose search was opened last: { call, id, count, money, at }

-- The one row action. Opens the AH search, shows where to go, or opens a page.
function G.DoCall(call)
  local act = call.act or L.ADVICE_ACTS[call.key] or "buy"
  if act == "buy" or act == "post" or act == "hold" or act == "vendor" or (act == "learn" and (call.where == nil or call.where == "AH")) then
    local name = call.name or (call.id and G.ItemName(call.id))
    if act == "buy" and call.id then
      active = { call = call, id = call.id, count = me.inventory.bags[call.id] or 0, money = GetMoney(), at = Now() }
    end
    if not G.Search(name) and not AHOpen() then return "ah" end
    return "search"
  elseif act == "craft" then
    if G.UI then G.UI.Open("craft") end
    return "craft"
  elseif act == "visit" or act == "learn" or act == "farm" then
    local text, point = G.Where(call)
    if point and G.Waypoint(point, text) then return "pin" end
    local where = text or (type(call.where) == "string" and call.where) or call.why or ""
    Print((call.name or (call.id and G.ItemName(call.id)) or L.ACT_WORDS[act] or "") .. (where ~= "" and (" \194\183 " .. where) or ""))
    return "where"
  end
  return nil
end

function G.SetCallState(callId, state, extra)
  if type(callId) ~= "string" then return end
  -- a merged seller row: every call at that seller
  for _, call in ipairs((G.Calls())) do
    if call.call == callId and type(call.merged) == "table" then
      for _, id in ipairs(call.merged) do
        if id ~= callId then L.SetCallState(db.calls, id, state, Now(), extra) end
      end
    end
    -- a flip bought: its sell plan stays with it ("Holding · sell Fri")
    if call.call == callId and state == "done" and L.IsFlip(call) then
      local merged = {}
      for k, v in pairs(extra or {}) do merged[k] = v end
      if merged.sellAt == nil then merged.sellAt = tonumber(call.sellAt) end
      if merged.sellBy == nil then merged.sellBy = call.sellBy end
      merged.flip = true
      extra = merged
    end
  end
  local o = L.SetCallState(db.calls, callId, state, Now(), extra)
  if o and state == "done" and o.from and type(db.calls[o.from]) == "table" then
    db.calls[o.from].sold = Now()
  end
  G.Changed("calls")
end

-- Buy call done: units arrived in the bags while the AH is open after its search.
function G.CheckBuyCalls()
  if not (active and AHOpen()) or (Now() - active.at) > 600 then return end
  local count = me.inventory.bags[active.id] or 0
  if count > active.count then
    local paid = math.max(0, active.money - GetMoney())
    local qty = count - active.count
    local o = type(db.calls[active.call.call]) == "table" and db.calls[active.call.call] or nil
    if not (o and o.state == "done") then
      -- the purchase events (COMMODITY_PURCHASED, PURCHASE_COMPLETED, the buyer mail) carry the figures otherwise
      G.SetCallState(active.call.call, "done", { id = active.id, paid = paid, qty = qty })
    end
    active.count, active.money = count, GetMoney()
  end
end

-- Bids placed (PlaceBid(auctionID, amount)): a buyout is a bid at the buyout.
local bids = {}
local function HookBuying()
  if not (C_AuctionHouse and hooksecurefunc) then return end
  if type(C_AuctionHouse.PlaceBid) == "function" then
    hooksecurefunc(C_AuctionHouse, "PlaceBid", function(auctionID, amount)
      if type(auctionID) == "number" then
        local b = bids[auctionID] or {}
        b.amount, b.t = tonumber(amount), GetTime()
        bids[auctionID] = b
      end
    end)
  end
end

-- The Buy press names the auction it bids on (item, units) before PlaceBid:
-- the purchase then counts for that item, whatever search is open.
function G.NoteBid(auctionID, itemID, qty)
  if type(auctionID) ~= "number" then return end
  bids[auctionID] = { id = itemID, qty = qty, t = GetTime() }
end

-- Post call done: the item sits in the owned auctions.
function G.CheckPostCalls()
  local mine = G.Calls()
  for _, call in ipairs(mine) do
    local listed = call.id and (me.inventory.auctions[call.id] or (me.inventory.bwAuctions or {})[call.id])
    if call.act == "post" and call.done == nil and listed then
      G.SetCallState(call.call, "done", { id = call.id, qty = listed.n, act = "post" })
    end
  end
end

-- A post's end (its expiry or cancel mail) reaches the post call it was: the
-- analyser sees a done post call that never sold.
function G.LinkPostEnd(itemID, state, qty)
  local o = L.LinkPostEnd(db.calls, itemID, state, Now(), qty)
  if o then G.Changed("calls") end
  return o
end

-- The fill log (0.16.0): every buy and post, planned against paid, for the
-- analyser. fill = { kind, id, units, planUnits, planned, paid, ok, call, key }.
function G.RecordFill(fill)
  if type(fill) ~= "table" then return nil end
  db.fills = db.fills or {}
  return L.FillRecord(db.fills, fill, Now())
end

-- A sale by mail: the done sell call for the item, else the held buy, gets the money.
function G.LinkSale(itemID, amount, qty, net)
  qty = (type(qty) == "number" and qty > 0) and qty or 1
  local data = P.Data()
  for _, call in ipairs(L.Calls(data and data.advice, nil, db.calls)) do
    if call.key == "sell" and call.id == itemID and call.state == "done" then
      local o = db.calls[call.call]
      o.got = (o.got or 0) + amount
      o.gross, o.net = o.got, (o.net or 0) + (net or L.Net(amount))
      if o.from and type(db.calls[o.from]) == "table" then db.calls[o.from].sold = Now() end
      G.Changed("calls")
      return
    end
  end
  local _, held = L.HeldFor(db.calls, itemID)
  if held then
    held.got = (held.got or 0) + amount
    held.gross, held.net = held.got, (held.net or 0) + (net or L.Net(amount))
    held.soldQty = (held.soldQty or 0) + qty
    if held.soldQty >= (held.qty or 1) then held.sold = Now() end
    G.Changed("calls")
  end
end

---------------------------------------------------------------------------
-- Money: every change attributed to its context (per character)
---------------------------------------------------------------------------

local pendingMoney

function G.MoneyStore(key)
  return db.money.chars[key or myKey]
end

-- One summed store over every character, for the Money page's "All".
function G.MoneyAll()
  local all = M.Fresh({})
  for _, store in pairs(db.money.chars) do
    for day, bucket in pairs(store.days or {}) do
      for k, v in pairs(bucket) do M.Record(all, day, k:sub(1, k:find(":") - 1), k:sub(k:find(":") + 1), v) end
    end
    for week, bucket in pairs(store.weeks or {}) do
      all.weeks[week] = all.weeks[week] or {}
      for k, v in pairs(bucket) do all.weeks[week][k] = (all.weeks[week][k] or 0) + v end
    end
  end
  return all
end

-- Short-lived signals: a repair or a flight counts for a few seconds only.
local function Recent(at, seconds)
  return at ~= nil and (GetTime() - at) < (seconds or 3)
end

local function Context()
  return {
    ah = ctx.ah, merchant = ctx.merchant, mail = ctx.mail, trainer = ctx.trainer,
    loot = ctx.loot, quest = Recent(ctx.quest, 3) or nil,
    repair = Recent(ctx.repairAt, 4) and (ctx.repair or true) or nil,
    cod = Recent(ctx.codAt, 6) and ctx.cod or nil,
    taxi = Recent(ctx.taxiAt, 6) and (ctx.taxi or true) or nil,
    postage = Recent(ctx.postageAt, 3) or nil, mailAuction = ctx.mailAuction,
    ahEvent = Recent(ctx.ahEventAt, 2) and ctx.ahEvent or nil,
  }
end

local function SettleMoney()
  local pending = pendingMoney
  pendingMoney = nil
  if not pending then return end
  local delta = pending.delta
  -- income already written exactly (a consumed auction mail, a quest reward)
  if delta > 0 then
    local taken = M.LedgerTake(skips, delta, GetTime())
    delta = delta - taken
  end
  if delta > 0 and ctx.mail then
    -- money taken from mails, each by what its mail was (a sale or a letter),
    -- whatever flag the last take left behind; a sale's exact figure replaces it
    local matched, parts = M.LedgerTake(takenMoney, delta, GetTime())
    if matched > 0 then
      local day = M.Day(Now())
      for _, part in ipairs(parts) do
        local cat = part.auction and "ah" or "mail"
        M.Record(G.MoneyStore(), day, "in", cat, part.amount)
        M.LedgerAdd(settled, part.amount, GetTime(), { day = day, cat = cat, window = M.MAIL_WINDOW })
      end
      delta = delta - matched
      G.Changed("money")
    end
  end
  if delta ~= 0 then
    local dir, cat = M.Classify(delta, Context())
    if dir then
      local day = M.Day(Now())
      M.Record(G.MoneyStore(), day, dir, cat, math.abs(delta))
      if dir == "in" and ctx.mail then
        -- mailbox money settled before its mail was consumed: a sale mail
        -- read later takes it back out of whatever it was booked as
        M.LedgerAdd(settled, delta, GetTime(), { day = day, cat = cat, window = M.MAIL_WINDOW })
      end
      if cat == "ahbuy" and active then G.CheckBuyCalls() end
      G.Changed("money")
    end
  end
  ctx.loot, ctx.repairAt, ctx.taxiAt, ctx.postageAt, ctx.mailAuction, ctx.codAt = nil, nil, nil, nil, nil, nil
end

local function OnMoney()
  local money = GetMoney()
  if session.loginTime == 0 then
    session.money = money -- before login the purse is not a change
    return
  end
  local delta = money - session.money
  session.money = money
  me.gold = money
  M.GoldSample(G.MoneyStore(), Now(), money)
  if delta == 0 then return end
  if pendingMoney then
    pendingMoney.delta = pendingMoney.delta + delta
    return
  end
  pendingMoney = { delta = delta }
  C_Timer.After(0.4, SettleMoney) -- the loot line and AH events land right after
end

local function HookMoneySources()
  -- repair: the cost before, confirmed by the drop after (UPDATE_INVENTORY_DURABILITY)
  if type(RepairAllItems) == "function" then
    hooksecurefunc("RepairAllItems", function(guildRepair)
      if guildRepair then return end -- the guild bank pays
      local cost = Safe(GetRepairAllCost)
      if type(cost) == "number" and cost > 0 and cost <= GetMoney() then
        ctx.repair, ctx.repairAt = cost, GetTime()
      end
    end)
  end
  -- flight: only a reachable node he can pay for, with its cost
  if type(TakeTaxiNode) == "function" then
    hooksecurefunc("TakeTaxiNode", function(slot)
      local kind = TaxiNodeGetType and Safe(TaxiNodeGetType, slot)
      local cost = TaxiNodeCost and Safe(TaxiNodeCost, slot)
      if (kind == nil or kind == "REACHABLE") and (type(cost) ~= "number" or cost <= GetMoney()) then
        ctx.taxi, ctx.taxiAt = (type(cost) == "number" and cost > 0) and cost or true, GetTime()
      end
    end)
  end
  if type(SendMail) == "function" then hooksecurefunc("SendMail", function() ctx.postageAt = GetTime() end) end
  -- a take: the mail is read now (OnTake), and money from a seller invoice is known as such
  local function MailMoney(index)
    OnTake(index)
    local invoiceType = Safe(GetInboxInvoiceInfo, index)
    local m = taking and taking.mail or nil
    local bySubject = m and soldMailPattern and type(m.subject) == "string" and m.subject:match(soldMailPattern) ~= nil
    ctx.mailAuction = invoiceType == "seller" or bySubject or false
    -- the money this take brings, named now: the purse delta finds it here
    if m and type(m.money) == "number" and m.money > 0 then
      M.LedgerAdd(takenMoney, m.money, GetTime(), { auction = ctx.mailAuction, window = M.MAIL_WINDOW })
    end
    if db.settings.debug then
      Print(("mail take: %s · invoice %s · %s"):format(tostring(m and m.subject), tostring(invoiceType), L.Money(m and m.money or 0)))
    end
  end
  if type(TakeInboxMoney) == "function" then hooksecurefunc("TakeInboxMoney", MailMoney) end
  if type(AutoLootMailItem) == "function" then hooksecurefunc("AutoLootMailItem", MailMoney) end
  if type(TakeInboxItem) == "function" then hooksecurefunc("TakeInboxItem", OnTake) end
  -- vendor purchases: the flips' cost basis when the item is worth reselling
  if type(BuyMerchantItem) == "function" then
    hooksecurefunc("BuyMerchantItem", function(index, quantity)
      local itemID = Safe(GetMerchantItemID, index)
      local _, _, price, stack = MerchantItemInfo(index)
      if not (itemID and type(price) == "number" and price > 0) then return end
      stack = (type(stack) == "number" and stack > 0) and stack or 1
      local units = tonumber(quantity) or stack
      local cost = math.floor(price * units / stack)
      -- (a buy he cannot pay for is refused by the server: nothing to count)
      local purse = tonumber(Plain(GetMoney()))
      if purse and purse < cost then return end
      local p = P.Price(itemID)
      local keep = G.KeepReason(itemID)
      local flip = not keep and p and L.MerchantFlip({ cost = price / stack, usual = p.anchor or p.level, sells = p.sells, speed = p.speed,
        sellPrice = p.sellPrice, nobuy = G.NoBuy(itemID) }, G.Rules())
      if flip then
        M.FlipBought(db.money.flips, itemID, cost)
        G.Changed("money")
      end
      local onCall = G.VendorBought(itemID, units, cost)
      -- his own gear (a pole, a tool) is not a flip: lots only for resale
      if (flip or onCall) and not keep then CAP.LotAdd(db.lots, itemID, units, cost, Now()) end
    end)
  end
end

local function Word(format, fallback)
  return type(format) == "string" and (format:gsub("%%d%s*", "")) or fallback
end
local moneyWords = { gold = Word(GOLD_AMOUNT, "Gold"), silver = Word(SILVER_AMOUNT, "Silver"), copper = Word(COPPER_AMOUNT, "Copper") }

-- Gold per hour this session.
function G.SessionRate()
  local store = G.MoneyStore()
  local today = M.Day(Now())
  local sum = M.Sum(store, today, today)
  local seconds = GetTime() - session.loginTime
  return M.PerHour(L.SessionGain(session.startMoney, GetMoney()) or 0, seconds), sum
end

---------------------------------------------------------------------------
-- Tooltip: usual, today, the word (the one tooltip helper)
---------------------------------------------------------------------------

local COLORS = { Post = "|cff73e673", Hold = "|cfff0c060", Vendor = "|cffc7c7cf", Cook = "|cff9ad7ff", Smelt = "|cff9ad7ff", Craft = "|cff9ad7ff", Keep = "|cffc7c7cf", DE = "|cffc89bff" }

local function TooltipLine(tooltip, link)
  if not (db and db.settings.tooltip) then return end
  local itemID = ItemIDFromLink(link)
  if not itemID then return end
  local keys = KeysFromLink(link) or { tostring(itemID) }
  local key = keys[1]
  if P.Stats(key) == nil and keys[2] then key = keys[2] end
  local usual, now = P.Usual(key), P.Now(key)
  local _, _, _, _, sellPrice, bindType = G.Item(itemID)
  local level = P.Sells(key)
  local bound = bindType == 1 or bindType == 4
  local word = L.SellWord(now, usual, sellPrice, level, bound, G.Rules())
  local heldCall = L.HeldFor(db.calls, itemID)
  local keep = G.KeepReason(itemID)
  if keep then word = "Keep" end
  -- disenchanting (an enchanter on the account): the word when it beats the house and the vendor
  local de = G.DEValue(itemID)
  if de and not keep and de > math.max((now or usual or 0) * L.AH_CUT, sellPrice or 0) then word = "DE" end
  if not usual and not word then return end
  local parts = {}
  if usual then table.insert(parts, "Usual " .. L.MoneyColor(usual)) end
  if now then table.insert(parts, "Today " .. L.MoneyColor(now)) end
  if heldCall then
    table.insert(parts, "|cff9ad7ffFlip \194\183 hold|r")
  elseif word then
    table.insert(parts, (COLORS[word] or "") .. word .. "|r")
    local craft = (not bound) and G.CraftWord(itemID, now or usual) or nil
    if craft then table.insert(parts, COLORS[craft] .. craft .. "|r") end
  end
  if level then table.insert(parts, "Sells " .. L.SellsWord(level)) end
  tooltip:AddLine("|cffffd200Goblin|r  " .. table.concat(parts, "  \194\183  "))
  if de then tooltip:AddLine("|cff808080DE " .. L.Money(de) .. "|r") end
  local bw = L.BlackwaterLine(db.houses.blackwater.items[itemID], Now())
  if bw then tooltip:AddLine("|cffc7c7cf" .. bw .. "|r") end
  local item = P.DataItem(itemID)
  local note = L.ItemNote(item)
  if note then tooltip:AddLine("|cff808080" .. note .. "|r") end
  local fcText = L.ForecastText(L.Forecast(item), G.Rules())
  if fcText then tooltip:AddLine("|cff9ad7ff" .. fcText .. "|r") end
  local nobuy = G.NoBuy(itemID)
  if nobuy then tooltip:AddLine("|cffff7a5cNo buy \194\183 " .. nobuy .. "|r") end
end

local function HookTooltips()
  if TooltipDataProcessor and TooltipDataProcessor.AddTooltipPostCall and Enum and Enum.TooltipDataType then
    TooltipDataProcessor.AddTooltipPostCall(Enum.TooltipDataType.Item, function(tooltip, data)
      if tooltip ~= GameTooltip and tooltip ~= ItemRefTooltip then return end
      if tooltip.IsForbidden and tooltip:IsForbidden() then return end
      local link
      if TooltipUtil and TooltipUtil.GetDisplayedItem then
        local _, l = Safe(TooltipUtil.GetDisplayedItem, tooltip)
        link = l
      end
      if not link and tooltip.GetItem then
        local _, l = Safe(tooltip.GetItem, tooltip)
        link = l
      end
      if not link and type(data) == "table" and data.hyperlink then link = data.hyperlink end
      if link then Safe(TooltipLine, tooltip, link) end
    end)
  elseif GameTooltip and GameTooltip.HookScript then
    GameTooltip:HookScript("OnTooltipSetItem", function(tooltip)
      local _, link = tooltip:GetItem()
      if link then Safe(TooltipLine, tooltip, link) end
    end)
  end
end

---------------------------------------------------------------------------
-- The button on the auction house
---------------------------------------------------------------------------

---------------------------------------------------------------------------
-- Events
---------------------------------------------------------------------------

local events = CreateFrame("Frame")
local handlers = {}

-- Saved variables are read at PLAYER_LOGIN, when the character's full name
-- (the stable key) is known; nothing else runs before that.
function handlers.PLAYER_LOGIN()
  if not db then InitDB() end
  session.start = Now()
  session.loginTime = GetTime()
  session.money = GetMoney()
  session.startMoney = session.money
  me.gold = session.money
  M.GoldSample(G.MoneyStore(), Now(), session.money)
  HookAuctionator()
  HookMoneySources()
  HookPosting()
  HookBuying()
  HookPlayerSearch()
  HookTooltips()
  G.SnapshotBags()
  G.SnapshotCharacter()
  if G.UI and G.UI.Briefing and db.settings.briefing then
    C_Timer.After(4, G.UI.Briefing)
  end
  if G.UI and G.UI.Tracker then
    C_Timer.After(5, G.UI.Tracker)
  end
  if G.UI and G.UI.MinimapButton then
    C_Timer.After(1, G.UI.MinimapButton)
  end
end

function handlers.PLAYER_LOGOUT()
  if not me then return end
  -- the containers may already be unloaded: an empty read keeps the last snapshot
  local bags, greens, bound = {}, {}, {}
  ReadBags(0, NUM_BAG_SLOTS or 4, bags, greens, bound)
  if next(bags) then
    me.inventory.bags, me.inventory.greens, me.inventory.bound = bags, greens, bound
    me.inventory.updated.bags = Now()
  end
  local gold = GetMoney()
  if type(gold) == "number" and gold > 0 then me.gold = gold end
end

-- (Forever's bank tabs change through the bag events: re-read while the bank is open, once a burst)
local bankTimer
local function SnapshotBankSoon()
  if bankTimer then return end
  bankTimer = true
  C_Timer.After(1, function()
    bankTimer = nil
    -- (a closed bank reads as empty: never then)
    if ctx.bank and not (BankFrame and BankFrame.IsShown and not BankFrame:IsShown()) then G.SnapshotBank() end
  end)
end
function handlers.BAG_UPDATE_DELAYED() SnapshotBagsSoon(); if ctx.bank then SnapshotBankSoon() end end
function handlers.BANKFRAME_OPENED() ctx.bank = true; C_Timer.After(0.5, G.SnapshotBank) end
function handlers.BANKFRAME_CLOSED() ctx.bank = false end
function handlers.PLAYERBANKSLOTS_CHANGED() if ctx.bank then SnapshotBankSoon() end end
function handlers.PLAYER_LEVEL_UP() C_Timer.After(1, G.SnapshotCharacter) end
function handlers.SKILL_LINES_CHANGED() C_Timer.After(1, G.SnapshotCharacter) end
function handlers.ZONE_CHANGED_NEW_AREA() C_Timer.After(1, G.SnapshotCharacter) end

function handlers.MAIL_SHOW()
  ctx.mail = true
  -- the mailbox he used last: the Next press's "Mailbox" errand pins it
  local here = G.HerePoint()
  if here then db.houses.mailWhere = here end
end
function handlers.MAIL_CLOSED() ctx.mail = false; mailCache = {}; taking = nil end
function handlers.MAIL_INBOX_UPDATE()
  G.SnapshotMailItems()
  G.CacheInbox()
end
function handlers.CLOSE_INBOX_ITEM(index) G.MailClosed(index) end
function handlers.UPDATE_INVENTORY_DURABILITY()
  -- the repair went through: the cost dropped
  if ctx.repairAt and type(ctx.repair) == "number" then
    local after = Safe(GetRepairAllCost)
    if type(after) == "number" and after < ctx.repair then ctx.repair = ctx.repair - after end
  end
end
function handlers.UI_ERROR_MESSAGE(_, text)
  if type(text) == "string" and text == ERR_NOT_ENOUGH_MONEY then
    ctx.repairAt, ctx.taxiAt = nil, nil
  end
end
function handlers.AUCTION_CANCELED(auctionID)
  if G.AuctionCancelled(auctionID) then G.Changed("sales") end
end

function handlers.MERCHANT_SHOW()
  ctx.merchant = true
  CaptureMerchantSoon()
end
function handlers.MERCHANT_UPDATE() CaptureMerchantSoon() end
function handlers.MERCHANT_CLOSED() ctx.merchant = false end

function handlers.TRAINER_SHOW()
  ctx.trainer = true
  C_Timer.After(0.5, G.CaptureTrainer)
end
function handlers.TRAINER_UPDATE() C_Timer.After(0.5, G.CaptureTrainer) end
function handlers.TRAINER_CLOSED() ctx.trainer = false end

-- Every search's results, whoever asked (ours, his, Auctionator's): the live
-- tiers every page reads, so a sold-out deal drops at once.
local function SearchResults(kind, arg)
  if kind == "commodity" then
    local id = tonumber(Plain(arg))
    if id then G.TierResults(id, nil, "commodity") end
  else
    local id = type(arg) == "table" and tonumber(Plain(arg.itemID)) or nil
    if id then
      if tierBusy == id then G.TierResults(id) else G.TierResults(id, arg, "item") end
    end
  end
end
function handlers.COMMODITY_SEARCH_RESULTS_UPDATED(itemID) SearchResults("commodity", itemID) end
function handlers.COMMODITY_SEARCH_RESULTS_ADDED(itemID) SearchResults("commodity", itemID) end
function handlers.ITEM_SEARCH_RESULTS_UPDATED(itemKey) SearchResults("item", itemKey) end
function handlers.ITEM_SEARCH_RESULTS_ADDED(itemKey) SearchResults("item", itemKey) end
function handlers.AUCTION_HOUSE_THROTTLED_MESSAGE_DROPPED()
  if tierBusy then table.insert(tierQueue, 1, tierBusy); tierBusy = nil; C_Timer.After(3, TierNext) end
end
function handlers.AUCTION_HOUSE_SHOW()
  ctx.ah = true
  Safe(G.DetectHouse)
  P.Invalidate()
  G.tiers = {}
  C_Timer.After(4, G.FetchTiers)
  C_Timer.After(1.5, QueryOwned)
  G.Changed("prices")
end
function handlers.AUCTION_HOUSE_CLOSED()
  ctx.ah = false
  active = nil
  pendingPosts = {}
  G.Changed("prices")
end
function handlers.OWNED_AUCTIONS_UPDATED() G.SnapshotAuctions() end
function handlers.AUCTION_HOUSE_AUCTION_CREATED()
  ctx.ahEvent, ctx.ahEventAt = "post", GetTime()
  C_Timer.After(1.5, QueryOwned) -- the new post shows in the owned list, and is recorded
end
function handlers.COMMODITY_PURCHASE_SUCCEEDED() ctx.ahEvent, ctx.ahEventAt = "buy", GetTime() end
function handlers.COMMODITY_PRICE_UPDATED(_, total) ctx.commodityTotal = tonumber(total) end
-- COMMODITY_PURCHASED(itemID, quantity): the buy call is done with the units; the
-- last quoted total is its price until the buyer mail says exactly
function handlers.COMMODITY_PURCHASED(itemID, quantity)
  ctx.ahEvent, ctx.ahEventAt = "buy", GetTime()
  G.CompleteBuy(itemID, quantity, ctx.commodityTotal, false)
  G.MailBound(itemID, quantity)
  ctx.commodityTotal = nil
  if G.Buy and G.Buy.Purchased then G.Buy.Purchased(itemID, quantity) end
end
-- AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID): an item bought outright; the
-- item is the call whose search is open, the price the bid placed
function handlers.AUCTION_HOUSE_PURCHASE_COMPLETED(auctionID)
  ctx.ahEvent, ctx.ahEventAt = "buy", GetTime()
  local bid = bids[auctionID]
  bids[auctionID] = nil
  if bid and bid.id then
    G.CompleteBuy(bid.id, bid.qty or 1, bid.amount, false)
    G.MailBound(bid.id, bid.qty or 1)
  elseif active and active.call then
    G.CompleteBuy(active.id, 1, bid and bid.amount or nil, false)
    G.MailBound(active.id, 1)
  end
  if G.Buy and G.Buy.Purchased then G.Buy.Purchased(bid and bid.id, bid and bid.qty or 1, auctionID) end
end

function handlers.TRADE_SKILL_SHOW() CaptureRecipesSoon() end
function handlers.TRADE_SKILL_LIST_UPDATE() CaptureRecipesSoon() end

function handlers.PLAYER_MONEY() OnMoney() end
function handlers.LOOT_OPENED() Safe(G.LootOpened) end
function handlers.UNIT_SPELLCAST_SUCCEEDED(unit, _, spellID)
  if unit ~= "player" then return end
  local name = C_Spell and C_Spell.GetSpellName and Safe(C_Spell.GetSpellName, spellID) or (GetSpellInfo and Safe(GetSpellInfo, spellID))
  local skill = type(name) == "string" and GATHER_SPELLS[name] or nil
  if skill then
    lastGather = { skill = skill, at = GetTime() }
  else
    local info = C_TradeSkillUI and C_TradeSkillUI.GetRecipeInfo and (TradeSkillFrame or ProfessionsFrame) and Safe(C_TradeSkillUI.GetRecipeInfo, spellID)
    if type(info) == "table" and Plain(info.learned) then
      Safe(G.OnCraftCast, spellID, true)
    else
      -- a window shown without the recipe API's word: a cast of a recipe he captured (by id, else name)
      for _, frame in ipairs({ TradeSkillFrame, ProfessionsFrame, CraftFrame }) do
        if type(frame) == "table" and frame.IsShown and frame:IsShown() then Safe(G.OnCraftCast, spellID) break end
      end
    end
  end
end
function handlers.CHAT_MSG_CHANNEL(text, sender, _, _, _, _, zoneChannelID)
  Safe(G.TradeLine, text, sender, zoneChannelID)
end
function handlers.CHAT_MSG_MONEY(text)
  local copper = M.ParseMoney(text, moneyWords)
  if copper then
    G.FarmMoney(copper)
    ctx.loot = copper
    C_Timer.After(1, function() if not pendingMoney then ctx.loot = nil end end)
  end
end
function handlers.QUEST_TURNED_IN(_, _, money)
  -- the reward is exact; the purse delta skips it
  if type(money) == "number" and money > 0 then
    M.Record(G.MoneyStore(), M.Day(Now()), "in", "quest", money)
    M.LedgerAdd(skips, money, GetTime())
    G.Changed("money")
  else
    ctx.quest = GetTime()
  end
end
function handlers.CHAT_MSG_SYSTEM(text) OnSystemMessage(text) end
function handlers.GET_ITEM_INFO_RECEIVED() G.Changed("items") end

events:SetScript("OnEvent", function(_, event, ...)
  local handler = handlers[event]
  if handler and (db or event == "PLAYER_LOGIN") then
    local ok, err = pcall(handler, ...)
    if not ok and db and db.settings.debug then Print(event .. ": " .. tostring(err)) end
  end
end)
for event in pairs(handlers) do
  pcall(events.RegisterEvent, events, event)
end

if type(MerchantFrame_UpdateMerchantInfo) == "function" then
  hooksecurefunc("MerchantFrame_UpdateMerchantInfo", function() Safe(G.UpdateMerchantBadges) end)
end

---------------------------------------------------------------------------
-- Public API and /goblin
---------------------------------------------------------------------------

function G.Open(page) if G.UI then G.UI.Open(page) end end
function G.Toggle(page) if G.UI then G.UI.Toggle(page) end end

-- The one tracker switch (slash, key binding, minimap right-click): a
-- tracker turned on shows unfolded.
function G.ToggleTracker()
  if not db then return end
  db.settings.tracker = not db.settings.tracker
  if db.settings.tracker then db.settings.trackerCollapsed = nil end
  Print("tracker " .. (db.settings.tracker and "on" or "off"))
  if G.UI and G.UI.Tracker then G.UI.Tracker() end
end

-- Key bindings (Bindings.xml): the pad's bumpers can carry these.
BINDING_HEADER_TENMINUTEGOBLIN = "Ten Minute Goblin"
BINDING_NAME_TENMINUTEGOBLIN_TOGGLE = "Goblin window"
BINDING_NAME_TENMINUTEGOBLIN_MODE_UP = "Mode up"
BINDING_NAME_TENMINUTEGOBLIN_MODE_DOWN = "Mode down"
BINDING_NAME_TENMINUTEGOBLIN_TRACKER = "Call tracker"

SLASH_TENMINUTEGOBLIN1 = "/goblin"
SLASH_TENMINUTEGOBLIN2 = "/tmg"
SlashCmdList.TENMINUTEGOBLIN = function(text)
  text = (text or ""):lower():gsub("^%s+", ""):gsub("%s+$", "")
  if not db then return end
  if text == "debug" then
    db.settings.debug = not db.settings.debug
    Print("debug " .. (db.settings.debug and "on" or "off"))
  elseif text == "mode" then
    Print("mode " .. L.MODES[G.Mode()])
  elseif text == "scan" then
    G.StartScan()
  elseif text == "tracker" then
    G.ToggleTracker()
  elseif text == "minimap" then
    db.settings.minimap = db.settings.minimap == false
    Print("minimap button " .. (db.settings.minimap == false and "off" or "on"))
    if G.UI and G.UI.MinimapButton then G.UI.MinimapButton() end
  elseif text:match("^keep") or text:match("^unkeep") then
    -- /goblin keep [item link]: that item, else the one under the mouse
    local id = ItemIDFromLink(text) or tonumber(text:match("(%d+)$"))
    if not id and GameTooltip and GameTooltip.GetItem then
      local _, link = Safe(GameTooltip.GetItem, GameTooltip)
      id = ItemIDFromLink(link)
    end
    if id then
      G.Keep(id, not text:match("^unkeep"))
      Print((text:match("^unkeep") and "Sells again: " or "Kept: ") .. (G.ItemName(id) or id))
    else
      Print("Keep: link an item")
    end
  elseif text == "house" then
    -- what the last auction house told: which house, and why (docs/DESIGN.md)
    local last = db.houses.last
    if type(last) == "table" then
      Print("House " .. tostring(last.kind) .. " \194\183 " .. tostring(last.why) .. " \194\183 " .. tostring(last.npcName or "?")
        .. " (" .. tostring(last.npcFaction or "no faction") .. ") \194\183 " .. tostring(last.subzone or "") .. " " .. tostring(last.zone or ""))
      local found = {}
      for name, v in pairs(last.probe or {}) do table.insert(found, name .. "=" .. tostring(v)) end
      table.sort(found)
      Print("API: " .. (#found > 0 and table.concat(found, ", ") or "nothing on cut / faction / neutral"))
    else
      Print("House: open an auction house first")
    end
    local cuts = {}
    for pct, n in pairs(db.houses.cuts or {}) do table.insert(cuts, pct .. "% x" .. n) end
    table.sort(cuts)
    if #cuts > 0 then Print("Cuts seen: " .. table.concat(cuts, ", ")) end
  elseif text == "look" or text:match("^look%s") then
    -- /goblin look [legacy | clean]: the window's look (CleanSkin.lua), else the other one
    local name = G.SetLook and G.SetLook(text:match("^look%s+(%a+)"))
    if name then Print("look " .. name) end
  elseif text == "briefing" or text == "tooltip" then
    db.settings[text] = not db.settings[text]
    Print(text .. " " .. (db.settings[text] and "on" or "off"))
  elseif text == "help" then
    Print("/goblin today | sell | buy | craft | favor | money | scan | tracker | briefing | tooltip | look | house")
  elseif text ~= "" and ({ today = 1, sell = 1, buy = 1, deals = 1, vendor = 1, craft = 1, ledger = 1, favor = 1, crates = 1, writs = 1, money = 1 })[text] then
    G.Open(text)
  else
    G.Toggle()
  end
end
