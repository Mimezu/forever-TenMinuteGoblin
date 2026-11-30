# Deeper pass (0.16.0): fewer presses, verified fills

The task: an addon that turns the goblin's calls into the fewest, safest presses and
records outcomes truthfully. Two professionals read the 0.15.0 code before anything
was changed: a senior controller-UX designer and a trading-desk execution engineer.

## 1. What they would do that was not asked

- **Measure presses, don't claim them.** 0.15.0 says "A, A, A works the house". Nothing
  counted it. The UX designer drives the real press functions (`Sell.PostPress`,
  `Buy.Press`, Next) against a stand-in house and counts presses to outcome and protected
  calls per press, for every place he can stand (house, mailbox, merchant, away) and every
  error state (combat, no tier, floor, deposit, bags full, COD, throttle).
- **Verify every fill, not only buys.** Buy had a receipt (gold and units against the plan).
  A post had none: `state.posted` counted presses, and a post the house refused still read
  "Posted 1". The execution engineer treats a post as an order too: planned price and deposit
  against the house's acknowledgement (`AUCTION_HOUSE_AUCTION_CREATED`) and the purse.
- **Keep an append-only fill log.** The receipt was a chat line and a page note; nothing
  the analyser could audit. Every buy and post now writes one row (planned, paid, units, ok).
- **Audit parents, not only calls.** Every protected call already ran inside a press. But the
  "Goblin" button was a child of `AuctionHouseFrame`: an addon frame among Blizzard's children
  is what the gamepad navigation reads, and that is the taint path the addon's own rule forbids.
- **One row, its own action.** A vendor call row at the merchant sold *everything* (12 stacks
  of whatever the plan vendored), not the item on the row.

## 2. The rawest material

Not the README or DESIGN prose, but:

- the exact `C_AuctionHouse` sequence in `Sell.lua` / `Buy.lua` and the events the house
  answers with (`COMMODITY_PRICE_UPDATED` total, `AUCTION_HOUSE_AUCTION_CREATED`,
  `AUCTION_HOUSE_SHOW_ERROR`, `COMMODITY_PURCHASED`, the seller / buyer invoices);
- `TenMinuteGoblinDB` as the live game writes it: `posts[]` states (how many stay "gone"),
  `calls[]` with `paid` vs `paidExact`, `lots`; those are his real outcomes;
- the MimezuPad focus rules (`first`, `Rescope`, `Valid`) that decide where A lands after a press;
- BugGrabber's error list after a session.

## 3. Methods and tools

- A press harness in plain lua5.1 (`tests/fixtures/house.lua`): a fake `C_AuctionHouse`,
  bags, inbox and merchant that log every protected call; `test_sellflow.lua`,
  `test_nextflow.lua` (new) and `test_buyflow.lua` count presses and calls.
- Invariants as asserts: one protected call per press at most; never above the max, the qty
  or the cap; a refused post leaves the queue unchanged; a receipt per fill.
- A fill ledger (`db.fills`, `L.FillRecord`) with planned vs paid; slip in copper.
- A taint grep: every `CreateFrame(..., <Blizzard frame>)`, `SetParent`, `hooksecurefunc`,
  and every OnClick path to a protected call (`luac -p` on each changed file).
- Terminal states for orders: an expired or cancelled post now reaches its call outcome.

## 4. What shows it is right, other than us

- The tests: presses == outcomes, protected calls <= presses, labels in the written order.
- The game's own acknowledgements, recorded: a post counts only when
  `AUCTION_HOUSE_AUCTION_CREATED` arrives; a buy when `COMMODITY_PURCHASED` / the bid
  completes; the fill log's `ok` and `slip` (0 copper on every row means the plan told the truth).
- The analyser (Python, outside this addon) reading `fills` and `calls[].expired / cancelled`
  and finding them consistent with `posts[]`.
- BugGrabber empty after a session at the house with the pad.

## The rewritten task

Make Ten Minute Goblin's presses provably few and its records provably true, without new
pages or features:

1. Build a stand-in house and drive the real press functions through every flow (post,
   skip, repost, collect, sell, buy, pay, Next at each place); assert presses and protected
   calls per press, and every refusal path.
2. Give posts the receipt buys have: planned price and deposit against the house's
   acknowledgement and the purse; a refused post never counts as posted.
3. Record every buy and post as a fill (planned, paid, units, ok) in an append-only log the
   analyser can audit; link expired and cancelled posts to their call outcomes.
4. Audit every OnClick path and every frame parent; move anything parented to a Blizzard
   frame onto UIParent by coordinates.
5. Fix what the harness finds; every change with a test; bump to 0.16.0.

## What this pass changed

See CHANGELOG 0.16.0. In short: `Next.lua` (the Next press, out of UI.lua, so the harness can
press it), `tests/fixtures/house.lua` + `test_sellflow.lua` + `test_nextflow.lua`, the post
receipt and `db.fills`, the vendor row selling its own item, the Goblin button on UIParent,
expired / cancelled posts linked to their calls.

Audit results, for the record:

- Protected calls (`PostItem`, `PostCommodity`, `CancelAuction`, `PlaceBid`, `StartCommoditiesPurchase`,
  `ConfirmCommoditiesPurchase`, `UseContainerItem`, the mail takes): all reached only from an OnClick
  (the Sell bar, the Buy bar, a row, Next, the side buttons), each behind `InCombatLockdown`, the
  window's open state and the throttle; `C_Timer` callbacks only read (receipts, placement).
- Frame parents: UIParent or the addon's own frames everywhere, except the minimap button (Minimap)
  and the merchant badge textures (accepted in docs/PAD.md). The Goblin button was the exception and
  moved.
- Hooks: `hooksecurefunc` only (read-only) on the C_AuctionHouse posting / bidding / cancel calls,
  the money sources and `MerchantFrame_UpdateMerchantInfo`; no Blizzard frame script is replaced.
- Secret values: money, quantities and ids from the house and the inbox pass through `G.Plain`.
- Harness numbers (test_nextflow): two posts and one commodity buy at the house = 6 presses
  (one waits on the quote), 4 protected calls; a mail = 1 press each; a merchant batch = 1 press.
