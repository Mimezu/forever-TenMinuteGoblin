# Contract: what Ten Minute Goblin writes and reads

The single definition of the fields. Other agents (the hourly analyser, WoW Helper,
ForeverNames) depend on it. Money in copper, times are `time()` (unix seconds),
item ids are numbers. Auctionator keys are strings: `"3860"`, or `"gr:15417:of the Monkey"`
for a random-suffix green.

## SavedVariables: `TenMinuteGoblinDB` (account-wide file)

```lua
TenMinuteGoblinDB = {
  version = 1,
  mode = 1 | 2 | 3,                 -- Adventure / Detours / Goblin (account-wide)
  settings = { showUnproven = bool, briefing = bool, tooltip = bool, debug = bool,
               tracker = bool (default true), trackerCombat = bool (hide in combat, default true),
               trackerCollapsed = bool, trackerPoint = { point, nil, relPoint, x, y },
               minimap = bool (false hides the minimap button), minimapAngle = degrees },

  lots = {                          -- cost basis per item, newest first, at most 20 lots; buys within 5 min merge
    [itemID] = { { q = units left, c = their total cost, t,
                   made = true (a craft: the mats' lots rolled up) | gathered = true (free, flagged) }, ... },
  },                                -- a sale consumes the oldest lots first; posts carry `basis` (the cost of what sold)
  buyLots = {                       -- 0.16.3: AH units lotted at the purchase, waiting for their invoice
    [itemID] = { n = units, t },    -- (the invoice lots only the rest; dropped after two days)
  },
  farm = {                          -- the last 30 outings, out of town and out of instances
    { zone = uiMapID, skill = "Mining" | "Fishing" | "Herbalism" | "Skinning" | "Loot", seconds = active,
      items = { [itemID] = qty }, money = copper looted, t = start },
  },                                -- a session ends after 5 min idle or in town; under 5 min it is dropped
  demand = {                        -- trade / general / LFG lines with item links, 48 h, data only
    [itemID] = { asks = WTB lines, offers = WTS lines, lastPrice = copper | nil, seller = last WTS sender, t },
  },

  keep = { [itemID] = true },       -- never sell: marked Keep by the player (the analyser honours it);
                                    -- the addon also never sells his tools, fishing poles, the
                                    -- hearthstone, quest or bound items (L.NEVER_SELL / KeepReason)

  seen = {                          -- every call shown to the player, 14 days (the day list)
    [callId] = { t = first shown, name, act, key = advice list, qty, price, gain, id = itemID, who },
  },

  chars = {                         -- per character, key = "name-lastname" lowercased
    ["alberich-lastname"] = {       -- (Forever puts the last name in the realm slot;
      name, class, level, gold,     --  GetRealmName can be empty; fallback: GUID)
      seen = t, zone = mapID, zones = { [mapID] = t },
      guid = UnitGUID,                -- 0.16.4: owner stamp; another GUID = a copied record: its data is reset
      professions = { [name] = { skill, max, t } },
      recipes = {                   -- captured when a profession window opens
        [profession] = {            -- "Blacksmithing", "Cooking", "Mining" (Smelting) ...
          [recipeKey] = {           -- recipeID as a string, or "n:<name>" on the classic API
            name, icon, out = itemID, n = made per craft,
            r = { { id = itemID, q = n, alt = { itemID, ... } | nil }, ... }, t = captured,
                                     -- alt: the slot's other reagents (0.14.0; the Craft page prices the cheapest)
            skill = true | nil,      -- still teaching (orange / yellow) when captured
            diff = 0..3 | nil,       -- relativeDifficulty at capture (0 orange, 1 yellow, 2 green, 3 grey)
            at = skill level at capture, cd = seconds of cooldown left at capture | nil,
            cdr = true | nil,        -- a cooldown recipe (a day cooldown or charges seen), 0.14.0
            grey = skill | nil,      -- the grey level, only if the client tells (retail maxTrivialLevel; not seen on Forever)
          },
        },
      },
      trainers = {                  -- what a trainer offered (TRAINER_SHOW)
        [npcID] = { name, map, seen, services = {
          [serviceName] = { kind = "available"|"unavailable"|"used", cost, skill, level, item = itemID|nil } } },
      },
      inventory = {                 -- bank = Forever's bank tabs (C_Bank.FetchPurchasedBankTabIDs) + keyring;
                                    -- mail also counts house purchases the moment they are bought
        bags = { [itemID] = count }, bank = { [itemID] = count }, mail = { [itemID] = count },
        auctions = { [itemID] = { n = count, price = unit buyout } },
        bwAuctions = { same },       -- his auctions at the Blackwater house (0.15.0; both count as held)
        greens = { ["gr:ID:suffix"] = count },   -- bag greens by Auctionator key
        updated = { bags = t, bank = t, mail = t, auctions = t },
      },
      posts = {                     -- every auction posted, 90 days
        { id = auctionID, item, key ("gr:ID:suffix" for a green, from the post hook's link), link,
          qty, stack, unit, bid, buyout, dur = hours (2/8/24),
          house = "blackwater" | nil (his faction's), cutPct = the cut the sale's invoice paid, in percent (0.15.0),
          dep = deposit (exact from CalculateItemDeposit / CalculateCommodityDeposit at post time,
                or from the seller invoice when sold), est = true while estimated,
          t = posted (approx = true when back-dated from an auction first seen on the owned list),
          state = nil | "gone" | "sold" | "expired" | "cancelled", e = ended, gone = t,
          -- gone: it left the owned list (AUCTION_CANCELED fires for sales and expiries too on
          -- this client); the sale / expiry mail resolves it. cancelled = C_AuctionHouse.CancelAuction.
          soldQty = units sold so far (a commodity sells in parts; the owned list's quantity
                    drop raises it too), mailSold = units the sale mails paid for (the post
                    closes when mailSold reaches qty; before 0.16.3, soldQty),
          basis = the lots' cost of what sold (summed over the parts),
          got = gross copper, net = gross - the house's cut (summed over the parts), back = qty returned },
      },
      -- Sold / expired are read when the mail is consumed (CLOSE_INBOX_ITEM; the mail is read
      -- again at the take call, since the indices shift once it is gone). AUCTION_CANCELED
      -- closes a post; its "Auction cancelled" mail only fills in `back`. Never an owned-list diff.
    },
  },

  merchants = {                     -- account-wide, keyed by number
    [npcID] = { name, map = mapID, x, y (0..1), seen = t,
      items = { [itemID] = { cost = per unit, stack, limited = stock left | nil } } },
  },
  visited = { [npcID] = t },        -- Visit list ticked (counts for a day)

  houses = {                        -- 0.15.0: live readings per auction house; 0.17.0: top-5 tiers
    faction = { items = { [itemID] = { low = others' lowest unit (nil: sold out), q = others' units, at,
                                       tiers = { { p, n }, ... } } },   -- top 5 live price tiers (others' units)
                where = { map, x, y (0..100), zone, t } },   -- where he last opened it (Next pins it)
    blackwater = { same },          -- the neutral Blackwater house (15% cut), kept apart: never a faction "now"
    cuts = { [percent] = sales },   -- the cut each seller invoice paid (5 at his house, 15 at Blackwater)
    last = { kind = "faction" | "blackwater", why, at, npc, npcName, npcFaction, zone, subzone, map,
             probe = { [C_AuctionHouse getter] = answer }, cut, api },   -- what the last AH open told
    mailWhere = { map, x, y },      -- the mailbox he last used
    factionOf = "Horde" | "Alliance",  -- 0.16.4: the side `faction` and `mailWhere` hold (older data: Horde)
    sides = { [side] = { house = { same as faction }, mailWhere } },  -- the other side's, until it logs in
  },                                -- readings older than 14 days go

  sales = { [itemID] = { c = chat lines, m = mails, last = t, price = last amount, name } },
  salesByName = { [name] = itemID },

  calls = {                         -- the one call-state store (account-wide), 90 days
    [callId] = { state = "done" | "pass" | "later", t, done = t | nil,
      id = itemID, qty, paid = copper,
      bought = units bought at a merchant so far (visit calls; the row shows qty - bought,
               capped by the stock he saw there; done when it reaches 0),
      got = gross sale copper, gross = the same, net = exact from the seller invoice (gross - consignment;
            the analyser uses net), paidExact / qtyExact = from buyer invoices when they arrive,
      -- a buy call completes from any purchase path: units in the bags, COMMODITY_PURCHASED
      -- (quantity; the last quoted total as paid), AUCTION_HOUSE_PURCHASE_COMPLETED (the bid
      -- placed), or the buyer invoice by mail (exact cost and units),
      from = buy callId, sold = t, soldQty,
      sellAt, sellBy, flip = true (a flip bought: its plan, kept at done; 0.15.0),
      basis = copper (a craft call: the mats' cost of what he made, when known),
      act = "post" (a post call done since 0.16.0), expired = t | cancelled = t, back = units returned
            -- (0.16.0: the post's end, from its expiry or cancel mail, reaches the newest done post
            --  call of the item that never sold; older ids made by the sell list match by "sell:") },
  -- a craft call is done when he makes the item (0.13.0): the profession cast of its recipe
  -- (by recipe id, else the recipe's name), or the product arriving in the bags within 30 s of a
  -- profession cast while the call is open (never at the house, mailbox or a merchant); qty adds up.
  },
  -- Pass hides that call id for good (the analyser reissues a new id after its
  -- cooldown). Later hides it for the session. "Show again" deletes the outcome.

  fills = {                         -- 0.16.0: every buy and post the addon's presses made, newest last,
                                    -- 200 rows / 30 days; what the press planned against what the house did
    { kind = "buy" | "post", t, id = itemID, call = callId | nil, key = "call" | "deal" | "flip" | "house" (buys),
      units = bought / posted (0 when nothing happened), planUnits,
      planned = the plan's copper (a buy: its cost; a post: the client's deposit),
      paid = what the purse lost (nil when unread: posts in flight overlapped), slip = paid - planned,
      price = the post's unit price, ok = true when the house did what the press planned },
  },
  -- A buy's row is written by its receipt (the gold and the units against the plan, 1-5 s after the
  -- press); a post's when the house acknowledges it (AUCTION_HOUSE_AUCTION_CREATED, then 0.5 s for the
  -- purse) or refuses it (AUCTION_HOUSE_SHOW_ERROR, or no word in 5 s: units 0, ok false, the item back in
  -- the queue). ok with slip 0 on every row means the plan told the truth.

  money = {
    chars = { [charKey] = {         -- per character; the page sums them for "All"
      days = { [dayNumber] = { ["in:ah"] = c, ["out:repair"] = c, ... } },   -- 90 days
      weeks = { [weekNumber] = { same keys } },                             -- older
      hours = { [hourNumber] = gold },  -- the hour's last purse reading, 48 h (Money's Today line), 0.15.0
      guid = UnitGUID,                  -- 0.16.4: owner stamp; another GUID = copied: emptied
      eod = { [dayNumber] = gold },     -- the day's last purse reading, 400 days; a day without one is the
                                        -- next day's less that day's net (Money's gold line)
    } },
    flips = { [itemID] = { bought, sold, buys, sales } },
    ledgerFix = dayNumber,          -- 0.7.0 first ran: mail gold before this day may hold sales twice (Money shows "?")
  },
}
```

Day number = `floor(time / 86400)` (UTC); week = `floor(day / 7)`.
Categories, in: `ah vendor loot quest mail other`; out: `ahbuy deposit depositlost vendor
repair flight training postage cod other`. A COD paid at the mailbox is `out:cod`. An
"Outbid on" mail's money is taken off `out:ahbuy` (the bid it returns), never income.
Exact figures: a sale's `in:ah` is the invoice's net (bid minus consignment; the bid is the sale
price, a buyout being a bid at the buyout); its deposit refund is taken off `out:deposit` (newest
days first), never income; `in:quest` is QUEST_TURNED_IN's money. An exact figure and its purse
delta meet in either order (within 10 s; mail money 120 s, a whole inbox opened at once trails): the
delta is skipped, or, settled first, taken back out. Every take of a money mail is noted with what
the mail was (a sale or a letter), and the purse delta is booked `in:ah` or `in:mail` by that note,
never by the flag the last take left behind; a sale's invoice then replaces the figure with its net.
An expiry moves the post's deposit from `out:deposit` to `out:depositlost` (nothing is spent twice).
`money.flips` bought = buyer invoices and merchant purchases of items worth reselling; sold = seller
invoices.

## Read: `TenMinuteGoblinData` (generated addon, optional)

```lua
TenMinuteGoblinData = {
  version = 1, updated = <unix>, source = "auctionator" | "api" | "tsm",
  rules = { cut, minGain, minLot, lotSize, minDays, minQty, maxSpread, maxAge, buyRatio,
            vendorRatio, flipMinGain, merchantMinGain, craftMinProfit, craftMargin,
            holdBelow, postAbove, fastCoverage, buyBelow, minConf,
            craftMinRate, craftMinSold,                        -- no Make under this region sale rate / sold a day (0.35 / 2)
            craftMinBatchProfit, craftMinUnitProfit, craftBatchMax, -- 0.17.0: batch-profit craft rule (50s batch, 50c unit, max 40)
            resetMinMargin, resetMinGain, resetShare, deMinMargin,  -- 0.17.0: order-book reset & disenchant flip rules
            skillChance = { orange, yellow, green, grey },     -- a skill point's chance by colour (fallback 1 / 0.75 / 0.25 / 0)
            itemVerdicts = { [itemID] = { nocraft, craftMinLow, sellMax, vendor, nobuy } },
                                                               -- nocraft: never Make; craftMinLow: Make only while the low is at it
            flipMinConf,                                       -- a live buy-to-flip needs this much confidence
                                                               -- (minConf is only the floor the analyser forecasts from); fallback 0.6
            deposit = { [2] = 0.05, [8] = 0.20, [24] = 0.60 },
            bigDeal = copper },                                 -- a row event (helper card) needs this gain
  -- deposit: share of the vendor price per unit by duration (measured 5% / 20% at 2 h / 8 h)
  budget = copper,
  budgets = {...}, conf = {...}, weights = {...},          -- read through, not used yet
  items = { [itemID] = { usual, now, low, high, q, days, sold, sells = "fast"|"slow", trend,
                         post, floor, best, risk, held, note,
                         name,                       -- shown before the client has the item cached
                         level | anchor,             -- the analyser's usual: replaces Auctionator's on Deals
                         speed = "dead" | ..., band = "crashing" | ..., poison = bool, tiny = bool,
                         fc = { target, days, by = unix | "Fri", conf = 0..1 | percent, low, why },
                         trust = "Sure" | "Likely" | "?", trustWhy = "Steady seller" | "Bait listing" | ...,
                         sellMax = copper,
                         sellMaxHard = true | nil,   -- 0.17.0: true = strict cap even over deep market walls
                         buyBelow = copper } },      -- 0.17.0: max profitable buy price from catalyst/event plays
  -- trust: how far the item's numbers can be believed (the analyser: 100 minus penalties, Sure >= 75,
  -- Likely >= 45). The Buy page shows the word on every row (the reason in the tooltip); a "?" item is
  -- never a buy row, deal or vendor flip (only under Show all). A vendor flip without a word reads Sure.
  -- sellMax: the most a sell or post may ask (a spike or a bait low posts at 1.3 x the level). No
  -- price the addon asks goes above it: the Sell page's post price (L.PostPrice), a live repriced
  -- post (L.Reprice), a live sell (L.LiveSell), and any open post call's price.
  -- fc: the forecast. Flip calls read "Buy 5 X under 19s · sell ~45s Fri" (tooltip: "+1g 30s if
  -- it rises · conf 70%"); hold calls "Hold X · ~14s Thu"; item tooltip "Forecast ~14s by Thu
  -- (70%)". A held lot shows On track / Sell now (live >= target) / Below floor · sell (live <
  -- low) / Late (past by). Live scans make calls on the spot: a flip "live:buy:<id>" when the
  -- live price <= target x rules.buyBelow and conf >= rules.flipMinConf, the item sells (speed
  -- fast / ok), the target sits within 1.5x its anchor / level (wilder is noise) and the lot
  -- spends at most a quarter of `budget`; a sell "live:sell:<id>" when a held item's live price
  -- reaches the target. Their outcomes live in `calls` under those ids like any call. The item
  -- tooltip says "weak" under flipMinConf and shows `fc.n` ("2 days") when the analyser sends it.
  -- Deals: an item the analyser calls dead, crashing, poison, tiny or without a sells word is
  -- never a live deal; nothing over `budget` per unit; slow sellers only under Unproven or
  -- at <= 25% of the budget; the analyser's buy calls list first. Hidden rows are counted.
  advice = {
    sell = {...}, hold = {...}, buy = {...}, vendor = {...}, craft = {...}, farm = {...},
    learn = {...},                                         -- optional; learn calls may also ride in craft
    events = { { name, days, items, calls }, ... },        -- 0.17.0: upcoming catalyst events (<= 7 days)
    notes = { "short line", ... },                         -- at most 3 shown
    quiet = { [kind] = { w, issued, done } },              -- call kinds he ignores (vendor, visit, craft, niche; never
                                                           -- buy or hold: flips are proven on paper instead);
                                                           -- their rows carry quiet = true
    shadow = { n, wins, gold, best = { name, gold },       -- skipped flips followed on paper (7 days): Today's line
               calls = { [callId] = gold | { gold, state } } },  -- "Skipped 5 flips · 3 would win · +2g 10s"; `calls`
                                                           -- (optional, read when sent) puts "would +40s" on the day list
    plans = { [1] = plan, [2] = plan, [3] = plan },        -- one plan per mode (the slider changes it live)
    plan = { order = { callId, ... }, mins, gain, gph },  -- the Goblin plan, used in mode 3 when plans[3] is absent
    -- The brief shows the plan's own mins / gain / gph; once calls are done, their mins and
    -- gain (from the plan's own rows, whatever the sheet shows) come off. All done: no brief.
    -- A plan drives the brief "Plan · ~N min · +X · ~Y/h" (login card, Today, tracker
    -- header); the tracker lists its order first, then "More n".
  },
  -- VendorMark(npc) is nil for a vendor he visited today; a live mark values items at `anchor`
  -- (else `level`), never a listing, and skips dead / nobuy items and items he holds unsold.
  vendors = { [npcID] = { gain, items = { itemID, ... }, why, tier,
                          name, zone, map, x, y, item, itemName } },  -- the seller and its best item
  nobuy = { [itemID] = "reason" | { why } },               -- never a deal; the reason shows in the tooltip
  -- Craft (0.14.0, the old Ledger): batches (what the house takes in three days: perDay x 3, else
  -- fast 10 / slow 2) priced on the live tiers, else usual x depth; the product is worth the best of
  -- the house after the cut, the vendor and DE (an enchanter on the account); items[id].tsm.regionSale /
  -- regionSold and rules.itemVerdicts block a Make (Wait); a craft call with signal Wait / Skip stays
  -- hidden. Level up: per profession of his, the cheapest point (cost / chance), "+profit" when it pays.
  -- The product sells for `anchor` (realised sale), else min(live, level), else usual;
  -- `perDay` (or sold / 7) is "Sells ~N/day". Rows show Make, Skill-up (a teaching recipe that
  -- costs <= rules.skillCost after selling), or a reason instead of Wait: Small gain, Thin
  -- margin, Slow seller, Unproven, Dead, Cost ?, Loss. Only Make and Skill-up show by default.
  -- Every view shows rows with an action only; "Show all (N)" (session-only) reveals the rest.
  -- Deals: an item without a verdict in `items` is Unproven (hidden by default); "Usual" for
  -- buying is `anchor` (realised sale price), else `level`, never a listing price; Fast / Slow
  -- is `speed` ("fast" | "slow" | "dead"), never a live proxy.
}
```

A row of an advice list (a call):
`{ call = id, act, id = itemID, recipe, name, qty, price, until, tier = 1|2|3, mins, gain,
why, note, who = charKey, where = "AH" | vendor and zone, hold = "sell later", from = buy callId,
quiet = true, spend = copper }`.
`quiet`: a kind he ignores. Today hides open quiet rows: they fold into one "N more" line;
quiet calls never take one of the mode's slots. The Buy page lists
quiet buy calls like any other. `spend` (buy calls): the most the Buy press may spend on the call;
without it one buy spends at most a quarter of his gold.
`act`: buy, post, hold, craft, visit, farm, vendor, learn ("Get"), mail ("Send").
A flip is a buy call with `sellAt` / `sellBy` (and `hold = "sell later"`): one line, "Buy 10 Iron Bar ≤ 9s
→ sell ~14s by Fri · +40s". Once bought, `calls[id]` keeps `sellAt`, `sellBy`, `flip = true`, and Today
shows "Iron Bar ×10 · Holding · sell Fri" until its sell call (`from`) arrives. A hold call reads
"Hold Mithril Bar · sell ~14s by Thu" and needs no press. Each call row acts (0.15.0): a buy row is the
Buy press (check, then buy), a post row posts that item at the house, a craft row tracks its batch's mats
in Mastercraft, a vendor row sells at the merchant. Missing
A buy call asks for qty minus what he can reach (bags, bank, mail of every character; not the
house); at the house the live tiers of the open buy calls (SendSearchQuery per item, at most 20,
throttle-aware) price and cap it ("Have 8", "12 listed under the max" in the tooltip). A merchant
unit price he saw himself beats the vendor cache. Craft Skill-up rows order orange, yellow, cheapest.
`act` means the list's verb; missing `tier` means 1 (a visit is always at least tier 2). A visit
row names what to buy (`name`/`id`, `qty`, `price`, or `items = { { id, name, qty, price } }`);
several visit calls at one `npc` show as one row ("Buy 3 items at Hagrus"), Done closes them all.
Post calls may carry `floor` (never post
under it) and `dur` (hours; the Sell page posts with the nearest the client offers, else 8 h for a
fast seller, 24 h otherwise). The Sell page's own price: the live lowest matched (his own lowest
matched, never cut under), floor = max(0.6 x level or usual, vendor / 0.95, `floor`, `items[id].floor`). The live house re-derives every call whose item has a newer live minimum: a post is
priced 1c under the live lowest (never under `floor`, else `items[id].floor`, else `fc.low`, else
level x holdBelow; a live lowest above the analyser's price lifts it), its gain recomputed; a
post under the floor becomes "Hold X · Low today" when he holds it, else hides; after 2 expiries of
the item in 14 days (his own posts, every character) a post says "Expired twice", never asks above
the live low, and becomes a vendor call when the vendor pays about what the house would net; a buy hides when
live > its max (qty capped by the units under it when known); a vendor call hides when the house
now pays more; craft calls show only when the Craft page's live verdict is Make or Skill-up (gain =
live profit x qty). Re-priced rows carry a small "live" / age marker. Flip calls carry `sellAt` / `sellBy`, hold
calls `sellAt` / `by`. Vendor, visit and learn calls carry `where = { npc, name, zone, mapId, x, y
(0..100 or 0..1), faction, limited }` (and may carry `npc`); the row shows "Name · Zone 47, 61 ·
limited" with a Pin button (C_Map.SetUserWaypoint, else TomTom, else the coordinates); a place he
visited himself (`merchants[npc]`) wins over the database. `note` ("If you have") and `risk`
("mid" | "high", also read from the item) show in small text. Farm and hold rows never
count in the brief's calls, minutes or gain. `test = true` marks a niche probe
(shown with a "Try" tag; `act = "test"` is read as a post probe). `mins` overrides the
addon's per-act minutes (buy 0.3, post 0.2, craft 1, visit 3, farm 10, vendor 1, learn 2).
Holds never use the mode's call cap (Adventure 4, Detours 8); they show as one "Hold n" line.
A post, hold or vendor call of an item the account holds nowhere (bags, bank, mail, auctions)
is not shown, not counted and not remembered in `seen`; it appears the moment the item does
(the analyser's "If you have"). The mode cap counts the calls he can carry out. Holds are
never tracker lines; an open hold sets the item's bag word to Hold, with the call's `why`.
The brief uses a plan's `mins`/`gain` while every call of its `order` is open, else the sum of
what is left of it.

Live tiers: the results of every search at the house are read (COMMODITY_SEARCH_RESULTS_UPDATED /
_ADDED, ITEM_SEARCH_RESULTS_UPDATED / _ADDED, HasFull*), whoever asked: the addon's own tier query,
the player's search, Auctionator's. Plain items only (a suffixed green or a pet is its own market).
A reading newer than the scan and the data addon is the item's "now" everywhere (Prices.lua `P.Now`);
a full reading with nothing listed means sold out (no "now": a deal or buy call drops at once).

The Buy press (0.13.0): press once, the row's item is checked against its live tier (asked only when
older than 5 min); the button reads "Buy 12 · ≤9s · +1g 40s". Press again within 15 s: one protected
call. Item auctions: one `PlaceBid` a press, the cheapest whole auction at or under the max, not his.
Commodities: `StartCommoditiesPurchase` on that press, `ConfirmCommoditiesPurchase` on the next, only
when the house's quote costs no more than the plan (every unit at or under the max). Max: a call's
`price` (a live flip: up to sellAt x buyBelow), a deal's usual x (1 - discount) within the budget, a
flip's vendor price - flipMinGain. Qty: the call's (what he still needs), a deal's lot, a flip: all
under the max. Never more than a quarter of his gold, else `spend`. A receipt line checks the gold and
the units (bags, else what the house reported for the mail) against the plan.

Live data wins while the auction house is open; otherwise the fresher of Auctionator's
scan and `updated` wins (the data addon only under 3 h old). "Now" is per item: any
Auctionator DB update (a full scan or a single Shopping search) stamps the items whose
minimum moved, and that live minimum beats the data addon's `now` when newer. The Craft page
prices reagents at the live minimum (his own stock at live × 0.95, vendor reagents at the
vendor) and the product at min(live now, `level`/`anchor`) × 0.95, and shows "Live" or the age.

## Public API (global `TenMinuteGoblin`)

- `VendorMark(npcID)` → nil or `{ gain, items, why }` (npcID number or string).
- Pages: today, sell, buy, craft, favor, money; the old keys still open theirs (deals and vendor: buy,
  ledger: craft, crates and writs: favor).
- `OnMarksChanged(fn)`: fn() when prices, merchants or the mode change.
- `Mode()` → 1 | 2 | 3. `ModeStep(±1)`. `Open(page)`, `Toggle(page)`: a page above; nil at the house, mailbox or a merchant opens Today (its Next).
- `Tracker()`: redraw the on-screen call tracker. `ShowAgain(callId)`: a passed or delayed call back.
- Key bindings (Bindings.xml, category AddOns): Goblin window, Mode up, Mode down, Call tracker.
  Bind them to the pad's bumpers for the mode.

## The Blackwater house (0.15.0)

At AUCTION_HOUSE_SHOW the addon decides which house he stands at (`L.HouseKind`, `/goblin house` prints it):
a C_AuctionHouse getter on the cut, a faction or "neutral" (every such getter's answer is stored in
`houses.last.probe`; none known on Forever yet), the auctioneer's `UnitFactionGroup("npc")` (Horde / Alliance:
his faction's house; "Neutral": Blackwater), the zone (Booty Bay, Gadgetzan, Everlook). Without a signal it is
his faction's house. At Blackwater the live tiers price only that house's own presses (Sell posts at its 15% cut,
Buy buys there); they never become an item's "now", never stamp Auctionator's minimums live and never price a
craft. Every reading goes to `houses[kind].items`. The item tooltip shows "Blackwater 1g 20s · 1g 2s after 15% ·
3h" while a reading is under 7 days old. Buy's "Other house" rows: buy here, sell at the other house, only when
both readings are under 24 h, the sale (the other house's lowest, at least 3 units listed) after its cut and the
24 h deposit (twice his faction's at Blackwater: not measured yet) beats the buy by 15%, the lot is a quarter of
what the other house lists (at most 20) and gains at least `minLot` (50s).
