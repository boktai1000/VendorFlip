# VendorFlip

[![Tests](https://github.com/boktai1000/VendorFlip/actions/workflows/ci.yml/badge.svg)](https://github.com/boktai1000/VendorFlip/actions/workflows/ci.yml)
[![Latest release](https://img.shields.io/github/v/release/boktai1000/VendorFlip?label=release)](https://github.com/boktai1000/VendorFlip/releases/latest)

Vendor flips for **World of Warcraft: Forever**. VendorFlip scans the auction house for items
listed below what a merchant pays for them, and buys the most profitable one each time you click
**Buy**. Spam the button (or a key), take the items from your mailbox, and sell them to any
merchant for the difference.

**[Download the latest release](https://github.com/boktai1000/VendorFlip/releases/latest)** ·
[Changelog](CHANGELOG.md) ·
[Report a problem](https://github.com/boktai1000/VendorFlip/issues/new/choose)

## Features

- **One big Buy button.** It always shows the most profitable deal: the item, what one click
  pays, what a merchant pays, and the profit. Each click or key press buys one deal, then the
  button moves on to the next one.
- **Scans the whole auction house** and checks every item listed below vendor price with an exact
  search before it counts as a deal.
- **Stacks too.** One click buys every unit of a trade good listed below vendor price. The auction
  house quotes the price first; if it went up and the click would earn less than your minimum,
  nothing is bought.
- **A deal list** with a search box and a scrollbar. Double-click any deal to buy that one.
- **Never buys** items merchants refuse (Blinding Powder, the rogue poisons, and anything a
  merchant turns down when you try to sell it), your own auctions, or anything below your minimum
  profit.
- Options for carry-limited Unique items, gray items, trade goods and a maximum spend per click.
- An ignore list, key bindings, and session and all-time totals.
- Takes turns with auxForever and ForeverFlip on the auction house's request line.

## Install

### With instawow

```
instawow install github:boktai1000/VendorFlip
```

Update with `instawow update`. If you installed VendorFlip by hand before, add `--replace` once:
`instawow install --replace github:boktai1000/VendorFlip`. instawow 7.3 and newer recognize a
Forever installation (the `_forever_` folder). If yours reports that no files match, install with
`"github:boktai1000/VendorFlip#any_flavour"`.

### By hand

1. Download `VendorFlip-x.y.z.zip` from the
   [latest release](https://github.com/boktai1000/VendorFlip/releases/latest).
2. Extract it into `World of Warcraft\_forever_\Interface\AddOns\`. You should get
   `AddOns\VendorFlip\VendorFlip.toc`.
3. Start the game. At character select, under AddOns, VendorFlip should be enabled.

## How to use

1. Open the auction house. The VendorFlip window opens on the right (drag it anywhere; the position
   is saved) and starts scanning: the status line shows `Scanning: N items · M deals`.
2. When a deal turns up (you hear a sound), the Buy button turns green. Hover its icon to see the
   item's tooltip.
3. **Spam-click Buy**, or the key you bind under Options > Keybindings > VendorFlip.
4. Or **double-click any deal in the list** to buy that one. The Buy button stays on the best deal.
5. Type in the **search box** to list only matching deals (`murph`, or several words like
   `ridge boar`). Buy still takes the best deal overall.
6. Take the items from your mailbox and sell them to any merchant.

The line under the Buy button says what each click did ("Bought ... (+15s)", "the price went up,
nothing bought", ...). Hover the session counter for totals.

### Button colours

| Colour | Meaning |
|---|---|
| Green | The click buys. |
| Yellow, "getting ready" | The deal is being searched; click again in a moment. |
| Blue | A purchase is under way. |
| Gray | No deals right now (or not enough gold for them). |

### Why gear sometimes takes two clicks

On Forever, the auction house sells a piece of gear only right after a search for that item.
VendorFlip keeps the deal on the Buy button searched and ready. When it isn't (another add-on or
the game's Buy tab searched something else), a click starts the search and the next click buys.
A double-click in the list sends the search on the first press, so the second press can usually
buy; if the auction house answers more slowly, the row turns gold: double-click it again. Stacks
(trade goods) never need this.

## Settings

| Setting | Default | What it does |
|---|---|---|
| Ignore unique items | on | Skips items you can carry only one of ("Unique") or a few of ("Unique (N)"): extra copies would wait in the mailbox, one trip to a merchant each. Unique-Equipped items are still bought. |
| Trade goods (stacks) | on | Buys stackable goods (cloth, herbs, ore...) too. |
| Gray (junk) items | on | Includes gray items; merchants buy them too. |
| Sound on new deals | on | A sound when a new deal shows up: at most every 10 seconds, and not while you're clicking. |
| Min profit / click | 20c | A click must earn at least this much. Type `20c`, `1s 50c`, `2g`... |
| Max spend | empty | One click never spends more than this. Empty means no limit. |

## Items merchants won't buy

Some items have a sell price in the game's item data, but Forever's merchants refuse them, so they
look like sure flips. VendorFlip never buys them:

- **Built in:** Blinding Powder and every rank of Instant, Deadly, Crippling, Mind-numbing and
  Wound Poison.
- **Learned:** when a merchant won't take something you try to sell ("The merchant doesn't want
  that item", or the stack stays in your bags after two tries), VendorFlip adds it and says so in
  chat.
- A merchant paying less than the item data says is learned too, from the buyback list after a
  sale (not for gear: worn gear pays less).

## Ignored items

- **Ignore item** (next to Buy) ignores the item on the Buy button; **right-click** a deal in the
  list to ignore that one.
- **Ignored items (N)** opens the list, in two parts: **Ignored by you** and **Merchants won't
  buy**. **Remove** takes an item off either part. **Clear mine** (click twice) empties only your
  part.
- Ignoring works by item, so every version of a piece of gear ("of the Owl", "of the Bear"...) is
  ignored together.

## Key bindings and slash commands

Under Options > Keybindings > VendorFlip: **Buy the best deal (spam it)**, Ignore the item on the
Buy button, Pause / resume scanning, Show / hide VendorFlip.

`/vendorflip` (or `/vflip`) shows or hides the window. Also: `ignore <item link>`,
`unignore <item link>`, `pause`, `reset` (window position), `stats` (all-time totals) and
`status` (a line to include when you report a problem).

## Troubleshooting

- **The status line says "Waiting".** Another add-on or the game's own Buy tab is using the
  auction house; VendorFlip waits for it. Don't run auxForever's Sniper tab or ForeverFlip's
  sniper at the same time, or they keep interrupting each other.
- **"The auction house dropped that click".** It was busy with another request. Click again.
- **"No answer for ... yet".** If the purchase went through after all, VendorFlip counts it when
  the gold leaves your bags.
- **A Lua error.** Type `/console scriptErrors 1` to see errors, then
  [report it](https://github.com/boktai1000/VendorFlip/issues/new/choose) with the error text and
  the output of `/vendorflip status`.

## Safety

- Every purchase is your own click or key press: the game requires one, and VendorFlip never buys
  on its own.
- It never buys anything a merchant pays less for, or refuses, and a click must earn at least your
  minimum profit. Gear is bought at its fixed buyout; stacks only after the auction house quotes
  the price.
- Your own auctions are never bought.

## Compatibility

WoW: Forever only (interface 16001). It uses Forever's auction house rules, so it isn't meant for
Classic Era, Anniversary or Retail.

## For developers

- `VendorFlip/` is the add-on folder, exactly as it goes into `Interface\AddOns`.
- `tests/` holds a model of the Forever client and auction house in Lua, with scripted and
  randomized scenarios. Run them with Python: `python -m pip install -r tests/requirements.txt`,
  then `python tests/run_tests.py`. GitHub runs them on every push.
- `tools/build.py` builds the release zip; [docs/PUBLISHING.md](docs/PUBLISHING.md) explains how
  to publish a release, and [docs/TESTING.md](docs/TESTING.md) has the in-game checklist.

## Thanks

Forever's auction house behaves differently from other versions of WoW. The notes of
[auxForever](https://github.com/TylerHampton/aux-forever) and
[ForeverFlip](https://github.com/Danissemo/ForeverFlip) about how it really works helped a lot.

## License

[MIT](LICENSE)
