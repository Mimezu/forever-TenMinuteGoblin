# Design: how the goblin thinks

Policy for the whole gold system: `C:\games\WowHelper\work\goblin\RULES.md`. This file
holds the addon's reasoning and the calibration behind its fallback rules.

## What Auctionator knows (and does not)

Per item and day it keeps only the lowest and highest *minimum* buyout seen and the
largest listed quantity. No sales. So every "sells" word from Auctionator alone is a
proxy and is labelled "likely"; "known" comes from the analyser's sold counts, TSM's sale
rate or the player's own sales (chat line + seller invoice, deduped).

## The deal filter, calibrated on the real database (RP Horde, 2026-11-23)

16 219 keys, 11 scanned days. A naive "today under 65% of usual" gave 945 hits.

| Filter | Deals | with sell evidence |
|---|---|---|
| days ≥ 5, median qty ≥ 2, lot gain ≥ 20s | 374 | 283 |
| + spread (p75−p25)/median ≤ 0.5 | 65 | 53 |
| + median qty ≥ 3, lot gain ≥ 50s | **51** | **39** |

The spread cap is the one that removes the noise: rare items with two or three listings
whose daily minimum swings 2–3× have no "usual". The rest is small print: never a lone
listing, seen on five days, today's or yesterday's scan, and a gain over a lot of up to
20 units (5s per unit, 50s per lot), because on this realm 20s for 20 seconds is a good
call. These are the *fallback* rules; the analyser's `rules` table overrides them.

Ranking: lot gain × sell weight (fast 1, slow 0.5, unknown 0.2). Unproven deals are hidden
until the Unproven toggle.

## Sells (Auctionator proxies)

Coverage = days seen / days the AH was really scanned (≥ 500 items that day), so a gap in
scanning is not read as a gap in sales. Turnover = a day whose listed quantity fell by a
fifth while the minimum held (expiry does the same, hence "likely").
Fast: coverage ≥ 60% and (turnover ≥ 2 and qty ≥ 5, or qty ≥ 50). Slow: ≥ 3 days with
turnover. Mithril Bar (12 of 11–12 scan days, 400+ listed) reads Fast; the same history
over 21 scanned days would read Slow.

## Sell word

Vendor when the vendor pays at least the AH net. Post when today ≥ 90% of usual, or when
nothing is listed. Hold under 75%. Between: Post only for fast sellers. Soulbound: Vendor.
Items bought for a flip show "Flip · hold" until the sell call arrives. Cook / Smelt when
a one-reagent recipe of any character turns the raw item into more net than selling raw.

## Craft (the old Ledger)

Cost = reagents at vendor cost when a vendor sells them (Auctionator's cache; a vendor
price over 5× the AH is not the real cost), units he holds at market × 0.95, the rest
bought for the **batch**, not one craft: with a fresh live tier (under 5 min) the listings
are walked unit by unit (his own skipped; past the listing, the dearest + 30%); without one,
usual × a depth markup of 10% per median listed quantity the batch eats, at most 30% (a thin
item, 3 listed, costs a batch of 6 +20%; Mithril Bar, 400 listed, ~0%). A slot with
alternatives takes the cheapest. The batch is what the house takes in three days (sold a day
× 3, else fast 10 / slow 2, at most 10 crafts). The product is worth the best of the house
after the cut (realised price), the vendor's price (the floor: vendor-only crafts are priced)
and DE (an enchanter on the account with the skill). Make needs 10s and 15% margin and sell
evidence; Wait otherwise; Skip at a loss.

The analyser's craft signals win: `itemVerdicts[id].nocraft`, a low under `craftMinLow`, a
region sale rate under `craftMinRate` (0.35) or under `craftMinSold` (2) a day turn a Make
into Wait, and a craft call it marks Wait or Skip stays hidden whatever the live check. The
addon never says Make where the analyser says Wait (crafting to sell lost money: 1 of 4).

Buy below (after KorwinEconomy's break-even): the most a reagent may cost, the others at
theirs, while the craft still makes 10s and 15%. Mastercraft's goals have no price field, so
it stays in the tooltip and the profession window's line.

**Level up**: for each of his professions, every recipe that still teaches (never a cooldown
recipe), chance by colour (orange 1, yellow 0.75, green 0.25, grey 0; the analyser's
`skillChance` wins), or Classic's (grey − skill) / (grey − yellow) when the client tells
the levels (Forever does not, as far as seen; `maxTrivialLevel` is read if it ever does).
Crafts = up to the next colour when known, else 5. Cost per point = (batch cost − what the
products fetch) / crafts / chance; the house takes only what sells in three days, the rest
and anything the analyser blocks go at the vendor. Cheapest first; a batch that pays says
"+profit". A click tracks the batch: Mastercraft counts the bags itself, so each material
wants the batch less what bank, mail and the other characters hold.

The profession window's line sits on UIParent under the window, read by a getter four times a
second while it is open: never parented into Blizzard's window, no hooks on it (KorwinEconomy
parents its Pane into the SchematicForm and hooks Init; with the gamepad UI that is a taint risk).

## Money

Each PLAYER_MONEY delta is held 0.4 s, then attributed by context: loot line, quest turn-in,
mail (auction invoice or other), merchant (repair hook first), taxi hook, trainer, SendMail
hook, AH (post event → deposit, else buy). Daily buckets per character for 90 days, then
weekly. Nothing here is exact to the copper when two things happen in the same 0.4 s; the
page says what it knows.

## The sheet shows what he can do

The analyser sees the inventory only from the last logout (none at all on the first day) and
hedges with "If you have". The addon sees the bags live, so a post, hold or vendor call of an
item held nowhere on the account is dropped before the mode cap, and the cap's four Adventure
slots go to calls he can carry out. The Today page reads top down in the order he works:
Next, Do now (the calls, each row acting), one "Sell n" and one "Buy n" line for the rest of those
pages (the bag's own posts, deals), Flips, Hold, Later, then the money line and the day's log. Calls of the kinds he ignores
(the analyser's `quiet`) fold into one "N more" line; Buy still lists them. Sections that open a list carry a small arrow. With no
prices yet the one next step is on the page: "Open the auction house", then "Scan first" with
its button.

## Sell

The question "what do I do with my stuff" on one page. A post matches the live lowest (no 1c
undercut: matching sells as well and keeps the market where it is); when his own auction is the
lowest he matches himself. The floor is the largest of 60% of the usual (a dump or a bait), what
the vendor pays after the cut, and the analyser's floor; under it the row says Hold. A post whose
deposit is bigger than what the house adds over the vendor goes to the vendor. An auction is
undercut only by someone else's listing: the live tiers keep his units apart, so his own cheaper
stack never flags his pricier one. Repost cancels only when the new price holds the floor (else
the deposit is lost for nothing). Studied from Forever Profiteer's notes, written our own way.

## Buy

Deals, vendor flips and the buy calls on one page, each row with the analyser's trust word (a "?"
item only under Show all). A press checks before it spends: the first press reads the live tier
(no query when it is under 5 min old), and the button says what the second press would do: "Buy 12
· ≤9s · +1g 40s" (units at or under the max, the dearest unit, the gain after the 5% cut). Within
15 s the second press buys: an item auction is one `PlaceBid` (whole, the cheapest not his); a
commodity is `StartCommoditiesPurchase`, and the third press pays once the house's quote is no more
than the plan, because Confirm needs the quote and the quote needs the server, so the two can never
share a press. The price moved over the max: "Gone · now 12s", nothing bought. One buy spends at most a
quarter of his gold unless the call says `spend`. A receipt line then compares the gold and the units
with the plan. While a row waits for its press the addon's own queries wait (a search would make the
house drop the purchase). Every search's results, whoever asked (him, Auctionator, us), are read into
the same live tiers, so a sold-out deal leaves every page at once (idea and getters from KorwinEconomy,
MIT; the press-twice flow from Forever Profiteer's notes, written our own way).

## Acting on calls (0.15.0)

He plays with a pad and acted almost only on post calls; flips and buy-hold-sell calls asked for a
detour through other pages. Now the fewest presses win:

- **Next**, on top of Today, always does the top call he can carry out where he stands (`L.NextPick`):
  at the house the Sell queue's post ("Next: Post Mithril Bar ×20 · 31s"), then Buy's press-twice
  ("Next: Buy 10 Iron Bar ≤ 9s", then "Next: Buy 10 · ≤9s · +40s"), then a repost; a buy pressed once
  goes on before a post, its second press being due. At the mailbox Collect, at a merchant Sell. Away,
  the nearest errand on his map (the house with its open posts and buys, the mailbox with sales heard,
  a seller to visit, a merchant for vendor stacks); its press pins it (the house and the mailbox where he
  last opened them). The presses are Sell's and Buy's own functions, called from Next's OnClick: one
  action a press, never a timer. The pad starts on Next while it can act, so A, A, A works the house.
- **Rows act**: a buy row is Buy's check-then-buy (the same armed row as the Buy page), a post row posts
  that item at the house, a craft row sends its batch's mats to Mastercraft, a vendor row sells that
  item's stacks at the merchant (0.16.0; the bar's Sell press sells the whole Vendor list), a hold row
  needs no press ("Hold Mithril Bar · sell ~14s by Thu").
- **Flips read as one line**: "Buy 10 Iron Bar ≤ 9s → sell ~14s by Fri · +40s". Bought, the call keeps
  its plan and shows as "Iron Bar ×10 · Holding · sell Fri" until its sell call arrives.
- **Skipped flips**: the analyser follows every flip on paper (`advice.shadow`); Today shows "Skipped 4
  flips · 4 would win · +1g 21s" under Flips (its note is then left out of the notes line). The day list
  marks a buy he let go "Skipped", with "would +40s" when the analyser sends the call's own result. With no
  flip today the section still says "None now" above the held lots and the proof.
- **At the house**: when he used the window there last time (shown at the house; shut while it stays open
  turns that off), it opens with the house, on Today with Next focused.

## Order-book alpha & batch crafting (0.17.0)

- **Bait-skip & deep-wall pricing** (`L.PostPrice`): when live tiers show 1-2 cheap units (<= 30% of
  the next tier's price) followed by a deeper wall (`q >= 5`), Sell skips the bait and prices against
  the wall. `sellMax` acts as a soft ceiling when the live market is deep (`q >= 20`) unless
  `sellMaxHard` is set. Top-5 live tiers save to `houses[kind].items[id].tiers` for offline analysis.
- **Order-book resets** (`L.ResetPlay`): when a fast item has a thin cheap wall (`<= 10` units)
  below a second tier that clears `resetMinMargin` (35%) and `resetMinGain` (1g), Buy surfaces a
  reset play (`Resets` section) with stack-size guidance on Sell.
- **Disenchant flips** (`L.DEFlip`): when an enchanter on the account can break a cheap item whose
  expected DE value beats the live buyout by `deMinMargin` (25%) and `flipMinGain`, Buy surfaces a
  `Disenchant` play.
- **Batch-profit crafting** (`L.CraftBatch`, `L.RecipeProfit`): stackables whose unit gain is small
  (`>= craftMinUnitProfit`, 50c) still qualify as **Make** when the 3-day batch up to `craftBatchMax`
  (40) clears `craftMinBatchProfit` (50s).
- **Catalyst & Capital Working** (`L.CapitalWorking`): Today's brief shows upcoming `advice.events`
  catalyst note and the % of gold currently working on the AH (`auctionsValue / (purse + auctionsValue)`).

## Money's panel (0.15.0)

Gold over time is a line of plain textures (`CreateLine` segments and dots; no library): Today hour by hour
from the purse readings MoneyLog now keeps (each hour's last, each day's last), Week / Month / All time by day.
A day without a reading is the next day's purse less that day's net, so the line reaches back over the
ledger's 90 days from the first day of 0.15.0. All characters sum their lines (each one's last known purse).
Beside it, where the money came from over the same period: AH, Vendor, Loot, Quests, Other (mail and the rest),
bars against the biggest. The In / Out list stays under it.

## The Blackwater house (0.15.0)

Forever has one house per region × ruleset × faction and a neutral Blackwater house with a 15% cut. What
the client tells about it is unknown, so the addon reads every signal and keeps what it saw (`/goblin house`):
any C_AuctionHouse getter whose name speaks of the cut, a faction or "neutral" (asked with no argument, under
pcall), the auctioneer's faction (a goblin's is not Horde or Alliance), the zone (Booty Bay, Gadgetzan,
Everlook), and afterwards the cut each sale's invoice paid. Without a signal it is his faction's house: a
wrong "faction" only misses Blackwater rows, a wrong "blackwater" would hide his live prices. At Blackwater the
live tiers serve only that house's own presses; its readings are stored apart and never become a "now".
The flip between houses is conservative: both readings under 24 h, the other house's lowest with 3+ units
listed, after its cut and a deposit taken high, still 15% over the buy and 50s over the lot.

## Favor (0.15.0)

Crates and Writs were two tabs for one goal (Merchant's Favor, then reputation). One page now: the receipt
road on top (the row to beat), the five cheapest crates per favor, the five cheapest writs per reputation, each
section ending in a line that opens its whole list.

## Fills: every order verified (0.16.0)

A buy had a receipt since 0.13.0 (the gold and the units against the plan). A post had none: the Sell
bar counted presses, and a post the house refused still read "Posted 1". Now a post is an order too.
The press records what it planned (item, units, price, the client's exact deposit, the purse) and sends
the one call; the house's word settles it: `AUCTION_HOUSE_AUCTION_CREATED` acknowledges the oldest post
in flight (the receipt reads the purse half a second later: "Posted 20 · 31s", or "deposit 5s not 4s"
in red), `AUCTION_HOUSE_SHOW_ERROR` or five seconds of silence refuse it ("Not posted": the item
rejoins the queue, nothing is counted). Posts pressed while another is in flight are acknowledged the
same way, but their deposit is left unread (two deposits on one purse delta cannot be told apart);
the receipt then checks only the acknowledgement. The bar's "Post 2/6" counts the acknowledged posts
and the ones in flight, so its numbers never jump back. Nothing blocks the next press: A, A, A still
works the queue at his pace.

Every receipt, buy or post, writes one row to `db.fills` (planned, paid, slip, ok; 200 rows, 30 days):
the audit trail the analyser can read, and the one place that shows whether the plan told the truth
(ok with slip 0 on every row). A post's expiry or cancel mail now also reaches the post call it was
(`calls[id].expired / cancelled`, `back`), so a done post call that never sold is visible as such.

## The press harness (0.16.0)

`tests/fixtures/house.lua` is a stand-in house in plain lua5.1: bags, an inbox, a merchant and a
`C_AuctionHouse` that log every protected call, around the real `Sell.lua`, `Buy.lua` and `Next.lua`
(the Next press moved out of UI.lua for this). `test_sellflow`, `test_buyflow` and `test_nextflow`
press the real functions and count: at the house two posts and a commodity buy take six presses (one
waits on the house's quote) and four protected calls, never more than one a press; every refusal path
(combat, the house shut, no tier, the floor, the deposit, a stack that is no commodity, bags full, a
COD, the throttle) makes no call. The claims in docs/PAD.md ("A, A, A works the house") are now tests.

## Frame parents (0.16.0)

Every protected call already ran inside a press. The audit of parents found one addon button among
Blizzard's children: the "Goblin" button on `AuctionHouseFrame`. An addon frame among a Blizzard
frame's children is what the gamepad navigation reads, the taint path the merchant and mail buttons
avoid by sitting on UIParent, placed by coordinates. The Goblin button now does the same (Sell.lua,
beside the house, following it). What remains on Blizzard frames: the minimap button (on Minimap, a
mouse-only HUD kept out of SmartNavigation) and the merchant badges (textures on the item buttons,
no frames, no scripts).

## Left out, on purpose

- No automated buying, posting or cancelling: each buy, post, cancel, vendor batch or mail take is one press.
- No scrolling lists: fixed pages of nine big rows, so gamepad smart navigation works.
- No watch list: Hold rows and held flips are the reminders.
- Bumper/d-pad mode change: the segments are plain buttons the pad can focus.
- TSM is read if present but never required; its sale-rate scale is unverified.
