# Ten Minute Goblin

Gold for a player with little auction-house time. Claude makes the calls, you carry them out.

`/goblin` or the **Goblin** button on the auction house. Needs Auctionator.

## Pages

- **Today**: the call sheet. "Post 12 · 14s", "Visit Kazan". Done, Later, Pass per row.
  A post or hold shows only while you hold the item. "Sell 6 · +2g 10s" opens Sell, "Buy 3 · +2g"
  opens Buy; kinds you never do fold into "N more".
- **Sell**: your stuff: Post (price each, gain), Undercut, Vendor, Hold, Mail. One press, one action:
  **Post 2/6 · Mithril Bar ×20 · 31s** (Skip), **Repost** (cancels one undercut auction; back in the
  queue), **Collect** at the mailbox, **Sell** at a merchant. Price: the live lowest (your own matched),
  never under 60% of usual, the vendor or the analyser's floor: Hold.
- **Buy**: calls, deals, auctions under the vendor price, vendors worth a trip; a trust word per row
  (Sure, Likely; "?" only under Show all). Press once: live check, **Buy 12 · ≤9s · +1g 40s**.
  Again within 15 s: buy (a commodity: Buy, then Pay). Never over the max, a quarter of your gold
  at most; "Gone · now 12s" when it moved. A receipt checks the gold and the units.
- **Craft**: **Level up** on top, per profession: "Blacksmithing 212 · Mithril Spurs ×12 · 1g 20s per point"
  ("+profit" when the batch pays). Then your recipes: Make ×N (what the house takes in three days), Wait, Skip,
  DE, Vendor, CD. Batches are priced on the live listings, else usual + depth. Click: the batch's mats, less
  what the account holds, go to Mastercraft's tracker. In the profession window: "Make · +45s · buy below 9s".
- **Crates**: Waylaid Crates by cost per Merchant's Favor (crate + cheapest bundle, today's prices). Click one: its bundles, and the AH search.
- **Writs**: Craftsman's Writs by cost per reputation (writ + the item it asks, less the coin pouch), done today last; the receipt road (crates + Forged Delivery Receipt) on top to beat.
- **Money**: in, out, net by day; calls (wins in a row), flips, posts, stock worth; All or one character.
  Today's money line names the session's best sale.
- **Today's calls** (on Today): open, done, later, passed, expired; Show again; the last 7 days.

Mode slider on Today: **Adventure** (on your path), **Detours**, **Goblin** (everything).

## Everywhere

- Item tooltip: Usual, Today, **Post / Hold / Vendor / DE**, Cook / Smelt, Sells Fast / Slow / ?;
  "DE 45s" when an enchanter on the account can break it.
- Merchants: a coin and the gain on items worth reselling; **Sell 5 · 32s** beside the window
  (Vendor items, 12 stacks a press). Mailbox: **Collect 4 · 2g**, one mail a press.
- Sale card: "Sold Mithril Bar ×20 · +6g 20s", from the auction you posted.
- Login briefing: "6 calls · ~12 min · +3g" and up to three notes.
- Call tracker: the open calls on screen, quest-tracker style; drag to move, fold to one line,
  click to open Today. Hidden in combat and when there is nothing to do.
- `/goblin tracker`, `/goblin briefing`, `/goblin tooltip` turn each off and on.
- Key bindings (AddOns): Goblin window, Mode up / down (bumpers), Call tracker.

## Data

Prices come from Auctionator (always), the hourly `TenMinuteGoblinData` addon when fresher,
and TSM when present. The ages show as "Calls 3h · Prices 1h". No scan: "Scan first".

The addon records what you hold, sell, post and spend, for the analyser.
Fields: [docs/CONTRACT.md](docs/CONTRACT.md). Reasoning: [docs/DESIGN.md](docs/DESIGN.md).

Never automates: every buy, post, cancel, sale or mail take is one press of yours; it never crafts.
Live prices come from every search at the house, yours or Auctionator's (the idea and getters
from KorwinEconomy, MIT, Copyright (c) 2026 handmade0octopus). Also from KorwinEconomy: the disenchant
tables (Disenchant.lua, with its MIT notice), buy-below, the vendor floor, the profession-window line.

## Tests

Every file in `tests\`, from the addon folder: `lua5.1 tests\test_craft.lua .` (and the rest).
