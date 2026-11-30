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
plan line, calls, one "Sell n" and one "Buy n" line (the bags and the buys have their own pages),
Holding, Later, then the analyser's notes and the day's log. Calls of the kinds he ignores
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

## Left out, on purpose

- No automated buying, posting or cancelling: each buy, post, cancel, vendor batch or mail take is one press.
- No scrolling lists: fixed pages of nine big rows, so gamepad smart navigation works.
- No watch list: Hold rows and held flips are the reminders.
- Bumper/d-pad mode change: the segments are plain buttons the pad can focus.
- TSM is read if present but never required; its sale-rate scale is unverified.
