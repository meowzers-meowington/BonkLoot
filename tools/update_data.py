#!/usr/bin/env python3
"""
Refreshes BonkLoot/ItemData.lua from the Forever raid BiS site's published data.

  python3 tools/update_data.py                 # downloads loot.json + bis-data.json from the site
  python3 tools/update_data.py --from DIR      # or reads them from a local clone of
                                               #   https://github.com/physixtential/forever-raid-bis

Only ItemData.lua is rewritten (never Roster.lua). The WoWSims version and update time come from bis-data.json.
A WoW addon cannot download anything while the game runs, so this is the "pull": run it (or let the GitHub Action in
.github/workflows/update-data.yml run it), then copy the BonkLoot folder into the game.
"""
import argparse, os, sys, urllib.request
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
import build_data

BASE = "https://physixtential.github.io/forever-raid-bis/"
HERE = os.path.dirname(os.path.abspath(__file__))
OUT = os.path.join(os.path.dirname(HERE), "BonkLoot", "ItemData.lua")


def fetch(name, dest):
    req = urllib.request.Request(BASE + name, headers={"User-Agent": "BonkLoot-updater"})
    with urllib.request.urlopen(req, timeout=60) as r:
        data = r.read()
    open(dest, "wb").write(data)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("--from", dest="src", help="folder holding loot.json and bis-data.json")
    a = ap.parse_args()
    loot, meta = os.path.join(HERE, "loot.json"), os.path.join(HERE, "bis-data.meta.json")
    if a.src:
        import shutil
        shutil.copyfile(os.path.join(a.src, "loot.json"), loot)
        shutil.copyfile(os.path.join(a.src, "bis-data.json"), meta)
    else:
        fetch("loot.json", loot)
        fetch("bis-data.json", meta)
    text, n = build_data.build_items(loot, meta)
    old = open(OUT, encoding="utf-8").read() if os.path.exists(OUT) else ""
    if text == old:
        print("ItemData.lua is already up to date (%d items)" % n)
        return
    open(OUT, "w", encoding="utf-8", newline="\n").write(text)
    print("wrote ItemData.lua (%d items)" % n)


if __name__ == "__main__":
    main()
