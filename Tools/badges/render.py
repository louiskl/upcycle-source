"""Renders the Upcycle medals from badges.json via headless Chrome.

    python3 Tools/badges/render.py            # gallery only -> build/badges/gallery.png
    python3 Tools/badges/render.py --all      # + every medal (unlocked + locked), 600x600 transparent PNG -> build/badges/
    python3 Tools/badges/render.py --assets <path/to/Assets.xcassets>   # also writes Badges/<id>.imageset (+ -locked)
"""
import json, os, shutil, subprocess, sys

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.normpath(os.path.join(HERE, "..", ".."))
OUT = os.path.join(ROOT, "build", "badges")
CHROME = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

data = json.load(open(os.path.join(HERE, "badges.json")))["badges"]
open(os.path.join(HERE, "badges.js"), "w").write("window.BADGES = " + json.dumps(data) + ";\n")
os.makedirs(OUT, exist_ok=True)

def shot(query, path, w, h, transparent):
    args = [CHROME, "--headless=new", "--disable-gpu", "--hide-scrollbars", "--force-device-scale-factor=1",
            f"--window-size={w},{h}", "--allow-file-access-from-files", "--virtual-time-budget=1500", f"--screenshot={path}"]
    if transparent:
        args.append("--default-background-color=00000000")
    subprocess.run(args + [f"file://{HERE}/medal.html?{query}"], check=True, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL)

rows = -(-len(data) // 8)
shot("gallery=1", os.path.join(OUT, "gallery.png"), 1880, 160 + rows * 260 + 330, False)
print(os.path.join(OUT, "gallery.png"))

if "--all" in sys.argv or "--assets" in sys.argv:
    assets = sys.argv[sys.argv.index("--assets") + 1] if "--assets" in sys.argv else None
    for b in data:
        for locked in (0, 1):
            name = b["id"] + ("-locked" if locked else "")
            png = os.path.join(OUT, name + ".png")
            shot(f"id={b['id']}&locked={locked}", png, 600, 600, True)
            if assets and not locked:
                # App: unlocked art only (locked = rendered grey in SwiftUI), 450 px = 150 pt @3x, lossy-compressed
                # by the asset catalog – keeps 29 medals at a few MB instead of ~17 MB.
                d = os.path.join(assets, "Badges", f"badge-{name}.imageset")
                os.makedirs(d, exist_ok=True)
                subprocess.run(["sips", "-Z", "450", png, "--out", os.path.join(d, f"badge-{name}.png")],
                               check=True, stdout=subprocess.DEVNULL)
                json.dump({"images": [{"idiom": "universal", "filename": f"badge-{name}.png", "scale": "3x"}],
                           "info": {"author": "xcode", "version": 1}, "properties": {"compression-type": "lossy"}},
                          open(os.path.join(d, "Contents.json"), "w"), indent=2)
    if assets:
        json.dump({"info": {"author": "xcode", "version": 1}, "properties": {"provides-namespace": True}},
                  open(os.path.join(assets, "Badges", "Contents.json"), "w"), indent=2)
    print(f"{len(data) * 2} medals -> {OUT}" + (f" + {assets}/Badges" if assets else ""))
