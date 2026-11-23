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
  settings = { showUnproven = bool, briefing = bool, tooltip = bool, debug = bool },

  chars = {                         -- per character, key = "name-lastname" lowercased
    ["alberich-lastname"] = {       -- (Forever puts the last name in the realm slot;
      name, class, level, gold,     --  GetRealmName can be empty; fallback: GUID)
      seen = t, zone = mapID, zones = { [mapID] = t },
      professions = { [name] = { skill, max, t } },
      recipes = {                   -- captured when a profession window opens
        [profession] = {            -- "Blacksmithing", "Cooking", "Mining" (Smelting) ...
          [recipeKey] = {           -- recipeID as a string, or "n:<name>" on the classic API
            name, icon, out = itemID, n = made per craft,
            r = { { id = itemID, q = n }, ... }, t = captured,
          },
        },
      },
      trainers = {                  -- what a trainer offered (TRAINER_SHOW)
        [npcID] = { name, map, seen, services = {
          [serviceName] = { kind = "available"|"unavailable"|"used", cost, skill, level, item = itemID|nil } } },
      },
      inventory = {
        bags = { [itemID] = count }, bank = { [itemID] = count }, mail = { [itemID] = count },
        auctions = { [itemID] = { n = count, price = unit buyout } },
        greens = { ["gr:ID:suffix"] = count },   -- bag greens by Auctionator key
        updated = { bags = t, bank = t, mail = t, auctions = t },
      },
      posts = {                     -- every auction posted, 90 days
        { id = auctionID, item, key, qty, stack, unit, bid, buyout, dur = hours (2/8/24),
          dep = deposit, est = true when the deposit is estimated, t = posted,
          state = nil | "sold" | "expired" | "cancelled", e = ended, got = copper, back = qty returned },
      },
    },
  },

  merchants = {                     -- account-wide, keyed by number
    [npcID] = { name, map = mapID, x, y (0..1), seen = t,
      items = { [itemID] = { cost = per unit, stack, limited = stock left | nil } } },
  },
  visited = { [npcID] = t },        -- Visit list ticked (counts for a day)

  sales = { [itemID] = { c = chat lines, m = mails, last = t, price = last amount, name } },
  salesByName = { [name] = itemID },
  mailSeen = { [key] = t },         -- invoice dedupe, 40 days; key = "item|buyer|amount|expiry hour"

  calls = {                         -- the one call-state store (account-wide), 90 days
    [callId] = { state = "done" | "pass" | "later", t, done = t | nil,
      id = itemID, qty, paid = copper, got = copper, from = buy callId, sold = t, soldQty },
  },

  money = {
    chars = { [charKey] = {         -- per character; the page sums them for "All"
      days = { [dayNumber] = { ["in:ah"] = c, ["out:repair"] = c, ... } },   -- 90 days
      weeks = { [weekNumber] = { same keys } },                             -- older
    } },
    flips = { [itemID] = { bought, sold, buys, sales } },
  },
}
```

Day number = `floor(time / 86400)` (UTC); week = `floor(day / 7)`.
Categories, in: `ah vendor loot quest mail other`; out: `ahbuy deposit depositlost vendor
repair flight training postage other`.

## Read: `TenMinuteGoblinData` (generated addon, optional)

```lua
TenMinuteGoblinData = {
  version = 1, updated = <unix>, source = "auctionator" | "api" | "tsm",
  rules = { cut, minGain, minLot, lotSize, minDays, minQty, maxSpread, maxAge, buyRatio,
            vendorRatio, flipMinGain, merchantMinGain, craftMinProfit, craftMargin,
            holdBelow, postAbove, fastCoverage },          -- any subset; the rest falls back
  budget = copper,
  items = { [itemID] = { usual, now, low, high, q, days, sold, sells = "fast"|"slow", trend,
                         post, floor, best, risk, held, note } },
  advice = {
    sell = {...}, hold = {...}, buy = {...}, vendor = {...}, craft = {...}, farm = {...},
    notes = { "short line", ... },                         -- at most 3 shown
  },
  vendors = { [npcID] = { gain, items = { itemID, ... }, why, tier } },
}
```

A row of an advice list (a call):
`{ call = id, act, id = itemID, recipe, name, qty, price, until, tier = 1|2|3, mins, gain,
why, note, who = charKey, where = "AH" | vendor and zone, hold = "sell later", from = buy callId }`.
`act`: buy, post, hold, craft, visit, farm, vendor, learn ("Get"), mail ("Send"). Missing
`act` means the list's verb; missing `tier` means 1.

Live data wins while the auction house is open; otherwise the fresher of Auctionator's
scan and `updated` wins (the data addon only under 3 h old).

## Public API (global `TenMinuteGoblin`)

- `VendorMark(npcID)` → nil or `{ gain, items, why }` (npcID number or string).
- `OnMarksChanged(fn)`: fn() when prices, merchants or the mode change.
- `Mode()` → 1 | 2 | 3. `Open(page)`, `Toggle(page)`: today, deals, vendor, ledger, money.
