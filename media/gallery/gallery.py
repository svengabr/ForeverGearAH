"""Builds the gallery images (1920x1080 JPG) from one /fgah shots run.

    python media/gallery/gallery.py "<WoW folder>/_forever_/Screenshots"

/fgah shots (Shots.lua) takes three screenshots, two seconds apart, all in front of a plain dark sheet: the auction
house with the side window next to it, the side window alone per slot, and the side window alone with the shopping
list. This script takes the newest such run from the game's Screenshots folder, copies it unchanged to src/
(git-ignored: the pictures show your character's gold and portrait) and makes two pictures from it:

  01-overview.jpg  the auction house and the side window, centred on the sheet's colour
  02-views.jpg     the side window per slot and as a shopping list, side by side

Neither is enlarged; a cut-out larger than the picture is made smaller to fit. Nothing is retouched. The folder can
also come from the environment variable FGAH_SCREENSHOTS. Needs Pillow and numpy.
"""
import argparse
import os
import re
import shutil
import sys

import numpy as np
from PIL import Image

HERE = os.path.dirname(os.path.abspath(__file__))
ROOT = os.path.dirname(os.path.dirname(HERE))
SRC = os.path.join(HERE, "src")
W, H = 1920, 1080
GAP = 6        # seconds: pictures of one run are two seconds apart; a longer pause ends the run
MARGIN = 60    # free sheet around the windows
BETWEEN = 60   # between the two side windows in 02-views


def shot_names():
    lua = open(os.path.join(ROOT, "Shots.lua"), encoding="utf-8").read()
    return re.findall(r'^\s*\{ "(\d\d-[a-z-]+)",', lua, re.M)


def collect(folder):
    names = shot_names()
    files = [os.path.join(folder, f) for f in os.listdir(folder) if f.lower().endswith((".jpg", ".png", ".tga"))]
    if not files:
        sys.exit("No screenshots in %s." % folder)
    files.sort(key=os.path.getmtime)
    run = files[-1:]
    for path in reversed(files[:-1]):
        if os.path.getmtime(run[0]) - os.path.getmtime(path) > GAP:
            break
        run.insert(0, path)
    # /fgah shots typed twice in a row: the last run counts
    if len(run) > len(names) and len(run) % len(names) == 0:
        run = run[-len(names):]
    if len(run) != len(names):
        sys.exit("The newest run has %d pictures, /fgah shots takes %d. Nothing copied.\n"
                 "Run /fgah shots again and take no other screenshot right before or after it." % (len(run), len(names)))
    os.makedirs(SRC, exist_ok=True)
    out = {}
    for name, path in zip(names, run):
        target = os.path.join(SRC, name + os.path.splitext(path)[1].lower())
        shutil.copy2(path, target)
        out[name] = target
        print("%s  <-  %s" % (os.path.relpath(target, ROOT), os.path.basename(path)))
    return out


def content(path):
    """The windows cut out of a screenshot, and the sheet's colour."""
    img = Image.open(path).convert("RGB")
    a = np.asarray(img).astype(int)
    sheet = a[-3, 3]  # bottom left corner: never covered
    mask = np.abs(a - sheet).sum(axis=2) > 30
    ys, xs = np.where(mask)
    if len(xs) == 0:
        sys.exit("Nothing found in front of the sheet in %s. Were the windows open during /fgah shots?" % path)
    box = (int(xs.min()), int(ys.min()), int(xs.max()) + 1, int(ys.max()) + 1)
    return img.crop(box), tuple(int(v) for v in sheet)


def fit(cuts, sheet, name):
    """Puts the cut-outs side by side in the middle of a W x H picture of the sheet's colour."""
    width = sum(c.width for c in cuts) + BETWEEN * (len(cuts) - 1)
    height = max(c.height for c in cuts)
    scale = min(1.0, (W - 2 * MARGIN) / width, (H - 2 * MARGIN) / height)
    if scale < 1.0:
        cuts = [c.resize((round(c.width * scale), round(c.height * scale)), Image.LANCZOS) for c in cuts]
    width = sum(c.width for c in cuts) + round(BETWEEN * scale) * (len(cuts) - 1)
    height = max(c.height for c in cuts)
    canvas = Image.new("RGB", (W, H), sheet)
    x = (W - width) // 2
    for c in cuts:
        canvas.paste(c, (x, (H - height) // 2))
        x += c.width + round(BETWEEN * scale)
    path = os.path.join(HERE, name)
    canvas.save(path, quality=92, optimize=True, progressive=True, subsampling=0)
    print("%s  (%d x %d, %d%%)" % (os.path.relpath(path, ROOT), width, height, round(scale * 100)))


def main():
    parser = argparse.ArgumentParser(description="Builds the gallery images from one /fgah shots run.")
    parser.add_argument("folder", nargs="?", default=os.environ.get("FGAH_SCREENSHOTS"))
    args = parser.parse_args()
    if not args.folder or not os.path.isdir(args.folder):
        sys.exit("Give the game's Screenshots folder as argument (or in FGAH_SCREENSHOTS).")
    shots = collect(args.folder)
    overview, sheet = content(shots["01-overview"])
    fit([overview], sheet, "01-overview.jpg")
    slots, _ = content(shots["02-slots"])
    shopping, _ = content(shots["03-shopping"])
    if slots.width > overview.width * 0.6:
        print("Warning: 02-slots is about as wide as the overview. The client may lack SetIgnoreParentAlpha, "
              "so the auction house shows in the side window pictures too.")
    fit([slots, shopping], sheet, "02-views.jpg")


if __name__ == "__main__":
    main()
