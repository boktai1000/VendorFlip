# Testing VendorFlip

## Automatic tests (GitHub runs them)

Every push runs `tests/run_tests.py` on GitHub; the Tests badge on the front page shows the result.
The tests check VendorFlip against `tests/mock.lua`, a model of WoW Forever's client and auction
house with its quirks:

- gear sells only right after a search for it, otherwise the purchase is dropped without an answer;
- a request sent while another one waits for its answer is thrown away;
- a search for an item nobody sells is never answered;
- purchase events don't always come (the gold leaving your bags counts too).

There are 55 scripted scenarios and 40 randomized two-minute sessions with clicks, key presses,
double-clicks in the list, searches and other add-ons searching. In every session each purchase must
earn at least the minimum profit, and no purchase may be sent blind or into a busy line.

The model can't prove how the real server behaves, so test in game before a release (below).

### Running them on your PC (optional)

Install Python 3.12 or newer (from python.org, or `winget install Python.Python.3.13`), then in
PowerShell, in the repository folder:

```powershell
py -m pip install -r tests\requirements.txt
py tests\run_tests.py
```

`py tests\run_tests.py "" "double-click"` runs only the scenarios whose name contains the text.

## In-game checklist (before a release)

Test the build from the latest green Tests run (Actions tab, click the run, Artifacts,
`VendorFlip-build-N`) or your working folder's `VendorFlip` folder.

**Before (anywhere, out of combat)**

1. Close the game. Replace `World of Warcraft\_forever_\Interface\AddOns\VendorFlip` with the
   `VendorFlip` folder of the build. Start the game.
2. Type `/console scriptErrors 1` so any Lua error shows on screen.
3. Bind a key under Options > Keybindings > VendorFlip > "Buy the best deal (spam it)".

**At the auctioneer**

4. Close auxForever's Sniper tab and turn ForeverFlip's sniper off.
5. Open the auction house. The window title shows the version you're testing, and the status line
   counts items up.
6. When the Buy button is green, it shows the same item and profit as the top row of the list.
   Spam-click it: each click prints "You won an auction for ..." in chat, and the button keeps
   showing the top row.
7. Hover the icon on the Buy button: the item's tooltip shows. On the rest of the button it
   doesn't. Clicks on the icon still buy.
8. Double-click a piece of gear further down the list: it's bought, and the Buy button stays on the
   top deal. Note how often the row turns gold instead (then double-click it again).
9. Type part of an item's name in the search box: only matching deals are listed, with a count like
   `(3/224)`. Clear it with the x. Drag the scrollbar and use the mouse wheel.
10. Open **Ignored items**: "Merchants won't buy (21)" lists Blinding Powder and the poisons.
11. If anything looks off: type `/vendorflip status`, then take a screenshot of the window and the
    chat.

**At the mailbox and a merchant (afterwards)**

12. Take the items out of the mailbox and sell them. A merchant pays the "vendor" price VendorFlip
    showed. If a merchant won't take something, VendorFlip says so in chat and adds it to
    "Merchants won't buy".

**What to report:** any Lua error text, the round time ("Last round: N items in Xs"), any click
that said "dropped", "No answer" or "refused", and how often a double-clicked row turned gold.
