"""Extract BBSA Connect image assets from the reference mockup.

The mockup (design/mockup.jpg, 1312x1199) is the only artwork source
available, so assets are cropped from it. Replace them with the original
BBSA artwork files when they are supplied.

Usage:  python tool/extract_assets.py ../design/mockup.jpg assets/images
"""

import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter


def patch(im, box, src_dx=0, src_dy=0, feather=4):
    """Cover `box` with the pixels found at box+(dx,dy), feathered."""
    x0, y0, x1, y1 = box
    src = im.crop((x0 + src_dx, y0 + src_dy, x1 + src_dx, y1 + src_dy))
    mask = Image.new("L", src.size, 0)
    ImageDraw.Draw(mask).rectangle(
        (feather, feather, src.width - feather, src.height - feather), fill=255
    )
    mask = mask.filter(ImageFilter.GaussianBlur(feather / 2))
    im.paste(src, (x0, y0), mask)


def circle(im, cx, cy, r, upscale=3):
    box = (round(cx - r), round(cy - r), round(cx + r), round(cy + r))
    c = im.crop(box).convert("RGBA")
    size = (c.width * upscale, c.height * upscale)
    c = c.resize(size, Image.LANCZOS)
    mask = Image.new("L", (size[0] * 4, size[1] * 4), 0)
    ImageDraw.Draw(mask).ellipse((0, 0, mask.width - 1, mask.height - 1), fill=255)
    mask = mask.resize(size, Image.LANCZOS)
    c.putalpha(mask)
    return c


def up(im, factor=3):
    return im.resize((im.width * factor, im.height * factor), Image.LANCZOS)


def main(src, out):
    out = Path(out)
    out.mkdir(parents=True, exist_ok=True)
    m = Image.open(src).convert("RGB")

    # Home hero artwork (logo + boules), below the status bar, above the title.
    hero = m.copy()
    patch(hero, (38, 78, 98, 128), src_dy=52, feather=6)    # hamburger icon
    patch(hero, (454, 76, 500, 126), src_dy=50, feather=6)  # notification bell
    up(hero.crop((34, 64, 504, 428))).save(out / "hero.jpg", quality=92)

    # BBSA round logo.
    circle(m, 263.75, 221.9, 108.5).save(out / "logo.png")

    # Featured tournament card photo (right part of the Home card).
    card = m.copy()
    patch(card, (434, 698, 497, 758), src_dy=-62, feather=6)  # red arrow button
    up(card.crop((392, 632, 497, 776))).save(out / "featured.jpg", quality=92)

    # Tournament thumbnails.
    for i, (y0, y1) in enumerate([(735, 869), (890, 1024), (1045, 1165)], 1):
        up(m.crop((564, y0, 627, y1)), 4).save(out / f"event{i}.jpg", quality=92)

    # Member photo (from the digital card, which has no camera badge).
    circle(m, 1184.7, 288.2, 45.5, upscale=4).save(out / "member.png")

    # Digital card header art; the logo and text are re-drawn by the app, so
    # the baked-in ones are covered with a soft dark patch.
    art = m.crop((1075, 89, 1294, 237))
    shade = Image.new("L", art.size, 0)
    d = ImageDraw.Draw(shade)
    d.ellipse((110 - 46, 60 - 46, 110 + 46, 60 + 46), fill=255)
    d.rounded_rectangle((30, 96, 190, 148), radius=12, fill=255)
    shade = shade.filter(ImageFilter.GaussianBlur(7))
    dark = Image.new("RGB", art.size, (8, 8, 9))
    art = Image.composite(dark, art, shade)
    up(art, 3).save(out / "card_header.jpg", quality=92)

    print("assets written to", out)


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
