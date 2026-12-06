"""Generate the BBSA app icons for Android, iOS and web from one square logo.

Usage (from bbsa_connect):
    python -I tool/make_icons.py ../BBSA-Apple-App-Icon-1024.png

Android gets a classic icon per density plus an adaptive icon (dark background
+ logo foreground kept inside the launcher's safe zone, so circle/squircle
masks never cut the logo). iOS icons are opaque, as Apple requires.
"""
import json
import pathlib
import sys

from PIL import Image

ROOT = pathlib.Path(__file__).resolve().parent.parent
BG = (20, 20, 23)  # the logo's own background colour

src = Image.open(sys.argv[1]).convert("RGB")
if src.size[0] != src.size[1]:
    sys.exit("logo must be square")


def sized(px):
    return src.resize((px, px), Image.LANCZOS)


# ---------------------------------------------------------------- Android
res = ROOT / "android/app/src/main/res"
legacy = {"mdpi": 48, "hdpi": 72, "xhdpi": 96, "xxhdpi": 144, "xxxhdpi": 192}
for density, px in legacy.items():
    d = res / f"mipmap-{density}"
    d.mkdir(parents=True, exist_ok=True)
    sized(px).save(d / "ic_launcher.png", optimize=True)
    # Adaptive foreground: 108dp canvas, logo fills the 72dp visible area.
    canvas = round(px * 108 / 48)
    inner = round(px * 72 / 48)
    fg = Image.new("RGBA", (canvas, canvas), (0, 0, 0, 0))
    off = (canvas - inner) // 2
    fg.paste(sized(inner), (off, off))
    fg.save(d / "ic_launcher_foreground.png", optimize=True)

anydpi = res / "mipmap-anydpi-v26"
anydpi.mkdir(exist_ok=True)
(anydpi / "ic_launcher.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n'
    '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
    '    <background android:drawable="@color/ic_launcher_background"/>\n'
    '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
    "</adaptive-icon>\n",
    encoding="utf-8",
)
(res / "values/ic_launcher_background.xml").write_text(
    '<?xml version="1.0" encoding="utf-8"?>\n<resources>\n'
    '    <color name="ic_launcher_background">#%02X%02X%02X</color>\n</resources>\n' % BG,
    encoding="utf-8",
)

# -------------------------------------------------------------------- iOS
iconset = ROOT / "ios/Runner/Assets.xcassets/AppIcon.appiconset"
contents = json.loads((iconset / "Contents.json").read_text(encoding="utf-8-sig"))
for img in contents["images"]:
    pts = float(img["size"].split("x")[0])
    scale = int(img["scale"].rstrip("x"))
    sized(round(pts * scale)).save(iconset / img["filename"], optimize=True)

# -------------------------------------------------------------------- web
web = ROOT / "web"
sized(192).save(web / "icons/Icon-192.png", optimize=True)
sized(512).save(web / "icons/Icon-512.png", optimize=True)
sized(192).save(web / "icons/Icon-maskable-192.png", optimize=True)
sized(512).save(web / "icons/Icon-maskable-512.png", optimize=True)
sized(32).save(web / "favicon.png", optimize=True)

print("icons written")
