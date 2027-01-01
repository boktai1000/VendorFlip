# Changelog

All notable changes to VendorFlip. Version numbers are MAJOR.MINOR.PATCH: a fix raises PATCH
(2.2.1), a new feature MINOR (2.3.0), a big change MAJOR (3.0.0).

When you publish a release, its notes are taken from the section below with the same version.

## 2.2.0 - 2026-12-04

### Changed
- The Buy button always shows the most profitable deal, the top of the list. A lesser deal that
  happened to be ready no longer goes first ("best one next" is gone).
- Double-clicking a deal buys that deal and leaves the Buy button on the best one ("your pick" is
  gone). For gear, the first press already sends the search the auction house needs, so the second
  press can buy it. If the answer is slower, the row turns gold and the next double-click buys it.
- Deals with the same profit: the one that can be bought right away comes first, then the cheaper
  one.
- While the pointer is on the deal list, VendorFlip keeps the auction house line free for up to
  10 seconds, so a double-click goes through at once.

### Added
- Search box above the deal list: shows only the deals whose name contains every word typed.
- Scrollbar beside the deal list.
- The item's tooltip when you hover the icon on the Buy button.

## 2.1.0 - 2026-12-04

### Changed
- Renamed from FlipMog to VendorFlip (`/vendorflip`, `/vflip`). Settings start fresh.
- "Ignore unique items" skips only items with a carry limit ("Unique", "Unique (N)").
  Unique-Equipped items are bought.

### Added
- Items merchants won't buy are never bought: Blinding Powder and every rank of the rogue poisons
  are built in, and items a merchant refuses when you try to sell them are added.
- The Ignored items window has two parts: "Ignored by you" and "Merchants won't buy".
- Double-click a deal in the list to buy it.

### Fixed
- Blinding Powder showed up as a deal.

## 2.0.0 - 2026-12-04

As FlipMog.

### Changed
- Vendor flips only (transmog removed): one Buy button to spam-click, the deal list, an ignore
  list, and settings for unique items, trade goods, gray items, sound, minimum profit and maximum
  spend.

## 1.0.0

As FlipMog: vendor flips and transmog looks.
