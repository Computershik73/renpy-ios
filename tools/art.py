"""The app's icons and launch images, from one square picture.

    python3 tools/art.py art/icon-master.png build/art

writes OUT/icons (every icon size iOS 5 to 18 asks an iPhone or iPad app for,
by the names Info.plist lists) and OUT/launch (the launch images of iOS 5 to
iOS 12: the icon, rounded, in the middle of the launcher's colour, for every
screen size). Info.plist's UILaunchScreen makes iOS 13 and later draw a plain
screen of their own instead.
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw

# (file, pixels)
ICONS = [
    ("Icon.png", 57),
    ("Icon@2x.png", 114),
    ("Icon-57.png", 57),
    ("Icon-57@2x.png", 114),
    ("Icon-60@2x.png", 120),
    ("Icon-60@3x.png", 180),
    ("Icon-72.png", 72),
    ("Icon-72@2x.png", 144),
    ("Icon-76.png", 76),
    ("Icon-76@2x.png", 152),
    ("Icon-83.5@2x.png", 167),
]

BACKGROUND = (0x1B, 0x23, 0x37)

# The icon in the middle: 96 points, its corners rounded by 18% of its side.
ICON_POINTS = 96
ICON_ROUND = 0.18

# (file, width in points, height in points, scale)
LAUNCH = [
    ("Default.png", 320, 480, 1),
    ("Default@2x.png", 320, 480, 2),
    ("Default-568h@2x.png", 320, 568, 2),
    ("Default-667h@2x.png", 375, 667, 2),
    ("Default-736h@3x.png", 414, 736, 3),
    ("Default-812h@3x.png", 375, 812, 3),
    ("Default-896h@2x.png", 414, 896, 2),
    ("Default-896h@3x.png", 414, 896, 3),
    ("Default-Portrait~ipad.png", 768, 1024, 1),
    ("Default-Portrait@2x~ipad.png", 768, 1024, 2),
    ("Default-Landscape~ipad.png", 1024, 768, 1),
    ("Default-Landscape@2x~ipad.png", 1024, 768, 2),
    ("Default-1112h@2x~ipad.png", 834, 1112, 2),
    ("Default-Landscape-1112h@2x~ipad.png", 1112, 834, 2),
    ("Default-1194h@2x~ipad.png", 834, 1194, 2),
    ("Default-Landscape-1194h@2x~ipad.png", 1194, 834, 2),
    ("Default-1366h@2x~ipad.png", 1024, 1366, 2),
    ("Default-Landscape-1366h@2x~ipad.png", 1366, 1024, 2),
]


def resized(master, size):
    return master.resize((size, size), Image.LANCZOS)


def rounded_icon(master, size):
    icon = resized(master, size).convert("RGBA")
    # The mask drawn four times bigger and shrunk: smooth corners.
    big = size * 4
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, big - 1, big - 1), radius=round(big * ICON_ROUND), fill=255)
    icon.putalpha(mask.resize((size, size), Image.LANCZOS))
    return icon


def main():
    master = Image.open(sys.argv[1]).convert("RGB")
    out = Path(sys.argv[2])
    (out / "icons").mkdir(parents=True, exist_ok=True)
    (out / "launch").mkdir(parents=True, exist_ok=True)

    for name, size in ICONS:
        resized(master, size).save(out / "icons" / name, optimize=True)

    for name, w, h, scale in LAUNCH:
        image = Image.new("RGB", (w * scale, h * scale), BACKGROUND)
        side = ICON_POINTS * scale
        icon = rounded_icon(master, side)
        image.paste(icon, ((w * scale - side) // 2, (h * scale - side) // 2), icon)
        image.save(out / "launch" / name, optimize=True)


main()
