"""Runs every VendorFlip scenario of tests.lua, each in a fresh Lua 5.1 state, against mock.lua:
a model of the WoW Forever client and auction house server (see the top of mock.lua).

Usage (from the repository folder):
    python -m pip install -r tests/requirements.txt
    python tests/run_tests.py                  # all scenarios
    python tests/run_tests.py "" "double-click"  # only scenarios whose name contains the text
    python tests/run_tests.py path/to/VendorFlip # another copy of the add-on folder

Exit code 0 when everything passed, 1 otherwise.
"""

import pathlib
import sys
import time

from lupa import lua51

HERE = pathlib.Path(__file__).resolve().parent
ADDON = HERE.parent / "VendorFlip"


def files(addon):
    """The files the add-on's TOC loads, in order."""
    toc = (addon / (addon.name + ".toc")).read_text(encoding="utf-8")
    return [line.strip() for line in toc.splitlines() if line.strip() and not line.startswith("#")]


def fresh(addon=ADDON):
    L = lua51.LuaRuntime(unpack_returned_tuples=True)
    L.execute((HERE / "mock.lua").read_text(encoding="utf-8"))
    load = L.eval("M.load")
    L.execute('M.addonName = "%s"' % addon.name)
    for f in files(addon):
        load(f, (addon / f).read_text(encoding="utf-8"))
    L.execute('M.fire("ADDON_LOADED", M.addonName)')
    L.execute((HERE / "tests.lua").read_text(encoding="utf-8"))
    return L


def main():
    addon = pathlib.Path(sys.argv[1]) if len(sys.argv) > 1 and sys.argv[1] else ADDON
    only = sys.argv[2] if len(sys.argv) > 2 else None
    names = list(fresh(addon).eval("T.list").values())
    passed, failed = 0, []
    t0 = time.time()
    for name in names:
        if only and only not in name:
            continue
        L = fresh(addon)
        start = time.time()
        ok, err = L.eval("T.run")(name)
        dt = time.time() - start
        if ok:
            passed += 1
            print(f"PASS  {name}  ({dt:.2f}s)")
        else:
            failed.append(name)
            print(f"FAIL  {name}\n      {err}")
    print(f"\n{passed} passed, {len(failed)} failed, {time.time() - t0:.1f}s")
    if failed:
        print("Failed: " + "; ".join(failed))
    return 1 if failed or passed == 0 else 0


if __name__ == "__main__":
    sys.exit(main())
