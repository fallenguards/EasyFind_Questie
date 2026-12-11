"""The game's quest icons drawn centered: its gossip "?" sits 1.5 px right of
the middle of its 16 px file, so in every well and row it stood off center.
Each icon is fetched from wago.tools, drawn at twice its size and moved so
its ink box sits in the middle, then written as <name>.tga.

  python center_icons.py <out dir> [build]
"""
import io
import os
import sys
import urllib.request

# name, file id
ICONS = [
    ("quest_available", 132049),    # Interface/GossipFrame/AvailableQuestIcon, the yellow "!"
    ("quest_turnin", 132048),       # Interface/GossipFrame/ActiveQuestIcon, the yellow "?"
    ("quest_incomplete", 365195),   # Interface/GossipFrame/IncompleteQuestIcon, the grey "?"
]
SCALE = 2
UA = {"User-Agent": "Mozilla/5.0"}


def fetch(fdid, build):
    url = "https://wago.tools/api/casc/%d?version=%s" % (fdid, build)
    with urllib.request.urlopen(urllib.request.Request(url, headers=UA), timeout=90) as r:
        return r.read()


def ink_box(img):
    alpha = img.getchannel("A")
    return alpha.point(lambda a: 255 if a > 60 else 0).getbbox()


def centered(raw):
    from PIL import Image
    src = Image.open(io.BytesIO(raw)).convert("RGBA")
    w, h = src.width * SCALE, src.height * SCALE
    big = src.resize((w, h), Image.LANCZOS)
    left, top, right, bottom = ink_box(big)
    dx = round(w / 2 - (left + right) / 2)
    dy = round(h / 2 - (top + bottom) / 2)
    out = Image.new("RGBA", (w, h), (0, 0, 0, 0))
    out.alpha_composite(big, (max(dx, 0), max(dy, 0)), (max(-dx, 0), max(-dy, 0)))
    return out, dx, dy


def main():
    if len(sys.argv) < 2:
        print(__doc__)
        return 1
    out_dir = sys.argv[1]
    build = sys.argv[2] if len(sys.argv) > 2 else "12.1.0.69933"
    os.makedirs(out_dir, exist_ok=True)
    for name, fdid in ICONS:
        img, dx, dy = centered(fetch(fdid, build))
        img.save(os.path.join(out_dir, name + ".tga"), orientation=1)
        left, top, right, bottom = ink_box(img)
        print("%s.tga  %dx%d  moved %+d, %+d  ink %d..%d x %d..%d" % (name, img.width, img.height, dx, dy,
                                                                     left, right, top, bottom))
    return 0


if __name__ == "__main__":
    sys.exit(main())
