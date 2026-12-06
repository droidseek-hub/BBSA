"""Compare an app screenshot with the matching screen in the mockup.

Usage: python tool/compare.py <screenshot> <screen-name> <out.png>

Writes [mockup | app | 50% overlay] at the 390x945 baseline viewport.
Screen boxes are the phone-screen areas of design/mockup.jpg (1312x1199).
"""

import sys
from pathlib import Path

from PIL import Image

W, H = 390, 945
MOCKUP = Path(__file__).resolve().parents[2] / "design" / "mockup.jpg"

# (left, top, right, bottom) of each phone's screen in the mockup.
SCREENS = {
    "home": (31, 19, 507, 1172),
    "login": (550.5, 15.5, 786.5, 587.5),
    "profil": (810.5, 15.5, 1046.5, 587.5),
    "kad": (1067.5, 15.5, 1303.5, 587.5),
    "kejohanan": (550.5, 610.5, 786.5, 1182.5),
    "ranking": (810.5, 610.5, 1046.5, 1182.5),
    "yuran": (1067.5, 605.5, 1303.5, 1177.5),
    "pengumuman": (1067.5, 985, 1303.5, 1557),
}


def main(shot, name, out):
    m = Image.open(MOCKUP).convert("RGB")
    box = tuple(round(v) for v in SCREENS[name])
    ref = m.crop(box).resize((W, round((box[3] - box[1]) * W / (box[2] - box[0]))), Image.LANCZOS)
    ref_full = Image.new("RGB", (W, H), (0, 0, 0))
    ref_full.paste(ref.crop((0, 0, W, min(H, ref.height))), (0, 0))
    app = Image.open(shot).convert("RGB").resize((W, H), Image.LANCZOS)
    overlay = Image.blend(ref_full, app, 0.5)
    sheet = Image.new("RGB", (W * 3 + 20, H), (60, 60, 60))
    for i, im in enumerate((ref_full, app, overlay)):
        sheet.paste(im, (i * (W + 10), 0))
    sheet.save(out)
    print(out)


if __name__ == "__main__":
    main(*sys.argv[1:4])
