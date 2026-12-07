# Ten Minute Goblin

Gold for a player with little auction-house time. Claude makes the calls, you carry them out.

`/goblin` or the **Goblin** button on the auction house. Needs Auctionator.

## Pages

- **Today**: **Next** on top does the top call you can carry out where you stand: "Next: Post Mithril
  Bar ×20 · 31s", "Next: Buy 10 Iron Bar ≤ 9s", "Next: Collect 4", "Next: Sell 5 · 32s"; away, "Next: AH ·
  3 calls" (a press pins it). A again repeats. Every call row acts: buy (check, then buy), post, craft
  (mats to Mastercraft); a hold needs no press. Flips are one line, "Buy 10 Iron Bar ≤ 9s → sell ~14s by
  Fri · +40s", bought ones "Holding · sell Fri", skipped ones on paper "Skipped 4 flips · 4 would win".
  Today also shows upcoming event Catalyst notes and Capital Working % on the AH.
- **Sell**: your stuff: Post (price each, gain), Undercut, Vendor, Hold, Mail. One press, one action:
  **Post 2/6 · Mithril Bar ×20 · 31s** (Skip), **Repost** (cancels one undercut auction; back in the
  queue), **Collect** at the mailbox, **Sell** at a merchant. Price: the live lowest (skipping 1-2 unit bait listings above a deeper wall; your own matched),
  never under 60% of usual, the vendor or the analyser's floor: Hold. A post counts once the house
  says so; the receipt checks the deposit ("Posted 20 · 31s", "Not posted").
- **Buy**: calls, deals, order-book resets, disenchant flips, auctions under the vendor price, vendors worth a trip; a trust word per row
  (Sure, Likely; "?" only under Show all). Press once: live check, **Buy 12 · ≤9s · +1g 40s**.
  Again within 15 s: buy (a commodity: Buy, then Pay). Never over the max, a quarter of your gold
  at most; "Gone · now 12s" when it moved. A receipt checks the gold and the units.
- **Craft**: **Level up** on top, per profession: "Blacksmithing 212 · Mithril Spurs ×12 · 1g 20s per point"
  ("+profit" when the batch pays). Then your recipes: Make ×N (what the house takes in three days), Wait, Skip,
  DE, Vendor, CD. Batches are priced on the live listings, else usual + depth. Click: the batch's mats, less
  what the account holds, go to Mastercraft's tracker. In the profession window: "Make · +45s · buy below 9s".
- **Favor**: the receipt road on top, then the cheapest Waylaid Crates per Merchant's Favor and Craftsman's
  Writs per reputation; "All crates", "All writs" open the full lists.
- **Money**: gold over time (a line) and where it came from (AH, Vendor, Loot, Quests, Other); in, out,
  net by day; calls, flips, posts, stock worth; All or one character.
  Today's money line names the session's best sale.
- **Today's calls** (on Today): open, done, later, passed, expired; Show again; the last 7 days.

Mode slider on Today: **Adventure** (on your path), **Detours**, **Goblin** (everything).

## Everywhere

- Blackwater, the neutral house (15% cut): its prices kept apart, "Blackwater 1g 20s · 1g 2s after 15%"
  in the tooltip, Buy's "buy here → sell Blackwater" rows (both prices under 24 h). `/goblin house`.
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

The addon records what you hold, sell, post and spend, for the analyser; every buy and post is a
fill (planned against paid). Fields: [docs/CONTRACT.md](docs/CONTRACT.md). Reasoning:
[docs/DESIGN.md](docs/DESIGN.md). The 0.16.0 pass: [docs/DEEPER-PASS.md](docs/DEEPER-PASS.md).

Never automates: every buy, post, cancel, sale or mail take is one press of yours; it never crafts.
Live prices come from every search at the house, yours or Auctionator's (the idea and getters
from KorwinEconomy, MIT, Copyright (c) 2026 handmade0octopus). Also from KorwinEconomy: the disenchant
tables (Disenchant.lua, with its MIT notice), buy-below, the vendor floor, the profession-window line.

## Tests

Every file in `tests\`, from the addon folder: `lua5.1 tests\test_next.lua .` (and the rest).
`test_sellflow`, `test_buyflow` and `test_nextflow` press the real Sell, Buy and Next code against a
stand-in house (`tests\fixtures\house.lua`) and count presses and protected calls.
