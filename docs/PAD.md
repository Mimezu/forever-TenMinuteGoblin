# Pad navigation

The contract is `PAD-NAV.md` (MimezuPad). One window is attached: **TenMinuteGoblinFrame** (`Pad.lua`). Nothing else is.

## The window (Today, Sell, Buy, Craft, Favor, Money)

| Button | Does |
|---|---|
| D-pad | Up / down the rows; right into a row's small buttons (Pass, Later, Done, Keep, Pin, Show again); the page's own buttons (Next, Mode, Unproven, periods, All / char, professions, Show all, Back). Up on the top row / down on the bottom row scrolls the list one row (the list is 9 frames over a longer list; 8 under Today's Next, 5 under Money's chart). |
| A | Pick. **Next** (Today, 0.15.0): the top call he can carry out here (post, buy check / buy / pay, repost, collect, sell; away, pin the errand); A again repeats. A call row acts: a buy row checks, then buys (the Buy press), a post row posts that item at the house, a craft row tracks its mats in Mastercraft, a vendor row sells at the merchant, a hold row does nothing; other calls search the AH or pin the seller. A section opens its list, a Visit row ticks it, a button clicks. On Buy at the house: a row's first A checks it, the second (within 15 s) buys, a commodity's third pays. |
| B | Back: a sub-list (Bags, Elsewhere, Other chars, Kept, a seller, All, Today's calls, Last 7 days) goes up one (`UI.Back`); at the top, close. |
| X | **Done** on a call row (the row's tick). Nothing elsewhere. |
| Y, R3 | Not used (no row has a menu, a Default or a switch). |
| L1 / R1 | Step the side tabs. Focus on the new page's first row. |
| L2 / R2 | Today, Buy, Sell, Favor, Today's calls: jump to the next / previous section (scroll it to the top, focus its first row). Craft: the profession. Money: the period (Today, Week, Month, All). Sub-lists: a page of rows (9; 8 on Today). |

- First control: Today's **Next** while it can act (A, A, A works the house from Today; it never moves), else the first row (Today's Mode segments sit higher, top right, and would win the top-left rule). Sell at the house, the mailbox or a merchant: its first live press (Post, Collect, Sell), so A, A, A works the queue; the button never moves. Buy at the house: its press (Check, then Buy), so A, A buys the top row.
- The house opens: when he used the window there last time it opens with it, on Today, the focus on Next.
- Out of the ring (`padSkip`): the side tabs (L1 / R1), the close button (B), the scroll thumb, section rows with no click (Do now, Holding, In, Out: labels).
- The focused control shows its tooltip (`padTip`; a row its exact prices and odds through `row:ShowTip()`, never `OnEnter`, which also scrolls at the list's edge for the mouse).
- Legend: the window's bottom strip, where the version text is (hidden while the legend shows). Words: Pick, Back, Done, Tabs, Groups (Pages on a list without sections).

## Not attached (and why)

- **Briefing toast** (after login, one Open button): attaching it would take the pad at login. Left as it is.
- **Call tracker**, **minimap button**, **helper row**: HUD, mouse only, already kept out of SmartNavigation.
- **"Goblin" button beside the house** (0.16.0: on UIParent like the merchant and mail buttons, never a child of AuctionHouseFrame), and every Blizzard / Auctionator frame (AH, mail, vendor): never written, never focused, never clicked by us. Merchant badges stay as they are.

## The auction house

- A on a call only searches (Auctionator `MultiSearchExact`, the same as the mouse click); the Scan button starts Auctionator's scan. Neither needs a hardware event.
- Buy (0.13.0): `PlaceBid`, `StartCommoditiesPurchase` and `ConfirmCommoditiesPurchase` run inside the Buy row's, the Buy bar's, Today's buy row's or Today's Next's own OnClick (the mouse or the pad's A), one call per press, after a press that showed what it would buy; never from a timer or an event. Buying in Auctionator's / Blizzard's frames is still read through the hooks (`hooksecurefunc`, read-only).
- Sell (0.12.0): posting (`PostItem`, `PostCommodity`) and `CancelAuction` run inside the Sell bar's own OnClick (the mouse click or the pad's A, both hardware events), one call per press, never from a timer; Today's Next and its post rows call the same press from their own OnClick (0.15.0). The merchant (`UseContainerItem`, 12 stacks) and the mail (`AutoLootMailItem` / `TakeInboxMoney`) the same. Their side buttons sit on UIParent beside MerchantFrame / MailFrame, placed by coordinates, never parented or anchored to them.
- Flow: A searches, B closes the window, the pad goes back to the AH (Forever's own pad UI), buy there, reopen from Halo. Risk: the window holding the pad while the AH is behind it.

## Library hooks used (v2)

- `padEdge` on each row and its small buttons (up / down through the whole list, scrolling it); `first` (the first row, or the L2 / R2 target); `onActive` (the version text); `padTip` on the window; `padX` on call rows; `padSkip` on labels, tabs, close, the scroll thumb.
- The window is built on first open, not at load; it is attached then, before it shows.
- Pure logic in `Logic.lua` (`L.PadStep`, `L.PadGroup`, `L.PadGroups`), tested in `tests/test_logic.lua`; `tests/test_pad.lua` runs `Pad.lua` on stand-in frames.
- The Next press (`Next.lua`, `G.Next.Pick` / `G.Next.Press`) and the Sell and Buy presses run against a stand-in house in `tests/test_nextflow.lua`, `tests/test_sellflow.lua`, `tests/test_buyflow.lua`: presses and protected calls counted, so "A, A, A works the house" is a test, not a claim.
